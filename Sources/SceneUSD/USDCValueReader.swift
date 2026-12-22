import SceneCore
import SceneFormats

/// Decodes Crate scalar and array values, token/path vectors and token/path list operations.
/// List operations are applied to an empty weaker list, which is exact for a single standalone layer.
/// Dictionary values remain unsupported.
/// Format reference: OpenUSD v26.11 crateDataTypes.h and crateValueInliners.h.
public struct USDCValueReader: Sendable {
    private let bytes: [UInt8]
    private let file: USDCFile
    private let dataEnd: Int
    private let maximumArrayElements: Int
    private let paths: [String?]

    /// `paths` is the Crate path table (`USDCSpecTables.paths`); it is required to decode path values.
    public init(_ bytes: [UInt8], paths: [String?] = [], maximumArrayElements: Int = 4_000_000) throws(SceneFormatError) {
        self.bytes = bytes
        self.paths = paths
        self.maximumArrayElements = maximumArrayElements
        file = try USDCFile(bytes)
        dataEnd = file.sections.map(\.range.lowerBound).min() ?? 88
    }

    public func decode(_ representation: UInt64) throws(SceneFormatError) -> USDValue {
        try decode(representation, depth: 0)
    }

    /// Dictionaries hold values that may hold dictionaries; a corrupt file can make that cyclic.
    private static let maximumDepth = 32

