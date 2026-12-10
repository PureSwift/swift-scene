//
//  TriangleManifold.swift
//  Physics3D
//
//  Box3D's triangle_manifold.c: contact manifolds between a triangle and a
//  sphere, a capsule or a hull. SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  Not ported: the `b3_triangleConvexCalls` and `b3_triangleCacheHits`
//  atomic counters, which the file defines but nothing reads or writes.
//

// cosine of hull normal versus edge axis tolerance.
let B3_CROSSING_TOLERANCE: Float = 0.1

struct b3TriangleData {
    var v1: b3Vec3, v2: b3Vec3, v3: b3Vec3
    var e1: b3Vec3, e2: b3Vec3, e3: b3Vec3
    var plane: b3Plane

    @inline(__always)
    init(v1: b3Vec3 = b3Vec3(), v2: b3Vec3 = b3Vec3(), v3: b3Vec3 = b3Vec3(), e1: b3Vec3 = b3Vec3(), e2: b3Vec3 = b3Vec3(), e3: b3Vec3 = b3Vec3(), plane: b3Plane = b3Plane()) {
        self.v1 = v1
        self.v2 = v2
        self.v3 = v3
        self.e1 = e1
        self.e2 = e2
        self.e3 = e3
        self.plane = plane
    }
}

/// `s_triangleFeatures`: indexed by the 3-bit vertex mask.
@inline(__always)
private func b3TriangleFeatureOfMask(_ mask: Int32) -> b3TriangleFeature {
    switch mask {
    case 1: return b3_featureVertex1 // 001
    case 2: return b3_featureVertex2 // 010
    case 3: return b3_featureEdge1 // 011  v1,v2
    case 4: return b3_featureVertex3 // 100
    case 5: return b3_featureEdge3 // 101  v1,v3
    case 6: return b3_featureEdge2 // 110  v2,v3
    case 7: return b3_featureTriangleFace // 111
    default: return b3_featureNone // 000  (unreachable)
    }
}

/// `edgesFeatures[index]`.
@inline(__always)
private func b3EdgeFeature(_ index: Int32) -> b3TriangleFeature {
    switch index {
    case 0: return b3_featureEdge1
    case 1: return b3_featureEdge2
    default: return b3_featureEdge3
    }
}

func b3GetTriangleFeature(_ cache: b3SimplexCache) -> b3TriangleFeature {
    let count = Int32(cache.count)
    B3_ASSERT(0 < count && count < 4)

    // Bit i set means triangle vertex i participates in the simplex.
    var mask: Int32 = 0
    for i in 0 ..< Int(count) {
        B3_ASSERT(cache.indexA[i] < 3)
        mask |= 1 << Int32(cache.indexA[i])
    }

    return b3TriangleFeatureOfMask(mask)
}

public func b3CollideTriangleAndSphere(_ manifold: inout b3LocalManifold, _ capacity: Int32, _ triangleA: UnsafePointer<b3Vec3>, _ sphereB: b3Sphere) {
    manifold.pointCount = 0

    if capacity == 0 {
        return
    }

    let center = sphereB.center
    let v1 = triangleA[0], v2 = triangleA[1], v3 = triangleA[2]
    let plane = b3MakePlaneFromPoints(v1, v2, v3)

    let offset = b3PlaneSeparation(plane, center)
    if offset < 0 {
        // Cull back side collision
        return
    }

    let radius = sphereB.radius

    // Closest point on triangle to sphere center
    let closest = b3ClosestPointOnTriangle(v1, v2, v3, center)

    // Test separating axis
    let squaredDistance = b3DistanceSquared(closest.point, center)
    let speculativeDistance = B3_SPECULATIVE_DISTANCE
    let maxDistance = radius + speculativeDistance
    if squaredDistance > maxDistance * maxDistance {
        return
    }

    let distance = squaredDistance.squareRoot()

    // Normal points from triangle to sphere
    let normal: b3Vec3
    if distance * distance > 1000 * FLT_MIN {
        normal = b3MulSV(1 / distance, b3Sub(center, closest.point))
    } else {
        normal = b3Normalize(b3Cross(b3Sub(v2, v1), b3Sub(v3, v1)))
    }

    // contact point mid-way
    // p = 0.5 * (c + q) - 0.5 * r * n
    let contactPoint = b3MulSV(0.5, b3Add(b3Sub(center, b3MulSV(radius, normal)), closest.point))

    manifold.normal = normal
    manifold.pointCount = 1
    manifold.feature = closest.feature

    let mp = manifold.points! + 0
    mp.pointee.point = contactPoint
    mp.pointee.separation = distance - radius
    mp.pointee.pair = b3FeaturePair_single
}

/// Clips the two vertices of `segment` against the side planes of the
/// triangle `points`.
func b3ClipSegmentToTriangleFace(_ segment: UnsafeMutablePointer<b3ClipVertex>, _ points: UnsafePointer<b3Vec3>, _ plane: b3Plane) -> Bool {
    var vertex1 = points[2]
    for i in 0 ..< 3 {
        let vertex2 = points[i]
        let tangent = b3Normalize(b3Sub(vertex2, vertex1))
        let binormal = b3Cross(tangent, plane.normal)

        let clipPlane = b3MakePlaneFromNormalAndPoint(binormal, vertex1)

        var vertexCount = 0
        let p1 = segment[0]
        let p2 = segment[1]

        let distance1 = b3PlaneSeparation(clipPlane, p1.position)
        let distance2 = b3PlaneSeparation(clipPlane, p2.position)

        // If the points are behind the plane
        if distance1 <= 0 {
            segment[vertexCount] = p1
            vertexCount += 1
        }
        if distance2 <= 0 {
            segment[vertexCount] = p2
            vertexCount += 1
        }

        // If the points are on different sides of the plane
        if (distance1 > 0) != (distance2 > 0) {
            // Find intersection point of edge and plane
            let t = distance1 / (distance1 - distance2)
            segment[vertexCount].position = b3Lerp(p1.position, p2.position, t)
            segment[vertexCount].pair = distance1 > 0 ? p1.pair : p2.pair
            vertexCount += 1
        }

        if vertexCount != 2 {
            return false
        }

        vertex1 = vertex2
    }

    return true
}

func b3QueryTriangleFaceAndCapsule(_ plane: b3Plane, _ capsule: b3Capsule) -> b3SeparatingAxis {
    let separation1 = b3PlaneSeparation(plane, capsule.center1)
    let separation2 = b3PlaneSeparation(plane, capsule.center2)

    if separation1 < separation2 {
        return b3SeparatingAxis(normal: plane.normal, separation: separation1, indexA: 0, indexB: 0)
    }

    return b3SeparatingAxis(normal: plane.normal, separation: separation2, indexA: 0, indexB: 1)
}

