import SceneCore

/// Draws what a camera does to a frame's light, `CameraEffects`, from a texture of the light into a framebuffer. It needs
/// framebuffers with more range than a display's.
final class GLCameraEffects {

    private struct Program {
        let name: GLuint
        var locations: [String: GLint] = [:]
    }

    /// A texture to draw into, read smoothly.
    private struct Layer {
        var framebuffer: GLuint = 0
        var texture: GLuint = 0
        var width = 0
        var height = 0
    }

    private enum Pass: Hashable {
        case logarithm, average, adapt, bright, halve, blur, compose
    }

    private let gl: GLFunctions
    private let isES: Bool
    private var programs: [Pass: Program] = [:]
    private var width = 0
    private var height = 0

    /// The logarithm of the frame's light at 256 by 256 places, and averages of sixteen at a time down to one. Mipmaps
    /// would be drivers' own averages, and not every backend makes them of what's been drawn.
    private var averages: [Layer] = []
    /// The light the exposure has adapted to, in one pixel: this frame's and the last's.
    private var adapted = (Layer(), Layer())
    private var hasAdapted = false
    /// What blooms, at half the frame's size and at a quarter, each with one to blur it by.
    private var blooming = [(Layer, Layer)]()
    private var grain: GLuint = 0
    private var grading: GLuint = 0
    private var gradingImage: ImageBuffer?

    init(gl: GLFunctions, isES: Bool) {
        self.gl = gl
        self.isES = isES
    }

    /// Draws the light into a framebuffer of its size, as it's shown. Nothing may be tested, blended or culled, and a
    /// vertex array must be bound; the framebuffer's left bound, with a program of its own current.
    func draw(_ effects: CameraEffects, light: GLuint, width: Int, height: Int, into target: GLuint, gamma: Float) {
        if width != self.width || height != self.height {
            releaseTargets()
            self.width = width
            self.height = height
        }
        let adapts = effects.adaptsExposure && adapt(effects, light: light)
        if !adapts { hasAdapted = false }
        let levels = effects.blooms ? bloom(effects, light: light, adapts: adapts) : 0
        // The cube's as many squares as it's high.
        let cube = effects.colorGrading.flatMap { $0.height > 1 && $0.width == $0.height * $0.height ? $0 : nil }
        if let cube { prepareGrading(cube) }
        if effects.grainIntensity != 0, grain == 0 { makeGrain() }

        gl.viewport(0, 0, GLsizei(width), GLsizei(height))
        draw(.compose, into: target) { location in
            bind(light, to: 0, location("u_light"))
            setExposure(effects, adapts: adapts, unit: 1, location)
            bind(levels > 0 ? blooming[0].0.texture : light, to: 2, location("u_bloom"))
            bind(levels > 1 ? blooming[1].0.texture : light, to: 3, location("u_wideBloom"))
            bind(cube == nil ? light : grading, to: 4, location("u_grading"))
            bind(effects.grainIntensity == 0 ? light : grain, to: 5, location("u_grain"))
            gl.activeTexture(GLConstant.texture0)
            vector(location("u_size"), [Float(width), Float(height)])
            vector(location("u_bloomIntensity"), [levels > 0 ? effects.bloomIntensity : 0, levels > 1 ? effects.bloomIntensity : 0])
            vector(location("u_fringe"), [effects.colorFringeStrength, effects.colorFringeIntensity])
            let balance = effects.whiteBalance ?? (SIMD3(1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 0, 1))
            for (name, column) in [("u_balanceRed", balance.0), ("u_balanceGreen", balance.1), ("u_balanceBlue", balance.2)] {
                vector(location(name), [column.x, column.y, column.z])
            }
            gl.uniform1i(location("u_wantsHDR"), effects.wantsHDR ? 1 : 0)
            gl.uniform1f(location("u_contrast"), effects.contrast)
            gl.uniform1f(location("u_saturation"), effects.saturation)
            vector(location("u_cube"), [Float(cube?.height ?? 0), effects.colorGradingIntensity])
            vector(location("u_vignette"), [effects.vignettingPower, effects.vignettingIntensity])
            vector(location("u_grainSettings"), [effects.grainIntensity, max(effects.grainScale, 1e-3), effects.grainIsColored ? 1 : 0])
            gl.uniform1f(location("u_gamma"), gamma)
        }
    }

