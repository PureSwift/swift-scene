/// A single node in a stage's scene hierarchy that holds attributes, relationships, metadata, and child prims.
///
/// A prim is a handle to a path on a stage; it is valid while the stage composes a prim there.
public struct USDPrim: Sendable, CustomStringConvertible {
    public let stage: USDStage
    public let path: USDLayer.Path

    init(stage: USDStage, path: USDLayer.Path) {
        self.stage = stage
        self.path = path
    }

    /// The composed prim, or nil when the stage has none at the path.
    internal var entry: UsdPrimEntry? {
        guard path.kind == .prim || path.kind == .absoluteRoot else { return nil }
        return stage.data.prim(path.text)
    }

    // MARK: Identifying the prim

    public var primPath: USDLayer.Path { path }
    public var isValid: Bool { entry != nil }
    public var specifier: Specifier { entry?.flags.specifier ?? .over }
    public var parent: USDPrim? {
        guard isValid, let parent = path.parent else { return nil }
        return USDPrim(stage: stage, path: parent)
    }
    public var description: String { "USDPrim(\(path))" }

    /// The prim's schema type name, as its strongest opinion authors it.
    public var typeName: USDToken { entry?.index.field("typeName")?.value(as: USDToken.self) ?? "" }

    /// How a prim definition behaves in composition.
    public enum Specifier: Sendable, Hashable { case def, over, `class` }

    // MARK: Flags

    public var isDefined: Bool { entry?.flags.isDefined ?? false }
    public var isAbstract: Bool { entry?.flags.isAbstract ?? false }
    public var isActive: Bool { entry?.flags.isActive ?? false }
    public var isLoaded: Bool { entry?.flags.isLoaded ?? false }
    public var isModel: Bool { entry?.flags.isModel ?? false }
    public var isGroup: Bool { entry?.flags.isGroup ?? false }
    public var isComponent: Bool { entry.map { $0.flags.isComponent } ?? false }
    public var isInstance: Bool { entry?.flags.isInstance ?? false }
    public var hasDefiningSpecifier: Bool { entry?.flags.hasDefiningSpecifier ?? false }

    // MARK: Traversing the hierarchy

    /// The default predicate: active, loaded, defined and not abstract.
    internal static let defaultPredicate: Predicate = [.isActive, .isLoaded, .isDefined, !.isAbstract]

    public var children: [USDPrim] { children(where: Self.defaultPredicate) }
    public var allChildren: [USDPrim] { children(where: .all) }
    public var descendants: [USDPrim] { descendants(where: Self.defaultPredicate) }
    public var allDescendants: [USDPrim] { descendants(where: .all) }
    public var nextSibling: USDPrim? {
        let sibling = nextSibling(where: Self.defaultPredicate)
        return sibling.isValid ? sibling : nil
    }

    public func children(where predicate: Predicate) -> [USDPrim] {
        guard let entry else { return [] }
        return stage.data.children(of: entry).filter { predicate.matches($0.flags) }.map { USDPrim(stage: stage, path: USDLayer.Path(unchecked: $0.path)) }
    }

    /// The prims below this one, depth first, a prim before its children; a prim the predicate rejects hides its
    /// descendants too, as `UsdPrimRange` does.
    public func descendants(where predicate: Predicate) -> [USDPrim] {
        guard isValid else { return [] }
        return stage.data.descendants(of: path.text) { predicate.matches($0.flags) }.map { USDPrim(stage: stage, path: USDLayer.Path(unchecked: $0)) }
    }

    public func nextSibling(where predicate: Predicate) -> USDPrim {
        guard let parent, path.kind == .prim else { return USDPrim(stage: stage, path: .empty) }
        let siblings = parent.children(where: predicate)
        guard let index = siblings.firstIndex(where: { $0.path == path }) ?? Optional(-1) else { return USDPrim(stage: stage, path: .empty) }
        // A prim the predicate rejects still has the next matching sibling after it.
        if index >= 0 { return index + 1 < siblings.count ? siblings[index + 1] : USDPrim(stage: stage, path: .empty) }
        let all = parent.allChildren.map(\.path)
        guard let position = all.firstIndex(of: path) else { return USDPrim(stage: stage, path: .empty) }
        return siblings.first { all.firstIndex(of: $0.path)! > position } ?? USDPrim(stage: stage, path: .empty)
    }

