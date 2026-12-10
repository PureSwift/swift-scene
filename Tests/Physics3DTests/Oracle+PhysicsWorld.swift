//
//  Oracle+PhysicsWorld.swift
//  Physics3DTests
//
//  Box3D's world array and physics_world.c's internals, as the oracle for
//  Physics3D's: a C world is read in place with Physics3D's `b3World`
//  layout (the layout tests check it is C's), and its observable state
//  compared with a Physics3D world's: a description of each difference.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D

extension C {

    // MARK: Worlds

    /// Box3D's `b3_worlds + index`, read as Physics3D's world.
    static func world(_ index: Int32) -> UnsafeMutablePointer<Physics3D.b3World> {
        b3x_World(index)!.assumingMemoryBound(to: Physics3D.b3World.self)
    }

    /// The world a C world id names, read as Physics3D's world.
    static func world(_ id: CBox3D.b3WorldId) -> UnsafeMutablePointer<Physics3D.b3World> {
        world(Int32(id.index1) - 1)
    }

    /// Gives each free Physics3D world slot the generation of Box3D's slot.
    ///
    /// The world tests make each world in both libraries and expect the same
    /// ids, but other suites make worlds in Box3D alone (`IslandTests`), and
    /// each bumps its slot's generation. A world made after that gets the
    /// same id in both once the free slots agree.
    static func syncWorldGenerations() {
        for i in 0 ..< Int32(Physics3D.B3_MAX_WORLDS) {
            let s = Physics3D.b3_worlds + Int(i)
            let c = world(i)
            if s.pointee.inUse == false && c.pointee.inUse == false {
                s.pointee.generation = c.pointee.generation
            }
        }
    }

    /// Box3D's world array index of a world pointer.
    static func worldIndex(_ world: UnsafeMutableRawPointer?) -> Int {
        (UnsafeRawPointer(world!) - UnsafeRawPointer(b3x_World(0)!)) / MemoryLayout<Physics3D.b3World>.stride
    }

    // MARK: Hull database

    static func b3AddHullToDatabase(_ world: CBox3D.b3WorldId, _ src: UnsafePointer<Physics3D.b3HullData>) -> UnsafePointer<CBox3D.b3HullData> {
        b3x_AddHullToDatabase(Self.world(world), src)!.assumingMemoryBound(to: CBox3D.b3HullData.self)
    }

    static func b3AddOwnedHullToDatabase(_ world: CBox3D.b3WorldId, _ owned: UnsafeMutablePointer<CBox3D.b3HullData>) -> UnsafePointer<CBox3D.b3HullData> {
        b3x_AddOwnedHullToDatabase(Self.world(world), owned)!.assumingMemoryBound(to: CBox3D.b3HullData.self)
    }

    static func b3RemoveHullFromDatabase(_ world: CBox3D.b3WorldId, _ data: UnsafePointer<CBox3D.b3HullData>) {
        b3x_RemoveHullFromDatabase(Self.world(world), data)
    }
}

// MARK: World definitions

/// The settings of a world definition, made the same for both libraries.
struct WorldSettings {
    var gravity = Physics3D.b3Vec3(x: 0, y: -10, z: 0)
    var restitutionThreshold: Float = 1
    var restitutionIterations: Int32 = 0
    var enableRestitutionPropagation = false
    var hitEventThreshold: Float = 1
    var contactHertz: Float = 30
    var contactDampingRatio: Float = 10
    var contactSpeed: Float = 3
    var maximumLinearSpeed: Float = 400
    var isotropicInertiaTolerance: Float = 0.1
    var enableSleep = true
    var enableContinuous = true
    var workerCount: UInt32 = 1
    var capacity = Physics3D.b3Capacity()

    /// Box3D's defaults.
    static var defaults: WorldSettings {
        let def = Physics3D.b3DefaultWorldDef()
        var s = WorldSettings()
        s.gravity = def.gravity
        s.restitutionThreshold = def.restitutionThreshold
        s.restitutionIterations = def.restitutionIterations
        s.enableRestitutionPropagation = def.enableRestitutionPropagation
        s.hitEventThreshold = def.hitEventThreshold
        s.contactHertz = def.contactHertz
        s.contactDampingRatio = def.contactDampingRatio
        s.contactSpeed = def.contactSpeed
        s.maximumLinearSpeed = def.maximumLinearSpeed
        s.isotropicInertiaTolerance = def.isotropicInertiaTolerance
        s.enableSleep = def.enableSleep
        s.enableContinuous = def.enableContinuous
        s.workerCount = def.workerCount
        s.capacity = def.capacity
        return s
    }

