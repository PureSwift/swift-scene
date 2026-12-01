import Foundation
import SceneCore
import SceneModel
import SceneUSD
import Testing

/// USD export and USDZ conversion against Model I/O's files for the same assets.
///
/// Model I/O numbers each Mesh's vertices in a hash table's order, so meshes are compared by their faces: each
/// corner's point, normal, texture coordinate and color, face by face. Everything else is compared as written.
@Suite struct USDExportTests {

    static let cases: [(source: String, preserveTopology: Bool, file: String)] = [
        ("hierarchy.usda", false, "hierarchy.usda"), ("hierarchy.usda", false, "hierarchy.usdc"),
        ("hierarchy.usda", false, "hierarchy.usd"), ("cube.obj", false, "cube.usda"), ("cube.obj", true, "quads.usda"),
        ("shapes.obj", false, "shapes.usda"),
    ]

    @Test(arguments: cases.map(\.file))
    func exportsMatchModelIO(_ file: String) throws {
        let entry = try #require(Self.cases.first { $0.file == file })
        let asset = try ModelAsset(url: try AssetImportTests.fixture(entry.source), preserveTopology: entry.preserveTopology)
        let stem = String(file.split(separator: ".")[0])
        let fileExtension = String(file.split(separator: ".")[1])
        let files = try asset.exportedFiles(named: stem, fileExtension: fileExtension)
        #expect(files.map(\.name) == [file])
        let ours = try #require(files.first).bytes
        let reference = try DataModelReference.named("usd")
        let theirs: USDStage
        if fileExtension == "usda" {
            theirs = try USDStage(usda: Array((try reference.text("export.\(file).\(file)").joined(separator: "\n") + "\n").utf8))
        } else {
            let bytes = try reference.values("export.\(file).\(file).bytes").map { UInt8($0) }
            #expect(ours.prefix(16).elementsEqual(bytes.prefix(16)), "\(file) Crate header")
            theirs = try USDStage(crate: bytes)
        }
        Self.expectSame(try USDStage(bytes: ours), theirs, file)
    }

