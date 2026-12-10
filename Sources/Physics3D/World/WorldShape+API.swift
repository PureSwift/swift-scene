//
//  WorldShape+API.swift
//  Physics3D
//
//  Box3D's shape.c, its public `b3Shape_*` functions (lines 1146-2135):
//  the body and world of a shape, user data, name, sensor, ray cast,
//  density, friction, restitution, surface and mesh materials, filter,
//  event enables, the geometry getters and setters, contact and sensor
//  data, bounds, mass, closest point and wind; with the statics they use,
//  `b3InvalidateContactRecycling` and `b3ResetProxy`.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  Recording (`B3_REC*`) and `B3_DEBUG_WIND` (0 in C) are left out.
//  `b3GetWorld` returns a world that is never NULL, so C's NULL checks
//  after it are left out. Spheres and capsules C passes by `const` pointer
//  are values.
//

/// The empty name `b3Shape_GetName` returns for a shape without one: C's
/// string literal `""`, static storage.
nonisolated(unsafe) private let b3_emptyShapeName: UnsafePointer<CChar> =
    UnsafeRawPointer(("" as StaticString).utf8Start).assumingMemoryBound(to: CChar.self)

/// Get the id of the body that a shape is attached to
public func b3Shape_GetBody(_ shapeId: b3ShapeId) -> b3BodyId {
    let world = b3GetWorld(Int32(shapeId.world0))
    let shape = b3GetShape(world, shapeId)
    return b3MakeBodyId(world, shape.pointee.bodyId)
}

/// Get the world that owns this shape
public func b3Shape_GetWorld(_ shapeId: b3ShapeId) -> b3WorldId {
    let world = b3GetWorld(Int32(shapeId.world0))
    return b3WorldId(index1: shapeId.world0 &+ 1, generation: world.pointee.generation)
}

/// Set the user data for a shape
public func b3Shape_SetUserData(_ shapeId: b3ShapeId, _ userData: UnsafeMutableRawPointer?) {
    let world = b3GetWorld(Int32(shapeId.world0))
    let shape = b3GetShape(world, shapeId)
    shape.pointee.userData = userData
}

/// Get the user data for a shape. This is useful when you get a shape id
/// from an event or query.
public func b3Shape_GetUserData(_ shapeId: b3ShapeId) -> UnsafeMutableRawPointer? {
    let world = b3GetWorld(Int32(shapeId.world0))
    let shape = b3GetShape(world, shapeId)
    return shape.pointee.userData
}

/// Set the shape name.
public func b3Shape_SetName(_ shapeId: b3ShapeId, _ name: UnsafePointer<CChar>?) {
    let world = b3GetWorld(Int32(shapeId.world0))

    let shape = b3GetShape(world, shapeId)
    shape.pointee.nameId = b3AddName(&world.pointee.names, name)
}

/// Get the shape name. Returns an empty string if the name isn't set.
public func b3Shape_GetName(_ shapeId: b3ShapeId) -> UnsafePointer<CChar> {
    let world = b3GetWorld(Int32(shapeId.world0))
    let shape = b3GetShape(world, shapeId)
    return b3FindNameWithDefault(world.pointee.names, shape.pointee.nameId, b3_emptyShapeName)!
}

/// Returns true if the shape is a sensor
public func b3Shape_IsSensor(_ shapeId: b3ShapeId) -> Bool {
    let world = b3GetWorld(Int32(shapeId.world0))
    let shape = b3GetShape(world, shapeId)
    return shape.pointee.sensorIndex != B3_NULL_INDEX
}

/// Ray cast a shape directly. The ray runs from origin to origin + translation and the hit point
/// comes back as a world position, so the cast stays precise far from the world origin.
public func b3Shape_RayCast(_ shapeId: b3ShapeId, _ origin: b3Pos, _ translation: b3Vec3) -> b3WorldCastOutput {
    guard B3_CHECK_INPUT(b3IsValidPosition(origin)) else { return b3WorldCastOutput() }
    guard B3_CHECK_INPUT(b3IsValidVec3(translation)) else { return b3WorldCastOutput() }

    let world = b3GetWorld(Int32(shapeId.world0))
    let shape = b3GetShape(world, shapeId)

    // Re-center on the origin so the cast runs in float precision far from the world origin
    let transform = b3ToRelativeTransform(b3GetBodyTransform(world, shape.pointee.bodyId), origin)

    // The ray starts at the origin, so its origin in the re-centered frame is zero
    let input = b3RayCastInput(origin: b3Vec3_zero, translation: translation, maxFraction: 1.0)

    // Lift the re-centered float result back to a world position
    let local = b3RayCastShape(shape.pointee, transform, input)
    var output = b3WorldCastOutput()
    output.normal = local.normal
    output.point = b3OffsetPos(origin, local.point)
    output.fraction = local.fraction
    output.iterations = local.iterations
    output.triangleIndex = local.triangleIndex
    output.childIndex = local.childIndex
    output.materialIndex = local.materialIndex
    output.hit = local.hit

    return output
}

