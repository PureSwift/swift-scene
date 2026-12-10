//
//  MathFunctions.swift
//  Physics3D
//
//  Box3D's math_functions.h and math_functions.c.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  A C pointer to a value the function only reads (`const b3Matrix3* m`) is
//  the value here; a pointer the function writes through (`float* length`) is
//  `inout`.
//

// MARK: Scalars

/// @return the minimum of two integers.
@inline(__always)
public func b3MinInt(_ a: Int32, _ b: Int32) -> Int32 {
    a < b ? a : b
}

/// @return the maximum of two integers.
@inline(__always)
public func b3MaxInt(_ a: Int32, _ b: Int32) -> Int32 {
    a > b ? a : b
}

/// @return an integer clamped between a lower and upper bound.
@inline(__always)
public func b3ClampInt(_ a: Int32, _ lower: Int32, _ upper: Int32) -> Int32 {
    a < lower ? lower : (upper < a ? upper : a)
}

/// @return the absolute value of a float.
@inline(__always)
public func b3AbsFloat(_ a: Float) -> Float {
    a < 0 ? -a : a
}

/// @return the minimum of two floats.
@inline(__always)
public func b3MinFloat(_ a: Float, _ b: Float) -> Float {
    a < b ? a : b
}

/// @return the maximum of two floats.
@inline(__always)
public func b3MaxFloat(_ a: Float, _ b: Float) -> Float {
    a > b ? a : b
}

/// @return a float clamped between a lower and upper bound.
@inline(__always)
public func b3ClampFloat(_ a: Float, _ lower: Float, _ upper: Float) -> Float {
    a < lower ? lower : (upper < a ? upper : a)
}

/// Interpolate a scalar.
@inline(__always)
public func b3LerpFloat(_ a: Float, _ b: Float, _ alpha: Float) -> Float {
    (1.0 - alpha) * a + alpha * b
}

/// Compute an approximate arctangent in the range [-pi, pi]
/// This is hand coded for cross-platform determinism. The atan2f
/// function in the standard library is not cross-platform deterministic.
/// Accurate to around 0.0023 degrees.
/// https://stackoverflow.com/questions/46210708/atan2-approximation-with-11bits-in-mantissa-on-x86with-sse2-and-armwith-vfpv4
@inline(__always)
public func b3Atan2(_ y: Float, _ x: Float) -> Float {
    // Added check for (0,0) to match atan2f and avoid NaN
    if x == 0.0 && y == 0.0 {
        return 0.0
    }

    let ax = b3AbsFloat(x)
    let ay = b3AbsFloat(y)
    let mx = b3MaxFloat(ay, ax)
    let mn = b3MinFloat(ay, ax)
    let a = mn / mx

    // Minimax polynomial approximation to atan(a) on [0,1]
    let s = a * a
    let c = s * a
    let q = s * s
    var r: Float = 0.024840285 * q + 0.18681418
    let t: Float = -0.094097948 * q - 0.33213072
    r = r * s + t
    r = r * c + a

    // Map to full circle
    if ay > ax {
        r = 1.57079637 - r
    }

    if x < 0 {
        r = 3.14159274 - r
    }

    if y < 0 {
        r = -r
    }

    return r
}

/// Compute the cosine and sine of an angle in radians. Implemented
/// for cross-platform determinism.
///
/// Approximate cosine and sine for determinism. In my testing cosf and sinf produced
/// the same results on x64 and ARM using MSVC, GCC, and Clang. However, I don't trust
/// this result.
/// https://en.wikipedia.org/wiki/Bh%C4%81skara_I%27s_sine_approximation_formula
public func b3ComputeCosSin(_ radians: Float) -> b3CosSin {
    let x = b3UnwindAngle(radians)
    let pi2 = B3_PI * B3_PI

    // cosine needs angle in [-pi/2, pi/2]
    let c: Float
    if x < -0.5 * B3_PI {
        let y = x + B3_PI
        let y2 = y * y
        c = -(pi2 - 4.0 * y2) / (pi2 + y2)
    } else if x > 0.5 * B3_PI {
        let y = x - B3_PI
        let y2 = y * y
        c = -(pi2 - 4.0 * y2) / (pi2 + y2)
    } else {
        let y2 = x * x
        c = (pi2 - 4.0 * y2) / (pi2 + y2)
    }

    // sine needs angle in [0, pi]
    let s: Float
    if x < 0.0 {
        let y = x + B3_PI
        s = -16.0 * y * (B3_PI - y) / (5.0 * pi2 - 4.0 * y * (B3_PI - y))
    } else {
        s = 16.0 * x * (B3_PI - x) / (5.0 * pi2 - 4.0 * x * (B3_PI - x))
    }

    let mag = (s * s + c * c).squareRoot()
    let invMag: Float = mag > 0.0 ? 1.0 / mag : 0.0
    return b3CosSin(cosine: c * invMag, sine: s * invMag)
}

/// @deprecated
@inline(__always)
public func b3Sin(_ radians: Float) -> Float {
    let cs = b3ComputeCosSin(radians)
    return cs.sine
}

/// @deprecated
@inline(__always)
public func b3Cos(_ radians: Float) -> Float {
    let cs = b3ComputeCosSin(radians)
    return cs.cosine
}

/// Convert any angle into the range [-pi, pi].
@inline(__always)
public func b3UnwindAngle(_ radians: Float) -> Float {
    // Assuming this is deterministic
    remainderf(radians, 2.0 * B3_PI)
}

// MARK: Vectors

/// Vector addition.
@inline(__always)
public func b3Add(_ a: b3Vec3, _ b: b3Vec3) -> b3Vec3 {
    b3Vec3(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z)
}

/// Vector subtraction.
@inline(__always)
public func b3Sub(_ a: b3Vec3, _ b: b3Vec3) -> b3Vec3 {
    b3Vec3(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z)
}

/// Vector component-wise multiplication.
@inline(__always)
public func b3Mul(_ a: b3Vec3, _ b: b3Vec3) -> b3Vec3 {
    b3Vec3(x: a.x * b.x, y: a.y * b.y, z: a.z * b.z)
}

/// Vector negation.
@inline(__always)
public func b3Neg(_ a: b3Vec3) -> b3Vec3 {
    b3Vec3(x: -a.x, y: -a.y, z: -a.z)
}

/// Vector dot product.
@inline(__always)
public func b3Dot(_ a: b3Vec3, _ b: b3Vec3) -> Float {
    a.x * b.x + a.y * b.y + a.z * b.z
}

/// Vector length.
@inline(__always)
public func b3Length(_ v: b3Vec3) -> Float {
    b3Dot(v, v).squareRoot()
}

/// Vector length squared.
@inline(__always)
public func b3LengthSquared(_ a: b3Vec3) -> Float {
    a.x * a.x + a.y * a.y + a.z * a.z
}

/// Distance between two points.
@inline(__always)
public func b3Distance(_ a: b3Vec3, _ b: b3Vec3) -> Float {
    let dv = b3Vec3(x: b.x - a.x, y: b.y - a.y, z: b.z - a.z)
    return b3Length(dv)
}

