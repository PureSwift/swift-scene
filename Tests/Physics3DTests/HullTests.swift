//
//  HullTests.swift
//  Physics3DTests
//
//  Box3D's hull.c against Physics3D's: whole hull blobs compared byte for
//  byte, and the queries on them bit for bit.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

fileprivate typealias b3Vec2 = Physics3D.b3Vec2
fileprivate typealias b3Vec3 = Physics3D.b3Vec3
fileprivate typealias b3Transform = Physics3D.b3Transform
fileprivate typealias b3RayCastInput = Physics3D.b3RayCastInput
fileprivate typealias b3Point2D = Physics3D.b3Point2D

@Suite struct HullTests {

    // MARK: Point clouds

    /// A random point cloud, of one of several kinds: spread in a box or on
    /// a sphere, flat, on a line, with duplicates, on a lattice (many ties),
    /// tiny or huge, few or many points.
    fileprivate static func cloud(_ r: inout Random, kind: Int) -> [b3Vec3] {
        let scale: Float = [1, 0.001, 1000, 10, 0.05, 1e5][r.int(0 ... 5)]
        let n = r.int(0 ... 3) == 0 ? r.int(4 ... 8) : r.int(4 ... 300)
        let offset = r.int(0 ... 2) == 0 ? r.vec3(-50 ... 50) : b3Vec3()
        var points: [b3Vec3]
        switch kind % 10 {
        case 0:
            // spread in a box
            points = (0 ..< n).map { _ in r.vec3(-scale ... scale) }
        case 1:
            // on a sphere
            points = (0 ..< n).map { _ in b3MulSV(scale, r.unitVec3()) }
        case 2:
            // flat, exactly
            let z = r.float(-scale ... scale)
            points = (0 ..< n).map { _ in b3Vec3(x: r.float(-scale ... scale), y: r.float(-scale ... scale), z: z) }
        case 3:
            // nearly flat
            let thickness = scale * [1e-7, 1e-4, 1e-3, 0.01][r.int(0 ... 3)]
            let q = r.quat()
            points = (0 ..< n).map { _ in
                b3RotateVector(q, b3Vec3(x: r.float(-scale ... scale), y: r.float(-scale ... scale), z: r.float(-thickness ... thickness)))
            }
        case 4:
            // on a line, with a little noise sometimes
            var d = r.unitVec3()
            var noise = r.bool() ? 0 : scale * 1e-5
            #if DEBUG
            // Box3D's own debug build asserts (b->horizonCount >= 3) on some lines that are
            // not exactly straight, as Physics3D's does; its release build returns NULL, and
            // release runs check them. Debug runs take exact lines, along an axis.
            d = [b3Vec3(x: 1, y: 0, z: 0), b3Vec3(x: 0, y: 1, z: 0), b3Vec3(x: 0, y: 0, z: 1)][r.int(0 ... 2)]
            noise = 0
            #endif
            points = (0 ..< n).map { _ in b3Add(b3MulSV(r.float(-scale ... scale), d), r.vec3(-noise ... noise)) }
        case 5:
            // a few distinct points, duplicated many times
            let distinct = (0 ..< r.int(1 ... 12)).map { _ in r.vec3(-scale ... scale) }
            points = (0 ..< n).map { _ in distinct[r.int(0 ... distinct.count - 1)] }
        case 6:
            // an integer lattice: many coplanar faces and ties
            let k = r.int(1 ... 4)
            points = (0 ..< n).map { _ in
                b3MulSV(scale / Float(k), b3Vec3(x: Float(r.int(-k ... k)), y: Float(r.int(-k ... k)), z: Float(r.int(-k ... k))))
            }
        case 7:
            // a box's corners with jitter, plus interior points
            let h = r.vec3(0.01 * scale ... scale)
            let jitter = scale * [0, 1e-6, 1e-3][r.int(0 ... 2)]
            points = (0 ..< n).map { i in
                if i < 8 {
                    let corner = b3Vec3(x: i & 1 == 0 ? -h.x : h.x, y: i & 2 == 0 ? -h.y : h.y, z: i & 4 == 0 ? -h.z : h.z)
                    return b3Add(corner, r.vec3(-jitter ... jitter))
                }
                return b3Mul(h, r.vec3(-1 ... 1))
            }
        case 8:
            // a cylinder's rims with jitter: many nearly coplanar faces
            let sides = r.int(3 ... 40)
            let radius = r.float(0.1 ... 1) * scale
            let height = r.float(0.01 ... 1) * scale
            points = []
            for i in 0 ..< n {
                let angle: Float = 2 * Physics3D.B3_PI * Float(i % sides) / Float(sides)
                let y: Float = (i / sides) % 2 == 0 ? 0 : height
                let rim = b3Vec3(x: radius * Physics3D.b3Cos(angle), y: y, z: radius * Physics3D.b3Sin(angle))
                points.append(Physics3D.b3Add(rim, r.vec3(-scale * 1e-6 ... scale * 1e-6)))
            }
        default:
            // an ellipsoid, stretched
            let stretch = b3Vec3(x: r.float(0.001 ... 1), y: r.float(0.001 ... 1), z: r.float(0.001 ... 1))
            points = (0 ..< n).map { _ in b3MulSV(scale, b3Mul(stretch, r.unitVec3())) }
        }
        return points.map { b3Add($0, offset) }
    }

