//
//  ConvexManifold.swift
//  Physics3D
//
//  Box3D's convex_manifold.c: contact manifolds between spheres, capsules
//  and hulls, the hull versus hull separating axis test with its SAT cache,
//  and the face and edge contact builders. SPDX-FileCopyrightText: 2026 Erin Catto
//  SPDX-License-Identifier: MIT
//  Dirk Gregorius contributed portions of this code.
//
//  The wide separating axis query, convex_manifold_wide.inl, is in
//  ConvexManifoldWide.swift. Box3D builds it 4 wide (wide4.c) and, on x86-64
//  with AVX2, 8 wide (wide8.c); the port is 4 wide only, as Box3D is on
//  arm64, so every SIMD width runs `b3ComputeSeparatingAxisW4`.
//
//  b3ReduceManifoldPoints is ported for `B3_MAX_MANIFOLD_POINTS == 4`, the
//  only value Physics3D has; the other branch (a 2D hull of the points) isn't.
//
//  The two other functions manifold.h declares, b3BuildTriangleAndCapsuleFaceContact
//  and b3BuildTriangleAndHullFaceContact, are defined in triangle_manifold.c.
//

// MARK: Clipping

/// Clips a segment against a plane, keeping what is behind it. Returns the
/// number of points kept.
func b3ClipSegment(_ segment: inout FixedArray2<b3ClipVertex>, _ plane: b3Plane) -> Int32 {
    var vertexCount = 0
    let vertex1 = segment[0]
    let vertex2 = segment[1]

    let distance1 = b3PlaneSeparation(plane, vertex1.position)
    let distance2 = b3PlaneSeparation(plane, vertex2.position)

    // If the points are behind the plane
    if distance1 <= 0.0 {
        segment[vertexCount] = vertex1
        vertexCount += 1
    }
    if distance2 <= 0.0 {
        segment[vertexCount] = vertex2
        vertexCount += 1
    }

    // If the points are on different sides of the plane
    if distance1 * distance2 < 0.0 {
        // Find intersection point of edge and plane
        let t = distance1 / (distance1 - distance2)
        segment[vertexCount].position = b3Add(b3MulSV(1.0 - t, vertex1.position), b3MulSV(t, vertex2.position))
        segment[vertexCount].pair = distance1 > 0.0 ? vertex1.pair : vertex2.pair
        vertexCount += 1
    }

    return Int32(vertexCount)
}

/// Clips a segment against the side planes of a hull face. Returns 2, or 0
/// if the segment is clipped short of 2 points.
func b3ClipSegmentToHullFace(_ segment: inout FixedArray2<b3ClipVertex>, _ hull: UnsafePointer<b3HullData>, _ refFace: Int32) -> Int32 {
    let faces = b3GetHullFaces(hull)!
    let planes = b3GetHullPlanes(hull)!
    let edges = b3GetHullEdges(hull)!
    let points = b3GetHullPoints(hull)!

    let refPlane = planes[Int(refFace)]

    let face = faces[Int(refFace)]

    var edgeIndex = Int32(face.edge)

    repeat {
        let edge = edges[Int(edgeIndex)]
        let nextEdgeIndex = Int32(edge.next)
        let next = edges[Int(nextEdgeIndex)]

        let vertex1 = points[Int(edge.origin)]
        let vertex2 = points[Int(next.origin)]
        let tangent = b3Normalize(b3Sub(vertex2, vertex1))
        let binormal = b3Cross(tangent, refPlane.normal)

        let pointCount = b3ClipSegment(&segment, b3MakePlaneFromNormalAndPoint(binormal, vertex1))
        if pointCount < 2 {
            return 0
        }

        edgeIndex = nextEdgeIndex
    } while edgeIndex != Int32(face.edge)

    return 2
}

// MARK: Hull and capsule queries

func b3QueryFaceDirectionHullAndCapsule(_ hull: UnsafePointer<b3HullData>, _ capsule: b3Capsule, _ capsuleTransform: b3Transform) -> b3SeparatingAxis {
    var maxFaceIndex: Int32 = -1
    var maxVertexIndex: Int32 = -1
    var maxFaceSeparation = -FLT_MAX
    let planes = b3GetHullPlanes(hull)!

    var capsulePoints = FixedArray2(repeating: b3Vec3())
    capsulePoints[0] = b3TransformPoint(capsuleTransform, capsule.center1)
    capsulePoints[1] = b3TransformPoint(capsuleTransform, capsule.center2)

    let faceCount = hull.pointee.faceCount
    var faceIndex: Int32 = 0
    while faceIndex < faceCount {
        let plane = planes[Int(faceIndex)]

        let vertexIndex = capsulePoints.withUnsafeBufferPointer { b3GetPointSupport($0.baseAddress!, 2, b3Neg(plane.normal)) }
        let support = capsulePoints[Int(vertexIndex)]
        let separation = b3PlaneSeparation(plane, support)
        if separation > maxFaceSeparation {
            maxVertexIndex = vertexIndex
            maxFaceIndex = faceIndex
            maxFaceSeparation = separation
        }
        faceIndex += 1
    }

    return b3SeparatingAxis(
        normal: planes[Int(maxFaceIndex)].normal,
        separation: maxFaceSeparation,
        indexA: Int32(UInt8(truncatingIfNeeded: maxFaceIndex)),
        indexB: Int32(UInt8(truncatingIfNeeded: maxVertexIndex))
    )
}

func b3QueryEdgeDirectionHullAndCapsule(_ hull: UnsafePointer<b3HullData>, _ capsule: b3Capsule, _ capsuleTransform: b3Transform) -> b3SeparatingAxis {
    // Find axis of minimum penetration
    var maxNormal = b3Vec3_zero
    var maxSeparation = -FLT_MAX
    var maxIndexA = B3_NULL_INDEX
    var maxIndexB = B3_NULL_INDEX

    // We perform all computations in local space of the hull
    let pA = b3TransformPoint(capsuleTransform, capsule.center1)
    let qA = b3TransformPoint(capsuleTransform, capsule.center2)
    let eA = b3Sub(qA, pA)

    let edges = b3GetHullEdges(hull)!
    let points = b3GetHullPoints(hull)!
    let planes = b3GetHullPlanes(hull)!
    let squaredTolerance = B3_PARALLEL_EDGE_TOL * B3_PARALLEL_EDGE_TOL

    let edgeCount = hull.pointee.edgeCount
    var index: Int32 = 0
    while index < edgeCount {
        defer { index += 2 }

        let edge = edges[Int(index)]
        let twin = edges[Int(index) + 1]
        B3_ASSERT(Int32(edge.twin) == index + 1 && Int32(twin.twin) == index)

        let qB = points[Int(twin.origin)]
        let uB = planes[Int(edge.face)].normal
        let vB = planes[Int(twin.face)].normal

        // An isolated edge (e.g. like in a capsule) defines a circle through the
        // origin on the Gauss map. So testing for overlap between this circle and
        // the arc AB simplifies to a plane test.
        let cba = b3Dot(uB, eA)
        let dba = b3Dot(vB, eA)

        if cba * dba < 0.0 {
            // Avoid nearly parallel edges that may lead to invalid separation values at the noise floor.
            if b3MaxFloat(cba * cba, dba * dba) < squaredTolerance * b3LengthSquared(eA) {
                continue
            }

            // The intersection of the arcs on the Gauss map is the edge pair axis. Cast the
            // arc of hull B (from uB to vB) against the plane containing the arc of hull A:
            // dot(uB + t * (vB - uB), eA) == 0
            // then
            // t = cba / (cba - dba)
            //
            // The signs of cba and dba differ (Minkowski test), so the division is safe.
            //
            // The axis generated points from B to A by construction since it lands between
            // two face normals on B. This removes the need to orient the separation axis
            // using the hull centers.
            //
            // The axis is perpendicular to both edges so I can use qA and qB as arbitrary
            // points on edgeA and edgeB to measure the separation.

            let t = cba / (cba - dba)
            var axis = b3Lerp(uB, vB, t)
            B3_VALIDATE(b3LengthSquared(axis) > 1000.0 * FLT_MIN)
            axis = b3Normalize(axis)
            let separation = b3Dot(axis, b3Sub(qA, qB))

            if separation > maxSeparation {
                // Note: We don't exit early if we find a separating axis here since we want to
                // find the best one for caching and account for the convex radius later.
                maxNormal = axis
                maxSeparation = separation
                maxIndexA = 0
                maxIndexB = index
            }
        }
    }

    // Save result
    return b3SeparatingAxis(normal: maxNormal, separation: maxSeparation, indexA: maxIndexA, indexB: maxIndexB)
}

