//
//  SIMDTests+Generated.swift
//  Physics3DTests
//
//  Generated: each of Box3D's simd.h, simd_neon.h and simd.c, the NEON build,
//  over random inputs, against Physics3D's, bit for bit: the wide float's
//  bit-level operations to the NaN, the rest with any NaN equal to any
//  other. Box3D's static inline functions are called through their `b3x_`
//  wrappers.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing
#if arch(arm64)
extension SIMDTests {

    @Test func b3ZeroW4IsBox3Ds() {
        var r = Random(seed: 27041)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let ours = Physics3D.b3ZeroW4()
            let theirs = CBox3DInternal.b3x_ZeroW4()
            if !(bytes(ours) == bytes(theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3ZeroW4")
    }

    @Test func b3SplatW4IsBox3Ds() {
        var r = Random(seed: 80122)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let scalar: Float = r.float(-8 ... 8)
            let ours = Physics3D.b3SplatW4(scalar)
            let theirs = CBox3DInternal.b3x_SplatW4(scalar)
            if !(bytes(ours) == bytes(theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3SplatW4")
    }

    @Test func b3SetW4IsBox3Ds() {
        var r = Random(seed: 56114)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Float = r.float(-8 ... 8)
            let b: Float = r.float(-8 ... 8)
            let c: Float = r.float(-8 ... 8)
            let d: Float = r.float(-8 ... 8)
            let ours = Physics3D.b3SetW4(a, b, c, d)
            let theirs = CBox3DInternal.b3x_SetW4(a, b, c, d)
            if !(bytes(ours) == bytes(theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3SetW4")
    }

    @Test func b3NegW4IsBox3Ds() {
        var r = Random(seed: 75436)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let ours = Physics3D.b3NegW4(a)
            let theirs = CBox3DInternal.b3x_NegW4(toC(a))
            if !(bytes(ours) == bytes(theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3NegW4")
    }

    @Test func b3AbsW4IsBox3Ds() {
        var r = Random(seed: 52560)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let ours = Physics3D.b3AbsW4(a)
            let theirs = CBox3DInternal.b3x_AbsW4(toC(a))
            if !(bytes(ours) == bytes(theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3AbsW4")
    }

    @Test func b3AddW4IsBox3Ds() {
        var r = Random(seed: 51079)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let b: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let ours = Physics3D.b3AddW4(a, b)
            let theirs = CBox3DInternal.b3x_AddW4(toC(a), toC(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3AddW4")
    }

    @Test func b3SubW4IsBox3Ds() {
        var r = Random(seed: 3373)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let b: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let ours = Physics3D.b3SubW4(a, b)
            let theirs = CBox3DInternal.b3x_SubW4(toC(a), toC(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3SubW4")
    }

    @Test func b3MulW4IsBox3Ds() {
        var r = Random(seed: 39974)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let b: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let ours = Physics3D.b3MulW4(a, b)
            let theirs = CBox3DInternal.b3x_MulW4(toC(a), toC(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MulW4")
    }

    @Test func b3DivW4IsBox3Ds() {
        var r = Random(seed: 23926)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let b: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let ours = Physics3D.b3DivW4(a, b)
            let theirs = CBox3DInternal.b3x_DivW4(toC(a), toC(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3DivW4")
    }

    @Test func b3SqrtW4IsBox3Ds() {
        var r = Random(seed: 11740)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let ours = Physics3D.b3SqrtW4(a)
            let theirs = CBox3DInternal.b3x_SqrtW4(toC(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3SqrtW4")
    }

    @Test func b3MulAddW4IsBox3Ds() {
        var r = Random(seed: 2443)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let b: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let c: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let ours = Physics3D.b3MulAddW4(a, b, c)
            let theirs = CBox3DInternal.b3x_MulAddW4(toC(a), toC(b), toC(c))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MulAddW4")
    }

    @Test func b3MinW4IsBox3Ds() {
        var r = Random(seed: 28205)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let b: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let ours = Physics3D.b3MinW4(a, b)
            let theirs = CBox3DInternal.b3x_MinW4(toC(a), toC(b))
            if !(bytes(ours) == bytes(theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MinW4")
    }

    @Test func b3MaxW4IsBox3Ds() {
        var r = Random(seed: 46722)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let b: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let ours = Physics3D.b3MaxW4(a, b)
            let theirs = CBox3DInternal.b3x_MaxW4(toC(a), toC(b))
            if !(bytes(ours) == bytes(theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MaxW4")
    }

    @Test func b3AndW4IsBox3Ds() {
        var r = Random(seed: 65827)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let b: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let ours = Physics3D.b3AndW4(a, b)
            let theirs = CBox3DInternal.b3x_AndW4(toC(a), toC(b))
            if !(bytes(ours) == bytes(theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3AndW4")
    }

    @Test func b3OrW4IsBox3Ds() {
        var r = Random(seed: 75800)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let b: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let ours = Physics3D.b3OrW4(a, b)
            let theirs = CBox3DInternal.b3x_OrW4(toC(a), toC(b))
            if !(bytes(ours) == bytes(theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3OrW4")
    }

    @Test func b3AndNotW4IsBox3Ds() {
        var r = Random(seed: 9501)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let b: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let ours = Physics3D.b3AndNotW4(a, b)
            let theirs = CBox3DInternal.b3x_AndNotW4(toC(a), toC(b))
            if !(bytes(ours) == bytes(theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3AndNotW4")
    }

    @Test func b3GreaterThanW4IsBox3Ds() {
        var r = Random(seed: 53814)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let b: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let ours = Physics3D.b3GreaterThanW4(a, b)
            let theirs = CBox3DInternal.b3x_GreaterThanW4(toC(a), toC(b))
            if !(bytes(ours) == bytes(theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3GreaterThanW4")
    }

    @Test func b3LessThanW4IsBox3Ds() {
        var r = Random(seed: 3875)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let b: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let ours = Physics3D.b3LessThanW4(a, b)
            let theirs = CBox3DInternal.b3x_LessThanW4(toC(a), toC(b))
            if !(bytes(ours) == bytes(theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3LessThanW4")
    }

    @Test func b3EqualsW4IsBox3Ds() {
        var r = Random(seed: 36354)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let b: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let ours = Physics3D.b3EqualsW4(a, b)
            let theirs = CBox3DInternal.b3x_EqualsW4(toC(a), toC(b))
            if !(bytes(ours) == bytes(theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3EqualsW4")
    }

    @Test func b3AllZeroW4IsBox3Ds() {
        var r = Random(seed: 72880)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let ours = Physics3D.b3AllZeroW4(a)
            let theirs = CBox3DInternal.b3x_AllZeroW4(toC(a))
            if !(bytes(ours) == bytes(theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3AllZeroW4")
    }

    @Test func b3AnyTrueW4IsBox3Ds() {
        var r = Random(seed: 82103)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let mask: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let ours = Physics3D.b3AnyTrueW4(mask)
            let theirs = CBox3DInternal.b3x_AnyTrueW4(toC(mask))
            if !(bytes(ours) == bytes(theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3AnyTrueW4")
    }

    @Test func b3MoveMaskW4IsBox3Ds() {
        var r = Random(seed: 6128)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let mask: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let ours = Physics3D.b3MoveMaskW4(mask)
            let theirs = CBox3DInternal.b3x_MoveMaskW4(toC(mask))
            if !(bytes(ours) == bytes(theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MoveMaskW4")
    }

    @Test func b3BlendW4IsBox3Ds() {
        var r = Random(seed: 93301)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let b: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let mask: Physics3D.b3FloatW4 = r.mask()
            let ours = Physics3D.b3BlendW4(a, b, mask)
            let theirs = CBox3DInternal.b3x_BlendW4(toC(a), toC(b), toC(mask))
            if !(bytes(ours) == bytes(theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3BlendW4")
    }

    @Test func b3EmbedIndexW4IsBox3Ds() {
        var r = Random(seed: 39209)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let value: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let baseIndex: Int32 = r.int32(0 ... 1000) & ~3
            let bitCount: Int32 = r.int32(1 ... 23)
            let ours = Physics3D.b3EmbedIndexW4(value, baseIndex, bitCount)
            let theirs = CBox3DInternal.b3x_EmbedIndexW4(toC(value), baseIndex, bitCount)
            if !(bytes(ours) == bytes(theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3EmbedIndexW4")
    }

    @Test func b3MinIndexW4IsBox3Ds() {
        var r = Random(seed: 19890)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let bitCount: Int32 = r.int32(1 ... 23)
            let ours = Physics3D.b3MinIndexW4(a, bitCount)
            let theirs = CBox3DInternal.b3x_MinIndexW4(toC(a), bitCount)
            if !(bytes(ours) == bytes(theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MinIndexW4")
    }

    @Test func b3OverlapVIsBox3Ds() {
        var r = Random(seed: 6754)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3AABB = r.next() % 8 == 0 ? Physics3D.b3AABB(lowerBound: r.vec3(-8 ... 8, special: true), upperBound: r.vec3(-8 ... 8, special: true)) : r.aabb(-8 ... 8)
            let b: Physics3D.b3AABB = r.next() % 8 == 0 ? Physics3D.b3AABB(lowerBound: r.vec3(-8 ... 8, special: true), upperBound: r.vec3(-8 ... 8, special: true)) : r.aabb(-8 ... 8)
            var aTheirs: CBox3D.b3AABB = reinterpret(a)
            var bTheirs: CBox3D.b3AABB = reinterpret(b)
            let ours = Physics3D.b3OverlapV(a, b)
            let theirs = CBox3DInternal.b3x_OverlapV(&aTheirs, &bTheirs)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3OverlapV")
    }

    @Test func b3Atan2W4IsBox3Ds() {
        var r = Random(seed: 61502)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let y: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let x: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let ours = Physics3D.b3Atan2W4(y, x)
            let theirs = CBox3DInternal.b3x_Atan2W4(toC(y), toC(x))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Atan2W4")
    }

    @Test func b3AddVIsBox3Ds() {
        var r = Random(seed: 24899)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let b: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let ours = Physics3D.b3AddV(a, b)
            let theirs = CBox3DInternal.b3x_AddV(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3AddV")
    }

    @Test func b3SubVIsBox3Ds() {
        var r = Random(seed: 46680)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let b: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let ours = Physics3D.b3SubV(a, b)
            let theirs = CBox3DInternal.b3x_SubV(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3SubV")
    }

    @Test func b3MulVIsBox3Ds() {
        var r = Random(seed: 42326)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let b: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let ours = Physics3D.b3MulV(a, b)
            let theirs = CBox3DInternal.b3x_MulV(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MulV")
    }

    @Test func b3DivVIsBox3Ds() {
        var r = Random(seed: 40209)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let b: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let ours = Physics3D.b3DivV(a, b)
            let theirs = CBox3DInternal.b3x_DivV(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3DivV")
    }

    @Test func b3NegVIsBox3Ds() {
        var r = Random(seed: 34945)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let ours = Physics3D.b3NegV(a)
            let theirs = CBox3DInternal.b3x_NegV(reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3NegV")
    }

    @Test func b3ZeroVIsBox3Ds() {
        var r = Random(seed: 24606)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let ours = Physics3D.b3ZeroV()
            let theirs = CBox3DInternal.b3x_ZeroV()
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3ZeroV")
    }

    @Test func b3GetXVIsBox3Ds() {
        var r = Random(seed: 23625)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let ours = Physics3D.b3GetXV(a)
            let theirs = CBox3DInternal.b3x_GetXV(reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3GetXV")
    }

    @Test func b3GetYVIsBox3Ds() {
        var r = Random(seed: 67978)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let ours = Physics3D.b3GetYV(a)
            let theirs = CBox3DInternal.b3x_GetYV(reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3GetYV")
    }

    @Test func b3GetZVIsBox3Ds() {
        var r = Random(seed: 79147)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let ours = Physics3D.b3GetZV(a)
            let theirs = CBox3DInternal.b3x_GetZV(reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3GetZV")
    }

    @Test func b3GetVIsBox3Ds() {
        var r = Random(seed: 60921)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let index: Int32 = r.int32(0 ... 2)
            let ours = Physics3D.b3GetV(a, index)
            let theirs = CBox3DInternal.b3x_GetV(reinterpret(a), index)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3GetV")
    }

    @Test func b3SplatVIsBox3Ds() {
        var r = Random(seed: 1706)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let x: Float = r.float(-8 ... 8)
            let ours = Physics3D.b3SplatV(x)
            let theirs = CBox3DInternal.b3x_SplatV(x)
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3SplatV")
    }

    @Test func b3AbsVIsBox3Ds() {
        var r = Random(seed: 26247)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let ours = Physics3D.b3AbsV(a)
            let theirs = CBox3DInternal.b3x_AbsV(reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3AbsV")
    }

    @Test func b3MinVIsBox3Ds() {
        var r = Random(seed: 37316)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let b: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let ours = Physics3D.b3MinV(a, b)
            let theirs = CBox3DInternal.b3x_MinV(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MinV")
    }

    @Test func b3MaxVIsBox3Ds() {
        var r = Random(seed: 62061)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let b: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let ours = Physics3D.b3MaxV(a, b)
            let theirs = CBox3DInternal.b3x_MaxV(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MaxV")
    }

    @Test func b3CrossVIsBox3Ds() {
        var r = Random(seed: 68134)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let b: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let ours = Physics3D.b3CrossV(a, b)
            let theirs = CBox3DInternal.b3x_CrossV(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3CrossV")
    }

    @Test func b3ModifiedCrossVIsBox3Ds() {
        var r = Random(seed: 30455)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let b: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let ours = Physics3D.b3ModifiedCrossV(a, b)
            let theirs = CBox3DInternal.b3x_ModifiedCrossV(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3ModifiedCrossV")
    }

    @Test func b3AnyLess3VIsBox3Ds() {
        var r = Random(seed: 8188)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let b: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let ours = Physics3D.b3AnyLess3V(a, b)
            let theirs = CBox3DInternal.b3x_AnyLess3V(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3AnyLess3V")
    }

    @Test func b3AnyLessEq3VIsBox3Ds() {
        var r = Random(seed: 15785)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let b: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let ours = Physics3D.b3AnyLessEq3V(a, b)
            let theirs = CBox3DInternal.b3x_AnyLessEq3V(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3AnyLessEq3V")
    }

    @Test func b3AnyGreater3VIsBox3Ds() {
        var r = Random(seed: 46591)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let b: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let ours = Physics3D.b3AnyGreater3V(a, b)
            let theirs = CBox3DInternal.b3x_AnyGreater3V(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3AnyGreater3V")
    }

    @Test func b3AllLessEq3VIsBox3Ds() {
        var r = Random(seed: 14732)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let b: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let ours = Physics3D.b3AllLessEq3V(a, b)
            let theirs = CBox3DInternal.b3x_AllLessEq3V(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3AllLessEq3V")
    }

    @Test func b3SplatVW4IsBox3Ds() {
        var r = Random(seed: 32370)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let v: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let ours = Physics3D.b3SplatVW4(v)
            let theirs = CBox3DInternal.b3x_SplatVW4(reinterpret(v))
            if !(bytes(ours) == bytes(theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3SplatVW4")
    }

    @Test func b3NegVW4IsBox3Ds() {
        var r = Random(seed: 79936)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3W4 = r.vec3w4(-8 ... 8)
            let ours = Physics3D.b3NegVW4(a)
            let theirs = CBox3DInternal.b3x_NegVW4(toC(a))
            if !(bytes(ours) == bytes(theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3NegVW4")
    }

    @Test func b3MulSVW4IsBox3Ds() {
        var r = Random(seed: 97086)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let s: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let a: Physics3D.b3Vec3W4 = r.vec3w4(-8 ... 8)
            let ours = Physics3D.b3MulSVW4(s, a)
            let theirs = CBox3DInternal.b3x_MulSVW4(toC(s), toC(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MulSVW4")
    }

    @Test func b3MulSubSVW4IsBox3Ds() {
        var r = Random(seed: 6759)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3W4 = r.vec3w4(-8 ... 8)
            let s: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let b: Physics3D.b3Vec3W4 = r.vec3w4(-8 ... 8)
            let ours = Physics3D.b3MulSubSVW4(a, s, b)
            let theirs = CBox3DInternal.b3x_MulSubSVW4(toC(a), toC(s), toC(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MulSubSVW4")
    }

    @Test func b3MulAddSVW4IsBox3Ds() {
        var r = Random(seed: 84128)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3W4 = r.vec3w4(-8 ... 8)
            let s: Physics3D.b3FloatW4 = r.w4(-8 ... 8)
            let b: Physics3D.b3Vec3W4 = r.vec3w4(-8 ... 8)
            let ours = Physics3D.b3MulAddSVW4(a, s, b)
            let theirs = CBox3DInternal.b3x_MulAddSVW4(toC(a), toC(s), toC(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3MulAddSVW4")
    }

    @Test func b3SubVW4IsBox3Ds() {
        var r = Random(seed: 13995)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3W4 = r.vec3w4(-8 ... 8)
            let b: Physics3D.b3Vec3W4 = r.vec3w4(-8 ... 8)
            let ours = Physics3D.b3SubVW4(a, b)
            let theirs = CBox3DInternal.b3x_SubVW4(toC(a), toC(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3SubVW4")
    }

    @Test func b3AddVW4IsBox3Ds() {
        var r = Random(seed: 91669)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3W4 = r.vec3w4(-8 ... 8)
            let b: Physics3D.b3Vec3W4 = r.vec3w4(-8 ... 8)
            let ours = Physics3D.b3AddVW4(a, b)
            let theirs = CBox3DInternal.b3x_AddVW4(toC(a), toC(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3AddVW4")
    }

    @Test func b3DotW4IsBox3Ds() {
        var r = Random(seed: 36584)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3W4 = r.vec3w4(-8 ... 8)
            let b: Physics3D.b3Vec3W4 = r.vec3w4(-8 ... 8)
            let ours = Physics3D.b3DotW4(a, b)
            let theirs = CBox3DInternal.b3x_DotW4(toC(a), toC(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3DotW4")
    }

    @Test func b3CrossW4IsBox3Ds() {
        var r = Random(seed: 56062)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3Vec3W4 = r.vec3w4(-8 ... 8)
            let b: Physics3D.b3Vec3W4 = r.vec3w4(-8 ... 8)
            let ours = Physics3D.b3CrossW4(a, b)
            let theirs = CBox3DInternal.b3x_CrossW4(toC(a), toC(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3CrossW4")
    }

    @Test func b3TestBoundsOverlapIsBox3Ds() {
        var r = Random(seed: 87165)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let nodeMin1: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let nodeMax1: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let nodeMin2: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let nodeMax2: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let ours = Physics3D.b3TestBoundsOverlap(nodeMin1, nodeMax1, nodeMin2, nodeMax2)
            let theirs = CBox3DInternal.b3x_TestBoundsOverlap(reinterpret(nodeMin1), reinterpret(nodeMax1), reinterpret(nodeMin2), reinterpret(nodeMax2))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3TestBoundsOverlap")
    }

    @Test func b3TestBoundsRayOverlapIsBox3Ds() {
        var r = Random(seed: 10813)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let nodeMin: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let nodeMax: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let rayStart: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let rayDelta: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let ours = Physics3D.b3TestBoundsRayOverlap(nodeMin, nodeMax, rayStart, rayDelta)
            let theirs = CBox3DInternal.b3x_TestBoundsRayOverlap(reinterpret(nodeMin), reinterpret(nodeMax), reinterpret(rayStart), reinterpret(rayDelta))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3TestBoundsRayOverlap")
    }

    @Test func b3UnionVIsBox3Ds() {
        var r = Random(seed: 91253)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3AABB = r.next() % 8 == 0 ? Physics3D.b3AABB(lowerBound: r.vec3(-8 ... 8, special: true), upperBound: r.vec3(-8 ... 8, special: true)) : r.aabb(-8 ... 8)
            let b: Physics3D.b3AABB = r.next() % 8 == 0 ? Physics3D.b3AABB(lowerBound: r.vec3(-8 ... 8, special: true), upperBound: r.vec3(-8 ... 8, special: true)) : r.aabb(-8 ... 8)
            let ours = Physics3D.b3UnionV(a, b)
            let theirs = CBox3DInternal.b3x_UnionV(reinterpret(a), reinterpret(b))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3UnionV")
    }

    @Test func b3TestBoundsTriangleOverlapIsBox3Ds() {
        var r = Random(seed: 98208)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let nodeCenter: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let nodeExtent: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let vertex1: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let vertex2: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let vertex3: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let ours = Physics3D.b3TestBoundsTriangleOverlap(nodeCenter, nodeExtent, vertex1, vertex2, vertex3)
            let theirs = CBox3DInternal.b3TestBoundsTriangleOverlap(reinterpret(nodeCenter), reinterpret(nodeExtent), reinterpret(vertex1), reinterpret(vertex2), reinterpret(vertex3))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3TestBoundsTriangleOverlap")
    }

    @Test func b3IntersectRayTriangleIsBox3Ds() {
        var r = Random(seed: 23515)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let rayStart: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let rayDelta: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let vertex1: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let vertex2: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let vertex3: Physics3D.b3V32 = r.v32(-8 ... 8, special: true)
            let ours = Physics3D.b3IntersectRayTriangle(rayStart, rayDelta, vertex1, vertex2, vertex3)
            let theirs = CBox3DInternal.b3IntersectRayTriangle(reinterpret(rayStart), reinterpret(rayDelta), reinterpret(vertex1), reinterpret(vertex2), reinterpret(vertex3))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3IntersectRayTriangle")
    }
}
#endif
