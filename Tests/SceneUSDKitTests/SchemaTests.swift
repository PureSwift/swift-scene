import Foundation
@testable import SceneUSDKit
import Testing

/// Schemas against OpenUSD 26.11: `Scenarios/SchemaScenarios.swift` observes what OpenUSD observes running it
/// (`generate-schema-reference.py` writes `schema-reference.json`), and the registry holds every schema OpenUSD's does.
@Suite struct SchemaTests {
    static func reference() throws -> [String: String] {
        let url = try #require(Bundle.module.url(forResource: "schema-reference", withExtension: "json", subdirectory: "Fixtures"))
        return try JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))
    }

    @Test func observesWhatOpenUSDObserves() throws {
        let expected = try Self.reference()
        let observed = SchemaScenarios.run().dictionary
        #expect(Set(observed.keys) == Set(expected.keys), "observations: \(Set(observed.keys).symmetricDifference(expected.keys).sorted())")
        for key in expected.keys.sorted() {
            guard let ours = observed[key] else { continue }
            #expect(ours == expected[key], "\(key): \(ours) vs \(expected[key]!)")
        }
    }

    /// The registry's definitions read, and each concrete typed and applied API schema has one.
    @Test func everyDefinitionReads() {
        for info in UsdSchemaRegistry.schemaInfos where [.concreteTyped, .singleApplyAPI, .multipleApplyAPI].contains(info.kind) {
            #expect(UsdSchemaRegistry.layer.specs["/" + info.identifier] != nil, "\(info.identifier)")
        }
        #expect(UsdSchemaRegistry.schemaInfos.count == 135)
    }

    struct Definition: Decodable {
        var appliedSchemas: [String]
        var properties: [String: String]
    }

    static let definitions = Result { () throws -> [String: Definition] in
        let url = try #require(Bundle.module.url(forResource: "schema-definitions", withExtension: "json", subdirectory: "Fixtures"))
        return try JSONDecoder().decode([String: Definition].self, from: Data(contentsOf: url))
    }

    /// Each concrete typed schema, on a prim of its type, and each applied API schema, applied to an untyped prim (a
    /// multiple-apply one as instance `x`), defines the properties, with their types and variability, and applies the
    /// schemas OpenUSD's does.
    @Test(arguments: ((try? definitions.get())?.keys.sorted()) ?? [])
    func definesWhatOpenUSDDefines(_ name: String) throws {
        let expected = try #require(try Self.definitions.get()[name])
        let stage = USDStage(displayName: name)
        let info = try #require(UsdSchemaRegistry.infos[name])
        let prim: USDPrim
        switch info.kind {
        case .concreteTyped: prim = stage.definePrim(at: USDLayer.Path(stringLiteral: "/" + name), type: USDToken(name))
        case .singleApplyAPI:
            prim = stage.definePrim(at: USDLayer.Path(stringLiteral: "/" + name))
            try prim.applyAPISchema(USDToken(name))
        default:
            prim = stage.definePrim(at: USDLayer.Path(stringLiteral: "/" + name))
            try prim.applyAPISchema(USDToken(name), instanceName: "x")
        }
        #expect(prim.appliedSchemas.map(\.string) == expected.appliedSchemas)
        #expect(prim.propertyNames.map(\.string) == expected.properties.keys.sorted(by: UsdDictionaryOrder.less))
        for (property, description) in expected.properties {
            let attribute = prim.attribute(named: USDToken(property))
            let ours = attribute.isValid ? "\(attribute.typeName) \(attribute.variability)"
                : prim.relationship(named: USDToken(property)).isValid ? "relationship" : "missing"
            #expect(ours == description, "\(property)")
        }
    }

    /// A prim's authored opinions win over its schema's fallbacks, and a block hides the fallback.
    @Test func authoredOpinionsWinOverFallbacks() throws {
        let stage = try USDStage(string: """
        #usda 1.0
        def Mesh "M" (
            prepend apiSchemas = ["Bogus", "MaterialBindingAPI", "CollectionAPI:a", "LightAPI", "CollectionAPI"]
        )
        {
            uniform token subdivisionScheme = None
            custom token orientation = "leftHanded"
        }
        """)
        let mesh = stage.prim(at: "/M")
        // Unknown names, and a multiple-apply schema without an instance, aren't applied; built-in schemas are.
        #expect(mesh.appliedSchemas.map(\.string) == ["MaterialBindingAPI", "CollectionAPI:a", "LightAPI", "CollectionAPI:lightLink", "CollectionAPI:shadowLink"])
        #expect(mesh.hasAttribute(named: "collection:a:includeRoot") && mesh.hasAttribute(named: "inputs:intensity"))
        #expect((mesh.attribute(named: "subdivisionScheme").value() as USDToken?) == nil)
        #expect((mesh.attribute(named: "orientation").value() as USDToken?) == "leftHanded")
        #expect(!mesh.property(named: "orientation").isCustom)
        #expect((mesh.attribute(named: "inputs:intensity").value() as Float?) == 1)
        // Flattening writes what's authored, not fallbacks.
        let flat = USDLayer(data: stage.data.flattened(sourceComment: false))
        #expect(flat.field(at: "/M.inputs:intensity", name: "default") == nil)
        #expect(flat.field(at: "/M.orientation", name: "default") != nil)
    }
}
