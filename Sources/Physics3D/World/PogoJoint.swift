//
//  PogoJoint.swift
//  Physics3D
//
//  Box3D's pogo_joint.c, all of it (lines 1-455): the public `b3PogoJoint_*`
//  API, the force getter, and the joint's prepare, warm start, solve and draw
//  functions. Recording (`B3_REC`) is left out.
//
//  The draw's `snprintf` is PhysicsWorld+Draw.swift's `b3DrawFormat`.
//  SPDX-FileCopyrightText: 2026 Erin Catto
//  SPDX-License-Identifier: MIT
//

/// Set the rest length of a pogo joint
/// @param jointId The id for a pogo joint
/// @param length The new pogo joint length
public func b3PogoJoint_SetRestLength(_ jointId: b3JointId, _ length: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(length) && length >= 0.0) else { return }

    let joint = b3GetJointSimCheckType(jointId, b3_pogoJoint)
    if joint.pogoJoint.pointee.restLength == length {
        return
    }

    joint.pogoJoint.pointee.restLength = length
}

/// Get the rest length of a pogo joint
public func b3PogoJoint_GetRestLength(_ jointId: b3JointId) -> Float {
    let joint = b3GetJointSimCheckType(jointId, b3_pogoJoint)
    return joint.pogoJoint.pointee.restLength
}

/// Set the spring stiffness in Hertz
public func b3PogoJoint_SetSpringHertz(_ jointId: b3JointId, _ hertz: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(hertz) && hertz >= 0.0) else { return }

    let joint = b3GetJointSimCheckType(jointId, b3_pogoJoint)
    if joint.pogoJoint.pointee.hertz == hertz {
        return
    }

    joint.pogoJoint.pointee.hertz = hertz
}

/// Get the spring Hertz
public func b3PogoJoint_GetSpringHertz(_ jointId: b3JointId) -> Float {
    let joint = b3GetJointSimCheckType(jointId, b3_pogoJoint)
    return joint.pogoJoint.pointee.hertz
}

/// Set the spring damping ratio, non-dimensional
public func b3PogoJoint_SetSpringDampingRatio(_ jointId: b3JointId, _ dampingRatio: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(dampingRatio) && dampingRatio >= 0.0) else { return }

    let joint = b3GetJointSimCheckType(jointId, b3_pogoJoint)
    if joint.pogoJoint.pointee.dampingRatio == dampingRatio {
        return
    }

    joint.pogoJoint.pointee.dampingRatio = dampingRatio
}

/// Get the spring damping ratio
public func b3PogoJoint_GetSpringDampingRatio(_ jointId: b3JointId) -> Float {
    let joint = b3GetJointSimCheckType(jointId, b3_pogoJoint)
    return joint.pogoJoint.pointee.dampingRatio
}

/// Set the max tension force, usually in Newtons.
public func b3PogoJoint_SetMaxTensionForce(_ jointId: b3JointId, _ force: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(force) && force >= 0.0) else { return }

    let joint = b3GetJointSimCheckType(jointId, b3_pogoJoint)
    if joint.pogoJoint.pointee.maxTensionForce == force {
        return
    }

    joint.pogoJoint.pointee.maxTensionForce = force
}

/// Get the max tension force, usually in Newtons.
public func b3PogoJoint_GetMaxTensionForce(_ jointId: b3JointId) -> Float {
    let joint = b3GetJointSimCheckType(jointId, b3_pogoJoint)
    return joint.pogoJoint.pointee.maxTensionForce
}

/// Set the max compression force, usually in Newtons.
public func b3PogoJoint_SetMaxCompressionForce(_ jointId: b3JointId, _ force: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(force) && force >= 0.0) else { return }

    let joint = b3GetJointSimCheckType(jointId, b3_pogoJoint)
    if joint.pogoJoint.pointee.maxCompressionForce == force {
        return
    }

    joint.pogoJoint.pointee.maxCompressionForce = force
}

/// Get the max compression force, usually in Newtons.
public func b3PogoJoint_GetMaxCompressionForce(_ jointId: b3JointId) -> Float {
    let joint = b3GetJointSimCheckType(jointId, b3_pogoJoint)
    return joint.pogoJoint.pointee.maxCompressionForce
}

/// Set the unit ground normal.
public func b3PogoJoint_SetNormal(_ jointId: b3JointId, _ normal: b3Vec3) {
    guard B3_CHECK_INPUT(b3IsValidVec3(normal) && b3IsNormalized(normal)) else { return }

    let joint = b3GetJointSimCheckType(jointId, b3_pogoJoint)
    let current = joint.pogoJoint.pointee.normal
    if current.x == normal.x && current.y == normal.y && current.z == normal.z {
        return
    }

    joint.pogoJoint.pointee.normal = normal
}

