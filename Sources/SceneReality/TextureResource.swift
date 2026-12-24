import Foundation
import SceneCore
import SceneFormats
#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if canImport(Metal)
import Metal
#endif

/// An image, or several, that materials draw, as RealityKit's `TextureResource`. Where RealityKit takes a `CGImage`, this
/// takes an `ImageBuffer` too, for platforms without Core Graphics. Replacing one changes every material that uses it.
///
/// Materials draw the first of an array's or a 3D texture's images; cubes make environments. Compression is kept but
/// not done, and the mipmaps the backends draw are their own.
public final class TextureResource: Resource, Equatable, @unchecked Sendable {

    /// Whether they're one texture, not whether they look the same.
    public static func == (lhs: TextureResource, rhs: TextureResource) -> Bool { lhs === rhs }

    /// What a texture's values mean.
    public enum Semantic: Hashable, Sendable, Codable {
        case color
        case hdrColor
        case normal
        case raw
        case scalar
    }

    /// How a texture's values could be packed. Kept: they're drawn unpacked.
    public struct Compression: Hashable, Sendable, Codable {

        public enum ASTCBlockSize: Hashable, Sendable, Codable {
            case block4x4, block5x4, block5x5, block6x5, block6x6, block8x5, block8x6, block8x8
            case block10x5, block10x6, block10x8, block10x10, block12x10, block12x12
        }

        public enum ASTCQuality: Hashable, Sendable, Codable {
            case fast, normal, high, exhaustive
        }

        private enum Kind: Hashable, Codable { case `default`, none, astc(ASTCBlockSize, ASTCQuality) }

        private var kind: Kind

        private enum CodingKeys: String, CodingKey { case kind = "type" }

        public static var `default`: Compression { Compression(kind: .default) }
        public static var none: Compression { Compression(kind: .none) }

        public static func astc(blockSize: ASTCBlockSize, quality: ASTCQuality) -> Compression {
            Compression(kind: .astc(blockSize, quality))
        }
    }

    public struct CreateOptions: Sendable, Codable {
        public var semantic: Semantic?
        public var compression: Compression = .default
        public var mipmapsMode: MipmapsMode = .allocateAndGenerateAll

        private enum CodingKeys: String, CodingKey { case semantic, compression, mipmapsMode, reduceMemoryPeakInternal }

        public init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            semantic = try values.decodeIfPresent(Semantic.self, forKey: .semantic)
            compression = try values.decode(Compression.self, forKey: .compression)
            mipmapsMode = try values.decode(MipmapsMode.self, forKey: .mipmapsMode)
        }

        public func encode(to encoder: any Encoder) throws {
            var values = encoder.container(keyedBy: CodingKeys.self)
            try values.encodeIfPresent(semantic, forKey: .semantic)
            try values.encode(compression, forKey: .compression)
            try values.encode(mipmapsMode, forKey: .mipmapsMode)
            // RealityKit can't read them without it.
            try values.encode(false, forKey: .reduceMemoryPeakInternal)
        }

        public init(semantic: Semantic?) {
            self.semantic = semantic
        }

        public init(semantic: Semantic?, mipmapsMode: MipmapsMode) {
            self.semantic = semantic
            self.mipmapsMode = mipmapsMode
        }

