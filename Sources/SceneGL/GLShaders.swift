import SceneCore

// The program every draw uses: Blinn, Phong, Lambert, unlit, and an approximation of metallic-roughness shading,
// with up to `GLLights.maxLights` ambient, directional, omni and spot lights. Colours are linear; textures are read as
// sRGB, and the result is written as sRGB, through `u_gamma`, 2.2; a frame in the display color space sets it to 1, and
// colours and textures are drawn as they are. Shader modifiers, as SceneKit's, splice GLSL in at four entry points;
// a material without them uses the program generated with none.
//
// One source serves GLSL 3.30, GLSL ES 3.00 and GLSL ES 1.00: each stage's header defines what the version lacks
// (`attribute` and `varying` for `in` and `out`, `texture2D` for `texture`, `gl_FragColor` for the output) and macros
// for what can't be had there. GLSL ES 1.00 has no `textureLod` in a fragment shader, so `ENVIRONMENT_DIFFUSE_ONLY`
// leaves out an environment's reflections; and `dFdx` and `dFdy` only with OES_standard_derivatives, which
// `HAS_DERIVATIVES` says is there.

enum GLShaders {

    // Where the vertex streams are bound.
    static let positionLocation: GLuint = 0
    static let normalLocation: GLuint = 1
    static let textureCoordinateLocation: GLuint = 2
    static let colorLocation: GLuint = 3
    static let textureCoordinate1Location: GLuint = 4
    static let tangentLocation: GLuint = 5

    /// Looking up an environment map: where a world direction meets its equirectangular image, as
    /// `EnvironmentMap.coordinates(of:)` finds, after turning it by `rotation`; and the light a matte white surface
    /// facing a normal gives off, from the map's spherical harmonics.
    static let environmentFunctions = matrixFunctions + """
        vec2 environmentUV(vec3 direction, mat4 rotation) {
            vec3 d = normalize(upper3(rotation) * direction);
            // Not zero: with a negative zero, a Mac's OpenGL finds the opposite side.
            float ahead = abs(d.z) < 1e-6 ? 1e-6 : -d.z;
            return vec2(0.5 + atan(d.x, ahead) / 6.28318531, acos(clamp(d.y, -1.0, 1.0)) / 3.14159265);
        }

        vec3 environmentDiffuse(vec3 normal, vec3 harmonics[9], mat4 rotation) {
            vec3 d = normalize(upper3(rotation) * normal);
            return harmonics[0] * 0.282095
                + harmonics[1] * (0.488603 * d.y) + harmonics[2] * (0.488603 * d.z) + harmonics[3] * (0.488603 * d.x)
                + harmonics[4] * (1.092548 * d.x * d.y) + harmonics[5] * (1.092548 * d.y * d.z)
                + harmonics[6] * (0.315392 * (3.0 * d.z * d.z - 1.0)) + harmonics[7] * (1.092548 * d.x * d.z)
                + harmonics[8] * (0.546274 * (d.x * d.x - d.y * d.y));
        }
        """

    /// What GLSL ES 1.00 builds no `mat3` from a `mat4` and has no `determinant` for: a matrix's upper left 3 × 3, and
    /// a 3 × 3's determinant.
    static let matrixFunctions = """
        mat3 upper3(mat4 m) {
            return mat3(m[0].xyz, m[1].xyz, m[2].xyz);
        }

        float determinant3(mat3 m) {
            return dot(m[0], cross(m[1], m[2]));
        }

        """

    /// The version line and precision for the context's flavour of GLSL.
    static func header(isES: Bool) -> String {
        isES ? "#version 300 es\nprecision highp float;\nprecision highp int;\n" : "#version 330 core\n"
    }

    /// A shader stage.
    enum Stage {
        case vertex
        case fragment
    }

    /// The version line, precision and compatibility macros for the standard program's stage, in a dialect: GLSL ES
    /// 1.00's with `derivatives` when the context has OES_standard_derivatives.
    static func header(_ dialect: GLDialect, stage: Stage, derivatives: Bool = false) -> String {
        switch dialect {
        case .openGL33, .openGLES30:
            return header(isES: dialect.isES) + "#define HAS_DERIVATIVES\n#define HAS_SHADOWS\n"
        case .openGLES20:
            switch stage {
            case .vertex:
                return """
                    #version 100
                    precision highp float;
                    precision highp int;
                    #define in attribute
                    #define out varying

                    """
            case .fragment:
                return """
                    #version 100
                    \(derivatives ? "#extension GL_OES_standard_derivatives : enable\n#define HAS_DERIVATIVES" : "")
                    #ifdef GL_FRAGMENT_PRECISION_HIGH
                    precision highp float;
                    precision highp int;
                    #else
                    precision mediump float;
                    precision mediump int;
                    #endif
                    #define in varying
                    #define texture texture2D
                    #define o_color gl_FragColor
                    #define ENVIRONMENT_DIFFUSE_ONLY

                    """
            }
        }
    }

    /// The parsed snippets of a material's shader modifiers.
    struct Modifiers {
        var geometry: ShaderModifierSource?
        var surface: ShaderModifierSource?
        var lightingModel: ShaderModifierSource?
        var fragment: ShaderModifierSource?

        init(_ snippets: [ShaderModifierEntryPoint: String]) {
            geometry = snippets[.geometry].map(ShaderModifierSource.init(parsing:))
            surface = snippets[.surface].map(ShaderModifierSource.init(parsing:))
            lightingModel = snippets[.lightingModel].map(ShaderModifierSource.init(parsing:))
            fragment = snippets[.fragment].map(ShaderModifierSource.init(parsing:))
        }

        var isEmpty: Bool { geometry == nil && surface == nil && lightingModel == nil && fragment == nil }

        var isTransparent: Bool { [geometry, surface, lightingModel, fragment].contains { $0?.isTransparent == true } }
        var isOpaque: Bool { [geometry, surface, lightingModel, fragment].contains { $0?.isOpaque == true } }

        /// Uniforms and declarations for a stage, each uniform once.
        static func globals(_ sources: [ShaderModifierSource?]) -> String {
            var seen: Set<String> = []
            var lines: [String] = []
            for source in sources.compactMap({ $0 }) {
                for argument in source.arguments where seen.insert(argument).inserted { lines.append(argument) }
            }
            for source in sources.compactMap({ $0 }) where !source.declarations.isEmpty { lines.append(source.declarations) }
            return lines.joined(separator: "\n")
        }
    }

    /// What SceneKit's snippets can name that GLSL lacks, for a program with shader modifiers: Metal's type names, and
    /// the `scn_frame` and `scn_node` buffers, as uniform structs. `OpenGLRenderer` sets them, so snippets written for
    /// SceneKit's Metal renderer run here unchanged when they keep to functions both languages have.
    static func sceneKitBuiltins(_ modifiers: Modifiers) -> String {
        guard !modifiers.isEmpty else { return "" }
        return """
        #define half float
        #define half2 vec2
        #define half3 vec3
        #define half4 vec4
        #define float2 vec2
        #define float3 vec3
        #define float4 vec4
        #define float2x2 mat2
        #define float3x3 mat3
        #define float4x4 mat4
        #define int2 ivec2
        #define int3 ivec3
        #define int4 ivec4
        #define uint2 uvec2
        #define uint3 uvec3
        #define uint4 uvec4
        #define bool2 bvec2
        #define bool3 bvec3
        #define bool4 bvec4
        #define saturate(x) clamp((x), 0.0, 1.0)

        struct SCNSceneBuffer {
            float time;
            float sinTime;
            float cosTime;
            mat4 viewTransform;
            mat4 inverseViewTransform;
            mat4 projectionTransform;
            mat4 inverseProjectionTransform;
            mat4 viewProjectionTransform;
            mat4 inverseViewProjectionTransform;
            vec2 inverseResolution;
        };
        uniform SCNSceneBuffer scn_frame;

        struct SCNNodeBuffer {
            mat4 modelTransform;
            mat4 inverseModelTransform;
            mat4 modelViewTransform;
            mat4 inverseModelViewTransform;
            mat4 normalTransform;
            mat4 modelViewProjectionTransform;
            mat4 inverseModelViewProjectionTransform;
        };
        uniform SCNNodeBuffer scn_node;

        // A material's own texture for its modifiers, as RealityKit's custom texture.
        uniform sampler2D u_customTexture;
        uniform mat4 u_customTransform;
        // Its roughness's texture by itself, which RealityKit's compiled shaders may read, and whether its mesh has colours.
        uniform sampler2D u_roughnessTexture;
        uniform int u_hasColors;
        """
    }

