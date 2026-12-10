//
//  Shape.swift
//  Physics3D
//
//  Box3D's shape.c, the functions of a shape alone that need no world:
//  bounds (plain, fat and swept), centroid, area, projected area, mass,
//  extents, ray and shape casts, overlap, mover planes, proxies and time of
//  impact, including the mesh, height field and compound time of impact.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  Shape creation, destruction, the broad-phase proxies, the `b3Shape_*`
//  API, wind and `b3GetShapeUserMaterialId` come with the world.
//  `b3MakeShapeProxy` and `b3ShapeTimeOfImpact` take the shape by pointer:
//  a proxy points into the shape's union, as C's does.
//  `b3MakeLocalProxy` and `b3ComputeProxyAABB` are in ShapeProxy.swift.
//

/// The address of a shape's union, its last field: the capsule's or the
/// sphere's first center, as C's `&shape->capsule.center1`.
@inline(__always)
private func b3ShapeUnionPoints(_ shape: UnsafePointer<b3Shape>) -> UnsafePointer<b3Vec3> {
    (UnsafeRawPointer(shape) + (MemoryLayout<b3Shape>.size - MemoryLayout<b3ShapeUnion>.size)).assumingMemoryBound(to: b3Vec3.self)
}

func b3ComputeShapeAABB(_ shape: b3Shape, _ transform: b3Transform) -> b3AABB {
    switch shape.type {
    case b3_capsuleShape:
        return b3ComputeCapsuleAABB(shape.capsule, transform)

    case b3_compoundShape:
        return b3ComputeCompoundAABB(shape.compound!, transform)

    case b3_heightShape:
        return b3ComputeHeightFieldAABB(shape.heightField!, transform)

    case b3_hullShape:
        return b3ComputeHullAABB(shape.hull!, transform)

    case b3_meshShape:
        return b3ComputeMeshAABB(shape.mesh.data!, transform, shape.mesh.scale)

    case b3_sphereShape:
        return b3ComputeSphereAABB(shape.sphere, transform)

    default:
        B3_ASSERT(false)
        let empty = b3AABB(lowerBound: transform.p, upperBound: transform.p)
        return empty
    }
}

/// Conservative world AABB for a shape inflated by extra margin. Box3D's
/// single precision build: the shape's box, grown.
func b3ComputeFatShapeAABB(_ shape: b3Shape, _ transform: b3WorldTransform, _ extra: Float) -> b3AABB {
    let r = b3Vec3(x: extra, y: extra, z: extra)
    var aabb = b3ComputeShapeAABB(shape, transform)
    aabb.lowerBound = b3Sub(aabb.lowerBound, r)
    aabb.upperBound = b3Add(aabb.upperBound, r)
    return aabb
}

func b3ComputeSweptShapeAABB(_ shape: b3Shape, _ sweep: b3Sweep, _ time: Float) -> b3AABB {
    B3_ASSERT(0.0 <= time && time <= 1.0)
    let xf1 = b3Transform(p: b3Sub(sweep.c1, b3RotateVector(sweep.q1, sweep.localCenter)), q: sweep.q1)
    let xf2 = b3GetSweepTransform(sweep, time)

    switch shape.type {
    case b3_capsuleShape:
        return b3ComputeSweptCapsuleAABB(shape.capsule, xf1, xf2)

    case b3_hullShape:
        return b3ComputeSweptHullAABB(shape.hull!, xf1, xf2)

    case b3_sphereShape:
        return b3ComputeSweptSphereAABB(shape.sphere, xf1, xf2)

    default:
        B3_ASSERT(false)
        return b3AABB(lowerBound: xf1.p, upperBound: xf1.p)
    }
}

func b3GetShapeCentroid(_ shape: b3Shape) -> b3Vec3 {
    switch shape.type {
    case b3_capsuleShape:
        return b3Lerp(shape.capsule.center1, shape.capsule.center2, 0.5)
    case b3_compoundShape:
        let aabb = b3ComputeCompoundAABB(shape.compound!, b3Transform_identity)
        return b3AABB_Center(aabb)
    case b3_sphereShape:
        return shape.sphere.center
    case b3_hullShape:
        return shape.hull!.pointee.center
    case b3_meshShape:
        let aabb = b3ComputeMeshAABB(shape.mesh.data!, b3Transform_identity, shape.mesh.scale)
        return b3AABB_Center(aabb)
    case b3_heightShape:
        let aabb = b3ComputeHeightFieldAABB(shape.heightField!, b3Transform_identity)
        return b3AABB_Center(aabb)
    default:
        return b3Vec3_zero
    }
}

