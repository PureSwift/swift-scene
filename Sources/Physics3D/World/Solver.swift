//
//  Solver.swift
//  Physics3D
//
//  Box3D's solver.c: the solver's tasks (integrating velocities and
//  positions, the joint tasks, the solver stages and blocks the solver task
//  runs), continuous collision, body finalization, and the step's solve
//  phases `b3BeginSolve`, `b3BeginFinalize`, `b3BeginBullets` and
//  `b3EndBullets`.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  As in Box3D, the phases set up their work and add it to the step's task
//  batch (ParallelFor.swift's `b3AddTask` and `b3StageParallelFor`); the
//  step driver runs the batch through the world's enqueue function, which
//  runs each task inline. One worker: `b3BeginSolve` adds one solver task,
//  which claims the orchestrator and runs every stage itself, a stage's
//  blocks in order from block 0, as the orchestrator's ring sweep does when
//  it is the only worker. The worker branch of `b3SolverTask`, which spins
//  on the sync bits, is ported but never runs. Timers, profiling and Tracy
//  zones are left out: the profile stays zero.
//
//  `b3BeginSolve` only takes the 4-wide path: `world->simdWidth` is 4 (the
//  wide byte counts are the W4 types').
//

// these are useful for solver testing
private let ITERATIONS: Int32 = 1
private let RELAX_ITERATIONS: Int32 = 1

/// C's `b3Pause`, the spin loop's CPU hint: nothing to do in Swift.
@inline(__always)
private func b3Pause() {}

/// C's `b3Yield` (platform.c), which yields the thread: one worker never
/// spins.
@inline(__always)
private func b3Yield() {}

// Integrate velocities, apply damping, and gyroscopic torque
func b3IntegrateVelocitiesTask(_ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>) {
    B3_VALIDATE(
        block.startIndex + Int32(block.count) <= b3GetSolverSet(context.pointee.world!, b3_awakeSet).pointee.bodyStates.count
    )

    let states = context.pointee.states!
    let sims = context.pointee.sims!

    let gravity = context.pointee.world!.pointee.gravity
    let h = context.pointee.h

    for i in block.startIndex ..< block.startIndex + Int32(block.count) {
        let sim = sims + Int(i)
        let state = states + Int(i)

        var v = state.pointee.linearVelocity
        var w = state.pointee.angularVelocity

        // Damping math
        // Differential equation: dv/dt + c * v = 0
        // Solution: v(t) = v0 * exp(-c * t)
        // Time step: v(t + dt) = v0 * exp(-c * (t + dt)) = v0 * exp(-c * t) * exp(-c * dt) = v(t) * exp(-c * dt)
        // v2 = exp(-c * dt) * v1
        // Pade approximation:
        // v2 = v1 * 1 / (1 + c * dt)
        let linearDamping: Float = 1.0 / (1.0 + h * sim.pointee.linearDamping)
        let angularDamping: Float = 1.0 / (1.0 + h * sim.pointee.angularDamping)

        // Gravity scale will be zero for kinematic bodies
        let gravityScale: Float = sim.pointee.invMass > 0.0 ? sim.pointee.gravityScale : 0.0

        let linearVelocityDelta = b3Blend2(h * sim.pointee.invMass, sim.pointee.force, h * gravityScale, gravity)
        v = b3MulAdd(linearVelocityDelta, linearDamping, v)

        let angularVelocityDelta = b3MulSV(h, b3MulMV(sim.pointee.invInertiaWorld, sim.pointee.torque))
        w = b3MulAdd(angularVelocityDelta, angularDamping, w)

        // Gyroscopic torque by solving this nonlinear equation using Newton-Raphson.
        // I * (w2 - w1) + h * cross(w2, I * w2) = 0
        // This is all done in local coordinates where the Jacobian is easier to compute.
        // This improves the simulation of long skinny bodies.
        // If the principal inertia values of I are roughly equal (isotropic) then
        // cross(w2, I * w2) ~= 0, so this can be skipped.
        if (sim.pointee.flags & b3_enableGyroscopicTorque) != 0 {
            // Get current rotation.
            let q0 = sim.pointee.transform.q
            let q = b3MulQuat(state.pointee.deltaRotation, q0)

            // Compute local angular velocity
            let omega1 = b3InvRotateVector(q, w)
            var omega2 = omega1

            // Symmetric inertia tensor: 6 unique entries (column-major)
            let i00: Float = sim.pointee.inertia.cx.x
            let i01: Float = sim.pointee.inertia.cy.x
            let i02: Float = sim.pointee.inertia.cz.x
            let i11: Float = sim.pointee.inertia.cy.y
            let i12: Float = sim.pointee.inertia.cz.y
            let i22: Float = sim.pointee.inertia.cz.z

            for _ in 0 ..< B3_GYROSCOPIC_ITERATIONS {
                let w1: Float = omega2.x
                let w2: Float = omega2.y
                let w3: Float = omega2.z

                // Iw = I * omega2 (shared between residual and Jacobian)
                let Iw1: Float = i00 * w1 + i01 * w2 + i02 * w3
                let Iw2: Float = i01 * w1 + i11 * w2 + i12 * w3
                let Iw3: Float = i02 * w1 + i12 * w2 + i22 * w3

                // Residual: b = I * (omega2 - omega1) + h * cross(omega2, I * omega2)
                let dw = b3Sub(omega2, omega1)
                let bx: Float = i00 * dw.x + i01 * dw.y + i02 * dw.z + h * (w2 * Iw3 - w3 * Iw2)
                let by: Float = i01 * dw.x + i11 * dw.y + i12 * dw.z + h * (w3 * Iw1 - w1 * Iw3)
                let bz: Float = i02 * dw.x + i12 * dw.y + i22 * dw.z + h * (w1 * Iw2 - w2 * Iw1)
                let b = b3Vec3(x: bx, y: by, z: bz)

                // Jacobian J = I + h * (skew(omega2) * I - skew(I * omega2))
                // Jacobian derived by Erin Catto, Ph.D. Do not attempt to do this without a Ph.D.
                // Doubled inertia terms above fold into Iw, e.g. row 2 col 1: i00*w3 - i02*w1 - Iw3.
                let j00: Float = i00 + h * (w2 * i02 - w3 * i01)
                let j01: Float = i01 + h * (w3 * i00 - w1 * i02 - Iw3)
                let j02: Float = i02 + h * (w1 * i01 - w2 * i00 + Iw2)
                let j10: Float = i01 + h * (w2 * i12 - w3 * i11 + Iw3)
                let j11: Float = i11 + h * (w3 * i01 - w1 * i12)
                let j12: Float = i12 + h * (w1 * i11 - w2 * i01 - Iw1)
                let j20: Float = i02 + h * (w2 * i22 - w3 * i12 - Iw2)
                let j21: Float = i12 + h * (w3 * i02 - w1 * i22 + Iw1)
                let j22: Float = i22 + h * (w1 * i12 - w2 * i02)
                let J = b3Matrix3(
                    cx: b3Vec3(x: j00, y: j01, z: j02),
                    cy: b3Vec3(x: j10, y: j11, z: j12),
                    cz: b3Vec3(x: j20, y: j21, z: j22)
                )

                omega2 = b3Sub(omega2, b3Solve3(J, b))
            }

            w = b3RotateVector(q, omega2)
        }

        state.pointee.linearVelocity = v
        state.pointee.angularVelocity = w
    }
}

func b3IntegratePositionsTask(_ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>) {
    B3_VALIDATE(
        block.startIndex + Int32(block.count) <= b3GetSolverSet(context.pointee.world!, b3_awakeSet).pointee.bodyStates.count
    )

    let states = context.pointee.states!
    let h = context.pointee.h
    let maxLinearSpeed = context.pointee.maxLinearVelocity
    let maxAngularSpeed: Float = B3_MAX_ROTATION * context.pointee.inv_dt
    let maxLinearSpeedSquared: Float = maxLinearSpeed * maxLinearSpeed
    let maxAngularSpeedSquared: Float = maxAngularSpeed * maxAngularSpeed

    for i in block.startIndex ..< block.startIndex + Int32(block.count) {
        let state = states + Int(i)

        var v = state.pointee.linearVelocity
        var w = state.pointee.angularVelocity

        // Clamp to max linear speed
        if b3Dot(v, v) > maxLinearSpeedSquared {
            let ratio: Float = maxLinearSpeed / b3Length(v)
            v = b3MulSV(ratio, v)
            state.pointee.flags |= b3_isSpeedCapped
        }

        // Clamp to max angular speed
        if b3Dot(w, w) > maxAngularSpeedSquared && (state.pointee.flags & b3_allowFastRotation) == 0 {
            let ratio: Float = maxAngularSpeed / b3Length(w)
            w = b3MulSV(ratio, w)
            state.pointee.flags |= b3_isSpeedCapped
        }

        state.pointee.linearVelocity = v
        state.pointee.angularVelocity = w
        state.pointee.deltaPosition = b3MulAdd(state.pointee.deltaPosition, h, v)
        state.pointee.deltaRotation = b3IntegrateRotation(state.pointee.deltaRotation, b3MulSV(h, w))
    }
}

/// C's `context->jointPrepareSpans`, as a pointer.
@inline(__always)
private func b3JointPrepareSpans(_ context: UnsafeMutablePointer<b3StepContext>) -> UnsafeMutablePointer<b3JointPrepareSpan> {
    UnsafeMutableRawPointer(b3Address(of: &context.pointee.jointPrepareSpans.storage)).assumingMemoryBound(to: b3JointPrepareSpan.self)
}

private func b3PrepareJointsTask(_ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>) {
    let spans = b3JointPrepareSpans(context)

    var index = block.startIndex
    let endIndex = block.startIndex + Int32(block.count)

    // Find color for start index. Linear search but fast.
    var colorIndex = 0
    while spans[colorIndex + 1].start <= index {
        colorIndex += 1
    }

    // Loop over block
    while index < endIndex {
        let colorStart = spans[colorIndex].start
        let colorEndIndex = b3MinInt(spans[colorIndex + 1].start, endIndex)
        let joints = spans[colorIndex].joints

        // Loop over color
        while index < colorEndIndex {
            B3_ASSERT(0 <= index - colorStart && index - colorStart < spans[colorIndex].count)
            let joint = joints! + Int(index - colorStart)
            b3PrepareJoint(joint, context)
            index += 1
        }

        // Advance to next color
        colorIndex += 1
    }
}

private func b3WarmStartJointsTask(_ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>) {
    let color = b3ConstraintGraphColors(context.pointee.graph!) + Int(block.colorIndex)
    let joints = color.pointee.jointSims.data

    for i in block.startIndex ..< block.startIndex + Int32(block.count) {
        let joint = joints! + Int(i)
        b3WarmStartJoint(joint, context)
    }
}

private func b3SolveJointsTask(_ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>, _ useBias: Bool, _ workerIndex: Int32) {
    let color = b3ConstraintGraphColors(context.pointee.graph!) + Int(block.colorIndex)
    let joints = color.pointee.jointSims.data

    B3_ASSERT(0 <= block.startIndex && block.startIndex + Int32(block.count) <= color.pointee.jointSims.count)

    let world = context.pointee.world!
    let jointStateBitSet = b3Address(of: &world.pointee.taskContexts.data![Int(workerIndex)].jointStateBitSet)

    for i in block.startIndex ..< block.startIndex + Int32(block.count) {
        let joint = joints! + Int(i)
        b3SolveJoint(joint, context, useBias)

        if useBias && (joint.pointee.forceThreshold < Float.greatestFiniteMagnitude || joint.pointee.torqueThreshold < Float.greatestFiniteMagnitude)
            && b3GetBit(jointStateBitSet.pointee, joint.pointee.jointId) == false
        {
            var force: Float = 0
            var torque: Float = 0
            b3GetJointReaction(world, joint, context.pointee.inv_h, &force, &torque)

            // Check thresholds. A zero threshold means all awake joints get reported.
            if force >= joint.pointee.forceThreshold || torque >= joint.pointee.torqueThreshold {
                // Flag this joint for processing.
                b3SetBit(&jointStateBitSet.pointee, joint.pointee.jointId)
            }
        }
    }
}

