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

// Reading and writing layer files. Phase 2 of Docs/USDKitPlan.md: reading USDA and Crate into specs and writing
// them back is in progress, so these throw `USDKitError.unimplemented` but for creating a new, empty layer.

extension USDLayer {
    /// The file the layer reads from and saves to; nil for an anonymous layer.
    public var resolvedPath: FilePath? { data.filePath.map { FilePath($0) } }

    /// The open layer with this identifier, or the layer read from the file it names.
    public static func open(_ identifier: String, options: OpenOptions = []) throws -> USDLayer {
        if !options.createsNew, let open = find(identifier: identifier) { return open }
        if options.createsNew {
            let data = SdfLayerData(identifier: identifier, displayName: URL(fileURLWithPath: identifier).lastPathComponent,
                                    isAnonymous: false, filePath: identifier)
            do { try Data("#usda 1.0\n".utf8).write(to: URL(fileURLWithPath: identifier)) } catch {
                throw USDLayerError(errorDescription: "Failed to create layer at '\(identifier)'.")
            }
            SdfLayerData.register(data)
            return USDLayer(data: data)
        }
        throw USDKitError.unimplemented("USDLayer.open(_:options:)")
    }

    public func save() throws { throw USDKitError.unimplemented("USDLayer.save()") }
    public func reload() throws { throw USDKitError.unimplemented("USDLayer.reload()") }
    public func export(to url: URL) throws { throw USDKitError.unimplemented("USDLayer.export(to:)") }
    public func export(to path: FilePath) throws { throw USDKitError.unimplemented("USDLayer.export(to:)") }
    public func importContents(from string: String) throws { throw USDKitError.unimplemented("USDLayer.importContents(from:)") }
    public func importContents(from path: FilePath) throws { throw USDKitError.unimplemented("USDLayer.importContents(from:)") }
}
