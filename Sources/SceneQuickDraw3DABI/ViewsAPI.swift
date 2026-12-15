// QD3DView.h: views, their submitting loops, and the state a model is submitted with.

import CQuickDraw3D
import SceneQuickDraw3D

private func view(_ handle: TQ3ViewObject) throws(Q3Error) -> Q3View {
    try object(handle, as: Q3View.self)
}

/// A reference the caller disposes of, or nil.
private func optionalReference(_ object: Q3SharedObject?) -> OpaquePointer? {
    object.map(reference)
}

/// QuickDraw 3D's ways of computing bounds. The engine computes them one way for both.
private func checkComputeBounds(_ computeBounds: TQ3ComputeBounds) throws(Q3Error) {
    guard computeBounds == kQ3ComputeBoundsExact || computeBounds == kQ3ComputeBoundsApproximate else {
        throw .parameterOutOfRange
    }
}

/// Reads the view's state while a model is submitted: outside a submitting loop it fails without posting an
/// error, as Quesa's state functions do.
private func readState(_ handle: TQ3ViewObject, _ body: (Q3View) throws(Q3Error) -> Void) -> TQ3Status {
    attempt(failing: kQ3Failure) { () throws(Q3Error) -> TQ3Status in
        let view = try view(handle)
        guard view.mode != .idle else { return kQ3Failure }
        try body(view)
        return kQ3Success
    }
}

/// A submitting loop's end, as the status it returns: `kQ3ViewStatusError` on failure.
private func endLoop(_ body: () throws(Q3Error) -> Q3ViewStatus) -> TQ3ViewStatus {
    attempt(failing: kQ3ViewStatusError) { () throws(Q3Error) -> TQ3ViewStatus in TQ3ViewStatus(rawValue: try body().rawValue) }
}

// MARK: - Views

@c @implementation
public func Q3View_New() -> TQ3ViewObject? {
    Q3ErrorManager.bottleneck()
    return handle(Q3View())
}

@c @implementation
public func Q3View_SetRendererByType(_ view: TQ3ViewObject, _ theType: TQ3ObjectType) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let view = try SceneQuickDraw3DABI.view(view)
        let renderer = try newRenderer(ofType: theType)
        view.renderer = renderer
        renderer.dispose()
    }
}

/// NULL takes the view's renderer away.
@c @implementation
public func Q3View_SetRenderer(_ view: TQ3ViewObject, _ renderer: TQ3RendererObject?) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let view = try SceneQuickDraw3DABI.view(view)
        guard let renderer else { return view.renderer = nil }
        view.renderer = try object(renderer, as: Q3Renderer.self)
    }
}

@c @implementation
public func Q3View_GetRenderer(_ view: TQ3ViewObject, _ renderer: UnsafeMutablePointer<TQ3RendererObject?>) -> TQ3Status {
    attempt { () throws(Q3Error) in renderer.pointee = optionalReference(try SceneQuickDraw3DABI.view(view).renderer) }
}

@c @implementation
public func Q3View_SetCamera(_ view: TQ3ViewObject, _ camera: TQ3CameraObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try SceneQuickDraw3DABI.view(view).camera = try object(camera, as: Q3Camera.self) }
}

@c @implementation
public func Q3View_GetCamera(_ view: TQ3ViewObject, _ camera: UnsafeMutablePointer<TQ3CameraObject?>) -> TQ3Status {
    attempt { () throws(Q3Error) in camera.pointee = optionalReference(try SceneQuickDraw3DABI.view(view).camera) }
}

@c @implementation
public func Q3View_SetLightGroup(_ view: TQ3ViewObject, _ lightGroup: TQ3GroupObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try SceneQuickDraw3DABI.view(view).lightGroup = try object(lightGroup, as: Q3LightGroup.self) }
}

@c @implementation
public func Q3View_GetLightGroup(_ view: TQ3ViewObject, _ lightGroup: UnsafeMutablePointer<TQ3GroupObject?>) -> TQ3Status {
    attempt { () throws(Q3Error) in lightGroup.pointee = optionalReference(try SceneQuickDraw3DABI.view(view).lightGroup) }
}

