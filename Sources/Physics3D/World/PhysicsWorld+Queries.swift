//
//  PhysicsWorld+Queries.swift
//  Physics3D
//
//  Box3D's physics_world.c (lines 3097-3896): the world queries and their
//  tree callbacks: overlaps (AABB and shape, and their static-tree
//  versions), the mover collision, ray casts (with the closest-hit
//  convenience), shape casts and the mover cast.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  Recording isn't ported, so neither are the queries' recording branches.
//  A `const T*` argument is a `T`. A tree callback's C `void* context` is
//  the context struct's address as an `UnsafeMutableRawPointer`, passed in
//  from the closure the tree calls.
//

// MARK: Overlap AABB

private struct WorldQueryContext {
    var world: UnsafeMutablePointer<b3World>
    var fcn: b3OverlapResultFcn
    var filter: b3QueryFilter
    var userContext: UnsafeMutableRawPointer?
}

private func TreeQueryCallback(_ proxyId: Int32, _ userData: UInt64, _ context: UnsafeMutableRawPointer?) -> Bool {
    let shapeId = Int32(truncatingIfNeeded: userData)
    let worldContext = context!.assumingMemoryBound(to: WorldQueryContext.self)
    let world = worldContext.pointee.world

    let shape = b3Array_Get(world.pointee.shapes, shapeId)

    let shapeFilter = shape.pointee.filter
    let queryFilter = worldContext.pointee.filter

    if b3ShouldQueryCollide(shapeFilter, queryFilter) == false {
        return true
    }

    let id = b3ShapeId(index1: shapeId + 1, world0: world.pointee.worldId, generation: shape.pointee.generation)
    let result = worldContext.pointee.fcn(id, worldContext.pointee.userContext)
    return result
}

/// Overlap test for all shapes that *potentially* overlap the provided AABB.
public func b3World_OverlapAABB(
    _ worldId: b3WorldId, _ aabb: b3AABB, _ filter: b3QueryFilter, _ fcn: b3OverlapResultFcn, _ context: UnsafeMutableRawPointer?
) -> b3TreeStats {
    var treeStats = b3TreeStats()

    guard B3_CHECK_INPUT(b3IsValidAABB(aabb)) else { return treeStats }

    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return treeStats
    }

    var worldContext = WorldQueryContext(world: world, fcn: fcn, filter: filter, userContext: context)

    withUnsafeMutablePointer(to: &worldContext) { worldContext in
        var i = 0
        while i < Int(b3_bodyTypeCount.rawValue) {
            let treeResult = b3DynamicTree_Query(world.pointee.broadPhase.trees[i], aabb, filter.maskBits, false) {
                TreeQueryCallback($0, $1, UnsafeMutableRawPointer(worldContext))
            }

            treeStats.nodeVisits += treeResult.nodeVisits
            treeStats.leafVisits += treeResult.leafVisits
            i += 1
        }
    }

    return treeStats
}

/// Overlap test for all static shapes that *potentially* overlap the provided AABB. This reads the
/// static tree with relaxed atomics, so it may run while the world steps.
public func b3World_OverlapAABB_Static(
    _ worldId: b3WorldId, _ aabb: b3AABB, _ filter: b3QueryFilter, _ fcn: b3OverlapResultFcn, _ context: UnsafeMutableRawPointer?
) -> b3TreeStats {
    guard B3_CHECK_INPUT(b3IsValidAABB(aabb)) else { return b3TreeStats() }

    let world = b3GetWorldFromId(worldId)

    var worldContext = WorldQueryContext(world: world, fcn: fcn, filter: filter, userContext: context)
    return withUnsafeMutablePointer(to: &worldContext) { worldContext in
        b3DynamicTree_QueryRelaxed(world.pointee.broadPhase.trees[Int(b3_staticBody.rawValue)], aabb, filter.maskBits, false) {
            TreeQueryCallback($0, $1, UnsafeMutableRawPointer(worldContext))
        }
    }
}

