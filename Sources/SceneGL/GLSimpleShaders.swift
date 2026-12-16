import SceneCore

/// The programs of `OpenGLRenderer.Shading.simple`: for graphics hardware whose programs are short and can't branch,
/// such as ATI's R300 (Radeon 9500 to X600), which Mesa's r300 driver gives OpenGL ES 2.0. There a fragment program has
/// at most 64 arithmetic instructions, with no loops, branches or derivatives, and one over the limit draws black; a
/// vertex program has 256 instructions. (Mesa's `r300_screen.c`, `r300_init_shader_caps`.)
///
/// So each kind of draw has a program of its own, with the choices made here rather than as it runs: a line for each
/// light, and nothing for what the material hasn't got. Lights are worked out at the vertices, as QuickDraw 3D's own
/// renderers did, and the fragment program only reads the texture, puts the two together and runs the material's
/// fragment modifier, such as fog.
enum GLSimpleShaders {

    /// What programs differ by.
    struct Key: Hashable {

        enum Alpha: Hashable {
            case blend, opaque, mask
        }

        /// Whether it's lit at all, and whether with highlights.
        var isLit = false
        var hasHighlights = false
        /// Whether each side is lit as it faces, rather than both as the front is.
        var isTwoSided = false
        /// Light that a texture doesn't tint.
        var hasEmission = false
        /// The texture coordinates its diffuse texture is read with, or nil with none.
        var textureChannel: Int?
        var alpha = Alpha.blend
        /// Whether colours are linear, and written as sRGB.
        var isLinear = false
        /// The lights, in order, when it's lit.
        var lights: [Light] = []
        /// The material's fragment modifier, which can read `_output.color`, `v_worldPosition`, `u_cameraPosition` and
        /// its own arguments.
        var fragmentModifier: String?
    }

    /// What a light's part of a program depends on.
    enum Light: Hashable {

        enum Falloff: Hashable {
            case legacy, inverseSquare, windowed, reciprocal
        }

        case ambient
        case directional
        case omni(Falloff)
        case spot(Falloff, LightDescriptor.SpotFalloff)

        init(_ light: LightDescriptor) {
            let falloff: Falloff, curve: LightDescriptor.SpotFalloff
            switch light.falloffModel {
            case .legacy: (falloff, curve) = (.legacy, .none)
            case .inverseSquare: (falloff, curve) = (.inverseSquare, .none)
            case .windowed: (falloff, curve) = (.windowed, .none)
            case .reciprocal(_, _, _, let spot): (falloff, curve) = (.reciprocal, spot)
            }
            switch light.kind {
            case .ambient: self = .ambient
            case .directional: self = .directional
            case .omni: self = .omni(falloff)
            case .spot: self = .spot(falloff, curve)
            }
        }

        /// About how many of a vertex program's instructions it takes, with highlights on both sides.
        var cost: Int {
            switch self {
            case .ambient: 1
            case .directional: 20
            case .omni: 36
            case .spot: 64
            }
        }
    }

    /// The instructions there are for lights, of the 256 in a vertex program.
    static let lightBudget = 200

    /// How many of the lights, from the first, a vertex program has room for: every one, unless several are spots.
    static func lightCount(_ lights: [Light]) -> Int {
        var cost = 0
        for (index, light) in lights.prefix(GLLights.maxPlainLights).enumerated() {
            cost += light.cost
            if cost > lightBudget { return index }
        }
        return min(lights.count, GLLights.maxPlainLights)
    }

    // MARK: Sources

    /// Each stage's version, precision and words for what OpenGL ES 2.0 names otherwise.
    static func header(_ dialect: GLDialect, stage: GLShaders.Stage) -> String {
        switch dialect {
        case .openGLES20: GLShaders.header(dialect, stage: stage)
        case .openGL33, .openGLES30: GLShaders.header(isES: dialect.isES) + (stage == .fragment ? "out vec4 o_color;\n" : "")
        }
    }

    /// What's passed from the vertices: the light the diffuse colour gives, which the texture tints, and what's added to
    /// it, highlights and emission, for each side.
    private static func varyings(_ key: Key, _ qualifier: String) -> String {
        var lines = ["\(qualifier) vec4 v_tinted;"]
        if key.isAdded { lines.append("\(qualifier) vec3 v_added;") }
        if key.isTwoSided {
            lines.append("\(qualifier) vec3 v_tintedBehind;")
            if key.isAdded { lines.append("\(qualifier) vec3 v_addedBehind;") }
        }
        if key.textureChannel != nil { lines.append("\(qualifier) vec2 v_diffuseCoordinate;") }
        if key.fragmentModifier != nil { lines.append("\(qualifier) vec3 v_worldPosition;") }
        return lines.joined(separator: "\n")
    }

