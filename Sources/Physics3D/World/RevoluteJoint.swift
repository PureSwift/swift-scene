//
//  RevoluteJoint.swift
//  Physics3D
//
//  Box3D's revolute_joint.c (lines 1-683): the revolute joint's public API,
//  its force and torque, prepare, warm start and solve, and its debug draw.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  Recording (`B3_REC`) is left out, as everywhere in the port.
//

// Point-to-point linear constraint
// C = pB - pA
// Cdot = vB - vA
//      = vB + cross(wB, rB) - vA - cross(wA, rA)
// Cdot = J * v
// J = [-E -skew(rA) E skew(rB) ]
//
// K = J * invM * JT
//   = [(1/mA + 1/mB) * E - skew(rA) * invIA * skew(rA) - skew(rB) * invIB * skew(rB)]

// Perpendicularity constraint
// frameA = qA * localFrameA
// frameB = qB * localFrameB
// qRel = conj(frameA) * frameB
// C = [qRel.x; qRel.y]
// qRelDot = 0.5 * conj(frameA) * (wB - wA) * frameB
// Cdot = [qRelDot.x, qRelDot.y]
// Pulling out wB and wA
// sr = qRel.s
// vr = qRel.v
// Jx = 0.5 * rotate(frameA, sr * ex + cross(vr, ex))
// Jy = 0.5 * rotate(frameA, sr * ey + cross(vr, ey))

// Motor constraint
// Cdot = wB - wA
// J = [0 0 -E 0 0 E]
// K = invIA + invIB

/// Enable/disable the revolute joint limit
public func b3RevoluteJoint_EnableLimit(_ jointId: b3JointId, _ enableLimit: Bool) {
    let base = b3GetJointSimCheckType(jointId, b3_revoluteJoint)
    if enableLimit != base.revoluteJoint.pointee.enableLimit {
        base.revoluteJoint.pointee.lowerImpulse = 0.0
        base.revoluteJoint.pointee.upperImpulse = 0.0
    }
    base.revoluteJoint.pointee.enableLimit = enableLimit
}

/// Is the revolute joint limit enabled?
public func b3RevoluteJoint_IsLimitEnabled(_ jointId: b3JointId) -> Bool {
    let base = b3GetJointSimCheckType(jointId, b3_revoluteJoint)
    return base.revoluteJoint.pointee.enableLimit
}

/// Get the revolute joint lower limit in radians
public func b3RevoluteJoint_GetLowerLimit(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_revoluteJoint)
    return base.revoluteJoint.pointee.lowerAngle
}

/// Get the revolute joint upper limit in radians
public func b3RevoluteJoint_GetUpperLimit(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_revoluteJoint)
    return base.revoluteJoint.pointee.upperAngle
}

/// Set the revolute joint limits in radians
public func b3RevoluteJoint_SetLimits(_ jointId: b3JointId, _ lowerLimitRadians: Float, _ upperLimitRadians: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(lowerLimitRadians)) else { return }
    guard B3_CHECK_INPUT(b3IsValidFloat(upperLimitRadians)) else { return }

    let lowerAngle = b3MinFloat(lowerLimitRadians, upperLimitRadians)
    let upperAngle = b3MaxFloat(lowerLimitRadians, upperLimitRadians)

    let base = b3GetJointSimCheckType(jointId, b3_revoluteJoint)
    base.revoluteJoint.pointee.lowerAngle = b3ClampFloat(lowerAngle, -0.99 * B3_PI, 0.99 * B3_PI)
    base.revoluteJoint.pointee.upperAngle = b3ClampFloat(upperAngle, -0.99 * B3_PI, 0.99 * B3_PI)
}