    /// A body in its own block, so its locals don't collide with the shader's.
    static func block(_ source: ShaderModifierSource?) -> String {
        guard let source, !source.body.isEmpty else { return "" }
        return "{\n" + source.body + "\n}"
    }

    /// The material's textures, for a geometry modifier to read: only the fragment stage has them otherwise, and one that isn't
    /// read takes no room.
    private static func materialSamplers(for modifier: ShaderModifierSource?) -> String {
        guard modifier != nil else { return "" }
        return """
        uniform sampler2D u_diffuseTexture;
        uniform sampler2D u_metallicRoughnessTexture;
        uniform sampler2D u_normalTexture;
        uniform sampler2D u_occlusionTexture;
        uniform sampler2D u_emissionTexture;
        """
    }

    static func vertex(_ modifiers: Modifiers) -> String {
        """
        in vec3 a_position;
        in vec3 a_normal;
        in vec2 a_textureCoordinate;
        in vec2 a_textureCoordinate1;
        in vec4 a_color;
        in vec4 a_tangent;

        uniform mat4 u_model;
        uniform mat4 u_viewProjection;
        uniform mat4 u_normalMatrix;

        out vec3 v_worldPosition;
        out vec3 v_normal;
        out vec2 v_textureCoordinate;
        out vec2 v_textureCoordinate1;
        out vec4 v_color;
        out vec4 v_tangent;

        \(matrixFunctions)

        struct SCNShaderGeometry {
            vec4 position;
            vec3 normal;
            vec4 tangent;
            vec4 color;
            vec2 texcoords[2];
        };

        \(sceneKitBuiltins(modifiers))
        \(materialSamplers(for: modifiers.geometry))

        \(Modifiers.globals([modifiers.geometry]))

        void main() {
            SCNShaderGeometry _geometry;
            _geometry.position = vec4(a_position, 1.0);
            _geometry.normal = a_normal;
            _geometry.tangent = a_tangent;
            _geometry.color = a_color;
            _geometry.texcoords[0] = a_textureCoordinate;
            _geometry.texcoords[1] = a_textureCoordinate1;
            \(block(modifiers.geometry))
            vec4 world = u_model * _geometry.position;
            v_worldPosition = world.xyz;
            v_normal = upper3(u_normalMatrix) * _geometry.normal;
            v_textureCoordinate = _geometry.texcoords[0];
            v_textureCoordinate1 = _geometry.texcoords[1];
            v_color = _geometry.color;
            v_tangent = vec4(upper3(u_model) * _geometry.tangent.xyz, _geometry.tangent.w * sign(determinant3(upper3(u_model))));
            gl_Position = u_viewProjection * world;
        }
        """
    }

    /// A frame's tone curve and what undoes it, channel by channel of Display P3's: see `ToneCurve.Pieces`. What's undone
    /// may be outside sRGB, below zero, and is itself again once it's toned.
    static let toneFunctions = """
        // Between sRGB's primaries and Display P3's, where RealityKit works out how far each color goes.
        const mat3 toWide = mat3(0.8224620, 0.0331942, 0.0170826, 0.1775380, 0.9668058, 0.0723974, 0.0, 0.0, 0.9105199);
        const mat3 fromWide = mat3(1.2249402, -0.0420570, -0.0196376, -0.2249402, 1.0420570, -0.0786361, 0.0, 0.0, 1.0982735);

        uniform vec4 u_toneEnds;
        uniform vec4 u_toneTop;
        uniform vec4 u_tonePowers;

        float toneChannel(float light) {
            float x = light * u_toneTop.z;
            if (x < u_toneEnds.x) return u_toneEnds.y * pow(x / u_toneEnds.x, u_tonePowers.x) * u_toneTop.w;
            if (x < u_toneEnds.z) return (u_tonePowers.z * x + u_tonePowers.w) * u_toneTop.w;
            float left = max(u_toneTop.x - x, 0.0) / (u_toneTop.x - u_toneEnds.z);
            return (u_toneTop.y - (u_toneTop.y - u_toneEnds.w) * pow(left, u_tonePowers.y)) * u_toneTop.w;
        }

        float undoneToneChannel(float value) {
            float y = value / u_toneTop.w;
            if (y < u_toneEnds.y) return u_toneEnds.x * pow(y / u_toneEnds.y, 1.0 / u_tonePowers.x) / u_toneTop.z;
            if (y < u_toneEnds.w) return (y - u_tonePowers.w) / u_tonePowers.z / u_toneTop.z;
            float left = max(u_toneTop.y - y, 0.0) / (u_toneTop.y - u_toneEnds.w);
            return (u_toneTop.x - (u_toneTop.x - u_toneEnds.z) * pow(left, 1.0 / u_tonePowers.y)) / u_toneTop.z;
        }

        vec3 tone(vec3 light) {
            light = max(toWide * light, vec3(0.0));
            return max(fromWide * vec3(toneChannel(light.r), toneChannel(light.g), toneChannel(light.b)), vec3(0.0));
        }

        vec3 undoneTone(vec3 value) {
            value = toWide * value;
            return fromWide * vec3(undoneToneChannel(value.r), undoneToneChannel(value.g), undoneToneChannel(value.b));
        }
        """

    /// Sets `toneFunctions`' uniforms in the current program.
    static func setTone(_ pieces: ToneCurve.Pieces, _ gl: GLFunctions, location: (String) -> GLint) {
        func set(_ name: String, _ v: [Float]) {
            let location = location(name)
            if location >= 0 { v.withUnsafeBufferPointer { gl.uniform4fv(location, 1, $0.baseAddress) } }
        }
        set("u_toneEnds", [pieces.start.x, pieces.start.y, pieces.end.x, pieces.end.y])
        set("u_toneTop", [pieces.top.x, pieces.top.y, pieces.scale, pieces.gain])
        set("u_tonePowers", [pieces.toePower, pieces.shoulderPower, pieces.slope, pieces.intercept])
    }

