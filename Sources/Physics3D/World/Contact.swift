//
//  Contact.swift
//  Physics3D
//
//  Box3D's contact.c: contact ids and data, the manifold registry, contact
//  creation and destruction, and the narrow phase update (convex, compound
//  and mesh). SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  C's registry, `s_registers[b3_shapeTypeCount][b3_shapeTypeCount]` with
//  `s_initialized`, is kept as C keeps it: a zeroed global table that
//  `b3InitializeContactRegisters` fills with `b3AddType`, every entry. Box3D
//  commented its manifold function pointer out, so an entry holds only
//  whether the pair is supported and which shape is primary. The table is
//  reached through a pointer, as `b3_worlds` is, so concurrent readers need
//  no exclusivity checks.
//
//  `b3ComputeMeshManifolds` (mesh_contact.c) is in MeshContactCollide.swift.
//

// Contacts and determinism
// A deterministic simulation requires contacts to exist in the same order in b3Island no matter the thread count.
// The order must reproduce from run to run. This is necessary because the Gauss-Seidel constraint solver is order dependent.
//
// Creation:
// - Contacts are created using results from the broad-phase pair update
// - These results are ordered according to the order of the broad-phase move array
// - The move array is ordered according to the shape creation order using a bitset.
// - The island/shape/body order is determined by creation order
// - Logically contacts are only created for awake bodies, so they are immediately added to the awake contact array (serially)
//
// Island linking:
// - The awake contact array is built from the body-contact graph for all awake bodies in awake islands.
// - Awake contacts are solved in parallel and they generate contact state changes.
// - These state changes may link islands together using union find.
// - The state changes are ordered using a bit array that encompasses all contacts
// - As long as contacts are created in deterministic order, island link order is deterministic.
// - This keeps the order of contacts in islands deterministic

// Manifold functions should compute important results in local space to improve precision. However, this
// interface function takes two world transforms instead of a relative transform for these reasons:
//
// First:
// The anchors need to be computed relative to the shape origin in world space. This is necessary so the
// solver does not need to access static body transforms. Not even in constraint preparation. This approach
// has world space vectors yet retains precision.
//
// Second:
// b3ManifoldPoint::point is very useful for debugging and it is in world space.
//
// Third:
// The user may call the manifold functions directly and they should be easy to use and have easy to use
// results.
// typedef b3Manifold b3ManifoldFcn( const b3Shape* shapeA, b3Transform xfA, const b3Shape* shapeB, b3Transform xfB,
//								  b3ContactCache* cache );

private func b3GetContactFullId(_ world: UnsafeMutablePointer<b3World>, _ contactId: b3ContactId) -> UnsafeMutablePointer<b3Contact> {
    let id = contactId.index1 - 1
    let contact = b3Array_Get(world.pointee.contacts, id)
    B3_ASSERT(contact.pointee.contactId == id && contact.pointee.generation == contactId.generation)
    return contact
}

public func b3Contact_GetData(_ contactId: b3ContactId) -> b3ContactData {
    let world = b3GetWorld(Int32(contactId.world0))
    let contact = b3GetContactFullId(world, contactId)

    let shapeA = b3Array_Get(world.pointee.shapes, contact.pointee.shapeIdA)
    let shapeB = b3Array_Get(world.pointee.shapes, contact.pointee.shapeIdB)

    var data = b3ContactData()
    data.contactId = contactId
    data.shapeIdA = b3ShapeId(
        index1: shapeA.pointee.id + 1,
        world0: contactId.world0,
        generation: shapeA.pointee.generation
    )
    data.shapeIdB = b3ShapeId(
        index1: shapeB.pointee.id + 1,
        world0: contactId.world0,
        generation: shapeB.pointee.generation
    )

    if contact.pointee.manifoldCount > 0 {
        data.manifolds = UnsafePointer(contact.pointee.manifolds)
        data.manifoldCount = contact.pointee.manifoldCount
    } else {
        data.manifolds = nil
        data.manifoldCount = 0
    }

    return data
}

// MARK: The registry

/// C's `static struct b3ContactRegister s_registers[b3_shapeTypeCount][b3_shapeTypeCount]`:
/// zeroed, row major, as C's static array.
nonisolated(unsafe) private let s_registers: UnsafeMutablePointer<b3ContactRegister> = {
    let count = Int(b3_shapeTypeCount.rawValue * b3_shapeTypeCount.rawValue)
    let registers = UnsafeMutablePointer<b3ContactRegister>.allocate(capacity: count)
    registers.initialize(repeating: b3ContactRegister(), count: count)
    return registers
}()

/// C's `static bool s_initialized = false`.
nonisolated(unsafe) private let s_initialized: UnsafeMutablePointer<Bool> = {
    let initialized = UnsafeMutablePointer<Bool>.allocate(capacity: 1)
    initialized.initialize(to: false)
    return initialized
}()

