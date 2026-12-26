/// RealityKit's functions for a `CustomMaterial`'s Metal shaders, written here: what its public headers declare and a
/// surface shader or a geometry modifier calls, and the code that calls one of those from a translated shader.
///
/// An app's shader library is compiled against RealityKit's headers, which declare the functions and leave their
/// data's shape to the renderer. So the shape is this renderer's own, and the functions read and write it. They're
/// linked with the app's function into the pipeline that draws with it.
enum RealityKitShaderFunctions {

    /// What the functions read and write: a fragment's or a vertex's values, copied from the shader's own before an
    /// app's function runs and back after.
    static let declarations = """
        namespace realitykit {
        struct hover_state_t { float intensity; float3 position; float time; int active; };
        namespace texture { struct texture_data_t { texture2d<half> base_color, opacity, normal, emissive_color, roughness, metallic, ambient_occlusion, specular, clearcoat, clearcoat_roughness, clearcoat_normal, custom; }; }
        namespace material { struct material_constants_t { float3 base_color_tint; float opacity_scale; float opacity_threshold; float roughness_scale; float metallic_scale; float specular_scale; float3 emissive_color; float clearcoat_scale; float clearcoat_roughness_scale; }; }
        namespace surface { struct surface_data_t {
            float time;
            float4 custom_parameter;
            float4x4 model_to_world;
            float4x4 model_to_view;
            float4x4 world_to_view;
            float4x4 view_to_projection;
            float4x4 projection_to_view;
            float3 model_position;
            float4 screen_position;
            float3 world_position;
            float3 view_direction;
            uint instance_id;
            float4 color;
            float3 geometry_normal;
            float3 geometry_tangent;
            float3 geometry_bitangent;
            float2 uv0;
            float2 uv1;
            float4 custom_attribute;
            half3 base_color;
            float3 tangent_space_normal;
            half3 emissive_color;
            half roughness;
            half metallic;
            half ambient_occlusion;
            half specular;
            half opacity;
            half clearcoat;
            half clearcoat_roughness;
            half3 clearcoat_normal;
            texture2d<float> environment; sampler environment_sampler; int has_environment; float environment_intensity, environment_levels;
            float3x3 environment_rotation; float3 harmonics[9];
            texture::texture_data_t textures; material::material_constants_t constants; hover_state_t hover;
        }; }
        namespace geometry_modifier { struct geometry_data_t {
            float time;
            float2 uv0_offset;
            float2x2 uv0_transform;
            float2 uv1_offset;
            float2x2 uv1_transform;
            float4 custom_parameter;
            float4x4 model_to_world;
            float4x4 world_to_model;
            float3x3 normal_to_world;
            float4x4 model_to_view;
            float4x4 view_to_projection;
            float4x4 projection_to_view;
            uint vertex_id;
            uint instance_id;
            float3 position;
            float3 model_position_offset;
            float4 color;
            float3 normal;
            float3 bitangent;
            float2 uv0;
            float2 uv1;
            float4 custom_attribute;
            texture::texture_data_t textures; material::material_constants_t constants; hover_state_t hover;
        }; }
        struct surface_parameters { thread surface::surface_data_t &data; };
        struct geometry_parameters { thread geometry_modifier::geometry_data_t &data; };
        }

        """

