//
//  SphericalJoint.swift
//  Physics3D
//
//  Box3D's spherical_joint.c, all of it (lines 1-750): the public
//  `b3SphericalJoint_*` API, the force and torque getters, and the joint's
//  prepare, warm start, solve and draw functions.
//  Recording (`B3_REC`) is left out.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//

/// Enable/disable the spherical joint cone limit
public func b3SphericalJoint_EnableConeLimit(_ jointId: b3JointId, _ enableLimit: Bool) {
    let base = b3GetJointSimCheckType(jointId, b3_sphericalJoint)
    if enableLimit != base.pointee.sphericalJoint.enableConeLimit {
        base.sphericalJoint.pointee.swingImpulse = 0.0
    }
    base.sphericalJoint.pointee.enableConeLimit = enableLimit
}

/// Is the spherical joint cone limit enabled?
public func b3SphericalJoint_IsConeLimitEnabled(_ jointId: b3JointId) -> Bool {
    let base = b3GetJointSimCheckType(jointId, b3_sphericalJoint)
    return base.sphericalJoint.pointee.enableConeLimit
}

/// Get the spherical joint cone limit in radians
public func b3SphericalJoint_GetConeLimit(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_sphericalJoint)
    return base.sphericalJoint.pointee.coneAngle
}

/// Set the spherical joint limits in radians
public func b3SphericalJoint_SetConeLimit(_ jointId: b3JointId, _ angleRadians: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(angleRadians) && 0 <= angleRadians && angleRadians <= 0.5 * B3_PI) else { return }

    let base = b3GetJointSimCheckType(jointId, b3_sphericalJoint)
    base.sphericalJoint.pointee.coneAngle = angleRadians
}

/// Get the spherical joint current cone angle in radians.
public func b3SphericalJoint_GetConeAngle(_ jointId: b3JointId) -> Float {
    let world = b3GetWorld(Int32(jointId.world0))
    let base = b3GetJointSimCheckType(jointId, b3_sphericalJoint)
    let transformA = b3GetBodyTransform(world, base.pointee.bodyIdA)
    let transformB = b3GetBodyTransform(world, base.pointee.bodyIdB)

    let quatA = b3MulQuat(transformA.q, base.pointee.localFrameA.q)
    var quatB = b3MulQuat(transformB.q, base.pointee.localFrameB.q)

    if b3DotQuat(quatA, quatB) < 0.0 {
        // this keeps the swing angle in the range [0, pi]
        quatB = b3NegateQuat(quatB)
    }

    let relQ = b3InvMulQuat(quatA, quatB)

    return b3GetSwingAngle(relQ)
}

/// Enable/disable the spherical joint limit
public func b3SphericalJoint_EnableTwistLimit(_ jointId: b3JointId, _ enableLimit: Bool) {
    let base = b3GetJointSimCheckType(jointId, b3_sphericalJoint)
    if enableLimit != base.pointee.sphericalJoint.enableTwistLimit {
        base.sphericalJoint.pointee.lowerTwistImpulse = 0.0
        base.sphericalJoint.pointee.upperTwistImpulse = 0.0
    }
    base.sphericalJoint.pointee.enableTwistLimit = enableLimit
}

/// Is the spherical joint limit enabled?
public func b3SphericalJoint_IsTwistLimitEnabled(_ jointId: b3JointId) -> Bool {
    let base = b3GetJointSimCheckType(jointId, b3_sphericalJoint)
    return base.sphericalJoint.pointee.enableTwistLimit
}

/// Get the spherical joint lower limit in radians
public func b3SphericalJoint_GetLowerTwistLimit(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_sphericalJoint)
    return base.sphericalJoint.pointee.lowerTwistAngle
}

/// Get the spherical joint upper limit in radians
public func b3SphericalJoint_GetUpperTwistLimit(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_sphericalJoint)
    return base.sphericalJoint.pointee.upperTwistAngle
}

