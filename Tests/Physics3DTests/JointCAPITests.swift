//
//  JointCAPITests.swift
//  Physics3DTests
//
//  The public APIs of spherical_joint.c, motor_joint.c, mover_joint.c and
//  pogo_joint.c against Box3D's: the same seeded world built in each library
//  (bodies of every type, at random places and rotations), the same joints
//  of the four kinds, then a seeded run of their setters, each with values
//  Box3D's input checks accept (pogo setters sometimes with the value the
//  joint already has, which returns early). After each setter, every getter
//  of every joint is compared bit for bit.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

extension WorldSuites {

    @Suite struct JointCAPITests {

        init() {
            C.syncWorldGenerations()
        }

        @Test(arguments: 1 ... 24 as ClosedRange<UInt64>)
        func gettersAfterSettersAreBox3Ds(seed: UInt64) {
            var r = Random(seed: 57_000 &+ seed)

            var cWorldDef = CBox3D.b3DefaultWorldDef()
            let cWorld = CBox3D.b3CreateWorld(&cWorldDef)
            let sWorld = Physics3D.b3CreateWorld(Physics3D.b3DefaultWorldDef())
            defer {
                CBox3D.b3DestroyWorld(cWorld)
                Physics3D.b3DestroyWorld(sWorld)
            }

            var bodies: [(Physics3D.b3BodyId, Bool)] = []
            for _ in 0 ..< r.int(2 ... 12) {
                var def = Physics3D.b3DefaultBodyDef()
                let roll = r.int(0 ... 9)
                def.type = roll == 0 ? Physics3D.b3_staticBody : roll == 1 ? Physics3D.b3_kinematicBody : Physics3D.b3_dynamicBody
                def.position = r.vec3(-20 ... 20)
                def.rotation = r.quat()
                var cdef = reinterpretDef(def, as: CBox3D.b3BodyDef.self)
                let c = CBox3D.b3CreateBody(cWorld, &cdef)
                let s = Physics3D.b3CreateBody(sWorld, def)
                #expect(sameId(c, s, worlds: false))
                bodies.append((s, def.type == Physics3D.b3_staticBody))
            }

            let kinds = [3, 4, 6, 9] // motor, mover, pogo, spherical in jointKindNames
            var joints: [(CBox3D.b3JointId, Physics3D.b3JointId)] = []
            for _ in 0 ..< r.int(1 ... 12) {
                let a = r.int(0 ... bodies.count - 1)
                var b = r.int(0 ... bodies.count - 1)
                if b == a {
                    b = (a + 1) % bodies.count
                }
                if a == b || (bodies[a].1 && bodies[b].1) {
                    continue
                }
                joints.append(createSeededJoint(kinds[r.int(0 ... 3)], &r, cWorld, sWorld, bodies[a].0, bodies[b].0, collideConnected: r.bool()))
            }
            for (c, s) in joints {
                if let d = jointCDiffGetters(c, s) {
                    Issue.record("seed \(seed), created: \(d)")
                    return
                }
            }
            if joints.isEmpty {
                return
            }

            for step in 0 ..< 200 {
                let (c, s) = joints[r.int(0 ... joints.count - 1)]
                let what = jointCSetRandom(&r, c, s)
                for (c, s) in joints {
                    if let d = jointCDiffGetters(c, s) {
                        Issue.record("seed \(seed) step \(step), after \(what): \(d)")
                        return
                    }
                }
            }
        }
    }
}

