#if (os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64)
import SceneCore
#endif
import SceneUSD

/// Writes a layer's specs and fields as a Crate (`.usdc`) file, as OpenUSD 26.11 writes one: version 0.8.0 (0.9.0
/// when a value is a time code), the values before the tokens, strings, fields, field sets, paths and specs tables,
/// and the table of contents last.
///
/// Layout reference: OpenUSD v26.11 crateFile.{h,cpp}, crateDataTypes.h and crateValueInliners.h; SceneUSD's
/// `USDCFile`, `USDCSpecTables` and `USDCValueReader` read it back.
enum SdfCrateWriter {
    static func write(_ data: SdfLayerData) throws -> [UInt8] {
        var writer = CrateWriter()
        try writer.write(data)
        return writer.finish()
    }
}

private struct CrateWriter {
    /// The file so far; the 88-byte bootstrap is filled in last.
    private var out = [UInt8](repeating: 0, count: 88)
    private var minorVersion: UInt8 = 8

    private var tokens: [String] = []
    private var tokenIndices: [String: UInt32] = [:]
    /// Each string's token.
    private var strings: [UInt32] = []
    private var stringIndices: [String: UInt32] = [:]
    /// Paths by index; the empty path, which the path tree doesn't hold, has a slot of its own.
    private var paths: [String] = []
    private var pathIndices: [String: UInt32] = [:]
    private var emptyPathIndex: UInt32?
    private var fields: [(token: UInt32, representation: UInt64)] = []
    private var fieldIndices: [FieldKey: UInt32] = [:]
    private var fieldSets: [UInt32] = []
    private var specs: [(path: UInt32, fieldSet: UInt32, type: UInt32)] = []

    private struct FieldKey: Hashable {
        var token: UInt32
        var representation: UInt64
    }

    init() {
        // Token 0 names no property, so a property element (a negated token index) is never 0.
        _ = token("")
    }

    // MARK: Specs

    mutating func write(_ data: SdfLayerData) throws {
        for key in data.specs.keys.sorted() {
            let spec = data.specs[key]!
            // Crate keeps neither target and connection specs nor the lists of them: readers make them from the
            // `targetPaths` and `connectionPaths` lists.
            if (spec.type == .relationshipTarget || spec.type == .connection) && spec.fields.isEmpty { continue }
            let pathIndex = try path(key)
            var set: [UInt32] = []
            for field in spec.fields where field.name != "targetChildren" && field.name != "connectionChildren" {
                let representation = try pack(field.value, field: field.name)
                let key = FieldKey(token: token(field.name), representation: representation)
                if let index = fieldIndices[key] {
                    set.append(index)
                } else {
                    let index = UInt32(fields.count)
                    fields.append((key.token, representation))
                    fieldIndices[key] = index
                    set.append(index)
                }
            }
            let start = UInt32(fieldSets.count)
            fieldSets += set + [UInt32.max]
            specs.append((pathIndex, start, Self.specType(spec.type)))
        }
    }

    /// `SdfSpecType`'s values.
    private static func specType(_ type: USDLayer.SpecType) -> UInt32 {
        switch type {
        case .attribute: 1
        case .connection: 2
        case .prim: 6
        case .pseudoRoot: 7
        case .relationship: 8
        case .relationshipTarget: 9
        case .variant: 10
        case .variantSet: 11
        default: 0
        }
    }

    // MARK: Tables

    private mutating func token(_ text: String) -> UInt32 {
        if let index = tokenIndices[text] { return index }
        let index = UInt32(tokens.count)
        tokens.append(text)
        tokenIndices[text] = index
        return index
    }

    private mutating func string(_ text: String) -> UInt32 {
        if let index = stringIndices[text] { return index }
        let index = UInt32(strings.count)
        strings.append(token(text))
        stringIndices[text] = index
        return index
    }

