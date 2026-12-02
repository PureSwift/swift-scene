// Specs: handles to the scene description a layer holds at a path, as OpenUSD's `SdfSpec` and its subclasses are.
// A spec handle whose spec is gone is dormant; reading it finds nothing and writing it does nothing.

extension USDLayer {
    /// A handle to the spec at a path in a layer.
    public struct Spec {
        internal let data: SdfLayerData?
        public let path: Path

        /// A dormant spec.
        public init() {
            data = nil
            path = .empty
        }

        internal init(data: SdfLayerData, path: Path) {
            self.data = data
            self.path = path
        }

        internal var stored: SdfLayerData.SpecData? { data?.spec(path) }
    }

    public func spec(at path: Path) -> Spec? { data.spec(path) == nil ? nil : Spec(data: data, path: path) }

    public func prim(at path: Path) -> USDPrim.Spec? { spec(at: path).flatMap(USDPrim.Spec.init) }

    public func property(at path: Path) -> USDPrim.Property.Spec? { spec(at: path).flatMap(USDPrim.Property.Spec.init) }

    public func attribute(at path: Path) -> USDPrim.Attribute.Spec? { spec(at: path).flatMap(USDPrim.Attribute.Spec.init) }

    public func relationship(at path: Path) -> USDPrim.Relationship.Spec? {
        spec(at: path).flatMap(USDPrim.Relationship.Spec.init)
    }

    /// Copies the spec at `srcPath` and everything under it to `dstPath`, in this layer or `dstLayer`.
    @discardableResult
    public func copy(from srcPath: Path, to dstPath: Path, in dstLayer: USDLayer? = nil) -> Bool {
        let destination = (dstLayer ?? self).data
        let old = srcPath.text
        let copied = data.specs.filter { $0.key == old || $0.key.hasPrefix(old + "/") || $0.key.hasPrefix(old + ".") || $0.key.hasPrefix(old + "{") }
        guard !copied.isEmpty, destination.spec(dstPath.owner) != nil else { return false }
        destination.changing {
            if let previous = destination.spec(dstPath) { destination.record(dstPath.text, .removed(previous.type)) }
            for (key, spec) in copied { destination.specs[dstPath.text + key.dropFirst(old.count)] = spec }
            if let type = copied[old]?.type { destination.record(dstPath.text, .created(type)) }
            if let list = copied[old].flatMap({ Self.listField(for: $0.type) }),
               !destination.names(dstPath.owner, list).contains(dstPath.specName) {
                destination.setNames(dstPath.owner, list, destination.names(dstPath.owner, list) + [dstPath.specName])
            }
        }
        destination.isDirty = true
        return true
    }

    /// The field of its owner that lists a spec of `type`.
    internal static func listField(for type: SpecType) -> String? {
        switch type {
        case .prim: "primChildren"
        case .attribute, .relationship: "properties"
        case .variantSet: "variantSetChildren"
        case .variant: "variantChildren"
        default: nil
        }
    }
}

extension USDLayer.Spec: Equatable {
    public static func == (lhs: USDLayer.Spec, rhs: USDLayer.Spec) -> Bool { lhs.data === rhs.data && lhs.path == rhs.path }
}

extension USDLayer.Spec {
    /// A spec's metadata: its fields other than the lists of its children.
    public protocol MetadataCollection {
        var _spec: USDLayer.Spec { get }
    }

    /// A spec's fields.
    public protocol FieldCollection {
        var _spec: USDLayer.Spec { get }
    }
}

/// The fields that list a spec's children, which aren't metadata.
private let childListFields: Set<String> = ["primChildren", "properties", "variantSetChildren", "variantChildren",
                                            "targetChildren", "connectionChildren"]

/// The metadata keys OpenUSD's schema registers for prims.
private let primMetadataKeys = ["inactiveIds", "uiHints", "payloadAssetDependencies", "sdrMetadata", "apiSchemas",
    "preliminary:collidesWithEnvironment", "typeName", "symmetryArguments", "symmetricPeer", "suffixSubstitutions",
    "prefixSubstitutions", "prefix", "permission", "sceneName", "payload", "documentation", "displayGroupOrder",
    "customData", "clipSets", "instanceable", "assetInfo", "displayName", "symmetryFunction", "clips", "active", "suffix",
    "hidden", "kind"]

extension USDLayer.Spec.MetadataCollection {
    public var specType: USDLayer.SpecType? { _spec.stored?.type }
    public var isDormant: Bool { _spec.stored == nil }
    public var layer: USDLayer? { _spec.data.map(USDLayer.init(data:)) }
    public var path: USDLayer.Path { _spec.path }
    public var infoKeys: [USDToken] {
        (_spec.stored?.fields ?? []).map(\.name).filter { !childListFields.contains($0) }.map { USDToken($0) }
    }
    public var metadataInfoKeys: [USDToken] { specType == .prim ? primMetadataKeys.map { USDToken($0) } : [] }
    public func info(_ key: USDToken) -> USDValue? { _spec.stored?.field(key.string) }
    public func setInfo(_ key: USDToken, to value: USDValue) { _spec.data?.setField(_spec.path, key.string, value) }
    public func clearInfo(_ key: USDToken) { _spec.data?.clearField(_spec.path, key.string) }
}

extension USDLayer.Spec.FieldCollection {
    public var fields: [USDToken] { (_spec.stored?.fields ?? []).map { USDToken($0.name) } }
    public func field(_ name: USDToken) -> USDValue? { _spec.stored?.field(name.string) }

    @discardableResult
    public func setField(_ name: USDToken, to value: USDValue) -> Bool {
        guard let data = _spec.data, _spec.stored != nil else { return false }
        data.setField(_spec.path, name.string, value)
        return true
    }

    @discardableResult
    public func clearField(_ name: USDToken) -> Bool { _spec.data?.clearField(_spec.path, name.string) ?? false }

    public func field<T: USDValueProtocol>(_ name: USDToken, as type: T.Type) -> T? { field(name)?.value(as: T.self) }

    @discardableResult
    public func setField<T: USDValueProtocol>(_ name: USDToken, to value: T) -> Bool { setField(name, to: USDValue(value)) }