    static func vertex(_ key: Key) -> String {
        let count = key.lights.count
        var uniforms = ""
        if key.isLit {
            uniforms = """
                uniform mat4 u_normalMatrix;
                // 1, or -1 where the model is mirrored, and its triangles' fronts with it.
                uniform float u_side;
                uniform vec3 u_ambient;
                """
            if count > 0 {
                uniforms += """

                    uniform vec3 u_lightColor[\(count)];
                    uniform vec3 u_lightPosition[\(count)];
                    uniform vec3 u_lightDirection[\(count)];
                    uniform vec3 u_lightAttenuation[\(count)];
                    uniform vec2 u_lightSpot[\(count)];
                    uniform vec2 u_lightSpotAngles[\(count)];
                    """
            }
            if key.hasHighlights {
                uniforms += "\nuniform vec3 u_viewerPosition;\nuniform vec3 u_specular;\nuniform float u_shininess;"
            }
        }
        if key.hasEmission { uniforms += "\nuniform vec3 u_emission;" }
        var body = ""
        if let channel = key.textureChannel {
            body += "v_diffuseCoordinate = (u_diffuseTransform * vec4(\(channel == 1 ? "a_textureCoordinate1" : "a_textureCoordinate"), 0.0, 1.0)).xy;\n"
        }
        if key.fragmentModifier != nil { body += "v_worldPosition = world.xyz;\n" }
        let emission = key.hasEmission ? "u_emission" : "vec3(0.0)"
        if key.isLit {
            body += """
                vec3 normal = normalize((u_normalMatrix * vec4(a_normal, 0.0)).xyz) * u_side;
                vec3 around = u_ambient;
                vec3 front = vec3(0.0);
                \(key.isTwoSided ? "vec3 back = vec3(0.0);" : "")
                \(key.hasHighlights ? """
                    vec3 view = normalize(u_viewerPosition - world.xyz);
                    float exponent = max(u_shininess * 128.0, 1.0);
                    vec3 frontHighlight = vec3(0.0);
                    \(key.isTwoSided ? "vec3 backHighlight = vec3(0.0);" : "")
                    """ : "")

                """
            for (index, light) in key.lights.enumerated() { body += Self.light(light, at: index, key) }
            body += "v_tinted = vec4(color.rgb * (front + around), color.a);\n"
            if key.isAdded { body += "v_added = \(emission)\(key.hasHighlights ? " + frontHighlight * u_specular" : "");\n" }
            if key.isTwoSided {
                body += "v_tintedBehind = color.rgb * (back + around);\n"
                if key.isAdded { body += "v_addedBehind = \(emission)\(key.hasHighlights ? " + backHighlight * u_specular" : "");\n" }
            }
        } else {
            body += "v_tinted = color;\n"
            if key.isAdded { body += "v_added = \(emission);\n" }
        }
        return """
            in vec3 a_position;
            in vec3 a_normal;
            in vec2 a_textureCoordinate;
            in vec2 a_textureCoordinate1;
            in vec4 a_color;
            uniform mat4 u_model;
            uniform mat4 u_viewProjection;
            uniform vec4 u_diffuse;
            uniform float u_opacity;
            \(key.textureChannel == nil ? "" : "uniform mat4 u_diffuseTransform;")
            \(uniforms)
            \(varyings(key, "out"))
            void main() {
                vec4 world = u_model * vec4(a_position, 1.0);
                gl_Position = u_viewProjection * world;
                gl_PointSize = 1.0;
                vec4 color = u_diffuse * a_color;
                color.a *= u_opacity;
                \(body)
            }
            """
    }

