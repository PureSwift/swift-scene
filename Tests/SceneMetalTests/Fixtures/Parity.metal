// Parity.metallib is this, compiled against RealityKit's own headers for macOS 15 and later:
//
//   xcrun -sdk macosx metal -mmacosx-version-min=15.0 -c Parity.metal -o Parity.air
//   xcrun -sdk macosx metallib Parity.air -o Parity.metallib
#include <metal_stdlib>
#include <RealityKit/RealityKit.h>
using namespace metal;

// One of a surface's values as a grey, picked by the material's custom value, for measuring a renderer.
[[visible]] void paritySurface(realitykit::surface_parameters params)
{
    constexpr sampler s(address::clamp_to_edge, filter::nearest);
    int pick = int(params.uniforms().custom_parameter().x + 0.5);
    float2 uv = params.geometry().uv0();
    float v = 0;
    switch (pick) {
    case 0: v = uv.x; break;
    case 1: v = uv.y; break;
    case 2: v = fract(params.uniforms().time()); break;
    case 3: v = params.surface().base_color().g; break;
    case 4: v = params.surface().roughness(); break;
    case 5: v = params.surface().metallic(); break;
    case 6: v = params.surface().opacity(); break;
    case 7: v = params.surface().specular(); break;
    case 8: v = params.surface().ambient_occlusion(); break;
    case 9: v = params.material_constants().base_color_tint().g; break;
    case 10: v = params.textures().base_color().sample(s, uv).g; break;
    case 11: v = params.geometry().normal().z; break;
    case 12: v = params.geometry().world_position().x + 0.5; break;
    case 13: v = params.geometry().model_position().x + 0.5; break;
    case 14: v = params.geometry().view_direction().z; break;
    case 15: v = params.geometry().screen_position().x / 64; break;
    case 16: v = params.geometry().screen_position().y / 64; break;
    case 17: v = params.surface().normal().z; break;
    case 18: v = params.surface().emissive_color().g; break;
    case 19: v = params.material_constants().roughness_scale(); break;
    case 20: v = params.geometry().tangent().x; break;
    case 21: v = params.geometry().bitangent().y; break;
    case 22: v = params.geometry().color().g; break;
    case 23: v = params.textures().custom().sample(s, uv).g; break;
    case 24: v = params.uniforms().model_to_world()[3].x + 0.5; break;
    case 25: v = params.uniforms().custom_parameter().w; break;
    case 26: v = params.material_constants().opacity_scale(); break;
    case 27: v = params.material_constants().metallic_scale(); break;
    case 28: v = params.material_constants().emissive_color().g; break;
    case 29: v = params.geometry().uv1().x; break;
    case 30: v = -(params.uniforms().model_to_view() * float4(params.geometry().model_position(), 1)).z / 4; break;
    case 31: v = params.uniforms().view_to_projection()[0][0] / 4; break;
    case 32: v = params.material_constants().specular_scale(); break;
    case 33: v = params.textures().emissive_color().sample(s, uv).g; break;
    case 34: v = params.textures().roughness().sample(s, uv).g; break;
    case 35: v = params.textures().metallic().sample(s, uv).g; break;
    case 36: v = params.geometry().screen_position().z; break;
    case 37: v = params.geometry().screen_position().w / 4; break;
    // The environment's light on a matte surface, and what a smooth one and a mirror of metal reflect of it.
    case 38: v = params.lighting().environment_radiance(half3(0.8h), 0.5h, 0.0h, 0.5h, params.geometry().normal()).diffuse.g; break;
    case 39: v = params.lighting().environment_radiance(half3(0.8h), 0.5h, 0.0h, 0.5h, params.geometry().normal()).specular.g; break;
    case 40: v = params.lighting().environment_radiance(half3(0.8h), 0.0h, 1.0h, 0.5h, params.geometry().normal()).specular.g; break;
    case 41: v = params.lighting().environment_radiance(half3(0.8h), 0.5h, 1.0h, 0.5h, params.geometry().normal()).diffuse.g; break;
    }
    // Unlit, it's the emissive colour that shows.
    params.surface().set_base_color(half3(0));
    params.surface().set_emissive_color(half3(v));
}

// Moves a model by the custom value's second and third parts, and gives its vertices a grey.
[[visible]] void parityGeometry(realitykit::geometry_parameters params)
{
    float4 custom = params.uniforms().custom_parameter();
    params.geometry().set_model_position_offset(float3(custom.y, custom.z, 0));
    params.geometry().set_color(float4(0.25, 0.5, 0.75, 1));
}