/// Squared distance between two points.
@inline(__always)
public func b3DistanceSquared(_ a: b3Vec3, _ b: b3Vec3) -> Float {
    let dv = b3Vec3(x: b.x - a.x, y: b.y - a.y, z: b.z - a.z)
    return dv.x * dv.x + dv.y * dv.y + dv.z * dv.z
}

/// Normalize a vector. Returns a zero vector if the input vector is very small.
@inline(__always)
public func b3Normalize(_ a: b3Vec3) -> b3Vec3 {
    let lengthSquared = a.x * a.x + a.y * a.y + a.z * a.z
    if lengthSquared > 1000.0 * FLT_MIN {
        let s = 1.0 / lengthSquared.squareRoot()
        return b3Vec3(x: s * a.x, y: s * a.y, z: s * a.z)
    }
    return b3Vec3(x: 0, y: 0, z: 0)
}

/// Normalize a vector and return the length. Returns a zero vector
/// if the input is very small.
@inline(__always)
public func b3GetLengthAndNormalize(_ length: inout Float, _ a: b3Vec3) -> b3Vec3 {
    let lengthSquared = a.x * a.x + a.y * a.y + a.z * a.z
    if lengthSquared > 1000.0 * FLT_MIN {
        length = lengthSquared.squareRoot()
        let s = 1.0 / length
        return b3Vec3(x: s * a.x, y: s * a.y, z: s * a.z)
    }

    length = 0.0
    return b3Vec3(x: 0, y: 0, z: 0)
}

/// Get a unit vector that is perpendicular to the supplied vector.
@inline(__always)
public func b3Perp(_ a: b3Vec3) -> b3Vec3 {
    // Suppose vector a has all equal components and is a unit vector: a = (s, s, s)
    // Then 3*s*s = 1, s = sqrt(1/3) = 0.57735. This means that at least one component
    // of a unit vector must be greater or equal to 0.57735.
    let p: b3Vec3
    if a.x < -0.5 || 0.5 < a.x {
        p = b3Vec3(x: a.y, y: -a.x, z: 0.0)
    } else {
        p = b3Vec3(x: 0.0, y: a.z, z: -a.y)
    }

    return b3Normalize(p)
}

/// Is a vector normalized? In other words, does it have unit length?
@inline(__always)
public func b3IsNormalized(_ a: b3Vec3) -> Bool {
    let aa = b3Dot(a, a)
    return b3AbsFloat(1.0 - aa) < 100.0 * FLT_EPSILON
}

/// a + s * b
@inline(__always)
public func b3MulAdd(_ a: b3Vec3, _ s: Float, _ b: b3Vec3) -> b3Vec3 {
    b3Vec3(x: a.x + s * b.x, y: a.y + s * b.y, z: a.z + s * b.z)
}

/// a - s * b
@inline(__always)
public func b3MulSub(_ a: b3Vec3, _ s: Float, _ b: b3Vec3) -> b3Vec3 {
    b3Vec3(x: a.x - s * b.x, y: a.y - s * b.y, z: a.z - s * b.z)
}

/// s * a
@inline(__always)
public func b3MulSV(_ s: Float, _ a: b3Vec3) -> b3Vec3 {
    b3Vec3(x: s * a.x, y: s * a.y, z: s * a.z)
}

/// https://en.wikipedia.org/wiki/Cross_product
@inline(__always)
public func b3Cross(_ a: b3Vec3, _ b: b3Vec3) -> b3Vec3 {
    var c = b3Vec3()
    c.x = a.y * b.z - a.z * b.y
    c.y = a.z * b.x - a.x * b.z
    c.z = a.x * b.y - a.y * b.x
    return c
}

/// Linearly interpolate between two vectors.
@inline(__always)
public func b3Lerp(_ a: b3Vec3, _ b: b3Vec3, _ alpha: Float) -> b3Vec3 {
    B3_ASSERT(0.0 <= alpha && alpha <= 1.0)

    return b3Vec3(
        x: (1.0 - alpha) * a.x + alpha * b.x,
        y: (1.0 - alpha) * a.y + alpha * b.y,
        z: (1.0 - alpha) * a.z + alpha * b.z
    )
}

/// Blend two vectors: s * a + t * b
@inline(__always)
public func b3Blend2(_ s: Float, _ a: b3Vec3, _ t: Float, _ b: b3Vec3) -> b3Vec3 {
    b3Vec3(
        x: s * a.x + t * b.x,
        y: s * a.y + t * b.y,
        z: s * a.z + t * b.z
    )
}

/// Component-wise absolute value.
@inline(__always)
public func b3Abs(_ a: b3Vec3) -> b3Vec3 {
    b3Vec3(x: b3AbsFloat(a.x), y: b3AbsFloat(a.y), z: b3AbsFloat(a.z))
}

/// Component-wise -1 or 1 (1 if zero).
@inline(__always)
public func b3Sign(_ a: b3Vec3) -> b3Vec3 {
    b3Vec3(
        x: a.x >= 0.0 ? 1.0 : -1.0,
        y: a.y >= 0.0 ? 1.0 : -1.0,
        z: a.z >= 0.0 ? 1.0 : -1.0
    )
}

/// Component-wise minimum value.
@inline(__always)
public func b3Min(_ a: b3Vec3, _ b: b3Vec3) -> b3Vec3 {
    b3Vec3(x: b3MinFloat(a.x, b.x), y: b3MinFloat(a.y, b.y), z: b3MinFloat(a.z, b.z))
}

/// Component-wise maximum value.
@inline(__always)
public func b3Max(_ a: b3Vec3, _ b: b3Vec3) -> b3Vec3 {
    b3Vec3(x: b3MaxFloat(a.x, b.x), y: b3MaxFloat(a.y, b.y), z: b3MaxFloat(a.z, b.z))
}

/// Component-wise clamped value.
@inline(__always)
public func b3Clamp(_ a: b3Vec3, _ lower: b3Vec3, _ upper: b3Vec3) -> b3Vec3 {
    var b = b3Vec3()
    b.x = b3ClampFloat(a.x, lower.x, upper.x)
    b.y = b3ClampFloat(a.y, lower.y, upper.y)
    b.z = b3ClampFloat(a.z, lower.z, upper.z)
    return b
}

/// Create a safe scaling value for scaling collision. This allows
/// negative scale, but keeps scale sufficiently far from zero.
@inline(__always)
public func b3SafeScale(_ a: b3Vec3) -> b3Vec3 {
    let absScale = b3Abs(a)
    let minScale = b3Vec3(x: B3_MIN_SCALE, y: B3_MIN_SCALE, z: B3_MIN_SCALE)
    let safeScale = b3Mul(b3Sign(a), b3Max(absScale, minScale))
    return safeScale
}

// MARK: Quaternions

