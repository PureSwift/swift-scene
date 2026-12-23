import SceneFormats

/// Parses the standalone static subset, without interpreting schema-specific attribute types.
struct USDAParser {
    private var lexer: USDALexer
    private var token: USDALexer.Token
    private static let compositionKeys: Set<String> = ["payloads", "relocates"]
    /// The arcs a prim's metadata block authored, taken by the prim that owns the block.
    private struct Arcs {
        var references: [USDReference] = []
        var payloads: [USDReference] = []
        var inherits: [String] = []
        var specializes: [String] = []

        func apply(to prim: inout USDPrim) {
            prim.references = references
            prim.payloads = payloads
            prim.inherits = inherits
            prim.specializes = specializes
        }
    }
    private var arcs = Arcs()

    /// One key's arc statements: a plain list replaces weaker opinions, prepends and appends add to them.
    private struct ArcOps {
        var explicit: [USDReference]?
        var prepended: [USDReference] = []
        var appended: [USDReference] = []
    }
    private static let arcKeys: Set<String> = ["references", "payload", "inherits", "specializes"]
    private static let listOperations: Set<String> = ["add", "append", "prepend", "delete", "reorder"]

    init(bytes: [UInt8]) throws(SceneFormatError) {
        var lexer = try USDALexer(bytes: bytes)
        token = try lexer.next()
        self.lexer = lexer
    }

    mutating func parse() throws(SceneFormatError) -> ([String: USDValue], [USDPrim]) {
        let metadata = try metadata(depth: 0, layer: true)
        var prims: [USDPrim] = []
        var names: Set<String> = []
        while token.kind != .end {
            let prim = try prim(parent: "", depth: 0)
            guard names.insert(prim.name).inserted else { throw malformed("Duplicate root prim") }
            prims.append(prim)
        }
        return (metadata, prims)
    }

    private mutating func advance() throws(SceneFormatError) { token = try lexer.next() }

    private func malformed(_ message: String) -> SceneFormatError {
        .malformed(message, offset: token.offset)
    }

    private mutating func accept(_ character: UInt8) throws(SceneFormatError) -> Bool {
        guard token.kind == .punctuation(character) else { return false }
        try advance()
        return true
    }

    private mutating func require(_ character: UInt8) throws(SceneFormatError) {
        guard try accept(character) else {
            if token.kind == .end { throw .unexpectedEndOfData(offset: token.offset) }
            throw malformed("Expected '\(UnicodeScalar(character))'")
        }
    }

    private mutating func identifier(namespaced: Bool = false) throws(SceneFormatError) -> String {
        guard case .identifier(let name) = token.kind, USDALexer.isIdentifier(name, namespaced: namespaced) else {
            throw malformed("Expected USDA identifier")
        }
        try advance()
        return name
    }

    private mutating func typeName() throws(SceneFormatError) -> String {
        var name = try identifier()
        if try accept(91) { try require(93); name += "[]" }
        return name
    }

    private func checkDepth(_ depth: Int) throws(SceneFormatError) {
        // Swift debug builds use sizable recursive frames on small concurrency worker stacks.
        guard depth < 32 else { throw .unsupported("USDA nesting exceeds 32 levels") }
    }

    private mutating func prim(parent: String, depth: Int) throws(SceneFormatError) -> USDPrim {
        try checkDepth(depth)
        let specifier: USDPrim.Specifier
        switch token.kind {
        case .identifier("def"): specifier = .def
        case .identifier("over"): specifier = .over
        case .identifier("class"): specifier = .class
        default: throw malformed("Expected a prim definition")
        }
        try advance()
        let type: String?
        if case .identifier = token.kind { type = try identifier() } else { type = nil }
        guard case .string(let name) = token.kind else { throw malformed("Expected quoted prim name") }
        guard USDALexer.isIdentifier(name) else { throw .unsupported("USDA prim names must be ASCII identifiers") }
        try advance()
        let path = parent + "/" + name
        arcs = Arcs()
        let metadata = try metadata(depth: depth + 1)
        let primArcs = arcs
        arcs = Arcs()
        try require(123)
        var result = try primBody(path: path, name: name, typeName: type, metadata: metadata, depth: depth)
        result.specifier = specifier
        primArcs.apply(to: &result)
        return result
    }