// MARK: Spheres and capsules

/// Compute the contact manifold between two spheres. The manifold is in
/// frame A; `manifold.points` must have room for `capacity` points.
public func b3CollideSpheres(_ manifold: inout b3LocalManifold, _ capacity: Int32, _ sphereA: b3Sphere, _ sphereB: b3Sphere, _ transformBtoA: b3Transform) {
    if capacity == 0 {
        return
    }

    // Work in shapeB coordinates
    let center1 = sphereA.center
    let center2 = b3TransformPoint(transformBtoA, sphereB.center)

    let totalRadius = sphereA.radius + sphereB.radius
    let maxDistance = totalRadius + B3_SPECULATIVE_DISTANCE
    let offset = b3Sub(center2, center1)
    let distanceSq = b3LengthSquared(offset)

    if distanceSq > maxDistance * maxDistance {
        // We found a separating axis
        return
    }

    var normal = b3Vec3(x: 0.0, y: 1.0, z: 0.0)
    let distance = distanceSq.squareRoot()
    if distance * distance > 1000.0 * FLT_MIN {
        normal = b3MulSV(1.0 / distance, offset)
    }

    // Contact at the midpoint
    // 0.5 * ( ((c1 + rA*n) + c2) - rB*n )
    let point = b3MulSV(0.5, b3MulSub(b3Add(b3MulAdd(center1, sphereA.radius, normal), center2), sphereB.radius, normal))

    // Manifold in frame B
    manifold.normal = normal
    manifold.pointCount = 1

    let pt = manifold.points! + 0
    pt.pointee.point = point
    pt.pointee.separation = distance - totalRadius
    pt.pointee.pair = b3FeaturePair_single
}

/// Compute the contact manifold between a capsule and a sphere.
public func b3CollideCapsuleAndSphere(_ manifold: inout b3LocalManifold, _ capacity: Int32, _ capsuleA: b3Capsule, _ sphereB: b3Sphere, _ transformBtoA: b3Transform) {
    manifold.pointCount = 0

    if capacity < 1 {
        return
    }

    // Work in shape B coordinates
    let center = b3TransformPoint(transformBtoA, sphereB.center)
    let center1 = capsuleA.center1
    let center2 = capsuleA.center2

    let totalRadius = sphereB.radius + capsuleA.radius
    let maxDistance = totalRadius + B3_SPECULATIVE_DISTANCE

    let closestPoint = b3PointToSegmentDistance(center1, center2, center)
    let offset = b3Sub(center, closestPoint)
    let distanceSq = b3LengthSquared(offset)

    if distanceSq > maxDistance * maxDistance {
        // We found a separating axis
        return
    }

    var normal = b3Vec3(x: 0.0, y: 1.0, z: 0.0)
    let distance = distanceSq.squareRoot()
    if distance * distance > 1000.0 * FLT_MIN {
        normal = b3MulSV(1.0 / distance, offset)
    }

    // Contact at the midpoint
    // 0.5 * (((center - sB*n) + closestPoint) + cA*n)
    let point = b3MulSV(0.5, b3MulAdd(b3Add(b3MulSub(center, sphereB.radius, normal), closestPoint), capsuleA.radius, normal))

    // Manifold in frame B
    manifold.normal = normal
    manifold.pointCount = 1

    let pt = manifold.points! + 0
    pt.pointee.point = point
    pt.pointee.separation = distance - totalRadius
    pt.pointee.pair = b3FeaturePair_single
}

/// Compute the contact manifold between a hull and a sphere. The simplex
/// cache warm starts GJK and is updated.
public func b3CollideHullAndSphere(
    _ manifold: inout b3LocalManifold, _ capacity: Int32, _ hullA: UnsafePointer<b3HullData>, _ sphereB: b3Sphere,
    _ transformBtoA: b3Transform, _ cache: inout b3SimplexCache
) {
    manifold.pointCount = 0

    if capacity == 0 {
        return
    }

    let center = b3TransformPoint(transformBtoA, sphereB.center)

    let speculativeDistance = B3_SPECULATIVE_DISTANCE

    // Work in shapeA coordinates

    let radiusA: Float = 0.0
    let radiusB = sphereB.radius
    let radius = radiusA + radiusB

    let distanceOutput = withUnsafePointer(to: center) { centerPointer in
        var distanceInput = b3DistanceInput()
        distanceInput.proxyA = b3ShapeProxy(points: b3GetHullPoints(hullA), count: hullA.pointee.vertexCount, radius: 0.0)
        distanceInput.proxyB = b3ShapeProxy(points: centerPointer, count: 1, radius: 0.0)
        distanceInput.transform = b3Transform_identity
        distanceInput.useRadii = false
        return b3ShapeDistance(distanceInput, &cache, nil, 0)
    }

    if distanceOutput.distance > radius + speculativeDistance {
        // We found a separating axis
        cache = b3SimplexCache()
        return
    }

    if distanceOutput.distance > 100.0 * FLT_EPSILON {
        // Shallow penetration
        let normal = b3Normalize(b3Sub(distanceOutput.pointB, distanceOutput.pointA))

        // cA is the projection of the sphere center onto to the hull (pointA if radiusA == 0).
        let cA = b3MulAdd(center, radiusA - b3Dot(b3Sub(center, distanceOutput.pointA), normal), normal)

        // cB is the deepest point on the sphere with respect to the reference f
        let cB = b3MulSub(center, radiusB, normal)

        let point = b3Lerp(cA, cB, 0.5)

        // Manifold in frame A
        manifold.normal = normal
        manifold.pointCount = 1

        let pt = manifold.points! + 0
        pt.pointee.point = point
        pt.pointee.separation = distanceOutput.distance - radius
        pt.pointee.pair = b3FeaturePair_single
    } else {
        // Deep penetration
        var bestIndex: Int32 = -1
        var bestDistance = -FLT_MAX
        let planes = b3GetHullPlanes(hullA)!

        let faceCount = hullA.pointee.faceCount
        var index: Int32 = 0
        while index < faceCount {
            let plane = planes[Int(index)]

            let distance = b3PlaneSeparation(plane, center)
            if distance > bestDistance {
                bestIndex = index
                bestDistance = distance
            }
            index += 1
        }
        B3_ASSERT(bestIndex >= 0)

        let normal = planes[Int(bestIndex)].normal

        // cA is the projection of the sphere center onto to the hull
        let cA = b3MulAdd(center, radiusA - b3Dot(b3Sub(center, distanceOutput.pointA), normal), normal)

        // cB is the deepest point on the sphere with respect to the reference f
        let cB = b3MulSub(center, radiusB, normal)

        let point = b3Lerp(cA, cB, 0.5)

        // Manifold in frame A
        manifold.normal = normal
        manifold.pointCount = 1

        let pt = manifold.points! + 0
        pt.pointee.point = point
        pt.pointee.separation = bestDistance - radius
        pt.pointee.pair = b3FeaturePair_single
    }
}