func b3GetShapeArea(_ shape: b3Shape) -> Float {
    // todo_erin fix these
    switch shape.type {
    case b3_capsuleShape:
        return 2.0 * b3Length(b3Sub(shape.capsule.center1, shape.capsule.center2)) + 2.0 * B3_PI * shape.capsule.radius

    case b3_hullShape:
        return shape.hull!.pointee.surfaceArea

    case b3_sphereShape:
        return 2.0 * B3_PI * shape.sphere.radius

    default:
        return 0.0
    }
}

/// This projects the shape surface area onto a plane
func b3GetShapeProjectedArea(_ shape: b3Shape, _ planeNormal: b3Vec3) -> Float {
    switch shape.type {
    case b3_capsuleShape:
        let radius = shape.capsule.radius
        let axis = b3Sub(shape.capsule.center2, shape.capsule.center1)
        let projectedLength = b3Length(b3Cross(axis, planeNormal))
        let cylinderArea = 2.0 * radius * projectedLength
        let sphereArea = B3_PI * radius * radius
        return sphereArea + cylinderArea

    case b3_hullShape:
        return b3ComputeHullProjectedArea(shape.hull!, planeNormal)

    case b3_sphereShape:
        return B3_PI * shape.sphere.radius * shape.sphere.radius

    default:
        return 0.0
    }
}

func b3ComputeShapeMass(_ shape: b3Shape) -> b3MassData {
    switch shape.type {
    case b3_capsuleShape:
        return b3ComputeCapsuleMass(shape.capsule, shape.density)

    case b3_hullShape:
        return b3ComputeHullMass(shape.hull!, shape.density)

    case b3_sphereShape:
        return b3ComputeSphereMass(shape.sphere, shape.density)

    default:
        return b3MassData()
    }
}

func b3ComputeShapeExtent(_ shape: b3Shape, _ localCenter: b3Vec3) -> b3ShapeExtent {
    var extent = b3ShapeExtent()

    switch shape.type {
    case b3_capsuleShape:
        let radius = shape.capsule.radius
        extent.minExtent = radius
        let c1 = b3Sub(shape.capsule.center1, localCenter)
        let c2 = b3Sub(shape.capsule.center2, localCenter)
        let r = b3Vec3(x: radius, y: radius, z: radius)
        extent.maxExtent = b3Add(b3Max(b3Abs(c1), b3Abs(c2)), r)

    case b3_compoundShape:
        // This is shouldn't be needed but here for completeness
        let aabb = b3ComputeCompoundAABB(shape.compound!, b3Transform_identity)
        let r1 = b3Length(b3Sub(aabb.lowerBound, localCenter))
        let r2 = b3Length(b3Sub(aabb.upperBound, localCenter))
        extent.minExtent = b3MinFloat(r1, r2)
        let p = b3FarthestPointOnAABB(aabb, localCenter)
        extent.maxExtent = b3Abs(b3Sub(p, localCenter))

    case b3_sphereShape:
        let radius = shape.sphere.radius
        extent.minExtent = radius
        let h = b3Abs(b3Sub(shape.sphere.center, localCenter))
        let r = b3Vec3(x: radius, y: radius, z: radius)
        extent.maxExtent = b3Add(h, r)

    case b3_hullShape:
        extent = b3ComputeHullExtent(shape.hull!, localCenter)

    case b3_meshShape:
        // This is needed for kinematic mesh sleeping
        let aabb = b3ComputeMeshAABB(shape.mesh.data!, b3Transform_identity, shape.mesh.scale)
        let r1 = b3Length(b3Sub(aabb.lowerBound, localCenter))
        let r2 = b3Length(b3Sub(aabb.upperBound, localCenter))
        extent.minExtent = b3MinFloat(r1, r2)
        let p = b3FarthestPointOnAABB(aabb, localCenter)
        extent.maxExtent = b3Abs(b3Sub(p, localCenter))

    default:
        break
    }

    return extent
}

func b3ComputeShapeMinExtent(_ shape: b3Shape, _ localCenter: b3Vec3) -> Float {
    switch shape.type {
    case b3_capsuleShape:
        return shape.capsule.radius

    case b3_sphereShape:
        return shape.sphere.radius

    case b3_hullShape:
        return shape.hull!.pointee.innerRadius

    default:
        return b3ComputeShapeExtent(shape, localCenter).minExtent
    }
}

