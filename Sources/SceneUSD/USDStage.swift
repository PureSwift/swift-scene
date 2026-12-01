import SceneFormats

/// Authored USDA values. Numeric spelling is retained so 64-bit integers do not lose precision.
/// This syntax model does not apply schema defaults or validate schema-specific value types.
public indirect enum USDValue: Hashable, Sendable {
    case boolean(Bool)
    case number(String)
    case string(String)
    case asset(String)
    case path(String)
    case array([USDValue])
    case tuple([USDValue])
    case dictionary([String: USDTypedValue])
    /// The USDA `None` value block, distinct from an absent authored value.
    case blocked
}

/// A dictionary entry keeps its declared type, including array suffixes.
public struct USDTypedValue: Hashable, Sendable {
    public let typeName: String
    public let value: USDValue

    public init(typeName: String, value: USDValue) {
        self.typeName = typeName
        self.value = value
    }
}

public struct USDProperty: Hashable, Sendable {
    public enum Kind: Hashable, Sendable { case attribute, relationship }
    public enum Variability: Hashable, Sendable { case varying, uniform }

    public let name: String
    public let kind: Kind
    /// Nil for relationships.
    public let typeName: String?
    public let isCustom: Bool
    public let variability: Variability
    public let value: USDValue?
    public let metadata: [String: USDValue]
    /// For a connection or target list that edits a weaker opinion (prepend, append, add or delete) rather than
    /// replacing it: the edits, weakest first. `value` is then the list they make from an empty one.
    public internal(set) var listEdits: [USDListEdit] = []
    /// The attribute's values over time (`.timeSamples`), in time-code order; empty when it has none.
    public internal(set) var timeSamples: [USDTimeSample] = []

    /// A property of a layer to write (`USDLayerWriter`).
    public init(name: String, kind: Kind, typeName: String?, isCustom: Bool = false, variability: Variability = .varying,
                value: USDValue?, metadata: [String: USDValue] = [:], timeSamples: [USDTimeSample] = []) {
        self.name = name
        self.kind = kind
        self.typeName = typeName
        self.isCustom = isCustom
        self.variability = variability
        self.value = value
        self.metadata = metadata
        self.timeSamples = timeSamples
    }
}

/// An attribute's value at a time code.
public struct USDTimeSample: Hashable, Sendable {
    public let time: Double
    public let value: USDValue

    public init(time: Double, value: USDValue) {
        self.time = time
        self.value = value
    }
}

/// A named variant set and the specs of its variants. Each variant's content is a prim spec whose path carries
/// the variant selection, such as `/Asset{look=red}`, and whose children's paths continue from it.
public struct USDVariantSet: Hashable, Sendable {
    public let name: String
    public let variants: [Variant]

    public struct Variant: Hashable, Sendable {
        public let name: String
        public let content: USDPrim
    }
}

/// A reference or payload arc: a prim in another layer, or in the same one when `assetPath` is empty.
public struct USDReference: Hashable, Sendable {
    /// Empty for a reference into the layer that authors it.
    public let assetPath: String
    /// Nil for the referenced layer's default prim.
    public let primPath: String?
    /// How the referenced layer's times map into the referencing one's.
    public var timeOffset = USDTimeOffset()

    public init(assetPath: String, primPath: String?, timeOffset: USDTimeOffset = USDTimeOffset()) {
        self.assetPath = assetPath
        self.primPath = primPath
        self.timeOffset = timeOffset
    }
}

/// A layer offset: a time `t` in the inner layer is `offset + scale × t` in the outer one.
public struct USDTimeOffset: Hashable, Sendable {
    public var offset: Double = 0
    public var scale: Double = 1

    public init(offset: Double = 0, scale: Double = 1) {
        self.offset = offset
        self.scale = scale
    }

    public var isIdentity: Bool { offset == 0 && scale == 1 }

    /// `self` applied after `inner`.
    public func after(_ inner: USDTimeOffset) -> USDTimeOffset {
        USDTimeOffset(offset: offset + scale * inner.offset, scale: scale * inner.scale)
    }

    public func apply(_ time: Double) -> Double { offset + scale * time }
}

public struct USDPrim: Hashable, Sendable {
    public let name: String
    public let path: String
    /// Nil for a typeless definition.
    public let typeName: String?
    public let metadata: [String: USDValue]
    public let properties: [USDProperty]
    public let children: [USDPrim]
    public enum Specifier: Hashable, Sendable { case def, over, `class` }
    /// What the prim's spec authors. Composed stages hold only defined, concrete prims.
    public internal(set) var specifier = Specifier.def
    /// Reference and payload arcs of a layer's spec, as authored; composition resolves them.
    public internal(set) var references: [USDReference] = []
    public internal(set) var payloads: [USDReference] = []
    /// Inherit and specialize arcs of a layer's spec, as authored prim paths.
    public internal(set) var inherits: [String] = []
    public internal(set) var specializes: [String] = []
    /// The variant sets this spec authors, as authored; composition applies the selected variants.
    public internal(set) var variantSets: [USDVariantSet] = []

