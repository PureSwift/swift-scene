//
//  WorldTests.swift
//  Physics3DTests
//
//  physics_world.c's worlds without bodies, against Box3D's: creating and
//  destroying them, their ids and the world array, the settings, counters,
//  bounds, events, id validation and the hull database. Each test makes
//  its worlds in both libraries in lockstep, so the world array slots and
//  generations stay the same, and destroys them.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

extension WorldSuites {

    @Suite struct WorldTests {

        init() {
            C.syncWorldGenerations()
        }

        /// A world made in both libraries.
        private struct Pair {
            var world: Physics3D.b3WorldId
            var cWorld: CBox3D.b3WorldId

            init(_ settings: WorldSettings) {
                world = Physics3D.b3CreateWorld(settings.def)
                var def = settings.cDef
                cWorld = CBox3D.b3CreateWorld(&def)
            }

            func destroy() {
                Physics3D.b3DestroyWorld(world)
                CBox3D.b3DestroyWorld(cWorld)
            }

            func difference() -> String? {
                worldDifference(world, cWorld)
            }

            func expectSame(_ comment: String = "", sourceLocation: SourceLocation = #_sourceLocation) {
                if let difference = difference() {
                    Issue.record("\(comment)\n\(difference)", sourceLocation: sourceLocation)
                }
                if let difference = countersDifference(Physics3D.b3World_GetCounters(world), CBox3D.b3World_GetCounters(cWorld)) {
                    Issue.record("\(comment)\n\(difference)", sourceLocation: sourceLocation)
                }
            }
        }

        /// Every world slot, and the world counts.
        private func expectSameSlots(sourceLocation: SourceLocation = #_sourceLocation) {
            for i in 0 ..< Physics3D.B3_MAX_WORLDS {
                var diff = WorldDiff()
                diff.world(b3_worlds + Int(i), C.world(i))
                if !diff.lines.isEmpty {
                    Issue.record("slot \(i)\n\(diff.description)", sourceLocation: sourceLocation)
                }
            }
            #expect(Physics3D.b3GetWorldCount() == CBox3D.b3GetWorldCount(), sourceLocation: sourceLocation)
            #expect(Physics3D.b3GetMaxWorldCount() == CBox3D.b3GetMaxWorldCount(), sourceLocation: sourceLocation)
        }

        // MARK: Lifecycle

        @Test func defaultWorld() {
            expectSameSlots()

            let pair = Pair(.defaults)
            #expect(bytes(pair.world) == bytes(pair.cWorld))
            pair.expectSame()
            expectSameSlots()

            pair.destroy()
            expectSameSlots()
        }

        @Test(arguments: 0 ..< 64)
        func randomWorld(seed: UInt64) {
            var random = Random(seed: seed + 1)
            let settings = WorldSettings.random(&random)

            let pair = Pair(settings)
            pair.expectSame("seed \(seed)")

            pair.destroy()
            expectSameSlots()
        }

        @Test(arguments: 0 ..< 8)
        func manyWorlds(seed: UInt64) {
            var random = Random(seed: seed + 100)
            var pairs: [Pair] = []

            for _ in 0 ..< 200 {
                if pairs.isEmpty || (pairs.count < 20 && random.int(0 ... 2) != 0) {
                    let pair = Pair(WorldSettings.random(&random))
                    #expect(bytes(pair.world) == bytes(pair.cWorld))
                    pairs.append(pair)
                } else {
                    let pair = pairs.remove(at: random.int(0 ... pairs.count - 1))
                    pair.destroy()
                    #expect(Physics3D.b3World_IsValid(pair.world) == false)
                    #expect(CBox3D.b3World_IsValid(pair.cWorld) == false)
                }
                #expect(Physics3D.b3GetWorldCount() == CBox3D.b3GetWorldCount())
            }

            expectSameSlots()
            for pair in pairs {
                pair.destroy()
            }
            expectSameSlots()
        }

        // MARK: World array

