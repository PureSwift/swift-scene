// What a 3D Viewer's user does with it: the controller strip, the tools that move the camera, keys, cursors and menus.
// The strip's layout and the tools' speeds follow Quesa's E3Viewer.cpp and E3ViewerTools.cpp.
// Copyright (c) 1999-2021, Quesa Developers. All rights reserved.
// Licensed under the BSD 3-Clause License; see LICENSE-Quesa.

import SceneCore
import Synchronization

/// The cursors a viewer shows.
public enum Q3ViewerCursor: UInt32, Hashable, Sendable {
    case arrow = 0
    /// Over what the model is dragged by.
    case hand = 1
    case truck = 2
    case orbit = 3
    case zoom = 4
    case dolly = 5
}

/// An item of a viewer's pop-up menu.
public struct Q3ViewerMenuItem: Hashable, Sendable {
    /// Nil for a line between items.
    public var title: String?
    public var isChecked: Bool

    public init(title: String?, isChecked: Bool = false) {
        self.title = title
        self.isChecked = isChecked
    }
}

/// What a viewer asks of the window system it's in. This class has no cursors or menus, and drags nothing; its
/// clipboard is one the program's viewers share.
open class Q3ViewerToolbox {

    private static let clipboard = Mutex<[UInt8]?>(nil)

    public init() {}

    open func setCursor(_ cursor: Q3ViewerCursor) {}

    /// Pops a menu up at a button, and waits for the index of the item chosen.
    open func chooseItem(of items: [Q3ViewerMenuItem], at button: Q3ViewerRect) -> Int? { nil }

    /// Puts a model on the clipboard, with a picture of it when there is one.
    open func putClipboard(metafile: [UInt8], picture: ImageBuffer?) throws(Q3Error) {
        Self.clipboard.withLock { $0 = metafile }
    }

    /// The clipboard's model, if it has one.
    open func clipboardMetafile() throws(Q3Error) -> [UInt8]? {
        Self.clipboard.withLock { $0 }
    }

    /// Drags a model out of the viewer, to the end of the drag.
    open func drag(metafile: [UInt8]) {}
}

extension Q3Viewer {

    /// What the mouse, held down, is doing.
    enum Tracking {
        case none
        /// Moving the camera with a tool, from where the mouse was last.
        case tool(x: Int, y: Int, before: Viewpoint?)
        /// The reset button, which works when the mouse is let go over it.
        case reset(isInside: Bool)
        /// The pane's grow box, from where the mouse went down.
        case growPane(x: Int, y: Int, from: Q3ViewerRect)
        /// Nothing more until it's let go.
        case done
    }

    // MARK: Layout

    static let stripHeight = 32
    static let dragBorderWidth = 3
    private static let buttonHeight = 24
    private static let buttonWidth = 34
    private static let menuButtonWidth = 42
    private static let buttonGap = 6
    private static let growBoxSize = 15
    private static let badgeSize = 24

    static let buttons: [Q3ViewerFlags] = [.buttonCamera, .buttonTruck, .buttonOrbit, .buttonZoom, .buttonDolly,
                                           .buttonReset, .buttonOptions]
    private static let tools: [Q3ViewerFlags] = [.buttonTruck, .buttonOrbit, .buttonZoom, .buttonDolly]

    /// Where the picture is.
    public var contentRect: Q3ViewerRect { pictureArea.inset(by: borderWidth) }

    /// The picture with its frame and border: all of the pane but the controller strip.
    var pictureArea: Q3ViewerRect {
        var area = bounds
        if flags.contains(.controllerVisible) { area.bottom = max(area.top, area.bottom - Self.stripHeight) }
        return area
    }

    var borderWidth: Int {
        (flags.contains(.drawFrame) ? 1 : 0) + (flags.contains(.drawDragBorder) ? Self.dragBorderWidth : 0)
    }

    var stripRect: Q3ViewerRect? {
        guard flags.contains(.controllerVisible) else { return nil }
        return Q3ViewerRect(left: bounds.left, top: pictureArea.bottom, right: bounds.right, bottom: bounds.bottom)
    }

    private static func width(of button: Q3ViewerFlags) -> Int {
        button == .buttonCamera || button == .buttonOptions ? menuButtonWidth : buttonWidth
    }

    /// The buttons shown, each with its left edge within them all, and their width together.
    private var buttonLayout: (lefts: [(button: Q3ViewerFlags, left: Int)], width: Int) {
        var lefts: [(button: Q3ViewerFlags, left: Int)] = [], width = 0, hasGap = false
        for button in Self.buttons where flags.contains(button) {
            if !hasGap, button == .buttonReset || button == .buttonOptions {
                if width > 0 { width += Self.buttonGap }
                hasGap = true
            }
            lefts.append((button, width))
            width += Self.width(of: button)
        }
        return (lefts, width)
    }

