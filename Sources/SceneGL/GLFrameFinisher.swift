import SceneCore

/// Draws frames that are finished: into a framebuffer of linear light with more range than a display's, then through
/// bloom and the tone curve into the framebuffer that was bound. Where a context has no such framebuffer, it can't.
final class GLFrameFinisher {

    private struct Program {
        let name: GLuint
        var locations: [String: GLint] = [:]
    }

    /// A texture to draw into.
    private struct Layer {
        var framebuffer: GLuint = 0
        var texture: GLuint = 0
    }

    private enum Pass: Hashable {
        case bright, blur, compose
        case overlay
    }

    private let gl: GLFunctions
    private let isES: Bool
    /// What a camera does to the light, where a frame's finish has that.
    private lazy var cameraEffects = GLCameraEffects(gl: gl, isES: isES)
    private var hasCameraEffects = false
    private var programs: [Pass: Program] = [:]
    /// Whether the context turned out not to be able to.
    private var isUnsupported = false

    private var width = 0
    private var height = 0
    private var samples: GLint = 0

    /// What the frame's drawn into, multisampled as what it's for is.
    private var framebuffer: GLuint = 0
    private var color: GLuint = 0
    private var depth: GLuint = 0
    /// The finished light, without samples; the light that glows; and two for spreading it.
    private var light = Layer()
    private var glowing = Layer()
    private var glowingDepth: GLuint = 0
    private var spread = (Layer(), Layer())
    /// The finished frame, linear and as bright as it is, when it's asked for.
    private var kept = Layer()
    /// What's blended as display colours: what it's drawn into, with the frame's depth and samples, and that without.
    private var shown = Layer()
    private var shownFramebuffer: GLuint = 0
    private var shownColor: GLuint = 0
    private var vertexArray: GLuint = 0

    init(gl: GLFunctions, isES: Bool) {
        self.gl = gl
        self.isES = isES
    }

    /// Binds a framebuffer of linear light to draw into, for the one bound, which it gives; nil when there can't be.
    func begin(width: Int, height: Int, samples asked: Int) -> GLuint? {
        guard !isUnsupported, width > 0, height > 0, gl.renderbufferStorageMultisample != nil, gl.blitFramebuffer != nil else { return nil }
        var bound: GLint = 0, boundSamples: GLint = 0, most: GLint = 0
        gl.getIntegerv(GLConstant.drawFramebufferBinding, &bound)
        gl.getIntegerv(GLConstant.samples, &boundSamples)
        gl.getIntegerv(GLConstant.maxSamples, &most)
        let wanted = min(max(GLint(asked), boundSamples), max(most, 1))
        let samples = wanted > 1 ? wanted : 0
        if framebuffer == 0 || width != self.width || height != self.height || samples != self.samples {
            releaseTargets()
            self.width = width
            self.height = height
            self.samples = samples
            guard makeTargets() else {
                releaseTargets()
                isUnsupported = true
                _ = gl.getError()
                gl.bindFramebuffer(GLConstant.framebuffer, GLuint(bitPattern: bound))
                return nil
            }
        }
        gl.bindFramebuffer(GLConstant.framebuffer, framebuffer)
        return GLuint(bitPattern: bound)
    }

    /// The framebuffer frames are drawn into, whose depth a pass after them reads.
    var drawn: GLuint { framebuffer }

    /// Binds a framebuffer for draws that are blended as display colours, with the frame's depth, and gives whether it could.
    func beginShown() -> Bool {
        if shown.framebuffer == 0 {
            guard let layer = makeLayer() else { return false }
            shown = layer
            gl.genFramebuffers(1, &shownFramebuffer)
            gl.bindFramebuffer(GLConstant.framebuffer, shownFramebuffer)
            gl.genRenderbuffers(1, &shownColor)
            gl.bindRenderbuffer(GLConstant.renderbuffer, shownColor)
            gl.renderbufferStorageMultisample?(GLConstant.renderbuffer, samples, GLConstant.rgba16f, GLsizei(width), GLsizei(height))
            gl.framebufferRenderbuffer(GLConstant.framebuffer, GLConstant.colorAttachment0, GLConstant.renderbuffer, shownColor)
            for attachment in [GLConstant.depthAttachment, GLConstant.stencilAttachment] {
                gl.framebufferRenderbuffer(GLConstant.framebuffer, attachment, GLConstant.renderbuffer, depth)
            }
            gl.bindRenderbuffer(GLConstant.renderbuffer, 0)
        }
        gl.bindFramebuffer(GLConstant.framebuffer, shownFramebuffer)
        guard gl.checkFramebufferStatus(GLConstant.framebuffer) == GLConstant.framebufferComplete else {
            gl.bindFramebuffer(GLConstant.framebuffer, framebuffer)
            return false
        }
        gl.colorMask(GLConstant.true_, GLConstant.true_, GLConstant.true_, GLConstant.true_)
        gl.clearColor(0, 0, 0, 0)
        gl.clear(GLConstant.colorBufferBit)
        return true
    }

