import SceneFormats

/// Composes layers into a stage: sublayers, inherits, variants, references, payloads and specializes (LIVRPS), with
/// overrides and defs, instancing, layer offsets and value clips.
///
/// Each prim's opinions come from an ordered list of sites, strongest first: the prim's specs in the layer
/// stack, then the classes it inherits, then for each site the variants it selects, then the prims it references,
/// then its payloads, each followed by what they in turn bring in. A class a referenced prim inherits is also
/// looked for at the same path in the root layer stack, as an implied inherit, just after the root's own inherits.
/// Specialized prims are weakest of all. Child prims are found by extending every site of their parent; an
/// instanceable prim's children take only the opinions its arcs bring, not the ones authored over it.
///
/// Time samples are retimed by the layer offsets of the sublayers and references that bring them in. Value clips
/// (`clips` metadata on a prim or an ancestor) become time samples of the attributes the stage declares: each
/// active clip's samples, mapped from clip time to stage time through `times`, a sample at each `times` entry, and
/// one at the start of each clip but the first, from that clip; as in OpenUSD, values interpolate across a switch.
///
/// Stronger opinions win per field. Children are merged by name, properties by name with their metadata merged
/// key by key, and API schema lists are united. Reference and payload lists authored by several specs are
/// united, strongest first; a plain (explicit) list does not hide weaker ones. Connection and relationship
/// lists that edit a weaker opinion (`prepend`, `append`, `add`, `delete`) apply to it. Paths in referenced content
/// are mapped into the referencing prim's namespace; a target outside the referenced prim is dropped, as OpenUSD
/// drops it, unless the reference is internal (to the same layer stack), where it stays as authored. Payloads are always loaded, and abstract (`class`) prims are left out of the
/// stage.
final class USDComposer {
    /// Loads the bytes of a layer by its package-relative identifier, throwing when there is none.
    typealias Loader = (String) throws -> [UInt8]

    private final class Layer {
        let identifier: String
        let data: USDLayer
        let prims: [String: USDPrim]

        init(identifier: String, data: USDLayer) {
            self.identifier = identifier
            self.data = data
            var index: [String: USDPrim] = [:]
            var pending = data.rootPrims
            while let prim = pending.popLast() {
                index[prim.path] = prim
                pending.append(contentsOf: prim.children)
                for set in prim.variantSets { pending.append(contentsOf: set.variants.map(\.content)) }
            }
            prims = index
        }

        /// The directory of the layer's identifier, as path components.
        var directory: [String] { identifier.split(separator: "/").dropLast().map(String.init) }
    }

    private static let maximumLayers = 256
    private static let maximumArcDepth = 64
    private static let maximumPrims = 2_000_000

    private let loader: Loader?
    private let rootIdentifier: String
    private var layers: [String: Layer] = [:]
    /// A layer in a layer stack, with how its times map to the stack's root layer's.
    private struct StackLayer {
        let layer: Layer
        let offset: USDTimeOffset
    }
    private var stacks: [String: [StackLayer]] = [:]
    private var composedPrims = 0

    /// The root layer is `identifier` within its package, or "" when it has no name of its own.
    init(root: USDLayer, identifier: String = "", loader: Loader? = nil) {
        self.loader = loader
        rootIdentifier = identifier
        layers[identifier] = Layer(identifier: identifier, data: root)
    }

    func compose() throws(SceneFormatError) -> (metadata: [String: USDValue], rootPrims: [USDPrim]) {
        let root = try layerStack(rootIdentifier, ancestors: [])
        rootStack = root
        var metadata: [String: USDValue] = [:]
        for entry in root {
            for (key, value) in entry.layer.data.metadata where !["subLayers", "subLayerOffsets"].contains(key) && metadata[key] == nil {
                metadata[key] = value
            }
        }
        var names: [String] = []
        var seen = Set<String>()
        for entry in root {
            for prim in entry.layer.data.rootPrims where seen.insert(prim.name).inserted { names.append(prim.name) }
        }
        var prims: [USDPrim] = []
        for name in names {
            let seed = Site(stack: root, path: "/" + name, mappings: [], offset: USDTimeOffset())
            if let prim = try compose("/" + name, seeds: [seed], depth: 0, clips: nil), let concrete = Self.concrete(prim) { prims.append(concrete) }
        }
        return (metadata, prims)
    }

    // MARK: Layers

