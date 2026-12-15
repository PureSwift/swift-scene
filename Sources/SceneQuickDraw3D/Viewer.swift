// Apple's 3D Viewer, following "3D Viewer" in 3D Graphics Programming With QuickDraw 3D, with its measurements and
// default view from Quesa's E3Viewer.cpp.
// Copyright (c) 1999-2021, Quesa Developers. All rights reserved.
// Licensed under the BSD 3-Clause License; see LICENSE-Quesa.

import SceneCore

/// `TQ3ViewerFlags`: what a viewer shows, and what its user can do.
public struct Q3ViewerFlags: OptionSet, Hashable, Sendable {

    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    /// A badge over the picture while the controller strip is hidden, which shows the strip when it's clicked.
    public static let showBadge = Q3ViewerFlags(rawValue: 1 << 0)
    /// The viewer's window is active. Otherwise the controls are dimmed.
    public static let active = Q3ViewerFlags(rawValue: 1 << 1)
    public static let controllerVisible = Q3ViewerFlags(rawValue: 1 << 2)
    /// A one-pixel frame within the pane.
    public static let drawFrame = Q3ViewerFlags(rawValue: 1 << 3)
    public static let draggingOff = Q3ViewerFlags(rawValue: 1 << 4)
    public static let buttonCamera = Q3ViewerFlags(rawValue: 1 << 5)
    public static let buttonTruck = Q3ViewerFlags(rawValue: 1 << 6)
    public static let buttonOrbit = Q3ViewerFlags(rawValue: 1 << 7)
    public static let buttonZoom = Q3ViewerFlags(rawValue: 1 << 8)
    public static let buttonDolly = Q3ViewerFlags(rawValue: 1 << 9)
    public static let buttonReset = Q3ViewerFlags(rawValue: 1 << 10)
    /// Metafiles are written as text.
    public static let outputTextMode = Q3ViewerFlags(rawValue: 1 << 11)
    /// The mouse only drags the model out, and clicks the badge.
    public static let dragMode = Q3ViewerFlags(rawValue: 1 << 12)
    /// A grow box in the pane's lower right corner, for the window's size.
    public static let drawGrowBox = Q3ViewerFlags(rawValue: 1 << 13)
    /// A border around the picture, which the model is dragged by.
    public static let drawDragBorder = Q3ViewerFlags(rawValue: 1 << 14)
    public static let draggingInOff = Q3ViewerFlags(rawValue: 1 << 15)
    public static let draggingOutOff = Q3ViewerFlags(rawValue: 1 << 16)
    public static let buttonOptions = Q3ViewerFlags(rawValue: 1 << 17)
    /// A grow box in the controller strip, for the viewer's size.
    public static let paneGrowBox = Q3ViewerFlags(rawValue: 1 << 18)
    /// Stands for the flags of `standard`.
    public static let `default` = Q3ViewerFlags(rawValue: 1 << 31)

    /// What `kQ3ViewerDefault` stands for.
    public static let standard: Q3ViewerFlags = [.active, .controllerVisible, .buttonCamera, .buttonTruck, .buttonOrbit,
                                                 .buttonDolly, .buttonReset, .buttonOptions, .drawDragBorder]

    /// These flags with the standard ones in `default`'s place.
    var resolved: Q3ViewerFlags { contains(.default) ? subtracting(.default).union(.standard) : self }
}

/// `TQ3ViewerCameraView`: the views `Q3Viewer.look(from:)` takes.
public enum Q3ViewerCameraView: UInt32, Hashable, Sendable {
    /// The camera's original view.
    case restore = 0
    /// All of the model, seen from where the camera sees it now.
    case fit = 1
    case front = 2
    case back = 3
    case left = 4
    case right = 5
    case top = 6
    case bottom = 7
}

/// A rectangle of whole pixels in a viewer's window, from the top left, as a `Rect` is.
public struct Q3ViewerRect: Hashable, Sendable {
    public var left: Int, top: Int, right: Int, bottom: Int

