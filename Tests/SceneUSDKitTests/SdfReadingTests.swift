import Foundation
#if canImport(System)
import System
#endif
@testable import SceneUSDKit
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
        let fallbacks = ["custom": "false", "variability": "varying", "specifier": "over"]
        for var a in original {
            if implicit.contains(a.path) {
                a.fields["targetChildren"] = nil
                a.fields["connectionChildren"] = nil
            }
            guard let b = written.first(where: { $0.path == a.path }) else { continue }
            let added = b.fields.filter { a.fields[$0.key] == nil }
            #expect(added.allSatisfy { fallbacks[$0.key] == $0.value || ($0.key == "variability" && a.type == "relationship") },
                    "\(file) \(a.path): added \(added)")
            #expect(b.fields.filter { a.fields[$0.key] != nil } == a.fields, "\(file) \(a.path): \(b.fields) vs \(a.fields)")
        }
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
        case let v as Float16: return "\(Double(v))"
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
        case let v as USDValue.Quath: return "(" + [v.real, v.imaginary.x, v.imaginary.y, v.imaginary.z].map { "\(Double($0))" }.joined(separator: ", ") + ")"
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
        case let v as USDValue.Vec2h: return tuple(floats(v._storage, 2))
        case let v as USDValue.Vec2i: return tuple((0..<2).map { "\(v._storage[$0])" })
        case let v as USDValue.Vec3d: return tuple(floats(v._storage, 3))
        case let v as USDValue.Vec3f: return tuple(floats(v._storage, 3))
        case let v as USDValue.Vec3h: return tuple(floats(v._storage, 3))
        case let v as USDValue.Vec3i: return tuple((0..<3).map { "\(v._storage[$0])" })
        case let v as USDValue.Vec4d: return tuple(floats(v._storage, 4))
        case let v as USDValue.Vec4f: return tuple(floats(v._storage, 4))
        case let v as USDValue.Vec4h: return tuple(floats(v._storage, 4))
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
