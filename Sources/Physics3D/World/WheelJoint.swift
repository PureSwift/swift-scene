//
//  WheelJoint.swift
//  Physics3D
//
//  Box3D's wheel_joint.c (lines 1-1159): the wheel joint's public API, its
//  force and torque, and its prepare, warm start, solve and draw functions.
//  `b3WheelJoint_Dump` is compiled out in Box3D (`#if 0`). Recording
//  (`B3_REC`) is left out.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//

/// Enable/disable the wheel joint suspension spring
public func b3WheelJoint_EnableSuspension(_ jointId: b3JointId, _ enableSpring: Bool) {
    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)

    if enableSpring != joint.wheelJoint.pointee.enableSuspensionSpring {
        joint.wheelJoint.pointee.enableSuspensionSpring = enableSpring
        joint.wheelJoint.pointee.suspensionSpringImpulse = 0.0
    }
}

/// Is the wheel joint suspension spring enabled?
public func b3WheelJoint_IsSuspensionEnabled(_ jointId: b3JointId) -> Bool {
    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    return joint.wheelJoint.pointee.enableSuspensionSpring
}

/// Set the wheel joint suspension stiffness in Hertz
public func b3WheelJoint_SetSuspensionHertz(_ jointId: b3JointId, _ hertz: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(hertz)) else { return }

    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    joint.wheelJoint.pointee.suspensionHertz = hertz
}

/// Get the wheel joint suspension stiffness in Hertz
public func b3WheelJoint_GetSuspensionHertz(_ jointId: b3JointId) -> Float {
    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    return joint.wheelJoint.pointee.suspensionHertz
}

/// Set the wheel joint suspension damping ratio, non-dimensional
public func b3WheelJoint_SetSuspensionDampingRatio(_ jointId: b3JointId, _ dampingRatio: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(dampingRatio)) else { return }

    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    joint.wheelJoint.pointee.suspensionDampingRatio = dampingRatio
}

/// Get the wheel joint suspension damping ratio, non-dimensional
public func b3WheelJoint_GetSuspensionDampingRatio(_ jointId: b3JointId) -> Float {
    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    return joint.wheelJoint.pointee.suspensionDampingRatio
}

/// Enable/disable the wheel joint suspension limit
public func b3WheelJoint_EnableSuspensionLimit(_ jointId: b3JointId, _ enableLimit: Bool) {
    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    if joint.wheelJoint.pointee.enableSuspensionLimit != enableLimit {
        joint.wheelJoint.pointee.lowerSuspensionImpulse = 0.0
        joint.wheelJoint.pointee.upperSuspensionImpulse = 0.0
        joint.wheelJoint.pointee.enableSuspensionLimit = enableLimit
    }
}

/// Is the wheel joint suspension limit enabled?
public func b3WheelJoint_IsSuspensionLimitEnabled(_ jointId: b3JointId) -> Bool {
    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    return joint.wheelJoint.pointee.enableSuspensionLimit
}

/// Get the wheel joint lower suspension limit
public func b3WheelJoint_GetLowerSuspensionLimit(_ jointId: b3JointId) -> Float {
    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    return joint.wheelJoint.pointee.lowerSuspensionLimit
}

/// Get the wheel joint upper suspension limit
public func b3WheelJoint_GetUpperSuspensionLimit(_ jointId: b3JointId) -> Float {
    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    return joint.wheelJoint.pointee.upperSuspensionLimit
}

/// Set the wheel joint suspension limits
public func b3WheelJoint_SetSuspensionLimits(_ jointId: b3JointId, _ lower: Float, _ upper: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(lower)) else { return }
    guard B3_CHECK_INPUT(b3IsValidFloat(upper)) else { return }
    guard B3_CHECK_INPUT(lower <= upper) else { return }

    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    if lower != joint.wheelJoint.pointee.lowerSuspensionLimit || upper != joint.wheelJoint.pointee.upperSuspensionLimit {
        joint.wheelJoint.pointee.lowerSuspensionLimit = lower
        joint.wheelJoint.pointee.upperSuspensionLimit = upper
        joint.wheelJoint.pointee.lowerSuspensionImpulse = 0.0
        joint.wheelJoint.pointee.upperSuspensionImpulse = 0.0
    }
}

/// Enable/disable the wheel joint spin motor
public func b3WheelJoint_EnableSpinMotor(_ jointId: b3JointId, _ enableMotor: Bool) {
    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    if joint.wheelJoint.pointee.enableSpinMotor != enableMotor {
        joint.wheelJoint.pointee.spinImpulse = 0.0
        joint.wheelJoint.pointee.enableSpinMotor = enableMotor
    }
}

/// Is the wheel joint spin motor enabled?
public func b3WheelJoint_IsSpinMotorEnabled(_ jointId: b3JointId) -> Bool {
    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    return joint.wheelJoint.pointee.enableSpinMotor
}

/// Set the wheel joint spin motor speed in radians per second
public func b3WheelJoint_SetSpinMotorSpeed(_ jointId: b3JointId, _ motorSpeed: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(motorSpeed)) else { return }

    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    joint.wheelJoint.pointee.spinSpeed = motorSpeed
}

/// Get the wheel joint spin motor speed in radians per second
public func b3WheelJoint_GetSpinMotorSpeed(_ jointId: b3JointId) -> Float {
    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    return joint.wheelJoint.pointee.spinSpeed
}

/// Set the wheel joint maximum spin motor torque, usually in newton-meters
public func b3WheelJoint_SetMaxSpinTorque(_ jointId: b3JointId, _ torque: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(torque)) else { return }

    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    joint.wheelJoint.pointee.maxSpinTorque = torque
}

/// Get the wheel joint maximum spin motor torque, usually in newton-meters
public func b3WheelJoint_GetMaxSpinTorque(_ jointId: b3JointId) -> Float {
    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    return joint.wheelJoint.pointee.maxSpinTorque
}