        public init(semantic: Semantic?, compression: Compression, mipmapsMode: MipmapsMode = .allocateAndGenerateAll) {
            self.semantic = semantic
            self.compression = compression
            self.mipmapsMode = mipmapsMode
        }
    }

    public enum MipmapsMode: Hashable, Sendable, Codable {
        case none
        case allocateAll
        case allocateAndGenerateAll
    }

    public typealias SamplingQuality = EnvironmentResource.CreateOptions.SamplingQuality

    /// What a texture holds at once, so changing it is one change.
    struct Storage {
        /// One for a 2D texture, six for a cube, one for each of an array's slices or a 3D texture's depths.
        var images: [ImageBuffer]
        var type = MTLTextureType.type2D
        var mipmapLevelCount = 1
        var pixelFormat = MTLPixelFormat.rgba8Unorm

        init(_ images: [ImageBuffer], type: MTLTextureType = .type2D, options: CreateOptions) {
            self.images = images
            self.type = type
            mipmapLevelCount = options.mipmapsMode == .none ? 1 : TextureResource.mipmaps(images[0].width, images[0].height)
            pixelFormat = switch (images[0].format, options.semantic) {
            case (.rgba32Float, _): .rgba32Float
            case (_, .color), (_, .hdrColor), (_, nil): .rgba8Unorm_srgb
            case (_, .scalar): .r8Unorm
            default: .rgba8Unorm
            }
        }
    }

    private let lock = NSLock()
    private var storage: Storage
    private var storedIsOpaque: Bool?

    /// What it's read from before each use, when that's changed: a low-level texture, or a queue's last drawable.
    private var source: (any TextureSourceFollowing)?

    /// What its values mean; nil when it wasn't said.
    public let semantic: Semantic?

    func read<T>(_ path: (Storage) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        if let new = source?.changedStorage() {
            storage = new
            storedIsOpaque = nil
        }
        return path(storage)
    }

    func store(_ new: Storage, following source: (any TextureSourceFollowing)? = nil) {
        lock.lock()
        defer { lock.unlock() }
        storage = new
        storedIsOpaque = nil
        self.source = source
    }

    func follow(_ source: any TextureSourceFollowing) {
        lock.lock()
        defer { lock.unlock() }
        self.source = source
    }

    var following: (any TextureSourceFollowing)? {
        lock.lock()
        defer { lock.unlock() }
        return source
    }

    /// The image the backends draw: an array's, cube's or 3D texture's first.
    public var image: ImageBuffer { read { $0.images[0] } }

    /// Where a channel's read from.
    enum ChannelSource: Hashable {
        case none, all, channel(Int)
    }

    private var rearranged: [[ChannelSource]: (of: ImageBuffer, image: ImageBuffer)] = [:]

    /// The image with each of red, green, blue and alpha read from somewhere else, made once.
    func image(reading sources: [ChannelSource]) -> ImageBuffer {
        let image = image
        lock.lock()
        defer { lock.unlock() }
        if let known = rearranged[sources], known.of == image { return known.image }
        let made = image.reading(sources)
        rearranged[sources] = (image, made)
        return made
    }

    private var stack: (of: [ImageBuffer], image: ImageBuffer)?

    /// Every slice, face or depth, one below another, made once.
    var stacked: ImageBuffer {
        let images = images
        guard images.count > 1 else { return images[0] }
        lock.lock()
        defer { lock.unlock() }
        if let stack, stack.of == images { return stack.image }
        let first = images[0], row = first.width * first.format.bytesPerPixel
        var pixels: [UInt8] = []
        pixels.reserveCapacity(row * first.height * images.count)
        for image in images {
            for y in 0..<image.height { pixels += image.pixels[(y * image.bytesPerRow)..<(y * image.bytesPerRow + row)] }
        }
        let made = ImageBuffer(width: first.width, height: first.height * images.count, format: first.format, pixels: pixels)
        stack = (images, made)
        return made
    }

    /// Every slice, face or depth.
    var images: [ImageBuffer] { read(\.images) }

    /// Whether no pixel lets anything through, worked out once.
    var isOpaque: Bool {
        let image = image
        lock.lock()
        defer { lock.unlock() }
        if let storedIsOpaque { return storedIsOpaque }
        let isOpaque = image.isOpaque
        storedIsOpaque = isOpaque
        return isOpaque
    }

    public var width: Int { image.width }
    public var height: Int { image.height }
    public var depth: Int { read { $0.type == .type3D ? $0.images.count : 1 } }
    public var arrayLength: Int { read { $0.type == .type2DArray ? $0.images.count : 1 } }
    public var mipmapLevelCount: Int { read(\.mipmapLevelCount) }
    public var textureType: MTLTextureType { read(\.type) }
    public var pixelFormat: MTLPixelFormat { read(\.pixelFormat) }

    /// How many levels halve an image down to one pixel.
    static func mipmaps(_ width: Int, _ height: Int) -> Int {
        Int.bitWidth - max(width, height, 1).leadingZeroBitCount
    }

    init(_ storage: Storage, semantic: Semantic?) {
        self.storage = storage
        self.semantic = semantic
    }

    convenience init(image: ImageBuffer, semantic: Semantic?) {
        self.init(Storage([image], options: CreateOptions(semantic: semantic)), semantic: semantic)
    }

    // MARK: Files

    /// A texture from an image file: PNG, JPEG, Radiance, OpenEXR, or another `TextureImageLoader` reads.
    public convenience init(contentsOf url: URL, withName name: String? = nil, options: CreateOptions? = nil) throws {
        let bytes = [UInt8](try Data(contentsOf: url)), options = options ?? CreateOptions(semantic: nil)
        self.init(Storage([try TextureImageLoader.decodeImage(bytes)], options: options), semantic: options.semantic)
    }

    /// A texture from an image in a bundle, the app's own unless one's given. Its extension can be left out for a PNG or
    /// a JPEG.
    public convenience init(named name: String, in bundle: Bundle? = nil, options: CreateOptions? = nil) throws {
        let bundle = bundle ?? .main
        let file = name as NSString
        let url = file.pathExtension.isEmpty
            ? bundle.url(forResource: name, withExtension: "png") ?? bundle.url(forResource: name, withExtension: "jpg")
            : bundle.url(forResource: file.deletingPathExtension, withExtension: file.pathExtension)
        guard let url else { throw RealityKitError.resourceNotFound(name) }
        try self.init(contentsOf: url, withName: name, options: options)
    }

    public convenience init(contentsOf url: URL, withName resourceName: String? = nil) async throws {
        try self.init(contentsOf: url, withName: resourceName, options: nil)
    }

    public convenience init(named name: String, in bundle: Bundle? = nil) async throws {
        try self.init(named: name, in: bundle, options: nil)
    }

    public static func load(named name: String, in bundle: Bundle? = nil) throws -> TextureResource {
        try TextureResource(named: name, in: bundle)
    }

    public static func load(named name: String, in bundle: Bundle? = nil, options: CreateOptions) throws -> TextureResource {
        try TextureResource(named: name, in: bundle, options: options)
    }

    public static func load(contentsOf url: URL, withName name: String? = nil) throws -> TextureResource {
        try TextureResource(contentsOf: url, withName: name)
    }

    public static func load(contentsOf url: URL, withName resourceName: String? = nil, options: CreateOptions) throws -> TextureResource {
        try TextureResource(contentsOf: url, withName: resourceName, options: options)
    }

    // MARK: Images

    public static func generate(from image: ImageBuffer, withName name: String? = nil,
                                options: CreateOptions) throws -> TextureResource {
        try TextureResource(image: image, withName: name, options: options)
    }

    public convenience init(image: ImageBuffer, withName resourceName: String? = nil, options: CreateOptions) throws {
        self.init(Storage(try Self.checked([image]), options: options), semantic: options.semantic)
    }

    /// A cube of six square images of one size: +x, −x, +y, −y, +z and −z, each as Metal samples it.
    public static func cube(slices: [ImageBuffer], named resourceName: String? = nil, options: CreateOptions) throws -> TextureResource {
        let slices = try checked(slices)
        guard slices.count == 6, slices[0].width == slices[0].height else {
            throw RealityKitError.unreadable("A cube of \(slices.count) images \(slices[0].width) by \(slices[0].height)")
        }
        return TextureResource(Storage(slices, type: .typeCube, options: options), semantic: options.semantic)
    }

    public static func texture2DArray(slices: [ImageBuffer], named resourceName: String? = nil,
                                      options: CreateOptions) throws -> TextureResource {
        TextureResource(Storage(try checked(slices), type: .type2DArray, options: options), semantic: options.semantic)
    }

    public static func texture3D(slices: [ImageBuffer], named resourceName: String? = nil,
                                 options: CreateOptions) throws -> TextureResource {
        TextureResource(Storage(try checked(slices), type: .type3D, options: options), semantic: options.semantic)
    }

    /// A cube from one image of its faces: six in a row or a column, or a cross four wide and three high, whose middle row
    /// is +x, −z, −x and +z, with +y above −z and −y below it.
    public convenience init(cubeFromImage image: ImageBuffer, named resourceName: String? = nil, options: CreateOptions) throws {
        let (w, h) = (image.width, image.height)
        let size: Int, places: [(Int, Int)]
        if w == h * 6 {
            (size, places) = (h, (0..<6).map { ($0, 0) })
        } else if h == w * 6 {
            (size, places) = (w, (0..<6).map { (0, $0) })
        } else if w % 4 == 0, w / 4 * 3 == h {
            (size, places) = (w / 4, [(0, 1), (2, 1), (1, 0), (1, 2), (3, 1), (1, 1)])
        } else {
            throw RealityKitError.unreadable("\(w) by \(h) isn't six faces of a cube")
        }
        guard size > 0 else { throw RealityKitError.unreadable("An empty image") }
        let faces = places.map { image.cropped(x: $0.0 * size, y: $0.1 * size, width: size, height: size) }
        self.init(Storage(faces, type: .typeCube, options: options), semantic: options.semantic)
    }

    /// A cube from an image of everything around, its middle at −z. Its faces are a quarter as wide as the image unless
    /// it's said; the quality is kept, and each pixel blended from the nearest four.
    public convenience init(cubeFromEquirectangular image: ImageBuffer, named resourceName: String? = nil,
                            quality: SamplingQuality = .fast, faceSize: Int? = nil, options: CreateOptions) throws {
        let image = try Self.checked([image])[0]
        let faces = CubeFaces.make(from: image, size: faceSize ?? max(image.width / 4, 1))
        self.init(Storage(faces, type: .typeCube, options: options), semantic: options.semantic)
    }

    private static func checked(_ images: [ImageBuffer]) throws -> [ImageBuffer] {
        guard let first = images.first, first.width > 0, first.height > 0,
              images.allSatisfy({ $0.width == first.width && $0.height == first.height }) else {
            throw RealityKitError.unreadable("Images that are empty or of different sizes")
        }
        return images
    }

    /// Replaces the image, for every material using the texture.
    public func replace(withImage image: ImageBuffer, options: CreateOptions) throws {
        store(Storage(try Self.checked([image]), options: options))
    }

    #if canImport(CoreGraphics)
    public convenience init(image cgImage: CGImage, withName resourceName: String? = nil, options: CreateOptions) async throws {
        try self.init(image: ImageBuffer(cgImage, semantic: options.semantic), withName: resourceName, options: options)
    }

    public static func generate(from cgImage: CGImage, withName resourceName: String? = nil,
                                options: CreateOptions) throws -> TextureResource {
        try TextureResource(image: ImageBuffer(cgImage, semantic: options.semantic), withName: resourceName, options: options)
    }

    #if os(tvOS)
    /// What tvOS alone has by this name; elsewhere it's `init(image:withName:options:)`.
    public static func generate(from cgImage: CGImage, named resourceName: String? = nil,
                                options: CreateOptions) async throws -> TextureResource {
        try await TextureResource(image: cgImage, withName: resourceName, options: options)
    }
    #endif

    public static func cube(slices: [CGImage], named resourceName: String? = nil, options: CreateOptions) async throws -> TextureResource {
        try cube(slices: slices.map { try ImageBuffer($0, semantic: options.semantic) }, named: resourceName, options: options)
    }

    public static func texture2DArray(slices: [CGImage], named resourceName: String? = nil,
                                      options: CreateOptions) async throws -> TextureResource {
        try texture2DArray(slices: slices.map { try ImageBuffer($0, semantic: options.semantic) }, named: resourceName, options: options)
    }

    public static func texture3D(slices: [CGImage], named resourceName: String? = nil,
                                 options: CreateOptions) async throws -> TextureResource {
        try texture3D(slices: slices.map { try ImageBuffer($0, semantic: options.semantic) }, named: resourceName, options: options)
    }

    public convenience init(cubeFromImage cgImage: CGImage, named resourceName: String? = nil, options: CreateOptions) async throws {
        try self.init(cubeFromImage: ImageBuffer(cgImage, semantic: options.semantic), named: resourceName, options: options)
    }

    public convenience init(cubeFromEquirectangular cgImage: CGImage, named resourceName: String? = nil,
                            quality: SamplingQuality = .fast, faceSize: Int? = nil, options: CreateOptions) async throws {
        try self.init(cubeFromEquirectangular: ImageBuffer(cgImage, semantic: options.semantic), named: resourceName,
                      quality: quality, faceSize: faceSize, options: options)
    }

    public convenience init(image cgImage: CGImage, withName resourceName: String? = nil, options: CreateOptions) throws {
        try self.init(image: ImageBuffer(cgImage, semantic: options.semantic), withName: resourceName, options: options)
    }

    public static func cube(slices: [CGImage], named resourceName: String? = nil, options: CreateOptions) throws -> TextureResource {
        try cube(slices: slices.map { try ImageBuffer($0, semantic: options.semantic) }, named: resourceName, options: options)
    }

    public static func texture2DArray(slices: [CGImage], named resourceName: String? = nil,
                                      options: CreateOptions) throws -> TextureResource {
        try texture2DArray(slices: slices.map { try ImageBuffer($0, semantic: options.semantic) }, named: resourceName, options: options)
    }

    public static func texture3D(slices: [CGImage], named resourceName: String? = nil,
                                 options: CreateOptions) throws -> TextureResource {
        try texture3D(slices: slices.map { try ImageBuffer($0, semantic: options.semantic) }, named: resourceName, options: options)
    }

    public convenience init(cubeFromImage cgImage: CGImage, named resourceName: String? = nil, options: CreateOptions) throws {
        try self.init(cubeFromImage: ImageBuffer(cgImage, semantic: options.semantic), named: resourceName, options: options)
    }

    public convenience init(cubeFromEquirectangular cgImage: CGImage, named resourceName: String? = nil,
                            quality: SamplingQuality = .fast, faceSize: Int? = nil, options: CreateOptions) throws {
        try self.init(cubeFromEquirectangular: ImageBuffer(cgImage, semantic: options.semantic), named: resourceName,
                      quality: quality, faceSize: faceSize, options: options)
    }

    public func replace(withImage cgImage: CGImage, options: CreateOptions) throws {
        try replace(withImage: ImageBuffer(cgImage, semantic: options.semantic), options: options)
    }

    public func replace(using cgImage: CGImage, options: CreateOptions) async throws {
        try replace(withImage: ImageBuffer(cgImage, semantic: options.semantic), options: options)
    }
    #endif
}

