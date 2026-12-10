//
//  TriangleManifoldTests.swift
//  Physics3DTests
//
//  Box3D's triangle_manifold.c against Physics3D's, over seeded random
//  triangles, spheres, capsules and hulls, bit for bit: whole manifolds with
//  their point buffers, and the caches.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

@Suite struct TriangleManifoldTests {

    @Test func layoutIsBox3Ds() {
        #expect(MemoryLayout<Physics3D.b3TriangleData>.size == MemoryLayout<CBox3DInternal.b3TriangleData>.size)
        #expect(MemoryLayout<Physics3D.b3TriangleData>.alignment == MemoryLayout<CBox3DInternal.b3TriangleData>.alignment)
        #expect(MemoryLayout<Physics3D.b3TriangleData>.offset(of: \.plane) == MemoryLayout<CBox3DInternal.b3TriangleData>.offset(of: \.plane))
    }

    // MARK: Sphere

    @Test func collideTriangleAndSphereIsBox3Ds() {
        var r = Random(seed: 701)
        var counts = [0, 0]
        for i in 0 ..< 20_000 {
            let t = r.triangle(center: r.vec3(-4 ... 4), normal: r.unitVec3(), size: r.float(0.05 ... 3))
            let n = r.faceNormal(t)
            let radius = r.float(0.01 ... 1.5)
            var center = r.pointNear(t)
            if r.int(0 ... 9) > 0 {
                center = Physics3D.b3MulAdd(center, r.float(-0.5 * radius ... radius + 0.3), n)
            }
            let sphere = Physics3D.b3Sphere(center: center, radius: radius)
            let capacity = r.int32(0 ... 2)

            let m = TriangleManifoldPair(&r)
            t.withUnsafeBufferPointer { Physics3D.b3CollideTriangleAndSphere(&m.ours, capacity, $0.baseAddress!, sphere) }
            var cSphere: CBox3D.b3Sphere = reinterpret(sphere)
            withCTriangle(t) { CBox3D.b3CollideTriangleAndSphere(&m.theirs, capacity, $0, &cSphere) }
            #expect(m.isSame, "case \(i)\n\(m.description)")
            counts[Int(min(m.ours.pointCount, 1))] += 1
        }
        #expect(counts[0] > 1000 && counts[1] > 1000, "\(counts)")
    }

    // MARK: Capsule

    private static func capsule(_ r: inout Random, _ t: [Physics3D.b3Vec3]) -> Physics3D.b3Capsule {
        let n = r.faceNormal(t)
        let radius = r.float(0.01 ... 0.8)
        let length = [0, r.float(0 ... 0.01), r.float(0.1 ... 3), r.float(0.1 ... 3)][r.int(0 ... 3)]
        let center1 = r.pointNear(t)
        var direction = r.unitVec3()
        switch r.int(0 ... 4) {
        case 0:
            // Parallel to the face
            direction = Physics3D.b3Normalize(Physics3D.b3Sub(direction, Physics3D.b3MulSV(Physics3D.b3Dot(direction, n), n)))
        case 1:
            // Parallel to an edge
            let k = r.int(0 ... 2)
            direction = Physics3D.b3Normalize(Physics3D.b3Sub(t[(k + 1) % 3], t[k]))
        default:
            break
        }
        let h1 = r.float(-radius ... radius + 0.3)
        var h2 = r.float(-radius ... radius + 0.3)
        if r.int(0 ... 3) == 0 {
            // Through the face, center above it
            h2 = -h1 * r.float(0 ... 1)
        }
        var c1 = Physics3D.b3MulAdd(center1, h1, n)
        var c2 = Physics3D.b3MulAdd(Physics3D.b3MulAdd(center1, length, direction), h2, n)
        if r.int(0 ... 9) == 0 {
            c1 = Physics3D.b3MulAdd(center1, h1, n)
            c2 = c1
        }
        return Physics3D.b3Capsule(center1: c1, center2: c2, radius: radius)
    }

