import SceneCore
import SceneFormats

/// Writes one layer's prims and metadata as USDA text or as a Crate (USDC 0.8.0) file, the formats SceneUSD reads.
/// Prims are written as given: their specifiers, types, metadata, properties with defaults and time samples, and
/// children. Composition arcs and variant sets are not written. Metadata types follow Sdf's schema for the fields
/// it knows; other metadata is refused rather than guessed at.
public struct USDLayerWriter: Sendable {
    public var metadata: [String: USDValue]
    public var rootPrims: [USDPrim]

    public init(metadata: [String: USDValue] = [:], rootPrims: [USDPrim]) {
        self.metadata = metadata
        self.rootPrims = rootPrims
    }

    /// A composed stage's prims and metadata as one layer.
    public init(stage: USDStage) {
        self.init(metadata: stage.metadata, rootPrims: stage.rootPrims)
    }

    /// The value type of a layer, prim or property metadata field.
    static func metadataType(_ key: String) -> String? {
        switch key {
        case "defaultPrim", "upAxis", "kind", "interpolation", "colorSpace": "token"
        case "timeCodesPerSecond", "framesPerSecond", "startTimeCode", "endTimeCode", "metersPerUnit": "double"
        case "customLayerData", "assetInfo", "customData": "dictionary"
        case "documentation", "comment", "displayName": "string"
        case "active", "hidden": "bool"
        case "elementSize": "int"
        case "apiSchemas": "token[]"
        default: nil
        }
    }

    static func checkArcs(_ prim: USDPrim) throws(SceneFormatError) {
        guard prim.references.isEmpty, prim.payloads.isEmpty, prim.variantSets.isEmpty else {
            throw .unsupported("Writing USD references, payloads or variants at \(prim.path)")
        }
    }
}

// MARK: - USDA

extension USDLayerWriter {
    /// The layer as USDA text.
    public func usda() throws(SceneFormatError) -> [UInt8] {
        var text = USDAText()
        text.line("#usda 1.0", 0)
        if !metadata.isEmpty {
            text.line("(", 0)
            for (key, value) in metadata.sorted(by: { $0.key < $1.key }) { try text.metadata(key, value, depth: 1) }
            text.line(")", 0)
        }
        for prim in rootPrims {
            text.line("", 0)
            try text.prim(prim, depth: 0)
        }
        return Array((text.lines.joined(separator: "\n") + "\n").utf8)
    }
}

private struct USDAText {
    var lines: [String] = []

    mutating func line(_ text: String, _ depth: Int) {
        lines.append(text.isEmpty ? "" : String(repeating: "    ", count: depth) + text)
    }

    mutating func metadata(_ key: String, _ value: USDValue, depth: Int) throws(SceneFormatError) {
        guard let type = USDLayerWriter.metadataType(key) else { throw .unsupported("Writing USD metadata \(key)") }
        switch type {
        case "dictionary": try dictionary(key, value, depth: depth, prefix: "")
        case "token[]" where key == "apiSchemas": line("prepend apiSchemas = \(try Self.value(value, type: type))", depth)
        default: line("\(key) = \(try Self.value(value, type: type))", depth)
        }
    }

    mutating func dictionary(_ key: String, _ value: USDValue, depth: Int, prefix: String) throws(SceneFormatError) {
        guard case .dictionary(let entries) = value else { throw .malformed("USD \(key) isn't a dictionary", offset: nil) }
        line("\(prefix)\(key) = {", depth)
        for (name, entry) in entries.sorted(by: { $0.key < $1.key }) {
            if entry.typeName == "dictionary" {
                try dictionary(Self.key(name), entry.value, depth: depth + 1, prefix: "dictionary ")
            } else {
                line("\(entry.typeName) \(Self.key(name)) = \(try Self.value(entry.value, type: entry.typeName))", depth + 1)
            }
        }
        line("}", depth)
    }

    mutating func prim(_ prim: USDPrim, depth: Int) throws(SceneFormatError) {
        try USDLayerWriter.checkArcs(prim)
        let specifier = switch prim.specifier { case .def: "def"; case .over: "over"; case .class: "class" }
        var head = specifier
        if let type = prim.typeName { head += " " + type }
        head += " " + Self.quoted(prim.name)
        if prim.metadata.isEmpty {
            line(head, depth)
        } else {
            line(head + " (", depth)
            for (key, value) in prim.metadata.sorted(by: { $0.key < $1.key }) { try metadata(key, value, depth: depth + 1) }
            line(")", depth)
        }
        line("{", depth)
        for property in prim.properties { try self.property(property, depth: depth + 1) }
        for (index, child) in prim.children.enumerated() {
            if index > 0 || !prim.properties.isEmpty { line("", 0) }
            try self.prim(child, depth: depth + 1)
        }
        line("}", depth)
    }

