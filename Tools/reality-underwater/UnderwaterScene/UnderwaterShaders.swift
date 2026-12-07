import SceneReality

/// The demo's GLSL: surface shaders and geometry modifiers for its custom materials, and the water pass drawn over
/// each frame.
enum UnderwaterShaders {

    /// The custom materials' functions, found by name as an app's Metal functions are in RealityKit.
    static let library = ShaderLibrary(source: """
    // Cheap value noise, for the sand, the octopus's skin and the caustics.
    float valueHash(vec2 p) {
        p = fract(p * vec2(123.34, 456.21));
        p += dot(p, p + 45.32);
        return fract(p.x * p.y);
    }

    float valueNoise(vec2 p) {
        vec2 i = floor(p);
        vec2 f = fract(p);
        vec2 u = f * f * (3.0 - 2.0 * f);
        return mix(mix(valueHash(i), valueHash(i + vec2(1.0, 0.0)), u.x),
                   mix(valueHash(i + vec2(0.0, 1.0)), valueHash(i + vec2(1.0, 1.0)), u.x), u.y);
    }

    // The bright web sunlight makes through moving waves, on a point of the floor.
    float caustics(vec2 p, float time) {
        vec2 q = p * 1.7;
        float a = sin(q.x + sin(q.y * 1.3 + time * 0.8) * 1.2 + time * 0.5);
        float b = sin(q.y * 1.1 + sin(q.x * 1.7 - time * 0.6) * 1.1 - time * 0.4);
        float c = sin((q.x + q.y) * 0.8 + sin(q.x * 0.9 + time * 0.7));
        float web = 1.0 - abs(a + b + c) / 3.0;
        return pow(clamp(web, 0.0, 1.0), 6.0);
    }

    // The sea floor: rippled sand lit by caustics.
    void sandSurface(inout realitykit_surface_parameters params) {
        vec3 world = params.geometry.world_position;
        float grain = valueNoise(world.xz * 9.0) * 0.12 + valueNoise(world.xz * 1.3) * 0.18;
        float ripples = sin(world.x * 6.0 + valueNoise(world.xz * 0.7) * 6.0) * 0.04;
        vec3 sand = vec3(0.62, 0.53, 0.36) * (0.8 + grain + ripples);
        float light = caustics(world.xz, params.uniforms.time);
        params.surface.base_color = sand;
        params.surface.emissive_color = vec3(0.55, 0.75, 0.85) * light * 0.3;
        params.surface.roughness = 0.95;
    }

    // Seaweed bends with the current, more the higher up the stalk, each stalk in its own phase.
    void seaweedSway(inout realitykit_geometry_parameters params) {
        float height = max(params.geometry.model_position.y, 0.0);
        vec2 root = params.uniforms.model_to_world[3].xz;
        float phase = root.x * 1.7 + root.y * 2.3;
        float time = params.uniforms.time;
        float bend = pow(height, 1.4);
        params.geometry.model_position_offset.x = sin(time * 1.1 + phase - height * 1.2) * 0.12 * bend;
        params.geometry.model_position_offset.z = cos(time * 0.8 + phase * 1.3 - height) * 0.06 * bend;
    }

    // Darker at the root, lighter and yellower toward the tips, in the stalk's tint.
    void seaweedSurface(inout realitykit_surface_parameters params) {
        float along = params.geometry.uv0.y;
        vec3 root = vec3(0.05, 0.22, 0.10);
        vec3 tip = vec3(0.35, 0.62, 0.18);
        float veins = 0.9 + 0.1 * sin(params.geometry.uv0.x * 40.0);
        params.surface.base_color = mix(root, tip, along) * params.uniforms.custom_parameter.rgb * veins;
        params.surface.roughness = 0.6;
        params.surface.specular = 0.3;
    }

    // A fish's tail beats from side to side, more toward the tail; the custom value's w is the fish's phase.
    void fishSwim(inout realitykit_geometry_parameters params) {
        float z = params.geometry.model_position.z;
        float behind = smoothstep(-0.06, 0.2, z);
        float phase = params.uniforms.custom_parameter.w;
        params.geometry.model_position_offset.x = sin(params.uniforms.time * 9.0 + phase - z * 14.0) * 0.035 * behind;
    }

    // A fish's back in its colour, with stripes, over a silver belly.
    void fishSurface(inout realitykit_surface_parameters params) {
        vec2 uv = params.geometry.uv0;
        vec3 back = params.uniforms.custom_parameter.rgb;
        vec3 belly = vec3(0.78, 0.8, 0.82);
        float stripes = smoothstep(0.35, 0.5, sin(uv.x * 34.0)) * smoothstep(0.35, 0.75, uv.y) * 0.5;
        vec3 color = mix(belly, back, smoothstep(0.15, 0.45, uv.y));
        params.surface.base_color = color * (1.0 - stripes);
        params.surface.roughness = 0.35;
        params.surface.metallic = 0.1;
        params.surface.specular = 0.5;
    }

    // The octopus breathes, and its arms curl in waves running out to their tips. How far out a point is, and which
    // way, say where it is on an arm, so this moves any octopus resting on its origin about 1.3 m across.
    void octopusMove(inout realitykit_geometry_parameters params) {
        vec3 p = params.geometry.model_position;
        float radius = length(p.xz);
        float along = smoothstep(0.12, 0.65, radius);
        float arm = atan(p.z, p.x);
        float time = params.uniforms.time;
        float alarm = params.uniforms.custom_parameter.w;
        float speed = 1.6 + alarm * 4.0;
        float wave = sin(time * speed + arm * 4.0 - along * 7.0);
        vec2 outward = radius > 0.0001 ? p.xz / radius : vec2(0.0);
        params.geometry.model_position_offset.y = wave * 0.05 * along;
        params.geometry.model_position_offset.xz = outward * cos(time * speed * 0.7 + arm * 4.0 - along * 5.0) * 0.06 * along;
        float mantle = (1.0 - along) * smoothstep(0.08, 0.2, p.y);
        params.geometry.model_position_offset.xz += p.xz * sin(time * 1.4) * 0.06 * mantle;
    }

    // Mottled in its own colours when calm; when alarmed, red with pale spots, pulsing.
    void octopusSurface(inout realitykit_surface_parameters params) {
        vec3 p = params.geometry.model_position;
        float alarm = params.uniforms.custom_parameter.w;
        float mottle = valueNoise(p.xz * 14.0 + p.y * 9.0) * 0.6 + valueNoise(p.xy * 31.0) * 0.4;
        vec3 calm = params.surface.base_color * (0.8 + 0.4 * mottle);
        float spots = smoothstep(0.62, 0.7, valueNoise(p.xz * 22.0 + p.y * 17.0));
        vec3 alarmed = mix(vec3(0.75, 0.08, 0.05), vec3(1.0, 0.85, 0.75), spots);
        params.surface.base_color = mix(calm, alarmed, alarm);
        float pulse = 0.5 + 0.5 * sin(params.uniforms.time * 10.0);
        params.surface.emissive_color = vec3(0.6, 0.05, 0.02) * alarm * pulse * 0.6;
        params.surface.roughness = 0.45;
        params.surface.specular = 0.6;
    }

    // A textured fish in its own colours, tinted toward the custom value's colour so the school varies.
    void fishTintedSurface(inout realitykit_surface_parameters params) {
        params.surface.base_color *= mix(vec3(1.0), params.uniforms.custom_parameter.rgb, 0.5);
        params.surface.roughness = 0.4;
        params.surface.specular = 0.6;
    }
    """)