@c @implementation
public func Q3View_SetDrawContext(_ view: TQ3ViewObject, _ drawContext: TQ3DrawContextObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try SceneQuickDraw3DABI.view(view).drawContext = try object(drawContext, as: Q3DrawContext.self) }
}

@c @implementation
public func Q3View_GetDrawContext(_ view: TQ3ViewObject, _ drawContext: UnsafeMutablePointer<TQ3DrawContextObject?>) -> TQ3Status {
    attempt { () throws(Q3Error) in drawContext.pointee = optionalReference(try SceneQuickDraw3DABI.view(view).drawContext) }
}

@c @implementation
public func Q3View_SetDefaultAttributeSet(_ view: TQ3ViewObject, _ attributeSet: TQ3AttributeSet) -> TQ3Status {
    attempt { () throws(Q3Error) in
        try SceneQuickDraw3DABI.view(view).defaultAttributeSet = try object(attributeSet, as: Q3AttributeSet.self)
    }
}

@c @implementation
public func Q3View_GetDefaultAttributeSet(_ view: TQ3ViewObject, _ attributeSet: UnsafeMutablePointer<TQ3AttributeSet?>) -> TQ3Status {
    attempt { () throws(Q3Error) in attributeSet.pointee = optionalReference(try SceneQuickDraw3DABI.view(view).defaultAttributeSet) }
}

// MARK: - Rendering

@c @implementation
public func Q3View_StartRendering(_ view: TQ3ViewObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try SceneQuickDraw3DABI.view(view).startRendering() }
}

@c @implementation
public func Q3View_EndRendering(_ view: TQ3ViewObject) -> TQ3ViewStatus {
    endLoop { () throws(Q3Error) in try SceneQuickDraw3DABI.view(view).endRendering() }
}

/// The engine's renderers draw at the frame's end, so only a plug-in renderer has anything to flush. Outside a
/// submitting loop it fails without posting an error, as Quesa's does.
@c @implementation
public func Q3View_Flush(_ view: TQ3ViewObject) -> TQ3Status {
    readState(view) { (view) throws(Q3Error) in try view.flush() }
}

/// The engine's frames are drawn when rendering ends, so there's nothing to wait for. Inside a submitting loop it
/// fails without posting an error, as Quesa's does.
@c @implementation
public func Q3View_Sync(_ view: TQ3ViewObject) -> TQ3Status {
    attempt(failing: kQ3Failure) { () throws(Q3Error) -> TQ3Status in
        try SceneQuickDraw3DABI.view(view).mode == .idle ? kQ3Success : kQ3Failure
    }
}

/// QuickDraw 3D 1.5's `Q3View_Flush`, given the view's renderer.
@c @implementation
public func Q3Renderer_Flush(_ renderer: TQ3RendererObject, _ view: TQ3ViewObject) -> TQ3Status {
    Q3View_Flush(view)
}

/// QuickDraw 3D 1.5's `Q3View_Sync`, given the view's renderer.
@c @implementation
public func Q3Renderer_Sync(_ renderer: TQ3RendererObject, _ view: TQ3ViewObject) -> TQ3Status {
    Q3View_Sync(view)
}

@c @implementation
public func Q3View_IsBoundingBoxVisible(_ view: TQ3ViewObject, _ bbox: UnsafePointer<TQ3BoundingBox>) -> TQ3Boolean {
    attempt(failing: kQ3False) { () throws(Q3Error) -> TQ3Boolean in
        TQ3Boolean(try SceneQuickDraw3DABI.view(view).isBoundingBoxVisible(bbox.pointee.q3))
    }
}

// MARK: - Bounds

@c @implementation
public func Q3View_StartBoundingBox(_ view: TQ3ViewObject, _ computeBounds: TQ3ComputeBounds) -> TQ3Status {
    attempt { () throws(Q3Error) in
        try checkComputeBounds(computeBounds)
        try SceneQuickDraw3DABI.view(view).startBoundingBox()
    }
}