/// Does the supplied quaternion have unit length?
@inline(__always)
public func b3IsNormalizedQuat(_ q: b3Quat) -> Bool {
    let qq = q.v.x * q.v.x + q.v.y * q.v.y + q.v.z * q.v.z + q.s * q.s
    return 1.0 - 20.0 * FLT_EPSILON < qq && qq < 1.0 + 20.0 * FLT_EPSILON
}

/// Rotate a vector.
@inline(__always)
public func b3RotateVector(_ q: b3Quat, _ v: b3Vec3) -> b3Vec3 {
    // v + 2 * cross(q.v, cross(q.v, v) + q.s * v)
    let t1 = b3Cross(q.v, v)
    let t2 = b3MulAdd(t1, q.s, v)
    let t3 = b3Cross(q.v, t2)
    return b3MulAdd(v, 2.0, t3)
}

/// Inverse rotate a vector.
@inline(__always)
public func b3InvRotateVector(_ q: b3Quat, _ v: b3Vec3) -> b3Vec3 {
    // v + 2 * cross(q.v, cross(q.v, v) - q.s * v)
    let t1 = b3Cross(q.v, v)
    let t2 = b3MulSub(t1, q.s, v)
    let t3 = b3Cross(q.v, t2)
    return b3MulAdd(v, 2.0, t3)
}

/// Compute dot product of two quaternions. Useful for polarity tests.
@inline(__always)
public func b3DotQuat(_ a: b3Quat, _ b: b3Quat) -> Float {
    a.v.x * b.v.x + a.v.y * b.v.y + a.v.z * b.v.z + a.s * b.s
}

/// Multiply two quaternions.
@inline(__always)
public func b3MulQuat(_ q1: b3Quat, _ q2: b3Quat) -> b3Quat {
    let t1 = b3Cross(q1.v, q2.v)
    let t2 = b3MulAdd(t1, q1.s, q2.v)
    let t3 = b3MulAdd(t2, q2.s, q1.v)
    return b3Quat(v: t3, s: q1.s * q2.s - b3Dot(q1.v, q2.v))
}

/// Compute a relative quaternion.
/// inv(q1) * q2
@inline(__always)
public func b3InvMulQuat(_ q1: b3Quat, _ q2: b3Quat) -> b3Quat {
    let t1 = b3Cross(q2.v, q1.v)
    let t2 = b3MulAdd(t1, q1.s, q2.v)
    let t3 = b3MulSub(t2, q2.s, q1.v)
    return b3Quat(v: t3, s: q1.s * q2.s + b3Dot(q1.v, q2.v))
}

/// Quaternion conjugate (cheap inverse).
@inline(__always)
public func b3Conjugate(_ q: b3Quat) -> b3Quat {
    b3Quat(v: b3Vec3(x: -q.v.x, y: -q.v.y, z: -q.v.z), s: q.s)
}

/// Component-wise quaternion negation.
@inline(__always)
public func b3NegateQuat(_ q: b3Quat) -> b3Quat {
    b3Quat(v: b3Vec3(x: -q.v.x, y: -q.v.y, z: -q.v.z), s: -q.s)
}

/// Normalize a quaternion.
@inline(__always)
public func b3NormalizeQuat(_ q: b3Quat) -> b3Quat {
    let lengthSq = b3DotQuat(q, q)
    if lengthSq > 1000.0 * FLT_MIN {
        let s = 1.0 / lengthSq.squareRoot()
        return b3Quat(v: b3Vec3(x: s * q.v.x, y: s * q.v.y, z: s * q.v.z), s: s * q.s)
    }

    return b3Quat_identity
}

/// Make a quaternion that is equivalent to rotating around an axis by a specified angle.
@inline(__always)
public func b3MakeQuatFromAxisAngle(_ axis: b3Vec3, _ radians: Float) -> b3Quat {
    B3_ASSERT(b3IsNormalized(axis))
    let cs = b3ComputeCosSin(0.5 * radians)
    return b3Quat(v: b3Vec3(x: cs.sine * axis.x, y: cs.sine * axis.y, z: cs.sine * axis.z), s: cs.cosine)
}

/// Get the axis and angle from a quaternion. Assumes the quaternion is normalized.
@inline(__always)
public func b3GetAxisAngle(_ radians: inout Float, _ q: b3Quat) -> b3Vec3 {
    let length = (q.v.x * q.v.x + q.v.y * q.v.y + q.v.z * q.v.z).squareRoot()
    radians = 2.0 * b3Atan2(length, q.s)
    if length > 0.0 {
        let invLength = 1.0 / length
        return b3Vec3(x: invLength * q.v.x, y: invLength * q.v.y, z: invLength * q.v.z)
    }

    return b3Vec3_zero
}

/// Get the angle for a quaternion in radians
@inline(__always)
public func b3GetQuatAngle(_ q: b3Quat) -> Float {
    let length = (q.v.x * q.v.x + q.v.y * q.v.y + q.v.z * q.v.z).squareRoot()
    return 2.0 * b3Atan2(length, q.s)
}

/// Twist angle around the z-axis, used for twist limit and revolute angle limit
@inline(__always)
public func b3GetTwistAngle(_ q: b3Quat) -> Float {
    // Account for polarity to keep the twist angle in range.
    // This is simpler than asking the user to check polarity or unwinding.
    var twist = q.s < 0.0 ? b3Atan2(-q.v.z, -q.s) : b3Atan2(q.v.z, q.s)
    twist *= 2.0
    B3_ASSERT(-B3_PI <= twist && twist <= B3_PI)
    return twist
}

/// Swing angle used for cone limit
@inline(__always)
public func b3GetSwingAngle(_ q: b3Quat) -> Float {
    // Polarity should not matter because all terms are squared.
    let x = (q.v.z * q.v.z + q.s * q.s).squareRoot()
    let y = (q.v.x * q.v.x + q.v.y * q.v.y).squareRoot()
    let swing = 2.0 * b3Atan2(y, x)
    B3_ASSERT(0.0 <= swing && swing <= B3_PI)
    return swing
}

/// Linearly interpolate and normalize between two quaternions
@inline(__always)
public func b3NLerp(_ q1: b3Quat, _ q2: b3Quat, _ alpha: Float) -> b3Quat {
    B3_VALIDATE(0.0 <= alpha && alpha <= 1.0)
    var q1 = q1
    if b3DotQuat(q1, q2) < 0.0 {
        q1 = b3Quat(v: b3Vec3(x: -q1.v.x, y: -q1.v.y, z: -q1.v.z), s: -q1.s)
    }

    var q = b3Quat()
    q.v = b3Lerp(q1.v, q2.v, alpha)
    q.s = (1.0 - alpha) * q1.s + alpha * q2.s

    return b3NormalizeQuat(q)
}

// MARK: Transforms

/// Multiply two transforms. If the result is applied to a point p local to frame B,
/// the transform would first convert p to a point local to frame A, then into a point
/// in the world frame. This is useful if frame B is a child of frame A.
@inline(__always)
public func b3MulTransforms(_ a: b3Transform, _ b: b3Transform) -> b3Transform {
    var out = b3Transform()
    out.p = b3Add(b3RotateVector(a.q, b.p), a.p)
    out.q = b3MulQuat(a.q, b.q)
    return out
}

