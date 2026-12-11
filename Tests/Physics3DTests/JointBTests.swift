//
//  JointBTests.swift
//  Physics3DTests
//
//  wheel_joint.c, tire_joint.c and distance_joint.c (WheelJoint.swift,
//  TireJoint.swift, DistanceJoint.swift) against Box3D's, bit for bit.
//
//  The solver functions run on a Box3D world's own step state: a seeded
//  world of bodies joined by wheel, tire and distance joints (to the static
//  ground, to kinematic bodies, between dynamic ones, every option of each
//  definition mixed) is stepped by Box3D through the pull API, so Box3D
//  prepares each step context itself. Before the step's solver task runs,
//  each joint in the constraint graph is prepared, warm started and solved
//  (with and without bias, before and after the bodies move) by Box3D's
//  function and by Physics3D's in turn on the same memory, restoring the
//  saved bytes between, and the joint sim and every body state compared.
//  Then the memory is restored and Box3D's solver task runs the step. After
//  each step every joint's force (and the wheel joint's torque) and drawing
//  are compared on the C world.
//
//  The public API: the same joints created in a Box3D world and a Physics3D
//  world, then the same run of setters, with every getter compared after
//  each. The state the getters read (body velocities, the joint impulses,
//  the world's inverse sub-step) is set alike in both worlds.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

extension WorldSuites {

    @Suite struct JointBSolverTests {

        init() {
            C.syncWorldGenerations()
        }

        @Test(arguments: 0 ..< UInt64(40))
        func jointFunctionsAreBox3Ds(seed: UInt64) {
            var r = Random(seed: 5_200_000 &+ seed)
            let scene = JointBScene(&r)
            defer { scene.destroy() }

            var tally = JointBTally()
            let steps = r.int(20 ... 60)
            for step in 0 ..< steps {
                if r.int(0 ... 9) == 0 {
                    CBox3D.b3World_EnableWarmStarting(scene.worldId, r.int(0 ... 3) != 0)
                }
                let subStepCount = Int32(r.int(1 ... 6))
                let timeStep: Float = r.int(0 ... 4) == 0 ? 1.0 / 30.0 : 1.0 / 60.0
                if let mismatch = jointBStep(scene.worldId, timeStep, subStepCount, &tally) {
                    Issue.record("seed \(seed) step \(step): \(mismatch)")
                    return
                }
                if let mismatch = jointBCompareForcesAndDrawing(scene.worldId, &r, &tally) {
                    Issue.record("seed \(seed) step \(step): \(mismatch)")
                    return
                }
                if !jointBIsFinite(scene.worldId) {
                    // Blown up: nans from here on.
                    break
                }
            }
        }

        /// Every function and the branches worth naming ran, across seeds.
        @Test func functionsCoverTheJoints() {
            var tally = JointBTally()
            for seed in 0 ..< UInt64(24) {
                var r = Random(seed: 5_300_000 &+ seed)
                let scene = JointBScene(&r)
                defer { scene.destroy() }
                for _ in 0 ..< 40 {
                    if let mismatch = jointBStep(scene.worldId, 1.0 / 60.0, Int32(r.int(1 ... 4)), &tally)
                        ?? jointBCompareForcesAndDrawing(scene.worldId, &r, &tally)
                    {
                        Issue.record("seed \(seed): \(mismatch)")
                        return
                    }
                    if !jointBIsFinite(scene.worldId) {
                        tally.calls["blown up", default: 0] += 1
                        break
                    }
                }
            }
            #expect(tally.calls["blown up", default: 0] <= 8, "most worlds stay finite")
            for type in ["wheel", "tire", "distance"] {
                for function in ["prepare", "warm start", "solve", "relax", "force", "draw"] {
                    #expect(tally.calls["\(type) \(function)", default: 0] > 0, "\(type) \(function) never ran")
                }
            }
            for name in [
                "wheel torque", "wheel fixed rotation", "wheel steering", "wheel steering limit", "wheel suspension limit",
                "tire saturated", "tire stop", "tire extras", "distance soft", "distance rigid", "distance limit", "static body",
                "kinematic body",
            ] {
                #expect(tally.calls[name, default: 0] > 0, "\(name) never ran")
            }
        }

        /// The tire joint's `snprintf` of its extras, with impulses and
        /// inverse sub-steps of every magnitude, forces that overflow to inf among
        /// them.
        @Test(arguments: 0 ..< UInt64(8))
        func tireExtrasAreBox3Ds(seed: UInt64) {
            var r = Random(seed: 5_400_000 &+ seed)
            let scene = JointBScene(&r)
            defer { scene.destroy() }
            for _ in 0 ..< 3 {
                var tally = JointBTally()
                if let mismatch = jointBStep(scene.worldId, 1.0 / 60.0, 4, &tally) {
                    Issue.record("seed \(seed): \(mismatch)")
                    return
                }
            }

            let world = C.world(scene.worldId)
            let savedInvH = world.pointee.inv_h
            defer { world.pointee.inv_h = savedInvH }
            var drawn = 0
            for sim in jointBSims(world) where sim.pointee.type == Physics3D.b3_tireJoint {
                let saved = sim.pointee
                defer { sim.pointee = saved }
                for _ in 0 ..< 200 {
                    func magnitude() -> Float {
                        switch r.int(0 ... 9) {
                        case 0: return 0
                        case 1: return r.float(-1 ... 1) * 3e38
                        case 2: return Float(bitPattern: UInt32(truncatingIfNeeded: r.next()) & 0x7F7F_FFFF) * (r.bool() ? 1 : -1)
                        case 3: return Float(Int(r.int(-3000 ... 3000))) + 0.5
                        default: return r.float(-1 ... 1) * Float(1 << r.int(0 ... 30))
                        }
                    }
                    world.pointee.inv_h = r.bool() ? r.float(0 ... 1000) : abs(magnitude())
                    let joint = sim.tireJoint
                    joint.pointee.suspensionImpulse = magnitude()
                    joint.pointee.stopImpulse = magnitude()
                    joint.pointee.lateralImpulse = magnitude()
                    joint.pointee.rollingImpulse = magnitude()
                    joint.pointee.saturated = r.bool()
                    if let mismatch = jointBCompareDraw(world, sim, scale: r.float(0.1 ... 3), extras: true) {
                        Issue.record("seed \(seed): \(mismatch)")
                        return
                    }
                    drawn += 1
                }
            }
            #expect(drawn > 0 || seed > 3)
        }
    }

    @Suite struct JointBAPITests {

        init() {
            C.syncWorldGenerations()
        }

