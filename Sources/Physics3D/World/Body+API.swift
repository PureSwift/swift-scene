//
//  Body+API.swift
//  Physics3D
//
//  Box3D's body.c, its public functions: lines 377-848 (contact data, the
//  bounds and the body queries), 1080-2557 (transforms, velocities,
//  forces, type, name, mass, damping, sleep, enabling, flags, shapes and
//  joints) and 2603-2639 (the extents). The internal functions are in
//  Body.swift. SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  Recording (`B3_REC*`) is left out, as everywhere in the port. A C
//  pointer to a value the function only reads (`const b3ShapeProxy* proxy`,
//  `const b3Capsule* mover`) is the value here, as Physics2D has them.
//

/// C's `""`, the name of a body without one.
private let b3_emptyName: StaticString = ""

// MARK: Contacts

public func b3Body_GetContactCapacity(_ bodyId: b3BodyId) -> Int32 {
    guard let world = b3GetUnlockedWorld(Int32(bodyId.world0)) else {
        return 0
    }

    let body = b3GetBodyFullId(world, bodyId)

    // Conservative and fast
    return body.pointee.contactCount
}

public func b3Body_GetContactData(_ bodyId: b3BodyId, _ contactData: UnsafeMutablePointer<b3ContactData>, _ capacity: Int32) -> Int32 {
    guard let world = b3GetUnlockedWorld(Int32(bodyId.world0)) else {
        return 0
    }

    let body = b3GetBodyFullId(world, bodyId)

    var contactKey = body.pointee.headContactKey
    var index: Int32 = 0
    while contactKey != B3_NULL_INDEX && index < capacity {
        let contactId = contactKey >> 1
        let edgeIndex = contactKey & 1

        let contact = b3Array_Get(world.pointee.contacts, contactId)

        // Is contact touching?
        if (contact.pointee.flags & b3_contactTouchingFlag) != 0 {
            let shapeA = b3Array_Get(world.pointee.shapes, contact.pointee.shapeIdA)
            let shapeB = b3Array_Get(world.pointee.shapes, contact.pointee.shapeIdB)

            contactData[Int(index)].contactId = b3ContactId(
                index1: contact.pointee.contactId + 1, world0: bodyId.world0, padding: 0, generation: contact.pointee.generation
            )
            contactData[Int(index)].shapeIdA = b3ShapeId(index1: shapeA.pointee.id + 1, world0: bodyId.world0, generation: shapeA.pointee.generation)
            contactData[Int(index)].shapeIdB = b3ShapeId(index1: shapeB.pointee.id + 1, world0: bodyId.world0, generation: shapeB.pointee.generation)
            contactData[Int(index)].manifolds = UnsafePointer(contact.pointee.manifolds)
            contactData[Int(index)].manifoldCount = contact.pointee.manifoldCount
            index += 1
        }

        contactKey = contact.pointee.edges[Int(edgeIndex)].nextKey
    }

    B3_ASSERT(index <= capacity)

    return index
}

// MARK: Queries

public func b3Body_ComputeAABB(_ bodyId: b3BodyId) -> b3AABB {
    guard let world = b3GetUnlockedWorld(Int32(bodyId.world0)) else {
        return b3AABB()
    }

    let body = b3GetBodyFullId(world, bodyId)
    if body.pointee.headShapeId == B3_NULL_INDEX {
        let transform = b3GetBodyTransform(world, body.pointee.id)
        let p = b3ToVec3(transform.p)
        return b3AABB(lowerBound: p, upperBound: p)
    }

    var shape = b3Array_Get(world.pointee.shapes, body.pointee.headShapeId)
    var aabb = shape.pointee.aabb
    while shape.pointee.nextShapeId != B3_NULL_INDEX {
        shape = b3Array_Get(world.pointee.shapes, shape.pointee.nextShapeId)
        aabb = b3AABB_Union(aabb, shape.pointee.aabb)
    }

    return aabb
}

public func b3Body_GetClosestPoint(_ bodyId: b3BodyId, _ result: UnsafeMutablePointer<b3Vec3>, _ target: b3Vec3) -> Float {
    guard let world = b3GetUnlockedWorld(Int32(bodyId.world0)) else {
        result.pointee = b3Vec3()
        return 0.0
    }

    let body = b3GetBodyFullId(world, bodyId)
    let worldTransform = b3GetBodyTransform(world, body.pointee.id)
    let transform = b3ToRelativeTransform(worldTransform, b3Pos_zero)

    var closestDistance = Float.greatestFiniteMagnitude
    var closestPoint = transform.p

    return withUnsafePointer(to: target) { targetPointer in
        var input = b3DistanceInput()
        input.proxyA = b3ShapeProxy(points: targetPointer, count: 1, radius: 0.0)

        // Target rides in frame A at the origin, so the relative pose of the shape in A is the body transform
        input.transform = transform
        input.useRadii = false

        var shapeId = body.pointee.headShapeId
        while shapeId != B3_NULL_INDEX {
            let shape = b3Array_Get(world.pointee.shapes, shapeId)
            shapeId = shape.pointee.nextShapeId

            let type = shape.pointee.type
            if type != b3_sphereShape && type != b3_capsuleShape && type != b3_hullShape {
                continue
            }

            input.proxyB = b3MakeShapeProxy(shape)

            var cache = b3SimplexCache()
            let output = b3ShapeDistance(input, &cache, nil, 0)
            if output.distance < closestDistance {
                closestDistance = output.distance
                closestPoint = output.pointB
            }
        }

        result.pointee = closestPoint
        return closestDistance
    }
}

public func b3Body_CastRay(
    _ bodyId: b3BodyId, _ origin: b3Pos, _ translation: b3Vec3, _ filter: b3QueryFilter, _ maxFraction: Float,
    _ bodyTransform: b3WorldTransform
) -> b3BodyCastResult {
    guard let world = b3GetUnlockedWorld(Int32(bodyId.world0)) else {
        return b3BodyCastResult()
    }

    var result = b3BodyCastResult()
    let body = b3GetBodyFullId(world, bodyId)

    // The consistent framing is to center on the ray origin.
    var shapeInput = b3RayCastInput()
    shapeInput.origin = b3Vec3_zero
    shapeInput.translation = translation
    shapeInput.maxFraction = maxFraction

    let transform = b3ToRelativeTransform(bodyTransform, origin)

    var shapeId = body.pointee.headShapeId
    while shapeId != B3_NULL_INDEX {
        let shape = b3Array_Get(world.pointee.shapes, shapeId)
        shapeId = shape.pointee.nextShapeId

        if b3ShouldQueryCollide(shape.pointee.filter, filter) == false {
            continue
        }

        let shapeOutput = b3RayCastShape(shape.pointee, transform, shapeInput)

        if shapeOutput.hit == false {
            continue
        }

        if shapeOutput.fraction > shapeInput.maxFraction {
            continue
        }

        // Careful with id, shapeId is the next shape.
        let id = b3ShapeId(index1: shape.pointee.id + 1, world0: bodyId.world0, generation: shape.pointee.generation)

        let materialIndex = b3ClampInt(shapeOutput.materialIndex, 0, shape.pointee.materialCount - 1)
        let userMaterialId = b3GetShapeMaterials(shape)[Int(materialIndex)].userMaterialId

        result = b3BodyCastResult(
            shapeId: id,
            point: b3OffsetPos(origin, shapeOutput.point),
            normal: shapeOutput.normal,
            fraction: shapeOutput.fraction,
            triangleIndex: shapeOutput.triangleIndex,
            userMaterialId: userMaterialId,
            iterations: shapeOutput.iterations,
            hit: true
        )

        shapeInput.maxFraction = shapeOutput.fraction
    }

    return result
}

