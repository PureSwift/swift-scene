//
//  JointDispatch.swift
//  Physics3D
//
//  Box3D's joint.c, the part that dispatches into the per-type joint files:
//  `b3GetJointSimTorque` (lines 1296-1339), the constraint force and torque
//  (lines 1431-1499), the solver's per-joint functions `b3PrepareJoint`,
//  `b3WarmStartJoint` and `b3SolveJoint` (lines 1800-1984) and
//  `b3DrawJoint` (lines 2037-2150). The generic part of joint.c is in
//  Joint.swift, the overflow loops in Joint+Overflow.swift.
//
//  `b3Joint_SetSpringRotationTarget` (lines 1762-1798) is compiled out in
//  Box3D (`#if 0`), so it isn't here.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//

func b3GetJointSimTorque(_ world: UnsafeMutablePointer<b3World>, _ base: UnsafeMutablePointer<b3JointSim>) -> b3Vec3 {
    switch base.pointee.type {
    case b3_parallelJoint:
        return b3GetParallelJointTorque(world, base)

    case b3_distanceJoint:
        return b3Vec3_zero

    case b3_filterJoint:
        return b3Vec3_zero

    case b3_motorJoint:
        return b3GetMotorJointTorque(world, base)

    case b3_prismaticJoint:
        return b3GetPrismaticJointTorque(world, base)

    case b3_revoluteJoint:
        return b3GetRevoluteJointTorque(world, base)

    case b3_sphericalJoint:
        return b3GetSphericalJointTorque(world, base)

    case b3_weldJoint:
        return b3GetWeldJointTorque(world, base)

    case b3_wheelJoint:
        return b3GetWheelJointTorque(world, base)

    case b3_moverJoint, b3_pogoJoint, b3_tireJoint:
        return b3Vec3_zero

    case b3_motionLockJoint:
        return b3GetMotionLockJointTorque(world, base)

    default:
        B3_ASSERT(false)
        return b3Vec3_zero
    }
}

private func b3GetJointConstraintForce(_ world: UnsafeMutablePointer<b3World>, _ joint: UnsafeMutablePointer<b3Joint>) -> b3Vec3 {
    let base = b3GetJointSim(world, joint)

    switch joint.pointee.type {
    case b3_parallelJoint:
        return b3Vec3_zero

    case b3_distanceJoint:
        return b3GetDistanceJointForce(world, base)

    case b3_filterJoint:
        return b3Vec3_zero

    case b3_motorJoint:
        return b3GetMotorJointForce(world, base)

    case b3_prismaticJoint:
        return b3GetPrismaticJointForce(world, base)

    case b3_revoluteJoint:
        return b3GetRevoluteJointForce(world, base)

    case b3_sphericalJoint:
        return b3GetSphericalJointForce(world, base)

    case b3_weldJoint:
        return b3GetWeldJointForce(world, base)

    case b3_wheelJoint:
        return b3GetWheelJointForce(world, base)

    case b3_moverJoint:
        return b3GetMoverJointForce(world, base)

    case b3_pogoJoint:
        return b3GetPogoJointForce(world, base)

    case b3_tireJoint:
        return b3GetTireJointForce(world, base)

    case b3_motionLockJoint:
        return b3GetMotionLockJointForce(world, base)

    default:
        B3_ASSERT(false)
        return b3Vec3_zero
    }
}

private func b3GetJointConstraintTorque(_ world: UnsafeMutablePointer<b3World>, _ joint: UnsafeMutablePointer<b3Joint>) -> b3Vec3 {
    b3GetJointSimTorque(world, b3GetJointSim(world, joint))
}

/// Get the current constraint force for this joint. Usually in Newtons.
public func b3Joint_GetConstraintForce(_ jointId: b3JointId) -> b3Vec3 {
    let world = b3GetWorld(Int32(jointId.world0))
    let joint = b3GetJointFullId(world, jointId)
    return b3GetJointConstraintForce(world, joint)
}

/// Get the current constraint torque for this joint. Usually in Newton * meters.
public func b3Joint_GetConstraintTorque(_ jointId: b3JointId) -> b3Vec3 {
    let world = b3GetWorld(Int32(jointId.world0))
    let joint = b3GetJointFullId(world, jointId)
    return b3GetJointConstraintTorque(world, joint)
}