func b3RayCastShape(_ shape: b3Shape, _ transform: b3Transform, _ input: b3RayCastInput) -> b3CastOutput {
    var localInput = input
    localInput.origin = b3InvTransformPoint(transform, input.origin)
    localInput.translation = b3InvRotateVector(transform.q, input.translation)

    var output = b3CastOutput()
    switch shape.type {
    case b3_capsuleShape:
        output = b3RayCastCapsule(shape.capsule, localInput)
    case b3_compoundShape:
        output = b3RayCastCompound(shape.compound!, localInput)
    case b3_sphereShape:
        output = b3RayCastSphere(shape.sphere, localInput)
    case b3_hullShape:
        output = b3RayCastHull(shape.hull!, localInput)
    case b3_meshShape:
        output = b3RayCastMesh(shape.mesh, localInput)
    case b3_heightShape:
        output = b3RayCastHeightField(shape.heightField!, localInput)
    default:
        return output
    }

    output.point = b3TransformPoint(transform, output.point)
    output.normal = b3RotateVector(transform.q, output.normal)
    return output
}

func b3ShapeCastShape(_ shape: b3Shape, _ transform: b3Transform, _ input: b3ShapeCastInput) -> b3CastOutput {
    withUnsafeTemporaryAllocation(of: b3Vec3.self, capacity: Int(B3_MAX_SHAPE_CAST_POINTS)) { buffer in
        let localPoints = buffer.baseAddress!
        var localInput = input

        localInput.proxy.count = b3MinInt(input.proxy.count, B3_MAX_SHAPE_CAST_POINTS)
        for i in 0 ..< Int(max(localInput.proxy.count, 0)) {
            localPoints[i] = b3InvTransformPoint(transform, input.proxy.points![i])
        }

        localInput.proxy.points = UnsafePointer(localPoints)
        localInput.translation = b3InvRotateVector(transform.q, input.translation)

        var output = b3CastOutput()
        switch shape.type {
        case b3_capsuleShape:
            output = b3ShapeCastCapsule(shape.capsule, localInput)

        case b3_compoundShape:
            output = b3ShapeCastCompound(shape.compound!, localInput)

        case b3_heightShape:
            output = b3ShapeCastHeightField(shape.heightField!, localInput)

        case b3_hullShape:
            output = b3ShapeCastHull(shape.hull!, localInput)

        case b3_meshShape:
            output = b3ShapeCastMesh(shape.mesh, localInput)

        case b3_sphereShape:
            output = b3ShapeCastSphere(shape.sphere, localInput)

        default:
            return output
        }

        output.point = b3TransformPoint(transform, output.point)
        output.normal = b3RotateVector(transform.q, output.normal)
        return output
    }
}

func b3OverlapShape(_ shape: b3Shape, _ transform: b3Transform, _ proxy: b3ShapeProxy) -> Bool {
    let type = shape.type
    switch type {
    case b3_capsuleShape:
        return b3OverlapCapsule(shape.capsule, transform, proxy)

    case b3_compoundShape:
        return b3OverlapCompound(shape.compound!, transform, proxy)

    case b3_heightShape:
        return b3OverlapHeightField(shape.heightField!, transform, proxy)

    case b3_hullShape:
        return b3OverlapHull(shape.hull!, transform, proxy)

    case b3_meshShape:
        return b3OverlapMesh(shape.mesh, transform, proxy)

    case b3_sphereShape:
        return b3OverlapSphere(shape.sphere, transform, proxy)

    default:
        B3_ASSERT(false)
        return false
    }
}

