//
//  JointCSolverTests.swift
//  Physics3DTests
//
//  spherical_joint.c, motor_joint.c, mover_joint.c and pogo_joint.c
//  (SphericalJoint.swift, MotorJoint.swift, MoverJoint.swift,
//  PogoJoint.swift) against Box3D's, bit for bit, on real step state.
//
//  A seeded C world (dynamic, kinematic and static bodies, with and without
//  shapes, some with fixed rotation, on a static ground) holds joints of the
//  four kinds with random frames and every option of their definitions. It
//  is stepped by Box3D through the pull API (`b3World_BeginStep` and
//  `b3World_ContinueStep`), so Box3D prepares each step context itself.
//  Before the step's solver task runs, every awake joint of the four kinds
//  is probed on that context: prepare, then warm start, solve with bias and
//  solve without (the motor and mover joints solve without a bias flag), and
//  the force and torque getters. Each probe saves the body states and the
//  joint sim, runs Box3D's function, saves the result, restores, runs
//  Physics3D's on the same memory (read with Physics3D's layouts, which the
//  layout tests check are C's) and compares the bytes; then it keeps Box3D's
//  result, so the impulses build up as in a solve. On some steps the body
//  states' delta positions and rotations are made up first, as a sub-step
//  would leave them. After the probes the states and sims are put back and
//  the real solver task runs.
//
//  The draw functions are compared the same way, through recorded debug-draw
//  calls, and so are mover_joint.c's statics and the pogo draw's snprintf.
//

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

extension WorldSuites {

    @Suite struct JointCSolverTests {

        init() {
            C.syncWorldGenerations()
        }

        @Test(arguments: 0 ..< UInt64(40))
        func jointFunctionsAreBox3Ds(seed: UInt64) {
            var r = Random(seed: 51_000 &+ seed)
            let scene = JointCScene(&r)
            defer { scene.destroy() }

            var tally = JointCTally()
            let steps = r.int(10 ... 40)
            for step in 0 ..< steps {
                if r.int(0 ... 9) == 0 {
                    CBox3D.b3World_EnableWarmStarting(scene.worldId, r.int(0 ... 3) != 0)
                }
                let subStepCount = Int32(r.int(1 ... 6))
                let timeStep: Float = r.int(0 ... 4) == 0 ? 1.0 / 30.0 : 1.0 / 60.0
                if let mismatch = jointCStepWithProbes(scene.worldId, timeStep, subStepCount, &tally, &r) {
                    Issue.record("seed \(seed) step \(step): \(mismatch)")
                    return
                }
            }
        }

        /// Every function and the branches that matter ran, across seeds.
        @Test func probesCoverTheJoints() {
            var tally = JointCTally()
            for seed in 0 ..< UInt64(16) {
                var r = Random(seed: 52_000 &+ seed)
                let scene = JointCScene(&r)
                defer { scene.destroy() }
                for _ in 0 ..< 20 {
                    if r.int(0 ... 4) == 0 {
                        CBox3D.b3World_EnableWarmStarting(scene.worldId, r.bool())
                    }
                    if let mismatch = jointCStepWithProbes(scene.worldId, 1.0 / 60.0, Int32(r.int(1 ... 4)), &tally, &r) {
                        Issue.record("seed \(seed): \(mismatch)")
                        return
                    }
                }
            }
            for kind in ["spherical", "motor", "mover", "pogo"] {
                for function in ["prepare", "warm start", "solve", "force"] {
                    #expect(tally.calls["\(kind) \(function)", default: 0] > 0, "\(kind) \(function) never ran")
                }
            }
            for name in ["spherical torque", "motor torque", "spherical fixed rotation", "motor fixed rotation", "static body A",
                         "static body B", "pogo without spring", "pogo with spring", "made-up deltas", "warm starting off",
                         "spherical cone limit", "spherical twist limit", "spherical spring", "spherical motor"] {
                #expect(tally.calls[name, default: 0] > 0, "\(name) never ran")
            }
        }