    public init(left: Int, top: Int, right: Int, bottom: Int) {
        self.left = left
        self.top = top
        self.right = right
        self.bottom = bottom
    }

    public var width: Int { max(0, right - left) }
    public var height: Int { max(0, bottom - top) }

    public func contains(x: Int, y: Int) -> Bool { x >= left && x < right && y >= top && y < bottom }

    func inset(by distance: Int) -> Q3ViewerRect {
        Q3ViewerRect(left: left + distance, top: top + distance, right: right - distance, bottom: bottom - distance)
    }
}

/// A 3D Viewer: a pane of a window that shows a metafile's model, with controls the user looks around it with.
///
/// The user's tools move the view's camera and leave the model's coordinates alone, so the view's camera is always
/// what the user sees. Methods that change what's shown don't draw it, except the ones the user's mouse and keys come
/// to; `draw` does.
public final class Q3Viewer {

    /// A camera's numbers, to keep and put back.
    struct Viewpoint: Equatable {
        var data: Q3CameraData
        var projection: Q3Camera.Projection

        init(data: Q3CameraData, projection: Q3Camera.Projection) {
            self.data = data
            self.projection = projection
        }

        init(_ camera: Q3Camera) {
            self.init(data: camera.data, projection: camera.projection)
        }

        /// Whether both look the same way at the same size, whatever the pane's shape and the clipping planes.
        func looksLike(_ other: Viewpoint) -> Bool {
            data.placement == other.data.placement
                && shaped(to: 1).projection == other.shaped(to: 1).projection
        }

        /// The same view in a pane of this aspect ratio: a view angle camera takes it, and the others see as much along
        /// the pane's shorter side as they did along their own, as a view angle camera does.
        func shaped(to aspect: Float) -> Viewpoint {
            var shaped = self
            switch projection {
            case .viewAngleAspect(let fov, _):
                shaped.projection = .viewAngleAspect(fov: fov, aspectRatioXToY: aspect)
            case .orthographic(let left, let top, let right, let bottom):
                let center = Q3Point2D(left + right, top + bottom) / 2
                let half = Self.widened(Q3Point2D(right - left, top - bottom) / 2, to: aspect)
                shaped.projection = .orthographic(left: center.x - half.x, top: center.y + half.y,
                                                  right: center.x + half.x, bottom: center.y - half.y)
            case .viewPlane(let distance, let halfWidth, let halfHeight, let centerX, let centerY):
                let half = Self.widened(Q3Point2D(halfWidth, halfHeight), to: aspect)
                shaped.projection = .viewPlane(viewPlane: distance, halfWidthAtViewPlane: half.x,
                                               halfHeightAtViewPlane: half.y, centerXOnViewPlane: centerX,
                                               centerYOnViewPlane: centerY)
            }
            return shaped
        }

        /// The smallest half size of the aspect ratio whose shorter side is this one's shorter side.
        private static func widened(_ half: Q3Point2D, to aspect: Float) -> Q3Point2D {
            let least = min(abs(half.x), abs(half.y))
            return aspect > 1 ? Q3Point2D(least * aspect, least) : Q3Point2D(least, least / aspect)
        }
    }

    /// What a viewer shows: the model, and the rest of its metafile. It holds a reference to each object, and is
    /// replaced whole, so undoing puts back what was there.
    final class Contents {
        let model: Q3Group
        /// Whether the model is the viewer's own group of a metafile's objects, which are written without it.
        let isMetafile: Bool
        var hints: [Q3ViewHints]
        let others: [Q3SharedObject]

        /// Takes the caller's reference to each.
        init(model: Q3Group, isMetafile: Bool, hints: [Q3ViewHints] = [], others: [Q3SharedObject] = []) {
            self.model = model
            self.isMetafile = isMetafile
            self.hints = hints
            self.others = others
        }

