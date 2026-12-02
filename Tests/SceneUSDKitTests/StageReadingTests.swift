import Foundation
@testable import SceneUSDKit
import Testing

/// Stages composed from layers, against how OpenUSD 26.11 composes them (`generate-stage-reference.py` writes
/// `stage-reference.json`): every prim with its specifier, type name, flags, children and authored properties with
/// their resolved values, the default traversal,
/// and the stage's settings, with payloads loaded and not.
@Suite struct StageReadingTests {
    struct Stage: Decodable {
        struct Prim: Decodable {
            var path: String
            var specifier: String
            var typeName: String
            var flags: [String]
            var children: [String]
            var properties: [Property]
            var metadata: [String: String]
            var transform: Transform?
        }
        struct Transform: Decodable {
            var ops: [String]
            var resets: Bool
            var values: [String: String]
        }
        struct Property: Decodable {
            var name: String
            var kind: String
            var custom: Bool
            var metadata: [String: String]
            var typeName: String?
            var variability: String?
            var `default`: String?
            var samples: [String]?
            var values: [String: String]?
            var connections: [String]?
            var targets: [String]?
        }
        var defaultPrim: String?
        var upAxis: String
        var metersPerUnit: Double
        var hasAuthoredMetersPerUnit: Bool
        var timeCodesPerSecond: Double
        var timeCodeRange: [Double]?
        var prims: [Prim]
        var traverse: [String]
    }

    static let reference = Result { () throws -> [String: [String: Stage]] in
        let url = try #require(Bundle.module.url(forResource: "stage-reference", withExtension: "json", subdirectory: "Fixtures"))
        return try JSONDecoder().decode([String: [String: Stage]].self, from: Data(contentsOf: url))
    }

    static let files = ((try? reference.get())?.keys.sorted()) ?? []

    static func flags(_ prim: USDPrim) -> [String] {
        [("isDefined", prim.isDefined), ("isAbstract", prim.isAbstract), ("isActive", prim.isActive), ("isLoaded", prim.isLoaded),
         ("isModel", prim.isModel), ("isGroup", prim.isGroup), ("isComponent", prim.isComponent), ("isInstance", prim.isInstance),
         ("hasDefiningSpecifier", prim.hasDefiningSpecifier)].filter(\.1).map(\.0)
    }

    /// The numbers in canonical text.
    static func numbers(_ text: String) -> [Double] {
        text.split(whereSeparator: { "(), ".contains($0) }).compactMap { Double($0) }
    }