        @Test(arguments: 0 ..< UInt64(24))
        func drawIsBox3Ds(seed: UInt64) {
            var r = Random(seed: 53_000 &+ seed)
            let scene = JointCScene(&r)
            defer { scene.destroy() }

            for step in 0 ..< r.int(0 ... 30) {
                CBox3D.b3World_Step(scene.worldId, 1.0 / 60.0, Int32(r.int(1 ... 4)))
                _ = step
            }

            let world = C.world(scene.worldId)
            var count = 0
            for i in 0 ..< Int(world.pointee.joints.count) {
                let joint = world.pointee.joints.data! + i
                if joint.pointee.setIndex == Physics3D.B3_NULL_INDEX {
                    continue
                }
                let base = Physics3D.b3GetJointSim(world, joint)
                let type = base.pointee.type
                guard type == Physics3D.b3_sphericalJoint || type == Physics3D.b3_moverJoint || type == Physics3D.b3_pogoJoint else {
                    continue
                }

                // The bodies' transforms, or made-up ones.
                var transformA = Physics3D.b3GetBodyTransform(world, base.pointee.bodyIdA)
                var transformB = Physics3D.b3GetBodyTransform(world, base.pointee.bodyIdB)
                if r.int(0 ... 3) == 0 {
                    transformA = Physics3D.b3WorldTransform(p: r.vec3(-10 ... 10), q: r.quat())
                    transformB = Physics3D.b3WorldTransform(p: r.vec3(-10 ... 10), q: r.quat())
                }
                let scale = r.float(0.1 ... 3)
                let jointScale = r.float(0.1 ... 2)
                let extras = r.bool()

                let theirs = JointCDrawRecorder()
                var cDraw = theirs.cDraw(jointScale: jointScale, extras: extras)
                let cA = reinterpret(transformA, as: CBox3D.b3WorldTransform.self)
                let cB = reinterpret(transformB, as: CBox3D.b3WorldTransform.self)
                let ours = JointCDrawRecorder()
                var sDraw = ours.swiftDraw(jointScale: jointScale, extras: extras)

                if type == Physics3D.b3_sphericalJoint {
                    CBox3DInternal.b3DrawSphericalJoint(&cDraw, base, cA, cB, scale)
                    Physics3D.b3DrawSphericalJoint(&sDraw, base, transformA, transformB, scale)
                } else if type == Physics3D.b3_moverJoint {
                    CBox3DInternal.b3DrawMoverJoint(&cDraw, world, base, cA, cB)
                    Physics3D.b3DrawMoverJoint(&sDraw, world, base, transformA, transformB)
                } else {
                    CBox3DInternal.b3DrawPogoJoint(&cDraw, world, base, cA, cB, scale)
                    Physics3D.b3DrawPogoJoint(&sDraw, world, base, transformA, transformB, scale)
                }
                count += 1

                if theirs.calls != ours.calls {
                    let k = zip(theirs.calls, ours.calls).enumerated().first { $0.element.0 != $0.element.1 }?.offset
                    Issue.record("seed \(seed) joint \(i) (type \(type.rawValue)): \(ours.calls.count) calls vs Box3D's \(theirs.calls.count); first difference at \(k.map { String($0) } ?? "the end"): \(k.map { ours.calls[$0] } ?? "") vs \(k.map { theirs.calls[$0] } ?? "")")
                    return
                }
            }
            // Some seeds make motor joints alone, which Box3D doesn't draw.
            _ = count
        }

        @Test func lerpColorIsBox3Ds() {
            var r = Random(seed: 54_000)
            for _ in 0 ..< 20_000 {
                let a = UInt32(truncatingIfNeeded: r.next())
                let b = UInt32(truncatingIfNeeded: r.next())
                let t = r.int(0 ... 9) == 0 ? Float(r.int(0 ... 1)) : r.float(0 ... 1)
                let ours = Physics3D.b3LerpColor(Physics3D.b3HexColor(rawValue: a), Physics3D.b3HexColor(rawValue: b), t).rawValue
                let theirs = CBox3DInternal.b3x_JointC_LerpColor(a, b, t)
                if ours != theirs {
                    Issue.record("b3LerpColor(\(a), \(b), \(t)): \(ours) vs \(theirs)")
                    return
                }
            }
        }

