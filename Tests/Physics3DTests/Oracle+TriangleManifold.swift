//
//  Oracle+TriangleManifold.swift
//  Physics3DTests
//
//  Box3D's triangle_manifold.c and hull.c's distance queries, as the oracle
//  for Physics3D's: manifolds with point buffers on both sides, random
//  triangles, spheres, capsules and triangles placed against hulls.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D

/// A Physics3D local manifold and Box3D's, each over its own point buffer,
/// starting from the same bytes.
final class TriangleManifoldPair {

    static let bufferCount = 128

    let ourPoints: UnsafeMutablePointer<Physics3D.b3LocalManifoldPoint>
    let theirPoints: UnsafeMutablePointer<CBox3D.b3LocalManifoldPoint>
    var ours: Physics3D.b3LocalManifold
    var theirs: CBox3D.b3LocalManifold

    /// Both manifolds and buffers filled with the same random bytes, so that
    /// a field one side leaves alone and the other writes shows.
    init(_ r: inout Random) {
        ourPoints = .allocate(capacity: Self.bufferCount)
        theirPoints = .allocate(capacity: Self.bufferCount)
        let byteCount = Self.bufferCount * MemoryLayout<Physics3D.b3LocalManifoldPoint>.stride
        precondition(byteCount == Self.bufferCount * MemoryLayout<CBox3D.b3LocalManifoldPoint>.stride)
        let ourBytes = UnsafeMutableRawPointer(ourPoints)
        let theirBytes = UnsafeMutableRawPointer(theirPoints)
        for i in stride(from: 0, to: byteCount, by: 8) {
            let word = r.next()
            ourBytes.storeBytes(of: word, toByteOffset: i, as: UInt64.self)
            theirBytes.storeBytes(of: word, toByteOffset: i, as: UInt64.self)
        }
        ours = Physics3D.b3LocalManifold(
            normal: r.vec3(-1 ... 1), triangleNormal: r.vec3(-1 ... 1), points: ourPoints, pointCount: r.int32(-1 ... 9),
            triangleIndex: r.int32(-1 ... 100), feature: Physics3D.b3TriangleFeature(rawValue: UInt32(r.int(0 ... 8)))
        )
        var copy = ours
        copy.points = UnsafeMutableRawPointer(theirPoints).assumingMemoryBound(to: Physics3D.b3LocalManifoldPoint.self)
        theirs = bitcast(copy)
    }

    deinit {
        ourPoints.deallocate()
        theirPoints.deallocate()
    }

    /// Whether the manifolds and their whole buffers are the same.
    var isSame: Bool {
        guard sameWords(ours.normal, theirs.normal), sameWords(ours.triangleNormal, theirs.triangleNormal),
              ours.pointCount == theirs.pointCount, ours.triangleIndex == theirs.triangleIndex,
              ours.feature.rawValue == theirs.feature.rawValue
        else {
            return false
        }
        for i in 0 ..< Self.bufferCount {
            let a = ourPoints[i], b = theirPoints[i]
            guard sameWords(a.point, b.point), Physics3DTests.same(a.separation, b.separation), bytes(a.pair) == bytes(b.pair),
                  a.triangleIndex == b.triangleIndex, a.triangleFeature == b.triangleFeature, a.meshFlags == b.meshFlags
            else {
                return false
            }
        }
        return true
    }

    /// A description of both, for a failure.
    var description: String {
        var text = "ours: n \(ours.normal) count \(ours.pointCount) feature \(ours.feature.rawValue)\n"
        text += "theirs: n \(theirs.normal) count \(theirs.pointCount) feature \(theirs.feature.rawValue)\n"
        for i in 0 ..< Int(max(0, min(8, max(ours.pointCount, theirs.pointCount)))) {
            text += "  \(i): \(ourPoints[i].point) \(ourPoints[i].separation) \(bytes(ourPoints[i].pair)) | \(theirPoints[i].point) \(theirPoints[i].separation) \(bytes(theirPoints[i].pair))\n"
        }
        return text
    }
}

extension Random {

