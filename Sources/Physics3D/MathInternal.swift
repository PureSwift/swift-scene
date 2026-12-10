//
//  MathInternal.swift
//  Physics3D
//
//  Box3D's math_internal.h: its types, constants and inline functions. The
//  functions it declares are ported with the file that defines them:
//  b3ClosestPointOnTriangle and the inertia helpers with math_functions.c,
//  b3GetProxySupport and b3GetPointSupport with distance.c. Box3D declares
//  b3IntersectSegmentTriangle, b3IntersectSegmentSphere,
//  b3ComputeMassProperties, b3IsValidMassData and b3IsSweepNormalized but
//  defines none of them.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//

let B3_TWO_PI: Float = 6.283185307
let B3_PI_OVER_TWO: Float = 1.570796327
let B3_PI_OVER_FOUR: Float = 0.785398163
let B3_SQRT3: Float = 1.732050808

// todo eliminate this
let B3_BOUNDS3_EMPTY = b3AABB(
    lowerBound: b3Vec3(x: FLT_MAX, y: FLT_MAX, z: FLT_MAX),
    upperBound: b3Vec3(x: -FLT_MAX, y: -FLT_MAX, z: -FLT_MAX)
)

struct b3Matrix2: Equatable {
    var cx: b3Vec2
    var cy: b3Vec2

    @inline(__always)
    init(cx: b3Vec2 = b3Vec2(), cy: b3Vec2 = b3Vec2()) {
        self.cx = cx
        self.cy = cy
    }
}

struct b3Triangle {
    var vertices: FixedArray3<b3Vec3>
    var i1: Int32
    var i2: Int32
    var i3: Int32

    @inline(__always)
    init(vertices: FixedArray3<b3Vec3> = FixedArray3(repeating: b3Vec3()), i1: Int32 = 0, i2: Int32 = 0, i3: Int32 = 0) {
        self.vertices = vertices
        self.i1 = i1
        self.i2 = i2
        self.i3 = i3
    }
}

struct b3TrianglePoint: Equatable {
    var point: b3Vec3
    var feature: b3TriangleFeature

    @inline(__always)
    init(point: b3Vec3 = b3Vec3(), feature: b3TriangleFeature = b3_featureNone) {
        self.point = point
        self.feature = feature
    }
}

struct b3ShapeExtent: Equatable {
    var minExtent: Float
    var maxExtent: b3Vec3

    @inline(__always)
    init(minExtent: Float = 0, maxExtent: b3Vec3 = b3Vec3()) {
        self.minExtent = minExtent
        self.maxExtent = maxExtent
    }
}

// Align up to 8 byte alignment.
@inline(__always)
func b3AlignUp8(_ x: Int) -> Int {
    (x + 7) & ~7
}

// https://en.wikipedia.org/wiki/Floor_and_ceiling_functions
@inline(__always)
func b3CeilingInt(_ numerator: Int32, _ denominator: Int32) -> Int32 {
    B3_VALIDATE(denominator > 0)
    return (numerator + denominator - 1) / denominator
}

// Assumes denominator == 2^exponent
@inline(__always)
func b3CeilingPow2(_ numerator: Int32, _ denominator: Int32, _ exponent: Int32) -> Int32 {
    B3_VALIDATE(exponent > 0 && (denominator == 1 << exponent))
    return (numerator + denominator - 1) >> exponent
}

@inline(__always)
func b3Dot2(_ v1: b3Vec2, _ v2: b3Vec2) -> Float {
    v1.x * v2.x + v1.y * v2.y
}

@inline(__always)
func b3Length2(_ v: b3Vec2) -> Float {
    b3Dot2(v, v).squareRoot()
}

@inline(__always)
func b3LengthSquared2(_ v: b3Vec2) -> Float {
    b3Dot2(v, v)
}

@inline(__always)
func b3MinVec2(_ v1: b3Vec2, _ v2: b3Vec2) -> b3Vec2 {
    var v = b3Vec2()
    v.x = b3MinFloat(v1.x, v2.x)
    v.y = b3MinFloat(v1.y, v2.y)
    return v
}

@inline(__always)
func b3MaxVec2(_ v1: b3Vec2, _ v2: b3Vec2) -> b3Vec2 {
    var v = b3Vec2()
    v.x = b3MaxFloat(v1.x, v2.x)
    v.y = b3MaxFloat(v1.y, v2.y)
    return v
}

@inline(__always)
func b3Store(_ dst: UnsafeMutablePointer<Float>, _ src: b3Vec3) {
    dst[0] = src.x
    dst[1] = src.y
    dst[2] = src.z
}

