import Foundation
import Testing
@testable import SceneReality
import SceneCore
import SceneSDL
import SDL3Swift

private let library = ShaderLibrary(source: """
// The tint's half, for the helper below to read.
const float half_amount = 0.5;

struct unused_thing { float value; };

vec3 halve(vec3 color) {
    return color * half_amount;
}

void greenSurface(inout realitykit_surface_parameters params) {
    params.surface.base_color = vec3(0.0, 1.0, 0.0);
}

void customSurface(inout realitykit_surface_parameters params) {
    params.surface.base_color = halve(params.uniforms.custom_parameter.rgb * 2.0);
}

void raise(inout realitykit_geometry_parameters params) {
    params.geometry.model_position_offset = vec3(0.0, 10.0, 0.0);
}
""")

@Suite("Custom materials")
@MainActor
struct CustomMaterialTests {

    @Test("A library finds a function by name, with what it uses and nothing else")
    func libraryFunction() throws {
        #expect(library.functionNames == ["halve", "greenSurface", "customSurface", "raise"])
        let function = try #require(library.function(named: "customSurface"))
        #expect(function.contains("const float half_amount"))
        #expect(function.contains("vec3 halve"))
        #expect(!function.contains("unused_thing"))
        #expect(!function.contains("greenSurface"))
        #expect(library.function(named: "missing") == nil)
    }

    @Test("A function the library doesn't have throws")
    func missingFunction() {
        #expect(throws: CustomMaterialError.surfaceShaderFunctionNotFound) {
            try CustomMaterial(surfaceShader: .init(named: "missing", in: library), lightingModel: .lit)
        }
    }

    @Test("The material's descriptor carries both stages, the custom value and the texture units")
    func descriptor() throws {
        var material = try CustomMaterial(surfaceShader: .init(named: "greenSurface", in: library), lightingModel: .unlit)
        material.custom.value = SIMD4(1, 2, 3, 4)
        let descriptor = material.descriptor
        #expect(descriptor.lightingModel == .unlit)
        #expect(descriptor.shaderModifiers[.surface]?.contains("greenSurface(params);") == true)
        #expect(descriptor.shaderModifiers[.geometry] != nil)
        #expect(descriptor.shaderUniforms["realitykit_custom_parameter"] == .vector4(SIMD4(1, 2, 3, 4)))
    }

    @Test("Starting from another material keeps its values")
    func fromMaterial() throws {
        var pbr = PhysicallyBasedMaterial()
        pbr.roughness = 0.25
        pbr.metallic = 0.75
        let material = try CustomMaterial(from: pbr, geometryModifier: .init(named: "raise", in: library))
        #expect(material.roughness.scale == 0.25)
        #expect(material.metallic.scale == 0.75)
        #expect(material.surfaceShader == nil)
        #expect(material.descriptor.shaderModifiers[.geometry]?.contains("raise(params);") == true)

        let unlit = try CustomMaterial(from: UnlitMaterial(color: .red), geometryModifier: .init(named: "raise", in: library))
        #expect(unlit.lightingModel == .unlit)
    }
}

/// Whether a window can be opened here: not on a headless build machine. SDL's video starts on the main thread.
@MainActor
private func canOpenWindow() throws -> Bool {
    do {
        try SDL.initialize(subSystems: [.video])
        return true
    } catch {
        if ProcessInfo.processInfo.environment["SCENE_REQUIRE_RENDER_TESTS"] == "1" { throw error }
        return false
    }
}

@Suite("Drawing custom materials with OpenGL", .serialized, .enabled("Needs a display") { try await canOpenWindow() })
@MainActor
struct CustomMaterialRenderTests {

    private func pixel(_ image: ImageBuffer, x: Int, y: Int) -> SIMD4<UInt8> {
        let p = y * image.bytesPerRow + x * 4
        return SIMD4(image.pixels[p], image.pixels[p + 1], image.pixels[p + 2], image.pixels[p + 3])
    }