    @Test func convertingToUSDZPackagesTheLayerAsCrate() throws {
        let source = try AssetImportTests.fixture("hierarchy.usda")
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent("swift-scene-\(UUID()).usdz")
        defer { try? FileManager.default.removeItem(at: destination) }
        try ModelUtility.convertToUSDZ(source, writeTo: destination)
        let ours = try USDZArchive([UInt8](try Data(contentsOf: destination)))
        let theirs = try USDZArchive(try DataModelReference.named("usd").values("convertToUSDZ.hierarchy.usda.bytes").map { UInt8($0) })
        #expect(ours.entries.map(\.path) == theirs.entries.map(\.path))
        let layer = try #require(ours.entries.first).data
        #expect(layer.prefix(16).elementsEqual(try #require(theirs.entries.first).data.prefix(16)))
        Self.expectSame(try USDStage(archive: ours), try USDStage(archive: theirs), "usdz")
        // And the package loads as the source does.
        let asset = try ModelAsset(url: destination)
        #expect(asset.childObjects(of: ModelObject.self).map(\.path)
                == (try ModelAsset(url: source)).childObjects(of: ModelObject.self).map(\.path))
    }

    @Test func exportedAssetsLoadAgain() throws {
        let source = try ModelAsset(url: try AssetImportTests.fixture("hierarchy.usda"))
        for fileExtension in ["usda", "usdc"] {
            let bytes = try #require(try source.exportedFiles(named: "again", fileExtension: fileExtension).first).bytes
            let asset = try ModelAsset(data: bytes, fileExtension: fileExtension, name: "again")
            let meshes = asset.childObjects(of: ModelMesh.self)
            #expect(meshes.map(\.name) == ["Triangle", "Shape"], "\(fileExtension)")
            #expect(asset.endTime == source.endTime && asset.frameInterval == source.frameInterval, "\(fileExtension)")
            let animated = try #require(asset.object(atPath: "/again/Geom/World/Animated"))
            #expect(animated.transform?.localTransform(at: 1).columns.3 == SIMD4(4, 0, 0, 1), "\(fileExtension)")
        }
    }

    // MARK: Comparison

    static func expectSame(_ ours: USDStage, _ theirs: USDStage, _ label: String, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(same(.dictionary(ours.metadata.mapValues { USDTypedValue(typeName: "", value: $0) }),
                     .dictionary(theirs.metadata.mapValues { USDTypedValue(typeName: "", value: $0) })),
                "\(label) layer metadata: \(ours.metadata) vs \(theirs.metadata)", sourceLocation: sourceLocation)
        #expect(ours.rootPrims.map(\.name) == theirs.rootPrims.map(\.name), "\(label)", sourceLocation: sourceLocation)
        for (a, b) in zip(ours.rootPrims, theirs.rootPrims) { expectSame(a, b, label, sourceLocation: sourceLocation) }
    }

    static let geometry: Set<String> = ["faceVertexIndices", "points", "normals", "primvars:st", "primvars:displayColor"]

    static func expectSame(_ a: USDPrim, _ b: USDPrim, _ label: String, sourceLocation: SourceLocation) {
        let where_ = "\(label) \(b.path)"
        #expect(a.typeName == b.typeName, "\(where_) type \(a.typeName ?? "-") vs \(b.typeName ?? "-")", sourceLocation: sourceLocation)
        #expect(same(.dictionary(a.metadata.mapValues { USDTypedValue(typeName: "", value: $0) }),
                     .dictionary(b.metadata.mapValues { USDTypedValue(typeName: "", value: $0) })), "\(where_) metadata",
                sourceLocation: sourceLocation)
        #expect(a.properties.map(\.name).sorted() == b.properties.map(\.name).sorted(),
                "\(where_) properties \(a.properties.map(\.name).sorted()) vs \(b.properties.map(\.name).sorted())",
                sourceLocation: sourceLocation)
        for property in b.properties where !geometry.contains(property.name) {
            guard let other = a[property: property.name] else { continue }
            #expect(other.typeName == property.typeName && other.variability == property.variability, "\(where_).\(property.name) type",
                    sourceLocation: sourceLocation)
            let sameValue: Bool
            switch (other.value, property.value) {
            case (nil, nil): sameValue = true
            case (let x?, let y?): sameValue = same(x, y) || same(x, .array([y])) || same(.array([x]), y)
            default: sameValue = false
            }
            #expect(sameValue, "\(where_).\(property.name): \(String(describing: other.value)) vs \(String(describing: property.value))",
                    sourceLocation: sourceLocation)
            #expect(other.timeSamples.count == property.timeSamples.count
                    && zip(other.timeSamples, property.timeSamples).allSatisfy { $0.time == $1.time && same($0.value, $1.value) },
                    "\(where_).\(property.name) samples", sourceLocation: sourceLocation)
            #expect(same(.dictionary(other.metadata.mapValues { USDTypedValue(typeName: "", value: $0) }),
                         .dictionary(property.metadata.mapValues { USDTypedValue(typeName: "", value: $0) })),
                    "\(where_).\(property.name) metadata", sourceLocation: sourceLocation)
        }
        if b.typeName == "Mesh" {
            #expect(arrayCount(a, "points") == arrayCount(b, "points"), "\(where_) point count", sourceLocation: sourceLocation)
            let (x, y) = (corners(a), corners(b))
            #expect(x.count == y.count && zip(x, y).allSatisfy { same($0, $1) }, "\(where_) faces", sourceLocation: sourceLocation)
        }
        #expect(a.children.map(\.name) == b.children.map(\.name), "\(where_) children \(a.children.map(\.name)) vs \(b.children.map(\.name))",
                sourceLocation: sourceLocation)
        for (x, y) in zip(a.children, b.children) { expectSame(x, y, label, sourceLocation: sourceLocation) }
    }

    static func arrayCount(_ prim: USDPrim, _ name: String) -> Int {
        guard case .array(let items) = prim[property: name]?.value else { return -1 }
        return items.count
    }

    /// Each corner's values, in face order.
    static func corners(_ prim: USDPrim) -> [USDValue] {
        guard case .array(let indices) = prim[property: "faceVertexIndices"]?.value else { return [] }
        let columns = ["points", "normals", "primvars:st", "primvars:displayColor"].map { name -> [USDValue] in
            guard case .array(let items) = prim[property: name]?.value else { return [] }
            return items
        }
        return indices.map { index in
            guard case .number(let spelling) = index, let vertex = Int(spelling) else { return .blocked }
            return .tuple(columns.map { $0.indices.contains(vertex) ? $0[vertex] : .blocked })
        }
    }

    static func same(_ a: USDValue, _ b: USDValue) -> Bool {
        switch (a, b) {
        case (.number(let x), .number(let y)):
            guard let x = Double(x), let y = Double(y) else { return false }
            return x == y || abs(x - y) <= 1e-6 * max(1, abs(y))
        case (.array(let x), .array(let y)), (.tuple(let x), .tuple(let y)):
            return x.count == y.count && zip(x, y).allSatisfy { same($0, $1) }
        case (.dictionary(let x), .dictionary(let y)):
            return Set(x.keys) == Set(y.keys) && x.allSatisfy { key, value in
                y[key].map { same(value.value, $0.value) } ?? false
            }
        default: return a == b
        }
    }
}
