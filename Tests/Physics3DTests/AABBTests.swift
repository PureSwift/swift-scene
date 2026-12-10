//
//  AABBTests.swift
//  Physics3DTests
//
//  Box3D's aabb.h and aabb.c against Physics3D's: the generated tests in
//  AABBTests+Generated.swift call each function over random inputs; these
//  check the cases random inputs rarely reach.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

@Suite struct AABBTests {

    /// Rays along an axis, degenerate rays and rays starting inside.
    @Test func rayCastEdgeCasesAreBox3Ds() {
        var r = Random(seed: 21)
        for _ in 0 ..< 5_000 {
            let box = r.aabb(-4 ... 4)
            var p1 = r.vec3(-8 ... 8)
            var p2 = r.vec3(-8 ... 8)
            switch r.int(0 ... 3) {
            case 0:
                p2 = p1
            case 1:
                p2.y = p1.y
                p2.z = p1.z
            case 2:
                p1 = Physics3D.b3AABB_Center(box)
            default:
                break
            }
            var minOurs: Float = -1, maxOurs: Float = -1
            var minTheirs: Float = -1, maxTheirs: Float = -1
            let ours = Physics3D.b3RayCastAABB(box, p1, p2, &minOurs, &maxOurs)
            let theirs = CBox3DInternal.b3RayCastAABB(reinterpret(box), reinterpret(p1), reinterpret(p2), &minTheirs, &maxTheirs)
            #expect(ours == theirs && same(minOurs, minTheirs) && same(maxOurs, maxTheirs))
        }
    }
}
