//
//  WorldTests+Integration.swift
//  Physics3DTests
//
//  physics_world.c's functions that need bodies and shapes, against
//  Box3D's: the same seeded scene of spheres, capsules and hulls on
//  static, kinematic and dynamic bodies in a world of each, then the world
//  state, bounds and counters, id validation after destroying, every query
//  (overlaps, ray casts, shape casts, the mover's cast and collision, their
//  static-tree versions) with each callback's every call compared bit for
//  bit with the traversal counters, the explosion, and the static tree
//  rebuild.
//
//  These need bodies, shapes and the broad-phase, which other files of
//  phase 3 port: they run once those are merged.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

// MARK: Scenes

/// A world in Physics3D and the same in Box3D, with the same random bodies
/// and shapes.
private final class Scene {

    let world: Physics3D.b3WorldId
    let cWorld: CBox3D.b3WorldId
    var bodies: [(Physics3D.b3BodyId, CBox3D.b3BodyId)] = []
    var shapes: [(Physics3D.b3ShapeId, CBox3D.b3ShapeId)] = []
    /// The middle of the scene.
    let center: Physics3D.b3Vec3
    private var hulls: [(UnsafeMutablePointer<Physics3D.b3HullData>, UnsafeMutablePointer<CBox3D.b3HullData>)] = []

    init(seed: UInt64, center: Physics3D.b3Vec3 = Physics3D.b3Vec3(x: 0, y: 0, z: 0), bodyCount: Int = 40) {
        var r = Random(seed: seed)
        self.center = center

        let settings = WorldSettings.defaults
        world = Physics3D.b3CreateWorld(settings.def)
        var cDef = settings.cDef
        cWorld = CBox3D.b3CreateWorld(&cDef)

        // A few shared random hulls: the database keeps one of each.
        for _ in 0 ..< 3 {
            let points = (0 ..< r.int(6 ... 20)).map { _ in r.vec3(-1 ... 1) }
            let ours = points.withUnsafeBufferPointer { Physics3D.b3CreateHull($0.baseAddress!, Int32(points.count), 32)! }
            let theirs = C.b3CreateHull(points, 32)!
            hulls.append((ours, theirs))
        }

        for _ in 0 ..< bodyCount {
            var bodyDef = Physics3D.b3DefaultBodyDef()
            switch r.int(0 ... 3) {
            case 0: bodyDef.type = Physics3D.b3_staticBody
            case 1: bodyDef.type = Physics3D.b3_kinematicBody
            default: bodyDef.type = Physics3D.b3_dynamicBody
            }
            bodyDef.position = b3Add(center, r.vec3(-20 ... 20))
            bodyDef.rotation = r.quat()
            if bodyDef.type != Physics3D.b3_staticBody {
                bodyDef.linearVelocity = r.vec3(-2 ... 2)
                bodyDef.angularVelocity = r.vec3(-1 ... 1)
            }

            let body = Physics3D.b3CreateBody(world, bodyDef)
            var cBodyDef: CBox3D.b3BodyDef = reinterpret(bodyDef)
            let cBody = CBox3D.b3CreateBody(cWorld, &cBodyDef)
            bodies.append((body, cBody))

            for _ in 0 ..< r.int(1 ... 3) {
                var shapeDef = Physics3D.b3DefaultShapeDef()
                shapeDef.density = r.float(0.5 ... 3)
                shapeDef.explosionScale = r.int(0 ... 4) == 0 ? 0 : r.float(0.2 ... 2)
                shapeDef.baseMaterial.userMaterialId = r.next()
                shapeDef.filter.categoryBits = 1 << UInt64(r.int(0 ... 3))
                var cShapeDef: CBox3D.b3ShapeDef = reinterpret(shapeDef)

                let shape: Physics3D.b3ShapeId
                let cShape: CBox3D.b3ShapeId
                switch r.int(0 ... 3) {
                case 0:
                    let sphere = Physics3D.b3Sphere(center: r.vec3(-1 ... 1), radius: r.float(0.1 ... 1.5))
                    shape = Physics3D.b3CreateSphereShape(body, shapeDef, sphere)
                    var cSphere: CBox3D.b3Sphere = reinterpret(sphere)
                    cShape = CBox3D.b3CreateSphereShape(cBody, &cShapeDef, &cSphere)
                case 1:
                    let capsule = Physics3D.b3Capsule(center1: r.vec3(-1 ... 1), center2: r.vec3(-1 ... 1), radius: r.float(0.1 ... 1))
                    shape = Physics3D.b3CreateCapsuleShape(body, shapeDef, capsule)
                    var cCapsule: CBox3D.b3Capsule = reinterpret(capsule)
                    cShape = CBox3D.b3CreateCapsuleShape(cBody, &cShapeDef, &cCapsule)
                case 2:
                    let (hx, hy, hz) = (r.float(0.2 ... 2), r.float(0.2 ... 2), r.float(0.2 ... 2))
                    var box = Physics3D.b3MakeBoxHull(hx, hy, hz)
                    var cBox = CBox3D.b3MakeBoxHull(hx, hy, hz)
                    shape = withUnsafePointer(to: &box) {
                        Physics3D.b3CreateHullShape(body, shapeDef, UnsafeRawPointer($0).assumingMemoryBound(to: Physics3D.b3HullData.self))
                    }
                    cShape = withUnsafePointer(to: &cBox) {
                        CBox3D.b3CreateHullShape(cBody, &cShapeDef, UnsafeRawPointer($0).assumingMemoryBound(to: CBox3D.b3HullData.self))
                    }
                default:
                    let (ours, theirs) = hulls[r.int(0 ... hulls.count - 1)]
                    shape = Physics3D.b3CreateHullShape(body, shapeDef, ours)
                    cShape = CBox3D.b3CreateHullShape(cBody, &cShapeDef, theirs)
                }
                #expect(bytes(shape) == bytes(cShape))
                shapes.append((shape, cShape))
            }
        }
    }