@c @implementation
public func Q3View_EndBoundingBox(_ view: TQ3ViewObject, _ theBounds: UnsafeMutablePointer<TQ3BoundingBox>) -> TQ3ViewStatus {
    endLoop { () throws(Q3Error) in
        guard let box = try SceneQuickDraw3DABI.view(view).endBoundingBox() else { return .cancelled }
        theBounds.pointee = TQ3BoundingBox(box)
        return .done
    }
}

@c @implementation
public func Q3View_StartBoundingSphere(_ view: TQ3ViewObject, _ computeBounds: TQ3ComputeBounds) -> TQ3Status {
    attempt { () throws(Q3Error) in
        try checkComputeBounds(computeBounds)
        try SceneQuickDraw3DABI.view(view).startBoundingSphere()
    }
}

@c @implementation
public func Q3View_EndBoundingSphere(_ view: TQ3ViewObject, _ theBounds: UnsafeMutablePointer<TQ3BoundingSphere>) -> TQ3ViewStatus {
    endLoop { () throws(Q3Error) in
        guard let sphere = try SceneQuickDraw3DABI.view(view).endBoundingSphere() else { return .cancelled }
        theBounds.pointee = TQ3BoundingSphere(sphere)
        return .done
    }
}

// MARK: - Picking

@c @implementation
public func Q3View_StartPicking(_ view: TQ3ViewObject, _ pick: TQ3PickObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try SceneQuickDraw3DABI.view(view).startPicking(try object(pick, as: Q3Pick.self)) }
}

@c @implementation
public func Q3View_EndPicking(_ view: TQ3ViewObject) -> TQ3ViewStatus {
    endLoop { () throws(Q3Error) in try SceneQuickDraw3DABI.view(view).endPicking() }
}

// MARK: - Matrix state

@c @implementation
public func Q3View_GetLocalToWorldMatrixState(_ view: TQ3ViewObject, _ matrix: UnsafeMutablePointer<TQ3Matrix4x4>) -> TQ3Status {
    readState(view) { (view) throws(Q3Error) in matrix.pointee = TQ3Matrix4x4(try view.localToWorldMatrixState()) }
}

@c @implementation
public func Q3View_GetWorldToFrustumMatrixState(_ view: TQ3ViewObject, _ matrix: UnsafeMutablePointer<TQ3Matrix4x4>) -> TQ3Status {
    readState(view) { (view) throws(Q3Error) in matrix.pointee = TQ3Matrix4x4(try view.worldToFrustumMatrixState()) }
}

@c @implementation
public func Q3View_GetFrustumToWindowMatrixState(_ view: TQ3ViewObject, _ matrix: UnsafeMutablePointer<TQ3Matrix4x4>) -> TQ3Status {
    readState(view) { (view) throws(Q3Error) in matrix.pointee = TQ3Matrix4x4(try view.frustumToWindowMatrixState()) }
}

// MARK: - Style state

@c @implementation
public func Q3View_GetBackfacingStyleState(_ view: TQ3ViewObject, _ backfacingStyle: UnsafeMutablePointer<TQ3BackfacingStyle>) -> TQ3Status {
    readState(view) { backfacingStyle.pointee = TQ3BackfacingStyle(rawValue: $0.state.backfacing.rawValue) }
}

@c @implementation
public func Q3View_GetInterpolationStyleState(_ view: TQ3ViewObject,
                                              _ interpolationType: UnsafeMutablePointer<TQ3InterpolationStyle>) -> TQ3Status {
    readState(view) { interpolationType.pointee = TQ3InterpolationStyle(rawValue: $0.state.interpolation.rawValue) }
}

@c @implementation
public func Q3View_GetFillStyleState(_ view: TQ3ViewObject, _ fillStyle: UnsafeMutablePointer<TQ3FillStyle>) -> TQ3Status {
    readState(view) { fillStyle.pointee = TQ3FillStyle(rawValue: $0.state.fill.rawValue) }
}

