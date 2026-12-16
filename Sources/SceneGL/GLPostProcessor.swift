import SceneCore

/// Runs a frame's `PostProcessPass`: copies the finished frame's colour and depth into textures, then draws the pass
/// over the whole frame with a triangle that covers it. Programs are made once per pass source.
final class GLPostProcessor {

    private struct Program {
        let name: GLuint
        var locations: [String: GLint] = [:]
    }

    private let gl: GLFunctions
    private let isES: Bool
    private var programs: [String: Program] = [:]
    private(set) var errors: [String: GLError] = [:]

    /// Where the frame is copied to read from, and its size.
    private var framebuffer: GLuint = 0
    private var colorTexture: GLuint = 0
    private var depthTexture: GLuint = 0
    private var width = 0
    private var height = 0
    /// Whether the depth copied has a stencil with it: the formats have to match for it to be copied.
    private var hasStencil = false
    /// An empty vertex array: the triangle's corners come from the vertex index.
    private var vertexArray: GLuint = 0

    init(gl: GLFunctions, isES: Bool) {
        self.gl = gl
        self.isES = isES
    }

    /// Runs the pass into the framebuffer bound for drawing, whose depth may be another's; the context must be current.
    func run(_ pass: PostProcessPass, width: Int, height: Int, camera: CameraUniforms, hasStencil: Bool, depthFrom depthSource: GLuint? = nil) {
        // OpenGL ES 2.0 can't copy the frame.
        guard let blitFramebuffer = gl.blitFramebuffer else { return }
        guard width > 0, height > 0, var program = program(for: pass.source) else { return }
        var bound: GLint = 0
        gl.getIntegerv(GLConstant.drawFramebufferBinding, &bound)
        let target = GLuint(bitPattern: bound)
        guard prepareTextures(width: width, height: height, hasStencil: hasStencil) else { return }

        // Colour and depth separately: a window's depth may not match, and then only colour is copied.
        gl.bindFramebuffer(GLConstant.readFramebuffer, target)
        gl.bindFramebuffer(GLConstant.drawFramebuffer, framebuffer)
        let w = GLint(width), h = GLint(height)
        blitFramebuffer(0, 0, w, h, 0, 0, w, h, GLConstant.colorBufferBit, GLConstant.nearest)
        if let depthSource { gl.bindFramebuffer(GLConstant.readFramebuffer, depthSource) }
        blitFramebuffer(0, 0, w, h, 0, 0, w, h, GLConstant.depthBufferBit, GLConstant.nearest)
        _ = gl.getError()
        gl.bindFramebuffer(GLConstant.framebuffer, target)

        gl.viewport(0, 0, GLsizei(width), GLsizei(height))
        gl.disable(GLConstant.depthTest)
        gl.disable(GLConstant.blend)
        gl.disable(GLConstant.cullFace)
        gl.depthMask(GLConstant.false_)
        gl.useProgram(program.name)
        gl.activeTexture(GLConstant.texture0)
        gl.bindTexture(GLConstant.texture2D, colorTexture)
        gl.activeTexture(GLConstant.texture0 + 1)
        gl.bindTexture(GLConstant.texture2D, depthTexture)
        gl.activeTexture(GLConstant.texture0)

        func uniform(_ name: String, _ set: (GLint) -> Void) {
            let location: GLint
            if let known = program.locations[name] {
                location = known
            } else {
                location = gl.getUniformLocation(program.name, name)
                program.locations[name] = location
            }
            if location >= 0 { set(location) }
        }
        func matrix(_ name: String, _ value: Matrix4x4) {
            let elements = value.columnMajorElements
            uniform(name) { location in elements.withUnsafeBufferPointer { gl.uniformMatrix4fv(location, 1, GLConstant.false_, $0.baseAddress) } }
        }
        func vector(_ name: String, _ elements: [Float]) {
            uniform(name) { location in
                elements.withUnsafeBufferPointer { buffer in
                    switch elements.count {
                    case 2: gl.uniform2fv(location, 1, buffer.baseAddress)
                    case 3: gl.uniform3fv(location, 1, buffer.baseAddress)
                    default: gl.uniform4fv(location, 1, buffer.baseAddress)
                    }
                }
            }
        }
        uniform("u_sourceColor") { gl.uniform1i($0, 0) }
        uniform("u_sourceDepth") { gl.uniform1i($0, 1) }
        matrix("u_projection", camera.projectionMatrix)
        matrix("u_inverseProjection", camera.projectionMatrix.inverted ?? .identity)
        uniform("u_time") { gl.uniform1f($0, camera.time) }
        vector("u_resolution", [Float(width), Float(height)])
        for (name, value) in pass.uniforms {
            switch value {
            case .int(let int): uniform(name) { gl.uniform1i($0, int) }
            case .float(let float): uniform(name) { gl.uniform1f($0, float) }
            case .vector2(let v): vector(name, [v.x, v.y])
            case .vector3(let v): vector(name, [v.x, v.y, v.z])
            case .vector4(let v): vector(name, [v.x, v.y, v.z, v.w])
            case .matrix4(let m): matrix(name, m)
            }
        }
        programs[pass.source] = program

        if vertexArray == 0 { gl.genVertexArrays?(1, &vertexArray) }
        gl.bindVertexArray?(vertexArray)
        gl.drawArrays(GLConstant.triangles, 0, 3)
        gl.bindVertexArray?(0)
        gl.depthMask(GLConstant.true_)
        gl.enable(GLConstant.depthTest)
    }