/// Compute the contact manifold between two capsules: one point, or two
/// when they are nearly parallel. Needs a capacity of 2.
public func b3CollideCapsules(_ manifold: inout b3LocalManifold, _ capacity: Int32, _ capsuleA: b3Capsule, _ capsuleB: b3Capsule, _ transformBtoA: b3Transform) {
    manifold.pointCount = 0

    if capacity < 2 {
        return
    }

    // Work in shapeA coordinates
    let centerA1 = capsuleA.center1
    let centerA2 = capsuleA.center2
    let centerB1 = b3TransformPoint(transformBtoA, capsuleB.center1)
    let centerB2 = b3TransformPoint(transformBtoA, capsuleB.center2)

    let radius = capsuleA.radius + capsuleB.radius
    let maxDistance = radius + B3_SPECULATIVE_DISTANCE

    let result = b3SegmentDistance(centerA1, centerA2, centerB1, centerB2)
    let offset = b3Sub(result.point2, result.point1)
    let distanceSquared = b3LengthSquared(offset)
    let linearSlop = B3_LINEAR_SLOP
    let minDistance = 0.01 * linearSlop

    if distanceSquared > maxDistance * maxDistance || distanceSquared < minDistance * minDistance {
        // We found a separating axis
        return
    }

    var lengthA: Float = 0
    let segmentA = b3Sub(centerA2, centerA1)
    let edgeA = b3GetLengthAndNormalize(&lengthA, segmentA)
    if lengthA < B3_MIN_CAPSULE_LENGTH {
        return
    }

    var lengthB: Float = 0
    let segmentB = b3Sub(centerB2, centerB1)
    let edgeB = b3GetLengthAndNormalize(&lengthB, segmentB)
    if lengthB < B3_MIN_CAPSULE_LENGTH {
        return
    }

    // Parallel edges: |eA x eB| = sin(alpha)
    let alphaTol: Float = 0.05
    let alphaTolSqr = alphaTol * alphaTol
    let axis = b3Cross(edgeA, edgeB)

    // Try to create two contact points if the capsules are nearly parallel
    if b3LengthSquared(axis) < alphaTolSqr {
        // Clip segment B against side planes of segment A

        // Sides planes of A
        let planeA0 = b3Plane(normal: b3Neg(edgeA), offset: -b3Dot(edgeA, capsuleA.center1))
        let planeA1 = b3Plane(normal: edgeA, offset: b3Dot(edgeA, capsuleA.center2))

        // Clip points for B
        var verticesB = FixedArray2(repeating: b3ClipVertex())
        verticesB[0] = b3ClipVertex(position: centerB1, separation: 0.0, pair: b3MakeFeaturePair(b3_featureShapeA, 0, b3_featureShapeA, 0))
        verticesB[1] = b3ClipVertex(position: centerB2, separation: 0.0, pair: b3MakeFeaturePair(b3_featureShapeA, 1, b3_featureShapeA, 1))

        var pointCount = b3ClipSegment(&verticesB, planeA0)
        if pointCount == 2 {
            pointCount = b3ClipSegment(&verticesB, planeA1)
        }

        if pointCount == 2 {
            // Closest points on A to the clipped points on B.
            let closestPoint1 = b3PointToSegmentDistance(centerA1, centerA2, verticesB[0].position)
            let closestPoint2 = b3PointToSegmentDistance(centerA1, centerA2, verticesB[1].position)

            let distance1 = b3Distance(closestPoint1, verticesB[0].position)
            let distance2 = b3Distance(closestPoint2, verticesB[1].position)
            if distance1 <= radius && distance2 <= radius {
                if distance1 < minDistance || distance2 < minDistance {
                    // Avoid divide by zero
                    return
                }

                let normal1 = b3MulSV(1.0 / distance1, b3Sub(verticesB[0].position, closestPoint1))
                let normal2 = b3MulSV(1.0 / distance2, b3Sub(verticesB[1].position, closestPoint2))
                let normal = b3Normalize(b3Add(normal1, normal2))
                let radiusA = capsuleA.radius
                let radiusB = capsuleB.radius

                // Contact is at the midpoint: 0.5 * (((vB.pos + rA*nK) + cP) - rB*n)
                let point1 = b3MulSV(0.5, b3MulSub(b3Add(b3MulAdd(verticesB[0].position, radiusA, normal1), closestPoint1), radiusB, normal))
                let point2 = b3MulSV(0.5, b3MulSub(b3Add(b3MulAdd(verticesB[1].position, radiusA, normal2), closestPoint2), radiusB, normal))

                // Manifold in frame A
                manifold.normal = normal
                manifold.pointCount = 2

                let pt1 = manifold.points! + 0
                pt1.pointee.point = point1
                pt1.pointee.separation = distance1 - radius
                pt1.pointee.pair = verticesB[0].pair

                let pt2 = manifold.points! + 1
                pt2.pointee.point = point2
                pt2.pointee.separation = distance2 - radius
                pt2.pointee.pair = verticesB[1].pair

                return
            }
        }
    }

    var distance: Float = 0
    let normal = b3GetLengthAndNormalize(&distance, offset)
    // Contact at the midpoint 0.5 * (((p1 + rA*n) + p2) - rB*n)
    let point = b3MulSV(0.5, b3MulSub(b3Add(b3MulAdd(result.point1, capsuleA.radius, normal), result.point2), capsuleB.radius, normal))

    // Manifold in frame A
    manifold.normal = normal
    manifold.pointCount = 1

    let pt = manifold.points! + 0
    pt.pointee.point = point
    pt.pointee.separation = distance - radius
    pt.pointee.pair = b3FeaturePair_single
}

// MARK: Hull and capsule

@discardableResult
func b3BuildHullFaceAndCapsuleContact(
    _ manifold: inout b3LocalManifold, _ hullA: UnsafePointer<b3HullData>, _ capsuleB: b3Capsule, _ transformBtoA: b3Transform,
    _ query: b3SeparatingAxis
) -> Bool {
    // Work in shapeA coordinates
    let planes = b3GetHullPlanes(hullA)!

    // Clip the capsule edge against the side planes of the reference face
    let refFace = query.indexA
    let refPlane = planes[Int(refFace)]

    var segmentB = FixedArray2(repeating: b3ClipVertex())
    segmentB[0] = b3ClipVertex(
        position: b3TransformPoint(transformBtoA, capsuleB.center1), separation: 0.0,
        pair: b3MakeFeaturePair(b3_featureShapeA, 0, b3_featureShapeA, 0)
    )
    segmentB[1] = b3ClipVertex(
        position: b3TransformPoint(transformBtoA, capsuleB.center2), separation: 0.0,
        pair: b3MakeFeaturePair(b3_featureShapeA, 1, b3_featureShapeA, 1)
    )

    let pointCount = b3ClipSegmentToHullFace(&segmentB, hullA, refFace)
    if pointCount < 2 {
        return false
    }

    let distance1 = b3PlaneSeparation(refPlane, segmentB[0].position)
    let distance2 = b3PlaneSeparation(refPlane, segmentB[1].position)
    let speculativeDistance = B3_SPECULATIVE_DISTANCE

    if distance1 <= speculativeDistance || distance2 <= speculativeDistance {
        let normal = refPlane.normal
        let point1 = b3MulSub(segmentB[0].position, 0.5 * (distance1 + capsuleB.radius), normal)
        let point2 = b3MulSub(segmentB[1].position, 0.5 * (distance2 + capsuleB.radius), normal)

        // Manifold in frame A
        manifold.normal = normal
        manifold.pointCount = 2

        let pt1 = manifold.points! + 0
        pt1.pointee.point = point1
        pt1.pointee.separation = distance1 - capsuleB.radius
        pt1.pointee.pair = segmentB[0].pair

        let pt2 = manifold.points! + 1
        pt2.pointee.point = point2
        pt2.pointee.separation = distance2 - capsuleB.radius
        pt2.pointee.pair = segmentB[1].pair

        return true
    }

    return false
}

