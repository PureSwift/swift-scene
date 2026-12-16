import SceneCore

/// Environment maps on the GPU: each map's filtered light, as a half-float texture whose mip levels are its levels of
/// blur, and its image at full size, to draw behind a frame. Both are made once per map and kept by its key. OpenGL ES
/// 2.0 has no float textures, so there a map is only its harmonics.
final class GLEnvironment {

    /// What a map was made into.
    struct Entry {
        /// The filtered light, level `i` blurred for roughness `i / (levels - 1)`.
        var lighting: GLuint
        /// The image itself, for the background; made at the first background drawn.
        var background: GLuint = 0
        var harmonics: [SIMD3<Float>]
        var lastUsed: Int
    }

    /// The texture unit the standard program reads the filtered light from.
    static let unit: GLint = 6

    /// The unit it reads a second map's light from, mixed with the first's.
    static let blendedUnit: GLint = 7

    private let gl: GLFunctions
    private let dialect: GLDialect
    private var isES: Bool { dialect.isES }
    private var entries: [ResourceKey: Entry] = [:]
    private var backgroundProgram: GLuint = 0
    private var backgroundLocations: [String: GLint] = [:]
    private var vertexArray: GLuint = 0
    private(set) var backgroundError: GLError?

    init(gl: GLFunctions, dialect: GLDialect) {
        self.gl = gl
        self.dialect = dialect
    }

    /// The map's light on the GPU, made at its first use.
    func entry(for map: EnvironmentMap, frame: Int) -> Entry {
        if var known = entries[map.key] {
            known.lastUsed = frame
            entries[map.key] = known
            return known
        }
        let filtered = map.filtered()
        guard dialect != .openGLES20 else {
            let entry = Entry(lighting: 0, harmonics: filtered.harmonics, lastUsed: frame)
            entries[map.key] = entry
            return entry
        }
        var name: GLuint = 0
        gl.genTextures(1, &name)
        gl.bindTexture(GLConstant.texture2D, name)
        gl.pixelStorei(GLConstant.unpackAlignment, 1)
        for (level, image) in filtered.levels.enumerated() {
            image.pixels.withUnsafeBytes {
                gl.texImage2D(GLConstant.texture2D, GLint(level), GLint(bitPattern: GLConstant.rgba16f), GLsizei(image.width),
                              GLsizei(image.height), 0, GLConstant.rgba, GLConstant.float, $0.baseAddress)
            }
        }
        gl.texParameteri(GLConstant.texture2D, GLConstant.textureBaseLevel, 0)
        gl.texParameteri(GLConstant.texture2D, GLConstant.textureMaxLevel, GLint(filtered.levels.count - 1))
        setFilters(mipmapped: true)
        let entry = Entry(lighting: name, harmonics: filtered.harmonics, lastUsed: frame)
        entries[map.key] = entry
        return entry
    }

    /// Across, the image wraps round; down, it stops at the poles.
    private func setFilters(mipmapped: Bool) {
        let minification = mipmapped ? GLConstant.linearMipmapLinear : GLConstant.linear
        gl.texParameteri(GLConstant.texture2D, GLConstant.textureMinFilter, GLint(bitPattern: minification))
        gl.texParameteri(GLConstant.texture2D, GLConstant.textureMagFilter, GLint(bitPattern: GLConstant.linear))
        gl.texParameteri(GLConstant.texture2D, GLConstant.textureWrapS, GLint(bitPattern: GLConstant.repeat_))
        gl.texParameteri(GLConstant.texture2D, GLConstant.textureWrapT, GLint(bitPattern: GLConstant.clampToEdge))
    }

    /// The image at full size, in linear light.
    private func backgroundTexture(for map: EnvironmentMap, frame: Int) -> GLuint {
        var entry = entry(for: map, frame: frame)
        if entry.background != 0 { return entry.background }
        // Opaque: the background shows the image's colour whatever its alpha.
        let pixels = map.linearPixels().map { SIMD4($0.x, $0.y, $0.z, 1) }
        var name: GLuint = 0
        gl.genTextures(1, &name)
        gl.bindTexture(GLConstant.texture2D, name)
        gl.pixelStorei(GLConstant.unpackAlignment, 1)
        pixels.withUnsafeBytes {
            gl.texImage2D(GLConstant.texture2D, 0, GLint(bitPattern: GLConstant.rgba16f), GLsizei(map.image.width),
                          GLsizei(map.image.height), 0, GLConstant.rgba, GLConstant.float, $0.baseAddress)
        }
        gl.texParameteri(GLConstant.texture2D, GLConstant.textureMaxLevel, 0)
        setFilters(mipmapped: false)
        entry.background = name
        entries[map.key] = entry
        return name
    }

