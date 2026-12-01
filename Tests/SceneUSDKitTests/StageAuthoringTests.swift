import Foundation
@testable import SceneUSDKit
import Testing

/// Authoring on stages, against how OpenUSD 26.11 authors (`generate-authoring-reference.py` writes
/// `authoring-reference.json`): each scenario in `authoring/scenarios.json` performs its operations on a stage whose
/// root layer has `stage/weak.usda` as a sublayer, and the results and the root layer's specs must be OpenUSD's.
@Suite struct StageAuthoringTests {
    struct Operation: Decodable {
        var op: String
        var path: String
        var type: String?
        var name: String?
        var custom: Bool?
        var variability: String?
        var value: Value?
        var time: Double?
        var targets: [String]?
        var key: String?

        /// A literal's text, or a flag.
        enum Value: Decodable {
            case text(String)
            case flag(Bool)
            init(from decoder: any Decoder) throws {
                let container = try decoder.singleValueContainer()
                if let flag = try? container.decode(Bool.self) { self = .flag(flag) } else { self = .text(try container.decode(String.self)) }
            }
            var text: String { if case .text(let text) = self { text } else { "" } }
            var flag: Bool { if case .flag(let flag) = self { flag } else { false } }
        }
    }
    struct Scenario: Decodable {
        var name: String
        var ops: [Operation]
    }
    struct Expected: Decodable {
        var results: [Bool]
        var specs: [SdfReadingTests.Spec]
    }

    static let fixtures = SdfReadingTests.root.appendingPathComponent("Tests/SceneUSDKitTests/Fixtures")

    static let scenarios = Result { () throws -> [Scenario] in
        try JSONDecoder().decode([Scenario].self, from: Data(contentsOf: fixtures.appendingPathComponent("authoring/scenarios.json")))
    }

    static let reference = Result { () throws -> [String: Expected] in
        try JSONDecoder().decode([String: Expected].self, from: Data(contentsOf: fixtures.appendingPathComponent("authoring-reference.json")))
    }

    static let names = ((try? scenarios.get())?.map(\.name)) ?? []

    /// A value of a USD type from its USDA literal.
    static func literal(_ type: String, _ text: String) throws -> USDValue {
        let layer = try USDLayer(displayName: "Literal")
        try layer.importContents(from: "#usda 1.0\ndef \"X\"\n{\n    \(type) v = \(text)\n}\n")
        return try #require(layer.field(at: "/X.v", name: "default"))
    }

    static func perform(_ operation: Operation, on stage: USDStage) throws -> Bool {
        let path = USDLayer.Path(unchecked: operation.path)
        switch operation.op {
        case "definePrim": return stage.definePrim(at: path, type: USDToken(operation.type ?? "")).isValid
        case "overridePrim": return stage.overridePrim(at: path).isValid
        case "removePrim": return stage.removePrim(at: path)
        case "makeAttribute":
            let variability: USDPrim.Property.Variability = operation.variability == "uniform" ? .uniform : .varying
            return stage.prim(at: path).makeAttribute(named: USDToken(operation.name!), as: .type(named: USDToken(operation.type!)),
                                                      custom: operation.custom!, variability: variability).isValid
        case "makeRelationship":
            return stage.prim(at: path).makeRelationship(named: USDToken(operation.name!), custom: operation.custom!).isValid
        case "setValue":
            let attribute = stage.attribute(at: path)
            guard attribute.isValid, attribute.typeName.name == operation.type else { return false }
            let value = try literal(operation.type!, operation.value!.text)
            return attribute.setStoredValue(try #require(value.stored), at: operation.time.map { USDStage.TimeCode($0) } ?? .default)
        case "clear": return stage.attribute(at: path).clear()
        case "setTargets":
            let relationship = stage.relationship(at: path)
            relationship.targets = operation.targets!.map { USDLayer.Path(unchecked: $0) }
            return relationship.isValid
        case "setConnections":
            let attribute = stage.attribute(at: path)
            attribute.connections = operation.targets!.map { USDLayer.Path(unchecked: $0) }
            return attribute.isValid
        case "setMetadata":
            stage.prim(at: path).setMetadata(USDToken(operation.key!), value: try literal(operation.type!, operation.value!.text))
            return true
        case "clearMetadata":
            stage.prim(at: path).clearMetadata(USDToken(operation.key!))
            return true
        case "setDocumentation":
            stage.prim(at: path).documentation = operation.value!.text
            return true
        case "setHidden":
            stage.prim(at: path).isHidden = operation.value!.flag
            return true
        case "setCustomDataByKey":
            stage.prim(at: path).setCustomDataByKey(operation.key!, value: try literal(operation.type!, operation.value!.text))
            return true
        default:
            Issue.record("Unknown operation \(operation.op)")
            return false
        }
    }

    @Test(arguments: names)
    func authorsWhatOpenUSDAuthors(_ name: String) throws {
        let scenario = try #require(try Self.scenarios.get().first { $0.name == name })
        let expected = try #require(try Self.reference.get()[name])
        let root = try USDLayer(displayName: "root.usda")
        root.subLayerPaths = [USDLayer.AssetPath(Self.fixtures.appendingPathComponent("stage/weak.usda").path)]
        let stage = try USDStage.open(rootLayer: root)
        let results = try scenario.ops.map { try Self.perform($0, on: stage) }
        #expect(results == expected.results, "\(name): results")
        var specs = SdfReadingTests.observed(root)
        if let index = specs.firstIndex(where: { $0.path == "/" }) {
            specs[index].fields["subLayers"] = nil
            specs[index].fields["subLayerOffsets"] = nil
        }
        #expect(specs.map(\.path) == expected.specs.map(\.path), "\(name): specs")
        for spec in expected.specs {
            guard let ours = specs.first(where: { $0.path == spec.path }) else { continue }
            #expect(ours.type == spec.type, "\(name) \(spec.path): type")
            #expect(ours.fields == spec.fields, "\(name) \(spec.path): \(ours.fields) vs \(spec.fields)")
        }
    }
}