        @Test(arguments: 0 ..< UInt64(24))
        func publicAPIIsBox3Ds(seed: UInt64) {
            var r = Random(seed: 5_500_000 &+ seed)

            let sWorldDef = Physics3D.b3DefaultWorldDef()
            var cWorldDef = CBox3D.b3DefaultWorldDef()
            let cWorld = CBox3D.b3CreateWorld(&cWorldDef)
            let sWorld = Physics3D.b3CreateWorld(sWorldDef)
            defer {
                CBox3D.b3DestroyWorld(cWorld)
                Physics3D.b3DestroyWorld(sWorld)
            }
            let c = C.world(cWorld)
            let s = Physics3D.b3GetWorldFromId(sWorld)

            var bodies: [(CBox3D.b3BodyId, Physics3D.b3BodyId)] = []
            for _ in 0 ..< r.int(2 ... 12) {
                var def = Physics3D.b3DefaultBodyDef()
                let roll = r.int(0 ... 5)
                def.type = roll == 0 ? Physics3D.b3_staticBody : roll == 1 ? Physics3D.b3_kinematicBody : Physics3D.b3_dynamicBody
                def.position = r.vec3(-10 ... 10)
                def.rotation = r.quat()
                def.isAwake = r.int(0 ... 3) != 0
                var cdef = reinterpretDef(def, as: CBox3D.b3BodyDef.self)
                bodies.append((CBox3D.b3CreateBody(cWorld, &cdef), Physics3D.b3CreateBody(sWorld, def)))
            }

            var joints: [(CBox3D.b3JointId, Physics3D.b3JointId)] = []
            for _ in 0 ..< r.int(1 ... 8) {
                let a = bodies[r.int(0 ... bodies.count - 1)]
                var b = bodies[r.int(0 ... bodies.count - 1)]
                if sameId(a.0, b.0, worlds: true) {
                    b = bodies[(bodies.firstIndex { sameId($0.0, a.0, worlds: true) }! + 1) % bodies.count]
                }
                let kind = r.int(0 ... 2)
                let def = jointBDef(kind, &r, a.1, b.1)
                let pair = jointBCreate(def, cWorld, sWorld)
                joints.append(pair)
                if let d = diffJointGetters(pair.0, pair.1) ?? jointBDiffGetters(pair.0, pair.1) {
                    Issue.record("seed \(seed), created: \(d)")
                    return
                }
            }

            for op in 0 ..< r.int(40 ... 160) {
                let (cj, sj) = joints[r.int(0 ... joints.count - 1)]
                var what = ""
                switch r.int(0 ... 3) {
                case 0:
                    // The state the getters read.
                    let invH = r.float(0 ... 600)
                    c.pointee.inv_h = invH
                    s.pointee.inv_h = invH
                    let body = bodies[r.int(0 ... bodies.count - 1)]
                    let w = r.vec3(-10 ... 10)
                    CBox3D.b3Body_SetAngularVelocity(body.0, reinterpret(w, as: CBox3D.b3Vec3.self))
                    Physics3D.b3Body_SetAngularVelocity(body.1, w)
                    let cSim = Physics3D.b3GetJointSim(c, Physics3D.b3GetJointFullId(c, sj))
                    let sSim = Physics3D.b3GetJointSim(s, Physics3D.b3GetJointFullId(s, sj))
                    var union = sSim.pointee.jointUnion
                    withUnsafeMutableBytes(of: &union) { raw in
                        // Impulses and flags, as the solver leaves them
                        for k in 0 ..< raw.count / 4 where r.int(0 ... 2) == 0 {
                            raw.storeBytes(of: r.float(-50 ... 50), toByteOffset: 4 * k, as: Float.self)
                        }
                    }
                    jointBSanitize(&union, sSim.pointee.type)
                    sSim.pointee.jointUnion = union
                    cSim.pointee.jointUnion = union
                    what = "state"
                default:
                    what = jointBSetter(cj, sj, &r)
                }
                if let d = diffJointGetters(cj, sj) ?? jointBDiffGetters(cj, sj) {
                    Issue.record("seed \(seed), op \(op) (\(what)): \(d)")
                    return
                }
            }
        }
    }
}

// MARK: Definitions

/// A seeded definition of a wheel (0), tire (1) or distance (2) joint.
private enum JointBDef {
    case wheel(Physics3D.b3WheelJointDef)
    case tire(Physics3D.b3TireJointDef)
    case distance(Physics3D.b3DistanceJointDef)
}

private func jointBDef(_ kind: Int, _ r: inout Random, _ bodyIdA: Physics3D.b3BodyId, _ bodyIdB: Physics3D.b3BodyId) -> JointBDef {
    let collideConnected = r.bool()
    switch kind {
    case 0:
        var def = Physics3D.b3DefaultWheelJointDef()
        def.base = r.jointDefBase(def.base, bodyIdA, bodyIdB, collideConnected: collideConnected)
        def.enableSuspensionSpring = r.bool()
        def.suspensionHertz = r.float(0 ... 30)
        def.suspensionDampingRatio = r.float(0 ... 5)
        def.enableSuspensionLimit = r.bool()
        def.lowerSuspensionLimit = r.float(-1 ... 0)
        def.upperSuspensionLimit = r.float(0 ... 1)
        def.enableSpinMotor = r.bool()
        def.maxSpinTorque = r.float(0 ... 500)
        def.spinSpeed = r.float(-10 ... 10)
        def.enableSteering = r.bool()
        def.steeringHertz = r.float(0 ... 30)
        def.steeringDampingRatio = r.float(0 ... 5)
        def.targetSteeringAngle = r.float(-1 ... 1)
        def.maxSteeringTorque = r.float(0 ... 500)
        def.enableSteeringLimit = r.bool()
        def.lowerSteeringLimit = r.float(-1 ... 0)
        def.upperSteeringLimit = r.float(0 ... 1)
        return .wheel(def)
    case 1:
        var def = Physics3D.b3DefaultTireJointDef()
        def.base = r.jointDefBase(def.base, bodyIdA, bodyIdB, collideConnected: collideConnected)
        def.base.localFrameA.p = r.vec3(-1 ... 1)
        def.base.localFrameB.p = r.vec3(-1 ... 1)
        def.normal = r.int(0 ... 2) == 0 ? b3Vec3(x: 0, y: 1, z: 0) : r.unitVec3()
        def.radius = r.float(0.1 ... 1)
        def.halfWidth = r.float(0 ... 1) * def.radius
        def.maxSuspensionLength = r.float(0 ... 1)
        def.restLength = r.float(0 ... 1)
        def.suspensionHertz = r.int(0 ... 5) == 0 ? 0 : r.float(0 ... 30)
        def.suspensionDampingRatio = r.float(0 ... 5)
        def.bumpDampingRatio = r.float(0 ... 5)
        def.maxSuspensionForce = r.float(0 ... 2000)
        def.bumpStopHertz = r.bool() ? 0 : r.float(0 ... 60)
        def.bumpStopDampingRatio = r.float(0 ... 5)
        def.lateralFriction = r.int(0 ... 5) == 0 ? 0 : r.float(0 ... 2)
        def.rollingFriction = r.int(0 ... 5) == 0 ? 0 : r.float(0 ... 2)
        def.rollingResistance = r.float(0 ... 0.5)
        def.brakeForce = r.bool() ? 0 : r.float(0 ... 500)
        def.tireForceHeight = r.float(-0.5 ... 0.5)
        def.suspensionImpulse = r.float(0 ... 5)
        def.stopImpulse = r.float(0 ... 5)
        def.lateralImpulse = r.float(-5 ... 5)
        def.rollingImpulse = r.float(-5 ... 5)
        return .tire(def)
    default:
        var def = Physics3D.b3DefaultDistanceJointDef()
        def.base = r.jointDefBase(def.base, bodyIdA, bodyIdB, collideConnected: collideConnected)
        def.length = r.float(0.001 ... 6)
        def.enableSpring = r.bool()
        def.lowerSpringForce = r.bool() ? -Physics3D.B3_HUGE : r.float(-100 ... 0)
        def.upperSpringForce = r.bool() ? Physics3D.B3_HUGE : r.float(0 ... 100)
        def.hertz = r.int(0 ... 3) == 0 ? 0 : r.float(0 ... 30)
        def.dampingRatio = r.float(0 ... 5)
        def.enableLimit = r.bool()
        def.minLength = r.int(0 ... 3) == 0 ? 0 : r.float(0 ... 3)
        def.maxLength = r.int(0 ... 3) == 0 ? Physics3D.B3_HUGE : r.float(0 ... 6)
        def.enableMotor = r.bool()
        def.maxMotorForce = r.float(0 ... 500)
        def.motorSpeed = r.float(-10 ... 10)
        return .distance(def)
    }
}

