//
//  PhysicsWorld+Step.swift
//  Physics3D
//
//  The step of Box3D's physics_world.c (lines 581-1594): `b3World_Step`,
//  `b3World_BeginStep`, `b3World_ContinueStep`, the narrow phase
//  (`b3CollideTask`, `b3BeginCollide`, `b3EndCollide` and their helpers),
//  the step context's preparation and the step's phases (`b3AdvanceStep`,
//  `b3StartStep`, `b3EndStep`), the task batches and the step driver.
//  SPDX-FileCopyrightText: 2026 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  One worker, no scheduler. The stages phase 3 ported (the pair search,
//  the tree rebuild, the sensors) and this file's narrow phase run their
//  parallel-fors at once, inline, as ParallelFor.swift's `b3RunParallelFor`
//  (in the same order, with the same results as Box3D's batch). The
//  solver's stages (`b3BeginSolve`, `b3BeginFinalize`, `b3BeginBullets`)
//  add their tasks to the step context's batch with parallel_for.c's
//  `b3AddTask`, as Box3D's do, and `b3AdvanceStep` returns that batch:
//  `b3World_Step` runs it through `b3RunTaskBatch`, which enqueues each
//  task through the world's enqueue function (which runs it inline) and
//  runs the last itself, and a caller of `b3World_BeginStep` and
//  `b3World_ContinueStep` runs it in between. The tree rebuild never stays
//  staged, so the deferred tree task and the join are never used; the
//  batch machinery (`b3MakeTaskBatch`, `b3LaunchTreeTask`,
//  `b3JoinTreeTask`) is ported whole all the same. As the inline stages
//  add no tasks, the step context's `taskCount` and `enqueueCount` count
//  fewer tasks than Box3D's.
//
//  Left out: timers and Tracy zones (the profile stays zero), the built-in
//  scheduler's creation and reset (the scheduler isn't ported), recording
//  (`B3_REC` and the per-step state hash and bounds in `b3EndStep`), and
//  prefetching, a hint with no effect on results (`b3PrefetchContact` does
//  nothing).
//

// MARK: Narrow phase

// Issues T0 prefetches across the cache lines of a b3Contact (216 B / 4 lines).
// Used to hide the random-access latency of contact lookups while we work on an
// earlier index.
@inline(__always)
private func b3PrefetchContact(_ contact: UnsafePointer<b3Contact>) {}

@inline(__always)
private func b3ResolveContactBodySim(
    _ world: UnsafeMutablePointer<b3World>, _ awakeSims: UnsafeMutablePointer<b3BodySim>?, _ staticSims: UnsafeMutablePointer<b3BodySim>?,
    _ encodedIndex: Int32, _ bodyId: Int32
) -> UnsafeMutablePointer<b3BodySim> {
    if encodedIndex >= 0 {
        return awakeSims! + Int(encodedIndex)
    }

    if b3IsStaticSimIndex(encodedIndex) {
        return staticSims! - Int(encodedIndex) - 2
    }

    let body = b3Array_Get(world.pointee.bodies, bodyId)
    let set = b3GetSolverSet(world, body.pointee.setIndex)
    return b3Array_Get(set.pointee.bodySims, body.pointee.localIndex)
}