/// Creates a transform that converts a local point in frame B to a local point in frame A.
/// This is useful for transforming points between the local spaces of two frames that are
/// in world space.
@inline(__always)
public func b3InvMulTransforms(_ a: b3Transform, _ b: b3Transform) -> b3Transform {
    var out = b3Transform()
    out.p = b3InvRotateVector(a.q, b3Sub(b.p, a.p))
    out.q = b3InvMulQuat(a.q, b.q)
    return out
}

/// Get the inverse of a transform.
@inline(__always)
public func b3InvertTransform(_ t: b3Transform) -> b3Transform {
    var out = b3Transform()
    out.p = b3InvRotateVector(t.q, b3Neg(t.p))
    out.q = b3Conjugate(t.q)
    return out
}

/// Transform a point.
@inline(__always)
public func b3TransformPoint(_ t: b3Transform, _ v: b3Vec3) -> b3Vec3 {
    let rv = b3RotateVector(t.q, v)
    return b3Add(rv, t.p)
}

/// Inverse transform a point.
@inline(__always)
public func b3InvTransformPoint(_ t: b3Transform, _ v: b3Vec3) -> b3Vec3 {
    b3InvRotateVector(t.q, b3Sub(v, t.p))
}

// MARK: World positions
//
// In Box3D's single precision build `b3Pos` is `b3Vec3` and
// `b3WorldTransform` is `b3Transform`, so these are float arithmetic and the
// conversions are no-ops.

/// Convert a vector to a world position.
@inline(__always)
public func b3ToPos(_ v: b3Vec3) -> b3Pos {
    b3Pos(x: v.x, y: v.y, z: v.z)
}

/// Lossy conversion of a world position to a float vector.
@inline(__always)
public func b3ToVec3(_ p: b3Pos) -> b3Vec3 {
    b3Vec3(x: p.x, y: p.y, z: p.z)
}

/// Narrow a world coordinate to float, rounding toward negative infinity. With large world mode
/// off this is a plain conversion.
@inline(__always)
public func b3RoundDownFloat(_ x: Double) -> Float {
    Float(x)
}

/// Narrow a world coordinate to float, rounding toward positive infinity. With large world mode
/// off this is a plain conversion.
@inline(__always)
public func b3RoundUpFloat(_ x: Double) -> Float {
    Float(x)
}

/// a - b, demoted to float. The primary precision boundary operation.
@inline(__always)
public func b3SubPos(_ a: b3Pos, _ b: b3Pos) -> b3Vec3 {
    b3Vec3(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z)
}

/// p + d
@inline(__always)
public func b3OffsetPos(_ p: b3Pos, _ d: b3Vec3) -> b3Pos {
    b3Pos(x: p.x + d.x, y: p.y + d.y, z: p.z + d.z)
}

/// World position interpolation for sweeps and sampling.
@inline(__always)
public func b3LerpPosition(_ a: b3Pos, _ b: b3Pos, _ t: Float) -> b3Pos {
    b3Pos(
        x: (1.0 - t) * a.x + t * b.x,
        y: (1.0 - t) * a.y + t * b.y,
        z: (1.0 - t) * a.z + t * b.z
    )
}

/// Transform a local point to a world position. Rotation in float, translation in double.
@inline(__always)
public func b3TransformWorldPoint(_ t: b3WorldTransform, _ p: b3Vec3) -> b3Pos {
    let r = b3RotateVector(t.q, p)
    return b3Pos(x: t.p.x + r.x, y: t.p.y + r.y, z: t.p.z + r.z)
}

/// Transform a world position to a local point. One double subtraction, then float.
@inline(__always)
public func b3InvTransformWorldPoint(_ t: b3WorldTransform, _ p: b3Pos) -> b3Vec3 {
    let d = b3Vec3(x: p.x - t.p.x, y: p.y - t.p.y, z: p.z - t.p.z)
    return b3InvRotateVector(t.q, d)
}

/// Compose a world transform with a local transform.
@inline(__always)
public func b3MulWorldTransforms(_ A: b3WorldTransform, _ B: b3Transform) -> b3WorldTransform {
    var C = b3WorldTransform()
    C.q = b3MulQuat(A.q, B.q)
    let r = b3RotateVector(A.q, B.p)
    C.p = b3Pos(x: A.p.x + r.x, y: A.p.y + r.y, z: A.p.z + r.z)
    return C
}

/// Relative transform of frame B in frame A. The narrow phase boundary.
@inline(__always)
public func b3InvMulWorldTransforms(_ A: b3WorldTransform, _ B: b3WorldTransform) -> b3Transform {
    var C = b3Transform()
    C.q = b3InvMulQuat(A.q, B.q)
    let d = b3Vec3(x: B.p.x - A.p.x, y: B.p.y - A.p.y, z: B.p.z - A.p.z)
    C.p = b3InvRotateVector(A.q, d)
    return C
}

/// Shift a world transform into the frame of a base position.
@inline(__always)
public func b3ToRelativeTransform(_ t: b3WorldTransform, _ base: b3Pos) -> b3Transform {
    var r = b3Transform()
    r.q = t.q
    r.p = b3Vec3(x: t.p.x - base.x, y: t.p.y - base.y, z: t.p.z - base.z)
    return r
}

/// Promote a float transform to a world transform. Lossless.
@inline(__always)
public func b3MakeWorldTransform(_ t: b3Transform) -> b3WorldTransform {
    var w = b3WorldTransform()
    w.p = b3ToPos(t.p)
    w.q = t.q
    return w
}

/// Translate a local AABB by a world position, rounding outward so the single precision box
/// encloses the double precision box. In single precision mode the rounding is a no-op: the
/// sums are float sums.
@inline(__always)
public func b3OffsetAABB(_ localBox: b3AABB, _ origin: b3Pos) -> b3AABB {
    var out = b3AABB()
    out.lowerBound.x = b3RoundDownFloat(Double(origin.x + localBox.lowerBound.x))
    out.lowerBound.y = b3RoundDownFloat(Double(origin.y + localBox.lowerBound.y))
    out.lowerBound.z = b3RoundDownFloat(Double(origin.z + localBox.lowerBound.z))
    out.upperBound.x = b3RoundUpFloat(Double(origin.x + localBox.upperBound.x))
    out.upperBound.y = b3RoundUpFloat(Double(origin.y + localBox.upperBound.y))
    out.upperBound.z = b3RoundUpFloat(Double(origin.z + localBox.upperBound.z))
    return out
}

// MARK: Matrices

/// Compute the determinant of a 3-by-3 matrix.
@inline(__always)
public func b3Det(_ m: b3Matrix3) -> Float {
    b3Dot(m.cx, b3Cross(m.cy, m.cz))
}

