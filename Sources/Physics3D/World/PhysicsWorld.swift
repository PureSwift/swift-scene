//
//  PhysicsWorld.swift
//  Physics3D
//
//  Box3D's physics_world.c (lines 1-580 and 2094-4703), but for its queries,
//  which are in PhysicsWorld+Queries.swift: the hull database, the world
//  array's lookups, creating and destroying worlds, bounds, events, id
//  validation, the settings, counters and byte count, the explosion, the
//  static tree rebuild and validation. SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  Left out, as the phase 3 split says: the step (`b3World_Step`,
//  `b3World_BeginStep`, `b3World_ContinueStep` and their machinery, phase 4),
//  drawing (`b3World_Draw`, `DrawQueryCallback`: PhysicsWorld+Draw.swift), recording and
//  replay (`b3World_StartRecording`, `b3World_StopRecording`, every
//  `world->recording` branch and `B3_REC`), `b3World_DumpMemoryStats` (the
//  byte count is here, without its logging), timers and the built-in
//  scheduler: a world always takes C's serial task path, with one worker.
//
//  A `const T*` argument is a `T`, as in Physics2D. A tree query's C
//  callback and its `void* context` are a function of the same name taking
//  the context as an `UnsafeMutableRawPointer`, called from the tree's
//  closure.
//

// `b3World b3_worlds[B3_MAX_WORLDS]` is in PhysicsWorldTypes.swift.

/// physics_world.c's `b3_worldCount`: the number of worlds in use.
nonisolated(unsafe) var b3_worldCount = b3AtomicInt()

/// physics_world.c's `b3_maxWorldCount`: the most worlds in use at once.
nonisolated(unsafe) var b3_maxWorldCount: Int32 = 0

// MARK: Hull database

/// hull.h's `b3HullMap`, as `world->hullDatabase` points to one.
@inline(__always)
private func b3GetHullDatabase(_ world: UnsafeMutablePointer<b3World>) -> UnsafeMutablePointer<b3HullMap> {
    world.pointee.hullDatabase!.assumingMemoryBound(to: b3HullMap.self)
}

func b3AddHullToDatabase(_ world: UnsafeMutablePointer<b3World>, _ src: UnsafePointer<b3HullData>) -> UnsafePointer<b3HullData> {
    let database = b3GetHullDatabase(world)

    // Compare by content to de-duplicate. Not trusting the hash.
    let itr = database.pointee.get(src)
    if b3HullMap.isEnd(itr) == false {
        // Bump reference count.
        database.pointee.setValue(itr, database.pointee.value(itr) + 1)
        return database.pointee.key(itr)
    }

    let clone = b3CloneHull(src)
    B3_ASSERT(clone != nil)

    // Start with reference count of 1.
    _ = database.pointee.insert(UnsafePointer(clone!), 1)
    return UnsafePointer(clone!)
}

func b3AddOwnedHullToDatabase(_ world: UnsafeMutablePointer<b3World>, _ owned: UnsafeMutablePointer<b3HullData>) -> UnsafePointer<b3HullData> {
    let database = b3GetHullDatabase(world)

    let itr = database.pointee.get(UnsafePointer(owned))
    if b3HullMap.isEnd(itr) == false {
        database.pointee.setValue(itr, database.pointee.value(itr) + 1)
        b3DestroyHull(owned)
        return database.pointee.key(itr)
    }

    // Take ownership of input hull.
    _ = database.pointee.insert(UnsafePointer(owned), 1)
    return UnsafePointer(owned)
}

func b3RemoveHullFromDatabase(_ world: UnsafeMutablePointer<b3World>, _ data: UnsafePointer<b3HullData>) {
    let database = b3GetHullDatabase(world)

    let itr = database.pointee.get(data)
    B3_ASSERT(b3HullMap.isEnd(itr) == false)

    let count = database.pointee.value(itr) - 1
    database.pointee.setValue(itr, count)
    if count == 0 {
        // Erase through the iterator we already have so the lookup runs once.
        let owned = UnsafeMutablePointer(mutating: database.pointee.key(itr))
        _ = database.pointee.eraseItr(itr)
        b3DestroyHull(owned)
    }
}

// MARK: World lookup

/// nil if the world is locked, as C's NULL.
func b3GetUnlockedWorldFromId(_ id: b3WorldId) -> UnsafeMutablePointer<b3World>? {
    B3_ASSERT(1 <= id.index1 && Int32(id.index1) <= B3_MAX_WORLDS)
    let world = b3_worlds + (Int(id.index1) - 1)
    B3_ASSERT(Int32(id.index1) == Int32(world.pointee.worldId) + 1)
    B3_ASSERT(id.generation == world.pointee.generation)

    // A world accessed from an id should not be locked
    if world.pointee.locked {
        B3_ASSERT(false)
        return nil
    }
    return world
}

func b3GetWorldFromId(_ id: b3WorldId) -> UnsafeMutablePointer<b3World> {
    B3_ASSERT(1 <= id.index1 && Int32(id.index1) <= B3_MAX_WORLDS)
    let world = b3_worlds + (Int(id.index1) - 1)
    B3_ASSERT(Int32(id.index1) == Int32(world.pointee.worldId) + 1)
    B3_ASSERT(id.generation == world.pointee.generation)
    return world
}

func b3GetWorld(_ index: Int32) -> UnsafeMutablePointer<b3World> {
    B3_ASSERT(0 <= index && index < B3_MAX_WORLDS)
    let world = b3_worlds + Int(index)
    B3_ASSERT(Int32(world.pointee.worldId) == index)
    return world
}

/// nil if the world is locked, as C's NULL.
func b3GetUnlockedWorld(_ index: Int32) -> UnsafeMutablePointer<b3World>? {
    B3_ASSERT(0 <= index && index < B3_MAX_WORLDS)
    let world = b3_worlds + Int(index)
    B3_ASSERT(Int32(world.pointee.worldId) == index)
    if world.pointee.locked {
        B3_ASSERT(false)
        return nil
    }

    return world
}

// MARK: Default callbacks

private func b3DefaultAddTaskFcn(
    _ task: b3TaskCallback?, _ taskContext: UnsafeMutableRawPointer?, _ userContext: UnsafeMutableRawPointer?, _ taskType: b3TaskType
) -> UnsafeMutableRawPointer? {
    task!(taskContext)
    return nil
}

private func b3DefaultFinishTaskFcn(_ userTask: UnsafeMutableRawPointer?, _ userContext: UnsafeMutableRawPointer?) {
}

private func b3DefaultFrictionCallback(_ frictionA: Float, _ materialA: UInt64, _ frictionB: Float, _ materialB: UInt64) -> Float {
    (frictionA * frictionB).squareRoot()
}

private func b3DefaultRestitutionCallback(_ restitutionA: Float, _ materialA: UInt64, _ restitutionB: Float, _ materialB: UInt64) -> Float {
    b3MaxFloat(restitutionA, restitutionB)
}

// MARK: Worker contexts

private func b3CreateWorkerContexts(_ world: UnsafeMutablePointer<b3World>) {
    b3Array_Resize(&world.pointee.taskContexts, world.pointee.workerCount)
    b3Array_MemZero(world.pointee.taskContexts)

    b3Array_Resize(&world.pointee.sensorTaskContexts, world.pointee.workerCount)
    b3Array_MemZero(world.pointee.sensorTaskContexts)

    var i: Int32 = 0
    while i < world.pointee.workerCount {
        let taskContext = world.pointee.taskContexts.data! + Int(i)
        taskContext.pointee.arena = b3CreateArena(128 * 1024)
        b3Array_Reserve(&taskContext.pointee.sensorHits, 8)
        b3Array_Reserve(&taskContext.pointee.pairKeys, 64)
        taskContext.pointee.contactStateBitSet = b3CreateBitSet(1024)
        taskContext.pointee.hitEventBitSet = b3CreateBitSet(1024)
        taskContext.pointee.hasHitEvents = false
        taskContext.pointee.jointStateBitSet = b3CreateBitSet(1024)
        taskContext.pointee.awakeIslandBitSet = b3CreateBitSet(256)
        taskContext.pointee.splitIslandId = B3_NULL_INDEX

        world.pointee.sensorTaskContexts.data![Int(i)].eventBits = b3CreateBitSet(128)
        i += 1
    }
}

private func b3DestroyWorkerContexts(_ world: UnsafeMutablePointer<b3World>) {
    var i: Int32 = 0
    while i < world.pointee.workerCount {
        let taskContext = world.pointee.taskContexts.data! + Int(i)
        b3DestroyArena(&taskContext.pointee.arena)
        b3Array_Destroy(&taskContext.pointee.sensorHits)
        b3Array_Destroy(&taskContext.pointee.pairKeys)
        b3DestroyBitSet(&taskContext.pointee.contactStateBitSet)
        b3DestroyBitSet(&taskContext.pointee.hitEventBitSet)
        b3DestroyBitSet(&taskContext.pointee.jointStateBitSet)
        b3DestroyBitSet(&taskContext.pointee.awakeIslandBitSet)

        b3DestroyBitSet(&world.pointee.sensorTaskContexts.data![Int(i)].eventBits)
        i += 1
    }

    b3Array_Destroy(&world.pointee.taskContexts)
    b3Array_Destroy(&world.pointee.sensorTaskContexts)
}

/// C's `memset( world, 0, sizeof( b3World ) )`.
@inline(__always)
private func b3ZeroWorld(_ world: UnsafeMutablePointer<b3World>) {
    let raw = UnsafeMutableRawPointer(world)
    raw.initializeMemory(as: UInt8.self, repeating: 0, count: MemoryLayout<b3World>.stride)
    _ = raw.bindMemory(to: b3World.self, capacity: 1)
}

// MARK: Worlds

