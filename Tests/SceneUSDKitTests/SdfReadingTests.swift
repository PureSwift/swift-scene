import Foundation
#if canImport(System)
import System
#endif
@testable import SceneUSDKit
import struct SceneUSD.USDZArchive
import Testing

/// USDA and Crate layers read into specs and fields, against how OpenUSD 26.11 reads them (`generate-sdf-reference.py` writes
/// `sdf-reference.json`): the specs a traversal visits, in order, their types, and every field's value.
@Suite struct SdfReadingTests {
    struct Spec: Decodable {
        var path: String
        var type: String
        var fields: [String: String]
    }

    static let reference = Result { () throws -> [String: [Spec]] in
        let url = try #require(Bundle.module.url(forResource: "sdf-reference", withExtension: "json", subdirectory: "Fixtures"))
        return try JSONDecoder().decode([String: [Spec]].self, from: Data(contentsOf: url))
    }

    static let files = ((try? reference.get())?.keys.sorted()) ?? []

    /// The Crate files `writesCrate` writes, one for each other file, which the reference records OpenUSD reading.
    static let crateDirectory = "Tests/SceneUSDKitTests/Fixtures/sdf/crate/"

    static let sources = files.filter { !$0.hasPrefix(crateDirectory) }

    /// The Crate file written from `file`: its path under `Fixtures`, with `-` for `/` and `.`.
    static func cratePath(_ file: String) -> String {
        let name = file.split(separator: "/").drop { $0 != "Fixtures" }.dropFirst().joined(separator: "-")
        return crateDirectory + name.replacingOccurrences(of: ".", with: "-") + ".usdc"
    }

    /// The repository's root, from this file's path.
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// Children lists OpenUSD's Python API can't read as fields.
    static let unlisted: Set<String> = ["targetChildren", "connectionChildren"]

    static func load(_ path: String) throws -> USDLayer {
        let layer = try USDLayer(displayName: "Reading")
        try layer.importContents(from: FilePath(root.appendingPathComponent(path).path))
        return layer
    }

    static func observed(_ layer: USDLayer) -> [Spec] {
        var specs: [Spec] = []
        layer.traverse(at: .absoluteRoot) { path in
            var fields: [String: String] = [:]
            for name in layer.fields(at: path) where !unlisted.contains(name.string) {
                fields[name.string] = canon(layer.field(at: path, name: name))
            }
            specs.append(Spec(path: path.description, type: "\(layer.specType(at: path)!)", fields: fields))
        }
        return specs
    }

    @Test(arguments: files)
    func readsWhatOpenUSDReads(_ file: String) throws {
        let expected = try #require(try Self.reference.get()[file])
        let specs = Self.observed(try Self.load(file))
        #expect(specs.map(\.path) == expected.map(\.path), "\(file): traversal")
        for spec in expected {
            guard let ours = specs.first(where: { $0.path == spec.path }) else { continue }
            #expect(ours.type == spec.type, "\(file) \(spec.path): type")
            #expect(Set(ours.fields.keys) == Set(spec.fields.keys), "\(file) \(spec.path): fields")
            for (name, value) in spec.fields where ours.fields[name] != nil {
                #expect(ours.fields[name] == value, "\(file) \(spec.path).\(name): \(ours.fields[name]!) vs \(value)")
            }
        }
    }

    /// What it writes as USDA reads back the same. Crate leaves out fields that hold their fallbacks, which USDA
    /// spells out, so those may appear; and OpenUSD's Crate reader makes a spec for each target or connection a
    /// prepended or appended list adds, where its USDA reader makes them only for an explicit list, so those may go.
    @Test(arguments: files)
    func writesWhatItReads(_ file: String) throws {
        let layer = try Self.load(file)
        let copy = try USDLayer(displayName: "Copy")
        try copy.importContents(from: SdfTextWriter.write(layer.data))
        let original = Self.observed(layer), written = Self.observed(copy)
        // A property whose target or connection list isn't explicit: its target specs are Crate's alone.
        let implicit = Set(original.filter { spec in
            ["targetPaths", "connectionPaths"].contains { spec.fields[$0].map { !$0.hasPrefix("explicit[") } ?? false }
        }.map(\.path))
        let crateOnly = Set(original.filter { ($0.type == "relationshipTarget" || $0.type == "connection")
            && implicit.contains(String($0.path.prefix { $0 != "[" })) }.map(\.path))
        #expect(Set(written.map(\.path)) == Set(original.map(\.path)).subtracting(crateOnly), "\(file): specs")
        for var a in original {
            if implicit.contains(a.path) {
                a.fields["targetChildren"] = nil
                a.fields["connectionChildren"] = nil
            }
            guard let b = written.first(where: { $0.path == a.path }) else { continue }
            Self.expectSameFields(a, b, file)
        }
    }

