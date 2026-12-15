// QD3DViewer.h: the 3D Viewer, and QD3DHost.h's methods, which give it the program's Toolbox.

import CQuickDraw3D
import SceneCore
import SceneQuickDraw3D
import Synchronization

private let paramErr: OSErr = -50
private let noTypeErr: OSErr = -102
private let noErr: OSErr = 0

/// `Boolean`, as a function returns it: Swift takes MacTypes.h's for its own `Bool`, and QD3DViewer.h's for the byte it
/// is.
#if canImport(Darwin)
public typealias MacBoolean = Bool
#else
public typealias MacBoolean = UInt8

private extension UInt8 {
    init(_ value: Bool) { self = value ? 1 : 0 }
}
#endif

// MARK: - The host's Toolbox

/// The Toolbox's methods, kept as `Q3Host_SetViewerMethods` was given them. Their reference constant is the
/// Toolbox's to keep safe.
private struct HostToolbox: @unchecked Sendable {
    var methods: TQ3HostViewerMethods
}

private let hostToolbox = Mutex<HostToolbox?>(nil)

/// The methods, taken out of the lock so that one may set them again.
private var host: TQ3HostViewerMethods? { hostToolbox.withLock { $0?.methods } }

@c @implementation
public func Q3Host_SetViewerMethods(_ methods: UnsafePointer<TQ3HostViewerMethods>?) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let toolbox = methods.map { HostToolbox(methods: $0.pointee) }
        hostToolbox.withLock { $0 = toolbox }
    }
}

/// What a viewer asks of the program's Toolbox, through the host's methods. What the host hasn't a method for is done
/// as a viewer without a window system does it.
private final class CViewerToolbox: Q3ViewerToolbox {

    var port: CGrafPtr?
    /// The event being handled, which a drag starts from.
    var event: OpaquePointer?

    override func setCursor(_ cursor: Q3ViewerCursor) {
        guard let host, let method = host.cursor else { return }
        method(port, TQ3HostCursor(rawValue: cursor.rawValue), host.refCon)
    }

    override func chooseItem(of items: [Q3ViewerMenuItem], at button: Q3ViewerRect) -> Int? {
        guard let host, let method = host.menu else { return nil }
        var area = TQ3Area(Q3Area(min: Q3Point2D(Float(button.left), Float(button.top)),
                                  max: Q3Point2D(Float(button.right), Float(button.bottom))))
        let titles = items.map { item in
            item.title.map { title in
                let bytes = Array(title.utf8CString)
                let copy = UnsafeMutablePointer<CChar>.allocate(capacity: bytes.count)
                copy.initialize(from: bytes, count: bytes.count)
                return copy
            }
        }
        defer { for title in titles { title?.deallocate() } }
        let menu = zip(items, titles).map { TQ3HostMenuItem(title: $1.map { UnsafePointer($0) }, isChecked: TQ3Boolean($0.isChecked)) }
        let chosen = menu.withUnsafeBufferPointer { method(port, &area, TQ3Uns32($0.count), $0.baseAddress!, host.refCon) }
        return chosen == 0 ? nil : Int(chosen) - 1
    }

    override func putClipboard(metafile: [UInt8], picture: ImageBuffer?) throws(Q3Error) {
        guard let host, let method = host.putScrap else { return try super.putClipboard(metafile: metafile, picture: picture) }
        let pict = picture.map(Q3Viewer.macintoshPicture) ?? []
        let status = metafile.withUnsafeBytes { metafile in
            pict.withUnsafeBytes { pict in
                method(metafile.baseAddress!, TQ3Uns32(metafile.count), pict.isEmpty ? nil : pict.baseAddress,
                       TQ3Uns32(pict.count), host.refCon)
            }
        }
        guard status == kQ3Success else { throw .macintoshError }
    }

    override func clipboardMetafile() throws(Q3Error) -> [UInt8]? {
        guard let host, let method = host.getScrap else { return try super.clipboardMetafile() }
        var size: TQ3Uns32 = 0
        guard method(nil, &size, host.refCon) == kQ3Success, size > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: Int(size))
        let status = bytes.withUnsafeMutableBytes { method($0.baseAddress!, &size, host.refCon) }
        guard status == kQ3Success, Int(size) <= bytes.count else { throw .macintoshError }
        return Array(bytes.prefix(Int(size)))
    }

    override func drag(metafile: [UInt8]) {
        guard let host, let method = host.drag else { return }
        metafile.withUnsafeBytes { method(port, event, $0.baseAddress!, TQ3Uns32($0.count), host.refCon) }
    }
}