    /// The functions, to be compiled once for a device.
    static let library = """
        #include <metal_stdlib>
        using namespace metal;

        """ + declarations + """
        namespace realitykit {
        namespace texture { namespace api {
        [[visible]] texture2d<half> base_color(thread texture_data_t &d) { return d.base_color; }
        [[visible]] texture2d<half> opacity(thread texture_data_t &d) { return d.opacity; }
        [[visible]] texture2d<half> normal(thread texture_data_t &d) { return d.normal; }
        [[visible]] texture2d<half> emissive_color(thread texture_data_t &d) { return d.emissive_color; }
        [[visible]] texture2d<half> roughness(thread texture_data_t &d) { return d.roughness; }
        [[visible]] texture2d<half> metallic(thread texture_data_t &d) { return d.metallic; }
        [[visible]] texture2d<half> ambient_occlusion(thread texture_data_t &d) { return d.ambient_occlusion; }
        [[visible]] texture2d<half> specular(thread texture_data_t &d) { return d.specular; }
        [[visible]] texture2d<half> clearcoat(thread texture_data_t &d) { return d.clearcoat; }
        [[visible]] texture2d<half> clearcoat_roughness(thread texture_data_t &d) { return d.clearcoat_roughness; }
        [[visible]] texture2d<half> clearcoat_normal(thread texture_data_t &d) { return d.clearcoat_normal; }
        [[visible]] texture2d<half> custom(thread texture_data_t &d) { return d.custom; }
        } }
        namespace material { namespace api {
        [[visible]] float3 base_color_tint(thread material_constants_t &d) { return d.base_color_tint; }
        [[visible]] float opacity_scale(thread material_constants_t &d) { return d.opacity_scale; }
        [[visible]] float opacity_threshold(thread material_constants_t &d) { return d.opacity_threshold; }
        [[visible]] float roughness_scale(thread material_constants_t &d) { return d.roughness_scale; }
        [[visible]] float metallic_scale(thread material_constants_t &d) { return d.metallic_scale; }
        [[visible]] float specular_scale(thread material_constants_t &d) { return d.specular_scale; }
        [[visible]] float3 emissive_color(thread material_constants_t &d) { return d.emissive_color; }
        [[visible]] float clearcoat_scale(thread material_constants_t &d) { return d.clearcoat_scale; }
        [[visible]] float clearcoat_roughness_scale(thread material_constants_t &d) { return d.clearcoat_roughness_scale; }
        } }
        namespace surface { namespace api {
        [[visible]] float time(thread surface_data_t &d) { return d.time; }
        [[visible]] float4 custom_parameter(thread surface_data_t &d) { return d.custom_parameter; }
        [[visible]] float4x4 model_to_world(thread surface_data_t &d) { return d.model_to_world; }
        [[visible]] float4x4 model_to_view(thread surface_data_t &d) { return d.model_to_view; }
        [[visible]] float4x4 world_to_view(thread surface_data_t &d) { return d.world_to_view; }
        [[visible]] float4x4 view_to_projection(thread surface_data_t &d) { return d.view_to_projection; }
        [[visible]] float4x4 projection_to_view(thread surface_data_t &d) { return d.projection_to_view; }
        [[visible]] float3 model_position(thread surface_data_t &d) { return d.model_position; }
        [[visible]] float4 screen_position(thread surface_data_t &d) { return d.screen_position; }
        [[visible]] float3 world_position(thread surface_data_t &d) { return d.world_position; }
        [[visible]] float3 view_direction(thread surface_data_t &d) { return d.view_direction; }
        [[visible]] uint instance_id(thread surface_data_t &d) { return d.instance_id; }
        [[visible]] float4 color(thread surface_data_t &d) { return d.color; }
        [[visible]] float3 geometry_normal(thread surface_data_t &d) { return d.geometry_normal; }
        [[visible]] float3 geometry_tangent(thread surface_data_t &d) { return d.geometry_tangent; }
        [[visible]] float3 geometry_bitangent(thread surface_data_t &d) { return d.geometry_bitangent; }
        [[visible]] float2 uv0(thread surface_data_t &d) { return d.uv0; }
        [[visible]] float2 uv1(thread surface_data_t &d) { return d.uv1; }
        [[visible]] float4 custom_attribute(thread surface_data_t &d) { return d.custom_attribute; }
        [[visible]] float4 uv2(thread surface_data_t &d) { return float4(0.0); }
        [[visible]] float4 uv3(thread surface_data_t &d) { return float4(0.0); }
        [[visible]] float4 uv4(thread surface_data_t &d) { return float4(0.0); }
        [[visible]] float4 uv5(thread surface_data_t &d) { return float4(0.0); }
        [[visible]] float4 uv6(thread surface_data_t &d) { return float4(0.0); }
        [[visible]] float4 uv7(thread surface_data_t &d) { return float4(0.0); }
        [[visible]] half3 base_color(thread surface_data_t &d) { return d.base_color; }
        [[visible]] void set_base_color(half3 value, thread surface_data_t &d) { d.base_color = value; }
        [[visible]] float3 tangent_space_normal(thread surface_data_t &d) { return d.tangent_space_normal; }
        [[visible]] void set_tangent_space_normal(float3 value, thread surface_data_t &d) { d.tangent_space_normal = value; }
        [[visible]] half3 emissive_color(thread surface_data_t &d) { return d.emissive_color; }
        [[visible]] void set_emissive_color(half3 value, thread surface_data_t &d) { d.emissive_color = value; }
        [[visible]] half roughness(thread surface_data_t &d) { return d.roughness; }
        [[visible]] void set_roughness(half value, thread surface_data_t &d) { d.roughness = value; }
        [[visible]] half metallic(thread surface_data_t &d) { return d.metallic; }
        [[visible]] void set_metallic(half value, thread surface_data_t &d) { d.metallic = value; }
        [[visible]] half ambient_occlusion(thread surface_data_t &d) { return d.ambient_occlusion; }
        [[visible]] void set_ambient_occlusion(half value, thread surface_data_t &d) { d.ambient_occlusion = value; }
        [[visible]] half specular(thread surface_data_t &d) { return d.specular; }
        [[visible]] void set_specular(half value, thread surface_data_t &d) { d.specular = value; }
        [[visible]] half opacity(thread surface_data_t &d) { return d.opacity; }
        [[visible]] void set_opacity(half value, thread surface_data_t &d) { d.opacity = value; }
        [[visible]] half clearcoat(thread surface_data_t &d) { return d.clearcoat; }
        [[visible]] void set_clearcoat(half value, thread surface_data_t &d) { d.clearcoat = value; }
        [[visible]] half clearcoat_roughness(thread surface_data_t &d) { return d.clearcoat_roughness; }
        [[visible]] void set_clearcoat_roughness(half value, thread surface_data_t &d) { d.clearcoat_roughness = value; }
        [[visible]] half3 clearcoat_normal(thread surface_data_t &d) { return d.clearcoat_normal; }
        [[visible]] void set_clearcoat_normal(half3 value, thread surface_data_t &d) { d.clearcoat_normal = value; }
        [[visible]] thread texture::texture_data_t &textures(thread surface_data_t &d) { return d.textures; }
        [[visible]] thread material::material_constants_t &material_constants(thread surface_data_t &d) { return d.constants; }
        [[visible]] thread hover_state_t &hover_state(thread surface_data_t &d) { return d.hover; }
        [[visible]] float hover_intensity(thread hover_state_t &d) { return d.intensity; }
        [[visible]] float3 hover_position(thread hover_state_t &d) { return d.position; }
        [[visible]] float time_since_hover_start(thread hover_state_t &d) { return d.time; }
        [[visible]] bool is_active(thread hover_state_t &d) { return d.active != 0; }
        [[visible]] void environment_radiance(thread surface_data_t &d, thread half3 &diffuse, thread half3 &specular, half3 base_color, half roughness,
                                              half specular_scale, half metallic, float3 normal) {
            diffuse = half3(0.0h);
            specular = half3(0.0h);
            if (d.has_environment == 0) return;
            float3 n = normalize(normal), v = normalize(d.view_direction), base = float3(base_color);
            float3 e = normalize(d.environment_rotation * n);
            float3 matte = d.harmonics[0] * 0.282095
                + d.harmonics[1] * (0.488603 * e.y) + d.harmonics[2] * (0.488603 * e.z) + d.harmonics[3] * (0.488603 * e.x)
                + d.harmonics[4] * (1.092548 * e.x * e.y) + d.harmonics[5] * (1.092548 * e.y * e.z)
                + d.harmonics[6] * (0.315392 * (3.0 * e.z * e.z - 1.0)) + d.harmonics[7] * (1.092548 * e.x * e.z)
                + d.harmonics[8] * (0.546274 * (e.x * e.x - e.y * e.y));
            // Less what a surface that isn't metal mirrors, as RealityKit's was measured to give.
            diffuse = half3(max(matte, 0.0) * d.environment_intensity * base * (1.0 - float(metallic)) * (1.0 - 0.08 * float(specular_scale)));
            // The environment blurred by the roughness, by Karis's fit of how much a surface reflects of it.
            float r = saturate(float(roughness));
            float3 q = normalize(d.environment_rotation * reflect(-v, n));
            float ahead = abs(q.z) < 1e-6 ? 1e-6 : -q.z;
            float2 uv = float2(0.5 + atan2(q.x, ahead) / 6.28318531, acos(clamp(q.y, -1.0, 1.0)) / 3.14159265);
            float3 seen = d.environment.sample(d.environment_sampler, uv, level(r * d.environment_levels)).rgb;
            float4 k = r * float4(-1.0, -0.0275, -0.572, 0.022) + float4(1.0, 0.0425, 1.04, -0.04);
            float a = min(k.x * k.x, exp2(-9.28 * max(dot(n, v), 0.0))) * k.x + k.y;
            float2 share = float2(-1.04, 1.04) * a + k.zw;
            float3 mirror = mix(float3(0.08 * float(specular_scale)), base, float(metallic));
            specular = half3(seen * d.environment_intensity * (mirror * share.x + share.y));
        }
        } }
        namespace geometry_modifier { namespace api {
        [[visible]] float time(thread geometry_data_t &d) { return d.time; }
        [[visible]] float2 uv0_offset(thread geometry_data_t &d) { return d.uv0_offset; }
        [[visible]] float2x2 uv0_transform(thread geometry_data_t &d) { return d.uv0_transform; }
        [[visible]] float2 uv1_offset(thread geometry_data_t &d) { return d.uv1_offset; }
        [[visible]] float2x2 uv1_transform(thread geometry_data_t &d) { return d.uv1_transform; }
        [[visible]] float4 custom_parameter(thread geometry_data_t &d) { return d.custom_parameter; }
        [[visible]] float4x4 model_to_world(thread geometry_data_t &d) { return d.model_to_world; }
        [[visible]] float4x4 world_to_model(thread geometry_data_t &d) { return d.world_to_model; }
        [[visible]] float3x3 normal_to_world(thread geometry_data_t &d) { return d.normal_to_world; }
        [[visible]] float4x4 model_to_view(thread geometry_data_t &d) { return d.model_to_view; }
        [[visible]] float4x4 view_to_projection(thread geometry_data_t &d) { return d.view_to_projection; }
        [[visible]] float4x4 projection_to_view(thread geometry_data_t &d) { return d.projection_to_view; }
        [[visible]] uint vertex_id(thread geometry_data_t &d) { return d.vertex_id; }
        [[visible]] uint instance_id(thread geometry_data_t &d) { return d.instance_id; }
        [[visible]] float3 position(thread geometry_data_t &d) { return d.position; }
        [[visible]] float3 model_position_offset(thread geometry_data_t &d) { return d.model_position_offset; }
        [[visible]] void set_model_position_offset(float3 value, thread geometry_data_t &d) { d.model_position_offset = value; }
        [[visible]] float4 color(thread geometry_data_t &d) { return d.color; }
        [[visible]] void set_color(float4 value, thread geometry_data_t &d) { d.color = value; }
        [[visible]] float3 normal(thread geometry_data_t &d) { return d.normal; }
        [[visible]] void set_normal(float3 value, thread geometry_data_t &d) { d.normal = value; }
        [[visible]] float3 bitangent(thread geometry_data_t &d) { return d.bitangent; }
        [[visible]] void set_bitangent(float3 value, thread geometry_data_t &d) { d.bitangent = value; }
        [[visible]] float2 uv0(thread geometry_data_t &d) { return d.uv0; }
        [[visible]] void set_uv0(float2 value, thread geometry_data_t &d) { d.uv0 = value; }
        [[visible]] float2 uv1(thread geometry_data_t &d) { return d.uv1; }
        [[visible]] void set_uv1(float2 value, thread geometry_data_t &d) { d.uv1 = value; }
        [[visible]] float4 custom_attribute(thread geometry_data_t &d) { return d.custom_attribute; }
        [[visible]] void set_custom_attribute(float4 value, thread geometry_data_t &d) { d.custom_attribute = value; }
        [[visible]] float4 uv2(thread geometry_data_t &d) { return float4(0.0); }
        [[visible]] void set_uv2(float4 value, thread geometry_data_t &d) {}
        [[visible]] float4 uv3(thread geometry_data_t &d) { return float4(0.0); }
        [[visible]] void set_uv3(float4 value, thread geometry_data_t &d) {}
        [[visible]] float4 uv4(thread geometry_data_t &d) { return float4(0.0); }
        [[visible]] void set_uv4(float4 value, thread geometry_data_t &d) {}
        [[visible]] float4 uv5(thread geometry_data_t &d) { return float4(0.0); }
        [[visible]] void set_uv5(float4 value, thread geometry_data_t &d) {}
        [[visible]] float4 uv6(thread geometry_data_t &d) { return float4(0.0); }
        [[visible]] void set_uv6(float4 value, thread geometry_data_t &d) {}
        [[visible]] float4 uv7(thread geometry_data_t &d) { return float4(0.0); }
        [[visible]] void set_uv7(float4 value, thread geometry_data_t &d) {}
        [[visible]] thread texture::texture_data_t &textures(thread geometry_data_t &d) { return d.textures; }
        [[visible]] thread material::material_constants_t &material_constants(thread geometry_data_t &d) { return d.constants; }
        [[visible]] thread hover_state_t &hover_state(thread geometry_data_t &d) { return d.hover; }
        [[visible]] float hover_intensity(thread hover_state_t &d) { return d.intensity; }
        [[visible]] float3 hover_position(thread hover_state_t &d) { return d.position; }
        [[visible]] float time_since_hover_start(thread hover_state_t &d) { return d.time; }
        [[visible]] bool is_active(thread hover_state_t &d) { return d.active != 0; }
        } }
        }

        """