    @Test func collideTriangleAndCapsuleIsBox3Ds() {
        var r = Random(seed: 702)
        var counts = [0, 0, 0]
        for i in 0 ..< 20_000 {
            let t = r.triangle(center: r.vec3(-4 ... 4), normal: r.unitVec3(), size: r.float(0.05 ... 3))
            var cache = r.int(0 ... 2) == 0 ? r.triangleSimplexCache() : Physics3D.b3SimplexCache()
            let capacity = r.int32(1 ... 4)
            var capsule = Self.capsule(&r, t)
            // Frames with a persisted cache
            for frame in 0 ..< 3 {
                var cCache: CBox3D.b3SimplexCache = bitcast(cache)
                let m = TriangleManifoldPair(&r)
                t.withUnsafeBufferPointer { Physics3D.b3CollideTriangleAndCapsule(&m.ours, capacity, $0.baseAddress!, capsule, &cache) }
                var cCapsule: CBox3D.b3Capsule = reinterpret(capsule)
                withCTriangle(t) { CBox3D.b3CollideTriangleAndCapsule(&m.theirs, capacity, $0, &cCapsule, &cCache) }
                #expect(m.isSame, "case \(i) frame \(frame)\n\(m.description)")
                #expect(bytes(cache) == Array(bytes(cCache).prefix(MemoryLayout<Physics3D.b3SimplexCache>.size)), "case \(i) frame \(frame)")
                counts[Int(min(max(m.ours.pointCount, 0), 2))] += 1
                let delta = r.vec3(-0.02 ... 0.02)
                capsule.center1 = Physics3D.b3Add(capsule.center1, delta)
                capsule.center2 = Physics3D.b3Add(capsule.center2, delta)
            }
        }
        #expect(counts.allSatisfy { $0 > 1000 }, "\(counts)")
    }

    @Test func buildTriangleAndCapsuleFaceContactIsBox3Ds() {
        var r = Random(seed: 703)
        var built = 0
        for i in 0 ..< 20_000 {
            let t = r.triangle(center: r.vec3(-4 ... 4), normal: r.unitVec3(), size: r.float(0.05 ... 3))
            let capsule = Self.capsule(&r, t)
            let plane = r.int(0 ... 4) == 0 ? r.plane(-2 ... 2) : Physics3D.b3MakePlaneFromPoints(t[0], t[1], t[2])
            let m = TriangleManifoldPair(&r)
            m.ours.pointCount = 0
            m.theirs.pointCount = 0
            t.withUnsafeBufferPointer { Physics3D.b3BuildTriangleAndCapsuleFaceContact(&m.ours, $0.baseAddress!, plane, capsule) }
            var cCapsule: CBox3D.b3Capsule = reinterpret(capsule)
            withCTriangle(t) { CBox3DInternal.b3BuildTriangleAndCapsuleFaceContact(&m.theirs, $0, reinterpret(plane), &cCapsule) }
            #expect(m.isSame, "case \(i)\n\(m.description)")
            built += m.ours.pointCount > 0 ? 1 : 0
        }
        #expect(built > 1000)
    }