    private func decode(_ representation: UInt64, depth: Int) throws(SceneFormatError) -> USDValue {
        guard depth <= Self.maximumDepth else { throw .malformed("USDC values nested too deeply", offset: nil) }
        if representation & 0x8000_0000_0000_0000 != 0 { return try decodeArray(representation) }
        guard representation & 0xb000_0000_0000_0000 == 0 else {
            throw .unsupported("USDC array, compressed or array-edit value")
        }
        guard representation & 0x0f00_0000_0000_0000 == 0 else {
            throw .malformed("Reserved USDC value bits", offset: nil)
        }
        let type = Int((representation >> 48) & 255)
        let inline = representation & 0x4000_0000_0000_0000 != 0
        let payload = representation & 0x0000_ffff_ffff_ffff
        guard !inline || payload <= UInt32.max else { throw .malformed("USDC inline payload overflow", offset: nil) }
        let bits = UInt32(truncatingIfNeeded: payload)
        func number(_ value: Double) throws(SceneFormatError) -> USDValue {
            guard value.isFinite else { throw .unsupported("Nonfinite USDC numeric value") }
            return .number(String(value))
        }
        func table(_ values: [String]) throws(SceneFormatError) -> String {
            guard inline, Int(bits) < values.count else { throw .malformed("Invalid USDC string/token index", offset: nil) }
            return values[Int(bits)]
        }
        if type == 10 { return .string(try table(file.strings)) }
        if type == 11 { return .string(try table(file.tokens)) }
        if type == 12 { return .asset(try table(file.tokens)) }
        if type == 51 {
            guard inline, bits == 0 else { throw .malformed("Invalid USDC value block", offset: nil) }
            return .blocked
        }
        if [1,2,3,4,7,8,42,43,44].contains(type), !inline {
            throw .malformed("USDC scalar must be inline", offset: nil)
        }
        var reader: USDCBinaryReader
        if inline {
            reader = USDCBinaryReader(bytes: [UInt8]()[...])
        } else {
            guard let offset = Int(exactly: payload), offset >= 88, offset < dataEnd else {
                throw .malformed("USDC value offset outside data region", offset: nil)
            }
            reader = USDCBinaryReader(bytes: bytes[offset..<dataEnd])
        }
        switch type {
        case 31:
            if inline {
                guard bits == 0 else { throw .malformed("Invalid inline USDC dictionary", offset: nil) }
                return .dictionary([:])
            }
            return try decodeDictionary(reader: &reader, depth: depth)
        case 45:
            guard !inline else { throw .malformed("USDC variant selection cannot be inline", offset: nil) }
            // A map from variant set name to selection, both strings.
            let count = try reader.count64()
            guard count <= maximumArrayElements, count <= reader.remaining / 8 else {
                throw .malformed("USDC variant selection exceeds limits", offset: reader.offset)
            }
            var selections: [String: USDTypedValue] = [:]
            for _ in 0..<count {
                let key = Int(try reader.uint32()), value = Int(try reader.uint32())
                guard file.strings.indices.contains(key), file.strings.indices.contains(value),
                      selections.updateValue(USDTypedValue(typeName: "string", value: .string(file.strings[value])),
                                             forKey: file.strings[key]) == nil else {
                    throw .malformed("Invalid USDC variant selection", offset: nil)
                }
            }
            return .dictionary(selections)
        case 32, 33, 34, 35, 40, 41, 47, 49, 50, 55:
            guard !inline else { throw .malformed("USDC vector or list operation cannot be inline", offset: nil) }
            return try decodeIndexed(type: type, reader: &reader, depth: depth)
        case 48:
            // A vector of doubles, as time sample times are.
            guard !inline else { throw .malformed("USDC double vector cannot be inline", offset: nil) }
            let count = try reader.count64()
            guard count <= maximumArrayElements, count <= reader.remaining / 8 else {
                throw .malformed("USDC double vector exceeds limits", offset: reader.offset)
            }
            var values: [USDValue] = []
            for _ in 0..<count { values.append(try number(Double(bitPattern: try reader.uint64()))) }
            return .array(values)
        case 58:
            // Relocates: source and target path pairs.
            guard !inline else { throw .malformed("USDC relocates cannot be inline", offset: nil) }
            let count = try reader.count64()
            guard count <= maximumArrayElements, count <= reader.remaining / 8 else {
                throw .malformed("USDC relocates exceed limits", offset: reader.offset)
            }
            var pairs: [USDValue] = []
            for _ in 0..<count {
                let source = Int(try reader.uint32()), target = Int(try reader.uint32())
                guard paths.indices.contains(source), paths.indices.contains(target),
                      let sourcePath = paths[source], let targetPath = paths[target] else {
                    throw .malformed("Invalid USDC relocates path index", offset: nil)
                }
                pairs.append(.tuple([.path(sourcePath), .path(targetPath)]))
            }
            return .array(pairs)
        case 1:
            guard bits <= 1 else { throw .malformed("Invalid USDC boolean", offset: nil) }
            return .boolean(bits == 1)
        case 2:
            guard bits <= 255 else { throw .malformed("Invalid USDC byte", offset: nil) }
            return .number(String(bits))
        case 3: return .number(String(Int32(bitPattern: bits)))
        case 4: return .number(String(bits))
        case 5: return .number(String(inline ? Int64(Int32(bitPattern: bits)) : Int64(bitPattern: try reader.uint64())))
        case 6: return .number(String(inline ? UInt64(bits) : try reader.uint64()))
        case 7:
            guard bits <= UInt16.max else { throw .malformed("Invalid USDC half", offset: nil) }
            return try number(Double(HalfFloat.float(fromBits: UInt16(bits))))
        case 8: return try number(Double(Float(bitPattern: bits)))
        // A double, or (Crate 0.9) a time code.
        case 9, 56: return try number(inline ? Double(Float(bitPattern: bits)) : Double(bitPattern: reader.uint64()))
        case 13...15:
            let dimension = type - 11
            var rows: [USDValue] = []
            for row in 0..<dimension {
                var values: [USDValue] = []
                for column in 0..<dimension {
                    if inline {
                        let diagonal = Int8(bitPattern: UInt8(truncatingIfNeeded: bits >> (row * 8)))
                        values.append(.number(String(row == column ? Int(diagonal) : 0)))
                    } else {
                        values.append(try number(Double(bitPattern: reader.uint64())))
                    }
                }
                rows.append(.tuple(values))
            }
            return .tuple(rows)
        case 16...18:
            guard !inline else { throw .malformed("USDC quaternion cannot be inline", offset: nil) }
            var components: [USDValue] = []
            for _ in 0..<4 {
                switch type {
                case 16: components.append(try number(Double(bitPattern: reader.uint64())))
                case 17: components.append(try number(Double(Float(bitPattern: reader.uint32()))))
                default: components.append(try number(Double(HalfFloat.float(fromBits: reader.uint16()))))
                }
            }
            // Crate stores the imaginary vector first; USD syntax puts the real part first.
            return .tuple([components[3], components[0], components[1], components[2]])
        case 19...30:
            let dimensions = (type - 19) / 4 + 2
            let scalar = (type - 19) % 4
            var components: [USDValue] = []
            for index in 0..<dimensions {
                if inline {
                    components.append(.number(String(Int8(bitPattern: UInt8(truncatingIfNeeded: bits >> (index * 8))))))
                } else {
                    switch scalar {
                    case 0: components.append(try number(Double(bitPattern: reader.uint64())))
                    case 1: components.append(try number(Double(Float(bitPattern: reader.uint32()))))
                    case 2: components.append(try number(Double(HalfFloat.float(fromBits: reader.uint16()))))
                    default: components.append(.number(String(Int32(bitPattern: try reader.uint32()))))
                    }
                }
            }
            return .tuple(components)
        case 42:
            guard bits < 3 else { throw .malformed("Invalid USDC specifier", offset: nil) }
            return .string(["def", "over", "class"][Int(bits)])
        case 43:
            guard bits < 2 else { throw .malformed("Invalid USDC permission", offset: nil) }
            return .string(bits == 0 ? "public" : "private")
        case 44:
            guard bits < 3 else { throw .malformed("Invalid USDC variability", offset: nil) }
            return .string(bits == 0 ? "varying" : "uniform")
        default: throw .unsupported("USDC scalar type \(type)")
        }
    }
    /// The USDA type name of a value stored in a dictionary, from its Crate type code and array flag.
    private static func typeName(of representation: UInt64) throws(SceneFormatError) -> String {
        let type = Int((representation >> 48) & 255)
        let base: String
        switch type {
        case 1: base = "bool"
        case 2: base = "uchar"
        case 3: base = "int"
        case 4: base = "uint"
        case 5: base = "int64"
        case 6: base = "uint64"
        case 7: base = "half"
        case 8: base = "float"
        case 9: base = "double"
        case 10: base = "string"
        case 11: base = "token"
        case 12: base = "asset"
        case 13: base = "matrix2d"
        case 14: base = "matrix3d"
        case 15: base = "matrix4d"
        case 16: base = "quatd"
        case 17: base = "quatf"
        case 18: base = "quath"
        case 19...30:
            base = ["double", "float", "half", "int"][(type - 19) % 4] + String((type - 19) / 4 + 2)
        case 31: base = "dictionary"
        case 56: base = "timecode"
        default: throw .unsupported("USDC dictionary value type \(type)")
        }
        return representation & 0x8000_0000_0000_0000 != 0 ? base + "[]" : base
    }

