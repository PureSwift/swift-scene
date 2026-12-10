//
//  WorldShape.swift
//  Physics3D
//
//  Box3D's shape.c, the functions that touch the world (lines 19-606 and
//  1025-1080, and `b3GetShapeUserMaterialId` at 2438): creating and
//  destroying shapes, their broad-phase proxies and allocations, and the
//  user material id of a hit. SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  The public `b3Shape_*` functions are in WorldShape+API.swift. The
//  world-free functions of shape.c are in Shape.swift and ShapeProxy.swift.
//
//  Recording (`B3_REC*`, `b3RecIntern*`) is left out. Definitions and
//  spheres and capsules C passes by `const` pointer are values, as
//  Physics2D takes them; the geometry blobs (hull, mesh, height field and
//  compound data), which a shape points to, stay pointers. `b3GetWorld`
//  returns a world that is never NULL, so C's NULL checks after it are left
//  out.
//
//  `b3ComputeShapeMargin`, `b3UpdateShapeAABBs` and the `b3IsValid*`
//  functions are static in C; here they are internal so the tests can check
//  them against copies of C's.
//

/// C's static `b3GetShape`: the shape of an id, validated.
@inline(__always)
func b3GetShape(_ world: UnsafeMutablePointer<b3World>, _ shapeId: b3ShapeId) -> UnsafeMutablePointer<b3Shape> {
    let id = shapeId.index1 - 1
    let shape = b3Array_Get(world.pointee.shapes, id)
    B3_ASSERT(shape.pointee.id == id && shape.pointee.generation == shapeId.generation)
    return shape
}

/// A shape flag as the byte `b3Shape.flags` keeps.
@inline(__always)
func b3ShapeFlagBits(_ flag: b3ShapeFlags) -> UInt8 {
    UInt8(truncatingIfNeeded: flag.rawValue)
}

func b3ComputeShapeMargin(_ shape: UnsafeMutablePointer<b3Shape>) -> Float {
    var margin: Float = 0.0

    switch shape.pointee.type {
    case b3_sphereShape:
        margin = shape.pointee.sphere.radius

    case b3_capsuleShape:
        let capsule = shape.pointee.capsule
        margin = 0.5 * b3Distance(capsule.center2, capsule.center1) + capsule.radius

    case b3_hullShape:
        let hull = shape.pointee.hull!
        let points = b3GetHullPoints(hull)!
        var maxExtentSqr: Float = 0.0
        let count = hull.pointee.vertexCount
        for i in 0 ..< Int(count) {
            let distSqr = b3DistanceSquared(points[i], hull.pointee.center)
            maxExtentSqr = b3MaxFloat(maxExtentSqr, distSqr)
        }
        margin = maxExtentSqr.squareRoot()

    case b3_meshShape, b3_heightShape, b3_compoundShape:
        // Static-only shapes: broadphase uses speculative distance for static
        // proxies, so the per-shape margin is never consumed in practice.
        // Return the cap so any incidental use is generous.
        return B3_MAX_AABB_MARGIN

    default:
        B3_VALIDATE(false)
        return B3_MAX_AABB_MARGIN
    }

    return b3MinFloat(B3_MAX_AABB_MARGIN, B3_AABB_MARGIN_FRACTION * margin)
}

func b3UpdateShapeAABBs(
    _ shape: UnsafeMutablePointer<b3Shape>, _ fatAABB: UnsafeMutablePointer<b3AABB>, _ transform: b3WorldTransform,
    _ proxyType: b3BodyType
) {
    // Compute a bounding box with a speculative margin
    let speculativeDistance = B3_SPECULATIVE_DISTANCE
    let aabbMargin = shape.pointee.aabbMargin

    let aabb = b3ComputeFatShapeAABB(shape.pointee, transform, speculativeDistance)
    shape.pointee.aabb = aabb

    // Smaller margin for static bodies. Cannot be zero due to TOI tolerance.
    let margin = proxyType == b3_staticBody ? speculativeDistance : aabbMargin
    fatAABB.pointee = b3AABB_Inflate(aabb, margin)
}