    /// A path's index, with its ancestors' before it.
    private mutating func path(_ text: String) throws -> UInt32 {
        if text.isEmpty {
            // A slot of the path table the tree leaves out, which readers take as the empty path.
            if let emptyPathIndex { return emptyPathIndex }
            let index = UInt32(paths.count)
            paths.append("")
            emptyPathIndex = index
            return index
        }
        if let index = pathIndices[text] { return index }
        guard text.hasPrefix("/") else { throw USDLayerError(errorDescription: "Crate can't hold the relative path <\(text)>") }
        if let parent = USDLayer.Path(unchecked: text).parent { _ = try path(parent.text) }
        let index = UInt32(paths.count)
        paths.append(text)
        pathIndices[text] = index
        return index
    }

    // MARK: Values

    private static let inlined: UInt64 = 1 << 62
    private static let array: UInt64 = 1 << 63

    private static func representation(_ type: Int, _ payload: UInt64, inline: Bool = false, array: Bool = false) -> UInt64 {
        UInt64(type) << 48 | payload | (inline ? Self.inlined : 0) | (array ? Self.array : 0)
    }

    /// A field's value representation, writing the value's data first when it isn't inlined.
    private mutating func pack(_ value: USDValue, field: String) throws -> UInt64 {
        switch field {
        case "subLayers":
            return try outOfLine(50) { writer in
                let items = value.stringList ?? []
                writer.append(UInt64(items.count))
                for item in items { writer.append(writer.string(item)) }
            }
        case "subLayerOffsets":
            return try outOfLine(49) { writer in
                let offsets = value.offsetList ?? []
                writer.append(UInt64(offsets.count))
                for offset in offsets { writer.append(offset.offset); writer.append(offset.scale) }
            }
        case "variantSelection":
            return try outOfLine(45) { writer in
                let selections = value.variantSelectionValue ?? [:]
                writer.append(UInt64(selections.count))
                for key in selections.keys.sorted() {
                    writer.append(writer.string(key))
                    writer.append(writer.string(selections[key]!))
                }
            }
        case "relocates":
            guard let map = value.relocatesValue else { break }
            return try outOfLine(58) { writer in
                writer.append(UInt64(map.count))
                for source in map.keys.sorted(by: { $0.text < $1.text }) {
                    writer.append(try writer.path(source.text))
                    writer.append(try writer.path(map[source]!.text))
                }
            }
        case "timeSamples":
            guard let samples = value.timeSampleMap else { break }
            let times = samples.keys.sorted()
            let start = out.count
            try recursive { writer in
                try writer.outOfLine(48) { writer in
                    writer.append(UInt64(times.count))
                    for time in times { writer.append(time) }
                }
            }
            let valuesStart = out.count
            append(Int64(0))
            var representations: [UInt64] = []
            for time in times { representations.append(try pack(samples[time]!, field: "")) }
            patchForwardOffset(at: valuesStart)
            append(UInt64(representations.count))
            for representation in representations { append(representation) }
            return Self.representation(46, UInt64(start))
        default:
            break
        }
        if let names = value.tokenList {
            return try outOfLine(41) { writer in
                writer.append(UInt64(names.count))
                for name in names { writer.append(writer.token(name.string)) }
            }
        }
        if let representation = try listOperation(value) { return representation }
        guard let stored = value.stored else { throw USDLayerError(errorDescription: "Crate can't hold an empty value") }
        return try pack(stored)
    }