/// Enable/disable the wheel joint steering
public func b3WheelJoint_EnableSteering(_ jointId: b3JointId, _ flag: Bool) {
    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    if joint.wheelJoint.pointee.enableSteering != flag {
        joint.wheelJoint.pointee.angularImpulse = b3Vec2(x: 0.0, y: 0.0)
        joint.wheelJoint.pointee.steeringSpringImpulse = 0.0
        joint.wheelJoint.pointee.lowerSteeringImpulse = 0.0
        joint.wheelJoint.pointee.upperSteeringImpulse = 0.0
        joint.wheelJoint.pointee.enableSteering = flag
    }
}

/// Is the wheel joint steering enabled?
public func b3WheelJoint_IsSteeringEnabled(_ jointId: b3JointId) -> Bool {
    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    return joint.wheelJoint.pointee.enableSteering
}

/// Set the wheel joint steering stiffness in Hertz
public func b3WheelJoint_SetSteeringHertz(_ jointId: b3JointId, _ hertz: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(hertz)) else { return }

    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    joint.wheelJoint.pointee.steeringHertz = hertz
}

/// Get the wheel joint steering stiffness in Hertz
public func b3WheelJoint_GetSteeringHertz(_ jointId: b3JointId) -> Float {
    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    return joint.wheelJoint.pointee.steeringHertz
}

/// Set the wheel joint steering damping ratio, non-dimensional
public func b3WheelJoint_SetSteeringDampingRatio(_ jointId: b3JointId, _ dampingRatio: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(dampingRatio)) else { return }

    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    joint.wheelJoint.pointee.steeringDampingRatio = dampingRatio
}

/// Get the wheel joint steering damping ratio, non-dimensional
public func b3WheelJoint_GetSteeringDampingRatio(_ jointId: b3JointId) -> Float {
    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    return joint.wheelJoint.pointee.steeringDampingRatio
}

/// Set the wheel joint maximum steering torque, usually in newton-meters
public func b3WheelJoint_SetMaxSteeringTorque(_ jointId: b3JointId, _ maxTorque: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(maxTorque)) else { return }

    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    joint.wheelJoint.pointee.maxSteeringTorque = maxTorque
}

/// Get the wheel joint maximum steering torque, usually in newton-meters
public func b3WheelJoint_GetMaxSteeringTorque(_ jointId: b3JointId) -> Float {
    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    return joint.wheelJoint.pointee.maxSteeringTorque
}

/// Enable/disable the wheel joint steering limit
public func b3WheelJoint_EnableSteeringLimit(_ jointId: b3JointId, _ flag: Bool) {
    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    if joint.wheelJoint.pointee.enableSteeringLimit != flag {
        joint.wheelJoint.pointee.lowerSteeringImpulse = 0.0
        joint.wheelJoint.pointee.upperSteeringImpulse = 0.0
        joint.wheelJoint.pointee.enableSteeringLimit = flag
    }
}

/// Is the wheel joint steering limit enabled?
public func b3WheelJoint_IsSteeringLimitEnabled(_ jointId: b3JointId) -> Bool {
    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    return joint.wheelJoint.pointee.enableSteeringLimit
}

/// Get the wheel joint lower steering limit in radians
public func b3WheelJoint_GetLowerSteeringLimit(_ jointId: b3JointId) -> Float {
    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    return joint.wheelJoint.pointee.lowerSteeringLimit
}

/// Get the wheel joint upper steering limit in radians
public func b3WheelJoint_GetUpperSteeringLimit(_ jointId: b3JointId) -> Float {
    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    return joint.wheelJoint.pointee.upperSteeringLimit
}

/// Set the wheel joint steering limits in radians
public func b3WheelJoint_SetSteeringLimits(_ jointId: b3JointId, _ lowerRadians: Float, _ upperRadians: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(lowerRadians)) else { return }
    guard B3_CHECK_INPUT(b3IsValidFloat(upperRadians)) else { return }
    guard B3_CHECK_INPUT(lowerRadians <= upperRadians) else { return }

    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    joint.wheelJoint.pointee.lowerSteeringLimit = lowerRadians
    joint.wheelJoint.pointee.upperSteeringLimit = upperRadians
}

/// Set the wheel joint target steering angle in radians
public func b3WheelJoint_SetTargetSteeringAngle(_ jointId: b3JointId, _ radians: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(radians)) else { return }

    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    joint.wheelJoint.pointee.targetSteeringAngle = radians
}

/// Get the wheel joint target steering angle in radians
public func b3WheelJoint_GetTargetSteeringAngle(_ jointId: b3JointId) -> Float {
    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    return joint.wheelJoint.pointee.targetSteeringAngle
}

/// Get the wheel joint current spin speed in radians per second
public func b3WheelJoint_GetSpinSpeed(_ jointId: b3JointId) -> Float {
    let world = b3GetWorld(Int32(jointId.world0))
    let base = b3GetJointSimCheckType(jointId, b3_wheelJoint)

    let idA = base.pointee.bodyIdA
    let idB = base.pointee.bodyIdB

    let bodyA = b3Array_Get(world.pointee.bodies, idA)
    let bodyB = b3Array_Get(world.pointee.bodies, idB)

    let setB = b3GetSolverSet(world, bodyB.pointee.setIndex)
    let localIndexB = bodyB.pointee.localIndex
    let bodySimB = b3Array_Get(setB.pointee.bodySims, localIndexB)

    let quatB = b3MulQuat(bodySimB.pointee.transform.q, base.pointee.localFrameB.q)
    let spinAxis = b3RotateVector(quatB, b3Vec3_axisZ)

    var wA = b3Vec3_zero
    if let stateA = b3GetBodyState(world, bodyA) {
        wA = stateA.pointee.angularVelocity
    }

    var wB = b3Vec3_zero
    if let stateB = b3GetBodyState(world, bodyB) {
        wB = stateB.pointee.angularVelocity
    }

    let speed = b3Dot(b3Sub(wB, wA), spinAxis)
    return speed
}

/// Get the wheel joint current spin torque, usually in newton-meters
public func b3WheelJoint_GetSpinTorque(_ jointId: b3JointId) -> Float {
    let world = b3GetWorld(Int32(jointId.world0))
    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    return world.pointee.inv_h * joint.wheelJoint.pointee.spinImpulse
}