@discardableResult
func b3BuildHullAndCapsuleEdgeContact(
    _ manifold: inout b3LocalManifold, _ capacity: Int32, _ hullA: UnsafePointer<b3HullData>, _ capsuleB: b3Capsule,
    _ transformBtoA: b3Transform, _ query: b3SeparatingAxis
) -> Bool {
    if capacity < 1 {
        return false
    }

    // Work in shapeA coordinates

    let pc = b3TransformPoint(transformBtoA, capsuleB.center1)
    let qc = b3TransformPoint(transformBtoA, capsuleB.center2)
    let ec = b3Sub(qc, pc)

    let edges = b3GetHullEdges(hullA)!
    let points = b3GetHullPoints(hullA)!

    let edge2 = edges[Int(query.indexB)]
    let twin2 = edges[Int(edge2.twin)]
    let ph = points[Int(edge2.origin)]
    let qh = points[Int(twin2.origin)]
    let eh = b3Sub(qh, ph)

    let normal = query.normal

    let result = b3LineDistance(ph, eh, pc, ec)

    if b3IsWithinSegments(result) == false {
        // closest point beyond end points
        return false
    }

    let point = b3MulSV(0.5, b3Add(b3MulSub(result.point1, capsuleB.radius, normal), result.point2))
    let separation = b3Dot(normal, b3Sub(result.point2, result.point1))
    B3_VALIDATE(b3AbsFloat(separation - query.separation) < B3_LINEAR_SLOP)

    // Manifold in frame A
    manifold.normal = normal
    manifold.pointCount = 1

    let pt = manifold.points! + 0
    pt.pointee.point = point
    pt.pointee.separation = separation - capsuleB.radius
    pt.pointee.pair = b3MakeFeaturePair(b3_featureShapeA, query.indexA, b3_featureShapeB, query.indexB)
    return true
}

/// Compute the contact manifold between a hull and a capsule. The simplex
/// cache warm starts GJK and is updated. Needs a capacity of 2.
public func b3CollideHullAndCapsule(
    _ manifold: inout b3LocalManifold, _ capacity: Int32, _ hullA: UnsafePointer<b3HullData>, _ capsuleB: b3Capsule,
    _ transformBtoA: b3Transform, _ cache: inout b3SimplexCache
) {
    manifold.pointCount = 0

    if capacity < 2 {
        return
    }

    // Work in shapeA coordinates
    var capsulePoints = FixedArray2(repeating: b3Vec3())
    capsulePoints[0] = capsuleB.center1
    capsulePoints[1] = capsuleB.center2

    let distanceOutput = capsulePoints.withUnsafeBufferPointer { capsulePointer in
        var distanceInput = b3DistanceInput()
        distanceInput.proxyA = b3ShapeProxy(points: b3GetHullPoints(hullA), count: hullA.pointee.vertexCount, radius: 0.0)
        distanceInput.proxyB = b3ShapeProxy(points: capsulePointer.baseAddress, count: 2, radius: 0.0)
        distanceInput.transform = transformBtoA
        distanceInput.useRadii = false
        return b3ShapeDistance(distanceInput, &cache, nil, 0)
    }
    let speculativeDistance = B3_SPECULATIVE_DISTANCE

    if distanceOutput.distance > capsuleB.radius + speculativeDistance {
        // We found a separating axis
        cache = b3SimplexCache()
        return
    }

    if distanceOutput.distance > 100.0 * FLT_EPSILON {
        let planes = b3GetHullPlanes(hullA)!

        // Shallow penetration
        let delta = distanceOutput.normal
        let refFace = b3FindHullSupportFace(hullA, delta)
        let refPlane = planes[Int(refFace)]

        // Try to create two contact points if closest
        // points difference is nearly parallel to face normal
        let kTolerance: Float = 0.998
        if b3AbsFloat(b3Dot(refPlane.normal, delta)) > kTolerance {
            // Clip capsule segment against side planes of reference face
            var verticesB = FixedArray2(repeating: b3ClipVertex())
            verticesB[0] = b3ClipVertex(
                position: b3TransformPoint(transformBtoA, capsuleB.center1), separation: 0.0,
                pair: b3MakeFeaturePair(b3_featureShapeA, 0, b3_featureShapeA, 0)
            )
            verticesB[1] = b3ClipVertex(
                position: b3TransformPoint(transformBtoA, capsuleB.center2), separation: 0.0,
                pair: b3MakeFeaturePair(b3_featureShapeA, 1, b3_featureShapeA, 1)
            )

            let pointCount = b3ClipSegmentToHullFace(&verticesB, hullA, refFace)

            if pointCount == 2 {
                let distance1 = b3PlaneSeparation(refPlane, verticesB[0].position)
                let distance2 = b3PlaneSeparation(refPlane, verticesB[1].position)
                if distance1 <= capsuleB.radius + speculativeDistance || distance2 <= capsuleB.radius + speculativeDistance {
                    let normal = refPlane.normal
                    let point1 = b3MulSub(verticesB[0].position, 0.5 * (capsuleB.radius + distance1), normal)
                    let point2 = b3MulSub(verticesB[1].position, 0.5 * (capsuleB.radius + distance2), normal)

                    // Manifold in frame A
                    manifold.normal = normal
                    manifold.pointCount = 2

                    let pt1 = manifold.points! + 0
                    pt1.pointee.point = point1
                    pt1.pointee.separation = distance1 - capsuleB.radius
                    pt1.pointee.pair = verticesB[0].pair

                    let pt2 = manifold.points! + 1
                    pt2.pointee.point = point2
                    pt2.pointee.separation = distance2 - capsuleB.radius
                    pt2.pointee.pair = verticesB[1].pair

                    return
                }
            }
        }

        // Create contact from closest points
        let point = b3MulSV(0.5, b3Add(b3MulSub(distanceOutput.pointA, capsuleB.radius, delta), distanceOutput.pointB))

        // Manifold in frame A
        manifold.normal = delta
        manifold.pointCount = 1

        let pt = manifold.points! + 0
        pt.pointee.point = point
        pt.pointee.separation = distanceOutput.distance - capsuleB.radius
        pt.pointee.pair = b3FeaturePair_single
        return
    }

    // Deep penetration

    let faceQuery = b3QueryFaceDirectionHullAndCapsule(hullA, capsuleB, transformBtoA)
    if faceQuery.separation > capsuleB.radius {
        // We found a separating axis
        return
    }

    let edgeQuery = b3QueryEdgeDirectionHullAndCapsule(hullA, capsuleB, transformBtoA)
    if edgeQuery.separation > capsuleB.radius {
        // We found a separating axis
        return
    }

    // Create face contact
    var faceSeparation = faceQuery.separation - capsuleB.radius
    b3BuildHullFaceAndCapsuleContact(&manifold, hullA, capsuleB, transformBtoA, faceQuery)
    B3_VALIDATE(manifold.pointCount == 0 || manifold.pointCount == 2)
    if manifold.pointCount == 2 {
        // This becomes the clipped separation.
        faceSeparation = b3MinFloat(manifold.points![0].separation, manifold.points![1].separation)
    }

    // Is there a valid edge-edge axis?
    if edgeQuery.indexA == B3_NULL_INDEX {
        return
    }

    // Face contact can be empty if it does not realize the axis of minimum penetration.
    // Create edge contact if face contact fails or edge contact is significantly better!
    let linearSlop = B3_LINEAR_SLOP
    let edgeSeparation = edgeQuery.separation - capsuleB.radius
    if manifold.pointCount == 0 || edgeSeparation > faceSeparation + linearSlop {
        // Edge contact
        b3BuildHullAndCapsuleEdgeContact(&manifold, capacity, hullA, capsuleB, transformBtoA, edgeQuery)
    }
}