/// Set the mass density of a shape, usually in kg/m^3.
/// This will optionally update the mass properties on the parent body.
/// @see b3ShapeDef::density, b3Body_ApplyMassFromShapes
public func b3Shape_SetDensity(_ shapeId: b3ShapeId, _ density: Float, _ updateBodyMass: Bool) {
    guard B3_CHECK_INPUT(b3IsValidFloat(density) && density >= 0.0) else { return }

    guard let world = b3GetUnlockedWorld(Int32(shapeId.world0)) else {
        return
    }

    let shape = b3GetShape(world, shapeId)
    if density == shape.pointee.density {
        // early return to avoid expensive function
        return
    }

    shape.pointee.density = density

    if updateBodyMass == true {
        let body = b3Array_Get(world.pointee.bodies, shape.pointee.bodyId)
        b3UpdateBodyMassData(world, body)
    }
}

/// Get the density of a shape, usually in kg/m^3
public func b3Shape_GetDensity(_ shapeId: b3ShapeId) -> Float {
    let world = b3GetWorld(Int32(shapeId.world0))
    let shape = b3GetShape(world, shapeId)
    return shape.pointee.density
}

private func b3InvalidateContactRecycling(_ world: UnsafeMutablePointer<b3World>, _ shape: UnsafeMutablePointer<b3Shape>) {
    let body = b3Array_Get(world.pointee.bodies, shape.pointee.bodyId)
    var edgeKey = body.pointee.headContactKey
    while edgeKey != B3_NULL_INDEX {
        let contactId = edgeKey >> 1
        let edgeIndex = edgeKey & 1

        let contact = b3Array_Get(world.pointee.contacts, contactId)
        if contact.pointee.shapeIdA == shape.pointee.id || contact.pointee.shapeIdB == shape.pointee.id {
            contact.pointee.flags &= ~b3_relativeTransformValid
        }

        edgeKey = contact.pointee.edges[Int(edgeIndex)].nextKey
    }
}

/// Set the friction on a shape
public func b3Shape_SetFriction(_ shapeId: b3ShapeId, _ friction: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(friction) && friction >= 0.0) else { return }
    let world = b3GetWorld(Int32(shapeId.world0))
    let shape = b3GetShape(world, shapeId)
    B3_ASSERT(shape.pointee.type != b3_compoundShape)
    b3GetShapeMaterials(shape)[0].friction = friction
    b3InvalidateContactRecycling(world, shape)
}

/// Get the friction of a shape
public func b3Shape_GetFriction(_ shapeId: b3ShapeId) -> Float {
    let world = b3GetWorld(Int32(shapeId.world0))
    let shape = b3GetShape(world, shapeId)
    return b3GetShapeMaterials(shape)[0].friction
}

/// Set the shape restitution (bounciness)
public func b3Shape_SetRestitution(_ shapeId: b3ShapeId, _ restitution: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(restitution) && restitution >= 0.0) else { return }
    let world = b3GetWorld(Int32(shapeId.world0))
    let shape = b3GetShape(world, shapeId)
    B3_ASSERT(shape.pointee.type != b3_compoundShape)
    b3GetShapeMaterials(shape)[0].restitution = restitution
    b3InvalidateContactRecycling(world, shape)
}

/// Get the shape restitution
public func b3Shape_GetRestitution(_ shapeId: b3ShapeId) -> Float {
    let world = b3GetWorld(Int32(shapeId.world0))
    let shape = b3GetShape(world, shapeId)
    return b3GetShapeMaterials(shape)[0].restitution
}

/// Set the shape base surface material. Does not change per triangle materials.
public func b3Shape_SetSurfaceMaterial(_ shapeId: b3ShapeId, _ surfaceMaterial: b3SurfaceMaterial) {
    guard B3_CHECK_INPUT(b3IsValidMaterial(surfaceMaterial)) else { return }

    let world = b3GetWorld(Int32(shapeId.world0))
    let shape = b3GetShape(world, shapeId)
    B3_ASSERT(shape.pointee.type != b3_compoundShape)
    b3GetShapeMaterials(shape)[0] = surfaceMaterial
    b3InvalidateContactRecycling(world, shape)
}

/// Get the base shape surface material.
public func b3Shape_GetSurfaceMaterial(_ shapeId: b3ShapeId) -> b3SurfaceMaterial {
    let world = b3GetWorld(Int32(shapeId.world0))
    let shape = b3GetShape(world, shapeId)
    return b3GetShapeMaterials(shape)[0]
}

/// Get the number of mesh surface materials.
public func b3Shape_GetMeshMaterialCount(_ shapeId: b3ShapeId) -> Int32 {
    let world = b3GetWorld(Int32(shapeId.world0))
    let shape = b3GetShape(world, shapeId)
    return shape.pointee.materialCount
}

/// Set a surface material for a mesh shape.
public func b3Shape_SetMeshMaterial(_ shapeId: b3ShapeId, _ surfaceMaterial: b3SurfaceMaterial, _ index: Int32) {
    guard B3_CHECK_INPUT(b3IsValidMaterial(surfaceMaterial)) else { return }

    let world = b3GetWorld(Int32(shapeId.world0))
    let shape = b3GetShape(world, shapeId)

    B3_ASSERT(0 <= index && index < shape.pointee.materialCount)
    B3_ASSERT(shape.pointee.type != b3_compoundShape)

    b3GetShapeMaterials(shape)[Int(index)] = surfaceMaterial
    b3InvalidateContactRecycling(world, shape)
}

