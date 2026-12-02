import CQuickDraw3D
import Testing
@testable import SceneQuickDraw3D
import SceneQuickDraw3DABI

/// Pixmap textures and pixmap markers through their C functions: images in a storage object the program can change.
@Suite struct PixmapFunctionTests {

    @Test func aPixmapTextureReadsItsStorage() throws {
        let storage = try memoryStorage([0xFF, 10, 20, 30, 0xFF, 40, 50, 60])
        var pixmap = storagePixmap(storage, width: 2, height: 1, rowBytes: 8)
        let handle = try #require(Q3PixmapTexture_New(&pixmap))
        defer { _ = Q3Object_Dispose(handle) }
        #expect(Q3Texture_GetType(handle) == kQ3TextureTypePixmap)
        #expect(Q3Shared_IsReferenced(storage) == kQ3True)
        _ = Q3Object_Dispose(storage)

        var width: TQ3Uns32 = 0
        #expect(Q3Texture_GetWidth(handle, &width) == kQ3Success && width == 2)
        let texture = try #require(Unmanaged<Q3Object>.fromOpaque(UnsafeRawPointer(handle)).takeUnretainedValue()
            as? Q3PixmapTexture)
        #expect(texture.pixmap.image[5] == 40)

        // The program gets the storage back, changes its bytes and lets go of it: the texture changes.
        var got = storagePixmap(storage, width: 0, height: 0, rowBytes: 0)
        #expect(Q3PixmapTexture_GetPixmap(handle, &got) == kQ3Success)
        #expect(got.image == storage && got.width == 2 && got.rowBytes == 8 && got.pixelSize == 32)
        #expect(got.pixelType == kQ3PixelTypeARGB32)
        var red: [UInt8] = [0xFF, 0xFF, 0, 0]
        var written: TQ3Uns32 = 0
        #expect(Q3Storage_SetData(got.image, 4, 4, &red, &written) == kQ3Success && written == 4)
        _ = Q3Object_Dispose(got.image)
        #expect(texture.pixmap.image[5] == 0xFF && texture.pixmap.image[6] == 0)

