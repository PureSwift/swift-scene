// QD3DDrawContext.h's Macintosh draw contexts, and QD3DHost.h, which shows them their windows' pixels.

import CQuickDraw3D
import SceneCore
import SceneQuickDraw3D
import Synchronization

/// The Toolbox's methods, kept as `Q3Host_SetPortMethods` was given them. Their reference constant is the
/// Toolbox's to keep safe.
private struct HostPort: @unchecked Sendable {
    var methods: TQ3HostPortMethods
}

private let hostPort = Mutex<HostPort?>(nil)

/// `kQ3DrawContextTypeMacintosh`: a draw context over a window or graphics port of the program's own Toolbox,
/// which draws each frame into the pixels its `TQ3HostPortPixmapMethod` gives, as a pixmap draw context draws
/// into its pixmap, and tells it with `TQ3HostPortDrawnMethod` once a frame is drawn.
///
/// QuickDraw GX is never the 2D library: there is no GX to draw with.
final class MacDrawContext: Q3PixmapDrawContext {

    var window: CWindowPtr?
    var library: TQ3MacDrawContext2DLibrary
    var viewPort: gxViewPort?
    var grafPort: CGrafPtr?

    init(_ data: TQ3MacDrawContextData) throws(Q3Error) {
        window = data.window
        library = try MacDrawContext.library(data.library)
        viewPort = data.viewPort
        grafPort = data.grafPort
        super.init(pixmap: .empty, data: try Q3DrawContextData(data.drawContextData))
        rasterize = Rasterizer.snapshot
    }

    /// A viewer's, over a port that's a window too, as a window pointer was a port's on the Macintosh.
    init(port: CGrafPtr) {
        window = port
        library = kQ3Mac2DLibraryQuickDraw
        viewPort = nil
        grafPort = port
        super.init(pixmap: .empty)
        rasterize = Rasterizer.snapshot
    }

    override class var typeHierarchy: [Q3ObjectType] { [.shared, .drawContext, .macintoshDrawContext] }

    /// The port's size as the Toolbox gives it now, or none when it gives no pixels.
    override var size: (width: Int, height: Int) {
        guard let port = try? portPixmap() else { return (0, 0) }
        return (Int(port.width), Int(port.height))
    }

    /// A 2D library 1.6 has, refusing GX, which nothing here draws with.
    static func library(_ library: TQ3MacDrawContext2DLibrary) throws(Q3Error) -> TQ3MacDrawContext2DLibrary {
        switch library {
        case kQ3Mac2DLibraryNone, kQ3Mac2DLibraryQuickDraw: return library
        case kQ3Mac2DLibraryQuickDrawGX: throw .unsupportedFunctionality
        default: throw .parameterOutOfRange
        }
    }

    /// The port's pixels, from the Toolbox: `kQ3ErrorBadDrawContext` without its methods, or when it has none.
    private func portPixmap() throws(Q3Error) -> TQ3Pixmap {
        // Called outside the lock, so a method may set the methods again.
        guard let methods = hostPort.withLock({ $0?.methods }) else { throw .badDrawContext }
        // Zeroed, since a pixmap has no empty value, and its image checked, since a method may leave it NULL.
        let pixmap = UnsafeMutablePointer<TQ3Pixmap>.allocate(capacity: 1)
        defer { pixmap.deallocate() }
        UnsafeMutableRawPointer(pixmap).initializeMemory(as: UInt8.self, repeating: 0, count: MemoryLayout<TQ3Pixmap>.size)
        guard methods.pixmap(window, grafPort, pixmap, methods.refCon) == kQ3Success,
              let image = MemoryLayout<TQ3Pixmap>.offset(of: \.image),
              UnsafeRawPointer(pixmap).load(fromByteOffset: image, as: UnsafeRawPointer?.self) != nil
        else { throw .badDrawContext }
        return pixmap.pointee
    }

    /// Draws into the port's pixels as they are now, since a window may move its pixels or change size between
    /// frames.
    override func beginFrame() throws(Q3Error) {
        let pixels = try Q3PixmapBuffer(try portPixmap())
        if pixels != pixmap { pixmap = pixels }
        try super.beginFrame()
    }

    /// A renderer of the program's own may draw into the window without the port's pixels, so having none doesn't fail
    /// the frame; there's just no draw region to draw into.
    override func beginRegionFrame() throws(Q3Error) {
        let pixels = (try? portPixmap()).flatMap { try? Q3PixmapBuffer($0) } ?? .empty
        if pixels != pixmap { pixmap = pixels }
    }

    override func endFrame() throws(Q3Error) {
        try super.endFrame()
        tellDrawn()
    }

