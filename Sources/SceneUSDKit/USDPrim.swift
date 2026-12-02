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
    public var description: String { stage.data.describePrim(path) }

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
    public struct Predicate: ExpressibleByArrayLiteral, Sendable, CustomStringConvertible {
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

        /// As Apple's USDKit prints them: a predicate on one flag as OpenUSD's `Usd_PrimFlags` value, negated with `!`.
        public var description: String {
            let flags = ["isActive", "isLoaded", "isModel", "isGroup", "isComponent", "isAbstract", "isDefined", "hasDefSpecifier",
                         "isInstance"]
            func flag(_ name: String) -> String { "pxrInternal__aapl__pxrReserved__::Usd_PrimFlags(rawValue: \(flags.firstIndex(of: name)!))" }
            if required.count == 1, forbidden.isEmpty, let name = required.first, flags.contains(name) { return flag(name) }
            if forbidden.count == 1, required.isEmpty, let name = forbidden.first, flags.contains(name) { return "!" + flag(name) }
            return "Predicate"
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

    /// Its attributes, authored or defined by its schemas, in dictionary order.
    public var attributes: [Attribute] { properties.filter { $0.isAttribute }.map { Attribute(stage: stage, path: $0.path) } }
    /// The attributes its specs author, in dictionary order.
    public var authoredAttributes: [Attribute] {
        authoredProperties.filter { $0.isAttribute }.map { Attribute(stage: stage, path: $0.path) }
    }
    /// Its properties, authored or defined by its schemas, in dictionary order.
    public var properties: [Property] { propertyNames.map { property(named: $0) } }
    /// The properties its specs author, in dictionary order.
    public var authoredProperties: [Property] { authoredPropertyNames.map { property(named: $0) } }
    /// The names of its properties, authored or defined by its type and applied API schemas, in dictionary order.
    public var propertyNames: [USDToken] { entry.map { $0.propertyNames.map { USDToken($0) } } ?? [] }
    /// The names of the properties its specs author, in dictionary order.
    public var authoredPropertyNames: [USDToken] { entry.map { $0.authoredPropertyNames.map { USDToken($0) } } ?? [] }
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
        stage.data.changing { _makeAttribute(named: name, as: type, custom: custom, variability: variability) }
    }

    private func _makeAttribute(named name: USDToken, as type: Attribute.ValueType, custom: Bool = true,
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
        stage.data.changing { _makeRelationship(named: name, custom: custom) }
    }

    private func _makeRelationship(named name: USDToken, custom: Bool = true) -> Relationship {
        let relationship = relationship(named: name)
        guard isValid, path.kind == .prim else { return relationship }
        _ = stage.data.propertySpec(relationship.path.text, type: .relationship, fields: [
            ("custom", USDValue(custom)), ("variability", USDValue(Property.Variability.uniform)),
        ])
        return relationship
    }

    public func hasRelationship(named name: USDToken) -> Bool { relationship(named: name).isValid }

    /// Whether the prim has a property of that name, authored or defined by its schemas.
    public func hasProperty(named name: USDToken) -> Bool { property(named: name).isValid }

    /// The relationship at a path, relative to this prim when it is relative.
    public func relationship(at path: USDLayer.Path) -> Relationship {
        Relationship(stage: stage, path: path.absolute(at: self.path))
    }

    /// A named attribute's value at the default time; setting nil clears it.
    public subscript<T: Attribute.Value>(attributeName: USDToken, as type: T.Type) -> T? {
        get { attribute(named: attributeName).value(at: .default) }
        nonmutating set {
            guard let newValue else { _ = attribute(named: attributeName).clear(); return }
            _ = attribute(named: attributeName).setValue(newValue, at: .default)
        }
    }

    // MARK: Metadata

    /// An `Int` metadata value, as USDKit's deprecated overload reads it.
    @available(*, deprecated, message: "Use Int32 for int or Int64 for int64.")
    public func metadata(_ key: USDToken) -> Int? { USDStage.Object(self).metadata(key) }

    /// Sets an `Int` metadata value, as USDKit's deprecated overload does.
    @available(*, deprecated, message: "Use Int32 for int or Int64 for int64.")
    public func setMetadata(_ key: USDToken, value: Int) throws { try USDStage.Object(self).setMetadata(key, value: value) }

    /// Sets a metadata value of any type on the edit target's spec for the prim, as `setMetadata` does for the
    /// types USDKit's API takes.
    internal func setMetadata(_ key: USDToken, value: USDValue) {
        stage.data.changing { _ = USDStage.Object(self).setMetadataValue(key.string, keyPath: nil, value) }
    }

    // MARK: Schemas

    /// The API schemas applied to it (`Name` or `Name:instance`), authored or built into its type or another applied
    /// schema, each once; names of schemas that don't exist, or can't be applied as written, are left out.
    public var appliedSchemas: [USDToken] { entry.map { $0.definition.appliedSchemas.map { USDToken($0) } } ?? [] }

    /// Whether the schema is applied, for a multiple-apply schema in any instance.
    public func hasAPISchema(_ name: USDToken) -> Bool {
        appliedSchemas.contains { $0 == name || $0.string.hasPrefix(name.string + ":") }
    }

    public func hasAPISchema(_ name: USDToken, instanceName: USDToken) -> Bool {
        appliedSchemas.contains(USDToken(name.string + ":" + instanceName.string))
    }

    /// Whether the prim's type is the typed schema or derives from it.
    public func isSchema(_ name: USDToken) -> Bool { isValid && UsdSchemaRegistry.isA(typeName.string, name.string) }

    /// Applies an API schema: its name at the back of the edit target's prepended `apiSchemas`, unless that list
    /// has it already.
    /// Throws unless the schema is a single-apply API schema.
    public func applyAPISchema(_ name: USDToken) throws { try apply(Self.applicable(name, instanceName: nil)) }
    /// Throws unless the schema is a multiple-apply API schema and the instance name isn't empty.
    public func applyAPISchema(_ name: USDToken, instanceName: USDToken) throws { try apply(Self.applicable(name, instanceName: instanceName)) }

    private func apply(_ schema: USDToken) throws {
        try stage.data.changing { try _apply(schema) }
    }

    /// The name an API schema is applied under (`Name`, or `Name:instance`), if it can be applied that way, as
    /// `UsdPrim::ApplyAPI` checks.
    private static func applicable(_ name: USDToken, instanceName: USDToken?) throws -> USDToken {
        let applied = instanceName.map { name.string + ":" + $0.string } ?? name.string
        guard let schema = UsdSchemaRegistry.applied(applied), schema.info.identifier == name.string else {
            let kind = instanceName == nil ? "single-apply" : "multiple-apply"
            throw USDLayerError(errorDescription: "'\(name.string)' isn't a \(kind) API schema" + (instanceName?.string.isEmpty == true ? " instance" : "") + ".")
        }
        return USDToken(applied)
    }

    private func _apply(_ schema: USDToken) throws {
        try editList("apiSchemas", USDToken.self) { current in
            var operation = current ?? USDLayer.ListOperation<USDToken>()
            if operation.explicit != nil {
                if !operation.explicit!.contains(schema) { operation.explicit!.append(schema) }
            } else if !operation.prepended.contains(schema) {
                operation.prepended.append(schema)
            }
            return operation
        }
    }

    /// Removes an API schema: deleted in the edit target's `apiSchemas`.
    public func removeAPISchema(_ name: USDToken) throws { try remove(Self.applicable(name, instanceName: nil), "apiSchemas") }
    public func removeAPISchema(_ name: USDToken, instanceName: USDToken) throws {
        try remove(Self.applicable(name, instanceName: instanceName), "apiSchemas")
    }

    // MARK: Composition

    public var references: ReferenceCollection { ReferenceCollection(prim: self) }
    public var payloads: PayloadCollection { PayloadCollection(prim: self) }
    public var inherits: InheritCollection { InheritCollection(prim: self) }
    public var specializes: SpecializeCollection { SpecializeCollection(prim: self) }
    public var variantSets: VariantSetCollection { VariantSetCollection(prim: self) }
    /// Whether the prim is a prototype instances share, `/__Prototype_N`.
    public var isPrototype: Bool { entry?.isPrototype ?? false }
    /// An instance's prototype; an invalid prim for a prim that isn't an instance.
    public var prototype: USDPrim {
        guard let entry, let path = stage.data.prototypePath(of: entry) else { return USDPrim(stage: stage, path: .empty) }
        return USDPrim(stage: stage, path: USDLayer.Path(unchecked: path))
    }

    /// Where an item goes in a composition list.
    /// Unverified: the cases follow USD's list positions, not Apple's documentation.
    public enum ListPosition: Sendable, Hashable { case frontOfPrependList, backOfPrependList, frontOfAppendList, backOfAppendList }

    /// A reference to an external layer or asset. Printed by reflection, as Apple's USDKit prints it:
    /// `Reference(core: SdfReference(a.usda, /A, SdfLayerOffset(0, 1), {'k': 1}))`.
    public struct Reference: Hashable, @unchecked Sendable {
        internal var core: _SdfArc

        public init(assetPath: String? = nil, primPath: USDLayer.Path? = nil, layerOffset: USDLayer.TimeOffset = USDLayer.TimeOffset(),
                    customData: [String: USDValue] = [:]) {
            core = _SdfArc(kind: "SdfReference", assetPath: assetPath, primPath: primPath, layerOffset: layerOffset, customData: customData)
        }

        public var assetPath: String? {
            get { core.assetPath }
            set { core.assetPath = newValue }
        }
        public var primPath: USDLayer.Path? {
            get { core.primPath }
            set { core.primPath = newValue }
        }
        public var layerOffset: USDLayer.TimeOffset {
            get { core.layerOffset }
            set { core.layerOffset = newValue }
        }
        public var customData: [String: USDValue] {
            get { core.customData ?? [:] }
            set { core.customData = newValue }
        }

        public mutating func setCustomData(_ key: String, to value: USDValue) { customData[key] = value }

        /// Whether it names a prim in the same layer stack, with no asset.
        public var isInternal: Bool { assetPath?.isEmpty ?? true }
    }

    /// A payload: a reference that can be left unloaded. Printed by reflection, as
    /// `Payload(core: SdfPayload(a.usda, /A, SdfLayerOffset(0, 1)))`.
    public struct Payload: Hashable, @unchecked Sendable {
        internal var core: _SdfArc

        public init(assetPath: String? = nil, primPath: USDLayer.Path? = nil, layerOffset: USDLayer.TimeOffset = USDLayer.TimeOffset()) {
            core = _SdfArc(kind: "SdfPayload", assetPath: assetPath, primPath: primPath, layerOffset: layerOffset, customData: nil)
        }

        public var assetPath: String? {
            get { core.assetPath }
            set { core.assetPath = newValue }
        }
        public var primPath: USDLayer.Path? {
            get { core.primPath }
            set { core.primPath = newValue }
        }
        public var layerOffset: USDLayer.TimeOffset {
            get { core.layerOffset }
            set { core.layerOffset = newValue }
        }
    }

    // MARK: Properties

    /// A named property on a prim, which is either an attribute or a relationship.
    public struct Property: Sendable {
        public let stage: USDStage
        public let path: USDLayer.Path
        public var isValid: Bool { !nodes.isEmpty }
        public var name: USDToken { USDToken(path.text.split(separator: ".").last.map(String.init) ?? "") }
        /// The name's last component, after its namespaces.
        public var baseName: USDToken { USDToken(name.string.split(separator: ":", omittingEmptySubsequences: false).last.map(String.init) ?? "") }
        /// The namespaces before the name's last component, joined by `:`.
        public var namespace: USDToken {
            let components = name.string.split(separator: ":", omittingEmptySubsequences: false)
            return USDToken(components.dropLast().joined(separator: ":"))
        }
        public var primPath: USDLayer.Path { path.primPath }
        public var prim: USDPrim { USDPrim(stage: stage, path: path.primPath) }

        /// Whether a property's value can change over time.
        public enum Variability: Sendable, Hashable { case varying, uniform }

        /// The property's specs, strongest first, then its schema's definition; none when it or its prim doesn't
        /// exist.
        internal var nodes: [UsdNode] {
            guard path.kind == .property, let entry = prim.entry else { return [] }
            return entry.resolvedPropertyNodes(name.string)
        }

        /// The property's specs, strongest first.
        internal var authoredNodes: [UsdNode] {
            guard path.kind == .property, let entry = prim.entry else { return [] }
            return entry.propertyNodes(name.string)
        }

        /// Its schema's definition of it; nil for a property no schema of its prim defines.
        internal var definitionNode: UsdNode? { prim.entry?.definition.node(name.string) }

        /// Whether it's authored or defined by its prim's schemas.
        public var isDefined: Bool { isValid }

        /// Whether a spec authors it.
        public var isAuthored: Bool { !authoredNodes.isEmpty }

        internal var isAttribute: Bool { nodes.first?.spec?.type == .attribute }
        internal var isRelationship: Bool { nodes.first?.spec?.type == .relationship }

        /// Whether the strongest opinion declares it custom rather than part of a schema; never for a property its
        /// prim's schemas define.
        public var isCustom: Bool {
            guard definitionNode == nil else { return false }
            return nodes.lazy.compactMap { $0.field("custom")?.value(as: Bool.self) }.first ?? false
        }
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
                stage.data.changing {
                    guard isValid, let spec = authoredSpec() else { return }
                    stage.data.targetLayer.setTargets(USDLayer.Path(unchecked: spec), "connectionPaths", newValue)
                }
            }
        }
        public var roleName: USDToken { typeName.role }

        /// The times of its samples, in the stage's time.
        public var timeSamples: [USDStage.TimeCode] {
            UsdValueResolution.sampleTimes(nodes, clips: stage.data.clipSamples(path)).map { USDStage.TimeCode($0) }
        }

        /// Its type: its schema's, for an attribute a schema defines, else the strongest opinion's.
        public var typeName: ValueType {
            guard let name = typeNodes.lazy.compactMap({ $0.field("typeName")?.value(as: USDToken.self) }).first else { return .invalid }
            return ValueType.type(named: name)
        }

        /// Its variability: its schema's, for an attribute a schema defines, else the strongest opinion's.
        public var variability: Property.Variability {
            typeNodes.lazy.compactMap { $0.field("variability")?.value(as: Property.Variability.self) }.first ?? .varying
        }

        /// The opinions its type and variability come from.
        private var typeNodes: [UsdNode] { property.definitionNode.map { [$0] } ?? nodes }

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
        @discardableResult
        public func setValue<T: Value>(_ value: T, at time: USDStage.TimeCode = .default) -> Bool {
            setStoredValue(T._attributeStore(value), at: time)
        }

        /// Sets a value already in the form `USDValue` keeps it.
        internal func setStoredValue(_ stored: USDValue._Stored, at time: USDStage.TimeCode) -> Bool {
            stage.data.changing { _setStoredValue(stored, at: time) }
        }

        private func _setStoredValue(_ stored: USDValue._Stored, at time: USDStage.TimeCode) -> Bool {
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
        @discardableResult
        public func clear() -> Bool { stage.data.changing { _clear() } }

        private func _clear() -> Bool {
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
                stage.data.changing {
                    guard isValid, let spec = stage.data.propertySpec(path.text, type: .relationship, fields: [
                        ("custom", USDValue(isCustom)), ("variability", USDValue(Property.Variability.uniform)),
                    ]) else { return }
                    stage.data.targetLayer.setTargets(USDLayer.Path(unchecked: spec), "targetPaths", newValue)
                }
            }
        }
    }
}


/// `SdfReference` or `SdfPayload`, as OpenUSD prints them: asset, prim path, layer offset, and a reference's custom data.
struct _SdfArc: Hashable, @unchecked Sendable, CustomDebugStringConvertible {
    let kind: String
    var assetPath: String?
    var primPath: USDLayer.Path?
    var layerOffset: USDLayer.TimeOffset
    var customData: [String: USDValue]?

    static func == (lhs: _SdfArc, rhs: _SdfArc) -> Bool {
        lhs.assetPath == rhs.assetPath && lhs.primPath == rhs.primPath && lhs.layerOffset == rhs.layerOffset && lhs.customData == rhs.customData
    }
    func hash(into hasher: inout Hasher) {
        hasher.combine(assetPath)
        hasher.combine(primPath)
        hasher.combine(layerOffset)
        hasher.combine(customData?.keys.sorted())
    }

    var debugDescription: String {
        var parts = [assetPath ?? "", primPath?.text ?? "", layerOffset.core.debugDescription]
        if let customData { parts.append(_VtValue(stored: USDValue.dictionary(customData).stored).debugDescription) }
        return kind + "(" + parts.joined(separator: ", ") + ")"
    }
}