// MARK: Hull and hull

/// Reduce the manifold points to a maximum of 4 points.
/// Note: this modifies the input point array to improve performance
func b3ReduceManifoldPoints(_ manifold: inout b3LocalManifold, _ capacity: Int32, _ points: UnsafeMutablePointer<b3LocalManifoldPoint>, _ count: Int32) {
    if capacity < 4 {
        return
    }

    var count = Int(count)
    let out = manifold.points!

    if count <= 4 {
        for i in 0 ..< count {
            out[i] = points[i]
        }

        manifold.pointCount = Int32(count)
        return
    }

    let normal = manifold.normal
    // float linearSlop = B3_LINEAR_SLOP;
    let speculativeDistance = B3_SPECULATIVE_DISTANCE
    let tolSqr = speculativeDistance * speculativeDistance

    // This bias is very important for contact point consistency across time steps.
    // It creates a pecking order to avoid flickering between candidates with similar scores.
    let bias: Float = 0.95

    // Step 1: find extreme point that is touching
    var bestIndex = Int(B3_NULL_INDEX)
    var bestScore = -FLT_MAX

    // Arbitrary tangent direction
    let searchDirection = b3ArbitraryPerp(normal)
    for index in 0 ..< count {
        let pt = points[index]

        if pt.separation > speculativeDistance {
            continue
        }

        // The deeper the better
        let score = -pt.separation + b3Dot(searchDirection, pt.point)
        if bias * score > bestScore {
            bestIndex = index
            bestScore = score
        }
    }

    B3_VALIDATE(0 <= bestIndex && bestIndex < count)
    if bestIndex == Int(B3_NULL_INDEX) {
        manifold.pointCount = 0
        return
    }

    out[0] = points[bestIndex]
    manifold.pointCount = 1

    // Remove best point from array
    points[bestIndex] = points[count - 1]
    count -= 1

    let a = out[0].point

    // Step 2: Find farthest point in 2D
    bestScore = 0.0
    bestIndex = Int(B3_NULL_INDEX)

    for index in 0 ..< count {
        let p = points[index].point
        let d = b3Sub(p, a)
        let v = b3MulSub(d, b3Dot(d, normal), normal)
        let distanceSquared = b3LengthSquared(v)
        let separation = b3MaxFloat(0.0, -points[index].separation)
        let score = distanceSquared + 4.0 * separation * separation
        if bias * score > bestScore {
            bestScore = score
            bestIndex = index
        }
    }

    if bestScore < tolSqr {
        return
    }

    B3_ASSERT(0 <= bestIndex && bestIndex < count)
    out[1] = points[bestIndex]
    manifold.pointCount = 2

    // Remove best point from array
    points[bestIndex] = points[count - 1]
    count -= 1

    let b = out[1].point

    // Step 3: Find the point with the maximum triangular area
    bestScore = tolSqr
    bestIndex = Int(B3_NULL_INDEX)
    var bestSignedArea: Float = 0.0
    let ba = b3Sub(b, a)
    for index in 0 ..< count {
        let p = points[index].point
        let signedArea = b3Dot(normal, b3Cross(ba, b3Sub(p, a)))
        let score = b3AbsFloat(signedArea)
        if bias * score >= bestScore {
            bestScore = score
            bestIndex = index
            bestSignedArea = signedArea
        }
    }

    if bestIndex == Int(B3_NULL_INDEX) {
        return
    }

    B3_ASSERT(bestIndex != Int(B3_NULL_INDEX))

    out[2] = points[bestIndex]
    manifold.pointCount = 3
    points[bestIndex] = points[count - 1]
    count -= 1

    let c = out[2].point

    // Step 4: get the point that adds the most area outside the current triangle
    bestScore = tolSqr
    bestIndex = Int(B3_NULL_INDEX)
    let sign: Float = bestSignedArea < 0.0 ? -1.0 : 1.0
    for index in 0 ..< count {
        let p = points[index].point
        let u1 = sign * b3Dot(normal, b3Cross(b3Sub(p, a), ba))
        let u2 = sign * b3Dot(normal, b3Cross(b3Sub(p, b), b3Sub(c, b)))
        let u3 = sign * b3Dot(normal, b3Cross(b3Sub(p, c), b3Sub(a, c)))
        let score = b3MaxFloat(u1, b3MaxFloat(u2, u3))

        if bias * score > bestScore {
            bestScore = score
            bestIndex = index
        }
    }

    if bestIndex != Int(B3_NULL_INDEX) {
        out[Int(manifold.pointCount)] = points[bestIndex]
        manifold.pointCount += 1
    }
}

/// Builds the incident face polygon of `hull` in the reference frame into
/// `out`, which must have room for `B3_MAX_CLIP_POINTS` vertices.
func b3BuildPolygon(_ out: UnsafeMutablePointer<b3ClipVertex>, _ transform: b3Transform, _ hull: UnsafePointer<b3HullData>, _ incFace: Int32, _ refPlane: b3Plane) -> Int32 {
    let faces = b3GetHullFaces(hull)!
    let edges = b3GetHullEdges(hull)!
    let points = b3GetHullPoints(hull)!

    let face = faces[Int(incFace)]
    var edgeIndex = Int32(face.edge)
    B3_ASSERT(Int32(edges[Int(edgeIndex)].face) == incFace)

    var outCount: Int32 = 0

    let matrix = b3MakeMatrixFromQuat(transform.q)

    repeat {
        let edge = edges[Int(edgeIndex)]

        let nextEdgeIndex = Int32(edge.next)
        let next = edges[Int(nextEdgeIndex)]

        var vertex = b3ClipVertex()
        vertex.position = b3Add(b3MulMV(matrix, points[Int(next.origin)]), transform.p)
        vertex.separation = b3PlaneSeparation(refPlane, vertex.position)
        vertex.pair = b3MakeFeaturePair(b3_featureShapeB, edgeIndex, b3_featureShapeB, nextEdgeIndex)

        out[Int(outCount)] = vertex
        outCount += 1

        edgeIndex = nextEdgeIndex
    } while edgeIndex != Int32(face.edge) && outCount < B3_MAX_CLIP_POINTS

    B3_VALIDATE(b3ValidatePolygon(out, outCount))

    return outCount
}

