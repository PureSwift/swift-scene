// Instancing, as OpenUSD's `Usd_InstanceCache` does it: instances whose own composition arcs bring in the same sites
// (and that select the same variants) share a prototype, `/__Prototype_N` at the stage's root, composed from those
// sites alone. Opinions the instance itself has on its descendants, or that its ancestors bring in, don't reach it.
// The prims below an instance are instance proxies: its prototype's prims, at the instance's paths.
//
// A prototype keeps its number while it has instances, through the stage's changes, and new prototypes take the
// numbers after the last one made, as OpenUSD's counter gives them. New prototypes are numbered as OpenUSD numbers
// them with `USD_ASSIGN_PROTOTYPES_DETERMINISTICALLY` set: the stage's instances first, ordered by the path of each
// prototype's first instance; then the instances in those prototypes, the same way, and so on. (By default OpenUSD
// numbers them in the order a hash table holds their keys, and as it recomposes after each change rather than when
// asked, so numbers follow the order edits made instances.)

/// The prototypes a stage's instances share.
struct UsdInstancing: Sendable {
    /// Each instance key's prototype's path.
    var prototypes: [String: String] = [:]
    /// Each prototype's source: the instance it's composed from.
    var sources: [String: UsdPrimEntry] = [:]
    /// The number of the last prototype made.
    var count = 0
}

extension UsdPrimEntry: @unchecked Sendable {}

extension UsdStageData {
    /// The stage's prototypes, found the first time they're asked for after a change.
    var instancing: UsdInstancing {
        if let cached = cachedInstancing { return cached }
        let last = lastInstancing
        var result = UsdInstancing()
        result.count = last.count
        var found: [UsdPrimEntry] = []
        // The instances on the stage: a prim is either one, or its children are looked through.
        func collect(_ entry: UsdPrimEntry, children: (UsdPrimEntry) -> [UsdPrimEntry]) {
            for child in children(entry) {
                if child.flags.isInstance { found.append(child) } else { collect(child, children: children) }
            }
        }
        if let root = prim("/") { collect(root) { self.children(of: $0) } }
        while !found.isEmpty {
            // Each new key's first instance, by path.
            var first: [String: UsdPrimEntry] = [:]
            for instance in found {
                let key = Self.instanceKey(instance)
                guard result.prototypes[key] == nil else { continue }
                if let known = first[key], !Self.precedes(instance.path, known.path) { continue }
                first[key] = instance
            }
            found = []
            for (key, source) in first.sorted(by: { Self.precedes($0.value.path, $1.value.path) }) {
                let path: String
                if let kept = last.prototypes[key] {
                    path = kept
                } else {
                    result.count += 1
                    path = "/__Prototype_\(result.count)"
                }
                result.prototypes[key] = path
                result.sources[path] = source
                // The instances in the prototype, composed here rather than read from the stage's cache.
                collect(Self.prototypeRoot(path, source: source)) { parent in
                    parent.childNames.compactMap { name in
                        self.entry(USDLayer.Path(unchecked: parent.path).appendingChild(USDToken(name)).text,
                                   seeds: parent.childSeeds.map { $0.extended(name) }, parent: parent)
                    }
                }
            }
        }
        cachedInstancing = result
        return result
    }

    /// The instance a prototype's root at `path` is composed from; nil when `path` isn't a prototype's.
    func prototypeSource(_ path: String) -> UsdPrimEntry? {
        guard path.hasPrefix("/__Prototype_"), !path.dropFirst().contains("/") else { return nil }
        return instancing.sources[path]
    }

    /// The path of an instance's prototype; nil for a prim that isn't an instance.
    func prototypePath(of entry: UsdPrimEntry) -> String? {
        guard entry.flags.isInstance else { return nil }
        return instancing.prototypes[Self.instanceKey(entry)]
    }

    /// Whether the stage path is in a prototype or below an instance, where neither OpenUSD nor Apple's USDKit
    /// authors.
    func isInstancingProxy(_ stagePath: String) -> Bool {
        if stagePath.hasPrefix("/__Prototype_") { return true }
        let path = USDLayer.Path(unchecked: stagePath).primPath
        return path.ancestors.contains { $0.kind == .prim && $0 != path && prim($0.text)?.flags.isInstance == true }
    }

    /// The prim at a prototype's root: untyped, without properties or metadata, at the stage's root, with the
    /// prototype's children composed from the source instance's sites, mapped to the prototype's namespace.
    static func prototypeRoot(_ path: String, source: UsdPrimEntry) -> UsdPrimEntry {
        let sites = source.instanceSites.map { site in
            UsdSite(stack: site.stack, path: site.path,
                    mappings: site.mappings + [UsdPathMapping(source: source.path, destination: path, strict: false)], offset: site.offset)
        }
        return UsdPrimEntry(path: path, index: UsdPrimIndex(path: path, sites: [], selections: [:], hasUnloadedPayload: false, hasArcs: false),
                            childSeeds: sites, childNames: source.instanceChildNames, parentFlags: nil, isPrototype: true)
    }

    /// What instances share a prototype by: the sites their own arcs bring in, with their time offsets, and the
    /// variants they select.
    static func instanceKey(_ instance: UsdPrimEntry) -> String {
        instance.instanceSites.map { "\($0.key)@\($0.offset.offset),\($0.offset.scale)" }.joined(separator: ";")
            + "|" + instance.index.selections.sorted { $0.key < $1.key }.map { $0.key + "=" + $0.value }.joined(separator: ",")
    }

    /// Whether one prim path sorts before another as `SdfPath`s do: name by name from the root, a prefix first.
    static func precedes(_ lhs: String, _ rhs: String) -> Bool {
        let left = lhs.split(separator: "/"), right = rhs.split(separator: "/")
        for (a, b) in zip(left, right) where a != b { return a.utf8.lexicographicallyPrecedes(b.utf8) }
        return left.count < right.count
    }
}