    func destroy() {
        Physics3D.b3DestroyWorld(world)
        CBox3D.b3DestroyWorld(cWorld)
        for (ours, theirs) in hulls {
            Physics3D.b3DestroyHull(ours)
            CBox3D.b3DestroyHull(theirs)
        }
    }

    func expectSame(_ comment: String, sourceLocation: SourceLocation = #_sourceLocation) {
        if let difference = worldDifference(world, cWorld) {
            Issue.record("\(comment)\n\(difference)", sourceLocation: sourceLocation)
        }
        if let difference = countersDifference(Physics3D.b3World_GetCounters(world), CBox3D.b3World_GetCounters(cWorld)) {
            Issue.record("\(comment)\n\(difference)", sourceLocation: sourceLocation)
        }
        #expect(
            bytes(Physics3D.b3World_GetBounds(world)) == bytes(CBox3D.b3World_GetBounds(cWorld)), "\(comment)",
            sourceLocation: sourceLocation
        )
    }

    /// A random query filter: everything, or some categories.
    static func filter(_ r: inout Random) -> Physics3D.b3QueryFilter {
        var filter = Physics3D.b3DefaultQueryFilter()
        if r.bool() {
            filter.maskBits = UInt64(r.int(1 ... 15))
        }
        return filter
    }
}

// MARK: Callback records

/// What a query's callback saw, call by call, and how it answers.
private final class Recorder {
    var records: [[UInt8]] = []
    /// Overlaps: stop after this many. Casts: 0 the closest, 1 all, 2 the
    /// first, 3 skip every other.
    var mode: Int

    init(mode: Int) {
        self.mode = mode
    }

    static func from(_ context: UnsafeMutableRawPointer?) -> Recorder {
        Unmanaged<Recorder>.fromOpaque(context!).takeUnretainedValue()
    }

    func overlap(_ shapeId: [UInt8]) -> Bool {
        records.append(shapeId)
        return records.count < mode
    }

    func cast(_ record: [UInt8], _ fraction: Float) -> Float {
        records.append(record)
        switch mode {
        case 0: return fraction
        case 1: return 1
        case 2: return 0
        default: return records.count % 2 == 0 ? -1 : fraction
        }
    }
}

private func castRecord<I, P, V>(_ shapeId: I, _ point: P, _ normal: V, _ fraction: Float, _ material: UInt64, _ triangle: Int32, _ child: Int32) -> [UInt8] {
    bytes(shapeId) + bytes(point) + bytes(normal) + bytes(fraction) + bytes(material) + bytes(triangle) + bytes(child)
}