    /// Physics3D's hull of a cloud and Box3D's: both nil, or the same bytes.
    /// Returns Physics3D's, or nil, and whether they agree.
    fileprivate static func compare(_ points: [b3Vec3], _ maxVertexCount: Int32) -> (UnsafeMutablePointer<Physics3D.b3HullData>?, Bool) {
        let ours = points.withUnsafeBufferPointer { Physics3D.b3CreateHull($0.baseAddress!, Int32(points.count), maxVertexCount) }
        let theirs = C.b3CreateHull(points, maxVertexCount)
        defer { CBox3D.b3DestroyHull(theirs) }
        if let ours, let theirs {
            return (ours, blobBytes(ours) == blobBytes(theirs))
        }
        return (ours, ours == nil && theirs == nil)
    }

    @Test(arguments: 0 ..< 10)
    func hullsAreBox3Ds(kind: Int) {
        var r = Random(seed: 1000 + UInt64(kind))
        var made = 0
        var mismatches: [Int] = []
        for index in 0 ..< 1_500 {
            let points = HullTests.cloud(&r, kind: kind)
            let maxVertexCount: Int32 = r.int(0 ... 2) == 0 ? r.int32(0 ... 140) : Int32(points.count)
            let (ours, same) = HullTests.compare(points, maxVertexCount)
            if !same {
                mismatches.append(index)
            }
            if let ours {
                made += 1
                Physics3D.b3DestroyHull(ours)
            }
        }
        #expect(mismatches.isEmpty, "kind \(kind): \(mismatches.count) hulls differ, the first \(mismatches.first ?? -1)")
        // Flat clouds and lines make none, and many large clouds exceed the face limit.
        if kind != 2 && kind != 4 {
            #expect(made > (kind == 3 ? 100 : 300), "kind \(kind): only \(made) hulls made")
        }
    }

    @Test func tooFewPointsMakeNoHull() {
        var r = Random(seed: 7)
        for count in 0 ..< 4 {
            let points = (0 ..< max(count, 1)).map { _ in r.vec3(-1 ... 1) }
            let ours = points.withUnsafeBufferPointer { Physics3D.b3CreateHull($0.baseAddress!, Int32(count), 32) }
            #expect(ours == nil)
            #expect(C.b3CreateHull(Array(points.prefix(count)), 32) == nil)
        }
    }

    // MARK: Shape makers

