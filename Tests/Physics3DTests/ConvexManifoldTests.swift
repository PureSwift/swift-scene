//
//  ConvexManifoldTests.swift
//  Physics3DTests
//
//  Box3D's convex_manifold.c and convex_manifold_wide.inl against
//  Physics3D's, over seeded random shapes and poses, bit for bit: whole
//  manifolds (normals, points, separations, feature pairs, and every point of
//  the buffer the function was given), SAT and simplex caches in and out,
//  warm started over a few steps of motion.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

@Suite struct ConvexManifoldTests {

    // MARK: Spheres and capsules

    @Test func collideSpheresIsBox3Ds() {
        var r = Random(seed: 301)
        var counts = [Int32: Int]()
        for i in 0 ..< 6_000 {
            let a = r.manifoldSphere()
            let b = r.manifoldSphere()
            let g = r.gap(depth: min(a.radius, b.radius))
            var xf = settle(r.pose(r.unitVec3(), r.rotation(), g, { sphereSupport(a, $0) }, { sphereSupport(b, $0) }), g, Proxy(a), Proxy(b))
            if i % 40 == 0 {
                // Concentric
                xf.p = Physics3D.b3Sub(a.center, Physics3D.b3RotateVector(xf.q, b.center))
            }
            let capacity: Int32 = i % 25 == 0 ? 0 : Int32(r.int(1 ... 4))
            let m = ManifoldPair(capacity: Int(capacity), initialCount: r.int32(-1 ... 3))
            Physics3D.b3CollideSpheres(&m.ours, capacity, a, b, xf)
            C.b3CollideSpheres(m, capacity, a, b, xf)
            let difference = m.difference()
            #expect(difference == nil, "case \(i): \(difference ?? "")")
            counts[m.ours.pointCount, default: 0] += 1
        }
        #expect(counts[1, default: 0] > 2_000)
    }

    @Test func collideCapsuleAndSphereIsBox3Ds() {
        var r = Random(seed: 302)
        var touching = 0
        for i in 0 ..< 6_000 {
            let a = r.manifoldCapsule()
            let b = r.manifoldSphere()
            let g = r.gap(depth: min(a.radius, b.radius))
            var xf = settle(r.pose(r.unitVec3(), r.rotation(), g, { capsuleSupport(a, $0) }, { sphereSupport(b, $0) }), g, Proxy(a), Proxy(b))
            if i % 40 == 0 {
                // The sphere's center on the capsule's segment
                let t = r.float(0 ... 1)
                let onSegment = Physics3D.b3Lerp(a.center1, a.center2, t)
                xf.p = Physics3D.b3Sub(onSegment, Physics3D.b3RotateVector(xf.q, b.center))
            }
            let capacity: Int32 = i % 25 == 0 ? 0 : Int32(r.int(1 ... 4))
            let m = ManifoldPair(capacity: Int(capacity), initialCount: r.int32(-1 ... 3))
            Physics3D.b3CollideCapsuleAndSphere(&m.ours, capacity, a, b, xf)
            C.b3CollideCapsuleAndSphere(m, capacity, a, b, xf)
            let difference = m.difference()
            #expect(difference == nil, "case \(i): \(difference ?? "")")
            touching += m.ours.pointCount == 1 ? 1 : 0
        }
        #expect(touching > 2_000, "\(touching)")
    }

    @Test func collideCapsulesIsBox3Ds() {
        var r = Random(seed: 303)
        var counts = [Int32: Int]()
        for i in 0 ..< 8_000 {
            let a = r.manifoldCapsule()
            var b = r.manifoldCapsule()
            var q = r.rotation()
            let d: Physics3D.b3Vec3
            switch r.int(0 ... 2) {
            case 0:
                // Nearly parallel, side by side
                let axisA = Physics3D.b3Normalize(Physics3D.b3Sub(a.center2, a.center1))
                let half = r.float(0.05 ... 1.5)
                let tilt = Physics3D.b3MulAdd(axisA, r.float(-0.06 ... 0.06), r.unitVec3())
                let axisB = Physics3D.b3Normalize(r.bool() ? tilt : Physics3D.b3Neg(tilt))
                b = Physics3D.b3Capsule(center1: Physics3D.b3MulSV(-half, axisB), center2: Physics3D.b3MulSV(half, axisB), radius: b.radius)
                q = Physics3D.b3Quat(v: Physics3D.b3Vec3(), s: 1)
                d = Physics3D.b3Normalize(Physics3D.b3Cross(axisA, r.unitVec3()))
            default:
                d = r.unitVec3()
            }
            let g = r.gap(depth: min(a.radius, b.radius))
            let xf = settle(r.pose(d, q, g, { capsuleSupport(a, $0) }, { capsuleSupport(b, $0) }), g, Proxy(a), Proxy(b))
            let capacity: Int32 = i % 25 == 0 ? Int32(r.int(0 ... 1)) : Int32(r.int(2 ... 4))
            let m = ManifoldPair(capacity: Int(capacity), initialCount: r.int32(-1 ... 3))
            Physics3D.b3CollideCapsules(&m.ours, capacity, a, b, xf)
            C.b3CollideCapsules(m, capacity, a, b, xf)
            let difference = m.difference()
            #expect(difference == nil, "case \(i): \(difference ?? "")")
            counts[m.ours.pointCount, default: 0] += 1
        }
        #expect(counts[1, default: 0] > 1_000 && counts[2, default: 0] > 150, "\(counts)")
    }