    /// A value of a USD type.
    private mutating func pack(_ stored: USDValue._Stored) throws -> UInt64 {
        if stored.typeName == "SdfValueBlock" { return Self.representation(51, 0, inline: true) }
        if let count = stored.count {
            let elements = stored.value.base as? [USDValue._Stored] ?? []
            let elementName = stored.typeName.hasPrefix("VtArray<") ? String(stored.typeName.dropFirst(8).dropLast()) : ""
            guard let type = Self.typeCode(elementName) else {
                throw USDLayerError(errorDescription: "Crate can't hold an array of \(elementName)")
            }
            if count == 0 { return Self.representation(type, 0, array: true) }
            let start = out.count
            append(UInt64(elements.count))
            for element in elements { try appendElement(element, type: type) }
            return Self.representation(type, UInt64(start), array: true)
        }
        if let entries = (stored.value.base as? _Dictionary)?.entries {
            if entries.isEmpty { return Self.representation(31, 0, inline: true) }
            return try outOfLine(31) { writer in try writer.appendDictionary(entries) }
        }
        switch stored.value.base {
        case let value as Bool: return Self.representation(1, value ? 1 : 0, inline: true)
        case let value as UInt8: return Self.representation(2, UInt64(value), inline: true)
        case let value as Int32: return Self.representation(3, UInt64(UInt32(bitPattern: value)), inline: true)
        case let value as UInt32: return Self.representation(4, UInt64(value), inline: true)
        case let value as Int64:
            if let small = Int32(exactly: value) { return Self.representation(5, UInt64(UInt32(bitPattern: small)), inline: true) }
            return try outOfLine(5) { $0.append(value) }
        case let value as UInt64:
            if let small = UInt32(exactly: value) { return Self.representation(6, UInt64(small), inline: true) }
            return try outOfLine(6) { $0.append(value) }
        #if (os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64)
        case let value as _USDHalves where value.isScalar: return Self.representation(7, UInt64(value.bits[0]), inline: true)
        #else
        case let value as Float16: return Self.representation(7, UInt64(value.bitPattern), inline: true)
        #endif
        case let value as Float: return Self.representation(8, UInt64(value.bitPattern), inline: true)
        case let value as Double: return try double(value, type: 9)
        case let value as USDLayer.TimeCode:
            // Crate 0.9's time codes are never inlined.
            minorVersion = max(minorVersion, 9)
            return try outOfLine(56) { $0.append(value.value) }
        case let value as String: return Self.representation(10, UInt64(string(value)), inline: true)
        case let value as USDToken: return Self.representation(11, UInt64(token(value.string)), inline: true)
        case let value as USDLayer.AssetPath: return Self.representation(12, UInt64(token(value.authoredPath)), inline: true)
        case let value as USDPrim.Specifier:
            return Self.representation(42, value == .def ? 0 : value == .over ? 1 : 2, inline: true)
        case let value as USDLayer.Permission: return Self.representation(43, value == .public ? 0 : 1, inline: true)
        case let value as USDPrim.Property.Variability: return Self.representation(44, value == .varying ? 0 : 1, inline: true)
        default:
            break
        }
        guard let (type, scalar, values) = Self.components(stored.value.base) else {
            throw USDLayerError(errorDescription: "Crate can't hold a value of type \(stored.typeName)")
        }
        return try outOfLine(type) { writer in for value in values { writer.append(value, as: scalar) } }
    }

    /// A double, inlined as a float when a float holds it exactly.
    private mutating func double(_ value: Double, type: Int) throws -> UInt64 {
        let narrow = Float(value)
        if Double(narrow) == value { return Self.representation(type, UInt64(narrow.bitPattern), inline: true) }
        return try outOfLine(type) { $0.append(value) }
    }

    /// An array element, as Crate lays array elements out.
    private mutating func appendElement(_ element: USDValue._Stored, type: Int) throws {
        switch element.value.base {
        case let value as Bool: out.append(value ? 1 : 0)
        case let value as UInt8: out.append(value)
        case let value as Int32: append(value)
        case let value as UInt32: append(value)
        case let value as Int64: append(value)
        case let value as UInt64: append(value)
        #if (os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64)
        case let value as _USDHalves where value.isScalar: append(value.bits[0])
        #else
        case let value as Float16: append(value.bitPattern)
        #endif
        case let value as Float: append(value.bitPattern)
        case let value as Double: append(value)
        case let value as USDLayer.TimeCode: append(value.value)
        case let value as String: append(string(value))
        case let value as USDToken: append(token(value.string))
        // An asset path array's elements index the string table, where a lone asset path is a token.
        case let value as USDLayer.AssetPath: append(string(value.authoredPath))
        default:
            guard let (_, scalar, values) = Self.components(element.value.base) else {
                throw USDLayerError(errorDescription: "Crate can't hold an array element of type \(element.typeName)")
            }
            for value in values { append(value, as: scalar) }
        }
    }

    private enum Scalar { case double, float, half, int }