    @Test func capsuleHelpersAreBox3Ds() {
        var r = Random(seed: 704)
        var edgeContacts = 0
        for i in 0 ..< 20_000 {
            let t = r.triangle(center: r.vec3(-4 ... 4), normal: r.unitVec3(), size: r.float(0.05 ... 3))
            let capsule = Self.capsule(&r, t)
            var cCapsule: CBox3D.b3Capsule = reinterpret(capsule)
            let plane = Physics3D.b3MakePlaneFromPoints(t[0], t[1], t[2])

            let face = Physics3D.b3QueryTriangleFaceAndCapsule(plane, capsule)
            #expect(sameAxis(face, b3x_QueryTriangleFaceAndCapsule(reinterpret(plane), &cCapsule)), "case \(i)")

            // A capsule with no length makes an axis of 0 / 0, which b3Lerp asserts on, in C as in Swift.
            var edges = Physics3D.b3SeparatingAxis(indexA: Physics3D.B3_NULL_INDEX)
            if Physics3D.b3LengthSquared(Physics3D.b3Sub(capsule.center2, capsule.center1)) > 0 {
                edges = t.withUnsafeBufferPointer { Physics3D.b3QueryTriangleAndCapsuleEdges($0.baseAddress!, plane, capsule) }
                let cEdges = withCTriangle(t) { b3x_QueryTriangleAndCapsuleEdges($0, reinterpret(plane), &cCapsule) }
                #expect(sameAxis(edges, cEdges), "case \(i)")
            }

            // Clip the capsule's segment
            var segment = FixedArray2(repeating: Physics3D.b3ClipVertex())
            segment[0] = Physics3D.b3ClipVertex(position: capsule.center1, separation: r.float(-1 ... 1), pair: r.featurePair())
            segment[1] = Physics3D.b3ClipVertex(position: capsule.center2, separation: r.float(-1 ... 1), pair: r.featurePair())
            var cSegment: [CBox3DInternal.b3ClipVertex] = [reinterpret(segment[0]), reinterpret(segment[1])]
            let clipped = segment.withUnsafeMutableBufferPointer { s in
                t.withUnsafeBufferPointer { Physics3D.b3ClipSegmentToTriangleFace(s.baseAddress!, $0.baseAddress!, plane) }
            }
            let cClipped = withCTriangle(t) { b3x_ClipSegmentToTriangleFace(&cSegment, $0, reinterpret(plane)) }
            #expect(clipped == cClipped && sameClipVertex(segment[0], cSegment[0]) && sameClipVertex(segment[1], cSegment[1]), "case \(i)")

            // The edge contact, from the edge query or any edge
            var query = edges
            if query.indexA == Physics3D.B3_NULL_INDEX || r.int(0 ... 3) == 0 {
                query = Physics3D.b3SeparatingAxis(normal: r.unitVec3(), separation: r.float(-1 ... 1), indexA: r.int32(0 ... 2), indexB: r.int32(0 ... 1))
            }
            let m = TriangleManifoldPair(&r)
            t.withUnsafeBufferPointer { Physics3D.b3BuildTriangleAndCapsuleEdgeContact(&m.ours, $0.baseAddress!, plane, capsule, query) }
            withCTriangle(t) { b3x_BuildTriangleAndCapsuleEdgeContact(&m.theirs, $0, reinterpret(plane), &cCapsule, reinterpret(query)) }
            #expect(m.isSame, "case \(i)\n\(m.description)")
            edgeContacts += m.ours.pointCount == 1 ? 1 : 0
        }
        #expect(edgeContacts > 500, "\(edgeContacts)")
    }

    @Test func getTriangleFeatureIsBox3Ds() {
        var r = Random(seed: 705)
        for _ in 0 ..< 10_000 {
            let cache = r.triangleSimplexCache()
            var cCache: CBox3D.b3SimplexCache = bitcast(cache)
            #expect(Physics3D.b3GetTriangleFeature(cache).rawValue == b3x_GetTriangleFeature(&cCache).rawValue)
        }
    }

    // MARK: Hull