/// Multiply a matrix times a column vector.
@inline(__always)
public func b3MulMV(_ m: b3Matrix3, _ a: b3Vec3) -> b3Vec3 {
    b3Vec3(
        x: m.cx.x * a.x + m.cy.x * a.y + m.cz.x * a.z,
        y: m.cx.y * a.x + m.cy.y * a.y + m.cz.y * a.z,
        z: m.cx.z * a.x + m.cy.z * a.y + m.cz.z * a.z
    )
}

/// Negate a matrix.
@inline(__always)
public func b3NegateMat3(_ a: b3Matrix3) -> b3Matrix3 {
    b3Matrix3(
        cx: b3Vec3(x: -a.cx.x, y: -a.cx.y, z: -a.cx.z),
        cy: b3Vec3(x: -a.cy.x, y: -a.cy.y, z: -a.cy.z),
        cz: b3Vec3(x: -a.cz.x, y: -a.cz.y, z: -a.cz.z)
    )
}

/// Matrix addition.
/// @return a + b
@inline(__always)
public func b3AddMM(_ a: b3Matrix3, _ b: b3Matrix3) -> b3Matrix3 {
    b3Matrix3(
        cx: b3Vec3(x: a.cx.x + b.cx.x, y: a.cx.y + b.cx.y, z: a.cx.z + b.cx.z),
        cy: b3Vec3(x: a.cy.x + b.cy.x, y: a.cy.y + b.cy.y, z: a.cy.z + b.cy.z),
        cz: b3Vec3(x: a.cz.x + b.cz.x, y: a.cz.y + b.cz.y, z: a.cz.z + b.cz.z)
    )
}

/// Matrix subtraction.
/// @return a - b
@inline(__always)
public func b3SubMM(_ a: b3Matrix3, _ b: b3Matrix3) -> b3Matrix3 {
    b3Matrix3(
        cx: b3Vec3(x: a.cx.x - b.cx.x, y: a.cx.y - b.cx.y, z: a.cx.z - b.cx.z),
        cy: b3Vec3(x: a.cy.x - b.cy.x, y: a.cy.y - b.cy.y, z: a.cy.z - b.cy.z),
        cz: b3Vec3(x: a.cz.x - b.cz.x, y: a.cz.y - b.cz.y, z: a.cz.z - b.cz.z)
    )
}

/// Multiply a matrix by a scalar, component-wise.
@inline(__always)
public func b3MulSM(_ s: Float, _ a: b3Matrix3) -> b3Matrix3 {
    b3Matrix3(
        cx: b3Vec3(x: s * a.cx.x, y: s * a.cx.y, z: s * a.cx.z),
        cy: b3Vec3(x: s * a.cy.x, y: s * a.cy.y, z: s * a.cy.z),
        cz: b3Vec3(x: s * a.cz.x, y: s * a.cz.y, z: s * a.cz.z)
    )
}

/// Matrix multiplication.
/// @return a * b
@inline(__always)
public func b3MulMM(_ a: b3Matrix3, _ b: b3Matrix3) -> b3Matrix3 {
    var out = b3Matrix3()
    out.cx = b3MulMV(a, b.cx)
    out.cy = b3MulMV(a, b.cy)
    out.cz = b3MulMV(a, b.cz)
    return out
}

/// Matrix transpose.
@inline(__always)
public func b3Transpose(_ m: b3Matrix3) -> b3Matrix3 {
    var out = b3Matrix3()
    out.cx = b3Vec3(x: m.cx.x, y: m.cy.x, z: m.cz.x)
    out.cy = b3Vec3(x: m.cx.y, y: m.cy.y, z: m.cz.y)
    out.cz = b3Vec3(x: m.cx.z, y: m.cy.z, z: m.cz.z)

    return out
}

/// General matrix inverse.
@inline(__always)
public func b3InvertMatrix(_ m: b3Matrix3) -> b3Matrix3 {
    let det = b3Det(m)
    if b3AbsFloat(det) > 1000.0 * FLT_MIN {
        let invDet = 1.0 / det
        var out = b3Matrix3()
        out.cx = b3MulSV(invDet, b3Cross(m.cy, m.cz))
        out.cy = b3MulSV(invDet, b3Cross(m.cz, m.cx))
        out.cz = b3MulSV(invDet, b3Cross(m.cx, m.cy))

        return b3Transpose(out)
    }

    return b3Mat3_zero
}

/// Solve a matrix equation.
/// @return inv(m) * a
@inline(__always)
public func b3Solve3(_ m: b3Matrix3, _ a: b3Vec3) -> b3Vec3 {
    let det = b3Det(m)
    if b3AbsFloat(det) > 1000.0 * FLT_MIN {
        let invDet = 1.0 / det
        var s = b3Matrix3()
        s.cx = b3Cross(m.cy, m.cz)
        s.cy = b3Cross(m.cz, m.cx)
        s.cz = b3Cross(m.cx, m.cy)

        return b3Vec3(
            x: invDet * b3Dot(s.cx, a),
            y: invDet * b3Dot(s.cy, a),
            z: invDet * b3Dot(s.cz, a)
        )
    }

    return b3Vec3_zero
}

/// Invert a matrix.
@inline(__always)
public func b3InvertT(_ m: b3Matrix3) -> b3Matrix3 {
    let det = b3Det(m)
    if b3AbsFloat(det) > 1000.0 * FLT_MIN {
        let invDet = 1.0 / det
        var out = b3Matrix3()
        out.cx = b3MulSV(invDet, b3Cross(m.cy, m.cz))
        out.cy = b3MulSV(invDet, b3Cross(m.cz, m.cx))
        out.cz = b3MulSV(invDet, b3Cross(m.cx, m.cy))
        return out
    }

    return b3Mat3_zero
}

/// Get the component-wise absolute value of a matrix.
@inline(__always)
public func b3AbsMatrix3(_ m: b3Matrix3) -> b3Matrix3 {
    var out = b3Matrix3()
    out.cx = b3Abs(m.cx)
    out.cy = b3Abs(m.cy)
    out.cz = b3Abs(m.cz)

    return out
}

/// Make a matrix from a quaternion. This is useful if you need to
/// rotate many vectors.
@inline(__always)
public func b3MakeMatrixFromQuat(_ q: b3Quat) -> b3Matrix3 {
    let xx = q.v.x * q.v.x
    let yy = q.v.y * q.v.y
    let zz = q.v.z * q.v.z
    let xy = q.v.x * q.v.y
    let xz = q.v.x * q.v.z
    let xw = q.v.x * q.s
    let yz = q.v.y * q.v.z
    let yw = q.v.y * q.s
    let zw = q.v.z * q.s

    return b3Matrix3(
        cx: b3Vec3(x: 1.0 - 2.0 * (yy + zz), y: 2.0 * (xy + zw), z: 2.0 * (xz - yw)),
        cy: b3Vec3(x: 2.0 * (xy - zw), y: 1.0 - 2.0 * (xx + zz), z: 2.0 * (yz + xw)),
        cz: b3Vec3(x: 2.0 * (xz + yw), y: 2.0 * (yz - xw), z: 1.0 - 2.0 * (xx + yy))
    )
}

// MARK: Bounding boxes

