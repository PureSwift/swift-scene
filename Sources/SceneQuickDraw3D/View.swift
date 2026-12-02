// QuickDraw 3D's views and their submit loop, following Quesa's E3View.cpp and Apple's "View Objects".
// Copyright (c) 1999-2021, Quesa Developers. All rights reserved.
// Licensed under the BSD 3-Clause License; see LICENSE-Quesa.

/// `TQ3ViewStatus`.
public enum Q3ViewStatus: UInt32, Hashable, Sendable {
    case done = 0
    /// Submit the model again: the renderer needs another pass.
    case retraverse = 1
    case error = 2
    case cancelled = 3
}

/// The view's state while a model is submitted: what transforms, styles, shaders and attribute sets set, and
/// pushes save. Quesa keeps it as a stack of items; here each push saves a copy.
public struct Q3ViewState {
    /// Local to world, for row vectors: a transform submitted later applies to vertices first.
    public var localToWorld = Q3Matrix4x4.identity
    public var attributes = Q3AttributeState()
    /// Unlit until an illumination shader is submitted, as Quesa's views start.
    public var illumination = Q3IlluminationShader.Model.null
    public var backfacing = Q3BackfacingStyle.both
    public var interpolation = Q3InterpolationStyle.vertex
    public var fill = Q3FillStyle.filled
    public var highlight: Q3AttributeSet?
    public var subdivision = Q3SubdivisionStyle.default
    public var orientation = Q3OrientationStyle.counterClockwise
    public var castShadows = true
    public var receiveShadows = true
    public var pickID: UInt32 = 0
    public var pickParts: UInt32 = 0
    public var antiAlias = Q3AntiAliasStyle.default
    public var fog = Q3FogStyle.default

    public init() {}

    /// `E3View_State_AddMatrixLocalToWorld`: the new matrix applies before the current one.
    public mutating func addLocalToWorld(_ matrix: Q3Matrix4x4) {
        localToWorld = matrix * localToWorld
    }

    public mutating func apply(_ style: Q3Style.Value) {
        switch style {
        case .backfacing(let v): backfacing = v
        case .interpolation(let v): interpolation = v
        case .fill(let v): fill = v
        case .highlight(let v): highlight = v
        case .subdivision(let v): subdivision = v
        case .orientation(let v): orientation = v
        case .castShadows(let v): castShadows = v
        case .receiveShadows(let v): receiveShadows = v
        case .pickID(let v): pickID = v
        case .pickParts(let v): pickParts = v
        case .antiAlias(let v): antiAlias = v
        case .fog(let v): fog = v
        }
    }
}

/// `TQ3ViewObject`: a camera, lights, a renderer and a draw context, and the loop that submits a model to them.
///
/// ```swift
/// try view.startRendering()
/// repeat {
///     try view.submit(model)
/// } while try view.endRendering() == .retraverse
/// ```
public final class Q3View: Q3Object {

    public enum Mode: Hashable, Sendable {
        case idle, drawing, bounds
    }

    /// `Q3View_SetCamera`: the view holds a reference to it.
    public var camera: Q3Camera? { didSet { exchange(oldValue, camera) } }
    public var lightGroup: Q3LightGroup? { didSet { exchange(oldValue, lightGroup) } }
    public var renderer: Q3Renderer? { didSet { exchange(oldValue, renderer) } }
    public var drawContext: Q3DrawContext? { didSet { exchange(oldValue, drawContext) } }
    /// `Q3View_SetDefaultAttributeSet`: the attributes every frame starts with.
    public var defaultAttributeSet: Q3AttributeSet? { didSet { exchange(oldValue, defaultAttributeSet) } }

    public private(set) var mode = Mode.idle
    /// The pass of the current frame, from 1.
    public private(set) var pass = 0
    public internal(set) var state = Q3ViewState()
    private var stack: [Q3ViewState] = []
    private var bounds = Q3BoundingBox.empty

    /// `Q3View_New`: no camera, lights, renderer or draw context.
    public override init() {
        super.init()
        // Observers don't run in a class's own initializer: the view takes the new set's one reference.
        defaultAttributeSet = Q3AttributeState.viewDefaults()
    }

    /// `Q3View_NewWithDefaults`: a view angle camera, an ambient and a directional light, and the interactive
    /// renderer, drawing into the context.
    public convenience init(defaultsFor drawContext: Q3DrawContext) {
        self.init()
        // Observers don't run in the class's initializers: the view adds its references itself and takes the
        // new camera, light group and renderer's one reference each.
        drawContext.addReference()
        self.drawContext = drawContext
        let size = drawContext.size
        camera = Q3Camera.viewDefault(aspectRatio: size.height > 0 ? Float(size.width) / Float(size.height) : 1)
        let lights = Q3LightGroup()
        for light in Q3Light.viewDefaults() {
            try? lights.add(light)
            light.dispose()
        }
        lightGroup = lights
        renderer = Q3InteractiveRenderer()
    }

    override public class var typeHierarchy: [Q3ObjectType] { [.view] }

    private func exchange(_ old: Q3SharedObject?, _ new: Q3SharedObject?) {
        guard old !== new else { return }
        new?.addReference()
        old?.dispose()
    }

    deinit {
        for object: Q3SharedObject? in [camera, lightGroup, renderer, drawContext, defaultAttributeSet] {
            object?.dispose()
        }
    }

    // MARK: Rendering

    /// `Q3View_StartRendering`: begins a frame and its first pass.
    public func startRendering() throws(Q3Error) {
        guard mode == .idle else { throw .renderingIsActive }
        guard let drawContext else { throw .drawContextNotSet }
        guard let renderer else { throw .rendererNotSet }
        guard let camera else { throw .cameraNotSet }
        try drawContext.beginFrame()
        renderer.startFrame(self, drawContext: drawContext)
        mode = .drawing
        pass = 1
        stack.removeAll()
        resetState()
        renderer.startPass(self, camera: camera, lights: lightGroup?.lights ?? [])
    }