private func jointBCreate(_ def: JointBDef, _ cWorld: CBox3D.b3WorldId, _ sWorld: Physics3D.b3WorldId?) -> (CBox3D.b3JointId, Physics3D.b3JointId) {
    let none = Physics3D.b3JointId()
    switch def {
    case .wheel(let d):
        var c = reinterpretDef(d, as: CBox3D.b3WheelJointDef.self)
        return (CBox3D.b3CreateWheelJoint(cWorld, &c), sWorld.map { Physics3D.b3CreateWheelJoint($0, d) } ?? none)
    case .tire(let d):
        var c = reinterpretDef(d, as: CBox3D.b3TireJointDef.self)
        return (CBox3D.b3CreateTireJoint(cWorld, &c), sWorld.map { Physics3D.b3CreateTireJoint($0, d) } ?? none)
    case .distance(let d):
        var c = reinterpretDef(d, as: CBox3D.b3DistanceJointDef.self)
        return (CBox3D.b3CreateDistanceJoint(cWorld, &c), sWorld.map { Physics3D.b3CreateDistanceJoint($0, d) } ?? none)
    }
}

/// Keeps random joint bytes to what the solver leaves: bools 0 or 1, body
/// indices the joint's own.
private func jointBSanitize(_ union: inout Physics3D.b3JointUnion, _ type: Physics3D.b3JointType) {
    func bool(_ b: inout Bool) {
        b = withUnsafeBytes(of: &b) { $0[0] } & 1 == 1
    }
    switch type {
    case Physics3D.b3_wheelJoint:
        var j = union.wheelJoint
        bool(&j.enableSpinMotor)
        bool(&j.enableSuspensionSpring)
        bool(&j.enableSuspensionLimit)
        bool(&j.enableSteering)
        bool(&j.enableSteeringLimit)
        bool(&j.enableSteeringMotor)
        union.wheelJoint = j
    case Physics3D.b3_tireJoint:
        var j = union.tireJoint
        bool(&j.saturated)
        let n = j.localNormal
        if !(n.x.isFinite && n.y.isFinite && n.z.isFinite) {
            j.localNormal = b3Vec3(x: 0, y: 1, z: 0)
        }
        union.tireJoint = j
    default:
        var j = union.distanceJoint
        bool(&j.enableSpring)
        bool(&j.enableLimit)
        bool(&j.enableMotor)
        union.distanceJoint = j
    }
}

// MARK: Public API

/// A random setter of the joint's type, called alike in both libraries.
private func jointBSetter(_ c: CBox3D.b3JointId, _ s: Physics3D.b3JointId, _ r: inout Random) -> String {
    func pair(_ lo: ClosedRange<Float>, _ hi: ClosedRange<Float>) -> (Float, Float) {
        let a = r.float(lo)
        let b = r.float(hi)
        return (min(a, b), max(a, b))
    }

    switch Physics3D.b3Joint_GetType(s) {
    case Physics3D.b3_wheelJoint:
        switch r.int(0 ... 13) {
        case 0:
            let v = r.bool()
            CBox3D.b3WheelJoint_EnableSuspension(c, v)
            Physics3D.b3WheelJoint_EnableSuspension(s, v)
            return "EnableSuspension"
        case 1:
            let v = r.float(0 ... 30)
            CBox3D.b3WheelJoint_SetSuspensionHertz(c, v)
            Physics3D.b3WheelJoint_SetSuspensionHertz(s, v)
            return "SetSuspensionHertz"
        case 2:
            let v = r.float(0 ... 5)
            CBox3D.b3WheelJoint_SetSuspensionDampingRatio(c, v)
            Physics3D.b3WheelJoint_SetSuspensionDampingRatio(s, v)
            return "SetSuspensionDampingRatio"
        case 3:
            let v = r.bool()
            CBox3D.b3WheelJoint_EnableSuspensionLimit(c, v)
            Physics3D.b3WheelJoint_EnableSuspensionLimit(s, v)
            return "EnableSuspensionLimit"
        case 4:
            let (lo, hi) = r.bool() ? pair(-1 ... 1, -1 ... 1) : (0.25, 0.25)
            CBox3D.b3WheelJoint_SetSuspensionLimits(c, lo, hi)
            Physics3D.b3WheelJoint_SetSuspensionLimits(s, lo, hi)
            return "SetSuspensionLimits"
        case 5:
            let v = r.bool()
            CBox3D.b3WheelJoint_EnableSpinMotor(c, v)
            Physics3D.b3WheelJoint_EnableSpinMotor(s, v)
            return "EnableSpinMotor"
        case 6:
            let v = r.float(-10 ... 10)
            CBox3D.b3WheelJoint_SetSpinMotorSpeed(c, v)
            Physics3D.b3WheelJoint_SetSpinMotorSpeed(s, v)
            return "SetSpinMotorSpeed"
        case 7:
            let v = r.float(0 ... 500)
            CBox3D.b3WheelJoint_SetMaxSpinTorque(c, v)
            Physics3D.b3WheelJoint_SetMaxSpinTorque(s, v)
            return "SetMaxSpinTorque"
        case 8:
            let v = r.bool()
            CBox3D.b3WheelJoint_EnableSteering(c, v)
            Physics3D.b3WheelJoint_EnableSteering(s, v)
            return "EnableSteering"
        case 9:
            let v = r.float(0 ... 30)
            let w = r.float(0 ... 5)
            CBox3D.b3WheelJoint_SetSteeringHertz(c, v)
            Physics3D.b3WheelJoint_SetSteeringHertz(s, v)
            CBox3D.b3WheelJoint_SetSteeringDampingRatio(c, w)
            Physics3D.b3WheelJoint_SetSteeringDampingRatio(s, w)
            return "SetSteeringHertz/DampingRatio"
        case 10:
            let v = r.float(0 ... 500)
            CBox3D.b3WheelJoint_SetMaxSteeringTorque(c, v)
            Physics3D.b3WheelJoint_SetMaxSteeringTorque(s, v)
            return "SetMaxSteeringTorque"
        case 11:
            let v = r.bool()
            CBox3D.b3WheelJoint_EnableSteeringLimit(c, v)
            Physics3D.b3WheelJoint_EnableSteeringLimit(s, v)
            return "EnableSteeringLimit"
        case 12:
            let (lo, hi) = pair(-2 ... 2, -2 ... 2)
            CBox3D.b3WheelJoint_SetSteeringLimits(c, lo, hi)
            Physics3D.b3WheelJoint_SetSteeringLimits(s, lo, hi)
            return "SetSteeringLimits"
        default:
            let v = r.float(-2 ... 2)
            CBox3D.b3WheelJoint_SetTargetSteeringAngle(c, v)
            Physics3D.b3WheelJoint_SetTargetSteeringAngle(s, v)
            return "SetTargetSteeringAngle"
        }

    case Physics3D.b3_tireJoint:
        switch r.int(0 ... 2) {
        case 0:
            let p = r.int(0 ... 3) == 0 ? Physics3D.b3Joint_GetLocalFrameA(s).p : r.vec3(-2 ... 2)
            var n = r.int(0 ... 3) == 0 ? Physics3D.b3TireJoint_GetNormal(s) : r.unitVec3()
            if !Physics3D.b3IsNormalized(n) {
                // Box3D's input check wants a unit normal.
                n = b3Vec3(x: 0, y: 1, z: 0)
            }
            CBox3D.b3TireJoint_SetContact(c, reinterpret(p, as: CBox3D.b3Vec3.self), reinterpret(n, as: CBox3D.b3Vec3.self))
            Physics3D.b3TireJoint_SetContact(s, p, n)
            return "SetContact"
        default:
            let current = Physics3D.b3TireJoint_GetBrakeForce(s)
            let v = r.int(0 ... 3) == 0 && current >= 0 ? current : r.float(0 ... 500)
            CBox3D.b3TireJoint_SetBrakeForce(c, v)
            Physics3D.b3TireJoint_SetBrakeForce(s, v)
            return "SetBrakeForce"
        }

    default:
        switch r.int(0 ... 9) {
        case 0:
            let v = r.float(-1 ... 8)
            CBox3D.b3DistanceJoint_SetLength(c, v)
            Physics3D.b3DistanceJoint_SetLength(s, v)
            return "SetLength"
        case 1:
            let v = r.bool()
            CBox3D.b3DistanceJoint_EnableSpring(c, v)
            Physics3D.b3DistanceJoint_EnableSpring(s, v)
            return "EnableSpring"
        case 2:
            let (lo, hi) = pair(-200 ... 50, -50 ... 200)
            CBox3D.b3DistanceJoint_SetSpringForceRange(c, lo, hi)
            Physics3D.b3DistanceJoint_SetSpringForceRange(s, lo, hi)
            return "SetSpringForceRange"
        case 3:
            let v = r.float(0 ... 30)
            CBox3D.b3DistanceJoint_SetSpringHertz(c, v)
            Physics3D.b3DistanceJoint_SetSpringHertz(s, v)
            return "SetSpringHertz"
        case 4:
            let v = r.float(0 ... 5)
            CBox3D.b3DistanceJoint_SetSpringDampingRatio(c, v)
            Physics3D.b3DistanceJoint_SetSpringDampingRatio(s, v)
            return "SetSpringDampingRatio"
        case 5:
            let v = r.bool()
            CBox3D.b3DistanceJoint_EnableLimit(c, v)
            Physics3D.b3DistanceJoint_EnableLimit(s, v)
            return "EnableLimit"
        case 6:
            // Unordered and out of range: the setter clamps and orders them.
            let lo = r.bool() ? r.float(-1 ... 6) : 2e30
            let hi = r.bool() ? r.float(-1 ... 6) : 2e30
            CBox3D.b3DistanceJoint_SetLengthRange(c, lo, hi)
            Physics3D.b3DistanceJoint_SetLengthRange(s, lo, hi)
            return "SetLengthRange"
        case 7:
            let v = r.bool()
            CBox3D.b3DistanceJoint_EnableMotor(c, v)
            Physics3D.b3DistanceJoint_EnableMotor(s, v)
            return "EnableMotor"
        case 8:
            let v = r.float(-10 ... 10)
            CBox3D.b3DistanceJoint_SetMotorSpeed(c, v)
            Physics3D.b3DistanceJoint_SetMotorSpeed(s, v)
            return "SetMotorSpeed"
        default:
            let v = r.float(0 ... 500)
            CBox3D.b3DistanceJoint_SetMaxMotorForce(c, v)
            Physics3D.b3DistanceJoint_SetMaxMotorForce(s, v)
            return "SetMaxMotorForce"
        }
    }
}

