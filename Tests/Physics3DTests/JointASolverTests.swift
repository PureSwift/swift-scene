//
//  JointASolverTests.swift
//  Physics3DTests
//
//  The per-type solver functions of RevoluteJoint.swift, PrismaticJoint.swift,
//  WeldJoint.swift, ParallelJoint.swift and MotionLockJoint.swift against
//  Box3D's, bit for bit, on real step state.
//
//  A seeded Box3D world of these joints (Oracle+JointA.swift) is stepped
//  through the pull API, so Box3D prepares each step context itself. When the
//  solver task comes up, before and after Box3D runs it, every awake joint of
//  these types in the constraint graph (the overflow color included) goes
//  through prepare, warm start, solve with bias and solve without bias, then
//  its force and torque: each function runs on the C memory with Box3D's code,
//  the bytes it may write (the body states and the joint sim) are saved, then
//  restored and the same function runs with Physics3D's code (reading the
//  memory with Physics3D's layouts, which the layout tests check), and the
//  bytes are compared. A third pass first perturbs the body states' velocities
//  and deltas, so the solve sees substep rotations and separations. Each pass
//  continues on Box3D's results and the memory is restored at its end, so the
//  step goes on as Box3D's own.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

extension WorldSuites {

    @Suite struct JointASolverTests {

        init() {
            C.syncWorldGenerations()
        }

        @Test(arguments: 0 ..< UInt64(40))
        func jointFunctionsAreBox3Ds(seed: UInt64) {
            var r = Random(seed: 51_000 &+ seed)
            let scene = JointAScene(&r, both: false, shapes: r.int(0 ... 4) != 0)
            defer { scene.destroy() }

            var tally = JointATally()
            for step in 0 ..< r.int(10 ... 40) {
                if r.int(0 ... 9) == 0 {
                    CBox3D.b3World_EnableWarmStarting(scene.cWorld, r.int(0 ... 2) != 0)
                }
                let timeStep: Float = r.int(0 ... 4) == 0 ? 1.0 / 30.0 : 1.0 / 60.0
                let subStepCount = Int32(r.int(1 ... 6))
                if let mismatch = jointAStep(scene.cWorld, timeStep, subStepCount, &tally, &r) {
                    Issue.record("seed \(seed) step \(step): \(mismatch)")
                    return
                }
            }
        }

        /// Every function and the branches worth naming ran, across seeds.
        @Test func functionsCoverTheJoints() {
            var tally = JointATally()
            for seed in 0 ..< UInt64(24) {
                var r = Random(seed: 52_000 &+ seed)
                let scene = JointAScene(&r, both: false)
                defer { scene.destroy() }
                for _ in 0 ..< 20 {
                    if let mismatch = jointAStep(scene.cWorld, 1.0 / 60.0, Int32(r.int(1 ... 4)), &tally, &r) {
                        Issue.record("seed \(seed): \(mismatch)")
                        return
                    }
                }
            }
            for kind in jointAKinds {
                for function in ["prepare", "warm start", "solve", "relax", "force", "torque"] {
                    let name = "\(jointKindNames[kind]) \(function)"
                    #expect(tally.calls[name, default: 0] > 0, "\(name) never ran")
                }
            }
            for name in ["static body", "fixed rotation", "no warm starting", "motion lock diagonal", "motion lock 1 axis",
                         "motion lock 2 axes", "motion lock 3 axes", "motion lock angular"] {
                #expect(tally.calls[name, default: 0] > 0, "\(name) never seen")
            }
        }
    }
}

/// Calls by name.
struct JointATally {
    var calls: [String: Int] = [:]

    mutating func count(_ name: String) {
        calls[name, default: 0] += 1
    }
}