/// Get a surface material for a mesh shape
public func b3Shape_GetMeshSurfaceMaterial(_ shapeId: b3ShapeId, _ index: Int32) -> b3SurfaceMaterial {
    let world = b3GetWorld(Int32(shapeId.world0))
    let shape = b3GetShape(world, shapeId)
    B3_ASSERT(0 <= index && index < shape.pointee.materialCount)
    return b3GetShapeMaterials(shape)[Int(index)]
}

/// Get the shape filter
public func b3Shape_GetFilter(_ shapeId: b3ShapeId) -> b3Filter {
    let world = b3GetWorld(Int32(shapeId.world0))
    let shape = b3GetShape(world, shapeId)
    return shape.pointee.filter
}

private func b3ResetProxy(
    _ world: UnsafeMutablePointer<b3World>, _ shape: UnsafeMutablePointer<b3Shape>, _ wakeBodies: Bool, _ destroyProxy: Bool
) {
    let body = b3Array_Get(world.pointee.bodies, shape.pointee.bodyId)

    let shapeId = shape.pointee.id

    // destroy all contacts associated with this shape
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

    let transform = b3GetBodyTransformQuick(world, body)
    if shape.pointee.proxyKey != B3_NULL_INDEX {
        let proxyType = B3_PROXY_TYPE(shape.pointee.proxyKey)
        let fatAABB = world.pointee.fatAABBs.data! + Int(shapeId)
        b3UpdateShapeAABBs(shape, fatAABB, transform, proxyType)

        if destroyProxy {
            b3BroadPhase_DestroyProxy(&world.pointee.broadPhase, shape.pointee.proxyKey)

            let forcePairCreation = true
            shape.pointee.proxyKey = b3BroadPhase_CreateProxy(
                &world.pointee.broadPhase, proxyType, fatAABB.pointee, shape.pointee.filter.categoryBits, shapeId, forcePairCreation
            )
        } else {
            b3BroadPhase_MoveProxy(&world.pointee.broadPhase, shape.pointee.proxyKey, fatAABB.pointee)
        }
    } else {
        let proxyType = body.pointee.type
        b3UpdateShapeAABBs(shape, world.pointee.fatAABBs.data! + Int(shapeId), transform, proxyType)
    }

    b3ValidateSolverSets(world)
}

/// Set the current filter. This is almost as expensive as recreating the shape.
/// @see b3ShapeDef::filter
/// @param shapeId the shape
/// @param filter the new filter
/// @param invokeContacts if true then the shape will have all contacts recomputed the next time
/// step (expensive)
public func b3Shape_SetFilter(_ shapeId: b3ShapeId, _ filter: b3Filter, _ invokeContacts: Bool) {
    guard let world = b3GetUnlockedWorld(Int32(shapeId.world0)) else {
        return
    }

    let shape = b3GetShape(world, shapeId)
    if filter.maskBits == shape.pointee.filter.maskBits && filter.categoryBits == shape.pointee.filter.categoryBits
        && filter.groupIndex == shape.pointee.filter.groupIndex
    {
        return
    }

    shape.pointee.filter = filter

    if invokeContacts {
        world.pointee.locked = true
        let wakeBodies = true

        // If the category bits change, I need to destroy the proxy because it affects the tree sorting.
        // (As in C, this compares the new filter with itself: the shape's filter is already set.)
        let destroyProxy = filter.categoryBits == shape.pointee.filter.categoryBits

        // need to wake bodies because a filter change may destroy contacts
        b3ResetProxy(world, shape, wakeBodies, destroyProxy)
        world.pointee.locked = false
    }

    // note: this does not immediately update sensor overlaps. Instead sensor
    // overlaps are updated the next time step
}

/// Enable sensor events for this shape. Only applies to kinematic and dynamic bodies. Ignored for
/// sensors.
/// @see b3ShapeDef::isSensor
public func b3Shape_EnableSensorEvents(_ shapeId: b3ShapeId, _ flag: Bool) {
    guard let world = b3GetUnlockedWorld(Int32(shapeId.world0)) else {
        return
    }

    let shape = b3GetShape(world, shapeId)
    let bits = b3ShapeFlagBits(b3_enableSensorEvents)
    shape.pointee.flags = flag ? shape.pointee.flags | bits : shape.pointee.flags & ~bits
}

/// Returns true if sensor events are enabled
public func b3Shape_AreSensorEventsEnabled(_ shapeId: b3ShapeId) -> Bool {
    let world = b3GetWorld(Int32(shapeId.world0))
    let shape = b3GetShape(world, shapeId)
    return (shape.pointee.flags & b3ShapeFlagBits(b3_enableSensorEvents)) != 0
}

