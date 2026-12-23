/// Writes a layer's specs and fields as USDA, laid out as OpenUSD's text file format lays them out: list operations
/// as `delete`, `prepend` and `append` statements, properties before child prims, and variant sets last.
enum SdfTextWriter {
    static func write(_ data: SdfLayerData) -> String {
        var out = "#usda 1.0\n"
        let root = data.spec(.absoluteRoot)
        let metadata = layerMetadata(root?.fields ?? [])
        if !metadata.isEmpty {
            out += "(\n"
            for line in metadata { out += "    " + line + "\n" }
            out += ")\n"
        }
        for name in data.names(.absoluteRoot, "primChildren") {
            out += "\n"
            prim(data, USDLayer.Path.absoluteRoot.appendingChild(name), indent: "", into: &out)
        }
        return out
    }

    // MARK: Layer

    private static func layerMetadata(_ fields: [(name: String, value: USDValue)]) -> [String] {
        var lines: [String] = []
        var rest = fields.filter { !["primChildren", "subLayers", "subLayerOffsets"].contains($0.name) }
        if let index = rest.firstIndex(where: { $0.name == "documentation" }) {
            lines.append(quoted(rest[index].value.value(as: String.self) ?? ""))
            rest.remove(at: index)
        }
        for field in rest.sorted(by: { $0.name < $1.name }) { lines.append(field.name + " = " + literal(field.value, indent: "    ")) }
        if let paths = fields.first(where: { $0.name == "subLayers" })?.value.stringList, !paths.isEmpty {
            let offsets = fields.first { $0.name == "subLayerOffsets" }?.value.offsetList ?? []
            let items = paths.enumerated().map { index, path in
                "@" + path + "@" + (index < offsets.count ? offsetSuffix(offsets[index]) : "")
            }
            lines.append("subLayers = [\n        " + items.joined(separator: ",\n        ") + "\n    ]")
        }
        return lines
    }

    private static func offsetSuffix(_ offset: USDLayer.TimeOffset) -> String {
        guard !offset.isIdentity else { return "" }
        var parts: [String] = []
        if offset.offset != 0 { parts.append("offset = " + number(offset.offset)) }
        if offset.scale != 1 { parts.append("scale = " + number(offset.scale)) }
        return " (" + parts.joined(separator: "; ") + ")"
    }

    // MARK: Prims

    /// Fields a prim writes in its header or body rather than as metadata.
    private static let primStructure: Set<String> = ["specifier", "typeName", "primChildren", "properties",
                                                     "variantSetChildren", "primOrder", "propertyOrder", "variantChildren"]

    private static func prim(_ data: SdfLayerData, _ path: USDLayer.Path, indent: String, into out: inout String) {
        guard let spec = data.spec(path) else { return }
        let specifier = spec.field("specifier")?.value(as: USDPrim.Specifier.self) ?? .over
        var header = indent + (specifier == .def ? "def" : specifier == .over ? "over" : "class")
        if let type = spec.field("typeName")?.value(as: USDToken.self), !type.isEmpty, type.string != "__AnyType__" {
            header += " " + type.string
        }
        header += " " + quoted(path.specName.string)
        out += header
        metadataBlock(primMetadata(spec.fields, at: path, indent: indent + "    "), indent: indent, into: &out)
        out += "\n" + indent + "{\n"
        body(data, path, indent: indent + "    ", into: &out)
        out += indent + "}\n"
    }