public func b3Body_CastShape(
    _ bodyId: b3BodyId, _ origin: b3Pos, _ proxy: b3ShapeProxy, _ translation: b3Vec3, _ filter: b3QueryFilter,
    _ maxFraction: Float, _ canEncroach: Bool, _ bodyTransform: b3WorldTransform
) -> b3BodyCastResult {
    guard let world = b3GetUnlockedWorld(Int32(bodyId.world0)) else {
        return b3BodyCastResult()
    }

    var result = b3BodyCastResult()
    let body = b3GetBodyFullId(world, bodyId)

    let transform = b3ToRelativeTransform(bodyTransform, origin)

    var shapeInput = b3ShapeCastInput()
    shapeInput.proxy = proxy
    shapeInput.translation = translation
    shapeInput.maxFraction = maxFraction
    shapeInput.canEncroach = canEncroach

    var shapeId = body.pointee.headShapeId
    while shapeId != B3_NULL_INDEX {
        let shape = b3Array_Get(world.pointee.shapes, shapeId)
        shapeId = shape.pointee.nextShapeId

        if b3ShouldQueryCollide(shape.pointee.filter, filter) == false {
            continue
        }

        let shapeOutput = b3ShapeCastShape(shape.pointee, transform, shapeInput)

        if shapeOutput.hit == false {
            continue
        }

        if shapeOutput.fraction > shapeInput.maxFraction {
            continue
        }

        // Careful with id, shapeId is the next shape.
        let id = b3ShapeId(index1: shape.pointee.id + 1, world0: bodyId.world0, generation: shape.pointee.generation)
        let materialIndex = b3ClampInt(shapeOutput.materialIndex, 0, shape.pointee.materialCount - 1)
        let userMaterialId = b3GetShapeMaterials(shape)[Int(materialIndex)].userMaterialId

        result = b3BodyCastResult(
            shapeId: id,
            point: b3OffsetPos(origin, shapeOutput.point),
            normal: shapeOutput.normal,
            fraction: shapeOutput.fraction,
            triangleIndex: shapeOutput.triangleIndex,
            userMaterialId: userMaterialId,
            iterations: shapeOutput.iterations,
            hit: true
        )

        shapeInput.maxFraction = shapeOutput.fraction
    }

    return result
}

public func b3Body_OverlapShape(
    _ bodyId: b3BodyId, _ origin: b3Pos, _ proxy: b3ShapeProxy, _ filter: b3QueryFilter, _ bodyTransform: b3WorldTransform
) -> Bool {
    guard let world = b3GetUnlockedWorld(Int32(bodyId.world0)) else {
        return false
    }

    let body = b3GetBodyFullId(world, bodyId)
    let transform = b3ToRelativeTransform(bodyTransform, origin)

    var shapeId = body.pointee.headShapeId
    while shapeId != B3_NULL_INDEX {
        let shape = b3Array_Get(world.pointee.shapes, shapeId)
        shapeId = shape.pointee.nextShapeId

        if b3ShouldQueryCollide(shape.pointee.filter, filter) == false {
            continue
        }

        let overlaps = b3OverlapShape(shape.pointee, transform, proxy)
        if overlaps {
            return true
        }
    }

    return false
}

public func b3Body_CollideMover(
    _ bodyId: b3BodyId, _ bodyPlanes: UnsafeMutablePointer<b3BodyPlaneResult>, _ planeCapacity: Int32, _ origin: b3Pos,
    _ mover: b3Capsule, _ filter: b3QueryFilter, _ bodyTransform: b3WorldTransform
) -> Int32 {
    guard let world = b3GetUnlockedWorld(Int32(bodyId.world0)) else {
        return 0
    }

    if planeCapacity == 0 {
        return 0
    }

    var resultCount: Int32 = 0
    let body = b3GetBodyFullId(world, bodyId)

    let transform = b3ToRelativeTransform(bodyTransform, origin)

    var shapeId = body.pointee.headShapeId
    while shapeId != B3_NULL_INDEX {
        let shape = b3Array_Get(world.pointee.shapes, shapeId)
        shapeId = shape.pointee.nextShapeId

        if b3ShouldQueryCollide(shape.pointee.filter, filter) == false {
            continue
        }

        let type = shape.pointee.type
        if type != b3_sphereShape && type != b3_capsuleShape && type != b3_hullShape {
            continue
        }

        var plane = b3PlaneResult()
        let count = b3CollideMover(&plane, 1, shape.pointee, transform, mover)

        if count > 0 {
            let id = b3ShapeId(index1: shape.pointee.id + 1, world0: bodyId.world0, generation: shape.pointee.generation)
            bodyPlanes[Int(resultCount)] = b3BodyPlaneResult(shapeId: id, result: plane)
            resultCount += 1
            if resultCount == planeCapacity {
                return resultCount
            }
        }
    }

    return resultCount
}

public func b3Body_TimeOfImpactMover(
    _ bodyId: b3BodyId, _ origin: b3Pos, _ mover: b3Capsule, _ moverTranslation: b3Vec3, _ filter: b3QueryFilter,
    _ bodyTransform1: b3WorldTransform, _ bodyTransform2: b3WorldTransform
) -> b3BodyTOIResult {
    var result = b3BodyTOIResult()
    result.fraction = 1.0

    guard let world = b3GetUnlockedWorld(Int32(bodyId.world0)) else {
        return result
    }

    let xf1 = b3ToRelativeTransform(bodyTransform1, origin)
    let xf2 = b3ToRelativeTransform(bodyTransform2, origin)

    let body = b3GetBodyFullId(world, bodyId)
    let bodySim = b3GetBodySim(world, body)
    let localCenter = bodySim.pointee.localCenter

    return withUnsafeTemporaryAllocation(of: b3Vec3.self, capacity: 2) { capsulePoints in
        capsulePoints.initialize(repeating: b3Vec3())
        capsulePoints[0] = mover.center1
        capsulePoints[1] = mover.center2

        var input = b3TOIInput()
        input.proxyB = b3ShapeProxy(
            points: UnsafePointer(capsulePoints.baseAddress!),
            count: 2,
            radius: mover.radius
        )
        input.sweepA.c1 = b3TransformPoint(xf1, localCenter)
        input.sweepA.c2 = b3TransformPoint(xf2, localCenter)
        input.sweepA.q1 = bodyTransform1.q
        input.sweepA.q2 = bodyTransform2.q
        input.sweepA.localCenter = localCenter

        input.sweepB.c1 = b3Vec3_zero
        input.sweepB.c2 = moverTranslation
        input.sweepB.q1 = b3Quat_identity
        input.sweepB.q2 = b3Quat_identity
        input.sweepB.localCenter = b3Vec3_zero

        input.maxFraction = 1.0

        var shapeId = body.pointee.headShapeId
        while shapeId != B3_NULL_INDEX {
            let shape = b3Array_Get(world.pointee.shapes, shapeId)
            shapeId = shape.pointee.nextShapeId

            if b3ShouldQueryCollide(shape.pointee.filter, filter) == false {
                continue
            }

            let type = shape.pointee.type
            if type != b3_sphereShape && type != b3_capsuleShape && type != b3_hullShape {
                continue
            }

            input.proxyA = b3MakeShapeProxy(shape)

            let output = b3TimeOfImpact(input)
            B3_VALIDATE(output.state != b3_toiStateUnknown)

            // Mimic behavior in b3ContinuousQueryCallback. Ignore shapes that initially overlap.
            if 0.0 < output.fraction && output.fraction < result.fraction {
                input.maxFraction = output.fraction

                result.point = b3OffsetPos(origin, output.point)
                result.normal = output.normal
                result.fraction = output.fraction
                result.shapeId = b3ShapeId(
                    index1: shape.pointee.id + 1,
                    world0: world.pointee.worldId,
                    generation: shape.pointee.generation
                )
            }
        }

        return result
    }
}