func b3QueryTriangleAndCapsuleEdges(_ vertices: UnsafePointer<b3Vec3>, _ plane: b3Plane, _ capsule: b3Capsule) -> b3SeparatingAxis {
    // Work in the local space of the capsule
    let p1 = capsule.center1
    let p2 = capsule.center2
    let capsuleEdge = b3Sub(p2, p1)

    // Find axis of minimum penetration
    var maxNormal = b3Vec3_zero
    var maxSeparation = -FLT_MAX
    var maxIndex1 = B3_NULL_INDEX
    var maxIndex2 = B3_NULL_INDEX
    let squaredTolerance: Float = 0.005 * 0.005

    var edgeIndex: Int32 = 2
    let a = b3Dot(capsuleEdge, plane.normal)
    var v1 = vertices[2]
    for index in 0 ..< Int32(3) {
        let v2 = vertices[Int(index)]
        let triangleEdge = b3Sub(v2, v1)
        let sideNormal = b3Normalize(b3Cross(triangleEdge, plane.normal))

        // Pretend the triangle edge embeds a zero area face with a side normal. This
        // provides a way to find an edge-edge normal that points outward from
        // the triangle.
        let b = b3Dot(capsuleEdge, sideNormal)

        // Is the capsule edge parallel to the triangle edge? If so, face contact can handle it.
        if a * a + b * b < squaredTolerance * b3LengthSquared(capsuleEdge) {
            v1 = v2
            edgeIndex = index
            continue
        }

        // Similar to hull vs hull (b3QueryEdgeDirections)
        var axis: b3Vec3
        if a * b <= 0 {
            let t = b / (b - a)
            axis = b3Lerp(sideNormal, plane.normal, t)
        } else {
            let t = b / (a + b)
            axis = b3Lerp(sideNormal, b3Neg(plane.normal), t)
        }

        B3_VALIDATE(b3LengthSquared(axis) > 1000 * FLT_MIN)
        axis = b3Normalize(axis)
        let separation = b3Dot(axis, b3Sub(p1, v1))

        if separation > maxSeparation {
            // Note: We don't exit early if we find a separating axis here since we want to
            // find the best one for caching and account for the convex radius later.
            maxNormal = axis
            maxSeparation = separation
            maxIndex1 = edgeIndex
            maxIndex2 = 0
        }

        v1 = v2
        edgeIndex = index
    }

    // Save result
    return b3SeparatingAxis(normal: maxNormal, separation: maxSeparation, indexA: maxIndex1, indexB: maxIndex2)
}

/// The two capsule centers, clip vertices with their feature pairs.
@inline(__always)
private func b3MakeCapsuleSegment(_ capsule: b3Capsule) -> FixedArray2<b3ClipVertex> {
    var segment = FixedArray2(repeating: b3ClipVertex())
    segment[0].position = capsule.center1
    segment[0].separation = 0
    segment[0].pair = b3MakeFeaturePair(b3_featureShapeA, 0, b3_featureShapeA, 0)
    segment[1].position = capsule.center2
    segment[1].separation = 0
    segment[1].pair = b3MakeFeaturePair(b3_featureShapeA, 1, b3_featureShapeA, 1)
    return segment
}

func b3BuildTriangleAndCapsuleFaceContact(_ manifold: inout b3LocalManifold, _ triangle: UnsafePointer<b3Vec3>, _ plane: b3Plane, _ capsule: b3Capsule) {
    B3_ASSERT(manifold.pointCount == 0)

    var segment = b3MakeCapsuleSegment(capsule)

    let havePoints = segment.withUnsafeMutableBufferPointer { b3ClipSegmentToTriangleFace($0.baseAddress!, triangle, plane) }
    if havePoints == false {
        return
    }

    let radius = capsule.radius
    let distance1 = b3PlaneSeparation(plane, segment[0].position)
    let distance2 = b3PlaneSeparation(plane, segment[1].position)

    let speculativeDistance = B3_SPECULATIVE_DISTANCE
    if distance1 > speculativeDistance + radius && distance2 > speculativeDistance + radius {
        return
    }

    // Average points. Half-way between capsule bottom and triangle plane.
    let point1 = b3MulSub(segment[0].position, 0.5 * (distance1 + capsule.radius), plane.normal)
    let point2 = b3MulSub(segment[1].position, 0.5 * (distance2 + capsule.radius), plane.normal)

    manifold.normal = plane.normal
    manifold.feature = b3_featureTriangleFace
    manifold.pointCount = 2

    var pt = manifold.points! + 0
    pt.pointee.point = point1
    pt.pointee.separation = distance1 - capsule.radius
    pt.pointee.pair = segment[0].pair

    pt = manifold.points! + 1
    pt.pointee.point = point2
    pt.pointee.separation = distance2 - capsule.radius
    pt.pointee.pair = segment[1].pair
}

func b3BuildTriangleAndCapsuleEdgeContact(_ manifold: inout b3LocalManifold, _ triangle: UnsafePointer<b3Vec3>, _ plane: b3Plane, _ capsule: b3Capsule, _ query: b3SeparatingAxis) {
    B3_ASSERT(0 <= query.indexA && query.indexA < 3)

    let p1 = capsule.center1
    let p2 = capsule.center2
    let capsuleEdge = b3Sub(p2, p1)

    let vs = triangle

    let v1 = vs[Int(query.indexA)]
    let v2 = vs[Int((query.indexA + 1) % 3)]
    let triangleEdge = b3Sub(v2, v1)

    let sideNormal = b3Normalize(b3Cross(triangleEdge, plane.normal))

    // Pretend the triangle edge embeds a zero area face with a side normal. This
    // provides a way to find an edge-edge normal that points outward from
    // the triangle.
    let a = b3Dot(capsuleEdge, plane.normal)
    let b = b3Dot(capsuleEdge, sideNormal)

    // Is the capsule edge parallel to the triangle edge? If so, face contact can handle it.
    let squaredTolerance: Float = 0.005 * 0.005
    if a * a + b * b < squaredTolerance * b3LengthSquared(capsuleEdge) {
        return
    }

    // Similar to hull vs hull (b3QueryEdgeDirections)
    let normal = query.normal
    let result = b3LineDistance(v1, triangleEdge, p1, capsuleEdge)

    if result.fraction1 < 0 || 1 < result.fraction1 || result.fraction2 < 0 || 1 < result.fraction2 {
        // closest point beyond end points
        return
    }

    let point = b3Lerp(result.point1, b3MulSub(result.point2, capsule.radius, normal), 0.5)
    let separation = b3Dot(normal, b3Sub(p1, v1))

    manifold.normal = normal
    manifold.pointCount = 1

    manifold.feature = b3EdgeFeature(query.indexA)

    let pt = manifold.points! + 0
    pt.pointee.point = point
    pt.pointee.separation = separation - capsule.radius
    pt.pointee.pair = b3MakeFeaturePair(b3_featureShapeA, query.indexA, b3_featureShapeB, query.indexB)
}