        @Test func lookups() {
            let pairs = (0 ..< 3).map { _ in Pair(.defaults) }

            for pair in pairs {
                let index = Int32(pair.world.index1) - 1
                #expect(Physics3D.b3GetWorldFromId(pair.world) == b3_worlds + Int(index))
                #expect(Physics3D.b3GetUnlockedWorldFromId(pair.world) == b3_worlds + Int(index))
                #expect(Physics3D.b3GetWorld(index) == b3_worlds + Int(index))
                #expect(Physics3D.b3GetUnlockedWorld(index) == b3_worlds + Int(index))

                let cId: CBox3D.b3WorldId = pair.cWorld
                #expect(C.worldIndex(b3x_GetWorldFromId(cId)) == Int(index))
                #expect(C.worldIndex(b3x_GetWorld(index)) == Int(index))
                #expect(C.worldIndex(b3x_GetUnlockedWorld(index)) == Int(index))
            }

            for pair in pairs {
                pair.destroy()
            }
        }

        // MARK: Ids

        @Test func worldIds() {
            let pair = Pair(.defaults)

            var ids: [Physics3D.b3WorldId] = [
                Physics3D.b3WorldId(), pair.world,
                Physics3D.b3WorldId(index1: pair.world.index1, generation: pair.world.generation &+ 1),
                Physics3D.b3WorldId(index1: pair.world.index1 + 1, generation: pair.world.generation),
                Physics3D.b3WorldId(index1: UInt16(Physics3D.B3_MAX_WORLDS), generation: 0),
                Physics3D.b3WorldId(index1: UInt16(Physics3D.B3_MAX_WORLDS + 1), generation: 0),
                Physics3D.b3WorldId(index1: 0xFFFF, generation: 0xFFFF),
            ]
            var random = Random(seed: 7)
            for _ in 0 ..< 200 {
                ids.append(Physics3D.b3WorldId(index1: UInt16(random.int(0 ... 140)), generation: UInt16(random.int(0 ... 4))))
            }

            for id in ids {
                #expect(Physics3D.b3World_IsValid(id) == CBox3D.b3World_IsValid(reinterpret(id)), "\(id)")
            }

            pair.destroy()

            for id in ids {
                #expect(Physics3D.b3World_IsValid(id) == CBox3D.b3World_IsValid(reinterpret(id)), "\(id)")
            }
        }

        @Test func entityIdsOfAnEmptyWorld() {
            let pair = Pair(.defaults)
            let world0 = pair.world.index1 - 1

            var random = Random(seed: 11)
            for _ in 0 ..< 500 {
                let index1 = random.int32(-2 ... 40)
                let worldIndex = random.bool() ? world0 : UInt16(random.int(0 ... 140))
                let generation = UInt16(random.int(0 ... 3))

                let body = Physics3D.b3BodyId(index1: index1, world0: worldIndex, generation: generation)
                #expect(Physics3D.b3Body_IsValid(body) == CBox3D.b3Body_IsValid(reinterpret(body)))

                let shape = Physics3D.b3ShapeId(index1: index1, world0: worldIndex, generation: generation)
                #expect(Physics3D.b3Shape_IsValid(shape) == CBox3D.b3Shape_IsValid(reinterpret(shape)))

                let joint = Physics3D.b3JointId(index1: index1, world0: worldIndex, generation: generation)
                #expect(Physics3D.b3Joint_IsValid(joint) == CBox3D.b3Joint_IsValid(reinterpret(joint)))

                var contact = Physics3D.b3ContactId()
                contact.index1 = index1
                contact.world0 = worldIndex
                contact.generation = UInt32(generation)
                #expect(Physics3D.b3Contact_IsValid(contact) == CBox3D.b3Contact_IsValid(reinterpret(contact)))
            }

            pair.destroy()
        }

        // MARK: Settings