    /// So many textures, as a shader passes them.
    private static func textures(_ count: Int) -> String { (0..<count).map { "texture2d<half> t\($0)" }.joined(separator: ", ") }

    private static let common = """
            d.constants.base_color_tint = p.material_constants.base_color_tint;
            d.constants.opacity_scale = p.material_constants.opacity_scale;
            d.constants.opacity_threshold = p.material_constants.opacity_threshold;
            d.constants.roughness_scale = p.material_constants.roughness_scale;
            d.constants.metallic_scale = p.material_constants.metallic_scale;
            d.constants.specular_scale = p.material_constants.specular_scale;
            d.constants.emissive_color = p.material_constants.emissive_color;
            d.constants.clearcoat_scale = p.material_constants.clearcoat_scale;
            d.constants.clearcoat_roughness_scale = p.material_constants.clearcoat_roughness_scale;
            d.hover = { 0.0, float3(0.0), 0.0, 0 };
            d.time = p.uniforms.time;
            d.custom_parameter = p.uniforms.custom_parameter;
            d.model_to_world = p.uniforms.model_to_world;
            d.model_to_view = p.uniforms.model_to_view;
            d.view_to_projection = p.uniforms.view_to_projection;
            d.projection_to_view = p.uniforms.projection_to_view;
            d.instance_id = 0;
            d.custom_attribute = float4(0.0);
            d.color = p.geometry.color;
            // RealityKit's run up a picture, and these down it.
            d.uv0 = float2(p.geometry.uv0.x, 1.0 - p.geometry.uv0.y);
            d.uv1 = float2(p.geometry.uv1.x, 1.0 - p.geometry.uv1.y);

        """