    /// A prim's or variant's properties, children and variant sets.
    private static func body(_ data: SdfLayerData, _ path: USDLayer.Path, indent: String, into out: inout String) {
        var sections: [String] = []
        if let order = data.field(path, "propertyOrder")?.tokenList {
            sections.append(indent + "reorder properties = " + list(order.map { quoted($0.string) }) + "\n")
        }
        var properties = ""
        for name in data.names(path, "properties") { property(data, path.appendingProperty(name), indent: indent, into: &properties) }
        if !properties.isEmpty { sections.append(properties) }
        if let order = data.field(path, "primOrder")?.tokenList {
            sections.append(indent + "reorder nameChildren = " + list(order.map { quoted($0.string) }) + "\n")
        }
        for name in data.names(path, "primChildren") {
            var child = ""
            prim(data, path.appendingChild(name), indent: indent, into: &child)
            sections.append(child)
        }
        for name in data.names(path, "variantSetChildren") {
            let setPath = path.appendingVariantSet(name)
            var text = indent + "variantSet " + quoted(name.string) + " = {\n"
            for variant in data.names(setPath, "variantChildren") {
                let variantPath = setPath.appendingVariant(variant)
                text += indent + "    " + quoted(variant.string)
                metadataBlock(primMetadata(data.spec(variantPath)?.fields ?? [], at: variantPath, indent: indent + "        "), indent: indent + "    ", into: &text)
                text += " {\n"
                body(data, variantPath, indent: indent + "        ", into: &text)
                text += indent + "    }\n"
            }
            text += indent + "}\n"
            sections.append(text)
        }
        out += sections.joined(separator: "\n")
    }

    private static func primMetadata(_ fields: [(name: String, value: USDValue)], at path: USDLayer.Path, indent: String) -> [String] {
        var lines: [String] = []
        var rest = fields.filter { !primStructure.contains($0.name) }
        if let index = rest.firstIndex(where: { $0.name == "documentation" }) {
            lines.append(quoted(rest[index].value.value(as: String.self) ?? ""))
            rest.remove(at: index)
        }
        for field in rest.sorted(by: { $0.name < $1.name }) {
            switch field.name {
            case "references": lines += listOperation("references", field.value, USDPrim.Reference.self, reference)
            case "payload": lines += listOperation("payload", field.value, USDPrim.Payload.self, payload)
            case "inheritPaths": lines += listOperation("inherits", field.value, USDLayer.Path.self) { "<" + $0.text + ">" }
            case "specializes": lines += listOperation("specializes", field.value, USDLayer.Path.self) { "<" + $0.text + ">" }
            case "apiSchemas": lines += listOperation("apiSchemas", field.value, USDToken.self, bracketsOne: true) { quoted($0.string) }
            case "variantSetNames": lines += listOperation("variantSets", field.value, String.self) { quoted($0) }
            case "clipSets": lines += listOperation("clipSets", field.value, String.self, bracketsOne: true) { quoted($0) }
            case "variantSelection":
                let selections = field.value.variantSelectionValue ?? [:]
                let entries = selections.keys.sorted().map { indent + "    string " + $0 + " = " + quoted(selections[$0]!) }
                lines.append("variants = {\n" + entries.joined(separator: "\n") + "\n" + indent + "}")
            case "relocates":
                // Relative to the prim, in source order.
                let anchor = path.primPath.strippingAllVariantSelections()
                let entries = (field.value.relocatesValue ?? [:]).sorted { $0.key.text < $1.key.text }.map {
                    indent + "    <" + $0.key.relative(to: anchor).text + ">: <" + $0.value.relative(to: anchor).text + ">"
                }
                lines.append("relocates = {\n" + entries.joined(separator: ",\n") + (entries.isEmpty ? "" : "\n") + indent + "}")
            default:
                lines.append(field.name + " = " + literal(field.value, indent: indent))
            }
        }
        return lines
    }

    private static func metadataBlock(_ lines: [String], indent: String, into out: inout String) {
        guard !lines.isEmpty else { return }
        out += " (\n"
        for line in lines { out += indent + "    " + line + "\n" }
        out += indent + ")"
    }

    /// A list operation's statements: `delete`, `prepend` and `append`, or the explicit list. Some lists have brackets
    /// around one item alone, and can't be read without.
    private static func listOperation<T: USDLayer._ListOperationElement>(_ key: String, _ value: USDValue, _ type: T.Type, bracketsOne: Bool = false,
                                                                         _ item: (T) -> String) -> [String] {
        edits(value, type, bracketsOne: bracketsOne, item).map { ($0.operation.map { $0 + " " } ?? "") + key + " = " + $0.items }
    }

