// QuickDraw 3D's other math: polar and spherical points, ratios and affine combinations, rotations from one vector to
// another, quaternion interpolation and bounding spheres, following Quesa's E3Math.cpp.
// Copyright (c) 1999-2021, Quesa Developers. All rights reserved.
// Licensed under the BSD 3-Clause License; see LICENSE-Quesa.

import SceneCore

/// `TQ3PolarPoint`: a distance from the origin and an angle from the x axis, counter-clockwise.
public struct Q3PolarPoint: Hashable, Sendable {
    public var r: Float, theta: Float

    public init(r: Float, theta: Float) {
        self.r = r
        self.theta = theta
    }
}

/// `TQ3SphericalPoint`: a distance from the origin, an angle about the z axis from the x axis, and an angle from the
/// z axis.
public struct Q3SphericalPoint: Hashable, Sendable {
    public var rho: Float, theta: Float, phi: Float

    public init(rho: Float, theta: Float, phi: Float) {
        self.rho = rho
        self.theta = theta
        self.phi = phi
    }
}

@inline(__always) private func q3acos(_ x: Float) -> Float { Float(Elementary.acos(Double(x))) }
@inline(__always) private func q3atan2(_ y: Float, _ x: Float) -> Float { Float(Elementary.atan2(Double(y), Double(x))) }

/// The vector with a 1 where `v` has its smallest component, as Quesa picks one to turn about a parallel vector.
private func smallestAxis(of v: Q3Vector3D) -> Q3Vector3D {
    var small = 0
    for i in 1..<3 where abs(v[i]) < abs(v[small]) { small = i }
    var axis = Q3Vector3D.zero
    axis[small] = 1
    return axis
}

extension Q3Math {

    /// `Q3Vector2D_Cross`: the z of the cross product of two vectors in the xy plane.
    public static func cross(_ a: Q3Point2D, _ b: Q3Point2D) -> Float {
        a.x * b.y - a.y * b.x
    }

    /// `Q3Vector2D_Normalize`: divides by the length plus `kQ3MinFloat`.
    public static func normalize(_ v: Q3Point2D) -> Q3Point2D {
        v * (1 / ((v.x * v.x + v.y * v.y).squareRoot() + q3MinFloat))
    }

    /// `Q3Point2D_ToPolar`: theta from 0 up to 2π, and both 0 at the origin.
    public static func polar(_ p: Q3Point2D) -> Q3PolarPoint {
        guard p.x != 0 || p.y != 0 else { return Q3PolarPoint(r: 0, theta: 0) }
        var theta = q3atan2(p.y, p.x)
        if theta < 0 { theta += 2 * .pi }
        return Q3PolarPoint(r: (p.x * p.x + p.y * p.y).squareRoot(), theta: theta)
    }

    /// `Q3PolarPoint_ToPoint2D`.
    public static func point(_ p: Q3PolarPoint) -> Q3Point2D {
        Q3Point2D(p.r * q3cos(p.theta), p.r * q3sin(p.theta))
    }

    /// `Q3Point3D_ToSpherical`: theta from 0 up to 2π. On the z axis theta is 0, and phi is 0 above the origin and π
    /// below it; Quesa gives π/2 below it, which doesn't convert back.
    public static func spherical(_ p: Q3Point3D) -> Q3SphericalPoint {
        guard p.x != 0 || p.y != 0 else {
            return p.z >= 0 ? Q3SphericalPoint(rho: p.z, theta: 0, phi: 0) : Q3SphericalPoint(rho: -p.z, theta: 0, phi: .pi)
        }
        let rho = length(p)
        var theta = q3atan2(p.y, p.x)
        if theta < 0 { theta += 2 * .pi }
        return Q3SphericalPoint(rho: rho, theta: theta, phi: q3acos(p.z / rho))
    }

    /// `Q3SphericalPoint_ToPoint3D`.
    public static func point(_ s: Q3SphericalPoint) -> Q3Point3D {
        let rhoSinPhi = s.rho * q3sin(s.phi)
        return Q3Point3D(rhoSinPhi * q3cos(s.theta), rhoSinPhi * q3sin(s.theta), s.rho * q3cos(s.phi))
    }

    /// `Q3RationalPoint4D_To3D`: x, y and z over w.
    public static func point(_ p: Q3RationalPoint4D) -> Q3Point3D {
        let invW = 1 / p.w
        return Q3Point3D(p.x * invW, p.y * invW, p.z * invW)
    }

    /// `Q3RationalPoint3D_To2D`: x and y over w.
    public static func point(_ p: Q3RationalPoint3D) -> Q3Point2D {
        let invW = 1 / p.z
        return Q3Point2D(p.x * invW, p.y * invW)
    }