/// Get the wheel joint current steering angle in radians
public func b3WheelJoint_GetSteeringAngle(_ jointId: b3JointId) -> Float {
    let world = b3GetWorld(Int32(jointId.world0))
    let base = b3GetJointSimCheckType(jointId, b3_wheelJoint)

    let idA = base.pointee.bodyIdA
    let idB = base.pointee.bodyIdB

    let bodyA = b3Array_Get(world.pointee.bodies, idA)
    let bodyB = b3Array_Get(world.pointee.bodies, idB)

    let setA = b3GetSolverSet(world, bodyA.pointee.setIndex)
    let setB = b3GetSolverSet(world, bodyB.pointee.setIndex)

    let localIndexA = bodyA.pointee.localIndex
    let localIndexB = bodyB.pointee.localIndex

    let bodySimA = b3Array_Get(setA.pointee.bodySims, localIndexA)
    let bodySimB = b3Array_Get(setB.pointee.bodySims, localIndexB)

    let quatA = b3MulQuat(bodySimA.pointee.transform.q, base.pointee.localFrameA.q)
    let quatB = b3MulQuat(bodySimB.pointee.transform.q, base.pointee.localFrameB.q)

    let matrixA = b3MakeMatrixFromQuat(quatA)
    let matrixB = b3MakeMatrixFromQuat(quatB)

    // Twist around x-axis
    let cs = b3Dot(matrixB.cz, matrixA.cz)
    let ss = -b3Dot(matrixB.cz, matrixA.cy)

    return b3Atan2(ss, cs)
}

/// Get the wheel joint current steering torque, usually in newton-meters
public func b3WheelJoint_GetSteeringTorque(_ jointId: b3JointId) -> Float {
    let world = b3GetWorld(Int32(jointId.world0))
    let joint = b3GetJointSimCheckType(jointId, b3_wheelJoint)
    return world.pointee.inv_h * joint.wheelJoint.pointee.steeringSpringImpulse
}

func b3GetWheelJointForce(_ world: UnsafeMutablePointer<b3World>, _ base: UnsafeMutablePointer<b3JointSim>) -> b3Vec3 {
    let transformA = b3GetBodyTransform(world, base.pointee.bodyIdA)
    let joint = base.wheelJoint

    // impulse in joint space
    let impulse = b3Vec3(
        x: joint.pointee.suspensionSpringImpulse + joint.pointee.lowerSuspensionImpulse - joint.pointee.upperSuspensionImpulse,
        y: joint.pointee.linearImpulse.x,
        z: joint.pointee.linearImpulse.y
    )

    // convert impulse to force
    var force = b3MulSV(world.pointee.inv_h, impulse)

    // convert to body space
    force = b3RotateVector(base.pointee.localFrameA.q, force)

    // convert to world space
    force = b3RotateVector(transformA.q, force)
    return force
}

func b3GetWheelJointTorque(_ world: UnsafeMutablePointer<b3World>, _ base: UnsafeMutablePointer<b3JointSim>) -> b3Vec3 {
    B3_ASSERT(base.pointee.type == b3_wheelJoint)

    let joint = base.wheelJoint

    let transformA = b3GetBodyTransform(world, base.pointee.bodyIdA)
    let transformB = b3GetBodyTransform(world, base.pointee.bodyIdB)
    let quatA = b3MulQuat(transformA.q, base.pointee.localFrameA.q)
    var quatB = b3MulQuat(transformB.q, base.pointee.localFrameB.q)
    if b3DotQuat(quatA, quatB) < 0.0 {
        quatB = b3NegateQuat(quatB)
    }

    let matrixA = b3MakeMatrixFromQuat(quatA)
    let matrixB = b3MakeMatrixFromQuat(quatB)
    let spinAxis = matrixB.cz

    let impulse: b3Vec3
    if joint.pointee.enableSteering {
        let cs = b3Dot(matrixB.cz, matrixA.cz)
        let ss = -b3Dot(matrixB.cz, matrixA.cy)
        var den = cs * cs + ss * ss
        den = den > 0.0 ? 1.0 / den : 0.0
        let steeringAxis = b3MulSV(den, b3Cross(matrixB.cz, b3Sub(b3MulSV(-cs, matrixA.cy), b3MulSV(ss, matrixA.cz))))

        let perpAxis = b3Cross(spinAxis, matrixA.cx)
        let steeringImpulse = joint.pointee.steeringSpringImpulse + joint.pointee.lowerSteeringImpulse - joint.pointee.upperSteeringImpulse
        impulse = b3Blend3(joint.pointee.angularImpulse.x, perpAxis, joint.pointee.spinImpulse, spinAxis, steeringImpulse, steeringAxis)
    } else {
        let relQ = b3InvMulQuat(quatA, quatB)
        let perpAxisX = b3MulSV(0.5, b3RotateVector(quatA, b3Add(b3MulSV(relQ.s, b3Vec3_axisX), b3Cross(relQ.v, b3Vec3_axisX))))
        let perpAxisY = b3MulSV(0.5, b3RotateVector(quatA, b3Add(b3MulSV(relQ.s, b3Vec3_axisY), b3Cross(relQ.v, b3Vec3_axisY))))
        impulse = b3Blend3(joint.pointee.angularImpulse.x, perpAxisX, joint.pointee.angularImpulse.y, perpAxisY, joint.pointee.spinImpulse, spinAxis)
    }

    return b3MulSV(world.pointee.inv_h, impulse)
}

// See constraints.pdf

