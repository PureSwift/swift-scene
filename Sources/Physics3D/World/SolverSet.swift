//
//  SolverSet.swift
//  Physics3D
//
//  Box3D's solver_set.c (all of it). SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  C's `memcpy` of a sim is a copy of every byte, here
//  `b3CopySimBytes`, so padding and union bytes come along as C's do.
//

/// C's `memcpy( dst, src, sizeof( T ) )`.
@inline(__always)
private func b3CopySimBytes<T>(_ dst: UnsafeMutablePointer<T>, _ src: UnsafeMutablePointer<T>) {
    UnsafeMutableRawPointer(dst).copyMemory(from: src, byteCount: MemoryLayout<T>.stride)
}

func b3DestroySolverSet(_ world: UnsafeMutablePointer<b3World>, _ setIndex: Int32) {
    let set = b3GetSolverSet(world, setIndex)

    b3Array_Destroy(&set.pointee.bodySims)
    b3Array_Destroy(&set.pointee.bodyStates)
    b3Array_Destroy(&set.pointee.contactIndices)
    b3Array_Destroy(&set.pointee.jointSims)
    b3Array_Destroy(&set.pointee.islandSims)

    b3FreeId(&world.pointee.solverSetIdPool, setIndex)
    set.pointee = b3SolverSet()
    set.pointee.setIndex = B3_NULL_INDEX
}