/// Set the spherical joint limits in radians
public func b3SphericalJoint_SetTwistLimits(_ jointId: b3JointId, _ lowerLimitRadians: Float, _ upperLimitRadians: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(lowerLimitRadians)) else { return }
    guard B3_CHECK_INPUT(b3IsValidFloat(upperLimitRadians)) else { return }

    let lowerAngle = b3MinFloat(lowerLimitRadians, upperLimitRadians)
    let upperAngle = b3MaxFloat(lowerLimitRadians, upperLimitRadians)

    let base = b3GetJointSimCheckType(jointId, b3_sphericalJoint)
    base.sphericalJoint.pointee.lowerTwistAngle = b3ClampFloat(lowerAngle, -0.99 * B3_PI, 0.99 * B3_PI)
    base.sphericalJoint.pointee.upperTwistAngle = b3ClampFloat(upperAngle, -0.99 * B3_PI, 0.99 * B3_PI)
}

/// Get the spherical joint current twist angle in radians.
public func b3SphericalJoint_GetTwistAngle(_ jointId: b3JointId) -> Float {
    let world = b3GetWorld(Int32(jointId.world0))
    let base = b3GetJointSimCheckType(jointId, b3_sphericalJoint)
    let transformA = b3GetBodyTransform(world, base.pointee.bodyIdA)
    let transformB = b3GetBodyTransform(world, base.pointee.bodyIdB)

    let quatA = b3MulQuat(transformA.q, base.pointee.localFrameA.q)
    var quatB = b3MulQuat(transformB.q, base.pointee.localFrameB.q)

    if b3DotQuat(quatA, quatB) < 0.0 {
        // this keeps the twist angle in the range [-pi, pi]
        quatB = b3NegateQuat(quatB)
    }

    let relQ = b3InvMulQuat(quatA, quatB)

    return b3GetTwistAngle(relQ)
}

/// Enable/disable the spherical joint spring
public func b3SphericalJoint_EnableSpring(_ jointId: b3JointId, _ enableSpring: Bool) {
    let base = b3GetJointSimCheckType(jointId, b3_sphericalJoint)
    if enableSpring != base.pointee.sphericalJoint.enableSpring {
        base.sphericalJoint.pointee.springImpulse = b3Vec3_zero
    }
    base.sphericalJoint.pointee.enableSpring = enableSpring
}

/// Is the spherical angular spring enabled?
public func b3SphericalJoint_IsSpringEnabled(_ jointId: b3JointId) -> Bool {
    let base = b3GetJointSimCheckType(jointId, b3_sphericalJoint)
    return base.sphericalJoint.pointee.enableSpring
}

/// Set the spherical joint spring target rotation
public func b3SphericalJoint_SetTargetRotation(_ jointId: b3JointId, _ targetRotation: b3Quat) {
    guard B3_CHECK_INPUT(b3IsValidQuat(targetRotation)) else { return }

    let base = b3GetJointSimCheckType(jointId, b3_sphericalJoint)
    base.sphericalJoint.pointee.targetRotation = targetRotation
}

/// Get the spherical joint spring target rotation
public func b3SphericalJoint_GetTargetRotation(_ jointId: b3JointId) -> b3Quat {
    let base = b3GetJointSimCheckType(jointId, b3_sphericalJoint)
    return base.sphericalJoint.pointee.targetRotation
}

/// Set the spherical joint spring stiffness in Hertz
public func b3SphericalJoint_SetSpringHertz(_ jointId: b3JointId, _ hertz: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(hertz) && hertz >= 0.0) else { return }

    let base = b3GetJointSimCheckType(jointId, b3_sphericalJoint)
    base.sphericalJoint.pointee.hertz = hertz
}

/// Get the spherical joint spring stiffness in Hertz
public func b3SphericalJoint_GetSpringHertz(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_sphericalJoint)
    return base.sphericalJoint.pointee.hertz
}

/// Set the spherical joint spring damping ratio, non-dimensional
public func b3SphericalJoint_SetSpringDampingRatio(_ jointId: b3JointId, _ dampingRatio: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(dampingRatio) && dampingRatio >= 0.0) else { return }

    let base = b3GetJointSimCheckType(jointId, b3_sphericalJoint)
    base.sphericalJoint.pointee.dampingRatio = dampingRatio
}

/// Get the spherical joint spring damping ratio, non-dimensional
public func b3SphericalJoint_GetSpringDampingRatio(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_sphericalJoint)
    return base.sphericalJoint.pointee.dampingRatio
}

/// Enable/disable a spherical joint motor
public func b3SphericalJoint_EnableMotor(_ jointId: b3JointId, _ enableMotor: Bool) {
    let base = b3GetJointSimCheckType(jointId, b3_sphericalJoint)
    if enableMotor != base.pointee.sphericalJoint.enableMotor {
        base.sphericalJoint.pointee.motorImpulse = b3Vec3_zero
    }
    base.sphericalJoint.pointee.enableMotor = enableMotor
}