/// What a texture's read from again whenever it changes.
protocol TextureSourceFollowing: AnyObject {

    /// What it holds, if that's changed since this was last asked.
    func changedStorage() -> TextureResource.Storage?
}

// MARK: - Textures from values

public extension TextureResource {

    struct Dimensions2D: Hashable, Sendable {
        let width: Int, height: Int

        public static func dimensions(width: Int, height: Int) -> Dimensions2D { Dimensions2D(width: width, height: height) }
    }

    struct Dimensions2DArray: Hashable, Sendable {
        let width: Int, height: Int, length: Int

        public static func dimensions(width: Int, height: Int, length: Int) -> Dimensions2DArray {
            Dimensions2DArray(width: width, height: height, length: length)
        }
    }

    struct Dimensions3D: Hashable, Sendable {
        let width: Int, height: Int, depth: Int

        public static func dimensions(width: Int, height: Int, depth: Int) -> Dimensions3D {
            Dimensions3D(width: width, height: height, depth: depth)
        }
    }

    struct DimensionsCube: Hashable, Sendable {
        let faceSize: Int

        public static func dimensions(faceSize: Int) -> DimensionsCube { DimensionsCube(faceSize: faceSize) }
    }

    /// How values are laid out, and what they mean.
    struct Format: Hashable, Sendable {

