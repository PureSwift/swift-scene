import SceneFormats
import SceneUSD

/// Reads a USDA layer into specs and fields, as OpenUSD's text file format does: every list operation, variant and
/// metadata field as authored, values typed by their declared type or, for metadata, by OpenUSD's schema.
struct SdfTextReader {
    private var lexer: USDALexer
    private var token: USDALexer.Token
    private let data: SdfLayerData

    /// A value as written, before it is typed.
    indirect enum Raw {
        case number(String), string(String), asset(String), path(String), word(String)
        case tuple([Raw]), list([Raw])
        /// `{ type name = value … }`.
        case dictionary([(type: String, key: String, value: Raw)])
        /// An asset or path with `(offset = …; scale = …)` after it, as references and sublayers take.
        case offset(Raw, Double, Double)
    }

    static func read(_ bytes: [UInt8], into data: SdfLayerData) throws {
        var reader = try SdfTextReader(bytes: bytes, data: data)
        try reader.layer()
    }

    private init(bytes: [UInt8], data: SdfLayerData) throws {
        lexer = try USDALexer(bytes: bytes)
        token = try lexer.next()
        self.data = data
    }

    // MARK: Tokens

    private mutating func advance() throws { token = try lexer.next() }

    private func failure(_ message: String) -> USDLayerError {
        USDLayerError(errorDescription: "\(message) at byte \(token.offset)")
    }

    private mutating func accept(_ character: Character) throws -> Bool {
        guard token.kind == .punctuation(character.asciiValue!) else { return false }
        try advance()
        return true
    }

    private mutating func expect(_ character: Character) throws {
        guard try accept(character) else { throw failure("Expected \(character)") }
    }

    private mutating func word() throws -> String {
        guard case .identifier(let word) = token.kind else { throw failure("Expected a name") }
        try advance()
        return word
    }

    private mutating func string() throws -> String {
        guard case .string(let text) = token.kind else { throw failure("Expected a string") }
        try advance()
        return text
    }

    private var isWord: String? { if case .identifier(let word) = token.kind { word } else { nil } }

    // MARK: Layer

    private mutating func layer() throws {
        if token.kind == .punctuation(40) { try metadata(at: .absoluteRoot, context: .layer) }
        while token.kind != .end {
            try primStatement(parent: .absoluteRoot)
        }
        data.orderChildLists(.absoluteRoot, ["primChildren"])
    }

    enum Context { case layer, prim, property }

    // MARK: Metadata

    /// `( … )` after a layer header, prim or property: each entry a field of the spec at `path`.
    private mutating func metadata(at path: USDLayer.Path, context: Context) throws {
        try expect("(")
        while !(try accept(")")) {
            if case .string(let text) = token.kind {
                try advance()
                data.setField(path, "documentation", USDValue(text))
            } else {
                var key = try word()
                var operation: String?
                if ["prepend", "append", "add", "delete", "reorder"].contains(key) {
                    operation = key
                    key = try word()
                }
                try expect("=")
                if context == .prim, key == "relocates", operation == nil {
                    data.setField(path, "relocates", .relocates(try relocates(at: path)))
                } else {
                    let raw = try value()
                    try setMetadata(path, key: key, operation: operation, raw: raw, context: context)
                }
            }
            _ = try accept(";")
        }
    }

    /// `{ <source>: <target>, … }`, each path made absolute at the prim that authors it.
    private mutating func relocates(at path: USDLayer.Path) throws -> USDLayer.RelocatesMap {
        try expect("{")
        var map: USDLayer.RelocatesMap = [:]
        while !(try accept("}")) {
            let source = try Self.path(try value())
            try expect(":")
            let target = try Self.path(try value())
            map[Self.anchored(source, at: path)] = Self.anchored(target, at: path)
            _ = try accept(",")
        }
        return map
    }

