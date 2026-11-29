#if !canImport(Darwin)

import Foundation

/// A single node in a stage's scene hierarchy that holds attributes, relationships, metadata, and child prims.
///
/// Stub: a prim is a handle to a path on a stage, and no prim exists, so every handle is invalid. Queries return
/// empty results, and anything that authors or composes does nothing, throws, or returns an invalid handle.
public struct USDPrim: Sendable, CustomStringConvertible {
    public let stage: USDStage
    public let path: USDLayer.Path

    init(stage: USDStage, path: USDLayer.Path) {
        self.stage = stage
        self.path = path
    }

    // MARK: Identifying the prim

    public var primPath: USDLayer.Path { path }
    public var isValid: Bool { false }
    public var specifier: Specifier { .over }
    public var parent: USDPrim? { nil }
    public var description: String { "USDPrim(\(path))" }

    /// How a prim definition behaves in composition.
    public enum Specifier: Sendable { case def, over, `class` }

    // MARK: Traversing the hierarchy

    public var children: [USDPrim] { [] }
    public var allChildren: [USDPrim] { [] }
    public var descendants: [USDPrim] { [] }
    public var allDescendants: [USDPrim] { [] }
    public var nextSibling: USDPrim? { nil }
    public func children(where predicate: Predicate) -> [USDPrim] { [] }
    public func descendants(where predicate: Predicate) -> [USDPrim] { [] }
    public func nextSibling(where predicate: Predicate) -> USDPrim { USDPrim(stage: stage, path: .empty) }
    public func prim(at path: USDLayer.Path) -> USDPrim { USDPrim(stage: stage, path: path) }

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
    }

    // MARK: Properties

    public var attributes: [Attribute] { [] }
    public var authoredAttributes: [Attribute] { [] }
    public var properties: [Property] { [] }
    public var authoredProperties: [Property] { [] }
    public var propertyNames: [USDToken] { [] }

    public func attribute(named name: USDToken) -> Attribute { Attribute(stage: stage, path: path.appending(property: name)) }
    public func property(named name: USDToken) -> Property { Property(stage: stage, path: path.appending(property: name)) }
    public func relationship(named name: USDToken) -> Relationship { Relationship(stage: stage, path: path.appending(property: name)) }
    public func attribute(at path: USDLayer.Path) -> Attribute { Attribute(stage: stage, path: path) }
    public func property(at path: USDLayer.Path) -> Property { Property(stage: stage, path: path) }

    /// Creates an attribute, or returns the existing one. Stub: returns an invalid attribute.
    @discardableResult
    public func makeAttribute(named name: USDToken, as type: Attribute.ValueType, custom: Bool = true,
                              variability: Property.Variability = .varying) -> Attribute {
        attribute(named: name)
    }

    /// Creates a relationship, or returns the existing one. Stub: returns an invalid relationship.
    @discardableResult
    public func makeRelationship(named name: USDToken, custom: Bool) -> Relationship { relationship(named: name) }

    /// A named attribute's value at the default time. Stub: reads nil and ignores writes.
    public subscript<T: Attribute.Value>(attributeName: USDToken, as type: T.Type) -> T? {
        get { nil }
        nonmutating set {}
    }

    // MARK: Metadata

    public var displayName: String {
        get { "" }
        set {}
    }
    public var documentation: String {
        get { "" }
        set {}
    }
    public var isHidden: Bool {
        get { false }
        set {}
    }
    public var customData: [String: USDValue] {
        get { [:] }
        set {}
    }
    public var assetInfo: [String: USDValue] {
        get { [:] }
        set {}
    }
    public func customDataByKey(_ key: String) -> USDValue? { nil }
    public func assetInfoByKey(_ key: String) -> USDValue? { nil }
    public func metadata(_ key: USDToken) -> USDValue? { nil }
    public func setMetadata(_ key: USDToken, value: USDValue) {}
    public func hasMetadata(_ key: USDToken) -> Bool { false }
    public func hasAuthoredMetadata(_ key: USDToken) -> Bool { false }
    public func clearMetadata(_ key: USDToken) {}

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
    public struct Reference: Hashable, Sendable {
        public var assetPath: String?
        public var primPath: USDLayer.Path?
        public var layerOffset: USDLayer.TimeOffset
        public private(set) var customData: [String: USDValue] = [:]

        public init(assetPath: String? = nil, primPath: USDLayer.Path? = nil, layerOffset: USDLayer.TimeOffset = .identity) {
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
    public struct Payload: Hashable, Sendable {
        public var assetPath: String?
        public var primPath: USDLayer.Path?
        public var layerOffset: USDLayer.TimeOffset

        public init(assetPath: String? = nil, primPath: USDLayer.Path? = nil, layerOffset: USDLayer.TimeOffset = .identity) {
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
        /// Runs the body with the stage's edit target set to author into the selected variant. Stub: the body gets an
        /// edit target with no layer.
        public func withEditTarget<R>(layer: USDLayer? = nil, _ body: (USDStage.EditTarget) throws -> R) rethrows -> R {
            try body(USDStage.EditTarget(layer: layer))
        }
    }

    // MARK: Properties

    /// A named property on a prim, which is either an attribute or a relationship.
    public struct Property: Sendable {
        public let stage: USDStage
        public let path: USDLayer.Path
        public var isValid: Bool { false }
        public var name: USDToken { USDToken(path.text.split(separator: ".").last.map(String.init) ?? "") }
        public var primPath: USDLayer.Path { path.primPath }
        public var prim: USDPrim { USDPrim(stage: stage, path: path.primPath) }

        /// Whether a property's value can change over time.
        public enum Variability: Sendable { case varying, uniform, config }

        /// A handle to a property definition (attribute or relationship) stored in a layer.
        public struct Spec: Sendable {
            public let layer: USDLayer
            public let path: USDLayer.Path
            public var name: USDToken { USDToken(path.text.split(separator: ".").last.map(String.init) ?? "") }
            public var isCustom: Bool { false }
        }
    }

    /// A property that stores a typed, possibly animated value.
    public struct Attribute: Sendable {
        public let stage: USDStage
        public let path: USDLayer.Path

        public var isValid: Bool { false }
        public var name: USDToken { USDToken(path.text.split(separator: ".").last.map(String.init) ?? "") }
        public var primPath: USDLayer.Path { path.primPath }
        public var prim: USDPrim { USDPrim(stage: stage, path: path.primPath) }
        public var connections: [USDLayer.Path] { [] }
        public var roleName: USDToken { typeName.role }
        public var timeSamples: [USDStage.TimeCode] { [] }
        public var typeName: ValueType { .invalid }
        public var variability: Property.Variability { .varying }

        /// The attribute's value at a time, or nil if unauthored. Stub: always nil.
        public func value<T>(at time: USDStage.TimeCode) -> T? { nil }
        /// Sets the attribute's value at a time. Stub: returns false.
        public func setValue<T>(_ value: T, at time: USDStage.TimeCode) -> Bool { false }
        /// Clears the authored value. Stub: returns false.
        public func clear() -> Bool { false }

        /// A value that can be stored on an attribute in a USD file.
        public protocol Value: Sendable {}

        /// A type that describes the kind of value an attribute can store, such as `float3` or `token[]`.
        public struct ValueType: Hashable, Sendable {
            public let name: USDToken

            fileprivate init(name: USDToken) { self.name = name }

            public static let invalid = ValueType(name: "")

            /// The type with the given USD name, such as `float3`.
            public static func type(named name: USDToken) -> ValueType { ValueType(name: name) }

            public var isArray: Bool { name.string.hasSuffix("[]") }
            /// The array type of this type, or this type if it is already an array.
            public var array: ValueType { isArray || name.isEmpty ? self : ValueType(name: USDToken(name.string + "[]")) }
            /// The element type of an array type, or this type if it is not an array.
            public var scalar: ValueType { isArray ? ValueType(name: USDToken(String(name.string.dropLast(2)))) : self }

            /// The semantic role the type carries, such as `Point` for `point3f`, or an empty token.
            public var role: USDToken {
                let base = scalar.name.string
                for (prefix, role) in [("color", "Color"), ("normal", "Normal"), ("point", "Point"), ("vector", "Vector"),
                                       ("texCoord", "TextureCoordinate"), ("frame", "Frame"), ("group", "Group")]
                    where base.hasPrefix(prefix) { return USDToken(role) }
                return ""
            }

            public static let asset = ValueType(name: "asset")
            public static let bool = ValueType(name: "bool")
            public static let color3d = ValueType(name: "color3d")
            public static let color3f = ValueType(name: "color3f")
            public static let color3h = ValueType(name: "color3h")
            public static let color4d = ValueType(name: "color4d")
            public static let color4f = ValueType(name: "color4f")
            public static let color4h = ValueType(name: "color4h")
            public static let double = ValueType(name: "double")
            public static let double2 = ValueType(name: "double2")
            public static let double3 = ValueType(name: "double3")
            public static let double4 = ValueType(name: "double4")
            public static let float = ValueType(name: "float")
            public static let float2 = ValueType(name: "float2")
            public static let float3 = ValueType(name: "float3")
            public static let float4 = ValueType(name: "float4")
            public static let frame4d = ValueType(name: "frame4d")
            public static let group = ValueType(name: "group")
            public static let half = ValueType(name: "half")
            public static let half2 = ValueType(name: "half2")
            public static let half3 = ValueType(name: "half3")
            public static let half4 = ValueType(name: "half4")
            public static let int2 = ValueType(name: "int2")
            public static let int3 = ValueType(name: "int3")
            public static let int32 = ValueType(name: "int")
            public static let int4 = ValueType(name: "int4")
            public static let int64 = ValueType(name: "int64")
            public static let matrix2d = ValueType(name: "matrix2d")
            public static let matrix3d = ValueType(name: "matrix3d")
            public static let matrix4d = ValueType(name: "matrix4d")
            public static let normal3d = ValueType(name: "normal3d")
            public static let normal3f = ValueType(name: "normal3f")
            public static let normal3h = ValueType(name: "normal3h")
            public static let opaque = ValueType(name: "opaque")
            public static let pathExpression = ValueType(name: "pathExpression")
            public static let point3d = ValueType(name: "point3d")
            public static let point3f = ValueType(name: "point3f")
            public static let point3h = ValueType(name: "point3h")
            public static let quatd = ValueType(name: "quatd")
            public static let quatf = ValueType(name: "quatf")
            public static let quath = ValueType(name: "quath")
            public static let string = ValueType(name: "string")
            public static let textureCoordinate2d = ValueType(name: "texCoord2d")
            public static let textureCoordinate2f = ValueType(name: "texCoord2f")
            public static let textureCoordinate2h = ValueType(name: "texCoord2h")
            public static let textureCoordinate3d = ValueType(name: "texCoord3d")
            public static let textureCoordinate3f = ValueType(name: "texCoord3f")
            public static let textureCoordinate3h = ValueType(name: "texCoord3h")
            public static let timeCode = ValueType(name: "timecode")
            public static let token = ValueType(name: "token")
            public static let uchar = ValueType(name: "uchar")
            public static let uint32 = ValueType(name: "uint")
            public static let uint64 = ValueType(name: "uint64")
            public static let vector3d = ValueType(name: "vector3d")
            public static let vector3f = ValueType(name: "vector3f")
            public static let vector3h = ValueType(name: "vector3h")
        }

        /// A handle to an attribute definition stored in a layer.
        public struct Spec: Sendable {
            public let layer: USDLayer
            public let path: USDLayer.Path

            /// Creates an attribute spec under a prim spec. Stub: authoring is unimplemented, so this is nil.
            public init?(owner: USDPrim.Spec, name: USDToken, typeName: ValueType,
                         variability: Property.Variability = .varying, isCustom: Bool = false) { return nil }

            public init?(layer: USDLayer, attributePath: USDLayer.Path, typeName: ValueType,
                         variability: Property.Variability = .varying, isCustom: Bool = false) { return nil }

            public var name: USDToken { USDToken(path.text.split(separator: ".").last.map(String.init) ?? "") }
            public var defaultValue: USDValue? {
                get { nil }
                nonmutating set {}
            }
            public var connectionPaths: [USDLayer.Path]? { nil }
        }
    }

    /// A property that connects a prim to other objects in the stage by their paths.
    public struct Relationship: Sendable {
        public let stage: USDStage
        public let path: USDLayer.Path
        public var isValid: Bool { false }
        public var name: USDToken { USDToken(path.text.split(separator: ".").last.map(String.init) ?? "") }
        public var primPath: USDLayer.Path { path.primPath }
        public var prim: USDPrim { USDPrim(stage: stage, path: path.primPath) }
        public var targets: [USDLayer.Path] { [] }

        /// A handle to a relationship definition stored in a layer.
        public struct Spec: Sendable {
            public let layer: USDLayer
            public let path: USDLayer.Path

            public init?(owner: USDPrim.Spec, name: USDToken, variability: Property.Variability = .uniform, isCustom: Bool = false) { return nil }
            public var name: USDToken { USDToken(path.text.split(separator: ".").last.map(String.init) ?? "") }
            public var targetPaths: [USDLayer.Path]? { nil }
        }
    }

    // MARK: Specs

    /// A handle to a prim definition stored in a layer.
    public struct Spec: Sendable {
        public let layer: USDLayer
        public let path: USDLayer.Path

        /// Creates a top-level prim spec in a layer. Stub: authoring is unimplemented, so this is nil.
        public init?(parentLayer: USDLayer, name: USDToken, specifier: Specifier, typeName: USDToken = "") { return nil }
        /// Creates a prim spec under another. Stub: authoring is unimplemented, so this is nil.
        public init?(parentPrimSpec: Spec, name: USDToken, specifier: Specifier, typeName: USDToken = "") { return nil }
        public init?(layer: USDLayer, primPath: USDLayer.Path) { return nil }

        public var name: USDToken { USDToken(path.text.split(separator: "/").last.map(String.init) ?? "") }
        public var typeName: USDToken { "" }
        public var specifier: Specifier { .over }
        public var parent: Spec? { nil }
        public var children: [Spec] { [] }
        public var properties: [Property.Spec] { [] }
        public var attributes: [Attribute.Spec] { [] }
        public var relationships: [Relationship.Spec] { [] }
    }
}

#endif
