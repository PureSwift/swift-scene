#if canImport(Metal)
import Foundation
import Metal
import Testing
import SceneCore
import SceneGL
import SceneMetal
import SceneReality
import SceneSDL
import SDL3Swift

/// Whether a window can be opened here, for OpenGL to draw in.
@MainActor
private func canOpenWindow() -> Bool {
    (try? SDL.initialize(subSystems: [.video])) != nil
}

/// A `CustomMaterial`'s compiled Metal shaders, drawn with Metal.
///
/// `Fixtures/Parity.metallib` is compiled against RealityKit's own headers, so what calls into this renderer is what an
/// app's library would. Its surface shader shows one of its values as a grey, and RealityKit's `RealityRenderer` on
/// macOS 27 was measured drawing the same scene with it: the figures below.
@Suite("Custom materials from Metal libraries", .serialized, .enabled("Needs a GPU") { MTLCreateSystemDefaultDevice() != nil })
@MainActor
struct CustomMaterialMetalTests {

    private static func library() throws -> any MTLLibrary {
        let url = try #require(Bundle.module.url(forResource: "Parity", withExtension: "metallib", subdirectory: "Fixtures"))
        return try #require(MTLCreateSystemDefaultDevice()).makeLibrary(URL: url)
    }

    private static func greys(_ values: [UInt8]) throws -> CustomMaterial.Texture {
        let image = ImageBuffer(width: 2, height: 2, format: .rgba8, pixels: values.flatMap { [$0, $0, $0, 255] })
        return CustomMaterial.Texture(try TextureResource(image: image, options: .init(semantic: .raw)))
    }

    private static func green(_ image: ImageBuffer, _ x: Int, _ y: Int) -> Int { Int(image.pixels[y * image.bytesPerRow + x * 4 + 1]) }

    /// The scene measured: a plane a metre square, a little right of and above a camera two metres back, in a picture
    /// of 64 pixels square.
    private struct Stage {
        let backend: any SnapshotRenderBackend
        let view: ARView
        let model: ModelEntity

        @MainActor
        init(_ backend: any SnapshotRenderBackend, width: Int = 64, height: Int = 64) {
            self.backend = backend
            view = ARView(frame: CGRect(x: 0, y: 0, width: width, height: height), backend: backend)
            view.environment.background = .color(.black)
            let camera = PerspectiveCamera()
            camera.position = SIMD3(0, 0, 2)
            model = ModelEntity(mesh: .generatePlane(width: 1, height: 1), materials: [])
            model.position = SIMD3(0.1, 0.05, 0)
            let anchor = AnchorEntity(world: .zero)
            anchor.addChild(model)
            anchor.addChild(camera)
            view.scene.addAnchor(anchor)
        }

