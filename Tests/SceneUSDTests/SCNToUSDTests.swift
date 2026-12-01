import Foundation
import SceneFormats
import SceneGraph
import Testing
@testable import SceneUSD

/// SceneKit archives to USD, as `scene-convert` converts them: every fixture converts the way Xcode's
/// `xcrun scntool --convert … --format usda` does (lights and cameras approximated, missing textures skipped), as one
/// welded mesh per geometry with a subset per material, prims named after nodes.
@Suite struct SCNToUSDTests {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    static let fixtures = [
        "Tests/SceneSDLTests/Fixtures/comparison.scn", "Tests/SceneSDLTests/Fixtures/normal-mapped.scn",
        "Tests/SceneSDLTests/Fixtures/multi-material.scn", "Tests/SceneSDLTests/Fixtures/textured.scn",
        "Tests/SceneFormatsTests/Fixtures/shapes.scn", "Tests/SceneFormatsTests/Fixtures/reference.scn",
        "Tests/SceneFormatsTests/Fixtures/References/root.scn", "Tests/SceneFormatsTests/Fixtures/References/models/branch.scn",
        "Tests/SceneFormatsTests/Fixtures/References/assets/leaf.scn",
    ]

    /// Converts a fixture as `scene-convert` does, by default approximating.
    static func convert(_ fixture: String, to name: String, in directory: URL, strict: Bool = false) throws -> URL {
        let output = directory.appendingPathComponent(name)
        let encoder = USDSceneEncoder(approximating: !strict)
        try SceneAssetConverter.convert(from: root.appendingPathComponent(fixture), to: output,
                                        encoders: encoder.fileEncoders,
                                        fileSetEncoders: encoder.fileSetEncoders(textureDirectory: output.deletingPathExtension().lastPathComponent + "_textures"),
                                        skipsMissingTextures: !strict)
        return output
    }

    static func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SCNToUSDTests-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    static func meshes(_ stage: USDStage) -> [USDPrim] { stage.traverse().filter { $0.typeName == "Mesh" } }

    @Test(arguments: fixtures)
    func convertsLikeSceneKitsTool(_ fixture: String) throws {
        let directory = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let package = try Self.convert(fixture, to: "scene.usdz", in: directory)
        let packaged = try USDStage(archive: USDZArchive([UInt8](Data(contentsOf: package))))
        #expect(!Self.meshes(packaged).isEmpty, "\(fixture): meshes")
        // A layer's textures go beside it, where it names them.
        let layer = try Self.convert(fixture, to: "scene.usda", in: directory)
        let text = try String(contentsOf: layer, encoding: .utf8)
        for match in text.split(separator: "@").enumerated() where match.offset % 2 == 1 && match.element.hasSuffix(".png") {
            #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent(String(match.element)).path), "\(fixture): \(match.element)")
        }
        #expect(Self.meshes(try USDStage(usda: [UInt8](text.utf8))).count == Self.meshes(packaged).count)
    }

    @Test func strictConversionRefusesWhatItWouldApproximate() throws {
        let directory = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        // SceneKit's legacy light falloff isn't a UsdLux one; shapes.scn names a texture the repository leaves out.
        for fixture in ["Tests/SceneSDLTests/Fixtures/comparison.scn", "Tests/SceneFormatsTests/Fixtures/shapes.scn"] {
            #expect(throws: (any Error).self) { try Self.convert(fixture, to: "strict.usdz", in: directory, strict: true) }
        }
    }

    @Test func meshesKeepSceneKitsLayout() throws {
        let directory = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        // reference.scn: a triangle under a node named "parent", and a box whose six elements share one material.
        let reference = try USDStage(archive: USDZArchive([UInt8](Data(contentsOf: Self.convert("Tests/SceneFormatsTests/Fixtures/reference.scn",
                                                                                                to: "reference.usdz", in: directory)))))
        let box = try #require(reference.traverse().first { $0.typeName == "Mesh" && $0.path.contains("/box/") })
        guard case .array(let points) = box[property: "points"]?.value else { Issue.record("box points"); return }
        #expect(points.count == 24)
        #expect(box.children.allSatisfy { $0.typeName != "GeomSubset" })
        #expect(box[property: "material:binding"] != nil)
        #expect(reference.traverse().contains { $0.path.hasSuffix("/parent/triangle/Mesh") })
        // multi-material.scn: the box's six materials are subsets of one mesh.
        let multi = try USDStage(archive: USDZArchive([UInt8](Data(contentsOf: Self.convert("Tests/SceneSDLTests/Fixtures/multi-material.scn",
                                                                                            to: "multi.usdz", in: directory)))))
        let multiBox = try #require(multi.traverse().first { $0.typeName == "Mesh" && $0.path.contains("/box/") })
        let subsets = multiBox.children.filter { $0.typeName == "GeomSubset" }
        #expect(subsets.count == 6 && subsets.allSatisfy { $0[property: "material:binding"] != nil })
        #expect(multiBox[property: "subsetFamily:materialBind:familyType"]?.value == .string("partition"))
    }
}