    // MARK: Hulls and spheres, hulls and capsules

    @Test func collideHullAndSphereIsBox3Ds() {
        var r = Random(seed: 304)
        let set = HullSet(seed: 305)
        var counts = [Int32: Int]()
        var cases = 0
        for (hull, name) in set.hulls {
            for k in 0 ..< 60 {
                let b = r.manifoldSphere()
                let g = r.gap(depth: hull.pointee.innerRadius + b.radius)
                var xf = settle(r.pose(r.unitVec3(), r.rotation(), g, { hullSupport(hull, $0) }, { sphereSupport(b, $0) }), g, Proxy(hull), Proxy(b))
                if k % 6 == 0 {
                    // The sphere's center inside the hull: deep
                    let points = Physics3D.b3GetHullPoints(hull)!
                    let inside = Physics3D.b3Lerp(hull.pointee.center, points[r.int(0 ... Int(hull.pointee.vertexCount) - 1)], r.float(0 ... 0.9))
                    xf.p = Physics3D.b3Sub(inside, Physics3D.b3RotateVector(xf.q, b.center))
                }
                var ourCache = Physics3D.b3SimplexCache()
                var theirCache = CBox3D.b3SimplexCache()
                for step in 0 ..< 3 {
                    let capacity: Int32 = cases % 40 == 0 ? 0 : Int32(r.int(1 ... 4))
                    let m = ManifoldPair(capacity: Int(capacity), initialCount: 3)
                    Physics3D.b3CollideHullAndSphere(&m.ours, capacity, hull, b, xf, &ourCache)
                    C.b3CollideHullAndSphere(m, capacity, hull, b, xf, &theirCache)
                    let difference = m.difference()
                    #expect(difference == nil, "\(name), case \(k), step \(step): \(difference ?? "")")
                    #expect(sameSimplexCache(ourCache, theirCache), "\(name), case \(k), step \(step): cache")
                    counts[m.ours.pointCount, default: 0] += 1
                    cases += 1
                    xf = r.nudge(xf, 0.02)
                }
            }
        }
        #expect(cases > 5_000 && counts[1, default: 0] > 2_000 && counts[0, default: 0] > 500, "\(cases) \(counts)")
    }