/// Steps a C world with Box3D's pull API, checking every joint of these types
/// around the solver task. Returns the first difference.
func jointAStep(
    _ worldId: CBox3D.b3WorldId, _ timeStep: Float, _ subStepCount: Int32, _ tally: inout JointATally, _ r: inout Random
) -> String? {
    var mismatch: String?
    var batch = CBox3D.b3World_BeginStep(worldId, timeStep, subStepCount)
    while batch.count > 0 {
        for i in 0 ..< Int(batch.count) {
            let task = batch.tasks![i]
            if task.type == CBox3D.b3_taskSolver {
                let world = C.world(worldId)
                if mismatch == nil {
                    mismatch = jointACheckAll(world, world.pointee.stepContext!, perturb: false, &tally, &r)
                }
                if mismatch == nil {
                    mismatch = jointACheckAll(world, world.pointee.stepContext!, perturb: true, &tally, &r)
                }
                task.fcn!(task.context)
                if mismatch == nil {
                    mismatch = jointACheckAll(world, world.pointee.stepContext!, perturb: false, &tally, &r)
                }
            } else {
                task.fcn!(task.context)
            }
        }
        batch = CBox3D.b3World_ContinueStep(worldId)
    }
    return mismatch
}

/// A span of C memory the joint functions may write.
private struct JointARegion {
    let name: String
    let base: UnsafeMutableRawPointer
    let count: Int

    var bytes: [UInt8] {
        Array(UnsafeRawBufferPointer(start: base, count: count))
    }

    func restore(_ saved: [UInt8]) {
        saved.withUnsafeBytes { base.copyMemory(from: $0.baseAddress!, byteCount: count) }
    }
}

/// Runs the joint functions of every awake joint of these types with both
/// libraries' code, then restores the memory.
private func jointACheckAll(
    _ world: P3World, _ context: UnsafeMutablePointer<Physics3D.b3StepContext>, perturb: Bool, _ tally: inout JointATally,
    _ r: inout Random
) -> String? {
    let awakeSet = Physics3D.b3GetSolverSet(world, Physics3D.b3_awakeSet)
    let states = awakeSet.pointee.bodyStates
    guard states.count > 0, context.pointee.states != nil else {
        return nil
    }
    let stateRegion = JointARegion(
        name: "body states", base: UnsafeMutableRawPointer(states.data!), count: Int(states.count) * MemoryLayout<Physics3D.b3BodyState>.stride
    )
    let savedStates = stateRegion.bytes
    let savedWarmStarting = context.pointee.enableWarmStarting
    defer {
        stateRegion.restore(savedStates)
        context.pointee.enableWarmStarting = savedWarmStarting
    }

    if perturb {
        for i in 0 ..< Int(states.count) {
            let state = states.data! + i
            state.pointee.linearVelocity = Physics3D.b3Add(state.pointee.linearVelocity, r.vec3(-1 ... 1))
            state.pointee.angularVelocity = Physics3D.b3Add(state.pointee.angularVelocity, r.vec3(-2 ... 2))
            state.pointee.deltaPosition = r.vec3(-0.1 ... 0.1)
            let q = r.quat()
            // A small rotation: most of the way to identity.
            state.pointee.deltaRotation = Physics3D.b3NormalizeQuat(
                Physics3D.b3Quat(v: Physics3D.b3MulSV(0.1, q.v), s: q.s < 0 ? q.s - 1 : q.s + 1)
            )
        }
    }
    if r.int(0 ... 5) == 0 {
        context.pointee.enableWarmStarting = !context.pointee.enableWarmStarting
    }

    let colors = Physics3D.b3ConstraintGraphColors(context.pointee.graph!)
    for c in 0 ..< Int(Physics3D.B3_GRAPH_COLOR_COUNT) {
        let jointSims = colors[c].jointSims
        for j in 0 ..< Int(jointSims.count) {
            let base = jointSims.data! + j
            guard let kind = jointAKind(base.pointee.type) else {
                continue
            }
            let jointRegion = JointARegion(name: "joint sim", base: UnsafeMutableRawPointer(base), count: MemoryLayout<Physics3D.b3JointSim>.stride)
            let savedJoint = jointRegion.bytes
            defer { jointRegion.restore(savedJoint) }
            if let mismatch = jointACheck(world, context, base, kind, [stateRegion, jointRegion], &tally) {
                return "color \(c) joint \(base.pointee.jointId) (\(jointKindNames[kind])): \(mismatch)"
            }
        }
    }
    return nil
}