// MARK: - Viewers

/// A C program's viewer: the engine's, and the callbacks the program gave it.
private final class CViewer {

    let engine: Q3Viewer
    let toolbox = CViewerToolbox()

    var drawing: TQ3ViewerDrawingCallbackMethod?
    var drawingData: UnsafeRawPointer?
    /// What the drawing callback last returned.
    var drawingError = noErr

    var windowResize: TQ3ViewerWindowResizeCallbackMethod?
    var windowResizeData: UnsafeRawPointer?
    var paneResize: TQ3ViewerPaneResizeNotifyCallbackMethod?
    var paneResizeData: UnsafeRawPointer?

    var port: CGrafPtr? { toolbox.port }

    init(bounds: Q3ViewerRect, flags: Q3ViewerFlags) {
        engine = Q3Viewer(bounds: bounds, flags: flags)
        engine.toolbox = toolbox
        engine.rasterize = Rasterizer.snapshot
        engine.didDraw = { [unowned self] in
            guard let drawing else { return drawingError = noErr }
            drawingError = drawing(handle, drawingData)
        }
        engine.resizeWindow = { [unowned self] in
            if let windowResize {
                _ = windowResize(handle, windowResizeData)
            } else if let host, let grow = host.grow {
                grow(port, host.refCon)
            } else {
                return false
            }
            return true
        }
    }

    var handle: OpaquePointer { OpaquePointer(Unmanaged.passUnretained(self).toOpaque()) }

    /// Draws into the window and graphics port a `CGrafPtr` is: a window was a port on the Macintosh.
    func setPort(_ port: CGrafPtr?) {
        guard let port else {
            toolbox.port = nil
            engine.drawContext = nil
            return
        }
        let context = MacDrawContext(port: port)
        toolbox.port = port
        engine.drawContext = context
        context.dispose()
    }

    /// Runs a drawing function, with the drawing callback's error the program's to see.
    func draw(_ body: () throws(Q3Error) -> Void) throws(Q3Error) -> OSErr {
        drawingError = noErr
        try body()
        return drawingError
    }

    /// Draws the picture after a change, when there's a port to draw into.
    func redraw() throws(Q3Error) -> OSErr {
        guard engine.drawContext != nil else { return noErr }
        return try draw { () throws(Q3Error) in try engine.drawContent() }
    }

    /// Draws everything after an edit, which the program's menus don't track the drawing of.
    func redrawAll() throws(Q3Error) -> OSErr {
        guard engine.drawContext != nil else { return noErr }
        return try draw { () throws(Q3Error) in try engine.draw() }
    }
}

/// The viewers the program has, so that anything else it passes is refused, and the blocks `Q3ViewerWriteData` gave
/// it, which go with the last viewer.
private struct Viewers: @unchecked Sendable {
    var viewers: [OpaquePointer: CViewer] = [:]
    var blocks: [UnsafeMutableRawPointer] = []
}

private let viewers = Mutex(Viewers())

private func viewer(_ handle: TQ3ViewerObject?) throws(Q3Error) -> CViewer {
    guard let handle else { throw .nullParameter }
    // The compiler can't see that a viewer, like the rest of QuickDraw 3D's objects, is used by one thread at a time.
    let box = viewers.withLock { UncheckedViewer(viewer: $0.viewers[handle]) }
    guard let viewer = box.viewer else { throw .invalidObject }
    return viewer
}

private struct UncheckedViewer: @unchecked Sendable {
    var viewer: CViewer?
}

/// A viewer function: `paramErr` and the QuickDraw 3D error behind it, when its body throws one.
private func viewerCall(_ handle: TQ3ViewerObject?, _ body: (CViewer) throws(Q3Error) -> OSErr) -> OSErr {
    attempt(failing: paramErr) { () throws(Q3Error) -> OSErr in try body(try viewer(handle)) }
}

/// A viewer function that only succeeds or fails.
private func viewerDo(_ handle: TQ3ViewerObject?, _ body: (CViewer) throws(Q3Error) -> Void) -> OSErr {
    viewerCall(handle) { viewer throws(Q3Error) in
        try body(viewer)
        return noErr
    }
}