func b3PrepareJoint(_ joint: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>) {
    // Clamp joint hertz based on the time step to reduce jitter.
    let hertz = b3MinFloat(joint.pointee.constraintHertz, 0.25 * context.pointee.inv_h)
    joint.pointee.constraintSoftness = b3MakeSoft(hertz, joint.pointee.constraintDampingRatio, context.pointee.h)

    switch joint.pointee.type {
    case b3_parallelJoint:
        b3PrepareParallelJoint(joint, context)

    case b3_distanceJoint:
        b3PrepareDistanceJoint(joint, context)

    case b3_filterJoint:
        break

    case b3_motorJoint:
        b3PrepareMotorJoint(joint, context)

    case b3_prismaticJoint:
        b3PreparePrismaticJoint(joint, context)

    case b3_revoluteJoint:
        b3PrepareRevoluteJoint(joint, context)

    case b3_sphericalJoint:
        b3PrepareSphericalJoint(joint, context)

    case b3_weldJoint:
        b3PrepareWeldJoint(joint, context)

    case b3_wheelJoint:
        b3PrepareWheelJoint(joint, context)

    case b3_moverJoint:
        b3PrepareMoverJoint(joint, context)

    case b3_pogoJoint:
        b3PreparePogoJoint(joint, context)

    case b3_tireJoint:
        b3PrepareTireJoint(joint, context)

    case b3_motionLockJoint:
        b3PrepareMotionLockJoint(joint, context)

    default:
        B3_ASSERT(false)
    }
}

func b3WarmStartJoint(_ joint: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>) {
    switch joint.pointee.type {
    case b3_parallelJoint:
        b3WarmStartParallelJoint(joint, context)

    case b3_distanceJoint:
        b3WarmStartDistanceJoint(joint, context)

    case b3_filterJoint:
        break

    case b3_motorJoint:
        b3WarmStartMotorJoint(joint, context)

    case b3_prismaticJoint:
        b3WarmStartPrismaticJoint(joint, context)

    case b3_revoluteJoint:
        b3WarmStartRevoluteJoint(joint, context)

    case b3_sphericalJoint:
        b3WarmStartSphericalJoint(joint, context)

    case b3_weldJoint:
        b3WarmStartWeldJoint(joint, context)

    case b3_wheelJoint:
        b3WarmStartWheelJoint(joint, context)

    case b3_moverJoint:
        b3WarmStartMoverJoint(joint, context)

    case b3_pogoJoint:
        b3WarmStartPogoJoint(joint, context)

    case b3_tireJoint:
        b3WarmStartTireJoint(joint, context)

    case b3_motionLockJoint:
        b3WarmStartMotionLockJoint(joint, context)

    default:
        B3_ASSERT(false)
    }
}

func b3SolveJoint(_ joint: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>, _ useBias: Bool) {
    switch joint.pointee.type {
    case b3_parallelJoint:
        b3SolveParallelJoint(joint, context)

    case b3_distanceJoint:
        b3SolveDistanceJoint(joint, context, useBias)

    case b3_filterJoint:
        break

    case b3_motorJoint:
        b3SolveMotorJoint(joint, context)

    case b3_prismaticJoint:
        b3SolvePrismaticJoint(joint, context, useBias)

    case b3_revoluteJoint:
        b3SolveRevoluteJoint(joint, context, useBias)

    case b3_sphericalJoint:
        b3SolveSphericalJoint(joint, context, useBias)

    case b3_weldJoint:
        b3SolveWeldJoint(joint, context, useBias)

    case b3_wheelJoint:
        b3SolveWheelJoint(joint, context, useBias)

    case b3_moverJoint:
        b3SolveMoverJoint(joint, context)

    case b3_pogoJoint:
        b3SolvePogoJoint(joint, context, useBias)

    case b3_tireJoint:
        b3SolveTireJoint(joint, context, useBias)

    case b3_motionLockJoint:
        b3SolveMotionLockJoint(joint, context, useBias)

    default:
        B3_ASSERT(false)
    }
}

