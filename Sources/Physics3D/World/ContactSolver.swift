//
//  ContactSolver.swift
//  Physics3D
//
//  Box3D's contact_solver.c (lines 1-1054): the overflow contact solver,
//  which runs the contacts that don't fit the graph coloring one at a time
//  (`b3PrepareContacts_Overflow` through `b3StoreImpulses_Overflow`), and
//  the dispatch to the wide solvers of ContactSolverWide.swift (`_Convex`,
//  `_MeshWide` and the wide byte counts).
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  Physics3D is 4 wide everywhere (Box3D's arm64 build, where
//  `B3_SIMD_HAS_WIDTH_8` isn't defined), so each dispatcher calls its `W4`
//  function only, whatever `world->simdWidth` says. Tracy zones are left
//  out.
//

// contact separation for sub-stepping
// s = s0 + dot(cB + rB - cA - rA, normal)
// normal is held constant
// body positions c can translation and anchors r can rotate
// s(t) = s0 + dot(cB(t) + rB(t) - cA(t) - rA(t), normal)
// s(t) = s0 + dot(cB0 + dpB + rot(dqB, rB0) - cA0 - dpA - rot(dqA, rA0), normal)
// s(t) = s0 + dot(cB0 - cA0, normal) + dot(dpB - dpA + rot(dqB, rB0) - rot(dqA, rA0), normal)
// s_base = s0 + dot(cB0 - cA0, normal)

/// C's `constraint->points`: the manifold constraint's points as a pointer to the first.
@inline(__always)
private func b3ManifoldConstraintPoints(_ constraint: UnsafeMutablePointer<b3ManifoldConstraint>) -> UnsafeMutablePointer<b3ManifoldConstraintPoint> {
    UnsafeMutableRawPointer(b3Address(of: &constraint.pointee.points.storage)).assumingMemoryBound(to: b3ManifoldConstraintPoint.self)
}

/// C's `manifold->points`: the manifold's points as a pointer to the first.
@inline(__always)
private func b3ManifoldPoints(_ manifold: UnsafeMutablePointer<b3Manifold>) -> UnsafeMutablePointer<b3ManifoldPoint> {
    UnsafeMutableRawPointer(b3Address(of: &manifold.pointee.points.storage)).assumingMemoryBound(to: b3ManifoldPoint.self)
}

/// Prepare overflow constraints
func b3PrepareContacts_Overflow(_ context: UnsafeMutablePointer<b3StepContext>) {
    let world = context.pointee.world!
    let bodySims = context.pointee.sims
    let states = context.pointee.states

    let warmStartScale: Float = world.pointee.enableWarmStarting ? 1.0 : 0.0
    var anyRestitution = false

    // Used for friction center weighting.
    let invTau: Float = 1.0 / B3_SPECULATIVE_DISTANCE

    let overflow = b3ConstraintGraphColors(b3Address(of: &world.pointee.constraintGraph)) + Int(B3_OVERFLOW_INDEX)
    let manifoldBase = overflow.pointee.manifoldConstraints
    let base = overflow.pointee.contactConstraints
    let specs = overflow.pointee.contacts.data
    let contactCount = overflow.pointee.contacts.count

    var index: Int32 = 0
    while index < contactCount {
        defer { index += 1 }
        let contactConstraint = base! + Int(index)

        let contactId = specs![Int(index)].contactId
        let contact = b3Array_Get(world.pointee.contacts, contactId)
        B3_ASSERT(contact.pointee.contactId == contactId)

        let indexA = b3DecodeAwakeIndex(contact.pointee.encodedBodySimA)
        let indexB = b3DecodeAwakeIndex(contact.pointee.encodedBodySimB)

        #if B3_ENABLE_VALIDATION
        do {
            let bodyA = b3Array_Get(world.pointee.bodies, contact.pointee.edges[0].bodyId)
            let bodyB = b3Array_Get(world.pointee.bodies, contact.pointee.edges[1].bodyId)
            B3_ASSERT(contact.pointee.encodedBodySimA == b3EncodeBodySimIndex(bodyA))
            B3_ASSERT(contact.pointee.encodedBodySimB == b3EncodeBodySimIndex(bodyB))
        }
        #endif

        var simFlags: UInt32 = 0

        // Body A data
        let mA: Float
        let iA: b3Matrix3

        if indexA == B3_NULL_INDEX {
            mA = 0.0
            iA = b3Mat3_zero
        } else {
            let simA = bodySims! + Int(indexA)
            mA = simA.pointee.invMass
            iA = simA.pointee.invInertiaWorld
            simFlags |= simA.pointee.flags
        }

        // Body B data
        let mB: Float
        let iB: b3Matrix3

        if indexB == B3_NULL_INDEX {
            mB = 0.0
            iB = b3Mat3_zero
        } else {
            let simB = bodySims! + Int(indexB)
            mB = simB.pointee.invMass
            iB = simB.pointee.invInertiaWorld
            simFlags |= simB.pointee.flags
        }

        // When a body has a TOI event, we make the contact rigid by putting it slightly into the speculative band.
        let separationFloor: Float = (simFlags & b3_hadTimeOfImpact) != 0 ? B3_TOI_RIGID_SEPARATION : -FLT_MAX

        let manifoldCount = contact.pointee.manifoldCount
        contactConstraint.pointee.contact = contact
        contactConstraint.pointee.manifoldCount = manifoldCount
        contactConstraint.pointee.indexA = indexA
        contactConstraint.pointee.indexB = indexB
        contactConstraint.pointee.invIA = iA
        contactConstraint.pointee.invMassA = mA
        contactConstraint.pointee.invIB = iB
        contactConstraint.pointee.invMassB = mB
        contactConstraint.pointee.rollingMass = b3InvertMatrix(b3AddMM(iA, iB))
        contactConstraint.pointee.softness =
            (contact.pointee.flags & b3_contactStaticFlag) != 0 ? context.pointee.staticSoftness : context.pointee.contactSoftness
        contactConstraint.pointee.friction = contact.pointee.friction
        contactConstraint.pointee.restitution = contact.pointee.restitution
        contactConstraint.pointee.rollingResistance = contact.pointee.rollingResistance

        // Only sample contact point normal velocity if needed.
        let haveRestitution = contact.pointee.restitution > 0.0
        let hitEvents = (contact.pointee.flags & b3_simEnableHitEvent) != 0
        let sampleVelocity = haveRestitution || hitEvents
        anyRestitution = anyRestitution || haveRestitution

        var vA = b3Vec3_zero
        var wA = b3Vec3_zero
        var vB = b3Vec3_zero
        var wB = b3Vec3_zero

        if sampleVelocity {
            if indexA != B3_NULL_INDEX {
                vA = states![Int(indexA)].linearVelocity
                wA = states![Int(indexA)].angularVelocity
            }

            if indexB != B3_NULL_INDEX {
                vB = states![Int(indexB)].linearVelocity
                wB = states![Int(indexB)].angularVelocity
            }
        }

        let manifoldConstraints = manifoldBase! + Int(specs![Int(index)].manifoldStart)
        contactConstraint.pointee.constraints = manifoldConstraints

        var manifoldIndex: Int32 = 0
        while manifoldIndex < manifoldCount {
            defer { manifoldIndex += 1 }
            let manifold = contact.pointee.manifolds! + Int(manifoldIndex)
            let constraint = manifoldConstraints + Int(manifoldIndex)
            let pointCount = manifold.pointee.pointCount
            let normal = manifold.pointee.normal
            let tangent1 = b3Perp(normal)
            let tangent2 = b3Cross(tangent1, normal)

            constraint.pointee.pointCount = pointCount
            constraint.pointee.normal = normal
            constraint.pointee.tangent1 = tangent1
            constraint.pointee.tangent2 = tangent2

            // Stiffer for static contacts to avoid bodies getting pushed through the ground
            constraint.pointee.tangentVelocity1 = b3Dot(contact.pointee.tangentVelocity, constraint.pointee.tangent1)
            constraint.pointee.tangentVelocity2 = b3Dot(contact.pointee.tangentVelocity, constraint.pointee.tangent2)

            var centerA = b3Vec3_zero
            var centerB = b3Vec3_zero
            var totalFrictionWeight: Float = 0.0

            let constraintPoints = b3ManifoldConstraintPoints(constraint)
            let manifoldPoints = b3ManifoldPoints(manifold)

            var pointIndex: Int32 = 0
            while pointIndex < pointCount {
                defer { pointIndex += 1 }
                let cp = constraintPoints + Int(pointIndex)

                // Copy data from manifold point
                let mp = manifoldPoints + Int(pointIndex)
                cp.pointee.rA = mp.pointee.anchorA
                cp.pointee.rB = mp.pointee.anchorB

                var s = mp.pointee.separation
                if s > B3_TOI_RIGID_SEPARATION_LIMIT {
                    s = b3MaxFloat(s, separationFloor)
                }

                cp.pointee.baseSeparation = s - b3Dot(b3Sub(cp.pointee.rB, cp.pointee.rA), normal)
                cp.pointee.normalImpulse = warmStartScale * mp.pointee.normalImpulse
                cp.pointee.totalNormalImpulse = 0.0
                cp.pointee.restitutionImpulse = 0.0

                let rA = cp.pointee.rA
                let rB = cp.pointee.rB

                let rnA = b3Cross(rA, normal)
                let rnB = b3Cross(rB, normal)
                let kNormal = mA + mB + b3Dot(rnA, b3MulMV(iA, rnA)) + b3Dot(rnB, b3MulMV(iB, rnB))
                cp.pointee.normalMass = kNormal > 0.0 ? 1.0 / kNormal : 0.0

                // Only compute the normal velocity terms if needed.
                if sampleVelocity {
                    let vrA = b3Add(vA, b3Cross(wA, rA))
                    let vrB = b3Add(vB, b3Cross(wB, rB))
                    let vn = b3Dot(normal, b3Sub(vrB, vrA))

                    cp.pointee.relativeVelocity = vn
                    mp.pointee.normalVelocity = hitEvents ? vn : 0.0
                } else {
                    cp.pointee.relativeVelocity = 0.0
                    mp.pointee.normalVelocity = 0.0
                }

                // C0 friction center decay. Needed to prevent spinning top drift (GyroscopicPrecession sample).
                // Contacts with separation greater than twice the speculative distance only matter for CCD and
                // should not contribute to the friction center. They are not important for jitter reduction. Closer
                // points may begin to touch on and off, so the friction center needs to move smoothly.
                // Epsilon to avoid a branch below (or divide by zero). Small enough to get washed out normally.
                //
                // Dirk suggested to weight the points by their normal impulse. This would use the total impulse from
                // the previous time step. I suspect this could jump around if the active point set jitters, leading
                // to a limit cycle.
                let weight = b3ClampFloat(2.0 - s * invTau, B3_MIN_FRICTION_WEIGHT, 1.0)
                centerA = b3MulAdd(centerA, weight, rA)
                centerB = b3MulAdd(centerB, weight, rB)
                totalFrictionWeight += weight
            }

            let invWeight: Float = 1.0 / totalFrictionWeight
            centerA = b3MulSV(invWeight, centerA)
            centerB = b3MulSV(invWeight, centerB)
            constraint.pointee.centerA = centerA
            constraint.pointee.centerB = centerB

            pointIndex = 0
            while pointIndex < pointCount {
                defer { pointIndex += 1 }
                let cp = constraintPoints + Int(pointIndex)
                cp.pointee.leverArm = b3Distance(cp.pointee.rA, centerA)
            }

            let rtA1 = b3Cross(centerA, tangent1)
            let rtA2 = b3Cross(centerA, tangent2)
            let rtB1 = b3Cross(centerB, tangent1)
            let rtB2 = b3Cross(centerB, tangent2)

            do {
                var k = b3Matrix2()
                k.cx.x = mA + mB + b3Dot(rtA1, b3MulMV(iA, rtA1)) + b3Dot(rtB1, b3MulMV(iB, rtB1))
                k.cy.y = mA + mB + b3Dot(rtA2, b3MulMV(iA, rtA2)) + b3Dot(rtB2, b3MulMV(iB, rtB2))
                k.cy.x = b3Dot(rtA1, b3MulMV(iA, rtA2)) + b3Dot(rtB1, b3MulMV(iB, rtB2))
                k.cx.y = k.cy.x

                constraint.pointee.tangentMass = b3Invert2(k)
                constraint.pointee.frictionImpulse.x = warmStartScale * b3Dot(manifold.pointee.frictionImpulse, tangent1)
                constraint.pointee.frictionImpulse.y = warmStartScale * b3Dot(manifold.pointee.frictionImpulse, tangent2)
            }

            do {
                let k = b3Dot(normal, b3MulMV(b3AddMM(iA, iB), normal))
                constraint.pointee.twistMass = k > 0.0 ? 1.0 / k : 0.0
                constraint.pointee.twistImpulse = warmStartScale * manifold.pointee.twistImpulse
            }

            do {
                constraint.pointee.rollingImpulse = b3MulSV(warmStartScale, manifold.pointee.rollingImpulse)
            }
        }
    }

    if anyRestitution {
        b3AtomicStoreInt(&context.pointee.anyRestitution, 1)
    }
}

func b3WarmStartContacts_Overflow(_ context: UnsafeMutablePointer<b3StepContext>) {
    let world = context.pointee.world!
    let color = b3ConstraintGraphColors(b3Address(of: &world.pointee.constraintGraph)) + Int(B3_OVERFLOW_INDEX)
    let awakeSet = b3GetSolverSet(world, b3_awakeSet)
    let states = awakeSet.pointee.bodyStates.data
    let constraints = color.pointee.contactConstraints

    // This is a dummy state to represent a static body because static bodies don't have a solver body.
    var dummyState = b3_identityBodyState

    let contactCount = color.pointee.contacts.count

    withUnsafeMutablePointer(to: &dummyState) { dummyState in
        var constraintIndex: Int32 = 0
        while constraintIndex < contactCount {
            defer { constraintIndex += 1 }
            let contactConstraint = constraints! + Int(constraintIndex)

            var linearImpulse = b3Vec3_zero
            var angularImpulseA = b3Vec3_zero
            var angularImpulseB = b3Vec3_zero

            let manifoldCount = contactConstraint.pointee.manifoldCount
            var manifoldIndex: Int32 = 0
            while manifoldIndex < manifoldCount {
                defer { manifoldIndex += 1 }
                let constraint = contactConstraint.pointee.constraints! + Int(manifoldIndex)
                let constraintPoints = b3ManifoldConstraintPoints(constraint)

                // Normal impulses
                let normal = constraint.pointee.normal
                var totalNormalImpulse: Float = 0.0
                var momentA = b3Vec3_zero
                var momentB = b3Vec3_zero

                let pointCount = constraint.pointee.pointCount
                var j: Int32 = 0
                while j < pointCount {
                    defer { j += 1 }
                    let cp = constraintPoints + Int(j)

                    // fixed anchors
                    totalNormalImpulse += cp.pointee.normalImpulse
                    momentA = b3MulAdd(momentA, cp.pointee.normalImpulse, cp.pointee.rA)
                    momentB = b3MulAdd(momentB, cp.pointee.normalImpulse, cp.pointee.rB)
                }

                // Central friction
                var frictionImpulse = b3MulSV(constraint.pointee.frictionImpulse.x, constraint.pointee.tangent1)
                frictionImpulse = b3MulAdd(frictionImpulse, constraint.pointee.frictionImpulse.y, constraint.pointee.tangent2)

                linearImpulse = b3Add(linearImpulse, b3MulAdd(frictionImpulse, totalNormalImpulse, normal))

                // Central twist friction
                let twistImpulse = b3MulSV(constraint.pointee.twistImpulse, normal)

                let angularA =
                    b3Add(b3Add(b3Cross(momentA, normal), b3Cross(constraint.pointee.centerA, frictionImpulse)), twistImpulse)
                let angularB =
                    b3Add(b3Add(b3Cross(momentB, normal), b3Cross(constraint.pointee.centerB, frictionImpulse)), twistImpulse)

                // Rolling resistance
                angularImpulseA = b3Add(angularImpulseA, b3Add(angularA, constraint.pointee.rollingImpulse))
                angularImpulseB = b3Add(angularImpulseB, b3Add(angularB, constraint.pointee.rollingImpulse))
            }

            let indexA = contactConstraint.pointee.indexA
            let indexB = contactConstraint.pointee.indexB

            let stateA = indexA == B3_NULL_INDEX ? dummyState : states! + Int(indexA)
            let stateB = indexB == B3_NULL_INDEX ? dummyState : states! + Int(indexB)

            if (stateA.pointee.flags & b3_dynamicFlag) != 0 {
                stateA.pointee.linearVelocity = b3MulSub(stateA.pointee.linearVelocity, contactConstraint.pointee.invMassA, linearImpulse)
                stateA.pointee.angularVelocity = b3Sub(stateA.pointee.angularVelocity, b3MulMV(contactConstraint.pointee.invIA, angularImpulseA))
            }

            if (stateB.pointee.flags & b3_dynamicFlag) != 0 {
                stateB.pointee.linearVelocity = b3MulAdd(stateB.pointee.linearVelocity, contactConstraint.pointee.invMassB, linearImpulse)
                stateB.pointee.angularVelocity = b3Add(stateB.pointee.angularVelocity, b3MulMV(contactConstraint.pointee.invIB, angularImpulseB))
            }
        }
    }
}

/// Merged normal and friction loops. This is much more stable for the Jenga stack.
/// Solve the non-penetration constraints with the soft bias. No friction and no restitution.
func b3PushContacts_Overflow(_ context: UnsafeMutablePointer<b3StepContext>) {
    let world = context.pointee.world!
    let color = b3ConstraintGraphColors(b3Address(of: &world.pointee.constraintGraph)) + Int(B3_OVERFLOW_INDEX)
    let contactConstraints = color.pointee.contactConstraints
    let states = context.pointee.states

    // This is a dummy state to represent a static body because static bodies have no solver body.
    var dummyState = b3_identityBodyState

    let contactCount = color.pointee.contacts.count

    let inv_h = context.pointee.inv_h
    let contactSpeed = context.pointee.world!.pointee.contactSpeed

    withUnsafeMutablePointer(to: &dummyState) { dummyState in
        var i: Int32 = 0
        while i < contactCount {
            defer { i += 1 }
            let contactConstraint = contactConstraints! + Int(i)
            let manifoldCount = contactConstraint.pointee.manifoldCount

            let indexA = contactConstraint.pointee.indexA
            let indexB = contactConstraint.pointee.indexB

            let mA = contactConstraint.pointee.invMassA
            let iA = contactConstraint.pointee.invIA
            let mB = contactConstraint.pointee.invMassB
            let iB = contactConstraint.pointee.invIB

            let stateA = indexA == B3_NULL_INDEX ? dummyState : states! + Int(indexA)
            var vA = stateA.pointee.linearVelocity
            var wA = stateA.pointee.angularVelocity
            let dqA = stateA.pointee.deltaRotation

            let stateB = indexB == B3_NULL_INDEX ? dummyState : states! + Int(indexB)
            var vB = stateB.pointee.linearVelocity
            var wB = stateB.pointee.angularVelocity
            let dqB = stateB.pointee.deltaRotation

            let dp = b3Sub(stateB.pointee.deltaPosition, stateA.pointee.deltaPosition)
            let softness = contactConstraint.pointee.softness

            var j: Int32 = 0
            while j < manifoldCount {
                defer { j += 1 }
                let constraint = contactConstraint.pointee.constraints! + Int(j)
                let constraintPoints = b3ManifoldConstraintPoints(constraint)

                let pointCount = constraint.pointee.pointCount
                let normal = constraint.pointee.normal

                var pointIndex: Int32 = 0
                while pointIndex < pointCount {
                    defer { pointIndex += 1 }
                    let cp = constraintPoints + Int(pointIndex)

                    // Fixed anchor points for applying impulses
                    let rA = cp.pointee.rA
                    let rB = cp.pointee.rB

                    // compute current separation
                    // this is subject to round-off error if the anchor is far from the body center of mass
                    let ds = b3Add(dp, b3Sub(b3RotateVector(dqB, rB), b3RotateVector(dqA, rA)))
                    let s = b3Dot(ds, normal) + cp.pointee.baseSeparation

                    let velocityBias: Float
                    let massScale: Float
                    let impulseScale: Float
                    if s > 0.0 {
                        // speculative bias is positive
                        velocityBias = s * inv_h
                        massScale = 1.0
                        impulseScale = 0.0
                    } else {
                        // overlap bias is negative
                        velocityBias = b3MaxFloat(softness.massScale * softness.biasRate * s, -contactSpeed)
                        massScale = softness.massScale
                        impulseScale = softness.impulseScale
                    }

                    // relative normal velocity at contact
                    let vrA = b3Add(vA, b3Cross(wA, rA))
                    let vrB = b3Add(vB, b3Cross(wB, rB))
                    let vn = b3Dot(b3Sub(vrB, vrA), normal)

                    // incremental normal impulse
                    var deltaImpulse = -cp.pointee.normalMass * (massScale * vn + velocityBias) - impulseScale * cp.pointee.normalImpulse

                    // clamp the accumulated impulse
                    let newImpulse = b3MaxFloat(cp.pointee.normalImpulse + deltaImpulse, 0.0)
                    deltaImpulse = newImpulse - cp.pointee.normalImpulse
                    cp.pointee.normalImpulse = newImpulse

                    // apply normal impulse
                    let P = b3MulSV(deltaImpulse, normal)
                    vA = b3MulSub(vA, mA, P)
                    wA = b3Sub(wA, b3MulMV(iA, b3Cross(rA, P)))

                    vB = b3MulAdd(vB, mB, P)
                    wB = b3Add(wB, b3MulMV(iB, b3Cross(rB, P)))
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
}

/// Solve contacts: normal, friction and rolling resistance.
func b3SolveContacts_Overflow(_ context: UnsafeMutablePointer<b3StepContext>) {
    let world = context.pointee.world!
    let color = b3ConstraintGraphColors(b3Address(of: &world.pointee.constraintGraph)) + Int(B3_OVERFLOW_INDEX)
    let contactConstraints = color.pointee.contactConstraints
    let states = context.pointee.states

    // This is a dummy state to represent a static body because static bodies have no solver body.
    var dummyState = b3_identityBodyState

    let contactCount = color.pointee.contacts.count

    let inv_h = context.pointee.inv_h

    withUnsafeMutablePointer(to: &dummyState) { dummyState in
        var i: Int32 = 0
        while i < contactCount {
            defer { i += 1 }
            let contactConstraint = contactConstraints! + Int(i)
            let manifoldCount = contactConstraint.pointee.manifoldCount

            let indexA = contactConstraint.pointee.indexA
            let indexB = contactConstraint.pointee.indexB

            let mA = contactConstraint.pointee.invMassA
            let iA = contactConstraint.pointee.invIA
            let mB = contactConstraint.pointee.invMassB
            let iB = contactConstraint.pointee.invIB

            let stateA = indexA == B3_NULL_INDEX ? dummyState : states! + Int(indexA)
            var vA = stateA.pointee.linearVelocity
            var wA = stateA.pointee.angularVelocity
            let dqA = stateA.pointee.deltaRotation

            let stateB = indexB == B3_NULL_INDEX ? dummyState : states! + Int(indexB)
            var vB = stateB.pointee.linearVelocity
            var wB = stateB.pointee.angularVelocity
            let dqB = stateB.pointee.deltaRotation

            let dp = b3Sub(stateB.pointee.deltaPosition, stateA.pointee.deltaPosition)
            let friction = contactConstraint.pointee.friction
            let rollingResistance = contactConstraint.pointee.rollingResistance

            var j: Int32 = 0
            while j < manifoldCount {
                defer { j += 1 }
                let constraint = contactConstraint.pointee.constraints! + Int(j)
                let constraintPoints = b3ManifoldConstraintPoints(constraint)

                let pointCount = constraint.pointee.pointCount
                let normal = constraint.pointee.normal

                var totalNormalImpulse: Float = 0.0
                var totalTwistLimit: Float = 0.0

                var pointIndex: Int32 = 0
                while pointIndex < pointCount {
                    defer { pointIndex += 1 }
                    let cp = constraintPoints + Int(pointIndex)

                    // Fixed anchor points for applying impulses
                    let rA = cp.pointee.rA
                    let rB = cp.pointee.rB

                    // compute current separation
                    // this is subject to round-off error if the anchor is far from the body center of mass
                    let ds = b3Add(dp, b3Sub(b3RotateVector(dqB, rB), b3RotateVector(dqA, rA)))
                    let s = b3Dot(ds, normal) + cp.pointee.baseSeparation

                    // speculative bias, zero when overlapped
                    let velocityBias: Float = s > 0.0 ? s * inv_h : 0.0

                    // relative normal velocity at contact
                    let vrA = b3Add(vA, b3Cross(wA, rA))
                    let vrB = b3Add(vB, b3Cross(wB, rB))
                    let vn = b3Dot(b3Sub(vrB, vrA), normal)

                    // incremental normal impulse
                    var deltaImpulse = -cp.pointee.normalMass * (vn + velocityBias)

                    // clamp the accumulated impulse
                    let newImpulse = b3MaxFloat(cp.pointee.normalImpulse + deltaImpulse, 0.0)
                    deltaImpulse = newImpulse - cp.pointee.normalImpulse
                    cp.pointee.normalImpulse = newImpulse
                    cp.pointee.totalNormalImpulse += newImpulse
                    totalNormalImpulse += newImpulse
                    totalTwistLimit += cp.pointee.leverArm * newImpulse

                    // apply normal impulse
                    let P = b3MulSV(deltaImpulse, normal)
                    vA = b3MulSub(vA, mA, P)
                    wA = b3Sub(wA, b3MulMV(iA, b3Cross(rA, P)))

                    vB = b3MulAdd(vB, mB, P)
                    wB = b3Add(wB, b3MulMV(iB, b3Cross(rB, P)))
                }

                // Central twist friction
                do {
                    let twistSpeed = b3Dot(constraint.pointee.normal, b3Sub(wB, wA))
                    let maxImpulse = friction * totalTwistLimit
                    var deltaImpulse = -constraint.pointee.twistMass * twistSpeed
                    let oldImpulse = constraint.pointee.twistImpulse
                    constraint.pointee.twistImpulse = b3ClampFloat(oldImpulse + deltaImpulse, -maxImpulse, maxImpulse)
                    deltaImpulse = constraint.pointee.twistImpulse - oldImpulse

                    wA = b3Sub(wA, b3MulMV(iA, b3MulSV(deltaImpulse, constraint.pointee.normal)))
                    wB = b3Add(wB, b3MulMV(iB, b3MulSV(deltaImpulse, constraint.pointee.normal)))
                }

                // Rolling resistance
                if rollingResistance > 0.0 {
                    var deltaImpulse = b3Neg(b3MulMV(contactConstraint.pointee.rollingMass, b3Sub(wB, wA)))
                    let oldImpulse = constraint.pointee.rollingImpulse
                    constraint.pointee.rollingImpulse = b3Add(oldImpulse, deltaImpulse)

                    let maxImpulse = rollingResistance * totalNormalImpulse
                    let magSqr = b3Dot(constraint.pointee.rollingImpulse, constraint.pointee.rollingImpulse)
                    if magSqr > maxImpulse * maxImpulse + FLT_EPSILON {
                        constraint.pointee.rollingImpulse = b3MulSV(maxImpulse / magSqr.squareRoot(), constraint.pointee.rollingImpulse)
                    }

                    deltaImpulse = b3Sub(constraint.pointee.rollingImpulse, oldImpulse)

                    wA = b3Sub(wA, b3MulMV(iA, deltaImpulse))
                    wB = b3Add(wB, b3MulMV(iB, deltaImpulse))
                }

                // Central friction
                do {
                    let tangent1 = constraint.pointee.tangent1
                    let tangent2 = constraint.pointee.tangent2

                    // Fixed anchor points for applying impulses
                    let rA = constraint.pointee.centerA
                    let rB = constraint.pointee.centerB

                    // Relative tangent velocity at contact
                    let vrA = b3Add(vA, b3Cross(wA, rA))
                    let vrB = b3Add(vB, b3Cross(wB, rB))
                    let vr = b3Sub(vrB, vrA)
                    let vt = b3Vec2(
                        x: b3Dot(vr, tangent1) - constraint.pointee.tangentVelocity1,
                        y: b3Dot(vr, tangent2) - constraint.pointee.tangentVelocity2
                    )

                    // Incremental tangent impulse
                    let tm = b3MulMV2(constraint.pointee.tangentMass, vt)
                    var deltaImpulse = b3Vec2(x: -tm.x, y: -tm.y)
                    var newImpulse = b3Vec2(
                        x: constraint.pointee.frictionImpulse.x + deltaImpulse.x,
                        y: constraint.pointee.frictionImpulse.y + deltaImpulse.y
                    )

                    let maxImpulse = friction * totalNormalImpulse

                    // Clamp the accumulated impulse
                    let lengthSquared = b3Dot2(newImpulse, newImpulse)
                    if lengthSquared > maxImpulse * maxImpulse {
                        let scale = maxImpulse / lengthSquared.squareRoot()
                        newImpulse.x *= scale
                        newImpulse.y *= scale
                    }
                    deltaImpulse = b3Sub2(newImpulse, constraint.pointee.frictionImpulse)
                    constraint.pointee.frictionImpulse = newImpulse

                    // Apply delta impulse
                    let P = b3Blend2(deltaImpulse.x, tangent1, deltaImpulse.y, tangent2)
                    vA = b3MulSub(vA, mA, P)
                    wA = b3Sub(wA, b3MulMV(iA, b3Cross(rA, P)))
                    vB = b3MulAdd(vB, mB, P)
                    wB = b3Add(wB, b3MulMV(iB, b3Cross(rB, P)))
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
}

func b3ApplyRestitution_Overflow(_ context: UnsafeMutablePointer<b3StepContext>) {
    let world = context.pointee.world!
    let color = b3ConstraintGraphColors(b3Address(of: &world.pointee.constraintGraph)) + Int(B3_OVERFLOW_INDEX)
    let contactConstraints = color.pointee.contactConstraints
    let states = context.pointee.states

    let threshold = world.pointee.restitutionThreshold
    let inv_h = context.pointee.inv_h
    let propagate = world.pointee.enableRestitutionPropagation

    var dummyState = b3_identityBodyState

    let contactCount = color.pointee.contacts.count

    withUnsafeMutablePointer(to: &dummyState) { dummyState in
        var i: Int32 = 0
        while i < contactCount {
            defer { i += 1 }
            let contactConstraint = contactConstraints! + Int(i)
            let restitution = contactConstraint.pointee.restitution
            if propagate == false && restitution == 0.0 {
                continue
            }

            let manifoldCount = contactConstraint.pointee.manifoldCount

            let indexA = contactConstraint.pointee.indexA
            let indexB = contactConstraint.pointee.indexB

            let mA = contactConstraint.pointee.invMassA
            let iA = contactConstraint.pointee.invIA
            let mB = contactConstraint.pointee.invMassB
            let iB = contactConstraint.pointee.invIB

            let stateA = indexA == B3_NULL_INDEX ? dummyState : states! + Int(indexA)
            var vA = stateA.pointee.linearVelocity
            var wA = stateA.pointee.angularVelocity
            let dqA = stateA.pointee.deltaRotation

            let stateB = indexB == B3_NULL_INDEX ? dummyState : states! + Int(indexB)
            var vB = stateB.pointee.linearVelocity
            var wB = stateB.pointee.angularVelocity
            let dqB = stateB.pointee.deltaRotation

            let dp = b3Sub(stateB.pointee.deltaPosition, stateA.pointee.deltaPosition)

            var j: Int32 = 0
            while j < manifoldCount {
                defer { j += 1 }
                let constraint = contactConstraint.pointee.constraints! + Int(j)
                let constraintPoints = b3ManifoldConstraintPoints(constraint)

                let pointCount = constraint.pointee.pointCount
                let normal = constraint.pointee.normal

                var pointIndex: Int32 = 0
                while pointIndex < pointCount {
                    defer { pointIndex += 1 }
                    let cp = constraintPoints + Int(pointIndex)

                    let rA = cp.pointee.rA
                    let rB = cp.pointee.rB

                    // The total normal impulse is 0 for speculative points.
                    let compressionImpulse = cp.pointee.totalNormalImpulse - cp.pointee.restitutionImpulse
                    let armed = restitution > 0.0 && cp.pointee.relativeVelocity < -threshold && compressionImpulse > 0.0

                    let velocityBias: Float
                    if armed {
                        velocityBias = restitution * cp.pointee.relativeVelocity
                    } else {
                        let ds = b3Add(dp, b3Sub(b3RotateVector(dqB, rB), b3RotateVector(dqA, rA)))
                        let s = b3Dot(ds, normal) + cp.pointee.baseSeparation

                        velocityBias = s > 0.0 ? s * inv_h : 0.0
                    }

                    let vrA = b3Add(vA, b3Cross(wA, rA))
                    let vrB = b3Add(vB, b3Cross(wB, rB))
                    let vn = b3Dot(b3Sub(vrB, vrA), normal)

                    var impulse = -cp.pointee.normalMass * (vn + velocityBias)

                    let newImpulse = b3MaxFloat(cp.pointee.normalImpulse + impulse, 0.0)
                    impulse = newImpulse - cp.pointee.normalImpulse

                    let approachImpulse = b3MinFloat(b3MaxFloat(-cp.pointee.normalMass * vn, 0.0), b3MaxFloat(impulse, 0.0))

                    if armed {
                        // Poisson kinetic restitution guarantees no energy gain.
                        let allowance = restitution * (compressionImpulse + approachImpulse) - cp.pointee.restitutionImpulse
                        impulse = b3MinFloat(impulse, approachImpulse + b3MaxFloat(allowance, 0.0))
                    }

                    cp.pointee.normalImpulse += impulse
                    cp.pointee.restitutionImpulse += impulse - approachImpulse
                    cp.pointee.totalNormalImpulse += impulse

                    let P = b3MulSV(impulse, normal)
                    vA = b3MulSub(vA, mA, P)
                    wA = b3Sub(wA, b3MulMV(iA, b3Cross(rA, P)))

                    vB = b3MulAdd(vB, mB, P)
                    wB = b3Add(wB, b3MulMV(iB, b3Cross(rB, P)))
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
}

func b3StoreImpulses_Overflow(_ context: UnsafeMutablePointer<b3StepContext>) {
    let world = context.pointee.world!

    let overflow = b3ConstraintGraphColors(b3Address(of: &world.pointee.constraintGraph)) + Int(B3_OVERFLOW_INDEX)
    let base = overflow.pointee.contactConstraints
    let contactCount = overflow.pointee.contacts.count

    let taskContext = world.pointee.taskContexts.data!
    var hasHitEvents = taskContext.pointee.hasHitEvents
    let negHitThreshold = -world.pointee.hitEventThreshold

    var index: Int32 = 0
    while index < contactCount {
        defer { index += 1 }
        let contactConstraint = base! + Int(index)

        // Having this contact pointer simplifies impulse storage
        let contact = contactConstraint.pointee.contact!

        B3_VALIDATE(contact.pointee.contactId == overflow.pointee.contacts.data![Int(index)].contactId)

        let manifoldCount = contactConstraint.pointee.manifoldCount
        B3_ASSERT(manifoldCount == contact.pointee.manifoldCount)

        let checkHitEvents = (contact.pointee.flags & b3_simEnableHitEvent) != 0
        var flagged = false

        var manifoldIndex: Int32 = 0
        while manifoldIndex < manifoldCount {
            defer { manifoldIndex += 1 }
            let manifold = contact.pointee.manifolds! + Int(manifoldIndex)
            let constraint = contactConstraint.pointee.constraints! + Int(manifoldIndex)
            manifold.pointee.twistImpulse = constraint.pointee.twistImpulse
            manifold.pointee.frictionImpulse = b3Blend2(
                constraint.pointee.frictionImpulse.x, constraint.pointee.tangent1,
                constraint.pointee.frictionImpulse.y, constraint.pointee.tangent2
            )
            manifold.pointee.rollingImpulse = constraint.pointee.rollingImpulse

            let constraintPoints = b3ManifoldConstraintPoints(constraint)
            let manifoldPoints = b3ManifoldPoints(manifold)

            let count = constraint.pointee.pointCount
            B3_ASSERT(count == manifold.pointee.pointCount)
            var pointIndex: Int32 = 0
            while pointIndex < count {
                defer { pointIndex += 1 }
                let cp = constraintPoints + Int(pointIndex)
                let mp = manifoldPoints + Int(pointIndex)
                mp.pointee.normalImpulse = cp.pointee.normalImpulse
                mp.pointee.totalNormalImpulse = cp.pointee.totalNormalImpulse

                if checkHitEvents && flagged == false && mp.pointee.normalVelocity < negHitThreshold
                    && mp.pointee.totalNormalImpulse > 0.0
                {
                    b3SetBit(&taskContext.pointee.hitEventBitSet, contact.pointee.contactId)
                    hasHitEvents = true
                    flagged = true
                }
            }
        }
    }

    taskContext.pointee.hasHitEvents = hasHitEvents
}

// MARK: The wide dispatch
//
// Box3D's arm64 build has no width 8, so these always take the 4-wide
// build, whatever `world->simdWidth` says.

func b3PrepareContacts_Convex(_ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>) {
    b3PrepareContacts_ConvexW4(block, context)
}

func b3WarmStartContacts_Convex(_ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>) {
    b3WarmStartContacts_ConvexW4(block, context)
}

func b3PushContacts_Convex(_ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>) {
    b3PushContacts_ConvexW4(block, context)
}

func b3SolveContacts_Convex(_ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>) {
    b3SolveContacts_ConvexW4(block, context)
}

func b3ApplyRestitution_Convex(_ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>) {
    b3ApplyRestitution_ConvexW4(block, context)
}

func b3StoreImpulses_Convex(_ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>, _ workerIndex: Int32) {
    b3StoreImpulses_ConvexW4(block, context, workerIndex)
}

func b3GetWideContactConstraintByteCount(_ simdWidth: Int32) -> Int32 {
    _ = simdWidth
    return b3GetWideContactConstraintByteCountW4()
}

func b3PrepareContacts_MeshWide(_ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>) {
    b3PrepareContacts_MeshWideW4(block, context)
}

func b3WarmStartContacts_MeshWide(_ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>) {
    b3WarmStartContacts_MeshWideW4(block, context)
}

func b3PushContacts_MeshWide(_ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>) {
    b3PushContacts_MeshWideW4(block, context)
}

func b3SolveContacts_MeshWide(_ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>) {
    b3SolveContacts_MeshWideW4(block, context)
}

func b3ApplyRestitution_MeshWide(_ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>) {
    b3ApplyRestitution_MeshWideW4(block, context)
}

func b3StoreImpulses_MeshWide(_ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>, _ workerIndex: Int32) {
    b3StoreImpulses_MeshWideW4(block, context, workerIndex)
}

func b3GetWideMeshConstraintByteCount(_ simdWidth: Int32) -> Int32 {
    _ = simdWidth
    return b3GetWideMeshConstraintByteCountW4()
}

func b3GetWideMeshManifoldByteCount(_ simdWidth: Int32) -> Int32 {
    _ = simdWidth
    return b3GetWideMeshManifoldByteCountW4()
}