// MARK: Overlap shape

private struct WorldOverlapContext {
    var world: UnsafeMutablePointer<b3World>
    var fcn: b3OverlapResultFcn
    var filter: b3QueryFilter
    var proxy: b3ShapeProxy
    var origin: b3Pos
    var userContext: UnsafeMutableRawPointer?
}

private func b3TreeOverlapCallback(_ proxyId: Int32, _ userData: UInt64, _ context: UnsafeMutableRawPointer?) -> Bool {
    let shapeId = Int32(truncatingIfNeeded: userData)
    let worldContext = context!.assumingMemoryBound(to: WorldOverlapContext.self)
    let world = worldContext.pointee.world

    let shape = b3Array_Get(world.pointee.shapes, shapeId)

    let shapeFilter = shape.pointee.filter
    let queryFilter = worldContext.pointee.filter

    if b3ShouldQueryCollide(shapeFilter, queryFilter) == false {
        return true
    }

    // Re-center on the query origin so the overlap test stays in float precision far from the origin
    let body = b3Array_Get(world.pointee.bodies, shape.pointee.bodyId)
    let transform = b3ToRelativeTransform(b3GetBodyTransformQuick(world, body), worldContext.pointee.origin)

    let overlapping = b3OverlapShape(shape.pointee, transform, worldContext.pointee.proxy)
    if overlapping == false {
        return true
    }

    let id = b3ShapeId(index1: shape.pointee.id + 1, world0: world.pointee.worldId, generation: shape.pointee.generation)
    let result = worldContext.pointee.fcn(id, worldContext.pointee.userContext)
    return result
}

/// Overlap test for all shapes that overlap the provided shape proxy. The proxy is relative to
/// the origin.
public func b3World_OverlapShape(
    _ worldId: b3WorldId, _ origin: b3Pos, _ proxy: b3ShapeProxy, _ filter: b3QueryFilter, _ fcn: b3OverlapResultFcn,
    _ context: UnsafeMutableRawPointer?
) -> b3TreeStats {
    var treeStats = b3TreeStats()

    guard B3_CHECK_INPUT(b3IsValidPosition(origin)) else { return treeStats }

    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return treeStats
    }

    // Bound the proxy in origin relative space then lift to a conservative world float box
    let aabb = b3OffsetAABB(b3MakeAABB(proxy.points!, proxy.count, proxy.radius), origin)
    var worldContext = WorldOverlapContext(world: world, fcn: fcn, filter: filter, proxy: proxy, origin: origin, userContext: context)

    withUnsafeMutablePointer(to: &worldContext) { worldContext in
        var i = 0
        while i < Int(b3_bodyTypeCount.rawValue) {
            let treeResult = b3DynamicTree_Query(world.pointee.broadPhase.trees[i], aabb, filter.maskBits, false) {
                b3TreeOverlapCallback($0, $1, UnsafeMutableRawPointer(worldContext))
            }

            treeStats.nodeVisits += treeResult.nodeVisits
            treeStats.leafVisits += treeResult.leafVisits
            i += 1
        }
    }

    return treeStats
}

/// Overlap test for all static shapes that overlap the provided shape proxy. This reads the static
/// tree with relaxed atomics, so it may run while the world steps.
public func b3World_OverlapShape_Static(
    _ worldId: b3WorldId, _ origin: b3Pos, _ proxy: b3ShapeProxy, _ filter: b3QueryFilter, _ fcn: b3OverlapResultFcn,
    _ context: UnsafeMutableRawPointer?
) -> b3TreeStats {
    guard B3_CHECK_INPUT(b3IsValidPosition(origin)) else { return b3TreeStats() }

    let world = b3GetWorldFromId(worldId)

    let aabb = b3OffsetAABB(b3MakeAABB(proxy.points!, proxy.count, proxy.radius), origin)
    var worldContext = WorldOverlapContext(world: world, fcn: fcn, filter: filter, proxy: proxy, origin: origin, userContext: context)

    return withUnsafeMutablePointer(to: &worldContext) { worldContext in
        b3DynamicTree_QueryRelaxed(world.pointee.broadPhase.trees[Int(b3_staticBody.rawValue)], aabb, filter.maskBits, false) {
            b3TreeOverlapCallback($0, $1, UnsafeMutableRawPointer(worldContext))
        }
    }
}