    /// Whether the spec authors nothing beyond what its kind requires (and, with `ignoringChildren`, its children).
    public func isInert(ignoringChildren: Bool = false) -> Bool {
        guard let stored = _spec.stored else { return true }
        let required: Set<String> = stored.type == .prim ? ["specifier", "typeName"] : ["custom", "variability", "typeName"]
        return stored.fields.allSatisfy { required.contains($0.name) || (ignoringChildren && childListFields.contains($0.name)) }
    }
}

extension USDLayer.Spec: USDLayer.Spec.MetadataCollection, USDLayer.Spec.FieldCollection {
    public var _spec: USDLayer.Spec { self }
}

/// Typed reads and writes of a spec's fields.
extension USDLayer.Spec {
    func value<T: USDValueProtocol>(_ field: String, as type: T.Type = T.self) -> T? { stored?.field(field)?.value(as: T.self) }

    func set<T: USDValueProtocol>(_ field: String, _ value: T?) {
        guard let data, stored != nil else { return }
        if let value { data.setField(path, field, USDValue(value)) } else { data.clearField(path, field) }
    }

    func dictionary(_ field: String) -> [String: USDValue] { stored?.field(field)?.dictionaryValue ?? [:] }

    func setEntry(_ field: String, _ key: String, _ value: USDValue?) {
        guard let data, stored != nil else { return }
        var dictionary = self.dictionary(field)
        dictionary[key] = value
        if dictionary.isEmpty { data.clearField(path, field) } else { data.setField(path, field, .dictionary(dictionary)) }
    }

    /// The items a list operation field makes from an empty list, or nil when it isn't authored.
    func applied<T: USDLayer._ListOperationElement>(_ field: String, as type: T.Type) -> [T]? {
        value(field, as: USDLayer.ListOperation<T>.self)?.appliedItems
    }
}

// MARK: Prim specs

extension USDPrim {
    /// A handle to a prim's spec in a layer.
    public struct Spec {
        internal let spec: USDLayer.Spec

        public init() { spec = USDLayer.Spec() }

        public init?(_ spec: USDLayer.Spec) {
            guard spec.stored?.type == .prim else { return nil }
            self.spec = spec
        }

        /// A new root prim spec. Nil when the name is invalid or a prim by that name exists.
        public init?(parentLayer: USDLayer, name: USDToken, specifier: USDPrim.Specifier, typeName: String = "") {
            self.init(data: parentLayer.data, parent: .absoluteRoot, name: name, specifier: specifier, typeName: typeName)
        }

        /// A new child prim spec of `parentPrimSpec`.
        public init?(parentPrimSpec: USDPrim.Spec, name: USDToken, specifier: USDPrim.Specifier, typeName: String = "") {
            guard let data = parentPrimSpec.spec.data, parentPrimSpec.spec.stored != nil else { return nil }
            self.init(data: data, parent: parentPrimSpec.path, name: name, specifier: specifier, typeName: typeName)
        }

        /// The prim spec at `primPath`, if there is one.
        public init?(layer: USDLayer, primPath: USDLayer.Path) {
            guard let spec = layer.spec(at: primPath) else { return nil }
            self.init(spec)
        }

        private init?(data: SdfLayerData, parent: USDLayer.Path, name: USDToken, specifier: USDPrim.Specifier, typeName: String) {
            guard Self.isValidName(name) else { return nil }
            let path = parent.appendingChild(name)
            let created = data.changing {
                guard data.createSpec(path, type: .prim, listedIn: "primChildren", parent: parent) else { return false }
                data.setField(path, "specifier", USDValue(specifier))
                // A defined or abstract prim without a type gets the type of any type.
                if !typeName.isEmpty || specifier != .over {
                    data.setField(path, "typeName", USDValue(USDToken(typeName.isEmpty ? "__AnyType__" : typeName)))
                }
                return true
            }
            guard created else { return nil }
            spec = USDLayer.Spec(data: data, path: path)
        }

        internal init(unchecked spec: USDLayer.Spec) { self.spec = spec }
    }

    /// A handle to a layer's pseudo-root: the spec above its root prims, which holds the layer's metadata.
    public struct PseudoRootSpec {
        internal let spec: USDLayer.Spec

        public init() { spec = USDLayer.Spec() }

        public init?(_ spec: USDLayer.Spec) {
            guard spec.stored?.type == .pseudoRoot else { return nil }
            self.spec = spec
        }
    }
}

extension USDLayer.Spec {
    public init(_ primSpec: USDPrim.Spec) { self = primSpec.spec }
    public init(_ pseudoRootSpec: USDPrim.PseudoRootSpec) { self = pseudoRootSpec.spec }
}

extension USDPrim.Spec {
    public init(_ pseudoRoot: USDPrim.PseudoRootSpec) { spec = pseudoRoot.spec }
}

extension USDPrim.Spec: Equatable {
    public static func == (lhs: USDPrim.Spec, rhs: USDPrim.Spec) -> Bool { lhs.spec == rhs.spec }
}

extension USDPrim.Spec: USDLayer.Spec.MetadataCollection, USDLayer.Spec.FieldCollection {
    public var _spec: USDLayer.Spec { spec }
}

extension USDPrim.PseudoRootSpec: Equatable {
    public static func == (lhs: USDPrim.PseudoRootSpec, rhs: USDPrim.PseudoRootSpec) -> Bool { lhs.spec == rhs.spec }
}

extension USDPrim.PseudoRootSpec: USDLayer.Spec.MetadataCollection, USDLayer.Spec.FieldCollection {
    public var _spec: USDLayer.Spec { spec }
}

extension USDPrim.Spec {
    public var name: USDToken { spec.path.specName }

    /// Renames the prim, moving everything under it.
    public func rename(to name: USDToken) throws {
        guard let data = spec.data, spec.stored != nil, Self.isValidName(name) else {
            throw USDLayerError(errorDescription: "Cannot rename \(spec.path) to \(name)")
        }
        let parent = spec.path.owner
        let destination = parent.appendingChild(name)
        guard data.spec(destination) == nil else { throw USDLayerError(errorDescription: "\(destination) already exists") }
        data.changing {
            data.moveSpec(from: spec.path, to: destination)
            data.setNames(parent, "primChildren", data.names(parent, "primChildren").map { $0 == spec.path.specName ? name : $0 })
        }
    }

    public static func isValidName(_ name: USDToken) -> Bool { USDToken.isValidIdentifier(name.string) }
}

