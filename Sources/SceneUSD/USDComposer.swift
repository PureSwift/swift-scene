import SceneFormats

/// Composes layers into a static stage: sublayers, references and payloads (LIVRPS's L, R and P), with
/// overrides and defs. Inherits, specializes and variants are rejected by the layer readers.
///
/// Stronger opinions win per field. Children are merged by name, properties by name with their metadata merged
/// key by key, and API schema lists are united. Reference and payload lists authored by several specs are
/// united, strongest first; a plain (explicit) list does not hide weaker ones. Connection and relationship
/// lists that add to a weaker opinion (`prepend`, `append`) cannot be combined with one, and are rejected.
/// Paths in referenced content are mapped into the referencing prim's namespace; a path to anything outside
/// the referenced prim is rejected. Layer offsets are ignored, since only animation is retimed by them.
/// Payloads are always loaded, and abstract (`class`) prims are left out of the stage.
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
    private var stacks: [String: [Layer]] = [:]
    private var composedPrims = 0

    /// The root layer is `identifier` within its package, or "" when it has no name of its own.
    init(root: USDLayer, identifier: String = "", loader: Loader? = nil) {
        self.loader = loader
        rootIdentifier = identifier
        layers[identifier] = Layer(identifier: identifier, data: root)
    }

    func compose() throws(SceneFormatError) -> (metadata: [String: USDValue], rootPrims: [USDPrim]) {
        let root = try layerStack(rootIdentifier, ancestors: [])
        var metadata: [String: USDValue] = [:]
        for layer in root {
            for (key, value) in layer.data.metadata where key != "subLayers" && metadata[key] == nil { metadata[key] = value }
        }
        var names: [String] = []
        var seen = Set<String>()
        for layer in root {
            for prim in layer.data.rootPrims where seen.insert(prim.name).inserted { names.append(prim.name) }
        }
        var prims: [USDPrim] = []
        for name in names {
            if let prim = try compose("/" + name, in: root, active: []), let concrete = Self.concrete(prim) { prims.append(concrete) }
        }
        return (metadata, prims)
    }

    // MARK: Layers

    private func layer(_ identifier: String) throws(SceneFormatError) -> Layer {
        if let layer = layers[identifier] { return layer }
        guard let loader else {
            throw .unsupported("USD layer \(identifier) cannot be loaded without a resource loader")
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

    /// The layer and its sublayers, strongest first.
    private func layerStack(_ identifier: String, ancestors: [String]) throws(SceneFormatError) -> [Layer] {
        if let cached = stacks[identifier] { return cached }
        guard !ancestors.contains(identifier), ancestors.count < 16 else {
            throw .malformed("USD sublayer cycle or nesting too deep at \(identifier)", offset: nil)
        }
        let top = try layer(identifier)
        var result = [top]
        if let value = top.data.metadata["subLayers"] {
            guard case .array(let list) = value else { throw .malformed("Invalid USD subLayers", offset: nil) }
            for item in list {
                guard case .asset(let asset) = item else { throw .malformed("Invalid USD sublayer path", offset: nil) }
                let target = try Self.anchor(asset, relativeTo: top.identifier)
                result += try layerStack(target, ancestors: ancestors + [identifier])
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
                guard !components.isEmpty else { throw .malformed("USD asset path escapes its package: \(asset)", offset: nil) }
                components.removeLast()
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

    // MARK: Prims

    private func compose(_ path: String, in stack: [Layer], active: Set<String>) throws(SceneFormatError) -> USDPrim? {
        var specs: [(layer: Layer, prim: USDPrim)] = []
        for layer in stack {
            if let prim = layer.prims[path] { specs.append((layer, prim)) }
        }
        guard !specs.isEmpty else { return nil }
        composedPrims += 1
        guard composedPrims <= Self.maximumPrims else { throw .unsupported("USD composition exceeds \(Self.maximumPrims) prims") }

        var result: USDPrim?
        var childNames: [String] = []
        var seenChildren = Set<String>()
        for (layer, spec) in specs {
            let local = try reanchored(spec, from: layer)
            if let stronger = result { result = try Self.merge(strong: stronger, weak: local) } else { result = local }
            for child in spec.children where seenChildren.insert(child.name).inserted { childNames.append(child.name) }
        }
        guard var composed = result else { return nil }
        var children: [USDPrim] = []
        for name in childNames {
            if let child = try compose(path == "/" ? "/" + name : path + "/" + name, in: stack, active: active) {
                children.append(child)
            }
        }
        composed = USDPrim(name: composed.name, path: composed.path, typeName: composed.typeName, metadata: composed.metadata,
                           properties: composed.properties, children: children, specifier: composed.specifier)

        // Arcs: references, then payloads, each strongest layer first. They are weaker than local opinions.
        var arcs: [(arc: USDReference, layer: Layer)] = []
        for (layer, spec) in specs { arcs += spec.references.map { ($0, layer) } }
        for (layer, spec) in specs { arcs += spec.payloads.map { ($0, layer) } }
        var done = Set<USDReference>()
        for (arc, layer) in arcs {
            let (targetStack, targetPath) = try resolve(arc, from: layer, in: stack)
            let source = (stack.first?.identifier ?? "") + "#" + path
            let target = (targetStack.first?.identifier ?? "") + "#" + targetPath
            guard !active.contains(target), source != target, active.count < Self.maximumArcDepth else {
                throw .malformed("USD reference cycle or nesting too deep at \(path)", offset: nil)
            }
            let identity = USDReference(assetPath: target, primPath: nil)
            guard done.insert(identity).inserted else { continue }
            guard let referenced = try compose(targetPath, in: targetStack, active: active.union([source, target])) else {
                throw .malformed("USD reference to missing prim \(targetPath) in \(targetStack.first?.identifier ?? "")", offset: nil)
            }
            composed = try Self.merge(strong: composed, weak: try Self.remap(referenced, from: targetPath, to: path))
        }
        return composed
    }

    private func resolve(_ arc: USDReference, from layer: Layer, in stack: [Layer]) throws(SceneFormatError) -> ([Layer], String) {
        let targetStack: [Layer]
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
            if case .string(let name)? = target.data.metadata["defaultPrim"], USDALexer.isIdentifier(name) {
                return (targetStack, "/" + name)
            }
        }
        throw .malformed("USD reference without a prim path to a layer without a defaultPrim", offset: nil)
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
        var delta = strong.isListOpDelta
        let value: USDValue?
        if strong.kind == .relationship || strong.name.hasSuffix(".connect") {
            if strong.value != nil, weak.value != nil, strong.isListOpDelta {
                throw .unsupported("USD list-edited targets of \(strong.name) at \(path) over a weaker opinion")
            }
            value = strong.value ?? weak.value
            if strong.value == nil { delta = weak.isListOpDelta }
        } else {
            value = strong.value ?? weak.value
        }
        var result = USDProperty(name: strong.name, kind: strong.kind, typeName: strong.typeName ?? weak.typeName,
                                 isCustom: strong.isCustom || weak.isCustom,
                                 variability: strong.variability == .uniform || weak.variability == .uniform ? .uniform : .varying,
                                 value: value, metadata: merge(strong.metadata, weak.metadata))
        result.isListOpDelta = delta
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

    /// The prim moved from one namespace to another, with relationship and connection targets mapped along.
    private static func remap(_ prim: USDPrim, from source: String, to destination: String) throws(SceneFormatError) -> USDPrim {
        if source == destination { return prim }
        func mapped(_ path: String) throws(SceneFormatError) -> String {
            if path == source { return destination }
            for separator in ["/", "."] where path.hasPrefix(source + separator) {
                return destination + path.dropFirst(source.count)
            }
            throw .unsupported("USD target \(path) lies outside the referenced prim \(source)")
        }
        func mapValue(_ value: USDValue) throws(SceneFormatError) -> USDValue {
            switch value {
            case .path(let path): return .path(try mapped(path))
            case .array(let list):
                var result: [USDValue] = []
                for item in list { result.append(try mapValue(item)) }
                return .array(result)
            default: return value
            }
        }
        var properties: [USDProperty] = []
        for property in prim.properties {
            guard property.kind == .relationship || property.name.hasSuffix(".connect"), let value = property.value else {
                properties.append(property)
                continue
            }
            var copy = USDProperty(name: property.name, kind: property.kind, typeName: property.typeName, isCustom: property.isCustom,
                                   variability: property.variability, value: try mapValue(value), metadata: property.metadata)
            copy.isListOpDelta = property.isListOpDelta
            properties.append(copy)
        }
        var children: [USDPrim] = []
        for child in prim.children { children.append(try remap(child, from: source, to: destination)) }
        return USDPrim(name: prim.path == source ? String(destination.split(separator: "/").last ?? "") : prim.name,
                       path: try mapped(prim.path), typeName: prim.typeName, metadata: prim.metadata,
                       properties: properties, children: children, specifier: prim.specifier)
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
            default: return value
            }
        }
        var properties: [USDProperty] = []
        for property in local.properties {
            guard let value = property.value else { properties.append(property); continue }
            var copy = USDProperty(name: property.name, kind: property.kind, typeName: property.typeName, isCustom: property.isCustom,
                                   variability: property.variability, value: try convert(value), metadata: property.metadata)
            copy.isListOpDelta = property.isListOpDelta
            properties.append(copy)
        }
        return USDPrim(name: local.name, path: local.path, typeName: local.typeName, metadata: local.metadata,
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
