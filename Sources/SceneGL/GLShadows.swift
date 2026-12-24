import SceneCore

/// Shadow maps on the GPU: one depth texture whose tiles are the maps of up to `maxShadows` lights, drawn before each
/// frame from everything that casts a shadow, and read by the standard program with the hardware's depth comparison
/// over a 3 × 3 neighbourhood. OpenGL ES 2.0 has no depth textures to compare, and draws no shadows.
final class GLShadows {

    /// A light's map, as the standard program reads it.
    struct Shadow {
        var light: LightInstance
        /// From the world to the texture: its tile's coordinates, and depth, from 0 to 1.
        var matrix: Matrix4x4
        /// The tile's bounds in the texture, inset by half a texel: lower left, then upper right.
        var tile: SIMD4<Float>
        /// How far a surface is pushed along its normal before it's looked up, so it doesn't shadow itself: in world
        /// units, or for a spot light's map, in world units a metre from the light (with y 1).
        var offset: SIMD2<Float>
        var projection: ShadowProjection
    }

    /// As many as RealityKit was seen to draw.
    static let maxShadows = 8
    /// The most texels across a tile.
    static let tileResolution = 1024
    /// The texture unit the standard program reads the maps from.
    static let unit: GLint = 8

    private let gl: GLFunctions
    private let dialect: GLDialect
    private var texture: GLuint = 0
    private var textureSize = 0
    /// Tiles across the texture, and down it, this frame.
    private var columns = 2
    private var resolution = GLShadows.tileResolution
    private var framebuffer: GLuint = 0
    private var program: GLuint = 0
    private var locations: [String: GLint] = [:]
    /// Why maps can't be drawn, if they can't: the program didn't build or the framebuffer isn't complete.
    private(set) var error: GLError?
    /// This frame's maps.
    private(set) var shadows: [Shadow] = []

    init(gl: GLFunctions, dialect: GLDialect) {
        self.gl = gl
        self.dialect = dialect
    }

    var isSupported: Bool { dialect != .openGLES20 }

    /// The map a light has this frame, if any.
    func index(of light: LightInstance) -> Int? {
        shadows.firstIndex { $0.light == light }
    }

    /// One texel of the texture, in its coordinates.
    var texelSize: Float { textureSize > 0 ? 1 / Float(textureSize) : 0 }