/// Wake a solver set. Does not merge islands.
/// Contacts can be in several places:
/// 1. non-touching contacts in the disabled set
/// 2. non-touching contacts already in the awake set
/// 3. touching contacts in the sleeping set
/// This handles contact types 1 and 3. Type 2 doesn't need any action.
func b3WakeSolverSet(_ world: UnsafeMutablePointer<b3World>, _ setIndex: Int32) {
    B3_ASSERT(setIndex >= b3_firstSleepingSet)
    let set = b3GetSolverSet(world, setIndex)
    let awakeSet = b3GetSolverSet(world, b3_awakeSet)
    let disabledSet = b3GetSolverSet(world, b3_disabledSet)

    let bodies = world.pointee.bodies.data!

    let bodyCount = set.pointee.bodySims.count
    for i in 0 ..< Int(bodyCount) {
        let simSrc = set.pointee.bodySims.data! + i

        let body = bodies + Int(simSrc.pointee.bodyId)
        B3_ASSERT(body.pointee.setIndex == setIndex)
        body.pointee.setIndex = b3_awakeSet
        body.pointee.localIndex = awakeSet.pointee.bodySims.count

        // Reset sleep timer
        body.pointee.sleepTime = 0.0

        let simDst = b3Array_Emplace(&awakeSet.pointee.bodySims)
        b3CopySimBytes(simDst, simSrc)

        let state = b3Array_Emplace(&awakeSet.pointee.bodyStates)
        state.pointee = b3_identityBodyState
        state.pointee.flags = body.pointee.flags

        // Move non-touching contacts from disabled set to awake set.
        let encodedBodySimIndex = body.pointee.localIndex
        var contactKey = body.pointee.headContactKey
        while contactKey != B3_NULL_INDEX {
            let edgeIndex = contactKey & 1
            let contactId = contactKey >> 1

            let contact = b3Array_Get(world.pointee.contacts, contactId)
            contactKey = contact.pointee.edges[Int(edgeIndex)].nextKey

            if contact.pointee.setIndex != b3_disabledSet {
                B3_ASSERT(contact.pointee.setIndex == b3_awakeSet || contact.pointee.setIndex == setIndex)

                // If this contact is awake but not touching I need to fixup the body sim index here.
                if contact.pointee.setIndex == b3_awakeSet {
                    B3_ASSERT(contact.pointee.colorIndex == B3_NULL_INDEX)
                    if edgeIndex == 0 {
                        contact.pointee.encodedBodySimA = encodedBodySimIndex
                    } else {
                        contact.pointee.encodedBodySimB = encodedBodySimIndex
                    }
                }

                continue
            }

            let localIndex = contact.pointee.localIndex

            B3_ASSERT(0 <= localIndex && localIndex < disabledSet.pointee.contactIndices.count)
            B3_ASSERT(disabledSet.pointee.contactIndices[localIndex] == contactId)

            B3_ASSERT((contact.pointee.flags & b3_contactTouchingFlag) == 0 && contact.pointee.manifoldCount == 0)

            contact.pointee.setIndex = b3_awakeSet
            contact.pointee.localIndex = awakeSet.pointee.contactIndices.count
            b3Array_Push(&awakeSet.pointee.contactIndices, contactId)

            if edgeIndex == 0 {
                contact.pointee.encodedBodySimA = encodedBodySimIndex
            } else {
                contact.pointee.encodedBodySimB = encodedBodySimIndex
            }

            let movedLocalIndex = b3Array_RemoveSwap(&disabledSet.pointee.contactIndices, localIndex)
            if movedLocalIndex != B3_NULL_INDEX {
                // fix moved element
                let movedContactIndex = disabledSet.pointee.contactIndices[localIndex]
                let movedContact = b3Array_Get(world.pointee.contacts, movedContactIndex)
                B3_ASSERT(movedContact.pointee.localIndex == movedLocalIndex)
                movedContact.pointee.localIndex = localIndex
            }
        }
    }

    // Transfer touching contacts from sleeping set to constraint graph.
    do {
        let contactCount = set.pointee.contactIndices.count
        for i in 0 ..< contactCount {
            let contactIndex = set.pointee.contactIndices[i]
            let contact = b3Array_Get(world.pointee.contacts, contactIndex)
            B3_ASSERT(contact.pointee.flags & b3_contactTouchingFlag != 0)
            B3_ASSERT(contact.pointee.flags & b3_simTouchingFlag != 0)
            B3_ASSERT(contact.pointee.setIndex == setIndex)
            b3AddContactToGraph(world, contact)
            contact.pointee.setIndex = b3_awakeSet
        }
    }

    // transfer joints from sleeping set to awake set
    do {
        let jointCount = set.pointee.jointSims.count
        for i in 0 ..< Int(jointCount) {
            let jointSim = set.pointee.jointSims.data! + i
            let joint = b3Array_Get(world.pointee.joints, jointSim.pointee.jointId)
            B3_ASSERT(joint.pointee.setIndex == setIndex)
            b3AddJointToGraph(world, jointSim, joint)
            joint.pointee.setIndex = b3_awakeSet
        }
    }

    // transfer island from sleeping set to awake set
    // Usually a sleeping set has only one island, but it is possible
    // that joints are created between sleeping islands and they
    // are moved to the same sleeping set.
    do {
        let islandCount = set.pointee.islandSims.count
        for i in 0 ..< Int(islandCount) {
            let islandSrc = set.pointee.islandSims.data! + i
            let island = b3Array_Get(world.pointee.islands, islandSrc.pointee.islandId)
            island.pointee.setIndex = b3_awakeSet
            island.pointee.localIndex = awakeSet.pointee.islandSims.count
            let islandDst = b3Array_Emplace(&awakeSet.pointee.islandSims)
            b3CopySimBytes(islandDst, islandSrc)
        }
    }

    // destroy the sleeping set
    b3DestroySolverSet(world, setIndex)
}