/// A viewer function that says whether it did something.
private func viewerAsk(_ handle: TQ3ViewerObject?, _ body: (CViewer) throws(Q3Error) -> Bool) -> MacBoolean {
    attempt(failing: false) { () throws(Q3Error) -> Bool in try body(try viewer(handle)) } ? MacBoolean(true) : MacBoolean(false)
}

/// A pointer the program mustn't leave NULL.
private func given<T>(_ value: T?) throws(Q3Error) -> T {
    guard let value else { throw .nullParameter }
    return value
}

private extension Q3ViewerRect {
    init(_ rect: TQ3ViewerRect) { self.init(left: Int(rect.left), top: Int(rect.top), right: Int(rect.right), bottom: Int(rect.bottom)) }

    var rect: TQ3ViewerRect {
        TQ3ViewerRect(top: Int16(clamping: top), left: Int16(clamping: left), bottom: Int16(clamping: bottom), right: Int16(clamping: right))
    }
}

// MARK: - Creating and destroying viewers

@c @implementation
public func Q3ViewerNew(_ port: CGrafPtr?, _ rect: UnsafePointer<TQ3ViewerRect>?, _ flags: TQ3Uns32) -> TQ3ViewerObject? {
    guard Q3Initialize() == kQ3Success else { return nil }
    let made = attempt(failing: nil) { () throws(Q3Error) -> OpaquePointer? in
        let flags = flags == 0 ? Q3ViewerFlags.default : Q3ViewerFlags(rawValue: flags)
        let viewer = CViewer(bounds: Q3ViewerRect(try given(rect).pointee), flags: flags)
        viewer.setPort(port)
        let handle = viewer.handle, box = UncheckedViewer(viewer: viewer)
        viewers.withLock { $0.viewers[handle] = box.viewer }
        return handle
    }
    if made == nil { _ = Q3Exit() }
    return made
}

@c @implementation
public func Q3ViewerDispose(_ theViewer: TQ3ViewerObject?) -> OSErr {
    let disposed = viewerDo(theViewer) { viewer throws(Q3Error) in
        let handle = viewer.handle
        viewers.withLock { all in
            all.viewers[handle] = nil
            guard all.viewers.isEmpty else { return }
            for block in all.blocks { block.deallocate() }
            all.blocks = []
        }
    }
    if disposed == noErr { _ = Q3Exit() }
    return disposed
}

// MARK: - Data

@c @implementation
public func Q3ViewerUseFile(_ theViewer: TQ3ViewerObject?, _ refNum: TQ3Int32) -> OSErr {
    viewerDo(theViewer) { viewer throws(Q3Error) in
        let storage = CMacintoshStorage(descriptor: refNum)
        defer { storage.dispose() }
        try viewer.engine.use(storage)
    }
}

@c @implementation
public func Q3ViewerUseData(_ theViewer: TQ3ViewerObject?, _ data: UnsafeRawPointer?, _ size: TQ3Int32) -> OSErr {
    viewerDo(theViewer) { viewer throws(Q3Error) in
        guard size > 0 else { throw .parameterOutOfRange }
        let storage = Q3MemoryStorage(Array(UnsafeRawBufferPointer(start: try given(data), count: Int(size))))
        defer { storage.dispose() }
        try viewer.engine.use(storage)
    }
}

@c @implementation
public func Q3ViewerWriteFile(_ theViewer: TQ3ViewerObject?, _ refNum: TQ3Int32) -> OSErr {
    viewerDo(theViewer) { viewer throws(Q3Error) in
        let storage = CMacintoshStorage(descriptor: refNum)
        defer { storage.dispose() }
        try viewer.engine.write(to: storage)
    }
}

