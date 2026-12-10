//
//  JointTypes.swift
//  Physics3D
//
//  The types of Box3D's joint.h, laid out as C lays them out, its static
//  inline function (`b3SolvePointConstraint`), and joint.c's `b3JointPair`.
//  The functions of joint.c and the per-type joint files come with them.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  `b3JointSim`'s anonymous union is `b3JointUnion`: bytes the size and
//  alignment of C's union (the tire joint, 276 bytes, aligned to 4), read
//  and written through typed properties. Writing one member leaves the rest
//  of the bytes as they were, as in C. Reach a member in place, as C's
//  `b3DistanceJoint* joint = &base->distanceJoint`, with the pointer
//  accessors: `let joint = base.distanceJoint` for a
//  `base: UnsafeMutablePointer<b3JointSim>`.
//

/// A joint edge is used to connect bodies and joints together
/// in a joint graph where each body is a node and each joint
/// is an edge. A joint edge belongs to a doubly linked list
/// maintained in each attached body. Each joint has two joint
/// nodes, one for each attached body.
struct b3JointEdge {
    var bodyId: Int32 = 0
    var prevKey: Int32 = 0
    var nextKey: Int32 = 0
}

/// Map from b3JointId to b3Joint in the solver sets
struct b3Joint {
    var userData: UnsafeMutableRawPointer? = nil

    /// index of simulation set stored in b3World
    /// B3_NULL_INDEX when slot is free
    var setIndex: Int32 = 0

    /// index into the constraint graph color array, may be B3_NULL_INDEX for sleeping/disabled joints
    /// B3_NULL_INDEX when slot is free
    var colorIndex: Int32 = 0

    /// joint index within set or graph color
    /// B3_NULL_INDEX when slot is free
    var localIndex: Int32 = 0

    var edges = FixedArray2(repeating: b3JointEdge())

    var jointId: Int32 = 0
    var islandId: Int32 = 0

    /// Index into the island's joints array for O(1) swap-removal.
    /// B3_NULL_INDEX when not in an island.
    var islandIndex: Int32 = 0

    var drawScale: Float = 0

    var type = b3JointType(rawValue: 0)

    /// This is monotonically advanced when a body is allocated in this slot
    /// Used to check for invalid b3JointId
    var generation: UInt16 = 0

    var collideConnected: Bool = false

    /// C's tail padding, so the size is C's.
    private var tailPadding: (UInt8, UInt8, UInt8, UInt8, UInt8) = (0, 0, 0, 0, 0)
}

struct b3DistanceJoint {
    var length: Float = 0
    var hertz: Float = 0
    var dampingRatio: Float = 0
    var lowerSpringForce: Float = 0
    var upperSpringForce: Float = 0
    var minLength: Float = 0
    var maxLength: Float = 0

    var maxMotorForce: Float = 0
    var motorSpeed: Float = 0

    var impulse: Float = 0
    var lowerImpulse: Float = 0
    var upperImpulse: Float = 0
    var motorImpulse: Float = 0

    var indexA: Int32 = 0
    var indexB: Int32 = 0
    var anchorA = b3Vec3()
    var anchorB = b3Vec3()
    var deltaCenter = b3Vec3()
    var distanceSoftness = b3Softness()
    var axialMass: Float = 0

    var enableSpring: Bool = false
    var enableLimit: Bool = false
    var enableMotor: Bool = false
}

struct b3MotorJoint {
    var linearVelocity = b3Vec3()
    var angularVelocity = b3Vec3()
    var maxVelocityForce: Float = 0
    var maxVelocityTorque: Float = 0
    var linearHertz: Float = 0
    var linearDampingRatio: Float = 0
    var maxSpringForce: Float = 0
    var angularHertz: Float = 0
    var angularDampingRatio: Float = 0
    var maxSpringTorque: Float = 0

    var linearVelocityImpulse = b3Vec3()
    var angularVelocityImpulse = b3Vec3()
    var linearSpringImpulse = b3Vec3()
    var angularSpringImpulse = b3Vec3()

    var linearSpring = b3Softness()
    var angularSpring = b3Softness()

    var indexA: Int32 = 0
    var indexB: Int32 = 0
    var frameA = b3Transform()
    var frameB = b3Transform()
    var deltaCenter = b3Vec3()
    var angularMass = b3Matrix3()
}

