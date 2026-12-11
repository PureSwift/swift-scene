//
//  PrismaticJoint.swift
//  Physics3D
//
//  Box3D's prismatic_joint.c (lines 1-730): the prismatic joint's public API,
//  its force and torque, prepare, warm start and solve, and its debug draw.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  Recording (`B3_REC`) is left out, as everywhere in the port.
//

// Linear constraint (point-to-line)
// joint axis is along joint frame A local z-axis
// perpX and perpY are world vectors fixed in A
//
// d = pB - pA = xB + rB - xA - rA
// Cx = dot(perpX, d)
// Cy = dot(perpY, d)

// CdotX = dot(d, cross(wA, perpX)) + dot(perpX, vB + cross(wB, rB) - vA - cross(wA, rA))
//      = -dot(perpX, vA) - dot(cross(d + rA, perpX), wA) + dot(perpX, vB) + dot(cross(rB, perpX), vB)
// Jx = [-perpX, -cross(d + rA, perpX), perpX, cross(rB, perpX)]
// similar for perpY
//
// Simplification dropping dot(d, cross(wA, perpX)) (todo needs testing)
// CdotXs = dot(perpX, vB + cross(wB, rB) - vA - cross(wA, rA))
// Jxs = [-perpX, -cross(rA, perpX), perpX, cross(rB, perpX)]

// Motor/limit/spring linear constraint
// axis is the world joint axis fixed in A

// C = dot(axis, d)
// Cdot = dot(d, cross(wA, axis)) + dot(axis, vB + cross(wB, rB) - vA - cross(wA, rA))
// Cdot = -dot(axis, vA) - dot(cross(d + rA, axis), wA) + dot(axis, vB) + dot(cross(rB, axis), vB)
// J = [-axis -cross(d + rA, axis) axis cross(rB, axis)]
//
// Simplified (todo needs testing)
// Cdot = -dot(axis, vA) - dot(cross(rA, axis), wA) + dot(axis, vB) + dot(cross(rB, axis), vB)
// J = [-axis -cross(rA, axis) axis cross(rB, axis)]

// Predictive limit is applied even when the limit is not active.
// Prevents a constraint speed that can lead to a constraint error in one time step.
// Want C2 = C1 + h * Cdot >= 0
// Or:
// Cdot + C1/h >= 0
// I do not apply a negative constraint error because that is handled in position correction.
// So:
// Cdot + max(C1, 0)/h >= 0

/// Enable/disable a prismatic joint limit
public func b3PrismaticJoint_EnableLimit(_ jointId: b3JointId, _ enableLimit: Bool) {
    let base = b3GetJointSimCheckType(jointId, b3_prismaticJoint)
    if enableLimit != base.prismaticJoint.pointee.enableLimit {
        base.prismaticJoint.pointee.lowerImpulse = 0.0
        base.prismaticJoint.pointee.upperImpulse = 0.0
    }
    base.prismaticJoint.pointee.enableLimit = enableLimit
}

/// Is the prismatic joint limit enabled?
public func b3PrismaticJoint_IsLimitEnabled(_ jointId: b3JointId) -> Bool {
    let base = b3GetJointSimCheckType(jointId, b3_prismaticJoint)
    return base.prismaticJoint.pointee.enableLimit
}

/// Get the prismatic joint lower limit
public func b3PrismaticJoint_GetLowerLimit(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_prismaticJoint)
    return base.prismaticJoint.pointee.lowerTranslation
}

/// Get the prismatic joint upper limit
public func b3PrismaticJoint_GetUpperLimit(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_prismaticJoint)
    return base.prismaticJoint.pointee.upperTranslation
}

/// Set the prismatic joint limits
public func b3PrismaticJoint_SetLimits(_ jointId: b3JointId, _ lower: Float, _ upper: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(lower)) else { return }
    guard B3_CHECK_INPUT(b3IsValidFloat(upper)) else { return }

    let lowerAngle = b3MinFloat(lower, upper)
    let upperAngle = b3MaxFloat(lower, upper)

    let base = b3GetJointSimCheckType(jointId, b3_prismaticJoint)
    base.prismaticJoint.pointee.lowerTranslation = lowerAngle
    base.prismaticJoint.pointee.upperTranslation = upperAngle
}

