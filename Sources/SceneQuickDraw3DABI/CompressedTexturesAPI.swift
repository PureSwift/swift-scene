// QD3DShader.h's compressed pixmap textures: an image QuickTime compressed, and its image description, each in a
// storage object.

import CQuickDraw3D
import SceneQuickDraw3D

/// The layout and storages a `TQ3CompressedPixmap` at `pixmap` describes. The storages are read as pointers that may
/// be NULL, which the fields' Swift types can't be.
private func compressedPixmap(at pixmap: UnsafePointer<TQ3CompressedPixmap>) throws(Q3Error)
    -> (layout: Q3CompressedPixmap, image: Q3Storage, description: Q3Storage) {
    func storage(_ field: Int?) throws(Q3Error) -> Q3Storage {
        guard let handle = UnsafeRawPointer(pixmap).load(fromByteOffset: field ?? 0, as: OpaquePointer?.self) else {
            throw .nullParameter
        }
        return try object(handle, as: Q3Storage.self)
    }
    let image = try storage(MemoryLayout<TQ3CompressedPixmap>.offset(of: \.compressedImage))
    let description = try storage(MemoryLayout<TQ3CompressedPixmap>.offset(of: \.imageDesc))
    let data = pixmap.pointee
    guard data.pixelSize == 16 || data.pixelSize == 32 else { throw .unsupportedPixelDepth }
    let layout = Q3CompressedPixmap(width: Int(data.width), height: Int(data.height),
                                    pixelType: try enumValue(data.pixelType.rawValue),
                                    makesMipmaps: data.makeMipmaps.isTrue,
                                    imageDescriptionByteOrder: try enumValue(data.imageDescByteOrder.rawValue))
    return (layout, image, description)
}

@c @implementation
public func Q3CompressedPixmapTexture_New(_ compressedPixmap: UnsafePointer<TQ3CompressedPixmap>) -> TQ3TextureObject? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3TextureObject? in
        let data = try SceneQuickDraw3DABI.compressedPixmap(at: compressedPixmap)
        return handle(Q3CompressedPixmapTexture(data.layout, image: data.image, imageDescription: data.description))
    }
}

/// Writes the texture's image, with its two storages, which the caller disposes of.
@c @implementation
public func Q3CompressedPixmapTexture_GetCompressedPixmap(_ texture: TQ3TextureObject,
                                                          _ compressedPixmap: UnsafeMutablePointer<TQ3CompressedPixmap>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let texture = try object(texture, as: Q3CompressedPixmapTexture.self)
        let layout = texture.pixmap
        compressedPixmap.pointee = TQ3CompressedPixmap(
            compressedImage: reference(texture.image),
            imageDescByteOrder: TQ3Endian(rawValue: layout.imageDescriptionByteOrder.rawValue),
            imageDesc: reference(texture.imageDescription), makeMipmaps: TQ3Boolean(layout.makesMipmaps),
            width: TQ3Uns32(clamping: layout.width), height: TQ3Uns32(clamping: layout.height),
            pixelSize: TQ3Uns32(layout.pixelSize), pixelType: TQ3PixelType(rawValue: layout.pixelType.rawValue))
    }
}

@c @implementation
public func Q3CompressedPixmapTexture_SetCompressedPixmap(_ texture: TQ3TextureObject,
                                                          _ compressedPixmap: UnsafePointer<TQ3CompressedPixmap>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let texture = try object(texture, as: Q3CompressedPixmapTexture.self)
        let data = try SceneQuickDraw3DABI.compressedPixmap(at: compressedPixmap)
        texture.set(data.layout, image: data.image, imageDescription: data.description)
    }
}

/// QuickTime compressed the image, so without it this always fails, posting `kQ3ErrorUnsupportedFunctionality`. A
/// program that has an image compressed already makes the two storages itself.
@c @implementation
public func Q3CompressedPixmapTexture_CompressImage(_ compressedPixmap: UnsafeMutablePointer<TQ3CompressedPixmap>,
                                                    _ sourcePixMap: PixMapHandle?, _ codecType: CodecType,
                                                    _ codecComponent: CodecComponent?, _ codecDepth: Int16,
                                                    _ codecQuality: CodecQ) -> TQ3Status {
    attempt { () throws(Q3Error) in throw .unsupportedFunctionality }
}