    /// Two unit vectors that with `normal` make a right-handed basis.
    mutating func tangents(_ normal: Physics3D.b3Vec3) -> (Physics3D.b3Vec3, Physics3D.b3Vec3) {
        var u = Physics3D.b3Cross(normal, unitVec3())
        while Physics3D.b3LengthSquared(u) < 0.01 {
            u = Physics3D.b3Cross(normal, unitVec3())
        }
        u = Physics3D.b3Normalize(u)
        return (u, Physics3D.b3Cross(normal, u))
    }

    /// A triangle about `center` whose face normal is about `normal`, of
    /// about `size`: ordinary, thin, degenerate (collinear or with coincident
    /// vertices), wound the other way, or any three points.
    mutating func triangle(center: Physics3D.b3Vec3, normal: Physics3D.b3Vec3, size: Float, degenerate: Bool = true) -> [Physics3D.b3Vec3] {
        let (u, w) = tangents(normal)
        func at(_ angle: Float, _ radius: Float) -> Physics3D.b3Vec3 {
            Physics3D.b3Add(center, Physics3D.b3Add(Physics3D.b3MulSV(radius * cosf(angle), u), Physics3D.b3MulSV(radius * sinf(angle), w)))
        }
        let a0 = float(0 ... 6.2832)
        var angles = [a0, a0 + float(0.5 ... 2.5), 0]
        angles[2] = angles[1] + float(0.5 ... (6.2 - (angles[1] - a0)))
        var points = angles.map { at($0, size * float(0.3 ... 1.5)) }
        switch int(0 ... (degenerate ? 11 : 8)) {
        case 6:
            // Thin: a vertex near the opposite edge.
            points[2] = Physics3D.b3Add(Physics3D.b3Lerp(points[0], points[1], float(0 ... 1)), Physics3D.b3MulSV(size * float(1e-4 ... 0.02), w))
        case 7:
            points.reverse()
        case 8:
            points = [vec3(-size ... size), vec3(-size ... size), vec3(-size ... size)].map { Physics3D.b3Add(center, $0) }
        case 9:
            // Collinear
            points[2] = Physics3D.b3MulAdd(points[0], float(-0.5 ... 1.5), Physics3D.b3Sub(points[1], points[0]))
        case 10:
            // Coincident
            points[int(1 ... 2)] = points[0]
        case 11:
            points = [center, center, center]
        default:
            break
        }
        // Tilt the face normal a little.
        if int(0 ... 3) == 0 {
            points[int(0 ... 2)] = Physics3D.b3Add(points[int(0 ... 2)], vec3(-0.1 * size ... 0.1 * size))
        }
        return points
    }

    /// A point on or about the triangle's face, inside or past its edges.
    mutating func pointNear(_ triangle: [Physics3D.b3Vec3]) -> Physics3D.b3Vec3 {
        var a = float(-0.3 ... 1.3), b = float(-0.3 ... 1.3)
        if int(0 ... 2) > 0 {
            a = float(0 ... 1)
            b = float(0 ... (1 - a))
        }
        let ab = Physics3D.b3Sub(triangle[1], triangle[0]), ac = Physics3D.b3Sub(triangle[2], triangle[0])
        var p = Physics3D.b3Add(triangle[0], Physics3D.b3Add(Physics3D.b3MulSV(a, ab), Physics3D.b3MulSV(b, ac)))
        if int(0 ... 9) == 0 {
            p = triangle[int(0 ... 2)]
        }
        return p
    }

    /// The triangle's face normal, or a random unit vector if it has none.
    mutating func faceNormal(_ triangle: [Physics3D.b3Vec3]) -> Physics3D.b3Vec3 {
        let n = Physics3D.b3MakePlaneFromPoints(triangle[0], triangle[1], triangle[2]).normal
        return Physics3D.b3LengthSquared(n) > 0.5 ? n : unitVec3()
    }

    /// A simplex cache over a triangle and a capsule's two points.
    mutating func triangleSimplexCache() -> Physics3D.b3SimplexCache {
        var cache = Physics3D.b3SimplexCache()
        cache.count = UInt16(int(1 ... 3))
        cache.metric = float(-1 ... 1)
        for i in 0 ..< 4 {
            cache.indexA[i] = UInt8(int(0 ... 2))
            cache.indexB[i] = UInt8(int(0 ... 1))
        }
        return cache
    }