        @Test(arguments: 0 ..< 16)
        func settings(seed: UInt64) {
            var random = Random(seed: seed + 1000)
            let pair = Pair(WorldSettings.random(&random))
            let w = pair.world
            let c = pair.cWorld

            for step in 0 ..< 100 {
                switch random.int(0 ... 15) {
                case 0:
                    let flag = random.bool()
                    Physics3D.b3World_EnableSleeping(w, flag)
                    CBox3D.b3World_EnableSleeping(c, flag)
                case 1:
                    let flag = random.bool()
                    Physics3D.b3World_EnableWarmStarting(w, flag)
                    CBox3D.b3World_EnableWarmStarting(c, flag)
                case 2:
                    let flag = random.bool()
                    Physics3D.b3World_EnableContinuous(w, flag)
                    CBox3D.b3World_EnableContinuous(c, flag)
                case 3:
                    let value = random.float(-2 ... 5)
                    Physics3D.b3World_SetRestitutionThreshold(w, value)
                    CBox3D.b3World_SetRestitutionThreshold(c, value)
                case 4:
                    let value = random.int32(0 ... 80)
                    Physics3D.b3World_SetRestitutionIterations(w, value)
                    CBox3D.b3World_SetRestitutionIterations(c, value)
                case 5:
                    let flag = random.bool()
                    Physics3D.b3World_EnableRestitutionPropagation(w, flag)
                    CBox3D.b3World_EnableRestitutionPropagation(c, flag)
                case 6:
                    let value = random.float(-2 ... 5)
                    Physics3D.b3World_SetHitEventThreshold(w, value)
                    CBox3D.b3World_SetHitEventThreshold(c, value)
                case 7:
                    let hertz = random.float(-5 ... 60)
                    let damping = random.float(-1 ... 20)
                    let speed = random.float(-1 ... 10)
                    Physics3D.b3World_SetContactTuning(w, hertz, damping, speed)
                    CBox3D.b3World_SetContactTuning(c, hertz, damping, speed)
                case 8:
                    let value = random.float(-0.1 ... 0.5)
                    Physics3D.b3World_SetContactRecycleDistance(w, value)
                    CBox3D.b3World_SetContactRecycleDistance(c, value)
                case 9:
                    let value = random.float(0.1 ... 500)
                    Physics3D.b3World_SetMaximumLinearSpeed(w, value)
                    CBox3D.b3World_SetMaximumLinearSpeed(c, value)
                case 10:
                    let value = random.float(-0.5 ... 1.5)
                    Physics3D.b3World_SetIsotropicInertiaTolerance(w, value)
                    CBox3D.b3World_SetIsotropicInertiaTolerance(c, value)
                case 11:
                    let gravity = random.vec3(-20 ... 20)
                    Physics3D.b3World_SetGravity(w, gravity)
                    CBox3D.b3World_SetGravity(c, reinterpret(gravity))
                case 12:
                    let userData = UnsafeMutableRawPointer(bitPattern: UInt(random.int(0 ... 4096)) * 8)
                    Physics3D.b3World_SetUserData(w, userData)
                    CBox3D.b3World_SetUserData(c, userData)
                case 13:
                    let flag = random.bool()
                    Physics3D.b3World_EnableSpeculative(w, flag)
                    CBox3D.b3World_EnableSpeculative(c, flag)
                case 14:
                    // The scheduler C switches to isn't ported; the task contexts are made the same.
                    let count = random.int32(-2 ... 40)
                    Physics3D.b3World_SetWorkerCount(w, count)
                    CBox3D.b3World_SetWorkerCount(c, count)
                default:
                    let flag = random.bool()
                    Physics3D.b3World_EnableSSE2Fallback(w, flag)
                    CBox3D.b3World_EnableSSE2Fallback(c, flag)
                }

                pair.expectSame("seed \(seed), step \(step)")

                #expect(Physics3D.b3World_IsSleepingEnabled(w) == CBox3D.b3World_IsSleepingEnabled(c))
                #expect(Physics3D.b3World_IsWarmStartingEnabled(w) == CBox3D.b3World_IsWarmStartingEnabled(c))
                #expect(Physics3D.b3World_IsContinuousEnabled(w) == CBox3D.b3World_IsContinuousEnabled(c))
                #expect(same(Physics3D.b3World_GetRestitutionThreshold(w), CBox3D.b3World_GetRestitutionThreshold(c)))
                #expect(Physics3D.b3World_GetRestitutionIterations(w) == CBox3D.b3World_GetRestitutionIterations(c))
                #expect(Physics3D.b3World_IsRestitutionPropagationEnabled(w) == CBox3D.b3World_IsRestitutionPropagationEnabled(c))
                #expect(same(Physics3D.b3World_GetHitEventThreshold(w), CBox3D.b3World_GetHitEventThreshold(c)))
                #expect(same(Physics3D.b3World_GetContactRecycleDistance(w), CBox3D.b3World_GetContactRecycleDistance(c)))
                #expect(same(Physics3D.b3World_GetMaximumLinearSpeed(w), CBox3D.b3World_GetMaximumLinearSpeed(c)))
                #expect(same(Physics3D.b3World_GetIsotropicInertiaTolerance(w), CBox3D.b3World_GetIsotropicInertiaTolerance(c)))
                #expect(bytes(Physics3D.b3World_GetGravity(w)) == bytes(CBox3D.b3World_GetGravity(c)))
                #expect(Physics3D.b3World_GetUserData(w) == CBox3D.b3World_GetUserData(c))
                #expect(Physics3D.b3World_GetWorkerCount(w) == CBox3D.b3World_GetWorkerCount(c))
                #expect(Physics3D.b3World_GetAwakeBodyCount(w) == CBox3D.b3World_GetAwakeBodyCount(c))
            }

            pair.destroy()
            expectSameSlots()
        }

