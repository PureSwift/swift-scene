//
//  ConstraintGraph.swift
//  Physics3D
//
//  Box3D's constraint_graph.c (lines 40-328): all of it but the graph
//  color table and `b3GetGraphColor` (lines 27-38), which are in
//  Types+Defaults.swift. SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  `B3_FORCE_OVERFLOW` is 0 in Box3D's build, so its branches are left out.
//

// Solver using graph coloring. Islands are only used for sleep.
// High-Performance Physical Simulations on Next-Generation Architecture with Many Cores
// http://web.eecs.umich.edu/~msmelyan/papers/physsim_onmanycore_itj.pdf

// Kinematic bodies are colored like static bodies, so many constraints on one kinematic body can share a color and
// run on different threads. Unlike static bodies they have a body state because constraints need their velocity.
// This is only safe because every solver store, scalar or SIMD scatter, is skipped for bodies without the dynamic flag.
// A store to a kinematic body would be a data race and cause cache stalls, even though it writes back the same value.

/// C's `graph->colors`: the colors as a pointer to the first, so
/// `b3ConstraintGraphColors(graph) + colorIndex` is C's
/// `graph->colors + colorIndex`.
@inline(__always)
func b3ConstraintGraphColors(_ graph: UnsafeMutablePointer<b3ConstraintGraph>) -> UnsafeMutablePointer<b3GraphColor> {
    UnsafeMutableRawPointer(b3Address(of: &graph.pointee.colors.storage)).assumingMemoryBound(to: b3GraphColor.self)
}

func b3CreateGraph(_ graph: inout b3ConstraintGraph, _ bodyCapacity: Int32) {
    // C's _Static_asserts
    assert(B3_GRAPH_COLOR_COUNT >= 2, "must have at least two constraint graph colors")
    assert(B3_OVERFLOW_INDEX == B3_GRAPH_COLOR_COUNT - 1, "bad over flow index")

    graph = b3ConstraintGraph()

    let bodyCapacity = b3MaxInt(bodyCapacity, 8)

    // Initialize graph color bit set.
    // No bitset for overflow color.
    for i in 0 ..< Int(B3_OVERFLOW_INDEX) {
        graph.colors[i].bodySet = b3CreateBitSet(bodyCapacity)
        b3SetBitCountAndClear(&graph.colors[i].bodySet, bodyCapacity)
    }
}

func b3DestroyGraph(_ graph: inout b3ConstraintGraph) {
    for i in 0 ..< Int(B3_GRAPH_COLOR_COUNT) {
        var color = graph.colors[i]

        // The bit set should never be used on the overflow color
        B3_ASSERT(i != Int(B3_OVERFLOW_INDEX) || color.bodySet.bits == nil)

        b3DestroyBitSet(&color.bodySet)

        b3Array_Destroy(&color.convexContacts)
        b3Array_Destroy(&color.contacts)
        b3Array_Destroy(&color.jointSims)

        graph.colors[i] = color
    }
}

