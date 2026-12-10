//
//  SphereTests.swift
//  Physics3DTests
//
//  Box3D's sphere.c against Physics3D's, bit for bit, over seeded random
//  spheres, transforms, rays (hitting, missing, starting inside, of zero
//  length), proxies (points, spheres, capsules, boxes and point clouds) and
//  mover capsules.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

@Suite struct SphereTests {

    typealias Tally = DistanceTests.Tally

    @Test func massIsBox3Ds() {
        var r = Random(seed: 501)
        var tally = Tally()
        for index in 0 ..< 10_000 {
            let sphere = r.sphere()
            let density = r.int(0 ... 7) == 0 ? 0 : r.float(0.01 ... 1000)
            let ours = Physics3D.b3ComputeSphereMass(sphere, density)
            let theirs = C.b3ComputeSphereMass(sphere, density)
            tally.check(sameWords(ours, theirs), "case \(index)")
        }
        tally.expectAllMatched("b3ComputeSphereMass")
    }

    @Test func aabbIsBox3Ds() {
        var r = Random(seed: 502)
        var tally = Tally()
        var sweptTally = Tally()
        for index in 0 ..< 10_000 {
            let sphere = r.sphere()
            let xf1 = r.shapeTransform()
            let xf2 = r.int(0 ... 4) == 0 ? xf1 : r.shapeTransform()
            tally.check(sameWords(Physics3D.b3ComputeSphereAABB(sphere, xf1), C.b3ComputeSphereAABB(sphere, xf1)), "case \(index)")
            sweptTally.check(
                sameWords(Physics3D.b3ComputeSweptSphereAABB(sphere, xf1, xf2), C.b3ComputeSweptSphereAABB(sphere, xf1, xf2)),
                "case \(index)"
            )
        }
        tally.expectAllMatched("b3ComputeSphereAABB")
        sweptTally.expectAllMatched("b3ComputeSweptSphereAABB")
    }

    @Test func overlapIsBox3Ds() {
        var r = Random(seed: 503)
        let points = DistanceTests.Points()
        var tally = Tally()
        var overlaps = 0
        for index in 0 ..< 20_000 {
            let sphere = r.sphere()
            let transform = Physics3D.b3Transform(p: r.vec3(-3 ... 3), q: r.quat())
            let proxy = points.random(&r, extent: r.float(0.2 ... 2))
            let ours = Physics3D.b3OverlapSphere(sphere, transform, proxy)
            let theirs = C.b3OverlapSphere(sphere, transform, proxy)
            tally.check(ours == theirs, "case \(index): \(ours) vs \(theirs)")
            if ours {
                overlaps += 1
            }
        }
        tally.expectAllMatched("b3OverlapSphere")
        #expect(overlaps > 1_000 && overlaps < 19_000, "overlaps \(overlaps)")
    }

    @Test func rayCastIsBox3Ds() {
        var r = Random(seed: 504)
        var tally = Tally()
        var hits = 0
        var initial = 0
        var zeroLength = 0
        for index in 0 ..< 50_000 {
            let sphere = r.sphere()
            let input = r.ray(targets: [sphere.center], radius: sphere.radius, axis: r.unitVec3())
            let ours = Physics3D.b3RayCastSphere(sphere, input)
            let theirs = C.b3RayCastSphere(sphere, input)
            tally.check(sameWords(ours, theirs), "case \(index): hit \(ours.hit) vs \(theirs.hit), fraction \(ours.fraction) vs \(theirs.fraction)")
            if ours.hit {
                hits += 1
                if ours.fraction == 0 && ours.normal == Physics3D.b3Vec3_zero {
                    initial += 1
                }
            }
            if input.translation == Physics3D.b3Vec3_zero {
                zeroLength += 1
            }
        }
        tally.expectAllMatched("b3RayCastSphere")
        #expect(hits > 10_000 && hits < 45_000, "hits \(hits)")
        #expect(initial > 5_000, "initial overlaps \(initial)")
        #expect(zeroLength > 3_000, "zero length rays \(zeroLength)")
    }

    @Test func hollowRayCastIsBox3Ds() {
        var r = Random(seed: 505)
        var tally = Tally()
        var hits = 0
        for index in 0 ..< 50_000 {
            let sphere = r.sphere()
            let input = r.ray(targets: [sphere.center], radius: sphere.radius, axis: r.unitVec3())
            let ours = Physics3D.b3RayCastHollowSphere(sphere, input)
            let theirs = C.b3RayCastHollowSphere(sphere, input)
            tally.check(sameWords(ours, theirs), "case \(index): hit \(ours.hit) vs \(theirs.hit), fraction \(ours.fraction) vs \(theirs.fraction)")
            if ours.hit {
                hits += 1
            }
        }
        tally.expectAllMatched("b3RayCastHollowSphere")
        #expect(hits > 5_000 && hits < 45_000, "hits \(hits)")
    }

    @Test func shapeCastIsBox3Ds() {
        var r = Random(seed: 506)
        let points = DistanceTests.Points()
        var tally = Tally()
        var hits = 0
        for index in 0 ..< 20_000 {
            let sphere = r.sphere()
            var proxy = points.random(&r)
            // Move the proxy away from the sphere and cast it back.
            let start = b3Add(sphere.center, r.vec3(-5 ... 5))
            let moved = (0 ..< Int(proxy.count)).map { b3Add(proxy.points![$0], start) }
            proxy = points.proxy(moved, radius: proxy.radius)
            var translation = b3MulSV(r.float(0.5 ... 3), b3Sub(sphere.center, start))
            if r.bool() {
                translation = b3Add(translation, r.vec3(-2 ... 2))
            }
            let input = Physics3D.b3ShapeCastInput(proxy: proxy, translation: translation, maxFraction: r.maxFraction(), canEncroach: r.bool())
            let ours = Physics3D.b3ShapeCastSphere(sphere, input)
            let theirs = C.b3ShapeCastSphere(sphere, input)
            tally.check(sameWords(ours, theirs), "case \(index): hit \(ours.hit) vs \(theirs.hit), fraction \(ours.fraction) vs \(theirs.fraction)")
            if ours.hit {
                hits += 1
            }
        }
        tally.expectAllMatched("b3ShapeCastSphere")
        #expect(hits > 2_000 && hits < 18_000, "hits \(hits)")
    }

    @Test func collideMoverIsBox3Ds() {
        var r = Random(seed: 507)
        var tally = Tally()
        var touching = 0
        var deep = 0
        for index in 0 ..< 20_000 {
            let sphere = r.sphere()
            let mover = r.mover(near: sphere.center, reach: sphere.radius + 2)
            var ours = Physics3D.b3PlaneResult(plane: b3Plane(normal: r.vec3(-1 ... 1), offset: 7), point: r.vec3(-1 ... 1), triangleIndex: 3, childIndex: 4, materialIndex: 5)
            var theirs = ours
            let ourCount = Physics3D.b3CollideMoverAndSphere(&ours, sphere, mover)
            let theirCount = C.b3CollideMoverAndSphere(&theirs, sphere, mover)
            tally.check(ourCount == theirCount && sameWords(ours, theirs), "case \(index): \(ourCount) vs \(theirCount)")
            if ourCount == 1 {
                touching += 1
                if ours.plane.offset == mover.radius + sphere.radius {
                    deep += 1
                }
            }
        }
        tally.expectAllMatched("b3CollideMoverAndSphere")
        #expect(touching > 2_000 && touching < 18_000, "touching \(touching)")
        #expect(deep > 1_000, "deep overlaps \(deep)")
    }
}
