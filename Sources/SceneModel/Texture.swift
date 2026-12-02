#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import SceneCore
import SceneFormats
import SceneUSD

// Textures (`MDLTexture` and `MDLURLTexture`), with the behavior the reference data records: texels kept from the
// top left, mip levels made on request, image files read with their rows from the bottom up and their alpha
// premultiplied. See Tests/SceneModelTests/Fixtures/README.md.

/// How a texel's channels are stored (`MDLTextureChannelEncoding`); the low byte is the bytes a channel takes.
public enum TextureChannelEncoding: Int, Hashable, Sendable {
    case uInt8 = 1, uInt16 = 2, uInt24 = 3, uInt32 = 4, float16 = 0x102, float16SR = 0x302, float32 = 0x104

    public var bytesPerChannel: Int { rawValue & 0xff }
}

/// A texture (`MDLTexture`): two-dimensional texels, or a cube's six faces stacked from top to bottom, with mip
/// levels made when asked for.
///
/// Texels are kept from the top-left. A texture made from data with a bottom-left origin has its rows turned over
/// as it's made, and asking for bottom-left data turns the whole image over, a cube's six faces included. Subclasses
/// that make their texels do so when they're first read, through `makeTexels()`; until then the texture has no mip
/// levels.
open class ModelTexture {

    public var name: String
    private var storedDimensions: SIMD2<Int32>
    private var storedRowStride: Int
    private var storedChannelCount: Int
    private var storedChannelEncoding: TextureChannelEncoding?
    private var storedHasAlphaValues: Bool

    public var dimensions: SIMD2<Int32> { prepare(); return storedDimensions }
    /// The bytes a row of the first level takes.
    public var rowStride: Int { prepare(); return storedRowStride }
    public var channelCount: Int { prepare(); return storedChannelCount }
    /// Nil for a texture without texels.
    public var channelEncoding: TextureChannelEncoding? { prepare(); return storedChannelEncoding }
    public let isCube: Bool
    /// Whether any texel isn't opaque; made textures report false.
    public var hasAlphaValues: Bool {
        get { prepare(); return storedHasAlphaValues }
        set { storedHasAlphaValues = newValue }
    }

    /// Each mip level's texels from the top-left; empty until there are texels.
    private var levels: [[UInt8]] = []
    private var made = false

    /// A texture with no texels (`MDLTexture()`).
    public init() {
        name = ""
        storedDimensions = .zero
        storedRowStride = 0
        storedChannelCount = 0
        storedChannelEncoding = nil
        isCube = false
        storedHasAlphaValues = false
        made = true
    }

    /// A texture of the given texels (`initWithData:topLeftOrigin:name:dimensions:rowStride:channelCount:
    /// channelEncoding:isCube:`). A cube's `dimensions` cover its six faces, one above the next.
    public init(data: [UInt8], topLeftOrigin: Bool, name: String, dimensions: SIMD2<Int32>, rowStride: Int,
                channelCount: Int, channelEncoding: TextureChannelEncoding, isCube: Bool) {
        self.name = name
        storedDimensions = dimensions
        storedRowStride = rowStride
        storedChannelCount = channelCount
        storedChannelEncoding = channelEncoding
        self.isCube = isCube
        let rows = Int(dimensions.y)
        var texels = Array(data.prefix(rowStride * rows))
        texels += [UInt8](repeating: 0, count: rowStride * rows - texels.count)
        if !topLeftOrigin { texels = Self.flipped(texels, rows: rows, rowStride: rowStride) }
        levels = [texels]
        made = true
        storedHasAlphaValues = channelCount == 4 && channelEncoding == .uInt8
            && stride(from: 3, to: texels.count, by: 4).contains { texels[$0] != 255 }
    }

    /// A texture whose texels `makeTexels()` makes when they're first read.
    public init(name: String, dimensions: SIMD2<Int32>, channelCount: Int, channelEncoding: TextureChannelEncoding,
                isCube: Bool = false) {
        self.name = name
        storedDimensions = dimensions
        storedChannelCount = channelCount
        storedChannelEncoding = channelEncoding
        self.isCube = isCube
        storedRowStride = Int(dimensions.x) * channelCount * channelEncoding.bytesPerChannel
        storedHasAlphaValues = false
    }

    /// The first level's texels from the top-left, for subclasses that make them. The base class makes none.
    open func makeTexels() -> [UInt8]? { nil }

    /// Called before the texture's description or texels are read, for subclasses that learn them late, such as
    /// from a file.
    open func prepare() {}

