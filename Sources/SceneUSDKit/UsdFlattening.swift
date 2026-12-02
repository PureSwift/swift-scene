// A stage flattened into one layer, as OpenUSD's `UsdStage::Flatten` writes it: the stage's metadata, then every
// active prim in composed order with its composed specifier, type, metadata and authored properties (values at the
// default time and at each sample time, in the stage's time, asset paths anchored; targets and connections in the
// stage's namespace). Composition arcs, variants and value clips are resolved away and inactive prims left out. Each
// instance references an `over` named `Flattened_Prototype_N` that holds its prototype's prims, written first.

extension UsdStageData {
    /// The stage as one anonymous layer; with `sourceComment`, its documentation names the root layer, as
    /// `UsdStage::Export` adds.
    func flattened(sourceComment: Bool) -> SdfLayerData {
        var flattener = UsdFlattener(stage: self, layer: SdfLayerData(identifier: "anon:flattened", displayName: "",
                                                                         isAnonymous: true, filePath: nil))
        flattener.writeStageMetadata(sourceComment: sourceComment)
        if let root = prim("/") {
            for child in children(of: root) { flattener.write(child, at: child.path, mapping: nil) }
        }
        flattener.writePrototypes()
        return flattener.layer
    }

    /// A child of a composed prim, composed from `seeds` (its parent's sites, or some of them) rather than read from
    /// the stage's cache: an instance's prototype prims.
    func composeChild(_ name: String, of parent: UsdPrimEntry, seeds: [UsdSite]) -> UsdPrimEntry? {
        let path = USDLayer.Path(unchecked: parent.path).appendingChild(USDToken(name)).text
        let index = composer.index(path: path, seeds: seeds.map { $0.extended(name) })
        guard !index.sites.isEmpty else { return nil }
        let flags = UsdPrimFlags(index: index, parent: parent.flags)
        return UsdPrimEntry(path: path, index: index, childSeeds: index.sites, childNames: Self.childNames(index.nodes, flags: flags, index: index),
                            parentFlags: parent.flags)
    }

    /// The names of a prim's children, weakest spec's first, as its specs list them; none for an inactive, unloaded
    /// or instance prim.
    static func childNames(_ nodes: [UsdNode], flags: UsdPrimFlags, index: UsdPrimIndex) -> [String] {
        guard flags.isActive && !index.hasUnloadedPayload && !flags.isInstance else { return [] }
        var names: [String] = []
        for node in nodes.reversed() {
            for name in node.layer.names(USDLayer.Path(unchecked: node.path), "primChildren") where !names.contains(name.string) {
                names.append(name.string)
            }
        }
        return names
    }
}

/// Writes a stage's composed prims into a layer.
private struct UsdFlattener {
    let stage: UsdStageData
    let layer: SdfLayerData
    /// The prototypes instances reference: each the instance it's composed from, by the sites they share.
    private var prototypes: [(key: String, name: String, instance: UsdPrimEntry)] = []
    private var written = 0

    init(stage: UsdStageData, layer: SdfLayerData) {
        self.stage = stage
        self.layer = layer
    }

    /// A path moved from one namespace to another: an instance's to its prototype's.
    struct Mapping {
        let from: String
        let to: String

        func apply(_ path: String) -> String {
            if path == from { return to }
            for separator in ["/", ".", "["] where path.hasPrefix(from + separator) { return to + path.dropFirst(from.count) }
            return path
        }
    }

    // MARK: Stage metadata

    /// The root layer's metadata, with the session layer's over it, but not its sublayers.
    func writeStageMetadata(sourceComment: Bool) {
        var fields: [String: USDValue] = [:]
        for source in [stage.rootLayer, stage.sessionLayer].compactMap({ $0 }) {
            for field in source.specs["/"]?.fields ?? [] where !["subLayers", "subLayerOffsets", "primChildren"].contains(field.name) {
                fields[field.name] = field.value
            }
        }
        if sourceComment {
            let existing = fields["documentation"]?.value(as: String.self) ?? ""
            fields["documentation"] = USDValue((existing.isEmpty ? "" : existing + "\n\n")
                + "Generated from Composed Stage of root layer " + (stage.rootLayer.filePath ?? "") + "\n")
        }
        for name in fields.keys.sorted() { layer.setField(.absoluteRoot, name, fields[name]!) }
    }

