import SceneCore
import Testing
@testable import SceneQuickDraw3D

/// The 3D Viewer's engine: what it shows, its cameras, its tools and its controls.
struct ViewerTests {

    /// A toolbox that chooses a menu item by its title, and records what it's asked.
    private final class TestToolbox: Q3ViewerToolbox {
        var choice: String?
        var items: [Q3ViewerMenuItem] = []
        var cursors: [Q3ViewerCursor] = []
        var clipboard: [UInt8]?
        var picture: ImageBuffer?
        var dragged: [UInt8]?

        override func setCursor(_ cursor: Q3ViewerCursor) { cursors.append(cursor) }
        override func chooseItem(of items: [Q3ViewerMenuItem], at button: Q3ViewerRect) -> Int? {
            self.items = items
            return items.firstIndex { $0.title == choice }
        }
        override func putClipboard(metafile: [UInt8], picture: ImageBuffer?) { (clipboard, self.picture) = (metafile, picture) }
        override func clipboardMetafile() -> [UInt8]? { clipboard }
        override func drag(metafile: [UInt8]) { dragged = metafile }
    }

    private static let bounds = Q3ViewerRect(left: 10, top: 20, right: 330, bottom: 260)

    /// A 2 × 2 × 2 box about (10, 0, 0).
    private func box(at x: Float = 10) -> Q3DisplayGroup {
        let group = Q3DisplayGroup()
        let box = Q3Box(Q3BoxData(origin: Q3Point3D(x - 1, -1, -1), orientation: Q3Vector3D(0, 2, 0), majorAxis: Q3Vector3D(0, 0, 2),
                        minorAxis: Q3Vector3D(2, 0, 0)))
        _ = try? group.add(box)
        box.dispose()
        return group
    }

    private func viewer(flags: Q3ViewerFlags = .default) -> (Q3Viewer, TestToolbox) {
        let viewer = Q3Viewer(bounds: Self.bounds, flags: flags), toolbox = TestToolbox()
        viewer.toolbox = toolbox
        viewer.use(box())
        return (viewer, toolbox)
    }

    /// Where the camera sees a point: from −1 to 1, left to right and bottom to top.
    private func seen(_ point: Q3Point3D, by viewer: Q3Viewer) throws -> Q3Point3D {
        try #require(viewer.view.camera).worldToFrustum.transform(point)
    }

    private func click(_ viewer: Q3Viewer, _ button: Q3ViewerFlags) throws {
        let rect = try #require(viewer.rect(of: button))
        #expect(viewer.mouseDown(x: rect.left + 5, y: rect.top + 5))
        #expect(viewer.mouseUp(x: rect.left + 5, y: rect.top + 5))
    }

    // MARK: Flags and layout

    @Test func theDefaultFlagStandsForTheStandardOnes() {
        let viewer = Q3Viewer(bounds: Self.bounds)
        #expect(viewer.flags == .standard)
        viewer.flags = [.default, .drawFrame]
        #expect(viewer.flags == Q3ViewerFlags.standard.union(.drawFrame))
        viewer.flags = [.buttonZoom]
        #expect(viewer.flags == [.buttonZoom])
    }

    @Test func theButtonsAreCenteredInTheStrip() throws {
        let (viewer, _) = viewer()
        let camera = try #require(viewer.rect(of: .buttonCamera)), options = try #require(viewer.rect(of: .buttonOptions))
        #expect(camera.left - Self.bounds.left == Self.bounds.right - options.right)
        #expect(camera.top >= Self.bounds.bottom - 32 && camera.bottom <= Self.bounds.bottom)
        #expect(viewer.rect(of: .buttonZoom) == nil)
        viewer.flags.remove(.controllerVisible)
        #expect(viewer.rect(of: .buttonCamera) == nil)
    }

    @Test func thePictureLeavesRoomForTheStripAndBorders() {
        let (viewer, _) = viewer()
        #expect(viewer.contentRect == Q3ViewerRect(left: 13, top: 23, right: 327, bottom: 225))
        viewer.flags = [.drawFrame]
        #expect(viewer.contentRect == Q3ViewerRect(left: 11, top: 21, right: 329, bottom: 259))
    }

    @Test func theSmallestPaneHoldsTheButtons() throws {
        let (viewer, _) = viewer()
        let least = viewer.minimumDimension
        viewer.bounds = Q3ViewerRect(left: 0, top: 0, right: least.width, bottom: least.height)
        #expect(try #require(viewer.rect(of: .buttonCamera)).left >= 0)
        #expect(try #require(viewer.rect(of: .buttonOptions)).right <= least.width)
        #expect(viewer.contentRect.height > 0)
    }