// MARK: Transforms

public func b3Body_GetPosition(_ bodyId: b3BodyId) -> b3Pos {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    let transform = b3GetBodyTransformQuick(world, body)
    return transform.p
}

public func b3Body_GetRotation(_ bodyId: b3BodyId) -> b3Quat {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    let transform = b3GetBodyTransformQuick(world, body)
    return transform.q
}

public func b3Body_GetTransform(_ bodyId: b3BodyId) -> b3WorldTransform {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    return b3GetBodyTransformQuick(world, body)
}

public func b3Body_GetLocalPoint(_ bodyId: b3BodyId, _ worldPoint: b3Pos) -> b3Vec3 {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    let transform = b3GetBodyTransformQuick(world, body)
    return b3InvTransformWorldPoint(transform, worldPoint)
}

public func b3Body_GetWorldPoint(_ bodyId: b3BodyId, _ localPoint: b3Vec3) -> b3Pos {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    let transform = b3GetBodyTransformQuick(world, body)
    return b3TransformWorldPoint(transform, localPoint)
}

public func b3Body_GetLocalVector(_ bodyId: b3BodyId, _ worldVector: b3Vec3) -> b3Vec3 {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    let transform = b3GetBodyTransformQuick(world, body)
    return b3InvRotateVector(transform.q, worldVector)
}

public func b3Body_GetWorldVector(_ bodyId: b3BodyId, _ localVector: b3Vec3) -> b3Vec3 {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    let transform = b3GetBodyTransformQuick(world, body)
    return b3RotateVector(transform.q, localVector)
}

public func b3Body_SetTransform(_ bodyId: b3BodyId, _ position: b3Pos, _ rotation: b3Quat) {
    guard B3_CHECK_INPUT(b3IsValidPosition(position)) else { return }
    guard B3_CHECK_INPUT(b3IsValidQuat(rotation)) else { return }
    B3_ASSERT(b3Body_IsValid(bodyId))
    let world = b3GetWorld(Int32(bodyId.world0))
    B3_ASSERT(world.pointee.locked == false)

    let body = b3GetBodyFullId(world, bodyId)
    let bodySim = b3GetBodySim(world, body)

    bodySim.pointee.transform.p = position
    bodySim.pointee.transform.q = rotation
    bodySim.pointee.center = b3TransformWorldPoint(bodySim.pointee.transform, bodySim.pointee.localCenter)

    let rotationMatrix = b3MakeMatrixFromQuat(bodySim.pointee.transform.q)
    bodySim.pointee.invInertiaWorld =
        b3MulMM(b3MulMM(rotationMatrix, bodySim.pointee.invInertiaLocal), b3Transpose(rotationMatrix))

    bodySim.pointee.rotation0 = bodySim.pointee.transform.q
    bodySim.pointee.center0 = bodySim.pointee.center

    let transform = bodySim.pointee.transform
    let speculativeDistance = B3_SPECULATIVE_DISTANCE

    var shapeId = body.pointee.headShapeId
    while shapeId != B3_NULL_INDEX {
        let shape = b3Array_Get(world.pointee.shapes, shapeId)
        let aabb = b3ComputeFatShapeAABB(shape.pointee, transform, speculativeDistance)
        shape.pointee.aabb = aabb

        let shapeFatAABB = world.pointee.fatAABBs.data! + Int(shapeId)
        if b3AABB_Contains(shapeFatAABB.pointee, aabb) == false {
            let fatAABB = b3AABB_Inflate(aabb, shape.pointee.aabbMargin)
            shapeFatAABB.pointee = fatAABB

            // The body could be disabled
            if shape.pointee.proxyKey != B3_NULL_INDEX {
                b3BroadPhase_MoveProxy(&world.pointee.broadPhase, shape.pointee.proxyKey, fatAABB)
            }
        }

        shapeId = shape.pointee.nextShapeId
    }
}

// MARK: Velocities

public func b3Body_GetLinearVelocity(_ bodyId: b3BodyId) -> b3Vec3 {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    if let state = b3GetBodyState(world, body) {
        return state.pointee.linearVelocity
    }
    return b3Vec3_zero
}

public func b3Body_GetAngularVelocity(_ bodyId: b3BodyId) -> b3Vec3 {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    if let state = b3GetBodyState(world, body) {
        return state.pointee.angularVelocity
    }
    return b3Vec3_zero
}

public func b3Body_SetLinearVelocity(_ bodyId: b3BodyId, _ linearVelocity: b3Vec3) {
    guard B3_CHECK_INPUT(b3IsValidVec3(linearVelocity)) else { return }

    let world = b3GetWorld(Int32(bodyId.world0))

    let body = b3GetBodyFullId(world, bodyId)

    if body.pointee.type == b3_staticBody {
        return
    }

    if b3LengthSquared(linearVelocity) > 0.0 {
        b3WakeBodyWithLock(world, body)
    }

    guard let state = b3GetBodyState(world, body) else {
        return
    }

    state.pointee.linearVelocity = linearVelocity
}

public func b3Body_SetAngularVelocity(_ bodyId: b3BodyId, _ angularVelocity: b3Vec3) {
    guard B3_CHECK_INPUT(b3IsValidVec3(angularVelocity)) else { return }

    let world = b3GetWorld(Int32(bodyId.world0))

    let body = b3GetBodyFullId(world, bodyId)

    if body.pointee.type == b3_staticBody {
        return
    }

    let w = (body.pointee.flags & b3_fixedRotation) != 0 ? b3Vec3_zero : angularVelocity

    if b3LengthSquared(w) != 0.0 {
        b3WakeBodyWithLock(world, body)
    }

    guard let state = b3GetBodyState(world, body) else {
        return
    }

    state.pointee.angularVelocity = w
}

public func b3Body_SetTargetTransform(_ bodyId: b3BodyId, _ target: b3WorldTransform, _ timeStep: Float, _ wake: Bool) {
    guard B3_CHECK_INPUT(b3IsValidWorldTransform(target)) else { return }
    guard B3_CHECK_INPUT(b3IsValidFloat(timeStep)) else { return }

    let world = b3GetWorld(Int32(bodyId.world0))

    let body = b3GetBodyFullId(world, bodyId)

    if body.pointee.setIndex == b3_disabledSet {
        return
    }

    if body.pointee.type == b3_staticBody || timeStep <= 0.0 {
        return
    }

    if body.pointee.setIndex != b3_awakeSet && wake == false {
        return
    }

    let sim = b3GetBodySim(world, body)

    // Compute linear velocity. The center difference is taken in world precision then demoted.
    let center1 = sim.pointee.center
    let center2 = b3TransformWorldPoint(target, sim.pointee.localCenter)
    let invTimeStep = 1.0 / timeStep
    let linearVelocity = b3MulSV(invTimeStep, b3SubPos(center2, center1))

    // Compute angular velocity:
    // q' = 0.5 * w * q
    // <~> ( q2 - q1 ) / dt =  0.5 * w * q1
    // <=> w = 2 * ( q2 - q1 ) * Conjugate( q1 ) / dt
    let q1 = sim.pointee.transform.q
    var q2 = target.q

    // Use the shortest arc quaternion
    if b3DotQuat(q1, q2) < 0.0 {
        q2 = b3NegateQuat(q2)
    }

    let dq = b3Quat(v: b3Sub(q2.v, q1.v), s: q2.s - q1.s)
    let omega = b3MulQuat(dq, b3Conjugate(q1))
    var angularVelocity = b3MulSV(2.0 * invTimeStep, omega.v)

    if (body.pointee.flags & b3_fixedRotation) != 0 {
        angularVelocity = b3Vec3_zero
    }

    // Early out if the body is asleep already and the desired movement is small
    if body.pointee.setIndex != b3_awakeSet {
        let maxVelocity = b3Length(linearVelocity) + b3Length(b3Mul(angularVelocity, sim.pointee.maxExtent))

        // Return if velocity would be sleepy
        if maxVelocity < body.pointee.sleepThreshold {
            return
        }

        // Must wake for state to exist
        b3WakeBodyWithLock(world, body)
    }

    B3_ASSERT(body.pointee.setIndex == b3_awakeSet)

    let state = b3GetBodyState(world, body)!
    state.pointee.linearVelocity = linearVelocity
    state.pointee.angularVelocity = angularVelocity
}

