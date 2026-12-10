//
//  Oracle+ConvexManifold.swift
//  Physics3DTests
//
//  Box3D's convex_manifold.c and convex_manifold_wide.inl as the oracle for
//  Physics3D's: local manifolds run side by side over point buffers filled
//  the same, a set of Box3D's hulls, and random poses that put two shapes
//  deep, touching, within the speculative distance or apart, face to face,
//  edge to edge or anyhow.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D

// MARK: Manifolds side by side

/// A local manifold for Physics3D and one for Box3D, each over its own buffer
/// of `capacity` points, both filled with the same values, so that a test sees
/// every field a collide function writes, or leaves.
final class ManifoldPair {

    let capacity: Int
    let ourPoints: UnsafeMutablePointer<Physics3D.b3LocalManifoldPoint>
    let theirPoints: UnsafeMutablePointer<CBox3D.b3LocalManifoldPoint>
    var ours: Physics3D.b3LocalManifold
    var theirs: CBox3D.b3LocalManifold

    init(capacity: Int, initialCount: Int32 = 0) {
        self.capacity = capacity
        let room = max(capacity, 1)
        ourPoints = .allocate(capacity: room)
        theirPoints = .allocate(capacity: room)
        for i in 0 ..< room {
            // A sentinel, so a point the function doesn't write stays as it was.
            let fill = Physics3D.b3LocalManifoldPoint(
                point: Physics3D.b3Vec3(x: 9, y: Float(i), z: -9), separation: 99,
                pair: Physics3D.b3FeaturePair(owner1: 0xAB, index1: 0xCD, owner2: 0xEF, index2: UInt8(i)),
                triangleIndex: 77, triangleFeature: 5, meshFlags: 3
            )
            ourPoints[i] = fill
            UnsafeMutableRawPointer(theirPoints + i).initializeMemory(as: UInt8.self, repeating: 0, count: MemoryLayout<CBox3D.b3LocalManifoldPoint>.stride)
            theirPoints[i] = bitcast(fill)
        }
        ours = Physics3D.b3LocalManifold(
            normal: Physics3D.b3Vec3(x: 7, y: 8, z: 9), triangleNormal: Physics3D.b3Vec3(x: 1, y: 2, z: 3), points: ourPoints,
            pointCount: initialCount, triangleIndex: 42, feature: Physics3D.b3_featureEdge2
        )
        theirs = CBox3D.b3LocalManifold(
            normal: CBox3D.b3Vec3(x: 7, y: 8, z: 9), triangleNormal: CBox3D.b3Vec3(x: 1, y: 2, z: 3), points: theirPoints,
            pointCount: initialCount, triangleIndex: 42, feature: CBox3D.b3TriangleFeature(rawValue: Physics3D.b3_featureEdge2.rawValue)
        )
    }

    deinit {
        ourPoints.deallocate()
        theirPoints.deallocate()
    }

    /// The points Physics3D's manifold holds.
    var points: [Physics3D.b3LocalManifoldPoint] {
        (0 ..< Int(max(0, min(ours.pointCount, Int32(capacity))))).map { ourPoints[$0] }
    }

    /// Whether the two manifolds are the same, field for field, with every
    /// point of the buffers, written or not. Describes the first difference.
    func difference() -> String? {
        if !sameWords(ours.normal, theirs.normal) {
            return "normal \(ours.normal), C's \(theirs.normal)"
        }
        if !sameWords(ours.triangleNormal, theirs.triangleNormal) {
            return "triangle normal"
        }
        if ours.pointCount != theirs.pointCount {
            return "point count \(ours.pointCount), C's \(theirs.pointCount)"
        }
        if ours.triangleIndex != theirs.triangleIndex || ours.feature.rawValue != theirs.feature.rawValue {
            return "triangle index or feature"
        }
        if UnsafeRawPointer(ours.points) != UnsafeRawPointer(ourPoints) || UnsafeRawPointer(theirs.points) != UnsafeRawPointer(theirPoints) {
            return "point buffer"
        }
        for i in 0 ..< max(capacity, 1) {
            let a = ourPoints[i]
            let b = theirPoints[i]
            if !sameWords(a.point, b.point) || !same(a.separation, b.separation) || bytes(a.pair) != bytes(b.pair)
                || a.triangleIndex != b.triangleIndex || a.triangleFeature != b.triangleFeature || a.meshFlags != b.meshFlags
            {
                return "point \(i) of \(ours.pointCount): \(a), C's \(b)"
            }
        }
        return nil
    }
}