    /// `Q3ViewerGetButtonRect`: where a button is, or nil when it isn't shown.
    public func rect(of button: Q3ViewerFlags) -> Q3ViewerRect? {
        guard let strip = stripRect else { return nil }
        let layout = buttonLayout
        guard let place = layout.lefts.first(where: { $0.button == button }) else { return nil }
        let left = strip.left + (strip.width - layout.width) / 2 + place.left, top = strip.bottom - 4 - Self.buttonHeight
        return Q3ViewerRect(left: left, top: top, right: left + Self.width(of: button), bottom: top + Self.buttonHeight)
    }

    /// `Q3ViewerGetMinimumDimension`: the smallest pane that holds the buttons, the pane's grow box and some picture.
    public var minimumDimension: (width: Int, height: Int) {
        var width = 32 + 2 * borderWidth, height = 32 + 2 * borderWidth
        if flags.contains(.controllerVisible) {
            // The buttons are centred, so what the grow box takes at one end is left at both.
            let ends = flags.contains(.paneGrowBox) ? Self.growBoxSize + 1 : 0
            width = max(width, buttonLayout.width + 2 * max(ends, Self.buttonGap))
            height += Self.stripHeight
        }
        return (width, height)
    }

    var badgeRect: Q3ViewerRect? {
        guard flags.contains(.showBadge), !flags.contains(.controllerVisible) else { return nil }
        let content = contentRect
        return Q3ViewerRect(left: content.left + 4, top: content.bottom - 4 - Self.badgeSize,
                            right: content.left + 4 + Self.badgeSize, bottom: content.bottom - 4)
    }

    /// The window's grow box, in the pane's corner.
    var windowGrowRect: Q3ViewerRect? {
        guard flags.contains(.drawGrowBox) else { return nil }
        return Q3ViewerRect(left: bounds.right - Self.growBoxSize, top: bounds.bottom - Self.growBoxSize,
                            right: bounds.right, bottom: bounds.bottom)
    }

    /// The pane's grow box, in the strip. The window's takes its place when both are asked for.
    var paneGrowRect: Q3ViewerRect? {
        guard flags.contains(.paneGrowBox), !flags.contains(.drawGrowBox), let strip = stripRect else { return nil }
        return Q3ViewerRect(left: strip.right - Self.growBoxSize, top: strip.bottom - Self.growBoxSize,
                            right: strip.right, bottom: strip.bottom)
    }

    /// `Q3ViewerSetCurrentButton`: one of the four tools.
    public func setCurrentButton(_ button: Q3ViewerFlags) throws(Q3Error) {
        guard Self.tools.contains(button) else { throw .parameterOutOfRange }
        currentButton = button
    }

    // MARK: The mouse

    /// `Q3ViewerMouseDown`: the mouse went down at a point of the window. True when that's something of the viewer's,
    /// which then follows the mouse until it's let go.
    @discardableResult
    public func mouseDown(x: Int, y: Int) -> Bool {
        tracking = .none
        trackedSphere = nil
        guard bounds.contains(x: x, y: y) else { return false }
        if let badge = badgeRect, badge.contains(x: x, y: y) {
            flags = flags.subtracting(.showBadge).union(.controllerVisible)
            return finish { () throws(Q3Error) in try draw() }
        }
        if let box = windowGrowRect, box.contains(x: x, y: y) {
            let before = (window: drawContext?.size, bounds: bounds)
            guard let resizeWindow, resizeWindow() else { return false }
            if bounds == before.bounds, let old = before.window, let new = drawContext?.size, new.width > 0, new.height > 0 {
                bounds.right = max(bounds.left, bounds.right + new.width - old.width)
                bounds.bottom = max(bounds.top, bounds.bottom + new.height - old.height)
            }
            return finish { () throws(Q3Error) in try draw() }
        }
        if flags.contains(.dragMode) { return dragModel() }
        if let box = paneGrowRect, box.contains(x: x, y: y) {
            tracking = .growPane(x: x, y: y, from: bounds)
            return true
        }
        if contentRect.contains(x: x, y: y) {
            trackedSphere = modelSphere
            tracking = .tool(x: x, y: y, before: view.camera.map(Viewpoint.init))
            return true
        }
        guard let strip = stripRect, strip.contains(x: x, y: y) else { return dragModel() }
        guard let button = Self.buttons.first(where: { rect(of: $0)?.contains(x: x, y: y) ?? false }) else { return false }
        press(button)
        return true
    }

