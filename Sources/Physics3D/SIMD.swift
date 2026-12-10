//
//  SIMD.swift
//  Physics3D
//
//  Box3D's simd.h, simd_neon.h and simd.c: the 4-wide float, the wide vec3,
//  the 3-float `b3V32` and the vectorized AABB helpers of the dynamic tree.
//  SPDX-FileCopyrightText: 2026 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  `b3FloatW4` is a struct of four floats, every operation lane by lane, in
//  plain Swift that builds anywhere (Embedded Swift and wasm32 included).
//  Box3D's arm64 library runs simd_neon.h, so each operation gives the bits
//  of its NEON instruction:
//
//  - `b3MinW4` and `b3MaxW4` are AArch64's FMIN and FMAX (`vminq_f32`,
//    `vmaxq_f32`): a NaN in either lane gives a NaN, and -0 is less than
//    +0. The scalar build's `a < b ? a : b` differs on both. So do the AABB
//    unions (`b3UnionAABBV`), which are `vminq_f32`/`vmaxq_f32` too.
//  - A comparison gives an all-ones lane (`0xFFFFFFFF`, a NaN) or a zero
//    lane, as `vcgtq_f32` does; and, or and and-not are bitwise; a blend is
//    `vbslq_f32`, a bitwise select; `b3MoveMaskW4` reads sign bits.
//  - `b3AbsW4` clears the sign bit (`vabsq_f32`) and `b3NegW4` flips it
//    (`vnegq_f32`), NaNs included.
//  - `b3MulAddW4` is a multiply, rounded, then an add: Box3D's
//    `vaddq_f32(a, vmulq_f32(b, c))`, never a fused multiply-add.
//
//  Box3D's `b3V32` on arm64 is the portable struct of three floats with C's
//  scalar `<` and `>` (simd.h's `#if !defined( B3_SIMD_SSE2 )` branch), and
//  is ported as that.
//
//  The AVX2 (8-wide) build isn't ported: `b3GetSIMDWidth` is always 4.
//

// MARK: Wide float

/// wide float holds 4 numbers
public struct b3FloatW4: Sendable {
    public var x: Float
    public var y: Float
    public var z: Float
    public var w: Float

    @inline(__always)
    public init(x: Float = 0, y: Float = 0, z: Float = 0, w: Float = 0) {
        self.x = x
        self.y = y
        self.z = z
        self.w = w
    }

    /// A lane, as C reads a wide float through a `float*`.
    public subscript(lane: Int32) -> Float {
        @inline(__always) get {
            switch lane {
            case 0: return x
            case 1: return y
            case 2: return z
            default: return w
            }
        }
        @inline(__always) set {
            switch lane {
            case 0: x = newValue
            case 1: y = newValue
            case 2: z = newValue
            default: w = newValue
            }
        }
    }
}

/// An all-ones lane: a true comparison.
@inline(__always)
func b3MaskLane(_ condition: Bool) -> Float {
    Float(bitPattern: condition ? 0xFFFF_FFFF : 0)
}

/// AArch64's FMIN, which `vminq_f32` is: a NaN operand gives a NaN, the
/// first one quieted if either is signaling, and -0 is less than +0.
@inline(__always)
func b3NeonMin(_ a: Float, _ b: Float) -> Float {
    if a.isNaN || b.isNaN {
        return b3NeonNaN(a, b)
    }
    if a == b {
        // Equal and different bits only for zeros of opposite signs.
        return a.sign == .minus ? a : b
    }
    return a < b ? a : b
}

/// AArch64's FMAX, which `vmaxq_f32` is: a NaN operand gives a NaN, and +0
/// is greater than -0.
@inline(__always)
func b3NeonMax(_ a: Float, _ b: Float) -> Float {
    if a.isNaN || b.isNaN {
        return b3NeonNaN(a, b)
    }
    if a == b {
        return a.sign == .minus ? b : a
    }
    return a > b ? a : b
}

/// AArch64's FPProcessNaNs, with default NaN off as on Apple platforms and
/// Linux: a signaling NaN first, quieted, then a quiet one, first operand
/// first.
@inline(__always)
func b3NeonNaN(_ a: Float, _ b: Float) -> Float {
    let quietBit: UInt32 = 0x0040_0000
    if a.isSignalingNaN {
        return Float(bitPattern: a.bitPattern | quietBit)
    }
    if b.isSignalingNaN {
        return Float(bitPattern: b.bitPattern | quietBit)
    }
    return a.isNaN ? a : b
}

@inline(__always)
func b3ZeroW4() -> b3FloatW4 {
    b3FloatW4(x: 0.0, y: 0.0, z: 0.0, w: 0.0)
}

@inline(__always)
func b3SplatW4(_ scalar: Float) -> b3FloatW4 {
    b3FloatW4(x: scalar, y: scalar, z: scalar, w: scalar)
}