public func b3CollideTriangleAndCapsule(
    _ manifold: inout b3LocalManifold, _ capacity: Int32, _ triangleA: UnsafePointer<b3Vec3>, _ capsuleB: b3Capsule, _ cache: inout b3SimplexCache
) {
    manifold.pointCount = 0

    if capacity < 2 {
        return
    }

    let v1 = triangleA[0], v2 = triangleA[1], v3 = triangleA[2]
    let plane = b3MakePlaneFromPoints(v1, v2, v3)
    let capsuleCenter = b3Lerp(capsuleB.center1, capsuleB.center2, 0.5)

    let offset = b3PlaneSeparation(plane, capsuleCenter)
    if offset < 0 {
        // Cull back side collision
        return
    }

    // The capsule's centers, as C points at `&capsuleB->center1`.
    var centers = FixedArray2(repeating: capsuleB.center1)
    centers[1] = capsuleB.center2

    let distanceOutput = centers.withUnsafeBufferPointer { centerPoints in
        var distanceInput = b3DistanceInput()
        distanceInput.proxyA = b3ShapeProxy(points: triangleA, count: 3, radius: 0)
        distanceInput.proxyB = b3ShapeProxy(points: centerPoints.baseAddress, count: 2, radius: 0)
        distanceInput.transform = b3Transform_identity
        distanceInput.useRadii = false

        return b3ShapeDistance(distanceInput, &cache, nil, 0)
    }
    let speculativeDistance = B3_SPECULATIVE_DISTANCE
    let radius = capsuleB.radius
    if distanceOutput.distance > radius + speculativeDistance {
        // Shapes are separated, persist the cache
        return
    }

    if distanceOutput.distance > 100 * FLT_EPSILON {
        // Shallow penetration
        let delta = b3Normalize(b3Sub(distanceOutput.pointB, distanceOutput.pointA))

        // Try to create two contact points if closest points difference is nearly parallel to face normal
        let kTolerance: Float = 0.2
        let cosAngle = b3AbsFloat(b3Dot(plane.normal, delta))
        if cosAngle > kTolerance {
            // Clip capsule segment against side planes of reference face
            var segment = b3MakeCapsuleSegment(capsuleB)

            let havePoints = segment.withUnsafeMutableBufferPointer { b3ClipSegmentToTriangleFace($0.baseAddress!, triangleA, plane) }

            if havePoints == true {
                let distance1 = b3PlaneSeparation(plane, segment[0].position)
                let distance2 = b3PlaneSeparation(plane, segment[1].position)

                let normal = plane.normal
                let point1 = b3MulSub(segment[0].position, 0.5 * (radius + distance1), normal)
                let point2 = b3MulSub(segment[1].position, 0.5 * (radius + distance2), normal)

                // Normal points from triangle to capsule
                manifold.normal = normal
                manifold.feature = b3_featureTriangleFace
                manifold.pointCount = 2

                var mp = manifold.points! + 0
                mp.pointee.point = point1
                mp.pointee.separation = distance1 - radius
                mp.pointee.pair = segment[0].pair

                mp = manifold.points! + 1
                mp.pointee.point = point2
                mp.pointee.separation = distance2 - radius
                mp.pointee.pair = segment[1].pair

                return
            }
        }

        // Create contact from closest points.
        let point = b3Lerp(distanceOutput.pointA, b3MulSub(distanceOutput.pointB, radius, delta), 0.5)

        // Normal points from triangle to capsule.
        manifold.normal = delta
        manifold.pointCount = 1
        manifold.feature = b3GetTriangleFeature(cache)

        let mp = manifold.points! + 0
        mp.pointee.point = point
        mp.pointee.separation = distanceOutput.distance - radius
        mp.pointee.pair = b3FeaturePair_single

        return
    }

    // Deep penetration

    let faceQuery = b3QueryTriangleFaceAndCapsule(plane, capsuleB)
    if faceQuery.separation > radius {
        // Shapes are separated. Should be impossible for a reasonable capsule radius.
        return
    }

    let edgeQuery = b3QueryTriangleAndCapsuleEdges(triangleA, plane, capsuleB)
    if edgeQuery.separation > radius {
        // Shapes are separated. Should be impossible for a reasonable capsule radius.
        return
    }

    // Create face contact
    var faceSeparation = faceQuery.separation - radius
    b3BuildTriangleAndCapsuleFaceContact(&manifold, triangleA, plane, capsuleB)
    B3_VALIDATE(manifold.pointCount == 0 || manifold.pointCount == 2)
    if manifold.pointCount == 2 {
        // This becomes the clipped separation.
        faceSeparation = b3MinFloat(manifold.points![0].separation, manifold.points![1].separation)
    }

    if edgeQuery.indexA == B3_NULL_INDEX {
        // No valid edge contact.
        return
    }

    // Face contact can be empty if it does not realize the axis of minimum penetration.
    // Create edge contact if face contact fails or edge contact is significantly better!
    let linearSlop = B3_LINEAR_SLOP
    let edgeSeparation = edgeQuery.separation - radius
    if manifold.pointCount == 0 || edgeSeparation > faceSeparation + linearSlop {
        // Edge contact
        b3BuildTriangleAndCapsuleEdgeContact(&manifold, triangleA, plane, capsuleB, edgeQuery)
    }
}

@inline(__always)
func b3GetTriangleSupport(_ points: UnsafePointer<b3Vec3>, _ direction: b3Vec3) -> Int32 {
    var index: Int32 = 0
    var distance = b3Dot(points[0], direction)

    var d = b3Dot(points[1], direction)
    if d > distance {
        distance = d
        index = 1
    }

    d = b3Dot(points[2], direction)
    if d > distance {
        return 2
    }

    return index
}

func b3QueryTriangleFace(_ triangle: b3TriangleData, _ hull: UnsafePointer<b3HullData>) -> b3SeparatingAxis {
    let hullPoints = b3GetHullPoints(hull)!
    let plane = triangle.plane
    let normal = b3Neg(plane.normal)
    let vertexIndex = b3FindHullSupportVertex(hull, normal)
    let support = hullPoints[Int(vertexIndex)]
    let separation = b3PlaneSeparation(plane, support)

    return b3SeparatingAxis(normal: plane.normal, separation: separation, indexA: 0, indexB: vertexIndex, type: b3_faceAxisA)
}