    private func layer(_ identifier: String) throws(SceneFormatError) -> Layer {
        if let layer = layers[identifier] { return layer }
        guard let loader else {
            throw .unsupported("USD layer \(identifier) cannot be loaded without a resource loader")
        }
        // OpenUSD reads MaterialX documents through a file-format plugin; here they are empty layers, so their
        // materials are missing and what binds them gets the default material.
        if identifier.lowercased().hasSuffix(".mtlx") {
            let empty = Layer(identifier: identifier, data: try USDLayer(usda: Array("#usda 1.0\n".utf8)))
            layers[identifier] = empty
            return empty
        }
        guard layers.count < Self.maximumLayers else { throw .unsupported("USD composition loads over \(Self.maximumLayers) layers") }
        let bytes: [UInt8]
        do { bytes = try loader(identifier) } catch let error as SceneFormatError { throw error } catch {
            throw .malformed("Cannot load USD layer \(identifier): \(error)", offset: nil)
        }
        let loaded = Layer(identifier: identifier, data: try USDLayer(bytes: bytes))
        layers[identifier] = loaded
        return loaded
    }

    /// The layer and its sublayers, strongest first, each with its offset from the stack's root.
    private func layerStack(_ identifier: String, ancestors: [String]) throws(SceneFormatError) -> [StackLayer] {
        if let cached = stacks[identifier] { return cached }
        guard !ancestors.contains(identifier), ancestors.count < 16 else {
            throw .malformed("USD sublayer cycle or nesting too deep at \(identifier)", offset: nil)
        }
        let top = try layer(identifier)
        var result = [StackLayer(layer: top, offset: USDTimeOffset())]
        if let value = top.data.metadata["subLayers"] {
            guard case .array(let list) = value else { throw .malformed("Invalid USD subLayers", offset: nil) }
            var offsets: [USDTimeOffset] = []
            if case .array(let authored)? = top.data.metadata["subLayerOffsets"] {
                for entry in authored {
                    guard case .tuple(let parts) = entry, parts.count == 2, case .number(let start) = parts[0],
                          case .number(let scale) = parts[1], let a = Double(start), let b = Double(scale) else {
                        throw .malformed("Invalid USD subLayerOffsets", offset: nil)
                    }
                    offsets.append(USDTimeOffset(offset: a, scale: b))
                }
            }
            for (index, item) in list.enumerated() {
                guard case .asset(let asset) = item else { throw .malformed("Invalid USD sublayer path", offset: nil) }
                let target = try Self.anchor(asset, relativeTo: top.identifier)
                let offset = offsets.indices.contains(index) ? offsets[index] : USDTimeOffset()
                result += try layerStack(target, ancestors: ancestors + [identifier]).map {
                    StackLayer(layer: $0.layer, offset: offset.after($0.offset))
                }
            }
        }
        stacks[identifier] = result
        return result
    }

    /// An asset path made relative to the layer that authors it, as a path from the package root.
    static func anchor(_ asset: String, relativeTo layer: String) throws(SceneFormatError) -> String {
        guard !asset.isEmpty, !asset.hasPrefix("/"), !asset.contains(":"), !asset.contains("\\"),
              !asset.contains("["), !asset.contains("]") else {
            throw .unsupported("USD layer asset path must be relative to its layer: \(asset)")
        }
        var components = layer.split(separator: "/").dropLast().map(String.init)
        for component in asset.split(separator: "/", omittingEmptySubsequences: false) {
            if component == "." { continue }
            if component == ".." {
                // Above the root layer's directory, the path keeps its `..`: the loader decides what it reaches,
                // and a package has nothing there.
                if let last = components.last, last != ".." { components.removeLast() } else { components.append("..") }
            } else {
                guard !component.isEmpty else { throw .malformed("Empty USD asset path component: \(asset)", offset: nil) }
                components.append(String(component))
            }
        }
        return components.joined(separator: "/")
    }

    /// `target` (from the package root) written relative to the root layer's directory.
    private func relativeToRoot(_ target: String) -> String {
        let base = Array(rootIdentifier.split(separator: "/").dropLast().map(String.init))
        let parts = target.split(separator: "/").map(String.init)
        var shared = 0
        while shared < base.count, shared < parts.count - 1, base[shared] == parts[shared] { shared += 1 }
        let up = Array(repeating: "..", count: base.count - shared)
        return (up.isEmpty ? ["."] : up).joined(separator: "/") + "/" + parts[shared...].joined(separator: "/")
    }

    // MARK: Sites

    /// How a path written in one namespace reads in the next one out, along the arcs that brought it in.
    private struct Mapping {
        let source: String
        let destination: String
        /// A path outside `source` is an error, as for the paths in a referenced prim. Paths in a variant's
        /// content are usually written without the variant selection, so they are left as they are.
        let strict: Bool
    }

    /// One source of a prim's opinions: a prim path in a layer stack, with how its paths map outward.
    private struct Site {
        let stack: [StackLayer]
        let path: String
        let mappings: [Mapping]
        /// How the stack's times map to the stage's.
        let offset: USDTimeOffset
        /// The specs at the path, strongest layer first, each with how its times map to the stage's.
        let specs: [(layer: Layer, prim: USDPrim, offset: USDTimeOffset)]