public func b3Body_GetLocalPointVelocity(_ bodyId: b3BodyId, _ localPoint: b3Vec3) -> b3Vec3 {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    guard let state = b3GetBodyState(world, body) else {
        return b3Vec3_zero
    }

    let set = b3GetSolverSet(world, body.pointee.setIndex)
    let bodySim = b3Array_Get(set.pointee.bodySims, body.pointee.localIndex)

    let r = b3RotateVector(bodySim.pointee.transform.q, b3Sub(localPoint, bodySim.pointee.localCenter))
    let v = b3Add(state.pointee.linearVelocity, b3Cross(state.pointee.angularVelocity, r))
    return v
}

public func b3Body_GetWorldPointVelocity(_ bodyId: b3BodyId, _ worldPoint: b3Pos) -> b3Vec3 {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    guard let state = b3GetBodyState(world, body) else {
        return b3Vec3_zero
    }

    let set = b3GetSolverSet(world, body.pointee.setIndex)
    let bodySim = b3Array_Get(set.pointee.bodySims, body.pointee.localIndex)

    let r = b3SubPos(worldPoint, bodySim.pointee.center)
    let v = b3Add(state.pointee.linearVelocity, b3Cross(state.pointee.angularVelocity, r))
    return v
}

// MARK: Forces and impulses

public func b3Body_ApplyForce(_ bodyId: b3BodyId, _ force: b3Vec3, _ point: b3Pos, _ wake: Bool) {
    guard B3_CHECK_INPUT(b3IsValidVec3(force)) else { return }
    guard B3_CHECK_INPUT(b3IsValidPosition(point)) else { return }

    let world = b3GetWorld(Int32(bodyId.world0))

    let body = b3GetBodyFullId(world, bodyId)

    if wake && body.pointee.setIndex >= b3_firstSleepingSet {
        b3WakeBodyWithLock(world, body)
    }

    if body.pointee.setIndex == b3_awakeSet {
        let bodySim = b3GetBodySim(world, body)
        bodySim.pointee.force = b3Add(bodySim.pointee.force, force)
        bodySim.pointee.torque = b3Add(bodySim.pointee.torque, b3Cross(b3SubPos(point, bodySim.pointee.center), force))
    }
}

public func b3Body_ApplyForceToCenter(_ bodyId: b3BodyId, _ force: b3Vec3, _ wake: Bool) {
    guard B3_CHECK_INPUT(b3IsValidVec3(force)) else { return }

    let world = b3GetWorld(Int32(bodyId.world0))

    let body = b3GetBodyFullId(world, bodyId)

    if wake && body.pointee.setIndex >= b3_firstSleepingSet {
        b3WakeBodyWithLock(world, body)
    }

    if body.pointee.setIndex == b3_awakeSet {
        let bodySim = b3GetBodySim(world, body)
        bodySim.pointee.force = b3Add(bodySim.pointee.force, force)
    }
}

public func b3Body_ApplyTorque(_ bodyId: b3BodyId, _ torque: b3Vec3, _ wake: Bool) {
    guard B3_CHECK_INPUT(b3IsValidVec3(torque)) else { return }

    let world = b3GetWorld(Int32(bodyId.world0))

    let body = b3GetBodyFullId(world, bodyId)

    if wake && body.pointee.setIndex >= b3_firstSleepingSet {
        b3WakeBodyWithLock(world, body)
    }

    if body.pointee.setIndex == b3_awakeSet {
        let bodySim = b3GetBodySim(world, body)
        bodySim.pointee.torque = b3Add(bodySim.pointee.torque, torque)
    }
}

public func b3Body_ApplyLinearImpulse(_ bodyId: b3BodyId, _ impulse: b3Vec3, _ point: b3Pos, _ wake: Bool) {
    guard B3_CHECK_INPUT(b3IsValidVec3(impulse)) else { return }
    guard B3_CHECK_INPUT(b3IsValidPosition(point)) else { return }

    let world = b3GetWorld(Int32(bodyId.world0))

    let body = b3GetBodyFullId(world, bodyId)

    if wake && body.pointee.setIndex >= b3_firstSleepingSet {
        b3WakeBodyWithLock(world, body)
    }

    if body.pointee.setIndex == b3_awakeSet {
        let localIndex = body.pointee.localIndex
        let set = b3GetSolverSet(world, b3_awakeSet)
        let state = b3Array_Get(set.pointee.bodyStates, localIndex)
        let bodySim = b3Array_Get(set.pointee.bodySims, localIndex)

        state.pointee.linearVelocity = b3MulAdd(state.pointee.linearVelocity, bodySim.pointee.invMass, impulse)

        let maxLinearSpeed = world.pointee.maxLinearSpeed
        if b3LengthSquared(state.pointee.linearVelocity) > maxLinearSpeed * maxLinearSpeed {
            state.pointee.linearVelocity = b3MulSV(maxLinearSpeed, b3Normalize(state.pointee.linearVelocity))
        }

        let delta = b3MulMV(bodySim.pointee.invInertiaWorld, b3Cross(b3SubPos(point, bodySim.pointee.center), impulse))
        state.pointee.angularVelocity = b3Add(state.pointee.angularVelocity, delta)
    }
}

public func b3Body_ApplyLinearImpulseToCenter(_ bodyId: b3BodyId, _ impulse: b3Vec3, _ wake: Bool) {
    guard B3_CHECK_INPUT(b3IsValidVec3(impulse)) else { return }

    let world = b3GetWorld(Int32(bodyId.world0))

    let body = b3GetBodyFullId(world, bodyId)

    if wake && body.pointee.setIndex >= b3_firstSleepingSet {
        b3WakeBodyWithLock(world, body)
    }

    if body.pointee.setIndex == b3_awakeSet {
        let localIndex = body.pointee.localIndex
        let set = b3GetSolverSet(world, b3_awakeSet)
        let state = b3Array_Get(set.pointee.bodyStates, localIndex)
        let bodySim = b3Array_Get(set.pointee.bodySims, localIndex)
        state.pointee.linearVelocity = b3MulAdd(state.pointee.linearVelocity, bodySim.pointee.invMass, impulse)

        let maxLinearSpeed = world.pointee.maxLinearSpeed
        if b3LengthSquared(state.pointee.linearVelocity) > maxLinearSpeed * maxLinearSpeed {
            state.pointee.linearVelocity = b3MulSV(maxLinearSpeed, b3Normalize(state.pointee.linearVelocity))
        }
    }
}

