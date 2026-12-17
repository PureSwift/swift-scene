//
//  DistanceJoint.swift
//  Physics3D
//
//  Box3D's distance_joint.c (lines 1-616): the distance joint's public API,
//  its force, and its prepare, warm start, solve and draw functions.
//  Recording (`B3_REC`) is left out.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//

/// Set the rest length of a distance joint
/// @param jointId The id for a distance joint
/// @param length The new distance joint length
public func b3DistanceJoint_SetLength(_ jointId: b3JointId, _ length: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(length)) else { return }

    let base = b3GetJointSimCheckType(jointId, b3_distanceJoint)
    let joint = base.distanceJoint

    joint.pointee.length = b3ClampFloat(length, B3_LINEAR_SLOP, B3_HUGE)
    joint.pointee.impulse = 0.0
    joint.pointee.lowerImpulse = 0.0
    joint.pointee.upperImpulse = 0.0
}

/// Get the rest length of a distance joint
public func b3DistanceJoint_GetLength(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_distanceJoint)
    let joint = base.distanceJoint
    return joint.pointee.length
}

/// Enable joint limit. The limit only works if the joint spring is enabled. Otherwise the joint is rigid
/// and the limit has no effect.
public func b3DistanceJoint_EnableLimit(_ jointId: b3JointId, _ enableLimit: Bool) {
    let base = b3GetJointSimCheckType(jointId, b3_distanceJoint)
    let joint = base.distanceJoint
    joint.pointee.enableLimit = enableLimit
}

/// Is the distance joint limit enabled?
public func b3DistanceJoint_IsLimitEnabled(_ jointId: b3JointId) -> Bool {
    let joint = b3GetJointSimCheckType(jointId, b3_distanceJoint)
    return joint.distanceJoint.pointee.enableLimit
}

/// Set the minimum and maximum length parameters of a distance joint
public func b3DistanceJoint_SetLengthRange(_ jointId: b3JointId, _ minLength: Float, _ maxLength: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(minLength)) else { return }
    guard B3_CHECK_INPUT(b3IsValidFloat(maxLength)) else { return }

    let base = b3GetJointSimCheckType(jointId, b3_distanceJoint)
    let joint = base.distanceJoint

    let minLength = b3ClampFloat(minLength, B3_LINEAR_SLOP, B3_HUGE)
    let maxLength = b3ClampFloat(maxLength, B3_LINEAR_SLOP, B3_HUGE)
    joint.pointee.minLength = b3MinFloat(minLength, maxLength)
    joint.pointee.maxLength = b3MaxFloat(minLength, maxLength)
    joint.pointee.impulse = 0.0
    joint.pointee.lowerImpulse = 0.0
    joint.pointee.upperImpulse = 0.0
}

/// Get the distance joint minimum length
public func b3DistanceJoint_GetMinLength(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_distanceJoint)
    let joint = base.distanceJoint
    return joint.pointee.minLength
}

/// Get the distance joint maximum length
public func b3DistanceJoint_GetMaxLength(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_distanceJoint)
    let joint = base.distanceJoint
    return joint.pointee.maxLength
}

/// Get the current length of a distance joint
public func b3DistanceJoint_GetCurrentLength(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_distanceJoint)

    guard let world = b3GetUnlockedWorld(Int32(jointId.world0)) else {
        return 0.0
    }

    let transformA = b3GetBodyTransform(world, base.pointee.bodyIdA)
    let transformB = b3GetBodyTransform(world, base.pointee.bodyIdB)

    let pA = b3TransformWorldPoint(transformA, base.pointee.localFrameA.p)
    let pB = b3TransformWorldPoint(transformB, base.pointee.localFrameB.p)
    let d = b3SubPos(pB, pA)
    let length = b3Length(d)
    return length
}

/// Enable/disable the distance joint spring. When disabled the distance joint is rigid.
public func b3DistanceJoint_EnableSpring(_ jointId: b3JointId, _ enableSpring: Bool) {
    let base = b3GetJointSimCheckType(jointId, b3_distanceJoint)
    base.distanceJoint.pointee.enableSpring = enableSpring
}

/// Is the distance joint spring enabled?
public func b3DistanceJoint_IsSpringEnabled(_ jointId: b3JointId) -> Bool {
    let base = b3GetJointSimCheckType(jointId, b3_distanceJoint)
    return base.distanceJoint.pointee.enableSpring
}