        init(stack: [StackLayer], path: String, mappings: [Mapping], offset: USDTimeOffset) {
            self.stack = stack
            self.path = path
            self.mappings = mappings
            self.offset = offset
            specs = stack.compactMap { entry in entry.layer.prims[path].map { (entry.layer, $0, offset.after(entry.offset)) } }
        }

        var stackIdentifier: String { stack.first?.layer.identifier ?? "" }

        func extended(_ child: String) -> Site {
            Site(stack: stack, path: path + "/" + child, mappings: mappings, offset: offset)
        }
    }
    private var rootStack: [StackLayer] = []

    private static let maximumDepth = 128

    /// The sites a prim draws on, from the sites it is seeded with, given the variants selected.
    private func expand(_ seeds: [Site], selections: [String: String],
                        hasVariantSets: inout Bool) throws(SceneFormatError) -> [Site] {
        var result: [Site] = []
        var implied: [Site] = []
        var specialized: [Site] = []
        var insertion: Int?
        for seed in seeds {
            try expand(seed, selections: selections, chain: [], into: &result, implied: &implied, specialized: &specialized,
                       afterInherits: &insertion, hasVariantSets: &hasVariantSets)
        }
        // Classes that referenced prims inherit are also opinions at the same path in the root layer stack,
        // as strong as the root's own inherits.
        var impliedSites: [Site] = []
        var seen = Set(result.map { $0.stackIdentifier + "#" + $0.path })
        for site in implied where seen.insert(site.stackIdentifier + "#" + site.path).inserted {
            var discard: [Site] = [], again: [Site] = [], ignored: Int?
            try expand(site, selections: selections, chain: [], into: &impliedSites, implied: &discard, specialized: &again,
                       afterInherits: &ignored, hasVariantSets: &hasVariantSets)
            specialized += again
        }
        result.insert(contentsOf: impliedSites, at: min(insertion ?? result.count, result.count))
        // Specializes are weakest of all.
        seen = Set(result.map { $0.stackIdentifier + "#" + $0.path })
        var index = 0
        while index < specialized.count, index < Self.maximumArcDepth * 4 {
            let site = specialized[index]
            index += 1
            guard !seen.contains(site.stackIdentifier + "#" + site.path) else { continue }
            var more: [Site] = [], discard: [Site] = [], ignored: Int?
            var expanded: [Site] = []
            try expand(site, selections: selections, chain: [], into: &expanded, implied: &discard, specialized: &more,
                       afterInherits: &ignored, hasVariantSets: &hasVariantSets)
            for site in expanded where seen.insert(site.stackIdentifier + "#" + site.path).inserted { result.append(site) }
            specialized += more
        }
        return result
    }