    @Test func collideHullAndCapsuleIsBox3Ds() {
        var r = Random(seed: 306)
        let set = HullSet(seed: 307)
        var counts = [Int32: Int]()
        var cases = 0
        for (hull, name) in set.hulls {
            let planes = Physics3D.b3GetHullPlanes(hull)!
            for k in 0 ..< 60 {
                var b = r.manifoldCapsule()
                var q = r.rotation()
                var d = r.unitVec3()
                if k % 3 == 0 {
                    // Lying on a face
                    d = planes[r.int(0 ... Int(hull.pointee.faceCount) - 1)].normal
                    let half = r.float(0.05 ... 1.5)
                    let tilt = Physics3D.b3MulAdd(Physics3D.b3Normalize(Physics3D.b3Cross(d, r.unitVec3())), r.float(-0.05 ... 0.05), d)
                    let axis = Physics3D.b3Normalize(tilt)
                    b = Physics3D.b3Capsule(center1: Physics3D.b3MulSV(-half, axis), center2: Physics3D.b3MulSV(half, axis), radius: b.radius)
                    q = Physics3D.b3Quat(v: Physics3D.b3Vec3(), s: 1)
                }
                let g = r.gap(depth: hull.pointee.innerRadius + b.radius)
                var xf = settle(r.pose(d, q, g, { hullSupport(hull, $0) }, { capsuleSupport(b, $0) }), g, Proxy(hull), Proxy(b))
                if k % 7 == 0 {
                    // The capsule's middle inside the hull: deep
                    let points = Physics3D.b3GetHullPoints(hull)!
                    let inside = Physics3D.b3Lerp(hull.pointee.center, points[r.int(0 ... Int(hull.pointee.vertexCount) - 1)], r.float(0 ... 0.9))
                    let middle = Physics3D.b3Lerp(b.center1, b.center2, 0.5)
                    xf.p = Physics3D.b3Sub(inside, Physics3D.b3RotateVector(xf.q, middle))
                }
                var ourCache = Physics3D.b3SimplexCache()
                var theirCache = CBox3D.b3SimplexCache()
                for step in 0 ..< 3 {
                    let capacity: Int32 = cases % 40 == 0 ? Int32(r.int(0 ... 1)) : Int32(r.int(2 ... 4))
                    let m = ManifoldPair(capacity: Int(capacity), initialCount: 3)
                    Physics3D.b3CollideHullAndCapsule(&m.ours, capacity, hull, b, xf, &ourCache)
                    C.b3CollideHullAndCapsule(m, capacity, hull, b, xf, &theirCache)
                    let difference = m.difference()
                    #expect(difference == nil, "\(name), case \(k), step \(step): \(difference ?? "")")
                    #expect(sameSimplexCache(ourCache, theirCache), "\(name), case \(k), step \(step): cache")
                    counts[m.ours.pointCount, default: 0] += 1
                    cases += 1
                    xf = r.nudge(xf, 0.01)
                }
            }
        }
        #expect(cases > 5_000 && counts[1, default: 0] > 1_000 && counts[2, default: 0] > 500 && counts[0, default: 0] > 500, "\(cases) \(counts)")
    }

    // MARK: Hulls

    /// Pairs of hulls over a few steps of motion, each step warm started from
    /// the SAT cache the last left, and now and then a manual feature.
    @Test func collideHullsIsBox3Ds() {
        var r = Random(seed: 308)
        let set = HullSet(seed: 309)
        let hulls = set.hulls
        var outcomes = Set<String>()
        var counts = [Int32: Int]()
        var hits = 0
        var cases = 0
        for k in 0 ..< 4_000 {
            let (hullA, nameA) = hulls[r.int(0 ... hulls.count - 1)]
            let (hullB, nameB) = hulls[r.int(0 ... hulls.count - 1)]
            var xf = r.hullPose(hullA, hullB)
            var ourCache = Physics3D.b3SATCache()
            if k % 20 == 0 {
                // Box3D's testing features
                ourCache.type = UInt8(r.int(6 ... 8))
            }
            var theirCache: CBox3D.b3SATCache = reinterpret(ourCache)
            for step in 0 ..< 4 {
                let capacity: Int32 = cases % 50 == 0 ? Int32(r.int(0 ... 3)) : Int32(r.int(4 ... 6))
                let m = ManifoldPair(capacity: Int(capacity), initialCount: 2)
                switch r.int(0 ... 2) {
                case 0:
                    Physics3D.b3CollideHulls(&m.ours, capacity, hullA, hullB, xf, &ourCache)
                    C.b3CollideHulls(m, capacity, hullA, hullB, xf, &theirCache)
                default:
                    let width: Int32 = r.bool() ? 4 : 8
                    Physics3D.b3CollideHullsAtWidth(&m.ours, capacity, hullA, hullB, xf, &ourCache, width)
                    C.b3CollideHullsAtWidth(m, capacity, hullA, hullB, xf, &theirCache, width)
                }
                let difference = m.difference()
                #expect(difference == nil, "\(nameA) and \(nameB), case \(k), step \(step): \(difference ?? "")")
                #expect(sameSATCache(ourCache, theirCache), "\(nameA) and \(nameB), case \(k), step \(step): cache \(ourCache), C's \(theirCache)")
                if difference != nil || !sameSATCache(ourCache, theirCache) {
                    // Go on from the same state.
                    theirCache = reinterpret(ourCache)
                }
                outcomes.insert("type \(ourCache.type) points \(m.ours.pointCount)")
                counts[m.ours.pointCount, default: 0] += 1
                hits += Int(ourCache.hit)
                cases += 1
                xf = r.int(0 ... 9) == 0 ? r.hullPose(hullA, hullB) : r.nudge(xf, 0.005)
            }
        }
        // Separated by each kind of axis; touching on a face of A, a face of B, an edge pair.
        for type in [2, 3, 4] {
            #expect(outcomes.contains("type \(type) points 0"), "separated by type \(type)")
            #expect(outcomes.contains("type \(type) points 1") || type != 4, "touching by type \(type)")
        }
        // Two points need a sliver of a clipped face, which random poses don't find.
        #expect(counts[1, default: 0] > 300 && counts[3, default: 0] > 300 && counts[4, default: 0] > 2_000, "\(counts) \(outcomes.sorted())")
        #expect(hits > 2_000)
    }