    /// A light's lines in a vertex program: the same light as `GLShaders.fragment`'s.
    private static func light(_ light: Light, at i: Int, _ key: Key) -> String {
        var falloff: Light.Falloff?
        var spot: LightDescriptor.SpotFalloff?
        switch light {
        case .ambient: return "around += u_lightColor[\(i)];\n"
        case .directional: break
        case .omni(let model): falloff = model
        case .spot(let model, let curve): (falloff, spot) = (model, curve)
        }
        var lines = ["vec3 intensity = u_lightColor[\(i)];"]
        if let falloff {
            lines += ["vec3 toLight = u_lightPosition[\(i)] - world.xyz;", "float d = length(toLight);", "vec3 l = toLight / max(d, 1e-5);",
                      "vec3 a = u_lightAttenuation[\(i)];"]
            switch falloff {
            case .reciprocal:
                lines.append("intensity *= 1.0 / max(a.x + a.y * d + a.z * d * d, 1e-10);")
            case .inverseSquare:
                lines += ["float part = d / max(a.y, 1e-5);",
                          "intensity *= (a.y > 0.0 ? clamp(1.0 - part * part * part * part, 0.0, 1.0) : 1.0) / max(d * d, 1e-10);"]
            case .windowed:
                lines += ["float part = d / max(a.y, 1e-5);", "float left = a.y > 0.0 ? clamp(1.0 - part * part * part * part, 0.0, 1.0) : 1.0;",
                          "intensity *= pow(max(d, 1e-5), -a.z) * left * left;"]
            case .legacy:
                // The least above zero for the power, which zero may have none of.
                lines.append("intensity *= a.y > a.x ? pow(clamp((a.y - d) / max(a.y - a.x, 1e-6), 1e-6, 1.0), a.z) : 1.0;")
            }
            if let spot {
                lines.append("float c = dot(-l, u_lightDirection[\(i)]);")
                switch falloff {
                case .inverseSquare, .windowed:
                    lines += ["float cone = clamp((c - u_lightSpot[\(i)].y) / max(u_lightSpot[\(i)].x - u_lightSpot[\(i)].y, 0.001), 0.0, 1.0);",
                              "intensity *= cone * cone;"]
                case .legacy:
                    lines.append("intensity *= smoothstep(u_lightSpot[\(i)].y, u_lightSpot[\(i)].x, c);")
                case .reciprocal:
                    // By angle, as Quesa's spot lights fall off. Past the outer cone, nothing.
                    lines.append("intensity *= step(u_lightSpot[\(i)].y, c);")
                    let x = "clamp((acos(clamp(c, -1.0, 1.0)) - u_lightSpotAngles[\(i)].x) * u_lightSpotAngles[\(i)].y, 0.0, 1.0)"
                    switch spot {
                    case .none: break
                    case .linear: lines.append("intensity *= 1.0 - \(x);")
                    case .exponential: lines.append("intensity *= (pow(10.0, 1.0 - \(x)) - 1.0) / 9.0;")
                    case .cosine: lines.append("intensity *= cos(1.57079633 * \(x));")
                    case .smoothCubic: lines += ["float x = \(x);", "intensity *= 1.0 - x * x * (3.0 - 2.0 * x);"]
                    }
                }
            }
        } else {
            lines.append("vec3 l = -u_lightDirection[\(i)];")
        }
        lines += ["float facing = dot(normal, l);", "front += intensity * max(facing, 0.0);"]
        if key.isTwoSided { lines.append("back += intensity * max(-facing, 0.0);") }
        if key.hasHighlights {
            // Nothing below zero for the power, nor on the side away from the light.
            lines += ["float along = dot(normal, normalize(l + view));",
                      "frontHighlight += intensity * (pow(max(along, 1e-4), exponent) * step(1e-5, facing));"]
            if key.isTwoSided { lines.append("backHighlight += intensity * (pow(max(-along, 1e-4), exponent) * step(1e-5, -facing));") }
        }
        return "{\n" + lines.joined(separator: "\n") + "\n}\n"
    }

    static func fragment(_ key: Key) -> String {
        let modifier = key.fragmentModifier.map(ShaderModifierSource.init(parsing:))
        var uniforms = "", body = "vec4 color = v_tinted;\n"
        if key.isTwoSided { body += "color.rgb = gl_FrontFacing ? v_tinted.rgb : v_tintedBehind;\n" }
        if key.textureChannel != nil {
            uniforms += "uniform sampler2D u_diffuseTexture;\n"
            body += "vec4 texel = texture(u_diffuseTexture, v_diffuseCoordinate);\n"
            if key.isLinear {
                uniforms += "uniform float u_diffuseGamma;\n"
                body += "texel.rgb = pow(texel.rgb, vec3(u_diffuseGamma));\n"
            }
            body += "color *= texel;\n"
        }
        if key.isAdded { body += key.isTwoSided ? "color.rgb += gl_FrontFacing ? v_added : v_addedBehind;\n" : "color.rgb += v_added;\n" }
        switch key.alpha {
        case .blend: break
        case .opaque: body += "color.a = 1.0;\n"
        case .mask:
            uniforms += "uniform float u_alphaCutoff;\n"
            body += "if (color.a < u_alphaCutoff) discard;\ncolor.a = 1.0;\n"
        }
        var declarations = ""
        if let modifier {
            uniforms += "uniform vec3 u_cameraPosition;\n"
            declarations = "struct SCNShaderOutput { vec4 color; };\n" + GLShaders.Modifiers.globals([modifier])
            body += "SCNShaderOutput _output;\n_output.color = color;\n" + GLShaders.block(modifier) + "\ncolor = _output.color;\n"
        }
        if key.isLinear {
            uniforms += "uniform float u_outputGamma;\n"
            body += "color.rgb = pow(max(color.rgb, vec3(0.0)), vec3(1.0 / u_outputGamma));\n"
        }
        return """
            \(varyings(key, "in"))
            \(uniforms)
            \(declarations)
            void main() {
                \(body)
                o_color = color;
            }
            """
    }
}

private extension GLSimpleShaders.Key {
    /// Whether anything's added to what the texture tints.
    var isAdded: Bool { hasHighlights || hasEmission }
}
