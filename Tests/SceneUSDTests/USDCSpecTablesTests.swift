import Foundation
import Testing
import SceneFormats
@testable import SceneUSD

@Suite struct USDCSpecTablesTests {
    @Test func reconstructsChildrenSiblingsAndPropertyPaths() throws {
        // / -> A (child value, sibling B). Disk path indices deliberately differ from traversal order.
        let result = try USDCSpecTables.buildPaths(indices: [3,0,2,1], elements: [0,1,-2,3], jumps: [-1,2,-2,-2],
                                                  pathCount: 5, tokens: ["", "A", "inputs:value", "B"])
        #expect(result == ["/A", "/B", "/A.inputs:value", "/", nil])
    }

    @Test func rejectsMalformedPathGraphs() throws {
        for jumps: [Int32] in [[-1], [0], [1], [Int32.max]] {
            #expect(throws: SceneFormatError.self) {
                try USDCSpecTables.buildPaths(indices: [0], elements: [0], jumps: jumps, pathCount: 1, tokens: [""])
            }
        }
        for elements: [Int32] in [[0,Int32.min], [0,4]] {
            #expect(throws: SceneFormatError.self) {
                try USDCSpecTables.buildPaths(indices: [0,1], elements: elements, jumps: [-1,-2], pathCount: 2, tokens: ["", "A"])
            }
        }
        for indices: [UInt32] in [[0,0], [0,UInt32.max]] {
            #expect(throws: SceneFormatError.self) {
                try USDCSpecTables.buildPaths(indices: indices, elements: [0,1], jumps: [-1,-2], pathCount: 2, tokens: ["", "A"])
            }
        }
        #expect(throws: SceneFormatError.self) {
            try USDCSpecTables.buildPaths(indices: [0,1], elements: [0,1], jumps: [-2,-2], pathCount: 2, tokens: ["", "A"])
        }
        #expect(throws: SceneFormatError.self) {
            try USDCSpecTables.buildPaths(indices: [0,1], elements: [0,1], jumps: [-1,-2], pathCount: 2, tokens: ["", "A"], maximumPathBytes: 2)
        }
    }

    @Test func readsCyberWarriorSpecs() throws {
        let url = try #require(Bundle.module.url(forResource: "Cyber_Warrior_Buster_", withExtension: "usdz", subdirectory: "Fixtures"))
        let archive = try USDZArchive(Array(Data(contentsOf: url)))
        let bytes = Array(try #require(archive.defaultLayer).data)
        let tables = try USDCSpecTables(bytes)
        #expect(tables.paths.count == 37)
        #expect(tables.specs.count == 37)
        #expect(tables.specs.contains { $0.path == "/" && $0.kind == .pseudoRoot })
        #expect(tables.specs.contains { $0.path == "/Root/mesh1" && $0.kind == .prim })
        let points = try #require(tables.specs.first { $0.path == "/Root/mesh1.points" })
        #expect(points.kind == .attribute)
        let fieldIndices = tables.fieldTables.fieldSets[points.fieldSetIndex...].prefix { $0 != UInt32.max }
        let fields = fieldIndices.map { tables.fieldTables.fields[Int($0)].name }
        #expect(fields.contains("default"))
        #expect(fields.contains("typeName"))
        #expect(tables.paths.contains("/Root/Materials/mat0/tex_base_color.inputs:file"))
        #expect(throws: SceneFormatError.self) { try USDCSpecTables(bytes, maximumCount: 36) }
    }
}