struct b3MoverJoint {
    var linearVelocity = b3Vec3()
    var maxForce: Float = 0

    var axisX = b3Vec3()
    var axisZ = b3Vec3()
    var impulse = b3Vec2()

    var indexA: Int32 = 0
    var indexB: Int32 = 0
    var linearMass: Float = 0
}

struct b3PogoJoint {
    var normal = b3Vec3()
    var restLength: Float = 0
    var hertz: Float = 0
    var dampingRatio: Float = 0
    var maxTensionForce: Float = 0
    var maxCompressionForce: Float = 0

    var impulse: Float = 0
    var indexA: Int32 = 0
    var indexB: Int32 = 0
    var frameA = b3Transform()
    var frameB = b3Transform()
    var deltaCenter = b3Vec3()
    var linearMass: Float = 0
    var velocity: Float = 0
}

struct b3TireJoint {
    var localNormal = b3Vec3()
    var radius: Float = 0
    var halfWidth: Float = 0
    var maxLength: Float = 0
    var restLength: Float = 0
    var hertz: Float = 0
    var dampingRatio: Float = 0
    var bumpDampingRatio: Float = 0
    var maxSuspensionForce: Float = 0
    var stopHertz: Float = 0
    var stopDampingRatio: Float = 0
    var lateralFriction: Float = 0
    var rollingFriction: Float = 0
    var rollingResistance: Float = 0
    var brakeForce: Float = 0
    var forceHeight: Float = 0

    var suspensionImpulse: Float = 0
    var stopImpulse: Float = 0
    var lateralImpulse: Float = 0
    var rollingImpulse: Float = 0

    var indexA: Int32 = 0
    var indexB: Int32 = 0
    var originA = b3Vec3()
    var mountB = b3Vec3()
    var axis = b3Vec3()
    var deltaCenter = b3Vec3()
    var normal = b3Vec3()
    var lateralAxis = b3Vec3()
    var rollingAxis = b3Vec3()
    var anchorA = b3Vec3()
    var anchorB = b3Vec3()
    var frictionAnchorB = b3Vec3()
    var normalMass: Float = 0
    var lateralMass: Float = 0
    var rollingMass: Float = 0
    var cosine: Float = 0
    var contactRadius: Float = 0
    var springSoftness = b3Softness()
    var bumpSoftness = b3Softness()
    var stopSoftness = b3Softness()
    var saturated: Bool = false
}

struct b3MotionLockJoint {
    var frameA = b3Transform()
    var frameB = b3Transform()
    var separation = b3Vec3()

    var linearImpulse = b3Vec3()
    var angularImpulse = b3Vec2()
    var perpAxisX = b3Vec3()
    var perpAxisY = b3Vec3()

    var indexA: Int32 = 0
    var indexB: Int32 = 0

    var lockLinear = FixedArray3<Bool>(repeating: false)
    var lockRotationXY: Bool = false

    /// This indicates the linear block solve would have no off-diagonal elements.
    var diagonal: Bool = false
}

struct b3ParallelJoint {
    var hertz: Float = 0
    var dampingRatio: Float = 0
    var maxTorque: Float = 0

    var perpImpulse = b3Vec2()
    var perpAxisX = b3Vec3()
    var perpAxisY = b3Vec3()

    var quatA = b3Quat()
    var quatB = b3Quat()
    var indexA: Int32 = 0
    var indexB: Int32 = 0
    var softness = b3Softness()
}

struct b3PrismaticJoint {
    var perpImpulse = b3Vec2()
    var angularImpulse = b3Vec3()
    var springImpulse: Float = 0
    var motorImpulse: Float = 0
    var lowerImpulse: Float = 0
    var upperImpulse: Float = 0
    var hertz: Float = 0
    var dampingRatio: Float = 0
    var maxMotorForce: Float = 0
    var motorSpeed: Float = 0
    var targetTranslation: Float = 0
    var lowerTranslation: Float = 0
    var upperTranslation: Float = 0

    var indexA: Int32 = 0
    var indexB: Int32 = 0
    var frameA = b3Transform()
    var frameB = b3Transform()
    var jointAxis = b3Vec3()
    var perpAxisY = b3Vec3()
    var perpAxisZ = b3Vec3()
    var deltaCenter = b3Vec3()
    var deltaAngle: Float = 0
    var rotationMass = b3Matrix3()
    var springSoftness = b3Softness()

