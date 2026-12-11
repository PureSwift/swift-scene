//
//  MotorJoint.swift
//  Physics3D
//
//  Box3D's motor_joint.c, all of it (lines 1-472): the public
//  `b3MotorJoint_*` API, the force and torque getters, and the joint's
//  prepare, warm start and solve functions. Box3D has no motor joint draw.
//  Recording (`B3_REC`) is left out.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//

/// Set the desired relative linear velocity in meters per second
public func b3MotorJoint_SetLinearVelocity(_ jointId: b3JointId, _ velocity: b3Vec3) {
    guard B3_CHECK_INPUT(b3IsValidVec3(velocity)) else { return }

    let joint = b3GetJointSimCheckType(jointId, b3_motorJoint)
    joint.motorJoint.pointee.linearVelocity = velocity
}

/// Get the desired relative linear velocity in meters per second
public func b3MotorJoint_GetLinearVelocity(_ jointId: b3JointId) -> b3Vec3 {
    let joint = b3GetJointSimCheckType(jointId, b3_motorJoint)
    return joint.motorJoint.pointee.linearVelocity
}

/// Set the desired relative angular velocity in radians per second
public func b3MotorJoint_SetAngularVelocity(_ jointId: b3JointId, _ velocity: b3Vec3) {
    guard B3_CHECK_INPUT(b3IsValidVec3(velocity)) else { return }

    let joint = b3GetJointSimCheckType(jointId, b3_motorJoint)
    joint.motorJoint.pointee.angularVelocity = velocity
}

/// Get the desired relative angular velocity in radians per second
public func b3MotorJoint_GetAngularVelocity(_ jointId: b3JointId) -> b3Vec3 {
    let joint = b3GetJointSimCheckType(jointId, b3_motorJoint)
    return joint.motorJoint.pointee.angularVelocity
}

/// Set the motor joint maximum torque, usually in newton-meters
public func b3MotorJoint_SetMaxVelocityTorque(_ jointId: b3JointId, _ maxTorque: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(maxTorque)) else { return }

    let joint = b3GetJointSimCheckType(jointId, b3_motorJoint)
    joint.motorJoint.pointee.maxVelocityTorque = maxTorque
}

/// Get the motor joint maximum torque, usually in newton-meters
public func b3MotorJoint_GetMaxVelocityTorque(_ jointId: b3JointId) -> Float {
    let joint = b3GetJointSimCheckType(jointId, b3_motorJoint)
    return joint.motorJoint.pointee.maxVelocityTorque
}

/// Set the motor joint maximum force, usually in newtons
public func b3MotorJoint_SetMaxVelocityForce(_ jointId: b3JointId, _ maxForce: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(maxForce)) else { return }

    let joint = b3GetJointSimCheckType(jointId, b3_motorJoint)
    joint.motorJoint.pointee.maxVelocityForce = maxForce
}

/// Get the motor joint maximum force, usually in newtons
public func b3MotorJoint_GetMaxVelocityForce(_ jointId: b3JointId) -> Float {
    let joint = b3GetJointSimCheckType(jointId, b3_motorJoint)
    return joint.motorJoint.pointee.maxVelocityForce
}

/// Set the spring linear hertz stiffness
public func b3MotorJoint_SetLinearHertz(_ jointId: b3JointId, _ hertz: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(hertz)) else { return }

    let joint = b3GetJointSimCheckType(jointId, b3_motorJoint)
    joint.motorJoint.pointee.linearHertz = hertz
}

/// Get the spring linear hertz stiffness
public func b3MotorJoint_GetLinearHertz(_ jointId: b3JointId) -> Float {
    let joint = b3GetJointSimCheckType(jointId, b3_motorJoint)
    return joint.motorJoint.pointee.linearHertz
}

/// Set the spring linear damping ratio. Use 1.0 for critical damping.
public func b3MotorJoint_SetLinearDampingRatio(_ jointId: b3JointId, _ damping: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(damping)) else { return }

    let joint = b3GetJointSimCheckType(jointId, b3_motorJoint)
    joint.motorJoint.pointee.linearDampingRatio = damping
}