let B2_MAX_CONTINUOUS_SENSOR_HITS: Int32 = 8

struct b3ContinuousContext {
    var world: UnsafeMutablePointer<b3World>? = nil
    var fastBodySim: UnsafeMutablePointer<b3BodySim>? = nil
    var fastShape: UnsafeMutablePointer<b3Shape>? = nil
    var centroid1 = b3Vec3(), centroid2 = b3Vec3()
    var sweep = b3Sweep()
    /// World base for re-centering sweeps. Keeps TOI in float precision far from the origin.
    var base = b3Pos()
    var fraction: Float = 0
    var sensorHits = FixedArray8(repeating: b3SensorHit())
    var sensorFractions = FixedArray8<Float>(repeating: 0)
    var sensorCount: Int32 = 0

    var distanceIterations: Int32 = 0
    var pushBackIterations: Int32 = 0
    var rootIterations: Int32 = 0
}

// This is called from b3DynamicTree_Query for continuous collision
private func b3ContinuousQueryCallback(_ proxyId: Int32, _ userData: UInt64, _ context: UnsafeMutableRawPointer?) -> Bool {
    let shapeId = Int32(truncatingIfNeeded: userData)
    let continuousContext = context!.assumingMemoryBound(to: b3ContinuousContext.self)

    let fastShape = continuousContext.pointee.fastShape!
    let fastBodySim = continuousContext.pointee.fastBodySim!

    B3_ASSERT(fastShape.pointee.sensorIndex == B3_NULL_INDEX)

    // Skip same shape
    if shapeId == fastShape.pointee.id {
        return true
    }

    let world = continuousContext.pointee.world!
    let shape = b3Array_Get(world.pointee.shapes, shapeId)

    // Skip same body
    if shape.pointee.bodyId == fastShape.pointee.bodyId {
        return true
    }

    // Skip sensors unless both shapes want sensor events
    let isSensor = shape.pointee.sensorIndex != B3_NULL_INDEX
    let sensorEvents = UInt32(b3ShapeFlagBits(b3_enableSensorEvents))
    if isSensor && ((UInt32(shape.pointee.flags) & sensorEvents) == 0 || (UInt32(fastShape.pointee.flags) & sensorEvents) == 0) {
        return true
    }

    // Skip filtered shapes
    var canCollide = b3ShouldShapesCollide(fastShape.pointee.filter, shape.pointee.filter)
    if canCollide == false {
        return true
    }

    let body = b3Array_Get(world.pointee.bodies, shape.pointee.bodyId)

    let bodySim = b3GetBodySim(world, body)
    B3_ASSERT(body.pointee.type == b3_staticBody || (fastBodySim.pointee.flags & b3_isBullet) != 0)

    // Skip bullets
    if (body.pointee.flags & b3_isBullet) != 0 {
        return true
    }

    // Skip filtered bodies
    let fastBody = b3Array_Get(world.pointee.bodies, fastBodySim.pointee.bodyId)
    canCollide = b3ShouldBodiesCollide(world, fastBody, body)
    if canCollide == false {
        return true
    }

    // Custom user filtering
    let customFiltering = UInt32(b3ShapeFlagBits(b3_enableCustomFiltering))
    if (UInt32(shape.pointee.flags) & customFiltering) != 0 || (UInt32(fastShape.pointee.flags) & customFiltering) != 0 {
        if let customFilterFcn = world.pointee.customFilterFcn {
            let idA = b3ShapeId(index1: shape.pointee.id + 1, world0: world.pointee.worldId, generation: shape.pointee.generation)
            let idB = b3ShapeId(index1: fastShape.pointee.id + 1, world0: world.pointee.worldId, generation: fastShape.pointee.generation)
            canCollide = customFilterFcn(idA, idB, world.pointee.customFilterContext)
            if canCollide == false {
                return true
            }
        }
    }

    // todo does having a sweep on shapeA help with bullets?
    let sweepA = b3MakeRelativeSweep(bodySim, continuousContext.pointee.base)

    // Time of impact versus shape. Supports all shape types
    let output = b3ShapeTimeOfImpact(shape, fastShape, sweepA, continuousContext.pointee.sweep, continuousContext.pointee.fraction)
    if isSensor {
        // Only accept a sensor hit that is sooner than the current solid hit.
        if output.fraction <= continuousContext.pointee.fraction && continuousContext.pointee.sensorCount < B2_MAX_CONTINUOUS_SENSOR_HITS {
            let index = Int(continuousContext.pointee.sensorCount)

            // The hit shape is a sensor
            let sensorHit = b3SensorHit(sensorId: shape.pointee.id, visitorId: fastShape.pointee.id)

            continuousContext.pointee.sensorHits[index] = sensorHit
            continuousContext.pointee.sensorFractions[index] = output.fraction
            continuousContext.pointee.sensorCount += 1
        }
    } else if 0.0 < output.fraction && output.fraction < continuousContext.pointee.fraction {
        var didHit = true

        let preSolveEvents = UInt32(b3ShapeFlagBits(b3_enablePreSolveEvents))
        if didHit && ((UInt32(shape.pointee.flags) & preSolveEvents) != 0 || (UInt32(fastShape.pointee.flags) & preSolveEvents) != 0) {
            let shapeIdA = b3ShapeId(index1: shape.pointee.id + 1, world0: world.pointee.worldId, generation: shape.pointee.generation)
            let shapeIdB = b3ShapeId(index1: fastShape.pointee.id + 1, world0: world.pointee.worldId, generation: fastShape.pointee.generation)
            let point = b3OffsetPos(continuousContext.pointee.base, output.point)
            didHit = world.pointee.preSolveFcn!(shapeIdA, shapeIdB, point, output.normal, world.pointee.preSolveContext)
        }

        if didHit {
            continuousContext.pointee.fraction = output.fraction
            continuousContext.pointee.distanceIterations = b3MaxInt(continuousContext.pointee.distanceIterations, output.distanceIterations)
            continuousContext.pointee.pushBackIterations = b3MaxInt(continuousContext.pointee.pushBackIterations, output.pushBackIterations)
            continuousContext.pointee.rootIterations = b3MaxInt(continuousContext.pointee.rootIterations, output.rootIterations)
        }
    }

    // Continue query
    return true
}

private func b3IsShapeFast(
    _ shape: UnsafePointer<b3Shape>, _ centroid1: b3Vec3, _ centroid2: b3Vec3, _ rotationChord: Float, _ safetyFactor: Float
) -> Bool {
    let radius: Float
    switch shape.pointee.type {
    case b3_sphereShape:
        radius = shape.pointee.sphere.radius

    case b3_capsuleShape:
        radius = 0.5 * b3Distance(shape.pointee.capsule.center1, shape.pointee.capsule.center2) + shape.pointee.capsule.radius

    case b3_hullShape:
        let farthestPoint = b3FarthestPointOnAABB(shape.pointee.hull!.pointee.aabb, shape.pointee.localCentroid)
        radius = b3Distance(farthestPoint, shape.pointee.localCentroid)

    default:
        return true
    }

    let minExtent = b3ComputeShapeMinExtent(shape.pointee, shape.pointee.localCentroid)
    let maxMotion: Float = b3Distance(centroid1, centroid2) + rotationChord * radius
    return maxMotion > safetyFactor * minExtent
}