/// Is the spherical joint motor enabled?
public func b3SphericalJoint_IsMotorEnabled(_ jointId: b3JointId) -> Bool {
    let base = b3GetJointSimCheckType(jointId, b3_sphericalJoint)
    return base.sphericalJoint.pointee.enableMotor
}

/// Set the spherical joint motor velocity in radians per second.
public func b3SphericalJoint_SetMotorVelocity(_ jointId: b3JointId, _ motorVelocity: b3Vec3) {
    guard B3_CHECK_INPUT(b3IsValidVec3(motorVelocity)) else { return }

    let base = b3GetJointSimCheckType(jointId, b3_sphericalJoint)
    base.sphericalJoint.pointee.motorVelocity = motorVelocity
}

/// Get the spherical joint motor velocity in radians per second
public func b3SphericalJoint_GetMotorVelocity(_ jointId: b3JointId) -> b3Vec3 {
    let base = b3GetJointSimCheckType(jointId, b3_sphericalJoint)
    return base.sphericalJoint.pointee.motorVelocity
}

/// Set the spherical joint maximum motor torque, usually in newton-meters
public func b3SphericalJoint_SetMaxMotorTorque(_ jointId: b3JointId, _ maxForce: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(maxForce) && maxForce >= 0.0) else { return }

    let base = b3GetJointSimCheckType(jointId, b3_sphericalJoint)
    base.sphericalJoint.pointee.maxMotorTorque = maxForce
}

/// Get the spherical joint maximum motor torque, usually in newton-meters
public func b3SphericalJoint_GetMaxMotorTorque(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_sphericalJoint)
    return base.sphericalJoint.pointee.maxMotorTorque
}

/// Get the spherical joint current motor torque, usually in newton-meters
public func b3SphericalJoint_GetMotorTorque(_ jointId: b3JointId) -> b3Vec3 {
    let world = b3GetWorld(Int32(jointId.world0))
    let base = b3GetJointSimCheckType(jointId, b3_sphericalJoint)
    return b3MulSV(world.pointee.inv_h, base.sphericalJoint.pointee.motorImpulse)
}

func b3GetSphericalJointForce(_ world: UnsafeMutablePointer<b3World>, _ base: UnsafeMutablePointer<b3JointSim>) -> b3Vec3 {
    let force = b3MulSV(world.pointee.inv_h, base.sphericalJoint.pointee.linearImpulse)
    return force
}

func b3GetSphericalJointTorque(_ world: UnsafeMutablePointer<b3World>, _ base: UnsafeMutablePointer<b3JointSim>) -> b3Vec3 {
    let joint = base.sphericalJoint
    var impulse = b3Add(joint.pointee.springImpulse, joint.pointee.motorImpulse)
    impulse = b3MulSub(impulse, joint.pointee.swingImpulse, joint.pointee.swingAxis)
    impulse = b3MulAdd(impulse, joint.pointee.lowerTwistImpulse - joint.pointee.upperTwistImpulse, joint.pointee.twistJacobian)
    return b3MulSV(world.pointee.inv_h, impulse)
}

// Point-to-point constraint
// C = p2 - p1
// Cdot = v2 - v1
//      = v2 + cross(w2, r2) - v1 - cross(w1, r1)
// J = [-I r1_skew I -r2_skew ]
// K = J * invM * transpose(J)
// transpose(skew(r)) = -skew(r)
// K = diag(1/m1 + 1/m2) - r1_skew * invI1 * r1_skew - r2_skew * invI2 * r2_skew

// r_skew = R * skew(r_local) * RT
// invI = R * invI_local * RT
// r_skew * invI * r_skew = R * skew(r_local) * RT * R * invI_local * RT * R * r_skew * RT
//                        = R * ( skew(r_local) * invI_local * skew(r_local) ) * RT

