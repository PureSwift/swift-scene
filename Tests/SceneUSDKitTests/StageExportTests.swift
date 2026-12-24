import Foundation
#if canImport(ImageIO)
import ImageIO
#endif
import SceneCore
import SceneFormats
#if canImport(System)
import System
#endif
@testable import SceneUSDKit
import struct SceneUSD.USDZArchive
import Testing

/// Stages flattened into one layer and packaged as USDZ, against how OpenUSD 26.11 flattens (`UsdStage.Flatten`) and
/// packages (`UsdUtils.CreateNewUsdzPackage`) them (`generate-export-reference.py` writes `export-reference.json`); and
/// saving and reloading a stage's layers.
@Suite struct StageExportTests {
    typealias Spec = SdfReadingTests.Spec

    struct Package: Decodable {
        var entries: [String]
        var layers: [String: [Spec]]
    }

    struct Reference: Decodable {
        var flattened: [String: [String: [Spec]]]
        var packages: [String: Package]
    }

    static let reference = Result { () throws -> Reference in
        let url = try #require(Bundle.module.url(forResource: "export-reference", withExtension: "json", subdirectory: "Fixtures"))
        return try JSONDecoder().decode(Reference.self, from: Data(contentsOf: url))
    }

    static let stages = ((try? reference.get())?.flattened.keys.sorted()) ?? []
    static let packages = ((try? reference.get())?.packages.keys.sorted()) ?? []

    static func url(_ file: String) -> URL { SdfReadingTests.root.appendingPathComponent(file) }

    /// A layer's specs, with absolute paths written from the repository's root, as the reference records them.
    static func observed(_ layer: USDLayer) -> [Spec] {
        let prefix = SdfReadingTests.root.standardizedFileURL.path + "/"
        return SdfReadingTests.observed(layer).map { spec in
            var spec = spec
            spec.fields = spec.fields.mapValues { $0.replacingOccurrences(of: prefix, with: "") }
            return spec
        }
    }

    /// `ours` has the specs `expected` has, in its order, with the same fields; with `orderless`, lists of children
    /// may differ in order.
    static func expectSame(_ ours: [Spec], _ expected: [Spec], _ label: String, orderless: Bool = false) {
        func paths(_ specs: [Spec]) -> [String] { orderless ? specs.map(\.path).sorted() : specs.map(\.path) }
        #expect(paths(ours) == paths(expected), "\(label): specs")
        let lists: Set<String> = ["primChildren", "properties"]
        func normal(_ name: String, _ value: String) -> String {
            guard orderless, lists.contains(name) else { return value }
            return value.dropFirst().dropLast().split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.sorted().joined(separator: ", ")
        }
        for spec in expected {
            guard let mine = ours.first(where: { $0.path == spec.path }) else { continue }
            #expect(mine.type == spec.type, "\(label) \(spec.path): type")
            #expect(Set(mine.fields.keys) == Set(spec.fields.keys), "\(label) \(spec.path): fields \(mine.fields.keys.sorted()) vs \(spec.fields.keys.sorted())")
            for (name, value) in spec.fields where mine.fields[name] != nil {
                #expect(normal(name, mine.fields[name]!) == normal(name, value), "\(label) \(spec.path).\(name): \(mine.fields[name]!) vs \(value)")
            }
        }
    }

    @Test(arguments: stages)
    func flattensWhatOpenUSDFlattens(_ file: String) throws {
        for (state, rule) in [("loaded", USDStage.InitialLoadRule.all), ("unloaded", .none)] {
            let expected = try #require(try Self.reference.get().flattened[file]?[state])
            let stage = try USDStage.open(Self.url(file), loadingPayloads: rule)
            let flat = USDLayer(data: stage.data.flattened(sourceComment: false))
            Self.expectSame(Self.observed(flat), expected, "\(file) \(state)")
        }
    }