    private func expand(_ site: Site, selections: [String: String], chain: Set<String>, into result: inout [Site],
                        implied: inout [Site], specialized: inout [Site], afterInherits: inout Int?,
                        hasVariantSets: inout Bool) throws(SceneFormatError) {
        guard !site.specs.isEmpty else { return }
        result.append(site)
        // Inherited classes come next, in the same layer stack.
        var classes: [String] = []
        for (_, spec, _) in site.specs { for path in spec.inherits where !classes.contains(path) { classes.append(path) } }
        let isRoot = site.stackIdentifier == rootIdentifier && site.mappings.allSatisfy { !$0.strict }
        for path in classes {
            let key = site.stackIdentifier + "#" + path
            guard !chain.contains(key), chain.count < Self.maximumArcDepth, path != site.path,
                  !site.path.hasPrefix(path + "/") else {
                throw .malformed("USD inherit cycle at \(site.path)", offset: nil)
            }
            let target = Site(stack: site.stack, path: path, mappings: [Mapping(source: path, destination: site.path, strict: false)] + site.mappings,
                              offset: site.offset)
            try expand(target, selections: selections, chain: chain.union([key]), into: &result, implied: &implied,
                       specialized: &specialized, afterInherits: &afterInherits, hasVariantSets: &hasVariantSets)
            if !isRoot, !rootStack.isEmpty {
                implied.append(Site(stack: rootStack, path: path, mappings: [Mapping(source: path, destination: site.path, strict: false)],
                                    offset: USDTimeOffset()))
            }
        }
        if afterInherits == nil { afterInherits = result.count }
        for (_, spec, _) in site.specs {
            for path in spec.specializes {
                specialized.append(Site(stack: site.stack, path: path,
                                        mappings: [Mapping(source: path, destination: site.path, strict: false)] + site.mappings,
                                        offset: site.offset))
            }
        }
        // Variants are stronger than references.
        var setNames: [String] = []
        for (_, spec, _) in site.specs {
            for set in spec.variantSets where !setNames.contains(set.name) { setNames.append(set.name) }
        }
        if !setNames.isEmpty { hasVariantSets = true }
        for name in setNames {
            guard let selected = selections[name] else { continue }
            let path = site.path + "{" + name + "=" + selected + "}"
            let variant = Site(stack: site.stack, path: path, mappings: [Mapping(source: path, destination: site.path, strict: false)] + site.mappings,
                               offset: site.offset)
            try expand(variant, selections: selections, chain: chain, into: &result, implied: &implied, specialized: &specialized,
                       afterInherits: &afterInherits, hasVariantSets: &hasVariantSets)
        }
        var arcs: [(arc: USDReference, layer: Layer, offset: USDTimeOffset)] = []
        for (layer, spec, offset) in site.specs { arcs += spec.references.map { ($0, layer, offset) } }
        for (layer, spec, offset) in site.specs { arcs += spec.payloads.map { ($0, layer, offset) } }
        var done = Set<String>()
        for (arc, layer, layerOffset) in arcs {
            let (targetStack, targetPath) = try resolve(arc, from: layer, in: site.stack)
            let key = (targetStack.first?.layer.identifier ?? "") + "#" + targetPath
            let sameStack = (targetStack.first?.layer.identifier ?? "") == site.stackIdentifier
            // A reference to the prim itself or to an ancestor would contain itself.
            let containsItself = sameStack && (site.path == targetPath || site.path.hasPrefix(targetPath + "/") || site.path.hasPrefix(targetPath + "{"))
            guard !containsItself, !chain.contains(key), chain.count < Self.maximumArcDepth else {
                throw .malformed("USD reference cycle or nesting too deep at \(site.path)", offset: nil)
            }
            guard done.insert(key).inserted else { continue }
            // An internal reference keeps the stack's offset; one into another layer applies the arc's own.
            let offset = arc.assetPath.isEmpty ? site.offset.after(arc.timeOffset) : layerOffset.after(arc.timeOffset)
            // Within one layer stack, a target outside the referenced prim stays as it is; across stacks it is
            // dropped, as OpenUSD composes them.
            let target = Site(stack: targetStack, path: targetPath,
                              mappings: [Mapping(source: targetPath, destination: site.path, strict: !sameStack)] + site.mappings,
                              offset: offset)
            guard !target.specs.isEmpty else {
                throw .malformed("USD reference to missing prim \(targetPath) in \(target.stackIdentifier)", offset: nil)
            }
            try expand(target, selections: selections, chain: chain.union([key]), into: &result, implied: &implied,
                       specialized: &specialized, afterInherits: &afterInherits, hasVariantSets: &hasVariantSets)
        }
    }

    /// The strongest selection authored for each variant set by the sites' specs.
    private func selections(in sites: [Site]) -> [String: String] {
        var result: [String: String] = [:]
        for site in sites {
            for (_, spec, _) in site.specs {
                guard case .dictionary(let entries)? = spec.metadata["variants"] else { continue }
                for (set, entry) in entries where result[set] == nil {
                    if case .string(let name) = entry.value, !name.isEmpty { result[set] = name }
                }
            }
        }
        return result
    }

    // MARK: Prims

    private func compose(_ path: String, seeds: [Site], depth: Int, clips: Clips?) throws(SceneFormatError) -> USDPrim? {
        guard depth <= Self.maximumDepth else { throw .malformed("USD hierarchy or reference nesting too deep at \(path)", offset: nil) }
        // Selections can come from the sites a selection brings in, so settle them by repeating.
        var chosen: [String: String] = [:]
        var sites: [Site] = []
        var settled = false
        for _ in 0..<8 {
            var hasVariantSets = false
            sites = try expand(seeds, selections: chosen, hasVariantSets: &hasVariantSets)
            let found = selections(in: sites)
            if !hasVariantSets || found == chosen { settled = true; break }
            chosen = found
        }
        guard settled else { throw .malformed("USD variant selections do not settle at \(path)", offset: nil) }
        guard !sites.isEmpty else { return nil }
        composedPrims += 1
        guard composedPrims <= Self.maximumPrims else { throw .unsupported("USD composition exceeds \(Self.maximumPrims) prims") }

        let name = path.split(separator: "/").last.map(String.init) ?? ""
        var result: USDPrim?
        var childNames: [String] = []
        var seenChildren = Set<String>()
        for site in sites {
            for (layer, spec, offset) in site.specs {
                let local = Self.retimed(try Self.mapped(try reanchored(spec, from: layer), through: site.mappings, name: name, path: path),
                                         by: offset)
                if let stronger = result { result = try Self.merge(strong: stronger, weak: local) } else { result = local }
                for child in spec.children where seenChildren.insert(child.name).inserted { childNames.append(child.name) }
            }
        }
        guard var composed = result else { return nil }
        // Clips authored here apply here and below, the clip's prim standing for this one.
        var activeClips = clips
        if case .dictionary? = composed.metadata["clips"] { activeClips = try self.clips(composed) }
        if let activeClips { composed = try applying(activeClips, to: composed) }
        // An instance's descendants take only what its arcs bring, not opinions authored over it.
        let instanceable = composed.metadata["instanceable"] == .boolean(true)
        let childSites = instanceable ? sites.filter { site in !seeds.contains { $0.stackIdentifier == site.stackIdentifier && $0.path == site.path } } : sites
        var children: [USDPrim] = []
        for childName in childNames {
            let childSeeds = childSites.map { $0.extended(childName) }
            if let child = try compose(path == "/" ? "/" + childName : path + "/" + childName, seeds: childSeeds, depth: depth + 1,
                                       clips: activeClips) {
                children.append(child)
            }
        }
        composed = USDPrim(name: composed.name, path: composed.path, typeName: composed.typeName,
                           metadata: composed.metadata.filter { $0.key != "variants" && $0.key != "variantSets" && $0.key != "clips" },
                           properties: composed.properties, children: children, specifier: composed.specifier)
        return composed
    }

