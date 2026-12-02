#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import Synchronization

/// A stage's composed state: its layers, and the prims they compose into, found as they are asked for.
///
/// The root layer stack is the session layer and its sublayers, then the root layer and its sublayers, strongest
/// first. Layers that arcs name are opened through the layer registry: files by their path anchored at the layer
/// that names them, and layers inside a USDZ package by `package.usdz[path/in/package]`.
final class UsdStageData: @unchecked Sendable {
    let rootLayer: SdfLayerData
    let sessionLayer: SdfLayerData?
    let loadRule: USDStage.InitialLoadRule

    private struct State {
        /// The layers' versions (summed) the cached prims and stacks were composed at.
        var generation = -1
        var muted: Set<String> = []
        var editTarget: USDStage.EditTarget?
        var stacks: [String: [UsdStackLayer]] = [:]
        /// Every layer the stage has opened, kept open (the registry holds layers weakly) so composing again
        /// after an edit doesn't read them again.
        var opened: [String: SdfLayerData] = [:]
        var rootStack: [UsdStackLayer]?
        var prims: [String: UsdPrimEntry?] = [:]
        /// While change blocks record edits, on each thread running one: the prims composed before its first edit,
        /// and the layers' generation then.
        var snapshots: [UInt: (generation: Int, prims: [String: UsdPrimEntry?])] = [:]
        /// The specs each prim composed so far reads (its layer, and the spec path there), kept when edits drop the
        /// composed prims: which prims a change in a layer affects.
        var reads: [String: [(layer: ObjectIdentifier, path: String)]] = [:]
        /// The prototypes the stage's instances share, found when first asked for.
        var instancing: UsdInstancing?
        /// The prototypes last found, kept across changes so a prototype whose instances remain keeps its path.
        var lastInstancing = UsdInstancing()
    }
    private let state = Mutex(State())
    let notices = UsdStageObservers()

    init(rootLayer: SdfLayerData, sessionLayer: SdfLayerData?, loadRule: USDStage.InitialLoadRule) {
        self.rootLayer = rootLayer
        self.sessionLayer = sessionLayer
        self.loadRule = loadRule
    }

    /// Starts keeping the prims composed before an authoring call's first edit.
    func beginSnapshot() {
        refresh()
        let thread = SdfLayerData.thread
        state.withLock { $0.snapshots[thread] = ($0.generation, [:]) }
    }

    /// The prims composed before the call's first edit.
    func endSnapshot() -> [String: UsdPrimEntry?] {
        let thread = SdfLayerData.thread
        return state.withLock {
            guard let snapshot = $0.snapshots.removeValue(forKey: thread) else { return [:] }
            var result = snapshot.prims
            if $0.generation == snapshot.generation { for (path, entry) in $0.prims where result[path] == nil { result[path] = entry } }
            return result
        }
    }

    /// The prototypes the stage's instances share, as last found; dropped when a layer changes.
    var cachedInstancing: UsdInstancing? {
        get { refresh(); return state.withLock { $0.instancing } }
        set { state.withLock { $0.instancing = newValue; if let newValue { $0.lastInstancing = newValue } } }
    }

    /// The prototypes last found, whatever has changed since.
    var lastInstancing: UsdInstancing { state.withLock { $0.lastInstancing } }

    /// The specs each prim composed so far reads.
    var primReads: [String: [(layer: ObjectIdentifier, path: String)]] { state.withLock { $0.reads } }

    /// Where edits go; the root layer unless set.
    var editTarget: USDStage.EditTarget {
        get { state.withLock { $0.editTarget } ?? USDStage.EditTarget(data: rootLayer) }
        set { state.withLock { $0.editTarget = newValue } }
    }

    // MARK: Layers

    /// Drops what was composed when any layer changed since.
    /// The sum of its layers' versions: changes when any of them is edited.
    private var layersVersion: Int {
        var layers = state.withLock { Array($0.opened.values) }
        layers.append(rootLayer)
        if let sessionLayer { layers.append(sessionLayer) }
        var seen = Set<ObjectIdentifier>()
        return layers.reduce(0) { seen.insert(ObjectIdentifier($1)).inserted ? $0 &+ $1.version.load(ordering: .relaxed) : $0 }
    }

    private func refresh() {
        let current = layersVersion
        state.withLock {
            guard $0.generation != current else { return }
            for (thread, snapshot) in $0.snapshots where snapshot.generation == $0.generation {
                for (path, entry) in $0.prims where snapshot.prims[path] == nil { $0.snapshots[thread]!.prims[path] = entry }
            }
            $0.generation = current
            $0.stacks = [:]
            $0.rootStack = nil
            $0.prims = [:]
            $0.instancing = nil
        }
    }