@inline(__always)
func b3SetW4(_ a: Float, _ b: Float, _ c: Float, _ d: Float) -> b3FloatW4 {
    b3FloatW4(x: a, y: b, z: c, w: d)
}

@inline(__always)
func b3LoadW4(_ data: UnsafePointer<Float>) -> b3FloatW4 {
    b3FloatW4(x: data[0], y: data[1], z: data[2], w: data[3])
}

@inline(__always)
func b3StoreW4(_ data: UnsafeMutablePointer<Float>, _ a: b3FloatW4) {
    data[0] = a.x
    data[1] = a.y
    data[2] = a.z
    data[3] = a.w
}

/// `vnegq_f32`: flips the sign bit.
@inline(__always)
func b3NegW4(_ a: b3FloatW4) -> b3FloatW4 {
    let sign: UInt32 = 0x8000_0000
    return b3FloatW4(
        x: Float(bitPattern: a.x.bitPattern ^ sign), y: Float(bitPattern: a.y.bitPattern ^ sign),
        z: Float(bitPattern: a.z.bitPattern ^ sign), w: Float(bitPattern: a.w.bitPattern ^ sign)
    )
}

/// `vabsq_f32`: clears the sign bit.
@inline(__always)
func b3AbsW4(_ a: b3FloatW4) -> b3FloatW4 {
    let mask: UInt32 = 0x7FFF_FFFF
    return b3FloatW4(
        x: Float(bitPattern: a.x.bitPattern & mask), y: Float(bitPattern: a.y.bitPattern & mask),
        z: Float(bitPattern: a.z.bitPattern & mask), w: Float(bitPattern: a.w.bitPattern & mask)
    )
}

@inline(__always)
func b3AddW4(_ a: b3FloatW4, _ b: b3FloatW4) -> b3FloatW4 {
    b3FloatW4(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z, w: a.w + b.w)
}

@inline(__always)
func b3SubW4(_ a: b3FloatW4, _ b: b3FloatW4) -> b3FloatW4 {
    b3FloatW4(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z, w: a.w - b.w)
}

@inline(__always)
func b3MulW4(_ a: b3FloatW4, _ b: b3FloatW4) -> b3FloatW4 {
    b3FloatW4(x: a.x * b.x, y: a.y * b.y, z: a.z * b.z, w: a.w * b.w)
}

@inline(__always)
func b3DivW4(_ a: b3FloatW4, _ b: b3FloatW4) -> b3FloatW4 {
    b3FloatW4(x: a.x / b.x, y: a.y / b.y, z: a.z / b.z, w: a.w / b.w)
}

@inline(__always)
func b3SqrtW4(_ a: b3FloatW4) -> b3FloatW4 {
    b3FloatW4(x: a.x.squareRoot(), y: a.y.squareRoot(), z: a.z.squareRoot(), w: a.w.squareRoot())
}

/// a + b * c, the multiply rounded before the add. Cannot use real FMA
/// because it doesn't match the non-SIMD path.
@inline(__always)
func b3MulAddW4(_ a: b3FloatW4, _ b: b3FloatW4, _ c: b3FloatW4) -> b3FloatW4 {
    b3FloatW4(x: a.x + b.x * c.x, y: a.y + b.y * c.y, z: a.z + b.z * c.z, w: a.w + b.w * c.w)
}

/// `vminq_f32`.
@inline(__always)
func b3MinW4(_ a: b3FloatW4, _ b: b3FloatW4) -> b3FloatW4 {
    b3FloatW4(x: b3NeonMin(a.x, b.x), y: b3NeonMin(a.y, b.y), z: b3NeonMin(a.z, b.z), w: b3NeonMin(a.w, b.w))
}

/// `vmaxq_f32`.
@inline(__always)
func b3MaxW4(_ a: b3FloatW4, _ b: b3FloatW4) -> b3FloatW4 {
    b3FloatW4(x: b3NeonMax(a.x, b.x), y: b3NeonMax(a.y, b.y), z: b3NeonMax(a.z, b.z), w: b3NeonMax(a.w, b.w))
}

@inline(__always)
func b3AndW4(_ a: b3FloatW4, _ b: b3FloatW4) -> b3FloatW4 {
    b3FloatW4(
        x: Float(bitPattern: a.x.bitPattern & b.x.bitPattern), y: Float(bitPattern: a.y.bitPattern & b.y.bitPattern),
        z: Float(bitPattern: a.z.bitPattern & b.z.bitPattern), w: Float(bitPattern: a.w.bitPattern & b.w.bitPattern)
    )
}

