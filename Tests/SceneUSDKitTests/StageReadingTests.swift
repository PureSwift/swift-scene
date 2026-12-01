import Foundation
@testable import SceneUSDKit
import Testing

/// Stages composed from layers, against how OpenUSD 26.11 composes them (`generate-stage-reference.py` writes
/// `stage-reference.json`): every prim with its specifier, type name, flags and children, the default traversal,
/// and the stage's settings, with payloads loaded and not.
@Suite struct StageReadingTests {
    struct Stage: Decodable {
        struct Prim: Decodable {
            var path: String
            var specifier: String
            var typeName: String
            var flags: [String]
            var children: [String]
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
            }
            #expect(stage.descendants.map(\.path.description) == expected.traverse, "\(label): traversal")
            #expect(stage.defaultPrim?.path.description == expected.defaultPrim, "\(label): default prim")
            #expect(stage.upAxis.string == expected.upAxis && stage.metersPerUnit == expected.metersPerUnit
                    && stage.hasAuthoredMetersPerUnit == expected.hasAuthoredMetersPerUnit
                    && stage.timeCodesPerSecond == expected.timeCodesPerSecond, "\(label): settings")
            #expect(stage.timeCodeRange.map { [$0.lowerBound.value!, $0.upperBound.value!] } == expected.timeCodeRange, "\(label): time range")
        }
    }
}