/// C's `s_registers[type1][type2]`.
@inline(__always)
private func b3GetRegister(_ type1: b3ShapeType, _ type2: b3ShapeType) -> UnsafeMutablePointer<b3ContactRegister> {
    s_registers + Int(type1.rawValue * b3_shapeTypeCount.rawValue + type2.rawValue)
}

private func b3AddType(_ type1: b3ShapeType, _ type2: b3ShapeType) {
    B3_ASSERT(type1.rawValue < b3_shapeTypeCount.rawValue)
    B3_ASSERT(type2.rawValue < b3_shapeTypeCount.rawValue)

    b3GetRegister(type1, type2).pointee.supported = true
    b3GetRegister(type1, type2).pointee.primary = true

    if type1 != type2 {
        b3GetRegister(type2, type1).pointee.supported = true
        b3GetRegister(type2, type1).pointee.primary = false
    }
}

func b3InitializeContactRegisters() {
    if s_initialized.pointee == false {
        b3AddType(b3_sphereShape, b3_sphereShape)
        b3AddType(b3_capsuleShape, b3_sphereShape)
        b3AddType(b3_capsuleShape, b3_capsuleShape)
        b3AddType(b3_compoundShape, b3_sphereShape)
        b3AddType(b3_compoundShape, b3_capsuleShape)
        b3AddType(b3_compoundShape, b3_hullShape)
        b3AddType(b3_hullShape, b3_sphereShape)
        b3AddType(b3_hullShape, b3_capsuleShape)
        b3AddType(b3_hullShape, b3_hullShape)
        b3AddType(b3_meshShape, b3_sphereShape)
        b3AddType(b3_meshShape, b3_capsuleShape)
        b3AddType(b3_meshShape, b3_hullShape)
        b3AddType(b3_heightShape, b3_sphereShape)
        b3AddType(b3_heightShape, b3_capsuleShape)
        b3AddType(b3_heightShape, b3_hullShape)
        s_initialized.pointee = true
    }
}

/// C's `&contact->edges[0]`.
@inline(__always)
private func b3GetContactEdges(_ contact: UnsafeMutablePointer<b3Contact>) -> UnsafeMutablePointer<b3ContactEdge> {
    UnsafeMutableRawPointer(b3Address(of: &contact.pointee.edges.storage)).assumingMemoryBound(to: b3ContactEdge.self)
}

/// C's `( shape->flags & flag ) != 0`.
@inline(__always)
private func b3HasShapeFlag(_ shape: UnsafePointer<b3Shape>, _ flag: b3ShapeFlags) -> Bool {
    (UInt32(shape.pointee.flags) & flag.rawValue) != 0
}

// MARK: Contacts