        deinit {
            model.dispose()
            for object in hints { object.dispose() }
            for object in others { object.dispose() }
        }
    }

    /// What a model's view hints set besides the camera.
    final class Surroundings {
        let lights: Q3LightGroup?
        let attributes: Q3AttributeSet?
        let background: Q3ColorARGB
        let original: Viewpoint?

        init(lights: Q3LightGroup?, attributes: Q3AttributeSet?, background: Q3ColorARGB, original: Viewpoint?) {
            lights?.addReference()
            attributes?.addReference()
            self.lights = lights
            self.attributes = attributes
            self.background = background
            self.original = original
        }

        deinit {
            lights?.dispose()
            attributes?.dispose()
        }
    }

    /// Something to take back, and what it's called.
    struct Change {
        var name: String
        var viewpoint: Viewpoint?
        /// What an edit replaced.
        var contents: (Contents, Surroundings)?
        /// Whether a key made it, so that more of the same key are one change.
        var isKey = false
    }

    // MARK: State

    /// The view the viewer draws with. It belongs to the viewer.
    public let view = Q3View()

    /// What a viewer asks of the window system it's in. By itself it has no cursors or menus, and a clipboard of the
    /// program's own.
    public var toolbox = Q3ViewerToolbox()

    /// The flags, with the standard ones in `.default`'s place.
    public var flags: Q3ViewerFlags {
        get { storedFlags }
        set {
            storedFlags = newValue.resolved
            shapeCamera()
        }
    }
    private var storedFlags: Q3ViewerFlags

    /// The viewer's pane, in its window's pixels.
    public var bounds: Q3ViewerRect { didSet { shapeCamera() } }

    /// The tool a drag in the picture uses: `.buttonTruck`, `.buttonOrbit`, `.buttonZoom` or `.buttonDolly`.
    public internal(set) var currentButton = Q3ViewerFlags.buttonOrbit

    /// Called each time the viewer has drawn itself, or a part of itself.
    public var didDraw: (() -> Void)?
    /// Called when the window's grow box is clicked: it resizes the window, and returns whether it could. The viewer
    /// then grows by as much as the window did, unless this set its bounds. Without it, the click isn't the viewer's.
    public var resizeWindow: (() -> Bool)?
    /// Called once the user has resized the viewer with the pane's grow box. Without it, the viewer draws itself.
    public var didResizePane: (() -> Void)?

    /// Draws a frame's commands for `picture()`, as `Q3PixmapDrawContext.rasterize` does.
    public var rasterize: ((RecordedCommandBuffer) throws(Q3Error) -> ImageBuffer)?

    var contents: Contents
    /// The camera as the model's view hints have it, or as the model was first shown.
    var original: Viewpoint?
    var changes: [Change] = []
    var tracking = Tracking.none
    var cursor: Q3ViewerCursor?
    /// The button whose menu is up.
    var pressedMenu: Q3ViewerFlags?
    /// The model's sphere while a tool is used, so a model of any size is only measured once.
    var trackedSphere: (center: Q3Point3D, radius: Float)?

    private var storedBackground = Q3ColorARGB(a: 1, r: 1, g: 1, b: 1)
    /// The viewer's own lights, which shine from over the camera's shoulder.
    private let headlights: Q3LightGroup
    private let directional: Q3Light
    /// Each light's brightness before `brightness` scaled it.
    private var brightnesses: [(light: Q3Light, brightness: Float)] = []

    private let showsBothSides = Q3Style(.backfacing(.both))
    private let showsFronts = Q3Style(.backfacing(.remove))
    private let phong = Q3IlluminationShader(.phong)
    private let lambert = Q3IlluminationShader(.lambert)

