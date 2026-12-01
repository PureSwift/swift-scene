#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import SceneUSD

/// A layer in a layer stack, with how its times map to the stack's root layer's.
struct UsdStackLayer {
    let layer: SdfLayerData
    let offset: USDLayer.TimeOffset
}

/// How a path written in one namespace reads in the next one out, along the arcs that brought it in.
struct UsdPathMapping {
    let source: String
    let destination: String
    /// A path outside `source` doesn't map, as for the paths a referenced prim holds across layer stacks.
    let strict: Bool
}

/// One source of a prim's opinions: a prim path in a layer stack, with how its paths and times map to the stage's.
struct UsdSite {
    let stack: [UsdStackLayer]
    let path: String
    let mappings: [UsdPathMapping]
    let offset: USDLayer.TimeOffset
    /// The prim or variant specs at the path, strongest layer first, each with how its times map to the stage's.
    let specs: [UsdNode]

    init(stack: [UsdStackLayer], path: String, mappings: [UsdPathMapping], offset: USDLayer.TimeOffset) {
        self.stack = stack
        self.path = path
        self.mappings = mappings
        self.offset = offset
        specs = stack.compactMap { entry in
            guard let spec = entry.layer.specs[path], spec.type == .prim || spec.type == .variant else { return nil }
            return UsdNode(layer: entry.layer, path: path, offset: offset.after(entry.offset), mappings: mappings,
                           stackIdentifier: stack.first?.layer.identifier ?? "")
        }
    }

    var stackIdentifier: String { stack.first?.layer.identifier ?? "" }
    var key: String { stackIdentifier + "#" + path }

    func extended(_ child: String) -> UsdSite {
        UsdSite(stack: stack, path: USDLayer.Path(unchecked: path).appendingChild(USDToken(child)).text, mappings: mappings, offset: offset)
    }
}

/// A spec that holds opinions about a prim or its properties: the spec at `path` in `layer`.
struct UsdNode {
    let layer: SdfLayerData
    let path: String
    /// How the layer's times map to the stage's.
    let offset: USDLayer.TimeOffset
    let mappings: [UsdPathMapping]
    /// The root layer of the layer stack it's in.
    let stackIdentifier: String

    var spec: SdfLayerData.SpecData? { layer.specs[path] }
    func field(_ name: String) -> USDValue? { layer.specs[path]?.field(name) }

    /// A path authored in this node's layer, in the stage's namespace; nil when the arcs that brought the node in
    /// don't reach it.
    func mapToStage(_ authored: String) -> String? {
        var result = authored
        for mapping in mappings {
            if result == mapping.source || result.hasPrefix(mapping.source + "/") || result.hasPrefix(mapping.source + ".")
                || result.hasPrefix(mapping.source + "{") || result.hasPrefix(mapping.source + "[") {
                result = mapping.destination + result.dropFirst(mapping.source.count)
            } else if mapping.strict {
                return nil
            }
        }
        return result
    }
}

/// The opinions about one prim on a stage, strongest first, as OpenUSD's `PcpPrimIndex` orders them: the prim's
/// specs in the layer stack, then what it inherits, its selected variants, references and payloads, each followed by
/// what they bring in; classes inherited by referenced prims at the same path in the root layer stack, just after
/// the root's own inherits; and specializes, weakest of all.
struct UsdPrimIndex {
    let path: String
    let sites: [UsdSite]
    /// Every spec, strongest first.
    var nodes: [UsdNode] { sites.flatMap(\.specs) }
    /// The variant selections that composed it.
    let selections: [String: String]
    /// Whether it has payloads the stage hasn't loaded.
    let hasUnloadedPayload: Bool
    /// Whether any arc brought in opinions from elsewhere, as an instance's must.
    let hasArcs: Bool

    /// The strongest opinion of a field.
    func field(_ name: String) -> USDValue? {
        for node in nodes { if let value = node.field(name) { return value } }
        return nil
    }
}

/// Builds prim indexes over a stage's layers; caches nothing, so callers do.
struct UsdComposer {
    let rootStack: [UsdStackLayer]
    let rootIdentifier: String
    let loadsPayloads: Bool
    /// The layer stack of a layer an arc names, or nil when it can't be found or read.
    let stackFor: (String, SdfLayerData) -> [UsdStackLayer]?

    private static let maximumArcDepth = 64

    /// The index of a prim, given its parent's sites (the pseudo-root's children are seeded from the root stack).
    func index(path: String, seeds: [UsdSite]) -> UsdPrimIndex {
        var chosen: [String: String] = [:]
        var sites: [UsdSite] = []
        var unloaded = false
        var hasArcs = false
        // Selections can come from the sites a selection brings in, so settle them by repeating.
        for _ in 0..<8 {
            var hasVariantSets = false
            unloaded = false
            hasArcs = false
            sites = expand(seeds, selections: chosen, hasVariantSets: &hasVariantSets, unloaded: &unloaded, hasArcs: &hasArcs)
            let found = Self.selections(in: sites)
            if !hasVariantSets || found == chosen { break }
            chosen = found
        }
        return UsdPrimIndex(path: path, sites: sites, selections: chosen, hasUnloadedPayload: unloaded, hasArcs: hasArcs)
    }