        public enum ColorSpace: Hashable, Sendable { case displayP3 }

        /// Which of a texture's channels hold a normal's x and y.
        public enum NormalEncoding: Hashable, Sendable { case xy, wy }

        let semantic: Semantic
        let pixelFormat: MTLPixelFormat
        var encoding: NormalEncoding = .xy

        public static func color(_ colorSpace: ColorSpace, pixelFormat: MTLPixelFormat) -> Format {
            Format(semantic: .color, pixelFormat: pixelFormat)
        }

        public static func normal(_ encoding: NormalEncoding, pixelFormat: MTLPixelFormat) -> Format {
            Format(semantic: .normal, pixelFormat: pixelFormat, encoding: encoding)
        }

        public static func raw(pixelFormat: MTLPixelFormat) -> Format {
            Format(semantic: .raw, pixelFormat: pixelFormat)
        }
    }

    /// A texture's values, level by level. Only the first level is drawn from; the backends make the others.
    struct Contents: Sendable {

        public struct Slice: Sendable {
            let data: Data
            let bytesPerRow: Int

            public static func slice(data: Data, bytesPerRow: Int) -> Slice {
                Slice(data: data, bytesPerRow: bytesPerRow)
            }

            #if canImport(Metal)
            /// The buffer's values as they are now.
            public static func slice(unsafeBuffer buffer: any MTLBuffer, offset: Int = 0, size: Int, bytesPerRow: Int) -> Slice {
                Slice(data: Data(bytes: buffer.contents() + offset, count: size), bytesPerRow: bytesPerRow)
            }
            #endif
        }