    // MARK: Exposure

    /// Moves the light the exposure's adapted to on by a frame, and gives whether it could.
    private func adapt(_ effects: CameraEffects, light: GLuint) -> Bool {
        while averages.count < 5 {
            let side = 256 >> (averages.count * 2)
            guard let layer = makeLayer(side, side) else { return false }
            averages.append(layer)
        }
        if adapted.0.framebuffer == 0 {
            guard let first = makeLayer(1, 1) else { return false }
            adapted.0 = first
        }
        if adapted.1.framebuffer == 0 {
            guard let second = makeLayer(1, 1) else { return false }
            adapted.1 = second
        }
        draw(.logarithm, into: averages[0]) { bind(light, to: 0, $0("u_light")) }
        for index in 1..<averages.count {
            draw(.average, into: averages[index]) { bind(averages[index - 1].texture, to: 0, $0("u_light")) }
        }
        adapted = (adapted.1, adapted.0)
        draw(.adapt, into: adapted.0) { location in
            bind(averages[4].texture, to: 0, location("u_light"))
            bind(adapted.1.texture, to: 1, location("u_adapted"))
            gl.activeTexture(GLConstant.texture0)
            gl.uniform1i(location("u_hasAdapted"), hasAdapted ? 1 : 0)
            // SceneKit's goes on by a sixtieth of a second a frame, however long they take.
            vector(location("u_steps"), [1 - Elementary.pow(2.7182818, -effects.exposureAdaptationBrighteningSpeedFactor / 60),
                                         1 - Elementary.pow(2.7182818, -effects.exposureAdaptationDarkeningSpeedFactor / 60)])
        }
        hasAdapted = true
        return true
    }

    private func setExposure(_ effects: CameraEffects, adapts: Bool, unit: GLenum, _ location: (String) -> GLint) {
        bind(adapts ? adapted.0.texture : 0, to: unit, location("u_adapted"))
        gl.uniform1i(location("u_adapts"), adapts ? 1 : 0)
        gl.uniform1f(location("u_exposure"), adapts ? Elementary.pow(2, effects.exposureOffset) : effects.fixedExposure)
        vector(location("u_adaptation"), [effects.averageGray, effects.minimumExposure, effects.maximumExposure])
        gl.uniform1f(location("u_whitePoint"), max(effects.whitePoint, 1e-3))
    }

    // MARK: Bloom

    /// Spreads what's bright, and gives the number of sizes it's spread at.
    private func bloom(_ effects: CameraEffects, light: GLuint, adapts: Bool) -> Int {
        let wanted = effects.bloomIterationCount > 1 ? 2 : 1
        while blooming.count < wanted {
            let divisor = 2 << blooming.count
            guard let first = makeLayer((width + divisor - 1) / divisor, (height + divisor - 1) / divisor) else { break }
            guard let second = makeLayer(first.width, first.height) else {
                var first = first
                delete(&first)
                break
            }
            blooming.append((first, second))
        }
        let levels = min(wanted, blooming.count)
        guard levels > 0 else { return 0 }
        draw(.bright, into: blooming[0].0) { location in
            bind(light, to: 0, location("u_light"))
            setExposure(effects, adapts: adapts, unit: 1, location)
            gl.activeTexture(GLConstant.texture0)
            gl.uniform1f(location("u_threshold"), max(effects.bloomThreshold, 0))
        }
        if levels > 1 {
            draw(.halve, into: blooming[1].0) { bind(blooming[0].0.texture, to: 0, $0("u_light")) }
        }
        // What's too wide to see the shape of isn't worth more samples.
        let radius = min(max(effects.bloomBlurRadius, 0), 128)
        for level in 0..<levels {
            // As far in each, in the frame's pixels, but for a little more that SceneKit's smaller one spreads.
            let deviation = (radius * radius + (level == 0 ? 0 : 4)).squareRoot() / Float(2 << level)
            guard deviation > 0 else { continue }
            let (first, second) = blooming[level]
            for (source, target, step) in [(first, second, [1 / Float(first.width), 0]), (second, first, [0, 1 / Float(first.height)])] {
                draw(.blur, into: target) { location in
                    bind(source.texture, to: 0, location("u_light"))
                    vector(location("u_step"), step)
                    gl.uniform1f(location("u_deviation"), deviation)
                }
            }
        }
        return levels
    }