    /// Distance fog in the water's colour, lighter toward the surface, with shafts of light from above, red light
    /// absorbed first, and a soft vignette.
    static let waterPass = ARView.PostProcessEffect(source: """
    #pragma arguments
    vec3 shallowColor;
    vec3 deepColor;
    float density;
    #pragma body
    vec4 postProcess(vec2 uv) {
        vec3 color = texture(u_sourceColor, uv).rgb;
        float depth = texture(u_sourceDepth, uv).r;
        vec4 point = u_inverseProjection * vec4(uv * 2.0 - 1.0, depth * 2.0 - 1.0, 1.0);
        float dist = depth < 1.0 ? length(point.xyz / point.w) : 1000.0;

        vec3 water = mix(deepColor, shallowColor, smoothstep(0.0, 1.0, uv.y));
        float slant = uv.x + uv.y * 0.35;
        float shafts = 0.5 + 0.5 * sin(slant * 23.0 + u_time * 0.35) * sin(slant * 37.0 - u_time * 0.23);
        water += shallowColor * pow(shafts, 3.0) * smoothstep(0.25, 1.0, uv.y) * 0.45;

        float absorbed = 1.0 - exp(-0.12 * dist);
        color *= mix(vec3(1.0), vec3(0.55, 0.85, 1.0), absorbed);
        float fog = 1.0 - exp(-density * dist);
        vec3 result = mix(color, water, fog);

        vec2 fromMiddle = uv - 0.5;
        result *= 1.0 - dot(fromMiddle, fromMiddle) * 0.7;
        return vec4(result, 1.0);
    }
    """, uniforms: [
        "shallowColor": .vector3(SIMD3(0.16, 0.48, 0.62)),
        "deepColor": .vector3(SIMD3(0.01, 0.08, 0.17)),
        "density": .float(0.085),
    ])
}