func b3QueryHullFace(_ triangle: b3TriangleData, _ hull: UnsafePointer<b3HullData>) -> b3SeparatingAxis {
    let hullPlanes = b3GetHullPlanes(hull)!
    let faceCount = hull.pointee.faceCount

    var trianglePoints = FixedArray3(repeating: triangle.v1)
    trianglePoints[1] = triangle.v2
    trianglePoints[2] = triangle.v3

    var maxNormal = b3Vec3_zero
    var maxFaceSeparation = -Float.infinity
    var maxFaceIndex = B3_NULL_INDEX
    var maxVertexIndex = B3_NULL_INDEX

    trianglePoints.withUnsafeBufferPointer { points in
        for faceIndex in 0 ..< faceCount {
            let plane = hullPlanes[Int(faceIndex)]

            let vertexIndex = b3GetTriangleSupport(points.baseAddress!, b3Neg(plane.normal))
            let support = points[Int(vertexIndex)]
            let separation = b3PlaneSeparation(plane, support)
            if separation > maxFaceSeparation {
                maxNormal = plane.normal
                maxFaceSeparation = separation
                maxFaceIndex = faceIndex
                maxVertexIndex = vertexIndex
            }
        }
    }

    // Normal points from triangle to hull
    return b3SeparatingAxis(normal: b3Neg(maxNormal), separation: maxFaceSeparation, indexA: maxVertexIndex, indexB: maxFaceIndex, type: b3_faceAxisB)
}

// A: hull, B: triangle
func b3QueryTriangleAndHullEdges(_ triangle: b3TriangleData, _ hull: UnsafePointer<b3HullData>) -> b3SeparatingAxis {
    var result = b3SeparatingAxis(normal: b3Vec3_zero, separation: -Float.infinity, indexA: B3_NULL_INDEX, indexB: B3_NULL_INDEX, type: b3_edgePairAxis)

    var trianglePoints = FixedArray3(repeating: triangle.v1)
    trianglePoints[1] = triangle.v2
    trianglePoints[2] = triangle.v3
    var triangleEdges = FixedArray3(repeating: triangle.e1)
    triangleEdges[1] = triangle.e2
    triangleEdges[2] = triangle.e3
    let triNormal = triangle.plane.normal

    let hullEdges = b3GetHullEdges(hull)!
    let hullPoints = b3GetHullPoints(hull)!
    let hullPlanes = b3GetHullPlanes(hull)!
    let edgeCount = hull.pointee.edgeCount
    let squaredTolerance: Float = 0.005 * 0.005

    var i: Int32 = 0
    while i < edgeCount {
        defer { i += 2 }
        let edge = hullEdges[Int(i)]
        let twin = hullEdges[Int(i) + 1]
        B3_ASSERT(Int32(edge.twin) == i + 1 && Int32(twin.twin) == i)

        let hullPoint = hullPoints[Int(edge.origin)]
        let hullEdge = b3Sub(hullPoints[Int(twin.origin)], hullPoint)

        let hullNormal1 = hullPlanes[Int(edge.face)].normal
        let hullNormal2 = hullPlanes[Int(twin.face)].normal

        for j in 0 ..< Int32(3) {
            let triEdge = triangleEdges[Int(j)]

            let cab = b3Dot(hullNormal1, triEdge)
            let dab = b3Dot(hullNormal2, triEdge)
            let bcd = b3Dot(triNormal, hullEdge)
            if cab * dab >= 0 || cab * bcd <= 0 {
                continue
            }

            // Avoid nearly parallel edges that may lead to invalid separation values at the noise floor.
            if b3MaxFloat(cab * cab, dab * dab) < squaredTolerance * b3LengthSquared(triEdge) {
                continue
            }

            // Similar to hull vs hull (b3QueryEdgeDirections)
            // dot(hullNormal1 + t * (hullNormal2 - hullNormal1), triEdge) = 0
            // Normal points out of hull by construction.
            let t = cab / (cab - dab)
            var axis = b3Lerp(hullNormal1, hullNormal2, t)
            B3_VALIDATE(b3LengthSquared(axis) > 1000 * FLT_MIN)
            axis = b3Normalize(axis)
            let separation = b3Dot(axis, b3Sub(trianglePoints[Int(j)], hullPoint))

            if separation > result.separation {
                // Note: We don't exit early if we find a separating axis here since we want to
                // find the best one for caching.
                // Flip normal to point from triangle to hull.
                result.normal = b3Neg(axis)
                result.separation = separation
                result.indexA = j
                result.indexB = i
            }
        }
    }

    return result
}