// Implements b3ParallelForCallback
private func b3CollideTask(_ startIndex: Int32, _ endIndex: Int32, _ workerIndex: Int32, _ context: UnsafeMutableRawPointer?) {
    let stepContext = context!.assumingMemoryBound(to: b3StepContext.self)
    let world = stepContext.pointee.world!
    let graph = b3Address(of: &world.pointee.constraintGraph)
    let taskContext = world.pointee.taskContexts.data! + Int(workerIndex)
    let contactIndices = stepContext.pointee.awakeContactIndices!
    let contacts = world.pointee.contacts.data!
    let shapes = world.pointee.shapes.data!
    let fatAABBs = world.pointee.fatAABBs.data!
    let awakeSims = b3GetSolverSet(world, b3_awakeSet).pointee.bodySims.data
    let staticSims = b3GetSolverSet(world, b3_staticSet).pointee.bodySims.data

    B3_ASSERT(startIndex < endIndex)

    let recycleDistance = world.pointee.contactRecycleDistance
    let speculativeDistance = B3_SPECULATIVE_DISTANCE
    let recycleDistanceNonTouching = b3MinFloat(recycleDistance, speculativeDistance)

    let contactPrefetchDistance: Int32 = 4
    let prefetchEnd = endIndex - contactPrefetchDistance

    var i = startIndex
    while i < endIndex {
        defer { i += 1 }

        if i < prefetchEnd {
            b3PrefetchContact(contacts + Int(contactIndices[Int(i + contactPrefetchDistance)]))
        }

        let contactIndex = contactIndices[Int(i)]
        B3_ASSERT(contactIndex < world.pointee.contacts.count)

        let contact = contacts + Int(contactIndex)
        // B3_VALIDATE( contact->contactId == contactIndex )

        let shapeIdA = contact.pointee.shapeIdA
        let shapeIdB = contact.pointee.shapeIdB

        // Do proxies still overlap?
        let overlap = b3OverlapV(fatAABBs[Int(shapeIdA)], fatAABBs[Int(shapeIdB)])
        if overlap == false {
            // This contact will be destroyed
            contact.pointee.flags |= b3_simDisjoint
            contact.pointee.flags &= ~b3_simTouchingFlag
            b3SetBit(&taskContext.pointee.contactStateBitSet, contactIndex)
            continue
        }

        let shapeA = shapes + Int(shapeIdA)
        let shapeB = shapes + Int(shapeIdB)

        // Update contact respecting shape/body order (A,B)
        let encodedA = contact.pointee.encodedBodySimA
        let encodedB = contact.pointee.encodedBodySimB
        let bodySimA = b3ResolveContactBodySim(world, awakeSims, staticSims, encodedA, contact.pointee.edges[0].bodyId)
        let bodySimB = b3ResolveContactBodySim(world, awakeSims, staticSims, encodedB, contact.pointee.edges[1].bodyId)

        let wasTouching = (contact.pointee.flags & b3_simTouchingFlag) != 0

        let transformA = bodySimA.pointee.transform
        let transformB = bodySimB.pointee.transform

        // This is really just needed for mesh collision to prevent tunneling.
        let isFast = ((bodySimA.pointee.flags | bodySimB.pointee.flags) & b3_isFast) != 0

        let recycleTolerance = wasTouching ? recycleDistance : recycleDistanceNonTouching

        // Contact recycling optimization. Please cite this library if you use this optimization.
        // This is inspired by persistent contact manifolds used in some physics engines, such as PhysX.
        // However, this allows larger relative motion and has fewer tuning parameters (just one).
        if isFast == false && recycleDistance > 0.0 && (contact.pointee.flags & b3_relativeTransformValid) != 0
            && (contact.pointee.flags & b3_contactRecycleFlag) != 0
        {
            // The scalar part of b3InvMulQuat is just the quaternion dot product.
            // cos(relative_angle/2) = scalar(conj(q1) * q2) = dot(q1, q2)
            // A small relative angle means this value is close to 1. Need to use abs or square
            // due to double cover.
            let angleA = b3DotQuat(transformA.q, contact.pointee.cachedRotationA)
            let angleB = b3DotQuat(transformB.q, contact.pointee.cachedRotationB)
            let angularDistance = b3MinFloat(angleA * angleA, angleB * angleB)

            let xf = b3InvMulWorldTransforms(transformA, transformB)
            let xfc = contact.pointee.cachedRelativePose
            let maxExtentA = b3IsStaticSimIndex(encodedA) ? b3Vec3_zero : bodySimA.pointee.maxExtent
            let maxExtentB = b3IsStaticSimIndex(encodedB) ? b3Vec3_zero : bodySimB.pointee.maxExtent
            let maxExtent = b3Max(maxExtentA, maxExtentB)

            // Variation of Conservative Advancement
            // distance + 2 * length(modified_cross(|qr.v|, maxExtent)) < recycleTolerance.
            // 2*|qr.v| == 2*|sin(theta/2)| ~= theta for small angles.
            let distSquared = b3DistanceSquared(xf.p, xfc.p)

            if angularDistance > B3_CONTACT_RECYCLE_ANGULAR_DISTANCE && distSquared < recycleTolerance * recycleTolerance {
                let distance = distSquared.squareRoot()
                let slack = recycleTolerance - distance

                // qr = inv( inv(qA0) * qB0 ) * inv(qA) * qB
                //    = inv(qB0) * qA0 * inv(qA) * qB
                // Suppose A is static
                // qr = inv(qB0) * qA0 * inv(qA0) * qB
                //    = inv(qB0) * qB
                // qB = qB0 * qr
                // Therefore qr is associated with the local angular velocity of body B when A is static.
                let qr = b3InvMulQuat(xfc.q, xf.q)
                let arc = b3ModifiedCross(b3Abs(qr.v), maxExtent)

                let arcSq = 4.0 * b3LengthSquared(arc)
                if arcSq < slack * slack {
                    let dqA = b3MulQuat(transformA.q, b3Conjugate(contact.pointee.cachedRotationA))
                    let dqB = b3MulQuat(transformB.q, b3Conjugate(contact.pointee.cachedRotationB))
                    let matrixA = b3MakeMatrixFromQuat(dqA)
                    let matrixB = b3MakeMatrixFromQuat(dqB)

                    // Minimize round-off
                    let dc = b3SubPos(bodySimB.pointee.center, bodySimA.pointee.center)

                    let manifoldCount = contact.pointee.manifoldCount
                    for manifoldIndex in 0 ..< Int(manifoldCount) {
                        let manifold = contact.pointee.manifolds! + manifoldIndex
                        let normal = manifold.pointee.normal

                        let pointCount = manifold.pointee.pointCount
                        for pointIndex in 0 ..< Int(pointCount) {
                            // Keep anchors but update separation, same as sub-stepping. This eliminates jitter.
                            var mp = manifold.pointee.points[pointIndex]
                            let rA = b3MulMV(matrixA, mp.anchorA)
                            let rB = b3MulMV(matrixB, mp.anchorB)
                            let dp = b3Add(dc, b3Sub(rB, rA))
                            mp.separation = mp.baseSeparation + b3Dot(dp, normal)
                            mp.normalVelocity = 0.0
                            mp.persisted = true
                            manifold.pointee.points[pointIndex] = mp
                        }
                    }

                    // Diagnostics
                    taskContext.pointee.recycledContactCount += 1
                    let bucketIndex = b3MinInt(manifoldCount, B3_MAX_MANIFOLDS)
                    if bucketIndex > 0 {
                        taskContext.pointee.manifoldCounts[Int(bucketIndex - 1)] += 1
                    }

                    // Contact is recycled. This also skips updating other aspects of the contact
                    // such as material parameters.
                    continue
                }
            }
        }

        // Caching for contact recycling.
        contact.pointee.cachedRotationA = transformA.q
        contact.pointee.cachedRotationB = transformB.q
        contact.pointee.cachedRelativePose = b3InvMulWorldTransforms(transformA, transformB)
        contact.pointee.flags |= b3_relativeTransformValid

        // This updates solid contacts
        let touching = b3UpdateContact(
            world, workerIndex, contact, shapeA, bodySimA.pointee.localCenter, transformA, shapeB, bodySimB.pointee.localCenter,
            transformB, isFast, taskContext.pointee.arena
        )

        let bucketIndex = b3MinInt(contact.pointee.manifoldCount, B3_MAX_MANIFOLDS)
        if bucketIndex > 0 {
            taskContext.pointee.manifoldCounts[Int(bucketIndex - 1)] += 1
        }

        // Update the mesh contact spec
        if touching == true && wasTouching == true && (contact.pointee.flags & b3_simMeshContact) != 0 {
            B3_ASSERT(contact.pointee.colorIndex != B3_NULL_INDEX)
            B3_ASSERT(0 <= contact.pointee.colorIndex && contact.pointee.colorIndex < B3_GRAPH_COLOR_COUNT)
            let color = b3ConstraintGraphColors(graph) + Int(contact.pointee.colorIndex)
            let spec = b3Array_Get(color.pointee.contacts, contact.pointee.localIndex)
            spec.pointee.manifoldCount = UInt16(truncatingIfNeeded: contact.pointee.manifoldCount)
        }

        // State changes that affect island connectivity. Also affects contact events.
        if touching == true && wasTouching == false {
            contact.pointee.flags |= b3_simStartedTouching
            b3SetBit(&taskContext.pointee.contactStateBitSet, contactIndex)
        } else if touching == false && wasTouching == true {
            contact.pointee.flags |= b3_simStoppedTouching
            b3SetBit(&taskContext.pointee.contactStateBitSet, contactIndex)
        }

        if touching {
            let manifoldCount = contact.pointee.manifoldCount
            for manifoldIndex in 0 ..< Int(manifoldCount) {
                let manifold = contact.pointee.manifolds! + manifoldIndex
                let pointCount = manifold.pointee.pointCount
                for pointIndex in 0 ..< Int(pointCount) {
                    // Cache separation
                    manifold.pointee.points[pointIndex].baseSeparation = manifold.pointee.points[pointIndex].separation
                }
            }
        }
    }
}