/// Get the revolute joint current angle in radians relative to the reference angle
public func b3RevoluteJoint_GetAngle(_ jointId: b3JointId) -> Float {
    let world = b3GetWorld(Int32(jointId.world0))
    let base = b3GetJointSimCheckType(jointId, b3_revoluteJoint)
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

/// Enable/disable the revolute joint spring
public func b3RevoluteJoint_EnableSpring(_ jointId: b3JointId, _ enableSpring: Bool) {
    let base = b3GetJointSimCheckType(jointId, b3_revoluteJoint)
    if enableSpring != base.revoluteJoint.pointee.enableSpring {
        base.revoluteJoint.pointee.springImpulse = 0.0
    }
    base.revoluteJoint.pointee.enableSpring = enableSpring
}

/// It the revolute angular spring enabled?
public func b3RevoluteJoint_IsSpringEnabled(_ jointId: b3JointId) -> Bool {
    let base = b3GetJointSimCheckType(jointId, b3_revoluteJoint)
    return base.revoluteJoint.pointee.enableSpring
}

/// Set the revolute joint spring target angle, radians
public func b3RevoluteJoint_SetTargetAngle(_ jointId: b3JointId, _ targetRadians: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(targetRadians) && -B3_PI <= targetRadians && targetRadians <= B3_PI) else { return }

    let base = b3GetJointSimCheckType(jointId, b3_revoluteJoint)
    base.revoluteJoint.pointee.targetAngle = targetRadians
}

/// Get the revolute joint spring target angle, radians
public func b3RevoluteJoint_GetTargetAngle(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_revoluteJoint)
    return base.revoluteJoint.pointee.targetAngle
}

/// Set the revolute joint spring stiffness in Hertz
public func b3RevoluteJoint_SetSpringHertz(_ jointId: b3JointId, _ hertz: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(hertz) && hertz >= 0.0) else { return }

    let base = b3GetJointSimCheckType(jointId, b3_revoluteJoint)
    base.revoluteJoint.pointee.hertz = hertz
}

/// Get the revolute joint spring stiffness in Hertz
public func b3RevoluteJoint_GetSpringHertz(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_revoluteJoint)
    return base.revoluteJoint.pointee.hertz
}

/// Set the revolute joint spring damping ratio, non-dimensional
public func b3RevoluteJoint_SetSpringDampingRatio(_ jointId: b3JointId, _ dampingRatio: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(dampingRatio) && dampingRatio >= 0.0) else { return }

    let base = b3GetJointSimCheckType(jointId, b3_revoluteJoint)
    base.revoluteJoint.pointee.dampingRatio = dampingRatio
}

/// Get the revolute joint spring damping ratio, non-dimensional
public func b3RevoluteJoint_GetSpringDampingRatio(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_revoluteJoint)
    return base.revoluteJoint.pointee.dampingRatio
}

/// Enable/disable a revolute joint motor
public func b3RevoluteJoint_EnableMotor(_ jointId: b3JointId, _ enableMotor: Bool) {
    let base = b3GetJointSimCheckType(jointId, b3_revoluteJoint)
    if enableMotor != base.revoluteJoint.pointee.enableMotor {
        base.revoluteJoint.pointee.motorImpulse = 0.0
    }
    base.revoluteJoint.pointee.enableMotor = enableMotor
}

/// Is the revolute joint motor enabled?
public func b3RevoluteJoint_IsMotorEnabled(_ jointId: b3JointId) -> Bool {
    let base = b3GetJointSimCheckType(jointId, b3_revoluteJoint)
    return base.revoluteJoint.pointee.enableMotor
}

/// Set the revolute joint motor speed in radians per second
public func b3RevoluteJoint_SetMotorSpeed(_ jointId: b3JointId, _ motorSpeed: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(motorSpeed)) else { return }

    let base = b3GetJointSimCheckType(jointId, b3_revoluteJoint)
    base.revoluteJoint.pointee.motorSpeed = motorSpeed
}

/// Get the revolute joint motor speed in radians per second
public func b3RevoluteJoint_GetMotorSpeed(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_revoluteJoint)
    return base.revoluteJoint.pointee.motorSpeed
}