    private func expand(_ seeds: [UsdSite], selections: [String: String], hasVariantSets: inout Bool, unloaded: inout Bool,
                        hasArcs: inout Bool) -> [UsdSite] {
        var state = Expansion(selections: selections)
        for seed in seeds { expand(seed, chain: [], state: &state) }
        hasVariantSets = state.hasVariantSets
        unloaded = state.unloaded
        hasArcs = state.hasArcs
        var result = state.result
        // Classes that referenced prims inherit are also opinions at the same path in the root layer stack, as
        // strong as the root's own inherits.
        var seen = Set(result.map(\.key))
        var impliedState = Expansion(selections: selections)
        for site in state.implied where seen.insert(site.key).inserted { expand(site, chain: [], state: &impliedState) }
        result.insert(contentsOf: impliedState.result, at: min(state.afterInherits ?? result.count, result.count))
        // Specializes are weakest of all.
        var specialized = state.specialized + impliedState.specialized
        seen = Set(result.map(\.key))
        var index = 0
        while index < specialized.count, index < Self.maximumArcDepth * 4 {
            let site = specialized[index]
            index += 1
            guard !seen.contains(site.key) else { continue }
            var more = Expansion(selections: selections)
            expand(site, chain: [], state: &more)
            for site in more.result where seen.insert(site.key).inserted { result.append(site) }
            specialized += more.specialized
        }
        return result
    }

    private struct Expansion {
        let selections: [String: String]
        var result: [UsdSite] = []
        var implied: [UsdSite] = []
        var specialized: [UsdSite] = []
        var afterInherits: Int?
        var hasVariantSets = false
        var unloaded = false
        var hasArcs = false
    }

    private func expand(_ site: UsdSite, chain: Set<String>, state: inout Expansion) {
        guard !site.specs.isEmpty else { return }
        state.result.append(site)
        let isRoot = site.stackIdentifier == rootIdentifier && site.mappings.allSatisfy { !$0.strict }
        // Inherited classes come next, in the same layer stack.
        for path in Self.composedPaths(site.specs, "inheritPaths") {
            let key = site.stackIdentifier + "#" + path
            guard !chain.contains(key), chain.count < Self.maximumArcDepth, path != site.path, !site.path.hasPrefix(path + "/") else { continue }
            state.hasArcs = true
            let target = UsdSite(stack: site.stack, path: path, mappings: [UsdPathMapping(source: path, destination: site.path, strict: false)] + site.mappings,
                                 offset: site.offset)
            expand(target, chain: chain.union([key]), state: &state)
            if !isRoot {
                state.implied.append(UsdSite(stack: rootStack, path: path,
                                             mappings: [UsdPathMapping(source: path, destination: site.path, strict: false)], offset: USDLayer.TimeOffset()))
            }
        }
        if state.afterInherits == nil { state.afterInherits = state.result.count }
        for path in Self.composedPaths(site.specs, "specializes") {
            state.hasArcs = true
            state.specialized.append(UsdSite(stack: site.stack, path: path,
                                             mappings: [UsdPathMapping(source: path, destination: site.path, strict: false)] + site.mappings,
                                             offset: site.offset))
        }
        // Variants are stronger than references.
        let setNames = Self.composedList(site.specs, "variantSetNames", String.self)
        if !setNames.isEmpty { state.hasVariantSets = true }
        for name in setNames {
            guard let selected = state.selections[name], !selected.isEmpty else { continue }
            let path = site.path + "{" + name + "=" + selected + "}"
            let variant = UsdSite(stack: site.stack, path: path,
                                  mappings: [UsdPathMapping(source: path, destination: site.path, strict: false)] + site.mappings, offset: site.offset)
            if !variant.specs.isEmpty { state.hasArcs = true }
            expand(variant, chain: chain, state: &state)
        }
        // References, then payloads, each with the layer that authored it.
        var arcs: [(asset: String?, prim: USDLayer.Path?, offset: USDLayer.TimeOffset, node: UsdNode)] = []
        for reference in Self.composedArcs(site.specs, "references", USDPrim.Reference.self) {
            arcs.append((reference.item.assetPath, reference.item.primPath, reference.item.layerOffset, reference.node))
        }
        let payloads = Self.composedArcs(site.specs, "payload", USDPrim.Payload.self)
        if !payloads.isEmpty && !loadsPayloads {
            state.unloaded = true
        } else {
            for payload in payloads { arcs.append((payload.item.assetPath, payload.item.primPath, payload.item.layerOffset, payload.node)) }
        }
        var done = Set<String>()
        for arc in arcs {
            guard let (targetStack, targetPath) = resolve(asset: arc.asset, prim: arc.prim, from: arc.node.layer, in: site.stack) else { continue }
            let targetIdentifier = targetStack.first?.layer.identifier ?? ""
            let key = targetIdentifier + "#" + targetPath
            let sameStack = targetIdentifier == site.stackIdentifier
            // An arc to the prim itself, an ancestor or a descendant would contain itself, which OpenUSD refuses.
            let containsItself = sameStack && (site.path == targetPath || site.path.hasPrefix(targetPath + "/") || site.path.hasPrefix(targetPath + "{")
                                               || targetPath.hasPrefix(site.path + "/"))
            guard !containsItself, !chain.contains(key), chain.count < Self.maximumArcDepth, done.insert(key).inserted else { continue }
            // An internal arc keeps the stack's offset; one into another layer applies its layer's and its own.
            let isInternal = arc.asset?.isEmpty ?? true
            let offset = isInternal ? site.offset.after(arc.offset) : arc.node.offset.after(arc.offset)
            let target = UsdSite(stack: targetStack, path: targetPath,
                                 mappings: [UsdPathMapping(source: targetPath, destination: site.path, strict: !sameStack)] + site.mappings,
                                 offset: offset)
            state.hasArcs = true
            expand(target, chain: chain.union([key]), state: &state)
        }
    }

