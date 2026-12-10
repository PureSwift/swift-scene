//
//  Oracle+Joints.swift
//  Physics3DTests
//
//  Seeded joint definitions of every type, created in a Box3D world and a
//  Physics3D world alike: the definition is built in Physics3D's type and
//  passed to Box3D reinterpreted as C's (the layouts are the same). Every
//  value is one Box3D's input checks accept.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D

/// Names of the joint kinds `createSeededJoint` takes, by index.
let jointKindNames = [
    "distance", "filter", "motionLock", "motor", "mover", "parallel", "pogo", "prismatic", "revolute", "spherical", "tire", "weld", "wheel",
]

/// A definition as C's type of the same layout. Unlike `reinterpret` this
/// allows Swift's size to fall short of C's by tail padding: some Physics3D
/// definitions (b3WheelJointDef) end before their stride, where C's sizeof
/// counts the padding. The padding bytes are zero.
func reinterpretDef<A, B>(_ value: A, as _: B.Type) -> B {
    precondition(MemoryLayout<A>.stride == MemoryLayout<B>.stride, "\(A.self) and \(B.self) differ in stride")
    precondition(MemoryLayout<A>.alignment == MemoryLayout<B>.alignment, "\(A.self) and \(B.self) differ in alignment")
    return withUnsafeTemporaryAllocation(byteCount: MemoryLayout<B>.stride, alignment: MemoryLayout<B>.alignment) { raw in
        raw.initializeMemory(as: UInt8.self, repeating: 0)
        withUnsafeBytes(of: value) { raw.copyMemory(from: $0) }
        return raw.load(as: B.self)
    }
}

extension Random {

    /// A joint definition base between two bodies, seeded.
    mutating func jointDefBase(_ base: Physics3D.b3JointDef, _ bodyIdA: Physics3D.b3BodyId, _ bodyIdB: Physics3D.b3BodyId, collideConnected: Bool) -> Physics3D.b3JointDef {
        var def = base
        def.bodyIdA = bodyIdA
        def.bodyIdB = bodyIdB
        def.localFrameA = transform(-3 ... 3)
        def.localFrameB = transform(-3 ... 3)
        def.userData = UnsafeMutableRawPointer(bitPattern: UInt(next() % 0xFFFF_FFFF) + 1)
        if bool() {
            def.forceThreshold = float(0 ... 1000)
        }
        if bool() {
            def.torqueThreshold = float(0 ... 1000)
        }
        def.constraintHertz = float(0 ... 120)
        def.constraintDampingRatio = float(0 ... 20)
        def.drawScale = float(0.1 ... 3)
        def.collideConnected = collideConnected
        return def
    }
}

