//
//  PhysicsWorldTypes.swift
//  Physics3D
//
//  The types of Box3D's physics_world.h, laid out as C lays them out, its
//  static inline functions, and physics_world.c's world array
//  (`b3_worlds`, the storage only). The functions of physics_world.c come
//  with it. SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  The world is reached by pointer, as in C: a `b3World*` is an
//  `UnsafeMutablePointer<b3World>` into `b3_worlds`. Every field of C's
//  struct is kept, so its layout is C's; those of parts that aren't ported
//  are inert: the scheduler and the recording (`scheduler`, `recording`,
//  opaque pointers that stay nil), and the profile and counters. C's
//  `b3DeclareArray( T )` lines need nothing: `b3Array<T>` is generic.
//
//  `b3Address(of:)` is C's `&world->field`, as Physics2D's `b2Address`.
//

/// C's `&world->field`: the address of a field of a value that lives in
/// memory, such as `b3Address(of: &world.pointee.constraintGraph)`.
///
/// Only for storage reached through `pointee`, a `b3Array` subscript or a
/// pointer subscript and then stored properties, whose address is the
/// storage itself. A computed property, such as a fixed array's subscript
/// or a union member, has no address: reach those through the fixed
/// array's `storage` or the union's pointer accessors.
@inline(__always)
func b3Address<T>(of value: inout T) -> UnsafeMutablePointer<T> {
    withUnsafeMutablePointer(to: &value) { $0 }
}

let B3_DEBUG_POINT_CAPACITY: Int32 = 64
let B3_DEBUG_LINE_CAPACITY: Int32 = 64

// MARK: b3SetType

let b3_staticSet: Int32 = 0
let b3_disabledSet: Int32 = 1
let b3_awakeSet: Int32 = 2
let b3_firstSleepingSet: Int32 = 3

// MARK: Types

struct b3DebugPoint {
    var p = b3Pos()
    var label: Int32 = 0
    var value: Float = 0
    var color = b3HexColor(rawValue: 0)
}

struct b3DebugLine {
    var p1 = b3Pos(), p2 = b3Pos()
    var label: Int32 = 0
    var color = b3HexColor(rawValue: 0)
}

/// Per thread task storage
struct b3TaskContext {
    var arena = b3Arena()

    /// Collect per thread sensor continuous hit events.
    var sensorHits = b3Array<b3SensorHit>()

    /// Broad-phase pairs.
    var pairKeys = b3Array<UInt64>()

    /// These bits align with the b3ConstraintGraph::contactBlocks and signal a change in contact status
    var contactStateBitSet = b3BitSet()

    /// These bits align with the joint id capacity and signal a change in contact status
    var jointStateBitSet = b3BitSet()

    /// These bits align with the contact id capacity and signal a hit event.
    var hitEventBitSet = b3BitSet()

    /// Fast-path flag: true when this worker set at least one bit in hitEventBitSet this step.
    var hasHitEvents: Bool = false

    /// Used to put islands to sleep
    var awakeIslandBitSet = b3BitSet()

    /// Per worker split island candidate
    var splitSleepTime: Float = 0
    var splitIslandId: Int32 = 0

    /// Profiling
    var satCallCount: Int32 = 0
    var satCacheHitCount: Int32 = 0
    var distanceIterations: Int32 = 0
    var pushBackIterations: Int32 = 0
    var rootIterations: Int32 = 0

    /// Number of contacts recycled this step (collide pass).
    var recycledContactCount: Int32 = 0

    var points = FixedArray64(repeating: b3DebugPoint())
    var pointCount: Int32 = 0

    var lines = FixedArray64(repeating: b3DebugLine())
    var lineCount: Int32 = 0

    var manifoldCounts = FixedArray8<Int32>(repeating: 0)
    /// Prevent false sharing
    var cacheLine = FixedArray64<CChar>(repeating: 0)
}

/// The world struct manages all physics entities, dynamic simulation,  and asynchronous queries.
/// The world also contains efficient memory management facilities.
struct b3World {
    var stack = b3Stack()
    var broadPhase = b3BroadPhase()
    var constraintGraph = b3ConstraintGraph()

    /// Manifold allocators have one allocator for each manifold count.
    var manifoldAllocators = FixedArray8(repeating: b3BlockAllocator())
    var manifoldAllocatorMutex: UnsafeMutablePointer<b3Mutex>? = nil

    /// The body id pool is used to allocate and recycle body ids. Body ids
    /// provide a stable identifier for users, but incur caches misses when used
    /// to access body data. Aligns with b3Body.
    var bodyIdPool = b3IdPool()

    /// This is a sparse array that maps body ids to the body data
    /// stored in solver sets. As sims move within a set or across set.
    /// Indices come from id pool.
    var bodies = b3Array<b3Body>()

    /// Provides free list for solver sets.
    var solverSetIdPool = b3IdPool()

    /// Solvers sets allow body sims to be stored in contiguous arrays. The first holds static bodies. The second set
    /// holds disabled bodies. The third holds awake bodies. A growable array holds the sleeping islands.
    /// This is split up so that the static set can be accessed without being remapped during a static query while
    /// the physics step is concurrently putting an island to sleep (race condition).
    var fixedSets = FixedArray3(repeating: b3SolverSet())
    var sleepingSets = b3Array<b3SolverSet>()