private func jointAKind(_ type: Physics3D.b3JointType) -> Int? {
    for kind in jointAKinds where jointAType(kind) == type {
        return kind
    }
    return nil
}

/// Prepare, warm start, solve with and without bias, force and torque of one
/// joint, each with both libraries' code from the same bytes; each continues
/// on Box3D's results.
private func jointACheck(
    _ world: P3World, _ context: UnsafeMutablePointer<Physics3D.b3StepContext>, _ base: UnsafeMutablePointer<Physics3D.b3JointSim>,
    _ kind: Int, _ regions: [JointARegion], _ tally: inout JointATally
) -> String? {
    let rawBase = UnsafeMutableRawPointer(base)
    let rawContext = UnsafeMutableRawPointer(context)
    let rawWorld = UnsafeMutableRawPointer(world)
    let name = jointKindNames[kind]

    func compare(_ function: String, _ theirs: () -> Void, _ ours: () -> Void) -> String? {
        let saved = regions.map(\.bytes)
        theirs()
        let cBytes = regions.map(\.bytes)
        for (region, bytes) in zip(regions, saved) {
            region.restore(bytes)
        }
        ours()
        let sBytes = regions.map(\.bytes)
        for (region, bytes) in zip(regions, cBytes) {
            region.restore(bytes)
        }
        tally.count("\(name) \(function)")
        for k in 0 ..< regions.count where sBytes[k] != cBytes[k] {
            let offset = zip(sBytes[k], cBytes[k]).enumerated().first { $0.element.0 != $0.element.1 }!.offset
            return "\(function): \(regions[k].name) differ at byte \(offset) of \(regions[k].count)"
        }
        return nil
    }

    func compareVector(_ function: String, _ theirs: CBox3D.b3Vec3, _ ours: Physics3D.b3Vec3) -> String? {
        tally.count("\(name) \(function)")
        return bytes(theirs) == bytes(ours) ? nil : "\(function): \(theirs) vs \(ours)"
    }

    // Prepare
    let prepared: String?
    switch kind {
    case 2:
        prepared = compare("prepare", { CBox3DInternal.b3PrepareMotionLockJoint(rawBase, rawContext) }, { Physics3D.b3PrepareMotionLockJoint(base, context) })
    case 5:
        prepared = compare("prepare", { CBox3DInternal.b3PrepareParallelJoint(rawBase, rawContext) }, { Physics3D.b3PrepareParallelJoint(base, context) })
    case 7:
        prepared = compare("prepare", { CBox3DInternal.b3PreparePrismaticJoint(rawBase, rawContext) }, { Physics3D.b3PreparePrismaticJoint(base, context) })
    case 8:
        prepared = compare("prepare", { CBox3DInternal.b3PrepareRevoluteJoint(rawBase, rawContext) }, { Physics3D.b3PrepareRevoluteJoint(base, context) })
    default:
        prepared = compare("prepare", { CBox3DInternal.b3PrepareWeldJoint(rawBase, rawContext) }, { Physics3D.b3PrepareWeldJoint(base, context) })
    }
    if let prepared {
        return prepared
    }

    // What the prepared joint covers.
    if base.pointee.fixedRotation {
        tally.count("fixed rotation")
    }
    if context.pointee.enableWarmStarting == false {
        tally.count("no warm starting")
    }
    let bodyA = Physics3D.b3Array_Get(world.pointee.bodies, base.pointee.bodyIdA)
    let bodyB = Physics3D.b3Array_Get(world.pointee.bodies, base.pointee.bodyIdB)
    if bodyA.pointee.setIndex == Physics3D.b3_staticSet || bodyB.pointee.setIndex == Physics3D.b3_staticSet {
        tally.count("static body")
    }
    if kind == 2 {
        let lock = base.pointee.motionLockJoint
        let axes = (0 ..< 3).filter { lock.lockLinear[$0] }.count
        if axes > 0 {
            tally.count(axes == 1 ? "motion lock 1 axis" : "motion lock \(axes) axes")
            if lock.diagonal {
                tally.count("motion lock diagonal")
            }
        }
        if lock.lockRotationXY {
            tally.count("motion lock angular")
        }
    }

    // Warm start, solve and relax
    for (function, useBias) in [("warm start", false), ("solve", true), ("relax", false)] {
        let mismatch: String?
        let warm = function == "warm start"
        switch kind {
        case 2:
            mismatch = compare(
                function,
                { warm ? CBox3DInternal.b3WarmStartMotionLockJoint(rawBase, rawContext) : CBox3DInternal.b3SolveMotionLockJoint(rawBase, rawContext, useBias) },
                { warm ? Physics3D.b3WarmStartMotionLockJoint(base, context) : Physics3D.b3SolveMotionLockJoint(base, context, useBias) }
            )
        case 5:
            mismatch = compare(
                function,
                { warm ? CBox3DInternal.b3WarmStartParallelJoint(rawBase, rawContext) : CBox3DInternal.b3SolveParallelJoint(rawBase, rawContext) },
                { warm ? Physics3D.b3WarmStartParallelJoint(base, context) : Physics3D.b3SolveParallelJoint(base, context) }
            )
        case 7:
            mismatch = compare(
                function,
                { warm ? CBox3DInternal.b3WarmStartPrismaticJoint(rawBase, rawContext) : CBox3DInternal.b3SolvePrismaticJoint(rawBase, rawContext, useBias) },
                { warm ? Physics3D.b3WarmStartPrismaticJoint(base, context) : Physics3D.b3SolvePrismaticJoint(base, context, useBias) }
            )
        case 8:
            mismatch = compare(
                function,
                { warm ? CBox3DInternal.b3WarmStartRevoluteJoint(rawBase, rawContext) : CBox3DInternal.b3SolveRevoluteJoint(rawBase, rawContext, useBias) },
                { warm ? Physics3D.b3WarmStartRevoluteJoint(base, context) : Physics3D.b3SolveRevoluteJoint(base, context, useBias) }
            )
        default:
            mismatch = compare(
                function,
                { warm ? CBox3DInternal.b3WarmStartWeldJoint(rawBase, rawContext) : CBox3DInternal.b3SolveWeldJoint(rawBase, rawContext, useBias) },
                { warm ? Physics3D.b3WarmStartWeldJoint(base, context) : Physics3D.b3SolveWeldJoint(base, context, useBias) }
            )
        }
        if let mismatch {
            return mismatch
        }
    }

    // Force and torque, read from the world's inverse substep.
    switch kind {
    case 2:
        return compareVector("force", CBox3DInternal.b3GetMotionLockJointForce(rawWorld, rawBase), Physics3D.b3GetMotionLockJointForce(world, base))
            ?? compareVector("torque", CBox3DInternal.b3GetMotionLockJointTorque(rawWorld, rawBase), Physics3D.b3GetMotionLockJointTorque(world, base))
    case 5:
        tally.count("\(name) force")
        return compareVector("torque", CBox3DInternal.b3GetParallelJointTorque(rawWorld, rawBase), Physics3D.b3GetParallelJointTorque(world, base))
    case 7:
        return compareVector("force", CBox3DInternal.b3GetPrismaticJointForce(rawWorld, rawBase), Physics3D.b3GetPrismaticJointForce(world, base))
            ?? compareVector("torque", CBox3DInternal.b3GetPrismaticJointTorque(rawWorld, rawBase), Physics3D.b3GetPrismaticJointTorque(world, base))
    case 8:
        return compareVector("force", CBox3DInternal.b3GetRevoluteJointForce(rawWorld, rawBase), Physics3D.b3GetRevoluteJointForce(world, base))
            ?? compareVector("torque", CBox3DInternal.b3GetRevoluteJointTorque(rawWorld, rawBase), Physics3D.b3GetRevoluteJointTorque(world, base))
    default:
        return compareVector("force", CBox3DInternal.b3GetWeldJointForce(rawWorld, rawBase), Physics3D.b3GetWeldJointForce(world, base))
            ?? compareVector("torque", CBox3DInternal.b3GetWeldJointTorque(rawWorld, rawBase), Physics3D.b3GetWeldJointTorque(world, base))
    }
}
