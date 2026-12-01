import SceneFormats

/// Reads one Crate layer's specs, including overrides, classes, value clips and reference, payload, inherit,
/// specialize and sublayer arcs with their layer offsets. Unrecognized spec fields are rejected rather than ignored.
extension USDLayer {
    private static let crateCompositionFields: Set<String> = [
        "relocates", "connectionChildren", "targetChildren", "spline"
    ]
    /// Structural fields consumed by the builder rather than exposed as metadata.
    private static let crateStructuralFields: Set<String> = [
        "typeName", "specifier", "primChildren", "properties", "variability", "custom", "default", "timeSamples",
        "connectionPaths", "targetPaths", "rootPrimChildren", "references", "payload", "subLayers", "subLayerOffsets",
        "inheritPaths", "specializes",
        "variantSetChildren", "variantChildren", "variantSetNames", "variantSelection"
    ]

    init(crate bytes: [UInt8]) throws(SceneFormatError) {
        let tables = try USDCSpecTables(bytes)
        let reader = try USDCValueReader(bytes, paths: tables.paths)
        var specs: [String: [String: UInt64]] = [:]
        var kinds: [String: USDCSpecTables.Spec.Kind] = [:]
        for spec in tables.specs {
            var fields: [String: UInt64] = [:]
            for index in tables.fieldTables.fieldSets[spec.fieldSetIndex...].prefix(while: { $0 != UInt32.max }) {
                let field = tables.fieldTables.fields[Int(index)]
                guard fields.updateValue(field.valueRepresentation, forKey: field.name) == nil else {
                    throw .malformed("Duplicate USDC field \(field.name) at \(spec.path)", offset: nil)
                }
            }
            specs[spec.path] = fields
            kinds[spec.path] = spec.kind
        }
        guard let rootFields = specs["/"], kinds["/"] == .pseudoRoot else {
            throw .malformed("USDC layer has no pseudo-root", offset: nil)
        }

        func names(_ fields: [String: UInt64], _ key: String) throws(SceneFormatError) -> [String] {
            guard let representation = fields[key] else { return [] }
            guard case .array(let values) = try reader.decode(representation) else {
                throw .malformed("Expected USDC token vector for \(key)", offset: nil)
            }
            return try values.map { value throws(SceneFormatError) in
                guard case .string(let name) = value else { throw .malformed("Expected USDC token in \(key)", offset: nil) }
                return name
            }
        }
        func metadata(_ fields: [String: UInt64], at path: String) throws(SceneFormatError) -> [String: USDValue] {
            var result: [String: USDValue] = [:]
            for (name, representation) in fields.sorted(by: { $0.key < $1.key }) {
                if Self.crateCompositionFields.contains(name) { throw .unsupported("USDC composition or animation field \(name) at \(path)") }
                // The selection is authored metadata in USDA, so both formats expose it as `variants`.
                if name == "variantSelection" { result["variants"] = try reader.decode(representation); continue }
                if Self.crateStructuralFields.contains(name) { continue }
                result[name] = try reader.decode(representation)
            }
            return result
        }
        /// A prim's reference or payload list operation, as the arcs it authors.
        func arcs(_ fields: [String: UInt64], _ key: String) throws(SceneFormatError) -> [USDReference] {
            guard let representation = fields[key] else { return [] }
            var values: [USDValue]
            switch try reader.decode(representation) {
            case .array(let list): values = list
            case let single: values = [single]
            }
            return try values.map { value throws(SceneFormatError) in
                guard case .tuple(let parts) = value, parts.count == 2 || parts.count == 4, case .asset(let asset) = parts[0],
                      case .path(let prim) = parts[1] else {
                    throw .malformed("Invalid USDC \(key) arc", offset: nil)
                }
                var offset = USDTimeOffset()
                if parts.count == 4, case .number(let start) = parts[2], case .number(let scale) = parts[3] {
                    offset = USDTimeOffset(offset: Double(start) ?? 0, scale: Double(scale) ?? 1)
                }
                return USDReference(assetPath: asset, primPath: prim.isEmpty ? nil : prim, timeOffset: offset)
            }
        }
        /// A prim's inherit or specialize list operation, as the paths it names.
        func paths(_ fields: [String: UInt64], _ key: String) throws(SceneFormatError) -> [String] {
            guard let representation = fields[key] else { return [] }
            var values: [USDValue]
            switch try reader.decode(representation) {
            case .array(let list): values = list
            case let single: values = [single]
            }
            return try values.map { value throws(SceneFormatError) in
                guard case .path(let path) = value else { throw .malformed("Invalid USDC \(key) path", offset: nil) }
                return path
            }
        }
        func property(_ name: String, in primPath: String) throws(SceneFormatError) -> [USDProperty] {
            let path = primPath + "." + name
            guard let fields = specs[path], let kind = kinds[path] else {
                throw .malformed("Missing USDC property spec \(path)", offset: nil)
            }
            func token(_ key: String) throws(SceneFormatError) -> String? {
                guard let representation = fields[key] else { return nil }
                guard case .string(let value) = try reader.decode(representation) else {
                    throw .malformed("Expected USDC token for \(key) at \(path)", offset: nil)
                }
                return value
            }
            var custom = false
            if let representation = fields["custom"] {
                guard case .boolean(let value) = try reader.decode(representation) else {
                    throw .malformed("Invalid USDC custom flag at \(path)", offset: nil)
                }
                custom = value
            }
            let variability: USDProperty.Variability = try token("variability") == "uniform" ? .uniform : .varying
            let extra = try metadata(fields, at: path)
            switch kind {
            case .attribute:
                // An override of a weaker attribute may author only metadata or a value.
                let typeName = try token("typeName")
                var result: [USDProperty] = []
                let value = try fields["default"].map { (representation) throws(SceneFormatError) in try reader.decode(representation) }
                let samples = try fields["timeSamples"].map { (representation) throws(SceneFormatError) in try reader.timeSamples(representation) } ?? []
                if value != nil || fields["connectionPaths"] == nil {
                    result.append(USDProperty(name: name, kind: .attribute, typeName: typeName, isCustom: custom,
                                              variability: variability, value: value, metadata: extra, timeSamples: samples))
                }
                if let connections = fields["connectionPaths"] {
                    var connection = USDProperty(name: name + ".connect", kind: .attribute, typeName: typeName, isCustom: custom,
                                                 variability: variability, value: try reader.decode(connections),
                                                 metadata: value == nil ? extra : [:])
                    connection.listEdits = try reader.listEdit(connections).map { [$0] } ?? []
                    result.append(connection)
                }
                return result
            case .relationship:
                let targets = try fields["targetPaths"].map { (representation) throws(SceneFormatError) in try reader.decode(representation) }
                var relationship = USDProperty(name: name, kind: .relationship, typeName: nil, isCustom: custom,
                                               variability: variability, value: targets, metadata: extra)
                if let representation = fields["targetPaths"] { relationship.listEdits = try reader.listEdit(representation).map { [$0] } ?? [] }
                return [relationship]
            default:
                throw .unsupported("USDC property spec kind \(kind) at \(path)")
            }
        }
        /// A prim or variant spec's contents: properties, children, metadata, arcs and variant sets.
        func build(path: String, name: String, fields: [String: UInt64], specifier: USDPrim.Specifier) throws(SceneFormatError) -> USDPrim {
            var typeName: String?
            if let representation = fields["typeName"] {
                guard case .string(let value) = try reader.decode(representation) else {
                    throw .malformed("Invalid USDC prim type at \(path)", offset: nil)
                }
                typeName = value
            }
            var properties: [USDProperty] = []
            for propertyName in try names(fields, "properties") {
                properties.append(contentsOf: try property(propertyName, in: path))
            }
            var children: [USDPrim] = []
            for childName in try names(fields, "primChildren") {
                children.append(try prim(named: childName, parent: path))
            }
            var sets: [USDVariantSet] = []
            for setName in try names(fields, "variantSetChildren") {
                let setPath = path + "{" + setName + "=}"
                guard let setFields = specs[setPath], kinds[setPath] == .variantSet else {
                    throw .malformed("Missing USDC variant set spec \(setPath)", offset: nil)
                }
                var variants: [USDVariantSet.Variant] = []
                for variantName in try names(setFields, "variantChildren") {
                    let variantPath = path + "{" + setName + "=" + variantName + "}"
                    guard let variantFields = specs[variantPath], kinds[variantPath] == .variant else {
                        throw .malformed("Missing USDC variant spec \(variantPath)", offset: nil)
                    }
                    let content = try build(path: variantPath, name: variantPath.split(separator: "/").last.map(String.init) ?? variantPath,
                                            fields: variantFields, specifier: .over)
                    variants.append(USDVariantSet.Variant(name: variantName, content: content))
                }
                sets.append(USDVariantSet(name: setName, variants: variants))
            }
            var result = USDPrim(name: name, path: path, typeName: typeName, metadata: try metadata(fields, at: path),
                                 properties: properties, children: children)
            result.specifier = specifier
            result.references = try arcs(fields, "references")
            result.payloads = try arcs(fields, "payload")
            result.inherits = try paths(fields, "inheritPaths")
            result.specializes = try paths(fields, "specializes")
            result.variantSets = sets
            return result
        }
        func prim(named name: String, parent: String) throws(SceneFormatError) -> USDPrim {
            let path = parent == "/" ? "/" + name : parent + "/" + name
            guard let fields = specs[path], kinds[path] == .prim else {
                throw .malformed("Missing USDC prim spec \(path)", offset: nil)
            }
            // An unauthored specifier is the schema's fallback, `over`.
            var specifier = USDPrim.Specifier.over
            if let specifierField = fields["specifier"] {
                guard case .string(let specifierName) = try reader.decode(specifierField),
                      let named = ["def": USDPrim.Specifier.def, "over": .over, "class": .class][specifierName] else {
                    throw .malformed("Invalid USDC specifier at \(path)", offset: nil)
                }
                specifier = named
            }
            return try build(path: path, name: name, fields: fields, specifier: specifier)
        }

        var layerMetadata = try metadata(rootFields, at: "/")
        if let representation = rootFields["subLayers"] {
            guard case .array(let layers) = try reader.decode(representation) else {
                throw .malformed("Invalid USDC subLayers", offset: nil)
            }
            layerMetadata["subLayers"] = .array(layers.map { value in
                if case .string(let asset) = value { return .asset(asset) }
                return value
            })
        }
        if let representation = rootFields["subLayerOffsets"] {
            layerMetadata["subLayerOffsets"] = try reader.decode(representation)
        }
        self.metadata = layerMetadata
        var roots: [USDPrim] = []
        for name in try names(rootFields, "primChildren") { roots.append(try prim(named: name, parent: "/")) }
        rootPrims = roots
    }
}