func b3CreateContact(
    _ world: UnsafeMutablePointer<b3World>, _ shapeA: UnsafeMutablePointer<b3Shape>, _ shapeB: UnsafeMutablePointer<b3Shape>,
    _ childIndex: Int32
) {
    let typeA = shapeA.pointee.type
    let typeB = shapeB.pointee.type

    B3_ASSERT(typeA.rawValue < b3_shapeTypeCount.rawValue)
    B3_ASSERT(typeB.rawValue < b3_shapeTypeCount.rawValue)

    if b3GetRegister(typeA, typeB).pointee.supported == false {
        // For example, no mesh vs mesh collision
        return
    }

    if b3GetRegister(typeA, typeB).pointee.primary == false {
        // flip order
        b3CreateContact(world, shapeB, shapeA, childIndex)
        return
    }

    let bodyA = b3Array_Get(world.pointee.bodies, shapeA.pointee.bodyId)
    let bodyB = b3Array_Get(world.pointee.bodies, shapeB.pointee.bodyId)

    B3_ASSERT(bodyA.pointee.setIndex != b3_disabledSet && bodyB.pointee.setIndex != b3_disabledSet)
    B3_ASSERT(bodyA.pointee.setIndex != b3_staticSet || bodyB.pointee.setIndex != b3_staticSet)

    let setIndex: Int32
    if bodyA.pointee.setIndex == b3_awakeSet || bodyB.pointee.setIndex == b3_awakeSet {
        setIndex = b3_awakeSet
    } else {
        // sleeping and non-touching contacts live in the disabled set
        // later if this set is found to be touching then the sleeping
        // islands will be linked and the contact moved to the merged island

        // This is possible if a shape moves slightly then falls asleep
        setIndex = b3_disabledSet
    }

    let set = b3GetFixedSolverSet(world, setIndex)

    // Create contact key and contact
    let contactId = b3AllocId(&world.pointee.contactIdPool)
    if contactId == world.pointee.contacts.count {
        let emptyContact = b3Contact()
        b3Array_Push(&world.pointee.contacts, emptyContact)
    }

    let shapeIdA = shapeA.pointee.id
    let shapeIdB = shapeB.pointee.id

    let contact = b3Array_Get(world.pointee.contacts, contactId)
    let generation = contact.pointee.generation
    contact.pointee = b3Contact()
    contact.pointee.contactId = contactId
    contact.pointee.generation = generation &+ 1
    contact.pointee.setIndex = setIndex
    contact.pointee.colorIndex = B3_NULL_INDEX
    contact.pointee.localIndex = set.pointee.contactIndices.count
    contact.pointee.islandId = B3_NULL_INDEX
    contact.pointee.islandIndex = B3_NULL_INDEX
    contact.pointee.shapeIdA = shapeIdA
    contact.pointee.shapeIdB = shapeIdB
    contact.pointee.childIndex = childIndex
    contact.pointee.encodedBodySimA = b3EncodeBodySimIndex(bodyA)
    contact.pointee.encodedBodySimB = b3EncodeBodySimIndex(bodyB)

    if shapeA.pointee.type == b3_meshShape || shapeA.pointee.type == b3_heightShape {
        contact.pointee.flags |= b3_simMeshContact
    } else if shapeA.pointee.type == b3_compoundShape {
        let child = b3GetCompoundChild(shapeA.pointee.compound!, childIndex)
        if child.type == b3_meshShape {
            contact.pointee.flags |= b3_simMeshContact
        }
    }

    // todo impose these restrictions to make life easier
    B3_ASSERT(shapeB.pointee.type == b3_sphereShape || shapeB.pointee.type == b3_capsuleShape || shapeB.pointee.type == b3_hullShape)
    // B3_ASSERT( bodyB->type != b3_staticBody );

    // Is either body static?
    // Note: it is possible to have a dynamic mesh collide with a static convex shape. Maybe I should disallow this.
    if bodyA.pointee.type == b3_staticBody || bodyB.pointee.type == b3_staticBody {
        contact.pointee.flags |= b3_contactStaticFlag
    }

    B3_ASSERT(shapeA.pointee.sensorIndex == B3_NULL_INDEX && shapeB.pointee.sensorIndex == B3_NULL_INDEX)

    if b3HasShapeFlag(shapeA, b3_enableContactEvents) || b3HasShapeFlag(shapeB, b3_enableContactEvents) {
        contact.pointee.flags |= b3_contactEnableContactEvents
    }

    if b3HasShapeFlag(shapeA, b3_enableSpeculative) && b3HasShapeFlag(shapeB, b3_enableSpeculative) {
        contact.pointee.flags |= b3_enableSpeculativePoints
    }

    // Disabling speculative collision also disables recycling.
    if (bodyA.pointee.flags & b3_enableContactRecycling) != 0 && (bodyB.pointee.flags & b3_enableContactRecycling) != 0
        && (contact.pointee.flags & b3_enableSpeculativePoints) != 0
    {
        contact.pointee.flags |= b3_contactRecycleFlag
    }

    let edges = b3GetContactEdges(contact)

    // Connect to body A
    do {
        edges[0].bodyId = shapeA.pointee.bodyId
        edges[0].prevKey = B3_NULL_INDEX
        edges[0].nextKey = bodyA.pointee.headContactKey

        let keyA = (contactId << 1) | 0
        let headContactKey = bodyA.pointee.headContactKey
        if headContactKey != B3_NULL_INDEX {
            let headContact = b3Array_Get(world.pointee.contacts, headContactKey >> 1)
            b3GetContactEdges(headContact)[Int(headContactKey & 1)].prevKey = keyA
        }
        bodyA.pointee.headContactKey = keyA
        bodyA.pointee.contactCount += 1
    }

    // Connect to body B
    do {
        edges[1].bodyId = shapeB.pointee.bodyId
        edges[1].prevKey = B3_NULL_INDEX
        edges[1].nextKey = bodyB.pointee.headContactKey

        let keyB = (contactId << 1) | 1
        let headContactKey = bodyB.pointee.headContactKey
        if bodyB.pointee.headContactKey != B3_NULL_INDEX {
            let headContact = b3Array_Get(world.pointee.contacts, headContactKey >> 1)
            b3GetContactEdges(headContact)[Int(headContactKey & 1)].prevKey = keyB
        }
        bodyB.pointee.headContactKey = keyB
        bodyB.pointee.contactCount += 1
    }

    // Add to pair set for fast lookup
    let pairKey = b3ShapePairKey(shapeIdA, shapeIdB, childIndex)
    _ = b3AddKey(&world.pointee.broadPhase.pairSet, pairKey)

    // Contacts are created as non-touching. Later if they are found to be touching
    // they will link islands and be moved into the constraint graph.
    b3Array_Push(&set.pointee.contactIndices, contactId)

    var radiusA: Float = 0.0
    if typeA == b3_sphereShape {
        radiusA = shapeA.pointee.sphere.radius
    } else if typeA == b3_capsuleShape {
        radiusA = shapeA.pointee.capsule.radius
    }

    var radiusB: Float = 0.0
    if typeB == b3_sphereShape {
        radiusB = shapeB.pointee.sphere.radius
    } else if typeB == b3_capsuleShape {
        radiusB = shapeB.pointee.capsule.radius
    }

    let maxRadius = b3MaxFloat(radiusA, radiusB)

    // Assuming the rolling resistance doesn't change
    contact.pointee.rollingResistance =
        b3MaxFloat(b3GetShapeMaterials(shapeA)[0].rollingResistance, b3GetShapeMaterials(shapeB)[0].rollingResistance) * maxRadius

    if b3HasShapeFlag(shapeA, b3_enablePreSolveEvents) || b3HasShapeFlag(shapeB, b3_enablePreSolveEvents) {
        contact.pointee.flags |= b3_simEnablePreSolveEvents
    }
}