public func b3Body_ApplyAngularImpulse(_ bodyId: b3BodyId, _ impulse: b3Vec3, _ wake: Bool) {
    guard B3_CHECK_INPUT(b3IsValidVec3(impulse)) else { return }
    B3_ASSERT(b3Body_IsValid(bodyId))

    let world = b3GetWorld(Int32(bodyId.world0))

    let id = bodyId.index1 - 1
    let body = b3Array_Get(world.pointee.bodies, id)
    B3_ASSERT(body.pointee.generation == bodyId.generation)

    if wake && body.pointee.setIndex >= b3_firstSleepingSet {
        // this will not invalidate body pointer
        b3WakeBodyWithLock(world, body)
    }

    if body.pointee.setIndex == b3_awakeSet {
        let localIndex = body.pointee.localIndex
        let set = b3GetSolverSet(world, b3_awakeSet)
        let state = b3Array_Get(set.pointee.bodyStates, localIndex)
        let bodySim = b3Array_Get(set.pointee.bodySims, localIndex)

        let localImpulse = b3InvRotateVector(bodySim.pointee.transform.q, impulse)
        let localAngularVelocityDelta = b3MulMV(bodySim.pointee.invInertiaLocal, localImpulse)
        state.pointee.angularVelocity =
            b3Add(state.pointee.angularVelocity, b3RotateVector(bodySim.pointee.transform.q, localAngularVelocityDelta))
    }
}

// MARK: Type

public func b3Body_GetType(_ bodyId: b3BodyId) -> b3BodyType {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    return body.pointee.type
}

// This should follow similar steps as you would get destroying and recreating the body, shapes, and joints.
// Contacts are difficult to preserve because the broad-phase pairs change, so I just destroy them.
// todo with a bit more effort I could support an option to let the body sleep
//
// Revised steps:
// 1 Skip disabled bodies
// 2 Destroy all contacts on the body
// 3 Wake the body
// 4 For all joints attached to the body
//  - wake attached bodies
//  - remove from island
//  - move to static set temporarily
// 5 Change the body type and transfer the body
// 6 If the body was static
//   - create an island for the body
//   Else if the body is becoming static
//   - remove it from the island
// 7 For all joints
//  - if either body is non-static
//    - link into island
//    - transfer to constraint graph
// 8 For all shapes
//  - Destroy proxy in old tree
//  - Create proxy in new tree
// Notes:
// - the implementation below tries to minimize the number of predicates, so some
//   operations may have no effect, such as transferring a joint to the same set
public func b3Body_SetType(_ bodyId: b3BodyId, _ type: b3BodyType) {
    guard let world = b3GetUnlockedWorld(Int32(bodyId.world0)) else {
        return
    }

    world.pointee.locked = true
    let body = b3GetBodyFullId(world, bodyId)

    let originalType = body.pointee.type
    if originalType == type {
        world.pointee.locked = false
        return
    }

    if type != b3_staticBody {
        var shapeId = body.pointee.headShapeId
        while shapeId != B3_NULL_INDEX {
            let shape = b3Array_Get(world.pointee.shapes, shapeId)
            if shape.pointee.type == b3_compoundShape || shape.pointee.type == b3_heightShape {
                // Setting the body type is not supported for bodies with compound shapes
                // (C returns here with the world still locked.)
                return
            }

            shapeId = shape.pointee.nextShapeId
        }
    }

    // Stage 1: skip disabled bodies
    if body.pointee.setIndex == b3_disabledSet {
        // Disabled bodies don't change solver sets or islands when they change type.
        body.pointee.type = type

        if type == b3_dynamicBody {
            body.pointee.flags |= b3_dynamicFlag
        } else {
            body.pointee.flags &= ~b3_dynamicFlag
        }

        b3SyncBodyFlags(world, body)

        // Body type affects the mass properties
        b3UpdateBodyMassData(world, body)
        world.pointee.locked = false
        return
    }

    // Stage 2: destroy all contacts but don't wake bodies (because we don't need to)
    let wakeBodies = false
    b3DestroyBodyContacts(world, body, wakeBodies)

    // Stage 3: wake this body (does nothing if body is static), otherwise it will also wake
    // all bodies in the same sleeping solver set.
    b3WakeBody(world, body)

    // Stage 4: move joints to temporary storage
    let staticSet = b3GetSolverSet(world, b3_staticSet)

    var jointKey = body.pointee.headJointKey
    while jointKey != B3_NULL_INDEX {
        let jointId = jointKey >> 1
        let edgeIndex = jointKey & 1

        let joint = b3Array_Get(world.pointee.joints, jointId)
        jointKey = joint.pointee.edges[Int(edgeIndex)].nextKey

        // Joint may be disabled by other body
        if joint.pointee.setIndex == b3_disabledSet {
            continue
        }

        // Wake attached bodies. The b3WakeBody call above does not wake bodies
        // attached to a static body. But it is necessary because the body may have
        // no joints.
        let bodyA = b3Array_Get(world.pointee.bodies, joint.pointee.edges[0].bodyId)
        let bodyB = b3Array_Get(world.pointee.bodies, joint.pointee.edges[1].bodyId)
        b3WakeBody(world, bodyA)
        b3WakeBody(world, bodyB)

        // Remove joint from island
        b3UnlinkJoint(world, joint)

        // It is necessary to transfer all joints to the static set
        // so they can be added to the constraint graph below and acquire consistent colors.
        let jointSourceSet = b3GetSolverSet(world, joint.pointee.setIndex)
        b3TransferJoint(world, staticSet, jointSourceSet, joint)
    }

    // Stage 5: change the body type and transfer body
    body.pointee.type = type

    if type == b3_dynamicBody {
        body.pointee.flags |= b3_dynamicFlag
    } else {
        body.pointee.flags &= ~b3_dynamicFlag
    }

    let awakeSet = b3GetSolverSet(world, b3_awakeSet)
    let sourceSet = b3GetSolverSet(world, body.pointee.setIndex)
    let targetSet = type == b3_staticBody ? staticSet : awakeSet

    // Transfer body
    b3TransferBody(world, targetSet, sourceSet, body)

    // Stage 6: update island participation for the body
    if originalType == b3_staticBody {
        // Create island for body
        b3CreateIslandForBody(world, b3_awakeSet, body)
    } else if type == b3_staticBody {
        // Remove body from island.
        b3RemoveBodyFromIsland(world, body)
    }

    // Stage 7: Transfer joints to the target set
    jointKey = body.pointee.headJointKey
    while jointKey != B3_NULL_INDEX {
        let jointId = jointKey >> 1
        let edgeIndex = jointKey & 1

        let joint = b3Array_Get(world.pointee.joints, jointId)

        jointKey = joint.pointee.edges[Int(edgeIndex)].nextKey

        // Joint may be disabled by other body
        if joint.pointee.setIndex == b3_disabledSet {
            continue
        }

        // All joints were transferred to the static set in an earlier stage
        B3_ASSERT(joint.pointee.setIndex == b3_staticSet)

        let bodyA = b3Array_Get(world.pointee.bodies, joint.pointee.edges[0].bodyId)
        let bodyB = b3Array_Get(world.pointee.bodies, joint.pointee.edges[1].bodyId)
        B3_ASSERT(bodyA.pointee.setIndex == b3_staticSet || bodyA.pointee.setIndex == b3_awakeSet)
        B3_ASSERT(bodyB.pointee.setIndex == b3_staticSet || bodyB.pointee.setIndex == b3_awakeSet)

        if bodyA.pointee.type == b3_dynamicBody || bodyB.pointee.type == b3_dynamicBody {
            b3TransferJoint(world, awakeSet, staticSet, joint)
        }
    }

    // Recreate shape proxies in broadphase
    let transform = b3GetBodyTransformQuick(world, body)
    var shapeId = body.pointee.headShapeId
    while shapeId != B3_NULL_INDEX {
        let shape = b3Array_Get(world.pointee.shapes, shapeId)

        // Setting the body type is not supported for bodies with compound shapes
        B3_ASSERT(shape.pointee.type != b3_compoundShape)

        shapeId = shape.pointee.nextShapeId
        b3DestroyShapeProxy(shape, &world.pointee.broadPhase)
        let forcePairCreation = true
        b3CreateShapeProxy(world, shape, type, transform, forcePairCreation)
    }

    // Relink all joints
    jointKey = body.pointee.headJointKey
    while jointKey != B3_NULL_INDEX {
        let jointId = jointKey >> 1
        let edgeIndex = jointKey & 1

        let joint = b3Array_Get(world.pointee.joints, jointId)
        jointKey = joint.pointee.edges[Int(edgeIndex)].nextKey

        let otherEdgeIndex = edgeIndex ^ 1
        let otherBodyId = joint.pointee.edges[Int(otherEdgeIndex)].bodyId
        let otherBody = b3Array_Get(world.pointee.bodies, otherBodyId)

        if otherBody.pointee.setIndex == b3_disabledSet {
            continue
        }

        if body.pointee.type != b3_dynamicBody && otherBody.pointee.type != b3_dynamicBody {
            continue
        }

        b3LinkJoint(world, joint)
    }

    b3SyncBodyFlags(world, body)

    // Body type affects the mass
    b3UpdateBodyMassData(world, body)

    b3ValidateSolverSets(world)
    b3ValidateIsland(world, body.pointee.islandId)

    world.pointee.locked = false
}