/// Run a query in both libraries, each with its recorder, and compare the
/// calls and the result.
private func compare<A, B>(
    _ comment: String, mode: Int, _ ours: (UnsafeMutableRawPointer) -> A, _ theirs: (UnsafeMutableRawPointer) -> B,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    let a = Recorder(mode: mode)
    let b = Recorder(mode: mode)
    let resultA = ours(Unmanaged.passUnretained(a).toOpaque())
    let resultB = theirs(Unmanaged.passUnretained(b).toOpaque())
    #expect(a.records == b.records, "\(comment): \(a.records.count) calls, C's \(b.records.count)", sourceLocation: sourceLocation)
    #expect(bytes(resultA) == bytes(resultB), "\(comment): result", sourceLocation: sourceLocation)
}

/// Random points about the origin, for a query proxy.
private func proxyPoints(_ r: inout Random) -> [Physics3D.b3Vec3] {
    (0 ..< r.int(1 ... 8)).map { _ in r.vec3(-1.5 ... 1.5) }
}

// MARK: Tests

extension WorldSuites {

    @Suite struct WorldIntegrationTests {

        init() {
            C.syncWorldGenerations()
        }

        static let centers: [Physics3D.b3Vec3] = [
            Physics3D.b3Vec3(x: 0, y: 0, z: 0), Physics3D.b3Vec3(x: 1000, y: -500, z: 2000),
        ]

        @Test(arguments: 0 ..< 8)
        func sceneStateBoundsAndIds(seed: UInt64) {
            let scene = Scene(seed: seed + 1, center: Self.centers[Int(seed) % 2])
            scene.expectSame("seed \(seed), made")

            var r = Random(seed: seed + 77)
            for (body, cBody) in scene.bodies {
                #expect(Physics3D.b3Body_IsValid(body) == CBox3D.b3Body_IsValid(cBody))
            }
            for (shape, cShape) in scene.shapes {
                #expect(Physics3D.b3Shape_IsValid(shape) == CBox3D.b3Shape_IsValid(cShape))
            }

            // Destroy some shapes and bodies: their ids go stale, and their slots get reused.
            var shapes = scene.shapes
            for _ in 0 ..< shapes.count / 4 {
                let (shape, cShape) = shapes.remove(at: r.int(0 ... shapes.count - 1))
                Physics3D.b3DestroyShape(shape, true)
                CBox3D.b3DestroyShape(cShape, true)
            }
            var bodies = scene.bodies
            for _ in 0 ..< bodies.count / 4 {
                let (body, cBody) = bodies.remove(at: r.int(0 ... bodies.count - 1))
                Physics3D.b3DestroyBody(body)
                CBox3D.b3DestroyBody(cBody)
            }
            scene.expectSame("seed \(seed), destroyed some")

            for (body, cBody) in scene.bodies {
                #expect(Physics3D.b3Body_IsValid(body) == CBox3D.b3Body_IsValid(cBody))
            }
            for (shape, cShape) in scene.shapes {
                #expect(Physics3D.b3Shape_IsValid(shape) == CBox3D.b3Shape_IsValid(cShape))
            }

            // New bodies take the freed slots with new generations.
            let more = Physics3D.b3CreateBody(scene.world, Physics3D.b3DefaultBodyDef())
            var cDef = CBox3D.b3DefaultBodyDef()
            let cMore = CBox3D.b3CreateBody(scene.cWorld, &cDef)
            #expect(bytes(more) == bytes(cMore))
            for (body, cBody) in scene.bodies {
                #expect(Physics3D.b3Body_IsValid(body) == CBox3D.b3Body_IsValid(cBody))
            }

            // Validation, off in both.
            let world = Physics3D.b3GetWorldFromId(scene.world)
            Physics3D.b3ValidateConnectivity(world)
            Physics3D.b3ValidateSolverSets(world)
            Physics3D.b3ValidateContacts(world)
            b3x_ValidateWorld(C.world(scene.cWorld))

            scene.destroy()
        }