    mutating func property(_ property: USDProperty, depth: Int) throws(SceneFormatError) {
        var head = property.isCustom ? "custom " : ""
        // Relationships are uniform unless they say otherwise; attributes are varying.
        switch (property.kind, property.variability) {
        case (.attribute, .uniform): head += "uniform "
        case (.relationship, .varying): head += "varying "
        default: break
        }
        let isTargets = property.kind == .relationship || property.name.hasSuffix(".connect")
        switch property.kind {
        case .relationship: head += "rel "
        case .attribute:
            guard let type = property.typeName else { throw .malformed("USD attribute \(property.name) has no type", offset: nil) }
            head += type + " "
        }
        let declares = property.value != nil || property.timeSamples.isEmpty || !property.metadata.isEmpty
        if declares {
            var statement = head + property.name
            if let value = property.value {
                statement += " = " + (isTargets ? try Self.targets(value) : try Self.value(value, type: property.typeName ?? ""))
            }
            if property.metadata.isEmpty {
                line(statement, depth)
            } else {
                line(statement + " (", depth)
                for (key, value) in property.metadata.sorted(by: { $0.key < $1.key }) { try metadata(key, value, depth: depth + 1) }
                line(")", depth)
            }
        }
        if !property.timeSamples.isEmpty {
            guard property.kind == .attribute, let type = property.typeName else {
                throw .malformed("USD time samples on \(property.name)", offset: nil)
            }
            line(head + property.name + ".timeSamples = {", depth)
            for sample in property.timeSamples {
                line("\(Self.number(String(sample.time))): \(try Self.value(sample.value, type: type)),", depth + 1)
            }
            line("}", depth)
        }
    }

    static func targets(_ value: USDValue) throws(SceneFormatError) -> String {
        switch value {
        case .path(let path): return "<\(path)>"
        case .blocked: return "None"
        case .array(let items):
            var parts: [String] = []
            for item in items { parts.append(try targets(item)) }
            return parts.count == 1 ? parts[0] : "[" + parts.joined(separator: ", ") + "]"
        default: throw .malformed("USD targets must be paths", offset: nil)
        }
    }

    static func value(_ value: USDValue, type: String) throws(SceneFormatError) -> String {
        if case .blocked = value { return "None" }
        if type.hasSuffix("[]") {
            guard case .array(let items) = value else { throw .malformed("USD \(type) value isn't an array", offset: nil) }
            var parts: [String] = []
            for item in items { parts.append(try self.value(item, type: String(type.dropLast(2)))) }
            return "[" + parts.joined(separator: ", ") + "]"
        }
        switch value {
        case .boolean(let flag): return flag ? "true" : "false"
        case .number(let spelling): return number(spelling)
        case .string(let string): return quoted(string)
        case .asset(let path): return "@\(path)@"
        case .path(let path): return "<\(path)>"
        case .tuple(let items):
            var parts: [String] = []
            for item in items { parts.append(try self.value(item, type: "")) }
            return type.hasPrefix("matrix") ? "( " + parts.joined(separator: ", ") + " )" : "(" + parts.joined(separator: ", ") + ")"
        case .array(let items):
            var parts: [String] = []
            for item in items { parts.append(try self.value(item, type: "")) }
            return "[" + parts.joined(separator: ", ") + "]"
        case .dictionary, .blocked: throw .unsupported("Writing a USD \(type) value here")
        }
    }

    /// A number as USD writes it: integral values without a fraction.
    static func number(_ spelling: String) -> String {
        guard spelling.contains(where: { $0 == "." || $0 == "e" || $0 == "E" }), let value = Double(spelling),
              value == value.rounded(), abs(value) < 1e15 else { return spelling }
        return String(Int64(value))
    }

    static func quoted(_ string: String) -> String {
        var result = "\""
        for character in string {
            switch character {
            case "\"": result += "\\\""
            case "\\": result += "\\\\"
            case "\n": result += "\\n"
            default: result.append(character)
            }
        }
        return result + "\""
    }