    // MARK: Cameras

    @Test func aNewModelIsSeenWholeFromTheFront() throws {
        let (viewer, _) = viewer()
        let camera = try #require(viewer.view.camera)
        #expect(camera.data.placement.pointOfInterest == Q3Point3D(10, 0, 0))
        #expect(camera.data.placement.cameraLocation.x == 10 && camera.data.placement.cameraLocation.z > 1)
        guard case .viewAngleAspect(_, let aspect) = camera.projection else { Issue.record("not a view angle camera"); return }
        #expect(abs(aspect - 314.0 / 202) < 1e-5)
        for x in [Float(9), 11] {
            for y in [Float(-1), 1] {
                for z in [Float(-1), 1] {
                    let p = try seen(Q3Point3D(x, y, z), by: viewer)
                    #expect(abs(p.x) < 1 && abs(p.y) < 1 && p.z < 0 && p.z > -1)
                }
            }
        }
    }

    @Test(arguments: [(Q3ViewerCameraView.front, Q3Vector3D(0, 0, 1)), (.back, Q3Vector3D(0, 0, -1)), (.left, Q3Vector3D(-1, 0, 0)),
                      (.right, Q3Vector3D(1, 0, 0)), (.top, Q3Vector3D(0, 1, 0)), (.bottom, Q3Vector3D(0, -1, 0))])
    func eachSideIsSeenFromThere(_ side: Q3ViewerCameraView, _ direction: Q3Vector3D) throws {
        let (viewer, _) = viewer()
        viewer.look(from: side)
        let placement = try #require(viewer.view.camera).data.placement
        #expect(Q3Math.length(Q3Math.normalize(placement.cameraLocation - Q3Point3D(10, 0, 0)) - direction) < 1e-5)
        #expect(abs(try seen(Q3Point3D(10, 0, 0), by: viewer).x) < 1e-4)
    }

    @Test func fittingKeepsWhereTheCameraLooksFrom() throws {
        let (viewer, _) = viewer()
        viewer.look(from: .left)
        viewer.truck(by: 5)
        viewer.look(from: .fit)
        let placement = try #require(viewer.view.camera).data.placement
        viewer.look(from: .left)
        let left = try #require(viewer.view.camera).data.placement
        #expect(Q3Math.length(placement.cameraLocation - left.cameraLocation) < 1e-3)
    }

    @Test func theAspectRatioFollowsThePane() throws {
        let (viewer, _) = viewer(flags: [])
        viewer.bounds = Q3ViewerRect(left: 0, top: 0, right: 400, bottom: 100)
        guard case .viewAngleAspect(_, let aspect)? = viewer.view.camera?.projection else { Issue.record("no camera"); return }
        #expect(aspect == 4)
    }

    /// An orthographic camera's shorter side sees as much in a pane of any shape.
    @Test func anOrthographicCameraIsShapedToThePane() {
        let data = Q3CameraData(placement: Q3CameraPlacement(cameraLocation: Q3Point3D(0, 0, 5)), range: Q3CameraRange(hither: 1, yon: 9))
        let viewpoint = Q3Viewer.Viewpoint(data: data, projection: .orthographic(left: -1, top: 1, right: 1, bottom: -1))
        #expect(viewpoint.shaped(to: 2).projection == .orthographic(left: -2, top: 1, right: 2, bottom: -1))
        #expect(viewpoint.shaped(to: 2).shaped(to: 1) == viewpoint)
        #expect(viewpoint.shaped(to: 2).looksLike(viewpoint))
    }

    // MARK: Tools

    /// The middle of the picture.
    private let middle = (x: 170, y: 124)

    private func drag(_ viewer: Q3Viewer, dx: Int, dy: Int) {
        #expect(viewer.mouseDown(x: middle.x, y: middle.y))
        #expect(viewer.mouseMoved(x: middle.x + dx / 2, y: middle.y + dy / 2))
        #expect(viewer.mouseUp(x: middle.x + dx, y: middle.y + dy))
    }