        @Test func drawArrowIsBox3Ds() {
            var r = Random(seed: 55_000)
            for k in 0 ..< 2_000 {
                let a = r.vec3(-5 ... 5)
                var b = r.vec3(-5 ... 5)
                if k % 10 == 0 {
                    // A shaft too short to draw a head.
                    b = Physics3D.b3Add(a, r.vec3(-1e-7 ... 1e-7))
                }
                let normal = r.int(0 ... 4) == 0 ? r.vec3(-1 ... 1) : r.unitVec3()
                let size = r.float(0 ... 1)
                let color = UInt32(truncatingIfNeeded: r.next()) & 0xFF_FFFF

                let theirs = JointCDrawRecorder()
                var cDraw = theirs.cDraw(jointScale: 1, extras: false)
                CBox3DInternal.b3x_JointC_DrawArrow(
                    &cDraw, reinterpret(a, as: CBox3D.b3Vec3.self), reinterpret(b, as: CBox3D.b3Vec3.self),
                    reinterpret(normal, as: CBox3D.b3Vec3.self), size, color
                )
                let ours = JointCDrawRecorder()
                var sDraw = ours.swiftDraw(jointScale: 1, extras: false)
                Physics3D.b3DrawArrow(&sDraw, a, b, normal, size, Physics3D.b3HexColor(rawValue: color))
                if theirs.calls != ours.calls {
                    Issue.record("case \(k): \(ours.calls) vs \(theirs.calls)")
                    return
                }
            }
        }

        /// The pogo draw's label against the C library's snprintf.
        @Test func pogoLabelIsSnprintf() {
            var r = Random(seed: 56_000)
            var values: [Float] = [
                0, -0.0, 0.0005, -0.0005, 0.0015, 0.0025, 0.05, 0.15, 0.25, 1.0005, 2.5, -2.5, 0.125, 1e-40, -1e-40,
                .leastNonzeroMagnitude, .greatestFiniteMagnitude, -.greatestFiniteMagnitude, 16_777_216, 1e20, 123_456.789,
            ]
            for _ in 0 ..< 20_000 {
                switch r.int(0 ... 4) {
                case 0:
                    values.append(Float(bitPattern: UInt32(truncatingIfNeeded: r.next()) & 0x7F7F_FFFF | (r.bool() ? 0x8000_0000 : 0)))
                case 1:
                    // Halves and quarters of thousandths, near the rounding ties.
                    values.append(Float(r.int(-100_000 ... 100_000)) / 2048)
                default:
                    values.append(r.float(-1000 ... 1000))
                }
            }
            for v in values {
                for digits in [1, 3] {
                    var ours = ""
                    Physics3D.b3DrawFormat(96) { label in
                        label.appendFixed(v, digits)
                        ours = String(cString: label.string)
                    }
                    let theirs = jointCFormat(v, digits)
                    if ours != theirs {
                        Issue.record("%.\(digits)f of \(v) (\(v.bitPattern)): \(ours) vs \(theirs)")
                        return
                    }
                }
            }

            // The buffer of 96 cuts the label at 95 characters.
            Physics3D.b3DrawFormat(96) { long in
                long.append("length = ")
                long.appendFixed(.greatestFiniteMagnitude, 3)
                long.append(", rest = ")
                long.appendFixed(.greatestFiniteMagnitude, 3)
                #expect(String(cString: long.string).count == 95)
            }
        }
    }
}

/// C's snprintf of one float with `%.<digits>f`.
private func jointCFormat(_ value: Float, _ digits: Int) -> String {
    var buffer = [CChar](repeating: 0, count: 128)
    _ = withVaList([Double(value)]) { args in
        vsnprintf(&buffer, buffer.count, digits == 1 ? "%.1f" : "%.3f", args)
    }
    return String(cString: buffer)
}

// MARK: Scene

/// A seeded C world with joints of the four kinds.
final class JointCScene {
    let worldId: CBox3D.b3WorldId

