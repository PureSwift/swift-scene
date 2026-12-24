#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
#if canImport(System)
import System
#endif


/// A 3D scene composed from one or more Universal Scene Description (USD) documents.
///
/// A stage is a handle: copies share the same composed scene. Its prims are composed from its layers as they are
/// asked for (`UsdStageData`).
public struct USDStage: Sendable {
    internal let data: UsdStageData

    internal init(data: UsdStageData) { self.data = data }

    /// Creates a new memory-backed stage, on an anonymous root layer, with an anonymous session layer.
    public init(displayName: String? = nil, loadingPayloads: InitialLoadRule = .all) {
        let root = SdfLayerData.anonymous(displayName: displayName ?? "")
        data = UsdStageData(rootLayer: root, sessionLayer: .session(for: root), loadRule: loadingPayloads)
    }

    /// Creates a stage from the text of a `.usda` document.
    public init(string: String, loadingPayloads: InitialLoadRule = .all) throws {
        let layer = SdfLayerData.anonymous(displayName: "")
        try USDLayer.parse(Array(string.utf8), into: layer, source: layer.identifier)
        data = UsdStageData(rootLayer: layer, sessionLayer: .session(for: layer), loadRule: loadingPayloads)
    }

    /// Creates a stage from a USD document in memory: USDA, Crate or a USDZ package, as `type` names it (the bytes
    /// decide between USDA and Crate). It's read from a file in the temporary directory, which stays there: layers
    /// in a package, and value clips, are opened as composition asks for them.
    public init(_ buffer: Data, type: UTType, loadingPayloads: InitialLoadRule = .all) throws {
        let isPackage = buffer.starts(with: [0x50, 0x4b, 3, 4])
        let ext = isPackage ? "usdz" : buffer.starts(with: Array("PXR-USDC".utf8)) ? "usdc" : "usda"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("USDStage-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("buffer." + ext)
        try buffer.write(to: file)
        self = try Self.open(rootLayer: USDLayer.open(file.path), options: .loadRule(loadingPayloads))
    }

    // MARK: Opening a stage

    /// Opens a stage using the file at a URL as its root layer.
    public static func open(_ url: URL, loadingPayloads: InitialLoadRule = .all) throws -> USDStage {
        try open(rootLayer: USDLayer.open(url.path), options: .loadRule(loadingPayloads))
    }

    /// Opens a stage using the file at a path as its root layer; with `.createNew`, a new layer written there.
    public static func open(_ path: FilePath, sessionLayer: USDLayer? = nil, options: OpenOptions = []) throws -> USDStage {
        let layer = try USDLayer.open(path.description, options: options.createsNew ? .createNew : [])
        return try open(rootLayer: layer, sessionLayer: sessionLayer, options: options)
    }

    /// Opens a stage rooted at a given layer, with a new anonymous session layer if none is given.
    public static func open(rootLayer: USDLayer, sessionLayer: USDLayer? = nil, options: OpenOptions = []) throws -> USDStage {
        USDStage(data: UsdStageData(rootLayer: rootLayer.data,
                                    sessionLayer: sessionLayer?.data ?? .session(for: rootLayer.data),
                                    loadRule: options.loadRule ?? .all))
    }

    /// Whether payloads are loaded when a stage is opened.
    public enum InitialLoadRule: Sendable { case all, none }

    /// Options that specify behavior related to opening a stage.
    public struct OpenOptions: ExpressibleByArrayLiteral, Sendable {
        public var createsNew = false
        public var loadRule: InitialLoadRule?

        public init() {}
        public init(arrayLiteral elements: OpenOptions...) {
            for element in elements {
                createsNew = createsNew || element.createsNew
                loadRule = element.loadRule ?? loadRule
            }
        }

        /// Creates a new layer instead of opening a file, overwriting any file at the path.
        public static let createNew = { var options = OpenOptions(); options.createsNew = true; return options }()

        /// Opens the stage with the given payload loading rule.
        public static func loadRule(_ rule: InitialLoadRule) -> OpenOptions {
            var options = OpenOptions()
            options.loadRule = rule
            return options
        }
    }

    // MARK: Layers and editing

    public var rootLayer: USDLayer { USDLayer(data: data.rootLayer) }
    public var sessionLayer: USDLayer? { data.sessionLayer.map { USDLayer(data: $0) } }

    /// Where authoring operations on the stage write: the root layer, unless set to another target.
    public var editTarget: EditTarget {
        get { data.editTarget }
        nonmutating set { data.editTarget = newValue }
    }

    /// The destination for authoring operations on the stage: a layer, or a variant in one.
    public struct EditTarget: @unchecked Sendable, Equatable, CustomStringConvertible {
        internal let data: SdfLayerData?
        /// For a variant: the prim on the stage, and the variant's spec path it maps to.
        internal let variant: Variant?

        internal struct Variant: Equatable {
            let prim: String
            let spec: String
        }

        internal init(data: SdfLayerData?, variant: Variant? = nil) {
            self.data = data
            self.variant = variant
        }

        public var layer: USDLayer? { data.map { USDLayer(data: $0) } }

        public var description: String {
            "EditTarget(" + (data?.identifier ?? "none") + (variant.map { ", " + $0.prim + " -> " + $0.spec } ?? "") + ")"
        }

        public static func == (lhs: EditTarget, rhs: EditTarget) -> Bool { lhs.data === rhs.data && lhs.variant == rhs.variant }
    }

    // MARK: Accessing prims and properties

    public var pseudoRoot: USDPrim { USDPrim(stage: self, path: .absoluteRoot) }

    /// The root prim the root layer names as its default, if it exists.
    /// The prim the root layer names as its default; setting writes the root layer's `defaultPrim` (a root prim by
    /// name, another by its path), and nil clears it.
    public var defaultPrim: USDPrim? {
        get {
            guard let name = data.rootLayer.specs["/"]?.field("defaultPrim")?.value(as: USDToken.self), !name.isEmpty else { return nil }
            let prim = USDPrim(stage: self, path: USDLayer.Path(unchecked: name.string.hasPrefix("/") ? name.string : "/" + name.string))
            return prim.isValid ? prim : nil
        }
        nonmutating set {
            data.changing {
                guard let newValue, newValue.path.kind == .prim else {
                    data.rootLayer.clearField(.absoluteRoot, "defaultPrim")
                    return
                }
                let name = newValue.path.parent == .absoluteRoot ? newValue.path.name.string : newValue.path.text
                data.rootLayer.setField(.absoluteRoot, "defaultPrim", USDValue(USDToken(name)))
            }
        }
    }

    public var hasDefaultPrim: Bool { defaultPrim != nil }

    /// The stage's up axis: the strongest `upAxis` its layer stack authors, else `fallbackUpAxis`.
    public var upAxis: USDToken {
        get { stageMetadata("upAxis")?.value(as: USDToken.self) ?? Self.fallbackUpAxis }
        nonmutating set { setStageMetadata("upAxis", USDValue(newValue)) }
    }

    public static var fallbackUpAxis: USDToken { "Y" }

    /// Meters per unit of distance: the strongest `metersPerUnit` its layer stack authors, else 0.01.
    public var metersPerUnit: Double {
        get { stageMetadata("metersPerUnit")?.value(as: Double.self) ?? 0.01 }
        nonmutating set { setStageMetadata("metersPerUnit", USDValue(newValue)) }
    }

    public var hasAuthoredMetersPerUnit: Bool { stageMetadata("metersPerUnit") != nil }

    /// Sets stage metadata on the edit target's layer when it's the session layer, else on the root layer.
    internal func setStageMetadata(_ key: String, _ value: USDValue) {
        data.changing {
            let layer = data.targetLayer === data.sessionLayer ? data.targetLayer : data.rootLayer
            layer.setField(.absoluteRoot, key, value)
        }
    }

    // MARK: Muting layers

    /// Leaves a layer out of the stage's composition until it's unmuted.
    public func muteLayer(_ identifier: String) { setMuted(identifier, true) }
    public func unmuteLayer(_ identifier: String) { setMuted(identifier, false) }

    /// Mutes or unmutes a layer: its root prims are resynced, and the stage's metadata changes.
    private func setMuted(_ identifier: String, _ muted: Bool) {
        guard data.isMuted(identifier) != muted else { return }
        let roots = data.openedLayer(identifier).map { $0.names(.absoluteRoot, "primChildren").map { "/" + $0.string } } ?? []
        data.setMuted(identifier, muted)
        data.post((roots.sorted(), ["/"]))
    }
    public func isLayerMuted(_ identifier: String) -> Bool { data.isMuted(identifier) }

    /// Stage metadata: the session layer's, then the root layer's.
    internal func stageMetadata(_ key: String) -> USDValue? {
        if let value = data.sessionLayer?.specs["/"]?.field(key) { return value }
        return data.rootLayer.specs["/"]?.field(key)
    }

    public func prim(at path: USDLayer.Path) -> USDPrim { USDPrim(stage: self, path: path) }
    public func property(at path: USDLayer.Path) -> USDPrim.Property { USDPrim.Property(stage: self, path: path) }
    public func attribute(at path: USDLayer.Path) -> USDPrim.Attribute { USDPrim.Attribute(stage: self, path: path) }
    public func relationship(at path: USDLayer.Path) -> USDPrim.Relationship { USDPrim.Relationship(stage: self, path: path) }

    // MARK: Traversing the scene

    /// The active, loaded, defined, non-abstract descendant prims of the pseudo-root.
    public var descendants: [USDPrim] { pseudoRoot.descendants }
    /// All descendant prims of the pseudo-root.
    public var allDescendants: [USDPrim] { pseudoRoot.allDescendants }
    public func descendants(where predicate: USDPrim.Predicate) -> [USDPrim] { pseudoRoot.descendants(where: predicate) }

    // MARK: Authoring

    /// Defines a prim, and any missing ancestors, on the edit target.
    @discardableResult
    public func definePrim(at path: USDLayer.Path, type: USDToken = "") -> USDPrim {
        data.changing { _definePrim(at: path, type: type) }
    }

    private func _definePrim(at path: USDLayer.Path, type: USDToken = "") -> USDPrim {
        let prim = USDPrim(stage: self, path: path)
        guard path.isAbsolute, path.kind == .prim else { return prim }
        // Nothing is authored in a prototype or below an instance.
        guard !data.isInstancingProxy(path.text) else { return USDPrim(stage: self, path: .empty) }
        // As OpenUSD does: each ancestor the stage doesn't define, from the top, is defined as a typeless `def`, and
        // defining stops at the first prim that isn't then on the stage (one under an inactive prim, say).
        for ancestor in path.ancestors.reversed() + [path] {
            let target = USDPrim(stage: self, path: ancestor)
            let isTarget = ancestor == path
            if isTarget || !target.isDefined {
                guard let spec = data.primSpec(ancestor.text, specifier: .def) else { return prim }
                let specPath = USDLayer.Path(unchecked: spec)
                data.targetLayer.setField(specPath, "specifier", USDValue(USDPrim.Specifier.def))
                if isTarget, !type.isEmpty { data.targetLayer.setField(specPath, "typeName", USDValue(type)) }
            }
            guard target.isValid else { return prim }
        }
        return prim
    }

    /// Returns the prim at the path, authoring `over`s for it and any missing ancestors if the stage has none.
    @discardableResult
    public func overridePrim(at path: USDLayer.Path) -> USDPrim {
        data.changing { _overridePrim(at: path) }
    }

    private func _overridePrim(at path: USDLayer.Path) -> USDPrim {
        let prim = USDPrim(stage: self, path: path)
        guard path.kind != .prim || !data.isInstancingProxy(path.text) else { return USDPrim(stage: self, path: .empty) }
        if !prim.isValid, path.isAbsolute, path.kind == .prim { _ = data.primSpec(path.text, specifier: .over) }
        return prim
    }

    /// Removes the edit target's spec for the prim, and everything under it; false when it has none.
    @discardableResult
    public func removePrim(at path: USDLayer.Path) -> Bool {
        data.changing { _removePrim(at: path) }
    }

    private func _removePrim(at path: USDLayer.Path) -> Bool {
        let layer = data.targetLayer
        let spec = USDLayer.Path(unchecked: editTarget.specPath(path.text))
        guard path.kind == .prim, layer.specs[spec.text] != nil else { return false }
        layer.removeSpec(spec, listedIn: "primChildren", parent: spec.owner)
        return true
    }

    // MARK: Saving and reloading

    /// Saves every edited layer the stage uses, except the session layer and its sublayers, as `UsdStage::Save`.
    public func save() throws {
        let session = Set(sessionStack.map(\.identifier))
        for layer in data.allUsedLayers where !session.contains(layer.identifier) { try Self.saveIfEdited(layer) }
    }

    /// Saves the session layer and its sublayers, where edited, as `UsdStage::SaveSessionLayers`.
    public func saveSessionLayers() throws {
        for layer in sessionStack { try Self.saveIfEdited(layer) }
    }

    /// Reads every layer the stage uses from its file again, dropping unsaved edits.
    public func reload() throws {
        for layer in data.allUsedLayers where !layer.isAnonymous { try USDLayer(data: layer).reload() }
    }

    private var sessionStack: [SdfLayerData] { data.sessionLayer.map { data.layerStack($0, ancestors: []).map(\.layer) } ?? [] }

    private static func saveIfEdited(_ layer: SdfLayerData) throws {
        guard layer.isDirty, !layer.isAnonymous else { return }
        try USDLayer(data: layer).save()
    }

    // MARK: Exporting

    /// Composes all layers into one and writes it as `.usda`, `.usdc` or `.usd` (Crate), by the URL's extension, as
    /// `UsdStage::Export` does: with documentation naming the root layer.
    public func exportFlattened(to url: URL) throws {
        if url.pathExtension.lowercased() == "usdz" {
            throw USDLayerError(errorDescription: "Cannot export a flattened stage to '\(url.path)': writing package usdz layer is not allowed through this API.")
        }
        try USDLayer.write(data.flattened(sourceComment: true), to: url)
    }

    public func exportFlattened(to path: FilePath) throws { try exportFlattened(to: URL(fileURLWithPath: path.description)) }

    /// Bundles the stage's root layer and the layers and files it depends on into a `.usdz` archive, keeping its
    /// layers as they are on the stage. `preferSmallTextureFiles` writes opaque PNG textures as JPEGs, which every reader
    /// of USD opens, where they're smaller; `preferSmallMeshFiles` is a preference that isn't applied.
    public func exportPackage(to url: URL, options: ExportOptions = []) throws {
        let bytes = try exportPackage(options: options)
        do { try bytes.write(to: url) } catch { throw USDLayerError(errorDescription: "Failed to write package at '\(url.path)'.") }
    }

    public func exportPackage(to path: FilePath, options: ExportOptions = []) throws {
        try exportPackage(to: URL(fileURLWithPath: path.description), options: options)
    }

    /// Bundles the stage into a USDZ archive in memory.
    public func exportPackage(options: ExportOptions = []) throws -> Data {
        Data(try UsdPackaging.package(data, textures: options.textureQuality))
    }

    /// Options for packaging a stage into a USDZ file.
    public struct ExportOptions: ExpressibleByArrayLiteral, Hashable, Sendable {
        public var prefersSmallMeshFiles = false
        public var textureQuality: TextureQuality?

        public init() {}
        public init(arrayLiteral elements: ExportOptions...) {
            for element in elements {
                prefersSmallMeshFiles = prefersSmallMeshFiles || element.prefersSmallMeshFiles
                textureQuality = element.textureQuality ?? textureQuality
            }
        }

        /// Reduces meshes' file size via quantization and compression.
        public static let preferSmallMeshFiles = { var options = ExportOptions(); options.prefersSmallMeshFiles = true; return options }()
        /// Reduces textures' file size at the standard quality level.
        public static let preferSmallTextureFiles = preferSmallTextureFiles(quality: .standard)

        public static func preferSmallTextureFiles(quality: TextureQuality) -> ExportOptions {
            var options = ExportOptions()
            options.textureQuality = quality
            return options
        }

        /// How much detail texture compression may lose.
        public struct TextureQuality: Hashable, Sendable {
            private let level: Int

            /// The quality of the JPEGs textures are written as, and that of normal maps, which show loss sooner.
            var jpeg: (colors: Int, normals: Int) { [(85, 95), (75, 92), (50, 85)][level] }

            public static var standard: TextureQuality { TextureQuality(level: 0) }
            public static var medium: TextureQuality { TextureQuality(level: 1) }
            public static var low: TextureQuality { TextureQuality(level: 2) }
        }
    }

    // MARK: Time

    /// The stage's `startTimeCode` through its `endTimeCode`, each 0 unless authored; setting authors both.
    public var timeCodeRange: ClosedRange<TimeCode> {
        get {
            let start = stageMetadata("startTimeCode")?.value(as: Double.self) ?? 0
            let end = stageMetadata("endTimeCode")?.value(as: Double.self) ?? 0
            return TimeCode(start)...TimeCode(max(start, end))
        }
        nonmutating set {
            data.changing {
                setStageMetadata("startTimeCode", USDValue(newValue.lowerBound.value ?? 0))
                setStageMetadata("endTimeCode", USDValue(newValue.upperBound.value ?? 0))
            }
        }
    }

    /// Time codes per second of real time: the stage's `timeCodesPerSecond`, else 24.
    public var timeCodesPerSecond: Double {
        get { stageMetadata("timeCodesPerSecond")?.value(as: Double.self) ?? 24 }
        nonmutating set { setStageMetadata("timeCodesPerSecond", USDValue(newValue)) }
    }

    /// A unitless point in time, used with time-varying values.
    public struct TimeCode: Hashable, Comparable, Sendable, ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral {
        /// The numeric value, or nil for the default time code.
        public let value: Double?
        /// Whether this is the limit of a value approaching from the left of a discontinuity.
        public let isPreTime: Bool

        public init(_ value: Double) { self.init(value: value, isPreTime: false) }
        public init(_ time: USDLayer.TimeCode) { self.init(value: time.value, isPreTime: false) }
        public init(preTime value: Double) { self.init(value: value, isPreTime: true) }
        public init(preTime time: USDLayer.TimeCode) { self.init(value: time.value, isPreTime: true) }
        public init(floatLiteral value: Double) { self.init(value) }
        public init(integerLiteral value: Int) { self.init(Double(value)) }

        private init(value: Double?, isPreTime: Bool) {
            self.value = value
            self.isPreTime = isPreTime
        }

        /// Requests the default (non-time-sampled) value.
        public static let `default` = TimeCode(value: nil, isPreTime: false)
        /// Requests the value at the earliest authored time sample.
        public static let earliest = TimeCode(value: -.greatestFiniteMagnitude, isPreTime: false)

        public static func < (lhs: TimeCode, rhs: TimeCode) -> Bool {
            switch (lhs.value, rhs.value) {
            case (nil, _): return rhs.value != nil
            case (_, nil): return false
            case let (a?, b?): return a < b || (a == b && lhs.isPreTime && !rhs.isPreTime)
            }
        }
    }
}


extension SdfLayerData {
    /// A new anonymous session layer for a stage, named for its root layer as OpenUSD names it:
    /// `<root layer's display name without its extension>-session.usda`.
    static func session(for root: SdfLayerData) -> SdfLayerData {
        let name = root.displayName
        let stem = name.lastIndex(of: ".").map { String(name[..<$0]) } ?? name
        return anonymous(displayName: stem + "-session.usda")
    }
}
