import Foundation
import Testing
@testable import SceneReality
import SceneCore
import SceneSDL
import SDL3Swift

private let library = ShaderLibrary(source: """
void varnish(inout realitykit_surface_parameters params) {
    params.surface.clearcoat = 1.0;
    params.surface.clearcoat_roughness = 0.0;
}

void placedU(inout realitykit_surface_parameters params) {
    vec3 uv = params.uniforms.uv0_transform * vec3(params.geometry.uv0, 1.0);
    params.surface.base_color = vec3(uv.x, 0.0, 0.0);
}
""")

@Suite("Plane corners, texture placement and a surface's clear layer")
@MainActor
struct SurfaceFeatureTests {

    @Test("A plane's corner radius rounds it; a horizontal plane's texture covers it once")
    func planes() throws {
        let square = MeshResource.generatePlane(width: 1, height: 1)
        let rounded = MeshResource.generatePlane(width: 1, height: 1, cornerRadius: 0.2)
        #expect(rounded.mesh.vertexCount > square.mesh.vertexCount)
        #expect(abs(rounded.bounds.max.x - 0.5) < 1e-5 && abs(rounded.bounds.max.y - 0.5) < 1e-5)
        let floor = MeshResource.generatePlane(width: 2, depth: 2, cornerRadius: 0.5)
        #expect(abs(floor.bounds.max.x - 1) < 1e-5 && abs(floor.bounds.max.z - 1) < 1e-5 && floor.bounds.max.y == 0)
        let uv = try #require(floor.mesh.stream(.textureCoordinate(0))).data
        #expect(uv.min() == 0 && uv.max() == 1)
    }

    @Test("A texture coordinate transform scales, then turns, then offsets, and places the material's textures")
    func placement() throws {
        let transform = CustomMaterial.TextureCoordinateTransform(offset: SIMD2(0.5, 0), scale: SIMD2(2, 1),
                                                                  rotation: .pi / 2)
        let m = transform.matrix
        // (1, 0): scaled to (2, 0), turned to (0, 2), offset to (0.5, 2).
        let moved = m.columns.0 * 1 + m.columns.3
        #expect(abs(moved.x - 0.5) < 1e-5 && abs(moved.y - 2) < 1e-5)

        var material = try CustomMaterial(surfaceShader: .init(named: "placedU", in: library), lightingModel: .unlit)
        material.textureCoordinateTransform = transform
        material.secondaryTextureCoordinateTransform = .init(scale: SIMD2(3, 3))
        let descriptor = material.descriptor
        #expect(descriptor.diffuse.contentsTransform == m && descriptor.normal.contentsTransform == m)
        #expect(descriptor.shaderUniforms["realitykit_uv0_transform"] == .matrix4(m))
        #expect(descriptor.shaderUniforms["realitykit_uv1_transform"]
                == .matrix4(CustomMaterial.TextureCoordinateTransform(scale: SIMD2(3, 3)).matrix))
    }

    @Test("A surface shader's clear layer is drawn only with the clearcoat lighting model")
    func surfaceClearcoat() throws {
        var material = try CustomMaterial(surfaceShader: .init(named: "varnish", in: library), lightingModel: .lit)
        let write = "_surface.clearCoat = params.surface.clearcoat"
        #expect(!(material.descriptor.shaderModifiers[.surface] ?? "").contains(write))
        material.lightingModel = .clearcoat
        #expect((material.descriptor.shaderModifiers[.surface] ?? "").contains(write))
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

@Suite("Drawing texture placement and a surface's clear layer with OpenGL", .serialized,
       .enabled("Needs a display") { try await canOpenWindow() })
@MainActor
struct SurfaceFeatureRenderTests {

    private func pixel(_ image: ImageBuffer, x: Int, y: Int) -> SIMD3<Int> {
        let p = y * image.bytesPerRow + x * 4
        return SIMD3(Int(image.pixels[p]), Int(image.pixels[p + 1]), Int(image.pixels[p + 2]))
    }

    private func render(_ material: any Material, mesh: MeshResource, at position: SIMD3<Float>,
                        environment: EnvironmentResource? = nil) throws -> ImageBuffer {
        let backend = try SDLOffscreenRenderBackend(profile: .core)
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 64, height: 64), backend: backend)
        view.environment.background = .color(.black)
        view.environment.lighting.resource = environment
        let anchor = AnchorEntity(world: position)
        anchor.addChild(ModelEntity(mesh: mesh, materials: [material]))
        view.scene.addAnchor(anchor)
        let image = try #require(view.renderFrame(atTime: 0))
        for (_, error) in backend.renderer.shaderModifierErrors { Issue.record("\(error)") }
        return image
    }

    @Test("A surface shader reads the primary transform: offset, the box's middle is redder")
    func surfacePlacement() throws {
        var material = try CustomMaterial(surfaceShader: .init(named: "placedU", in: library), lightingModel: .unlit)
        let plain = pixel(try render(material, mesh: .generateBox(size: 1), at: SIMD3(0, 0, -3)), x: 32, y: 32)
        material.textureCoordinateTransform = .init(offset: SIMD2(0.4, 0))
        let moved = pixel(try render(material, mesh: .generateBox(size: 1), at: SIMD3(0, 0, -3)), x: 32, y: 32)
        #expect(plain.x > 60 && moved.x > plain.x + 20)
    }

    @Test("A surface shader's clear layer brightens a matte red ball's edge with the clearcoat lighting model only")
    func surfaceClearcoat() throws {
        var white = [UInt8](repeating: 0, count: 8 * 4 * 16)
        white.withUnsafeMutableBytes { raw in
            for index in 0..<(8 * 4 * 4) { raw.storeBytes(of: Float(1), toByteOffset: index * 4, as: Float.self) }
        }
        let environment = try EnvironmentResource(
            equirectangular: ImageBuffer(width: 8, height: 4, format: .rgba32Float, pixels: white))
        var paint = PhysicallyBasedMaterial()
        paint.baseColor = .init(tint: .red)
        paint.metallic = 0.0
        paint.roughness = 1.0
        var material = try CustomMaterial(from: paint, surfaceShader: .init(named: "varnish", in: library))
        let ball = MeshResource.generateSphere(radius: 0.5)
        let lit = pixel(try render(material, mesh: ball, at: .zero, environment: environment), x: 32, y: 18)
        material.lightingModel = .clearcoat
        let coated = pixel(try render(material, mesh: ball, at: .zero, environment: environment), x: 32, y: 18)
        #expect(coated.y > lit.y + 20)
    }
}