    @Test func computeSeparatingAxisIsBox3Ds() {
        var r = Random(seed: 310)
        let set = HullSet(seed: 311)
        let hulls = set.hulls
        var separated = [UInt32: Int]()
        for k in 0 ..< 5_000 {
            let (hullA, nameA) = hulls[r.int(0 ... hulls.count - 1)]
            let (hullB, nameB) = hulls[r.int(0 ... hulls.count - 1)]
            let xf = r.hullPose(hullA, hullB)
            let earlyReturn = r.bool()
            let ours: Physics3D.b3AxisQuery
            let theirs: CBox3DInternal.b3AxisQuery
            switch r.int(0 ... 2) {
            case 0:
                ours = Physics3D.b3ComputeSeparatingAxis(hullA, hullB, xf, earlyReturn)
                theirs = CBox3DInternal.b3ComputeSeparatingAxis(asC(hullA), asC(hullB), reinterpret(xf), earlyReturn)
            case 1:
                ours = Physics3D.b3ComputeSeparatingAxisW4(hullA, hullB, xf, earlyReturn)
                theirs = CBox3DInternal.b3ComputeSeparatingAxisW4(asC(hullA), asC(hullB), reinterpret(xf), earlyReturn)
            default:
                ours = Physics3D.b3ComputeSeparatingAxisAtWidth(hullA, hullB, xf, earlyReturn, 8)
                theirs = CBox3DInternal.b3ComputeSeparatingAxisAtWidth(asC(hullA), asC(hullB), reinterpret(xf), earlyReturn, 8)
            }
            let what = "\(nameA) and \(nameB), case \(k)"
            #expect(sameAxis(ours.faceA, theirs.faceA), "\(what): face A \(ours.faceA)")
            #expect(sameAxis(ours.faceB, theirs.faceB), "\(what): face B \(ours.faceB)")
            #expect(sameAxis(ours.edge, theirs.edge), "\(what): edge \(ours.edge)")
            #expect(ours.separatedFeature.rawValue == theirs.separatedFeature.rawValue, "\(what): separated feature")
            separated[ours.separatedFeature.rawValue, default: 0] += 1
        }
        #expect(separated[0, default: 0] > 1_000 && separated[2, default: 0] > 100 && separated[3, default: 0] > 100 && separated[4, default: 0] > 20)
    }

    // MARK: Contact builders

    // CBox3DInternal wraps these helpers only on arm64, the one architecture Box3D's simd.h declares them for.
    #if arch(arm64)