    private func resolve(_ arc: USDReference, from layer: Layer, in stack: [StackLayer]) throws(SceneFormatError) -> ([StackLayer], String) {
        let targetStack: [StackLayer]
        if arc.assetPath.isEmpty {
            targetStack = stack
        } else {
            targetStack = try layerStack(try Self.anchor(arc.assetPath, relativeTo: layer.identifier), ancestors: [])
        }
        if let primPath = arc.primPath {
            guard primPath.hasPrefix("/"), !primPath.contains("."), !primPath.contains("{") else {
                throw .unsupported("USD reference prim path \(primPath)")
            }
            return (targetStack, primPath)
        }
        for target in targetStack {
            if case .string(let name)? = target.layer.data.metadata["defaultPrim"], USDALexer.isIdentifier(name) {
                return (targetStack, "/" + name)
            }
        }
        throw .malformed("USD reference without a prim path to a layer without a defaultPrim", offset: nil)
    }

    // MARK: Time

    /// The spec with its time samples moved by `offset` into the stage's time.
    private static func retimed(_ prim: USDPrim, by offset: USDTimeOffset) -> USDPrim {
        guard !offset.isIdentity, prim.properties.contains(where: { !$0.timeSamples.isEmpty }) else { return prim }
        let properties = prim.properties.map { property -> USDProperty in
            guard !property.timeSamples.isEmpty else { return property }
            var copy = property
            copy.timeSamples = property.timeSamples
                .map { USDTimeSample(time: offset.apply($0.time), value: $0.value) }
                .sorted { $0.time < $1.time }
            return copy
        }
        var result = USDPrim(name: prim.name, path: prim.path, typeName: prim.typeName, metadata: prim.metadata,
                             properties: properties, children: [], specifier: prim.specifier)
        result.references = prim.references
        result.payloads = prim.payloads
        result.inherits = prim.inherits
        result.specializes = prim.specializes
        result.variantSets = prim.variantSets
        return result
    }

    // MARK: Value clips

    /// A prim's value clips: which clip layer is active when, and how stage time maps to clip time.
    private struct Clips {
        /// The prim that authored them; its descendants' clip prims are found below `primPath`.
        var anchor: String
        var primPath: String
        var layers: [Layer]
        var active: [(time: Double, clip: Int)]
        var times: [(stage: Double, clip: Double)]

        func clipPath(for path: String) -> String { primPath + path.dropFirst(anchor.count) }

        /// The clip time at stage time `t`: linear between the `times` entries, held beyond them.
        func clipTime(_ t: Double) -> Double {
            guard let first = times.first, let last = times.last else { return t }
            if t <= first.stage { return first.clip }
            if t >= last.stage { return last.clip }
            for (a, b) in zip(times, times.dropFirst()) where a.stage <= t && t <= b.stage {
                return b.stage == a.stage ? b.clip : a.clip + (t - a.stage) * (b.clip - a.clip) / (b.stage - a.stage)
            }
            return last.clip
        }

        /// The stage times at which the clip time is `c`, within `range`.
        func stageTimes(for c: Double, in range: Range<Double>) -> [Double] {
            guard !times.isEmpty else { return range.contains(c) ? [c] : [] }
            var result: [Double] = []
            for (a, b) in zip(times, times.dropFirst()) where b.stage > a.stage && b.clip != a.clip {
                let fraction = (c - a.clip) / (b.clip - a.clip)
                if fraction >= 0, fraction <= 1 {
                    let t = a.stage + fraction * (b.stage - a.stage)
                    if range.contains(t) { result.append(t) }
                }
            }
            return result
        }
    }