// MARK: Collide mover

private struct WorldMoverContext {
    var world: UnsafeMutablePointer<b3World>
    var fcn: b3PlaneResultFcn
    var filter: b3QueryFilter
    var mover: b3Capsule
    var origin: b3Pos
    var userContext: UnsafeMutableRawPointer?
}

/// C's `b3PlaneResult buffer[64]`.
private let b3MoverPlaneCapacity: Int32 = 64

private func TreeCollideCallback(_ proxyId: Int32, _ userData: UInt64, _ context: UnsafeMutableRawPointer?) -> Bool {
    let shapeId = Int32(truncatingIfNeeded: userData)
    let worldContext = context!.assumingMemoryBound(to: WorldMoverContext.self)
    let world = worldContext.pointee.world

    let shape = b3Array_Get(world.pointee.shapes, shapeId)

    let shapeFilter = shape.pointee.filter
    let queryFilter = worldContext.pointee.filter

    if b3ShouldQueryCollide(shapeFilter, queryFilter) == false {
        return true
    }

    // Re-center on the query origin, the mover and the resulting planes are origin relative
    let body = b3Array_Get(world.pointee.bodies, shape.pointee.bodyId)
    let bodyTransform = b3GetBodyTransformQuick(world, body)
    let transform = b3ToRelativeTransform(bodyTransform, worldContext.pointee.origin)

    return withUnsafeTemporaryAllocation(of: b3PlaneResult.self, capacity: Int(b3MoverPlaneCapacity)) { buffer in
        let count = b3CollideMover(buffer.baseAddress!, b3MoverPlaneCapacity, shape.pointee, transform, worldContext.pointee.mover)

        if count > 0 {
            let id = b3ShapeId(index1: shape.pointee.id + 1, world0: world.pointee.worldId, generation: shape.pointee.generation)
            return worldContext.pointee.fcn(id, UnsafePointer(buffer.baseAddress!), count, worldContext.pointee.userContext)
        }

        return true
    }
}

// It is tempting to use a shape proxy for the mover, but this makes handling deep overlap difficult and the generality may
// not be worth it.
/// Collide a capsule mover with the world, gathering collision planes that can be fed to
/// b3SolvePlanes. Useful for kinematic character movement. The mover is relative to the origin.
public func b3World_CollideMover(
    _ worldId: b3WorldId, _ origin: b3Pos, _ mover: b3Capsule, _ filter: b3QueryFilter, _ fcn: b3PlaneResultFcn,
    _ context: UnsafeMutableRawPointer?
) {
    guard B3_CHECK_INPUT(b3IsValidPosition(origin)) else { return }

    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return
    }

    let r = b3Vec3(x: mover.radius, y: mover.radius, z: mover.radius)

    var relBox = b3AABB()
    relBox.lowerBound = b3Sub(b3Min(mover.center1, mover.center2), r)
    relBox.upperBound = b3Add(b3Max(mover.center1, mover.center2), r)
    let aabb = b3OffsetAABB(relBox, origin)

    var worldContext = WorldMoverContext(world: world, fcn: fcn, filter: filter, mover: mover, origin: origin, userContext: context)

    withUnsafeMutablePointer(to: &worldContext) { worldContext in
        var i = 0
        while i < Int(b3_bodyTypeCount.rawValue) {
            _ = b3DynamicTree_Query(world.pointee.broadPhase.trees[i], aabb, filter.maskBits, false) {
                TreeCollideCallback($0, $1, UnsafeMutableRawPointer(worldContext))
            }
            i += 1
        }
    }
}

// MARK: Ray casts