    @Test func orbitingTurnsTheFrontTheWayTheMouseGoes() throws {
        let (viewer, _) = viewer()
        let front = Q3Point3D(10, 0, 1)
        drag(viewer, dx: 30, dy: 0)
        #expect(try seen(front, by: viewer).x > 0.01)
        #expect(abs(try seen(front, by: viewer).y) < 1e-3)
        viewer.restoreView()
        drag(viewer, dx: 0, dy: -30)
        #expect(try seen(front, by: viewer).y > 0.01)
        // The model turns in place.
        #expect(Q3Math.length(try seen(Q3Point3D(10, 0, 0), by: viewer) * Q3Vector3D(1, 1, 0)) < 1e-3)
    }

    @Test func truckingDownComesCloser() throws {
        let (viewer, _) = viewer()
        try viewer.setCurrentButton(.buttonTruck)
        let before = try #require(viewer.view.camera).data.placement.cameraLocation.z
        drag(viewer, dx: 0, dy: 40)
        let closer = try #require(viewer.view.camera).data.placement.cameraLocation.z
        #expect(closer < before)
        drag(viewer, dx: 0, dy: -80)
        #expect(try #require(viewer.view.camera).data.placement.cameraLocation.z > closer)
    }

    @Test func zoomingNarrowsTheView() throws {
        let (viewer, _) = viewer()
        try viewer.setCurrentButton(.buttonZoom)
        let location = try #require(viewer.view.camera).data.placement.cameraLocation
        let before = try seen(Q3Point3D(11, 0, 1), by: viewer).x
        drag(viewer, dx: 0, dy: 40)
        #expect(try seen(Q3Point3D(11, 0, 1), by: viewer).x > before)
        #expect(try #require(viewer.view.camera).data.placement.cameraLocation == location)
    }

    /// The middle of the model goes as far as the mouse does.
    @Test func dollyingFollowsTheMouse() throws {
        let (viewer, _) = viewer()
        try viewer.setCurrentButton(.buttonDolly)
        drag(viewer, dx: 50, dy: -20)
        let p = try seen(Q3Point3D(10, 0, 0), by: viewer), content = viewer.contentRect
        #expect(abs(p.x * Float(content.width) / 2 - 50) < 0.5)
        #expect(abs(p.y * Float(content.height) / 2 - 20) < 0.5)
    }