    private func press(_ button: Q3ViewerFlags) {
        switch button {
        case .buttonReset:
            tracking = .reset(isInside: true)
            try? drawControlStrip()
        case .buttonCamera, .buttonOptions:
            tracking = .done
            pressedMenu = button
            try? drawControlStrip()
            if button == .buttonCamera { chooseCamera() } else { chooseOption() }
            pressedMenu = nil
            try? draw()
        default:
            tracking = .done
            currentButton = button
            try? drawControlStrip()
        }
    }

    private func finish(_ body: () throws(Q3Error) -> Void) -> Bool {
        try? body()
        tracking = .done
        return true
    }

    /// Whether the model can be dragged out.
    private var dragsOut: Bool {
        flags.isDisjoint(with: [.draggingOff, .draggingOutOff]) && hasModel
    }

    private func dragModel() -> Bool {
        guard dragsOut, let metafile = try? metafile() else { return false }
        toolbox.drag(metafile: metafile)
        tracking = .done
        return true
    }

    /// `Q3ViewerContinueTracking`: the mouse, still down, is at a point. False when it went down on nothing of the
    /// viewer's.
    @discardableResult
    public func mouseMoved(x: Int, y: Int) -> Bool {
        switch tracking {
        case .none:
            return false
        case .tool(let lastX, let lastY, let before):
            guard x != lastX || y != lastY else { return true }
            use(currentButton, fromX: lastX, fromY: lastY, toX: x, toY: y)
            tracking = .tool(x: x, y: y, before: before)
            try? drawContent()
        case .reset(let wasInside):
            let isInside = rect(of: .buttonReset)?.contains(x: x, y: y) ?? false
            tracking = .reset(isInside: isInside)
            if isInside != wasInside { try? drawControlStrip() }
        case .growPane, .done:
            break
        }
        return true
    }

    /// `Q3ViewerMouseUp`: the mouse was let go at a point. False when it went down on nothing of the viewer's.
    @discardableResult
    public func mouseUp(x: Int, y: Int) -> Bool {
        guard mouseMoved(x: x, y: y) else { return false }
        let tracked = tracking
        tracking = .none
        trackedSphere = nil
        switch tracked {
        case .none, .done:
            break
        case .tool(_, _, let before):
            rememberViewpoint(before, name: Self.name(of: currentButton))
        case .reset(let isInside):
            if isInside { restoreView() }
            try? draw()
        case .growPane(let startX, let startY, let start):
            let least = minimumDimension
            var grown = start
            grown.right = start.left + max(least.width, start.width + x - startX)
            grown.bottom = start.top + max(least.height, start.height + y - startY)
            guard grown != start else { break }
            bounds = grown
            if let didResizePane { didResizePane() } else { try? draw() }
        }
        return true
    }

    /// Whether the mouse is being followed.
    public var isTracking: Bool {
        if case .none = tracking { return false }
        return true
    }

    // MARK: Moving the camera

    private static func name(of button: Q3ViewerFlags) -> String {
        switch button {
        case .buttonTruck: "Distance"
        case .buttonZoom: "Zoom"
        case .buttonDolly: "Move"
        default: "Rotate"
        }
    }

    /// A tool dragged from one point of the window to another. The model follows the mouse.
    func use(_ button: Q3ViewerFlags, fromX: Int, fromY: Int, toX: Int, toY: Int) {
        let content = contentRect
        switch button {
        case .buttonTruck, .buttonZoom:
            // Down is closer.
            let distance = Float(toY - fromY) * 0.004
            let factor = distance < 0 ? 1 - distance : 1 / (1 + distance)
            if button == .buttonTruck { truck(by: factor) } else { zoom(by: factor) }
        case .buttonDolly:
            dolly(x: Float(toX - fromX) / Float(max(1, content.height)), y: Float(fromY - toY) / Float(max(1, content.height)))
        default:
            // A ball filling the picture, rolled under the mouse.
            let radius = Float(max(1, min(content.width, content.height))) / 2
            let center = Q3Point2D(Float(content.left + content.right), Float(content.top + content.bottom)) / 2
            func onBall(_ x: Int, _ y: Int) -> Q3Vector3D {
                let p = Q3Point2D(Float(x) - center.x, center.y - Float(y)) / radius
                let square = p.x * p.x + p.y * p.y
                // Outside the ball the mouse rolls it around its rim.
                return square < 1 ? Q3Vector3D(p.x, p.y, (1 - square).squareRoot())
                                  : Q3Vector3D(p.x, p.y, 0) / square.squareRoot()
            }
            let from = onBall(fromX, fromY), to = onBall(toX, toY)
            let axis = Q3Math.cross(from, to)
            guard Q3Math.length(axis) > 1e-6 else { return }
            orbit(about: Q3Math.normalize(axis), by: q3acos(max(-1, min(1, Q3Math.dot(from, to)))))
        }
    }