    /// What goes before a translated fragment shader for it to call an app's surface shader as
    /// `realitykit_metal_surface_<id>`, with the parameters GLSL functions have, the textures and the environment.
    static func surface(id: String, name: String) -> String {
        """
        [[visible]] void \(name)(realitykit::surface_parameters);
        template <typename P, typename H>
        void realitykit_metal_surface_\(id)(thread P &p, \(textures(12)), _sampler2D environment, H harmonics, float4x4 rotation,
                                             float intensity, float levels, int hasEnvironment) {
            realitykit::surface::surface_data_t d;
            d.textures = { t0, t1, t2, t3, t4, t5, t6, t7, t8, t9, t10, t11 };
        \(common)
            d.world_to_view = p.uniforms.world_to_view;
            d.model_position = p.geometry.model_position;
            d.screen_position = p.geometry.screen_position;
            d.world_position = p.geometry.world_position;
            d.view_direction = p.geometry.view_direction;
            d.geometry_normal = p.geometry.normal;
            d.geometry_tangent = p.geometry.tangent.xyz;
            d.geometry_bitangent = p.geometry.bitangent;
            d.base_color = half3(p.surface.base_color);
            d.tangent_space_normal = p.surface.normal;
            d.emissive_color = half3(p.surface.emissive_color);
            d.roughness = half(p.surface.roughness);
            d.metallic = half(p.surface.metallic);
            d.ambient_occlusion = half(p.surface.ambient_occlusion);
            d.specular = half(p.surface.specular);
            d.opacity = half(p.surface.opacity);
            d.clearcoat = half(p.surface.clearcoat);
            d.clearcoat_roughness = half(p.surface.clearcoat_roughness);
            d.clearcoat_normal = half3(0.0h, 0.0h, 1.0h);
            d.environment = environment.t;
            d.environment_sampler = environment.s;
            d.has_environment = hasEnvironment;
            d.environment_intensity = intensity;
            d.environment_levels = levels;
            d.environment_rotation = float3x3(rotation[0].xyz, rotation[1].xyz, rotation[2].xyz);
            for (int i = 0; i < 9; i++) d.harmonics[i] = harmonics[i];
            \(name)(realitykit::surface_parameters { d });
            p.surface.base_color = float3(d.base_color);
            p.surface.normal = d.tangent_space_normal;
            p.surface.emissive_color = float3(d.emissive_color);
            p.surface.roughness = float(d.roughness);
            p.surface.metallic = float(d.metallic);
            p.surface.ambient_occlusion = float(d.ambient_occlusion);
            p.surface.specular = float(d.specular);
            p.surface.opacity = float(d.opacity);
            p.surface.clearcoat = float(d.clearcoat);
            p.surface.clearcoat_roughness = float(d.clearcoat_roughness);
        }

        """
    }