    /// A dictionary is a count, then per entry a string key, a forward offset to the value's representation
    /// (the value's own data lies between them), and the entries continue after that representation.
    private func decodeDictionary(reader: inout USDCBinaryReader, depth: Int) throws(SceneFormatError) -> USDValue {
        let count = try reader.count64()
        guard count <= maximumArrayElements, count <= reader.remaining / 12 else {
            throw .malformed("USDC dictionary exceeds limits", offset: reader.offset)
        }
        var result: [String: USDTypedValue] = [:]
        for _ in 0..<count {
            let key = Int(try reader.uint32())
            guard file.strings.indices.contains(key) else { throw .malformed("Invalid USDC dictionary key", offset: nil) }
            let start = reader.offset
            let forward = Int(Int64(bitPattern: try reader.uint64()))
            // The representation follows its data, so the offset only moves forward.
            guard forward >= 8 else { throw .malformed("Invalid USDC dictionary value offset", offset: start) }
            _ = try reader.read(forward - 8)
            let representation = try reader.uint64()
            let entry = USDTypedValue(typeName: try Self.typeName(of: representation),
                                      value: try decode(representation, depth: depth + 1))
            guard result.updateValue(entry, forKey: file.strings[key]) == nil else {
                throw .malformed("Duplicate USDC dictionary key", offset: nil)
            }
        }
        return .dictionary(result)
    }

