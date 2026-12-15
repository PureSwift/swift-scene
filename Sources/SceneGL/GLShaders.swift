import SceneCore

// The program every draw uses: Blinn, Phong, Lambert, unlit, and an approximation of metallic-roughness shading,
// with up to `maxLights` ambient, directional, omni and spot lights. Colours are linear; textures are read as sRGB,
// and the result is written as sRGB, through `u_gamma`, 2.2; a frame in the display color space sets it to 1, and
// colours and textures are drawn as they are. Shader modifiers, as SceneKit's, splice GLSL in at four entry points;
// a material without them uses the program generated with none.
//
// One source serves GLSL 3.30, GLSL ES 3.00 and GLSL ES 1.00: each stage's header defines what the version lacks
// (`attribute` and `varying` for `in` and `out`, `texture2D` for `texture`, `gl_FragColor` for the output) and macros
// for what can't be had there. GLSL ES 1.00 has no `textureLod` in a fragment shader, so `ENVIRONMENT_DIFFUSE_ONLY`
// leaves out an environment's reflections; and `dFdx` and `dFdy` only with OES_standard_derivatives, which
// `HAS_DERIVATIVES` says is there.

enum GLShaders {

    static let maxLights = 8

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
            return vec2(0.5 + atan(d.x, -d.z) / 6.28318531, acos(clamp(d.y, -1.0, 1.0)) / 3.14159265);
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
        """
    }

    /// A body in its own block, so its locals don't collide with the shader's.
    private static func block(_ source: ShaderModifierSource?) -> String {
        guard let source, !source.body.isEmpty else { return "" }
        return "{\n" + source.body + "\n}"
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

    static func fragment(_ modifiers: Modifiers) -> String {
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
        #define MAX_LIGHTS \(maxLights)

        in vec3 v_worldPosition;
        in vec3 v_normal;
        in vec2 v_textureCoordinate;
        in vec2 v_textureCoordinate1;
        in vec4 v_color;
        in vec4 v_tangent;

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
            return channel == 1 ? v_textureCoordinate1 : v_textureCoordinate;
        }

        vec2 transformedUV(int channel, mat4 transform) {
            return (transform * vec4(uv(channel), 0.0, 1.0)).xy;
        }

        // 0 ambient, 1 directional, 2 omni, 3 spot.
        uniform int u_lightCount;
        uniform int u_lightType[MAX_LIGHTS];
        // 0 legacy, 1 inverse square, 2 reciprocal (OpenGL's constant, linear and quadratic terms).
        uniform int u_lightFalloff[MAX_LIGHTS];
        // A reciprocal spot's curve from its inner cone to its outer: 0 none, 1 linear, 2 exponential, 3 cosine,
        // 4 smooth cubic.
        uniform int u_lightSpotCurve[MAX_LIGHTS];
        uniform vec3 u_lightColor[MAX_LIGHTS];
        uniform vec3 u_lightPosition[MAX_LIGHTS];
        uniform vec3 u_lightDirection[MAX_LIGHTS];
        // Attenuation start, end and falloff exponent; for reciprocal falloff, its constant, linear and quadratic terms.
        uniform vec3 u_lightAttenuation[MAX_LIGHTS];
        // The cosines of a spot's inner and outer half angles.
        uniform vec2 u_lightSpot[MAX_LIGHTS];

        #ifdef HAS_SHADOWS
        #define MAX_SHADOWS \(GLShadows.maxShadows)
        // The lights' shadow maps, tiles of one depth texture: which each light reads, -1 for none; from the world to
        // a map's tile, and depth; its tile's bounds; and how far a surface is pushed along its normal first, in world
        // units, or for a perspective map, in world units a metre from the light (y 1).
        uniform highp sampler2DShadow u_shadowMap;
        uniform int u_lightShadow[MAX_LIGHTS];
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

        \(sceneKitBuiltins(modifiers))

        \(Modifiers.globals([modifiers.surface, modifiers.lightingModel, modifiers.fragment]))

        void main() {
            vec4 base = u_diffuse * v_color;
            vec2 diffuseUV = transformedUV(u_diffuseChannel, u_diffuseTransform);
            if (u_hasDiffuseTexture != 0) {
                vec4 texel = texture(u_diffuseTexture, diffuseUV);
                base *= vec4(pow(texel.rgb, vec3(u_gamma)), texel.a);
            }
            vec3 emission = u_emission;
            if (u_hasEmissionTexture != 0) emission *= pow(texture(u_emissionTexture, transformedUV(u_emissionChannel, u_emissionTransform)).rgb, vec3(u_gamma));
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
                #ifdef HAS_DERIVATIVES
                // Texture placement does not change the mesh's tangent frame. Use the
                // original UVs for both supplied and derivative-based tangent spaces.
                vec2 st = uv(u_normalChannel);
                vec3 q1 = dFdx(v_worldPosition), q2 = dFdy(v_worldPosition);
                vec2 st1 = dFdx(st), st2 = dFdy(st);
                float determinant = st1.x * st2.y - st1.y * st2.x;
                if (dot(v_tangent.xyz, v_tangent.xyz) > 1e-8 || abs(determinant) > 1e-8) {
                    bool supplied = dot(v_tangent.xyz, v_tangent.xyz) > 1e-8;
                    vec3 t = supplied ? v_tangent.xyz : (q1 * st2.y - q2 * st1.y) / determinant;
                    t = normalize(t - n * dot(n, t));
                    // Tangent-space +Y points toward the image's top (decreasing V), as glTF and UsdPreviewSurface
                    // define it: cross(n, t) for unmirrored UVs, whose determinant is negative in window space.
                    vec3 b = normalize(cross(n, t)) * (supplied ? v_tangent.w : -sign(determinant));
                    vec3 sampleNormal = texture(u_normalTexture, transformedUV(u_normalChannel, u_normalTransform)).xyz * 2.0 - 1.0;
                    sampleNormal.xy *= u_normalScale;
                    n = normalize(mat3(t, b, n) * sampleNormal);
                }
                #else
                // Without derivatives, only a mesh's own tangents give a tangent frame.
                if (dot(v_tangent.xyz, v_tangent.xyz) > 1e-8) {
                    vec3 t = normalize(v_tangent.xyz - n * dot(n, v_tangent.xyz));
                    vec3 b = normalize(cross(n, t)) * v_tangent.w;
                    vec3 sampleNormal = texture(u_normalTexture, transformedUV(u_normalChannel, u_normalTransform)).xyz * 2.0 - 1.0;
                    sampleNormal.xy *= u_normalScale;
                    n = normalize(mat3(t, b, n) * sampleNormal);
                }
                #endif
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
            \(block(modifiers.surface))

            float alpha = _surface.diffuse.a * u_opacity;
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
                    specularColor = mix(vec3(0.04), _surface.diffuse.rgb, _surface.metalness);
                    float r = clamp(_surface.roughness, 0.05, 1.0);
                    exponent = clamp(2.0 / (r * r * r * r) - 2.0, 1.0, 2048.0);
                }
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
                    int type = u_lightType[i];
                    if (type == 0) {
                        ambientLight += u_lightColor[i];
                        // A physically based surface also reflects ambient light off its specular colour: a stand-in
                        // for the environment lighting that metals take their colour from.
                        if (u_lightingModel == 0) ambientReflection += u_lightColor[i] * specularColor * (1.0 - 0.5 * _surface.roughness);
                        continue;
                    }
                    vec3 l;
                    float attenuation = 1.0;
                    if (type == 1) {
                        l = -u_lightDirection[i];
                    } else {
                        vec3 toLight = u_lightPosition[i] - v_worldPosition;
                        float d = length(toLight);
                        l = toLight / max(d, 1e-5);
                        vec3 a = u_lightAttenuation[i];
                        int falloff = u_lightFalloff[i];
                        if (falloff == 1) {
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
                            float c = dot(-l, u_lightDirection[i]);
                            if (falloff == 1) {
                                float cone = clamp((c - u_lightSpot[i].y) / max(u_lightSpot[i].x - u_lightSpot[i].y, 0.001), 0.0, 1.0);
                                attenuation *= cone * cone;
                            } else if (falloff == 2) {
                                // By angle, as Quesa's spot lights fall off.
                                float angle = acos(clamp(c, -1.0, 1.0));
                                float hot = acos(clamp(u_lightSpot[i].x, -1.0, 1.0));
                                float cutoff = acos(clamp(u_lightSpot[i].y, -1.0, 1.0));
                                float x = (angle - hot) / max(cutoff - hot, 1e-6);
                                float curve = 1.0;
                                int shape = u_lightSpotCurve[i];
                                if (shape == 1) curve = 1.0 - x;
                                else if (shape == 2) curve = (pow(10.0, 1.0 - x) - 1.0) / 9.0;
                                else if (shape == 3) curve = cos(radians(90.0 * x));
                                else if (shape == 4) curve = 1.0 - smoothstep(0.0, 1.0, x);
                                attenuation *= angle < hot ? 1.0 : (angle > cutoff ? 0.0 : curve);
                            } else {
                                attenuation *= smoothstep(u_lightSpot[i].y, u_lightSpot[i].x, c);
                            }
                        }
                    }
                    #ifdef HAS_SHADOWS
                    int shadowMap = u_lightShadow[i];
                    if (u_receivesShadow != 0 && shadowMap >= 0 && attenuation > 0.0) {
                        attenuation *= shadowFactor(shadowMap, v_worldPosition, normalize(v_normal), l,
                                                    length(u_lightPosition[i] - v_worldPosition));
                    }
                    #endif
                    SCNShaderLight _light;
                    _light.direction = l;
                    _light.intensity = u_lightColor[i] * attenuation;
        \(lighting)
                    if (hasClearcoat && dot(_surface.normal, _light.direction) > 0.0) {
                        vec3 h = normalize(_light.direction + _surface.view);
                        clearcoatLight += _light.intensity * pow(max(dot(_surface.normal, h), 0.0), clearcoatExponent);
                    }
                }
                if (u_hasEnvironment != 0) {
                    vec3 n = normalize(_surface.normal);
                    ambientLight += environmentDiffuse(n, u_environmentHarmonics, u_environmentRotation) * u_environmentIntensity;
                    #ifndef ENVIRONMENT_DIFFUSE_ONLY
                    // A physically based surface reflects the environment, blurred by its roughness, by the split-sum
                    // approximation: Karis's fit of the BRDF's scale and bias for the specular colour.
                    if (u_lightingModel == 0) {
                        vec3 v = normalize(_surface.view);
                        float r = clamp(_surface.roughness, 0.0, 1.0);
                        vec3 reflected = reflect(-v, n);
                        vec3 light = environmentLight(environmentUV(reflected, u_environmentRotation), r * u_environmentLevels);
                        float nv = max(dot(n, v), 0.0);
                        vec4 q = r * vec4(-1.0, -0.0275, -0.572, 0.022) + vec4(1.0, 0.0425, 1.04, -0.04);
                        float a = min(q.x * q.x, exp2(-9.28 * nv)) * q.x + q.y;
                        vec2 scaleBias = vec2(-1.04, 1.04) * a + q.zw;
                        ambientReflection += light * u_environmentIntensity * (specularColor * scaleBias.x + scaleBias.y);
                    }
                    #endif
                }
                color = (ambientLight * diffuseColor + ambientReflection) * _surface.ambientOcclusion
                    + _lightingContribution.diffuse * diffuseColor + _lightingContribution.specular * specularColor
                    + _surface.emission.rgb;
                // The clear layer reflects by Schlick's Fresnel term for a varnish (4% head on), and what's beneath
                // shows through the rest.
                if (hasClearcoat) {
                    vec3 n = normalize(_surface.normal);
                    vec3 v = normalize(_surface.view);
                    float fresnel = 0.04 + 0.96 * pow(1.0 - max(dot(n, v), 0.0), 5.0);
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
            o_color = vec4(pow(max(_output.color.rgb, vec3(0.0)), vec3(1.0 / u_gamma)), _output.color.a);
        }
        """
    }
}