@inline(__always)
func b3ClampLength(_ v: b3Vec3, _ maxLength: Float) -> b3Vec3 {
    let lengthSq = b3LengthSquared(v)
    if lengthSq <= maxLength * maxLength {
        return v
    }

    let length = lengthSq.squareRoot()
    return b3MulSV(maxLength / length, v)
}

// Assume v is a unit vector
@inline(__always)
func b3ArbitraryPerp(_ v: b3Vec3) -> b3Vec3 {
    // Suppose vector a has all equal components and is a unit vector: a = (s, s, s)
    // Then 3*s*s = 1, s = sqrt(1/3) = 0.57735. This means that at least one component
    // of a unit vector must be greater or equal to 0.57735.
    let p: b3Vec3
    if v.x < -0.5 || 0.5 < v.x {
        // x is non-zero and it should not go into the x component
        // dot([ay + bz, cx, dx], [x, y, z]) = ayx + bzx + cxy + dzx
        // for the dot product to be zero need: c = -a, d = -b
        let a: Float = 0.67
        let b: Float = -0.42
        p = b3Vec3(x: a * v.y + b * v.z, y: -a * v.x, z: -b * v.x)
    } else if v.y < -0.5 || 0.5 < v.y {
        // y is non-zero and it should not go into the y component
        // p = [ay, bx + cz, dy]
        // axy + bxy + cyz + dyz = 0
        // b = -a, d = -c
        let a: Float = 0.67
        let c: Float = -0.42
        p = b3Vec3(x: a * v.y, y: -a * v.x + c * v.z, z: -c * v.y)
    } else {
        // This would trip if the input is not a unit vector
        B3_VALIDATE(v.z < -0.5 || 0.5 < v.z)

        // z is non-zero and it should not go into the z component
        // p = [az, bz, cx + dy]
        // axz + byz + cxz + dyz = 0
        // c = -a, d = -b
        let a: Float = 0.67
        let b: Float = -0.42
        p = b3Vec3(x: a * v.z, y: b * v.z, z: -a * v.x - b * v.y)
    }

    B3_VALIDATE(b3LengthSquared(p) > 0.1)
    B3_VALIDATE(b3AbsFloat(b3Dot(p, v)) < 100.0 * FLT_EPSILON)

    return b3Normalize(p)
}

@inline(__always)
func b3QuatFromExponentialMap(_ v: b3Vec3) -> b3Quat {
    // Exponential map (Grassia)
    let threshold: Float = 0.018581361

    let angle = b3Length(v)
    if angle < threshold {
        // Taylor expansion
        var out = b3Quat()
        out.v = b3MulSV(0.5 + angle * angle / 48.0, v)
        out.s = b3Cos(0.5 * angle)

        return out
    }

    return b3MakeQuatFromAxisAngle(b3MulSV(1.0 / angle, v), angle)
}

/// Integrate rotation from angular velocity
/// @param q1 initial rotation
/// @param deltaRotation the angular displacement vector in radians (angular velocity multiplied by the time step)
/// q2 = q1 + 0.5 * omega * q1
@inline(__always)
func b3IntegrateRotation(_ q1: b3Quat, _ deltaRotation: b3Vec3) -> b3Quat {
    // https://fgiesen.wordpress.com/2012/08/24/quaternion-differentiation/
    var qd = b3Quat(v: b3MulSV(0.5, deltaRotation), s: 0.0)
    qd = b3MulQuat(qd, q1)
    var q2 = b3Quat(v: b3Add(q1.v, qd.v), s: qd.s + q1.s)
    q2 = b3NormalizeQuat(q2)
    return q2
}

// Pseudo angular velocity from a quaternion target
// w = 2 * (target - q) * conj(q)
@inline(__always)
func b3DeltaQuatToRotation(_ q: b3Quat, _ target: b3Quat) -> b3Vec3 {
    var s = q
    if b3DotQuat(q, target) < 0.0 {
        // Correct polarity
        s = b3NegateQuat(q)
    }

    let diff = b3Quat(v: b3Sub(target.v, s.v), s: target.s - s.s)
    let product = b3MulQuat(diff, b3Conjugate(s))
    return b3MulSV(2.0, product.v)
}

@inline(__always)
func b3ScalarTripleProduct(_ a: b3Vec3, _ b: b3Vec3, _ c: b3Vec3) -> Float {
    var d = b3Vec3()
    d.x = b.y * c.z - b.z * c.y
    d.y = b.z * c.x - b.x * c.z
    d.z = b.x * c.y - b.y * c.x
    return a.x * d.x + a.y * d.y + a.z * d.z
}