    /// A list operation's lists: each with its operation word, or none for the explicit list.
    private static func edits<T: USDLayer._ListOperationElement>(_ value: USDValue, _ type: T.Type, bracketsOne: Bool = false,
                                                                 _ item: (T) -> String) -> [(operation: String?, items: String)] {
        guard let operation = value.value(as: USDLayer.ListOperation<T>.self) else { return [] }
        func items(_ items: [T]) -> String { items.count == 1 && !bracketsOne ? item(items[0]) : list(items.map(item)) }
        if operation.isExplicit {
            let explicit = operation.items(for: .explicit)
            return [(nil, explicit.isEmpty ? "None" : items(explicit))]
        }
        var result: [(operation: String?, items: String)] = []
        for (word, kind) in [("delete", USDLayer.ListOperationType.deleted), ("prepend", .prepended), ("append", .appended)] {
            let list = operation.items(for: kind)
            if !list.isEmpty { result.append((word, items(list))) }
        }
        return result
    }

    private static func reference(_ reference: USDPrim.Reference) -> String {
        arc(reference.assetPath, reference.primPath, reference.layerOffset)
    }

    private static func payload(_ payload: USDPrim.Payload) -> String { arc(payload.assetPath, payload.primPath, payload.layerOffset) }

    private static func arc(_ asset: String?, _ prim: USDLayer.Path?, _ offset: USDLayer.TimeOffset) -> String {
        var text = asset.map { "@" + $0 + "@" } ?? ""
        if let prim, !prim.text.isEmpty { text += "<" + prim.text + ">" }
        return text + offsetSuffix(offset)
    }

    // MARK: Properties

    private static func property(_ data: SdfLayerData, _ path: USDLayer.Path, indent: String, into out: inout String) {
        guard let spec = data.spec(path) else { return }
        let custom = spec.field("custom")?.value(as: Bool.self) ?? false
        let variability = spec.field("variability")?.value(as: USDPrim.Property.Variability.self)
        let name = path.specName.string
        let structural: Set<String> = ["custom", "variability", "typeName", "default", "timeSamples", "targetPaths", "connectionPaths",
                                       "targetChildren", "connectionChildren"]
        let metadata = metadataLines(spec.fields.filter { !structural.contains($0.name) }, indent: indent + "    ")
        if spec.type == .relationship {
            let prefix = indent + (custom ? "custom " : "") + (variability == .varying ? "varying " : "") + "rel " + name
            if let targets = spec.field("targetPaths"), let operation = targets.value(as: USDLayer.ListOperation<USDLayer.Path>.self),
               !operation.isExplicit {
                out += prefix
                metadataBlock(metadata, indent: indent, into: &out)
                out += "\n"
                for edit in edits(targets, USDLayer.Path.self, { "<" + $0.text + ">" }) {
                    out += indent + (edit.operation ?? "") + " " + (custom ? "custom " : "") + "rel " + name + " = " + edit.items + "\n"
                }
                return
            }
            out += prefix
            if let targets = spec.field("targetPaths")?.value(as: USDLayer.ListOperation<USDLayer.Path>.self) {
                let items = targets.items(for: .explicit)
                out += " = " + (items.isEmpty ? "None" : items.count == 1 ? "<" + items[0].text + ">" : list(items.map { "<" + $0.text + ">" }))
            }
            metadataBlock(metadata, indent: indent, into: &out)
            out += "\n"
            return
        }
        let type = spec.field("typeName")?.value(as: USDToken.self)?.string ?? "float"
        let declaration = (custom ? "custom " : "") + (variability == .uniform ? "uniform " : "") + type + " " + name
        let hasDefault = spec.field("default") != nil
        if hasDefault || (spec.field("timeSamples") == nil && spec.field("connectionPaths") == nil) {
            out += indent + declaration
            if let value = spec.field("default") { out += " = " + literal(value, indent: indent) }
            metadataBlock(metadata, indent: indent, into: &out)
            out += "\n"
        }
        if let samples = spec.field("timeSamples")?.timeSampleMap {
            out += indent + declaration + ".timeSamples = {\n"
            for time in samples.keys.sorted() {
                out += indent + "    " + number(time) + ": " + literal(samples[time]!, indent: indent + "    ") + ",\n"
            }
            out += indent + "}\n"
        }
        if let connections = spec.field("connectionPaths") {
            for edit in edits(connections, USDLayer.Path.self, { "<" + $0.text + ">" }) {
                out += indent + (edit.operation.map { $0 + " " } ?? "") + declaration + ".connect = " + edit.items + "\n"
            }
        }
        if !hasDefault, spec.field("timeSamples") != nil || spec.field("connectionPaths") != nil, !metadata.isEmpty {
            out += indent + declaration
            metadataBlock(metadata, indent: indent, into: &out)
            out += "\n"
        }
    }

