// QD3DGeometry.h's bitmap markers, and QD3D.h's bitmap functions.
//
// A marker keeps a copy of its bitmap's image. `GetData` and `GetBitmap` allocate the image they hand out, which
// the caller frees with `Q3Marker_EmptyData` or `Q3Bitmap_Empty`.

import CQuickDraw3D
import SceneQuickDraw3D

extension Q3Bitmap {
    /// A copy of the bitmap's `rowBytes × height` bytes.
    init(_ bitmap: TQ3Bitmap) throws(Q3Error) {
        let size = Int(bitmap.rowBytes) * Int(bitmap.height)
        guard size == 0 || bitmap.image != nil else { throw .nullParameter }
        self.init(image: Array(elements(bitmap.image, TQ3Uns32(size))), width: Int(bitmap.width),
                  height: Int(bitmap.height), rowBytes: Int(bitmap.rowBytes),
                  bitOrder: try enumValue(bitmap.bitOrder.rawValue))
    }
}

extension TQ3Bitmap {
    /// The bitmap, in an image the caller frees with `Q3Bitmap_Empty`.
    init(_ bitmap: Q3Bitmap) {
        self.init(image: allocate(bitmap.image), width: TQ3Uns32(bitmap.width), height: TQ3Uns32(bitmap.height),
                  rowBytes: TQ3Uns32(bitmap.rowBytes), bitOrder: TQ3Endian(rawValue: bitmap.bitOrder.rawValue))
    }
}

/// Frees an image `TQ3Bitmap.init(_:)` allocated.
private func emptyBitmap(_ bitmap: inout TQ3Bitmap) {
    bitmap.image?.deallocate()
    bitmap.image = nil
}

@c @implementation
public func Q3Bitmap_Empty(_ bitmap: UnsafeMutablePointer<TQ3Bitmap>) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    emptyBitmap(&bitmap.pointee)
    return kQ3Success
}

/// The bytes a bitmap of the size needs: a whole number of bytes a row.
@c @implementation
public func Q3Bitmap_GetImageSize(_ width: TQ3Uns32, _ height: TQ3Uns32) -> TQ3Uns32 {
    Q3ErrorManager.bottleneck()
    return (width + 7) / 8 * height
}

// MARK: - Marker

private func marker(_ data: TQ3MarkerData) throws(Q3Error) -> (Q3MarkerData, Q3AttributeSet?) {
    (Q3MarkerData(location: data.location.q3, xOffset: Int(data.xOffset), yOffset: Int(data.yOffset),
                  bitmap: try Q3Bitmap(data.bitmap)),
     try setObject(data.markerAttributeSet))
}

@c @implementation
public func Q3Marker_New(_ markerData: UnsafePointer<TQ3MarkerData>) -> TQ3GeometryObject? {
    newGeometry { () throws(Q3Error) in try marker(markerData.pointee) }
}

@c @implementation
public func Q3Marker_Submit(_ markerData: UnsafePointer<TQ3MarkerData>, _ view: TQ3ViewObject) -> TQ3Status {
    submitGeometry(view) { () throws(Q3Error) in try marker(markerData.pointee) }
}

@c @implementation
public func Q3Marker_SetData(_ geometry: TQ3GeometryObject, _ markerData: UnsafePointer<TQ3MarkerData>) -> TQ3Status {
    setData(geometry) { () throws(Q3Error) in try marker(markerData.pointee) }
}

@c @implementation
public func Q3Marker_GetData(_ geometry: TQ3GeometryObject, _ markerData: UnsafeMutablePointer<TQ3MarkerData>) -> TQ3Status {
    getData(geometry, Q3MarkerData.self) { data, set in
        markerData.pointee = TQ3MarkerData(location: TQ3Point3D(data.location), xOffset: TQ3Int32(truncatingIfNeeded: data.xOffset),
                                           yOffset: TQ3Int32(truncatingIfNeeded: data.yOffset),
                                           bitmap: TQ3Bitmap(data.bitmap), markerAttributeSet: cSet(set))
    }
}

@c @implementation
public func Q3Marker_EmptyData(_ markerData: UnsafeMutablePointer<TQ3MarkerData>) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    emptyBitmap(&markerData.pointee.bitmap)
    dispose(markerData.pointee.markerAttributeSet)
    markerData.pointee.markerAttributeSet = nil
    return kQ3Success
}

@c @implementation
public func Q3Marker_SetPosition(_ marker: TQ3GeometryObject, _ location: UnsafePointer<TQ3Point3D>) -> TQ3Status {
    change(marker, Q3MarkerData.self) { $0.location = location.pointee.q3 }
}

@c @implementation
public func Q3Marker_GetPosition(_ marker: TQ3GeometryObject, _ location: UnsafeMutablePointer<TQ3Point3D>) -> TQ3Status {
    read(marker, Q3MarkerData.self) { location.pointee = TQ3Point3D($0.location) }
}

@c @implementation
public func Q3Marker_SetXOffset(_ marker: TQ3GeometryObject, _ xOffset: TQ3Int32) -> TQ3Status {
    change(marker, Q3MarkerData.self) { $0.xOffset = Int(xOffset) }
}

@c @implementation
public func Q3Marker_GetXOffset(_ marker: TQ3GeometryObject, _ xOffset: UnsafeMutablePointer<TQ3Int32>) -> TQ3Status {
    read(marker, Q3MarkerData.self) { xOffset.pointee = TQ3Int32(truncatingIfNeeded: $0.xOffset) }
}

@c @implementation
public func Q3Marker_SetYOffset(_ marker: TQ3GeometryObject, _ yOffset: TQ3Int32) -> TQ3Status {
    change(marker, Q3MarkerData.self) { $0.yOffset = Int(yOffset) }
}

@c @implementation
public func Q3Marker_GetYOffset(_ marker: TQ3GeometryObject, _ yOffset: UnsafeMutablePointer<TQ3Int32>) -> TQ3Status {
    read(marker, Q3MarkerData.self) { yOffset.pointee = TQ3Int32(truncatingIfNeeded: $0.yOffset) }
}

@c @implementation
public func Q3Marker_SetBitmap(_ marker: TQ3GeometryObject, _ bitmap: UnsafePointer<TQ3Bitmap>) -> TQ3Status {
    change(marker, Q3MarkerData.self) { data throws(Q3Error) in data.bitmap = try Q3Bitmap(bitmap.pointee) }
}

/// Writes a copy of the bitmap, whose image the caller frees with `Q3Bitmap_Empty`.
@c @implementation
public func Q3Marker_GetBitmap(_ marker: TQ3GeometryObject, _ bitmap: UnsafeMutablePointer<TQ3Bitmap>) -> TQ3Status {
    read(marker, Q3MarkerData.self) { bitmap.pointee = TQ3Bitmap($0.bitmap) }
}
