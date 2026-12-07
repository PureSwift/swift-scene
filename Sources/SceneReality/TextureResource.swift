import Foundation
import SceneCore
import SceneFormats

/// An image materials read, as RealityKit's `TextureResource`. Images are `ImageBuffer`s here, where RealityKit takes
/// a `CGImage`; replacing one changes every material that uses it.
public final class TextureResource: @unchecked Sendable {

    /// What a texture's pixels mean, as RealityKit's `TextureResource.Semantic`.
    public enum Semantic: Sendable {
        case color
        case hdrColor
        case normal
        case raw
        case scalar
    }

    /// How to make a texture, as RealityKit's `TextureResource.CreateOptions`.
    public struct CreateOptions: Sendable {
        public var semantic: Semantic?
        /// Kept: the backends make their own mipmaps.
        public var mipmapsMode: MipmapsMode = .allocateAndGenerateAll

        public init(semantic: Semantic?) {
            self.semantic = semantic
        }

        public init(semantic: Semantic?, mipmapsMode: MipmapsMode) {
            self.semantic = semantic
            self.mipmapsMode = mipmapsMode
        }
    }

    public enum MipmapsMode: Sendable {
        case none
        case allocateAll
        case allocateAndGenerateAll
    }

    private let lock = NSLock()
    private var storedImage: ImageBuffer
    /// Whether every pixel of the image is opaque, found once for each image: materials ask each frame.
    private var storedIsOpaque: Bool?
    public let semantic: Semantic?

    /// The image its materials draw.
    public var image: ImageBuffer {
        lock.lock()
        defer { lock.unlock() }
        return storedImage
    }

    /// Whether every pixel of the image is opaque, so materials drawing it needn't blend.
    var isOpaque: Bool {
        lock.lock()
        defer { lock.unlock() }
        if let storedIsOpaque { return storedIsOpaque }
        let isOpaque = storedImage.isOpaque
        storedIsOpaque = isOpaque
        return isOpaque
    }

    public var width: Int { image.width }
    public var height: Int { image.height }

    init(image: ImageBuffer, semantic: Semantic?) {
        storedImage = image
        self.semantic = semantic
    }

    /// Reads a PNG or JPEG file.
    public convenience init(contentsOf url: URL, withName name: String? = nil, options: CreateOptions? = nil) throws {
        let bytes = [UInt8](try Data(contentsOf: url))
        try self.init(image: TextureImageLoader.decodeImage(bytes), semantic: options?.semantic)
    }

    /// Reads an image from a bundle by name, with or without its extension: PNG, then JPEG.
    public convenience init(named name: String, in bundle: Bundle? = nil, options: CreateOptions? = nil) throws {
        let bundle = bundle ?? .main
        let file = name as NSString
        let url = file.pathExtension.isEmpty
            ? bundle.url(forResource: name, withExtension: "png") ?? bundle.url(forResource: name, withExtension: "jpg")
            : bundle.url(forResource: file.deletingPathExtension, withExtension: file.pathExtension)
        guard let url else { throw RealityKitError.resourceNotFound(name) }
        try self.init(contentsOf: url, withName: name, options: options)
    }

    /// The deprecated synchronous loader.
    public static func load(named name: String, in bundle: Bundle? = nil) throws -> TextureResource {
        try TextureResource(named: name, in: bundle)
    }

    public static func load(contentsOf url: URL, withName name: String? = nil) throws -> TextureResource {
        try TextureResource(contentsOf: url, withName: name)
    }

    /// A texture of an image in memory.
    public static func generate(from image: ImageBuffer, withName name: String? = nil,
                                options: CreateOptions) throws -> TextureResource {
        TextureResource(image: image, semantic: options.semantic)
    }

    /// Changes the image every material using the texture draws.
    public func replace(withImage image: ImageBuffer, options: CreateOptions) throws {
        lock.lock()
        defer { lock.unlock() }
        storedImage = image
        storedIsOpaque = nil
    }
}

/// What can go wrong loading a resource.
public enum RealityKitError: Error, Equatable {
    case resourceNotFound(String)
    case invalidMesh(String)
    case unreadable(String)
}