/// Get the AABB of a point cloud.
@inline(__always)
public func b3MakeAABB(_ points: UnsafePointer<b3Vec3>, _ count: Int32, _ radius: Float) -> b3AABB {
    B3_ASSERT(count > 0)
    var a = b3AABB(lowerBound: points[0], upperBound: points[0])
    var i: Int32 = 1
    while i < count {
        a.lowerBound = b3Min(a.lowerBound, points[Int(i)])
        a.upperBound = b3Max(a.upperBound, points[Int(i)])
        i += 1
    }

    let r = b3Vec3(x: radius, y: radius, z: radius)
    a.lowerBound = b3Sub(a.lowerBound, r)
    a.upperBound = b3Add(a.upperBound, r)

    return a
}

/// Does a fully contain b?
@inline(__always)
public func b3AABB_Contains(_ a: b3AABB, _ b: b3AABB) -> Bool {
    if a.lowerBound.x > b.lowerBound.x || b.upperBound.x > a.upperBound.x {
        return false
    }
    if a.lowerBound.y > b.lowerBound.y || b.upperBound.y > a.upperBound.y {
        return false
    }
    if a.lowerBound.z > b.lowerBound.z || b.upperBound.z > a.upperBound.z {
        return false
    }

    return true
}

/// Get the surface area of an axis-aligned bounding box.
@inline(__always)
public func b3AABB_Area(_ a: b3AABB) -> Float {
    let delta = b3Sub(a.upperBound, a.lowerBound)
    return 2.0 * (delta.x * delta.y + delta.y * delta.z + delta.z * delta.x)
}

/// Get the center of an axis-aligned bounding box.
@inline(__always)
public func b3AABB_Center(_ a: b3AABB) -> b3Vec3 {
    b3MulSV(0.5, b3Add(a.upperBound, a.lowerBound))
}

/// Get the extents (half-widths) of an axis-aligned bounding box.
@inline(__always)
public func b3AABB_Extents(_ a: b3AABB) -> b3Vec3 {
    b3MulSV(0.5, b3Sub(a.upperBound, a.lowerBound))
}

/// Get the union of two axis-aligned bounding boxes.
@inline(__always)
public func b3AABB_Union(_ a: b3AABB, _ b: b3AABB) -> b3AABB {
    var out = b3AABB()
    out.lowerBound = b3Min(a.lowerBound, b.lowerBound)
    out.upperBound = b3Max(a.upperBound, b.upperBound)
    return out
}

/// Add uniform padding to an axis-aligned bounding box.
@inline(__always)
public func b3AABB_Inflate(_ a: b3AABB, _ extension: Float) -> b3AABB {
    let radius = b3Vec3(x: `extension`, y: `extension`, z: `extension`)

    var out = b3AABB()
    out.lowerBound = b3Sub(a.lowerBound, radius)
    out.upperBound = b3Add(a.upperBound, radius)
    return out
}

/// Do two axis-aligned boxes overlap?
@inline(__always)
public func b3AABB_Overlaps(_ a: b3AABB, _ b: b3AABB) -> Bool {
    // No intersection if separated along one axis
    if a.upperBound.x < b.lowerBound.x || a.lowerBound.x > b.upperBound.x {
        return false
    }
    if a.upperBound.y < b.lowerBound.y || a.lowerBound.y > b.upperBound.y {
        return false
    }
    if a.upperBound.z < b.lowerBound.z || a.lowerBound.z > b.upperBound.z {
        return false
    }

    // Overlapping on all axis means bounds are intersecting
    return true
}

/// Transform an axis-aligned bounding box. This can create a larger box
/// than if you recomputed the AABB of the original shape with the transform
/// applied.
@inline(__always)
public func b3AABB_Transform(_ transform: b3Transform, _ a: b3AABB) -> b3AABB {
    let center = b3TransformPoint(transform, b3AABB_Center(a))
    let m = b3MakeMatrixFromQuat(transform.q)
    let extent = b3MulMV(b3AbsMatrix3(m), b3AABB_Extents(a))
    return b3AABB(lowerBound: b3Sub(center, extent), upperBound: b3Add(center, extent))
}

/// Get the closest point on an axis-aligned bounding box.
@inline(__always)
public func b3ClosestPointToAABB(_ point: b3Vec3, _ a: b3AABB) -> b3Vec3 {
    b3Clamp(point, a.lowerBound, a.upperBound)
}

/// One-dimensional mass-spring-damper simulation. Returns the new velocity given the position and
/// time step. You can then compute the new position using:
/// position += timeStep * newVelocity
/// This drives towards a zero position. By using implicit integration we get a stable solution that
/// doesn't require transcendental functions.
@inline(__always)
public func b3SpringDamper(_ hertz: Float, _ dampingRatio: Float, _ position: Float, _ velocity: Float, _ timeStep: Float) -> Float {
    let omega = 2.0 * B3_PI * hertz
    let omegaH = omega * timeStep
    return (velocity - omega * omegaH * position) / (1.0 + 2.0 * dampingRatio * omegaH + omegaH * omegaH)
}

// MARK: math_functions.c

/// Is this a valid number? Not NaN or infinity.
public func b3IsValidFloat(_ a: Float) -> Bool {
    if a.isNaN {
        return false
    }

    if a.isInfinite {
        return false
    }

    return true
}

/// Is this a valid vector? Not NaN or infinity.
public func b3IsValidVec3(_ a: b3Vec3) -> Bool {
    if a.x.isNaN || a.y.isNaN || a.z.isNaN {
        return false
    }

    if a.x.isInfinite || a.y.isInfinite || a.z.isInfinite {
        return false
    }

    return true
}

/// Is this a valid quaternion? Not NaN or infinity. Is normalized.
public func b3IsValidQuat(_ a: b3Quat) -> Bool {
    if a.v.x.isNaN || a.v.y.isNaN || a.v.z.isNaN || a.s.isNaN {
        return false
    }

    if a.v.x.isInfinite || a.v.y.isInfinite || a.v.z.isInfinite || a.s.isInfinite {
        return false
    }

    return b3IsNormalizedQuat(a)
}

/// Is this a valid transform? Not NaN or infinity. Is normalized.
public func b3IsValidTransform(_ a: b3Transform) -> Bool {
    b3IsValidVec3(a.p) && b3IsValidQuat(a.q)
}

/// Is this a valid matrix? Not NaN or infinity.
public func b3IsValidMatrix3(_ a: b3Matrix3) -> Bool {
    b3IsValidVec3(a.cx) && b3IsValidVec3(a.cy) && b3IsValidVec3(a.cz)
}

/// Is this a valid bounding box? Not Nan or infinity. Upper bound greater than or equal to lower bound.
public func b3IsValidAABB(_ a: b3AABB) -> Bool {
    if b3IsValidVec3(a.lowerBound) == false {
        return false
    }

    if b3IsValidVec3(a.upperBound) == false {
        return false
    }

    if a.lowerBound.x > a.upperBound.x {
        return false
    }

    if a.lowerBound.y > a.upperBound.y {
        return false
    }

    if a.lowerBound.z > a.upperBound.z {
        return false
    }

    return true
}

