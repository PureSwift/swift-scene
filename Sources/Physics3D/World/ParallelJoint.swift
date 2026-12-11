//
//  ParallelJoint.swift
//  Physics3D
//
//  Box3D's parallel_joint.c (lines 1-259): the parallel joint's public API,
//  its torque, prepare, warm start and solve, and its debug draw.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  Recording (`B3_REC`) is left out, as everywhere in the port.
//

/// Set the parallel joint spring stiffness in Hertz
public func b3ParallelJoint_SetSpringHertz(_ jointId: b3JointId, _ hertz: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(hertz) && hertz >= 0.0) else { return }

    let base = b3GetJointSimCheckType(jointId, b3_parallelJoint)
    base.parallelJoint.pointee.hertz = hertz
}

/// Get the parallel joint spring stiffness in Hertz
public func b3ParallelJoint_GetSpringHertz(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_parallelJoint)
    return base.parallelJoint.pointee.hertz
}

/// Set the parallel joint spring damping ratio, non-dimensional
public func b3ParallelJoint_SetSpringDampingRatio(_ jointId: b3JointId, _ dampingRatio: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(dampingRatio) && dampingRatio >= 0.0) else { return }

    let base = b3GetJointSimCheckType(jointId, b3_parallelJoint)
    base.parallelJoint.pointee.dampingRatio = dampingRatio
}

/// Get the parallel joint spring damping ratio, non-dimensional
public func b3ParallelJoint_GetSpringDampingRatio(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_parallelJoint)
    return base.parallelJoint.pointee.dampingRatio
}

/// Set the parallel joint maximum torque
public func b3ParallelJoint_SetMaxTorque(_ jointId: b3JointId, _ maxForce: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(maxForce) && maxForce >= 0.0) else { return }

    let base = b3GetJointSimCheckType(jointId, b3_parallelJoint)
    base.parallelJoint.pointee.maxTorque = maxForce
}

/// Get the parallel joint maximum torque
public func b3ParallelJoint_GetMaxTorque(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_parallelJoint)
    return base.parallelJoint.pointee.maxTorque
}

func b3GetParallelJointTorque(_ world: UnsafeMutablePointer<b3World>, _ base: UnsafeMutablePointer<b3JointSim>) -> b3Vec3 {
    let joint = base.parallelJoint
    let angularImpulse = b3Blend2(joint.pointee.perpImpulse.x, joint.pointee.perpAxisX, joint.pointee.perpImpulse.y, joint.pointee.perpAxisY)
    let torque = b3MulSV(world.pointee.inv_h, angularImpulse)
    return torque
}

func b3PrepareParallelJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>) {
    B3_ASSERT(base.pointee.type == b3_parallelJoint)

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

    let joint = base.parallelJoint
    joint.pointee.indexA = bodyA.pointee.setIndex == b3_awakeSet ? localIndexA : B3_NULL_INDEX
    joint.pointee.indexB = bodyB.pointee.setIndex == b3_awakeSet ? localIndexB : B3_NULL_INDEX

    // Compute joint anchor frames with world space rotation, relative to center of mass
    joint.pointee.quatA = b3MulQuat(bodySimA.pointee.transform.q, base.pointee.localFrameA.q)
    joint.pointee.quatB = b3MulQuat(bodySimB.pointee.transform.q, base.pointee.localFrameB.q)

    var quatB = joint.pointee.quatB
    if b3DotQuat(joint.pointee.quatA, quatB) < 0.0 {
        quatB = b3NegateQuat(quatB)
    }

    let relQ = b3InvMulQuat(joint.pointee.quatA, quatB)

    do {
        // These are needed for warm starting
        joint.pointee.perpAxisX = b3MulSV(
            0.5, b3RotateVector(joint.pointee.quatA, b3Add(b3MulSV(relQ.s, b3Vec3_axisX), b3Cross(relQ.v, b3Vec3_axisX)))
        )
        joint.pointee.perpAxisY = b3MulSV(
            0.5, b3RotateVector(joint.pointee.quatA, b3Add(b3MulSV(relQ.s, b3Vec3_axisY), b3Cross(relQ.v, b3Vec3_axisY)))
        )
    }

    joint.pointee.softness = b3MakeSoft(joint.pointee.hertz, joint.pointee.dampingRatio, context.pointee.h)

    if context.pointee.enableWarmStarting == false {
        joint.pointee.perpImpulse = b3Vec2(x: 0.0, y: 0.0)
    } else if base.pointee.fixedRotation || (joint.pointee.maxTorque > 0.0) == false {
        joint.pointee.perpImpulse = b3Vec2(x: 0.0, y: 0.0)
    }
}

