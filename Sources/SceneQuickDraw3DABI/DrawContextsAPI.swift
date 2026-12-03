// QD3DDrawContext.h: draw contexts and pixmap draw contexts.

import CQuickDraw3D
import SceneQuickDraw3D
import Synchronization

extension TQ3Area {
    init(_ area: Q3Area) { self.init(min: TQ3Point2D(area.min), max: TQ3Point2D(area.max)) }
    var q3: Q3Area { Q3Area(min: min.q3, max: max.q3) }
}

/// `kQ3DrawContextTypePixmap`: a draw context over a pixmap the program owns, which `Rasterizer` draws each
/// frame into. The pixmap is kept as the program gave it, for `Q3PixmapDrawContext_GetPixmap`.
final class PixmapDrawContext: Q3PixmapDrawContext {

    private(set) var source: TQ3Pixmap

    init(pixmap: TQ3Pixmap, data: Q3DrawContextData) throws(Q3Error) {
        source = pixmap
        super.init(pixmap: try Q3PixmapBuffer(pixmap), data: data)
        rasterize = Rasterizer.snapshot
    }

    func setPixmap(_ pixmap: TQ3Pixmap) throws(Q3Error) {
        self.pixmap = try Q3PixmapBuffer(pixmap)
        source = pixmap
    }
}

extension Q3PixmapBuffer {
    /// The program's pixmap, refused when its pixel type or byte order isn't one QuickDraw 3D has.
    init(_ pixmap: TQ3Pixmap) throws(Q3Error) {
        self.init(bytes: UnsafeMutableRawBufferPointer(start: pixmap.image, count: Int(pixmap.rowBytes) * Int(pixmap.height)),
                  width: Int(pixmap.width), height: Int(pixmap.height), rowBytes: Int(pixmap.rowBytes),
                  pixelType: try enumValue(pixmap.pixelType.rawValue), byteOrder: try enumValue(pixmap.byteOrder.rawValue))
    }
}

extension Q3DrawContextData {
    /// A copy of the mask's image is kept when the mask state is on; with it off, the mask is left out.
    init(_ data: TQ3DrawContextData) throws(Q3Error) {
        self.init(clearImageMethod: try enumValue(data.clearImageMethod.rawValue), clearImageColor: data.clearImageColor.q3,
                  isDoubleBuffered: data.doubleBufferState.isTrue)
        pane = data.pane.q3
        paneState = data.paneState.isTrue
        maskState = data.maskState.isTrue
        if maskState { mask = try Q3Bitmap(data.mask) }
    }
}

extension TQ3DrawContextData {
    /// The context's data, with its whole target as the pane when its pane state is off, as Quesa gives it. The
    /// mask's image is the context's own, as Quesa's is: the caller reads it and doesn't free it.
    init(_ context: Q3DrawContext) {
        let data = context.data
        self.init(clearImageMethod: TQ3DrawContextClearImageMethod(rawValue: data.clearImageMethod.rawValue),
                  clearImageColor: TQ3ColorARGB(data.clearImageColor), pane: TQ3Area(context.pane),
                  paneState: TQ3Boolean(data.paneState), mask: maskImage(of: context), maskState: TQ3Boolean(data.maskState),
                  doubleBufferState: TQ3Boolean(data.isDoubleBuffered))
    }
}

/// Each context's mask as `Q3DrawContext_GetData` gives it, its image allocated once for each mask it's had.
private let maskImages = Mutex<[ObjectIdentifier: (mask: Q3Bitmap, address: UInt)]>([:])

private func maskImage(of context: Q3DrawContext) -> TQ3Bitmap {
    guard let mask = context.data.mask else { return TQ3Bitmap() }
    let address = maskImages.withLock { images -> UInt in
        if let kept = images[ObjectIdentifier(context)], kept.mask == mask { return kept.address }
        if let old = images[ObjectIdentifier(context)] { UnsafeMutablePointer<UInt8>(bitPattern: old.address)?.deallocate() }
        let made = TQ3Bitmap(mask)
        images[ObjectIdentifier(context)] = (mask, UInt(bitPattern: made.image))
        return UInt(bitPattern: made.image)
    }
    return TQ3Bitmap(image: UnsafeMutablePointer(bitPattern: address), width: TQ3Uns32(mask.width),
                     height: TQ3Uns32(mask.height), rowBytes: TQ3Uns32(mask.rowBytes),
                     bitOrder: TQ3Endian(rawValue: mask.bitOrder.rawValue))
}