func b3DrawJoint(_ draw: UnsafeMutablePointer<b3DebugDraw>, _ world: UnsafeMutablePointer<b3World>, _ joint: UnsafeMutablePointer<b3Joint>) {
    let bodyA = b3Array_Get(world.pointee.bodies, joint.pointee.edges[0].bodyId)
    let bodyB = b3Array_Get(world.pointee.bodies, joint.pointee.edges[1].bodyId)
    if bodyA.pointee.setIndex == b3_disabledSet || bodyB.pointee.setIndex == b3_disabledSet {
        return
    }

    let jointSim = b3GetJointSim(world, joint)

    let transformA = b3GetBodyTransformQuick(world, bodyA)
    let transformB = b3GetBodyTransformQuick(world, bodyB)
    let pA = b3TransformWorldPoint(transformA, jointSim.pointee.localFrameA.p)
    let pB = b3TransformWorldPoint(transformB, jointSim.pointee.localFrameB.p)

    let color = b3_colorDarkSeaGreen

    let scale = b3MaxFloat(0.0001, draw.pointee.jointScale * joint.pointee.drawScale)

    switch joint.pointee.type {
    case b3_parallelJoint:
        b3DrawParallelJoint(draw, jointSim, transformA, transformB, scale)

    case b3_distanceJoint:
        b3DrawDistanceJoint(draw, jointSim, transformA, transformB)

    case b3_filterJoint:
        draw.pointee.DrawSegmentFcn!(pA, pB, b3_colorGold, draw.pointee.context)

    case b3_motorJoint:
        draw.pointee.DrawSegmentFcn!(pA, pB, b3_colorPlum, draw.pointee.context)
        draw.pointee.DrawPointFcn!(pA, 8.0, b3_colorYellowGreen, draw.pointee.context)
        draw.pointee.DrawPointFcn!(pB, 8.0, b3_colorPlum, draw.pointee.context)

    case b3_prismaticJoint:
        b3DrawPrismaticJoint(draw, jointSim, transformA, transformB, scale)

    case b3_revoluteJoint:
        b3DrawRevoluteJoint(draw, jointSim, transformA, transformB, scale)

    case b3_sphericalJoint:
        b3DrawSphericalJoint(draw, jointSim, transformA, transformB, scale)

    case b3_weldJoint:
        b3DrawWeldJoint(draw, jointSim, transformA, transformB, scale)

    case b3_wheelJoint:
        b3DrawWheelJoint(draw, jointSim, transformA, transformB, scale)

    case b3_moverJoint:
        b3DrawMoverJoint(draw, world, jointSim, transformA, transformB)

    case b3_pogoJoint:
        b3DrawPogoJoint(draw, world, jointSim, transformA, transformB, scale)

    case b3_tireJoint:
        b3DrawTireJoint(draw, world, jointSim, transformA, transformB, scale)

    case b3_motionLockJoint:
        b3DrawMotionLockJoint(draw, jointSim, transformA, transformB, scale)

    default:
        draw.pointee.DrawSegmentFcn!(transformA.p, pA, color, draw.pointee.context)
        draw.pointee.DrawSegmentFcn!(pA, pB, color, draw.pointee.context)
        draw.pointee.DrawSegmentFcn!(transformB.p, pB, color, draw.pointee.context)
    }

    if draw.pointee.drawGraphColors {
        let colorIndex = joint.pointee.colorIndex
        if colorIndex != B3_NULL_INDEX {
            let p = b3LerpPosition(pA, pB, 0.5)
            draw.pointee.DrawPointFcn!(p, 5.0, b3DrawGraphColor(colorIndex), draw.pointee.context)
        }
    }

    if draw.pointee.drawJointExtras && joint.pointee.type != b3_moverJoint && joint.pointee.type != b3_pogoJoint
        && joint.pointee.type != b3_tireJoint
    {
        let force = b3GetJointConstraintForce(world, joint)
        let torque = b3GetJointConstraintTorque(world, joint)
        let p = b3LerpPosition(pA, pB, 0.5)

        draw.pointee.DrawSegmentFcn!(p, b3OffsetPos(p, b3MulSV(draw.pointee.forceScale, force)), b3_colorAzure, draw.pointee.context)

        b3DrawFormat(64) { buffer in
            // snprintf( buffer, 64, "f = %g, t = %g", b3Length( force ), b3Length( torque ) )
            buffer.append("f = ")
            buffer.appendGeneral(b3Length(force))
            buffer.append(", t = ")
            buffer.appendGeneral(b3Length(torque))
            draw.pointee.DrawStringFcn!(p, buffer.string, b3_colorAzure, draw.pointee.context)
        }
    }
}