        @MainActor
        func draw(_ material: any Material, atTime time: TimeInterval = 0, sourceLocation: SourceLocation = #_sourceLocation) throws -> ImageBuffer {
            model.model?.materials = [material]
            let image = try #require(view.renderFrame(atTime: time), sourceLocation: sourceLocation)
            if let metal = backend as? MetalRenderBackend {
                #expect(metal.renderer.shaderModifierErrors.isEmpty && metal.pipelineErrors.isEmpty,
                        "\(metal.renderer.shaderModifierErrors.values.map { "\($0)" } + metal.pipelineErrors)", sourceLocation: sourceLocation)
            }
            return image
        }
    }

    /// The material measured, with a texture of four greys for each of its values.
    private static func material(_ library: any MTLLibrary, geometry: Bool = false, lightingModel: CustomMaterial.LightingModel = .unlit) throws -> CustomMaterial {
        var material = try CustomMaterial(surfaceShader: .init(named: "paritySurface", in: library),
                                          geometryModifier: geometry ? .init(named: "parityGeometry", in: library) : nil, lightingModel: lightingModel)
        material.baseColor = .init(tint: .init(red: 0.2, green: 0.6, blue: 0.4, alpha: 1), texture: try greys([64, 128, 191, 255]))
        material.roughness = .init(scale: 0.3, texture: try greys([200, 150, 100, 50]))
        material.metallic = .init(scale: 0.7, texture: try greys([240, 180, 120, 60]))
        material.specular = .init(scale: 0.4)
        material.emissiveColor = .init(color: .init(red: 0.1, green: 0.2, blue: 0.3, alpha: 1), texture: try greys([16, 48, 80, 112]))
        material.custom.texture = try greys([32, 96, 160, 224])
        return material
    }

    /// What this draws for each level of light a surface gives off, as a view's tone curve and encoding leave it: found
    /// by drawing them all, with a GLSL shader that's known to.
    private static func levels(_ backend: MetalRenderBackend) throws -> [Int] {
        let ramp = ShaderLibrary(source: """
        void ramp(inout realitykit_surface_parameters params) {
            params.surface.base_color = vec3(floor(params.geometry.screen_position.x) / 255.0);
        }
        """)
        let stage = Stage(backend, width: 256, height: 4)
        stage.model.position = SIMD3(0, 0, 0)
        stage.model.scale = SIMD3(repeating: 200)
        let image = try stage.draw(try CustomMaterial(surfaceShader: .init(named: "ramp", in: ramp), lightingModel: .unlit))
        let found = (0..<256).map { green(image, $0, 2) }
        try #require(found[0] == 0 && found[255] > 150 && found[64] > found[32], "\(found)")
        return found
    }

    /// RealityKit's green, of 255 and before any encoding, at two places in the picture, for each value the shader picks.
    private static let measured: [(pick: Int, what: String, first: Int, second: Int)] = [
        (0, "uv0.x", 180, 51), (1, "uv0.y", 147, 37), (3, "base colour to begin with", 0, 0), (4, "roughness to begin with", 0, 0),
        (5, "metallic to begin with", 0, 0), (6, "opacity to begin with", 255, 255), (7, "specular to begin with", 0, 0),
        (8, "ambient occlusion to begin with", 255, 255), (9, "the tint", 79, 79), (10, "the colour's texture", 255, 64),
        (11, "the normal", 255, 255), (12, "the world position", 206, 77), (13, "the model position", 180, 51),
        (14, "the view direction", 252, 251), (15, "the screen position across", 161, 106), (16, "the screen position down", 114, 161),
        (17, "the tangent-space normal to begin with", 255, 255), (18, "emissive colour to begin with", 0, 0), (19, "roughness's scale", 77, 77),
        (20, "the tangent", 255, 255), (21, "the bitangent", 255, 255), (22, "a colour the mesh hasn't", 0, 0), (23, "the custom texture", 224, 32),
        (24, "model to world", 153, 153), (25, "the custom value", 159, 159), (26, "opacity's scale", 255, 255), (27, "metallic's scale", 179, 179),
        (28, "the emissive colour", 8, 8), (30, "model to view", 128, 128), (31, "the projection", 110, 110), (32, "specular's scale", 102, 102),
        (33, "the emissive texture", 112, 16), (34, "roughness's texture", 50, 200), (35, "metallic's texture", 60, 240),
        (36, "the screen position's depth", 1, 1), (37, "the screen position's fourth part", 32, 32),
    ]

    @Test("A surface shader compiled against RealityKit's headers reads what RealityKit's gives it")
    func surfaceShaderReadsRealityKitsValues() throws {
        let backend = try MetalRenderBackend()
        let levels = try Self.levels(backend)
        let stage = Stage(backend)
        var material = try Self.material(try Self.library())
        for (pick, what, first, second) in Self.measured {
            material.custom.value = SIMD4(Float(pick), 0, 0, 0.625)
            let image = try stage.draw(material)
            let drawn = [Self.green(image, 40, 28), Self.green(image, 26, 40)]
            // Within two of RealityKit's levels either way.
            for (ours, theirs) in zip(drawn, [first, second]) {
                let range = levels[max(theirs - 2, 0)] - 1...levels[min(theirs + 2, 255)] + 1
                #expect(range.contains(ours), "\(what): \(ours), where RealityKit's \(theirs) is \(levels[theirs])")
            }
            #expect(Self.green(image, 2, 2) == 0, "nothing's drawn off the plane")
        }
    }

    @Test("Its time is the scene's")
    func time() throws {
        let backend = try MetalRenderBackend()
        let levels = try Self.levels(backend)
        let stage = Stage(backend)
        var material = try Self.material(try Self.library())
        material.custom.value = SIMD4(2, 0, 0, 0)
        // A quarter of a second on from its first frame.
        #expect(Self.green(try stage.draw(material, atTime: 1), 40, 28) == 0)
        let image = try stage.draw(material, atTime: 1.25)
        #expect(abs(Self.green(image, 40, 28) - levels[64]) <= 2, "\(Self.green(image, 40, 28))")
    }

    @Test("A lit surface starts white and an unlit one black, and only what an unlit one gives off shows")
    func lightingModels() throws {
        let backend = try MetalRenderBackend()
        let stage = Stage(backend)
        var lit = try Self.material(try Self.library(), lightingModel: .lit)
        lit.custom.value = SIMD4(3, 0, 0, 0)
        // It gives off its own colour to begin with: white, so all there can be.
        let white = Self.green(try stage.draw(lit), 40, 28)
        lit.custom.value = SIMD4(4, 0, 0, 0)
        let dark = Self.green(try stage.draw(lit), 40, 28)
        #expect(white > 200 && white > dark + 100, "\(white) \(dark)")
    }

    @Test("A geometry modifier moves the model and gives its vertices a colour the surface shader reads")
    func geometryModifier() throws {
        let backend = try MetalRenderBackend()
        let levels = try Self.levels(backend)
        let stage = Stage(backend)
        var material = try Self.material(try Self.library(), geometry: true)
        // Half a metre right and a quarter up; and the colour's green, a half.
        material.custom.value = SIMD4(22, 0.5, 0.25, 0)
        let image = try stage.draw(material)
        for (x, y) in [(40, 28), (56, 18)] { #expect(abs(Self.green(image, x, y) - levels[128]) <= 2, "\(Self.green(image, x, y))") }
        #expect(Self.green(image, 10, 50) == 0, "where it was is empty")
        // Not moved, it's where the surface shader alone leaves it.
        material.custom.value = SIMD4(22, 0, 0, 0)
        #expect(abs(Self.green(try stage.draw(material), 26, 40) - levels[128]) <= 2)
    }

    @Test("Another material's surface stays under a compiled geometry modifier")
    func geometryModifierAlone() throws {
        let backend = try MetalRenderBackend()
        let stage = Stage(backend)
        var plain = UnlitMaterial(color: .init(red: 0, green: 1, blue: 0, alpha: 1))
        plain.blending = .opaque
        var material = try CustomMaterial(from: plain, geometryModifier: .init(named: "parityGeometry", in: try Self.library()))
        material.custom.value = SIMD4(0, 0.5, 0.25, 0)
        let image = try stage.draw(material)
        #expect(Self.green(image, 56, 18) > 150 && Self.green(image, 10, 50) == 0, "\(Self.green(image, 56, 18))")
    }

    @Test("The environment's light is what RealityKit's gives: matte, mirrored a little, and by metal")
    func environmentRadiance() throws {
        let backend = try MetalRenderBackend()
        let levels = try Self.levels(backend)
        let stage = Stage(backend)
        // A grey sky all over, of half white's light: 188 as it's encoded.
        let sky = ImageBuffer(width: 64, height: 32, format: .rgba8, pixels: [UInt8](repeating: 188, count: 64 * 32 * 4))
        stage.view.environment.lighting.resource = try EnvironmentResource(equirectangular: sky, options: .init())
        var material = try Self.material(try Self.library())
        for (pick, theirs) in [(38, 99), (39, 5), (40, 102), (41, 0)] {
            material.custom.value = SIMD4(Float(pick), 0, 0, 0)
            let ours = Self.green(try stage.draw(material), 40, 28)
            let range = levels[max(theirs - 4, 0)] - 1...levels[min(theirs + 4, 255)] + 1
            #expect(range.contains(ours), "\(pick): \(ours), where RealityKit's \(theirs) is \(levels[theirs])")
        }
    }

    @Test("A function the library hasn't throws, as RealityKit's does")
    func missingFunctions() throws {
        let library = try Self.library()
        #expect(throws: CustomMaterialError.surfaceShaderFunctionNotFound) {
            try CustomMaterial(surfaceShader: .init(named: "nothing", in: library), lightingModel: .unlit)
        }
        #expect(throws: CustomMaterialError.geometryModifierFunctionNotFound) {
            try CustomMaterial(surfaceShader: .init(named: "paritySurface", in: library), geometryModifier: .init(named: "nothing", in: library),
                               lightingModel: .unlit)
        }
    }

    @Test("OpenGL draws the material without its compiled functions", .enabled("Needs a display") { await canOpenWindow() })
    func openGLDrawsWithout() throws {
        let backend = try SDLOffscreenRenderBackend(profile: .core)
        let stage = Stage(backend)
        var plain = UnlitMaterial(color: .init(red: 0, green: 1, blue: 0, alpha: 1))
        plain.blending = .opaque
        let library = try Self.library()
        var material = try CustomMaterial(from: plain, surfaceShader: .init(named: "paritySurface", in: library),
                                          geometryModifier: .init(named: "parityGeometry", in: library))
        material.custom.value = SIMD4(9, 0.5, 0.25, 0)
        let image = try stage.draw(material)
        #expect(backend.renderer.shaderModifierErrors.isEmpty, "\(backend.renderer.shaderModifierErrors)")
        // Where it is unmoved, in its own green.
        #expect(Self.green(image, 26, 40) > 150 && Self.green(image, 56, 18) == 0)
    }
}
#endif
