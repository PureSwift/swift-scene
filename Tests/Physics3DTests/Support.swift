//
//  Support.swift
//  Physics3DTests
//

@testable import Physics3D

/// A seeded generator, so a failure names the case that failed and runs
/// the same again. xorshift64*.
struct Random {

    var state: UInt64

    init(seed: UInt64) {
        state = seed == 0 ? 0x9e37_79b9_7f4a_7c15 : seed
    }

    mutating func next() -> UInt64 {
        state ^= state >> 12
        state ^= state << 25
        state ^= state >> 27
        return state &* 0x2545_f491_4f6c_dd1d
    }

    /// Floats arithmetic and comparisons treat specially: zeros of both
    /// signs, quiet NaNs of both signs, infinities and subnormals.
    static let quietSpecials: [Float] = [
        0.0, -0.0, .nan, -.nan, Float(bitPattern: 0x7FC1_2345), .infinity, -.infinity, 1.0e-40, -1.0e-40, 1.0, -1.0,
    ]

    /// `quietSpecials` and signaling NaNs, for the wide float's bit-level
    /// operations. Not for arithmetic or comparisons: LLVM's optimizer
    /// assumes no signaling NaNs (it turns `a > c || b > c` into
    /// `fmaxnm(a, b) > c`, which differs on one), in Swift and C alike.
    static let specials: [Float] = quietSpecials + [.signalingNaN, -.signalingNaN]

    /// A float in `range`, or one time in eight with `special`, one of
    /// `quietSpecials`, or with `signaling`, of `specials`.
    mutating func float(_ range: ClosedRange<Float>, special: Bool = false, signaling: Bool = false) -> Float {
        if (special || signaling) && next() % 8 == 0 {
            let values = signaling ? Random.specials : Random.quietSpecials
            return values[Int(next() % UInt64(values.count))]
        }
        let unit = Float(next() >> 40) / Float(1 << 24)
        return range.lowerBound + unit * (range.upperBound - range.lowerBound)
    }

    mutating func int(_ range: ClosedRange<Int>) -> Int {
        range.lowerBound + Int(next() % UInt64(range.count))
    }

    mutating func int32(_ range: ClosedRange<Int>) -> Int32 {
        Int32(int(range))
    }

    mutating func bool() -> Bool {
        next() & 1 == 1
    }

    mutating func vec2(_ range: ClosedRange<Float>, special: Bool = false) -> b3Vec2 {
        b3Vec2(x: float(range, special: special), y: float(range, special: special))
    }

    mutating func vec3(_ range: ClosedRange<Float>, special: Bool = false) -> b3Vec3 {
        b3Vec3(x: float(range, special: special), y: float(range, special: special), z: float(range, special: special))
    }

    /// A unit vector.
    mutating func unitVec3() -> b3Vec3 {
        while true {
            let v = vec3(-1 ... 1)
            if b3LengthSquared(v) > 0.01 {
                let n = b3Normalize(v)
                if b3IsNormalized(n) {
                    return n
                }
            }
        }
    }

    /// A unit quaternion.
    mutating func quat() -> b3Quat {
        while true {
            let q = b3Quat(v: vec3(-1 ... 1), s: float(-1 ... 1))
            if b3DotQuat(q, q) > 0.01 {
                let n = b3NormalizeQuat(q)
                if b3IsNormalizedQuat(n) {
                    return n
                }
            }
        }
    }

    mutating func transform(_ range: ClosedRange<Float>) -> b3Transform {
        b3Transform(p: vec3(range), q: quat())
    }

    mutating func mat2(_ range: ClosedRange<Float>) -> b3Matrix2 {
        b3Matrix2(cx: vec2(range), cy: vec2(range))
    }

    mutating func mat3(_ range: ClosedRange<Float>) -> b3Matrix3 {
        b3Matrix3(cx: vec3(range), cy: vec3(range), cz: vec3(range))
    }

    /// A box with its lower bound below its upper bound.
    mutating func aabb(_ range: ClosedRange<Float>) -> b3AABB {
        let a = vec3(range)
        let b = vec3(range)
        return b3AABB(lowerBound: b3Min(a, b), upperBound: b3Max(a, b))
    }

    mutating func plane(_ range: ClosedRange<Float>) -> b3Plane {
        b3Plane(normal: unitVec3(), offset: float(range))
    }

    mutating func segmentResult() -> b3SegmentDistanceResult {
        b3SegmentDistanceResult(point1: vec3(-8 ... 8), fraction1: float(-0.5 ... 1.5), point2: vec3(-8 ... 8), fraction2: float(-0.5 ... 1.5))
    }

    mutating func v32(_ range: ClosedRange<Float>, special: Bool = false) -> b3V32 {
        b3V32(x: float(range, special: special), y: float(range, special: special), z: float(range, special: special))
    }

    mutating func w4(_ range: ClosedRange<Float>) -> b3FloatW4 {
        b3FloatW4(x: float(range, signaling: true), y: float(range, signaling: true), z: float(range, signaling: true), w: float(range, signaling: true))
    }

    /// A lane mask: each lane all ones or zero.
    mutating func mask() -> b3FloatW4 {
        b3FloatW4(x: b3MaskLane(bool()), y: b3MaskLane(bool()), z: b3MaskLane(bool()), w: b3MaskLane(bool()))
    }

    mutating func vec3w4(_ range: ClosedRange<Float>) -> b3Vec3W4 {
        b3Vec3W4(X: w4(range), Y: w4(range), Z: w4(range))
    }
}

/// The bytes of a value, for comparing a Physics3D result with Box3D's bit
/// for bit.
func bytes<T>(_ value: T) -> [UInt8] {
    withUnsafeBytes(of: value) { Array($0) }
}

/// Whether two values are the same bits, with a nan equal to any nan.
func same(_ a: Float, _ b: Float) -> Bool {
    a.bitPattern == b.bitPattern || (a.isNaN && b.isNaN)
}

/// Whether two values are the same bits, 32-bit word by word, with a NaN
/// word equal to any NaN word: which NaN an operation passes on depends on
/// its operands' order, which an optimizer may swap, in Swift and C alike.
/// Values whose size isn't a multiple of 4 are compared byte by byte. Only
/// the bytes both have are compared: Swift leaves a struct's tail padding
/// out of its size (`b3Filter`, `b3RayResult`) where C counts it, and C's
/// padding is uninitialised.
func sameWords<A, B>(_ a: A, _ b: B) -> Bool {
    var x = bytes(a)
    var y = bytes(b)
    let count = min(x.count, y.count)
    guard max(x.count, y.count) - count < max(MemoryLayout<A>.alignment, MemoryLayout<B>.alignment) else {
        return false
    }
    x.removeLast(x.count - count)
    y.removeLast(y.count - count)
    guard x.count % 4 == 0 else {
        return x == y
    }
    for i in stride(from: 0, to: x.count, by: 4) {
        let u = UInt32(x[i]) | UInt32(x[i + 1]) << 8 | UInt32(x[i + 2]) << 16 | UInt32(x[i + 3]) << 24
        let v = UInt32(y[i]) | UInt32(y[i + 1]) << 8 | UInt32(y[i + 2]) << 16 | UInt32(y[i + 3]) << 24
        if u != v && !(Float(bitPattern: u).isNaN && Float(bitPattern: v).isNaN) {
            return false
        }
    }
    return true
}
