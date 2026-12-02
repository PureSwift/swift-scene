import Synchronization

// OpenUSD's schema registry, from the schemas `UsdSchemaDefinitions.swift` records: which schemas exist, their kinds
// and ancestors (for `UsdPrim::IsA`), and the prim definition a prim's type and applied API schemas compose to (for
// the properties schemas define, with their types, variability and fallback values, and the API schemas they build
// in), as `UsdSchemaRegistry` and `UsdPrimDefinition` give them.

/// A schema OpenUSD registers.
struct UsdSchemaInfo: Sendable {
    enum Kind: Sendable { case abstractBase, abstractTyped, concreteTyped, nonAppliedAPI, singleApplyAPI, multipleApplyAPI }

    let identifier: String
    let kind: Kind
    /// The schemas it derives from, nearest first.
    let ancestors: [String]

    var isTyped: Bool { kind == .abstractTyped || kind == .concreteTyped }
}

/// The properties and API schemas a prim's type and applied API schemas define, as `UsdPrimDefinition` composes them.
struct UsdPrimDefinition: Sendable {
    static let empty = UsdPrimDefinition(appliedSchemas: [], properties: [:])

    /// The API schemas applied, authored or built in, each once: `UsdPrim::GetAppliedSchemas`.
    let appliedSchemas: [String]
    /// The properties defined, by name: their specs' paths in the registry's layer.
    let properties: [String: String]

    /// A property's definition, as the weakest opinion of it.
    func node(_ name: String) -> UsdNode? {
        properties[name].map { UsdNode(layer: UsdSchemaRegistry.layer, path: $0, offset: USDLayer.TimeOffset(), mappings: [],
                                       stackIdentifier: "") }
    }
}

enum UsdSchemaRegistry {
    /// The schemas, by identifier.
    static let infos: [String: UsdSchemaInfo] = Dictionary(uniqueKeysWithValues: schemaInfos.map { ($0.identifier, $0) })

    /// The concrete typed and applied API schemas' definitions.
    static let layer: SdfLayerData = {
        let layer = SdfLayerData(identifier: "anon:schemas", displayName: "", isAnonymous: true, filePath: nil)
        do { try SdfTextReader.read(Array(definitionsText.utf8), into: layer) } catch {
            preconditionFailure("SceneUSDKit's schema definitions don't read: \(error)")
        }
        return layer
    }()

    private static let cache = Mutex<[String: UsdPrimDefinition]>([:])

    /// Whether a prim of `typeName` is the schema or derives from it: `UsdPrim::IsA`.
    static func isA(_ typeName: String, _ schema: String) -> Bool {
        guard let info = infos[typeName], info.isTyped, !schema.isEmpty else { return false }
        return typeName == schema || info.ancestors.contains(schema)
    }

    /// The schema an applied name (`Name`, or `Name:instance` for a multiple-apply schema) applies, and its instance.
    static func applied(_ name: String) -> (info: UsdSchemaInfo, instance: String?)? {
        if let info = infos[name] { return info.kind == .singleApplyAPI ? (info, nil) : nil }
        guard let colon = name.firstIndex(of: ":"), let info = infos[String(name[..<colon])], info.kind == .multipleApplyAPI else {
            return nil
        }
        let instance = String(name[name.index(after: colon)...])
        return instance.isEmpty ? nil : (info, instance)
    }

    /// The definition a prim of `typeName` with `apiSchemas` authored composes to: its type's definition, then each
    /// applied API schema's in order, a property's first definition winning. Names of schemas OpenUSD doesn't
    /// register, or that can't be applied as written, are left out.
    static func definition(typeName: String, apiSchemas: [String]) -> UsdPrimDefinition {
        if typeName.isEmpty && apiSchemas.isEmpty { return .empty }
        let key = typeName + "|" + apiSchemas.joined(separator: ",")
        if let known = cache.withLock({ $0[key] }) { return known }
        var appliedNames: [String] = []
        var properties: [String: String] = [:]
        func add(_ identifier: String, instance: String?) {
            let path = USDLayer.Path(unchecked: "/" + identifier)
            func named(_ text: String) -> String {
                instance.map { text.replacing("__INSTANCE_NAME__", with: $0) } ?? text
            }
            let builtIn = layer.field(path, "apiSchemas")?.value(as: USDLayer.ListOperation<USDToken>.self)?.applied(to: []) ?? []
            for schema in builtIn.map({ named($0.string) }) where !appliedNames.contains(schema) { appliedNames.append(schema) }
            for name in layer.names(path, "properties") {
                let property = named(name.string)
                if properties[property] == nil { properties[property] = path.text + "." + name.string }
            }
        }
        if infos[typeName]?.kind == .concreteTyped { add(typeName, instance: nil) }
        for name in apiSchemas {
            guard let (info, instance) = applied(name) else { continue }
            add(info.identifier, instance: instance)
        }
        let definition = UsdPrimDefinition(appliedSchemas: appliedNames, properties: properties)
        cache.withLock { $0[key] = definition }
        return definition
    }
}