/// Set the revolute joint maximum motor torque, usually in newton-meters
public func b3RevoluteJoint_SetMaxMotorTorque(_ jointId: b3JointId, _ maxForce: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(maxForce) && maxForce >= 0.0) else { return }

    let base = b3GetJointSimCheckType(jointId, b3_revoluteJoint)
    base.revoluteJoint.pointee.maxMotorTorque = maxForce
}

/// Get the revolute joint maximum motor torque, usually in newton-meters
public func b3RevoluteJoint_GetMaxMotorTorque(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_revoluteJoint)
    return base.revoluteJoint.pointee.maxMotorTorque
}

/// Get the revolute joint current motor torque, usually in newton-meters
public func b3RevoluteJoint_GetMotorTorque(_ jointId: b3JointId) -> Float {
    let world = b3GetWorld(Int32(jointId.world0))
    let base = b3GetJointSimCheckType(jointId, b3_revoluteJoint)
    return world.pointee.inv_h * base.revoluteJoint.pointee.motorImpulse
}

func b3GetRevoluteJointForce(_ world: UnsafeMutablePointer<b3World>, _ base: UnsafeMutablePointer<b3JointSim>) -> b3Vec3 {
    let force = b3MulSV(world.pointee.inv_h, base.revoluteJoint.pointee.linearImpulse)
    return force
}

func b3GetRevoluteJointTorque(_ world: UnsafeMutablePointer<b3World>, _ base: UnsafeMutablePointer<b3JointSim>) -> b3Vec3 {
    let joint = base.revoluteJoint

    let axialImpulse = joint.pointee.springImpulse + joint.pointee.motorImpulse + joint.pointee.lowerImpulse - joint.pointee.upperImpulse
    var angularImpulse = b3Add(
        b3MulSV(joint.pointee.perpImpulse.x, joint.pointee.perpAxisX), b3MulSV(joint.pointee.perpImpulse.y, joint.pointee.perpAxisY)
    )
    angularImpulse = b3MulAdd(angularImpulse, axialImpulse, joint.pointee.rotationAxisZ)

    return b3MulSV(world.pointee.inv_h, angularImpulse)
}

func b3PrepareRevoluteJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>) {
    B3_ASSERT(base.pointee.type == b3_revoluteJoint)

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

    let joint = base.revoluteJoint
    joint.pointee.indexA = bodyA.pointee.setIndex == b3_awakeSet ? localIndexA : B3_NULL_INDEX
    joint.pointee.indexB = bodyB.pointee.setIndex == b3_awakeSet ? localIndexB : B3_NULL_INDEX

    // Compute joint anchor frames with world space rotation, relative to center of mass
    // Avoid round-off here as much as possible.
    // b3Vec3 pf = (xf.p - c) + rot(xf.q, f.p)
    // pf = xf.p - (xf.p + rot(xf.q, lc)) + rot(xf.q, f.p)
    // pf = rot(xf.q, f.p - lc)
    joint.pointee.frameA.q = b3MulQuat(bodySimA.pointee.transform.q, base.pointee.localFrameA.q)
    joint.pointee.frameA.p = b3RotateVector(bodySimA.pointee.transform.q, b3Sub(base.pointee.localFrameA.p, bodySimA.pointee.localCenter))
    joint.pointee.frameB.q = b3MulQuat(bodySimB.pointee.transform.q, base.pointee.localFrameB.q)
    joint.pointee.frameB.p = b3RotateVector(bodySimB.pointee.transform.q, b3Sub(base.pointee.localFrameB.p, bodySimB.pointee.localCenter))

    joint.pointee.deltaCenter = b3SubPos(bodySimB.pointee.center, bodySimA.pointee.center)

    do {
        // Rotation axis is the z-axis of body A.
        let rotationAxisZ = b3RotateVector(joint.pointee.frameA.q, b3Vec3_axisZ)
        let k = b3Dot(rotationAxisZ, b3MulMV(invInertiaSum, rotationAxisZ))
        joint.pointee.axialMass = k > 0.0 ? 1.0 / k : 0.0
        joint.pointee.rotationAxisZ = rotationAxisZ
    }

    var quatB = joint.pointee.frameB.q
    if b3DotQuat(joint.pointee.frameA.q, quatB) < 0.0 {
        quatB = b3NegateQuat(quatB)
    }

    let relQ = b3InvMulQuat(joint.pointee.frameA.q, quatB)

    do {
        // These are needed for warm starting
        joint.pointee.perpAxisX = b3MulSV(
            0.5, b3RotateVector(joint.pointee.frameA.q, b3Add(b3MulSV(relQ.s, b3Vec3_axisX), b3Cross(relQ.v, b3Vec3_axisX)))
        )
        joint.pointee.perpAxisY = b3MulSV(
            0.5, b3RotateVector(joint.pointee.frameA.q, b3Add(b3MulSV(relQ.s, b3Vec3_axisY), b3Cross(relQ.v, b3Vec3_axisY)))
        )
    }

    joint.pointee.springSoftness = b3MakeSoft(joint.pointee.hertz, joint.pointee.dampingRatio, context.pointee.h)

    if context.pointee.enableWarmStarting == false {
        joint.pointee.linearImpulse = b3Vec3_zero
        joint.pointee.perpImpulse = b3Vec2(x: 0.0, y: 0.0)
        joint.pointee.motorImpulse = 0.0
        joint.pointee.springImpulse = 0.0
        joint.pointee.lowerImpulse = 0.0
        joint.pointee.upperImpulse = 0.0
    } else if base.pointee.fixedRotation {
        joint.pointee.perpImpulse = b3Vec2(x: 0.0, y: 0.0)
        joint.pointee.motorImpulse = 0.0
        joint.pointee.springImpulse = 0.0
        joint.pointee.lowerImpulse = 0.0
        joint.pointee.upperImpulse = 0.0
    }
}