private struct WorldRayCastContext {
    var world: UnsafeMutablePointer<b3World>
    var fcn: b3CastResultFcn
    var filter: b3QueryFilter
    var fraction: Float
    var origin: b3Pos
    var userContext: UnsafeMutableRawPointer?
}

private func RayCastCallback(_ input: b3RayCastInput, _ proxyId: Int32, _ userData: UInt64, _ context: UnsafeMutableRawPointer?) -> Float {
    let shapeId = Int32(truncatingIfNeeded: userData)
    let worldContext = context!.assumingMemoryBound(to: WorldRayCastContext.self)
    let world = worldContext.pointee.world

    let shape = b3Array_Get(world.pointee.shapes, shapeId)
    let shapeFilter = shape.pointee.filter
    let queryFilter = worldContext.pointee.filter

    if b3ShouldQueryCollide(shapeFilter, queryFilter) == false {
        return input.maxFraction
    }

    let body = b3Array_Get(world.pointee.bodies, shape.pointee.bodyId)
    let bodyTransform = b3GetBodyTransformQuick(world, body)
    let transform = b3ToRelativeTransform(bodyTransform, worldContext.pointee.origin)

    var localInput = input
    localInput.origin = b3Vec3_zero
    let output = b3RayCastShape(shape.pointee, transform, localInput)

    if output.hit {
        B3_ASSERT(output.fraction <= input.maxFraction)

        let id = b3ShapeId(index1: shapeId + 1, world0: world.pointee.worldId, generation: shape.pointee.generation)
        let point = b3OffsetPos(worldContext.pointee.origin, output.point)
        let materialIndex = b3ClampInt(output.materialIndex, 0, shape.pointee.materialCount - 1)
        let userMaterialId = b3GetShapeMaterials(shape)[Int(materialIndex)].userMaterialId

        let triangleIndex = output.triangleIndex
        let childIndex = output.childIndex
        let fraction = worldContext.pointee.fcn(
            id, point, output.normal, output.fraction, userMaterialId, triangleIndex, childIndex, worldContext.pointee.userContext
        )

        // The user may return -1 to skip this shape
        if 0.0 <= fraction && fraction <= 1.0 {
            worldContext.pointee.fraction = fraction
        }

        return fraction
    }

    return input.maxFraction
}

/// Cast a ray into the world to collect shapes in the path of the ray. Your callback function
/// controls whether you get the closest point, any point, or n-points.
/// @note The callback function may receive shapes in any order
/// @param worldId The world to cast the ray against
/// @param origin The start point of the ray
/// @param translation The translation of the ray from the start point to the end point
/// @param filter Contains bit flags to filter unwanted shapes from the results
/// @param fcn A user implemented callback function
/// @param context A user context that is passed along to the callback function
/// @return traversal performance counters
public func b3World_CastRay(
    _ worldId: b3WorldId, _ origin: b3Pos, _ translation: b3Vec3, _ filter: b3QueryFilter, _ fcn: b3CastResultFcn,
    _ context: UnsafeMutableRawPointer?
) -> b3TreeStats {
    var treeStats = b3TreeStats()

    guard B3_CHECK_INPUT(b3IsValidPosition(origin)) else { return treeStats }
    guard B3_CHECK_INPUT(b3IsValidVec3(translation)) else { return treeStats }

    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return treeStats
    }

    // The tree traverses in float relative to the world origin. Each shape is then re-differenced at
    // full precision against the origin, so a hit stays accurate far from the origin.
    var input = b3RayCastInput(origin: b3ToVec3(origin), translation: translation, maxFraction: 1.0)

    var worldContext = WorldRayCastContext(world: world, fcn: fcn, filter: filter, fraction: 1.0, origin: origin, userContext: context)

    withUnsafeMutablePointer(to: &worldContext) { worldContext in
        var i = 0
        while i < Int(b3_bodyTypeCount.rawValue) {
            let treeResult = b3DynamicTree_RayCast(world.pointee.broadPhase.trees[i], input, filter.maskBits, false) {
                RayCastCallback($0, $1, $2, UnsafeMutableRawPointer(worldContext))
            }
            treeStats.nodeVisits += treeResult.nodeVisits
            treeStats.leafVisits += treeResult.leafVisits

            if worldContext.pointee.fraction == 0.0 {
                break
            }

            input.maxFraction = worldContext.pointee.fraction
            i += 1
        }
    }

    return treeStats
}