private func b3AddNonTouchingContact(_ world: UnsafeMutablePointer<b3World>, _ contact: UnsafeMutablePointer<b3Contact>) {
    B3_ASSERT(contact.pointee.setIndex == b3_awakeSet)
    let set = b3GetSolverSet(world, b3_awakeSet)
    contact.pointee.colorIndex = B3_NULL_INDEX
    contact.pointee.localIndex = set.pointee.contactIndices.count
    b3Array_Push(&set.pointee.contactIndices, contact.pointee.contactId)
}

private func b3RemoveNonTouchingContact(_ world: UnsafeMutablePointer<b3World>, _ setIndex: Int32, _ localIndex: Int32) {
    let set = b3GetSolverSet(world, setIndex)
    let movedIndex = b3Array_RemoveSwap(&set.pointee.contactIndices, localIndex)
    if movedIndex != B3_NULL_INDEX {
        let movedContactIndex = set.pointee.contactIndices.data![Int(localIndex)]
        let movedContact = b3Array_Get(world.pointee.contacts, movedContactIndex)
        B3_ASSERT(movedContact.pointee.setIndex == setIndex)
        B3_ASSERT(movedContact.pointee.colorIndex == B3_NULL_INDEX)
        B3_ASSERT(movedContact.pointee.localIndex == movedIndex)
        movedContact.pointee.localIndex = localIndex
    }
}