    /// A triangle placed against a hull, in the hull's frame: at the support
    /// point along a random direction, facing the hull, at a gap from deep
    /// to separated.
    mutating func triangleAgainst(_ hull: UnsafePointer<Physics3D.b3HullData>, degenerate: Bool = true) -> [Physics3D.b3Vec3] {
        let d = unitVec3()
        let points = Physics3D.b3GetHullPoints(hull)!
        let support = points[Int(Physics3D.b3FindHullSupportVertex(hull, d))]
        var center = support
        if bool() {
            // Toward a face center, an edge or a point on the face.
            let other = points[int(0 ... Int(hull.pointee.vertexCount) - 1)]
            center = Physics3D.b3Lerp(support, other, float(0 ... 0.3))
        }
        let gap: Float = int(0 ... 4) == 0 ? float(-0.6 ... 0.6) : float(-0.08 ... 0.12)
        center = Physics3D.b3MulAdd(center, gap, d)
        var normal = Physics3D.b3Neg(d)
        if int(0 ... 2) == 0 {
            normal = Physics3D.b3Normalize(Physics3D.b3Add(normal, vec3(-0.5 ... 0.5)))
            if Physics3D.b3LengthSquared(normal) < 0.5 {
                normal = Physics3D.b3Neg(d)
            }
        }
        let size: Float = [0.05, 0.3, 1, 3][int(0 ... 3)] * float(0.5 ... 1.5)
        return triangle(center: center, normal: normal, size: size, degenerate: degenerate)
    }

    /// A SAT cache to start from: empty, a manual feature, or back side.
    mutating func startingSATCache() -> Physics3D.b3SATCache {
        var cache = Physics3D.b3SATCache()
        switch int(0 ... 7) {
        case 0: cache.type = UInt8(Physics3D.b3_manualFaceAxisA.rawValue)
        case 1: cache.type = UInt8(Physics3D.b3_manualFaceAxisB.rawValue)
        case 2: cache.type = UInt8(Physics3D.b3_manualEdgePairAxis.rawValue)
        case 3:
            cache.type = UInt8(Physics3D.b3_backsideAxis.rawValue)
            cache.separation = float(-1 ... 0.2)
        default: break
        }
        cache.hit = UInt8(int(0 ... 1))
        return cache
    }
}

/// The triangle data Box3D builds for its hull queries.
func triangleData(_ t: [Physics3D.b3Vec3]) -> Physics3D.b3TriangleData {
    Physics3D.b3TriangleData(
        v1: t[0], v2: t[1], v3: t[2], e1: Physics3D.b3Sub(t[1], t[0]), e2: Physics3D.b3Sub(t[2], t[1]), e3: Physics3D.b3Sub(t[0], t[2]),
        plane: Physics3D.b3MakePlaneFromPoints(t[0], t[1], t[2])
    )
}

/// A cast output as Physics3D's, field by field.
func fromC(_ o: CBox3D.b3CastOutput) -> Physics3D.b3CastOutput {
    Physics3D.b3CastOutput(
        normal: reinterpret(o.normal), point: reinterpret(o.point), fraction: o.fraction, iterations: o.iterations,
        triangleIndex: o.triangleIndex, childIndex: o.childIndex, materialIndex: o.materialIndex, hit: o.hit
    )
}

/// Whether two cast outputs are the same, field for field.
func sameCast(_ a: Physics3D.b3CastOutput, _ b: Physics3D.b3CastOutput) -> Bool {
    sameWords(a.normal, b.normal) && sameWords(a.point, b.point) && same(a.fraction, b.fraction) && a.iterations == b.iterations
        && a.triangleIndex == b.triangleIndex && a.childIndex == b.childIndex && a.materialIndex == b.materialIndex && a.hit == b.hit
}

/// Runs `body` with the triangle as Box3D's points.
func withCTriangle<R>(_ t: [Physics3D.b3Vec3], _ body: (UnsafePointer<CBox3D.b3Vec3>) -> R) -> R {
    let c: [CBox3D.b3Vec3] = t.map { reinterpret($0) }
    return c.withUnsafeBufferPointer { body($0.baseAddress!) }
}