    /// `Q3Point3D_RRatio` and its kin: the point dividing the segment from `p1` to `p2` in the ratio `r1` to `r2`.
    public static func rRatio<V: SIMD>(_ p1: V, _ p2: V, _ r1: Float, _ r2: Float) -> V where V.Scalar == Float {
        let fraction = r2 / (r1 + r2)
        return p1 + fraction * (p2 - p1)
    }

    /// `Q3Point3D_AffineComb` and its kin: the weighted mean of points.
    public static func affineCombination<V: SIMD>(_ points: some Sequence<V>, weights: some Sequence<Float>) -> V
    where V.Scalar == Float {
        var sum = V.zero, total: Float = 0
        for (point, weight) in zip(points, weights) {
            sum += point * weight
            total += weight
        }
        return sum / total
    }
}

extension Q3Matrix3x3 {

    /// `Q3Vector2D_Transform`: the upper 2×2 only.
    public func transform(vector v: Q3Point2D) -> Q3Point2D {
        Q3Point2D(v.x * self[0, 0] + v.y * self[1, 0], v.x * self[0, 1] + v.y * self[1, 1])
    }

    /// `Q3Matrix3x3_Adjoint`: the transposed cofactors, which a singular matrix has too.
    public var adjugate: Q3Matrix3x3 {
        let a = self
        var b = Q3Matrix3x3.identity
        b[0, 0] = a[1, 1] * a[2, 2] - a[2, 1] * a[1, 2]
        b[1, 0] = -(a[1, 0] * a[2, 2] - a[2, 0] * a[1, 2])
        b[2, 0] = a[1, 0] * a[2, 1] - a[2, 0] * a[1, 1]
        b[0, 1] = -(a[0, 1] * a[2, 2] - a[2, 1] * a[0, 2])
        b[1, 1] = a[0, 0] * a[2, 2] - a[2, 0] * a[0, 2]
        b[2, 1] = -(a[0, 0] * a[2, 1] - a[2, 0] * a[0, 1])
        b[0, 2] = a[0, 1] * a[1, 2] - a[1, 1] * a[0, 2]
        b[1, 2] = -(a[0, 0] * a[1, 2] - a[1, 0] * a[0, 2])
        b[2, 2] = a[0, 0] * a[1, 1] - a[1, 0] * a[0, 1]
        return b
    }
}

extension Q3Matrix4x4 {

    /// `Q3Matrix4x4_SetRotateVectorToVector`: the rotation about the origin that turns `v1` into `v2`, both of unit
    /// length. Parallel vectors turn about an axis at right angles to `v1`.
    public static func rotation(from v1: Q3Vector3D, to v2: Q3Vector3D) -> Q3Matrix4x4 {
        var w = Q3Math.cross(v1, v2)
        let tolerance = 10 * Float.ulpOfOne
        if Q3Math.dot(w, w) < tolerance * tolerance {
            w = Q3Math.cross(v1, smallestAxis(of: v1))
        }
        w = Q3Math.normalize(w)
        let v = Q3Math.cross(w, v1), vPrime = Q3Math.cross(w, v2)
        // Into the basis (v1, v, w) and out of it into (v2, v′, w).
        let a = Q3Matrix3x3(rows: [SIMD3(v1.x, v.x, w.x), SIMD3(v1.y, v.y, w.y), SIMD3(v1.z, v.z, w.z)])
        let b = Q3Matrix3x3(rows: [v2, vPrime, w])
        let m = a * b
        return Q3Matrix4x4(SIMD4(m.rows[0], 0), SIMD4(m.rows[1], 0), SIMD4(m.rows[2], 0), SIMD4(0, 0, 0, 1))
    }
}

extension Q3Quaternion {

    /// `Q3Quaternion_SetRotateVectorToVector`: the rotation that turns `v1` into `v2`, both of unit length.
    public init(from v1: Q3Vector3D, to v2: Q3Vector3D) {
        let cosAngle = Q3Math.dot(v1, v2)
        let axis = Q3Math.cross(v1, v2)
        let tolerance = 10 * Float.ulpOfOne
        if Q3Math.dot(axis, axis) >= tolerance * tolerance && 1 + cosAngle > .ulpOfOne {
            let cosHalfAngle = ((1 + cosAngle) * 0.5).squareRoot()
            let factor = 1 / (2 * cosHalfAngle)
            self.init(w: cosHalfAngle, x: axis.x * factor, y: axis.y * factor, z: axis.z * factor)
        } else if cosAngle < 0 {
            // Opposite: half a turn about an axis at right angles to v1.
            let axis = Q3Math.cross(v1, smallestAxis(of: v1))
            let factor = 1 / Q3Math.length(axis)
            self.init(w: 0, x: axis.x * factor, y: axis.y * factor, z: axis.z * factor)
        } else {
            self = .identity
        }
    }

