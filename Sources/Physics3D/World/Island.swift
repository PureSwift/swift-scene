//
//  Island.swift
//  Physics3D
//
//  Box3D's island.c (all of it). SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//

func b3CreateIsland(_ world: UnsafeMutablePointer<b3World>, _ setIndex: Int32) -> UnsafeMutablePointer<b3Island> {
    B3_ASSERT(setIndex == b3_awakeSet || setIndex >= b3_firstSleepingSet)

    let islandId = b3AllocId(&world.pointee.islandIdPool)

    if islandId == world.pointee.islands.count {
        let emptyIsland = b3Island()
        b3Array_Push(&world.pointee.islands, emptyIsland)
    } else {
        B3_ASSERT(world.pointee.islands[islandId].setIndex == B3_NULL_INDEX)
    }

    let set = b3GetSolverSet(world, setIndex)

    let island = b3Array_Get(world.pointee.islands, islandId)
    island.pointee.setIndex = setIndex
    island.pointee.localIndex = set.pointee.islandSims.count
    island.pointee.islandId = islandId
    b3Array_Create(&island.pointee.bodies)
    b3Array_Create(&island.pointee.contacts)
    b3Array_Create(&island.pointee.joints)
    island.pointee.constraintRemoveCount = 0

    let islandSim = b3Array_Emplace(&set.pointee.islandSims)
    islandSim.pointee.islandId = islandId

    return island
}

func b3DestroyIsland(_ world: UnsafeMutablePointer<b3World>, _ islandId: Int32) {
    if world.pointee.splitIslandId == islandId {
        world.pointee.splitIslandId = B3_NULL_INDEX
    }

    // assume island is empty
    let island = b3Array_Get(world.pointee.islands, islandId)
    let set = b3GetSolverSet(world, island.pointee.setIndex)
    do {
        let localIndex = island.pointee.localIndex
        let lastIndex = set.pointee.islandSims.count - 1
        B3_ASSERT(0 <= localIndex && localIndex <= lastIndex)
        let moveIslandId = set.pointee.islandSims[lastIndex].islandId
        set.pointee.islandSims[localIndex] = set.pointee.islandSims[lastIndex]
        world.pointee.islands[moveIslandId].localIndex = localIndex
        set.pointee.islandSims.count -= 1
    }

    // Free island and id (preserve island generation)
    b3Array_Destroy(&island.pointee.bodies)
    b3Array_Destroy(&island.pointee.contacts)
    b3Array_Destroy(&island.pointee.joints)
    island.pointee.constraintRemoveCount = 0
    island.pointee.localIndex = B3_NULL_INDEX
    island.pointee.islandId = B3_NULL_INDEX
    island.pointee.setIndex = B3_NULL_INDEX

    b3FreeId(&world.pointee.islandIdPool, islandId)
}

