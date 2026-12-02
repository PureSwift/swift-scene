// QD3DTransform.h: transforms, retained and immediate.

import CQuickDraw3D
import SceneQuickDraw3D

private func newTransform(_ value: () throws(Q3Error) -> Q3Transform.Value) -> TQ3TransformObject? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3TransformObject? in handle(Q3Transform(try value())) }
}

private func submitTransform(_ view: TQ3ViewObject, _ value: () throws(Q3Error) -> Q3Transform.Value) -> TQ3Status {
    submit(to: view) { () throws(Q3Error) in Q3Transform(try value()) }
}

/// Reads a transform's value, after checking the transform is of the type the function takes.
private func getTransform(_ transform: TQ3TransformObject, _ type: Q3ObjectType,
                          _ read: (Q3Transform.Value) -> Void) -> TQ3Status {
    attempt { () throws(Q3Error) in read(try object(transform, as: Q3Transform.self, leaf: type).value) }
}

/// Changes a transform's value, after checking the transform is of the type the function takes.
private func setTransform(_ transform: TQ3TransformObject, _ type: Q3ObjectType,
                          _ change: (Q3Transform.Value) throws(Q3Error) -> Q3Transform.Value) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let object = try object(transform, as: Q3Transform.self, leaf: type)
        object.value = try change(object.value)
    }
}

@c @implementation
public func Q3Transform_GetType(_ transform: TQ3TransformObject) -> TQ3ObjectType {
    subtype(of: transform, below: .transform)
}

@c @implementation
public func Q3Transform_GetMatrix(_ transform: TQ3TransformObject,
                                  _ matrix: UnsafeMutablePointer<TQ3Matrix4x4>) -> UnsafeMutablePointer<TQ3Matrix4x4> {
    _ = attempt { () throws(Q3Error) in
        matrix.pointee = TQ3Matrix4x4(try object(transform, as: Q3Transform.self).matrix)
    }
    return matrix
}

@c @implementation
public func Q3Transform_Submit(_ transform: TQ3TransformObject, _ view: TQ3ViewObject) -> TQ3Status {
    Q3Object_Submit(transform, view)
}

// MARK: - Matrix

@c @implementation
public func Q3MatrixTransform_New(_ matrix: UnsafePointer<TQ3Matrix4x4>) -> TQ3TransformObject? {
    newTransform { .matrix(matrix.pointee.q3) }
}

@c @implementation
public func Q3MatrixTransform_Submit(_ matrix: UnsafePointer<TQ3Matrix4x4>, _ view: TQ3ViewObject) -> TQ3Status {
    submitTransform(view) { .matrix(matrix.pointee.q3) }
}

@c @implementation
public func Q3MatrixTransform_Set(_ transform: TQ3TransformObject, _ matrix: UnsafePointer<TQ3Matrix4x4>) -> TQ3Status {
    setTransform(transform, .matrixTransform) { _ in .matrix(matrix.pointee.q3) }
}

@c @implementation
public func Q3MatrixTransform_Get(_ transform: TQ3TransformObject, _ matrix: UnsafeMutablePointer<TQ3Matrix4x4>) -> TQ3Status {
    getTransform(transform, .matrixTransform) { if case .matrix(let m) = $0 { matrix.pointee = TQ3Matrix4x4(m) } }
}

// MARK: - Rotate

@c @implementation
public func Q3RotateTransform_New(_ data: UnsafePointer<TQ3RotateTransformData>) -> TQ3TransformObject? {
    newTransform { () throws(Q3Error) in .rotate(axis: try enumValue(data.pointee.axis.rawValue), radians: data.pointee.radians) }
}

@c @implementation
public func Q3RotateTransform_Submit(_ data: UnsafePointer<TQ3RotateTransformData>, _ view: TQ3ViewObject) -> TQ3Status {
    submitTransform(view) { () throws(Q3Error) in
        .rotate(axis: try enumValue(data.pointee.axis.rawValue), radians: data.pointee.radians)
    }
}

@c @implementation
public func Q3RotateTransform_SetData(_ transform: TQ3TransformObject, _ data: UnsafePointer<TQ3RotateTransformData>) -> TQ3Status {
    setTransform(transform, .rotateTransform) { _ throws(Q3Error) in
        .rotate(axis: try enumValue(data.pointee.axis.rawValue), radians: data.pointee.radians)
    }
}

