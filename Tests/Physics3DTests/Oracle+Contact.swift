//
//  Oracle+Contact.swift
//  Physics3DTests
//
//  A small world on each side, for contact.c, broad_phase.c, sensor.c and
//  mesh_contact.c's world functions: Box3D's, built by wrapper_contact.c
//  over its own functions, and Physics3D's, built the same way here. Both
//  hold the same bodies, body sims and shapes, made here (the layouts are
//  Box3D's), and are read through Physics3D's `b3World`. A scene is a
//  seeded set of shapes of every type on bodies of every type, placed to
//  overlap.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D

// MARK: Callbacks

/// The tests' pre-solve callback, wrapper_contact.c's `b3x_PreSolve`.
private func testPreSolve(
    _ shapeIdA: Physics3D.b3ShapeId, _ shapeIdB: Physics3D.b3ShapeId, _ point: Physics3D.b3Pos, _ normal: Physics3D.b3Vec3,
    _ context: UnsafeMutableRawPointer?
) -> Bool {
    let count = context!.assumingMemoryBound(to: Int32.self)
    count.pointee += 1
    let bits = normal.y.bitPattern
    let pointBits = point.x.bitPattern
    let sum = shapeIdA.index1 &* 3 &+ shapeIdB.index1 &* 5 &+ Int32(shapeIdA.generation) &+ count.pointee
    let hash = UInt32(bitPattern: sum) ^ bits ^ (pointBits >> 4)
    return hash % 3 != 0
}

/// The tests' custom filter, wrapper_contact.c's `b3x_CustomFilter`.
private func testCustomFilter(
    _ shapeIdA: Physics3D.b3ShapeId, _ shapeIdB: Physics3D.b3ShapeId, _ context: UnsafeMutableRawPointer?
) -> Bool {
    let count = context!.assumingMemoryBound(to: Int32.self)
    count.pointee += 1
    return (shapeIdA.index1 + 2 * shapeIdB.index1 + Int32(shapeIdA.generation)) % 4 != 0
}

// MARK: Worlds

/// One of the two worlds.
protocol ContactWorld: AnyObject {
    var world: UnsafeMutablePointer<Physics3D.b3World> { get }
    var callbackCount: Int32 { get }
    func setCallbacks(preSolve: Bool, customFilter: Bool)
    func pushBody(_ body: Physics3D.b3Body)
    func pushBodySim(_ setIndex: Int32, _ sim: Physics3D.b3BodySim)
    func pushShape(_ shape: Physics3D.b3Shape)
    func pushSensor(_ shapeId: Int32)
    func createContact(_ shapeIdA: Int32, _ shapeIdB: Int32, _ childIndex: Int32)
    func destroyContact(_ contactId: Int32)
    func updateContact(
        _ contactId: Int32, _ centerA: Physics3D.b3Vec3, _ xfA: Physics3D.b3WorldTransform, _ centerB: Physics3D.b3Vec3,
        _ xfB: Physics3D.b3WorldTransform, _ isFast: Bool
    ) -> Bool
    func containsPair(_ key: UInt64) -> Bool
    func createProxy(_ type: Int32, _ aabb: Physics3D.b3AABB, _ categoryBits: UInt64, _ shapeIndex: Int32, _ force: Bool) -> Int32
    func destroyProxy(_ key: Int32)
    func moveProxy(_ key: Int32, _ aabb: Physics3D.b3AABB)
    func testOverlap(_ keyA: Int32, _ keyB: Int32) -> Bool
    func shapeIndex(_ key: Int32) -> Int32
    func updatePairs() -> Bool
    func updateSensors()
    func destroySensor(_ shapeId: Int32)
}

/// Box3D's world, wrapper_contact.c's.
final class CContactWorld: ContactWorld {
    let raw: UnsafeMutableRawPointer

    init(_ worldId: UInt16) {
        raw = CBox3DInternal.b3x_ContactWorld_Create(worldId)
    }

    deinit {
        CBox3DInternal.b3x_ContactWorld_Destroy(raw)
    }

    var world: UnsafeMutablePointer<Physics3D.b3World> {
        CBox3DInternal.b3x_ContactWorld_World(raw).assumingMemoryBound(to: Physics3D.b3World.self)
    }

    var callbackCount: Int32 {
        CBox3DInternal.b3x_ContactWorld_CallbackCount(raw)
    }

    func setCallbacks(preSolve: Bool, customFilter: Bool) {
        CBox3DInternal.b3x_ContactWorld_SetCallbacks(raw, preSolve ? 1 : 0, customFilter ? 1 : 0)
    }

    func pushBody(_ body: Physics3D.b3Body) {
        withUnsafePointer(to: body) { CBox3DInternal.b3x_ContactWorld_PushBody(raw, $0) }
    }

    func pushBodySim(_ setIndex: Int32, _ sim: Physics3D.b3BodySim) {
        withUnsafePointer(to: sim) { CBox3DInternal.b3x_ContactWorld_PushBodySim(raw, setIndex, $0) }
    }

