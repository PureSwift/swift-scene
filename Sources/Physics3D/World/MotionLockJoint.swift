//
//  MotionLockJoint.swift
//  Physics3D
//
//  Box3D's motion_lock_joint.c (lines 1-459): the motion lock joint's public
//  API, its force and torque, its statics (`b3IsZeroInverseInertia`,
//  `b3ComputePerpAxes`, `b3GetMotionLockSeparation`), prepare, warm start
//  and solve, and its debug draw.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  Recording (`B3_REC`) is left out, as everywhere in the port. C's local
//  arrays are fixed arrays, zeroed where C leaves them uninitialized; only
//  the elements C writes are read.
//

/// Enable or disable the linear lock on an axis of frame A (0, 1 or 2)
public func b3MotionLockJoint_EnableLinearLock(_ jointId: b3JointId, _ axis: Int32, _ flag: Bool) {
    guard B3_CHECK_INPUT(0 <= axis && axis < 3) else { return }
    let base = b3GetJointSimCheckType(jointId, b3_motionLockJoint)
    let joint = base.motionLockJoint
    if flag != joint.pointee.lockLinear[Int(axis)] {
        joint.pointee.lockLinear[Int(axis)] = flag
        if axis == 0 {
            joint.pointee.linearImpulse.x = 0.0
        } else if axis == 1 {
            joint.pointee.linearImpulse.y = 0.0
        } else {
            joint.pointee.linearImpulse.z = 0.0
        }
    }
}

/// Is the linear lock enabled on an axis of frame A (0, 1 or 2)?
public func b3MotionLockJoint_IsLinearLockEnabled(_ jointId: b3JointId, _ axis: Int32) -> Bool {
    guard B3_CHECK_INPUT(0 <= axis && axis < 3) else { return false }
    let base = b3GetJointSimCheckType(jointId, b3_motionLockJoint)
    return base.motionLockJoint.pointee.lockLinear[Int(axis)]
}

/// Enable or disable the angular lock, which keeps the z-axes of the frames aligned
public func b3MotionLockJoint_EnableAngularLock(_ jointId: b3JointId, _ flag: Bool) {
    let base = b3GetJointSimCheckType(jointId, b3_motionLockJoint)
    let joint = base.motionLockJoint
    if flag != joint.pointee.lockRotationXY {
        joint.pointee.lockRotationXY = flag
        joint.pointee.angularImpulse = b3Vec2(x: 0.0, y: 0.0)
    }
}

/// Is the angular lock enabled?
public func b3MotionLockJoint_IsAngularLockEnabled(_ jointId: b3JointId) -> Bool {
    let base = b3GetJointSimCheckType(jointId, b3_motionLockJoint)
    return base.motionLockJoint.pointee.lockRotationXY
}

func b3GetMotionLockJointForce(_ world: UnsafeMutablePointer<b3World>, _ base: UnsafeMutablePointer<b3JointSim>) -> b3Vec3 {
    let transformA = b3GetBodyTransform(world, base.pointee.bodyIdA)
    var force = b3MulSV(world.pointee.inv_h, base.motionLockJoint.pointee.linearImpulse)
    force = b3RotateVector(base.pointee.localFrameA.q, force)
    return b3RotateVector(transformA.q, force)
}

func b3GetMotionLockJointTorque(_ world: UnsafeMutablePointer<b3World>, _ base: UnsafeMutablePointer<b3JointSim>) -> b3Vec3 {
    let joint = base.motionLockJoint
    let impulse = b3Blend2(joint.pointee.angularImpulse.x, joint.pointee.perpAxisX, joint.pointee.angularImpulse.y, joint.pointee.perpAxisY)
    return b3MulSV(world.pointee.inv_h, impulse)
}

@inline(__always)
private func b3IsZeroInverseInertia(_ m: b3Matrix3) -> Bool {
    m.cx.x == 0.0 && m.cy.y == 0.0 && m.cz.z == 0.0
}