    private mutating func setMetadata(_ path: USDLayer.Path, key: String, operation: String?, raw: Raw, context: Context) throws {
        switch (context, key) {
        case (.layer, "subLayers"):
            var paths: [String] = [], offsets: [USDLayer.TimeOffset] = []
            for item in Self.items(raw) {
                if case .offset(.asset(let asset), let offset, let scale) = item {
                    paths.append(asset)
                    offsets.append(USDLayer.TimeOffset(offset: offset, scale: scale))
                } else if case .asset(let asset) = item {
                    paths.append(asset)
                    offsets.append(USDLayer.TimeOffset())
                } else { throw failure("Invalid sublayer") }
            }
            data.setField(path, "subLayers", .strings(paths))
            data.setField(path, "subLayerOffsets", .offsets(offsets))
        case (_, "doc"):
            data.setField(path, "documentation", try Self.typed(raw, "string"))
        case (.prim, "references"):
            try edit(path, "references", operation, Self.items(raw).map(Self.reference))
        case (.prim, "payload"):
            try edit(path, "payload", operation, Self.items(raw).map { try Self.payload($0) })
        case (.prim, "inherits"), (.prim, "specializes"):
            try edit(path, key == "inherits" ? "inheritPaths" : "specializes", operation, Self.items(raw).map(Self.path).map { Self.anchored($0, at: path) })
        case (.prim, "apiSchemas"):
            try edit(path, "apiSchemas", operation, Self.items(raw).map { USDToken(try Self.text($0)) })
        case (.prim, "variantSets"):
            try edit(path, "variantSetNames", operation, Self.items(raw).map { try Self.text($0) })
        case (.prim, "clipSets"):
            try edit(path, "clipSets", operation, Self.items(raw).map { try Self.text($0) })
        case (.prim, "variants"):
            guard case .dictionary(let entries) = raw else { throw failure("Invalid variant selections") }
            var selections: [String: String] = [:]
            for entry in entries { selections[entry.key] = try Self.text(entry.value) }
            data.setField(path, "variantSelection", .variantSelection(selections))
        case (.property, "connectionPaths"), (.property, "targetPaths"):
            try edit(path, key, operation, Self.items(raw).map(Self.path).map { Self.anchored($0, at: path) })
        default:
            guard operation == nil || operation == "reorder" else { throw failure("List operation on \(key)") }
            if operation == "reorder" { return }
            data.setField(path, key, try Self.typed(raw, Self.metadataType(key, context) ?? Self.inferredType(raw)))
        }
    }

    /// Adds `items` to the list operation in `field` under `operation`, or sets an explicit list.
    private mutating func edit<T: USDLayer._ListOperationElement>(_ path: USDLayer.Path, _ field: String, _ operation: String?,
                                                                 _ items: [T]) throws {
        var list = data.field(path, field)?.value(as: USDLayer.ListOperation<T>.self) ?? USDLayer.ListOperation()
        switch operation {
        case nil: list = USDLayer.ListOperation(explicitItems: items)
        case "prepend": try list.setItems(items, for: .prepended)
        case "append", "add": try list.setItems(items, for: .appended)
        case "delete": try list.setItems(items, for: .deleted)
        default: return
        }
        data.setField(path, field, USDValue(list))
    }

    /// The type OpenUSD's schema gives a metadata field.
    static func metadataType(_ key: String, _ context: Context) -> String? {
        switch key {
        case "kind", "upAxis", "defaultPrim", "symmetryFunction", "interpolation", "colorSpace", "renderType",
             "connectability", "colorManagementSystem", "outputName": "token"
        case "active", "instanceable", "hidden", "noLoadHint": "bool"
        case "comment", "displayName", "displayGroup", "symmetricPeer", "prefix", "suffix", "owner", "sessionOwner",
             "renderSettingsPrimPath", "documentation": "string"
        case "startTimeCode", "endTimeCode", "timeCodesPerSecond", "framesPerSecond", "metersPerUnit", "kilogramsPerUnit",
             "framePrecision": "double"
        case "customData", "assetInfo", "customLayerData", "sdrMetadata", "clips", "symmetryArguments",
             "prefixSubstitutions", "suffixSubstitutions", "expressionVariables": "dictionary"
        case "elementSize": "int"
        case "allowedTokens", "displayGroupOrder": "token[]"
        case "permission": "permission"
        case "colorConfiguration": "asset"
        default: nil
        }
    }