    /// `Q3ViewerNew`: an empty viewer, which draws once it has a draw context.
    public init(drawContext: Q3DrawContext? = nil, bounds: Q3ViewerRect, flags: Q3ViewerFlags = .default) {
        storedFlags = flags.resolved
        self.bounds = bounds
        contents = Contents(model: Q3DisplayGroup(), isMetafile: true)
        // Together they're under 1, so a white model seen straight on stands out from a white background.
        let ambient = Q3Light(.ambient, data: Q3LightData(brightness: 0.3))
        directional = Q3Light(.directional(direction: Self.headlight, castsShadows: false), data: Q3LightData(brightness: 0.55))
        headlights = Q3LightGroup()
        for light in [ambient, directional] { _ = try? headlights.add(light) }
        ambient.dispose()
        let renderer = Q3InteractiveRenderer()
        view.renderer = renderer
        renderer.dispose()
        view.lightGroup = headlights
        self.drawContext = drawContext
        restoreCamera()
    }

    deinit {
        for object: Q3SharedObject in [headlights, directional, showsBothSides, showsFronts, phong, lambert] { object.dispose() }
    }

    /// Where the viewer draws: pixels of its window, or nil, when it can't yet. It holds a reference to it.
    public var drawContext: Q3DrawContext? {
        get { view.drawContext }
        set {
            let background = background
            view.drawContext = newValue
            self.background = background
            shapeCamera()
        }
    }

    /// `Q3ViewerSetBackgroundColor`: the colour behind the model.
    public var background: Q3ColorARGB {
        get { view.drawContext?.data.clearImageColor ?? storedBackground }
        set {
            storedBackground = newValue
            view.drawContext?.data.clearImageMethod = .withColor
            view.drawContext?.data.clearImageColor = newValue
        }
    }

    // MARK: The model

    /// The model. It's empty when the viewer has none.
    public var model: Q3Group { contents.model }

    /// The view hints of the model's metafile.
    public var viewHints: [Q3ViewHints] { contents.hints }

    public var hasModel: Bool { model.count() > 0 }

    /// `Q3ViewerUseFile` and `Q3ViewerUseData`: shows the model of a metafile, as its first view hints say to. What
    /// was shown stays when it can't be read.
    public func use(_ storage: Q3Storage) throws(Q3Error) {
        show(try Self.read(storage))
        changes = []
    }

    /// `Q3ViewerUseGroup`: shows a group, which the viewer holds a reference to.
    public func use(_ group: Q3Group) {
        group.addReference()
        show(Contents(model: group, isMetafile: false))
        changes = []
    }

    func show(_ contents: Contents) {
        tracking = .none
        trackedSphere = nil
        self.contents = contents
        let hints = contents.hints.first
        if let lights = hints?.lightGroup, !lights.lights.isEmpty { useLights(lights) } else { useLights(headlights) }
        if let attributes = hints?.attributeSet {
            view.defaultAttributeSet = attributes
        } else {
            let attributes = Q3AttributeState.viewDefaults()
            view.defaultAttributeSet = attributes
            attributes.dispose()
        }
        if let hints, hints.clearImageMethod == .withColor { background = hints.clearImageColor }
        if let renderer = hints?.renderer, renderer.isInteractive, renderer.leafType != view.renderer?.leafType,
           let copy = try? renderer.duplicate() as? Q3Renderer {
            view.renderer = copy
            copy.dispose()
        }
        restoreCamera()
    }

    private static func read(_ storage: Q3Storage) throws(Q3Error) -> Contents {
        let file = Q3File()
        defer { file.dispose() }
        try file.setStorage(storage)
        try file.openRead()
        defer { try? file.close() }
        let model = Q3DisplayGroup()
        var hints: [Q3ViewHints] = [], others: [Q3SharedObject] = []
        while !file.isEndOfFile {
            let next: Q3SharedObject?
            do {
                next = try file.readObject()
            } catch {
                // It's past the object it couldn't read; the rest of the model still shows.
                guard error == .invalidMetafileObject else {
                    // The contents give up what's been read so far.
                    _ = Contents(model: model, isMetafile: true, hints: hints, others: others)
                    throw error
                }
                continue
            }
            guard let next else { break }
            if let next = next as? Q3ViewHints {
                hints.append(next)
            } else if model.accepts(next), (try? model.add(next)) != nil {
                next.dispose()
            } else {
                others.append(next)
            }
        }
        return Contents(model: model, isMetafile: true, hints: hints, others: others)
    }

