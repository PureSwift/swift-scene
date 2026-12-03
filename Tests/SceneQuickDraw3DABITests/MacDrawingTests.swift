import CQuickDraw3D
import Testing
@testable import SceneQuickDraw3D
import SceneQuickDraw3DABI

/// A Toolbox's window: ARGB32 pixels it owns, which it gives Macintosh draw contexts through `QD3DHost.h`'s
/// methods, and what they asked of it.
private final class HostWindow {

    let width: Int, height: Int
    let bytes: UnsafeMutableRawBufferPointer
    var gives = true
    var asked: [(window: OpaquePointer?, grafPort: OpaquePointer?)] = []
    var drawn: [TQ3Area] = []

    init(width: Int, height: Int) {
        self.width = width
        self.height = height
        bytes = .allocate(byteCount: width * height * 4, alignment: 4)
        bytes.initializeMemory(as: UInt8.self, repeating: 0xAB)
    }

    deinit { bytes.deallocate() }

    /// Registers the methods for the body, removing them after.
    func whileRegistered<R>(_ body: () throws -> R) rethrows -> R {
        var methods = TQ3HostPortMethods(
            pixmap: { window, grafPort, pixmap, refCon in
                let host = Unmanaged<HostWindow>.fromOpaque(refCon!).takeUnretainedValue()
                host.asked.append((window, grafPort))
                guard host.gives else { return kQ3Failure }
                pixmap.pointee = TQ3Pixmap(image: host.bytes.baseAddress!, width: TQ3Uns32(host.width),
                                           height: TQ3Uns32(host.height), rowBytes: TQ3Uns32(host.width * 4), pixelSize: 32,
                                           pixelType: kQ3PixelTypeARGB32, bitOrder: kQ3EndianBig, byteOrder: kQ3EndianBig)
                return kQ3Success
            },
            drawn: { _, _, area, refCon in
                Unmanaged<HostWindow>.fromOpaque(refCon!).takeUnretainedValue().drawn.append(area.pointee)
            },
            refCon: Unmanaged.passUnretained(self).toOpaque())
        #expect(Q3Host_SetPortMethods(&methods) == kQ3Success)
        defer { #expect(Q3Host_SetPortMethods(nil) == kQ3Success) }
        return try withExtendedLifetime(self) { try body() }
    }

    /// A pixel's red, green and blue.
    func pixel(x: Int, y: Int) -> (r: Int, g: Int, b: Int) {
        let at = (y * width + x) * 4
        return (Int(bytes[at + 1]), Int(bytes[at + 2]), Int(bytes[at + 3]))
    }
}

/// Macintosh draw contexts through their C functions, drawing into a window of the program's own Toolbox. The
/// Toolbox's methods are the process's, so these run one at a time.
@Suite(.serialized)
@MainActor
struct MacDrawingTests {

    private let window = OpaquePointer(bitPattern: 0x1000)
    private let grafPort = OpaquePointer(bitPattern: 0x2000)
    private let viewPort = OpaquePointer(bitPattern: 0x3000)

    @Test func portsAreKeptAsGiven() throws {
        let context = try #require(newContext(library: kQ3Mac2DLibraryQuickDraw))
        defer { _ = Q3Object_Dispose(context) }
        #expect(Q3DrawContext_GetType(context) == kQ3DrawContextTypeMacintosh)
        #expect(Q3Object_IsType(context, kQ3DrawContextTypeMacintosh) == kQ3True)

        var readWindow: CWindowPtr? = nil, readPort: CGrafPtr? = nil, readViewPort: gxViewPort? = viewPort
        var library = kQ3Mac2DLibraryNone
        #expect(Q3MacDrawContext_GetWindow(context, &readWindow) == kQ3Success && readWindow == window)
        #expect(Q3MacDrawContext_GetGrafPort(context, &readPort) == kQ3Success && readPort == grafPort)
        #expect(Q3MacDrawContext_Get2DLibrary(context, &library) == kQ3Success && library == kQ3Mac2DLibraryQuickDraw)
        // GX is never the library, so it has no view port.
        #expect(Q3MacDrawContext_GetGXViewPort(context, &readViewPort) == kQ3Success && readViewPort == nil)

        // The graphics port is QuickDraw's: with no 2D library there is none, but it's kept for when there is.
        #expect(Q3MacDrawContext_Set2DLibrary(context, kQ3Mac2DLibraryNone) == kQ3Success)
        #expect(Q3MacDrawContext_GetGrafPort(context, &readPort) == kQ3Success && readPort == nil)
        let other = OpaquePointer(bitPattern: 0x4000)
        #expect(Q3MacDrawContext_SetGrafPort(context, other) == kQ3Success)
        #expect(Q3MacDrawContext_Set2DLibrary(context, kQ3Mac2DLibraryQuickDraw) == kQ3Success)
        #expect(Q3MacDrawContext_GetGrafPort(context, &readPort) == kQ3Success && readPort == other)

        #expect(Q3MacDrawContext_SetWindow(context, other) == kQ3Success)
        #expect(Q3MacDrawContext_GetWindow(context, &readWindow) == kQ3Success && readWindow == other)
        #expect(Q3MacDrawContext_SetGXViewPort(context, viewPort) == kQ3Success)
    }

