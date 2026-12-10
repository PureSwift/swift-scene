//
//  Body.swift
//  Physics3D
//
//  Box3D's body.c, its internal functions: lines 1-375 (the body lookups,
//  flags, islands, b3CreateBody, waking, b3DestroyBody), 849-1078 (the
//  inertia updates and b3UpdateBodyMassData) and 2559-2601
//  (b3ShouldBodiesCollide). The public b3Body_* functions are in
//  Body+API.swift. SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  Recording (`B3_REC*`) is left out, as everywhere in the port.
//

/// Get a validated body from a world using an id.
func b3GetBodyFullId(_ world: UnsafeMutablePointer<b3World>, _ bodyId: b3BodyId) -> UnsafeMutablePointer<b3Body> {
    B3_ASSERT(b3Body_IsValid(bodyId))

    // id index starts at one so that zero can represent null
    return b3Array_Get(world.pointee.bodies, bodyId.index1 - 1)
}

func b3GetBodyTransformQuick(_ world: UnsafeMutablePointer<b3World>, _ body: UnsafeMutablePointer<b3Body>) -> b3WorldTransform {
    let set = b3GetSolverSet(world, body.pointee.setIndex)
    let bodySim = b3Array_Get(set.pointee.bodySims, body.pointee.localIndex)
    return bodySim.pointee.transform
}

func b3GetBodyTransform(_ world: UnsafeMutablePointer<b3World>, _ bodyId: Int32) -> b3WorldTransform {
    let body = b3Array_Get(world.pointee.bodies, bodyId)
    return b3GetBodyTransformQuick(world, body)
}

/// Create a b3BodyId from a raw id.
func b3MakeBodyId(_ world: UnsafeMutablePointer<b3World>, _ bodyId: Int32) -> b3BodyId {
    let body = b3Array_Get(world.pointee.bodies, bodyId)
    return b3BodyId(index1: bodyId + 1, world0: world.pointee.worldId, generation: body.pointee.generation)
}

func b3GetBodySim(_ world: UnsafeMutablePointer<b3World>, _ body: UnsafeMutablePointer<b3Body>) -> UnsafeMutablePointer<b3BodySim> {
    let set = b3GetSolverSet(world, body.pointee.setIndex)
    let bodySim = b3Array_Get(set.pointee.bodySims, body.pointee.localIndex)
    return bodySim
}

/// The body's state, nil unless the body is awake.
func b3GetBodyState(_ world: UnsafeMutablePointer<b3World>, _ body: UnsafeMutablePointer<b3Body>) -> UnsafeMutablePointer<b3BodyState>? {
    if body.pointee.setIndex == b3_awakeSet {
        let set = b3GetSolverSet(world, b3_awakeSet)
        return b3Array_Get(set.pointee.bodyStates, body.pointee.localIndex)
    }

    return nil
}

/// Refresh the body sim index on the contacts of a body.
func b3RefreshBodyContactIndices(_ world: UnsafeMutablePointer<b3World>, _ body: UnsafeMutablePointer<b3Body>) {
    let encodedBodySimIndex = b3EncodeBodySimIndex(body)

    var contactKey = body.pointee.headContactKey
    while contactKey != B3_NULL_INDEX {
        let edgeIndex = contactKey & 1
        let contactId = contactKey >> 1

        let contact = b3Array_Get(world.pointee.contacts, contactId)
        contactKey = contact.pointee.edges[Int(edgeIndex)].nextKey

        if edgeIndex == 0 {
            contact.pointee.encodedBodySimA = encodedBodySimIndex
        } else {
            contact.pointee.encodedBodySimB = encodedBodySimIndex
        }
    }
}