private func b3CreateShapeInternal(
    _ world: UnsafeMutablePointer<b3World>, _ body: UnsafeMutablePointer<b3Body>, _ bodyTransform: b3WorldTransform,
    _ def: b3ShapeDef, _ geometry: UnsafeRawPointer, _ shapeType: b3ShapeType, _ shapeTransform: b3Transform, _ scale: b3Vec3,
    _ haveShapeTransform: Bool
) -> UnsafeMutablePointer<b3Shape>? {
    let shapeId = b3AllocId(&world.pointee.shapeIdPool)

    if shapeId == world.pointee.shapes.count {
        b3Array_Push(&world.pointee.shapes, b3Shape())
        b3Array_Push(&world.pointee.fatAABBs, b3AABB())
    } else {
        B3_ASSERT(world.pointee.shapes[shapeId].id == B3_NULL_INDEX)
    }

    B3_ASSERT(world.pointee.fatAABBs.count == world.pointee.shapes.count)

    let shape = b3Array_Get(world.pointee.shapes, shapeId)

    switch shapeType {
    case b3_capsuleShape:
        shape.pointee.capsule = geometry.assumingMemoryBound(to: b3Capsule.self).pointee

    case b3_compoundShape:
        // Compounds must be a static and not a sensor
        B3_ASSERT(body.pointee.type == b3_staticBody)
        B3_ASSERT(def.isSensor == false)
        shape.pointee.compound = geometry.assumingMemoryBound(to: b3CompoundData.self)

    case b3_sphereShape:
        shape.pointee.sphere = geometry.assumingMemoryBound(to: b3Sphere.self).pointee

    case b3_hullShape:
        if haveShapeTransform {
            // The transform and non-uniform scale are baked into fresh data, then shared.
            guard let baked = b3CloneAndTransformHull(geometry.assumingMemoryBound(to: b3HullData.self), shapeTransform, scale) else {
                // This can fail to produce a valid hull in extreme cases
                b3FreeId(&world.pointee.shapeIdPool, shapeId)
                shape.pointee.id = B3_NULL_INDEX
                return nil
            }

            shape.pointee.hull = b3AddOwnedHullToDatabase(world, baked)
        } else {
            shape.pointee.hull = b3AddHullToDatabase(world, geometry.assumingMemoryBound(to: b3HullData.self))
        }

    case b3_meshShape:
        shape.pointee.mesh = b3Mesh(data: geometry.assumingMemoryBound(to: b3MeshData.self), scale: b3SafeScale(scale))

    case b3_heightShape:
        shape.pointee.heightField = geometry.assumingMemoryBound(to: b3HeightFieldData.self)

    default:
        B3_ASSERT(false)
    }

    shape.pointee.id = shapeId
    shape.pointee.bodyId = body.pointee.id
    shape.pointee.type = shapeType
    shape.pointee.density = def.density
    shape.pointee.explosionScale = def.explosionScale
    shape.pointee.filter = def.filter
    shape.pointee.userData = def.userData
    shape.pointee.userShape = nil
    shape.pointee.flags = 0
    shape.pointee.flags |= def.enableSensorEvents ? b3ShapeFlagBits(b3_enableSensorEvents) : 0
    shape.pointee.flags |= def.enableContactEvents ? b3ShapeFlagBits(b3_enableContactEvents) : 0
    shape.pointee.flags |= def.enableCustomFiltering ? b3ShapeFlagBits(b3_enableCustomFiltering) : 0
    shape.pointee.flags |= def.enableHitEvents ? b3ShapeFlagBits(b3_enableHitEvents) : 0
    shape.pointee.flags |= def.enablePreSolveEvents ? b3ShapeFlagBits(b3_enablePreSolveEvents) : 0
    shape.pointee.flags |= def.enableSpeculativeContact ? b3ShapeFlagBits(b3_enableSpeculative) : 0
    shape.pointee.proxyKey = B3_NULL_INDEX
    shape.pointee.localCentroid = b3GetShapeCentroid(shape.pointee)
    shape.pointee.aabbMargin = b3ComputeShapeMargin(shape)
    shape.pointee.aabb = b3AABB(lowerBound: b3Vec3_zero, upperBound: b3Vec3_zero)
    world.pointee.fatAABBs[shapeId] = b3AABB(lowerBound: b3Vec3_zero, upperBound: b3Vec3_zero)
    shape.pointee.nameId = b3AddName(&world.pointee.names, def.name)
    shape.pointee.generation &+= 1

    if shape.pointee.type == b3_compoundShape {
        world.pointee.compoundShapeCount += 1

        // Own a copy of the compound materials so every shape frees its array the same way. Compounds
        // are few, so the copy is cheap and avoids aliasing the geometry blob.
        let materialCount = shape.pointee.compound!.pointee.materialCount
        shape.pointee.materialCount = materialCount
        let materials = b3AllocMaterials(materialCount)
        if let materials, let source = b3GetCompoundMaterials(shape.pointee.compound!) {
            materials.update(from: source, count: Int(materialCount))
        }
        shape.pointee.materials = materials
    } else if def.materialCount > 1, let defMaterials = def.materials {
        // Per triangle materials need a heap array.
        shape.pointee.materialCount = def.materialCount
        let materials = b3AllocMaterials(def.materialCount)
        materials!.update(from: defMaterials, count: Int(def.materialCount))
        shape.pointee.materials = materials
    } else {
        // The common case is one material, stored inline with no allocation.
        if def.materialCount == 1, let defMaterials = def.materials {
            shape.pointee.material = defMaterials[0]
        } else {
            shape.pointee.material = def.baseMaterial
        }
        shape.pointee.materialCount = 1
        shape.pointee.materials = nil
    }

    if body.pointee.setIndex != b3_disabledSet {
        let proxyType = body.pointee.type
        let forcePairCreation = def.invokeContactCreation && shape.pointee.type != b3_compoundShape
        b3CreateShapeProxy(world, shape, proxyType, bodyTransform, forcePairCreation)
    }

    // Add to shape doubly linked list
    if body.pointee.headShapeId != B3_NULL_INDEX {
        let headShape = b3Array_Get(world.pointee.shapes, body.pointee.headShapeId)
        headShape.pointee.prevShapeId = shapeId
    }

    shape.pointee.prevShapeId = B3_NULL_INDEX
    shape.pointee.nextShapeId = body.pointee.headShapeId
    body.pointee.headShapeId = shapeId
    body.pointee.shapeCount += 1

    if def.isSensor {
        shape.pointee.sensorIndex = world.pointee.sensors.count
        let sensor = b3Array_Emplace(&world.pointee.sensors)
        sensor.initialize(to: b3Sensor())
        b3Array_CreateN(&sensor.pointee.hits, 4)
        b3Array_CreateN(&sensor.pointee.overlaps1, 16)
        b3Array_CreateN(&sensor.pointee.overlaps2, 16)
        sensor.pointee.shapeId = shapeId
    } else {
        shape.pointee.sensorIndex = B3_NULL_INDEX
    }

    b3ValidateSolverSets(world)

    return shape
}