/// Is this AABB reasonably close to the origin? See B3_HUGE.
public func b3IsBoundedAABB(_ a: b3AABB) -> Bool {
    if a.lowerBound.x < -B3_HUGE || a.lowerBound.y < -B3_HUGE || a.lowerBound.z < -B3_HUGE {
        return false
    }

    if a.upperBound.x > B3_HUGE || a.upperBound.y > B3_HUGE || a.upperBound.z > B3_HUGE {
        return false
    }

    return true
}

/// Is this AABB valid and reasonable?
public func b3IsSaneAABB(_ a: b3AABB) -> Bool {
    if b3IsValidAABB(a) == false {
        return false
    }

    if a.lowerBound.x < -B3_HUGE || a.lowerBound.y < -B3_HUGE || a.lowerBound.z < -B3_HUGE {
        return false
    }

    if a.upperBound.x > B3_HUGE || a.upperBound.y > B3_HUGE || a.upperBound.z > B3_HUGE {
        return false
    }

    return true
}

/// Is this a valid plane? Normal is a unit vector. Not Nan or infinity.
public func b3IsValidPlane(_ a: b3Plane) -> Bool {
    if b3IsValidVec3(a.normal) == false {
        return false
    }

    if b3IsNormalized(a.normal) == false {
        return false
    }

    return b3IsValidFloat(a.offset)
}

/// Is this a valid world position? Not NaN or infinity.
public func b3IsValidPosition(_ p: b3Pos) -> Bool {
    if p.x.isNaN || p.y.isNaN || p.z.isNaN {
        return false
    }

    if p.x.isInfinite || p.y.isInfinite || p.z.isInfinite {
        return false
    }

    return true
}

/// Is this a valid world transform? Not NaN or infinity. Rotation is normalized.
public func b3IsValidWorldTransform(_ t: b3WorldTransform) -> Bool {
    b3IsValidPosition(t.p) && b3IsValidQuat(t.q)
}

/// Extract a quaternion from a rotation matrix.
public func b3MakeQuatFromMatrix(_ m: b3Matrix3) -> b3Quat {
    let c1 = m.cx
    let c2 = m.cy
    let c3 = m.cz

    var q = b3Quat()

    let trace = m.cx.x + m.cy.y + m.cz.z
    if trace >= 0.0 {
        q.v.x = c2.z - c3.y
        q.v.y = c3.x - c1.z
        q.v.z = c1.y - c2.x
        q.s = trace + 1.0
    } else {
        if c1.x > c2.y && c1.x > c3.z {
            q.v.x = c1.x - c2.y - c3.z + 1.0
            q.v.y = c2.x + c1.y
            q.v.z = c3.x + c1.z
            q.s = c2.z - c3.y
        } else if c2.y > c3.z {
            q.v.x = c1.y + c2.x
            q.v.y = c2.y - c3.z - c1.x + 1.0
            q.v.z = c3.y + c2.z
            q.s = c3.x - c1.z
        } else {
            q.v.x = c1.z + c3.x
            q.v.y = c2.z + c3.y
            q.v.z = c3.z - c1.x - c2.y + 1.0
            q.s = c1.y - c2.x
        }
    }

    // The algorithm is simplified and made more accurate by normalizing at the end
    return b3NormalizeQuat(q)
}

/// Find a quaternion that rotates one vector to another.
public func b3ComputeQuatBetweenUnitVectors(_ v1: b3Vec3, _ v2: b3Vec3) -> b3Quat {
    B3_ASSERT(b3IsNormalized(v1))
    B3_ASSERT(b3IsNormalized(v2))

    var out = b3Quat()

    let m = b3Lerp(v1, v2, 0.5)
    let tolerance: Float = 100.0 * FLT_EPSILON
    if b3LengthSquared(m) > tolerance * tolerance {
        out.v = b3Cross(v1, m)
        out.s = b3Dot(v1, m)
    } else {
        // Anti-parallel: Use a perpendicular vector
        if b3AbsFloat(v1.x) > 0.5 {
            out.v.x = v1.y
            out.v.y = -v1.x
            out.v.z = 0.0
        } else {
            out.v.x = 0.0
            out.v.y = v1.z
            out.v.z = -v1.y
        }

        out.s = 0.0
    }

    // The algorithm is simplified and made more accurate by normalizing at the end
    return b3NormalizeQuat(out)
}

/// Compute the closest points on two infinite lines.
public func b3LineDistance(_ p1: b3Vec3, _ d1: b3Vec3, _ p2: b3Vec3, _ d2: b3Vec3) -> b3SegmentDistanceResult {
    var result = b3SegmentDistanceResult()

    // Solve A*x = b
    let a11 = b3Dot(d1, d1)
    let a12 = -b3Dot(d1, d2)
    let a21 = b3Dot(d2, d1)
    let a22 = -b3Dot(d2, d2)

    let w = b3Sub(p1, p2)
    let b1 = -b3Dot(d1, w)
    let b2 = -b3Dot(d2, w)

    let det = a11 * a22 - a12 * a21
    if det * det < 1000.0 * FLT_MIN {
        // Lines are parallel - project p2 onto line L1: x1 = p1 + s1 * d1
        let s1 = b3Dot(b3Sub(p2, p1), d1) / b3Dot(d1, d1)
        let s2: Float = 0.0

        result.point1 = b3MulAdd(p1, s1, d1)
        result.fraction1 = s1
        result.point2 = b3MulAdd(p2, s2, d2)
        result.fraction2 = s2

        return result
    }

    let s1 = (a22 * b1 - a12 * b2) / det
    let s2 = (a11 * b2 - a21 * b1) / det

    result.point1 = b3MulAdd(p1, s1, d1)
    result.fraction1 = s1
    result.point2 = b3MulAdd(p2, s2, d2)
    result.fraction2 = s2
    return result
}