func b3PrepareSphericalJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>) {
    B3_ASSERT(base.pointee.type == b3_sphericalJoint)

    let world = context.pointee.world!

    let bodyA = b3Array_Get(world.pointee.bodies, base.pointee.bodyIdA)
    let bodyB = b3Array_Get(world.pointee.bodies, base.pointee.bodyIdB)

    B3_ASSERT(bodyA.pointee.setIndex == b3_awakeSet || bodyB.pointee.setIndex == b3_awakeSet)
    let setA = b3GetFixedSolverSet(world, bodyA.pointee.setIndex)
    let setB = b3GetFixedSolverSet(world, bodyB.pointee.setIndex)

    let localIndexA = bodyA.pointee.localIndex
    let localIndexB = bodyB.pointee.localIndex

    let bodySimA = b3Array_Get(setA.pointee.bodySims, localIndexA)
    let bodySimB = b3Array_Get(setB.pointee.bodySims, localIndexB)

    base.pointee.invMassA = bodySimA.pointee.invMass
    base.pointee.invMassB = bodySimB.pointee.invMass
    base.pointee.invIA = bodySimA.pointee.invInertiaWorld
    base.pointee.invIB = bodySimB.pointee.invInertiaWorld

    let invInertiaSum = b3AddMM(base.pointee.invIA, base.pointee.invIB)
    base.pointee.fixedRotation = b3Det(invInertiaSum) < 1000.0 * FLT_MIN

    let joint = base.sphericalJoint
    joint.pointee.indexA = bodyA.pointee.setIndex == b3_awakeSet ? localIndexA : B3_NULL_INDEX
    joint.pointee.indexB = bodyB.pointee.setIndex == b3_awakeSet ? localIndexB : B3_NULL_INDEX

    // Compute joint anchor frames with world space rotation, relative to center of mass
    joint.pointee.frameA.q = b3MulQuat(bodySimA.pointee.transform.q, base.pointee.localFrameA.q)
    joint.pointee.frameA.p = b3RotateVector(bodySimA.pointee.transform.q, b3Sub(base.pointee.localFrameA.p, bodySimA.pointee.localCenter))
    joint.pointee.frameB.q = b3MulQuat(bodySimB.pointee.transform.q, base.pointee.localFrameB.q)
    joint.pointee.frameB.p = b3RotateVector(bodySimB.pointee.transform.q, b3Sub(base.pointee.localFrameB.p, bodySimB.pointee.localCenter))

    joint.pointee.deltaCenter = b3SubPos(bodySimB.pointee.center, bodySimA.pointee.center)

    // Cone axis is the z-axis of body A.
    let coneAxis = b3RotateVector(joint.pointee.frameA.q, b3Vec3_axisZ)

    // Twist axis is the z-axis of body B.
    let twistAxis = b3RotateVector(joint.pointee.frameB.q, b3Vec3_axisZ)

    if joint.pointee.enableConeLimit {
        // Swing axis may be zero
        let swingAxis = b3Normalize(b3Cross(coneAxis, twistAxis))
        let k = b3Dot(swingAxis, b3MulMV(invInertiaSum, swingAxis))
        joint.pointee.swingMass = k > 0.0 ? 1.0 / k : 0.0
        joint.pointee.swingAxis = swingAxis
    }

    if joint.pointee.enableTwistLimit {
        let relQ = b3InvMulQuat(joint.pointee.frameA.q, joint.pointee.frameB.q)
        let tanThetaOver2 = ((relQ.v.x * relQ.v.x + relQ.v.y * relQ.v.y) / (relQ.v.z * relQ.v.z + relQ.s * relQ.s)).squareRoot()

        // todo verify this Jacobian using a finite difference, unit test?
        let swingAxis = b3Normalize(b3Cross(coneAxis, twistAxis))
        let perpAxis = b3Cross(swingAxis, coneAxis)
        let twistJacobian = b3MulAdd(coneAxis, tanThetaOver2, perpAxis)
        let k = b3Dot(twistJacobian, b3MulMV(invInertiaSum, twistJacobian))
        joint.pointee.twistMass = k > 0.0 ? 1.0 / k : 0.0
        joint.pointee.twistJacobian = twistJacobian
    }

    if base.pointee.fixedRotation == false {
        joint.pointee.rotationMass = b3InvertMatrix(invInertiaSum)
    } else {
        joint.pointee.rotationMass = b3Mat3_zero
    }

    joint.pointee.springSoftness = b3MakeSoft(joint.pointee.hertz, joint.pointee.dampingRatio, context.pointee.h)

    if context.pointee.enableWarmStarting == false {
        joint.pointee.linearImpulse = b3Vec3_zero
        joint.pointee.motorImpulse = b3Vec3_zero
        joint.pointee.springImpulse = b3Vec3_zero
        joint.pointee.swingImpulse = 0.0
        joint.pointee.lowerTwistImpulse = 0.0
        joint.pointee.upperTwistImpulse = 0.0
    } else if base.pointee.fixedRotation {
        joint.pointee.motorImpulse = b3Vec3_zero
        joint.pointee.springImpulse = b3Vec3_zero
        joint.pointee.swingImpulse = 0.0
        joint.pointee.lowerTwistImpulse = 0.0
        joint.pointee.upperTwistImpulse = 0.0
    }
}

