//
//  TireJoint.swift
//  Physics3D
//
//  Box3D's tire_joint.c (lines 1-543): the tire joint's public API, its
//  force, the statics `b3GetTireContactRadius`, `b3ComputeSuspensionLength`
//  and `b3ComputeAxialMass`, and its prepare, warm start, solve and draw
//  functions. Recording (`B3_REC`) is left out.
//
//  The draw's `snprintf` is PhysicsWorld+Draw.swift's `b3DrawFormat`.
//  SPDX-FileCopyrightText: 2026 Erin Catto
//  SPDX-License-Identifier: MIT
//

/// Used to clamp the dot product between the suspension axis and the contact normal. Limits the effect of the normal
/// on the suspension compression.
let B3_TIRE_MIN_COSINE: Float = 0.25

/// Set the contact point on body A, in body A's frame, and the contact normal in world space.
public func b3TireJoint_SetContact(_ jointId: b3JointId, _ localPointA: b3Vec3, _ normal: b3Vec3) {
    guard B3_CHECK_INPUT(b3IsValidVec3(localPointA)) else { return }
    guard B3_CHECK_INPUT(b3IsValidVec3(normal) && b3IsNormalized(normal)) else { return }

    let world = b3GetWorld(Int32(jointId.world0))
    let base = b3GetJointSimCheckType(jointId, b3_tireJoint)
    let joint = base.tireJoint

    let rotationA = b3GetBodyTransform(world, base.pointee.bodyIdA).q
    let localNormal = b3InvRotateVector(rotationA, normal)

    let p = base.pointee.localFrameA.p
    let n = joint.pointee.localNormal
    if p.x == localPointA.x && p.y == localPointA.y && p.z == localPointA.z && n.x == localNormal.x && n.y == localNormal.y
        && n.z == localNormal.z
    {
        return
    }

    base.pointee.localFrameA.p = localPointA
    joint.pointee.localNormal = localNormal
}

/// Get the contact normal in world space.
public func b3TireJoint_GetNormal(_ jointId: b3JointId) -> b3Vec3 {
    let world = b3GetWorld(Int32(jointId.world0))
    let base = b3GetJointSimCheckType(jointId, b3_tireJoint)
    let rotationA = b3GetBodyTransform(world, base.pointee.bodyIdA).q
    return b3RotateVector(rotationA, base.tireJoint.pointee.localNormal)
}

/// Set the brake force, usually in newtons.
public func b3TireJoint_SetBrakeForce(_ jointId: b3JointId, _ force: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(force) && force >= 0.0) else { return }

    let base = b3GetJointSimCheckType(jointId, b3_tireJoint)
    if base.tireJoint.pointee.brakeForce == force {
        return
    }

    base.tireJoint.pointee.brakeForce = force
}

/// Get the brake force, usually in newtons.
public func b3TireJoint_GetBrakeForce(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_tireJoint)
    return base.tireJoint.pointee.brakeForce
}

// Distance of contact point to the axle accounting for lean. Equal to the wheel radius
// when lean is zero.
private func b3GetTireContactRadius(_ joint: UnsafeMutablePointer<b3TireJoint>, _ normal: b3Vec3, _ axle: b3Vec3) -> Float {
    let lean = b3Dot(normal, axle)
    let upright = b3MaxFloat(0.0, 1.0 - lean * lean).squareRoot()
    return (joint.pointee.radius - joint.pointee.halfWidth) * upright + joint.pointee.halfWidth
}

private func b3ComputeSuspensionLength(
    _ base: UnsafeMutablePointer<b3JointSim>, _ transformA: b3WorldTransform, _ transformB: b3WorldTransform
) -> Float {
    let joint = base.tireJoint
    let pA = b3TransformWorldPoint(transformA, base.pointee.localFrameA.p)
    let mount = b3TransformWorldPoint(transformB, base.pointee.localFrameB.p)
    let normal = b3RotateVector(transformA.q, joint.pointee.localNormal)
    let frameQB = b3MulQuat(transformB.q, base.pointee.localFrameB.q)
    let axis = b3RotateVector(frameQB, b3Vec3_axisX)
    let axle = b3RotateVector(frameQB, b3Vec3_axisZ)
    let cosine = b3MaxFloat(b3Dot(axis, normal), B3_TIRE_MIN_COSINE)
    let clearance = b3Dot(b3SubPos(mount, pA), normal) - b3GetTireContactRadius(joint, normal, axle)
    return clearance / cosine
}