    /// A type for a value of a field the schema doesn't know.
    static func inferredType(_ raw: Raw) -> String {
        switch raw {
        case .number: "double"
        case .string: "string"
        case .asset: "asset"
        case .word(let word) where word == "true" || word == "false": "bool"
        case .word: "token"
        case .dictionary: "dictionary"
        case .path: "path"
        default: "string"
        }
    }

    // MARK: Prims

    private mutating func primStatement(parent: USDLayer.Path) throws {
        guard let keyword = isWord, ["def", "over", "class"].contains(keyword) else { throw failure("Expected def, over or class") }
        try advance()
        var typeName: String?
        if case .identifier(let word) = token.kind {
            typeName = word
            try advance()
        }
        let name = try string()
        let path = parent.appendingChild(USDToken(name))
        guard USDToken.isValidIdentifier(name), data.createSpec(path, type: .prim, listedIn: "primChildren", parent: parent) else {
            throw failure("Invalid or repeated prim \(name)")
        }
        data.setField(path, "specifier", USDValue(keyword == "def" ? USDPrim.Specifier.def : keyword == "over" ? .over : .class))
        if let typeName { data.setField(path, "typeName", USDValue(USDToken(typeName))) }
        if token.kind == .punctuation(40) { try metadata(at: path, context: .prim) }
        try expect("{")
        try body(path)
        data.orderChildLists(path, ["variantSetChildren", "primChildren", "properties"])
    }

    /// A prim's or variant's statements, through the closing brace.
    private mutating func body(_ path: USDLayer.Path) throws {
        while !(try accept("}")) {
            if token.kind == .end { throw failure("Expected }") }
            if let keyword = isWord {
                if ["def", "over", "class"].contains(keyword) { try primStatement(parent: path); continue }
                if keyword == "variantSet" { try variantSet(path); continue }
                if keyword == "reorder" {
                    try advance()
                    if let next = isWord, next == "nameChildren" || next == "properties" {
                        try advance()
                        try expect("=")
                        let names = try Self.items(try value()).map { USDToken(try Self.text($0)) }
                        data.setField(path, next == "nameChildren" ? "primOrder" : "propertyOrder", .tokens(names))
                        _ = try accept(";")
                        continue
                    }
                    try property(path, operation: "reorder")
                    continue
                }
                if ["prepend", "append", "add", "delete"].contains(keyword) {
                    try advance()
                    try property(path, operation: keyword)
                    continue
                }
            }
            try property(path, operation: nil)
        }
    }

    private mutating func variantSet(_ path: USDLayer.Path) throws {
        try advance()
        let name = try string()
        let setPath = path.appendingVariantSet(USDToken(name))
        if data.spec(setPath) == nil, !data.createSpec(setPath, type: .variantSet, listedIn: "variantSetChildren", parent: path) {
            throw failure("Invalid variant set \(name)")
        }
        try expect("=")
        try expect("{")
        while !(try accept("}")) {
            let variant = try string()
            let variantPath = setPath.appendingVariant(USDToken(variant))
            guard data.createSpec(variantPath, type: .variant, listedIn: "variantChildren", parent: setPath) else {
                throw failure("Repeated variant \(variant)")
            }
            data.setField(variantPath, "specifier", USDValue(USDPrim.Specifier.over))
            if token.kind == .punctuation(40) { try metadata(at: variantPath, context: .prim) }
            try expect("{")
            try body(variantPath)
            data.orderChildLists(variantPath, ["variantSetChildren", "primChildren", "properties"])
        }
        _ = try accept(";")
    }

    // MARK: Properties