@inline(__always)
func b3OrW4(_ a: b3FloatW4, _ b: b3FloatW4) -> b3FloatW4 {
    b3FloatW4(
        x: Float(bitPattern: a.x.bitPattern | b.x.bitPattern), y: Float(bitPattern: a.y.bitPattern | b.y.bitPattern),
        z: Float(bitPattern: a.z.bitPattern | b.z.bitPattern), w: Float(bitPattern: a.w.bitPattern | b.w.bitPattern)
    )
}

/// a & ~b
@inline(__always)
func b3AndNotW4(_ a: b3FloatW4, _ b: b3FloatW4) -> b3FloatW4 {
    b3FloatW4(
        x: Float(bitPattern: a.x.bitPattern & ~b.x.bitPattern), y: Float(bitPattern: a.y.bitPattern & ~b.y.bitPattern),
        z: Float(bitPattern: a.z.bitPattern & ~b.z.bitPattern), w: Float(bitPattern: a.w.bitPattern & ~b.w.bitPattern)
    )
}

/// An all-ones lane where either index is zero.
@inline(__always)
func b3SoftMaskW4(_ indexA: UnsafePointer<Int32>, _ indexB: UnsafePointer<Int32>) -> b3FloatW4 {
    b3FloatW4(
        x: b3MaskLane(indexA[0] == 0 || indexB[0] == 0), y: b3MaskLane(indexA[1] == 0 || indexB[1] == 0),
        z: b3MaskLane(indexA[2] == 0 || indexB[2] == 0), w: b3MaskLane(indexA[3] == 0 || indexB[3] == 0)
    )
}

@inline(__always)
func b3GreaterThanW4(_ a: b3FloatW4, _ b: b3FloatW4) -> b3FloatW4 {
    b3FloatW4(x: b3MaskLane(a.x > b.x), y: b3MaskLane(a.y > b.y), z: b3MaskLane(a.z > b.z), w: b3MaskLane(a.w > b.w))
}

@inline(__always)
func b3LessThanW4(_ a: b3FloatW4, _ b: b3FloatW4) -> b3FloatW4 {
    b3FloatW4(x: b3MaskLane(a.x < b.x), y: b3MaskLane(a.y < b.y), z: b3MaskLane(a.z < b.z), w: b3MaskLane(a.w < b.w))
}

@inline(__always)
func b3EqualsW4(_ a: b3FloatW4, _ b: b3FloatW4) -> b3FloatW4 {
    b3FloatW4(x: b3MaskLane(a.x == b.x), y: b3MaskLane(a.y == b.y), z: b3MaskLane(a.z == b.z), w: b3MaskLane(a.w == b.w))
}

/// Are all lanes equal to zero (either sign)?
@inline(__always)
func b3AllZeroW4(_ a: b3FloatW4) -> Bool {
    a.x == 0.0 && a.y == 0.0 && a.z == 0.0 && a.w == 0.0
}

/// Is any bit of the mask set?
@inline(__always)
func b3AnyTrueW4(_ mask: b3FloatW4) -> Bool {
    (mask.x.bitPattern | mask.y.bitPattern | mask.z.bitPattern | mask.w.bitPattern) != 0
}

/// The lanes' sign bits, lane 0 in bit 0.
@inline(__always)
func b3MoveMaskW4(_ mask: b3FloatW4) -> Int32 {
    Int32(bitPattern: (mask.x.bitPattern >> 31) | (mask.y.bitPattern >> 31) << 1 | (mask.z.bitPattern >> 31) << 2 | (mask.w.bitPattern >> 31) << 3)
}

/// component-wise returns mask ? b : a, as `vbslq_f32`: a bitwise select.
@inline(__always)
func b3BlendW4(_ a: b3FloatW4, _ b: b3FloatW4, _ mask: b3FloatW4) -> b3FloatW4 {
    @inline(__always)
    func select(_ a: Float, _ b: Float, _ m: Float) -> Float {
        Float(bitPattern: (m.bitPattern & b.bitPattern) | (~m.bitPattern & a.bitPattern))
    }
    return b3FloatW4(x: select(a.x, b.x, mask.x), y: select(a.y, b.y, mask.y), z: select(a.z, b.z, mask.z), w: select(a.w, b.w, mask.w))
}

/// Replaces the low `bitCount` bits of each lane with its index: `baseIndex`
/// plus the lane.
@inline(__always)
func b3EmbedIndexW4(_ value: b3FloatW4, _ baseIndex: Int32, _ bitCount: Int32) -> b3FloatW4 {
    let mask: UInt32 = (1 << UInt32(bitCount)) &- 1
    @inline(__always)
    func embed(_ v: Float, _ lane: Int32) -> Float {
        Float(bitPattern: (v.bitPattern & ~mask) | UInt32(bitPattern: baseIndex &+ lane))
    }
    return b3FloatW4(x: embed(value.x, 0), y: embed(value.y, 1), z: embed(value.z, 2), w: embed(value.w, 3))
}