@inline(__always)
private func b3ComputePerpAxes(_ quatA: b3Quat, _ relQ: b3Quat, _ perpAxisX: inout b3Vec3, _ perpAxisY: inout b3Vec3) {
    let rX = b3Add(b3MulSV(relQ.s, b3Vec3_axisX), b3Cross(relQ.v, b3Vec3_axisX))
    let rY = b3Add(b3MulSV(relQ.s, b3Vec3_axisY), b3Cross(relQ.v, b3Vec3_axisY))
    perpAxisX = b3MulSV(0.5, b3RotateVector(quatA, rX))
    perpAxisY = b3MulSV(0.5, b3RotateVector(quatA, rY))
}

@inline(__always)
private func b3GetMotionLockSeparation(
    _ joint: UnsafePointer<b3MotionLockJoint>, _ stateA: UnsafePointer<b3BodyState>, _ stateB: UnsafePointer<b3BodyState>,
    _ rA: b3Vec3, _ rB: b3Vec3
) -> b3Vec3 {
    let dpA = b3Add(stateA.pointee.deltaPosition, b3Sub(rA, joint.pointee.frameA.p))
    let dpB = b3Add(stateB.pointee.deltaPosition, b3Sub(rB, joint.pointee.frameB.p))
    return b3Add(joint.pointee.separation, b3Sub(dpB, dpA))
}

func b3PrepareMotionLockJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>) {
    B3_ASSERT(base.pointee.type == b3_motionLockJoint)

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

    let joint = base.motionLockJoint
    joint.pointee.indexA = bodyA.pointee.setIndex == b3_awakeSet ? localIndexA : B3_NULL_INDEX
    joint.pointee.indexB = bodyB.pointee.setIndex == b3_awakeSet ? localIndexB : B3_NULL_INDEX

    joint.pointee.frameA.q = b3MulQuat(bodySimA.pointee.transform.q, base.pointee.localFrameA.q)
    joint.pointee.frameA.p = b3RotateVector(bodySimA.pointee.transform.q, b3Sub(base.pointee.localFrameA.p, bodySimA.pointee.localCenter))
    joint.pointee.frameB.q = b3MulQuat(bodySimB.pointee.transform.q, base.pointee.localFrameB.q)
    joint.pointee.frameB.p = b3RotateVector(bodySimB.pointee.transform.q, b3Sub(base.pointee.localFrameB.p, bodySimB.pointee.localCenter))

    // In double precision the frameA position can be very large when body A is at the origin. This helps mitigate it.
    // But it is probably better to use a motion lock body that is closer.
    let posA = b3OffsetPos(bodySimA.pointee.center, joint.pointee.frameA.p)
    let posB = b3OffsetPos(bodySimB.pointee.center, joint.pointee.frameB.p)
    joint.pointee.separation = b3SubPos(posB, posA)

    let zeroIA = b3IsZeroInverseInertia(base.pointee.invIA)
    let zeroIB = b3IsZeroInverseInertia(base.pointee.invIB)
    let anchorAtCenterB = joint.pointee.frameB.p.x == 0.0 && joint.pointee.frameB.p.y == 0.0 && joint.pointee.frameB.p.z == 0.0
    joint.pointee.diagonal = zeroIA && (zeroIB || anchorAtCenterB)

    var quatB = joint.pointee.frameB.q
    if b3DotQuat(joint.pointee.frameA.q, quatB) < 0.0 {
        quatB = b3NegateQuat(quatB)
    }

    let relQ = b3InvMulQuat(joint.pointee.frameA.q, quatB)
    var perpAxisX = b3Vec3(), perpAxisY = b3Vec3()
    b3ComputePerpAxes(joint.pointee.frameA.q, relQ, &perpAxisX, &perpAxisY)
    joint.pointee.perpAxisX = perpAxisX
    joint.pointee.perpAxisY = perpAxisY

    if context.pointee.enableWarmStarting == false {
        joint.pointee.linearImpulse = b3Vec3_zero
        joint.pointee.angularImpulse = b3Vec2(x: 0.0, y: 0.0)
    } else if base.pointee.fixedRotation {
        joint.pointee.angularImpulse = b3Vec2(x: 0.0, y: 0.0)
    }
}

