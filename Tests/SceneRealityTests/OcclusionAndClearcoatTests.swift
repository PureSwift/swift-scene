import Foundation
import Testing
@testable import SceneReality
import SceneCore
import SceneSDL
import SDL3Swift

@Suite("Occlusion, clearcoat and rounded boxes")
@MainActor
struct OcclusionAndClearcoatTests {

    @Test("An occlusion material writes depth, not colour, and is drawn before everything else")
    func occluderFirst() throws {
        let backend = HeadlessRenderBackend()
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 32, height: 32), backend: backend)
        let anchor = AnchorEntity()
        anchor.addChild(ModelEntity(mesh: .generateBox(size: 1), materials: [SimpleMaterial(color: .red, isMetallic: false)]))
        anchor.addChild(ModelEntity(mesh: .generatePlane(width: 1, height: 1), materials: [OcclusionMaterial()]))
        view.scene.addAnchor(anchor)
        view.renderFrame(atTime: 0)
        let draws = try #require(backend.lastFrame).drawCalls
        let first = try #require(draws.first)
        #expect(!first.material.writesToColorBuffer && first.material.writesToDepthBuffer)
        let rest = draws.dropFirst().map(\.material.writesToColorBuffer)
        #expect(!rest.isEmpty && !rest.contains(false))
    }

    @Test("A physically based material's clear layer reaches its description; a custom material's only when it's lit with one")
    func clearcoatDescription() throws {
        var pbr = PhysicallyBasedMaterial()
        pbr.clearcoat = 0.8
        pbr.clearcoatRoughness = 0.3
        #expect(pbr.descriptor.clearcoat == 0.8 && pbr.descriptor.clearcoatRoughness == 0.3)
        let library = ShaderLibrary(source: """
        void keep(inout realitykit_surface_parameters params) {}
        """)
        var lit = try CustomMaterial(from: pbr, surfaceShader: .init(named: "keep", in: library))
        #expect(lit.descriptor.clearcoat == 0)
        lit.lightingModel = CustomMaterial.LightingModel.clearcoat
        #expect(lit.descriptor.clearcoat == 0.8)
    }

    @Test("A box's corner radius rounds it, keeping its size and, split, its six faces")
    func roundedBox() {
        let mesh = MeshResource.generateBox(width: 1, height: 1, depth: 1, cornerRadius: 0.2, splitFaces: true)
        #expect(mesh.mesh.submeshes.count == 6)
        #expect(close(mesh.bounds.max, SIMD3(0.5, 0.5, 0.5)))
        #expect(mesh.mesh.vertexCount > MeshResource.generateBox(size: 1).mesh.vertexCount)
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

@Suite("Drawing occluders and clearcoat with OpenGL", .serialized, .enabled("Needs a display") { try await canOpenWindow() })
@MainActor
struct OcclusionAndClearcoatRenderTests {

    private func pixel(_ image: ImageBuffer, x: Int, y: Int) -> SIMD3<Int> {
        let p = y * image.bytesPerRow + x * 4
        return SIMD3(Int(image.pixels[p]), Int(image.pixels[p + 1]), Int(image.pixels[p + 2]))
    }

    @Test("An occluder in front of a box shows the background through it, and the box around it")
    func occluder() throws {
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 64, height: 64), backend: try SDLOffscreenRenderBackend(profile: .core))
        view.environment.background = .color(.green)
        let anchor = AnchorEntity()
        let box = ModelEntity(mesh: .generateBox(size: 1), materials: [UnlitMaterial(color: .red)])
        box.position = SIMD3(0, 0, -1)
        // Added after the box, so it would be drawn after it if it weren't an occluder.
        let occluder = ModelEntity(mesh: .generatePlane(width: 0.3, height: 0.3), materials: [OcclusionMaterial()])
        anchor.addChild(box)
        anchor.addChild(occluder)
        view.scene.addAnchor(anchor)
        let image = try #require(view.renderFrame(atTime: 0))
        let middle = pixel(image, x: 32, y: 32), aside = pixel(image, x: 32, y: 24)
        #expect(middle.y > 200 && middle.x < 30)
        #expect(aside.x > 200 && aside.y < 30)
    }

    @Test("A clear layer adds a sharp white reflection over a matte red ball, strongest at its edge")
    func clearcoat() throws {
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 64, height: 64), backend: try SDLOffscreenRenderBackend(profile: .core))
        view.environment.background = .color(.black)
        // A white environment, so the clear layer reflects white wherever it looks.
        var white = [UInt8](repeating: 0, count: 8 * 4 * 16)
        white.withUnsafeMutableBytes { raw in
            for index in 0..<(8 * 4 * 4) { raw.storeBytes(of: Float(1), toByteOffset: index * 4, as: Float.self) }
        }
        view.environment.lighting.resource = try EnvironmentResource(
            equirectangular: ImageBuffer(width: 8, height: 4, format: .rgba32Float, pixels: white))
        var paint = PhysicallyBasedMaterial()
        paint.baseColor = .init(tint: .red)
        paint.metallic = 0.0
        paint.roughness = 1.0
        let ball = ModelEntity(mesh: .generateSphere(radius: 0.5), materials: [paint])
        let anchor = AnchorEntity()
        anchor.addChild(ball)
        view.scene.addAnchor(anchor)
        let bare = try #require(view.renderFrame(atTime: 0))

        paint.clearcoat = 1.0
        paint.clearcoatRoughness = 0.0
        ball.model?.materials = [paint]
        let coated = try #require(view.renderFrame(atTime: 1))
        // Head on, a little: the varnish reflects 4%. Near the edge, far more: green and blue rise toward white.
        let middle = (bare: pixel(bare, x: 32, y: 32), coated: pixel(coated, x: 32, y: 32))
        let edge = (bare: pixel(bare, x: 32, y: 18), coated: pixel(coated, x: 32, y: 18))
        #expect(middle.coated.x > 200)
        #expect(middle.coated.y - middle.bare.y < edge.coated.y - edge.bare.y)
        #expect(edge.coated.y > edge.bare.y + 20)
    }
}