/// Create a world for rigid body simulation. A world contains bodies, shapes, and constraints. You
/// make create up to 128 worlds. Each world is completely independent and may be simulated in
/// parallel.
/// @return the world id.
///
/// The task system isn't ported: the world takes C's serial path, with one
/// worker, whatever `workerCount`, `enqueueTask` and `finishTask` say.
public func b3CreateWorld(_ def: b3WorldDef) -> b3WorldId {
    B3_CHECK_DEF(def.internalValue)
    guard B3_CHECK_INPUT(b3IsValidVec3(def.gravity)) else { return b3WorldId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.restitutionThreshold)) else { return b3WorldId() }
    guard B3_CHECK_INPUT(def.restitutionIterations >= 0) else { return b3WorldId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.hitEventThreshold)) else { return b3WorldId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.contactHertz)) else { return b3WorldId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.contactDampingRatio)) else { return b3WorldId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.contactSpeed)) else { return b3WorldId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.maximumLinearSpeed) && def.maximumLinearSpeed > 0.0) else { return b3WorldId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.isotropicInertiaTolerance)) else { return b3WorldId() }

    B3_ASSERT(B3_LINEAR_SLOP <= B3_MESH_REST_OFFSET)
    B3_ASSERT(B3_MESH_REST_OFFSET < B3_SPECULATIVE_DISTANCE)

    var worldId = B3_NULL_INDEX
    var i: Int32 = 0
    while i < B3_MAX_WORLDS {
        if b3_worlds[Int(i)].inUse == false {
            worldId = i
            break
        }
        i += 1
    }

    if worldId == B3_NULL_INDEX {
        b3Log("B3_MAX_WORLDS exceeded!!!")
        B3_ASSERT(worldId != B3_NULL_INDEX)
        return b3WorldId()
    }

    let oldCount = b3AtomicFetchAddInt(&b3_worldCount, 1)
    b3_maxWorldCount = b3MaxInt(b3_maxWorldCount, oldCount + 1)

    b3InitializeContactRegisters()

    let world = b3_worlds + Int(worldId)
    let revision = world.pointee.generation

    b3ZeroWorld(world)

    world.pointee.simdWidth = b3GetSIMDWidth()

    world.pointee.worldId = UInt16(truncatingIfNeeded: worldId)
    world.pointee.generation = revision
    world.pointee.inUse = true

    world.pointee.stack = b3CreateStack(2048)

    i = 0
    while i < B3_MAX_MANIFOLDS {
        b3GetManifoldAllocator(world, i).pointee =
            b3CreateBlockAllocator((i + 1) * Int32(MemoryLayout<b3Manifold>.stride), 0)
        i += 1
    }
    world.pointee.manifoldAllocatorMutex = b3CreateMutex()

    b3CreateBroadPhase(&world.pointee.broadPhase, def.capacity)
    b3CreateGraph(&world.pointee.constraintGraph, 16)

    // pools
    world.pointee.bodyIdPool = b3CreateIdPool()

    let bodyCapacity = b3MaxInt(16, def.capacity.staticBodyCount + def.capacity.dynamicBodyCount)
    b3Array_Reserve(&world.pointee.bodies, bodyCapacity)
    b3Array_Reserve(&world.pointee.sleepingSets, 8)

    // add empty static, active, and disabled body sets
    world.pointee.solverSetIdPool = b3CreateIdPool()
    var set = b3SolverSet()

    // static set
    set.setIndex = b3AllocId(&world.pointee.solverSetIdPool)
    b3GetFixedSolverSets(world)[Int(set.setIndex)] = set
    b3Array_Reserve(&b3GetSolverSet(world, b3_staticSet).pointee.bodySims, b3MaxInt(16, def.capacity.staticBodyCount))
    B3_ASSERT(b3GetSolverSet(world, b3_staticSet).pointee.setIndex == b3_staticSet)

    // disabled set
    set.setIndex = b3AllocId(&world.pointee.solverSetIdPool)
    b3GetFixedSolverSets(world)[Int(set.setIndex)] = set
    B3_ASSERT(b3GetSolverSet(world, b3_disabledSet).pointee.setIndex == b3_disabledSet)

    // awake set
    set.setIndex = b3AllocId(&world.pointee.solverSetIdPool)
    b3GetFixedSolverSets(world)[Int(set.setIndex)] = set
    let awakeSet = b3GetSolverSet(world, b3_awakeSet)
    b3Array_Reserve(&awakeSet.pointee.bodySims, b3MaxInt(16, def.capacity.dynamicBodyCount))
    b3Array_Reserve(&awakeSet.pointee.bodyStates, b3MaxInt(16, def.capacity.dynamicBodyCount))
    b3Array_Reserve(&awakeSet.pointee.contactIndices, b3MaxInt(16, def.capacity.contactCount))
    B3_ASSERT(b3GetSolverSet(world, b3_awakeSet).pointee.setIndex == b3_awakeSet)

    world.pointee.shapeIdPool = b3CreateIdPool()

    let shapeCapacity = b3MaxInt(16, def.capacity.staticShapeCount + def.capacity.dynamicShapeCount)
    b3Array_Reserve(&world.pointee.shapes, shapeCapacity)
    b3Array_Reserve(&world.pointee.fatAABBs, shapeCapacity)

    let hullDatabase = b3Alloc(MemoryLayout<b3HullMap>.stride)!.bindMemory(to: b3HullMap.self, capacity: 1)
    hullDatabase.initialize(to: b3HullMap())
    world.pointee.hullDatabase = UnsafeMutableRawPointer(hullDatabase)

    world.pointee.names = b3CreateNameCache()

    world.pointee.contactIdPool = b3CreateIdPool()
    b3Array_Reserve(&world.pointee.contacts, b3MaxInt(16, def.capacity.contactCount))

    world.pointee.jointIdPool = b3CreateIdPool()
    b3Array_Reserve(&world.pointee.joints, 16)

    world.pointee.islandIdPool = b3CreateIdPool()
    b3Array_Reserve(&world.pointee.islands, b3MaxInt(16, def.capacity.dynamicBodyCount))

    b3Array_Reserve(&world.pointee.sensors, 4)

    b3Array_Reserve(&world.pointee.bodyMoveEvents, 4)
    b3Array_Reserve(&world.pointee.sensorBeginEvents, 4)
    b3Array_Reserve(&world.pointee.sensorEndEvents[0], 4)
    b3Array_Reserve(&world.pointee.sensorEndEvents[1], 4)
    b3Array_Reserve(&world.pointee.contactBeginEvents, 4)
    b3Array_Reserve(&world.pointee.contactEndEvents[0], 4)
    b3Array_Reserve(&world.pointee.contactEndEvents[1], 4)
    b3Array_Reserve(&world.pointee.contactHitEvents, 4)
    b3Array_Reserve(&world.pointee.jointEvents, 4)
    world.pointee.endEventArrayIndex = 0

    world.pointee.stepIndex = 0
    world.pointee.splitIslandId = B3_NULL_INDEX
    world.pointee.gravity = def.gravity
    world.pointee.hitEventThreshold = def.hitEventThreshold
    world.pointee.restitutionThreshold = def.restitutionThreshold
    world.pointee.restitutionIterations = b3ClampInt(def.restitutionIterations, 0, B3_MAX_RESTITUTION_ITERATIONS)
    world.pointee.enableRestitutionPropagation = def.enableRestitutionPropagation
    world.pointee.maxLinearSpeed = def.maximumLinearSpeed
    world.pointee.isotropicInertiaTolerance = b3ClampFloat(def.isotropicInertiaTolerance, 0.0, 1.0)
    world.pointee.contactSpeed = def.contactSpeed
    world.pointee.contactHertz = def.contactHertz
    world.pointee.contactDampingRatio = def.contactDampingRatio
    world.pointee.contactRecycleDistance = B3_CONTACT_RECYCLE_DISTANCE

    if def.frictionCallback == nil {
        world.pointee.frictionCallback = b3DefaultFrictionCallback
    } else {
        world.pointee.frictionCallback = def.frictionCallback
    }

    if def.restitutionCallback == nil {
        world.pointee.restitutionCallback = b3DefaultRestitutionCallback
    } else {
        world.pointee.restitutionCallback = def.restitutionCallback
    }

    world.pointee.enableSleep = def.enableSleep
    world.pointee.locked = false
    world.pointee.enableWarmStarting = true
    world.pointee.enableContinuous = def.enableContinuous
    world.pointee.enableSpeculative = true
    world.pointee.useScheduler = false
    world.pointee.userData = def.userData

    // C takes an external task system when the def supplies one, and its
    // built-in scheduler for a worker count above one. Neither is ported:
    // the world always takes C's serial fallback.

    // Serial fallback
    world.pointee.workerCount = 1
    world.pointee.enqueueTaskFcn = { task, taskContext, userContext, taskType in
        b3DefaultAddTaskFcn(task, taskContext, userContext, taskType)
    }
    world.pointee.finishTaskFcn = b3DefaultFinishTaskFcn
    world.pointee.userTaskContext = nil
    world.pointee.scheduler = nil

    b3CreateWorkerContexts(world)

    let stepContextByteCount = MemoryLayout<b3StepContext>.stride
    world.pointee.stepContext = b3AllocZero(stepContextByteCount)!.bindMemory(to: b3StepContext.self, capacity: 1)

    // C makes the step semaphores only without a finish task function, which
    // the serial path has.
    if world.pointee.finishTaskFcn == nil {
        world.pointee.stepContext!.pointee.batchSemaphore = b3CreateSemaphore(0)
        world.pointee.stepContext!.pointee.treeSemaphore = b3CreateSemaphore(0)
    }

    world.pointee.debugBodySet = b3CreateBitSet(256)
    world.pointee.debugJointSet = b3CreateBitSet(256)
    world.pointee.debugContactSet = b3CreateBitSet(256)
    world.pointee.debugIslandSet = b3CreateBitSet(256)
    world.pointee.createDebugShape = def.createDebugShape
    world.pointee.destroyDebugShape = def.destroyDebugShape
    world.pointee.userDebugShapeContext = def.userDebugShapeContext

    // add one to worldId so that 0 represents a null b3WorldId
    return b3WorldId(index1: UInt16(truncatingIfNeeded: worldId + 1), generation: world.pointee.generation)
}