@c @implementation
public func Q3ViewerWriteData(_ theViewer: TQ3ViewerObject?, _ data: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> TQ3Uns32 {
    attempt(failing: 0) { () throws(Q3Error) -> TQ3Uns32 in
        let data = try given(data)
        data.pointee = nil
        let metafile = try viewer(theViewer).engine.metafile()
        let block = UnsafeMutableRawPointer.allocate(byteCount: max(1, metafile.count), alignment: 16)
        metafile.withUnsafeBytes { block.copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
        data.pointee = block
        let address = UInt(bitPattern: block)
        viewers.withLock { $0.blocks.append(UnsafeMutableRawPointer(bitPattern: address)!) }
        return TQ3Uns32(metafile.count)
    }
}

// MARK: - Drawing

@c @implementation
public func Q3ViewerDraw(_ theViewer: TQ3ViewerObject?) -> OSErr {
    viewerCall(theViewer) { viewer throws(Q3Error) in try viewer.draw { () throws(Q3Error) in try viewer.engine.draw() } }
}

@c @implementation
public func Q3ViewerDrawContent(_ theViewer: TQ3ViewerObject?) -> OSErr {
    viewerCall(theViewer) { viewer throws(Q3Error) in try viewer.draw { () throws(Q3Error) in try viewer.engine.drawContent() } }
}

@c @implementation
public func Q3ViewerDrawControlStrip(_ theViewer: TQ3ViewerObject?) -> OSErr {
    viewerCall(theViewer) { viewer throws(Q3Error) in
        try viewer.draw { () throws(Q3Error) in try viewer.engine.drawControlStrip() }
    }
}

@c @implementation
public func Q3ViewerGetPict(_ theViewer: TQ3ViewerObject?) -> PicHandle? {
    attempt(failing: nil) { () throws(Q3Error) -> PicHandle? in
        let viewer = try viewer(theViewer)
        guard let host, let method = host.handle else { throw .unsupportedFunctionality }
        let pict = Q3Viewer.macintoshPicture(of: try viewer.engine.picture())
        guard let made = pict.withUnsafeBytes({ method($0.baseAddress!, TQ3Uns32($0.count), host.refCon) }) else { throw .outOfMemory }
        return UnsafeMutableRawPointer(made).assumingMemoryBound(to: PicHandle.Pointee.self)
    }
}

// MARK: - Controls

@c @implementation
public func Q3ViewerGetButtonRect(_ theViewer: TQ3ViewerObject?, _ button: TQ3Uns32, _ rect: UnsafeMutablePointer<TQ3ViewerRect>?) -> OSErr {
    viewerDo(theViewer) { viewer throws(Q3Error) in
        guard let place = viewer.engine.rect(of: Q3ViewerFlags(rawValue: button)) else { throw .parameterOutOfRange }
        try given(rect).pointee = place.rect
    }
}

@c @implementation
public func Q3ViewerGetCurrentButton(_ theViewer: TQ3ViewerObject?) -> TQ3Uns32 {
    attempt(failing: 0) { () throws(Q3Error) -> TQ3Uns32 in try viewer(theViewer).engine.currentButton.rawValue }
}

@c @implementation
public func Q3ViewerSetCurrentButton(_ theViewer: TQ3ViewerObject?, _ button: TQ3Uns32) -> OSErr {
    viewerDo(theViewer) { viewer throws(Q3Error) in try viewer.engine.setCurrentButton(Q3ViewerFlags(rawValue: button)) }
}

// MARK: - The model and view

@c @implementation
public func Q3ViewerUseGroup(_ theViewer: TQ3ViewerObject?, _ group: TQ3GroupObject?) -> OSErr {
    viewerDo(theViewer) { viewer throws(Q3Error) in viewer.engine.use(try object(try given(group), as: Q3Group.self)) }
}

@c @implementation
public func Q3ViewerGetGroup(_ theViewer: TQ3ViewerObject?) -> TQ3GroupObject? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3GroupObject? in reference(try viewer(theViewer).engine.model) }
}

@c @implementation
public func Q3ViewerSetBackgroundColor(_ theViewer: TQ3ViewerObject?, _ color: UnsafePointer<TQ3ColorARGB>?) -> OSErr {
    viewerDo(theViewer) { viewer throws(Q3Error) in viewer.engine.background = try given(color).pointee.q3 }
}

@c @implementation
public func Q3ViewerGetBackgroundColor(_ theViewer: TQ3ViewerObject?, _ color: UnsafeMutablePointer<TQ3ColorARGB>?) -> OSErr {
    viewerDo(theViewer) { viewer throws(Q3Error) in try given(color).pointee = TQ3ColorARGB(viewer.engine.background) }
}

/// The viewer's own, without a reference for the program: Apple's documentation has `Q3ViewerGetGroup` add one, and
/// not this.
@c @implementation
public func Q3ViewerGetView(_ theViewer: TQ3ViewerObject?) -> TQ3ViewObject? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3ViewObject? in
        OpaquePointer(Unmanaged<Q3Object>.passUnretained(try viewer(theViewer).engine.view).toOpaque())
    }
}