func b3CollideHullFace(
    _ manifold: inout b3LocalManifold, _ pointCapacity: Int32, _ triangle: b3TriangleData, _ hull: UnsafePointer<b3HullData>,
    _ query: b3SeparatingAxis, _ cache: inout b3SATCache, _ enableSpeculative: Bool
) -> Float {
    B3_VALIDATE(query.type == b3_faceAxisB)
    B3_VALIDATE(0 <= query.indexA && query.indexA < 3)
    B3_VALIDATE(0 <= query.indexB && query.indexB < hull.pointee.faceCount)

    manifold.pointCount = 0

    let hullFaces = b3GetHullFaces(hull)!
    let hullEdges = b3GetHullEdges(hull)!
    let hullPlanes = b3GetHullPlanes(hull)!
    let hullPoints = b3GetHullPoints(hull)!

    // Reference hull face
    let refPlane = hullPlanes[Int(query.indexB)]

    // Build clip polygon from triangle face (the incident face)
    return withUnsafeTemporaryAllocation(of: b3ClipVertex.self, capacity: 2 * Int(B3_MAX_CLIP_POINTS)) { buffers -> Float in
        let buffer1 = buffers.baseAddress!
        let buffer2 = buffer1 + Int(B3_MAX_CLIP_POINTS)

        let v1 = triangle.v1
        let v2 = triangle.v2
        let v3 = triangle.v3
        buffer1[0] = b3ClipVertex(position: v1, separation: b3PlaneSeparation(refPlane, v1), pair: b3MakeFeaturePair(b3_featureShapeB, 2, b3_featureShapeB, 0))
        buffer1[1] = b3ClipVertex(position: v2, separation: b3PlaneSeparation(refPlane, v2), pair: b3MakeFeaturePair(b3_featureShapeB, 0, b3_featureShapeB, 1))
        buffer1[2] = b3ClipVertex(position: v3, separation: b3PlaneSeparation(refPlane, v3), pair: b3MakeFeaturePair(b3_featureShapeB, 1, b3_featureShapeB, 2))
        var pointCount: Int32 = 3

        // Clip triangle face against side planes of reference face
        var input = buffer1
        var output = buffer2

        let face = hullFaces[Int(query.indexB)]
        var edgeIndex = Int32(face.edge)

        repeat {
            let edge = hullEdges[Int(edgeIndex)]
            let nextEdgeIndex = Int32(edge.next)
            let next = hullEdges[Int(nextEdgeIndex)]
            let vertex1 = hullPoints[Int(edge.origin)]
            let vertex2 = hullPoints[Int(next.origin)]
            let tangent = b3Normalize(b3Sub(vertex2, vertex1))
            let binormal = b3Cross(tangent, refPlane.normal)

            let clipPlane = b3MakePlaneFromNormalAndPoint(binormal, vertex1)

            pointCount = b3ClipPolygon(output, input, pointCount, clipPlane, edgeIndex, refPlane)
            B3_ASSERT(pointCount <= B3_MAX_CLIP_POINTS)

            if pointCount < 3 {
                // Using a stale cache
                cache = b3SATCache()
                return query.separation
            }

            // Swap buffers, output becomes input for the next clipping plane
            B3_SWAP(&output, &input)
            edgeIndex = nextEdgeIndex
        } while edgeIndex != Int32(face.edge)

        pointCount = b3MinInt(pointCount, pointCapacity)
        var minSeparation = FLT_MAX
        var finalPointCount: Int32 = 0

        for i in 0 ..< Int(max(pointCount, 0)) {
            let clipPoint = input[i]
            minSeparation = b3MinFloat(minSeparation, clipPoint.separation)

            if enableSpeculative == false && clipPoint.separation > B3_MESH_REST_OFFSET {
                continue
            }

            // Move point onto hull face improved culling
            let point = b3MulSub(clipPoint.position, clipPoint.separation, refPlane.normal)

            let pt = manifold.points! + Int(finalPointCount)
            pt.pointee.point = point
            pt.pointee.separation = clipPoint.separation
            pt.pointee.pair = b3FlipPair(clipPoint.pair)

            finalPointCount += 1
        }

        let speculativeDistance = enableSpeculative ? B3_SPECULATIVE_DISTANCE : B3_MESH_REST_OFFSET
        if minSeparation > speculativeDistance {
            // This can occur with a stale SAT cache
            manifold.pointCount = 0
            cache = b3SATCache()
            return minSeparation
        }

        manifold.pointCount = finalPointCount
        manifold.normal = b3Neg(refPlane.normal)
        manifold.feature = b3_featureHullFace

        // Save cache
        cache.separation = minSeparation
        cache.type = UInt8(truncatingIfNeeded: b3_faceAxisB.rawValue)
        cache.indexA = UInt8(truncatingIfNeeded: query.indexA)
        cache.indexB = UInt8(truncatingIfNeeded: query.indexB)
        return minSeparation
    }
}

func b3CollideTriangleFace(
    _ manifold: inout b3LocalManifold, _ pointCapacity: Int32, _ triangle: b3TriangleData, _ hull: UnsafePointer<b3HullData>,
    _ query: b3SeparatingAxis, _ cache: inout b3SATCache, _ enableSpeculative: Bool
) -> Float {
    B3_VALIDATE(query.type == b3_faceAxisA)
    B3_VALIDATE(query.indexA == 0)
    B3_VALIDATE(0 <= query.indexB && query.indexB < hull.pointee.vertexCount)
    B3_VALIDATE(manifold.pointCount == 0)

    let hullFaces = b3GetHullFaces(hull)!
    let hullEdges = b3GetHullEdges(hull)!
    let hullPoints = b3GetHullPoints(hull)!

    // Find incident face
    let refPlane = triangle.plane

    let incFace = b3FindIncidentFace(hull, refPlane.normal, query.indexB)

    // Build clip polygon from incident face
    let bufferCount = 2 * Int(B3_MAX_CLIP_POINTS)
    return withUnsafeTemporaryAllocation(of: b3ClipVertex.self, capacity: 2 * bufferCount) { buffers -> Float in
        let buffer1 = buffers.baseAddress!
        let buffer2 = buffer1 + bufferCount

        var pointCount: Int32 = 0
        let face = hullFaces[Int(incFace)]
        var hullEdgeIndex = Int32(face.edge)

        repeat {
            let edge = hullEdges[Int(hullEdgeIndex)]

            let nextEdgeIndex = Int32(edge.next)
            let next = hullEdges[Int(nextEdgeIndex)]

            let hullPoint = hullPoints[Int(next.origin)]
            buffer1[Int(pointCount)] = b3ClipVertex(
                position: hullPoint, separation: b3PlaneSeparation(refPlane, hullPoint),
                pair: b3MakeFeaturePair(b3_featureShapeB, hullEdgeIndex, b3_featureShapeB, nextEdgeIndex)
            )

            pointCount += 1
            hullEdgeIndex = nextEdgeIndex
        } while hullEdgeIndex != Int32(face.edge) && pointCount < 2 * B3_MAX_CLIP_POINTS

        B3_ASSERT(pointCount >= 3)

        // Clip incident face against side planes of reference face (triangle)
        var input = buffer1
        var output = buffer2

        var trianglePoints = FixedArray3(repeating: triangle.v1)
        trianglePoints[1] = triangle.v2
        trianglePoints[2] = triangle.v3
        var triangleEdges = FixedArray3(repeating: triangle.e1)
        triangleEdges[1] = triangle.e2
        triangleEdges[2] = triangle.e3

        var i: Int32 = 0
        while i < 3 && pointCount > 0 {
            defer { i += 1 }
            var sideNormal = b3Cross(triangleEdges[Int(i)], refPlane.normal)
            sideNormal = b3Normalize(sideNormal)

            let clipPlane = b3MakePlaneFromNormalAndPoint(sideNormal, trianglePoints[Int(i)])

            pointCount = b3ClipPolygon(output, input, pointCount, clipPlane, i, refPlane)
            B3_ASSERT(pointCount <= 2 * B3_MAX_CLIP_POINTS)

            B3_SWAP(&output, &input)
        }

        if pointCount == 0 {
            // Triangle face clipped away. Invalidate cache.
            cache = b3SATCache()
            return FLT_MAX
        }

        pointCount = b3MinInt(pointCount, pointCapacity)

        var minSeparation = FLT_MAX

        var finalPointCount: Int32 = 0
        for i in 0 ..< Int(max(pointCount, 0)) {
            let clipPoint = input[i]
            minSeparation = b3MinFloat(minSeparation, clipPoint.separation)

            if enableSpeculative == false && clipPoint.separation > B3_MESH_REST_OFFSET {
                continue
            }

            // Move point onto triangle surface for improved culling
            // b3Vec3 point = b3MulSub( clipPoint->position, clipPoint->separation, refPlane.normal );
            let point = clipPoint.position

            let pt = manifold.points! + Int(finalPointCount)
            pt.pointee.point = point
            pt.pointee.separation = clipPoint.separation
            pt.pointee.pair = clipPoint.pair

            finalPointCount += 1
        }

        let speculativeDistance = enableSpeculative ? B3_SPECULATIVE_DISTANCE : B3_MESH_REST_OFFSET
        if minSeparation >= speculativeDistance {
            // This can happens if the objects move a part while re-using a cached axis
            cache = b3SATCache()
            return minSeparation
        }

        manifold.pointCount = finalPointCount
        manifold.normal = refPlane.normal
        manifold.feature = b3_featureTriangleFace

        // Save cache
        cache.separation = minSeparation
        cache.type = UInt8(truncatingIfNeeded: b3_faceAxisA.rawValue)
        cache.indexA = UInt8(truncatingIfNeeded: query.indexA)
        cache.indexB = UInt8(truncatingIfNeeded: query.indexB)
        return minSeparation
    }
}