    // MARK: Textures

    private func prepareGrading(_ image: ImageBuffer) {
        guard grading == 0 || image != gradingImage else { return }
        gradingImage = image
        if grading == 0 { gl.genTextures(1, &grading) }
        // Its colours are used as the numbers they are, with no gamma.
        upload(GLLightImages.texels(of: image), width: image.width, height: image.height, to: grading, wrap: GLConstant.clampToEdge)
    }

    /// Specks to lay over the frame, the same on every machine: three numbers a pixel, about 0, which spread as much as
    /// SceneKit's were measured to. Its own picture of them isn't copied.
    private func makeGrain() {
        let side = 128
        var state: UInt32 = 0x9E37_79B9
        func uniform() -> Float {
            state ^= state << 13
            state ^= state >> 17
            state ^= state << 5
            return Float(state >> 8) / Float(1 << 24) - 0.5
        }
        // Four even numbers' sum is close to a Gaussian, and its deviation is √⅓.
        let texels = (0 ..< side * side * 4).map { _ in (uniform() + uniform() + uniform() + uniform()) * 1.7320508 * 0.2345 }
        gl.genTextures(1, &grain)
        upload(texels, width: side, height: side, to: grain, wrap: GLConstant.repeat_)
    }

    private func upload(_ texels: [Float], width: Int, height: Int, to texture: GLuint, wrap: GLenum) {
        gl.activeTexture(GLConstant.texture0)
        gl.bindTexture(GLConstant.texture2D, texture)
        gl.pixelStorei(GLConstant.unpackAlignment, 4)
        texels.withUnsafeBytes {
            gl.texImage2D(GLConstant.texture2D, 0, GLint(bitPattern: GLConstant.rgba16f), GLsizei(width), GLsizei(height), 0,
                          GLConstant.rgba, GLConstant.float, $0.baseAddress)
        }
        setSampling(wrap: wrap)
    }

    private func setSampling(wrap: GLenum) {
        gl.texParameteri(GLConstant.texture2D, GLConstant.textureMinFilter, GLint(bitPattern: GLConstant.linear))
        gl.texParameteri(GLConstant.texture2D, GLConstant.textureMagFilter, GLint(bitPattern: GLConstant.linear))
        gl.texParameteri(GLConstant.texture2D, GLConstant.textureWrapS, GLint(bitPattern: wrap))
        gl.texParameteri(GLConstant.texture2D, GLConstant.textureWrapT, GLint(bitPattern: wrap))
    }

    // MARK: Targets

