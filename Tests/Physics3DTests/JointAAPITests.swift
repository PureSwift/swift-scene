//
//  JointAAPITests.swift
//  Physics3DTests
//
//  The public API of the revolute, prismatic, weld, parallel and motion lock
//  joints against Box3D's: the same seeded world built through both
//  libraries' APIs (Oracle+JointA.swift), then a seeded run of every setter
//  of these types on random joints, with body moves between, and after each
//  call every getter of every joint compared, the type's and the generic
//  ones. No world is stepped: Box3D's steps go through joint.c's dispatch
//  (see JointATests+Integration.swift).
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

extension WorldSuites {

    @Suite struct JointAAPITests {

        init() {
            C.syncWorldGenerations()
        }

        @Test(arguments: 0 ..< UInt64(24))
        func settersAndGettersAreBox3Ds(seed: UInt64) {
            var r = Random(seed: 54_000 &+ seed)
            let scene = JointAScene(&r, both: true)
            defer { scene.destroy() }

            if let d = jointACompareAll(scene) {
                Issue.record("seed \(seed), created: \(d)")
                return
            }
            for step in 0 ..< r.int(40 ... 160) {
                let what = jointARandomCall(scene, &r)
                if let d = jointACompareAll(scene) {
                    Issue.record("seed \(seed), step \(step), \(what): \(d)")
                    return
                }
            }
        }
    }
}

/// Every joint's getters, in both worlds: the first difference.
func jointACompareAll(_ scene: JointAScene) -> String? {
    for (cj, sj, kind) in scene.joints {
        if let d = diffJointGetters(cj, sj!, sameWorlds: false) {
            return "joint \(sj!.index1 - 1): \(d)"
        }
        if let d = jointAGetters(cj, sj!, kind) {
            return "\(jointKindNames[kind]) joint \(sj!.index1 - 1): \(d)"
        }
    }
    return nil
}

