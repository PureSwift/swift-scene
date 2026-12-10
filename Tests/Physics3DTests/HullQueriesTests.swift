//
//  HullQueriesTests.swift
//  Physics3DTests
//
//  Box3D's b3OverlapHull, b3ShapeCastHull and b3CollideMoverAndHull against
//  Physics3D's, over Box3D's hulls and seeded random shapes, bit for bit.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

@Suite struct HullQueriesTests {

    /// Points about a hull's surface: a point, a segment or a small cloud.
    private static func cloud(_ r: inout Random, near hull: UnsafePointer<Physics3D.b3HullData>, spread: Float) -> [Physics3D.b3Vec3] {
        let d = r.unitVec3()
        let support = Physics3D.b3GetHullPoints(hull)![Int(Physics3D.b3FindHullSupportVertex(hull, d))]
        let base = Physics3D.b3MulAdd(support, r.float(-spread ... spread), d)
        let count = [1, 2, 2, 4, 8][r.int(0 ... 4)]
        let size = r.float(0 ... 1)
        return (0 ..< count).map { _ in Physics3D.b3Add(base, r.vec3(-size ... size)) }
    }

    @Test func overlapHullIsBox3Ds() {
        var r = Random(seed: 801)
        var results = [0, 0]
        C.withHulls(seed: 802) { hull, name in
            for i in 0 ..< 200 {
                let xf = r.int(0 ... 3) == 0 ? Physics3D.b3Transform_identity : r.transform(-3 ... 3)
                // Points in the hull's frame, moved to the world.
                let local = Self.cloud(&r, near: hull, spread: 0.5)
                let points = local.map { Physics3D.b3TransformPoint(xf, $0) }
                let radius = r.int(0 ... 2) == 0 ? 0 : r.float(0 ... 0.5)
                let overlap = points.withUnsafeBufferPointer { p in
                    Physics3D.b3OverlapHull(hull, xf, Physics3D.b3ShapeProxy(points: p.baseAddress, count: Int32(p.count), radius: radius))
                }
                let cPoints: [CBox3D.b3Vec3] = points.map { reinterpret($0) }
                let cOverlap = cPoints.withUnsafeBufferPointer { p in
                    var proxy = CBox3D.b3ShapeProxy(points: p.baseAddress, count: Int32(p.count), radius: radius)
                    return CBox3D.b3OverlapHull(asC(hull), reinterpret(xf), &proxy)
                }
                #expect(overlap == cOverlap, "\(name) case \(i)")
                results[overlap ? 1 : 0] += 1
            }
        }
        #expect(results.allSatisfy { $0 > 1000 }, "\(results)")
    }

    @Test func shapeCastHullIsBox3Ds() {
        var r = Random(seed: 803)
        var hits = [0, 0]
        C.withHulls(seed: 804) { hull, name in
            for i in 0 ..< 200 {
                let points = Self.cloud(&r, near: hull, spread: 1.5)
                let radius = r.int(0 ... 2) == 0 ? 0 : r.float(0 ... 0.5)
                // Toward the hull's center, or anywhere
                var translation = Physics3D.b3MulSV(r.float(0 ... 3), Physics3D.b3Sub(hull.pointee.center, points[0]))
                if r.int(0 ... 3) == 0 {
                    translation = r.vec3(-3 ... 3)
                }
                let maxFraction: Float = r.bool() ? 1 : r.float(0 ... 1)
                let canEncroach = r.bool()
                let ours = points.withUnsafeBufferPointer { p in
                    Physics3D.b3ShapeCastHull(
                        hull,
                        Physics3D.b3ShapeCastInput(
                            proxy: Physics3D.b3ShapeProxy(points: p.baseAddress, count: Int32(p.count), radius: radius),
                            translation: translation, maxFraction: maxFraction, canEncroach: canEncroach
                        )
                    )
                }
                let cPoints: [CBox3D.b3Vec3] = points.map { reinterpret($0) }
                let theirs = cPoints.withUnsafeBufferPointer { p in
                    var input = CBox3D.b3ShapeCastInput(
                        proxy: CBox3D.b3ShapeProxy(points: p.baseAddress, count: Int32(p.count), radius: radius),
                        translation: reinterpret(translation), maxFraction: maxFraction, canEncroach: canEncroach
                    )
                    return fromC(CBox3D.b3ShapeCastHull(asC(hull), &input))
                }
                #expect(sameCast(ours, theirs), "\(name) case \(i): \(ours) \(theirs)")
                hits[ours.hit ? 1 : 0] += 1
            }
        }
        #expect(hits.allSatisfy { $0 > 1000 }, "\(hits)")
    }

    @Test func collideMoverAndHullIsBox3Ds() {
        var r = Random(seed: 805)
        var counts = [0, 0]
        C.withHulls(seed: 806) { hull, name in
            for i in 0 ..< 200 {
                let cloud = Self.cloud(&r, near: hull, spread: 0.6)
                let center1 = cloud[0]
                let center2 = r.int(0 ... 4) == 0 ? center1 : Physics3D.b3Add(center1, r.vec3(-1 ... 1))
                let mover = Physics3D.b3Capsule(center1: center1, center2: center2, radius: r.float(0.01 ... 0.6))
                var result = Physics3D.b3PlaneResult(plane: r.plane(-1 ... 1), point: r.vec3(-1 ... 1), triangleIndex: r.int32(-1 ... 9), childIndex: r.int32(-1 ... 9), materialIndex: r.int32(-1 ... 9))
                var cResult: CBox3D.b3PlaneResult = reinterpret(result)
                var cMover: CBox3D.b3Capsule = reinterpret(mover)
                let count = Physics3D.b3CollideMoverAndHull(&result, hull, mover)
                let cCount = b3x_CollideMoverAndHull(&cResult, asC(hull), &cMover)
                #expect(count == cCount && sameWords(result, cResult), "\(name) case \(i)")
                counts[Int(count)] += 1
            }
        }
        #expect(counts.allSatisfy { $0 > 1000 }, "\(counts)")
    }
}
