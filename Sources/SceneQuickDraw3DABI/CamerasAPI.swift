// QD3DCamera.h: orthographic, view plane and view angle aspect cameras.

import CQuickDraw3D
import SceneQuickDraw3D

// MARK: - Conversions

extension Q3CameraData {
    init(_ data: TQ3CameraData) {
        self.init(placement: Q3CameraPlacement(cameraLocation: data.placement.cameraLocation.q3,
                                               pointOfInterest: data.placement.pointOfInterest.q3,
                                               upVector: data.placement.upVector.q3),
                  range: Q3CameraRange(hither: data.range.hither, yon: data.range.yon),
                  viewPort: Q3CameraViewPort(data.viewPort))
    }
}

extension TQ3CameraData {
    init(_ data: Q3CameraData) {
        self.init(placement: TQ3CameraPlacement(data.placement), range: TQ3CameraRange(hither: data.range.hither, yon: data.range.yon),
                  viewPort: TQ3CameraViewPort(data.viewPort))
    }
}

extension TQ3CameraPlacement {
    init(_ placement: Q3CameraPlacement) {
        self.init(cameraLocation: TQ3Point3D(placement.cameraLocation), pointOfInterest: TQ3Point3D(placement.pointOfInterest),
                  upVector: TQ3Vector3D(placement.upVector))
    }

    var q3: Q3CameraPlacement {
        Q3CameraPlacement(cameraLocation: cameraLocation.q3, pointOfInterest: pointOfInterest.q3, upVector: upVector.q3)
    }
}

extension Q3CameraViewPort {
    init(_ viewPort: TQ3CameraViewPort) {
        self.init(origin: viewPort.origin.q3, width: viewPort.width, height: viewPort.height)
    }
}

extension TQ3CameraViewPort {
    init(_ viewPort: Q3CameraViewPort) {
        self.init(origin: TQ3Point2D(viewPort.origin), width: viewPort.width, height: viewPort.height)
    }
}

// MARK: - Cameras

private func camera(_ handle: TQ3CameraObject) throws(Q3Error) -> Q3Camera {
    try object(handle, as: Q3Camera.self)
}

private func newCamera(_ data: TQ3CameraData, _ projection: Q3Camera.Projection) -> TQ3CameraObject? {
    Q3ErrorManager.bottleneck()
    return handle(Q3Camera(data: Q3CameraData(data), projection: projection))
}

/// Reads a camera's projection, after checking the camera is of the type the function takes.
private func readProjection(_ handle: TQ3CameraObject, _ type: Q3ObjectType,
                            _ read: (Q3CameraData, Q3Camera.Projection) -> Void) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let camera = try object(handle, as: Q3Camera.self, leaf: type)
        read(camera.data, camera.projection)
    }
}

/// Changes a camera's projection, after checking the camera is of the type the function takes.
private func changeProjection(_ handle: TQ3CameraObject, _ type: Q3ObjectType,
                              _ change: (Q3Camera.Projection) -> Q3Camera.Projection) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let camera = try object(handle, as: Q3Camera.self, leaf: type)
        camera.projection = change(camera.projection)
    }
}

@c @implementation
public func Q3Camera_GetType(_ camera: TQ3CameraObject) -> TQ3ObjectType {
    subtype(of: camera, below: .camera)
}

@c @implementation
public func Q3Camera_SetData(_ camera: TQ3CameraObject, _ cameraData: UnsafePointer<TQ3CameraData>) -> TQ3Status {
    attempt { () throws(Q3Error) in try SceneQuickDraw3DABI.camera(camera).data = Q3CameraData(cameraData.pointee) }
}

@c @implementation
public func Q3Camera_GetData(_ camera: TQ3CameraObject, _ cameraData: UnsafeMutablePointer<TQ3CameraData>) -> TQ3Status {
    attempt { () throws(Q3Error) in cameraData.pointee = TQ3CameraData(try SceneQuickDraw3DABI.camera(camera).data) }
}

@c @implementation
public func Q3Camera_SetPlacement(_ camera: TQ3CameraObject, _ placement: UnsafePointer<TQ3CameraPlacement>) -> TQ3Status {
    attempt { () throws(Q3Error) in try SceneQuickDraw3DABI.camera(camera).data.placement = placement.pointee.q3 }
}