    var enableSpring: Bool = false
    var enableLimit: Bool = false
    var enableMotor: Bool = false
}

struct b3RevoluteJoint {
    var linearImpulse = b3Vec3()
    var perpImpulse = b3Vec2()
    var springImpulse: Float = 0
    var motorImpulse: Float = 0
    var lowerImpulse: Float = 0
    var upperImpulse: Float = 0
    var hertz: Float = 0
    var dampingRatio: Float = 0
    var maxMotorTorque: Float = 0
    var motorSpeed: Float = 0
    var targetAngle: Float = 0
    var lowerAngle: Float = 0
    var upperAngle: Float = 0

    var indexA: Int32 = 0
    var indexB: Int32 = 0
    var frameA = b3Transform()
    var frameB = b3Transform()
    var rotationAxisZ = b3Vec3()
    var perpAxisX = b3Vec3()
    var perpAxisY = b3Vec3()
    var deltaCenter = b3Vec3()
    var deltaAngle: Float = 0
    var axialMass: Float = 0
    var springSoftness = b3Softness()

    var enableSpring: Bool = false
    var enableMotor: Bool = false
    var enableLimit: Bool = false
}

struct b3SphericalJoint {
    var linearImpulse = b3Vec3()
    var springImpulse = b3Vec3()
    var motorImpulse = b3Vec3()
    var lowerTwistImpulse: Float = 0
    var upperTwistImpulse: Float = 0
    var swingImpulse: Float = 0
    var hertz: Float = 0
    var dampingRatio: Float = 0
    var maxMotorTorque: Float = 0
    var motorVelocity = b3Vec3()
    var lowerTwistAngle: Float = 0
    var upperTwistAngle: Float = 0
    var coneAngle: Float = 0
    var targetRotation = b3Quat()

    var indexA: Int32 = 0
    var indexB: Int32 = 0
    var frameA = b3Transform()
    var frameB = b3Transform()
    var deltaCenter = b3Vec3()
    var swingAxis = b3Vec3()
    var twistJacobian = b3Vec3()

    var rotationMass = b3Matrix3()
    var swingMass: Float = 0
    var twistMass: Float = 0
    var springSoftness = b3Softness()

    var enableSpring: Bool = false
    var enableMotor: Bool = false
    var enableConeLimit: Bool = false
    var enableTwistLimit: Bool = false
}

struct b3WeldJoint {
    var linearHertz: Float = 0
    var linearDampingRatio: Float = 0
    var angularHertz: Float = 0
    var angularDampingRatio: Float = 0

    var linearSpring = b3Softness()
    var angularSpring = b3Softness()
    var linearImpulse = b3Vec3()
    var angularImpulse = b3Vec3()

    var indexA: Int32 = 0
    var indexB: Int32 = 0
    var frameA = b3Transform()
    var frameB = b3Transform()
    var deltaCenter = b3Vec3()

    var angularMass = b3Matrix3()
}

struct b3WheelJoint {
    var linearImpulse = b3Vec2()
    var angularImpulse = b3Vec2()
    var spinImpulse: Float = 0
    var maxSpinTorque: Float = 0
    var spinSpeed: Float = 0
    var suspensionSpringImpulse: Float = 0
    var lowerSuspensionImpulse: Float = 0
    var upperSuspensionImpulse: Float = 0
    var lowerSuspensionLimit: Float = 0
    var upperSuspensionLimit: Float = 0
    var suspensionHertz: Float = 0
    var suspensionDampingRatio: Float = 0
    var steeringSpringImpulse: Float = 0
    var lowerSteeringImpulse: Float = 0
    var upperSteeringImpulse: Float = 0
    var lowerSteeringLimit: Float = 0
    var upperSteeringLimit: Float = 0
    var targetSteeringAngle: Float = 0
    var maxSteeringTorque: Float = 0
    var steeringHertz: Float = 0
    var steeringDampingRatio: Float = 0