/// Sync the body flags when something external changes them.
func b3SyncBodyFlags(_ world: UnsafeMutablePointer<b3World>, _ body: UnsafeMutablePointer<b3Body>) {
    let bodySim = b3GetBodySim(world, body)

    // Preserve the sim only flags: fast for contact recycling, time of impact for debug draw.
    bodySim.pointee.flags = (bodySim.pointee.flags & (b3_isFast | b3_hadTimeOfImpact)) | (body.pointee.flags & ~b3_bodyTransientFlags)

    if let bodyState = b3GetBodyState(world, body) {
        bodyState.pointee.flags = body.pointee.flags & ~b3_bodyTransientFlags
    }
}

/// Static in body.c; internal because Body+API.swift calls it.
func b3CreateIslandForBody(_ world: UnsafeMutablePointer<b3World>, _ setIndex: Int32, _ body: UnsafeMutablePointer<b3Body>) {
    B3_ASSERT(body.pointee.islandId == B3_NULL_INDEX)
    B3_ASSERT(setIndex != b3_disabledSet)

    let island = b3CreateIsland(world, setIndex)
    b3Array_Push(&island.pointee.bodies, body.pointee.id)
    body.pointee.islandId = island.pointee.islandId
    body.pointee.islandIndex = 0

    b3ValidateIsland(world, island.pointee.islandId)
}

/// Static in body.c; internal because Body+API.swift calls it.
func b3RemoveBodyFromIsland(_ world: UnsafeMutablePointer<b3World>, _ body: UnsafeMutablePointer<b3Body>) {
    if body.pointee.islandId == B3_NULL_INDEX {
        B3_ASSERT(body.pointee.islandIndex == B3_NULL_INDEX)
        return
    }

    let islandId = body.pointee.islandId
    let island = b3Array_Get(world.pointee.islands, islandId)
    do {
        let localIndex = body.pointee.islandIndex
        let movedBodyId = island.pointee.bodies[island.pointee.bodies.count - 1]
        island.pointee.bodies[localIndex] = movedBodyId
        B3_VALIDATE(world.pointee.bodies[movedBodyId].islandIndex == island.pointee.bodies.count - 1)
        world.pointee.bodies.data![Int(movedBodyId)].islandIndex = localIndex
        island.pointee.bodies.count -= 1
    }

    if island.pointee.bodies.count == 0 {
        // Destroy empty island
        B3_ASSERT(island.pointee.contacts.count == 0)
        B3_ASSERT(island.pointee.joints.count == 0)

        // Free the island
        b3DestroyIsland(world, island.pointee.islandId)
    } else {
        b3ValidateIsland(world, islandId)
    }

    body.pointee.islandId = B3_NULL_INDEX
    body.pointee.islandIndex = B3_NULL_INDEX
}

/// Static in body.c; internal because Body+API.swift calls it.
func b3DestroyBodyContacts(_ world: UnsafeMutablePointer<b3World>, _ body: UnsafeMutablePointer<b3Body>, _ wakeBodies: Bool) {
    // Destroy the attached contacts
    var edgeKey = body.pointee.headContactKey
    while edgeKey != B3_NULL_INDEX {
        let contactId = edgeKey >> 1
        let edgeIndex = edgeKey & 1

        let contact = b3Array_Get(world.pointee.contacts, contactId)
        edgeKey = contact.pointee.edges[Int(edgeIndex)].nextKey
        b3DestroyContact(world, contact, wakeBodies)
    }

    b3ValidateSolverSets(world)
}