    /// A vector's, matrix's or quaternion's Crate type and components, in the order Crate stores them.
    private static func components(_ value: Any) -> (Int, Scalar, [Double])? {
        func values<S: SIMD>(_ storage: S, _ convert: (S.Scalar) -> Double) -> [Double] { storage.indices.map { convert(storage[$0]) } }
        func quaternion(_ parts: [Double]) -> [Double] { [parts[1], parts[2], parts[3], parts[0]] }
        switch value {
        case let v as USDValue.Vec2d: return (19, .double, values(v._storage) { $0 })
        case let v as USDValue.Vec2f: return (20, .float, values(v._storage) { Double($0) })
        #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
        case let v as USDValue.Vec2h: return (21, .half, values(v._storage) { Double($0) })
        #endif
        case let v as USDValue.Vec2i: return (22, .int, values(v._storage) { Double($0) })
        case let v as USDValue.Vec3d: return (23, .double, values(v._storage) { $0 })
        case let v as USDValue.Vec3f: return (24, .float, values(v._storage) { Double($0) })
        #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
        case let v as USDValue.Vec3h: return (25, .half, values(v._storage) { Double($0) })
        #endif
        case let v as USDValue.Vec3i: return (26, .int, values(v._storage) { Double($0) })
        case let v as USDValue.Vec4d: return (27, .double, values(v._storage) { $0 })
        case let v as USDValue.Vec4f: return (28, .float, values(v._storage) { Double($0) })
        #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
        case let v as USDValue.Vec4h: return (29, .half, values(v._storage) { Double($0) })
        #endif
        case let v as USDValue.Vec4i: return (30, .int, values(v._storage) { Double($0) })
        case let m as USDValue.Matrix2d: return (13, .double, (0..<4).map { m._storage[$0] })
        case let m as USDValue.Matrix3d: return (14, .double, (0..<9).map { m._storage[$0] })
        case let m as USDValue.Matrix4d: return (15, .double, (0..<16).map { m._storage[$0] })
        // GfQuat keeps its imaginary part first.
        case let q as USDValue.Quatd: return (16, .double, quaternion(values(q._storage) { $0 }))
        case let q as USDValue.Quatf: return (17, .float, quaternion(values(q._storage) { Double($0) }))
        #if (os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64)
        case let h as _USDHalves:
            switch h.typeName {
            case "GfVec2h": return (21, .half, h.values)
            case "GfVec3h": return (25, .half, h.values)
            case "GfVec4h": return (29, .half, h.values)
            case "GfQuath": return (18, .half, quaternion(h.values))
            default: return nil
            }
        #else
        case let q as USDValue.Quath: return (18, .half, quaternion(values(q._storage) { Double($0) }))
        #endif
        default: return nil
        }
    }

    /// The Crate type of a C++ type an array can hold.
    private static func typeCode(_ cppName: String) -> Int? {
        let codes: [String: Int] = [
            "bool": 1, "unsigned char": 2, "int": 3, "unsigned int": 4, "long long": 5, "unsigned long long": 6,
            "pxr_half::half": 7, "float": 8, "double": 9, "string": 10, "TfToken": 11, "SdfAssetPath": 12,
            "GfMatrix2d": 13, "GfMatrix3d": 14, "GfMatrix4d": 15, "GfQuatd": 16, "GfQuatf": 17, "GfQuath": 18,
            "GfVec2d": 19, "GfVec2f": 20, "GfVec2h": 21, "GfVec2i": 22, "GfVec3d": 23, "GfVec3f": 24, "GfVec3h": 25,
            "GfVec3i": 26, "GfVec4d": 27, "GfVec4f": 28, "GfVec4h": 29, "GfVec4i": 30, "SdfTimeCode": 56,
        ]
        return codes[cppName]
    }

    /// A dictionary's entries: each key, then its value written as Crate writes a nested value.
    private mutating func appendDictionary(_ entries: [String: USDValue]) throws {
        append(UInt64(entries.count))
        for key in entries.keys.sorted() {
            append(string(key))
            let value = entries[key]!
            try recursive { writer in try writer.pack(value, field: "") }
        }
    }

    /// A nested value as `_RecursiveWrite` lays it out: a forward offset to its representation, its data, then the
    /// representation.
    private mutating func recursive(_ pack: (inout CrateWriter) throws -> UInt64) throws {
        let start = out.count
        append(Int64(0))
        let representation = try pack(&self)
        patchForwardOffset(at: start)
        append(representation)
    }