/// Get the current joint translation, usually in meters.
public func b3PrismaticJoint_GetTranslation(_ jointId: b3JointId) -> Float {
    let world = b3GetWorld(Int32(jointId.world0))
    let base = b3GetJointSimCheckType(jointId, b3_prismaticJoint)
    let transformA = b3GetBodyTransform(world, base.pointee.bodyIdA)
    let transformB = b3GetBodyTransform(world, base.pointee.bodyIdB)

    var jointAxis = b3RotateVector(base.pointee.localFrameA.q, b3Vec3_axisX)
    jointAxis = b3RotateVector(transformA.q, jointAxis)

    let anchorA = b3RotateVector(transformA.q, base.pointee.localFrameA.p)
    let anchorB = b3RotateVector(transformB.q, base.pointee.localFrameB.p)
    let d = b3Add(b3SubPos(transformB.p, transformA.p), b3Sub(anchorB, anchorA))
    let translation = b3Dot(d, jointAxis)
    return translation
}

/// Enable/disable a prismatic joint spring
public func b3PrismaticJoint_EnableSpring(_ jointId: b3JointId, _ enableSpring: Bool) {
    let base = b3GetJointSimCheckType(jointId, b3_prismaticJoint)
    if enableSpring != base.prismaticJoint.pointee.enableSpring {
        base.prismaticJoint.pointee.springImpulse = 0.0
    }
    base.prismaticJoint.pointee.enableSpring = enableSpring
}

/// Is the prismatic joint spring enabled or not?
public func b3PrismaticJoint_IsSpringEnabled(_ jointId: b3JointId) -> Bool {
    let base = b3GetJointSimCheckType(jointId, b3_prismaticJoint)
    return base.prismaticJoint.pointee.enableSpring
}

/// Set the prismatic joint spring target translation, usually in meters
public func b3PrismaticJoint_SetTargetTranslation(_ jointId: b3JointId, _ targetTranslation: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(targetTranslation)) else { return }

    let base = b3GetJointSimCheckType(jointId, b3_prismaticJoint)
    base.prismaticJoint.pointee.targetTranslation = targetTranslation
}

/// Get the prismatic joint spring target translation, usually in meters
public func b3PrismaticJoint_GetTargetTranslation(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_prismaticJoint)
    return base.prismaticJoint.pointee.targetTranslation
}

/// Set the prismatic joint stiffness in Hertz.
public func b3PrismaticJoint_SetSpringHertz(_ jointId: b3JointId, _ hertz: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(hertz) && hertz >= 0.0) else { return }

    let base = b3GetJointSimCheckType(jointId, b3_prismaticJoint)
    base.prismaticJoint.pointee.hertz = hertz
}

/// Get the prismatic joint stiffness in Hertz
public func b3PrismaticJoint_GetSpringHertz(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_prismaticJoint)
    return base.prismaticJoint.pointee.hertz
}

/// Set the prismatic joint damping ratio (non-dimensional)
public func b3PrismaticJoint_SetSpringDampingRatio(_ jointId: b3JointId, _ dampingRatio: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(dampingRatio) && dampingRatio >= 0.0) else { return }

    let base = b3GetJointSimCheckType(jointId, b3_prismaticJoint)
    base.prismaticJoint.pointee.dampingRatio = dampingRatio
}

/// Get the prismatic spring damping ratio (non-dimensional)
public func b3PrismaticJoint_GetSpringDampingRatio(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_prismaticJoint)
    return base.prismaticJoint.pointee.dampingRatio
}

/// Enable/disable a prismatic joint motor
public func b3PrismaticJoint_EnableMotor(_ jointId: b3JointId, _ enableMotor: Bool) {
    let base = b3GetJointSimCheckType(jointId, b3_prismaticJoint)
    if enableMotor != base.prismaticJoint.pointee.enableMotor {
        base.prismaticJoint.pointee.motorImpulse = 0.0
    }
    base.prismaticJoint.pointee.enableMotor = enableMotor
}