// MARK: Name and user data

public func b3Body_SetName(_ bodyId: b3BodyId, _ name: UnsafePointer<CChar>?) {
    let world = b3GetWorld(Int32(bodyId.world0))

    let body = b3GetBodyFullId(world, bodyId)
    body.pointee.nameId = b3AddName(&world.pointee.names, name)
}

/// The body's name, in the world's name cache, or "" if it has none.
public func b3Body_GetName(_ bodyId: b3BodyId) -> UnsafePointer<CChar>? {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    // A string literal is stored with a terminating zero, as C's.
    let empty = UnsafeRawPointer(b3_emptyName.utf8Start).assumingMemoryBound(to: CChar.self)
    return b3FindNameWithDefault(world.pointee.names, body.pointee.nameId, empty)
}

public func b3Body_SetUserData(_ bodyId: b3BodyId, _ userData: UnsafeMutableRawPointer?) {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    body.pointee.userData = userData
}

public func b3Body_GetUserData(_ bodyId: b3BodyId) -> UnsafeMutableRawPointer? {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    return body.pointee.userData
}

// MARK: Mass

public func b3Body_GetMass(_ bodyId: b3BodyId) -> Float {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    return body.pointee.mass
}

public func b3Body_GetLocalRotationalInertia(_ bodyId: b3BodyId) -> b3Matrix3 {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    let bodySim = b3GetBodySim(world, body)
    return bodySim.pointee.inertia
}

public func b3Body_GetInverseMass(_ bodyId: b3BodyId) -> Float {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    let sim = b3GetBodySim(world, body)
    return sim.pointee.invMass
}

public func b3Body_GetWorldInverseRotationalInertia(_ bodyId: b3BodyId) -> b3Matrix3 {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    let sim = b3GetBodySim(world, body)
    return sim.pointee.invInertiaWorld
}

public func b3Body_GetLocalCenter(_ bodyId: b3BodyId) -> b3Vec3 {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    let bodySim = b3GetBodySim(world, body)
    return bodySim.pointee.localCenter
}

public func b3Body_GetWorldCenter(_ bodyId: b3BodyId) -> b3Pos {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    let bodySim = b3GetBodySim(world, body)
    return bodySim.pointee.center
}

public func b3Body_SetMassData(_ bodyId: b3BodyId, _ massData: b3MassData) {
    guard B3_CHECK_INPUT(b3IsValidFloat(massData.mass) && massData.mass >= 0.0) else { return }
    guard B3_CHECK_INPUT(b3IsValidMatrix3(massData.inertia)) else { return }
    guard B3_CHECK_INPUT(b3IsValidVec3(massData.center)) else { return }

    guard let world = b3GetUnlockedWorld(Int32(bodyId.world0)) else {
        return
    }

    let body = b3GetBodyFullId(world, bodyId)
    let bodySim = b3GetBodySim(world, body)

    // Mass is no longer dirty
    body.pointee.flags &= ~b3_dirtyMass
    b3SyncBodyFlags(world, body)

    body.pointee.mass = massData.mass
    bodySim.pointee.localCenter = massData.center

    let oldCenter = bodySim.pointee.center
    let center = b3TransformWorldPoint(bodySim.pointee.transform, massData.center)
    bodySim.pointee.center = center
    bodySim.pointee.center0 = center
    bodySim.pointee.invMass = body.pointee.mass > 0.0 ? 1.0 / body.pointee.mass : 0.0
    bodySim.pointee.inertia = massData.inertia

    // Update center of mass velocity
    if let state = b3GetBodyState(world, body) {
        let deltaLinear = b3Cross(state.pointee.angularVelocity, b3SubPos(bodySim.pointee.center, oldCenter))
        state.pointee.linearVelocity = b3Add(state.pointee.linearVelocity, deltaLinear)
    }

    b3UpdateInverseInertia(bodySim)
    b3UpdateIsotropicInertia(world, body, bodySim)

    // Update extents using supplied mass center.
    bodySim.pointee.minExtent = B3_HUGE
    bodySim.pointee.maxExtent = b3Vec3_zero
    var shapeId = body.pointee.headShapeId
    while shapeId != B3_NULL_INDEX {
        let s = b3Array_Get(world.pointee.shapes, shapeId)
        let extent = b3ComputeShapeExtent(s.pointee, massData.center)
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
}

public func b3Body_GetMassData(_ bodyId: b3BodyId) -> b3MassData {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    let bodySim = b3GetBodySim(world, body)
    let massData = b3MassData(mass: body.pointee.mass, center: bodySim.pointee.localCenter, inertia: bodySim.pointee.inertia)
    return massData
}

public func b3Body_ApplyMassFromShapes(_ bodyId: b3BodyId) {
    guard let world = b3GetUnlockedWorld(Int32(bodyId.world0)) else {
        return
    }

    let body = b3GetBodyFullId(world, bodyId)
    b3UpdateBodyMassData(world, body)
}

// MARK: Damping and gravity

public func b3Body_SetLinearDamping(_ bodyId: b3BodyId, _ linearDamping: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(linearDamping) && linearDamping >= 0.0) else { return }

    guard let world = b3GetUnlockedWorld(Int32(bodyId.world0)) else {
        return
    }

    let body = b3GetBodyFullId(world, bodyId)
    let bodySim = b3GetBodySim(world, body)
    bodySim.pointee.linearDamping = linearDamping
}

public func b3Body_GetLinearDamping(_ bodyId: b3BodyId) -> Float {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    let bodySim = b3GetBodySim(world, body)
    return bodySim.pointee.linearDamping
}

public func b3Body_SetAngularDamping(_ bodyId: b3BodyId, _ angularDamping: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(angularDamping) && angularDamping >= 0.0) else { return }

    guard let world = b3GetUnlockedWorld(Int32(bodyId.world0)) else {
        return
    }

    let body = b3GetBodyFullId(world, bodyId)
    let bodySim = b3GetBodySim(world, body)
    bodySim.pointee.angularDamping = angularDamping
}

public func b3Body_GetAngularDamping(_ bodyId: b3BodyId) -> Float {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    let bodySim = b3GetBodySim(world, body)
    return bodySim.pointee.angularDamping
}

public func b3Body_SetGravityScale(_ bodyId: b3BodyId, _ gravityScale: Float) {
    B3_ASSERT(b3Body_IsValid(bodyId))
    guard B3_CHECK_INPUT(b3IsValidFloat(gravityScale)) else { return }

    guard let world = b3GetUnlockedWorld(Int32(bodyId.world0)) else {
        return
    }

    let body = b3GetBodyFullId(world, bodyId)
    let bodySim = b3GetBodySim(world, body)
    bodySim.pointee.gravityScale = gravityScale
}

