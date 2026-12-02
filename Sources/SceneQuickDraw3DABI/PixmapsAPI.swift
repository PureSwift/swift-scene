// QD3DShader.h's pixmap textures and QD3DGeometry.h's pixmap markers: images in a storage object, `TQ3StoragePixmap`.
//
// A texture or marker holds a reference to the storage and reads its image from it, so a program that changes the
// storage's bytes changes what's drawn. `GetPixmap` and `GetData` hand out the storage with a reference the caller
// disposes of; one made from a file gets a memory storage of its bytes the first time.

import CQuickDraw3D
import SceneQuickDraw3D

/// The storage and layout a `TQ3StoragePixmap` at `pixmap` describes. The storage, which QuickDraw 3D requires, is
/// read as a pointer that may be NULL, which the field's Swift type can't be.
private func storagePixmap(at pixmap: UnsafeRawPointer) throws(Q3Error) -> (Q3StoragePixmap, Q3Storage) {
    let field = MemoryLayout<TQ3StoragePixmap>.offset(of: \.image) ?? 0
    guard let handle = pixmap.load(fromByteOffset: field, as: OpaquePointer?.self) else { throw .nullParameter }
    let storage = try object(handle, as: Q3Storage.self)
    let data = pixmap.load(as: TQ3StoragePixmap.self)
    let layout = Q3StoragePixmap(image: [], width: Int(data.width), height: Int(data.height), rowBytes: Int(data.rowBytes),
                                 pixelType: try enumValue(data.pixelType.rawValue),
                                 bitOrder: try enumValue(data.bitOrder.rawValue),
                                 byteOrder: try enumValue(data.byteOrder.rawValue))
    return (layout, storage)
}

extension TQ3StoragePixmap {
    /// The pixmap's layout, with a reference to the storage holding its image.
    init(_ pixmap: Q3StoragePixmap, storage: Q3Storage) {
        self.init(image: reference(storage), width: TQ3Uns32(clamping: pixmap.width), height: TQ3Uns32(clamping: pixmap.height),
                  rowBytes: TQ3Uns32(clamping: pixmap.rowBytes), pixelSize: TQ3Uns32(pixmap.pixelSize),
                  pixelType: TQ3PixelType(rawValue: pixmap.pixelType.rawValue),
                  bitOrder: TQ3Endian(rawValue: pixmap.bitOrder.rawValue),
                  byteOrder: TQ3Endian(rawValue: pixmap.byteOrder.rawValue))
    }
}

/// Gives up the reference to the storage a `TQ3StoragePixmap` at `pixmap` holds, if it holds one.
private func disposeStorage(at pixmap: UnsafeRawPointer) {
    let field = MemoryLayout<TQ3StoragePixmap>.offset(of: \.image) ?? 0
    dispose(pixmap.load(fromByteOffset: field, as: OpaquePointer?.self))
}

// MARK: - Pixmap texture

@c @implementation
public func Q3PixmapTexture_New(_ pixmap: UnsafePointer<TQ3StoragePixmap>) -> TQ3TextureObject? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3TextureObject? in
        let (layout, storage) = try storagePixmap(at: pixmap)
        return handle(Q3PixmapTexture(layout, storage: storage))
    }
}

/// Writes the texture's pixmap, with its storage, which the caller disposes of. Changing the storage's bytes changes
/// the texture.
@c @implementation
public func Q3PixmapTexture_GetPixmap(_ texture: TQ3TextureObject, _ pixmap: UnsafeMutablePointer<TQ3StoragePixmap>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let texture = try object(texture, as: Q3PixmapTexture.self)
        let storage = texture.imageStorage()
        pixmap.pointee = TQ3StoragePixmap(texture.pixmap, storage: storage)
    }
}

@c @implementation
public func Q3PixmapTexture_SetPixmap(_ texture: TQ3TextureObject, _ pixmap: UnsafePointer<TQ3StoragePixmap>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let texture = try object(texture, as: Q3PixmapTexture.self)
        let (layout, storage) = try storagePixmap(at: pixmap)
        texture.setPixmap(layout, storage: storage)
    }
}

// MARK: - Pixmap marker

private let markerPixmapField = MemoryLayout<TQ3PixmapMarkerData>.offset(of: \.pixmap) ?? 0

private func pixmapMarker(_ data: UnsafePointer<TQ3PixmapMarkerData>) throws(Q3Error) -> (Q3PixmapMarkerData, Q3AttributeSet?) {
    let (layout, storage) = try storagePixmap(at: UnsafeRawPointer(data) + markerPixmapField)
    let marker = data.pointee
    return (Q3PixmapMarkerData(position: marker.position.q3, xOffset: Int(marker.xOffset), yOffset: Int(marker.yOffset),
                               pixmap: layout, storage: storage),
            try setObject(marker.pixmapMarkerAttributeSet))
}

@c @implementation
public func Q3PixmapMarker_New(_ pixmapMarkerData: UnsafePointer<TQ3PixmapMarkerData>) -> TQ3GeometryObject? {
    newGeometry { () throws(Q3Error) in try pixmapMarker(pixmapMarkerData) }
}