    private static func metadataLines(_ fields: [(name: String, value: USDValue)], indent: String) -> [String] {
        var lines: [String] = []
        var rest = fields
        if let index = rest.firstIndex(where: { $0.name == "documentation" }) {
            lines.append(quoted(rest[index].value.value(as: String.self) ?? ""))
            rest.remove(at: index)
        }
        for field in rest.sorted(by: { $0.name < $1.name }) { lines.append(field.name + " = " + literal(field.value, indent: indent)) }
        return lines
    }

    // MARK: Values

    static func literal(_ value: USDValue, indent: String) -> String {
        guard let stored = value.stored else { return "None" }
        return literal(stored, indent: indent)
    }

    static func literal(_ stored: USDValue._Stored, indent: String) -> String {
        if stored.typeName == "SdfValueBlock" { return "None" }
        if let elements = stored.value.base as? [USDValue._Stored], stored.count != nil {
            return list(elements.map { literal($0, indent: indent) })
        }
        if let dictionary = (stored.value.base as? _Dictionary)?.entries {
            guard !dictionary.isEmpty else { return "{\n" + indent + "}" }
            let entries = dictionary.keys.sorted().map { key -> String in
                let entry = dictionary[key]!
                let name = USDToken.isValidIdentifier(key) ? key : quoted(key)
                return indent + "    " + usdTypeName(entry.stored) + " " + name + " = " + literal(entry, indent: indent + "    ")
            }
            return "{\n" + entries.joined(separator: "\n") + "\n" + indent + "}"
        }
        switch stored.value.base {
        case let value as Bool: return value ? "1" : "0"
        case let value as Int32: return String(value)
        case let value as UInt32: return String(value)
        case let value as Int64: return String(value)
        case let value as UInt64: return String(value)
        case let value as UInt8: return String(value)
        #if (os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64)
        // As `Float16` prints: a lone half's double, a quaternion's doubles, and a vector's own spelling.
        case let value as _USDHalves:
            if value.isScalar { return number(value.values[0]) }
            if value.typeName == "GfQuath" { return "(" + value.values.map(number).joined(separator: ", ") + ")" }
            return "(" + value.descriptions.map { $0.hasSuffix(".0") ? String($0.dropLast(2)) : $0 }.joined(separator: ", ") + ")"
        #else
        case let value as Float16: return number(Double(value))
        #endif
        case let value as Float: return number(Float(value))
        case let value as Double: return number(value)
        case let value as String: return quoted(value)
        case let value as USDToken: return quoted(value.string)
        case let value as USDLayer.AssetPath: return "@" + value.authoredPath + "@"
        case let value as USDLayer.Path: return "<" + value.text + ">"
        case let value as USDLayer.PathExpression: return quoted(value.text)
        case let value as USDLayer.TimeCode: return number(value.value)
        case let value as USDLayer.Permission: return value == .private ? "private" : "public"
        case let value as USDPrim.Specifier: return "\(value)"
        case let value as USDPrim.Property.Variability: return "\(value)"
        default: break
        }
        let description = String(describing: stored.value.base)
        // Vectors and quaternions print as tuples; matrices as tuples of rows.
        if let matrix = matrixRows(stored.value.base) { return "( " + matrix.map { "(" + $0.joined(separator: ", ") + ")" }.joined(separator: ", ") + " )" }
        if let quaternion = quaternionParts(stored.value.base) { return "(" + quaternion.joined(separator: ", ") + ")" }
        // Vectors print as `(1.0, 2.0)`: the components, without needless `.0`.
        if description.hasPrefix("(") {
            return "(" + description.dropFirst().dropLast().split(separator: ",").map { part -> String in
                let text = part.drop { $0 == " " }
                return text.hasSuffix(".0") ? String(text.dropLast(2)) : String(text)
            }.joined(separator: ", ") + ")"
        }
        return description
    }