    @Test func quickDrawGXIsRefused() throws {
        try Q3ErrorManager.withOwnState {
            #expect(newContext(library: kQ3Mac2DLibraryQuickDrawGX) == nil)
            #expect(Q3Error_Get(nil) == kQ3ErrorUnsupportedFunctionality)

            let context = try #require(newContext(library: kQ3Mac2DLibraryNone))
            defer { _ = Q3Object_Dispose(context) }
            #expect(Q3MacDrawContext_Set2DLibrary(context, kQ3Mac2DLibraryQuickDrawGX) == kQ3Failure)
            #expect(Q3Error_Get(nil) == kQ3ErrorUnsupportedFunctionality)
            #expect(Q3MacDrawContext_Set2DLibrary(context, TQ3MacDrawContext2DLibrary(rawValue: 7)) == kQ3Failure)
            #expect(Q3Error_Get(nil) == kQ3ErrorParameterOutOfRange)
            var library = kQ3Mac2DLibraryQuickDraw
            #expect(Q3MacDrawContext_Get2DLibrary(context, &library) == kQ3Success && library == kQ3Mac2DLibraryNone)
        }
    }

    /// The pane, with its state off, is the whole of the port's pixels, as the Toolbox gives them for the
    /// context's window and port.
    @Test func thePaneIsThePortsPixels() throws {
        let host = HostWindow(width: 40, height: 30)
        let context = try #require(newContext(library: kQ3Mac2DLibraryQuickDraw))
        defer { _ = Q3Object_Dispose(context) }
        try host.whileRegistered {
            var pane = TQ3Area()
            #expect(Q3DrawContext_GetPane(context, &pane) == kQ3Success)
            #expect(pane.min.x == 0 && pane.min.y == 0 && pane.max.x == 40 && pane.max.y == 30)
        }
        #expect(host.asked.first?.window == window && host.asked.first?.grafPort == grafPort)
    }

    /// Rendering can't start without the Toolbox's methods, or when they give no pixels.
    @Test func withNoPixelsRenderingFailsToStart() throws {
        try Q3ErrorManager.withOwnState {
            let context = try #require(newContext(library: kQ3Mac2DLibraryQuickDraw))
            let view = try #require(newView(context, width: 32, height: 24))
            defer { _ = Q3Object_Dispose(view) }
            #expect(Q3View_StartRendering(view) == kQ3Failure)
            #expect(Q3Error_Get(nil) == kQ3ErrorBadDrawContext)

            let host = HostWindow(width: 32, height: 24)
            host.gives = false
            host.whileRegistered {
                #expect(Q3View_StartRendering(view) == kQ3Failure)
                #expect(Q3Error_Get(nil) == kQ3ErrorBadDrawContext)
            }
            #expect(host.asked.count == 1 && host.drawn.isEmpty)
        }
    }

    @Test(.enabled("Needs a display") { try await canOpenWindow() })
    func aTriangleIsDrawnIntoTheWindow() throws {
        let host = HostWindow(width: 32, height: 24)
        let context = try #require(newContext(library: kQ3Mac2DLibraryQuickDraw))
        let view = try #require(newView(context, width: 32, height: 24))
        defer { _ = Q3Object_Dispose(view) }

        var diffuse = TQ3ColorRGB(r: 1, g: 0, b: 0)
        let attributes = try #require(Q3AttributeSet_New())
        defer { _ = Q3Object_Dispose(attributes) }
        #expect(Q3AttributeSet_Add(attributes, kQ3AttributeTypeDiffuseColor.rawValue, &diffuse) == kQ3Success)
        func vertex(_ x: Float, _ y: Float) -> TQ3Vertex3D { TQ3Vertex3D(point: TQ3Point3D(x: x, y: y, z: 0), attributeSet: nil) }
        var data = TQ3TriangleData(vertices: (vertex(-1, -1), vertex(1, -1), vertex(0, 1)), triangleAttributeSet: attributes)
        let triangle = try #require(Q3Triangle_New(&data))
        defer { _ = Q3Object_Dispose(triangle) }

        try host.whileRegistered {
            // Two frames: the same pixels each time.
            for _ in 0..<2 {
                #expect(Q3View_StartRendering(view) == kQ3Success)
                var status: TQ3ViewStatus
                repeat {
                    #expect(Q3Object_Submit(triangle, view) == kQ3Success)
                    status = Q3View_EndRendering(view)
                } while status == kQ3ViewStatusRetraverse
                #expect(status == kQ3ViewStatusDone)
            }
        }

        let middle = host.pixel(x: 16, y: 12), corner = host.pixel(x: 0, y: 0)
        #expect(middle.r > 240 && middle.g < 16 && middle.b < 16, "\(middle)")
        #expect(corner.r < 16 && corner.g < 16 && corner.b > 240, "\(corner)")
        // Told once a frame, with the pane drawn.
        #expect(host.drawn.count == 2)
        let area = try #require(host.drawn.last)
        #expect(area.min.x == 0 && area.min.y == 0 && area.max.x == 32 && area.max.y == 24)
    }