    /// The contents of a prim's braces, after the opening brace, through the closing one.
    private mutating func primBody(path: String, name: String, typeName: String?, metadata: [String: USDValue],
                                   depth: Int) throws(SceneFormatError) -> USDPrim {
        var children: [USDPrim] = []
        var properties: [USDProperty] = []
        var childNames: Set<String> = []
        var propertyNames: Set<String> = []
        var variantSets: [USDVariantSet] = []
        var variantSetNames: Set<String> = []
        while token.kind != .punctuation(125) {
            if token.kind == .end { throw .unexpectedEndOfData(offset: token.offset) }
            if token.kind == .identifier("variantSet") {
                let set = try variantSet(parent: path, depth: depth + 1)
                guard variantSetNames.insert(set.name).inserted else { throw malformed("Duplicate variant set") }
                variantSets.append(set)
            } else if case .identifier(let word) = token.kind, ["def", "over", "class"].contains(word) {
                let child = try prim(parent: path, depth: depth + 1)
                guard childNames.insert(child.name).inserted else { throw malformed("Duplicate child prim") }
                children.append(child)
            } else {
                // Reordering children, properties or targets changes nothing composed here.
                guard let property = try property(depth: depth + 1) else { continue }
                if propertyNames.insert(property.name).inserted {
                    properties.append(property)
                } else if let index = properties.firstIndex(where: { $0.name == property.name }),
                          properties[index].kind == property.kind, property.kind == .relationship || property.name.hasSuffix(".connect"),
                          !properties[index].listEdits.isEmpty, !property.listEdits.isEmpty {
                    // One list operation's parts (`prepend`, `append`, `delete` …) are authored as separate statements.
                    var edit = properties[index].listEdits[0]
                    let other = property.listEdits[0]
                    edit.added += other.added
                    edit.prepended += other.prepended
                    edit.appended += other.appended
                    edit.deleted += other.deleted
                    var merged = USDProperty(name: property.name, kind: property.kind, typeName: properties[index].typeName,
                                             isCustom: properties[index].isCustom, variability: properties[index].variability,
                                             value: .array(edit.applied(to: [])),
                                             metadata: properties[index].metadata.merging(property.metadata) { a, _ in a })
                    merged.listEdits = [edit]
                    properties[index] = merged
                } else if let index = properties.firstIndex(where: { $0.name == property.name }),
                          properties[index].kind == .attribute, property.kind == .attribute,
                          properties[index].typeName == property.typeName, properties[index].variability == property.variability {
                    // Statements of one attribute (its default and its time samples, or the same one again) make one
                    // spec, the later statement's values and metadata winning, as OpenUSD's parser reads them.
                    let earlier = properties[index]
                    properties[index] = USDProperty(name: earlier.name, kind: earlier.kind, typeName: earlier.typeName,
                                                    isCustom: earlier.isCustom || property.isCustom, variability: earlier.variability,
                                                    value: property.value ?? earlier.value,
                                                    metadata: earlier.metadata.merging(property.metadata) { _, later in later },
                                                    timeSamples: property.timeSamples.isEmpty ? earlier.timeSamples : property.timeSamples)
                } else {
                    throw malformed("Duplicate property")
                }
            }
        }
        try advance()
        _ = try accept(59)
        var result = USDPrim(name: name, path: path, typeName: typeName, metadata: metadata, properties: properties, children: children)
        result.variantSets = variantSets
        return result
    }

    /// `variantSet "name" = { "variant" (metadata) { body } ... }`. A variant's content is a prim spec whose path
    /// carries the selection, and its children's paths continue from that.
    private mutating func variantSet(parent: String, depth: Int) throws(SceneFormatError) -> USDVariantSet {
        try checkDepth(depth)
        try advance()
        guard case .string(let name) = token.kind, USDALexer.isIdentifier(name) else {
            throw malformed("Expected a variant set name")
        }
        try advance()
        try require(61)
        try require(123)
        var variants: [USDVariantSet.Variant] = []
        var seen = Set<String>()
        while token.kind != .punctuation(125) {
            guard case .string(let variantName) = token.kind, !variantName.isEmpty,
                  variantName.allSatisfy({ $0 == "_" || $0 == "-" || $0 == "|" || $0.isLetter || $0.isNumber }) else {
                throw malformed("Expected a variant name")
            }
            guard seen.insert(variantName).inserted else { throw malformed("Duplicate variant") }
            try advance()
            let path = parent + "{" + name + "=" + variantName + "}"
            arcs = Arcs()
            let metadata = try metadata(depth: depth + 1)
            let variantArcs = arcs
            arcs = Arcs()
            try require(123)
            var content = try primBody(path: path, name: path.split(separator: "/").last.map(String.init) ?? path,
                                       typeName: nil, metadata: metadata, depth: depth + 1)
            variantArcs.apply(to: &content)
            variants.append(USDVariantSet.Variant(name: variantName, content: content))
        }
        try advance()
        _ = try accept(59)
        return USDVariantSet(name: name, variants: variants)
    }