    /// The prim at a path, relative to this one when it is relative.
    public func prim(at path: USDLayer.Path) -> USDPrim { USDPrim(stage: stage, path: path.absolute(at: self.path)) }

    /// A filter which returns true or false for prims based on their flags.
    public struct Predicate: ExpressibleByArrayLiteral, Sendable {
        private let required: Set<String>
        private let forbidden: Set<String>

        private init(required: Set<String> = [], forbidden: Set<String> = []) {
            self.required = required
            self.forbidden = forbidden
        }

        /// A predicate that holds when every element does.
        public init(arrayLiteral elements: Predicate...) {
            required = elements.reduce(into: []) { $0.formUnion($1.required) }
            forbidden = elements.reduce(into: []) { $0.formUnion($1.forbidden) }
        }

        /// A predicate that holds when `predicate`, which must name one flag, does not.
        public static prefix func ! (predicate: Predicate) -> Predicate {
            Predicate(required: predicate.forbidden, forbidden: predicate.required)
        }

        public static let all = Predicate(required: [], forbidden: [])
        public static let none = Predicate(required: ["none"])
        public static let hasDefSpecifier = Predicate(required: ["hasDefSpecifier"])
        public static let isAbstract = Predicate(required: ["isAbstract"])
        public static let isActive = Predicate(required: ["isActive"])
        public static let isComponent = Predicate(required: ["isComponent"])
        public static let isDefined = Predicate(required: ["isDefined"])
        public static let isGroup = Predicate(required: ["isGroup"])
        public static let isInstance = Predicate(required: ["isInstance"])
        public static let isLoaded = Predicate(required: ["isLoaded"])
        public static let isModel = Predicate(required: ["isModel"])

        /// Whether a prim with these flags passes.
        func matches(_ flags: UsdPrimFlags) -> Bool {
            if required.contains("none") { return false }
            func has(_ name: String) -> Bool {
                switch name {
                case "hasDefSpecifier": flags.hasDefiningSpecifier
                case "isAbstract": flags.isAbstract
                case "isActive": flags.isActive
                case "isComponent": flags.isComponent
                case "isDefined": flags.isDefined
                case "isGroup": flags.isGroup
                case "isInstance": flags.isInstance
                case "isLoaded": flags.isLoaded
                case "isModel": flags.isModel
                default: false
                }
            }
            return required.allSatisfy(has) && !forbidden.contains(where: has)
        }
    }

    // MARK: Properties

    /// The attributes its specs author; schema-defined attributes nothing authors aren't included yet.
    public var attributes: [Attribute] { authoredAttributes }
    public var authoredAttributes: [Attribute] {
        authoredProperties.filter { $0.isAttribute }.map { Attribute(stage: stage, path: $0.path) }
    }
    public var properties: [Property] { authoredProperties }
    /// The properties its specs author, in dictionary order.
    public var authoredProperties: [Property] { propertyNames.map { property(named: $0) } }
    public var propertyNames: [USDToken] { entry.map { $0.propertyNames.map { USDToken($0) } } ?? [] }
    public func hasAttribute(named name: USDToken) -> Bool { attribute(named: name).isValid }

    public func attribute(named name: USDToken) -> Attribute { Attribute(stage: stage, path: path.appending(property: name)) }
    public func property(named name: USDToken) -> Property { Property(stage: stage, path: path.appending(property: name)) }
    public func relationship(named name: USDToken) -> Relationship { Relationship(stage: stage, path: path.appending(property: name)) }
    public func attribute(at path: USDLayer.Path) -> Attribute { Attribute(stage: stage, path: path) }
    public func property(at path: USDLayer.Path) -> Property { Property(stage: stage, path: path) }