    private func clips(_ prim: USDPrim) throws(SceneFormatError) -> Clips {
        guard case .dictionary(let sets)? = prim.metadata["clips"], sets.count == 1, let set = sets.first,
              case .dictionary(let entries) = set.value.value else {
            throw .unsupported("USD clips other than one clip set at \(prim.path)")
        }
        for key in entries.keys where !["assetPaths", "primPath", "active", "times", "manifestAssetPath"].contains(key) {
            throw .unsupported("USD clip field \(key) at \(prim.path)")
        }
        guard case .array(let assets)? = entries["assetPaths"]?.value, case .string(let primPath)? = entries["primPath"]?.value,
              case .array(let active)? = entries["active"]?.value, !assets.isEmpty, !active.isEmpty else {
            throw .malformed("USD clips at \(prim.path) need assetPaths, primPath and active", offset: nil)
        }
        func pairs(_ list: [USDValue]) throws(SceneFormatError) -> [(Double, Double)] {
            var result: [(Double, Double)] = []
            for entry in list {
                guard case .tuple(let parts) = entry, parts.count == 2, case .number(let a) = parts[0], case .number(let b) = parts[1],
                      let x = Double(a), let y = Double(b) else { throw .malformed("Invalid USD clip times at \(prim.path)", offset: nil) }
                result.append((x, y))
            }
            return result.sorted { $0.0 < $1.0 }
        }
        var layers: [Layer] = []
        for asset in assets {
            guard case .asset(let path) = asset else { throw .malformed("Invalid USD clip asset at \(prim.path)", offset: nil) }
            layers.append(try layer(try Self.anchor(path, relativeTo: rootIdentifier)))
        }
        let activeClips = try pairs(active).map { (time: $0.0, clip: Int($0.1)) }
        guard activeClips.allSatisfy({ layers.indices.contains($0.clip) }) else {
            throw .malformed("USD clip index out of range at \(prim.path)", offset: nil)
        }
        var times: [(stage: Double, clip: Double)] = []
        if case .array(let list)? = entries["times"]?.value { times = try pairs(list).map { (stage: $0.0, clip: $0.1) } }
        return Clips(anchor: prim.path, primPath: primPath, layers: layers, active: activeClips, times: times)
    }

    /// The prim with its attributes' values over time taken from the clips, where the prim authors no samples.
    private func applying(_ clips: Clips, to prim: USDPrim) throws(SceneFormatError) -> USDPrim {
        let clipPath = clips.clipPath(for: prim.path)
        var names: [String] = []
        for layer in clips.layers {
            for property in layer.prims[clipPath]?.properties ?? [] where property.kind == .attribute && !names.contains(property.name) {
                names.append(property.name)
            }
        }
        guard !names.isEmpty else { return prim }
        var properties = prim.properties
        for name in names {
            // Only attributes the stage declares take values from clips.
            guard let index = properties.firstIndex(where: { $0.name == name }), properties[index].timeSamples.isEmpty else { continue }
            var samples: [USDTimeSample] = []
            for (k, entry) in clips.active.enumerated() {
                let start = k == 0 ? -Double.greatestFiniteMagnitude : entry.time
                let end = k + 1 < clips.active.count ? clips.active[k + 1].time : Double.greatestFiniteMagnitude
                guard let source = clips.layers[entry.clip].prims[clipPath]?[property: name] else { continue }
                func value(at stage: Double) -> USDValue? { Self.value(of: source, at: clips.clipTime(stage)) }
                var times = Set<Double>()
                for sample in source.timeSamples { times.formUnion(clips.stageTimes(for: sample.time, in: start..<end)) }
                for mapping in clips.times where (start..<end).contains(mapping.stage) { times.insert(mapping.stage) }
                if k > 0 { times.insert(start) }
                if times.isEmpty, start > -Double.greatestFiniteMagnitude { times.insert(start) }
                if times.isEmpty { times.insert(clips.times.first?.stage ?? 0) }
                for time in times.sorted() { if let v = value(at: time) { samples.append(USDTimeSample(time: time, value: v)) } }
            }
            guard !samples.isEmpty else { continue }
            properties[index].timeSamples = samples.sorted { $0.time < $1.time }
        }
        var result = USDPrim(name: prim.name, path: prim.path, typeName: prim.typeName, metadata: prim.metadata,
                             properties: properties, children: [], specifier: prim.specifier)
        result.references = prim.references
        result.payloads = prim.payloads
        result.inherits = prim.inherits
        result.specializes = prim.specializes
        result.variantSets = prim.variantSets
        return result
    }

