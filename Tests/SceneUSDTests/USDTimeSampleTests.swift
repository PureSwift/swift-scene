import Foundation
@testable import SceneUSD
import Testing

/// Time samples read from USDA and from Crate (`time-samples.usdc` is `usdcat`'s conversion of the USDA).
@Suite struct USDTimeSampleTests {

    static func fixture(_ name: String) throws -> [UInt8] {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
        return [UInt8](try Data(contentsOf: url))
    }

    @Test(arguments: ["time-samples.usda", "time-samples.usdc"])
    func timeSamplesAreRead(_ file: String) throws {
        let stage = try USDStage(bytes: try Self.fixture(file))
        let prim = try #require(stage.prim(at: "/Animated"))
        let translate = try #require(prim[property: "xformOp:translate"])
        #expect(translate.value == .tuple([.number("9"), .number("9"), .number("9")]) || translate.value.map(Self.numbers) == [9, 9, 9])
        #expect(translate.timeSamples.map(\.time) == [0, 2])
        #expect(translate.timeSamples.map { Self.numbers($0.value) } == [[0, 0, 0], [4, 0, 0]])
        let scale = try #require(prim[property: "xformOp:scale"])
        #expect(scale.value == nil)
        #expect(scale.timeSamples.map(\.time) == [1])
        #expect(scale.timeSamples.map { Self.numbers($0.value) } == [[2, 2, 2]])
    }

    static func numbers(_ value: USDValue) -> [Double] {
        guard case .tuple(let items) = value else { return [] }
        return items.compactMap { if case .number(let s) = $0 { return Double(s) } else { return nil } }
    }

    @Test func badTimeSamplesAreRejected() {
        let text = "#usda 1.0\ndef Xform \"A\" { double3 xformOp:translate.timeSamples = { x: (0, 0, 0) } }\n"
        #expect(throws: (any Error).self) { try USDStage(usda: Array(text.utf8)) }
    }
}