func b3TrySleepIsland(_ world: UnsafeMutablePointer<b3World>, _ islandId: Int32) {
    let island = b3Array_Get(world.pointee.islands, islandId)
    B3_ASSERT(island.pointee.setIndex == b3_awakeSet)

    // Cannot put an island to sleep while it has a pending split and more than one body.
    if island.pointee.constraintRemoveCount > 0 && island.pointee.bodies.count > 1 {
        return
    }

    // island is sleeping
    // - create new sleeping solver set
    // - move island to sleeping solver set
    // - identify non-touching contacts that should move to sleeping solver set or disabled set
    // - remove old island
    // - fix island
    let sleepSetId = b3AllocId(&world.pointee.solverSetIdPool)
    if sleepSetId == b3GetSolverSetCount(world) {
        var set = b3SolverSet()
        set.setIndex = B3_NULL_INDEX
        b3Array_Push(&world.pointee.sleepingSets, set)
    }

    let sleepSet = b3GetSolverSet(world, sleepSetId)
    sleepSet.pointee = b3SolverSet()

    let awakeSet = b3GetFixedSolverSet(world, b3_awakeSet)
    let disabledSet = b3GetFixedSolverSet(world, b3_disabledSet)
    B3_ASSERT(0 <= island.pointee.localIndex && island.pointee.localIndex < awakeSet.pointee.islandSims.count)

    sleepSet.pointee.setIndex = sleepSetId
    b3Array_Reserve(&sleepSet.pointee.bodySims, island.pointee.bodies.count)
    b3Array_Reserve(&sleepSet.pointee.contactIndices, island.pointee.contacts.count)
    b3Array_Reserve(&sleepSet.pointee.jointSims, island.pointee.joints.count)

    // move awake bodies to sleeping set
    // this shuffles around bodies in the awake set
    do {
        var i: Int32 = 0
        while i < island.pointee.bodies.count {
            defer { i += 1 }
            let bodyId = island.pointee.bodies[i]
            let body = b3Array_Get(world.pointee.bodies, bodyId)
            B3_ASSERT(body.pointee.setIndex == b3_awakeSet)
            B3_ASSERT(body.pointee.islandId == islandId)
            B3_ASSERT(body.pointee.islandIndex == i)

            // Update the body move event to indicate this body fell asleep
            // It could happen the body is forced asleep before it ever moves.
            if body.pointee.bodyMoveIndex != B3_NULL_INDEX {
                // The move index can be stale on a snapshot restore.
                if body.pointee.bodyMoveIndex < world.pointee.bodyMoveEvents.count {
                    let moveEvent = world.pointee.bodyMoveEvents.data! + Int(body.pointee.bodyMoveIndex)
                    if moveEvent.pointee.bodyId.index1 - 1 == bodyId && moveEvent.pointee.bodyId.generation == body.pointee.generation {
                        moveEvent.pointee.fellAsleep = true
                    }
                }
                body.pointee.bodyMoveIndex = B3_NULL_INDEX
            }

            let awakeBodyIndex = body.pointee.localIndex
            let awakeSim = b3Array_Get(awakeSet.pointee.bodySims, awakeBodyIndex)

            // move body sim to sleep set
            let sleepBodyIndex = sleepSet.pointee.bodySims.count
            let sleepBodySim = b3Array_Emplace(&sleepSet.pointee.bodySims)
            b3CopySimBytes(sleepBodySim, awakeSim)

            let movedIndex = b3Array_RemoveSwap(&awakeSet.pointee.bodySims, awakeBodyIndex)
            if movedIndex != B3_NULL_INDEX {
                // fix local index on moved element
                let movedSim = awakeSet.pointee.bodySims.data! + Int(awakeBodyIndex)
                let movedId = movedSim.pointee.bodyId
                let movedBody = b3Array_Get(world.pointee.bodies, movedId)
                B3_ASSERT(movedBody.pointee.localIndex == movedIndex)
                movedBody.pointee.localIndex = awakeBodyIndex

                if movedBody.pointee.islandId != islandId {
                    b3RefreshBodyContactIndices(world, movedBody)
                }
            }

            // destroy state, no need to clone
            _ = b3Array_RemoveSwap(&awakeSet.pointee.bodyStates, awakeBodyIndex)

            body.pointee.setIndex = sleepSetId
            body.pointee.localIndex = sleepBodyIndex

            // Move non-touching contacts to the disabled set.
            // Non-touching contacts may exist between sleeping islands and there is no clear ownership.
            var contactKey = body.pointee.headContactKey
            while contactKey != B3_NULL_INDEX {
                let contactId = contactKey >> 1
                let edgeIndex = contactKey & 1

                let contact = b3Array_Get(world.pointee.contacts, contactId)

                B3_ASSERT(contact.pointee.setIndex == b3_awakeSet)

                contactKey = contact.pointee.edges[Int(edgeIndex)].nextKey

                if contact.pointee.colorIndex != B3_NULL_INDEX {
                    // contact is touching and will be moved separately
                    B3_ASSERT((contact.pointee.flags & b3_contactTouchingFlag) != 0)
                    continue
                }

                if edgeIndex == 0 {
                    contact.pointee.encodedBodySimA = B3_NULL_INDEX
                } else {
                    contact.pointee.encodedBodySimB = B3_NULL_INDEX
                }

                // the other body may still be awake, it still may go to sleep and then it will be responsible
                // for moving this contact to the disabled set.
                let otherEdgeIndex = edgeIndex ^ 1
                let otherBodyId = contact.pointee.edges[Int(otherEdgeIndex)].bodyId
                let otherBody = b3Array_Get(world.pointee.bodies, otherBodyId)
                if otherBody.pointee.setIndex == b3_awakeSet {
                    continue
                }

                let localIndex = contact.pointee.localIndex
                B3_ASSERT(awakeSet.pointee.contactIndices[localIndex] == contactId)

                B3_ASSERT(contact.pointee.manifoldCount == 0)
                B3_ASSERT((contact.pointee.flags & b3_contactTouchingFlag) == 0)

                // Move the non-touching contact to the disabled set.
                contact.pointee.setIndex = b3_disabledSet

                // This is mandatory for validation to work correctly
                contact.pointee.localIndex = disabledSet.pointee.contactIndices.count
                b3Array_Push(&disabledSet.pointee.contactIndices, contact.pointee.contactId)

                let movedLocalIndex = b3Array_RemoveSwap(&awakeSet.pointee.contactIndices, localIndex)
                if movedLocalIndex != B3_NULL_INDEX {
                    // fix moved element
                    let movedContactIndex = awakeSet.pointee.contactIndices[localIndex]
                    let movedContact = b3Array_Get(world.pointee.contacts, movedContactIndex)
                    B3_ASSERT(movedContact.pointee.localIndex == movedLocalIndex)
                    movedContact.pointee.localIndex = localIndex
                }
            }
        }
    }

    // move touching contacts to sleeping set
    // this shuffles contacts in the awake set
    do {
        let colors = b3ConstraintGraphColors(b3Address(of: &world.pointee.constraintGraph))
        var i: Int32 = 0
        while i < island.pointee.contacts.count {
            defer { i += 1 }
            let contactId = island.pointee.contacts[i].contactId
            let contact = b3Array_Get(world.pointee.contacts, contactId)
            B3_ASSERT(contact.pointee.setIndex == b3_awakeSet)
            B3_ASSERT(contact.pointee.islandId == islandId)
            B3_ASSERT(contact.pointee.islandIndex == i)
            let colorIndex = contact.pointee.colorIndex
            B3_ASSERT(0 <= colorIndex && colorIndex < B3_GRAPH_COLOR_COUNT)

            let color = colors + Int(colorIndex)

            // Remove bodies from graph coloring associated with this constraint
            if colorIndex != B3_OVERFLOW_INDEX {
                // might clear a bit for a static body, but this has no effect
                b3ClearBit(&color.pointee.bodySet, contact.pointee.edges[0].bodyId)
                b3ClearBit(&color.pointee.bodySet, contact.pointee.edges[1].bodyId)
            }

            let sleepContactIndex = sleepSet.pointee.contactIndices.count
            b3Array_Push(&sleepSet.pointee.contactIndices, contactId)

            let localIndex = contact.pointee.localIndex
            if (contact.pointee.flags & b3_simMeshContact) != 0 || colorIndex == B3_OVERFLOW_INDEX {
                let movedLocalIndex = b3Array_RemoveSwap(&color.pointee.contacts, localIndex)
                if movedLocalIndex != B3_NULL_INDEX {
                    // fix moved element
                    let movedContactId = color.pointee.contacts[localIndex].contactId
                    let movedContact = b3Array_Get(world.pointee.contacts, movedContactId)
                    B3_ASSERT(movedContact.pointee.localIndex == movedLocalIndex)
                    movedContact.pointee.localIndex = localIndex
                }
            } else {
                let movedLocalIndex = b3Array_RemoveSwap(&color.pointee.convexContacts, localIndex)
                if movedLocalIndex != B3_NULL_INDEX {
                    // fix moved element
                    let movedContactId = color.pointee.convexContacts[localIndex]
                    let movedContact = b3Array_Get(world.pointee.contacts, movedContactId)
                    B3_ASSERT(movedContact.pointee.localIndex == movedLocalIndex)
                    movedContact.pointee.localIndex = localIndex
                }
            }

            contact.pointee.setIndex = sleepSetId
            contact.pointee.colorIndex = B3_NULL_INDEX
            contact.pointee.localIndex = sleepContactIndex
            contact.pointee.encodedBodySimA = b3SleepBodySimIndex(contact.pointee.encodedBodySimA)
            contact.pointee.encodedBodySimB = b3SleepBodySimIndex(contact.pointee.encodedBodySimB)
        }
    }

    // move joints
    // this shuffles joints in the awake set
    do {
        let colors = b3ConstraintGraphColors(b3Address(of: &world.pointee.constraintGraph))
        var i: Int32 = 0
        while i < island.pointee.joints.count {
            defer { i += 1 }
            let jointId = island.pointee.joints[i].jointId
            let joint = b3Array_Get(world.pointee.joints, jointId)
            B3_ASSERT(joint.pointee.setIndex == b3_awakeSet)
            B3_ASSERT(joint.pointee.islandId == islandId)
            B3_ASSERT(joint.pointee.islandIndex == i)
            let colorIndex = joint.pointee.colorIndex
            let localIndex = joint.pointee.localIndex

            B3_ASSERT(0 <= colorIndex && colorIndex < B3_GRAPH_COLOR_COUNT)

            let color = colors + Int(colorIndex)

            let awakeJointSim = b3Array_Get(color.pointee.jointSims, localIndex)

            if colorIndex != B3_OVERFLOW_INDEX {
                // might clear a bit for a static body, but this has no effect
                b3ClearBit(&color.pointee.bodySet, joint.pointee.edges[0].bodyId)
                b3ClearBit(&color.pointee.bodySet, joint.pointee.edges[1].bodyId)
            }

            let sleepJointIndex = sleepSet.pointee.jointSims.count
            let sleepJointSim = b3Array_Emplace(&sleepSet.pointee.jointSims)
            b3CopySimBytes(sleepJointSim, awakeJointSim)

            let movedIndex = b3Array_RemoveSwap(&color.pointee.jointSims, localIndex)
            if movedIndex != B3_NULL_INDEX {
                // fix moved element
                let movedJointSim = color.pointee.jointSims.data! + Int(localIndex)
                let movedId = movedJointSim.pointee.jointId
                let movedJoint = b3Array_Get(world.pointee.joints, movedId)
                B3_ASSERT(movedJoint.pointee.localIndex == movedIndex)
                movedJoint.pointee.localIndex = localIndex
            }

            joint.pointee.setIndex = sleepSetId
            joint.pointee.colorIndex = B3_NULL_INDEX
            joint.pointee.localIndex = sleepJointIndex
        }
    }

    // move island struct
    do {
        B3_ASSERT(island.pointee.setIndex == b3_awakeSet)

        let islandIndex = island.pointee.localIndex
        let sleepIsland = b3Array_Emplace(&sleepSet.pointee.islandSims)
        sleepIsland.pointee.islandId = islandId

        let movedIslandIndex = b3Array_RemoveSwap(&awakeSet.pointee.islandSims, islandIndex)
        if movedIslandIndex != B3_NULL_INDEX {
            // fix index on moved element
            let movedIslandSim = awakeSet.pointee.islandSims.data! + Int(islandIndex)
            let movedIslandId = movedIslandSim.pointee.islandId
            let movedIsland = b3Array_Get(world.pointee.islands, movedIslandId)
            B3_ASSERT(movedIsland.pointee.localIndex == movedIslandIndex)
            movedIsland.pointee.localIndex = islandIndex
        }

        island.pointee.setIndex = sleepSetId
        island.pointee.localIndex = 0
    }

    if world.pointee.splitIslandId == islandId {
        world.pointee.splitIslandId = B3_NULL_INDEX
    }

    b3ValidateSolverSets(world)
}