/// Destroy a world
public func b3DestroyWorld(_ worldId: b3WorldId) {
    b3AtomicFetchAddInt(&b3_worldCount, -1)

    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return
    }

    world.pointee.locked = true

    // C detaches a recording and destroys the scheduler here; neither is ported.

    if let stepContext = world.pointee.stepContext, stepContext.pointee.batchSemaphore != nil {
        b3DestroySemaphore(stepContext.pointee.batchSemaphore)
        b3DestroySemaphore(stepContext.pointee.treeSemaphore)
    }

    b3Free(UnsafeMutableRawPointer(world.pointee.stepContext), MemoryLayout<b3StepContext>.stride)
    world.pointee.stepContext = nil

    b3DestroyBitSet(&world.pointee.debugBodySet)
    b3DestroyBitSet(&world.pointee.debugJointSet)
    b3DestroyBitSet(&world.pointee.debugContactSet)
    b3DestroyBitSet(&world.pointee.debugIslandSet)

    b3DestroyWorkerContexts(world)

    b3Array_Destroy(&world.pointee.bodyMoveEvents)
    b3Array_Destroy(&world.pointee.sensorBeginEvents)
    b3Array_Destroy(&world.pointee.sensorEndEvents[0])
    b3Array_Destroy(&world.pointee.sensorEndEvents[1])
    b3Array_Destroy(&world.pointee.contactBeginEvents)
    b3Array_Destroy(&world.pointee.contactEndEvents[0])
    b3Array_Destroy(&world.pointee.contactEndEvents[1])
    b3Array_Destroy(&world.pointee.contactHitEvents)
    b3Array_Destroy(&world.pointee.jointEvents)

    let sensorCount = world.pointee.sensors.count
    var i: Int32 = 0
    while i < sensorCount {
        let sensor = world.pointee.sensors.data! + Int(i)
        b3Array_Destroy(&sensor.pointee.hits)
        b3Array_Destroy(&sensor.pointee.overlaps1)
        b3Array_Destroy(&sensor.pointee.overlaps2)
        i += 1
    }

    b3Array_Destroy(&world.pointee.sensors)
    b3Array_Destroy(&world.pointee.bodies)

    let shapeCapacity = world.pointee.shapes.count
    i = 0
    while i < shapeCapacity {
        let shape = world.pointee.shapes.data! + Int(i)
        if shape.pointee.id != B3_NULL_INDEX {
            b3DestroyShapeAllocations(world, shape)
        }
        i += 1
    }

    let contactCapacity = world.pointee.contacts.count
    i = 0
    while i < contactCapacity {
        let contact = world.pointee.contacts.data! + Int(i)
        if contact.pointee.contactId != B3_NULL_INDEX {
            if (contact.pointee.flags & b3_simMeshContact) != 0 {
                b3Array_Destroy(&contact.meshContact.pointee.triangleCache)
            }
        }
        i += 1
    }

    // Destroying every shape above released all hull references, so the database is empty.
    let hullDatabase = b3GetHullDatabase(world)
    B3_ASSERT(hullDatabase.pointee.size() == 0)
    hullDatabase.pointee.cleanup()
    b3Free(world.pointee.hullDatabase, MemoryLayout<b3HullMap>.stride)
    world.pointee.hullDatabase = nil

    b3DestroyNameCache(&world.pointee.names)

    b3Array_Destroy(&world.pointee.shapes)
    b3Array_Destroy(&world.pointee.fatAABBs)
    b3Array_Destroy(&world.pointee.contacts)
    b3Array_Destroy(&world.pointee.joints)

    i = 0
    while i < world.pointee.islands.count {
        let island = world.pointee.islands.data! + Int(i)
        b3Array_Destroy(&island.pointee.bodies)
        b3Array_Destroy(&island.pointee.contacts)
        b3Array_Destroy(&island.pointee.joints)
        i += 1
    }
    b3Array_Destroy(&world.pointee.islands)

    // Destroy solver sets
    let setCapacity = b3GetSolverSetCount(world)
    i = 0
    while i < setCapacity {
        let set = b3GetSolverSet(world, i)
        if set.pointee.setIndex != B3_NULL_INDEX {
            b3DestroySolverSet(world, i)
        }
        i += 1
    }

    b3Array_Destroy(&world.pointee.sleepingSets)

    b3DestroyGraph(&world.pointee.constraintGraph)
    b3DestroyBroadPhase(&world.pointee.broadPhase)

    b3DestroyIdPool(&world.pointee.bodyIdPool)
    b3DestroyIdPool(&world.pointee.shapeIdPool)
    b3DestroyIdPool(&world.pointee.contactIdPool)
    b3DestroyIdPool(&world.pointee.jointIdPool)
    b3DestroyIdPool(&world.pointee.islandIdPool)
    b3DestroyIdPool(&world.pointee.solverSetIdPool)

    i = 0
    while i < B3_MAX_MANIFOLDS {
        b3DestroyBlockAllocator(&b3GetManifoldAllocator(world, i).pointee)
        i += 1
    }
    b3DestroyMutex(world.pointee.manifoldAllocatorMutex)

    b3DestroyStack(&world.pointee.stack)

    // Wipe world but preserve generation
    let generation = world.pointee.generation
    b3ZeroWorld(world)
    world.pointee.generation = generation &+ 1
}

/// The number of worlds in use.
public func b3GetWorldCount() -> Int32 {
    b3AtomicLoadInt(b3_worldCount)
}

/// The most worlds that have been in use at once.
public func b3GetMaxWorldCount() -> Int32 {
    b3_maxWorldCount
}

/// Get the world bounding box. This is the union of the root bounds of the broad-phase trees.
/// Returns an empty AABB if the world is locked or has no proxies.
public func b3World_GetBounds(_ worldId: b3WorldId) -> b3AABB {
    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return b3AABB()
    }

    var worldBounds = b3AABB()
    var haveBounds = false

    var i = 0
    while i < Int(b3_bodyTypeCount.rawValue) {
        let tree = world.pointee.broadPhase.trees[i]
        if b3DynamicTree_GetProxyCount(tree) == 0 {
            i += 1
            continue
        }

        let bounds = b3DynamicTree_GetRootBounds(tree)

        if haveBounds {
            worldBounds = b3AABB_Union(worldBounds, bounds)
        } else {
            worldBounds = bounds
            haveBounds = true
        }
        i += 1
    }

    return worldBounds
}

// MARK: Events

/// Get the body events for the current time step. The event data is transient. Do not store a
/// reference to this data.
public func b3World_GetBodyEvents(_ worldId: b3WorldId) -> b3BodyEvents {
    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return b3BodyEvents()
    }

    let count = world.pointee.bodyMoveEvents.count
    let events = b3BodyEvents(moveEvents: world.pointee.bodyMoveEvents.data, moveCount: count)
    return events
}

/// Get sensor events for the current time step. The event data is transient. Do not store a
/// reference to this data.
public func b3World_GetSensorEvents(_ worldId: b3WorldId) -> b3SensorEvents {
    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return b3SensorEvents()
    }

    // Careful to use previous buffer
    let endEventArrayIndex = Int(1 - world.pointee.endEventArrayIndex)

    let beginCount = world.pointee.sensorBeginEvents.count
    let endCount = world.pointee.sensorEndEvents[endEventArrayIndex].count

    let events = b3SensorEvents(
        beginEvents: world.pointee.sensorBeginEvents.data,
        endEvents: world.pointee.sensorEndEvents[endEventArrayIndex].data,
        beginCount: beginCount,
        endCount: endCount
    )
    return events
}

/// Get contact events for this current time step. The event data is transient. Do not store a
/// reference to this data.
public func b3World_GetContactEvents(_ worldId: b3WorldId) -> b3ContactEvents {
    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return b3ContactEvents()
    }

    // Careful to use previous buffer
    let endEventArrayIndex = Int(1 - world.pointee.endEventArrayIndex)

    let beginCount = world.pointee.contactBeginEvents.count
    let endCount = world.pointee.contactEndEvents[endEventArrayIndex].count
    let hitCount = world.pointee.contactHitEvents.count

    let events = b3ContactEvents(
        beginEvents: world.pointee.contactBeginEvents.data,
        endEvents: world.pointee.contactEndEvents[endEventArrayIndex].data,
        hitEvents: world.pointee.contactHitEvents.data,
        beginCount: beginCount,
        endCount: endCount,
        hitCount: hitCount
    )

    return events
}

/// Get the joint events for the current time step. The event data is transient. Do not store a
/// reference to this data.
public func b3World_GetJointEvents(_ worldId: b3WorldId) -> b3JointEvents {
    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return b3JointEvents()
    }

    let count = world.pointee.jointEvents.count
    let events = b3JointEvents(jointEvents: world.pointee.jointEvents.data, count: count)
    return events
}

// MARK: Id validation

/// World id validation. Provides validation for up to 64K allocations.
public func b3World_IsValid(_ id: b3WorldId) -> Bool {
    if id.index1 < 1 || B3_MAX_WORLDS < Int32(id.index1) {
        return false
    }

    let world = b3_worlds + (Int(id.index1) - 1)

    if Int32(world.pointee.worldId) != Int32(id.index1) - 1 {
        // world is not allocated
        return false
    }

    return id.generation == world.pointee.generation
}

/// Body identifier validation. A valid body exists in a world and is non-null.
/// This can be used to detect orphaned ids. Provides validation for up to 64K allocations.
public func b3Body_IsValid(_ id: b3BodyId) -> Bool {
    if B3_MAX_WORLDS <= Int32(id.world0) {
        // invalid world
        return false
    }

    let world = b3_worlds + Int(id.world0)
    if world.pointee.worldId != id.world0 {
        // world is free
        return false
    }

    if id.index1 < 1 || world.pointee.bodies.count < id.index1 {
        // invalid index
        return false
    }

    let body = world.pointee.bodies.data! + Int(id.index1 - 1)
    if body.pointee.setIndex == B3_NULL_INDEX {
        // this was freed
        return false
    }

    B3_ASSERT(body.pointee.localIndex != B3_NULL_INDEX)

    if body.pointee.generation != id.generation {
        // this id is orphaned
        return false
    }

    return true
}

/// Shape identifier validation. Provides validation for up to 64K allocations.
public func b3Shape_IsValid(_ id: b3ShapeId) -> Bool {
    if B3_MAX_WORLDS <= Int32(id.world0) {
        return false
    }

    let world = b3_worlds + Int(id.world0)
    if world.pointee.worldId != id.world0 {
        // world is free
        return false
    }

    let shapeId = id.index1 - 1
    if shapeId < 0 || world.pointee.shapes.count <= shapeId {
        return false
    }

    let shape = world.pointee.shapes.data! + Int(shapeId)
    if shape.pointee.id == B3_NULL_INDEX {
        // shape is free
        return false
    }

    B3_ASSERT(shape.pointee.id == shapeId)

    return id.generation == shape.pointee.generation
}

/// Joint identifier validation. Provides validation for up to 64K allocations.
public func b3Joint_IsValid(_ id: b3JointId) -> Bool {
    if B3_MAX_WORLDS <= Int32(id.world0) {
        return false
    }

    let world = b3_worlds + Int(id.world0)
    if world.pointee.worldId != id.world0 {
        // world is free
        return false
    }

    let jointId = id.index1 - 1
    if jointId < 0 || world.pointee.joints.count <= jointId {
        return false
    }

    let joint = world.pointee.joints.data! + Int(jointId)
    if joint.pointee.jointId == B3_NULL_INDEX {
        // joint is free
        return false
    }

    B3_ASSERT(joint.pointee.jointId == jointId)

    return id.generation == joint.pointee.generation
}