@discardableResult
func b3BuildFaceAContact(
    _ manifold: inout b3LocalManifold, _ capacity: Int32, _ hullA: UnsafePointer<b3HullData>, _ hullB: UnsafePointer<b3HullData>,
    _ transformBtoA: b3Transform, _ query: b3SeparatingAxis, _ cache: inout b3SATCache
) -> Bool {
    B3_ASSERT(capacity > 0)
    B3_VALIDATE(query.type == b3_faceAxisA)
    B3_VALIDATE(0 <= query.indexA && query.indexA < hullA.pointee.faceCount)
    B3_VALIDATE(0 <= query.indexB && query.indexB < hullB.pointee.vertexCount)

    let facesA = b3GetHullFaces(hullA)!
    let edgesA = b3GetHullEdges(hullA)!
    let planesA = b3GetHullPlanes(hullA)!
    let pointsA = b3GetHullPoints(hullA)!

    // Reference face
    let refFace = query.indexA
    let refPlane = planesA[Int(refFace)]

    // Find incident face
    let refNormalInB = b3InvRotateVector(transformBtoA.q, refPlane.normal)
    let incFace = b3FindIncidentFace(hullB, refNormalInB, query.indexB)

    // The clip buffers have room for B3_MAX_CLIP_POINTS vertices, as Box3D's do, and as many
    // again, which b3ClipPolygon may write past them when clipping a full polygon.
    let bufferCapacity = 2 * Int(B3_MAX_CLIP_POINTS)
    return withUnsafeTemporaryAllocation(of: b3ClipVertex.self, capacity: 2 * bufferCapacity) { buffers in
        let buffer1 = buffers.baseAddress!
        let buffer2 = buffer1 + bufferCapacity

        // Build clip polygon from incident face in frame A
        var pointCount = b3BuildPolygon(buffer1, transformBtoA, hullB, incFace, refPlane)

        // Clip incident face against side planes of reference face
        var input = buffer1
        var output = buffer2

        let face = facesA[Int(refFace)]
        var edgeIndex = Int32(face.edge)

        repeat {
            let edge = edgesA[Int(edgeIndex)]
            let nextEdgeIndex = Int32(edge.next)
            let next = edgesA[Int(nextEdgeIndex)]
            let vertex1 = pointsA[Int(edge.origin)]
            let vertex2 = pointsA[Int(next.origin)]
            let tangent = b3Normalize(b3Sub(vertex2, vertex1))
            let binormal = b3Cross(tangent, refPlane.normal)

            let clipPlane = b3MakePlaneFromNormalAndPoint(binormal, vertex1)

            pointCount = b3ClipPolygon(output, input, pointCount, clipPlane, edgeIndex, refPlane)
            B3_ASSERT(pointCount <= B3_MAX_CLIP_POINTS)

            B3_SWAP(&output, &input)

            if pointCount < 3 {
                cache = b3SATCache()
                return false
            }

            edgeIndex = nextEdgeIndex
        } while edgeIndex != Int32(face.edge)

        pointCount = b3MinInt(pointCount, B3_MAX_CLIP_POINTS)

        return withUnsafeTemporaryAllocation(of: b3LocalManifoldPoint.self, capacity: Int(B3_MAX_CLIP_POINTS)) { pointBuffer in
            let points = pointBuffer.baseAddress!
            var minSeparation = FLT_MAX

            manifold.normal = refPlane.normal

            for i in 0 ..< Int(pointCount) {
                let clipPoint = input[i]
                var pt = b3LocalManifoldPoint()

                // Using the half-way point keeps the points in the same position when swapping reference face from A to B.
                let point = b3MulSub(clipPoint.position, 0.5 * clipPoint.separation, refPlane.normal)

                pt.point = point
                pt.separation = clipPoint.separation
                pt.pair = clipPoint.pair
                (points + i).initialize(to: pt)

                minSeparation = b3MinFloat(minSeparation, clipPoint.separation)
            }

            if minSeparation >= B3_SPECULATIVE_DISTANCE {
                cache = b3SATCache()
                return false
            }

            b3ReduceManifoldPoints(&manifold, capacity, points, pointCount)

            // Save cache
            cache.separation = minSeparation
            cache.type = UInt8(truncatingIfNeeded: b3_faceAxisA.rawValue)
            cache.indexA = UInt8(truncatingIfNeeded: query.indexA)
            cache.indexB = UInt8(truncatingIfNeeded: query.indexB)

            return true
        }
    }
}

@discardableResult
func b3BuildFaceBContact(
    _ manifold: inout b3LocalManifold, _ capacity: Int32, _ hullA: UnsafePointer<b3HullData>, _ hullB: UnsafePointer<b3HullData>,
    _ transformBtoA: b3Transform, _ query: b3SeparatingAxis, _ cache: inout b3SATCache
) -> Bool {
    B3_VALIDATE(query.type == b3_faceAxisB)

    let transformAtoB = b3InvertTransform(transformBtoA)
    let flippedQuery = b3SeparatingAxis(
        normal: b3Neg(query.normal),
        separation: query.separation,
        indexA: query.indexB,
        indexB: query.indexA,
        type: b3_faceAxisA
    )

    let touching = b3BuildFaceAContact(&manifold, capacity, hullB, hullA, transformAtoB, flippedQuery, &cache)
    if touching == false {
        cache = b3SATCache()
        return false
    }

    // Results are in frame B, need to transform them into frame A
    let matrix = b3MakeMatrixFromQuat(transformBtoA.q)

    // Transform and flip normal so it points from A to B, even though the B has the reference face.
    manifold.normal = b3Neg(b3MulMV(matrix, manifold.normal))

    // Transform points from frame B to frame A.
    // Also flip the pairs to ensure correct matches.
    let points = manifold.points!
    for i in 0 ..< Int(manifold.pointCount) {
        let pt = points + i
        pt.pointee.point = b3Add(b3MulMV(matrix, pt.pointee.point), transformBtoA.p)
        pt.pointee.pair = b3FlipPair(pt.pointee.pair)
    }

    cache.type = UInt8(truncatingIfNeeded: b3_faceAxisB.rawValue)
    cache.indexA = UInt8(truncatingIfNeeded: query.indexA)
    cache.indexB = UInt8(truncatingIfNeeded: query.indexB)

    return true
}

@discardableResult
func b3BuildEdgeContact(
    _ manifold: inout b3LocalManifold, _ hullA: UnsafePointer<b3HullData>, _ hullB: UnsafePointer<b3HullData>,
    _ transformBtoA: b3Transform, _ query: b3SeparatingAxis, _ cache: inout b3SATCache
) -> Bool {
    B3_VALIDATE(query.type == b3_edgePairAxis)
    B3_VALIDATE(0 <= query.indexA && query.indexA < hullA.pointee.edgeCount)
    B3_VALIDATE(0 <= query.indexB && query.indexB < hullB.pointee.edgeCount)

    // Work in shapeA coordinates
    let edgesA = b3GetHullEdges(hullA)!
    let pointsA = b3GetHullPoints(hullA)!

    let edgesB = b3GetHullEdges(hullB)!
    let pointsB = b3GetHullPoints(hullB)!

    let edgeA = edgesA[Int(query.indexA)]
    let twinA = edgesA[Int(edgeA.twin)]
    let pA = pointsA[Int(edgeA.origin)]
    let qA = pointsA[Int(twinA.origin)]
    let eA = b3Sub(qA, pA)

    let edgeB = edgesB[Int(query.indexB)]
    let twinB = edgesB[Int(edgeB.twin)]
    let pB = b3TransformPoint(transformBtoA, pointsB[Int(edgeB.origin)])
    let qB = b3TransformPoint(transformBtoA, pointsB[Int(twinB.origin)])
    let eB = b3Sub(qB, pB)

    let normal = query.normal
    let result = b3LineDistance(pA, eA, pB, eB)

    if b3IsWithinSegments(result) == false {
        cache = b3SATCache()
        return false
    }

    // This can slide off the end from caching
    let separation = b3Dot(normal, b3Sub(result.point2, result.point1))
    let point = b3MulSV(0.5, b3Add(result.point1, result.point2))

    // Result in frame A
    manifold.normal = normal
    manifold.pointCount = 1

    let pt = manifold.points! + 0
    pt.pointee.point = point
    pt.pointee.separation = separation
    pt.pointee.pair = b3MakeFeaturePair(b3_featureShapeA, query.indexA, b3_featureShapeB, query.indexB)

    // Save cache
    cache.separation = separation
    cache.type = UInt8(truncatingIfNeeded: b3_edgePairAxis.rawValue)
    cache.indexA = UInt8(truncatingIfNeeded: query.indexA)
    cache.indexB = UInt8(truncatingIfNeeded: query.indexB)

    return true
}