    /// Turns the model about an axis of the camera's, by taking the camera around its middle the other way.
    func orbit(about axis: Q3Vector3D, by angle: Float) {
        guard let camera = view.camera, let axes else { return }
        let world = axes.right * axis.x + axes.up * axis.y + axes.back * axis.z
        let turn = Q3Matrix4x4.rotation(origin: modelSphere.center, axis: Q3Math.normalize(world), angle: -angle)
        var data = camera.data
        data.placement.cameraLocation = turn.transform(data.placement.cameraLocation)
        data.placement.pointOfInterest = turn.transform(data.placement.pointOfInterest)
        // The camera's own up, at right angles to its view, so it doesn't drift through many turns.
        data.placement.upVector = Q3Math.normalize(turn.transform(vector: axes.up))
        data.range = range(from: data.placement.cameraLocation)
        camera.data = data
    }

    /// Changes how far the model is by a factor. A camera without perspective sees it that much smaller instead.
    func truck(by factor: Float) {
        guard let camera = view.camera, let axes else { return }
        if case .orthographic = camera.projection { return zoom(by: factor) }
        var data = camera.data
        let (center, radius) = modelSphere
        let depth = Q3Math.dot(data.placement.cameraLocation - center, axes.back)
        // Close to the middle of the model, or past it, the factor still moves the camera.
        data.placement.cameraLocation += axes.back * (max(depth, radius * 0.1) * (factor - 1))
        let ahead = Q3Math.dot(data.placement.cameraLocation - center, axes.back)
        data.placement.pointOfInterest = data.placement.cameraLocation - axes.back * max(ahead, radius * 0.1)
        data.range = range(from: data.placement.cameraLocation)
        camera.data = data
    }

    /// Changes how much the camera sees by a factor.
    func zoom(by factor: Float) {
        guard let camera = view.camera else { return }
        switch camera.projection {
        case .viewAngleAspect(let fov, let aspect):
            camera.projection = .viewAngleAspect(fov: max(0.01, min(2.8, fov * factor)), aspectRatioXToY: aspect)
        case .orthographic(let left, let top, let right, let bottom):
            let center = Q3Point2D(left + right, top + bottom) / 2, half = Q3Point2D(right - left, top - bottom) / 2 * factor
            camera.projection = .orthographic(left: center.x - half.x, top: center.y + half.y,
                                              right: center.x + half.x, bottom: center.y - half.y)
        case .viewPlane(let distance, let halfWidth, let halfHeight, let centerX, let centerY):
            camera.projection = .viewPlane(viewPlane: distance, halfWidthAtViewPlane: halfWidth * factor,
                                           halfHeightAtViewPlane: halfHeight * factor, centerXOnViewPlane: centerX,
                                           centerYOnViewPlane: centerY)
        }
    }

    /// Moves the model by fractions of the picture's height, right and up.
    func dolly(x: Float, y: Float) {
        guard let camera = view.camera, let axes else { return }
        var data = camera.data
        let (center, radius) = modelSphere
        // How much of the world the picture's height shows, at the model.
        let halfHeight = 1 / max(abs(camera.viewToFrustum.r1.y), 1e-6)
        var height = 2 * halfHeight
        if case .orthographic = camera.projection {} else {
            height *= max(Q3Math.dot(data.placement.cameraLocation - center, axes.back), radius * 0.1)
        }
        let move = (axes.right * x + axes.up * y) * height
        data.placement.cameraLocation -= move
        data.placement.pointOfInterest -= move
        data.range = range(from: data.placement.cameraLocation)
        camera.data = data
    }

    // MARK: Keys

    /// `Q3ViewerHandleKeyEvent`: an arrow key, as the Macintosh's characters have them, moves the camera as the
    /// current tool does. False for other keys, and those the tool has no use for.
    @discardableResult
    public func keyDown(_ character: UInt32) -> Bool {
        guard !flags.contains(.dragMode), let arrow = Arrow(rawValue: character) else { return false }
        let x: Float, y: Float
        switch arrow {
        case .left: (x, y) = (-1, 0)
        case .right: (x, y) = (1, 0)
        case .up: (x, y) = (0, 1)
        case .down: (x, y) = (0, -1)
        }
        let button = currentButton
        if button == .buttonTruck || button == .buttonZoom, y == 0 { return false }
        changeViewpoint(Self.name(of: button), isKey: true) {
            switch button {
            case .buttonTruck: truck(by: y > 0 ? 1.1 : 1 / 1.1)
            case .buttonZoom: zoom(by: y > 0 ? 1.1 : 1 / 1.1)
            case .buttonDolly: dolly(x: x * 0.05, y: y * 0.05)
            // Right turns the front to the right, about the camera's up.
            default: orbit(about: Q3Vector3D(-y, x, 0), by: .pi / 36)
            }
        }
        try? drawContent()
        return true
    }