extension USDPrim.Spec {
    public var pseudoRoot: USDPrim.Spec? {
        guard let data = spec.data else { return nil }
        return USDPrim.Spec(unchecked: USDLayer.Spec(data: data, path: .absoluteRoot))
    }

    public var parent: USDPrim.Spec? {
        guard let data = spec.data, spec.path != .absoluteRoot, spec.stored != nil else { return nil }
        let owner = spec.path.owner
        guard let type = data.spec(owner)?.type, type == .prim || type == .pseudoRoot || type == .variant else { return nil }
        return USDPrim.Spec(unchecked: USDLayer.Spec(data: data, path: owner))
    }

    /// The prim's children in order; setting removes those not given and moves the others here, in that order.
    public var children: [USDPrim.Spec] {
        get {
            guard let data = spec.data else { return [] }
            return data.names(spec.path, "primChildren").map { USDPrim.Spec(unchecked: USDLayer.Spec(data: data, path: spec.path.appendingChild($0))) }
        }
        nonmutating set {
            replaceChildren(newValue.map(\.spec), listedIn: "primChildren") { spec.path.appendingChild($0) }
        }
    }

    /// Replaces the specs a list field holds with `specs`, moving each from where it is, as `SdfChildrenProxy`
    /// assignment does.
    fileprivate func replaceChildren(_ specs: [USDLayer.Spec], listedIn field: String, at path: (USDToken) -> USDLayer.Path) {
        guard let data = spec.data, spec.stored != nil else { return }
        let specs = specs.filter { $0.data === data && $0.stored != nil }
        data.changing {
            let names = specs.map(\.path.specName)
            for name in data.names(spec.path, field) where !names.contains(name) {
                data.removeSpec(path(name), listedIn: field, parent: spec.path)
            }
            var listed: [USDToken] = []
            for child in specs {
                let destination = path(child.path.specName)
                if child.path != destination {
                    guard data.spec(destination) == nil else { continue }
                    let owner = child.path.owner
                    data.setNames(owner, field, data.names(owner, field).filter { $0 != child.path.specName })
                    data.moveSpec(from: child.path, to: destination)
                }
                if !listed.contains(destination.specName) { listed.append(destination.specName) }
            }
            data.setNames(spec.path, field, listed)
        }
    }

    public func insertChild(_ child: USDPrim.Spec, at index: Int) {
        guard let data = spec.data, child.spec.data === data, let childSpec = child.spec.stored else { return }
        data.changing { insertChild(child, childSpec, at: index, in: data) }
    }

    private func insertChild(_ child: USDPrim.Spec, _ childSpec: SdfLayerData.SpecData, at index: Int, in data: SdfLayerData) {
        let destination = spec.path.appendingChild(child.name)
        if destination != child.spec.path {
            guard data.spec(destination) == nil else { return }
            let oldParent = child.spec.path.owner
            data.setNames(oldParent, "primChildren", data.names(oldParent, "primChildren").filter { $0 != child.name })
            data.moveSpec(from: child.spec.path, to: destination)
            _ = childSpec
        }
        var names = data.names(spec.path, "primChildren").filter { $0 != child.name }
        names.insert(child.name, at: min(max(index, 0), names.count))
        data.setNames(spec.path, "primChildren", names)
    }

    public func appendChild(_ child: USDPrim.Spec) { insertChild(child, at: Int.max) }

    public func removeChild(_ child: USDPrim.Spec) {
        guard let data = spec.data, child.spec.data === data, child.spec.path.owner == spec.path else { return }
        data.removeSpec(child.spec.path, listedIn: "primChildren", parent: spec.path)
    }

    /// The order the prim's children are listed in, when it authors one (`primOrder`).
    public var childrenOrder: [USDToken]? {
        get { spec.stored?.field("primOrder")?.tokenList }
        nonmutating set {
            guard let data = spec.data, spec.stored != nil else { return }
            if let newValue { data.setField(spec.path, "primOrder", .tokens(newValue)) } else { data.clearField(spec.path, "primOrder") }
        }
    }

    /// The prim's properties in order; setting removes those not given and moves the others here, in that order.
    public var properties: [USDPrim.Property.Spec] {
        get {
            guard let data = spec.data else { return [] }
            return data.names(spec.path, "properties").compactMap {
                USDPrim.Property.Spec(USDLayer.Spec(data: data, path: spec.path.appendingProperty($0)))
            }
        }
        nonmutating set {
            replaceChildren(newValue.map(\.spec), listedIn: "properties") { spec.path.appendingProperty($0) }
        }
    }

    public func removeProperty(_ property: USDPrim.Property.Spec) {
        guard let data = spec.data, property.spec.data === data, property.spec.path.owner == spec.path else { return }
        data.removeSpec(property.spec.path, listedIn: "properties", parent: spec.path)
    }

    public var attributes: [USDPrim.Attribute.Spec] { properties.compactMap { USDPrim.Attribute.Spec($0.spec) } }

    public var relationships: [USDPrim.Relationship.Spec] { properties.compactMap { USDPrim.Relationship.Spec($0.spec) } }

    /// The order the prim's properties are listed in, when it authors one (`propertyOrder`).
    public var propertyOrder: [USDToken]? {
        get { spec.stored?.field("propertyOrder")?.tokenList }
        nonmutating set {
            guard let data = spec.data, spec.stored != nil else { return }
            if let newValue { data.setField(spec.path, "propertyOrder", .tokens(newValue)) } else { data.clearField(spec.path, "propertyOrder") }
        }
    }

    /// `path` from this prim when relative, else as it is.
    private func resolve(_ path: USDLayer.Path) -> USDLayer.Path {
        if path.text.hasPrefix("/") { return path }
        if path.text.hasPrefix(".") { return USDLayer.Path(unchecked: spec.path.text + path.text) }
        return USDLayer.Path(unchecked: (spec.path.text == "/" ? "" : spec.path.text) + "/" + path.text)
    }