    /// A prim of a layer to write (`USDLayerWriter`).
    public init(name: String, path: String, typeName: String?, metadata: [String: USDValue], properties: [USDProperty],
                children: [USDPrim], specifier: Specifier = .def) {
        self.name = name
        self.path = path
        self.typeName = typeName
        self.metadata = metadata
        self.properties = properties
        self.children = children
        self.specifier = specifier
    }

    public subscript(property name: String) -> USDProperty? {
        properties.first { $0.name == name }
    }
}

/// A static stage composed from a root layer, its sublayers, and the layers its references and payloads name.
/// Overrides, `def`s, sublayers, inherits, variants, references, payloads and specializes are composed, with time
/// samples, layer offsets, value clips and list-edited targets (`USDComposer` has the rules). Abstract (`class`)
/// prims are left out. Shading connection paths are retained without evaluation. Asset paths are made relative to the root
/// layer, and nothing is opened except layers that composition needs.
public struct USDStage: Hashable, Sendable {
    public let metadata: [String: USDValue]
    public let rootPrims: [USDPrim]

    /// A stage from USDA text. References and payloads into other layers cannot be followed.
    public init(usda bytes: [UInt8]) throws(SceneFormatError) {
        try self.init(root: USDLayer(usda: bytes), identifier: "", loader: nil)
    }

    /// A stage from a Crate (USDC) layer. References and payloads into other layers cannot be followed.
    public init(crate bytes: [UInt8]) throws(SceneFormatError) {
        try self.init(root: USDLayer(crate: bytes), identifier: "", loader: nil)
    }

    /// A stage from a USDA or Crate layer, following sublayers, references and payloads through the loader, which
    /// takes a path relative to the root layer's directory.
    public init(bytes: [UInt8], resourceLoader: SceneResourceLoader? = nil) throws(SceneFormatError) {
        try self.init(root: USDLayer(bytes: bytes), identifier: "", loader: resourceLoader)
    }

    /// Opens the package's first layer, USDA text or Crate, composing other layers from the package.
    public init(archive: USDZArchive) throws(SceneFormatError) {
        guard let layer = archive.defaultLayer else {
            throw .malformed("USDZ has no default USD layer", offset: nil)
        }
        try self.init(root: USDLayer(bytes: Array(layer.data)), identifier: layer.path) { path throws(SceneFormatError) in
            guard let entry = archive[path] else { throw .malformed("Missing USDZ layer \(path)", offset: nil) }
            return Array(entry.data)
        }
    }

    init(root: USDLayer, identifier: String, loader: USDComposer.Loader?) throws(SceneFormatError) {
        (metadata, rootPrims) = try USDComposer(root: root, identifier: identifier, loader: loader).compose()
    }

    public var defaultPrim: USDPrim? {
        guard case .string(let name) = metadata["defaultPrim"] else { return nil }
        return rootPrims.first { $0.name == name }
    }

    /// Looks up an absolute prim path. Property paths and relative paths are not accepted.
    public func prim(at path: String) -> USDPrim? {
        guard path.first == "/" else { return nil }
        let components = path.dropFirst().split(separator: "/", omittingEmptySubsequences: false)
        var siblings = rootPrims
        var result: USDPrim?
        for component in components {
            guard !component.isEmpty, let prim = siblings.first(where: { $0.name == component }) else { return nil }
            result = prim
            siblings = prim.children
        }
        return result
    }

    /// Depth-first authored order, including inactive definitions. This is not a composed UsdPrimRange.
    public func traverse() -> [USDPrim] {
        var result: [USDPrim] = []
        var pending = Array(rootPrims.reversed())
        while let prim = pending.popLast() {
            result.append(prim)
            pending.append(contentsOf: prim.children.reversed())
        }
        return result
    }
}

/// An edit of a weaker list of relationship or connection targets, as `SdfListOp` applies it: deleted items are
/// removed, added ones appended when missing, prepended ones moved to the front and appended ones to the end, in
/// their order. Reordering isn't applied.
public struct USDListEdit: Hashable, Sendable {
    public var added: [USDValue] = []
    public var prepended: [USDValue] = []
    public var appended: [USDValue] = []
    public var deleted: [USDValue] = []

    public init(added: [USDValue] = [], prepended: [USDValue] = [], appended: [USDValue] = [], deleted: [USDValue] = []) {
        self.added = added
        self.prepended = prepended
        self.appended = appended
        self.deleted = deleted
    }

    public func applied(to list: [USDValue]) -> [USDValue] {
        var result = list.filter { !deleted.contains($0) }
        for item in added where !result.contains(item) { result.append(item) }
        if !prepended.isEmpty { result = prepended + result.filter { !prepended.contains($0) } }
        if !appended.isEmpty { result = result.filter { !appended.contains($0) } + appended }
        return result
    }

    /// The edit with every item passed through `transform`; items it returns nil for are dropped.
    func mapped(_ transform: (USDValue) throws(SceneFormatError) -> USDValue?) throws(SceneFormatError) -> USDListEdit {
        func map(_ items: [USDValue]) throws(SceneFormatError) -> [USDValue] {
            var result: [USDValue] = []
            for item in items { if let mapped = try transform(item) { result.append(mapped) } }
            return result
        }
        return USDListEdit(added: try map(added), prepended: try map(prepended), appended: try map(appended), deleted: try map(deleted))
    }
}