/// Writes the highlight attribute set with a reference the caller disposes of, or nil.
@c @implementation
public func Q3View_GetHighlightStyleState(_ view: TQ3ViewObject, _ highlightStyle: UnsafeMutablePointer<TQ3AttributeSet?>) -> TQ3Status {
    readState(view) { highlightStyle.pointee = optionalReference($0.state.highlight) }
}

@c @implementation
public func Q3View_GetSubdivisionStyleState(_ view: TQ3ViewObject,
                                            _ subdivisionStyle: UnsafeMutablePointer<TQ3SubdivisionStyleData>) -> TQ3Status {
    readState(view) { subdivisionStyle.pointee = TQ3SubdivisionStyleData($0.state.subdivision) }
}

@c @implementation
public func Q3View_GetOrientationStyleState(_ view: TQ3ViewObject,
                                            _ fontFacingDirectionStyle: UnsafeMutablePointer<TQ3OrientationStyle>) -> TQ3Status {
    readState(view) { fontFacingDirectionStyle.pointee = TQ3OrientationStyle(rawValue: $0.state.orientation.rawValue) }
}

@c @implementation
public func Q3View_GetReceiveShadowsStyleState(_ view: TQ3ViewObject, _ receiveShadows: UnsafeMutablePointer<TQ3Boolean>) -> TQ3Status {
    readState(view) { receiveShadows.pointee = TQ3Boolean($0.state.receiveShadows) }
}

@c @implementation
public func Q3View_GetPickIDStyleState(_ view: TQ3ViewObject, _ pickIDStyle: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    readState(view) { pickIDStyle.pointee = $0.state.pickID }
}

@c @implementation
public func Q3View_GetPickPartsStyleState(_ view: TQ3ViewObject, _ pickPartsStyle: UnsafeMutablePointer<TQ3PickParts>) -> TQ3Status {
    readState(view) { pickPartsStyle.pointee = $0.state.pickParts }
}

@c @implementation
public func Q3View_GetAntiAliasStyleState(_ view: TQ3ViewObject, _ antiAliasData: UnsafeMutablePointer<TQ3AntiAliasStyleData>) -> TQ3Status {
    readState(view) { antiAliasData.pointee = TQ3AntiAliasStyleData($0.state.antiAlias) }
}

// MARK: - Idle and end frame methods

/// The view's idle method returns whether to go on: `kQ3Failure` cancels the loop.
@c @implementation
public func Q3View_SetIdleMethod(_ view: TQ3ViewObject, _ idleMethod: TQ3ViewIdleMethod?, _ idleData: UnsafeRawPointer) -> TQ3Status {
    attempt { () throws(Q3Error) in
        try SceneQuickDraw3DABI.view(view).idleMethod = idleMethod.map { method in { method(view, idleData) == kQ3Success } }
    }
}

/// Called in the idle method's place. The engine's renderers don't measure their work, so both counts are 0 but
/// for a renderer that calls `Q3XView_IdleProgress` with its own.
@c @implementation
public func Q3View_SetIdleProgressMethod(_ view: TQ3ViewObject, _ idleMethod: TQ3ViewIdleProgressMethod?,
                                         _ idleData: UnsafeRawPointer) -> TQ3Status {
    attempt { () throws(Q3Error) in
        try SceneQuickDraw3DABI.view(view).idleProgressMethod = idleMethod.map { method in
            { current, completed in method(view, idleData, current, completed) == kQ3Success }
        }
    }
}

/// Called as `Q3View_EndRendering` finishes a frame: the engine's renderers draw a frame before it returns.
@c @implementation
public func Q3View_SetEndFrameMethod(_ view: TQ3ViewObject, _ endFrame: TQ3ViewEndFrameMethod?,
                                     _ endFrameData: UnsafeMutableRawPointer) -> TQ3Status {
    attempt { () throws(Q3Error) in
        try SceneQuickDraw3DABI.view(view).endFrameMethod = endFrame.map { method in { method(view, endFrameData) } }
    }
}