    public func prim(at path: USDLayer.Path) -> USDPrim.Spec? { spec.data.flatMap { USDLayer(data: $0).prim(at: resolve(path)) } }
    public func property(at path: USDLayer.Path) -> USDPrim.Property.Spec? { spec.data.flatMap { USDLayer(data: $0).property(at: resolve(path)) } }
    public func attribute(at path: USDLayer.Path) -> USDPrim.Attribute.Spec? { spec.data.flatMap { USDLayer(data: $0).attribute(at: resolve(path)) } }
    public func relationship(at path: USDLayer.Path) -> USDPrim.Relationship.Spec? { spec.data.flatMap { USDLayer(data: $0).relationship(at: resolve(path)) } }
    public func spec(at path: USDLayer.Path) -> USDLayer.Spec? { spec.data.flatMap { USDLayer(data: $0).spec(at: resolve(path)) } }
}

extension USDPrim.Spec {
    public var typeName: USDToken {
        get { spec.value("typeName", as: USDToken.self) ?? USDToken() }
        nonmutating set { spec.set("typeName", newValue.isEmpty ? nil : newValue) }
    }

    public var specifier: USDPrim.Specifier {
        get { spec.value("specifier", as: USDPrim.Specifier.self) ?? .over }
        nonmutating set { spec.set("specifier", newValue) }
    }

    public var comment: String? {
        get { spec.value("comment") }
        nonmutating set { spec.set("comment", newValue) }
    }

    public var documentation: String? {
        get { spec.value("documentation") }
        nonmutating set { spec.set("documentation", newValue) }
    }

    public var customData: [String: USDValue] { spec.dictionary("customData") }
    public func setCustomData(_ key: String, to value: USDValue) { spec.setEntry("customData", key, value) }
    public func clearCustomData(_ key: String) { spec.setEntry("customData", key, nil) }

    public var assetInfo: [String: USDValue] { spec.dictionary("assetInfo") }
    public func setAssetInfo(_ key: String, to value: USDValue) { spec.setEntry("assetInfo", key, value) }
    public func clearAssetInfo(_ key: String) { spec.setEntry("assetInfo", key, nil) }

    public var isActive: Bool? {
        get { spec.value("active") }
        nonmutating set { spec.set("active", newValue) }
    }

    public var permission: USDLayer.Permission {
        get { spec.value("permission") ?? .public }
        nonmutating set { spec.set("permission", newValue) }
    }

    public var kind: USDToken? {
        get { spec.value("kind") }
        nonmutating set { spec.set("kind", newValue) }
    }

    public var isInstanceable: Bool? {
        get { spec.value("instanceable") }
        nonmutating set { spec.set("instanceable", newValue) }
    }

    public var references: [USDPrim.Reference]? { spec.applied("references", as: USDPrim.Reference.self) }
    public func clearReferences() { spec.set("references", nil as USDLayer.ListOperation<USDPrim.Reference>?) }
    public var payloads: [USDPrim.Payload]? { spec.applied("payload", as: USDPrim.Payload.self) }
    public func clearPayloads() { spec.set("payload", nil as USDLayer.ListOperation<USDPrim.Payload>?) }
    public var inherits: [USDLayer.Path]? { spec.applied("inheritPaths", as: USDLayer.Path.self) }
    public func clearInherits() { spec.set("inheritPaths", nil as USDLayer.ListOperation<USDLayer.Path>?) }
    public var specializes: [USDLayer.Path]? { spec.applied("specializes", as: USDLayer.Path.self) }
    public func clearSpecializes() { spec.set("specializes", nil as USDLayer.ListOperation<USDLayer.Path>?) }
}

extension USDPrim.Spec {
    /// The names of the variant sets the prim lists (`variantSetNames`).
    public var variantSetNames: [USDToken] {
        (spec.applied("variantSetNames", as: String.self) ?? []).map { USDToken($0) }
    }

    public func variantNames(in setName: USDToken) -> [USDToken] {
        guard let data = spec.data else { return [] }
        return data.names(spec.path.appendingVariantSet(setName), "variantChildren")
    }

    public func removeVariantSet(_ name: USDToken) {
        guard let data = spec.data else { return }
        data.removeSpec(spec.path.appendingVariantSet(name), listedIn: "variantSetChildren", parent: spec.path)
    }

    /// Blocks the selection for the set: an empty selection, which selects no variant.
    public func blockVariantSelection(for setName: USDToken) { setVariantSelection(for: setName, to: USDToken()) }

    public var variantSelections: [USDToken: USDToken] {
        var result: [USDToken: USDToken] = [:]
        for (set, variant) in spec.stored?.field("variantSelection")?.variantSelectionValue ?? [:] {
            result[USDToken(set)] = USDToken(variant)
        }
        return result
    }

    public func variantSelection(for setName: USDToken) -> USDToken? { variantSelections[setName] }

    public func setVariantSelection(for setName: USDToken, to variantName: USDToken) {
        guard let data = spec.data, spec.stored != nil else { return }
        var selections = spec.stored?.field("variantSelection")?.variantSelectionValue ?? [:]
        selections[setName.string] = variantName.string
        data.setField(spec.path, "variantSelection", .variantSelection(selections))
    }

    public func clearVariantSelection(for setName: USDToken) {
        guard let data = spec.data, var selections = spec.stored?.field("variantSelection")?.variantSelectionValue else { return }
        selections[setName.string] = nil
        if selections.isEmpty { data.clearField(spec.path, "variantSelection") }
        else { data.setField(spec.path, "variantSelection", .variantSelection(selections)) }
    }

    public var variantSets: [USDToken: USDPrim.VariantSetSpec] {
        guard let data = spec.data else { return [:] }
        var result: [USDToken: USDPrim.VariantSetSpec] = [:]
        for name in data.names(spec.path, "variantSetChildren") {
            result[name] = USDPrim.VariantSetSpec(unchecked: USDLayer.Spec(data: data, path: spec.path.appendingVariantSet(name)))
        }
        return result
    }
}

extension USDPrim.Spec {
    /// Where the prim's namespace moves prims; setting nil clears it.
    public var relocates: USDLayer.RelocatesMap? {
        get { spec.stored?.field("relocates")?.relocatesValue }
        nonmutating set {
            guard let data = spec.data, spec.stored != nil else { return }
            if let newValue { data.setField(spec.path, "relocates", .relocates(newValue)) } else { data.clearField(spec.path, "relocates") }
        }
    }
    public func clearRelocates() { spec.data?.clearField(spec.path, "relocates") }

    public var symmetryFunction: USDToken? {
        get { spec.value("symmetryFunction") }
        nonmutating set { spec.set("symmetryFunction", newValue) }
    }

