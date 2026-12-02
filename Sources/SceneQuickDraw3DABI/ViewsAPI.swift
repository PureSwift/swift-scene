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

/// The engine's renderers draw at the frame's end, so there's nothing to flush. Outside a submitting loop it
/// fails without posting an error, as Quesa's does.
@c @implementation
public func Q3View_Flush(_ view: TQ3ViewObject) -> TQ3Status {
    readState(view) { _ in }
}

/// The engine's frames are drawn when rendering ends, so there's nothing to wait for. Inside a submitting loop it
/// fails without posting an error, as Quesa's does.
@c @implementation
public func Q3View_Sync(_ view: TQ3ViewObject) -> TQ3Status {
    attempt(failing: kQ3Failure) { () throws(Q3Error) -> TQ3Status in
        try SceneQuickDraw3DABI.view(view).mode == .idle ? kQ3Success : kQ3Failure
    }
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
        theBounds.pointee = TQ3BoundingBox(try SceneQuickDraw3DABI.view(view).endBoundingBox())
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
        theBounds.pointee = TQ3BoundingSphere(try SceneQuickDraw3DABI.view(view).endBoundingSphere())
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
