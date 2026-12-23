// Stage objects and their metadata, as OpenUSD's `UsdObject` reads and authors it. An object is a prim (the
// pseudo-root among them) or a property. Its metadata composes from its specs, strongest first: a prim's from its prim
// index, a property's from its specs, and the pseudo-root's from the session layer and the root layer (not their
// sublayers). Fields that hold children, composition arcs or values aren't metadata. A property its prim's schemas
// define takes the definition's `custom`, `typeName` and `variability` as authored, as OpenUSD does, and its other
// fields as fallbacks (a dictionary only beneath an authored one), with its `default` among them.
//
// Writing goes to the edit target's spec for the object, and only fields OpenUSD's schema registers for the object's
// spec type can be written or cleared; values are written as they're given, whatever type the field has.

extension USDStage {
    /// A prim or property on a stage.
    public struct Object: Hashable, CustomStringConvertible {
        enum Kind: Hashable { case none, prim, property, attribute, relationship }

        let kind: Kind
        let owner: USDStage?
        public let path: USDLayer.Path

        init(kind: Kind, stage: USDStage?, path: USDLayer.Path) {
            self.kind = kind
            owner = stage
            self.path = path
        }

        /// An invalid object, on no stage.
        public init() { self.init(kind: .none, stage: nil, path: .empty) }

        public init(_ prim: USDPrim) {
            self.init(kind: .prim, stage: prim.stage, path: prim.isValid ? prim.path : .empty)
        }

        public init(_ property: USDPrim.Property) {
            let kind: Kind = property.isAttribute ? .attribute : property.isRelationship ? .relationship : .property
            self.init(kind: kind, stage: property.stage, path: property.path)
        }

        public init(_ attribute: USDPrim.Attribute) { self.init(kind: .attribute, stage: attribute.stage, path: attribute.path) }

        public init(_ relationship: USDPrim.Relationship) {
            self.init(kind: .relationship, stage: relationship.stage, path: relationship.path)
        }

        /// The stage it's on; an empty stage for an object on none.
        public var stage: USDStage { owner ?? USDStage() }

        public var isValid: Bool {
            guard let owner else { return false }
            switch kind {
            case .none: return false
            case .prim: return USDPrim(stage: owner, path: path).isValid
            case .property: return USDPrim.Property(stage: owner, path: path).isValid
            case .attribute: return USDPrim.Attribute(stage: owner, path: path).isValid
            case .relationship: return USDPrim.Relationship(stage: owner, path: path).isValid
            }
        }

        public var name: USDToken {
            if path.kind == .absoluteRoot { return USDToken("/") }
            return path.kind == .empty ? USDToken() : path.name
        }

        public var primPath: USDLayer.Path { path.kind == .absoluteRoot ? path : path.primPath }

        public var prim: USDPrim { owner.map { USDPrim(stage: $0, path: primPath) } ?? USDPrim(stage: USDStage(), path: .empty) }

        public var description: String { "USDStage.Object(\(path))" }

        public static func == (lhs: Object, rhs: Object) -> Bool {
            lhs.kind == rhs.kind && lhs.path == rhs.path && lhs.owner.map { ObjectIdentifier($0.data) } == rhs.owner.map { ObjectIdentifier($0.data) }
        }

        public func hash(into hasher: inout Hasher) {
            hasher.combine(kind)
            hasher.combine(path)
            hasher.combine(owner.map { ObjectIdentifier($0.data) })
        }
    }

    /// The object at a path: a prim (invalid, with an empty path, where the stage has none), or a property of a prim
    /// the stage has; an invalid object for any other path.
    public func object(at path: USDLayer.Path) -> Object {
        switch path.kind {
        case .prim, .absoluteRoot:
            return Object(prim(at: path))
        case .property:
            guard prim(at: path.primPath).isValid else { return Object() }
            return Object(property(at: path))
        default:
            return Object()
        }
    }
}

extension USDPrim {
    public init?(_ object: USDStage.Object) {
        guard object.kind == .prim, let stage = object.owner else { return nil }
        self.init(stage: stage, path: object.path)
    }

    /// The object at a path, relative to this prim when it is relative.
    public func object(at path: USDLayer.Path) -> USDStage.Object { stage.object(at: path.absolute(at: self.path)) }
}