    /// `Q3ViewerWriteFile`: writes the model and its view hints, with the camera in a view hints of its own when it's
    /// been moved.
    public func write(to storage: Q3Storage) throws(Q3Error) {
        let file = Q3File()
        defer { file.dispose() }
        try file.setStorage(storage)
        try file.openWrite(flags.contains(.outputTextMode) ? .text : .normal)
        do {
            try view.startWriting(file)
        } catch {
            try? file.cancel()
            throw error
        }
        do {
            for hints in contents.hints { try view.submit(hints) }
            if let camera = view.camera, let original, !Viewpoint(camera).looksLike(original) {
                let moved = Q3ViewHints(view: view)
                defer { moved.dispose() }
                try view.submit(moved)
            }
            for object in contents.others { try view.submit(object) }
            if contents.isMetafile {
                for object in model.objects { try view.submit(object) }
            } else {
                try view.submit(model)
            }
        } catch {
            view.cancel()
            _ = try? view.endWriting()
            try? file.cancel()
            throw error
        }
        do {
            try view.endWriting()
        } catch {
            try? file.cancel()
            throw error
        }
        try file.close()
    }

    /// `Q3ViewerWriteData`: the metafile `write(to:)` writes.
    public func metafile() throws(Q3Error) -> [UInt8] {
        let storage = Q3MemoryStorage()
        defer { storage.dispose() }
        try write(to: storage)
        return storage.bytes
    }

    /// `Q3ViewerGetDimension`: the size in the model's view hints, or the pane's.
    public var dimension: (width: Int, height: Int) {
        for hints in contents.hints where hints.isDimensionsValid { return (Int(hints.width), Int(hints.height)) }
        return (bounds.width, bounds.height)
    }

    /// `Q3ViewerSetDimension`: sets the size in the model's view hints, making one with the view's settings when the
    /// model has none.
    public func setDimension(width: UInt32, height: UInt32) {
        if contents.hints.isEmpty {
            let hints = Q3ViewHints(view: view)
            // Its own camera, so that moving the view's leaves it.
            if let camera = try? view.camera?.duplicate() as? Q3Camera {
                hints.camera = camera
                camera.dispose()
            }
            contents.hints = [hints]
        }
        contents.hints[0].width = width
        contents.hints[0].height = height
        contents.hints[0].isDimensionsValid = true
    }

    // MARK: Cameras

    /// The view angle cameras of the model's view hints, which `look(fromCamera:)` numbers from 1.
    public var cameras: [Q3Camera] {
        contents.hints.compactMap { hints in
            guard let camera = hints.camera, camera.leafType == .viewAngleAspectCamera else { return nil }
            return camera
        }
    }

    /// `Q3ViewerRestoreView`: puts the camera back as the model's view hints have it, or where it sees all of the
    /// model's front.
    public func restoreView() {
        changeViewpoint("Reset") { restoreCamera() }
    }

    /// `Q3ViewerSetCameraByNumber`, the first being 1.
    public func look(fromCamera number: Int) throws(Q3Error) {
        let cameras = cameras
        guard number > 0, number <= cameras.count else { throw .parameterOutOfRange }
        changeViewpoint("Camera Change") { set(Viewpoint(cameras[number - 1])) }
    }