    /// The same for a vertex shader and a geometry modifier, called as `realitykit_metal_geometry_<id>`.
    static func geometry(id: String, name: String) -> String {
        """
        [[visible]] void \(name)(realitykit::geometry_parameters);
        template <typename P>
        void realitykit_metal_geometry_\(id)(thread P &p, \(textures(7)), int index) {
            realitykit::geometry_modifier::geometry_data_t d;
            // Its colour, normal, emissive colour, roughness, metallic, ambient occlusion and custom textures, and for the rest the nearest.
            d.textures = { t0, t0, t1, t2, t3, t4, t5, t6, t6, t3, t1, t6 };
        \(common)
            d.uv0_offset = p.uniforms.uv0_transform[2].xy;
            d.uv0_transform = float2x2(p.uniforms.uv0_transform[0].xy, p.uniforms.uv0_transform[1].xy);
            d.uv1_offset = p.uniforms.uv1_transform[2].xy;
            d.uv1_transform = float2x2(p.uniforms.uv1_transform[0].xy, p.uniforms.uv1_transform[1].xy);
            d.world_to_model = p.uniforms.world_to_model;
            // Normals turn by the inverse's transpose.
            d.normal_to_world = transpose(float3x3(d.world_to_model[0].xyz, d.world_to_model[1].xyz, d.world_to_model[2].xyz));
            d.vertex_id = uint(index);
            d.position = p.geometry.model_position;
            d.model_position_offset = p.geometry.model_position_offset;
            d.normal = p.geometry.normal;
            d.bitangent = p.geometry.bitangent;
            \(name)(realitykit::geometry_parameters { d });
            p.geometry.model_position_offset = d.model_position_offset;
            p.geometry.color = d.color;
            p.geometry.normal = d.normal;
            p.geometry.uv0 = float2(d.uv0.x, 1.0 - d.uv0.y);
            p.geometry.uv1 = float2(d.uv1.x, 1.0 - d.uv1.y);
        }

        """
    }
}