func b3WarmStartSphericalJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>) {
    B3_ASSERT(base.pointee.type == b3_sphericalJoint)

    let mA = base.pointee.invMassA
    let mB = base.pointee.invMassB
    let iA = base.pointee.invIA
    let iB = base.pointee.invIB

    // dummy state for static bodies
    var dummyState = b3_identityBodyState

    let joint = base.sphericalJoint

    withUnsafeMutablePointer(to: &dummyState) { dummyState in
        let stateA = joint.pointee.indexA == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexA)
        let stateB = joint.pointee.indexB == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexB)

        var vA = stateA.pointee.linearVelocity
        var wA = stateA.pointee.angularVelocity
        var vB = stateB.pointee.linearVelocity
        var wB = stateB.pointee.angularVelocity

        let rA = b3RotateVector(stateA.pointee.deltaRotation, joint.pointee.frameA.p)
        let rB = b3RotateVector(stateB.pointee.deltaRotation, joint.pointee.frameB.p)

        var angularImpulse = b3Add(joint.pointee.springImpulse, joint.pointee.motorImpulse)
        angularImpulse = b3MulSub(angularImpulse, joint.pointee.swingImpulse, joint.pointee.swingAxis)
        angularImpulse = b3MulAdd(angularImpulse, joint.pointee.lowerTwistImpulse - joint.pointee.upperTwistImpulse, joint.pointee.twistJacobian)

        vA = b3MulSub(vA, mA, joint.pointee.linearImpulse)
        wA = b3Sub(wA, b3MulMV(iA, b3Add(b3Cross(rA, joint.pointee.linearImpulse), angularImpulse)))

        vB = b3MulAdd(vB, mB, joint.pointee.linearImpulse)
        wB = b3Add(wB, b3MulMV(iB, b3Add(b3Cross(rB, joint.pointee.linearImpulse), angularImpulse)))

        if stateA.pointee.flags & b3_dynamicFlag != 0 {
            stateA.pointee.linearVelocity = vA
            stateA.pointee.angularVelocity = wA
        }

        if stateB.pointee.flags & b3_dynamicFlag != 0 {
            stateB.pointee.linearVelocity = vB
            stateB.pointee.angularVelocity = wB
        }
    }
}