/// Compute the closest points on two line segments.
public func b3SegmentDistance(_ p1: b3Vec3, _ q1: b3Vec3, _ p2: b3Vec3, _ q2: b3Vec3) -> b3SegmentDistanceResult {
    var result = b3SegmentDistanceResult()

    let d1 = b3Sub(q1, p1)
    let d2 = b3Sub(q2, p2)
    let r = b3Sub(p1, p2)

    let a = b3Dot(d1, d1)
    let b = b3Dot(d1, d2)
    let c = b3Dot(d1, r)
    let e = b3Dot(d2, d2)
    let f = b3Dot(d2, r)

    // Check if one of the segments degenerates into a point
    if a < 100.0 * FLT_EPSILON && e < 100.0 * FLT_EPSILON {
        // Both segments degenerate into points
        result.point1 = p1
        result.fraction1 = 0.0
        result.point2 = p2
        result.fraction2 = 0.0

        return result
    }

    if a < 100.0 * FLT_EPSILON {
        // First segment degenerates into a point
        let s2 = b3ClampFloat(f / e, 0.0, 1.0)

        result.point1 = p1
        result.fraction1 = 0.0
        result.point2 = b3MulAdd(p2, s2, d2)
        result.fraction2 = s2

        return result
    }

    if e < 100.0 * FLT_EPSILON {
        // Second segment degenerates into a point
        let s1 = b3ClampFloat(-c / a, 0.0, 1.0)

        result.point1 = b3MulAdd(p1, s1, d1)
        result.fraction1 = s1
        result.point2 = p2
        result.fraction2 = 0.0

        return result
    }

    // Non-degenerate case
    let denom = a * e - b * b
    var s1: Float = denom > 1000.0 * FLT_MIN ? b3ClampFloat((b * f - c * e) / denom, 0.0, 1.0) : 0.0
    var s2 = (b * s1 + f) / e

    // Clamp lambda2 and recompute lambda1 if necessary
    if s2 < 0.0 {
        s1 = b3ClampFloat(-c / a, 0.0, 1.0)
        s2 = 0.0
    } else if s2 > 1.0 {
        s1 = b3ClampFloat((b - c) / a, 0.0, 1.0)
        s2 = 1.0
    }

    result.point1 = b3MulAdd(p1, s1, d1)
    result.fraction1 = s1
    result.point2 = b3MulAdd(p2, s2, d2)
    result.fraction2 = s2

    return result
}

/// Compute the closest point on the segment a-b to the target q.
public func b3PointToSegmentDistance(_ a: b3Vec3, _ b: b3Vec3, _ q: b3Vec3) -> b3Vec3 {
    let ab = b3Sub(b, a)
    let aq = b3Sub(q, a)

    var alpha = b3Dot(ab, aq)

    if alpha <= 0.0 {
        // q projects outside interval [a, b] on the side of a
        return a
    } else {
        let denominator = b3Dot(ab, ab)
        if alpha > denominator {
            // q projects outside interval [a, b] on the side of b
            return b
        } else {
            // q projects inside interval [a, b]
            alpha /= denominator
            return b3MulAdd(a, alpha, ab)
        }
    }
}

/// Real-Time Collision Detection p141.
func b3ClosestPointOnTriangle(_ a: b3Vec3, _ b: b3Vec3, _ c: b3Vec3, _ p: b3Vec3) -> b3TrianglePoint {
    // Check if P lies in vertex region of A
    let ab = b3Sub(b, a)
    let ac = b3Sub(c, a)
    let ap = b3Sub(p, a)

    let d1 = b3Dot(ab, ap)
    let d2 = b3Dot(ac, ap)
    if d1 <= 0.0 && d2 <= 0.0 {
        return b3TrianglePoint(point: a, feature: b3_featureVertex1)
    }

    // Check if P lies in vertex region of B
    let bp = b3Sub(p, b)

    let d3 = b3Dot(ab, bp)
    let d4 = b3Dot(ac, bp)
    if d3 >= 0.0 && d4 <= d3 {
        return b3TrianglePoint(point: b, feature: b3_featureVertex2)
    }

    // Check if P lies in edge region AB
    let vc = d1 * d4 - d3 * d2
    if vc <= 0.0 && d1 >= 0.0 && d3 <= 0.0 {
        let t = d1 / (d1 - d3)
        return b3TrianglePoint(point: b3MulAdd(a, t, ab), feature: b3_featureEdge1)
    }

    // Check if P lies in vertex region of C
    let cp = b3Sub(p, c)

    let d5 = b3Dot(ab, cp)
    let d6 = b3Dot(ac, cp)
    if d6 >= 0.0 && d5 <= d6 {
        return b3TrianglePoint(point: c, feature: b3_featureVertex3)
    }

    // Check if P lies in edge region AC
    let vb = d5 * d2 - d1 * d6
    if vb <= 0.0 && d2 >= 0.0 && d6 <= 0.0 {
        let t = d2 / (d2 - d6)
        return b3TrianglePoint(point: b3MulAdd(a, t, ac), feature: b3_featureEdge3)
    }

    // Check if P lies in edge region of BC
    let va = d3 * d6 - d5 * d4
    if va <= 0.0 && d4 >= d3 && d5 >= d6 {
        let bc = b3Sub(c, b)

        let t = (d4 - d3) / ((d4 - d3) + (d5 - d6))
        return b3TrianglePoint(point: b3MulAdd(b, t, bc), feature: b3_featureEdge2)
    }

    // P inside face region ABC
    let t1 = vb / (va + vb + vc)
    let t2 = vc / (va + vb + vc)

    var q = b3MulAdd(a, t1, ab)
    q = b3MulAdd(q, t2, ac)
    return b3TrianglePoint(point: q, feature: b3_featureTriangleFace)
}

func b3SphereInertia(_ mass: Float, _ radius: Float) -> b3Matrix3 {
    let i = 0.4 * mass * radius * radius
    return b3MakeDiagonalMatrix(i, i, i)
}

func b3CylinderInertia(_ mass: Float, _ radius: Float, _ height: Float) -> b3Matrix3 {
    let ixx = mass * (3 * radius * radius + height * height) / 12.0
    let iyy = 0.5 * mass * radius * radius
    return b3MakeDiagonalMatrix(ixx, iyy, ixx)
}

func b3BoxInertia(_ mass: Float, _ min: b3Vec3, _ max: b3Vec3) -> b3Matrix3 {
    let delta = b3Sub(max, min)
    let ixx = mass * (delta.y * delta.y + delta.z * delta.z) / 12.0
    let iyy = mass * (delta.x * delta.x + delta.z * delta.z) / 12.0
    let izz = mass * (delta.x * delta.x + delta.y * delta.y) / 12.0

    return b3MakeDiagonalMatrix(ixx, iyy, izz)
}

/// Get the inertia tensor of an offset point.
/// https://en.wikipedia.org/wiki/Parallel_axis_theorem
public func b3Steiner(_ mass: Float, _ origin: b3Vec3) -> b3Matrix3 {
    // Usage: Io = Ic + Is and Ic = Io - Is
    let ixx = mass * (origin.y * origin.y + origin.z * origin.z)
    let iyy = mass * (origin.x * origin.x + origin.z * origin.z)
    let izz = mass * (origin.x * origin.x + origin.y * origin.y)
    let ixy = -mass * origin.x * origin.y
    let ixz = -mass * origin.x * origin.z
    let iyz = -mass * origin.y * origin.z

    // Write
    var out = b3Matrix3()
    out.cx.x = ixx
    out.cy.x = ixy
    out.cz.x = ixz
    out.cx.y = ixy
    out.cy.y = iyy
    out.cz.y = iyz
    out.cx.z = ixz
    out.cy.z = iyz
    out.cz.z = izz

    return out
}

/// Validate ray cast input data (NaN, etc)
public func b3IsValidRay(_ input: b3RayCastInput) -> Bool {
    let isValid = b3IsValidVec3(input.origin) && b3IsValidVec3(input.translation) && b3IsValidFloat(input.maxFraction)
        && 0.0 <= input.maxFraction && input.maxFraction < B3_HUGE
    return isValid
}