/// Enable contact events for this shape. Only applies to kinematic and dynamic bodies. Ignored for
/// sensors.
/// @see b3ShapeDef::enableContactEvents
public func b3Shape_EnableContactEvents(_ shapeId: b3ShapeId, _ flag: Bool) {
    guard let world = b3GetUnlockedWorld(Int32(shapeId.world0)) else {
        return
    }

    let shape = b3GetShape(world, shapeId)
    let bits = b3ShapeFlagBits(b3_enableContactEvents)
    shape.pointee.flags = flag ? shape.pointee.flags | bits : shape.pointee.flags & ~bits
}

/// Returns true if contact events are enabled
public func b3Shape_AreContactEventsEnabled(_ shapeId: b3ShapeId) -> Bool {
    let world = b3GetWorld(Int32(shapeId.world0))
    let shape = b3GetShape(world, shapeId)
    return (shape.pointee.flags & b3ShapeFlagBits(b3_enableContactEvents)) != 0
}

/// Enable pre-solve contact events for this shape. Only applies to dynamic bodies. These are
/// expensive and must be carefully handled due to multithreading. Ignored for sensors.
/// @see b3PreSolveFcn
public func b3Shape_EnablePreSolveEvents(_ shapeId: b3ShapeId, _ flag: Bool) {
    guard let world = b3GetUnlockedWorld(Int32(shapeId.world0)) else {
        return
    }

    let shape = b3GetShape(world, shapeId)
    let bits = b3ShapeFlagBits(b3_enablePreSolveEvents)
    shape.pointee.flags = flag ? shape.pointee.flags | bits : shape.pointee.flags & ~bits
}

/// Returns true if pre-solve events are enabled
public func b3Shape_ArePreSolveEventsEnabled(_ shapeId: b3ShapeId) -> Bool {
    let world = b3GetWorld(Int32(shapeId.world0))
    let shape = b3GetShape(world, shapeId)
    return (shape.pointee.flags & b3ShapeFlagBits(b3_enablePreSolveEvents)) != 0
}

/// Enable contact hit events for this shape. Ignored for sensors.
/// @see b3WorldDef.hitEventThreshold
public func b3Shape_EnableHitEvents(_ shapeId: b3ShapeId, _ flag: Bool) {
    guard let world = b3GetUnlockedWorld(Int32(shapeId.world0)) else {
        return
    }

    let shape = b3GetShape(world, shapeId)
    let bits = b3ShapeFlagBits(b3_enableHitEvents)
    shape.pointee.flags = flag ? shape.pointee.flags | bits : shape.pointee.flags & ~bits
    b3InvalidateContactRecycling(world, shape)
}

/// Returns true if hit events are enabled
public func b3Shape_AreHitEventsEnabled(_ shapeId: b3ShapeId) -> Bool {
    let world = b3GetWorld(Int32(shapeId.world0))
    let shape = b3GetShape(world, shapeId)
    return (shape.pointee.flags & b3ShapeFlagBits(b3_enableHitEvents)) != 0
}

/// Get the type of a shape
public func b3Shape_GetType(_ shapeId: b3ShapeId) -> b3ShapeType {
    let world = b3GetWorld(Int32(shapeId.world0))
    let shape = b3GetShape(world, shapeId)
    return shape.pointee.type
}

/// Get a copy of the shape's sphere. Asserts the type is correct.
public func b3Shape_GetSphere(_ shapeId: b3ShapeId) -> b3Sphere {
    let world = b3GetWorld(Int32(shapeId.world0))
    let shape = b3GetShape(world, shapeId)
    B3_ASSERT(shape.pointee.type == b3_sphereShape)
    return shape.pointee.sphere
}

/// Get a copy of the shape's capsule. Asserts the type is correct.
public func b3Shape_GetCapsule(_ shapeId: b3ShapeId) -> b3Capsule {
    let world = b3GetWorld(Int32(shapeId.world0))
    let shape = b3GetShape(world, shapeId)
    B3_ASSERT(shape.pointee.type == b3_capsuleShape)
    return shape.pointee.capsule
}

/// Get the shape's convex hull. Asserts the type is correct.
public func b3Shape_GetHull(_ shapeId: b3ShapeId) -> UnsafePointer<b3HullData>? {
    let world = b3GetWorld(Int32(shapeId.world0))
    let shape = b3GetShape(world, shapeId)
    B3_ASSERT(shape.pointee.type == b3_hullShape)
    return shape.pointee.hull
}

/// Get the shape's mesh. Asserts the type is correct.
public func b3Shape_GetMesh(_ shapeId: b3ShapeId) -> b3Mesh {
    let world = b3GetWorld(Int32(shapeId.world0))
    let shape = b3GetShape(world, shapeId)
    B3_ASSERT(shape.pointee.type == b3_meshShape)
    return shape.pointee.mesh
}

/// Get the shape's height field. Asserts the type is correct.
public func b3Shape_GetHeightField(_ shapeId: b3ShapeId) -> UnsafePointer<b3HeightFieldData>? {
    let world = b3GetWorld(Int32(shapeId.world0))
    let shape = b3GetShape(world, shapeId)
    B3_ASSERT(shape.pointee.type == b3_heightShape)
    return shape.pointee.heightField
}