/// This is called when joints are created between sets. I want to allow the sets
/// to continue sleeping if both are asleep. Otherwise one set is waked.
/// Islands will get merge when the set is woke.
func b3MergeSolverSets(_ world: UnsafeMutablePointer<b3World>, _ setId1: Int32, _ setId2: Int32) {
    var setId1 = setId1
    var setId2 = setId2
    B3_ASSERT(setId1 >= b3_firstSleepingSet)
    B3_ASSERT(setId2 >= b3_firstSleepingSet)
    var set1 = b3GetSolverSet(world, setId1)
    var set2 = b3GetSolverSet(world, setId2)

    // Move the fewest number of bodies
    if set1.pointee.bodySims.count < set2.pointee.bodySims.count {
        let tempSet = set1
        set1 = set2
        set2 = tempSet

        let tempId = setId1
        setId1 = setId2
        setId2 = tempId
    }

    // transfer bodies
    do {
        let bodies = world.pointee.bodies.data!
        let bodyCount = set2.pointee.bodySims.count
        for i in 0 ..< Int(bodyCount) {
            let simSrc = set2.pointee.bodySims.data! + i

            let body = bodies + Int(simSrc.pointee.bodyId)
            B3_ASSERT(body.pointee.setIndex == setId2)
            body.pointee.setIndex = setId1
            body.pointee.localIndex = set1.pointee.bodySims.count

            let simDst = b3Array_Emplace(&set1.pointee.bodySims)
            b3CopySimBytes(simDst, simSrc)
        }
    }

    // transfer contacts
    do {
        let contactCount = set2.pointee.contactIndices.count
        for i in 0 ..< contactCount {
            let contactIndex = set2.pointee.contactIndices[i]
            let contact = b3Array_Get(world.pointee.contacts, contactIndex)
            B3_ASSERT(contact.pointee.setIndex == setId2)
            contact.pointee.setIndex = setId1
            contact.pointee.localIndex = set1.pointee.contactIndices.count
            b3Array_Push(&set1.pointee.contactIndices, contactIndex)
        }
    }

    // transfer joints
    do {
        let jointCount = set2.pointee.jointSims.count
        for i in 0 ..< Int(jointCount) {
            let jointSrc = set2.pointee.jointSims.data! + i

            let joint = b3Array_Get(world.pointee.joints, jointSrc.pointee.jointId)
            B3_ASSERT(joint.pointee.setIndex == setId2)
            joint.pointee.setIndex = setId1
            joint.pointee.localIndex = set1.pointee.jointSims.count

            let jointDst = b3Array_Emplace(&set1.pointee.jointSims)
            b3CopySimBytes(jointDst, jointSrc)
        }
    }

    // transfer islands
    do {
        let islandCount = set2.pointee.islandSims.count
        for i in 0 ..< Int(islandCount) {
            let islandSrc = set2.pointee.islandSims.data! + i
            let islandId = islandSrc.pointee.islandId

            let island = b3Array_Get(world.pointee.islands, islandId)
            island.pointee.setIndex = setId1
            island.pointee.localIndex = set1.pointee.islandSims.count

            let islandDst = b3Array_Emplace(&set1.pointee.islandSims)
            b3CopySimBytes(islandDst, islandSrc)
        }
    }

    // destroy the merged set
    // Warning: need to be careful not to destroy things that got transferred, like triangle caches.
    b3DestroySolverSet(world, setId2)

    b3ValidateSolverSets(world)
}