    /// How RealityKit's physically based surfaces reflect, as measured: highlights as a share of a light's, whose unit
    /// lights a matte white surface to white.
    static let layerFunctions = """
        // The split-sum approximation: Karis's fit of the BRDF's scale and bias for the specular colour.
        vec2 splitSum(float r, float nv) {
            vec4 q = r * vec4(-1.0, -0.0275, -0.572, 0.022) + vec4(1.0, 0.0425, 1.04, -0.04);
            float a = min(q.x * q.x, exp2(-9.28 * nv)) * q.x + q.y;
            return vec2(-1.04, 1.04) * a + q.zw;
        }

        // How much light a matte surface gives off for light from everywhere, seen at an angle, by Hammon's model; what's
        // left of light after one bounce, `kept`, and all that bounces more.
        vec3 matteAlbedo(vec3 albedo, vec3 kept, float r, float nv) {
            float a = r * r, away = 1.0 - nv;
            float once = mix(1.0 - pow(away, 5.0), 0.72 + 0.143 * away * away * away * away, a);
            return albedo * (kept * once + albedo * 0.3641 * a);
        }

        // Light a highlight's facets keep from getting out at once: as Smith's model has it, seen at an angle, and on average.
        float facetLoss(float r, float c) {
            float q = max(r, 0.05);
            vec4 m = vec4(1.0, sqrt(c), c, c * c) * mat4(
                -0.2544, 0.4205, -3.0239, 1.3412,
                -47.8211, 135.4135, -103.0094, 19.9457,
                89.4151, -275.3346, 236.1714, -54.5572,
                -44.8294, 147.9678, -137.1479, 34.9502);
            return exp(min(dot(m, vec4(1.0 / q, q * q, q * q * q, q * q * q * q)), 0.0));
        }

        float averageLoss(float r) {
            return max(r * r * (-0.2574 + r * (2.0756 - 1.2266 * r)), 0.0);
        }

        // How much light from everywhere a highlight gives off: for its color head on, and for its color at the edge.
        vec2 highlightAlbedo(float r, float nv) {
            vec4 m = vec4(1.0, sqrt(nv), nv, nv * nv * nv * nv) * mat4(
                0.1353, -0.0130, -6.5765, -5.7966,
                -5.3652, 26.6844, -22.7305, -27.2058,
                5.7694, -90.2490, 112.9931, 20.1717,
                -3.9736, 67.6629, -96.3244, 19.5676);
            float edge = exp(min(dot(m, vec4(1.0, r, r * r, r * r * r)), 0.0));
            return vec2(max(1.0 - facetLoss(r, nv) - edge, 0.0), edge);
        }

        // Light that gets out of a highlight's facets after more bounces, by Kulla and Conty: for light from everywhere,
        // and from one way.
        vec3 bouncedHighlight(vec3 head, vec3 edge, float r, float nv) {
            float loss = averageLoss(r);
            vec3 average = head + (edge - head) / 21.0;
            return average * average * (1.0 - loss) / (1.0 - average * loss) * facetLoss(r, nv);
        }

        vec3 bouncedHighlight(vec3 head, vec3 edge, float r, float nl, float nv) {
            float loss = averageLoss(r);
            return loss < 1e-3 ? vec3(0.0) : bouncedHighlight(head, edge, r, nv) * facetLoss(r, nl) / loss * nl * 0.9476;
        }

        // The same for light from one way, by Hammon's model, whose unit lights a matte white surface to white. Rough
        // surfaces give back less than his where the light and the eye are on either side of the surface's normal.
        vec3 matteReflection(vec3 albedo, vec3 kept, float r, float nl, float nv, float lv) {
            float facing = max(0.5 + 0.5 * lv, 1e-4), nh = min((nl + nv) / (2.0 * sqrt(facing)), 1.0), side = lv - nl * nv;
            float rough = facing * (0.9 - 0.4 * facing) * (0.5 + nh) / nh * (1.0 + (side > 0.0 ? 0.14 : -0.43) * side * side);
            float smoothly = 1.05 * (1.0 - pow(1.0 - nl, 5.0)) * (1.0 - pow(1.0 - nv, 5.0));
            float a = r * r;
            return 0.9526 * albedo * (kept * mix(smoothly, rough, a) + albedo * 0.3641 * a);
        }

        // How a graph's surface shines by a lamp: tighter than by the model above, and never tighter than a power of 600.
        float graphHighlight(vec3 n, vec3 h, float nl, float roughness) {
            float a = roughness * roughness, power = 4.0 / (a * a + 0.0066);
            return power * 0.1623 * pow(clamp(dot(n, h), 0.0, 1.0), power) * nl;
        }

        // What a matte surface gives back for its microscopic roughness, by Oren and Nayar.
        float roughMatte(float r, float nl, float nv, float lv) {
            float r2 = r * r, side = lv - nl * nv;
            return 1.0 - 0.5 * r2 / (r2 + 0.33) + 0.45 * r2 / (r2 + 0.09) * side / (side > 0.0 ? max(max(nl, nv), 1e-4) : 1.0);
        }

        // Light that gets under a surface and out beside where it went in, as the light blurred over a sphere: a
        // spherical Gaussian's, by Hill's fit of what it lights.
        float blurredLight(float nl, float reach) {
            float sharpness = 1.0 / reach, e = exp(-sharpness), e2 = e * e;
            float scale = 1.0 + 2.0 * e2 - reach, bias = (e - e2) * reach - e2;
            float x = sqrt(max(reach - 2.0 * e2, 0.0)), x0 = 0.36 * nl, x1 = x * 0.6944444, sum = x0 + x1;
            float y = abs(x0) <= x1 ? sum * sum / x : clamp(nl, 0.0, 1.0);
            return (scale * y + bias) / (1.0 - e2);
        }

        // How much of a reflection's cone is in the cone light gets in by, which a bent normal is the middle of.
        float openness(vec3 middle, vec3 reflected, float occlusion, float roughness) {
            float open = acos(sqrt(clamp(1.0 - occlusion, 0.0, 1.0)));
            float cone = acos(exp2(-3.321928 * roughness * roughness));
            float between = acos(clamp(dot(middle, reflected), -1.0, 1.0)), least = abs(open - cone);
            return smoothstep(0.0, 1.0, 1.0 - clamp((between - least) / max(open + cone - least, 1e-4), 0.0, 1.0));
        }

        // GGX's highlight, stretched along a tangent, times the light's angle and RealityKit's light unit.
        float highlight(vec3 n, vec3 tangent, vec3 v, vec3 l, vec3 h, float roughness, float anisotropy) {
            float a = max(roughness * roughness, 0.002);
            float nl = clamp(dot(n, l), 1e-4, 1.0), nv = clamp(abs(dot(n, v)), 1e-4, 1.0), nh = clamp(dot(n, h), 0.0, 1.0);
            // Hammon's approximation of how Smith's facets hide each other.
            float d, visible = 0.5 / max(mix(2.0 * nl * nv, nl + nv, a), 1e-5);
            if (anisotropy != 0.0 && dot(tangent, tangent) > 0.0) {
                float stretch = anisotropy * abs(anisotropy), along = a * (1.0 + stretch), across = a * (1.0 - stretch);
                // Stretched all the way there's no width to see.
                if (min(along, across) < 1e-3 * a) return 0.0;
                vec3 side = cross(n, tangent);
                float ht = dot(h, tangent) / along, hb = dot(h, side) / across;
                float e = ht * ht + hb * hb + nh * nh;
                d = 1.0 / (3.14159265 * along * across * e * e);
                // Stretched, they hide each other as Smith has it.
                visible = 0.5 / max(nl * length(vec3(along * dot(v, tangent), across * dot(v, side), nv))
                    + nv * length(vec3(along * dot(l, tangent), across * dot(l, side), nl)), 1e-5);
            } else {
                // Without subtracting from 1 what's close to it.
                vec3 nxh = cross(n, h);
                float e = nh * nh + dot(nxh, nxh) / (a * a);
                d = 1.0 / (3.14159265 * a * a * e * e);
            }
            return d * visible * nl * 2.977;
        }

        // Cloth's shine, by Estevez and Kulla's distribution and Neubelt's visibility.
        float sheenHighlight(vec3 n, vec3 h, float nl, float nv, float roughness) {
            float p = 1.0 / max(roughness * roughness, 0.005);
            float s = length(cross(n, h));
            float d = (2.0 + p) * pow(max(s, 1e-4), p) / 6.28318531;
            return d * nl * 2.977 / (4.0 * max(nl + nv - nl * nv, 1e-3));
        }

        // How much of even light from all around it gives off, seen at an angle.
        float sheenLight(float roughness, float nv) {
            float r = max(roughness, 0.1);
            vec4 m = vec4(1.0, sqrt(nv), nv, nv * nv) * mat4(
                0.0345, -0.5281, -0.6832, 0.9578,
                0.3738, 1.9904, -3.2048, -2.4425,
                -1.0335, -3.0606, 7.1408, 1.2757,
                0.1122, 2.4556, -3.8518, 0.2574);
            return exp(min(dot(m, vec4(1.0 / r, 1.0 / sqrt(r), sqrt(r), r * r * r)), 0.5));
        }
        """

    /// Sets `clipping`'s uniforms in the current program.
    static func setClip(_ clip: ClipVolume?, _ gl: GLFunctions, location: (String) -> GLint) {
        let planes = (clip?.planes ?? []).prefix(ClipVolume.maximumPlanes)
        let cutOut = (clip?.cutOut ?? []).prefix(ClipVolume.maximumPlanes - planes.count)
        gl.uniform1i(location("u_clipCount"), GLint(planes.count))
        gl.uniform1i(location("u_clipCutOutCount"), GLint(cutOut.count))
        let values = (planes + cutOut).flatMap { [$0.x, $0.y, $0.z, $0.w] }
        guard !values.isEmpty else { return }
        values.withUnsafeBufferPointer { gl.uniform4fv(location("u_clipPlanes"), GLsizei(values.count / 4), $0.baseAddress) }
    }

    /// `isClipped`, for both the standard program and the shadow maps'.
    static let clipping = """
        // The part of the world the draw's kept to: the first planes it's in front of, and the rest, cut out.
        uniform int u_clipCount;
        uniform int u_clipCutOutCount;
        uniform vec4 u_clipPlanes[\(ClipVolume.maximumPlanes)];

        bool isClipped(vec3 p) {
            bool isCutOut = u_clipCutOutCount > 0;
            for (int i = 0; i < \(ClipVolume.maximumPlanes); i++) {
                if (i >= u_clipCount + u_clipCutOutCount) break;
                float d = dot(u_clipPlanes[i].xyz, p) + u_clipPlanes[i].w;
                if (i < u_clipCount) { if (d < 0.0) return true; }
                else if (d < 0.0) isCutOut = false;
            }
            return isCutOut;
        }
        """

    /// A texture few materials have, read through the sampler of another that the material hasn't: there are no more than
    /// sixteen to a program.
    enum LentTexture: Int, CaseIterable {
        case bentNormal, anisotropy, anisotropyAngle, subsurface, subsurfaceColor, subsurfaceRadius, subsurfaceRadiusScale,
             subsurfaceAnisotropy