/// Get the shape's compound. Asserts the type is correct.
public func b3Shape_GetCompound(_ shapeId: b3ShapeId) -> UnsafePointer<b3CompoundData>? {
    let world = b3GetWorld(Int32(shapeId.world0))
    let shape = b3GetShape(world, shapeId)
    B3_ASSERT(shape.pointee.type == b3_compoundShape)
    return shape.pointee.compound
}

/// Allows you to change a shape to be a sphere or update the current sphere.
/// This does not modify the mass properties.
/// @see b3Body_ApplyMassFromShapes
public func b3Shape_SetSphere(_ shapeId: b3ShapeId, _ sphere: b3Sphere) {
    guard B3_CHECK_INPUT(b3IsValidSphere(sphere)) else { return }

    guard let world = b3GetUnlockedWorld(Int32(shapeId.world0)) else {
        return
    }

    world.pointee.locked = true

    let shape = b3GetShape(world, shapeId)

    b3DestroyShapeAllocationForShapeChange(world, shape)

    shape.pointee.sphere = sphere
    shape.pointee.type = b3_sphereShape
    shape.pointee.localCentroid = b3GetShapeCentroid(shape.pointee)
    shape.pointee.aabbMargin = b3ComputeShapeMargin(shape)

    // need to wake bodies so they can react to the shape change
    let wakeBodies = true
    let destroyProxy = true
    b3ResetProxy(world, shape, wakeBodies, destroyProxy)

    world.pointee.locked = false
}

/// Allows you to change a shape to be a capsule or update the current capsule.
/// This does not modify the mass properties.
/// @see b3Body_ApplyMassFromShapes
public func b3Shape_SetCapsule(_ shapeId: b3ShapeId, _ capsule: b3Capsule) {
    guard B3_CHECK_INPUT(b3IsValidCapsule(capsule)) else { return }

    guard let world = b3GetUnlockedWorld(Int32(shapeId.world0)) else {
        return
    }

    world.pointee.locked = true

    let shape = b3GetShape(world, shapeId)

    b3DestroyShapeAllocationForShapeChange(world, shape)

    shape.pointee.capsule = capsule
    shape.pointee.type = b3_capsuleShape
    shape.pointee.localCentroid = b3GetShapeCentroid(shape.pointee)
    shape.pointee.aabbMargin = b3ComputeShapeMargin(shape)

    // need to wake bodies so they can react to the shape change
    let wakeBodies = true
    let destroyProxy = true
    b3ResetProxy(world, shape, wakeBodies, destroyProxy)

    world.pointee.locked = false
}

/// Allows you to change a shape to be a hull or update the current hull.
/// This does not modify the mass properties.
/// @see b3Body_ApplyMassFromShapes
public func b3Shape_SetHull(_ shapeId: b3ShapeId, _ hull: UnsafePointer<b3HullData>) {
    B3_VALIDATE(b3IsValidHull(hull))
    guard B3_CHECK_INPUT(hull.pointee.hash != 0) else { return }

    guard let world = b3GetUnlockedWorld(Int32(shapeId.world0)) else {
        return
    }

    world.pointee.locked = true

    let shape = b3GetShape(world, shapeId)

    // Acquire the new hull before releasing the old so the input may safely alias
    // the shape's current shared data.
    let data = b3AddHullToDatabase(world, hull)

    // Same shared hull, avoid destroying contacts and recreating the proxy
    if shape.pointee.type == b3_hullShape && data == shape.pointee.hull {
        b3RemoveHullFromDatabase(world, data)
        world.pointee.locked = false
        return
    }

    b3DestroyShapeAllocationForShapeChange(world, shape)

    shape.pointee.hull = data
    shape.pointee.type = b3_hullShape
    shape.pointee.localCentroid = b3GetShapeCentroid(shape.pointee)
    shape.pointee.aabbMargin = b3ComputeShapeMargin(shape)

    // need to wake bodies so they can react to the shape change
    let wakeBodies = true
    let destroyProxy = true
    b3ResetProxy(world, shape, wakeBodies, destroyProxy)

    world.pointee.locked = false
}

/// Allows you to change a shape to be a mesh or update the current mesh.
/// This does not modify the mass properties.
/// @see b3Body_ApplyMassFromShapes
public func b3Shape_SetMesh(_ shapeId: b3ShapeId, _ meshData: UnsafePointer<b3MeshData>, _ scale: b3Vec3) {
    guard B3_CHECK_INPUT(b3IsValidVec3(scale)) else { return }
    guard B3_CHECK_INPUT(b3IsValidMesh(meshData)) else { return }

    guard let world = b3GetUnlockedWorld(Int32(shapeId.world0)) else {
        return
    }

    world.pointee.locked = true

    let shape = b3GetShape(world, shapeId)

    b3DestroyShapeAllocationForShapeChange(world, shape)

    shape.pointee.mesh = b3Mesh(data: meshData, scale: b3SafeScale(scale))
    shape.pointee.type = b3_meshShape
    shape.pointee.localCentroid = b3GetShapeCentroid(shape.pointee)
    shape.pointee.aabbMargin = b3ComputeShapeMargin(shape)

    // need to wake bodies so they can react to the shape change
    let wakeBodies = true
    let destroyProxy = true
    b3ResetProxy(world, shape, wakeBodies, destroyProxy)

    world.pointee.locked = false
}