// Continuous collision of dynamic versus static
func b3SolveContinuous(
    _ world: UnsafeMutablePointer<b3World>, _ bodySimIndex: Int32, _ taskContext: UnsafeMutablePointer<b3TaskContext>, _ dt: Float
) {
    let awakeSet = b3GetSolverSet(world, b3_awakeSet)
    let fastBodySim = b3Array_Get(awakeSet.pointee.bodySims, bodySimIndex)
    B3_VALIDATE((fastBodySim.pointee.flags & b3_isFast) != 0)

    // Re-center the sweep on the fast body so the TOI and the swept query stay in float precision
    let base = fastBodySim.pointee.center0

    let sweep = b3MakeRelativeSweep(fastBodySim, base)

    var xf1 = b3Transform()
    xf1.q = sweep.q1
    xf1.p = b3Sub(sweep.c1, b3RotateVector(sweep.q1, sweep.localCenter))

    var xf2 = b3Transform()
    xf2.q = sweep.q2
    xf2.p = b3Sub(sweep.c2, b3RotateVector(sweep.q2, sweep.localCenter))

    let fastBody = b3Array_Get(world.pointee.bodies, fastBodySim.pointee.bodyId)

    var context = b3ContinuousContext()
    context.world = world
    context.sweep = sweep
    context.base = base
    context.fastBodySim = fastBodySim
    context.fraction = 1.0

    let isBullet = (fastBodySim.pointee.flags & b3_isBullet) != 0
    let safetyFactor = fastBody.pointee.safetyFactor
    let rotationChord: Float = 2.0 * b3Length(b3InvMulQuat(sweep.q1, sweep.q2).v)

    withUnsafeMutablePointer(to: &context) { contextPointer in
        let rawContext = UnsafeMutableRawPointer(contextPointer)

        var shapeId = fastBody.pointee.headShapeId
        while shapeId != B3_NULL_INDEX {
            let fastShape = b3Array_Get(world.pointee.shapes, shapeId)
            shapeId = fastShape.pointee.nextShapeId

            contextPointer.pointee.fastShape = fastShape
            contextPointer.pointee.centroid1 = b3TransformPoint(xf1, fastShape.pointee.localCentroid)
            contextPointer.pointee.centroid2 = b3TransformPoint(xf2, fastShape.pointee.localCentroid)

            let box1 = fastShape.pointee.aabb
            // xf2 is relative to the base, so translate the box back to world space, rounding outward
            let box2 = b3OffsetAABB(b3ComputeShapeAABB(fastShape.pointee, xf2), base)

            // Store this to avoid double computation in the case there is no impact event
            fastShape.pointee.aabb = box2

            // No continuous collision for meshes
            if fastShape.pointee.type == b3_meshShape || fastShape.pointee.type == b3_heightShape {
                continue
            }

            // No continuous collision for sensors
            if fastShape.pointee.sensorIndex != B3_NULL_INDEX {
                continue
            }

            if isBullet == false {
                let isShapeFast = b3IsShapeFast(
                    fastShape, contextPointer.pointee.centroid1, contextPointer.pointee.centroid2, rotationChord, safetyFactor
                )
                if isShapeFast == false {
                    continue
                }
            }

            let sweptBox = b3AABB_Union(box1, box2)
            _ = b3DynamicTree_Query(world.pointee.broadPhase.trees[Int(b3_staticBody.rawValue)], sweptBox, B3_DEFAULT_MASK_BITS, false) {
                b3ContinuousQueryCallback($0, $1, rawContext)
            }

            if isBullet {
                _ = b3DynamicTree_Query(
                    world.pointee.broadPhase.trees[Int(b3_kinematicBody.rawValue)], sweptBox, B3_DEFAULT_MASK_BITS, false
                ) {
                    b3ContinuousQueryCallback($0, $1, rawContext)
                }
                _ = b3DynamicTree_Query(world.pointee.broadPhase.trees[Int(b3_dynamicBody.rawValue)], sweptBox, B3_DEFAULT_MASK_BITS, false) {
                    b3ContinuousQueryCallback($0, $1, rawContext)
                }
            }
        }
    }

    let speculativeScalar = B3_SPECULATIVE_DISTANCE

    if context.fraction < 1.0 {
        // Handle time of impact event. The sweep is relative to the base, so re-add the base
        // to return the advanced pose to world space.
        let q = b3NLerp(sweep.q1, sweep.q2, context.fraction)
        let c = b3Lerp(sweep.c1, sweep.c2, context.fraction)
        let origin = b3Sub(c, b3RotateVector(q, sweep.localCenter))

        // Advance body
        let transform = b3WorldTransform(p: b3OffsetPos(base, origin), q: q)
        let center = b3OffsetPos(base, c)
        fastBodySim.pointee.transform = transform
        fastBodySim.pointee.center = center
        fastBodySim.pointee.rotation0 = q
        fastBodySim.pointee.center0 = center
        fastBodySim.pointee.flags |= b3_hadTimeOfImpact

        // Timeloss means there is a lost gravity contribution. Other forces and torques are ignored for now.
        let fastBodyState = b3Array_Get(awakeSet.pointee.bodyStates, bodySimIndex)
        let v = fastBodyState.pointee.linearVelocity
        let timeLoss: Float = (1.0 - context.fraction) * dt
        let dv = b3MulSV(-timeLoss * fastBodySim.pointee.gravityScale, world.pointee.gravity)
        fastBodyState.pointee.linearVelocity = b3Add(v, dv)

        // The move event was written before CCD, so correct it with the impact pose
        let event = b3Array_Get(world.pointee.bodyMoveEvents, bodySimIndex)
        event.pointee.transform = fastBodySim.pointee.transform

        // Prepare AABBs for broad-phase.
        // Even though a body is fast, it may not move much. So the AABB may not need enlargement.

        var shapeId = fastBody.pointee.headShapeId
        while shapeId != B3_NULL_INDEX {
            let shape = b3Array_Get(world.pointee.shapes, shapeId)

            // Must recompute aabb at the interpolated transform
            let aabb = b3ComputeFatShapeAABB(shape.pointee, transform, speculativeScalar)
            shape.pointee.aabb = aabb

            let shapeFatAABB = world.pointee.fatAABBs.data! + Int(shapeId)
            if b3AABB_Contains(shapeFatAABB.pointee, aabb) == false {
                shapeFatAABB.pointee = b3AABB_Inflate(aabb, shape.pointee.aabbMargin)

                // Regular bodies mark the hierarchy as moved using atomic operations.
                // Bullets are handled separately at a later stage.
                if isBullet == false {
                    b3BroadPhase_MarkProxyMoved(&world.pointee.broadPhase, shape.pointee.proxyKey, shapeFatAABB.pointee)
                } else {
                    fastBodySim.pointee.flags |= b3_enlargeBulletBounds
                }
            }

            shapeId = shape.pointee.nextShapeId
        }
    } else {
        // No time of impact event

        // Advance body
        fastBodySim.pointee.rotation0 = fastBodySim.pointee.transform.q
        fastBodySim.pointee.center0 = fastBodySim.pointee.center

        // Prepare AABBs for broad-phase
        var shapeId = fastBody.pointee.headShapeId
        while shapeId != B3_NULL_INDEX {
            let shape = b3Array_Get(world.pointee.shapes, shapeId)

            // shape->aabb is still valid from above

            let shapeFatAABB = world.pointee.fatAABBs.data! + Int(shapeId)
            if b3AABB_Contains(shapeFatAABB.pointee, shape.pointee.aabb) == false {
                shapeFatAABB.pointee = b3AABB_Inflate(shape.pointee.aabb, shape.pointee.aabbMargin)

                if isBullet == false {
                    b3BroadPhase_MarkProxyMoved(&world.pointee.broadPhase, shape.pointee.proxyKey, shapeFatAABB.pointee)
                } else {
                    fastBodySim.pointee.flags |= b3_enlargeBulletBounds
                }
            }

            shapeId = shape.pointee.nextShapeId
        }
    }

    // Push sensor hits on the the task context for serial processing.
    for i in 0 ..< Int(context.sensorCount) {
        // Skip any sensor hits that occurred after a solid hit
        if context.sensorFractions[i] < context.fraction {
            b3Array_Push(&taskContext.pointee.sensorHits, context.sensorHits[i])
        }
    }

    taskContext.pointee.distanceIterations = b3MaxInt(taskContext.pointee.distanceIterations, context.distanceIterations)
    taskContext.pointee.pushBackIterations = b3MaxInt(taskContext.pointee.pushBackIterations, context.pushBackIterations)
    taskContext.pointee.rootIterations = b3MaxInt(taskContext.pointee.rootIterations, context.rootIterations)
}

// Implements b3ParallelForCallback
func b3FinalizeBodiesTask(_ startIndex: Int32, _ endIndex: Int32, _ workerIndex: Int32, _ context: UnsafeMutableRawPointer?) {
    let stepContext = context!.assumingMemoryBound(to: b3StepContext.self)
    let world = stepContext.pointee.world!
    let bodies = world.pointee.bodies.data!
    let sims = stepContext.pointee.sims!
    let states = stepContext.pointee.states!

    B3_ASSERT(endIndex <= world.pointee.bodyMoveEvents.count)

    let enableSleep = world.pointee.enableSleep
    let enableContinuous = world.pointee.enableContinuous
    let timeStep = stepContext.pointee.dt
    let invTimeStep = stepContext.pointee.inv_dt
    let worldId = world.pointee.worldId

    // The body move event array has should already have the correct size
    let moveEvents = world.pointee.bodyMoveEvents.data!

    let taskContext = world.pointee.taskContexts.data! + Int(workerIndex)
    let awakeIslandBitSet = b3Address(of: &taskContext.pointee.awakeIslandBitSet)

    let speculativeScalar = B3_SPECULATIVE_DISTANCE

    for simIndex in startIndex ..< endIndex {
        let state = states + Int(simIndex)
        let sim = sims + Int(simIndex)

        let v = state.pointee.linearVelocity
        let w = state.pointee.angularVelocity
        let localOmega = b3InvRotateVector(sim.pointee.transform.q, w)
        let localDeltaRotation = b3InvRotateVector(sim.pointee.transform.q, state.pointee.deltaRotation.v)

        if b3IsValidVec3(v) == false || b3IsValidVec3(w) == false {
            // C logs the body's name: `b3Log( "unstable: %s", name )`. Physics3D's log takes no arguments.
            b3Log("unstable")
        }

        B3_ASSERT(b3IsValidVec3(v))
        B3_ASSERT(b3IsValidVec3(w))

        sim.pointee.center = b3OffsetPos(sim.pointee.center, state.pointee.deltaPosition)
        sim.pointee.transform.q = b3NormalizeQuat(b3MulQuat(state.pointee.deltaRotation, sim.pointee.transform.q))

        // Use the velocity of the farthest point on the body to account for rotation.
        let velocityArc = b3ModifiedCross(b3Abs(localOmega), sim.pointee.maxExtent)
        let maxVelocity: Float = b3Length(v) + b3Length(velocityArc)

        // Sleep needs to observe position correction as well as true velocity.
        // q = [sin(theta/2) * v, cos(theta/2)]
        // for small angles abs(theta) ~= 2 * length(sin(theta/2) * v)
        let rotationArc = b3ModifiedCross(b3Abs(localDeltaRotation), sim.pointee.maxExtent)
        let maxDeltaPosition: Float = b3Length(state.pointee.deltaPosition) + 2.0 * b3Length(rotationArc)

        // Position correction is not as important for sleep as true velocity.
        let positionSleepFactor: Float = 0.5
        let sleepVelocity = b3MaxFloat(maxVelocity, positionSleepFactor * invTimeStep * maxDeltaPosition)

        // reset state deltas
        state.pointee.deltaPosition = b3Vec3_zero
        state.pointee.deltaRotation = b3Quat_identity

        sim.pointee.transform.p = b3OffsetPos(sim.pointee.center, b3Neg(b3RotateVector(sim.pointee.transform.q, sim.pointee.localCenter)))

        // cache miss here, however I need the shape list below
        let body = bodies + Int(sim.pointee.bodyId)
        body.pointee.bodyMoveIndex = simIndex
        body.pointee.sleepVelocity = sleepVelocity

        moveEvents[Int(simIndex)].userData = body.pointee.userData
        moveEvents[Int(simIndex)].transform = sim.pointee.transform
        moveEvents[Int(simIndex)].bodyId = b3BodyId(index1: sim.pointee.bodyId + 1, world0: worldId, generation: body.pointee.generation)
        moveEvents[Int(simIndex)].fellAsleep = false

        // reset applied force and torque
        sim.pointee.force = b3Vec3_zero
        sim.pointee.torque = b3Vec3_zero

        // If you hit this then it means you deferred mass computation but never called b3Body_ApplyMassFromShapes
        // or b3Body_SetMassData.
        B3_ASSERT((body.pointee.flags & b3_dirtyMass) == 0)

        // Clear the transient flags (fast, speed capped, had TOI). These flags are conditionally set
        // as part of the code below.
        body.pointee.flags &= ~b3_bodyTransientFlags
        sim.pointee.flags &= ~(b3_isFast | b3_bodyTransientFlags)

        // The body state flag knows about speed capping (used for debug draw).
        body.pointee.flags |= (state.pointee.flags & b3_isSpeedCapped)
        state.pointee.flags &= ~b3_bodyTransientFlags

        if enableSleep == false || (body.pointee.flags & b3_enableSleep) == 0 || sleepVelocity > body.pointee.sleepThreshold {
            // Body is not sleepy
            body.pointee.sleepTime = 0.0

            let safetyFactor = body.pointee.safetyFactor
            let maxMotion = b3MaxFloat(maxDeltaPosition, maxVelocity * timeStep)
            if body.pointee.type == b3_dynamicBody && enableContinuous && maxMotion > safetyFactor * sim.pointee.minExtent {
                // This flag is used for debug draw and contact recycling.
                sim.pointee.flags |= b3_isFast

                // Store in fast array for the continuous collision stage
                // This is deterministic because the order of TOI sweeps doesn't matter
                if (sim.pointee.flags & b3_isBullet) != 0 {
                    let bulletIndex = b3AtomicFetchAddInt(&stepContext.pointee.bulletBodyCount, 1)
                    stepContext.pointee.bulletBodies![Int(bulletIndex)] = simIndex
                } else {
                    b3SolveContinuous(world, simIndex, taskContext, timeStep)
                }
            } else {
                // Body is safe to advance
                sim.pointee.center0 = sim.pointee.center
                sim.pointee.rotation0 = sim.pointee.transform.q
            }
        } else {
            // Body is safe to advance and is falling asleep
            sim.pointee.center0 = sim.pointee.center
            sim.pointee.rotation0 = sim.pointee.transform.q
            body.pointee.sleepTime += timeStep
        }

        // Update world space inverse inertia tensor.
        let rotationMatrix = b3MakeMatrixFromQuat(sim.pointee.transform.q)
        sim.pointee.invInertiaWorld = b3MulMM(b3MulMM(rotationMatrix, sim.pointee.invInertiaLocal), b3Transpose(rotationMatrix))

        // Any single body in an island can keep it awake
        let island = b3Array_Get(world.pointee.islands, body.pointee.islandId)
        if body.pointee.sleepTime < B3_TIME_TO_SLEEP {
            // keep island awake
            let islandIndex = island.pointee.localIndex
            b3SetBit(&awakeIslandBitSet.pointee, islandIndex)
        } else if island.pointee.constraintRemoveCount > 0 {
            // Body wants to sleep but its island needs splitting first. Track the sleepiest candidate.
            // Break sleep time ties using the island id to ensure determinism. The cross worker reduction
            // breaks ties the same way.
            if body.pointee.sleepTime > taskContext.pointee.splitSleepTime
                || (body.pointee.sleepTime == taskContext.pointee.splitSleepTime && body.pointee.islandId > taskContext.pointee.splitIslandId)
            {
                // pick the sleepiest candidate
                taskContext.pointee.splitIslandId = body.pointee.islandId
                taskContext.pointee.splitSleepTime = body.pointee.sleepTime
            }
        }

        // Update shapes AABBs
        // For fast non-bullet bodies the AABB has already been updated in b3SolveContinuous
        // For fast bullet bodies the AABB will be updated at a later stage
        if (sim.pointee.flags & b3_isFast) == 0 {
            let transform = sim.pointee.transform
            var shapeId = body.pointee.headShapeId
            while shapeId != B3_NULL_INDEX {
                let shape = b3Array_Get(world.pointee.shapes, shapeId)

                let aabb = b3ComputeFatShapeAABB(shape.pointee, transform, speculativeScalar)
                shape.pointee.aabb = aabb

                let shapeFatAABB = world.pointee.fatAABBs.data! + Int(shapeId)
                if b3AABB_Contains(shapeFatAABB.pointee, aabb) == false {
                    shapeFatAABB.pointee = b3AABB_Inflate(aabb, shape.pointee.aabbMargin)

                    // Mark the hierarchy as moved using atomic operations.
                    b3BroadPhase_MarkProxyMoved(&world.pointee.broadPhase, shape.pointee.proxyKey, shapeFatAABB.pointee)
                }

                shapeId = shape.pointee.nextShapeId
            }
        }
    }
}

