//
//  ShapeTests.swift
//  Physics3DTests
//
//  Box3D's shape.c functions on a b3Shape against Physics3D's, for every
//  shape type: capsules, spheres, hulls, meshes (scaled and reflected),
//  height fields and compounds. Bounds, fat and swept bounds, centroids,
//  areas, mass, extents, ray and shape casts, overlaps, mover planes,
//  proxies, and the time of impact of a convex shape against a convex
//  shape, a mesh or a height field, bit for bit.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

private typealias b3Vec3 = Physics3D.b3Vec3
private typealias Tally = DistanceTests.Tally

@Suite struct ShapeTests {

    // MARK: Inputs

    /// A shape's common fields: density, sensor index and material count.
    private static func base(_ r: inout Random, _ type: Physics3D.b3ShapeType) -> Physics3D.b3Shape {
        var shape = Physics3D.b3Shape()
        shape.type = type
        shape.id = Int32(r.int(0 ... 100))
        shape.density = r.float(0.1 ... 10)
        shape.sensorIndex = r.bool() ? Physics3D.B3_NULL_INDEX : Int32(r.int(0 ... 4))
        shape.materialCount = Int32(r.int(1 ... 4))
        shape.material = r.material()
        shape.filter = Physics3D.b3DefaultFilter()
        return shape
    }

    /// A convex shape, a capsule, sphere or one of the fixture's hulls, as Physics3D's and Box3D's.
    static func convexShape(_ r: inout Random, _ fixture: CompoundFixture) -> (Physics3D.b3Shape, CBox3DInternal.b3x_Shape) {
        switch r.int(0 ... 2) {
        case 0:
            var shape = base(&r, Physics3D.b3_capsuleShape)
            shape.capsule = r.capsule()
            return (shape, cShape(shape, nil))
        case 1:
            var shape = base(&r, Physics3D.b3_sphereShape)
            shape.sphere = r.sphere()
            return (shape, cShape(shape, nil))
        default:
            let index = r.int(0 ... fixture.swiftHulls.count - 1)
            var shape = base(&r, Physics3D.b3_hullShape)
            shape.hull = UnsafePointer(fixture.swiftHulls[index])
            return (shape, cShape(shape, fixture.cHulls[index]))
        }
    }

    /// A sweep near `point`: still, or moving and turning.
    static func sweep(_ r: inout Random, near point: Physics3D.b3Vec3, moving: Bool) -> Physics3D.b3Sweep {
        let q1 = r.quat()
        let c1 = b3Add(point, r.vec3(-0.5 ... 0.5))
        let localCenter = r.int(0 ... 2) == 0 ? b3Vec3_zero : r.vec3(-0.5 ... 0.5)
        if moving == false {
            return Physics3D.b3Sweep(localCenter: localCenter, c1: c1, c2: c1, q1: q1, q2: q1)
        }
        let q2 = r.int(0 ... 2) == 0 ? q1 : r.quat()
        return Physics3D.b3Sweep(localCenter: localCenter, c1: c1, c2: b3Add(c1, r.vec3(-4 ... 4)), q1: q1, q2: q2)
    }

    /// The height fields of a test, by both libraries.
    final class HeightFields {
        var ours: [UnsafeMutablePointer<Physics3D.b3HeightFieldData>] = []
        var theirs: [UnsafeMutablePointer<CBox3D.b3HeightFieldData>] = []

        init(_ r: inout Random) {
            for i in 0 ..< 6 {
                let rows = Int32(r.int(2 ... 16))
                let columns = Int32(r.int(2 ... 16))
                let scale = b3Vec3(x: r.float(0.3 ... 2), y: r.float(0.2 ... 2), z: r.float(0.3 ... 2))
                let holes = r.int(0 ... 3) == 0
                if i % 2 == 0 {
                    ours.append(Physics3D.b3CreateGrid(rows, columns, scale, holes)!)
                    theirs.append(C.b3CreateGrid(rows, columns, scale, holes)!)
                } else {
                    let f1 = r.float(0 ... 0.5)
                    let f2 = r.float(0 ... 0.5)
                    ours.append(Physics3D.b3CreateWave(rows, columns, scale, f1, f2, holes)!)
                    theirs.append(C.b3CreateWave(rows, columns, scale, f1, f2, holes)!)
                }
            }
        }

        deinit {
            ours.forEach { Physics3D.b3DestroyHeightField($0) }
            theirs.forEach { CBox3D.b3DestroyHeightField($0) }
        }
    }