    /// Valid settings at random: some below their clamps, some above.
    static func random(_ random: inout Random) -> WorldSettings {
        var s = WorldSettings()
        s.gravity = random.vec3(-20 ... 20)
        s.restitutionThreshold = random.float(-1 ... 5)
        s.restitutionIterations = random.int32(0 ... 80)
        s.enableRestitutionPropagation = random.bool()
        s.hitEventThreshold = random.float(-1 ... 5)
        s.contactHertz = random.float(-5 ... 60)
        s.contactDampingRatio = random.float(-1 ... 20)
        s.contactSpeed = random.float(-1 ... 10)
        s.maximumLinearSpeed = random.float(0.5 ... 500)
        s.isotropicInertiaTolerance = random.float(-0.5 ... 1.5)
        s.enableSleep = random.bool()
        s.enableContinuous = random.bool()
        s.workerCount = UInt32(random.int(0 ... 1))
        s.capacity = Physics3D.b3Capacity(
            staticShapeCount: random.int32(0 ... 300),
            dynamicShapeCount: random.int32(0 ... 300),
            staticBodyCount: random.int32(0 ... 100),
            dynamicBodyCount: random.int32(0 ... 100),
            contactCount: random.int32(0 ... 500)
        )
        return s
    }

    var def: Physics3D.b3WorldDef {
        var def = Physics3D.b3DefaultWorldDef()
        def.gravity = gravity
        def.restitutionThreshold = restitutionThreshold
        def.restitutionIterations = restitutionIterations
        def.enableRestitutionPropagation = enableRestitutionPropagation
        def.hitEventThreshold = hitEventThreshold
        def.contactHertz = contactHertz
        def.contactDampingRatio = contactDampingRatio
        def.contactSpeed = contactSpeed
        def.maximumLinearSpeed = maximumLinearSpeed
        def.isotropicInertiaTolerance = isotropicInertiaTolerance
        def.enableSleep = enableSleep
        def.enableContinuous = enableContinuous
        def.workerCount = workerCount
        def.capacity = capacity
        return def
    }

    var cDef: CBox3D.b3WorldDef {
        var def = CBox3D.b3DefaultWorldDef()
        def.gravity = reinterpret(gravity)
        def.restitutionThreshold = restitutionThreshold
        def.restitutionIterations = restitutionIterations
        def.enableRestitutionPropagation = enableRestitutionPropagation
        def.hitEventThreshold = hitEventThreshold
        def.contactHertz = contactHertz
        def.contactDampingRatio = contactDampingRatio
        def.contactSpeed = contactSpeed
        def.maximumLinearSpeed = maximumLinearSpeed
        def.isotropicInertiaTolerance = isotropicInertiaTolerance
        def.enableSleep = enableSleep
        def.enableContinuous = enableContinuous
        def.workerCount = workerCount
        def.capacity = reinterpret(capacity)
        return def
    }
}

// MARK: World state

/// The differences between a Physics3D world and a C one, read with the same
/// layout: every count, capacity, index and setting, the id pools' free
/// lists and the bit sets' bits. Not the pointers, which differ, nor the
/// callbacks, which are each library's own functions.
struct WorldDiff {

    var lines: [String] = []

    var description: String {
        lines.joined(separator: "\n")
    }

    mutating func check<T: Equatable>(_ name: String, _ a: T, _ b: T) {
        if a != b {
            lines.append("\(name): \(a), C's \(b)")
        }
    }

    mutating func bits(_ name: String, _ a: Float, _ b: Float) {
        check(name, a.bitPattern, b.bitPattern)
    }

    mutating func vec(_ name: String, _ a: Physics3D.b3Vec3, _ b: Physics3D.b3Vec3) {
        check(name, bytes(a), bytes(b))
    }

    mutating func array<T>(_ name: String, _ a: Physics3D.b3Array<T>, _ b: Physics3D.b3Array<T>) {
        check("\(name).count", a.count, b.count)
        check("\(name).capacity", a.capacity, b.capacity)
        check("\(name).data is nil", a.data == nil, b.data == nil)
    }