public func b3CreateBody(_ worldId: b3WorldId, _ def: b3BodyDef) -> b3BodyId {
    B3_CHECK_DEF(def.internalValue)
    guard B3_CHECK_INPUT(b3IsValidPosition(def.position)) else { return b3_nullBodyId }
    guard B3_CHECK_INPUT(b3IsValidQuat(def.rotation)) else { return b3_nullBodyId }
    guard B3_CHECK_INPUT(b3IsValidVec3(def.linearVelocity)) else { return b3_nullBodyId }
    guard B3_CHECK_INPUT(b3IsValidVec3(def.angularVelocity)) else { return b3_nullBodyId }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.linearDamping) && def.linearDamping >= 0.0) else { return b3_nullBodyId }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.angularDamping) && def.angularDamping >= 0.0) else { return b3_nullBodyId }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.sleepThreshold) && def.sleepThreshold >= 0.0) else { return b3_nullBodyId }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.safetyFactor) && def.safetyFactor >= 0.0) else { return b3_nullBodyId }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.gravityScale)) else { return b3_nullBodyId }

    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return b3_nullBodyId
    }

    world.pointee.locked = true

    let isAwake = (def.isAwake || def.enableSleep == false) && def.isEnabled

    // determine the solver set
    let setId: Int32
    if def.isEnabled == false {
        // any body type can be disabled
        setId = b3_disabledSet
    } else if def.type == b3_staticBody {
        setId = b3_staticSet
    } else if isAwake == true {
        setId = b3_awakeSet
    } else {
        // new set for a sleeping body in its own island
        setId = b3AllocId(&world.pointee.solverSetIdPool)
        if setId == b3GetSolverSetCount(world) {
            // Create a zero initialized solver set. All sub-arrays are also zero initialized.
            b3Array_Push(&world.pointee.sleepingSets, b3SolverSet())
        } else {
            B3_ASSERT(b3GetSolverSet(world, setId).pointee.setIndex == B3_NULL_INDEX)
        }

        b3GetSolverSet(world, setId).pointee.setIndex = setId
    }

    B3_ASSERT(0 <= setId && setId < b3GetSolverSetCount(world))

    let bodyId = b3AllocId(&world.pointee.bodyIdPool)

    let set = b3GetSolverSet(world, setId)
    let bodySim = b3Array_Emplace(&set.pointee.bodySims)
    bodySim.initialize(to: b3BodySim())
    bodySim.pointee.transform.p = def.position
    bodySim.pointee.transform.q = def.rotation
    bodySim.pointee.center = def.position
    bodySim.pointee.rotation0 = bodySim.pointee.transform.q
    bodySim.pointee.center0 = bodySim.pointee.center
    bodySim.pointee.localCenter = b3Vec3_zero
    bodySim.pointee.force = b3Vec3_zero
    bodySim.pointee.torque = b3Vec3_zero
    bodySim.pointee.invMass = 0.0
    bodySim.pointee.inertia = b3Mat3_zero
    bodySim.pointee.invInertiaLocal = b3Mat3_zero
    bodySim.pointee.minExtent = B3_HUGE
    bodySim.pointee.maxExtent = b3Vec3_zero
    bodySim.pointee.linearDamping = def.linearDamping
    bodySim.pointee.angularDamping = def.angularDamping
    bodySim.pointee.gravityScale = def.gravityScale
    bodySim.pointee.bodyId = bodyId
    bodySim.pointee.flags = def.fixedRotation ? b3_fixedRotation : 0
    bodySim.pointee.flags |= def.isBullet ? b3_isBullet : 0
    bodySim.pointee.flags |= def.allowFastRotation ? b3_allowFastRotation : 0
    bodySim.pointee.flags |= def.type == b3_dynamicBody ? b3_dynamicFlag : 0
    bodySim.pointee.flags |= def.enableSleep ? b3_enableSleep : 0
    bodySim.pointee.flags |= def.enableContactRecycling ? b3_enableContactRecycling : 0

    if setId == b3_awakeSet {
        let bodyState = b3Array_Emplace(&set.pointee.bodyStates)

        bodyState.initialize(to: b3BodyState())
        bodyState.pointee.linearVelocity = def.linearVelocity
        bodyState.pointee.angularVelocity = def.fixedRotation ? b3Vec3_zero : def.angularVelocity
        bodyState.pointee.deltaRotation = b3Quat_identity
        bodyState.pointee.flags = bodySim.pointee.flags
    }

    if bodyId == world.pointee.bodies.count {
        b3Array_Push(&world.pointee.bodies, b3Body())
    } else {
        B3_ASSERT(world.pointee.bodies[bodyId].id == B3_NULL_INDEX)
    }

    let body = b3Array_Get(world.pointee.bodies, bodyId)
    body.pointee.userData = def.userData
    body.pointee.setIndex = setId
    body.pointee.localIndex = set.pointee.bodySims.count - 1
    body.pointee.generation &+= 1
    body.pointee.headShapeId = B3_NULL_INDEX
    body.pointee.shapeCount = 0
    body.pointee.headChainId = B3_NULL_INDEX
    body.pointee.headContactKey = B3_NULL_INDEX
    body.pointee.contactCount = 0
    body.pointee.headJointKey = B3_NULL_INDEX
    body.pointee.jointCount = 0
    body.pointee.islandId = B3_NULL_INDEX
    body.pointee.islandIndex = B3_NULL_INDEX
    body.pointee.bodyMoveIndex = B3_NULL_INDEX
    body.pointee.id = bodyId
    body.pointee.sleepThreshold = def.sleepThreshold
    body.pointee.sleepTime = 0.0
    body.pointee.sleepVelocity = 0.0
    body.pointee.safetyFactor = def.safetyFactor
    body.pointee.mass = 0.0
    body.pointee.nameId = b3AddName(&world.pointee.names, def.name)
    body.pointee.type = def.type
    body.pointee.flags = bodySim.pointee.flags

    // dynamic and kinematic bodies that are enabled need a island
    if setId >= b3_awakeSet {
        b3CreateIslandForBody(world, setId, body)
    }

    b3ValidateSolverSets(world)

    let id = b3BodyId(index1: bodyId + 1, world0: world.pointee.worldId, generation: body.pointee.generation)

    world.pointee.locked = false

    return id
}