    /// A property statement, or nil for one that only reorders.
    private mutating func property(depth: Int) throws(SceneFormatError) -> USDProperty? {
        var custom = false
        var variability = USDProperty.Variability.varying
        var sawVariability = false
        var operation: String?
        if case .identifier(let word) = token.kind, Self.listOperations.contains(word) {
            operation = word
            try advance()
            if word == "reorder", token.kind == .identifier("nameChildren") || token.kind == .identifier("properties") {
                try advance()
                try require(61)
                _ = try value(depth: depth)
                _ = try accept(59)
                return nil
            }
        }
        while case .identifier(let word) = token.kind {
            if word == "custom" {
                guard !custom else { throw malformed("Duplicate custom qualifier") }
                custom = true
            } else if word == "uniform" || word == "varying" {
                guard !sawVariability else { throw malformed("Duplicate variability qualifier") }
                sawVariability = true
                variability = word == "uniform" ? .uniform : .varying
            } else { break }
            try advance()
        }
        let relationship = token.kind == .identifier("rel")
        // A relationship is uniform unless declared `varying`.
        if relationship, !sawVariability { variability = .uniform }
        let type: String?
        if relationship { try advance(); type = nil } else { type = try typeName() }
        var name = try identifier(namespaced: true)
        var connection = false
        if try accept(46) {
            let suffix = try identifier()
            if suffix == "timeSamples", !relationship {
                try require(61)
                let samples = try timeSamples(depth: depth)
                let metadata = try metadata(depth: depth)
                _ = try accept(59)
                return USDProperty(name: name, kind: .attribute, typeName: type, isCustom: custom, variability: variability,
                                   value: nil, metadata: metadata, timeSamples: samples)
            }
            guard !relationship, suffix == "connect", name.hasPrefix("inputs:") || name.hasPrefix("outputs:") else {
                throw .unsupported("USDA non-shading connections")
            }
            name += ".connect"
            connection = true
        }
        let value: USDValue?
        if try accept(61) { value = try self.value(depth: depth) } else { value = nil }
        if connection, value == nil { throw malformed("Missing connection targets") }
        var targets: [USDValue] = []
        if relationship || connection, let value {
            if case .array(let array) = value { targets = array }
            else if value == .blocked { targets = [] }
            else { targets = [value] }
            guard targets.allSatisfy({ if case .path = $0 { return true }; return false }) else {
                throw malformed("Relationship and connection targets must be paths")
            }
        }
        let metadata = try metadata(depth: depth)
        _ = try accept(59)
        guard let operation else {
            return USDProperty(name: name, kind: relationship ? .relationship : .attribute,
                               typeName: type, isCustom: custom, variability: variability, value: value, metadata: metadata)
        }
        guard relationship || connection, value != nil, value != .blocked else {
            throw malformed("List operations apply to relationship and connection targets")
        }
        if operation == "reorder" { return nil }
        var edit = USDListEdit()
        switch operation {
        case "prepend": edit.prepended = targets
        case "append": edit.appended = targets
        case "add": edit.added = targets
        default: edit.deleted = targets
        }
        var result = USDProperty(name: name, kind: relationship ? .relationship : .attribute, typeName: type, isCustom: custom,
                                 variability: variability, value: .array(edit.applied(to: [])), metadata: metadata)
        result.listEdits = [edit]
        return result
    }