public func b3Body_GetGravityScale(_ bodyId: b3BodyId) -> Float {
    B3_ASSERT(b3Body_IsValid(bodyId))
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    let bodySim = b3GetBodySim(world, body)
    return bodySim.pointee.gravityScale
}

// MARK: Sleep

public func b3Body_IsAwake(_ bodyId: b3BodyId) -> Bool {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    return body.pointee.setIndex == b3_awakeSet
}

public func b3Body_SetAwake(_ bodyId: b3BodyId, _ awake: Bool) {
    guard let world = b3GetUnlockedWorld(Int32(bodyId.world0)) else {
        return
    }

    world.pointee.locked = true

    let body = b3GetBodyFullId(world, bodyId)

    if awake && body.pointee.setIndex >= b3_firstSleepingSet {
        b3WakeBody(world, body)
    } else if awake == false && body.pointee.setIndex == b3_awakeSet {
        let island = b3Array_Get(world.pointee.islands, body.pointee.islandId)
        if island.pointee.constraintRemoveCount > 0 {
            // Must split the island before sleeping. This is expensive.
            b3SplitIsland(world, body.pointee.islandId)
        }

        b3TrySleepIsland(world, body.pointee.islandId)
    }

    world.pointee.locked = false
}

public func b3Body_IsEnabled(_ bodyId: b3BodyId) -> Bool {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    return body.pointee.setIndex != b3_disabledSet
}

public func b3Body_IsSleepEnabled(_ bodyId: b3BodyId) -> Bool {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    return (body.pointee.flags & b3_enableSleep) == b3_enableSleep
}

public func b3Body_SetSleepThreshold(_ bodyId: b3BodyId, _ sleepThreshold: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(sleepThreshold) && sleepThreshold >= 0.0) else { return }

    let world = b3GetWorld(Int32(bodyId.world0))

    let body = b3GetBodyFullId(world, bodyId)
    body.pointee.sleepThreshold = sleepThreshold
}

public func b3Body_GetSleepThreshold(_ bodyId: b3BodyId) -> Float {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    return body.pointee.sleepThreshold
}

public func b3Body_SetSafetyFactor(_ bodyId: b3BodyId, _ safetyFactor: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(safetyFactor) && safetyFactor >= 0.0) else { return }

    guard let world = b3GetUnlockedWorld(Int32(bodyId.world0)) else {
        return
    }

    let body = b3GetBodyFullId(world, bodyId)
    body.pointee.safetyFactor = safetyFactor
}

public func b3Body_GetSafetyFactor(_ bodyId: b3BodyId) -> Float {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    return body.pointee.safetyFactor
}

public func b3Body_EnableSleep(_ bodyId: b3BodyId, _ enableSleep: Bool) {
    guard let world = b3GetUnlockedWorld(Int32(bodyId.world0)) else {
        return
    }

    let body = b3GetBodyFullId(world, bodyId)

    let flag = (body.pointee.flags & b3_enableSleep) == b3_enableSleep
    if enableSleep == flag {
        return
    }

    world.pointee.locked = true

    body.pointee.flags = enableSleep ? body.pointee.flags | b3_enableSleep : body.pointee.flags & ~b3_enableSleep
    b3SyncBodyFlags(world, body)

    if enableSleep == false {
        b3WakeBody(world, body)
    }

    world.pointee.locked = false
}

// MARK: Enable and disable

// Disabling a body requires a lot of detailed bookkeeping, but it is a valuable feature.
// The most challenging aspect that joints may connect to bodies that are not disabled.
public func b3Body_Disable(_ bodyId: b3BodyId) {
    guard let world = b3GetUnlockedWorld(Int32(bodyId.world0)) else {
        return
    }

    world.pointee.locked = true

    let body = b3GetBodyFullId(world, bodyId)
    if body.pointee.setIndex == b3_disabledSet {
        world.pointee.locked = false
        return
    }

    // Destroy contacts and wake bodies touching this body. This avoid floating bodies.
    // This is necessary even for static bodies.
    let wakeBodies = true
    b3DestroyBodyContacts(world, body, wakeBodies)

    // The current solver set of the body
    let set = b3GetSolverSet(world, body.pointee.setIndex)

    // Disabled bodies and connected joints are moved to the disabled set
    let disabledSet = b3GetSolverSet(world, b3_disabledSet)

    // Unlink joints and transfer them to the disabled set
    var jointKey = body.pointee.headJointKey
    while jointKey != B3_NULL_INDEX {
        let jointId = jointKey >> 1
        let edgeIndex = jointKey & 1

        let joint = b3Array_Get(world.pointee.joints, jointId)
        jointKey = joint.pointee.edges[Int(edgeIndex)].nextKey

        // joint may already be disabled by other body
        if joint.pointee.setIndex == b3_disabledSet {
            continue
        }

        B3_ASSERT(
            joint.pointee.setIndex == set.pointee.setIndex || set.pointee.setIndex == b3_staticSet
                || joint.pointee.setIndex == b3_staticSet
        )

        // Remove joint from island
        b3UnlinkJoint(world, joint)

        // Transfer joint to disabled set
        let jointSet = b3GetSolverSet(world, joint.pointee.setIndex)
        b3TransferJoint(world, disabledSet, jointSet, joint)
    }

    // Remove shapes from broad-phase
    var shapeId = body.pointee.headShapeId
    while shapeId != B3_NULL_INDEX {
        let shape = b3Array_Get(world.pointee.shapes, shapeId)
        shapeId = shape.pointee.nextShapeId
        b3DestroyShapeProxy(shape, &world.pointee.broadPhase)
    }

    // Disabled bodies are not in an island. If the island becomes empty it will be destroyed.
    b3RemoveBodyFromIsland(world, body)

    // Transfer body sim
    b3TransferBody(world, disabledSet, set, body)

    b3ValidateConnectivity(world)
    b3ValidateSolverSets(world)

    world.pointee.locked = false
}

public func b3Body_Enable(_ bodyId: b3BodyId) {
    guard let world = b3GetUnlockedWorld(Int32(bodyId.world0)) else {
        return
    }

    let body = b3GetBodyFullId(world, bodyId)
    if body.pointee.setIndex != b3_disabledSet {
        return
    }

    let disabledSet = b3GetSolverSet(world, b3_disabledSet)
    let setId = body.pointee.type == b3_staticBody ? b3_staticSet : b3_awakeSet
    let targetSet = b3GetSolverSet(world, setId)

    b3TransferBody(world, targetSet, disabledSet, body)

    let transform = b3GetBodyTransformQuick(world, body)

    // Add shapes to broad-phase
    let proxyType = body.pointee.type
    let forcePairCreation = true
    var shapeId = body.pointee.headShapeId
    while shapeId != B3_NULL_INDEX {
        let shape = b3Array_Get(world.pointee.shapes, shapeId)
        shapeId = shape.pointee.nextShapeId

        b3CreateShapeProxy(world, shape, proxyType, transform, forcePairCreation)
    }

    if setId != b3_staticSet {
        b3CreateIslandForBody(world, setId, body)
    }

    // Transfer joints. If the other body is disabled, don't transfer.
    // If the other body is sleeping, wake it.
    var jointKey = body.pointee.headJointKey
    while jointKey != B3_NULL_INDEX {
        let jointId = jointKey >> 1
        let edgeIndex = jointKey & 1

        let joint = b3Array_Get(world.pointee.joints, jointId)
        B3_ASSERT(joint.pointee.setIndex == b3_disabledSet)
        B3_ASSERT(joint.pointee.islandId == B3_NULL_INDEX)

        jointKey = joint.pointee.edges[Int(edgeIndex)].nextKey

        let bodyA = b3Array_Get(world.pointee.bodies, joint.pointee.edges[0].bodyId)
        let bodyB = b3Array_Get(world.pointee.bodies, joint.pointee.edges[1].bodyId)

        if bodyA.pointee.setIndex == b3_disabledSet || bodyB.pointee.setIndex == b3_disabledSet {
            // one body is still disabled
            continue
        }

        // Transfer joint first
        let jointSetId: Int32
        if bodyA.pointee.type != b3_dynamicBody && bodyB.pointee.type != b3_dynamicBody {
            jointSetId = b3_staticSet
        } else if bodyA.pointee.setIndex == b3_staticSet {
            jointSetId = bodyB.pointee.setIndex
        } else {
            jointSetId = bodyA.pointee.setIndex
        }

        let jointSet = b3GetSolverSet(world, jointSetId)
        b3TransferJoint(world, jointSet, disabledSet, joint)

        // Now that the joint is in the correct set, I can link the joint in the island.
        if jointSetId != b3_staticSet {
            b3LinkJoint(world, joint)
        }
    }

    b3ValidateSolverSets(world)
}