    func pushShape(_ shape: Physics3D.b3Shape) {
        withUnsafePointer(to: shape) { CBox3DInternal.b3x_ContactWorld_PushShape(raw, $0) }
    }

    func pushSensor(_ shapeId: Int32) {
        CBox3DInternal.b3x_ContactWorld_PushSensor(raw, shapeId)
    }

    func createContact(_ shapeIdA: Int32, _ shapeIdB: Int32, _ childIndex: Int32) {
        CBox3DInternal.b3x_ContactWorld_CreateContact(raw, shapeIdA, shapeIdB, childIndex)
    }

    func destroyContact(_ contactId: Int32) {
        CBox3DInternal.b3x_ContactWorld_DestroyContact(raw, contactId)
    }

    func updateContact(
        _ contactId: Int32, _ centerA: Physics3D.b3Vec3, _ xfA: Physics3D.b3WorldTransform, _ centerB: Physics3D.b3Vec3,
        _ xfB: Physics3D.b3WorldTransform, _ isFast: Bool
    ) -> Bool {
        CBox3DInternal.b3x_ContactWorld_UpdateContact(raw, contactId, reinterpret(centerA), reinterpret(xfA), reinterpret(centerB), reinterpret(xfB), isFast)
    }

    func containsPair(_ key: UInt64) -> Bool {
        CBox3DInternal.b3x_ContactWorld_ContainsPair(raw, key)
    }

    func createProxy(_ type: Int32, _ aabb: Physics3D.b3AABB, _ categoryBits: UInt64, _ shapeIndex: Int32, _ force: Bool) -> Int32 {
        CBox3DInternal.b3x_ContactWorld_CreateProxy(raw, type, reinterpret(aabb), categoryBits, shapeIndex, force)
    }

    func destroyProxy(_ key: Int32) {
        CBox3DInternal.b3x_ContactWorld_DestroyProxy(raw, key)
    }

    func moveProxy(_ key: Int32, _ aabb: Physics3D.b3AABB) {
        CBox3DInternal.b3x_ContactWorld_MoveProxy(raw, key, reinterpret(aabb))
    }

    func testOverlap(_ keyA: Int32, _ keyB: Int32) -> Bool {
        CBox3DInternal.b3x_ContactWorld_TestOverlap(raw, keyA, keyB)
    }

    func shapeIndex(_ key: Int32) -> Int32 {
        CBox3DInternal.b3x_ContactWorld_GetShapeIndex(raw, key)
    }

    func updatePairs() -> Bool {
        CBox3DInternal.b3x_ContactWorld_UpdatePairs(raw)
    }

    func updateSensors() {
        CBox3DInternal.b3x_ContactWorld_UpdateSensors(raw)
    }

    func destroySensor(_ shapeId: Int32) {
        CBox3DInternal.b3x_ContactWorld_DestroySensor(raw, shapeId)
    }
}

/// Physics3D's world, built as wrapper_contact.c builds Box3D's.
final class SwiftContactWorld: ContactWorld {
    let world: UnsafeMutablePointer<Physics3D.b3World>
    let stepContext: UnsafeMutablePointer<Physics3D.b3StepContext>
    let counter: UnsafeMutablePointer<Int32>
    /// Whether the world is `b3_worlds`'s slot of its id, which `b3GetWorld` finds.
    let inSlot: Bool