    /// The face and edge contact builders, from the axes Box3D's separating
    /// axis query gives.
    @Test func buildContactsAreBox3Ds() {
        var r = Random(seed: 312)
        let set = HullSet(seed: 313)
        let hulls = set.hulls
        var built = [0, 0, 0]
        for k in 0 ..< 3_000 {
            let (hullA, nameA) = hulls[r.int(0 ... hulls.count - 1)]
            let (hullB, nameB) = hulls[r.int(0 ... hulls.count - 1)]
            let xf = r.hullPose(hullA, hullB)
            let query = CBox3DInternal.b3ComputeSeparatingAxisW4(asC(hullA), asC(hullB), reinterpret(xf), false)
            let what = "\(nameA) and \(nameB), case \(k)"
            let capacity = Int32(r.int(4 ... 6))

            for kind in 0 ..< 3 {
                let axis: CBox3DInternal.b3SeparatingAxis
                switch kind {
                case 0: axis = query.faceA
                case 1: axis = query.faceB
                default: axis = query.edge
                }
                if kind == 2 && axis.indexA == Physics3D.B3_NULL_INDEX {
                    continue
                }
                let m = ManifoldPair(capacity: Int(capacity), initialCount: 1)
                var ourCache = Physics3D.b3SATCache(separation: 5, type: 1, indexA: 2, indexB: 3, hit: 1)
                var theirCache: CBox3D.b3SATCache = reinterpret(ourCache)
                let ourAxis: Physics3D.b3SeparatingAxis = reinterpret(axis)
                let ours: Bool
                let theirs: Bool
                switch kind {
                case 0:
                    ours = Physics3D.b3BuildFaceAContact(&m.ours, capacity, hullA, hullB, xf, ourAxis, &ourCache)
                    theirs = CBox3DInternal.b3x_BuildFaceAContact(&m.theirs, capacity, asC(hullA), asC(hullB), reinterpret(xf), axis, &theirCache)
                case 1:
                    ours = Physics3D.b3BuildFaceBContact(&m.ours, capacity, hullA, hullB, xf, ourAxis, &ourCache)
                    theirs = CBox3DInternal.b3x_BuildFaceBContact(&m.theirs, capacity, asC(hullA), asC(hullB), reinterpret(xf), axis, &theirCache)
                default:
                    ours = Physics3D.b3BuildEdgeContact(&m.ours, hullA, hullB, xf, ourAxis, &ourCache)
                    theirs = CBox3DInternal.b3x_BuildEdgeContact(&m.theirs, asC(hullA), asC(hullB), reinterpret(xf), axis, &theirCache)
                }
                #expect(ours == theirs, "\(what), kind \(kind)")
                let difference = m.difference()
                #expect(difference == nil, "\(what), kind \(kind): \(difference ?? "")")
                #expect(sameSATCache(ourCache, theirCache), "\(what), kind \(kind): cache")
                built[kind] += ours ? 1 : 0
            }

            // The incident polygon of B, against A's reference face.
            let refPlane = Physics3D.b3GetHullPlanes(hullA)![Int(query.faceA.indexA)]
            let incFace = Int32(r.int(0 ... Int(hullB.pointee.faceCount) - 1))
            var ourPolygon = [Physics3D.b3ClipVertex](repeating: Physics3D.b3ClipVertex(), count: Int(Physics3D.B3_MAX_CLIP_POINTS))
            var theirPolygon = [CBox3DInternal.b3ClipVertex](repeating: CBox3DInternal.b3ClipVertex(), count: Int(Physics3D.B3_MAX_CLIP_POINTS))
            let ourCount = Physics3D.b3BuildPolygon(&ourPolygon, xf, hullB, incFace, refPlane)
            let theirCount = CBox3DInternal.b3x_BuildPolygon(&theirPolygon, reinterpret(xf), asC(hullB), incFace, reinterpret(refPlane))
            #expect(ourCount == theirCount, "\(what): polygon")
            for i in 0 ..< Int(min(ourCount, theirCount)) {
                #expect(sameClipVertex(ourPolygon[i], theirPolygon[i]), "\(what): polygon vertex \(i)")
            }
        }
        #expect(built[0] > 500 && built[1] > 500 && built[2] > 300)
    }