extension USDPrim.Property {
    public init?(_ object: USDStage.Object) {
        guard [.property, .attribute, .relationship].contains(object.kind), let stage = object.owner else { return nil }
        self.init(stage: stage, path: object.path)
    }

    public init(_ attribute: USDPrim.Attribute) { self.init(stage: attribute.stage, path: attribute.path) }
    public init(_ relationship: USDPrim.Relationship) { self.init(stage: relationship.stage, path: relationship.path) }
}

extension USDPrim.Attribute {
    public init?(_ object: USDStage.Object) {
        guard object.kind == .attribute, let stage = object.owner else { return nil }
        self.init(stage: stage, path: object.path)
    }

    /// The property as an attribute; nil unless it is one.
    public init?(_ property: USDPrim.Property) {
        guard property.isAttribute else { return nil }
        self.init(stage: property.stage, path: property.path)
    }
}

extension USDPrim.Relationship {
    public init?(_ object: USDStage.Object) {
        guard object.kind == .relationship, let stage = object.owner else { return nil }
        self.init(stage: stage, path: object.path)
    }

    /// The property as a relationship; nil unless it is one.
    public init?(_ property: USDPrim.Property) {
        guard property.isRelationship else { return nil }
        self.init(stage: property.stage, path: property.path)
    }
}

// MARK: Metadata

extension USDStage.Object {
    /// A stage object whose metadata can be read and written.
    public protocol MetadataCollection {
        var _object: USDStage.Object { get }
    }

    /// A type metadata values are read and written as.
    public protocol MetadataValue: Sendable {
        /// The value, when the metadata holds this type.
        static func _metadataValue(_ value: USDValue) -> Self?
        /// The value as metadata holds it.
        var _metadataValue: USDValue { get }
    }
}

extension USDStage.Object.MetadataValue where Self: USDValueProtocol {
    public static func _metadataValue(_ value: USDValue) -> Self? { value.value(as: Self.self) }
    public var _metadataValue: USDValue { USDValue(self) }
}

extension Bool: USDStage.Object.MetadataValue {}
extension Int: USDStage.Object.MetadataValue {}
extension Int32: USDStage.Object.MetadataValue {}
extension Int64: USDStage.Object.MetadataValue {}
extension UInt: USDStage.Object.MetadataValue {}
extension UInt8: USDStage.Object.MetadataValue {}
extension UInt32: USDStage.Object.MetadataValue {}
extension UInt64: USDStage.Object.MetadataValue {}
extension Float: USDStage.Object.MetadataValue {}
extension Double: USDStage.Object.MetadataValue {}
#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
extension Float16: USDStage.Object.MetadataValue {}
#endif
extension String: USDStage.Object.MetadataValue {}
extension USDToken: USDStage.Object.MetadataValue {}
extension USDValue.Matrix2d: USDStage.Object.MetadataValue {}
extension USDValue.Matrix3d: USDStage.Object.MetadataValue {}
extension USDValue.Matrix4d: USDStage.Object.MetadataValue {}
extension USDValue.Quatf: USDStage.Object.MetadataValue {}
extension USDValue.Quatd: USDStage.Object.MetadataValue {}
#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
extension USDValue.Quath: USDStage.Object.MetadataValue {}
#endif
extension USDValue.Vec2d: USDStage.Object.MetadataValue {}
extension USDValue.Vec2f: USDStage.Object.MetadataValue {}
extension USDValue.Vec2i: USDStage.Object.MetadataValue {}
extension USDValue.Vec3d: USDStage.Object.MetadataValue {}
extension USDValue.Vec3f: USDStage.Object.MetadataValue {}
extension USDValue.Vec3i: USDStage.Object.MetadataValue {}
extension USDValue.Vec4d: USDStage.Object.MetadataValue {}
extension USDValue.Vec4f: USDStage.Object.MetadataValue {}
extension USDValue.Vec4i: USDStage.Object.MetadataValue {}
#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
extension USDValue.Vec2h: USDStage.Object.MetadataValue {}
extension USDValue.Vec3h: USDStage.Object.MetadataValue {}
extension USDValue.Vec4h: USDStage.Object.MetadataValue {}
#endif