    /// Used to create stable ids for joints
    var jointIdPool = b3IdPool()

    /// This is a sparse array that maps joint ids to the joint data stored in the constraint graph
    /// or in the solver sets.
    var joints = b3Array<b3Joint>()

    /// Used to create stable ids for contacts
    var contactIdPool = b3IdPool()

    /// This is a sparse array that maps contact ids to the contact data stored in the constraint graph
    /// or in the solver sets.
    var contacts = b3Array<b3Contact>()

    /// Used to create stable ids for islands
    var islandIdPool = b3IdPool()

    /// This is a sparse array that maps island ids to the island data stored in the solver sets.
    var islands = b3Array<b3Island>()

    var shapeIdPool = b3IdPool()

    /// These are sparse arrays that point into the pools above
    var shapes = b3Array<b3Shape>()

    /// This follows the shape array and is split out for the hot path in the narrow phase.
    var fatAABBs = b3Array<b3AABB>()

    /// Compound shapes are static only, so only the broad-phase static pass can meet one. This
    /// lets a world without compounds skip the shape type read in the pair batch.
    var compoundShapeCount: Int32 = 0

    /// Reference counted store of shared hull data keyed by content. Shapes hold a
    /// pointer to the hull stored in the db. Type erased to avoid leaking the verstable map
    /// type into this header.
    var hullDatabase: UnsafeMutableRawPointer? = nil

    /// Name cache for shape and body names. This works with recording.
    var names = b3NameCache()

    /// This is a dense array of sensor data.
    var sensors = b3Array<b3Sensor>()

    /// Per thread storage
    var taskContexts = b3Array<b3TaskContext>()
    var sensorTaskContexts = b3Array<b3SensorTaskContext>()

    var bodyMoveEvents = b3Array<b3BodyMoveEvent>()
    var sensorBeginEvents = b3Array<b3SensorBeginTouchEvent>()
    var contactBeginEvents = b3Array<b3ContactBeginTouchEvent>()

    /// End events are double buffered so that the user doesn't need to flush events
    var sensorEndEvents = FixedArray2(repeating: b3Array<b3SensorEndTouchEvent>())
    var contactEndEvents = FixedArray2(repeating: b3Array<b3ContactEndTouchEvent>())
    var endEventArrayIndex: Int32 = 0

    var contactHitEvents = b3Array<b3ContactHitEvent>()
    var jointEvents = b3Array<b3JointEvent>()

    /// Used to track debug draw
    var debugBodySet = b3BitSet()
    var debugJointSet = b3BitSet()
    var debugContactSet = b3BitSet()
    var debugIslandSet = b3BitSet()
    var createDebugShape: b3CreateDebugShapeCallback? = nil
    var destroyDebugShape: b3DestroyDebugShapeCallback? = nil
    var userDebugShapeContext: UnsafeMutableRawPointer? = nil

    /// Id that is incremented every time step
    var stepIndex: UInt64 = 0

    /// Identify islands for splitting as follows:
    /// - I want to split islands so smaller islands can sleep
    /// - when a body comes to rest and its sleep timer trips, I can look at the island and flag it for splitting
    ///   if it has removed constraints
    /// - islands that have removed constraints must be put split first because I don't want to wake bodies incorrectly
    /// - otherwise I can use the awake islands that have bodies wanting to sleep as the splitting candidates
    /// - if no bodies want to sleep then there is no reason to perform island splitting
    var splitIslandId: Int32 = 0

    var gravity = b3Vec3()
    var hitEventThreshold: Float = 0
    var restitutionThreshold: Float = 0
    var restitutionIterations: Int32 = 0
    var enableRestitutionPropagation: Bool = false
    var maxLinearSpeed: Float = 0
    var isotropicInertiaTolerance: Float = 0
    var contactSpeed: Float = 0
    var contactHertz: Float = 0
    var contactDampingRatio: Float = 0
    var contactRecycleDistance: Float = 0

    var frictionCallback: b3FrictionCallback? = nil
    var restitutionCallback: b3RestitutionCallback? = nil

    var generation: UInt16 = 0

    var profile = b3Profile()
    var satCallCount: Int32 = 0
    var satCacheHitCount: Int32 = 0
    var manifoldCounts = FixedArray8<Int32>(repeating: 0)

    var maxCapacity = b3Capacity()

    var preSolveFcn: b3PreSolveFcn? = nil
    var preSolveContext: UnsafeMutableRawPointer? = nil

    var customFilterFcn: b3CustomFilterFcn? = nil
    var customFilterContext: UnsafeMutableRawPointer? = nil

    var workerCount: Int32 = 0
    var simdWidth: Int32 = 0
    var enqueueTaskFcn: b3EnqueueTaskCallback? = nil
    var finishTaskFcn: b3FinishTaskCallback? = nil
    var userTaskContext: UnsafeMutableRawPointer? = nil
    var stepContext: UnsafeMutablePointer<b3StepContext>? = nil