struct b3BlockDim {
    /// number of items per block (except last block)
    var size: Int32 = 0

    /// total number of blocks
    var count: Int32 = 0
}

// A block is a range of tasks, a start index and count as a sub-array. Each worker receives at
// most M blocks of work. The workers may receive less blocks if there is not sufficient work.
// Each block of work has a minimum number of elements (block size). This in turn may limit the
// number of blocks. If there are many elements then the block size is increased so there are
// still at most M blocks of work per worker. M is a tunable number that has two goals:
// 1. keep M small to reduce overhead
// 2. keep M large enough for other workers to be able to steal work
// The block size is a power of two to make math efficient.
@inline(__always)
func b3ComputeBlockCount(_ itemCount: Int32, _ minSize: Int32, _ maxBlockCount: Int32) -> b3BlockDim {
    var dim = b3BlockDim()
    if itemCount == 0 {
        return dim
    }

    if itemCount <= minSize * maxBlockCount {
        dim.size = minSize
    } else {
        dim.size = (itemCount + maxBlockCount - 1) / maxBlockCount
    }

    dim.count = (itemCount + dim.size - 1) / dim.size

    B3_ASSERT(dim.count >= 1)
    B3_ASSERT(dim.size * dim.count >= itemCount)

    return dim
}

// Initialize solver blocks for a contiguous range of items. Computes block size internally
// from the same parameters used by b3ComputeBlockCount. The atomic claim counter is zeroed
// so workers can CAS (0, 1) on the first stage that owns these blocks.
func b3InitBlocks(_ blocks: UnsafeMutablePointer<b3SyncBlock>?, _ dim: b3BlockDim, _ itemCount: Int32, _ blockType: UInt8, _ colorIndex: UInt8) {
    if dim.count == 0 {
        return
    }

    let blocks = blocks!

    B3_ASSERT(itemCount >= dim.count)

    // Compute the number of elements per block
    let blockSize = dim.size

    // Simulation too big
    B3_ASSERT(blockSize <= Int32(UInt16.max))

    for i in 0 ..< Int(dim.count) {
        blocks[i].block.startIndex = Int32(i) * blockSize
        blocks[i].block.count = UInt16(truncatingIfNeeded: blockSize)
        blocks[i].block.blockType = blockType
        blocks[i].block.colorIndex = colorIndex
        b3AtomicStoreInt(&blocks[i].syncIndex, 0)
    }

    // The last block may not be full
    blocks[Int(dim.count - 1)].block.count = UInt16(truncatingIfNeeded: itemCount - (dim.count - 1) * blockSize)

    B3_VALIDATE(Int32(blocks[Int(dim.count - 1)].block.count) <= blockSize)
    B3_VALIDATE((dim.count - 1) * dim.size + Int32(blocks[Int(dim.count - 1)].block.count) == itemCount)
}

@inline(__always)
func b3InitStage(
    _ stage: UnsafeMutablePointer<b3SolverStage>, _ type: b3SolverStageType, _ blocks: UnsafeMutablePointer<b3SyncBlock>?,
    _ blockCount: Int32, _ colorIndex: UInt8
) -> UnsafeMutablePointer<b3SolverStage> {
    stage.pointee.type = type
    stage.pointee.blocks = blocks
    stage.pointee.blockCount = blockCount
    stage.pointee.colorIndex = colorIndex
    b3AtomicStoreInt(&stage.pointee.completionCount, 0)
    return stage + 1
}

// Initialize one stage per color for each iteration. Used for warm start, solve, relax, and restitution.
// All iterations of a given color share the same b3SyncBlock array so the per-block syncIndex
// grows monotonically across stages within that color.
func b3InitColorStages(
    _ stage: UnsafeMutablePointer<b3SolverStage>, _ type: b3SolverStageType, _ iterations: Int32, _ activeColorCount: Int32,
    _ colorBlocks: UnsafePointer<UnsafeMutablePointer<b3SyncBlock>?>, _ colorBlockCounts: UnsafePointer<Int32>,
    _ activeColorIndices: UnsafePointer<Int32>
) -> UnsafeMutablePointer<b3SolverStage> {
    var stage = stage
    for _ in 0 ..< iterations {
        for i in 0 ..< Int(activeColorCount) {
            stage = b3InitStage(stage, type, colorBlocks[i], colorBlockCounts[i], UInt8(truncatingIfNeeded: activeColorIndices[i]))
        }
    }
    return stage
}

private func b3ExecuteBlock(
    _ stage: UnsafeMutablePointer<b3SolverStage>, _ context: UnsafeMutablePointer<b3StepContext>, _ block: b3SolverBlock,
    _ workerIndex: Int32
) {
    let stageType = stage.pointee.type
    let blockType = b3SolverBlockType(rawValue: UInt32(block.blockType))

    switch stageType {
    case b3_stagePrepareJoints:
        b3PrepareJointsTask(block, context)

    case b3_stagePrepareWideContacts:
        b3PrepareContacts_Convex(block, context)

    case b3_stagePrepareContacts:
        b3PrepareContacts_MeshWide(block, context)

    case b3_stageIntegrateVelocities:
        b3IntegrateVelocitiesTask(block, context)

    case b3_stageWarmStart:
        if blockType == b3_graphJointBlock {
            b3WarmStartJointsTask(block, context)
        } else if blockType == b3_graphWideContactBlock {
            b3WarmStartContacts_Convex(block, context)
        } else {
            b3WarmStartContacts_MeshWide(block, context)
        }

    case b3_stageSolve:
        if blockType == b3_graphJointBlock {
            let useBias = true
            b3SolveJointsTask(block, context, useBias, workerIndex)
        } else if blockType == b3_graphWideContactBlock {
            b3PushContacts_Convex(block, context)
        } else {
            b3PushContacts_MeshWide(block, context)
        }

    case b3_stageIntegratePositions:
        b3IntegratePositionsTask(block, context)

    case b3_stageRelax:
        if blockType == b3_graphJointBlock {
            let useBias = false
            b3SolveJointsTask(block, context, useBias, workerIndex)
        } else if blockType == b3_graphWideContactBlock {
            b3SolveContacts_Convex(block, context)
        } else {
            b3SolveContacts_MeshWide(block, context)
        }

    case b3_stageRestitution:
        if blockType == b3_graphWideContactBlock {
            b3ApplyRestitution_Convex(block, context)
        } else if blockType == b3_graphContactBlock {
            b3ApplyRestitution_MeshWide(block, context)
        }

    case b3_stageStoreWideImpulses:
        b3StoreImpulses_Convex(block, context, workerIndex)

    case b3_stageStoreImpulses:
        b3StoreImpulses_MeshWide(block, context, workerIndex)

    default:
        break
    }
}

// This staggers the worker start indices so they avoid touching the same solver blocks
@inline(__always)
func GetWorkerStartIndex(_ workerIndex: Int32, _ blockCount: Int32, _ workerCount: Int32) -> Int32 {
    if blockCount <= workerCount {
        return workerIndex < blockCount ? workerIndex : B3_NULL_INDEX
    }

    let blocksPerWorker = blockCount / workerCount
    let remainder = blockCount - blocksPerWorker * workerCount
    return blocksPerWorker * workerIndex + b3MinInt(remainder, workerIndex)
}

// Execute a stage, which is an array of solver blocks, each controlled with an atomic sync index.
// Each worker starts at its home index and sweeps the ring, CAS-claiming any unclaimed blocks.
private func b3ExecuteStage(
    _ stage: UnsafeMutablePointer<b3SolverStage>, _ context: UnsafeMutablePointer<b3StepContext>, _ previousSyncIndex: Int32,
    _ syncIndex: Int32, _ workerIndex: Int32
) {
    var completedCount: Int32 = 0
    let blocks = stage.pointee.blocks!
    let blockCount = stage.pointee.blockCount

    var startIndex = GetWorkerStartIndex(workerIndex, blockCount, context.pointee.workerCount)
    if startIndex == B3_NULL_INDEX {
        if workerIndex != context.pointee.orchestratorIndex {
            return
        }

        startIndex = 0
    }

    B3_ASSERT(0 <= startIndex && startIndex < blockCount)

    var blockIndex = Int(startIndex)
    for _ in 0 ..< blockCount {
        if b3AtomicCompareExchangeInt(&blocks[blockIndex].syncIndex, previousSyncIndex, syncIndex) {
            B3_ASSERT(completedCount < blockCount)

            // Pass the descriptor by value -- the wrapping b3SyncBlock holds the atomic
            // syncIndex but we only copy .block, so the struct copy never aliases the CAS target.
            b3ExecuteBlock(stage, context, blocks[blockIndex].block, workerIndex)
            completedCount += 1
        }

        blockIndex += 1
        if blockIndex >= Int(blockCount) {
            blockIndex = 0
        }
    }

    _ = b3AtomicFetchAddInt(&stage.pointee.completionCount, completedCount)
}

// Execute a stage on the orchestrator, whichever solver task claimed that role.
private func b3ExecuteMainStage(_ stage: UnsafeMutablePointer<b3SolverStage>, _ context: UnsafeMutablePointer<b3StepContext>, _ syncBits: UInt32) {
    let blockCount = stage.pointee.blockCount
    if blockCount == 0 {
        return
    }

    let workerIndex = context.pointee.orchestratorIndex

    if blockCount == 1 {
        b3ExecuteBlock(stage, context, stage.pointee.blocks![0].block, workerIndex)
    } else {
        b3AtomicStoreU32(&context.pointee.atomicSyncBits, syncBits)

        let syncIndex = Int32((syncBits >> 16) & 0xFFFF)
        B3_ASSERT(syncIndex > 0)
        let previousSyncIndex = syncIndex - 1

        b3ExecuteStage(stage, context, previousSyncIndex, syncIndex, workerIndex)

        // Spin waiting for thieves to finish. With one worker the orchestrator has claimed and
        // completed every block, so this doesn't spin.
        while b3AtomicLoadInt(stage.pointee.completionCount) != blockCount {
            b3Pause()
        }

        b3AtomicStoreInt(&stage.pointee.completionCount, 0)
    }
}