    /// The session layer's stack, then the root layer's.
    var rootStack: [UsdStackLayer] {
        refresh()
        if let cached = state.withLock({ $0.rootStack }) { return cached }
        var stack: [UsdStackLayer] = []
        if let sessionLayer { stack += layerStack(sessionLayer, ancestors: []) }
        stack += layerStack(rootLayer, ancestors: [])
        state.withLock { $0.rootStack = stack }
        return stack
    }

    /// The layer and its sublayers, strongest first, each with its offset from the layer; muted layers left out.
    func layerStack(_ layer: SdfLayerData, ancestors: [String]) -> [UsdStackLayer] {
        if let cached = state.withLock({ $0.stacks[layer.identifier] }) { return cached }
        let muted = state.withLock { $0.muted }
        guard !muted.contains(layer.identifier), !ancestors.contains(layer.identifier), ancestors.count < 16 else { return [] }
        var result = [UsdStackLayer(layer: layer, offset: USDLayer.TimeOffset())]
        let paths = layer.specs["/"]?.field("subLayers")?.stringList ?? []
        let offsets = layer.specs["/"]?.field("subLayerOffsets")?.offsetList ?? []
        for (index, asset) in paths.enumerated() {
            guard let sublayer = Self.open(asset, anchoredAt: layer) else { continue }
            let offset = index < offsets.count ? offsets[index] : USDLayer.TimeOffset()
            result += layerStack(sublayer, ancestors: ancestors + [layer.identifier]).map {
                UsdStackLayer(layer: $0.layer, offset: offset.after($0.offset))
            }
        }
        state.withLock {
            $0.stacks[layer.identifier] = result
            for entry in result { $0.opened[entry.layer.identifier] = entry.layer }
        }
        return result
    }

    /// Every layer the stage uses so far: the root stack's, then those arcs brought in.
    var usedLayers: [SdfLayerData] {
        var seen = Set<String>()
        var result: [SdfLayerData] = []
        for entry in rootStack where seen.insert(entry.layer.identifier).inserted { result.append(entry.layer) }
        for stack in state.withLock({ Array($0.stacks.values) }) {
            for entry in stack where seen.insert(entry.layer.identifier).inserted { result.append(entry.layer) }
        }
        return result
    }

    /// Every layer the stage uses, once every prim (and every prim it inherits from or references) is composed.
    var allUsedLayers: [SdfLayerData] {
        _ = descendants(of: "/") { _ in true }
        return usedLayers
    }

    func setMuted(_ identifier: String, _ muted: Bool) {
        state.withLock {
            if muted { $0.muted.insert(identifier) } else { $0.muted.remove(identifier) }
            $0.stacks = [:]
            $0.rootStack = nil
            $0.prims = [:]
            $0.instancing = nil
        }
    }

    /// What the stage keeps, without composing: the layers it has opened, its composed prims, and its root layer
    /// stack if it has found it.
    var cachedState: (known: [SdfLayerData], prims: [String: UsdPrimEntry?], rootStack: [UsdStackLayer]?) {
        state.withLock { state in
            var known = [rootLayer] + (sessionLayer.map { [$0] } ?? [])
            for layer in state.opened.values where !known.contains(where: { $0 === layer }) { known.append(layer) }
            return (known, state.prims, state.rootStack)
        }
    }

    /// The layer the stage opened for `identifier`, or the one open now.
    func openedLayer(_ identifier: String) -> SdfLayerData? {
        state.withLock { $0.opened[identifier] } ?? SdfLayerData.find(identifier)
    }

    func isMuted(_ identifier: String) -> Bool { state.withLock { $0.muted.contains(identifier) } }

    /// Forgets every composed prim, to compose again from the layers as they are now.
    func invalidate() {
        state.withLock {
            $0.stacks = [:]
            $0.rootStack = nil
            $0.prims = [:]
            $0.instancing = nil
        }
    }

    /// The layer an asset path names, anchored at the layer that authors it; nil when it can't be read.
    static func open(_ asset: String, anchoredAt layer: SdfLayerData) -> SdfLayerData? {
        guard let identifier = anchor(asset, at: layer) else { return nil }
        if let open = SdfLayerData.find(identifier) { return open }
        if let open = identifier.firstIndex(of: "["), identifier.hasSuffix("]") {
            // A layer in a package.
            let package = String(identifier[..<open])
            let entry = String(identifier[identifier.index(after: open)..<identifier.index(before: identifier.endIndex)])
            return try? USDLayer.openPackageEntry(package: package, entry: entry, identifier: identifier)
        }
        return try? USDLayer.open(identifier).data
    }