    /// Authors an attribute in the edit target, unless it authors one there already, and returns it; invalid when
    /// the prim doesn't exist or the type is invalid.
    @discardableResult
    public func makeAttribute(named name: USDToken, as type: Attribute.ValueType, custom: Bool = true,
                              variability: Property.Variability = .varying) -> Attribute {
        let attribute = attribute(named: name)
        guard isValid, path.kind == .prim, !type.name.isEmpty else { return attribute }
        _ = stage.data.propertySpec(attribute.path.text, type: .attribute, fields: [
            ("custom", USDValue(custom)), ("typeName", USDValue(USDToken(type.name))), ("variability", USDValue(variability)),
        ])
        return attribute
    }

    /// Authors a relationship in the edit target, unless it authors one there already, and returns it.
    @discardableResult
    public func makeRelationship(named name: USDToken, custom: Bool = true) -> Relationship {
        let relationship = relationship(named: name)
        guard isValid, path.kind == .prim else { return relationship }
        _ = stage.data.propertySpec(relationship.path.text, type: .relationship, fields: [
            ("custom", USDValue(custom)), ("variability", USDValue(Property.Variability.uniform)),
        ])
        return relationship
    }

    public func hasRelationship(named name: USDToken) -> Bool { relationship(named: name).isValid }

    /// A named attribute's value at the default time. Stub: reads nil and ignores writes.
    public subscript<T: Attribute.Value>(attributeName: USDToken, as type: T.Type) -> T? {
        get { attribute(named: attributeName).value(at: .default) }
        nonmutating set {
            guard let newValue else { _ = attribute(named: attributeName).clear(); return }
            _ = attribute(named: attributeName).setValue(newValue, at: .default)
        }
    }

    // MARK: Metadata

    /// The metadata its specs author, composed; `specifier` as the prim resolves it.
    internal var authoredMetadata: [String: USDValue] {
        guard let entry, path.kind == .prim else { return [:] }
        var result = UsdMetadata.all(entry.index.nodes)
        if result["specifier"] != nil { result["specifier"] = USDValue(entry.flags.specifier) }
        return result
    }

    /// Setting metadata authors it on the edit target's spec for the prim.
    public var displayName: String {
        get { metadata("displayName")?.value(as: String.self) ?? "" }
        nonmutating set { setMetadata("displayName", value: USDValue(newValue)) }
    }
    public var documentation: String {
        get { metadata("documentation")?.value(as: String.self) ?? "" }
        nonmutating set { setMetadata("documentation", value: USDValue(newValue)) }
    }
    public var isHidden: Bool {
        get { metadata("hidden")?.value(as: Bool.self) ?? false }
        nonmutating set { setMetadata("hidden", value: USDValue(newValue)) }
    }
    public var customData: [String: USDValue] {
        get { metadata("customData")?.dictionaryValue ?? [:] }
        nonmutating set { setMetadata("customData", value: .dictionary(newValue)) }
    }
    public var assetInfo: [String: USDValue] {
        get { metadata("assetInfo")?.dictionaryValue ?? [:] }
        nonmutating set { setMetadata("assetInfo", value: .dictionary(newValue)) }
    }
    /// Sets an entry of `customData` at a `:`-separated key path, in the edit target's spec.
    public func setCustomDataByKey(_ key: String, value: USDValue) { setDictionaryEntry("customData", key, value) }
    public func setAssetInfoByKey(_ key: String, value: USDValue) { setDictionaryEntry("assetInfo", key, value) }
    public func clearCustomDataByKey(_ key: String) { setDictionaryEntry("customData", key, nil) }