    /// A shape of the type, as Physics3D's and Box3D's.
    private static func shape(
        _ r: inout Random, _ type: Physics3D.b3ShapeType, _ fixture: CompoundFixture, _ heightFields: HeightFields
    ) -> (Physics3D.b3Shape, CBox3DInternal.b3x_Shape) {
        var shape = base(&r, type)
        switch type {
        case Physics3D.b3_capsuleShape:
            shape.capsule = r.capsule()
            return (shape, cShape(shape, nil))
        case Physics3D.b3_sphereShape:
            shape.sphere = r.sphere()
            return (shape, cShape(shape, nil))
        case Physics3D.b3_hullShape:
            let index = r.int(0 ... fixture.swiftHulls.count - 1)
            shape.hull = UnsafePointer(fixture.swiftHulls[index])
            return (shape, cShape(shape, fixture.cHulls[index]))
        case Physics3D.b3_meshShape:
            let index = r.int(0 ... fixture.swiftMeshes.count - 1)
            var scale = r.vec3(0.3 ... 2.5)
            if r.bool() {
                scale.y = -scale.y
            }
            shape.mesh = Physics3D.b3Mesh(data: UnsafePointer(fixture.swiftMeshes[index]), scale: scale)
            return (shape, cShape(shape, fixture.cMeshes[index]))
        case Physics3D.b3_heightShape:
            let index = r.int(0 ... heightFields.ours.count - 1)
            shape.heightField = UnsafePointer(heightFields.ours[index])
            return (shape, cShape(shape, heightFields.theirs[index]))
        default:
            shape.compound = UnsafePointer(fixture.ours!)
            return (shape, cShape(shape, fixture.theirs!))
        }
    }

    private static let types = [
        Physics3D.b3_capsuleShape, Physics3D.b3_sphereShape, Physics3D.b3_hullShape, Physics3D.b3_meshShape, Physics3D.b3_heightShape,
        Physics3D.b3_compoundShape,
    ]

    // MARK: Functions