    private func makeLayer(_ width: Int, _ height: Int) -> Layer? {
        var layer = Layer(width: width, height: height)
        gl.activeTexture(GLConstant.texture0)
        gl.genTextures(1, &layer.texture)
        gl.bindTexture(GLConstant.texture2D, layer.texture)
        gl.texImage2D(GLConstant.texture2D, 0, GLint(bitPattern: GLConstant.rgba16f), GLsizei(width), GLsizei(height), 0,
                      GLConstant.rgba, GLConstant.float, nil)
        setSampling(wrap: GLConstant.clampToEdge)
        gl.genFramebuffers(1, &layer.framebuffer)
        gl.bindFramebuffer(GLConstant.framebuffer, layer.framebuffer)
        gl.framebufferTexture2D(GLConstant.framebuffer, GLConstant.colorAttachment0, GLConstant.texture2D, layer.texture, 0)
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

    /// Frees what's as large as the frame. What the exposure has adapted to stays.
    private func releaseTargets() {
        for index in blooming.indices {
            delete(&blooming[index].0)
            delete(&blooming[index].1)
        }
        blooming.removeAll()
    }

    /// Frees the GL objects; call while the context is current.
    func releaseResources() {
        releaseTargets()
        for index in averages.indices { delete(&averages[index]) }
        averages.removeAll()
        delete(&adapted.0)
        delete(&adapted.1)
        hasAdapted = false
        for program in programs.values { gl.deleteProgram(program.name) }
        programs.removeAll()
        if grain != 0 { gl.deleteTextures(1, &grain) }
        if grading != 0 { gl.deleteTextures(1, &grading) }
        grain = 0
        grading = 0
        gradingImage = nil
        width = 0
        height = 0
    }

    // MARK: Drawing

    private func vector(_ location: GLint, _ values: [Float]) {
        values.withUnsafeBufferPointer {
            if values.count == 2 { gl.uniform2fv(location, 1, $0.baseAddress) } else { gl.uniform3fv(location, 1, $0.baseAddress) }
        }
    }

    private func bind(_ texture: GLuint, to unit: GLenum, _ location: GLint) {
        gl.activeTexture(GLConstant.texture0 + unit)
        gl.bindTexture(GLConstant.texture2D, texture)
        gl.uniform1i(location, GLint(unit))
    }

    private func draw(_ pass: Pass, into layer: Layer, _ set: ((String) -> GLint) -> Void) {
        gl.viewport(0, 0, GLsizei(layer.width), GLsizei(layer.height))
        draw(pass, into: layer.framebuffer, set)
    }

    private func draw(_ pass: Pass, into framebuffer: GLuint, _ set: ((String) -> GLint) -> Void) {
        guard var program = programs[pass] ?? makeProgram(pass) else { return }
        gl.bindFramebuffer(GLConstant.framebuffer, framebuffer)
        gl.useProgram(program.name)
        func location(_ name: String) -> GLint {
            if let known = program.locations[name] { return known }
            let found = gl.getUniformLocation(program.name, name)
            program.locations[name] = found
            return found
        }
        set(location)
        programs[pass] = program
        gl.drawArrays(GLConstant.triangles, 0, 3)
    }

    // MARK: Programs

    private static let luminance = """
        float luminance(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }

        """

    /// The light that's been adapted to is kept as its logarithm, to base 2, in two parts: a half float is too coarse for
    /// the small steps it takes.
    private static let exposure = """
        uniform sampler2D u_adapted;
        uniform int u_adapts;
        uniform float u_exposure;
        uniform vec3 u_adaptation;
        uniform float u_whitePoint;
        float exposure() {
            if (u_adapts == 0) return u_exposure;
            vec2 parts = texelFetch(u_adapted, ivec2(0), 0).rg;
            float stops = log2(max(u_adaptation.x, 1e-6)) - parts.r - parts.g;
            return u_exposure * exp2(clamp(stops, u_adaptation.y, u_adaptation.z));
        }

        """

    private static func body(_ pass: Pass) -> String {
        switch pass {
        case .logarithm: luminance + """
            void main() {
                // Sixteen places in the part of the frame each of these covers.
                ivec2 corner = ivec2(gl_FragCoord.xy) * 4;
                vec2 size = vec2(textureSize(u_light, 0));
                float sum = 0.0;
                for (int i = 0; i < 16; i++) {
                    vec2 place = (vec2(corner + ivec2(i % 4, i / 4)) + 0.5) / 1024.0;
                    sum += log(1.0 + max(luminance(texelFetch(u_light, ivec2(place * size), 0).rgb), 0.0));
                }
                o_color = vec4(sum / 16.0, 0.0, 0.0, 1.0);
            }
            """
        case .average: """
            void main() {
                ivec2 corner = ivec2(gl_FragCoord.xy) * 4;
                float sum = 0.0;
                for (int i = 0; i < 16; i++) sum += texelFetch(u_light, corner + ivec2(i % 4, i / 4), 0).r;
                o_color = vec4(sum / 16.0, 0.0, 0.0, 1.0);
            }
            """
        case .adapt: """
            uniform sampler2D u_adapted;
            uniform int u_hasAdapted;
            uniform vec2 u_steps;
            void main() {
                float average = exp(texelFetch(u_light, ivec2(0), 0).r) - 1.0;
                vec2 parts = texelFetch(u_adapted, ivec2(0), 0).rg;
                float last = u_hasAdapted == 0 ? 0.18 : exp2(parts.r + parts.g);
                float next = mix(last, average, average < last ? u_steps.x : u_steps.y);
                float stops = log2(max(next, 1e-6));
                float coarse = floor(stops * 16.0) / 16.0;
                o_color = vec4(coarse, stops - coarse, 0.0, 1.0);
            }
            """
        case .bright: luminance + exposure + """
            uniform float u_threshold;
            void main() {
                // The four pixels each of these covers.
                ivec2 corner = ivec2(gl_FragCoord.xy) * 2, last = textureSize(u_light, 0) - 1;
                vec3 light = (texelFetch(u_light, min(corner, last), 0).rgb + texelFetch(u_light, min(corner + ivec2(1, 0), last), 0).rgb
                    + texelFetch(u_light, min(corner + ivec2(0, 1), last), 0).rgb + texelFetch(u_light, min(corner + ivec2(1, 1), last), 0).rgb) * 0.25;
                light *= exposure();
                float bright = luminance(light), over = max(bright - u_threshold, 0.0);
                float weight = 2.0 * over * (1.0 + over / (u_whitePoint * u_whitePoint));
                // The more light, the closer it comes to as much as shows.
                o_color = vec4(over > 0.0 ? light * (weight / (1.0 + weight) / bright) : vec3(0.0), 1.0);
            }
            """
        case .halve: """
            void main() { o_color = vec4(texture(u_light, v_uv).rgb, 1.0); }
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
                    total += weight;
                    sum += texture(u_light, v_uv + u_step * x).rgb * weight;
                }
                o_color = vec4(sum / total, 1.0);
            }
            """
        case .compose: luminance + exposure + """
            uniform sampler2D u_bloom;
            uniform sampler2D u_wideBloom;
            uniform sampler2D u_grading;
            uniform sampler2D u_grain;
            uniform vec2 u_size;
            uniform vec2 u_bloomIntensity;
            uniform vec2 u_fringe;
            uniform vec3 u_balanceRed;
            uniform vec3 u_balanceGreen;
            uniform vec3 u_balanceBlue;
            uniform int u_wantsHDR;
            uniform float u_contrast;
            uniform float u_saturation;
            uniform vec2 u_cube;
            uniform vec2 u_vignette;
            uniform vec3 u_grainSettings;
            uniform float u_gamma;

            // The light some pixels to the right, between the two it falls on.
            vec3 lightBeside(float pixels) {
                ivec2 place = ivec2(gl_FragCoord.xy);
                float x = float(place.x) + pixels, left = floor(x);
                int last = int(u_size.x) - 1;
                return mix(texelFetch(u_light, ivec2(clamp(int(left), 0, last), place.y), 0).rgb,
                           texelFetch(u_light, ivec2(clamp(int(left) + 1, 0, last), place.y), 0).rgb, x - left);
            }

            vec3 graded(vec3 c) {
                float side = u_cube.x;
                // Not scaled to the middles of the first and last colours, as SceneKit's isn't.
                vec3 at = clamp(c * side, 0.5, side - 0.5);
                float slice = at.b - 0.5, below = floor(slice);
                vec2 place = vec2(at.r / (side * side), at.g / side);
                vec3 first = textureLod(u_grading, place + vec2(below / side, 0.0), 0.0).rgb;
                vec3 second = textureLod(u_grading, place + vec2(min(below + 1.0, side - 1.0) / side, 0.0), 0.0).rgb;
                return mix(first, second, slice - below);
            }

            vec3 grain() {
                vec2 at = gl_FragCoord.xy / u_grainSettings.y - 0.5;
                vec2 between = fract(at);
                ivec2 a = ivec2(floor(at)) & 127, b = (a + 1) & 127;
                vec3 specks = mix(mix(texelFetch(u_grain, a, 0).rgb, texelFetch(u_grain, ivec2(b.x, a.y), 0).rgb, between.x),
                                  mix(texelFetch(u_grain, ivec2(a.x, b.y), 0).rgb, texelFetch(u_grain, b, 0).rgb, between.x), between.y);
                // As strong between specks as on them.
                vec2 spread = between * between + (1.0 - between) * (1.0 - between);
                specks /= sqrt(spread.x * spread.y);
                return u_grainSettings.z != 0.0 ? specks : specks.rrr;
            }

            void main() {
                vec4 frame = texelFetch(u_light, ivec2(gl_FragCoord.xy), 0);
                vec3 color = frame.rgb;
                vec2 away = v_uv - 0.5;
                if (u_fringe.x != 0.0) {
                    float pixels = 16.0 * u_fringe.x * dot(away, away);
                    color.r = mix(color.r, lightBeside(pixels).r, u_fringe.y);
                    color.b = mix(color.b, lightBeside(-pixels).b, u_fringe.y);
                }
                color *= exposure();
                color = u_balanceRed * color.r + u_balanceGreen * color.g + u_balanceBlue * color.b;
                if (u_wantsHDR != 0) {
                    color *= (1.0 + color / (u_whitePoint * u_whitePoint)) / max(1.0 + color, vec3(1e-3));
                }
                if (u_contrast != 0.0) {
                    color = clamp(color, 0.0, 1.0);
                    color = mix(color, color * color * (3.0 - 2.0 * color), 0.5 * u_contrast);
                }
                float glowing = 0.0;
                if (u_bloomIntensity.x != 0.0) {
                    vec2 at = gl_FragCoord.xy * 0.5;
                    vec3 glow = texture(u_bloom, at / vec2(textureSize(u_bloom, 0))).rgb * u_bloomIntensity.x;
                    if (u_bloomIntensity.y != 0.0) {
                        glow += texture(u_wideBloom, at * 0.5 / vec2(textureSize(u_wideBloom, 0))).rgb * u_bloomIntensity.y;
                    }
                    color += glow;
                    glowing = clamp(max(glow.r, max(glow.g, glow.b)), 0.0, 1.0);
                }
                if (u_cube.x > 0.0) color = mix(color, graded(color), u_cube.y);
                if (u_saturation != 1.0) color = mix(vec3(luminance(color)), color, u_saturation);
                if (u_vignette.x != 0.0) {
                    vec2 edge = v_uv * (1.0 - v_uv);
                    color *= mix(1.0, pow(max(16.0 * edge.x * edge.y, 0.0), u_vignette.x), u_vignette.y);
                }
                if (u_grainSettings.x != 0.0) {
                    float dark = 1.0 - sqrt(clamp(luminance(color), 0.0, 1.0));
                    color += color * grain() * (u_grainSettings.x * dark);
                }
                // What glows over nothing shows, as much as it's bright.
                o_color = vec4(pow(clamp(color, 0.0, 1.0), vec3(1.0 / u_gamma)), max(frame.a, glowing));
            }
            """
        }
    }

    private func makeProgram(_ pass: Pass) -> Program? {
        let header = GLShaders.header(isES: isES)
        let vertex = header + """
            out vec2 v_uv;
            void main() {
                vec2 corner = vec2(float((gl_VertexID << 1) & 2), float(gl_VertexID & 2));
                v_uv = corner;
                gl_Position = vec4(corner * 2.0 - 1.0, 0.0, 1.0);
            }
            """
        let fragment = header + "uniform sampler2D u_light;\nin vec2 v_uv;\nout vec4 o_color;\n" + Self.body(pass)
        guard let vertexShader = try? OpenGLRenderer.compile(gl, GLConstant.vertexShader, vertex) else { return nil }
        defer { gl.deleteShader(vertexShader) }
        guard let fragmentShader = try? OpenGLRenderer.compile(gl, GLConstant.fragmentShader, fragment) else { return nil }
        defer { gl.deleteShader(fragmentShader) }
        let name = gl.createProgram()
        gl.attachShader(name, vertexShader)
        gl.attachShader(name, fragmentShader)
        gl.linkProgram(name)
        var status: GLint = 0
        gl.getProgramiv(name, GLConstant.linkStatus, &status)
        guard status != 0 else {
            gl.deleteProgram(name)
            return nil
        }
        return Program(name: name)
    }
}