    private func setDictionaryEntry(_ field: String, _ key: String, _ value: USDValue?) {
        guard isValid else { return }
        let spec = USDLayer.Path(unchecked: stage.editTarget.specPath(path.text))
        let authored = stage.data.targetLayer.field(spec, field)?.dictionaryValue ?? [:]
        let updated = USDValue.dictionary(authored, setting: key, to: value)
        stage.data.setPrimField(path.text, field, updated.isEmpty ? nil : .dictionary(updated))
    }
    /// An entry of `customData`, by a `:`-separated path into nested dictionaries.
    public func customDataByKey(_ key: String) -> USDValue? { Self.entry(customData, key) }
    public func assetInfoByKey(_ key: String) -> USDValue? { Self.entry(assetInfo, key) }
    public func metadata(_ key: USDToken) -> USDValue? { authoredMetadata[key.string] }
    public func setMetadata(_ key: USDToken, value: USDValue) {
        guard isValid, path.kind == .prim else { return }
        stage.data.setPrimField(path.text, key.string, value)
    }
    public func hasMetadata(_ key: USDToken) -> Bool { metadata(key) != nil }
    public func hasAuthoredMetadata(_ key: USDToken) -> Bool { metadata(key) != nil }
    public func clearMetadata(_ key: USDToken) {
        guard isValid else { return }
        stage.data.setPrimField(path.text, key.string, nil)
    }

    private static func entry(_ dictionary: [String: USDValue], _ keyPath: String) -> USDValue? {
        var current = dictionary
        let keys = keyPath.split(separator: ":").map(String.init)
        for (index, key) in keys.enumerated() {
            guard let value = current[key] else { return nil }
            if index == keys.count - 1 { return value }
            guard let inner = value.dictionaryValue else { return nil }
            current = inner
        }
        return nil
    }

    // MARK: Schemas

    public func hasAPISchema(_ name: USDToken) -> Bool { false }
    public func isSchema(_ name: USDToken) -> Bool { false }
    public func removeAPISchema(_ name: USDToken) throws { throw USDKitError.unimplemented("USDPrim.removeAPISchema(_:)") }
    public func removeAPISchema(_ name: USDToken, instanceName: USDToken) throws {
        throw USDKitError.unimplemented("USDPrim.removeAPISchema(_:instanceName:)")
    }

    // MARK: Transforms

    /// The transform operations on this prim, in evaluation order.
    public var transformOperations: [USDTransformOperation] { [] }
    public func clearTransformOperations() {}
    /// The prim's composed local transform at a time, or nil if it has none.
    public func transform(at time: USDStage.TimeCode) -> USDValue.Matrix4d? { nil }

    // MARK: Composition

    public var hasAuthoredReferences: Bool { false }
    public var hasAuthoredPayloads: Bool { false }
    public var hasAuthoredInherits: Bool { false }
    public var hasAuthoredSpecializes: Bool { false }
    public var references: ReferenceCollection { ReferenceCollection(prim: self) }
    public var payloads: PayloadCollection { PayloadCollection(prim: self) }
    public var inherits: InheritCollection { InheritCollection(prim: self) }
    public var specializes: SpecializeCollection { SpecializeCollection(prim: self) }
    public var variantSets: VariantSetCollection { VariantSetCollection(prim: self) }
    public var isPrototype: Bool { false }
    public var prototype: USDPrim { USDPrim(stage: stage, path: .empty) }

    /// Where an item goes in a composition list.
    /// Unverified: the cases follow USD's list positions, not Apple's documentation.
    public enum ListPosition: Sendable { case frontOfPrependList, backOfPrependList, frontOfAppendList, backOfAppendList }

    /// A reference to an external layer or asset.
    public struct Reference: Hashable, @unchecked Sendable {
        public var assetPath: String?
        public var primPath: USDLayer.Path?
        public var layerOffset: USDLayer.TimeOffset
        public private(set) var customData: [String: USDValue] = [:]

        public init(assetPath: String? = nil, primPath: USDLayer.Path? = nil, layerOffset: USDLayer.TimeOffset = USDLayer.TimeOffset()) {
            self.assetPath = assetPath
            self.primPath = primPath
            self.layerOffset = layerOffset
        }

        public mutating func setCustomData(_ key: String, to value: USDValue) { customData[key] = value }

        public static func == (lhs: Reference, rhs: Reference) -> Bool {
            lhs.assetPath == rhs.assetPath && lhs.primPath == rhs.primPath && lhs.layerOffset == rhs.layerOffset
        }
        public func hash(into hasher: inout Hasher) {
            hasher.combine(assetPath)
            hasher.combine(primPath)
            hasher.combine(layerOffset)
        }
    }

