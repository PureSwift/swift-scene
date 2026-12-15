#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif
import CQuickDraw3D
import Testing
@testable import SceneQuickDraw3D
import SceneQuickDraw3DABI

/// A program's window and Toolbox, which the host's methods give a viewer, and what a viewer asked of them.
private final class HostProgram {

    static let width = 260, height = 160

    let pixels = UnsafeMutableRawBufferPointer.allocate(byteCount: width * height * 4, alignment: 4)
    var drawn: [TQ3Area] = []
    /// The window's height, which its grow box changes.
    var height = HostProgram.height
    /// What the event method reads every event as.
    var event = TQ3HostEvent(type: kQ3HostEventNone, x: 0, y: 0, character: 0, optionKey: kQ3False)
    /// Where the mouse goes while it's down.
    var path: [(TQ3Int32, TQ3Int32)] = []
    var cursors: [TQ3HostCursor] = []
    var choice: TQ3Uns32 = 0
    var titles: [String?] = []
    var scrap: [UInt8] = []
    var picture: [UInt8] = []
    var dragged = 0
    var callbacks = 0
    var callbackError: OSErr = 0

    init() { pixels.initializeMemory(as: UInt8.self, repeating: 0xAB) }
    deinit { pixels.deallocate() }

    var refCon: UnsafeMutableRawPointer { Unmanaged.passUnretained(self).toOpaque() }
    static func from(_ refCon: UnsafeRawPointer?) -> HostProgram { Unmanaged<HostProgram>.fromOpaque(refCon!).takeUnretainedValue() }

    /// Registers the methods for the body, removing them after.
    func whileRegistered<R>(_ body: () throws -> R) rethrows -> R {
        var port = TQ3HostPortMethods(
            pixmap: { _, _, pixmap, refCon in
                let host = HostProgram.from(refCon)
                pixmap.pointee = TQ3Pixmap(image: host.pixels.baseAddress!, width: TQ3Uns32(HostProgram.width),
                                           height: TQ3Uns32(host.height), rowBytes: TQ3Uns32(HostProgram.width * 4),
                                           pixelSize: 32, pixelType: kQ3PixelTypeARGB32, bitOrder: kQ3EndianBig,
                                           byteOrder: kQ3EndianBig)
                return kQ3Success
            },
            drawn: { _, _, area, refCon in HostProgram.from(refCon).drawn.append(area.pointee) },
            refCon: refCon)
        var viewer = TQ3HostViewerMethods(
            event: { _, _, event, refCon in
                event.pointee = HostProgram.from(refCon).event
                return kQ3Success
            },
            globalToLocal: { _, x, y, _ in
                x.pointee -= 1000
                y.pointee -= 2000
            },
            mouse: { _, x, y, refCon in
                let host = HostProgram.from(refCon)
                guard !host.path.isEmpty else { return kQ3False }
                (x.pointee, y.pointee) = host.path.removeFirst()
                return kQ3True
            },
            cursor: { _, cursor, refCon in HostProgram.from(refCon).cursors.append(cursor) },
            menu: { _, _, count, items, refCon in
                let host = HostProgram.from(refCon)
                host.titles = (0..<Int(count)).map { items[$0].title.map { String(cString: $0) } }
                return host.choice
            },
            putScrap: { metafile, size, picture, pictureSize, refCon in
                let host = HostProgram.from(refCon)
                host.scrap = Array(UnsafeRawBufferPointer(start: metafile, count: Int(size)))
                host.picture = Array(UnsafeRawBufferPointer(start: picture, count: Int(pictureSize)))
                return kQ3Success
            },
            getScrap: { data, size, refCon in
                let host = HostProgram.from(refCon)
                guard !host.scrap.isEmpty else { return kQ3Failure }
                size.pointee = TQ3Uns32(host.scrap.count)
                data?.copyMemory(from: host.scrap, byteCount: host.scrap.count)
                return kQ3Success
            },
            handle: { data, size, _ in
                let block = UnsafeMutablePointer<CChar>.allocate(capacity: Int(size))
                UnsafeMutableRawPointer(block).copyMemory(from: data, byteCount: Int(size))
                let handle = MacHandle.allocate(capacity: 1)
                handle.initialize(to: block)
                return handle
            },
            drag: { _, _, _, size, refCon in HostProgram.from(refCon).dragged = Int(size) },
            grow: { _, refCon in HostProgram.from(refCon).height = 120 },
            refCon: refCon)
        #expect(Q3Host_SetPortMethods(&port) == kQ3Success && Q3Host_SetViewerMethods(&viewer) == kQ3Success)
        defer { #expect(Q3Host_SetPortMethods(nil) == kQ3Success && Q3Host_SetViewerMethods(nil) == kQ3Success) }
        return try withExtendedLifetime(self) { try body() }
    }

    func pixel(_ x: Int, _ y: Int) -> SIMD3<Int> {
        let at = (y * Self.width + x) * 4
        return SIMD3(Int(pixels[at + 1]), Int(pixels[at + 2]), Int(pixels[at + 3]))
    }
}

/// QD3DViewer.h's functions. The host's methods are the process's, so these run one at a time, with the other suite
/// that sets them.
extension MacDrawingTests {