/// Whether two SAT caches are the same.
func sameSATCache(_ a: Physics3D.b3SATCache, _ b: CBox3D.b3SATCache) -> Bool {
    same(a.separation, b.separation) && a.type == b.type && a.indexA == b.indexA && a.indexB == b.indexB && a.hit == b.hit
}

/// Whether two simplex caches are the same.
func sameSimplexCache(_ a: Physics3D.b3SimplexCache, _ b: CBox3D.b3SimplexCache) -> Bool {
    let c: Physics3D.b3SimplexCache = bitcast(b)
    return same(a.metric, c.metric) && a.count == c.count && bytes(a.indexA) == bytes(c.indexA) && bytes(a.indexB) == bytes(c.indexB)
}

// MARK: Hulls

/// Box3D's hulls, made by its C library and read by Physics3D through the
/// same bytes: boxes, flat boxes, cylinders, cones, rocks, the complex hull,
/// hulls of random points and nearly flat hulls.
final class HullSet {

    private(set) var hulls: [(hull: UnsafePointer<Physics3D.b3HullData>, name: String)] = []
    private var boxes: [UnsafeMutablePointer<CBox3D.b3BoxHull>] = []
    private var created: [UnsafeMutablePointer<CBox3D.b3HullData>] = []

    init(seed: UInt64) {
        var r = Random(seed: seed)
        for i in 0 ..< 8 {
            let box = UnsafeMutablePointer<CBox3D.b3BoxHull>.allocate(capacity: 1)
            if i < 2 {
                box.initialize(to: CBox3D.b3MakeCubeHull(r.float(0.1 ... 1.5)))
            } else if i < 4 {
                // A slab
                box.initialize(to: CBox3D.b3MakeBoxHull(r.float(0.5 ... 3), r.float(0.02 ... 0.1), r.float(0.5 ... 3)))
            } else {
                box.initialize(to: CBox3D.b3MakeBoxHull(r.float(0.05 ... 2), r.float(0.05 ... 2), r.float(0.05 ... 2)))
            }
            boxes.append(box)
            hulls.append((UnsafeRawPointer(box).assumingMemoryBound(to: Physics3D.b3HullData.self), "box \(i)"))
        }

        func add(_ hull: UnsafeMutablePointer<CBox3D.b3HullData>?, _ name: String) {
            if let hull {
                created.append(hull)
                hulls.append((UnsafeRawPointer(hull).assumingMemoryBound(to: Physics3D.b3HullData.self), name))
            }
        }

        for sides in [3, 5, 8, 16, 32] {
            add(CBox3D.b3CreateCylinder(r.float(0.2 ... 2), r.float(0.2 ... 1.5), r.float(-0.5 ... 0.5), Int32(sides)), "cylinder \(sides)")
            add(CBox3D.b3CreateCone(r.float(0.2 ... 2), r.float(0.2 ... 1.5), r.float(0 ... 1), Int32(sides)), "cone \(sides)")
        }
        for i in 0 ..< 3 {
            add(CBox3D.b3CreateRock(r.float(0.3 ... 2)), "rock \(i)")
        }
        add(CBox3D.b3CreateComplexHull(1.0), "complex")
        for i in 0 ..< 16 {
            let count = r.int(4 ... 64)
            let scale = Physics3D.b3Vec3(x: r.float(0.2 ... 2), y: r.float(0.2 ... 2), z: r.float(0.2 ... 2))
            let points = (0 ..< count).map { _ in
                let v = r.vec3(-1 ... 1)
                return reinterpret(Physics3D.b3Vec3(x: scale.x * v.x, y: scale.y * v.y, z: scale.z * v.z), as: CBox3D.b3Vec3.self)
            }
            add(CBox3D.b3CreateHull(points, Int32(count), Int32(r.int(4 ... 64))), "points \(i)")
        }
        for i in 0 ..< 3 {
            // Nearly flat
            let count = r.int(6 ... 24)
            let points = (0 ..< count).map { _ in
                reinterpret(Physics3D.b3Vec3(x: r.float(-1 ... 1), y: r.float(-0.03 ... 0.03), z: r.float(-1 ... 1)), as: CBox3D.b3Vec3.self)
            }
            add(CBox3D.b3CreateHull(points, Int32(count), 32), "flat \(i)")
        }
    }

    deinit {
        for box in boxes {
            box.deallocate()
        }
        for hull in created {
            CBox3D.b3DestroyHull(hull)
        }
    }
}