    @Test func shapeMakersAreBox3Ds() {
        var r = Random(seed: 31)
        for _ in 0 ..< 400 {
            let height = r.float(0.02 ... 20)
            let radius = r.float(0.05 ... 20)
            let yOffset = r.float(-10 ... 10)
            let sides = r.int32(3 ... 32)
            let ours = Physics3D.b3CreateCylinder(height, radius, yOffset, sides)!
            let theirs = CBox3D.b3CreateCylinder(height, radius, yOffset, sides)!
            #expect(blobBytes(ours) == blobBytes(theirs), "cylinder \(height) \(radius) \(yOffset) \(sides)")
            Physics3D.b3DestroyHull(ours)
            CBox3D.b3DestroyHull(theirs)
        }
        for _ in 0 ..< 400 {
            let height = r.float(0.02 ... 20)
            let radius1 = r.float(0.05 ... 20)
            let radius2 = r.float(0.05 ... 20)
            let slices = r.int32(4 ... 32)
            let ours = Physics3D.b3CreateCone(height, radius1, radius2, slices)!
            let theirs = CBox3D.b3CreateCone(height, radius1, radius2, slices)!
            #expect(blobBytes(ours) == blobBytes(theirs), "cone \(height) \(radius1) \(radius2) \(slices)")
            Physics3D.b3DestroyHull(ours)
            CBox3D.b3DestroyHull(theirs)
        }
        for _ in 0 ..< 400 {
            let radius = r.float(0.01 ... 100)
            let ours = Physics3D.b3CreateRock(radius)!
            let theirs = CBox3D.b3CreateRock(radius)!
            #expect(blobBytes(ours) == blobBytes(theirs), "rock \(radius)")
            Physics3D.b3DestroyHull(ours)
            CBox3D.b3DestroyHull(theirs)

            let ours2 = Physics3D.b3CreateComplexHull(radius)!
            let theirs2 = CBox3D.b3CreateComplexHull(radius)!
            #expect(blobBytes(ours2) == blobBytes(theirs2), "complex hull \(radius)")
            Physics3D.b3DestroyHull(ours2)
            CBox3D.b3DestroyHull(theirs2)
        }
    }

    // MARK: Clone and transform

    @Test func cloningIsBox3Ds() {
        var r = Random(seed: 41)
        var tested = 0
        for index in 0 ..< 3_000 {
            let points = HullTests.cloud(&r, kind: [0, 1, 6, 7, 8, 9][index % 6])
            guard let hull = points.withUnsafeBufferPointer({ Physics3D.b3CreateHull($0.baseAddress!, Int32(points.count), 64) }) else {
                continue
            }
            defer { Physics3D.b3DestroyHull(hull) }

            let clone = Physics3D.b3CloneHull(hull)!
            let cClone = CBox3D.b3CloneHull(asC(hull))!
            #expect(blobBytes(clone) == blobBytes(hull) && blobBytes(cClone) == blobBytes(hull))
            #expect(Physics3D.b3CompareHullData(clone, hull) && Physics3D.b3HashHullData(clone) == CBox3DInternal.b3HashHullData(cClone))
            Physics3D.b3DestroyHull(clone)
            CBox3D.b3DestroyHull(cClone)

            let transform = r.int(0 ... 3) == 0 ? b3Transform_identity : r.transform(-20 ... 20)
            var scale = r.vec3(0.05 ... 4)
            switch r.int(0 ... 5) {
            case 0:
                scale = b3Vec3(x: 1, y: 1, z: 1)
            case 1:
                scale.x = -scale.x
            case 2:
                scale = b3Neg(scale)
            case 3:
                scale.y = -scale.y
                scale.z = -scale.z
            case 4:
                scale.z = r.float(-1e-6 ... 1e-6)
            default:
                break
            }
            let ours = Physics3D.b3CloneAndTransformHull(hull, transform, scale)
            let theirs = C.b3CloneAndTransformHull(hull, transform, scale)
            #expect((ours == nil) == (theirs == nil))
            if let ours, let theirs {
                #expect(blobBytes(ours) == blobBytes(theirs), "clone \(index) scale \(scale)")
                tested += 1
            }
            Physics3D.b3DestroyHull(ours)
            CBox3D.b3DestroyHull(theirs)
        }
        #expect(tested > 1_000)
        #expect(Physics3D.b3CloneHull(nil) == nil && Physics3D.b3CloneAndTransformHull(nil, b3Transform_identity, b3Vec3(x: 1, y: 1, z: 1)) == nil)
    }