extension USDStage.Object: USDStage.Object.MetadataCollection { public var _object: USDStage.Object { self } }
extension USDPrim: USDStage.Object.MetadataCollection { public var _object: USDStage.Object { USDStage.Object(self) } }
extension USDPrim.Property: USDStage.Object.MetadataCollection { public var _object: USDStage.Object { USDStage.Object(self) } }
extension USDPrim.Attribute: USDStage.Object.MetadataCollection { public var _object: USDStage.Object { USDStage.Object(self) } }
extension USDPrim.Relationship: USDStage.Object.MetadataCollection { public var _object: USDStage.Object { USDStage.Object(self) } }

extension USDStage.Object.MetadataCollection {
    /// The strongest opinion of `key` that holds a `T`.
    public func metadata<T: USDStage.Object.MetadataValue>(_ key: USDToken) -> T? {
        _object.metadataNodes.lazy.compactMap { $0.field(key.string).flatMap(T._metadataValue) }.first
    }

    public func setMetadata<T: USDStage.Object.MetadataValue>(_ key: USDToken, value: T) throws {
        try _object.writeMetadata(key.string, keyPath: nil, value._metadataValue)
    }

    public func clearMetadata(_ key: USDToken) throws { try _object.clearMetadataField(key.string, keyPath: nil) }

    public func hasMetadata(_ key: USDToken) -> Bool { _object.allMetadataValues[key.string] != nil }

    public func hasAuthoredMetadata(_ key: USDToken) -> Bool { _object.authoredMetadataValues[key.string] != nil }

    /// The strongest opinion of the entry at a `:`-separated key path into the dictionary `key` holds that holds a `T`.
    public func metadata<T: USDStage.Object.MetadataValue>(_ key: USDToken, keyPath: USDToken) -> T? {
        _object.metadataNodes.lazy.compactMap { node in
            node.field(key.string)?.dictionaryValue.flatMap { USDValue.entry($0, keyPath.string) }.flatMap(T._metadataValue)
        }.first
    }

    public func setMetadata<T: USDStage.Object.MetadataValue>(_ key: USDToken, keyPath: USDToken, value: T) throws {
        try _object.writeMetadata(key.string, keyPath: keyPath.string, value._metadataValue)
    }

    public func clearMetadata(_ key: USDToken, keyPath: USDToken) throws { try _object.clearMetadataField(key.string, keyPath: keyPath.string) }

    public func hasMetadata(_ key: USDToken, keyPath: USDToken) -> Bool { _object.metadataEntry(key.string, keyPath.string) != nil }

    public func hasAuthoredMetadata(_ key: USDToken, keyPath: USDToken) -> Bool {
        _object.authoredMetadataValues[key.string]?.dictionaryValue.flatMap { USDValue.entry($0, keyPath.string) } != nil
    }

    /// The object's metadata, composed, with fallbacks its schema defines.
    public var allMetadata: [USDToken: USDValue] {
        Dictionary(uniqueKeysWithValues: _object.allMetadataValues.map { (USDToken($0.key), $0.value) })
    }

    /// The metadata its specs and its schema's definition author, composed.
    public var allAuthoredMetadata: [USDToken: USDValue] {
        Dictionary(uniqueKeysWithValues: _object.authoredMetadataValues.map { (USDToken($0.key), $0.value) })
    }

    // MARK: Named metadata

    public var isHidden: Bool {
        get { metadata("hidden") ?? false }
        nonmutating set { try? setMetadata("hidden", value: newValue) }
    }
    public func clearHidden() { try? clearMetadata("hidden") }
    public var hasAuthoredHidden: Bool { hasAuthoredMetadata("hidden") }

    public var customData: [String: USDValue] {
        get { _object.allMetadataValues["customData"]?.dictionaryValue ?? [:] }
        nonmutating set { try? _object.writeMetadata("customData", keyPath: nil, .dictionary(newValue)) }
    }
    public func customDataByKey(_ keyPath: USDToken) -> USDValue? { _object.metadataEntry("customData", keyPath.string) }
    public func setCustomDataByKey(_ keyPath: USDToken, value: USDValue) {
        try? _object.writeMetadata("customData", keyPath: keyPath.string, value)
    }
    public func clearCustomData() { try? clearMetadata("customData") }
    public func clearCustomDataByKey(_ keyPath: USDToken) { try? clearMetadata("customData", keyPath: keyPath) }
    public var hasCustomData: Bool { hasMetadata("customData") }
    public func hasCustomDataByKey(_ keyPath: USDToken) -> Bool { hasMetadata("customData", keyPath: keyPath) }
    public var hasAuthoredCustomData: Bool { hasAuthoredMetadata("customData") }
    public func hasAuthoredCustomDataByKey(_ keyPath: USDToken) -> Bool { hasAuthoredMetadata("customData", keyPath: keyPath) }