    @Suite(.serialized)
    @MainActor
    struct ViewerFunctionTests {

        private let port = OpaquePointer(bitPattern: 0x2000)

        /// A viewer filling the window but a margin of 10, with a red box in it.
        private func withViewer(port: CGrafPtr?, flags: TQ3Uns32 = kQ3ViewerDefault.rawValue, _ body: (TQ3ViewerObject) throws -> Void) throws {
            var bounds = TQ3ViewerRect(top: 10, left: 10, bottom: 150, right: 250)
            let viewer = try #require(Q3ViewerNew(port, &bounds, flags))
            let group = try redBox()
            #expect(Q3ViewerUseGroup(viewer, group) == 0)
            _ = Q3Object_Dispose(group)
            try body(viewer)
            #expect(Q3ViewerDispose(viewer) == 0)
        }

        private func redBox() throws -> TQ3GroupObject {
            let group = try #require(Q3DisplayGroup_New()), attributes = try #require(Q3AttributeSet_New())
            var red = TQ3ColorRGB(r: 1, g: 0, b: 0)
            _ = Q3AttributeSet_Add(attributes, TQ3AttributeType(kQ3AttributeTypeDiffuseColor.rawValue), &red)
            var data = TQ3BoxData(origin: TQ3Point3D(x: -1, y: -1, z: -1), orientation: TQ3Vector3D(x: 0, y: 2, z: 0),
                                  majorAxis: TQ3Vector3D(x: 0, y: 0, z: 2), minorAxis: TQ3Vector3D(x: 2, y: 0, z: 0),
                                  faceAttributeSet: nil, boxAttributeSet: attributes)
            let box = try #require(Q3Box_New(&data))
            _ = Q3Group_AddObject(group, box)
            _ = Q3Object_Dispose(box)
            _ = Q3Object_Dispose(attributes)
            return group
        }

        private func button(_ flag: TQ3ViewerFlags, of viewer: TQ3ViewerObject) -> TQ3ViewerRect {
            var rect = TQ3ViewerRect(top: 0, left: 0, bottom: 0, right: 0)
            #expect(Q3ViewerGetButtonRect(viewer, flag.rawValue, &rect) == 0)
            return rect
        }

        /// Whether the machine draws frames at all: one without a display doesn't, unless `SCENE_REQUIRE_RENDER_TESTS`
        /// says it must. It has a window of its own.
        private func canRender() -> Bool {
            if let required = getenv("SCENE_REQUIRE_RENDER_TESTS"), String(cString: required) == "1" { return true }
            return HostProgram().whileRegistered {
                var bounds = TQ3ViewerRect(top: 0, left: 0, bottom: 64, right: 64)
                let probe = Q3ViewerNew(port, &bounds, 0)
                defer { _ = Q3ViewerDispose(probe) }
                return Q3ViewerDrawContent(probe) == 0
            }
        }