    /// The textures the frame is copied into, made or remade for its size.
    private func prepareTextures(width: Int, height: Int, hasStencil: Bool) -> Bool {
        if framebuffer != 0, self.width == width, self.height == height, self.hasStencil == hasStencil { return true }
        releaseTextures()
        self.width = width
        self.height = height
        self.hasStencil = hasStencil
        func texture(internalFormat: GLenum, format: GLenum, type: GLenum, filter: GLenum) -> GLuint {
            var name: GLuint = 0
            gl.genTextures(1, &name)
            gl.bindTexture(GLConstant.texture2D, name)
            gl.texImage2D(GLConstant.texture2D, 0, GLint(bitPattern: internalFormat), GLsizei(width), GLsizei(height), 0,
                          format, type, nil)
            gl.texParameteri(GLConstant.texture2D, GLConstant.textureMinFilter, GLint(bitPattern: filter))
            gl.texParameteri(GLConstant.texture2D, GLConstant.textureMagFilter, GLint(bitPattern: filter))
            gl.texParameteri(GLConstant.texture2D, GLConstant.textureWrapS, GLint(bitPattern: GLConstant.clampToEdge))
            gl.texParameteri(GLConstant.texture2D, GLConstant.textureWrapT, GLint(bitPattern: GLConstant.clampToEdge))
            return name
        }
        colorTexture = texture(internalFormat: GLConstant.rgba8, format: GLConstant.rgba, type: GLConstant.unsignedByte,
                               filter: GLConstant.linear)
        depthTexture = texture(internalFormat: hasStencil ? GLConstant.depth24Stencil8 : GLConstant.depthComponent24,
                               format: hasStencil ? GLConstant.depthStencil : GLConstant.depthComponent,
                               type: hasStencil ? GLConstant.unsignedInt24_8 : GLConstant.unsignedInt, filter: GLConstant.nearest)
        gl.bindTexture(GLConstant.texture2D, 0)
        var previous: GLint = 0
        gl.getIntegerv(GLConstant.drawFramebufferBinding, &previous)
        gl.genFramebuffers(1, &framebuffer)
        gl.bindFramebuffer(GLConstant.framebuffer, framebuffer)
        gl.framebufferTexture2D(GLConstant.framebuffer, GLConstant.colorAttachment0, GLConstant.texture2D, colorTexture, 0)
        gl.framebufferTexture2D(GLConstant.framebuffer, GLConstant.depthAttachment, GLConstant.texture2D, depthTexture, 0)
        if hasStencil {
            gl.framebufferTexture2D(GLConstant.framebuffer, GLConstant.stencilAttachment, GLConstant.texture2D, depthTexture, 0)
        }
        let complete = gl.checkFramebufferStatus(GLConstant.framebuffer) == GLConstant.framebufferComplete
        gl.bindFramebuffer(GLConstant.framebuffer, GLuint(bitPattern: previous))
        if !complete { releaseTextures() }
        return complete
    }

    private func program(for source: String) -> Program? {
        if let known = programs[source] { return known }
        guard errors[source] == nil else { return nil }
        let header = GLShaders.header(isES: isES)
        let parsed = ShaderModifierSource(parsing: source)
        let vertex = header + """
        out vec2 v_uv;
        void main() {
            vec2 corner = vec2(float((gl_VertexID << 1) & 2), float(gl_VertexID & 2));
            v_uv = corner;
            gl_Position = vec4(corner * 2.0 - 1.0, 0.0, 1.0);
        }
        """
        let fragment = header + """
        uniform sampler2D u_sourceColor;
        uniform sampler2D u_sourceDepth;
        uniform mat4 u_projection;
        uniform mat4 u_inverseProjection;
        uniform float u_time;
        uniform vec2 u_resolution;
        \(parsed.arguments.joined(separator: "\n"))
        \(parsed.declarations)
        \(parsed.body)
        in vec2 v_uv;
        out vec4 fragColor;
        void main() {
            fragColor = postProcess(v_uv);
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
            let program = Program(name: name)
            programs[source] = program
            return program
        } catch let error as GLError {
            errors[source] = error
            return nil
        } catch {
            return nil
        }
    }

    private func releaseTextures() {
        if framebuffer != 0 { gl.deleteFramebuffers(1, &framebuffer) }
        if colorTexture != 0 { gl.deleteTextures(1, &colorTexture) }
        if depthTexture != 0 { gl.deleteTextures(1, &depthTexture) }
        framebuffer = 0
        colorTexture = 0
        depthTexture = 0
    }

    /// Frees the GL objects; call while the context is current.
    func releaseResources() {
        releaseTextures()
        for program in programs.values { gl.deleteProgram(program.name) }
        programs.removeAll()
        errors.removeAll()
        if vertexArray != 0 { gl.deleteVertexArrays?(1, &vertexArray) }
        vertexArray = 0
    }
}