/// The furthest a hull reaches along a direction, in its own frame.
func hullSupport(_ hull: UnsafePointer<Physics3D.b3HullData>, _ d: Physics3D.b3Vec3) -> Float {
    let points = Physics3D.b3GetHullPoints(hull)!
    var best = -Float.greatestFiniteMagnitude
    for i in 0 ..< Int(hull.pointee.vertexCount) {
        best = max(best, Physics3D.b3Dot(points[i], d))
    }
    return best
}

/// A capsule's reach along a direction, in its frame.
func capsuleSupport(_ capsule: Physics3D.b3Capsule, _ d: Physics3D.b3Vec3) -> Float {
    max(Physics3D.b3Dot(capsule.center1, d), Physics3D.b3Dot(capsule.center2, d)) + capsule.radius
}

func sphereSupport(_ sphere: Physics3D.b3Sphere, _ d: Physics3D.b3Vec3) -> Float {
    Physics3D.b3Dot(sphere.center, d) + sphere.radius
}

/// A shape as GJK sees it: points and a radius.
struct Proxy {
    var points: [Physics3D.b3Vec3]
    var radius: Float

    init(_ sphere: Physics3D.b3Sphere) {
        points = [sphere.center]
        radius = sphere.radius
    }

    init(_ capsule: Physics3D.b3Capsule) {
        points = [capsule.center1, capsule.center2]
        radius = capsule.radius
    }

    init(_ hull: UnsafePointer<Physics3D.b3HullData>) {
        let p = Physics3D.b3GetHullPoints(hull)!
        points = (0 ..< Int(hull.pointee.vertexCount)).map { p[$0] }
        radius = 0
    }
}

/// The distance between two shapes, B posed in A's frame, and the normal from A to B.
func shapeDistance(_ a: Proxy, _ b: Proxy, _ xf: Physics3D.b3Transform) -> (Float, Physics3D.b3Vec3) {
    a.points.withUnsafeBufferPointer { pa in
        b.points.withUnsafeBufferPointer { pb in
            let input = Physics3D.b3DistanceInput(
                proxyA: Physics3D.b3ShapeProxy(points: pa.baseAddress, count: Int32(pa.count), radius: 0),
                proxyB: Physics3D.b3ShapeProxy(points: pb.baseAddress, count: Int32(pb.count), radius: 0),
                transform: xf, useRadii: false
            )
            var cache = Physics3D.b3SimplexCache()
            let output = Physics3D.b3ShapeDistance(input, &cache, nil, 0)
            return (output.distance - a.radius - b.radius, output.normal)
        }
    }
}

/// Moves B so that the shapes are `gap` apart, when `gap` isn't an overlap
/// and they don't overlap: support planes along one direction put curved
/// shapes further apart than that.
func settle(_ xf: Physics3D.b3Transform, _ gap: Float, _ a: Proxy, _ b: Proxy) -> Physics3D.b3Transform {
    var xf = xf
    if gap < 0 {
        return xf
    }
    for _ in 0 ..< 3 {
        let (distance, normal) = shapeDistance(a, b, xf)
        if distance + a.radius + b.radius <= 0 || !(distance > gap) {
            break
        }
        xf.p = Physics3D.b3MulAdd(xf.p, gap - distance, normal)
    }
    return xf
}

extension Random {

    /// A gap between two shapes: deep, shallow, touching, within the
    /// speculative distance, just past it, or apart.
    mutating func gap(depth: Float) -> Float {
        let speculative = Physics3D.B3_SPECULATIVE_DISTANCE
        switch int(0 ... 9) {
        case 0: return -float(0.1 ... 0.6) * depth
        case 1, 2: return -float(0 ... 0.05)
        case 3: return 0
        case 4, 5, 6: return float(0 ... speculative)
        case 7: return speculative * float(0.9 ... 1.2)
        case 8: return float(0.03 ... 0.5)
        default: return float(0.5 ... 3)
        }
    }

    /// A sphere.
    mutating func manifoldSphere() -> Physics3D.b3Sphere {
        Physics3D.b3Sphere(center: bool() ? Physics3D.b3Vec3() : vec3(-0.5 ... 0.5), radius: float(0.02 ... 1.2))
    }

    /// A capsule, now and then shorter than Box3D's minimum.
    mutating func manifoldCapsule() -> Physics3D.b3Capsule {
        let center = vec3(-0.5 ... 0.5)
        let axis = unitVec3()
        let half: Float = int(0 ... 9) == 0 ? float(0 ... 0.003) : float(0.05 ... 1.5)
        return Physics3D.b3Capsule(
            center1: Physics3D.b3MulSub(center, half, axis), center2: Physics3D.b3MulAdd(center, half, axis), radius: float(0.02 ... 0.8)
        )
    }