// A contact is destroyed when:
// - broad-phase proxies stop overlapping
// - a body is destroyed
// - a body is disabled
// - a body changes type from dynamic to kinematic or static
// - a shape is destroyed
// - contact filtering is modified
func b3DestroyContact(_ world: UnsafeMutablePointer<b3World>, _ contact: UnsafeMutablePointer<b3Contact>, _ wakeBodies: Bool) {
    // Remove pair from set
    let pairKey = b3ShapePairKey(contact.pointee.shapeIdA, contact.pointee.shapeIdB, contact.pointee.childIndex)
    _ = b3RemoveKey(&world.pointee.broadPhase.pairSet, pairKey)

    b3FreeManifolds(world, contact.pointee.manifolds, contact.pointee.manifoldCount)
    contact.pointee.manifolds = nil
    contact.pointee.manifoldCount = 0

    let edgeA = b3GetContactEdges(contact) + 0
    let edgeB = b3GetContactEdges(contact) + 1

    let bodyIdA = edgeA.pointee.bodyId
    let bodyIdB = edgeB.pointee.bodyId
    let bodyA = b3Array_Get(world.pointee.bodies, bodyIdA)
    let bodyB = b3Array_Get(world.pointee.bodies, bodyIdB)

    let flags = contact.pointee.flags
    let touching = (flags & b3_contactTouchingFlag) != 0

    // End touch event
    if touching && (flags & b3_contactEnableContactEvents) != 0 {
        let worldId = world.pointee.worldId
        let shapeA = b3Array_Get(world.pointee.shapes, contact.pointee.shapeIdA)
        let shapeB = b3Array_Get(world.pointee.shapes, contact.pointee.shapeIdB)
        let shapeIdA = b3ShapeId(index1: shapeA.pointee.id + 1, world0: worldId, generation: shapeA.pointee.generation)
        let shapeIdB = b3ShapeId(index1: shapeB.pointee.id + 1, world0: worldId, generation: shapeB.pointee.generation)

        let contactId = b3ContactId(
            index1: contact.pointee.contactId + 1,
            world0: world.pointee.worldId,
            padding: 0,
            generation: contact.pointee.generation
        )

        let event = b3ContactEndTouchEvent(
            shapeIdA: shapeIdA,
            shapeIdB: shapeIdB,
            contactId: contactId
        )

        let endEvents = UnsafeMutableRawPointer(b3Address(of: &world.pointee.contactEndEvents.storage))
            .assumingMemoryBound(to: b3Array<b3ContactEndTouchEvent>.self) + Int(world.pointee.endEventArrayIndex)
        b3Array_Push(&endEvents.pointee, event)
    }

    // Remove from body A
    if edgeA.pointee.prevKey != B3_NULL_INDEX {
        let prevContact = b3Array_Get(world.pointee.contacts, edgeA.pointee.prevKey >> 1)
        let prevEdge = b3GetContactEdges(prevContact) + Int(edgeA.pointee.prevKey & 1)
        prevEdge.pointee.nextKey = edgeA.pointee.nextKey
    }

    if edgeA.pointee.nextKey != B3_NULL_INDEX {
        let nextContact = b3Array_Get(world.pointee.contacts, edgeA.pointee.nextKey >> 1)
        let nextEdge = b3GetContactEdges(nextContact) + Int(edgeA.pointee.nextKey & 1)
        nextEdge.pointee.prevKey = edgeA.pointee.prevKey
    }

    let contactId = contact.pointee.contactId

    let edgeKeyA = (contactId << 1) | 0
    if bodyA.pointee.headContactKey == edgeKeyA {
        bodyA.pointee.headContactKey = edgeA.pointee.nextKey
    }

    bodyA.pointee.contactCount -= 1

    // Remove from body B
    if edgeB.pointee.prevKey != B3_NULL_INDEX {
        let prevContact = b3Array_Get(world.pointee.contacts, edgeB.pointee.prevKey >> 1)
        let prevEdge = b3GetContactEdges(prevContact) + Int(edgeB.pointee.prevKey & 1)
        prevEdge.pointee.nextKey = edgeB.pointee.nextKey
    }

    if edgeB.pointee.nextKey != B3_NULL_INDEX {
        let nextContact = b3Array_Get(world.pointee.contacts, edgeB.pointee.nextKey >> 1)
        let nextEdge = b3GetContactEdges(nextContact) + Int(edgeB.pointee.nextKey & 1)
        nextEdge.pointee.prevKey = edgeB.pointee.prevKey
    }

    let edgeKeyB = (contactId << 1) | 1
    if bodyB.pointee.headContactKey == edgeKeyB {
        bodyB.pointee.headContactKey = edgeB.pointee.nextKey
    }

    bodyB.pointee.contactCount -= 1

    if (contact.pointee.flags & b3_simMeshContact) != 0 {
        b3Array_Destroy(&contact.meshContact.pointee.triangleCache)
    }

    // Remove contact from the array that owns it
    if contact.pointee.islandId != B3_NULL_INDEX {
        b3UnlinkContact(world, contact)
    }

    if contact.pointee.colorIndex != B3_NULL_INDEX {
        // contact is an active constraint
        B3_ASSERT(contact.pointee.setIndex == b3_awakeSet)
        let meshContact = (contact.pointee.flags & b3_simMeshContact) != 0
        b3RemoveContactFromGraph(world, bodyIdA, bodyIdB, contact.pointee.colorIndex, contact.pointee.localIndex, meshContact)
    } else {
        // contact is non-touching or is sleeping or is a sensor
        B3_ASSERT(contact.pointee.setIndex != b3_awakeSet || (contact.pointee.flags & b3_contactTouchingFlag) == 0)
        let set = b3GetSolverSet(world, contact.pointee.setIndex)

        let localIndex = contact.pointee.localIndex
        let movedIndex = b3Array_RemoveSwap(&set.pointee.contactIndices, localIndex)
        if movedIndex != B3_NULL_INDEX {
            let movedContactIndex = set.pointee.contactIndices.data![Int(localIndex)]
            let movedContact = b3Array_Get(world.pointee.contacts, movedContactIndex)
            movedContact.pointee.localIndex = localIndex
        }
    }

    // Free contact and id (preserve generation)
    contact.pointee.contactId = B3_NULL_INDEX
    contact.pointee.setIndex = B3_NULL_INDEX
    contact.pointee.colorIndex = B3_NULL_INDEX
    contact.pointee.localIndex = B3_NULL_INDEX
    b3FreeId(&world.pointee.contactIdPool, contactId)

    if wakeBodies && touching {
        _ = b3WakeBody(world, bodyA)
        _ = b3WakeBody(world, bodyB)
    }
}

