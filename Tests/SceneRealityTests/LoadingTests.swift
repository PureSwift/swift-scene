import Foundation
import Testing
@testable import SceneReality
import SceneCore

@Suite("Loading files into entities")
@MainActor
struct LoadingTests {

    private func fixture(_ name: String) throws -> URL {
        try #require(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
    }

    @Test("A USD stage becomes entities named after its prims, with models where there are meshes")
    func hierarchy() async throws {
        let entity = try await Entity(contentsOf: fixture("hierarchy.usda"))
        #expect(entity.name == "hierarchy")
        let world = try #require(entity.findEntity(named: "World"))
        #expect(close(world.position, SIMD3(1, 2, 3)))
        let quad = try #require(entity.findEntity(named: "Quad") as? ModelEntity)
        #expect(quad.parent?.name == "Holder")
        let model = try #require(quad.model)
        #expect(close(model.mesh.bounds.extents, SIMD3(2, 2, 0)))
        #expect(close(quad.visualBounds(relativeTo: nil).center, SIMD3(1, 2, 3)))
    }

    @Test("A preview surface becomes a physically based material")
    func previewSurface() throws {
        let entity = try Entity.load(contentsOf: fixture("preview-surface.usda"), withName: "surface")
        #expect(entity.name == "surface")
        let triangle = try #require(entity.findEntity(named: "Triangle") as? ModelEntity)
        let material = try #require(triangle.model?.materials.first as? PhysicallyBasedMaterial)
        #expect(close(material.metallic.scale, 0.5))
        #expect(close(material.roughness.scale, 0.25))
        // USD's colours are linear; the tint, as RealityKit's colours are, is sRGB.
        let color = material.baseColor.tint.srgbRGBA
        #expect(close(SIMD3(color.x, color.y, color.z), SIMD3(0.5371, 0.7354, 0.8808), 1e-3))
        // Drawn, it's the colour the file gave.
        let drawn = material.descriptor.diffuse.color ?? .zero
        #expect(close(SIMD3(drawn.x, drawn.y, drawn.z), SIMD3(0.25, 0.5, 0.75), 1e-3))
    }

    @Test("loadModel joins a file's meshes into one model entity")
    func loadModel() throws {
        let model = try Entity.loadModel(contentsOf: fixture("hierarchy.usda"))
        let component = try #require(model.model)
        // The quad, moved by the stage's translation.
        #expect(close(component.mesh.bounds.center, SIMD3(1, 2, 3)))
        #expect(model.children.isEmpty)
    }

    @Test("A missing file throws")
    func missing() {
        #expect(throws: (any Error).self) {
            try Entity.load(contentsOf: URL(fileURLWithPath: "/nonexistent/missing.usda"))
        }
        #expect(throws: RealityKitError.resourceNotFound("nothing")) {
            try Entity.load(named: "nothing", in: .module)
        }
    }
}