/// Set the force range for the spring.
public func b3DistanceJoint_SetSpringForceRange(_ jointId: b3JointId, _ lowerForce: Float, _ upperForce: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(lowerForce)) else { return }
    guard B3_CHECK_INPUT(b3IsValidFloat(upperForce)) else { return }
    guard B3_CHECK_INPUT(lowerForce <= upperForce) else { return }

    let base = b3GetJointSimCheckType(jointId, b3_distanceJoint)
    base.distanceJoint.pointee.lowerSpringForce = lowerForce
    base.distanceJoint.pointee.upperSpringForce = upperForce
}

/// Get the force range for the spring. `lowerForce` and `upperForce` are C's out pointers.
public func b3DistanceJoint_GetSpringForceRange(_ jointId: b3JointId, _ lowerForce: inout Float, _ upperForce: inout Float) {
    let base = b3GetJointSimCheckType(jointId, b3_distanceJoint)
    lowerForce = base.distanceJoint.pointee.lowerSpringForce
    upperForce = base.distanceJoint.pointee.upperSpringForce
}

/// Set the spring stiffness in Hertz
public func b3DistanceJoint_SetSpringHertz(_ jointId: b3JointId, _ hertz: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(hertz)) else { return }

    let base = b3GetJointSimCheckType(jointId, b3_distanceJoint)
    base.distanceJoint.pointee.hertz = hertz
}

/// Set the spring damping ratio, non-dimensional
public func b3DistanceJoint_SetSpringDampingRatio(_ jointId: b3JointId, _ dampingRatio: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(dampingRatio)) else { return }

    let base = b3GetJointSimCheckType(jointId, b3_distanceJoint)
    base.distanceJoint.pointee.dampingRatio = dampingRatio
}

/// Get the spring Hertz
public func b3DistanceJoint_GetSpringHertz(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_distanceJoint)
    let joint = base.distanceJoint
    return joint.pointee.hertz
}

/// Get the spring damping ratio
public func b3DistanceJoint_GetSpringDampingRatio(_ jointId: b3JointId) -> Float {
    let base = b3GetJointSimCheckType(jointId, b3_distanceJoint)
    let joint = base.distanceJoint
    return joint.pointee.dampingRatio
}

/// Enable/disable the distance joint motor
public func b3DistanceJoint_EnableMotor(_ jointId: b3JointId, _ enableMotor: Bool) {
    let joint = b3GetJointSimCheckType(jointId, b3_distanceJoint)
    if enableMotor != joint.distanceJoint.pointee.enableMotor {
        joint.distanceJoint.pointee.enableMotor = enableMotor
        joint.distanceJoint.pointee.motorImpulse = 0.0
    }
}

/// Is the distance joint motor enabled?
public func b3DistanceJoint_IsMotorEnabled(_ jointId: b3JointId) -> Bool {
    let joint = b3GetJointSimCheckType(jointId, b3_distanceJoint)
    return joint.distanceJoint.pointee.enableMotor
}

/// Set the distance joint motor speed, usually in meters per second
public func b3DistanceJoint_SetMotorSpeed(_ jointId: b3JointId, _ motorSpeed: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(motorSpeed)) else { return }

    let joint = b3GetJointSimCheckType(jointId, b3_distanceJoint)
    joint.distanceJoint.pointee.motorSpeed = motorSpeed
}

/// Get the distance joint motor speed, usually in meters per second
public func b3DistanceJoint_GetMotorSpeed(_ jointId: b3JointId) -> Float {
    let joint = b3GetJointSimCheckType(jointId, b3_distanceJoint)
    return joint.distanceJoint.pointee.motorSpeed
}

/// Get the distance joint current motor force, usually in newtons
public func b3DistanceJoint_GetMotorForce(_ jointId: b3JointId) -> Float {
    let world = b3GetWorld(Int32(jointId.world0))
    let base = b3GetJointSimCheckType(jointId, b3_distanceJoint)
    return world.pointee.inv_h * base.distanceJoint.pointee.motorImpulse
}

/// Set the distance joint maximum motor force, usually in newtons
public func b3DistanceJoint_SetMaxMotorForce(_ jointId: b3JointId, _ force: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(force)) else { return }

    let joint = b3GetJointSimCheckType(jointId, b3_distanceJoint)
    joint.distanceJoint.pointee.maxMotorForce = force
}