/// The low `bitCount` bits of the least lane, as NEON reduces it:
/// `vmin_f32` of the low and high halves, then `vpmin_f32`.
@inline(__always)
func b3MinIndexW4(_ a: b3FloatW4, _ bitCount: Int32) -> Int32 {
    let m0 = b3NeonMin(a.x, a.z)
    let m1 = b3NeonMin(a.y, a.w)
    let m = b3NeonMin(m0, m1)
    let bits = m.bitPattern
    return Int32(bitPattern: bits & ((1 << UInt32(bitCount)) &- 1))
}

/// Transpose four rows into four columns.
@inline(__always)
func b3TransposeW4(
    _ r0: b3FloatW4, _ r1: b3FloatW4, _ r2: b3FloatW4, _ r3: b3FloatW4,
    _ c0: inout b3FloatW4, _ c1: inout b3FloatW4, _ c2: inout b3FloatW4, _ c3: inout b3FloatW4
) {
    let t0 = b3FloatW4(x: r0.x, y: r2.x, z: r0.y, w: r2.y)
    let t1 = b3FloatW4(x: r1.x, y: r3.x, z: r1.y, w: r3.y)
    let t2 = b3FloatW4(x: r0.z, y: r2.z, z: r0.w, w: r2.w)
    let t3 = b3FloatW4(x: r1.z, y: r3.z, z: r1.w, w: r3.w)
    c0 = b3FloatW4(x: t0.x, y: t1.x, z: t0.y, w: t1.y)
    c1 = b3FloatW4(x: t0.z, y: t1.z, z: t0.w, w: t1.w)
    c2 = b3FloatW4(x: t2.x, y: t3.x, z: t2.y, w: t3.y)
    c3 = b3FloatW4(x: t2.z, y: t3.z, z: t2.w, w: t3.w)
}

@inline(__always)
func b3Atan2W4(_ y: b3FloatW4, _ x: b3FloatW4) -> b3FloatW4 {
    let zero = b3ZeroW4()
    let ax = b3AbsW4(x)
    let ay = b3AbsW4(y)
    let mx = b3MaxW4(ay, ax)
    let mn = b3MinW4(ay, ax)
    let a = b3DivW4(mn, mx)

    let s = b3MulW4(a, a)
    let c = b3MulW4(s, a)
    let q = b3MulW4(s, s)
    var r = b3MulAddW4(b3SplatW4(0.18681418), b3SplatW4(0.024840285), q)
    let t = b3SubW4(b3MulW4(b3SplatW4(-0.094097948), q), b3SplatW4(0.33213072))
    r = b3MulAddW4(t, r, s)
    r = b3MulAddW4(a, r, c)

    r = b3BlendW4(r, b3SubW4(b3SplatW4(1.57079637), r), b3GreaterThanW4(ay, ax))
    r = b3BlendW4(r, b3SubW4(b3SplatW4(3.14159274), r), b3LessThanW4(x, zero))
    r = b3BlendW4(r, b3NegW4(r), b3LessThanW4(y, zero))

    return b3BlendW4(r, zero, b3EqualsW4(b3AddW4(ax, ay), zero))
}

// MARK: Wide vec3

/// Wide vec3
public struct b3Vec3W4: Sendable {
    public var X: b3FloatW4
    public var Y: b3FloatW4
    public var Z: b3FloatW4

    @inline(__always)
    public init(X: b3FloatW4 = b3FloatW4(), Y: b3FloatW4 = b3FloatW4(), Z: b3FloatW4 = b3FloatW4()) {
        self.X = X
        self.Y = Y
        self.Z = Z
    }
}

@inline(__always)
func b3LoadVW4(_ x: UnsafePointer<Float>, _ y: UnsafePointer<Float>, _ z: UnsafePointer<Float>) -> b3Vec3W4 {
    b3Vec3W4(X: b3LoadW4(x), Y: b3LoadW4(y), Z: b3LoadW4(z))
}

@inline(__always)
func b3StoreVW4(_ x: UnsafeMutablePointer<Float>, _ y: UnsafeMutablePointer<Float>, _ z: UnsafeMutablePointer<Float>, _ v: b3Vec3W4) {
    b3StoreW4(x, v.X)
    b3StoreW4(y, v.Y)
    b3StoreW4(z, v.Z)
}

@inline(__always)
func b3SplatVW4(_ v: b3Vec3) -> b3Vec3W4 {
    b3Vec3W4(X: b3SplatW4(v.x), Y: b3SplatW4(v.y), Z: b3SplatW4(v.z))
}