func b3PrepareWheelJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>) {
    B3_ASSERT(base.pointee.type == b3_wheelJoint)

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

    let joint = base.wheelJoint

    joint.pointee.indexA = bodyA.pointee.setIndex == b3_awakeSet ? localIndexA : B3_NULL_INDEX
    joint.pointee.indexB = bodyB.pointee.setIndex == b3_awakeSet ? localIndexB : B3_NULL_INDEX

    // Compute joint anchor frames with world space rotation, relative to center of mass
    joint.pointee.frameA.q = b3MulQuat(bodySimA.pointee.transform.q, base.pointee.localFrameA.q)
    joint.pointee.frameA.p = b3RotateVector(bodySimA.pointee.transform.q, b3Sub(base.pointee.localFrameA.p, bodySimA.pointee.localCenter))
    joint.pointee.frameB.q = b3MulQuat(bodySimB.pointee.transform.q, base.pointee.localFrameB.q)
    joint.pointee.frameB.p = b3RotateVector(bodySimB.pointee.transform.q, b3Sub(base.pointee.localFrameB.p, bodySimB.pointee.localCenter))

    // Compute the initial center delta. Incremental position updates are relative to this.
    joint.pointee.deltaCenter = b3SubPos(bodySimB.pointee.center, bodySimA.pointee.center)

    let rA = joint.pointee.frameA.p
    let rB = joint.pointee.frameB.p

    let matrixA = b3MakeMatrixFromQuat(joint.pointee.frameA.q)
    let matrixB = b3MakeMatrixFromQuat(joint.pointee.frameB.q)

    // todo use fresh effective masses in the sub-step to avoid divergence like I saw for the prismatic joint

    do {
        let suspensionAxis = matrixA.cx
        let rAn = b3Cross(rA, suspensionAxis)
        let rBn = b3Cross(rB, suspensionAxis)

        let k = base.pointee.invMassA + base.pointee.invMassB + b3Dot(rAn, b3MulMV(base.pointee.invIA, rAn))
            + b3Dot(rBn, b3MulMV(base.pointee.invIB, rBn))
        joint.pointee.suspensionMass = k > 0.0 ? 1.0 / k : 0.0
    }

    joint.pointee.suspensionSoftness = b3MakeSoft(joint.pointee.suspensionHertz, joint.pointee.suspensionDampingRatio, context.pointee.h)
    joint.pointee.steeringSoftness = b3MakeSoft(joint.pointee.steeringHertz, joint.pointee.steeringDampingRatio, context.pointee.h)

    do {
        // Rotation axis is the z-axis of body A.
        let spinAxis = matrixB.cz
        let k = b3Dot(spinAxis, b3MulMV(invInertiaSum, spinAxis))
        joint.pointee.spinMass = k > 0.0 ? 1.0 / k : 0.0
    }

    do {
        // Twist constraint around x-axis
        let cs = b3Dot(matrixB.cz, matrixA.cz)
        let ss = -b3Dot(matrixB.cz, matrixA.cy)
        var den = cs * cs + ss * ss
        den = den > 0.0 ? 1.0 / den : 0.0
        let steeringAxis = b3MulSV(den, b3Cross(matrixB.cz, b3Sub(b3MulSV(-cs, matrixA.cy), b3MulSV(ss, matrixA.cz))))

        let k = b3Dot(steeringAxis, b3MulMV(invInertiaSum, steeringAxis))
        joint.pointee.steeringMass = k > 0.0 ? 1.0 / k : 0.0
    }

    if context.pointee.enableWarmStarting == false {
        joint.pointee.linearImpulse = b3Vec2(x: 0.0, y: 0.0)
        joint.pointee.angularImpulse = b3Vec2(x: 0.0, y: 0.0)
        joint.pointee.spinImpulse = 0.0
        joint.pointee.suspensionSpringImpulse = 0.0
        joint.pointee.lowerSuspensionImpulse = 0.0
        joint.pointee.upperSuspensionImpulse = 0.0
        joint.pointee.steeringSpringImpulse = 0.0
        joint.pointee.lowerSteeringImpulse = 0.0
        joint.pointee.upperSteeringImpulse = 0.0
    } else if base.pointee.fixedRotation {
        joint.pointee.angularImpulse = b3Vec2(x: 0.0, y: 0.0)
        joint.pointee.spinImpulse = 0.0
        joint.pointee.steeringSpringImpulse = 0.0
        joint.pointee.lowerSteeringImpulse = 0.0
        joint.pointee.upperSteeringImpulse = 0.0
    }
}

func b3WarmStartWheelJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>) {
    B3_ASSERT(base.pointee.type == b3_wheelJoint)

    let mA = base.pointee.invMassA
    let mB = base.pointee.invMassB
    let iA = base.pointee.invIA
    let iB = base.pointee.invIB

    // dummy state for static bodies
    var dummyState = b3_identityBodyState

    let joint = base.wheelJoint

    withUnsafeMutablePointer(to: &dummyState) { dummyState in
        let stateA = joint.pointee.indexA == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexA)
        let stateB = joint.pointee.indexB == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexB)

        let rA = b3RotateVector(stateA.pointee.deltaRotation, joint.pointee.frameA.p)
        let rB = b3RotateVector(stateB.pointee.deltaRotation, joint.pointee.frameB.p)

        let d = b3Add(b3Add(b3Sub(stateB.pointee.deltaPosition, stateA.pointee.deltaPosition), joint.pointee.deltaCenter), b3Sub(rB, rA))

        let quatA = b3MulQuat(stateA.pointee.deltaRotation, joint.pointee.frameA.q)
        var quatB = b3MulQuat(stateB.pointee.deltaRotation, joint.pointee.frameB.q)
        if b3DotQuat(quatA, quatB) < 0.0 {
            // this keeps the rotation angle in the range [-pi, pi]
            quatB = b3NegateQuat(quatB)
        }

        let matrixA = b3MakeMatrixFromQuat(quatA)
        let matrixB = b3MakeMatrixFromQuat(quatB)

        let sAx = b3Cross(b3Add(d, rA), matrixA.cx)
        let sBx = b3Cross(rB, matrixA.cx)
        let sAy = b3Cross(b3Add(d, rA), matrixA.cy)
        let sBy = b3Cross(rB, matrixA.cy)
        let sAz = b3Cross(b3Add(d, rA), matrixA.cz)
        let sBz = b3Cross(rB, matrixA.cz)

        let suspensionImpulse = joint.pointee.suspensionSpringImpulse + joint.pointee.lowerSuspensionImpulse - joint.pointee.upperSuspensionImpulse

        let linearImpulseY = joint.pointee.linearImpulse.x
        let linearImpulseZ = joint.pointee.linearImpulse.y
        let angularImpulseX = joint.pointee.angularImpulse.x
        let angularImpulseY = joint.pointee.angularImpulse.y

        let linearImpulse = b3Blend3(suspensionImpulse, matrixA.cx, linearImpulseY, matrixA.cy, linearImpulseZ, matrixA.cz)
        let angularImpulseA = b3Blend3(suspensionImpulse, sAx, linearImpulseY, sAy, linearImpulseZ, sAz)
        let angularImpulseB = b3Blend3(suspensionImpulse, sBx, linearImpulseY, sBy, linearImpulseZ, sBz)
        let angularImpulse: b3Vec3

        let spinAxis = matrixB.cz

        if joint.pointee.enableSteering {
            // Twist constraint around x-axis
            let cs = b3Dot(matrixB.cz, matrixA.cz)
            let ss = -b3Dot(matrixB.cz, matrixA.cy)
            var den = cs * cs + ss * ss
            den = den > 0.0 ? 1.0 / den : 0.0
            let steeringAxis = b3MulSV(den, b3Cross(matrixB.cz, b3Sub(b3MulSV(-cs, matrixA.cy), b3MulSV(ss, matrixA.cz))))

            let perpAxis = b3Cross(spinAxis, matrixA.cx)
            let steeringImpulse = joint.pointee.steeringSpringImpulse + joint.pointee.lowerSteeringImpulse - joint.pointee.upperSteeringImpulse
            angularImpulse = b3Blend3(angularImpulseX, perpAxis, joint.pointee.spinImpulse, spinAxis, steeringImpulse, steeringAxis)
        } else {
            let relQ = b3InvMulQuat(quatA, quatB)
            let perpAxisX = b3MulSV(0.5, b3RotateVector(quatA, b3Add(b3MulSV(relQ.s, b3Vec3_axisX), b3Cross(relQ.v, b3Vec3_axisX))))
            let perpAxisY = b3MulSV(0.5, b3RotateVector(quatA, b3Add(b3MulSV(relQ.s, b3Vec3_axisY), b3Cross(relQ.v, b3Vec3_axisY))))
            angularImpulse = b3Blend3(angularImpulseX, perpAxisX, angularImpulseY, perpAxisY, joint.pointee.spinImpulse, spinAxis)
        }

        if (stateA.pointee.flags & b3_dynamicFlag) != 0 {
            stateA.pointee.linearVelocity = b3MulSub(stateA.pointee.linearVelocity, mA, linearImpulse)
            stateA.pointee.angularVelocity = b3Sub(stateA.pointee.angularVelocity, b3MulMV(iA, b3Add(angularImpulseA, angularImpulse)))
        }

        if (stateB.pointee.flags & b3_dynamicFlag) != 0 {
            stateB.pointee.linearVelocity = b3MulAdd(stateB.pointee.linearVelocity, mB, linearImpulse)
            stateB.pointee.angularVelocity = b3Add(stateB.pointee.angularVelocity, b3MulMV(iB, b3Add(angularImpulseB, angularImpulse)))
        }
    }
}