    /// `Q3ViewerSetCameraByView`.
    public func look(from side: Q3ViewerCameraView) {
        changeViewpoint("Camera Change") {
            let up = Q3Vector3D(0, 1, 0)
            switch side {
            case .restore: restoreCamera()
            case .front: set(framing(from: Q3Vector3D(0, 0, 1), up: up))
            case .back: set(framing(from: Q3Vector3D(0, 0, -1), up: up))
            case .left: set(framing(from: Q3Vector3D(-1, 0, 0), up: up))
            case .right: set(framing(from: Q3Vector3D(1, 0, 0), up: up))
            case .top: set(framing(from: Q3Vector3D(0, 1, 0), up: Q3Vector3D(0, 0, -1)))
            case .bottom: set(framing(from: Q3Vector3D(0, -1, 0), up: Q3Vector3D(0, 0, 1)))
            case .fit:
                guard let camera = view.camera else { return restoreCamera() }
                let placement = camera.data.placement
                let back = placement.cameraLocation - placement.pointOfInterest
                set(framing(from: Q3Math.length(back) > 0 ? Q3Math.normalize(back) : Q3Vector3D(0, 0, 1),
                            up: placement.upVector))
            }
        }
    }

    func restoreCamera() {
        let camera = contents.hints.lazy.compactMap(\.camera).first
        let restored = camera.map(Viewpoint.init) ?? framing(from: Q3Vector3D(0, 0, 1), up: Q3Vector3D(0, 1, 0))
        original = restored
        set(restored)
    }

    /// Gives the view's camera a viewpoint, shaped to the picture.
    func set(_ viewpoint: Viewpoint) {
        let shaped = viewpoint.shaped(to: aspect)
        if let camera = view.camera {
            camera.data = shaped.data
            camera.projection = shaped.projection
        } else {
            let camera = Q3Camera(data: shaped.data, projection: shaped.projection)
            view.camera = camera
            camera.dispose()
        }
    }

    private func shapeCamera() {
        if let camera = view.camera { set(Viewpoint(camera)) }
    }

    private var aspect: Float {
        let content = contentRect
        return content.width > 0 && content.height > 0 ? Float(content.width) / Float(content.height) : 1
    }

    /// A view angle camera seeing all of the model from a direction, at the default angle.
    private func framing(from direction: Q3Vector3D, up: Q3Vector3D) -> Viewpoint {
        let (center, radius) = modelSphere, fov = Self.viewAngle
        let location = center + direction * (radius / q3sin(fov / 2))
        return Viewpoint(data: Q3CameraData(placement: Q3CameraPlacement(cameraLocation: location, pointOfInterest: center,
                                                                         upVector: up),
                                            range: range(from: location)),
                         projection: .viewAngleAspect(fov: fov, aspectRatioXToY: 1))
    }

    /// Clipping planes just around the model, seen from a place.
    func range(from location: Q3Point3D) -> Q3CameraRange {
        let (center, radius) = modelSphere
        let distance = Q3Math.length(center - location)
        return Q3CameraRange(hither: max(distance - radius * 1.1, radius * 0.005), yon: distance + radius * 1.1)
    }

    /// A sphere around the model, or a unit one without a model.
    var modelSphere: (center: Q3Point3D, radius: Float) {
        if let trackedSphere { return trackedSphere }
        guard let box = modelBounds, !box.isEmpty else { return (.zero, 1) }
        let radius = Q3Math.length(box.max - box.min) / 2
        return ((box.min + box.max) / 2, radius > 0 && radius.isFinite ? radius : 1)
    }

    /// The model's bounding box, or nil when the view is busy or the model fails to submit.
    public var modelBounds: Q3BoundingBox? {
        guard (try? view.startBoundingBox()) != nil else { return nil }
        if (try? view.submit(model)) == nil { view.cancel() }
        return (try? view.endBoundingBox()) ?? nil
    }

    // MARK: Lights and shading

    /// `Q3ViewerSetRendererType`.
    public func setRenderer(_ renderer: Q3Renderer) {
        view.renderer = renderer
    }

    /// `Q3ViewerSetRemoveBackfaces`: whether the backs of faces are left out. They're shown to start with.
    public var removesBackfaces = false