    var indexA: Int32 = 0
    var indexB: Int32 = 0
    var frameA = b3Transform()
    var frameB = b3Transform()
    var deltaCenter = b3Vec3()
    var spinMass: Float = 0
    var suspensionMass: Float = 0
    var steeringMass: Float = 0
    var suspensionSoftness = b3Softness()
    var steeringSoftness = b3Softness()

    var enableSpinMotor: Bool = false
    var enableSuspensionSpring: Bool = false
    var enableSuspensionLimit: Bool = false
    var enableSteering: Bool = false
    var enableSteeringLimit: Bool = false
    var enableSteeringMotor: Bool = false
}

/// C's anonymous union of `b3JointSim`: 276 bytes (the tire joint) aligned
/// to 4.
struct b3JointUnion {
    var storage: (FixedArray32<UInt32>, FixedArray32<UInt32>, FixedArray4<UInt32>, UInt32)

    @inline(__always)
    init() {
        storage = (FixedArray32(repeating: 0), FixedArray32(repeating: 0), FixedArray4(repeating: 0), 0)
    }

    @inline(__always)
    func load<T>(_ type: T.Type) -> T {
        withUnsafeBytes(of: storage) { $0.load(as: T.self) }
    }

    @inline(__always)
    mutating func store<T>(_ value: T) {
        withUnsafeMutableBytes(of: &storage) { $0.storeBytes(of: value, as: T.self) }
    }

    var distanceJoint: b3DistanceJoint {
        @inline(__always) get { load(b3DistanceJoint.self) }
        @inline(__always) set { store(newValue) }
    }

    var motorJoint: b3MotorJoint {
        @inline(__always) get { load(b3MotorJoint.self) }
        @inline(__always) set { store(newValue) }
    }

    var moverJoint: b3MoverJoint {
        @inline(__always) get { load(b3MoverJoint.self) }
        @inline(__always) set { store(newValue) }
    }

    var motionLockJoint: b3MotionLockJoint {
        @inline(__always) get { load(b3MotionLockJoint.self) }
        @inline(__always) set { store(newValue) }
    }

    var parallelJoint: b3ParallelJoint {
        @inline(__always) get { load(b3ParallelJoint.self) }
        @inline(__always) set { store(newValue) }
    }

    var pogoJoint: b3PogoJoint {
        @inline(__always) get { load(b3PogoJoint.self) }
        @inline(__always) set { store(newValue) }
    }

    var revoluteJoint: b3RevoluteJoint {
        @inline(__always) get { load(b3RevoluteJoint.self) }
        @inline(__always) set { store(newValue) }
    }

    var sphericalJoint: b3SphericalJoint {
        @inline(__always) get { load(b3SphericalJoint.self) }
        @inline(__always) set { store(newValue) }
    }

    var prismaticJoint: b3PrismaticJoint {
        @inline(__always) get { load(b3PrismaticJoint.self) }
        @inline(__always) set { store(newValue) }
    }

    var tireJoint: b3TireJoint {
        @inline(__always) get { load(b3TireJoint.self) }
        @inline(__always) set { store(newValue) }
    }

    var weldJoint: b3WeldJoint {
        @inline(__always) get { load(b3WeldJoint.self) }
        @inline(__always) set { store(newValue) }
    }

    var wheelJoint: b3WheelJoint {
        @inline(__always) get { load(b3WheelJoint.self) }
        @inline(__always) set { store(newValue) }
    }
}

/// The base joint class. Joints are used to constraint two bodies together in
/// various fashions. Some joints also feature limits and motors.
struct b3JointSim {
    var jointId: Int32 = 0

    var bodyIdA: Int32 = 0
    var bodyIdB: Int32 = 0

    var type = b3JointType(rawValue: 0)

    /// Joint frames local to body origin
    var localFrameA = b3Transform()
    var localFrameB = b3Transform()

    var invMassA: Float = 0, invMassB: Float = 0
    var invIA = b3Matrix3(), invIB = b3Matrix3()

    var constraintHertz: Float = 0
    var constraintDampingRatio: Float = 0

    var constraintSoftness = b3Softness()

    var forceThreshold: Float = 0
    var torqueThreshold: Float = 0

    var fixedRotation: Bool = false

    /// The union of the per-type joints. Its members are properties over it.
    var jointUnion = b3JointUnion()

    var distanceJoint: b3DistanceJoint {
        @inline(__always) get { jointUnion.distanceJoint }
        @inline(__always) set { jointUnion.distanceJoint = newValue }
    }