    /// Token (32/41), string (33/50), path (34/40), reference (35) and payload (47/55) vectors and list operations.
    /// References and payloads become `.tuple([.asset(assetPath), .path(primPath)])`, with an empty path for none.
    private func decodeIndexed(type: Int, reader: inout USDCBinaryReader, depth: Int) throws(SceneFormatError) -> USDValue {
        try decodeIndexedEdit(type: type, reader: &reader, depth: depth).value
    }

    /// A vector or list operation, with the list operation's edit when it doesn't replace weaker lists.
    private func decodeIndexedEdit(type: Int, reader: inout USDCBinaryReader, depth: Int) throws(SceneFormatError) -> (value: USDValue, edit: USDListEdit?) {
        func element(_ reader: inout USDCBinaryReader) throws(SceneFormatError) -> USDValue {
            func tableString(_ table: [String]) throws(SceneFormatError) -> String {
                let index = Int(try reader.uint32())
                guard table.indices.contains(index) else { throw .malformed("Invalid USDC string or token index", offset: nil) }
                return table[index]
            }
            func path(allowEmpty: Bool = false) throws(SceneFormatError) -> String {
                let index = Int(try reader.uint32())
                guard paths.indices.contains(index) else { throw .malformed("Invalid USDC path index", offset: nil) }
                if let path = paths[index] { return path }
                // The empty path is not in the path table.
                guard allowEmpty else { throw .malformed("Invalid USDC path index", offset: nil) }
                return ""
            }
            func layerOffset() throws(SceneFormatError) -> [USDValue] {
                let offset = Double(bitPattern: try reader.uint64()), scale = Double(bitPattern: try reader.uint64())
                guard offset.isFinite, scale.isFinite else { throw .malformed("Nonfinite USDC layer offset", offset: nil) }
                return [.number(String(offset)), .number(String(scale))]
            }
            switch type {
            case 32, 41: return .string(try tableString(file.tokens))
            case 33, 50: return .string(try tableString(file.strings))
            case 34, 40: return .path(try path())
            case 49:
                let offset = Double(bitPattern: try reader.uint64()), scale = Double(bitPattern: try reader.uint64())
                guard offset.isFinite, scale.isFinite else { throw .malformed("Nonfinite USDC layer offset", offset: nil) }
                return .tuple([.number(String(offset)), .number(String(scale))])
            default:
                // Reference: asset, prim path, layer offset, custom data. Payload: the same without custom
                // data, and before Crate 0.8 without the layer offset either.
                let asset = try tableString(file.strings)
                let prim = try path(allowEmpty: true)
                var offset: [USDValue] = []
                if type == 35 {
                    offset = try layerOffset()
                    _ = try decodeDictionary(reader: &reader, depth: depth)
                } else if file.version.minor >= 8 {
                    offset = try layerOffset()
                }
                return .tuple([.asset(asset), .path(prim)] + offset)
            }
        }
        func items(_ reader: inout USDCBinaryReader) throws(SceneFormatError) -> [USDValue] {
            let count = try reader.count64()
            guard count <= maximumArrayElements, count <= reader.remaining / 4 else {
                throw .malformed("USDC index vector exceeds limits", offset: reader.offset)
            }
            var values: [USDValue] = []
            for _ in 0..<count { values.append(try element(&reader)) }
            return values
        }
        if [40, 41, 49, 50].contains(type) { return (.array(try items(&reader)), nil) }
        if type == 47 { return (try element(&reader), nil) }
        let header = try reader.uint8()
        guard header & 0x80 == 0 else { throw .malformed("Invalid USDC list operation header", offset: nil) }
        var explicit: [USDValue] = []
        var edit = USDListEdit()
        // Header bits (crateFile.cpp _ListOpHeader): explicit 1, explicit items 2, added 4, deleted 8,
        // ordered 16, prepended 32, appended 64. Vectors are stored in the order below.
        if header & 0x02 != 0 { explicit = try items(&reader) }
        if header & 0x04 != 0 { edit.added = try items(&reader) }
        if header & 0x20 != 0 { edit.prepended = try items(&reader) }
        if header & 0x40 != 0 { edit.appended = try items(&reader) }
        if header & 0x08 != 0 { edit.deleted = try items(&reader) }
        if header & 0x10 != 0 { _ = try items(&reader) } // Reordering isn't applied.
        if header & 0x01 != 0 { return (.array(explicit), nil) }
        return (.array(edit.applied(to: [])), edit)
    }