/// The separating axis query at a SIMD width. Only width 4 is built, so
/// every width runs `b3ComputeSeparatingAxisW4`, as Box3D does on arm64.
func b3ComputeSeparatingAxisAtWidth(
    _ hullA: UnsafePointer<b3HullData>, _ hullB: UnsafePointer<b3HullData>, _ xfB: b3Transform, _ earlyReturn: Bool, _ simdWidth: Int32
) -> b3AxisQuery {
    _ = simdWidth
    return b3ComputeSeparatingAxisW4(hullA, hullB, xfB, earlyReturn)
}

func b3ComputeSeparatingAxis(_ hullA: UnsafePointer<b3HullData>, _ hullB: UnsafePointer<b3HullData>, _ xfB: b3Transform, _ earlyReturn: Bool) -> b3AxisQuery {
    b3ComputeSeparatingAxisAtWidth(hullA, hullB, xfB, earlyReturn, b3GetSIMDWidth())
}

func b3CollideHullsAtWidth(
    _ manifold: inout b3LocalManifold, _ capacity: Int32, _ hullA: UnsafePointer<b3HullData>, _ hullB: UnsafePointer<b3HullData>,
    _ transformBtoA: b3Transform, _ cache: inout b3SATCache, _ simdWidth: Int32
) {
    manifold.pointCount = 0

    if capacity < 4 {
        return
    }

    // Work in shapeA coordinates
    let speculativeDistance = B3_SPECULATIVE_DISTANCE

    let linearSlop = B3_LINEAR_SLOP
    let edgesA = b3GetHullEdges(hullA)!
    let planesA = b3GetHullPlanes(hullA)!
    let pointsA = b3GetHullPoints(hullA)!

    let edgesB = b3GetHullEdges(hullB)!
    let planesB = b3GetHullPlanes(hullB)!
    let pointsB = b3GetHullPoints(hullB)!

    cache.hit = 0

    // Attempt to use the cache to speed up collision
    switch b3SeparatingFeature(rawValue: UInt32(cache.type)) {
    case b3_invalidAxis:
        break

    case b3_faceAxisA:
        B3_ASSERT(Int32(cache.indexA) < hullA.pointee.faceCount)

        // Check for separation using cached face
        let plane = planesA[Int(cache.indexA)]
        let searchDirectionInB = b3Neg(b3InvRotateVector(transformBtoA.q, plane.normal))

        let vertexIndex = b3FindHullSupportVertex(hullB, searchDirectionInB)
        let support = b3TransformPoint(transformBtoA, pointsB[Int(vertexIndex)])
        let separation = b3PlaneSeparation(plane, support)

        if separation >= speculativeDistance {
            // Cache hit, shapes are separated
            cache.hit = 1
            return
        }

        // Attempt face contact using cached feature
        var faceQuery = b3SeparatingAxis()
        faceQuery.normal = plane.normal
        faceQuery.separation = 0.0
        faceQuery.indexA = Int32(cache.indexA)
        faceQuery.indexB = vertexIndex
        faceQuery.type = b3_faceAxisA

        var localCache = b3SATCache()
        let touching = b3BuildFaceAContact(&manifold, capacity, hullA, hullB, transformBtoA, faceQuery, &localCache)
        if touching == true && b3AbsFloat(cache.separation - localCache.separation) < linearSlop {
            // Cache hit, contact points generated
            cache.hit = 1
            return
        }

    case b3_faceAxisB:
        B3_ASSERT(Int32(cache.indexB) < hullB.pointee.faceCount)

        // Check for separation using cached face
        let plane = planesB[Int(cache.indexB)]
        let searchDirectionInA = b3Neg(b3RotateVector(transformBtoA.q, plane.normal))

        // todo use b3GetSupportWide
        let vertexIndex = b3FindHullSupportVertex(hullA, searchDirectionInA)
        let support = b3InvTransformPoint(transformBtoA, pointsA[Int(vertexIndex)])
        let separation = b3PlaneSeparation(plane, support)

        if separation >= speculativeDistance {
            // Cache hit, shapes are separated
            cache.hit = 1
            return
        }

        // Attempt face contact using cached feature
        var faceQuery = b3SeparatingAxis()
        faceQuery.normal = b3Neg(plane.normal)
        faceQuery.separation = 0.0
        faceQuery.indexA = vertexIndex
        faceQuery.indexB = Int32(cache.indexB)
        faceQuery.type = b3_faceAxisB

        var localCache = b3SATCache()
        let touching = b3BuildFaceBContact(&manifold, capacity, hullA, hullB, transformBtoA, faceQuery, &localCache)
        if touching == true && b3AbsFloat(cache.separation - localCache.separation) < linearSlop {
            // Cache hit, contact points generated
            cache.hit = 1
            return
        }

    case b3_edgePairAxis:
        let indexA = Int(cache.indexA)
        let edge1 = edgesA[indexA]
        let twin1 = edgesA[indexA + 1]
        B3_ASSERT(Int(edge1.twin) == indexA + 1 && Int(twin1.twin) == indexA)

        let pA = pointsA[Int(edge1.origin)]
        let qA = pointsA[Int(twin1.origin)]
        let eA = b3Sub(qA, pA)

        let uA = planesA[Int(edge1.face)].normal
        let vA = planesA[Int(twin1.face)].normal

        let indexB = Int(cache.indexB)
        let edge2 = edgesB[indexB]
        let twin2 = edgesB[indexB + 1]
        B3_ASSERT(Int(edge2.twin) == indexB + 1 && Int(twin2.twin) == indexB)

        let pB = b3TransformPoint(transformBtoA, pointsB[Int(edge2.origin)])
        let qB = b3TransformPoint(transformBtoA, pointsB[Int(twin2.origin)])
        let eB = b3Sub(qB, pB)

        let uB = b3RotateVector(transformBtoA.q, planesB[Int(edge2.face)].normal)
        let vB = b3RotateVector(transformBtoA.q, planesB[Int(twin2.face)].normal)

        // flipping the signs of u2 and v2
        // cross(v2, u2) == cross(-v2, -u2)
        // so we still use -e2
        // but we can also use e1 = cross(u1, v1) and e2 = cross(u2, v2)
        let cba = b3Dot(uB, eA)
        let dba = b3Dot(vB, eA)
        let adc = -b3Dot(uA, eB)
        let bdc = -b3Dot(vA, eB)

        if cba * dba < 0.0 && adc * bdc < 0.0 && cba * bdc > 0.0 {
            // Avoid nearly parallel edges that may lead to invalid separation values at the noise floor.
            let squaredTolerance = B3_PARALLEL_EDGE_TOL * B3_PARALLEL_EDGE_TOL
            if b3MaxFloat(cba * cba, dba * dba) >= squaredTolerance * b3LengthSquared(eA) {
                // Transform reference center of the first hull into local space of the second hull
                let t = cba / (cba - dba)
                var axis = b3Lerp(uB, vB, t)
                B3_VALIDATE(b3LengthSquared(axis) > 1000.0 * FLT_MIN)
                axis = b3Normalize(axis)
                let separation = b3Dot(axis, b3Sub(qA, qB))

                if separation > speculativeDistance {
                    // Cache hit, shapes are separated
                    cache.hit = 1
                    return
                }

                // Try to rebuild contact from last features
                var edgeQuery = b3SeparatingAxis()
                edgeQuery.normal = b3Neg(axis)
                edgeQuery.separation = 0.0
                edgeQuery.indexA = Int32(cache.indexA)
                edgeQuery.indexB = Int32(cache.indexB)
                edgeQuery.type = b3_edgePairAxis

                var localCache = b3SATCache()
                let touching = b3BuildEdgeContact(&manifold, hullA, hullB, transformBtoA, edgeQuery, &localCache)

                // This separation tolerance may have a big impact on performance in some benchmarks.
                if touching && b3AbsFloat(cache.separation - localCache.separation) < linearSlop {
                    // Cache hit, contact point generated
                    cache.hit = 1
                    return
                }
            }
        }

    // This case is for testing
    case b3_manualFaceAxisA:
        let axisQuery = b3ComputeSeparatingAxisAtWidth(hullA, hullB, transformBtoA, false, simdWidth)
        let faceQuery = axisQuery.faceA
        b3BuildFaceAContact(&manifold, capacity, hullA, hullB, transformBtoA, faceQuery, &cache)
        return

    // This case is for testing
    case b3_manualFaceAxisB:
        let axisQuery = b3ComputeSeparatingAxisAtWidth(hullA, hullB, transformBtoA, false, simdWidth)
        let faceQuery = axisQuery.faceB
        b3BuildFaceBContact(&manifold, capacity, hullA, hullB, transformBtoA, faceQuery, &cache)
        return

    // This case is for testing
    case b3_manualEdgePairAxis:
        let axisQuery = b3ComputeSeparatingAxisAtWidth(hullA, hullB, transformBtoA, false, simdWidth)
        let edgeQuery = axisQuery.edge
        if edgeQuery.indexA != B3_NULL_INDEX {
            b3BuildEdgeContact(&manifold, hullA, hullB, transformBtoA, edgeQuery, &cache)
        }
        return

    default:
        B3_ASSERT(false)
    }

    manifold.pointCount = 0
    cache = b3SATCache()

    let axisQuery = b3ComputeSeparatingAxisAtWidth(hullA, hullB, transformBtoA, true, simdWidth)

    if axisQuery.separatedFeature != b3_invalidAxis {
        // We found a separating axis
        cache.type = UInt8(truncatingIfNeeded: axisQuery.separatedFeature.rawValue)

        if axisQuery.separatedFeature == b3_faceAxisA {
            B3_VALIDATE(axisQuery.faceA.separation > speculativeDistance)
            cache.separation = axisQuery.faceA.separation
            cache.indexA = UInt8(truncatingIfNeeded: axisQuery.faceA.indexA)
            cache.indexB = UInt8(truncatingIfNeeded: axisQuery.faceA.indexB)
        } else if axisQuery.separatedFeature == b3_faceAxisB {
            B3_VALIDATE(axisQuery.faceB.separation > speculativeDistance)
            cache.separation = axisQuery.faceB.separation
            cache.indexA = UInt8(truncatingIfNeeded: axisQuery.faceB.indexA)
            cache.indexB = UInt8(truncatingIfNeeded: axisQuery.faceB.indexB)
        } else {
            B3_ASSERT(axisQuery.separatedFeature == b3_edgePairAxis)
            B3_VALIDATE(axisQuery.edge.separation > speculativeDistance)
            cache.separation = axisQuery.edge.separation
            cache.indexA = UInt8(truncatingIfNeeded: axisQuery.edge.indexA)
            cache.indexB = UInt8(truncatingIfNeeded: axisQuery.edge.indexB)
        }
        return
    }

    B3_VALIDATE(
        axisQuery.faceA.separation <= speculativeDistance || axisQuery.faceB.separation <= speculativeDistance
            || axisQuery.edge.separation <= speculativeDistance
    )

    if axisQuery.faceA.separation > axisQuery.faceB.separation {
        let faceQuery = axisQuery.faceA
        B3_VALIDATE(0 <= faceQuery.indexA && faceQuery.indexA < hullA.pointee.faceCount)
        B3_VALIDATE(0 <= faceQuery.indexB && faceQuery.indexB < hullB.pointee.vertexCount)

        // Face contact A
        b3BuildFaceAContact(&manifold, capacity, hullA, hullB, transformBtoA, faceQuery, &cache)

        B3_VALIDATE(Int32(cache.indexA) < hullA.pointee.faceCount)
        B3_VALIDATE(Int32(cache.indexB) < hullB.pointee.vertexCount)
    } else {
        let faceQuery = axisQuery.faceB
        B3_VALIDATE(0 <= faceQuery.indexA && faceQuery.indexA < hullA.pointee.vertexCount)
        B3_VALIDATE(0 <= faceQuery.indexB && faceQuery.indexB < hullB.pointee.faceCount)

        // Face contact B
        b3BuildFaceBContact(&manifold, capacity, hullA, hullB, transformBtoA, faceQuery, &cache)

        B3_VALIDATE(Int32(cache.indexA) < hullA.pointee.vertexCount)
        B3_VALIDATE(Int32(cache.indexB) < hullB.pointee.faceCount)
    }

    let edgeQuery = axisQuery.edge

    if edgeQuery.indexA == B3_NULL_INDEX {
        // There are no valid edge pairs (all edges parallel)
        return
    }

    let faceSeparation = b3MaxFloat(axisQuery.faceA.separation, axisQuery.faceB.separation)
    let clipSeparation = cache.separation
    let edgeTol = linearSlop

    // Face contact can be empty if it is not the axis of maximum separation. It can also
    // be empty in narrow cases in the speculative region. If that case was important then
    // a GJK fallback would be used. So far it doesn't seem important.
    // Create edge contact if face contact fails or edge contact is significantly better.
    if (manifold.pointCount == 0 && edgeQuery.separation > faceSeparation) || edgeQuery.separation > clipSeparation + edgeTol {
        B3_ASSERT(0 <= edgeQuery.indexA && edgeQuery.indexA < hullA.pointee.edgeCount)
        B3_ASSERT(0 <= edgeQuery.indexB && edgeQuery.indexB < hullB.pointee.edgeCount)

        // Edge contact
        var edgePoint = b3LocalManifoldPoint()
        var edgeCache = b3SATCache()
        let edgeManifold = withUnsafeMutablePointer(to: &edgePoint) { edgePointPointer in
            var edgeManifold = b3LocalManifold()
            edgeManifold.points = edgePointPointer
            b3BuildEdgeContact(&edgeManifold, hullA, hullB, transformBtoA, edgeQuery, &edgeCache)
            return edgeManifold
        }

        // It is possible with speculation to have vertex-vertex collision that is missed by SAT,
        // so edge contact yields no points. In that case perhaps the face contact has some points.
        if edgeManifold.pointCount == 1 {
            // Copy edge manifold out, being careful to preserve manifold point buffer.
            let points = manifold.points
            manifold = edgeManifold
            manifold.points = points
            manifold.points![0] = edgePoint
            cache = edgeCache
        }
    }
}

/// Compute the contact manifold between two hulls, with the separating
/// axis test. The SAT cache warm starts it and is updated. Needs a capacity
/// of 4.
public func b3CollideHulls(
    _ manifold: inout b3LocalManifold, _ capacity: Int32, _ hullA: UnsafePointer<b3HullData>, _ hullB: UnsafePointer<b3HullData>,
    _ transformBtoA: b3Transform, _ cache: inout b3SATCache
) {
    b3CollideHullsAtWidth(&manifold, capacity, hullA, hullB, transformBtoA, &cache, b3GetSIMDWidth())
}