/// Contact identifier validation. Provides validation for up to 2^32 allocations.
public func b3Contact_IsValid(_ id: b3ContactId) -> Bool {
    if B3_MAX_WORLDS <= Int32(id.world0) {
        return false
    }

    let world = b3_worlds + Int(id.world0)
    if world.pointee.worldId != id.world0 {
        // world is free
        return false
    }

    let contactId = id.index1 - 1
    if contactId < 0 || world.pointee.contacts.count <= contactId {
        return false
    }

    let contact = world.pointee.contacts.data! + Int(contactId)
    if contact.pointee.contactId == B3_NULL_INDEX {
        // contact is free
        return false
    }

    B3_ASSERT(contact.pointee.contactId == contactId)

    return id.generation == contact.pointee.generation
}

// MARK: Settings

/// Enable/disable sleep. If your application does not need sleeping, you can gain some performance
/// by disabling sleep completely at the world level.
/// @see b3WorldDef
public func b3World_EnableSleeping(_ worldId: b3WorldId, _ flag: Bool) {
    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return
    }

    if flag == world.pointee.enableSleep {
        return
    }

    world.pointee.enableSleep = flag

    if flag == false {
        let setCount = b3GetSolverSetCount(world)
        var i = b3_firstSleepingSet
        while i < setCount {
            let set = b3GetSolverSet(world, i)
            if set.pointee.bodySims.count > 0 {
                b3WakeSolverSet(world, i)
            }
            i += 1
        }
    }
}

/// Is body sleeping enabled?
public func b3World_IsSleepingEnabled(_ worldId: b3WorldId) -> Bool {
    let world = b3GetWorldFromId(worldId)
    return world.pointee.enableSleep
}

/// Enable/disable constraint warm starting. Advanced feature for testing. Disabling warm starting
/// greatly reduces stability and provides no performance gain.
public func b3World_EnableWarmStarting(_ worldId: b3WorldId, _ flag: Bool) {
    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return
    }

    world.pointee.enableWarmStarting = flag
}

/// Is constraint warm starting enabled?
public func b3World_IsWarmStartingEnabled(_ worldId: b3WorldId) -> Bool {
    let world = b3GetWorldFromId(worldId)
    return world.pointee.enableWarmStarting
}

/// Force the solver to use the SSE2 width (4) on AVX2 hardware, for cross-platform determinism.
public func b3World_EnableSSE2Fallback(_ worldId: b3WorldId, _ flag: Bool) {
    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return
    }

    world.pointee.simdWidth = flag ? 4 : b3GetSIMDWidth()
}

/// Get the number of awake bodies.
public func b3World_GetAwakeBodyCount(_ worldId: b3WorldId) -> Int32 {
    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return 0
    }
    let awakeSet = b3GetSolverSet(world, b3_awakeSet)
    return awakeSet.pointee.bodySims.count
}

/// Enable/disable continuous collision between dynamic and static bodies. Generally you should keep
/// continuous collision enabled to prevent fast moving objects from going through static objects.
/// The performance gain from disabling continuous collision is minor.
/// @see b3WorldDef
public func b3World_EnableContinuous(_ worldId: b3WorldId, _ flag: Bool) {
    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return
    }

    world.pointee.enableContinuous = flag
}

/// Is continuous collision enabled?
public func b3World_IsContinuousEnabled(_ worldId: b3WorldId) -> Bool {
    let world = b3GetWorldFromId(worldId)
    return world.pointee.enableContinuous
}

/// Adjust the restitution threshold. It is recommended not to make this value very small because
/// it will prevent bodies from sleeping. Usually in meters per second.
/// @see b3WorldDef
public func b3World_SetRestitutionThreshold(_ worldId: b3WorldId, _ value: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(value)) else { return }

    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return
    }

    world.pointee.restitutionThreshold = b3ClampFloat(value, 0.0, FLT_MAX)
}

/// Get the the restitution speed threshold. Usually in meters per second.
public func b3World_GetRestitutionThreshold(_ worldId: b3WorldId) -> Float {
    let world = b3GetWorldFromId(worldId)
    return world.pointee.restitutionThreshold
}

/// Set the number of restitution solver iterations.
/// @see B3_MAX_RESTITUTION_ITERATIONS
public func b3World_SetRestitutionIterations(_ worldId: b3WorldId, _ iterations: Int32) {
    guard B3_CHECK_INPUT(iterations >= 0) else { return }

    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return
    }

    let iterations = b3ClampInt(iterations, 0, B3_MAX_RESTITUTION_ITERATIONS)
    if iterations == world.pointee.restitutionIterations {
        return
    }

    world.pointee.restitutionIterations = iterations
}

/// Get the number of restitution solver iterations.
public func b3World_GetRestitutionIterations(_ worldId: b3WorldId) -> Int32 {
    let world = b3GetWorldFromId(worldId)
    return world.pointee.restitutionIterations
}

/// Enable full contact propagation in the restitution solver. Expensive. (Experimental)
public func b3World_EnableRestitutionPropagation(_ worldId: b3WorldId, _ flag: Bool) {
    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return
    }

    if flag == world.pointee.enableRestitutionPropagation {
        return
    }

    world.pointee.enableRestitutionPropagation = flag
}

/// Is restitution propagation enabled?
public func b3World_IsRestitutionPropagationEnabled(_ worldId: b3WorldId) -> Bool {
    let world = b3GetWorldFromId(worldId)
    return world.pointee.enableRestitutionPropagation
}

/// Adjust the hit event threshold. This controls the collision speed needed to generate a
/// b3ContactHitEvent. Usually in meters per second.
/// @see b3WorldDef::hitEventThreshold
public func b3World_SetHitEventThreshold(_ worldId: b3WorldId, _ value: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(value)) else { return }

    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return
    }

    world.pointee.hitEventThreshold = b3ClampFloat(value, 0.0, FLT_MAX)
}

/// Get the the hit event speed threshold. Usually in meters per second.
public func b3World_GetHitEventThreshold(_ worldId: b3WorldId) -> Float {
    let world = b3GetWorldFromId(worldId)
    return world.pointee.hitEventThreshold
}

/// Adjust contact tuning parameters
/// @param worldId The world id
/// @param hertz The contact stiffness (cycles per second)
/// @param dampingRatio The contact bounciness with 1 being critical damping (non-dimensional)
/// @param contactSpeed The maximum contact constraint push out speed (meters per second)
/// @note Advanced feature
public func b3World_SetContactTuning(_ worldId: b3WorldId, _ hertz: Float, _ dampingRatio: Float, _ contactSpeed: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(hertz)) else { return }
    guard B3_CHECK_INPUT(b3IsValidFloat(dampingRatio)) else { return }
    guard B3_CHECK_INPUT(b3IsValidFloat(contactSpeed)) else { return }

    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return
    }

    world.pointee.contactHertz = b3ClampFloat(hertz, 0.0, FLT_MAX)
    world.pointee.contactDampingRatio = b3ClampFloat(dampingRatio, 0.0, FLT_MAX)
    world.pointee.contactSpeed = b3ClampFloat(contactSpeed, 0.0, FLT_MAX)
}

/// Set the contact recycle distance. Contacts within this distance keep their manifold between
/// steps. Zero disables recycling. Usually in meters.
public func b3World_SetContactRecycleDistance(_ worldId: b3WorldId, _ recycleDistance: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(recycleDistance)) else { return }

    let world = b3GetWorldFromId(worldId)
    B3_ASSERT(world.pointee.locked == false)
    if world.pointee.locked {
        return
    }

    world.pointee.contactRecycleDistance = b3ClampFloat(recycleDistance, 0.0, FLT_MAX)
}

/// Get the contact recycle distance.
public func b3World_GetContactRecycleDistance(_ worldId: b3WorldId) -> Float {
    let world = b3GetWorldFromId(worldId)
    return world.pointee.contactRecycleDistance
}

/// Set the maximum linear speed. Usually in m/s.
public func b3World_SetMaximumLinearSpeed(_ worldId: b3WorldId, _ maximumLinearSpeed: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(maximumLinearSpeed) && maximumLinearSpeed > 0.0) else { return }

    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return
    }

    world.pointee.maxLinearSpeed = maximumLinearSpeed
}

/// Get the maximum linear speed. Usually in m/s.
public func b3World_GetMaximumLinearSpeed(_ worldId: b3WorldId) -> Float {
    let world = b3GetWorldFromId(worldId)
    return world.pointee.maxLinearSpeed
}

/// Set the tolerance below which the inertia is treated as isotropic. Range is [0, 1].
public func b3World_SetIsotropicInertiaTolerance(_ worldId: b3WorldId, _ tolerance: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(tolerance)) else { return }

    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return
    }

    world.pointee.isotropicInertiaTolerance = b3ClampFloat(tolerance, 0.0, 1.0)
}

/// Get the isotropic inertia tolerance.
public func b3World_GetIsotropicInertiaTolerance(_ worldId: b3WorldId) -> Float {
    let world = b3GetWorldFromId(worldId)
    return world.pointee.isotropicInertiaTolerance
}

/// Get the current world performance profile. Timers aren't ported: every
/// time is zero.
public func b3World_GetProfile(_ worldId: b3WorldId) -> b3Profile {
    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return b3Profile()
    }
    return world.pointee.profile
}

/// Get the maximum capacity the world has needed, for b3WorldDef::capacity.
public func b3World_GetMaxCapacity(_ worldId: b3WorldId) -> b3Capacity {
    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return b3Capacity()
    }
    return world.pointee.maxCapacity
}

/// Set the user data pointer.
public func b3World_SetUserData(_ worldId: b3WorldId, _ userData: UnsafeMutableRawPointer?) {
    let world = b3GetWorldFromId(worldId)
    world.pointee.userData = userData
}

/// Get the user data pointer.
public func b3World_GetUserData(_ worldId: b3WorldId) -> UnsafeMutableRawPointer? {
    let world = b3GetWorldFromId(worldId)
    return world.pointee.userData
}

/// Set the friction callback. Passing NULL resets to default.
public func b3World_SetFrictionCallback(_ worldId: b3WorldId, _ callback: b3FrictionCallback?) {
    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return
    }

    world.pointee.frictionCallback = callback != nil ? callback : b3DefaultFrictionCallback
}

/// Set the restitution callback. Passing NULL resets to default.
public func b3World_SetRestitutionCallback(_ worldId: b3WorldId, _ callback: b3RestitutionCallback?) {
    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return
    }

    world.pointee.restitutionCallback = callback != nil ? callback : b3DefaultRestitutionCallback
}

/// Set the number of workers, clamped to [1, B3_MAX_WORKERS]. The scheduler
/// C switches to for more than one worker isn't ported: the world's tasks
/// still run inline, one after another, with one task context per worker.
public func b3World_SetWorkerCount(_ worldId: b3WorldId, _ count: Int32) {
    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return
    }

    let clampedCount = b3ClampInt(count, 1, B3_MAX_WORKERS)

    if clampedCount == world.pointee.workerCount {
        return
    }

    b3DestroyWorkerContexts(world)
    world.pointee.workerCount = clampedCount
    b3CreateWorkerContexts(world)
}