    /// A payload: a reference that can be left unloaded.
    public struct Payload: Hashable, @unchecked Sendable {
        public var assetPath: String?
        public var primPath: USDLayer.Path?
        public var layerOffset: USDLayer.TimeOffset

        public init(assetPath: String? = nil, primPath: USDLayer.Path? = nil, layerOffset: USDLayer.TimeOffset = USDLayer.TimeOffset()) {
            self.assetPath = assetPath
            self.primPath = primPath
            self.layerOffset = layerOffset
        }
    }

    /// The reference arcs on a prim.
    public struct ReferenceCollection: Sendable {
        public let prim: USDPrim
        public func add(_ reference: Reference, position: ListPosition) throws { throw unimplemented("add(_:position:)") }
        public func add(to primPath: USDLayer.Path?, from assetPath: String, layerOffset: USDLayer.TimeOffset,
                        position: ListPosition) throws { throw unimplemented("add(to:from:layerOffset:position:)") }
        public func add(to primPath: USDLayer.Path, layerOffset: USDLayer.TimeOffset, position: ListPosition) throws {
            throw unimplemented("add(to:layerOffset:position:)")
        }
        public func clear() throws { throw unimplemented("clear()") }
        public func remove(_ reference: Reference) throws { throw unimplemented("remove(_:)") }
        public func set(_ references: [Reference]) throws { throw unimplemented("set(_:)") }
        private func unimplemented(_ name: String) -> USDKitError { .unimplemented("USDPrim.ReferenceCollection.\(name)") }
    }

    /// The payload arcs on a prim.
    public struct PayloadCollection: Sendable {
        public let prim: USDPrim
        public func add(_ payload: Payload, position: ListPosition) throws { throw unimplemented("add(_:position:)") }
        public func add(to primPath: USDLayer.Path?, from assetPath: String, layerOffset: USDLayer.TimeOffset,
                        position: ListPosition) throws { throw unimplemented("add(to:from:layerOffset:position:)") }
        public func add(to primPath: USDLayer.Path, layerOffset: USDLayer.TimeOffset, position: ListPosition) throws {
            throw unimplemented("add(to:layerOffset:position:)")
        }
        public func clear() throws { throw unimplemented("clear()") }
        public func remove(_ payload: Payload) throws { throw unimplemented("remove(_:)") }
        public func set(_ payloads: [Payload]) throws { throw unimplemented("set(_:)") }
        private func unimplemented(_ name: String) -> USDKitError { .unimplemented("USDPrim.PayloadCollection.\(name)") }
    }

    /// The inherit arcs on a prim.
    public struct InheritCollection: Sendable {
        public let prim: USDPrim
        /// All paths this prim inherits from, including those inherited transitively.
        public var inheritedPaths: [USDLayer.Path] { [] }
    }

    /// The specializes arcs on a prim.
    public struct SpecializeCollection: Sendable {
        public let prim: USDPrim
    }

    // MARK: Variants

    /// Maps variant set names to selected variant names.
    public typealias VariantSelectionMap = [USDToken: USDToken]

    /// Manages variant sets on a prim.
    public struct VariantSetCollection: Sendable {
        public let prim: USDPrim
        public var names: [String] { [] }
        public var selections: [String: String] { [:] }
        public func add(_ name: String) throws -> VariantSet { throw USDKitError.unimplemented("USDPrim.VariantSetCollection.add(_:)") }
    }