    private mutating func property(_ owner: USDLayer.Path, operation: String?) throws {
        var custom = false
        var variability: USDPrim.Property.Variability?
        while let word = isWord, ["custom", "uniform", "varying", "config"].contains(word) {
            if word == "custom" { custom = true } else { variability = word == "uniform" || word == "config" ? .uniform : .varying }
            try advance()
        }
        let isRelationship = isWord == "rel"
        var typeName = ""
        if isRelationship { try advance() } else {
            typeName = try word()
            if try accept("[") {
                try expect("]")
                typeName += "[]"
            }
        }
        let name = try word()
        let path = owner.appendingProperty(USDToken(name))
        var suffix: String?
        if try accept(".") { suffix = try word() }
        if data.spec(path) == nil {
            guard data.createSpec(path, type: isRelationship ? .relationship : .attribute, listedIn: "properties", parent: owner) else {
                throw failure("Invalid property \(name)")
            }
            if !isRelationship { data.setField(path, "typeName", USDValue(USDToken(typeName))) }
            data.setField(path, "custom", USDValue(custom))
            data.setField(path, "variability", USDValue(variability ?? (isRelationship ? .uniform : .varying)))
        }
        if try accept("=") {
            if isRelationship || suffix == "connect" {
                let field = isRelationship ? "targetPaths" : "connectionPaths"
                let raw = try value()
                if case .word("None") = raw {
                    data.setField(path, field, USDValue(USDLayer.ListOperation<USDLayer.Path>(explicitItems: [])))
                } else if operation != "reorder" {
                    let targets = try Self.items(raw).map(Self.path).map { Self.anchored($0, at: path) }
                    try edit(path, field, operation, targets)
                    // The text format makes a spec for each target or connection an explicit list holds.
                    if operation == nil {
                        let children = isRelationship ? "targetChildren" : "connectionChildren"
                        var names = data.names(path, children)
                        for target in targets where !names.contains(USDToken(target.text)) {
                            data.specs[path.appending(target: target).text] = SdfLayerData.SpecData(
                                type: isRelationship ? .relationshipTarget : .connection)
                            names.append(USDToken(target.text))
                        }
                        data.setNames(path, children, names)
                    }
                }
            } else if suffix == "timeSamples" {
                data.setField(path, "timeSamples", .timeSamples(try timeSamples(typeName)))
            } else if suffix == nil || suffix == "default" {
                data.setField(path, "default", try Self.typed(try value(), typeName))
            } else {
                _ = try value()
            }
        }
        if token.kind == .punctuation(40) { try metadata(at: path, context: .property) }
        _ = try accept(";")
    }

    private mutating func timeSamples(_ typeName: String) throws -> [Double: USDValue] {
        try expect("{")
        var samples: [Double: USDValue] = [:]
        while !(try accept("}")) {
            guard case .number(let spelling) = token.kind, let time = Double(spelling) else { throw failure("Expected a time") }
            try advance()
            try expect(":")
            samples[time] = try Self.typed(try value(), typeName)
            _ = try accept(",")
        }
        return samples
    }

    // MARK: Values

    private mutating func value() throws -> Raw {
        switch token.kind {
        case .number(let spelling):
            try advance()
            return .number(spelling)
        case .string(let text):
            try advance()
            return .string(text)
        case .identifier(let word):
            try advance()
            return .word(word)
        case .asset(let asset):
            try advance()
            return try offsetFollowing(.asset(asset))
        case .path(let path):
            try advance()
            return try offsetFollowing(.path(path))
        case .punctuation(40):
            try advance()
            var items: [Raw] = []
            while !(try accept(")")) {
                items.append(try value())
                _ = try accept(",")
            }
            return .tuple(items)
        case .punctuation(91):
            try advance()
            var items: [Raw] = []
            while !(try accept("]")) {
                items.append(try value())
                _ = try accept(",")
            }
            return .list(items)
        case .punctuation(123):
            return try dictionary()
        default:
            throw failure("Expected a value")
        }
    }

    /// An asset or path, with the reference target and layer offset that may follow it.
    private mutating func offsetFollowing(_ raw: Raw) throws -> Raw {
        var raw = raw
        if case .asset = raw, case .path(let target) = token.kind {
            try advance()
            raw = .tuple([raw, .path(target)])
        }
        // A layer offset, `(offset = …; scale = …)`, rather than the metadata of what the value belongs to.
        guard token.kind == .punctuation(40) else { return raw }
        var probe = lexer
        guard case .identifier(let key) = try probe.next().kind, key == "offset" || key == "scale" else { return raw }
        try advance()
        var offset = 0.0, scale = 1.0
        while !(try accept(")")) {
            let key = try word()
            try expect("=")
            guard case .number(let spelling) = token.kind, let number = Double(spelling) else { throw failure("Expected a number") }
            try advance()
            if key == "offset" { offset = number } else if key == "scale" { scale = number }
            _ = try accept(";")
        }
        return .offset(raw, offset, scale)
    }