/// Get the number of workers.
public func b3World_GetWorkerCount(_ worldId: b3WorldId) -> Int32 {
    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return 0
    }

    return world.pointee.workerCount
}

// MARK: Counters

/// The bytes the world holds, as `b3World_DumpMemoryStats` sums them (without
/// its logging, as `b3Log` is a no-op).
private func b3GetWorldByteCount(_ world: UnsafeMutablePointer<b3World>, _ log: Bool) -> UInt64 {
    var total: UInt64 = 0

    // id pools
    let bodyIdBytes = b3GetIdBytes(world.pointee.bodyIdPool)
    let solverSetIdBytes = b3GetIdBytes(world.pointee.solverSetIdPool)
    let jointIdBytes = b3GetIdBytes(world.pointee.jointIdPool)
    let contactIdBytes = b3GetIdBytes(world.pointee.contactIdPool)
    let islandIdBytes = b3GetIdBytes(world.pointee.islandIdPool)
    let shapeIdBytes = b3GetIdBytes(world.pointee.shapeIdPool)
    total += UInt64(bodyIdBytes + solverSetIdBytes + jointIdBytes + contactIdBytes + islandIdBytes + shapeIdBytes)

    // Islands own per-island body/contact/joint link arrays
    var islandLinkBytes: Int32 = 0
    var i: Int32 = 0
    while i < world.pointee.islands.count {
        let island = world.pointee.islands.data! + Int(i)
        islandLinkBytes += b3Array_ByteCount(island.pointee.bodies)
        islandLinkBytes += b3Array_ByteCount(island.pointee.contacts)
        islandLinkBytes += b3Array_ByteCount(island.pointee.joints)
        i += 1
    }

    // world arrays
    let bodyArrayBytes = b3Array_ByteCount(world.pointee.bodies)
    let solverSetArrayBytes = b3Array_ByteCount(world.pointee.sleepingSets)
    let jointArrayBytes = b3Array_ByteCount(world.pointee.joints)
    let contactArrayBytes = b3Array_ByteCount(world.pointee.contacts)
    let islandArrayBytes = b3Array_ByteCount(world.pointee.islands)
    let shapeArrayBytes = b3Array_ByteCount(world.pointee.shapes)
    let sensorArrayBytes = b3Array_ByteCount(world.pointee.sensors)
    total += UInt64(
        bodyArrayBytes + solverSetArrayBytes + jointArrayBytes + contactArrayBytes + islandArrayBytes + islandLinkBytes
            + shapeArrayBytes + sensorArrayBytes
    )

    // Sensors own overlap tracking arrays. The sensor array is dense.
    var sensorOverlapBytes: Int32 = 0
    i = 0
    while i < world.pointee.sensors.count {
        let sensor = world.pointee.sensors.data! + Int(i)
        sensorOverlapBytes += b3Array_ByteCount(sensor.pointee.hits)
        sensorOverlapBytes += b3Array_ByteCount(sensor.pointee.overlaps1)
        sensorOverlapBytes += b3Array_ByteCount(sensor.pointee.overlaps2)
        i += 1
    }
    total += UInt64(sensorOverlapBytes)

    // Shared hull database. The map owns a combined bucket and metadata allocation
    // plus the small map struct. Each stored key is an owned clone sized by byteCount.
    let hullDatabase = b3GetHullDatabase(world)
    let hullMapBytes = UInt64(b3HullMapByteCount(hullDatabase))
    var hullDataBytes: UInt64 = 0
    var itr = hullDatabase.pointee.first()
    while b3HullMap.isEnd(itr) == false {
        hullDataBytes += UInt64(hullDatabase.pointee.key(itr).pointee.byteCount)
        itr = hullDatabase.pointee.next(itr)
    }
    total += hullMapBytes + hullDataBytes

    // broad-phase
    let staticTreeBytes = b3DynamicTree_GetByteCount(world.pointee.broadPhase.trees[Int(b3_staticBody.rawValue)])
    let kinematicTreeBytes = b3DynamicTree_GetByteCount(world.pointee.broadPhase.trees[Int(b3_kinematicBody.rawValue)])
    let dynamicTreeBytes = b3DynamicTree_GetByteCount(world.pointee.broadPhase.trees[Int(b3_dynamicBody.rawValue)])
    let pairSetBytes = b3GetHashSetBytes(world.pointee.broadPhase.pairSet)
    total += UInt64(staticTreeBytes + kinematicTreeBytes + dynamicTreeBytes + pairSetBytes)

    let stepContextBytes = Int32(MemoryLayout<b3StepContext>.stride)
    total += UInt64(stepContextBytes)

    // Manifold block allocators, one per manifold point count
    var manifoldBlockBytes: Int32 = 0
    i = 0
    while i < B3_MAX_MANIFOLDS {
        let allocator = b3GetManifoldAllocator(world, i)
        manifoldBlockBytes += b3Array_ByteCount(allocator.pointee.blocks)
        manifoldBlockBytes += allocator.pointee.blocks.count * B3_BLOCK_SIZE * allocator.pointee.elementSize
        i += 1
    }
    total += UInt64(manifoldBlockBytes)

    // solver sets
    var bodySimCapacity: Int32 = 0
    var bodyStateCapacity: Int32 = 0
    var jointSimCapacity: Int32 = 0
    var contactIndexCapacity: Int32 = 0
    var islandSimCapacity: Int32 = 0
    let solverSetCapacity = b3GetSolverSetCount(world)
    i = 0
    while i < solverSetCapacity {
        defer { i += 1 }

        let set = b3GetSolverSet(world, i)
        if set.pointee.setIndex == B3_NULL_INDEX {
            continue
        }

        bodySimCapacity += set.pointee.bodySims.capacity
        bodyStateCapacity += set.pointee.bodyStates.capacity
        jointSimCapacity += set.pointee.jointSims.capacity
        contactIndexCapacity += set.pointee.contactIndices.capacity
        islandSimCapacity += set.pointee.islandSims.capacity
    }

    let setBodySimBytes = bodySimCapacity * Int32(MemoryLayout<b3BodySim>.stride)
    let setBodyStateBytes = bodyStateCapacity * Int32(MemoryLayout<b3BodyState>.stride)
    let setJointSimBytes = jointSimCapacity * Int32(MemoryLayout<b3JointSim>.stride)
    let setContactSimBytes = contactIndexCapacity * Int32(MemoryLayout<Int32>.stride)
    let setIslandSimBytes = islandSimCapacity * Int32(MemoryLayout<b3IslandSim>.stride)
    total += UInt64(setBodySimBytes + setBodyStateBytes + setJointSimBytes + setContactSimBytes + setIslandSimBytes)

    // constraint graph
    var bodyBitSetBytes: Int32 = 0
    var graphContactBytes: Int32 = 0
    var graphJointSimBytes: Int32 = 0
    i = 0
    while i < B3_GRAPH_COLOR_COUNT {
        let c = world.pointee.constraintGraph.colors[Int(i)]
        bodyBitSetBytes += b3GetBitSetBytes(c.bodySet)
        graphContactBytes += b3Array_ByteCount(c.convexContacts) + b3Array_ByteCount(c.contacts)
        graphJointSimBytes += b3Array_ByteCount(c.jointSims)
        i += 1
    }
    total += UInt64(bodyBitSetBytes + graphJointSimBytes + graphContactBytes)

    // Per worker task storage and its bit sets
    var taskContextBytes = b3Array_ByteCount(world.pointee.taskContexts)
    i = 0
    while i < world.pointee.taskContexts.count {
        let taskContext = world.pointee.taskContexts.data! + Int(i)
        taskContextBytes += b3Array_ByteCount(taskContext.pointee.sensorHits)
        taskContextBytes += b3Array_ByteCount(taskContext.pointee.pairKeys)
        taskContextBytes += b3GetBitSetBytes(taskContext.pointee.contactStateBitSet)
        taskContextBytes += b3GetBitSetBytes(taskContext.pointee.jointStateBitSet)
        taskContextBytes += b3GetBitSetBytes(taskContext.pointee.hitEventBitSet)
        taskContextBytes += b3GetBitSetBytes(taskContext.pointee.awakeIslandBitSet)
        i += 1
    }

    var sensorTaskContextBytes = b3Array_ByteCount(world.pointee.sensorTaskContexts)
    i = 0
    while i < world.pointee.sensorTaskContexts.count {
        let taskContext = world.pointee.sensorTaskContexts.data! + Int(i)
        sensorTaskContextBytes += b3GetBitSetBytes(taskContext.pointee.eventBits)
        i += 1
    }
    total += UInt64(taskContextBytes + sensorTaskContextBytes)

    // Double buffered event arrays
    var eventBytes: Int32 = 0
    eventBytes += b3Array_ByteCount(world.pointee.bodyMoveEvents)
    eventBytes += b3Array_ByteCount(world.pointee.sensorBeginEvents)
    eventBytes += b3Array_ByteCount(world.pointee.contactBeginEvents)
    eventBytes += b3Array_ByteCount(world.pointee.sensorEndEvents[0])
    eventBytes += b3Array_ByteCount(world.pointee.sensorEndEvents[1])
    eventBytes += b3Array_ByteCount(world.pointee.contactEndEvents[0])
    eventBytes += b3Array_ByteCount(world.pointee.contactEndEvents[1])
    eventBytes += b3Array_ByteCount(world.pointee.contactHitEvents)
    eventBytes += b3Array_ByteCount(world.pointee.jointEvents)
    total += UInt64(eventBytes)

    // Debug draw bit sets
    var debugBytes: Int32 = 0
    debugBytes += b3GetBitSetBytes(world.pointee.debugBodySet)
    debugBytes += b3GetBitSetBytes(world.pointee.debugJointSet)
    debugBytes += b3GetBitSetBytes(world.pointee.debugContactSet)
    debugBytes += b3GetBitSetBytes(world.pointee.debugIslandSet)
    total += UInt64(debugBytes)

    // stack allocator
    total += UInt64(world.pointee.stack.capacity)

    return total
}