@inline(__always)
func b3NegVW4(_ a: b3Vec3W4) -> b3Vec3W4 {
    b3Vec3W4(X: b3NegW4(a.X), Y: b3NegW4(a.Y), Z: b3NegW4(a.Z))
}

// s * a
@inline(__always)
func b3MulSVW4(_ s: b3FloatW4, _ a: b3Vec3W4) -> b3Vec3W4 {
    b3Vec3W4(X: b3MulW4(s, a.X), Y: b3MulW4(s, a.Y), Z: b3MulW4(s, a.Z))
}

// a - s * b
@inline(__always)
func b3MulSubSVW4(_ a: b3Vec3W4, _ s: b3FloatW4, _ b: b3Vec3W4) -> b3Vec3W4 {
    b3Vec3W4(X: b3SubW4(a.X, b3MulW4(s, b.X)), Y: b3SubW4(a.Y, b3MulW4(s, b.Y)), Z: b3SubW4(a.Z, b3MulW4(s, b.Z)))
}

// a + s * b
@inline(__always)
func b3MulAddSVW4(_ a: b3Vec3W4, _ s: b3FloatW4, _ b: b3Vec3W4) -> b3Vec3W4 {
    b3Vec3W4(X: b3AddW4(a.X, b3MulW4(s, b.X)), Y: b3AddW4(a.Y, b3MulW4(s, b.Y)), Z: b3AddW4(a.Z, b3MulW4(s, b.Z)))
}

// a - b
@inline(__always)
func b3SubVW4(_ a: b3Vec3W4, _ b: b3Vec3W4) -> b3Vec3W4 {
    b3Vec3W4(X: b3SubW4(a.X, b.X), Y: b3SubW4(a.Y, b.Y), Z: b3SubW4(a.Z, b.Z))
}

// a + b
@inline(__always)
func b3AddVW4(_ a: b3Vec3W4, _ b: b3Vec3W4) -> b3Vec3W4 {
    b3Vec3W4(X: b3AddW4(a.X, b.X), Y: b3AddW4(a.Y, b.Y), Z: b3AddW4(a.Z, b.Z))
}

@inline(__always)
func b3DotW4(_ a: b3Vec3W4, _ b: b3Vec3W4) -> b3FloatW4 {
    b3AddW4(b3AddW4(b3MulW4(a.X, b.X), b3MulW4(a.Y, b.Y)), b3MulW4(a.Z, b.Z))
}

@inline(__always)
func b3CrossW4(_ a: b3Vec3W4, _ b: b3Vec3W4) -> b3Vec3W4 {
    var c = b3Vec3W4()
    c.X = b3SubW4(b3MulW4(a.Y, b.Z), b3MulW4(a.Z, b.Y))
    c.Y = b3SubW4(b3MulW4(a.Z, b.X), b3MulW4(a.X, b.Z))
    c.Z = b3SubW4(b3MulW4(a.X, b.Y), b3MulW4(a.Y, b.X))
    return c
}

// MARK: b3V32

// I don't expect the use case of b3V32 to benefit from Neon code.
// In particular the cross product is very complex in Neon.

/// Three floats, with C's scalar arithmetic and comparisons.
struct b3V32: Equatable {
    var x: Float
    var y: Float
    var z: Float

    @inline(__always)
    init(x: Float = 0, y: Float = 0, z: Float = 0) {
        self.x = x
        self.y = y
        self.z = z
    }
}

let b3_zeroV = b3V32(x: 0.0, y: 0.0, z: 0.0)
let b3_halfV = b3V32(x: 0.5, y: 0.5, z: 0.5)
let b3_oneV = b3V32(x: 1.0, y: 1.0, z: 1.0)

@inline(__always)
func b3AddV(_ a: b3V32, _ b: b3V32) -> b3V32 {
    b3V32(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z)
}

@inline(__always)
func b3SubV(_ a: b3V32, _ b: b3V32) -> b3V32 {
    b3V32(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z)
}

@inline(__always)
func b3MulV(_ a: b3V32, _ b: b3V32) -> b3V32 {
    b3V32(x: a.x * b.x, y: a.y * b.y, z: a.z * b.z)
}

@inline(__always)
func b3DivV(_ a: b3V32, _ b: b3V32) -> b3V32 {
    b3V32(x: a.x / b.x, y: a.y / b.y, z: a.z / b.z)
}

@inline(__always)
func b3NegV(_ a: b3V32) -> b3V32 {
    b3V32(x: -a.x, y: -a.y, z: -a.z)
}

// Unaligned loads are much faster on recent hardware with little to no penalty
@inline(__always)
func b3LoadV(_ src: UnsafePointer<Float>) -> b3V32 {
    b3V32(x: src[0], y: src[1], z: src[2])
}

/// `b3LoadV(&v.x)`: the three floats of a `b3Vec3`.
@inline(__always)
func b3LoadV(_ v: b3Vec3) -> b3V32 {
    b3V32(x: v.x, y: v.y, z: v.z)
}