private func drawContext(_ handle: TQ3DrawContextObject) throws(Q3Error) -> Q3DrawContext {
    try object(handle, as: Q3DrawContext.self)
}

// MARK: - Draw contexts

@c @implementation
public func Q3DrawContext_GetType(_ drawContext: TQ3DrawContextObject) -> TQ3ObjectType {
    subtype(of: drawContext, below: .drawContext)
}

@c @implementation
public func Q3DrawContext_SetData(_ context: TQ3DrawContextObject, _ contextData: UnsafePointer<TQ3DrawContextData>) -> TQ3Status {
    attempt { () throws(Q3Error) in try drawContext(context).data = try Q3DrawContextData(contextData.pointee) }
}

@c @implementation
public func Q3DrawContext_GetData(_ context: TQ3DrawContextObject, _ contextData: UnsafeMutablePointer<TQ3DrawContextData>) -> TQ3Status {
    attempt { () throws(Q3Error) in contextData.pointee = TQ3DrawContextData(try drawContext(context)) }
}

@c @implementation
public func Q3DrawContext_SetClearImageColor(_ context: TQ3DrawContextObject, _ color: UnsafePointer<TQ3ColorARGB>) -> TQ3Status {
    attempt { () throws(Q3Error) in try drawContext(context).data.clearImageColor = color.pointee.q3 }
}

@c @implementation
public func Q3DrawContext_GetClearImageColor(_ context: TQ3DrawContextObject, _ color: UnsafeMutablePointer<TQ3ColorARGB>) -> TQ3Status {
    attempt { () throws(Q3Error) in color.pointee = TQ3ColorARGB(try drawContext(context).data.clearImageColor) }
}

/// Sets the pane, which is drawn into once the pane state is on.
@c @implementation
public func Q3DrawContext_SetPane(_ context: TQ3DrawContextObject, _ pane: UnsafePointer<TQ3Area>) -> TQ3Status {
    attempt { () throws(Q3Error) in try drawContext(context).data.pane = pane.pointee.q3 }
}

/// The pane when its state is on, or the whole target.
@c @implementation
public func Q3DrawContext_GetPane(_ context: TQ3DrawContextObject, _ pane: UnsafeMutablePointer<TQ3Area>) -> TQ3Status {
    attempt { () throws(Q3Error) in pane.pointee = TQ3Area(try drawContext(context).pane) }
}

@c @implementation
public func Q3DrawContext_SetPaneState(_ context: TQ3DrawContextObject, _ state: TQ3Boolean) -> TQ3Status {
    attempt { () throws(Q3Error) in try drawContext(context).data.paneState = state.isTrue }
}

@c @implementation
public func Q3DrawContext_GetPaneState(_ context: TQ3DrawContextObject, _ state: UnsafeMutablePointer<TQ3Boolean>) -> TQ3Status {
    attempt { () throws(Q3Error) in state.pointee = TQ3Boolean(try drawContext(context).data.paneState) }
}

@c @implementation
public func Q3DrawContext_SetClearImageMethod(_ context: TQ3DrawContextObject, _ method: TQ3DrawContextClearImageMethod) -> TQ3Status {
    attempt { () throws(Q3Error) in try drawContext(context).data.clearImageMethod = try enumValue(method.rawValue) }
}

@c @implementation
public func Q3DrawContext_GetClearImageMethod(_ context: TQ3DrawContextObject,
                                             _ method: UnsafeMutablePointer<TQ3DrawContextClearImageMethod>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        method.pointee = TQ3DrawContextClearImageMethod(rawValue: try drawContext(context).data.clearImageMethod.rawValue)
    }
}

/// Turns the mask on or off. Pixmap draw contexts clip what they draw to it; other targets keep it unused.
@c @implementation
public func Q3DrawContext_SetMaskState(_ context: TQ3DrawContextObject, _ state: TQ3Boolean) -> TQ3Status {
    attempt { () throws(Q3Error) in try drawContext(context).data.maskState = state.isTrue }
}

@c @implementation
public func Q3DrawContext_GetMaskState(_ context: TQ3DrawContextObject, _ state: UnsafeMutablePointer<TQ3Boolean>) -> TQ3Status {
    attempt { () throws(Q3Error) in state.pointee = TQ3Boolean(try drawContext(context).data.maskState) }
}