// Parallel solver task
func b3SolverTask(_ taskContext: UnsafeMutableRawPointer?) {
    let workerContext = taskContext!.assumingMemoryBound(to: b3WorkerContext.self)
    let workerIndex = workerContext.pointee.workerIndex
    let context = workerContext.pointee.context!
    let activeColorCount = context.pointee.activeColorCount
    let stages = context.pointee.stages!

    if b3AtomicCompareExchangeInt(&context.pointee.orchestratorClaimed, 0, 1) {
        context.pointee.orchestratorIndex = workerIndex

        // The orchestrator synchronizes the workers and does work itself.
        //
        // This needs to be a task for the main thread because the user's task system may execute
        // the tasks serially and this is the first task. This single task is able to fully
        // complete all work even if all other workers are blocked.

        // Stages are re-used by loops so that I don't need more stages for large substep counts.
        // The sync indices grow monotonically for the body/graph/constraint groupings because they share solver blocks.
        // The stage index and sync indices are combined in to sync bits for atomic synchronization.
        // The workers need to compute the previous sync index for a given stage so that CAS works correctly. This
        // setup makes this easy to do.

        /*
        b3_stagePrepareJoints,
        b3_stagePrepareContacts,
        b3_stageIntegrateVelocities,
        b3_stageWarmStart,
        b3_stageSolve,
        b3_stageIntegratePositions,
        b3_stageRelax,
        b3_stageStoreImpulses
        */

        var bodySyncIndex: UInt32 = 1
        var stageIndex: Int32 = 0

        // Prepare joint constraints
        var jointSyncIndex: UInt32 = 1
        var syncBits: UInt32 = (jointSyncIndex << 16) | UInt32(stageIndex)
        B3_ASSERT(stages[Int(stageIndex)].type == b3_stagePrepareJoints)
        b3ExecuteMainStage(stages + Int(stageIndex), context, syncBits)
        stageIndex += 1
        jointSyncIndex += 1

        // Prepare convex contact constraints
        var convexSyncIndex: UInt32 = 1
        syncBits = (convexSyncIndex << 16) | UInt32(stageIndex)
        B3_ASSERT(stages[Int(stageIndex)].type == b3_stagePrepareWideContacts)
        b3ExecuteMainStage(stages + Int(stageIndex), context, syncBits)
        stageIndex += 1
        convexSyncIndex += 1

        // Prepare mesh contact constraints
        var meshSyncIndex: UInt32 = 1
        syncBits = (meshSyncIndex << 16) | UInt32(stageIndex)
        B3_ASSERT(stages[Int(stageIndex)].type == b3_stagePrepareContacts)
        b3ExecuteMainStage(stages + Int(stageIndex), context, syncBits)
        stageIndex += 1
        meshSyncIndex += 1

        // Single-threaded overflow work. These constraints don't fit in the graph coloring.
        b3PrepareJoints_Overflow(context)
        b3PrepareContacts_Overflow(context)

        var graphSyncIndex: UInt32 = 1
        let subStepCount = context.pointee.subStepCount
        for _ in 0 ..< subStepCount {
            // stageIndex restarted each iteration
            // syncBits still increases monotonically because the upper bits increase each iteration
            var iterationStageIndex = stageIndex

            // Integrate velocities
            syncBits = (bodySyncIndex << 16) | UInt32(iterationStageIndex)
            B3_ASSERT(stages[Int(iterationStageIndex)].type == b3_stageIntegrateVelocities)
            b3ExecuteMainStage(stages + Int(iterationStageIndex), context, syncBits)
            iterationStageIndex += 1
            bodySyncIndex += 1

            // Warm start constraints
            b3WarmStartJoints_Overflow(context)
            b3WarmStartContacts_Overflow(context)

            for _ in 0 ..< activeColorCount {
                syncBits = (graphSyncIndex << 16) | UInt32(iterationStageIndex)
                B3_ASSERT(stages[Int(iterationStageIndex)].type == b3_stageWarmStart)
                b3ExecuteMainStage(stages + Int(iterationStageIndex), context, syncBits)
                iterationStageIndex += 1
            }
            graphSyncIndex += 1

            // Solve constraints
            var useBias = true
            for _ in 0 ..< ITERATIONS {
                // Overflow constraints have lower priority. Typically these are dynamic-vs-dynamic.
                b3SolveJoints_Overflow(context, useBias)
                b3PushContacts_Overflow(context)

                for _ in 0 ..< activeColorCount {
                    syncBits = (graphSyncIndex << 16) | UInt32(iterationStageIndex)
                    B3_ASSERT(stages[Int(iterationStageIndex)].type == b3_stageSolve)
                    b3ExecuteMainStage(stages + Int(iterationStageIndex), context, syncBits)
                    iterationStageIndex += 1
                }
                graphSyncIndex += 1
            }

            // Integrate positions
            B3_ASSERT(stages[Int(iterationStageIndex)].type == b3_stageIntegratePositions)
            syncBits = (bodySyncIndex << 16) | UInt32(iterationStageIndex)
            b3ExecuteMainStage(stages + Int(iterationStageIndex), context, syncBits)
            iterationStageIndex += 1
            bodySyncIndex += 1

            // Relax constraints
            useBias = false
            for _ in 0 ..< RELAX_ITERATIONS {
                b3SolveJoints_Overflow(context, useBias)
                b3SolveContacts_Overflow(context)

                for _ in 0 ..< activeColorCount {
                    syncBits = (graphSyncIndex << 16) | UInt32(iterationStageIndex)
                    B3_ASSERT(stages[Int(iterationStageIndex)].type == b3_stageRelax)
                    b3ExecuteMainStage(stages + Int(iterationStageIndex), context, syncBits)
                    iterationStageIndex += 1
                }
                graphSyncIndex += 1
            }
        }

        // Advance the stage according to the sub-stepping tasks just completed
        // integrate velocities / warm start / solve / integrate positions / relax
        stageIndex += 1 + activeColorCount + ITERATIONS * activeColorCount + 1 + RELAX_ITERATIONS * activeColorCount

        let restitutionIterations = context.pointee.world!.pointee.restitutionIterations
        if restitutionIterations > 0 && b3AtomicLoadInt(context.pointee.anyRestitution) != 0 {
            for _ in 0 ..< restitutionIterations {
                b3ApplyRestitution_Overflow(context)

                var iterationStageIndex = stageIndex
                for _ in 0 ..< activeColorCount {
                    syncBits = (graphSyncIndex << 16) | UInt32(iterationStageIndex)
                    B3_ASSERT(stages[Int(iterationStageIndex)].type == b3_stageRestitution)
                    b3ExecuteMainStage(stages + Int(iterationStageIndex), context, syncBits)
                    iterationStageIndex += 1
                }
                graphSyncIndex += 1
            }
        }

        stageIndex += activeColorCount

        // Store impulses
        b3StoreImpulses_Overflow(context)

        syncBits = (convexSyncIndex << 16) | UInt32(stageIndex)
        B3_ASSERT(stages[Int(stageIndex)].type == b3_stageStoreWideImpulses)
        b3ExecuteMainStage(stages + Int(stageIndex), context, syncBits)
        stageIndex += 1

        syncBits = (meshSyncIndex << 16) | UInt32(stageIndex)
        B3_ASSERT(stages[Int(stageIndex)].type == b3_stageStoreImpulses)
        b3ExecuteMainStage(stages + Int(stageIndex), context, syncBits)
        stageIndex += 1

        // Signal workers to finish
        b3AtomicStoreU32(&context.pointee.atomicSyncBits, UInt32.max)

        B3_ASSERT(stageIndex == context.pointee.stageCount)
        return
    }

    // Worker spins and waits for work. With one worker, the only solver task is the
    // orchestrator, so this never runs.
    var lastSyncBits: UInt32 = 0
    while true {
        // Spin until main thread bumps changes the sync bits. This can waste significant time overall, but it is necessary for
        // parallel simulation with graph coloring.
        var syncBits = b3AtomicLoadU32(context.pointee.atomicSyncBits)
        var spinCount = 0
        while syncBits == lastSyncBits {
            if spinCount > 5 {
                b3Yield()
                spinCount = 0
            } else {
                b3Pause()
                b3Pause()
                spinCount += 1
            }
            syncBits = b3AtomicLoadU32(context.pointee.atomicSyncBits)
        }

        if syncBits == UInt32.max {
            // sentinel hit
            break
        }

        let stageIndex = Int32(syncBits & 0xFFFF)
        B3_ASSERT(stageIndex < context.pointee.stageCount)

        let syncIndex = Int32((syncBits >> 16) & 0xFFFF)
        B3_ASSERT(syncIndex > 0)

        let previousSyncIndex = syncIndex - 1

        let stage = stages + Int(stageIndex)
        b3ExecuteStage(stage, context, previousSyncIndex, syncIndex, workerIndex)

        lastSyncBits = syncBits
    }
}

// Implements b3ParallelForCallback
private func b3BulletBodyTask(_ startIndex: Int32, _ endIndex: Int32, _ workerIndex: Int32, _ context: UnsafeMutableRawPointer?) {
    let stepContext = context!.assumingMemoryBound(to: b3StepContext.self)
    let taskContext = b3Array_Get(stepContext.pointee.world!.pointee.taskContexts, workerIndex)

    B3_ASSERT(startIndex <= endIndex)

    for i in startIndex ..< endIndex {
        let simIndex = stepContext.pointee.bulletBodies![Int(i)]
        b3SolveContinuous(stepContext.pointee.world!, simIndex, taskContext, stepContext.pointee.dt)
    }
}

/// C's `stepContext->workerContexts`, as a pointer.
@inline(__always)
private func b3WorkerContexts(_ stepContext: UnsafeMutablePointer<b3StepContext>) -> UnsafeMutablePointer<b3WorkerContext> {
    UnsafeMutableRawPointer(b3Address(of: &stepContext.pointee.workerContexts.storage)).assumingMemoryBound(to: b3WorkerContext.self)
}