/// Get the spring linear damping ratio.
public func b3MotorJoint_GetLinearDampingRatio(_ jointId: b3JointId) -> Float {
    let joint = b3GetJointSimCheckType(jointId, b3_motorJoint)
    return joint.motorJoint.pointee.linearDampingRatio
}

/// Set the spring angular hertz stiffness
public func b3MotorJoint_SetAngularHertz(_ jointId: b3JointId, _ hertz: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(hertz)) else { return }

    let joint = b3GetJointSimCheckType(jointId, b3_motorJoint)
    joint.motorJoint.pointee.angularHertz = hertz
}

/// Get the spring angular hertz stiffness
public func b3MotorJoint_GetAngularHertz(_ jointId: b3JointId) -> Float {
    let joint = b3GetJointSimCheckType(jointId, b3_motorJoint)
    return joint.motorJoint.pointee.angularHertz
}

/// Set the spring angular damping ratio. Use 1.0 for critical damping.
public func b3MotorJoint_SetAngularDampingRatio(_ jointId: b3JointId, _ damping: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(damping)) else { return }

    let joint = b3GetJointSimCheckType(jointId, b3_motorJoint)
    joint.motorJoint.pointee.angularDampingRatio = damping
}

/// Get the spring angular damping ratio.
public func b3MotorJoint_GetAngularDampingRatio(_ jointId: b3JointId) -> Float {
    let joint = b3GetJointSimCheckType(jointId, b3_motorJoint)
    return joint.motorJoint.pointee.angularDampingRatio
}

/// Set the maximum spring force in newtons.
public func b3MotorJoint_SetMaxSpringForce(_ jointId: b3JointId, _ maxForce: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(maxForce)) else { return }

    let joint = b3GetJointSimCheckType(jointId, b3_motorJoint)
    joint.motorJoint.pointee.maxSpringForce = b3MaxFloat(0.0, maxForce)
}

/// Get the maximum spring force in newtons.
public func b3MotorJoint_GetMaxSpringForce(_ jointId: b3JointId) -> Float {
    let joint = b3GetJointSimCheckType(jointId, b3_motorJoint)
    return joint.motorJoint.pointee.maxSpringForce
}

/// Set the maximum spring torque in newtons * meters
public func b3MotorJoint_SetMaxSpringTorque(_ jointId: b3JointId, _ maxTorque: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(maxTorque)) else { return }

    let joint = b3GetJointSimCheckType(jointId, b3_motorJoint)
    joint.motorJoint.pointee.maxSpringTorque = b3MaxFloat(0.0, maxTorque)
}

/// Get the maximum spring torque in newtons * meters
public func b3MotorJoint_GetMaxSpringTorque(_ jointId: b3JointId) -> Float {
    let joint = b3GetJointSimCheckType(jointId, b3_motorJoint)
    return joint.motorJoint.pointee.maxSpringTorque
}

func b3GetMotorJointForce(_ world: UnsafeMutablePointer<b3World>, _ base: UnsafeMutablePointer<b3JointSim>) -> b3Vec3 {
    let force = b3MulSV(
        world.pointee.inv_h, b3Add(base.motorJoint.pointee.linearVelocityImpulse, base.motorJoint.pointee.linearSpringImpulse)
    )
    return force
}

func b3GetMotorJointTorque(_ world: UnsafeMutablePointer<b3World>, _ base: UnsafeMutablePointer<b3JointSim>) -> b3Vec3 {
    b3MulSV(world.pointee.inv_h, b3Add(base.motorJoint.pointee.angularVelocityImpulse, base.motorJoint.pointee.angularSpringImpulse))
}

// Point-to-point constraint
// C = p2 - p1
// Cdot = v2 - v1
//      = v2 + cross(w2, r2) - v1 - cross(w1, r1)
// J = [-I -r1_skew I r2_skew ]
// Identity used:
// w k % (rx i + ry j) = w * (-ry i + rx j)

