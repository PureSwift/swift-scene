import Foundation
import SceneCore
import SceneModel
import Testing

/// Saving OBJ, PLY and STL files against Model I/O's saving of the same assets.
@Suite struct AssetExportTests {

    static func asset(_ label: String) throws -> ModelAsset {
        switch label {
        case "box": return ModelAsset().with { $0.add(ModelMesh.box(extent: SIMD3(1, 2, 3))) }
        case "cube": return try ModelAsset(url: try AssetImportTests.fixture("cube.obj"))
        case "quads": return try ModelAsset(url: try AssetImportTests.fixture("cube.obj"), preserveTopology: true)
        case "pyramid": return try ModelAsset(url: try AssetImportTests.fixture("pyramid-ascii.ply"))
        default:
            let mesh = ModelMesh.box(extent: SIMD3(1, 1, 1))
            let transform = ModelTransform()
            transform.translation = SIMD3(5, 0, 0)
            mesh.transform = transform
            return ModelAsset().with { $0.add(mesh) }
        }
    }

    static let exports = ["box.obj", "box.ply", "box.stl", "cube.obj", "cube.ply", "cube.stl", "quads.obj", "pyramid.ply",
                          "pyramid.obj", "moved.obj", "moved.stl"]

    @Test(arguments: exports)
    func exportsMatchModelIO(_ file: String) throws {
        let reference = try DataModelReference.named("io")
        let stem = String(file.split(separator: ".")[0]), fileExtension = String(file.split(separator: ".")[1])
        let files = try Self.asset(stem).exportedFiles(named: stem, fileExtension: fileExtension)
        let recorded = reference.records.filter { $0.label.hasPrefix("export.\(file).") }
        #expect(files.map(\.name).sorted() == recorded.map { String($0.label.dropFirst("export.\(file).".count)) }
            .map { $0.hasSuffix(".bytes") ? String($0.dropLast(6)) : $0 }.sorted(), "\(file)")
        for (name, bytes) in files {
            if let text = recorded.first(where: { $0.label == "export.\(file).\(name)" })?.text {
                var mine = String(decoding: bytes, as: UTF8.self).components(separatedBy: "\n")
                var theirs = text
                // Model I/O writes a PLY mesh's colors onto OBJ positions out of step with their vertices; this
                // writes each vertex's own, so only the positions are compared there.
                if file == "pyramid.obj" {
                    func positions(_ lines: [String]) -> [String] {
                        lines.map { $0.hasPrefix("v ") ? $0.split(separator: " ").prefix(4).joined(separator: " ") : $0 }
                    }
                    (mine, theirs) = (positions(mine), positions(theirs))
                }
                #expect(mine == theirs, "\(file) \(name)")
            } else {
                let theirs = try reference.values("export.\(file).\(name).bytes").map { UInt8($0) }
                #expect(bytes == theirs, "\(file) \(name)")
            }
        }
    }

    /// Writing and reading back gives the same geometry.
    @Test(arguments: ["obj", "ply", "stl"])
    func exportsReadBack(_ fileExtension: String) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("scenemodel-export-\(fileExtension)")
        try? FileManager.default.removeItem(at: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("box.\(fileExtension)")
        try Self.asset("box").export(to: url)
        let mesh = try #require(ModelAsset(url: url)[0] as? ModelMesh)
        #expect(mesh.boundingBox == ModelMesh.box(extent: SIMD3(1, 2, 3)).boundingBox)
        #expect(mesh.submeshes.flatMap { $0.triangleIndices ?? [] }.count == 36)
    }

    @Test func usdExportArrivesWithTheUSDMapper() {
        #expect(throws: ModelIOError.self) { try ModelAsset().exportedFiles(named: "a", fileExtension: "usda") }
    }
}

extension ModelAsset {
    func with(_ body: (ModelAsset) throws -> Void) rethrows -> ModelAsset {
        try body(self)
        return self
    }
}