@c @implementation
public func Q3ViewerRestoreView(_ theViewer: TQ3ViewerObject?) -> OSErr {
    viewerCall(theViewer) { viewer throws(Q3Error) in
        viewer.engine.restoreView()
        return try viewer.redraw()
    }
}

@c @implementation
public func Q3ViewerGetCameraCount(_ theViewer: TQ3ViewerObject?, _ cnt: UnsafeMutablePointer<TQ3Uns32>?) -> OSErr {
    viewerDo(theViewer) { viewer throws(Q3Error) in try given(cnt).pointee = TQ3Uns32(viewer.engine.cameras.count) }
}

@c @implementation
public func Q3ViewerSetCameraByNumber(_ theViewer: TQ3ViewerObject?, _ cameraNo: TQ3Uns32) -> OSErr {
    viewerCall(theViewer) { viewer throws(Q3Error) in
        try viewer.engine.look(fromCamera: Int(cameraNo))
        return try viewer.redraw()
    }
}

@c @implementation
public func Q3ViewerSetCameraByView(_ theViewer: TQ3ViewerObject?, _ viewType: TQ3ViewerCameraView) -> OSErr {
    viewerCall(theViewer) { viewer throws(Q3Error) in
        guard let side = Q3ViewerCameraView(rawValue: viewType.rawValue) else { throw .parameterOutOfRange }
        viewer.engine.look(from: side)
        return try viewer.redraw()
    }
}

// MARK: - State

/// 1.6, as QuickDraw 3D's own.
@c @implementation
public func Q3ViewerGetVersion(_ majorRevision: UnsafeMutablePointer<TQ3Uns32>?, _ minorRevision: UnsafeMutablePointer<TQ3Uns32>?) -> OSErr {
    attempt(failing: paramErr) { () throws(Q3Error) -> OSErr in
        let major = try given(majorRevision), minor = try given(minorRevision)
        major.pointee = 1
        minor.pointee = 6
        return noErr
    }
}

@c @implementation
public func Q3ViewerGetReleaseVersion(_ releaseRevision: UnsafeMutablePointer<TQ3Uns32>?) -> OSErr {
    attempt(failing: paramErr) { () throws(Q3Error) -> OSErr in
        try given(releaseRevision).pointee = 0x0160_8000
        return noErr
    }
}

@c @implementation
public func Q3ViewerSetFlags(_ theViewer: TQ3ViewerObject?, _ flags: TQ3Uns32) -> OSErr {
    viewerDo(theViewer) { viewer throws(Q3Error) in viewer.engine.flags = Q3ViewerFlags(rawValue: flags) }
}

@c @implementation
public func Q3ViewerGetFlags(_ theViewer: TQ3ViewerObject?) -> TQ3Uns32 {
    attempt(failing: 0) { () throws(Q3Error) -> TQ3Uns32 in try viewer(theViewer).engine.flags.rawValue }
}

@c @implementation
public func Q3ViewerSetBounds(_ theViewer: TQ3ViewerObject?, _ bounds: UnsafePointer<TQ3ViewerRect>?) -> OSErr {
    viewerDo(theViewer) { viewer throws(Q3Error) in viewer.engine.bounds = Q3ViewerRect(try given(bounds).pointee) }
}

@c @implementation
public func Q3ViewerGetBounds(_ theViewer: TQ3ViewerObject?, _ bounds: UnsafeMutablePointer<TQ3ViewerRect>?) -> OSErr {
    viewerDo(theViewer) { viewer throws(Q3Error) in try given(bounds).pointee = viewer.engine.bounds.rect }
}

@c @implementation
public func Q3ViewerSetDimension(_ theViewer: TQ3ViewerObject?, _ width: TQ3Uns32, _ height: TQ3Uns32) -> OSErr {
    viewerDo(theViewer) { viewer throws(Q3Error) in viewer.engine.setDimension(width: width, height: height) }
}

/// Either of the results may be NULL, as Quesa's takes them.
@c @implementation
public func Q3ViewerGetDimension(_ theViewer: TQ3ViewerObject?, _ width: UnsafeMutablePointer<TQ3Uns32>?,
                                 _ height: UnsafeMutablePointer<TQ3Uns32>?) -> OSErr {
    viewerDo(theViewer) { viewer throws(Q3Error) in
        let dimension = viewer.engine.dimension
        width?.pointee = TQ3Uns32(dimension.width)
        height?.pointee = TQ3Uns32(dimension.height)
    }
}