    /// Draws the environment behind everything, seen from the camera, into the bound framebuffer, leaving no program
    /// current: the caller makes its own current again.
    func drawBackground(_ environment: EnvironmentLighting, camera: CameraUniforms, gamma: Float, frame: Int) {
        guard let program = backgroundProgramName() else { return }
        let texture = backgroundTexture(for: environment.map, frame: frame)
        gl.useProgram(program)
        gl.activeTexture(GLConstant.texture0)
        gl.bindTexture(GLConstant.texture2D, texture)
        func uniform(_ name: String, _ set: (GLint) -> Void) {
            let location = backgroundLocations[name] ?? gl.getUniformLocation(program, name)
            backgroundLocations[name] = location
            if location >= 0 { set(location) }
        }
        func matrix(_ name: String, _ value: Matrix4x4) {
            let elements = value.columnMajorElements
            uniform(name) { location in elements.withUnsafeBufferPointer { gl.uniformMatrix4fv(location, 1, GLConstant.false_, $0.baseAddress) } }
        }
        // Turning only: the background is infinitely far away, so moving doesn't move it.
        var view = camera.viewMatrix
        view.columns.3 = SIMD4(0, 0, 0, 1)
        matrix("u_inverseViewProjection", (camera.projectionMatrix * view).inverted ?? .identity)
        matrix("u_environmentRotation", Self.lookup(environment.rotation))
        uniform("u_background") { gl.uniform1i($0, 0) }
        uniform("u_intensity") { gl.uniform1f($0, environment.intensity) }
        uniform("u_gamma") { gl.uniform1f($0, gamma) }

        gl.disable(GLConstant.depthTest)
        gl.disable(GLConstant.blend)
        gl.disable(GLConstant.cullFace)
        gl.depthMask(GLConstant.false_)
        if vertexArray == 0 { gl.genVertexArrays?(1, &vertexArray) }
        gl.bindVertexArray?(vertexArray)
        gl.drawArrays(GLConstant.triangles, 0, 3)
        gl.bindVertexArray?(0)
        gl.depthMask(GLConstant.true_)
        gl.enable(GLConstant.depthTest)
    }

    /// The matrix that turns a world direction into the map's own, for a map turned by `rotation`.
    static func lookup(_ rotation: Quaternion) -> Matrix4x4 {
        Matrix4x4(rotation: rotation.normalized.inverse)
    }

    private func backgroundProgramName() -> GLuint? {
        if backgroundProgram != 0 { return backgroundProgram }
        guard backgroundError == nil else { return nil }
        let header = GLShaders.header(isES: isES)
        let vertex = header + """
        out vec2 v_ndc;
        void main() {
            vec2 corner = vec2(float((gl_VertexID << 1) & 2), float(gl_VertexID & 2));
            v_ndc = corner * 2.0 - 1.0;
            gl_Position = vec4(v_ndc, 0.0, 1.0);
        }
        """
        let fragment = header + """
        uniform sampler2D u_background;
        uniform mat4 u_inverseViewProjection;
        uniform mat4 u_environmentRotation;
        uniform float u_intensity;
        uniform float u_gamma;
        in vec2 v_ndc;
        out vec4 o_color;
        \(GLShaders.environmentFunctions)
        void main() {
            // Any depth along the ray gives its direction, as the eye is at the origin.
            vec4 p = u_inverseViewProjection * vec4(v_ndc, 0.0, 1.0);
            vec3 color = textureLod(u_background, environmentUV(p.xyz / p.w, u_environmentRotation), 0.0).rgb * u_intensity;
            o_color = vec4(pow(max(color, vec3(0.0)), vec3(1.0 / u_gamma)), 1.0);
        }
        """
        do {
            let vertexShader = try OpenGLRenderer.compile(gl, GLConstant.vertexShader, vertex)
            let fragmentShader: GLuint
            do {
                fragmentShader = try OpenGLRenderer.compile(gl, GLConstant.fragmentShader, fragment)
            } catch {
                gl.deleteShader(vertexShader)
                throw error
            }
            let name = gl.createProgram()
            gl.attachShader(name, vertexShader)
            gl.attachShader(name, fragmentShader)
            gl.linkProgram(name)
            gl.deleteShader(vertexShader)
            gl.deleteShader(fragmentShader)
            var status: GLint = 0
            gl.getProgramiv(name, GLConstant.linkStatus, &status)
            guard status != 0 else {
                let log = OpenGLRenderer.infoLog { gl.getProgramiv(name, GLConstant.infoLogLength, $0) } read: {
                    gl.getProgramInfoLog(name, $0, nil, $1)
                }
                gl.deleteProgram(name)
                throw GLError.programLink(log)
            }
            backgroundProgram = name
            return name
        } catch let error as GLError {
            backgroundError = error
            return nil
        } catch {
            return nil
        }
    }

    /// Frees maps not used for `age` frames.
    func evict(olderThan age: Int, frame: Int) {
        for (key, entry) in entries where frame - entry.lastUsed > age {
            delete(entry)
            entries[key] = nil
        }
    }

    private func delete(_ entry: Entry) {
        if entry.lighting != 0 { withUnsafePointer(to: entry.lighting) { gl.deleteTextures(1, $0) } }
        if entry.background != 0 { withUnsafePointer(to: entry.background) { gl.deleteTextures(1, $0) } }
    }

    /// Frees the GL objects; call while the context is current.
    func releaseResources() {
        for entry in entries.values { delete(entry) }
        entries.removeAll()
        if backgroundProgram != 0 { gl.deleteProgram(backgroundProgram) }
        backgroundProgram = 0
        backgroundLocations.removeAll()
        backgroundError = nil
        if vertexArray != 0 { gl.deleteVertexArrays?(1, &vertexArray) }
        vertexArray = 0
    }
}