    /// Sets the texture's description and texels, for subclasses that learn them late, such as from a file.
    public func setTexels(_ texels: [UInt8]?, dimensions: SIMD2<Int32>, channelCount: Int,
                          channelEncoding: TextureChannelEncoding?, hasAlphaValues: Bool) {
        storedDimensions = dimensions
        storedChannelCount = channelCount
        storedChannelEncoding = channelEncoding
        storedHasAlphaValues = hasAlphaValues
        storedRowStride = Int(dimensions.x) * channelCount * (channelEncoding?.bytesPerChannel ?? 0)
        levels = texels.map { [$0] } ?? []
        made = true
    }

    private func make() {
        prepare()
        guard !made else { return }
        made = true
        if let texels = makeTexels() { levels = [texels] }
    }

    /// The mip levels the texture has now.
    public var mipLevelCount: Int { levels.count }

    /// The first level's texels from the top-left (`texelDataWithTopLeftOrigin`).
    public func texelDataWithTopLeftOrigin() -> [UInt8]? { texelData(level: 0, create: false, topLeft: true) }

    /// The first level's texels from the bottom-left (`texelDataWithBottomLeftOrigin`).
    public func texelDataWithBottomLeftOrigin() -> [UInt8]? { texelData(level: 0, create: false, topLeft: false) }

    /// A mip level's texels from the top-left; with `create`, the levels up to it are made if they're missing.
    public func texelDataWithTopLeftOrigin(atMipLevel level: Int, create: Bool) -> [UInt8]? {
        texelData(level: level, create: create, topLeft: true)
    }

    public func texelDataWithBottomLeftOrigin(atMipLevel level: Int, create: Bool) -> [UInt8]? {
        texelData(level: level, create: create, topLeft: false)
    }

    private func texelData(level: Int, create: Bool, topLeft: Bool) -> [UInt8]? {
        make()
        guard level >= 0, !levels.isEmpty else { return nil }
        if level >= levels.count {
            guard create else { return nil }
            while levels.count <= level { levels.append(nextLevel(after: levels.count - 1)) }
        }
        let texels = levels[level]
        if topLeft { return texels }
        let size = levelDimensions(level)
        let rows = size.height * (isCube ? 6 : 1)
        return Self.flipped(texels, rows: rows, rowStride: texels.count / max(rows, 1))
    }

    /// A level's width and, for a cube, one face's height.
    func levelDimensions(_ level: Int) -> (width: Int, height: Int) {
        var width = Int(dimensions.x), height = Int(dimensions.y) / (isCube ? 6 : 1)
        for _ in 0..<level {
            width = max(1, width / 2)
            height = max(1, height / 2)
        }
        return (width, height)
    }

    /// Model I/O's next mip level, from the one before: each texel is the parent's texel at `row × 4 × width +
    /// 2 × column`, counted through the parent's texels with the new level's `width`. That point-samples even-width
    /// levels and drifts across odd ones. A cube's faces are made one by one. Only four eight-bit channels are
    /// sampled; other layouts get levels of zeros.
    private func nextLevel(after parent: Int) -> [UInt8] {
        let (parentWidth, parentHeight) = levelDimensions(parent)
        let (width, height) = levelDimensions(parent + 1)
        let pixel = channelCount * (channelEncoding?.bytesPerChannel ?? 0)
        let faces = isCube ? 6 : 1
        var texels = [UInt8](repeating: 0, count: width * height * faces * pixel)
        guard channelCount == 4, channelEncoding == .uInt8 else { return texels }
        let source = levels[parent]
        let parentFace = parentWidth * parentHeight
        for face in 0..<faces {
            for row in 0..<height {
                for column in 0..<width {
                    let index = row * 4 * width + 2 * column
                    guard index < parentFace else { continue }
                    let from = (face * parentFace + index) * pixel
                    let to = ((face * height + row) * width + column) * pixel
                    texels.replaceSubrange(to..<to + pixel, with: source[from..<from + pixel])
                }
            }
        }
        return texels
    }

    /// A mip level as an image, from the top-left (`imageFromTexture`): eight-bit RGBA, RGB or grey, or float RGBA.
    public func imageFromTexture(atLevel level: Int = 0) -> ImageBuffer? {
        guard let texels = texelData(level: level, create: false, topLeft: true) else { return nil }
        let size = levelDimensions(level)
        let height = size.height * (isCube ? 6 : 1)
        let format: ImageBuffer.PixelFormat
        switch (channelCount, channelEncoding) {
        case (4, .uInt8): format = .rgba8
        case (3, .uInt8): format = .rgb8
        case (1, .uInt8): format = .r8
        case (4, .float32): format = .rgba32Float
        default: return nil
        }
        guard size.width > 0, height > 0 else { return nil }
        return ImageBuffer(width: size.width, height: height, format: format, pixels: texels)
    }

