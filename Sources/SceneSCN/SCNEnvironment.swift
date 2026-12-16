import Foundation
import SceneCore
import SceneFormats

/// What a background's or a lighting environment's contents hold: their images, and the map they make when they're a
/// cube map as SceneKit takes one.
struct EnvironmentContents {

    /// The property's `contentsVersion` they were read at.
    private var version = 0

    /// One image, or a cube's six; empty for a colour, or images that can't be read.
    private(set) var images: [ImageBuffer] = []

    private(set) var map: EnvironmentMap?

    /// How the map is turned in the world before any transform of the property's. The middle of SceneKit's latitude
    /// and longitude images looks along −x, where `EnvironmentMap`'s looks along −z.
    private(set) var rotation = Quaternion.identity

    /// Reads a property's contents, when they've been set since the last time. Images the other property holds too
    /// share its map, so its light is filtered once.
    mutating func read(_ property: SCNMaterialProperty, sharing other: EnvironmentContents) {
        // A property made from a scene's own background has contents that were never set.
        guard property.contentsVersion != version || (version == 0 && images.isEmpty) else { return }
        version = property.contentsVersion
        images = Self.images(property.contents)
        map = nil
        rotation = .identity
        guard !images.isEmpty else { return }
        if images == other.images {
            map = other.map
            rotation = other.rotation
        } else if images.count == 6 {
            map = EnvironmentMap(cubeFaces: images)
        } else if images[0].width == images[0].height * 2 {
            map = EnvironmentMap(image: images[0])
            rotation = Quaternion(angle: .pi / 2, around: SIMD3(0, 1, 0))
        } else {
            map = EnvironmentMap(cubeStrip: images[0])
        }
    }

    private static func images(_ contents: Any?) -> [ImageBuffer] {
        if let faces = contents as? [Any] {
            let images = faces.compactMap(image)
            return faces.count == 6 && images.count == 6 ? images : []
        }
        return image(contents).map { [$0] } ?? []
    }

    private static func image(_ contents: Any?) -> ImageBuffer? {
        guard case .texture(let source) = materialContents(contents) else { return nil }
        guard case .named(let name) = source else { return TextureImageLoader.load(source) }
        // As SceneKit takes a string: a file's path, or else a resource of the main bundle.
        if let image = TextureImageLoader.load(.path(name)) { return image }
        let file = name as NSString
        let type = file.pathExtension
        guard let path = Bundle.main.path(forResource: file.deletingPathExtension, ofType: type.isEmpty ? "png" : type) else {
            return nil
        }
        return TextureImageLoader.load(.path(path))
    }
}