/// C's `b3Alloc( count * sizeof( b3SurfaceMaterial ) )`.
@inline(__always)
private func b3AllocMaterials(_ count: Int32) -> UnsafeMutablePointer<b3SurfaceMaterial>? {
    b3Alloc(Int(count) * MemoryLayout<b3SurfaceMaterial>.stride)?.bindMemory(to: b3SurfaceMaterial.self, capacity: Int(count))
}

func b3IsValidMaterial(_ material: b3SurfaceMaterial) -> Bool {
    b3IsValidFloat(material.friction) && material.friction >= 0.0 && b3IsValidFloat(material.restitution)
        && material.restitution >= 0.0 && b3IsValidFloat(material.rollingResistance)
        && material.rollingResistance >= 0.0 && b3IsValidVec3(material.tangentVelocity)
}

func b3IsValidSphere(_ sphere: b3Sphere) -> Bool {
    b3IsValidVec3(sphere.center) && b3IsValidFloat(sphere.radius) && sphere.radius >= 0.0
}

func b3IsValidCapsule(_ capsule: b3Capsule) -> Bool {
    b3IsValidVec3(capsule.center1) && b3IsValidVec3(capsule.center2) && b3IsValidFloat(capsule.radius)
        && capsule.radius >= 0.0
}

private func b3CreateShape(
    _ bodyId: b3BodyId, _ def: b3ShapeDef, _ geometry: UnsafeRawPointer, _ shapeType: b3ShapeType, _ transform: b3Transform,
    _ scale: b3Vec3, _ haveTransform: Bool
) -> b3ShapeId {
    B3_CHECK_DEF(def.internalValue)
    guard B3_CHECK_INPUT(b3IsValidFloat(def.density) && def.density >= 0.0) else { return b3_nullShapeId }
    guard B3_CHECK_INPUT(b3IsValidMaterial(def.baseMaterial)) else { return b3_nullShapeId }

    guard let world = b3GetUnlockedWorld(Int32(bodyId.world0)) else {
        return b3ShapeId()
    }

    if world.pointee.shapes.count == B3_MAX_SHAPES && world.pointee.shapeIdPool.freeArray.count == 0 {
        B3_ASSERT(false)
        return b3_nullShapeId
    }

    let body = b3GetBodyFullId(world, bodyId)
    if body.pointee.type != b3_staticBody && (shapeType == b3_compoundShape || shapeType == b3_heightShape) {
        // Compound and height shapes must be on static bodies.
        return b3_nullShapeId
    }

    world.pointee.locked = true

    let bodyTransform = b3GetBodyTransformQuick(world, body)

    guard let shape = b3CreateShapeInternal(world, body, bodyTransform, def, geometry, shapeType, transform, scale, haveTransform)
    else {
        world.pointee.locked = false
        return b3_nullShapeId
    }

    if def.updateBodyMass == true {
        b3UpdateBodyMassData(world, body)
    } else if (body.pointee.flags & b3_dirtyMass) == 0 {
        body.pointee.flags |= b3_dirtyMass
        b3SyncBodyFlags(world, body)
    }

    b3ValidateSolverSets(world)

    let id = b3ShapeId(index1: shape.pointee.id + 1, world0: bodyId.world0, generation: shape.pointee.generation)

    world.pointee.locked = false

    return id
}