    @Test func collideTriangleAndHullIsBox3Ds() {
        var r = Random(seed: 706)
        var counts = [Int](repeating: 0, count: 5)
        var types = Set<UInt8>()
        var hits = 0
        C.withHulls(seed: 707) { hull, name in
            for i in 0 ..< 100 {
                var t = r.triangleAgainst(hull)
                var cache = r.startingSATCache()
                let capacity: Int32 = [2, 4, 4, 8, 64][r.int(0 ... 4)]
                let enableSpeculative = r.bool()
                // Frames with a persisted cache
                for frame in 0 ..< 4 {
                    var cCache: CBox3D.b3SATCache = reinterpret(cache)
                    let m = TriangleManifoldPair(&r)
                    Physics3D.b3CollideTriangleAndHull(&m.ours, capacity, t[0], t[1], t[2], hull, &cache, enableSpeculative)
                    CBox3D.b3CollideTriangleAndHull(
                        &m.theirs, capacity, reinterpret(t[0]), reinterpret(t[1]), reinterpret(t[2]), asC(hull), &cCache, enableSpeculative
                    )
                    #expect(m.isSame, "\(name) case \(i) frame \(frame)\n\(m.description)")
                    #expect(bytes(cache) == bytes(cCache), "\(name) case \(i) frame \(frame)")
                    counts[Int(min(max(m.ours.pointCount, 0), 4))] += 1
                    types.insert(cache.type)
                    hits += Int(cache.hit)
                    let delta = r.int(0 ... 5) == 0 ? r.vec3(-0.1 ... 0.1) : r.vec3(-0.005 ... 0.005)
                    t = t.map { Physics3D.b3Add($0, delta) }
                }
            }
        }
        #expect(counts.allSatisfy { $0 > 300 }, "\(counts)")
        #expect(types.count >= 5, "\(types)")
        #expect(hits > 1000, "\(hits)")
    }

    @Test func buildTriangleAndHullFaceContactIsBox3Ds() {
        var r = Random(seed: 708)
        var built = 0
        C.withHulls(seed: 709) { hull, name in
            for i in 0 ..< 60 {
                let t = r.triangleAgainst(hull)
                var cache = Physics3D.b3SATCache(separation: r.float(-1 ... 1), type: UInt8(r.int(0 ... 8)), indexA: UInt8(r.int(0 ... 255)), indexB: UInt8(r.int(0 ... 255)), hit: UInt8(r.int(0 ... 1)))
                var cCache: CBox3D.b3SATCache = reinterpret(cache)
                let capacity: Int32 = [1, 4, 8, 64][r.int(0 ... 3)]
                let enableSpeculative = r.bool()
                let m = TriangleManifoldPair(&r)
                t.withUnsafeBufferPointer {
                    Physics3D.b3BuildTriangleAndHullFaceContact(&m.ours, capacity, $0.baseAddress!, hull, &cache, enableSpeculative)
                }
                withCTriangle(t) {
                    CBox3DInternal.b3BuildTriangleAndHullFaceContact(&m.theirs, capacity, $0, asC(hull), &cCache, enableSpeculative)
                }
                #expect(m.isSame, "\(name) case \(i)\n\(m.description)")
                #expect(bytes(cache) == bytes(cCache), "\(name) case \(i)")
                built += m.ours.pointCount > 0 ? 1 : 0
            }
        }
        #expect(built > 500, "\(built)")
    }

    @Test func hullQueriesAreBox3Ds() {
        var r = Random(seed: 710)
        C.withHulls(seed: 711) { hull, name in
            for i in 0 ..< 60 {
                let t = r.triangleAgainst(hull)
                let data = triangleData(t)
                var cData: CBox3DInternal.b3TriangleData = reinterpret(data)

                var points = t
                let direction = r.vec3(-1 ... 1, special: true)
                let support = points.withUnsafeMutableBufferPointer { Physics3D.b3GetTriangleSupport($0.baseAddress!, direction) }
                var cPoints: [CBox3D.b3Vec3] = t.map { reinterpret($0) }
                #expect(support == b3x_GetTriangleSupport(&cPoints, reinterpret(direction)), "\(name) case \(i)")

                let face = Physics3D.b3QueryTriangleFace(data, hull)
                #expect(sameAxis(face, b3x_QueryTriangleFace(&cData, asC(hull))), "\(name) case \(i)")
                let hullFace = Physics3D.b3QueryHullFace(data, hull)
                #expect(sameAxis(hullFace, b3x_QueryHullFace(&cData, asC(hull))), "\(name) case \(i)")
                let edges = Physics3D.b3QueryTriangleAndHullEdges(data, hull)
                #expect(sameAxis(edges, b3x_QueryTriangleAndHullEdges(&cData, asC(hull))), "\(name) case \(i)")
            }
        }
    }

