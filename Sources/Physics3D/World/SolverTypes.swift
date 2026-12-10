//
//  SolverTypes.swift
//  Physics3D
//
//  The types of Box3D's solver.h and contact_solver.h, laid out as C lays
//  them out, and their static inline functions (`b3MakeSoft`); and the wide
//  constraint types of contact_solver_wide.inl, as wide4.c builds them (the
//  `W4` types, with the width-neutral names the .inl uses). The functions
//  of solver.c, contact_solver.c and contact_solver_wide.inl come with them.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  The solver runs single-threaded (tasks run inline, one worker), but the
//  step context keeps every field of C's, its task arrays and the padding
//  arrays between atomics included, so its layout is C's.
//
//  The wide types have C's sizes and field offsets, with explicit padding
//  where C's `_Alignas( B3_WIDE_ALIGNMENT )` and 16-byte NEON vectors pad.
//  Their alignment isn't C's 16: `b3FloatW4` is four plain floats (see
//  SIMD.swift), aligned to 4. Box3D allocates them from the arena, which
//  aligns every allocation to `B3_ARENA_ALIGNMENT` (16) anyway.
//

// MARK: solver.h

struct b3StepPhase: RawRepresentable, Equatable {
    var rawValue: UInt32

    @inline(__always)
    init(rawValue: UInt32) {
        self.rawValue = rawValue
    }
}

let b3_stepIdle = b3StepPhase(rawValue: 0)
let b3_stepBegin = b3StepPhase(rawValue: 1)
let b3_stepCrossPairs = b3StepPhase(rawValue: 2)
let b3_stepSelfPairs = b3StepPhase(rawValue: 3)
let b3_stepCollide = b3StepPhase(rawValue: 4)
let b3_stepSolve = b3StepPhase(rawValue: 5)
let b3_stepFinalize = b3StepPhase(rawValue: 6)
let b3_stepBullets = b3StepPhase(rawValue: 7)
let b3_stepSensors = b3StepPhase(rawValue: 8)

struct b3StepTask {
    var fcn: b3TaskCallback? = nil
    var context: UnsafeMutableRawPointer? = nil
    var stepContext: UnsafeMutablePointer<b3StepContext>? = nil
}

struct b3WorkerContext {
    var context: UnsafeMutablePointer<b3StepContext>? = nil
    var workerIndex: Int32 = 0

    /// C's tail padding, so the size is C's.
    private var tailPadding: UInt32 = 0

    @inline(__always)
    init(context: UnsafeMutablePointer<b3StepContext>? = nil, workerIndex: Int32 = 0) {
        self.context = context
        self.workerIndex = workerIndex
    }
}

let B3_STEP_TASK_CAPACITY: Int32 = B3_MAX_WORKERS + 2

/// Solver stages
struct b3SolverStageType: RawRepresentable, Equatable {
    var rawValue: UInt32

    @inline(__always)
    init(rawValue: UInt32) {
        self.rawValue = rawValue
    }
}

let b3_stagePrepareJoints = b3SolverStageType(rawValue: 0)
let b3_stagePrepareWideContacts = b3SolverStageType(rawValue: 1)
let b3_stagePrepareContacts = b3SolverStageType(rawValue: 2)
let b3_stageIntegrateVelocities = b3SolverStageType(rawValue: 3)
let b3_stageWarmStart = b3SolverStageType(rawValue: 4)
let b3_stageSolve = b3SolverStageType(rawValue: 5)
let b3_stageIntegratePositions = b3SolverStageType(rawValue: 6)
let b3_stageRelax = b3SolverStageType(rawValue: 7)
let b3_stageRestitution = b3SolverStageType(rawValue: 8)
let b3_stageStoreWideImpulses = b3SolverStageType(rawValue: 9)
let b3_stageStoreImpulses = b3SolverStageType(rawValue: 10)

struct b3SolverBlockType: RawRepresentable, Equatable {
    var rawValue: UInt32

    @inline(__always)
    init(rawValue: UInt32) {
        self.rawValue = rawValue
    }
}

/// Block for iterating across bodies.
let b3_bodyBlock = b3SolverBlockType(rawValue: 0)