        var name: String {
            switch self {
            case .bentNormal: "bentNormal"
            case .anisotropy: "anisotropy"
            case .anisotropyAngle: "anisotropyAngle"
            case .subsurface: "subsurface"
            case .subsurfaceColor: "subsurfaceColor"
            case .subsurfaceRadius: "subsurfaceRadius"
            case .subsurfaceRadiusScale: "subsurfaceRadiusScale"
            case .subsurfaceAnisotropy: "subsurfaceAnisotropy"
            }
        }

        func property(in layers: SurfaceLayers) -> MaterialProperty {
            switch self {
            case .bentNormal: layers.bentNormalTexture
            case .anisotropy: layers.anisotropyTexture
            case .anisotropyAngle: layers.anisotropyAngleTexture
            case .subsurface: layers.subsurfaceTexture
            case .subsurfaceColor: layers.subsurfaceColorTexture
            case .subsurfaceRadius: layers.subsurfaceRadiusTexture
            case .subsurfaceRadiusScale: layers.subsurfaceRadiusScaleTexture
            case .subsurfaceAnisotropy: layers.subsurfaceAnisotropyTexture
            }
        }
    }

    /// A texture and whose sampler it's read through.
    struct Loan: Hashable {
        var texture: LentTexture
        var sampler: String
        var unit: GLint
    }

    /// Which samplers a material's rarer textures are read through, the first that are free; past them there's none.
    static func loans(for material: MaterialDescriptor) -> [Loan] {
        guard let layers = material.layers else { return [] }
        func isTexture(_ property: MaterialProperty) -> Bool {
            if case .texture = property.contents { return true }
            return false
        }
        let wanted = LentTexture.allCases.filter { isTexture($0.property(in: layers)) }
        guard !wanted.isEmpty else { return [] }
        let lenders: [(MaterialProperty, String, GLint)] = [
            (layers.sheenTexture, "sheen", 14), (layers.specularTexture, "specular", 13), (layers.clearcoatNormalTexture, "clearcoatNormal", 12),
            (layers.clearcoatRoughnessTexture, "clearcoatRoughness", 11), (layers.clearcoatTexture, "clearcoat", 10),
            (layers.opacityTexture, "opacity", 9), (material.emission, "emission", 4), (material.ambientOcclusion, "occlusion", 3),
            (material.normal, "normal", 2), (material.metalness, "metallicRoughness", 1),
        ]
        return zip(wanted, lenders.filter { !isTexture($0.0) }).map { Loan(texture: $0, sampler: $1.1, unit: $1.2) }
    }

    private static func declarations(of loans: [Loan]) -> String {
        loans.map { loan in
            let name = loan.texture.name
            return """
            #define HAS_\(name)
            #define u_\(name)Texture u_\(loan.sampler)Texture
            uniform int u_\(name)Channel;
            uniform mat4 u_\(name)Transform;
            """
        }.joined(separator: "\n")
    }

    /// Whether GLSL gives a variable a value, by its bytes, as Embedded Swift finds no text in text.
    private static func sets(_ name: String, in body: String) -> Bool {
        let body = Array(body.utf8), wanted = Array((name + " = ").utf8)
        guard body.count >= wanted.count else { return false }
        return (0...(body.count - wanted.count)).contains { start in
            body[start] == wanted[0] && wanted.indices.allSatisfy { body[start + $0] == wanted[$0] }
        }
    }