func b3CollideTriangleAndHullEdges(
    _ manifold: inout b3LocalManifold, _ capacity: Int32, _ trianglePoint: b3Vec3, _ triangleEdge: b3Vec3,
    _ hull: UnsafePointer<b3HullData>, _ query: b3SeparatingAxis, _ cache: inout b3SATCache
) {
    B3_VALIDATE(query.type == b3_edgePairAxis)
    B3_VALIDATE(0 <= query.indexA && query.indexA < 3)
    B3_VALIDATE(0 <= query.indexB && query.indexB < hull.pointee.edgeCount)
    B3_VALIDATE(query.separation <= 2 * B3_SPECULATIVE_DISTANCE)

    let pA = trianglePoint
    let eA = triangleEdge

    let edgesB = b3GetHullEdges(hull)!
    let pointsB = b3GetHullPoints(hull)!
    let edgeB = edgesB[Int(query.indexB)]
    let twinB = edgesB[Int(edgeB.twin)]
    let pB = pointsB[Int(edgeB.origin)]
    let qB = pointsB[Int(twinB.origin)]
    let eB = b3Sub(qB, pB)

    // Get the closest points between the infinite edge lines
    let result = b3LineDistance(pA, eA, pB, eB)

    // Is one of the closest points outside of the associated edge segment?
    if capacity == 0 || result.fraction1 < 0 || 1 < result.fraction1 || result.fraction2 < 0 || 1 < result.fraction2 {
        // Invalid edge pair, no points generated
        B3_ASSERT(manifold.pointCount == 0)
        cache = b3SATCache()
        return
    }

    let separation = b3Dot(query.normal, b3Sub(pB, pA))
    let point = b3MulSV(0.5, b3Add(result.point1, result.point2))

    let pt = manifold.points! + 0
    pt.pointee.point = point
    pt.pointee.separation = separation
    pt.pointee.pair = b3MakeFeaturePair(b3_featureShapeA, query.indexA, b3_featureShapeB, query.indexB)

    // Save cache
    cache.separation = separation
    cache.type = UInt8(truncatingIfNeeded: b3_edgePairAxis.rawValue)
    cache.indexA = UInt8(truncatingIfNeeded: query.indexA)
    cache.indexB = UInt8(truncatingIfNeeded: query.indexB)

    manifold.normal = query.normal
    manifold.pointCount = 1

    manifold.feature = b3EdgeFeature(query.indexA)
}

@inline(__always)
private func b3MakeTriangleData(_ v1: b3Vec3, _ v2: b3Vec3, _ v3: b3Vec3) -> b3TriangleData {
    b3TriangleData(v1: v1, v2: v2, v3: v3, e1: b3Sub(v2, v1), e2: b3Sub(v3, v2), e3: b3Sub(v1, v3), plane: b3MakePlaneFromPoints(v1, v2, v3))
}

// Triangle face contact wrapper.
func b3BuildTriangleAndHullFaceContact(
    _ manifold: inout b3LocalManifold, _ capacity: Int32, _ triangle: UnsafePointer<b3Vec3>, _ hull: UnsafePointer<b3HullData>,
    _ cache: inout b3SATCache, _ enableSpeculative: Bool
) {
    manifold.pointCount = 0

    let triangleData = b3MakeTriangleData(triangle[0], triangle[1], triangle[2])

    let query = b3QueryTriangleFace(triangleData, hull)
    var faceCache = b3SATCache()
    _ = b3CollideTriangleFace(&manifold, capacity, triangleData, hull, query, &faceCache, enableSpeculative)

    if manifold.pointCount > 0 {
        cache = faceCache
    }
}