    /// A rotation, now and then about one axis by a multiple of a quarter
    /// turn, so that edges and faces line up.
    mutating func rotation() -> Physics3D.b3Quat {
        if int(0 ... 3) == 0 {
            let axes = [Physics3D.b3Vec3(x: 1, y: 0, z: 0), Physics3D.b3Vec3(x: 0, y: 1, z: 0), Physics3D.b3Vec3(x: 0, y: 0, z: 1)]
            return Physics3D.b3MakeQuatFromAxisAngle(axes[int(0 ... 2)], Float(int(0 ... 3)) * 0.5 * Physics3D.B3_PI)
        }
        return quat()
    }

    /// A small change of pose, as a body moves in a time step.
    mutating func nudge(_ xf: Physics3D.b3Transform, _ size: Float) -> Physics3D.b3Transform {
        let q = Physics3D.b3MulQuat(Physics3D.b3MakeQuatFromAxisAngle(unitVec3(), float(-size ... size)), xf.q)
        return Physics3D.b3Transform(p: Physics3D.b3Add(xf.p, vec3(-size ... size)), q: Physics3D.b3NormalizeQuat(q))
    }

    /// A pose of B in A's frame with B's rotation `q`, apart from A along `d`
    /// by `gap` as the support functions measure it, and slid sideways a little.
    mutating func pose(
        _ d: Physics3D.b3Vec3, _ q: Physics3D.b3Quat, _ gap: Float, _ supportA: (Physics3D.b3Vec3) -> Float,
        _ supportB: (Physics3D.b3Vec3) -> Float
    ) -> Physics3D.b3Transform {
        let reachA = supportA(d)
        let reachB = supportB(Physics3D.b3InvRotateVector(q, Physics3D.b3Neg(d)))
        var p = Physics3D.b3MulSV(reachA + reachB + gap, d)
        if bool() {
            let side = Physics3D.b3Cross(d, unitVec3())
            p = Physics3D.b3MulAdd(p, float(-0.3 ... 0.3), side)
        }
        return Physics3D.b3Transform(p: p, q: q)
    }

    /// A pose of hull B against hull A: face to face, edge to edge, or along
    /// any direction.
    mutating func hullPose(_ hullA: UnsafePointer<Physics3D.b3HullData>, _ hullB: UnsafePointer<Physics3D.b3HullData>) -> Physics3D.b3Transform {
        let planesA = Physics3D.b3GetHullPlanes(hullA)!
        let planesB = Physics3D.b3GetHullPlanes(hullB)!
        let edgesA = Physics3D.b3GetHullEdges(hullA)!
        let edgesB = Physics3D.b3GetHullEdges(hullB)!
        let depth = min(hullA.pointee.innerRadius, hullB.pointee.innerRadius) + 0.05

        let d: Physics3D.b3Vec3
        let q: Physics3D.b3Quat
        switch int(0 ... 3) {
        case 0:
            // Face to face: a face of B turned against a face of A, twisted about it.
            d = planesA[int(0 ... Int(hullA.pointee.faceCount) - 1)].normal
            let nB = planesB[int(0 ... Int(hullB.pointee.faceCount) - 1)].normal
            let turn = Physics3D.b3ComputeQuatBetweenUnitVectors(nB, Physics3D.b3Neg(d))
            let twist = bool() ? Float(int(0 ... 7)) * 0.25 * Physics3D.B3_PI : float(-3.2 ... 3.2)
            q = Physics3D.b3NormalizeQuat(Physics3D.b3MulQuat(Physics3D.b3MakeQuatFromAxisAngle(d, twist), turn))
        case 1:
            // Edge to edge: B's edge normal turned against A's, twisted about it.
            let ea = edgesA[2 * int(0 ... Int(hullA.pointee.edgeCount) / 2 - 1)]
            let ta = edgesA[Int(ea.twin)]
            d = Physics3D.b3Normalize(Physics3D.b3Add(planesA[Int(ea.face)].normal, planesA[Int(ta.face)].normal))
            let eb = edgesB[2 * int(0 ... Int(hullB.pointee.edgeCount) / 2 - 1)]
            let tb = edgesB[Int(eb.twin)]
            let nB = Physics3D.b3Normalize(Physics3D.b3Add(planesB[Int(eb.face)].normal, planesB[Int(tb.face)].normal))
            let turn = Physics3D.b3ComputeQuatBetweenUnitVectors(nB, Physics3D.b3Neg(d))
            let twist = bool() ? Float(int(0 ... 3)) * 0.5 * Physics3D.B3_PI : float(-3.2 ... 3.2)
            q = Physics3D.b3NormalizeQuat(Physics3D.b3MulQuat(Physics3D.b3MakeQuatFromAxisAngle(d, twist), turn))
        default:
            d = unitVec3()
            q = rotation()
        }
        let g = gap(depth: depth)
        let xf = pose(d, q, g, { hullSupport(hullA, $0) }, { hullSupport(hullB, $0) })
        return int(0 ... 2) == 0 ? xf : settle(xf, g, Proxy(hullA), Proxy(hullB))
    }
}