/// Get world counters and sizes
public func b3World_GetCounters(_ worldId: b3WorldId) -> b3Counters {
    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return b3Counters()
    }

    var s = b3Counters()
    s.bodyCount = b3GetIdCount(world.pointee.bodyIdPool)
    s.shapeCount = b3GetIdCount(world.pointee.shapeIdPool)
    s.contactCount = b3GetIdCount(world.pointee.contactIdPool)
    s.jointCount = b3GetIdCount(world.pointee.jointIdPool)
    s.islandCount = b3GetIdCount(world.pointee.islandIdPool)

    let staticTree = world.pointee.broadPhase.trees[Int(b3_staticBody.rawValue)]
    s.staticTreeHeight = b3DynamicTree_GetHeight(staticTree)

    let dynamicTree = world.pointee.broadPhase.trees[Int(b3_dynamicBody.rawValue)]
    let kinematicTree = world.pointee.broadPhase.trees[Int(b3_kinematicBody.rawValue)]
    s.treeHeight = b3MaxInt(b3DynamicTree_GetHeight(dynamicTree), b3DynamicTree_GetHeight(kinematicTree))

    s.satCallCount = world.pointee.satCallCount
    s.satCacheHitCount = world.pointee.satCacheHitCount
    s.manifoldCounts = world.pointee.manifoldCounts
    s.stackUsed = world.pointee.stack.maxAllocation
    s.byteCount = Int64(bitPattern: b3GetWorldByteCount(world, false))
    s.taskCount = world.pointee.stepContext!.pointee.taskCount
    s.enqueueCount = world.pointee.stepContext!.pointee.enqueueCount

    s.awakeContactCount = 0
    var i: Int32 = 0
    while i < B3_GRAPH_COLOR_COUNT {
        let color = world.pointee.constraintGraph.colors[Int(i)]
        let colorContactCount = color.convexContacts.count + color.contacts.count
        s.colorCounts[Int(i)] = colorContactCount + color.jointSims.count
        s.awakeContactCount += colorContactCount
        i += 1
    }
    s.awakeContactCount += b3GetSolverSet(world, b3_awakeSet).pointee.contactIndices.count

    s.recycledContactCount = 0
    s.arenaCapacity = 0
    s.distanceIterations = 0
    s.pushBackIterations = 0
    s.rootIterations = 0
    i = 0
    while i < world.pointee.workerCount {
        let taskContext = world.pointee.taskContexts.data! + Int(i)
        s.recycledContactCount += taskContext.pointee.recycledContactCount

        s.distanceIterations = b3MaxInt(s.distanceIterations, taskContext.pointee.distanceIterations)
        s.pushBackIterations = b3MaxInt(s.pushBackIterations, taskContext.pointee.pushBackIterations)
        s.rootIterations = b3MaxInt(s.rootIterations, taskContext.pointee.rootIterations)

        let peak = taskContext.pointee.arena.shared!.pointee.peakDemand
        if peak > s.arenaCapacity {
            s.arenaCapacity = peak
        }
        i += 1
    }

    return s
}

// MARK: Callbacks and gravity

/// Register the custom filter callback. This is optional.
public func b3World_SetCustomFilterCallback(_ worldId: b3WorldId, _ fcn: b3CustomFilterFcn?, _ context: UnsafeMutableRawPointer?) {
    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return
    }
    world.pointee.customFilterFcn = fcn
    world.pointee.customFilterContext = context
}

/// Register the pre-solve callback. This is optional.
public func b3World_SetPreSolveCallback(_ worldId: b3WorldId, _ fcn: b3PreSolveFcn?, _ context: UnsafeMutableRawPointer?) {
    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return
    }
    world.pointee.preSolveFcn = fcn
    world.pointee.preSolveContext = context
}

/// Set the gravity vector for the entire world. Box3D has no concept of an up direction and this
/// is left as a decision for the application. Usually in m/s^2.
/// @see b3WorldDef
public func b3World_SetGravity(_ worldId: b3WorldId, _ gravity: b3Vec3) {
    guard B3_CHECK_INPUT(b3IsValidVec3(gravity)) else { return }

    let world = b3GetWorldFromId(worldId)

    world.pointee.gravity = gravity
}

/// Get the gravity vector
public func b3World_GetGravity(_ worldId: b3WorldId) -> b3Vec3 {
    let world = b3GetWorldFromId(worldId)
    return world.pointee.gravity
}

// MARK: Explosion

private struct ExplosionContext {
    var world: UnsafeMutablePointer<b3World>
    var position: b3Pos
    var radius: Float
    var falloff: Float
    var impulsePerArea: Float
}

private func ExplosionCallback(_ proxyId: Int32, _ userData: UInt64, _ context: UnsafeMutableRawPointer?) -> Bool {
    let shapeId = Int32(truncatingIfNeeded: userData)
    let explosionContext = context!.assumingMemoryBound(to: ExplosionContext.self)
    let world = explosionContext.pointee.world

    let shape = b3Array_Get(world.pointee.shapes, shapeId)
    if shape.pointee.explosionScale == 0.0 {
        return true
    }

    let body = b3Array_Get(world.pointee.bodies, shape.pointee.bodyId)
    B3_ASSERT(body.pointee.type == b3_dynamicBody)

    let xf = b3GetBodyTransformQuick(world, body)

    // Re-center the explosion into the shape local frame so distance and direction stay precise
    // far from the origin. Everything below runs in that near-origin frame.
    var localPosition = b3InvTransformWorldPoint(xf, explosionContext.pointee.position)

    let output = withUnsafePointer(to: &localPosition) { localPosition in
        var input = b3DistanceInput()
        input.proxyA = b3MakeShapeProxy(shape)
        input.proxyB = b3ShapeProxy(points: localPosition, count: 1, radius: 0.0)
        input.transform = b3Transform_identity
        input.useRadii = true

        var cache = b3SimplexCache()
        return b3ShapeDistance(input, &cache, nil, 0)
    }

    let radius = explosionContext.pointee.radius
    let falloff = explosionContext.pointee.falloff
    if output.distance > radius + falloff {
        return true
    }

    _ = b3WakeBody(world, body)

    if body.pointee.setIndex != b3_awakeSet {
        return true
    }

    // Witness point is already in the body local query frame
    var closestPoint = output.pointA
    if output.distance == 0.0 {
        closestPoint = b3GetShapeCentroid(shape.pointee)
    }

    var direction = b3Sub(closestPoint, localPosition)
    if b3LengthSquared(direction) > 100.0 * FLT_EPSILON * FLT_EPSILON {
        direction = b3Normalize(direction)
    } else {
        direction = b3Vec3(x: 1.0, y: 0.0, z: 0.0)
    }

    let area = b3GetShapeProjectedArea(shape.pointee, direction)
    var scale: Float = 1.0
    if output.distance > radius && falloff > 0.0 {
        scale = b3ClampFloat((radius + falloff - output.distance) / falloff, 0.0, 1.0)
    }

    let magnitude = explosionContext.pointee.impulsePerArea * area * scale * shape.pointee.explosionScale
    let impulse = b3MulSV(magnitude, b3RotateVector(xf.q, direction))

    let localIndex = body.pointee.localIndex
    let set = b3GetSolverSet(world, b3_awakeSet)
    let state = b3Array_Get(set.pointee.bodyStates, localIndex)
    let bodySim = b3Array_Get(set.pointee.bodySims, localIndex)
    state.pointee.linearVelocity = b3MulAdd(state.pointee.linearVelocity, bodySim.pointee.invMass, impulse)

    // Lever arm from the center of mass to the closest point, rotated to world
    let r = b3RotateVector(xf.q, b3Sub(closestPoint, bodySim.pointee.localCenter))
    state.pointee.angularVelocity = b3Add(state.pointee.angularVelocity, b3MulMV(bodySim.pointee.invInertiaWorld, b3Cross(r, impulse)))

    return true
}

/// Apply a radial explosion
/// @param worldId The world id
/// @param explosionDef The explosion definition
public func b3World_Explode(_ worldId: b3WorldId, _ explosionDef: b3ExplosionDef) {
    let maskBits = explosionDef.maskBits
    let position = explosionDef.position
    let radius = explosionDef.radius
    let falloff = explosionDef.falloff
    let impulsePerArea = explosionDef.impulsePerArea

    guard B3_CHECK_INPUT(b3IsValidPosition(position)) else { return }
    guard B3_CHECK_INPUT(b3IsValidFloat(radius) && radius >= 0.0) else { return }
    guard B3_CHECK_INPUT(b3IsValidFloat(falloff) && falloff >= 0.0) else { return }
    guard B3_CHECK_INPUT(b3IsValidFloat(impulsePerArea)) else { return }

    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return
    }

    // Locked due to waking
    world.pointee.locked = true

    var explosionContext = ExplosionContext(
        world: world, position: position, radius: radius, falloff: falloff, impulsePerArea: impulsePerArea
    )

    // The broad-phase tree is float, so translate a local query box out to world with outward rounding
    let extent = radius + falloff
    let localBox = b3AABB(
        lowerBound: b3Vec3(x: -extent, y: -extent, z: -extent), upperBound: b3Vec3(x: extent, y: extent, z: extent)
    )
    let aabb = b3OffsetAABB(localBox, position)

    withUnsafeMutablePointer(to: &explosionContext) { explosionContext in
        _ = b3DynamicTree_Query(world.pointee.broadPhase.trees[Int(b3_dynamicBody.rawValue)], aabb, maskBits, false) {
            ExplosionCallback($0, $1, UnsafeMutableRawPointer(explosionContext))
        }
    }

    world.pointee.locked = false
}

/// Rebuild the static tree. This is for testing. Internal, as physics_world.h declares it.
func b3World_RebuildStaticTree(_ worldId: b3WorldId) {
    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return
    }

    _ = b3DynamicTree_Rebuild(&world.pointee.broadPhase.trees[Int(b3_staticBody.rawValue)], true)
}

/// Enable/disable speculative collision.
public func b3World_EnableSpeculative(_ worldId: b3WorldId, _ flag: Bool) {
    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return
    }

    world.pointee.enableSpeculative = flag
}

// MARK: Validation

// C's `#if B3_ENABLE_VALIDATION` versions, which return at once when
// validation is off, as C's empty versions.

