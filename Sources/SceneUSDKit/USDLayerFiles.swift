#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import SceneUSD
#if canImport(System)
import System
#else
/// A file path, as swift-system's `FilePath` spells it, for platforms without the System module.
public struct FilePath: Hashable, Sendable, CustomStringConvertible, ExpressibleByStringLiteral {
    public var string: String
    public init(_ string: String) { self.string = string }
    public init(stringLiteral value: String) { string = value }
    public var description: String { string }
}
#endif

// Reading and writing layer files: USDA through `SdfTextReader` and `SdfTextWriter`, Crate through `SdfCrateReader`
// and `SdfCrateWriter`. A USDZ package reads as its first file's layer; as in OpenUSD, layers can't be written as
// packages (a stage exports one).

extension USDLayer {
    /// The file the layer reads from and saves to; nil for an anonymous layer.
    public var resolvedPath: FilePath? { data.filePath.map { FilePath($0) } }

    /// The open layer with this identifier, or the layer read from the file it names; with `.createNew`, a new,
    /// empty layer written there.
    public static func open(_ identifier: String, options: OpenOptions = []) throws -> USDLayer {
        if !options.createsNew, let open = find(identifier: identifier) { return open }
        let data = SdfLayerData(identifier: identifier, displayName: URL(fileURLWithPath: identifier).lastPathComponent,
                                isAnonymous: false, filePath: identifier)
        if options.createsNew {
            if isPackage(identifier) {
                throw USDLayerError(errorDescription: "Cannot create new layer '\(identifier)': " + packageRefusal("creating"))
            }
            // A new `.usd` layer is Crate, OpenUSD's default format.
            data.isCrate = URL(fileURLWithPath: identifier).pathExtension.lowercased() == "usd"
            try write(data, to: URL(fileURLWithPath: identifier))
        } else {
            try read(URL(fileURLWithPath: identifier), into: data)
        }
        data.isDirty = false
        guard options.createsNew else { return USDLayer(data: SdfLayerData.registerOpened(data)) }
        SdfLayerData.register(data)
        return USDLayer(data: data)
    }

    /// Writes the layer to its file.
    public func save() throws {
        guard let path = data.filePath else { throw USDLayerError(errorDescription: "Cannot save anonymous layer '\(identifier)'.") }
        if Self.isPackage(path) { throw USDLayerError(errorDescription: "Cannot save @\(identifier)@: " + Self.packageRefusal("writing")) }
        try Self.write(data, to: URL(fileURLWithPath: path))
        data.isDirty = false
    }

    /// Reads the layer's file again, dropping unsaved edits.
    public func reload() throws {
        guard let path = data.filePath else { return }
        let fresh = SdfLayerData(identifier: identifier, displayName: displayName, isAnonymous: false, filePath: path)
        try Self.read(URL(fileURLWithPath: path), into: fresh)
        data.replaceContents(with: fresh)
        data.isCrate = fresh.isCrate
        data.isDirty = false
    }

    /// Writes the layer to another file, leaving the layer as it is.
    public func export(to url: URL) throws {
        if Self.isPackage(url.path) {
            throw USDLayerError(errorDescription: "Cannot export @\(identifier)@ to '\(url.path)': " + Self.packageRefusal("writing"))
        }
        try Self.write(data, to: url)
    }

    public func export(to path: FilePath) throws { try export(to: URL(fileURLWithPath: path.description)) }

    /// Replaces the layer's contents with the layer USDA text describes.
    public func importContents(from string: String) throws {
        let fresh = SdfLayerData(identifier: identifier, displayName: displayName, isAnonymous: isAnonymous, filePath: data.filePath)
        try Self.parse(Array(string.utf8), into: fresh, source: identifier)
        data.replaceContents(with: fresh)
        data.isDirty = true
    }

    /// Replaces the layer's contents with the layer in a file.
    public func importContents(from path: FilePath) throws {
        let fresh = SdfLayerData(identifier: identifier, displayName: displayName, isAnonymous: isAnonymous, filePath: data.filePath)
        try Self.read(URL(fileURLWithPath: path.description), into: fresh)
        data.replaceContents(with: fresh)
        data.isDirty = true
    }

    // MARK: Formats