/// C's `b3StageParallelFor( world, type, callback, itemCount, minRange, context )`, its tasks run
/// at once (see the file comment), with the step context's parallel-for storage.
private func b3RunStagedParallelFor(
    _ world: UnsafeMutablePointer<b3World>, _ type: b3TaskType, _ callback: b3ParallelForCallback, _ itemCount: Int32,
    _ minRange: Int32, _ context: UnsafeMutableRawPointer?
) {
    let stepContext = world.pointee.stepContext!
    let tasks = UnsafeMutableRawPointer(b3Address(of: &stepContext.pointee.parallelForTasks.storage))
        .assumingMemoryBound(to: b3ParallelForTask.self)
    b3RunParallelFor(
        b3Address(of: &stepContext.pointee.parallelFor), tasks, world.pointee.workerCount, callback, itemCount, minRange, context
    )
}

// Narrow-phase collision
private func b3BeginCollide(_ context: UnsafeMutablePointer<b3StepContext>) {
    let world = context.pointee.world!

    B3_ASSERT(world.pointee.workerCount > 0)

    // Gather contacts from all the graph colors into a single array for easier parallel-for
    var touchingCount: Int32 = 0

    let graphColors = b3ConstraintGraphColors(b3Address(of: &world.pointee.constraintGraph))
    for i in 0 ..< Int(B3_GRAPH_COLOR_COUNT) {
        touchingCount += graphColors[i].convexContacts.count + graphColors[i].contacts.count
    }

    let awakeSet = b3GetSolverSet(world, b3_awakeSet)
    let nonTouchingCount = awakeSet.pointee.contactIndices.count

    let contactCount = touchingCount + nonTouchingCount
    context.pointee.collideContactCount = contactCount

    if contactCount == 0 {
        return
    }

    let contactIndices = b3StackAlloc(&world.pointee.stack, contactCount, Int32.self, "contact indices")!

    var contactIndex = 0
    for i in 0 ..< Int(B3_GRAPH_COLOR_COUNT) {
        let color = graphColors + i
        var count = Int(color.pointee.convexContacts.count)
        for j in 0 ..< count {
            contactIndices[contactIndex] = color.pointee.convexContacts.data![j]
            contactIndex += 1
        }

        count = Int(color.pointee.contacts.count)
        for j in 0 ..< count {
            contactIndices[contactIndex] = color.pointee.contacts.data![j].contactId
            contactIndex += 1
        }
    }

    B3_ASSERT(contactIndex == Int(touchingCount))

    if nonTouchingCount > 0 {
        let nonTouchingIndices = awakeSet.pointee.contactIndices.data!
        (contactIndices + Int(touchingCount)).update(from: nonTouchingIndices, count: Int(nonTouchingCount))
    }

    context.pointee.awakeContactIndices = contactIndices

    // Contact bit set on ids because contact pointers are unstable as they move between touching and not touching.
    let contactIdCapacity = b3GetIdCapacity(world.pointee.contactIdPool)
    for i in 0 ..< Int(world.pointee.workerCount) {
        let taskContext = world.pointee.taskContexts.data! + i
        b3SetBitCountAndClear(&taskContext.pointee.contactStateBitSet, contactIdCapacity)
        taskContext.pointee.satCallCount = 0
        taskContext.pointee.satCacheHitCount = 0
        taskContext.pointee.recycledContactCount = 0
        taskContext.pointee.manifoldCounts = FixedArray8(repeating: 0)
    }

    // Task should take at least 40us on a 4GHz CPU (10K cycles)
    let minRange: Int32 = 20
    b3RunStagedParallelFor(world, b3_taskCollide, b3CollideTask, contactCount, minRange, UnsafeMutableRawPointer(context))
}