// MARK: Flags

public func b3Body_SetFixedRotation(_ bodyId: b3BodyId, _ flag: Bool) {
    guard let world = b3GetUnlockedWorld(Int32(bodyId.world0)) else {
        return
    }

    let body = b3GetBodyFullId(world, bodyId)
    let fixedRotation = (body.pointee.flags & b3_fixedRotation) != 0
    if fixedRotation == flag {
        return
    }

    if flag {
        body.pointee.flags |= b3_fixedRotation
    } else {
        body.pointee.flags &= ~b3_fixedRotation
    }

    b3SyncBodyFlags(world, body)

    if let state = b3GetBodyState(world, body), flag {
        state.pointee.angularVelocity = b3Vec3_zero
    }

    let bodySim = b3GetBodySim(world, body)
    b3UpdateInverseInertia(bodySim)
    b3UpdateIsotropicInertia(world, body, bodySim)
}

public func b3Body_IsFixedRotation(_ bodyId: b3BodyId) -> Bool {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    return (body.pointee.flags & b3_fixedRotation) != 0
}

public func b3Body_SetBullet(_ bodyId: b3BodyId, _ flag: Bool) {
    guard let world = b3GetUnlockedWorld(Int32(bodyId.world0)) else {
        return
    }

    let newFlag: UInt32 = flag ? b3_isBullet : 0

    let body = b3GetBodyFullId(world, bodyId)
    if (body.pointee.flags & b3_isBullet) == newFlag {
        return
    }

    body.pointee.flags &= ~b3_isBullet
    body.pointee.flags |= newFlag

    b3SyncBodyFlags(world, body)
}

public func b3Body_IsBullet(_ bodyId: b3BodyId) -> Bool {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    return (body.pointee.flags & b3_isBullet) != 0
}

public func b3Body_AllowFastRotation(_ bodyId: b3BodyId, _ flag: Bool) {
    guard let world = b3GetUnlockedWorld(Int32(bodyId.world0)) else {
        return
    }

    let newFlag: UInt32 = flag ? b3_allowFastRotation : 0

    let body = b3GetBodyFullId(world, bodyId)
    if (body.pointee.flags & b3_allowFastRotation) == newFlag {
        return
    }

    body.pointee.flags &= ~b3_allowFastRotation
    body.pointee.flags |= newFlag

    b3SyncBodyFlags(world, body)
}

public func b3Body_IsFastRotationAllowed(_ bodyId: b3BodyId) -> Bool {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    return (body.pointee.flags & b3_allowFastRotation) != 0
}

public func b3Body_EnableContactRecycling(_ bodyId: b3BodyId, _ flag: Bool) {
    guard let world = b3GetUnlockedWorld(Int32(bodyId.world0)) else {
        return
    }

    let newFlag: UInt32 = flag ? b3_enableContactRecycling : 0

    let body = b3GetBodyFullId(world, bodyId)
    if (body.pointee.flags & b3_enableContactRecycling) == newFlag {
        return
    }

    body.pointee.flags &= ~b3_enableContactRecycling
    body.pointee.flags |= newFlag

    b3SyncBodyFlags(world, body)
}

public func b3Body_IsContactRecyclingEnabled(_ bodyId: b3BodyId) -> Bool {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    return (body.pointee.flags & b3_enableContactRecycling) != 0
}

public func b3Body_EnableHitEvents(_ bodyId: b3BodyId, _ flag: Bool) {
    let world = b3GetWorld(Int32(bodyId.world0))

    let body = b3GetBodyFullId(world, bodyId)
    let hitEvents = UInt8(b3_enableHitEvents.rawValue)
    var shapeId = body.pointee.headShapeId
    while shapeId != B3_NULL_INDEX {
        let shape = b3Array_Get(world.pointee.shapes, shapeId)
        shape.pointee.flags = flag ? shape.pointee.flags | hitEvents : shape.pointee.flags & ~hitEvents
        shapeId = shape.pointee.nextShapeId
    }
}

// MARK: World, shapes and joints

public func b3Body_GetWorld(_ bodyId: b3BodyId) -> b3WorldId {
    let world = b3GetWorld(Int32(bodyId.world0))
    return b3WorldId(index1: bodyId.world0 &+ 1, generation: world.pointee.generation)
}

public func b3Body_GetShapeCount(_ bodyId: b3BodyId) -> Int32 {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    return body.pointee.shapeCount
}

public func b3Body_GetShapes(_ bodyId: b3BodyId, _ shapeArray: UnsafeMutablePointer<b3ShapeId>, _ capacity: Int32) -> Int32 {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    var shapeId = body.pointee.headShapeId
    var shapeCount: Int32 = 0
    while shapeId != B3_NULL_INDEX && shapeCount < capacity {
        let shape = b3Array_Get(world.pointee.shapes, shapeId)
        let id = b3ShapeId(index1: shape.pointee.id + 1, world0: bodyId.world0, generation: shape.pointee.generation)
        shapeArray[Int(shapeCount)] = id
        shapeCount += 1

        shapeId = shape.pointee.nextShapeId
    }

    return shapeCount
}

public func b3Body_GetJointCount(_ bodyId: b3BodyId) -> Int32 {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    return body.pointee.jointCount
}

public func b3Body_GetJoints(_ bodyId: b3BodyId, _ jointArray: UnsafeMutablePointer<b3JointId>, _ capacity: Int32) -> Int32 {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    var jointKey = body.pointee.headJointKey

    var jointCount: Int32 = 0
    while jointKey != B3_NULL_INDEX && jointCount < capacity {
        let jointId = jointKey >> 1
        let edgeIndex = jointKey & 1

        let joint = b3Array_Get(world.pointee.joints, jointId)

        let id = b3JointId(index1: jointId + 1, world0: bodyId.world0, generation: joint.pointee.generation)
        jointArray[Int(jointCount)] = id
        jointCount += 1

        jointKey = joint.pointee.edges[Int(edgeIndex)].nextKey
    }

    return jointCount
}

// MARK: Extents

public func b3Body_GetMinExtent(_ bodyId: b3BodyId) -> Float {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    let bodySim = b3GetBodySim(world, body)
    return bodySim.pointee.minExtent
}

public func b3Body_GetMaxExtent(_ bodyId: b3BodyId) -> b3Vec3 {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    let bodySim = b3GetBodySim(world, body)
    return bodySim.pointee.maxExtent
}

public func b3Body_GetMaxExtentOrigin(_ bodyId: b3BodyId) -> b3Vec3 {
    let world = b3GetWorld(Int32(bodyId.world0))
    let body = b3GetBodyFullId(world, bodyId)
    let bodySim = b3GetBodySim(world, body)
    return b3Add(bodySim.pointee.maxExtent, b3Abs(bodySim.pointee.localCenter))
}