        public struct MipmapLevel: Sendable {
            let slices: [Slice]

            public static func mip(data: Data, bytesPerRow: Int) -> MipmapLevel {
                MipmapLevel(slices: [.slice(data: data, bytesPerRow: bytesPerRow)])
            }

            /// Images one after another, each so many bytes.
            public static func mip(data: Data, bytesPerRow: Int, bytesPerImage: Int) -> MipmapLevel {
                let size = max(bytesPerImage, 1)
                return MipmapLevel(slices: stride(from: 0, to: data.count, by: size).map {
                    .slice(data: data.dropFirst($0).prefix(size), bytesPerRow: bytesPerRow)
                })
            }

            public static func mip(slices: [Slice]) -> MipmapLevel {
                MipmapLevel(slices: slices)
            }

            #if canImport(Metal)
            public static func mip(unsafeBuffer buffer: any MTLBuffer, offset: Int = 0, size: Int, bytesPerRow: Int) -> MipmapLevel {
                MipmapLevel(slices: [.slice(unsafeBuffer: buffer, offset: offset, size: size, bytesPerRow: bytesPerRow)])
            }

            public static func mip(unsafeBuffer buffer: any MTLBuffer, offset: Int = 0, size: Int, bytesPerRow: Int,
                                   bytesPerImage: Int) -> MipmapLevel {
                mip(data: Data(bytes: buffer.contents() + offset, count: size), bytesPerRow: bytesPerRow, bytesPerImage: bytesPerImage)
            }
            #endif
        }