@c @implementation
public func Q3RotateTransform_GetData(_ transform: TQ3TransformObject, _ data: UnsafeMutablePointer<TQ3RotateTransformData>) -> TQ3Status {
    getTransform(transform, .rotateTransform) {
        if case .rotate(let axis, let radians) = $0 {
            data.pointee = TQ3RotateTransformData(axis: TQ3Axis(rawValue: axis.rawValue), radians: radians)
        }
    }
}

@c @implementation
public func Q3RotateTransform_SetAxis(_ transform: TQ3TransformObject, _ axis: TQ3Axis) -> TQ3Status {
    setTransform(transform, .rotateTransform) { value throws(Q3Error) in
        guard case .rotate(_, let radians) = value else { return value }
        return .rotate(axis: try enumValue(axis.rawValue), radians: radians)
    }
}

@c @implementation
public func Q3RotateTransform_SetAngle(_ transform: TQ3TransformObject, _ radians: Float) -> TQ3Status {
    setTransform(transform, .rotateTransform) { value in
        guard case .rotate(let axis, _) = value else { return value }
        return .rotate(axis: axis, radians: radians)
    }
}

@c @implementation
public func Q3RotateTransform_GetAxis(_ renderable: TQ3TransformObject, _ axis: UnsafeMutablePointer<TQ3Axis>) -> TQ3Status {
    getTransform(renderable, .rotateTransform) { if case .rotate(let a, _) = $0 { axis.pointee = TQ3Axis(rawValue: a.rawValue) } }
}

@c @implementation
public func Q3RotateTransform_GetAngle(_ transform: TQ3TransformObject, _ radians: UnsafeMutablePointer<Float>) -> TQ3Status {
    getTransform(transform, .rotateTransform) { if case .rotate(_, let r) = $0 { radians.pointee = r } }
}

// MARK: - Rotate about a point

private func rotateAboutPoint(_ data: TQ3RotateAboutPointTransformData) throws(Q3Error) -> Q3Transform.Value {
    .rotateAboutPoint(axis: try enumValue(data.axis.rawValue), radians: data.radians, about: data.about.q3)
}

/// The value's parts, for changing one of them.
private func aboutPoint(_ value: Q3Transform.Value) -> TQ3RotateAboutPointTransformData? {
    guard case .rotateAboutPoint(let axis, let radians, let about) = value else { return nil }
    return TQ3RotateAboutPointTransformData(axis: TQ3Axis(rawValue: axis.rawValue), radians: radians, about: TQ3Point3D(about))
}

private func changeAboutPoint(_ transform: TQ3TransformObject,
                              _ change: (inout TQ3RotateAboutPointTransformData) -> Void) -> TQ3Status {
    setTransform(transform, .rotateAboutPointTransform) { value throws(Q3Error) in
        guard var data = aboutPoint(value) else { return value }
        change(&data)
        return try rotateAboutPoint(data)
    }
}

private func readAboutPoint(_ transform: TQ3TransformObject, _ read: (TQ3RotateAboutPointTransformData) -> Void) -> TQ3Status {
    getTransform(transform, .rotateAboutPointTransform) { if let data = aboutPoint($0) { read(data) } }
}

@c @implementation
public func Q3RotateAboutPointTransform_New(_ data: UnsafePointer<TQ3RotateAboutPointTransformData>) -> TQ3TransformObject? {
    newTransform { () throws(Q3Error) in try rotateAboutPoint(data.pointee) }
}

@c @implementation
public func Q3RotateAboutPointTransform_Submit(_ data: UnsafePointer<TQ3RotateAboutPointTransformData>,
                                               _ view: TQ3ViewObject) -> TQ3Status {
    submitTransform(view) { () throws(Q3Error) in try rotateAboutPoint(data.pointee) }
}

@c @implementation
public func Q3RotateAboutPointTransform_SetData(_ transform: TQ3TransformObject,
                                                _ data: UnsafePointer<TQ3RotateAboutPointTransformData>) -> TQ3Status {
    changeAboutPoint(transform) { $0 = data.pointee }
}

@c @implementation
public func Q3RotateAboutPointTransform_GetData(_ transform: TQ3TransformObject,
                                                _ data: UnsafeMutablePointer<TQ3RotateAboutPointTransformData>) -> TQ3Status {
    readAboutPoint(transform) { data.pointee = $0 }
}

@c @implementation
public func Q3RotateAboutPointTransform_SetAxis(_ transform: TQ3TransformObject, _ axis: TQ3Axis) -> TQ3Status {
    changeAboutPoint(transform) { $0.axis = axis }
}