        @Test func callbacks() {
            let pair = Pair(.defaults)
            let w = pair.world
            let c = pair.cWorld
            let world = Physics3D.b3GetWorldFromId(w)

            // The defaults: the geometric mean and the larger.
            let friction = world.pointee.frictionCallback!
            let restitution = world.pointee.restitutionCallback!
            let cWorld = C.world(c)
            let cFriction = cWorld.pointee.frictionCallback!
            let cRestitution = cWorld.pointee.restitutionCallback!
            var random = Random(seed: 3)
            for _ in 0 ..< 1000 {
                let a = random.float(0 ... 2, special: true)
                let b = random.float(0 ... 2, special: true)
                #expect(same(friction(a, 1, b, 2), cFriction(a, 1, b, 2)))
                #expect(same(restitution(a, 1, b, 2), cRestitution(a, 1, b, 2)))
            }

            // Set, then reset to the default with nil.
            Physics3D.b3World_SetFrictionCallback(w) { a, _, b, _ in a + b }
            Physics3D.b3World_SetRestitutionCallback(w) { a, _, b, _ in a - b }
            #expect(world.pointee.frictionCallback!(1, 0, 2, 0) == 3)
            #expect(world.pointee.restitutionCallback!(1, 0, 2, 0) == -1)
            Physics3D.b3World_SetFrictionCallback(w, nil)
            Physics3D.b3World_SetRestitutionCallback(w, nil)
            #expect(world.pointee.frictionCallback!(4, 0, 9, 0) == 6)
            #expect(world.pointee.restitutionCallback!(4, 0, 9, 0) == 9)

            // The filters and their contexts.
            let context = UnsafeMutableRawPointer(bitPattern: 0x1234)
            Physics3D.b3World_SetCustomFilterCallback(w, { _, _, _ in false }, context)
            CBox3D.b3World_SetCustomFilterCallback(c, { _, _, _ in false }, context)
            Physics3D.b3World_SetPreSolveCallback(w, { _, _, _, _, _ in false }, context)
            CBox3D.b3World_SetPreSolveCallback(c, { _, _, _, _, _ in false }, context)
            pair.expectSame()

            Physics3D.b3World_SetCustomFilterCallback(w, nil, nil)
            CBox3D.b3World_SetCustomFilterCallback(c, nil, nil)
            Physics3D.b3World_SetPreSolveCallback(w, nil, nil)
            CBox3D.b3World_SetPreSolveCallback(c, nil, nil)
            pair.expectSame()

            // The serial task path runs a task at once.
            var ran = 0
            withUnsafeMutablePointer(to: &ran) { ran in
                let handle = world.pointee.enqueueTaskFcn!(
                    { $0!.assumingMemoryBound(to: Int.self).pointee += 1 }, UnsafeMutableRawPointer(ran), nil, b3TaskType(rawValue: 0)
                )
                #expect(handle == nil)
                world.pointee.finishTaskFcn!(handle, nil)
            }
            #expect(ran == 1)

            pair.destroy()
        }