/// Get the maximum capacity required for retrieving all the touching contacts on a shape
public func b3Shape_GetContactCapacity(_ shapeId: b3ShapeId) -> Int32 {
    guard let world = b3GetUnlockedWorld(Int32(shapeId.world0)) else {
        return 0
    }

    let shape = b3GetShape(world, shapeId)
    if shape.pointee.sensorIndex != B3_NULL_INDEX {
        return 0
    }

    let body = b3Array_Get(world.pointee.bodies, shape.pointee.bodyId)

    // Conservative and fast
    return body.pointee.contactCount
}

/// Get the touching contact data for a shape. The provided shapeId will be either shapeIdA or
/// shapeIdB on the contact data.
/// @note Box3D uses speculative collision so some contact points may be separated.
/// @returns the number of elements filled in the provided array
/// @warning do not ignore the return value, it specifies the valid number of elements
public func b3Shape_GetContactData(_ shapeId: b3ShapeId, _ contactData: UnsafeMutablePointer<b3ContactData>, _ capacity: Int32) -> Int32 {
    guard let world = b3GetUnlockedWorld(Int32(shapeId.world0)) else {
        return 0
    }

    let shape = b3GetShape(world, shapeId)
    if shape.pointee.sensorIndex != B3_NULL_INDEX {
        return 0
    }

    let body = b3Array_Get(world.pointee.bodies, shape.pointee.bodyId)
    var contactKey = body.pointee.headContactKey
    var index: Int32 = 0
    while contactKey != B3_NULL_INDEX && index < capacity {
        let contactId = contactKey >> 1
        let edgeIndex = contactKey & 1

        let contact = b3Array_Get(world.pointee.contacts, contactId)

        // Does contact involve this shape and is it touching?
        if (contact.pointee.shapeIdA == shapeId.index1 - 1 || contact.pointee.shapeIdB == shapeId.index1 - 1)
            && (contact.pointee.flags & b3_contactTouchingFlag) != 0
        {
            let shapeA = world.pointee.shapes.data! + Int(contact.pointee.shapeIdA)
            let shapeB = world.pointee.shapes.data! + Int(contact.pointee.shapeIdB)

            let data = contactData + Int(index)
            data.pointee.contactId = b3ContactId(
                index1: contact.pointee.contactId + 1, world0: shapeId.world0, padding: 0, generation: contact.pointee.generation
            )
            data.pointee.shapeIdA = b3ShapeId(index1: shapeA.pointee.id + 1, world0: shapeId.world0, generation: shapeA.pointee.generation)
            data.pointee.shapeIdB = b3ShapeId(index1: shapeB.pointee.id + 1, world0: shapeId.world0, generation: shapeB.pointee.generation)
            data.pointee.manifolds = UnsafePointer(contact.pointee.manifolds)
            data.pointee.manifoldCount = contact.pointee.manifoldCount
            index += 1
        }

        contactKey = contact.pointee.edges[Int(edgeIndex)].nextKey
    }

    B3_ASSERT(index <= capacity)

    return index
}

/// Get the maximum capacity required for retrieving all the overlapped shapes on a sensor shape.
/// This returns 0 if the provided shape is not a sensor.
/// @param shapeId the id of a sensor shape
/// @returns the required capacity to get all the overlaps in b3Shape_GetSensorOverlaps
public func b3Shape_GetSensorCapacity(_ shapeId: b3ShapeId) -> Int32 {
    guard let world = b3GetUnlockedWorld(Int32(shapeId.world0)) else {
        return 0
    }

    let shape = b3GetShape(world, shapeId)
    if shape.pointee.sensorIndex == B3_NULL_INDEX {
        return 0
    }

    let sensor = b3Array_Get(world.pointee.sensors, shape.pointee.sensorIndex)
    return sensor.pointee.overlaps2.count
}

/// Get the overlap data for a sensor shape.
/// @param shapeId the id of a sensor shape
/// @param visitorIds a user allocated array that is filled with the overlapping shapes (visitors)
/// @param capacity the capacity of overlappedShapes
/// @returns the number of elements filled in the provided array
/// @warning do not ignore the return value, it specifies the valid number of elements
/// @warning overlaps may contain destroyed shapes so use b3Shape_IsValid to confirm each overlap
public func b3Shape_GetSensorData(_ shapeId: b3ShapeId, _ visitorIds: UnsafeMutablePointer<b3ShapeId>, _ capacity: Int32) -> Int32 {
    guard let world = b3GetUnlockedWorld(Int32(shapeId.world0)) else {
        return 0
    }

    let shape = b3GetShape(world, shapeId)
    if shape.pointee.sensorIndex == B3_NULL_INDEX {
        return 0
    }

    let sensor = b3Array_Get(world.pointee.sensors, shape.pointee.sensorIndex)

    let count = b3MinInt(sensor.pointee.overlaps2.count, capacity)
    let refs = sensor.pointee.overlaps2.data
    for i in 0 ..< Int(count) {
        let visitorId = b3ShapeId(index1: refs![i].shapeId + 1, world0: shapeId.world0, generation: refs![i].generation)

        visitorIds[i] = visitorId
    }

    return count
}