/// Either of the results may be NULL, as Quesa's takes them.
@c @implementation
public func Q3ViewerGetMinimumDimension(_ theViewer: TQ3ViewerObject?, _ width: UnsafeMutablePointer<TQ3Uns32>?,
                                        _ height: UnsafeMutablePointer<TQ3Uns32>?) -> OSErr {
    viewerDo(theViewer) { viewer throws(Q3Error) in
        let dimension = viewer.engine.minimumDimension
        width?.pointee = TQ3Uns32(dimension.width)
        height?.pointee = TQ3Uns32(dimension.height)
    }
}

@c @implementation
public func Q3ViewerSetPort(_ theViewer: TQ3ViewerObject?, _ port: CGrafPtr?) -> OSErr {
    viewerDo(theViewer) { viewer throws(Q3Error) in viewer.setPort(port) }
}

@c @implementation
public func Q3ViewerGetPort(_ theViewer: TQ3ViewerObject?) -> CGrafPtr? {
    attempt(failing: nil) { () throws(Q3Error) -> CGrafPtr? in try viewer(theViewer).port }
}

@c @implementation
public func Q3ViewerGetState(_ theViewer: TQ3ViewerObject?) -> TQ3Uns32 {
    attempt(failing: kQ3ViewerEmpty.rawValue) { () throws(Q3Error) -> TQ3Uns32 in
        let engine = try viewer(theViewer).engine
        return (engine.hasModel ? kQ3ViewerHasModel.rawValue : 0) | (engine.undoName != nil ? kQ3ViewerHasUndo.rawValue : 0)
    }
}

// MARK: - Events

/// An event, as the host reads it, or nil when it's not for the viewer's window or the host reads none.
private func read(_ event: OpaquePointer?, for viewer: CViewer) throws(Q3Error) -> TQ3HostEvent? {
    let event = try given(event)
    guard let host, let method = host.event else { throw .unsupportedFunctionality }
    var read = TQ3HostEvent(type: kQ3HostEventNone, x: 0, y: 0, character: 0, optionKey: kQ3False)
    return method(viewer.port, event, &read, host.refCon) == kQ3Success ? read : nil
}

/// With the host's `mouse` method, a click is followed to the end of its drag, as Apple's does it; without, through the
/// events given next.
@c @implementation
public func Q3ViewerEvent(_ theViewer: TQ3ViewerObject?, _ evt: OpaquePointer?) -> MacBoolean {
    viewerAsk(theViewer) { viewer throws(Q3Error) in
        guard let event = try read(evt, for: viewer) else { return false }
        let engine = viewer.engine
        switch event.type {
        case kQ3HostEventMouseDown:
            viewer.toolbox.event = evt
            defer { viewer.toolbox.event = nil }
            guard engine.mouseDown(x: Int(event.x), y: Int(event.y)) else { return false }
            if let host, let mouse = host.mouse {
                var x = event.x, y = event.y
                while mouse(viewer.port, &x, &y, host.refCon).isTrue { engine.mouseMoved(x: Int(x), y: Int(y)) }
                engine.mouseUp(x: Int(x), y: Int(y))
            }
            return true
        case kQ3HostEventMouseMoved:
            return engine.mouseMoved(x: Int(event.x), y: Int(event.y))
        case kQ3HostEventMouseUp:
            return engine.mouseUp(x: Int(event.x), y: Int(event.y))
        case kQ3HostEventKeyDown:
            return engine.keyDown(event.character)
        case kQ3HostEventActivate, kQ3HostEventDeactivate:
            // The window is the program's too, so it sees the event as well.
            if event.type == kQ3HostEventActivate { engine.flags.insert(.active) } else { engine.flags.remove(.active) }
            if engine.drawContext != nil { try engine.drawControlStrip() }
            return false
        default:
            return false
        }
    }
}

/// A point on the screen in the viewer's port, as the host turns it into one.
private func local(_ x: TQ3Int32, _ y: TQ3Int32, in viewer: CViewer) -> (x: Int, y: Int) {
    var x = x, y = y
    if let host, let method = host.globalToLocal { method(viewer.port, &x, &y, host.refCon) }
    return (Int(x), Int(y))
}