/// Is the prismatic joint motor enabled?
public func b3PrismaticJoint_IsMotorEnabled(_ jointId: b3JointId) -> Bool {
    let base = b3GetJointSimCheckType(jointId, b3_prismaticJoint)
    return base.prismaticJoint.pointee.enableMotor
}

/// Set the prismatic joint motor speed, usually in meters per second
public func b3PrismaticJoint_SetMotorSpeed(_ jointId: b3JointId, _ motorSpeed: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(motorSpeed)) else { return }

    let base = b3GetJointSimCheckType(jointId, b3_prismaticJoint)
    base.prismaticJoint.pointee.motorSpeed = motorSpeed
}

/// Get the prismatic joint motor speed, usually in meters per second
public func b3PrismaticJoint_GetMotorSpeed(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_prismaticJoint)
    return base.prismaticJoint.pointee.motorSpeed
}

/// Set the prismatic joint maximum motor force, usually in newtons
public func b3PrismaticJoint_SetMaxMotorForce(_ jointId: b3JointId, _ maxForce: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(maxForce) && maxForce >= 0.0) else { return }

    let base = b3GetJointSimCheckType(jointId, b3_prismaticJoint)
    base.prismaticJoint.pointee.maxMotorForce = maxForce
}

/// Get the prismatic joint maximum motor force, usually in newtons
public func b3PrismaticJoint_GetMaxMotorForce(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_prismaticJoint)
    return base.prismaticJoint.pointee.maxMotorForce
}

/// Get the prismatic joint current motor force, usually in newtons
public func b3PrismaticJoint_GetMotorForce(_ jointId: b3JointId) -> Float {
    let world = b3GetWorld(Int32(jointId.world0))
    let base = b3GetJointSimCheckType(jointId, b3_prismaticJoint)
    return world.pointee.inv_h * base.prismaticJoint.pointee.motorImpulse
}

/// Get the current joint translation speed, usually in meters per second.
public func b3PrismaticJoint_GetSpeed(_ jointId: b3JointId) -> Float {
    let world = b3GetWorld(Int32(jointId.world0))
    let base = b3GetJointSimCheckType(jointId, b3_prismaticJoint)

    let bodyA = b3Array_Get(world.pointee.bodies, base.pointee.bodyIdA)
    let bodyB = b3Array_Get(world.pointee.bodies, base.pointee.bodyIdB)
    let bodySimA = b3GetBodySim(world, bodyA)
    let bodySimB = b3GetBodySim(world, bodyB)
    let stateA = b3GetBodyState(world, bodyA)
    let stateB = b3GetBodyState(world, bodyB)

    let qA = bodySimA.pointee.transform.q
    let qB = bodySimB.pointee.transform.q

    let axisA = b3RotateVector(qA, b3RotateVector(base.pointee.localFrameA.q, b3Vec3_axisX))
    let rA = b3RotateVector(qA, b3Sub(base.pointee.localFrameA.p, bodySimA.pointee.localCenter))
    let rB = b3RotateVector(qB, b3Sub(base.pointee.localFrameB.p, bodySimB.pointee.localCenter))

    // Difference the centers in double so the speed stays exact far from the origin.
    let d = b3Add(b3SubPos(bodySimB.pointee.center, bodySimA.pointee.center), b3Sub(rB, rA))

    let vA = stateA != nil ? stateA!.pointee.linearVelocity : b3Vec3_zero
    let vB = stateB != nil ? stateB!.pointee.linearVelocity : b3Vec3_zero
    let wA = stateA != nil ? stateA!.pointee.angularVelocity : b3Vec3_zero
    let wB = stateB != nil ? stateB!.pointee.angularVelocity : b3Vec3_zero

    let vRel = b3Sub(b3Add(vB, b3Cross(wB, rB)), b3Add(vA, b3Cross(wA, rA)))

    // The axis moves with body A, so account for its rotation.
    let speed = b3Dot(d, b3Cross(wA, axisA)) + b3Dot(axisA, vRel)
    return speed
}