func b3WarmStartMotionLockJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>) {
    B3_ASSERT(base.pointee.type == b3_motionLockJoint)

    let mA = base.pointee.invMassA
    let mB = base.pointee.invMassB
    let iA = base.pointee.invIA
    let iB = base.pointee.invIB

    var dummyState = b3_identityBodyState

    withUnsafeMutablePointer(to: &dummyState) { dummyState in
        let joint = base.motionLockJoint
        let stateA = joint.pointee.indexA == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexA)
        let stateB = joint.pointee.indexB == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexB)

        let rA = b3RotateVector(stateA.pointee.deltaRotation, joint.pointee.frameA.p)
        let rB = b3RotateVector(stateB.pointee.deltaRotation, joint.pointee.frameB.p)
        let d = b3GetMotionLockSeparation(joint, stateA, stateB, rA, rB)

        let axes = b3MakeMatrixFromQuat(b3MulQuat(stateA.pointee.deltaRotation, joint.pointee.frameA.q))
        let lambda = joint.pointee.linearImpulse
        let P = b3Blend3(lambda.x, axes.cx, lambda.y, axes.cy, lambda.z, axes.cz)

        let angularImpulse = b3Blend2(joint.pointee.angularImpulse.x, joint.pointee.perpAxisX, joint.pointee.angularImpulse.y, joint.pointee.perpAxisY)
        let LA = b3Add(b3Cross(b3Add(rA, d), P), angularImpulse)
        let LB = b3Add(b3Cross(rB, P), angularImpulse)

        if (stateA.pointee.flags & b3_dynamicFlag) != 0 {
            stateA.pointee.linearVelocity = b3MulSub(stateA.pointee.linearVelocity, mA, P)
            stateA.pointee.angularVelocity = b3Sub(stateA.pointee.angularVelocity, b3MulMV(iA, LA))
        }

        if (stateB.pointee.flags & b3_dynamicFlag) != 0 {
            stateB.pointee.linearVelocity = b3MulAdd(stateB.pointee.linearVelocity, mB, P)
            stateB.pointee.angularVelocity = b3Add(stateB.pointee.angularVelocity, b3MulMV(iB, LB))
        }
    }
}