/// Get the suspension length: the distance from the mount to the wheel center along the suspension axis.
public func b3TireJoint_GetSuspensionLength(_ jointId: b3JointId) -> Float {
    let world = b3GetWorld(Int32(jointId.world0))
    let base = b3GetJointSimCheckType(jointId, b3_tireJoint)
    let transformA = b3GetBodyTransform(world, base.pointee.bodyIdA)
    let transformB = b3GetBodyTransform(world, base.pointee.bodyIdB)
    return b3ComputeSuspensionLength(base, transformA, transformB)
}

/// Get the normal force, usually in newtons.
public func b3TireJoint_GetNormalForce(_ jointId: b3JointId) -> Float {
    let world = b3GetWorld(Int32(jointId.world0))
    let base = b3GetJointSimCheckType(jointId, b3_tireJoint)
    return world.pointee.inv_h * (base.tireJoint.pointee.suspensionImpulse + base.tireJoint.pointee.stopImpulse)
}

/// Get the lateral force, usually in newtons.
public func b3TireJoint_GetLateralForce(_ jointId: b3JointId) -> Float {
    let world = b3GetWorld(Int32(jointId.world0))
    let base = b3GetJointSimCheckType(jointId, b3_tireJoint)
    return world.pointee.inv_h * base.tireJoint.pointee.lateralImpulse
}

/// Get the rolling force, usually in newtons.
public func b3TireJoint_GetRollingForce(_ jointId: b3JointId) -> Float {
    let world = b3GetWorld(Int32(jointId.world0))
    let base = b3GetJointSimCheckType(jointId, b3_tireJoint)
    return world.pointee.inv_h * base.tireJoint.pointee.rollingImpulse
}

/// Is the tire friction saturated?
public func b3TireJoint_IsSaturated(_ jointId: b3JointId) -> Bool {
    let base = b3GetJointSimCheckType(jointId, b3_tireJoint)
    return base.tireJoint.pointee.saturated
}

/// Get the suspension impulse, usually in newton-seconds.
public func b3TireJoint_GetSuspensionImpulse(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_tireJoint)
    return base.tireJoint.pointee.suspensionImpulse
}

/// Get the bump stop impulse, usually in newton-seconds.
public func b3TireJoint_GetStopImpulse(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_tireJoint)
    return base.tireJoint.pointee.stopImpulse
}

/// Get the lateral impulse, usually in newton-seconds.
public func b3TireJoint_GetLateralImpulse(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_tireJoint)
    return base.tireJoint.pointee.lateralImpulse
}

/// Get the rolling impulse, usually in newton-seconds.
public func b3TireJoint_GetRollingImpulse(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_tireJoint)
    return base.tireJoint.pointee.rollingImpulse
}

func b3GetTireJointForce(_ world: UnsafeMutablePointer<b3World>, _ base: UnsafeMutablePointer<b3JointSim>) -> b3Vec3 {
    let joint = base.tireJoint
    var impulse = b3MulSV(joint.pointee.suspensionImpulse + joint.pointee.stopImpulse, joint.pointee.normal)
    impulse = b3MulAdd(impulse, joint.pointee.lateralImpulse, joint.pointee.lateralAxis)
    impulse = b3MulAdd(impulse, joint.pointee.rollingImpulse, joint.pointee.rollingAxis)
    return b3MulSV(world.pointee.inv_h, impulse)
}

private func b3ComputeAxialMass(
    _ mA: Float, _ mB: Float, _ iA: b3Matrix3, _ iB: b3Matrix3, _ rA: b3Vec3, _ rB: b3Vec3, _ axis: b3Vec3
) -> Float {
    let rnA = b3Cross(rA, axis)
    let rnB = b3Cross(rB, axis)
    let k = mA + mB + b3Dot(rnA, b3MulMV(iA, rnA)) + b3Dot(rnB, b3MulMV(iB, rnB))
    return k > 0.0 ? 1.0 / k : 0.0
}