    init(_ r: inout Random) {
        var worldDef = CBox3D.b3DefaultWorldDef()
        worldDef.enableSleep = r.int(0 ... 3) == 0
        worldId = CBox3D.b3CreateWorld(&worldDef)

        var groundDef = CBox3D.b3DefaultBodyDef()
        groundDef.position = CBox3D.b3Vec3(x: 0, y: -1, z: 0)
        let ground = CBox3D.b3CreateBody(worldId, &groundDef)
        var groundShape = CBox3D.b3DefaultShapeDef()
        var box = CBox3D.b3MakeBoxHull(20, 1, 20)
        _ = CBox3D.b3CreateHullShape(ground, &groundShape, &box.base)

        var bodies: [(id: CBox3D.b3BodyId, isStatic: Bool)] = [(ground, true)]
        for _ in 0 ..< r.int(4 ... 16) {
            var def = Physics3D.b3DefaultBodyDef()
            let roll = r.int(0 ... 9)
            def.type = roll == 0 ? Physics3D.b3_staticBody : roll == 1 ? Physics3D.b3_kinematicBody : Physics3D.b3_dynamicBody
            def.position = r.vec3(-4 ... 4)
            def.position.y += 3
            def.rotation = r.quat()
            def.linearVelocity = r.vec3(-2 ... 2)
            def.angularVelocity = r.vec3(-3 ... 3)
            def.fixedRotation = r.int(0 ... 7) == 0
            def.enableSleep = r.int(0 ... 3) != 0
            var cdef = reinterpretDef(def, as: CBox3D.b3BodyDef.self)
            let body = CBox3D.b3CreateBody(worldId, &cdef)
            bodies.append((body, def.type == Physics3D.b3_staticBody))

            if r.int(0 ... 4) != 0 {
                var shapeDef = CBox3D.b3DefaultShapeDef()
                shapeDef.density = r.float(0.5 ... 3)
                let offset = r.vec3(-0.3 ... 0.3)
                if r.bool() {
                    var sphere = CBox3D.b3Sphere(center: CBox3D.b3Vec3(x: offset.x, y: offset.y, z: offset.z), radius: r.float(0.1 ... 0.5))
                    _ = CBox3D.b3CreateSphereShape(body, &shapeDef, &sphere)
                } else {
                    var hull = CBox3D.b3MakeBoxHull(r.float(0.1 ... 0.6), r.float(0.1 ... 0.6), r.float(0.1 ... 0.6))
                    _ = CBox3D.b3CreateHullShape(body, &shapeDef, &hull.base)
                }
            }
        }

        for _ in 0 ..< r.int(4 ... 24) {
            let a = r.int(0 ... bodies.count - 1)
            var b = r.int(0 ... bodies.count - 1)
            if b == a {
                b = (a + 1) % bodies.count
            }
            if bodies[a].isStatic && bodies[b].isStatic {
                continue
            }
            createJoint(&r, reinterpret(bodies[a].id, as: Physics3D.b3BodyId.self), reinterpret(bodies[b].id, as: Physics3D.b3BodyId.self))
        }
    }

    private func createJoint(_ r: inout Random, _ bodyIdA: Physics3D.b3BodyId, _ bodyIdB: Physics3D.b3BodyId) {
        func base(_ b: Physics3D.b3JointDef) -> Physics3D.b3JointDef {
            var def = r.jointDefBase(b, bodyIdA, bodyIdB, collideConnected: r.int(0 ... 3) == 0)
            def.localFrameA = r.transform(-1 ... 1)
            def.localFrameB = r.transform(-1 ... 1)
            def.forceThreshold = .greatestFiniteMagnitude
            def.torqueThreshold = .greatestFiniteMagnitude
            def.constraintHertz = r.float(10 ... 120)
            def.constraintDampingRatio = r.float(0 ... 10)
            return def
        }

        switch r.int(0 ... 3) {
        case 0:
            var def = Physics3D.b3DefaultSphericalJointDef()
            def.base = base(def.base)
            def.enableSpring = r.bool()
            def.hertz = r.float(0 ... 30)
            def.dampingRatio = r.float(0 ... 5)
            def.targetRotation = r.quat()
            def.enableConeLimit = r.bool()
            def.coneAngle = r.float(0 ... 0.5 * Physics3D.B3_PI)
            def.enableTwistLimit = r.bool()
            def.lowerTwistAngle = r.float(-3 ... 0)
            def.upperTwistAngle = r.float(0 ... 3)
            def.enableMotor = r.bool()
            def.maxMotorTorque = r.int(0 ... 3) == 0 ? 0 : r.float(0 ... 500)
            def.motorVelocity = r.vec3(-5 ... 5)
            var c = reinterpretDef(def, as: CBox3D.b3SphericalJointDef.self)
            _ = CBox3D.b3CreateSphericalJoint(worldId, &c)
        case 1:
            var def = Physics3D.b3DefaultMotorJointDef()
            def.base = base(def.base)
            def.linearVelocity = r.vec3(-5 ... 5)
            def.maxVelocityForce = r.int(0 ... 2) == 0 ? 0 : r.float(0 ... 500)
            def.angularVelocity = r.vec3(-5 ... 5)
            def.maxVelocityTorque = r.int(0 ... 2) == 0 ? 0 : r.float(0 ... 500)
            def.linearHertz = r.int(0 ... 3) == 0 ? 0 : r.float(0 ... 30)
            def.linearDampingRatio = r.float(0 ... 5)
            def.maxSpringForce = r.int(0 ... 2) == 0 ? 0 : r.float(0 ... 500)
            def.angularHertz = r.int(0 ... 3) == 0 ? 0 : r.float(0 ... 30)
            def.angularDampingRatio = r.float(0 ... 5)
            def.maxSpringTorque = r.int(0 ... 2) == 0 ? 0 : r.float(0 ... 500)
            var c = reinterpretDef(def, as: CBox3D.b3MotorJointDef.self)
            _ = CBox3D.b3CreateMotorJoint(worldId, &c)
        case 2:
            var def = Physics3D.b3DefaultMoverJointDef()
            def.base = base(def.base)
            def.linearVelocity = r.vec3(-5 ... 5)
            def.maxForce = r.int(0 ... 3) == 0 ? 0 : r.float(0 ... 500)
            var c = reinterpretDef(def, as: CBox3D.b3MoverJointDef.self)
            _ = CBox3D.b3CreateMoverJoint(worldId, &c)
        default:
            var def = Physics3D.b3DefaultPogoJointDef()
            def.base = base(def.base)
            def.normal = r.unitVec3()
            def.hertz = r.int(0 ... 3) == 0 ? 0 : r.float(0 ... 30)
            def.dampingRatio = r.float(0 ... 5)
            def.restLength = r.float(0 ... 2)
            def.maxTensionForce = r.float(0 ... 500)
            def.maxCompressionForce = r.float(0 ... 500)
            def.impulse = r.float(-5 ... 5)
            def.velocity = r.float(-5 ... 5)
            var c = reinterpretDef(def, as: CBox3D.b3PogoJointDef.self)
            _ = CBox3D.b3CreatePogoJoint(worldId, &c)
        }
    }