/// Every getter of the joint's type in both libraries: the first that
/// differs, or nil.
private func jointBDiffGetters(_ c: CBox3D.b3JointId, _ s: Physics3D.b3JointId) -> String? {
    func f(_ name: String, _ a: Float, _ b: Float) -> String? {
        a.bitPattern == b.bitPattern ? nil : "\(name) \(a) vs \(b)"
    }
    func v(_ name: String, _ a: CBox3D.b3Vec3, _ b: Physics3D.b3Vec3) -> String? {
        bytes(a) == bytes(b) ? nil : "\(name) \(a) vs \(b)"
    }
    func t(_ name: String, _ a: Bool, _ b: Bool) -> String? {
        a == b ? nil : "\(name) \(a) vs \(b)"
    }

    var found: String?
    func check(_ d: @autoclosure () -> String?) {
        if found == nil {
            found = d()
        }
    }

    switch Physics3D.b3Joint_GetType(s) {
    case Physics3D.b3_wheelJoint:
        check(t("IsSuspensionEnabled", CBox3D.b3WheelJoint_IsSuspensionEnabled(c), Physics3D.b3WheelJoint_IsSuspensionEnabled(s)))
            check(f("GetSuspensionHertz", CBox3D.b3WheelJoint_GetSuspensionHertz(c), Physics3D.b3WheelJoint_GetSuspensionHertz(s)))
            check(f("GetSuspensionDampingRatio", CBox3D.b3WheelJoint_GetSuspensionDampingRatio(c), Physics3D.b3WheelJoint_GetSuspensionDampingRatio(s)))
            check(t("IsSuspensionLimitEnabled", CBox3D.b3WheelJoint_IsSuspensionLimitEnabled(c), Physics3D.b3WheelJoint_IsSuspensionLimitEnabled(s)))
            check(f("GetLowerSuspensionLimit", CBox3D.b3WheelJoint_GetLowerSuspensionLimit(c), Physics3D.b3WheelJoint_GetLowerSuspensionLimit(s)))
            check(f("GetUpperSuspensionLimit", CBox3D.b3WheelJoint_GetUpperSuspensionLimit(c), Physics3D.b3WheelJoint_GetUpperSuspensionLimit(s)))
            check(t("IsSpinMotorEnabled", CBox3D.b3WheelJoint_IsSpinMotorEnabled(c), Physics3D.b3WheelJoint_IsSpinMotorEnabled(s)))
            check(f("GetSpinMotorSpeed", CBox3D.b3WheelJoint_GetSpinMotorSpeed(c), Physics3D.b3WheelJoint_GetSpinMotorSpeed(s)))
            check(f("GetMaxSpinTorque", CBox3D.b3WheelJoint_GetMaxSpinTorque(c), Physics3D.b3WheelJoint_GetMaxSpinTorque(s)))
            check(f("GetSpinSpeed", CBox3D.b3WheelJoint_GetSpinSpeed(c), Physics3D.b3WheelJoint_GetSpinSpeed(s)))
            check(f("GetSpinTorque", CBox3D.b3WheelJoint_GetSpinTorque(c), Physics3D.b3WheelJoint_GetSpinTorque(s)))
            check(t("IsSteeringEnabled", CBox3D.b3WheelJoint_IsSteeringEnabled(c), Physics3D.b3WheelJoint_IsSteeringEnabled(s)))
            check(f("GetSteeringHertz", CBox3D.b3WheelJoint_GetSteeringHertz(c), Physics3D.b3WheelJoint_GetSteeringHertz(s)))
            check(f("GetSteeringDampingRatio", CBox3D.b3WheelJoint_GetSteeringDampingRatio(c), Physics3D.b3WheelJoint_GetSteeringDampingRatio(s)))
            check(f("GetMaxSteeringTorque", CBox3D.b3WheelJoint_GetMaxSteeringTorque(c), Physics3D.b3WheelJoint_GetMaxSteeringTorque(s)))
            check(t("IsSteeringLimitEnabled", CBox3D.b3WheelJoint_IsSteeringLimitEnabled(c), Physics3D.b3WheelJoint_IsSteeringLimitEnabled(s)))
            check(f("GetLowerSteeringLimit", CBox3D.b3WheelJoint_GetLowerSteeringLimit(c), Physics3D.b3WheelJoint_GetLowerSteeringLimit(s)))
            check(f("GetUpperSteeringLimit", CBox3D.b3WheelJoint_GetUpperSteeringLimit(c), Physics3D.b3WheelJoint_GetUpperSteeringLimit(s)))
            check(f("GetTargetSteeringAngle", CBox3D.b3WheelJoint_GetTargetSteeringAngle(c), Physics3D.b3WheelJoint_GetTargetSteeringAngle(s)))
            check(f("GetSteeringAngle", CBox3D.b3WheelJoint_GetSteeringAngle(c), Physics3D.b3WheelJoint_GetSteeringAngle(s)))
            check(f("GetSteeringTorque", CBox3D.b3WheelJoint_GetSteeringTorque(c), Physics3D.b3WheelJoint_GetSteeringTorque(s)))
        return found

    case Physics3D.b3_tireJoint:
        check(v("GetNormal", CBox3D.b3TireJoint_GetNormal(c), Physics3D.b3TireJoint_GetNormal(s)))
            check(f("GetBrakeForce", CBox3D.b3TireJoint_GetBrakeForce(c), Physics3D.b3TireJoint_GetBrakeForce(s)))
            check(f("GetSuspensionLength", CBox3D.b3TireJoint_GetSuspensionLength(c), Physics3D.b3TireJoint_GetSuspensionLength(s)))
            check(f("GetNormalForce", CBox3D.b3TireJoint_GetNormalForce(c), Physics3D.b3TireJoint_GetNormalForce(s)))
            check(f("GetLateralForce", CBox3D.b3TireJoint_GetLateralForce(c), Physics3D.b3TireJoint_GetLateralForce(s)))
            check(f("GetRollingForce", CBox3D.b3TireJoint_GetRollingForce(c), Physics3D.b3TireJoint_GetRollingForce(s)))
            check(t("IsSaturated", CBox3D.b3TireJoint_IsSaturated(c), Physics3D.b3TireJoint_IsSaturated(s)))
            check(f("GetSuspensionImpulse", CBox3D.b3TireJoint_GetSuspensionImpulse(c), Physics3D.b3TireJoint_GetSuspensionImpulse(s)))
            check(f("GetStopImpulse", CBox3D.b3TireJoint_GetStopImpulse(c), Physics3D.b3TireJoint_GetStopImpulse(s)))
            check(f("GetLateralImpulse", CBox3D.b3TireJoint_GetLateralImpulse(c), Physics3D.b3TireJoint_GetLateralImpulse(s)))
            check(f("GetRollingImpulse", CBox3D.b3TireJoint_GetRollingImpulse(c), Physics3D.b3TireJoint_GetRollingImpulse(s)))
        return found

    default:
        var cl: Float = 0, cu: Float = 0, sl: Float = 0, su: Float = 0
        CBox3D.b3DistanceJoint_GetSpringForceRange(c, &cl, &cu)
        Physics3D.b3DistanceJoint_GetSpringForceRange(s, &sl, &su)
        check(f("GetLength", CBox3D.b3DistanceJoint_GetLength(c), Physics3D.b3DistanceJoint_GetLength(s)))
            check(t("IsSpringEnabled", CBox3D.b3DistanceJoint_IsSpringEnabled(c), Physics3D.b3DistanceJoint_IsSpringEnabled(s)))
            check(f("GetSpringForceRange lower", cl, sl))
            check(f("GetSpringForceRange upper", cu, su))
            check(f("GetSpringHertz", CBox3D.b3DistanceJoint_GetSpringHertz(c), Physics3D.b3DistanceJoint_GetSpringHertz(s)))
            check(f("GetSpringDampingRatio", CBox3D.b3DistanceJoint_GetSpringDampingRatio(c), Physics3D.b3DistanceJoint_GetSpringDampingRatio(s)))
            check(t("IsLimitEnabled", CBox3D.b3DistanceJoint_IsLimitEnabled(c), Physics3D.b3DistanceJoint_IsLimitEnabled(s)))
            check(f("GetMinLength", CBox3D.b3DistanceJoint_GetMinLength(c), Physics3D.b3DistanceJoint_GetMinLength(s)))
            check(f("GetMaxLength", CBox3D.b3DistanceJoint_GetMaxLength(c), Physics3D.b3DistanceJoint_GetMaxLength(s)))
            check(f("GetCurrentLength", CBox3D.b3DistanceJoint_GetCurrentLength(c), Physics3D.b3DistanceJoint_GetCurrentLength(s)))
            check(t("IsMotorEnabled", CBox3D.b3DistanceJoint_IsMotorEnabled(c), Physics3D.b3DistanceJoint_IsMotorEnabled(s)))
            check(f("GetMotorSpeed", CBox3D.b3DistanceJoint_GetMotorSpeed(c), Physics3D.b3DistanceJoint_GetMotorSpeed(s)))
            check(f("GetMaxMotorForce", CBox3D.b3DistanceJoint_GetMaxMotorForce(c), Physics3D.b3DistanceJoint_GetMaxMotorForce(s)))
            check(f("GetMotorForce", CBox3D.b3DistanceJoint_GetMotorForce(c), Physics3D.b3DistanceJoint_GetMotorForce(s)))
        return found
    }
}