    /// Writes the first level as a PNG file (`writeToURL:`); false if it has no eight-bit image or can't be written.
    ///
    /// Model I/O takes eight-bit RGBA texels to be premultiplied, so the file holds their colors divided by alpha, and
    /// reading it back (premultiplying again) gives each color at most its alpha.
    public func write(to url: URL) -> Bool {
        guard var image = imageFromTexture() else { return false }
        if image.format == .rgba8 { image.pixels = Self.unpremultiplied(image.pixels) }
        guard let bytes = try? PNGEncoder.encode(image) else { return false }
        do { try Data(bytes).write(to: url) } catch { return false }
        return true
    }

    /// RGBA texels with each color divided by its alpha, to the nearest, at most 255; a clear texel's colors are 0.
    static func unpremultiplied(_ texels: [UInt8]) -> [UInt8] {
        var texels = texels
        for at in stride(from: 0, to: texels.count - 3, by: 4) {
            let alpha = Int(texels[at + 3])
            guard alpha < 255 else { continue }
            for channel in at..<at + 3 {
                texels[channel] = alpha == 0 ? 0 : UInt8(min(255, (Int(texels[channel]) * 255 + alpha / 2) / alpha))
            }
        }
        return texels
    }

    /// An image file's texture as `loadTextures` makes it: four eight-bit channels from the top-left, its colors
    /// premultiplied by alpha, and no name. Nil if the file can't be read as an image.
    public static func image(contentsOf url: URL) -> ModelTexture? {
        guard let image = ImageFile.decode(url) else { return nil }
        return ModelTexture(data: image.texels, topLeftOrigin: true, name: "", dimensions: image.dimensions,
                            rowStride: Int(image.dimensions.x) * 4, channelCount: 4, channelEncoding: .uInt8, isCube: false)
    }

    /// The image file named `name`, as a path or inside the directory `bundle` (`textureNamed:bundle:`); nil if there
    /// is none.
    public static func named(_ name: String, bundle: String? = nil) -> ModelTexture? {
        let url = bundle.map { URL(fileURLWithPath: $0).appendingPathComponent(name) } ?? URL(fileURLWithPath: name)
        guard FileManager.default.fileExists(atPath: url.path), let texture = image(contentsOf: url) else { return nil }
        texture.name = name
        return texture
    }

    static func flipped(_ texels: [UInt8], rows: Int, rowStride: Int) -> [UInt8] {
        guard rows > 1, rowStride > 0 else { return texels }
        var result: [UInt8] = []
        result.reserveCapacity(texels.count)
        for row in (0..<rows).reversed() { result += texels[row * rowStride..<min((row + 1) * rowStride, texels.count)] }
        return result
    }
}

/// A texture read from an image file when its texels or size are first asked for (`MDLURLTexture`).
///
/// As in Model I/O, the file's rows are taken from the bottom up, so the top-left data starts with the image's last
/// row, and colors are premultiplied by alpha. PNG and JPEG files are read; a file that can't be read has no texels.
public final class ModelURLTexture: ModelTexture {
    public let url: URL
    private var loaded = false

    public init(url: URL, name: String) {
        self.url = url
        super.init(name: name, dimensions: .zero, channelCount: 4, channelEncoding: .uInt8)
    }

    public override func prepare() {
        guard !loaded else { return }
        loaded = true
        guard let image = ImageFile.decode(url) else {
            return setTexels(nil, dimensions: .zero, channelCount: 0, channelEncoding: nil, hasAlphaValues: false)
        }
        let rows = Int(image.dimensions.y)
        setTexels(Self.flipped(image.texels, rows: rows, rowStride: Int(image.dimensions.x) * 4), dimensions: image.dimensions,
                  channelCount: 4, channelEncoding: .uInt8, hasAlphaValues: image.hasAlpha)
    }

}

/// Image files as textures take them: eight-bit RGBA, premultiplied.
enum ImageFile {
    struct Decoded {
        var dimensions: SIMD2<Int32>
        var texels: [UInt8]
        var hasAlpha: Bool
    }

    static func decode(_ url: URL) -> Decoded? {
        guard let bytes = try? Data(contentsOf: url) else { return nil }
        return decode(bytes: [UInt8](bytes))
    }