        // MARK: Queries of an empty world

        @Test func emptyWorld() {
            let pair = Pair(.defaults)
            let w = pair.world
            let c = pair.cWorld

            #expect(bytes(Physics3D.b3World_GetBounds(w)) == bytes(CBox3D.b3World_GetBounds(c)))
            #expect(bytes(Physics3D.b3World_GetProfile(w)) == bytes(CBox3D.b3World_GetProfile(c)))
            #expect(bytes(Physics3D.b3World_GetMaxCapacity(w)) == bytes(CBox3D.b3World_GetMaxCapacity(c)))

            let body = Physics3D.b3World_GetBodyEvents(w)
            let cBody = CBox3D.b3World_GetBodyEvents(c)
            #expect(body.moveCount == cBody.moveCount)
            #expect((body.moveEvents == nil) == (cBody.moveEvents == nil))

            let sensor = Physics3D.b3World_GetSensorEvents(w)
            let cSensor = CBox3D.b3World_GetSensorEvents(c)
            #expect(sensor.beginCount == cSensor.beginCount)
            #expect(sensor.endCount == cSensor.endCount)

            let contact = Physics3D.b3World_GetContactEvents(w)
            let cContact = CBox3D.b3World_GetContactEvents(c)
            #expect(contact.beginCount == cContact.beginCount)
            #expect(contact.endCount == cContact.endCount)
            #expect(contact.hitCount == cContact.hitCount)

            let joint = Physics3D.b3World_GetJointEvents(w)
            let cJoint = CBox3D.b3World_GetJointEvents(c)
            #expect(joint.count == cJoint.count)

            // The events point into the world's own arrays.
            let world = Physics3D.b3GetWorldFromId(w)
            #expect(body.moveEvents == (world.pointee.bodyMoveEvents.data))
            #expect(sensor.endEvents == (world.pointee.sensorEndEvents[1].data))
            #expect(contact.endEvents == (world.pointee.contactEndEvents[1].data))

            // Queries find nothing.
            var hits = 0
            withUnsafeMutablePointer(to: &hits) { hits in
                let context = UnsafeMutableRawPointer(hits)
                let aabb = Physics3D.b3AABB(
                    lowerBound: Physics3D.b3Vec3(x: -100, y: -100, z: -100), upperBound: Physics3D.b3Vec3(x: 100, y: 100, z: 100)
                )
                let stats = Physics3D.b3World_OverlapAABB(w, aabb, b3DefaultQueryFilter(), { _, context in
                    context!.assumingMemoryBound(to: Int.self).pointee += 1
                    return true
                }, context)
                #expect(stats.nodeVisits == 0 && stats.leafVisits == 0)

                let ray = Physics3D.b3World_CastRayClosest(
                    w, Physics3D.b3Vec3(x: 0, y: 10, z: 0), Physics3D.b3Vec3(x: 0, y: -20, z: 0), b3DefaultQueryFilter()
                )
                let cRay = CBox3D.b3World_CastRayClosest(
                    c, CBox3D.b3Vec3(x: 0, y: 10, z: 0), CBox3D.b3Vec3(x: 0, y: -20, z: 0), CBox3D.b3DefaultQueryFilter()
                )
                #expect(bytes(ray) == Array(bytes(cRay).prefix(MemoryLayout<Physics3D.b3RayResult>.size)))
            }
            #expect(hits == 0)

            pair.expectSame()

            // Rebuilding and exploding an empty world change nothing.
            Physics3D.b3World_RebuildStaticTree(w)
            b3x_World_RebuildStaticTree(c)
            var explosion = Physics3D.b3DefaultExplosionDef()
            explosion.radius = 10
            explosion.falloff = 2
            explosion.impulsePerArea = 5
            Physics3D.b3World_Explode(w, explosion)
            var cExplosion: CBox3D.b3ExplosionDef = reinterpret(explosion)
            CBox3D.b3World_Explode(c, &cExplosion)
            pair.expectSame()

            // Validation is off in both.
            Physics3D.b3ValidateConnectivity(world)
            Physics3D.b3ValidateSolverSets(world)
            Physics3D.b3ValidateContacts(world)
            b3x_ValidateWorld(C.world(c))

            pair.destroy()
        }