func b3PrepareTireJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>) {
    B3_ASSERT(base.pointee.type == b3_tireJoint)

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

    let mA = bodySimA.pointee.invMass
    let mB = bodySimB.pointee.invMass
    let iA = bodySimA.pointee.invInertiaWorld
    let iB = bodySimB.pointee.invInertiaWorld

    base.pointee.invMassA = mA
    base.pointee.invMassB = mB
    base.pointee.invIA = iA
    base.pointee.invIB = iB

    let joint = base.tireJoint
    joint.pointee.indexA = bodyA.pointee.setIndex == b3_awakeSet ? localIndexA : B3_NULL_INDEX
    joint.pointee.indexB = bodyB.pointee.setIndex == b3_awakeSet ? localIndexB : B3_NULL_INDEX

    let qA = bodySimA.pointee.transform.q
    let qB = bodySimB.pointee.transform.q
    let frameQB = b3MulQuat(qB, base.pointee.localFrameB.q)

    joint.pointee.originA = b3RotateVector(qA, b3Sub(base.pointee.localFrameA.p, bodySimA.pointee.localCenter))
    joint.pointee.mountB = b3RotateVector(qB, b3Sub(base.pointee.localFrameB.p, bodySimB.pointee.localCenter))
    joint.pointee.axis = b3RotateVector(frameQB, b3Vec3_axisX)
    joint.pointee.deltaCenter = b3SubPos(bodySimB.pointee.center, bodySimA.pointee.center)

    let normal = b3RotateVector(qA, joint.pointee.localNormal)
    joint.pointee.normal = normal
    joint.pointee.cosine = b3MaxFloat(b3Dot(joint.pointee.axis, normal), B3_TIRE_MIN_COSINE)

    let axle = b3RotateVector(frameQB, b3Vec3_axisZ)
    joint.pointee.contactRadius = b3GetTireContactRadius(joint, normal, axle)

    let separation = b3Sub(b3Add(joint.pointee.deltaCenter, joint.pointee.mountB), joint.pointee.originA)
    let clearance = b3Dot(separation, normal) - joint.pointee.contactRadius
    let length = b3ClampFloat(clearance / joint.pointee.cosine, 0.0, joint.pointee.maxLength)

    let wheelContact = b3Sub(b3MulSub(joint.pointee.mountB, length, joint.pointee.axis), b3MulSV(joint.pointee.contactRadius, normal))
    joint.pointee.anchorB = wheelContact

    let contactFromA = b3Add(joint.pointee.deltaCenter, wheelContact)
    let height = b3Dot(b3Sub(contactFromA, joint.pointee.originA), normal)
    joint.pointee.anchorA = b3MulSub(contactFromA, height, normal)
    joint.pointee.frictionAnchorB = b3MulAdd(wheelContact, joint.pointee.forceHeight, normal)

    var lateral = b3MulSub(axle, b3Dot(axle, normal), normal)
    var lateralLength: Float = 0
    lateral = b3GetLengthAndNormalize(&lateralLength, lateral)
    if lateralLength < 0.1 {
        lateral = b3Perp(normal)
    }
    joint.pointee.lateralAxis = lateral
    joint.pointee.rollingAxis = b3Cross(normal, lateral)

    joint.pointee.normalMass = b3ComputeAxialMass(mA, mB, iA, iB, joint.pointee.anchorA, joint.pointee.anchorB, normal)
    joint.pointee.lateralMass = b3ComputeAxialMass(mA, mB, iA, iB, joint.pointee.anchorA, joint.pointee.frictionAnchorB, lateral)
    joint.pointee.rollingMass =
        b3ComputeAxialMass(mA, mB, iA, iB, joint.pointee.anchorA, joint.pointee.frictionAnchorB, joint.pointee.rollingAxis)

    // Softness for extension, compression, and bottom out.
    joint.pointee.springSoftness = b3MakeSoft(joint.pointee.hertz, joint.pointee.dampingRatio, context.pointee.h)
    joint.pointee.bumpSoftness = b3MakeSoft(joint.pointee.hertz, joint.pointee.bumpDampingRatio, context.pointee.h)
    joint.pointee.stopSoftness = b3MakeSoft(joint.pointee.stopHertz, joint.pointee.stopDampingRatio, context.pointee.h)

    if context.pointee.enableWarmStarting == false {
        joint.pointee.suspensionImpulse = 0.0
        joint.pointee.stopImpulse = 0.0
        joint.pointee.lateralImpulse = 0.0
        joint.pointee.rollingImpulse = 0.0
    }
}