// MARK: Box3D's functions

extension C {

    static func b3CollideSpheres(_ m: ManifoldPair, _ capacity: Int32, _ a: Physics3D.b3Sphere, _ b: Physics3D.b3Sphere, _ xf: Physics3D.b3Transform) {
        var ca: CBox3D.b3Sphere = reinterpret(a)
        var cb: CBox3D.b3Sphere = reinterpret(b)
        CBox3D.b3CollideSpheres(&m.theirs, capacity, &ca, &cb, reinterpret(xf))
    }

    static func b3CollideCapsuleAndSphere(_ m: ManifoldPair, _ capacity: Int32, _ a: Physics3D.b3Capsule, _ b: Physics3D.b3Sphere, _ xf: Physics3D.b3Transform) {
        var ca: CBox3D.b3Capsule = reinterpret(a)
        var cb: CBox3D.b3Sphere = reinterpret(b)
        CBox3D.b3CollideCapsuleAndSphere(&m.theirs, capacity, &ca, &cb, reinterpret(xf))
    }

    static func b3CollideCapsules(_ m: ManifoldPair, _ capacity: Int32, _ a: Physics3D.b3Capsule, _ b: Physics3D.b3Capsule, _ xf: Physics3D.b3Transform) {
        var ca: CBox3D.b3Capsule = reinterpret(a)
        var cb: CBox3D.b3Capsule = reinterpret(b)
        CBox3D.b3CollideCapsules(&m.theirs, capacity, &ca, &cb, reinterpret(xf))
    }

    static func b3CollideHullAndSphere(
        _ m: ManifoldPair, _ capacity: Int32, _ hull: UnsafePointer<Physics3D.b3HullData>, _ b: Physics3D.b3Sphere, _ xf: Physics3D.b3Transform,
        _ cache: inout CBox3D.b3SimplexCache
    ) {
        var cb: CBox3D.b3Sphere = reinterpret(b)
        CBox3D.b3CollideHullAndSphere(&m.theirs, capacity, asC(hull), &cb, reinterpret(xf), &cache)
    }

    static func b3CollideHullAndCapsule(
        _ m: ManifoldPair, _ capacity: Int32, _ hull: UnsafePointer<Physics3D.b3HullData>, _ b: Physics3D.b3Capsule, _ xf: Physics3D.b3Transform,
        _ cache: inout CBox3D.b3SimplexCache
    ) {
        var cb: CBox3D.b3Capsule = reinterpret(b)
        CBox3D.b3CollideHullAndCapsule(&m.theirs, capacity, asC(hull), &cb, reinterpret(xf), &cache)
    }

    static func b3CollideHullsAtWidth(
        _ m: ManifoldPair, _ capacity: Int32, _ hullA: UnsafePointer<Physics3D.b3HullData>, _ hullB: UnsafePointer<Physics3D.b3HullData>,
        _ xf: Physics3D.b3Transform, _ cache: inout CBox3D.b3SATCache, _ simdWidth: Int32
    ) {
        CBox3DInternal.b3CollideHullsAtWidth(&m.theirs, capacity, asC(hullA), asC(hullB), reinterpret(xf), &cache, simdWidth)
    }

    static func b3CollideHulls(
        _ m: ManifoldPair, _ capacity: Int32, _ hullA: UnsafePointer<Physics3D.b3HullData>, _ hullB: UnsafePointer<Physics3D.b3HullData>,
        _ xf: Physics3D.b3Transform, _ cache: inout CBox3D.b3SATCache
    ) {
        CBox3D.b3CollideHulls(&m.theirs, capacity, asC(hullA), asC(hullB), reinterpret(xf), &cache)
    }
}