    func destroy() {
        CBox3D.b3DestroyWorld(worldId)
    }
}

// MARK: Probes

struct JointCTally {
    /// Probes run and branches seen, by name.
    var calls: [String: Int] = [:]

    mutating func count(_ name: String) {
        calls[name, default: 0] += 1
    }
}

/// Steps a C world with Box3D's pull API, probing the joints before the
/// solver task. Returns the first difference.
func jointCStepWithProbes(
    _ worldId: CBox3D.b3WorldId, _ timeStep: Float, _ subStepCount: Int32, _ tally: inout JointCTally, _ r: inout Random
) -> String? {
    var mismatch: String?
    var batch = CBox3D.b3World_BeginStep(worldId, timeStep, subStepCount)
    while batch.count > 0 {
        for i in 0 ..< Int(batch.count) {
            let task = batch.tasks![i]
            if task.type == CBox3D.b3_taskSolver && mismatch == nil {
                let world = C.world(worldId)
                mismatch = jointCProbe(world, world.pointee.stepContext!, &tally, &r)
            }
            task.fcn!(task.context)
        }
        batch = CBox3D.b3World_ContinueStep(worldId)
    }
    return mismatch
}

/// A span of C memory a joint function writes.
private struct JointCRegion {
    let name: String
    let base: UnsafeMutableRawPointer
    let count: Int

    func capture() -> [UInt8] {
        Array(UnsafeRawBufferPointer(start: base, count: count))
    }

    func restore(_ bytes: [UInt8]) {
        bytes.withUnsafeBytes { base.copyMemory(from: $0.baseAddress!, byteCount: count) }
    }
}

private func jointCKindName(_ type: Physics3D.b3JointType) -> String? {
    switch type {
    case Physics3D.b3_sphericalJoint: "spherical"
    case Physics3D.b3_motorJoint: "motor"
    case Physics3D.b3_moverJoint: "mover"
    case Physics3D.b3_pogoJoint: "pogo"
    default: nil
    }
}

