//
//  MoverTests.swift
//  Physics3DTests
//
//  Box3D's mover.c against Physics3D's, over seeded random inputs, bit for
//  bit: the solved delta, the iteration count and each plane's push.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

@Suite struct MoverTests {

    /// Random planes, and planes in pairs facing each other, that the solver
    /// can't satisfy and runs out its iterations on.
    private static func planes(_ r: inout Random) -> [Physics3D.b3CollisionPlane] {
        let count = r.int(0 ... 10)
        var planes = (0 ..< count).map { _ in r.collisionPlane() }
        if count >= 2 && r.int(0 ... 2) == 0 {
            planes[1].plane.normal = Physics3D.b3Neg(planes[0].plane.normal)
            planes[1].plane.offset = r.float(0 ... 1)
            planes[0].plane.offset = r.float(0 ... 1)
        }
        return planes
    }

    @Test func solvePlanesIsBox3Ds() {
        var r = Random(seed: 201)
        var iterations = Set<Int32>()
        for _ in 0 ..< 20_000 {
            var planes = Self.planes(&r)
            var cPlanes = planes.map(toC)
            let delta = r.vec3(-2 ... 2, special: r.int(0 ... 15) == 0)
            let count = Int32(planes.count)

            let ours = Physics3D.b3SolvePlanes(delta, &planes, count)
            let theirs = CBox3D.b3SolvePlanes(reinterpret(delta), &cPlanes, count)
            #expect(sameWords(ours.delta, theirs.delta) && ours.iterationCount == theirs.iterationCount)
            for i in 0 ..< planes.count {
                #expect(samePlane(planes[i], cPlanes[i]), "plane \(i)")
            }
            iterations.insert(ours.iterationCount)
        }
        #expect(iterations.contains(0) && iterations.contains(1) && iterations.contains(20))
    }

    @Test func clipVectorIsBox3Ds() {
        var r = Random(seed: 202)
        for _ in 0 ..< 20_000 {
            var planes = Self.planes(&r)
            if r.bool() {
                // The pushes a solve leaves, as a mover clips its velocity.
                _ = Physics3D.b3SolvePlanes(r.vec3(-2 ... 2), &planes, Int32(planes.count))
            } else {
                for i in 0 ..< planes.count where r.bool() {
                    planes[i].push = 0
                }
            }
            let cPlanes = planes.map(toC)
            let vector = r.vec3(-4 ... 4, special: r.int(0 ... 15) == 0)
            let ours = Physics3D.b3ClipVector(vector, planes, Int32(planes.count))
            let theirs = CBox3D.b3ClipVector(reinterpret(vector), cPlanes, Int32(planes.count))
            #expect(sameWords(ours, theirs))
        }
    }
}