    /// A mask on the context clips the frame as it's drawn into the window: its left half only, here.
    @Test(.enabled("Needs a display") { try await canOpenWindow() })
    func theMaskClipsWhatsDrawnIntoTheWindow() throws {
        let host = HostWindow(width: 32, height: 24)
        let context = try #require(newContext(library: kQ3Mac2DLibraryQuickDraw))
        var image = [UInt8]((0..<24).flatMap { _ in [0xFF, 0xFF, 0x00, 0x00] as [UInt8] })
        try image.withUnsafeMutableBufferPointer { image in
            var mask = TQ3Bitmap(image: image.baseAddress, width: 32, height: 24, rowBytes: 4, bitOrder: kQ3EndianBig)
            #expect(Q3DrawContext_SetMask(context, &mask) == kQ3Success)
        }
        #expect(Q3DrawContext_SetMaskState(context, kQ3True) == kQ3Success)
        let view = try #require(newView(context, width: 32, height: 24))
        defer { _ = Q3Object_Dispose(view) }

        try host.whileRegistered {
            #expect(Q3View_StartRendering(view) == kQ3Success)
            #expect(Q3View_EndRendering(view) == kQ3ViewStatusDone)
        }

        // Cleared to blue on the left; the window's own pixels on the right.
        let left = host.pixel(x: 0, y: 0), right = host.pixel(x: 31, y: 23)
        #expect(left.r < 16 && left.b > 240, "\(left)")
        #expect(right.r == 0xAB && right.g == 0xAB && right.b == 0xAB, "\(right)")
    }

    // MARK: Helpers

    /// A Macintosh draw context over the window and port, cleared to blue.
    private func newContext(library: TQ3MacDrawContext2DLibrary) -> TQ3DrawContextObject? {
        var data = TQ3MacDrawContextData(
            drawContextData: TQ3DrawContextData(clearImageMethod: kQ3ClearMethodWithColor,
                                                clearImageColor: TQ3ColorARGB(a: 1, r: 0, g: 0, b: 1),
                                                pane: TQ3Area(), paneState: kQ3False,
                                                mask: TQ3Bitmap(), maskState: kQ3False, doubleBufferState: kQ3True),
            window: window, library: library, viewPort: viewPort, grafPort: grafPort)
        return Q3MacDrawContext_New(&data)
    }

    /// A view drawing into the context, which it takes, looking at the origin from z = 5.
    private func newView(_ context: TQ3DrawContextObject, width: Float, height: Float) -> TQ3ViewObject? {
        defer { _ = Q3Object_Dispose(context) }
        var cameraData = TQ3ViewAngleAspectCameraData(
            cameraData: TQ3CameraData(placement: TQ3CameraPlacement(cameraLocation: TQ3Point3D(x: 0, y: 0, z: 5),
                                                                    pointOfInterest: TQ3Point3D(),
                                                                    upVector: TQ3Vector3D(x: 0, y: 1, z: 0)),
                                      range: TQ3CameraRange(hither: 0.1, yon: 100),
                                      viewPort: TQ3CameraViewPort(origin: TQ3Point2D(x: -1, y: 1), width: 2, height: 2)),
            fov: 1, aspectRatioXToY: width / height)
        guard let camera = Q3ViewAngleAspectCamera_New(&cameraData), let view = Q3View_New() else { return nil }
        defer { _ = Q3Object_Dispose(camera) }
        #expect(Q3View_SetDrawContext(view, context) == kQ3Success)
        #expect(Q3View_SetCamera(view, camera) == kQ3Success)
        #expect(Q3View_SetRendererByType(view, kQ3RendererTypeInteractive) == kQ3Success)
        return view
    }
}