    /// Puts what was drawn since `beginShown` over the frame, which it leaves bound, with a program of its own current.
    func endShown(gamma: Float) {
        guard let blitFramebuffer = gl.blitFramebuffer else { return }
        let w = GLint(width), h = GLint(height)
        for (from, to) in [(framebuffer, light.framebuffer), (shownFramebuffer, shown.framebuffer)] {
            gl.bindFramebuffer(GLConstant.readFramebuffer, from)
            gl.bindFramebuffer(GLConstant.drawFramebuffer, to)
            blitFramebuffer(0, 0, w, h, 0, 0, w, h, GLConstant.colorBufferBit, GLConstant.nearest)
        }
        gl.colorMask(GLConstant.true_, GLConstant.true_, GLConstant.true_, GLConstant.true_)
        gl.disable(GLConstant.depthTest)
        gl.disable(GLConstant.blend)
        gl.disable(GLConstant.cullFace)
        gl.depthMask(GLConstant.false_)
        if vertexArray == 0 { gl.genVertexArrays?(1, &vertexArray) }
        gl.bindVertexArray?(vertexArray)
        draw(.overlay, into: framebuffer, from: light.texture) { location in
            gl.activeTexture(GLConstant.texture0 + 1)
            gl.bindTexture(GLConstant.texture2D, shown.texture)
            gl.activeTexture(GLConstant.texture0)
            gl.uniform1i(location("u_glow"), 1)
            gl.uniform1f(location("u_gamma"), gamma)
        }
        gl.bindVertexArray?(0)
        gl.depthMask(GLConstant.true_)
        gl.enable(GLConstant.depthTest)
    }

    /// Binds a framebuffer for the draws that glow to be drawn into, the rest black, and gives whether it could.
    func beginGlowing() -> Bool {
        if glowing.framebuffer == 0 {
            guard let layer = makeLayer(withDepth: true) else { return false }
            glowing = layer
        }
        gl.bindFramebuffer(GLConstant.framebuffer, glowing.framebuffer)
        return true
    }

