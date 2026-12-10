//
//  AABBTests+Generated.swift
//  Physics3DTests
//
//  Generated: each of Box3D's aabb.h and aabb.c,
//  over random inputs, against Physics3D's, bit for bit: the wide float's
//  bit-level operations to the NaN, the rest with any NaN equal to any
//  other. Box3D's static inline functions are called through their `b3x_`
//  wrappers.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

extension AABBTests {

    @Test func b3PerimeterIsBox3Ds() {
        var r = Random(seed: 40773)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3AABB = r.next() % 8 == 0 ? Physics3D.b3AABB(lowerBound: r.vec3(-8 ... 8, special: true), upperBound: r.vec3(-8 ... 8, special: true)) : r.aabb(-8 ... 8)
            let ours = Physics3D.b3Perimeter(a)
            let theirs = CBox3DInternal.b3x_Perimeter(reinterpret(a))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3Perimeter")
    }

    @Test func b3EnlargeAABBIsBox3Ds() {
        var r = Random(seed: 60850)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3AABB = r.next() % 8 == 0 ? Physics3D.b3AABB(lowerBound: r.vec3(-8 ... 8, special: true), upperBound: r.vec3(-8 ... 8, special: true)) : r.aabb(-8 ... 8)
            let b: Physics3D.b3AABB = r.next() % 8 == 0 ? Physics3D.b3AABB(lowerBound: r.vec3(-8 ... 8, special: true), upperBound: r.vec3(-8 ... 8, special: true)) : r.aabb(-8 ... 8)
            var aOurs = a
            var aTheirs: CBox3D.b3AABB = reinterpret(a)
            let ours = Physics3D.b3EnlargeAABB(&aOurs, b)
            let theirs = CBox3DInternal.b3x_EnlargeAABB(&aTheirs, reinterpret(b))
            if !(sameWords(ours, theirs) && sameWords(aOurs, aTheirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3EnlargeAABB")
    }

    @Test func b3FarthestPointOnAABBIsBox3Ds() {
        var r = Random(seed: 52205)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let b: Physics3D.b3AABB = r.next() % 8 == 0 ? Physics3D.b3AABB(lowerBound: r.vec3(-8 ... 8, special: true), upperBound: r.vec3(-8 ... 8, special: true)) : r.aabb(-8 ... 8)
            let p: Physics3D.b3Vec3 = r.vec3(-8 ... 8, special: true)
            let ours = Physics3D.b3FarthestPointOnAABB(b, p)
            let theirs = CBox3DInternal.b3x_FarthestPointOnAABB(reinterpret(b), reinterpret(p))
            if !(sameWords(ours, theirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3FarthestPointOnAABB")
    }

    @Test func b3RayCastAABBIsBox3Ds() {
        var r = Random(seed: 78734)
        var wrong = 0
        for _ in 0 ..< 2_000 {
            let a: Physics3D.b3AABB = r.aabb(-8 ... 8)
            let p1: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let p2: Physics3D.b3Vec3 = r.vec3(-8 ... 8)
            let minFraction: Float = r.float(-8 ... 8)
            let maxFraction: Float = r.float(-8 ... 8)
            var minFractionOurs = minFraction
            var minFractionTheirs: Float = minFraction
            var maxFractionOurs = maxFraction
            var maxFractionTheirs: Float = maxFraction
            let ours = Physics3D.b3RayCastAABB(a, p1, p2, &minFractionOurs, &maxFractionOurs)
            let theirs = CBox3DInternal.b3RayCastAABB(reinterpret(a), reinterpret(p1), reinterpret(p2), &minFractionTheirs, &maxFractionTheirs)
            if !(sameWords(ours, theirs) && sameWords(minFractionOurs, minFractionTheirs) && sameWords(maxFractionOurs, maxFractionTheirs)) {
                wrong += 1
            }
        }
        #expect(wrong == 0, "b3RayCastAABB")
    }
}