private func b3EndCollide(_ context: UnsafeMutablePointer<b3StepContext>) {
    let world = context.pointee.world!

    if context.pointee.collideContactCount == 0 {
        return
    }

    b3StackFree(&world.pointee.stack, context.pointee.awakeContactIndices)
    context.pointee.awakeContactIndices = nil

    // Serially update contact state
    // todo bring this zone together with island merge

    let satMultiplier: Int32 = context.pointee.dt > 0.0 ? 1 : 0

    // Bitwise OR all contact bits
    let taskContexts = world.pointee.taskContexts.data!
    let bitSet = b3Address(of: &taskContexts[0].contactStateBitSet)
    world.pointee.satCallCount = satMultiplier * taskContexts[0].satCallCount
    world.pointee.satCacheHitCount = satMultiplier * taskContexts[0].satCacheHitCount
    world.pointee.manifoldCounts = taskContexts[0].manifoldCounts

    var i = 1
    while i < Int(world.pointee.workerCount) {
        b3InPlaceUnion(&bitSet.pointee, taskContexts[i].contactStateBitSet)
        world.pointee.satCallCount += taskContexts[i].satCallCount
        world.pointee.satCacheHitCount += taskContexts[i].satCacheHitCount
        for j in 0 ..< Int(B3_MAX_MANIFOLDS) {
            world.pointee.manifoldCounts[j] += taskContexts[i].manifoldCounts[j]
        }
        i += 1
    }

    // Release per-step overflow blocks and grow the backing capacity if last
    // step's demand exceeded it. Contact processing is the only consumer of
    // these arenas and is finished by this point.
    for i in 0 ..< Int(world.pointee.workerCount) {
        b3ArenaSync(&world.pointee.taskContexts.data![i].arena)
    }

    let endEventArrayIndex = world.pointee.endEventArrayIndex

    let shapes = world.pointee.shapes.data!
    let worldId = world.pointee.worldId

    // Process contact state changes. Iterate over set bits
    var k: UInt32 = 0
    while k < bitSet.pointee.blockCount {
        var bits = bitSet.pointee.bits![Int(k)]
        while bits != 0 {
            let ctz = b3CTZ64(bits)
            let contactId = Int32(64 * k + ctz)

            let contact = b3Array_Get(world.pointee.contacts, contactId)
            B3_ASSERT(contact.pointee.setIndex == b3_awakeSet)

            let shapeA = shapes + Int(contact.pointee.shapeIdA)
            let shapeB = shapes + Int(contact.pointee.shapeIdB)
            let shapeIdA = b3ShapeId(index1: shapeA.pointee.id + 1, world0: worldId, generation: shapeA.pointee.generation)
            let shapeIdB = b3ShapeId(index1: shapeB.pointee.id + 1, world0: worldId, generation: shapeB.pointee.generation)
            let contactFullId = b3ContactId(index1: contactId + 1, world0: worldId, padding: 0, generation: contact.pointee.generation)
            let flags = contact.pointee.flags

            if (flags & b3_simDisjoint) != 0 {
                // Bounding boxes no longer overlap
                b3DestroyContact(world, contact, false)
            } else if (flags & b3_simStartedTouching) != 0 {
                B3_ASSERT(contact.pointee.islandId == B3_NULL_INDEX)

                if (flags & b3_contactEnableContactEvents) != 0 {
                    let event = b3ContactBeginTouchEvent(shapeIdA: shapeIdA, shapeIdB: shapeIdB, contactId: contactFullId)
                    b3Array_Push(&world.pointee.contactBeginEvents, event)
                }

                B3_ASSERT(contact.pointee.manifoldCount > 0)
                B3_ASSERT(contact.pointee.setIndex == b3_awakeSet)

                // Link first because this wakes colliding bodies and ensures the body sims
                // are in the correct place.
                contact.pointee.flags &= ~b3_simStartedTouching
                contact.pointee.flags |= b3_contactTouchingFlag
                b3LinkContact(world, contact)

                // Make sure these didn't change
                B3_ASSERT(contact.pointee.colorIndex == B3_NULL_INDEX)

                // Contact sim pointer may have become orphaned due to awake set growth,
                // so I just need to refresh it.

                let oldLocalIndex = contact.pointee.localIndex

                b3AddContactToGraph(world, contact)
                b3RemoveNonTouchingContact(world, b3_awakeSet, oldLocalIndex)
            } else if (flags & b3_simStoppedTouching) != 0 {
                contact.pointee.flags &= ~b3_simStoppedTouching
                contact.pointee.flags &= ~b3_contactTouchingFlag

                if (contact.pointee.flags & b3_contactEnableContactEvents) != 0 {
                    let event = b3ContactEndTouchEvent(shapeIdA: shapeIdA, shapeIdB: shapeIdB, contactId: contactFullId)
                    b3Array_Push(&world.pointee.contactEndEvents[Int(endEventArrayIndex)], event)
                }

                B3_ASSERT(contact.pointee.manifoldCount == 0)

                // Cache these here for the remove below
                let colorIndex = contact.pointee.colorIndex
                let localIndex = contact.pointee.localIndex

                b3UnlinkContact(world, contact)
                let bodyIdA = contact.pointee.edges[0].bodyId
                let bodyIdB = contact.pointee.edges[1].bodyId

                b3AddNonTouchingContact(world, contact)

                let isMeshContact = (contact.pointee.flags & b3_simMeshContact) != 0
                b3RemoveContactFromGraph(world, bodyIdA, bodyIdB, colorIndex, localIndex, isMeshContact)
            }

            // Clear the smallest set bit
            bits = bits & (bits - 1)
        }
        k += 1
    }

    b3ValidateSolverSets(world)
    b3ValidateContacts(world)
}

// MARK: Step context

/// Static in C; internal here for the tests.
func b3PrepareStepContext(_ world: UnsafeMutablePointer<b3World>, _ context: UnsafeMutablePointer<b3StepContext>) {
    let timeStep = context.pointee.dt
    context.pointee.subStepCount = b3MaxInt(1, context.pointee.subStepCount)

    if timeStep > 0.0 {
        context.pointee.inv_dt = 1.0 / timeStep
        context.pointee.h = timeStep / Float(context.pointee.subStepCount)
        context.pointee.inv_h = Float(context.pointee.subStepCount) * context.pointee.inv_dt
    } else {
        context.pointee.inv_dt = 0.0
        context.pointee.h = 0.0
        context.pointee.inv_h = 0.0
    }

    world.pointee.inv_h = context.pointee.inv_h
    world.pointee.inv_dt = context.pointee.inv_dt

    // Hertz values get reduced for large time steps
    let contactHertz = b3MinFloat(world.pointee.contactHertz, 0.125 * context.pointee.inv_h)
    context.pointee.contactSoftness = b3MakeSoft(contactHertz, world.pointee.contactDampingRatio, context.pointee.h)
    context.pointee.staticSoftness = b3MakeSoft(2.0 * contactHertz, 0.5 * world.pointee.contactDampingRatio, context.pointee.h)

    context.pointee.maxLinearVelocity = world.pointee.maxLinearSpeed
    context.pointee.enableWarmStarting = world.pointee.enableWarmStarting
}