// MARK: The narrow phase

private func b3ComputeConvexManifold(
    _ world: UnsafeMutablePointer<b3World>, _ workerIndex: Int32, _ contact: UnsafeMutablePointer<b3Contact>,
    _ shapeA: UnsafePointer<b3Shape>, _ xfA: b3WorldTransform, _ shapeB: UnsafePointer<b3Shape>, _ xfB: b3WorldTransform,
    _ arena: b3Arena
) -> Bool {
    var arena = arena

    let typeA = shapeA.pointee.type
    let typeB = shapeB.pointee.type

    let cache = b3Address(of: &contact.convexContact.pointee.cache)

    let pointCapacity = B3_MAX_MANIFOLD_POINTS
    let pointBuffer = b3Bump(&arena, pointCapacity, b3LocalManifoldPoint.self)

    var geomManifold = b3LocalManifold()
    geomManifold.points = pointBuffer

    let transformBtoA = b3InvMulWorldTransforms(xfA, xfB)

    if typeA == b3_sphereShape {
        B3_ASSERT(typeB == b3_sphereShape)
        b3CollideSpheres(&geomManifold, pointCapacity, shapeA.pointee.sphere, shapeB.pointee.sphere, transformBtoA)
    } else if typeA == b3_capsuleShape {
        if typeB == b3_sphereShape {
            b3CollideCapsuleAndSphere(&geomManifold, pointCapacity, shapeA.pointee.capsule, shapeB.pointee.sphere, transformBtoA)
        } else {
            B3_ASSERT(typeB == b3_capsuleShape)
            b3CollideCapsules(&geomManifold, pointCapacity, shapeA.pointee.capsule, shapeB.pointee.capsule, transformBtoA)
        }
    } else {
        B3_ASSERT(typeA == b3_hullShape)

        if typeB == b3_sphereShape {
            b3CollideHullAndSphere(
                &geomManifold, pointCapacity, shapeA.pointee.hull!, shapeB.pointee.sphere, transformBtoA, &cache.pointee.simplexCache
            )
        } else if typeB == b3_capsuleShape {
            b3CollideHullAndCapsule(
                &geomManifold, pointCapacity, shapeA.pointee.hull!, shapeB.pointee.capsule, transformBtoA, &cache.pointee.simplexCache
            )
        } else {
            B3_ASSERT(typeB == b3_hullShape)
            b3CollideHullsAtWidth(
                &geomManifold, pointCapacity, shapeA.pointee.hull!, shapeB.pointee.hull!, transformBtoA, &cache.pointee.satCache,
                world.pointee.simdWidth
            )
            let taskContext = world.pointee.taskContexts.data! + Int(workerIndex)
            taskContext.pointee.satCallCount += 1
            taskContext.pointee.satCacheHitCount += Int32(cache.pointee.satCache.hit)
        }
    }

    if geomManifold.pointCount == 0 {
        if contact.pointee.manifoldCount > 0 {
            b3FreeManifolds(world, contact.pointee.manifolds, contact.pointee.manifoldCount)
            contact.pointee.manifolds = nil
            contact.pointee.manifoldCount = 0
        }

        return false
    }

    var oldPoints = FixedArray4(repeating: b3ManifoldPoint())
    var oldCount: Int32 = 0

    if contact.pointee.manifoldCount == 0 {
        contact.pointee.manifolds = b3AllocateManifolds(world, 1)
        contact.pointee.manifoldCount = 1
    } else {
        oldCount = contact.pointee.manifolds![0].pointCount
        for i in 0 ..< Int(oldCount) {
            oldPoints[i] = contact.pointee.manifolds![0].points[i]
        }
    }

    let manifold = contact.pointee.manifolds!
    B3_ASSERT(0 < geomManifold.pointCount && geomManifold.pointCount <= B3_MAX_MANIFOLD_POINTS)
    manifold.pointee.pointCount = geomManifold.pointCount

    let matrixA = b3MakeMatrixFromQuat(xfA.q)
    manifold.pointee.normal = b3MulMV(matrixA, geomManifold.normal)

    let points = UnsafeMutableRawPointer(b3Address(of: &manifold.pointee.points.storage)).assumingMemoryBound(to: b3ManifoldPoint.self)

    // Store point data in contact
    for i in 0 ..< Int(geomManifold.pointCount) {
        let source = geomManifold.points! + i
        let target = points + i

        // Contact points are computed in frame A
        target.pointee.anchorA = b3MulMV(matrixA, source.pointee.point)
        target.pointee.anchorB = b3Add(target.pointee.anchorA, b3SubPos(xfA.p, xfB.p))
        target.pointee.separation = source.pointee.separation
        target.pointee.featureId = b3MakeFeatureId(source.pointee.pair)
        target.pointee.triangleIndex = B3_NULL_INDEX
        target.pointee.triangleFeature = UInt8(truncatingIfNeeded: b3_featureNone.rawValue)
        target.pointee.meshFlags = 0
        target.pointee.normalVelocity = 0.0
    }

    // Copy impulses from old points
    for i in 0 ..< Int(geomManifold.pointCount) {
        let pt2 = points + i
        pt2.pointee.totalNormalImpulse = 0.0
        pt2.pointee.persisted = false

        for j in 0 ..< Int(oldCount) {
            let pt1 = oldPoints[j]

            if pt2.pointee.featureId == pt1.featureId {
                pt2.pointee.normalImpulse = pt1.normalImpulse
                pt2.pointee.persisted = true

                // claimed
                oldPoints[j].featureId = UInt32.max

                break
            }
        }

        if pt2.pointee.persisted == false {
            pt2.pointee.normalImpulse = 0.0
        }
    }

    return true
}