func b3WarmStartRevoluteJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>) {
    B3_ASSERT(base.pointee.type == b3_revoluteJoint)

    let mA = base.pointee.invMassA
    let mB = base.pointee.invMassB
    let iA = base.pointee.invIA
    let iB = base.pointee.invIB

    // dummy state for static bodies
    var dummyState = b3_identityBodyState

    withUnsafeMutablePointer(to: &dummyState) { dummyState in
        let joint = base.revoluteJoint

        let stateA = joint.pointee.indexA == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexA)
        let stateB = joint.pointee.indexB == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexB)

        var vA = stateA.pointee.linearVelocity
        var wA = stateA.pointee.angularVelocity
        var vB = stateB.pointee.linearVelocity
        var wB = stateB.pointee.angularVelocity

        let rA = b3RotateVector(stateA.pointee.deltaRotation, joint.pointee.frameA.p)
        let rB = b3RotateVector(stateB.pointee.deltaRotation, joint.pointee.frameB.p)

        let axialImpulse = joint.pointee.springImpulse + joint.pointee.motorImpulse + joint.pointee.lowerImpulse - joint.pointee.upperImpulse
        var angularImpulse = b3Add(
            b3MulSV(joint.pointee.perpImpulse.x, joint.pointee.perpAxisX), b3MulSV(joint.pointee.perpImpulse.y, joint.pointee.perpAxisY)
        )
        angularImpulse = b3MulAdd(angularImpulse, axialImpulse, joint.pointee.rotationAxisZ)

        vA = b3MulSub(vA, mA, joint.pointee.linearImpulse)
        wA = b3Sub(wA, b3MulMV(iA, b3Add(b3Cross(rA, joint.pointee.linearImpulse), angularImpulse)))

        vB = b3MulAdd(vB, mB, joint.pointee.linearImpulse)
        wB = b3Add(wB, b3MulMV(iB, b3Add(b3Cross(rB, joint.pointee.linearImpulse), angularImpulse)))

        if (stateA.pointee.flags & b3_dynamicFlag) != 0 {
            stateA.pointee.linearVelocity = vA
            stateA.pointee.angularVelocity = wA
        }

        if (stateB.pointee.flags & b3_dynamicFlag) != 0 {
            stateB.pointee.linearVelocity = vB
            stateB.pointee.angularVelocity = wB
        }
    }
}