/// Get the unit ground normal.
public func b3PogoJoint_GetNormal(_ jointId: b3JointId) -> b3Vec3 {
    let joint = b3GetJointSimCheckType(jointId, b3_pogoJoint)
    return joint.pogoJoint.pointee.normal
}

/// Get the current length of the pogo.
public func b3PogoJoint_GetCurrentLength(_ jointId: b3JointId) -> Float {
    let world = b3GetWorld(Int32(jointId.world0))
    let base = b3GetJointSimCheckType(jointId, b3_pogoJoint)

    let worldTransformA = b3GetBodyTransform(world, base.pointee.bodyIdA)
    let transformA = b3ToRelativeTransform(worldTransformA, worldTransformA.p)
    let transformB = b3ToRelativeTransform(b3GetBodyTransform(world, base.pointee.bodyIdB), worldTransformA.p)

    let axis = b3RotateVector(b3MulQuat(transformB.q, base.pointee.localFrameB.q), b3Vec3_axisY)
    let pA = b3TransformPoint(transformA, base.pointee.localFrameA.p)
    let pB = b3TransformPoint(transformB, base.pointee.localFrameB.p)
    return b3Dot(b3Sub(pB, pA), axis)
}

/// Get the internal pogo impulse.
public func b3PogoJoint_GetImpulse(_ jointId: b3JointId) -> Float {
    let joint = b3GetJointSimCheckType(jointId, b3_pogoJoint)
    return joint.pogoJoint.pointee.impulse
}

/// Get the internal pogo velocity.
public func b3PogoJoint_GetCurrentSpeed(_ jointId: b3JointId) -> Float {
    let joint = b3GetJointSimCheckType(jointId, b3_pogoJoint)
    return joint.pogoJoint.pointee.velocity
}

func b3GetPogoJointForce(_ world: UnsafeMutablePointer<b3World>, _ base: UnsafeMutablePointer<b3JointSim>) -> b3Vec3 {
    b3MulSV(world.pointee.inv_h * base.pogoJoint.pointee.impulse, base.pogoJoint.pointee.normal)
}

func b3PreparePogoJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>) {
    B3_ASSERT(base.pointee.type == b3_pogoJoint)

    let world = context.pointee.world!

    // chase body id to the solver set where the body lives
    let idA = base.pointee.bodyIdA
    let idB = base.pointee.bodyIdB

    let bodyA = b3Array_Get(world.pointee.bodies, idA)
    let bodyB = b3Array_Get(world.pointee.bodies, idB)

    B3_ASSERT(bodyA.pointee.setIndex == b3_awakeSet || bodyB.pointee.setIndex == b3_awakeSet)

    let setA = b3GetFixedSolverSet(world, bodyA.pointee.setIndex)
    let setB = b3GetFixedSolverSet(world, bodyB.pointee.setIndex)

    let localIndexA = bodyA.pointee.localIndex
    let localIndexB = bodyB.pointee.localIndex

    let bodySimA = b3Array_Get(setA.pointee.bodySims, localIndexA)
    let bodySimB = b3Array_Get(setB.pointee.bodySims, localIndexB)

    let mA = bodySimA.pointee.invMass
    let mB = bodySimB.pointee.invMass
    let iA = bodySimA.pointee.invInertiaWorld
    let iB = bodySimB.pointee.invInertiaWorld

    base.pointee.invMassA = mA
    base.pointee.invMassB = mB
    base.pointee.invIA = iA
    base.pointee.invIB = iB

    let joint = base.pogoJoint
    joint.pointee.indexA = bodyA.pointee.setIndex == b3_awakeSet ? localIndexA : B3_NULL_INDEX
    joint.pointee.indexB = bodyB.pointee.setIndex == b3_awakeSet ? localIndexB : B3_NULL_INDEX

    // Compute joint anchor frames with world space rotation, relative to center of mass
    joint.pointee.frameA.q = b3MulQuat(bodySimA.pointee.transform.q, base.pointee.localFrameA.q)
    joint.pointee.frameA.p = b3RotateVector(bodySimA.pointee.transform.q, b3Sub(base.pointee.localFrameA.p, bodySimA.pointee.localCenter))
    joint.pointee.frameB.q = b3MulQuat(bodySimB.pointee.transform.q, base.pointee.localFrameB.q)
    joint.pointee.frameB.p = b3RotateVector(bodySimB.pointee.transform.q, b3Sub(base.pointee.localFrameB.p, bodySimB.pointee.localCenter))

    // Compute the initial center delta. Incremental position updates are relative to this.
    joint.pointee.deltaCenter = b3SubPos(bodySimB.pointee.center, bodySimA.pointee.center)

    let rnA = b3Cross(joint.pointee.frameA.p, joint.pointee.normal)
    let rnB = b3Cross(joint.pointee.frameB.p, joint.pointee.normal)
    let k = mA + mB + b3Dot(rnA, b3MulMV(iA, rnA)) + b3Dot(rnB, b3MulMV(iB, rnB))
    joint.pointee.linearMass = k > 0.0 ? 1.0 / k : 0.0

    if context.pointee.enableWarmStarting == false {
        joint.pointee.velocity = 0.0
        joint.pointee.impulse = 0.0
    }
}