/// Writes at most `planeCapacity` planes to `planes` and returns the count.
func b3CollideMover(
    _ planes: UnsafeMutablePointer<b3PlaneResult>, _ planeCapacity: Int32, _ shape: b3Shape, _ transform: b3Transform, _ mover: b3Capsule
) -> Int32 {
    if planeCapacity == 0 {
        return 0
    }

    var localMover = b3Capsule()
    localMover.center1 = b3InvTransformPoint(transform, mover.center1)
    localMover.center2 = b3InvTransformPoint(transform, mover.center2)
    localMover.radius = mover.radius

    var planeCount: Int32 = 0
    switch shape.type {
    case b3_capsuleShape:
        planeCount = b3CollideMoverAndCapsule(&planes.pointee, shape.capsule, localMover)

    case b3_compoundShape:
        planeCount = b3CollideMoverAndCompound(planes, planeCapacity, shape.compound!, localMover)

    case b3_sphereShape:
        planeCount = b3CollideMoverAndSphere(&planes.pointee, shape.sphere, localMover)

    case b3_hullShape:
        planeCount = b3CollideMoverAndHull(&planes.pointee, shape.hull!, localMover)

    case b3_meshShape:
        planeCount = b3CollideMoverAndMesh(planes, planeCapacity, shape.mesh, localMover)

    case b3_heightShape:
        planeCount = b3CollideMoverAndHeightField(planes, planeCapacity, shape.heightField!, localMover)

    default:
        B3_ASSERT(false)
    }

    for i in 0 ..< Int(planeCount) {
        planes[i].plane.normal = b3RotateVector(transform.q, planes[i].plane.normal)
        planes[i].point = b3TransformPoint(transform, planes[i].point)
        planes[i].materialIndex = b3ClampInt(planes[i].materialIndex, 0, shape.materialCount - 1)
    }

    return planeCount
}

/// A proxy for a convex shape. For a capsule or sphere it points into the
/// shape, for a hull into the hull's points.
func b3MakeShapeProxy(_ shape: UnsafePointer<b3Shape>) -> b3ShapeProxy {
    switch shape.pointee.type {
    case b3_capsuleShape:
        return b3ShapeProxy(points: b3ShapeUnionPoints(shape), count: 2, radius: shape.pointee.capsule.radius)

    case b3_sphereShape:
        return b3ShapeProxy(points: b3ShapeUnionPoints(shape), count: 1, radius: shape.pointee.sphere.radius)

    case b3_hullShape:
        let hull = shape.pointee.hull!
        let points = b3GetHullPoints(hull)
        return b3ShapeProxy(points: points, count: hull.pointee.vertexCount, radius: 0.0)

    default:
        B3_ASSERT(false)
        return b3ShapeProxy()
    }
}

// MARK: Time of impact

private struct b3MeshImpactContext {
    var toiInput = b3TOIInput()
    var toiOutput = b3TOIOutput()
    // Centroid of shape in body B local space
    var localCentroidB = b3Vec3()
    // Centroid of shape at beginning and end of sweep in mesh local space. Used for early out.
    var meshLocalCentroidB1 = b3Vec3()
    var meshLocalCentroidB2 = b3Vec3()
    var fallbackRadius: Float = 0
    var isSensor = false
}

private func b3MeshTimeOfImpactFcn(_ a: b3Vec3, _ b: b3Vec3, _ c: b3Vec3, _ triangleIndex: Int32, _ toiContext: inout b3MeshImpactContext) -> Bool {
    // Early out for parallel movement
    let c1 = toiContext.meshLocalCentroidB1
    let c2 = toiContext.meshLocalCentroidB2

    let n = b3Normalize(b3Cross(b3Sub(b, a), b3Sub(c, a)))
    let offset1 = b3Dot(n, b3Sub(c1, a))
    let offset2 = b3Dot(n, b3Sub(c2, a))

    if offset1 < 0.0 {
        // Started behind or finished in front
        return true
    }

    if toiContext.isSensor == false && offset1 - offset2 < toiContext.fallbackRadius && offset2 > toiContext.fallbackRadius {
        // Finished in front
        return true
    }

    var triangle = FixedArray3(repeating: a)
    triangle[1] = b
    triangle[2] = c
    triangle.withUnsafeBufferPointer { points in
        toiContext.toiInput.proxyA.points = points.baseAddress
        toiContext.toiInput.proxyA.count = 3

        var output = b3TimeOfImpact(toiContext.toiInput)

        // It is possible for a hit at fraction == 0

        if 0.0 < output.fraction && output.fraction < toiContext.toiInput.maxFraction {
            toiContext.toiOutput = output
            toiContext.toiInput.maxFraction = output.fraction
        } else if 0.0 == output.fraction {
            // fallback to TOI of a small circle around the fast shape centroid
            var fallbackInput = toiContext.toiInput
            let fallbackRadius = toiContext.fallbackRadius
            output = withUnsafePointer(to: toiContext.localCentroidB) { centroid in
                fallbackInput.proxyB = b3ShapeProxy(points: centroid, count: 1, radius: fallbackRadius + B3_LINEAR_SLOP)
                return b3TimeOfImpact(fallbackInput)
            }

            if 0.0 < output.fraction && output.fraction < toiContext.toiInput.maxFraction {
                toiContext.toiOutput = output
                toiContext.toiInput.maxFraction = output.fraction
                toiContext.toiOutput.usedFallback = true
            }
        }
    }

    // Continue the query
    return true
}