// Angle constraint
// C = angle2 - angle1 - referenceAngle
// Cdot = w2 - w1
// J = [0 0 -1 0 0 1]
// K = invI1 + invI2

func b3PrepareMotorJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>) {
    B3_ASSERT(base.pointee.type == b3_motorJoint)

    // chase body id to the solver set where the body lives
    let idA = base.pointee.bodyIdA
    let idB = base.pointee.bodyIdB

    let world = context.pointee.world!

    let bodyA = b3Array_Get(world.pointee.bodies, idA)
    let bodyB = b3Array_Get(world.pointee.bodies, idB)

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

    let joint = base.motorJoint
    joint.pointee.indexA = bodyA.pointee.setIndex == b3_awakeSet ? localIndexA : B3_NULL_INDEX
    joint.pointee.indexB = bodyB.pointee.setIndex == b3_awakeSet ? localIndexB : B3_NULL_INDEX

    // Compute joint anchor frames with world space rotation, relative to center of mass
    joint.pointee.frameA.q = b3MulQuat(bodySimA.pointee.transform.q, base.pointee.localFrameA.q)
    joint.pointee.frameA.p = b3RotateVector(bodySimA.pointee.transform.q, b3Sub(base.pointee.localFrameA.p, bodySimA.pointee.localCenter))
    joint.pointee.frameB.q = b3MulQuat(bodySimB.pointee.transform.q, base.pointee.localFrameB.q)
    joint.pointee.frameB.p = b3RotateVector(bodySimB.pointee.transform.q, b3Sub(base.pointee.localFrameB.p, bodySimB.pointee.localCenter))

    // Compute the initial center delta. Incremental position updates are relative to this.
    joint.pointee.deltaCenter = b3SubPos(bodySimB.pointee.center, bodySimA.pointee.center)

    joint.pointee.linearSpring = b3MakeSoft(joint.pointee.linearHertz, joint.pointee.linearDampingRatio, context.pointee.h)
    joint.pointee.angularSpring = b3MakeSoft(joint.pointee.angularHertz, joint.pointee.angularDampingRatio, context.pointee.h)

    joint.pointee.angularMass = b3InvertMatrix(invInertiaSum)

    if context.pointee.enableWarmStarting == false {
        joint.pointee.linearVelocityImpulse = b3Vec3_zero
        joint.pointee.angularVelocityImpulse = b3Vec3_zero
        joint.pointee.linearSpringImpulse = b3Vec3_zero
        joint.pointee.angularSpringImpulse = b3Vec3_zero
    } else {
        // Clear impulses when features are disabled.
        if (joint.pointee.maxSpringForce > 0.0 && joint.pointee.linearHertz > 0.0) == false {
            joint.pointee.linearSpringImpulse = b3Vec3_zero
        }

        if (joint.pointee.maxVelocityForce > 0.0) == false {
            joint.pointee.linearVelocityImpulse = b3Vec3_zero
        }

        if base.pointee.fixedRotation || (joint.pointee.maxSpringTorque > 0.0 && joint.pointee.angularHertz > 0.0) == false {
            joint.pointee.angularSpringImpulse = b3Vec3_zero
        }

        if base.pointee.fixedRotation || (joint.pointee.maxVelocityTorque > 0.0) == false {
            joint.pointee.angularVelocityImpulse = b3Vec3_zero
        }
    }
}