private func b3MergeIslands(_ world: UnsafeMutablePointer<b3World>, _ islandIdA: Int32, _ islandIdB: Int32) -> Int32 {
    if islandIdA == islandIdB {
        return islandIdA
    }

    if islandIdA == B3_NULL_INDEX {
        B3_ASSERT(islandIdB != B3_NULL_INDEX)
        return islandIdB
    }

    if islandIdB == B3_NULL_INDEX {
        B3_ASSERT(islandIdA != B3_NULL_INDEX)
        return islandIdA
    }

    let smallIsland: UnsafeMutablePointer<b3Island>
    let bigIsland: UnsafeMutablePointer<b3Island>
    do {
        let islandA = b3Array_Get(world.pointee.islands, islandIdA)
        let islandB = b3Array_Get(world.pointee.islands, islandIdB)

        // Keep the biggest island to reduce cache misses
        if islandA.pointee.bodies.count >= islandB.pointee.bodies.count {
            bigIsland = islandA
            smallIsland = islandB
        } else {
            bigIsland = islandB
            smallIsland = islandA
        }
    }

    let bigIslandId = bigIsland.pointee.islandId
    b3Array_Reserve(&bigIsland.pointee.bodies, bigIsland.pointee.bodies.count + smallIsland.pointee.bodies.count)

    // Move bodies from smaller island to larger island
    var i: Int32 = 0
    while i < smallIsland.pointee.bodies.count {
        let bodyId = smallIsland.pointee.bodies[i]
        let body = b3Array_Get(world.pointee.bodies, bodyId)
        B3_VALIDATE(body.pointee.islandId == smallIsland.pointee.islandId)
        body.pointee.islandId = bigIslandId
        body.pointee.islandIndex = bigIsland.pointee.bodies.count
        b3Array_Push(&bigIsland.pointee.bodies, bodyId)
        i += 1
    }

    // Migrate contacts from smaller island to larger island
    if smallIsland.pointee.contacts.count > 0 {
        b3Array_Reserve(&bigIsland.pointee.contacts, bigIsland.pointee.contacts.count + smallIsland.pointee.contacts.count)

        var i: Int32 = 0
        while i < smallIsland.pointee.contacts.count {
            let link = smallIsland.pointee.contacts.data! + Int(i)
            let contact = b3Array_Get(world.pointee.contacts, link.pointee.contactId)
            contact.pointee.islandId = bigIslandId
            contact.pointee.islandIndex = bigIsland.pointee.contacts.count
            b3Array_Push(&bigIsland.pointee.contacts, link.pointee)
            i += 1
        }
    }

    // Migrate joints from smaller island to larger island
    if smallIsland.pointee.joints.count > 0 {
        b3Array_Reserve(&bigIsland.pointee.joints, bigIsland.pointee.joints.count + smallIsland.pointee.joints.count)

        var i: Int32 = 0
        while i < smallIsland.pointee.joints.count {
            let link = smallIsland.pointee.joints.data! + Int(i)
            let joint = b3Array_Get(world.pointee.joints, link.pointee.jointId)
            joint.pointee.islandId = bigIslandId
            joint.pointee.islandIndex = bigIsland.pointee.joints.count
            b3Array_Push(&bigIsland.pointee.joints, link.pointee)
            i += 1
        }
    }

    // Track removed constraints
    bigIsland.pointee.constraintRemoveCount += smallIsland.pointee.constraintRemoveCount

    b3DestroyIsland(world, smallIsland.pointee.islandId)

    b3ValidateIsland(world, bigIslandId)

    return bigIslandId
}

private func b3AddContactToIsland(_ world: UnsafeMutablePointer<b3World>, _ islandId: Int32, _ contact: UnsafeMutablePointer<b3Contact>) {
    B3_ASSERT(contact.pointee.islandId == B3_NULL_INDEX)
    B3_ASSERT(contact.pointee.islandIndex == B3_NULL_INDEX)

    let island = b3Array_Get(world.pointee.islands, islandId)

    contact.pointee.islandId = islandId
    contact.pointee.islandIndex = island.pointee.contacts.count

    var link = b3ContactLink()
    link.contactId = contact.pointee.contactId
    link.bodyIdA = contact.pointee.edges[0].bodyId
    link.bodyIdB = contact.pointee.edges[1].bodyId
    b3Array_Push(&island.pointee.contacts, link)

    b3ValidateIsland(world, islandId)
}