    static func fragment(_ modifiers: Modifiers, loans: [Loan] = []) -> String {
        // A surface modifier may turn the normal; a bent one it leaves.
        let turnsOpen = modifiers.surface.map { sets("openNormal", in: $0.body) } ?? false
        let openNormal = turnsOpen || loans.contains { $0.texture == .bentNormal } ? "openNormal" : "normalize(_surface.normal)"
        let lighting: String
        if let custom = modifiers.lightingModel {
            lighting = block(custom)
        } else {
            lighting = """
                    float lambert = max(dot(_surface.normal, _light.direction), 0.0);
                    _lightingContribution.diffuse += _light.intensity * lambert;
                    if (u_lightingModel != 3 && lambert > 0.0) {
                        float highlight;
                        if (u_lightingModel == 2) {
                            highlight = pow(max(dot(reflect(-_light.direction, _surface.normal), _surface.view), 0.0), exponent);
                        } else {
                            highlight = pow(max(dot(_surface.normal, normalize(_light.direction + _surface.view)), 0.0), exponent);
                        }
                        _lightingContribution.specular += _light.intensity * highlight;
                    }
            """
        }
        return """
        in vec3 v_worldPosition;
        in vec3 v_normal;
        in vec2 v_textureCoordinate;
        in vec2 v_textureCoordinate1;
        in vec4 v_color;
        in vec4 v_tangent;

        \(clipping)

        // 0 physically based, 1 Blinn, 2 Phong, 3 Lambert, 4 unlit.
        uniform int u_lightingModel;
        uniform vec4 u_diffuse;
        uniform int u_hasDiffuseTexture;
        uniform sampler2D u_diffuseTexture;
        uniform vec3 u_ambient;
        uniform vec3 u_specular;
        uniform vec3 u_emission;
        uniform float u_shininess;
        uniform float u_metalness;
        uniform float u_roughness;
        uniform float u_opacity;
        uniform int u_isDoubleSided;
        uniform vec3 u_cameraPosition;
        // The eye in homogeneous world coordinates: w 0 for an orthographic camera, whose eye is a direction.
        uniform vec4 u_eye;
        uniform float u_gamma;
        // What the result is written with: 1 for a frame that's finished later.
        uniform float u_outputGamma;
        // What textures' colours are decoded by: 1 for those of light.
        uniform float u_diffuseGamma;
        uniform float u_emissionGamma;
        uniform float u_sheenGamma;
        // How the frame's tone curve applies: 0 not at all, 1 later, to the whole frame, and this isn't to show it, so
        // it's undone beforehand, 2 here and now.
        uniform int u_toneMode;
        \(toneFunctions)

        // What more a physically based surface has, shaded as RealityKit shades it.
        uniform int u_hasLayers;
        uniform float u_specularLevel;
        uniform vec3 u_sheen;
        uniform float u_anisotropy;
        uniform float u_anisotropyAngle;
        #ifndef ENVIRONMENT_DIFFUSE_ONLY
        uniform int u_hasOpacityTexture;
        uniform sampler2D u_opacityTexture;
        uniform int u_opacityChannel;
        uniform mat4 u_opacityTransform;
        uniform int u_hasClearcoatTexture;
        uniform sampler2D u_clearcoatTexture;
        uniform int u_clearcoatChannel;
        uniform mat4 u_clearcoatTransform;
        uniform int u_hasClearcoatRoughnessTexture;
        uniform sampler2D u_clearcoatRoughnessTexture;
        uniform int u_clearcoatRoughnessChannel;
        uniform mat4 u_clearcoatRoughnessTransform;
        uniform int u_hasClearcoatNormalTexture;
        uniform sampler2D u_clearcoatNormalTexture;
        uniform int u_clearcoatNormalChannel;
        uniform mat4 u_clearcoatNormalTransform;
        uniform int u_hasSpecularTexture;
        uniform sampler2D u_specularTexture;
        uniform int u_specularChannel;
        uniform mat4 u_specularTransform;
        uniform int u_hasSheenTexture;
        uniform sampler2D u_sheenTexture;
        uniform int u_sheenChannel;
        uniform mat4 u_sheenTransform;
        #endif
        uniform int u_occludesReflections;
        uniform float u_subsurface;
        uniform vec3 u_subsurfaceColor;
        uniform float u_subsurfaceRadius;
        uniform vec3 u_subsurfaceRadiusScale;
        uniform float u_subsurfaceAnisotropy;
        uniform float u_subsurfaceColorGamma;
        \(declarations(of: loans))

        // Light measured beforehand, as four harmonics: as much from every way, then more from +x, +y and +z.
        uniform int u_hasProbe;
        uniform vec3 u_probe[4];

        // From the world to a texture laid over it.
        uniform mat4 u_textureProjection;
        uniform int u_isProjected;
        uniform int u_alphaMode;
        uniform float u_alphaCutoff;
        uniform int u_diffuseChannel;
        uniform mat4 u_diffuseTransform;
        uniform int u_hasMetallicRoughnessTexture;
        uniform sampler2D u_metallicRoughnessTexture;
        uniform int u_metallicRoughnessChannel;
        uniform mat4 u_metallicRoughnessTransform;
        uniform int u_hasNormalTexture;
        uniform sampler2D u_normalTexture;
        uniform int u_normalChannel;
        uniform mat4 u_normalTransform;
        uniform float u_normalScale;
        uniform int u_hasOcclusionTexture;
        uniform sampler2D u_occlusionTexture;
        uniform int u_occlusionChannel;
        uniform mat4 u_occlusionTransform;
        uniform float u_occlusionStrength;
        uniform int u_hasEmissionTexture;
        uniform sampler2D u_emissionTexture;
        uniform int u_emissionChannel;
        uniform mat4 u_emissionTransform;

        vec2 uv(int channel) {
            if (channel == \(MaterialProperty.projectedChannel)) return (u_textureProjection * vec4(v_worldPosition, 1.0)).xy;
            return channel == 1 ? v_textureCoordinate1 : v_textureCoordinate;
        }

        vec2 transformedUV(int channel, mat4 transform) {
            return (transform * vec4(uv(channel), 0.0, 1.0)).xy;
        }

        // 0 ambient, 1 directional, 2 omni, 3 spot.
        uniform int u_lightCount;
        // A light's vectors: its colour and kind; position and falloff; direction and spot curve; attenuation and shadow
        // map; and the cosines of a spot's inner and outer half angles.
        // Falloff is 0 legacy, 1 inverse square, 2 reciprocal (OpenGL's constant, linear and quadratic terms), 3
        // windowed. A reciprocal spot's curve from its inner cone to its outer is 0 none, 1 linear, 2 exponential, 3
        // cosine, 4 smooth cubic. Attenuation is the start, end and falloff exponent; for reciprocal falloff, its
        // constant, linear and quadratic terms.
        #ifdef HAS_SHADOWS
        #define MAX_LIGHTS \(GLLights.maxLights)
        layout(std140) uniform Lights {
            vec4 u_lights[MAX_LIGHTS * \(GLLights.vectorsPerLight)];
        };
        // The images lights shine through: from the world to each light's, with its gamma as z, 0 for none; and where
        // each is in the texture.
        layout(std140) uniform LightImages {
            vec4 u_lightImages[MAX_LIGHTS * \(GLLights.vectorsPerLight)];
        };
        uniform sampler2D u_lightImage;
        #else
        #define MAX_LIGHTS \(GLLights.maxPlainLights)
        uniform vec4 u_lights[MAX_LIGHTS * \(GLLights.vectorsPerLight)];
        #endif
        #define LIGHT(i, vector) u_lights[(i) * \(GLLights.vectorsPerLight) + vector]

        #ifdef HAS_SHADOWS
        #define MAX_SHADOWS \(GLShadows.maxShadows)
        // The lights' shadow maps, tiles of one depth texture: from the world to a map's tile, and depth; its tile's
        // bounds; and how far a surface is pushed along its normal first, in world units, or for a perspective map, in world units a metre from the light (y 1).
        uniform highp sampler2DShadow u_shadowMap;
        uniform mat4 u_shadowMatrix[MAX_SHADOWS];
        uniform vec4 u_shadowTile[MAX_SHADOWS];
        uniform vec2 u_shadowOffset[MAX_SHADOWS];
        // How much of the light each map's shadows keep out.
        uniform float u_shadowOpacity[MAX_SHADOWS];
        uniform float u_shadowTexel;
        // Whether shadows fall on this draw.
        uniform int u_receivesShadow;

        // How much of a light reaches a point: the share of 3 × 3 looks around it in its map that find nothing nearer
        // the light. Outside the map, all of it.
        float shadowFactor(int map, vec3 position, vec3 normal, vec3 toLight, float distance) {
            vec2 offset = u_shadowOffset[map];
            vec3 n = dot(normal, toLight) < 0.0 ? -normal : normal;
            vec4 c = u_shadowMatrix[map] * vec4(position + n * offset.x * (offset.y > 0.5 ? distance : 1.0), 1.0);
            if (c.w <= 0.0) return 1.0;
            vec3 q = c.xyz / c.w;
            vec4 tile = u_shadowTile[map];
            if (q.z >= 1.0 || q.x < tile.x || q.y < tile.y || q.x > tile.z || q.y > tile.w) return 1.0;
            float sum = 0.0;
            for (int y = -1; y <= 1; y++) {
                for (int x = -1; x <= 1; x++) {
                    vec2 uv = clamp(q.xy + vec2(float(x), float(y)) * u_shadowTexel, tile.xy, tile.zw);
                    sum += texture(u_shadowMap, vec3(uv, q.z));
                }
            }
            return 1.0 - u_shadowOpacity[map] * (1.0 - sum / 9.0);
        }
        #endif

        // An environment's light: nine spherical-harmonic coefficients of a matte white surface's, and its light
        // blurred for each roughness, one mip level each, mirror first.
        // A clear layer over a physically based surface: how much, and how rough.
        uniform float u_clearcoat;
        uniform float u_clearcoatRoughness;

        uniform int u_hasEnvironment;
        uniform sampler2D u_environment;
        // A second environment's light, and how far it's mixed in.
        uniform sampler2D u_environmentBlended;
        uniform float u_environmentBlend;
        uniform vec3 u_environmentHarmonics[9];
        uniform float u_environmentIntensity;
        uniform float u_environmentLevels;
        uniform mat4 u_environmentRotation;

        \(environmentFunctions)

        #ifndef ENVIRONMENT_DIFFUSE_ONLY
        // The filtered light at a place in the map and a level of blur, mixed toward the blended map's.
        vec3 environmentLight(vec2 uv, float level) {
            vec3 light = textureLod(u_environment, uv, level).rgb;
            if (u_environmentBlend > 0.0) {
                light = mix(light, textureLod(u_environmentBlended, uv, level).rgb, u_environmentBlend);
            }
            return light;
        }
        #endif

        #if __VERSION__ > 100
        out vec4 o_color;
        #endif

        struct SCNShaderSurface {
            vec4 diffuse;
            vec4 ambient;
            vec4 specular;
            vec4 emission;
            vec3 normal;
            vec3 position;
            vec3 view;
            float shininess;
            float metalness;
            float roughness;
            float ambientOcclusion;
            vec2 diffuseTexcoord;
            float clearCoat;
            float clearCoatRoughness;
        };

        struct SCNShaderLight {
            vec3 direction;
            vec3 intensity;
        };

        struct SCNShaderLightingContribution {
            vec3 diffuse;
            vec3 specular;
        };

        struct SCNShaderOutput {
            vec4 color;
        };

        \(layerFunctions)

        \(sceneKitBuiltins(modifiers))

        \(Modifiers.globals([modifiers.surface, modifiers.lightingModel, modifiers.fragment]))

        // The way the texture's u goes along a surface facing `n`, and, as w, which side of it v goes; w 0 for none.
        vec4 tangentFrame(vec3 n, int channel) {
            bool supplied = channel != \(MaterialProperty.projectedChannel) && dot(v_tangent.xyz, v_tangent.xyz) > 1e-8;
            vec3 t = v_tangent.xyz;
            float side = v_tangent.w;
            #ifdef HAS_DERIVATIVES
            // Texture placement does not change the mesh's tangent frame. Use the original UVs for both supplied and
            // derivative-based tangent spaces.
            vec2 st = uv(channel);
            vec3 q1 = dFdx(v_worldPosition), q2 = dFdy(v_worldPosition);
            vec2 st1 = dFdx(st), st2 = dFdy(st);
            float determinant = st1.x * st2.y - st1.y * st2.x;
            if (!supplied) {
                if (abs(determinant) <= 1e-8) return vec4(0.0);
                t = (q1 * st2.y - q2 * st1.y) / determinant;
                // Tangent-space +Y points toward the image's top (decreasing V), as glTF and UsdPreviewSurface define
                // it: cross(n, t) for unmirrored UVs, whose determinant is negative in window space.
                side = -sign(determinant);
            }
            #else
            // Without derivatives, only a mesh's own tangents give a tangent frame.
            if (!supplied) return vec4(0.0);
            #endif
            return vec4(normalize(t - n * dot(n, t)), side);
        }

        vec3 bumped(vec3 n, vec3 sampleNormal, int channel) {
            vec4 t = tangentFrame(n, channel);
            if (t.w == 0.0) return n;
            return normalize(mat3(t.xyz, normalize(cross(n, t.xyz)) * t.w, n) * sampleNormal);
        }

        void main() {
            float projectedEdge = 1.0;
            #ifdef HAS_DERIVATIVES
            if (u_isProjected != 0) {
                // A projected image's edges are smooth. Before what's outside is cut, past which there are no derivatives.
                vec2 place = uv(\(MaterialProperty.projectedChannel));
                vec2 edge = smoothstep(vec2(0.0), vec2(2.0), min(place, 1.0 - place) / max(fwidth(place), vec2(1e-6)));
                projectedEdge = edge.x * edge.y;
            }
            #endif
            if (isClipped(v_worldPosition)) discard;
            vec4 base = u_diffuse * v_color;
            vec2 diffuseUV = transformedUV(u_diffuseChannel, u_diffuseTransform);
            if (u_hasDiffuseTexture != 0) {
                vec4 texel = texture(u_diffuseTexture, diffuseUV);
                base *= vec4(pow(texel.rgb, vec3(u_diffuseGamma)), texel.a);
            }
            vec3 emission = u_emission;
            if (u_hasEmissionTexture != 0) emission *= pow(texture(u_emissionTexture, transformedUV(u_emissionChannel, u_emissionTransform)).rgb, vec3(u_emissionGamma));
            float metalness = u_metalness;
            float roughness = u_roughness;
            if (u_hasMetallicRoughnessTexture != 0) {
                vec4 mr = texture(u_metallicRoughnessTexture, transformedUV(u_metallicRoughnessChannel, u_metallicRoughnessTransform));
                metalness *= mr.b;
                roughness *= mr.g;
            }
            float occlusion = 1.0;
            if (u_hasOcclusionTexture != 0) occlusion = mix(1.0, texture(u_occlusionTexture, transformedUV(u_occlusionChannel, u_occlusionTransform)).r, u_occlusionStrength);

            vec3 n = normalize(v_normal);
            if (u_hasNormalTexture != 0) {
                vec3 sampleNormal = texture(u_normalTexture, transformedUV(u_normalChannel, u_normalTransform)).xyz * 2.0 - 1.0;
                sampleNormal.xy *= u_normalScale;
                n = bumped(n, sampleNormal, u_normalChannel);
            }
            if (u_isDoubleSided != 0) {
                #ifdef HAS_DERIVATIVES
                // A double-sided surface is lit on the side the eye sees. Which side that is comes from the
                // triangle's plane, turned toward the eye, rather than gl_FrontFacing, which Mesa's virgl driver
                // reports reversed when drawing into a framebuffer object.
                vec3 plane = cross(dFdx(v_worldPosition), dFdy(v_worldPosition));
                vec3 toEye = u_eye.xyz - v_worldPosition * u_eye.w;
                if (dot(plane, toEye) < 0.0) plane = -plane;
                if (dot(v_normal, plane) < 0.0) n = -n;
                #else
                if (!gl_FrontFacing) n = -n;
                #endif
            }

            SCNShaderSurface _surface;
            _surface.diffuse = base;
            _surface.ambient = vec4(u_ambient, 1.0);
            _surface.specular = vec4(u_specular, 1.0);
            _surface.emission = vec4(emission, 1.0);
            _surface.normal = n;
            _surface.position = v_worldPosition;
            _surface.view = normalize(u_cameraPosition - v_worldPosition);
            _surface.shininess = u_shininess;
            _surface.metalness = metalness;
            _surface.roughness = roughness;
            _surface.ambientOcclusion = occlusion;
            _surface.diffuseTexcoord = diffuseUV;
            _surface.clearCoat = u_clearcoat;
            _surface.clearCoatRoughness = u_clearcoatRoughness;
            bool hasLayers = u_hasLayers != 0 && u_lightingModel == 0;
            float specularLevel = u_specularLevel;
            vec3 sheen = u_sheen;
            // For modifiers to set: what the highlights' colour is times, and matte light from around instead of the environment's,
            // unless negative; how much of the environment's matte light it takes, and how rough its matte part is.
            vec3 specularTint = vec3(1.0), bakedLight = vec3(-1.0);
            float surroundings = 1.0, matteRoughness = 0.0;
            // Whether it's a RealityKit shader graph's, whose sheen and lacquer aren't quite its own materials'.
            bool isGraph = false;
            float coverage = 1.0;
            vec3 coatNormal = n;
            vec3 openNormal = n;
            float anisotropy = u_anisotropy, anisotropyAngle = u_anisotropyAngle, subsurface = u_subsurface;
            #ifdef HAS_bentNormal
            openNormal = normalize(v_normal);
            if (dot(openNormal, n) < 0.0) openNormal = -openNormal;
            openNormal = bumped(openNormal, texture(u_bentNormalTexture, transformedUV(u_bentNormalChannel, u_bentNormalTransform)).xyz * 2.0 - 1.0, u_bentNormalChannel);
            #endif
            #ifdef HAS_anisotropy
            anisotropy *= texture(u_anisotropyTexture, transformedUV(u_anisotropyChannel, u_anisotropyTransform)).r;
            #endif
            #ifdef HAS_anisotropyAngle
            anisotropyAngle *= texture(u_anisotropyAngleTexture, transformedUV(u_anisotropyAngleChannel, u_anisotropyAngleTransform)).r;
            #endif
            #ifdef HAS_subsurface
            subsurface *= texture(u_subsurfaceTexture, transformedUV(u_subsurfaceChannel, u_subsurfaceTransform)).r;
            #endif
            vec3 subsurfaceReach = vec3(0.0);
            if (subsurface > 0.0) {
                vec3 reachColor = u_subsurfaceColor, reachScale = u_subsurfaceRadiusScale;
                float reachRadius = u_subsurfaceRadius, onward = u_subsurfaceAnisotropy;
                #ifdef HAS_subsurfaceColor
                reachColor *= pow(texture(u_subsurfaceColorTexture, transformedUV(u_subsurfaceColorChannel, u_subsurfaceColorTransform)).rgb, vec3(u_subsurfaceColorGamma));
                #endif
                #ifdef HAS_subsurfaceRadius
                reachRadius *= texture(u_subsurfaceRadiusTexture, transformedUV(u_subsurfaceRadiusChannel, u_subsurfaceRadiusTransform)).r;
                #endif
                #ifdef HAS_subsurfaceRadiusScale
                reachScale *= texture(u_subsurfaceRadiusScaleTexture, transformedUV(u_subsurfaceRadiusScaleChannel, u_subsurfaceRadiusScaleTransform)).rgb;
                #endif
                #ifdef HAS_subsurfaceAnisotropy
                onward *= texture(u_subsurfaceAnisotropyTexture, transformedUV(u_subsurfaceAnisotropyChannel, u_subsurfaceAnisotropyTransform)).r;
                #endif
                subsurfaceReach = clamp(toWide * reachColor * (toWide * reachScale) * reachRadius, 1e-4, 1.0);
                subsurface *= 1.0 - onward;
            }
            #ifndef ENVIRONMENT_DIFFUSE_ONLY
            if (u_hasLayers != 0) {
                if (u_hasOpacityTexture != 0) coverage = texture(u_opacityTexture, transformedUV(u_opacityChannel, u_opacityTransform)).r;
                if (u_hasClearcoatTexture != 0) _surface.clearCoat *= texture(u_clearcoatTexture, transformedUV(u_clearcoatChannel, u_clearcoatTransform)).r;
                if (u_hasClearcoatRoughnessTexture != 0) _surface.clearCoatRoughness *= texture(u_clearcoatRoughnessTexture, transformedUV(u_clearcoatRoughnessChannel, u_clearcoatRoughnessTransform)).r;
                if (u_hasSpecularTexture != 0) specularLevel *= texture(u_specularTexture, transformedUV(u_specularChannel, u_specularTransform)).r;
                if (u_hasSheenTexture != 0) sheen *= pow(texture(u_sheenTexture, transformedUV(u_sheenChannel, u_sheenTransform)).rgb, vec3(u_sheenGamma));
                if (_surface.clearCoat > 0.0) {
                    // The lacquer is smooth over what's beneath it, but for bumps of its own.
                    coatNormal = normalize(v_normal);
                    if (dot(coatNormal, n) < 0.0) coatNormal = -coatNormal;
                    if (u_hasClearcoatNormalTexture != 0) {
                        coatNormal = bumped(coatNormal, texture(u_clearcoatNormalTexture, transformedUV(u_clearcoatNormalChannel, u_clearcoatNormalTransform)).xyz * 2.0 - 1.0, u_clearcoatNormalChannel);
                    }
                }
            }
            #endif
            \(block(modifiers.surface))

            coverage *= projectedEdge;
            float alpha = _surface.diffuse.a * u_opacity * coverage;
            if (u_alphaMode == 1) alpha = 1.0;
            if (u_alphaMode == 2) {
                if (alpha < u_alphaCutoff) discard;
                alpha = 1.0;
            }

            vec3 color;
            if (u_lightingModel == 4) {
                color = _surface.diffuse.rgb + _surface.emission.rgb;
            } else {
                vec3 diffuseColor = _surface.diffuse.rgb;
                vec3 specularColor = _surface.specular.rgb;
                float exponent = max(_surface.shininess * 128.0, 1.0);
                if (u_lightingModel == 0) {
                    diffuseColor = _surface.diffuse.rgb * (1.0 - _surface.metalness);
                    specularColor = mix(vec3(hasLayers ? 0.08 * specularLevel : 0.04), _surface.diffuse.rgb, _surface.metalness) * specularTint;
                    if (isGraph && _surface.clearCoat > 0.0) {
                        // Lacquer over glass is one surface: only what's shinier than it reflects beneath it.
                        vec3 s = sqrt(max(specularColor, vec3(0.0))), under = max(5.0 * s - 1.0, vec3(0.0)) / max(5.0 - s, vec3(1e-3));
                        specularColor = mix(specularColor, under * under, clamp(_surface.clearCoat, 0.0, 1.0));
                    }
                    float r = clamp(_surface.roughness, 0.05, 1.0);
                    exponent = clamp(2.0 / (r * r * r * r) - 2.0, 1.0, 2048.0);
                }
                // For RealityKit's shading: how the highlights lie, and how much of the matte light gets past them.
                float nv = clamp(abs(dot(_surface.normal, _surface.view)), 1e-4, 1.0);
                vec3 edgeColor = vec3(clamp(dot(specularColor, vec3(16.5)), 0.0, 1.0));
                vec2 split = hasLayers ? highlightAlbedo(clamp(_surface.roughness, 0.0, 1.0), nv) : vec2(0.0);
                vec3 tangent = vec3(0.0);
                if (hasLayers) {
                    if (anisotropy != 0.0) {
                        vec4 frame = tangentFrame(_surface.normal, 0);
                        if (frame.w != 0.0) {
                            float angle = anisotropyAngle * 6.28318531;
                            tangent = frame.xyz * cos(angle) + cross(_surface.normal, frame.xyz) * frame.w * sin(angle);
                        }
                    }
                }
                float sheenReach = max(sheen.r, max(sheen.g, sheen.b));
                // What sheen and highlights leave for what's beneath them.
                float underSheen = 1.0 - clamp(sheenReach, 0.0, 1.0);
                vec3 kept = max(1.0 - specularColor - sheenReach, vec3(0.0));
                // A graph's surface hides none of its matte part from lamps. They don't light its sheen, which hides their highlights,
                // and what's around lights it by its colour twice over.
                vec3 sheenGiven = isGraph ? sheen * sheen : sheen;
                float underSheenFromLamps = !isGraph ? underSheen : sheenReach > 0.0 ? 0.0 : 1.0;
                vec3 beneath = vec3(0.0);
                vec3 sheenSum = vec3(0.0);
                vec3 scattered = vec3(0.0);
                vec3 ambientLight = _surface.ambient.rgb;
                vec3 ambientReflection = vec3(0.0);
                SCNShaderLightingContribution _lightingContribution;
                _lightingContribution.diffuse = vec3(0.0);
                _lightingContribution.specular = vec3(0.0);
                // The clear layer's own highlights, white, by its roughness.
                bool hasClearcoat = u_lightingModel == 0 && _surface.clearCoat > 0.0;
                vec3 clearcoatLight = vec3(0.0);
                float cr = clamp(_surface.clearCoatRoughness, 0.05, 1.0);
                float clearcoatExponent = clamp(2.0 / (cr * cr * cr * cr) - 2.0, 1.0, 2048.0);
                for (int i = 0; i < MAX_LIGHTS; i++) {
                    if (i >= u_lightCount) break;
                    int type = int(LIGHT(i, 0).w);
                    if (type == 0) {
                        ambientLight += LIGHT(i, 0).rgb;
                        // A physically based surface also reflects ambient light off its specular colour: a stand-in
                        // for the environment lighting that metals take their colour from.
                        if (u_lightingModel == 0) ambientReflection += LIGHT(i, 0).rgb * specularColor * (1.0 - 0.5 * _surface.roughness);
                        continue;
                    }
                    vec3 l;
                    float attenuation = 1.0;
                    if (type == 1) {
                        l = -LIGHT(i, 2).xyz;
                    } else {
                        vec3 toLight = LIGHT(i, 1).xyz - _surface.position;
                        float d = length(toLight);
                        l = toLight / max(d, 1e-5);
                        vec3 a = LIGHT(i, 3).xyz;
                        int falloff = int(LIGHT(i, 1).w);
                        if (falloff == 3) {
                            attenuation = pow(max(d, 1e-5), -a.z);
                            if (a.y > 0.0) {
                                float fraction = d / a.y;
                                float left = clamp(1.0 - fraction * fraction * fraction * fraction, 0.0, 1.0);
                                attenuation *= left * left;
                            }
                        } else if (falloff == 1) {
                            attenuation = 1.0 / max(d * d, 1e-10);
                            if (a.y > 0.0) {
                                float fraction = d / a.y;
                                attenuation *= clamp(1.0 - fraction * fraction * fraction * fraction, 0.0, 1.0);
                            }
                        } else if (falloff == 2) {
                            attenuation = 1.0 / max(a.x + a.y * d + a.z * d * d, 1e-10);
                        } else if (a.y > a.x) {
                            attenuation = pow(clamp((a.y - d) / (a.y - a.x), 0.0, 1.0), a.z);
                        }
                        if (type == 3) {
                            float c = dot(-l, LIGHT(i, 2).xyz);
                            if (falloff == 1 || falloff == 3) {
                                float cone = clamp((c - LIGHT(i, 4).y) / max(LIGHT(i, 4).x - LIGHT(i, 4).y, 0.001), 0.0, 1.0);
                                attenuation *= cone * cone;
                            } else if (falloff == 2) {
                                // By angle, as Quesa's spot lights fall off.
                                float angle = acos(clamp(c, -1.0, 1.0));
                                float hot = acos(clamp(LIGHT(i, 4).x, -1.0, 1.0));
                                float cutoff = acos(clamp(LIGHT(i, 4).y, -1.0, 1.0));
                                float x = (angle - hot) / max(cutoff - hot, 1e-6);
                                float curve = 1.0;
                                int shape = int(LIGHT(i, 2).w);
                                if (shape == 1) curve = 1.0 - x;
                                else if (shape == 2) curve = (pow(10.0, 1.0 - x) - 1.0) / 9.0;
                                else if (shape == 3) curve = cos(radians(90.0 * x));
                                else if (shape == 4) curve = 1.0 - smoothstep(0.0, 1.0, x);
                                attenuation *= angle < hot ? 1.0 : (angle > cutoff ? 0.0 : curve);
                            } else {
                                attenuation *= smoothstep(LIGHT(i, 4).y, LIGHT(i, 4).x, c);
                            }
                        }
                    }
                    #ifdef HAS_SHADOWS
                    int shadowMap = int(LIGHT(i, 3).w);
                    if (u_receivesShadow != 0 && shadowMap >= 0 && attenuation > 0.0) {
                        attenuation *= shadowFactor(shadowMap, _surface.position, normalize(v_normal), l,
                                                    length(LIGHT(i, 1).xyz - _surface.position));
                    }
                    #endif
                    SCNShaderLight _light;
                    _light.direction = l;
                    _light.intensity = LIGHT(i, 0).rgb * attenuation;
                    #ifdef HAS_SHADOWS
                    int image = i * \(GLLights.vectorsPerLight);
                    vec4 place = mat4(u_lightImages[image], u_lightImages[image + 1], u_lightImages[image + 2], u_lightImages[image + 3])
                        * vec4(_surface.position, 1.0);
                    if (place.z > 0.0) {
                        vec2 at = place.xy / max(place.w, 1e-6);
                        bool isInside = place.w > 0.0 && all(greaterThanEqual(at, vec2(0.0))) && all(lessThanEqual(at, vec2(1.0)));
                        // Kept half a texel in, so as not to read the next light's.
                        vec4 tile = u_lightImages[image + 4];
                        vec2 texel = 0.5 / vec2(textureSize(u_lightImage, 0));
                        at = clamp(tile.xy + at * tile.zw, tile.xy + texel, tile.xy + tile.zw - texel);
                        _light.intensity *= isInside ? pow(max(textureLod(u_lightImage, at, 0.0).rgb, vec3(0.0)), vec3(place.z)) : vec3(0.0);
                    }
                    #endif
        \(modifiers.lightingModel == nil ? """
                    if (hasLayers) {
                        float nl = dot(_surface.normal, l);
                        if (subsurface > 0.0) {
                            vec3 spread = vec3(blurredLight(nl, subsurfaceReach.r), blurredLight(nl, subsurfaceReach.g), blurredLight(nl, subsurfaceReach.b));
                            scattered += toWide * _light.intensity * (spread - max(nl, 0.0));
                        }
                        if (nl > 0.0) {
                            vec3 h = normalize(l + _surface.view);
                            float rough = clamp(_surface.roughness, 0.0, 1.0), faced = clamp(dot(h, l), 0.0, 1.0);
                            nl = min(nl, 1.0);
                            vec3 fresnel = specularColor + (edgeColor - specularColor) * pow(1.0 - faced, 5.0);
                            vec3 given = (isGraph ? 0.951 * diffuseColor : matteReflection(diffuseColor, kept, rough, nl, nv, dot(l, _surface.view))) * nl;
                            if (matteRoughness > 0.0) given *= roughMatte(matteRoughness, nl, nv, dot(l, _surface.view));
                            float shine = isGraph && anisotropy == 0.0 ? graphHighlight(_surface.normal, h, nl, rough)
                                : highlight(_surface.normal, tangent, _surface.view, l, h, _surface.roughness, anisotropy);
                            given += (shine * fresnel
                                + (anisotropy == 0.0 ? bouncedHighlight(specularColor, edgeColor, rough, nl, nv) : vec3(0.0))) * underSheenFromLamps;
                            if (!isGraph) given += sheen * sheenHighlight(_surface.normal, h, nl, nv, _surface.roughness);
                            // The lacquer over it takes what it reflects.
                            if (hasClearcoat) given *= 1.0 - clamp(_surface.clearCoat, 0.0, 1.0) * (0.04 + 0.96 * pow(1.0 - faced, 5.0));
                            beneath += _light.intensity * given;
                        }
                    } else {
            """ : "{")
        \(lighting)
                    }
                    if (hasClearcoat && dot(coatNormal, _light.direction) > 0.0) {
                        vec3 h = normalize(_light.direction + _surface.view);
                        if (hasLayers) {
                            clearcoatLight += _light.intensity * highlight(coatNormal, vec3(0.0), _surface.view, _light.direction, h, _surface.clearCoatRoughness, 0.0)
                                * (0.04 + 0.96 * pow(1.0 - clamp(dot(h, _light.direction), 0.0, 1.0), 5.0));
                        } else {
                            clearcoatLight += _light.intensity * pow(max(dot(coatNormal, h), 0.0), clearcoatExponent);
                        }
                    }
                }
                if (u_hasProbe != 0) {
                    vec3 n = \(openNormal);
                    ambientLight += max(u_probe[0] + u_probe[1] * n.x + u_probe[2] * n.y + u_probe[3] * n.z, vec3(0.0)) * (hasLayers ? 0.3315 : 0.36);
                }
                if (u_hasEnvironment != 0) {
                    vec3 n = normalize(_surface.normal);
                    ambientLight += bakedLight.x >= 0.0 ? bakedLight : environmentDiffuse(\(openNormal), u_environmentHarmonics, u_environmentRotation) * u_environmentIntensity * surroundings;
                    #ifndef ENVIRONMENT_DIFFUSE_ONLY
                    // A physically based surface reflects the environment, blurred by its roughness, by the split-sum
                    // approximation: Karis's fit of the BRDF's scale and bias for the specular colour.
                    if (u_lightingModel == 0) {
                        vec3 v = normalize(_surface.view);
                        float r = clamp(_surface.roughness, 0.0, 1.0);
                        vec3 reflected = reflect(-v, n);
                        vec3 light = environmentLight(environmentUV(reflected, u_environmentRotation), r * u_environmentLevels);
                        vec2 scaleBias = hasLayers ? split : splitSum(r, max(dot(n, v), 0.0));
                        vec3 reflectance = specularColor * scaleBias.x + (hasLayers ? edgeColor : vec3(1.0)) * scaleBias.y;
                        if (hasLayers) {
                            // What a rough surface bounces more than once isn't lost.
                            reflectance += bouncedHighlight(specularColor, edgeColor, r, nv);
                            reflectance *= underSheen;
                            sheenSum += environmentDiffuse(n, u_environmentHarmonics, u_environmentRotation) * u_environmentIntensity * sheenLight(r, nv);
                        }
                        #ifdef HAS_bentNormal
                        if (u_occludesReflections != 0) reflectance *= openness(openNormal, reflected, _surface.ambientOcclusion, r);
                        #endif
                        ambientReflection += light * u_environmentIntensity * reflectance;
                    }
                    #endif
                }
                if (hasLayers) {
                    // What's lit from all around, under the lacquer, and what each light gives.
                    float rough = clamp(_surface.roughness, 0.0, 1.0);
                    vec3 taken = specularColor + sheenReach, average = min(taken + (1.0 - taken) / 21.0, vec3(1.0)) * step(1e-4, taken);
                    vec3 left = max(kept - average * average / (1.0 - average * averageLoss(rough)) * facetLoss(rough, nv), vec3(0.0));
                    vec3 around = (ambientLight * matteAlbedo(diffuseColor, left, rough, nv) + ambientReflection) * _surface.ambientOcclusion
                        + sheenSum * sheenGiven;
                    vec3 under = fromWide * (toWide * diffuseColor * scattered) * (0.4821 * subsurface) + _lightingContribution.diffuse * diffuseColor + _lightingContribution.specular;
                    if (hasClearcoat) {
                        float coat = clamp(_surface.clearCoat, 0.0, 1.0), coatRoughness = clamp(_surface.clearCoatRoughness, 0.0, 1.0);
                        vec3 n = normalize(coatNormal), v = normalize(_surface.view);
                        vec2 coatSplit = highlightAlbedo(coatRoughness, clamp(abs(dot(n, v)), 1e-4, 1.0));
                        float coatShare = 0.04 * coatSplit.x + coatSplit.y;
                        around *= 1.0 - coat * coatShare;
                        // Reflections go through a graph's lacquer both ways.
                        if (isGraph) around -= ambientReflection * _surface.ambientOcclusion * (1.0 - coat * coatShare) * coat * coatShare;
                        under *= 1.0 - coat * 0.04;
                        #ifndef ENVIRONMENT_DIFFUSE_ONLY
                        if (u_hasEnvironment != 0) {
                            around += coat * coatShare * u_environmentIntensity
                                * environmentLight(environmentUV(reflect(-v, n), u_environmentRotation), coatRoughness * u_environmentLevels);
                        }
                        #endif
                        under += clearcoatLight * coat;
                    }
                    color = around + beneath + under + _surface.emission.rgb;
                } else {
                color = (ambientLight * diffuseColor + ambientReflection) * _surface.ambientOcclusion
                    + _lightingContribution.diffuse * diffuseColor + _lightingContribution.specular * specularColor
                    + _surface.emission.rgb;
                }
                // The clear layer reflects by Schlick's Fresnel term for a varnish (4% head on), and what's beneath
                // shows through the rest.
                if (hasClearcoat && !hasLayers) {
                    vec3 n = normalize(coatNormal);
                    vec3 v = normalize(_surface.view);
                    float fresnel = 0.04 + 0.96 * pow(1.0 - clamp(dot(n, v), 0.0, 1.0), 5.0);
                    vec3 coat = clearcoatLight;
                    #ifndef ENVIRONMENT_DIFFUSE_ONLY
                    if (u_hasEnvironment != 0) {
                        coat += environmentLight(environmentUV(reflect(-v, n), u_environmentRotation),
                                                 clamp(_surface.clearCoatRoughness, 0.0, 1.0) * u_environmentLevels)
                            * u_environmentIntensity;
                    }
                    #endif
                    float layer = clamp(_surface.clearCoat, 0.0, 1.0) * fresnel;
                    color = color * (1.0 - layer) + coat * layer;
                }
            }

            SCNShaderOutput _output;
            _output.color = vec4(color, alpha);
            \(block(modifiers.fragment))
            vec3 shown = max(_output.color.rgb, vec3(0.0));
            if (u_toneMode == 1) shown = undoneTone(min(shown, vec3(1.0)));
            if (u_toneMode == 2) shown = min(tone(shown), vec3(1.0));
            o_color = vec4(sign(shown) * pow(abs(shown), vec3(1.0 / u_outputGamma)), _output.color.a);
        }
        """
    }
}