    private mutating func dictionary() throws -> Raw {
        try expect("{")
        var entries: [(type: String, key: String, value: Raw)] = []
        while !(try accept("}")) {
            var type = try word()
            if try accept("[") {
                try expect("]")
                type += "[]"
            }
            let key: String
            if case .string(let text) = token.kind { key = text; try advance() } else { key = try word() }
            try expect("=")
            entries.append((type, key, type == "dictionary" ? try dictionary() : try value()))
            _ = try accept(";")
        }
        return .dictionary(entries)
    }

    // MARK: Typing values

    static func items(_ raw: Raw) -> [Raw] {
        if case .list(let items) = raw { return items }
        if case .word("None") = raw { return [] }
        return [raw]
    }

    static func text(_ raw: Raw) throws -> String {
        switch raw {
        case .string(let text), .word(let text), .asset(let text), .path(let text): return text
        default: throw USDLayerError(errorDescription: "Expected text")
        }
    }

    /// A path made absolute, as OpenUSD's text parser makes inherits, specializes, targets and connections: at the
    /// prim that authors it, without variant selections.
    static func anchored(_ path: USDLayer.Path, at spec: USDLayer.Path) -> USDLayer.Path {
        path.isAbsolute ? path : path.absolute(at: spec.primPath.strippingAllVariantSelections())
    }

    static func path(_ raw: Raw) throws -> USDLayer.Path {
        guard case .path(let text) = raw, let path = USDLayer.Path(validating: text) else {
            throw USDLayerError(errorDescription: "Expected a path")
        }
        return path
    }

    static func reference(_ raw: Raw) throws -> USDPrim.Reference {
        let (asset, prim, offset) = try arc(raw)
        return USDPrim.Reference(assetPath: asset, primPath: prim, layerOffset: offset)
    }

    static func payload(_ raw: Raw) throws -> USDPrim.Payload {
        let (asset, prim, offset) = try arc(raw)
        return USDPrim.Payload(assetPath: asset, primPath: prim, layerOffset: offset)
    }

    /// A reference's or payload's asset, prim path and layer offset.
    private static func arc(_ raw: Raw) throws -> (String?, USDLayer.Path?, USDLayer.TimeOffset) {
        switch raw {
        case .offset(let inner, let offset, let scale):
            let (asset, prim, _) = try arc(inner)
            return (asset, prim, USDLayer.TimeOffset(offset: offset, scale: scale))
        case .asset(let asset): return (asset, nil, USDLayer.TimeOffset())
        case .path: return (nil, try path(raw), USDLayer.TimeOffset())
        case .tuple(let parts) where parts.count == 2:
            guard case .asset(let asset) = parts[0], case .path(let prim) = parts[1] else { break }
            return (asset.isEmpty ? nil : asset, prim.isEmpty ? nil : try path(parts[1]), USDLayer.TimeOffset())
        default: break
        }
        throw USDLayerError(errorDescription: "Expected a reference")
    }