/// Get the distance joint maximum motor force, usually in newtons
public func b3DistanceJoint_GetMaxMotorForce(_ jointId: b3JointId) -> Float {
    let joint = b3GetJointSimCheckType(jointId, b3_distanceJoint)
    return joint.distanceJoint.pointee.maxMotorForce
}

func b3GetDistanceJointForce(_ world: UnsafeMutablePointer<b3World>, _ base: UnsafeMutablePointer<b3JointSim>) -> b3Vec3 {
    let joint = base.distanceJoint

    let transformA = b3GetBodyTransform(world, base.pointee.bodyIdA)
    let transformB = b3GetBodyTransform(world, base.pointee.bodyIdB)

    let pA = b3TransformWorldPoint(transformA, base.pointee.localFrameA.p)
    let pB = b3TransformWorldPoint(transformB, base.pointee.localFrameB.p)
    let d = b3SubPos(pB, pA)
    let axis = b3Normalize(d)
    let force = (joint.pointee.impulse + joint.pointee.lowerImpulse - joint.pointee.upperImpulse + joint.pointee.motorImpulse) * world.pointee.inv_h
    return b3MulSV(force, axis)
}

// 1-D constrained system
// m (v2 - v1) = lambda
// v2 + (beta/h) * x1 + gamma * lambda = 0, gamma has units of inverse mass.
// x2 = x1 + h * v2

// 1-D mass-damper-spring system
// m (v2 - v1) + h * d * v2 + h * k *

// C = norm(p2 - p1) - L
// u = (p2 - p1) / norm(p2 - p1)
// Cdot = dot(u, v2 + cross(w2, r2) - v1 - cross(w1, r1))
// J = [-u -cross(r1, u) u cross(r2, u)]
// K = J * invM * JT
//   = invMass1 + invI1 * cross(r1, u)^2 + invMass2 + invI2 * cross(r2, u)^2

func b3PrepareDistanceJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>) {
    B3_ASSERT(base.pointee.type == b3_distanceJoint)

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

    let mA = bodySimA.pointee.invMass
    let iA = bodySimA.pointee.invInertiaWorld
    let mB = bodySimB.pointee.invMass
    let iB = bodySimB.pointee.invInertiaWorld

    base.pointee.invMassA = mA
    base.pointee.invMassB = mB
    base.pointee.invIA = iA
    base.pointee.invIB = iB

    let joint = base.distanceJoint

    joint.pointee.indexA = bodyA.pointee.setIndex == b3_awakeSet ? localIndexA : B3_NULL_INDEX
    joint.pointee.indexB = bodyB.pointee.setIndex == b3_awakeSet ? localIndexB : B3_NULL_INDEX

    // initial anchors in world space
    joint.pointee.anchorA = b3RotateVector(bodySimA.pointee.transform.q, b3Sub(base.pointee.localFrameA.p, bodySimA.pointee.localCenter))
    joint.pointee.anchorB = b3RotateVector(bodySimB.pointee.transform.q, b3Sub(base.pointee.localFrameB.p, bodySimB.pointee.localCenter))
    joint.pointee.deltaCenter = b3SubPos(bodySimB.pointee.center, bodySimA.pointee.center)

    let rA = joint.pointee.anchorA
    let rB = joint.pointee.anchorB
    let separation = b3Add(b3Sub(rB, rA), joint.pointee.deltaCenter)
    let axis = b3Normalize(separation)

    // compute effective mass
    let crA = b3Cross(rA, axis)
    let crB = b3Cross(rB, axis)
    let k = mA + mB + b3Dot(crA, b3MulMV(iA, crA)) + b3Dot(crB, b3MulMV(iB, crB))
    joint.pointee.axialMass = k > 0.0 ? 1.0 / k : 0.0

    joint.pointee.distanceSoftness = b3MakeSoft(joint.pointee.hertz, joint.pointee.dampingRatio, context.pointee.h)

    if context.pointee.enableWarmStarting == false {
        joint.pointee.impulse = 0.0
        joint.pointee.lowerImpulse = 0.0
        joint.pointee.upperImpulse = 0.0
        joint.pointee.motorImpulse = 0.0
    } else {
        // Clear impulses when features are disabled.
        let soft = joint.pointee.enableSpring && (joint.pointee.minLength < joint.pointee.maxLength || joint.pointee.enableLimit == false)

        if soft && (joint.pointee.hertz > 0.0) == false {
            joint.pointee.impulse = 0.0
        }

        if soft == false || joint.pointee.enableLimit == false {
            joint.pointee.lowerImpulse = 0.0
            joint.pointee.upperImpulse = 0.0
        }

        if soft == false || joint.pointee.enableMotor == false {
            joint.pointee.motorImpulse = 0.0
        }
    }
}