/// Probes every awake joint of the four kinds on a step context Box3D
/// prepared, and leaves the memory as it found it.
private func jointCProbe(
    _ world: P3World, _ context: UnsafeMutablePointer<Physics3D.b3StepContext>, _ tally: inout JointCTally, _ r: inout Random
) -> String? {
    let awakeSet = Physics3D.b3GetSolverSet(world, Physics3D.b3_awakeSet)
    let states = awakeSet.pointee.bodyStates
    var stateRegion: JointCRegion?
    if states.count > 0 {
        stateRegion = JointCRegion(name: "body states", base: UnsafeMutableRawPointer(states.data!), count: Int(states.count) * MemoryLayout<Physics3D.b3BodyState>.stride)
    }

    var sims: [(UnsafeMutablePointer<Physics3D.b3JointSim>, String)] = []
    for i in 0 ..< Int(world.pointee.joints.count) {
        let joint = world.pointee.joints.data! + i
        guard joint.pointee.setIndex == Physics3D.b3_awakeSet, let kind = jointCKindName(joint.pointee.type) else {
            continue
        }
        sims.append((Physics3D.b3GetJointSim(world, joint), kind))
    }
    if sims.isEmpty {
        return nil
    }

    let simRegions = sims.map { JointCRegion(name: "\($0.1) joint sim", base: UnsafeMutableRawPointer($0.0), count: MemoryLayout<Physics3D.b3JointSim>.stride) }
    let allRegions = (stateRegion.map { [$0] } ?? []) + simRegions
    let original = allRegions.map { $0.capture() }
    defer {
        for (region, bytes) in zip(allRegions, original) {
            region.restore(bytes)
        }
    }

    if context.pointee.enableWarmStarting == false {
        tally.count("warm starting off")
    }

    /// Runs Box3D's and Physics3D's version of one function on the same
    /// memory, compares, and keeps Box3D's result.
    func probe(_ name: String, _ index: Int, _ theirs: () -> Void, _ ours: () -> Void) -> String? {
        let regions = (stateRegion.map { [$0] } ?? []) + [simRegions[index]]
        let saved = regions.map { $0.capture() }
        theirs()
        let theirBytes = regions.map { $0.capture() }
        for (region, bytes) in zip(regions, saved) {
            region.restore(bytes)
        }
        ours()
        let ourBytes = regions.map { $0.capture() }
        for (region, bytes) in zip(regions, theirBytes) {
            region.restore(bytes)
        }
        tally.count(name)
        for k in 0 ..< regions.count where !jointCSameWords(ourBytes[k], theirBytes[k]) {
            let offset = zip(ourBytes[k], theirBytes[k]).enumerated().first { $0.element.0 != $0.element.1 }!.offset
            return "\(name) of joint \(index): \(regions[k].name) differ at byte \(offset) of \(regions[k].count)"
        }
        return nil
    }

    let rawContext = UnsafeMutableRawPointer(context)
    let rawWorld = UnsafeMutableRawPointer(world)

    // Prepare
    for (index, (base, kind)) in sims.enumerated() {
        let raw = UnsafeMutableRawPointer(base)
        let result: String?
        switch kind {
        case "spherical":
            result = probe("spherical prepare", index, { CBox3DInternal.b3PrepareSphericalJoint(raw, rawContext) }, { Physics3D.b3PrepareSphericalJoint(base, context) })
        case "motor":
            result = probe("motor prepare", index, { CBox3DInternal.b3PrepareMotorJoint(raw, rawContext) }, { Physics3D.b3PrepareMotorJoint(base, context) })
        case "mover":
            result = probe("mover prepare", index, { CBox3DInternal.b3PrepareMoverJoint(raw, rawContext) }, { Physics3D.b3PrepareMoverJoint(base, context) })
        default:
            result = probe("pogo prepare", index, { CBox3DInternal.b3PreparePogoJoint(raw, rawContext) }, { Physics3D.b3PreparePogoJoint(base, context) })
        }
        if let result {
            return result
        }

        if base.pointee.fixedRotation && (kind == "spherical" || kind == "motor") {
            tally.count("\(kind) fixed rotation")
        }
        if kind == "spherical" {
            let joint = base.pointee.sphericalJoint
            if joint.indexA == Physics3D.B3_NULL_INDEX {
                tally.count("static body A")
            }
            if joint.indexB == Physics3D.B3_NULL_INDEX {
                tally.count("static body B")
            }
            if joint.enableConeLimit { tally.count("spherical cone limit") }
            if joint.enableTwistLimit { tally.count("spherical twist limit") }
            if joint.enableSpring { tally.count("spherical spring") }
            if joint.enableMotor { tally.count("spherical motor") }
        }
        if kind == "pogo" {
            tally.count(base.pointee.pogoJoint.hertz == 0 ? "pogo without spring" : "pogo with spring")
        }
    }

    // Made-up sub-step deltas, as integrating positions leaves them.
    if r.bool(), states.count > 0 {
        tally.count("made-up deltas")
        for k in 0 ..< Int(states.count) {
            let state = states.data! + k
            state.pointee.deltaPosition = r.vec3(-0.2 ... 0.2)
            let q = Physics3D.b3Quat(v: r.vec3(-0.2 ... 0.2), s: 1)
            state.pointee.deltaRotation = Physics3D.b3NormalizeQuat(q)
        }
    }

    // Warm start, solve, force and torque
    for (index, (base, kind)) in sims.enumerated() {
        let raw = UnsafeMutableRawPointer(base)
        var results: [String?] = []
        switch kind {
        case "spherical":
            results.append(probe("spherical warm start", index, { CBox3DInternal.b3WarmStartSphericalJoint(raw, rawContext) }, { Physics3D.b3WarmStartSphericalJoint(base, context) }))
            results.append(probe("spherical solve", index, { CBox3DInternal.b3SolveSphericalJoint(raw, rawContext, true) }, { Physics3D.b3SolveSphericalJoint(base, context, true) }))
            results.append(probe("spherical relax", index, { CBox3DInternal.b3SolveSphericalJoint(raw, rawContext, false) }, { Physics3D.b3SolveSphericalJoint(base, context, false) }))
        case "motor":
            results.append(probe("motor warm start", index, { CBox3DInternal.b3WarmStartMotorJoint(raw, rawContext) }, { Physics3D.b3WarmStartMotorJoint(base, context) }))
            results.append(probe("motor solve", index, { CBox3DInternal.b3SolveMotorJoint(raw, rawContext) }, { Physics3D.b3SolveMotorJoint(base, context) }))
            results.append(probe("motor solve", index, { CBox3DInternal.b3SolveMotorJoint(raw, rawContext) }, { Physics3D.b3SolveMotorJoint(base, context) }))
        case "mover":
            results.append(probe("mover warm start", index, { CBox3DInternal.b3WarmStartMoverJoint(raw, rawContext) }, { Physics3D.b3WarmStartMoverJoint(base, context) }))
            results.append(probe("mover solve", index, { CBox3DInternal.b3SolveMoverJoint(raw, rawContext) }, { Physics3D.b3SolveMoverJoint(base, context) }))
            results.append(probe("mover solve", index, { CBox3DInternal.b3SolveMoverJoint(raw, rawContext) }, { Physics3D.b3SolveMoverJoint(base, context) }))
        default:
            results.append(probe("pogo warm start", index, { CBox3DInternal.b3WarmStartPogoJoint(raw, rawContext) }, { Physics3D.b3WarmStartPogoJoint(base, context) }))
            results.append(probe("pogo solve", index, { CBox3DInternal.b3SolvePogoJoint(raw, rawContext, true) }, { Physics3D.b3SolvePogoJoint(base, context, true) }))
            results.append(probe("pogo relax", index, { CBox3DInternal.b3SolvePogoJoint(raw, rawContext, false) }, { Physics3D.b3SolvePogoJoint(base, context, false) }))
        }
        if let result = results.compactMap({ $0 }).first {
            return result
        }

        // Force and torque, on the solved impulses.
        var pairs: [(String, CBox3D.b3Vec3, Physics3D.b3Vec3)] = []
        switch kind {
        case "spherical":
            pairs.append(("spherical force", CBox3DInternal.b3GetSphericalJointForce(rawWorld, raw), Physics3D.b3GetSphericalJointForce(world, base)))
            pairs.append(("spherical torque", CBox3DInternal.b3GetSphericalJointTorque(rawWorld, raw), Physics3D.b3GetSphericalJointTorque(world, base)))
        case "motor":
            pairs.append(("motor force", CBox3DInternal.b3GetMotorJointForce(rawWorld, raw), Physics3D.b3GetMotorJointForce(world, base)))
            pairs.append(("motor torque", CBox3DInternal.b3GetMotorJointTorque(rawWorld, raw), Physics3D.b3GetMotorJointTorque(world, base)))
        case "mover":
            pairs.append(("mover force", CBox3DInternal.b3GetMoverJointForce(rawWorld, raw), Physics3D.b3GetMoverJointForce(world, base)))
        default:
            pairs.append(("pogo force", CBox3DInternal.b3GetPogoJointForce(rawWorld, raw), Physics3D.b3GetPogoJointForce(world, base)))
        }
        for (name, theirs, ours) in pairs {
            tally.count(name)
            if !sameWords(ours, theirs) {
                return "\(name) of joint \(index): \(ours) vs \(theirs)"
            }
        }
    }
    return nil
}