    // MARK: Prims

    /// Writes a prim and, unless it's an instance, its active children; an inactive prim isn't written.
    mutating func write(_ entry: UsdPrimEntry, at path: String, mapping: Mapping?) {
        guard entry.flags.isActive else { return }
        let spec = USDLayer.Path(unchecked: path)
        layer.createSpec(spec, type: .prim, listedIn: "primChildren", parent: spec.parent ?? .absoluteRoot)
        layer.setField(spec, "specifier", USDValue(entry.flags.specifier))
        if let type = entry.index.field("typeName"), type.value(as: USDToken.self)?.string.isEmpty == false {
            layer.setField(spec, "typeName", type)
        }
        let metadata = UsdMetadata.all(entry.index.nodes).filter { !["specifier", "typeName"].contains($0.key) }
        for name in metadata.keys.sorted() { layer.setField(spec, name, anchored(metadata[name]!, entry.index.nodes, name)) }
        for name in entry.authoredPropertyNames { writeProperty(name, of: entry, at: spec, mapping: mapping) }
        if entry.flags.isInstance {
            let prototype = prototypeName(for: entry)
            let reference = USDPrim.Reference(primPath: USDLayer.Path(unchecked: "/" + prototype))
            layer.setField(spec, "references", USDValue(USDLayer.ListOperation(appendedItems: [reference])))
            return
        }
        for name in entry.childNames {
            guard let child = mapping == nil ? stage.prim(USDLayer.Path(unchecked: entry.path).appendingChild(USDToken(name)).text)
                                             : stage.composeChild(name, of: entry, seeds: entry.childSeeds) else { continue }
            write(child, at: spec.appendingChild(USDToken(name)).text, mapping: mapping)
        }
    }

    /// Writes one property's composed opinions.
    private func writeProperty(_ name: String, of entry: UsdPrimEntry, at prim: USDLayer.Path, mapping: Mapping?) {
        let nodes = entry.propertyNodes(name)
        guard let strongest = nodes.first?.spec else { return }
        let spec = prim.appendingProperty(USDToken(name))
        layer.createSpec(spec, type: strongest.type, listedIn: "properties", parent: prim)
        let metadata = UsdMetadata.all(nodes)
        for key in metadata.keys.sorted() { layer.setField(spec, key, anchored(metadata[key]!, nodes, key)) }
        let field = strongest.type == .attribute ? "connectionPaths" : "targetPaths"
        if nodes.contains(where: { $0.field(field) != nil }) {
            let paths = UsdValueResolution.paths(nodes, field).map { USDLayer.Path(unchecked: mapping?.apply($0.text) ?? $0.text) }
            if !paths.isEmpty { layer.setTargets(spec, field, paths) }
        }
        guard strongest.type == .attribute else { return }
        let attribute = USDLayer.Path(unchecked: entry.path).appendingProperty(USDToken(name))
        // Value clips apply to prims on the stage; a prototype's prims take theirs from their instance's.
        let clips = stage.clipSamples(attribute)
        // The strongest default, a block included.
        if let value = nodes.lazy.compactMap({ $0.field("default") }).first {
            layer.setField(spec, "default", anchored(value, nodes, "default"))
        }
        let times = UsdValueResolution.sampleTimes(nodes, clips: clips)
        if !times.isEmpty {
            var samples: [Double: USDValue] = [:]
            for time in times { samples[time] = UsdValueResolution.value(nodes, at: time, clips: clips).map { anchored($0, nodes, "timeSamples") } ?? .block }
            layer.setField(spec, "timeSamples", .timeSamples(samples))
        }
    }

    /// A value with its relative asset paths (`./`, `../`) made absolute, at the layer of the strongest spec that
    /// authors `field`; search paths stay as they are.
    private func anchored(_ value: USDValue, _ nodes: [UsdNode], _ field: String) -> USDValue {
        guard let source = nodes.first(where: { $0.field(field) != nil })?.layer else { return value }
        return value.mappingAssetPaths { path in
            guard path.hasPrefix("./") || path.hasPrefix("../") else { return path }
            return UsdStageData.anchor(path, at: source) ?? path
        }
    }