func b3IsBodyAwake(_ world: UnsafeMutablePointer<b3World>, _ body: UnsafeMutablePointer<b3Body>) -> Bool {
    _ = world
    return body.pointee.setIndex == b3_awakeSet
}

/// Careful calling this because it can invalidate body, state, joint, and contact pointers.
@discardableResult
func b3WakeBody(_ world: UnsafeMutablePointer<b3World>, _ body: UnsafeMutablePointer<b3Body>) -> Bool {
    if body.pointee.setIndex >= b3_firstSleepingSet {
        b3WakeSolverSet(world, body.pointee.setIndex)
        b3ValidateSolverSets(world)
        return true
    }

    return false
}

@discardableResult
func b3WakeBodyWithLock(_ world: UnsafeMutablePointer<b3World>, _ body: UnsafeMutablePointer<b3Body>) -> Bool {
    B3_ASSERT(world.pointee.locked == false)
    world.pointee.locked = true
    let woke = b3WakeBody(world, body)
    world.pointee.locked = false
    return woke
}

public func b3DestroyBody(_ bodyId: b3BodyId) {
    guard let world = b3GetUnlockedWorld(Int32(bodyId.world0)) else {
        return
    }

    world.pointee.locked = true

    let body = b3GetBodyFullId(world, bodyId)

    // Wake bodies attached to this body, even if this body is static.
    let wakeBodies = true

    // Destroy the attached joints
    var edgeKey = body.pointee.headJointKey
    while edgeKey != B3_NULL_INDEX {
        let jointId = edgeKey >> 1
        let edgeIndex = edgeKey & 1

        let joint = b3Array_Get(world.pointee.joints, jointId)
        edgeKey = joint.pointee.edges[Int(edgeIndex)].nextKey

        // Careful because this modifies the list being traversed
        b3DestroyJointInternal(world, joint, wakeBodies)
    }

    // Destroy all contacts attached to this body.
    b3DestroyBodyContacts(world, body, wakeBodies)

    // Destroy the attached shapes and their broad-phase proxies.
    var shapeId = body.pointee.headShapeId
    while shapeId != B3_NULL_INDEX {
        let shape = b3Array_Get(world.pointee.shapes, shapeId)

        if shape.pointee.type == b3_compoundShape {
            B3_ASSERT(world.pointee.compoundShapeCount > 0)
            world.pointee.compoundShapeCount -= 1
        }

        if shape.pointee.sensorIndex != B3_NULL_INDEX {
            b3DestroySensor(world, shape)
        }

        b3DestroyShapeProxy(shape, &world.pointee.broadPhase)

        b3DestroyShapeAllocations(world, shape)

        // Return shape to free list.
        b3FreeId(&world.pointee.shapeIdPool, shapeId)
        shape.pointee.id = B3_NULL_INDEX

        shapeId = shape.pointee.nextShapeId
    }

    b3RemoveBodyFromIsland(world, body)

    // Remove body sim from solver set that owns it
    let set = b3GetSolverSet(world, body.pointee.setIndex)
    let movedIndex = b3Array_RemoveSwap(&set.pointee.bodySims, body.pointee.localIndex)
    if movedIndex != B3_NULL_INDEX {
        // Fix moved body index
        let movedSim = set.pointee.bodySims.data! + Int(body.pointee.localIndex)
        let movedId = movedSim.pointee.bodyId
        let movedBody = b3Array_Get(world.pointee.bodies, movedId)
        B3_ASSERT(movedBody.pointee.localIndex == movedIndex)
        movedBody.pointee.localIndex = body.pointee.localIndex
        b3RefreshBodyContactIndices(world, movedBody)
    }

    // Remove body state from awake set
    if body.pointee.setIndex == b3_awakeSet {
        let result = b3Array_RemoveSwap(&set.pointee.bodyStates, body.pointee.localIndex)
        B3_ASSERT(result == movedIndex)
        _ = result
    } else if set.pointee.setIndex >= b3_firstSleepingSet && set.pointee.bodySims.count == 0 {
        // Remove solver set if it's now an orphan.
        b3DestroySolverSet(world, set.pointee.setIndex)
    }

    // Free body and id (preserve body revision)
    b3FreeId(&world.pointee.bodyIdPool, body.pointee.id)

    body.pointee.setIndex = B3_NULL_INDEX
    body.pointee.localIndex = B3_NULL_INDEX
    body.pointee.id = B3_NULL_INDEX

    b3ValidateSolverSets(world)

    world.pointee.locked = false
}