    init(_ worldId: UInt16, inSlot: Bool = false) {
        Physics3D.b3InitializeContactRegisters()

        self.inSlot = inSlot
        if inSlot {
            world = Physics3D.b3_worlds + Int(worldId)
            world.pointee = Physics3D.b3World()
        } else {
            world = .allocate(capacity: 1)
            world.initialize(to: Physics3D.b3World())
        }
        stepContext = .allocate(capacity: 1)
        stepContext.initialize(to: Physics3D.b3StepContext())
        counter = .allocate(capacity: 1)
        counter.initialize(to: 0)

        let w = world
        w.pointee.simdWidth = Physics3D.b3GetSIMDWidth()
        w.pointee.worldId = worldId
        w.pointee.inUse = true

        w.pointee.stack = Physics3D.b3CreateStack(2048)

        for i in 0 ..< Int32(Physics3D.B3_MAX_MANIFOLDS) {
            Physics3D.b3GetManifoldAllocator(w, i).pointee =
                Physics3D.b3CreateBlockAllocator((i + 1) * Int32(MemoryLayout<Physics3D.b3Manifold>.size), 0)
        }
        w.pointee.manifoldAllocatorMutex = Physics3D.b3CreateMutex()

        Physics3D.b3CreateBroadPhase(&w.pointee.broadPhase, Physics3D.b3Capacity())

        w.pointee.bodyIdPool = Physics3D.b3CreateIdPool()
        w.pointee.solverSetIdPool = Physics3D.b3CreateIdPool()
        for i in 0 ..< 3 {
            Physics3D.b3GetFixedSolverSets(w)[i].setIndex = Physics3D.b3AllocId(&w.pointee.solverSetIdPool)
        }

        w.pointee.contactIdPool = Physics3D.b3CreateIdPool()
        w.pointee.shapeIdPool = Physics3D.b3CreateIdPool()

        w.pointee.workerCount = 1
        Physics3D.b3Array_Reserve(&w.pointee.taskContexts, 1)
        w.pointee.taskContexts.count = 1
        w.pointee.taskContexts.data!.initialize(to: Physics3D.b3TaskContext())
        Physics3D.b3Array_Reserve(&w.pointee.sensorTaskContexts, 1)
        w.pointee.sensorTaskContexts.count = 1
        w.pointee.sensorTaskContexts.data!.initialize(to: Physics3D.b3SensorTaskContext())

        let taskContext = w.pointee.taskContexts.data!
        taskContext.pointee.arena = Physics3D.b3CreateArena(128 * 1024)
        Physics3D.b3Array_Reserve(&taskContext.pointee.sensorHits, 8)
        Physics3D.b3Array_Reserve(&taskContext.pointee.pairKeys, 64)
        taskContext.pointee.contactStateBitSet = Physics3D.b3CreateBitSet(1024)
        taskContext.pointee.hitEventBitSet = Physics3D.b3CreateBitSet(1024)
        taskContext.pointee.jointStateBitSet = Physics3D.b3CreateBitSet(1024)
        taskContext.pointee.awakeIslandBitSet = Physics3D.b3CreateBitSet(256)
        taskContext.pointee.splitIslandId = Physics3D.B3_NULL_INDEX
        w.pointee.sensorTaskContexts.data![0].eventBits = Physics3D.b3CreateBitSet(128)

        w.pointee.frictionCallback = { frictionA, _, frictionB, _ in (frictionA * frictionB).squareRoot() }
        w.pointee.restitutionCallback = { restitutionA, _, restitutionB, _ in restitutionA > restitutionB ? restitutionA : restitutionB }

        w.pointee.stepContext = stepContext
        stepContext.pointee.world = w
    }

    deinit {
        let w = world
        for i in 0 ..< Int(w.pointee.contacts.count) {
            let contact = w.pointee.contacts.data! + i
            if contact.pointee.contactId != Physics3D.B3_NULL_INDEX && contact.pointee.setIndex != Physics3D.B3_NULL_INDEX
                && (contact.pointee.flags & Physics3D.b3_simMeshContact) != 0
            {
                Physics3D.b3Array_Destroy(&contact.meshContact.pointee.triangleCache)
            }
        }
        for i in 0 ..< Int(w.pointee.sensors.count) {
            let sensor = w.pointee.sensors.data! + i
            Physics3D.b3Array_Destroy(&sensor.pointee.hits)
            Physics3D.b3Array_Destroy(&sensor.pointee.overlaps1)
            Physics3D.b3Array_Destroy(&sensor.pointee.overlaps2)
        }
        for i in 0 ..< 3 {
            Physics3D.b3Array_Destroy(&Physics3D.b3GetFixedSolverSets(w)[i].bodySims)
            Physics3D.b3Array_Destroy(&Physics3D.b3GetFixedSolverSets(w)[i].contactIndices)
        }

        let taskContext = w.pointee.taskContexts.data!
        Physics3D.b3DestroyArena(&taskContext.pointee.arena)
        Physics3D.b3Array_Destroy(&taskContext.pointee.sensorHits)
        Physics3D.b3Array_Destroy(&taskContext.pointee.pairKeys)
        Physics3D.b3DestroyBitSet(&taskContext.pointee.contactStateBitSet)
        Physics3D.b3DestroyBitSet(&taskContext.pointee.hitEventBitSet)
        Physics3D.b3DestroyBitSet(&taskContext.pointee.jointStateBitSet)
        Physics3D.b3DestroyBitSet(&taskContext.pointee.awakeIslandBitSet)
        Physics3D.b3DestroyBitSet(&w.pointee.sensorTaskContexts.data![0].eventBits)
        Physics3D.b3Array_Destroy(&w.pointee.taskContexts)
        Physics3D.b3Array_Destroy(&w.pointee.sensorTaskContexts)

        Physics3D.b3Array_Destroy(&w.pointee.bodies)
        Physics3D.b3Array_Destroy(&w.pointee.shapes)
        Physics3D.b3Array_Destroy(&w.pointee.contacts)
        Physics3D.b3Array_Destroy(&w.pointee.sensors)
        Physics3D.b3Array_Destroy(&w.pointee.sensorBeginEvents)
        Physics3D.b3Array_Destroy(&w.pointee.sensorEndEvents[0])
        Physics3D.b3Array_Destroy(&w.pointee.sensorEndEvents[1])
        Physics3D.b3Array_Destroy(&w.pointee.contactEndEvents[0])
        Physics3D.b3Array_Destroy(&w.pointee.contactEndEvents[1])

        Physics3D.b3DestroyIdPool(&w.pointee.bodyIdPool)
        Physics3D.b3DestroyIdPool(&w.pointee.solverSetIdPool)
        Physics3D.b3DestroyIdPool(&w.pointee.contactIdPool)
        Physics3D.b3DestroyIdPool(&w.pointee.shapeIdPool)

        Physics3D.b3DestroyBroadPhase(&w.pointee.broadPhase)

        for i in 0 ..< Int32(Physics3D.B3_MAX_MANIFOLDS) {
            Physics3D.b3DestroyBlockAllocator(&Physics3D.b3GetManifoldAllocator(w, i).pointee)
        }
        Physics3D.b3DestroyMutex(w.pointee.manifoldAllocatorMutex)
        Physics3D.b3DestroyStack(&w.pointee.stack)

        if inSlot {
            world.pointee = Physics3D.b3World()
        } else {
            world.deinitialize(count: 1)
            world.deallocate()
        }
        stepContext.deinitialize(count: 1)
        stepContext.deallocate()
        counter.deallocate()
    }