    /// An asset path as the identifier of the layer it names: a file path made absolute at the authoring layer's
    /// directory (the working directory for an anonymous layer), or a path within the authoring layer's package.
    static func anchor(_ asset: String, at layer: SdfLayerData) -> String? {
        guard !asset.isEmpty else { return nil }
        // Within a package: the authoring layer is the package itself (its first layer), or an entry in it.
        var package: String?
        var directory: [Substring] = []
        if let path = layer.filePath {
            if let open = path.firstIndex(of: "["), path.hasSuffix("]") {
                package = String(path[..<open])
                directory = path[path.index(after: open)..<path.index(before: path.endIndex)].split(separator: "/").dropLast()
            } else if path.lowercased().hasSuffix(".usdz") {
                package = path
                if let first = USDLayer.packageFirstEntry(path) { directory = first.split(separator: "/").dropLast() }
            }
        }
        if let package, !asset.hasPrefix("/") {
            var components = directory
            for part in asset.split(separator: "/", omittingEmptySubsequences: true) {
                if part == "." { continue }
                if part == ".." { if components.isEmpty { return nil }; components.removeLast() } else { components.append(part) }
            }
            return package + "[" + components.joined(separator: "/") + "]"
        }
        if asset.hasPrefix("/") { return URL(fileURLWithPath: asset).standardizedFileURL.path }
        let base = layer.filePath.map { URL(fileURLWithPath: $0).deletingLastPathComponent() }
            ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        return base.appendingPathComponent(asset).standardizedFileURL.path
    }

    // MARK: Prims

    /// The composer for the stage's layers.
    var composer: UsdComposer {
        let root = rootStack
        return UsdComposer(rootStack: root, rootIdentifier: root.first?.layer.identifier ?? "", loadsPayloads: loadRule == .all) { [self] asset, layer in
            guard let target = Self.open(asset, anchoredAt: layer) else { return nil }
            let stack = layerStack(target, ancestors: [])
            return stack.isEmpty ? nil : stack
        }
    }

    /// The prim at an absolute prim path, composed with its ancestors; nil when there is none.
    func prim(_ path: String) -> UsdPrimEntry? {
        refresh()
        if let cached = state.withLock({ $0.prims[path] }) { return cached }
        let entry = compose(path)
        let reads = entry?.index.nodes.map { (layer: ObjectIdentifier($0.layer), path: $0.path) }
        state.withLock {
            $0.prims[path] = .some(entry)
            $0.reads[path] = reads
        }
        return entry
    }

    private func compose(_ path: String) -> UsdPrimEntry? {
        if path == "/" {
            let root = UsdSite(stack: rootStack, path: "/", mappings: [], offset: USDLayer.TimeOffset())
            var names: [String] = []
            for entry in rootStack.reversed() {
                for name in entry.layer.names(.absoluteRoot, "primChildren") where !names.contains(name.string) { names.append(name.string) }
            }
            return UsdPrimEntry(path: "/", index: UsdPrimIndex(path: "/", sites: [], selections: [:], hasUnloadedPayload: false, hasArcs: false),
                                childSeeds: [root], childNames: names, parentFlags: nil)
        }
        if let source = prototypeSource(path) { return Self.prototypeRoot(path, source: source) }
        let primPath = USDLayer.Path(unchecked: path)
        guard primPath.isAbsolute, primPath.kind == .prim, !path.contains("{"), let parentPath = primPath.parent,
              let parent = prim(parentPath.text) else { return nil }
        // An instance's children are instance proxies: its prototype's prims, composed from its own sites.
        let name = primPath.name.string
        let (names, seeds) = parent.flags.isInstance ? (parent.instanceChildNames, parent.instanceSites) : (parent.childNames, parent.childSeeds)
        guard names.contains(name) else { return nil }
        return entry(path, seeds: seeds.map { $0.extended(name) }, parent: parent)
    }

    /// The prim at `path` composed from `seeds` (its parent's sites, extended to it), as a child of `parent`; nil
    /// when no site has a spec for it.
    func entry(_ path: String, seeds: [UsdSite], parent: UsdPrimEntry) -> UsdPrimEntry? {
        let index = composer.index(path: path, seeds: seeds)
        guard !index.sites.isEmpty else { return nil }
        let flags = UsdPrimFlags(index: index, parent: parent.flags)
        // What an instance shares with others of its prototype: the sites its own arcs bring in, not those its
        // ancestors' do, as `PcpInstanceKey` collects instanceable nodes.
        let inherited = Set(seeds.map(\.key))
        return UsdPrimEntry(path: path, index: index, childSeeds: index.sites, childNames: Self.childNames(index.nodes, flags: flags, index: index),
                            parentFlags: parent.flags, instanceSites: flags.isInstance ? index.sites.filter { !inherited.contains($0.key) } : [],
                            isInstanceProxy: parent.flags.isInstance || parent.isInstanceProxy)
    }