    /// An array of plain integers, its elements too.
    mutating func ints(_ name: String, _ a: Physics3D.b3Array<Int32>, _ b: Physics3D.b3Array<Int32>) {
        array(name, a, b)
        if a.count == b.count {
            for i in 0 ..< Int(a.count) {
                check("\(name)[\(i)]", a.data![i], b.data![i])
            }
        }
    }

    mutating func bitSet(_ name: String, _ a: Physics3D.b3BitSet, _ b: Physics3D.b3BitSet) {
        check("\(name).blockCapacity", a.blockCapacity, b.blockCapacity)
        check("\(name).blockCount", a.blockCount, b.blockCount)
        if a.blockCount == b.blockCount {
            for i in 0 ..< Int(a.blockCount) {
                check("\(name).bits[\(i)]", a.bits![i], b.bits![i])
            }
        }
    }

    mutating func idPool(_ name: String, _ a: Physics3D.b3IdPool, _ b: Physics3D.b3IdPool) {
        ints("\(name).freeArray", a.freeArray, b.freeArray)
        check("\(name).nextIndex", a.nextIndex, b.nextIndex)
    }

    mutating func tree(_ name: String, _ a: Physics3D.b3DynamicTree, _ b: Physics3D.b3DynamicTree) {
        check("\(name).proxyCount", a.proxyCount, b.proxyCount)
        check("\(name).proxyCapacity", a.proxyCapacity, b.proxyCapacity)
        check("\(name).nodeCapacity", a.nodeCapacity, b.nodeCapacity)
        check("\(name).nodeEnd", a.nodeEnd, b.nodeEnd)
        check("\(name) height", Physics3D.b3DynamicTree_GetHeight(a), Physics3D.b3DynamicTree_GetHeight(b))
        check("\(name) byte count", Physics3D.b3DynamicTree_GetByteCount(a), Physics3D.b3DynamicTree_GetByteCount(b))
        if a.proxyCount > 0 && b.proxyCount > 0 {
            check("\(name) root bounds", bytes(Physics3D.b3DynamicTree_GetRootBounds(a)), bytes(Physics3D.b3DynamicTree_GetRootBounds(b)))
        }
    }

    mutating func solverSet(_ name: String, _ a: Physics3D.b3SolverSet, _ b: Physics3D.b3SolverSet) {
        array("\(name).bodySims", a.bodySims, b.bodySims)
        array("\(name).bodyStates", a.bodyStates, b.bodyStates)
        array("\(name).jointSims", a.jointSims, b.jointSims)
        ints("\(name).contactIndices", a.contactIndices, b.contactIndices)
        array("\(name).islandSims", a.islandSims, b.islandSims)
        check("\(name).setIndex", a.setIndex, b.setIndex)
    }

    mutating func blockAllocator(_ name: String, _ a: Physics3D.b3BlockAllocator, _ b: Physics3D.b3BlockAllocator) {
        array("\(name).blocks", a.blocks, b.blocks)
        check("\(name).freeList is nil", a.freeList == nil, b.freeList == nil)
        check("\(name).elementSize", a.elementSize, b.elementSize)
        check("\(name).nextIndex", a.nextIndex, b.nextIndex)
        check("\(name).allocationCount", a.allocationCount, b.allocationCount)
    }

    mutating func stack(_ name: String, _ a: Physics3D.b3Stack, _ b: Physics3D.b3Stack) {
        check("\(name).capacity", a.capacity, b.capacity)
        check("\(name).index", a.index, b.index)
        check("\(name).allocation", a.allocation, b.allocation)
        check("\(name).maxAllocation", a.maxAllocation, b.maxAllocation)
        check("\(name).entryCount", a.entryCount, b.entryCount)
        check("\(name).memory is nil", a.memory == nil, b.memory == nil)
    }