    private mutating func patchForwardOffset(at start: Int) {
        let forward = UInt64(out.count - start)
        for index in 0..<8 { out[start + index] = UInt8(truncatingIfNeeded: forward >> (index * 8)) }
    }

    /// A value whose data `body` writes, at the offset its representation holds.
    private mutating func outOfLine(_ type: Int, _ body: (inout CrateWriter) throws -> Void) throws -> UInt64 {
        let start = out.count
        try body(&self)
        return Self.representation(type, UInt64(start))
    }

    // MARK: List operations

    private mutating func listOperation(_ value: USDValue) throws -> UInt64? {
        if let operation = value.value(as: USDLayer.ListOperation<USDToken>.self) {
            return try listOperation(32, operation) { writer, item in writer.append(writer.token(item.string)) }
        }
        if let operation = value.value(as: USDLayer.ListOperation<String>.self) {
            return try listOperation(33, operation) { writer, item in writer.append(writer.string(item)) }
        }
        if let operation = value.value(as: USDLayer.ListOperation<USDLayer.Path>.self) {
            return try listOperation(34, operation) { writer, item in writer.append(try writer.path(item.text)) }
        }
        if let operation = value.value(as: USDLayer.ListOperation<USDPrim.Reference>.self) {
            return try listOperation(35, operation) { writer, item in
                try writer.appendArc(item.assetPath, item.primPath, item.layerOffset)
                try writer.appendDictionary(item.customData)
            }
        }
        if let operation = value.value(as: USDLayer.ListOperation<USDPrim.Payload>.self) {
            return try listOperation(55, operation) { writer, item in try writer.appendArc(item.assetPath, item.primPath, item.layerOffset) }
        }
        if let operation = value.value(as: USDLayer.ListOperation<Int32>.self) {
            return try listOperation(36, operation) { writer, item in writer.append(item) }
        }
        if let operation = value.value(as: USDLayer.ListOperation<Int64>.self) {
            return try listOperation(37, operation) { writer, item in writer.append(item) }
        }
        if let operation = value.value(as: USDLayer.ListOperation<UInt32>.self) {
            return try listOperation(38, operation) { writer, item in writer.append(item) }
        }
        if let operation = value.value(as: USDLayer.ListOperation<UInt64>.self) {
            return try listOperation(39, operation) { writer, item in writer.append(item) }
        }
        return nil
    }

    /// A list operation: its header's bits, then its explicit, prepended, appended and deleted items.
    private mutating func listOperation<T>(_ type: Int, _ operation: USDLayer.ListOperation<T>,
                                           _ item: (inout CrateWriter, T) throws -> Void) throws -> UInt64 {
        try outOfLine(type) { writer in
            let lists: [(bit: UInt8, items: [T])] = [
                (0x02, operation.items(for: .explicit)), (0x20, operation.items(for: .prepended)),
                (0x40, operation.items(for: .appended)), (0x08, operation.items(for: .deleted)),
            ]
            var header: UInt8 = operation.isExplicit ? 0x01 : 0
            for list in lists where !list.items.isEmpty { header |= list.bit }
            writer.out.append(header)
            for list in lists where !list.items.isEmpty {
                writer.append(UInt64(list.items.count))
                for element in list.items { try item(&writer, element) }
            }
        }
    }

    /// A reference's or payload's asset path, prim path and layer offset.
    private mutating func appendArc(_ asset: String?, _ prim: USDLayer.Path?, _ offset: USDLayer.TimeOffset) throws {
        append(string(asset ?? ""))
        append(try path(prim?.text ?? ""))
        append(offset.offset)
        append(offset.scale)
    }

    // MARK: Bytes

    private mutating func append<T: FixedWidthInteger>(_ value: T) {
        withUnsafeBytes(of: value.littleEndian) { out.append(contentsOf: $0) }
    }

    private mutating func append(_ value: Double) { append(value.bitPattern) }

    private mutating func append(_ value: Double, as scalar: Scalar) {
        switch scalar {
        case .double: append(value)
        case .float: append(Float(value).bitPattern)
        #if (os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64)
        case .half: append(HalfFloat.bits(from: value))
        #else
        case .half: append(Float16(value).bitPattern)
        #endif
        case .int: append(Int32(value))
        }
    }