/// Link contacts into the island graph when it starts having contact points
func b3LinkContact(_ world: UnsafeMutablePointer<b3World>, _ contact: UnsafeMutablePointer<b3Contact>) {
    B3_ASSERT((contact.pointee.flags & b3_contactTouchingFlag) != 0)

    let bodyIdA = contact.pointee.edges[0].bodyId
    let bodyIdB = contact.pointee.edges[1].bodyId

    let bodyA = b3Array_Get(world.pointee.bodies, bodyIdA)
    let bodyB = b3Array_Get(world.pointee.bodies, bodyIdB)

    B3_ASSERT(bodyA.pointee.setIndex != b3_disabledSet && bodyB.pointee.setIndex != b3_disabledSet)
    B3_ASSERT(bodyA.pointee.setIndex != b3_staticSet || bodyB.pointee.setIndex != b3_staticSet)

    // Wake bodyB if bodyA is awake and bodyB is sleeping
    if bodyA.pointee.setIndex == b3_awakeSet && bodyB.pointee.setIndex >= b3_firstSleepingSet {
        b3WakeSolverSet(world, bodyB.pointee.setIndex)
    }

    // Wake bodyA if bodyB is awake and bodyA is sleeping
    if bodyB.pointee.setIndex == b3_awakeSet && bodyA.pointee.setIndex >= b3_firstSleepingSet {
        b3WakeSolverSet(world, bodyA.pointee.setIndex)
    }

    let islandIdA = bodyA.pointee.islandId
    let islandIdB = bodyB.pointee.islandId

    // Static bodies have null island indices.
    B3_ASSERT(bodyA.pointee.setIndex != b3_staticSet || islandIdA == B3_NULL_INDEX)
    B3_ASSERT(bodyB.pointee.setIndex != b3_staticSet || islandIdB == B3_NULL_INDEX)
    B3_ASSERT(islandIdA != B3_NULL_INDEX || islandIdB != B3_NULL_INDEX)

    // Merge islands. This will destroy one of the islands.
    let finalIslandId = b3MergeIslands(world, islandIdA, islandIdB)

    // Add contact to the island that survived
    b3AddContactToIsland(world, finalIslandId, contact)
}

/// Unlink contact from the island graph when it stops having contact points
/// This is called when a contact no longer has contact points or when a contact is destroyed.
func b3UnlinkContact(_ world: UnsafeMutablePointer<b3World>, _ contact: UnsafeMutablePointer<b3Contact>) {
    B3_ASSERT(contact.pointee.islandId != B3_NULL_INDEX)

    // remove from island
    let islandId = contact.pointee.islandId
    let island = b3Array_Get(world.pointee.islands, islandId)

    let removeIndex = contact.pointee.islandIndex
    B3_ASSERT(0 <= removeIndex && removeIndex < island.pointee.contacts.count)
    B3_ASSERT(island.pointee.contacts[removeIndex].contactId == contact.pointee.contactId)

    let movedIndex = b3Array_RemoveSwap(&island.pointee.contacts, removeIndex)
    if movedIndex != B3_NULL_INDEX {
        // Fix islandIndex on the contact that was swapped into removeIndex
        let movedLink = island.pointee.contacts.data! + Int(removeIndex)
        let movedContact = b3Array_Get(world.pointee.contacts, movedLink.pointee.contactId)
        B3_ASSERT(movedContact.pointee.islandIndex == movedIndex)
        movedContact.pointee.islandIndex = removeIndex
    }

    contact.pointee.islandId = B3_NULL_INDEX
    contact.pointee.islandIndex = B3_NULL_INDEX
    island.pointee.constraintRemoveCount += 1

    b3ValidateIsland(world, islandId)
}

private func b3AddJointToIsland(_ world: UnsafeMutablePointer<b3World>, _ islandId: Int32, _ joint: UnsafeMutablePointer<b3Joint>) {
    B3_ASSERT(joint.pointee.islandId == B3_NULL_INDEX)
    B3_ASSERT(joint.pointee.islandIndex == B3_NULL_INDEX)

    let island = b3Array_Get(world.pointee.islands, islandId)

    joint.pointee.islandId = islandId
    joint.pointee.islandIndex = island.pointee.joints.count

    var link = b3JointLink()
    link.jointId = joint.pointee.jointId
    link.bodyIdA = joint.pointee.edges[0].bodyId
    link.bodyIdB = joint.pointee.edges[1].bodyId
    b3Array_Push(&island.pointee.joints, link)

    b3ValidateIsland(world, islandId)
}

