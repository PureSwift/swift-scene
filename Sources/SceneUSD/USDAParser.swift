import SceneFormats

/// Parses the standalone static subset, without interpreting schema-specific attribute types.
struct USDAParser {
    private var lexer: USDALexer
    private var token: USDALexer.Token
    private static let compositionKeys: Set<String> = [
        "payloads", "inherits", "specializes", "relocates", "clips"
    ]
    /// The reference and payload arcs a prim's metadata block authored, taken by the prim that owns the block.
    private var arcs: (references: [USDReference], payloads: [USDReference]) = ([], [])

    /// One key's reference statements: a plain list replaces weaker opinions, prepends and appends add to them.
    private struct ArcOps {
        var explicit: [USDReference]?
        var prepended: [USDReference] = []
        var appended: [USDReference] = []
    }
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
        arcs = ([], [])
        let metadata = try metadata(depth: depth + 1)
        let primArcs = arcs
        arcs = ([], [])
        try require(123)
        var result = try primBody(path: path, name: name, typeName: type, metadata: metadata, depth: depth)
        result.specifier = specifier
        result.references = primArcs.references
        result.payloads = primArcs.payloads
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
                let property = try property(depth: depth + 1)
                if propertyNames.insert(property.name).inserted {
                    properties.append(property)
                } else if let index = properties.firstIndex(where: { $0.name == property.name }),
                          properties[index].kind == .attribute, property.kind == .attribute,
                          properties[index].timeSamples.isEmpty != property.timeSamples.isEmpty,
                          properties[index].value == nil || property.value == nil {
                    // A default and its time samples are authored as two statements of one attribute.
                    var merged = properties[index]
                    let other = property
                    merged = USDProperty(name: merged.name, kind: merged.kind, typeName: merged.typeName ?? other.typeName,
                                         isCustom: merged.isCustom || other.isCustom,
                                         variability: merged.variability == .uniform || other.variability == .uniform ? .uniform : .varying,
                                         value: merged.value ?? other.value, metadata: merged.metadata.merging(other.metadata) { a, _ in a },
                                         timeSamples: merged.timeSamples.isEmpty ? other.timeSamples : merged.timeSamples)
                    properties[index] = merged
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
            arcs = ([], [])
            let metadata = try metadata(depth: depth + 1)
            let variantArcs = arcs
            arcs = ([], [])
            try require(123)
            var content = try primBody(path: path, name: path.split(separator: "/").last.map(String.init) ?? path,
                                       typeName: nil, metadata: metadata, depth: depth + 1)
            content.references = variantArcs.references
            content.payloads = variantArcs.payloads
            variants.append(USDVariantSet.Variant(name: variantName, content: content))
        }
        try advance()
        _ = try accept(59)
        return USDVariantSet(name: name, variants: variants)
    }

    private mutating func property(depth: Int) throws(SceneFormatError) -> USDProperty {
        var custom = false
        var variability = USDProperty.Variability.varying
        var sawVariability = false
        while case .identifier(let word) = token.kind {
            if Self.listOperations.contains(word) { throw .unsupported("USDA list operations") }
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
        if relationship || connection, let value {
            let targets: [USDValue]
            if case .array(let array) = value { targets = array }
            else if value == .blocked { targets = [] }
            else { targets = [value] }
            guard targets.allSatisfy({ if case .path = $0 { return true }; return false }) else {
                throw malformed("Relationship and connection targets must be paths")
            }
        }
        let metadata = try metadata(depth: depth)
        _ = try accept(59)
        return USDProperty(name: name, kind: relationship ? .relationship : .attribute,
                           typeName: type, isCustom: custom, variability: variability, value: value, metadata: metadata)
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
            var name = try identifier()
            var operation: String?
            if Self.listOperations.contains(name) {
                // Only list operations that add to an empty weaker list can be applied to a standalone layer.
                guard name == "prepend" || name == "append" || name == "add" else {
                    throw .unsupported("USDA metadata list operation \(name)")
                }
                operation = name
                name = try identifier()
                guard ["apiSchemas", "references", "payload", "variantSets"].contains(name) else {
                    throw .unsupported("USDA metadata list operations")
                }
            }
            if Self.compositionKeys.contains(name) {
                throw .unsupported("USDA composition metadata: \(name)")
            }
            try require(61)
            if name == "references" || name == "payload" {
                guard !layer else { throw malformed("\(name) is not layer metadata") }
                let list = try referenceList()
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
                _ = try accept(59)
                continue
            }
            let value = try value(depth: depth + 1)
            if name == "apiSchemas" {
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
            if name == "references" { arcs.references = list } else { arcs.payloads = list }
        }
        for name in Set(prepended.keys).union(appended.keys) {
            guard result[name] == nil else { throw malformed("Duplicate metadata key") }
            result[name] = .array((prepended[name] ?? []) + (appended[name] ?? []))
        }
        return result
    }

    /// `@asset@</Prim>`, `</Prim>` (in this layer) or a list of them, each optionally followed by a layer
    /// offset block, which is skipped: offsets only retime animation, and animation is not read.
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
                var depth = 1
                while depth > 0 {
                    switch parser.token.kind {
                    case .punctuation(40): depth += 1
                    case .punctuation(41): depth -= 1
                    case .end: throw .unexpectedEndOfData(offset: parser.token.offset)
                    default: break
                    }
                    try parser.advance()
                }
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