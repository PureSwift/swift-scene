// QD3DDrawContext.h's draw regions: the pixels a plug-in renderer draws into.
//
// A region's handle is the engine's region, which its draw context owns. What its functions point a program to, its
// descriptor, transform and clip mask, is memory kept with the region, good until the function's next call.

import CQuickDraw3D
import SceneQuickDraw3D

/// What a region keeps for C: the structures its functions point to, and the renderer's private data with the method
/// that frees it.
private final class RegionData {
    let descriptor = UnsafeMutablePointer<TQ3XDrawRegionDescriptor>.allocate(capacity: 1)
    let transform = UnsafeMutablePointer<TQ3Matrix4x4>.allocate(capacity: 1)
    private let mask = UnsafeMutablePointer<TQ3Bitmap>.allocate(capacity: 1)
    private var maskImage: UnsafeMutablePointer<TQ3Uns8>?
    var rendererPrivate: UnsafeMutableRawPointer?
    var deleteMethod: TQ3XDrawRegionRendererPrivateDeleteMethod?
    var usesDefaultRenderer = false

    init() {
        descriptor.initialize(to: TQ3XDrawRegionDescriptor())
        transform.initialize(to: TQ3Matrix4x4(.identity))
        mask.initialize(to: TQ3Bitmap())
    }

    /// The bitmap as C reads it, in memory that replaces the last one's.
    func store(_ bitmap: Q3Bitmap?) -> UnsafeMutablePointer<TQ3Bitmap>? {
        maskImage?.deallocate()
        maskImage = nil
        guard let bitmap else { return nil }
        // A renderer reads it a 32-bit word at a time.
        let image = UnsafeMutableRawPointer.allocate(byteCount: max(bitmap.image.count, 4), alignment: 4)
            .initializeMemory(as: TQ3Uns8.self, repeating: 0, count: max(bitmap.image.count, 4))
        for (index, byte) in bitmap.image.enumerated() { image[index] = byte }
        maskImage = image
        mask.pointee = TQ3Bitmap(image: image, width: TQ3Uns32(bitmap.width), height: TQ3Uns32(bitmap.height),
                                 rowBytes: TQ3Uns32(bitmap.rowBytes), bitOrder: TQ3Endian(rawValue: bitmap.bitOrder.rawValue))
        return mask
    }

    /// Frees the renderer's data through its method.
    func deletePrivate() {
        let data = rendererPrivate, delete = deleteMethod
        rendererPrivate = nil
        deleteMethod = nil
        if data != nil { delete?(data) }
    }

    deinit {
        deletePrivate()
        maskImage?.deallocate()
        mask.deallocate()
        descriptor.deallocate()
        transform.deallocate()
    }
}

private func region(_ handle: TQ3XDrawRegion) -> Q3DrawRegion {
    Unmanaged<Q3DrawRegion>.fromOpaque(UnsafeRawPointer(handle)).takeUnretainedValue()
}

private func data(_ region: Q3DrawRegion) -> RegionData {
    if let data = region.rendererData as? RegionData { return data }
    let data = RegionData()
    region.rendererData = data
    return data
}

extension TQ3XDevicePixelType {
    init(_ type: Q3PixelType) {
        self = switch type {
        case .rgb32: kQ3XDevicePixelTypeRGB32
        case .argb32: kQ3XDevicePixelTypeARGB32
        case .rgb24: kQ3XDevicePixelTypeRGB24
        case .rgb16: kQ3XDevicePixelTypeRGB16
        case .argb16: kQ3XDevicePixelTypeARGB16
        case .rgb16_565: kQ3XDevicePixelTypeRGB16_565
        }
    }
}

extension TQ3XColorDescriptor {
    /// Each component's lowest bit, and its bits before they're shifted there; no alpha has none.
    init(_ type: Q3PixelType) {
        func make(_ red: (UInt32, UInt32), _ green: (UInt32, UInt32), _ blue: (UInt32, UInt32),
                  _ alpha: (UInt32, UInt32) = (0, 0)) -> TQ3XColorDescriptor {
            TQ3XColorDescriptor(redShift: red.0, redMask: red.1, greenShift: green.0, greenMask: green.1,
                                blueShift: blue.0, blueMask: blue.1, alphaShift: alpha.0, alphaMask: alpha.1)
        }
        self = switch type {
        case .rgb32, .rgb24: make((16, 0xFF), (8, 0xFF), (0, 0xFF))
        case .argb32: make((16, 0xFF), (8, 0xFF), (0, 0xFF), (24, 0xFF))
        case .rgb16: make((10, 0x1F), (5, 0x1F), (0, 0x1F))
        case .argb16: make((10, 0x1F), (5, 0x1F), (0, 0x1F), (15, 1))
        case .rgb16_565: make((11, 0x1F), (5, 0x3F), (0, 0x1F))
        }
    }
}