        // MARK: Without drawing

        @Test func versionsAreTheLibrarys() {
            var major: TQ3Uns32 = 0, minor: TQ3Uns32 = 0, release: TQ3Uns32 = 0
            #expect(Q3ViewerGetVersion(&major, &minor) == 0 && major == 1 && minor == 6)
            #expect(Q3ViewerGetReleaseVersion(&release) == 0 && release == 0x0160_8000)
            #expect(Q3ViewerGetVersion(nil, &minor) == -50)
        }

        @Test func aViewerStartsAndStopsQuickDraw3D() throws {
            let before = Q3IsInitialized()
            try withViewer(port: nil) { _ in #expect(Q3IsInitialized() == kQ3True) }
            #expect(Q3IsInitialized() == before)
        }

        @Test func anythingElseIsRefused() throws {
            try Q3ErrorManager.withOwnState {
                #expect(Q3ViewerDraw(nil) == -50)
                #expect(Q3Error_Get(nil) == kQ3ErrorNULLParameter)
                #expect(Q3ViewerDraw(OpaquePointer(bitPattern: 0x1234)) == -50)
                #expect(Q3Error_Get(nil) == kQ3ErrorInvalidObject)
                #expect(Q3ViewerNew(nil, nil, 0) == nil)
                try withViewer(port: nil) { viewer in
                    #expect(Q3ViewerGetFlags(viewer) != 0)
                    #expect(Q3ViewerDraw(viewer) == -50)
                    #expect(Q3Error_Get(nil) == kQ3ErrorDrawContextNotSet)
                    var rect = TQ3ViewerRect(top: 0, left: 0, bottom: 0, right: 0)
                    #expect(Q3ViewerGetButtonRect(viewer, kQ3ViewerButtonZoom.rawValue, &rect) == -50)
                    #expect(Q3ViewerSetBounds(viewer, nil) == -50)
                    #expect(Q3ViewerSetCameraByView(viewer, TQ3ViewerCameraView(rawValue: 99)) == -50)
                    #expect(Q3ViewerChangeBrightness(viewer, -1) == -50)
                }
            }
        }

        @Test func flagsBoundsAndSizes() throws {
            try withViewer(port: nil, flags: 0) { viewer in
                #expect(Q3ViewerGetFlags(viewer) == Q3ViewerFlags.standard.rawValue)
                #expect(Q3ViewerSetFlags(viewer, kQ3ViewerActive.rawValue) == 0 && Q3ViewerGetFlags(viewer) == 2)
                var bounds = TQ3ViewerRect(top: 1, left: 2, bottom: 103, right: 204), got = TQ3ViewerRect(top: 0, left: 0, bottom: 0, right: 0)
                #expect(Q3ViewerSetBounds(viewer, &bounds) == 0 && Q3ViewerGetBounds(viewer, &got) == 0)
                #expect(got.top == 1 && got.left == 2 && got.bottom == 103 && got.right == 204)
                var width: TQ3Uns32 = 0, height: TQ3Uns32 = 0
                #expect(Q3ViewerGetDimension(viewer, &width, &height) == 0 && width == 202 && height == 102)
                #expect(Q3ViewerSetDimension(viewer, 30, 40) == 0)
                #expect(Q3ViewerGetDimension(viewer, &width, &height) == 0 && width == 30 && height == 40)
                #expect(Q3ViewerGetMinimumDimension(viewer, &width, &height) == 0 && width > 0 && height > 0)
            }
        }

        @Test func theGroupIsSharedAndTheViewIsLent() throws {
            try withViewer(port: nil) { viewer in
                let group = try #require(Q3ViewerGetGroup(viewer))
                var count: TQ3Uns32 = 0
                #expect(Q3Group_CountObjects(group, &count) == kQ3Success && count == 1)
                #expect(Q3Object_Dispose(group) == kQ3Success)
                #expect(Q3ViewerGetState(viewer) == kQ3ViewerHasModel.rawValue)
                let view = try #require(Q3ViewerGetView(viewer))
                var camera: TQ3CameraObject?
                #expect(Q3View_GetCamera(view, &camera) == kQ3Success && camera != nil)
                _ = Q3Object_Dispose(try #require(camera))
                #expect(Q3ViewerGetView(viewer) == view)
            }
        }

        /// The block outlives its viewer, until the last one goes.
        @Test func writtenDataOpensInAnother() throws {
            try withViewer(port: nil) { other in
                var data: UnsafeMutableRawPointer?, size: TQ3Uns32 = 0
                try withViewer(port: nil) { viewer in
                    #expect(Q3ViewerSetCameraByView(viewer, kQ3ViewerCameraLeft) == 0)
                    size = Q3ViewerWriteData(viewer, &data)
                }
                #expect(size > 0)
                #expect(Q3ViewerUseData(other, try #require(data), TQ3Int32(size)) == 0)
                var cameras: TQ3Uns32 = 0
                #expect(Q3ViewerGetCameraCount(other, &cameras) == 0 && cameras == 1)
                #expect(Q3ViewerSetCameraByNumber(other, 1) == 0 && Q3ViewerSetCameraByNumber(other, 2) == -50)
                #expect(Q3ViewerUseData(other, data, 0) == -50)
            }
        }

        @Test func theUndoStringFitsTheBuffer() throws {
            try withViewer(port: nil) { viewer in
                var string = [CChar](repeating: 1, count: 8), count: TQ3Uns32 = 8
                #expect(!isTrue(Q3ViewerGetUndoString(viewer, &string, &count)) && count == 0 && string[0] == 0)
                #expect(Q3ViewerClear(viewer) == 0)
                #expect(Q3ViewerGetState(viewer) == kQ3ViewerHasUndo.rawValue)
                count = 8
                #expect(isTrue(Q3ViewerGetUndoString(viewer, &string, &count)) && count == 5)
                #expect(string.prefix(6).map { UInt8($0) } == Array("Clear".utf8) + [0])
                count = 3
                #expect(isTrue(Q3ViewerGetUndoString(viewer, &string, &count)) && count == 3)
                #expect(Q3ViewerUndo(viewer) == 0 && Q3ViewerGetState(viewer) == kQ3ViewerHasModel.rawValue)
                #expect(Q3ViewerUndo(viewer) == 0)
            }
        }

        @Test func optionsAreKept() throws {
            try withViewer(port: nil) { viewer in
                var value = kQ3True, type: TQ3ObjectType = 0
                #expect(Q3ViewerGetRemoveBackfaces(viewer, &value) == 0 && value == kQ3False)
                #expect(Q3ViewerSetRemoveBackfaces(viewer, kQ3True) == 0)
                #expect(Q3ViewerGetRemoveBackfaces(viewer, &value) == 0 && value == kQ3True)
                #expect(Q3ViewerSetPhongShading(viewer, kQ3False) == 0)
                #expect(Q3ViewerGetPhongShading(viewer, &value) == 0 && value == kQ3False)
                #expect(Q3ViewerGetRendererType(viewer, &type) == 0 && type == kQ3RendererTypeInteractive)
                #expect(Q3ViewerSetRendererType(viewer, kQ3RendererTypeWireFrame) == 0)
                #expect(Q3ViewerGetRendererType(viewer, &type) == 0 && type == kQ3RendererTypeWireFrame)
                #expect(Q3ViewerSetRendererType(viewer, 0x3F3F3F3F) == -50)
                var color = TQ3ColorARGB(a: 1, r: 0.25, g: 0.5, b: 0.75), got = TQ3ColorARGB(a: 0, r: 0, g: 0, b: 0)
                #expect(Q3ViewerSetBackgroundColor(viewer, &color) == 0 && Q3ViewerGetBackgroundColor(viewer, &got) == 0)
                #expect(got.r == 0.25 && got.g == 0.5 && got.b == 0.75)
                // It's the viewer's, so a port it's given later clears to it.
                #expect(Q3ViewerSetPort(viewer, port) == 0 && Q3ViewerGetPort(viewer) == port)
                #expect(Q3ViewerGetBackgroundColor(viewer, &got) == 0 && got.b == 0.75)
                #expect(Q3ViewerSetPort(viewer, nil) == 0 && Q3ViewerGetPort(viewer) == nil)
            }
        }

        /// The mouse functions take the screen's points, and the cursor's the window's.
        @Test func pointsAreTurnedIntoThePorts() throws {
            let host = HostProgram()
            try host.whileRegistered {
                try withViewer(port: nil) { viewer in
                    #expect(!isTrue(Q3ViewerMouseDown(viewer, 100, 60)))
                    #expect(!isTrue(Q3ViewerContinueTracking(viewer, 1100, 2060)))
                    #expect(isTrue(Q3ViewerMouseDown(viewer, 1100, 2060)))
                    #expect(isTrue(Q3ViewerContinueTracking(viewer, 1120, 2060)))
                    #expect(isTrue(Q3ViewerMouseUp(viewer, 1120, 2060)))
                    #expect(Q3ViewerGetState(viewer) & kQ3ViewerHasUndo.rawValue != 0)
                    var point = TQ3ViewerPoint(v: 60, h: 100)
                    #expect(isTrue(Q3ViewerAdjustCursor(viewer, &point)) && host.cursors == [kQ3HostCursorOrbit])
                    #expect(Q3ViewerCursorChanged(viewer) == 0)
                    #expect(isTrue(Q3ViewerAdjustCursor(viewer, &point)) && host.cursors.count == 2)
                    point.h = 0
                    #expect(!isTrue(Q3ViewerAdjustCursor(viewer, &point)))
                }
            }
        }

        @Test func eventsAreReadByTheHost() throws {
            let host = HostProgram()
            let record = UnsafeMutableRawPointer.allocate(byteCount: 16, alignment: 8)
            defer { record.deallocate() }
            let event = OpaquePointer(record)
            try withViewer(port: nil) { viewer in
                // Without a host there's nothing to read it with.
                #expect(!isTrue(Q3ViewerEvent(viewer, event)))
                try host.whileRegistered {
                    #expect(!isTrue(Q3ViewerEvent(viewer, event)))
                    // A click is followed to its end.
                    host.event.type = kQ3HostEventMouseDown
                    (host.event.x, host.event.y) = (100, 60)
                    host.path = [(110, 60), (130, 60)]
                    #expect(isTrue(Q3ViewerEvent(viewer, event)) && host.path.isEmpty)
                    #expect(!isTrue(Q3ViewerContinueTracking(viewer, 1100, 2060)))
                    #expect(Q3ViewerGetState(viewer) & kQ3ViewerHasUndo.rawValue != 0)
                    // The drag border.
                    (host.event.x, host.event.y) = (11, 60)
                    #expect(isTrue(Q3ViewerEvent(viewer, event)) && host.dragged > 0)
                    // A menu's second item fits the model to the view.
                    let camera = button(kQ3ViewerButtonCamera, of: viewer)
                    (host.event.x, host.event.y) = (TQ3Int32(camera.left) + 3, TQ3Int32(camera.top) + 3)
                    host.choice = 2
                    #expect(isTrue(Q3ViewerEvent(viewer, event)))
                    #expect(Array(host.titles.prefix(4)) == ["Home", "Fit to View", nil, "Front"])
                    // Keys.
                    host.event.type = kQ3HostEventKeyDown
                    host.event.character = 28
                    #expect(isTrue(Q3ViewerEvent(viewer, event)) && isTrue(Q3ViewerHandleKeyEvent(viewer, event)))
                    host.event.character = 97
                    #expect(!isTrue(Q3ViewerHandleKeyEvent(viewer, event)))
                    // The program sees its window's activation too.
                    host.event.type = kQ3HostEventDeactivate
                    #expect(!isTrue(Q3ViewerEvent(viewer, event)) && Q3ViewerGetFlags(viewer) & kQ3ViewerActive.rawValue == 0)
                    host.event.type = kQ3HostEventActivate
                    #expect(!isTrue(Q3ViewerEvent(viewer, event)) && Q3ViewerGetFlags(viewer) & kQ3ViewerActive.rawValue != 0)
                }
            }
        }

        @Test func theScrapIsTheHosts() throws {
            let host = HostProgram()
            try host.whileRegistered {
                try withViewer(port: nil) { viewer in
                    #expect(Q3ViewerPaste(viewer) == -102)
                    #expect(Q3ViewerCut(viewer) == 0 && !host.scrap.isEmpty)
                    #expect(Q3ViewerCopy(viewer) == -50)
                    #expect(Q3ViewerGetState(viewer) == kQ3ViewerHasUndo.rawValue)
                    #expect(Q3ViewerPaste(viewer) == 0 && Q3ViewerGetState(viewer) & kQ3ViewerHasModel.rawValue != 0)
                }
            }
        }

        // MARK: Drawing

        @Test func aViewerDrawsIntoItsPort() throws {
            let host = HostProgram()
            guard canRender() else { return }
            try host.whileRegistered {
                try withViewer(port: port) { viewer in
                    #expect(Q3ViewerSetDrawingCallbackMethod(viewer, { _, data in
                        let host = HostProgram.from(data)
                        host.callbacks += 1
                        return host.callbackError
                    }, host.refCon) == 0)
                    host.drawn = []
                    #expect(Q3ViewerDraw(viewer) == 0 && host.callbacks == 1)
                    #expect(host.drawn.count > 1)
                    // The box is red in the middle, white is around it, and the margin is untouched.
                    let middle = host.pixel(130, 64)
                    #expect(middle.x > 100 && middle.y < 60 && middle.z < 60)
                    #expect(host.pixel(20, 20) == SIMD3(255, 255, 255))
                    #expect(host.pixel(5, 5) == SIMD3(0xAB, 0xAB, 0xAB) && host.pixel(255, 100) == SIMD3(0xAB, 0xAB, 0xAB))
                    #expect(host.pixel(12, 140) == SIMD3(0xDD, 0xDD, 0xDD))

                    host.callbackError = -1
                    #expect(Q3ViewerDrawContent(viewer) == -1 && Q3ViewerDrawControlStrip(viewer) == -1 && host.callbacks == 3)
                    host.callbackError = 0

                    // Cleared, it's all white.
                    #expect(Q3ViewerClear(viewer) == 0 && host.pixel(130, 64) == SIMD3(255, 255, 255))
                    #expect(Q3ViewerUndo(viewer) == 0 && host.pixel(130, 64) == middle)
                }
            }
        }

