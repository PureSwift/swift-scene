#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import SceneGraph

/// Local asset loading with dependency tracking for editors and hot-reloading viewers.
public final class SceneAssetFile {
    /// Per-file decoder extensions, keyed by lowercase extension without a dot.
    /// Custom decoders take precedence over built-in codecs and do not resolve external resources.
    public typealias Decoder = ([UInt8]) throws(SceneFormatError) -> Scene
    /// Resource-aware codecs receive the file-relative loader, which records dependencies.
    public typealias ResourceDecoder = ([UInt8], @escaping SceneResourceLoader) throws(SceneFormatError) -> Scene
    public let url: URL
    public private(set) var dependencies: Set<URL> = []
    private let resourceDecoders: [String: ResourceDecoder]
    private let decoders: [String: Decoder]
    /// Load an SCN archive whose textures can't be read without them.
    public var skipsMissingTextures = false

    public init(url: URL, decoders: [String: Decoder] = [:], resourceDecoders: [String: ResourceDecoder] = [:]) {
        self.url = url.standardizedFileURL
        self.decoders = decoders
        self.resourceDecoders = resourceDecoders
    }

    public func load() throws(SceneFormatError) -> Scene {
        dependencies = [url]
        let bytes = try read(url)
        if let decoder = decoders[url.pathExtension.lowercased()] { return try decoder(bytes) }
        let loader: SceneResourceLoader = { [self] uri in
            guard let reference = URL(string: uri, relativeTo: url), reference.isFileURL else {
                throw SceneFormatError.unsupported("Only local file resources are supported: \(uri)")
            }
            return try read(reference.standardizedFileURL)
        }
        if let decoder = resourceDecoders[url.pathExtension.lowercased()] { return try decoder(bytes, loader) }
        switch url.pathExtension.lowercased() {
        case "3dmf", "3dm": return try ThreeDMFDecoder().decodeScene(bytes)
        case "gltf", "glb": return try GLTFDecoder(resourceLoader: loader).decodeScene(bytes)
        case "dae": return try ColladaDecoder(resourceLoader: loader).decodeScene(bytes)
        case "scn":
            var decoder = SCNArchiveDecoder(resourceLoader: loader)
            decoder.skipsMissingTextures = skipsMissingTextures
            decoder.sourcePath = url.lastPathComponent.percentEncoded(allowing: .urlPath)
            return try decoder.decodeScene(bytes)
        case "obj":
            return try WavefrontOBJDecoder(baseDirectory: url.deletingLastPathComponent().path,
                materialLibraryLoader: { [self] path in try? read(URL(fileURLWithPath: path)) }).decodeScene(bytes)
        case "ply": return try PLYDecoder().decodeScene(bytes)
        case "stl": return try STLDecoder().decodeScene(bytes)
        default: throw .unsupported("No decoder for .\(url.pathExtension)")
        }
    }

    /// Records texture dependencies resolved lazily by a renderer, including OBJ material maps.
    public func readTexture(_ path: String) -> [UInt8]? { try? read(URL(fileURLWithPath: path)) }

    private func read(_ url: URL) throws(SceneFormatError) -> [UInt8] {
        dependencies.insert(url.standardizedFileURL)
        do { return [UInt8](try Data(contentsOf: url)) }
        catch { throw .malformed("Cannot read \(url.path): \(error)", offset: nil) }
    }
}
