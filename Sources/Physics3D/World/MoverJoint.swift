//
//  MoverJoint.swift
//  Physics3D
//
//  Box3D's mover_joint.c, all of it (lines 1-288): the public
//  `b3MoverJoint_*` API, the force getter, the joint's prepare, warm start,
//  solve and draw functions, and the file's statics `b3LerpColor` and
//  `b3DrawArrow`. Recording (`B3_REC`) is left out.
//  SPDX-FileCopyrightText: 2026 Erin Catto
//  SPDX-License-Identifier: MIT
//

/// Set the desired relative linear velocity, usually in meters per second.
public func b3MoverJoint_SetLinearVelocity(_ jointId: b3JointId, _ velocity: b3Vec3) {
    guard B3_CHECK_INPUT(b3IsValidVec3(velocity)) else { return }

    let joint = b3GetJointSimCheckType(jointId, b3_moverJoint)
    joint.moverJoint.pointee.linearVelocity = velocity
}

/// Get the desired relative linear velocity, usually in meters per second.
public func b3MoverJoint_GetLinearVelocity(_ jointId: b3JointId) -> b3Vec3 {
    let joint = b3GetJointSimCheckType(jointId, b3_moverJoint)
    return joint.moverJoint.pointee.linearVelocity
}

/// Set the joint maximum force, usually in newtons.
public func b3MoverJoint_SetMaxVelocityForce(_ jointId: b3JointId, _ maxForce: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(maxForce) && maxForce >= 0.0) else { return }

    let joint = b3GetJointSimCheckType(jointId, b3_moverJoint)
    joint.moverJoint.pointee.maxForce = maxForce
}

/// Get the joint maximum force, usually in newtons.
public func b3MoverJoint_GetMaxVelocityForce(_ jointId: b3JointId) -> Float {
    let joint = b3GetJointSimCheckType(jointId, b3_moverJoint)
    return joint.moverJoint.pointee.maxForce
}

func b3GetMoverJointForce(_ world: UnsafeMutablePointer<b3World>, _ base: UnsafeMutablePointer<b3JointSim>) -> b3Vec3 {
    let joint = base.moverJoint
    let P = b3Blend2(joint.pointee.impulse.x, joint.pointee.axisX, joint.pointee.impulse.y, joint.pointee.axisZ)
    return b3MulSV(world.pointee.inv_h, P)
}

func b3PrepareMoverJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>) {
    B3_ASSERT(base.pointee.type == b3_moverJoint)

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

    let mA = bodySimA.pointee.invMass
    let mB = bodySimB.pointee.invMass

    base.pointee.invMassA = mA
    base.pointee.invMassB = mB
    base.pointee.invIA = b3Mat3_zero
    base.pointee.invIB = b3Mat3_zero

    let joint = base.moverJoint
    joint.pointee.indexA = bodyA.pointee.setIndex == b3_awakeSet ? localIndexA : B3_NULL_INDEX
    joint.pointee.indexB = bodyB.pointee.setIndex == b3_awakeSet ? localIndexB : B3_NULL_INDEX

    let quatB = b3MulQuat(bodySimB.pointee.transform.q, base.pointee.localFrameB.q)
    let matrixB = b3MakeMatrixFromQuat(quatB)
    joint.pointee.axisX = matrixB.cx
    joint.pointee.axisZ = matrixB.cz

    let k = mA + mB
    joint.pointee.linearMass = k > 0.0 ? 1.0 / k : 0.0

    if context.pointee.enableWarmStarting == false {
        joint.pointee.impulse = b3Vec2(x: 0, y: 0)
    }
}

func b3WarmStartMoverJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>) {
    B3_ASSERT(base.pointee.type == b3_moverJoint)

    let mA = base.pointee.invMassA
    let mB = base.pointee.invMassB

    let joint = base.moverJoint

    // dummy state for static bodies
    var dummyState = b3_identityBodyState

    withUnsafeMutablePointer(to: &dummyState) { dummyState in
        let stateA = joint.pointee.indexA == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexA)
        let stateB = joint.pointee.indexB == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexB)

        let P = b3Blend2(joint.pointee.impulse.x, joint.pointee.axisX, joint.pointee.impulse.y, joint.pointee.axisZ)
        if stateA.pointee.flags & b3_dynamicFlag != 0 {
            stateA.pointee.linearVelocity = b3MulSub(stateA.pointee.linearVelocity, mA, P)
        }

        if stateB.pointee.flags & b3_dynamicFlag != 0 {
            stateB.pointee.linearVelocity = b3MulAdd(stateB.pointee.linearVelocity, mB, P)
        }
    }
}