    @Test func comparingHullsIsBox3Ds() {
        let a = Physics3D.b3CreateRock(1)!
        let b = Physics3D.b3CreateRock(1)!
        let c = Physics3D.b3CreateRock(2)!
        let d = Physics3D.b3CreateCylinder(1, 1, 0, 6)!
        for (x, y) in [(a, a), (a, b), (a, c), (a, d), (d, c)] {
            #expect(Physics3D.b3CompareHullData(x, y) == CBox3DInternal.b3CompareHullData(asC(x), asC(y)))
            #expect(Physics3D.b3HashHullData(x) == CBox3DInternal.b3HashHullData(asC(x)))
        }
        for hull in [a, b, c, d] {
            Physics3D.b3DestroyHull(hull)
        }
    }

    // MARK: Queries

    @Test func queriesAreBox3Ds() {
        var r = Random(seed: 51)
        var hits = 0
        for index in 0 ..< 1_500 {
            let points = HullTests.cloud(&r, kind: [0, 1, 6, 7, 8, 9][index % 6])
            let maxVertexCount = r.int32(4 ... 128)
            let (made, same) = HullTests.compare(points, maxVertexCount)
            #expect(same)
            guard let hull = made else {
                continue
            }
            defer { Physics3D.b3DestroyHull(hull) }
            let cHull = asC(hull)

            #expect(Physics3D.b3IsValidHull(hull) == CBox3DInternal.b3IsValidHull(cHull))

            let density = r.float(0.1 ... 10)
            #expect(sameWords(Physics3D.b3ComputeHullMass(hull, density), CBox3D.b3ComputeHullMass(cHull, density)))

            for _ in 0 ..< 10 {
                let xf1 = r.transform(-50 ... 50)
                let xf2 = r.transform(-50 ... 50)
                #expect(sameWords(Physics3D.b3ComputeHullAABB(hull, xf1), CBox3D.b3ComputeHullAABB(cHull, reinterpret(xf1))))
                #expect(sameWords(Physics3D.b3ComputeSweptHullAABB(hull, xf1, xf2), CBox3DInternal.b3ComputeSweptHullAABB(cHull, reinterpret(xf1), reinterpret(xf2))))

                let origin = r.vec3(-10 ... 10)
                #expect(sameWords(Physics3D.b3ComputeHullExtent(hull, origin), CBox3DInternal.b3ComputeHullExtent(cHull, reinterpret(origin))))

                var direction = r.unitVec3()
                if r.int(0 ... 4) == 0 {
                    // along an axis: ties between faces and vertices
                    direction = [b3Vec3_axisX, b3Vec3_axisY, b3Vec3_axisZ, b3Neg(b3Vec3_axisX)][r.int(0 ... 3)]
                }
                #expect(sameWords(Physics3D.b3ComputeHullProjectedArea(hull, direction), CBox3DInternal.b3ComputeHullProjectedArea(cHull, reinterpret(direction))))
                #expect(Physics3D.b3FindHullSupportVertex(hull, direction) == CBox3DInternal.b3FindHullSupportVertex(cHull, reinterpret(direction)))
                #expect(Physics3D.b3FindHullSupportFace(hull, direction) == CBox3DInternal.b3FindHullSupportFace(cHull, reinterpret(direction)))

                // Rays from around the hull, some starting inside, some parallel to a face.
                let center = Physics3D.b3AABB_Center(hull.pointee.aabb)
                let extent = b3Length(Physics3D.b3AABB_Extents(hull.pointee.aabb))
                var input = b3RayCastInput(
                    origin: b3Add(center, b3MulSV(extent * r.float(0 ... 3), r.unitVec3())),
                    translation: b3MulSV(extent * r.float(0.01 ... 6), r.unitVec3()),
                    maxFraction: r.float(0 ... 1.5)
                )
                if r.int(0 ... 5) == 0 {
                    input.translation = b3MulSV(extent, [b3Vec3_axisX, b3Vec3_axisY, b3Vec3_axisZ][r.int(0 ... 2)])
                }
                let ours = Physics3D.b3RayCastHull(hull, input)
                let theirs = C.b3RayCastHull(hull, input)
                #expect(sameWords(ours, theirs))
                if ours.hit {
                    hits += 1
                }
            }
        }
        #expect(hits > 1_000)
    }

