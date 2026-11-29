import Foundation
import Testing
import SceneFormats
@testable import SceneUSD

/// Dictionaries, list operations, 64-bit arrays, variant and target paths, and the corruption they must survive.
@Suite struct USDCStructureTests {
    private func bytes(_ name: String) throws -> [UInt8] {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "usdc", subdirectory: "Fixtures"))
        return Array(try Data(contentsOf: url))
    }

    /// The representation of a spec's field, and the tables it came from.
    private func field(_ bytes: [UInt8], _ path: String, _ name: String) throws -> (UInt64, USDCSpecTables) {
        let tables = try USDCSpecTables(bytes)
        let spec = try #require(tables.specs.first { $0.path == path })
        let fields = tables.fieldTables.fieldSets[spec.fieldSetIndex...].prefix { $0 != UInt32.max }
            .map { tables.fieldTables.fields[Int($0)] }
        return (try #require(fields.first { $0.name == name }).valueRepresentation, tables)
    }

    private func decode(_ bytes: [UInt8], _ path: String, _ name: String) throws -> USDValue {
        let (representation, tables) = try field(bytes, path, name)
        return try USDCValueReader(bytes, paths: tables.paths).decode(representation)
    }

    private func offset(_ representation: UInt64) -> Int { Int(representation & 0x0000_ffff_ffff_ffff) }

    private func patched(_ bytes: [UInt8], at index: Int, _ replacement: [UInt8]) -> [UInt8] {
        var copy = bytes
        copy.replaceSubrange(index..<index + replacement.count, with: replacement)
        return copy
    }

    // MARK: 64-bit arrays

    @Test func readsCompressedSixtyFourBitArrays() throws {
        let data = try bytes("scalar-values")
        let signed = try decode(data, "/Values.signedWide", "default")
        #expect(signed == .array((0..<40).map { .number(String($0 * 5_000_000_000 - 40_000_000_000)) }))
        var unsigned: [USDValue] = (0..<40).map { .number(String($0 * 4_000_000_000_000)) }
        unsigned.append(.number("18446744073709551615"))
        #expect(try decode(data, "/Values.unsignedWide", "default") == .array(unsigned))
        let narrow = (0..<8).flatMap { _ in [-7, 3, 100_000, -100_000] }.map { USDValue.number(String($0)) }
        #expect(try decode(data, "/Values.signedNarrow", "default") == .array(narrow))
        for name in ["signedWide", "unsignedWide", "signedNarrow"] {
            let (representation, _) = try field(data, "/Values." + name, "default")
            #expect(representation & 0x2000_0000_0000_0000 != 0)
        }
    }

    /// Wraps raw bytes in the chunk envelope as a single literal-only LZ4 block.
    private func literalStream(_ raw: [UInt8]) -> [UInt8] {
        var block: [UInt8] = [UInt8(min(raw.count, 15) << 4)]
        if raw.count >= 15 {
            var rest = raw.count - 15
            while rest >= 255 { block.append(255); rest -= 255 }
            block.append(UInt8(rest))
        }
        return [0] + block + raw
    }

    private func little<T: FixedWidthInteger>(_ value: T) -> [UInt8] { withUnsafeBytes(of: value.littleEndian, Array.init) }

    @Test func decodesEverySixtyFourBitDeltaWidth() throws {
        // Common +1, small -2 (16 bits), medium -70000 (32 bits), large +5e12 (64 bits).
        var raw = little(Int64(1)) + [0b11_10_01_00]
        raw += little(Int16(-2)) + little(Int32(-70_000)) + little(Int64(5_000_000_000_000))
        let expected: [UInt64] = [1, UInt64.max, UInt64(bitPattern: -70_001), UInt64(bitPattern: -70_001 + 5_000_000_000_000)]
        #expect(try USDCIntegerCoding.decode64(literalStream(raw)[...], count: 4) == expected)
        let stream = literalStream(raw)
        for end in 0..<stream.count {
            #expect(throws: SceneFormatError.self) { try USDCIntegerCoding.decode64(stream.prefix(end), count: 4) }
        }
        #expect(throws: SceneFormatError.self) { try USDCIntegerCoding.decode64(stream[...], count: 4, maximumCount: 3) }
        #expect(throws: SceneFormatError.self) { try USDCIntegerCoding.decode64(stream[...], count: Int.max) }
        // Fewer values than coded deltas must not silently ignore the payload.
        #expect(throws: SceneFormatError.self) { try USDCIntegerCoding.decode64(stream[...], count: 3) }
    }

    @Test func sixtyFourBitDeltasWrapModuloTwoToTheSixtyFour() throws {
        // Two large deltas of Int64.max wrap the running sum, then a common +1.
        var raw = little(Int64(1)) + [0b00_11_11]
        raw += little(Int64.max) + little(Int64.max)
        #expect(try USDCIntegerCoding.decode64(literalStream(raw)[...], count: 3) == [UInt64(Int64.max), UInt64.max - 1, UInt64.max])
        #expect(try USDCIntegerCoding.decode64(literalStream([])[...], count: 0).isEmpty)
    }

    // MARK: Dictionaries

    @Test func readsMetadataDictionaries() throws {
        let data = try bytes("structure-values")
        guard case .dictionary(let custom) = try decode(data, "/A", "customData") else {
            Issue.record("Expected customData dictionary")
            return
        }
        #expect(custom["note"] == USDTypedValue(typeName: "string", value: .string("hi")))
        guard case .dictionary(let nested)? = custom["nested"]?.value else {
            Issue.record("Expected nested dictionary")
            return
        }
        #expect(custom["nested"]?.typeName == "dictionary")
        #expect(nested["count"] == USDTypedValue(typeName: "int", value: .number("3")))
        guard case .dictionary(let info) = try decode(data, "/A", "assetInfo") else {
            Issue.record("Expected assetInfo dictionary")
            return
        }
        #expect(info["name"]?.value == .string("asset"))
        #expect(info["version"]?.value == .string("1.0"))
        guard case .dictionary(let attribute) = try decode(data, "/A.out", "customData") else {
            Issue.record("Expected attribute customData")
            return
        }
        #expect(attribute["k"] == USDTypedValue(typeName: "double", value: .number("1.5")))
    }

    @Test func rejectsCorruptDictionaries() throws {
        let data = try bytes("structure-values")
        let (representation, tables) = try field(data, "/A", "customData")
        let base = offset(representation)
        // Count, then the first entry's key and forward offset.
        let corruptions: [(String, Int, [UInt8])] = [
            ("count beyond the data", base, [0xff, 0xff, 0xff, 0x7f, 0, 0, 0, 0]),
            ("key outside the string table", base + 8, [0xff, 0xff, 0xff, 0xff]),
            ("offset that does not move forward", base + 12, [4, 0, 0, 0, 0, 0, 0, 0]),
            ("offset beyond the data", base + 12, [0xff, 0xff, 0xff, 0x7f, 0, 0, 0, 0]),
            ("negative offset", base + 12, [0xf0, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff])]
        for (label, index, replacement) in corruptions {
            let corrupt = patched(data, at: index, replacement)
            #expect(throws: SceneFormatError.self, "\(label)") {
                try USDCValueReader(corrupt, paths: tables.paths).decode(representation)
            }
        }
    }

    // MARK: Vectors and list operations

    @Test func readsConnectionsAndRelationshipTargets() throws {
        let data = try bytes("structure-values")
        #expect(try decode(data, "/B.in", "connectionPaths") == .array([.path("/A.out")]))
        #expect(try decode(data, "/B.targets", "targetPaths") == .array([.path("/A"), .path("/A.out")]))
        #expect(try decode(data, "/", "primChildren") == .array([.string("A"), .string("B")]))
    }

    @Test func rejectsCorruptListOperations() throws {
        let data = try bytes("structure-values")
        let (representation, tables) = try field(data, "/B.in", "connectionPaths")
        let base = offset(representation)
        // Header byte, then a 64-bit count and 32-bit path indices.
        let corruptions: [(String, Int, [UInt8])] = [
            ("reserved header bit", base, [data[base] | 0x80]),
            ("path index out of range", base + 9, [0xff, 0xff, 0xff, 0xff]),
            ("count beyond the data", base + 1, [0xff, 0xff, 0xff, 0x7f, 0, 0, 0, 0])]
        for (label, index, replacement) in corruptions {
            let corrupt = patched(data, at: index, replacement)
            #expect(throws: SceneFormatError.self, "\(label)") {
                try USDCValueReader(corrupt, paths: tables.paths).decode(representation)
            }
        }
        // Without the path table, path values cannot be resolved.
        #expect(throws: SceneFormatError.self) { try USDCValueReader(data).decode(representation) }
    }

    @Test func buildsStageWithConnectionsTargetsAndMetadata() throws {
        let stage = try USDStage(crate: bytes("structure-values"))
        #expect(stage.rootPrims.map(\.name) == ["A", "B"])
        let a = try #require(stage.prim(at: "/A"))
        guard case .dictionary(let custom)? = a.metadata["customData"] else {
            Issue.record("Expected customData")
            return
        }
        #expect(custom["note"]?.value == .string("hi"))
        #expect(a[property: "out"]?.value == .number("2.5"))
        #expect(a[property: "out"]?.typeName == "float")
        let b = try #require(stage.prim(at: "/B"))
        #expect(b[property: "in.connect"]?.value == .array([.path("/A.out")]))
        #expect(b[property: "targets"]?.kind == .relationship)
        #expect(b[property: "targets"]?.value == .array([.path("/A"), .path("/A.out")]))
    }

    // MARK: Variants

    @Test func variantPathsAreReadAndTheSelectedVariantIsComposed() throws {
        let data = try bytes("variants-values")
        let tables = try USDCSpecTables(data)
        #expect(tables.specs.contains { $0.path == "/V{look=}" && $0.kind == .variantSet })
        #expect(tables.specs.contains { $0.path == "/V{look=red}" && $0.kind == .variant })
        #expect(tables.specs.contains { $0.path == "/V{look=red}/Inside" && $0.kind == .prim })
        let stage = try USDStage(crate: data)
        // The authored selection is "red", whose content defines /V/Inside.
        #expect(stage.prim(at: "/V/Inside") != nil)
        #expect(stage.prim(at: "/V")?.metadata["variants"] == nil)
    }

    @Test func buildsVariantTargetAndRelationalAttributePaths() throws {
        // / -> A -> {look=red} -> Inside; A -> out -> [/A.out] -> marker.
        let tokens = ["", "A", "{look=red}", "Inside", "out", "[/A.out]", "marker"]
        let paths = try USDCSpecTables.buildPaths(
            indices: [0, 1, 2, 3, 4, 5, 6], elements: [0, 1, 2, 3, -4, 5, -6], jumps: [-1, -1, 2, -2, -1, -1, -2],
            pathCount: 7, tokens: tokens)
        #expect(paths == ["/", "/A", "/A{look=red}", "/A{look=red}/Inside", "/A.out", "/A.out[/A.out]", "/A.out[/A.out].marker"])
    }

    @Test(arguments: [
        "{look}",        // no selection separator
        "{1look=red}",   // a set name that is not an identifier
        "{look=re d}",   // an invalid selection
        "{look=red",     // unterminated
        "A:B",           // a namespaced prim name
        "1A"             // not an identifier
    ]) func rejectsInvalidPrimPathElements(token: String) {
        #expect(throws: SceneFormatError.self) {
            try USDCSpecTables.buildPaths(indices: [0, 1, 2], elements: [0, 1, 2], jumps: [-1, -1, -2], pathCount: 3,
                                          tokens: ["", "A", token])
        }
    }

    @Test func rejectsVariantsOutsidePrims() {
        #expect(throws: SceneFormatError.self) { // a variant under the pseudo-root's property
            try USDCSpecTables.buildPaths(indices: [0, 1, 2, 3], elements: [0, 1, -2, 3], jumps: [-1, -1, -1, -2], pathCount: 4,
                                          tokens: ["", "A", "out", "{look=red}"])
        }
    }

    @Test func rejectsTargetsAndRelationalAttributesInWrongPlaces() {
        #expect(throws: SceneFormatError.self) { // a target on a prim path
            try USDCSpecTables.buildPaths(indices: [0, 1, 2], elements: [0, 1, 2], jumps: [-1, -1, -2], pathCount: 3,
                                          tokens: ["", "A", "[/B]"])
        }
        #expect(throws: SceneFormatError.self) { // a malformed target
            try USDCSpecTables.buildPaths(indices: [0, 1, 2, 3], elements: [0, 1, -2, 3], jumps: [-1, -1, -1, -2], pathCount: 4,
                                          tokens: ["", "A", "out", "[B]"])
        }
        #expect(throws: SceneFormatError.self) { // a property of a property
            try USDCSpecTables.buildPaths(indices: [0, 1, 2, 3], elements: [0, 1, -2, -3], jumps: [-1, -1, -1, -2], pathCount: 4,
                                          tokens: ["", "A", "out", "other"])
        }
    }

    // MARK: Floating-point arrays

    @Test func rejectsCorruptFloatingPointLookupTables() throws {
        let data = try bytes("scalar-values")
        let (representation, tables) = try field(data, "/Values.floatLookup", "default")
        let base = offset(representation)
        #expect(data[base + 8] == 116) // the 't' lookup-table mode
        let corruptions: [(String, Int, [UInt8])] = [
            ("empty lookup table", base + 9, [0, 0, 0, 0]),
            ("lookup table larger than the data", base + 9, [0xff, 0xff, 0xff, 0xff]),
            ("shortened lookup table", base + 9, [1, 0, 0, 0]),
            ("nonfinite lookup value", base + 13, [0, 0, 0xc0, 0x7f]),
            ("infinite lookup value", base + 13, [0, 0, 0x80, 0x7f])]
        for (label, index, replacement) in corruptions {
            let corrupt = patched(data, at: index, replacement)
            #expect(throws: SceneFormatError.self, "\(label)") {
                try USDCValueReader(corrupt, paths: tables.paths).decode(representation)
            }
        }
    }

    @Test func rejectsTruncatedLayers() throws {
        let data = try bytes("structure-values")
        for length in [0, 8, 88, data.count / 2, data.count - 1] {
            #expect(throws: SceneFormatError.self, "\(length) bytes") {
                _ = try USDCSpecTables(Array(data.prefix(length)))
            }
        }
    }
}
