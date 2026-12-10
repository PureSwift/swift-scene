//
//  MathFunctionsTests+Generated.swift
//  Physics3DTests
//
//  Generated: each of Box3D's math_functions.h, math_functions.c, math_internal.h and ctz.h,
//  over random inputs, against Physics3D's, bit for bit: the wide float's
//  bit-level operations to the NaN, the rest with any NaN equal to any
//  other. Box3D's static inline functions are called through their `b3x_`
//  wrappers.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

extension MathFunctionsTests {

    @Test func b3MinIntIsBox3Ds() {
        var r = Random(seed: 78686)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Int32 = r.int32(-8 ... 8)
            let b: Int32 = r.int32(-8 ... 8)
            let ours = Physics3D.b3MinInt(a, b)
            let theirs = CBox3DInternal.b3x_MinInt(a, b)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MinInt")
    }

    @Test func b3MaxIntIsBox3Ds() {
        var r = Random(seed: 53440)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Int32 = r.int32(-8 ... 8)
            let b: Int32 = r.int32(-8 ... 8)
            let ours = Physics3D.b3MaxInt(a, b)
            let theirs = CBox3DInternal.b3x_MaxInt(a, b)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MaxInt")
    }

    @Test func b3ClampIntIsBox3Ds() {
        var r = Random(seed: 90128)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Int32 = r.int32(-8 ... 8)
            let lower: Int32 = r.int32(-8 ... 8)
            let upper: Int32 = r.int32(-8 ... 8)
            let ours = Physics3D.b3ClampInt(a, lower, upper)
            let theirs = CBox3DInternal.b3x_ClampInt(a, lower, upper)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3ClampInt")
    }

    @Test func b3AbsFloatIsBox3Ds() {
        var r = Random(seed: 16593)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Float = r.float(-8 ... 8, special: true)
            let ours = Physics3D.b3AbsFloat(a)
            let theirs = CBox3DInternal.b3x_AbsFloat(a)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3AbsFloat")
    }

    @Test func b3MinFloatIsBox3Ds() {
        var r = Random(seed: 8257)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Float = r.float(-8 ... 8, special: true)
            let b: Float = r.float(-8 ... 8, special: true)
            let ours = Physics3D.b3MinFloat(a, b)
            let theirs = CBox3DInternal.b3x_MinFloat(a, b)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MinFloat")
    }

    @Test func b3MaxFloatIsBox3Ds() {
        var r = Random(seed: 64930)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Float = r.float(-8 ... 8, special: true)
            let b: Float = r.float(-8 ... 8, special: true)
            let ours = Physics3D.b3MaxFloat(a, b)
            let theirs = CBox3DInternal.b3x_MaxFloat(a, b)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MaxFloat")
    }

    @Test func b3ClampFloatIsBox3Ds() {
        var r = Random(seed: 81084)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Float = r.float(-8 ... 8, special: true)
            let lower: Float = r.float(-8 ... 8, special: true)
            let upper: Float = r.float(-8 ... 8, special: true)
            let ours = Physics3D.b3ClampFloat(a, lower, upper)
            let theirs = CBox3DInternal.b3x_ClampFloat(a, lower, upper)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3ClampFloat")
    }

    @Test func b3LerpFloatIsBox3Ds() {
        var r = Random(seed: 69454)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Float = r.float(-8 ... 8)
            let b: Float = r.float(-8 ... 8)
            let alpha: Float = r.float(0 ... 1)
            let ours = Physics3D.b3LerpFloat(a, b, alpha)
            let theirs = CBox3DInternal.b3x_LerpFloat(a, b, alpha)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3LerpFloat")
    }

    @Test func b3Atan2IsBox3Ds() {
        var r = Random(seed: 72734)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let y: Float = r.float(-8 ... 8)
            let x: Float = r.float(-8 ... 8)
            let ours = Physics3D.b3Atan2(y, x)
            let theirs = CBox3DInternal.b3x_Atan2(y, x)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Atan2")
    }

    @Test func b3SinIsBox3Ds() {
        var r = Random(seed: 19528)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let radians: Float = r.float(-100 ... 100)
            let ours = Physics3D.b3Sin(radians)
            let theirs = CBox3DInternal.b3x_Sin(radians)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Sin")
    }

    @Test func b3CosIsBox3Ds() {
        var r = Random(seed: 7017)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let radians: Float = r.float(-100 ... 100)
            let ours = Physics3D.b3Cos(radians)
            let theirs = CBox3DInternal.b3x_Cos(radians)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Cos")
    }

    @Test func b3UnwindAngleIsBox3Ds() {
        var r = Random(seed: 83247)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let radians: Float = r.float(-100 ... 100)
            let ours = Physics3D.b3UnwindAngle(radians)
            let theirs = CBox3DInternal.b3x_UnwindAngle(radians)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3UnwindAngle")
    }