// Solve with graph coloring
func b3BeginSolve(_ world: UnsafeMutablePointer<b3World>, _ stepContext: UnsafeMutablePointer<b3StepContext>) -> Bool {
    let simdShift: Int32 = world.pointee.simdWidth == 8 ? 3 : 2

    // Only count steps that advance the simulation
    world.pointee.stepIndex += 1

    let awakeSet = b3GetSolverSet(world, b3_awakeSet)
    let awakeBodyCount = awakeSet.pointee.bodySims.count
    if awakeBodyCount == 0 {
        return false
    }

    stepContext.pointee.awakeBodyCount = awakeBodyCount

    // Solve constraints using graph coloring
    do {
        // Prepare buffers for continuous collision (fast bodies)
        b3AtomicStoreInt(&stepContext.pointee.bulletBodyCount, 0)
        stepContext.pointee.bulletBodies = b3StackAlloc(&world.pointee.stack, awakeBodyCount, Int32.self, "bullet bodies")

        let graph = b3Address(of: &world.pointee.constraintGraph)
        let colors = b3ConstraintGraphColors(graph)

        stepContext.pointee.sims = awakeSet.pointee.bodySims.data
        stepContext.pointee.states = awakeSet.pointee.bodyStates.data

        // count contacts, joints, and colors
        var activeColorCount: Int32 = 0
        for i in 0 ..< Int(B3_GRAPH_COLOR_COUNT - 1) {
            let perColorContactCount = colors[i].convexContacts.count + colors[i].contacts.count
            let perColorJointCount = colors[i].jointSims.count
            let occupancyCount = perColorContactCount + perColorJointCount
            activeColorCount += occupancyCount > 0 ? 1 : 0
        }

        // prepare for move events
        b3Array_Resize(&world.pointee.bodyMoveEvents, awakeBodyCount)

        let workerCount = world.pointee.workerCount

        // Target 4 blocks per worker to allow work stealing
        let maxBlockCount: Int32 = 4 * workerCount

        // Body blocks are for parallel iteration over bodies directly (integration, update transforms)
        let minBodiesPerBlock: Int32 = 32
        let bodyDim = b3ComputeBlockCount(awakeBodyCount, minBodiesPerBlock, maxBlockCount)

        let minContactsPerBlock: Int32 = 4
        let minJointsPerBlock: Int32 = 4

        // Configure blocks for tasks parallel-for each active graph color
        // The blocks are a mix of convex contact, mesh contact, and joint blocks
        var activeColorIndices = FixedArray24<Int32>(repeating: 0)
        var colorWideContactCounts = FixedArray24<Int32>(repeating: 0)
        var colorMeshContactCounts = FixedArray24<Int32>(repeating: 0)
        var colorMeshGroupCounts = FixedArray24<Int32>(repeating: 0)
        var colorJointCounts = FixedArray24<Int32>(repeating: 0)
        var graphWideContactDims = FixedArray24(repeating: b3BlockDim())
        var graphMeshContactDims = FixedArray24(repeating: b3BlockDim())
        var graphJointDims = FixedArray24(repeating: b3BlockDim())
        var graphBlockCount: Int32 = 0

        // c is the active color index
        var wideContactCount: Int32 = 0
        var meshContactCount: Int32 = 0
        var meshGroupCount: Int32 = 0
        var jointCount: Int32 = 0
        var c = 0
        for i in 0 ..< Int(B3_GRAPH_COLOR_COUNT - 1) {
            let color = colors + i
            let colorConvexContactCount = color.pointee.convexContacts.count
            let colorMeshContactCount = color.pointee.contacts.count
            let colorJointCount = color.pointee.jointSims.count

            if colorConvexContactCount + colorMeshContactCount + colorJointCount == 0 {
                continue
            }

            activeColorIndices[c] = Int32(i)

            // Ceiling for wide constraint count
            let colorWideConstraintCount: Int32 = colorConvexContactCount > 0 ? ((colorConvexContactCount - 1) >> simdShift) + 1 : 0
            wideContactCount += colorWideConstraintCount
            colorWideContactCounts[c] = colorWideConstraintCount

            colorMeshContactCounts[c] = colorMeshContactCount
            meshContactCount += colorMeshContactCount

            let colorMeshGroupCount: Int32 = colorMeshContactCount > 0 ? ((colorMeshContactCount - 1) >> simdShift) + 1 : 0
            colorMeshGroupCounts[c] = colorMeshGroupCount
            meshGroupCount += colorMeshGroupCount

            colorJointCounts[c] = colorJointCount
            jointCount += colorJointCount

            // Solver block dimensions
            graphWideContactDims[c] = b3ComputeBlockCount(colorWideConstraintCount, minContactsPerBlock, maxBlockCount)
            graphMeshContactDims[c] = b3ComputeBlockCount(colorMeshGroupCount, minContactsPerBlock, maxBlockCount)
            graphJointDims[c] = b3ComputeBlockCount(colorJointCount, minJointsPerBlock, maxBlockCount)
            graphBlockCount += graphWideContactDims[c].count + graphMeshContactDims[c].count + graphJointDims[c].count

            c += 1
        }
        activeColorCount = Int32(c)

        // Prepare and store run as one flat parallel-for over the entire wide constraint range,
        // partitioned into uniformly sized blocks. Color info is consulted inside the task via
        // a small span array, so blocks do not need to honor color boundaries here.
        let convexPrepareDim = b3ComputeBlockCount(wideContactCount, minContactsPerBlock, maxBlockCount)
        let meshPrepareDim = b3ComputeBlockCount(meshGroupCount, minContactsPerBlock, maxBlockCount)
        let jointPrepareDim = b3ComputeBlockCount(jointCount, minJointsPerBlock, maxBlockCount)

        let wideContactByteCount = b3GetWideContactConstraintByteCount(world.pointee.simdWidth)
        let wideConstraints = b3StackAlloc(&world.pointee.stack, wideContactCount * wideContactByteCount, "wide contacts")

        let meshLaneOrder = b3StackAlloc(&world.pointee.stack, meshContactCount, Int32.self, "mesh lane order")
        let meshManifoldStarts = b3StackAlloc(&world.pointee.stack, meshGroupCount + 1, Int32.self, "mesh manifold starts")!

        // Sort mesh contacts by manifold count so that contacts with more manifolds are solved
        // together keeping the SIMD lanes fuller and less ragged.
        var meshSlotCount: Int32 = 0
        do {
            var maxManifoldCount: Int32 = 0
            for i in 0 ..< Int(activeColorCount) {
                let color = colors + Int(activeColorIndices[i])
                let specs = color.pointee.contacts.data
                let colorContactCount = colorMeshContactCounts[i]
                for j in 0 ..< Int(colorContactCount) {
                    maxManifoldCount = b3MaxInt(maxManifoldCount, Int32(specs![j].manifoldCount))
                }
            }

            let bucketStarts = b3StackAlloc(&world.pointee.stack, maxManifoldCount + 1, Int32.self, "mesh buckets")!

            var orderBase: Int32 = 0
            var groupBase: Int32 = 0
            for i in 0 ..< Int(activeColorCount) {
                let color = colors + Int(activeColorIndices[i])
                let colorContactCount = colorMeshContactCounts[i]
                if colorContactCount == 0 {
                    continue
                }

                let specs = color.pointee.contacts.data!
                let order = meshLaneOrder! + Int(orderBase)

                for k in 0 ... Int(maxManifoldCount) {
                    bucketStarts[k] = 0
                }

                for j in 0 ..< Int(colorContactCount) {
                    bucketStarts[Int(specs[j].manifoldCount)] += 1
                }

                var start: Int32 = 0
                var k = Int(maxManifoldCount)
                while k >= 0 {
                    let count = bucketStarts[k]
                    bucketStarts[k] = start
                    start += count
                    k -= 1
                }

                for j in 0 ..< Int(colorContactCount) {
                    let bucket = Int(specs[j].manifoldCount)
                    order[Int(bucketStarts[bucket])] = Int32(j)
                    bucketStarts[bucket] += 1
                }

                let colorMeshGroupCount = colorMeshGroupCounts[i]
                for g in 0 ..< colorMeshGroupCount {
                    let slotCount = Int32(specs[Int(order[Int(g << simdShift)])].manifoldCount)
                    meshManifoldStarts[Int(groupBase + g)] = meshSlotCount
                    meshSlotCount += slotCount
                }

                orderBase += colorContactCount
                groupBase += colorMeshGroupCount
            }

            B3_ASSERT(orderBase == meshContactCount)
            B3_ASSERT(groupBase == meshGroupCount)
            meshManifoldStarts[Int(meshGroupCount)] = meshSlotCount

            b3StackFree(&world.pointee.stack, bucketStarts)
        }

        let wideMeshConstraintByteCount = b3GetWideMeshConstraintByteCount(world.pointee.simdWidth)
        let wideMeshManifoldByteCount = b3GetWideMeshManifoldByteCount(world.pointee.simdWidth)
        let wideMeshConstraints = b3StackAlloc(
            &world.pointee.stack, meshGroupCount * wideMeshConstraintByteCount + meshSlotCount * wideMeshManifoldByteCount,
            "wide mesh constraints"
        )

        let overflow = colors + Int(B3_OVERFLOW_INDEX)
        let overflowCount = overflow.pointee.contacts.count
        var overflowManifoldCount: Int32 = 0
        for i in 0 ..< Int(overflowCount) {
            overflow.pointee.contacts.data![i].manifoldStart = overflowManifoldCount
            overflowManifoldCount += Int32(overflow.pointee.contacts.data![i].manifoldCount)
        }

        overflow.pointee.contactConstraints = b3StackAlloc(&world.pointee.stack, overflowCount, b3ContactConstraint.self, "overflow contacts")
        overflow.pointee.manifoldConstraints = b3StackAlloc(
            &world.pointee.stack, overflowManifoldCount, b3ManifoldConstraint.self, "overflow manifolds"
        )

        // Build the span table for the flat prepare/store parallel-for while I slice the
        // wide constraint buffer across colors. One entry per active color plus a sentinel
        // at wideContactCount.
        let widePrepareSpans = UnsafeMutableRawPointer(b3Address(of: &stepContext.pointee.widePrepareSpans.storage))
            .assumingMemoryBound(to: b3WidePrepareSpan.self)
        let meshPrepareSpans = UnsafeMutableRawPointer(b3Address(of: &stepContext.pointee.meshPrepareSpans.storage))
            .assumingMemoryBound(to: b3MeshPrepareSpan.self)
        let jointPrepareSpans = b3JointPrepareSpans(stepContext)

        // Distribute transient constraints to each graph color and prepare spans
        do {
            var wideBase: Int32 = 0
            var contactBase: Int32 = 0
            var meshGroupBase: Int32 = 0
            var jointBase: Int32 = 0
            for i in 0 ..< Int(activeColorCount) {
                let j = activeColorIndices[i]
                let color = colors + Int(j)

                let colorConvexContactCount = color.pointee.convexContacts.count
                widePrepareSpans[i].start = wideBase
                widePrepareSpans[i].count = colorConvexContactCount
                widePrepareSpans[i].contacts = color.pointee.convexContacts.data

                if colorConvexContactCount == 0 {
                    color.pointee.wideConstraints = nil
                    color.pointee.wideConstraintCount = 0
                } else {
                    color.pointee.wideConstraints = wideConstraints! + Int(wideBase * wideContactByteCount)

                    let colorContactCountW = ((colorConvexContactCount - 1) >> simdShift) + 1
                    color.pointee.wideConstraintCount = colorContactCountW
                    wideBase += colorContactCountW
                }

                let colorContactCount = color.pointee.contacts.count
                meshPrepareSpans[i].start = meshGroupBase
                meshPrepareSpans[i].count = colorContactCount
                meshPrepareSpans[i].contacts = color.pointee.contacts.data
                meshPrepareSpans[i].order = meshLaneOrder.map { $0 + Int(contactBase) }

                if colorContactCount == 0 {
                    color.pointee.wideMeshConstraints = nil
                    color.pointee.wideMeshManifoldStarts = nil
                    color.pointee.wideMeshConstraintCount = 0
                } else {
                    let colorMeshGroupCount = colorMeshGroupCounts[i]
                    color.pointee.wideMeshConstraints = wideMeshConstraints! + Int(meshGroupBase * wideMeshConstraintByteCount)
                        + Int(meshManifoldStarts[Int(meshGroupBase)] * wideMeshManifoldByteCount)
                    color.pointee.wideMeshManifoldStarts = meshManifoldStarts + Int(meshGroupBase)
                    color.pointee.wideMeshConstraintCount = colorMeshGroupCount
                    meshGroupBase += colorMeshGroupCount
                    contactBase += colorContactCount
                }

                jointPrepareSpans[i].start = jointBase
                jointPrepareSpans[i].count = color.pointee.jointSims.count
                jointPrepareSpans[i].joints = color.pointee.jointSims.data
                jointBase += color.pointee.jointSims.count
            }

            // Sentinels
            let a = Int(activeColorCount)
            widePrepareSpans[a].start = wideContactCount
            widePrepareSpans[a].count = 0
            widePrepareSpans[a].contacts = nil
            B3_ASSERT(wideBase == wideContactCount)

            meshPrepareSpans[a].start = meshGroupCount
            meshPrepareSpans[a].count = 0
            meshPrepareSpans[a].contacts = nil
            meshPrepareSpans[a].order = nil
            B3_ASSERT(contactBase == meshContactCount)
            B3_ASSERT(meshGroupBase == meshGroupCount)

            jointPrepareSpans[a].start = jointCount
            jointPrepareSpans[a].count = 0
            jointPrepareSpans[a].joints = nil
            B3_ASSERT(jointBase == jointCount)
        }

        var stageCount: Int32 = 0

        // b3_stagePrepareJoints
        stageCount += 1
        // b3_stagePrepareWideContacts
        stageCount += 1
        // b3_stagePrepareContacts
        stageCount += 1
        // b3_stageIntegrateVelocities
        stageCount += 1
        // b3_stageWarmStart
        stageCount += activeColorCount
        // b3_stageSolve
        stageCount += ITERATIONS * activeColorCount
        // b3_stageIntegratePositions
        stageCount += 1
        // b3_stageRelax
        stageCount += RELAX_ITERATIONS * activeColorCount
        // b3_stageRestitution
        stageCount += activeColorCount
        // b3_stageStoreWideImpulses
        stageCount += 1
        // b3_stageStoreImpulses
        stageCount += 1

        let stages = b3StackAlloc(&world.pointee.stack, stageCount, b3SolverStage.self, "stages")!
        let bodyBlocks = b3StackAlloc(&world.pointee.stack, bodyDim.count, b3SyncBlock.self, "body blocks")
        let convexBlocks = b3StackAlloc(&world.pointee.stack, convexPrepareDim.count, b3SyncBlock.self, "convex blocks")
        let meshBlocks = b3StackAlloc(&world.pointee.stack, meshPrepareDim.count, b3SyncBlock.self, "mesh blocks")
        let jointBlocks = b3StackAlloc(&world.pointee.stack, jointPrepareDim.count, b3SyncBlock.self, "joint blocks")
        let graphBlocks = b3StackAlloc(&world.pointee.stack, graphBlockCount, b3SyncBlock.self, "graph blocks")

        // Prepare body blocks
        b3InitBlocks(bodyBlocks, bodyDim, awakeBodyCount, UInt8(b3_bodyBlock.rawValue), UInt8.max)

        // Prepare blocks as a single flat parallel-for over the whole constraint range.
        // The task walks spans to decode flat slot indices back to per-color arrays.
        b3InitBlocks(convexBlocks, convexPrepareDim, wideContactCount, UInt8(b3_wideContactBlock.rawValue), UInt8.max)
        b3InitBlocks(meshBlocks, meshPrepareDim, meshGroupCount, UInt8(b3_contactBlock.rawValue), UInt8.max)
        b3InitBlocks(jointBlocks, jointPrepareDim, jointCount, UInt8(b3_jointBlock.rawValue), UInt8.max)

        // Prepare graph work blocks. Each color gets joint blocks followed by contact blocks.
        var graphColorBlocks = FixedArray24<UnsafeMutablePointer<b3SyncBlock>?>(repeating: nil)
        var baseGraphBlock = graphBlocks
        var graphBlockCounts = FixedArray24<Int32>(repeating: 0)
        for i in 0 ..< Int(activeColorCount) {
            graphColorBlocks[i] = baseGraphBlock

            let colorIndex = UInt8(truncatingIfNeeded: activeColorIndices[i])
            b3InitBlocks(baseGraphBlock, graphJointDims[i], colorJointCounts[i], UInt8(b3_graphJointBlock.rawValue), colorIndex)
            baseGraphBlock = baseGraphBlock.map { $0 + Int(graphJointDims[i].count) }

            b3InitBlocks(
                baseGraphBlock, graphWideContactDims[i], colorWideContactCounts[i], UInt8(b3_graphWideContactBlock.rawValue), colorIndex
            )
            baseGraphBlock = baseGraphBlock.map { $0 + Int(graphWideContactDims[i].count) }

            b3InitBlocks(baseGraphBlock, graphMeshContactDims[i], colorMeshGroupCounts[i], UInt8(b3_graphContactBlock.rawValue), colorIndex)
            baseGraphBlock = baseGraphBlock.map { $0 + Int(graphMeshContactDims[i].count) }

            graphBlockCounts[i] = graphJointDims[i].count + graphWideContactDims[i].count + graphMeshContactDims[i].count
        }

        B3_ASSERT(graphBlocks == nil || baseGraphBlock! - graphBlocks! == Int(graphBlockCount))

        var stage = stages
        stage = b3InitStage(stage, b3_stagePrepareJoints, jointBlocks, jointPrepareDim.count, UInt8.max)
        stage = b3InitStage(stage, b3_stagePrepareWideContacts, convexBlocks, convexPrepareDim.count, UInt8.max)
        stage = b3InitStage(stage, b3_stagePrepareContacts, meshBlocks, meshPrepareDim.count, UInt8.max)
        stage = b3InitStage(stage, b3_stageIntegrateVelocities, bodyBlocks, bodyDim.count, UInt8.max)
        graphColorBlocks.withUnsafeBufferPointer { colorBlocks in
            graphBlockCounts.withUnsafeBufferPointer { blockCounts in
                activeColorIndices.withUnsafeBufferPointer { colorIndices in
                    let colorBlocks = colorBlocks.baseAddress!
                    let blockCounts = blockCounts.baseAddress!
                    let colorIndices = colorIndices.baseAddress!
                    stage = b3InitColorStages(stage, b3_stageWarmStart, 1, activeColorCount, colorBlocks, blockCounts, colorIndices)
                    stage = b3InitColorStages(stage, b3_stageSolve, ITERATIONS, activeColorCount, colorBlocks, blockCounts, colorIndices)
                    stage = b3InitStage(stage, b3_stageIntegratePositions, bodyBlocks, bodyDim.count, UInt8.max)
                    stage = b3InitColorStages(stage, b3_stageRelax, RELAX_ITERATIONS, activeColorCount, colorBlocks, blockCounts, colorIndices)
                    stage = b3InitColorStages(stage, b3_stageRestitution, 1, activeColorCount, colorBlocks, blockCounts, colorIndices)
                }
            }
        }
        stage = b3InitStage(stage, b3_stageStoreWideImpulses, convexBlocks, convexPrepareDim.count, UInt8.max)
        stage = b3InitStage(stage, b3_stageStoreImpulses, meshBlocks, meshPrepareDim.count, UInt8.max)

        B3_ASSERT(Int32(stage - stages) == stageCount)

        B3_ASSERT(workerCount <= B3_MAX_WORKERS)

        stepContext.pointee.graph = graph
        stepContext.pointee.activeColorCount = activeColorCount
        stepContext.pointee.workerCount = workerCount
        stepContext.pointee.stageCount = stageCount
        stepContext.pointee.stages = stages
        stepContext.pointee.bodyBlocks = bodyBlocks
        stepContext.pointee.convexBlocks = convexBlocks
        stepContext.pointee.meshBlocks = meshBlocks
        stepContext.pointee.jointBlocks = jointBlocks
        stepContext.pointee.graphBlocks = graphBlocks
        stepContext.pointee.wideConstraints = wideConstraints
        stepContext.pointee.wideContactCount = wideContactCount
        stepContext.pointee.wideMeshConstraints = wideMeshConstraints
        stepContext.pointee.wideMeshManifoldStarts = meshManifoldStarts
        stepContext.pointee.meshLaneOrder = meshLaneOrder
        stepContext.pointee.orchestratorIndex = B3_NULL_INDEX
        b3AtomicStoreU32(&stepContext.pointee.atomicSyncBits, 0)
        b3AtomicStoreInt(&stepContext.pointee.orchestratorClaimed, 0)

        let jointIdCapacity = b3GetIdCapacity(world.pointee.jointIdPool)
        let contactIdCapacity = b3GetIdCapacity(world.pointee.contactIdPool)
        for i in 0 ..< workerCount {
            let taskContext = b3Array_Get(world.pointee.taskContexts, i)
            b3SetBitCountAndClear(&taskContext.pointee.jointStateBitSet, jointIdCapacity)
            b3SetBitCountAndClear(&taskContext.pointee.hitEventBitSet, contactIdCapacity)
            taskContext.pointee.hasHitEvents = false
        }

        // Split an awake island. This modifies:
        // - stack allocator
        // - world island array and solver set
        // - island indices on bodies, contacts, and joints
        // I'm squeezing this task in here because it may be expensive and this is a safe place to put it.
        // Note: cannot split islands in parallel with FinalizeBodies
        if world.pointee.splitIslandId != B3_NULL_INDEX {
            b3AddTask(stepContext, b3_taskIslandSplit, b3SplitIslandTask, UnsafeMutableRawPointer(world))
        }

        let workerContexts = b3WorkerContexts(stepContext)
        for i in 0 ..< Int(workerCount) {
            let workerContext = workerContexts + i
            workerContext.pointee.context = stepContext
            workerContext.pointee.workerIndex = Int32(i)

            b3AddTask(stepContext, b3_taskSolver, b3SolverTask, UnsafeMutableRawPointer(workerContext))
        }
    }

    return true
}

