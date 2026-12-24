#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import SceneFormats
import SceneUSD

// A stage packaged as USDZ, as OpenUSD's `UsdUtilsCreateNewUsdzPackage` lays one out: the root layer first, under its
// own file name, then every layer it depends on (sublayers, references, payloads, value clips) and every other file
// an asset path names, each where it sits relative to the root layer's directory, or, outside that directory, in a
// numbered directory (`0/`, `1/` …) per directory it comes from. Each layer is written from what the stage holds,
// unsaved edits included, with its asset paths rewritten to name the package's files; other files are copied as they
// are, but for textures when small ones are preferred. The archive isn't compressed. The session layer isn't packaged.

enum UsdPackaging {
    /// The package's bytes.
    static func package(_ stage: UsdStageData, textures: USDStage.ExportOptions.TextureQuality? = nil) throws -> [UInt8] {
        var packager = Packager(root: stage.rootLayer)
        packager.textures = textures
        return try packager.run()
    }

    /// Where an identifier's file is: in a package (`container` is the package's path), or on disk (`container` empty).
    struct Location: Hashable {
        let container: String
        let path: String

        init(container: String, path: String) {
            self.container = container
            self.path = path
        }

        init(_ identifier: String) {
            if let open = identifier.firstIndex(of: "["), identifier.hasSuffix("]") {
                container = String(identifier[..<open])
                path = String(identifier[identifier.index(after: open)..<identifier.index(before: identifier.endIndex)])
            } else if identifier.lowercased().hasSuffix(".usdz"), let first = USDLayer.packageFirstEntry(identifier) {
                container = identifier
                path = first
            } else {
                container = ""
                path = identifier
            }
        }

        var directory: String { path.split(separator: "/", omittingEmptySubsequences: false).dropLast().joined(separator: "/") }
        var name: String { String(path.split(separator: "/").last ?? "") }