func b3SolveRevoluteJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>, _ useBias: Bool) {
    let mA = base.pointee.invMassA
    let mB = base.pointee.invMassB
    let iA = base.pointee.invIA
    let iB = base.pointee.invIB

    // dummy state for static bodies
    var dummyState = b3_identityBodyState

    withUnsafeMutablePointer(to: &dummyState) { dummyState in
        let joint = base.revoluteJoint
        let stateA = joint.pointee.indexA == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexA)
        let stateB = joint.pointee.indexB == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexB)

        var vA = stateA.pointee.linearVelocity
        var wA = stateA.pointee.angularVelocity
        var vB = stateB.pointee.linearVelocity
        var wB = stateB.pointee.angularVelocity

        let fixedRotation = base.pointee.fixedRotation
        let quatA = b3MulQuat(stateA.pointee.deltaRotation, joint.pointee.frameA.q)
        var quatB = b3MulQuat(stateB.pointee.deltaRotation, joint.pointee.frameB.q)

        if b3DotQuat(quatA, quatB) < 0.0 {
            // this keeps the rotation angle in the range [-pi, pi]
            quatB = b3NegateQuat(quatB)
        }

        let relQ = b3InvMulQuat(quatA, quatB)

        if fixedRotation == false && (joint.pointee.enableSpring || joint.pointee.enableMotor || joint.pointee.enableLimit) {
            let axis = joint.pointee.rotationAxisZ
            let gA = b3MulMV(iA, axis)
            let gB = b3MulMV(iB, axis)
            let k = b3Dot(axis, b3Add(gA, gB))
            var axialCdot = b3Dot(b3Sub(wB, wA), axis)
            var axialImpulse: Float = 0.0

            // Solve spring
            if joint.pointee.enableSpring {
                // Get the substep relative rotation
                let targetAngle = joint.pointee.targetAngle
                let angle = b3GetTwistAngle(relQ)
                let c = b3UnwindAngle(angle - targetAngle)

                let bias = joint.pointee.springSoftness.biasRate * c
                let massScale = joint.pointee.springSoftness.massScale
                let impulseScale = joint.pointee.springSoftness.impulseScale

                let deltaImpulse = -massScale * joint.pointee.axialMass * (axialCdot + bias) - impulseScale * joint.pointee.springImpulse
                joint.pointee.springImpulse += deltaImpulse

                axialCdot += k * deltaImpulse
                axialImpulse += deltaImpulse
            }

            if joint.pointee.enableMotor {
                let cdot = axialCdot - joint.pointee.motorSpeed
                let oldImpulse = joint.pointee.motorImpulse
                let maxImpulse = joint.pointee.maxMotorTorque * context.pointee.h
                let deltaImpulse = b3ClampFloat(-joint.pointee.axialMass * cdot, -maxImpulse - oldImpulse, maxImpulse - oldImpulse)
                joint.pointee.motorImpulse = oldImpulse + deltaImpulse

                axialCdot += k * deltaImpulse
                axialImpulse += deltaImpulse
            }

            if joint.pointee.enableLimit {
                let angle = b3GetTwistAngle(relQ)

                // todo does an updated twist axis help?

                // Lower limit
                do {
                    let c = angle - joint.pointee.lowerAngle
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

                    let oldImpulse = joint.pointee.lowerImpulse
                    let deltaImpulse = b3MaxFloat(
                        -massScale * joint.pointee.axialMass * (axialCdot + bias) - impulseScale * oldImpulse, -oldImpulse
                    )
                    joint.pointee.lowerImpulse = oldImpulse + deltaImpulse

                    axialCdot += k * deltaImpulse
                    axialImpulse += deltaImpulse
                }

                // Upper limit
                do {
                    let c = joint.pointee.upperAngle - angle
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
                    let cdot = -axialCdot
                    let oldImpulse = joint.pointee.upperImpulse
                    let deltaImpulse = b3MaxFloat(
                        -massScale * joint.pointee.axialMass * (cdot + bias) - impulseScale * oldImpulse, -oldImpulse
                    )
                    joint.pointee.upperImpulse = oldImpulse + deltaImpulse

                    // sign flipped on applied impulse
                    axialImpulse -= deltaImpulse
                }
            }

            wA = b3MulSub(wA, axialImpulse, gA)
            wB = b3MulAdd(wB, axialImpulse, gB)
        }

        // Collinearity constraint
        if fixedRotation == false {
            var bias = b3Vec2(x: 0.0, y: 0.0)
            var massScale: Float = 1.0
            var impulseScale: Float = 0.0

            if useBias {
                let c = b3Vec2(x: relQ.v.x, y: relQ.v.y)
                bias = b3MulSV2(base.pointee.constraintSoftness.biasRate, c)
                massScale = base.pointee.constraintSoftness.massScale
                impulseScale = base.pointee.constraintSoftness.impulseScale
            }

            // Collinearity constraint as 2-by-2
            let perpAxisX = b3MulSV(0.5, b3RotateVector(quatA, b3Add(b3MulSV(relQ.s, b3Vec3_axisX), b3Cross(relQ.v, b3Vec3_axisX))))
            let perpAxisY = b3MulSV(0.5, b3RotateVector(quatA, b3Add(b3MulSV(relQ.s, b3Vec3_axisY), b3Cross(relQ.v, b3Vec3_axisY))))
            joint.pointee.perpAxisX = perpAxisX
            joint.pointee.perpAxisY = perpAxisY

            let invInertiaSum = b3AddMM(iA, iB)
            let kxx = b3Dot(perpAxisX, b3MulMV(invInertiaSum, perpAxisX))
            let kyy = b3Dot(perpAxisY, b3MulMV(invInertiaSum, perpAxisY))
            let kxy = b3Dot(perpAxisX, b3MulMV(invInertiaSum, perpAxisY))

            let k = b3Matrix2(cx: b3Vec2(x: kxx, y: kxy), cy: b3Vec2(x: kxy, y: kyy))

            let wRel = b3Sub(wB, wA)
            let cdot = b3Vec2(x: b3Dot(wRel, perpAxisX), y: b3Dot(wRel, perpAxisY))
            let oldImpulse = joint.pointee.perpImpulse
            let solution = b3Solve2(k, b3Add2(cdot, bias))
            let deltaImpulse = b3Sub2(b3MulSV2(-massScale, solution), b3MulSV2(impulseScale, oldImpulse))
            joint.pointee.perpImpulse = b3Add2(joint.pointee.perpImpulse, deltaImpulse)

            let angularImpulse = b3Add(b3MulSV(deltaImpulse.x, perpAxisX), b3MulSV(deltaImpulse.y, perpAxisY))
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

                let separation = b3Add(b3Add(b3Sub(dcB, dcA), b3Sub(rB, rA)), joint.pointee.deltaCenter)

                bias = b3MulSV(base.pointee.constraintSoftness.biasRate, separation)
                massScale = base.pointee.constraintSoftness.massScale
                impulseScale = base.pointee.constraintSoftness.impulseScale
            }

            let b = b3SolvePointConstraint(mA, mB, base.pointee.invIA, base.pointee.invIB, rA, rB, b3Add(cdot, bias))

            let impulse = b3Sub(b3MulSV(-massScale, b), b3MulSV(impulseScale, joint.pointee.linearImpulse))
            joint.pointee.linearImpulse = b3Add(joint.pointee.linearImpulse, impulse)

            vA = b3MulSub(vA, mA, impulse)
            wA = b3Sub(wA, b3MulMV(iA, b3Cross(rA, impulse)))
            vB = b3MulAdd(vB, mB, impulse)
            wB = b3Add(wB, b3MulMV(iB, b3Cross(rB, impulse)))
        }

        if (stateA.pointee.flags & b3_dynamicFlag) != 0 {
            stateA.pointee.linearVelocity = vA
            stateA.pointee.angularVelocity = wA
        }

        if (stateB.pointee.flags & b3_dynamicFlag) != 0 {
            stateB.pointee.linearVelocity = vB
            stateB.pointee.angularVelocity = wB
        }
    }
}

