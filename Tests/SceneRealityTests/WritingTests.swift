import Foundation
import Testing
@testable import SceneReality
import SceneCore

@Suite("Writing entities, and entities with more than one form")
@MainActor
struct WritingTests {

    @Test("Entities written to USD read back as they were", arguments: ["usdz", "usda"])
    func roundTrip(ending: String) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let root = Entity(), model = ModelEntity(mesh: .generateBox(size: 1), materials: [SimpleMaterial(color: .red, isMetallic: false)])
        root.name = "root"
        model.name = "cube"
        model.position = SIMD3(1, 2, 3)
        root.addChild(model)
        let light = DirectionalLight()
        light.name = "sun"
        root.addChild(light)
        let file = folder.appendingPathComponent("entity.\(ending)")
        try await root.write(to: file)
        let read = try await Entity(contentsOf: file)
        let cube = try #require(read.findEntity(named: "cube"))
        #expect(close(cube.position(relativeTo: nil), SIMD3(1, 2, 3)))
        let bounds = cube.visualBounds(relativeTo: cube)
        #expect(close(bounds.min, SIMD3(repeating: -0.5)) && close(bounds.max, SIMD3(repeating: 0.5)))
        let written = try #require(([cube] + cube.children).compactMap { $0.components[ModelComponent.self] }.first)
        let tangents = try #require(written.mesh.contents.models.first?.parts.first?.tangents?.elements)
        #expect(tangents.count >= 24 && tangents.allSatisfy { abs($0.length - 1) < 1e-4 })
        // USD has a light as a prim below the one that places it.
        #expect(read.findEntity(named: "sun")?.children.first?.components[DirectionalLightComponent.self] != nil)
        await #expect(throws: RealityKitError.self) { try await root.write(to: folder.appendingPathComponent("a.reality")) }
    }

    @Test("A catalog makes the entity of the choices, each set's default where none is made")
    func configurations() async throws {
        typealias Catalog = Entity.ConfigurationCatalog
        func named(_ name: String) -> Entity { let entity = Entity(); entity.name = name; entity.addChild(Entity()); return entity }
        let colors = try Catalog.ConfigurationSet(id: "color", configurations: [.init(id: "red"), .init(id: "blue")],
                                                  defaultConfigurationId: "blue")
        let catalog = try Catalog(configurationSets: [colors], combinations: [
            .init(entity: named("r"), configurationSpecifications: ["color": "red"]),
            .init(entity: named("b"), configurationSpecifications: ["color": "blue"]),
        ])
        let usual = try await Entity(from: catalog), chosen = try await Entity(from: catalog, configurations: ["color": "red"])
        #expect(usual.name == "b" && chosen.name == "r" && chosen.children.count == 1)
        await #expect(throws: RealityKitError.self) { try await Entity(from: catalog, configurations: ["color": "green"]) }
        #expect(throws: RealityKitError.self) { try Catalog.ConfigurationSet(id: "size", configurations: []) }
    }
}