/// Create a circle shape and attach it to a body. The shape definition and geometry are fully
/// cloned. Contacts are not created until the next time step.
/// @return the shape id for accessing the shape
public func b3CreateSphereShape(_ bodyId: b3BodyId, _ def: b3ShapeDef, _ sphere: b3Sphere) -> b3ShapeId {
    guard B3_CHECK_INPUT(b3IsValidSphere(sphere)) else { return b3_nullShapeId }

    return withUnsafePointer(to: sphere) {
        b3CreateShape(bodyId, def, $0, b3_sphereShape, b3Transform_identity, b3Vec3_one, false)
    }
}

/// Create a capsule shape and attach it to a body. The shape definition and geometry are fully
/// cloned. Contacts are not created until the next time step.
/// @return the shape id for accessing the shape
public func b3CreateCapsuleShape(_ bodyId: b3BodyId, _ def: b3ShapeDef, _ capsule: b3Capsule) -> b3ShapeId {
    guard B3_CHECK_INPUT(b3IsValidCapsule(capsule)) else { return b3_nullShapeId }

    let lengthSqr = b3DistanceSquared(capsule.center1, capsule.center2)
    if lengthSqr <= B3_LINEAR_SLOP * B3_LINEAR_SLOP {
        let sphere = b3Sphere(center: b3Lerp(capsule.center1, capsule.center2, 0.5), radius: capsule.radius)
        return withUnsafePointer(to: sphere) {
            b3CreateShape(bodyId, def, $0, b3_sphereShape, b3Transform_identity, b3Vec3_one, false)
        }
    }

    return withUnsafePointer(to: capsule) {
        b3CreateShape(bodyId, def, $0, b3_capsuleShape, b3Transform_identity, b3Vec3_one, false)
    }
}

/// Create a convex hull shape and attach it to a body. The shape definition is fully cloned.
/// Contacts are not created until the next time step.
/// @return the shape id for accessing the shape
public func b3CreateHullShape(_ bodyId: b3BodyId, _ def: b3ShapeDef, _ hull: UnsafePointer<b3HullData>) -> b3ShapeId {
    B3_VALIDATE(b3IsValidHull(hull))
    guard B3_CHECK_INPUT(hull.pointee.version == B3_HULL_VERSION) else { return b3_nullShapeId }
    guard B3_CHECK_INPUT(hull.pointee.hash != 0) else { return b3_nullShapeId }

    return b3CreateShape(bodyId, def, hull, b3_hullShape, b3Transform_identity, b3Vec3_one, false)
}