// Get a value by index. Avoid undefined behavior of code like (&v.x)[2].
@inline(__always)
func b3GetByIndex(_ v: b3Vec3, _ index: Int32) -> Float {
    B3_VALIDATE(0 <= index && index < 3)
    switch index {
    case 0: return v.x
    case 1: return v.y
    default: return v.z
    }
}

@inline(__always)
func b3MajorAxis(_ v: b3Vec3) -> Int32 {
    v.x < v.y ? (v.y < v.z ? 2 : 1) : (v.x < v.z ? 2 : 0)
}

@inline(__always)
func b3MinElement(_ v: b3Vec3) -> Float {
    b3MinFloat(v.x, b3MinFloat(v.y, v.z))
}

@inline(__always)
func b3MaxElement(_ v: b3Vec3) -> Float {
    b3MaxFloat(v.x, b3MaxFloat(v.y, v.z))
}

@inline(__always)
func b3MaxElementIndex(_ v: b3Vec3) -> Int32 {
    v.x < v.y ? (v.y < v.z ? 2 : 1) : (v.x < v.z ? 2 : 0)
}

@inline(__always)
func b3Add2(_ a: b3Vec2, _ b: b3Vec2) -> b3Vec2 {
    b3Vec2(x: a.x + b.x, y: a.y + b.y)
}

@inline(__always)
func b3Sub2(_ a: b3Vec2, _ b: b3Vec2) -> b3Vec2 {
    b3Vec2(x: a.x - b.x, y: a.y - b.y)
}

@inline(__always)
func b3Neg2(_ v: b3Vec2) -> b3Vec2 {
    b3Vec2(x: -v.x, y: -v.y)
}

@inline(__always)
func b3MulSV2(_ s: Float, _ v: b3Vec2) -> b3Vec2 {
    b3Vec2(x: s * v.x, y: s * v.y)
}

// a + s * b
@inline(__always)
func b3MulAdd2(_ a: b3Vec2, _ s: Float, _ b: b3Vec2) -> b3Vec2 {
    b3Vec2(x: a.x + s * b.x, y: a.y + s * b.y)
}

// a - s * b
@inline(__always)
func b3MulSub2(_ a: b3Vec2, _ s: Float, _ b: b3Vec2) -> b3Vec2 {
    b3Vec2(x: a.x - s * b.x, y: a.y - s * b.y)
}

@inline(__always)
func b3Cross2(_ a: b3Vec2, _ b: b3Vec2) -> Float {
    a.x * b.y - a.y * b.x
}

@inline(__always)
func b3DistanceSquared2(_ a: b3Vec2, _ b: b3Vec2) -> Float {
    let dx = b.x - a.x
    let dy = b.y - a.y
    return dx * dx + dy * dy
}

@inline(__always)
func b3MulMV2(_ m: b3Matrix2, _ a: b3Vec2) -> b3Vec2 {
    b3Vec2(x: m.cx.x * a.x + m.cy.x * a.y, y: m.cx.y * a.x + m.cy.y * a.y)
}

@inline(__always)
func b3MulMM2(_ m1: b3Matrix2, _ m2: b3Matrix2) -> b3Matrix2 {
    var out = b3Matrix2()
    out.cx = b3MulMV2(m1, m2.cx)
    out.cy = b3MulMV2(m1, m2.cy)
    return out
}

@inline(__always)
func b3Det2(_ m: b3Matrix2) -> Float {
    m.cx.x * m.cy.y - m.cx.y * m.cy.x
}

@inline(__always)
func b3Invert2(_ m: b3Matrix2) -> b3Matrix2 {
    let det = b3Det2(m)
    if b3AbsFloat(det) > 1000.0 * FLT_MIN {
        let invDet = 1.0 / det
        return b3Matrix2(
            cx: b3Vec2(x: invDet * m.cy.y, y: -invDet * m.cx.y),
            cy: b3Vec2(x: -invDet * m.cy.x, y: invDet * m.cx.x)
        )
    }

    return b3Matrix2(cx: b3Vec2(x: 0.0, y: 0.0), cy: b3Vec2(x: 0.0, y: 0.0))
}

// Assumes positive semi-definite
@inline(__always)
func b3Solve2(_ m: b3Matrix2, _ b: b3Vec2) -> b3Vec2 {
    let det = b3Det2(m)
    if det > 1000.0 * FLT_MIN {
        let invDet = 1.0 / det
        return b3Vec2(
            x: invDet * m.cy.y * b.x - invDet * m.cy.x * b.y,
            y: -invDet * m.cx.y * b.x + invDet * m.cx.x * b.y
        )
    }

    return b3Vec2(x: 0.0, y: 0.0)
}