func b3WarmStartPogoJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>) {
    B3_ASSERT(base.pointee.type == b3_pogoJoint)

    let mA = base.pointee.invMassA
    let mB = base.pointee.invMassB
    let iA = base.pointee.invIA
    let iB = base.pointee.invIB

    let joint = base.pogoJoint

    if joint.pointee.hertz == 0.0 {
        joint.pointee.impulse = 0.0
        return
    }

    // dummy state for static bodies
    var dummyState = b3_identityBodyState

    withUnsafeMutablePointer(to: &dummyState) { dummyState in
        let stateA = joint.pointee.indexA == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexA)
        let stateB = joint.pointee.indexB == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexB)

        let rA = b3RotateVector(stateA.pointee.deltaRotation, joint.pointee.frameA.p)
        let rB = b3RotateVector(stateB.pointee.deltaRotation, joint.pointee.frameB.p)

        let linearImpulse = b3MulSV(joint.pointee.impulse, joint.pointee.normal)

        if stateA.pointee.flags & b3_dynamicFlag != 0 {
            stateA.pointee.linearVelocity = b3MulSub(stateA.pointee.linearVelocity, mA, linearImpulse)
            stateA.pointee.angularVelocity = b3Sub(stateA.pointee.angularVelocity, b3MulMV(iA, b3Cross(rA, linearImpulse)))
        }

        if stateB.pointee.flags & b3_dynamicFlag != 0 {
            stateB.pointee.linearVelocity = b3MulAdd(stateB.pointee.linearVelocity, mB, linearImpulse)
            stateB.pointee.angularVelocity = b3Add(stateB.pointee.angularVelocity, b3MulMV(iB, b3Cross(rB, linearImpulse)))
        }
    }
}

func b3SolvePogoJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>, _ useBias: Bool) {
    B3_ASSERT(base.pointee.type == b3_pogoJoint)

    let mA = base.pointee.invMassA
    let mB = base.pointee.invMassB
    let iA = base.pointee.invIA
    let iB = base.pointee.invIB

    // dummy state for static bodies
    var dummyState = b3_identityBodyState

    let joint = base.pogoJoint
    if joint.pointee.hertz == 0.0 {
        joint.pointee.impulse = 0.0
        joint.pointee.velocity = 0.0
        return
    }

    withUnsafeMutablePointer(to: &dummyState) { dummyState in
        let stateA = joint.pointee.indexA == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexA)
        let stateB = joint.pointee.indexB == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexB)

        var vA = stateA.pointee.linearVelocity
        var wA = stateA.pointee.angularVelocity
        var vB = stateB.pointee.linearVelocity
        var wB = stateB.pointee.angularVelocity

        let rA = b3RotateVector(stateA.pointee.deltaRotation, joint.pointee.frameA.p)
        let rB = b3RotateVector(stateB.pointee.deltaRotation, joint.pointee.frameB.p)

        var bias: Float = 0.0
        if useBias {
            // This is a custom pogo position correction designed to avoid feeding velocity into
            // the mover body. Otherwise the mover can make huge jumps going up stairs. This still
            // works with continuous collision.

            let dcA = stateA.pointee.deltaPosition
            let dcB = stateB.pointee.deltaPosition
            let d = b3Add(b3Add(b3Sub(dcB, dcA), b3Sub(rB, rA)), joint.pointee.deltaCenter)

            // The pogo axis is usually fixed as the world y-axis. Different than the ground normal.
            let pogoAxis = b3RotateVector(joint.pointee.frameB.q, b3Vec3_axisY)
            let c = b3Dot(pogoAxis, d) - joint.pointee.restLength

            // This could be divided by dot(joint->normal, pogoAxis) to account for the constraint
            // direction, but I'd rather diminish the pogo recovery rate than risk making it huge.
            joint.pointee.velocity = b3SpringDamper(joint.pointee.hertz, joint.pointee.dampingRatio, c, joint.pointee.velocity, context.pointee.h)
            bias = -joint.pointee.velocity
        }

        let vr = b3Sub(b3Add(vB, b3Cross(wB, rB)), b3Add(vA, b3Cross(wA, rA)))
        let cdot = b3Dot(joint.pointee.normal, vr)

        let maxTensionImpulse = context.pointee.h * joint.pointee.maxTensionForce
        let maxCompressionImpulse = context.pointee.h * joint.pointee.maxCompressionForce
        let oldImpulse = joint.pointee.impulse
        var impulse = -joint.pointee.linearMass * (cdot + bias)
        joint.pointee.impulse = b3ClampFloat(joint.pointee.impulse + impulse, -maxTensionImpulse, maxCompressionImpulse)
        impulse = joint.pointee.impulse - oldImpulse

        let P = b3MulSV(impulse, joint.pointee.normal)
        vA = b3MulSub(vA, mA, P)
        wA = b3Sub(wA, b3MulMV(iA, b3Cross(rA, P)))
        vB = b3MulAdd(vB, mB, P)
        wB = b3Add(wB, b3MulMV(iB, b3Cross(rB, P)))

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