    /// An attribute's value at `time`: its samples interpolated linearly where they hold numbers, held otherwise;
    /// its default without samples.
    static func value(of property: USDProperty, at time: Double) -> USDValue? {
        let samples = property.timeSamples
        guard let first = samples.first, let last = samples.last else { return property.value }
        if time <= first.time { return first.value }
        if time >= last.time { return last.value }
        for (a, b) in zip(samples, samples.dropFirst()) where a.time <= time && time <= b.time {
            return interpolate(a.value, b.value, (time - a.time) / (b.time - a.time)) ?? a.value
        }
        return last.value
    }

    static func interpolate(_ a: USDValue, _ b: USDValue, _ t: Double) -> USDValue? {
        switch (a, b) {
        case (.number(let x), .number(let y)):
            guard let p = Double(x), let q = Double(y) else { return nil }
            return .number(String(p + (q - p) * t))
        case (.tuple(let x), .tuple(let y)) where x.count == y.count:
            var result: [USDValue] = []
            for (p, q) in zip(x, y) { guard let v = interpolate(p, q, t) else { return nil }; result.append(v) }
            return .tuple(result)
        case (.array(let x), .array(let y)) where x.count == y.count:
            var result: [USDValue] = []
            for (p, q) in zip(x, y) { guard let v = interpolate(p, q, t) else { return nil }; result.append(v) }
            return .array(result)
        default: return nil
        }
    }

    // MARK: Merging

    /// `strong` over `weak`: fields by strength, properties and children by name.
    private static func merge(strong: USDPrim, weak: USDPrim) throws(SceneFormatError) -> USDPrim {
        var properties: [USDProperty] = []
        var weakByName: [String: USDProperty] = [:]
        for property in weak.properties { weakByName[property.name] = property }
        var used = Set<String>()
        for property in strong.properties {
            if let other = weakByName[property.name] {
                used.insert(property.name)
                properties.append(try merge(strong: property, weak: other, at: strong.path))
            } else { properties.append(property) }
        }
        for property in weak.properties where !used.contains(property.name) { properties.append(property) }

        var children: [USDPrim] = []
        var weakChildren: [String: USDPrim] = [:]
        for child in weak.children { weakChildren[child.name] = child }
        var usedChildren = Set<String>()
        for child in strong.children {
            if let other = weakChildren[child.name] {
                usedChildren.insert(child.name)
                children.append(try merge(strong: child, weak: other))
            } else { children.append(child) }
        }
        for child in weak.children where !usedChildren.contains(child.name) { children.append(child) }

        return USDPrim(name: strong.name, path: strong.path, typeName: strong.typeName ?? weak.typeName,
                       metadata: merge(strong.metadata, weak.metadata), properties: properties, children: children,
                       specifier: strong.specifier != .over ? strong.specifier : weak.specifier)
    }

    private static func merge(strong: USDProperty, weak: USDProperty, at path: String) throws(SceneFormatError) -> USDProperty {
        guard strong.kind == weak.kind else { throw .malformed("USD property \(strong.name) differs in kind at \(path)", offset: nil) }
        var edits = strong.listEdits
        let value: USDValue?
        if strong.kind == .relationship || strong.name.hasSuffix(".connect") {
            if strong.value != nil, !strong.listEdits.isEmpty, let weakValue = weak.value {
                // The stronger edits apply to the weaker list, and the result edits whatever the weaker one edits.
                var list: [USDValue]
                switch weakValue {
                case .array(let items): list = items
                case .blocked: list = []
                default: list = [weakValue]
                }
                for edit in strong.listEdits { list = edit.applied(to: list) }
                value = .array(list)
                edits = weak.listEdits.isEmpty ? [] : weak.listEdits + strong.listEdits
            } else {
                value = strong.value ?? weak.value
                if strong.value == nil { edits = weak.listEdits }
            }
        } else {
            value = strong.value ?? weak.value
        }
        var result = USDProperty(name: strong.name, kind: strong.kind, typeName: strong.typeName ?? weak.typeName,
                                 isCustom: strong.isCustom || weak.isCustom,
                                 variability: strong.variability == .uniform || weak.variability == .uniform ? .uniform : .varying,
                                 value: value, metadata: merge(strong.metadata, weak.metadata))
        result.listEdits = edits
        // The strongest opinion with samples wins; without any, the weaker one's.
        result.timeSamples = strong.timeSamples.isEmpty && strong.value == nil ? weak.timeSamples : strong.timeSamples
        return result
    }