    private static func read(_ url: URL, into data: SdfLayerData) throws {
        let bytes: [UInt8]
        do { bytes = [UInt8](try Data(contentsOf: url)) } catch {
            throw USDLayerError(errorDescription: "Failed to find or open layer at '\(url.path)'.")
        }
        try parse(bytes, into: data, source: url.path)
    }

    static func parse(_ bytes: [UInt8], into data: SdfLayerData, source: String) throws {
        if bytes.starts(with: Array("PXR-USDC".utf8)) {
            do { try SdfCrateReader.read(bytes, into: data) } catch let error as USDLayerError { throw error } catch {
                throw USDLayerError(errorDescription: "Failed to read layer '\(source)': \(error)")
            }
            data.isCrate = true
            return
        }
        if bytes.starts(with: [0x50, 0x4b, 3, 4]) {
            // A package's layer is its first file, which must be USDA or Crate.
            let layer: USDZArchive.Entry
            do {
                guard let first = try USDZArchive(bytes).defaultLayer else {
                    throw USDLayerError(errorDescription: "Failed to read layer '\(source)': the package's first file isn't a layer")
                }
                layer = first
            } catch let error as USDLayerError { throw error } catch {
                throw USDLayerError(errorDescription: "Failed to read layer '\(source)': \(error)")
            }
            try parse(Array(layer.data), into: data, source: source + "[" + layer.path + "]")
            data.isCrate = false
            return
        }
        do { try SdfTextReader.read(bytes, into: data) } catch let error as USDLayerError {
            throw USDLayerError(errorDescription: "Failed to read layer '\(source)': \(error.errorDescription ?? "")")
        } catch {
            throw USDLayerError(errorDescription: "Failed to read layer '\(source)': \(error)")
        }
    }

    /// The layer at `entry` in the package at `package`, opened as `identifier` (`package.usdz[entry]`) and registered.
    static func openPackageEntry(package: String, entry: String, identifier: String) throws -> SdfLayerData {
        let archive: USDZArchive
        do { archive = try USDZArchive([UInt8](try Data(contentsOf: URL(fileURLWithPath: package)))) } catch {
            throw USDLayerError(errorDescription: "Failed to find or open layer at '\(identifier)'.")
        }
        guard let file = archive[entry] else { throw USDLayerError(errorDescription: "Failed to find or open layer at '\(identifier)'.") }
        let data = SdfLayerData(identifier: identifier, displayName: URL(fileURLWithPath: entry).lastPathComponent,
                                isAnonymous: false, filePath: identifier)
        try parse(Array(file.data), into: data, source: identifier)
        data.isDirty = false
        return SdfLayerData.registerOpened(data)
    }

    /// The path of a package's first file, which is its layer.
    static func packageFirstEntry(_ package: String) -> String? {
        guard let bytes = try? Data(contentsOf: URL(fileURLWithPath: package)), let archive = try? USDZArchive([UInt8](bytes)) else { return nil }
        return archive.entries.first?.path
    }

    private static func isPackage(_ path: String) -> Bool { URL(fileURLWithPath: path).pathExtension.lowercased() == "usdz" }

    private static func packageRefusal(_ action: String) -> String { action + " package usdz layer is not allowed through this API." }

    /// Writes `.usdc` as Crate and `.usda` as USDA; `.usd` in the format its layer was read in when it's the layer's
    /// own file, else as Crate, as OpenUSD does.
    static func write(_ data: SdfLayerData, to url: URL) throws {
        let ext = url.pathExtension.lowercased()
        let ownFile = data.filePath.map { URL(fileURLWithPath: $0).pathExtension.lowercased() == "usd" } ?? false
        let crate = ext == "usdc" || (ext == "usd" && (ownFile ? data.isCrate : true))
        let bytes: [UInt8]
        do { bytes = try encode(data, crate: crate) } catch let error as USDLayerError {
            throw USDLayerError(errorDescription: "Failed to write layer at '\(url.path)': \(error.errorDescription ?? "")")
        }
        do { try Data(bytes).write(to: url) } catch {
            throw USDLayerError(errorDescription: "Failed to write layer at '\(url.path)'.")
        }
    }

    /// A layer's file: Crate, or USDA.
    static func encode(_ data: SdfLayerData, crate: Bool) throws -> [UInt8] {
        crate ? try SdfCrateWriter.write(data) : Array(SdfTextWriter.write(data).utf8)
    }
}