    static func key(_ name: String) -> String {
        guard let first = name.first, first == "_" || first.isLetter,
              name.allSatisfy({ $0 == "_" || $0 == ":" || $0.isLetter || $0.isNumber }) else { return quoted(name) }
        return name
    }
}

// MARK: - Crate

extension USDLayerWriter {
    /// The layer as a Crate file, version 0.8.0, with literal LZ4 blocks and uncompressed arrays.
    /// Layout reference: OpenUSD crateFile.cpp.
    public func crate() throws(SceneFormatError) -> [UInt8] {
        var writer = CrateWriter()
        try writer.layer(self)
        return writer.finish()
    }
}

private struct CrateWriter {
    var data = [UInt8](repeating: 0, count: 88)
    var tokens: [String] = [""]
    var tokenIndices: [String: Int] = ["": 0]
    var strings: [UInt32] = []
    var stringIndices: [String: Int] = [:]
    var fieldNames: [UInt32] = []
    var fieldValues: [UInt64] = []
    var fieldIndices: [FieldKey: UInt32] = [:]
    var fieldSets: [UInt32] = []
    var specs: [(path: String, fieldSet: UInt32, kind: UInt32)] = []

    struct FieldKey: Hashable { var name: UInt32; var value: UInt64 }

    // MARK: Tables

    mutating func token(_ string: String) -> UInt32 {
        if let index = tokenIndices[string] { return UInt32(index) }
        tokenIndices[string] = tokens.count
        tokens.append(string)
        return UInt32(tokens.count - 1)
    }

    mutating func string(_ string: String) -> UInt32 {
        if let index = stringIndices[string] { return UInt32(index) }
        stringIndices[string] = strings.count
        strings.append(token(string))
        return UInt32(strings.count - 1)
    }

    mutating func fieldSet(_ fields: [(String, UInt64)]) -> UInt32 {
        let start = UInt32(fieldSets.count)
        for (name, value) in fields {
            let key = FieldKey(name: token(name), value: value)
            if let index = fieldIndices[key] {
                fieldSets.append(index)
            } else {
                let index = UInt32(fieldNames.count)
                fieldIndices[key] = index
                fieldNames.append(key.name)
                fieldValues.append(value)
                fieldSets.append(index)
            }
        }
        fieldSets.append(UInt32.max)
        return start
    }

    // MARK: Raw data