func b3WarmStartTireJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>) {
    B3_ASSERT(base.pointee.type == b3_tireJoint)

    let mA = base.pointee.invMassA
    let mB = base.pointee.invMassB
    let iA = base.pointee.invIA
    let iB = base.pointee.invIB

    let joint = base.tireJoint

    var dummyState = b3_identityBodyState

    withUnsafeMutablePointer(to: &dummyState) { dummyState in
        let stateA = joint.pointee.indexA == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexA)
        let stateB = joint.pointee.indexB == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexB)

        let normalImpulse = b3MulSV(joint.pointee.suspensionImpulse + joint.pointee.stopImpulse, joint.pointee.normal)
        var frictionImpulse = b3MulSV(joint.pointee.lateralImpulse, joint.pointee.lateralAxis)
        frictionImpulse = b3MulAdd(frictionImpulse, joint.pointee.rollingImpulse, joint.pointee.rollingAxis)
        let linearImpulse = b3Add(normalImpulse, frictionImpulse)

        let angularImpulseA = b3Cross(joint.pointee.anchorA, linearImpulse)
        let angularImpulseB = b3Add(b3Cross(joint.pointee.anchorB, normalImpulse), b3Cross(joint.pointee.frictionAnchorB, frictionImpulse))

        if (stateA.pointee.flags & b3_dynamicFlag) != 0 {
            stateA.pointee.linearVelocity = b3MulSub(stateA.pointee.linearVelocity, mA, linearImpulse)
            stateA.pointee.angularVelocity = b3Sub(stateA.pointee.angularVelocity, b3MulMV(iA, angularImpulseA))
        }

        if (stateB.pointee.flags & b3_dynamicFlag) != 0 {
            stateB.pointee.linearVelocity = b3MulAdd(stateB.pointee.linearVelocity, mB, linearImpulse)
            stateB.pointee.angularVelocity = b3Add(stateB.pointee.angularVelocity, b3MulMV(iB, angularImpulseB))
        }
    }
}