        @Test func theGrowBoxResizesTheWindowAndTheViewer() throws {
            let host = HostProgram()
            try host.whileRegistered {
                try withViewer(port: port, flags: kQ3ViewerDefault.rawValue | kQ3ViewerDrawGrowBox.rawValue) { viewer in
                    var bounds = TQ3ViewerRect(top: 0, left: 0, bottom: 0, right: 0)
                    _ = Q3ViewerMouseDown(viewer, 1248, 2148)
                    #expect(Q3ViewerGetBounds(viewer, &bounds) == 0 && bounds.bottom == 110 && bounds.right == 250)
                    // The program's own method comes first.
                    #expect(Q3ViewerSetWindowResizeCallback(viewer, { _, data in
                        HostProgram.from(data).height = 160
                        return 0
                    }, host.refCon) == 0)
                    _ = Q3ViewerMouseDown(viewer, 1248, 2108)
                    #expect(Q3ViewerGetBounds(viewer, &bounds) == 0 && bounds.bottom == 150)
                }
            }
        }

        /// A window is made smaller before its viewer is, and a viewer may have no room for its picture or its buttons.
        @Test(arguments: [(400, 300, 0), (90, 60, -20), (4, 4, 0), (1, 1, 5), (30, 20, 250), (30, 20, 300), (0, 0, 10), (-5, -5, 10)])
        func aViewerOfAnySizeOrPlaceDraws(_ width: Int, _ height: Int, _ origin: Int) throws {
            let host = HostProgram()
            guard canRender() else { return }
            try host.whileRegistered {
                try withViewer(port: port, flags: kQ3ViewerDefault.rawValue | kQ3ViewerPaneGrowBox.rawValue) { viewer in
                    var bounds = TQ3ViewerRect(top: Int16(origin), left: Int16(origin), bottom: Int16(origin + height), right: Int16(origin + width))
                    #expect(Q3ViewerSetBounds(viewer, &bounds) == 0)
                    host.drawn = []
                    _ = Q3ViewerDraw(viewer)
                    for area in host.drawn {
                        #expect(area.min.x >= 0 && area.min.y >= 0 && area.max.x <= Float(HostProgram.width) && area.max.y <= Float(HostProgram.height))
                    }
                    for button in [kQ3ViewerButtonCamera, kQ3ViewerButtonOrbit] {
                        var rect = TQ3ViewerRect(top: 0, left: 0, bottom: 0, right: 0)
                        _ = Q3ViewerGetButtonRect(viewer, button.rawValue, &rect)
                        _ = Q3ViewerMouseDown(viewer, TQ3Int32(rect.left) + 1001, TQ3Int32(rect.top) + 2001)
                        _ = Q3ViewerMouseUp(viewer, TQ3Int32(rect.left) + 1001, TQ3Int32(rect.top) + 2001)
                    }
                    for (x, y) in [(origin, origin), (origin + width / 2, origin + height / 2)] {
                        _ = Q3ViewerMouseDown(viewer, TQ3Int32(x) + 1000, TQ3Int32(y) + 2000)
                        _ = Q3ViewerMouseUp(viewer, TQ3Int32(x) + 1007, TQ3Int32(y) + 2007)
                    }
                }
            }
        }

        @Test func thePictureIsAHandle() throws {
            let host = HostProgram()
            guard canRender() else { return }
            try host.whileRegistered {
                try withViewer(port: port) { viewer in
                    let pict = try #require(Q3ViewerGetPict(viewer))
                    let handle = UnsafeMutableRawPointer(pict).assumingMemoryBound(to: UnsafeMutablePointer<CChar>?.self)
                    let bytes = UnsafeRawPointer(try #require(handle.pointee)).assumingMemoryBound(to: UInt8.self)
                    // The content is the viewer without its border and strip: 234 × 102.
                    #expect(Array(UnsafeBufferPointer(start: bytes + 2, count: 8)) == [0, 0, 0, 0, 0, 102, 0, 234])
                    handle.pointee?.deallocate()
                    handle.deallocate()
                    // Its draw context is the window's again.
                    #expect(Q3ViewerDraw(viewer) == 0)
                    #expect(Q3ViewerCopy(viewer) == 0 && Array(host.picture[2..<10]) == [0, 0, 0, 0, 0, 102, 0, 234])
                }
            }
        }
    }
}

/// `Boolean` is Swift's `Bool` on Apple's platforms, and a byte elsewhere.
private func isTrue(_ value: MacBoolean) -> Bool {
    #if canImport(Darwin)
    value
    #else
    value != 0
    #endif
}