    mutating func append(_ value: UInt64) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
    mutating func append(_ value: UInt32) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
    mutating func append(_ value: UInt16) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }

    static let arrayBit: UInt64 = 1 << 63
    static let inlineBit: UInt64 = 1 << 62

    static func representation(_ type: Int, inline: Bool = false, array: Bool = false, payload: UInt64) -> UInt64 {
        (array ? arrayBit : 0) | (inline ? inlineBit : 0) | UInt64(type) << 48 | payload
    }

    // MARK: Layer

    mutating func layer(_ layer: USDLayerWriter) throws(SceneFormatError) {
        var fields: [(String, UInt64)] = []
        for (key, value) in layer.metadata.sorted(by: { $0.key < $1.key }) { fields.append((key, try metadata(key, value))) }
        if !layer.rootPrims.isEmpty { fields.append(("primChildren", tokenVector(layer.rootPrims.map(\.name)))) }
        specs.append(("/", fieldSet(fields), 7))
        for prim in layer.rootPrims { try self.prim(prim, path: "/" + prim.name) }
    }

    mutating func metadata(_ key: String, _ value: USDValue) throws(SceneFormatError) -> UInt64 {
        guard let type = USDLayerWriter.metadataType(key) else { throw .unsupported("Writing USD metadata \(key)") }
        if key == "apiSchemas" {
            guard case .array(let items) = value else { throw .malformed("USD apiSchemas isn't a list", offset: nil) }
            return try listOperation(32, header: 0x20, items) { (writer, item) throws(SceneFormatError) in
                guard case .string(let name) = item else { throw .malformed("USD apiSchemas entry isn't a token", offset: nil) }
                return writer.token(name)
            }
        }
        return try representation(of: value, type: type)
    }

    mutating func prim(_ prim: USDPrim, path: String) throws(SceneFormatError) {
        try USDLayerWriter.checkArcs(prim)
        // An attribute and its connection are one spec in Crate.
        var names: [String] = []
        var grouped: [String: (value: USDProperty?, connection: USDProperty?)] = [:]
        for property in prim.properties {
            let isConnection = property.kind == .attribute && property.name.hasSuffix(".connect")
            let name = isConnection ? String(property.name.dropLast(".connect".count)) : property.name
            if grouped[name] == nil { names.append(name) }
            if isConnection { grouped[name, default: (nil, nil)].connection = property } else { grouped[name, default: (nil, nil)].value = property }
        }
        var fields: [(String, UInt64)] = [("specifier", Self.representation(42, inline: true, payload: prim.specifier == .def ? 0 : prim.specifier == .over ? 1 : 2))]
        if let type = prim.typeName { fields.append(("typeName", Self.representation(11, inline: true, payload: UInt64(token(type))))) }
        for (key, value) in prim.metadata.sorted(by: { $0.key < $1.key }) { fields.append((key, try metadata(key, value))) }
        if !names.isEmpty { fields.append(("properties", tokenVector(names))) }
        if !prim.children.isEmpty { fields.append(("primChildren", tokenVector(prim.children.map(\.name)))) }
        specs.append((path, fieldSet(fields), 6))
        for name in names {
            let (value, connection) = grouped[name]!
            try property(name: name, value: value, connection: connection, path: path + "." + name)
        }
        for child in prim.children { try self.prim(child, path: path + "/" + child.name) }
    }

    mutating func property(name: String, value: USDProperty?, connection: USDProperty?, path: String) throws(SceneFormatError) {
        guard let main = value ?? connection else { return }
        var fields: [(String, UInt64)] = []
        if main.isCustom { fields.append(("custom", Self.representation(1, inline: true, payload: 1))) }
        if main.variability == .uniform { fields.append(("variability", Self.representation(44, inline: true, payload: 1))) }
        switch main.kind {
        case .relationship:
            if let targets = main.value { fields.append(("targetPaths", try pathList(targets))) }
        case .attribute:
            guard let type = main.typeName else { throw .malformed("USD attribute \(path) has no type", offset: nil) }
            fields.append(("typeName", Self.representation(11, inline: true, payload: UInt64(token(type)))))
            if let value, let defaultValue = value.value { fields.append(("default", try representation(of: defaultValue, type: type))) }
            if let value, !value.timeSamples.isEmpty { fields.append(("timeSamples", try timeSamples(value.timeSamples, type: type))) }
            if let connection, let targets = connection.value { fields.append(("connectionPaths", try pathList(targets))) }
        }
        var metadata = connection?.metadata ?? [:]
        metadata.merge(value?.metadata ?? [:]) { _, new in new }
        for (key, value) in metadata.sorted(by: { $0.key < $1.key }) { fields.append((key, try self.metadata(key, value))) }
        specs.append((path, fieldSet(fields), main.kind == .relationship ? 8 : 1))
    }

    // MARK: Values

    mutating func tokenVector(_ names: [String]) -> UInt64 {
        let offset = UInt64(data.count)
        append(UInt64(names.count))
        for name in names { append(token(name)) }
        return Self.representation(41, payload: offset)
    }

    mutating func listOperation(_ type: Int, header: UInt8, _ items: [USDValue],
                                _ index: (inout CrateWriter, USDValue) throws(SceneFormatError) -> UInt32) throws(SceneFormatError) -> UInt64 {
        var indices: [UInt32] = []
        for item in items { indices.append(try index(&self, item)) }
        let offset = UInt64(data.count)
        data.append(header)
        append(UInt64(indices.count))
        for index in indices { append(index) }
        return Self.representation(type, payload: offset)
    }

    /// Paths are written by text here and numbered when the path table is built.
    var pendingPaths: [(offset: Int, path: String)] = []

    mutating func pathList(_ value: USDValue) throws(SceneFormatError) -> UInt64 {
        let items: [USDValue]
        switch value {
        case .array(let list): items = list
        case .blocked: items = []
        default: items = [value]
        }
        var paths: [String] = []
        for item in items {
            guard case .path(let path) = item else { throw .malformed("USD targets must be paths", offset: nil) }
            paths.append(path)
        }
        let offset = UInt64(data.count)
        data.append(0x03)
        append(UInt64(paths.count))
        for path in paths {
            pendingPaths.append((data.count, path))
            append(UInt32(0))
        }
        return Self.representation(34, payload: offset)
    }

    mutating func timeSamples(_ samples: [USDTimeSample], type: String) throws(SceneFormatError) -> UInt64 {
        let timesOffset = UInt64(data.count)
        append(UInt64(samples.count))
        for sample in samples { append(sample.time.bitPattern) }
        var values: [UInt64] = []
        for sample in samples { values.append(try representation(of: sample.value, type: type)) }
        let offset = UInt64(data.count)
        append(UInt64(8))
        append(Self.representation(48, payload: timesOffset))
        append(UInt64(8))
        append(UInt64(values.count))
        for value in values { append(value) }
        return Self.representation(46, payload: offset)
    }

    /// The Crate type code and scalar kind for a USDA type name, roles resolved.
    static func typeCode(_ name: String) -> Int? {
        let fixed: [String: Int] = [
            "bool": 1, "uchar": 2, "int": 3, "uint": 4, "int64": 5, "uint64": 6, "half": 7, "float": 8, "double": 9,
            "string": 10, "token": 11, "asset": 12, "matrix2d": 13, "matrix3d": 14, "matrix4d": 15, "frame4d": 15,
            "quatd": 16, "quatf": 17, "quath": 18, "dictionary": 31,
        ]
        if let code = fixed[name] { return code }
        var base = name
        for role in ["point", "normal", "vector", "color", "texCoord"] where base.hasPrefix(role) {
            base = String(base.dropFirst(role.count))
        }
        if base.hasPrefix("double") || base.hasPrefix("float") || base.hasPrefix("half") || base.hasPrefix("int") {
            let scalars = ["double", "float", "half", "int"]
            for (kind, scalar) in scalars.enumerated() where base.hasPrefix(scalar) {
                guard let count = Int(base.dropFirst(scalar.count)), (2...4).contains(count) else { return nil }
                return 19 + (count - 2) * 4 + kind
            }
        }
        // `point3f` and the like spell the scalar as a letter.
        if let last = base.last, let count = Int(base.dropLast()), (2...4).contains(count),
           let kind = ["d": 0, "f": 1, "h": 2, "i": 3][String(last)] {
            return 19 + (count - 2) * 4 + kind
        }
        return nil
    }

    static func numbers(_ value: USDValue, count: Int) throws(SceneFormatError) -> [Double] {
        guard case .tuple(let items) = value, items.count == count else { throw .malformed("USD tuple of \(count) expected", offset: nil) }
        var result: [Double] = []
        for item in items { result.append(try number(item)) }
        return result
    }

    static func number(_ value: USDValue) throws(SceneFormatError) -> Double {
        switch value {
        case .number(let spelling):
            guard let number = Double(spelling) else { throw .malformed("USD number \(spelling)", offset: nil) }
            return number
        case .boolean(let flag): return flag ? 1 : 0
        default: throw .malformed("USD number expected", offset: nil)
        }
    }

    static func smallIntegers(_ values: [Double]) -> UInt64? {
        var payload: UInt64 = 0
        for (index, value) in values.enumerated() {
            guard value == value.rounded(), value >= -128, value <= 127, !(value == 0 && value.sign == .minus) else { return nil }
            payload |= UInt64(UInt8(bitPattern: Int8(value))) << (index * 8)
        }
        return payload
    }

    mutating func representation(of value: USDValue, type typeName: String) throws(SceneFormatError) -> UInt64 {
        if case .blocked = value { return Self.representation(51, inline: true, payload: 0) }
        if typeName.hasSuffix("[]") {
            let elementType = String(typeName.dropLast(2))
            guard let type = Self.typeCode(elementType), type != 31 else { throw .unsupported("Writing USD \(typeName) values") }
            guard case .array(let items) = value else { throw .malformed("USD \(typeName) value isn't an array", offset: nil) }
            if items.isEmpty { return Self.representation(type, array: true, payload: 0) }
            let offset = UInt64(data.count)
            append(UInt64(items.count))
            for item in items { try element(item, type: type) }
            return Self.representation(type, array: true, payload: offset)
        }
        guard let type = Self.typeCode(typeName) else { throw .unsupported("Writing USD \(typeName) values") }
        switch type {
        case 1: return Self.representation(1, inline: true, payload: try Self.number(value) != 0 ? 1 : 0)
        case 2, 4: return Self.representation(type, inline: true, payload: UInt64(UInt32(try Self.number(value))))
        case 3: return Self.representation(3, inline: true, payload: UInt64(UInt32(bitPattern: Int32(try Self.number(value)))))
        case 5, 6:
            guard case .number(let spelling) = value else { throw .malformed("USD integer expected", offset: nil) }
            if type == 5, let integer = Int64(spelling) {
                if let small = Int32(exactly: integer) { return Self.representation(5, inline: true, payload: UInt64(UInt32(bitPattern: small))) }
                let offset = UInt64(data.count)
                append(UInt64(bitPattern: integer))
                return Self.representation(5, payload: offset)
            }
            guard let integer = UInt64(spelling) else { throw .malformed("USD integer \(spelling)", offset: nil) }
            if integer <= UInt32.max { return Self.representation(6, inline: true, payload: integer) }
            let offset = UInt64(data.count)
            append(integer)
            return Self.representation(6, payload: offset)
        case 7: return Self.representation(7, inline: true, payload: UInt64(HalfFloat.bits(from: try Self.number(value))))
        case 8: return Self.representation(8, inline: true, payload: UInt64(Float(try Self.number(value)).bitPattern))
        case 9:
            let number = try Self.number(value)
            if Double(Float(number)) == number { return Self.representation(9, inline: true, payload: UInt64(Float(number).bitPattern)) }
            let offset = UInt64(data.count)
            append(number.bitPattern)
            return Self.representation(9, payload: offset)
        case 10, 11, 12:
            let text: String
            switch value {
            case .string(let string), .asset(let string): text = string
            default: throw .malformed("USD \(typeName) value expected", offset: nil)
            }
            return Self.representation(type, inline: true, payload: UInt64(type == 10 ? string(text) : token(text)))
        case 13...15:
            let size = type - 11
            guard case .tuple(let rows) = value, rows.count == size else { throw .malformed("USD matrix expected", offset: nil) }
            var elements: [Double] = []
            for row in rows { elements += try Self.numbers(row, count: size) }
            let diagonal = (0..<size).map { elements[$0 * size + $0] }
            let offDiagonal = elements.indices.filter { $0 % size != $0 / size }.allSatisfy { elements[$0] == 0 && elements[$0].sign == .plus }
            if offDiagonal, let payload = Self.smallIntegers(diagonal) { return Self.representation(type, inline: true, payload: payload) }
            let offset = UInt64(data.count)
            for element in elements { append(element.bitPattern) }
            return Self.representation(type, payload: offset)
        case 31:
            return try dictionary(value)
        default:
            // Vectors of small integers fit in the representation.
            if (19...30).contains(type), let payload = Self.smallIntegers(try Self.numbers(value, count: (type - 19) / 4 + 2)) {
                return Self.representation(type, inline: true, payload: payload)
            }
            let offset = UInt64(data.count)
            try element(value, type: type)
            return Self.representation(type, payload: offset)
        }
    }

    /// An array element, or an out-of-line scalar, in place.
    mutating func element(_ value: USDValue, type: Int) throws(SceneFormatError) {
        switch type {
        case 1: data.append(try Self.number(value) != 0 ? 1 : 0)
        case 2: data.append(UInt8(try Self.number(value)))
        case 3: append(UInt32(bitPattern: Int32(try Self.number(value))))
        case 4: append(UInt32(try Self.number(value)))
        case 5:
            guard case .number(let spelling) = value, let integer = Int64(spelling) else { throw .malformed("USD int64 expected", offset: nil) }
            append(UInt64(bitPattern: integer))
        case 6:
            guard case .number(let spelling) = value, let integer = UInt64(spelling) else { throw .malformed("USD uint64 expected", offset: nil) }
            append(integer)
        case 7: append(HalfFloat.bits(from: try Self.number(value)))
        case 8: append(Float(try Self.number(value)).bitPattern)
        case 9: append(try Self.number(value).bitPattern)
        case 10, 11, 12:
            switch value {
            case .string(let text), .asset(let text): append(type == 10 ? string(text) : token(text))
            default: throw .malformed("USD string or token expected", offset: nil)
            }
        case 13...15:
            let size = type - 11
            guard case .tuple(let rows) = value, rows.count == size else { throw .malformed("USD matrix expected", offset: nil) }
            for row in rows { for element in try Self.numbers(row, count: size) { append(element.bitPattern) } }
        case 16...18:
            // Crate stores the imaginary part first.
            let q = try Self.numbers(value, count: 4)
            for component in [q[1], q[2], q[3], q[0]] {
                switch type {
                case 16: append(component.bitPattern)
                case 17: append(Float(component).bitPattern)
                default: append(HalfFloat.bits(from: component))
                }
            }
        case 19...30:
            let count = (type - 19) / 4 + 2
            for component in try Self.numbers(value, count: count) {
                switch (type - 19) % 4 {
                case 0: append(component.bitPattern)
                case 1: append(Float(component).bitPattern)
                case 2: append(HalfFloat.bits(from: component))
                default: append(UInt32(bitPattern: Int32(component)))
                }
            }
        default: throw .unsupported("Writing USD Crate type \(type)")
        }
    }

    /// A count, then for each entry its key, a forward offset past the value's data, the data and its representation.
    mutating func dictionary(_ value: USDValue) throws(SceneFormatError) -> UInt64 {
        guard case .dictionary(let entries) = value else { throw .malformed("USD dictionary expected", offset: nil) }
        if entries.isEmpty { return Self.representation(31, inline: true, payload: 0) }
        // Values' own data goes ahead of the dictionary so each entry's offset only skips its representation slot.
        var written: [(key: UInt32, representation: UInt64)] = []
        for (key, entry) in entries.sorted(by: { $0.key < $1.key }) {
            written.append((string(key), try representation(of: entry.value, type: entry.typeName)))
        }
        let offset = UInt64(data.count)
        append(UInt64(written.count))
        for entry in written {
            append(entry.key)
            append(UInt64(8))
            append(entry.representation)
        }
        return Self.representation(31, payload: offset)
    }

    // MARK: Sections

    mutating func finish() -> [UInt8] {
        // The path tree: every spec path and target, with their ancestors.
        var all = Set(specs.map(\.path))
        for (_, path) in pendingPaths { all.insert(path) }
        for path in Array(all) {
            var current = path
            while let parent = Self.parent(of: current) {
                all.insert(parent)
                current = parent
            }
        }
        var children: [String: [String]] = [:]
        for path in all where path != "/" { children[Self.parent(of: path)!, default: []].append(path) }
        // Prims keep their authored order, properties first.
        var order: [String: Int] = [:]
        for (index, spec) in specs.enumerated() { order[spec.path] = index }
        for key in children.keys {
            children[key]!.sort { a, b in
                let (pa, pb) = (Self.isProperty(a), Self.isProperty(b))
                if pa != pb { return pa }
                return (order[a] ?? Int.max, a) < (order[b] ?? Int.max, b)
            }
        }
        var paths: [String] = []
        var elements: [Int32] = []
        var jumps: [Int32] = []
        func visit(_ path: String, hasSibling: Bool) {
            let index = paths.count
            paths.append(path)
            if path == "/" {
                elements.append(0)
            } else if Self.isProperty(path) {
                elements.append(-Int32(token(String(path[path.index(after: path.lastIndex(of: ".")!)...]))))
            } else {
                elements.append(Int32(token(String(path[path.index(after: path.lastIndex(of: "/")!)...]))))
            }
            jumps.append(0)
            let kids = children[path] ?? []
            for (offset, child) in kids.enumerated() { visit(child, hasSibling: offset < kids.count - 1) }
            let size = paths.count - index
            switch (kids.isEmpty, hasSibling) {
            case (true, true): jumps[index] = 0
            case (true, false): jumps[index] = -2
            case (false, true): jumps[index] = Int32(size)
            case (false, false): jumps[index] = -1
            }
        }
        visit("/", hasSibling: false)
        var pathIndex: [String: UInt32] = [:]
        for (index, path) in paths.enumerated() { pathIndex[path] = UInt32(index) }
        for (offset, path) in pendingPaths {
            withUnsafeBytes(of: pathIndex[path]!.littleEndian) { data.replaceSubrange(offset..<offset + 4, with: $0) }
        }

        var sections: [(String, Range<Int>)] = []
        func section(_ name: String, _ body: (inout CrateWriter) -> Void) {
            let start = data.count
            body(&self)
            sections.append((name, start..<data.count))
        }
        section("TOKENS") { writer in
            let joined = writer.tokens.flatMap { [UInt8]($0.utf8) + [UInt8(0)] }
            let compressed = Self.lz4(joined)
            writer.append(UInt64(writer.tokens.count))
            writer.append(UInt64(joined.count))
            writer.append(UInt64(compressed.count))
            writer.data += compressed
        }
        section("STRINGS") { writer in
            writer.append(UInt64(writer.strings.count))
            for index in writer.strings { writer.append(index) }
        }
        section("FIELDS") { writer in
            writer.append(UInt64(writer.fieldNames.count))
            writer.integers(writer.fieldNames)
            var values: [UInt8] = []
            for value in writer.fieldValues { withUnsafeBytes(of: value.littleEndian) { values += $0 } }
            let compressed = Self.lz4(values)
            writer.append(UInt64(compressed.count))
            writer.data += compressed
        }
        section("FIELDSETS") { writer in
            writer.append(UInt64(writer.fieldSets.count))
            writer.integers(writer.fieldSets)
        }
        section("PATHS") { writer in
            writer.append(UInt64(paths.count))
            writer.append(UInt64(paths.count))
            writer.integers(paths.indices.map { UInt32($0) })
            writer.integers(elements.map { UInt32(bitPattern: $0) })
            writer.integers(jumps.map { UInt32(bitPattern: $0) })
        }
        section("SPECS") { writer in
            writer.append(UInt64(writer.specs.count))
            writer.integers(writer.specs.map { pathIndex[$0.path]! })
            writer.integers(writer.specs.map(\.fieldSet))
            writer.integers(writer.specs.map(\.kind))
        }
        let directory = data.count
        append(UInt64(sections.count))
        for (name, range) in sections {
            var bytes = Array(name.utf8)
            bytes += [UInt8](repeating: 0, count: 16 - bytes.count)
            data += bytes
            append(UInt64(range.lowerBound))
            append(UInt64(range.count))
        }
        data.replaceSubrange(0..<8, with: Array("PXR-USDC".utf8))
        data.replaceSubrange(8..<16, with: [0, 8, 0, 0, 0, 0, 0, 0])
        withUnsafeBytes(of: UInt64(directory).littleEndian) { data.replaceSubrange(16..<24, with: $0) }
        return data
    }

    static func parent(of path: String) -> String? {
        guard path != "/" else { return nil }
        if let dot = path.lastIndex(of: "."), !path[dot...].contains("/") { return String(path[..<dot]) }
        let slash = path.lastIndex(of: "/")!
        return slash == path.startIndex ? "/" : String(path[..<slash])
    }

    static func isProperty(_ path: String) -> Bool {
        guard let dot = path.lastIndex(of: ".") else { return false }
        return !path[dot...].contains("/")
    }

    /// Integers as Crate codes them: a size, then LZ4 of a common delta, two-bit widths and the other deltas.
    mutating func integers(_ values: [UInt32]) {
        var body: [UInt8] = []
        if !values.isEmpty {
            var deltas: [Int32] = []
            var previous: UInt32 = 0
            for value in values {
                deltas.append(Int32(bitPattern: value &- previous))
                previous = value
            }
            var counts: [Int32: Int] = [:]
            for delta in deltas { counts[delta, default: 0] += 1 }
            let common = counts.max { ($0.value, -$0.key) < ($1.value, -$1.key) }!.key
            withUnsafeBytes(of: UInt32(bitPattern: common).littleEndian) { body += $0 }
            var codes = [UInt8](repeating: 0, count: (values.count + 3) / 4)
            var rest: [UInt8] = []
            for (index, delta) in deltas.enumerated() {
                let code: UInt8
                if delta == common {
                    code = 0
                } else if let small = Int8(exactly: delta) {
                    code = 1
                    rest.append(UInt8(bitPattern: small))
                } else if let medium = Int16(exactly: delta) {
                    code = 2
                    withUnsafeBytes(of: medium.littleEndian) { rest += $0 }
                } else {
                    code = 3
                    withUnsafeBytes(of: delta.littleEndian) { rest += $0 }
                }
                codes[index / 4] |= code << ((index % 4) * 2)
            }
            body += codes + rest
        }
        let compressed = Self.lz4(body)
        append(UInt64(compressed.count))
        data += compressed
    }

    /// One literal-only LZ4 block in TfFastCompression's envelope: a zero chunk count, then the block.
    static func lz4(_ bytes: [UInt8]) -> [UInt8] {
        var result: [UInt8] = [0]
        let count = bytes.count
        result.append(UInt8(min(count, 15)) << 4)
        if count >= 15 {
            var rest = count - 15
            while rest >= 255 {
                result.append(255)
                rest -= 255
            }
            result.append(UInt8(rest))
        }
        return result + bytes
    }
}