// Triangle is in the local space of the hull for efficiency.
public func b3CollideTriangleAndHull(
    _ manifold: inout b3LocalManifold, _ capacity: Int32, _ v1: b3Vec3, _ v2: b3Vec3, _ v3: b3Vec3,
    _ hullB: UnsafePointer<b3HullData>, _ cache: inout b3SATCache, _ enableSpeculative: Bool
) {
    manifold.pointCount = 0
    manifold.feature = b3_featureNone

    if capacity < 4 {
        return
    }

    let trianglePlane = b3MakePlaneFromPoints(v1, v2, v3)
    let linearSlop = B3_LINEAR_SLOP

    let offset = b3PlaneSeparation(trianglePlane, hullB.pointee.center)
    if UInt32(cache.type) == b3_backsideAxis.rawValue {
        // Use hysteresis to avoid jitter on wavy meshes
        if b3AbsFloat(cache.separation - offset) < linearSlop {
            return
        }

        cache.type = UInt8(truncatingIfNeeded: b3_invalidAxis.rawValue)
    }

    if offset < -linearSlop {
        // Cull back side collision. Cache offset to add hysteresis.
        cache.type = UInt8(truncatingIfNeeded: b3_backsideAxis.rawValue)
        cache.separation = offset
        return
    }

    var trianglePoints = FixedArray3(repeating: v1)
    trianglePoints[1] = v2
    trianglePoints[2] = v3
    var triangleEdges = FixedArray3(repeating: b3Sub(v2, v1))
    triangleEdges[1] = b3Sub(v3, v2)
    triangleEdges[2] = b3Sub(v1, v3)

    let triangle = b3TriangleData(
        v1: v1, v2: v2, v3: v3, e1: triangleEdges[0], e2: triangleEdges[1], e3: triangleEdges[2], plane: trianglePlane
    )

    let edges = b3GetHullEdges(hullB)!
    let hullPlanes = b3GetHullPlanes(hullB)!
    let hullPoints = b3GetHullPoints(hullB)!

    let speculativeDistance = enableSpeculative ? B3_SPECULATIVE_DISTANCE : B3_MESH_REST_OFFSET
    cache.hit = 1

    // Attempt to use the cache to speed up collision
    switch b3SeparatingFeature(rawValue: UInt32(cache.type)) {
    case b3_faceAxisA:
        B3_ASSERT(cache.indexA == 0)

        let vertexIndex = b3FindHullSupportVertex(hullB, b3Neg(trianglePlane.normal))
        let support = hullPoints[Int(vertexIndex)]
        let separation = b3PlaneSeparation(trianglePlane, support)
        if separation > speculativeDistance {
            // Cache hit, shapes are separated
            return
        }

        var faceQuery = b3SeparatingAxis()
        faceQuery.normal = trianglePlane.normal
        faceQuery.separation = separation
        faceQuery.indexA = Int32(cache.indexA)
        faceQuery.indexB = vertexIndex
        faceQuery.type = b3_faceAxisA

        // Read cache but don't modify it
        var localCache = cache
        let clippedSeparation = b3CollideTriangleFace(&manifold, capacity, triangle, hullB, faceQuery, &localCache, enableSpeculative)

        if manifold.pointCount > 0 && b3AbsFloat(cache.separation - clippedSeparation) < linearSlop {
            // Cache hit, contact points generated
            return
        }

        // Invalidate cache and fall through
        manifold.pointCount = 0
        cache = b3SATCache()

    case b3_faceAxisB:
        B3_ASSERT(Int32(cache.indexB) < hullB.pointee.faceCount)

        let plane = hullPlanes[Int(cache.indexB)]

        // Get triangle support point
        var vertexIndex: Int32 = 0
        var distance = -b3Dot(v1, plane.normal)
        for i in 1 ..< 3 {
            let d = -b3Dot(trianglePoints[i], plane.normal)
            if d > distance {
                distance = d
                vertexIndex = Int32(i)
            }
        }

        let support = trianglePoints[Int(vertexIndex)]

        // Separation of triangle support point with hull plane
        let separation = b3PlaneSeparation(plane, support)
        if separation > speculativeDistance {
            // Cache hit, shapes are separated
            return
        }

        // Note: it is possible for a hull face to lean into an edge direction while mainting
        // a valid cache. But this has never been observed.

        // Deep overlap may lead to an invalid cache
        // todo confirm
        let isDeep = separation < -2 * linearSlop

        // Don't persist deep cache or allow separation to change too much
        if isDeep == false {
            //  Try to rebuild contact from last features
            var faceQuery = b3SeparatingAxis()
            faceQuery.normal = b3Neg(plane.normal)
            faceQuery.separation = separation
            faceQuery.indexA = vertexIndex
            faceQuery.indexB = Int32(cache.indexB)
            faceQuery.type = b3_faceAxisB

            // Read cache but don't modify it
            var localCache = cache
            let clippedSeparation = b3CollideHullFace(&manifold, capacity, triangle, hullB, faceQuery, &localCache, enableSpeculative)

            // Cache reuse is only successful if it creates contact points and the clipped separation didn't change much.
            if manifold.pointCount > 0 && b3AbsFloat(cache.separation - clippedSeparation) < linearSlop {
                // Cache hit, contact points generated
                return
            }
        }

        // Invalidate cache and fall through
        manifold.pointCount = 0
        cache = b3SATCache()

    case b3_edgePairAxis:
        B3_ASSERT(cache.indexA < 3)
        let indexA = Int32(cache.indexA)

        let triPoint = trianglePoints[Int(indexA)]
        let triEdge = triangleEdges[Int(indexA)]

        B3_ASSERT(Int32(cache.indexB) < hullB.pointee.edgeCount - 1)
        let indexB = Int32(cache.indexB)

        let edge2 = edges[Int(indexB)]
        let twin2 = edges[Int(indexB) + 1]
        B3_ASSERT(Int32(edge2.twin) == indexB + 1 && Int32(twin2.twin) == indexB)

        let hullPoint = hullPoints[Int(edge2.origin)]
        let hullEdge = b3Sub(hullPoints[Int(twin2.origin)], hullPoint)
        let hullNormal1 = hullPlanes[Int(edge2.face)].normal
        let hullNormal2 = hullPlanes[Int(twin2.face)].normal

        // Confirm the edge pair is still a Minkowski face.
        // See "Collision Detection of Convex Polyhedra Based on Duality Transformation"
        // Simplified for triangle versus hull.
        let cab = b3Dot(hullNormal1, triEdge)
        let dab = b3Dot(hullNormal2, triEdge)
        let bcd = b3Dot(trianglePlane.normal, hullEdge)

        if cab * dab < 0 && cab * bcd > 0 {
            let squaredTolerance: Float = 0.005 * 0.005

            // Avoid nearly parallel edges that may lead to invalid separation values at the noise floor.
            if b3MaxFloat(cab * cab, dab * dab) >= squaredTolerance * b3LengthSquared(triEdge) {
                // Similar to hull vs hull (b3QueryEdgeDirections)
                // dot(hullNormal1 + t * (hullNormal2 - hullNormal1), triEdge) = 0
                // Normal points out of hull by construction.
                let t = cab / (cab - dab)
                var axis = b3Lerp(hullNormal1, hullNormal2, t)
                B3_VALIDATE(b3LengthSquared(axis) > 1000 * FLT_MIN)
                axis = b3Normalize(axis)
                let separation = b3Dot(axis, b3Sub(triPoint, hullPoint))
                if separation > speculativeDistance {
                    // Cache hit, shapes are separated
                    return
                }

                if b3AbsFloat(cache.separation - separation) < linearSlop {
                    // Try to rebuild contact from last features
                    // Flip normal to point from triangle to hull
                    var edgeQuery = b3SeparatingAxis()
                    edgeQuery.normal = b3Neg(axis)
                    edgeQuery.indexA = indexA
                    edgeQuery.indexB = indexB
                    edgeQuery.separation = separation
                    edgeQuery.type = b3_edgePairAxis

                    // Read cache but don't modify it
                    var localCache = cache
                    b3CollideTriangleAndHullEdges(&manifold, capacity, triPoint, triEdge, hullB, edgeQuery, &localCache)

                    if manifold.pointCount > 0 {
                        // Cache hit, contact point generated
                        return
                    }
                }
            }
        }

        // Invalidate cache and fall through
        cache = b3SATCache()

    // This case is for testing
    case b3_manualFaceAxisA:
        let query = b3QueryTriangleFace(triangle, hullB)
        _ = b3CollideTriangleFace(&manifold, capacity, triangle, hullB, query, &cache, enableSpeculative)
        return

    // This case is for testing
    case b3_manualFaceAxisB:
        let query = b3QueryHullFace(triangle, hullB)
        _ = b3CollideHullFace(&manifold, capacity, triangle, hullB, query, &cache, enableSpeculative)
        return

    // This case is for testing
    case b3_manualEdgePairAxis:
        let query = b3QueryTriangleAndHullEdges(triangle, hullB)
        if query.indexA != B3_NULL_INDEX {
            let trianglePoint = trianglePoints[Int(query.indexA)]
            let triangleEdge = triangleEdges[Int(query.indexA)]
            b3CollideTriangleAndHullEdges(&manifold, capacity, trianglePoint, triangleEdge, hullB, query, &cache)
        }
        return

    default:
        B3_ASSERT(UInt32(cache.type) == b3_invalidAxis.rawValue)
    }

    // Cache miss
    cache.hit = 0

    // Find axis of minimum penetration
    let faceQueryA = b3QueryTriangleFace(triangle, hullB)
    if faceQueryA.separation > speculativeDistance {
        // Separating axis found
        cache.separation = faceQueryA.separation
        cache.type = UInt8(truncatingIfNeeded: b3_faceAxisA.rawValue)
        cache.indexA = UInt8(truncatingIfNeeded: faceQueryA.indexA)
        cache.indexB = UInt8(truncatingIfNeeded: faceQueryA.indexB)
        return
    }

    let faceQueryB = b3QueryHullFace(triangle, hullB)
    if faceQueryB.separation > speculativeDistance {
        // Separating axis found
        cache.separation = faceQueryB.separation
        cache.type = UInt8(truncatingIfNeeded: b3_faceAxisB.rawValue)
        cache.indexA = UInt8(truncatingIfNeeded: faceQueryB.indexA)
        cache.indexB = UInt8(truncatingIfNeeded: faceQueryB.indexB)
        return
    }

    let edgeQuery = b3QueryTriangleAndHullEdges(triangle, hullB)
    if edgeQuery.separation > speculativeDistance {
        // Separating axis found
        cache.separation = edgeQuery.separation
        cache.type = UInt8(truncatingIfNeeded: b3_edgePairAxis.rawValue)
        cache.indexA = UInt8(truncatingIfNeeded: edgeQuery.indexA)
        cache.indexB = UInt8(truncatingIfNeeded: edgeQuery.indexB)
        return
    }

    let clipSeparation: Float

    // Don't admit a hull face significantly opposed to the triangle face.
    // Need a tolerance to avoid ghost collisions.
    let pushingDown = b3Dot(faceQueryB.normal, trianglePlane.normal) < -0.25
    if faceQueryB.separation >= faceQueryA.separation && pushingDown == false {
        clipSeparation = b3CollideHullFace(&manifold, capacity, triangle, hullB, faceQueryB, &cache, enableSpeculative)
    } else {
        clipSeparation = b3CollideTriangleFace(&manifold, capacity, triangle, hullB, faceQueryA, &cache, enableSpeculative)
    }

    // Does an edge axis exist?
    if edgeQuery.indexA != B3_NULL_INDEX {
        // When axes are aligned the edge separation can be garbage.
        // If a face axis has positive separation there may be no points.
        let maxFaceSeparation = b3MaxFloat(faceQueryA.separation, faceQueryB.separation)

        // The edge axis can win if the hull face axis is significantly aligned with the edge axis.
        var crossesEdge = false
        if manifold.pointCount >= 1 && manifold.feature == b3_featureHullFace && edgeQuery.separation > clipSeparation {
            let edgeAxis = b3Normalize(triangleEdges[Int(edgeQuery.indexA)])

            // Is the angle less than ~84 degrees?
            crossesEdge = b3AbsFloat(b3Dot(faceQueryB.normal, edgeAxis)) > B3_CROSSING_TOLERANCE
        }

        if (manifold.pointCount == 0 && edgeQuery.separation > maxFaceSeparation)
            || (manifold.pointCount == 1 && edgeQuery.separation > clipSeparation + linearSlop) || crossesEdge
        {
            B3_ASSERT(0 <= edgeQuery.indexA && edgeQuery.indexA < 3)
            let trianglePoint = trianglePoints[Int(edgeQuery.indexA)]
            let triangleEdge = triangleEdges[Int(edgeQuery.indexA)]
            manifold.pointCount = 0
            b3CollideTriangleAndHullEdges(&manifold, capacity, trianglePoint, triangleEdge, hullB, edgeQuery, &cache)

            if crossesEdge && manifold.pointCount == 0 {
                _ = b3CollideHullFace(&manifold, capacity, triangle, hullB, faceQueryB, &cache, enableSpeculative)
            }
        }
    }

    // Using the speculative distance means that sometimes there are no valid contact points from SAT.
    // In this fall back to GJK. This is important to prevent tunneling in rare cases.
    if manifold.pointCount == 0 {
        var simplexCache = b3SimplexCache()
        let output = trianglePoints.withUnsafeBufferPointer { triangleB in
            var input = b3DistanceInput()
            input.proxyA = b3ShapeProxy(points: triangleB.baseAddress, count: 3, radius: 0)
            input.proxyB = b3ShapeProxy(points: hullPoints, count: hullB.pointee.vertexCount, radius: 0)
            input.transform = b3Transform_identity
            input.useRadii = false

            return b3ShapeDistance(input, &simplexCache, nil, 0)
        }

        if 0 < output.distance && output.distance <= speculativeDistance {
            B3_ASSERT(0 < simplexCache.count && simplexCache.count <= 3)

            manifold.pointCount = 1
            manifold.feature = b3GetTriangleFeature(simplexCache)
            manifold.normal = output.normal
            manifold.points![0].point = output.pointB
            manifold.points![0].separation = output.distance

            // This feature pair not accurate but maybe it doesn't matter
            manifold.points![0].pair = b3FeaturePair_single
        }

        // No way to cache this scenario
        cache = b3SATCache()
    }
}