// MARK: Scene

/// A seeded C world of bodies joined by wheel, tire and distance joints.
private final class JointBScene {
    let worldId: CBox3D.b3WorldId

    init(_ r: inout Random) {
        var worldDef = CBox3D.b3DefaultWorldDef()
        worldDef.enableSleep = r.int(0 ... 3) == 0
        worldId = CBox3D.b3CreateWorld(&worldDef)

        var bodies: [CBox3D.b3BodyId] = []

        var groundDef = CBox3D.b3DefaultBodyDef()
        groundDef.position = CBox3D.b3Vec3(x: 0, y: -1, z: 0)
        let ground = CBox3D.b3CreateBody(worldId, &groundDef)
        var groundShape = CBox3D.b3DefaultShapeDef()
        var groundBox = CBox3D.b3MakeBoxHull(20, 1, 20)
        _ = CBox3D.b3CreateHullShape(ground, &groundShape, &groundBox.base)
        bodies.append(ground)

        // Kinematic and fixed rotation bodies in a third of the worlds: joined to them, Box3D's wheel joints
        // blow up more often than not.
        let unusualBodies = r.int(0 ... 2) == 0

        for _ in 0 ..< r.int(4 ... 16) {
            var bodyDef = CBox3D.b3DefaultBodyDef()
            let kind = r.int(0 ... 9)
            bodyDef.type = kind == 0 && unusualBodies ? CBox3D.b3_kinematicBody : CBox3D.b3_dynamicBody
            let p = r.vec3(-3 ... 3)
            bodyDef.position = CBox3D.b3Vec3(x: p.x, y: p.y + 4, z: p.z)
            bodyDef.rotation = reinterpret(r.quat(), as: CBox3D.b3Quat.self)
            bodyDef.linearVelocity = reinterpret(r.vec3(-2 ... 2), as: CBox3D.b3Vec3.self)
            bodyDef.angularVelocity = reinterpret(r.vec3(-3 ... 3), as: CBox3D.b3Vec3.self)
            bodyDef.fixedRotation = unusualBodies && r.int(0 ... 7) == 0
            let body = CBox3D.b3CreateBody(worldId, &bodyDef)
            var shapeDef = CBox3D.b3DefaultShapeDef()
            shapeDef.density = r.float(0.5 ... 3)
            if r.bool() {
                var sphere = CBox3D.b3Sphere(center: CBox3D.b3Vec3(x: 0, y: 0, z: 0), radius: r.float(0.2 ... 0.6))
                _ = CBox3D.b3CreateSphereShape(body, &shapeDef, &sphere)
            } else {
                var box = CBox3D.b3MakeBoxHull(r.float(0.1 ... 0.7), r.float(0.1 ... 0.7), r.float(0.1 ... 0.7))
                _ = CBox3D.b3CreateHullShape(body, &shapeDef, &box.base)
            }
            bodies.append(body)
        }

        for i in 0 ..< r.int(6 ... 24) {
            let a = r.int(0 ... 2) == 0 ? 0 : r.int(0 ... bodies.count - 1)
            var b = r.int(1 ... bodies.count - 1)
            if b == a {
                b = a == bodies.count - 1 ? 1 : a + 1
            }
            if b == a {
                continue
            }
            let (idA, idB) = r.int(0 ... 4) == 0 ? (bodies[b], bodies[a]) : (bodies[a], bodies[b])
            var def = jointBDef(i % 3, &r, reinterpret(idA, as: Physics3D.b3BodyId.self), reinterpret(idB, as: Physics3D.b3BodyId.self))
            if case .wheel(var d) = def, r.int(0 ... 4) != 0 {
                // Mostly a wheel whose frames start together, give or take a little: Box3D's wheel joint is
                // unstable for frames far apart with a suspension spring or limit.
                let transformA = reinterpret(CBox3D.b3Body_GetTransform(idA), as: Physics3D.b3Transform.self)
                let transformB = reinterpret(CBox3D.b3Body_GetTransform(idB), as: Physics3D.b3Transform.self)
                var frame = Physics3D.b3MulTransforms(transformA, d.base.localFrameA)
                frame.p = Physics3D.b3Add(frame.p, r.vec3(-0.05 ... 0.05))
                d.base.localFrameB = Physics3D.b3InvMulTransforms(transformB, frame)
                def = .wheel(d)
            }
            _ = jointBCreate(def, worldId, nil)
        }
    }