/// Cast a ray against the static shapes. This reads the static tree with relaxed atomics, so it
/// may run while the world steps.
public func b3World_CastRay_Static(
    _ worldId: b3WorldId, _ origin: b3Pos, _ translation: b3Vec3, _ filter: b3QueryFilter, _ fcn: b3CastResultFcn,
    _ context: UnsafeMutableRawPointer?
) -> b3TreeStats {
    guard B3_CHECK_INPUT(b3IsValidPosition(origin)) else { return b3TreeStats() }
    guard B3_CHECK_INPUT(b3IsValidVec3(translation)) else { return b3TreeStats() }

    let world = b3GetWorldFromId(worldId)

    let input = b3RayCastInput(origin: b3ToVec3(origin), translation: translation, maxFraction: 1.0)
    var worldContext = WorldRayCastContext(world: world, fcn: fcn, filter: filter, fraction: 1.0, origin: origin, userContext: context)

    return withUnsafeMutablePointer(to: &worldContext) { worldContext in
        b3DynamicTree_RayCastRelaxed(world.pointee.broadPhase.trees[Int(b3_staticBody.rawValue)], input, filter.maskBits, false) {
            RayCastCallback($0, $1, $2, UnsafeMutableRawPointer(worldContext))
        }
    }
}

// This callback finds the closest hit. This is the most common callback used in games.
private func b3RayCastClosestFcn(
    _ shapeId: b3ShapeId, _ point: b3Pos, _ normal: b3Vec3, _ fraction: Float, _ userMaterialId: UInt64, _ triangleIndex: Int32,
    _ childIndex: Int32, _ context: UnsafeMutableRawPointer?
) -> Float {
    // Ignore initial overlap
    if fraction == 0.0 {
        return -1.0
    }

    let rayResult = context!.assumingMemoryBound(to: b3RayResult.self)
    rayResult.pointee.shapeId = shapeId
    rayResult.pointee.point = point
    rayResult.pointee.normal = normal
    rayResult.pointee.fraction = fraction
    rayResult.pointee.userMaterialId = userMaterialId
    rayResult.pointee.triangleIndex = triangleIndex
    rayResult.pointee.childIndex = childIndex
    rayResult.pointee.hit = true
    return fraction
}

/// Cast a ray into the world to collect the closest hit. This is a convenience function. Ignores
/// initial overlap. This is less general than b3World_CastRay() and does not allow for custom
/// filtering.
public func b3World_CastRayClosest(_ worldId: b3WorldId, _ origin: b3Pos, _ translation: b3Vec3, _ filter: b3QueryFilter) -> b3RayResult {
    var result = b3RayResult()

    guard B3_CHECK_INPUT(b3IsValidPosition(origin)) else { return result }
    guard B3_CHECK_INPUT(b3IsValidVec3(translation)) else { return result }

    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return result
    }

    // The tree traverses in float relative to the world origin. Each shape is then re-differenced at
    // full precision against its body, so a hit stays accurate far from the origin.
    var input = b3RayCastInput(origin: b3ToVec3(origin), translation: translation, maxFraction: 1.0)

    withUnsafeMutablePointer(to: &result) { result in
        var worldContext = WorldRayCastContext(
            world: world,
            fcn: { a, b, c, d, e, f, g, h in b3RayCastClosestFcn(a, b, c, d, e, f, g, h) },
            filter: filter,
            fraction: 1.0,
            origin: origin,
            userContext: UnsafeMutableRawPointer(result)
        )

        withUnsafeMutablePointer(to: &worldContext) { worldContext in
            var i = 0
            while i < Int(b3_bodyTypeCount.rawValue) {
                let treeResult = b3DynamicTree_RayCast(world.pointee.broadPhase.trees[i], input, filter.maskBits, false) {
                    RayCastCallback($0, $1, $2, UnsafeMutableRawPointer(worldContext))
                }
                result.pointee.nodeVisits += treeResult.nodeVisits
                result.pointee.leafVisits += treeResult.leafVisits

                if worldContext.pointee.fraction == 0.0 {
                    break
                }

                input.maxFraction = worldContext.pointee.fraction
                i += 1
            }
        }
    }

    return result
}