    /// C's `struct b3Scheduler*`: the scheduler isn't ported (tasks run
    /// inline), so this is opaque and stays nil.
    var scheduler: UnsafeMutableRawPointer? = nil
    var useScheduler: Bool = false

    var userData: UnsafeMutableRawPointer? = nil

    /// Non-NULL while a recording session is active. Set by b3World_StartRecording,
    /// cleared by b3World_StopRecording. Hooks in mutators check this before writing.
    /// (C's `struct b3Recording*`: recording isn't ported, so this is opaque
    /// and stays nil.)
    var recording: UnsafeMutableRawPointer? = nil

    /// latest inverse sub-step
    var inv_h: Float = 0

    /// latest inverse full-step
    var inv_dt: Float = 0

    var worldId: UInt16 = 0

    var enableSleep: Bool = false

    /// This indicates there is a world write operation in progress. This is for debugging and
    /// not a real mutex. This should have minimal performance impact.
    var locked: Bool = false
    var enableWarmStarting: Bool = false
    var enableContinuous: Bool = false
    var enableSpeculative: Bool = false
    var inUse: Bool = false
}

// MARK: The world array

/// physics_world.c's `b3World b3_worlds[B3_MAX_WORLDS]`: zeroed, as C's
/// static array is, allocated on first use and never freed.
nonisolated(unsafe) let b3_worlds: UnsafeMutablePointer<b3World> = {
    let count = Int(B3_MAX_WORLDS)
    let byteCount = count * MemoryLayout<b3World>.stride
    let memory = UnsafeMutableRawPointer.allocate(byteCount: byteCount, alignment: MemoryLayout<b3World>.alignment)
    memory.initializeMemory(as: UInt8.self, repeating: 0, count: byteCount)
    return memory.bindMemory(to: b3World.self, capacity: count)
}()

// MARK: Inline functions

@inline(__always)
func b3GetSolverSet(_ world: UnsafeMutablePointer<b3World>, _ setIndex: Int32) -> UnsafeMutablePointer<b3SolverSet> {
    if setIndex < b3_firstSleepingSet {
        B3_ASSERT(0 <= setIndex)
        return b3GetFixedSolverSets(world) + Int(setIndex)
    }

    return b3Array_Get(world.pointee.sleepingSets, setIndex - b3_firstSleepingSet)
}

@inline(__always)
func b3GetFixedSolverSet(_ world: UnsafeMutablePointer<b3World>, _ setIndex: Int32) -> UnsafeMutablePointer<b3SolverSet> {
    B3_ASSERT(0 <= setIndex && setIndex < b3_firstSleepingSet)
    return b3GetFixedSolverSets(world) + Int(setIndex)
}

@inline(__always)
func b3GetSolverSetCount(_ world: UnsafePointer<b3World>) -> Int32 {
    b3_firstSleepingSet + world.pointee.sleepingSets.count
}

/// C's `world->fixedSets`, the array as a pointer to its first set.
@inline(__always)
func b3GetFixedSolverSets(_ world: UnsafeMutablePointer<b3World>) -> UnsafeMutablePointer<b3SolverSet> {
    UnsafeMutableRawPointer(b3Address(of: &world.pointee.fixedSets.storage)).assumingMemoryBound(to: b3SolverSet.self)
}

/// C's `world->manifoldAllocators + index`.
@inline(__always)
func b3GetManifoldAllocator(_ world: UnsafeMutablePointer<b3World>, _ index: Int32) -> UnsafeMutablePointer<b3BlockAllocator> {
    UnsafeMutableRawPointer(b3Address(of: &world.pointee.manifoldAllocators.storage)).assumingMemoryBound(to: b3BlockAllocator.self)
        + Int(index)
}

@inline(__always)
func b3AllocateManifolds(_ world: UnsafeMutablePointer<b3World>, _ count: Int32) -> UnsafeMutablePointer<b3Manifold>? {
    if count == 0 {
        return nil
    }

    B3_ASSERT(count <= B3_MAX_MANIFOLDS)

    // Need lock because this is called from the parallel narrow phase.
    b3LockMutex(world.pointee.manifoldAllocatorMutex)
    let manifolds = b3AllocateElement(&b3GetManifoldAllocator(world, count - 1).pointee)
    b3UnlockMutex(world.pointee.manifoldAllocatorMutex)
    let byteCount = Int(count) * MemoryLayout<b3Manifold>.stride
    manifolds.initializeMemory(as: UInt8.self, repeating: 0, count: byteCount)
    return manifolds.bindMemory(to: b3Manifold.self, capacity: Int(count))
}

@inline(__always)
func b3FreeManifolds(_ world: UnsafeMutablePointer<b3World>, _ manifolds: UnsafeMutablePointer<b3Manifold>?, _ count: Int32) {
    if count == 0 {
        return
    }

    B3_ASSERT(count <= B3_MAX_MANIFOLDS)

    b3LockMutex(world.pointee.manifoldAllocatorMutex)
    b3FreeElement(&b3GetManifoldAllocator(world, count - 1).pointee, UnsafeMutableRawPointer(manifolds!))
    b3UnlockMutex(world.pointee.manifoldAllocatorMutex)
}