        func bytes() -> [UInt8]? {
            if container.isEmpty { return (try? Data(contentsOf: URL(fileURLWithPath: path))).map { [UInt8]($0) } }
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: container)), let archive = try? USDZArchive([UInt8](data)),
                  let entry = archive[path] else { return nil }
            return Array(entry.data)
        }
    }

    private struct Packager {
        let root: SdfLayerData
        let rootLocation: Location
        /// The directories outside the root layer's, numbered in the order they're met.
        var outside: [Location: Int] = [:]
        /// The package's files, by where they come from: their entry paths, and whether they're layers.
        var entries: [Location: (path: String, isLayer: Bool)] = [:]
        var order: [Location] = []
        var layers: [Location: SdfLayerData] = [:]
        /// How much of textures' detail to keep for smaller files; nil to copy them.
        var textures: USDStage.ExportOptions.TextureQuality?
        /// The bytes of files that aren't copied as they are.
        var converted: [Location: [UInt8]] = [:]

        init(root: SdfLayerData) {
            self.root = root
            rootLocation = root.filePath.map(Location.init) ?? Location(container: "", path: "/root.usdc")
        }

        mutating func run() throws -> [UInt8] {
            let rootName = rootLocation.name.isEmpty ? "root.usdc" : rootLocation.name
            entries[rootLocation] = (rootName, true)
            order.append(rootLocation)
            layers[rootLocation] = root
            var written: [Location: [UInt8]] = [:]
            var next = 0
            // Layers in the order they're found, each rewritten as it's reached, finding more.
            while next < order.count {
                let location = order[next]
                next += 1
                guard let source = layers[location] else { continue }
                let entry = entries[location]!.path
                let copy = rewritten(source, at: entry)
                written[location] = try USDLayer.encode(copy, crate: !entry.lowercased().hasSuffix(".usda"))
            }
            var files: [USDZArchive.Entry] = []
            for location in order.filter({ entries[$0]!.isLayer }) + order.filter({ !entries[$0]!.isLayer }) {
                guard let bytes = written[location] ?? converted[location] ?? location.bytes() else { continue }
                files.append(USDZArchive.Entry(path: entries[location]!.path, data: bytes))
            }
            do { return try USDZArchive(entries: files).encoded() } catch {
                throw USDLayerError(errorDescription: "Failed to write package: \(error)")
            }
        }

        /// A copy of a layer, its asset paths naming the package's files from its own entry.
        mutating func rewritten(_ source: SdfLayerData, at entry: String) -> SdfLayerData {
            let copy = SdfLayerData(identifier: entry, displayName: entry, isAnonymous: true, filePath: nil)
            copy.specs = source.specs
            let paths = Self.specPaths(source), normals = textures == nil ? [] : Self.normalTextures(source, paths)
            for path in paths {
                guard let spec = source.specs[path] else { continue }
                for field in spec.fields {
                    let value: USDValue
                    switch field.name {
                    case "subLayers":
                        guard let paths = field.value.stringList else { continue }
                        value = .strings(paths.map { remap($0, from: source, at: entry, isLayer: true) })
                    case "references":
                        guard let list = field.value.value(as: USDLayer.ListOperation<USDPrim.Reference>.self) else { continue }
                        value = USDValue(list.mapping { reference in
                            var reference = reference
                            if let asset = reference.assetPath, !asset.isEmpty { reference.assetPath = remap(asset, from: source, at: entry, isLayer: true) }
                            return reference
                        })
                    case "payload":
                        guard let list = field.value.value(as: USDLayer.ListOperation<USDPrim.Payload>.self) else { continue }
                        value = USDValue(list.mapping { payload in
                            var payload = payload
                            if let asset = payload.assetPath, !asset.isEmpty { payload.assetPath = remap(asset, from: source, at: entry, isLayer: true) }
                            return payload
                        })
                    case "clips":
                        value = field.value.mappingAssetPaths { remap($0, from: source, at: entry, isLayer: true) }
                    default:
                        value = field.value.mappingAssetPaths { remap($0, from: source, at: entry, isLayer: Self.isLayerFile($0), isNormal: normals.contains(Self.prim(of: path))) }
                    }
                    if value != field.value { copy.specs[path]!.set(field.name, value) }
                }
            }
            return copy
        }

        /// The asset path, authored in `source` (packaged at `entry`), that names the same file in the package;
        /// adds the file to the package.
        mutating func remap(_ asset: String, from source: SdfLayerData, at entry: String, isLayer: Bool,
                            isNormal: Bool = false) -> String {
            guard !asset.isEmpty, !asset.hasPrefix("anon:"), let identifier = UsdStageData.anchor(asset, at: source) else { return asset }
            let location = Location(identifier)
            let target: String
            if let known = entries[location] {
                target = known.path
            } else {
                // A search path (neither `./`, `../` nor absolute) goes in a numbered directory wherever it is.
                let isSearchPath = !asset.hasPrefix("./") && !asset.hasPrefix("../") && !asset.hasPrefix("/")
                let own = entryPath(location, outside: isSearchPath)
                target = isLayer ? own : shrink(location, at: own, isNormal: isNormal) ?? own
                entries[location] = (target, isLayer)
                order.append(location)
                if isLayer, let layer = UsdStageData.open(asset, anchoredAt: source) { layers[location] = layer }
            }
            return Self.relative(target, from: entry, anchored: asset.hasPrefix("./"))
        }

        /// Makes an opaque PNG a JPEG where that's smaller, giving its new path in the package. Others are left: JPEGs are
        /// small already, and hold neither alpha nor high ranges.
        private mutating func shrink(_ location: Location, at path: String, isNormal: Bool) -> String? {
            guard let textures, path.lowercased().hasSuffix(".png"), let bytes = location.bytes(),
                  let image = TextureImageLoader.decode(bytes),
                  let small = try? JPEGEncoder.encode(image, quality: isNormal ? textures.jpeg.normals : textures.jpeg.colors, keepsChroma: isNormal),
                  small.count < bytes.count else { return nil }
            // Under its own name, unless a file there has it.
            let stem = String(path.dropLast(4)), place = String(location.path.dropLast(4))
            var name = stem + ".jpg", number = 1
            while entries.values.contains(where: { $0.path == name })
                    || number == 1 && Location(container: location.container, path: place + ".jpg").bytes() != nil {
                name = "\(stem)_\(number).jpg"
                number += 1
            }
            converted[location] = small
            return name
        }

        /// The prims whose outputs a surface's normal is read from.
        static func normalTextures(_ layer: SdfLayerData, _ paths: [String]) -> Set<String> {
            var prims: Set<String> = []
            for path in paths where path.hasSuffix(".inputs:normal") {
                let connections = layer.specs[path]?.field("connectionPaths")?.value(as: USDLayer.ListOperation<USDLayer.Path>.self)
                for connection in connections?.appliedItems ?? [] { prims.insert(prim(of: connection.text)) }
            }
            return prims
        }

        /// The prim a property's path is of.
        static func prim(of path: String) -> String { path.lastIndex(of: ".").map { String(path[..<$0]) } ?? path }

        /// Where a file goes in the package: its path below the root layer's directory, or in a numbered directory.
        mutating func entryPath(_ location: Location, outside isOutside: Bool) -> String {
            let directory = rootLocation.directory
            if !isOutside, location.container == rootLocation.container, directory.isEmpty || location.path.hasPrefix(directory + "/") {
                return String(location.path.dropFirst(directory.isEmpty ? 0 : directory.count + 1))
            }
            let folder = Location(container: location.container, path: location.directory)
            let number = outside[folder] ?? outside.count
            outside[folder] = number
            return "\(number)/" + location.name
        }

        /// `target` relative to the directory of `entry`, both package paths; with `./` when `anchored`.
        static func relative(_ target: String, from entry: String, anchored: Bool) -> String {
            var base = entry.split(separator: "/").dropLast()
            var parts = target.split(separator: "/")[...]
            while let first = base.first, let part = parts.first, first == part, parts.count > 1 {
                base.removeFirst()
                parts.removeFirst()
            }
            let up = Array(repeating: "..", count: base.count)
            let path = (up + parts.map(String.init)).joined(separator: "/")
            return anchored && up.isEmpty ? "./" + path : path
        }

        /// A layer's spec paths, each before its children, as OpenUSD's localization reads them.
        static func specPaths(_ layer: SdfLayerData) -> [String] {
            var result: [String] = []
            func visit(_ path: USDLayer.Path) {
                guard let spec = layer.specs[path.text] else { return }
                result.append(path.text)
                for field in spec.fields {
                    switch field.name {
                    case "properties": for name in layer.names(path, field.name) { visit(path.appendingProperty(name)) }
                    case "primChildren": for name in layer.names(path, field.name) { visit(path.appendingChild(name)) }
                    case "variantSetChildren": for name in layer.names(path, field.name) { visit(path.appendingVariantSet(name)) }
                    case "variantChildren": for name in layer.names(path, field.name) { visit(path.appendingVariant(name)) }
                    default: break
                    }
                }
            }
            visit(.absoluteRoot)
            return result
        }

        static func isLayerFile(_ asset: String) -> Bool {
            ["usd", "usda", "usdc"].contains(URL(fileURLWithPath: asset).pathExtension.lowercased())
        }
    }
}

extension USDLayer.ListOperation {
    /// The operation with each of its items transformed.
    func mapping(_ transform: (T) -> T) -> USDLayer.ListOperation<T> {
        if isExplicit { return USDLayer.ListOperation(explicitItems: items(for: .explicit).map(transform)) }
        return USDLayer.ListOperation(prependedItems: items(for: .prepended).map(transform), appendedItems: items(for: .appended).map(transform),
                                      deletedItems: items(for: .deleted).map(transform))
    }
}