private func b3UpdateConvexContact(
    _ world: UnsafeMutablePointer<b3World>, _ workerIndex: Int32, _ contact: UnsafeMutablePointer<b3Contact>,
    _ shapeA: UnsafeMutablePointer<b3Shape>, _ xfA: b3WorldTransform, _ shapeB: UnsafeMutablePointer<b3Shape>, _ xfB: b3WorldTransform,
    _ flip: Bool, _ arena: b3Arena
) -> Bool {
    // Compute new manifold
    var touching = b3ComputeConvexManifold(world, workerIndex, contact, shapeA, xfA, shapeB, xfB, arena)

    if touching == false {
        B3_ASSERT(contact.pointee.manifolds == nil && contact.pointee.manifoldCount == 0)
        return false
    }

    B3_ASSERT(contact.pointee.manifoldCount == 1)

    if flip {
        // Not flipping the feature ids because they just need to match and flipping is consistent.
        let manifold = contact.pointee.manifolds! + 0
        manifold.pointee.normal = b3Neg(manifold.pointee.normal)
        let pointCount = manifold.pointee.pointCount
        for i in 0 ..< Int(pointCount) {
            let anchorA = manifold.pointee.points[i].anchorA
            manifold.pointee.points[i].anchorA = manifold.pointee.points[i].anchorB
            manifold.pointee.points[i].anchorB = anchorA
        }
    }

    let materialA = b3GetShapeMaterials(shapeA)
    let materialB = b3GetShapeMaterials(shapeB)

    // Keep these updated in case the values on the shapes are modified
    contact.pointee.friction = world.pointee.frictionCallback!(
        materialA.pointee.friction, materialA.pointee.userMaterialId, materialB.pointee.friction, materialB.pointee.userMaterialId
    )
    contact.pointee.restitution = world.pointee.restitutionCallback!(
        materialA.pointee.restitution, materialA.pointee.userMaterialId, materialB.pointee.restitution, materialB.pointee.userMaterialId
    )

    if materialA.pointee.rollingResistance > 0.0 || materialB.pointee.rollingResistance > 0.0 {
        let typeA = shapeA.pointee.type
        let typeB = shapeB.pointee.type

        var radiusA: Float = 0.0
        if typeA == b3_sphereShape {
            radiusA = shapeA.pointee.sphere.radius
        } else if typeA == b3_capsuleShape {
            radiusA = shapeA.pointee.capsule.radius
        } else if typeA == b3_hullShape {
            radiusA = 0.25 * shapeA.pointee.hull!.pointee.innerRadius
        }

        var radiusB: Float = 0.0
        if typeB == b3_sphereShape {
            radiusB = shapeB.pointee.sphere.radius
        } else if typeB == b3_capsuleShape {
            radiusB = shapeB.pointee.capsule.radius
        } else if typeB == b3_hullShape {
            radiusB = 0.25 * shapeB.pointee.hull!.pointee.innerRadius
        }

        let maxRadius = b3MaxFloat(radiusA, radiusB)
        contact.pointee.rollingResistance = b3MaxFloat(materialA.pointee.rollingResistance, materialB.pointee.rollingResistance) * maxRadius
    } else {
        contact.pointee.rollingResistance = 0.0
    }

    let tangentVelocityA = b3RotateVector(xfA.q, materialA.pointee.tangentVelocity)
    let tangentVelocityB = b3RotateVector(xfB.q, materialB.pointee.tangentVelocity)
    contact.pointee.tangentVelocity = b3Sub(tangentVelocityA, tangentVelocityB)

    if let preSolveFcn = world.pointee.preSolveFcn, (contact.pointee.flags & b3_simEnablePreSolveEvents) != 0 {
        let shapeIdA = b3ShapeId(index1: shapeA.pointee.id + 1, world0: world.pointee.worldId, generation: shapeA.pointee.generation)
        let shapeIdB = b3ShapeId(index1: shapeB.pointee.id + 1, world0: world.pointee.worldId, generation: shapeB.pointee.generation)

        // this call assumes thread safety
        let point = b3OffsetPos(xfA.p, contact.pointee.manifolds![0].points[0].anchorA)
        let normal = contact.pointee.manifolds![0].normal
        touching = preSolveFcn(shapeIdA, shapeIdB, point, normal, world.pointee.preSolveContext)
        if touching == false {
            // disable contact
            b3FreeManifolds(world, contact.pointee.manifolds, contact.pointee.manifoldCount)
            contact.pointee.manifolds = nil
            contact.pointee.manifoldCount = 0

            // Invalidate recycling cache.
            contact.pointee.flags &= ~b3_relativeTransformValid
            return false
        }
    }

    if b3HasShapeFlag(shapeA, b3_enableHitEvents) || b3HasShapeFlag(shapeB, b3_enableHitEvents) {
        contact.pointee.flags |= b3_simEnableHitEvent
    } else {
        contact.pointee.flags &= ~b3_simEnableHitEvent
    }

    return true
}