    var callbackCount: Int32 {
        counter.pointee
    }

    func setCallbacks(preSolve: Bool, customFilter: Bool) {
        world.pointee.preSolveFcn = nil
        if preSolve {
            world.pointee.preSolveFcn = { a, b, point, normal, context in testPreSolve(a, b, point, normal, context) }
        }
        world.pointee.preSolveContext = UnsafeMutableRawPointer(counter)
        world.pointee.customFilterFcn = nil
        if customFilter {
            world.pointee.customFilterFcn = { a, b, context in testCustomFilter(a, b, context) }
        }
        world.pointee.customFilterContext = UnsafeMutableRawPointer(counter)
    }

    func pushBody(_ body: Physics3D.b3Body) {
        Physics3D.b3Array_Push(&world.pointee.bodies, body)
    }

    func pushBodySim(_ setIndex: Int32, _ sim: Physics3D.b3BodySim) {
        Physics3D.b3Array_Push(&Physics3D.b3GetFixedSolverSets(world)[Int(setIndex)].bodySims, sim)
    }

    func pushShape(_ shape: Physics3D.b3Shape) {
        Physics3D.b3Array_Push(&world.pointee.shapes, shape)
        if shape.type == Physics3D.b3_compoundShape {
            world.pointee.compoundShapeCount += 1
        }
    }

    func pushSensor(_ shapeId: Int32) {
        var sensor = Physics3D.b3Sensor()
        sensor.shapeId = shapeId
        Physics3D.b3Array_Push(&world.pointee.sensors, sensor)
    }

    func createContact(_ shapeIdA: Int32, _ shapeIdB: Int32, _ childIndex: Int32) {
        let shapes = world.pointee.shapes.data!
        Physics3D.b3CreateContact(world, shapes + Int(shapeIdA), shapes + Int(shapeIdB), childIndex)
    }

    func destroyContact(_ contactId: Int32) {
        Physics3D.b3DestroyContact(world, world.pointee.contacts.data! + Int(contactId), false)
    }

    func updateContact(
        _ contactId: Int32, _ centerA: Physics3D.b3Vec3, _ xfA: Physics3D.b3WorldTransform, _ centerB: Physics3D.b3Vec3,
        _ xfB: Physics3D.b3WorldTransform, _ isFast: Bool
    ) -> Bool {
        let contact = world.pointee.contacts.data! + Int(contactId)
        let shapes = world.pointee.shapes.data!
        let shapeA = shapes + Int(contact.pointee.shapeIdA)
        let shapeB = shapes + Int(contact.pointee.shapeIdB)
        return Physics3D.b3UpdateContact(
            world, 0, contact, shapeA, centerA, xfA, shapeB, centerB, xfB, isFast, world.pointee.taskContexts.data![0].arena
        )
    }

    func containsPair(_ key: UInt64) -> Bool {
        Physics3D.b3ContainsKey(world.pointee.broadPhase.pairSet, key)
    }

    func createProxy(_ type: Int32, _ aabb: Physics3D.b3AABB, _ categoryBits: UInt64, _ shapeIndex: Int32, _ force: Bool) -> Int32 {
        Physics3D.b3BroadPhase_CreateProxy(
            &world.pointee.broadPhase, Physics3D.b3BodyType(rawValue: UInt32(type)), aabb, categoryBits, shapeIndex, force
        )
    }

    func destroyProxy(_ key: Int32) {
        Physics3D.b3BroadPhase_DestroyProxy(&world.pointee.broadPhase, key)
    }

    func moveProxy(_ key: Int32, _ aabb: Physics3D.b3AABB) {
        Physics3D.b3BroadPhase_MoveProxy(&world.pointee.broadPhase, key, aabb)
    }

    func testOverlap(_ keyA: Int32, _ keyB: Int32) -> Bool {
        Physics3D.b3BroadPhase_TestOverlap(world.pointee.broadPhase, keyA, keyB)
    }