    /// Plans this frame's maps, from the lights that cast shadows as the camera first set sees them, and draws them
    /// from the draws that cast them, with `drawGeometry` binding a draw's mesh and drawing it. Leaves the
    /// framebuffer bound before it bound again, and the viewport, program and depth state for the caller to set.
    func render(_ frame: RecordedCommandBuffer, drawGeometry: (DrawCall) -> Void) {
        shadows = []
        guard isSupported, error == nil else { return }
        var camera: CameraUniforms?
        // The frame's own world, and those seen through portals: what's in one casts shadows there alone.
        struct World {
            var lights: [LightInstance] = []
            var casters: [DrawCall] = []
            var bounds = BoundingBox.empty
        }
        var worlds = [World()], open = [0]
        for command in frame.commands {
            switch command {
            case .setCamera(let uniforms):
                if camera == nil { camera = uniforms }
            case .setLights(let set):
                let world = open[open.count - 1]
                for light in set where light.light.drawsShadows && !worlds[world].lights.contains(light) {
                    worlds[world].lights.append(light)
                }
            case .draw(let call), .drawShadow(let call):
                guard call.castsShadow, call.submesh.primitive == .triangles || call.submesh.primitive == .triangleStrip,
                      !call.mesh.bounds.isEmpty else { continue }
                let world = open[open.count - 1]
                worlds[world].casters.append(call)
                worlds[world].bounds.formUnion(call.mesh.bounds.transformed(by: call.worldTransform))
            case .beginPortal:
                open.append(worlds.count)
                worlds.append(World())
            case .endPortal:
                if open.count > 1 { open.removeLast() }
            case .setEnvironment, .drawBackground:
                continue
            }
        }
        guard let camera else { return }
        let lights = worlds.filter { !$0.casters.isEmpty }.flatMap { world in world.lights.map { (world, $0) } }
        guard !lights.isEmpty else { return }
        // Four tiles while that's enough, then nine, smaller where the texture can't be as large.
        columns = lights.count > 4 ? 3 : 2
        var most: GLint = 0
        gl.getIntegerv(GLConstant.maxTextureSize, &most)
        resolution = min(Self.tileResolution, max(Int(most), 2048) / columns)
        let share = 1 / Float(columns)
        var casters: [[DrawCall]] = []
        for (world, light) in lights where shadows.count < Self.maxShadows {
            guard let projection = ShadowProjection.make(for: light, camera: camera, casters: world.bounds,
                                                         resolution: resolution) else { continue }
            let column = shadows.count % columns, row = shadows.count / columns
            let origin = SIMD2(Float(column), Float(row)) * share
            // Clip space's -1…1 to the tile, and depth's to 0…1.
            let toTile = Matrix4x4(translation: SIMD3(origin.x + share / 2, origin.y + share / 2, 0.5))
                * Matrix4x4(scale: SIMD3(share / 2, share / 2, 0.5))
            let half = 0.5 / Float(resolution * columns)
            let bias = max(light.light.shadowDepthBias, 0)
            casters.append(world.casters)
            shadows.append(Shadow(light: light, matrix: toTile * projection.viewProjection,
                                  tile: SIMD4(origin.x + half, origin.y + half, origin.x + share - half, origin.y + share - half),
                                  offset: SIMD2(projection.texelSize * 1.5 * bias, projection.isPerspective ? 1 : 0),
                                  projection: projection))
        }
        guard !shadows.isEmpty else { return }
        guard prepare(size: resolution * columns) else {
            shadows = []
            return
        }
        var previous: GLint = 0
        gl.getIntegerv(GLConstant.drawFramebufferBinding, &previous)
        gl.bindFramebuffer(GLConstant.framebuffer, framebuffer)
        gl.viewport(0, 0, GLsizei(textureSize), GLsizei(textureSize))
        gl.depthMask(GLConstant.true_)
        gl.clear(GLConstant.depthBufferBit)
        gl.enable(GLConstant.depthTest)
        gl.depthFunc(GLConstant.lessOrEqual)
        gl.disable(GLConstant.blend)
        // Both sides cast, so an open mesh or a plane does too.
        gl.disable(GLConstant.cullFace)
        // The last frame may have ended with something drawn as wires.
        if let polygonMode = gl.polygonMode { polygonMode(GLConstant.frontAndBack, GLConstant.fill) }
        gl.enable(GLConstant.polygonOffsetFill)
        gl.useProgram(program)
        for (index, shadow) in shadows.enumerated() {
            let bias = max(shadow.light.light.shadowDepthBias, 0)
            gl.polygonOffset(1.5 * bias, 2 * bias)
            gl.viewport(GLint(index % columns * resolution), GLint(index / columns * resolution),
                        GLsizei(resolution), GLsizei(resolution))
            setMatrix("u_viewProjection", shadow.projection.viewProjection)
            for call in casters[index] {
                setMatrix("u_model", call.worldTransform)
                setClip(call.clip)
                drawGeometry(call)
            }
        }
        gl.disable(GLConstant.polygonOffsetFill)
        gl.polygonOffset(0, 0)
        gl.bindFramebuffer(GLConstant.framebuffer, GLuint(previous))
    }

    /// Binds the maps' texture, or an empty one when there are none, to the unit the standard program reads.
    func bind() {
        guard isSupported else { return }
        if texture == 0 { makeTexture() }
        gl.activeTexture(GLConstant.texture0 + GLenum(Self.unit))
        gl.bindTexture(GLConstant.texture2D, texture)
        gl.activeTexture(GLConstant.texture0)
    }

    /// The texture at the size, its framebuffer and the program, made at the first maps drawn.
    private func prepare(size: Int) -> Bool {
        if texture == 0 { makeTexture() }
        if textureSize != size {
            gl.bindTexture(GLConstant.texture2D, texture)
            gl.texImage2D(GLConstant.texture2D, 0, GLint(bitPattern: GLConstant.depthComponent24), GLsizei(size),
                          GLsizei(size), 0, GLConstant.depthComponent, GLConstant.unsignedInt, nil)
            gl.bindTexture(GLConstant.texture2D, 0)
            textureSize = size
        }
        if framebuffer == 0 {
            var previous: GLint = 0
            gl.getIntegerv(GLConstant.drawFramebufferBinding, &previous)
            gl.genFramebuffers(1, &framebuffer)
            gl.bindFramebuffer(GLConstant.framebuffer, framebuffer)
            gl.framebufferTexture2D(GLConstant.framebuffer, GLConstant.depthAttachment, GLConstant.texture2D, texture, 0)
            // Depth alone: no colour to draw or read.
            var none = GLConstant.none
            gl.drawBuffers?(1, &none)
            gl.readBuffer?(GLConstant.none)
            let status = gl.checkFramebufferStatus(GLConstant.framebuffer)
            gl.bindFramebuffer(GLConstant.framebuffer, GLuint(previous))
            guard status == GLConstant.framebufferComplete else {
                error = .incompleteFramebuffer(status)
                return false
            }
        }
        if program == 0 {
            do {
                program = try makeProgram()
            } catch {
                self.error = error
                return false
            }
        }
        return true
    }

