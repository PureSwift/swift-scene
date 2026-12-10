//
//  SIMDTests.swift
//  Physics3DTests
//
//  Box3D's simd.h, simd_neon.h and simd.c against Physics3D's, on arm64
//  where Box3D's oracle is its NEON build. The generated tests in
//  SIMDTests+Generated.swift call each function over random inputs, a
//  NaN, a signed zero or an infinity in one lane of eight; these check
//  the functions over pointers and the vectorized AABB.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

@Suite struct SIMDTests {

    @Test func widthIsBox3Ds() {
        #expect(Physics3D.b3GetSIMDWidth() == 4)
        #if arch(arm64)
        #expect(CBox3DInternal.b3GetSIMDWidth() == 4)
        #endif
    }

    /// FMIN and FMAX of AArch64 on every pair of special values.
    @Test func neonMinAndMaxOfSpecialValues() {
        for a in Random.specials {
            for b in Random.specials {
                let ours = (Physics3D.b3NeonMin(a, b), Physics3D.b3NeonMax(a, b))
                #if arch(arm64)
                let min = CBox3DInternal.b3x_MinW4(SIMD4(repeating: a), SIMD4(repeating: b))[0]
                let max = CBox3DInternal.b3x_MaxW4(SIMD4(repeating: a), SIMD4(repeating: b))[0]
                #expect(ours.0.bitPattern == min.bitPattern, "min(\(a), \(b))")
                #expect(ours.1.bitPattern == max.bitPattern, "max(\(a), \(b))")
                #endif
                if !a.isNaN && !b.isNaN {
                    #expect(ours.0 == Swift.min(a, b) && ours.1 == Swift.max(a, b))
                }
            }
        }
    }

    #if arch(arm64)

    @Test func loadsAndStoresAreBox3Ds() {
        var r = Random(seed: 31)
        for _ in 0 ..< 1_000 {
            let data = (0 ..< 12).map { _ in r.float(-8 ... 8, signaling: true) }
            let ints = (0 ..< 8).map { _ in Int32(r.int(0 ... 2)) }
            data.withUnsafeBufferPointer { p in
                let d = p.baseAddress!
                #expect(bytes(Physics3D.b3LoadW4(d)) == bytes(CBox3DInternal.b3x_LoadW4(d)))
                #expect(bytes(Physics3D.b3LoadVW4(d, d + 4, d + 8)) == bytes(CBox3DInternal.b3x_LoadVW4(d, d + 4, d + 8)))
                #expect(bytes(Physics3D.b3LoadV(d)) == bytes(CBox3DInternal.b3x_LoadV(d)))
            }
            ints.withUnsafeBufferPointer { p in
                let i = p.baseAddress!
                #expect(bytes(Physics3D.b3SoftMaskW4(i, i + 4)) == bytes(CBox3DInternal.b3x_SoftMaskW4(i, i + 4)))
            }
            let w = r.vec3w4(-8 ... 8)
            var ours = [Float](repeating: 0, count: 12)
            var theirs = [Float](repeating: 0, count: 12)
            ours.withUnsafeMutableBufferPointer { p in
                let d = p.baseAddress!
                Physics3D.b3StoreVW4(d, d + 4, d + 8, w)
            }
            theirs.withUnsafeMutableBufferPointer { p in
                let d = p.baseAddress!
                CBox3DInternal.b3x_StoreVW4(d, d + 4, d + 8, toC(w))
            }
            #expect(ours.map(\.bitPattern) == theirs.map(\.bitPattern))
            ours.withUnsafeMutableBufferPointer { Physics3D.b3StoreW4($0.baseAddress!, w.Y) }
            theirs.withUnsafeMutableBufferPointer { CBox3DInternal.b3x_StoreW4($0.baseAddress!, toC(w.Y)) }
            #expect(ours.map(\.bitPattern) == theirs.map(\.bitPattern))
        }
    }