    /// The layer stack and prim an arc targets: the asset's (or this stack, for an internal arc), at the prim path or
    /// the target layer's default prim.
    private func resolve(asset: String?, prim: USDLayer.Path?, from layer: SdfLayerData, in stack: [UsdStackLayer]) -> ([UsdStackLayer], String)? {
        let targetStack: [UsdStackLayer]
        if let asset, !asset.isEmpty {
            guard let found = stackFor(asset, layer) else { return nil }
            targetStack = found
        } else {
            targetStack = stack
        }
        if let prim, !prim.text.isEmpty { return (targetStack, prim.text) }
        for entry in targetStack {
            if let name = entry.layer.specs["/"]?.field("defaultPrim")?.value(as: USDToken.self), !name.isEmpty {
                return (targetStack, name.string.hasPrefix("/") ? name.string : "/" + name.string)
            }
        }
        return nil
    }

    // MARK: Composed fields

    /// The strongest selection authored for each variant set.
    static func selections(in sites: [UsdSite]) -> [String: String] {
        var result: [String: String] = [:]
        for site in sites {
            for node in site.specs {
                for (set, name) in node.field("variantSelection")?.variantSelectionValue ?? [:] where result[set] == nil { result[set] = name }
            }
        }
        return result
    }

    /// A list-op field composed across the specs: each, weakest first, applied to what the weaker ones made.
    static func composedList<T: USDLayer._ListOperationElement>(_ nodes: [UsdNode], _ field: String, _ type: T.Type) -> [T] {
        var result: [T] = []
        for node in nodes.reversed() {
            guard let operation = node.field(field)?.value(as: USDLayer.ListOperation<T>.self) else { continue }
            result = operation.applied(to: result)
        }
        return result
    }

    /// A path list composed across the specs, with relative paths made absolute at the spec's prim.
    static func composedPaths(_ nodes: [UsdNode], _ field: String) -> [String] {
        var result: [String] = []
        for node in nodes.reversed() {
            guard let operation = node.field(field)?.value(as: USDLayer.ListOperation<USDLayer.Path>.self) else { continue }
            result = operation.applied(to: result.map { USDLayer.Path(unchecked: $0) }).map {
                $0.isAbsolute ? $0.text : $0.absolute(at: USDLayer.Path(unchecked: node.path)).text
            }
        }
        return result
    }

    /// References or payloads composed across the specs, each with the spec whose layer anchors its asset path.
    static func composedArcs<T: USDLayer._ListOperationElement>(_ nodes: [UsdNode], _ field: String, _ type: T.Type) -> [(item: T, node: UsdNode)] {
        var result: [(item: T, node: UsdNode)] = []
        for node in nodes.reversed() {
            guard let operation = node.field(field)?.value(as: USDLayer.ListOperation<T>.self) else { continue }
            let items = operation.applied(to: result.map(\.item))
            result = items.map { item in
                if let existing = result.first(where: { $0.item == item }), !operation.has(item: item) { return existing }
                return (item, node)
            }
        }
        return result
    }
}

extension USDLayer.TimeOffset {
    /// `self` applied after `inner`: a time in `inner`'s layer, then in this one's.
    func after(_ inner: USDLayer.TimeOffset) -> USDLayer.TimeOffset {
        USDLayer.TimeOffset(offset: offset + scale * inner.offset, scale: scale * inner.scale)
    }

    func apply(_ time: Double) -> Double { offset + scale * time }
}