    /// `Q3View_EndRendering`: `.retraverse` when the renderer wants the model again, after which submit it
    /// again without calling `startRendering`.
    @discardableResult
    public func endRendering() throws(Q3Error) -> Q3ViewStatus {
        guard mode == .drawing, let renderer, let drawContext else { throw .renderingNotStarted }
        stack.removeAll()
        let status = renderer.endPass(self)
        if status == .retraverse {
            pass += 1
            resetState()
            if let camera { renderer.startPass(self, camera: camera, lights: lightGroup?.lights ?? []) }
            return .retraverse
        }
        renderer.endFrame(self)
        mode = .idle
        try drawContext.endFrame()
        return status
    }

    /// The state every pass starts with: defaults, then the view's attribute set.
    private func resetState() {
        state = Q3ViewState()
        state.attributes.apply(defaultAttributeSet)
    }

    /// `Q3Object_Submit`: hands an object to the view, within a rendering or bounding loop.
    public func submit(_ object: Q3Object) throws(Q3Error) {
        guard mode != .idle else { throw .viewNotStarted }
        try object.submit(to: self)
    }

    /// `Q3Push_Submit`.
    public func push() throws(Q3Error) {
        guard mode != .idle else { throw .viewNotStarted }
        stack.append(state)
    }

    /// `Q3Pop_Submit`.
    public func pop() throws(Q3Error) {
        guard mode != .idle else { throw .viewNotStarted }
        guard let saved = stack.popLast() else { throw .stateUnavailable }
        state = saved
    }

    func submitAttributes(_ set: Q3AttributeSet) throws(Q3Error) {
        guard mode != .idle else { throw .viewNotStarted }
        state.attributes.apply(set, naturalOnly: true)
    }

    /// The context a geometry decomposes under now.
    public var decompositionContext: Q3DecompositionContext {
        var context = Q3DecompositionContext()
        context.subdivision = state.subdivision
        context.orientation = state.orientation
        context.localToWorld = state.localToWorld
        if let camera, let drawContext {
            // Pixels a world unit at the point of interest: how the screen space style measures.
            let distance = Q3Math.length(camera.data.placement.cameraLocation - camera.data.placement.pointOfInterest)
            let height = Float(drawContext.size.height)
            let scale = abs(camera.viewToFrustum[1, 1])
            context.pixelsPerUnit = distance > 0 ? height / 2 * scale / distance : 100
        }
        return context
    }

    func submitGeometry(_ geometry: Q3Geometry) throws(Q3Error) {
        switch mode {
        case .idle:
            throw .viewNotStarted
        case .drawing:
            renderer?.submitGeometry(geometry, view: self)
        case .bounds:
            bounds.formUnion(geometry.decompose(decompositionContext).bounds.transformed(by: state.localToWorld))
        }
    }

    /// Whether a box in local space is wholly outside the camera's frustum.
    func isCulled(_ box: Q3BoundingBox) -> Bool {
        guard mode == .drawing, !box.isEmpty, let camera else { return false }
        let m = state.localToWorld * camera.worldToFrustum
        var outside = [Bool](repeating: true, count: 6)
        for i in 0..<8 {
            let p = Q3RationalPoint4D(i & 1 == 0 ? box.min.x : box.max.x, i & 2 == 0 ? box.min.y : box.max.y,
                                      i & 4 == 0 ? box.min.z : box.max.z, 1)
            let c = m.transform(rational: p)
            let inside = [c.x >= -c.w, c.x <= c.w, c.y >= -c.w, c.y <= c.w, c.z <= 0, c.z >= -c.w]
            for plane in 0..<6 where inside[plane] { outside[plane] = false }
        }
        return outside.contains(true)
    }

    // MARK: Bounds

    /// `Q3View_StartBoundingBox`: submits measure the model instead of drawing it.
    public func startBoundingBox() throws(Q3Error) {
        guard mode == .idle else { throw .renderingIsActive }
        mode = .bounds
        pass = 1
        bounds = .empty
        stack.removeAll()
        resetState()
    }

    /// `Q3View_EndBoundingBox`: the model's bounds in world space.
    public func endBoundingBox() throws(Q3Error) -> Q3BoundingBox {
        guard mode == .bounds else { throw .boundsNotStarted }
        mode = .idle
        return bounds
    }

    // MARK: State queries

    /// `Q3View_GetLocalToWorldMatrixState`.
    public func localToWorldMatrixState() throws(Q3Error) -> Q3Matrix4x4 {
        guard mode != .idle else { throw .viewNotStarted }
        return state.localToWorld
    }

    /// `Q3View_GetWorldToFrustumMatrixState`.
    public func worldToFrustumMatrixState() throws(Q3Error) -> Q3Matrix4x4 {
        guard mode != .idle else { throw .viewNotStarted }
        guard let camera else { throw .cameraNotSet }
        return camera.worldToFrustum
    }

    /// `Q3View_GetFrustumToWindowMatrixState`: window y runs down.
    public func frustumToWindowMatrixState() throws(Q3Error) -> Q3Matrix4x4 {
        guard let drawContext else { throw .drawContextNotSet }
        let pane = drawContext.pane
        let width = pane.max.x - pane.min.x, height = pane.max.y - pane.min.y
        var m = Q3Matrix4x4.scale(Q3Vector3D(width / 2, -height / 2, 1))
        m[3, 0] = (pane.max.x + pane.min.x) / 2
        m[3, 1] = (pane.max.y + pane.min.y) / 2
        return m
    }
}