/// Contacts are always created as non-touching. They get cloned into the constraint
/// graph once they are found to be touching.
func b3AddContactToGraph(_ world: UnsafeMutablePointer<b3World>, _ contact: UnsafeMutablePointer<b3Contact>) {
    B3_ASSERT(contact.pointee.manifoldCount > 0)
    B3_ASSERT(contact.pointee.flags & b3_contactTouchingFlag != 0)

    let colors = b3ConstraintGraphColors(b3Address(of: &world.pointee.constraintGraph))
    var colorIndex = B3_OVERFLOW_INDEX

    let bodyIdA = contact.pointee.edges[0].bodyId
    let bodyIdB = contact.pointee.edges[1].bodyId
    let bodyA = b3Array_Get(world.pointee.bodies, bodyIdA)
    let bodyB = b3Array_Get(world.pointee.bodies, bodyIdB)

    let typeA = bodyA.pointee.type
    let typeB = bodyB.pointee.type
    B3_ASSERT(typeA == b3_dynamicBody || typeB == b3_dynamicBody)

    if typeA == b3_dynamicBody && typeB == b3_dynamicBody {
        // Dynamic constraint colors cannot encroach on colors reserved for static constraints
        for i in 0 ..< B3_DYNAMIC_COLOR_COUNT {
            let color = colors + Int(i)
            if b3GetBit(color.pointee.bodySet, bodyIdA) || b3GetBit(color.pointee.bodySet, bodyIdB) {
                continue
            }

            b3SetBitGrow(&color.pointee.bodySet, bodyIdA)
            b3SetBitGrow(&color.pointee.bodySet, bodyIdB)
            colorIndex = i
            break
        }
    } else if typeA == b3_dynamicBody {
        // Static constraint colors build from the end to get higher priority than dyn-dyn constraints
        var i = B3_OVERFLOW_INDEX - 1
        while i >= 1 {
            defer { i -= 1 }
            let color = colors + Int(i)
            if b3GetBit(color.pointee.bodySet, bodyIdA) {
                continue
            }

            b3SetBitGrow(&color.pointee.bodySet, bodyIdA)
            colorIndex = i
            break
        }
    } else if typeB == b3_dynamicBody {
        // Static constraint colors build from the end to get higher priority than dyn-dyn constraints
        var i = B3_OVERFLOW_INDEX - 1
        while i >= 1 {
            defer { i -= 1 }
            let color = colors + Int(i)
            if b3GetBit(color.pointee.bodySet, bodyIdB) {
                continue
            }

            b3SetBitGrow(&color.pointee.bodySet, bodyIdB)
            colorIndex = i
            break
        }
    }

    let isScalar = (contact.pointee.flags & b3_simMeshContact) != 0 || colorIndex == B3_OVERFLOW_INDEX

    let color = colors + Int(colorIndex)
    contact.pointee.colorIndex = colorIndex
    contact.pointee.localIndex = isScalar ? color.pointee.contacts.count : color.pointee.convexContacts.count
    contact.pointee.encodedBodySimA = b3EncodeBodySimIndex(bodyA)
    contact.pointee.encodedBodySimB = b3EncodeBodySimIndex(bodyB)

    if isScalar {
        B3_ASSERT(contact.pointee.manifoldCount <= B3_MAX_MANIFOLDS)
        let spec = b3ContactSpec(
            contactId: contact.pointee.contactId,
            manifoldStart: 0,
            manifoldCount: UInt16(truncatingIfNeeded: contact.pointee.manifoldCount)
        )
        b3Array_Push(&color.pointee.contacts, spec)
    } else {
        b3Array_Push(&color.pointee.convexContacts, contact.pointee.contactId)
    }
}

func b3RemoveContactFromGraph(
    _ world: UnsafeMutablePointer<b3World>, _ bodyIdA: Int32, _ bodyIdB: Int32, _ colorIndex: Int32, _ localIndex: Int32,
    _ meshContact: Bool
) {
    B3_ASSERT(0 <= colorIndex && colorIndex < B3_GRAPH_COLOR_COUNT)
    let color = b3ConstraintGraphColors(b3Address(of: &world.pointee.constraintGraph)) + Int(colorIndex)

    if colorIndex != B3_OVERFLOW_INDEX {
        // This might clear a bit for a static body, but this has no effect
        b3ClearBit(&color.pointee.bodySet, bodyIdA)
        b3ClearBit(&color.pointee.bodySet, bodyIdB)
    }

    if meshContact || colorIndex == B3_OVERFLOW_INDEX {
        let movedIndex = b3Array_RemoveSwap(&color.pointee.contacts, localIndex)
        if movedIndex != B3_NULL_INDEX {
            // Fix index on swapped contact
            let movedContactId = color.pointee.contacts[localIndex].contactId
            let movedContact = b3Array_Get(world.pointee.contacts, movedContactId)
            B3_ASSERT(movedContact.pointee.setIndex == b3_awakeSet)
            B3_ASSERT(movedContact.pointee.colorIndex == colorIndex)
            B3_ASSERT(movedContact.pointee.localIndex == movedIndex)
            movedContact.pointee.localIndex = localIndex
        }
    } else {
        let movedIndex = b3Array_RemoveSwap(&color.pointee.convexContacts, localIndex)
        if movedIndex != B3_NULL_INDEX {
            // Fix index on swapped contact
            let movedContactId = color.pointee.convexContacts[localIndex]
            let movedContact = b3Array_Get(world.pointee.contacts, movedContactId)
            B3_ASSERT(movedContact.pointee.setIndex == b3_awakeSet)
            B3_ASSERT(movedContact.pointee.colorIndex == colorIndex)
            B3_ASSERT(movedContact.pointee.localIndex == movedIndex)
            B3_ASSERT((movedContact.pointee.flags & b3_simMeshContact) == 0)
            movedContact.pointee.localIndex = localIndex
        }
    }
}