    public var assetInfo: [String: USDValue] {
        get { _object.allMetadataValues["assetInfo"]?.dictionaryValue ?? [:] }
        nonmutating set { try? _object.writeMetadata("assetInfo", keyPath: nil, .dictionary(newValue)) }
    }
    public func assetInfoByKey(_ keyPath: USDToken) -> USDValue? { _object.metadataEntry("assetInfo", keyPath.string) }
    public func setAssetInfoByKey(_ keyPath: USDToken, value: USDValue) {
        try? _object.writeMetadata("assetInfo", keyPath: keyPath.string, value)
    }
    public func clearAssetInfo() { try? clearMetadata("assetInfo") }
    public func clearAssetInfoByKey(_ keyPath: USDToken) { try? clearMetadata("assetInfo", keyPath: keyPath) }
    public var hasAssetInfo: Bool { hasMetadata("assetInfo") }
    public func hasAssetInfoByKey(_ keyPath: USDToken) -> Bool { hasMetadata("assetInfo", keyPath: keyPath) }
    public var hasAuthoredAssetInfo: Bool { hasAuthoredMetadata("assetInfo") }
    public func hasAuthoredAssetInfoByKey(_ keyPath: USDToken) -> Bool { hasAuthoredMetadata("assetInfo", keyPath: keyPath) }

    public var documentation: String {
        get { metadata("documentation") ?? "" }
        nonmutating set { try? setMetadata("documentation", value: newValue) }
    }
    public func clearDocumentation() { try? clearMetadata("documentation") }
    public var hasAuthoredDocumentation: Bool { hasAuthoredMetadata("documentation") }

    public var displayName: String {
        get { metadata("displayName") ?? "" }
        nonmutating set { try? setMetadata("displayName", value: newValue) }
    }
    public func clearDisplayName() { try? clearMetadata("displayName") }
    public var hasAuthoredDisplayName: Bool { hasAuthoredMetadata("displayName") }
}

// MARK: Reading and writing

extension USDStage.Object {
    var isPseudoRoot: Bool { kind == .prim && path.kind == .absoluteRoot }

    /// The specs its metadata composes from, strongest first: for a property, its schema's definition of it last.
    var metadataNodes: [UsdNode] {
        guard let owner, isValid else { return [] }
        if isPseudoRoot {
            return [owner.data.sessionLayer, owner.data.rootLayer].compactMap { layer in
                guard let layer, layer.specs["/"] != nil else { return nil }
                return UsdNode(layer: layer, path: "/", offset: USDLayer.TimeOffset(), mappings: [], stackIdentifier: layer.identifier)
            }
        }
        if kind == .prim { return USDPrim(stage: owner, path: path).entry?.index.nodes ?? [] }
        return USDPrim.Property(stage: owner, path: path).nodes
    }

    /// The metadata its specs author, composed, with a property's definition's required fields; a prim's
    /// `specifier` as it resolves.
    var authoredMetadataValues: [String: USDValue] {
        guard kind == .prim else {
            guard let owner, isValid else { return [:] }
            let property = USDPrim.Property(stage: owner, path: path)
            var result = UsdMetadata.all(property.authoredNodes)
            if let definition = property.definitionNode {
                for key in ["custom", "typeName", "variability"] where result[key] == nil { result[key] = definition.field(key) }
            }
            return result
        }
        var result = UsdMetadata.all(metadataNodes)
        if isPseudoRoot {
            for key in ["subLayers", "subLayerOffsets"] { result[key] = nil }
        } else if kind == .prim, result["specifier"] != nil, let owner, let entry = USDPrim(stage: owner, path: path).entry {
            result["specifier"] = USDValue(entry.flags.specifier)
        }
        return result
    }