/// Link a joint into the island graph when it is created
func b3LinkJoint(_ world: UnsafeMutablePointer<b3World>, _ joint: UnsafeMutablePointer<b3Joint>) {
    let bodyA = b3Array_Get(world.pointee.bodies, joint.pointee.edges[0].bodyId)
    let bodyB = b3Array_Get(world.pointee.bodies, joint.pointee.edges[1].bodyId)

    B3_ASSERT(bodyA.pointee.type == b3_dynamicBody || bodyB.pointee.type == b3_dynamicBody)

    if bodyA.pointee.setIndex == b3_awakeSet && bodyB.pointee.setIndex >= b3_firstSleepingSet {
        b3WakeSolverSet(world, bodyB.pointee.setIndex)
    } else if bodyB.pointee.setIndex == b3_awakeSet && bodyA.pointee.setIndex >= b3_firstSleepingSet {
        b3WakeSolverSet(world, bodyA.pointee.setIndex)
    }

    let islandIdA = bodyA.pointee.islandId
    let islandIdB = bodyB.pointee.islandId

    B3_ASSERT(islandIdA != B3_NULL_INDEX || islandIdB != B3_NULL_INDEX)

    // Merge islands. This will destroy one of the islands.
    let finalIslandId = b3MergeIslands(world, islandIdA, islandIdB)

    // Add joint the island that survived
    b3AddJointToIsland(world, finalIslandId, joint)
}

/// Unlink a joint from the island graph when it is destroyed
func b3UnlinkJoint(_ world: UnsafeMutablePointer<b3World>, _ joint: UnsafeMutablePointer<b3Joint>) {
    if joint.pointee.islandId == B3_NULL_INDEX {
        return
    }

    // remove from island
    let islandId = joint.pointee.islandId
    let island = b3Array_Get(world.pointee.islands, islandId)

    let removeIndex = joint.pointee.islandIndex
    B3_ASSERT(0 <= removeIndex && removeIndex < island.pointee.joints.count)
    B3_ASSERT(island.pointee.joints[removeIndex].jointId == joint.pointee.jointId)

    let movedIndex = b3Array_RemoveSwap(&island.pointee.joints, removeIndex)
    if movedIndex != B3_NULL_INDEX {
        // Fix islandIndex on the joint that was swapped into removeIndex
        let movedLink = island.pointee.joints.data! + Int(removeIndex)
        let movedJoint = b3Array_Get(world.pointee.joints, movedLink.pointee.jointId)
        B3_ASSERT(movedJoint.pointee.islandIndex == movedIndex)
        movedJoint.pointee.islandIndex = removeIndex
    }

    joint.pointee.islandId = B3_NULL_INDEX
    joint.pointee.islandIndex = B3_NULL_INDEX
    island.pointee.constraintRemoveCount += 1

    b3ValidateIsland(world, islandId)
}

/// Find parent of a node. Use path halving to speed up further queries.
@inline(__always)
private func b3IslandFindParent(_ parents: UnsafeMutablePointer<Int32>, _ node: Int32) -> Int32 {
    var node = node
    // Walk the chain of parents to find the node that is its own parent (the root)
    while parents[Int(node)] != node {
        let grandParent = parents[Int(parents[Int(node)])]
        parents[Int(node)] = grandParent
        node = grandParent
    }

    return node
}

/// Connect the components containing node1 and node2.
/// Uses rank to keep tree balanced. Tracks per-component contact and joint counts.
@inline(__always)
private func b3IslandUnion(
    _ parents: UnsafeMutablePointer<Int32>, _ ranks: UnsafeMutablePointer<Int32>, _ node1: Int32, _ node2: Int32,
    _ contactCounts: UnsafeMutablePointer<Int32>, _ jointCounts: UnsafeMutablePointer<Int32>
) {
    let root1 = b3IslandFindParent(parents, node1)
    let root2 = b3IslandFindParent(parents, node2)
    if root1 != root2 {
        if ranks[Int(root1)] < ranks[Int(root2)] {
            parents[Int(root1)] = root2
            contactCounts[Int(root2)] += contactCounts[Int(root1)]
            jointCounts[Int(root2)] += jointCounts[Int(root1)]
        } else if ranks[Int(root1)] > ranks[Int(root2)] {
            parents[Int(root2)] = root1
            contactCounts[Int(root1)] += contactCounts[Int(root2)]
            jointCounts[Int(root1)] += jointCounts[Int(root2)]
        } else {
            parents[Int(root2)] = root1
            ranks[Int(root1)] += 1
            contactCounts[Int(root1)] += contactCounts[Int(root2)]
            jointCounts[Int(root1)] += jointCounts[Int(root2)]
        }
    }
}