func b3SolveMotionLockJoint(_ base: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>, _ useBias: Bool) {
    B3_ASSERT(base.pointee.type == b3_motionLockJoint)

    let mA = base.pointee.invMassA
    let mB = base.pointee.invMassB
    let iA = base.pointee.invIA
    let iB = base.pointee.invIB

    var dummyState = b3_identityBodyState

    withUnsafeMutablePointer(to: &dummyState) { dummyState in
        let joint = base.motionLockJoint
        let stateA = joint.pointee.indexA == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexA)
        let stateB = joint.pointee.indexB == B3_NULL_INDEX ? dummyState : context.pointee.states! + Int(joint.pointee.indexB)

        var vA = stateA.pointee.linearVelocity
        var wA = stateA.pointee.angularVelocity
        var vB = stateB.pointee.linearVelocity
        var wB = stateB.pointee.angularVelocity

        let quatA = b3MulQuat(stateA.pointee.deltaRotation, joint.pointee.frameA.q)

        var massScale: Float = 1.0
        var impulseScale: Float = 0.0
        if useBias {
            massScale = base.pointee.constraintSoftness.massScale
            impulseScale = base.pointee.constraintSoftness.impulseScale
        }

        if joint.pointee.lockRotationXY && base.pointee.fixedRotation == false {
            var quatB = b3MulQuat(stateB.pointee.deltaRotation, joint.pointee.frameB.q)
            if b3DotQuat(quatA, quatB) < 0.0 {
                quatB = b3NegateQuat(quatB)
            }

            let relQ = b3InvMulQuat(quatA, quatB)

            var perpAxisX = b3Vec3(), perpAxisY = b3Vec3()
            b3ComputePerpAxes(quatA, relQ, &perpAxisX, &perpAxisY)
            joint.pointee.perpAxisX = perpAxisX
            joint.pointee.perpAxisY = perpAxisY

            var bias = b3Vec2(x: 0.0, y: 0.0)
            if useBias {
                let rate = base.pointee.constraintSoftness.biasRate
                bias = b3Vec2(x: rate * relQ.v.x, y: rate * relQ.v.y)
            }

            // Block solver to constrain rotation.
            let invInertiaSum = b3AddMM(iA, iB)
            let kx = b3MulMV(invInertiaSum, perpAxisX)
            let ky = b3MulMV(invInertiaSum, perpAxisY)
            let kxx = b3Dot(perpAxisX, kx)
            let kxy = b3Dot(perpAxisY, kx)
            let kyy = b3Dot(perpAxisY, ky)
            let k = b3Matrix2(cx: b3Vec2(x: kxx, y: kxy), cy: b3Vec2(x: kxy, y: kyy))

            let wRel = b3Sub(wB, wA)
            let cdot = b3Vec2(x: b3Dot(wRel, perpAxisX) + bias.x, y: b3Dot(wRel, perpAxisY) + bias.y)
            let solution = b3Solve2(k, cdot)

            let oldImpulse = joint.pointee.angularImpulse
            let impulse = b3Vec2(
                x: -massScale * solution.x - impulseScale * oldImpulse.x,
                y: -massScale * solution.y - impulseScale * oldImpulse.y
            )
            joint.pointee.angularImpulse = b3Add2(oldImpulse, impulse)

            let angularImpulse = b3Blend2(impulse.x, perpAxisX, impulse.y, perpAxisY)
            wA = b3Sub(wA, b3MulMV(iA, angularImpulse))
            wB = b3Add(wB, b3MulMV(iB, angularImpulse))
        }

        var axisIndices = FixedArray3<Int>(repeating: 0)
        var count = 0
        for i in 0 ..< 3 {
            if joint.pointee.lockLinear[i] {
                axisIndices[count] = i
                count += 1
            }
        }

        if count > 0 {
            let rA = b3RotateVector(stateA.pointee.deltaRotation, joint.pointee.frameA.p)
            let rB = b3RotateVector(stateB.pointee.deltaRotation, joint.pointee.frameB.p)
            let d = b3GetMotionLockSeparation(joint, stateA, stateB, rA, rB)
            let rAd = b3Add(rA, d)

            let frameAxes = b3MakeMatrixFromQuat(quatA)
            var allAxes = FixedArray3(repeating: b3Vec3())
            allAxes[0] = frameAxes.cx
            allAxes[1] = frameAxes.cy
            allAxes[2] = frameAxes.cz

            let vRel = b3Sub(b3Add(vB, b3Cross(wB, rB)), b3Add(vA, b3Cross(wA, rAd)))
            let biasRate: Float = useBias ? base.pointee.constraintSoftness.biasRate : 0.0

            var axes = FixedArray3(repeating: b3Vec3())
            var sA = FixedArray3(repeating: b3Vec3())
            var sB = FixedArray3(repeating: b3Vec3())
            var rhs = FixedArray3<Float>(repeating: 0)
            var oldImpulses = FixedArray3<Float>(repeating: 0)
            oldImpulses[0] = joint.pointee.linearImpulse.x
            oldImpulses[1] = joint.pointee.linearImpulse.y
            oldImpulses[2] = joint.pointee.linearImpulse.z
            var impulses = FixedArray3<Float>(repeating: 0.0)

            for i in 0 ..< count {
                let axis = allAxes[axisIndices[i]]
                axes[i] = axis
                sA[i] = b3Cross(rAd, axis)
                sB[i] = b3Cross(rB, axis)
                rhs[i] = b3Dot(vRel, axis) + biasRate * b3Dot(d, axis)
            }

            let m = mA + mB

            if joint.pointee.diagonal {
                // The block matrix is diagonal. No need to do a matrix inverse.
                let invM: Float = m > 0.0 ? 1.0 / m : 0.0
                for i in 0 ..< count {
                    impulses[i] = -massScale * invM * rhs[i] - impulseScale * oldImpulses[axisIndices[i]]
                }
            } else {
                var kd = FixedArray3(repeating: FixedArray3<Float>(repeating: 0))
                for i in 0 ..< count {
                    let iAsA = b3MulMV(iA, sA[i])
                    let iBsB = b3MulMV(iB, sB[i])
                    for j in i ..< count {
                        var k = b3Dot(sA[j], iAsA) + b3Dot(sB[j], iBsB)
                        if i == j {
                            k += m
                        }
                        kd[i][j] = k
                        kd[j][i] = k
                    }
                }

                var solution = FixedArray3<Float>(repeating: 0.0)
                if count == 1 {
                    solution[0] = kd[0][0] > 0.0 ? rhs[0] / kd[0][0] : 0.0
                } else if count == 2 {
                    let k = b3Matrix2(cx: b3Vec2(x: kd[0][0], y: kd[1][0]), cy: b3Vec2(x: kd[0][1], y: kd[1][1]))
                    let s = b3Solve2(k, b3Vec2(x: rhs[0], y: rhs[1]))
                    solution[0] = s.x
                    solution[1] = s.y
                } else {
                    let k = b3Matrix3(
                        cx: b3Vec3(x: kd[0][0], y: kd[1][0], z: kd[2][0]),
                        cy: b3Vec3(x: kd[0][1], y: kd[1][1], z: kd[2][1]),
                        cz: b3Vec3(x: kd[0][2], y: kd[1][2], z: kd[2][2])
                    )
                    let s = b3Solve3(k, b3Vec3(x: rhs[0], y: rhs[1], z: rhs[2]))
                    solution[0] = s.x
                    solution[1] = s.y
                    solution[2] = s.z
                }

                for i in 0 ..< count {
                    impulses[i] = -massScale * solution[i] - impulseScale * oldImpulses[axisIndices[i]]
                }
            }

            var P = b3Vec3_zero
            var LA = b3Vec3_zero
            var LB = b3Vec3_zero
            for i in 0 ..< count {
                oldImpulses[axisIndices[i]] += impulses[i]
                P = b3MulAdd(P, impulses[i], axes[i])
                LA = b3MulAdd(LA, impulses[i], sA[i])
                LB = b3MulAdd(LB, impulses[i], sB[i])
            }

            joint.pointee.linearImpulse = b3Vec3(x: oldImpulses[0], y: oldImpulses[1], z: oldImpulses[2])

            vA = b3MulSub(vA, mA, P)
            vB = b3MulAdd(vB, mB, P)

            if joint.pointee.diagonal == false {
                wA = b3Sub(wA, b3MulMV(iA, LA))
                wB = b3Add(wB, b3MulMV(iB, LB))
            }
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

func b3DrawMotionLockJoint(
    _ draw: UnsafeMutablePointer<b3DebugDraw>, _ base: UnsafeMutablePointer<b3JointSim>, _ transformA: b3WorldTransform,
    _ transformB: b3WorldTransform, _ scale: Float
) {
    let joint = base.motionLockJoint

    let frameA = b3MulWorldTransforms(transformA, base.pointee.localFrameA)
    let frameB = b3MulWorldTransforms(transformB, base.pointee.localFrameB)

    let length: Float = 0.1 * scale
    let axesA = b3MakeMatrixFromQuat(frameA.q)
    var axes = FixedArray3(repeating: b3Vec3())
    axes[0] = axesA.cx
    axes[1] = axesA.cy
    axes[2] = axesA.cz
    var colors = FixedArray3(repeating: b3_colorRed)
    colors[1] = b3_colorGreen
    colors[2] = b3_colorBlue

    for i in 0 ..< 3 {
        if joint.pointee.lockLinear[i] == false {
            continue
        }

        let offset = b3MulSV(length, axes[i])
        draw.pointee.DrawSegmentFcn!(b3OffsetPos(frameA.p, b3Neg(offset)), b3OffsetPos(frameA.p, offset), colors[i], draw.pointee.context)
    }

    if joint.pointee.lockRotationXY {
        let axisB = b3RotateVector(frameB.q, b3Vec3_axisZ)
        draw.pointee.DrawSegmentFcn!(frameA.p, b3OffsetPos(frameA.p, b3MulSV(2.0 * length, axes[2])), b3_colorYellow, draw.pointee.context)
        draw.pointee.DrawSegmentFcn!(frameB.p, b3OffsetPos(frameB.p, b3MulSV(2.0 * length, axisB)), b3_colorOrange, draw.pointee.context)
    }

    draw.pointee.DrawSegmentFcn!(frameA.p, frameB.p, b3_colorDarkSeaGreen, draw.pointee.context)
}
