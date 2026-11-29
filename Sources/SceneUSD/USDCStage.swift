import SceneFormats

/// Builds a static `USDStage` from a single Crate layer. Only definitions are supported; overrides, classes,
/// composition arcs, variants, time samples and unrecognized spec fields are rejected rather than ignored.
extension USDStage {
    private static let crateCompositionFields: Set<String> = [
        "references", "payload", "inheritPaths", "specializes", "variantSelection", "variantSetNames",
        "variantChildren", "timeSamples", "subLayers", "subLayerOffsets", "clips", "relocates",
        "instanceable", "connectionChildren", "targetChildren", "spline"
    ]
    /// Structural fields consumed by the builder rather than exposed as metadata.
    private static let crateStructuralFields: Set<String> = [
        "typeName", "specifier", "primChildren", "properties", "variability", "custom", "default",
        "connectionPaths", "targetPaths", "rootPrimChildren"
    ]

    public init(crate bytes: [UInt8]) throws(SceneFormatError) {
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
                if Self.crateStructuralFields.contains(name) { continue }
                result[name] = try reader.decode(representation)
            }
            return result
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
                guard let typeName = try token("typeName") else { throw .malformed("USDC attribute \(path) has no type", offset: nil) }
                var result: [USDProperty] = []
                let value = try fields["default"].map { (representation) throws(SceneFormatError) in try reader.decode(representation) }
                if value != nil || fields["connectionPaths"] == nil {
                    result.append(USDProperty(name: name, kind: .attribute, typeName: typeName, isCustom: custom,
                                              variability: variability, value: value, metadata: extra))
                }
                if let connections = fields["connectionPaths"] {
                    result.append(USDProperty(name: name + ".connect", kind: .attribute, typeName: typeName, isCustom: custom,
                                              variability: variability, value: try reader.decode(connections),
                                              metadata: value == nil ? extra : [:]))
                }
                return result
            case .relationship:
                let targets = try fields["targetPaths"].map { (representation) throws(SceneFormatError) in try reader.decode(representation) }
                return [USDProperty(name: name, kind: .relationship, typeName: nil, isCustom: custom,
                                    variability: variability, value: targets, metadata: extra)]
            default:
                throw .unsupported("USDC property spec kind \(kind) at \(path)")
            }
        }
        func prim(named name: String, parent: String) throws(SceneFormatError) -> USDPrim {
            let path = parent == "/" ? "/" + name : parent + "/" + name
            guard let fields = specs[path], kinds[path] == .prim else {
                throw .malformed("Missing USDC prim spec \(path)", offset: nil)
            }
            guard let specifier = fields["specifier"], try reader.decode(specifier) == .string("def") else {
                throw .unsupported("USDC override or class prim at \(path)")
            }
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
            return USDPrim(name: name, path: path, typeName: typeName, metadata: try metadata(fields, at: path),
                           properties: properties, children: children)
        }

        self.metadata = try metadata(rootFields, at: "/")
        var roots: [USDPrim] = []
        for name in try names(rootFields, "primChildren") { roots.append(try prim(named: name, parent: "/")) }
        rootPrims = roots
    }
}