@c @implementation
public func Q3RotateAboutPointTransform_GetAxis(_ transform: TQ3TransformObject, _ axis: UnsafeMutablePointer<TQ3Axis>) -> TQ3Status {
    readAboutPoint(transform) { axis.pointee = $0.axis }
}

@c @implementation
public func Q3RotateAboutPointTransform_SetAngle(_ transform: TQ3TransformObject, _ radians: Float) -> TQ3Status {
    changeAboutPoint(transform) { $0.radians = radians }
}

@c @implementation
public func Q3RotateAboutPointTransform_GetAngle(_ transform: TQ3TransformObject, _ radians: UnsafeMutablePointer<Float>) -> TQ3Status {
    readAboutPoint(transform) { radians.pointee = $0.radians }
}

@c @implementation
public func Q3RotateAboutPointTransform_SetAboutPoint(_ transform: TQ3TransformObject, _ about: UnsafePointer<TQ3Point3D>) -> TQ3Status {
    changeAboutPoint(transform) { $0.about = about.pointee }
}

@c @implementation
public func Q3RotateAboutPointTransform_GetAboutPoint(_ transform: TQ3TransformObject,
                                                      _ about: UnsafeMutablePointer<TQ3Point3D>) -> TQ3Status {
    readAboutPoint(transform) { about.pointee = $0.about }
}

// MARK: - Rotate about an axis

private func rotateAboutAxis(_ data: TQ3RotateAboutAxisTransformData) -> Q3Transform.Value {
    .rotateAboutAxis(origin: data.origin.q3, orientation: data.orientation.q3, radians: data.radians)
}

private func aboutAxis(_ value: Q3Transform.Value) -> TQ3RotateAboutAxisTransformData? {
    guard case .rotateAboutAxis(let origin, let orientation, let radians) = value else { return nil }
    return TQ3RotateAboutAxisTransformData(origin: TQ3Point3D(origin), orientation: TQ3Vector3D(orientation), radians: radians)
}

private func changeAboutAxis(_ transform: TQ3TransformObject,
                             _ change: (inout TQ3RotateAboutAxisTransformData) -> Void) -> TQ3Status {
    setTransform(transform, .rotateAboutAxisTransform) { value in
        guard var data = aboutAxis(value) else { return value }
        change(&data)
        return rotateAboutAxis(data)
    }
}

private func readAboutAxis(_ transform: TQ3TransformObject, _ read: (TQ3RotateAboutAxisTransformData) -> Void) -> TQ3Status {
    getTransform(transform, .rotateAboutAxisTransform) { if let data = aboutAxis($0) { read(data) } }
}

@c @implementation
public func Q3RotateAboutAxisTransform_New(_ data: UnsafePointer<TQ3RotateAboutAxisTransformData>) -> TQ3TransformObject? {
    newTransform { rotateAboutAxis(data.pointee) }
}

@c @implementation
public func Q3RotateAboutAxisTransform_Submit(_ data: UnsafePointer<TQ3RotateAboutAxisTransformData>,
                                              _ view: TQ3ViewObject) -> TQ3Status {
    submitTransform(view) { rotateAboutAxis(data.pointee) }
}

@c @implementation
public func Q3RotateAboutAxisTransform_SetData(_ transform: TQ3TransformObject,
                                               _ data: UnsafePointer<TQ3RotateAboutAxisTransformData>) -> TQ3Status {
    changeAboutAxis(transform) { $0 = data.pointee }
}

@c @implementation
public func Q3RotateAboutAxisTransform_GetData(_ transform: TQ3TransformObject,
                                               _ data: UnsafeMutablePointer<TQ3RotateAboutAxisTransformData>) -> TQ3Status {
    readAboutAxis(transform) { data.pointee = $0 }
}

@c @implementation
public func Q3RotateAboutAxisTransform_SetOrientation(_ transform: TQ3TransformObject, _ axis: UnsafePointer<TQ3Vector3D>) -> TQ3Status {
    changeAboutAxis(transform) { $0.orientation = axis.pointee }
}

@c @implementation
public func Q3RotateAboutAxisTransform_GetOrientation(_ transform: TQ3TransformObject,
                                                      _ axis: UnsafeMutablePointer<TQ3Vector3D>) -> TQ3Status {
    readAboutAxis(transform) { axis.pointee = $0.orientation }
}

@c @implementation
public func Q3RotateAboutAxisTransform_SetAngle(_ transform: TQ3TransformObject, _ radians: Float) -> TQ3Status {
    changeAboutAxis(transform) { $0.radians = radians }
}