func b3BeginFinalize(_ world: UnsafeMutablePointer<b3World>, _ stepContext: UnsafeMutablePointer<b3StepContext>) {
    world.pointee.splitIslandId = B3_NULL_INDEX

    let awakeSet = b3GetSolverSet(world, b3_awakeSet)
    let awakeBodyCount = stepContext.pointee.awakeBodyCount
    B3_ASSERT(awakeBodyCount == awakeSet.pointee.bodySims.count)

    // Prepare the island bit set used in body finalization.
    let awakeIslandCount = awakeSet.pointee.islandSims.count
    for i in 0 ..< Int(world.pointee.workerCount) {
        let taskContext = world.pointee.taskContexts.data! + i
        b3Array_Clear(&taskContext.pointee.sensorHits)
        b3SetBitCountAndClear(&taskContext.pointee.awakeIslandBitSet, awakeIslandCount)
        taskContext.pointee.splitIslandId = B3_NULL_INDEX
        taskContext.pointee.splitSleepTime = 0.0
    }

    b3ValidateNoMoved(world.pointee.broadPhase)

    // Finalize bodies. Must happen after the constraint solver and after island splitting.
    b3StageParallelFor(world, b3_taskFinalize, b3FinalizeBodiesTask, awakeBodyCount, 8, UnsafeMutableRawPointer(stepContext))
}