        let mipmapLevels: [MipmapLevel]

        public init(mipmapLevels: [MipmapLevel]) {
            self.mipmapLevels = mipmapLevels
        }
    }

    convenience init(dimensions: Dimensions2D, format: Format, contents: Contents) throws {
        try self.init(.type2D, dimensions.width, dimensions.height, 1, format, contents)
    }

    convenience init(dimensions: Dimensions2DArray, format: Format, contents: Contents) throws {
        try self.init(.type2DArray, dimensions.width, dimensions.height, dimensions.length, format, contents)
    }

    convenience init(dimensions: Dimensions3D, format: Format, contents: Contents) throws {
        try self.init(.type3D, dimensions.width, dimensions.height, dimensions.depth, format, contents)
    }

    convenience init(dimensions: DimensionsCube, format: Format, contents: Contents) throws {
        try self.init(.typeCube, dimensions.faceSize, dimensions.faceSize, 6, format, contents)
    }

    private convenience init(_ type: MTLTextureType, _ width: Int, _ height: Int, _ count: Int, _ format: Format,
                             _ contents: Contents) throws {
        guard let reader = PixelReader(format.pixelFormat) else {
            throw RealityKitError.unsupported("Textures of Metal's pixel format \(format.pixelFormat.rawValue)")
        }
        guard width > 0, height > 0, let first = contents.mipmapLevels.first, first.slices.count == count else {
            throw RealityKitError.unreadable("A texture \(width) by \(height) by \(count) of \(contents.mipmapLevels.first?.slices.count ?? 0) images")
        }
        var storage = Storage(first.slices.map {
            reader.image([UInt8]($0.data), width: width, height: height, bytesPerRow: $0.bytesPerRow, encoding: format.encoding)
        }, type: type, options: CreateOptions(semantic: format.semantic))
        storage.pixelFormat = format.pixelFormat
        storage.mipmapLevelCount = contents.mipmapLevels.count
        self.init(storage, semantic: format.semantic)
    }
}

/// Reads pixels of one of Metal's formats into an image.
struct PixelReader {

    private enum Layout { case unorm8(Int, isBGRA: Bool), half(Int), float(Int) }

    private let layout: Layout
    let bytesPerPixel: Int

    init?(_ format: MTLPixelFormat) {
        switch format {
        case .r8Unorm: (layout, bytesPerPixel) = (.unorm8(1, isBGRA: false), 1)
        case .rg8Unorm: (layout, bytesPerPixel) = (.unorm8(2, isBGRA: false), 2)
        case .rgba8Unorm, .rgba8Unorm_srgb: (layout, bytesPerPixel) = (.unorm8(4, isBGRA: false), 4)
        case .bgra8Unorm, .bgra8Unorm_srgb: (layout, bytesPerPixel) = (.unorm8(4, isBGRA: true), 4)
        case .r16Float: (layout, bytesPerPixel) = (.half(1), 2)
        case .rg16Float: (layout, bytesPerPixel) = (.half(2), 4)
        case .rgba16Float: (layout, bytesPerPixel) = (.half(4), 8)
        case .r32Float: (layout, bytesPerPixel) = (.float(1), 4)
        case .rg32Float: (layout, bytesPerPixel) = (.float(2), 8)
        case .rgba32Float: (layout, bytesPerPixel) = (.float(4), 16)
        default: return nil
        }
    }

    /// An image of rows; pixels past the end of the data are clear. A normal kept as x and y gets its z.
    func image(_ bytes: [UInt8], width: Int, height: Int, bytesPerRow: Int, encoding: TextureResource.Format.NormalEncoding = .xy) -> ImageBuffer {
        func place(_ x: Int, _ y: Int) -> Int? {
            let start = y * bytesPerRow + x * bytesPerPixel
            return start >= 0 && start + bytesPerPixel <= bytes.count ? start : nil
        }
        switch layout {
        case .unorm8(let channels, let isBGRA):
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            for y in 0..<height {
                for x in 0..<width {
                    guard let start = place(x, y) else { continue }
                    let to = (y * width + x) * 4
                    pixels[to + 3] = 255
                    for c in 0..<channels { pixels[to + (isBGRA && c < 3 ? 2 - c : c)] = bytes[start + c] }
                    if encoding == .wy { pixels[to] = pixels[to + 3]; pixels[to + 3] = 255 }
                    if channels == 2 || encoding == .wy {
                        let n = SIMD2(Float(pixels[to]), Float(pixels[to + 1])) / 127.5 - 1
                        pixels[to + 2] = UInt8((max(1 - (n * n).sum(), 0).squareRoot() + 1) * 127.5)
                    }
                }
            }
            return ImageBuffer(width: width, height: height, format: .rgba8, pixels: pixels)
        case .half(let channels), .float(let channels):
            let isHalf = if case .half = layout { true } else { false }
            var pixels = [UInt8](repeating: 0, count: width * height * 16)
            pixels.withUnsafeMutableBytes { out in
                bytes.withUnsafeBytes { bytes in
                    for y in 0..<height {
                        for x in 0..<width {
                            guard let start = place(x, y) else { continue }
                            let to = (y * width + x) * 16
                            out.storeBytes(of: 1, toByteOffset: to + 12, as: Float.self)
                            for c in 0..<channels {
                                let value = isHalf ? VertexReader.half(bytes.loadUnaligned(fromByteOffset: start + c * 2, as: UInt16.self))
                                    : bytes.loadUnaligned(fromByteOffset: start + c * 4, as: Float.self)
                                out.storeBytes(of: value, toByteOffset: to + c * 4, as: Float.self)
                            }
                        }
                    }
                }
            }
            return ImageBuffer(width: width, height: height, format: .rgba32Float, pixels: pixels)
        }
    }
}