    /// A list operation's edit of weaker lists, or nil when it replaces them.
    public func listEdit(_ representation: UInt64) throws(SceneFormatError) -> USDListEdit? {
        let type = Int((representation >> 48) & 255)
        guard [32, 33, 34, 35, 55].contains(type), representation & 0xf000_0000_0000_0000 == 0,
              let offset = Int(exactly: representation & 0x0000_ffff_ffff_ffff), offset >= 88, offset < dataEnd else {
            throw .malformed("Not a USDC list operation", offset: nil)
        }
        var reader = USDCBinaryReader(bytes: bytes[offset..<dataEnd])
        return try decodeIndexedEdit(type: type, reader: &reader, depth: 0).edit
    }

    /// An attribute's time samples (type 46): a forward offset to the times' representation, a vector of doubles,
    /// then a forward offset to the value count and one representation per time.
    /// Layout reference: OpenUSD crateFile.cpp, `Write(TimeSamples)` and `_RecursiveWrite`.
    public func timeSamples(_ representation: UInt64) throws(SceneFormatError) -> [USDTimeSample] {
        let type = Int((representation >> 48) & 255)
        guard type == 46, representation & 0xf000_0000_0000_0000 == 0,
              let offset = Int(exactly: representation & 0x0000_ffff_ffff_ffff), offset >= 88, offset < dataEnd else {
            throw .malformed("Not USDC time samples", offset: nil)
        }
        var reader = USDCBinaryReader(bytes: bytes[offset..<dataEnd])
        func jump() throws(SceneFormatError) {
            let start = reader.offset
            let forward = Int(Int64(bitPattern: try reader.uint64()))
            guard forward >= 8, forward - 8 <= reader.remaining else { throw .malformed("Invalid USDC time sample offset", offset: start) }
            _ = try reader.read(forward - 8)
        }
        try jump()
        guard case .array(let times) = try decode(try reader.uint64()) else {
            throw .malformed("USDC time sample times aren't a vector", offset: nil)
        }
        try jump()
        let count = try reader.count64()
        guard count == times.count, count <= reader.remaining / 8 else { throw .malformed("USDC time sample count", offset: nil) }
        var samples: [USDTimeSample] = []
        for time in times {
            guard case .number(let spelling) = time, let value = Double(spelling) else {
                throw .malformed("Invalid USDC time code", offset: nil)
            }
            samples.append(USDTimeSample(time: value, value: try decode(try reader.uint64())))
        }
        return samples
    }