    /// Reduces random clipped faces of up to 64 points to 4.
    @Test func reduceManifoldPointsIsBox3Ds() {
        var r = Random(seed: 314)
        var counts = [Int32: Int]()
        for k in 0 ..< 10_000 {
            let count = r.int(0 ... 64)
            let normal = r.unitVec3()
            let tangent1 = Physics3D.b3Normalize(Physics3D.b3Cross(normal, r.unitVec3()))
            let tangent2 = Physics3D.b3Cross(normal, tangent1)
            let size = r.float(0.001 ... 2)
            var points: [Physics3D.b3LocalManifoldPoint] = (0 ..< count).map { i in
                var p = Physics3D.b3MulSV(r.float(-size ... size), tangent1)
                p = Physics3D.b3MulAdd(p, r.float(-size ... size), tangent2)
                p = Physics3D.b3MulAdd(p, r.float(-0.01 ... 0.01), normal)
                let separation: Float = r.int(0 ... 4) == 0 ? r.float(0.02 ... 0.1) : r.float(-0.1 ... 0.02)
                return Physics3D.b3LocalManifoldPoint(point: p, separation: separation, pair: r.featurePair(), triangleIndex: Int32(i))
            }
            if count > 2 && r.bool() {
                // Repeats
                points[r.int(0 ... count - 1)] = points[r.int(0 ... count - 1)]
            }
            var theirPoints: [CBox3D.b3LocalManifoldPoint] = points.map { bitcast($0) }
            let capacity = Int32(r.int(0 ... 9) == 0 ? r.int(0 ... 3) : r.int(4 ... 6))
            let m = ManifoldPair(capacity: Int(capacity), initialCount: 7)
            m.ours.normal = normal
            m.theirs.normal = reinterpret(normal)
            Physics3D.b3ReduceManifoldPoints(&m.ours, capacity, &points, Int32(count))
            CBox3DInternal.b3x_ReduceManifoldPoints(&m.theirs, capacity, &theirPoints, Int32(count))
            let difference = m.difference()
            #expect(difference == nil, "case \(k): \(difference ?? "")")
            for i in 0 ..< count {
                let a = points[i]
                let b = theirPoints[i]
                #expect(sameWords(a.point, b.point) && same(a.separation, b.separation) && a.triangleIndex == b.triangleIndex, "case \(k): input point \(i)")
            }
            counts[m.ours.pointCount, default: 0] += 1
        }
        #expect(counts[0, default: 0] > 50 && counts[3, default: 0] > 50 && counts[4, default: 0] > 3_000)
    }

    // MARK: Clipping and the capsule helpers

    @Test func clipSegmentIsBox3Ds() {
        var r = Random(seed: 315)
        for k in 0 ..< 10_000 {
            var segment = FixedArray2(repeating: Physics3D.b3ClipVertex())
            segment[0] = Physics3D.b3ClipVertex(position: r.vec3(-2 ... 2), separation: r.float(-1 ... 1), pair: r.featurePair())
            segment[1] = Physics3D.b3ClipVertex(position: r.vec3(-2 ... 2), separation: r.float(-1 ... 1), pair: r.featurePair())
            if k % 10 == 0 {
                segment[1].position = segment[0].position
            }
            var theirs = [reinterpret(segment[0], as: CBox3DInternal.b3ClipVertex.self), reinterpret(segment[1], as: CBox3DInternal.b3ClipVertex.self)]
            let plane = k % 5 == 0 ? r.axisPlane() : r.plane(-1 ... 1)
            let ourCount = Physics3D.b3ClipSegment(&segment, plane)
            let theirCount = CBox3DInternal.b3x_ClipSegment(&theirs, reinterpret(plane))
            #expect(ourCount == theirCount, "case \(k)")
            #expect(sameClipVertex(segment[0], theirs[0]) && sameClipVertex(segment[1], theirs[1]), "case \(k)")
        }
    }