/// Keeps a copy of the mask's image.
@c @implementation
public func Q3DrawContext_SetMask(_ context: TQ3DrawContextObject, _ mask: UnsafePointer<TQ3Bitmap>) -> TQ3Status {
    attempt { () throws(Q3Error) in try drawContext(context).data.mask = try Q3Bitmap(mask.pointee) }
}

/// Writes a copy of the mask, which the caller frees with `Q3Bitmap_Empty`; a context with no mask gives an empty
/// bitmap, its image NULL.
@c @implementation
public func Q3DrawContext_GetMask(_ context: TQ3DrawContextObject, _ mask: UnsafeMutablePointer<TQ3Bitmap>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        if let bitmap = try drawContext(context).data.mask {
            mask.pointee = TQ3Bitmap(bitmap)
        } else {
            zero(mask)
        }
    }
}

@c @implementation
public func Q3DrawContext_SetDoubleBufferState(_ context: TQ3DrawContextObject, _ state: TQ3Boolean) -> TQ3Status {
    attempt { () throws(Q3Error) in try drawContext(context).data.isDoubleBuffered = state.isTrue }
}

@c @implementation
public func Q3DrawContext_GetDoubleBufferState(_ context: TQ3DrawContextObject, _ state: UnsafeMutablePointer<TQ3Boolean>) -> TQ3Status {
    attempt { () throws(Q3Error) in state.pointee = TQ3Boolean(try drawContext(context).data.isDoubleBuffered) }
}

// MARK: - Pixmap draw contexts

@c @implementation
public func Q3PixmapDrawContext_New(_ contextData: UnsafePointer<TQ3PixmapDrawContextData>) -> TQ3DrawContextObject? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3DrawContextObject? in
        let data = contextData.pointee
        return handle(try PixmapDrawContext(pixmap: data.pixmap, data: try Q3DrawContextData(data.drawContextData)))
    }
}

@c @implementation
public func Q3PixmapDrawContext_SetPixmap(_ drawContext: TQ3DrawContextObject, _ pixmap: UnsafePointer<TQ3Pixmap>) -> TQ3Status {
    attempt { () throws(Q3Error) in try object(drawContext, as: PixmapDrawContext.self).setPixmap(pixmap.pointee) }
}

@c @implementation
public func Q3PixmapDrawContext_GetPixmap(_ drawContext: TQ3DrawContextObject, _ pixmap: UnsafeMutablePointer<TQ3Pixmap>) -> TQ3Status {
    attempt { () throws(Q3Error) in pixmap.pointee = try object(drawContext, as: PixmapDrawContext.self).source }
}

// MARK: - Validation

/// Each draw context's edit index when its renderer last cleared its validation flags.
private final class Validation: @unchecked Sendable {
    weak var context: Q3DrawContext?
    let editIndex: UInt32

    init(_ context: Q3DrawContext) {
        self.context = context
        editIndex = context.editIndex
    }
}

private let validations = Mutex<[ObjectIdentifier: Validation]>([:])

/// Marks the draw context's state as what its renderer has seen.
@c @implementation
public func Q3XDrawContext_ClearValidationFlags(_ drawContext: TQ3DrawContextObject) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let context = try SceneQuickDraw3DABI.drawContext(drawContext)
        validations.withLock { validations in
            validations = validations.filter { $0.value.context != nil }
            validations[ObjectIdentifier(context)] = Validation(context)
        }
    }
}

/// `kQ3XDrawContextValidationAll` when the draw context has changed since its flags were last cleared, or never
/// were; `kQ3XDrawContextValidationClearFlags` when it hasn't. The engine doesn't tell one part of its state from
/// another, so a change marks all of it.
@c @implementation
public func Q3XDrawContext_GetValidationFlags(_ drawContext: TQ3DrawContextObject,
                                              _ validationFlags: UnsafeMutablePointer<TQ3XDrawContextValidation>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let context = try SceneQuickDraw3DABI.drawContext(drawContext)
        let seen = validations.withLock { $0[ObjectIdentifier(context)].flatMap { $0.context === context ? $0.editIndex : nil } }
        validationFlags.pointee = seen == context.editIndex ? TQ3XDrawContextValidation(kQ3XDrawContextValidationClearFlags.rawValue)
                                                            : TQ3XDrawContextValidation(kQ3XDrawContextValidationAll.rawValue)
    }
}