    private static func matrixRows(_ value: Any) -> [[String]]? {
        func rows<T: BinaryFloatingPoint>(_ elements: [T], _ size: Int) -> [[String]] {
            (0..<size).map { row in (0..<size).map { number(Double(elements[row * size + $0])) } }
        }
        switch value {
        case let m as USDValue.Matrix2d: return rows((0..<4).map { m._storage[$0] }, 2)
        case let m as USDValue.Matrix3d: return rows((0..<9).map { m._storage[$0] }, 3)
        case let m as USDValue.Matrix4d: return rows((0..<16).map { m._storage[$0] }, 4)
        case let m as USDValue.Matrix2f: return rows((0..<4).map { m._storage[$0] }, 2)
        case let m as USDValue.Matrix3f: return rows((0..<9).map { m._storage[$0] }, 3)
        case let m as USDValue.Matrix4f: return rows((0..<16).map { m._storage[$0] }, 4)
        default: return nil
        }
    }

    private static func quaternionParts(_ value: Any) -> [String]? {
        switch value {
        case let q as USDValue.Quatd: return (0..<4).map { number(q._storage[$0]) }
        case let q as USDValue.Quatf: return (0..<4).map { number(q._storage[$0]) }
        #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
        case let q as USDValue.Quath: return (0..<4).map { number(Double(q._storage[$0])) }
        #endif
        default: return nil
        }
    }

    /// The USD type name of a value: its type spelled as USDA declares it.
    static func usdTypeName(_ stored: USDValue._Stored?) -> String {
        guard let stored else { return "string" }
        if stored.count != nil, stored.typeName.hasPrefix("VtArray<") {
            let element = String(stored.typeName.dropFirst(8).dropLast())
            return usdName(element) + "[]"
        }
        return usdName(stored.typeName)
    }

    private static func usdName(_ cppName: String) -> String {
        switch cppName {
        case "bool", "float", "double", "string": return cppName
        case "unsigned char": return "uchar"
        case "int": return "int"
        case "unsigned int": return "uint"
        case "long long": return "int64"
        case "unsigned long long": return "uint64"
        case "pxr_half::half": return "half"
        case "SdfTimeCode": return "timecode"
        case "TfToken": return "token"
        case "SdfAssetPath": return "asset"
        case "SdfPathExpression": return "pathExpression"
        case "VtDictionary": return "dictionary"
        default:
            if cppName.hasPrefix("GfMatrix") { return "matrix" + cppName.dropFirst(8) }
            if cppName.hasPrefix("GfQuat") { return "quat" + cppName.dropFirst(6) }
            if cppName.hasPrefix("GfVec"), let size = cppName.dropFirst(5).first, let kind = cppName.last {
                return (["i": "int", "h": "half", "f": "float", "d": "double"][String(kind)] ?? "float") + String(size)
            }
            return "string"
        }
    }

    static func number(_ value: Double) -> String {
        if value.isNaN { return "nan" }
        if value.isInfinite { return value < 0 ? "-inf" : "inf" }
        let text = "\(value)"
        return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
    }

    static func number(_ value: Float) -> String {
        if value.isNaN { return "nan" }
        if value.isInfinite { return value < 0 ? "-inf" : "inf" }
        let text = "\(value)"
        return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
    }

    static func quoted(_ text: String) -> String {
        var result = "\""
        for character in text {
            switch character {
            case "\"": result += "\\\""
            case "\\": result += "\\\\"
            case "\n": result += "\\n"
            case "\t": result += "\\t"
            case "\r": result += "\\r"
            default: result.append(character)
            }
        }
        return result + "\""
    }

    private static func list(_ items: [String]) -> String { "[" + items.joined(separator: ", ") + "]" }
}