func b3WarmStartDistanceJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>) {
    B3_ASSERT(base.pointee.type == b3_distanceJoint)

    let mA = base.pointee.invMassA
    let mB = base.pointee.invMassB
    let iA = base.pointee.invIA
    let iB = base.pointee.invIB

    // dummy state for static bodies
    var dummyState = b3_identityBodyState

    let joint = base.distanceJoint

    withUnsafeMutablePointer(to: &dummyState) { dummyState in
        let stateA = joint.pointee.indexA == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexA)
        let stateB = joint.pointee.indexB == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexB)

        let rA = b3RotateVector(stateA.pointee.deltaRotation, joint.pointee.anchorA)
        let rB = b3RotateVector(stateB.pointee.deltaRotation, joint.pointee.anchorB)

        let ds = b3Add(b3Sub(stateB.pointee.deltaPosition, stateA.pointee.deltaPosition), b3Sub(rB, rA))
        let separation = b3Add(joint.pointee.deltaCenter, ds)
        let axis = b3Normalize(separation)

        let axialImpulse = joint.pointee.impulse + joint.pointee.lowerImpulse - joint.pointee.upperImpulse + joint.pointee.motorImpulse
        let P = b3MulSV(axialImpulse, axis)

        if (stateA.pointee.flags & b3_dynamicFlag) != 0 {
            stateA.pointee.linearVelocity = b3MulSub(stateA.pointee.linearVelocity, mA, P)
            stateA.pointee.angularVelocity = b3Sub(stateA.pointee.angularVelocity, b3MulMV(iA, b3Cross(rA, P)))
        }

        if (stateB.pointee.flags & b3_dynamicFlag) != 0 {
            stateB.pointee.linearVelocity = b3MulAdd(stateB.pointee.linearVelocity, mB, P)
            stateB.pointee.angularVelocity = b3Add(stateB.pointee.angularVelocity, b3MulMV(iB, b3Cross(rB, P)))
        }
    }
}