func b3SolveTireJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>, _ useBias: Bool) {
    B3_ASSERT(base.pointee.type == b3_tireJoint)

    let mA = base.pointee.invMassA
    let mB = base.pointee.invMassB
    let iA = base.pointee.invIA
    let iB = base.pointee.invIB

    let joint = base.tireJoint

    var dummyState = b3_identityBodyState

    withUnsafeMutablePointer(to: &dummyState) { dummyState in
        let stateA = joint.pointee.indexA == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexA)
        let stateB = joint.pointee.indexB == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexB)

        var vA = stateA.pointee.linearVelocity
        var wA = stateA.pointee.angularVelocity
        var vB = stateB.pointee.linearVelocity
        var wB = stateB.pointee.angularVelocity

        let normal = joint.pointee.normal
        let anchorA = joint.pointee.anchorA
        let anchorB = joint.pointee.anchorB

        let originA = b3RotateVector(stateA.pointee.deltaRotation, joint.pointee.originA)
        let mountB = b3RotateVector(stateB.pointee.deltaRotation, joint.pointee.mountB)
        let dp = b3Sub(stateB.pointee.deltaPosition, stateA.pointee.deltaPosition)
        let separation = b3Add(b3Add(dp, joint.pointee.deltaCenter), b3Sub(mountB, originA))
        let clearance = b3Dot(separation, normal) - joint.pointee.contactRadius
        let length = clearance / joint.pointee.cosine

        // Suspension
        do {
            let oldImpulse = joint.pointee.suspensionImpulse
            var newImpulse: Float = 0.0

            if joint.pointee.hertz > 0.0 && length <= joint.pointee.maxLength {
                let c = clearance - joint.pointee.restLength * joint.pointee.cosine
                let vn = b3Dot(b3Sub(b3Add(vB, b3Cross(wB, anchorB)), b3Add(vA, b3Cross(wA, anchorA))), normal)

                // Used different softness for compression and extension. Lower damping on compression to smooth the ride.
                let softness = vn < 0.0 ? joint.pointee.bumpSoftness : joint.pointee.springSoftness
                let impulse = -softness.massScale * joint.pointee.normalMass * (vn + softness.biasRate * c) - softness.impulseScale * oldImpulse
                let maxImpulse = context.pointee.h * joint.pointee.maxSuspensionForce
                newImpulse = b3ClampFloat(oldImpulse + impulse, 0.0, maxImpulse)
            }

            joint.pointee.suspensionImpulse = newImpulse
            let impulse = newImpulse - oldImpulse

            let P = b3MulSV(impulse, normal)
            vA = b3MulSub(vA, mA, P)
            wA = b3Sub(wA, b3MulMV(iA, b3Cross(anchorA, P)))
            vB = b3MulAdd(vB, mB, P)
            wB = b3Add(wB, b3MulMV(iB, b3Cross(anchorB, P)))
        }

        // Bottom out
        do {
            var bias: Float = 0.0
            var massScale: Float = 1.0
            var impulseScale: Float = 0.0

            var active = true
            if joint.pointee.stopHertz > 0.0 {
                // Bottom out?
                active = clearance <= 0.0
                bias = joint.pointee.stopSoftness.massScale * joint.pointee.stopSoftness.biasRate * clearance
                massScale = joint.pointee.stopSoftness.massScale
                impulseScale = joint.pointee.stopSoftness.impulseScale
            } else if clearance > 0.0 {
                // Speculative
                bias = clearance * context.pointee.inv_h
            } else if useBias {
                let softness = joint.pointee.indexA == B3_NULL_INDEX ? context.pointee.staticSoftness : context.pointee.contactSoftness
                bias = b3MaxFloat(softness.massScale * softness.biasRate * clearance, -context.pointee.world!.pointee.contactSpeed)
                massScale = softness.massScale
                impulseScale = softness.impulseScale
            }

            let vn = b3Dot(b3Sub(b3Add(vB, b3Cross(wB, anchorB)), b3Add(vA, b3Cross(wA, anchorA))), normal)
            var impulse = -joint.pointee.normalMass * (massScale * vn + bias) - impulseScale * joint.pointee.stopImpulse
            let newImpulse: Float = active ? b3MaxFloat(joint.pointee.stopImpulse + impulse, 0.0) : 0.0
            impulse = newImpulse - joint.pointee.stopImpulse
            joint.pointee.stopImpulse = newImpulse

            let P = b3MulSV(impulse, normal)
            vA = b3MulSub(vA, mA, P)
            wA = b3Sub(wA, b3MulMV(iA, b3Cross(anchorA, P)))
            vB = b3MulAdd(vB, mB, P)
            wB = b3Add(wB, b3MulMV(iB, b3Cross(anchorB, P)))
        }

        // Friction. Technically shouldn't eval during bias, but testing shows it works better with it and performance
        // doesn't matter much for this joint.
        do {
            let frictionAnchorB = joint.pointee.frictionAnchorB
            let lateral = joint.pointee.lateralAxis
            let rolling = joint.pointee.rollingAxis

            let normalImpulse = joint.pointee.suspensionImpulse + joint.pointee.stopImpulse

            let dv = b3Sub(b3Add(vB, b3Cross(wB, frictionAnchorB)), b3Add(vA, b3Cross(wA, anchorA)))
            var lateralImpulse = joint.pointee.lateralImpulse - joint.pointee.lateralMass * b3Dot(dv, lateral)
            var rollingImpulse = joint.pointee.rollingImpulse - joint.pointee.rollingMass * b3Dot(dv, rolling)

            // Braking.
            let maxBrakeImpulse = context.pointee.h * joint.pointee.brakeForce + joint.pointee.rollingResistance * normalImpulse
            rollingImpulse = b3ClampFloat(rollingImpulse, -maxBrakeImpulse, maxBrakeImpulse)

            // Lateral and longitudinal friction. Restricted to an ellipse.
            let maxLateral = joint.pointee.lateralFriction * normalImpulse
            let maxRolling = joint.pointee.rollingFriction * normalImpulse
            var saturated = false
            if maxLateral > 0.0 && maxRolling > 0.0 {
                let x = lateralImpulse / maxLateral
                let y = rollingImpulse / maxRolling
                let s2 = x * x + y * y
                if s2 > 1.0 {
                    let s = 1.0 / s2.squareRoot()
                    lateralImpulse *= s
                    rollingImpulse *= s
                    saturated = true
                }
            } else {
                lateralImpulse = b3ClampFloat(lateralImpulse, -maxLateral, maxLateral)
                rollingImpulse = b3ClampFloat(rollingImpulse, -maxRolling, maxRolling)
            }

            joint.pointee.saturated = saturated

            let deltaLateral = lateralImpulse - joint.pointee.lateralImpulse
            let deltaRolling = rollingImpulse - joint.pointee.rollingImpulse
            joint.pointee.lateralImpulse = lateralImpulse
            joint.pointee.rollingImpulse = rollingImpulse

            let P = b3MulAdd(b3MulSV(deltaLateral, lateral), deltaRolling, rolling)
            vA = b3MulSub(vA, mA, P)
            wA = b3Sub(wA, b3MulMV(iA, b3Cross(anchorA, P)))
            vB = b3MulAdd(vB, mB, P)
            wB = b3Add(wB, b3MulMV(iB, b3Cross(frictionAnchorB, P)))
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

func b3DrawTireJoint(
    _ draw: UnsafeMutablePointer<b3DebugDraw>, _ world: UnsafeMutablePointer<b3World>, _ base: UnsafeMutablePointer<b3JointSim>,
    _ transformA: b3WorldTransform, _ transformB: b3WorldTransform, _ scale: Float
) {
    B3_ASSERT(base.pointee.type == b3_tireJoint)
    _ = scale

    let joint = base.tireJoint

    let frameQB = b3MulQuat(transformB.q, base.pointee.localFrameB.q)
    let axis = b3RotateVector(frameQB, b3Vec3_axisX)
    let axle = b3RotateVector(frameQB, b3Vec3_axisZ)
    let normal = b3RotateVector(transformA.q, joint.pointee.localNormal)
    let pA = b3TransformWorldPoint(transformA, base.pointee.localFrameA.p)
    let mount = b3TransformWorldPoint(transformB, base.pointee.localFrameB.p)

    let length = b3ComputeSuspensionLength(base, transformA, transformB)
    let drawLength = b3ClampFloat(length, 0.0, joint.pointee.maxLength)
    let hub = b3OffsetPos(mount, b3MulSV(-drawLength, axis))

    let normalForce = world.pointee.inv_h * (joint.pointee.suspensionImpulse + joint.pointee.stopImpulse)

    let color: b3HexColor
    if normalForce == 0.0 {
        color = b3_colorGray
    } else if joint.pointee.saturated {
        color = b3_colorRed
    } else if joint.pointee.stopImpulse > 0.0 {
        color = b3_colorOrange
    } else {
        color = b3_colorLimeGreen
    }

    draw.pointee.DrawSegmentFcn!(mount, hub, b3_colorWhite, draw.pointee.context)
    draw.pointee.DrawPointFcn!(mount, 5.0, b3_colorWhite, draw.pointee.context)

    var u = b3Cross(axle, axis)
    var ul: Float = 0
    u = b3GetLengthAndNormalize(&ul, u)
    let v = b3Cross(axle, u)

    let segmentCount: Int32 = 16
    let radius = joint.pointee.radius
    var p1 = b3OffsetPos(hub, b3MulSV(radius, u))
    var i: Int32 = 1
    while i <= segmentCount {
        defer { i += 1 }
        let angle = 2.0 * B3_PI * Float(i) / Float(segmentCount)
        let cs = b3ComputeCosSin(angle)
        let offset = b3MulAdd(b3MulSV(radius * cs.cosine, u), radius * cs.sine, v)
        let p2 = b3OffsetPos(hub, offset)
        draw.pointee.DrawSegmentFcn!(p1, p2, color, draw.pointee.context)
        p1 = p2
    }

    draw.pointee.DrawPointFcn!(pA, 6.0, color, draw.pointee.context)
    draw.pointee.DrawSegmentFcn!(pA, b3OffsetPos(pA, b3MulSV(0.25 * radius, normal)), b3_colorOrange, draw.pointee.context)

    if draw.pointee.drawJointExtras {
        b3DrawFormat(128) { buffer in
            // snprintf( buffer, 128, "L = %.3f, N = %.0f, lat = %.0f, roll = %.0f", length, normalForce,
            //           world->inv_h * joint->lateralImpulse, world->inv_h * joint->rollingImpulse )
            buffer.append("L = ")
            buffer.appendFixed(length, 3)
            buffer.append(", N = ")
            buffer.appendFixed(normalForce, 0)
            buffer.append(", lat = ")
            buffer.appendFixed(world.pointee.inv_h * joint.pointee.lateralImpulse, 0)
            buffer.append(", roll = ")
            buffer.appendFixed(world.pointee.inv_h * joint.pointee.rollingImpulse, 0)
            draw.pointee.DrawStringFcn!(hub, buffer.string, color, draw.pointee.context)
        }
    }
}