@c @implementation
public func Q3RotateAboutAxisTransform_GetAngle(_ transform: TQ3TransformObject, _ radians: UnsafeMutablePointer<Float>) -> TQ3Status {
    readAboutAxis(transform) { radians.pointee = $0.radians }
}

@c @implementation
public func Q3RotateAboutAxisTransform_SetOrigin(_ transform: TQ3TransformObject, _ origin: UnsafePointer<TQ3Point3D>) -> TQ3Status {
    changeAboutAxis(transform) { $0.origin = origin.pointee }
}

@c @implementation
public func Q3RotateAboutAxisTransform_GetOrigin(_ transform: TQ3TransformObject,
                                                 _ origin: UnsafeMutablePointer<TQ3Point3D>) -> TQ3Status {
    readAboutAxis(transform) { origin.pointee = $0.origin }
}

// MARK: - Scale

@c @implementation
public func Q3ScaleTransform_New(_ scale: UnsafePointer<TQ3Vector3D>) -> TQ3TransformObject? {
    newTransform { .scale(scale.pointee.q3) }
}

@c @implementation
public func Q3ScaleTransform_Submit(_ scale: UnsafePointer<TQ3Vector3D>, _ view: TQ3ViewObject) -> TQ3Status {
    submitTransform(view) { .scale(scale.pointee.q3) }
}

@c @implementation
public func Q3ScaleTransform_Set(_ transform: TQ3TransformObject, _ scale: UnsafePointer<TQ3Vector3D>) -> TQ3Status {
    setTransform(transform, .scaleTransform) { _ in .scale(scale.pointee.q3) }
}

@c @implementation
public func Q3ScaleTransform_Get(_ transform: TQ3TransformObject, _ scale: UnsafeMutablePointer<TQ3Vector3D>) -> TQ3Status {
    getTransform(transform, .scaleTransform) { if case .scale(let v) = $0 { scale.pointee = TQ3Vector3D(v) } }
}

// MARK: - Translate

@c @implementation
public func Q3TranslateTransform_New(_ translate: UnsafePointer<TQ3Vector3D>) -> TQ3TransformObject? {
    newTransform { .translate(translate.pointee.q3) }
}

@c @implementation
public func Q3TranslateTransform_Submit(_ translate: UnsafePointer<TQ3Vector3D>, _ view: TQ3ViewObject) -> TQ3Status {
    submitTransform(view) { .translate(translate.pointee.q3) }
}

@c @implementation
public func Q3TranslateTransform_Set(_ transform: TQ3TransformObject, _ translate: UnsafePointer<TQ3Vector3D>) -> TQ3Status {
    setTransform(transform, .translateTransform) { _ in .translate(translate.pointee.q3) }
}

@c @implementation
public func Q3TranslateTransform_Get(_ transform: TQ3TransformObject, _ translate: UnsafeMutablePointer<TQ3Vector3D>) -> TQ3Status {
    getTransform(transform, .translateTransform) { if case .translate(let v) = $0 { translate.pointee = TQ3Vector3D(v) } }
}

// MARK: - Quaternion

@c @implementation
public func Q3QuaternionTransform_New(_ quaternion: UnsafePointer<TQ3Quaternion>) -> TQ3TransformObject? {
    newTransform { .quaternion(quaternion.pointee.q3) }
}

@c @implementation
public func Q3QuaternionTransform_Submit(_ quaternion: UnsafePointer<TQ3Quaternion>, _ view: TQ3ViewObject) -> TQ3Status {
    submitTransform(view) { .quaternion(quaternion.pointee.q3) }
}

@c @implementation
public func Q3QuaternionTransform_Set(_ transform: TQ3TransformObject, _ quaternion: UnsafePointer<TQ3Quaternion>) -> TQ3Status {
    setTransform(transform, .quaternionTransform) { _ in .quaternion(quaternion.pointee.q3) }
}

@c @implementation
public func Q3QuaternionTransform_Get(_ transform: TQ3TransformObject, _ quaternion: UnsafeMutablePointer<TQ3Quaternion>) -> TQ3Status {
    getTransform(transform, .quaternionTransform) { if case .quaternion(let q) = $0 { quaternion.pointee = TQ3Quaternion(q) } }
}

// MARK: - Reset

@c @implementation
public func Q3ResetTransform_New() -> TQ3TransformObject? {
    newTransform { .reset }
}

@c @implementation
public func Q3ResetTransform_Submit(_ view: TQ3ViewObject) -> TQ3Status {
    submitTransform(view) { .reset }
}