/// Block for iterating across joints. For prepare.
let b3_jointBlock = b3SolverBlockType(rawValue: 1)

/// Block for iterating across wide contacts. For prepare and store.
let b3_wideContactBlock = b3SolverBlockType(rawValue: 2)

/// Block for iterating across contacts. For prepare and store.
let b3_contactBlock = b3SolverBlockType(rawValue: 3)

/// Block for iterating across joints of a single graph color.
let b3_graphJointBlock = b3SolverBlockType(rawValue: 4)

/// Block for iterating across wide contacts of a single graph color.
let b3_graphWideContactBlock = b3SolverBlockType(rawValue: 5)

/// Block for iterating across contacts of a single graph color.
let b3_graphContactBlock = b3SolverBlockType(rawValue: 6)

/// Solver block describes a multithreaded unit of work.
struct b3SolverBlock {
    var startIndex: Int32 = 0
    var count: UInt16 = 0
    /// b3SolverBlockType
    var blockType: UInt8 = 0
    var colorIndex: UInt8 = 0
}

/// A unit of multithreaded work along with atomic synchronization. The syncIndex grows
/// monotonically allowing the solver block to be re-used across sub-steps.
struct b3SyncBlock {
    var block = b3SolverBlock()
    var syncIndex = b3AtomicInt()
}

/// Each stage must be completed before going to the next stage.
/// Non-iterative stages use a stage instance once while iterative stages re-use the same instance each iteration.
struct b3SolverStage {
    var blocks: UnsafeMutablePointer<b3SyncBlock>? = nil
    var type = b3SolverStageType(rawValue: 0)
    var blockCount: Int32 = 0
    var colorIndex: UInt8 = 0
    var completionCount = b3AtomicInt()
}

/// Constraint softness
struct b3Softness {
    var biasRate: Float
    var massScale: Float
    var impulseScale: Float

    @inline(__always)
    init(biasRate: Float = 0, massScale: Float = 0, impulseScale: Float = 0) {
        self.biasRate = biasRate
        self.massScale = massScale
        self.impulseScale = impulseScale
    }
}

/// Prepare/store run as a flat parallel-for over the whole wide-constraint
/// range. Each span maps a slice of that range back to the owning color's
/// contacts so workers can decode flat wide-slot indices without touching
/// graph state. The spans array has one entry per active color plus a sentinel
/// whose start == wideContactCount.
struct b3WidePrepareSpan {
    var start: Int32 = 0
    var count: Int32 = 0
    var contacts: UnsafeMutablePointer<Int32>? = nil
}

struct b3MeshPrepareSpan {
    var start: Int32 = 0
    var count: Int32 = 0
    var contacts: UnsafeMutablePointer<b3ContactSpec>? = nil
    var order: UnsafeMutablePointer<Int32>? = nil
}

struct b3JointPrepareSpan {
    var start: Int32 = 0
    var count: Int32 = 0
    var joints: UnsafeMutablePointer<b3JointSim>? = nil
}

/// Context for a time step. Recreated each time step.
struct b3StepContext {
    var phase = b3_stepIdle
    var pairsUpdated: Bool = false
    var treeStaged: Bool = false
    var treeLaunched: Bool = false
    var solveSkipped: Bool = false
    var joinTree: Bool = false
    var signalSemaphores: Bool = false

    var batchTaskBase: Int32 = 0
    var batchTaskCount: Int32 = 0
    var taskCount: Int32 = 0
    var enqueueCount: Int32 = 0

    var tasks = FixedArray34(repeating: b3Task())
    var stepTasks = FixedArray34(repeating: b3StepTask())

    var parallelFor = b3ParallelForShared()
    var parallelForTasks = FixedArray32(repeating: b3ParallelForTask())
    var workerContexts = FixedArray32(repeating: b3WorkerContext())

    var batchSemaphore: UnsafeMutablePointer<b3Semaphore>? = nil
    var treeSemaphore: UnsafeMutablePointer<b3Semaphore>? = nil