// MARK: Task batches

/// C's `stepContext->tasks`, as a pointer to the first. (`b3ResetTaskBatch` is
/// parallel_for.c's, in ParallelFor.swift.)
@inline(__always)
private func b3StepContextTaskArray(_ context: UnsafeMutablePointer<b3StepContext>) -> UnsafeMutablePointer<b3Task> {
    UnsafeMutableRawPointer(b3Address(of: &context.pointee.tasks.storage)).assumingMemoryBound(to: b3Task.self)
}

private func b3MakeTaskBatch(_ context: UnsafeMutablePointer<b3StepContext>) -> b3TaskBatch {
    let tasks = b3StepContextTaskArray(context)
    let deferredCount: Int32 = context.pointee.batchTaskBase == 0 && tasks[0].deferred ? 1 : 0
    b3AtomicStoreInt(&context.pointee.pendingCount, context.pointee.batchTaskCount - deferredCount)

    return b3TaskBatch(
        tasks: UnsafePointer(tasks + Int(context.pointee.batchTaskBase)),
        count: context.pointee.batchTaskCount,
        joinTasks: context.pointee.joinTree ? UnsafePointer(tasks) : nil,
        joinCount: context.pointee.joinTree ? 1 : 0
    )
}

private func b3LaunchTreeTask(_ context: UnsafeMutablePointer<b3StepContext>, _ deferred: Bool) {
    B3_ASSERT(context.pointee.treeStaged && context.pointee.treeLaunched == false)
    context.pointee.batchTaskBase = 0
    context.pointee.batchTaskCount += 1
    context.pointee.treeLaunched = true

    if deferred == false {
        b3StepContextTaskArray(context)[0].deferred = false
        b3AtomicStoreInt(&context.pointee.treePending, 0)
    }
}

private func b3JoinTreeTask(_ context: UnsafeMutablePointer<b3StepContext>) {
    if context.pointee.treeStaged {
        B3_ASSERT(b3AtomicLoadInt(context.pointee.treePending) == 0)
        context.pointee.treeStaged = false
        b3ValidateNoMoved(context.pointee.world!.pointee.broadPhase)
    }
}

// MARK: Phases

private func b3EnterSensors(_ world: UnsafeMutablePointer<b3World>, _ context: UnsafeMutablePointer<b3StepContext>) {
    context.pointee.phase = b3_stepSensors
    // context->sensorTicks = b3GetTicks(), not kept: the profile stays zero.
    b3BeginSensors(world)
}

private func b3EndStep(_ world: UnsafeMutablePointer<b3World>) {
    let context = world.pointee.stepContext!
    B3_ASSERT(context.pointee.treeStaged == false)

    // world->profile.step = b3GetMilliseconds( context->stepTicks ), not kept.

    B3_ASSERT(world.pointee.stack.allocation == 0)

    // Ensure stack is large enough
    b3GrowStack(&world.pointee.stack)

    // Swap end event array buffers
    world.pointee.endEventArrayIndex = 1 - world.pointee.endEventArrayIndex
    b3Array_Clear(&world.pointee.sensorEndEvents[Int(world.pointee.endEventArrayIndex)])
    b3Array_Clear(&world.pointee.contactEndEvents[Int(world.pointee.endEventArrayIndex)])

    // The recording's state hash and bounds: recording isn't ported.

    context.pointee.phase = b3_stepIdle
    world.pointee.locked = false
}