    /// `{ time: value, ... }`, in time order.
    private mutating func timeSamples(depth: Int) throws(SceneFormatError) -> [USDTimeSample] {
        try require(123)
        try checkDepth(depth + 1)
        var samples: [USDTimeSample] = []
        while token.kind != .punctuation(125) {
            guard case .number(let spelling) = token.kind, let time = Double(spelling) else {
                throw malformed("Expected a time code")
            }
            try advance()
            try require(58)
            samples.append(USDTimeSample(time: time, value: try value(depth: depth + 1)))
            guard try accept(44) || token.kind == .punctuation(125) else { throw malformed("Expected , or } in time samples") }
        }
        try advance()
        return samples.sorted { $0.time < $1.time }
    }

    private mutating func metadata(depth: Int, layer: Bool = false) throws(SceneFormatError) -> [String: USDValue] {
        guard try accept(40) else { return [:] }
        try checkDepth(depth)
        var result: [String: USDValue] = [:]
        // A prim may prepend and append to the same list, and the two statements combine, prepended first.
        var prepended: [String: [USDValue]] = [:], appended: [String: [USDValue]] = [:]
        var arcOps: [String: ArcOps] = [:]
        while token.kind != .punctuation(41) {
            // A bare string is the documentation, as `doc = "…"`.
            if case .string(let text) = token.kind {
                try advance()
                guard result.updateValue(.string(text), forKey: "doc") == nil else { throw malformed("Duplicate metadata key") }
                _ = try accept(59)
                continue
            }
            var name = try identifier()
            var operation: String?
            if Self.listOperations.contains(name) {
                // Only list operations that add to an empty weaker list can be applied to a standalone layer.
                guard name == "prepend" || name == "append" || name == "add" else {
                    throw .unsupported("USDA metadata list operation \(name)")
                }
                operation = name
                name = try identifier()
                guard ["apiSchemas", "variantSets"].contains(name) || Self.arcKeys.contains(name) else {
                    throw .unsupported("USDA metadata list operations")
                }
            }
            if Self.compositionKeys.contains(name) {
                throw .unsupported("USDA composition metadata: \(name)")
            }
            try require(61)
            if Self.arcKeys.contains(name) {
                guard !layer else { throw malformed("\(name) is not layer metadata") }
                let list = name == "inherits" || name == "specializes" ? try pathList() : try referenceList()
                var ops = arcOps[name] ?? ArcOps()
                switch operation {
                case "prepend": ops.prepended += list
                case "append", "add": ops.appended += list
                default:
                    guard ops.explicit == nil else { throw malformed("Duplicate metadata key") }
                    ops.explicit = list
                }
                arcOps[name] = ops
                _ = try accept(59)
                continue
            }
            if name == "subLayers" {
                guard layer else { throw malformed("subLayers is layer metadata") }
                let list = try referenceList(allowPrimPaths: false)
                guard result.updateValue(.array(list.map { .asset($0.assetPath) }), forKey: name) == nil else {
                    throw malformed("Duplicate metadata key")
                }
                if list.contains(where: { !$0.timeOffset.isIdentity }) {
                    result["subLayerOffsets"] = .array(list.map {
                        .tuple([.number(String($0.timeOffset.offset)), .number(String($0.timeOffset.scale))])
                    })
                }
                _ = try accept(59)
                continue
            }
            var value = try value(depth: depth + 1)
            if name == "apiSchemas" {
                if value == .blocked { value = .array([]) }
                guard case .array(let values) = value,
                      values.allSatisfy({ if case .string = $0 { return true }; return false }) else {
                    throw malformed("USD API schemas must be a token list")
                }
                if operation == "prepend" { prepended[name, default: []] += values; _ = try accept(59); continue }
                if operation == "append" || operation == "add" { appended[name, default: []] += values; _ = try accept(59); continue }
            }
            guard result.updateValue(value, forKey: name) == nil else { throw malformed("Duplicate metadata key") }
            _ = try accept(59)
        }
        try advance()
        for (name, ops) in arcOps {
            let list = ops.explicit.map { $0 + ops.prepended + ops.appended } ?? ops.prepended + ops.appended
            switch name {
            case "references": arcs.references = list
            case "payload": arcs.payloads = list
            case "inherits": arcs.inherits = list.compactMap(\.primPath)
            default: arcs.specializes = list.compactMap(\.primPath)
            }
        }
        for name in Set(prepended.keys).union(appended.keys) {
            guard result[name] == nil else { throw malformed("Duplicate metadata key") }
            result[name] = .array((prepended[name] ?? []) + (appended[name] ?? []))
        }
        return result
    }