// MARK: Shape casts

private struct WorldShapeCastContext {
    var world: UnsafeMutablePointer<b3World>
    var fcn: b3CastResultFcn
    var filter: b3QueryFilter
    var fraction: Float
    var origin: b3Pos
    // origin relative input
    var input: b3ShapeCastInput
    var userContext: UnsafeMutableRawPointer?
}

private func b3ShapeCastCallback(_ input: b3BoxCastInput, _ proxyId: Int32, _ userData: UInt64, _ context: UnsafeMutableRawPointer?) -> Float {
    let shapeId = Int32(truncatingIfNeeded: userData)
    let worldContext = context!.assumingMemoryBound(to: WorldShapeCastContext.self)
    let world = worldContext.pointee.world

    let shape = b3Array_Get(world.pointee.shapes, shapeId)
    let shapeFilter = shape.pointee.filter
    let queryFilter = worldContext.pointee.filter

    if b3ShouldQueryCollide(shapeFilter, queryFilter) == false {
        return input.maxFraction
    }

    // Rebuild from the origin relative input, taking only the advancing fraction from the tree.
    // The tree box is world float and would lose the cast far from the origin.
    var localInput = worldContext.pointee.input
    localInput.maxFraction = input.maxFraction

    // Re-center on the query origin so the per-shape cast stays in float precision far from the origin
    let body = b3Array_Get(world.pointee.bodies, shape.pointee.bodyId)
    let transform = b3ToRelativeTransform(b3GetBodyTransformQuick(world, body), worldContext.pointee.origin)

    let output = b3ShapeCastShape(shape.pointee, transform, localInput)

    if output.hit {
        let id = b3ShapeId(index1: shapeId + 1, world0: world.pointee.worldId, generation: shape.pointee.generation)
        let materialIndex = b3ClampInt(output.materialIndex, 0, shape.pointee.materialCount - 1)
        let userMaterialId = b3GetShapeMaterials(shape)[Int(materialIndex)].userMaterialId

        let triangleIndex = output.triangleIndex
        let childIndex = output.childIndex
        let fraction = worldContext.pointee.fcn(
            id, b3OffsetPos(worldContext.pointee.origin, output.point), output.normal, output.fraction, userMaterialId, triangleIndex,
            childIndex, worldContext.pointee.userContext
        )

        // The user may return -1 to skip this shape
        if 0.0 <= fraction && fraction <= 1.0 {
            worldContext.pointee.fraction = fraction
        }

        return fraction
    }

    return input.maxFraction
}

/// C's `WorldShapeCastContext worldContext = { 0 }` and the fields
/// `b3World_CastShape` and `b3World_CastShape_Static` set.
@inline(__always)
private func b3MakeShapeCastContext(
    _ world: UnsafeMutablePointer<b3World>, _ origin: b3Pos, _ proxy: b3ShapeProxy, _ translation: b3Vec3, _ filter: b3QueryFilter,
    _ fcn: b3CastResultFcn, _ context: UnsafeMutableRawPointer?
) -> WorldShapeCastContext {
    var input = b3ShapeCastInput()
    input.proxy = proxy
    input.translation = translation
    input.maxFraction = 1.0
    input.canEncroach = false
    return WorldShapeCastContext(world: world, fcn: fcn, filter: filter, fraction: 1.0, origin: origin, input: input, userContext: context)
}