/// Calls one of the joint's setters, with the same seeded value, in both
/// libraries. Returns its name.
private func jointCSetRandom(_ r: inout Random, _ c: CBox3D.b3JointId, _ s: Physics3D.b3JointId) -> String {
    func cVec(_ v: Physics3D.b3Vec3) -> CBox3D.b3Vec3 {
        reinterpret(v, as: CBox3D.b3Vec3.self)
    }

    switch Physics3D.b3Joint_GetType(s) {
    case Physics3D.b3_sphericalJoint:
        switch r.int(0 ... 9) {
        case 0:
            let on = r.bool()
            CBox3D.b3SphericalJoint_EnableConeLimit(c, on)
            Physics3D.b3SphericalJoint_EnableConeLimit(s, on)
            return "EnableConeLimit"
        case 1:
            let angle = r.float(0 ... 0.5 * Physics3D.B3_PI)
            CBox3D.b3SphericalJoint_SetConeLimit(c, angle)
            Physics3D.b3SphericalJoint_SetConeLimit(s, angle)
            return "SetConeLimit"
        case 2:
            let on = r.bool()
            CBox3D.b3SphericalJoint_EnableTwistLimit(c, on)
            Physics3D.b3SphericalJoint_EnableTwistLimit(s, on)
            return "EnableTwistLimit"
        case 3:
            let lower = r.float(-4 ... 4), upper = r.float(-4 ... 4)
            CBox3D.b3SphericalJoint_SetTwistLimits(c, lower, upper)
            Physics3D.b3SphericalJoint_SetTwistLimits(s, lower, upper)
            return "SetTwistLimits"
        case 4:
            let on = r.bool()
            CBox3D.b3SphericalJoint_EnableSpring(c, on)
            Physics3D.b3SphericalJoint_EnableSpring(s, on)
            return "EnableSpring"
        case 5:
            let q = r.quat()
            CBox3D.b3SphericalJoint_SetTargetRotation(c, reinterpret(q, as: CBox3D.b3Quat.self))
            Physics3D.b3SphericalJoint_SetTargetRotation(s, q)
            return "SetTargetRotation"
        case 6:
            let hertz = r.float(0 ... 30), damping = r.float(0 ... 5)
            CBox3D.b3SphericalJoint_SetSpringHertz(c, hertz)
            Physics3D.b3SphericalJoint_SetSpringHertz(s, hertz)
            CBox3D.b3SphericalJoint_SetSpringDampingRatio(c, damping)
            Physics3D.b3SphericalJoint_SetSpringDampingRatio(s, damping)
            return "SetSpringHertz, SetSpringDampingRatio"
        case 7:
            let on = r.bool()
            CBox3D.b3SphericalJoint_EnableMotor(c, on)
            Physics3D.b3SphericalJoint_EnableMotor(s, on)
            return "EnableMotor"
        case 8:
            let v = r.vec3(-5 ... 5)
            CBox3D.b3SphericalJoint_SetMotorVelocity(c, cVec(v))
            Physics3D.b3SphericalJoint_SetMotorVelocity(s, v)
            return "SetMotorVelocity"
        default:
            let torque = r.float(0 ... 500)
            CBox3D.b3SphericalJoint_SetMaxMotorTorque(c, torque)
            Physics3D.b3SphericalJoint_SetMaxMotorTorque(s, torque)
            return "SetMaxMotorTorque"
        }

    case Physics3D.b3_motorJoint:
        // Any valid float: the spring maxima clamp at zero.
        let value = r.float(-50 ... 500)
        switch r.int(0 ... 9) {
        case 0:
            let v = r.vec3(-5 ... 5)
            CBox3D.b3MotorJoint_SetLinearVelocity(c, cVec(v))
            Physics3D.b3MotorJoint_SetLinearVelocity(s, v)
            return "SetLinearVelocity"
        case 1:
            let v = r.vec3(-5 ... 5)
            CBox3D.b3MotorJoint_SetAngularVelocity(c, cVec(v))
            Physics3D.b3MotorJoint_SetAngularVelocity(s, v)
            return "SetAngularVelocity"
        case 2:
            CBox3D.b3MotorJoint_SetMaxVelocityTorque(c, value)
            Physics3D.b3MotorJoint_SetMaxVelocityTorque(s, value)
            return "SetMaxVelocityTorque"
        case 3:
            CBox3D.b3MotorJoint_SetMaxVelocityForce(c, value)
            Physics3D.b3MotorJoint_SetMaxVelocityForce(s, value)
            return "SetMaxVelocityForce"
        case 4:
            CBox3D.b3MotorJoint_SetLinearHertz(c, value)
            Physics3D.b3MotorJoint_SetLinearHertz(s, value)
            return "SetLinearHertz"
        case 5:
            CBox3D.b3MotorJoint_SetLinearDampingRatio(c, value)
            Physics3D.b3MotorJoint_SetLinearDampingRatio(s, value)
            return "SetLinearDampingRatio"
        case 6:
            CBox3D.b3MotorJoint_SetAngularHertz(c, value)
            Physics3D.b3MotorJoint_SetAngularHertz(s, value)
            return "SetAngularHertz"
        case 7:
            CBox3D.b3MotorJoint_SetAngularDampingRatio(c, value)
            Physics3D.b3MotorJoint_SetAngularDampingRatio(s, value)
            return "SetAngularDampingRatio"
        case 8:
            CBox3D.b3MotorJoint_SetMaxSpringForce(c, value)
            Physics3D.b3MotorJoint_SetMaxSpringForce(s, value)
            return "SetMaxSpringForce"
        default:
            CBox3D.b3MotorJoint_SetMaxSpringTorque(c, value)
            Physics3D.b3MotorJoint_SetMaxSpringTorque(s, value)
            return "SetMaxSpringTorque"
        }

    case Physics3D.b3_moverJoint:
        if r.bool() {
            let v = r.vec3(-5 ... 5)
            CBox3D.b3MoverJoint_SetLinearVelocity(c, cVec(v))
            Physics3D.b3MoverJoint_SetLinearVelocity(s, v)
            return "SetLinearVelocity"
        }
        let force = r.float(0 ... 500)
        CBox3D.b3MoverJoint_SetMaxVelocityForce(c, force)
        Physics3D.b3MoverJoint_SetMaxVelocityForce(s, force)
        return "SetMaxVelocityForce"

    default:
        // Pogo: one time in four the value the joint has, which returns early.
        let same = r.int(0 ... 3) == 0
        switch r.int(0 ... 5) {
        case 0:
            let value = same ? Physics3D.b3PogoJoint_GetRestLength(s) : r.float(0 ... 3)
            CBox3D.b3PogoJoint_SetRestLength(c, value)
            Physics3D.b3PogoJoint_SetRestLength(s, value)
            return "SetRestLength"
        case 1:
            let value = same ? Physics3D.b3PogoJoint_GetSpringHertz(s) : r.float(0 ... 30)
            CBox3D.b3PogoJoint_SetSpringHertz(c, value)
            Physics3D.b3PogoJoint_SetSpringHertz(s, value)
            return "SetSpringHertz"
        case 2:
            let value = same ? Physics3D.b3PogoJoint_GetSpringDampingRatio(s) : r.float(0 ... 5)
            CBox3D.b3PogoJoint_SetSpringDampingRatio(c, value)
            Physics3D.b3PogoJoint_SetSpringDampingRatio(s, value)
            return "SetSpringDampingRatio"
        case 3:
            let value = same ? Physics3D.b3PogoJoint_GetMaxTensionForce(s) : r.float(0 ... 500)
            CBox3D.b3PogoJoint_SetMaxTensionForce(c, value)
            Physics3D.b3PogoJoint_SetMaxTensionForce(s, value)
            return "SetMaxTensionForce"
        case 4:
            let value = same ? Physics3D.b3PogoJoint_GetMaxCompressionForce(s) : r.float(0 ... 500)
            CBox3D.b3PogoJoint_SetMaxCompressionForce(c, value)
            Physics3D.b3PogoJoint_SetMaxCompressionForce(s, value)
            return "SetMaxCompressionForce"
        default:
            let value = same ? Physics3D.b3PogoJoint_GetNormal(s) : r.unitVec3()
            CBox3D.b3PogoJoint_SetNormal(c, cVec(value))
            Physics3D.b3PogoJoint_SetNormal(s, value)
            return "SetNormal"
        }
    }
}

