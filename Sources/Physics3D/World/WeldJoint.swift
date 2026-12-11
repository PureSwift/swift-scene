//
//  WeldJoint.swift
//  Physics3D
//
//  Box3D's weld_joint.c (lines 1-312): the weld joint's public API, its
//  force and torque, prepare, warm start and solve, and its debug draw.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  Recording (`B3_REC`) is left out, as everywhere in the port.
//

/// Set the weld joint linear stiffness in Hertz. 0 is rigid.
public func b3WeldJoint_SetLinearHertz(_ jointId: b3JointId, _ hertz: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(hertz) && hertz >= 0.0) else { return }

    let base = b3GetJointSimCheckType(jointId, b3_weldJoint)
    base.weldJoint.pointee.linearHertz = hertz
}

/// Get the weld joint linear stiffness in Hertz
public func b3WeldJoint_GetLinearHertz(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_weldJoint)
    return base.weldJoint.pointee.linearHertz
}

/// Set the weld joint linear damping ratio (non-dimensional)
public func b3WeldJoint_SetLinearDampingRatio(_ jointId: b3JointId, _ dampingRatio: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(dampingRatio) && dampingRatio >= 0.0) else { return }

    let base = b3GetJointSimCheckType(jointId, b3_weldJoint)
    base.weldJoint.pointee.linearDampingRatio = dampingRatio
}

/// Get the weld joint linear damping ratio (non-dimensional)
public func b3WeldJoint_GetLinearDampingRatio(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_weldJoint)
    return base.weldJoint.pointee.linearDampingRatio
}

/// Set the weld joint angular stiffness in Hertz. 0 is rigid.
public func b3WeldJoint_SetAngularHertz(_ jointId: b3JointId, _ hertz: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(hertz) && hertz >= 0.0) else { return }

    let base = b3GetJointSimCheckType(jointId, b3_weldJoint)
    base.weldJoint.pointee.angularHertz = hertz
}

/// Get the weld joint angular stiffness in Hertz
public func b3WeldJoint_GetAngularHertz(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_weldJoint)
    return base.weldJoint.pointee.angularHertz
}

/// Set weld joint angular damping ratio, non-dimensional
public func b3WeldJoint_SetAngularDampingRatio(_ jointId: b3JointId, _ dampingRatio: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(dampingRatio) && dampingRatio >= 0.0) else { return }

    let base = b3GetJointSimCheckType(jointId, b3_weldJoint)
    base.weldJoint.pointee.angularDampingRatio = dampingRatio
}

/// Get the weld joint angular damping ratio, non-dimensional
public func b3WeldJoint_GetAngularDampingRatio(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_weldJoint)
    return base.weldJoint.pointee.angularDampingRatio
}

func b3GetWeldJointForce(_ world: UnsafeMutablePointer<b3World>, _ base: UnsafeMutablePointer<b3JointSim>) -> b3Vec3 {
    let force = b3MulSV(world.pointee.inv_h, base.weldJoint.pointee.linearImpulse)
    return force
}

func b3GetWeldJointTorque(_ world: UnsafeMutablePointer<b3World>, _ base: UnsafeMutablePointer<b3JointSim>) -> b3Vec3 {
    b3MulSV(world.pointee.inv_h, base.weldJoint.pointee.angularImpulse)
}

func b3PrepareWeldJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>) {
    B3_ASSERT(base.pointee.type == b3_weldJoint)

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

    let joint = base.weldJoint
    joint.pointee.indexA = bodyA.pointee.setIndex == b3_awakeSet ? localIndexA : B3_NULL_INDEX
    joint.pointee.indexB = bodyB.pointee.setIndex == b3_awakeSet ? localIndexB : B3_NULL_INDEX

    // Compute joint anchor frames with world space rotation, relative to center of mass
    joint.pointee.frameA.q = b3MulQuat(bodySimA.pointee.transform.q, base.pointee.localFrameA.q)
    joint.pointee.frameA.p = b3RotateVector(bodySimA.pointee.transform.q, b3Sub(base.pointee.localFrameA.p, bodySimA.pointee.localCenter))
    joint.pointee.frameB.q = b3MulQuat(bodySimB.pointee.transform.q, base.pointee.localFrameB.q)
    joint.pointee.frameB.p = b3RotateVector(bodySimB.pointee.transform.q, b3Sub(base.pointee.localFrameB.p, bodySimB.pointee.localCenter))

    joint.pointee.deltaCenter = b3SubPos(bodySimB.pointee.center, bodySimA.pointee.center)
    joint.pointee.angularMass = b3InvertMatrix(invInertiaSum)

    if joint.pointee.linearHertz == 0.0 {
        joint.pointee.linearSpring = base.pointee.constraintSoftness
    } else {
        joint.pointee.linearSpring = b3MakeSoft(joint.pointee.linearHertz, joint.pointee.linearDampingRatio, context.pointee.h)
    }

    if joint.pointee.angularHertz == 0.0 {
        joint.pointee.angularSpring = base.pointee.constraintSoftness
    } else {
        joint.pointee.angularSpring = b3MakeSoft(joint.pointee.angularHertz, joint.pointee.angularDampingRatio, context.pointee.h)
    }

    if context.pointee.enableWarmStarting == false {
        joint.pointee.linearImpulse = b3Vec3_zero
        joint.pointee.angularImpulse = b3Vec3_zero
    } else if base.pointee.fixedRotation {
        joint.pointee.angularImpulse = b3Vec3_zero
    }
}