private func b3AdvanceStep(_ world: UnsafeMutablePointer<b3World>) -> b3TaskBatch {
    let context = world.pointee.stepContext!

    while true {
        b3ResetTaskBatch(context)

        switch context.pointee.phase {
        case b3_stepBegin:
            context.pointee.phase = b3_stepCrossPairs
            context.pointee.pairsUpdated = b3BeginPairs(world)

        case b3_stepCrossPairs:
            context.pointee.phase = b3_stepSelfPairs
            if context.pointee.pairsUpdated {
                b3StageSelfPairs(world)
            }

        case b3_stepSelfPairs:
            if context.pointee.pairsUpdated {
                b3EndPairs(world)
            }

            b3PrepareStepContext(world, context)

            context.pointee.phase = b3_stepCollide
            context.pointee.solveSkipped =
                (context.pointee.dt > 0.0) == false || b3GetSolverSet(world, b3_awakeSet).pointee.bodySims.count == 0

            b3BeginCollide(context)

            if context.pointee.treeStaged && (context.pointee.batchTaskCount > 0 || context.pointee.solveSkipped) {
                b3LaunchTreeTask(context, context.pointee.solveSkipped == false)
            }

        case b3_stepCollide:
            b3EndCollide(context)

            // Integrate velocities, solve velocity constraints, and integrate positions.
            var solving = false
            if context.pointee.dt > 0.0 {
                context.pointee.phase = b3_stepSolve
                if b3BeginSolve(world, context) {
                    B3_ASSERT(context.pointee.solveSkipped == false)
                    if context.pointee.treeStaged {
                        if context.pointee.treeLaunched {
                            context.pointee.joinTree = true
                        } else {
                            b3LaunchTreeTask(context, false)
                        }
                    }
                    solving = true
                }
            }

            if solving == false {
                B3_ASSERT(context.pointee.solveSkipped)
                b3JoinTreeTask(context)
                b3EnterSensors(world, context)
            }

        case b3_stepSolve:
            b3JoinTreeTask(context)
            context.pointee.phase = b3_stepFinalize
            b3BeginFinalize(world, context)

        case b3_stepFinalize:
            context.pointee.phase = b3_stepBullets
            b3BeginBullets(world, context)

        case b3_stepBullets:
            b3EndBullets(world, context)
            b3EnterSensors(world, context)

        case b3_stepSensors:
            b3EndSensors(world)
            b3EndStep(world)
            return b3TaskBatch()

        default:
            B3_ASSERT(false)
            return b3TaskBatch()
        }

        if context.pointee.batchTaskCount > 0 {
            return b3MakeTaskBatch(context)
        }
    }
}

private func b3StartStep(
    _ world: UnsafeMutablePointer<b3World>, _ worldId: b3WorldId, _ timeStep: Float, _ subStepCount: Int32, _ signalSemaphores: Bool
) -> b3TaskBatch {
    // B3_REC( world, Step, worldId, timeStep, subStepCount ): recording isn't ported.

    // Clear debug buffers
    for i in 0 ..< Int(world.pointee.workerCount) {
        world.pointee.taskContexts.data![i].pointCount = 0
        world.pointee.taskContexts.data![i].lineCount = 0
    }

    // Prepare to capture events
    // Ensure user does not access stale data if there is an early return
    b3Array_Clear(&world.pointee.bodyMoveEvents)
    b3Array_Clear(&world.pointee.sensorBeginEvents)
    b3Array_Clear(&world.pointee.contactBeginEvents)
    b3Array_Clear(&world.pointee.contactHitEvents)
    b3Array_Clear(&world.pointee.jointEvents)

    world.pointee.profile = b3Profile()

    world.pointee.locked = true

    let context = world.pointee.stepContext!
    let batchSemaphore = context.pointee.batchSemaphore
    let treeSemaphore = context.pointee.treeSemaphore
    context.pointee = b3StepContext()
    context.pointee.batchSemaphore = batchSemaphore
    context.pointee.treeSemaphore = treeSemaphore
    context.pointee.signalSemaphores = signalSemaphores
    B3_ASSERT(signalSemaphores == false || (batchSemaphore != nil && treeSemaphore != nil))

    context.pointee.world = world
    context.pointee.dt = timeStep
    context.pointee.subStepCount = subStepCount
    context.pointee.phase = b3_stepBegin

    do {
        let c = b3Address(of: &world.pointee.maxCapacity)
        c.pointee.staticShapeCount =
            b3MaxInt(c.pointee.staticShapeCount, world.pointee.broadPhase.trees[Int(b3_staticBody.rawValue)].proxyCount)
        c.pointee.dynamicShapeCount =
            b3MaxInt(c.pointee.dynamicShapeCount, world.pointee.broadPhase.trees[Int(b3_dynamicBody.rawValue)].proxyCount)

        let staticBodyCount = b3GetSolverSet(world, b3_staticSet).pointee.bodySims.count
        c.pointee.staticBodyCount = b3MaxInt(c.pointee.staticBodyCount, staticBodyCount)

        // this includes kinematic bodies
        let totalBodyCount = b3GetIdCount(world.pointee.bodyIdPool)
        c.pointee.dynamicBodyCount = b3MaxInt(c.pointee.dynamicBodyCount, totalBodyCount - staticBodyCount)

        let totalContactCount = b3GetIdCount(world.pointee.contactIdPool)
        c.pointee.contactCount = b3MaxInt(c.pointee.contactCount, totalContactCount)
    }

    return b3AdvanceStep(world)
}

private func b3ContinueStepInternal(_ world: UnsafeMutablePointer<b3World>) -> b3TaskBatch {
    let context = world.pointee.stepContext!
    B3_ASSERT(b3AtomicLoadInt(context.pointee.pendingCount) == 0)
    B3_ASSERT(context.pointee.joinTree == false || b3AtomicLoadInt(context.pointee.treePending) == 0)
    return b3AdvanceStep(world)
}