    /// A depth texture compared as it's read: 1 where what's looked up is no deeper than what's there.
    private func makeTexture() {
        gl.genTextures(1, &texture)
        gl.bindTexture(GLConstant.texture2D, texture)
        gl.texImage2D(GLConstant.texture2D, 0, GLint(bitPattern: GLConstant.depthComponent24), 1, 1, 0,
                      GLConstant.depthComponent, GLConstant.unsignedInt, nil)
        gl.texParameteri(GLConstant.texture2D, GLConstant.textureMinFilter, GLint(bitPattern: GLConstant.linear))
        gl.texParameteri(GLConstant.texture2D, GLConstant.textureMagFilter, GLint(bitPattern: GLConstant.linear))
        gl.texParameteri(GLConstant.texture2D, GLConstant.textureWrapS, GLint(bitPattern: GLConstant.clampToEdge))
        gl.texParameteri(GLConstant.texture2D, GLConstant.textureWrapT, GLint(bitPattern: GLConstant.clampToEdge))
        gl.texParameteri(GLConstant.texture2D, GLConstant.textureCompareMode, GLint(bitPattern: GLConstant.compareRefToTexture))
        gl.texParameteri(GLConstant.texture2D, GLConstant.textureCompareFunc, GLint(bitPattern: GLConstant.lessOrEqual))
        gl.bindTexture(GLConstant.texture2D, 0)
    }

    private func makeProgram() throws(GLError) -> GLuint {
        let header = GLShaders.header(isES: dialect.isES)
        let vertex = try OpenGLRenderer.compile(gl, GLConstant.vertexShader, header + """
            in vec3 a_position;
            uniform mat4 u_viewProjection;
            uniform mat4 u_model;
            out vec3 v_worldPosition;
            void main() {
                vec4 world = u_model * vec4(a_position, 1.0);
                v_worldPosition = world.xyz;
                gl_Position = u_viewProjection * world;
            }
            """)
        let fragment: GLuint
        do {
            fragment = try OpenGLRenderer.compile(gl, GLConstant.fragmentShader, header + """
                in vec3 v_worldPosition;
                \(GLShaders.clipping)
                void main() { if (isClipped(v_worldPosition)) discard; }
                """)
        } catch {
            gl.deleteShader(vertex)
            throw error
        }
        let name = gl.createProgram()
        gl.attachShader(name, vertex)
        gl.attachShader(name, fragment)
        gl.bindAttribLocation(name, GLShaders.positionLocation, "a_position")
        gl.linkProgram(name)
        gl.deleteShader(vertex)
        gl.deleteShader(fragment)
        var status: GLint = 0
        gl.getProgramiv(name, GLConstant.linkStatus, &status)
        guard status != 0 else {
            let log = OpenGLRenderer.infoLog { gl.getProgramiv(name, GLConstant.infoLogLength, $0) }
                read: { gl.getProgramInfoLog(name, $0, nil, $1) }
            gl.deleteProgram(name)
            throw .programLink(log)
        }
        return name
    }

    private func location(_ name: String) -> GLint {
        if let known = locations[name] { return known }
        let location = gl.getUniformLocation(program, name)
        locations[name] = location
        return location
    }

    private func setClip(_ clip: ClipVolume?) {
        GLShaders.setClip(clip, gl, location: location)
    }

    private func setMatrix(_ name: String, _ matrix: Matrix4x4) {
        let location = location(name)
        guard location >= 0 else { return }
        let elements = matrix.columnMajorElements
        elements.withUnsafeBufferPointer { gl.uniformMatrix4fv(location, 1, GLConstant.false_, $0.baseAddress) }
    }

    func releaseResources() {
        if texture != 0 { gl.deleteTextures(1, &texture) }
        if framebuffer != 0 { gl.deleteFramebuffers(1, &framebuffer) }
        if program != 0 { gl.deleteProgram(program) }
        texture = 0
        framebuffer = 0
        program = 0
        textureSize = 0
        locations = [:]
        shadows = []
    }
}