    @Test(arguments: 0 ..< 4)
    func shapeFunctionsAreBox3Ds(batch: Int) {
        var r = Random(seed: 9600 + UInt64(batch))
        let heightFields = HeightFields(&r)
        var tallies: [String: Tally] = [:]
        func check(_ name: String, _ ok: Bool, _ message: @autoclosure () -> String) {
            tallies[name, default: Tally()].check(ok, message())
        }
        var hits = 0

        CompoundTests.forEachFixture(seed: 9700 + UInt64(batch), count: 25) { fixture, r, index in
            for type in Self.types {
                for k in 0 ..< 8 {
                    let (shape, c) = Self.shape(&r, type, fixture, heightFields)
                    let label = "case \(index) type \(type.rawValue) #\(k)"
                    withUnsafePointer(to: c) { cp in
                        let transform = r.shapeTransform()
                        let bounds = Physics3D.b3ComputeShapeAABB(shape, Physics3D.b3Transform_identity)

                        check("b3ComputeShapeAABB", sameWords(Physics3D.b3ComputeShapeAABB(shape, transform), CBox3DInternal.b3x_ComputeShapeAABB(cp, bitcast(transform))), label)
                        let extra = r.float(0 ... 0.5)
                        check(
                            "b3ComputeFatShapeAABB",
                            sameWords(Physics3D.b3ComputeFatShapeAABB(shape, transform, extra), CBox3DInternal.b3x_ComputeFatShapeAABB(cp, bitcast(transform), extra)),
                            label
                        )
                        check("b3GetShapeCentroid", sameWords(Physics3D.b3GetShapeCentroid(shape), CBox3DInternal.b3x_GetShapeCentroid(cp)), label)
                        check("b3GetShapeArea", same(Physics3D.b3GetShapeArea(shape), CBox3DInternal.b3x_GetShapeArea(cp)), label)
                        let normal = r.unitVec3()
                        check(
                            "b3GetShapeProjectedArea",
                            same(Physics3D.b3GetShapeProjectedArea(shape, normal), CBox3DInternal.b3x_GetShapeProjectedArea(cp, bitcast(normal))), label
                        )
                        check("b3ComputeShapeMass", sameWords(Physics3D.b3ComputeShapeMass(shape), CBox3DInternal.b3x_ComputeShapeMass(cp)), label)
                        let center = r.int(0 ... 3) == 0 ? b3Vec3_zero : r.vec3(-2 ... 2)
                        check(
                            "b3ComputeShapeExtent",
                            sameWords(Physics3D.b3ComputeShapeExtent(shape, center), CBox3DInternal.b3x_ComputeShapeExtent(cp, bitcast(center))), label
                        )
                        check(
                            "b3ComputeShapeMinExtent",
                            same(Physics3D.b3ComputeShapeMinExtent(shape, center), CBox3DInternal.b3x_ComputeShapeMinExtent(cp, bitcast(center))), label
                        )

                        // Ray cast, in the shape's frame then moved by the transform.
                        let worldBounds = Physics3D.b3AABB_Transform(transform, bounds)
                        let target = b3Lerp(worldBounds.lowerBound, worldBounds.upperBound, r.float(0 ... 1))
                        var ray = r.ray(targets: [target, Physics3D.b3AABB_Center(worldBounds)], radius: r.float(0.05 ... 1), axis: r.unitVec3())
                        if k % 3 == 0 {
                            ray.origin = b3Add(target, r.vec3(-4 ... 4))
                            ray.translation = b3MulSV(r.float(1 ... 2), b3Sub(target, ray.origin))
                        }
                        let rayOutput = Physics3D.b3RayCastShape(shape, transform, ray)
                        hits += rayOutput.hit ? 1 : 0
                        let cRay = withCPointer(ray, CBox3D.b3RayCastInput.self) { CBox3DInternal.b3x_RayCastShape(cp, bitcast(transform), $0) }
                        check("b3RayCastShape", sameCast(rayOutput, fromC(cRay)), "\(label): \(rayOutput) vs \(fromC(cRay))")

                        // Shape cast
                        let count = r.int(1 ... 8)
                        let start = b3Add(target, r.vec3(-3 ... 3))
                        let points = (0 ..< count).map { _ in b3Add(start, r.vec3(-0.4 ... 0.4)) }
                        let radius = r.int(0 ... 2) == 0 ? 0 : r.float(0.01 ... 0.4)
                        var castInput = Physics3D.b3ShapeCastInput()
                        castInput.translation = b3MulSV(r.float(0.5 ... 2), b3Sub(target, start))
                        castInput.maxFraction = r.maxFraction()
                        castInput.canEncroach = r.bool()
                        points.withUnsafeBufferPointer { p in
                            castInput.proxy = Physics3D.b3ShapeProxy(points: p.baseAddress, count: Int32(count), radius: radius)
                            let a = Physics3D.b3ShapeCastShape(shape, transform, castInput)
                            let b = withCPointer(castInput, CBox3D.b3ShapeCastInput.self) { CBox3DInternal.b3x_ShapeCastShape(cp, bitcast(transform), $0) }
                            check("b3ShapeCastShape", sameCast(a, fromC(b)), "\(label): \(a) vs \(fromC(b))")

                            // Overlap, at the start or near the target
                            var proxy = castInput.proxy
                            let overlapPoints = points.map { b3Add(b3Sub($0, start), r.bool() ? start : target) }
                            overlapPoints.withUnsafeBufferPointer { q in
                                proxy.points = q.baseAddress
                                let a = Physics3D.b3OverlapShape(shape, transform, proxy)
                                let b = withCPointer(proxy, CBox3D.b3ShapeProxy.self) { CBox3DInternal.b3x_OverlapShape(cp, bitcast(transform), $0) }
                                check("b3OverlapShape", a == b, label)
                            }
                        }

                        // Mover
                        let mover = r.mover(near: target, reach: 1.5)
                        let capacity = Int32(r.int(0 ... 12))
                        var planes = [Physics3D.b3PlaneResult](repeating: Physics3D.b3PlaneResult(), count: Int(capacity) + 64)
                        var cPlanes = [CBox3D.b3PlaneResult](repeating: CBox3D.b3PlaneResult(), count: Int(capacity) + 64)
                        let planeCount = Physics3D.b3CollideMover(&planes, capacity, shape, transform, mover)
                        let cPlaneCount = withCPointer(mover, CBox3D.b3Capsule.self) {
                            CBox3DInternal.b3x_CollideMover(&cPlanes, capacity, cp, bitcast(transform), $0)
                        }
                        check(
                            "b3CollideMover",
                            planeCount == cPlaneCount && zip(planes.prefix(Int(planeCount)), cPlanes.prefix(Int(planeCount))).allSatisfy { sameWords($0, $1) },
                            "\(label): \(planeCount) vs \(cPlaneCount)"
                        )

                        // Convex only: proxies and swept bounds
                        if type == Physics3D.b3_capsuleShape || type == Physics3D.b3_sphereShape || type == Physics3D.b3_hullShape {
                            withUnsafePointer(to: shape) { sp in
                                let a = Physics3D.b3MakeShapeProxy(sp)
                                let b = CBox3DInternal.b3x_MakeShapeProxy(cp)
                                var ok = a.count == b.count && same(a.radius, b.radius)
                                if ok {
                                    ok = (0 ..< Int(a.count)).allSatisfy { bytes(a.points![$0]) == bytes(b.points![$0]) }
                                }
                                if type == Physics3D.b3_hullShape {
                                    ok = ok && blobOffset(UnsafeRawPointer(a.points), UnsafeRawPointer(shape.hull!)) == blobOffset(UnsafeRawPointer(b.points), UnsafeRawPointer(c.hull!))
                                } else {
                                    ok = ok && blobOffset(UnsafeRawPointer(a.points), UnsafeRawPointer(sp)) == blobOffset(UnsafeRawPointer(b.points), UnsafeRawPointer(cp))
                                }
                                check("b3MakeShapeProxy", ok, label)
                            }
                            let sweep = Self.sweep(&r, near: r.vec3(-3 ... 3), moving: true)
                            let time = r.int(0 ... 3) == 0 ? 1 : r.float(0 ... 1)
                            let a = Physics3D.b3ComputeSweptShapeAABB(shape, sweep, time)
                            let b = withCPointer(sweep, CBox3D.b3Sweep.self) { CBox3DInternal.b3x_ComputeSweptShapeAABB(cp, $0, time) }
                            check("b3ComputeSweptShapeAABB", sameWords(a, b), label)
                        }
                    }
                }
            }
        }

        for name in [
            "b3ComputeShapeAABB", "b3ComputeFatShapeAABB", "b3GetShapeCentroid", "b3GetShapeArea", "b3GetShapeProjectedArea", "b3ComputeShapeMass",
            "b3ComputeShapeExtent", "b3ComputeShapeMinExtent", "b3RayCastShape", "b3ShapeCastShape", "b3OverlapShape", "b3CollideMover",
        ] {
            (tallies[name] ?? Tally()).expectAllMatched(name, atLeast: 1_000)
        }
        (tallies["b3MakeShapeProxy"] ?? Tally()).expectAllMatched("b3MakeShapeProxy", atLeast: 500)
        (tallies["b3ComputeSweptShapeAABB"] ?? Tally()).expectAllMatched("b3ComputeSweptShapeAABB", atLeast: 500)
        #expect(hits > 100, "only \(hits) ray hits")
    }