// This validates island graph connectivity for each body
func b3ValidateConnectivity(_ world: UnsafeMutablePointer<b3World>) {
    if B3_ENABLE_VALIDATION == false {
        return
    }

    let bodies = world.pointee.bodies.data
    let bodyCapacity = world.pointee.bodies.count

    var bodyIndex: Int32 = 0
    while bodyIndex < bodyCapacity {
        defer { bodyIndex += 1 }

        let body = bodies! + Int(bodyIndex)
        if body.pointee.id == B3_NULL_INDEX {
            b3ValidateFreeId(world.pointee.bodyIdPool, bodyIndex)
            continue
        }

        B3_ASSERT(bodyIndex == body.pointee.id)

        // Need to get the root island because islands are not merged until the next time step
        let bodyIslandId = body.pointee.islandId
        let bodySetIndex = body.pointee.setIndex

        var contactKey = body.pointee.headContactKey
        while contactKey != B3_NULL_INDEX {
            let contactId = contactKey >> 1
            let edgeIndex = Int(contactKey & 1)

            let contact = b3Array_Get(world.pointee.contacts, contactId)

            let touching = (contact.pointee.flags & b3_contactTouchingFlag) != 0
            if touching {
                if bodySetIndex != b3_staticSet {
                    let contactIslandId = contact.pointee.islandId
                    B3_ASSERT(contactIslandId == bodyIslandId)
                }
            } else {
                B3_ASSERT(contact.pointee.islandId == B3_NULL_INDEX)
            }

            contactKey = contact.pointee.edges[edgeIndex].nextKey
        }

        var jointKey = body.pointee.headJointKey
        while jointKey != B3_NULL_INDEX {
            let jointId = jointKey >> 1
            let edgeIndex = Int(jointKey & 1)

            let joint = b3Array_Get(world.pointee.joints, jointId)

            let otherEdgeIndex = edgeIndex ^ 1

            let otherBody = b3Array_Get(world.pointee.bodies, joint.pointee.edges[otherEdgeIndex].bodyId)

            if bodySetIndex == b3_disabledSet || otherBody.pointee.setIndex == b3_disabledSet {
                B3_ASSERT(joint.pointee.islandId == B3_NULL_INDEX)
            } else if bodySetIndex == b3_staticSet {
                // Intentional nesting
                if otherBody.pointee.setIndex == b3_staticSet {
                    B3_ASSERT(joint.pointee.islandId == B3_NULL_INDEX)
                }
            } else if body.pointee.type != b3_dynamicBody && otherBody.pointee.type != b3_dynamicBody {
                B3_ASSERT(joint.pointee.islandId == B3_NULL_INDEX)
            } else {
                let jointIslandId = joint.pointee.islandId
                B3_ASSERT(jointIslandId == bodyIslandId)
            }

            jointKey = joint.pointee.edges[edgeIndex].nextKey
        }
    }
}

// Validates solver sets, but not island connectivity
func b3ValidateSolverSets(_ world: UnsafeMutablePointer<b3World>) {
    if B3_ENABLE_VALIDATION == false {
        return
    }

    B3_ASSERT(b3GetIdCapacity(world.pointee.bodyIdPool) == world.pointee.bodies.count)
    B3_ASSERT(b3GetIdCapacity(world.pointee.contactIdPool) == world.pointee.contacts.count)
    B3_ASSERT(b3GetIdCapacity(world.pointee.jointIdPool) == world.pointee.joints.count)
    B3_ASSERT(b3GetIdCapacity(world.pointee.islandIdPool) == world.pointee.islands.count)
    B3_ASSERT(b3GetIdCapacity(world.pointee.solverSetIdPool) == b3GetSolverSetCount(world))

    // Ensure the encoded body sim indices are correct.
    var contactIndex: Int32 = 0
    while contactIndex < world.pointee.contacts.count {
        defer { contactIndex += 1 }

        let contact = world.pointee.contacts.data! + Int(contactIndex)
        if contact.pointee.contactId == B3_NULL_INDEX {
            continue
        }

        let bodyA = b3Array_Get(world.pointee.bodies, contact.pointee.edges[0].bodyId)
        let bodyB = b3Array_Get(world.pointee.bodies, contact.pointee.edges[1].bodyId)
        B3_ASSERT(contact.pointee.encodedBodySimA == b3EncodeBodySimIndex(bodyA))
        B3_ASSERT(contact.pointee.encodedBodySimB == b3EncodeBodySimIndex(bodyB))
    }

    var activeSetCount: Int32 = 0
    var totalBodyCount: Int32 = 0
    var totalJointCount: Int32 = 0
    var totalContactCount: Int32 = 0
    var totalIslandCount: Int32 = 0

    // Validate all solver sets
    let setCount = b3GetSolverSetCount(world)
    var setIndex: Int32 = 0
    while setIndex < setCount {
        defer { setIndex += 1 }

        let set = b3GetSolverSet(world, setIndex)
        if set.pointee.setIndex != B3_NULL_INDEX {
            activeSetCount += 1

            if setIndex == b3_staticSet {
                B3_ASSERT(set.pointee.contactIndices.count == 0)
                B3_ASSERT(set.pointee.islandSims.count == 0)
                B3_ASSERT(set.pointee.bodyStates.count == 0)
            } else if setIndex == b3_disabledSet {
                B3_ASSERT(set.pointee.islandSims.count == 0)
                B3_ASSERT(set.pointee.bodyStates.count == 0)
            } else if setIndex == b3_awakeSet {
                B3_ASSERT(set.pointee.bodySims.count == set.pointee.bodyStates.count)
                B3_ASSERT(set.pointee.jointSims.count == 0)
            } else {
                B3_ASSERT(set.pointee.bodyStates.count == 0)
            }

            // Validate bodies
            do {
                let bodies = world.pointee.bodies.data
                B3_ASSERT(set.pointee.bodySims.count >= 0)
                totalBodyCount += set.pointee.bodySims.count
                var i: Int32 = 0
                while i < set.pointee.bodySims.count {
                    defer { i += 1 }

                    let bodySim = set.pointee.bodySims.data! + Int(i)

                    let bodyId = bodySim.pointee.bodyId
                    B3_ASSERT(0 <= bodyId && bodyId < world.pointee.bodies.count)
                    let body = bodies! + Int(bodyId)
                    B3_ASSERT(body.pointee.setIndex == setIndex)
                    B3_ASSERT(body.pointee.localIndex == i)

                    let syncedFlags = body.pointee.flags & ~(b3_isFast | b3_bodyTransientFlags)
                    B3_ASSERT((bodySim.pointee.flags & syncedFlags) == syncedFlags)

                    if let bodyState = b3GetBodyState(world, body) {
                        B3_ASSERT((bodyState.pointee.flags & syncedFlags) == syncedFlags)
                    }

                    if body.pointee.type == b3_dynamicBody {
                        B3_ASSERT((body.pointee.flags & b3_dynamicFlag) != 0)
                    }

                    if setIndex == b3_disabledSet {
                        B3_ASSERT(body.pointee.headContactKey == B3_NULL_INDEX)
                    }

                    // Validate body shapes
                    var prevShapeId = B3_NULL_INDEX
                    var shapeId = body.pointee.headShapeId
                    while shapeId != B3_NULL_INDEX {
                        let shape = b3Array_Get(world.pointee.shapes, shapeId)
                        B3_ASSERT(shape.pointee.id == shapeId)
                        B3_ASSERT(shape.pointee.prevShapeId == prevShapeId)

                        if setIndex == b3_disabledSet {
                            B3_ASSERT(shape.pointee.proxyKey == B3_NULL_INDEX)
                        } else if setIndex == b3_staticSet {
                            B3_ASSERT(B3_PROXY_TYPE(shape.pointee.proxyKey) == b3_staticBody)
                        } else {
                            let proxyType = B3_PROXY_TYPE(shape.pointee.proxyKey)
                            B3_ASSERT(proxyType == b3_kinematicBody || proxyType == b3_dynamicBody)
                        }

                        prevShapeId = shapeId
                        shapeId = shape.pointee.nextShapeId
                    }

                    // Validate body contacts
                    var contactKey = body.pointee.headContactKey
                    while contactKey != B3_NULL_INDEX {
                        let contactId = contactKey >> 1
                        let edgeIndex = Int(contactKey & 1)

                        let contact = b3Array_Get(world.pointee.contacts, contactId)
                        B3_ASSERT(contact.pointee.setIndex != b3_staticSet)
                        B3_ASSERT(contact.pointee.edges[0].bodyId == bodyId || contact.pointee.edges[1].bodyId == bodyId)
                        contactKey = contact.pointee.edges[edgeIndex].nextKey
                    }

                    // Validate body joints
                    var jointKey = body.pointee.headJointKey
                    while jointKey != B3_NULL_INDEX {
                        let jointId = jointKey >> 1
                        let edgeIndex = Int(jointKey & 1)

                        let joint = b3Array_Get(world.pointee.joints, jointId)

                        let otherEdgeIndex = edgeIndex ^ 1

                        let otherBody = b3Array_Get(world.pointee.bodies, joint.pointee.edges[otherEdgeIndex].bodyId)

                        if setIndex == b3_disabledSet || otherBody.pointee.setIndex == b3_disabledSet {
                            B3_ASSERT(joint.pointee.setIndex == b3_disabledSet)
                        } else if setIndex == b3_staticSet && otherBody.pointee.setIndex == b3_staticSet {
                            B3_ASSERT(joint.pointee.setIndex == b3_staticSet)
                        } else if body.pointee.type != b3_dynamicBody && otherBody.pointee.type != b3_dynamicBody {
                            B3_ASSERT(joint.pointee.setIndex == b3_staticSet)
                        } else if setIndex == b3_awakeSet {
                            B3_ASSERT(joint.pointee.setIndex == b3_awakeSet)
                        } else if setIndex >= b3_firstSleepingSet {
                            B3_ASSERT(joint.pointee.setIndex == setIndex)
                        }

                        let jointSim = b3GetJointSim(world, joint)
                        B3_ASSERT(jointSim.pointee.jointId == jointId)
                        B3_ASSERT(jointSim.pointee.bodyIdA == joint.pointee.edges[0].bodyId)
                        B3_ASSERT(jointSim.pointee.bodyIdB == joint.pointee.edges[1].bodyId)

                        jointKey = joint.pointee.edges[edgeIndex].nextKey
                    }
                }
            }

            // Validate contacts
            do {
                B3_ASSERT(set.pointee.contactIndices.count >= 0)
                totalContactCount += set.pointee.contactIndices.count
                var i: Int32 = 0
                while i < set.pointee.contactIndices.count {
                    let contactIndex = set.pointee.contactIndices.data![Int(i)]
                    let contact = b3Array_Get(world.pointee.contacts, contactIndex)
                    if setIndex == b3_awakeSet {
                        // contact should be non-touching if awake
                        // or it could be this contact hasn't been transferred yet
                        B3_ASSERT(contact.pointee.manifoldCount == 0 || (contact.pointee.flags & b3_simStartedTouching) != 0)
                    }
                    B3_ASSERT(contact.pointee.setIndex == setIndex)
                    B3_ASSERT(contact.pointee.colorIndex == B3_NULL_INDEX)
                    B3_ASSERT(contact.pointee.localIndex == i)
                    i += 1
                }
            }

            // Validate joints
            do {
                B3_ASSERT(set.pointee.jointSims.count >= 0)
                totalJointCount += set.pointee.jointSims.count
                var i: Int32 = 0
                while i < set.pointee.jointSims.count {
                    let jointSim = set.pointee.jointSims.data! + Int(i)
                    let joint = b3Array_Get(world.pointee.joints, jointSim.pointee.jointId)
                    B3_ASSERT(joint.pointee.setIndex == setIndex)
                    B3_ASSERT(joint.pointee.colorIndex == B3_NULL_INDEX)
                    B3_ASSERT(joint.pointee.localIndex == i)
                    i += 1
                }
            }

            // Validate islands
            do {
                B3_ASSERT(set.pointee.islandSims.count >= 0)
                totalIslandCount += set.pointee.islandSims.count
                var i: Int32 = 0
                while i < set.pointee.islandSims.count {
                    let islandSim = set.pointee.islandSims.data! + Int(i)
                    let island = b3Array_Get(world.pointee.islands, islandSim.pointee.islandId)
                    B3_ASSERT(island.pointee.setIndex == setIndex)
                    B3_ASSERT(island.pointee.localIndex == i)
                    i += 1
                }
            }
        } else {
            B3_ASSERT(set.pointee.bodySims.count == 0)
            B3_ASSERT(set.pointee.contactIndices.count == 0)
            B3_ASSERT(set.pointee.jointSims.count == 0)
            B3_ASSERT(set.pointee.islandSims.count == 0)
            B3_ASSERT(set.pointee.bodyStates.count == 0)
        }
    }

    let setIdCount = b3GetIdCount(world.pointee.solverSetIdPool)
    B3_ASSERT(activeSetCount == setIdCount)

    let bodyIdCount = b3GetIdCount(world.pointee.bodyIdPool)
    B3_ASSERT(totalBodyCount == bodyIdCount)

    let islandIdCount = b3GetIdCount(world.pointee.islandIdPool)
    B3_ASSERT(totalIslandCount == islandIdCount)

    // Validate constraint graph
    var colorIndex: Int32 = 0
    while colorIndex < B3_GRAPH_COLOR_COUNT {
        defer { colorIndex += 1 }

        let color = world.pointee.constraintGraph.colors[Int(colorIndex)]
        var bitCount: Int32 = 0

        B3_ASSERT(color.convexContacts.count >= 0)
        totalContactCount += color.convexContacts.count
        var i: Int32 = 0
        while i < color.convexContacts.count {
            let contactId = color.convexContacts.data![Int(i)]
            b3ValidateGraphContact(world, color, colorIndex, contactId, i, &bitCount)
            i += 1
        }

        totalContactCount += color.contacts.count
        i = 0
        while i < color.contacts.count {
            let contactId = color.contacts.data![Int(i)].contactId
            b3ValidateGraphContact(world, color, colorIndex, contactId, i, &bitCount)
            i += 1
        }

        B3_ASSERT(color.jointSims.count >= 0)
        totalJointCount += color.jointSims.count
        i = 0
        while i < color.jointSims.count {
            let jointSim = color.jointSims.data! + Int(i)
            let joint = b3Array_Get(world.pointee.joints, jointSim.pointee.jointId)
            B3_ASSERT(joint.pointee.setIndex == b3_awakeSet)
            B3_ASSERT(joint.pointee.colorIndex == colorIndex)
            B3_ASSERT(joint.pointee.localIndex == i)

            let bodyIdA = joint.pointee.edges[0].bodyId
            let bodyIdB = joint.pointee.edges[1].bodyId

            if colorIndex < B3_OVERFLOW_INDEX {
                let bodyA = b3Array_Get(world.pointee.bodies, bodyIdA)
                let bodyB = b3Array_Get(world.pointee.bodies, bodyIdB)
                B3_ASSERT(b3GetBit(color.bodySet, bodyIdA) == (bodyA.pointee.type == b3_dynamicBody))
                B3_ASSERT(b3GetBit(color.bodySet, bodyIdB) == (bodyB.pointee.type == b3_dynamicBody))

                bitCount += bodyA.pointee.type == b3_dynamicBody ? 1 : 0
                bitCount += bodyB.pointee.type == b3_dynamicBody ? 1 : 0
            }
            i += 1
        }

        // Validate the bit population for this graph color
        B3_ASSERT(bitCount == b3CountSetBits(color.bodySet))
    }

    let contactIdCount = b3GetIdCount(world.pointee.contactIdPool)
    B3_ASSERT(totalContactCount == contactIdCount)
    B3_ASSERT(totalContactCount == Int32(world.pointee.broadPhase.pairSet.count))

    let jointIdCount = b3GetIdCount(world.pointee.jointIdPool)
    B3_ASSERT(totalJointCount == jointIdCount)

    // C validates shapes here under `#if 0`, as it is very slow on compounds.
}