    @Test func transposeIsBox3Ds() {
        var r = Random(seed: 32)
        for _ in 0 ..< 100 {
            let rows = (r.w4(-8 ... 8), r.w4(-8 ... 8), r.w4(-8 ... 8), r.w4(-8 ... 8))
            var c0 = Physics3D.b3FloatW4(), c1 = Physics3D.b3FloatW4(), c2 = Physics3D.b3FloatW4(), c3 = Physics3D.b3FloatW4()
            Physics3D.b3TransposeW4(rows.0, rows.1, rows.2, rows.3, &c0, &c1, &c2, &c3)
            var d0 = SIMD4<Float>(), d1 = SIMD4<Float>(), d2 = SIMD4<Float>(), d3 = SIMD4<Float>()
            CBox3DInternal.b3x_TransposeW4(toC(rows.0), toC(rows.1), toC(rows.2), toC(rows.3), &d0, &d1, &d2, &d3)
            #expect(bytes((c0, c1, c2, c3)) == bytes((d0, d1, d2, d3)))
        }
    }

    /// The vectorized AABB functions, through `b3AABB` as C stores them.
    @Test func vectorizedBoundingBoxesAreBox3Ds() {
        var r = Random(seed: 33)
        for _ in 0 ..< 2_000 {
            let special = r.next() % 4 == 0
            let a = Physics3D.b3AABB(lowerBound: r.vec3(-8 ... 8, special: special), upperBound: r.vec3(-8 ... 8, special: special))
            let b = Physics3D.b3AABB(lowerBound: r.vec3(-8 ... 8, special: special), upperBound: r.vec3(-8 ... 8, special: special))
            var ca: CBox3D.b3AABB = reinterpret(a)
            var cb: CBox3D.b3AABB = reinterpret(b)

            // b3UnionAABBV through b3StoreAABBV, on both conditions.
            let condition = r.bool()
            var ours = a
            Physics3D.b3StoreAABBV(&ours, Physics3D.b3UnionAABBV(Physics3D.b3LoadAABBV(a), Physics3D.b3LoadAABBV(b)), condition)
            var theirs = ca
            CBox3DInternal.b3x_StoreAABBV(&theirs, CBox3DInternal.b3x_UnionAABBV(CBox3DInternal.b3x_LoadAABBV(&ca), CBox3DInternal.b3x_LoadAABBV(&cb)), condition)
            #expect(bytes(ours) == bytes(theirs))

            #expect(Physics3D.b3OverlapAABBV(Physics3D.b3LoadAABBV(a), Physics3D.b3LoadAABBV(b)) == CBox3DInternal.b3x_OverlapAABBV(CBox3DInternal.b3x_LoadAABBV(&ca), CBox3DInternal.b3x_LoadAABBV(&cb)))

            // Sibling pairs of tree nodes.
            let pair = [Physics3D.b3TreeNode(aabb: a, flagIndex: 7, height: 1), Physics3D.b3TreeNode(aabb: b, flagIndex: 9, height: 2)]
            let cPair: [CBox3D.b3TreeNode] = pair.map { reinterpret($0) }
            var unionOurs = Physics3D.b3AABB()
            var unionTheirs = CBox3D.b3AABB()
            pair.withUnsafeBufferPointer { Physics3D.b3StoreAABBV(&unionOurs, Physics3D.b3UnionPairV($0.baseAddress!), true) }
            cPair.withUnsafeBufferPointer { CBox3DInternal.b3x_StoreAABBV(&unionTheirs, CBox3DInternal.b3x_UnionPairV($0.baseAddress!), true) }
            #expect(bytes(unionOurs) == bytes(unionTheirs))

            let overlapOurs = pair.withUnsafeBufferPointer { Physics3D.b3OverlapNode(Physics3D.b3LoadAABBV(a), $0.baseAddress! + 1) }
            let overlapTheirs = cPair.withUnsafeBufferPointer { CBox3DInternal.b3x_OverlapNode(CBox3DInternal.b3x_LoadAABBV(&ca), $0.baseAddress! + 1) }
            #expect(overlapOurs == overlapTheirs)
        }
    }

    #endif
}