// MARK: Mass

/// This computes the deviation of the principal inertia values without computing eigenvalues.
/// It computes:
/// ((I1 - I2)^2 + (I1 - I3)^2 + (I2 - I3)^2) / (I1^2 + I2^2 + I3^2)
/// https://en.wikipedia.org/wiki/Cauchy_stress_tensor#Stress_deviator_tensor
///
/// Static in body.c; internal so the tests can check it against a copy of C's.
func b3UpdateIsotropicInertia(_ world: UnsafeMutablePointer<b3World>, _ body: UnsafeMutablePointer<b3Body>, _ bodySim: UnsafeMutablePointer<b3BodySim>) {
    let inertia = bodySim.pointee.inertia
    let mean = (inertia.cx.x + inertia.cy.y + inertia.cz.z) / 3.0
    let dx = inertia.cx.x - mean
    let dy = inertia.cy.y - mean
    let dz = inertia.cz.z - mean
    let offDiagonal = inertia.cy.x * inertia.cy.x + inertia.cz.x * inertia.cz.x + inertia.cz.y * inertia.cz.y

    // This is the square of the Frobenius matrix norm.
    // https://en.wikipedia.org/wiki/Matrix_norm
    let deviation = dx * dx + dy * dy + dz * dz + 2.0 * offDiagonal

    let tolerance = world.pointee.isotropicInertiaTolerance

    let fixedRotation = (body.pointee.flags & b3_fixedRotation) != 0
    if fixedRotation == false && 2.0 * deviation > 3.0 * tolerance * tolerance * mean * mean {
        body.pointee.flags |= b3_enableGyroscopicTorque
    } else {
        body.pointee.flags &= ~b3_enableGyroscopicTorque
    }

    b3SyncBodyFlags(world, body)
}