@c @implementation
public func Q3PixmapMarker_Submit(_ pixmapMarkerData: UnsafePointer<TQ3PixmapMarkerData>, _ view: TQ3ViewObject) -> TQ3Status {
    submitGeometry(view) { () throws(Q3Error) in try pixmapMarker(pixmapMarkerData) }
}

@c @implementation
public func Q3PixmapMarker_SetData(_ geometry: TQ3GeometryObject,
                                   _ pixmapMarkerData: UnsafePointer<TQ3PixmapMarkerData>) -> TQ3Status {
    setData(geometry) { () throws(Q3Error) in try pixmapMarker(pixmapMarkerData) }
}

/// Writes the marker's data, with its storage and attribute set, which the caller disposes of with
/// `Q3PixmapMarker_EmptyData`.
@c @implementation
public func Q3PixmapMarker_GetData(_ geometry: TQ3GeometryObject,
                                   _ pixmapMarkerData: UnsafeMutablePointer<TQ3PixmapMarkerData>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let marker = try SceneQuickDraw3DABI.geometry(geometry, Q3PixmapMarkerData.self)
        let storage = marker.imageStorage()
        let data = marker.data
        pixmapMarkerData.pointee = TQ3PixmapMarkerData(
            position: TQ3Point3D(data.position), xOffset: TQ3Int32(truncatingIfNeeded: data.xOffset),
            yOffset: TQ3Int32(truncatingIfNeeded: data.yOffset), pixmap: TQ3StoragePixmap(data.pixmap, storage: storage),
            pixmapMarkerAttributeSet: cSet(marker.attributeSet))
    }
}

@c @implementation
public func Q3PixmapMarker_EmptyData(_ pixmapMarkerData: UnsafeMutablePointer<TQ3PixmapMarkerData>) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    disposeStorage(at: UnsafeRawPointer(pixmapMarkerData) + markerPixmapField)
    dispose(pixmapMarkerData.pointee.pixmapMarkerAttributeSet)
    zero(pixmapMarkerData)
    return kQ3Success
}

@c @implementation
public func Q3PixmapMarker_SetPosition(_ pixmapMarker: TQ3GeometryObject, _ position: UnsafePointer<TQ3Point3D>) -> TQ3Status {
    change(pixmapMarker, Q3PixmapMarkerData.self) { $0.position = position.pointee.q3 }
}

@c @implementation
public func Q3PixmapMarker_GetPosition(_ pixmapMarker: TQ3GeometryObject,
                                       _ position: UnsafeMutablePointer<TQ3Point3D>) -> TQ3Status {
    read(pixmapMarker, Q3PixmapMarkerData.self) { position.pointee = TQ3Point3D($0.position) }
}

@c @implementation
public func Q3PixmapMarker_SetXOffset(_ pixmapMarker: TQ3GeometryObject, _ xOffset: TQ3Int32) -> TQ3Status {
    change(pixmapMarker, Q3PixmapMarkerData.self) { $0.xOffset = Int(xOffset) }
}

@c @implementation
public func Q3PixmapMarker_GetXOffset(_ pixmapMarker: TQ3GeometryObject, _ xOffset: UnsafeMutablePointer<TQ3Int32>) -> TQ3Status {
    read(pixmapMarker, Q3PixmapMarkerData.self) { xOffset.pointee = TQ3Int32(truncatingIfNeeded: $0.xOffset) }
}

@c @implementation
public func Q3PixmapMarker_SetYOffset(_ pixmapMarker: TQ3GeometryObject, _ yOffset: TQ3Int32) -> TQ3Status {
    change(pixmapMarker, Q3PixmapMarkerData.self) { $0.yOffset = Int(yOffset) }
}

@c @implementation
public func Q3PixmapMarker_GetYOffset(_ pixmapMarker: TQ3GeometryObject, _ yOffset: UnsafeMutablePointer<TQ3Int32>) -> TQ3Status {
    read(pixmapMarker, Q3PixmapMarkerData.self) { yOffset.pointee = TQ3Int32(truncatingIfNeeded: $0.yOffset) }
}

/// Writes the marker's pixmap, with its storage, which the caller disposes of.
@c @implementation
public func Q3PixmapMarker_GetPixmap(_ pixmapMarker: TQ3GeometryObject, _ pixmap: UnsafeMutablePointer<TQ3StoragePixmap>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let marker = try geometry(pixmapMarker, Q3PixmapMarkerData.self)
        let storage = marker.imageStorage()
        pixmap.pointee = TQ3StoragePixmap(marker.data.pixmap, storage: storage)
    }
}

@c @implementation
public func Q3PixmapMarker_SetPixmap(_ pixmapMarker: TQ3GeometryObject, _ pixmap: UnsafePointer<TQ3StoragePixmap>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let marker = try geometry(pixmapMarker, Q3PixmapMarkerData.self)
        let (layout, storage) = try storagePixmap(at: pixmap)
        var data = marker.data
        data.setPixmap(layout, storage: storage)
        marker.data = data
    }
}