// MARK: - Cubes

/// A cube's faces in the world's directions, as Metal samples them.
enum CubeFaces {

    /// The direction of a point of a face, from 0 to 1 across and down.
    static func direction(_ face: Int, _ u: Float, _ v: Float) -> SIMD3<Float> {
        let s = u * 2 - 1, t = v * 2 - 1
        switch face {
        case 0: return SIMD3(1, -t, -s)
        case 1: return SIMD3(-1, -t, s)
        case 2: return SIMD3(s, 1, t)
        case 3: return SIMD3(s, -1, -t)
        case 4: return SIMD3(s, -t, 1)
        default: return SIMD3(-s, -t, -1)
        }
    }

    /// Faces of an image of everything around, each pixel blended from the nearest four.
    static func make(from image: ImageBuffer, size: Int) -> [ImageBuffer] {
        let (w, h) = (image.width, image.height), light = EnvironmentMap(image: image).linearPixels()
        func sample(_ place: SIMD2<Float>) -> SIMD4<Float> {
            let x = place.x * Float(w) - 0.5, y = min(max(place.y * Float(h) - 0.5, 0), Float(h - 1))
            let left = Int(x.rounded(.down)), top = Int(y), fx = x - Float(left), fy = y - Float(top)
            func at(_ x: Int, _ y: Int) -> SIMD4<Float> { light[min(y, h - 1) * w + ((x % w) + w) % w] }
            return (at(left, top) * (1 - fx) + at(left + 1, top) * fx) * (1 - fy)
                + (at(left, top + 1) * (1 - fx) + at(left + 1, top + 1) * fx) * fy
        }
        return (0..<6).map { face in
            var pixels: [SIMD4<Float>] = []
            pixels.reserveCapacity(size * size)
            for y in 0..<size {
                for x in 0..<size {
                    let way = direction(face, (Float(x) + 0.5) / Float(size), (Float(y) + 0.5) / Float(size))
                    pixels.append(sample(EnvironmentMap.coordinates(of: way)))
                }
            }
            return ImageBuffer(linear: pixels, width: size, height: size, isFloat: image.format == .rgba32Float)
        }
    }
}

extension ImageBuffer {

    /// An image of linear light, as floats or as sRGB bytes.
    init(linear pixels: [SIMD4<Float>], width: Int, height: Int, isFloat: Bool) {
        if isFloat {
            self.init(width: width, height: height, format: .rgba32Float, pixels: pixels.withUnsafeBytes { Array($0) })
            return
        }
        func byte(_ light: Float) -> UInt8 {
            let c = min(max(light, 0), 1)
            return UInt8((c <= 0.0031308 ? c * 12.92 : 1.055 * Elementary.pow(c, 1 / 2.4) - 0.055) * 255 + 0.5)
        }
        self.init(width: width, height: height, format: .rgba8, pixels: pixels.flatMap {
            [byte($0.x), byte($0.y), byte($0.z), UInt8(min(max($0.w, 0), 1) * 255 + 0.5)]
        })
    }

    func cropped(x: Int, y: Int, width: Int, height: Int) -> ImageBuffer {
        let row = width * format.bytesPerPixel
        var part: [UInt8] = []
        part.reserveCapacity(row * height)
        for line in y..<y + height {
            let start = line * bytesPerRow + x * format.bytesPerPixel
            part += pixels[start..<start + row]
        }
        return ImageBuffer(width: width, height: height, format: format, pixels: part)
    }