func b3TransferBody(
    _ world: UnsafeMutablePointer<b3World>, _ targetSet: UnsafeMutablePointer<b3SolverSet>, _ sourceSet: UnsafeMutablePointer<b3SolverSet>,
    _ body: UnsafeMutablePointer<b3Body>
) {
    B3_ASSERT(body.pointee.headContactKey == B3_NULL_INDEX)

    if targetSet == sourceSet {
        return
    }

    let sourceIndex = body.pointee.localIndex
    let sourceSim = b3Array_Get(sourceSet.pointee.bodySims, sourceIndex)

    let targetIndex = targetSet.pointee.bodySims.count
    let targetSim = b3Array_Emplace(&targetSet.pointee.bodySims)
    b3CopySimBytes(targetSim, sourceSim)

    // Clear transient body flags
    body.pointee.flags &= ~b3_bodyTransientFlags
    targetSim.pointee.flags &= ~(b3_isFast | b3_bodyTransientFlags)

    // Remove body sim from solver set that owns it
    let movedIndex = b3Array_RemoveSwap(&sourceSet.pointee.bodySims, sourceIndex)
    if movedIndex != B3_NULL_INDEX {
        // Fix moved body index
        let movedSim = sourceSet.pointee.bodySims.data! + Int(sourceIndex)
        let movedId = movedSim.pointee.bodyId
        let movedBody = b3Array_Get(world.pointee.bodies, movedId)
        B3_ASSERT(movedBody.pointee.localIndex == movedIndex)
        movedBody.pointee.localIndex = sourceIndex
        b3RefreshBodyContactIndices(world, movedBody)
    }

    if sourceSet.pointee.setIndex == b3_awakeSet {
        _ = b3Array_RemoveSwap(&sourceSet.pointee.bodyStates, sourceIndex)
    } else if targetSet.pointee.setIndex == b3_awakeSet {
        let state = b3Array_Emplace(&targetSet.pointee.bodyStates)
        state.pointee = b3_identityBodyState
        state.pointee.flags = body.pointee.flags
    }

    body.pointee.setIndex = targetSet.pointee.setIndex
    body.pointee.localIndex = targetIndex
}