@c @implementation
public func Q3Camera_GetPlacement(_ camera: TQ3CameraObject, _ placement: UnsafeMutablePointer<TQ3CameraPlacement>) -> TQ3Status {
    attempt { () throws(Q3Error) in placement.pointee = TQ3CameraPlacement(try SceneQuickDraw3DABI.camera(camera).data.placement) }
}

@c @implementation
public func Q3Camera_SetRange(_ camera: TQ3CameraObject, _ range: UnsafePointer<TQ3CameraRange>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        try SceneQuickDraw3DABI.camera(camera).data.range = Q3CameraRange(hither: range.pointee.hither, yon: range.pointee.yon)
    }
}

@c @implementation
public func Q3Camera_GetRange(_ camera: TQ3CameraObject, _ range: UnsafeMutablePointer<TQ3CameraRange>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let value = try SceneQuickDraw3DABI.camera(camera).data.range
        range.pointee = TQ3CameraRange(hither: value.hither, yon: value.yon)
    }
}

@c @implementation
public func Q3Camera_SetViewPort(_ camera: TQ3CameraObject, _ viewPort: UnsafePointer<TQ3CameraViewPort>) -> TQ3Status {
    attempt { () throws(Q3Error) in try SceneQuickDraw3DABI.camera(camera).data.viewPort = Q3CameraViewPort(viewPort.pointee) }
}

@c @implementation
public func Q3Camera_GetViewPort(_ camera: TQ3CameraObject, _ viewPort: UnsafeMutablePointer<TQ3CameraViewPort>) -> TQ3Status {
    attempt { () throws(Q3Error) in viewPort.pointee = TQ3CameraViewPort(try SceneQuickDraw3DABI.camera(camera).data.viewPort) }
}

@c @implementation
public func Q3Camera_GetWorldToView(_ camera: TQ3CameraObject, _ worldToView: UnsafeMutablePointer<TQ3Matrix4x4>) -> TQ3Status {
    attempt { () throws(Q3Error) in worldToView.pointee = TQ3Matrix4x4(try SceneQuickDraw3DABI.camera(camera).worldToView) }
}

@c @implementation
public func Q3Camera_GetWorldToFrustum(_ camera: TQ3CameraObject,
                                       _ worldToFrustum: UnsafeMutablePointer<TQ3Matrix4x4>) -> TQ3Status {
    attempt { () throws(Q3Error) in worldToFrustum.pointee = TQ3Matrix4x4(try SceneQuickDraw3DABI.camera(camera).worldToFrustum) }
}

@c @implementation
public func Q3Camera_GetViewToFrustum(_ camera: TQ3CameraObject,
                                      _ viewToFrustum: UnsafeMutablePointer<TQ3Matrix4x4>) -> TQ3Status {
    attempt { () throws(Q3Error) in viewToFrustum.pointee = TQ3Matrix4x4(try SceneQuickDraw3DABI.camera(camera).viewToFrustum) }
}

// MARK: - Orthographic

private func orthographic(_ data: TQ3OrthographicCameraData) -> Q3Camera.Projection {
    .orthographic(left: data.left, top: data.top, right: data.right, bottom: data.bottom)
}

/// The projection's sides, for reading or changing one.
private func sides(_ projection: Q3Camera.Projection) -> (left: Float, top: Float, right: Float, bottom: Float)? {
    guard case .orthographic(let left, let top, let right, let bottom) = projection else { return nil }
    return (left, top, right, bottom)
}

private func changeSides(_ camera: TQ3CameraObject,
                         _ change: (inout (left: Float, top: Float, right: Float, bottom: Float)) -> Void) -> TQ3Status {
    changeProjection(camera, .orthographicCamera) { projection in
        guard var value = sides(projection) else { return projection }
        change(&value)
        return .orthographic(left: value.left, top: value.top, right: value.right, bottom: value.bottom)
    }
}

private func readSides(_ camera: TQ3CameraObject, _ read: ((left: Float, top: Float, right: Float, bottom: Float)) -> Void) -> TQ3Status {
    readProjection(camera, .orthographicCamera) { _, projection in if let value = sides(projection) { read(value) } }
}