    // MARK: Prototypes

    /// The name of the prototype an instance references, made the first time an instance with its sites is seen.
    private mutating func prototypeName(for instance: UsdPrimEntry) -> String {
        let key = prototypeSites(of: instance).map { "\($0.key)@\($0.offset.offset),\($0.offset.scale)" }.joined(separator: ";")
            + "|" + instance.index.selections.sorted { $0.key < $1.key }.map { $0.key + "=" + $0.value }.joined(separator: ",")
        if let known = prototypes.first(where: { $0.key == key }) { return known.name }
        let name = "Flattened_Prototype_\(prototypes.count + 1)"
        prototypes.append((key, name, instance))
        return name
    }

    /// The sites an instance's prototype composes from: all but the instance's own, in the stage's root layer stack.
    private func prototypeSites(of instance: UsdPrimEntry) -> [UsdSite] {
        let root = stage.rootStack.first?.layer.identifier
        return instance.index.sites.filter { !($0.stackIdentifier == root && $0.path == instance.path && $0.mappings.isEmpty) }
    }

    /// Writes each prototype as an `over` at the root, ahead of the stage's prims; prototypes found while writing
    /// one are written after it.
    mutating func writePrototypes() {
        var next = 0
        while next < prototypes.count {
            let (_, name, instance) = prototypes[next]
            next += 1
            let path = USDLayer.Path(unchecked: "/" + name)
            layer.createSpec(path, type: .prim, listedIn: "primChildren", parent: .absoluteRoot)
            layer.setField(path, "specifier", USDValue(USDPrim.Specifier.over))
            let sites = prototypeSites(of: instance)
            let flags = instance.flags
            let root = UsdPrimEntry(path: instance.path, index: instance.index, childSeeds: sites,
                                    childNames: UsdStageData.childNames(sites.flatMap(\.specs), flags: UsdPrimFlags(
                                        specifier: flags.specifier, isDefined: flags.isDefined, isAbstract: flags.isAbstract,
                                        isActive: true, isLoaded: flags.isLoaded, isModel: flags.isModel, isGroup: flags.isGroup,
                                        isComponent: flags.isComponent, isInstance: false, kind: flags.kind), index: instance.index),
                                    parentFlags: flags)
            let mapping = Mapping(from: instance.path, to: path.text)
            for name in root.childNames {
                guard let child = stage.composeChild(name, of: root, seeds: sites) else { continue }
                write(child, at: path.appendingChild(USDToken(name)).text, mapping: mapping)
            }
        }
        // Prototypes come first among the root's children.
        let names = layer.names(.absoluteRoot, "primChildren")
        let first = Set(prototypes.map(\.name))
        layer.setNames(.absoluteRoot, "primChildren", names.filter { first.contains($0.string) } + names.filter { !first.contains($0.string) })
    }
}

extension USDValue {
    /// The value with each asset path it holds (alone, in an array, a dictionary or time samples) transformed.
    func mappingAssetPaths(_ transform: (String) -> String) -> USDValue {
        guard let stored else { return self }
        if let asset = value(as: USDLayer.AssetPath.self) {
            return asset.authoredPath.isEmpty ? self : USDValue(USDLayer.AssetPath(transform(asset.authoredPath)))
        }
        if stored.typeName == "VtArray<SdfAssetPath>", let elements = stored.value.base as? [_Stored] {
            let mapped = elements.map { USDValue(stored: $0).mappingAssetPaths(transform).stored! }
            return USDValue(stored: _Stored(typeName: stored.typeName, value: mapped, count: mapped.count))
        }
        if let dictionary = dictionaryValue { return .dictionary(dictionary.mapValues { $0.mappingAssetPaths(transform) }) }
        if let samples = timeSampleMap { return .timeSamples(samples.mapValues { $0.mappingAssetPaths(transform) }) }
        return self
    }
}