    /// Its composed metadata, with the fallbacks a property's definition gives, its `default` among them.
    var allMetadataValues: [String: USDValue] {
        var result = authoredMetadataValues
        guard kind != .prim, let owner, isValid else { return result }
        let property = USDPrim.Property(stage: owner, path: path)
        guard let definition = property.definitionNode, let spec = definition.spec else { return result }
        for field in spec.fields where !UsdMetadata.excluded.contains(field.name) || field.name == "default" {
            if field.name == "default" {
                result["default"] = property.nodes.lazy.compactMap { $0.field("default") }.first
            } else if let fallback = field.value.dictionaryValue {
                if let authored = result[field.name]?.dictionaryValue { result[field.name] = .dictionary(UsdMetadata.merge(authored, over: fallback)) }
            } else if result[field.name] == nil {
                result[field.name] = field.value
            }
        }
        return result
    }

    /// The composed entry at a key path into a dictionary-valued field.
    func metadataEntry(_ key: String, _ keyPath: String) -> USDValue? {
        allMetadataValues[key]?.dictionaryValue.flatMap { USDValue.entry($0, keyPath) }
    }

    /// The spec type OpenUSD's schema checks a field against.
    private var specTypeName: String {
        switch kind {
        case .prim: isPseudoRoot ? "SdfSpecTypePseudoRoot" : "SdfSpecTypePrim"
        case .attribute: "SdfSpecTypeAttribute"
        case .relationship: "SdfSpecTypeRelationship"
        case .property, .none: "SdfSpecTypeUnknown"
        }
    }

    /// Whether OpenUSD's schema registers the field for its spec type.
    private func accepts(_ field: String) -> Bool {
        switch kind {
        case .prim: (isPseudoRoot ? UsdMetadataFields.pseudoRoot : UsdMetadataFields.prim).contains(field)
        case .attribute: UsdMetadataFields.attribute.contains(field)
        case .relationship: UsdMetadataFields.relationship.contains(field)
        case .property, .none: false
        }
    }

    /// Writes `value` as the field (or the entry at a key path into it) on the edit target's spec, as
    /// `UsdObject::SetMetadata` and `SetMetadataByDictKey` do.
    func writeMetadata(_ key: String, keyPath: String?, _ value: USDValue) throws {
        guard let owner, isValid, !owner.data.isInstancingProxy(primPath.text) else {
            throw USDLayerError(errorDescription: "Cannot set metadata '\(key)' on an invalid object or an instance proxy.")
        }
        guard accepts(key) else {
            throw USDLayerError(errorDescription: "'\(key)' is not registered as valid metadata for spec type \(specTypeName).")
        }
        let written = owner.data.changing { setMetadataValue(key, keyPath: keyPath, value) }
        guard written else { throw USDLayerError(errorDescription: "Cannot set metadata '\(key)' on \(path).") }
    }

    /// Clears the field (or the entry at a key path into it, dropping dictionaries it leaves empty) on the edit target's
    /// spec, as `UsdObject::ClearMetadata` and `ClearMetadataByDictKey` do; nothing for an invalid object.
    func clearMetadataField(_ key: String, keyPath: String?) throws {
        guard let owner, isValid else { return }
        guard accepts(key) else {
            throw USDLayerError(errorDescription: "Cannot clear metadata. '\(key)' is not registered as valid metadata for spec type \(specTypeName).")
        }
        guard !owner.data.isInstancingProxy(primPath.text) else {
            throw USDLayerError(errorDescription: "Cannot clear metadata '\(key)' on an instance proxy.")
        }
        owner.data.changing {
            let layer = owner.data.targetLayer
            let spec = isPseudoRoot ? USDLayer.Path.absoluteRoot : USDLayer.Path(unchecked: owner.editTarget.specPath(path.text))
            guard layer.specs[spec.text] != nil else { return }
            guard let keyPath else { layer.clearField(spec, key); return }
            guard let authored = layer.field(spec, key)?.dictionaryValue else { return }
            let updated = USDValue.dictionary(authored, setting: keyPath, to: nil)
            if updated.isEmpty { layer.clearField(spec, key) } else { layer.setField(spec, key, .dictionary(updated)) }
        }
    }