/// Static in body.c; internal so the tests can check it against a copy of C's.
func b3UpdateInverseInertia(_ bodySim: UnsafeMutablePointer<b3BodySim>) {
    let det = b3Det(bodySim.pointee.inertia)
    B3_ASSERT(det >= 0.0)

    if det > 0.0 && (bodySim.pointee.flags & b3_fixedRotation) == 0 {
        // This call is faster than b3Invert
        bodySim.pointee.invInertiaLocal = b3InvertT(bodySim.pointee.inertia)

        let rotationMatrix = b3MakeMatrixFromQuat(bodySim.pointee.transform.q)
        bodySim.pointee.invInertiaWorld =
            b3MulMM(b3MulMM(rotationMatrix, bodySim.pointee.invInertiaLocal), b3Transpose(rotationMatrix))
    } else {
        bodySim.pointee.invInertiaLocal = b3Mat3_zero
        bodySim.pointee.invInertiaWorld = b3Mat3_zero
    }
}

/// Compute the body's mass, center and inertia from its shapes.
func b3UpdateBodyMassData(_ world: UnsafeMutablePointer<b3World>, _ body: UnsafeMutablePointer<b3Body>) {
    let bodySim = b3GetBodySim(world, body)

    // Mass is no longer dirty
    body.pointee.flags &= ~b3_dirtyMass
    body.pointee.flags &= ~b3_enableGyroscopicTorque
    b3SyncBodyFlags(world, body)

    // Compute mass data from shapes. Each shape has its own density.
    body.pointee.mass = 0.0
    bodySim.pointee.inertia = b3Mat3_zero
    bodySim.pointee.invMass = 0.0
    bodySim.pointee.invInertiaLocal = b3Mat3_zero
    bodySim.pointee.invInertiaWorld = b3Mat3_zero
    bodySim.pointee.localCenter = b3Vec3_zero
    bodySim.pointee.minExtent = B3_HUGE
    bodySim.pointee.maxExtent = b3Vec3_zero

    if body.pointee.headShapeId == B3_NULL_INDEX {
        return
    }

    // Static and kinematic sims have zero mass.
    if body.pointee.type != b3_dynamicBody {
        bodySim.pointee.center = bodySim.pointee.transform.p
        bodySim.pointee.center0 = bodySim.pointee.center

        // Need extents for kinematic bodies for sleeping to work correctly.
        if body.pointee.type == b3_kinematicBody {
            var shapeId = body.pointee.headShapeId
            while shapeId != B3_NULL_INDEX {
                let s = b3Array_Get(world.pointee.shapes, shapeId)

                let extent = b3ComputeShapeExtent(s.pointee, b3Vec3_zero)
                bodySim.pointee.minExtent = b3MinFloat(bodySim.pointee.minExtent, extent.minExtent)
                bodySim.pointee.maxExtent = b3Max(bodySim.pointee.maxExtent, extent.maxExtent)

                shapeId = s.pointee.nextShapeId
            }
        }

        return
    }

    let shapeCount = body.pointee.shapeCount
    let masses = b3StackAlloc(&world.pointee.stack, shapeCount, b3MassData.self, "mass data")!

    // Accumulate mass over all shapes.
    var localCenter = b3Vec3_zero
    var shapeId = body.pointee.headShapeId
    var shapeIndex: Int32 = 0
    while shapeId != B3_NULL_INDEX {
        let s = b3Array_Get(world.pointee.shapes, shapeId)
        shapeId = s.pointee.nextShapeId

        if s.pointee.density == 0.0 {
            masses[Int(shapeIndex)] = b3MassData()
            shapeIndex += 1
            continue
        }

        let massData = b3ComputeShapeMass(s.pointee)
        body.pointee.mass += massData.mass
        localCenter = b3MulAdd(localCenter, massData.mass, massData.center)

        masses[Int(shapeIndex)] = massData
        shapeIndex += 1
    }

    // Compute center of mass.
    if body.pointee.mass > 0.0 {
        bodySim.pointee.invMass = 1.0 / body.pointee.mass
        localCenter = b3MulSV(bodySim.pointee.invMass, localCenter)
    }

    // Second loop to accumulate the rotational inertia about the center of mass
    shapeIndex = 0
    while shapeIndex < shapeCount {
        defer { shapeIndex += 1 }

        let massData = masses[Int(shapeIndex)]
        if massData.mass == 0.0 {
            continue
        }

        // Shift to center of mass. This is safe because it can only increase.
        let offset = b3Sub(localCenter, massData.center)
        let inertia = b3AddMM(massData.inertia, b3Steiner(massData.mass, offset))
        bodySim.pointee.inertia = b3AddMM(bodySim.pointee.inertia, inertia)
    }

    b3StackFree(&world.pointee.stack, masses)

    b3UpdateInverseInertia(bodySim)

    // Move center of mass.
    let oldCenter = bodySim.pointee.center
    bodySim.pointee.localCenter = localCenter
    bodySim.pointee.center = b3TransformWorldPoint(bodySim.pointee.transform, bodySim.pointee.localCenter)
    bodySim.pointee.center0 = bodySim.pointee.center

    // Update center of mass velocity
    if let state = b3GetBodyState(world, body) {
        let deltaLinear = b3Cross(state.pointee.angularVelocity, b3SubPos(bodySim.pointee.center, oldCenter))
        state.pointee.linearVelocity = b3Add(state.pointee.linearVelocity, deltaLinear)
    }

    // Compute body extents relative to center of mass
    shapeId = body.pointee.headShapeId
    while shapeId != B3_NULL_INDEX {
        let s = b3Array_Get(world.pointee.shapes, shapeId)

        let extent = b3ComputeShapeExtent(s.pointee, localCenter)
        bodySim.pointee.minExtent = b3MinFloat(bodySim.pointee.minExtent, extent.minExtent)
        bodySim.pointee.maxExtent = b3Max(bodySim.pointee.maxExtent, extent.maxExtent)

        shapeId = s.pointee.nextShapeId
    }

    // When the center of mass changes, any cached contact manifold becomes invalid.
    var edgeKey = body.pointee.headContactKey
    while edgeKey != B3_NULL_INDEX {
        let contactId = edgeKey >> 1
        let edgeIndex = edgeKey & 1

        let contact = b3Array_Get(world.pointee.contacts, contactId)
        contact.pointee.flags &= ~b3_relativeTransformValid

        edgeKey = contact.pointee.edges[Int(edgeIndex)].nextKey
    }

    b3UpdateIsotropicInertia(world, body, bodySim)
}