    private enum Arrow: UInt32 {
        case left = 28, right, up, down
    }

    // MARK: The cursor

    /// `Q3ViewerAdjustCursor`: sets the cursor for a point of the window. False when the point isn't the viewer's.
    @discardableResult
    public func adjustCursor(x: Int, y: Int) -> Bool {
        guard bounds.contains(x: x, y: y) else {
            cursor = nil
            return false
        }
        let wanted = cursor(x: x, y: y)
        if wanted != cursor {
            cursor = wanted
            toolbox.setCursor(wanted)
        }
        return true
    }

    private func cursor(x: Int, y: Int) -> Q3ViewerCursor {
        for control in [badgeRect, windowGrowRect, stripRect] where control?.contains(x: x, y: y) ?? false { return .arrow }
        guard contentRect.contains(x: x, y: y), !flags.contains(.dragMode) else { return dragsOut ? .hand : .arrow }
        switch currentButton {
        case .buttonTruck: return .truck
        case .buttonZoom: return .zoom
        case .buttonDolly: return .dolly
        default: return .orbit
        }
    }

    /// `Q3ViewerCursorChanged`: something else set the cursor, so the viewer sets its own again.
    public func cursorChanged() {
        cursor = nil
    }

    // MARK: Menus

    private func chooseCamera() {
        guard let button = rect(of: .buttonCamera) else { return }
        let sides: [(String, Q3ViewerCameraView)?] = [
            ("Home", .restore), ("Fit to View", .fit), nil,
            ("Front", .front), ("Back", .back), ("Left", .left), ("Right", .right), ("Top", .top), ("Bottom", .bottom),
        ]
        var items = sides.map { Q3ViewerMenuItem(title: $0?.0) }
        let cameras = cameras.count
        if cameras > 0 {
            items.append(Q3ViewerMenuItem(title: nil))
            items += (1...cameras).map { Q3ViewerMenuItem(title: "Camera \($0)") }
        }
        guard let chosen = toolbox.chooseItem(of: items, at: button), items.indices.contains(chosen) else { return }
        if chosen < sides.count {
            if let side = sides[chosen] { look(from: side.1) }
        } else if chosen > sides.count {
            try? look(fromCamera: chosen - sides.count)
        }
    }

    private func chooseOption() {
        guard let button = rect(of: .buttonOptions) else { return }
        var items: [Q3ViewerMenuItem] = [], actions: [(() -> Void)?] = []
        func add(_ title: String, _ isChecked: Bool, _ action: @escaping () -> Void) {
            items.append(Q3ViewerMenuItem(title: title, isChecked: isChecked))
            actions.append(action)
        }
        func addLine() {
            items.append(Q3ViewerMenuItem(title: nil))
            actions.append(nil)
        }
        for (title, type) in [("Interactive", Q3ObjectType.interactiveRenderer), ("Wireframe", .wireFrameRenderer)] {
            add(title, view.renderer?.leafType == type) { [view] in
                guard let renderer = try? Q3Renderer.new(ofType: type) else { return }
                view.renderer = renderer
                renderer.dispose()
            }
        }
        addLine()
        for (title, brightness) in [("Dim", Float(0.5)), ("Normal", 1), ("Bright", 1.5), ("Brightest", 2)] {
            add("\(title) Lights", self.brightness == brightness) { [unowned self] in self.brightness = brightness }
        }
        addLine()
        for (title, shade) in [("White", Float(1)), ("Gray", 0.5), ("Black", 0)] {
            let color = Q3ColorARGB(a: 1, r: shade, g: shade, b: shade)
            add("\(title) Background", background == color) { [unowned self] in background = color }
        }
        addLine()
        add("Remove Backfaces", removesBackfaces) { [unowned self] in removesBackfaces.toggle() }
        add("Phong Shading", usesPhongShading) { [unowned self] in usesPhongShading.toggle() }
        guard let chosen = toolbox.chooseItem(of: items, at: button), actions.indices.contains(chosen) else { return }
        actions[chosen]?()
    }
}