    var stepTicks: UInt64 = 0
    var pairTicks: UInt64 = 0
    var collideTicks: UInt64 = 0
    var solveTicks: UInt64 = 0
    var constraintTicks: UInt64 = 0
    var transformTicks: UInt64 = 0
    var bulletTicks: UInt64 = 0
    var sensorTicks: UInt64 = 0

    var awakeBodyCount: Int32 = 0
    var collideContactCount: Int32 = 0

    var bodyBlocks: UnsafeMutablePointer<b3SyncBlock>? = nil
    var convexBlocks: UnsafeMutablePointer<b3SyncBlock>? = nil
    var meshBlocks: UnsafeMutablePointer<b3SyncBlock>? = nil
    var jointBlocks: UnsafeMutablePointer<b3SyncBlock>? = nil
    var graphBlocks: UnsafeMutablePointer<b3SyncBlock>? = nil
    var meshLaneOrder: UnsafeMutablePointer<Int32>? = nil

    /// time step
    var dt: Float = 0

    /// inverse time step (0 if dt == 0).
    var inv_dt: Float = 0

    /// sub-step
    var h: Float = 0
    var inv_h: Float = 0

    var subStepCount: Int32 = 0

    var contactSoftness = b3Softness()
    var staticSoftness = b3Softness()

    var maxLinearVelocity: Float = 0

    var world: UnsafeMutablePointer<b3World>? = nil
    var graph: UnsafeMutablePointer<b3ConstraintGraph>? = nil

    /// shortcut to body states from awake set
    var states: UnsafeMutablePointer<b3BodyState>? = nil

    /// shortcut to body sims from awake set
    var sims: UnsafeMutablePointer<b3BodySim>? = nil

    /// array of all shape ids for shapes that have enlarged AABBs
    var enlargedShapes: UnsafeMutablePointer<Int32>? = nil
    var enlargedShapeCount: Int32 = 0

    /// Array of bullet bodies that need continuous collision handling
    var bulletBodies: UnsafeMutablePointer<Int32>? = nil
    var bulletBodyCount = b3AtomicInt()

    var anyRestitution = b3AtomicInt()

    /// Contact ids for simplified parallel-for access. Used in narrow-phase.
    /// These contacts may or may not be touching. They are associated with awake bodies.
    var awakeContactIndices: UnsafeMutablePointer<Int32>? = nil

    /// Flat view of the wide contact constraint array used by prepare and store.
    /// widePrepareSpans has activeColorCount + 1 entries, the last being a sentinel
    /// at wideContactCount. wideConstraints is the contiguous base
    /// pointer. Per-color slices live at colors[i].wideConstraints.
    var wideConstraints: UnsafeMutableRawPointer? = nil
    var widePrepareSpans = FixedArray25(repeating: b3WidePrepareSpan())
    var wideContactCount: Int32 = 0

    var wideMeshConstraints: UnsafeMutableRawPointer? = nil
    var wideMeshManifoldStarts: UnsafeMutablePointer<Int32>? = nil
    var meshPrepareSpans = FixedArray25(repeating: b3MeshPrepareSpan())
    var jointPrepareSpans = FixedArray25(repeating: b3JointPrepareSpan())

    var activeColorCount: Int32 = 0
    var workerCount: Int32 = 0

    var stages: UnsafeMutablePointer<b3SolverStage>? = nil
    var stageCount: Int32 = 0
    var orchestratorIndex: Int32 = 0
    var enableWarmStarting: Bool = false

    /// padding to prevent false sharing
    var padding1 = FixedArray64<CChar>(repeating: 0)

    /// This atomic is central to multi-threaded solver task synchronization.
    /// It prevents ABA problems by monotonically growing as the solver advances.
    /// This means a delayed worker thread will catch up without repeating already completed
    /// work (causing a race condition).
    /// sync index (16-bits) | stage type (16-bits)
    var atomicSyncBits = b3AtomicU32()

    /// padding to prevent false sharing
    var padding2 = FixedArray64<CChar>(repeating: 0)

    var orchestratorClaimed = b3AtomicInt()

    /// padding to prevent false sharing
    var padding3 = FixedArray64<CChar>(repeating: 0)

    var pendingCount = b3AtomicInt()
    var treePending = b3AtomicInt()

    /// C's tail padding, so the size is C's.
    private var tailPadding: UInt32 = 0
}