/// `sameWords` over byte arrays: the same 32-bit words, a NaN word equal to
/// any NaN word.
private func jointCSameWords(_ x: [UInt8], _ y: [UInt8]) -> Bool {
    if x == y {
        return true
    }
    guard x.count == y.count, x.count % 4 == 0 else {
        return false
    }
    for i in stride(from: 0, to: x.count, by: 4) {
        let u = UInt32(x[i]) | UInt32(x[i + 1]) << 8 | UInt32(x[i + 2]) << 16 | UInt32(x[i + 3]) << 24
        let v = UInt32(y[i]) | UInt32(y[i + 1]) << 8 | UInt32(y[i + 2]) << 16 | UInt32(y[i + 3]) << 24
        if u != v && !(Float(bitPattern: u).isNaN && Float(bitPattern: v).isNaN) {
            return false
        }
    }
    return true
}

// MARK: Draw recording

/// Records debug-draw calls, from Box3D's draw and from Physics3D's, as text
/// with every value's bits.
final class JointCDrawRecorder {
    var calls: [String] = []

    static func describe(_ v: Physics3D.b3Vec3) -> String {
        "(\(v.x.bitPattern), \(v.y.bitPattern), \(v.z.bitPattern))"
    }

    private static func recorder(_ context: UnsafeMutableRawPointer?) -> JointCDrawRecorder {
        Unmanaged<JointCDrawRecorder>.fromOpaque(context!).takeUnretainedValue()
    }