@c @implementation
public func Q3OrthographicCamera_New(_ orthographicData: UnsafePointer<TQ3OrthographicCameraData>) -> TQ3CameraObject? {
    newCamera(orthographicData.pointee.cameraData, orthographic(orthographicData.pointee))
}

@c @implementation
public func Q3OrthographicCamera_GetData(_ camera: TQ3CameraObject,
                                         _ cameraData: UnsafeMutablePointer<TQ3OrthographicCameraData>) -> TQ3Status {
    readProjection(camera, .orthographicCamera) { data, projection in
        guard let value = sides(projection) else { return }
        cameraData.pointee = TQ3OrthographicCameraData(cameraData: TQ3CameraData(data), left: value.left, top: value.top,
                                                       right: value.right, bottom: value.bottom)
    }
}

@c @implementation
public func Q3OrthographicCamera_SetData(_ camera: TQ3CameraObject,
                                         _ cameraData: UnsafePointer<TQ3OrthographicCameraData>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let object = try object(camera, as: Q3Camera.self, leaf: .orthographicCamera)
        object.data = Q3CameraData(cameraData.pointee.cameraData)
        object.projection = orthographic(cameraData.pointee)
    }
}

@c @implementation
public func Q3OrthographicCamera_SetLeft(_ camera: TQ3CameraObject, _ left: Float) -> TQ3Status {
    changeSides(camera) { $0.left = left }
}

@c @implementation
public func Q3OrthographicCamera_GetLeft(_ camera: TQ3CameraObject, _ left: UnsafeMutablePointer<Float>) -> TQ3Status {
    readSides(camera) { left.pointee = $0.left }
}

@c @implementation
public func Q3OrthographicCamera_SetTop(_ camera: TQ3CameraObject, _ top: Float) -> TQ3Status {
    changeSides(camera) { $0.top = top }
}

@c @implementation
public func Q3OrthographicCamera_GetTop(_ camera: TQ3CameraObject, _ top: UnsafeMutablePointer<Float>) -> TQ3Status {
    readSides(camera) { top.pointee = $0.top }
}

@c @implementation
public func Q3OrthographicCamera_SetRight(_ camera: TQ3CameraObject, _ right: Float) -> TQ3Status {
    changeSides(camera) { $0.right = right }
}

@c @implementation
public func Q3OrthographicCamera_GetRight(_ camera: TQ3CameraObject, _ right: UnsafeMutablePointer<Float>) -> TQ3Status {
    readSides(camera) { right.pointee = $0.right }
}

@c @implementation
public func Q3OrthographicCamera_SetBottom(_ camera: TQ3CameraObject, _ bottom: Float) -> TQ3Status {
    changeSides(camera) { $0.bottom = bottom }
}

@c @implementation
public func Q3OrthographicCamera_GetBottom(_ camera: TQ3CameraObject, _ bottom: UnsafeMutablePointer<Float>) -> TQ3Status {
    readSides(camera) { bottom.pointee = $0.bottom }
}

// MARK: - View plane

private typealias ViewPlane = (viewPlane: Float, halfWidth: Float, halfHeight: Float, centerX: Float, centerY: Float)

private func viewPlane(_ data: TQ3ViewPlaneCameraData) -> Q3Camera.Projection {
    .viewPlane(viewPlane: data.viewPlane, halfWidthAtViewPlane: data.halfWidthAtViewPlane,
               halfHeightAtViewPlane: data.halfHeightAtViewPlane, centerXOnViewPlane: data.centerXOnViewPlane,
               centerYOnViewPlane: data.centerYOnViewPlane)
}

private func plane(_ projection: Q3Camera.Projection) -> ViewPlane? {
    guard case .viewPlane(let distance, let halfWidth, let halfHeight, let centerX, let centerY) = projection else { return nil }
    return (distance, halfWidth, halfHeight, centerX, centerY)
}

