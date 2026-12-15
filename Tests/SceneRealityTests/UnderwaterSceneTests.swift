import Foundation
import Testing
@testable import SceneReality
import SceneCore
import SceneSDL
import SDL3Swift
import UnderwaterScene

/// The underwater demo: custom materials, a post-process pass, particles, systems and moves working together.
@Suite("Underwater scene", .serialized)
@MainActor
struct UnderwaterSceneTests {

    private func view() -> ARView {
        ARView(frame: CGRect(x: 0, y: 0, width: 64, height: 36), backend: HeadlessRenderBackend())
    }

    @Test("The scene builds: every custom material finds its functions, and the view gets the water pass")
    func builds() throws {
        let view = view()
        let scene = try UnderwaterScene(in: view, fishCount: 12, models: .procedural)
        #expect(scene.fish.count == 12)
        #expect(!scene.seaweed.isEmpty)
        #expect(view.renderCallbacks.postProcessPass != nil)
        let materials = view.scene.anchors.flatMap { $0.children }.compactMap {
            $0.components[ModelComponent.self]?.materials.first as? CustomMaterial
        }
        #expect(materials.contains { $0.geometryModifier != nil })
        #expect(materials.contains { $0.surfaceShader != nil })
    }

    @Test("The fish swim, keep together and stay above the floor")
    func schooling() throws {
        let view = view()
        let scene = try UnderwaterScene(in: view, fishCount: 20, models: .procedural)
        let start = scene.fish.map { $0.position(relativeTo: nil) }
        for frame in 0...240 { view.update(atTime: Double(frame) / 30) }
        let end = scene.fish.map { $0.position(relativeTo: nil) }
        #expect(zip(start, end).allSatisfy { ($0 - $1).length > 0.5 })
        #expect(end.allSatisfy { $0.y > 0.1 && $0.y < 5 })
        #expect(end.allSatisfy { SIMD3($0.x, 0, $0.z).length < 8 })
        // Each faces the way it swims: its -z along its velocity.
        for fish in scene.fish {
            let velocity = fish.components[FishComponent.self]!.velocity
            let forward = fish.orientation.act(SIMD3(0, 0, -1))
            #expect((forward * velocity.normalized).sum() > 0.99)
        }
    }

    @Test("Startled, the octopus flushes and moves to a hiding place, then calms")
    func startled() throws {
        let view = view()
        let scene = try UnderwaterScene(in: view, fishCount: 8, models: .procedural)
        view.update(atTime: 0)
        let home = scene.octopus.position(relativeTo: nil)
        scene.scare(at: home)
        view.update(atTime: 1.0 / 30)
        let alarm = { scene.octopus.components[OctopusComponent.self]!.alarm }
        let colour = {
            (scene.octopus.components[ModelComponent.self]!.materials[0] as! CustomMaterial).custom.value.w
        }
        #expect(alarm() > 0.95)
        #expect(colour() == alarm())
        for frame in 2...60 { view.update(atTime: Double(frame) / 30) }
        let hidden = scene.octopus.position(relativeTo: nil)
        #expect((hidden - home).length > 1)
        for frame in 61...200 { view.update(atTime: Double(frame) / 30) }
        #expect(alarm() < 0.2)
    }