@inline(__always)
func b3ZeroV() -> b3V32 {
    b3V32(x: 0.0, y: 0.0, z: 0.0)
}

@inline(__always)
func b3GetXV(_ a: b3V32) -> Float {
    a.x
}

@inline(__always)
func b3GetYV(_ a: b3V32) -> Float {
    a.y
}

@inline(__always)
func b3GetZV(_ a: b3V32) -> Float {
    a.z
}

@inline(__always)
func b3GetV(_ a: b3V32, _ index: Int32) -> Float {
    switch index {
    case 0: return a.x
    case 1: return a.y
    default: return a.z
    }
}

@inline(__always)
func b3SplatV(_ x: Float) -> b3V32 {
    b3V32(x: x, y: x, z: x)
}

@inline(__always)
func b3AbsV(_ a: b3V32) -> b3V32 {
    b3V32(
        x: a.x < 0.0 ? -a.x : a.x,
        y: a.y < 0.0 ? -a.y : a.y,
        z: a.z < 0.0 ? -a.z : a.z
    )
}

@inline(__always)
func b3MinV(_ a: b3V32, _ b: b3V32) -> b3V32 {
    b3V32(
        x: a.x < b.x ? a.x : b.x,
        y: a.y < b.y ? a.y : b.y,
        z: a.z < b.z ? a.z : b.z
    )
}

@inline(__always)
func b3MaxV(_ a: b3V32, _ b: b3V32) -> b3V32 {
    b3V32(
        x: a.x > b.x ? a.x : b.x,
        y: a.y > b.y ? a.y : b.y,
        z: a.z > b.z ? a.z : b.z
    )
}

@inline(__always)
func b3CrossV(_ a: b3V32, _ b: b3V32) -> b3V32 {
    var c = b3V32()
    c.x = a.y * b.z - a.z * b.y
    c.y = a.z * b.x - a.x * b.z
    c.z = a.x * b.y - a.y * b.x
    return c
}

@inline(__always)
func b3ModifiedCrossV(_ a: b3V32, _ b: b3V32) -> b3V32 {
    var c = b3V32()
    c.x = a.y * b.z + a.z * b.y
    c.y = a.z * b.x + a.x * b.z
    c.z = a.x * b.y + a.y * b.x
    return c
}

@inline(__always)
func b3AnyLess3V(_ a: b3V32, _ b: b3V32) -> Bool {
    a.x < b.x || a.y < b.y || a.z < b.z
}

@inline(__always)
func b3AnyLessEq3V(_ a: b3V32, _ b: b3V32) -> Bool {
    a.x <= b.x || a.y <= b.y || a.z <= b.z
}

@inline(__always)
func b3AnyGreater3V(_ a: b3V32, _ b: b3V32) -> Bool {
    a.x > b.x || a.y > b.y || a.z > b.z
}

@inline(__always)
func b3AllLessEq3V(_ a: b3V32, _ b: b3V32) -> Bool {
    a.x <= b.x && a.y <= b.y && a.z <= b.z
}

// MARK: simd.c

/// `B3_TRANSPOSE3` of the scalar branch.
@inline(__always)
func B3_TRANSPOSE3(_ C1: inout b3V32, _ C2: inout b3V32, _ C3: inout b3V32) {
    let temp1 = C1.y
    let temp2 = C1.z
    let temp3 = C2.z

    C1.y = C2.x
    C1.z = C3.x
    C2.z = C3.y

    C2.x = temp1
    C3.x = temp2
    C3.y = temp3
}

@inline(__always)
func b3SplatXV(_ a: b3V32) -> b3V32 {
    b3V32(x: a.x, y: a.x, z: a.x)
}

@inline(__always)
func b3SplatYV(_ a: b3V32) -> b3V32 {
    b3V32(x: a.y, y: a.y, z: a.y)
}

@inline(__always)
func b3SplatZV(_ a: b3V32) -> b3V32 {
    b3V32(x: a.z, y: a.z, z: a.z)
}

@inline(__always)
func b3AnyGreaterEq3V(_ a: b3V32, _ b: b3V32) -> Bool {
    a.x >= b.x || a.y >= b.y || a.z >= b.z
}

@inline(__always)
func b3Dot3V(_ a: b3V32, _ b: b3V32) -> b3V32 {
    let d = a.x * b.x + a.y * b.y + a.z * b.z
    return b3V32(x: d, y: d, z: d)
}

/// The SIMD width of the wide code. Box3D detects AVX2 on x86-64; the port
/// is 4 wide everywhere, as Box3D is on arm64.
func b3GetSIMDWidth() -> Int32 {
    4
}