/// `b3StackAlloc` of `count` `int`s.
@inline(__always)
private func b3StackAllocInts(_ alloc: UnsafeMutablePointer<b3Stack>, _ count: Int32, _ name: StaticString) -> UnsafeMutablePointer<Int32> {
    b3StackAlloc(&alloc.pointee, count * Int32(MemoryLayout<Int32>.size), name)!.bindMemory(to: Int32.self, capacity: Int(count))
}

/// This uses union-find.
/// https://en.wikipedia.org/wiki/Disjoint-set_data_structure
func b3SplitIsland(_ world: UnsafeMutablePointer<b3World>, _ baseId: Int32) {
    var baseIsland: UnsafeMutablePointer<b3Island>? = b3Array_Get(world.pointee.islands, baseId)
    B3_ASSERT(baseIsland!.pointee.constraintRemoveCount > 0)
    B3_ASSERT(baseIsland!.pointee.setIndex == b3_awakeSet)

    b3ValidateIsland(world, baseId)

    // Cache base island fields before b3CreateIsland, which may reallocate
    // world->islands and invalidate the baseIsland pointer.
    let baseBodyCount = baseIsland!.pointee.bodies.count
    let baseBodyIds = baseIsland!.pointee.bodies.data
    let baseBodyCapacity = baseIsland!.pointee.bodies.capacity

    let baseContactCount = baseIsland!.pointee.contacts.count
    let baseContacts = baseIsland!.pointee.contacts.data
    let baseContactCapacity = baseIsland!.pointee.contacts.capacity

    let baseJointCount = baseIsland!.pointee.joints.count
    let baseJoints = baseIsland!.pointee.joints.data
    let baseJointCapacity = baseIsland!.pointee.joints.capacity

    let alloc = b3Address(of: &world.pointee.stack)

    // No lock is needed because I ensure the allocator is not used while this task is active.
    // Allocate contactCounts and jointCounts before ranks so ranks can be freed first (LIFO arena).
    let parents = b3StackAllocInts(alloc, baseBodyCount, "parents")
    let contactCounts = b3StackAllocInts(alloc, baseBodyCount, "contact counts")
    let jointCounts = b3StackAllocInts(alloc, baseBodyCount, "joint counts")
    var ranks: UnsafeMutablePointer<Int32>? = b3StackAllocInts(alloc, baseBodyCount, "ranks")
    var i: Int32 = 0
    while i < baseBodyCount {
        parents[Int(i)] = i
        ranks![Int(i)] = 0
        contactCounts[Int(i)] = 0
        jointCounts[Int(i)] = 0
        i += 1
    }

    let bodies = world.pointee.bodies.data!

    // Union over contacts, tracking per-component contact counts
    i = 0
    while i < baseContactCount {
        let bodyIdA = baseContacts![Int(i)].bodyIdA
        let bodyIdB = baseContacts![Int(i)].bodyIdB
        B3_VALIDATE(0 <= bodyIdA && bodyIdA < world.pointee.bodies.count)
        B3_VALIDATE(0 <= bodyIdB && bodyIdB < world.pointee.bodies.count)
        let bodyA = bodies + Int(bodyIdA)
        let bodyB = bodies + Int(bodyIdB)
        let islandIndexA = bodyA.pointee.islandIndex
        let islandIndexB = bodyB.pointee.islandIndex

        // Only connect non-static bodies
        if islandIndexA != B3_NULL_INDEX && islandIndexB != B3_NULL_INDEX {
            B3_VALIDATE(0 <= islandIndexA && islandIndexA < baseBodyCount)
            B3_VALIDATE(0 <= islandIndexB && islandIndexB < baseBodyCount)
            b3IslandUnion(parents, ranks!, islandIndexA, islandIndexB, contactCounts, jointCounts)
            let root = b3IslandFindParent(parents, islandIndexA)
            contactCounts[Int(root)] += 1
        } else {
            let islandIndex = islandIndexA != B3_NULL_INDEX ? islandIndexA : islandIndexB
            let root = b3IslandFindParent(parents, islandIndex)
            contactCounts[Int(root)] += 1
        }
        i += 1
    }

    // Union over joints, tracking per-component joint counts
    i = 0
    while i < baseJointCount {
        let bodyIdA = baseJoints![Int(i)].bodyIdA
        let bodyIdB = baseJoints![Int(i)].bodyIdB
        B3_VALIDATE(0 <= bodyIdA && bodyIdA < world.pointee.bodies.count)
        B3_VALIDATE(0 <= bodyIdB && bodyIdB < world.pointee.bodies.count)
        let bodyA = bodies + Int(bodyIdA)
        let bodyB = bodies + Int(bodyIdB)
        let islandIndexA = bodyA.pointee.islandIndex
        let islandIndexB = bodyB.pointee.islandIndex

        // Only connect non-static bodies
        if islandIndexA != B3_NULL_INDEX && islandIndexB != B3_NULL_INDEX {
            B3_VALIDATE(0 <= islandIndexA && islandIndexA < baseBodyCount)
            B3_VALIDATE(0 <= islandIndexB && islandIndexB < baseBodyCount)
            b3IslandUnion(parents, ranks!, islandIndexA, islandIndexB, contactCounts, jointCounts)
            let root = b3IslandFindParent(parents, islandIndexA)
            jointCounts[Int(root)] += 1
        } else {
            let islandIndex = islandIndexA != B3_NULL_INDEX ? islandIndexA : islandIndexB
            let root = b3IslandFindParent(parents, islandIndex)
            jointCounts[Int(root)] += 1
        }
        i += 1
    }

    // Done with ranks
    b3StackFree(&alloc.pointee, ranks)
    ranks = nil

    // Flatten all parent indices and count connected components.
    var componentCount: Int32 = 0
    i = 0
    while i < baseBodyCount {
        parents[Int(i)] = b3IslandFindParent(parents, i)
        if parents[Int(i)] == i {
            componentCount += 1
        }
        i += 1
    }

    // Island is still fully connected, no split needed.
    if componentCount == 1 {
        baseIsland!.pointee.constraintRemoveCount = 0
        b3StackFree(&alloc.pointee, jointCounts)
        b3StackFree(&alloc.pointee, contactCounts)
        b3StackFree(&alloc.pointee, parents)
        return
    }

    // Detach body/contact/joint arrays from base island so b3DestroyIsland won't free them
    baseIsland!.pointee.bodies.data = nil
    baseIsland!.pointee.bodies.count = 0
    baseIsland!.pointee.bodies.capacity = 0

    baseIsland!.pointee.contacts.data = nil
    baseIsland!.pointee.contacts.count = 0
    baseIsland!.pointee.contacts.capacity = 0

    baseIsland!.pointee.joints.data = nil
    baseIsland!.pointee.joints.count = 0
    baseIsland!.pointee.joints.capacity = 0

    // Null so code below doesn't accidentally use this.
    baseIsland = nil
    _ = baseIsland

    // Map from body index to new island index. Only set for root bodies.
    let rootMap = b3StackAllocInts(alloc, baseBodyCount, "root map")
    i = 0
    while i < baseBodyCount {
        rootMap[Int(i)] = B3_NULL_INDEX
        i += 1
    }

    let componentBodyCounts = b3StackAllocInts(alloc, componentCount, "component body counts")
    let componentContactCounts = b3StackAllocInts(alloc, componentCount, "component contact counts")
    let componentJointCounts = b3StackAllocInts(alloc, componentCount, "component joint counts")
    var islandCount: Int32 = 0

    // Find the root body for each body and create islands as needed.
    // Extract per-component counts from the root nodes' accumulated counts.
    i = 0
    while i < baseBodyCount {
        let rootIndex = parents[Int(i)]
        if rootMap[Int(rootIndex)] == B3_NULL_INDEX {
            rootMap[Int(rootIndex)] = islandCount
            componentBodyCounts[Int(islandCount)] = 0
            componentContactCounts[Int(islandCount)] = contactCounts[Int(rootIndex)]
            componentJointCounts[Int(islandCount)] = jointCounts[Int(rootIndex)]
            islandCount += 1
        }

        componentBodyCounts[Int(rootMap[Int(rootIndex)])] += 1
        i += 1
    }

    B3_ASSERT(islandCount == componentCount)

    // Map from new island index to island id
    let islandIds = b3StackAllocInts(alloc, islandCount, "island ids")

    // Create new islands and reserve body/contact/joint arrays
    i = 0
    while i < islandCount {
        // WARNING: this invalidates baseIsland pointer
        let newIsland = b3CreateIsland(world, b3_awakeSet)
        islandIds[Int(i)] = newIsland.pointee.islandId

        // Reserve arrays to avoid wasteful growth and memcpy.
        b3Array_Reserve(&newIsland.pointee.bodies, componentBodyCounts[Int(i)])
        b3Array_Reserve(&newIsland.pointee.contacts, componentContactCounts[Int(i)])
        b3Array_Reserve(&newIsland.pointee.joints, componentJointCounts[Int(i)])
        i += 1
    }

    // Assign bodies to new islands
    i = 0
    while i < baseBodyCount {
        let bodyId = baseBodyIds![Int(i)]
        let root = b3IslandFindParent(parents, i)
        let newIslandId = islandIds[Int(rootMap[Int(root)])]

        let body = b3Array_Get(world.pointee.bodies, bodyId)
        let newIsland = b3Array_Get(world.pointee.islands, newIslandId)

        body.pointee.islandId = newIslandId
        body.pointee.islandIndex = newIsland.pointee.bodies.count

        // Ensure the array has the correct capacity
        B3_VALIDATE(newIsland.pointee.bodies.count < newIsland.pointee.bodies.capacity)
        b3Array_Push(&newIsland.pointee.bodies, bodyId)
        i += 1
    }

    // Assign contacts to the island of their bodies
    i = 0
    while i < baseContactCount {
        let link = baseContacts! + Int(i)
        let contact = b3Array_Get(world.pointee.contacts, link.pointee.contactId)

        // Static bodies don't have an island id.
        let bodyA = b3Array_Get(world.pointee.bodies, link.pointee.bodyIdA)
        let bodyB = b3Array_Get(world.pointee.bodies, link.pointee.bodyIdB)
        let targetIslandId = bodyA.pointee.islandId != B3_NULL_INDEX ? bodyA.pointee.islandId : bodyB.pointee.islandId

        let targetIsland = b3Array_Get(world.pointee.islands, targetIslandId)
        contact.pointee.islandId = targetIslandId
        contact.pointee.islandIndex = targetIsland.pointee.contacts.count

        // Ensure the array has the correct capacity
        B3_VALIDATE(targetIsland.pointee.contacts.count < targetIsland.pointee.contacts.capacity)
        b3Array_Push(&targetIsland.pointee.contacts, link.pointee)
        i += 1
    }

    // Assign joints to the island of their bodies
    i = 0
    while i < baseJointCount {
        let link = baseJoints! + Int(i)
        let joint = b3Array_Get(world.pointee.joints, link.pointee.jointId)

        // Static bodies don't have an island id.
        let bodyA = b3Array_Get(world.pointee.bodies, link.pointee.bodyIdA)
        let bodyB = b3Array_Get(world.pointee.bodies, link.pointee.bodyIdB)
        let targetIslandId = bodyA.pointee.islandId != B3_NULL_INDEX ? bodyA.pointee.islandId : bodyB.pointee.islandId

        let targetIsland = b3Array_Get(world.pointee.islands, targetIslandId)
        joint.pointee.islandId = targetIslandId
        joint.pointee.islandIndex = targetIsland.pointee.joints.count

        // Ensure the array has the correct capacity
        B3_VALIDATE(targetIsland.pointee.joints.count < targetIsland.pointee.joints.capacity)
        b3Array_Push(&targetIsland.pointee.joints, link.pointee)
        i += 1
    }

    // Destroy the base island
    b3DestroyIsland(world, baseId)

    // Free the detached arrays manually
    b3Free(UnsafeMutableRawPointer(baseBodyIds), Int(baseBodyCapacity) * MemoryLayout<Int32>.stride)
    b3Free(UnsafeMutableRawPointer(baseContacts), Int(baseContactCapacity) * MemoryLayout<b3ContactLink>.stride)
    b3Free(UnsafeMutableRawPointer(baseJoints), Int(baseJointCapacity) * MemoryLayout<b3JointLink>.stride)

    // Free arena items in LIFO order
    b3StackFree(&alloc.pointee, islandIds)
    b3StackFree(&alloc.pointee, componentJointCounts)
    b3StackFree(&alloc.pointee, componentContactCounts)
    b3StackFree(&alloc.pointee, componentBodyCounts)
    b3StackFree(&alloc.pointee, rootMap)
    b3StackFree(&alloc.pointee, jointCounts)
    b3StackFree(&alloc.pointee, contactCounts)
    b3StackFree(&alloc.pointee, parents)
}