    @Test("The bundled models load textured, turned and sized for the scene, with coral among the rocks")
    func bundledModels() throws {
        guard case .files = UnderwaterModels.bundled else {
            Issue.record("The demo's models aren't in its bundle")
            return
        }
        let view = view()
        let scene = try UnderwaterScene(in: view, fishCount: 3, models: .bundled)
        #expect(scene.corals.count == 6)

        // A fish is about 0.28 m long along z, centred, its head (the wider end) toward -z.
        let fishMesh = try #require(scene.fish.first?.components[ModelComponent.self]?.mesh)
        let bounds = fishMesh.bounds
        #expect(abs((bounds.max.z - bounds.min.z) - 0.28) < 0.01)
        #expect(abs(bounds.min.z + bounds.max.z) < 0.01)
        let positions = fishMesh.mesh.positions
        let head = positions.filter { $0.z < -0.09 }.map { abs($0.x) }.max() ?? 0
        let tail = positions.filter { $0.z > 0.09 }.map { abs($0.x) }.max() ?? 0
        #expect(head > tail * 3)

        // The octopus rests on its origin, about 1.3 m across.
        let octopus = try #require(scene.octopus.components[ModelComponent.self])
        #expect(abs(octopus.mesh.bounds.min.y) < 0.001)
        let across = octopus.mesh.bounds.max - octopus.mesh.bounds.min
        #expect(abs(max(across.x, across.z) - 1.3) < 0.01)

        // Their materials keep the files' textures under the custom shaders.
        for entity in [scene.fish[0], scene.octopus] {
            let material = try #require(entity.components[ModelComponent.self]?.materials.first as? CustomMaterial)
            #expect(material.baseColor.texture != nil)
            #expect(material.geometryModifier != nil)
        }
    }

    @Test("A click on the octopus startles it; one in open water doesn't")
    func clicking() throws {
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 640, height: 360), backend: HeadlessRenderBackend())
        let scene = try UnderwaterScene(in: view, fishCount: 0, models: .procedural)
        view.update(atTime: 0)
        scene.scare(through: CGPoint(x: 320, y: 20), in: view)
        view.update(atTime: 0.1)
        #expect(scene.octopus.components[OctopusComponent.self]!.alarm == 0)

        // Aim straight at it.
        var orbit = scene.orbit
        orbit.target = scene.octopus.position(relativeTo: nil) + SIMD3(0, 0.3, 0)
        scene.orbit = orbit
        scene.scare(through: CGPoint(x: 320, y: 180), in: view)
        view.update(atTime: 0.2)
        #expect(scene.octopus.components[OctopusComponent.self]!.alarm > 0.95)
    }
}

/// Whether a window can be opened here: not on a headless build machine. SDL's video starts on the main thread.
@MainActor
private func canDraw() throws -> Bool {
    do {
        try SDL.initialize(subSystems: [.video])
        return true
    } catch {
        if ProcessInfo.processInfo.environment["SCENE_REQUIRE_RENDER_TESTS"] == "1" { throw error }
        return false
    }
}

@Suite("Drawing the underwater scene with OpenGL", .serialized, .enabled("Needs a display") { try await canDraw() })
@MainActor
struct UnderwaterSceneRenderTests {

    @Test("Every shader compiles, the water pass runs, and the frame is the water's colours")
    func draws() throws {
        let backend = try SDLOffscreenRenderBackend(profile: .core)
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 160, height: 90), backend: backend)
        // The bundled models, as the demo draws by default: their textures under the custom shaders.
        let scene = try UnderwaterScene(in: view, fishCount: 12, models: .bundled)
        _ = scene
        for frame in 0..<30 { view.update(atTime: Double(frame) / 30) }
        let image = try #require(view.renderFrame(atTime: 1))
        for (_, error) in backend.renderer.shaderModifierErrors { Issue.record("\(error)") }
        for (_, error) in backend.renderer.postProcessErrors { Issue.record("\(error)") }
        #expect(backend.renderer.shaderModifierErrors.isEmpty)
        #expect(backend.renderer.postProcessErrors.isEmpty)

        func pixel(_ x: Int, _ y: Int) -> SIMD3<Float> {
            let p = y * image.bytesPerRow + x * 4
            return SIMD3(Float(image.pixels[p]), Float(image.pixels[p + 1]), Float(image.pixels[p + 2])) / 255
        }
        // Open water at the top: blue over green over red, as the fog's colour is.
        let water = pixel(80, 4)
        #expect(water.z > water.y && water.y > water.x)
        // Sand at the bottom, lit and warmer than the water above it.
        let sand = pixel(80, 85)
        #expect(sand.x > water.x + 0.1)

        // A later frame differs: the fish have swum and the seaweed swayed.
        let later = try #require(view.renderFrame(atTime: 2))
        #expect(later.pixels != image.pixels)
    }
}