    /// Finishes the frame into a framebuffer, which it leaves bound, with no program current.
    func end(into target: GLuint, finish: FrameFinish, gamma: Float, hasGlowing: Bool) {
        guard let blitFramebuffer = gl.blitFramebuffer else { return }
        gl.bindFramebuffer(GLConstant.readFramebuffer, framebuffer)
        gl.bindFramebuffer(GLConstant.drawFramebuffer, light.framebuffer)
        let w = GLint(width), h = GLint(height)
        blitFramebuffer(0, 0, w, h, 0, 0, w, h, GLConstant.colorBufferBit, GLConstant.nearest)

        gl.viewport(0, 0, w, h)
        gl.disable(GLConstant.depthTest)
        gl.disable(GLConstant.blend)
        gl.disable(GLConstant.cullFace)
        gl.depthMask(GLConstant.false_)
        if let polygonMode = gl.polygonMode { polygonMode(GLConstant.frontAndBack, GLConstant.fill) }
        if vertexArray == 0 { gl.genVertexArrays?(1, &vertexArray) }
        gl.bindVertexArray?(vertexArray)

        if let camera = finish.camera {
            hasCameraEffects = true
            cameraEffects.draw(camera, light: light.texture, width: width, height: height, into: target, gamma: gamma)
            gl.bindVertexArray?(0)
            gl.depthMask(GLConstant.true_)
            gl.enable(GLConstant.depthTest)
            return
        }

        var glow: GLuint?
        if let bloom = finish.bloom, bloom.strength != 0, makeSpread() {
            let (deviation, gain) = bloom.spread(width: width, height: height)
            draw(.bright, into: spread.0.framebuffer, from: hasGlowing ? glowing.texture : light.texture) { location in
                gl.uniform1f(location("u_threshold"), bloom.threshold)
            }
            draw(.blur, into: spread.1.framebuffer, from: spread.0.texture) { location in
                vector2(location("u_step"), 1 / Float(width), 0)
                gl.uniform1f(location("u_deviation"), deviation.x)
            }
            draw(.blur, into: spread.0.framebuffer, from: spread.1.texture) { location in
                vector2(location("u_step"), 0, 1 / Float(height))
                gl.uniform1f(location("u_deviation"), deviation.y)
            }
            glow = spread.0.texture
            glowStrength = bloom.strength * gain
        }
        func compose(into target: GLuint, gamma: Float, brightest: Float) {
            draw(.compose, into: target, from: light.texture) { location in
                gl.activeTexture(GLConstant.texture0 + 1)
                gl.bindTexture(GLConstant.texture2D, glow ?? light.texture)
                gl.activeTexture(GLConstant.texture0)
                gl.uniform1i(location("u_glow"), 1)
                gl.uniform1f(location("u_glowStrength"), glow == nil ? 0 : glowStrength)
                gl.uniform1i(location("u_hasTone"), finish.toneCurve == nil ? 0 : 1)
                gl.uniform1f(location("u_gamma"), gamma)
                gl.uniform1f(location("u_brightest"), brightest)
                GLShaders.setTone((finish.toneCurve ?? ToneCurve()).pieces, gl, location: location)
            }
        }
        if finish.keepsLight {
            if kept.framebuffer == 0, let layer = makeLayer() { kept = layer }
            if kept.framebuffer != 0 { compose(into: kept.framebuffer, gamma: 1, brightest: 65504) }
        }
        compose(into: target, gamma: gamma, brightest: 1)
        gl.bindVertexArray?(0)
        gl.depthMask(GLConstant.true_)
        gl.enable(GLConstant.depthTest)
    }

    private var glowStrength: Float = 0

    /// The framebuffer the last frame was kept in; 0 for none.
    var keptFramebuffer: GLuint { kept.framebuffer }

    /// The last frame that was kept, rows from the top; nil for none.
    func readKept(width: Int, height: Int) -> ImageBuffer? {
        guard kept.framebuffer != 0, width <= self.width, height <= self.height else { return nil }
        var bound: GLint = 0
        gl.getIntegerv(GLConstant.drawFramebufferBinding, &bound)
        gl.bindFramebuffer(GLConstant.framebuffer, kept.framebuffer)
        defer { gl.bindFramebuffer(GLConstant.framebuffer, GLuint(bitPattern: bound)) }
        var bottomUp = [Float](repeating: 0, count: width * height * 4)
        gl.pixelStorei(GLConstant.packAlignment, 1)
        bottomUp.withUnsafeMutableBytes {
            gl.readPixels(0, 0, GLsizei(width), GLsizei(height), GLConstant.rgba, GLConstant.float, $0.baseAddress)
        }
        var pixels = [UInt8]()
        pixels.reserveCapacity(width * height * 16)
        bottomUp.withUnsafeBytes { bytes in
            for row in (0..<height).reversed() { pixels.append(contentsOf: bytes[row * width * 16 ..< (row + 1) * width * 16]) }
        }
        return ImageBuffer(width: width, height: height, format: .rgba32Float, pixels: pixels)
    }

    private func vector2(_ location: GLint, _ x: Float, _ y: Float) {
        [x, y].withUnsafeBufferPointer { gl.uniform2fv(location, 1, $0.baseAddress) }
    }

    private func draw(_ pass: Pass, into framebuffer: GLuint, from texture: GLuint, _ set: ((String) -> GLint) -> Void) {
        guard var program = program(for: pass) else { return }
        gl.bindFramebuffer(GLConstant.framebuffer, framebuffer)
        gl.useProgram(program.name)
        gl.activeTexture(GLConstant.texture0)
        gl.bindTexture(GLConstant.texture2D, texture)
        func location(_ name: String) -> GLint {
            if let known = program.locations[name] { return known }
            let found = gl.getUniformLocation(program.name, name)
            program.locations[name] = found
            return found
        }
        gl.uniform1i(location("u_light"), 0)
        set(location)
        programs[pass] = program
        gl.drawArrays(GLConstant.triangles, 0, 3)
    }

