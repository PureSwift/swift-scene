import Foundation
import SceneArchive
import SceneCore
import SceneFormats
import SceneGraph

/// Bakes a scene: its textures written beside the archive as PNG or JPEG files, in `<name>_textures/`, and named by
/// their paths relative to it, then the scene archived. What reads the archive needs no format's decoder, and only
/// PNG and JPEG for its textures.
struct SceneBaker {

    /// The folder the textures go in, relative to the archive.
    let textureDirectory: String

    /// Whether a texture that can't be read is an error, rather than left off its material.
    let strict: Bool

    func bake(_ scene: Scene) throws(SceneFormatError) -> (bytes: [UInt8], resources: [(path: String, data: [UInt8])]) {
        var textures = TextureFiles(directory: textureDirectory, strict: strict)
        func bake(_ property: inout MaterialProperty) throws(SceneFormatError) {
            guard case .texture(let source) = property.contents else { return }
            // An asset catalog's name: whatever reads the archive resolves it, as it would have.
            if case .named = source { return }
            if let baked = try textures.file(for: source) {
                property.contents = .texture(.path(baked))
            } else {
                property.contents = .none
            }
        }
        var seen = Set<ObjectIdentifier>()
        var failure: SceneFormatError?
        scene.rootNode.enumerateHierarchy { node, stop in
            for material in node.geometry?.materials ?? [] where seen.insert(ObjectIdentifier(material)).inserted {
                var descriptor = material.descriptor
                do throws(SceneFormatError) {
                    try bake(&descriptor.diffuse)
                    try bake(&descriptor.ambient)
                    try bake(&descriptor.specular)
                    try bake(&descriptor.emission)
                    try bake(&descriptor.normal)
                    try bake(&descriptor.metalness)
                    try bake(&descriptor.roughness)
                    try bake(&descriptor.ambientOcclusion)
                    try bake(&descriptor.transparent)
                    try bake(&descriptor.custom)
                } catch {
                    failure = error
                    stop = true
                    return
                }
                material.descriptor = descriptor
            }
        }
        if let failure { throw failure }
        try bake(&scene.background)
        do {
            return (try scene.archive(), textures.resources)
        } catch {
            throw .unsupported(error.description)
        }
    }
}

/// Each texture once, as a file beside the archive.
private struct TextureFiles {

    let directory: String
    let strict: Bool
    private(set) var resources: [(path: String, data: [UInt8])] = []
    private var byPath: [String: String] = [:]
    private var byImage: [ImageBuffer: String] = [:]
    private var names: Set<String> = []

    init(directory: String, strict: Bool) {
        self.directory = directory
        self.strict = strict
    }

    /// The baked file's path relative to the archive; nil for a texture left off.
    mutating func file(for source: TextureSource) throws(SceneFormatError) -> String? {
        switch source {
        case .named(let name):
            return name
        case .image(let image):
            if let known = byImage[image] { return known }
            let path = add(name: "image\(byImage.count).png", data: try PNGEncoder.encode(image))
            byImage[image] = path
            return path
        case .path(let path):
            if let known = byPath[path] { return known }
            guard let bytes = try? [UInt8](Data(contentsOf: URL(fileURLWithPath: path))) else {
                if strict { throw .unsupported("Texture file can't be read: \(path)") }
                FileHandle.standardError.write(Data("scene-convert: left off a texture that can't be read: \(path)\n".utf8))
                return nil
            }
            let stem = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
            let baked: String
            // PNG and JPEG as they are; other images, such as HDR and EXR, made PNG.
            if bytes.starts(with: [0x89, 0x50, 0x4E, 0x47]) {
                baked = add(name: stem + ".png", data: bytes)
            } else if bytes.starts(with: [0xFF, 0xD8]) {
                baked = add(name: stem + ".jpg", data: bytes)
            } else {
                baked = add(name: stem + ".png", data: try PNGEncoder.encode(try TextureImageLoader.decodeImage(bytes)))
            }
            byPath[path] = baked
            return baked
        }
    }

    /// A file in the directory, under a name no other texture has.
    private mutating func add(name: String, data: [UInt8]) -> String {
        var unique = name
        var number = 2
        while names.contains(unique.lowercased()) {
            let url = URL(fileURLWithPath: name)
            unique = url.deletingPathExtension().lastPathComponent + "-\(number)." + url.pathExtension
            number += 1
        }
        names.insert(unique.lowercased())
        let path = directory + "/" + unique
        resources.append((path, data))
        return path
    }
}