func b3GetPrismaticJointForce(_ world: UnsafeMutablePointer<b3World>, _ base: UnsafeMutablePointer<b3JointSim>) -> b3Vec3 {
    let transformA = b3GetBodyTransform(world, base.pointee.bodyIdA)
    let joint = base.prismaticJoint

    // impulse in joint space
    let impulse = b3Vec3(
        x: joint.pointee.motorImpulse + joint.pointee.lowerImpulse - joint.pointee.upperImpulse + joint.pointee.springImpulse,
        y: joint.pointee.perpImpulse.x,
        z: joint.pointee.perpImpulse.y
    )

    // convert impulse to force
    var force = b3MulSV(world.pointee.inv_h, impulse)

    // convert to body space
    force = b3RotateVector(base.pointee.localFrameA.q, force)

    // convert to world space
    force = b3RotateVector(transformA.q, force)
    return force
}

func b3GetPrismaticJointTorque(_ world: UnsafeMutablePointer<b3World>, _ base: UnsafeMutablePointer<b3JointSim>) -> b3Vec3 {
    b3MulSV(world.pointee.inv_h, base.prismaticJoint.pointee.angularImpulse)
}

func b3PreparePrismaticJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>) {
    B3_ASSERT(base.pointee.type == b3_prismaticJoint)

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

    let joint = base.prismaticJoint
    joint.pointee.indexA = bodyA.pointee.setIndex == b3_awakeSet ? localIndexA : B3_NULL_INDEX
    joint.pointee.indexB = bodyB.pointee.setIndex == b3_awakeSet ? localIndexB : B3_NULL_INDEX

    // Compute joint anchor frames with world space rotation, relative to center of mass
    joint.pointee.frameA.q = b3MulQuat(bodySimA.pointee.transform.q, base.pointee.localFrameA.q)
    joint.pointee.frameA.p = b3RotateVector(bodySimA.pointee.transform.q, b3Sub(base.pointee.localFrameA.p, bodySimA.pointee.localCenter))
    joint.pointee.frameB.q = b3MulQuat(bodySimB.pointee.transform.q, base.pointee.localFrameB.q)
    joint.pointee.frameB.p = b3RotateVector(bodySimB.pointee.transform.q, b3Sub(base.pointee.localFrameB.p, bodySimB.pointee.localCenter))

    joint.pointee.deltaCenter = b3SubPos(bodySimB.pointee.center, bodySimA.pointee.center)
    joint.pointee.rotationMass = b3InvertMatrix(invInertiaSum)

    // Initial joint axes in world space
    let matrixA = b3MakeMatrixFromQuat(joint.pointee.frameA.q)
    joint.pointee.jointAxis = matrixA.cx
    joint.pointee.perpAxisY = matrixA.cy
    joint.pointee.perpAxisZ = matrixA.cz

    joint.pointee.springSoftness = b3MakeSoft(joint.pointee.hertz, joint.pointee.dampingRatio, context.pointee.h)

    if context.pointee.enableWarmStarting == false {
        joint.pointee.perpImpulse = b3Vec2(x: 0.0, y: 0.0)
        joint.pointee.angularImpulse = b3Vec3(x: 0.0, y: 0.0, z: 0.0)
        joint.pointee.motorImpulse = 0.0
        joint.pointee.springImpulse = 0.0
        joint.pointee.lowerImpulse = 0.0
        joint.pointee.upperImpulse = 0.0
    } else if base.pointee.fixedRotation {
        joint.pointee.angularImpulse = b3Vec3_zero
    }
}