    /// `raw` as a value of the USD type `typeName`; `dictionary` for a `VtDictionary`, `permission` for one.
    static func typed(_ raw: Raw, _ typeName: String) throws -> USDValue {
        if case .word("None") = raw { return .block }
        if typeName.hasSuffix("[]") {
            let element = String(typeName.dropLast(2))
            var stored: [USDValue._Stored] = []
            for item in items(raw) {
                guard let value = try typed(item, element).stored else { throw USDLayerError(errorDescription: "Empty array element") }
                stored.append(value)
            }
            return USDValue(stored: USDValue._Stored(typeName: "VtArray<" + SdfValueTypes.cppName(element) + ">", value: stored,
                                                     count: stored.count))
        }
        func number() throws -> Double {
            switch raw {
            case .number(let spelling):
                if let value = Double(spelling) { return value }
                if spelling.hasSuffix("inf") { return spelling.hasPrefix("-") ? -.infinity : .infinity }
                return .nan
            case .word("true"): return 1
            case .word("false"): return 0
            default: throw USDLayerError(errorDescription: "Expected a number for \(typeName)")
            }
        }
        func numbers(_ count: Int) throws -> [Double] {
            guard case .tuple(let parts) = raw, parts.count == count else {
                throw USDLayerError(errorDescription: "Expected \(count) numbers for \(typeName)")
            }
            return try parts.map { try typed($0, "double").value(as: Double.self) ?? 0 }
        }
        func rows(_ count: Int) throws -> [Double] {
            guard case .tuple(let rows) = raw, rows.count == count else { throw USDLayerError(errorDescription: "Expected a matrix") }
            var result: [Double] = []
            for row in rows {
                guard case .tuple(let parts) = row, parts.count == count else { throw USDLayerError(errorDescription: "Expected a matrix row") }
                for part in parts { result.append(try typed(part, "double").value(as: Double.self) ?? 0) }
            }
            return result
        }
        /// An integer from its digits, which a double can't hold exactly past 2⁵³.
        func integer<T: FixedWidthInteger>(_ type: T.Type) throws -> T {
            if case .number(let spelling) = raw, let value = T(spelling.hasPrefix("+") ? String(spelling.dropFirst()) : spelling) { return value }
            let value = try number()
            guard let exact = T(exactly: value.rounded(.towardZero)) else {
                throw USDLayerError(errorDescription: "\(value) is out of range for \(typeName)")
            }
            return exact
        }
        let base = SdfValueTypes.base(typeName)
        switch base {
        case "bool": return USDValue(try number() != 0)
        case "uchar": return USDValue(try integer(UInt8.self))
        case "int": return USDValue(try integer(Int32.self))
        case "uint": return USDValue(try integer(UInt32.self))
        case "int64": return USDValue(try integer(Int64.self))
        case "uint64": return USDValue(try integer(UInt64.self))
        #if (os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64)
        case "half": return USDValue(stored: _USDHalves.stored("pxr_half::half", [try number()]))
        #else
        case "half": return USDValue(Float16(try number()))
        #endif
        case "float": return USDValue(Float(try number()))
        case "double": return USDValue(try number())
        case "timecode": return USDValue(USDLayer.TimeCode(try number()))
        case "string": return USDValue(try text(raw))
        case "token": return USDValue(USDToken(try text(raw)))
        case "asset": return USDValue(USDLayer.AssetPath(try text(raw)))
        case "path": return USDValue(try path(raw))
        case "pathExpression": return USDValue(USDLayer.PathExpression(try text(raw)))
        case "permission": return USDValue(try text(raw) == "private" ? USDLayer.Permission.private : .public)
        case "dictionary":
            guard case .dictionary(let entries) = raw else { throw USDLayerError(errorDescription: "Expected a dictionary") }
            var result: [String: USDValue] = [:]
            for entry in entries { result[entry.key] = try typed(entry.value, entry.type) }
            return .dictionary(result)
        case "matrix2d": let m = try rows(2); return USDValue(USDValue.Matrix2d(m[0], m[1], m[2], m[3]))
        case "matrix3d":
            let m = try rows(3)
            return USDValue(USDValue.Matrix3d(m[0], m[1], m[2], m[3], m[4], m[5], m[6], m[7], m[8]))
        case "matrix4d":
            let m = try rows(4)
            return USDValue(USDValue.Matrix4d(m[0], m[1], m[2], m[3], m[4], m[5], m[6], m[7], m[8], m[9], m[10], m[11],
                                              m[12], m[13], m[14], m[15]))
        #if (os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64)
        case "quath": return USDValue(stored: _USDHalves.stored("GfQuath", try numbers(4)))
        #else
        case "quath": let q = try numbers(4); return USDValue(USDValue.Quath(real: Float16(q[0]), imaginary: .init(Float16(q[1]), Float16(q[2]), Float16(q[3]))))
        #endif
        case "quatf": let q = try numbers(4); return USDValue(USDValue.Quatf(real: Float(q[0]), imaginary: .init(Float(q[1]), Float(q[2]), Float(q[3]))))
        case "quatd": let q = try numbers(4); return USDValue(USDValue.Quatd(real: q[0], imaginary: .init(q[1], q[2], q[3])))
        case "int2": let v = try numbers(2); return USDValue(USDValue.Vec2i(Int32(v[0]), Int32(v[1])))
        case "int3": let v = try numbers(3); return USDValue(USDValue.Vec3i(Int32(v[0]), Int32(v[1]), Int32(v[2])))
        case "int4": let v = try numbers(4); return USDValue(USDValue.Vec4i(Int32(v[0]), Int32(v[1]), Int32(v[2]), Int32(v[3])))
        #if (os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64)
        case "half2": return USDValue(stored: _USDHalves.stored("GfVec2h", try numbers(2)))
        case "half3": return USDValue(stored: _USDHalves.stored("GfVec3h", try numbers(3)))
        case "half4": return USDValue(stored: _USDHalves.stored("GfVec4h", try numbers(4)))
        #else
        case "half2": let v = try numbers(2); return USDValue(USDValue.Vec2h(Float16(v[0]), Float16(v[1])))
        case "half3": let v = try numbers(3); return USDValue(USDValue.Vec3h(Float16(v[0]), Float16(v[1]), Float16(v[2])))
        case "half4": let v = try numbers(4); return USDValue(USDValue.Vec4h(Float16(v[0]), Float16(v[1]), Float16(v[2]), Float16(v[3])))
        #endif
        case "float2": let v = try numbers(2); return USDValue(USDValue.Vec2f(Float(v[0]), Float(v[1])))
        case "float3": let v = try numbers(3); return USDValue(USDValue.Vec3f(Float(v[0]), Float(v[1]), Float(v[2])))
        case "float4": let v = try numbers(4); return USDValue(USDValue.Vec4f(Float(v[0]), Float(v[1]), Float(v[2]), Float(v[3])))
        case "double2": let v = try numbers(2); return USDValue(USDValue.Vec2d(v[0], v[1]))
        case "double3": let v = try numbers(3); return USDValue(USDValue.Vec3d(v[0], v[1], v[2]))
        case "double4": let v = try numbers(4); return USDValue(USDValue.Vec4d(v[0], v[1], v[2], v[3]))
        default:
            throw USDLayerError(errorDescription: "Unknown USD type \(typeName)")
        }
    }
}

