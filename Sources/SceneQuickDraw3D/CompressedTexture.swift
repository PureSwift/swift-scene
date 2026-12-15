// QuickDraw 3D 1.6's compressed pixmap textures, following Apple's "QuickDraw 3D 1.6 Delta".

import SceneCore
import SceneFormats

/// `TQ3CompressedPixmap`'s layout: an image QuickTime compressed, without its bytes.
public struct Q3CompressedPixmap: Hashable, Sendable {
    public var width: Int
    public var height: Int
    /// The pixels the image is for when it's decompressed.
    public var pixelType: Q3PixelType
    public var makesMipmaps: Bool
    /// The byte order of the image description.
    public var imageDescriptionByteOrder: Q3Endian

    public init(width: Int, height: Int, pixelType: Q3PixelType, makesMipmaps: Bool = false,
                imageDescriptionByteOrder: Q3Endian = .big) {
        self.width = width
        self.height = height
        self.pixelType = pixelType
        self.makesMipmaps = makesMipmaps
        self.imageDescriptionByteOrder = imageDescriptionByteOrder
    }

    /// `pixelSize`, in bits: 16 or 32.
    public var pixelSize: Int { pixelType.bytesPerPixel == 2 ? 16 : 32 }
}

/// `Q3CompressedPixmapTexture_New`: a texture whose image is compressed, with the QuickTime image description that
/// says how.
///
/// QuickDraw 3D decompressed it with whatever codecs QuickTime had. This reads uncompressed ('raw '), JPEG and PNG
/// images; a texture compressed another way keeps its data, to hand out and to write to a file, and is drawn white.
public final class Q3CompressedPixmapTexture: Q3Texture {

    public private(set) var pixmap: Q3CompressedPixmap
    /// The compressed image. The texture holds a reference to it.
    public private(set) var image: Q3Storage
    /// QuickTime's image description. The texture holds a reference to it.
    public private(set) var imageDescription: Q3Storage

    private var decoded: (edit: Int, image: ImageBuffer?)?

    public init(_ pixmap: Q3CompressedPixmap, image: Q3Storage, imageDescription: Q3Storage) {
        self.pixmap = pixmap
        self.image = image.addReference()
        self.imageDescription = imageDescription.addReference()
    }

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .texture, .compressedPixmapTexture] }

    /// `Q3CompressedPixmapTexture_SetCompressedPixmap`.
    public func set(_ pixmap: Q3CompressedPixmap, image newImage: Q3Storage, imageDescription newDescription: Q3Storage) {
        newImage.addReference()
        newDescription.addReference()
        image.dispose()
        imageDescription.dispose()
        self.pixmap = pixmap
        image = newImage
        imageDescription = newDescription
        edited()
    }

    /// A copy holds copies of the bytes, not the storages.
    override public func duplicate() throws(Q3Error) -> Q3Object {
        let image = Q3MemoryStorage(try self.image.contents())
        let description = Q3MemoryStorage(try imageDescription.contents())
        defer {
            image.dispose()
            description.dispose()
        }
        return Q3CompressedPixmapTexture(pixmap, image: image, imageDescription: description)
    }

    override public func disposeContents() {
        super.disposeContents()
        image.dispose()
        imageDescription.dispose()
    }

    override public var imageEditIndex: Int {
        var hasher = Hasher()
        hasher.combine(editIndex)
        for storage in [image, imageDescription] {
            hasher.combine(ObjectIdentifier(storage))
            hasher.combine(storage.editIndex)
        }
        return hasher.finalize()
    }

    /// QuickTime's code for how the image is compressed, such as 'jpeg'; nil for a description too short to say.
    public var codec: Q3ObjectType? {
        (try? imageDescription.contents()).flatMap { ImageDescription($0, byteOrder: pixmap.imageDescriptionByteOrder)?.codec }
    }

    /// The decompressed image, or nil when it's compressed in a way this doesn't read.
    public var decompressedImage: ImageBuffer? {
        let edit = imageEditIndex
        if let decoded, decoded.edit == edit { return decoded.image }
        let image = decompress()
        decoded = (edit, image)
        return image
    }

    override public var imageBuffer: ImageBuffer { decompressedImage ?? super.imageBuffer }

    override public var hasAlpha: Bool {
        guard pixmap.pixelType == .argb32 || pixmap.pixelType == .argb16, let image = decompressedImage,
              image.format == .rgba8 else { return false }
        return stride(from: 3, to: image.pixels.count, by: 4).contains { image.pixels[$0] < 255 }
    }

    private func decompress() -> ImageBuffer? {
        guard let bytes = try? image.contents(), let described = try? imageDescription.contents(),
              let description = ImageDescription(described, byteOrder: pixmap.imageDescriptionByteOrder) else { return nil }
        switch description.codec {
        case Q3ObjectType("raw "): return uncompressed(bytes, description)
        case Q3ObjectType("jpeg"), Q3ObjectType("png "): return TextureImageLoader.decode(bytes)
        default: return nil
        }
    }

    /// QuickTime's uncompressed images: big-endian pixels, in rows padded to a whole number of 16-bit words.
    private func uncompressed(_ bytes: [UInt8], _ description: ImageDescription) -> ImageBuffer? {
        let width = description.width, height = description.height
        let type: Q3PixelType
        switch description.depth {
        case 16: type = .rgb16
        case 24: type = .rgb24
        case 32: type = pixmap.pixelType == .argb32 ? .argb32 : .rgb32
        default: return nil
        }
        guard width > 0, height > 0 else { return nil }
        let packed = width * type.bytesPerPixel
        let rowBytes = bytes.count.isMultiple(of: height) ? bytes.count / height : (packed + 1) & ~1
        guard rowBytes >= packed, bytes.count >= rowBytes * height else { return nil }
        return Q3StoragePixmap(image: bytes, width: width, height: height, rowBytes: rowBytes, pixelType: type).imageBuffer
    }
}

/// What QuickTime's image description tells of an image.
private struct ImageDescription {
    var codec: Q3ObjectType
    var width: Int
    var height: Int
    var depth: Int

    init?(_ bytes: [UInt8], byteOrder: Q3Endian) {
        // The structure's fixed part is 86 bytes: its size, the codec, then at 32 the width and height and at 82 the
        // depth.
        guard bytes.count >= 86 else { return nil }
        func value(_ offset: Int, _ size: Int) -> UInt32 {
            let field = bytes[offset..<offset + size]
            return (byteOrder == .big ? Array(field) : field.reversed()).reduce(0) { $0 << 8 | UInt32($1) }
        }
        codec = Q3ObjectType(rawValue: Int32(bitPattern: value(4, 4)))
        width = Int(value(32, 2))
        height = Int(value(34, 2))
        // Depths over 32 are greys, which textures haven't.
        depth = Int(value(82, 2))
    }
}