    func destroy() {
        CBox3D.b3DestroyWorld(worldId)
    }
}

// MARK: Stepping

/// Whether every awake body's velocity is finite.
private func jointBIsFinite(_ worldId: CBox3D.b3WorldId) -> Bool {
    let world = C.world(worldId)
    let states = Physics3D.b3GetSolverSet(world, Physics3D.b3_awakeSet).pointee.bodyStates
    for i in 0 ..< Int(states.count) {
        let state = states.data![i]
        for x in [state.linearVelocity, state.angularVelocity] where !(x.x.isFinite && x.y.isFinite && x.z.isFinite) {
            return false
        }
    }
    return true
}

private struct JointBTally {
    /// Calls, by name.
    var calls: [String: Int] = [:]
}

private func jointBTypeName(_ type: Physics3D.b3JointType) -> String? {
    switch type {
    case Physics3D.b3_wheelJoint: return "wheel"
    case Physics3D.b3_tireJoint: return "tire"
    case Physics3D.b3_distanceJoint: return "distance"
    default: return nil
    }
}

/// Every live joint sim of the world, of the wheel, tire and distance types.
private func jointBSims(_ world: P3World) -> [UnsafeMutablePointer<Physics3D.b3JointSim>] {
    var sims: [UnsafeMutablePointer<Physics3D.b3JointSim>] = []
    let joints = world.pointee.joints
    for i in 0 ..< Int(joints.count) {
        let joint = joints.data! + i
        if joint.pointee.setIndex == Physics3D.B3_NULL_INDEX || jointBTypeName(joint.pointee.type) == nil {
            continue
        }
        sims.append(Physics3D.b3GetJointSim(world, joint))
    }
    return sims
}

/// The joint sims in the constraint graph's colors, the overflow included, of the wheel, tire and distance types.
private func jointBGraphSims(_ world: P3World) -> [UnsafeMutablePointer<Physics3D.b3JointSim>] {
    var sims: [UnsafeMutablePointer<Physics3D.b3JointSim>] = []
    let colors = Physics3D.b3ConstraintGraphColors(Physics3D.b3Address(of: &world.pointee.constraintGraph))
    for c in 0 ..< Int(Physics3D.B3_GRAPH_COLOR_COUNT) {
        let jointSims = colors[c].jointSims
        for i in 0 ..< Int(jointSims.count) {
            let sim = jointSims.data! + i
            if jointBTypeName(sim.pointee.type) != nil {
                sims.append(sim)
            }
        }
    }
    return sims
}

/// Steps a C world with Box3D's pull API, checking the joints' solver
/// functions on the step's state before its solver task runs.
private func jointBStep(
    _ worldId: CBox3D.b3WorldId, _ timeStep: Float, _ subStepCount: Int32, _ tally: inout JointBTally
) -> String? {
    var mismatch: String?
    var batch = CBox3D.b3World_BeginStep(worldId, timeStep, subStepCount)
    while batch.count > 0 {
        for i in 0 ..< Int(batch.count) {
            let task = batch.tasks![i]
            if task.type == CBox3D.b3_taskSolver && mismatch == nil {
                let world = C.world(worldId)
                mismatch = jointBCompareSolver(world, world.pointee.stepContext!, &tally)
            }
            task.fcn!(task.context)
        }
        batch = CBox3D.b3World_ContinueStep(worldId)
    }
    return mismatch
}