    /// A box with the material in front of the camera, over blue; the middle pixel, and the shader errors.
    private func render(_ material: any Material) throws -> (SIMD4<UInt8>, Int) {
        let backend = try SDLOffscreenRenderBackend(profile: .core)
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 64, height: 64), backend: backend)
        view.environment.background = .color(.blue)
        let anchor = AnchorEntity(world: SIMD3(0, 0, -3))
        anchor.addChild(ModelEntity(mesh: .generateBox(size: 1), materials: [material]))
        view.scene.addAnchor(anchor)
        let image = try #require(view.renderFrame(atTime: 0))
        for (_, error) in backend.renderer.shaderModifierErrors { Issue.record("\(error)") }
        return (pixel(image, x: 32, y: 32), backend.renderer.shaderModifierErrors.count)
    }

    @Test("A surface shader sets the colour")
    func surfaceShader() throws {
        let material = try CustomMaterial(surfaceShader: .init(named: "greenSurface", in: library), lightingModel: .unlit)
        let (middle, errors) = try render(material)
        #expect(errors == 0)
        #expect(middle.y > 200 && middle.x < 40 && middle.z < 40)
    }

    /// With its environment's, its shadows' and its layers', that's all a shader has room for.
    @Test("A lit surface shader reads all six of its textures, each from its own")
    func allTextures() throws {
        let library = ShaderLibrary(source: """
        void sixTextures(inout realitykit_surface_parameters params) {
            vec2 uv = params.geometry.uv0;
            params.surface.base_color = vec3(0.0);
            params.surface.specular = 0.0;
            vec3 sum = texture(textures.base_color, uv).rgb + texture(textures.metallic, uv).rgb + texture(textures.normal, uv).rgb;
            sum += texture(textures.ambient_occlusion, uv).rgb + texture(textures.emissive_color, uv).rgb;
            params.surface.emissive_color = sum + texture(textures.custom, uv).rgb;
        }
        """)
        func glow(_ light: SIMD3<Float>) throws -> CustomMaterial.Texture {
            let image = ImageBuffer(width: 1, height: 1, format: .rgba32Float, pixels: withUnsafeBytes(of: SIMD4(light, 1)) { Array($0) })
            return .init(try TextureResource(image: image, options: .init(semantic: .raw)))
        }
        var material = try CustomMaterial(surfaceShader: .init(named: "sixTextures", in: library), lightingModel: .lit)
        material.baseColor.texture = try glow([0.1, 0, 0])
        material.metallic.texture = try glow([0.2, 0, 0])
        material.normal.texture = try glow([0, 0.1, 0])
        material.ambientOcclusion.texture = try glow([0, 0.3, 0])
        material.emissiveColor.texture = try glow([0, 0, 0.1])
        material.custom.texture = try glow([0, 0, 0.4])
        let backend = try SDLOffscreenRenderBackend(profile: .core)
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 16, height: 16), backend: backend)
        view.mapsTones = false
        let anchor = AnchorEntity(world: SIMD3(0, 0, -2))
        anchor.addChild(ModelEntity(mesh: .generatePlane(width: 4, height: 4), materials: [material]))
        view.scene.addAnchor(anchor)
        let middle = pixel(try #require(view.renderFrame(atTime: 0)), x: 8, y: 8)
        for (_, error) in backend.renderer.shaderModifierErrors { Issue.record("\(error)") }
        for (shown, light) in zip([middle.x, middle.y, middle.z], [0.3, 0.4, 0.5] as [Float]) {
            #expect(abs(Float(shown) - powf(light, 1 / 2.2) * 255) < 5, "\(middle)")
        }
    }

    @Test("A surface shader reads the custom value through a helper")
    func customValue() throws {
        var material = try CustomMaterial(surfaceShader: .init(named: "customSurface", in: library), lightingModel: .unlit)
        material.custom.value = SIMD4(1, 0, 0, 1)
        let (middle, _) = try render(material)
        #expect(middle.x > 200 && middle.y < 40 && middle.z < 40)
    }

    @Test("A lit surface shader draws lit")
    func litSurfaceShader() throws {
        let material = try CustomMaterial(surfaceShader: .init(named: "greenSurface", in: library), lightingModel: .lit)
        let (middle, errors) = try render(material)
        #expect(errors == 0)
        #expect(middle.y > middle.x && middle.y > middle.z)
    }

    @Test("A geometry modifier moves the box out of view")
    func geometryModifier() throws {
        let material = try CustomMaterial(from: UnlitMaterial(color: .red), geometryModifier: .init(named: "raise", in: library))
        let (middle, errors) = try render(material)
        #expect(errors == 0)
        #expect(middle.z > 200 && middle.x < 40)
    }
}