    #if canImport(CoreGraphics)
    /// A Core Graphics image: colours in sRGB, or linear floats for an image of more than eight bits; other values as they
    /// are.
    init(_ image: CGImage, semantic: TextureResource.Semantic?) throws {
        let isColor = semantic == nil || semantic == .color || semantic == .hdrColor
        let isFloat = isColor && image.bitsPerComponent > 8 && image.bitmapInfo.contains(.floatComponents)
        let (w, h) = (image.width, image.height)
        let own = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil }
        guard w > 0, h > 0, let space = isFloat ? CGColorSpace(name: CGColorSpace.extendedLinearSRGB)
                : isColor ? CGColorSpace(name: CGColorSpace.sRGB) : own ?? CGColorSpace(name: CGColorSpace.sRGB) else {
            throw RealityKitError.unreadable("An empty CGImage")
        }
        let size = isFloat ? 16 : 4
        var pixels = [UInt8](repeating: 0, count: w * h * size)
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
            | (isFloat ? CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue : 0)
        let isDrawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: w, height: h, bitsPerComponent: isFloat ? 32 : 8,
                                          bytesPerRow: w * size, space: space, bitmapInfo: info) else { return false }
            context.setBlendMode(.copy)
            context.interpolationQuality = .none
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard isDrawn else { throw RealityKitError.unreadable("A \(w) by \(h) CGImage") }
        // Core Graphics draws colours times their alpha; materials take them as they are.
        if isFloat {
            pixels.withUnsafeMutableBytes { bytes in
                let values = bytes.bindMemory(to: Float.self)
                for i in stride(from: 0, to: values.count, by: 4) where values[i + 3] > 0 && values[i + 3] < 1 {
                    for c in 0..<3 { values[i + c] /= values[i + 3] }
                }
            }
        } else {
            for i in stride(from: 0, to: pixels.count, by: 4) where pixels[i + 3] > 0 && pixels[i + 3] < 255 {
                for c in 0..<3 { pixels[i + c] = UInt8(min(Int(pixels[i + c]) * 255 / Int(pixels[i + 3]), 255)) }
            }
        }
        self.init(width: w, height: h, format: isFloat ? .rgba32Float : .rgba8, pixels: pixels)
    }
    #endif
}

/// What can go wrong loading a resource.
public enum RealityKitError: Error, Equatable {
    case resourceNotFound(String)
    case invalidMesh(String)
    case unreadable(String)
    /// What's asked can't be done here.
    case unsupported(String)
}

private extension ImageBuffer {

    /// Each of red, green, blue and alpha read from another channel, or nothing or all of one.
    func reading(_ sources: [TextureResource.ChannelSource]) -> ImageBuffer {
        if format == .rgba32Float {
            var made = [Float](repeating: 0, count: width * height * 4)
            pixels.withUnsafeBytes { raw in
                for y in 0 ..< height {
                    for x in 0 ..< width {
                        for (channel, source) in sources.enumerated() {
                            made[(y * width + x) * 4 + channel] = switch source {
                            case .none: 0
                            case .all: 1
                            case .channel(let from): raw.loadUnaligned(fromByteOffset: y * bytesPerRow + x * 16 + from * 4, as: Float.self)
                            }
                        }
                    }
                }
            }
            return ImageBuffer(width: width, height: height, format: .rgba32Float, pixels: made.withUnsafeBytes { Array($0) })
        }
        let size = format.bytesPerPixel
        // Where red, green, blue and alpha are in a pixel; what a format lacks is 0, but alpha, which is 1.
        let places: [Int?]
        switch format {
        case .bgra8: places = [2, 1, 0, 3]
        case .argb8: places = [1, 2, 3, 0]
        case .rgb8: places = [0, 1, 2, nil]
        case .r8: places = [0, nil, nil, nil]
        default: places = [0, 1, 2, 3]
        }
        var made = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0 ..< height {
            for x in 0 ..< width {
                let at = y * bytesPerRow + x * size
                func value(_ channel: Int) -> UInt8 {
                    guard format != .rgb555 else {
                        let packed = Int(pixels[at]) << 8 | Int(pixels[at + 1])
                        return channel == 3 ? 255 : UInt8((packed >> (10 - 5 * channel) & 31) * 255 / 31)
                    }
                    return places[channel].map { pixels[at + $0] } ?? (channel == 3 ? 255 : 0)
                }
                for (channel, source) in sources.enumerated() {
                    made[(y * width + x) * 4 + channel] = switch source {
                    case .none: 0
                    case .all: 255
                    case .channel(let from): value(from)
                    }
                }
            }
        }
        return ImageBuffer(width: width, height: height, format: .rgba8, pixels: made)
    }
}