/// The body of C's two identical loops over a graph color's convex and mesh
/// contacts in `b3ValidateSolverSets`.
private func b3ValidateGraphContact(
    _ world: UnsafeMutablePointer<b3World>, _ color: b3GraphColor, _ colorIndex: Int32, _ contactId: Int32, _ i: Int32,
    _ bitCount: inout Int32
) {
    let contact = b3Array_Get(world.pointee.contacts, contactId)
    // contact should be touching in the constraint graph or awaiting transfer to non-touching
    B3_ASSERT(contact.pointee.manifoldCount > 0 || (contact.pointee.flags & (b3_simStoppedTouching | b3_simDisjoint)) != 0)
    B3_ASSERT(contact.pointee.setIndex == b3_awakeSet)
    B3_ASSERT(contact.pointee.colorIndex == colorIndex)
    B3_ASSERT(contact.pointee.localIndex == i)

    let bodyIdA = contact.pointee.edges[0].bodyId
    let bodyIdB = contact.pointee.edges[1].bodyId

    if colorIndex < B3_OVERFLOW_INDEX {
        let bodyA = b3Array_Get(world.pointee.bodies, bodyIdA)
        let bodyB = b3Array_Get(world.pointee.bodies, bodyIdB)
        B3_ASSERT(b3GetBit(color.bodySet, bodyIdA) == (bodyA.pointee.type == b3_dynamicBody))
        B3_ASSERT(b3GetBit(color.bodySet, bodyIdB) == (bodyB.pointee.type == b3_dynamicBody))

        bitCount += bodyA.pointee.type == b3_dynamicBody ? 1 : 0
        bitCount += bodyB.pointee.type == b3_dynamicBody ? 1 : 0
    }
}

// Validate contact touching status.
func b3ValidateContacts(_ world: UnsafeMutablePointer<b3World>) {
    if B3_ENABLE_VALIDATION == false {
        return
    }

    let graph = b3Address(of: &world.pointee.constraintGraph)
    let contactCount = world.pointee.contacts.count
    B3_ASSERT(contactCount == b3GetIdCapacity(world.pointee.contactIdPool))
    var allocatedContactCount: Int32 = 0

    var contactIndex: Int32 = 0
    while contactIndex < contactCount {
        defer { contactIndex += 1 }

        let contact = b3Array_Get(world.pointee.contacts, contactIndex)
        if contact.pointee.contactId == B3_NULL_INDEX {
            continue
        }

        B3_ASSERT(contact.pointee.contactId == contactIndex)

        allocatedContactCount += 1

        let touching = (contact.pointee.flags & b3_contactTouchingFlag) != 0

        let setId = contact.pointee.setIndex
        let set = b3GetSolverSet(world, setId)

        if setId == b3_awakeSet {
            if touching {
                B3_ASSERT(0 <= contact.pointee.colorIndex && contact.pointee.colorIndex < B3_GRAPH_COLOR_COUNT)

                if (contact.pointee.flags & b3_simMeshContact) != 0 || contact.pointee.colorIndex == B3_OVERFLOW_INDEX {
                    let color = graph.pointee.colors[Int(contact.pointee.colorIndex)]
                    let contactId = b3Array_Get(color.contacts, contact.pointee.localIndex).pointee.contactId
                    B3_ASSERT(contactId == contactIndex)
                } else {
                    let color = graph.pointee.colors[Int(contact.pointee.colorIndex)]
                    let contactId = b3Array_Get(color.convexContacts, contact.pointee.localIndex).pointee
                    B3_ASSERT(contactId == contactIndex)
                }
            } else {
                B3_ASSERT(contact.pointee.colorIndex == B3_NULL_INDEX)
                B3_ASSERT(contact.pointee.manifolds == nil)
                B3_ASSERT(contact.pointee.manifoldCount == 0)

                let index = b3Array_Get(set.pointee.contactIndices, contact.pointee.localIndex)
                B3_ASSERT(index.pointee == contactIndex)
            }
        } else if setId >= b3_firstSleepingSet {
            // Only touching contacts allowed in a sleeping set
            B3_ASSERT(touching == true)
            B3_ASSERT(contact.pointee.manifolds != nil)
            B3_ASSERT(contact.pointee.manifoldCount > 0)
            let index = b3Array_Get(set.pointee.contactIndices, contact.pointee.localIndex)
            B3_ASSERT(index.pointee == contactIndex)
        } else {
            // Sleeping and non-touching contacts belong in the disabled set
            B3_ASSERT(touching == false && setId == b3_disabledSet)
            B3_ASSERT(contact.pointee.manifolds == nil)
            B3_ASSERT(contact.pointee.manifoldCount == 0)
            let index = b3Array_Get(set.pointee.contactIndices, contact.pointee.localIndex)
            B3_ASSERT(index.pointee == contactIndex)
        }

        if (contact.pointee.flags & b3_simMeshContact) != 0 {
            let triangleCache = contact.meshContact.pointee.triangleCache
            let cacheCount = triangleCache.count
            if cacheCount > 0 {
                B3_ASSERT(triangleCache.data != nil)
                B3_ASSERT(triangleCache.capacity >= cacheCount)

                let shapeA = b3Array_Get(world.pointee.shapes, contact.pointee.shapeIdA)
                var triangleCount: Int32
                if shapeA.pointee.type == b3_meshShape {
                    triangleCount = shapeA.pointee.mesh.data!.pointee.triangleCount
                } else if shapeA.pointee.type == b3_heightShape {
                    triangleCount = b3GetHeightFieldTriangleCount(shapeA.pointee.heightField!)
                } else {
                    B3_ASSERT(shapeA.pointee.type == b3_compoundShape)
                    let child = b3GetCompoundChild(shapeA.pointee.compound!, contact.pointee.childIndex)
                    B3_ASSERT(child.type == b3_meshShape)

                    triangleCount = child.mesh.data!.pointee.triangleCount
                }

                var i: Int32 = 0
                while i < cacheCount {
                    let triangleIndex = triangleCache.data![Int(i)].triangleIndex
                    B3_ASSERT(0 <= triangleIndex && triangleIndex < triangleCount)
                    i += 1
                }
            }
        }
    }

    let contactIdCount = b3GetIdCount(world.pointee.contactIdPool)
    B3_ASSERT(allocatedContactCount == contactIdCount)
}