        @Test(arguments: 0 ..< 8)
        func overlaps(seed: UInt64) {
            let scene = Scene(seed: seed + 10, center: Self.centers[Int(seed) % 2])
            let w = scene.world
            let c = scene.cWorld
            var r = Random(seed: seed + 1000)

            for query in 0 ..< 60 {
                let filter = Scene.filter(&r)
                let cFilter: CBox3D.b3QueryFilter = reinterpret(filter)
                let mode = r.int(0 ... 3) == 0 ? r.int(1 ... 3) : Int.max
                let staticOnly = r.bool()

                // A box
                let aabb = r.aabb(-25 ... 25)
                let box = Physics3D.b3AABB(lowerBound: b3Add(scene.center, aabb.lowerBound), upperBound: b3Add(scene.center, aabb.upperBound))
                let cBox: CBox3D.b3AABB = reinterpret(box)
                compare("seed \(seed), aabb \(query)", mode: mode) { context in
                    staticOnly
                        ? Physics3D.b3World_OverlapAABB_Static(w, box, filter, { id, c in Recorder.from(c).overlap(bytes(id)) }, context)
                        : Physics3D.b3World_OverlapAABB(w, box, filter, { id, c in Recorder.from(c).overlap(bytes(id)) }, context)
                } _: { context in
                    staticOnly
                        ? CBox3D.b3World_OverlapAABB_Static(c, cBox, cFilter, { id, c in Recorder.from(c).overlap(bytes(id)) }, context)
                        : CBox3D.b3World_OverlapAABB(c, cBox, cFilter, { id, c in Recorder.from(c).overlap(bytes(id)) }, context)
                }

                // A shape
                let points = proxyPoints(&r)
                let radius = r.bool() ? 0 : r.float(0 ... 2)
                let origin = b3Add(scene.center, r.vec3(-20 ... 20))
                let cPoints: [CBox3D.b3Vec3] = points.map { reinterpret($0) }
                points.withUnsafeBufferPointer { points in
                    cPoints.withUnsafeBufferPointer { cPoints in
                        let proxy = Physics3D.b3ShapeProxy(points: points.baseAddress, count: Int32(points.count), radius: radius)
                        var cProxy = CBox3D.b3ShapeProxy(points: cPoints.baseAddress, count: Int32(cPoints.count), radius: radius)
                        let cOrigin: CBox3D.b3Vec3 = reinterpret(origin)
                        compare("seed \(seed), shape \(query)", mode: mode) { context in
                            staticOnly
                                ? Physics3D.b3World_OverlapShape_Static(w, origin, proxy, filter, { id, c in Recorder.from(c).overlap(bytes(id)) }, context)
                                : Physics3D.b3World_OverlapShape(w, origin, proxy, filter, { id, c in Recorder.from(c).overlap(bytes(id)) }, context)
                        } _: { context in
                            staticOnly
                                ? CBox3D.b3World_OverlapShape_Static(c, cOrigin, &cProxy, cFilter, { id, c in Recorder.from(c).overlap(bytes(id)) }, context)
                                : CBox3D.b3World_OverlapShape(c, cOrigin, &cProxy, cFilter, { id, c in Recorder.from(c).overlap(bytes(id)) }, context)
                        }
                    }
                }
            }

            scene.expectSame("seed \(seed), after overlaps")
            scene.destroy()
        }