// Convenience function: s * a + t * b + u * c
@inline(__always)
func b3Blend3(_ s: Float, _ a: b3Vec3, _ t: Float, _ b: b3Vec3, _ u: Float, _ c: b3Vec3) -> b3Vec3 {
    b3Vec3(
        x: s * a.x + t * b.x + u * c.x,
        y: s * a.y + t * b.y + u * c.y,
        z: s * a.z + t * b.z + u * c.z
    )
}

@inline(__always)
func b3ModifiedCross(_ a: b3Vec3, _ b: b3Vec3) -> b3Vec3 {
    var c = b3Vec3()
    c.x = a.y * b.z + a.z * b.y
    c.y = a.z * b.x + a.x * b.z
    c.z = a.x * b.y + a.y * b.x
    return c
}

@inline(__always)
func b3MakeDiagonalMatrix(_ a: Float, _ b: Float, _ c: Float) -> b3Matrix3 {
    b3Matrix3(cx: b3Vec3(x: a, y: 0.0, z: 0.0), cy: b3Vec3(x: 0.0, y: b, z: 0.0), cz: b3Vec3(x: 0.0, y: 0.0, z: c))
}

@inline(__always)
func b3NormalizePlane(_ plane: b3Plane) -> b3Plane {
    let invLength = 1.0 / b3Length(plane.normal)
    return b3Plane(normal: b3MulSV(invLength, plane.normal), offset: invLength * plane.offset)
}

@inline(__always)
func b3MakePlaneFromNormalAndPoint(_ normal: b3Vec3, _ point: b3Vec3) -> b3Plane {
    b3Plane(normal: normal, offset: b3Dot(normal, point))
}

@inline(__always)
func b3MakePlaneFromPoints(_ point1: b3Vec3, _ point2: b3Vec3, _ point3: b3Vec3) -> b3Plane {
    var plane = b3Plane()
    plane.normal = b3Cross(b3Sub(point2, point1), b3Sub(point3, point1))
    plane.normal = b3Normalize(plane.normal)
    plane.offset = b3Dot(plane.normal, point1)
    return plane
}

@inline(__always)
func b3MakeNormalFromPoints(_ point1: b3Vec3, _ point2: b3Vec3, _ point3: b3Vec3) -> b3Vec3 {
    let normal = b3Cross(b3Sub(point2, point1), b3Sub(point3, point1))
    return b3Normalize(normal)
}

// normal2 = q * normal1
// offset2 = dot(normal2, p) + offset1
@inline(__always)
func b3TransformPlane(_ transform: b3Transform, _ plane: b3Plane) -> b3Plane {
    let normal = b3RotateVector(transform.q, plane.normal)
    return b3Plane(normal: normal, offset: plane.offset + b3Dot(normal, transform.p))
}

/// Signed separation of a point from a plane
@inline(__always)
func b3PlaneSeparation(_ plane: b3Plane, _ point: b3Vec3) -> Float {
    b3Dot(plane.normal, point) - plane.offset
}

// Negative if p is below the triangle v1-v2-v3
@inline(__always)
func b3SignedVolume(_ v1: b3Vec3, _ v2: b3Vec3, _ v3: b3Vec3, _ p: b3Vec3) -> Float {
    let e1 = b3Sub(v2, v1)
    let e2 = b3Sub(v3, v1)
    let n = b3Cross(e1, e2)
    return b3Dot(n, b3Sub(p, v1))
}

// todo eliminate this
@inline(__always)
func b3IsWithinSegments(_ result: b3SegmentDistanceResult) -> Bool {
    (0.0 <= result.fraction1 && result.fraction1 <= 1.0) && (0.0 <= result.fraction2 && result.fraction2 <= 1.0)
}

@inline(__always)
func b3RotateInertia(_ q: b3Quat, _ centralInertia: b3Matrix3) -> b3Matrix3 {
    let rotationMatrix = b3MakeMatrixFromQuat(q)
    let inertia = b3MulMM(rotationMatrix, b3MulMM(centralInertia, b3Transpose(rotationMatrix)))
    return inertia
}

@inline(__always)
func b3TransformInertia(_ transform: b3Transform, _ centralInertia: b3Matrix3, _ mass: Float) -> b3Matrix3 {
    var inertia = b3RotateInertia(transform.q, centralInertia)
    inertia = b3AddMM(inertia, b3Steiner(mass, transform.p))
    return inertia
}

// Add a point to an AABB.
@inline(__always)
func b3AABB_AddPoint(_ a: b3AABB, _ point: b3Vec3) -> b3AABB {
    b3AABB(lowerBound: b3Min(a.lowerBound, point), upperBound: b3Max(a.upperBound, point))
}
