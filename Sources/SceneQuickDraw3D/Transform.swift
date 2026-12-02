// QuickDraw 3D's transforms, following Quesa's E3Transform.cpp and Apple's "Transform Objects".
// Copyright (c) 1999-2021, Quesa Developers. All rights reserved.
// Licensed under the BSD 3-Clause License; see LICENSE-Quesa.

/// `TQ3TransformObject`. Submitting one concatenates its matrix before the current one: transforms submitted
/// later apply to vertices first, so a group's own transforms apply after its children's.
public final class Q3Transform: Q3Shape {

    public enum Value: Hashable, Sendable {
        case matrix(Q3Matrix4x4)
        case scale(Q3Vector3D)
        case translate(Q3Vector3D)
        /// `TQ3RotateTransformData`: radians about an axis.
        case rotate(axis: Q3Axis, radians: Float)
        /// `TQ3RotateAboutPointTransformData`.
        case rotateAboutPoint(axis: Q3Axis, radians: Float, about: Q3Point3D)
        /// `TQ3RotateAboutAxisTransformData`.
        case rotateAboutAxis(origin: Q3Point3D, orientation: Q3Vector3D, radians: Float)
        case quaternion(Q3Quaternion)
        /// Sets the current matrix to the identity.
        case reset
    }

    public var value: Value { didSet { edited() } }

    public init(_ value: Value) {
        self.value = value
    }

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .shape, .transform] }

    override public var leafType: Q3ObjectType {
        switch value {
        case .matrix: .matrixTransform
        case .scale: .scaleTransform
        case .translate: .translateTransform
        case .rotate: .rotateTransform
        case .rotateAboutPoint: .rotateAboutPointTransform
        case .rotateAboutAxis: .rotateAboutAxisTransform
        case .quaternion: .quaternionTransform
        case .reset: .resetTransform
        }
    }

    override public func isType(_ type: Q3ObjectType) -> Bool { super.isType(type) || type == leafType }

    /// `Q3Transform_GetMatrix`.
    public var matrix: Q3Matrix4x4 {
        switch value {
        case .matrix(let m): return m
        case .scale(let v): return .scale(v)
        case .translate(let v): return .translation(v)
        case .rotate(let axis, let radians): return .rotation(axis, angle: radians)
        case .rotateAboutPoint(let axis, let radians, let about):
            var m = Q3Matrix4x4.rotation(axis, angle: radians)
            m.setRotationOrigin(about)
            return m
        case .rotateAboutAxis(let origin, let orientation, let radians):
            return .rotation(origin: origin, axis: Q3Math.normalize(orientation), angle: radians)
        case .quaternion(let q): return .rotation(q)
        case .reset: return .identity
        }
    }

    override public func duplicate() throws(Q3Error) -> Q3Object {
        let copy = Q3Transform(value)
        try copyShape(to: copy)
        return copy
    }

    override public func submit(to view: Q3View) throws(Q3Error) {
        if case .reset = value {
            view.state.localToWorld = .identity
        } else {
            view.state.addLocalToWorld(matrix)
        }
    }
}