    // MARK: Box hulls

    @Test func boxHullsAreBox3Ds() {
        var r = Random(seed: 61)
        for _ in 0 ..< 3_000 {
            let h = r.vec3(0 ... 10)
            let transform = r.transform(-20 ... 20)
            #expect(bytes(Physics3D.b3MakeTransformedBoxHull(h.x, h.y, h.z, transform)) == C.b3MakeTransformedBoxHull(h.x, h.y, h.z, transform))
            #expect(bytes(Physics3D.b3MakeBoxHull(h.x, h.y, h.z)) == bytes(CBox3D.b3MakeBoxHull(h.x, h.y, h.z)))
            #expect(bytes(Physics3D.b3MakeCubeHull(h.x)) == bytes(CBox3D.b3MakeCubeHull(h.x)))
            let offset = r.vec3(-20 ... 20)
            #expect(bytes(Physics3D.b3MakeOffsetBoxHull(h.x, h.y, h.z, offset)) == bytes(CBox3D.b3MakeOffsetBoxHull(h.x, h.y, h.z, reinterpret(offset))))

            var postScale = r.vec3(0.01 ... 5)
            if r.bool() {
                postScale.x = -postScale.x
            }
            if r.bool() {
                postScale.y = -postScale.y
            }
            if r.bool() {
                postScale.z = -postScale.z
            }
            #expect(bytes(Physics3D.b3MakeScaledBoxHull(h, transform, postScale)) == C.b3MakeScaledBoxHull(h, transform, postScale))

            var h1 = h
            var xf1 = transform
            var h2 = h
            var xf2 = transform
            let minHalfWidth = r.float(0.001 ... 1)
            Physics3D.b3ScaleBox(&h1, &xf1, postScale, minHalfWidth)
            C.b3ScaleBox(&h2, &xf2, postScale, minHalfWidth)
            #expect(sameWords(h1, h2) && sameWords(xf1, xf2))
        }

        // A box hull's blob is a hull like any other.
        var box = Physics3D.b3MakeTransformedBoxHull(1, 2, 3, r.transform(-5 ... 5))
        withUnsafePointer(to: &box.base) { hull in
            let input = b3RayCastInput(origin: b3Vec3(x: -10, y: 0.1, z: 0.2), translation: b3Vec3(x: 20, y: 0, z: 0), maxFraction: 1)
            #expect(sameWords(Physics3D.b3RayCastHull(hull, input), C.b3RayCastHull(hull, input)))
            #expect(Physics3D.b3FindHullSupportVertex(hull, Physics3D.b3Vec3_axisY) == CBox3DInternal.b3FindHullSupportVertex(asC(hull), reinterpret(Physics3D.b3Vec3_axisY)))
        }
    }

    @Test func boxHullLayoutIsBox3Ds() {
        let box = Physics3D.b3MakeBoxHull(1, 1, 1)
        #expect(MemoryLayout<Physics3D.b3BoxHull>.size == 696 && Int(box.base.byteCount) == Int(CBox3DInternal.b3x_BoxHullOffset(-1)))
        let offsets = [
            box.base.vertexOffset, box.base.pointOffset, box.base.edgeOffset, box.base.planeOffset, box.base.faceOffset,
            box.base.soaVertexOffset, box.base.soaNormalOffset, box.base.edgeCosineOffset,
        ]
        for (field, offset) in offsets.enumerated() {
            #expect(offset == CBox3DInternal.b3x_BoxHullOffset(Int32(field)))
        }
        #expect(MemoryLayout<Physics3D.b3BoxHull>.offset(of: \.vx) == Int(box.base.soaVertexOffset))
        #expect(MemoryLayout<Physics3D.b3BoxHull>.offset(of: \.edgeCosines) == Int(box.base.edgeCosineOffset))
        for count in -1 ... 300 {
            #expect(Physics3D.b3GetHullSoaStride(Int32(count)) == CBox3DInternal.b3x_GetHullSoaStride(Int32(count)))
        }
    }