/// Starts the region and describes its pixels.
private func start(_ region: Q3DrawRegion, _ services: TQ3XDrawRegionServices)
    throws(Q3Error) -> (descriptor: UnsafeMutablePointer<TQ3XDrawRegionDescriptor>, image: UnsafeMutableRawPointer?) {
    let pixels = try region.start(clearing: services & TQ3Uns32(kQ3XDrawRegionServicesClearFlag.rawValue) != 0)
    let data = data(region)
    let byteOrder = TQ3Endian(rawValue: pixels.byteOrder.rawValue)
    data.descriptor.pointee = TQ3XDrawRegionDescriptor(
        width: TQ3Uns32(region.windowSize.x), height: TQ3Uns32(region.windowSize.y), rowBytes: TQ3Uns32(pixels.rowBytes),
        pixelSize: TQ3Uns32(pixels.pixelType.bytesPerPixel), pixelType: TQ3XDevicePixelType(pixels.pixelType),
        colorDescriptor: TQ3XColorDescriptor(pixels.pixelType), bitOrder: kQ3EndianBig, byteOrder: byteOrder,
        clipMask: data.store(region.clipMask))
    return (data.descriptor, pixels.bytes.baseAddress)
}

// MARK: - Regions

/// The draw context's one region, or NULL for a draw context with no pixels to draw into.
@c @implementation
public func Q3XDrawContext_GetDrawRegion(_ drawContext: TQ3DrawContextObject,
                                         _ drawRegion: UnsafeMutablePointer<TQ3XDrawRegion?>) -> TQ3Status {
    drawRegion.pointee = nil
    return attempt { () throws(Q3Error) in
        drawRegion.pointee = try object(drawContext, as: Q3DrawContext.self).drawRegion
            .map { OpaquePointer(Unmanaged.passUnretained($0).toOpaque()) }
    }
}

/// NULL: a draw context has one region.
@c @implementation
public func Q3XDrawRegion_GetNextRegion(_ drawRegion: TQ3XDrawRegion,
                                        _ nextDrawRegion: UnsafeMutablePointer<TQ3XDrawRegion?>) -> TQ3Status {
    attempt { () throws(Q3Error) in nextDrawRegion.pointee = nil }
}

@c @implementation
public func Q3XDrawRegion_IsActive(_ drawRegion: TQ3XDrawRegion, _ isActive: UnsafeMutablePointer<TQ3Boolean>) -> TQ3Status {
    attempt { () throws(Q3Error) in isActive.pointee = TQ3Boolean(region(drawRegion).isActive) }
}

/// The same as `Q3XDrawRegion_StartAccessToImageBuffer`, but that it doesn't say where the pixels are.
@c @implementation
public func Q3XDrawRegion_Start(_ drawRegion: TQ3XDrawRegion, _ services: TQ3XDrawRegionServices,
                                _ descriptor: UnsafeMutablePointer<UnsafeMutablePointer<TQ3XDrawRegionDescriptor>?>) -> TQ3Status {
    attempt { () throws(Q3Error) in descriptor.pointee = try start(region(drawRegion), services).descriptor }
}

@c @implementation
public func Q3XDrawRegion_StartAccessToImageBuffer(_ drawRegion: TQ3XDrawRegion, _ services: TQ3XDrawRegionServices,
                                                   _ descriptor: UnsafeMutablePointer<UnsafeMutablePointer<TQ3XDrawRegionDescriptor>?>,
                                                   _ image: UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> TQ3Status {
    attempt { () throws(Q3Error) in (descriptor.pointee, image.pointee) = try start(region(drawRegion), services) }
}

@c @implementation
public func Q3XDrawRegion_End(_ drawRegion: TQ3XDrawRegion) -> TQ3Status {
    attempt { () throws(Q3Error) in region(drawRegion).end() }
}

// MARK: - Place and size

@c @implementation
public func Q3XDrawRegion_GetDeviceScaleX(_ drawRegion: TQ3XDrawRegion, _ deviceScaleX: UnsafeMutablePointer<Float>) -> TQ3Status {
    attempt { () throws(Q3Error) in deviceScaleX.pointee = Float(region(drawRegion).deviceSize.x) }
}

@c @implementation
public func Q3XDrawRegion_GetDeviceScaleY(_ drawRegion: TQ3XDrawRegion, _ deviceScaleY: UnsafeMutablePointer<Float>) -> TQ3Status {
    attempt { () throws(Q3Error) in deviceScaleY.pointee = Float(region(drawRegion).deviceSize.y) }
}

@c @implementation
public func Q3XDrawRegion_GetDeviceOffsetX(_ drawRegion: TQ3XDrawRegion, _ deviceOffsetX: UnsafeMutablePointer<Float>) -> TQ3Status {
    attempt { () throws(Q3Error) in deviceOffsetX.pointee = Float(region(drawRegion).deviceOffset.x) }
}

@c @implementation
public func Q3XDrawRegion_GetDeviceOffsetY(_ drawRegion: TQ3XDrawRegion, _ deviceOffsetY: UnsafeMutablePointer<Float>) -> TQ3Status {
    attempt { () throws(Q3Error) in deviceOffsetY.pointee = Float(region(drawRegion).deviceOffset.y) }
}

@c @implementation
public func Q3XDrawRegion_GetWindowScaleX(_ drawRegion: TQ3XDrawRegion, _ windowScaleX: UnsafeMutablePointer<Float>) -> TQ3Status {
    attempt { () throws(Q3Error) in windowScaleX.pointee = Float(region(drawRegion).windowSize.x) }
}

@c @implementation
public func Q3XDrawRegion_GetWindowScaleY(_ drawRegion: TQ3XDrawRegion, _ windowScaleY: UnsafeMutablePointer<Float>) -> TQ3Status {
    attempt { () throws(Q3Error) in windowScaleY.pointee = Float(region(drawRegion).windowSize.y) }
}

@c @implementation
public func Q3XDrawRegion_GetWindowOffsetX(_ drawRegion: TQ3XDrawRegion, _ windowOffsetX: UnsafeMutablePointer<Float>) -> TQ3Status {
    attempt { () throws(Q3Error) in windowOffsetX.pointee = Float(region(drawRegion).windowOffset.x) }
}

@c @implementation
public func Q3XDrawRegion_GetWindowOffsetY(_ drawRegion: TQ3XDrawRegion, _ windowOffsetY: UnsafeMutablePointer<Float>) -> TQ3Status {
    attempt { () throws(Q3Error) in windowOffsetY.pointee = Float(region(drawRegion).windowOffset.y) }
}

@c @implementation
public func Q3XDrawRegion_GetDeviceTransform(_ drawRegion: TQ3XDrawRegion,
                                             _ deviceTransform: UnsafeMutablePointer<UnsafeMutablePointer<TQ3Matrix4x4>?>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let region = region(drawRegion)
        let data = data(region)
        data.transform.pointee = TQ3Matrix4x4(region.deviceTransform)
        deviceTransform.pointee = data.transform
    }
}