        @Test(arguments: 0 ..< 8)
        func casts(seed: UInt64) {
            let scene = Scene(seed: seed + 20, center: Self.centers[Int(seed) % 2])
            let w = scene.world
            let c = scene.cWorld
            var r = Random(seed: seed + 2000)

            for query in 0 ..< 60 {
                let filter = Scene.filter(&r)
                let cFilter: CBox3D.b3QueryFilter = reinterpret(filter)
                let mode = r.int(0 ... 3)
                let staticOnly = r.int(0 ... 3) == 0
                let origin = b3Add(scene.center, r.vec3(-30 ... 30))
                let translation = r.vec3(-50 ... 50)
                let cOrigin: CBox3D.b3Vec3 = reinterpret(origin)
                let cTranslation: CBox3D.b3Vec3 = reinterpret(translation)

                // A ray
                compare("seed \(seed), ray \(query)", mode: mode) { context in
                    staticOnly
                        ? Physics3D.b3World_CastRay_Static(w, origin, translation, filter, { a, b, c, d, e, f, g, h in
                            Recorder.from(h).cast(castRecord(a, b, c, d, e, f, g), d)
                        }, context)
                        : Physics3D.b3World_CastRay(w, origin, translation, filter, { a, b, c, d, e, f, g, h in
                            Recorder.from(h).cast(castRecord(a, b, c, d, e, f, g), d)
                        }, context)
                } _: { context in
                    staticOnly
                        ? CBox3D.b3World_CastRay_Static(c, cOrigin, cTranslation, cFilter, { a, b, c, d, e, f, g, h in
                            Recorder.from(h).cast(castRecord(a, b, c, d, e, f, g), d)
                        }, context)
                        : CBox3D.b3World_CastRay(c, cOrigin, cTranslation, cFilter, { a, b, c, d, e, f, g, h in
                            Recorder.from(h).cast(castRecord(a, b, c, d, e, f, g), d)
                        }, context)
                }

                // The closest hit
                let closest = Physics3D.b3World_CastRayClosest(w, origin, translation, filter)
                let cClosest = CBox3D.b3World_CastRayClosest(c, cOrigin, cTranslation, cFilter)
                #expect(
                    bytes(closest) == Array(bytes(cClosest).prefix(MemoryLayout<Physics3D.b3RayResult>.size)),
                    "seed \(seed), closest \(query)"
                )

                // A shape
                let points = proxyPoints(&r)
                let radius = r.bool() ? 0 : r.float(0 ... 1)
                let cPoints: [CBox3D.b3Vec3] = points.map { reinterpret($0) }
                points.withUnsafeBufferPointer { points in
                    cPoints.withUnsafeBufferPointer { cPoints in
                        let proxy = Physics3D.b3ShapeProxy(points: points.baseAddress, count: Int32(points.count), radius: radius)
                        var cProxy = CBox3D.b3ShapeProxy(points: cPoints.baseAddress, count: Int32(cPoints.count), radius: radius)
                        compare("seed \(seed), shape cast \(query)", mode: mode) { context in
                            staticOnly
                                ? Physics3D.b3World_CastShape_Static(w, origin, proxy, translation, filter, { a, b, c, d, e, f, g, h in
                                    Recorder.from(h).cast(castRecord(a, b, c, d, e, f, g), d)
                                }, context)
                                : Physics3D.b3World_CastShape(w, origin, proxy, translation, filter, { a, b, c, d, e, f, g, h in
                                    Recorder.from(h).cast(castRecord(a, b, c, d, e, f, g), d)
                                }, context)
                        } _: { context in
                            staticOnly
                                ? CBox3D.b3World_CastShape_Static(c, cOrigin, &cProxy, cTranslation, cFilter, { a, b, c, d, e, f, g, h in
                                    Recorder.from(h).cast(castRecord(a, b, c, d, e, f, g), d)
                                }, context)
                                : CBox3D.b3World_CastShape(c, cOrigin, &cProxy, cTranslation, cFilter, { a, b, c, d, e, f, g, h in
                                    Recorder.from(h).cast(castRecord(a, b, c, d, e, f, g), d)
                                }, context)
                        }
                    }
                }
            }

            scene.expectSame("seed \(seed), after casts")
            scene.destroy()
        }

        @Test(arguments: 0 ..< 8)
        func movers(seed: UInt64) {
            let scene = Scene(seed: seed + 30, center: Self.centers[Int(seed) % 2])
            let w = scene.world
            let c = scene.cWorld
            var r = Random(seed: seed + 3000)

            for query in 0 ..< 60 {
                let filter = Scene.filter(&r)
                let cFilter: CBox3D.b3QueryFilter = reinterpret(filter)
                let origin = b3Add(scene.center, r.vec3(-20 ... 20))
                let cOrigin: CBox3D.b3Vec3 = reinterpret(origin)
                let mover = Physics3D.b3Capsule(
                    center1: r.vec3(-0.5 ... 0.5), center2: b3Add(r.vec3(-0.2 ... 0.2), Physics3D.b3Vec3(x: 0, y: 1.5, z: 0)),
                    radius: r.int(0 ... 7) == 0 ? 0 : r.float(0.1 ... 1)
                )
                var cMover: CBox3D.b3Capsule = reinterpret(mover)

                // Collide: every shape's planes.
                compare("seed \(seed), collide \(query)", mode: Int.max) { context -> Int in
                    Physics3D.b3World_CollideMover(w, origin, mover, filter, { id, planes, count, c in
                        Recorder.from(c).overlap(bytes(id) + UnsafeBufferPointer(start: planes, count: Int(count)).flatMap { bytes($0) })
                    }, context)
                    return 0
                } _: { context -> Int in
                    CBox3D.b3World_CollideMover(c, cOrigin, &cMover, cFilter, { id, planes, count, c in
                        Recorder.from(c).overlap(bytes(id) + UnsafeBufferPointer(start: planes, count: Int(count)).flatMap { bytes($0) })
                    }, context)
                    return 0
                }

                // Cast: the fraction, with or without a filter.
                let translation = r.vec3(-20 ... 20)
                let cTranslation: CBox3D.b3Vec3 = reinterpret(translation)
                let useFilter = r.bool()
                compare("seed \(seed), mover cast \(query)", mode: 0) { context in
                    Physics3D.b3World_CastMover(
                        w, origin, mover, translation, filter,
                        useFilter ? { id, c in Recorder.from(c).overlap(bytes(id)) && id.index1 % 2 == 0 } : nil, context
                    )
                } _: { context in
                    CBox3D.b3World_CastMover(
                        c, cOrigin, &cMover, cTranslation, cFilter,
                        useFilter ? { id, c in Recorder.from(c).overlap(bytes(id)) && id.index1 % 2 == 0 } : nil, context
                    )
                }
            }

            scene.expectSame("seed \(seed), after movers")
            scene.destroy()
        }