// Update the contact manifold and touching status.
// Note: do not assume the shape AABBs are overlapping or are valid.
func b3UpdateContact(
    _ world: UnsafeMutablePointer<b3World>, _ workerIndex: Int32, _ contact: UnsafeMutablePointer<b3Contact>,
    _ shapeA: UnsafeMutablePointer<b3Shape>, _ localCenterA: b3Vec3, _ xfA: b3WorldTransform, _ shapeB: UnsafeMutablePointer<b3Shape>,
    _ localCenterB: b3Vec3, _ xfB: b3WorldTransform, _ isFast: Bool, _ arena: b3Arena
) -> Bool {
    var touching: Bool

    B3_ASSERT(shapeB.pointee.type != b3_compoundShape)

    if shapeA.pointee.type == b3_compoundShape {
        let childIndex = contact.pointee.childIndex
        let child = b3GetCompoundChild(shapeA.pointee.compound!, childIndex)

        // Temporary child shape to match existing function signatures
        var childShapeA = shapeA.pointee

        childShapeA.type = child.type

        // Handle child material for non-meshes.
        if child.type != b3_meshShape {
            B3_ASSERT(0 <= child.materialIndices![0] && Int32(child.materialIndices![0]) < shapeA.pointee.materialCount)
            let parentMaterials = b3GetShapeMaterials(shapeA)
            childShapeA.material = parentMaterials[Int(child.materialIndices![0])]
            childShapeA.materials = nil
            childShapeA.materialCount = 1
        }

        touching = withUnsafeMutablePointer(to: &childShapeA) { childShapeA in
            var touching: Bool
            if child.type == b3_capsuleShape {
                childShapeA.pointee.capsule = child.capsule
                if shapeB.pointee.type == b3_hullShape {
                    // Flip
                    let flip = true
                    touching = b3UpdateConvexContact(world, workerIndex, contact, shapeB, xfB, childShapeA, xfA, flip, arena)
                } else {
                    let flip = false
                    touching = b3UpdateConvexContact(world, workerIndex, contact, childShapeA, xfA, shapeB, xfB, flip, arena)
                }
            } else if child.type == b3_hullShape {
                childShapeA.pointee.hull = child.hull
                let xfChild = b3MulWorldTransforms(xfA, child.transform)
                let flip = false
                touching = b3UpdateConvexContact(world, workerIndex, contact, childShapeA, xfChild, shapeB, xfB, flip, arena)
            } else if child.type == b3_meshShape {
                childShapeA.pointee.mesh = child.mesh
                let xfChild = b3MulWorldTransforms(xfA, child.transform)

                touching = b3ComputeMeshManifolds(
                    world, workerIndex, contact, childShapeA, child.materialIndices, xfChild, shapeB, xfB, isFast, arena
                )

                if touching && (b3HasShapeFlag(shapeA, b3_enableHitEvents) || b3HasShapeFlag(shapeB, b3_enableHitEvents)) {
                    contact.pointee.flags |= b3_simEnableHitEvent
                } else {
                    contact.pointee.flags &= ~b3_simEnableHitEvent
                }

                B3_ASSERT(
                    (touching == true && contact.pointee.manifoldCount > 0) || (touching == false && contact.pointee.manifoldCount == 0)
                )
            } else {
                B3_ASSERT(child.type == b3_sphereShape)

                childShapeA.pointee.sphere = child.sphere
                if shapeB.pointee.type == b3_capsuleShape || shapeB.pointee.type == b3_hullShape {
                    // Flip
                    let flip = true
                    touching = b3UpdateConvexContact(world, workerIndex, contact, shapeB, xfB, childShapeA, xfA, flip, arena)
                } else {
                    let flip = false
                    touching = b3UpdateConvexContact(world, workerIndex, contact, childShapeA, xfA, shapeB, xfB, flip, arena)
                }
            }
            return touching
        }

        // The anchor is relative to the child origin but oriented in world space.
        // Offset the anchor to be relative to the compound origin.
        let manifoldCount = contact.pointee.manifoldCount
        let offset = b3RotateVector(xfA.q, child.transform.p)
        for i in 0 ..< Int(manifoldCount) {
            let manifold = contact.pointee.manifolds! + i
            let pointCount = manifold.pointee.pointCount
            for j in 0 ..< Int(pointCount) {
                manifold.pointee.points[j].anchorA = b3Add(manifold.pointee.points[j].anchorA, offset)
            }
        }
    } else if shapeA.pointee.type == b3_meshShape || shapeA.pointee.type == b3_heightShape {
        // Does this contact touch a mesh or height-field?

        // Compute mesh manifolds
        touching = b3ComputeMeshManifolds(world, workerIndex, contact, shapeA, nil, xfA, shapeB, xfB, isFast, arena)

        if touching && (b3HasShapeFlag(shapeA, b3_enableHitEvents) || b3HasShapeFlag(shapeB, b3_enableHitEvents)) {
            contact.pointee.flags |= b3_simEnableHitEvent
        } else {
            contact.pointee.flags &= ~b3_simEnableHitEvent
        }

        B3_ASSERT((touching == true && contact.pointee.manifoldCount > 0) || (touching == false && contact.pointee.manifoldCount == 0))
    } else {
        // Convex-vs-convex
        let flip = false
        touching = b3UpdateConvexContact(world, workerIndex, contact, shapeA, xfA, shapeB, xfB, flip, arena)
    }

    if touching {
        let centerA = b3RotateVector(xfA.q, localCenterA)
        let centerB = b3RotateVector(xfB.q, localCenterB)

        // Adjust anchors to be relative to center of mass
        for i in 0 ..< Int(contact.pointee.manifoldCount) {
            let manifold = contact.pointee.manifolds! + i
            for j in 0 ..< Int(manifold.pointee.pointCount) {
                manifold.pointee.points[j].anchorA = b3Sub(manifold.pointee.points[j].anchorA, centerA)
                manifold.pointee.points[j].anchorB = b3Sub(manifold.pointee.points[j].anchorB, centerB)
            }
        }

        contact.pointee.flags |= b3_simTouchingFlag
    } else {
        contact.pointee.flags &= ~b3_simTouchingFlag
    }

    return touching
}