@inline(__always)
func b3MakeSoft(_ hertz: Float, _ zeta: Float, _ h: Float) -> b3Softness {
    if hertz == 0.0 {
        return b3Softness(biasRate: 0.0, massScale: 0.0, impulseScale: 0.0)
    }

    let omega: Float = 2.0 * B3_PI * hertz
    let a1: Float = 2.0 * zeta + h * omega
    let a2: Float = h * omega * a1
    let a3: Float = 1.0 / (1.0 + a2)

    // bias = w / (2 * z + hw)
    // massScale = hw * (2 * z + hw) / (1 + hw * (2 * z + hw))
    // impulseScale = 1 / (1 + hw * (2 * z + hw))

    // If z == 0
    // bias = 1/h
    // massScale = hw^2 / (1 + hw^2)
    // impulseScale = 1 / (1 + hw^2)

    // w -> inf
    // bias = 1/h
    // massScale = 1
    // impulseScale = 0

    // if w = pi / 4  * inv_h
    // massScale = (pi/4)^2 / (1 + (pi/4)^2) = pi^2 / (16 + pi^2) ~= 0.38
    // impulseScale = 1 / (1 + (pi/4)^2) = 16 / (16 + pi^2) ~= 0.62

    // In all cases:
    // massScale + impulseScale == 1

    return b3Softness(biasRate: omega / a1, massScale: a2 * a3, impulseScale: a3)
}

// MARK: contact_solver.h

/// This is used to make a contact point fully rigid with no push out for a time of impact.
/// It behaves like a speculative contact point that is slightly offset.
var B3_TOI_RIGID_SEPARATION: Float {
    0.01 * B3_LINEAR_SLOP
}

/// This is used in combination with B3_TOI_RIGID_SEPARATION to avoid making a deeper contact point rigid in a
/// secondary TOI (inner sphere fallback or second triangle). These deeper contact points need the push out.
var B3_TOI_RIGID_SEPARATION_LIMIT: Float {
    -B3_MESH_REST_OFFSET - B3_LINEAR_SLOP
}

struct b3ManifoldConstraintPoint {
    var rA = b3Vec3(), rB = b3Vec3()
    var baseSeparation: Float = 0
    var relativeVelocity: Float = 0
    var normalImpulse: Float = 0
    var totalNormalImpulse: Float = 0
    var restitutionImpulse: Float = 0
    var normalMass: Float = 0
    var leverArm: Float = 0
}

struct b3ManifoldConstraint {
    var points = FixedArray4(repeating: b3ManifoldConstraintPoint())
    var pointCount: Int32 = 0
    var normal = b3Vec3()
    var tangent1 = b3Vec3()
    var tangent2 = b3Vec3()
    /// Friction centers
    var centerA = b3Vec3(), centerB = b3Vec3()
    var twistMass: Float = 0
    var twistImpulse: Float = 0
    var tangentMass = b3Matrix2()
    var frictionImpulse = b3Vec2()
    var rollingImpulse = b3Vec3()
    var tangentVelocity1: Float = 0
    var tangentVelocity2: Float = 0
}

struct b3ContactConstraint {
    var constraints: UnsafeMutablePointer<b3ManifoldConstraint>? = nil
    var contact: UnsafeMutablePointer<b3Contact>? = nil
    var indexA: Int32 = 0
    var indexB: Int32 = 0
    var invMassA: Float = 0, invMassB: Float = 0
    var invIA = b3Matrix3(), invIB = b3Matrix3()
    var softness = b3Softness()
    var rollingMass = b3Matrix3()
    var friction: Float = 0
    var restitution: Float = 0
    var rollingResistance: Float = 0
    var manifoldCount: Int32 = 0
}

// MARK: contact_solver_wide.inl, 4 wide

/// Wide vec2
struct b3Vec2W4 {
    var x = b3FloatW4(), y = b3FloatW4()
}

/// Wide quaternion
struct b3QuatW4 {
    var V = b3Vec3W4()
    var S = b3FloatW4()
}

/// Wide symmetric matrix2
struct b3SymMatrix2W4 {
    var cxx = b3FloatW4(), cxy = b3FloatW4(), cyy = b3FloatW4()
}