    @Test(arguments: packages)
    func packagesWhatOpenUSDPackages(_ file: String) throws {
        let expected = try #require(try Self.reference.get().packages[file])
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("StageExportTests-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let package = directory.appendingPathComponent("package.usdz")
        try USDStage.open(Self.url(file)).exportPackage(to: package)
        let archive = try USDZArchive([UInt8](Data(contentsOf: package)))
        #expect(archive.entries.first?.path == expected.entries.first, "\(file): first entry")
        #expect(archive.entries.map(\.path).sorted() == expected.entries.sorted(), "\(file): entries")
        for (entry, specs) in expected.layers {
            guard archive[entry] != nil else { continue }
            var specs = specs
            // OpenUSD's packager drops the offsets of sublayers whose paths it rewrites; the package keeps them.
            if let root = specs.firstIndex(where: { $0.path == "/" }), specs[root].fields["subLayerOffsets"] != nil,
               let source = try USDLayer.open(Self.url(file).path).field(at: .absoluteRoot, name: "subLayerOffsets"), entry == expected.entries.first {
                specs[root].fields["subLayerOffsets"] = SdfReadingTests.canon(source)
            }
            let layer = try USDLayer.openPackageEntry(package: package.path, entry: entry, identifier: package.path + "[" + entry + "]")
            Self.expectSame(Self.observed(USDLayer(data: layer)), specs, "\(file) \(entry)", orderless: true)
        }
        // Other files are copied as they are.
        let source = Self.url(file).deletingLastPathComponent()
        for entry in archive.entries where !entry.path.hasSuffix(".usda") && !entry.path.hasSuffix(".usd") && entry.path.first?.isNumber == false {
            #expect(Array(entry.data) == Array(try Data(contentsOf: source.appendingPathComponent(entry.path))), "\(file) \(entry.path)")
        }
    }

    /// `exportFlattened` writes the flattened layer in the format its extension names, with a comment naming the
    /// root layer, as `UsdStage::Export` does; a package is refused.
    @Test func exportsFlattenedLayers() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("StageExportTests-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = "Tests/SceneUSDKitTests/Fixtures/stage/root.usda"
        let stage = try USDStage.open(Self.url(file))
        let expected = try #require(try Self.reference.get().flattened[file]?["loaded"])
        for name in ["flat.usda", "flat.usdc", "flat.usd"] {
            let url = directory.appendingPathComponent(name)
            try stage.exportFlattened(to: FilePath(url.path))
            let magic = String(decoding: try Data(contentsOf: url).prefix(8), as: UTF8.self)
            #expect(magic == (name.hasSuffix(".usda") ? "#usda 1." : "PXR-USDC"), "\(name)")
            let layer = try USDLayer.open(url.path)
            let documentation = layer.field(at: .absoluteRoot, name: "documentation")?.value(as: String.self)
            #expect(documentation == "Generated from Composed Stage of root layer " + stage.data.rootLayer.filePath! + "\n")
            var specs = Self.observed(layer)
            specs[specs.indices.last!].fields["documentation"] = nil
            if name.hasSuffix(".usda") {
                Self.expectSame(specs, expected, name, orderless: true)
            } else {
                // Crate makes no specs for targets and connections, and leaves out fields that hold their fallbacks.
                func paths(_ specs: [Spec]) -> [String] { specs.map(\.path).filter { !$0.contains("[") }.sorted() }
                #expect(paths(specs) == paths(expected), "\(name)")
            }
        }
        #expect(throws: USDLayerError.self) { try stage.exportFlattened(to: directory.appendingPathComponent("flat.usdz")) }
    }

    /// A package holds the stage's layers as the stage has them, unsaved edits included.
    @Test func packagesUnsavedEdits() throws {
        // A copy, since layers are shared: an edit to the fixture would show in packages other tests make from it.
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("StageExportTests-\(UUID())")
        try FileManager.default.copyItem(at: Self.url("Tests/SceneUSDKitTests/Fixtures/package"), to: directory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let stage = try USDStage.open(directory.appendingPathComponent("proj/root.usda"))
        stage.definePrim(at: "/World/Added", type: "Sphere")
        let archive = try USDZArchive([UInt8](stage.exportPackage()))
        let packaged = try USDStage(archive.entries[0].data.withUnsafeBufferPointer { Data($0) }, type: .usd)
        #expect(packaged.prim(at: "/World/Added").typeName == "Sphere")
        #expect(stage.data.rootLayer.isDirty)
    }

    /// Opaque PNGs become JPEGs when small textures are preferred, as Apple's `usdcrush` makes them for the widest use; what
    /// has alpha, or is a JPEG already, is copied. (Apple's USDKit writes AVIFs, the same at each quality.)
    @Test func packagesSmallTextures() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("StageExportTests-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        func image(alpha: UInt8 = 255, grey: Bool = false) -> ImageBuffer {
            var noise: UInt32 = 7, pixels: [UInt8] = []
            for y in 0..<96 {
                for x in 0..<160 {
                    noise = noise &* 1_664_525 &+ 1_013_904_223
                    let grain = UInt8(noise >> 28), along = UInt8(x) + grain
                    pixels += grey ? [along, along, along, alpha] : [along, UInt8(y * 2) + grain, 100 + grain, alpha]
                }
            }
            return ImageBuffer(width: 160, height: 96, format: .rgba8, pixels: pixels)
        }
        let images = ["color": image(), "bump": image(), "rough": image(grey: true), "glass": image(alpha: 128), "taken": image()]
        for (name, image) in images {
            try Data(PNGEncoder.encode(image)).write(to: directory.appendingPathComponent(name + ".png"))
        }
        let photo = Data(try JPEGEncoder.encode(image(), quality: 90))
        try photo.write(to: directory.appendingPathComponent("taken.jpg"))
        let files = ["color.png", "bump.png", "rough.png", "glass.png", "taken.png", "taken.jpg"]
        var text = "#usda 1.0\n\ndef Shader \"S\"\n{\n    normal3f inputs:normal.connect = </T1.outputs:rgb>\n}\n"
        for (index, file) in files.enumerated() { text += "\ndef Shader \"T\(index)\"\n{\n    asset inputs:file = @./\(file)@\n}\n" }
        try text.write(to: directory.appendingPathComponent("root.usda"), atomically: true, encoding: .utf8)
        let stage = try USDStage.open(directory.appendingPathComponent("root.usda"))

        #expect(try USDZArchive([UInt8](stage.exportPackage())).entries.map(\.path).sorted() == (["root.usda"] + files).sorted())
        var sizes: [Int] = []
        for quality in [USDStage.ExportOptions.TextureQuality.standard, .medium, .low] {
            let archive = try USDZArchive([UInt8](stage.exportPackage(options: .preferSmallTextureFiles(quality: quality))))
            #expect(archive.entries.map(\.path) == ["root.usda", "color.jpg", "bump.jpg", "rough.jpg", "glass.png", "taken_1.jpg", "taken.jpg"])
            let root = String(decoding: try #require(archive["root.usda"]).data, as: UTF8.self)
            #expect(root.contains("@./color.jpg@") && root.contains("@./taken_1.jpg@") && root.contains("@./glass.png@"))
            #expect(try Array(#require(archive["taken.jpg"]).data) == Array(photo))
            for (name, from) in [("color", "color"), ("bump", "bump"), ("rough", "rough"), ("taken_1", "taken")] {
                let made = try TextureImageLoader.decodeImage(Array(#require(archive[name + ".jpg"]).data)), was = try #require(images[from])
                #expect(made.width == 160 && made.height == 96)
                let error = zip(made.pixels, was.pixels).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
                #expect(Double(error) / Double(was.pixels.count) < 5, "\(name): \(error)")
                #if canImport(ImageIO)
                let bytes = try #require(archive[name + ".jpg"]).data
                let source = try #require(CGImageSourceCreateWithData(Data(bytes) as CFData, nil))
                let read = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
                #expect(read.width == 160 && read.height == 96 && read.colorSpace?.model == (name == "rough" ? .monochrome : .rgb))
                #endif
            }
            #expect(try #require(archive["bump.jpg"]).data.count > #require(archive["color.jpg"]).data.count, "normal maps keep more")
            sizes.append(archive.entries.reduce(0) { $0 + $1.data.count })
        }
        #expect(sizes == sizes.sorted(by: >) && Set(sizes).count == 3, "\(sizes)")
    }

    /// `save` writes the edited layers the stage uses and `saveSessionLayers` its session layers; `reload` reads them
    /// again, dropping what wasn't saved.
    @Test func savesAndReloadsLayers() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("StageExportTests-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        func file(_ name: String, _ text: String) throws -> URL {
            let url = directory.appendingPathComponent(name)
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url
        }
        let root = try file("root.usda", "#usda 1.0\n\ndef \"World\" (\n    references = @./part.usda@\n)\n{\n}\n")
        let part = try file("part.usda", "#usda 1.0\n(\n    defaultPrim = \"Part\"\n)\n\ndef \"Part\"\n{\n}\n")
        let sessionURL = try file("session.usda", "#usda 1.0\n")
        let session = try USDLayer.open(sessionURL.path)
        let stage = try USDStage.open(rootLayer: try USDLayer.open(root.path), sessionLayer: session)
        // Authoring into the referenced layer and the root layer, then the session layer.
        let partLayer = try USDLayer.open(part.path)
        stage.editTarget = USDStage.EditTarget(data: partLayer.data)
        stage.definePrim(at: "/World/FromPart")
        stage.editTarget = USDStage.EditTarget(data: stage.data.rootLayer)
        stage.definePrim(at: "/World/FromRoot")
        stage.editTarget = USDStage.EditTarget(data: session.data)
        stage.definePrim(at: "/World/FromSession")
        #expect(session.isDirty && stage.rootLayer.isDirty && partLayer.isDirty)
        try stage.save()
        #expect(!stage.rootLayer.isDirty && !partLayer.isDirty && session.isDirty)
        #expect(try String(contentsOf: root, encoding: .utf8).contains("FromRoot"))
        #expect(try String(contentsOf: part, encoding: .utf8).contains("FromPart"))
        #expect(try !String(contentsOf: sessionURL, encoding: .utf8).contains("FromSession"))
        try stage.saveSessionLayers()
        #expect(try String(contentsOf: sessionURL, encoding: .utf8).contains("FromSession"))
        // Reloading drops an unsaved edit.
        stage.editTarget = USDStage.EditTarget(data: stage.data.rootLayer)
        stage.definePrim(at: "/World/Unsaved")
        #expect(stage.prim(at: "/World/Unsaved").isValid)
        try stage.reload()
        #expect(!stage.prim(at: "/World/Unsaved").isValid && stage.prim(at: "/World/FromRoot").isValid)
    }

    /// Lists of one item, as Apple's USDKit writes them: some keep their brackets, which it can't read them without.
    @Test func writesListsAsApple() throws {
        let text = """
            #usda 1.0

            def "A"
            {
            }

            def "B"
            {
            }

            def "One" (
                apiSchemas = ["CollectionAPI:a"]
                clipSets = ["c"]
                inherits = </A>
                payload = </B>
                references = </A>
                specializes = </B>
                variantSets = "v"
            )
            {
                custom rel r = </A>
                variantSet "v" = {
                    "x" {

                    }
                }
            }

            def "Edits" (
                delete apiSchemas = ["CollectionAPI:d"]
                prepend apiSchemas = ["CollectionAPI:a"]
                append apiSchemas = ["CollectionAPI:b"]
                prepend clipSets = ["c"]
                prepend inherits = </A>
                prepend payload = </B>
                prepend references = </A>
                append specializes = </B>
                append variantSets = "v"
            )
            {
                variantSet "v" = {
                    "x" {

                    }
                }
            }

            def "Empty" (
                apiSchemas = None
                clipSets = None
                references = None
            )
            {
            }

            """
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SceneUSDKitTests-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let (before, after) = (folder.appendingPathComponent("before.usda"), folder.appendingPathComponent("after.usda"))
        try Data(text.utf8).write(to: before)
        try USDLayer.open(before.path).export(to: after)
        // Blank lines aside.
        func lines(_ text: String) -> [Substring] { text.split(separator: "\n").filter { !$0.allSatisfy(\.isWhitespace) } }
        #expect(lines(String(decoding: try Data(contentsOf: after), as: UTF8.self)) == lines(text))
    }
}
