import Foundation
import Testing
import SceneFormats
@testable import SceneUSD

@Suite struct USDCIntegerCodingTests {
    @Test func decodesEveryDeltaWidthAndSignedWraparound() throws {
        // Common +1, small -2, medium +300, large -70000, wrapped in literal LZ4.
        let bytes: [UInt8] = [0, 0xc0, 1,0,0,0, 0xe4, 0xfe, 0x2c,0x01, 0x90,0xee,0xfe,0xff]
        #expect(try USDCIntegerCoding.decode32(bytes[...], count: 4) == [1, UInt32.max, 299, UInt32(bitPattern: -69701)])
        for end in 0..<bytes.count {
            #expect(throws: SceneFormatError.self) { try USDCIntegerCoding.decode32(bytes.prefix(end), count: 4) }
        }
        #expect(throws: SceneFormatError.self) { try USDCIntegerCoding.decode32(bytes[...], count: 4, maximumCount: 3) }
        #expect(throws: SceneFormatError.self) { try USDCIntegerCoding.decode32(bytes[...], count: Int.max) }
        // A shorter code count must not silently ignore variable-width payload bytes.
        #expect(throws: SceneFormatError.self) { try USDCIntegerCoding.decode32(bytes[...], count: 3) }
    }

    @Test func commonDeltaPartialCodeByteAndEmptyStream() throws {
        let bytes: [UInt8] = [0, 0x50, 0xff,0xff,0xff,0xff, 0]
        #expect(try USDCIntegerCoding.decode32(bytes[...], count: 3) == [UInt32.max, UInt32.max - 1, UInt32.max - 2])
        #expect(try USDCIntegerCoding.decode32([0,0][...], count: 0).isEmpty)
        #expect(throws: SceneFormatError.self) { try USDCIntegerCoding.decode32(bytes[...], count: 0) }
    }

    @Test func readsCyberWarriorFieldTables() throws {
        let url = try #require(Bundle.module.url(forResource: "Cyber_Warrior_Buster_", withExtension: "usdz", subdirectory: "Fixtures"))
        let archive = try USDZArchive(Array(Data(contentsOf: url)))
        let bytes = Array(try #require(archive.defaultLayer).data)
        let tables = try USDCFieldTables(bytes)
        #expect(tables.fields.count == 58)
        #expect(tables.fieldSets.count == 119)
        #expect(tables.fields.contains { $0.name == "default" })
        #expect(tables.fields.contains { $0.name == "typeName" })
        #expect(tables.fieldSets.last == UInt32.max)
        #expect(tables.fields.contains { $0.valueRepresentation > UInt64(UInt32.max) })
        #expect(throws: SceneFormatError.self) { try USDCFieldTables(bytes, maximumFieldCount: 0) }
        #expect(throws: SceneFormatError.self) { try USDCFieldTables(bytes, maximumFieldSetIndices: 0) }
    }
}