private struct b3CompoundImpactContext {
    var toiInput = b3TOIInput()
    var toiOutput = b3TOIOutput()
    var compoundTransform = b3Transform()

    // Bounds local to compound
    var localSweepBoundsB = b3AABB()

    // Centroid of shape in body B local space
    var localCentroidB = b3Vec3()
    var fallbackRadius: Float = 0
}

/// Implements b3CompoundQueryFcn
private func b3CompoundTimeOfImpactFcn(_ compound: UnsafePointer<b3CompoundData>, _ childIndex: Int32, _ toiContext: inout b3CompoundImpactContext) -> Bool {
    let child = b3GetCompoundChild(compound, childIndex)

    var output = b3TOIOutput()
    toiContext.toiInput.sweepA = b3MakeCompoundChildSweep(toiContext.compoundTransform, child.transform)

    switch child.type {
    case b3_capsuleShape:
        let capsule = child.capsule
        var centers = FixedArray2(repeating: capsule.center1)
        centers[1] = capsule.center2
        output = centers.withUnsafeBufferPointer { points in
            toiContext.toiInput.proxyA.points = points.baseAddress
            toiContext.toiInput.proxyA.count = 2
            toiContext.toiInput.proxyA.radius = capsule.radius
            return b3TimeOfImpact(toiContext.toiInput)
        }

    case b3_hullShape:
        toiContext.toiInput.proxyA.points = b3GetHullPoints(child.hull!)
        toiContext.toiInput.proxyA.count = child.hull!.pointee.vertexCount
        toiContext.toiInput.proxyA.radius = 0.0
        output = b3TimeOfImpact(toiContext.toiInput)

    case b3_meshShape:
        var meshContext = b3MeshImpactContext()
        meshContext.toiInput = toiContext.toiInput
        meshContext.isSensor = false
        meshContext.localCentroidB = toiContext.localCentroidB
        meshContext.fallbackRadius = toiContext.fallbackRadius

        let meshWorldTransform = b3MulTransforms(toiContext.compoundTransform, child.transform)

        let sweepB = toiContext.toiInput.sweepB
        let xfB1 = b3Transform(p: b3Sub(sweepB.c1, b3RotateVector(sweepB.q1, sweepB.localCenter)), q: sweepB.q1)
        let xfB2 = b3Transform(p: b3Sub(sweepB.c2, b3RotateVector(sweepB.q2, sweepB.localCenter)), q: sweepB.q2)

        meshContext.meshLocalCentroidB1 = b3InvTransformPoint(meshWorldTransform, b3TransformPoint(xfB1, meshContext.localCentroidB))
        meshContext.meshLocalCentroidB2 = b3InvTransformPoint(meshWorldTransform, b3TransformPoint(xfB2, meshContext.localCentroidB))

        // Bounds local to mesh
        let localBounds = b3AABB_Transform(b3InvertTransform(child.transform), toiContext.localSweepBoundsB)

        b3QueryMesh(child.mesh, localBounds) { a, b, c, triangleIndex in
            b3MeshTimeOfImpactFcn(a, b, c, triangleIndex, &meshContext)
        }

        output = meshContext.toiOutput

    case b3_sphereShape:
        let sphere = child.sphere
        output = withUnsafePointer(to: sphere.center) { center in
            toiContext.toiInput.proxyA.points = center
            toiContext.toiInput.proxyA.count = 1
            toiContext.toiInput.proxyA.radius = sphere.radius
            return b3TimeOfImpact(toiContext.toiInput)
        }

    default:
        B3_ASSERT(false)
    }

    if 0.0 < output.fraction && output.fraction < toiContext.toiInput.maxFraction {
        toiContext.toiOutput = output
        toiContext.toiInput.maxFraction = output.fraction
    }

    // Clear this to be safe
    toiContext.toiInput.proxyA = b3ShapeProxy()

    // Continue the query
    return true
}