    /// A single variant set on a prim.
    public struct VariantSet: Sendable {
        public let prim: USDPrim
        public let name: String
        public var isValid: Bool { false }
        public var variantNames: [String] { [] }
        /// The currently selected variant name, or nil if no selection composes.
        public var selection: String? { nil }
        /// The authored selection, or nil if none is authored.
        public var authoredSelection: String? { nil }
        public func add(_ variant: String) throws { throw USDKitError.unimplemented("USDPrim.VariantSet.add(_:)") }
        public func setSelection(_ variant: String) throws { throw USDKitError.unimplemented("USDPrim.VariantSet.setSelection(_:)") }
        public func clearSelection() throws { throw USDKitError.unimplemented("USDPrim.VariantSet.clearSelection()") }
        public func blockSelection() throws { throw USDKitError.unimplemented("USDPrim.VariantSet.blockSelection()") }
        /// Runs the body with an edit target that authors into the selected variant, in `layer` (the stage's edit
        /// target's layer by default); set the stage's `editTarget` to it to author there.
        public func withEditTarget<R>(layer: USDLayer? = nil, _ body: (USDStage.EditTarget) throws -> R) rethrows -> R {
            let stage = prim.stage
            let data = layer?.data ?? stage.data.targetLayer
            guard let selection else { return try body(USDStage.EditTarget(data: data)) }
            let spec = stage.editTarget.specPath(prim.path.text) + "{" + name + "=" + selection + "}"
            return try body(USDStage.EditTarget(data: data, variant: .init(prim: prim.path.text, spec: spec)))
        }
    }

    // MARK: Properties

    /// A named property on a prim, which is either an attribute or a relationship.
    public struct Property: Sendable {
        public let stage: USDStage
        public let path: USDLayer.Path
        public var isValid: Bool { !nodes.isEmpty }
        public var name: USDToken { USDToken(path.text.split(separator: ".").last.map(String.init) ?? "") }
        public var primPath: USDLayer.Path { path.primPath }
        public var prim: USDPrim { USDPrim(stage: stage, path: path.primPath) }

        /// Whether a property's value can change over time.
        public enum Variability: Sendable, Hashable { case varying, uniform }

        /// The property's specs, strongest first; none when it or its prim doesn't exist.
        internal var nodes: [UsdNode] {
            guard path.kind == .property, let entry = prim.entry else { return [] }
            return entry.propertyNodes(name.string)
        }

        internal var isAttribute: Bool { nodes.first?.spec?.type == .attribute }
        internal var isRelationship: Bool { nodes.first?.spec?.type == .relationship }

        /// The metadata its specs author, composed.
        internal var authoredMetadata: [String: USDValue] { UsdMetadata.all(nodes) }

        /// Whether the strongest opinion declares it custom rather than part of a schema.
        public var isCustom: Bool { nodes.lazy.compactMap { $0.field("custom")?.value(as: Bool.self) }.first ?? false }
    }

    /// A property that stores a typed, possibly animated value.
    public struct Attribute: Sendable {
        public let stage: USDStage
        public let path: USDLayer.Path

        private var property: Property { Property(stage: stage, path: path) }
        internal var nodes: [UsdNode] { property.isAttribute ? property.nodes : [] }

        public var isValid: Bool { !nodes.isEmpty }
        public var name: USDToken { USDToken(path.text.split(separator: ".").last.map(String.init) ?? "") }
        public var primPath: USDLayer.Path { path.primPath }
        public var prim: USDPrim { USDPrim(stage: stage, path: path.primPath) }
        public var isCustom: Bool { property.isCustom }

        /// The paths its connections name, composed across its specs and in the stage's namespace; setting authors
        /// them as an explicit list in the edit target.
        public var connections: [USDLayer.Path] {
            get { UsdValueResolution.paths(nodes, "connectionPaths") }
            nonmutating set {
                guard isValid, let spec = authoredSpec() else { return }
                stage.data.targetLayer.setTargets(USDLayer.Path(unchecked: spec), "connectionPaths", newValue)
            }
        }
        public var roleName: USDToken { typeName.role }

        /// The times of its samples, in the stage's time.
        public var timeSamples: [USDStage.TimeCode] {
            UsdValueResolution.sampleTimes(nodes, clips: stage.data.clipSamples(path)).map { USDStage.TimeCode($0) }
        }

        public var typeName: ValueType {
            guard let name = nodes.lazy.compactMap({ $0.field("typeName")?.value(as: USDToken.self) }).first else { return .invalid }
            return ValueType.type(named: name)
        }