    // MARK: Targets

    private func makeTargets() -> Bool {
        gl.genFramebuffers(1, &framebuffer)
        gl.bindFramebuffer(GLConstant.framebuffer, framebuffer)
        func storage(_ format: GLenum, _ name: inout GLuint, _ attachments: [GLenum]) {
            gl.genRenderbuffers(1, &name)
            gl.bindRenderbuffer(GLConstant.renderbuffer, name)
            gl.renderbufferStorageMultisample?(GLConstant.renderbuffer, samples, format, GLsizei(width), GLsizei(height))
            for attachment in attachments {
                gl.framebufferRenderbuffer(GLConstant.framebuffer, attachment, GLConstant.renderbuffer, name)
            }
        }
        storage(GLConstant.rgba16f, &color, [GLConstant.colorAttachment0])
        // With a stencil, which portals are drawn by.
        storage(GLConstant.depth24Stencil8, &depth, [GLConstant.depthAttachment, GLConstant.stencilAttachment])
        gl.bindRenderbuffer(GLConstant.renderbuffer, 0)
        guard gl.checkFramebufferStatus(GLConstant.framebuffer) == GLConstant.framebufferComplete, let layer = makeLayer() else { return false }
        light = layer
        return true
    }

    private func makeSpread() -> Bool {
        if spread.0.framebuffer != 0 { return true }
        guard let first = makeLayer() else { return false }
        spread.0 = first
        guard let second = makeLayer() else { return false }
        spread.1 = second
        return true
    }

    private func makeLayer(withDepth: Bool = false) -> Layer? {
        var layer = Layer()
        gl.genTextures(1, &layer.texture)
        gl.bindTexture(GLConstant.texture2D, layer.texture)
        gl.texImage2D(GLConstant.texture2D, 0, GLint(bitPattern: GLConstant.rgba16f), GLsizei(width), GLsizei(height), 0,
                      GLConstant.rgba, GLConstant.float, nil)
        for name in [GLConstant.textureMinFilter, GLConstant.textureMagFilter] {
            gl.texParameteri(GLConstant.texture2D, name, GLint(bitPattern: GLConstant.nearest))
        }
        for name in [GLConstant.textureWrapS, GLConstant.textureWrapT] {
            gl.texParameteri(GLConstant.texture2D, name, GLint(bitPattern: GLConstant.clampToEdge))
        }
        gl.bindTexture(GLConstant.texture2D, 0)
        gl.genFramebuffers(1, &layer.framebuffer)
        gl.bindFramebuffer(GLConstant.framebuffer, layer.framebuffer)
        gl.framebufferTexture2D(GLConstant.framebuffer, GLConstant.colorAttachment0, GLConstant.texture2D, layer.texture, 0)
        if withDepth {
            gl.genRenderbuffers(1, &glowingDepth)
            gl.bindRenderbuffer(GLConstant.renderbuffer, glowingDepth)
            gl.renderbufferStorageMultisample?(GLConstant.renderbuffer, 0, GLConstant.depth24Stencil8, GLsizei(width), GLsizei(height))
            for attachment in [GLConstant.depthAttachment, GLConstant.stencilAttachment] {
                gl.framebufferRenderbuffer(GLConstant.framebuffer, attachment, GLConstant.renderbuffer, glowingDepth)
            }
            gl.bindRenderbuffer(GLConstant.renderbuffer, 0)
        }
        guard gl.checkFramebufferStatus(GLConstant.framebuffer) == GLConstant.framebufferComplete else {
            delete(&layer)
            return nil
        }
        return layer
    }

    private func delete(_ layer: inout Layer) {
        if layer.framebuffer != 0 { gl.deleteFramebuffers(1, &layer.framebuffer) }
        if layer.texture != 0 { gl.deleteTextures(1, &layer.texture) }
        layer = Layer()
    }

    private func releaseTargets() {
        if framebuffer != 0 { gl.deleteFramebuffers(1, &framebuffer) }
        if color != 0 { gl.deleteRenderbuffers(1, &color) }
        if depth != 0 { gl.deleteRenderbuffers(1, &depth) }
        if glowingDepth != 0 { gl.deleteRenderbuffers(1, &glowingDepth) }
        framebuffer = 0
        color = 0
        depth = 0
        glowingDepth = 0
        if shownFramebuffer != 0 { gl.deleteFramebuffers(1, &shownFramebuffer) }
        if shownColor != 0 { gl.deleteRenderbuffers(1, &shownColor) }
        shownFramebuffer = 0
        shownColor = 0
        delete(&shown)
        delete(&light)
        delete(&glowing)
        delete(&kept)
        delete(&spread.0)
        delete(&spread.1)
    }