// MARK: - Clipping

@c @implementation
public func Q3XDrawRegion_GetClipFlags(_ drawRegion: TQ3XDrawRegion,
                                       _ clipMaskState: UnsafeMutablePointer<TQ3XClipMaskState>) -> TQ3Status {
    attempt { () throws(Q3Error) in clipMaskState.pointee = TQ3XClipMaskState(rawValue: region(drawRegion).clipState.rawValue) }
}

/// Once the region's started, the mask its descriptor has.
@c @implementation
public func Q3XDrawRegion_GetClipMask(_ drawRegion: TQ3XDrawRegion,
                                      _ clipMask: UnsafeMutablePointer<UnsafeMutablePointer<TQ3Bitmap>?>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let region = region(drawRegion)
        let data = data(region)
        // A renderer asks for every line it draws, and the mask can't change while it does.
        if region.isStarted { return clipMask.pointee = data.descriptor.pointee.clipMask }
        clipMask.pointee = data.store(region.clipMask)
    }
}

/// There's no QuickDraw to have a region.
@c @implementation
public func Q3XDrawRegion_GetClipRegion(_ drawRegion: TQ3XDrawRegion, _ clipRegion: UnsafeMutablePointer<RgnHandle?>) -> TQ3Status {
    clipRegion.pointee = nil
    return attempt { () throws(Q3Error) in throw .unsupportedFunctionality }
}

/// There are no QuickDraw graphics devices.
@c @implementation
public func Q3XDrawRegion_GetGDHandle(_ drawRegion: TQ3XDrawRegion, _ gdHandle: UnsafeMutablePointer<GDHandle?>) -> TQ3Status {
    gdHandle.pointee = nil
    return attempt { () throws(Q3Error) in throw .unsupportedFunctionality }
}

// MARK: - The renderer's data

/// Keeps the renderer's data with the region, after freeing what it kept before.
@c @implementation
public func Q3XDrawRegion_SetRendererPrivate(_ drawRegion: TQ3XDrawRegion, _ rendererPrivate: UnsafeRawPointer?,
                                             _ deleteMethod: TQ3XDrawRegionRendererPrivateDeleteMethod?) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let data = data(region(drawRegion))
        let new = UnsafeMutableRawPointer(mutating: rendererPrivate)
        if data.rendererPrivate != new { data.deletePrivate() }
        data.rendererPrivate = new
        data.deleteMethod = deleteMethod
    }
}

@c @implementation
public func Q3XDrawRegion_GetRendererPrivate(_ drawRegion: TQ3XDrawRegion,
                                             _ rendererPrivate: UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> TQ3Status {
    attempt { () throws(Q3Error) in rendererPrivate.pointee = data(region(drawRegion)).rendererPrivate }
}

/// Kept, and changes nothing: the view's renderer draws whatever it says.
@c @implementation
public func Q3XDrawRegion_SetUseDefaultRendererFlag(_ drawRegion: TQ3XDrawRegion, _ flag: TQ3Boolean) -> TQ3Status {
    attempt { () throws(Q3Error) in data(region(drawRegion)).usesDefaultRenderer = flag.isTrue }
}

@c @implementation
public func Q3XDrawRegion_GetUseDefaultRendererFlag(_ drawRegion: TQ3XDrawRegion, _ flag: UnsafeMutablePointer<TQ3Boolean>) -> TQ3Status {
    attempt { () throws(Q3Error) in flag.pointee = TQ3Boolean(data(region(drawRegion)).usesDefaultRenderer) }
}