    func shapeIndex(_ key: Int32) -> Int32 {
        Physics3D.b3BroadPhase_GetShapeIndex(&world.pointee.broadPhase, key)
    }

    func updatePairs() -> Bool {
        let updated = Physics3D.b3BeginPairs(world)
        if updated {
            Physics3D.b3StageSelfPairs(world)
            Physics3D.b3EndPairs(world)
        }
        return updated
    }

    func updateSensors() {
        Physics3D.b3BeginSensors(world)
        Physics3D.b3EndSensors(world)
    }

    func destroySensor(_ shapeId: Int32) {
        Physics3D.b3DestroySensor(world, world.pointee.shapes.data! + Int(shapeId))
    }
}

// MARK: Scenes

/// Shapes of every type on bodies of every type, in poses that overlap, with the
/// blobs they point to kept alive. Hulls, meshes and height fields are Box3D's
/// blobs, read by both; a compound is baked by each library, so a shape has its
/// compound pointer for each side.
final class ContactScene {
    var bodies: [Physics3D.b3Body] = []
    var transforms: [Physics3D.b3WorldTransform] = []
    var localCenters: [Physics3D.b3Vec3] = []
    /// The shapes as Physics3D's world holds them.
    var shapes: [Physics3D.b3Shape] = []
    /// Box3D's compound for each compound shape.
    var cCompounds: [Int: UnsafePointer<Physics3D.b3CompoundData>] = [:]
    var names: [String] = []

    private var hulls: [ContactHull] = []
    private var meshes: [ContactMesh] = []
    private var heightFields: [ContactHeightField] = []
    private var compounds: [CompoundFixture] = []
    private var materialBuffers: [UnsafeMutablePointer<Physics3D.b3SurfaceMaterial>] = []

    deinit {
        materialBuffers.forEach { $0.deallocate() }
    }

    /// The shape as Box3D's world holds it.
    func cShape(_ index: Int) -> Physics3D.b3Shape {
        var shape = shapes[index]
        if let compound = cCompounds[index] {
            shape.compound = compound
        }
        return shape
    }

    func childCount(_ index: Int) -> Int32 {
        let shape = shapes[index]
        if shape.type == Physics3D.b3_compoundShape {
            let c = shape.compound!.pointee
            return c.capsuleCount + c.hullCount + c.meshCount + c.sphereCount
        }
        return 1
    }

    private func materials(_ r: inout Random, _ count: Int32) -> UnsafeMutablePointer<Physics3D.b3SurfaceMaterial> {
        let buffer = UnsafeMutablePointer<Physics3D.b3SurfaceMaterial>.allocate(capacity: Int(count))
        for i in 0 ..< Int(count) {
            buffer[i] = r.material()
        }
        materialBuffers.append(buffer)
        return buffer
    }

    /// A body of the type, in its set, at the transform. A sleeping body is in the first
    /// sleeping set, which the world doesn't hold: only contacts read its set index.
    @discardableResult
    func addBody(
        _ r: inout Random, _ type: Physics3D.b3BodyType, _ transform: Physics3D.b3WorldTransform, sleeping: Bool = false, disabled: Bool = false
    ) -> Int32 {
        var body = Physics3D.b3Body()
        body.id = Int32(bodies.count)
        body.type = type
        body.setIndex = type == Physics3D.b3_staticBody ? Physics3D.b3_staticSet : (sleeping ? Physics3D.b3_firstSleepingSet : Physics3D.b3_awakeSet)
        if disabled {
            body.setIndex = Physics3D.b3_disabledSet
        }
        body.localIndex = Int32(bodies.filter { $0.setIndex == body.setIndex }.count)
        body.headContactKey = Physics3D.B3_NULL_INDEX
        body.headShapeId = Physics3D.B3_NULL_INDEX
        body.headChainId = Physics3D.B3_NULL_INDEX
        body.headJointKey = Physics3D.B3_NULL_INDEX
        body.islandId = Physics3D.B3_NULL_INDEX
        body.islandIndex = Physics3D.B3_NULL_INDEX
        body.bodyMoveIndex = Physics3D.B3_NULL_INDEX
        body.flags = r.int(0 ... 3) > 0 ? Physics3D.b3_enableContactRecycling : 0
        body.generation = UInt16(r.int(0 ... 100))
        bodies.append(body)
        transforms.append(transform)
        localCenters.append(r.int(0 ... 2) == 0 ? Physics3D.b3Vec3() : r.vec3(-0.3 ... 0.3))
        return body.id
    }

    /// The body sim of each body, for the solver sets.
    func bodySim(_ index: Int) -> Physics3D.b3BodySim {
        var sim = Physics3D.b3BodySim()
        sim.transform = transforms[index]
        sim.localCenter = localCenters[index]
        sim.center = Physics3D.b3TransformWorldPoint(transforms[index], localCenters[index])
        sim.center0 = sim.center
        sim.rotation0 = transforms[index].q
        sim.bodyId = Int32(index)
        return sim
    }