/// Box3D asks for 8 only where AVX2 is available, which it never is here.
func b3SetSIMDWidth(_ width: Int32) {
    B3_ASSERT(width == 0 || width == 4 || width == 8)
}

@inline(__always)
func b3TestBoundsOverlap(_ nodeMin1: b3V32, _ nodeMax1: b3V32, _ nodeMin2: b3V32, _ nodeMax2: b3V32) -> Bool {
    let separation = b3MaxV(b3SubV(nodeMin2, nodeMax1), b3SubV(nodeMin1, nodeMax2))
    return b3AllLessEq3V(separation, b3_zeroV)
}

// Test a ray for edge separation with an AABB (Gino, p80).
@inline(__always)
func b3TestBoundsRayOverlap(_ nodeMin: b3V32, _ nodeMax: b3V32, _ rayStart: b3V32, _ rayDelta: b3V32) -> Bool {
    // Setup node
    let nodeCenter = b3MulV(b3_halfV, b3AddV(nodeMin, nodeMax))
    let nodeExtent = b3SubV(nodeMax, nodeCenter)

    // Setup ray
    let rayStart = b3SubV(rayStart, nodeCenter)

    // SAT: Edge separation
    let edgeSeparation = b3SubV(b3AbsV(b3CrossV(rayDelta, rayStart)), b3ModifiedCrossV(b3AbsV(rayDelta), nodeExtent))
    return b3AllLessEq3V(edgeSeparation, b3_zeroV)
}

func b3TestBoundsTriangleOverlap(_ nodeCenter: b3V32, _ nodeExtent: b3V32, _ vertex1: b3V32, _ vertex2: b3V32, _ vertex3: b3V32) -> Bool {
    let two = b3SplatV(2.0)

    // Setup triangle
    let vertex1 = b3SubV(vertex1, nodeCenter)
    let vertex2 = b3SubV(vertex2, nodeCenter)
    let vertex3 = b3SubV(vertex3, nodeCenter)

    // Face separation
    let triangleMin = b3MinV(vertex1, b3MinV(vertex2, vertex3))
    let triangleMax = b3MaxV(vertex1, b3MaxV(vertex2, vertex3))

    let separation1 = b3SubV(triangleMin, nodeExtent)
    let separation2 = b3AddV(triangleMax, nodeExtent)

    let faceSeparation = b3MaxV(separation1, b3NegV(separation2))
    if b3AnyGreater3V(faceSeparation, b3_zeroV) {
        return false
    }

    // SAT: Face separation
    let edge1 = b3SubV(vertex2, vertex1)
    let edge2 = b3SubV(vertex3, vertex2)
    let edge3 = b3SubV(vertex1, vertex3)

    let normal = b3CrossV(edge1, edge2)

    let triangleSeparation = b3SubV(b3AbsV(b3Dot3V(normal, vertex1)), b3Dot3V(b3AbsV(normal), nodeExtent))
    if b3AnyGreater3V(triangleSeparation, b3_zeroV) {
        return false
    }

    // SAT: Edge separation
    let edgeSeparation1 = b3SubV(
        b3SubV(b3AbsV(b3CrossV(edge1, b3AddV(vertex1, vertex3))), b3AbsV(b3CrossV(edge1, edge3))),
        b3MulV(two, b3ModifiedCrossV(b3AbsV(edge1), nodeExtent))
    )
    if b3AnyGreater3V(edgeSeparation1, b3_zeroV) {
        return false
    }

    let edgeSeparation2 = b3SubV(
        b3SubV(b3AbsV(b3CrossV(edge2, b3AddV(vertex1, vertex2))), b3AbsV(b3CrossV(edge2, edge1))),
        b3MulV(two, b3ModifiedCrossV(b3AbsV(edge2), nodeExtent))
    )
    if b3AnyGreater3V(edgeSeparation2, b3_zeroV) {
        return false
    }

    let edgeSeparation3 = b3SubV(
        b3SubV(b3AbsV(b3CrossV(edge3, b3AddV(vertex2, vertex3))), b3AbsV(b3CrossV(edge3, edge2))),
        b3MulV(two, b3ModifiedCrossV(b3AbsV(edge3), nodeExtent))
    )
    if b3AnyGreater3V(edgeSeparation3, b3_zeroV) {
        return false
    }

    return true
}