func b3WarmStartPrismaticJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>) {
    B3_ASSERT(base.pointee.type == b3_prismaticJoint)

    let mA = base.pointee.invMassA
    let mB = base.pointee.invMassB
    let iA = base.pointee.invIA
    let iB = base.pointee.invIB

    // dummy state for static bodies
    var dummyState = b3_identityBodyState

    withUnsafeMutablePointer(to: &dummyState) { dummyState in
        let joint = base.prismaticJoint

        let stateA = joint.pointee.indexA == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexA)
        let stateB = joint.pointee.indexB == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexB)

        // todo make this code and the wheel joint more similar

        let rA = b3RotateVector(stateA.pointee.deltaRotation, joint.pointee.frameA.p)
        let rB = b3RotateVector(stateB.pointee.deltaRotation, joint.pointee.frameB.p)
        let d = b3Add(
            b3Add(b3Sub(stateB.pointee.deltaPosition, stateA.pointee.deltaPosition), joint.pointee.deltaCenter), b3Sub(rB, rA)
        )
        let jointAxis = b3RotateVector(stateA.pointee.deltaRotation, joint.pointee.jointAxis)
        let sAx = b3Cross(b3Add(rA, d), jointAxis)
        let sBx = b3Cross(rB, jointAxis)

        let perpY = b3RotateVector(stateA.pointee.deltaRotation, joint.pointee.perpAxisY)
        let perpZ = b3RotateVector(stateA.pointee.deltaRotation, joint.pointee.perpAxisZ)
        let sAy = b3Cross(b3Add(rA, d), perpY)
        let sBy = b3Cross(rB, perpY)
        let sAz = b3Cross(b3Add(rA, d), perpZ)
        let sBz = b3Cross(rB, perpZ)

        let axialImpulse = joint.pointee.springImpulse + joint.pointee.motorImpulse + joint.pointee.lowerImpulse - joint.pointee.upperImpulse
        let perpImpulse = joint.pointee.perpImpulse

        let P = b3Blend3(axialImpulse, jointAxis, perpImpulse.x, perpY, perpImpulse.y, perpZ)
        let LA = b3Add(b3Blend3(axialImpulse, sAx, perpImpulse.x, sAy, perpImpulse.y, sAz), joint.pointee.angularImpulse)
        let LB = b3Add(b3Blend3(axialImpulse, sBx, perpImpulse.x, sBy, perpImpulse.y, sBz), joint.pointee.angularImpulse)

        var vA = stateA.pointee.linearVelocity
        var wA = stateA.pointee.angularVelocity
        var vB = stateB.pointee.linearVelocity
        var wB = stateB.pointee.angularVelocity
        vA = b3MulSub(vA, mA, P)
        wA = b3Sub(wA, b3MulMV(iA, LA))
        vB = b3MulAdd(vB, mB, P)
        wB = b3Add(wB, b3MulMV(iB, LB))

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