/// A random setter of these types, or a body move, called in both worlds.
/// Returns what it did.
func jointARandomCall(_ scene: JointAScene, _ r: inout Random) -> String {
    if r.int(0 ... 5) == 0 {
        let (cb, sb) = scene.bodies[r.int(0 ... scene.bodies.count - 1)]
        let v = r.vec3(-3 ... 3)
        let w = r.vec3(-3 ... 3)
        switch r.int(0 ... 2) {
        case 0:
            CBox3D.b3Body_SetLinearVelocity(cb, reinterpret(v))
            Physics3D.b3Body_SetLinearVelocity(sb!, v)
            return "set linear velocity of body \(sb!.index1 - 1)"
        case 1:
            CBox3D.b3Body_SetAngularVelocity(cb, reinterpret(w))
            Physics3D.b3Body_SetAngularVelocity(sb!, w)
            return "set angular velocity of body \(sb!.index1 - 1)"
        default:
            let p = r.vec3(-5 ... 5)
            let q = r.quat()
            CBox3D.b3Body_SetTransform(cb, reinterpret(p), reinterpret(q))
            Physics3D.b3Body_SetTransform(sb!, p, q)
            return "set transform of body \(sb!.index1 - 1)"
        }
    }

    let (cj, sj, kind) = scene.joints[r.int(0 ... scene.joints.count - 1)]
    let s = sj!
    let index = s.index1 - 1
    let flag = r.bool()
    let x = r.float(0 ... 50)
    let y = r.float(-3 ... 3)
    switch kind {
    case 2:
        switch r.int(0 ... 1) {
        case 0:
            let axis = Int32(r.int(0 ... 2))
            CBox3D.b3MotionLockJoint_EnableLinearLock(cj, axis, flag)
            Physics3D.b3MotionLockJoint_EnableLinearLock(s, axis, flag)
            return "motion lock \(index) linear lock \(axis) \(flag)"
        default:
            CBox3D.b3MotionLockJoint_EnableAngularLock(cj, flag)
            Physics3D.b3MotionLockJoint_EnableAngularLock(s, flag)
            return "motion lock \(index) angular lock \(flag)"
        }
    case 5:
        switch r.int(0 ... 2) {
        case 0:
            CBox3D.b3ParallelJoint_SetSpringHertz(cj, x)
            Physics3D.b3ParallelJoint_SetSpringHertz(s, x)
        case 1:
            CBox3D.b3ParallelJoint_SetSpringDampingRatio(cj, x)
            Physics3D.b3ParallelJoint_SetSpringDampingRatio(s, x)
        default:
            CBox3D.b3ParallelJoint_SetMaxTorque(cj, x)
            Physics3D.b3ParallelJoint_SetMaxTorque(s, x)
        }
        return "parallel \(index) setter, \(x)"
    case 7:
        switch r.int(0 ... 8) {
        case 0:
            CBox3D.b3PrismaticJoint_EnableSpring(cj, flag)
            Physics3D.b3PrismaticJoint_EnableSpring(s, flag)
        case 1:
            CBox3D.b3PrismaticJoint_SetSpringHertz(cj, x)
            Physics3D.b3PrismaticJoint_SetSpringHertz(s, x)
        case 2:
            CBox3D.b3PrismaticJoint_SetSpringDampingRatio(cj, x)
            Physics3D.b3PrismaticJoint_SetSpringDampingRatio(s, x)
        case 3:
            CBox3D.b3PrismaticJoint_SetTargetTranslation(cj, y)
            Physics3D.b3PrismaticJoint_SetTargetTranslation(s, y)
        case 4:
            CBox3D.b3PrismaticJoint_EnableLimit(cj, flag)
            Physics3D.b3PrismaticJoint_EnableLimit(s, flag)
        case 5:
            let z = r.float(-3 ... 3)
            CBox3D.b3PrismaticJoint_SetLimits(cj, y, z)
            Physics3D.b3PrismaticJoint_SetLimits(s, y, z)
        case 6:
            CBox3D.b3PrismaticJoint_EnableMotor(cj, flag)
            Physics3D.b3PrismaticJoint_EnableMotor(s, flag)
        case 7:
            CBox3D.b3PrismaticJoint_SetMotorSpeed(cj, y)
            Physics3D.b3PrismaticJoint_SetMotorSpeed(s, y)
        default:
            CBox3D.b3PrismaticJoint_SetMaxMotorForce(cj, x)
            Physics3D.b3PrismaticJoint_SetMaxMotorForce(s, x)
        }
        return "prismatic \(index) setter, \(flag) \(x) \(y)"
    case 8:
        switch r.int(0 ... 8) {
        case 0:
            CBox3D.b3RevoluteJoint_EnableSpring(cj, flag)
            Physics3D.b3RevoluteJoint_EnableSpring(s, flag)
        case 1:
            CBox3D.b3RevoluteJoint_SetSpringHertz(cj, x)
            Physics3D.b3RevoluteJoint_SetSpringHertz(s, x)
        case 2:
            CBox3D.b3RevoluteJoint_SetSpringDampingRatio(cj, x)
            Physics3D.b3RevoluteJoint_SetSpringDampingRatio(s, x)
        case 3:
            CBox3D.b3RevoluteJoint_SetTargetAngle(cj, y)
            Physics3D.b3RevoluteJoint_SetTargetAngle(s, y)
        case 4:
            CBox3D.b3RevoluteJoint_EnableLimit(cj, flag)
            Physics3D.b3RevoluteJoint_EnableLimit(s, flag)
        case 5:
            let z = r.float(-4 ... 4)
            CBox3D.b3RevoluteJoint_SetLimits(cj, y, z)
            Physics3D.b3RevoluteJoint_SetLimits(s, y, z)
        case 6:
            CBox3D.b3RevoluteJoint_EnableMotor(cj, flag)
            Physics3D.b3RevoluteJoint_EnableMotor(s, flag)
        case 7:
            CBox3D.b3RevoluteJoint_SetMotorSpeed(cj, y)
            Physics3D.b3RevoluteJoint_SetMotorSpeed(s, y)
        default:
            CBox3D.b3RevoluteJoint_SetMaxMotorTorque(cj, x)
            Physics3D.b3RevoluteJoint_SetMaxMotorTorque(s, x)
        }
        return "revolute \(index) setter, \(flag) \(x) \(y)"
    default:
        switch r.int(0 ... 3) {
        case 0:
            CBox3D.b3WeldJoint_SetLinearHertz(cj, x)
            Physics3D.b3WeldJoint_SetLinearHertz(s, x)
        case 1:
            CBox3D.b3WeldJoint_SetLinearDampingRatio(cj, x)
            Physics3D.b3WeldJoint_SetLinearDampingRatio(s, x)
        case 2:
            CBox3D.b3WeldJoint_SetAngularHertz(cj, x)
            Physics3D.b3WeldJoint_SetAngularHertz(s, x)
        default:
            CBox3D.b3WeldJoint_SetAngularDampingRatio(cj, x)
            Physics3D.b3WeldJoint_SetAngularDampingRatio(s, x)
        }
        return "weld \(index) setter, \(x)"
    }
}