    /// The hull and capsule helpers: segment clipping against a face, the face
    /// and edge queries and the contacts built from them.
    @Test func hullAndCapsuleHelpersAreBox3Ds() {
        var r = Random(seed: 316)
        let set = HullSet(seed: 317)
        var built = [0, 0]
        for (hull, name) in set.hulls {
            for k in 0 ..< 100 {
                let b = r.manifoldCapsule()
                let g = r.gap(depth: hull.pointee.innerRadius + b.radius)
                let xf = settle(r.pose(r.unitVec3(), r.rotation(), g, { hullSupport(hull, $0) }, { capsuleSupport(b, $0) }), g, Proxy(hull), Proxy(b))
                var cb: CBox3D.b3Capsule = reinterpret(b)
                let what = "\(name), case \(k)"

                var segment = FixedArray2(repeating: Physics3D.b3ClipVertex())
                segment[0] = Physics3D.b3ClipVertex(position: Physics3D.b3TransformPoint(xf, b.center1), separation: 0.5, pair: r.featurePair())
                segment[1] = Physics3D.b3ClipVertex(position: Physics3D.b3TransformPoint(xf, b.center2), separation: 0.5, pair: r.featurePair())
                var theirSegment = [reinterpret(segment[0], as: CBox3DInternal.b3ClipVertex.self), reinterpret(segment[1], as: CBox3DInternal.b3ClipVertex.self)]
                let face = Int32(r.int(0 ... Int(hull.pointee.faceCount) - 1))
                let ourCount = Physics3D.b3ClipSegmentToHullFace(&segment, hull, face)
                let theirCount = CBox3DInternal.b3x_ClipSegmentToHullFace(&theirSegment, asC(hull), face)
                #expect(ourCount == theirCount, "\(what): clip")
                #expect(sameClipVertex(segment[0], theirSegment[0]) && sameClipVertex(segment[1], theirSegment[1]), "\(what): clip")

                let faceQuery = Physics3D.b3QueryFaceDirectionHullAndCapsule(hull, b, xf)
                let theirFaceQuery = CBox3DInternal.b3x_QueryFaceDirectionHullAndCapsule(asC(hull), &cb, reinterpret(xf))
                #expect(sameAxis(faceQuery, theirFaceQuery), "\(what): face query")

                let edgeQuery = Physics3D.b3QueryEdgeDirectionHullAndCapsule(hull, b, xf)
                let theirEdgeQuery = CBox3DInternal.b3x_QueryEdgeDirectionHullAndCapsule(asC(hull), &cb, reinterpret(xf))
                #expect(sameAxis(edgeQuery, theirEdgeQuery), "\(what): edge query")

                let m = ManifoldPair(capacity: 2, initialCount: 0)
                let ours = Physics3D.b3BuildHullFaceAndCapsuleContact(&m.ours, hull, b, xf, faceQuery)
                let theirs = CBox3DInternal.b3x_BuildHullFaceAndCapsuleContact(&m.theirs, asC(hull), &cb, reinterpret(xf), theirFaceQuery)
                #expect(ours == theirs, "\(what): face contact")
                #expect(m.difference() == nil, "\(what): face contact \(m.difference() ?? "")")
                built[0] += ours ? 1 : 0

                if edgeQuery.indexA != Physics3D.B3_NULL_INDEX {
                    let capacity = Int32(r.int(0 ... 2))
                    let e = ManifoldPair(capacity: Int(capacity), initialCount: 0)
                    let ours = Physics3D.b3BuildHullAndCapsuleEdgeContact(&e.ours, capacity, hull, b, xf, edgeQuery)
                    let theirs = CBox3DInternal.b3x_BuildHullAndCapsuleEdgeContact(&e.theirs, capacity, asC(hull), &cb, reinterpret(xf), theirEdgeQuery)
                    #expect(ours == theirs, "\(what): edge contact")
                    #expect(e.difference() == nil, "\(what): edge contact \(e.difference() ?? "")")
                    built[1] += ours ? 1 : 0
                }
            }
        }
        #expect(built[0] > 20 && built[1] > 300, "\(built)")
    }

    // MARK: The wide helpers

    @Test func testEdgeCandidateSortedIsBox3Ds() {
        var r = Random(seed: 318)
        var kept = 0
        for _ in 0 ..< 50_000 {
            let a1 = r.float(-2 ... 2, special: true)
            let a2 = r.float(-2 ... 2, special: true)
            let c = r.int(0 ... 9) == 0 ? r.float(0.9999 ... 1) : r.float(-1 ... 1, special: true)
            let bound = r.int(0 ... 9) == 0 ? -Float.infinity : r.float(-2 ... 2, special: true)
            let ours = Physics3D.b3TestEdgeCandidateSorted(a1, a2, c, bound)
            let theirs = CBox3DInternal.b3x_TestEdgeCandidateSorted(a1, a2, c, bound)
            #expect(ours == theirs, "\(a1) \(a2) \(c) \(bound)")
            kept += Int(ours)
        }
        #expect(kept > 10_000 && kept < 45_000)
        #expect(Physics3D.b3RoundUpToSIMDWidth(5) == CBox3DInternal.b3x_RoundUpToSIMDWidth(5))
    }