    var motorJoint: b3MotorJoint {
        @inline(__always) get { jointUnion.motorJoint }
        @inline(__always) set { jointUnion.motorJoint = newValue }
    }

    var moverJoint: b3MoverJoint {
        @inline(__always) get { jointUnion.moverJoint }
        @inline(__always) set { jointUnion.moverJoint = newValue }
    }

    var motionLockJoint: b3MotionLockJoint {
        @inline(__always) get { jointUnion.motionLockJoint }
        @inline(__always) set { jointUnion.motionLockJoint = newValue }
    }

    var parallelJoint: b3ParallelJoint {
        @inline(__always) get { jointUnion.parallelJoint }
        @inline(__always) set { jointUnion.parallelJoint = newValue }
    }

    var pogoJoint: b3PogoJoint {
        @inline(__always) get { jointUnion.pogoJoint }
        @inline(__always) set { jointUnion.pogoJoint = newValue }
    }

    var revoluteJoint: b3RevoluteJoint {
        @inline(__always) get { jointUnion.revoluteJoint }
        @inline(__always) set { jointUnion.revoluteJoint = newValue }
    }

    var sphericalJoint: b3SphericalJoint {
        @inline(__always) get { jointUnion.sphericalJoint }
        @inline(__always) set { jointUnion.sphericalJoint = newValue }
    }

    var prismaticJoint: b3PrismaticJoint {
        @inline(__always) get { jointUnion.prismaticJoint }
        @inline(__always) set { jointUnion.prismaticJoint = newValue }
    }

    var tireJoint: b3TireJoint {
        @inline(__always) get { jointUnion.tireJoint }
        @inline(__always) set { jointUnion.tireJoint = newValue }
    }

    var weldJoint: b3WeldJoint {
        @inline(__always) get { jointUnion.weldJoint }
        @inline(__always) set { jointUnion.weldJoint = newValue }
    }

    var wheelJoint: b3WheelJoint {
        @inline(__always) get { jointUnion.wheelJoint }
        @inline(__always) set { jointUnion.wheelJoint = newValue }
    }
}

extension UnsafeMutablePointer where Pointee == b3JointSim {
    // C's `&base->distanceJoint` and the like: a union member in place.

    @inline(__always)
    var distanceJoint: UnsafeMutablePointer<b3DistanceJoint> {
        UnsafeMutableRawPointer(b3Address(of: &pointee.jointUnion)).assumingMemoryBound(to: b3DistanceJoint.self)
    }

    @inline(__always)
    var motorJoint: UnsafeMutablePointer<b3MotorJoint> {
        UnsafeMutableRawPointer(b3Address(of: &pointee.jointUnion)).assumingMemoryBound(to: b3MotorJoint.self)
    }

    @inline(__always)
    var moverJoint: UnsafeMutablePointer<b3MoverJoint> {
        UnsafeMutableRawPointer(b3Address(of: &pointee.jointUnion)).assumingMemoryBound(to: b3MoverJoint.self)
    }

    @inline(__always)
    var motionLockJoint: UnsafeMutablePointer<b3MotionLockJoint> {
        UnsafeMutableRawPointer(b3Address(of: &pointee.jointUnion)).assumingMemoryBound(to: b3MotionLockJoint.self)
    }

    @inline(__always)
    var parallelJoint: UnsafeMutablePointer<b3ParallelJoint> {
        UnsafeMutableRawPointer(b3Address(of: &pointee.jointUnion)).assumingMemoryBound(to: b3ParallelJoint.self)
    }

    @inline(__always)
    var pogoJoint: UnsafeMutablePointer<b3PogoJoint> {
        UnsafeMutableRawPointer(b3Address(of: &pointee.jointUnion)).assumingMemoryBound(to: b3PogoJoint.self)
    }

    @inline(__always)
    var revoluteJoint: UnsafeMutablePointer<b3RevoluteJoint> {
        UnsafeMutableRawPointer(b3Address(of: &pointee.jointUnion)).assumingMemoryBound(to: b3RevoluteJoint.self)
    }

    @inline(__always)
    var sphericalJoint: UnsafeMutablePointer<b3SphericalJoint> {
        UnsafeMutableRawPointer(b3Address(of: &pointee.jointUnion)).assumingMemoryBound(to: b3SphericalJoint.self)
    }