    private func decodeArray(_ representation: UInt64) throws(SceneFormatError) -> USDValue {
        guard representation & 0x5f00_0000_0000_0000 == 0 else {
            throw .malformed("Invalid USDC array flags", offset: nil)
        }
        let type = Int((representation >> 48) & 255)
        let strides = [1:1, 2:1, 3:4, 4:4, 5:8, 6:8, 7:2, 8:4, 9:8,
                       10:4, 11:4, 12:4, 13:32, 14:72, 15:128, 16:32, 17:16, 18:8,
                       19:16, 20:8, 21:4, 22:8, 23:24, 24:12, 25:6, 26:12,
                       27:32, 28:16, 29:8, 30:16, 56:8]
        guard let stride = strides[type] else { throw .unsupported("USDC array element type \(type)") }
        let payload = representation & 0x0000_ffff_ffff_ffff
        let compressed = representation & 0x2000_0000_0000_0000 != 0
        if compressed && (file.version.minor < 5 || ![3,4,5,6,7,8,9].contains(type) || ([7,8,9].contains(type) && file.version.minor < 6)) {
            throw .unsupported("USDC compressed array element type \(type)")
        }
        if payload == 0 { return .array([]) }
        guard let offset = Int(exactly: payload), offset >= 88, offset < dataEnd else {
            throw .malformed("USDC array offset outside data region", offset: nil)
        }
        var reader = USDCBinaryReader(bytes: bytes[offset..<dataEnd])
        if file.version.minor < 5 {
            guard try reader.uint32() == 1 else { throw .unsupported("USDC multidimensional array") }
        }
        let count = try file.version.minor < 7 ? Int(reader.uint32()) : reader.count64()
        guard count <= maximumArrayElements else { throw .malformed("USDC array element limit exceeded", offset: offset) }
        if compressed && count >= 16 && [7,8,9].contains(type) {
            let code = try reader.uint8()
            var lookup: [USDValue] = []
            if code == 116 { // 't': scalar lookup table followed by compressed indices.
                let size = Int(try reader.uint32())
                guard size > 0, size <= maximumArrayElements, size <= reader.remaining / stride else {
                    throw .malformed("Invalid USDC float lookup size", offset: reader.offset)
                }
                for _ in 0..<size {
                    let value: Double
                    switch type {
                    case 7: value = Double(HalfFloat.float(fromBits: try reader.uint16()))
                    case 8: value = Double(Float(bitPattern: try reader.uint32()))
                    default: value = Double(bitPattern: try reader.uint64())
                    }
                    guard value.isFinite else { throw .unsupported("Nonfinite USDC numeric value") }
                    lookup.append(.number(String(value)))
                }
            } else if code != 105 { // 'i': floating values represented by signed integers.
                throw .malformed("Unknown USDC floating-point compression code", offset: reader.offset - 1)
            }
            let size = try reader.count64()
            let integers = try USDCIntegerCoding.decode32(reader.read(size), count: count, maximumCount: maximumArrayElements)
            var values: [USDValue] = []
            for integer in integers {
                if code == 116 {
                    guard Int(integer) < lookup.count else { throw .malformed("USDC float lookup index out of bounds", offset: nil) }
                    values.append(lookup[Int(integer)])
                } else {
                    let signed = Int32(bitPattern: integer)
                    let value = type == 7 ? Double(HalfFloat.float(fromBits: HalfFloat.bits(from: Double(signed)))) : (type == 8 ? Double(Float(signed)) : Double(signed))
                    guard value.isFinite else { throw .malformed("USDC compressed floating-point overflow", offset: nil) }
                    values.append(.number(String(value)))
                }
            }
            return .array(values)
        }
        if compressed && count >= 16 && (type == 5 || type == 6) {
            let size = try reader.count64()
            let values = try USDCIntegerCoding.decode64(reader.read(size), count: count, maximumCount: maximumArrayElements)
            return .array(values.map { .number(type == 5 ? String(Int64(bitPattern: $0)) : String($0)) })
        }
        if compressed && count >= 16 {
            let size = try reader.count64()
            let values = try USDCIntegerCoding.decode32(reader.read(size), count: count, maximumCount: maximumArrayElements)
            return .array(values.map { .number(type == 3 ? String(Int32(bitPattern: $0)) : String($0)) })
        }
        guard count <= reader.remaining / stride else { throw .malformed("Truncated USDC array", offset: reader.offset) }
        var values: [USDValue] = []
        for _ in 0..<count {
            let elementOffset = reader.offset
            let value: USDValue
            switch type {
            case 1, 2:
                value = try decode(0x4000_0000_0000_0000 | UInt64(type) << 48 | UInt64(reader.uint8()))
            case 7:
                value = try decode(0x4000_0000_0000_0000 | UInt64(type) << 48 | UInt64(reader.uint16()))
            case 12:
                // A lone asset path is a token index, but an array's elements index the string table.
                let index = Int(try reader.uint32())
                guard file.strings.indices.contains(index) else { throw .malformed("Invalid USDC asset string index", offset: elementOffset) }
                value = .asset(file.strings[index])
            case 3, 4, 8, 10, 11:
                value = try decode(0x4000_0000_0000_0000 | UInt64(type) << 48 | UInt64(reader.uint32()))
            default:
                value = try decode(UInt64(type) << 48 | UInt64(elementOffset))
                _ = try reader.read(stride)
            }
            values.append(value)
        }
        return .array(values)
    }

}