// MARK: Filtering

/// Should these bodies collide? False if neither is dynamic or a joint
/// between them doesn't let them collide.
func b3ShouldBodiesCollide(
    _ world: UnsafeMutablePointer<b3World>, _ bodyA: UnsafeMutablePointer<b3Body>, _ bodyB: UnsafeMutablePointer<b3Body>
) -> Bool {
    if bodyA.pointee.type != b3_dynamicBody && bodyB.pointee.type != b3_dynamicBody {
        return false
    }

    var jointKey: Int32
    let otherBodyId: Int32
    if bodyA.pointee.jointCount < bodyB.pointee.jointCount {
        jointKey = bodyA.pointee.headJointKey
        otherBodyId = bodyB.pointee.id
    } else {
        jointKey = bodyB.pointee.headJointKey
        otherBodyId = bodyA.pointee.id
    }

    while jointKey != B3_NULL_INDEX {
        let jointId = jointKey >> 1
        let edgeIndex = jointKey & 1
        let otherEdgeIndex = edgeIndex ^ 1

        let joint = b3Array_Get(world.pointee.joints, jointId)
        if joint.pointee.collideConnected == false && joint.pointee.edges[Int(otherEdgeIndex)].bodyId == otherBodyId {
            return false
        }

        jointKey = joint.pointee.edges[Int(edgeIndex)].nextKey
    }

    return true
}