/// Create a convex hull shape and attach it to a body. The hull is cloned then transformed with
/// scale applied first. Use this for non-uniform or mirrored scale or a baked local transform. The
/// baked result is shared through the world hull database. The shape definition and geometry are
/// fully cloned. Contacts are not created until the next time step.
/// @return the shape id for accessing the shape
public func b3CreateTransformedHullShape(
    _ bodyId: b3BodyId, _ def: b3ShapeDef, _ hull: UnsafePointer<b3HullData>, _ transform: b3Transform, _ scale: b3Vec3
) -> b3ShapeId {
    B3_VALIDATE(b3IsValidHull(hull))
    guard B3_CHECK_INPUT(hull.pointee.version == B3_HULL_VERSION) else { return b3_nullShapeId }
    guard B3_CHECK_INPUT(hull.pointee.hash != 0) else { return b3_nullShapeId }
    guard B3_CHECK_INPUT(b3IsValidTransform(transform)) else { return b3_nullShapeId }
    guard B3_CHECK_INPUT(b3IsValidVec3(scale)) else { return b3_nullShapeId }

    return b3CreateShape(bodyId, def, hull, b3_hullShape, transform, scale, true)
}

/// Create a mesh hull shape and attach it to a body. The shape definition is fully cloned but the
/// mesh is not. Contacts are not created until the next time step. Mesh collision only creates
/// contacts on static bodies.
/// @warning this holds reference to the input mesh data which must remain valid for the lifetime of
/// this shape
/// @return the shape id for accessing the shape
public func b3CreateMeshShape(_ bodyId: b3BodyId, _ def: b3ShapeDef, _ mesh: UnsafePointer<b3MeshData>, _ scale: b3Vec3) -> b3ShapeId {
    B3_VALIDATE(b3IsValidMesh(mesh))
    guard B3_CHECK_INPUT(mesh.pointee.version == B3_MESH_VERSION) else { return b3_nullShapeId }
    guard B3_CHECK_INPUT(mesh.pointee.hash != 0) else { return b3_nullShapeId }
    guard B3_CHECK_INPUT(b3IsValidVec3(scale)) else { return b3_nullShapeId }

    return b3CreateShape(bodyId, def, mesh, b3_meshShape, b3Transform_identity, scale, true)
}

/// Create a height-field shape and attach it to a body. The shape definition is fully cloned but
/// the height field is not. Contacts are not created until the next time step. Height field is only
/// allowed on static bodies.
/// @warning this holds reference to the input height field which must remain valid for the lifetime
/// of this shape
/// @return the shape id for accessing the shape
public func b3CreateHeightFieldShape(
    _ bodyId: b3BodyId, _ def: b3ShapeDef, _ heightField: UnsafePointer<b3HeightFieldData>
) -> b3ShapeId {
    guard B3_CHECK_INPUT(heightField.pointee.version == B3_HEIGHT_FIELD_VERSION) else { return b3_nullShapeId }
    guard B3_CHECK_INPUT(heightField.pointee.hash != 0) else { return b3_nullShapeId }

    return b3CreateShape(bodyId, def, heightField, b3_heightShape, b3Transform_identity, b3Vec3_one, false)
}

/// Baked compound shapes are only allowed on static bodies.
/// Note: runtime compounds are achieved by adding multiple shapes to a body.
/// Runtime compounds can be dynamic and/or kinematic.
public func b3CreateBakedCompoundShape(
    _ bodyId: b3BodyId, _ def: b3ShapeDef, _ compound: UnsafePointer<b3CompoundData>
) -> b3ShapeId {
    guard B3_CHECK_INPUT(compound.pointee.version == B3_COMPOUND_VERSION) else { return b3_nullShapeId }

    return b3CreateShape(bodyId, def, compound, b3_compoundShape, b3Transform_identity, b3Vec3_one, false)
}