    private static let cSegment: @convention(c) (CBox3D.b3Vec3, CBox3D.b3Vec3, CBox3D.b3HexColor, UnsafeMutableRawPointer?) -> Void = { p1, p2, color, context in
        recorder(context).calls.append("segment \(describe(reinterpret(p1))) \(describe(reinterpret(p2))) \(color.rawValue)")
    }

    private static let cPoint: @convention(c) (CBox3D.b3Vec3, Float, CBox3D.b3HexColor, UnsafeMutableRawPointer?) -> Void = { p, size, color, context in
        recorder(context).calls.append("point \(describe(reinterpret(p))) \(size.bitPattern) \(color.rawValue)")
    }

    private static let cString: @convention(c) (CBox3D.b3Vec3, UnsafePointer<CChar>?, CBox3D.b3HexColor, UnsafeMutableRawPointer?) -> Void = { p, s, color, context in
        recorder(context).calls.append("string \(describe(reinterpret(p))) \(String(cString: s!)) \(color.rawValue)")
    }

    func cDraw(jointScale: Float, extras: Bool) -> CBox3D.b3DebugDraw {
        var draw = CBox3D.b3DebugDraw()
        draw.DrawSegmentFcn = JointCDrawRecorder.cSegment
        draw.DrawPointFcn = JointCDrawRecorder.cPoint
        draw.DrawStringFcn = JointCDrawRecorder.cString
        draw.jointScale = jointScale
        draw.drawJointExtras = extras
        draw.context = Unmanaged.passUnretained(self).toOpaque()
        return draw
    }

    func swiftDraw(jointScale: Float, extras: Bool) -> Physics3D.b3DebugDraw {
        var draw = Physics3D.b3DebugDraw()
        draw.DrawSegmentFcn = { p1, p2, color, context in
            JointCDrawRecorder.recorder(context).calls.append("segment \(JointCDrawRecorder.describe(p1)) \(JointCDrawRecorder.describe(p2)) \(color.rawValue)")
        }
        draw.DrawPointFcn = { p, size, color, context in
            JointCDrawRecorder.recorder(context).calls.append("point \(JointCDrawRecorder.describe(p)) \(size.bitPattern) \(color.rawValue)")
        }
        draw.DrawStringFcn = { p, s, color, context in
            JointCDrawRecorder.recorder(context).calls.append("string \(JointCDrawRecorder.describe(p)) \(String(cString: s!)) \(color.rawValue)")
        }
        draw.jointScale = jointScale
        draw.drawJointExtras = extras
        draw.context = Unmanaged.passUnretained(self).toOpaque()
        return draw
    }
}
