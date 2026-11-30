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

    @Test func readsIndependentArraysAndEnforcesLimits() throws {
        let bytes = try fixture()
        let tables = try USDCSpecTables(bytes)
        let reader = try USDCValueReader(bytes)
        let limited = try USDCValueReader(bytes, maximumArrayElements: 1)
        let expected: [String: [USDValue]] = [
            "indices": (0..<64).map { .number(String($0)) },
            "unsignedIndices": Array(repeating: [USDValue.number("4294967295"), .number("0"), .number("2147483648")], count: 16).flatMap { $0 },
            "smallIndices": [.number("-1"), .number("2"), .number("-3")],
            "points": [.tuple([.number("0.25"), .number("0.5"), .number("1.0")]),
                       .tuple([.number("-1.0"), .number("2.0"), .number("3.0")])],
            "labels": [.string("one"), .string("two")], "emptyPoints": []]
        for (name, values) in expected {
            let spec = try #require(tables.specs.first { $0.path == "/Values." + name })
            let fields = tables.fieldTables.fieldSets[spec.fieldSetIndex...].prefix { $0 != UInt32.max }
                .map { tables.fieldTables.fields[Int($0)] }
            let field = try #require(fields.first { $0.name == "default" })
            #expect(try reader.decode(field.valueRepresentation) == .array(values))
            if !values.isEmpty {
                #expect(throws: SceneFormatError.self) { try limited.decode(field.valueRepresentation) }
            }
        }
        let end = try #require(USDCFile(bytes).sections.map(\.range.lowerBound).min())
        #expect(throws: SceneFormatError.self) { try reader.decode(0x8003_0000_0000_0000 | UInt64(end - 1)) }
    }

    @Test func readsCompressedFloatingArrays() throws {
        let bytes = try fixture()
        let tables = try USDCSpecTables(bytes)
        let reader = try USDCValueReader(bytes)
        let integers: [USDValue] = (-16..<16).map { .number(String(Double($0))) }
        let lookup = Array(repeating: [USDValue.number("0.125"), .number("-0.25"), .number("0.5")], count: 16).flatMap { $0 }
        // Mode byte follows the 8-byte count in Crate 0.8: 'i' (105) or 't' (116).
        let cases: [(String, [USDValue], UInt8)] = [
            ("halfIntegers", integers, 105), ("floatIntegers", integers, 105), ("doubleIntegers", integers, 105),
            ("halfLookup", lookup, 116), ("floatLookup", lookup, 116), ("doubleLookup", lookup, 116)]
        for (name, values, mode) in cases {
            let spec = try #require(tables.specs.first { $0.path == "/Values." + name })
            let fields = tables.fieldTables.fieldSets[spec.fieldSetIndex...].prefix { $0 != UInt32.max }
                .map { tables.fieldTables.fields[Int($0)] }
            let representation = try #require(fields.first { $0.name == "default" }).valueRepresentation
            #expect(representation & 0x2000_0000_0000_0000 != 0)
            let offset = Int(representation & 0x0000_ffff_ffff_ffff)
            #expect(bytes[offset + 8] == mode)
            #expect(try reader.decode(representation) == .array(values))

            // Corrupt the mode byte to an unknown code.
            var corrupt = bytes
            corrupt[offset + 8] = 0x7a
            #expect(throws: SceneFormatError.self) { try USDCValueReader(corrupt).decode(representation) }
        }
    }

    @Test func readsCyberWarriorTopologyArray() throws {
        let url = try #require(Bundle.module.url(forResource: "Cyber_Warrior_Buster_", withExtension: "usdz", subdirectory: "Fixtures"))
        let archive = try USDZArchive(Array(Data(contentsOf: url)))
        let bytes = Array(try #require(archive.defaultLayer).data)
        let tables = try USDCSpecTables(bytes)
        let spec = try #require(tables.specs.first { $0.path == "/Root/mesh1.faceVertexCounts" })
        let fields = tables.fieldTables.fieldSets[spec.fieldSetIndex...].prefix { $0 != UInt32.max }
            .map { tables.fieldTables.fields[Int($0)] }
        let field = try #require(fields.first { $0.name == "default" })
        let value = try USDCValueReader(bytes).decode(field.valueRepresentation)
        guard case .array(let counts) = value else { Issue.record("Expected topology array"); return }
        #expect(counts.count == 841_998)
        #expect(counts.allSatisfy { $0 == .number("3") })
    }

    @Test func readsMatricesAndQuaternionsInUSDOrder() throws {
        let bytes = try fixture()
        let tables = try USDCSpecTables(bytes)
        let reader = try USDCValueReader(bytes)
        func value(_ name: String) throws -> USDValue {
            let spec = try #require(tables.specs.first { $0.path == "/Values." + name })
            let fields = tables.fieldTables.fieldSets[spec.fieldSetIndex...].prefix { $0 != UInt32.max }
                .map { tables.fieldTables.fields[Int($0)] }
            let field = try #require(fields.first { $0.name == "default" })
            return try reader.decode(field.valueRepresentation)
        }
        func numbers(_ value: USDValue) throws -> [Double] {
            guard case .tuple(let components) = value else { throw SceneFormatError.unsupported("Expected tuple") }
            return try components.map {
                guard case .number(let text) = $0, let number = Double(text) else {
                    throw SceneFormatError.unsupported("Expected number")
                }
                return number
            }
        }
        let expected: [String: [[Double]]] = [
            "matrix2": [[1.25,2], [3,4.5]],
            "matrix3": [[1,2,3], [4,5.25,6], [7,8,9]],
            "matrix4": [[1,0,0,0], [0,2,0,0], [0,0,3,0], [4.25,5.5,6.75,1]],
            "diagonal2": [[-2,0], [0,-2]],
            "diagonal3": [[3,0,0], [0,3,0], [0,0,3]],
            "diagonal4": [[1,0,0,0], [0,1,0,0], [0,0,1,0], [0,0,0,1]]
        ]
        for (name, matrix) in expected {
            guard case .tuple(let rows) = try value(name) else { Issue.record("Expected matrix rows"); continue }
            #expect(try rows.map(numbers) == matrix)
        }
        for name in ["quatd", "quatf", "quath"] {
            #expect(try numbers(value(name)) == [0.5, 0.125, -0.25, 0.75])
        }
        let file = try USDCFile(bytes)
        let end = try #require(file.sections.map(\.range.lowerBound).min())
        for type: UInt64 in 13...18 {
            // Leave fewer bytes than even the smallest supported transform value.
            #expect(throws: SceneFormatError.self) { try reader.decode(type << 48 | UInt64(end - 1)) }
        }
        for type: UInt64 in 16...18 {
            #expect(throws: SceneFormatError.self) { try reader.decode(0x4000_0000_0000_0000 | type << 48) }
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