func b3WarmStartMotorJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>) {
    B3_ASSERT(base.pointee.type == b3_motorJoint)

    let mA = base.pointee.invMassA
    let mB = base.pointee.invMassB
    let iA = base.pointee.invIA
    let iB = base.pointee.invIB

    let joint = base.motorJoint

    // dummy state for static bodies
    var dummyState = b3_identityBodyState

    withUnsafeMutablePointer(to: &dummyState) { dummyState in
        let stateA = joint.pointee.indexA == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexA)
        let stateB = joint.pointee.indexB == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexB)

        let rA = b3RotateVector(stateA.pointee.deltaRotation, joint.pointee.frameA.p)
        let rB = b3RotateVector(stateB.pointee.deltaRotation, joint.pointee.frameB.p)

        let linearImpulse = b3Add(joint.pointee.linearVelocityImpulse, joint.pointee.linearSpringImpulse)
        let angularImpulse = b3Add(joint.pointee.angularVelocityImpulse, joint.pointee.angularSpringImpulse)

        if stateA.pointee.flags & b3_dynamicFlag != 0 {
            stateA.pointee.linearVelocity = b3MulSub(stateA.pointee.linearVelocity, mA, linearImpulse)
            stateA.pointee.angularVelocity =
                b3Sub(stateA.pointee.angularVelocity, b3MulMV(iA, b3Add(b3Cross(rA, linearImpulse), angularImpulse)))
        }

        if stateB.pointee.flags & b3_dynamicFlag != 0 {
            stateB.pointee.linearVelocity = b3MulAdd(stateB.pointee.linearVelocity, mB, linearImpulse)
            stateB.pointee.angularVelocity =
                b3Add(stateB.pointee.angularVelocity, b3MulMV(iB, b3Add(b3Cross(rB, linearImpulse), angularImpulse)))
        }
    }
}