private func b3AssignJointColor(
    _ graph: UnsafeMutablePointer<b3ConstraintGraph>, _ bodyIdA: Int32, _ bodyIdB: Int32, _ typeA: b3BodyType, _ typeB: b3BodyType
) -> Int32 {
    B3_ASSERT(typeA == b3_dynamicBody || typeB == b3_dynamicBody)

    let colors = b3ConstraintGraphColors(graph)

    if typeA == b3_dynamicBody && typeB == b3_dynamicBody {
        // Dynamic constraint colors cannot encroach on colors reserved for static constraints
        for i in 0 ..< B3_DYNAMIC_COLOR_COUNT {
            let color = colors + Int(i)
            if b3GetBit(color.pointee.bodySet, bodyIdA) || b3GetBit(color.pointee.bodySet, bodyIdB) {
                continue
            }

            b3SetBitGrow(&color.pointee.bodySet, bodyIdA)
            b3SetBitGrow(&color.pointee.bodySet, bodyIdB)
            return i
        }
    } else if typeA == b3_dynamicBody {
        // Static constraint colors build from the end to get higher priority than dyn-dyn constraints
        var i = B3_OVERFLOW_INDEX - 1
        while i >= 1 {
            defer { i -= 1 }
            let color = colors + Int(i)
            if b3GetBit(color.pointee.bodySet, bodyIdA) {
                continue
            }

            b3SetBitGrow(&color.pointee.bodySet, bodyIdA)
            return i
        }
    } else if typeB == b3_dynamicBody {
        // Static constraint colors build from the end to get higher priority than dyn-dyn constraints
        var i = B3_OVERFLOW_INDEX - 1
        while i >= 1 {
            defer { i -= 1 }
            let color = colors + Int(i)
            if b3GetBit(color.pointee.bodySet, bodyIdB) {
                continue
            }

            b3SetBitGrow(&color.pointee.bodySet, bodyIdB)
            return i
        }
    }

    return B3_OVERFLOW_INDEX
}

func b3CreateJointInGraph(_ world: UnsafeMutablePointer<b3World>, _ joint: UnsafeMutablePointer<b3Joint>) -> UnsafeMutablePointer<b3JointSim> {
    let graph = b3Address(of: &world.pointee.constraintGraph)

    let bodyIdA = joint.pointee.edges[0].bodyId
    let bodyIdB = joint.pointee.edges[1].bodyId
    let bodyA = b3Array_Get(world.pointee.bodies, bodyIdA)
    let bodyB = b3Array_Get(world.pointee.bodies, bodyIdB)

    let colorIndex = b3AssignJointColor(graph, bodyIdA, bodyIdB, bodyA.pointee.type, bodyB.pointee.type)

    let color = b3ConstraintGraphColors(graph) + Int(colorIndex)
    let jointSim = b3Array_Emplace(&color.pointee.jointSims)
    UnsafeMutableRawPointer(jointSim).initializeMemory(as: UInt8.self, repeating: 0, count: MemoryLayout<b3JointSim>.stride)

    joint.pointee.colorIndex = colorIndex
    joint.pointee.localIndex = color.pointee.jointSims.count - 1
    return jointSim
}

func b3AddJointToGraph(_ world: UnsafeMutablePointer<b3World>, _ jointSim: UnsafeMutablePointer<b3JointSim>, _ joint: UnsafeMutablePointer<b3Joint>) {
    let jointDst = b3CreateJointInGraph(world, joint)
    // C's memcpy: every byte, so the union's bytes come along as they are.
    UnsafeMutableRawPointer(jointDst).copyMemory(from: jointSim, byteCount: MemoryLayout<b3JointSim>.stride)
}

func b3RemoveJointFromGraph(_ world: UnsafeMutablePointer<b3World>, _ bodyIdA: Int32, _ bodyIdB: Int32, _ colorIndex: Int32, _ localIndex: Int32) {
    B3_ASSERT(0 <= colorIndex && colorIndex < B3_GRAPH_COLOR_COUNT)
    let color = b3ConstraintGraphColors(b3Address(of: &world.pointee.constraintGraph)) + Int(colorIndex)

    if colorIndex != B3_OVERFLOW_INDEX {
        // May clear static bodies, no effect
        b3ClearBit(&color.pointee.bodySet, bodyIdA)
        b3ClearBit(&color.pointee.bodySet, bodyIdB)
    }

    let movedIndex = b3Array_RemoveSwap(&color.pointee.jointSims, localIndex)
    if movedIndex != B3_NULL_INDEX {
        // Fix moved joint
        let movedJointSim = color.pointee.jointSims.data! + Int(localIndex)
        let movedId = movedJointSim.pointee.jointId
        let movedJoint = b3Array_Get(world.pointee.joints, movedId)
        B3_ASSERT(movedJoint.pointee.setIndex == b3_awakeSet)
        B3_ASSERT(movedJoint.pointee.colorIndex == colorIndex)
        B3_ASSERT(movedJoint.pointee.localIndex == movedIndex)
        movedJoint.pointee.localIndex = localIndex
    }
}