func b3SolveDistanceJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>, _ useBias: Bool) {
    B3_ASSERT(base.pointee.type == b3_distanceJoint)

    let mA = base.pointee.invMassA
    let mB = base.pointee.invMassB
    let iA = base.pointee.invIA
    let iB = base.pointee.invIB

    // dummy state for static bodies
    var dummyState = b3_identityBodyState

    let joint = base.distanceJoint

    withUnsafeMutablePointer(to: &dummyState) { dummyState in
        let stateA = joint.pointee.indexA == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexA)
        let stateB = joint.pointee.indexB == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexB)

        var vA = stateA.pointee.linearVelocity
        var wA = stateA.pointee.angularVelocity
        var vB = stateB.pointee.linearVelocity
        var wB = stateB.pointee.angularVelocity

        // current anchors
        let rA = b3RotateVector(stateA.pointee.deltaRotation, joint.pointee.anchorA)
        let rB = b3RotateVector(stateB.pointee.deltaRotation, joint.pointee.anchorB)

        // current separation
        let ds = b3Add(b3Sub(stateB.pointee.deltaPosition, stateA.pointee.deltaPosition), b3Sub(rB, rA))
        let separation = b3Add(joint.pointee.deltaCenter, ds)

        let length = b3Length(separation)
        let axis = b3Normalize(separation)

        // The axial mass is for the axis the step began with. Where the anchors are close together the axis can turn
        // far from that within the step, and with a mass that is twice too large the impulses grow without end.
        // Box3D leaves it. Here a joint whose spring has no stiffness, so no use for a damping ratio, asks with a
        // negative one for the mass to be worked out again once it is well off; any other joint is Box3D's exactly.
        var axialMass = joint.pointee.axialMass
        if joint.pointee.dampingRatio < 0.0 && joint.pointee.hertz == 0.0 {
            let crA = b3Cross(rA, axis)
            let crB = b3Cross(rB, axis)
            let k = mA + mB + b3Dot(crA, b3MulMV(iA, crA)) + b3Dot(crB, b3MulMV(iB, crB))
            if k * axialMass > 1.25 { axialMass = 1.0 / k }
        }

        // joint is soft if
        // - spring is enabled
        // - and (joint limit is disabled or limits are not equal)
        if joint.pointee.enableSpring && (joint.pointee.minLength < joint.pointee.maxLength || joint.pointee.enableLimit == false) {
            // spring
            if joint.pointee.hertz > 0.0 {
                // Cdot = dot(u, v + cross(w, r))
                let vr = b3Add(b3Sub(vB, vA), b3Sub(b3Cross(wB, rB), b3Cross(wA, rA)))
                let Cdot = b3Dot(axis, vr)
                let C = length - joint.pointee.length
                let bias = joint.pointee.distanceSoftness.biasRate * C

                let m = joint.pointee.distanceSoftness.massScale * axialMass
                let oldImpulse = joint.pointee.impulse
                var impulse = -m * (Cdot + bias) - joint.pointee.distanceSoftness.impulseScale * oldImpulse
                let h = context.pointee.h
                joint.pointee.impulse = b3ClampFloat(joint.pointee.impulse + impulse, joint.pointee.lowerSpringForce * h, joint.pointee.upperSpringForce * h)
                impulse = joint.pointee.impulse - oldImpulse

                let P = b3MulSV(impulse, axis)
                vA = b3MulSub(vA, mA, P)
                wA = b3Sub(wA, b3MulMV(iA, b3Cross(rA, P)))
                vB = b3MulAdd(vB, mB, P)
                wB = b3Add(wB, b3MulMV(iB, b3Cross(rB, P)))
            }

            if joint.pointee.enableLimit {
                // lower limit
                do {
                    let vr = b3Add(b3Sub(vB, vA), b3Sub(b3Cross(wB, rB), b3Cross(wA, rA)))
                    let Cdot = b3Dot(axis, vr)

                    let C = length - joint.pointee.minLength

                    var bias: Float = 0.0
                    var massCoeff: Float = 1.0
                    var impulseCoeff: Float = 0.0
                    if C > 0.0 {
                        // speculative
                        bias = C * context.pointee.inv_h
                    } else if useBias {
                        bias = base.pointee.constraintSoftness.biasRate * C
                        massCoeff = base.pointee.constraintSoftness.massScale
                        impulseCoeff = base.pointee.constraintSoftness.impulseScale
                    }

                    var impulse = -massCoeff * axialMass * (Cdot + bias) - impulseCoeff * joint.pointee.lowerImpulse
                    let newImpulse = b3MaxFloat(0.0, joint.pointee.lowerImpulse + impulse)
                    impulse = newImpulse - joint.pointee.lowerImpulse
                    joint.pointee.lowerImpulse = newImpulse

                    let P = b3MulSV(impulse, axis)
                    vA = b3MulSub(vA, mA, P)
                    wA = b3Sub(wA, b3MulMV(iA, b3Cross(rA, P)))
                    vB = b3MulAdd(vB, mB, P)
                    wB = b3Add(wB, b3MulMV(iB, b3Cross(rB, P)))
                }

                // upper
                do {
                    let vr = b3Add(b3Sub(vA, vB), b3Sub(b3Cross(wA, rA), b3Cross(wB, rB)))
                    let Cdot = b3Dot(axis, vr)

                    let C = joint.pointee.maxLength - length

                    var bias: Float = 0.0
                    var massScale: Float = 1.0
                    var impulseScale: Float = 0.0
                    if C > 0.0 {
                        // speculative
                        bias = C * context.pointee.inv_h
                    } else if useBias {
                        bias = base.pointee.constraintSoftness.biasRate * C
                        massScale = base.pointee.constraintSoftness.massScale
                        impulseScale = base.pointee.constraintSoftness.impulseScale
                    }

                    var impulse = -massScale * axialMass * (Cdot + bias) - impulseScale * joint.pointee.upperImpulse
                    let newImpulse = b3MaxFloat(0.0, joint.pointee.upperImpulse + impulse)
                    impulse = newImpulse - joint.pointee.upperImpulse
                    joint.pointee.upperImpulse = newImpulse

                    let P = b3MulSV(-impulse, axis)
                    vA = b3MulSub(vA, mA, P)
                    wA = b3Sub(wA, b3MulMV(iA, b3Cross(rA, P)))
                    vB = b3MulAdd(vB, mB, P)
                    wB = b3Add(wB, b3MulMV(iB, b3Cross(rB, P)))
                }
            }

            if joint.pointee.enableMotor {
                let vr = b3Add(b3Sub(vB, vA), b3Sub(b3Cross(wB, rB), b3Cross(wA, rA)))
                let Cdot = b3Dot(axis, vr)
                var impulse = axialMass * (joint.pointee.motorSpeed - Cdot)
                let oldImpulse = joint.pointee.motorImpulse
                let maxImpulse = context.pointee.h * joint.pointee.maxMotorForce
                joint.pointee.motorImpulse = b3ClampFloat(joint.pointee.motorImpulse + impulse, -maxImpulse, maxImpulse)
                impulse = joint.pointee.motorImpulse - oldImpulse

                let P = b3MulSV(impulse, axis)
                vA = b3MulSub(vA, mA, P)
                wA = b3Sub(wA, b3MulMV(iA, b3Cross(rA, P)))
                vB = b3MulAdd(vB, mB, P)
                wB = b3Add(wB, b3MulMV(iB, b3Cross(rB, P)))
            }
        } else {
            // rigid constraint
            let vr = b3Add(b3Sub(vB, vA), b3Sub(b3Cross(wB, rB), b3Cross(wA, rA)))
            let Cdot = b3Dot(axis, vr)

            let C = length - joint.pointee.length

            var bias: Float = 0.0
            var massScale: Float = 1.0
            var impulseScale: Float = 0.0
            if useBias {
                bias = base.pointee.constraintSoftness.biasRate * C
                massScale = base.pointee.constraintSoftness.massScale
                impulseScale = base.pointee.constraintSoftness.impulseScale
            }

            let impulse = -massScale * axialMass * (Cdot + bias) - impulseScale * joint.pointee.impulse
            joint.pointee.impulse += impulse

            let P = b3MulSV(impulse, axis)
            vA = b3MulSub(vA, mA, P)
            wA = b3Sub(wA, b3MulMV(iA, b3Cross(rA, P)))
            vB = b3MulAdd(vB, mB, P)
            wB = b3Add(wB, b3MulMV(iB, b3Cross(rB, P)))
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

func b3DrawDistanceJoint(
    _ draw: UnsafeMutablePointer<b3DebugDraw>, _ base: UnsafeMutablePointer<b3JointSim>, _ transformA: b3WorldTransform,
    _ transformB: b3WorldTransform
) {
    B3_ASSERT(base.pointee.type == b3_distanceJoint)

    let joint = base.distanceJoint

    let pA = b3TransformWorldPoint(transformA, base.pointee.localFrameA.p)
    let pB = b3TransformWorldPoint(transformB, base.pointee.localFrameB.p)

    let axis = b3Normalize(b3SubPos(pB, pA))

    if joint.pointee.minLength < joint.pointee.maxLength && joint.pointee.enableLimit {
        let pMin = b3OffsetPos(pA, b3MulSV(joint.pointee.minLength, axis))
        let pMax = b3OffsetPos(pA, b3MulSV(joint.pointee.maxLength, axis))

        if joint.pointee.minLength > B3_LINEAR_SLOP {
            draw.pointee.DrawPointFcn!(pMin, 6.0, b3_colorLightGreen, draw.pointee.context)
        }

        if joint.pointee.maxLength < B3_HUGE {
            draw.pointee.DrawPointFcn!(pMax, 6.0, b3_colorRed, draw.pointee.context)
        }

        if joint.pointee.minLength > B3_LINEAR_SLOP && joint.pointee.maxLength < B3_HUGE {
            draw.pointee.DrawSegmentFcn!(pMin, pMax, b3_colorGray, draw.pointee.context)
        }
    }

    draw.pointee.DrawSegmentFcn!(pA, pB, b3_colorWhite, draw.pointee.context)
    draw.pointee.DrawPointFcn!(pA, 4.0, b3_colorWhite, draw.pointee.context)
    draw.pointee.DrawPointFcn!(pB, 4.0, b3_colorWhite, draw.pointee.context)

    if joint.pointee.hertz > 0.0 && joint.pointee.enableSpring {
        let pRest = b3OffsetPos(pA, b3MulSV(joint.pointee.length, axis))
        draw.pointee.DrawPointFcn!(pRest, 4.0, b3_colorBlue, draw.pointee.context)
    }
}