/// The getters of a joint of these types: the first that differs, or nil.
func jointAGetters(_ c: CBox3D.b3JointId, _ s: Physics3D.b3JointId, _ kind: Int) -> String? {
    var floats: [(String, Float, Float)] = []
    var flags: [(String, Bool, Bool)] = []
    switch kind {
    case 2:
        for axis in Int32(0) ..< 3 {
            flags.append(("linear lock \(axis)", CBox3D.b3MotionLockJoint_IsLinearLockEnabled(c, axis), Physics3D.b3MotionLockJoint_IsLinearLockEnabled(s, axis)))
        }
        flags.append(("angular lock", CBox3D.b3MotionLockJoint_IsAngularLockEnabled(c), Physics3D.b3MotionLockJoint_IsAngularLockEnabled(s)))
    case 5:
        floats.append(("hertz", CBox3D.b3ParallelJoint_GetSpringHertz(c), Physics3D.b3ParallelJoint_GetSpringHertz(s)))
        floats.append(("dampingRatio", CBox3D.b3ParallelJoint_GetSpringDampingRatio(c), Physics3D.b3ParallelJoint_GetSpringDampingRatio(s)))
        floats.append(("maxTorque", CBox3D.b3ParallelJoint_GetMaxTorque(c), Physics3D.b3ParallelJoint_GetMaxTorque(s)))
    case 7:
        flags.append(("spring", CBox3D.b3PrismaticJoint_IsSpringEnabled(c), Physics3D.b3PrismaticJoint_IsSpringEnabled(s)))
        flags.append(("limit", CBox3D.b3PrismaticJoint_IsLimitEnabled(c), Physics3D.b3PrismaticJoint_IsLimitEnabled(s)))
        flags.append(("motor", CBox3D.b3PrismaticJoint_IsMotorEnabled(c), Physics3D.b3PrismaticJoint_IsMotorEnabled(s)))
        floats.append(("hertz", CBox3D.b3PrismaticJoint_GetSpringHertz(c), Physics3D.b3PrismaticJoint_GetSpringHertz(s)))
        floats.append(("dampingRatio", CBox3D.b3PrismaticJoint_GetSpringDampingRatio(c), Physics3D.b3PrismaticJoint_GetSpringDampingRatio(s)))
        floats.append(("targetTranslation", CBox3D.b3PrismaticJoint_GetTargetTranslation(c), Physics3D.b3PrismaticJoint_GetTargetTranslation(s)))
        floats.append(("lower", CBox3D.b3PrismaticJoint_GetLowerLimit(c), Physics3D.b3PrismaticJoint_GetLowerLimit(s)))
        floats.append(("upper", CBox3D.b3PrismaticJoint_GetUpperLimit(c), Physics3D.b3PrismaticJoint_GetUpperLimit(s)))
        floats.append(("motorSpeed", CBox3D.b3PrismaticJoint_GetMotorSpeed(c), Physics3D.b3PrismaticJoint_GetMotorSpeed(s)))
        floats.append(("maxMotorForce", CBox3D.b3PrismaticJoint_GetMaxMotorForce(c), Physics3D.b3PrismaticJoint_GetMaxMotorForce(s)))
        floats.append(("motorForce", CBox3D.b3PrismaticJoint_GetMotorForce(c), Physics3D.b3PrismaticJoint_GetMotorForce(s)))
        floats.append(("translation", CBox3D.b3PrismaticJoint_GetTranslation(c), Physics3D.b3PrismaticJoint_GetTranslation(s)))
        floats.append(("speed", CBox3D.b3PrismaticJoint_GetSpeed(c), Physics3D.b3PrismaticJoint_GetSpeed(s)))
    case 8:
        flags.append(("spring", CBox3D.b3RevoluteJoint_IsSpringEnabled(c), Physics3D.b3RevoluteJoint_IsSpringEnabled(s)))
        flags.append(("limit", CBox3D.b3RevoluteJoint_IsLimitEnabled(c), Physics3D.b3RevoluteJoint_IsLimitEnabled(s)))
        flags.append(("motor", CBox3D.b3RevoluteJoint_IsMotorEnabled(c), Physics3D.b3RevoluteJoint_IsMotorEnabled(s)))
        floats.append(("hertz", CBox3D.b3RevoluteJoint_GetSpringHertz(c), Physics3D.b3RevoluteJoint_GetSpringHertz(s)))
        floats.append(("dampingRatio", CBox3D.b3RevoluteJoint_GetSpringDampingRatio(c), Physics3D.b3RevoluteJoint_GetSpringDampingRatio(s)))
        floats.append(("targetAngle", CBox3D.b3RevoluteJoint_GetTargetAngle(c), Physics3D.b3RevoluteJoint_GetTargetAngle(s)))
        floats.append(("lower", CBox3D.b3RevoluteJoint_GetLowerLimit(c), Physics3D.b3RevoluteJoint_GetLowerLimit(s)))
        floats.append(("upper", CBox3D.b3RevoluteJoint_GetUpperLimit(c), Physics3D.b3RevoluteJoint_GetUpperLimit(s)))
        floats.append(("motorSpeed", CBox3D.b3RevoluteJoint_GetMotorSpeed(c), Physics3D.b3RevoluteJoint_GetMotorSpeed(s)))
        floats.append(("maxMotorTorque", CBox3D.b3RevoluteJoint_GetMaxMotorTorque(c), Physics3D.b3RevoluteJoint_GetMaxMotorTorque(s)))
        floats.append(("motorTorque", CBox3D.b3RevoluteJoint_GetMotorTorque(c), Physics3D.b3RevoluteJoint_GetMotorTorque(s)))
        floats.append(("angle", CBox3D.b3RevoluteJoint_GetAngle(c), Physics3D.b3RevoluteJoint_GetAngle(s)))
    default:
        floats.append(("linearHertz", CBox3D.b3WeldJoint_GetLinearHertz(c), Physics3D.b3WeldJoint_GetLinearHertz(s)))
        floats.append(("linearDampingRatio", CBox3D.b3WeldJoint_GetLinearDampingRatio(c), Physics3D.b3WeldJoint_GetLinearDampingRatio(s)))
        floats.append(("angularHertz", CBox3D.b3WeldJoint_GetAngularHertz(c), Physics3D.b3WeldJoint_GetAngularHertz(s)))
        floats.append(("angularDampingRatio", CBox3D.b3WeldJoint_GetAngularDampingRatio(c), Physics3D.b3WeldJoint_GetAngularDampingRatio(s)))
    }
    for (name, a, b) in flags where a != b {
        return "\(name) \(a) vs \(b)"
    }
    for (name, a, b) in floats where !same(a, b) {
        return "\(name) \(a) vs \(b)"
    }
    return nil
}