private func changePlane(_ camera: TQ3CameraObject, _ change: (inout ViewPlane) -> Void) -> TQ3Status {
    changeProjection(camera, .viewPlaneCamera) { projection in
        guard var value = plane(projection) else { return projection }
        change(&value)
        return .viewPlane(viewPlane: value.viewPlane, halfWidthAtViewPlane: value.halfWidth, halfHeightAtViewPlane: value.halfHeight,
                          centerXOnViewPlane: value.centerX, centerYOnViewPlane: value.centerY)
    }
}

private func readPlane(_ camera: TQ3CameraObject, _ read: (ViewPlane) -> Void) -> TQ3Status {
    readProjection(camera, .viewPlaneCamera) { _, projection in if let value = plane(projection) { read(value) } }
}

@c @implementation
public func Q3ViewPlaneCamera_New(_ cameraData: UnsafePointer<TQ3ViewPlaneCameraData>) -> TQ3CameraObject? {
    newCamera(cameraData.pointee.cameraData, viewPlane(cameraData.pointee))
}

@c @implementation
public func Q3ViewPlaneCamera_GetData(_ camera: TQ3CameraObject,
                                      _ cameraData: UnsafeMutablePointer<TQ3ViewPlaneCameraData>) -> TQ3Status {
    readProjection(camera, .viewPlaneCamera) { data, projection in
        guard let value = plane(projection) else { return }
        cameraData.pointee = TQ3ViewPlaneCameraData(cameraData: TQ3CameraData(data), viewPlane: value.viewPlane,
                                                    halfWidthAtViewPlane: value.halfWidth, halfHeightAtViewPlane: value.halfHeight,
                                                    centerXOnViewPlane: value.centerX, centerYOnViewPlane: value.centerY)
    }
}

@c @implementation
public func Q3ViewPlaneCamera_SetData(_ camera: TQ3CameraObject,
                                      _ cameraData: UnsafePointer<TQ3ViewPlaneCameraData>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let object = try object(camera, as: Q3Camera.self, leaf: .viewPlaneCamera)
        object.data = Q3CameraData(cameraData.pointee.cameraData)
        object.projection = viewPlane(cameraData.pointee)
    }
}

@c @implementation
public func Q3ViewPlaneCamera_SetViewPlane(_ camera: TQ3CameraObject, _ viewPlane: Float) -> TQ3Status {
    changePlane(camera) { $0.viewPlane = viewPlane }
}

@c @implementation
public func Q3ViewPlaneCamera_GetViewPlane(_ camera: TQ3CameraObject, _ viewPlane: UnsafeMutablePointer<Float>) -> TQ3Status {
    readPlane(camera) { viewPlane.pointee = $0.viewPlane }
}

@c @implementation
public func Q3ViewPlaneCamera_SetHalfWidth(_ camera: TQ3CameraObject, _ halfWidthAtViewPlane: Float) -> TQ3Status {
    changePlane(camera) { $0.halfWidth = halfWidthAtViewPlane }
}

@c @implementation
public func Q3ViewPlaneCamera_GetHalfWidth(_ camera: TQ3CameraObject,
                                           _ halfWidthAtViewPlane: UnsafeMutablePointer<Float>) -> TQ3Status {
    readPlane(camera) { halfWidthAtViewPlane.pointee = $0.halfWidth }
}

@c @implementation
public func Q3ViewPlaneCamera_SetHalfHeight(_ camera: TQ3CameraObject, _ halfHeightAtViewPlane: Float) -> TQ3Status {
    changePlane(camera) { $0.halfHeight = halfHeightAtViewPlane }
}

@c @implementation
public func Q3ViewPlaneCamera_GetHalfHeight(_ camera: TQ3CameraObject,
                                            _ halfHeightAtViewPlane: UnsafeMutablePointer<Float>) -> TQ3Status {
    readPlane(camera) { halfHeightAtViewPlane.pointee = $0.halfHeight }
}

@c @implementation
public func Q3ViewPlaneCamera_SetCenterX(_ camera: TQ3CameraObject, _ centerXOnViewPlane: Float) -> TQ3Status {
    changePlane(camera) { $0.centerX = centerXOnViewPlane }
}

