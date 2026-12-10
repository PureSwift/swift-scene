//
//  CapsuleTests.swift
//  Physics3DTests
//
//  Box3D's capsule.c against Physics3D's, bit for bit, over seeded random
//  capsules (long, short, points, along an axis), transforms, rays (hitting
//  the side or a cap, missing, starting inside, of zero length, parallel to
//  the axis), proxies (points, spheres, capsules, boxes and point clouds)
//  and mover capsules.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

@Suite struct CapsuleTests {

    typealias Tally = DistanceTests.Tally

    @Test func massIsBox3Ds() {
        var r = Random(seed: 601)
        var tally = Tally()
        for index in 0 ..< 10_000 {
            let capsule = r.capsule()
            let density = r.int(0 ... 7) == 0 ? 0 : r.float(0.01 ... 1000)
            let ours = Physics3D.b3ComputeCapsuleMass(capsule, density)
            let theirs = C.b3ComputeCapsuleMass(capsule, density)
            tally.check(sameWords(ours, theirs), "case \(index)")
        }
        tally.expectAllMatched("b3ComputeCapsuleMass")
    }

    @Test func aabbIsBox3Ds() {
        var r = Random(seed: 602)
        var tally = Tally()
        var sweptTally = Tally()
        for index in 0 ..< 10_000 {
            let capsule = r.capsule()
            let xf1 = r.shapeTransform()
            let xf2 = r.int(0 ... 4) == 0 ? xf1 : r.shapeTransform()
            tally.check(sameWords(Physics3D.b3ComputeCapsuleAABB(capsule, xf1), C.b3ComputeCapsuleAABB(capsule, xf1)), "case \(index)")
            sweptTally.check(
                sameWords(Physics3D.b3ComputeSweptCapsuleAABB(capsule, xf1, xf2), C.b3ComputeSweptCapsuleAABB(capsule, xf1, xf2)),
                "case \(index)"
            )
        }
        tally.expectAllMatched("b3ComputeCapsuleAABB")
        sweptTally.expectAllMatched("b3ComputeSweptCapsuleAABB")
    }

    @Test func overlapIsBox3Ds() {
        var r = Random(seed: 603)
        let points = DistanceTests.Points()
        var tally = Tally()
        var overlaps = 0
        for index in 0 ..< 20_000 {
            let capsule = r.capsule()
            let transform = Physics3D.b3Transform(p: r.vec3(-3 ... 3), q: r.quat())
            let proxy = points.random(&r, extent: r.float(0.2 ... 2))
            let ours = Physics3D.b3OverlapCapsule(capsule, transform, proxy)
            let theirs = C.b3OverlapCapsule(capsule, transform, proxy)
            tally.check(ours == theirs, "case \(index): \(ours) vs \(theirs)")
            if ours {
                overlaps += 1
            }
        }
        tally.expectAllMatched("b3OverlapCapsule")
        #expect(overlaps > 1_000 && overlaps < 19_000, "overlaps \(overlaps)")
    }

    @Test func rayCastIsBox3Ds() {
        var r = Random(seed: 604)
        var tally = Tally()
        var hits = 0
        var side = 0
        var initial = 0
        var zeroLength = 0
        for index in 0 ..< 100_000 {
            let capsule = r.capsule()
            let axis = b3Sub(capsule.center2, capsule.center1)
            let middle = b3Lerp(capsule.center1, capsule.center2, r.float(0 ... 1))
            let input = r.ray(targets: [capsule.center1, capsule.center2, middle], radius: capsule.radius, axis: axis)
            let ours = Physics3D.b3RayCastCapsule(capsule, input)
            let theirs = C.b3RayCastCapsule(capsule, input)
            tally.check(sameWords(ours, theirs), "case \(index): hit \(ours.hit) vs \(theirs.hit), fraction \(ours.fraction) vs \(theirs.fraction)")
            if ours.hit {
                hits += 1
                if ours.fraction == 0 && ours.normal == Physics3D.b3Vec3_zero {
                    initial += 1
                } else {
                    // A side hit's normal is perpendicular to the axis.
                    let length = b3Length(axis)
                    if length > 0.01 && Physics3D.b3AbsFloat(b3Dot(ours.normal, axis)) < 1.0e-3 * length {
                        side += 1
                    }
                }
            }
            if input.translation == Physics3D.b3Vec3_zero {
                zeroLength += 1
            }
        }
        tally.expectAllMatched("b3RayCastCapsule")
        #expect(hits > 20_000 && hits < 90_000, "hits \(hits)")
        #expect(side > 5_000, "side hits \(side)")
        #expect(initial > 10_000, "initial overlaps \(initial)")
        #expect(zeroLength > 5_000, "zero length rays \(zeroLength)")
    }

    @Test func shapeCastIsBox3Ds() {
        var r = Random(seed: 605)
        let points = DistanceTests.Points()
        var tally = Tally()
        var hits = 0
        for index in 0 ..< 20_000 {
            let capsule = r.capsule()
            var proxy = points.random(&r)
            // Move the proxy away from the capsule and cast it back.
            let target = b3Lerp(capsule.center1, capsule.center2, r.float(0 ... 1))
            let start = b3Add(target, r.vec3(-5 ... 5))
            let moved = (0 ..< Int(proxy.count)).map { b3Add(proxy.points![$0], start) }
            proxy = points.proxy(moved, radius: proxy.radius)
            var translation = b3MulSV(r.float(0.5 ... 3), b3Sub(target, start))
            if r.bool() {
                translation = b3Add(translation, r.vec3(-2 ... 2))
            }
            let input = Physics3D.b3ShapeCastInput(proxy: proxy, translation: translation, maxFraction: r.maxFraction(), canEncroach: r.bool())
            let ours = Physics3D.b3ShapeCastCapsule(capsule, input)
            let theirs = C.b3ShapeCastCapsule(capsule, input)
            tally.check(sameWords(ours, theirs), "case \(index): hit \(ours.hit) vs \(theirs.hit), fraction \(ours.fraction) vs \(theirs.fraction)")
            if ours.hit {
                hits += 1
            }
        }
        tally.expectAllMatched("b3ShapeCastCapsule")
        #expect(hits > 2_000 && hits < 18_000, "hits \(hits)")
    }

    @Test func collideMoverIsBox3Ds() {
        var r = Random(seed: 606)
        var tally = Tally()
        var touching = 0
        var deep = 0
        for index in 0 ..< 20_000 {
            let capsule = r.capsule()
            let target = b3Lerp(capsule.center1, capsule.center2, r.float(0 ... 1))
            let mover = r.mover(near: target, reach: capsule.radius + 2)
            var ours = Physics3D.b3PlaneResult(plane: b3Plane(normal: r.vec3(-1 ... 1), offset: 7), point: r.vec3(-1 ... 1), triangleIndex: 3, childIndex: 4, materialIndex: 5)
            var theirs = ours
            let ourCount = Physics3D.b3CollideMoverAndCapsule(&ours, capsule, mover)
            let theirCount = C.b3CollideMoverAndCapsule(&theirs, capsule, mover)
            tally.check(ourCount == theirCount && sameWords(ours, theirs), "case \(index): \(ourCount) vs \(theirCount)")
            if ourCount == 1 {
                touching += 1
                if ours.plane.offset == mover.radius + capsule.radius {
                    deep += 1
                }
            }
        }
        tally.expectAllMatched("b3CollideMoverAndCapsule")
        #expect(touching > 2_000 && touching < 18_000, "touching \(touching)")
        #expect(deep > 1_000, "deep overlaps \(deep)")
    }
}