private func jointBCompareSolver(
    _ world: P3World, _ context: UnsafeMutablePointer<Physics3D.b3StepContext>, _ tally: inout JointBTally
) -> String? {
    let sims = jointBGraphSims(world)
    if sims.isEmpty {
        return nil
    }

    let awakeSet = Physics3D.b3GetSolverSet(world, Physics3D.b3_awakeSet)
    let bodyCount = Int(awakeSet.pointee.bodyStates.count)
    let statesBase = UnsafeMutableRawPointer(awakeSet.pointee.bodyStates.data!)
    let statesCount = bodyCount * MemoryLayout<Physics3D.b3BodyState>.stride
    let simSize = MemoryLayout<Physics3D.b3JointSim>.stride

    func capture(_ sim: UnsafeMutablePointer<Physics3D.b3JointSim>) -> [UInt8] {
        Array(UnsafeRawBufferPointer(start: statesBase, count: statesCount)) + Array(UnsafeRawBufferPointer(start: UnsafeRawPointer(sim), count: simSize))
    }
    func restore(_ sim: UnsafeMutablePointer<Physics3D.b3JointSim>, _ saved: [UInt8]) {
        saved.withUnsafeBytes { raw in
            statesBase.copyMemory(from: raw.baseAddress!, byteCount: statesCount)
            UnsafeMutableRawPointer(sim).copyMemory(from: raw.baseAddress! + statesCount, byteCount: simSize)
        }
    }

    // Everything the comparisons write, put back before Box3D's solver task runs.
    let savedStates = Array(UnsafeRawBufferPointer(start: statesBase, count: statesCount))
    let savedSims = sims.map { Array(UnsafeRawBufferPointer(start: UnsafeRawPointer($0), count: simSize)) }
    defer {
        savedStates.withUnsafeBytes { statesBase.copyMemory(from: $0.baseAddress!, byteCount: statesCount) }
        for (sim, bytes) in zip(sims, savedSims) {
            bytes.withUnsafeBytes { UnsafeMutableRawPointer(sim).copyMemory(from: $0.baseAddress!, byteCount: simSize) }
        }
    }

    let rawContext = UnsafeMutableRawPointer(context)

    /// Runs `function` on each joint with Box3D's code and Physics3D's in turn, keeping Box3D's result.
    func compare(_ function: String, _ c: (UnsafeMutableRawPointer) -> Void, _ s: (UnsafeMutablePointer<Physics3D.b3JointSim>) -> Void) -> String? {
        for sim in sims {
            let name = jointBTypeName(sim.pointee.type)!
            let saved = capture(sim)
            c(UnsafeMutableRawPointer(sim))
            let theirs = capture(sim)
            restore(sim, saved)
            s(sim)
            let ours = capture(sim)
            restore(sim, theirs)
            tally.calls["\(name) \(function)", default: 0] += 1
            if let offset = jointBFirstDifference(ours, theirs) {
                let place = offset < statesCount
                    ? "body state \(offset / MemoryLayout<Physics3D.b3BodyState>.stride) byte \(offset % MemoryLayout<Physics3D.b3BodyState>.stride)"
                    : "joint sim byte \(offset - statesCount)"
                let word = offset & ~3
                let a = ours[word ..< word + 4].withUnsafeBytes { $0.loadUnaligned(as: Float.self) }
                let b = theirs[word ..< word + 4].withUnsafeBytes { $0.loadUnaligned(as: Float.self) }
                return "\(name) \(function) differs at \(place): \(a) vs Box3D's \(b)"
            }
        }
        return nil
    }

    func countBranches() {
        for sim in sims {
            let joint = Physics3D.b3Array_Get(world.pointee.joints, sim.pointee.jointId)
            let bodyA = Physics3D.b3Array_Get(world.pointee.bodies, sim.pointee.bodyIdA)
            let bodyB = Physics3D.b3Array_Get(world.pointee.bodies, sim.pointee.bodyIdB)
            _ = joint
            if bodyA.pointee.setIndex == Physics3D.b3_staticSet || bodyB.pointee.setIndex == Physics3D.b3_staticSet {
                tally.calls["static body", default: 0] += 1
            }
            if bodyA.pointee.type == Physics3D.b3_kinematicBody || bodyB.pointee.type == Physics3D.b3_kinematicBody {
                tally.calls["kinematic body", default: 0] += 1
            }
            switch sim.pointee.type {
            case Physics3D.b3_wheelJoint:
                let j = sim.wheelJoint.pointee
                if sim.pointee.fixedRotation { tally.calls["wheel fixed rotation", default: 0] += 1 }
                if j.enableSteering { tally.calls["wheel steering", default: 0] += 1 }
                if j.enableSteering && j.enableSteeringLimit { tally.calls["wheel steering limit", default: 0] += 1 }
                if j.enableSuspensionLimit { tally.calls["wheel suspension limit", default: 0] += 1 }
            case Physics3D.b3_tireJoint:
                let j = sim.tireJoint.pointee
                if j.saturated { tally.calls["tire saturated", default: 0] += 1 }
                if j.stopImpulse > 0 { tally.calls["tire stop", default: 0] += 1 }
            default:
                let j = sim.distanceJoint.pointee
                if j.enableSpring && (j.minLength < j.maxLength || j.enableLimit == false) {
                    tally.calls["distance soft", default: 0] += 1
                    if j.enableLimit { tally.calls["distance limit", default: 0] += 1 }
                } else {
                    tally.calls["distance rigid", default: 0] += 1
                }
            }
        }
    }

    if let m = compare("prepare", { base in
        switch UnsafeMutablePointer<Physics3D.b3JointSim>(OpaquePointer(base)).pointee.type {
        case Physics3D.b3_wheelJoint: CBox3DInternal.b3PrepareWheelJoint(base, rawContext)
        case Physics3D.b3_tireJoint: CBox3DInternal.b3PrepareTireJoint(base, rawContext)
        default: CBox3DInternal.b3PrepareDistanceJoint(base, rawContext)
        }
    }, { base in
        switch base.pointee.type {
        case Physics3D.b3_wheelJoint: Physics3D.b3PrepareWheelJoint(base, context)
        case Physics3D.b3_tireJoint: Physics3D.b3PrepareTireJoint(base, context)
        default: Physics3D.b3PrepareDistanceJoint(base, context)
        }
    }) {
        return m
    }

    countBranches()

    func warmStart() -> String? {
        compare("warm start", { base in
            switch UnsafeMutablePointer<Physics3D.b3JointSim>(OpaquePointer(base)).pointee.type {
            case Physics3D.b3_wheelJoint: CBox3DInternal.b3WarmStartWheelJoint(base, rawContext)
            case Physics3D.b3_tireJoint: CBox3DInternal.b3WarmStartTireJoint(base, rawContext)
            default: CBox3DInternal.b3WarmStartDistanceJoint(base, rawContext)
            }
        }, { base in
            switch base.pointee.type {
            case Physics3D.b3_wheelJoint: Physics3D.b3WarmStartWheelJoint(base, context)
            case Physics3D.b3_tireJoint: Physics3D.b3WarmStartTireJoint(base, context)
            default: Physics3D.b3WarmStartDistanceJoint(base, context)
            }
        })
    }

    func solve(_ useBias: Bool) -> String? {
        compare(useBias ? "solve" : "relax", { base in
            switch UnsafeMutablePointer<Physics3D.b3JointSim>(OpaquePointer(base)).pointee.type {
            case Physics3D.b3_wheelJoint: CBox3DInternal.b3SolveWheelJoint(base, rawContext, useBias)
            case Physics3D.b3_tireJoint: CBox3DInternal.b3SolveTireJoint(base, rawContext, useBias)
            default: CBox3DInternal.b3SolveDistanceJoint(base, rawContext, useBias)
            }
        }, { base in
            switch base.pointee.type {
            case Physics3D.b3_wheelJoint: Physics3D.b3SolveWheelJoint(base, context, useBias)
            case Physics3D.b3_tireJoint: Physics3D.b3SolveTireJoint(base, context, useBias)
            default: Physics3D.b3SolveDistanceJoint(base, context, useBias)
            }
        })
    }

    // The sub-steps of b3SolverTask, joints only, with Box3D's integrators between.
    for _ in 0 ..< max(1, Int(context.pointee.subStepCount)) {
        CBox3DInternal.b3x_B_IntegrateVelocitiesTask(0, Int32(bodyCount), rawContext)
        if let m = warmStart() ?? solve(true) {
            return m
        }
        CBox3DInternal.b3x_B_IntegratePositionsTask(0, Int32(bodyCount), rawContext)
        if let m = solve(false) {
            return m
        }
    }
    countBranches()
    return nil
}

/// The offset of the first byte where two captures differ, other than in a
/// 4-byte word that is a nan in both: which nan an operation passes on is
/// the one difference allowed.
private func jointBFirstDifference(_ a: [UInt8], _ b: [UInt8]) -> Int? {
    if a == b {
        return nil
    }
    precondition(a.count == b.count && a.count % 4 == 0)
    var word = 0
    while word < a.count {
        if a[word ..< word + 4] != b[word ..< word + 4] {
            let x = a[word ..< word + 4].withUnsafeBytes { $0.loadUnaligned(as: Float.self) }
            let y = b[word ..< word + 4].withUnsafeBytes { $0.loadUnaligned(as: Float.self) }
            if !(x.isNaN && y.isNaN) {
                return word + (0 ..< 4).first { a[word + $0] != b[word + $0] }!
            }
        }
        word += 4
    }
    return nil
}

// MARK: Forces and drawing