func b3WarmStartParallelJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>) {
    B3_ASSERT(base.pointee.type == b3_parallelJoint)

    let iA = base.pointee.invIA
    let iB = base.pointee.invIB

    // dummy state for static bodies
    var dummyState = b3_identityBodyState

    withUnsafeMutablePointer(to: &dummyState) { dummyState in
        let joint = base.parallelJoint

        let stateA = joint.pointee.indexA == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexA)
        let stateB = joint.pointee.indexB == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexB)

        var wA = stateA.pointee.angularVelocity
        var wB = stateB.pointee.angularVelocity

        let angularImpulse = b3Blend2(joint.pointee.perpImpulse.x, joint.pointee.perpAxisX, joint.pointee.perpImpulse.y, joint.pointee.perpAxisY)

        wA = b3Sub(wA, b3MulMV(iA, angularImpulse))
        wB = b3Add(wB, b3MulMV(iB, angularImpulse))

        if (stateA.pointee.flags & b3_dynamicFlag) != 0 {
            stateA.pointee.angularVelocity = wA
        }

        if (stateB.pointee.flags & b3_dynamicFlag) != 0 {
            stateB.pointee.angularVelocity = wB
        }
    }
}

func b3SolveParallelJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>) {
    let iA = base.pointee.invIA
    let iB = base.pointee.invIB

    // dummy state for static bodies
    var dummyState = b3_identityBodyState

    withUnsafeMutablePointer(to: &dummyState) { dummyState in
        let joint = base.parallelJoint
        let stateA = joint.pointee.indexA == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexA)
        let stateB = joint.pointee.indexB == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexB)

        var wA = stateA.pointee.angularVelocity
        var wB = stateB.pointee.angularVelocity

        let fixedRotation = base.pointee.fixedRotation
        let quatA = b3MulQuat(stateA.pointee.deltaRotation, joint.pointee.quatA)
        var quatB = b3MulQuat(stateB.pointee.deltaRotation, joint.pointee.quatB)

        if b3DotQuat(quatA, quatB) < 0.0 {
            // this keeps the rotation angle in the range [-pi, pi]
            quatB = b3NegateQuat(quatB)
        }

        let relQ = b3InvMulQuat(quatA, quatB)

        if fixedRotation == false && joint.pointee.maxTorque > 0.0 {
            let c = b3Vec2(x: relQ.v.x, y: relQ.v.y)
            let bias = b3Vec2(x: joint.pointee.softness.biasRate * c.x, y: joint.pointee.softness.biasRate * c.y)
            let massScale = joint.pointee.softness.massScale
            let impulseScale = joint.pointee.softness.impulseScale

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

            let maxImpulse = context.pointee.h * joint.pointee.maxTorque
            let oldImpulse = joint.pointee.perpImpulse
            let cdotPlusBias = b3Vec2(x: cdot.x + bias.x, y: cdot.y + bias.y)
            let sol = b3Solve2(k, cdotPlusBias)
            var deltaImpulse = b3Vec2(
                x: -massScale * sol.x - impulseScale * oldImpulse.x,
                y: -massScale * sol.y - impulseScale * oldImpulse.y
            )
            joint.pointee.perpImpulse = b3Vec2(x: oldImpulse.x + deltaImpulse.x, y: oldImpulse.y + deltaImpulse.y)
            if b3LengthSquared2(joint.pointee.perpImpulse) > maxImpulse * maxImpulse {
                let s = maxImpulse / b3Length2(joint.pointee.perpImpulse)
                joint.pointee.perpImpulse = b3Vec2(x: s * joint.pointee.perpImpulse.x, y: s * joint.pointee.perpImpulse.y)
            }

            deltaImpulse = b3Sub2(joint.pointee.perpImpulse, oldImpulse)

            let angularImpulse = b3Blend2(deltaImpulse.x, perpAxisX, deltaImpulse.y, perpAxisY)
            wA = b3Sub(wA, b3MulMV(iA, angularImpulse))
            wB = b3Add(wB, b3MulMV(iB, angularImpulse))
        }

        if (stateA.pointee.flags & b3_dynamicFlag) != 0 {
            stateA.pointee.angularVelocity = wA
        }

        if (stateB.pointee.flags & b3_dynamicFlag) != 0 {
            stateB.pointee.angularVelocity = wB
        }
    }
}

func b3DrawParallelJoint(
    _ draw: UnsafeMutablePointer<b3DebugDraw>, _ base: UnsafeMutablePointer<b3JointSim>, _ transformA: b3WorldTransform,
    _ transformB: b3WorldTransform, _ scale: Float
) {
    let length: Float = 0.1 * scale

    let frameA = b3MulWorldTransforms(transformA, base.pointee.localFrameA)
    draw.pointee.DrawSegmentFcn!(
        frameA.p, b3OffsetPos(frameA.p, b3MulSV(length, b3RotateVector(frameA.q, b3Vec3_axisZ))), b3_colorGreen, draw.pointee.context
    )

    let frameB = b3MulWorldTransforms(transformB, base.pointee.localFrameB)
    draw.pointee.DrawSegmentFcn!(
        frameB.p, b3OffsetPos(frameB.p, b3MulSV(length, b3RotateVector(frameB.q, b3Vec3_axisZ))), b3_colorBlue, draw.pointee.context
    )
}