func b3SolveMotorJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>) {
    B3_ASSERT(base.pointee.type == b3_motorJoint)

    let mA = base.pointee.invMassA
    let mB = base.pointee.invMassB
    let iA = base.pointee.invIA
    let iB = base.pointee.invIB

    // dummy state for static bodies
    var dummyState = b3_identityBodyState

    let joint = base.motorJoint

    withUnsafeMutablePointer(to: &dummyState) { dummyState in
        let stateA = joint.pointee.indexA == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexA)
        let stateB = joint.pointee.indexB == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexB)

        var vA = stateA.pointee.linearVelocity
        var wA = stateA.pointee.angularVelocity
        var vB = stateB.pointee.linearVelocity
        var wB = stateB.pointee.angularVelocity

        let quatA = b3MulQuat(stateA.pointee.deltaRotation, joint.pointee.frameA.q)
        var quatB = b3MulQuat(stateB.pointee.deltaRotation, joint.pointee.frameB.q)

        if b3DotQuat(quatA, quatB) < 0.0 {
            // this keeps the rotation angle in the range [-pi, pi]
            quatB = b3NegateQuat(quatB)
        }

        let relQ = b3InvMulQuat(quatA, quatB)

        // angular spring
        if joint.pointee.maxSpringTorque > 0.0 && joint.pointee.angularHertz > 0.0 {
            let targetQuat = b3Quat_identity
            let deltaRotation = b3DeltaQuatToRotation(relQ, targetQuat)
            let c = b3Neg(b3RotateVector(quatA, deltaRotation))

            let bias = b3MulSV(joint.pointee.angularSpring.biasRate, c)
            let massScale = joint.pointee.angularSpring.massScale
            let impulseScale = joint.pointee.angularSpring.impulseScale

            let cdot = b3Sub(wB, wA)

            let maxImpulse = context.pointee.h * joint.pointee.maxSpringTorque
            let oldImpulse = joint.pointee.angularSpringImpulse
            var impulse = b3MulSub(b3MulSV(-massScale, b3MulMV(joint.pointee.angularMass, b3Add(cdot, bias))), impulseScale, oldImpulse)
            joint.pointee.angularSpringImpulse = b3Add(oldImpulse, impulse)
            if b3LengthSquared(joint.pointee.angularSpringImpulse) > maxImpulse * maxImpulse {
                joint.pointee.angularSpringImpulse = b3MulSV(maxImpulse, b3Normalize(joint.pointee.angularSpringImpulse))
            }
            impulse = b3Sub(joint.pointee.angularSpringImpulse, oldImpulse)

            wA = b3Sub(wA, b3MulMV(iA, impulse))
            wB = b3Add(wB, b3MulMV(iB, impulse))
        }

        // angular velocity
        if joint.pointee.maxVelocityTorque > 0.0 {
            let cdot = b3Sub(b3Sub(wB, wA), joint.pointee.angularVelocity)
            var impulse = b3Neg(b3MulMV(joint.pointee.angularMass, cdot))

            let maxImpulse = context.pointee.h * joint.pointee.maxVelocityTorque
            let oldImpulse = joint.pointee.angularVelocityImpulse
            joint.pointee.angularVelocityImpulse = b3Add(oldImpulse, impulse)
            if b3LengthSquared(joint.pointee.angularVelocityImpulse) > maxImpulse * maxImpulse {
                joint.pointee.angularVelocityImpulse = b3MulSV(maxImpulse, b3Normalize(joint.pointee.angularVelocityImpulse))
            }
            impulse = b3Sub(joint.pointee.angularVelocityImpulse, oldImpulse)

            wA = b3Sub(wA, b3MulMV(iA, impulse))
            wB = b3Add(wB, b3MulMV(iB, impulse))
        }

        let rA = b3RotateVector(stateA.pointee.deltaRotation, joint.pointee.frameA.p)
        let rB = b3RotateVector(stateB.pointee.deltaRotation, joint.pointee.frameB.p)

        // linear spring
        if joint.pointee.maxSpringForce > 0.0 && joint.pointee.linearHertz > 0.0 {
            let dcA = stateA.pointee.deltaPosition
            let dcB = stateB.pointee.deltaPosition
            let c = b3Add(b3Add(b3Sub(dcB, dcA), b3Sub(rB, rA)), joint.pointee.deltaCenter)

            let bias = b3MulSV(joint.pointee.linearSpring.biasRate, c)
            let massScale = joint.pointee.linearSpring.massScale
            let impulseScale = joint.pointee.linearSpring.impulseScale

            let cdot = b3Sub(b3Add(vB, b3Cross(wB, rB)), b3Add(vA, b3Cross(wA, rA)))

            let b = b3SolvePointConstraint(mA, mB, base.pointee.invIA, base.pointee.invIB, rA, rB, b3Add(cdot, bias))

            let oldImpulse = joint.pointee.linearSpringImpulse
            var impulse = b3MulSub(b3MulSV(-massScale, b), impulseScale, oldImpulse)
            let maxImpulse = context.pointee.h * joint.pointee.maxSpringForce
            joint.pointee.linearSpringImpulse = b3Add(joint.pointee.linearSpringImpulse, impulse)

            if b3LengthSquared(joint.pointee.linearSpringImpulse) > maxImpulse * maxImpulse {
                joint.pointee.linearSpringImpulse = b3MulSV(maxImpulse, b3Normalize(joint.pointee.linearSpringImpulse))
            }

            impulse = b3Sub(joint.pointee.linearSpringImpulse, oldImpulse)

            vA = b3MulSub(vA, mA, impulse)
            wA = b3Sub(wA, b3MulMV(iA, b3Cross(rA, impulse)))
            vB = b3MulAdd(vB, mB, impulse)
            wB = b3Add(wB, b3MulMV(iB, b3Cross(rB, impulse)))
        }

        // linear velocity
        if joint.pointee.maxVelocityForce > 0.0 {
            var cdot = b3Sub(b3Add(vB, b3Cross(wB, rB)), b3Add(vA, b3Cross(wA, rA)))
            cdot = b3Sub(cdot, joint.pointee.linearVelocity)

            let b = b3SolvePointConstraint(mA, mB, base.pointee.invIA, base.pointee.invIB, rA, rB, cdot)
            var impulse = b3Neg(b)

            let oldImpulse = joint.pointee.linearVelocityImpulse
            let maxImpulse = context.pointee.h * joint.pointee.maxVelocityForce
            joint.pointee.linearVelocityImpulse = b3Add(joint.pointee.linearVelocityImpulse, impulse)

            if b3LengthSquared(joint.pointee.linearVelocityImpulse) > maxImpulse * maxImpulse {
                joint.pointee.linearVelocityImpulse = b3MulSV(maxImpulse, b3Normalize(joint.pointee.linearVelocityImpulse))
            }

            impulse = b3Sub(joint.pointee.linearVelocityImpulse, oldImpulse)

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