func b3SolveMoverJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>) {
    B3_ASSERT(base.pointee.type == b3_moverJoint)

    let mA = base.pointee.invMassA
    let mB = base.pointee.invMassB

    // dummy state for static bodies
    var dummyState = b3_identityBodyState

    let joint = base.moverJoint

    withUnsafeMutablePointer(to: &dummyState) { dummyState in
        let stateA = joint.pointee.indexA == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexA)
        let stateB = joint.pointee.indexB == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexB)

        var vA = stateA.pointee.linearVelocity
        var vB = stateB.pointee.linearVelocity

        let maxForce = joint.pointee.maxForce
        let vr = b3Sub(b3Sub(vB, vA), joint.pointee.linearVelocity)
        let cdot = b3Vec2(x: b3Dot(vr, joint.pointee.axisX), y: b3Dot(vr, joint.pointee.axisZ))
        var deltaImpulse = b3MulSV2(-joint.pointee.linearMass, cdot)
        var newImpulse = b3Vec2(
            x: joint.pointee.impulse.x + deltaImpulse.x,
            y: joint.pointee.impulse.y + deltaImpulse.y
        )

        let maxImpulse = context.pointee.h * maxForce

        let lengthSquared = b3Dot2(newImpulse, newImpulse)
        if lengthSquared > maxImpulse * maxImpulse {
            let scale = maxImpulse / lengthSquared.squareRoot()
            newImpulse.x *= scale
            newImpulse.y *= scale
        }

        deltaImpulse = b3Sub2(newImpulse, joint.pointee.impulse)
        joint.pointee.impulse = newImpulse

        let P = b3Blend2(deltaImpulse.x, joint.pointee.axisX, deltaImpulse.y, joint.pointee.axisZ)
        vA = b3MulSub(vA, mA, P)
        vB = b3MulAdd(vB, mB, P)

        if stateA.pointee.flags & b3_dynamicFlag != 0 {
            stateA.pointee.linearVelocity = vA
        }

        if stateB.pointee.flags & b3_dynamicFlag != 0 {
            stateB.pointee.linearVelocity = vB
        }
    }
}

/// C's `(uint32_t)` of a float as arm64 converts it (`fcvtzu`): toward
/// zero, saturating, NaN to zero. Only colour channels reach it here.
@inline(__always)
private func b3TruncateToUInt32(_ f: Float) -> UInt32 {
    if f.isNaN || f <= 0.0 {
        return 0
    }
    if f >= 4_294_967_296.0 {
        return UInt32.max
    }
    return UInt32(f)
}

func b3LerpColor(_ a: b3HexColor, _ b: b3HexColor, _ t: Float) -> b3HexColor {
    var result: UInt32 = 0
    var shift: UInt32 = 0
    while shift < 24 {
        defer { shift += 8 }
        let ca = Float((a.rawValue >> shift) & 0xFF)
        let cb = Float((b.rawValue >> shift) & 0xFF)
        let c = b3TruncateToUInt32(b3LerpFloat(ca, cb, t) + 0.5)
        result |= c << shift
    }
    return b3HexColor(rawValue: result)
}