    /// `Q3ViewerSetPhongShading`: whether the model is lit by the Phong shader, as it is to start with, or the Lambert
    /// one, without highlights.
    public var usesPhongShading = true

    /// `Q3ViewerChangeBrightness`: what each light's own brightness is multiplied by.
    public var brightness: Float = 1 {
        didSet { scaleLights() }
    }

    private func useLights(_ lights: Q3LightGroup) {
        guard view.lightGroup !== lights else { return }
        restoreLights()
        view.lightGroup = lights
        scaleLights()
    }

    /// Puts the lights' own brightness back.
    private func restoreLights() {
        for (light, brightness) in brightnesses { light.data.brightness = brightness }
        brightnesses = []
    }

    private func scaleLights() {
        restoreLights()
        guard brightness != 1 else { return }
        brightnesses = (view.lightGroup?.lights ?? []).map { ($0, $0.data.brightness) }
        for (light, own) in brightnesses { light.data.brightness = own * brightness }
    }

    /// Turns the viewer's own directional light with the camera, so whatever faces the user is lit.
    private func turnHeadlights() {
        guard view.lightGroup === headlights, let axes else { return }
        let direction = Self.headlight
        let turned = axes.right * direction.x + axes.up * direction.y + axes.back * direction.z
        directional.kind = .directional(direction: turned, castsShadows: false)
    }

    /// The camera's right, up and back, in world space.
    var axes: (right: Q3Vector3D, up: Q3Vector3D, back: Q3Vector3D)? {
        guard let m = view.camera?.worldToView else { return nil }
        return (Q3Vector3D(m.r0.x, m.r1.x, m.r2.x), Q3Vector3D(m.r0.y, m.r1.y, m.r2.y), Q3Vector3D(m.r0.z, m.r1.z, m.r2.z))
    }

    /// Which way the viewer's light shines, as the camera sees it: right, down, and away.
    private static let headlight = Q3Vector3D(0.4, -0.5, -1)
    private static let viewAngle: Float = 35 * .pi / 180

    // MARK: Drawing

    /// `Q3ViewerDraw`: draws the picture, controller strip, border and the rest. Fails without a draw context.
    public func draw() throws(Q3Error) {
        try drawPicture()
        try drawControls()
        didDraw?()
    }

    /// `Q3ViewerDrawContent`: draws the picture, and what lies over it.
    public func drawContent() throws(Q3Error) {
        try drawPicture()
        try drawOverlays()
        didDraw?()
    }

    /// `Q3ViewerDrawControlStrip`: draws all but the picture.
    public func drawControlStrip() throws(Q3Error) {
        try drawControls()
        didDraw?()
    }

    private func drawPicture() throws(Q3Error) {
        guard let drawContext = view.drawContext else { throw .drawContextNotSet }
        let content = contentRect
        guard content.width > 0, content.height > 0 else { return }
        drawContext.data.pane = Q3Area(min: Q3Point2D(Float(content.left), Float(content.top)),
                                       max: Q3Point2D(Float(content.right), Float(content.bottom)))
        drawContext.data.paneState = true
        try render()
    }

    private func render() throws(Q3Error) {
        turnHeadlights()
        try view.startRendering()
        repeat {
            do {
                try view.submit(removesBackfaces ? showsFronts : showsBothSides)
                try view.submit(usesPhongShading ? phong : lambert)
                try view.submit(model)
            } catch {
                view.cancel()
                _ = try? view.endRendering()
                throw error
            }
        } while try view.endRendering() == .retraverse
    }

