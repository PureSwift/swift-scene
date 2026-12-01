#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import SceneGraph

/// File-to-file conversion of the current scene pose. Writes only after encoding succeeds.
public enum SceneAssetConverter {
    /// Additional output codecs keyed by lowercase extension, without the dot.
    public typealias Encoder = (Scene) throws(SceneFormatError) -> [UInt8]
    /// An output codec that also writes files the output names, by path relative to it (a layer's textures).
    public typealias FileSetEncoder = (Scene) throws(SceneFormatError) -> (bytes: [UInt8], resources: [(path: String, data: [UInt8])])

    /// `skipsMissingTextures` loads a scene whose textures can't be read without them (SCN archives).
    public static func convert(from input: URL, to output: URL, overwrite: Bool = false,
                               geometryOnly: Bool = false, cameraAspectRatio: Float? = nil,
                               decoders: [String: SceneAssetFile.Decoder] = [:],
                               encoders: [String: Encoder] = [:],
                               fileSetEncoders: [String: FileSetEncoder] = [:],
                               resourceDecoders: [String: SceneAssetFile.ResourceDecoder] = [:],
                               skipsMissingTextures: Bool = false) throws {
        let input = input.standardizedFileURL.resolvingSymlinksInPath()
        let output = output.standardizedFileURL.resolvingSymlinksInPath()
        guard input != output else { throw SceneFormatError.unsupported("Input and output must be different files") }
        let format = output.pathExtension.lowercased()
        guard encoders[format] != nil || fileSetEncoders[format] != nil || ["glb", "3dmf", "3dm"].contains(format) else {
            throw SceneFormatError.unsupported("No encoder registered for .\(format)")
        }
        if !overwrite && FileManager.default.fileExists(atPath: output.path) {
            throw SceneFormatError.unsupported("Output already exists; use --force to replace it")
        }
        var file = SceneAssetFile(url: input, decoders: decoders, resourceDecoders: resourceDecoders)
        file.skipsMissingTextures = skipsMissingTextures
        let scene = try file.load()
        if geometryOnly {
            scene.rootNode.enumerateHierarchy { node, _ in node.camera = nil; node.light = nil }
        }
        let bytes: [UInt8]
        var resources: [(path: String, data: [UInt8])] = []
        if let encoder = fileSetEncoders[format] { (bytes, resources) = try encoder(scene) }
        else if let encoder = encoders[format] { bytes = try encoder(scene) }
        else if format == "glb" { bytes = try GLBEncoder(cameraAspectRatio: cameraAspectRatio).encodeScene(scene) }
        else { bytes = try ThreeDMFEncoder(encoding: .binary(.bigEndian)).encodeScene(scene) }
        if overwrite {
            try Data(bytes).write(to: output, options: .atomic)
        } else {
            // Publish a complete sibling file with a hard link: link creation is atomic and
            // fails if another writer creates the destination during encoding.
            let temporary = output.deletingLastPathComponent().appendingPathComponent(".scene-convert-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: temporary) }
            try Data(bytes).write(to: temporary, options: .withoutOverwriting)
            try FileManager.default.linkItem(at: temporary, to: output)
        }
        // The output's own files, relative to it, once it's written.
        for resource in resources {
            let url = output.deletingLastPathComponent().appendingPathComponent(resource.path).standardizedFileURL
            guard url.path.hasPrefix(output.deletingLastPathComponent().path + "/") else {
                throw SceneFormatError.unsupported("Output resource outside the output's directory: \(resource.path)")
            }
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(resource.data).write(to: url, options: overwrite ? .atomic : .withoutOverwriting)
        }
    }
}