func b3SolveSphericalJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>, _ useBias: Bool) {
    let mA = base.pointee.invMassA
    let mB = base.pointee.invMassB
    let iA = base.pointee.invIA
    let iB = base.pointee.invIB

    // dummy state for static bodies
    var dummyState = b3_identityBodyState

    let joint = base.sphericalJoint

    withUnsafeMutablePointer(to: &dummyState) { dummyState in
        let stateA = joint.pointee.indexA == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexA)
        let stateB = joint.pointee.indexB == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexB)

        var vA = stateA.pointee.linearVelocity
        var wA = stateA.pointee.angularVelocity
        var vB = stateB.pointee.linearVelocity
        var wB = stateB.pointee.angularVelocity

        let fixedRotation = base.pointee.fixedRotation
        let quatA = b3MulQuat(stateA.pointee.deltaRotation, joint.pointee.frameA.q)
        let quatB = b3MulQuat(stateB.pointee.deltaRotation, joint.pointee.frameB.q)

        let relQ = b3InvMulQuat(quatA, quatB)

        if fixedRotation == false
            && (joint.pointee.enableSpring || joint.pointee.enableMotor || joint.pointee.enableTwistLimit || joint.pointee.enableConeLimit)
        {
            let invInertiaSum = b3AddMM(iA, iB)
            var cdot = b3Sub(wB, wA)
            var angularImpulse = b3Vec3_zero

            // Solve spring
            if joint.pointee.enableSpring {
                // Rotation constraint error
                let deltaRotation = b3DeltaQuatToRotation(relQ, joint.pointee.targetRotation)
                let c = b3Neg(b3RotateVector(quatA, deltaRotation))

                let bias = b3MulSV(joint.pointee.springSoftness.biasRate, c)
                let massScale = joint.pointee.springSoftness.massScale
                let impulseScale = joint.pointee.springSoftness.impulseScale

                let impulse = b3MulSub(
                    b3MulSV(-massScale, b3MulMV(joint.pointee.rotationMass, b3Add(cdot, bias))),
                    impulseScale, joint.pointee.springImpulse
                )
                joint.pointee.springImpulse = b3Add(joint.pointee.springImpulse, impulse)

                cdot = b3Add(cdot, b3MulMV(invInertiaSum, impulse))
                angularImpulse = b3Add(angularImpulse, impulse)
            }

            if joint.pointee.enableMotor {
                // Motor velocity in joint frame A.
                let motorVelocity = b3RotateVector(quatA, joint.pointee.motorVelocity)
                var lambda = b3Neg(b3MulMV(joint.pointee.rotationMass, b3Sub(cdot, motorVelocity)))
                var newImpulse = b3Add(joint.pointee.motorImpulse, lambda)
                let length = b3Length(newImpulse)
                let maxImpulse = joint.pointee.maxMotorTorque * context.pointee.h
                if length > maxImpulse {
                    newImpulse = b3MulSV(maxImpulse / length, newImpulse)
                }

                lambda = b3Sub(newImpulse, joint.pointee.motorImpulse)
                joint.pointee.motorImpulse = newImpulse

                cdot = b3Add(cdot, b3MulMV(invInertiaSum, lambda))
                angularImpulse = b3Add(angularImpulse, lambda)
            }

            if joint.pointee.enableTwistLimit {
                let twistAngle = b3GetTwistAngle(relQ)

                // todo does an updated twist axis help?

                let twistJacobian = joint.pointee.twistJacobian
                let twistResponse = b3MulMV(invInertiaSum, twistJacobian)

                // Lower limit
                do {
                    let c = twistAngle - joint.pointee.lowerTwistAngle
                    var bias: Float = 0.0
                    var massScale: Float = 1.0
                    var impulseScale: Float = 0.0
                    if c > 0.0 {
                        // speculation
                        bias = c * context.pointee.inv_h
                    } else if useBias {
                        bias = base.pointee.constraintSoftness.biasRate * c
                        massScale = base.pointee.constraintSoftness.massScale
                        impulseScale = base.pointee.constraintSoftness.impulseScale
                    }

                    let twistCdot = b3Dot(cdot, twistJacobian)
                    let oldImpulse = joint.pointee.lowerTwistImpulse
                    let deltaImpulse = b3MaxFloat(
                        -massScale * joint.pointee.twistMass * (twistCdot + bias) - impulseScale * oldImpulse, -oldImpulse
                    )
                    joint.pointee.lowerTwistImpulse = oldImpulse + deltaImpulse

                    cdot = b3MulAdd(cdot, deltaImpulse, twistResponse)
                    angularImpulse = b3MulAdd(angularImpulse, deltaImpulse, twistJacobian)
                }

                // Upper limit
                do {
                    let c = joint.pointee.upperTwistAngle - twistAngle
                    var bias: Float = 0.0
                    var massScale: Float = 1.0
                    var impulseScale: Float = 0.0
                    if c > 0.0 {
                        // speculation
                        bias = c * context.pointee.inv_h
                    } else if useBias {
                        bias = base.pointee.constraintSoftness.biasRate * c
                        massScale = base.pointee.constraintSoftness.massScale
                        impulseScale = base.pointee.constraintSoftness.impulseScale
                    }

                    // sign flipped on Cdot
                    let twistCdot = -b3Dot(cdot, twistJacobian)
                    let oldImpulse = joint.pointee.upperTwistImpulse
                    let deltaImpulse = b3MaxFloat(
                        -massScale * joint.pointee.twistMass * (twistCdot + bias) - impulseScale * oldImpulse, -oldImpulse
                    )
                    joint.pointee.upperTwistImpulse = oldImpulse + deltaImpulse

                    // sign flipped on applied impulse
                    cdot = b3MulSub(cdot, deltaImpulse, twistResponse)
                    angularImpulse = b3MulSub(angularImpulse, deltaImpulse, twistJacobian)
                }
            }

            if joint.pointee.enableConeLimit {
                let swingAngle = b3GetSwingAngle(relQ)

                // todo does an updated swing axis help?
                // b3Vec3 axisA = b3RotateVector( quatA, b3Vec3_axisZ );
                // b3Vec3 axisB = b3RotateVector( quatB, b3Vec3_axisZ );
                // b3Vec3 swingAxis = b3Normalize( b3Cross( axisA, axisB ) );
                // joint->swingAxis = swingAxis;

                let swingAxis = joint.pointee.swingAxis

                let c = joint.pointee.coneAngle - swingAngle
                var bias: Float = 0.0
                var massScale: Float = 1.0
                var impulseScale: Float = 0.0
                if c > 0.0 {
                    // speculation
                    bias = c * context.pointee.inv_h
                } else if useBias {
                    bias = base.pointee.constraintSoftness.biasRate * c
                    massScale = base.pointee.constraintSoftness.massScale
                    impulseScale = base.pointee.constraintSoftness.impulseScale
                }

                // sign flipped on Cdot
                let swingCdot = -b3Dot(cdot, swingAxis)
                let oldImpulse = joint.pointee.swingImpulse
                let deltaImpulse = b3MaxFloat(
                    -massScale * joint.pointee.swingMass * (swingCdot + bias) - impulseScale * oldImpulse, -oldImpulse
                )
                joint.pointee.swingImpulse = oldImpulse + deltaImpulse

                // sign flipped on applied impulse
                angularImpulse = b3MulSub(angularImpulse, deltaImpulse, swingAxis)
            }

            wA = b3Sub(wA, b3MulMV(iA, angularImpulse))
            wB = b3Add(wB, b3MulMV(iB, angularImpulse))
        }

        // Solve point-to-point constraint
        do {
            let rA = b3RotateVector(stateA.pointee.deltaRotation, joint.pointee.frameA.p)
            let rB = b3RotateVector(stateB.pointee.deltaRotation, joint.pointee.frameB.p)

            let cdot = b3Sub(b3Sub(b3Add(vB, b3Cross(wB, rB)), vA), b3Cross(wA, rA))

            var bias = b3Vec3_zero
            var massScale: Float = 1.0
            var impulseScale: Float = 0.0
            if useBias {
                let dcA = stateA.pointee.deltaPosition
                let dcB = stateB.pointee.deltaPosition

                var separation = b3Add(b3Sub(dcB, dcA), b3Sub(rB, rA))
                separation = b3Add(separation, joint.pointee.deltaCenter)

                bias = b3MulSV(base.pointee.constraintSoftness.biasRate, separation)
                massScale = base.pointee.constraintSoftness.massScale
                impulseScale = base.pointee.constraintSoftness.impulseScale
            }

            let b = b3SolvePointConstraint(mA, mB, base.pointee.invIA, base.pointee.invIB, rA, rB, b3Add(cdot, bias))

            let impulse = b3MulSub(b3MulSV(-massScale, b), impulseScale, joint.pointee.linearImpulse)
            joint.pointee.linearImpulse = b3Add(joint.pointee.linearImpulse, impulse)

            vA = b3MulSub(vA, mA, impulse)
            wA = b3Sub(wA, b3MulMV(iA, b3Cross(rA, impulse)))
            vB = b3MulAdd(vB, mB, impulse)
            wB = b3Add(wB, b3MulMV(iB, b3Cross(rB, impulse)))
        }

        if stateA.pointee.flags & b3_dynamicFlag != 0 {
            stateA.pointee.linearVelocity = vA
            stateA.pointee.angularVelocity = wA
        }

        if stateB.pointee.flags & b3_dynamicFlag != 0 {
            stateB.pointee.linearVelocity = vB
            stateB.pointee.angularVelocity = wB
        }
    }
}

