import Foundation
import SceneCore
import SceneFormats

/// A skybox and the light it gives, as RealityKit's `EnvironmentResource`: an equirectangular image, drawn behind a
/// view as `ARView.Environment.Background.skybox`, and lighting what's in front through
/// `ARView.Environment.lighting` or an `ImageBasedLightComponent`.
///
/// RealityKit compiles a `.skybox` folder's image into the app; here the folder is read at run time. Images are
/// Radiance `.hdr` or OpenEXR `.exr`, for light brighter than white, or PNG or JPEG, read as sRGB. Where RealityKit
/// takes a `CGImage`, this takes an `ImageBuffer`.
public final class EnvironmentResource: @unchecked Sendable {

    public let name: String

    let map: EnvironmentMap

    init(name: String, image: ImageBuffer) {
        self.name = name
        map = EnvironmentMap(image: image)
    }

    /// The image extensions read, in the order a name without one tries them.
    static let imageExtensions = ["exr", "hdr", "png", "jpg", "jpeg"]

    /// An environment from a bundle: a `name.skybox` folder's image, or an image file `name`, with or without its
    /// extension.
    public convenience init(named name: String, in bundle: Bundle? = nil) async throws {
        try self.init(contentsOf: Self.url(named: name, in: bundle ?? .main), withName: name)
    }

    /// The deprecated synchronous loader.
    public static func load(named name: String, in bundle: Bundle? = nil) throws -> EnvironmentResource {
        try EnvironmentResource(contentsOf: url(named: name, in: bundle ?? .main), withName: name)
    }

    /// An environment from an image file, or from a `.skybox` folder's image.
    public static func load(contentsOf url: URL, withName name: String? = nil) throws -> EnvironmentResource {
        try EnvironmentResource(contentsOf: url, withName: name)
    }

    convenience init(contentsOf url: URL, withName name: String?) throws {
        let file = try Self.imageFile(at: url)
        let bytes = [UInt8](try Data(contentsOf: file))
        let image: ImageBuffer
        do {
            image = try TextureImageLoader.decodeImage(bytes)
        } catch {
            throw RealityKitError.unreadable("\(file.lastPathComponent): \(error)")
        }
        self.init(name: name ?? url.deletingPathExtension().lastPathComponent, image: image)
    }

    /// An environment of an equirectangular image in memory: every heading across, from behind round to behind, with
    /// straight ahead (−z) in the middle; up at the top.
    public convenience init(equirectangular image: ImageBuffer, withName name: String? = nil) throws {
        guard image.width > 0, image.height > 0 else { throw RealityKitError.unreadable("An empty image") }
        self.init(name: name ?? "", image: image)
    }

    /// The deprecated generator, as RealityKit names it.
    public static func generate(fromEquirectangular image: ImageBuffer, withName name: String? = nil) throws -> EnvironmentResource {
        try EnvironmentResource(equirectangular: image, withName: name)
    }

    /// Where a name's environment is in a bundle.
    static func url(named name: String, in bundle: Bundle) throws -> URL {
        let file = name as NSString
        if !file.pathExtension.isEmpty,
           let url = bundle.url(forResource: file.deletingPathExtension, withExtension: file.pathExtension) {
            return url
        }
        for ext in ["skybox"] + imageExtensions {
            if let url = bundle.url(forResource: name, withExtension: ext) { return url }
        }
        throw RealityKitError.resourceNotFound(name)
    }

    /// The image a URL names: itself, or for a folder, the first image in it by name.
    static func imageFile(at url: URL) throws -> URL {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            throw RealityKitError.resourceNotFound(url.lastPathComponent)
        }
        guard isDirectory.boolValue else { return url }
        let contents = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        guard let image = contents.first(where: { imageExtensions.contains($0.pathExtension.lowercased()) }) else {
            throw RealityKitError.resourceNotFound("an image in \(url.lastPathComponent)")
        }
        return image
    }
}