func b3SolvePrismaticJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>, _ useBias: Bool) {
    let mA = base.pointee.invMassA
    let mB = base.pointee.invMassB
    let iA = base.pointee.invIA
    let iB = base.pointee.invIB

    // dummy state for static bodies
    var dummyState = b3_identityBodyState

    withUnsafeMutablePointer(to: &dummyState) { dummyState in
        let joint = base.prismaticJoint
        let stateA = joint.pointee.indexA == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexA)
        let stateB = joint.pointee.indexB == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexB)

        var vA = stateA.pointee.linearVelocity
        var wA = stateA.pointee.angularVelocity
        var vB = stateB.pointee.linearVelocity
        var wB = stateB.pointee.angularVelocity

        let fixedRotation = base.pointee.fixedRotation
        let rA = b3RotateVector(stateA.pointee.deltaRotation, joint.pointee.frameA.p)
        let rB = b3RotateVector(stateB.pointee.deltaRotation, joint.pointee.frameB.p)

        let dcA = stateA.pointee.deltaPosition
        let dcB = stateB.pointee.deltaPosition
        let d = b3Add(b3Add(b3Sub(dcB, dcA), joint.pointee.deltaCenter), b3Sub(rB, rA))

        let jointAxis = b3RotateVector(stateA.pointee.deltaRotation, joint.pointee.jointAxis)
        let sAx = b3Cross(b3Add(rA, d), jointAxis)
        let sBx = b3Cross(rB, jointAxis)
        let jointTranslation = b3Dot(d, jointAxis)
        let targetTranslation = joint.pointee.targetTranslation

        // The axial effective mass must be fresh to avoid divergence when the joint is stressed
        let ka = mA + mB + b3Dot(sAx, b3MulMV(iA, sAx)) + b3Dot(sBx, b3MulMV(iB, sBx))
        let axialMass: Float = ka > 0.0 ? 1.0 / ka : 0.0

        // Solve spring
        if joint.pointee.enableSpring {
            // Get the substep relative rotation
            let c = jointTranslation - targetTranslation

            let bias = joint.pointee.springSoftness.biasRate * c
            let massScale = joint.pointee.springSoftness.massScale
            let impulseScale = joint.pointee.springSoftness.impulseScale

            let vRel = b3Sub(b3Sub(b3Add(vB, b3Cross(wB, rB)), vA), b3Cross(wA, b3Add(rA, d)))
            let cdot = b3Dot(vRel, jointAxis)
            let deltaImpulse = -massScale * axialMass * (cdot + bias) - impulseScale * joint.pointee.springImpulse
            joint.pointee.springImpulse += deltaImpulse

            let P = b3MulSV(deltaImpulse, jointAxis)
            let LA = b3MulSV(deltaImpulse, sAx)
            let LB = b3MulSV(deltaImpulse, sBx)

            vA = b3MulSub(vA, mA, P)
            wA = b3Sub(wA, b3MulMV(iA, LA))
            vB = b3MulAdd(vB, mB, P)
            wB = b3Add(wB, b3MulMV(iB, LB))
        }

        if joint.pointee.enableMotor {
            let vRel = b3Sub(b3Sub(b3Add(vB, b3Cross(wB, rB)), vA), b3Cross(wA, b3Add(rA, d)))
            let cdot = b3Dot(vRel, jointAxis) - joint.pointee.motorSpeed

            var deltaImpulse = -axialMass * cdot
            var newImpulse = joint.pointee.motorImpulse + deltaImpulse
            let maxImpulse = joint.pointee.maxMotorForce * context.pointee.h
            newImpulse = b3ClampFloat(newImpulse, -maxImpulse, maxImpulse)
            deltaImpulse = newImpulse - joint.pointee.motorImpulse
            joint.pointee.motorImpulse = newImpulse

            let P = b3MulSV(deltaImpulse, jointAxis)
            let LA = b3MulSV(deltaImpulse, sAx)
            let LB = b3MulSV(deltaImpulse, sBx)

            vA = b3MulSub(vA, mA, P)
            wA = b3Sub(wA, b3MulMV(iA, LA))
            vB = b3MulAdd(vB, mB, P)
            wB = b3Add(wB, b3MulMV(iB, LB))
        }

        if joint.pointee.enableLimit {
            let speculativeDistance: Float = 0.25 * (joint.pointee.upperTranslation - joint.pointee.lowerTranslation)

            // Lower limit
            do {
                let C = jointTranslation - joint.pointee.lowerTranslation

                if C < speculativeDistance {
                    var bias: Float = 0.0
                    var massScale: Float = 1.0
                    var impulseScale: Float = 0.0
                    if C > 0.0 {
                        // speculation
                        bias = C * context.pointee.inv_h
                    } else if useBias {
                        bias = base.pointee.constraintSoftness.biasRate * C
                        massScale = base.pointee.constraintSoftness.massScale
                        impulseScale = base.pointee.constraintSoftness.impulseScale
                    }

                    let vRel = b3Sub(b3Sub(b3Add(vB, b3Cross(wB, rB)), vA), b3Cross(wA, b3Add(rA, d)))
                    let cdot = b3Dot(vRel, jointAxis)
                    let oldImpulse = joint.pointee.lowerImpulse
                    var deltaImpulse = -massScale * axialMass * (cdot + bias) - impulseScale * oldImpulse
                    joint.pointee.lowerImpulse = b3MaxFloat(oldImpulse + deltaImpulse, 0.0)
                    deltaImpulse = joint.pointee.lowerImpulse - oldImpulse

                    let P = b3MulSV(deltaImpulse, jointAxis)
                    let LA = b3MulSV(deltaImpulse, sAx)
                    let LB = b3MulSV(deltaImpulse, sBx)

                    vA = b3MulSub(vA, mA, P)
                    wA = b3Sub(wA, b3MulMV(iA, LA))
                    vB = b3MulAdd(vB, mB, P)
                    wB = b3Add(wB, b3MulMV(iB, LB))
                } else {
                    joint.pointee.lowerImpulse = 0.0
                }
            }

            // Upper limit
            do {
                let C = joint.pointee.upperTranslation - jointTranslation

                if C < speculativeDistance {
                    var bias: Float = 0.0
                    var massScale: Float = 1.0
                    var impulseScale: Float = 0.0
                    if C > 0.0 {
                        // speculation
                        bias = C * context.pointee.inv_h
                    } else if useBias {
                        bias = base.pointee.constraintSoftness.biasRate * C
                        massScale = base.pointee.constraintSoftness.massScale
                        impulseScale = base.pointee.constraintSoftness.impulseScale
                    }

                    // sign flipped on Cdot
                    let vRel = b3Sub(b3Sub(b3Add(vB, b3Cross(wB, rB)), vA), b3Cross(wA, b3Add(rA, d)))
                    let cdot = -b3Dot(vRel, jointAxis)
                    let oldImpulse = joint.pointee.upperImpulse
                    let deltaImpulse = -massScale * axialMass * (cdot + bias) - impulseScale * oldImpulse
                    joint.pointee.upperImpulse = b3MaxFloat(oldImpulse + deltaImpulse, 0.0)

                    // sign flipped on applied impulse
                    let negDeltaImpulse = oldImpulse - joint.pointee.upperImpulse
                    let P = b3MulSV(negDeltaImpulse, jointAxis)
                    let LA = b3MulSV(negDeltaImpulse, sAx)
                    let LB = b3MulSV(negDeltaImpulse, sBx)

                    vA = b3MulSub(vA, mA, P)
                    wA = b3Sub(wA, b3MulMV(iA, LA))
                    vB = b3MulAdd(vB, mB, P)
                    wB = b3Add(wB, b3MulMV(iB, LB))
                } else {
                    joint.pointee.upperImpulse = 0.0
                }
            }
        }

        // Rotation constraint
        if fixedRotation == false {
            var bias = b3Vec3(x: 0.0, y: 0.0, z: 0.0)
            var massScale: Float = 1.0
            var impulseScale: Float = 0.0

            if useBias {
                let quatA = b3MulQuat(stateA.pointee.deltaRotation, joint.pointee.frameA.q)
                let quatB = b3MulQuat(stateB.pointee.deltaRotation, joint.pointee.frameB.q)

                let relQ = b3InvMulQuat(quatA, quatB)
                let targetQuat = b3Quat_identity
                let deltaRotation = b3DeltaQuatToRotation(relQ, targetQuat)
                let c = b3Neg(b3RotateVector(quatA, deltaRotation))

                bias = b3MulSV(base.pointee.constraintSoftness.biasRate, c)
                massScale = base.pointee.constraintSoftness.massScale
                impulseScale = base.pointee.constraintSoftness.impulseScale
            }

            let cdot = b3Sub(wB, wA)
            let impulse = b3Sub(
                b3MulSV(-massScale, b3MulMV(joint.pointee.rotationMass, b3Add(cdot, bias))),
                b3MulSV(impulseScale, joint.pointee.angularImpulse)
            )
            joint.pointee.angularImpulse = b3Add(joint.pointee.angularImpulse, impulse)

            wA = b3Sub(wA, b3MulMV(iA, impulse))
            wB = b3Add(wB, b3MulMV(iB, impulse))
        }

        // Solve point-to-line constraint
        do {
            let perpY = b3RotateVector(stateA.pointee.deltaRotation, joint.pointee.perpAxisY)
            let perpZ = b3RotateVector(stateA.pointee.deltaRotation, joint.pointee.perpAxisZ)

            var bias = b3Vec2(x: 0.0, y: 0.0)
            var massScale: Float = 1.0
            var impulseScale: Float = 0.0
            if useBias {
                let c = b3Vec2(x: b3Dot(perpY, d), y: b3Dot(perpZ, d))
                bias = b3MulSV2(base.pointee.constraintSoftness.biasRate, c)
                massScale = base.pointee.constraintSoftness.massScale
                impulseScale = base.pointee.constraintSoftness.impulseScale
            }

            let vRel = b3Sub(b3Sub(b3Add(vB, b3Cross(wB, rB)), vA), b3Cross(wA, b3Add(rA, d)))
            let cdot = b3Vec2(x: b3Dot(perpY, vRel), y: b3Dot(perpZ, vRel))

            // K = [(1/mA + 1/mB) * eye(2) - skew(rA) * invIA * skew(rA) - skew(rB) * invIB * skew(rB)]
            // Jx = [-perpX, -cross(d + rA, perpX), perpX, cross(rB, perpX)]
            let sAy = b3Cross(b3Add(rA, d), perpY)
            let sBy = b3Cross(rB, perpY)
            let sAz = b3Cross(b3Add(rA, d), perpZ)
            let sBz = b3Cross(rB, perpZ)

            let kyy = mA + mB + b3Dot(sAy, b3MulMV(iA, sAy)) + b3Dot(sBy, b3MulMV(iB, sBy))
            let kyz = b3Dot(sAy, b3MulMV(iA, sAz)) + b3Dot(sBy, b3MulMV(iB, sBz))
            let kzz = mA + mB + b3Dot(sAz, b3MulMV(iA, sAz)) + b3Dot(sBz, b3MulMV(iB, sBz))

            let K = b3Matrix2(cx: b3Vec2(x: kyy, y: kyz), cy: b3Vec2(x: kyz, y: kzz))

            let oldImpulse = joint.pointee.perpImpulse
            let sol = b3Solve2(K, b3Add2(cdot, bias))
            let deltaImpulse = b3Sub2(b3MulSV2(-massScale, sol), b3MulSV2(impulseScale, oldImpulse))
            joint.pointee.perpImpulse = b3Add2(oldImpulse, deltaImpulse)

            let P = b3Blend2(deltaImpulse.x, perpY, deltaImpulse.y, perpZ)

            vA = b3MulSub(vA, mA, P)
            wA = b3Sub(wA, b3MulMV(iA, b3Blend2(deltaImpulse.x, sAy, deltaImpulse.y, sAz)))
            vB = b3MulAdd(vB, mB, P)
            wB = b3Add(wB, b3MulMV(iB, b3Blend2(deltaImpulse.x, sBy, deltaImpulse.y, sBz)))
        }

        B3_ASSERT(b3IsValidVec3(vA))
        B3_ASSERT(b3IsValidVec3(wA))
        B3_ASSERT(b3IsValidVec3(vB))
        B3_ASSERT(b3IsValidVec3(wB))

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