// Destroy a shape on a body. This doesn't need to be called when destroying a body.
private func b3DestroyShapeInternal(
    _ world: UnsafeMutablePointer<b3World>, _ shape: UnsafeMutablePointer<b3Shape>, _ body: UnsafeMutablePointer<b3Body>,
    _ wakeBodies: Bool
) {
    let shapeId = shape.pointee.id

    if shape.pointee.type == b3_compoundShape {
        B3_ASSERT(world.pointee.compoundShapeCount > 0)
        world.pointee.compoundShapeCount -= 1
    }

    // Remove the shape from the body's doubly linked list.
    if shape.pointee.prevShapeId != B3_NULL_INDEX {
        let prevShape = b3Array_Get(world.pointee.shapes, shape.pointee.prevShapeId)
        prevShape.pointee.nextShapeId = shape.pointee.nextShapeId
    }

    if shape.pointee.nextShapeId != B3_NULL_INDEX {
        let nextShape = b3Array_Get(world.pointee.shapes, shape.pointee.nextShapeId)
        nextShape.pointee.prevShapeId = shape.pointee.prevShapeId
    }

    if shapeId == body.pointee.headShapeId {
        body.pointee.headShapeId = shape.pointee.nextShapeId
    }

    body.pointee.shapeCount -= 1

    // Remove from broad-phase.
    b3DestroyShapeProxy(shape, &world.pointee.broadPhase)

    // Destroy any contacts associated with the shape.
    var contactKey = body.pointee.headContactKey
    while contactKey != B3_NULL_INDEX {
        let contactId = contactKey >> 1
        let edgeIndex = contactKey & 1

        let contact = b3Array_Get(world.pointee.contacts, contactId)
        contactKey = contact.pointee.edges[Int(edgeIndex)].nextKey

        if contact.pointee.shapeIdA == shapeId || contact.pointee.shapeIdB == shapeId {
            b3DestroyContact(world, contact, wakeBodies)
        }
    }

    if shape.pointee.sensorIndex != B3_NULL_INDEX {
        let sensor = b3Array_Get(world.pointee.sensors, shape.pointee.sensorIndex)
        for i in 0 ..< sensor.pointee.overlaps2.count {
            let ref = sensor.pointee.overlaps2.data! + Int(i)
            let event = b3SensorEndTouchEvent(
                sensorShapeId: b3ShapeId(index1: shapeId + 1, world0: world.pointee.worldId, generation: shape.pointee.generation),
                visitorShapeId: b3ShapeId(index1: ref.pointee.shapeId + 1, world0: world.pointee.worldId, generation: ref.pointee.generation)
            )

            let endEventArrayIndex = Int(world.pointee.endEventArrayIndex)
            b3Array_Push(&world.pointee.sensorEndEvents[endEventArrayIndex], event)
        }

        // Destroy sensor
        b3Array_Destroy(&sensor.pointee.hits)
        b3Array_Destroy(&sensor.pointee.overlaps1)
        b3Array_Destroy(&sensor.pointee.overlaps2)

        let movedIndex = b3Array_RemoveSwap(&world.pointee.sensors, shape.pointee.sensorIndex)
        if movedIndex != B3_NULL_INDEX {
            // Fixup moved sensor
            let movedSensor = b3Array_Get(world.pointee.sensors, shape.pointee.sensorIndex)
            let otherSensorShape = b3Array_Get(world.pointee.shapes, movedSensor.pointee.shapeId)
            otherSensorShape.pointee.sensorIndex = shape.pointee.sensorIndex
        }
    }

    // Destroy every shape member from b3Alloc
    b3DestroyShapeAllocations(world, shape)

    // Return shape to free list.
    b3FreeId(&world.pointee.shapeIdPool, shapeId)
    shape.pointee.id = B3_NULL_INDEX

    b3ValidateSolverSets(world)
}

/// Destroy a shape. You may defer the body mass update which can improve performance if several
/// shapes on a body are destroyed at once.
/// @see b3Body_ApplyMassFromShapes
public func b3DestroyShape(_ shapeId: b3ShapeId, _ updateBodyMass: Bool) {
    guard let world = b3GetUnlockedWorld(Int32(shapeId.world0)) else {
        return
    }

    world.pointee.locked = true

    let shape = b3GetShape(world, shapeId)

    // need to wake bodies because this might be a static body
    let wakeBodies = true

    let body = b3Array_Get(world.pointee.bodies, shape.pointee.bodyId)
    b3DestroyShapeInternal(world, shape, body, wakeBodies)

    if updateBodyMass == true {
        b3UpdateBodyMassData(world, body)
    }

    world.pointee.locked = false
}