@c @implementation
public func Q3ViewPlaneCamera_GetCenterX(_ camera: TQ3CameraObject,
                                         _ centerXOnViewPlane: UnsafeMutablePointer<Float>) -> TQ3Status {
    readPlane(camera) { centerXOnViewPlane.pointee = $0.centerX }
}

@c @implementation
public func Q3ViewPlaneCamera_SetCenterY(_ camera: TQ3CameraObject, _ centerYOnViewPlane: Float) -> TQ3Status {
    changePlane(camera) { $0.centerY = centerYOnViewPlane }
}

@c @implementation
public func Q3ViewPlaneCamera_GetCenterY(_ camera: TQ3CameraObject,
                                         _ centerYOnViewPlane: UnsafeMutablePointer<Float>) -> TQ3Status {
    readPlane(camera) { centerYOnViewPlane.pointee = $0.centerY }
}

// MARK: - View angle aspect

private func angleAspect(_ projection: Q3Camera.Projection) -> (fov: Float, aspect: Float)? {
    guard case .viewAngleAspect(let fov, let aspect) = projection else { return nil }
    return (fov, aspect)
}

private func changeAngleAspect(_ camera: TQ3CameraObject, _ change: (inout (fov: Float, aspect: Float)) -> Void) -> TQ3Status {
    changeProjection(camera, .viewAngleAspectCamera) { projection in
        guard var value = angleAspect(projection) else { return projection }
        change(&value)
        return .viewAngleAspect(fov: value.fov, aspectRatioXToY: value.aspect)
    }
}

@c @implementation
public func Q3ViewAngleAspectCamera_New(_ cameraData: UnsafePointer<TQ3ViewAngleAspectCameraData>) -> TQ3CameraObject? {
    newCamera(cameraData.pointee.cameraData,
              .viewAngleAspect(fov: cameraData.pointee.fov, aspectRatioXToY: cameraData.pointee.aspectRatioXToY))
}

@c @implementation
public func Q3ViewAngleAspectCamera_SetData(_ camera: TQ3CameraObject,
                                            _ cameraData: UnsafePointer<TQ3ViewAngleAspectCameraData>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let object = try object(camera, as: Q3Camera.self, leaf: .viewAngleAspectCamera)
        object.data = Q3CameraData(cameraData.pointee.cameraData)
        object.projection = .viewAngleAspect(fov: cameraData.pointee.fov, aspectRatioXToY: cameraData.pointee.aspectRatioXToY)
    }
}

@c @implementation
public func Q3ViewAngleAspectCamera_GetData(_ camera: TQ3CameraObject,
                                            _ cameraData: UnsafeMutablePointer<TQ3ViewAngleAspectCameraData>) -> TQ3Status {
    readProjection(camera, .viewAngleAspectCamera) { data, projection in
        guard let value = angleAspect(projection) else { return }
        cameraData.pointee = TQ3ViewAngleAspectCameraData(cameraData: TQ3CameraData(data), fov: value.fov,
                                                          aspectRatioXToY: value.aspect)
    }
}

@c @implementation
public func Q3ViewAngleAspectCamera_SetFOV(_ camera: TQ3CameraObject, _ fov: Float) -> TQ3Status {
    changeAngleAspect(camera) { $0.fov = fov }
}

@c @implementation
public func Q3ViewAngleAspectCamera_GetFOV(_ camera: TQ3CameraObject, _ fov: UnsafeMutablePointer<Float>) -> TQ3Status {
    readProjection(camera, .viewAngleAspectCamera) { _, projection in if let value = angleAspect(projection) { fov.pointee = value.fov } }
}

@c @implementation
public func Q3ViewAngleAspectCamera_SetAspectRatio(_ camera: TQ3CameraObject, _ aspectRatioXToY: Float) -> TQ3Status {
    changeAngleAspect(camera) { $0.aspect = aspectRatioXToY }
}

@c @implementation
public func Q3ViewAngleAspectCamera_GetAspectRatio(_ camera: TQ3CameraObject,
                                                   _ aspectRatioXToY: UnsafeMutablePointer<Float>) -> TQ3Status {
    readProjection(camera, .viewAngleAspectCamera) { _, projection in
        if let value = angleAspect(projection) { aspectRatioXToY.pointee = value.aspect }
    }
}