func b3DrawPrismaticJoint(
    _ draw: UnsafeMutablePointer<b3DebugDraw>, _ base: UnsafeMutablePointer<b3JointSim>, _ transformA: b3WorldTransform,
    _ transformB: b3WorldTransform, _ scale: Float
) {
    let frameA = b3MulWorldTransforms(transformA, base.pointee.localFrameA)
    let frameB = b3MulWorldTransforms(transformB, base.pointee.localFrameB)

    let R = b3MakeMatrixFromQuat(frameA.q)
    let axis = R.cx
    let perpY = R.cy
    let perpZ = R.cz

    let s: Float = 0.2 * scale
    draw.pointee.DrawSegmentFcn!(frameA.p, b3OffsetPos(frameA.p, b3MulSV(s, perpY)), b3_colorGreen, draw.pointee.context)
    draw.pointee.DrawSegmentFcn!(frameA.p, b3OffsetPos(frameA.p, b3MulSV(s, perpZ)), b3_colorBlue, draw.pointee.context)

    let joint = base.prismaticJoint
    if joint.pointee.enableLimit {
        let p1 = b3OffsetPos(frameA.p, b3MulSV(joint.pointee.lowerTranslation, axis))
        let p2 = b3OffsetPos(frameA.p, b3MulSV(joint.pointee.upperTranslation, axis))
        draw.pointee.DrawSegmentFcn!(p1, p2, b3_colorOrange, draw.pointee.context)
        draw.pointee.DrawPointFcn!(p1, 10.0, b3_colorGreen, draw.pointee.context)
        draw.pointee.DrawPointFcn!(p2, 10.0, b3_colorRed, draw.pointee.context)
    } else {
        let p1 = b3OffsetPos(frameA.p, b3MulSV(-0.5 * scale, axis))
        let p2 = b3OffsetPos(frameA.p, b3MulSV(0.5 * scale, axis))
        draw.pointee.DrawSegmentFcn!(p1, p2, b3_colorOrange, draw.pointee.context)
    }

    draw.pointee.DrawPointFcn!(frameB.p, 8.0, b3_colorViolet, draw.pointee.context)
}