@c @implementation
public func Q3ViewerMouseDown(_ theViewer: TQ3ViewerObject?, _ x: TQ3Int32, _ y: TQ3Int32) -> MacBoolean {
    viewerAsk(theViewer) { viewer throws(Q3Error) in
        let point = local(x, y, in: viewer)
        return viewer.engine.mouseDown(x: point.x, y: point.y)
    }
}

@c @implementation
public func Q3ViewerContinueTracking(_ theViewer: TQ3ViewerObject?, _ x: TQ3Int32, _ y: TQ3Int32) -> MacBoolean {
    viewerAsk(theViewer) { viewer throws(Q3Error) in
        let point = local(x, y, in: viewer)
        return viewer.engine.mouseMoved(x: point.x, y: point.y)
    }
}

@c @implementation
public func Q3ViewerMouseUp(_ theViewer: TQ3ViewerObject?, _ x: TQ3Int32, _ y: TQ3Int32) -> MacBoolean {
    viewerAsk(theViewer) { viewer throws(Q3Error) in
        let point = local(x, y, in: viewer)
        return viewer.engine.mouseUp(x: point.x, y: point.y)
    }
}

@c @implementation
public func Q3ViewerHandleKeyEvent(_ theViewer: TQ3ViewerObject?, _ evt: OpaquePointer?) -> MacBoolean {
    viewerAsk(theViewer) { viewer throws(Q3Error) in
        guard let event = try read(evt, for: viewer), event.type == kQ3HostEventKeyDown else { return false }
        return viewer.engine.keyDown(event.character)
    }
}

// MARK: - Cursors

@c @implementation
public func Q3ViewerAdjustCursor(_ theViewer: TQ3ViewerObject?, _ pt: UnsafePointer<TQ3ViewerPoint>?) -> MacBoolean {
    viewerAsk(theViewer) { viewer throws(Q3Error) in
        let point = try given(pt).pointee
        return viewer.engine.adjustCursor(x: Int(point.h), y: Int(point.v))
    }
}

@c @implementation
public func Q3ViewerCursorChanged(_ theViewer: TQ3ViewerObject?) -> OSErr {
    viewerDo(theViewer) { viewer throws(Q3Error) in viewer.engine.cursorChanged() }
}

// MARK: - Editing

@c @implementation
public func Q3ViewerCut(_ theViewer: TQ3ViewerObject?) -> OSErr {
    viewerCall(theViewer) { viewer throws(Q3Error) in
        try viewer.engine.cut()
        return try viewer.redrawAll()
    }
}

@c @implementation
public func Q3ViewerCopy(_ theViewer: TQ3ViewerObject?) -> OSErr {
    viewerDo(theViewer) { viewer throws(Q3Error) in try viewer.engine.copy() }
}

@c @implementation
public func Q3ViewerPaste(_ theViewer: TQ3ViewerObject?) -> OSErr {
    viewerCall(theViewer) { viewer throws(Q3Error) in
        guard try viewer.engine.paste() else { return noTypeErr }
        return try viewer.redrawAll()
    }
}

@c @implementation
public func Q3ViewerClear(_ theViewer: TQ3ViewerObject?) -> OSErr {
    viewerCall(theViewer) { viewer throws(Q3Error) in
        viewer.engine.clear()
        return try viewer.redrawAll()
    }
}

/// Nothing to undo isn't an error.
@c @implementation
public func Q3ViewerUndo(_ theViewer: TQ3ViewerObject?) -> OSErr {
    viewerCall(theViewer) { viewer throws(Q3Error) in
        guard viewer.engine.undo() else { return noErr }
        return try viewer.redrawAll()
    }
}

@c @implementation
public func Q3ViewerGetUndoString(_ theViewer: TQ3ViewerObject?, _ str: UnsafeMutablePointer<CChar>?,
                                  _ cnt: UnsafeMutablePointer<TQ3Uns32>?) -> MacBoolean {
    viewerAsk(theViewer) { viewer throws(Q3Error) in
        let cnt = try given(cnt), name = viewer.engine.undoName, room = Int(cnt.pointee)
        let copied = Array((name ?? "").utf8.prefix(room))
        if let str {
            for (at, byte) in copied.enumerated() { str[at] = CChar(bitPattern: byte) }
            if copied.count < room { str[copied.count] = 0 }
        }
        cnt.pointee = TQ3Uns32(copied.count)
        return name != nil
    }
}