    private static func integers(_ values: [UInt32]) -> [UInt8] {
        let coded = USDCIntegerCoding.encode32(values)
        var bytes: [UInt8] = []
        withUnsafeBytes(of: UInt64(coded.count).littleEndian) { bytes.append(contentsOf: $0) }
        return bytes + coded
    }

    // MARK: File

    /// The path tree as Crate encodes it, depth first: each path's index, its last element's token (negated for a
    /// property), and a jump: to its next sibling when it has children too, -1 when it has only children, 0 when it
    /// has only a sibling (the next record), -2 when it has neither.
    private mutating func pathTree() -> (indices: [UInt32], elements: [Int32], jumps: [Int32]) {
        var children: [String: [String]] = [:]
        for path in paths where path != "/" && !path.isEmpty {
            children[USDLayer.Path(unchecked: path).parent?.text ?? "/", default: []].append(path)
        }
        var result: (indices: [UInt32], elements: [Int32], jumps: [Int32]) = ([], [], [])
        func emit(_ path: String, hasSibling: Bool) {
            let position = result.indices.count
            result.indices.append(pathIndices[path]!)
            var element: Int32 = 0
            if path != "/", let last = USDLayer.Path(unchecked: path).elements.last {
                element = last.hasPrefix(".") ? -Int32(token(String(last.dropFirst()))) : Int32(token(last))
            }
            result.elements.append(element)
            result.jumps.append(0)
            let kids = children[path] ?? []
            for (index, kid) in kids.enumerated() { emit(kid, hasSibling: index < kids.count - 1) }
            result.jumps[position] = !kids.isEmpty ? (hasSibling ? Int32(result.indices.count - position) : -1) : (hasSibling ? 0 : -2)
        }
        if pathIndices["/"] != nil { emit("/", hasSibling: false) }
        return result
    }

    mutating func finish() -> [UInt8] {
        let tree = pathTree()
        var sections: [(name: String, start: Int, size: Int)] = []
        func section(_ name: String, _ bytes: [UInt8]) {
            sections.append((name, out.count, bytes.count))
            out += bytes
        }
        func u64(_ value: Int) -> [UInt8] { withUnsafeBytes(of: UInt64(value).littleEndian) { Array($0) } }

        var tokenBytes: [UInt8] = []
        for token in tokens { tokenBytes += Array(token.utf8) + [0] }
        let compressedTokens = USDCCompression.encode(tokenBytes)
        section("TOKENS", u64(tokens.count) + u64(tokenBytes.count) + u64(compressedTokens.count) + compressedTokens)

        var stringBytes = u64(strings.count)
        for index in strings { withUnsafeBytes(of: index.littleEndian) { stringBytes += $0 } }
        section("STRINGS", stringBytes)

        var representations: [UInt8] = []
        for field in fields { withUnsafeBytes(of: field.representation.littleEndian) { representations += $0 } }
        let compressedValues = USDCCompression.encode(representations)
        section("FIELDS", u64(fields.count) + Self.integers(fields.map(\.token)) + u64(compressedValues.count) + compressedValues)

        section("FIELDSETS", u64(fieldSets.count) + Self.integers(fieldSets))

        section("PATHS", u64(paths.count) + u64(tree.indices.count) + Self.integers(tree.indices)
                + Self.integers(tree.elements.map { UInt32(bitPattern: $0) }) + Self.integers(tree.jumps.map { UInt32(bitPattern: $0) }))

        section("SPECS", u64(specs.count) + Self.integers(specs.map(\.path)) + Self.integers(specs.map(\.fieldSet))
                + Self.integers(specs.map(\.type)))

        let tableOfContents = out.count
        out += u64(sections.count)
        for section in sections {
            var name = Array(section.name.utf8)
            name += [UInt8](repeating: 0, count: 16 - name.count)
            out += name + u64(section.start) + u64(section.size)
        }
        let bootstrap = Array("PXR-USDC".utf8) + [0, minorVersion, 0, 0, 0, 0, 0, 0] + u64(tableOfContents)
        out.replaceSubrange(0..<bootstrap.count, with: bootstrap)
        return out
    }
}