func b3DrawArrow(
    _ draw: UnsafeMutablePointer<b3DebugDraw>, _ a: b3Pos, _ b: b3Pos, _ planeNormal: b3Vec3, _ size: Float, _ color: b3HexColor
) {
    draw.pointee.DrawSegmentFcn!(a, b, color, draw.pointee.context)

    let shaft = b3SubPos(b, a)
    let shaftLen = b3Length(shaft)
    if shaftLen < 1e-6 {
        return
    }

    let dir = b3Vec3(x: shaft.x / shaftLen, y: shaft.y / shaftLen, z: shaft.z / shaftLen)
    let headLen = size

    let perp = b3Normalize(b3Cross(planeNormal, dir))
    let backFromTip = b3MulSV(-headLen, dir)
    let sideStep = b3MulSV(headLen * 0.5, perp)
    let tip1 = b3OffsetPos(b, b3Add(backFromTip, sideStep))
    let tip2 = b3OffsetPos(b, b3Sub(backFromTip, sideStep))
    draw.pointee.DrawSegmentFcn!(b, tip1, color, draw.pointee.context)
    draw.pointee.DrawSegmentFcn!(b, tip2, color, draw.pointee.context)
}

func b3DrawMoverJoint(
    _ draw: UnsafeMutablePointer<b3DebugDraw>, _ world: UnsafeMutablePointer<b3World>, _ base: UnsafeMutablePointer<b3JointSim>,
    _ transformA: b3WorldTransform, _ transformB: b3WorldTransform
) {
    B3_ASSERT(base.pointee.type == b3_moverJoint)
    _ = transformA

    let joint = base.moverJoint

    let frameB = b3MulWorldTransforms(transformB, base.pointee.localFrameB)
    let matrixB = b3MakeMatrixFromQuat(frameB.q)
    let axisX = matrixB.cx
    let axisZ = matrixB.cz

    let bodyA = b3Array_Get(world.pointee.bodies, base.pointee.bodyIdA)
    let bodyB = b3Array_Get(world.pointee.bodies, base.pointee.bodyIdB)
    let stateA = b3GetBodyState(world, bodyA)
    let stateB = b3GetBodyState(world, bodyB)
    let vA = stateA != nil ? stateA!.pointee.linearVelocity : b3Vec3_zero
    let vB = stateB != nil ? stateB!.pointee.linearVelocity : b3Vec3_zero

    let velocityError = b3Sub(b3Sub(vB, vA), joint.pointee.linearVelocity)
    let planarVelocityError = b3Vec2(x: b3Dot(velocityError, axisX), y: b3Dot(velocityError, axisZ))
    let targetVelocity = b3Vec2(x: b3Dot(joint.pointee.linearVelocity, axisX), y: b3Dot(joint.pointee.linearVelocity, axisZ))

    // Colorize ring by ratio of velocity error magnitude to target speed.
    var color = b3_colorWhite
    let targetSpeed = b3Length2(targetVelocity)
    if targetSpeed > 0.0 {
        let t = b3ClampFloat(b3Length2(planarVelocityError) / targetSpeed, 0.0, 1.0)
        color = b3LerpColor(b3_colorWhite, b3_colorBlue, t)
    }

    let radius = draw.pointee.jointScale
    let rx = b3MulSV(radius, axisX)
    let rz = b3MulSV(radius, axisZ)
    let segmentCount: Int32 = 32
    let cs = b3ComputeCosSin(2.0 * B3_PI / Float(segmentCount))
    var x1: Float = 1.0, y1: Float = 0.0
    var p1 = b3OffsetPos(frameB.p, rx)
    var i: Int32 = 0
    while i < segmentCount {
        defer { i += 1 }
        let x2 = cs.cosine * x1 - cs.sine * y1
        let y2 = cs.sine * x1 + cs.cosine * y1
        let p2 = b3OffsetPos(frameB.p, b3Blend2(x2, rx, y2, rz))
        draw.pointee.DrawSegmentFcn!(p1, p2, color, draw.pointee.context)
        x1 = x2
        y1 = y2
        p1 = p2
    }

    if joint.pointee.maxForce > 0.0 {
        let force = b3Blend2(joint.pointee.impulse.x, rx, joint.pointee.impulse.y, rz)
        let dir = b3Normalize(force)
        let origin = b3OffsetPos(frameB.p, b3MulSV(-radius, dir))
        let scale = world.pointee.inv_h / joint.pointee.maxForce
        let tip = b3OffsetPos(origin, b3MulSV(scale, force))
        b3DrawArrow(draw, origin, tip, matrixB.cy, 0.1 * draw.pointee.jointScale, b3_colorWhite)
    }
}