        @Test(arguments: 0 ..< 8)
        func explosions(seed: UInt64) {
            let scene = Scene(seed: seed + 40, center: Self.centers[Int(seed) % 2])
            var r = Random(seed: seed + 4000)

            for step in 0 ..< 10 {
                var def = Physics3D.b3DefaultExplosionDef()
                if r.bool() {
                    def.maskBits = UInt64(r.int(1 ... 15))
                }
                def.position = b3Add(scene.center, r.vec3(-15 ... 15))
                def.radius = r.float(0 ... 10)
                def.falloff = r.bool() ? 0 : r.float(0 ... 5)
                def.impulsePerArea = r.float(-5 ... 20)

                Physics3D.b3World_Explode(scene.world, def)
                var cDef: CBox3D.b3ExplosionDef = reinterpret(def)
                CBox3D.b3World_Explode(scene.cWorld, &cDef)

                for (body, cBody) in scene.bodies {
                    #expect(
                        bytes(Physics3D.b3Body_GetLinearVelocity(body)) == bytes(CBox3D.b3Body_GetLinearVelocity(cBody)),
                        "seed \(seed), step \(step)"
                    )
                    #expect(
                        bytes(Physics3D.b3Body_GetAngularVelocity(body)) == bytes(CBox3D.b3Body_GetAngularVelocity(cBody)),
                        "seed \(seed), step \(step)"
                    )
                    #expect(Physics3D.b3Body_IsAwake(body) == CBox3D.b3Body_IsAwake(cBody))
                }
                scene.expectSame("seed \(seed), explosion \(step)")
            }

            scene.destroy()
        }

        @Test(arguments: 0 ..< 4)
        func rebuildStaticTree(seed: UInt64) {
            let scene = Scene(seed: seed + 50, center: Self.centers[Int(seed) % 2], bodyCount: 80)
            var r = Random(seed: seed + 5000)

            Physics3D.b3World_RebuildStaticTree(scene.world)
            b3x_World_RebuildStaticTree(scene.cWorld)
            scene.expectSame("seed \(seed), rebuilt")

            // Static queries walk the rebuilt tree the same.
            for query in 0 ..< 30 {
                let origin = b3Add(scene.center, r.vec3(-30 ... 30))
                let translation = r.vec3(-50 ... 50)
                let filter = Physics3D.b3DefaultQueryFilter()
                let cOrigin: CBox3D.b3Vec3 = reinterpret(origin)
                let cTranslation: CBox3D.b3Vec3 = reinterpret(translation)
                compare("seed \(seed), ray \(query)", mode: 1) { context in
                    Physics3D.b3World_CastRay_Static(scene.world, origin, translation, filter, { a, b, c, d, e, f, g, h in
                        Recorder.from(h).cast(castRecord(a, b, c, d, e, f, g), d)
                    }, context)
                } _: { context in
                    CBox3D.b3World_CastRay_Static(scene.cWorld, cOrigin, cTranslation, CBox3D.b3DefaultQueryFilter(), { a, b, c, d, e, f, g, h in
                        Recorder.from(h).cast(castRecord(a, b, c, d, e, f, g), d)
                    }, context)
                }
            }

            scene.destroy()
        }
    }
}