// MARK: - Callbacks

@c @implementation
public func Q3ViewerSetDrawingCallbackMethod(_ theViewer: TQ3ViewerObject?, _ callbackMethod: TQ3ViewerDrawingCallbackMethod?,
                                             _ data: UnsafeRawPointer?) -> OSErr {
    viewerDo(theViewer) { viewer throws(Q3Error) in
        viewer.drawing = callbackMethod
        viewer.drawingData = data
    }
}

@c @implementation
public func Q3ViewerSetWindowResizeCallback(_ theViewer: TQ3ViewerObject?, _ callbackMethod: TQ3ViewerWindowResizeCallbackMethod?,
                                            _ data: UnsafeRawPointer?) -> OSErr {
    viewerDo(theViewer) { viewer throws(Q3Error) in
        viewer.windowResize = callbackMethod
        viewer.windowResizeData = data
    }
}

@c @implementation
public func Q3ViewerSetPaneResizeNotifyCallback(_ theViewer: TQ3ViewerObject?,
                                                _ callbackMethod: TQ3ViewerPaneResizeNotifyCallbackMethod?,
                                                _ data: UnsafeRawPointer?) -> OSErr {
    viewerDo(theViewer) { viewer throws(Q3Error) in
        viewer.paneResize = callbackMethod
        viewer.paneResizeData = data
        viewer.engine.didResizePane = callbackMethod == nil ? nil : { [unowned viewer] in
            _ = viewer.paneResize?(viewer.handle, viewer.paneResizeData)
        }
    }
}

// MARK: - Rendering options

@c @implementation
public func Q3ViewerSetRendererType(_ theViewer: TQ3ViewerObject?, _ rendererType: TQ3ObjectType) -> OSErr {
    viewerCall(theViewer) { viewer throws(Q3Error) in
        let renderer = try newRenderer(ofType: rendererType)
        defer { renderer.dispose() }
        viewer.engine.setRenderer(renderer)
        return try viewer.redraw()
    }
}

@c @implementation
public func Q3ViewerGetRendererType(_ theViewer: TQ3ViewerObject?, _ rendererType: UnsafeMutablePointer<TQ3ObjectType>?) -> OSErr {
    viewerDo(theViewer) { viewer throws(Q3Error) in
        guard let renderer = viewer.engine.view.renderer else { throw .rendererNotSet }
        try given(rendererType).pointee = renderer.leafType.rawValue
    }
}

@c @implementation
public func Q3ViewerChangeBrightness(_ theViewer: TQ3ViewerObject?, _ brightness: Float) -> OSErr {
    viewerCall(theViewer) { viewer throws(Q3Error) in
        guard brightness >= 0, brightness.isFinite else { throw .parameterOutOfRange }
        viewer.engine.brightness = brightness
        return try viewer.redraw()
    }
}

@c @implementation
public func Q3ViewerSetRemoveBackfaces(_ theViewer: TQ3ViewerObject?, _ remove: TQ3Boolean) -> OSErr {
    viewerCall(theViewer) { viewer throws(Q3Error) in
        viewer.engine.removesBackfaces = remove.isTrue
        return try viewer.redraw()
    }
}

@c @implementation
public func Q3ViewerGetRemoveBackfaces(_ theViewer: TQ3ViewerObject?, _ remove: UnsafeMutablePointer<TQ3Boolean>?) -> OSErr {
    viewerDo(theViewer) { viewer throws(Q3Error) in try given(remove).pointee = TQ3Boolean(viewer.engine.removesBackfaces) }
}

@c @implementation
public func Q3ViewerSetPhongShading(_ theViewer: TQ3ViewerObject?, _ phong: TQ3Boolean) -> OSErr {
    viewerCall(theViewer) { viewer throws(Q3Error) in
        viewer.engine.usesPhongShading = phong.isTrue
        return try viewer.redraw()
    }
}

@c @implementation
public func Q3ViewerGetPhongShading(_ theViewer: TQ3ViewerObject?, _ phong: UnsafeMutablePointer<TQ3Boolean>?) -> OSErr {
    viewerDo(theViewer) { viewer throws(Q3Error) in try given(phong).pointee = TQ3Boolean(viewer.engine.usesPhongShading) }
}