    /// Frees the GL objects; call while the context is current.
    func releaseResources() {
        releaseTargets()
        if hasCameraEffects { cameraEffects.releaseResources() }
        hasCameraEffects = false
        for program in programs.values { gl.deleteProgram(program.name) }
        programs.removeAll()
        if vertexArray != 0 { gl.deleteVertexArrays?(1, &vertexArray) }
        vertexArray = 0
    }

    // MARK: Programs

    private func program(for pass: Pass) -> Program? {
        if let known = programs[pass] { return known }
        let body: String = switch pass {
        case .bright: """
            uniform float u_threshold;
            void main() {
                vec3 light = texture(u_light, v_uv).rgb;
                o_color = vec4(max(light.r, max(light.g, light.b)) >= u_threshold ? light : vec3(0.0), 1.0);
            }
            """
        case .blur: """
            uniform vec2 u_step;
            uniform float u_deviation;
            void main() {
                vec3 sum = vec3(0.0);
                float total = 0.0;
                int reach = int(ceil(u_deviation * 3.0));
                for (int i = -reach; i <= reach; i++) {
                    float x = float(i);
                    float weight = exp(-0.5 * x * x / (u_deviation * u_deviation));
                    vec2 uv = v_uv + u_step * x;
                    total += weight;
                    // Nothing glows from outside the picture.
                    if (uv.x >= 0.0 && uv.y >= 0.0 && uv.x <= 1.0 && uv.y <= 1.0) sum += texture(u_light, uv).rgb * weight;
                }
                o_color = vec4(sum / total, 1.0);
            }
            """
        case .overlay: """
            uniform sampler2D u_glow;
            uniform float u_gamma;
            void main() {
                vec4 over = texture(u_glow, v_uv);
                if (over.a == 0.0) discard;
                vec4 frame = texture(u_light, v_uv);
                vec3 color = over.rgb + sign(frame.rgb) * pow(abs(frame.rgb), vec3(1.0 / u_gamma)) * (1.0 - over.a);
                o_color = vec4(sign(color) * pow(abs(color), vec3(u_gamma)), over.a + frame.a * (1.0 - over.a));
            }
            """
        case .compose: """
            uniform sampler2D u_glow;
            uniform float u_glowStrength;
            uniform int u_hasTone;
            uniform float u_gamma;
            uniform float u_brightest;
            \(GLShaders.toneFunctions)
            void main() {
                vec4 frame = texture(u_light, v_uv);
                vec3 glow = u_glowStrength == 0.0 ? vec3(0.0) : texture(u_glow, v_uv).rgb * u_glowStrength;
                vec3 color = frame.rgb + glow;
                if (u_hasTone != 0) color = tone(color);
                color = clamp(color, vec3(0.0), vec3(u_brightest));
                // What glows over nothing shows, as much as it's bright.
                float alpha = max(frame.a, min(max(glow.r, max(glow.g, glow.b)), 1.0));
                o_color = vec4(pow(color, vec3(1.0 / u_gamma)), alpha);
            }
            """
        }
        let header = GLShaders.header(isES: isES)
        let vertex = header + """
        out vec2 v_uv;
        void main() {
            vec2 corner = vec2(float((gl_VertexID << 1) & 2), float(gl_VertexID & 2));
            v_uv = corner;
            gl_Position = vec4(corner * 2.0 - 1.0, 0.0, 1.0);
        }
        """
        let fragment = header + "uniform sampler2D u_light;\nin vec2 v_uv;\nout vec4 o_color;\n" + body
        guard let vertexShader = try? OpenGLRenderer.compile(gl, GLConstant.vertexShader, vertex) else { return nil }
        guard let fragmentShader = try? OpenGLRenderer.compile(gl, GLConstant.fragmentShader, fragment) else {
            gl.deleteShader(vertexShader)
            return nil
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
            gl.deleteProgram(name)
            return nil
        }
        let made = Program(name: name)
        programs[pass] = made
        return made
    }
}