    /// A shape of the type on the body: geometry, materials and flags at random.
    @discardableResult
    func addShape(_ r: inout Random, _ type: Physics3D.b3ShapeType, _ bodyId: Int32) -> Int32? {
        var shape = Physics3D.b3Shape()
        shape.id = Int32(shapes.count)
        shape.bodyId = bodyId
        shape.prevShapeId = Physics3D.B3_NULL_INDEX
        shape.nextShapeId = Physics3D.B3_NULL_INDEX
        shape.sensorIndex = Physics3D.B3_NULL_INDEX
        shape.proxyKey = Physics3D.B3_NULL_INDEX
        shape.type = type
        shape.flags = UInt8(truncatingIfNeeded: r.int(0 ... 255))
        shape.generation = UInt16(r.int(0 ... 1000))
        shape.filter = Physics3D.b3Filter(categoryBits: 1, maskBits: UInt64.max, groupIndex: 0)
        shape.material = r.material()
        shape.materialCount = 1
        var name = ""

        switch type {
        case Physics3D.b3_capsuleShape:
            shape.capsule = r.capsule()
            name = "capsule"
        case Physics3D.b3_sphereShape:
            shape.sphere = r.sphere()
            name = "sphere"
        case Physics3D.b3_hullShape:
            let hull = r.contactHull()
            hulls.append(hull)
            shape.hull = hull.swift
            name = "hull \(hull.name)"
        case Physics3D.b3_meshShape:
            let mesh = r.contactMesh()
            meshes.append(mesh)
            shape.mesh = mesh.swiftMesh(r.meshScale())
            let count = Int32(r.int(1 ... 4))
            if count > 1 {
                shape.materialCount = count
                shape.materials = materials(&r, count)
            }
            name = "mesh \(mesh.name)"
        case Physics3D.b3_heightShape:
            let hf = r.contactHeightField()
            heightFields.append(hf)
            shape.heightField = hf.swiftData
            let count = Int32(r.int(1 ... 4))
            if count > 1 {
                shape.materialCount = count
                shape.materials = materials(&r, count)
            }
            name = "height field \(hf.name)"
        default:
            let fixture = CompoundFixture(&r)
            guard fixture.poolsAgree, let ours = fixture.ours, let theirs = fixture.theirs else {
                return nil
            }
            compounds.append(fixture)
            shape.compound = UnsafePointer(ours)
            cCompounds[shapes.count] = UnsafeRawPointer(theirs).assumingMemoryBound(to: Physics3D.b3CompoundData.self)
            let count = ours.pointee.materialCount
            if count > 0, let source = Physics3D.b3GetCompoundMaterials(ours) {
                let buffer = UnsafeMutablePointer<Physics3D.b3SurfaceMaterial>.allocate(capacity: Int(count))
                buffer.update(from: source, count: Int(count))
                materialBuffers.append(buffer)
                shape.materials = buffer
                shape.materialCount = count
            }
            name = "compound of \(fixture.childCount)"
        }

        shape.localCentroid = Physics3D.b3GetShapeCentroid(shape)
        let xf = Physics3D.b3ToRelativeTransform(transforms[Int(bodyId)], Physics3D.b3Pos())
        shape.aabb = Physics3D.b3ComputeShapeAABB(shape, xf)
        shapes.append(shape)
        names.append(name)
        return shape.id
    }

    /// Moves a body: its transform, its body sim in both worlds, its shapes' boxes and
    /// (when they have one) their proxies.
    func moveBody(_ index: Int, _ transform: Physics3D.b3WorldTransform, _ worlds: [any ContactWorld]) {
        transforms[index] = transform
        let body = bodies[index]
        let xf = Physics3D.b3ToRelativeTransform(transform, Physics3D.b3Pos())
        for world in worlds {
            if body.setIndex < Physics3D.b3_firstSleepingSet {
                let sims = Physics3D.b3GetFixedSolverSets(world.world)[Int(body.setIndex)].bodySims.data!
                sims[Int(body.localIndex)].transform = transform
                sims[Int(body.localIndex)].center = Physics3D.b3TransformWorldPoint(transform, localCenters[index])
            }
        }
        for i in 0 ..< shapes.count where shapes[i].bodyId == Int32(index) {
            let box = Physics3D.b3ComputeShapeAABB(shapes[i], xf)
            shapes[i].aabb = box
            for world in worlds {
                let shape = world.world.pointee.shapes.data! + i
                shape.pointee.aabb = box
                if shape.pointee.proxyKey != Physics3D.B3_NULL_INDEX {
                    world.moveProxy(shape.pointee.proxyKey, box)
                }
            }
        }
    }

    /// The world AABB of the big shapes (meshes, height fields and compounds), where the small ones go.
    func region() -> Physics3D.b3AABB? {
        var box: Physics3D.b3AABB?
        for shape in shapes where Physics3D.b3IsConvex(shape.type) == false {
            box = box.map { Physics3D.b3AABB_Union($0, shape.aabb) } ?? shape.aabb
        }
        return box
    }