        // Setting the pixmap it has keeps the storage alive.
        #expect(Q3PixmapTexture_GetPixmap(handle, &got) == kQ3Success)
        _ = Q3Object_Dispose(got.image)
        got.width = 1
        #expect(Q3PixmapTexture_SetPixmap(handle, &got) == kQ3Success)
        #expect(Q3Texture_GetWidth(handle, &width) == kQ3Success && width == 1)
        #expect(texture.storage === (Unmanaged<Q3Object>.fromOpaque(UnsafeRawPointer(storage)).takeUnretainedValue()))
    }

    @Test func aBadPixmapIsRefused() throws {
        let storage = try memoryStorage([0, 0, 0, 0])
        defer { _ = Q3Object_Dispose(storage) }
        try Q3ErrorManager.withOwnState {
            var pixmap = storagePixmap(storage, width: 1, height: 1, rowBytes: 4)
            pixmap.pixelType = TQ3PixelType(rawValue: 99)
            #expect(Q3PixmapTexture_New(&pixmap) == nil && Q3Error_Get(nil) == kQ3ErrorParameterOutOfRange)
            var none = storagePixmap(storage, width: 1, height: 1, rowBytes: 4)
            withUnsafeMutableBytes(of: &none) { raw in
                raw.storeBytes(of: nil, toByteOffset: MemoryLayout<TQ3StoragePixmap>.offset(of: \.image)!, as: OpaquePointer?.self)
            }
            #expect(Q3PixmapTexture_New(&none) == nil && Q3Error_Get(nil) == kQ3ErrorNULLParameter)
        }
    }

    @Test func aPixmapMarkerHoldsItsStorage() throws {
        let storage = try memoryStorage([0xFF, 1, 2, 3])
        let set = try #require(Q3AttributeSet_New())
        var data = TQ3PixmapMarkerData(position: TQ3Point3D(x: 1, y: 2, z: 3), xOffset: -2, yOffset: 5,
                                       pixmap: storagePixmap(storage, width: 1, height: 1, rowBytes: 4),
                                       pixmapMarkerAttributeSet: set)
        let marker = try #require(Q3PixmapMarker_New(&data))
        defer { _ = Q3Object_Dispose(marker) }
        _ = Q3Object_Dispose(storage)
        _ = Q3Object_Dispose(set)
        #expect(Q3Geometry_GetType(marker) == kQ3GeometryTypePixmapMarker)
        #expect(Q3Shared_IsReferenced(storage) == kQ3False)

        var got = data
        #expect(Q3PixmapMarker_GetData(marker, &got) == kQ3Success)
        #expect(got.pixmap.image == storage && got.xOffset == -2 && got.position.z == 3 && got.pixmapMarkerAttributeSet == set)
        #expect(Q3Shared_IsReferenced(storage) == kQ3True)
        #expect(Q3PixmapMarker_EmptyData(&got) == kQ3Success && got.pixmapMarkerAttributeSet == nil)
        #expect(Q3Shared_IsReferenced(storage) == kQ3False)

        var offset: TQ3Int32 = 0
        #expect(Q3PixmapMarker_SetYOffset(marker, -7) == kQ3Success)
        #expect(Q3PixmapMarker_GetYOffset(marker, &offset) == kQ3Success && offset == -7)
        var position = TQ3Point3D(x: 4, y: 0, z: 0)
        #expect(Q3PixmapMarker_SetPosition(marker, &position) == kQ3Success)
        #expect(Q3PixmapMarker_GetPosition(marker, &position) == kQ3Success && position.x == 4)

        // A new storage replaces the old, which the marker lets go of.
        let other = try memoryStorage([0xFF, 9, 9, 9, 0xFF, 9, 9, 9])
        var pixmap = storagePixmap(other, width: 2, height: 1, rowBytes: 8)
        #expect(Q3PixmapMarker_SetPixmap(marker, &pixmap) == kQ3Success)
        _ = Q3Object_Dispose(other)
        #expect(Q3PixmapMarker_GetPixmap(marker, &pixmap) == kQ3Success && pixmap.image == other && pixmap.width == 2)
        _ = Q3Object_Dispose(pixmap.image)
        let engine = try #require(Unmanaged<Q3Object>.fromOpaque(UnsafeRawPointer(marker)).takeUnretainedValue()
            as? Q3PixmapMarker)
        #expect(engine.data.pixmap.image == [0xFF, 9, 9, 9, 0xFF, 9, 9, 9])
    }

    /// A marker read from a file has its own bytes; getting its pixmap gives a storage over them.
    @Test func aMarkerWithoutAStorageHandsOutOne() throws {
        let engine = Q3PixmapMarker(Q3PixmapMarkerData(
            position: .zero, pixmap: Q3StoragePixmap(image: [0xFF, 1, 2, 3], width: 1, height: 1, rowBytes: 4, pixelType: .argb32)))
        let marker = OpaquePointer(Unmanaged.passRetained(engine).toOpaque())
        defer { _ = Q3Object_Dispose(marker) }
        var pixmap = TQ3StoragePixmap(image: marker, width: 0, height: 0, rowBytes: 0, pixelSize: 0,
                                      pixelType: kQ3PixelTypeRGB32, bitOrder: kQ3EndianBig, byteOrder: kQ3EndianBig)
        #expect(Q3PixmapMarker_GetPixmap(marker, &pixmap) == kQ3Success)
        var size: TQ3Uns32 = 0
        #expect(Q3Storage_GetSize(pixmap.image, &size) == kQ3Success && size == 4)
        #expect(engine.data.storage != nil)
        _ = Q3Object_Dispose(pixmap.image)
    }

    @Test func anImmediatePixmapMarkerIsMeasured() throws {
        let view = Q3View()
        let handle = OpaquePointer(Unmanaged.passRetained(view).toOpaque())
        defer { Unmanaged<Q3View>.fromOpaque(UnsafeRawPointer(handle)).release() }
        let storage = try memoryStorage([0xFF, 0, 0, 0])
        defer { _ = Q3Object_Dispose(storage) }
        try view.startBoundingBox()
        var data = TQ3PixmapMarkerData(position: TQ3Point3D(x: 3, y: -1, z: 2), xOffset: 0, yOffset: 0,
                                       pixmap: storagePixmap(storage, width: 1, height: 1, rowBytes: 4),
                                       pixmapMarkerAttributeSet: nil)
        #expect(Q3PixmapMarker_Submit(&data, handle) == kQ3Success)
        let bounds = try #require(try view.endBoundingBox())
        #expect(bounds.min.x == 3 && bounds.max.y == -1 && bounds.min.z == 2)
        #expect(Q3Shared_IsReferenced(storage) == kQ3False)
    }

    // MARK: Helpers

    private func memoryStorage(_ bytes: [UInt8]) throws -> TQ3StorageObject {
        try bytes.withUnsafeBufferPointer { try #require(Q3MemoryStorage_New($0.baseAddress, TQ3Uns32($0.count))) }
    }

    private func storagePixmap(_ storage: TQ3StorageObject, width: TQ3Uns32, height: TQ3Uns32,
                               rowBytes: TQ3Uns32) -> TQ3StoragePixmap {
        TQ3StoragePixmap(image: storage, width: width, height: height, rowBytes: rowBytes, pixelSize: 32,
                         pixelType: kQ3PixelTypeARGB32, bitOrder: kQ3EndianBig, byteOrder: kQ3EndianBig)
    }
}