    /// Draws into the port's pixels as they are now, and tells the Toolbox what was drawn.
    override func draw(_ image: ImageBuffer, x: Int, y: Int) throws(Q3Error) {
        let pixels = try Q3PixmapBuffer(try portPixmap())
        if pixels != pixmap { pixmap = pixels }
        try super.draw(image, x: x, y: y)
        tellDrawn(Q3Area(min: Q3Point2D(Float(x), Float(y)), max: Q3Point2D(Float(x + image.width), Float(y + image.height))))
    }

    override func endRegionFrame() throws(Q3Error) {
        try super.endRegionFrame()
        tellDrawn()
    }

    private func tellDrawn() {
        tellDrawn(pane)
    }

    private func tellDrawn(_ pane: Q3Area) {
        guard let methods = hostPort.withLock({ $0?.methods }), let drawn = methods.drawn else { return }
        // What's outside the pixels wasn't drawn.
        let size = Q3Point2D(Float(pixmap.width), Float(pixmap.height))
        let drawnPart = Q3Area(min: Q3Point2D(max(pane.min.x, 0), max(pane.min.y, 0)),
                               max: Q3Point2D(min(pane.max.x, size.x), min(pane.max.y, size.y)))
        guard drawnPart.min.x < drawnPart.max.x, drawnPart.min.y < drawnPart.max.y else { return }
        var area = TQ3Area(drawnPart)
        drawn(window, grafPort, &area, methods.refCon)
    }
}

private func macDrawContext(_ handle: TQ3DrawContextObject) throws(Q3Error) -> MacDrawContext {
    try object(handle, as: MacDrawContext.self)
}

// MARK: - Macintosh draw contexts

@c @implementation
public func Q3MacDrawContext_New(_ drawContextData: UnsafePointer<TQ3MacDrawContextData>) -> TQ3DrawContextObject? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3DrawContextObject? in
        handle(try MacDrawContext(drawContextData.pointee))
    }
}

@c @implementation
public func Q3MacDrawContext_SetWindow(_ drawContext: TQ3DrawContextObject, _ window: CWindowPtr?) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let context = try macDrawContext(drawContext)
        context.window = window
        context.edited()
    }
}

@c @implementation
public func Q3MacDrawContext_GetWindow(_ drawContext: TQ3DrawContextObject, _ window: UnsafeMutablePointer<CWindowPtr?>) -> TQ3Status {
    attempt { () throws(Q3Error) in window.pointee = try macDrawContext(drawContext).window }
}

/// Kept for `Q3MacDrawContext_GetGXViewPort` to give back once GX is the library, which it never is.
@c @implementation
public func Q3MacDrawContext_SetGXViewPort(_ drawContext: TQ3DrawContextObject, _ viewPort: gxViewPort?) -> TQ3Status {
    attempt { () throws(Q3Error) in try macDrawContext(drawContext).viewPort = viewPort }
}

/// NULL, as when GX isn't the library: it never is.
@c @implementation
public func Q3MacDrawContext_GetGXViewPort(_ drawContext: TQ3DrawContextObject, _ viewPort: UnsafeMutablePointer<gxViewPort?>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        _ = try macDrawContext(drawContext)
        viewPort.pointee = nil
    }
}

/// Kept whatever the library, so a program may set the port before the library.
@c @implementation
public func Q3MacDrawContext_SetGrafPort(_ drawContext: TQ3DrawContextObject, _ grafPort: CGrafPtr?) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let context = try macDrawContext(drawContext)
        context.grafPort = grafPort
        context.edited()
    }
}

/// The graphics port while QuickDraw is the library, or NULL.
@c @implementation
public func Q3MacDrawContext_GetGrafPort(_ drawContext: TQ3DrawContextObject, _ grafPort: UnsafeMutablePointer<CGrafPtr?>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let context = try macDrawContext(drawContext)
        grafPort.pointee = context.library == kQ3Mac2DLibraryQuickDraw ? context.grafPort : nil
    }
}

/// QuickDraw GX is refused, with `kQ3ErrorUnsupportedFunctionality`.
@c @implementation
public func Q3MacDrawContext_Set2DLibrary(_ drawContext: TQ3DrawContextObject, _ library: TQ3MacDrawContext2DLibrary) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let context = try macDrawContext(drawContext)
        context.library = try MacDrawContext.library(library)
        context.edited()
    }
}

@c @implementation
public func Q3MacDrawContext_Get2DLibrary(_ drawContext: TQ3DrawContextObject,
                                          _ library: UnsafeMutablePointer<TQ3MacDrawContext2DLibrary>) -> TQ3Status {
    attempt { () throws(Q3Error) in library.pointee = try macDrawContext(drawContext).library }
}

// MARK: - The host's ports

@c @implementation
public func Q3Host_SetPortMethods(_ methods: UnsafePointer<TQ3HostPortMethods>?) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let port = methods.map { HostPort(methods: $0.pointee) }
        hostPort.withLock { $0 = port }
    }
}