    @Test func theArrowKeysUseTheTool() throws {
        let (viewer, _) = viewer()
        #expect(viewer.keyDown(29))
        #expect(try seen(Q3Point3D(10, 0, 1), by: viewer).x > 0.01)
        #expect(!viewer.keyDown(65))
        try viewer.setCurrentButton(.buttonTruck)
        let before = try #require(viewer.view.camera).data.placement.cameraLocation
        #expect(!viewer.keyDown(28))
        #expect(viewer.keyDown(31))
        #expect(Q3Math.length(try #require(viewer.view.camera).data.placement.cameraLocation - Q3Point3D(10, 0, 0))
            < Q3Math.length(before - Q3Point3D(10, 0, 0)))
        // More of one key is one change.
        viewer.keyDown(31)
        #expect(viewer.changes.count == 2)
    }

    @Test func onlyToolsAreTheCurrentButton() {
        let (viewer, _) = viewer()
        #expect(throws: Q3Error.parameterOutOfRange) { try viewer.setCurrentButton(.buttonReset) }
        #expect(viewer.currentButton == .buttonOrbit)
    }

    // MARK: Controls

    @Test func buttonsChooseToolsAndReset() throws {
        let (viewer, _) = viewer()
        try click(viewer, .buttonDolly)
        #expect(viewer.currentButton == .buttonDolly)
        let front = try #require(viewer.view.camera).data
        drag(viewer, dx: 30, dy: 0)
        #expect(viewer.view.camera?.data != front)
        // Let go away from the button, it does nothing.
        let reset = try #require(viewer.rect(of: .buttonReset))
        viewer.mouseDown(x: reset.left + 2, y: reset.top + 2)
        viewer.mouseUp(x: 100, y: 100)
        #expect(viewer.view.camera?.data != front)
        try click(viewer, .buttonReset)
        #expect(viewer.view.camera?.data == front)
        #expect(viewer.undoName == "Reset")
    }

    @Test func clicksElsewhereArentTheViewers() {
        let (viewer, _) = viewer()
        #expect(!viewer.mouseDown(x: 5, y: 5))
        #expect(!viewer.mouseMoved(x: 100, y: 100))
        #expect(!viewer.mouseUp(x: 100, y: 100))
        // The strip, away from its buttons.
        #expect(!viewer.mouseDown(x: 12, y: 250))
    }

    @Test func theBadgeShowsTheStrip() throws {
        let (viewer, _) = viewer(flags: [.showBadge, .active])
        let badge = try #require(viewer.badgeRect)
        #expect(viewer.mouseDown(x: badge.left + 1, y: badge.top + 1))
        #expect(viewer.flags == [.active, .controllerVisible])
    }

    @Test func thePaneGrowBoxResizesTheViewer() {
        let (viewer, _) = viewer(flags: [.default, .paneGrowBox])
        var resizes = 0
        viewer.didResizePane = { resizes += 1 }
        #expect(viewer.mouseDown(x: 328, y: 258))
        viewer.mouseUp(x: 348, y: 288)
        #expect(viewer.bounds == Q3ViewerRect(left: 10, top: 20, right: 350, bottom: 290) && resizes == 1)
        // It stops where the buttons still fit.
        viewer.mouseDown(x: 348, y: 288)
        viewer.mouseUp(x: 0, y: 0)
        #expect(viewer.bounds.width == viewer.minimumDimension.width && viewer.bounds.height == viewer.minimumDimension.height)
    }

    @Test func theWindowGrowBoxIsTheProgramsWithoutACallback() {
        let (viewer, _) = viewer(flags: [.default, .drawGrowBox])
        #expect(!viewer.mouseDown(x: 328, y: 258))
        var resizes = 0
        viewer.resizeWindow = {
            resizes += 1
            return resizes > 1
        }
        #expect(!viewer.mouseDown(x: 328, y: 258) && resizes == 1)
        #expect(viewer.mouseDown(x: 328, y: 258) && resizes == 2)
    }

    /// The viewer keeps its margins, or fills the window still, unless the program places it itself.
    @Test func theViewerGrowsWithItsWindow() {
        let (viewer, _) = viewer(flags: [.default, .drawGrowBox])
        let bytes = UnsafeMutableRawBufferPointer.allocate(byteCount: 500 * 500 * 4, alignment: 4)
        defer { bytes.deallocate() }
        func window(_ width: Int, _ height: Int) -> Q3PixmapBuffer {
            Q3PixmapBuffer(bytes: bytes, width: width, height: height, rowBytes: width * 4, pixelType: .argb32)
        }
        let context = Q3PixmapDrawContext(pixmap: window(340, 270))
        viewer.drawContext = context
        viewer.resizeWindow = {
            context.pixmap = window(400, 250)
            return true
        }
        #expect(viewer.mouseDown(x: 328, y: 258))
        #expect(viewer.bounds == Q3ViewerRect(left: 10, top: 20, right: 390, bottom: 240))
        let placed = Q3ViewerRect(left: 0, top: 0, right: 340, bottom: 270)
        viewer.resizeWindow = {
            context.pixmap = window(340, 270)
            viewer.bounds = placed
            return true
        }
        #expect(viewer.mouseDown(x: 388, y: 238))
        #expect(viewer.bounds == placed)
        viewer.resizeWindow = nil
    }

    @Test func theMenusChangeTheView() throws {
        let (viewer, toolbox) = viewer()
        toolbox.choice = "Left"
        try click(viewer, .buttonCamera)
        #expect(try #require(viewer.view.camera).data.placement.cameraLocation.x < 9)
        toolbox.choice = "Wireframe"
        try click(viewer, .buttonOptions)
        #expect(viewer.view.renderer?.leafType == .wireFrameRenderer)
        toolbox.choice = "Remove Backfaces"
        try click(viewer, .buttonOptions)
        #expect(viewer.removesBackfaces)
        #expect(toolbox.items.first { $0.title == "Wireframe" }?.isChecked == true)
        toolbox.choice = "Black Background"
        try click(viewer, .buttonOptions)
        #expect(viewer.background == Q3ColorARGB(a: 1, r: 0, g: 0, b: 0))
        toolbox.choice = nil
        try click(viewer, .buttonOptions)
        #expect(toolbox.items.first { $0.title == "Phong Shading" }?.isChecked == true)
    }

    @Test func theCursorIsTheTools() throws {
        let (viewer, toolbox) = viewer()
        #expect(viewer.adjustCursor(x: 100, y: 100) && viewer.adjustCursor(x: 101, y: 100))
        #expect(toolbox.cursors == [.orbit])
        #expect(viewer.adjustCursor(x: 100, y: 250) && viewer.adjustCursor(x: 10, y: 100))
        #expect(toolbox.cursors == [.orbit, .arrow, .hand])
        viewer.cursorChanged()
        #expect(viewer.adjustCursor(x: 10, y: 100) && toolbox.cursors.count == 4)
        #expect(!viewer.adjustCursor(x: 5, y: 5))
    }

    @Test func theBorderDragsTheModel() {
        let (viewer, toolbox) = viewer()
        #expect(viewer.mouseDown(x: 11, y: 100))
        #expect(toolbox.dragged?.prefix(4).elementsEqual("3DMF".utf8) == true || toolbox.dragged?.prefix(4).elementsEqual("FMD3".utf8) == true)
        toolbox.dragged = nil
        viewer.flags.insert(.draggingOutOff)
        #expect(!viewer.mouseDown(x: 11, y: 100) && toolbox.dragged == nil)
    }

    // MARK: Editing

    @Test func cuttingPastingAndUndoing() throws {
        let (viewer, toolbox) = viewer()
        #expect(viewer.undoName == nil && !viewer.undo())
        try viewer.cut()
        #expect(!viewer.hasModel && viewer.undoName == "Cut" && toolbox.clipboard != nil)
        #expect(viewer.undo() && viewer.hasModel && viewer.undoName == nil)
        #expect(viewer.modelBounds?.max.x == 11)
        viewer.clear()
        #expect(!viewer.hasModel && viewer.undoName == "Clear")
        #expect(try viewer.paste())
        #expect(viewer.hasModel && viewer.undoName == "Paste" && viewer.modelBounds?.max.x == 11)
        toolbox.clipboard = nil
        #expect(try !viewer.paste())
        toolbox.clipboard = [1, 2, 3]
        #expect(throws: Q3Error.self) { _ = try viewer.paste() }
        #expect(viewer.hasModel)
    }

    @Test func undoingPutsTheCameraBack() throws {
        let (viewer, _) = viewer()
        let before = try #require(viewer.view.camera).data
        drag(viewer, dx: 30, dy: 10)
        #expect(viewer.undoName == "Rotate")
        viewer.undo()
        #expect(viewer.view.camera?.data == before && viewer.undoName == nil)
        // A click without a drag is no change.
        drag(viewer, dx: 0, dy: 0)
        #expect(viewer.undoName == nil)
    }

    @Test func nothingIsCopiedFromAnEmptyViewer() {
        let viewer = Q3Viewer(bounds: Self.bounds)
        #expect(throws: Q3Error.invalidObject) { try viewer.copy() }
        #expect(viewer.undoName == nil)
    }

    // MARK: Metafiles

    private func reopened(_ viewer: Q3Viewer) throws -> Q3Viewer {
        let opened = Q3Viewer(bounds: Self.bounds)
        try opened.use(Q3MemoryStorage(viewer.metafile()))
        return opened
    }

    @Test(arguments: [Q3ViewerFlags.default, [.default, .outputTextMode]])
    func aModelIsWrittenAndRead(_ flags: Q3ViewerFlags) throws {
        let (viewer, _) = viewer(flags: flags)
        let isText = try viewer.metafile().starts(with: Array("3DMetafile".utf8))
        #expect(isText == flags.contains(.outputTextMode))
        let opened = try reopened(viewer)
        #expect(opened.modelBounds == viewer.modelBounds)
        // The camera hasn't been moved, so there's none.
        #expect(opened.viewHints.isEmpty && opened.cameras.isEmpty)
    }

    @Test func aMovedCameraIsWritten() throws {
        let (viewer, _) = viewer()
        drag(viewer, dx: 30, dy: 10)
        let opened = try reopened(viewer)
        #expect(opened.cameras.count == 1)
        let there = try #require(opened.view.camera).data.placement, here = try #require(viewer.view.camera).data.placement
        #expect(Q3Math.length(there.cameraLocation - here.cameraLocation) < 1e-4)
        // Moved again, there are two, and each can be looked from.
        opened.look(from: .top)
        let again = try reopened(opened)
        #expect(again.cameras.count == 2)
        try again.look(fromCamera: 2)
        #expect(try #require(again.view.camera).data.placement.cameraLocation.y > 1)
        try again.look(fromCamera: 1)
        #expect(Q3Math.length(try #require(again.view.camera).data.placement.cameraLocation - here.cameraLocation) < 1e-4)
        #expect(throws: Q3Error.parameterOutOfRange) { try again.look(fromCamera: 3) }
        #expect(throws: Q3Error.parameterOutOfRange) { try again.look(fromCamera: 0) }
        // Moving the view's camera leaves the hints'.
        again.truck(by: 3)
        again.restoreView()
        #expect(Q3Math.length(try #require(again.view.camera).data.placement.cameraLocation - here.cameraLocation) < 1e-4)
    }

    @Test func dimensionsAreTheViewHints() throws {
        let (viewer, _) = viewer()
        #expect(viewer.dimension == (320, 240))
        viewer.setDimension(width: 64, height: 48)
        #expect(viewer.dimension == (64, 48) && viewer.viewHints.count == 1)
        #expect(try reopened(viewer).dimension == (64, 48))
    }

    @Test func anUnreadableMetafileLeavesTheModel() {
        let (viewer, _) = viewer()
        #expect(throws: Q3Error.self) { try viewer.use(Q3MemoryStorage([0, 1, 2, 3])) }
        #expect(viewer.hasModel)
    }

    // MARK: Lights

    @Test func brightnessScalesEachLightsOwn() throws {
        let (viewer, _) = viewer()
        let lights = try #require(viewer.view.lightGroup).lights, own = lights.map(\.data.brightness)
        viewer.brightness = 0.5
        #expect(lights.map(\.data.brightness) == own.map { $0 * 0.5 })
        viewer.brightness = 2
        #expect(lights.map(\.data.brightness) == own.map { $0 * 2 })
        viewer.brightness = 1
        #expect(lights.map(\.data.brightness) == own)
    }

    // MARK: Drawing

    /// A window drawn without a rasterizer: only what the viewer paints itself.
    @Test func theControlsArePaintedAroundThePicture() throws {
        let width = 340, height = 270
        let bytes = UnsafeMutableRawBufferPointer.allocate(byteCount: width * height * 4, alignment: 4)
        defer { bytes.deallocate() }
        bytes.initializeMemory(as: UInt8.self, repeating: 0x7F)
        let context = Q3PixmapDrawContext(pixmap: Q3PixmapBuffer(bytes: bytes, width: width, height: height, rowBytes: width * 4,
                                                                 pixelType: .argb32))
        let (viewer, _) = viewer(flags: [.default, .drawFrame])
        #expect(throws: Q3Error.drawContextNotSet) { try viewer.draw() }
        viewer.drawContext = context
        var draws = 0
        viewer.didDraw = { draws += 1 }
        try viewer.draw()
        #expect(draws == 1)
        func red(_ x: Int, _ y: Int) -> UInt8 { bytes[(y * width + x) * 4 + 1] }
        // The frame, the strip, and what's neither.
        #expect(red(10, 20) == 0 && red(100, 20) == 0 && red(329, 100) == 0)
        #expect(red(12, 250) == 0xDD)
        #expect(red(9, 20) == 0x7F && red(330, 100) == 0x7F && red(100, 260) == 0x7F && red(170, 120) == 0x7F)
        // A button's picture is dark on it.
        let dolly = try #require(viewer.rect(of: .buttonDolly))
        #expect(red((dolly.left + dolly.right) / 2, (dolly.top + dolly.bottom) / 2) < 0x40)
    }

    // MARK: Pictures

    @Test func rowsArePackedAsTheToolboxPacksThem() {
        // Apple's own example, from Technical Note TN1023.
        let unpacked: [UInt8] = [0xAA, 0xAA, 0xAA, 0x80, 0x00, 0x2A, 0xAA, 0xAA, 0xAA, 0xAA, 0x80, 0x00, 0x2A, 0x22, 0xAA, 0xAA,
                                 0xAA, 0xAA, 0xAA, 0xAA, 0xAA, 0xAA, 0xAA, 0xAA]
        #expect(Q3Viewer.packBits(unpacked) == [0xFE, 0xAA, 0x02, 0x80, 0x00, 0x2A, 0xFD, 0xAA, 0x03, 0x80, 0x00, 0x2A, 0x22, 0xF7, 0xAA])
        #expect(Q3Viewer.packBits(Array(repeating: 7, count: 130)) == [0x81, 7, 1, 7, 7])
        #expect(Q3Viewer.packBits([]) == [])
    }

    @Test func aPictureSaysItsSize() {
        let image = ImageBuffer(width: 3, height: 2, format: .rgba8, pixels: Array(repeating: 9, count: 24))
        let picture = Q3Viewer.macintoshPicture(of: image)
        #expect(Array(picture[2..<14]) == [0, 0, 0, 0, 0, 2, 0, 3, 0x00, 0x11, 0x02, 0xFF])
        #expect(picture.suffix(2) == [0x00, 0xFF])
        #expect(Int(picture[0]) << 8 | Int(picture[1]) == picture.count)
    }
}
