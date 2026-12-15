import CQuickDraw3D
import Testing
import SceneCore
@testable import SceneQuickDraw3D
import SceneQuickDraw3DABI

/// QD3DShader.h's compressed pixmap textures, over a 2 × 1 uncompressed QuickTime image.
@Suite struct CompressedTextureFunctionTests {

    /// QuickTime's 86-byte image description, big-endian.
    private func description(codec: String, width: UInt8 = 2, height: UInt8 = 1, depth: UInt8 = 24) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 86)
        bytes[3] = 86
        bytes.replaceSubrange(4..<8, with: codec.utf8)
        (bytes[33], bytes[35], bytes[83]) = (width, height, depth)
        return bytes
    }

    private let pixels: [UInt8] = [255, 0, 0, 0, 0, 255]

    private func makeTexture(codec: String = "raw ") throws -> TQ3TextureObject {
        let image = try #require(Q3MemoryStorage_New(pixels, TQ3Uns32(pixels.count)))
        let described = description(codec: codec)
        let description = try #require(Q3MemoryStorage_New(described, TQ3Uns32(described.count)))
        defer {
            _ = Q3Object_Dispose(image)
            _ = Q3Object_Dispose(description)
        }
        var pixmap = TQ3CompressedPixmap(compressedImage: image, imageDescByteOrder: kQ3EndianBig, imageDesc: description,
                                         makeMipmaps: kQ3False, width: 2, height: 1, pixelSize: 32, pixelType: kQ3PixelTypeRGB32)
        return try #require(Q3CompressedPixmapTexture_New(&pixmap))
    }

    private func engineTexture(_ handle: OpaquePointer) throws -> Q3CompressedPixmapTexture {
        try #require(Unmanaged<AnyObject>.fromOpaque(UnsafeRawPointer(handle)).takeUnretainedValue() as? Q3CompressedPixmapTexture)
    }

    private func bytes(_ storage: TQ3StorageObject) -> [UInt8] {
        var size: TQ3Uns32 = 0, read: TQ3Uns32 = 0
        _ = Q3Storage_GetSize(storage, &size)
        var bytes = [UInt8](repeating: 0, count: Int(size))
        _ = Q3Storage_GetData(storage, 0, size, &bytes, &read)
        return bytes
    }

    @Test func theImageIsDecompressedToDraw() throws {
        let texture = try makeTexture()
        defer { _ = Q3Object_Dispose(texture) }
        #expect(Q3Texture_GetType(texture) == kQ3TextureTypeCompressedPixmap)
        var width: TQ3Uns32 = 0, height: TQ3Uns32 = 0
        #expect(Q3Texture_GetWidth(texture, &width) == kQ3Success && Q3Texture_GetHeight(texture, &height) == kQ3Success)
        #expect(width == 2 && height == 1)
        let image = try #require(try engineTexture(texture).decompressedImage)
        #expect(image.width == 2 && Array(image.pixels.prefix(3)) == [255, 0, 0])

        // A codec this hasn't is kept, and not decompressed.
        let other = try makeTexture(codec: "SVQ1")
        defer { _ = Q3Object_Dispose(other) }
        #expect(try engineTexture(other).decompressedImage == nil)
    }

    @Test func itsStoragesAreHandedOutWithReferences() throws {
        let texture = try makeTexture()
        var pixmap = TQ3CompressedPixmap(compressedImage: texture, imageDescByteOrder: kQ3EndianLittle, imageDesc: texture,
                                         makeMipmaps: kQ3True, width: 0, height: 0, pixelSize: 0, pixelType: kQ3PixelTypeRGB16)
        #expect(Q3CompressedPixmapTexture_GetCompressedPixmap(texture, &pixmap) == kQ3Success)
        #expect(pixmap.width == 2 && pixmap.height == 1 && pixmap.pixelSize == 32 && pixmap.pixelType == kQ3PixelTypeRGB32)
        #expect(pixmap.imageDescByteOrder == kQ3EndianBig && pixmap.makeMipmaps == kQ3False)
        _ = Q3Object_Dispose(texture)
        #expect(bytes(pixmap.compressedImage) == pixels)
        _ = Q3Object_Dispose(pixmap.compressedImage)
        _ = Q3Object_Dispose(pixmap.imageDesc)
    }

    @Test(arguments: [kQ3FileModeNormal, kQ3FileModeText]) func itIsWrittenAndRead(_ mode: TQ3FileModeMasks) throws {
        let texture = try makeTexture()
        let shader = try #require(Q3TextureShader_New(texture))
        _ = Q3Object_Dispose(texture)
        let storage = try #require(Q3MemoryStorage_New(nil, 0)), file = try #require(Q3File_New()), view = try #require(Q3View_New())
        defer { for object in [shader, storage, file, view] { _ = Q3Object_Dispose(object) } }
        #expect(Q3File_SetStorage(file, storage) == kQ3Success)
        #expect(Q3File_OpenWrite(file, TQ3FileMode(mode.rawValue)) == kQ3Success)
        #expect(Q3View_StartWriting(view, file) == kQ3Success)
        #expect(Q3Object_Submit(shader, view) == kQ3Success)
        #expect(Q3View_EndWriting(view) == kQ3ViewStatusDone && Q3File_Close(file) == kQ3Success)
        var readMode: TQ3FileMode = 0
        #expect(Q3File_OpenRead(file, &readMode) == kQ3Success)
        let read = try #require(Q3File_ReadObject(file))
        defer { _ = Q3Object_Dispose(read) }
        #expect(Q3File_Close(file) == kQ3Success)
        var readTexture: TQ3TextureObject?
        #expect(Q3TextureShader_GetTexture(read, &readTexture) == kQ3Success)
        let found = try #require(readTexture)
        defer { _ = Q3Object_Dispose(found) }
        let engine = try engineTexture(found)
        #expect(try engine.image.contents() == pixels && engine.codec == Q3ObjectType("raw "))
        #expect(engine.pixmap == Q3CompressedPixmap(width: 2, height: 1, pixelType: .rgb32))
    }
}