/// Get the current world AABB
public func b3Shape_GetAABB(_ shapeId: b3ShapeId) -> b3AABB {
    let world = b3GetWorld(Int32(shapeId.world0))
    let shape = b3GetShape(world, shapeId)
    return shape.pointee.aabb
}

/// Compute the mass data for a shape
public func b3Shape_ComputeMassData(_ shapeId: b3ShapeId) -> b3MassData {
    let world = b3GetWorld(Int32(shapeId.world0))
    let shape = b3GetShape(world, shapeId)
    return b3ComputeShapeMass(shape.pointee)
}

/// Get the closest point on a shape to a target point. Target and result are in world space.
public func b3Shape_GetClosestPoint(_ shapeId: b3ShapeId, _ target: b3Vec3) -> b3Vec3 {
    let world = b3GetWorld(Int32(shapeId.world0))
    let shape = b3GetShape(world, shapeId)
    let body = b3Array_Get(world.pointee.bodies, shape.pointee.bodyId)
    // Low level closest point query is a documented float carve-out far from the origin
    let transform = b3ToRelativeTransform(b3GetBodyTransformQuick(world, body), b3Pos_zero)

    return withUnsafePointer(to: target) { targetPointer in
        var input = b3DistanceInput()
        input.proxyA = b3MakeShapeProxy(shape)
        input.proxyB = b3ShapeProxy(points: targetPointer, count: 1, radius: 0.0)
        input.transform = b3InvMulTransforms(transform, b3Transform_identity)
        input.useRadii = true

        var cache = b3SimplexCache()
        let output = b3ShapeDistance(input, &cache, nil, 0)

        // Witness point comes back in frame A, lift it back to the query frame
        return b3TransformPoint(transform, output.pointA)
    }
}

// https://en.wikipedia.org/wiki/Density_of_air
// https://www.engineeringtoolbox.com/wind-load-d_1775.html
// force = 0.5 * air_density * velocity^2 * area
// https://en.wikipedia.org/wiki/Lift_(force)