    /// The support, face dot, plane separation, transform and edge filter
    /// helpers on every hull.
    @Test func wideHelpersAreBox3Ds() {
        var r = Random(seed: 319)
        let set = HullSet(seed: 320)
        let n = Int(Physics3D.B3_MAX_HULL_VERTICES + 8)
        var ours = [Float](repeating: 0, count: 3 * n)
        var theirs = [Float](repeating: 0, count: 3 * n)
        for (hull, name) in set.hulls {
            let vertexStride = Int(Physics3D.b3GetHullSoaStride(hull.pointee.vertexCount))
            let vx = Physics3D.b3GetHullSoaVertices(hull)!
            let vy = vx + vertexStride
            let vz = vy + vertexStride
            let wideVertexCount = Physics3D.b3RoundUpToSIMDWidth(hull.pointee.vertexCount)
            let faceStride = Int(Physics3D.b3GetHullSoaStride(hull.pointee.faceCount))
            let nx = Physics3D.b3GetHullSoaNormals(hull)!
            let wideFaceCount = Physics3D.b3RoundUpToSIMDWidth(hull.pointee.faceCount)
            let center = Physics3D.b3AABB_Center(hull.pointee.aabb)
            let extents = Physics3D.b3AABB_Extents(hull.pointee.aabb)

            for k in 0 ..< 100 {
                let what = "\(name), case \(k)"
                let direction = r.unitVec3()

                // Support
                let bias = Physics3D.b3Dot(direction, center) + 1.0625 * Physics3D.b3Dot(Physics3D.b3Abs(direction), extents)
                var support: Float = 0
                var index: Int32 = 0
                Physics3D.b3GetSupportWide(direction, vx, vy, vz, wideVertexCount, bias, &support, &index)
                var theirSupport: Float = 0
                var theirIndex: Int32 = 0
                CBox3DInternal.b3x_GetSupportWide(reinterpret(direction), vx, vy, vz, wideVertexCount, bias, &theirSupport, &theirIndex)
                #expect(same(support, theirSupport) && index == theirIndex, "\(what): support")

                let planeSeparation = r.float(-2 ... 2)
                var faceIndex: Int32 = 0
                var theirFaceIndex: Int32 = 0
                let separation = Physics3D.b3GetFaceSeparation(direction, planeSeparation, vx, vy, vz, wideVertexCount, center, extents, &faceIndex)
                let theirSeparation = CBox3DInternal.b3x_GetFaceSeparation(
                    reinterpret(direction), planeSeparation, vx, vy, vz, wideVertexCount, reinterpret(center), reinterpret(extents), &theirFaceIndex
                )
                #expect(same(separation, theirSeparation) && faceIndex == theirFaceIndex, "\(what): face separation")

                // Face dots and plane separations
                let d = r.vec3(-3 ... 3)
                Physics3D.b3GetFaceDots(hull, d, &ours)
                CBox3DInternal.b3x_GetFaceDots(asC(hull), reinterpret(d), &theirs)
                #expect(ours.prefix(Int(wideFaceCount)).map { $0.bitPattern } == theirs.prefix(Int(wideFaceCount)).map { $0.bitPattern }, "\(what): face dots")
                Physics3D.b3GetFacePlaneSeparations(hull, d, &ours)
                CBox3DInternal.b3x_GetFacePlaneSeparations(asC(hull), reinterpret(d), &theirs)
                #expect(ours.prefix(Int(wideFaceCount)).map { $0.bitPattern } == theirs.prefix(Int(wideFaceCount)).map { $0.bitPattern }, "\(what): plane separations")

                // Edge filter
                let edgeCount = Int(hull.pointee.edgeCount) / 2
                var indices = (0 ..< edgeCount).filter { _ in r.int(0 ... 3) != 0 }.map { Int32(2 * $0) }
                var theirIndices = indices
                let bound = r.float(-1 ... 2)
                let kept = Physics3D.b3FilterEdgeCandidates(hull, ours, bound, &indices, Int32(indices.count))
                let theirKept = CBox3DInternal.b3x_FilterEdgeCandidates(asC(hull), theirs, bound, &theirIndices, Int32(theirIndices.count))
                #expect(kept == theirKept && indices == theirIndices, "\(what): edge filter")

                // Negative transforms of points and normals
                let rotation = Physics3D.b3MakeMatrixFromQuat(r.quat())
                let p = r.vec3(-3 ... 3)
                let isPoint = r.bool()
                let count = isPoint ? wideVertexCount : wideFaceCount
                let (inX, inY, inZ) = isPoint ? (vx, vy, vz) : (nx, nx + faceStride, nx + 2 * faceStride)
                ours.withUnsafeMutableBufferPointer { o in
                    let base = o.baseAddress!
                    Physics3D.b3NegativeTransformFromSoA(rotation, p, inX, inY, inZ, count, base, base + n, base + 2 * n, isPoint)
                }
                theirs.withUnsafeMutableBufferPointer { t in
                    let base = t.baseAddress!
                    CBox3DInternal.b3x_NegativeTransformFromSoA(reinterpret(rotation), reinterpret(p), inX, inY, inZ, count, base, base + n, base + 2 * n, isPoint)
                }
                #expect(ours.map { $0.bitPattern } == theirs.map { $0.bitPattern }, "\(what): negative transform")
            }
        }
    }

    #endif
}