/// Every getter of a joint of the four kinds, in both libraries: the first
/// that differs, or nil.
private func jointCDiffGetters(_ c: CBox3D.b3JointId, _ s: Physics3D.b3JointId) -> String? {
    var differences: [String] = []
    func check<A, B>(_ name: String, _ theirs: A, _ ours: B) {
        if !sameWords(ours, theirs) {
            differences.append("\(name): \(ours) vs \(theirs)")
        }
    }

    switch Physics3D.b3Joint_GetType(s) {
    case Physics3D.b3_sphericalJoint:
        check("IsConeLimitEnabled", CBox3D.b3SphericalJoint_IsConeLimitEnabled(c), Physics3D.b3SphericalJoint_IsConeLimitEnabled(s))
        check("GetConeLimit", CBox3D.b3SphericalJoint_GetConeLimit(c), Physics3D.b3SphericalJoint_GetConeLimit(s))
        check("GetConeAngle", CBox3D.b3SphericalJoint_GetConeAngle(c), Physics3D.b3SphericalJoint_GetConeAngle(s))
        check("IsTwistLimitEnabled", CBox3D.b3SphericalJoint_IsTwistLimitEnabled(c), Physics3D.b3SphericalJoint_IsTwistLimitEnabled(s))
        check("GetLowerTwistLimit", CBox3D.b3SphericalJoint_GetLowerTwistLimit(c), Physics3D.b3SphericalJoint_GetLowerTwistLimit(s))
        check("GetUpperTwistLimit", CBox3D.b3SphericalJoint_GetUpperTwistLimit(c), Physics3D.b3SphericalJoint_GetUpperTwistLimit(s))
        check("GetTwistAngle", CBox3D.b3SphericalJoint_GetTwistAngle(c), Physics3D.b3SphericalJoint_GetTwistAngle(s))
        check("IsSpringEnabled", CBox3D.b3SphericalJoint_IsSpringEnabled(c), Physics3D.b3SphericalJoint_IsSpringEnabled(s))
        check("GetSpringHertz", CBox3D.b3SphericalJoint_GetSpringHertz(c), Physics3D.b3SphericalJoint_GetSpringHertz(s))
        check("GetSpringDampingRatio", CBox3D.b3SphericalJoint_GetSpringDampingRatio(c), Physics3D.b3SphericalJoint_GetSpringDampingRatio(s))
        check("GetTargetRotation", CBox3D.b3SphericalJoint_GetTargetRotation(c), Physics3D.b3SphericalJoint_GetTargetRotation(s))
        check("IsMotorEnabled", CBox3D.b3SphericalJoint_IsMotorEnabled(c), Physics3D.b3SphericalJoint_IsMotorEnabled(s))
        check("GetMotorVelocity", CBox3D.b3SphericalJoint_GetMotorVelocity(c), Physics3D.b3SphericalJoint_GetMotorVelocity(s))
        check("GetMaxMotorTorque", CBox3D.b3SphericalJoint_GetMaxMotorTorque(c), Physics3D.b3SphericalJoint_GetMaxMotorTorque(s))
        check("GetMotorTorque", CBox3D.b3SphericalJoint_GetMotorTorque(c), Physics3D.b3SphericalJoint_GetMotorTorque(s))

    case Physics3D.b3_motorJoint:
        check("GetLinearVelocity", CBox3D.b3MotorJoint_GetLinearVelocity(c), Physics3D.b3MotorJoint_GetLinearVelocity(s))
        check("GetAngularVelocity", CBox3D.b3MotorJoint_GetAngularVelocity(c), Physics3D.b3MotorJoint_GetAngularVelocity(s))
        check("GetMaxVelocityTorque", CBox3D.b3MotorJoint_GetMaxVelocityTorque(c), Physics3D.b3MotorJoint_GetMaxVelocityTorque(s))
        check("GetMaxVelocityForce", CBox3D.b3MotorJoint_GetMaxVelocityForce(c), Physics3D.b3MotorJoint_GetMaxVelocityForce(s))
        check("GetLinearHertz", CBox3D.b3MotorJoint_GetLinearHertz(c), Physics3D.b3MotorJoint_GetLinearHertz(s))
        check("GetLinearDampingRatio", CBox3D.b3MotorJoint_GetLinearDampingRatio(c), Physics3D.b3MotorJoint_GetLinearDampingRatio(s))
        check("GetAngularHertz", CBox3D.b3MotorJoint_GetAngularHertz(c), Physics3D.b3MotorJoint_GetAngularHertz(s))
        check("GetAngularDampingRatio", CBox3D.b3MotorJoint_GetAngularDampingRatio(c), Physics3D.b3MotorJoint_GetAngularDampingRatio(s))
        check("GetMaxSpringForce", CBox3D.b3MotorJoint_GetMaxSpringForce(c), Physics3D.b3MotorJoint_GetMaxSpringForce(s))
        check("GetMaxSpringTorque", CBox3D.b3MotorJoint_GetMaxSpringTorque(c), Physics3D.b3MotorJoint_GetMaxSpringTorque(s))

    case Physics3D.b3_moverJoint:
        check("GetLinearVelocity", CBox3D.b3MoverJoint_GetLinearVelocity(c), Physics3D.b3MoverJoint_GetLinearVelocity(s))
        check("GetMaxVelocityForce", CBox3D.b3MoverJoint_GetMaxVelocityForce(c), Physics3D.b3MoverJoint_GetMaxVelocityForce(s))

    default:
        check("GetRestLength", CBox3D.b3PogoJoint_GetRestLength(c), Physics3D.b3PogoJoint_GetRestLength(s))
        check("GetSpringHertz", CBox3D.b3PogoJoint_GetSpringHertz(c), Physics3D.b3PogoJoint_GetSpringHertz(s))
        check("GetSpringDampingRatio", CBox3D.b3PogoJoint_GetSpringDampingRatio(c), Physics3D.b3PogoJoint_GetSpringDampingRatio(s))
        check("GetMaxTensionForce", CBox3D.b3PogoJoint_GetMaxTensionForce(c), Physics3D.b3PogoJoint_GetMaxTensionForce(s))
        check("GetMaxCompressionForce", CBox3D.b3PogoJoint_GetMaxCompressionForce(c), Physics3D.b3PogoJoint_GetMaxCompressionForce(s))
        check("GetNormal", CBox3D.b3PogoJoint_GetNormal(c), Physics3D.b3PogoJoint_GetNormal(s))
        check("GetCurrentLength", CBox3D.b3PogoJoint_GetCurrentLength(c), Physics3D.b3PogoJoint_GetCurrentLength(s))
        check("GetImpulse", CBox3D.b3PogoJoint_GetImpulse(c), Physics3D.b3PogoJoint_GetImpulse(s))
        check("GetCurrentSpeed", CBox3D.b3PogoJoint_GetCurrentSpeed(c), Physics3D.b3PogoJoint_GetCurrentSpeed(s))
    }
    return differences.first
}