func b3BeginBullets(_ world: UnsafeMutablePointer<b3World>, _ stepContext: UnsafeMutablePointer<b3StepContext>) {
    // Free in reverse order
    let overflow = b3ConstraintGraphColors(b3Address(of: &world.pointee.constraintGraph)) + Int(B3_OVERFLOW_INDEX)

    b3StackFree(&world.pointee.stack, stepContext.pointee.graphBlocks)
    b3StackFree(&world.pointee.stack, stepContext.pointee.jointBlocks)
    b3StackFree(&world.pointee.stack, stepContext.pointee.meshBlocks)
    b3StackFree(&world.pointee.stack, stepContext.pointee.convexBlocks)
    b3StackFree(&world.pointee.stack, stepContext.pointee.bodyBlocks)
    b3StackFree(&world.pointee.stack, stepContext.pointee.stages)
    b3StackFree(&world.pointee.stack, overflow.pointee.manifoldConstraints)
    b3StackFree(&world.pointee.stack, overflow.pointee.contactConstraints)
    b3StackFree(&world.pointee.stack, stepContext.pointee.wideMeshConstraints)
    b3StackFree(&world.pointee.stack, stepContext.pointee.wideMeshManifoldStarts)
    b3StackFree(&world.pointee.stack, stepContext.pointee.meshLaneOrder)
    b3StackFree(&world.pointee.stack, stepContext.pointee.wideConstraints)

    stepContext.pointee.graphBlocks = nil
    stepContext.pointee.jointBlocks = nil
    stepContext.pointee.meshBlocks = nil
    stepContext.pointee.convexBlocks = nil
    stepContext.pointee.bodyBlocks = nil
    stepContext.pointee.stages = nil
    stepContext.pointee.wideMeshConstraints = nil
    stepContext.pointee.wideMeshManifoldStarts = nil
    stepContext.pointee.meshLaneOrder = nil
    stepContext.pointee.wideConstraints = nil

    // Report joint events
    do {
        // Gather bits for all joints that have force/torque events
        let jointStateBitSet = b3Address(of: &world.pointee.taskContexts.data![0].jointStateBitSet)
        for i in 1 ..< Int(world.pointee.workerCount) {
            b3InPlaceUnion(&jointStateBitSet.pointee, world.pointee.taskContexts.data![i].jointStateBitSet)
        }

        do {
            let wordCount = jointStateBitSet.pointee.blockCount
            let bits = jointStateBitSet.pointee.bits

            let jointArray = world.pointee.joints.data
            let worldIndex0 = world.pointee.worldId

            for k in 0 ..< wordCount {
                var word = bits![Int(k)]
                while word != 0 {
                    let ctz = b3CTZ64(word)
                    let jointId = Int32(64 * k + ctz)

                    B3_ASSERT(jointId < world.pointee.joints.capacity)

                    let joint = jointArray! + Int(jointId)

                    B3_ASSERT(joint.pointee.setIndex == b3_awakeSet)

                    let event = b3JointEvent(
                        jointId: b3JointId(index1: jointId + 1, world0: worldIndex0, generation: joint.pointee.generation),
                        userData: joint.pointee.userData
                    )

                    b3Array_Push(&world.pointee.jointEvents, event)

                    // Clear the smallest set bit
                    word = word & (word - 1)
                }
            }
        }
    }

    // Report hit events
    do {
        B3_ASSERT(world.pointee.contactHitEvents.count == 0)

        // Fast path: if no worker flagged any hit-event candidates during b2StoreImpulsesTask, skip entirely.
        var anyHitEvents = false
        for i in 0 ..< Int(world.pointee.workerCount) {
            if world.pointee.taskContexts.data![i].hasHitEvents {
                anyHitEvents = true
                break
            }
        }

        if anyHitEvents {
            // Union per-worker bits into worker 0's bit set.
            let hitEventBitSet = b3Address(of: &world.pointee.taskContexts.data![0].hitEventBitSet)
            for i in 1 ..< Int(world.pointee.workerCount) {
                if world.pointee.taskContexts.data![i].hasHitEvents {
                    b3InPlaceUnion(&hitEventBitSet.pointee, world.pointee.taskContexts.data![i].hitEventBitSet)
                }
            }

            let threshold = world.pointee.hitEventThreshold
            let contactArray = world.pointee.contacts.data!
            let worldId = world.pointee.worldId

            let wordCount = hitEventBitSet.pointee.blockCount
            let bits = hitEventBitSet.pointee.bits
            for k in 0 ..< wordCount {
                var word = bits![Int(k)]
                while word != 0 {
                    let ctz = b3CTZ64(word)
                    let contactId = Int32(64 * k + ctz)

                    let contact = contactArray + Int(contactId)
                    B3_ASSERT(contact.pointee.setIndex == b3_awakeSet && contact.pointee.colorIndex != B3_NULL_INDEX)

                    let shapeA = b3Array_Get(world.pointee.shapes, contact.pointee.shapeIdA)
                    let shapeB = b3Array_Get(world.pointee.shapes, contact.pointee.shapeIdB)
                    let bodyA = b3Array_Get(world.pointee.bodies, shapeA.pointee.bodyId)
                    let bodyB = b3Array_Get(world.pointee.bodies, shapeB.pointee.bodyId)
                    let simA = b3GetBodySim(world, bodyA)
                    let simB = b3GetBodySim(world, bodyB)
                    let midCenter = b3LerpPosition(simA.pointee.center, simB.pointee.center, 0.5)

                    var event = b3ContactHitEvent()
                    event.approachSpeed = threshold

                    var found = false
                    var triangleIndex: Int32 = 0
                    let manifoldCount = contact.pointee.manifoldCount
                    for i in 0 ..< Int(manifoldCount) {
                        let manifold = contact.pointee.manifolds! + i
                        let pointCount = manifold.pointee.pointCount
                        let points = UnsafeMutableRawPointer(b3Address(of: &manifold.pointee.points.storage))
                            .assumingMemoryBound(to: b3ManifoldPoint.self)
                        for p in 0 ..< Int(pointCount) {
                            let mp = points + p
                            let approachSpeed = -mp.pointee.normalVelocity

                            // Need to check total impulse because the point may be speculative and not colliding
                            if approachSpeed > event.approachSpeed && mp.pointee.totalNormalImpulse > 0.0 {
                                event.approachSpeed = approachSpeed
                                event.point = b3OffsetPos(midCenter, b3Lerp(mp.pointee.anchorA, mp.pointee.anchorB, 0.5))
                                event.normal = manifold.pointee.normal
                                triangleIndex = mp.pointee.triangleIndex
                                found = true
                            }
                        }
                    }

                    if found == true {
                        event.shapeIdA = b3ShapeId(index1: shapeA.pointee.id + 1, world0: worldId, generation: shapeA.pointee.generation)
                        event.shapeIdB = b3ShapeId(index1: shapeB.pointee.id + 1, world0: worldId, generation: shapeB.pointee.generation)

                        event.contactId = b3ContactId(
                            index1: contact.pointee.contactId + 1, world0: worldId, padding: 0, generation: contact.pointee.generation
                        )

                        // shapeB is never a compound today (asserted in b3CreateContact), so the
                        // childIndex argument is irrelevant for it. shapeA carries the compound.
                        event.userMaterialIdA = b3GetShapeUserMaterialId(shapeA, contact.pointee.childIndex, triangleIndex)
                        event.userMaterialIdB = b3GetShapeUserMaterialId(shapeB, 0, triangleIndex)

                        b3Array_Push(&world.pointee.contactHitEvents, event)
                    }

                    // Clear the smallest set bit
                    word = word & (word - 1)
                }
            }
        }
    }

    do {
        b3DynamicTree_Refit(&world.pointee.broadPhase.trees[Int(b3_kinematicBody.rawValue)])
        b3DynamicTree_Refit(&world.pointee.broadPhase.trees[Int(b3_dynamicBody.rawValue)])

        b3ValidateBroadPhase(world.pointee.broadPhase)
    }

    let bulletBodyCount = b3AtomicLoadInt(stepContext.pointee.bulletBodyCount)
    if bulletBodyCount > 0 {
        // Fast bullet bodies
        // Note: a bullet body may be moving slow
        let minRange: Int32 = 8
        b3StageParallelFor(world, b3_taskContinuous, b3BulletBodyTask, bulletBodyCount, minRange, UnsafeMutableRawPointer(stepContext))
    }
}

func b3EndBullets(_ world: UnsafeMutablePointer<b3World>, _ stepContext: UnsafeMutablePointer<b3StepContext>) {
    let awakeSet = b3GetSolverSet(world, b3_awakeSet)

    let bulletBodyCount = b3AtomicLoadInt(stepContext.pointee.bulletBodyCount)
    if bulletBodyCount > 0 {
        // Serially enlarge broad-phase proxies for bullet shapes
        let dynamicTree = UnsafeMutableRawPointer(b3Address(of: &world.pointee.broadPhase.trees.storage))
            .assumingMemoryBound(to: b3DynamicTree.self) + Int(b3_dynamicBody.rawValue)

        // Fast array access is important here
        let bodyArray = world.pointee.bodies.data!
        let bodySimArray = awakeSet.pointee.bodySims.data!
        let shapeArray = world.pointee.shapes.data!

        // Serially enlarge broad-phase proxies for bullet shapes
        let bulletBodySimIndices = stepContext.pointee.bulletBodies!

        // This loop has non-deterministic order but it shouldn't affect the result
        for i in 0 ..< Int(bulletBodyCount) {
            let bulletBodySim = bodySimArray + Int(bulletBodySimIndices[i])
            if (bulletBodySim.pointee.flags & b3_enlargeBulletBounds) == 0 {
                continue
            }

            // Clear flag
            bulletBodySim.pointee.flags &= ~b3_enlargeBulletBounds

            let bodyId = bulletBodySim.pointee.bodyId
            B3_ASSERT(0 <= bodyId && bodyId < world.pointee.bodies.count)
            let bulletBody = bodyArray + Int(bodyId)

            var shapeId = bulletBody.pointee.headShapeId
            while shapeId != B3_NULL_INDEX {
                let shape = shapeArray + Int(shapeId)

                let proxyKey = shape.pointee.proxyKey
                let proxyId = B3_PROXY_ID(proxyKey)
                B3_VALIDATE(B3_PROXY_TYPE(proxyKey) == b3_dynamicBody)

                let treeAABB = b3DynamicTree_GetAABB(dynamicTree.pointee, proxyId)
                let shapeFatAABB = world.pointee.fatAABBs.data![Int(shapeId)]

                if b3AABB_Contains(treeAABB, shapeFatAABB) == false {
                    b3DynamicTree_EnlargeProxy(&dynamicTree.pointee, proxyId, shapeFatAABB)
                }

                shapeId = shape.pointee.nextShapeId
            }
        }
    }

    b3StackFree(&world.pointee.stack, stepContext.pointee.bulletBodies)
    stepContext.pointee.bulletBodies = nil
    b3AtomicStoreInt(&stepContext.pointee.bulletBodyCount, 0)

    // Report sensor hits. This may include bullets sensor hits.
    do {
        let workerCount = world.pointee.workerCount
        B3_ASSERT(workerCount == world.pointee.taskContexts.count)

        for i in 0 ..< Int(workerCount) {
            let taskContext = world.pointee.taskContexts.data! + i
            let hitCount = taskContext.pointee.sensorHits.count
            let hits = taskContext.pointee.sensorHits.data

            for j in 0 ..< Int(hitCount) {
                let hit = hits![j]
                let sensorShape = b3Array_Get(world.pointee.shapes, hit.sensorId)
                let visitor = b3Array_Get(world.pointee.shapes, hit.visitorId)

                let sensor = b3Array_Get(world.pointee.sensors, sensorShape.pointee.sensorIndex)
                var shapeRef = b3Visitor()
                shapeRef.shapeId = hit.visitorId
                shapeRef.generation = visitor.pointee.generation
                b3Array_Push(&sensor.pointee.hits, shapeRef)
            }
        }
    }

    // Island sleeping
    // This must be done last because putting islands to sleep invalidates the enlarged body bits.
    // todo_erin figure out how to do this in parallel with tree refit
    if world.pointee.enableSleep == true {
        // Collect split island candidate for the next time step. No need to split if sleeping is disabled.
        B3_ASSERT(world.pointee.splitIslandId == B3_NULL_INDEX)
        var splitSleepTimer: Float = 0.0
        for i in 0 ..< Int(world.pointee.workerCount) {
            let taskContext = world.pointee.taskContexts.data! + i
            if taskContext.pointee.splitIslandId != B3_NULL_INDEX && taskContext.pointee.splitSleepTime >= splitSleepTimer {
                B3_ASSERT(taskContext.pointee.splitSleepTime > 0.0)

                // Tie breaking for determinism. Largest island id wins. Needed due to work stealing.
                if taskContext.pointee.splitSleepTime == splitSleepTimer && taskContext.pointee.splitIslandId < world.pointee.splitIslandId {
                    continue
                }

                world.pointee.splitIslandId = taskContext.pointee.splitIslandId
                splitSleepTimer = taskContext.pointee.splitSleepTime
            }
        }

        let awakeIslandBitSet = b3Address(of: &world.pointee.taskContexts.data![0].awakeIslandBitSet)
        for i in 1 ..< Int(world.pointee.workerCount) {
            b3InPlaceUnion(&awakeIslandBitSet.pointee, world.pointee.taskContexts.data![i].awakeIslandBitSet)
        }

        // Need to process in reverse because this moves islands to sleeping solver sets.
        let islands = awakeSet.pointee.islandSims.data
        let count = awakeSet.pointee.islandSims.count
        var islandIndex = count - 1
        while islandIndex >= 0 {
            if b3GetBit(awakeIslandBitSet.pointee, islandIndex) == true {
                // this island is still awake
                islandIndex -= 1
                continue
            }

            let island = islands! + Int(islandIndex)
            let islandId = island.pointee.islandId

            b3TrySleepIsland(world, islandId)
            islandIndex -= 1
        }

        b3ValidateSolverSets(world)
    }
}