    /// The prims under the prim at `path`, as `UsdPrimRange` visits them: depth first, a prim before its children,
    /// skipping the subtree of each prim the predicate rejects.
    func descendants(of path: String, where predicate: (UsdPrimEntry) -> Bool) -> [String] {
        var result: [String] = []
        func visit(_ entry: UsdPrimEntry) {
            for child in children(of: entry) where predicate(child) {
                result.append(child.path)
                visit(child)
            }
        }
        if let entry = prim(path) { visit(entry) }
        return result
    }

    /// A prim's children: none for an instance, but an instance proxy's are its prototype's, as proxies.
    func children(of entry: UsdPrimEntry) -> [UsdPrimEntry] {
        let names = entry.isInstanceProxy && entry.flags.isInstance ? entry.instanceChildNames : entry.childNames
        return names.compactMap { prim(USDLayer.Path(unchecked: entry.path).appendingChild(USDToken($0)).text) }
    }
}

/// A composed prim: its index, the sites its children extend, and its flags.
struct UsdPrimEntry {
    let path: String
    let index: UsdPrimIndex
    let childSeeds: [UsdSite]
    let childNames: [String]
    let flags: UsdPrimFlags
    /// For an instance, the sites its prototype composes from: those its own arcs bring in.
    let instanceSites: [UsdSite]
    /// Whether the prim is below an instance: one of its prototype's prims, at the instance's path.
    let isInstanceProxy: Bool
    /// Whether the prim is a prototype's root, `/__Prototype_N`.
    let isPrototype: Bool

    init(path: String, index: UsdPrimIndex, childSeeds: [UsdSite], childNames: [String], parentFlags: UsdPrimFlags?,
         instanceSites: [UsdSite] = [], isInstanceProxy: Bool = false, isPrototype: Bool = false) {
        self.path = path
        self.index = index
        self.childSeeds = childSeeds
        self.childNames = childNames
        flags = parentFlags == nil ? .pseudoRoot : UsdPrimFlags(index: index, parent: parentFlags!)
        self.instanceSites = instanceSites
        self.isInstanceProxy = isInstanceProxy
        self.isPrototype = isPrototype
    }

    /// For an instance, its prototype's children's names.
    var instanceChildNames: [String] { UsdStageData.names(instanceSites.flatMap(\.specs)) }
}

/// What `UsdPrim`'s flags say of a prim, from its opinions and its parent's flags.
struct UsdPrimFlags {
    var specifier: USDPrim.Specifier
    var isDefined: Bool
    var isAbstract: Bool
    var isActive: Bool
    var isLoaded: Bool
    var isModel: Bool
    var isGroup: Bool
    var isComponent: Bool
    var isInstance: Bool
    var kind: String

    static let pseudoRoot = UsdPrimFlags(specifier: .def, isDefined: true, isAbstract: false, isActive: true, isLoaded: true,
                                         isModel: true, isGroup: true, isComponent: false, isInstance: false, kind: "")

    init(specifier: USDPrim.Specifier, isDefined: Bool, isAbstract: Bool, isActive: Bool, isLoaded: Bool, isModel: Bool,
         isGroup: Bool, isComponent: Bool, isInstance: Bool, kind: String) {
        self.specifier = specifier
        self.isDefined = isDefined
        self.isAbstract = isAbstract
        self.isActive = isActive
        self.isLoaded = isLoaded
        self.isModel = isModel
        self.isGroup = isGroup
        self.isComponent = isComponent
        self.isInstance = isInstance
        self.kind = kind
    }

    init(index: UsdPrimIndex, parent: UsdPrimFlags) {
        // The strongest specifier that isn't `over`, as a `def` or `class` defines the prim whatever overrides it.
        var specifier = USDPrim.Specifier.over
        for node in index.nodes {
            if let authored = node.field("specifier")?.value(as: USDPrim.Specifier.self), authored != .over { specifier = authored; break }
        }
        self.specifier = specifier
        isDefined = specifier != .over && parent.isDefined
        isAbstract = specifier == .class || parent.isAbstract
        isActive = (index.field("active")?.value(as: Bool.self) ?? true) && parent.isActive
        isLoaded = isActive && !index.hasUnloadedPayload && parent.isLoaded
        kind = index.field("kind")?.value(as: USDToken.self)?.string ?? ""
        // The model hierarchy: models whose parents are groups, from the pseudo-root down.
        isModel = parent.isGroup && ["model", "group", "assembly", "component"].contains(kind)
        isGroup = isModel && (kind == "group" || kind == "assembly")
        isComponent = isModel && kind == "component"
        isInstance = isActive && (index.field("instanceable")?.value(as: Bool.self) ?? false) && index.hasArcs
    }

    var hasDefiningSpecifier: Bool { specifier != .over }
}