/// Every joint's force and torque and drawing, with Box3D's functions and
/// Physics3D's on the C world.
private func jointBCompareForcesAndDrawing(_ worldId: CBox3D.b3WorldId, _ r: inout Random, _ tally: inout JointBTally) -> String? {
    let world = C.world(worldId)
    let rawWorld = UnsafeMutableRawPointer(world)
    for sim in jointBSims(world) {
        let name = jointBTypeName(sim.pointee.type)!
        let raw = UnsafeMutableRawPointer(sim)
        let theirs: CBox3D.b3Vec3
        let ours: Physics3D.b3Vec3
        switch sim.pointee.type {
        case Physics3D.b3_wheelJoint:
            theirs = CBox3DInternal.b3GetWheelJointForce(rawWorld, raw)
            ours = Physics3D.b3GetWheelJointForce(world, sim)
            let theirTorque = CBox3DInternal.b3GetWheelJointTorque(rawWorld, raw)
            let ourTorque = Physics3D.b3GetWheelJointTorque(world, sim)
            tally.calls["wheel torque", default: 0] += 1
            if jointBFirstDifference(bytes(theirTorque), bytes(ourTorque)) != nil {
                return "wheel torque \(theirTorque) vs \(ourTorque)"
            }
        case Physics3D.b3_tireJoint:
            theirs = CBox3DInternal.b3GetTireJointForce(rawWorld, raw)
            ours = Physics3D.b3GetTireJointForce(world, sim)
        default:
            theirs = CBox3DInternal.b3GetDistanceJointForce(rawWorld, raw)
            ours = Physics3D.b3GetDistanceJointForce(world, sim)
        }
        tally.calls["\(name) force", default: 0] += 1
        if jointBFirstDifference(bytes(theirs), bytes(ours)) != nil {
            return "\(name) force \(theirs) vs \(ours)"
        }

        let extras = r.bool()
        if extras && sim.pointee.type == Physics3D.b3_tireJoint {
            tally.calls["tire extras", default: 0] += 1
        }
        if let m = jointBCompareDraw(world, sim, scale: r.float(0.1 ... 3), extras: extras) {
            return m
        }
        tally.calls["\(name) draw", default: 0] += 1
    }
    return nil
}

/// One debug-draw callback call: its name, its arguments' bits and its text.
private struct JointBDrawCall: Equatable, CustomStringConvertible {
    var name: String
    var bits: [UInt32]
    var text: String?

    /// Equal bits, or both nan; equal text, but for the sign of a nan, which
    /// glibc prints: which nan an operation passes on may differ.
    static func == (a: JointBDrawCall, b: JointBDrawCall) -> Bool {
        a.name == b.name && a.text?.replacing("-nan", with: "nan") == b.text?.replacing("-nan", with: "nan")
            && a.bits.count == b.bits.count
            && zip(a.bits, b.bits).allSatisfy { $0 == $1 || (Float(bitPattern: $0).isNaN && Float(bitPattern: $1).isNaN) }
    }

    var description: String {
        "\(name)(\(bits.map { Float(bitPattern: $0) }), \(text ?? ""))"
    }
}

private final class JointBDrawLog {
    var calls: [JointBDrawCall] = []

    static func from(_ context: UnsafeMutableRawPointer?) -> JointBDrawLog {
        Unmanaged<JointBDrawLog>.fromOpaque(context!).takeUnretainedValue()
    }

    func segment(_ p1: [Float], _ p2: [Float], _ color: UInt32) {
        calls.append(JointBDrawCall(name: "segment", bits: (p1 + p2).map(\.bitPattern) + [color]))
    }

    func point(_ p: [Float], _ size: Float, _ color: UInt32) {
        calls.append(JointBDrawCall(name: "point", bits: (p + [size]).map(\.bitPattern) + [color]))
    }

    func string(_ p: [Float], _ s: UnsafePointer<CChar>?, _ color: UInt32) {
        calls.append(JointBDrawCall(name: "string", bits: p.map(\.bitPattern) + [color], text: s.map { String(cString: $0) }))
    }
}

/// Draws a joint with Box3D's function and Physics3D's and compares the
/// callback calls.
private func jointBCompareDraw(_ world: P3World, _ sim: UnsafeMutablePointer<Physics3D.b3JointSim>, scale: Float, extras: Bool) -> String? {
    let transformA = Physics3D.b3GetBodyTransform(world, sim.pointee.bodyIdA)
    let transformB = Physics3D.b3GetBodyTransform(world, sim.pointee.bodyIdB)
    let cA = reinterpret(transformA, as: CBox3D.b3WorldTransform.self)
    let cB = reinterpret(transformB, as: CBox3D.b3WorldTransform.self)

    let theirs = JointBDrawLog()
    var cDraw = CBox3D.b3DefaultDebugDraw()
    cDraw.DrawSegmentFcn = { p1, p2, color, context in
        JointBDrawLog.from(context).segment([p1.x, p1.y, p1.z], [p2.x, p2.y, p2.z], UInt32(truncatingIfNeeded: color.rawValue))
    }
    cDraw.DrawPointFcn = { p, size, color, context in
        JointBDrawLog.from(context).point([p.x, p.y, p.z], size, UInt32(truncatingIfNeeded: color.rawValue))
    }
    cDraw.DrawStringFcn = { p, s, color, context in
        JointBDrawLog.from(context).string([p.x, p.y, p.z], s, UInt32(truncatingIfNeeded: color.rawValue))
    }
    cDraw.drawJointExtras = extras
    cDraw.context = Unmanaged.passUnretained(theirs).toOpaque()

    let ours = JointBDrawLog()
    var sDraw = Physics3D.b3DefaultDebugDraw()
    sDraw.DrawSegmentFcn = { p1, p2, color, context in
        JointBDrawLog.from(context).segment([p1.x, p1.y, p1.z], [p2.x, p2.y, p2.z], color.rawValue)
    }
    sDraw.DrawPointFcn = { p, size, color, context in
        JointBDrawLog.from(context).point([p.x, p.y, p.z], size, color.rawValue)
    }
    sDraw.DrawStringFcn = { p, s, color, context in
        JointBDrawLog.from(context).string([p.x, p.y, p.z], s, color.rawValue)
    }
    sDraw.drawJointExtras = extras
    sDraw.context = Unmanaged.passUnretained(ours).toOpaque()

    let raw = UnsafeMutableRawPointer(sim)
    let name = jointBTypeName(sim.pointee.type)!
    switch sim.pointee.type {
    case Physics3D.b3_wheelJoint:
        CBox3DInternal.b3DrawWheelJoint(&cDraw, raw, cA, cB, scale)
        Physics3D.b3DrawWheelJoint(&sDraw, sim, transformA, transformB, scale)
    case Physics3D.b3_tireJoint:
        CBox3DInternal.b3DrawTireJoint(&cDraw, UnsafeMutableRawPointer(world), raw, cA, cB, scale)
        Physics3D.b3DrawTireJoint(&sDraw, world, sim, transformA, transformB, scale)
    default:
        CBox3DInternal.b3DrawDistanceJoint(&cDraw, raw, cA, cB)
        Physics3D.b3DrawDistanceJoint(&sDraw, sim, transformA, transformB)
    }

    if theirs.calls != ours.calls {
        let index = zip(theirs.calls, ours.calls).enumerated().first { $0.element.0 != $0.element.1 }?.offset ?? min(theirs.calls.count, ours.calls.count)
        let t = index < theirs.calls.count ? theirs.calls[index].description : "nothing"
        let o = index < ours.calls.count ? ours.calls[index].description : "nothing"
        return "\(name) draw call \(index): \(t) vs \(o)"
    }
    return nil
}