func b3TransferJoint(
    _ world: UnsafeMutablePointer<b3World>, _ targetSet: UnsafeMutablePointer<b3SolverSet>, _ sourceSet: UnsafeMutablePointer<b3SolverSet>,
    _ joint: UnsafeMutablePointer<b3Joint>
) {
    if targetSet == sourceSet {
        return
    }

    let localIndex = joint.pointee.localIndex
    let colorIndex = joint.pointee.colorIndex

    // Retrieve source.
    let sourceSim: UnsafeMutablePointer<b3JointSim>
    if sourceSet.pointee.setIndex == b3_awakeSet {
        B3_ASSERT(0 <= colorIndex && colorIndex < B3_GRAPH_COLOR_COUNT)
        let color = b3ConstraintGraphColors(b3Address(of: &world.pointee.constraintGraph)) + Int(colorIndex)

        sourceSim = b3Array_Get(color.pointee.jointSims, localIndex)
    } else {
        B3_ASSERT(colorIndex == B3_NULL_INDEX)
        sourceSim = b3Array_Get(sourceSet.pointee.jointSims, localIndex)
    }

    // Create target and copy. Fix joint.
    if targetSet.pointee.setIndex == b3_awakeSet {
        b3AddJointToGraph(world, sourceSim, joint)
        joint.pointee.setIndex = b3_awakeSet
    } else {
        joint.pointee.setIndex = targetSet.pointee.setIndex
        joint.pointee.localIndex = targetSet.pointee.jointSims.count
        joint.pointee.colorIndex = B3_NULL_INDEX

        let targetSim = b3Array_Emplace(&targetSet.pointee.jointSims)
        b3CopySimBytes(targetSim, sourceSim)
    }

    // Destroy source.
    if sourceSet.pointee.setIndex == b3_awakeSet {
        b3RemoveJointFromGraph(world, joint.pointee.edges[0].bodyId, joint.pointee.edges[1].bodyId, colorIndex, localIndex)
    } else {
        let movedIndex = b3Array_RemoveSwap(&sourceSet.pointee.jointSims, localIndex)
        if movedIndex != B3_NULL_INDEX {
            // fix swapped element
            let movedJointSim = sourceSet.pointee.jointSims.data! + Int(localIndex)
            let movedId = movedJointSim.pointee.jointId
            let movedJoint = b3Array_Get(world.pointee.joints, movedId)
            movedJoint.pointee.localIndex = localIndex
        }
    }
}