/// Cast a shape through the world. Similar to a cast ray except that a shape is cast instead of a
/// point. The proxy is relative to the origin.
/// @see b3World_CastRay
public func b3World_CastShape(
    _ worldId: b3WorldId, _ origin: b3Pos, _ proxy: b3ShapeProxy, _ translation: b3Vec3, _ filter: b3QueryFilter,
    _ fcn: b3CastResultFcn, _ context: UnsafeMutableRawPointer?
) -> b3TreeStats {
    var treeStats = b3TreeStats()

    guard B3_CHECK_INPUT(b3IsValidPosition(origin)) else { return treeStats }
    guard B3_CHECK_INPUT(b3IsValidVec3(translation)) else { return treeStats }

    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return treeStats
    }

    var worldContext = b3MakeShapeCastContext(world, origin, proxy, translation, filter, fcn, context)

    // Bound the proxy in origin relative space then lift to a conservative world float box. The tree
    // node boxes use the same directed rounding, so the swept box never clips a shape far from the
    // origin. Per shape casts re-difference at full precision against the carried origin.
    let localBox = b3MakeAABB(proxy.points!, proxy.count, proxy.radius)
    var treeInput = b3BoxCastInput(box: b3OffsetAABB(localBox, origin), translation: translation, maxFraction: 1.0)

    withUnsafeMutablePointer(to: &worldContext) { worldContext in
        var i = 0
        while i < Int(b3_bodyTypeCount.rawValue) {
            let treeResult = b3DynamicTree_BoxCast(world.pointee.broadPhase.trees[i], treeInput, filter.maskBits, false) {
                b3ShapeCastCallback($0, $1, $2, UnsafeMutableRawPointer(worldContext))
            }
            treeStats.nodeVisits += treeResult.nodeVisits
            treeStats.leafVisits += treeResult.leafVisits

            if worldContext.pointee.fraction == 0.0 {
                break
            }

            treeInput.maxFraction = worldContext.pointee.fraction
            i += 1
        }
    }

    return treeStats
}

/// Cast a shape against the static shapes. This reads the static tree with relaxed atomics, so it
/// may run while the world steps.
public func b3World_CastShape_Static(
    _ worldId: b3WorldId, _ origin: b3Pos, _ proxy: b3ShapeProxy, _ translation: b3Vec3, _ filter: b3QueryFilter,
    _ fcn: b3CastResultFcn, _ context: UnsafeMutableRawPointer?
) -> b3TreeStats {
    guard B3_CHECK_INPUT(b3IsValidPosition(origin)) else { return b3TreeStats() }
    guard B3_CHECK_INPUT(b3IsValidVec3(translation)) else { return b3TreeStats() }

    let world = b3GetWorldFromId(worldId)

    var worldContext = b3MakeShapeCastContext(world, origin, proxy, translation, filter, fcn, context)

    let localBox = b3MakeAABB(proxy.points!, proxy.count, proxy.radius)
    let treeInput = b3BoxCastInput(box: b3OffsetAABB(localBox, origin), translation: translation, maxFraction: 1.0)

    return withUnsafeMutablePointer(to: &worldContext) { worldContext in
        b3DynamicTree_BoxCastRelaxed(world.pointee.broadPhase.trees[Int(b3_staticBody.rawValue)], treeInput, filter.maskBits, false) {
            b3ShapeCastCallback($0, $1, $2, UnsafeMutableRawPointer(worldContext))
        }
    }
}

// MARK: Mover cast

private struct WorldMoverCastContext {
    var world: UnsafeMutablePointer<b3World>
    var fcn: b3MoverFilterFcn?
    var filter: b3QueryFilter
    var fraction: Float
    var origin: b3Pos
    // origin relative input
    var input: b3ShapeCastInput
    var userContext: UnsafeMutableRawPointer?
}

