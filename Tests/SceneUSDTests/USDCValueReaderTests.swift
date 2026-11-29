import Foundation
import Testing
import SceneFormats
@testable import SceneUSD

@Suite struct USDCValueReaderTests {
    private func fixture() throws -> [UInt8] {
        let url = try #require(Bundle.module.url(forResource: "scalar-values", withExtension: "usdc", subdirectory: "Fixtures"))
        return Array(try Data(contentsOf: url))
    }

    @Test func readsIndependentOpenUSDScalarsAndVectors() throws {
        let bytes = try fixture()
        let tables = try USDCSpecTables(bytes)
        let reader = try USDCValueReader(bytes)
        let expected: [String: USDValue] = [
            "enabled": .boolean(true), "signed": .number("-5000000000"),
            "unsigned": .number("18446744073709551615"), "precise": .number("1.23456789012345"),
            "factor": .number("0.25"), "label": .string("Cyber Warrior"),
            "texture": .asset("./texture.png"), "axis": .string("Y"),
            "direction": .tuple([.number("-1"), .number("2"), .number("3")]),
            "position": .tuple([.number("0.125"), .number("-0.25"), .number("12345.6789")])
        ]
        for (name, value) in expected {
            let spec = try #require(tables.specs.first { $0.path == "/Values." + name })
            let fields = tables.fieldTables.fieldSets[spec.fieldSetIndex...].prefix { $0 != UInt32.max }
                .map { tables.fieldTables.fields[Int($0)] }
            let field = try #require(fields.first { $0.name == "default" })
            #expect(try reader.decode(field.valueRepresentation) == value)
        }
    }

    @Test func rejectsInvalidReferencesAndUnsupportedFlags() throws {
        let reader = try USDCValueReader(fixture())
        func inline(_ type: UInt64, _ payload: UInt64) -> UInt64 { 0x4000_0000_0000_0000 | type << 48 | payload }
        for value in [inline(1, 2), inline(10, UInt64(UInt32.max)), inline(11, UInt64(UInt32.max)),
                      inline(42, 3), inline(44, 3), inline(8, 0x7f800000), inline(1, 1 << 32),
                      UInt64(9) << 48 | 16, UInt64(9) << 48 | 0xffff_ffff_ffff,
                      inline(8, 0) | 1 << 56, inline(8, 0) | 1 << 63,
                      inline(8, 0) | 1 << 61, inline(8, 0) | 1 << 60] {
            #expect(throws: SceneFormatError.self) { try reader.decode(value) }
        }
        #expect(try reader.decode(inline(5, UInt64(UInt32.max))) == .number("-1"))
        #expect(try reader.decode(inline(6, UInt64(UInt32.max))) == .number("4294967295"))
        #expect(try reader.decode(inline(44, 2)) == .string("uniform"))
        #expect(try reader.decode(inline(51, 0)) == .blocked)
    }
}