    @inline(__always)
    var prismaticJoint: UnsafeMutablePointer<b3PrismaticJoint> {
        UnsafeMutableRawPointer(b3Address(of: &pointee.jointUnion)).assumingMemoryBound(to: b3PrismaticJoint.self)
    }

    @inline(__always)
    var tireJoint: UnsafeMutablePointer<b3TireJoint> {
        UnsafeMutableRawPointer(b3Address(of: &pointee.jointUnion)).assumingMemoryBound(to: b3TireJoint.self)
    }

    @inline(__always)
    var weldJoint: UnsafeMutablePointer<b3WeldJoint> {
        UnsafeMutableRawPointer(b3Address(of: &pointee.jointUnion)).assumingMemoryBound(to: b3WeldJoint.self)
    }

    @inline(__always)
    var wheelJoint: UnsafeMutablePointer<b3WheelJoint> {
        UnsafeMutableRawPointer(b3Address(of: &pointee.jointUnion)).assumingMemoryBound(to: b3WheelJoint.self)
    }
}

/// joint.c's pair of a new joint and its sim.
struct b3JointPair {
    var joint: UnsafeMutablePointer<b3Joint>? = nil
    var jointSim: UnsafeMutablePointer<b3JointSim>? = nil
}

// K = [(1/m1 + 1/m2) * eye(2) - skew(r1) * invI1 * skew(r1) - skew(r2) * invI2 * skew(r2)]
@inline(__always)
func b3SolvePointConstraint(
    _ mA: Float, _ mB: Float, _ iA: b3Matrix3, _ iB: b3Matrix3, _ rA: b3Vec3, _ rB: b3Vec3, _ rhs: b3Vec3
) -> b3Vec3 {
    let axy = rA.z * iA.cy.y - rA.y * iA.cz.y
    let axz = rA.z * iA.cy.z - rA.y * iA.cz.z
    let ay = b3Sub(b3MulSV(rA.x, iA.cz), b3MulSV(rA.z, iA.cx))
    let az = b3Sub(b3MulSV(rA.y, iA.cx), b3MulSV(rA.x, iA.cy))

    let bxy = rB.z * iB.cy.y - rB.y * iB.cz.y
    let bxz = rB.z * iB.cy.z - rB.y * iB.cz.z
    let by = b3Sub(b3MulSV(rB.x, iB.cz), b3MulSV(rB.z, iB.cx))
    let bz = b3Sub(b3MulSV(rB.y, iB.cx), b3MulSV(rB.x, iB.cy))

    let m = mA + mB
    let kxx = (axy * rA.z - axz * rA.y) + (bxy * rB.z - bxz * rB.y) + m
    let kyy = (ay.z * rA.x - ay.x * rA.z) + (by.z * rB.x - by.x * rB.z) + m
    let kzz = (az.x * rA.y - az.y * rA.x) + (bz.x * rB.y - bz.y * rB.x) + m
    let kxy = (ay.y * rA.z - ay.z * rA.y) + (by.y * rB.z - by.z * rB.y)
    let kxz = (az.y * rA.z - az.z * rA.y) + (bz.y * rB.z - bz.z * rB.y)
    let kyz = (az.z * rA.x - az.x * rA.z) + (bz.z * rB.x - bz.x * rB.z)

    let cxx = kyy * kzz - kyz * kyz
    let cyy = kxx * kzz - kxz * kxz
    let czz = kxx * kyy - kxy * kxy
    let cxy = kxz * kyz - kxy * kzz
    let cxz = kxy * kyz - kyy * kxz
    let cyz = kxy * kxz - kxx * kyz

    let det = kxx * cxx + kxy * cxy + kxz * cxz
    if b3AbsFloat(det) > 1000.0 * FLT_MIN {
        let invDet: Float = 1.0 / det
        let b = b3Vec3(
            x: invDet * (cxx * rhs.x + cxy * rhs.y + cxz * rhs.z),
            y: invDet * (cxy * rhs.x + cyy * rhs.y + cyz * rhs.z),
            z: invDet * (cxz * rhs.x + cyz * rhs.y + czz * rhs.z)
        )
        return b
    }

    return b3Vec3_zero
}