func b3DrawRevoluteJoint(
    _ draw: UnsafeMutablePointer<b3DebugDraw>, _ base: UnsafeMutablePointer<b3JointSim>, _ transformA: b3WorldTransform,
    _ transformB: b3WorldTransform, _ scale: Float
) {
    let frameA = b3MulWorldTransforms(transformA, base.pointee.localFrameA)

    let length1: Float = 0.1 * scale
    draw.pointee.DrawSegmentFcn!(
        frameA.p, b3OffsetPos(frameA.p, b3MulSV(length1, b3RotateVector(frameA.q, b3Vec3_axisX))), b3_colorRed, draw.pointee.context
    )
    draw.pointee.DrawSegmentFcn!(
        frameA.p, b3OffsetPos(frameA.p, b3MulSV(length1, b3RotateVector(frameA.q, b3Vec3_axisY))), b3_colorGreen, draw.pointee.context
    )
    draw.pointee.DrawSegmentFcn!(
        frameA.p, b3OffsetPos(frameA.p, b3MulSV(length1, b3RotateVector(frameA.q, b3Vec3_axisZ))), b3_colorBlue, draw.pointee.context
    )

    let frameB = b3MulWorldTransforms(transformB, base.pointee.localFrameB)

    let joint = base.revoluteJoint
    let kSliceCount: Int32 = 16

    // Twist limit
    if joint.pointee.enableLimit {
        let quatA = frameA.q
        var quatB = frameB.q

        if b3DotQuat(quatA, quatB) < 0.0 {
            // this keeps the twist angle in the range [-pi, pi]
            quatB = b3NegateQuat(quatB)
        }

        let relQ = b3InvMulQuat(quatA, quatB)

        let wedgeRadius: Float = 0.2 * scale
        for index in 0 ..< kSliceCount {
            let t1 = Float(index + 0) / Float(kSliceCount)
            let alpha1 = (1.0 - t1) * joint.pointee.lowerAngle + t1 * joint.pointee.upperAngle
            let t2 = Float(index + 1) / Float(kSliceCount)
            let alpha2 = (1.0 - t2) * joint.pointee.lowerAngle + t2 * joint.pointee.upperAngle

            let vertex1 = b3Vec3(x: wedgeRadius * b3Cos(alpha1), y: wedgeRadius * b3Sin(alpha1), z: 0.0)
            let vertex2 = b3Vec3(x: wedgeRadius * b3Cos(alpha2), y: wedgeRadius * b3Sin(alpha2), z: 0.0)

            if index == 0 {
                draw.pointee.DrawSegmentFcn!(frameA.p, b3TransformWorldPoint(frameA, vertex1), b3_colorCyan, draw.pointee.context)
            }

            if index == kSliceCount - 1 {
                draw.pointee.DrawSegmentFcn!(b3TransformWorldPoint(frameA, vertex2), frameA.p, b3_colorCyan, draw.pointee.context)
            }
            draw.pointee.DrawSegmentFcn!(
                b3TransformWorldPoint(frameA, vertex1), b3TransformWorldPoint(frameA, vertex2), b3_colorCyan, draw.pointee.context
            )
        }

        let twistAngle = b3GetTwistAngle(relQ)
        let p2 = b3Vec3(x: wedgeRadius * b3Cos(twistAngle), y: wedgeRadius * b3Sin(twistAngle), z: 0.0)
        draw.pointee.DrawSegmentFcn!(frameA.p, b3TransformWorldPoint(frameA, p2), b3_colorYellow, draw.pointee.context)
    }
}