    public var symmetricPeer: String? {
        get { spec.value("symmetricPeer") }
        nonmutating set { spec.set("symmetricPeer", newValue) }
    }

    public var symmetryArguments: [String: USDValue] { spec.dictionary("symmetryArguments") }
    public func setSymmetryArgument(_ name: String, to value: USDValue) { spec.setEntry("symmetryArguments", name, value) }
    public func clearSymmetryArgument(_ name: String) { spec.setEntry("symmetryArguments", name, nil) }

    public var prefix: String? {
        get { spec.value("prefix") }
        nonmutating set { spec.set("prefix", newValue) }
    }

    public var suffix: String? {
        get { spec.value("suffix") }
        nonmutating set { spec.set("suffix", newValue) }
    }

    public var prefixSubstitutions: [String: USDValue] {
        get { spec.dictionary("prefixSubstitutions") }
        nonmutating set { spec.data?.setField(spec.path, "prefixSubstitutions", .dictionary(newValue)) }
    }
    public var suffixSubstitutions: [String: USDValue] {
        get { spec.dictionary("suffixSubstitutions") }
        nonmutating set { spec.data?.setField(spec.path, "suffixSubstitutions", .dictionary(newValue)) }
    }
}

extension USDLayer {
    /// Prim paths, each relocated to another.
    public typealias RelocatesMap = [USDLayer.Path: USDLayer.Path]
    /// A prim path and where it's relocated to.
    public typealias Relocate = (source: USDLayer.Path, target: USDLayer.Path)
}

// MARK: Property specs

extension USDPrim.Property {
    /// A handle to a property's spec in a layer: an attribute's or a relationship's.
    public struct Spec {
        internal let spec: USDLayer.Spec

        public init() { spec = USDLayer.Spec() }

        public init?(_ spec: USDLayer.Spec) {
            guard let type = spec.stored?.type, type == .attribute || type == .relationship else { return nil }
            self.spec = spec
        }
    }
}

extension USDLayer.Spec {
    public init(_ propertySpec: USDPrim.Property.Spec) { self = propertySpec.spec }
}

extension USDPrim.Property.Spec: Equatable {
    public static func == (lhs: USDPrim.Property.Spec, rhs: USDPrim.Property.Spec) -> Bool { lhs.spec == rhs.spec }
}

extension USDPrim.Property.Spec: USDLayer.Spec.MetadataCollection, USDLayer.Spec.FieldCollection {
    public var _spec: USDLayer.Spec { spec }
}

extension USDPrim.Property.Spec {
    /// A property spec's symmetry fields.
    public protocol SymmetryCollection {
        var _propertySpec: USDPrim.Property.Spec { get }
    }

    /// A property spec's value fields.
    public protocol ValueCollection {
        var _propertySpec: USDPrim.Property.Spec { get }
    }
}

extension USDPrim.Property.Spec.SymmetryCollection {
    private var spec: USDLayer.Spec { _propertySpec.spec }

    public var symmetricPeer: String? {
        get { spec.value("symmetricPeer") }
        nonmutating set { spec.set("symmetricPeer", newValue) }
    }

    public var symmetryFunction: USDToken? {
        get { spec.value("symmetryFunction") }
        nonmutating set { spec.set("symmetryFunction", newValue) }
    }

    public var symmetryArguments: [String: USDValue] { spec.dictionary("symmetryArguments") }
    public func setSymmetryArgument(_ name: String, to value: USDValue) { spec.setEntry("symmetryArguments", name, value) }
    public func clearSymmetryArgument(_ name: String) { spec.setEntry("symmetryArguments", name, nil) }

    public var prefix: String? {
        get { spec.value("prefix") }
        nonmutating set { spec.set("prefix", newValue) }
    }

    public var suffix: String? {
        get { spec.value("suffix") }
        nonmutating set { spec.set("suffix", newValue) }
    }
}

extension USDPrim.Property.Spec.ValueCollection {
    public var typeName: USDPrim.Attribute.ValueType {
        USDPrim.Attribute.ValueType.type(named: _propertySpec.spec.value("typeName", as: USDToken.self) ?? USDToken())
    }

    public var variability: USDPrim.Property.Variability {
        _propertySpec.spec.value("variability", as: USDPrim.Property.Variability.self) ?? .varying
    }

    /// The value the property holds when not animated (`default`); setting nil clears it.
    public var defaultValue: USDValue? {
        get { _propertySpec.spec.stored?.field("default") }
        nonmutating set {
            let spec = _propertySpec.spec
            guard let data = spec.data, spec.stored != nil else { return }
            if let newValue { data.setField(spec.path, "default", newValue) } else { data.clearField(spec.path, "default") }
        }
    }
}

extension USDPrim.Property.Spec: USDPrim.Property.Spec.SymmetryCollection, USDPrim.Property.Spec.ValueCollection {
    public var _propertySpec: USDPrim.Property.Spec { self }
}

/// What the property spec kinds share: a name, an owner, custom data and documentation.
private protocol PropertySpecHandle {
    var spec: USDLayer.Spec { get }
}

extension PropertySpecHandle {
    var propertyName: USDToken { spec.path.specName }

    func renameProperty(to name: USDToken) throws {
        guard let data = spec.data, spec.stored != nil, USDPrim.Property.Spec.isValidName(name) else {
            throw USDLayerError(errorDescription: "Cannot rename \(spec.path) to \(name)")
        }
        let owner = spec.path.owner
        let destination = owner.appendingProperty(name)
        guard data.spec(destination) == nil else { throw USDLayerError(errorDescription: "\(destination) already exists") }
        data.changing {
            data.moveSpec(from: spec.path, to: destination)
            data.setNames(owner, "properties", data.names(owner, "properties").map { $0 == spec.path.specName ? name : $0 })
        }
    }

    var ownerSpec: USDLayer.Spec? {
        guard let data = spec.data, spec.stored != nil else { return nil }
        return USDLayer.Spec(data: data, path: spec.path.owner)
    }
}

extension USDPrim.Property.Spec: PropertySpecHandle {
    public var name: USDToken { propertyName }
    public func rename(to name: USDToken) throws { try renameProperty(to: name) }
    /// Whether the name is a valid, possibly namespaced, property name.
    public static func isValidName(_ name: USDToken) -> Bool { USDToken.isValidIdentifier(name.string, namespaced: true) }
    public var owner: USDLayer.Spec? { ownerSpec }