    /// `Q3ViewerGetPict`: the picture, without the border and controls, as RGBA.
    public func picture() throws(Q3Error) -> ImageBuffer {
        guard let rasterize else { throw .drawContextNotSet }
        let width = contentRect.width, height = contentRect.height
        guard width > 0, height > 0 else { throw .badDrawContext }
        let bytes = UnsafeMutableRawBufferPointer.allocate(byteCount: width * height * 4, alignment: 4)
        defer { bytes.deallocate() }
        bytes.initializeMemory(as: UInt8.self, repeating: 0)
        let context = Q3PixmapDrawContext(pixmap: Q3PixmapBuffer(bytes: bytes, width: width, height: height,
                                                                 rowBytes: width * 4, pixelType: .argb32),
                                          data: Q3DrawContextData(clearImageMethod: .withColor, clearImageColor: background))
        defer { context.dispose() }
        context.rasterize = rasterize
        let window = view.drawContext
        window?.addReference()
        view.drawContext = context
        defer {
            view.drawContext = window
            window?.dispose()
        }
        try render()
        // ARGB to RGBA.
        var pixels = [UInt8](repeating: 255, count: bytes.count)
        for at in stride(from: 0, to: bytes.count, by: 4) {
            pixels[at] = bytes[at + 1]
            pixels[at + 1] = bytes[at + 2]
            pixels[at + 2] = bytes[at + 3]
        }
        return ImageBuffer(width: width, height: height, format: .rgba8, pixels: pixels)
    }

    // MARK: Editing

    /// `Q3ViewerCopy`.
    public func copy() throws(Q3Error) {
        guard hasModel else { throw .invalidObject }
        try toolbox.putClipboard(metafile: try metafile(), picture: try? picture())
    }

    /// `Q3ViewerCut`.
    public func cut() throws(Q3Error) {
        try copy()
        edit("Cut") { show(Contents(model: Q3DisplayGroup(), isMetafile: true)) }
    }

    /// `Q3ViewerClear`.
    public func clear() {
        guard hasModel else { return }
        edit("Clear") { show(Contents(model: Q3DisplayGroup(), isMetafile: true)) }
    }

    /// `Q3ViewerPaste`: shows the clipboard's model. False when it has none.
    public func paste() throws(Q3Error) -> Bool {
        guard let metafile = try toolbox.clipboardMetafile() else { return false }
        let storage = Q3MemoryStorage(metafile)
        defer { storage.dispose() }
        let contents = try Self.read(storage)
        edit("Paste") { show(contents) }
        return true
    }

    /// `Q3ViewerGetUndoString`: what `undo` takes back, or nil when there's nothing.
    public var undoName: String? { changes.last?.name }

    /// `Q3ViewerUndo`: takes back the last move of the camera or edit. False when there's nothing to take back.
    @discardableResult
    public func undo() -> Bool {
        guard let change = changes.popLast() else { return false }
        tracking = .none
        trackedSphere = nil
        if let (contents, surroundings) = change.contents {
            self.contents = contents
            if let lights = surroundings.lights { useLights(lights) }
            view.defaultAttributeSet = surroundings.attributes
            background = surroundings.background
            original = surroundings.original
        }
        if let viewpoint = change.viewpoint { set(viewpoint) }
        return true
    }

    private var viewpoint: Viewpoint? { view.camera.map(Viewpoint.init) }

    private func edit(_ name: String, _ body: () -> Void) {
        let surroundings = Surroundings(lights: view.lightGroup, attributes: view.defaultAttributeSet,
                                        background: background, original: original)
        remember(Change(name: name, viewpoint: viewpoint, contents: (contents, surroundings)))
        body()
    }

    /// Runs the body, and remembers the viewpoint it changed.
    func changeViewpoint(_ name: String, isKey: Bool = false, _ body: () -> Void) {
        let before = viewpoint
        body()
        rememberViewpoint(before, name: name, isKey: isKey)
    }

    func rememberViewpoint(_ before: Viewpoint?, name: String, isKey: Bool = false) {
        guard let before, let viewpoint, before != viewpoint else { return }
        if isKey, let last = changes.last, last.isKey, last.name == name { return }
        remember(Change(name: name, viewpoint: before, isKey: isKey))
    }

    private func remember(_ change: Change) {
        changes.append(change)
        if changes.count > 16 { changes.removeFirst() }
    }
}