    /// Pushes the bodies, body sims and shapes into a world.
    func fill(_ world: any ContactWorld, c: Bool) {
        for (i, body) in bodies.enumerated() {
            world.pushBody(body)
            if body.setIndex < Physics3D.b3_firstSleepingSet {
                world.pushBodySim(body.setIndex, bodySim(i))
            }
        }
        for i in 0 ..< shapes.count {
            world.pushShape(c ? cShape(i) : shapes[i])
        }
    }
}

extension Random {

    /// A random point in the box.
    mutating func point(in box: Physics3D.b3AABB) -> Physics3D.b3Vec3 {
        Physics3D.b3Vec3(
            x: float(box.lowerBound.x ... max(box.lowerBound.x, box.upperBound.x)),
            y: float(box.lowerBound.y ... max(box.lowerBound.y, box.upperBound.y)),
            z: float(box.lowerBound.z ... max(box.lowerBound.z, box.upperBound.z))
        )
    }

    /// A world transform, offset far from the origin sometimes.
    mutating func worldTransform(_ p: Physics3D.b3Vec3, _ offset: Physics3D.b3Pos) -> Physics3D.b3WorldTransform {
        var xf = Physics3D.b3WorldTransform()
        xf.p = Physics3D.b3Pos(x: offset.x + p.x, y: offset.y + p.y, z: offset.z + p.z)
        xf.q = quat()
        return xf
    }
}

// MARK: Comparison

/// Collects the differences between the two worlds.
struct ContactWorldDiff {
    var mismatches: [String] = []

    mutating func expect(_ condition: Bool, _ message: @autoclosure () -> String) {
        if condition == false && mismatches.count < 20 {
            mismatches.append(message())
        }
    }

    /// Their contacts, field by field, with their manifolds and triangle caches; their
    /// bodies' contact lists, the sets' contact indices, the pair sets, the end events
    /// and the counters.
    mutating func compare(_ step: String, _ ours: UnsafeMutablePointer<Physics3D.b3World>, _ theirs: UnsafeMutablePointer<Physics3D.b3World>) {
        let a = ours.pointee
        let b = theirs.pointee

        expect(a.contacts.count == b.contacts.count, "\(step): contact count \(a.contacts.count), C's \(b.contacts.count)")
        for i in 0 ..< Int(min(a.contacts.count, b.contacts.count)) {
            compareContact("\(step): contact \(i)", a.contacts.data! + i, b.contacts.data! + i)
        }

        expect(a.bodies.count == b.bodies.count, "\(step): body count")
        for i in 0 ..< Int(min(a.bodies.count, b.bodies.count)) {
            let x = a.bodies.data![i]
            let y = b.bodies.data![i]
            expect(
                x.headContactKey == y.headContactKey && x.contactCount == y.contactCount,
                "\(step): body \(i) contacts (\(x.headContactKey), \(x.contactCount)), C's (\(y.headContactKey), \(y.contactCount))"
            )
        }

        for s in 0 ..< 3 {
            let x = Physics3D.b3GetFixedSolverSets(ours)[s].contactIndices
            let y = Physics3D.b3GetFixedSolverSets(theirs)[s].contactIndices
            let xs = (0 ..< Int(x.count)).map { x.data![$0] }
            let ys = (0 ..< Int(y.count)).map { y.data![$0] }
            expect(xs == ys, "\(step): set \(s) contacts \(xs), C's \(ys)")
        }

        expect(a.broadPhase.pairSet.count == b.broadPhase.pairSet.count, "\(step): pair count \(a.broadPhase.pairSet.count), C's \(b.broadPhase.pairSet.count)")
        expect(a.contactIdPool.nextIndex == b.contactIdPool.nextIndex, "\(step): contact id pool")

        let ex = a.contactEndEvents[0]
        let ey = b.contactEndEvents[0]
        expect(ex.count == ey.count, "\(step): end event count \(ex.count), C's \(ey.count)")
        for i in 0 ..< Int(min(ex.count, ey.count)) {
            expect(sameWords(ex.data![i], ey.data![i]), "\(step): end event \(i) \(ex.data![i]), C's \(ey.data![i])")
        }

        let tx = a.taskContexts.data![0]
        let ty = b.taskContexts.data![0]
        expect(
            tx.satCallCount == ty.satCallCount && tx.satCacheHitCount == ty.satCacheHitCount,
            "\(step): SAT counts (\(tx.satCallCount), \(tx.satCacheHitCount)), C's (\(ty.satCallCount), \(ty.satCacheHitCount))"
        )
    }