/// The time of impact of shape B sweeping against shape A. A may be a
/// compound, a mesh or a height field (assumed static), or convex; B is
/// convex.
func b3ShapeTimeOfImpact(
    _ shapeA: UnsafePointer<b3Shape>, _ shapeB: UnsafePointer<b3Shape>, _ sweepA: b3Sweep, _ sweepB: b3Sweep, _ maxFraction: Float
) -> b3TOIOutput {
    let isSensor = shapeA.pointee.sensorIndex != B3_NULL_INDEX

    let typeA = shapeA.pointee.type
    if typeA == b3_compoundShape {
        // todo implement b3CompoundTimeOfImpact
        var context = b3CompoundImpactContext()
        context.toiInput.proxyB = b3MakeShapeProxy(shapeB)
        context.toiInput.sweepB = sweepB
        context.toiInput.maxFraction = maxFraction

        context.compoundTransform = b3Transform(p: sweepA.c1, q: sweepA.q1)

        let localCentroidB = b3GetShapeCentroid(shapeB.pointee)
        context.localCentroidB = localCentroidB

        let minExtent = b3ComputeShapeMinExtent(shapeB.pointee, context.localCentroidB)
        context.fallbackRadius = b3MaxFloat(0.75 * minExtent, B3_SPECULATIVE_DISTANCE)

        // Swept bounds of shapeB
        let bounds = b3ComputeSweptShapeAABB(shapeB.pointee, sweepB, maxFraction)

        // Bounds local to mesh
        let localBounds = b3AABB_Transform(b3InvertTransform(context.compoundTransform), bounds)
        context.localSweepBoundsB = localBounds

        b3QueryCompound(shapeA.pointee.compound!, localBounds) { compound, childIndex in
            b3CompoundTimeOfImpactFcn(compound, childIndex, &context)
        }

        return context.toiOutput
    }

    if typeA == b3_heightShape || typeA == b3_meshShape {
        // todo implement b3MeshTimeOfImpact and b3HeightFieldTimeOfImpact
        // Note: assuming mesh is static

        var context = b3MeshImpactContext()
        context.toiInput.sweepA = sweepA
        context.toiInput.proxyA.count = 3
        context.toiInput.proxyB = b3MakeShapeProxy(shapeB)
        context.toiInput.sweepB = sweepB
        context.toiInput.maxFraction = maxFraction
        context.isSensor = isSensor

        let localCentroidB = b3GetShapeCentroid(shapeB.pointee)
        context.localCentroidB = localCentroidB

        // Assume mesh is static
        let xfA = b3Transform(p: b3Sub(sweepA.c1, b3RotateVector(sweepA.q1, sweepA.localCenter)), q: sweepA.q1)
        let xfB1 = b3Transform(p: b3Sub(sweepB.c1, b3RotateVector(sweepB.q1, sweepB.localCenter)), q: sweepB.q1)
        let xfB2 = b3Transform(p: b3Sub(sweepB.c2, b3RotateVector(sweepB.q2, sweepB.localCenter)), q: sweepB.q2)

        context.meshLocalCentroidB1 = b3InvTransformPoint(xfA, b3TransformPoint(xfB1, localCentroidB))
        context.meshLocalCentroidB2 = b3InvTransformPoint(xfA, b3TransformPoint(xfB2, localCentroidB))

        let minExtent = b3ComputeShapeMinExtent(shapeB.pointee, context.localCentroidB)
        context.fallbackRadius = b3MaxFloat(0.5 * minExtent, B3_LINEAR_SLOP)

        // Swept bounds of shapeB
        // todo pass in xfA to get local bounds directly
        let bounds = b3ComputeSweptShapeAABB(shapeB.pointee, sweepB, maxFraction)

        // Bounds local to mesh
        let localBounds = b3AABB_Transform(b3InvertTransform(xfA), bounds)

        if typeA == b3_meshShape {
            b3QueryMesh(shapeA.pointee.mesh, localBounds) { a, b, c, triangleIndex in
                b3MeshTimeOfImpactFcn(a, b, c, triangleIndex, &context)
            }
        } else if typeA == b3_heightShape {
            b3QueryHeightField(shapeA.pointee.heightField!, localBounds) { a, b, c, triangleIndex in
                b3MeshTimeOfImpactFcn(a, b, c, triangleIndex, &context)
            }
        }

        return context.toiOutput
    }

    B3_ASSERT(shapeB.pointee.type != b3_compoundShape && shapeB.pointee.type != b3_meshShape && shapeB.pointee.type != b3_heightShape)

    var input = b3TOIInput()
    input.proxyA = b3MakeShapeProxy(shapeA)
    input.proxyB = b3MakeShapeProxy(shapeB)
    input.sweepA = sweepA
    input.sweepB = sweepB
    input.maxFraction = maxFraction

    let output = b3TimeOfImpact(input)

    return output
}