/// Outside a submitting loop it fails without posting an error, as QuickDraw 3D's does.
@c @implementation
public func Q3View_Cancel(_ view: TQ3ViewObject) -> TQ3Status {
    attempt(failing: kQ3Failure) { () throws(Q3Error) -> TQ3Status in
        try SceneQuickDraw3DABI.view(view).cancel() ? kQ3Success : kQ3Failure
    }
}

/// A renderer plug-in's call into the view's idle methods.
@c @implementation
public func Q3XView_IdleProgress(_ view: TQ3ViewObject, _ current: TQ3Uns32, _ completed: TQ3Uns32) -> TQ3Status {
    attempt(failing: kQ3Failure) { () throws(Q3Error) -> TQ3Status in
        try SceneQuickDraw3DABI.view(view).callIdleMethod(current: current, completed: completed) ? kQ3Success : kQ3Failure
    }
}

/// A renderer plug-in's word that its frame is drawn: calls the view's end frame method, which the frame's end then
/// doesn't call again.
@c @implementation
public func Q3XView_EndFrame(_ view: TQ3ViewObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try SceneQuickDraw3DABI.view(view).frameEnded() }
}

// MARK: - Group culling

@c @implementation
public func Q3View_AllowAllGroupCulling(_ view: TQ3ViewObject, _ allowCulling: TQ3Boolean) -> TQ3Status {
    attempt { () throws(Q3Error) in try SceneQuickDraw3DABI.view(view).allowsGroupCulling = allowCulling != kQ3False }
}

// MARK: - Attribute state

/// A new attribute set the caller disposes of. Outside a submitting loop it's NULL, and the call succeeds, as
/// Quesa's does.
@c @implementation
public func Q3View_GetAttributeSetState(_ view: TQ3ViewObject, _ attributeSet: UnsafeMutablePointer<TQ3AttributeSet?>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        attributeSet.pointee = try SceneQuickDraw3DABI.view(view).attributeSetState().map(handle)
    }
}

/// The C data `Q3View_GetAttributeState` points to, one buffer a view, kept until the view's next call and freed
/// after the view is.
private final class AttributeStateBuffer {
    weak var view: Q3View?
    /// Room for the largest attribute, a surface tangent.
    let data = UnsafeMutableRawPointer.allocate(byteCount: 32, alignment: 16)
    init(view: Q3View) { self.view = view }
    deinit { data.deallocate() }
}

nonisolated(unsafe) private var attributeStateBuffers: [ObjectIdentifier: AttributeStateBuffer] = [:]

private func attributeStateBuffer(for view: Q3View) -> UnsafeMutableRawPointer {
    attributeStateBuffers = attributeStateBuffers.filter { $0.value.view != nil }
    if let buffer = attributeStateBuffers[ObjectIdentifier(view)] { return buffer.data }
    let buffer = AttributeStateBuffer(view: view)
    attributeStateBuffers[ObjectIdentifier(view)] = buffer
    return buffer.data
}

/// Writes, through `data`, a pointer to the view's current value of the attribute, as QuickDraw 3D's
/// documentation and Quesa have it, or NULL when the view has none of that type. The value stays until the
/// view's next call. A surface shader's is the shader's handle, without a reference for the caller.
@c @implementation
public func Q3View_GetAttributeState(_ view: TQ3ViewObject, _ attributeType: TQ3AttributeType, _ data: UnsafeMutableRawPointer) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let view = try SceneQuickDraw3DABI.view(view)
        data.storeBytes(of: nil, as: UnsafeRawPointer?.self)
        guard let type = Q3AttributeType(qd3d: attributeType), let set = view.attributeSetState() else { return }
        defer { set.dispose() }
        guard let value = set[type] else { return }
        let buffer = attributeStateBuffer(for: view)
        if case .surfaceShader(let shader) = value {
            buffer.storeBytes(of: OpaquePointer(Unmanaged.passUnretained(shader).toOpaque()), as: OpaquePointer.self)
        } else {
            store(value, in: buffer)
        }
        data.storeBytes(of: UnsafeRawPointer(buffer), as: UnsafeRawPointer?.self)
    }
}