    @Test func hullClippersAreBox3Ds() {
        var r = Random(seed: 712)
        var counts = [0, 0, 0]
        C.withHulls(seed: 713) { hull, name in
            for i in 0 ..< 60 {
                let t = r.triangleAgainst(hull, degenerate: false)
                let data = triangleData(t)
                var cData: CBox3DInternal.b3TriangleData = reinterpret(data)
                let capacity: Int32 = [0, 1, 4, 8, 64][r.int(0 ... 4)]
                let enableSpeculative = r.bool()

                // Triangle face
                do {
                    let query = Physics3D.b3QueryTriangleFace(data, hull)
                    var cache = Physics3D.b3SATCache(separation: r.float(-1 ... 1), type: UInt8(r.int(0 ... 8)))
                    var cCache: CBox3D.b3SATCache = reinterpret(cache)
                    let m = TriangleManifoldPair(&r)
                    m.ours.pointCount = 0
                    m.theirs.pointCount = 0
                    let s = Physics3D.b3CollideTriangleFace(&m.ours, capacity, data, hull, query, &cache, enableSpeculative)
                    let cs = b3x_CollideTriangleFace(&m.theirs, capacity, &cData, asC(hull), reinterpret(query), &cCache, enableSpeculative)
                    #expect(same(s, cs) && m.isSame && bytes(cache) == bytes(cCache), "\(name) case \(i) triangle face\n\(m.description)")
                    counts[0] += m.ours.pointCount > 0 ? 1 : 0
                }

                // Hull face
                do {
                    let query = Physics3D.b3QueryHullFace(data, hull)
                    var cache = Physics3D.b3SATCache(separation: r.float(-1 ... 1), type: UInt8(r.int(0 ... 8)))
                    var cCache: CBox3D.b3SATCache = reinterpret(cache)
                    let m = TriangleManifoldPair(&r)
                    let s = Physics3D.b3CollideHullFace(&m.ours, capacity, data, hull, query, &cache, enableSpeculative)
                    let cs = b3x_CollideHullFace(&m.theirs, capacity, &cData, asC(hull), reinterpret(query), &cCache, enableSpeculative)
                    #expect(same(s, cs) && m.isSame && bytes(cache) == bytes(cCache), "\(name) case \(i) hull face\n\(m.description)")
                    counts[1] += m.ours.pointCount > 0 ? 1 : 0
                }

                // Edges
                let query = Physics3D.b3QueryTriangleAndHullEdges(data, hull)
                if query.indexA != Physics3D.B3_NULL_INDEX {
                    var cache = Physics3D.b3SATCache(separation: r.float(-1 ... 1), type: UInt8(r.int(0 ... 8)))
                    var cCache: CBox3D.b3SATCache = reinterpret(cache)
                    let edges = [data.e1, data.e2, data.e3]
                    let m = TriangleManifoldPair(&r)
                    m.ours.pointCount = 0
                    m.theirs.pointCount = 0
                    let k = Int(query.indexA)
                    Physics3D.b3CollideTriangleAndHullEdges(&m.ours, capacity, t[k], edges[k], hull, query, &cache)
                    b3x_CollideTriangleAndHullEdges(&m.theirs, capacity, reinterpret(t[k]), reinterpret(edges[k]), asC(hull), reinterpret(query), &cCache)
                    #expect(m.isSame && bytes(cache) == bytes(cCache), "\(name) case \(i) edges\n\(m.description)")
                    counts[2] += m.ours.pointCount > 0 ? 1 : 0
                }
            }
        }
        #expect(counts.allSatisfy { $0 > 300 }, "\(counts)")
    }
}