private func MoverCastCallback(_ input: b3BoxCastInput, _ proxyId: Int32, _ userData: UInt64, _ context: UnsafeMutableRawPointer?) -> Float {
    let shapeId = Int32(truncatingIfNeeded: userData)
    let worldContext = context!.assumingMemoryBound(to: WorldMoverCastContext.self)
    let world = worldContext.pointee.world

    let shape = b3Array_Get(world.pointee.shapes, shapeId)
    let shapeFilter = shape.pointee.filter
    let queryFilter = worldContext.pointee.filter

    if b3ShouldQueryCollide(shapeFilter, queryFilter) == false {
        return worldContext.pointee.fraction
    }

    if let fcn = worldContext.pointee.fcn {
        let id = b3ShapeId(index1: shapeId + 1, world0: world.pointee.worldId, generation: shape.pointee.generation)
        let shouldCollide = fcn(id, worldContext.pointee.userContext)
        if shouldCollide == false {
            return worldContext.pointee.fraction
        }
    }

    // Rebuild from the origin relative input, taking only the advancing fraction from the tree
    var localInput = worldContext.pointee.input
    localInput.maxFraction = input.maxFraction

    // Re-center on the query origin so the per-shape cast stays in float precision far from the origin
    let body = b3Array_Get(world.pointee.bodies, shape.pointee.bodyId)
    let transform = b3ToRelativeTransform(b3GetBodyTransformQuick(world, body), worldContext.pointee.origin)

    let output = b3ShapeCastShape(shape.pointee, transform, localInput)
    if output.fraction == 0.0 {
        // Ignore overlapping shapes
        return worldContext.pointee.fraction
    }

    worldContext.pointee.fraction = output.fraction
    return output.fraction
}

/// Cast a capsule mover through the world. This is a special shape cast that handles sliding along
/// other shapes while reducing clipping. The mover is relative to the origin.
public func b3World_CastMover(
    _ worldId: b3WorldId, _ origin: b3Pos, _ mover: b3Capsule, _ translation: b3Vec3, _ filter: b3QueryFilter, _ fcn: b3MoverFilterFcn?,
    _ context: UnsafeMutableRawPointer?
) -> Float {
    guard B3_CHECK_INPUT(b3IsValidPosition(origin)) else { return 1.0 }
    guard B3_CHECK_INPUT(b3IsValidVec3(translation)) else { return 1.0 }

    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return 1.0
    }

    // C's proxy points at `&mover->center1`, the capsule's two centers in a row.
    var mover = mover
    return withUnsafePointer(to: &mover) { moverPointer in
        let centers = UnsafeRawPointer(moverPointer).assumingMemoryBound(to: b3Vec3.self)
        let radius = moverPointer.pointee.radius

        var worldContext = WorldMoverCastContext(
            world: world, fcn: fcn, filter: filter, fraction: 1.0, origin: origin, input: b3ShapeCastInput(), userContext: context
        )
        worldContext.input.proxy = b3ShapeProxy(points: centers, count: 2, radius: radius)
        worldContext.input.translation = translation
        worldContext.input.maxFraction = 1.0
        worldContext.input.canEncroach = radius > 0.0

        // Bound the capsule in origin relative space then lift to a conservative world float box
        var treeInput = b3BoxCastInput(box: b3OffsetAABB(b3MakeAABB(centers, 2, radius), origin), translation: translation, maxFraction: 1.0)

        withUnsafeMutablePointer(to: &worldContext) { worldContext in
            var i = 0
            while i < Int(b3_bodyTypeCount.rawValue) {
                _ = b3DynamicTree_BoxCast(world.pointee.broadPhase.trees[i], treeInput, filter.maskBits, false) {
                    MoverCastCallback($0, $1, $2, UnsafeMutableRawPointer(worldContext))
                }

                if worldContext.pointee.fraction == 0.0 {
                    break
                }

                treeInput.maxFraction = worldContext.pointee.fraction
                i += 1
            }
        }

        return worldContext.fraction
    }
}
