import Foundation
import SceneCore
import SceneFormats
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// A skybox and the light it gives, as RealityKit's `EnvironmentResource`: an equirectangular image, drawn behind a
/// view as `ARView.Environment.Background.skybox`, and lighting what's in front through
/// `ARView.Environment.lighting` or an `ImageBasedLightComponent`.
///
/// RealityKit compiles a `.skybox` folder's image into the app; here the folder is read at run time. Images are
/// Radiance `.hdr` or OpenEXR `.exr`, for light brighter than white, or PNG or JPEG, read as sRGB. Where RealityKit
/// takes a `CGImage`, this takes an `ImageBuffer`.
public final class EnvironmentResource: Resource, @unchecked Sendable {

    public let name: String

    let map: EnvironmentMap

    /// What's drawn behind a scene, when it isn't what lights it.
    private var background: EnvironmentMap?

    var sky: EnvironmentMap { background ?? map }

    private let lock = NSLock()
    private var cube: TextureResource?

    init(name: String, map: EnvironmentMap) {
        self.name = name
        self.map = map
    }

    convenience init(name: String, image: ImageBuffer) {
        self.init(name: name, map: EnvironmentMap(image: image))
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
    /// How an environment is made. The sampling quality, the size of its reflections and its compression are kept: light
    /// is filtered from the whole image here.
    public struct CreateOptions: Hashable, Sendable {

        public enum SamplingQuality: Hashable, Sendable {
            case fast, normal, high, veryHigh
        }

        public var skyboxMode: SkyboxMode = .preserve
        public var samplingQuality: SamplingQuality
        public var specularCubeDimension: Int?
        public var compression: Compression

        public init(samplingQuality: SamplingQuality = .fast, specularCubeDimension: Int? = nil, compression: Compression = .default) {
            self.samplingQuality = samplingQuality
            self.specularCubeDimension = specularCubeDimension
            self.compression = compression
        }

        public init(skyboxMode: SkyboxMode, samplingQuality: SamplingQuality = .fast, specularCubeDimension: Int? = nil,
                    compression: Compression = .default) {
            self.init(samplingQuality: samplingQuality, specularCubeDimension: specularCubeDimension, compression: compression)
            self.skyboxMode = skyboxMode
        }
    }

    /// Whether an environment keeps the image it's made from, to draw behind a scene. It's always kept here.
    public struct SkyboxMode: Hashable, Sendable {
        private let keeps: Bool

        public static var discard: SkyboxMode { SkyboxMode(keeps: false) }
        public static var preserve: SkyboxMode { SkyboxMode(keeps: true) }
    }

    public typealias Compression = TextureResource.Compression

    public convenience init(equirectangular image: ImageBuffer, withName name: String? = nil, options: CreateOptions) throws {
        try self.init(equirectangular: image, withName: name)
    }

    /// An environment of a cube texture's faces.
    public convenience init(cube cubeTexture: TextureResource, options: CreateOptions) throws {
        let faces = cubeTexture.images
        guard cubeTexture.textureType == .typeCube, let map = EnvironmentMap(cubeFaces: faces, isWorldAligned: true) else {
            throw RealityKitError.unreadable("A texture that isn't a cube")
        }
        self.init(name: "", map: map)
        cube = cubeTexture
    }

    /// An environment of cubes made already. What's reflected is drawn, and lights surfaces that aren't glossy too: the
    /// diffuse cube is kept, as light is filtered here.
    public convenience init(skybox skyboxTexture: TextureResource?, specular specularTexture: TextureResource,
                            diffuse diffuseTexture: TextureResource) throws {
        guard diffuseTexture.textureType == .typeCube else { throw RealityKitError.unreadable("A texture that isn't a cube") }
        try self.init(cube: specularTexture, options: CreateOptions())
        if let skyboxTexture {
            guard let sky = EnvironmentMap(cubeFaces: skyboxTexture.images, isWorldAligned: true) else {
                throw RealityKitError.unreadable("A texture that isn't a cube")
            }
            background = sky
            cube = skyboxTexture
        }
    }

    public convenience init(named name: String, in bundle: Bundle? = nil, skyboxMode: SkyboxMode) async throws {
        try await self.init(named: name, in: bundle)
    }

    #if canImport(CoreGraphics)
    public convenience init(equirectangular cgImage: CGImage, options: CreateOptions) async throws {
        try self.init(equirectangular: ImageBuffer(cgImage, semantic: .hdrColor))
    }

    public convenience init(equirectangular cgImage: CGImage, options: CreateOptions) throws {
        try self.init(equirectangular: ImageBuffer(cgImage, semantic: .hdrColor))
    }

    public convenience init(equirectangular cgImage: CGImage, withName resourceName: String? = nil) async throws {
        try self.init(equirectangular: ImageBuffer(cgImage, semantic: .hdrColor), withName: resourceName)
    }

    public static func generate(fromEquirectangular cgImage: CGImage, withName resourceName: String? = nil) throws -> EnvironmentResource {
        try EnvironmentResource(equirectangular: ImageBuffer(cgImage, semantic: .hdrColor), withName: resourceName)
    }
    #endif

    /// What's drawn behind a scene, as a cube's faces.
    public var skybox: TextureResource {
        lock.lock()
        defer { lock.unlock() }
        if let cube { return cube }
        let image = sky.image
        let made = TextureResource(TextureResource.Storage(CubeFaces.make(from: image, size: max(image.width / 4, 1)), type: .typeCube,
                                                           options: .init(semantic: .hdrColor)), semantic: .hdrColor)
        cube = made
        return made
    }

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
