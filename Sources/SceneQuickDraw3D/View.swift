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
        case idle, drawing, bounds, picking, writing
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
    /// Whether a bounds loop ends with a sphere rather than a box.
    private var measuresSphere = false
    private var pick: Q3Pick?
    private var file: Q3File?
    /// The groups being submitted while picking, outermost first, with the position of the object within each.
    private var groupPath: [(group: Q3Group, position: Int)] = []
    /// How many objects the file had when the writing loop started, for a cancelled loop to take back.
    private var writtenBefore = 0

    /// `Q3View_SetIdleMethod`: called now and then in a submitting loop, unless there's an idle progress method.
    /// It returns whether to go on: false cancels the loop.
    public var idleMethod: (() -> Bool)?
    /// `Q3View_SetIdleProgressMethod`: called in the idle method's place, with how much of the work is done, out
    /// of how much. Both are 0 when the work isn't measured.
    public var idleProgressMethod: ((_ current: UInt32, _ completed: UInt32) -> Bool)?
    /// `Q3View_SetEndFrameMethod`: called once a frame is drawn into the draw context.
    public var endFrameMethod: (() -> Void)?
    /// `Q3View_AllowAllGroupCulling`: whether display groups whose bounding box is out of view are left out of a
    /// frame. On for a new view.
    public var allowsGroupCulling = true
    /// Whether the geometry being submitted was made for the one call, as `submitImmediate` says.
    public private(set) var isImmediate = false
    /// Whether what's being submitted is out of view, and only its shadows are to be drawn.
    public private(set) var isUnseen = false
    /// Whether the frame's end has been told already, by an asynchronous renderer.
    private var toldEndFrame = false
    /// Whether the submitting loop under way has been cancelled, by `cancel()` or an idle method.
    public private(set) var isCancelled = false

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
        for object: Q3SharedObject? in [camera, lightGroup, renderer, drawContext, defaultAttributeSet, file] {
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
        if renderer.drawsItself { try drawContext.beginRegionFrame() } else { try drawContext.beginFrame() }
        mode = .drawing
        pass = 1
        isCancelled = false
        toldEndFrame = false
        stack.removeAll()
        resetState()
        do {
            try renderer.startFrame(self, drawContext: drawContext)
            try renderer.startPass(self, camera: camera, lights: lightGroup?.lights ?? [])
        } catch {
            dropFrame(renderer, drawContext)
            throw error
        }
    }

    /// Ends the loop with nothing of the frame drawn.
    private func dropFrame(_ renderer: Q3Renderer, _ drawContext: Q3DrawContext) {
        renderer.cancelFrame(self)
        mode = .idle
        if renderer.drawsItself { drawContext.cancelRegionFrame() } else { drawContext.cancelFrame() }
    }

    /// `Q3View_Flush`: has the renderer draw what's been submitted so far, if it can before the frame's end.
    public func flush() throws(Q3Error) {
        try checkSubmitting()
        if mode == .drawing { try renderer?.flushFrame(self) }
    }

    /// `Q3XView_EndFrame`: an asynchronous renderer's word that its frame is drawn, which calls the end frame
    /// method. A frame's end is told once.
    public func frameEnded() {
        guard !toldEndFrame else { return }
        toldEndFrame = true
        endFrameMethod?()
    }

    /// `Q3View_EndRendering`: `.retraverse` when the renderer wants the model again, after which submit it
    /// again without calling `startRendering`.
    @discardableResult
    public func endRendering() throws(Q3Error) -> Q3ViewStatus {
        guard mode == .drawing, let renderer, let drawContext else { throw .renderingNotStarted }
        stack.removeAll()
        if endPassCancelled() {
            dropFrame(renderer, drawContext)
            return .cancelled
        }
        let status: Q3ViewStatus
        do {
            status = try renderer.endPass(self)
            if status == .retraverse {
                pass += 1
                resetState()
                if let camera { try renderer.startPass(self, camera: camera, lights: lightGroup?.lights ?? []) }
                return .retraverse
            }
            if status == .done { try renderer.endFrame(self) }
        } catch {
            dropFrame(renderer, drawContext)
            throw error
        }
        guard status == .done else {
            dropFrame(renderer, drawContext)
            return status
        }
        mode = .idle
        if renderer.drawsItself { try drawContext.endRegionFrame() } else { try drawContext.endFrame() }
        frameEnded()
        return .done
    }

    /// The state every pass starts with: defaults, then the view's attribute set.
    private func resetState() {
        state = Q3ViewState()
        state.attributes.apply(defaultAttributeSet)
    }

    // MARK: Idling and cancelling

    /// `Q3View_Cancel`: the submitting loop under way stops. What's submitted after fails, and the loop's end
    /// returns `.cancelled`; a cancelled frame isn't drawn, and a cancelled writing loop writes nothing. False
    /// outside a submitting loop.
    @discardableResult
    public func cancel() -> Bool {
        guard mode != .idle else { return false }
        isCancelled = true
        return true
    }

    /// `Q3XView_IdleProgress`: calls the idle progress method, or the idle method when there's none. A method
    /// that returns false cancels the loop. False outside a submitting loop, or once it's cancelled.
    @discardableResult
    public func callIdleMethod(current: UInt32 = 0, completed: UInt32 = 0) -> Bool {
        guard mode != .idle, !isCancelled else { return false }
        let proceed = if let idleProgressMethod { idleProgressMethod(current, completed) } else { idleMethod?() ?? true }
        if !proceed { isCancelled = true }
        return proceed
    }

    /// At the end of each pass of a loop the idle method is called, with no progress measured. Whether the loop
    /// is cancelled.
    private func endPassCancelled() -> Bool {
        callIdleMethod()
        return isCancelled
    }

    /// Fails a submit to a loop that isn't under way, or was cancelled, with the error QuickDraw 3D posts for it.
    private func checkSubmitting() throws(Q3Error) {
        guard !isCancelled else {
            switch mode {
            case .idle: throw .viewNotStarted
            case .drawing: throw .renderingNotStarted
            case .picking: throw .pickingNotStarted
            case .bounds: throw .boundsNotStarted
            case .writing: throw .writeStateInactive
            }
        }
        guard mode != .idle else { throw .viewNotStarted }
    }

    /// `Q3Object_Submit`: hands an object to the view, within a rendering, bounding, picking or writing loop.
    /// Writing, a shared object is written to the file whole, a group with its contents.
    public func submit(_ object: Q3Object) throws(Q3Error) {
        try checkSubmitting()
        if mode == .writing {
            if let shared = object as? Q3SharedObject { file?.write(shared) }
            return
        }
        try object.submit(to: self)
    }

    /// An immediate mode submit: the object was made for this one call, and won't be submitted again.
    public func submitImmediate(_ object: Q3Object) throws(Q3Error) {
        let outer = isImmediate
        isImmediate = true
        defer { isImmediate = outer }
        try submit(object)
    }

    /// Submits a group's object at its position, which picking records as part of the path to what it hits.
    func submit(_ object: Q3Object, in group: Q3Group, at position: Int) throws(Q3Error) {
        guard mode == .picking else { return try submit(object) }
        groupPath.append((group, position))
        defer { groupPath.removeLast() }
        try submit(object)
    }

    /// Submits what's in a display group that's out of view for its shadows, if the renderer draws them. Its state is
    /// its own, as if it were left out, whether the group is inline or not.
    func submitUnseen(_ objects: () throws(Q3Error) -> Void) throws(Q3Error) {
        guard mode == .drawing, renderer?.drawsUnseenShadows == true else { return }
        let outer = isUnseen
        isUnseen = true
        defer { isUnseen = outer }
        try push()
        try objects()
        try pop()
    }

    /// `Q3Push_Submit`.
    public func push() throws(Q3Error) {
        try checkSubmitting()
        stack.append(state)
        if mode == .drawing { try renderer?.push(self) }
    }

    /// `Q3Pop_Submit`.
    public func pop() throws(Q3Error) {
        try checkSubmitting()
        guard let saved = stack.popLast() else { throw .stateUnavailable }
        state = saved
        if mode == .drawing { try renderer?.pop(self) }
    }

    func submitAttributes(_ set: Q3AttributeSet) throws(Q3Error) {
        try checkSubmitting()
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
            let pane = drawContext.pane
            let height = pane.max.y - pane.min.y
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
            try renderer?.submitGeometry(geometry, view: self)
        case .bounds:
            bounds.formUnion(geometry.decompose(decompositionContext).bounds.transformed(by: state.localToWorld))
        case .picking:
            if let pick { pickGeometry(geometry, with: pick) }
        case .writing:
            file?.write(geometry)
        }
    }

    /// Whether a box in local space is wholly outside the camera's frustum, or the renderer says it isn't visible.
    func isCulled(_ box: Q3BoundingBox) -> Bool {
        guard mode == .drawing, !box.isEmpty, let camera else { return false }
        if let isVisible = renderer?.isBoundingBoxVisible(box, view: self) { return !isVisible }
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
        isCancelled = false
        bounds = .empty
        measuresSphere = false
        stack.removeAll()
        resetState()
    }

    /// `Q3View_EndBoundingBox`: the model's bounds in world space, or nil when the loop was cancelled.
    public func endBoundingBox() throws(Q3Error) -> Q3BoundingBox? {
        guard mode == .bounds, !measuresSphere else { throw .boundsNotStarted }
        defer { mode = .idle }
        return endPassCancelled() ? nil : bounds
    }

    /// `Q3View_StartBoundingSphere`: submits measure the model, as for a box.
    public func startBoundingSphere() throws(Q3Error) {
        try startBoundingBox()
        measuresSphere = true
    }

    /// `Q3View_EndBoundingSphere`: the sphere around the model's bounding box in world space, as Quesa's loop
    /// derives it, or nil when the loop was cancelled.
    public func endBoundingSphere() throws(Q3Error) -> Q3BoundingSphere? {
        guard mode == .bounds, measuresSphere else { throw .boundsNotStarted }
        defer { mode = .idle }
        return endPassCancelled() ? nil : Q3BoundingSphere(box: bounds)
    }

    /// `Q3View_IsBoundingBoxVisible`: whether a box in local space may be inside the camera's frustum while
    /// rendering. Outside rendering, every box is.
    public func isBoundingBoxVisible(_ box: Q3BoundingBox) -> Bool {
        !isCulled(box)
    }

    // MARK: Writing

    /// `Q3View_StartWriting`: submits write objects to the file, which must be open for writing. The view holds a
    /// reference to it until the loop ends.
    public func startWriting(_ file: Q3File) throws(Q3Error) {
        guard mode == .idle else { throw .renderingIsActive }
        guard file.isWriting else { throw .fileNotOpen }
        mode = .writing
        pass = 1
        isCancelled = false
        self.file = file.addReference()
        writtenBefore = file.writtenCount
        stack.removeAll()
        resetState()
    }

    /// `Q3View_EndWriting`: writes what was submitted, and every object written to the file before, to its
    /// storage. A cancelled loop takes back what was submitted in it, and writes nothing.
    @discardableResult
    public func endWriting() throws(Q3Error) -> Q3ViewStatus {
        guard mode == .writing, let file else { throw .beginWriteNotCalled }
        defer {
            file.dispose()
            self.file = nil
            mode = .idle
        }
        if endPassCancelled() {
            file.discardWritten(from: writtenBefore)
            return .cancelled
        }
        try file.flush()
        return .done
    }

    // MARK: Picking

    /// `Q3View_StartPicking`: submits test the model against the pick instead of drawing it. Its hits add to those
    /// it has until `emptyHitList`.
    public func startPicking(_ pick: Q3Pick) throws(Q3Error) {
        guard mode == .idle else { throw .renderingIsActive }
        if !(pick is Q3WorldRayPick) {
            guard camera != nil else { throw .cameraNotSet }
            guard drawContext != nil else { throw .drawContextNotSet }
        }
        mode = .picking
        pass = 1
        isCancelled = false
        self.pick = pick
        groupPath.removeAll()
        stack.removeAll()
        resetState()
    }

    /// `Q3View_EndPicking`: sorts the pick's hits and keeps as many as it asks for. A cancelled loop's hits are
    /// left as they were found.
    @discardableResult
    public func endPicking() throws(Q3Error) -> Q3ViewStatus {
        guard mode == .picking, let pick else { throw .pickingNotStarted }
        defer {
            self.pick = nil
            groupPath.removeAll()
            mode = .idle
        }
        if endPassCancelled() { return .cancelled }
        pick.finishHitList()
        return .done
    }

    /// The ray a pick measures along, in world space: a world ray pick's own, or the one through a window point
    /// from the camera, or from the hither plane for an orthographic camera.
    private func pickRay(_ pick: Q3Pick, worldToWindow: Q3Matrix4x4?) -> Q3Ray3D? {
        if let pick = pick as? Q3WorldRayPick {
            return Q3Ray3D(origin: pick.ray.origin, direction: Q3Math.normalize(pick.ray.direction))
        }
        guard let pick = pick as? Q3WindowPointPick, let camera, let windowToWorld = worldToWindow?.inverse else { return nil }
        let near = windowToWorld.transform(Q3Point3D(pick.point.x, pick.point.y, 0))
        let far = windowToWorld.transform(Q3Point3D(pick.point.x, pick.point.y, -1))
        let direction = Q3Math.normalize(far - near)
        if case .orthographic = camera.projection { return Q3Ray3D(origin: near, direction: direction) }
        return Q3Ray3D(origin: camera.data.placement.cameraLocation, direction: direction)
    }

    private func pickGeometry(_ geometry: Q3Geometry, with pick: Q3Pick) {
        var worldToWindow: Q3Matrix4x4?
        if !(pick is Q3WorldRayPick), let camera, let frustumToWindow = try? frustumToWindowMatrixState() {
            worldToWindow = camera.worldToFrustum * frustumToWindow
        }
        let ray = pickRay(pick, worldToWindow: worldToWindow)
        let tester = Q3PickTester(pick: pick, localToWorld: state.localToWorld, worldToWindow: worldToWindow, ray: ray)

        // A mesh's faces, edges or vertices, when the pick parts style asks for them.
        let parts = Q3PickParts(rawValue: state.pickParts).intersection([.face, .edge, .vertex])
        if !parts.isEmpty, let mesh = geometry as? Q3Mesh {
            for found in tester.testMesh(mesh.data, parts: parts, context: decompositionContext) {
                let part: Q3MeshPart = switch found.part {
                case .face(let f): Q3MeshFacePart(mesh: mesh, face: f)
                case .edge(let a, let b): Q3MeshEdgePart(mesh: mesh, vertices: SIMD2(a, b))
                case .vertex(let v): Q3MeshVertexPart(mesh: mesh, vertex: v)
                }
                addHit(geometry, to: pick, ray: ray, contact: found.contact, part: part, kind: found.part.kind)
                part.dispose()
            }
            return
        }

        let decomposition = Q3PickTester.marker(geometry) == nil ? geometry.decompose(decompositionContext) : Q3Decomposition(.points)
        let result = tester.test(geometry, decomposition: decomposition)
        guard result.hit else { return }
        addHit(geometry, to: pick, ray: ray, contact: result.contact, part: nil, kind: .object)
    }

    /// Adds a hit on the geometry with what the view's state and the contact tell, as much as the pick asks for.
    private func addHit(_ geometry: Q3Geometry, to pick: Q3Pick, ray: Q3Ray3D?, contact: Q3PickTester.Contact?,
                        part: Q3ShapePart?, kind: Q3PickParts) {
        // What's always known, then what the contact tells.
        var available: Q3PickDetail = [.pickID, .object, .localToWorldMatrix, .pickPart]
        var hit = Q3Hit(validMask: [])
        hit.pickPart = kind
        if let part {
            available.insert(.shapePart)
            hit.shapePart = part
        }
        hit.pickID = state.pickID
        hit.object = geometry
        hit.localToWorld = state.localToWorld
        if let root = groupPath.first {
            available.insert(.path)
            hit.path = Q3HitPath(rootGroup: root.group, positions: groupPath.map(\.position))
        }
        if let contact, let ray {
            available.formUnion([.xyz, .distance])
            hit.xyz = contact.xyz
            hit.distance = Q3Math.length(contact.xyz - ray.origin)
            hit.sortDistance = contact.sortDistance
            if let normal = contact.normal {
                available.insert(.normal)
                hit.normal = normal
            }
            if let uv = contact.uv {
                available.insert(.uv)
                hit.uv = uv
            }
            if let barycentric = contact.barycentric {
                available.insert(.barycentric)
                hit.barycentric = barycentric
            }
            if let triangle = contact.triangle, geometry is Q3TriMesh {
                available.insert(.triMeshFace)
                hit.triMeshFace = triangle
            }
        }
        hit.validMask = pick.data.mask.intersection(available)
        if !hit.validMask.contains(.object) { hit.object = nil }
        if !hit.validMask.contains(.path) { hit.path = Q3HitPath(rootGroup: nil, positions: []) }
        if !hit.validMask.contains(.shapePart) { hit.shapePart = nil }
        if !hit.validMask.contains(.pickPart) { hit.pickPart = .object }
        pick.add(hit)
    }

    // MARK: State queries

    /// `Q3View_GetAttributeSetState`: a new set of the attributes the view has now, what's been submitted over
    /// the default set, or nil outside a submitting loop.
    public func attributeSetState() -> Q3AttributeSet? {
        guard mode != .idle else { return nil }
        let set = defaultAttributeSet?.duplicateSet() ?? Q3AttributeSet()
        let attributes = state.attributes
        set.add(.ambientCoefficient(attributes.ambientCoefficient))
        set.add(.diffuseColor(attributes.diffuseColor))
        set.add(.specularColor(attributes.specularColor))
        set.add(.specularControl(attributes.specularControl))
        set.add(.transparencyColor(attributes.transparencyColor))
        set.add(.highlightState(attributes.highlightState))
        if let shader = attributes.surfaceShader { set.add(.surfaceShader(shader)) }
        if let uv = attributes.surfaceUV { set.add(.surfaceUV(uv)) }
        if let uv = attributes.shadingUV { set.add(.shadingUV(uv)) }
        if let normal = attributes.normal { set.add(.normal(normal)) }
        if let tangent = attributes.surfaceTangent { set.add(.surfaceTangent(tangent)) }
        if let id = attributes.solidGeometryID { set.add(.solidGeometryID(id)) }
        for (type, attribute) in attributes.customAttributes { set.set(attribute, ofType: type) }
        return set
    }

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