    // MARK: 2D hull

    fileprivate static func points2D(_ r: inout Random) -> [b3Point2D] {
        let n = r.int(0 ... 40)
        let scale: Float = [1, 0.01, 0.002, 100][r.int(0 ... 3)]
        var points: [b3Point2D] = []
        for i in 0 ..< n {
            var p = r.vec2(-scale ... scale)
            switch r.int(0 ... 6) {
            case 0 where !points.isEmpty:
                // an exact duplicate
                p = points[r.int(0 ... points.count - 1)].p
            case 1 where !points.isEmpty:
                // a near duplicate, within the weld tolerance
                p = b3Vec2(x: points[r.int(0 ... points.count - 1)].p.x + r.float(-0.0005 ... 0.0005), y: points.last!.p.y)
            case 2:
                // on a lattice: collinear and tied points
                p = b3Vec2(x: Float(r.int(-3 ... 3)) * scale / 3, y: Float(r.int(-3 ... 3)) * scale / 3)
            default:
                break
            }
            // Indices are distinct, as contact points' are, but not in order.
            points.append(b3Point2D(p: p, separation: r.float(-0.05 ... 0.05), originalIndex: Int32((i * 7 + 3) % 41)))
        }
        return points
    }

    @Test func hulls2DAreBox3Ds() {
        var r = Random(seed: 71)
        for index in 0 ..< 30_000 {
            let points = HullTests.points2D(&r)
            let flags = Int32(index % 8)
            var pts = points
            var hull = [b3Point2D](repeating: b3Point2D(), count: 2 * max(points.count, 1))
            let count = Physics3D.b3Hull2D(&pts, Int32(pts.count), &hull, flags)
            let (cCount, cPts, cHull) = C.b3Hull2D(points, flags)
            let ourHull = Array(hull.prefix(Int(count)))
            #expect(count == cCount && pts.map { bytes($0) } == cPts.map { bytes($0) }, "2D hull \(index)")
            #expect(ourHull.map { bytes($0) } == cHull.map { bytes($0) }, "2D hull \(index)")

            if count >= 3 {
                let target = r.int32(3 ... 8)
                var simplified = ourHull
                let simplifiedCount = Physics3D.b3SimplifyHull2D(&simplified, count, target)
                let (cSimplifiedCount, cSimplified) = C.b3SimplifyHull2D(ourHull, target)
                #expect(simplifiedCount == cSimplifiedCount)
                #expect(Array(simplified.prefix(Int(simplifiedCount))).map { bytes($0) } == cSimplified.map { bytes($0) }, "simplified \(index)")
            }
        }
    }

    /// Many points with the same coordinates and long runs of equal keys, so
    /// the quicksort partitions (16 or more) with ties.
    @Test func sorting2DTiesIsBox3Ds() {
        var r = Random(seed: 81)
        for index in 0 ..< 5_000 {
            let n = r.int(16 ... 200)
            let distinct = (0 ..< r.int(1 ... 6)).map { _ in b3Vec2(x: Float(r.int(-2 ... 2)), y: Float(r.int(-2 ... 2))) }
            let points = (0 ..< n).map { i in
                b3Point2D(p: distinct[r.int(0 ... distinct.count - 1)], separation: r.float(-0.1 ... 0.1), originalIndex: Int32(r.int(0 ... 1) == 0 ? i : (n - i) % 23))
            }
            let flags = Int32(index % 8)
            var pts = points
            var hull = [b3Point2D](repeating: b3Point2D(), count: 2 * n)
            let count = Physics3D.b3Hull2D(&pts, Int32(n), &hull, flags)
            let (cCount, cPts, cHull) = C.b3Hull2D(points, flags)
            #expect(count == cCount && pts.map { bytes($0) } == cPts.map { bytes($0) })
            #expect(Array(hull.prefix(Int(count))).map { bytes($0) } == cHull.map { bytes($0) })
        }
    }
}