    private static func merge(_ strong: [String: USDValue], _ weak: [String: USDValue]) -> [String: USDValue] {
        var result = weak
        for (key, value) in strong {
            switch (value, weak[key]) {
            case (.dictionary(let near), .dictionary(let far)?):
                result[key] = .dictionary(far.merging(near) { _, strongest in strongest })
            case (.array(let near), .array(let far)?) where key == "apiSchemas":
                result[key] = .array(near + far.filter { !near.contains($0) })
            default:
                result[key] = value
            }
        }
        return result
    }

    /// The spec as the composed prim's: renamed, with relationship and connection targets mapped outward.
    private static func mapped(_ prim: USDPrim, through mappings: [Mapping], name: String, path: String) throws(SceneFormatError) -> USDPrim {
        func map(_ original: String) throws(SceneFormatError) -> String? {
            var current = original
            for mapping in mappings {
                if current == mapping.source {
                    current = mapping.destination
                } else if ["/", "."].contains(where: { current.hasPrefix(mapping.source + $0) }) {
                    current = mapping.destination + current.dropFirst(mapping.source.count)
                } else if mapping.strict {
                    // As in OpenUSD, a target outside the referenced prim is an error that drops the target.
                    return nil
                }
            }
            return current
        }
        func mapValue(_ value: USDValue) throws(SceneFormatError) -> USDValue? {
            switch value {
            case .path(let target): return try map(target).map(USDValue.path)
            case .array(let list):
                var result: [USDValue] = []
                for item in list { if let mapped = try mapValue(item) { result.append(mapped) } }
                return .array(result)
            default: return value
            }
        }
        var properties: [USDProperty] = []
        for property in prim.properties {
            guard !mappings.isEmpty, property.kind == .relationship || property.name.hasSuffix(".connect"),
                  let value = property.value else {
                properties.append(property)
                continue
            }
            var copy = USDProperty(name: property.name, kind: property.kind, typeName: property.typeName, isCustom: property.isCustom,
                                   variability: property.variability, value: try mapValue(value), metadata: property.metadata)
            var edits: [USDListEdit] = []
            for edit in property.listEdits { edits.append(try edit.mapped { (item) throws(SceneFormatError) in try mapValue(item) }) }
            copy.listEdits = edits
            copy.timeSamples = property.timeSamples
            properties.append(copy)
        }
        return USDPrim(name: name, path: path, typeName: prim.typeName, metadata: prim.metadata,
                       properties: properties, children: [], specifier: prim.specifier)
    }

    /// The prim with its asset paths written relative to the root layer instead of the layer that authors them.
    private func reanchored(_ prim: USDPrim, from layer: Layer) throws(SceneFormatError) -> USDPrim {
        let local = USDPrim(name: prim.name, path: prim.path, typeName: prim.typeName, metadata: prim.metadata,
                            properties: prim.properties, children: [], specifier: prim.specifier)
        guard layer.identifier != rootIdentifier else { return local }
        func convert(_ value: USDValue) throws(SceneFormatError) -> USDValue {
            switch value {
            case .asset(let asset):
                guard !asset.isEmpty, !asset.hasPrefix("/"), !asset.contains(":") else { return value }
                return .asset(relativeToRoot(try Self.anchor(asset, relativeTo: layer.identifier)))
            case .array(let list):
                var result: [USDValue] = []
                for item in list { result.append(try convert(item)) }
                return .array(result)
            case .tuple(let list):
                var result: [USDValue] = []
                for item in list { result.append(try convert(item)) }
                return .tuple(result)
            case .dictionary(let entries):
                var result: [String: USDTypedValue] = [:]
                for (key, entry) in entries { result[key] = USDTypedValue(typeName: entry.typeName, value: try convert(entry.value)) }
                return .dictionary(result)
            default: return value
            }
        }
        var metadata = local.metadata
        if let clips = metadata["clips"] { metadata["clips"] = try convert(clips) }
        var properties: [USDProperty] = []
        for property in local.properties {
            guard let value = property.value else { properties.append(property); continue }
            var copy = USDProperty(name: property.name, kind: property.kind, typeName: property.typeName, isCustom: property.isCustom,
                                   variability: property.variability, value: try convert(value), metadata: property.metadata)
            copy.listEdits = property.listEdits
            copy.timeSamples = property.timeSamples
            properties.append(copy)
        }
        return USDPrim(name: local.name, path: local.path, typeName: local.typeName, metadata: metadata,
                       properties: properties, children: [], specifier: local.specifier)
    }

    /// The prim and its concrete descendants, or nil if it is only overridden or abstract.
    private static func concrete(_ prim: USDPrim) -> USDPrim? {
        guard prim.specifier == .def else { return nil }
        let children = prim.children.compactMap(concrete)
        return USDPrim(name: prim.name, path: prim.path, typeName: prim.typeName, metadata: prim.metadata,
                       properties: prim.properties, children: children, specifier: .def)
    }
}
