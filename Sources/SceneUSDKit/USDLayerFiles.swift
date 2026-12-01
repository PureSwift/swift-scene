#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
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
// and `SdfCrateWriter`. USDZ packages aren't done yet.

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
            // A new `.usd` layer is Crate, OpenUSD's default format.
            data.isCrate = URL(fileURLWithPath: identifier).pathExtension.lowercased() == "usd"
            try write(data, to: URL(fileURLWithPath: identifier))
        } else {
            try read(URL(fileURLWithPath: identifier), into: data)
        }
        data.isDirty = false
        SdfLayerData.register(data)
        return USDLayer(data: data)
    }

    /// Writes the layer to its file.
    public func save() throws {
        guard let path = data.filePath else { throw USDLayerError(errorDescription: "Cannot save anonymous layer '\(identifier)'.") }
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
    public func export(to url: URL) throws { try Self.write(data, to: url) }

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

    private static func parse(_ bytes: [UInt8], into data: SdfLayerData, source: String) throws {
        if bytes.starts(with: Array("PXR-USDC".utf8)) {
            do { try SdfCrateReader.read(bytes, into: data) } catch let error as USDLayerError { throw error } catch {
                throw USDLayerError(errorDescription: "Failed to read layer '\(source)': \(error)")
            }
            data.isCrate = true
            return
        }
        if bytes.starts(with: [0x50, 0x4b, 3, 4]) { throw USDKitError.unimplemented("Reading USDZ layers") }
        do { try SdfTextReader.read(bytes, into: data) } catch let error as USDLayerError {
            throw USDLayerError(errorDescription: "Failed to read layer '\(source)': \(error.errorDescription ?? "")")
        } catch {
            throw USDLayerError(errorDescription: "Failed to read layer '\(source)': \(error)")
        }
    }

    /// Writes `.usdc` as Crate and `.usda` as USDA; `.usd` in the format its layer was read in when it's the layer's
    /// own file, else as Crate, as OpenUSD does.
    private static func write(_ data: SdfLayerData, to url: URL) throws {
        let ext = url.pathExtension.lowercased()
        if ext == "usdz" { throw USDKitError.unimplemented("Writing .usdz layers") }
        let ownFile = data.filePath.map { URL(fileURLWithPath: $0).pathExtension.lowercased() == "usd" } ?? false
        let crate = ext == "usdc" || (ext == "usd" && (ownFile ? data.isCrate : true))
        let bytes: [UInt8]
        do { bytes = crate ? try SdfCrateWriter.write(data) : Array(SdfTextWriter.write(data).utf8) } catch let error as USDLayerError {
            throw USDLayerError(errorDescription: "Failed to write layer at '\(url.path)': \(error.errorDescription ?? "")")
        }
        do { try Data(bytes).write(to: url) } catch {
            throw USDLayerError(errorDescription: "Failed to write layer at '\(url.path)'.")
        }
    }
}