    static func decode(bytes: [UInt8]) -> Decoded? {
        guard let image = try? TextureImageLoader.decodeImage(bytes) else { return nil }
        return decode(image)
    }

    static func decode(_ image: ImageBuffer) -> Decoded? {
        guard image.width > 0, image.height > 0 else { return nil }
        var texels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        var hasAlpha = false
        for y in 0..<image.height {
            for x in 0..<image.width {
                let rgba = pixel(image, x, y)
                let alpha = Int(rgba[3])
                if alpha != 255 { hasAlpha = true }
                let at = (y * image.width + x) * 4
                for channel in 0..<3 { texels[at + channel] = UInt8((Int(rgba[channel]) * alpha + 127) / 255) }
                texels[at + 3] = rgba[3]
            }
        }
        return Decoded(dimensions: SIMD2(Int32(image.width), Int32(image.height)), texels: texels, hasAlpha: hasAlpha)
    }

    private static func pixel(_ image: ImageBuffer, _ x: Int, _ y: Int) -> [UInt8] {
        let at = y * image.bytesPerRow + x * image.format.bytesPerPixel
        let p = image.pixels
        switch image.format {
        case .rgba8: return [p[at], p[at + 1], p[at + 2], p[at + 3]]
        case .bgra8: return [p[at + 2], p[at + 1], p[at], p[at + 3]]
        case .argb8: return [p[at + 1], p[at + 2], p[at + 3], p[at]]
        case .rgb8: return [p[at], p[at + 1], p[at + 2], 255]
        case .r8: return [p[at], p[at], p[at], 255]
        case .rgb555:
            let value = Int(p[at]) << 8 | Int(p[at + 1])
            return [(value >> 10) & 31, (value >> 5) & 31, value & 31].map { UInt8($0 * 255 / 31) } + [255]
        case .rgba32Float:
            return (0..<4).map { channel in
                let bits = (0..<4).reduce(UInt32(0)) { $0 | UInt32(p[at + channel * 4 + $1]) << (8 * $1) }
                return UInt8(max(0, min(255, (Float(bitPattern: bits) * 255).rounded())))
            }
        }
    }
}

extension ModelAsset {

    /// Loads the image files the materials of the asset's meshes name (`loadTextures`).
    ///
    /// Each property whose value is a path, as text or a URL, becomes a texture property: its sampler, made if it has
    /// none, gets the image as `ModelTexture.image(contentsOf:)` reads it. A path is absolute or found by the asset's
    /// resolver; a property whose file can't be found or read keeps its path.
    public func loadTextures() {
        var seen = Set<ObjectIdentifier>()
        for mesh in childObjects(of: ModelMesh.self) {
            for submesh in mesh.submeshes {
                guard let material = submesh.material, seen.insert(ObjectIdentifier(material)).inserted else { continue }
                for index in 0..<material.count {
                    guard let property = material[index] else { continue }
                    let url: URL?
                    switch property.type {
                    case .string:
                        guard let path = property.stringValue, !path.isEmpty else { continue }
                        if let texture = packagedImage(path) {
                            let sampler = property.textureSamplerValue ?? ModelTextureSampler()
                            sampler.texture = texture
                            property.textureSamplerValue = sampler
                            continue
                        }
                        url = path.hasPrefix("/") ? URL(fileURLWithPath: path) : resolver?.resolve(name: path)
                    case .url: url = property.urlValue
                    default: continue
                    }
                    guard let url, let texture = ModelTexture.image(contentsOf: url) else { continue }
                    let sampler = property.textureSamplerValue ?? ModelTextureSampler()
                    sampler.texture = texture
                    property.textureSamplerValue = sampler
                }
            }
        }
    }

    /// The image a `<package>[<member>]` path names, from a package the asset was loaded from.
    func packagedImage(_ path: String) -> ModelTexture? {
        guard path.hasSuffix("]"), let open = path.lastIndex(of: "[") else { return nil }
        let member = String(path[path.index(after: open)..<path.index(before: path.endIndex)])
        guard let archive = packages[String(path[..<open])], let entry = archive[member],
              let image = ImageFile.decode(bytes: Array(entry.data)) else { return nil }
        return ModelTexture(data: image.texels, topLeftOrigin: true, name: "", dimensions: image.dimensions,
                            rowStride: Int(image.dimensions.x) * 4, channelCount: 4, channelEncoding: .uInt8, isCube: false)
    }
}