func b3DrawSphericalJoint(
    _ draw: UnsafeMutablePointer<b3DebugDraw>, _ base: UnsafeMutablePointer<b3JointSim>, _ transformA: b3WorldTransform,
    _ transformB: b3WorldTransform, _ scale: Float
) {
    let drawSegment = draw.pointee.DrawSegmentFcn!
    let drawContext = draw.pointee.context

    let frameA = b3MulWorldTransforms(transformA, base.pointee.localFrameA)

    let length1: Float = 0.1 * scale
    drawSegment(frameA.p, b3OffsetPos(frameA.p, b3MulSV(length1, b3RotateVector(frameA.q, b3Vec3_axisX))), b3_colorRed, drawContext)
    drawSegment(frameA.p, b3OffsetPos(frameA.p, b3MulSV(length1, b3RotateVector(frameA.q, b3Vec3_axisY))), b3_colorGreen, drawContext)
    drawSegment(frameA.p, b3OffsetPos(frameA.p, b3MulSV(length1, b3RotateVector(frameA.q, b3Vec3_axisZ))), b3_colorBlue, drawContext)

    let frameB = b3MulWorldTransforms(transformB, base.pointee.localFrameB)

    let length2: Float = 0.2 * scale
    drawSegment(frameB.p, b3OffsetPos(frameB.p, b3MulSV(length2, b3RotateVector(frameB.q, b3Vec3_axisZ))), b3_colorOrange, drawContext)

    let joint = base.sphericalJoint
    let kSliceCount: Int32 = 16

    // Twist limit
    if joint.pointee.enableTwistLimit {
        let quatA = frameA.q
        var quatB = frameB.q

        if b3DotQuat(quatA, quatB) < 0.0 {
            // this keeps the twist angle in the range [-pi, pi]
            quatB = b3NegateQuat(quatB)
        }

        let relQ = b3InvMulQuat(quatA, quatB)

        let wedgeRadius: Float = 0.1 * scale
        var index: Int32 = 0
        while index < kSliceCount {
            defer { index += 1 }
            let t1 = Float(index + 0) / Float(kSliceCount)
            let alpha1 = (1.0 - t1) * joint.pointee.lowerTwistAngle + t1 * joint.pointee.upperTwistAngle
            let t2 = Float(index + 1) / Float(kSliceCount)
            let alpha2 = (1.0 - t2) * joint.pointee.lowerTwistAngle + t2 * joint.pointee.upperTwistAngle

            let vertex1 = b3Vec3(x: wedgeRadius * b3Cos(alpha1), y: wedgeRadius * b3Sin(alpha1), z: 0.0)
            let vertex2 = b3Vec3(x: wedgeRadius * b3Cos(alpha2), y: wedgeRadius * b3Sin(alpha2), z: 0.0)

            if index == 0 {
                drawSegment(frameA.p, b3TransformWorldPoint(frameA, vertex1), b3_colorCyan, drawContext)
            }

            if index == kSliceCount - 1 {
                drawSegment(b3TransformWorldPoint(frameA, vertex2), frameA.p, b3_colorCyan, drawContext)
            }
            drawSegment(b3TransformWorldPoint(frameA, vertex1), b3TransformWorldPoint(frameA, vertex2), b3_colorCyan, drawContext)
        }

        let twistAngle = b3GetTwistAngle(relQ)
        let p2 = b3Vec3(x: wedgeRadius * b3Cos(twistAngle), y: wedgeRadius * b3Sin(twistAngle), z: 0.0)
        drawSegment(frameA.p, b3TransformWorldPoint(frameA, p2), b3_colorYellow, drawContext)
    }

    // Swing limit
    if joint.pointee.enableConeLimit {
        let radius: Float = 0.1 * scale
        let coneRadius = radius * b3Sin(joint.pointee.coneAngle)
        let coneHeight = radius * b3Cos(joint.pointee.coneAngle)

        var index: Int32 = 0
        while index < kSliceCount {
            defer { index += 1 }
            let phi1 = 2.0 * Float(index + 0) / Float(kSliceCount) * B3_PI
            let phi2 = 2.0 * Float(index + 1) / Float(kSliceCount) * B3_PI

            let vertex1 = b3Vec3(x: coneRadius * b3Cos(phi1), y: coneRadius * b3Sin(phi1), z: coneHeight)
            let vertex2 = b3Vec3(x: coneRadius * b3Cos(phi2), y: coneRadius * b3Sin(phi2), z: coneHeight)

            drawSegment(frameA.p, b3TransformWorldPoint(frameA, vertex1), b3_colorCyan, drawContext)
            drawSegment(b3TransformWorldPoint(frameA, vertex1), b3TransformWorldPoint(frameA, vertex2), b3_colorCyan, drawContext)
        }
    }
}