func b3WarmStartWeldJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>) {
    B3_ASSERT(base.pointee.type == b3_weldJoint)

    let mA = base.pointee.invMassA
    let mB = base.pointee.invMassB
    let iA = base.pointee.invIA
    let iB = base.pointee.invIB

    // dummy state for static bodies
    var dummyState = b3_identityBodyState

    withUnsafeMutablePointer(to: &dummyState) { dummyState in
        let joint = base.weldJoint

        let stateA = joint.pointee.indexA == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexA)
        let stateB = joint.pointee.indexB == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexB)

        var vA = stateA.pointee.linearVelocity
        var wA = stateA.pointee.angularVelocity
        var vB = stateB.pointee.linearVelocity
        var wB = stateB.pointee.angularVelocity

        let rA = b3RotateVector(stateA.pointee.deltaRotation, joint.pointee.frameA.p)
        let rB = b3RotateVector(stateB.pointee.deltaRotation, joint.pointee.frameB.p)

        vA = b3MulSub(vA, mA, joint.pointee.linearImpulse)
        wA = b3Sub(wA, b3MulMV(iA, b3Add(b3Cross(rA, joint.pointee.linearImpulse), joint.pointee.angularImpulse)))

        vB = b3MulAdd(vB, mB, joint.pointee.linearImpulse)
        wB = b3Add(wB, b3MulMV(iB, b3Add(b3Cross(rB, joint.pointee.linearImpulse), joint.pointee.angularImpulse)))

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

func b3SolveWeldJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>, _ useBias: Bool) {
    let mA = base.pointee.invMassA
    let mB = base.pointee.invMassB
    let iA = base.pointee.invIA
    let iB = base.pointee.invIB

    // dummy state for static bodies
    var dummyState = b3_identityBodyState

    withUnsafeMutablePointer(to: &dummyState) { dummyState in
        let joint = base.weldJoint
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

        // angular constraint
        if fixedRotation == false {
            var bias = b3Vec3_zero
            var massScale: Float = 1.0
            var impulseScale: Float = 0.0
            if useBias || joint.pointee.angularHertz > 0.0 {
                let targetQuat = b3Quat_identity
                let deltaRotation = b3DeltaQuatToRotation(relQ, targetQuat)
                let c = b3Neg(b3RotateVector(quatA, deltaRotation))

                bias = b3MulSV(joint.pointee.angularSpring.biasRate, c)
                massScale = joint.pointee.angularSpring.massScale
                impulseScale = joint.pointee.angularSpring.impulseScale
            }

            let cdot = b3Sub(wB, wA)
            let impulse = b3MulSub(
                b3MulSV(-massScale, b3MulMV(joint.pointee.angularMass, b3Add(cdot, bias))), impulseScale, joint.pointee.angularImpulse
            )
            joint.pointee.angularImpulse = b3Add(joint.pointee.angularImpulse, impulse)

            wA = b3Sub(wA, b3MulMV(iA, impulse))
            wB = b3Add(wB, b3MulMV(iB, impulse))
        }

        // linear constraint
        do {
            let rA = b3RotateVector(stateA.pointee.deltaRotation, joint.pointee.frameA.p)
            let rB = b3RotateVector(stateB.pointee.deltaRotation, joint.pointee.frameB.p)

            let cdot = b3Sub(b3Add(vB, b3Cross(wB, rB)), b3Add(vA, b3Cross(wA, rA)))

            var bias = b3Vec3_zero
            var massScale: Float = 1.0
            var impulseScale: Float = 0.0
            if useBias || joint.pointee.linearHertz > 0.0 {
                let dcA = stateA.pointee.deltaPosition
                let dcB = stateB.pointee.deltaPosition

                let separation = b3Add(b3Add(b3Sub(dcB, dcA), b3Sub(rB, rA)), joint.pointee.deltaCenter)

                bias = b3MulSV(joint.pointee.linearSpring.biasRate, separation)
                massScale = joint.pointee.linearSpring.massScale
                impulseScale = joint.pointee.linearSpring.impulseScale
            }

            let b = b3SolvePointConstraint(mA, mB, base.pointee.invIA, base.pointee.invIB, rA, rB, b3Add(cdot, bias))

            let impulse = b3MulSub(b3MulSV(-massScale, b), impulseScale, joint.pointee.linearImpulse)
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

func b3DrawWeldJoint(
    _ draw: UnsafeMutablePointer<b3DebugDraw>, _ base: UnsafeMutablePointer<b3JointSim>, _ transformA: b3WorldTransform,
    _ transformB: b3WorldTransform, _ scale: Float
) {
    var frameA = b3MulWorldTransforms(transformA, base.pointee.localFrameA)
    var frameB = b3MulWorldTransforms(transformB, base.pointee.localFrameB)

    let extents = b3Vec3(x: 0.1 * scale, y: 0.05 * scale, z: 0.025 * scale)
    draw.pointee.DrawBoxFcn!(extents, &frameA, b3_colorDarkOrange, draw.pointee.context)
    draw.pointee.DrawBoxFcn!(extents, &frameB, b3_colorDarkCyan, draw.pointee.context)
}