func b3CreateShapeProxy(
    _ world: UnsafeMutablePointer<b3World>, _ shape: UnsafeMutablePointer<b3Shape>, _ type: b3BodyType,
    _ transform: b3WorldTransform, _ forcePairCreation: Bool
) {
    B3_ASSERT(shape.pointee.proxyKey == B3_NULL_INDEX)

    let fatAABB = world.pointee.fatAABBs.data! + Int(shape.pointee.id)
    b3UpdateShapeAABBs(shape, fatAABB, transform, type)

    // Create proxies in the broad-phase.
    shape.pointee.proxyKey = b3BroadPhase_CreateProxy(
        &world.pointee.broadPhase, type, fatAABB.pointee, shape.pointee.filter.categoryBits, shape.pointee.id, forcePairCreation
    )
    B3_ASSERT(B3_PROXY_TYPE(shape.pointee.proxyKey).rawValue < b3_bodyTypeCount.rawValue)
}

func b3DestroyShapeProxy(_ shape: UnsafeMutablePointer<b3Shape>, _ bp: inout b3BroadPhase) {
    if shape.pointee.proxyKey != B3_NULL_INDEX {
        b3BroadPhase_DestroyProxy(&bp, shape.pointee.proxyKey)
        shape.pointee.proxyKey = B3_NULL_INDEX
    }
}

func b3DestroyShapeAllocationForShapeChange(_ world: UnsafeMutablePointer<b3World>, _ shape: UnsafeMutablePointer<b3Shape>) {
    let type = shape.pointee.type
    switch type {
    case b3_hullShape:
        b3RemoveHullFromDatabase(world, shape.pointee.hull!)
        shape.pointee.hull = nil

    default:
        break
    }

    if let userShape = shape.pointee.userShape {
        world.pointee.destroyDebugShape!(userShape, world.pointee.userDebugShapeContext)
        shape.pointee.userShape = nil
    }
}

func b3DestroyShapeAllocations(_ world: UnsafeMutablePointer<b3World>, _ shape: UnsafeMutablePointer<b3Shape>) {
    b3DestroyShapeAllocationForShapeChange(world, shape)

    if let materials = shape.pointee.materials {
        B3_ASSERT(shape.pointee.materialCount > 0)
        b3Free(UnsafeMutableRawPointer(materials), Int(shape.pointee.materialCount) * MemoryLayout<b3SurfaceMaterial>.stride)
        shape.pointee.materials = nil
        shape.pointee.materialCount = 0
    }

    // Name is stored inline. Sensor data is destroyed elsewhere
}

// Resolve the user material id for a hit point on the given shape. Mesh/heightfield shapes
// use the manifold-point triangleIndex to pick a per-triangle material. Compound shapes use
// the contact's childIndex to find the participating child, then for a mesh child apply the
// child's materialIndices indirection on top of the per-triangle index. Convex shapes fall
// back to materials[0]. childIndex is unused for non-compound shapes.
func b3GetShapeUserMaterialId(_ shape: UnsafeMutablePointer<b3Shape>, _ childIndex: Int32, _ triangleIndex: Int32) -> UInt64 {
    if shape.pointee.materialCount == 0 {
        return 0
    }

    var materialIndex: Int32 = 0
    if shape.pointee.type == b3_meshShape {
        if let indices = b3GetMeshMaterialIndices(shape.pointee.mesh.data!) {
            materialIndex = Int32(indices[Int(triangleIndex)])
        }
    } else if shape.pointee.type == b3_heightShape {
        materialIndex = b3GetHeightFieldMaterial(shape.pointee.heightField!, triangleIndex)
    } else if shape.pointee.type == b3_compoundShape {
        let child = b3GetCompoundChild(shape.pointee.compound!, childIndex)
        if child.type == b3_meshShape {
            let indices = b3GetMeshMaterialIndices(child.shapeUnion.mesh.data!)
            let meshMaterialIndex = indices != nil ? Int32(indices![Int(triangleIndex)]) : 0
            B3_ASSERT(0 <= meshMaterialIndex && meshMaterialIndex < child.materialCount)
            materialIndex = Int32(child.materialIndices![Int(meshMaterialIndex)])
        } else {
            materialIndex = Int32(child.materialIndices![0])
        }
    }

    materialIndex = b3ClampInt(materialIndex, 0, shape.pointee.materialCount - 1)
    return b3GetShapeMaterials(UnsafePointer(shape))[Int(materialIndex)].userMaterialId
}