    mutating func taskContext(_ name: String, _ a: Physics3D.b3TaskContext, _ b: Physics3D.b3TaskContext) {
        check("\(name).arena.capacity", a.arena.capacity, b.arena.capacity)
        check("\(name).arena.index", a.arena.index, b.arena.index)
        check("\(name).arena.shared is nil", a.arena.shared == nil, b.arena.shared == nil)
        if let sa = a.arena.shared, let sb = b.arena.shared {
            array("\(name).arena.overflows", sa.pointee.overflows, sb.pointee.overflows)
            check("\(name).arena.maxIndex", sa.pointee.maxIndex, sb.pointee.maxIndex)
            check("\(name).arena.overflowBytes", sa.pointee.overflowBytes, sb.pointee.overflowBytes)
            check("\(name).arena.peakDemand", sa.pointee.peakDemand, sb.pointee.peakDemand)
        }
        array("\(name).sensorHits", a.sensorHits, b.sensorHits)
        array("\(name).pairKeys", a.pairKeys, b.pairKeys)
        bitSet("\(name).contactStateBitSet", a.contactStateBitSet, b.contactStateBitSet)
        bitSet("\(name).jointStateBitSet", a.jointStateBitSet, b.jointStateBitSet)
        bitSet("\(name).hitEventBitSet", a.hitEventBitSet, b.hitEventBitSet)
        check("\(name).hasHitEvents", a.hasHitEvents, b.hasHitEvents)
        bitSet("\(name).awakeIslandBitSet", a.awakeIslandBitSet, b.awakeIslandBitSet)
        bits("\(name).splitSleepTime", a.splitSleepTime, b.splitSleepTime)
        check("\(name).splitIslandId", a.splitIslandId, b.splitIslandId)
        check("\(name).recycledContactCount", a.recycledContactCount, b.recycledContactCount)
        check("\(name).pointCount", a.pointCount, b.pointCount)
        check("\(name).lineCount", a.lineCount, b.lineCount)
    }

