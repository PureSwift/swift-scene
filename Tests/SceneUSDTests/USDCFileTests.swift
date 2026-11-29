import Foundation
import Testing
import SceneFormats
@testable import SceneUSD

@Suite struct USDCFileTests {
    private func word(_ value: UInt64, width: Int = 8) -> [UInt8] {
        (0..<width).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
    }

    private func fixture() -> [UInt8] {
        let text = Array("foo\0bar\0".utf8)
        let compressed: [UInt8] = [0, 0x80] + text
        let tokens = word(2) + word(8) + word(UInt64(compressed.count)) + compressed
        let strings = word(1) + word(1, width: 4)
        let directory = 88 + tokens.count + strings.count
        var bytes = Array("PXR-USDC".utf8) + [0,8,0,0,0,0,0,0] + word(UInt64(directory)) + Array(repeating: 0, count: 64)
        bytes += tokens + strings + word(2)
        for (name, start, count) in [("TOKENS", 88, tokens.count), ("STRINGS", 88 + tokens.count, strings.count)] {
            bytes += Array(name.utf8) + Array(repeating: 0, count: 16 - name.utf8.count)
            bytes += word(UInt64(start)) + word(UInt64(count))
        }
        return bytes
    }

    @Test func readsTokenAndStringTables() throws {
        let file = try USDCFile(fixture())
        #expect(file.version.minor == 8)
        #expect(file.tokens == ["foo", "bar"])
        #expect(file.strings == ["bar"])
        #expect(file.sections.map(\.name) == ["TOKENS", "STRINGS"])
    }

    @Test func readsCyberWarriorCrateMetadata() throws {
        let url = try #require(Bundle.module.url(forResource: "Cyber_Warrior_Buster_", withExtension: "usdz", subdirectory: "Fixtures"))
        let archive = try USDZArchive(Array(Data(contentsOf: url)))
        let layer = try #require(archive.defaultLayer)
        let file = try USDCFile(Array(layer.data))
        #expect(file.version.major == 0 && file.version.minor == 8 && file.version.patch == 0)
        #expect(file.sections.map(\.name) == ["TOKENS", "STRINGS", "FIELDS", "FIELDSETS", "PATHS", "SPECS"])
        #expect(file.tokens.count == 79)
        #expect(file.strings.count == 2)
        #expect(file.tokens.contains("UsdPreviewSurface"))
        #expect(file.tokens.contains("points"))
        #expect(file.tokens.contains("./extracted_image_0.png"))
    }

    @Test func rejectsEveryTruncationAndBadDirectoryBounds() throws {
        let bytes = fixture()
        for end in 0..<bytes.count {
            #expect(throws: SceneFormatError.self) { try USDCFile(Array(bytes.prefix(end))) }
        }
        for value in [UInt64(0), 87, UInt64(bytes.count), UInt64.max] {
            var bad = bytes
            bad.replaceSubrange(16..<24, with: word(value))
            #expect(throws: SceneFormatError.self) { try USDCFile(bad) }
        }
        #expect(throws: SceneFormatError.self) { try USDCFile(bytes, maximumTokenBytes: 7) }
        var future = bytes
        future[9] = 255
        #expect(throws: SceneFormatError.self) { try USDCFile(future) }
    }

    @Test func rejectsInvalidTokenCountsIndicesAndOverlaps() throws {
        let bytes = fixture()
        for (offset, value, width) in [(88, UInt64(3), 8), (96, UInt64.max, 8), (130, UInt64(5), 4),
                                      (190, UInt64(88), 8)] {
            var bad = bytes
            bad.replaceSubrange(offset..<offset + width, with: word(value, width: width))
            #expect(throws: SceneFormatError.self) { try USDCFile(bad) }
        }
    }

    @Test func lz4OverlappingMatchesAndChunkBoundaries() throws {
        let encoded: [UInt8] = [0, 0x10, 97, 1, 0, 0x50, 98, 99, 100, 101, 102]
        #expect(try USDCCompression.decode(encoded[...], size: 10) == Array("aaaaabcdef".utf8))
        let chunk: [UInt8] = [0x30, 97, 98, 99]
        let multiple = [UInt8(2)] + word(4, width: 4) + chunk + word(4, width: 4) + chunk
        #expect(try USDCCompression.decode(multiple[...], size: 6) == Array("abcabc".utf8))
        for end in 0..<encoded.count {
            #expect(throws: SceneFormatError.self) { try USDCCompression.decode(encoded.prefix(end), size: 10) }
        }
        for bad: [UInt8] in [[0, 0, 0, 0], [0, 0, 1, 0], [128], [0, 0xf0, 255]] {
            #expect(throws: SceneFormatError.self) { try USDCCompression.decode(bad[...], size: 10) }
        }
        #expect(throws: SceneFormatError.self) { try USDCCompression.decode(encoded[...], size: 9) }
    }
    @Test func binaryParsingPreservesSliceOffsetsAndFailedReadPosition() throws {
        let bytes: [UInt8] = [99, 99, 0x78, 0x56, 0x34, 0x12, 0xab]
        var reader = USDCBinaryReader(bytes: bytes[2...])
        #expect(try reader.uint32() == 0x12345678)
        #expect(reader.offset == 6)
        #expect(throws: SceneFormatError.self) { try reader.uint16() }
        #expect(reader.offset == 6)
        #expect(try reader.uint8() == 0xab)
        try reader.finish()
        #expect(throws: SceneFormatError.self) { try reader.read(1) }
        #expect(throws: SceneFormatError.self) { try reader.read(-1) }
        var oversized = USDCBinaryReader(bytes: Array(repeating: UInt8(255), count: 8)[...])
        #expect(throws: SceneFormatError.self) { try oversized.count64() }
        #expect(oversized.offset == 0)
    }

}