    public var isCustom: Bool {
        get { spec.value("custom") ?? false }
        nonmutating set { spec.set("custom", newValue) }
    }

    public var permission: USDLayer.Permission {
        get { spec.value("permission") ?? .public }
        nonmutating set { spec.set("permission", newValue) }
    }

    public var customData: [String: USDValue] { spec.dictionary("customData") }
    public func setCustomData(_ key: String, to value: USDValue) { spec.setEntry("customData", key, value) }
    public func clearCustomData(_ key: String) { spec.setEntry("customData", key, nil) }
    public func setAssetInfo(_ key: String, to value: USDValue) { spec.setEntry("assetInfo", key, value) }
    public func clearAssetInfo(_ key: String) { spec.setEntry("assetInfo", key, nil) }

    public var documentation: String? {
        get { spec.value("documentation") }
        nonmutating set { spec.set("documentation", newValue) }
    }

    public var comment: String? {
        get { spec.value("comment") }
        nonmutating set { spec.set("comment", newValue) }
    }
}

// MARK: Attribute specs

extension USDPrim.Attribute {
    /// A handle to an attribute's spec in a layer.
    public struct Spec {
        internal let spec: USDLayer.Spec

        public init() { spec = USDLayer.Spec() }

        public init?(_ spec: USDLayer.Spec) {
            guard spec.stored?.type == .attribute else { return nil }
            self.spec = spec
        }

        /// A new attribute spec on a prim spec. Nil when the name is invalid or the prim has a property by that name.
        public init?(owner: USDPrim.Spec, name: USDToken, typeName: USDPrim.Attribute.ValueType,
                     variability: USDPrim.Property.Variability = .varying, isCustom: Bool = false) {
            guard let data = owner.spec.data, owner.spec.stored != nil else { return nil }
            self.init(data: data, path: owner.spec.path.appendingProperty(name), typeName: typeName, variability: variability,
                      isCustom: isCustom)
        }

        public init?(layer: USDLayer, attributePath: USDLayer.Path, typeName: USDPrim.Attribute.ValueType,
                     variability: USDPrim.Property.Variability = .varying, isCustom: Bool = false) {
            self.init(data: layer.data, path: attributePath, typeName: typeName, variability: variability, isCustom: isCustom)
        }

        private init?(data: SdfLayerData, path: USDLayer.Path, typeName: USDPrim.Attribute.ValueType,
                      variability: USDPrim.Property.Variability, isCustom: Bool) {
            guard typeName != .invalid, USDPrim.Property.Spec.isValidName(path.specName) else { return nil }
            let created = data.changing {
                guard data.createSpec(path, type: .attribute, listedIn: "properties", parent: path.owner) else { return false }
                data.setField(path, "typeName", USDValue(USDToken(typeName.description)))
                data.setField(path, "custom", USDValue(isCustom))
                data.setField(path, "variability", USDValue(variability))
                return true
            }
            guard created else { return nil }
            spec = USDLayer.Spec(data: data, path: path)
        }
    }
}

extension USDLayer.Spec {
    public init(_ attributeSpec: USDPrim.Attribute.Spec) { self = attributeSpec.spec }
}

extension USDPrim.Attribute.Spec: Equatable {
    public static func == (lhs: USDPrim.Attribute.Spec, rhs: USDPrim.Attribute.Spec) -> Bool { lhs.spec == rhs.spec }
}

extension USDPrim.Attribute.Spec: USDLayer.Spec.MetadataCollection, USDLayer.Spec.FieldCollection {
    public var _spec: USDLayer.Spec { spec }
}

extension USDPrim.Attribute.Spec: USDPrim.Property.Spec.SymmetryCollection, USDPrim.Property.Spec.ValueCollection {
    public var _propertySpec: USDPrim.Property.Spec { USDPrim.Property.Spec(spec)! }
}

extension USDPrim.Attribute.Spec: PropertySpecHandle {
    public var documentation: String? {
        get { spec.value("documentation") }
        nonmutating set { spec.set("documentation", newValue) }
    }

    public var comment: String? {
        get { spec.value("comment") }
        nonmutating set { spec.set("comment", newValue) }
    }

    public var name: USDToken { propertyName }
    public func rename(to name: USDToken) throws { try renameProperty(to: name) }
    public var owner: USDLayer.Spec? { ownerSpec }

    public var isCustom: Bool {
        get { spec.value("custom") ?? false }
        nonmutating set { spec.set("custom", newValue) }
    }

    public var permission: USDLayer.Permission {
        get { spec.value("permission") ?? .public }
        nonmutating set { spec.set("permission", newValue) }
    }

    public var customData: [String: USDValue] { spec.dictionary("customData") }
    public func setCustomData(_ key: String, to value: USDValue) { spec.setEntry("customData", key, value) }
    public func clearCustomData(_ key: String) { spec.setEntry("customData", key, nil) }
    public func setAssetInfo(_ key: String, to value: USDValue) { spec.setEntry("assetInfo", key, value) }
    public func clearAssetInfo(_ key: String) { spec.setEntry("assetInfo", key, nil) }

    /// The connections the attribute lists (`connectionPaths`), or nil when it authors none.
    public var connectionPaths: [USDLayer.Path]? { spec.applied("connectionPaths", as: USDLayer.Path.self) }
    public func clearConnectionPaths() { spec.set("connectionPaths", nil as USDLayer.ListOperation<USDLayer.Path>?) }

    public var colorSpace: USDToken? {
        get { spec.value("colorSpace") }
        nonmutating set { spec.set("colorSpace", newValue) }
    }
}

// MARK: Relationship specs

extension USDPrim.Relationship {
    /// A handle to a relationship's spec in a layer.
    public struct Spec {
        internal let spec: USDLayer.Spec

        public init() { spec = USDLayer.Spec() }

        public init?(_ spec: USDLayer.Spec) {
            guard spec.stored?.type == .relationship else { return nil }
            self.spec = spec
        }