/// Apply a wind force to the body for this shape using the density of air. This considers
/// the projected area of the shape in the wind direction. This also considers
/// the relative velocity of the shape.
/// @param shapeId the shape id
/// @param wind the wind velocity in world space
/// @param drag the drag coefficient, the force that opposes the relative velocity
/// @param lift the lift coefficient, the force that is perpendicular to the relative velocity
/// @param maxSpeed the maximum relative speed. Speed cap is necessary for stability. Typically
/// 10m/s or less.
/// @param wake should this wake the body
public func b3Shape_ApplyWind(_ shapeId: b3ShapeId, _ wind: b3Vec3, _ drag: Float, _ lift: Float, _ maxSpeed: Float, _ wake: Bool) {
    guard B3_CHECK_INPUT(b3IsValidVec3(wind)) else { return }
    guard B3_CHECK_INPUT(b3IsValidFloat(drag)) else { return }
    guard B3_CHECK_INPUT(b3IsValidFloat(lift)) else { return }
    guard B3_CHECK_INPUT(b3IsValidFloat(maxSpeed)) else { return }

    let world = b3GetWorld(Int32(shapeId.world0))

    let shape = b3GetShape(world, shapeId)

    let shapeType = shape.pointee.type
    if shapeType != b3_sphereShape && shapeType != b3_capsuleShape && shapeType != b3_hullShape {
        return
    }

    let body = b3Array_Get(world.pointee.bodies, shape.pointee.bodyId)

    if body.pointee.type != b3_dynamicBody {
        return
    }

    if body.pointee.setIndex == b3_disabledSet {
        return
    }

    if body.pointee.setIndex >= b3_firstSleepingSet && wake == false {
        return
    }

    if body.pointee.setIndex != b3_awakeSet {
        // Must wake for state to exist
        _ = b3WakeBodyWithLock(world, body)
    }

    B3_ASSERT(body.pointee.setIndex == b3_awakeSet)

    let sim = b3GetBodySim(world, body)
    let state = b3GetBodyState(world, body)!
    // Only the rotation is used below, so the demoted world transform is exact
    let transform = b3ToRelativeTransform(sim.pointee.transform, b3Pos_zero)

    let lengthUnits = b3GetLengthUnitsPerMeter()
    let volumeUnits = lengthUnits * lengthUnits * lengthUnits

    let airDensity: Float = 1.2250 / volumeUnits

    var force = b3Vec3_zero
    var torque = b3Vec3_zero

    switch shape.pointee.type {
    case b3_sphereShape:
        let radius = shape.pointee.sphere.radius
        let centroid = shape.pointee.localCentroid
        let lever = b3RotateVector(transform.q, b3Sub(centroid, sim.pointee.localCenter))
        let shapeVelocity = b3Add(state.pointee.linearVelocity, b3Cross(state.pointee.angularVelocity, lever))
        let relativeVelocity = b3MulSub(wind, drag, shapeVelocity)
        var speed: Float = 0
        let direction = b3GetLengthAndNormalize(&speed, relativeVelocity)
        speed = b3MinFloat(speed, maxSpeed)
        let projectedArea = B3_PI * radius * radius
        force = b3MulSV(0.5 * airDensity * projectedArea * speed * speed, direction)
        torque = b3Cross(lever, force)

    case b3_capsuleShape:
        let centroid = shape.pointee.localCentroid
        let lever = b3RotateVector(transform.q, b3Sub(centroid, sim.pointee.localCenter))
        let shapeVelocity = b3Add(state.pointee.linearVelocity, b3Cross(state.pointee.angularVelocity, lever))
        let relativeVelocity = b3MulSub(wind, drag, shapeVelocity)
        var speed: Float = 0
        let direction = b3GetLengthAndNormalize(&speed, relativeVelocity)
        speed = b3MinFloat(speed, maxSpeed)

        let capsule = shape.pointee.capsule
        var d = b3Sub(capsule.center2, capsule.center1)
        d = b3RotateVector(transform.q, d)

        let radius = capsule.radius
        let projectedArea = B3_PI * radius * radius + 2.0 * radius * b3Length(b3Cross(d, direction))

        // Normal that opposes the wind
        let e = b3Normalize(d)
        let normal = b3Sub(b3MulSV(b3Dot(direction, e), e), direction)

        // portion of wind that is perpendicular to surface
        let liftDirection = b3Cross(b3Cross(normal, direction), direction)

        let forceMagnitude = 0.5 * airDensity * projectedArea * speed * speed
        force = b3MulSV(forceMagnitude, b3MulAdd(direction, lift, liftDirection))

        let edgeLever = b3MulAdd(lever, radius, normal)
        torque = b3Cross(edgeLever, force)

    case b3_hullShape:
        let matrix = b3MakeMatrixFromQuat(transform.q)

        let hull = shape.pointee.hull!
        let faceCount = hull.pointee.faceCount
        let points = b3GetHullPoints(hull)!
        let faces = b3GetHullFaces(hull)!
        let edges = b3GetHullEdges(hull)!
        let planes = b3GetHullPlanes(hull)!

        let linearVelocity = state.pointee.linearVelocity
        let angularVelocity = state.pointee.angularVelocity
        let localCenterOfMass = sim.pointee.localCenter

        for i in 0 ..< Int(faceCount) {
            let face = faces + i
            let edge1 = edges + Int(face.pointee.edge)
            var edge2 = edges + Int(edge1.pointee.next)
            var edge3 = edges + Int(edge2.pointee.next)

            B3_ASSERT(edge1 != edge3)
            B3_ASSERT(Int32(edge1.pointee.origin) < Int32(hull.pointee.vertexCount))
            B3_ASSERT(Int32(edge2.pointee.origin) < Int32(hull.pointee.vertexCount))

            let localPoint1 = points[Int(edge1.pointee.origin)]
            var localPoint2 = points[Int(edge2.pointee.origin)]
            let v1 = b3MulMV(matrix, localPoint1)
            var v2 = b3MulMV(matrix, localPoint2)
            let normal = b3MulMV(matrix, planes[i].normal)

            repeat {
                B3_ASSERT(Int32(edge3.pointee.origin) < Int32(hull.pointee.vertexCount))
                let localPoint3 = points[Int(edge3.pointee.origin)]
                let v3 = b3MulMV(matrix, localPoint3)

                // Triangle center
                let localCenter = b3MulSV(0.333333, b3Add(localPoint1, b3Add(localPoint2, localPoint3)))

                // Lever arm from center of mass to triangle center in world space
                let lever = b3MulMV(matrix, b3Sub(localCenter, localCenterOfMass))

                // Velocity of the triangle center in world space
                let centerVelocity = b3Add(linearVelocity, b3Cross(angularVelocity, lever))

                let relativeVelocity = b3MulSub(wind, drag, centerVelocity)
                var speed: Float = 0
                let direction = b3GetLengthAndNormalize(&speed, relativeVelocity)

                // Check for back-side
                if b3Dot(normal, direction) < -FLT_EPSILON {
                    let projectedArea = -0.5 * b3Dot(b3Cross(b3Sub(v2, v1), b3Sub(v3, v1)), direction)
                    B3_VALIDATE(projectedArea >= -FLT_EPSILON)

                    let liftDirection = b3Cross(b3Cross(normal, direction), direction)

                    speed = b3MinFloat(speed, maxSpeed)

                    let forceMagnitude = 0.5 * airDensity * projectedArea * speed * speed
                    let deltaForce = b3MulSV(forceMagnitude, b3MulAdd(direction, lift, liftDirection))
                    let deltaTorque = b3Cross(lever, deltaForce)

                    force = b3Add(force, deltaForce)
                    torque = b3Add(torque, deltaTorque)
                }

                edge2 = edge3
                edge3 = edges + Int(edge3.pointee.next)
                v2 = v3
                localPoint2 = localPoint3
            } while edge1 != edge3
        }

    default:
        break
    }

    sim.pointee.force = b3Add(sim.pointee.force, force)
    sim.pointee.torque = b3Add(sim.pointee.torque, torque)
}