    /// `</Prim>` or a list of them, as arcs into this layer stack.
    private mutating func pathList() throws(SceneFormatError) -> [USDReference] {
        var result: [USDReference] = []
        func item(_ parser: inout USDAParser) throws(SceneFormatError) {
            guard case .path(let path) = parser.token.kind else { throw parser.malformed("Expected a prim path") }
            try parser.advance()
            result.append(USDReference(assetPath: "", primPath: path))
        }
        if token.kind == .identifier("None") { try advance(); return [] }
        if try accept(91) {
            while !(try accept(93)) {
                try item(&self)
                if try accept(93) { break }
                try require(44)
            }
        } else {
            try item(&self)
        }
        return result
    }

    /// `@asset@</Prim>`, `</Prim>` (in this layer) or a list of them, each optionally followed by a layer
    /// offset block, `(offset = 10; scale = 2)`.
    private mutating func referenceList(allowPrimPaths: Bool = true) throws(SceneFormatError) -> [USDReference] {
        var result: [USDReference] = []
        func item(_ parser: inout USDAParser) throws(SceneFormatError) {
            switch parser.token.kind {
            case .asset(let asset):
                try parser.advance()
                var primPath: String?
                if allowPrimPaths, case .path(let path) = parser.token.kind { primPath = path; try parser.advance() }
                result.append(USDReference(assetPath: asset, primPath: primPath))
            case .path(let path) where allowPrimPaths:
                try parser.advance()
                result.append(USDReference(assetPath: "", primPath: path))
            default:
                throw parser.malformed("Expected an asset reference")
            }
            if try parser.accept(40) {
                var offset = USDTimeOffset()
                while !(try parser.accept(41)) {
                    let key = try parser.identifier()
                    try parser.require(61)
                    guard case .number(let spelling) = parser.token.kind, let number = Double(spelling), number.isFinite else {
                        throw parser.malformed("Expected a layer offset number")
                    }
                    try parser.advance()
                    switch key {
                    case "offset": offset.offset = number
                    case "scale": offset.scale = number
                    default: throw .unsupported("USDA arc metadata \(key)")
                    }
                    _ = try parser.accept(59)
                }
                let last = result.removeLast()
                result.append(USDReference(assetPath: last.assetPath, primPath: last.primPath, timeOffset: offset))
            }
        }
        if token.kind == .identifier("None") { try advance(); return [] }
        if try accept(91) {
            while !(try accept(93)) {
                try item(&self)
                if try accept(93) { break }
                try require(44)
            }
        } else {
            try item(&self)
        }
        return result
    }

    private mutating func value(depth: Int) throws(SceneFormatError) -> USDValue {
        try checkDepth(depth)
        switch token.kind {
        case .string(let string): try advance(); return .string(string)
        case .asset(let asset): try advance(); return .asset(asset)
        case .path(let path): try advance(); return .path(path)
        case .number(let number): try advance(); return .number(number)
        case .identifier("true"), .identifier("True"): try advance(); return .boolean(true)
        case .identifier("false"), .identifier("False"): try advance(); return .boolean(false)
        case .identifier("None"): try advance(); return .blocked
        case .punctuation(91): return .array(try sequence(closing: 93, depth: depth))
        case .punctuation(40): return .tuple(try sequence(closing: 41, depth: depth))
        case .punctuation(123):
            try advance()
            var result: [String: USDTypedValue] = [:]
            while token.kind != .punctuation(125) {
                let type = try typeName()
                let key: String
                if case .string(let string) = token.kind { key = string; try advance() }
                else { key = try identifier(namespaced: true) }
                try require(61)
                let entry = USDTypedValue(typeName: type, value: try value(depth: depth + 1))
                guard result.updateValue(entry, forKey: key) == nil else { throw malformed("Duplicate dictionary key") }
                _ = try accept(59)
            }
            try advance()
            return .dictionary(result)
        case .end: throw .unexpectedEndOfData(offset: token.offset)
        default: throw malformed("Expected USDA value")
        }
    }

    private mutating func sequence(closing: UInt8, depth: Int) throws(SceneFormatError) -> [USDValue] {
        try advance()
        var values: [USDValue] = []
        if try accept(closing) { return values }
        while true {
            values.append(try value(depth: depth + 1))
            if try accept(closing) { return values }
            try require(44)
            if try accept(closing) { return values }
        }
    }
}