/// Creates a seeded joint of type `kind` (a `jointKindNames` index) between
/// two bodies, in Box3D's world `cWorld` and in Physics3D's `sWorld`, with the
/// same definition. Returns both ids.
func createSeededJoint(
    _ kind: Int, _ random: inout Random, _ cWorld: CBox3D.b3WorldId, _ sWorld: Physics3D.b3WorldId,
    _ bodyIdA: Physics3D.b3BodyId, _ bodyIdB: Physics3D.b3BodyId, collideConnected: Bool
) -> (CBox3D.b3JointId, Physics3D.b3JointId) {
    func base(_ b: Physics3D.b3JointDef) -> Physics3D.b3JointDef {
        random.jointDefBase(b, bodyIdA, bodyIdB, collideConnected: collideConnected)
    }

    switch kind {
    case 0:
        var def = Physics3D.b3DefaultDistanceJointDef()
        def.base = base(def.base)
        def.length = random.float(0.001 ... 6)
        def.enableSpring = random.bool()
        def.lowerSpringForce = random.float(-100 ... 0)
        def.upperSpringForce = random.float(0 ... 100)
        def.hertz = random.float(0 ... 30)
        def.dampingRatio = random.float(0 ... 5)
        def.enableLimit = random.bool()
        def.minLength = random.float(0 ... 3)
        def.maxLength = random.float(0 ... 6)
        def.enableMotor = random.bool()
        def.maxMotorForce = random.float(0 ... 500)
        def.motorSpeed = random.float(-10 ... 10)
        var c = reinterpretDef(def, as: CBox3D.b3DistanceJointDef.self)
        return (CBox3D.b3CreateDistanceJoint(cWorld, &c), Physics3D.b3CreateDistanceJoint(sWorld, def))
    case 1:
        var def = Physics3D.b3DefaultFilterJointDef()
        def.base = base(def.base)
        var c = reinterpretDef(def, as: CBox3D.b3FilterJointDef.self)
        return (CBox3D.b3CreateFilterJoint(cWorld, &c), Physics3D.b3CreateFilterJoint(sWorld, def))
    case 2:
        var def = Physics3D.b3DefaultMotionLockJointDef()
        def.base = base(def.base)
        def.lockLinearX = random.bool()
        def.lockLinearY = random.bool()
        def.lockLinearZ = random.bool()
        def.lockAngularXY = random.bool()
        var c = reinterpretDef(def, as: CBox3D.b3MotionLockJointDef.self)
        return (CBox3D.b3CreateMotionLockJoint(cWorld, &c), Physics3D.b3CreateMotionLockJoint(sWorld, def))
    case 3:
        var def = Physics3D.b3DefaultMotorJointDef()
        def.base = base(def.base)
        def.linearVelocity = random.vec3(-5 ... 5)
        def.maxVelocityForce = random.float(0 ... 500)
        def.angularVelocity = random.vec3(-5 ... 5)
        def.maxVelocityTorque = random.float(0 ... 500)
        def.linearHertz = random.float(0 ... 30)
        def.linearDampingRatio = random.float(0 ... 5)
        def.maxSpringForce = random.float(0 ... 500)
        def.angularHertz = random.float(0 ... 30)
        def.angularDampingRatio = random.float(0 ... 5)
        def.maxSpringTorque = random.float(0 ... 500)
        var c = reinterpretDef(def, as: CBox3D.b3MotorJointDef.self)
        return (CBox3D.b3CreateMotorJoint(cWorld, &c), Physics3D.b3CreateMotorJoint(sWorld, def))
    case 4:
        var def = Physics3D.b3DefaultMoverJointDef()
        def.base = base(def.base)
        def.linearVelocity = random.vec3(-5 ... 5)
        def.maxForce = random.float(0 ... 500)
        var c = reinterpretDef(def, as: CBox3D.b3MoverJointDef.self)
        return (CBox3D.b3CreateMoverJoint(cWorld, &c), Physics3D.b3CreateMoverJoint(sWorld, def))
    case 5:
        var def = Physics3D.b3DefaultParallelJointDef()
        def.base = base(def.base)
        def.hertz = random.float(0 ... 30)
        def.dampingRatio = random.float(0 ... 5)
        def.maxTorque = random.float(0 ... 500)
        var c = reinterpretDef(def, as: CBox3D.b3ParallelJointDef.self)
        return (CBox3D.b3CreateParallelJoint(cWorld, &c), Physics3D.b3CreateParallelJoint(sWorld, def))
    case 6:
        var def = Physics3D.b3DefaultPogoJointDef()
        def.base = base(def.base)
        def.normal = random.unitVec3()
        def.hertz = random.float(0 ... 30)
        def.dampingRatio = random.float(0 ... 5)
        def.restLength = random.float(0 ... 3)
        def.maxTensionForce = random.float(0 ... 500)
        def.maxCompressionForce = random.float(0 ... 500)
        def.impulse = random.float(-10 ... 10)
        def.velocity = random.float(-10 ... 10)
        var c = reinterpretDef(def, as: CBox3D.b3PogoJointDef.self)
        return (CBox3D.b3CreatePogoJoint(cWorld, &c), Physics3D.b3CreatePogoJoint(sWorld, def))
    case 7:
        var def = Physics3D.b3DefaultPrismaticJointDef()
        def.base = base(def.base)
        def.enableSpring = random.bool()
        def.hertz = random.float(0 ... 30)
        def.dampingRatio = random.float(0 ... 5)
        def.targetTranslation = random.float(-2 ... 2)
        def.enableLimit = random.bool()
        def.lowerTranslation = random.float(-3 ... 0)
        def.upperTranslation = random.float(0 ... 3)
        def.enableMotor = random.bool()
        def.maxMotorForce = random.float(0 ... 500)
        def.motorSpeed = random.float(-10 ... 10)
        var c = reinterpretDef(def, as: CBox3D.b3PrismaticJointDef.self)
        return (CBox3D.b3CreatePrismaticJoint(cWorld, &c), Physics3D.b3CreatePrismaticJoint(sWorld, def))
    case 8:
        var def = Physics3D.b3DefaultRevoluteJointDef()
        def.base = base(def.base)
        def.targetAngle = random.float(-3 ... 3)
        def.enableSpring = random.bool()
        def.hertz = random.float(0 ... 30)
        def.dampingRatio = random.float(0 ... 5)
        def.enableLimit = random.bool()
        def.lowerAngle = random.float(-3 ... 0)
        def.upperAngle = random.float(0 ... 3)
        def.enableMotor = random.bool()
        def.maxMotorTorque = random.float(0 ... 500)
        def.motorSpeed = random.float(-10 ... 10)
        var c = reinterpretDef(def, as: CBox3D.b3RevoluteJointDef.self)
        return (CBox3D.b3CreateRevoluteJoint(cWorld, &c), Physics3D.b3CreateRevoluteJoint(sWorld, def))
    case 9:
        var def = Physics3D.b3DefaultSphericalJointDef()
        def.base = base(def.base)
        def.enableSpring = random.bool()
        def.hertz = random.float(0 ... 30)
        def.dampingRatio = random.float(0 ... 5)
        def.targetRotation = random.quat()
        def.enableConeLimit = random.bool()
        def.coneAngle = random.float(0 ... 3)
        def.enableTwistLimit = random.bool()
        def.lowerTwistAngle = random.float(-3 ... 0)
        def.upperTwistAngle = random.float(0 ... 3)
        def.enableMotor = random.bool()
        def.maxMotorTorque = random.float(0 ... 500)
        def.motorVelocity = random.vec3(-5 ... 5)
        var c = reinterpretDef(def, as: CBox3D.b3SphericalJointDef.self)
        return (CBox3D.b3CreateSphericalJoint(cWorld, &c), Physics3D.b3CreateSphericalJoint(sWorld, def))
    case 10:
        var def = Physics3D.b3DefaultTireJointDef()
        def.base = base(def.base)
        def.normal = random.unitVec3()
        def.radius = random.float(0 ... 2)
        def.halfWidth = random.float(0 ... 1) * def.radius
        def.maxSuspensionLength = random.float(0 ... 1)
        def.restLength = random.float(0 ... 1)
        def.suspensionHertz = random.float(0 ... 30)
        def.suspensionDampingRatio = random.float(0 ... 5)
        def.bumpDampingRatio = random.float(0 ... 5)
        def.maxSuspensionForce = random.float(0 ... 500)
        def.bumpStopHertz = random.float(0 ... 30)
        def.bumpStopDampingRatio = random.float(0 ... 5)
        def.lateralFriction = random.float(0 ... 2)
        def.rollingFriction = random.float(0 ... 2)
        def.rollingResistance = random.float(0 ... 2)
        def.brakeForce = random.float(0 ... 500)
        def.tireForceHeight = random.float(-1 ... 1)
        def.suspensionImpulse = random.float(-5 ... 5)
        def.stopImpulse = random.float(-5 ... 5)
        def.lateralImpulse = random.float(-5 ... 5)
        def.rollingImpulse = random.float(-5 ... 5)
        var c = reinterpretDef(def, as: CBox3D.b3TireJointDef.self)
        return (CBox3D.b3CreateTireJoint(cWorld, &c), Physics3D.b3CreateTireJoint(sWorld, def))
    case 11:
        var def = Physics3D.b3DefaultWeldJointDef()
        def.base = base(def.base)
        def.linearHertz = random.float(0 ... 30)
        def.angularHertz = random.float(0 ... 30)
        def.linearDampingRatio = random.float(0 ... 5)
        def.angularDampingRatio = random.float(0 ... 5)
        var c = reinterpretDef(def, as: CBox3D.b3WeldJointDef.self)
        return (CBox3D.b3CreateWeldJoint(cWorld, &c), Physics3D.b3CreateWeldJoint(sWorld, def))
    default:
        var def = Physics3D.b3DefaultWheelJointDef()
        def.base = base(def.base)
        def.enableSuspensionSpring = random.bool()
        def.suspensionHertz = random.float(0 ... 30)
        def.suspensionDampingRatio = random.float(0 ... 5)
        def.enableSuspensionLimit = random.bool()
        def.lowerSuspensionLimit = random.float(-1 ... 0)
        def.upperSuspensionLimit = random.float(0 ... 1)
        def.enableSpinMotor = random.bool()
        def.maxSpinTorque = random.float(0 ... 500)
        def.spinSpeed = random.float(-10 ... 10)
        def.enableSteering = random.bool()
        def.steeringHertz = random.float(0 ... 30)
        def.steeringDampingRatio = random.float(0 ... 5)
        def.targetSteeringAngle = random.float(-1 ... 1)
        def.maxSteeringTorque = random.float(0 ... 500)
        def.enableSteeringLimit = random.bool()
        def.lowerSteeringLimit = random.float(-1 ... 0)
        def.upperSteeringLimit = random.float(0 ... 1)
        var c = reinterpretDef(def, as: CBox3D.b3WheelJointDef.self)
        return (CBox3D.b3CreateWheelJoint(cWorld, &c), Physics3D.b3CreateWheelJoint(sWorld, def))
    }
}