func b3IntersectRayTriangle(_ rayStart: b3V32, _ rayDelta: b3V32, _ vertex1: b3V32, _ vertex2: b3V32, _ vertex3: b3V32) -> Float {
    // Test if ray intersects this triangle sharing same calculations for each triangle
    do {
        let edge1 = b3SubV(vertex3, vertex2)
        let edge2 = b3SubV(vertex1, vertex3)
        let edge3 = b3SubV(vertex2, vertex1)

        let midPoint1 = b3MulV(b3_halfV, b3AddV(vertex2, vertex3))
        let midPoint2 = b3MulV(b3_halfV, b3AddV(vertex3, vertex1))
        let midPoint3 = b3MulV(b3_halfV, b3AddV(vertex1, vertex2))

        var normal1 = b3CrossV(edge1, b3SubV(midPoint1, rayStart))
        var normal2 = b3CrossV(edge2, b3SubV(midPoint2, rayStart))
        var normal3 = b3CrossV(edge3, b3SubV(midPoint3, rayStart))
        B3_TRANSPOSE3(&normal1, &normal2, &normal3)

        let rayDeltaX = b3SplatXV(rayDelta)
        let rayDeltaY = b3SplatYV(rayDelta)
        let rayDeltaZ = b3SplatZV(rayDelta)

        let volumes = b3AddV(b3AddV(b3MulV(normal1, rayDeltaX), b3MulV(normal2, rayDeltaY)), b3MulV(normal3, rayDeltaZ))
        if b3AnyLess3V(volumes, b3_zeroV) {
            return 1.0
        }
    }

    // Compute intersection with triangle plane
    let edge1 = b3SubV(vertex2, vertex1)
    let edge2 = b3SubV(vertex3, vertex1)
    let normal = b3CrossV(edge1, edge2)

    let denominator = b3Dot3V(normal, rayDelta)
    if b3AnyGreaterEq3V(denominator, b3_zeroV) {
        return 1.0
    }

    var lambda = b3DivV(b3Dot3V(normal, b3SubV(vertex1, rayStart)), denominator)
    if b3AnyLessEq3V(lambda, b3_zeroV) {
        return 1.0
    }

    lambda = b3MinV(lambda, b3_oneV)
    return b3GetXV(lambda)
}

// MARK: Vectorized AABB (simd_neon.h)

/// NEON's `b3AABBV` holds two `float32x4_t`, lower and upper, the fourth
/// lane unused; its loads, stores and overlap tests touch only the six
/// bounds. So here it is the AABB itself, with NEON's min and max for the
/// union.
typealias b3AABBV = b3AABB

@inline(__always)
func b3LoadAABBV(_ aabb: b3AABB) -> b3AABBV {
    aabb
}

/// `vcleq_f32` of lower against upper both ways, on three lanes.
@inline(__always)
func b3OverlapAABBV(_ a: b3AABBV, _ b: b3AABBV) -> Bool {
    a.lowerBound.x <= b.upperBound.x && a.lowerBound.y <= b.upperBound.y && a.lowerBound.z <= b.upperBound.z
        && b.lowerBound.x <= a.upperBound.x && b.lowerBound.y <= a.upperBound.y && b.lowerBound.z <= a.upperBound.z
}

@inline(__always)
func b3OverlapNode(_ av: b3AABBV, _ node: UnsafePointer<b3TreeNode>) -> Bool {
    b3OverlapAABBV(av, b3LoadAABBV(node.pointee.aabb))
}

@inline(__always)
func b3OverlapV(_ a: b3AABB, _ b: b3AABB) -> Bool {
    b3OverlapAABBV(b3LoadAABBV(a), b3LoadAABBV(b))
}

/// `vminq_f32` of the lower bounds and `vmaxq_f32` of the upper bounds.
@inline(__always)
func b3UnionAABBV(_ a: b3AABBV, _ b: b3AABBV) -> b3AABBV {
    b3AABB(
        lowerBound: b3Vec3(x: b3NeonMin(a.lowerBound.x, b.lowerBound.x), y: b3NeonMin(a.lowerBound.y, b.lowerBound.y), z: b3NeonMin(a.lowerBound.z, b.lowerBound.z)),
        upperBound: b3Vec3(x: b3NeonMax(a.upperBound.x, b.upperBound.x), y: b3NeonMax(a.upperBound.y, b.upperBound.y), z: b3NeonMax(a.upperBound.z, b.upperBound.z))
    )
}

/// The union of a sibling pair: `pair[0]` and `pair[1]`.
@inline(__always)
func b3UnionPairV(_ pair: UnsafePointer<b3TreeNode>) -> b3AABBV {
    b3UnionAABBV(b3LoadAABBV(pair[0].aabb), b3LoadAABBV(pair[1].aabb))
}

@inline(__always)
func b3StoreAABBV(_ aabb: inout b3AABB, _ value: b3AABBV, _ condition: Bool) {
    if condition {
        aabb = value
    }
}

@inline(__always)
func b3UnionV(_ a: b3AABB, _ b: b3AABB) -> b3AABB {
    var result = b3AABB()
    b3StoreAABBV(&result, b3UnionAABBV(b3LoadAABBV(a), b3LoadAABBV(b)), true)
    return result
}