        /// A new relationship spec on a prim spec, custom unless told otherwise.
        public init?(owner: USDPrim.Spec, name: USDToken, variability: USDPrim.Property.Variability = .varying,
                     isCustom: Bool = true) {
            guard let data = owner.spec.data, owner.spec.stored != nil else { return nil }
            self.init(data: data, path: owner.spec.path.appendingProperty(name), variability: variability, isCustom: isCustom)
        }

        public init?(layer: USDLayer, relationshipPath: USDLayer.Path, variability: USDPrim.Property.Variability = .varying,
                     isCustom: Bool = false) {
            self.init(data: layer.data, path: relationshipPath, variability: variability, isCustom: isCustom)
        }

        private init?(data: SdfLayerData, path: USDLayer.Path, variability: USDPrim.Property.Variability, isCustom: Bool) {
            guard USDPrim.Property.Spec.isValidName(path.specName) else { return nil }
            let created = data.changing {
                guard data.createSpec(path, type: .relationship, listedIn: "properties", parent: path.owner) else { return false }
                data.setField(path, "custom", USDValue(isCustom))
                data.setField(path, "variability", USDValue(variability))
                return true
            }
            guard created else { return nil }
            spec = USDLayer.Spec(data: data, path: path)
        }
    }
}

extension USDLayer.Spec {
    public init(_ relationshipSpec: USDPrim.Relationship.Spec) { self = relationshipSpec.spec }
}

extension USDPrim.Relationship.Spec: Equatable {
    public static func == (lhs: USDPrim.Relationship.Spec, rhs: USDPrim.Relationship.Spec) -> Bool { lhs.spec == rhs.spec }
}

extension USDPrim.Relationship.Spec: USDLayer.Spec.MetadataCollection, USDLayer.Spec.FieldCollection {
    public var _spec: USDLayer.Spec { spec }
}

extension USDPrim.Relationship.Spec: USDPrim.Property.Spec.SymmetryCollection {
    public var _propertySpec: USDPrim.Property.Spec { USDPrim.Property.Spec(spec)! }
}

extension USDPrim.Relationship.Spec: PropertySpecHandle {
    public var documentation: String? {
        get { spec.value("documentation") }
        nonmutating set { spec.set("documentation", newValue) }
    }

    public var comment: String? {
        get { spec.value("comment") }
        nonmutating set { spec.set("comment", newValue) }
    }

    public var name: USDToken { propertyName }
    public func rename(to name: USDToken) throws { try renameProperty(to: name) }
    public var owner: USDLayer.Spec? { ownerSpec }

    public var isCustom: Bool {
        get { spec.value("custom") ?? false }
        nonmutating set { spec.set("custom", newValue) }
    }

    public var permission: USDLayer.Permission {
        get { spec.value("permission") ?? .public }
        nonmutating set { spec.set("permission", newValue) }
    }

    public var customData: [String: USDValue] { spec.dictionary("customData") }
    public func setCustomData(_ key: String, to value: USDValue) { spec.setEntry("customData", key, value) }
    public func clearCustomData(_ key: String) { spec.setEntry("customData", key, nil) }
    public func setAssetInfo(_ key: String, to value: USDValue) { spec.setEntry("assetInfo", key, value) }
    public func clearAssetInfo(_ key: String) { spec.setEntry("assetInfo", key, nil) }

    /// The targets the relationship lists (`targetPaths`), or nil when it authors none.
    public var targetPaths: [USDLayer.Path]? { spec.applied("targetPaths", as: USDLayer.Path.self) }
    public func clearTargetPaths() { spec.set("targetPaths", nil as USDLayer.ListOperation<USDLayer.Path>?) }

    /// Replaces `oldPath` wherever the target list operation holds it.
    public func replaceTarget(_ oldPath: USDLayer.Path, with newPath: USDLayer.Path) {
        guard var operation = spec.value("targetPaths", as: USDLayer.ListOperation<USDLayer.Path>.self) else { return }
        for type in [USDLayer.ListOperationType.explicit, .prepended, .appended, .deleted] where operation.isExplicit == (type == .explicit) {
            try? operation.setItems(operation.items(for: type).map { $0 == oldPath ? newPath : $0 }, for: type)
        }
        spec.set("targetPaths", operation)
    }

    /// Removes `path` from the target lists; unless `preservingOrder`, it is deleted from weaker opinions too.
    public func removeTarget(_ path: USDLayer.Path, preservingOrder: Bool = false) {
        guard var operation = spec.value("targetPaths", as: USDLayer.ListOperation<USDLayer.Path>.self) else { return }
        if operation.isExplicit {
            try? operation.setItems(operation.items(for: .explicit).filter { $0 != path }, for: .explicit)
        } else {
            try? operation.setItems(operation.items(for: .prepended).filter { $0 != path }, for: .prepended)
            try? operation.setItems(operation.items(for: .appended).filter { $0 != path }, for: .appended)
            if !preservingOrder, !operation.items(for: .deleted).contains(path) {
                try? operation.setItems(operation.items(for: .deleted) + [path], for: .deleted)
            }
        }
        spec.set("targetPaths", operation)
    }

    public var noLoadHint: Bool {
        get { spec.value("noLoadHint") ?? false }
        nonmutating set { spec.set("noLoadHint", newValue) }
    }
}

// MARK: Variant specs

extension USDPrim {
    /// A handle to a variant set's spec: the variants a prim spec offers under one name.
    public struct VariantSetSpec {
        internal let spec: USDLayer.Spec

        public init() { spec = USDLayer.Spec() }

        public init?(_ spec: USDLayer.Spec) {
            guard spec.stored?.type == .variantSet else { return nil }
            self.spec = spec
        }

        /// A new variant set on a prim spec. The prim lists it in `variantSetNames` too.
        public init?(owner: USDPrim.Spec, name: USDToken) {
            guard let data = owner.spec.data, owner.spec.stored != nil else { return nil }
            self.init(data: data, owner: owner.spec.path, name: name)
            var names = owner.spec.value("variantSetNames", as: USDLayer.ListOperation<String>.self) ?? USDLayer.ListOperation(prependedItems: [])
            if !names.appliedItems.contains(name.string) {
                try? names.setItems(names.items(for: names.isExplicit ? .explicit : .prepended) + [name.string],
                                    for: names.isExplicit ? .explicit : .prepended)
                owner.spec.set("variantSetNames", names)
            }
        }