        public var variability: Property.Variability {
            nodes.lazy.compactMap { $0.field("variability")?.value(as: Property.Variability.self) }.first ?? .varying
        }

        /// The value at a time, as the stage resolves it, or nil when nothing is authored (or it's blocked).
        internal func resolvedValue(at time: USDStage.TimeCode) -> USDValue? {
            guard let numeric = time.value else { return UsdValueResolution.value(nodes, at: nil) }
            return UsdValueResolution.value(nodes, at: numeric, clips: stage.data.clipSamples(path))
        }

        /// The attribute's value at a time, or nil if it has none or holds another type.
        public func value<T: Value>(at time: USDStage.TimeCode = .default) -> T? {
            resolvedValue(at: time)?.stored.flatMap(T._attributeLoad)
        }

        /// Sets the attribute's value at a time (or its default) in the edit target; false when the attribute doesn't
        /// exist or the value isn't of its type.
        public func setValue<T: Value>(_ value: T, at time: USDStage.TimeCode = .default) -> Bool {
            setStoredValue(T._attributeStore(value), at: time)
        }

        /// Sets a value already in the form `USDValue` keeps it.
        internal func setStoredValue(_ stored: USDValue._Stored, at time: USDStage.TimeCode) -> Bool {
            guard isValid, stored.typeName == Self.cppName(typeName) else { return false }
            guard let spec = authoredSpec() else { return false }
            let layer = stage.data.targetLayer
            let path = USDLayer.Path(unchecked: spec)
            if let time = time.value {
                var samples = layer.field(path, "timeSamples")?.timeSampleMap ?? [:]
                samples[time] = USDValue(stored: stored)
                layer.setField(path, "timeSamples", .timeSamples(samples))
            } else {
                layer.setField(path, "default", USDValue(stored: stored))
            }
            return true
        }

        /// Clears its value (default and samples) in the edit target, keeping the spec and its connections.
        public func clear() -> Bool {
            guard isValid else { return false }
            let path = USDLayer.Path(unchecked: stage.editTarget.specPath(self.path.text))
            stage.data.targetLayer.clearField(path, "default")
            stage.data.targetLayer.clearField(path, "timeSamples")
            return true
        }

        /// The edit target's spec for it, created like the strongest one where the target has none.
        internal func authoredSpec() -> String? {
            stage.data.propertySpec(path.text, type: .attribute, fields: [
                ("custom", USDValue(isCustom)), ("typeName", USDValue(USDToken(typeName.name))), ("variability", USDValue(variability)),
            ])
        }

        /// The C++ type a value of an attribute type is kept as.
        static func cppName(_ type: ValueType) -> String {
            type.isArray ? "VtArray<" + SdfValueTypes.cppName(String(type.name.dropLast(2))) + ">" : SdfValueTypes.cppName(type.name)
        }
    }

    /// A property that connects a prim to other objects in the stage by their paths.
    public struct Relationship: Sendable {
        public let stage: USDStage
        public let path: USDLayer.Path
        private var property: Property { Property(stage: stage, path: path) }
        internal var nodes: [UsdNode] { property.isRelationship ? property.nodes : [] }

        public var isValid: Bool { !nodes.isEmpty }
        public var name: USDToken { USDToken(path.text.split(separator: ".").last.map(String.init) ?? "") }
        public var primPath: USDLayer.Path { path.primPath }
        public var prim: USDPrim { USDPrim(stage: stage, path: path.primPath) }
        public var isCustom: Bool { property.isCustom }
        /// The paths it targets, composed across its specs and in the stage's namespace; setting authors them as an
        /// explicit list in the edit target.
        public var targets: [USDLayer.Path] {
            get { UsdValueResolution.paths(nodes, "targetPaths") }
            nonmutating set {
                guard isValid, let spec = stage.data.propertySpec(path.text, type: .relationship, fields: [
                    ("custom", USDValue(isCustom)), ("variability", USDValue(Property.Variability.uniform)),
                ]) else { return }
                stage.data.targetLayer.setTargets(USDLayer.Path(unchecked: spec), "targetPaths", newValue)
            }
        }
    }
}