        @Test func capacity() {
            var settings = WorldSettings.defaults
            settings.capacity = Physics3D.b3Capacity(
                staticShapeCount: 1000, dynamicShapeCount: 2000, staticBodyCount: 300, dynamicBodyCount: 700, contactCount: 5000
            )
            let pair = Pair(settings)
            pair.expectSame()
            pair.destroy()
        }

        // MARK: Hull database

        private static func randomPoints(_ random: inout Random, _ count: Int) -> [Physics3D.b3Vec3] {
            (0 ..< count).map { _ in random.vec3(-2 ... 2) }
        }

        @Test(arguments: 0 ..< 8)
        func hullDatabase(seed: UInt64) {
            var random = Random(seed: seed + 50)
            let pair = Pair(.defaults)
            let world = Physics3D.b3GetWorldFromId(pair.world)

            // Source hulls, each made the same in both libraries.
            var sources: [(UnsafeMutablePointer<Physics3D.b3HullData>, UnsafeMutablePointer<CBox3D.b3HullData>)] = []
            for _ in 0 ..< 6 {
                let points = Self.randomPoints(&random, random.int(8 ... 40))
                let ours = points.withUnsafeBufferPointer { Physics3D.b3CreateHull($0.baseAddress!, Int32(points.count), 32)! }
                let theirs = C.b3CreateHull(points, 32)!
                sources.append((ours, theirs))
            }

            // The hulls in the database and their references, as the database returned them.
            var stored: [(UnsafePointer<Physics3D.b3HullData>, UnsafePointer<CBox3D.b3HullData>)] = []

            for step in 0 ..< 60 {
                switch random.int(0 ... 3) {
                case 0, 1:
                    let (ours, theirs) = sources[random.int(0 ... sources.count - 1)]
                    let a = Physics3D.b3AddHullToDatabase(world, ours)
                    let b = C.b3AddHullToDatabase(pair.cWorld, UnsafeRawPointer(theirs).assumingMemoryBound(to: Physics3D.b3HullData.self))
                    #expect(a != UnsafePointer(ours))
                    #expect(stored.contains { $0.0 == a } == stored.contains { $0.1 == b })
                    stored.append((a, b))
                case 2:
                    // An owned copy: kept when new, destroyed when a duplicate.
                    let (ours, theirs) = sources[random.int(0 ... sources.count - 1)]
                    let ownedOurs = Physics3D.b3CloneHull(ours)!
                    let ownedTheirs = CBox3D.b3CloneHull(theirs)!
                    let isNew = !stored.contains { Physics3D.b3CompareHullData($0.0, ours) }
                    let a = Physics3D.b3AddOwnedHullToDatabase(world, ownedOurs)
                    let b = C.b3AddOwnedHullToDatabase(pair.cWorld, ownedTheirs)
                    #expect((a == UnsafePointer(ownedOurs)) == isNew)
                    #expect((b == UnsafePointer(ownedTheirs)) == isNew)
                    stored.append((a, b))
                default:
                    if !stored.isEmpty {
                        let (a, b) = stored.remove(at: random.int(0 ... stored.count - 1))
                        Physics3D.b3RemoveHullFromDatabase(world, a)
                        C.b3RemoveHullFromDatabase(pair.cWorld, b)
                    }
                }

                let map = world.pointee.hullDatabase!.assumingMemoryBound(to: b3HullMap.self)
                #expect(map.pointee.size() == Set(stored.map { $0.0 }).count)
                pair.expectSame("seed \(seed), step \(step)")
            }

            for (a, b) in stored {
                Physics3D.b3RemoveHullFromDatabase(world, a)
                C.b3RemoveHullFromDatabase(pair.cWorld, b)
            }
            pair.expectSame()

            for (ours, theirs) in sources {
                Physics3D.b3DestroyHull(ours)
                CBox3D.b3DestroyHull(theirs)
            }

            pair.destroy()
            expectSameSlots()
        }
    }
}