// MARK: Step driver

/// Laid out as C's; internal for the layout test.
struct b3StepDriver {
    var world: UnsafeMutablePointer<b3World>
    var treeTask: UnsafeMutableRawPointer?
    var enqueueCount: Int32
    var useFinish: Bool
}

private func b3RunTaskBatch(_ driver: inout b3StepDriver, _ batch: b3TaskBatch) {
    let world = driver.world
    let userContext = world.pointee.userTaskContext

    var handles = FixedArray34<UnsafeMutableRawPointer?>(repeating: nil)
    var waitBatch = false
    let lastIndex = Int(batch.count) - 1
    B3_ASSERT(0 <= lastIndex && lastIndex < Int(B3_STEP_TASK_CAPACITY))

    let tasks = batch.tasks!
    for i in 0 ..< lastIndex {
        let task = tasks + i
        var handle: UnsafeMutableRawPointer? = nil
        if driver.enqueueCount < B3_MAX_TASKS {
            handle = world.pointee.enqueueTaskFcn!(task.pointee.fcn, task.pointee.context, userContext, task.pointee.type)
            driver.enqueueCount += 1
        } else {
            task.pointee.fcn!(task.pointee.context)
        }

        if task.pointee.deferred {
            B3_ASSERT(driver.treeTask == nil)
            driver.treeTask = handle
            handles[i] = nil
        } else {
            handles[i] = handle
            waitBatch = true
        }
    }

    let lastTask = tasks + lastIndex
    waitBatch = waitBatch || lastTask.pointee.deferred == false
    lastTask.pointee.fcn!(lastTask.pointee.context)

    if driver.useFinish {
        for i in 0 ..< lastIndex {
            if let handle = handles[i] {
                world.pointee.finishTaskFcn!(handle, userContext)
            }
        }
    } else if waitBatch {
        b3WaitSemaphore(world.pointee.stepContext!.pointee.batchSemaphore)
    }

    if batch.joinCount > 0 {
        if driver.useFinish {
            if let treeTask = driver.treeTask {
                world.pointee.finishTaskFcn!(treeTask, userContext)
            }
        } else {
            b3WaitSemaphore(world.pointee.stepContext!.pointee.treeSemaphore)
        }

        driver.treeTask = nil
    }
}

// MARK: Step

/// Simulate a world for one time step. This performs collision detection, integration, and constraint solution.
/// @param worldId The world to simulate
/// @param timeStep The amount of time to simulate, this should be a fixed number. Usually 1/60.
/// @param subStepCount The number of sub-steps, increasing the sub-step count can increase accuracy. Usually 4.
public func b3World_Step(_ worldId: b3WorldId, _ timeStep: Float, _ subStepCount: Int32) {
    guard B3_CHECK_INPUT(b3IsValidFloat(timeStep)) else { return }

    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return
    }

    // The built-in scheduler (world->useScheduler) isn't ported: the world never uses it.

    var driver = b3StepDriver(
        world: world,
        treeTask: nil,
        enqueueCount: 0,
        useFinish: world.pointee.finishTaskFcn != nil
    )

    var batch = b3StartStep(world, worldId, timeStep, subStepCount, driver.useFinish == false)
    while batch.count > 0 {
        switch world.pointee.stepContext!.pointee.phase {
        case b3_stepCrossPairs, b3_stepSelfPairs, b3_stepCollide, b3_stepSolve, b3_stepFinalize, b3_stepBullets, b3_stepSensors:
            b3RunTaskBatch(&driver, batch)

        default:
            B3_ASSERT(false)
        }

        batch = b3ContinueStepInternal(world)
    }

    B3_ASSERT(driver.treeTask == nil)
    world.pointee.stepContext!.pointee.enqueueCount = driver.enqueueCount
}

/// The pull model for tasking. Instead of getting task callbacks from b3World_Step you can call
/// b3World_BeginStep and then b3World_ContinueStep until the returned batch is empty.
public func b3World_BeginStep(_ worldId: b3WorldId, _ timeStep: Float, _ subStepCount: Int32) -> b3TaskBatch {
    guard B3_CHECK_INPUT(b3IsValidFloat(timeStep)) else { return b3TaskBatch() }

    let world = b3GetWorldFromId(worldId)
    B3_ASSERT(world.pointee.locked == false)
    if world.pointee.locked {
        return b3TaskBatch()
    }

    return b3StartStep(world, worldId, timeStep, subStepCount, false)
}

/// Continue a step begun with b3World_BeginStep. Run the returned batch's tasks (and join its
/// join tasks) before calling this again. The step is complete when the returned batch is empty.
public func b3World_ContinueStep(_ worldId: b3WorldId) -> b3TaskBatch {
    let world = b3GetWorldFromId(worldId)
    let context = world.pointee.stepContext!
    B3_ASSERT(world.pointee.locked && context.pointee.phase != b3_stepIdle)
    if context.pointee.phase == b3_stepIdle {
        return b3TaskBatch()
    }

    return b3ContinueStepInternal(world)
}