        public init?(owner: USDPrim.VariantSpec, name: USDToken) {
            guard let data = owner.spec.data, owner.spec.stored != nil else { return nil }
            self.init(data: data, owner: owner.spec.path, name: name)
        }

        private init?(data: SdfLayerData, owner: USDLayer.Path, name: USDToken) {
            guard USDToken.isValidIdentifier(name.string) else { return nil }
            let path = owner.appendingVariantSet(name)
            guard data.createSpec(path, type: .variantSet, listedIn: "variantSetChildren", parent: owner) else { return nil }
            spec = USDLayer.Spec(data: data, path: path)
        }

        internal init(unchecked spec: USDLayer.Spec) { self.spec = spec }
    }

    /// A handle to a variant's spec: the scene description it brings to its prim.
    public struct VariantSpec {
        internal let spec: USDLayer.Spec

        public init() { spec = USDLayer.Spec() }

        public init?(_ spec: USDLayer.Spec) {
            guard spec.stored?.type == .variant else { return nil }
            self.spec = spec
        }

        public init?(owner: USDPrim.VariantSetSpec, name: USDToken) {
            guard let data = owner.spec.data, owner.spec.stored != nil else { return nil }
            let path = owner.spec.path.appendingVariant(name)
            let created = data.changing {
                guard data.createSpec(path, type: .variant, listedIn: "variantChildren", parent: owner.spec.path) else { return false }
                data.setField(path, "specifier", USDValue(USDPrim.Specifier.over))
                return true
            }
            guard created else { return nil }
            spec = USDLayer.Spec(data: data, path: path)
        }
    }
}

extension USDLayer.Spec {
    public init(_ variantSetSpec: USDPrim.VariantSetSpec) { self = variantSetSpec.spec }
    public init(_ variantSpec: USDPrim.VariantSpec) { self = variantSpec.spec }
}

extension USDPrim.VariantSetSpec: Equatable {
    public static func == (lhs: USDPrim.VariantSetSpec, rhs: USDPrim.VariantSetSpec) -> Bool { lhs.spec == rhs.spec }
}

extension USDPrim.VariantSetSpec: USDLayer.Spec.MetadataCollection, USDLayer.Spec.FieldCollection {
    public var _spec: USDLayer.Spec { spec }
}

extension USDPrim.VariantSetSpec {
    public var name: USDToken { spec.path.specName }

    public var owner: USDLayer.Spec? {
        guard let data = spec.data, spec.stored != nil else { return nil }
        return USDLayer.Spec(data: data, path: spec.path.owner)
    }

    public var variants: [USDPrim.VariantSpec] {
        guard let data = spec.data else { return [] }
        return data.names(spec.path, "variantChildren").compactMap {
            USDPrim.VariantSpec(USDLayer.Spec(data: data, path: spec.path.appendingVariant($0)))
        }
    }

    public func removeVariant(_ variant: USDPrim.VariantSpec) {
        guard let data = spec.data, variant.spec.data === data else { return }
        data.removeSpec(variant.spec.path, listedIn: "variantChildren", parent: spec.path)
    }
}

extension USDPrim.VariantSpec: Equatable {
    public static func == (lhs: USDPrim.VariantSpec, rhs: USDPrim.VariantSpec) -> Bool { lhs.spec == rhs.spec }
}

extension USDPrim.VariantSpec: USDLayer.Spec.MetadataCollection, USDLayer.Spec.FieldCollection {
    public var _spec: USDLayer.Spec { spec }
}

extension USDPrim.VariantSpec {
    public var name: USDToken { spec.path.specName }

    public var owner: USDPrim.VariantSetSpec? {
        guard let data = spec.data, spec.stored != nil else { return nil }
        return USDPrim.VariantSetSpec(USDLayer.Spec(data: data, path: spec.path.owner))
    }

    /// The variant's contents, as a prim spec at the variant's path.
    public var primSpec: USDPrim.Spec? { spec.stored == nil ? nil : USDPrim.Spec(unchecked: spec) }

    public var variantSets: [USDToken: USDPrim.VariantSetSpec] { primSpec?.variantSets ?? [:] }

    public func variantNames(_ variantSetName: USDToken) -> [USDToken] { primSpec?.variantNames(in: variantSetName) ?? [] }
}

// MARK: Values of specs' fields

extension USDPrim.Specifier: _USDKeptAsItself { public static var _cppTypeName: String { "SdfSpecifier" } }
extension USDPrim.Property.Variability: _USDKeptAsItself { public static var _cppTypeName: String { "SdfVariability" } }
extension USDLayer.Permission: _USDKeptAsItself { public static var _cppTypeName: String { "SdfPermission" } }

extension USDValue {
    /// A `VtDictionary`.
    static func dictionary(_ entries: [String: USDValue]) -> USDValue {
        USDValue(stored: _Stored(typeName: "VtDictionary", value: _Dictionary(entries: entries)))
    }

    var dictionaryValue: [String: USDValue]? { (stored?.value.base as? _Dictionary)?.entries }

    /// An `SdfVariantSelectionMap`: variant names by set.
    static func variantSelection(_ selections: [String: String]) -> USDValue {
        USDValue(stored: _Stored(typeName: "__1::map<string, string, __1::less<string>, __1::allocator<__1::pair<string const, string>>>",
                                 value: selections))
    }

    var variantSelectionValue: [String: String]? { stored?.value.base as? [String: String] }

    /// `SdfRelocates`: source and target paths, in source order.
    static func relocates(_ map: USDLayer.RelocatesMap) -> USDValue {
        USDValue(stored: _Stored(typeName: "__1::vector<__1::pair<SdfPath, SdfPath>, __1::allocator<__1::pair<SdfPath, SdfPath>>>",
                                 value: map))
    }

    var relocatesValue: USDLayer.RelocatesMap? { stored?.value.base as? USDLayer.RelocatesMap }
}

/// A dictionary of values, kept by value.
struct _Dictionary: Hashable, @unchecked Sendable {
    var entries: [String: USDValue]
    static func == (lhs: _Dictionary, rhs: _Dictionary) -> Bool { lhs.entries == rhs.entries }
    func hash(into hasher: inout Hasher) { hasher.combine(entries.keys.sorted()) }
}

/// What USDKit throws when a layer can't be read, written or edited.
public struct USDLayerError: Error, Sendable {
    public var errorDescription: String?
}