/// USD value type names: their roleless base type and the C++ type OpenUSD keeps them as.
enum SdfValueTypes {
    /// The type without its role: `color3f` is `float3`, `frame4d` is `matrix4d`.
    static func base(_ name: String) -> String {
        for role in ["point", "normal", "vector", "color", "texCoord"] where name.hasPrefix(role) {
            let rest = name.dropFirst(role.count)
            guard rest.count == 2, let size = rest.first, size.isNumber, let precision = rest.last else { continue }
            return ["h": "half", "f": "float", "d": "double"][String(precision)].map { $0 + String(size) } ?? name
        }
        return name == "frame4d" ? "matrix4d" : name
    }

    static func cppName(_ name: String) -> String {
        let base = base(name)
        switch base {
        case "bool": return "bool"
        case "uchar": return "unsigned char"
        case "int": return "int"
        case "uint": return "unsigned int"
        case "int64": return "long long"
        case "uint64": return "unsigned long long"
        case "half": return "pxr_half::half"
        case "float", "double", "string": return base
        case "timecode": return "SdfTimeCode"
        case "token": return "TfToken"
        case "asset": return "SdfAssetPath"
        case "pathExpression": return "SdfPathExpression"
        case "matrix2d", "matrix3d", "matrix4d": return "GfMatrix" + base.dropFirst(6)
        case "quath", "quatf", "quatd": return "GfQuat" + base.dropFirst(4)
        default:
            // intN, halfN, floatN, doubleN.
            guard let size = base.last, size.isNumber else { return base }
            let kind = base.dropLast()
            let suffix = ["int": "i", "half": "h", "float": "f", "double": "d"][String(kind)] ?? ""
            return "GfVec\(size)\(suffix)"
        }
    }
}

extension USDValue {
    /// `None`: a value block, which hides weaker opinions.
    static var block: USDValue { USDValue(stored: _Stored(typeName: "SdfValueBlock", value: "None")) }
    var isBlock: Bool { stored?.typeName == "SdfValueBlock" }
}