    static func expectSameTransform(_ expected: Stage.Transform?, _ prim: USDPrim, _ label: String) {
        guard let expected else {
            #expect(prim.transform(at: .default) == nil, "\(label): no transform")
            return
        }
        let names = prim.transformOperations.map { ($0.isInverse ? "!invert!" : "") + $0.name.string }
        #expect(names == expected.ops && prim.resetsTransformStack == expected.resets, "\(label): operations \(names)")
        let defined = prim.transformOperations.allSatisfy { $0.isDefined }
        #expect(defined, "\(label): operations defined")
        for (time, value) in expected.values {
            let ours = prim.transform(at: time == "default" ? .default : USDStage.TimeCode(Double(time)!))
            let got = ours.map { SdfReadingTests.canon(USDValue($0)) } ?? "nil"
            let (a, b) = (numbers(got), numbers(value))
            #expect(a.count == b.count && zip(a, b).allSatisfy { abs($0 - $1) <= 1e-9 * max(1, abs($1)) },
                    "\(label) transform at \(time): \(got) vs \(value)")
        }
    }

    /// An object's authored metadata, as the reference writes it.
    static func metadata(_ object: some USDStage.Object.MetadataCollection) -> [String: String] {
        Dictionary(uniqueKeysWithValues: object.allAuthoredMetadata.map { ($0.key.string, SdfReadingTests.canon($0.value)) })
    }

    static func expectSame(_ expected: Stage.Property, _ property: USDPrim.Property, _ label: String) {
        let label = label + "." + expected.name
        #expect(property.isCustom == expected.custom, "\(label): custom")
        #expect(Self.metadata(property) == expected.metadata, "\(label): metadata")
        if expected.kind == "relationship" {
            let relationship = USDPrim.Relationship(stage: property.stage, path: property.path)
            #expect(relationship.isValid, "\(label): relationship")
            #expect(relationship.targets.map(\.description) == expected.targets, "\(label): targets")
            return
        }
        let attribute = USDPrim.Attribute(stage: property.stage, path: property.path)
        #expect(attribute.isValid, "\(label): attribute")
        #expect(attribute.typeName.name == expected.typeName, "\(label): type")
        #expect("\(attribute.variability)" == expected.variability, "\(label): variability")
        #expect(SdfReadingTests.canon(attribute.resolvedValue(at: .default)) == expected.default, "\(label): default")
        #expect(attribute.timeSamples.map { "\($0.value!)" } == expected.samples, "\(label): samples")
        for (time, value) in expected.values ?? [:] {
            #expect(SdfReadingTests.canon(attribute.resolvedValue(at: USDStage.TimeCode(Double(time)!))) == value, "\(label) at \(time)")
        }
        #expect(attribute.connections.map(\.description) == expected.connections, "\(label): connections")
    }

    @Test(arguments: files)
    func composesWhatOpenUSDComposes(_ file: String) throws {
        let url = SdfReadingTests.root.appendingPathComponent(file)
        for (state, rule) in [("loaded", USDStage.InitialLoadRule.all), ("unloaded", .none)] {
            let expected = try #require(try Self.reference.get()[file]?[state])
            let stage = try USDStage.open(url, loadingPayloads: rule)
            let label = "\(file) \(state)"
            let prims = stage.allDescendants
            #expect(prims.map(\.path.description) == expected.prims.map(\.path), "\(label): prims")
            for prim in expected.prims {
                let ours = stage.prim(at: USDLayer.Path(unchecked: prim.path))
                guard ours.isValid else { continue }
                #expect("\(ours.specifier)" == prim.specifier, "\(label) \(prim.path): specifier")
                #expect(ours.typeName.string == prim.typeName, "\(label) \(prim.path): type")
                #expect(Self.flags(ours) == prim.flags, "\(label) \(prim.path): flags")
                #expect(ours.allChildren.map(\.path.name.string) == prim.children, "\(label) \(prim.path): children")
                #expect(Self.metadata(ours) == prim.metadata, "\(label) \(prim.path): metadata")
                #expect(ours.authoredProperties.map(\.name.string) == prim.properties.map(\.name), "\(label) \(prim.path): properties")
                Self.expectSameTransform(prim.transform, ours, "\(label) \(prim.path)")
                for property in prim.properties { Self.expectSame(property, ours.property(named: USDToken(property.name)), "\(label) \(prim.path)") }
            }
            #expect(stage.descendants.map(\.path.description) == expected.traverse, "\(label): traversal")
            #expect(stage.defaultPrim?.path.description == expected.defaultPrim, "\(label): default prim")
            #expect(stage.upAxis.string == expected.upAxis && stage.metersPerUnit == expected.metersPerUnit
                    && stage.hasAuthoredMetersPerUnit == expected.hasAuthoredMetersPerUnit
                    && stage.timeCodesPerSecond == expected.timeCodesPerSecond, "\(label): settings")
            // USDKit gives 0...0 when no range is authored, where the reference has none.
            #expect([stage.timeCodeRange.lowerBound.value!, stage.timeCodeRange.upperBound.value!] == expected.timeCodeRange ?? [0, 0], "\(label): time range")
        }
    }

    /// A stage from a document in memory composes as the file does (one whose arcs name no other files).
    @Test(arguments: ["Tests/SceneUSDKitTests/Fixtures/sdf/package.usdz", "Tests/SceneUSDTests/Fixtures/reference.usdz",
                      "Tests/SceneUSDTests/Fixtures/variants-values.usdc", "Tests/SceneUSDTests/Fixtures/skinning.usda"])
    func opensFromData(_ file: String) throws {
        let url = SdfReadingTests.root.appendingPathComponent(file)
        let type = try #require(UTType(filenameExtension: url.pathExtension))
        let stage = try USDStage(Data(contentsOf: url), type: type)
        let expected = try USDStage.open(url)
        #expect(stage.allDescendants.map(\.path) == expected.allDescendants.map(\.path) && !expected.allDescendants.isEmpty)
        #expect(stage.allDescendants.flatMap(\.propertyNames) == expected.allDescendants.flatMap(\.propertyNames))
    }
}