    /// Writes the field without checking it, making the edit target's spec as needed; false when it can't be made.
    func setMetadataValue(_ key: String, keyPath: String?, _ value: USDValue) -> Bool {
        guard let owner, isValid else { return false }
        let data = owner.data
        let specPath: String?
        switch kind {
        case .prim:
            specPath = isPseudoRoot ? "/" : data.primSpec(path.text, specifier: .over)
        case .attribute:
            specPath = USDPrim.Attribute(stage: owner, path: path).authoredSpec()
        case .relationship:
            let relationship = USDPrim.Relationship(stage: owner, path: path)
            specPath = data.propertySpec(path.text, type: .relationship, fields: [
                ("custom", USDValue(relationship.isCustom)), ("variability", USDValue(USDPrim.Property.Variability.uniform)),
            ])
        case .property, .none:
            specPath = nil
        }
        guard let specPath else { return false }
        let layer = data.targetLayer
        let spec = USDLayer.Path(unchecked: specPath)
        guard let keyPath else {
            layer.setField(spec, key, value)
            return true
        }
        // A key path into a field that doesn't hold a dictionary replaces it with one.
        let authored = layer.field(spec, key)?.dictionaryValue ?? [:]
        layer.setField(spec, key, .dictionary(USDValue.dictionary(authored, setting: keyPath, to: value)))
        return true
    }
}

extension USDValue {
    /// The entry at a `:`-separated key path into nested dictionaries.
    static func entry(_ dictionary: [String: USDValue], _ keyPath: String) -> USDValue? {
        var current = dictionary
        let keys = keyPath.split(separator: ":").map(String.init)
        guard !keys.isEmpty else { return nil }
        for (index, key) in keys.enumerated() {
            guard let value = current[key] else { return nil }
            if index == keys.count - 1 { return value }
            guard let inner = value.dictionaryValue else { return nil }
            current = inner
        }
        return nil
    }
}

/// The fields OpenUSD 26.11's schema (with the plug-ins `usd` loads) accepts as metadata on each spec type, as
/// `UsdObject::ClearMetadata` accepts them.
enum UsdMetadataFields {
    static let prim: Set<String> = [
        "active", "apiSchemas", "assetInfo", "clipSets", "clips", "customData", "displayGroupOrder", "displayName",
        "documentation", "hidden", "inactiveIds", "inheritPaths", "instanceable", "kind", "payload",
        "payloadAssetDependencies", "permission", "prefix", "prefixSubstitutions", "primChildren", "primOrder",
        "properties", "propertyOrder", "references", "sdrMetadata", "specializes", "specifier", "suffix",
        "suffixSubstitutions", "symmetricPeer", "symmetryArguments", "symmetryFunction", "typeName", "uiHints",
        "variantSelection", "variantSetChildren", "variantSetNames",
    ]
    static let attribute: Set<String> = [
        "allowedTokens", "arraySizeConstraint", "assetInfo", "colorSpace", "connectability", "connectionChildren",
        "connectionPaths", "constraintTargetIdentifier", "custom", "customData", "default", "displayGroup", "displayName",
        "documentation", "elementSize", "hidden", "interpolation", "limits", "permission", "prefix", "renderType",
        "sdrMetadata", "suffix", "symmetricPeer", "symmetryArguments", "symmetryFunction", "timeSamples", "typeName",
        "uiHints", "unauthoredValuesIndex", "variability", "weight",
    ]
    static let relationship: Set<String> = [
        "assetInfo", "bindMaterialAs", "custom", "customData", "default", "displayGroup", "displayName", "documentation",
        "hidden", "noLoadHint", "outputName", "permission", "prefix", "renderType", "suffix", "symmetricPeer",
        "symmetryArguments", "symmetryFunction", "targetChildren", "targetPaths", "uiHints", "variability",
    ]
    static let pseudoRoot: Set<String> = [
        "colorConfiguration", "colorManagementSystem", "customLayerData", "defaultPrim", "documentation", "endFrame",
        "endTimeCode", "expressionVariables", "fallbackPrimTypes", "framePrecision", "framesPerSecond",
        "hasOwnedSubLayers", "kilogramsPerUnit", "metersPerUnit", "owner", "primChildren", "primOrder",
        "renderSettingsPrimPath", "sessionOwner", "startFrame", "startTimeCode", "subLayerOffsets", "subLayers",
        "timeCodesPerSecond", "upAxis",
    ]
}