/// Wide symmetric matrix3
struct b3SymMatrix3W4 {
    var cxx = b3FloatW4(), cxy = b3FloatW4(), cxz = b3FloatW4(), cyy = b3FloatW4(), cyz = b3FloatW4(), czz = b3FloatW4()
}

struct b3Matrix3W4 {
    var cx = b3Vec3W4(), cy = b3Vec3W4(), cz = b3Vec3W4()
}

// Soft contact constraints with sub-stepping support
// Uses fixed anchors for Jacobians for better behavior on rolling shapes (circles & capsules)
// http://mmacklin.com/smallsteps.pdf
// https://box2d.org/files/ErinCatto_SoftConstraints_GDC2011.pdf

struct b3ContactConstraintPointW4 {
    var anchorAs = b3Vec3W4(), anchorBs = b3Vec3W4()
    var baseSeparations = b3FloatW4()
    var normalImpulses = b3FloatW4()
    var totalNormalImpulses = b3FloatW4()
    var normalMasses = b3FloatW4()
    var leverArms = b3FloatW4()
    var relativeVelocities = b3FloatW4()
    var restitutionImpulses = b3FloatW4()
}

struct b3ContactManifoldW4 {
    var normal = b3Vec3W4()

    var tangent1 = b3Vec3W4()
    var tangent2 = b3Vec3W4()

    /// Friction centers
    var centerA = b3Vec3W4(), centerB = b3Vec3W4()
    var twistMass = b3FloatW4()
    var twistImpulse = b3FloatW4()
    var tangentMass = b3SymMatrix2W4()
    var frictionImpulse = b3Vec2W4()
    var rollingImpulse = b3Vec3W4()
    var rollingMask = b3FloatW4()
    var tangentVelocity1 = b3FloatW4()
    var tangentVelocity2 = b3FloatW4()

    var pointCount: Int32 = 0

    /// C's padding up to `points`, whose wide floats are aligned to 16.
    private var pointsPadding: (UInt32, UInt32, UInt32) = (0, 0, 0)

    var points = FixedArray4(repeating: b3ContactConstraintPointW4())
}

/// Solves one contact per lane
struct b3ContactConstraintW4 {
    /// These are base 1
    var indexA = FixedArray4<Int32>(repeating: 0)
    var indexB = FixedArray4<Int32>(repeating: 0)

    var contacts = FixedArray4<UnsafeMutablePointer<b3Contact>?>(repeating: nil)

    var invMassA = b3FloatW4(), invMassB = b3FloatW4()
    var invIA = b3SymMatrix3W4(), invIB = b3SymMatrix3W4()
    var rollingMass = b3SymMatrix3W4()
    var friction = b3FloatW4()
    var rollingResistance = b3FloatW4()
    var restitution = b3FloatW4()

    var manifoldCount: Int32 = 0

    /// C's tail padding, up to a multiple of `B3_WIDE_ALIGNMENT`.
    private var tailPadding: (UInt32, UInt32, UInt32) = (0, 0, 0)
}

struct b3ConvexConstraintW4 {
    var base = b3ContactConstraintW4()
    var manifold = b3ContactManifoldW4()
}

/// wide version of b3BodyState
struct b3BodyStateW4 {
    var v = b3Vec3W4()
    var w = b3Vec3W4()
    var dp = b3Vec3W4()
    var dq = b3QuatW4()
}

// The width-neutral names of contact_solver_wide.inl (`B3_WIDE( name )`).
typealias b3Vec2W = b3Vec2W4
typealias b3QuatW = b3QuatW4
typealias b3SymMatrix2W = b3SymMatrix2W4
typealias b3SymMatrix3W = b3SymMatrix3W4
typealias b3Matrix3W = b3Matrix3W4
typealias b3ContactConstraintPointWide = b3ContactConstraintPointW4
typealias b3ContactManifoldWide = b3ContactManifoldW4
typealias b3ContactConstraintWide = b3ContactConstraintW4
typealias b3ConvexConstraintWide = b3ConvexConstraintW4
typealias b3BodyStateW = b3BodyStateW4