    /// What it writes as Crate reads back the same, and is the file checked in at `cratePath(file)`, which
    /// `readsWhatOpenUSDReads` checks OpenUSD reads as SceneUSDKit does. Set `SCENE_USDKIT_WRITE_CRATE` to write those
    /// files, then run `generate-sdf-reference.py`. A USDA layer gains Crate's fallbacks and target specs.
    @Test(arguments: sources)
    func writesCrate(_ file: String) throws {
        let layer = try Self.load(file)
        let bytes = try SdfCrateWriter.write(layer.data)
        let url = Self.root.appendingPathComponent(Self.cratePath(file))
        if ProcessInfo.processInfo.environment["SCENE_USDKIT_WRITE_CRATE"] != nil {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(bytes).write(to: url)
        }
        #expect((try? Data(contentsOf: url)) == Data(bytes), "\(file): differs from \(Self.cratePath(file))")
        let copy = try USDLayer(displayName: "Crate")
        try SdfCrateReader.read(bytes, into: copy.data)
        let original = Self.observed(layer), written = Self.observed(copy)
        let added = Set(written.map(\.path)).subtracting(original.map(\.path))
        #expect(Set(original.map(\.path)).isSubset(of: written.map(\.path)), "\(file): specs")
        #expect(written.filter { added.contains($0.path) }.allSatisfy { $0.type == "relationshipTarget" || $0.type == "connection" },
                "\(file): added \(added)")
        for a in original {
            guard let b = written.first(where: { $0.path == a.path }) else { continue }
            Self.expectSameFields(a, b, file)
        }
    }

    /// `b` has `a`'s fields, and maybe fallbacks USDA spells out and Crate supplies.
    static func expectSameFields(_ a: Spec, _ b: Spec, _ file: String) {
        let fallbacks = ["custom": "false", "variability": "varying", "specifier": "over"]
        let added = b.fields.filter { a.fields[$0.key] == nil }
        #expect(added.allSatisfy { fallbacks[$0.key] == $0.value || ($0.key == "variability" && a.type == "relationship") },
                "\(file) \(a.path): added \(added)")
        #expect(b.fields.filter { a.fields[$0.key] != nil } == a.fields, "\(file) \(a.path): \(b.fields) vs \(a.fields)")
    }

    /// Half-precision values read, write as USDA and Crate, and interpolate alike where Swift has `Float16` and
    /// where it hasn't: rounded to nearest, ties to even, as `Float16(_:)` rounds.
    @Test func keepsHalfPrecisionValues() throws {
        let layer = try USDLayer(displayName: "Halves")
        try layer.importContents(from: """
            #usda 1.0

            def "P"
            {
                half h = 0.1
                half tiny = 1e-7
                half big = 65519
                half2 w = (0.333, -0.0001)
                half3 v = (1, 2.5, 65504)
                half4 x = (2049, 2051, -0, 6e-8)
                quath q = (1, 0, 0.5, 0)
                half[] list = [0.1, 4097]
                half3[] points = [(1, 2, 3), (0.1, 0.2, 0.3)]
                half a0 = 0
                half a1 = 1
                half3 b0 = (0, 0, 0)
                half3 b1 = (1, 2, 3)
                quath c0 = (1, 0, 0, 0)
                quath c1 = (0, 1, 0, 0)
            }
            """)
        let crate = try USDLayer(displayName: "Crate")
        try SdfCrateReader.read(try SdfCrateWriter.write(layer.data), into: crate.data)
        let text = try USDLayer(displayName: "Text")
        let written = SdfTextWriter.write(layer.data)
        try text.importContents(from: written)
        func defaults(_ layer: USDLayer) -> [String: String] {
            Dictionary(uniqueKeysWithValues: Self.observed(layer).compactMap { spec in
                spec.fields["default"].map { (String(spec.path.split(separator: ".").last!), $0) }
            })
        }
        let expected = [
            "h": "0.0999755859375", "tiny": "1.1920928955078125e-07", "big": "65504.0",
            "w": "(0.3330078125, -0.00010001659393310547)", "v": "(1.0, 2.5, 65504.0)",
            // Ties go to the even pattern.
            "x": "(2048.0, 2052.0, -0.0, 5.960464477539063e-08)", "q": "(1.0, 0.0, 0.5, 0.0)",
            "list": "[0.0999755859375, 4096.0]", "points": "[(1.0, 2.0, 3.0), (0.0999755859375, 0.199951171875, 0.300048828125)]",
            "a0": "0.0", "a1": "1.0", "b0": "(0.0, 0.0, 0.0)", "b1": "(1.0, 2.0, 3.0)",
            "c0": "(1.0, 0.0, 0.0, 0.0)", "c1": "(0.0, 1.0, 0.0, 0.0)",
        ]
        #expect(defaults(layer) == expected)
        #expect(defaults(crate) == expected)
        #expect(defaults(text) == expected)
        // A lone half and a quaternion write their doubles; vectors write the shortest digits that read back.
        for line in ["half h = 0.0999755859375", "half2 w = (0.333, -0.0001)", "half4 x = (2048, 2052, -0, 6e-08)",
                     "quath q = (1, 0, 0.5, 0)", "half[] list = [0.0999755859375, 4096]", "half3[] points = [(1, 2, 3), (0.1, 0.2, 0.3)]"] {
            #expect(written.contains("    " + line + "\n"), "\(line)")
        }

        func value(_ name: String) throws -> USDValue._Stored {
            try #require(layer.field(at: USDLayer.Path("/P." + name), name: "default")?.stored)
        }
        for (a, b, interpolated) in [("a0", "a1", "0.300048828125"), ("b0", "b1", "(0.300048828125, 0.60009765625, 0.89990234375)"),
                                     ("c0", "c1", "(0.89111328125, 0.4541015625, 0.0, 0.0)")] {
            let result = try #require(UsdValueResolution.lerp(try value(a), try value(b), 0.3))
            #expect(Self.canon(result) == interpolated, "\(a) to \(b)")
        }
    }

    /// Layers save `.usdc` as Crate and `.usda` as USDA; `.usd` as Crate, unless it's the layer's own file read as USDA.
    @Test func savesInTheFormatTheExtensionNames() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SdfReadingTests-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        func file(_ name: String) -> URL { directory.appendingPathComponent(name) }
        func magic(_ name: String) throws -> String { String(decoding: try Data(contentsOf: file(name)).prefix(8), as: UTF8.self) }

        let layer = try Self.load("Tests/SceneUSDKitTests/Fixtures/sdf/layer.usda")
        for name in ["a.usdc", "a.usd", "a.usda"] { try layer.export(to: file(name)) }
        #expect(try magic("a.usdc") == "PXR-USDC" && magic("a.usd") == "PXR-USDC" && magic("a.usda") == "#usda 1.")
        let reopened = try USDLayer.open(file("a.usdc").path)
        #expect(Set(Self.observed(layer).map(\.path)).isSubset(of: Self.observed(reopened).map(\.path)))

        try Data("#usda 1.0\n".utf8).write(to: file("text.usd"))
        let text = try USDLayer.open(file("text.usd").path)
        try text.save()
        #expect(try magic("text.usd") == "#usda 1.")
        _ = try USDLayer.open(file("new.usd").path, options: .createNew)
        #expect(try magic("new.usd") == "PXR-USDC")
    }

    /// A package reads as its first file's layer, which must be one; as in OpenUSD, a layer can't be written as one.
    @Test func readsPackagesButDoesNotWriteThem() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SdfReadingTests-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        func file(_ name: String) -> URL { directory.appendingPathComponent(name) }

        let package = file("package.usdz")
        try FileManager.default.copyItem(at: Self.root.appendingPathComponent("Tests/SceneUSDKitTests/Fixtures/sdf/package.usdz"), to: package)
        let layer = try USDLayer.open(package.path)
        #expect(layer.specType(at: "/V") == .prim)
        #expect { try layer.save() } throws: {
            ($0 as? USDLayerError)?.errorDescription == "Cannot save @\(package.path)@: writing package usdz layer is not allowed through this API."
        }
        #expect(throws: USDLayerError.self) { try layer.export(to: file("copy.usdz")) }
        #expect(throws: USDLayerError.self) { try USDLayer.open(file("new.usdz").path, options: .createNew) }
        #expect(!FileManager.default.fileExists(atPath: file("copy.usdz").path) && !FileManager.default.fileExists(atPath: file("new.usdz").path))
        try layer.export(to: file("unpacked.usda"))
        #expect(try USDLayer.open(file("unpacked.usda").path).specType(at: "/V{look=red}Inside") == .prim)

        let textureFirst = try USDZArchive(entries: [.init(path: "pixel.png", data: [0x89, 0x50]), .init(path: "root.usda", data: Array("#usda 1.0\n".utf8))])
        try Data(textureFirst.encoded()).write(to: file("texture-first.usdz"))
        #expect(throws: USDLayerError.self) { try USDLayer.open(file("texture-first.usdz").path) }
    }

    // MARK: Canonical text, as generate-sdf-reference.py's `canon` makes it

    static func canon(_ value: USDValue?) -> String {
        guard let stored = value?.stored else { return "nil" }
        if let samples = value?.timeSampleMap {
            return "{" + samples.keys.sorted().map { "\($0): " + canon(samples[$0]) }.joined(separator: ", ") + "}"
        }
        return canon(stored)
    }

    static func canon(_ stored: USDValue._Stored) -> String {
        if stored.typeName == "SdfValueBlock" { return "None" }
        if let elements = stored.value.base as? [USDValue._Stored] { return "[" + elements.map(canon).joined(separator: ", ") + "]" }
        let value = stored.value.base
        func list(_ items: [String]) -> String { "[" + items.joined(separator: ", ") + "]" }
        func edits<T>(_ operation: USDLayer.ListOperation<T>, _ item: (T) -> String) -> String {
            if operation.isExplicit { return "explicit" + list(operation.items(for: .explicit).map(item)) }
            return [("delete", USDLayer.ListOperationType.deleted), ("prepend", .prepended), ("append", .appended)]
                .filter { !operation.items(for: $0.1).isEmpty }
                .map { $0.0 + list(operation.items(for: $0.1).map(item)) }.joined(separator: " ")
        }
        func arc(_ asset: String?, _ prim: USDLayer.Path?, _ offset: USDLayer.TimeOffset) -> String {
            (asset.map { "@" + $0 + "@" } ?? "") + (prim.map { $0.text.isEmpty ? "" : "<" + $0.text + ">" } ?? "")
                + (offset.isIdentity ? "" : "(\(offset.offset), \(offset.scale))")
        }
        switch value {
        case let v as Bool: return v ? "true" : "false"
        case let v as Int32: return "\(v)"
        case let v as UInt32: return "\(v)"
        case let v as Int64: return "\(v)"
        case let v as UInt64: return "\(v)"
        case let v as UInt8: return "\(v)"
        #if (os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64)
        case let v as _USDHalves: return v.isScalar ? "\(v.values[0])" : "(" + v.values.map { "\($0)" }.joined(separator: ", ") + ")"
        #else
        case let v as Float16: return "\(Double(v))"
        #endif
        case let v as Float: return "\(Double(v))"
        case let v as Double: return "\(v)"
        case let v as String: return v
        case let v as USDToken: return v.string
        case let v as USDLayer.AssetPath: return "@" + v.authoredPath + "@"
        case let v as USDLayer.Path: return "<" + v.text + ">"
        case let v as USDLayer.TimeCode: return "\(v.value)"
        case let v as USDLayer.TimeOffset: return "(\(v.offset), \(v.scale))"
        case let v as USDPrim.Specifier: return "\(v)"
        case let v as USDPrim.Property.Variability: return "\(v)"
        case let v as USDLayer.Permission: return "\(v)"
        case let v as [USDToken]: return list(v.map(\.string))
        case let v as [String]: return list(v)
        case let v as [USDLayer.TimeOffset]: return list(v.map { "(\($0.offset), \($0.scale))" })
        case let v as [String: String]: return "{" + v.keys.sorted().map { $0 + ": " + v[$0]! }.joined(separator: ", ") + "}"
        case let v as _Dictionary: return "{" + v.entries.keys.sorted().map { $0 + ": " + canon(v.entries[$0]) }.joined(separator: ", ") + "}"
        case let v as USDLayer.ListOperation<USDToken>: return edits(v) { $0.string }
        case let v as USDLayer.ListOperation<String>: return edits(v) { $0 }
        case let v as USDLayer.ListOperation<USDLayer.Path>: return edits(v) { "<" + $0.text + ">" }
        case let v as USDLayer.ListOperation<USDPrim.Reference>: return edits(v) { arc($0.assetPath, $0.primPath, $0.layerOffset) }
        case let v as USDLayer.ListOperation<USDPrim.Payload>: return edits(v) { arc($0.assetPath, $0.primPath, $0.layerOffset) }
        case let v as USDValue.Quatf: return "(" + [v.real, v.imaginary.x, v.imaginary.y, v.imaginary.z].map { "\(Double($0))" }.joined(separator: ", ") + ")"
        case let v as USDValue.Quatd: return "(" + [v.real, v.imaginary.x, v.imaginary.y, v.imaginary.z].map { "\($0)" }.joined(separator: ", ") + ")"
        #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
        case let v as USDValue.Quath: return "(" + [v.real, v.imaginary.x, v.imaginary.y, v.imaginary.z].map { "\(Double($0))" }.joined(separator: ", ") + ")"
        #endif
        default: break
        }
        // Vectors and matrices: their components, as doubles.
        func floats<V: SIMD>(_ storage: V, _ count: Int) -> [String] where V.Scalar: BinaryFloatingPoint {
            (0..<count).map { "\(Double(storage[$0]))" }
        }
        func tuple(_ items: [String]) -> String { "(" + items.joined(separator: ", ") + ")" }
        func matrix(_ items: [String], _ size: Int) -> String {
            tuple((0..<size).map { row in tuple(Array(items[(row * size)..<(row * size + size)])) })
        }
        switch value {
        case let v as USDValue.Vec2d: return tuple(floats(v._storage, 2))
        case let v as USDValue.Vec2f: return tuple(floats(v._storage, 2))
        #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
        case let v as USDValue.Vec2h: return tuple(floats(v._storage, 2))
        #endif
        case let v as USDValue.Vec2i: return tuple((0..<2).map { "\(v._storage[$0])" })
        case let v as USDValue.Vec3d: return tuple(floats(v._storage, 3))
        case let v as USDValue.Vec3f: return tuple(floats(v._storage, 3))
        #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
        case let v as USDValue.Vec3h: return tuple(floats(v._storage, 3))
        #endif
        case let v as USDValue.Vec3i: return tuple((0..<3).map { "\(v._storage[$0])" })
        case let v as USDValue.Vec4d: return tuple(floats(v._storage, 4))
        case let v as USDValue.Vec4f: return tuple(floats(v._storage, 4))
        #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
        case let v as USDValue.Vec4h: return tuple(floats(v._storage, 4))
        #endif
        case let v as USDValue.Vec4i: return tuple((0..<4).map { "\(v._storage[$0])" })
        case let v as USDValue.Matrix2d: return matrix(floats(v._storage, 4), 2)
        case let v as USDValue.Matrix2f: return matrix(floats(v._storage, 4), 2)
        case let v as USDValue.Matrix3d: return matrix(floats(v._storage, 9), 3)
        case let v as USDValue.Matrix3f: return matrix(floats(v._storage, 9), 3)
        case let v as USDValue.Matrix4d: return matrix(floats(v._storage, 16), 4)
        case let v as USDValue.Matrix4f: return matrix(floats(v._storage, 16), 4)
        default: break
        }
        return "\(value)"
    }
}