    /// A world in use, or a free slot.
    mutating func world(_ a: UnsafeMutablePointer<Physics3D.b3World>, _ b: UnsafeMutablePointer<Physics3D.b3World>) {
        let s = a.pointee
        let c = b.pointee

        check("worldId", s.worldId, c.worldId)
        check("generation", s.generation, c.generation)
        check("inUse", s.inUse, c.inUse)
        check("locked", s.locked, c.locked)
        guard s.inUse && c.inUse else {
            return
        }

        stack("stack", s.stack, c.stack)

        for i in 0 ..< 3 {
            tree("broadPhase.trees[\(i)]", s.broadPhase.trees[i], c.broadPhase.trees[i])
        }
        check("broadPhase.movedSiblings is nil", s.broadPhase.movedSiblings == nil, c.broadPhase.movedSiblings == nil)
        check("broadPhase.crossContext is nil", s.broadPhase.crossContext == nil, c.broadPhase.crossContext == nil)
        check("broadPhase.pairSet.capacity", s.broadPhase.pairSet.capacity, c.broadPhase.pairSet.capacity)
        check("broadPhase.pairSet.count", s.broadPhase.pairSet.count, c.broadPhase.pairSet.count)

        for i in 0 ..< Int(Physics3D.B3_GRAPH_COLOR_COUNT) {
            let x = s.constraintGraph.colors[i]
            let y = c.constraintGraph.colors[i]
            bitSet("constraintGraph.colors[\(i)].bodySet", x.bodySet, y.bodySet)
            array("constraintGraph.colors[\(i)].jointSims", x.jointSims, y.jointSims)
            ints("constraintGraph.colors[\(i)].convexContacts", x.convexContacts, y.convexContacts)
            array("constraintGraph.colors[\(i)].contacts", x.contacts, y.contacts)
        }

        for i in 0 ..< Int(Physics3D.B3_MAX_MANIFOLDS) {
            blockAllocator("manifoldAllocators[\(i)]", s.manifoldAllocators[i], c.manifoldAllocators[i])
        }
        check("manifoldAllocatorMutex is nil", s.manifoldAllocatorMutex == nil, c.manifoldAllocatorMutex == nil)

        idPool("bodyIdPool", s.bodyIdPool, c.bodyIdPool)
        array("bodies", s.bodies, c.bodies)
        idPool("solverSetIdPool", s.solverSetIdPool, c.solverSetIdPool)
        for i in 0 ..< 3 {
            solverSet("fixedSets[\(i)]", s.fixedSets[i], c.fixedSets[i])
        }
        array("sleepingSets", s.sleepingSets, c.sleepingSets)
        if s.sleepingSets.count == c.sleepingSets.count {
            for i in 0 ..< Int(s.sleepingSets.count) {
                solverSet("sleepingSets[\(i)]", s.sleepingSets.data![i], c.sleepingSets.data![i])
            }
        }
        idPool("jointIdPool", s.jointIdPool, c.jointIdPool)
        array("joints", s.joints, c.joints)
        idPool("contactIdPool", s.contactIdPool, c.contactIdPool)
        array("contacts", s.contacts, c.contacts)
        idPool("islandIdPool", s.islandIdPool, c.islandIdPool)
        array("islands", s.islands, c.islands)
        idPool("shapeIdPool", s.shapeIdPool, c.shapeIdPool)
        array("shapes", s.shapes, c.shapes)
        array("fatAABBs", s.fatAABBs, c.fatAABBs)
        check("compoundShapeCount", s.compoundShapeCount, c.compoundShapeCount)

        check("hullDatabase is nil", s.hullDatabase == nil, c.hullDatabase == nil)
        if let x = s.hullDatabase?.assumingMemoryBound(to: b3HullMap.self), let y = c.hullDatabase?.assumingMemoryBound(to: b3HullMap.self) {
            check("hullDatabase.keyCount", x.pointee.keyCount, y.pointee.keyCount)
            check("hullDatabase.bucketsMask", x.pointee.bucketsMask, y.pointee.bucketsMask)
        }

        array("names.entries", s.names.entries, c.names.entries)
        check("names.map is nil", s.names.map == nil, c.names.map == nil)

        array("sensors", s.sensors, c.sensors)
        array("taskContexts", s.taskContexts, c.taskContexts)
        if s.taskContexts.count == c.taskContexts.count {
            for i in 0 ..< Int(s.taskContexts.count) {
                taskContext("taskContexts[\(i)]", s.taskContexts.data![i], c.taskContexts.data![i])
            }
        }
        array("sensorTaskContexts", s.sensorTaskContexts, c.sensorTaskContexts)
        if s.sensorTaskContexts.count == c.sensorTaskContexts.count {
            for i in 0 ..< Int(s.sensorTaskContexts.count) {
                bitSet("sensorTaskContexts[\(i)].eventBits", s.sensorTaskContexts.data![i].eventBits, c.sensorTaskContexts.data![i].eventBits)
            }
        }

        array("bodyMoveEvents", s.bodyMoveEvents, c.bodyMoveEvents)
        array("sensorBeginEvents", s.sensorBeginEvents, c.sensorBeginEvents)
        array("contactBeginEvents", s.contactBeginEvents, c.contactBeginEvents)
        array("sensorEndEvents[0]", s.sensorEndEvents[0], c.sensorEndEvents[0])
        array("sensorEndEvents[1]", s.sensorEndEvents[1], c.sensorEndEvents[1])
        array("contactEndEvents[0]", s.contactEndEvents[0], c.contactEndEvents[0])
        array("contactEndEvents[1]", s.contactEndEvents[1], c.contactEndEvents[1])
        check("endEventArrayIndex", s.endEventArrayIndex, c.endEventArrayIndex)
        array("contactHitEvents", s.contactHitEvents, c.contactHitEvents)
        array("jointEvents", s.jointEvents, c.jointEvents)

        bitSet("debugBodySet", s.debugBodySet, c.debugBodySet)
        bitSet("debugJointSet", s.debugJointSet, c.debugJointSet)
        bitSet("debugContactSet", s.debugContactSet, c.debugContactSet)
        bitSet("debugIslandSet", s.debugIslandSet, c.debugIslandSet)
        check("createDebugShape is nil", s.createDebugShape == nil, c.createDebugShape == nil)
        check("destroyDebugShape is nil", s.destroyDebugShape == nil, c.destroyDebugShape == nil)
        check("userDebugShapeContext", s.userDebugShapeContext, c.userDebugShapeContext)

        check("stepIndex", s.stepIndex, c.stepIndex)
        check("splitIslandId", s.splitIslandId, c.splitIslandId)
        vec("gravity", s.gravity, c.gravity)
        bits("hitEventThreshold", s.hitEventThreshold, c.hitEventThreshold)
        bits("restitutionThreshold", s.restitutionThreshold, c.restitutionThreshold)
        check("restitutionIterations", s.restitutionIterations, c.restitutionIterations)
        check("enableRestitutionPropagation", s.enableRestitutionPropagation, c.enableRestitutionPropagation)
        bits("maxLinearSpeed", s.maxLinearSpeed, c.maxLinearSpeed)
        bits("isotropicInertiaTolerance", s.isotropicInertiaTolerance, c.isotropicInertiaTolerance)
        bits("contactSpeed", s.contactSpeed, c.contactSpeed)
        bits("contactHertz", s.contactHertz, c.contactHertz)
        bits("contactDampingRatio", s.contactDampingRatio, c.contactDampingRatio)
        bits("contactRecycleDistance", s.contactRecycleDistance, c.contactRecycleDistance)
        check("frictionCallback is nil", s.frictionCallback == nil, c.frictionCallback == nil)
        check("restitutionCallback is nil", s.restitutionCallback == nil, c.restitutionCallback == nil)

        check("profile", bytes(s.profile), bytes(c.profile))
        check("satCallCount", s.satCallCount, c.satCallCount)
        check("satCacheHitCount", s.satCacheHitCount, c.satCacheHitCount)
        check("manifoldCounts", bytes(s.manifoldCounts), bytes(c.manifoldCounts))
        check("maxCapacity", bytes(s.maxCapacity), bytes(c.maxCapacity))

        check("preSolveFcn is nil", s.preSolveFcn == nil, c.preSolveFcn == nil)
        check("preSolveContext", s.preSolveContext, c.preSolveContext)
        check("customFilterFcn is nil", s.customFilterFcn == nil, c.customFilterFcn == nil)
        check("customFilterContext", s.customFilterContext, c.customFilterContext)

        check("workerCount", s.workerCount, c.workerCount)
        check("simdWidth", s.simdWidth, c.simdWidth)
        check("enqueueTaskFcn is nil", s.enqueueTaskFcn == nil, c.enqueueTaskFcn == nil)
        check("finishTaskFcn is nil", s.finishTaskFcn == nil, c.finishTaskFcn == nil)
        check("userTaskContext", s.userTaskContext, c.userTaskContext)
        check("stepContext is nil", s.stepContext == nil, c.stepContext == nil)
        if let x = s.stepContext, let y = c.stepContext {
            check("stepContext.taskCount", x.pointee.taskCount, y.pointee.taskCount)
            check("stepContext.enqueueCount", x.pointee.enqueueCount, y.pointee.enqueueCount)
            check("stepContext.batchSemaphore is nil", x.pointee.batchSemaphore == nil, y.pointee.batchSemaphore == nil)
            check("stepContext.treeSemaphore is nil", x.pointee.treeSemaphore == nil, y.pointee.treeSemaphore == nil)
        }
        check("scheduler is nil", s.scheduler == nil, c.scheduler == nil)

        check("userData", s.userData, c.userData)
        check("recording is nil", s.recording == nil, c.recording == nil)
        bits("inv_h", s.inv_h, c.inv_h)
        bits("inv_dt", s.inv_dt, c.inv_dt)
        check("enableSleep", s.enableSleep, c.enableSleep)
        check("enableWarmStarting", s.enableWarmStarting, c.enableWarmStarting)
        check("enableContinuous", s.enableContinuous, c.enableContinuous)
        check("enableSpeculative", s.enableSpeculative, c.enableSpeculative)
    }
}

/// The differences between a Physics3D world and Box3D's, or nil.
func worldDifference(_ world: Physics3D.b3WorldId, _ cWorld: CBox3D.b3WorldId) -> String? {
    var diff = WorldDiff()
    diff.check("id", bytes(world), bytes(cWorld))
    diff.world(b3_worlds + (Int(world.index1) - 1), C.world(cWorld))
    return diff.lines.isEmpty ? nil : diff.description
}

/// The differences between two worlds' counters, or nil. The bytes up to
/// the tail padding.
func countersDifference(_ s: Physics3D.b3Counters, _ c: CBox3D.b3Counters) -> String? {
    let size = MemoryLayout<Physics3D.b3Counters>.size
    let a = Array(bytes(s).prefix(size))
    let b = Array(bytes(c).prefix(size))
    if a == b {
        return nil
    }
    let t: Physics3D.b3Counters = reinterpret(c)
    return "counters \(s), C's \(t)"
}