func b3SolveWheelJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>, _ useBias: Bool) {
    B3_ASSERT(base.pointee.type == b3_wheelJoint)

    let mA = base.pointee.invMassA
    let mB = base.pointee.invMassB
    let iA = base.pointee.invIA
    let iB = base.pointee.invIB

    // dummy state for static bodies
    var dummyState = b3_identityBodyState

    let joint = base.wheelJoint

    withUnsafeMutablePointer(to: &dummyState) { dummyState in
        let stateA = joint.pointee.indexA == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexA)
        let stateB = joint.pointee.indexB == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexB)

        var vA = stateA.pointee.linearVelocity
        var wA = stateA.pointee.angularVelocity
        var vB = stateB.pointee.linearVelocity
        var wB = stateB.pointee.angularVelocity

        let fixedRotation = base.pointee.fixedRotation

        // current anchors
        let rA = b3RotateVector(stateA.pointee.deltaRotation, joint.pointee.frameA.p)
        let rB = b3RotateVector(stateB.pointee.deltaRotation, joint.pointee.frameB.p)

        let quatA = b3MulQuat(stateA.pointee.deltaRotation, joint.pointee.frameA.q)
        var quatB = b3MulQuat(stateB.pointee.deltaRotation, joint.pointee.frameB.q)

        if b3DotQuat(quatA, quatB) < 0.0 {
            // this keeps the rotation angle in the range [-pi, pi]
            quatB = b3NegateQuat(quatB)
        }

        let relQ = b3InvMulQuat(quatA, quatB)
        let matrixA = b3MakeMatrixFromQuat(quatA)
        let matrixB = b3MakeMatrixFromQuat(quatB)

        // b3Vec3 spinAxis = b3RotateVector( quatB, b3Vec3_axisZ );

        let d = b3Add(b3Add(b3Sub(stateB.pointee.deltaPosition, stateA.pointee.deltaPosition), joint.pointee.deltaCenter), b3Sub(rB, rA))
        let sAx = b3Cross(b3Add(d, rA), matrixA.cx)
        let sBx = b3Cross(rB, matrixA.cx)
        let sAy = b3Cross(b3Add(d, rA), matrixA.cy)
        let sBy = b3Cross(rB, matrixA.cy)
        let sAz = b3Cross(b3Add(d, rA), matrixA.cz)
        let sBz = b3Cross(rB, matrixA.cz)

        let translation = b3Dot(matrixA.cx, d)

        // Steering param ib = cz_b, ia = cz_a, ja = -cy_a
        let cs = b3Dot(matrixB.cz, matrixA.cz)
        let ss = -b3Dot(matrixB.cz, matrixA.cy)
        var den = cs * cs + ss * ss
        den = den > 0.0 ? 1.0 / den : 0.0
        let steeringAxis = b3MulSV(den, b3Cross(matrixB.cz, b3Sub(b3MulSV(-cs, matrixA.cy), b3MulSV(ss, matrixA.cz))))

        // motor constraint
        if joint.pointee.enableSpinMotor && fixedRotation == false {
            let spinAxis = matrixB.cz
            let cdot = b3Dot(b3Sub(wB, wA), spinAxis) - joint.pointee.spinSpeed
            var impulse = -joint.pointee.spinMass * cdot
            let oldImpulse = joint.pointee.spinImpulse
            let maxImpulse = context.pointee.h * joint.pointee.maxSpinTorque
            joint.pointee.spinImpulse = b3ClampFloat(joint.pointee.spinImpulse + impulse, -maxImpulse, maxImpulse)
            impulse = joint.pointee.spinImpulse - oldImpulse

            wA = b3Sub(wA, b3MulMV(iA, b3MulSV(impulse, spinAxis)))
            wB = b3Add(wB, b3MulMV(iB, b3MulSV(impulse, spinAxis)))
        }

        // suspension
        if joint.pointee.enableSuspensionSpring {
            // This is a real spring and should be applied even during relax
            let c = translation
            let bias = joint.pointee.suspensionSoftness.biasRate * c
            let massScale = joint.pointee.suspensionSoftness.massScale
            let impulseScale = joint.pointee.suspensionSoftness.impulseScale

            let cdot = b3Dot(matrixA.cx, b3Sub(vB, vA)) + b3Dot(sBx, wB) - b3Dot(sAx, wA)
            let impulse = -massScale * joint.pointee.suspensionMass * (cdot + bias) - impulseScale * joint.pointee.suspensionSpringImpulse
            joint.pointee.suspensionSpringImpulse += impulse

            let linearImpulse = b3MulSV(impulse, matrixA.cx)
            let angularImpulseA = b3MulSV(impulse, sAx)
            let angularImpulseB = b3MulSV(impulse, sBx)

            vA = b3MulSub(vA, mA, linearImpulse)
            wA = b3Sub(wA, b3MulMV(iA, angularImpulseA))
            vB = b3MulAdd(vB, mB, linearImpulse)
            wB = b3Add(wB, b3MulMV(iB, angularImpulseB))
        }

        // steering
        if joint.pointee.enableSteering && fixedRotation == false {
            let steeringAngle = b3Atan2(ss, cs)

            do {
                // This is a real spring and should be applied even during relax
                let c = b3UnwindAngle(steeringAngle - joint.pointee.targetSteeringAngle)
                let bias = joint.pointee.steeringSoftness.biasRate * c
                let massScale = joint.pointee.steeringSoftness.massScale
                let impulseScale = joint.pointee.steeringSoftness.impulseScale

                let cdot = b3Dot(steeringAxis, b3Sub(wB, wA))
                let oldImpulse = joint.pointee.steeringSpringImpulse
                var impulse = -massScale * joint.pointee.steeringMass * (cdot + bias) - impulseScale * oldImpulse
                let maxImpulse = context.pointee.h * joint.pointee.maxSteeringTorque
                joint.pointee.steeringSpringImpulse = b3ClampFloat(oldImpulse + impulse, -maxImpulse, maxImpulse)
                impulse = joint.pointee.steeringSpringImpulse - oldImpulse

                wA = b3Sub(wA, b3MulMV(iA, b3MulSV(impulse, steeringAxis)))
                wB = b3Add(wB, b3MulMV(iB, b3MulSV(impulse, steeringAxis)))
            }

            if joint.pointee.enableSteeringLimit {
                // Lower limit
                do {
                    let c = steeringAngle - joint.pointee.lowerSteeringLimit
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

                    let cdot = b3Dot(steeringAxis, b3Sub(wB, wA))
                    let oldImpulse = joint.pointee.lowerSteeringImpulse
                    var impulse = -massScale * joint.pointee.steeringMass * (cdot + bias) - impulseScale * oldImpulse
                    joint.pointee.lowerSteeringImpulse = b3MaxFloat(oldImpulse + impulse, 0.0)
                    impulse = joint.pointee.lowerSteeringImpulse - oldImpulse

                    wA = b3Sub(wA, b3MulMV(iA, b3MulSV(impulse, steeringAxis)))
                    wB = b3Add(wB, b3MulMV(iB, b3MulSV(impulse, steeringAxis)))
                }

                // Upper limit
                // Note: signs are flipped to keep c positive when the constraint is satisfied.
                // This also keeps the impulse positive when the limit is active.
                do {
                    // sign flipped
                    let c = joint.pointee.upperSteeringLimit - steeringAngle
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

                    // sign flipped on cdot
                    let cdot = b3Dot(steeringAxis, b3Sub(wA, wB))
                    let oldImpulse = joint.pointee.upperSteeringImpulse
                    var impulse = -massScale * joint.pointee.steeringMass * (cdot + bias) - impulseScale * oldImpulse
                    joint.pointee.upperSteeringImpulse = b3MaxFloat(oldImpulse + impulse, 0.0)
                    impulse = joint.pointee.upperSteeringImpulse - oldImpulse

                    // sign flipped on applied impulse
                    wA = b3Add(wA, b3MulMV(iA, b3MulSV(impulse, steeringAxis)))
                    wB = b3Sub(wB, b3MulMV(iB, b3MulSV(impulse, steeringAxis)))
                }
            }
        }

        if joint.pointee.enableSuspensionLimit {
            // Lower limit
            do {
                let c = translation - joint.pointee.lowerSuspensionLimit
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

                let cdot = b3Dot(matrixA.cx, b3Sub(vB, vA)) + b3Dot(sBx, wB) - b3Dot(sAx, wA)
                var impulse = -massScale * joint.pointee.suspensionMass * (cdot + bias) - impulseScale * joint.pointee.lowerSuspensionImpulse
                let oldImpulse = joint.pointee.lowerSuspensionImpulse
                joint.pointee.lowerSuspensionImpulse = b3MaxFloat(oldImpulse + impulse, 0.0)
                impulse = joint.pointee.lowerSuspensionImpulse - oldImpulse

                let linearImpulse = b3MulSV(impulse, matrixA.cx)
                let angularImpulseA = b3MulSV(impulse, sAx)
                let angularImpulseB = b3MulSV(impulse, sBx)

                vA = b3MulSub(vA, mA, linearImpulse)
                wA = b3Sub(wA, b3MulMV(iA, angularImpulseA))
                vB = b3MulAdd(vB, mB, linearImpulse)
                wB = b3Add(wB, b3MulMV(iB, angularImpulseB))
            }

            // Upper limit
            // Note: signs are flipped to keep c positive when the constraint is satisfied.
            // This also keeps the impulse positive when the limit is active.
            do {
                // sign flipped
                let c = joint.pointee.upperSuspensionLimit - translation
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

                // sign flipped on cdot
                let cdot = b3Dot(matrixA.cx, b3Sub(vA, vB)) + b3Dot(sAx, wA) - b3Dot(sBx, wB)
                var impulse = -massScale * joint.pointee.suspensionMass * (cdot + bias) - impulseScale * joint.pointee.upperSuspensionImpulse
                let oldImpulse = joint.pointee.upperSuspensionImpulse
                joint.pointee.upperSuspensionImpulse = b3MaxFloat(oldImpulse + impulse, 0.0)
                impulse = joint.pointee.upperSuspensionImpulse - oldImpulse

                let linearImpulse = b3MulSV(impulse, matrixA.cx)
                let angularImpulseA = b3MulSV(impulse, sAx)
                let angularImpulseB = b3MulSV(impulse, sBx)

                // sign flipped on applied impulse
                vA = b3MulAdd(vA, mA, linearImpulse)
                wA = b3Add(wA, b3MulMV(iA, angularImpulseA))
                vB = b3MulSub(vB, mB, linearImpulse)
                wB = b3Sub(wB, b3MulMV(iB, angularImpulseB))
            }
        }

        // Collinearity constraint
        if fixedRotation == false {
            if joint.pointee.enableSteering == true {
                var bias: Float = 0.0
                var massScale: Float = 1.0
                var impulseScale: Float = 0.0
                if useBias {
                    let c = b3Dot(matrixA.cx, matrixB.cz)

                    bias = base.pointee.constraintSoftness.biasRate * c
                    massScale = base.pointee.constraintSoftness.massScale
                    impulseScale = base.pointee.constraintSoftness.impulseScale
                }

                let u = b3Cross(matrixB.cz, matrixA.cx)
                let cdot = b3Dot(b3Sub(wB, wA), u)

                let invInertiaSum = b3AddMM(iA, iB)
                let k = b3Dot(u, b3MulMV(invInertiaSum, u))
                let perpMass: Float = k > 0.0 ? 1.0 / k : 0.0

                let deltaImpulse = -massScale * perpMass * (cdot + bias) - impulseScale * joint.pointee.angularImpulse.x
                joint.pointee.angularImpulse.x += deltaImpulse

                wA = b3MulSub(wA, deltaImpulse, b3MulMV(iA, u))
                wB = b3MulAdd(wB, deltaImpulse, b3MulMV(iB, u))
            } else {
                var bias = b3Vec2(x: 0.0, y: 0.0)
                var massScale: Float = 1.0
                var impulseScale: Float = 0.0

                if useBias {
                    let c = b3Vec2(x: relQ.v.x, y: relQ.v.y)
                    bias = b3Vec2(x: base.pointee.constraintSoftness.biasRate * c.x, y: base.pointee.constraintSoftness.biasRate * c.y)
                    massScale = base.pointee.constraintSoftness.massScale
                    impulseScale = base.pointee.constraintSoftness.impulseScale
                }

                // Collinearity constraint as 2-by-2
                let perpAxisX = b3MulSV(0.5, b3RotateVector(quatA, b3Add(b3MulSV(relQ.s, b3Vec3_axisX), b3Cross(relQ.v, b3Vec3_axisX))))
                let perpAxisY = b3MulSV(0.5, b3RotateVector(quatA, b3Add(b3MulSV(relQ.s, b3Vec3_axisY), b3Cross(relQ.v, b3Vec3_axisY))))

                let invInertiaSum = b3AddMM(iA, iB)
                let kxx = b3Dot(perpAxisX, b3MulMV(invInertiaSum, perpAxisX))
                let kyy = b3Dot(perpAxisY, b3MulMV(invInertiaSum, perpAxisY))
                let kxy = b3Dot(perpAxisX, b3MulMV(invInertiaSum, perpAxisY))

                let k = b3Matrix2(cx: b3Vec2(x: kxx, y: kxy), cy: b3Vec2(x: kxy, y: kyy))

                let wRel = b3Sub(wB, wA)
                let cdot = b3Vec2(x: b3Dot(wRel, perpAxisX), y: b3Dot(wRel, perpAxisY))
                let oldImpulse = joint.pointee.angularImpulse
                let cdotPlusBias = b3Vec2(x: cdot.x + bias.x, y: cdot.y + bias.y)
                let sol = b3Solve2(k, cdotPlusBias)
                let deltaImpulse = b3Vec2(
                    x: -massScale * sol.x - impulseScale * oldImpulse.x,
                    y: -massScale * sol.y - impulseScale * oldImpulse.y
                )
                joint.pointee.angularImpulse = b3Vec2(x: oldImpulse.x + deltaImpulse.x, y: oldImpulse.y + deltaImpulse.y)

                let angularImpulse = b3Blend2(deltaImpulse.x, perpAxisX, deltaImpulse.y, perpAxisY)
                wA = b3Sub(wA, b3MulMV(iA, angularImpulse))
                wB = b3Add(wB, b3MulMV(iB, angularImpulse))
            }
        }

        // Solve point-to-line constraint
        do {
            let perpY = matrixA.cy
            let perpZ = matrixA.cz

            var bias = b3Vec2(x: 0.0, y: 0.0)
            var massScale: Float = 1.0
            var impulseScale: Float = 0.0
            if useBias {
                let c = b3Vec2(x: b3Dot(perpY, d), y: b3Dot(perpZ, d))
                bias = b3Vec2(x: base.pointee.constraintSoftness.biasRate * c.x, y: base.pointee.constraintSoftness.biasRate * c.y)
                massScale = base.pointee.constraintSoftness.massScale
                impulseScale = base.pointee.constraintSoftness.impulseScale
            }

            let vRel = b3Sub(b3Sub(b3Add(vB, b3Cross(wB, rB)), vA), b3Cross(wA, b3Add(rA, d)))
            let cdot = b3Vec2(x: b3Dot(perpY, vRel), y: b3Dot(perpZ, vRel))

            //// K = [(1/m1 + 1/m2) * eye(2) - skew(r1) * invI1 * skew(r1) - skew(r2) * invI2 * skew(r2)]
            ///// Jx = [-perpX, -cross(d + rA, perpX), perpX, cross(rB, perpX)]

            let kyy = mA + mB + b3Dot(sAy, b3MulMV(iA, sAy)) + b3Dot(sBy, b3MulMV(iB, sBy))
            let kyz = b3Dot(sAy, b3MulMV(iA, sAz)) + b3Dot(sBy, b3MulMV(iB, sBz))
            let kzz = mA + mB + b3Dot(sAz, b3MulMV(iA, sAz)) + b3Dot(sBz, b3MulMV(iB, sBz))

            let k = b3Matrix2(cx: b3Vec2(x: kyy, y: kyz), cy: b3Vec2(x: kyz, y: kzz))

            let oldImpulse = joint.pointee.linearImpulse
            let cdotPlusBias = b3Vec2(x: cdot.x + bias.x, y: cdot.y + bias.y)
            let sol = b3Solve2(k, cdotPlusBias)
            let deltaImpulse = b3Vec2(
                x: -massScale * sol.x - impulseScale * oldImpulse.x,
                y: -massScale * sol.y - impulseScale * oldImpulse.y
            )
            joint.pointee.linearImpulse = b3Vec2(x: oldImpulse.x + deltaImpulse.x, y: oldImpulse.y + deltaImpulse.y)

            let linearImpulse = b3Blend2(deltaImpulse.x, perpY, deltaImpulse.y, perpZ)

            vA = b3MulSub(vA, mA, linearImpulse)
            wA = b3Sub(wA, b3MulMV(iA, b3Blend2(deltaImpulse.x, sAy, deltaImpulse.y, sAz)))
            vB = b3MulAdd(vB, mB, linearImpulse)
            wB = b3Add(wB, b3MulMV(iB, b3Blend2(deltaImpulse.x, sBy, deltaImpulse.y, sBz)))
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

func b3DrawWheelJoint(
    _ draw: UnsafeMutablePointer<b3DebugDraw>, _ base: UnsafeMutablePointer<b3JointSim>, _ transformA: b3WorldTransform,
    _ transformB: b3WorldTransform, _ scale: Float
) {
    B3_ASSERT(base.pointee.type == b3_wheelJoint)

    let joint = base.wheelJoint

    let frameA = b3MulWorldTransforms(transformA, base.pointee.localFrameA)
    let frameB = b3MulWorldTransforms(transformB, base.pointee.localFrameB)

    let matrixA = b3MakeMatrixFromQuat(frameA.q)
    let matrixB = b3MakeMatrixFromQuat(frameB.q)

    draw.pointee.DrawSegmentFcn!(frameA.p, frameB.p, b3_colorBlue, draw.pointee.context)

    if joint.pointee.enableSuspensionLimit {
        let lower = b3OffsetPos(frameA.p, b3MulSV(joint.pointee.lowerSuspensionLimit, matrixA.cx))
        let upper = b3OffsetPos(frameA.p, b3MulSV(joint.pointee.upperSuspensionLimit, matrixA.cx))
        let perp = matrixA.cy
        draw.pointee.DrawSegmentFcn!(lower, upper, b3_colorGray, draw.pointee.context)
        draw.pointee.DrawSegmentFcn!(
            b3OffsetPos(lower, b3MulSV(-0.1 * scale, perp)), b3OffsetPos(lower, b3MulSV(0.1 * scale, perp)), b3_colorGreen,
            draw.pointee.context
        )
        draw.pointee.DrawSegmentFcn!(
            b3OffsetPos(upper, b3MulSV(-0.1 * scale, perp)), b3OffsetPos(upper, b3MulSV(0.1 * scale, perp)), b3_colorRed,
            draw.pointee.context
        )
    } else {
        draw.pointee.DrawSegmentFcn!(
            b3OffsetPos(frameA.p, b3MulSV(-1.0 * scale, matrixA.cx)), b3OffsetPos(frameA.p, b3MulSV(1.0 * scale, matrixA.cx)),
            b3_colorGray, draw.pointee.context
        )
    }

    if joint.pointee.enableSteering && joint.pointee.enableSteeringLimit {
        // b3Quat quatA = frameA.q;
        // b3Quat quatB = frameB.q;

        // if ( b3DotQuat( quatA, quatB ) < 0.0f )
        //{
        //	// this keeps the twist angle in the range [-pi, pi]
        //	quatB = -quatB;
        // }

        // b3Quat relQ = b3InvMulQuat( quatA, quatB );

        let frame = b3WorldTransform(p: frameB.p, q: frameA.q)

        let radius: Float = 0.5 * scale
        let sliceCount: Int32 = 16
        let lower = joint.pointee.lowerSteeringLimit
        let upper = joint.pointee.upperSteeringLimit

        var cs = b3ComputeCosSin(lower)
        let delta = b3ComputeCosSin((upper - lower) / Float(sliceCount))
        var vertex1 = b3TransformWorldPoint(frame, b3Vec3(x: 0.0, y: -radius * cs.sine, z: radius * cs.cosine))

        var index: Int32 = 0
        while index < sliceCount {
            defer { index += 1 }
            let cosine = delta.cosine * cs.cosine - delta.sine * cs.sine
            let sine = delta.sine * cs.cosine + delta.cosine * cs.sine
            cs.cosine = cosine
            cs.sine = sine

            let vertex2 = b3TransformWorldPoint(frame, b3Vec3(x: 0.0, y: -radius * cs.sine, z: radius * cs.cosine))

            if index == 0 {
                draw.pointee.DrawSegmentFcn!(frame.p, vertex1, b3_colorCyan, draw.pointee.context)
            }

            if index == sliceCount - 1 {
                draw.pointee.DrawSegmentFcn!(vertex2, frame.p, b3_colorCyan, draw.pointee.context)
            }
            draw.pointee.DrawSegmentFcn!(vertex1, vertex2, b3_colorCyan, draw.pointee.context)

            vertex1 = vertex2
        }
    }

    draw.pointee.DrawSegmentFcn!(
        b3OffsetPos(frameB.p, b3MulSV(-0.5 * scale, matrixB.cz)), b3OffsetPos(frameB.p, b3MulSV(0.5 * scale, matrixB.cz)),
        b3_colorMagenta, draw.pointee.context
    )

    draw.pointee.DrawPointFcn!(frameA.p, 5.0, b3_colorGray, draw.pointee.context)
    draw.pointee.DrawPointFcn!(frameB.p, 5.0, b3_colorDimGray, draw.pointee.context)
}