    // MARK: Time of impact

    @Test(arguments: 0 ..< 4)
    func timeOfImpactIsBox3Ds(batch: Int) {
        var r = Random(seed: 9800 + UInt64(batch))
        let heightFields = HeightFields(&r)
        var tallies: [UInt32: Tally] = [:]
        var hits: [UInt32: Int] = [:]
        var fallbacks = 0

        CompoundTests.forEachFixture(seed: 9900 + UInt64(batch), count: 25) { fixture, r, index in
            for type in [Physics3D.b3_capsuleShape, Physics3D.b3_sphereShape, Physics3D.b3_hullShape, Physics3D.b3_meshShape, Physics3D.b3_heightShape, Physics3D.b3_compoundShape] {
                for k in 0 ..< 25 {
                    let (shapeA, cA) = Self.shape(&r, type, fixture, heightFields)
                    let (shapeB, cB) = Self.convexShape(&r, fixture)
                    let bounds = Physics3D.b3ComputeShapeAABB(shapeA, Physics3D.b3Transform_identity)
                    let sweepA = Self.sweep(&r, near: r.vec3(-1 ... 1), moving: r.int(0 ... 3) == 0)
                    let xfA = Physics3D.b3Transform(p: b3Sub(sweepA.c1, b3RotateVector(sweepA.q1, sweepA.localCenter)), q: sweepA.q1)
                    let target = b3TransformPoint(xfA, b3Lerp(bounds.lowerBound, bounds.upperBound, r.float(0 ... 1)))
                    var sweepB = Self.sweep(&r, near: target, moving: true)
                    sweepB.c1 = b3Add(target, b3MulSV(r.float(1 ... 5), r.unitVec3()))
                    sweepB.c2 = b3Add(target, b3MulSV(r.float(0 ... 1.5), b3Sub(target, sweepB.c1)))
                    let maxFraction = r.int(0 ... 3) == 0 ? r.float(0 ... 1) : 1
                    let a = withUnsafePointer(to: shapeA) { pa in
                        withUnsafePointer(to: shapeB) { pb in
                            Physics3D.b3ShapeTimeOfImpact(pa, pb, sweepA, sweepB, maxFraction)
                        }
                    }
                    let b = C.b3ShapeTimeOfImpact(cA, cB, sweepA, sweepB, maxFraction)
                    if a.fraction > 0 && a.fraction < maxFraction {
                        hits[type.rawValue, default: 0] += 1
                    }
                    fallbacks += a.usedFallback ? 1 : 0
                    tallies[type.rawValue, default: Tally()].check(sameWords(a, b), "case \(index) #\(k): \(a) vs \(b)")
                }
            }
        }

        for type in Self.types {
            (tallies[type.rawValue] ?? Tally()).expectAllMatched("b3ShapeTimeOfImpact, A of type \(type.rawValue)", atLeast: 500)
            #expect(hits[type.rawValue, default: 0] > 20, "type \(type.rawValue): only \(hits[type.rawValue, default: 0]) hits")
        }
        #expect(fallbacks > 0, "no fallback")
    }
}