func b3DrawPogoJoint(
    _ draw: UnsafeMutablePointer<b3DebugDraw>, _ world: UnsafeMutablePointer<b3World>, _ base: UnsafeMutablePointer<b3JointSim>,
    _ transformA: b3WorldTransform, _ transformB: b3WorldTransform, _ scale: Float
) {
    B3_ASSERT(base.pointee.type == b3_pogoJoint)

    let joint = base.pogoJoint

    let pA = b3TransformWorldPoint(transformA, base.pointee.localFrameA.p)
    let pB = b3TransformWorldPoint(transformB, base.pointee.localFrameB.p)
    let axis = b3RotateVector(b3MulQuat(transformB.q, base.pointee.localFrameB.q), b3Vec3_axisY)
    let perp1 = b3Perp(axis)
    let perp2 = b3Cross(axis, perp1)

    let length = b3Dot(b3SubPos(pB, pA), axis)
    let foot = b3OffsetPos(pB, b3MulSV(-length, axis))

    let force = world.pointee.inv_h * joint.pointee.impulse

    // Tolerance for reaching max force.
    let saturation: Float = 0.99

    let color: b3HexColor
    if joint.pointee.hertz == 0.0 {
        color = b3_colorGray
    } else if force > 0.0 && force >= saturation * joint.pointee.maxCompressionForce {
        color = b3_colorRed
    } else if force < 0.0 && -force >= saturation * joint.pointee.maxTensionForce {
        color = b3_colorRed
    } else if force > 0.0 {
        color = b3_colorLimeGreen
    } else if force < 0.0 {
        color = b3_colorDeepSkyBlue
    } else {
        color = b3_colorLightGray
    }

    // Spring
    let segmentCount: Int32 = 12
    let width: Float = 0.1 * scale
    var p1 = pB
    var i: Int32 = 1
    while i <= segmentCount {
        defer { i += 1 }
        let side: Float = i == segmentCount ? 0.0 : (i & 1) != 0 ? width : -width
        let t = Float(i) / Float(segmentCount)
        let p2 = b3OffsetPos(pB, b3MulAdd(b3MulSV(-t * length, axis), side, perp2))
        draw.pointee.DrawSegmentFcn!(p1, p2, color, draw.pointee.context)
        p1 = p2
    }

    // Ground plane
    let rest = b3OffsetPos(pB, b3MulSV(-joint.pointee.restLength, axis))
    let tick: Float = 1.5 * width
    draw.pointee.DrawSegmentFcn!(
        b3OffsetPos(rest, b3MulSV(-tick, perp1)), b3OffsetPos(rest, b3MulSV(tick, perp1)), b3_colorWhite, draw.pointee.context
    )
    draw.pointee.DrawSegmentFcn!(
        b3OffsetPos(rest, b3MulSV(-tick, perp2)), b3OffsetPos(rest, b3MulSV(tick, perp2)), b3_colorWhite, draw.pointee.context
    )

    if b3Length(b3SubPos(pA, foot)) > B3_LINEAR_SLOP {
        draw.pointee.DrawSegmentFcn!(foot, pA, b3_colorDimGray, draw.pointee.context)
    }

    draw.pointee.DrawPointFcn!(pA, 6.0, color, draw.pointee.context)
    draw.pointee.DrawSegmentFcn!(pA, b3OffsetPos(pA, b3MulSV(0.5 * scale, joint.pointee.normal)), b3_colorOrange, draw.pointee.context)

    if draw.pointee.drawJointExtras {
        // snprintf( buffer, 96, "length = %.3f, rest = %.3f, f = %.1f, v = %.3f", length, joint->restLength, force, joint->velocity )
        b3DrawFormat(96) { buffer in
            buffer.append("length = ")
            buffer.appendFixed(length, 3)
            buffer.append(", rest = ")
            buffer.appendFixed(joint.pointee.restLength, 3)
            buffer.append(", f = ")
            buffer.appendFixed(force, 1)
            buffer.append(", v = ")
            buffer.appendFixed(joint.pointee.velocity, 3)
            draw.pointee.DrawStringFcn!(pB, buffer.string, color, draw.pointee.context)
        }
    }
}