    mutating func compareContact(_ step: String, _ x: UnsafeMutablePointer<Physics3D.b3Contact>, _ y: UnsafeMutablePointer<Physics3D.b3Contact>) {
        let a = x.pointee
        let b = y.pointee
        let ints = [a.setIndex, a.colorIndex, a.localIndex, a.shapeIdA, a.shapeIdB, a.childIndex, a.islandId, a.islandIndex, a.contactId,
                    a.encodedBodySimA, a.encodedBodySimB, a.manifoldCount]
        let cInts = [b.setIndex, b.colorIndex, b.localIndex, b.shapeIdA, b.shapeIdB, b.childIndex, b.islandId, b.islandIndex, b.contactId,
                     b.encodedBodySimA, b.encodedBodySimB, b.manifoldCount]
        expect(ints == cInts, "\(step): indices \(ints), C's \(cInts)")
        expect(sameWords(a.edges, b.edges), "\(step): edges \(a.edges), C's \(b.edges)")
        expect(a.flags == b.flags, "\(step): flags \(String(a.flags, radix: 16)), C's \(String(b.flags, radix: 16))")
        expect(a.generation == b.generation, "\(step): generation")
        expect(sameWords(a.cachedRotationA, b.cachedRotationA) && sameWords(a.cachedRotationB, b.cachedRotationB), "\(step): cached rotations")
        expect(sameWords(a.cachedRelativePose, b.cachedRelativePose), "\(step): cached pose \(a.cachedRelativePose), C's \(b.cachedRelativePose)")
        expect(same(a.friction, b.friction) && same(a.restitution, b.restitution), "\(step): friction \(a.friction) restitution \(a.restitution), C's \(b.friction) \(b.restitution)")
        expect(same(a.rollingResistance, b.rollingResistance), "\(step): rolling resistance \(a.rollingResistance), C's \(b.rollingResistance)")
        expect(sameWords(a.tangentVelocity, b.tangentVelocity), "\(step): tangent velocity \(a.tangentVelocity), C's \(b.tangentVelocity)")
        expect((a.manifolds == nil) == (b.manifolds == nil), "\(step): manifolds pointer")

        if a.manifoldCount == b.manifoldCount, let ma = a.manifolds, let mb = b.manifolds {
            for i in 0 ..< Int(a.manifoldCount) {
                if sameWords(ma[i], mb[i]) == false {
                    expect(false, "\(step): manifold \(i) \(ma[i]), C's \(mb[i])")
                    break
                }
            }
        }

        if a.contactId == Physics3D.B3_NULL_INDEX {
            return
        }

        if (a.flags & Physics3D.b3_simMeshContact) != 0 {
            let ca = x.meshContact.pointee
            let cb = y.meshContact.pointee
            expect(sameWords(ca.queryBounds, cb.queryBounds), "\(step): query bounds \(ca.queryBounds), C's \(cb.queryBounds)")
            expect(
                ca.triangleCache.count == cb.triangleCache.count && ca.triangleCache.capacity == cb.triangleCache.capacity,
                "\(step): triangle cache (\(ca.triangleCache.count), \(ca.triangleCache.capacity)), C's (\(cb.triangleCache.count), \(cb.triangleCache.capacity))"
            )
            if ca.triangleCache.count == cb.triangleCache.count {
                for i in 0 ..< Int(ca.triangleCache.count) where sameWords(ca.triangleCache.data![i], cb.triangleCache.data![i]) == false {
                    expect(false, "\(step): triangle cache \(i) \(ca.triangleCache.data![i]), C's \(cb.triangleCache.data![i])")
                    break
                }
            }
        } else {
            expect(sameWords(x.convexContact.pointee, y.convexContact.pointee), "\(step): contact cache \(x.convexContact.pointee), C's \(y.convexContact.pointee)")
        }
    }

    /// The two trees, field by field and node by node.
    mutating func compareTree(_ step: String, _ a: Physics3D.b3DynamicTree, _ b: Physics3D.b3DynamicTree) {
        let fields = [a.nodeEnd, a.nodeCapacity, a.pairFreeList, a.proxyCount, a.proxyCapacity, a.proxyFreeList, a.rebuildCapacity]
        let cFields = [b.nodeEnd, b.nodeCapacity, b.pairFreeList, b.proxyCount, b.proxyCapacity, b.proxyFreeList, b.rebuildCapacity]
        expect(fields == cFields, "\(step): tree \(fields), C's \(cFields)")
        expect(a.dfsOrdered == b.dfsOrdered && a.version == b.version, "\(step): tree dfs order or version")
        guard fields == cFields else {
            return
        }
        for i in 0 ..< Int(a.nodeEnd) {
            if sameWords(a.nodes![i], b.nodes![i]) == false || a.parents![i] != b.parents![i] {
                expect(false, "\(step): node \(i) \(a.nodes![i]), C's \(b.nodes![i])")
                return
            }
        }
        for i in 0 ..< Int(a.proxyCapacity) where sameWords(a.proxies![i], b.proxies![i]) == false {
            expect(false, "\(step): proxy \(i) \(a.proxies![i]), C's \(b.proxies![i])")
            return
        }
    }
}