/// Split an island because some contacts and/or joints have been removed.
/// This is called during the constraint solve while islands are not being touched. This uses union find and
/// touches a lot of memory, so it can be slow.
/// Note: contacts/joints connected to static bodies must belong to an island but don't affect island connectivity
/// Note: static bodies are never in an island
/// Note: this task interacts with some allocators without locks under the assumption that no other tasks
/// are interacting with these data structures.
///
/// A task: `context` is the world. Converts to `b3TaskCallbackFcn`. The
/// timer and Tracy zone are left out.
func b3SplitIslandTask(_ context: UnsafeMutableRawPointer?) {
    let world = context!.assumingMemoryBound(to: b3World.self)

    B3_ASSERT(world.pointee.splitIslandId != B3_NULL_INDEX)

    b3SplitIsland(world, world.pointee.splitIslandId)

    world.pointee.splitIslandId = B3_NULL_INDEX
}

func b3ValidateIsland(_ world: UnsafeMutablePointer<b3World>, _ islandId: Int32) {
    if B3_ENABLE_VALIDATION {
        if islandId == B3_NULL_INDEX {
            return
        }

        let island = b3Array_Get(world.pointee.islands, islandId)
        B3_ASSERT(island.pointee.islandId == islandId)
        B3_ASSERT(island.pointee.setIndex != B3_NULL_INDEX)

        do {
            B3_ASSERT(island.pointee.bodies.count > 0)
            B3_ASSERT(island.pointee.bodies.count <= b3GetIdCount(world.pointee.bodyIdPool))

            var i: Int32 = 0
            while i < island.pointee.bodies.count {
                let body = b3Array_Get(world.pointee.bodies, island.pointee.bodies[i])
                B3_ASSERT(body.pointee.islandId == islandId)
                B3_ASSERT(body.pointee.islandIndex == i)
                B3_ASSERT(body.pointee.setIndex == island.pointee.setIndex)
                i += 1
            }
        }

        if island.pointee.contacts.count > 0 {
            B3_ASSERT(island.pointee.contacts.count <= b3GetIdCount(world.pointee.contactIdPool))

            var i: Int32 = 0
            while i < island.pointee.contacts.count {
                let link = island.pointee.contacts.data! + Int(i)
                let contact = b3Array_Get(world.pointee.contacts, link.pointee.contactId)
                B3_ASSERT(contact.pointee.setIndex == island.pointee.setIndex)
                B3_ASSERT(contact.pointee.islandId == islandId)
                B3_ASSERT(contact.pointee.islandIndex == i)
                i += 1
            }
        }

        if island.pointee.joints.count > 0 {
            B3_ASSERT(island.pointee.joints.count <= b3GetIdCount(world.pointee.jointIdPool))

            var i: Int32 = 0
            while i < island.pointee.joints.count {
                let link = island.pointee.joints.data! + Int(i)
                let joint = b3Array_Get(world.pointee.joints, link.pointee.jointId)
                B3_ASSERT(joint.pointee.setIndex == island.pointee.setIndex)
                B3_ASSERT(joint.pointee.islandId == islandId)
                B3_ASSERT(joint.pointee.islandIndex == i)
                i += 1
            }
        }
    }
}