    /// `Q3Quaternion_IsIdentity`: whether x, y and z are within `FLT_EPSILON` of 0.
    public var isIdentity: Bool {
        abs(x) <= .ulpOfOne && abs(y) <= .ulpOfOne && abs(z) <= .ulpOfOne
    }

    /// `Q3Quaternion_MatchReflection`: this quaternion, negated if it points away from `other`.
    public func matchingReflection(of other: Q3Quaternion) -> Q3Quaternion {
        dot(other) > 0 ? self : Q3Quaternion(w: -w, x: -x, y: -y, z: -z)
    }

    /// `Q3Quaternion_InterpolateFast`: the normalized straight-line blend.
    public func interpolatedFast(to other: Q3Quaternion, _ t: Float) -> Q3Quaternion {
        let t1 = 1 - t
        return Q3Quaternion(w: w * t1 + other.w * t, x: x * t1 + other.x * t, y: y * t1 + other.y * t,
                            z: z * t1 + other.z * t).normalized
    }

    /// `Q3Quaternion_InterpolateLinear`: spherical linear interpolation the short way round, or the normalized
    /// straight-line blend when the two are close.
    public func interpolatedLinear(to other: Q3Quaternion, _ t: Float) -> Q3Quaternion {
        var cosom = dot(other)
        var to = other
        if cosom < 0 {
            cosom = -cosom
            to = Q3Quaternion(w: -other.w, x: -other.x, y: -other.y, z: -other.z)
        }
        if 1 - cosom > 0.01 {
            let omega = q3acos(cosom), sinom = q3sin(omega)
            let scale0 = q3sin((1 - t) * omega) / sinom, scale1 = q3sin(t * omega) / sinom
            return Q3Quaternion(w: scale0 * w + scale1 * to.w, x: scale0 * x + scale1 * to.x,
                                y: scale0 * y + scale1 * to.y, z: scale0 * z + scale1 * to.z)
        }
        let scale0 = 1 - t, scale1 = t
        let blend = Q3Quaternion(w: scale0 * w + scale1 * to.w, x: scale0 * x + scale1 * to.x,
                                 y: scale0 * y + scale1 * to.y, z: scale0 * z + scale1 * to.z)
        let factor = 1 / blend.dot(blend).squareRoot()
        return Q3Quaternion(w: blend.w * factor, x: blend.x * factor, y: blend.y * factor, z: blend.z * factor)
    }
}

extension Q3BoundingSphere {

    /// `Q3BoundingSphere_SetFromPoints3D`: centred on the points' bounding box, out to the farthest of them.
    public init<C: Collection>(points: C) where C.Element == Q3Point3D {
        guard let first = points.first else {
            self = .empty
            return
        }
        guard points.count > 1 else {
            self.init(origin: first, radius: 0)
            return
        }
        let box = Q3BoundingBox(points: points)
        let origin = Q3Math.rRatio(box.min, box.max, 0.5, 0.5)
        var radiusSquared: Float = 0
        for point in points {
            let d = point - origin
            radiusSquared = max(radiusSquared, Q3Math.dot(d, d))
        }
        self.init(origin: origin, radius: radiusSquared.squareRoot())
    }

    /// `Q3BoundingSphere_UnionPoint3D`: grows to take in the point, moving its centre toward it.
    public mutating func formUnion(_ p: Q3Point3D) {
        guard !isEmpty else {
            self = Q3BoundingSphere(origin: p, radius: 0)
            return
        }
        let d = p - origin
        let distance = Q3Math.length(d)
        guard distance > radius else { return }
        let far = origin - d * (radius / distance)
        origin = (far + p) / 2
        radius = Q3Math.length(far - p) / 2
    }

    /// `Q3BoundingSphere_Union`: the sphere around both.
    public mutating func formUnion(_ other: Q3BoundingSphere) {
        guard !other.isEmpty else { return }
        guard !isEmpty else {
            self = other
            return
        }
        let distance = Q3Math.length(other.origin - origin)
        if distance > .ulpOfOne {
            let finalRadius = max(radius, other.radius, (distance + radius + other.radius) / 2)
            origin = Q3Math.rRatio(origin, other.origin, (finalRadius - other.radius) / distance,
                                   (distance - (finalRadius - other.radius)) / distance)
            radius = finalRadius
        } else {
            radius = max(radius, other.radius)
        }
    }
}