    @Test func b3AddIsBox3Ds() {
        var r = Random(seed: 29547)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let b: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3Add(a, b)
            let theirs = CBox3DInternal.b3x_Add(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Add")
    }

    @Test func b3SubIsBox3Ds() {
        var r = Random(seed: 28562)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let b: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3Sub(a, b)
            let theirs = CBox3DInternal.b3x_Sub(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Sub")
    }

    @Test func b3MulIsBox3Ds() {
        var r = Random(seed: 58701)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let b: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3Mul(a, b)
            let theirs = CBox3DInternal.b3x_Mul(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Mul")
    }

    @Test func b3NegIsBox3Ds() {
        var r = Random(seed: 73677)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3Neg(a)
            let theirs = CBox3DInternal.b3x_Neg(reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Neg")
    }

    @Test func b3DotIsBox3Ds() {
        var r = Random(seed: 42959)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let b: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3Dot(a, b)
            let theirs = CBox3DInternal.b3x_Dot(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Dot")
    }

    @Test func b3LengthIsBox3Ds() {
        var r = Random(seed: 22888)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let v: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3Length(v)
            let theirs = CBox3DInternal.b3x_Length(reinterpret(v))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Length")
    }

    @Test func b3LengthSquaredIsBox3Ds() {
        var r = Random(seed: 45305)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3LengthSquared(a)
            let theirs = CBox3DInternal.b3x_LengthSquared(reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3LengthSquared")
    }

    @Test func b3DistanceIsBox3Ds() {
        var r = Random(seed: 69427)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let b: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3Distance(a, b)
            let theirs = CBox3DInternal.b3x_Distance(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Distance")
    }

    @Test func b3DistanceSquaredIsBox3Ds() {
        var r = Random(seed: 89469)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let b: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3DistanceSquared(a, b)
            let theirs = CBox3DInternal.b3x_DistanceSquared(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3DistanceSquared")
    }

    @Test func b3NormalizeIsBox3Ds() {
        var r = Random(seed: 84457)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3Normalize(a)
            let theirs = CBox3DInternal.b3x_Normalize(reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Normalize")
    }

    @Test func b3GetLengthAndNormalizeIsBox3Ds() {
        var r = Random(seed: 51302)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let length: Float = r.float(-8 ... 8)
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            var lengthOurs = length
            var lengthTheirs: Float = length
            let ours = Physics3D.b3GetLengthAndNormalize(&lengthOurs, a)
            let theirs = CBox3DInternal.b3x_GetLengthAndNormalize(&lengthTheirs, reinterpret(a))
            if !(sameWords(ours, theirs) && sameWords(lengthOurs, lengthTheirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3GetLengthAndNormalize")
    }

    @Test func b3PerpIsBox3Ds() {
        var r = Random(seed: 96966)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3Perp(a)
            let theirs = CBox3DInternal.b3x_Perp(reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Perp")
    }

    @Test func b3IsNormalizedIsBox3Ds() {
        var r = Random(seed: 49057)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3IsNormalized(a)
            let theirs = CBox3DInternal.b3x_IsNormalized(reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3IsNormalized")
    }

    @Test func b3MulAddIsBox3Ds() {
        var r = Random(seed: 68356)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let s: Float = r.float(-8 ... 8)
            let b: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3MulAdd(a, s, b)
            let theirs = CBox3DInternal.b3x_MulAdd(reinterpret(a), s, reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MulAdd")
    }

    @Test func b3MulSubIsBox3Ds() {
        var r = Random(seed: 56473)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let s: Float = r.float(-8 ... 8)
            let b: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3MulSub(a, s, b)
            let theirs = CBox3DInternal.b3x_MulSub(reinterpret(a), s, reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MulSub")
    }

    @Test func b3MulSVIsBox3Ds() {
        var r = Random(seed: 16214)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let s: Float = r.float(-8 ... 8)
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3MulSV(s, a)
            let theirs = CBox3DInternal.b3x_MulSV(s, reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MulSV")
    }

    @Test func b3CrossIsBox3Ds() {
        var r = Random(seed: 87954)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let b: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3Cross(a, b)
            let theirs = CBox3DInternal.b3x_Cross(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Cross")
    }

    @Test func b3LerpIsBox3Ds() {
        var r = Random(seed: 82051)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let b: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let alpha: Float = r.float(0 ... 1)
            let ours = Physics3D.b3Lerp(a, b, alpha)
            let theirs = CBox3DInternal.b3x_Lerp(reinterpret(a), reinterpret(b), alpha)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Lerp")
    }

    @Test func b3Blend2IsBox3Ds() {
        var r = Random(seed: 45844)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let s: Float = r.float(-8 ... 8, special: true)
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8, special: true)
            let t: Float = r.float(-8 ... 8, special: true)
            let b: Physics3D.b3Vec3 = r.vec3(-8 ... 8, special: true)
            let ours = Physics3D.b3Blend2(s, a, t, b)
            let theirs = CBox3DInternal.b3x_Blend2(s, reinterpret(a), t, reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Blend2")
    }

    @Test func b3AbsIsBox3Ds() {
        var r = Random(seed: 4652)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8, special: true)
            let ours = Physics3D.b3Abs(a)
            let theirs = CBox3DInternal.b3x_Abs(reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Abs")
    }

    @Test func b3SignIsBox3Ds() {
        var r = Random(seed: 36761)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8, special: true)
            let ours = Physics3D.b3Sign(a)
            let theirs = CBox3DInternal.b3x_Sign(reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Sign")
    }

    @Test func b3MinIsBox3Ds() {
        var r = Random(seed: 68958)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8, special: true)
            let b: Physics3D.b3Vec3 = r.vec3(-8 ... 8, special: true)
            let ours = Physics3D.b3Min(a, b)
            let theirs = CBox3DInternal.b3x_Min(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Min")
    }

    @Test func b3MaxIsBox3Ds() {
        var r = Random(seed: 45381)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8, special: true)
            let b: Physics3D.b3Vec3 = r.vec3(-8 ... 8, special: true)
            let ours = Physics3D.b3Max(a, b)
            let theirs = CBox3DInternal.b3x_Max(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Max")
    }

    @Test func b3ClampIsBox3Ds() {
        var r = Random(seed: 1235)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8, special: true)
            let lower: Physics3D.b3Vec3 = r.vec3(-8 ... 8, special: true)
            let upper: Physics3D.b3Vec3 = r.vec3(-8 ... 8, special: true)
            let ours = Physics3D.b3Clamp(a, lower, upper)
            let theirs = CBox3DInternal.b3x_Clamp(reinterpret(a), reinterpret(lower), reinterpret(upper))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Clamp")
    }

    @Test func b3SafeScaleIsBox3Ds() {
        var r = Random(seed: 67796)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3SafeScale(a)
            let theirs = CBox3DInternal.b3x_SafeScale(reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3SafeScale")
    }

    @Test func b3IsNormalizedQuatIsBox3Ds() {
        var r = Random(seed: 13459)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let q: Physics3D.b3Quat = r.quat()
            let ours = Physics3D.b3IsNormalizedQuat(q)
            let theirs = CBox3DInternal.b3x_IsNormalizedQuat(reinterpret(q))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3IsNormalizedQuat")
    }

    @Test func b3RotateVectorIsBox3Ds() {
        var r = Random(seed: 493)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let q: Physics3D.b3Quat = r.quat()
            let v: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3RotateVector(q, v)
            let theirs = CBox3DInternal.b3x_RotateVector(reinterpret(q), reinterpret(v))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3RotateVector")
    }

    @Test func b3InvRotateVectorIsBox3Ds() {
        var r = Random(seed: 30826)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let q: Physics3D.b3Quat = r.quat()
            let v: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3InvRotateVector(q, v)
            let theirs = CBox3DInternal.b3x_InvRotateVector(reinterpret(q), reinterpret(v))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3InvRotateVector")
    }

    @Test func b3DotQuatIsBox3Ds() {
        var r = Random(seed: 63656)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Quat = r.quat()
            let b: Physics3D.b3Quat = r.quat()
            let ours = Physics3D.b3DotQuat(a, b)
            let theirs = CBox3DInternal.b3x_DotQuat(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3DotQuat")
    }

    @Test func b3MulQuatIsBox3Ds() {
        var r = Random(seed: 37867)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let q1: Physics3D.b3Quat = r.quat()
            let q2: Physics3D.b3Quat = r.quat()
            let ours = Physics3D.b3MulQuat(q1, q2)
            let theirs = CBox3DInternal.b3x_MulQuat(reinterpret(q1), reinterpret(q2))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MulQuat")
    }

    @Test func b3InvMulQuatIsBox3Ds() {
        var r = Random(seed: 7703)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let q1: Physics3D.b3Quat = r.quat()
            let q2: Physics3D.b3Quat = r.quat()
            let ours = Physics3D.b3InvMulQuat(q1, q2)
            let theirs = CBox3DInternal.b3x_InvMulQuat(reinterpret(q1), reinterpret(q2))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3InvMulQuat")
    }

    @Test func b3ConjugateIsBox3Ds() {
        var r = Random(seed: 75593)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let q: Physics3D.b3Quat = r.quat()
            let ours = Physics3D.b3Conjugate(q)
            let theirs = CBox3DInternal.b3x_Conjugate(reinterpret(q))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Conjugate")
    }

    @Test func b3NegateQuatIsBox3Ds() {
        var r = Random(seed: 74076)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let q: Physics3D.b3Quat = r.quat()
            let ours = Physics3D.b3NegateQuat(q)
            let theirs = CBox3DInternal.b3x_NegateQuat(reinterpret(q))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3NegateQuat")
    }

    @Test func b3NormalizeQuatIsBox3Ds() {
        var r = Random(seed: 61739)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let q: Physics3D.b3Quat = r.quat()
            let ours = Physics3D.b3NormalizeQuat(q)
            let theirs = CBox3DInternal.b3x_NormalizeQuat(reinterpret(q))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3NormalizeQuat")
    }

    @Test func b3MakeQuatFromAxisAngleIsBox3Ds() {
        var r = Random(seed: 60963)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let axis: Physics3D.b3Vec3 = r.unitVec3()
            let radians: Float = r.float(-8 ... 8)
            let ours = Physics3D.b3MakeQuatFromAxisAngle(axis, radians)
            let theirs = CBox3DInternal.b3x_MakeQuatFromAxisAngle(reinterpret(axis), radians)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MakeQuatFromAxisAngle")
    }

    @Test func b3GetAxisAngleIsBox3Ds() {
        var r = Random(seed: 46606)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let radians: Float = r.float(-8 ... 8)
            let q: Physics3D.b3Quat = r.quat()
            var radiansOurs = radians
            var radiansTheirs: Float = radians
            let ours = Physics3D.b3GetAxisAngle(&radiansOurs, q)
            let theirs = CBox3DInternal.b3x_GetAxisAngle(&radiansTheirs, reinterpret(q))
            if !(sameWords(ours, theirs) && sameWords(radiansOurs, radiansTheirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3GetAxisAngle")
    }

    @Test func b3GetQuatAngleIsBox3Ds() {
        var r = Random(seed: 43731)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let q: Physics3D.b3Quat = r.quat()
            let ours = Physics3D.b3GetQuatAngle(q)
            let theirs = CBox3DInternal.b3x_GetQuatAngle(reinterpret(q))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3GetQuatAngle")
    }

    @Test func b3GetTwistAngleIsBox3Ds() {
        var r = Random(seed: 18608)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let q: Physics3D.b3Quat = r.quat()
            let ours = Physics3D.b3GetTwistAngle(q)
            let theirs = CBox3DInternal.b3x_GetTwistAngle(reinterpret(q))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3GetTwistAngle")
    }

    @Test func b3GetSwingAngleIsBox3Ds() {
        var r = Random(seed: 77646)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let q: Physics3D.b3Quat = r.quat()
            let ours = Physics3D.b3GetSwingAngle(q)
            let theirs = CBox3DInternal.b3x_GetSwingAngle(reinterpret(q))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3GetSwingAngle")
    }

    @Test func b3NLerpIsBox3Ds() {
        var r = Random(seed: 97664)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let q1: Physics3D.b3Quat = r.quat()
            let q2: Physics3D.b3Quat = r.quat()
            let alpha: Float = r.float(0 ... 1)
            let ours = Physics3D.b3NLerp(q1, q2, alpha)
            let theirs = CBox3DInternal.b3x_NLerp(reinterpret(q1), reinterpret(q2), alpha)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3NLerp")
    }

    @Test func b3MulTransformsIsBox3Ds() {
        var r = Random(seed: 48750)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Transform = r.transform(-8 ... 8)
            let b: Physics3D.b3Transform = r.transform(-8 ... 8)
            let ours = Physics3D.b3MulTransforms(a, b)
            let theirs = CBox3DInternal.b3x_MulTransforms(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MulTransforms")
    }

    @Test func b3InvMulTransformsIsBox3Ds() {
        var r = Random(seed: 88044)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Transform = r.transform(-8 ... 8)
            let b: Physics3D.b3Transform = r.transform(-8 ... 8)
            let ours = Physics3D.b3InvMulTransforms(a, b)
            let theirs = CBox3DInternal.b3x_InvMulTransforms(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3InvMulTransforms")
    }

    @Test func b3InvertTransformIsBox3Ds() {
        var r = Random(seed: 37200)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let t: Physics3D.b3Transform = r.transform(-8 ... 8)
            let ours = Physics3D.b3InvertTransform(t)
            let theirs = CBox3DInternal.b3x_InvertTransform(reinterpret(t))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3InvertTransform")
    }

    @Test func b3TransformPointIsBox3Ds() {
        var r = Random(seed: 82641)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let t: Physics3D.b3Transform = r.transform(-8 ... 8)
            let v: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3TransformPoint(t, v)
            let theirs = CBox3DInternal.b3x_TransformPoint(reinterpret(t), reinterpret(v))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3TransformPoint")
    }

    @Test func b3InvTransformPointIsBox3Ds() {
        var r = Random(seed: 5243)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let t: Physics3D.b3Transform = r.transform(-8 ... 8)
            let v: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3InvTransformPoint(t, v)
            let theirs = CBox3DInternal.b3x_InvTransformPoint(reinterpret(t), reinterpret(v))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3InvTransformPoint")
    }

    @Test func b3ToPosIsBox3Ds() {
        var r = Random(seed: 78770)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let v: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3ToPos(v)
            let theirs = CBox3DInternal.b3x_ToPos(reinterpret(v))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3ToPos")
    }

    @Test func b3ToVec3IsBox3Ds() {
        var r = Random(seed: 41243)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let p: Physics3D.b3Pos = r.vec3(-8 ... 8)
            let ours = Physics3D.b3ToVec3(p)
            let theirs = CBox3DInternal.b3x_ToVec3(reinterpret(p))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3ToVec3")
    }

    @Test func b3RoundDownFloatIsBox3Ds() {
        var r = Random(seed: 57486)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let x: Double = Double(r.float(-1000 ... 1000)) * (1 + Double(r.float(-1 ... 1)) * 1.0e-9)
            let ours = Physics3D.b3RoundDownFloat(x)
            let theirs = CBox3DInternal.b3x_RoundDownFloat(x)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3RoundDownFloat")
    }

    @Test func b3RoundUpFloatIsBox3Ds() {
        var r = Random(seed: 46554)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let x: Double = Double(r.float(-1000 ... 1000)) * (1 + Double(r.float(-1 ... 1)) * 1.0e-9)
            let ours = Physics3D.b3RoundUpFloat(x)
            let theirs = CBox3DInternal.b3x_RoundUpFloat(x)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3RoundUpFloat")
    }

    @Test func b3SubPosIsBox3Ds() {
        var r = Random(seed: 31633)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Pos = r.vec3(-8 ... 8)
            let b: Physics3D.b3Pos = r.vec3(-8 ... 8)
            let ours = Physics3D.b3SubPos(a, b)
            let theirs = CBox3DInternal.b3x_SubPos(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3SubPos")
    }

    @Test func b3OffsetPosIsBox3Ds() {
        var r = Random(seed: 91133)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let p: Physics3D.b3Pos = r.vec3(-8 ... 8)
            let d: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3OffsetPos(p, d)
            let theirs = CBox3DInternal.b3x_OffsetPos(reinterpret(p), reinterpret(d))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3OffsetPos")
    }

    @Test func b3LerpPositionIsBox3Ds() {
        var r = Random(seed: 84724)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Pos = r.vec3(-8 ... 8)
            let b: Physics3D.b3Pos = r.vec3(-8 ... 8)
            let t: Float = r.float(-8 ... 8)
            let ours = Physics3D.b3LerpPosition(a, b, t)
            let theirs = CBox3DInternal.b3x_LerpPosition(reinterpret(a), reinterpret(b), t)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3LerpPosition")
    }

    @Test func b3TransformWorldPointIsBox3Ds() {
        var r = Random(seed: 42798)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let t: Physics3D.b3WorldTransform = r.transform(-8 ... 8)
            let p: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3TransformWorldPoint(t, p)
            let theirs = CBox3DInternal.b3x_TransformWorldPoint(reinterpret(t), reinterpret(p))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3TransformWorldPoint")
    }

    @Test func b3InvTransformWorldPointIsBox3Ds() {
        var r = Random(seed: 94189)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let t: Physics3D.b3WorldTransform = r.transform(-8 ... 8)
            let p: Physics3D.b3Pos = r.vec3(-8 ... 8)
            let ours = Physics3D.b3InvTransformWorldPoint(t, p)
            let theirs = CBox3DInternal.b3x_InvTransformWorldPoint(reinterpret(t), reinterpret(p))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3InvTransformWorldPoint")
    }

    @Test func b3MulWorldTransformsIsBox3Ds() {
        var r = Random(seed: 32323)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let A: Physics3D.b3WorldTransform = r.transform(-8 ... 8)
            let B: Physics3D.b3Transform = r.transform(-8 ... 8)
            let ours = Physics3D.b3MulWorldTransforms(A, B)
            let theirs = CBox3DInternal.b3x_MulWorldTransforms(reinterpret(A), reinterpret(B))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MulWorldTransforms")
    }

    @Test func b3InvMulWorldTransformsIsBox3Ds() {
        var r = Random(seed: 60841)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let A: Physics3D.b3WorldTransform = r.transform(-8 ... 8)
            let B: Physics3D.b3WorldTransform = r.transform(-8 ... 8)
            let ours = Physics3D.b3InvMulWorldTransforms(A, B)
            let theirs = CBox3DInternal.b3x_InvMulWorldTransforms(reinterpret(A), reinterpret(B))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3InvMulWorldTransforms")
    }

    @Test func b3ToRelativeTransformIsBox3Ds() {
        var r = Random(seed: 24556)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let t: Physics3D.b3WorldTransform = r.transform(-8 ... 8)
            let base: Physics3D.b3Pos = r.vec3(-8 ... 8)
            let ours = Physics3D.b3ToRelativeTransform(t, base)
            let theirs = CBox3DInternal.b3x_ToRelativeTransform(reinterpret(t), reinterpret(base))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3ToRelativeTransform")
    }

    @Test func b3MakeWorldTransformIsBox3Ds() {
        var r = Random(seed: 69528)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let t: Physics3D.b3Transform = r.transform(-8 ... 8)
            let ours = Physics3D.b3MakeWorldTransform(t)
            let theirs = CBox3DInternal.b3x_MakeWorldTransform(reinterpret(t))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MakeWorldTransform")
    }

    @Test func b3OffsetAABBIsBox3Ds() {
        var r = Random(seed: 56063)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let localBox: Physics3D.b3AABB = r.aabb(-8 ... 8)
            let origin: Physics3D.b3Pos = r.vec3(-8 ... 8)
            let ours = Physics3D.b3OffsetAABB(localBox, origin)
            let theirs = CBox3DInternal.b3x_OffsetAABB(reinterpret(localBox), reinterpret(origin))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3OffsetAABB")
    }

    @Test func b3DetIsBox3Ds() {
        var r = Random(seed: 54597)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let m: Physics3D.b3Matrix3 = r.mat3(-8 ... 8)
            let ours = Physics3D.b3Det(m)
            let theirs = CBox3DInternal.b3x_Det(reinterpret(m))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Det")
    }

    @Test func b3MulMVIsBox3Ds() {
        var r = Random(seed: 62027)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let m: Physics3D.b3Matrix3 = r.mat3(-8 ... 8)
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3MulMV(m, a)
            let theirs = CBox3DInternal.b3x_MulMV(reinterpret(m), reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MulMV")
    }

    @Test func b3NegateMat3IsBox3Ds() {
        var r = Random(seed: 99768)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Matrix3 = r.mat3(-8 ... 8)
            let ours = Physics3D.b3NegateMat3(a)
            let theirs = CBox3DInternal.b3x_NegateMat3(reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3NegateMat3")
    }

    @Test func b3AddMMIsBox3Ds() {
        var r = Random(seed: 68998)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Matrix3 = r.mat3(-8 ... 8)
            let b: Physics3D.b3Matrix3 = r.mat3(-8 ... 8)
            let ours = Physics3D.b3AddMM(a, b)
            let theirs = CBox3DInternal.b3x_AddMM(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3AddMM")
    }

    @Test func b3SubMMIsBox3Ds() {
        var r = Random(seed: 83088)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Matrix3 = r.mat3(-8 ... 8)
            let b: Physics3D.b3Matrix3 = r.mat3(-8 ... 8)
            let ours = Physics3D.b3SubMM(a, b)
            let theirs = CBox3DInternal.b3x_SubMM(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3SubMM")
    }

    @Test func b3MulSMIsBox3Ds() {
        var r = Random(seed: 57914)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let s: Float = r.float(-8 ... 8)
            let a: Physics3D.b3Matrix3 = r.mat3(-8 ... 8)
            let ours = Physics3D.b3MulSM(s, a)
            let theirs = CBox3DInternal.b3x_MulSM(s, reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MulSM")
    }

    @Test func b3MulMMIsBox3Ds() {
        var r = Random(seed: 25351)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Matrix3 = r.mat3(-8 ... 8)
            let b: Physics3D.b3Matrix3 = r.mat3(-8 ... 8)
            let ours = Physics3D.b3MulMM(a, b)
            let theirs = CBox3DInternal.b3x_MulMM(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MulMM")
    }

    @Test func b3TransposeIsBox3Ds() {
        var r = Random(seed: 93375)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let m: Physics3D.b3Matrix3 = r.mat3(-8 ... 8)
            let ours = Physics3D.b3Transpose(m)
            let theirs = CBox3DInternal.b3x_Transpose(reinterpret(m))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Transpose")
    }

    @Test func b3InvertMatrixIsBox3Ds() {
        var r = Random(seed: 95143)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let m: Physics3D.b3Matrix3 = r.mat3(-8 ... 8)
            let ours = Physics3D.b3InvertMatrix(m)
            let theirs = CBox3DInternal.b3x_InvertMatrix(reinterpret(m))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3InvertMatrix")
    }

    @Test func b3Solve3IsBox3Ds() {
        var r = Random(seed: 81161)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let m: Physics3D.b3Matrix3 = r.mat3(-8 ... 8)
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3Solve3(m, a)
            let theirs = CBox3DInternal.b3x_Solve3(reinterpret(m), reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Solve3")
    }

    @Test func b3InvertTIsBox3Ds() {
        var r = Random(seed: 42478)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let m: Physics3D.b3Matrix3 = r.mat3(-8 ... 8)
            let ours = Physics3D.b3InvertT(m)
            let theirs = CBox3DInternal.b3x_InvertT(reinterpret(m))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3InvertT")
    }

    @Test func b3AbsMatrix3IsBox3Ds() {
        var r = Random(seed: 27988)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let m: Physics3D.b3Matrix3 = r.mat3(-8 ... 8)
            let ours = Physics3D.b3AbsMatrix3(m)
            let theirs = CBox3DInternal.b3x_AbsMatrix3(reinterpret(m))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3AbsMatrix3")
    }

    @Test func b3MakeMatrixFromQuatIsBox3Ds() {
        var r = Random(seed: 36261)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let q: Physics3D.b3Quat = r.quat()
            let ours = Physics3D.b3MakeMatrixFromQuat(q)
            let theirs = CBox3DInternal.b3x_MakeMatrixFromQuat(reinterpret(q))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MakeMatrixFromQuat")
    }

    @Test func b3AABB_ContainsIsBox3Ds() {
        var r = Random(seed: 38847)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3AABB = r.next() % 8 == 0 ? Physics3D.b3AABB(lowerBound: r.vec3(-8 ... 8, special: true), upperBound: r.vec3(-8 ... 8, special: true)) : r.aabb(-8 ... 8)
            let b: Physics3D.b3AABB = r.next() % 8 == 0 ? Physics3D.b3AABB(lowerBound: r.vec3(-8 ... 8, special: true), upperBound: r.vec3(-8 ... 8, special: true)) : r.aabb(-8 ... 8)
            let ours = Physics3D.b3AABB_Contains(a, b)
            let theirs = CBox3DInternal.b3x_AABB_Contains(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3AABB_Contains")
    }

    @Test func b3AABB_AreaIsBox3Ds() {
        var r = Random(seed: 98975)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3AABB = r.next() % 8 == 0 ? Physics3D.b3AABB(lowerBound: r.vec3(-8 ... 8, special: true), upperBound: r.vec3(-8 ... 8, special: true)) : r.aabb(-8 ... 8)
            let ours = Physics3D.b3AABB_Area(a)
            let theirs = CBox3DInternal.b3x_AABB_Area(reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3AABB_Area")
    }

    @Test func b3AABB_CenterIsBox3Ds() {
        var r = Random(seed: 63853)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3AABB = r.next() % 8 == 0 ? Physics3D.b3AABB(lowerBound: r.vec3(-8 ... 8, special: true), upperBound: r.vec3(-8 ... 8, special: true)) : r.aabb(-8 ... 8)
            let ours = Physics3D.b3AABB_Center(a)
            let theirs = CBox3DInternal.b3x_AABB_Center(reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3AABB_Center")
    }

    @Test func b3AABB_ExtentsIsBox3Ds() {
        var r = Random(seed: 64407)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3AABB = r.next() % 8 == 0 ? Physics3D.b3AABB(lowerBound: r.vec3(-8 ... 8, special: true), upperBound: r.vec3(-8 ... 8, special: true)) : r.aabb(-8 ... 8)
            let ours = Physics3D.b3AABB_Extents(a)
            let theirs = CBox3DInternal.b3x_AABB_Extents(reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3AABB_Extents")
    }

    @Test func b3AABB_UnionIsBox3Ds() {
        var r = Random(seed: 7631)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3AABB = r.next() % 8 == 0 ? Physics3D.b3AABB(lowerBound: r.vec3(-8 ... 8, special: true), upperBound: r.vec3(-8 ... 8, special: true)) : r.aabb(-8 ... 8)
            let b: Physics3D.b3AABB = r.next() % 8 == 0 ? Physics3D.b3AABB(lowerBound: r.vec3(-8 ... 8, special: true), upperBound: r.vec3(-8 ... 8, special: true)) : r.aabb(-8 ... 8)
            let ours = Physics3D.b3AABB_Union(a, b)
            let theirs = CBox3DInternal.b3x_AABB_Union(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3AABB_Union")
    }

    @Test func b3AABB_InflateIsBox3Ds() {
        var r = Random(seed: 12449)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3AABB = r.next() % 8 == 0 ? Physics3D.b3AABB(lowerBound: r.vec3(-8 ... 8, special: true), upperBound: r.vec3(-8 ... 8, special: true)) : r.aabb(-8 ... 8)
            let extension_: Float = r.float(-8 ... 8, special: true)
            let ours = Physics3D.b3AABB_Inflate(a, extension_)
            let theirs = CBox3DInternal.b3x_AABB_Inflate(reinterpret(a), extension_)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3AABB_Inflate")
    }

    @Test func b3AABB_OverlapsIsBox3Ds() {
        var r = Random(seed: 10518)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3AABB = r.next() % 8 == 0 ? Physics3D.b3AABB(lowerBound: r.vec3(-8 ... 8, special: true), upperBound: r.vec3(-8 ... 8, special: true)) : r.aabb(-8 ... 8)
            let b: Physics3D.b3AABB = r.next() % 8 == 0 ? Physics3D.b3AABB(lowerBound: r.vec3(-8 ... 8, special: true), upperBound: r.vec3(-8 ... 8, special: true)) : r.aabb(-8 ... 8)
            let ours = Physics3D.b3AABB_Overlaps(a, b)
            let theirs = CBox3DInternal.b3x_AABB_Overlaps(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3AABB_Overlaps")
    }

    @Test func b3AABB_TransformIsBox3Ds() {
        var r = Random(seed: 54389)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let transform: Physics3D.b3Transform = r.transform(-8 ... 8)
            let a: Physics3D.b3AABB = r.aabb(-8 ... 8)
            let ours = Physics3D.b3AABB_Transform(transform, a)
            let theirs = CBox3DInternal.b3x_AABB_Transform(reinterpret(transform), reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3AABB_Transform")
    }

    @Test func b3ClosestPointToAABBIsBox3Ds() {
        var r = Random(seed: 43942)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let point: Physics3D.b3Vec3 = r.vec3(-8 ... 8, special: true)
            let a: Physics3D.b3AABB = r.next() % 8 == 0 ? Physics3D.b3AABB(lowerBound: r.vec3(-8 ... 8, special: true), upperBound: r.vec3(-8 ... 8, special: true)) : r.aabb(-8 ... 8)
            let ours = Physics3D.b3ClosestPointToAABB(point, a)
            let theirs = CBox3DInternal.b3x_ClosestPointToAABB(reinterpret(point), reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3ClosestPointToAABB")
    }

    @Test func b3SpringDamperIsBox3Ds() {
        var r = Random(seed: 79439)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let hertz: Float = r.float(-8 ... 8)
            let dampingRatio: Float = r.float(-8 ... 8)
            let position: Float = r.float(-8 ... 8)
            let velocity: Float = r.float(-8 ... 8)
            let timeStep: Float = r.float(-8 ... 8)
            let ours = Physics3D.b3SpringDamper(hertz, dampingRatio, position, velocity, timeStep)
            let theirs = CBox3DInternal.b3x_SpringDamper(hertz, dampingRatio, position, velocity, timeStep)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3SpringDamper")
    }

    @Test func b3AlignUp8IsBox3Ds() {
        var r = Random(seed: 68963)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let x: Int = r.int(0 ... 10_000)
            let ours = Physics3D.b3AlignUp8(x)
            let theirs = CBox3DInternal.b3x_AlignUp8(x)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3AlignUp8")
    }

    @Test func b3CeilingIntIsBox3Ds() {
        var r = Random(seed: 72492)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let numerator: Int32 = r.int32(-1000 ... 1000)
            let denominator: Int32 = r.int32(1 ... 64)
            let ours = Physics3D.b3CeilingInt(numerator, denominator)
            let theirs = CBox3DInternal.b3x_CeilingInt(numerator, denominator)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3CeilingInt")
    }

    @Test func b3CeilingPow2IsBox3Ds() {
        var r = Random(seed: 3902)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let exponent: Int32 = r.int32(1 ... 6)
            let numerator: Int32 = r.int32(0 ... 1000)
            let denominator: Int32 = Int32(1) << exponent
            let ours = Physics3D.b3CeilingPow2(numerator, denominator, exponent)
            let theirs = CBox3DInternal.b3x_CeilingPow2(numerator, denominator, exponent)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3CeilingPow2")
    }

    @Test func b3Dot2IsBox3Ds() {
        var r = Random(seed: 7490)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let v1: Physics3D.b3Vec2 = r.vec2(-8 ... 8)
            let v2: Physics3D.b3Vec2 = r.vec2(-8 ... 8)
            let ours = Physics3D.b3Dot2(v1, v2)
            let theirs = CBox3DInternal.b3x_Dot2(reinterpret(v1), reinterpret(v2))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Dot2")
    }

    @Test func b3Length2IsBox3Ds() {
        var r = Random(seed: 90628)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let v: Physics3D.b3Vec2 = r.vec2(-8 ... 8)
            let ours = Physics3D.b3Length2(v)
            let theirs = CBox3DInternal.b3x_Length2(reinterpret(v))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Length2")
    }

    @Test func b3LengthSquared2IsBox3Ds() {
        var r = Random(seed: 45906)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let v: Physics3D.b3Vec2 = r.vec2(-8 ... 8)
            let ours = Physics3D.b3LengthSquared2(v)
            let theirs = CBox3DInternal.b3x_LengthSquared2(reinterpret(v))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3LengthSquared2")
    }

    @Test func b3MinVec2IsBox3Ds() {
        var r = Random(seed: 10117)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let v1: Physics3D.b3Vec2 = r.vec2(-8 ... 8, special: true)
            let v2: Physics3D.b3Vec2 = r.vec2(-8 ... 8, special: true)
            let ours = Physics3D.b3MinVec2(v1, v2)
            let theirs = CBox3DInternal.b3x_MinVec2(reinterpret(v1), reinterpret(v2))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MinVec2")
    }

    @Test func b3MaxVec2IsBox3Ds() {
        var r = Random(seed: 97740)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let v1: Physics3D.b3Vec2 = r.vec2(-8 ... 8, special: true)
            let v2: Physics3D.b3Vec2 = r.vec2(-8 ... 8, special: true)
            let ours = Physics3D.b3MaxVec2(v1, v2)
            let theirs = CBox3DInternal.b3x_MaxVec2(reinterpret(v1), reinterpret(v2))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MaxVec2")
    }

    @Test func b3ClampLengthIsBox3Ds() {
        var r = Random(seed: 42099)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let v: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let maxLength: Float = r.float(-8 ... 8)
            let ours = Physics3D.b3ClampLength(v, maxLength)
            let theirs = CBox3DInternal.b3x_ClampLength(reinterpret(v), maxLength)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3ClampLength")
    }

    @Test func b3ArbitraryPerpIsBox3Ds() {
        var r = Random(seed: 5997)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let v: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3ArbitraryPerp(v)
            let theirs = CBox3DInternal.b3x_ArbitraryPerp(reinterpret(v))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3ArbitraryPerp")
    }

    @Test func b3QuatFromExponentialMapIsBox3Ds() {
        var r = Random(seed: 11705)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let v: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3QuatFromExponentialMap(v)
            let theirs = CBox3DInternal.b3x_QuatFromExponentialMap(reinterpret(v))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3QuatFromExponentialMap")
    }

    @Test func b3IntegrateRotationIsBox3Ds() {
        var r = Random(seed: 92917)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let q1: Physics3D.b3Quat = r.quat()
            let deltaRotation: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3IntegrateRotation(q1, deltaRotation)
            let theirs = CBox3DInternal.b3x_IntegrateRotation(reinterpret(q1), reinterpret(deltaRotation))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3IntegrateRotation")
    }

    @Test func b3DeltaQuatToRotationIsBox3Ds() {
        var r = Random(seed: 85584)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let q: Physics3D.b3Quat = r.quat()
            let target: Physics3D.b3Quat = r.quat()
            let ours = Physics3D.b3DeltaQuatToRotation(q, target)
            let theirs = CBox3DInternal.b3x_DeltaQuatToRotation(reinterpret(q), reinterpret(target))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3DeltaQuatToRotation")
    }

    @Test func b3ScalarTripleProductIsBox3Ds() {
        var r = Random(seed: 48939)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let b: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let c: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3ScalarTripleProduct(a, b, c)
            let theirs = CBox3DInternal.b3x_ScalarTripleProduct(reinterpret(a), reinterpret(b), reinterpret(c))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3ScalarTripleProduct")
    }

    @Test func b3GetByIndexIsBox3Ds() {
        var r = Random(seed: 35901)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let v: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let index: Int32 = r.int32(0 ... 2)
            let ours = Physics3D.b3GetByIndex(v, index)
            let theirs = CBox3DInternal.b3x_GetByIndex(reinterpret(v), index)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3GetByIndex")
    }

    @Test func b3MajorAxisIsBox3Ds() {
        var r = Random(seed: 55881)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let v: Physics3D.b3Vec3 = r.vec3(-8 ... 8, special: true)
            let ours = Physics3D.b3MajorAxis(v)
            let theirs = CBox3DInternal.b3x_MajorAxis(reinterpret(v))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MajorAxis")
    }

    @Test func b3MinElementIsBox3Ds() {
        var r = Random(seed: 10873)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let v: Physics3D.b3Vec3 = r.vec3(-8 ... 8, special: true)
            let ours = Physics3D.b3MinElement(v)
            let theirs = CBox3DInternal.b3x_MinElement(reinterpret(v))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MinElement")
    }

    @Test func b3MaxElementIsBox3Ds() {
        var r = Random(seed: 90029)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let v: Physics3D.b3Vec3 = r.vec3(-8 ... 8, special: true)
            let ours = Physics3D.b3MaxElement(v)
            let theirs = CBox3DInternal.b3x_MaxElement(reinterpret(v))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MaxElement")
    }

    @Test func b3MaxElementIndexIsBox3Ds() {
        var r = Random(seed: 9587)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let v: Physics3D.b3Vec3 = r.vec3(-8 ... 8, special: true)
            let ours = Physics3D.b3MaxElementIndex(v)
            let theirs = CBox3DInternal.b3x_MaxElementIndex(reinterpret(v))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MaxElementIndex")
    }

    @Test func b3Add2IsBox3Ds() {
        var r = Random(seed: 36068)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec2 = r.vec2(-8 ... 8)
            let b: Physics3D.b3Vec2 = r.vec2(-8 ... 8)
            let ours = Physics3D.b3Add2(a, b)
            let theirs = CBox3DInternal.b3x_Add2(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Add2")
    }

    @Test func b3Sub2IsBox3Ds() {
        var r = Random(seed: 49847)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec2 = r.vec2(-8 ... 8)
            let b: Physics3D.b3Vec2 = r.vec2(-8 ... 8)
            let ours = Physics3D.b3Sub2(a, b)
            let theirs = CBox3DInternal.b3x_Sub2(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Sub2")
    }

    @Test func b3Neg2IsBox3Ds() {
        var r = Random(seed: 9378)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let v: Physics3D.b3Vec2 = r.vec2(-8 ... 8)
            let ours = Physics3D.b3Neg2(v)
            let theirs = CBox3DInternal.b3x_Neg2(reinterpret(v))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Neg2")
    }

    @Test func b3MulSV2IsBox3Ds() {
        var r = Random(seed: 20014)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let s: Float = r.float(-8 ... 8)
            let v: Physics3D.b3Vec2 = r.vec2(-8 ... 8)
            let ours = Physics3D.b3MulSV2(s, v)
            let theirs = CBox3DInternal.b3x_MulSV2(s, reinterpret(v))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MulSV2")
    }

    @Test func b3MulAdd2IsBox3Ds() {
        var r = Random(seed: 7347)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec2 = r.vec2(-8 ... 8)
            let s: Float = r.float(-8 ... 8)
            let b: Physics3D.b3Vec2 = r.vec2(-8 ... 8)
            let ours = Physics3D.b3MulAdd2(a, s, b)
            let theirs = CBox3DInternal.b3x_MulAdd2(reinterpret(a), s, reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MulAdd2")
    }

    @Test func b3MulSub2IsBox3Ds() {
        var r = Random(seed: 92840)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec2 = r.vec2(-8 ... 8)
            let s: Float = r.float(-8 ... 8)
            let b: Physics3D.b3Vec2 = r.vec2(-8 ... 8)
            let ours = Physics3D.b3MulSub2(a, s, b)
            let theirs = CBox3DInternal.b3x_MulSub2(reinterpret(a), s, reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MulSub2")
    }

    @Test func b3Cross2IsBox3Ds() {
        var r = Random(seed: 47173)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec2 = r.vec2(-8 ... 8)
            let b: Physics3D.b3Vec2 = r.vec2(-8 ... 8)
            let ours = Physics3D.b3Cross2(a, b)
            let theirs = CBox3DInternal.b3x_Cross2(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Cross2")
    }

    @Test func b3DistanceSquared2IsBox3Ds() {
        var r = Random(seed: 92076)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec2 = r.vec2(-8 ... 8)
            let b: Physics3D.b3Vec2 = r.vec2(-8 ... 8)
            let ours = Physics3D.b3DistanceSquared2(a, b)
            let theirs = CBox3DInternal.b3x_DistanceSquared2(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3DistanceSquared2")
    }

    @Test func b3MulMV2IsBox3Ds() {
        var r = Random(seed: 29496)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let m: Physics3D.b3Matrix2 = r.mat2(-8 ... 8)
            let a: Physics3D.b3Vec2 = r.vec2(-8 ... 8)
            let ours = Physics3D.b3MulMV2(m, a)
            let theirs = CBox3DInternal.b3x_MulMV2(reinterpret(m), reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MulMV2")
    }

    @Test func b3MulMM2IsBox3Ds() {
        var r = Random(seed: 27854)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let m1: Physics3D.b3Matrix2 = r.mat2(-8 ... 8)
            let m2: Physics3D.b3Matrix2 = r.mat2(-8 ... 8)
            let ours = Physics3D.b3MulMM2(m1, m2)
            let theirs = CBox3DInternal.b3x_MulMM2(reinterpret(m1), reinterpret(m2))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MulMM2")
    }

    @Test func b3Det2IsBox3Ds() {
        var r = Random(seed: 36568)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let m: Physics3D.b3Matrix2 = r.mat2(-8 ... 8)
            let ours = Physics3D.b3Det2(m)
            let theirs = CBox3DInternal.b3x_Det2(reinterpret(m))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Det2")
    }

    @Test func b3Invert2IsBox3Ds() {
        var r = Random(seed: 99393)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let m: Physics3D.b3Matrix2 = r.mat2(-8 ... 8)
            let ours = Physics3D.b3Invert2(m)
            let theirs = CBox3DInternal.b3x_Invert2(reinterpret(m))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Invert2")
    }

    @Test func b3Solve2IsBox3Ds() {
        var r = Random(seed: 34591)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let m: Physics3D.b3Matrix2 = r.mat2(-8 ... 8)
            let b: Physics3D.b3Vec2 = r.vec2(-8 ... 8)
            let ours = Physics3D.b3Solve2(m, b)
            let theirs = CBox3DInternal.b3x_Solve2(reinterpret(m), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Solve2")
    }

    @Test func b3Blend3IsBox3Ds() {
        var r = Random(seed: 49766)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let s: Float = r.float(-8 ... 8, special: true)
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8, special: true)
            let t: Float = r.float(-8 ... 8, special: true)
            let b: Physics3D.b3Vec3 = r.vec3(-8 ... 8, special: true)
            let u: Float = r.float(-8 ... 8, special: true)
            let c: Physics3D.b3Vec3 = r.vec3(-8 ... 8, special: true)
            let ours = Physics3D.b3Blend3(s, a, t, b, u, c)
            let theirs = CBox3DInternal.b3x_Blend3(s, reinterpret(a), t, reinterpret(b), u, reinterpret(c))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Blend3")
    }

    @Test func b3ModifiedCrossIsBox3Ds() {
        var r = Random(seed: 37159)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let b: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3ModifiedCross(a, b)
            let theirs = CBox3DInternal.b3x_ModifiedCross(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3ModifiedCross")
    }

    @Test func b3MakeDiagonalMatrixIsBox3Ds() {
        var r = Random(seed: 25499)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Float = r.float(-8 ... 8)
            let b: Float = r.float(-8 ... 8)
            let c: Float = r.float(-8 ... 8)
            let ours = Physics3D.b3MakeDiagonalMatrix(a, b, c)
            let theirs = CBox3DInternal.b3x_MakeDiagonalMatrix(a, b, c)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MakeDiagonalMatrix")
    }

    @Test func b3NormalizePlaneIsBox3Ds() {
        var r = Random(seed: 44717)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let plane: Physics3D.b3Plane = r.plane(-8 ... 8)
            let ours = Physics3D.b3NormalizePlane(plane)
            let theirs = CBox3DInternal.b3x_NormalizePlane(reinterpret(plane))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3NormalizePlane")
    }

    @Test func b3MakePlaneFromNormalAndPointIsBox3Ds() {
        var r = Random(seed: 29720)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let normal: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let point: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3MakePlaneFromNormalAndPoint(normal, point)
            let theirs = CBox3DInternal.b3x_MakePlaneFromNormalAndPoint(reinterpret(normal), reinterpret(point))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MakePlaneFromNormalAndPoint")
    }

    @Test func b3MakePlaneFromPointsIsBox3Ds() {
        var r = Random(seed: 52484)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let point1: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let point2: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let point3: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3MakePlaneFromPoints(point1, point2, point3)
            let theirs = CBox3DInternal.b3x_MakePlaneFromPoints(reinterpret(point1), reinterpret(point2), reinterpret(point3))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MakePlaneFromPoints")
    }

    @Test func b3MakeNormalFromPointsIsBox3Ds() {
        var r = Random(seed: 1526)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let point1: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let point2: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let point3: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3MakeNormalFromPoints(point1, point2, point3)
            let theirs = CBox3DInternal.b3x_MakeNormalFromPoints(reinterpret(point1), reinterpret(point2), reinterpret(point3))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MakeNormalFromPoints")
    }

    @Test func b3TransformPlaneIsBox3Ds() {
        var r = Random(seed: 92277)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let transform: Physics3D.b3Transform = r.transform(-8 ... 8)
            let plane: Physics3D.b3Plane = r.plane(-8 ... 8)
            let ours = Physics3D.b3TransformPlane(transform, plane)
            let theirs = CBox3DInternal.b3x_TransformPlane(reinterpret(transform), reinterpret(plane))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3TransformPlane")
    }

    @Test func b3PlaneSeparationIsBox3Ds() {
        var r = Random(seed: 2466)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let plane: Physics3D.b3Plane = r.plane(-8 ... 8)
            let point: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3PlaneSeparation(plane, point)
            let theirs = CBox3DInternal.b3x_PlaneSeparation(reinterpret(plane), reinterpret(point))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3PlaneSeparation")
    }

    @Test func b3SignedVolumeIsBox3Ds() {
        var r = Random(seed: 60799)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let v1: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let v2: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let v3: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let p: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3SignedVolume(v1, v2, v3, p)
            let theirs = CBox3DInternal.b3x_SignedVolume(reinterpret(v1), reinterpret(v2), reinterpret(v3), reinterpret(p))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3SignedVolume")
    }

    @Test func b3IsWithinSegmentsIsBox3Ds() {
        var r = Random(seed: 24524)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let result: Physics3D.b3SegmentDistanceResult = r.segmentResult()
            var resultTheirs: CBox3D.b3SegmentDistanceResult = reinterpret(result)
            let ours = Physics3D.b3IsWithinSegments(result)
            let theirs = CBox3DInternal.b3x_IsWithinSegments(&resultTheirs)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3IsWithinSegments")
    }

    @Test func b3RotateInertiaIsBox3Ds() {
        var r = Random(seed: 5319)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let q: Physics3D.b3Quat = r.quat()
            let centralInertia: Physics3D.b3Matrix3 = r.mat3(-8 ... 8)
            let ours = Physics3D.b3RotateInertia(q, centralInertia)
            let theirs = CBox3DInternal.b3x_RotateInertia(reinterpret(q), reinterpret(centralInertia))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3RotateInertia")
    }

    @Test func b3TransformInertiaIsBox3Ds() {
        var r = Random(seed: 78576)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let transform: Physics3D.b3Transform = r.transform(-8 ... 8)
            let centralInertia: Physics3D.b3Matrix3 = r.mat3(-8 ... 8)
            let mass: Float = r.float(-8 ... 8)
            let ours = Physics3D.b3TransformInertia(transform, centralInertia, mass)
            let theirs = CBox3DInternal.b3x_TransformInertia(reinterpret(transform), reinterpret(centralInertia), mass)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3TransformInertia")
    }

    @Test func b3AABB_AddPointIsBox3Ds() {
        var r = Random(seed: 30284)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3AABB = r.next() % 8 == 0 ? Physics3D.b3AABB(lowerBound: r.vec3(-8 ... 8, special: true), upperBound: r.vec3(-8 ... 8, special: true)) : r.aabb(-8 ... 8)
            let point: Physics3D.b3Vec3 = r.vec3(-8 ... 8, special: true)
            let ours = Physics3D.b3AABB_AddPoint(a, point)
            let theirs = CBox3DInternal.b3x_AABB_AddPoint(reinterpret(a), reinterpret(point))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3AABB_AddPoint")
    }

    @Test func b3CTZ32IsBox3Ds() {
        var r = Random(seed: 39852)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let block: UInt32 = UInt32(truncatingIfNeeded: r.next()) >> UInt32(r.int(0 ... 31)) | 1
            let ours = Physics3D.b3CTZ32(block)
            let theirs = CBox3DInternal.b3x_CTZ32(block)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3CTZ32")
    }

    @Test func b3CLZ32IsBox3Ds() {
        var r = Random(seed: 1244)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let value: UInt32 = UInt32(truncatingIfNeeded: r.next()) >> UInt32(r.int(0 ... 31)) | 1
            let ours = Physics3D.b3CLZ32(value)
            let theirs = CBox3DInternal.b3x_CLZ32(value)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3CLZ32")
    }

    @Test func b3CTZ64IsBox3Ds() {
        var r = Random(seed: 40700)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let block: UInt64 = r.next() >> UInt64(r.int(0 ... 63)) | 1
            let ours = Physics3D.b3CTZ64(block)
            let theirs = CBox3DInternal.b3x_CTZ64(block)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3CTZ64")
    }

    @Test func b3PopCount64IsBox3Ds() {
        var r = Random(seed: 81633)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let block: UInt64 = r.next() >> UInt64(r.int(0 ... 63)) | 1
            let ours = Physics3D.b3PopCount64(block)
            let theirs = CBox3DInternal.b3x_PopCount64(block)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3PopCount64")
    }

    @Test func b3IsPowerOf2IsBox3Ds() {
        var r = Random(seed: 71259)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let x: Int32 = r.int32(1 ... 100_000)
            let ours = Physics3D.b3IsPowerOf2(x)
            let theirs = CBox3DInternal.b3x_IsPowerOf2(x)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3IsPowerOf2")
    }

    @Test func b3BoundingPowerOf2IsBox3Ds() {
        var r = Random(seed: 23102)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let x: Int32 = r.int32(2 ... 100_000)
            let ours = Physics3D.b3BoundingPowerOf2(x)
            let theirs = CBox3DInternal.b3x_BoundingPowerOf2(x)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3BoundingPowerOf2")
    }

    @Test func b3RoundUpPowerOf2IsBox3Ds() {
        var r = Random(seed: 19199)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let x: Int32 = r.int32(2 ... 100_000)
            let ours = Physics3D.b3RoundUpPowerOf2(x)
            let theirs = CBox3DInternal.b3x_RoundUpPowerOf2(x)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3RoundUpPowerOf2")
    }

    @Test func b3LowerPowerOf2ExponentIsBox3Ds() {
        var r = Random(seed: 71302)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let x: Int32 = r.int32(1 ... 100_000)
            let ours = Physics3D.b3LowerPowerOf2Exponent(x)
            let theirs = CBox3DInternal.b3x_LowerPowerOf2Exponent(x)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3LowerPowerOf2Exponent")
    }

    @Test func b3ComputeCosSinIsBox3Ds() {
        var r = Random(seed: 45544)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let radians: Float = r.float(-100 ... 100)
            let ours = Physics3D.b3ComputeCosSin(radians)
            let theirs = CBox3D.b3ComputeCosSin(radians)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3ComputeCosSin")
    }

    @Test func b3MakeQuatFromMatrixIsBox3Ds() {
        var r = Random(seed: 71242)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let m: Physics3D.b3Matrix3 = r.mat3(-8 ... 8)
            var mTheirs: CBox3D.b3Matrix3 = reinterpret(m)
            let ours = Physics3D.b3MakeQuatFromMatrix(m)
            let theirs = CBox3D.b3MakeQuatFromMatrix(&mTheirs)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MakeQuatFromMatrix")
    }

    @Test func b3ComputeQuatBetweenUnitVectorsIsBox3Ds() {
        var r = Random(seed: 69403)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let v1: Physics3D.b3Vec3 = r.unitVec3()
            let v2: Physics3D.b3Vec3 = r.unitVec3()
            let ours = Physics3D.b3ComputeQuatBetweenUnitVectors(v1, v2)
            let theirs = CBox3D.b3ComputeQuatBetweenUnitVectors(reinterpret(v1), reinterpret(v2))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3ComputeQuatBetweenUnitVectors")
    }

    @Test func b3SteinerIsBox3Ds() {
        var r = Random(seed: 62884)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let mass: Float = r.float(-8 ... 8)
            let origin: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3Steiner(mass, origin)
            let theirs = CBox3D.b3Steiner(mass, reinterpret(origin))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Steiner")
    }

    @Test func b3PointToSegmentDistanceIsBox3Ds() {
        var r = Random(seed: 59664)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let b: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let q: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3PointToSegmentDistance(a, b, q)
            let theirs = CBox3D.b3PointToSegmentDistance(reinterpret(a), reinterpret(b), reinterpret(q))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3PointToSegmentDistance")
    }

    @Test func b3LineDistanceIsBox3Ds() {
        var r = Random(seed: 34745)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let p1: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let d1: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let p2: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let d2: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3LineDistance(p1, d1, p2, d2)
            let theirs = CBox3D.b3LineDistance(reinterpret(p1), reinterpret(d1), reinterpret(p2), reinterpret(d2))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3LineDistance")
    }

    @Test func b3SegmentDistanceIsBox3Ds() {
        var r = Random(seed: 77813)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let p1: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let q1: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let p2: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let q2: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3SegmentDistance(p1, q1, p2, q2)
            let theirs = CBox3D.b3SegmentDistance(reinterpret(p1), reinterpret(q1), reinterpret(p2), reinterpret(q2))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3SegmentDistance")
    }

    @Test func b3IsValidFloatIsBox3Ds() {
        var r = Random(seed: 15676)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Float = r.float(-8 ... 8, special: true)
            let ours = Physics3D.b3IsValidFloat(a)
            let theirs = CBox3D.b3IsValidFloat(a)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3IsValidFloat")
    }

    @Test func b3IsValidVec3IsBox3Ds() {
        var r = Random(seed: 34307)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8, special: true)
            let ours = Physics3D.b3IsValidVec3(a)
            let theirs = CBox3D.b3IsValidVec3(reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3IsValidVec3")
    }

    @Test func b3IsValidQuatIsBox3Ds() {
        var r = Random(seed: 34491)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let q: Physics3D.b3Quat = r.quat()
            let ours = Physics3D.b3IsValidQuat(q)
            let theirs = CBox3D.b3IsValidQuat(reinterpret(q))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3IsValidQuat")
    }

    @Test func b3IsValidTransformIsBox3Ds() {
        var r = Random(seed: 13603)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Transform = r.transform(-8 ... 8)
            let ours = Physics3D.b3IsValidTransform(a)
            let theirs = CBox3D.b3IsValidTransform(reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3IsValidTransform")
    }

    @Test func b3IsValidMatrix3IsBox3Ds() {
        var r = Random(seed: 52144)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Matrix3 = r.mat3(-8 ... 8)
            let ours = Physics3D.b3IsValidMatrix3(a)
            let theirs = CBox3D.b3IsValidMatrix3(reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3IsValidMatrix3")
    }

    @Test func b3IsValidAABBIsBox3Ds() {
        var r = Random(seed: 68242)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3AABB = r.next() % 8 == 0 ? Physics3D.b3AABB(lowerBound: r.vec3(-8 ... 8, special: true), upperBound: r.vec3(-8 ... 8, special: true)) : r.aabb(-8 ... 8)
            let ours = Physics3D.b3IsValidAABB(a)
            let theirs = CBox3D.b3IsValidAABB(reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3IsValidAABB")
    }

    @Test func b3IsBoundedAABBIsBox3Ds() {
        var r = Random(seed: 7420)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3AABB = r.next() % 8 == 0 ? Physics3D.b3AABB(lowerBound: r.vec3(-8 ... 8, special: true), upperBound: r.vec3(-8 ... 8, special: true)) : r.aabb(-8 ... 8)
            let ours = Physics3D.b3IsBoundedAABB(a)
            let theirs = CBox3D.b3IsBoundedAABB(reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3IsBoundedAABB")
    }

    @Test func b3IsSaneAABBIsBox3Ds() {
        var r = Random(seed: 62665)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3AABB = r.next() % 8 == 0 ? Physics3D.b3AABB(lowerBound: r.vec3(-8 ... 8, special: true), upperBound: r.vec3(-8 ... 8, special: true)) : r.aabb(-8 ... 8)
            let ours = Physics3D.b3IsSaneAABB(a)
            let theirs = CBox3D.b3IsSaneAABB(reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3IsSaneAABB")
    }

    @Test func b3IsValidPlaneIsBox3Ds() {
        var r = Random(seed: 33263)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Plane = r.plane(-8 ... 8)
            let ours = Physics3D.b3IsValidPlane(a)
            let theirs = CBox3D.b3IsValidPlane(reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3IsValidPlane")
    }

    @Test func b3IsValidPositionIsBox3Ds() {
        var r = Random(seed: 42150)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let p: Physics3D.b3Pos = r.vec3(-8 ... 8, special: true)
            let ours = Physics3D.b3IsValidPosition(p)
            let theirs = CBox3D.b3IsValidPosition(reinterpret(p))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3IsValidPosition")
    }

    @Test func b3IsValidWorldTransformIsBox3Ds() {
        var r = Random(seed: 60739)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let t: Physics3D.b3WorldTransform = r.transform(-8 ... 8)
            let ours = Physics3D.b3IsValidWorldTransform(t)
            let theirs = CBox3D.b3IsValidWorldTransform(reinterpret(t))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3IsValidWorldTransform")
    }

    @Test func b3ClosestPointOnTriangleIsBox3Ds() {
        var r = Random(seed: 2985)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let b: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let c: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let p: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3ClosestPointOnTriangle(a, b, c, p)
            let theirs = CBox3DInternal.b3ClosestPointOnTriangle(reinterpret(a), reinterpret(b), reinterpret(c), reinterpret(p))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3ClosestPointOnTriangle")
    }

    @Test func b3SphereInertiaIsBox3Ds() {
        var r = Random(seed: 57171)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let mass: Float = r.float(-8 ... 8)
            let radius: Float = r.float(0.01 ... 4)
            let ours = Physics3D.b3SphereInertia(mass, radius)
            let theirs = CBox3DInternal.b3SphereInertia(mass, radius)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3SphereInertia")
    }

    @Test func b3CylinderInertiaIsBox3Ds() {
        var r = Random(seed: 48781)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let mass: Float = r.float(-8 ... 8)
            let radius: Float = r.float(0.01 ... 4)
            let height: Float = r.float(0.01 ... 4)
            let ours = Physics3D.b3CylinderInertia(mass, radius, height)
            let theirs = CBox3DInternal.b3CylinderInertia(mass, radius, height)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3CylinderInertia")
    }

    @Test func b3BoxInertiaIsBox3Ds() {
        var r = Random(seed: 85967)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let mass: Float = r.float(-8 ... 8)
            let min: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let max: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3BoxInertia(mass, min, max)
            let theirs = CBox3DInternal.b3BoxInertia(mass, reinterpret(min), reinterpret(max))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3BoxInertia")
    }
}