/// Whether two ids name the same slot and generation; with `worlds`, in
/// worlds of the same id too.
func sameId<A, B>(_ a: A, _ b: B, worlds: Bool) -> Bool {
    let x = bytes(a)
    let y = bytes(b)
    if worlds {
        return x == y
    }
    // b3BodyId and b3JointId: index1 (4 bytes), world0 (2), generation (2).
    return x.count == 8 && y.count == 8 && x[0 ..< 4] == y[0 ..< 4] && x[6 ..< 8] == y[6 ..< 8]
}

/// The generic joint getters of Box3D and Physics3D on the same joint: the
/// first that differs, or nil. With `sameWorlds` false the worlds' ids may
/// differ (the two libraries number their worlds apart) and only the joint
/// and body slots and generations are compared.
func diffJointGetters(_ c: CBox3D.b3JointId, _ s: Physics3D.b3JointId, sameWorlds: Bool = true) -> String? {
    if !sameId(c, s, worlds: sameWorlds) {
        return "ids \(c) vs \(s)"
    }
    if CBox3D.b3Joint_GetType(c).rawValue != UInt32(Physics3D.b3Joint_GetType(s).rawValue) {
        return "type"
    }
    if !sameId(CBox3D.b3Joint_GetBodyA(c), Physics3D.b3Joint_GetBodyA(s), worlds: sameWorlds) {
        return "bodyA"
    }
    if !sameId(CBox3D.b3Joint_GetBodyB(c), Physics3D.b3Joint_GetBodyB(s), worlds: sameWorlds) {
        return "bodyB"
    }
    if sameWorlds && bytes(CBox3D.b3Joint_GetWorld(c)) != bytes(Physics3D.b3Joint_GetWorld(s)) {
        return "world"
    }
    if bytes(CBox3D.b3Joint_GetLocalFrameA(c)) != bytes(Physics3D.b3Joint_GetLocalFrameA(s)) {
        return "localFrameA"
    }
    if bytes(CBox3D.b3Joint_GetLocalFrameB(c)) != bytes(Physics3D.b3Joint_GetLocalFrameB(s)) {
        return "localFrameB"
    }
    if CBox3D.b3Joint_GetCollideConnected(c) != Physics3D.b3Joint_GetCollideConnected(s) {
        return "collideConnected"
    }
    if CBox3D.b3Joint_GetUserData(c) != Physics3D.b3Joint_GetUserData(s) {
        return "userData"
    }
    if CBox3D.b3Joint_IsAwake(c) != Physics3D.b3Joint_IsAwake(s) {
        return "isAwake"
    }
    var ch: Float = 0, cd: Float = 0, sh: Float = 0, sd: Float = 0
    CBox3D.b3Joint_GetConstraintTuning(c, &ch, &cd)
    Physics3D.b3Joint_GetConstraintTuning(s, &sh, &sd)
    if !same(ch, sh) || !same(cd, sd) {
        return "constraintTuning"
    }
    if !same(CBox3D.b3Joint_GetForceThreshold(c), Physics3D.b3Joint_GetForceThreshold(s)) {
        return "forceThreshold"
    }
    if !same(CBox3D.b3Joint_GetTorqueThreshold(c), Physics3D.b3Joint_GetTorqueThreshold(s)) {
        return "torqueThreshold"
    }
    if !same(CBox3D.b3Joint_GetLinearSeparation(c), Physics3D.b3Joint_GetLinearSeparation(s)) {
        return "linearSeparation \(CBox3D.b3Joint_GetLinearSeparation(c)) vs \(Physics3D.b3Joint_GetLinearSeparation(s))"
    }
    // Box3D's angular separation of a wheel joint is a todo that asserts.
    if Physics3D.b3Joint_GetType(s) != Physics3D.b3_wheelJoint
        && !same(CBox3D.b3Joint_GetAngularSeparation(c), Physics3D.b3Joint_GetAngularSeparation(s))
    {
        return "angularSeparation \(CBox3D.b3Joint_GetAngularSeparation(c)) vs \(Physics3D.b3Joint_GetAngularSeparation(s))"
    }
    return nil
}
