//
//  MeshContact.swift
//  Physics3D
//
//  Box3D's mesh_contact.c: contact manifolds between a mesh or height field
//  and a convex shape, triangle by triangle, with ghost collision handling,
//  clustering and point reduction. SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  `b3RefreshCache`, which keeps a world contact's triangle caches, is here;
//  `b3ComputeMeshManifolds` is in MeshContactCollide.swift.
//  `B3_ENABLE_VALIDATION`'s `b3IsSorted` is compiled out, as in Box3D's
//  default build (`B3_VALIDATE` doesn't evaluate its argument).
//
//  B3_MAX_MANIFOLD_POINTS is 4, so the culling path (`b3CullPoints`,
//  `b3DropInteriorPoints`) is the one ported, not the 2D hull one.
//

let B3_FORCE_GHOST_COLLISIONS: Int32 = 0
let B3_MAX_POINTS_PER_TRIANGLE: Int32 = 32

let B3_INITIAL_TRIANGLE_CAPACITY: Int32 = 512

/// C's context also holds the arena the indices come from; here the arena
/// is passed along with it.
struct b3TriangleQueryContext {
    var indices: UnsafeMutablePointer<Int32>?
    var capacity: Int32
    var count: Int32

    @inline(__always)
    init(indices: UnsafeMutablePointer<Int32>? = nil, capacity: Int32 = 0, count: Int32 = 0) {
        self.indices = indices
        self.capacity = capacity
        self.count = count
    }
}

func b3CollectTriangleIndicesCallback(_ triangleIndex: Int32, _ arena: inout b3Arena, _ triangleContext: inout b3TriangleQueryContext) -> Bool {
    if triangleContext.count == triangleContext.capacity {
        let capacity = 2 * triangleContext.capacity
        let indices = b3Bump(&arena, capacity, Int32.self)!
        indices.update(from: triangleContext.indices!, count: Int(triangleContext.count))
        triangleContext.indices = indices
        triangleContext.capacity = capacity
    }

    triangleContext.indices![Int(triangleContext.count)] = triangleIndex
    triangleContext.count += 1
    return true
}

func b3RefreshCache(
    _ contact: UnsafeMutablePointer<b3Contact>, _ shapeA: UnsafePointer<b3Shape>, _ xfA: b3WorldTransform, _ bounds: b3AABB,
    _ arena: b3Arena
) {
    var arena = arena

    B3_ASSERT(shapeA.pointee.type == b3_meshShape || shapeA.pointee.type == b3_heightShape)

    let meshContact = contact.meshContact

    // If the dynamic body didn't move out of the cached query bounds we are done!
    if b3AABB_Contains(meshContact.pointee.queryBounds, bounds) {
        if shapeA.pointee.type == b3_meshShape {
            for i in 0 ..< Int(meshContact.pointee.triangleCache.count) {
                B3_ASSERT(
                    0 <= meshContact.pointee.triangleCache.data![i].triangleIndex
                        && meshContact.pointee.triangleCache.data![i].triangleIndex < shapeA.pointee.mesh.data!.pointee.triangleCount
                )
            }
        }

        return
    }

    // Enlarge to the query bounds to absorb small movement
    let radius = B3_MAX_AABB_MARGIN + B3_SPECULATIVE_DISTANCE
    let `extension` = b3Vec3(x: radius, y: radius, z: radius)
    meshContact.pointee.queryBounds.lowerBound = b3Sub(bounds.lowerBound, `extension`)
    meshContact.pointee.queryBounds.upperBound = b3Add(bounds.upperBound, `extension`)

    // Query triangles
    var queryContext = b3TriangleQueryContext(
        indices: b3Bump(&arena, B3_INITIAL_TRIANGLE_CAPACITY, Int32.self), capacity: B3_INITIAL_TRIANGLE_CAPACITY, count: 0
    )

    // Bounds are in world space. Convert to the local mesh frame. The broadphase bounds are float,
    // so the demoted mesh transform is the matching float world frame (exact in float mode).
    let meshTransform = b3ToRelativeTransform(xfA, b3Pos_zero)
    let localBounds = b3AABB_Transform(b3InvertTransform(meshTransform), meshContact.pointee.queryBounds)
    if shapeA.pointee.type == b3_meshShape {
        b3QueryMesh(shapeA.pointee.mesh, localBounds) { _, _, _, triangleIndex in
            b3CollectTriangleIndicesCallback(triangleIndex, &arena, &queryContext)
        }
    } else {
        B3_ASSERT(shapeA.pointee.type == b3_heightShape)
        b3QueryHeightField(shapeA.pointee.heightField!, localBounds) { _, _, _, triangleIndex in
            b3CollectTriangleIndicesCallback(triangleIndex, &arena, &queryContext)
        }
    }

    let triangleIndices = queryContext.indices!
    let triangleCount = queryContext.count

    // Triangle indices must be sorted to match caches.
    // B3_VALIDATE( b3IsSorted( triangleIndices, triangleCount ) )

    // Create new contact cache and match with old one
    let contactCache = b3Bump(&arena, triangleCount, b3ContactCache.self)

    var index2: Int32 = 0
    for index1 in 0 ..< Int(triangleCount) {
        contactCache![index1] = b3ContactCache()

        while index2 < meshContact.pointee.triangleCache.count
            && meshContact.pointee.triangleCache.data![Int(index2)].triangleIndex < triangleIndices[index1]
        {
            index2 += 1
        }

        if index2 < meshContact.pointee.triangleCache.count
            && meshContact.pointee.triangleCache.data![Int(index2)].triangleIndex == triangleIndices[index1]
        {
            contactCache![index1] = meshContact.pointee.triangleCache.data![Int(index2)].cache
        }
    }

    // Save new cache
    b3Array_Resize(&meshContact.pointee.triangleCache, triangleCount)
    for i in 0 ..< Int(triangleCount) {
        meshContact.pointee.triangleCache.data![i] = b3TriangleCache(triangleIndex: triangleIndices[i], cache: contactCache![i])

        if shapeA.pointee.type == b3_meshShape {
            B3_ASSERT(
                0 <= meshContact.pointee.triangleCache.data![i].triangleIndex
                    && meshContact.pointee.triangleCache.data![i].triangleIndex < shapeA.pointee.mesh.data!.pointee.triangleCount
            )
        }
    }
}

// MARK: Point culling (B3_MAX_MANIFOLD_POINTS == 4)

// Returns true if (score, separation) should replace (bestScore, bestSeparation).
@inline(__always)
func b3IsBetterCullCandidate(_ score: Float, _ separation: Float, _ bestScore: Float, _ bestSeparation: Float, _ scoreTol: Float, _ separationTol: Float) -> Bool {
    if score > bestScore + scoreTol {
        return true
    }
    if score < bestScore - scoreTol {
        return false
    }

    // Break the tie using separation
    return separation < bestSeparation - separationTol
}

// Find the farthest point from the base point.
func b3FindFarthestCullPoint(_ points: UnsafePointer<b3Point2D>, _ count: Int32, _ index: Int32, _ scoreTol: Float, _ separationTol: Float) -> Int32 {
    let origin = points[Int(index)].p
    var bestScore: Float = 0.0
    var bestSeparation = FLT_MAX
    var bestIndex = B3_NULL_INDEX
    for i in 0 ..< count {
        if i == index {
            continue
        }

        let score = b3DistanceSquared2(origin, points[Int(i)].p)
        if b3IsBetterCullCandidate(score, points[Int(i)].separation, bestScore, bestSeparation, scoreTol, separationTol) {
            bestIndex = i
            bestScore = score
            bestSeparation = points[Int(i)].separation
        }
    }

    return bestIndex
}

func b3CullPoints(_ points: UnsafeMutablePointer<b3Point2D>, _ count: Int32, _ sweep: Bool) -> Int32 {
    if count <= 1 {
        return count
    }

    let tol: Float = 0.25 * B3_LINEAR_SLOP
    let tolSqr = tol * tol
    let separationTol = B3_LINEAR_SLOP

    var finalPoints = FixedArray4(repeating: b3Point2D())

    var bestScore: Float = 0.0
    var bestSeparation = FLT_MAX
    var bestIndex1 = B3_NULL_INDEX
    var bestIndex2 = B3_NULL_INDEX

    if sweep {
        // Arbitrary search direction.
        let axis = b3Vec2(x: 0.92106099, y: 0.38941834)
        var startIndex: Int32 = 0
        var startScore = b3Dot2(axis, points[0].p)
        var startSeparation = points[0].separation
        for i in 1 ..< count {
            let score = b3Dot2(axis, points[Int(i)].p)
            if b3IsBetterCullCandidate(score, points[Int(i)].separation, startScore, startSeparation, tol, separationTol) {
                startIndex = i
                startScore = score
                startSeparation = points[Int(i)].separation
            }
        }

        bestIndex1 = b3FindFarthestCullPoint(points, count, startIndex, tolSqr, separationTol)
        B3_ASSERT(bestIndex1 != B3_NULL_INDEX)
        bestIndex2 = b3FindFarthestCullPoint(points, count, bestIndex1, tolSqr, separationTol)
        B3_ASSERT(bestIndex2 != B3_NULL_INDEX)
        bestScore = b3DistanceSquared2(points[Int(bestIndex1)].p, points[Int(bestIndex2)].p)
    } else {
        // Step 1: the two points with the largest distance, ties broken by deepest combined separation
        for i in 0 ..< count {
            let p1 = points[Int(i)].p
            var j = i + 1
            while j < count {
                let score = b3DistanceSquared2(p1, points[Int(j)].p)
                // Separation sum heuristic
                let separation = points[Int(i)].separation + points[Int(j)].separation

                if b3IsBetterCullCandidate(score, separation, bestScore, bestSeparation, tolSqr, separationTol) {
                    bestIndex1 = i
                    bestIndex2 = j
                    bestScore = score
                    bestSeparation = separation
                }
                j += 1
            }
        }
    }

    if bestScore < tolSqr {
        // Choose deepest point
        var deepestIndex = 0
        for i in 1 ..< Int(count) {
            if points[i].separation < points[deepestIndex].separation {
                deepestIndex = i
            }
        }

        if deepestIndex != 0 {
            points[0] = points[deepestIndex]
        }
        return 1
    }

    finalPoints[0] = points[Int(bestIndex1)]
    finalPoints[1] = points[Int(bestIndex2)]

    if count == 2 {
        points[0] = finalPoints[0]
        points[1] = finalPoints[1]
        return 2
    }

    // First anchor point
    let a = finalPoints[0].p

    // Second anchor point
    var b = finalPoints[1].p
    var ba = b3Sub2(b, a)
    // float length = b3Length2( ba );
    // float areaTol = tol * length;

    // Step 2: find the point with the maximum triangular area, ties broken by deepest separation
    bestScore = 0.0
    bestSeparation = FLT_MAX
    var bestIndex3 = B3_NULL_INDEX
    var bestSignedArea: Float = 0.0
    for i in 0 ..< count {
        // Skip best points 1 and 2 rather than culling them. This preserves order under octogon culling.
        if i == bestIndex1 || i == bestIndex2 {
            continue
        }

        let p = points[Int(i)].p
        let signedArea = b3Cross2(ba, b3Sub2(p, a))
        let score = b3AbsFloat(signedArea)

        if b3IsBetterCullCandidate(score, points[Int(i)].separation, bestScore, bestSeparation, tolSqr, separationTol) {
            bestSignedArea = signedArea
            bestScore = score
            bestSeparation = points[Int(i)].separation
            bestIndex3 = i
        }
    }

    if bestIndex3 == B3_NULL_INDEX {
        // All points collinear
        points[0] = finalPoints[0]
        points[1] = finalPoints[1]
        return 2
    }

    // Store best point
    finalPoints[2] = points[Int(bestIndex3)]

    if count == 3 {
        points[0] = finalPoints[0]
        points[1] = finalPoints[1]
        points[2] = finalPoints[2]
        return 3
    }

    // Step 4: get the point that adds the most area outside the current triangle

    // Third anchor
    var c = finalPoints[2].p

    // Ensure CCW ordering
    if bestSignedArea < 0.0 {
        B3_SWAP(&b, &c)
        ba = b3Sub2(b, a)
    }

    let cb = b3Sub2(c, b)
    let ac = b3Sub2(a, c)

    bestScore = 0.0
    bestSeparation = FLT_MAX
    var bestIndex4 = B3_NULL_INDEX
    for i in 0 ..< count {
        if i == bestIndex1 || i == bestIndex2 || i == bestIndex3 {
            continue
        }

        let p = points[Int(i)].p
        let u1 = b3Cross2(b3Sub2(p, a), ba)
        let u2 = b3Cross2(b3Sub2(p, b), cb)
        let u3 = b3Cross2(b3Sub2(p, c), ac)
        let score = b3MaxFloat(u1, b3MaxFloat(u2, u3))

        // Use the area tolerance for collinear points and hysteresis
        if b3IsBetterCullCandidate(score, points[Int(i)].separation, bestScore, bestSeparation, tolSqr, separationTol) {
            bestScore = score
            bestSeparation = points[Int(i)].separation
            bestIndex4 = i
        }
    }

    if bestIndex4 == B3_NULL_INDEX {
        // No additional area
        points[0] = finalPoints[0]
        points[1] = finalPoints[1]
        points[2] = finalPoints[2]
        return 3
    }

    // Store best point
    finalPoints[3] = points[Int(bestIndex4)]

    // Full quad
    points[0] = finalPoints[0]
    points[1] = finalPoints[1]
    points[2] = finalPoints[2]
    points[3] = finalPoints[3]
    return 4
}

// Above this point count it is worth culling interior points prior to the regular culling algorithm.
let B3_CULL_FILTER_THRESHOLD: Int32 = 64

// If the cull filter leaves this many points then fallback to a linear tests for the first to points.
let B3_CULL_SWEEP_THRESHOLD: Int32 = 256

// Drop interior points before computing the farthest two points. This is faster than brute-force O(N^2).
func b3DropInteriorPoints(_ points: UnsafeMutablePointer<b3Point2D>, _ count: Int32, _ margin: Float) -> Int32 {
    var extremes = FixedArray8<Int32>(repeating: 0)
    let p0 = points[0].p
    var bests = FixedArray8<Float>(repeating: 0)
    bests[0] = p0.x
    bests[1] = p0.x + p0.y
    bests[2] = p0.y
    bests[3] = p0.y - p0.x
    bests[4] = -p0.x
    bests[5] = -p0.x - p0.y
    bests[6] = -p0.y
    bests[7] = p0.x - p0.y

    // Find the maximum offsets in the octogon.
    for i in 1 ..< count {
        let p = points[Int(i)].p
        var values = FixedArray8<Float>(repeating: 0)
        values[0] = p.x
        values[1] = p.x + p.y
        values[2] = p.y
        values[3] = p.y - p.x
        values[4] = -p.x
        values[5] = -p.x - p.y
        values[6] = -p.y
        values[7] = p.x - p.y
        for k in 0 ..< 8 {
            if values[k] > bests[k] {
                bests[k] = values[k]
                extremes[k] = i
            }
        }
    }

    // Build 8 planes as an approximate convex hull for culling.
    var normals = FixedArray8(repeating: b3Vec2())
    var offsets = FixedArray8<Float>(repeating: 0)
    var edgeCount = 0
    for k in 0 ..< 8 {
        let a = points[Int(extremes[k])].p
        let b = points[Int(extremes[(k + 1) & 7])].p
        let normal = b3Vec2(x: a.y - b.y, y: b.x - a.x)
        let length = b3Length2(normal)
        if length == 0.0 {
            continue
        }

        normals[edgeCount] = normal
        offsets[edgeCount] = b3Dot2(normal, a) + margin * length
        edgeCount += 1
    }

    if edgeCount < 3 {
        return count
    }

    // Cull points.
    var keptCount = 0
    for i in 0 ..< Int(count) {
        let p = points[i].p
        var interior = true
        for k in 0 ..< edgeCount {
            if b3Dot2(normals[k], p) <= offsets[k] {
                interior = false
                break
            }
        }

        if interior == false {
            points[keptCount] = points[i]
            keptCount += 1
        }
    }

    return Int32(keptCount)
}

// Fallback if culling leads to all points separated. Rare.
func b3KeepDeepestPoint(
    _ kept: UnsafeMutablePointer<b3Point2D>, _ keptCount: Int32, _ points: UnsafePointer<b3LocalManifoldPoint>, _ count: Int32,
    _ origin: b3Vec3, _ u: b3Vec3, _ v: b3Vec3
) {
    var deepest: Int32 = 0
    for i in 1 ..< max(count, 1) {
        if points[Int(i)].separation < points[Int(deepest)].separation {
            deepest = i
        }
    }

    var keptSeparation = FLT_MAX
    for i in 0 ..< Int(max(keptCount, 0)) {
        if kept[i].originalIndex == deepest {
            return
        }

        keptSeparation = b3MinFloat(keptSeparation, points[Int(kept[i].originalIndex)].separation)
    }

    let separation = points[Int(deepest)].separation
    if separation <= 0.0 || separation >= keptSeparation - B3_LINEAR_SLOP {
        return
    }

    var replaceIndex = 0
    var bestArea: Float = -1.0
    for candidate in 0 ..< Int(keptCount) {
        var ring = FixedArray4(repeating: b3Vec2())
        var ringCount = 0
        for i in 0 ..< Int(keptCount) {
            let index = i == candidate ? deepest : kept[i].originalIndex
            let d = b3Sub(points[Int(index)].point, origin)
            ring[ringCount] = b3Vec2(x: b3Dot(d, u), y: b3Dot(d, v))
            ringCount += 1
        }

        var area: Float = 0.0
        for i in 0 ..< ringCount {
            var j = i + 1
            while j < ringCount {
                var k = j + 1
                while k < ringCount {
                    let signedArea = b3Cross2(b3Sub2(ring[j], ring[i]), b3Sub2(ring[k], ring[i]))
                    area = b3MaxFloat(area, b3AbsFloat(signedArea))
                    k += 1
                }
                j += 1
            }
        }

        if area > bestArea {
            bestArea = area
            replaceIndex = candidate
        }
    }

    kept[replaceIndex].originalIndex = deepest
}

/// C takes the arena by value, so its bumps are undone on return.
func b3ReduceCluster(_ points: UnsafeMutablePointer<b3LocalManifoldPoint>, _ count1: Int32, _ normal: b3Vec3, _ arena: b3Arena) -> Int32 {
    var arena = arena
    let targetCount: Int32 = 1
    if count1 <= targetCount {
        return count1
    }

    let pts = b3Bump(&arena, count1, b3Point2D.self)!
    let u = b3Perp(normal)
    let v = b3Cross(normal, u)
    let origin = points[0].point

    for i in 0 ..< Int(count1) {
        let d = b3Sub(points[i].point, origin)
        pts[i].p = b3Vec2(x: b3Dot(d, u), y: b3Dot(d, v))
        pts[i].separation = points[i].separation
        pts[i].originalIndex = Int32(i)
    }

    let hull = pts
    var count2: Int32
    if count1 <= B3_CULL_FILTER_THRESHOLD {
        count2 = b3CullPoints(pts, count1, false)
    } else {
        // Many points. Reduce point count using bounding octogon.
        let keptCount = b3DropInteriorPoints(pts, count1, 0.25 * B3_LINEAR_SLOP)
        count2 = b3CullPoints(pts, keptCount, keptCount > B3_CULL_SWEEP_THRESHOLD)
    }
    B3_ASSERT(count2 <= B3_MAX_MANIFOLD_POINTS)

    b3KeepDeepestPoint(hull, count2, points, count1, origin, u, v)

    var finalPoints = FixedArray4(repeating: b3LocalManifoldPoint())
    for i in 0 ..< Int(count2) {
        let index = hull[i].originalIndex
        B3_ASSERT(0 <= index && index < count1)
        finalPoints[i] = points[Int(index)]
    }

    for i in 0 ..< Int(count2) {
        points[i] = finalPoints[i]
    }
    return count2
}

struct b3Cluster {
    var manifoldNormal: b3Vec3
    var triangleNormal: b3Vec3
    var points: UnsafeMutablePointer<b3LocalManifoldPoint>?
    var pointCapacity: Int32
    var pointCount: Int32

    @inline(__always)
    init(manifoldNormal: b3Vec3 = b3Vec3(), triangleNormal: b3Vec3 = b3Vec3(), points: UnsafeMutablePointer<b3LocalManifoldPoint>? = nil, pointCapacity: Int32 = 0, pointCount: Int32 = 0) {
        self.manifoldNormal = manifoldNormal
        self.triangleNormal = triangleNormal
        self.points = points
        self.pointCapacity = pointCapacity
        self.pointCount = pointCount
    }
}

struct b3NeighborResult: RawRepresentable, Equatable, Sendable {
    var rawValue: UInt32

    @inline(__always)
    init(rawValue: UInt32) {
        self.rawValue = rawValue
    }
}

// Admit for flat edges.
let b3_neighborAdmit = b3NeighborResult(rawValue: 0)
// Skip for convex edges.
let b3_neighborSkip = b3NeighborResult(rawValue: 1)
// Snap for concave edges.
let b3_neighborSnap = b3NeighborResult(rawValue: 2)
// Drop for a cliff.
let b3_neighborDrop = b3NeighborResult(rawValue: 3)

// 1.0027 degrees
let B3_NEIGHBOR_TOLERANCE: Float = 0.0175

// MARK: Neighbors

// Cross product of triangle edge with neighbor triangle normal. A vector pointing away from the edge
// in the neighbor triangle plane towards its center.
// tangent = cross(e, n)
func b3GetNeighborTangent(
    _ shape: b3Shape, _ triangleIndex: Int32, _ vertices: UnsafePointer<b3Vec3>, _ meshToLocal: b3Matrix3, _ edgeIndex: Int32,
    _ tangent: inout b3Vec3
) -> Bool {
    var neighborNormal = b3Vec3()

    let haveNeighbor = b3GetNeighborNormal(shape, triangleIndex, edgeIndex, &neighborNormal)
    if haveNeighbor == false {
        // Cliff edge axis along negative triangle normal.
        tangent = b3Neg(b3MakeNormalFromPoints(vertices[0], vertices[1], vertices[2]))
        return false
    }

    neighborNormal = b3MulMV(meshToLocal, neighborNormal)
    let edge = b3Normalize(b3Sub(vertices[Int((edgeIndex + 1) % 3)], vertices[Int(edgeIndex)]))
    tangent = b3Cross(edge, neighborNormal)
    return true
}

// Is the normal in the vertex Voronoi region?
func b3IsInVertexRegion(_ vertices: UnsafePointer<b3Vec3>, _ vertexIndex: Int32, _ normal: b3Vec3) -> Bool {
    let vertex = vertices[Int(vertexIndex)]
    let next = vertices[vertexIndex < 2 ? Int(vertexIndex) + 1 : 0]
    let previous = vertices[vertexIndex > 0 ? Int(vertexIndex) - 1 : 2]
    let e1 = b3Sub(next, vertex)
    let e2 = b3Sub(previous, vertex)
    return b3Dot(normal, e1) <= 0.0 && b3Dot(normal, e2) <= 0.0
}

// This is used to avoid ghost collisions at vertices. It is called rarely.
// trees25 : 2.6%
// mesh_drop : 0.04%
func b3IsInVertexCone(_ shape: b3Shape, _ triangleIndex: Int32, _ vertexIndex: Int32, _ meshToLocal: b3Matrix3, _ normal: b3Vec3) -> Bool {
    let meshNormal = b3MulMV(b3Transpose(meshToLocal), normal)
    let tolerance = B3_NEIGHBOR_TOLERANCE

    if shape.type == b3_meshShape {
        return b3IsInMeshVertexRing(shape.mesh, triangleIndex, vertexIndex, meshNormal, tolerance)
    }

    B3_ASSERT(shape.type == b3_heightShape)
    let toleranceSquared = tolerance * tolerance

    let heightField = shape.heightField!
    let triangle = b3GetHeightFieldTriangle(heightField, triangleIndex)
    let indices = (triangle.i1, triangle.i2, triangle.i3)
    let vertex = vertexIndex == 0 ? indices.0 : (vertexIndex == 1 ? indices.1 : indices.2)

    var fanTriangles = FixedArray6<Int32>(repeating: 0)
    let fanCount = fanTriangles.withUnsafeMutableBufferPointer { b3GetHeightFieldVertexTriangles(heightField, vertex, $0.baseAddress!) }

    for i in 0 ..< Int(fanCount) {
        let fanIndex = fanTriangles[i]
        let fan = b3GetHeightFieldTriangle(heightField, fanIndex)
        let fanIndices = (fan.i1, fan.i2, fan.i3)
        let k = fanIndices.0 == vertex ? 0 : (fanIndices.1 == vertex ? 1 : 2)
        B3_ASSERT((k == 0 ? fanIndices.0 : (k == 1 ? fanIndices.1 : fanIndices.2)) == vertex)

        let next = k < 2 ? k + 1 : 0
        let previous = k > 0 ? k - 1 : 2
        let edges = (b3Sub(fan.vertices[next], fan.vertices[k]), b3Sub(fan.vertices[previous], fan.vertices[k]))
        let edgeIndices = (Int32(k), Int32(previous))

        for j in 0 ..< 2 {
            let edge = j == 0 ? edges.0 : edges.1
            let lean = b3Dot(meshNormal, edge)
            if lean > 0.0 && lean * lean > toleranceSquared * b3LengthSquared(edge) {
                return false
            }

            var neighborNormal = b3Vec3()
            if b3GetNeighborNormal(shape, fanIndex, j == 0 ? edgeIndices.0 : edgeIndices.1, &neighborNormal) == false {
                // Cliff at boundary or hole.
                let fanNormal = b3MakeNormalFromPoints(fan.vertices[0], fan.vertices[1], fan.vertices[2])
                if b3Dot(meshNormal, fanNormal) < -tolerance {
                    return false
                }
            }
        }
    }

    return true
}

// Check the vertex flags to determined if this normal is admissible.
func b3AdmitsVertexNormal(
    _ shape: b3Shape, _ triangleIndex: Int32, _ vertices: UnsafePointer<b3Vec3>, _ vertexIndex: Int32, _ meshToLocal: b3Matrix3,
    _ normal: b3Vec3
) -> Bool {
    if b3IsInVertexRegion(vertices, vertexIndex, normal) == false {
        // Not in the vertex region so this vertex cannot admit the normal.
        return false
    }

    if b3IsConvexVertex(shape, triangleIndex, vertexIndex) == false {
        return false
    }

    return b3IsInVertexCone(shape, triangleIndex, vertexIndex, meshToLocal, normal)
}

// Voronoi test of an edge or vertex normal against the neighbor normals.
func b3TestNeighbors(
    _ shape: b3Shape, _ triangleIndex: Int32, _ vertices: UnsafePointer<b3Vec3>, _ meshToLocal: b3Matrix3, _ feature: b3TriangleFeature,
    _ candidateNormal: b3Vec3, _ ownerEdge: inout Int32
) -> b3NeighborResult {
    ownerEdge = B3_NULL_INDEX

    var edges = FixedArray2<Int32>(repeating: 0)
    var edgeCount = 1
    var vertexIndex = B3_NULL_INDEX

    switch feature {
    case b3_featureEdge1:
        edges[0] = 0

    case b3_featureEdge2:
        edges[0] = 1

    case b3_featureEdge3:
        edges[0] = 2

    case b3_featureVertex1:
        edges[0] = 0
        edges[1] = 2
        edgeCount = 2
        vertexIndex = 0

    case b3_featureVertex2:
        edges[0] = 0
        edges[1] = 1
        edgeCount = 2
        vertexIndex = 1

    case b3_featureVertex3:
        edges[0] = 1
        edges[1] = 2
        edgeCount = 2
        vertexIndex = 2

    default:
        return b3_neighborAdmit
    }

    let triangleNormal = b3MakeNormalFromPoints(vertices[0], vertices[1], vertices[2])
    let tolerance = B3_NEIGHBOR_TOLERANCE
    var admit = true
    var convex = false

    for i in 0 ..< edgeCount {
        // neighborTangent = cross(edgeAxis, neighborTriangleNormal)
        var neighborTangent = b3Vec3()
        let haveNeighbor = b3GetNeighborTangent(shape, triangleIndex, vertices, meshToLocal, edges[i], &neighborTangent)

        // Does the candidate normal lean into the neighbor's face region?
        let admitted = b3Dot(candidateNormal, neighborTangent) <= tolerance
        if admitted == false && haveNeighbor && ownerEdge == B3_NULL_INDEX {
            ownerEdge = edges[i]
        }

        admit = admit && admitted

        // Convex if at least one edge is convex.
        convex = convex || b3Dot(triangleNormal, neighborTangent) < -tolerance
    }

    if admit {
        if vertexIndex == B3_NULL_INDEX || b3IsInVertexCone(shape, triangleIndex, vertexIndex, meshToLocal, candidateNormal) {
            return b3_neighborAdmit
        }

        let inVertexRegion = b3IsInVertexRegion(vertices, vertexIndex, candidateNormal)
        return inVertexRegion ? b3_neighborSkip : b3_neighborSnap
    }

    // Check vertex area first to avoid a saddle tunnel.
    if vertexIndex != B3_NULL_INDEX && b3IsInVertexRegion(vertices, vertexIndex, candidateNormal)
        && b3IsInVertexCone(shape, triangleIndex, vertexIndex, meshToLocal, candidateNormal)
    {
        return b3_neighborAdmit
    }

    if convex {
        // Edge is convex. Drop for a cliff with no deep consideration.
        return ownerEdge == B3_NULL_INDEX ? b3_neighborDrop : b3_neighborSkip
    }

    return b3_neighborSnap
}

// Classify a clipped hull point relative to the triangle features. ORs into the vertex and edge masks.
// Returns false if the point isn't close to an edge or vertex.
func b3ClassifyHullFacePoint(
    _ vertices: UnsafePointer<b3Vec3>, _ triangleNormal: b3Vec3, _ point: b3Vec3, _ pair: b3FeaturePair, _ vertexMask: inout Int32,
    _ edgeMask: inout Int32
) -> Bool {
    B3_ASSERT(pair.owner1 != pair.owner2 || pair.index1 != pair.index2)

    let linearSlop = B3_LINEAR_SLOP
    let shapeA = UInt8(truncatingIfNeeded: b3_featureShapeA.rawValue)

    var edges = FixedArray3<Int32>(repeating: 0)
    var edgeCount = 0
    if pair.owner1 == shapeA {
        edges[edgeCount] = Int32(pair.index1)
        edgeCount += 1
    }

    if pair.owner2 == shapeA && (edgeCount == 0 || Int32(pair.index2) != edges[0]) {
        edges[edgeCount] = Int32(pair.index2)
        edgeCount += 1
    }

    if edgeCount == 0 {
        // Close to an edge?
        for i in 0 ..< 3 {
            let vertex = vertices[i]
            let edge = b3Normalize(b3Sub(vertices[i < 2 ? i + 1 : 0], vertex))
            let inwardTangent = b3Cross(triangleNormal, edge)
            if b3Dot(inwardTangent, b3Sub(point, vertex)) <= linearSlop {
                edges[edgeCount] = Int32(i)
                edgeCount += 1
            }
        }
    }

    if edgeCount == 0 || edgeCount == 3 {
        // Not close to any triangle edge or triangle is very small.
        return false
    }

    if edgeCount == 2 {
        // Close to two edges, mask the shared vertex.
        let a = edges[0]
        let b = edges[1]
        let vertex = (a < 2 ? a + 1 : 0) == b ? b : a
        vertexMask |= 1 << vertex
        return true
    }

    B3_ASSERT(edgeCount == 1)

    // Close to only one edge. Determine if it should be classified as a vertex or edge point.
    let edge = edges[0]
    let next = edge < 2 ? edge + 1 : 0
    if b3DistanceSquared(point, vertices[Int(edge)]) <= linearSlop * linearSlop {
        vertexMask |= 1 << edge
    } else if b3DistanceSquared(point, vertices[Int(next)]) <= linearSlop * linearSlop {
        vertexMask |= 1 << next
    } else {
        edgeMask |= 1 << edge
    }

    return true
}

@inline(__always)
func b3IsSubset(_ mask: Int32, _ allowed: Int32) -> Bool {
    (mask & ~allowed) == 0
}

@inline(__always)
private func b3VertexFeature(_ index: Int32) -> b3TriangleFeature {
    switch index {
    case 0: return b3_featureVertex1
    case 1: return b3_featureVertex2
    default: return b3_featureVertex3
    }
}

@inline(__always)
private func b3EdgeFeature(_ index: Int32) -> b3TriangleFeature {
    switch index {
    case 0: return b3_featureEdge1
    case 1: return b3_featureEdge2
    default: return b3_featureEdge3
    }
}

// Voronoi test of neighbors based on deepest point.
// Ghost collisions arise when the chose manifold normal does not align with what GJK would give with slight separation.
// A non-ghosting normal must be within the Voronoi regions the triangles face, edges, and vertices. However, even
// normals within the Voronoi regions can ghost. So we use the deepest point as a proxy for what GJK would yield with
// slight separation.
func b3TestHullFaceNeighbors(
    _ shape: b3Shape, _ triangleIndex: Int32, _ vertices: UnsafePointer<b3Vec3>, _ meshToLocal: b3Matrix3, _ manifold: b3LocalManifold,
    _ nearFeature: inout b3TriangleFeature
) -> b3NeighborResult {
    nearFeature = b3_featureNone
    let normal = manifold.normal
    let triangleNormal = b3MakeNormalFromPoints(vertices[0], vertices[1], vertices[2])
    let tolerance = B3_NEIGHBOR_TOLERANCE
    let cosAngle = b3Dot(normal, triangleNormal)
    if cosAngle > 0.0 && cosAngle * cosAngle >= 1.0 - tolerance * tolerance {
        // Face normal (flipped to point from A to B) is parallel to triangle normal.
        return b3_neighborAdmit
    }

    let points = manifold.points!
    var minSeparation = points[0].separation
    for i in 1 ..< max(Int(manifold.pointCount), 1) {
        minSeparation = b3MinFloat(minSeparation, points[i].separation)
    }

    // Determine if the overlapped points are on the triangle face or boundary. Classify
    // considering all points within slop of deepest point.
    let depthLimit = minSeparation + B3_LINEAR_SLOP
    var vertexMask: Int32 = 0
    var edgeMask: Int32 = 0
    var onFace = false
    for i in 0 ..< Int(max(manifold.pointCount, 0)) {
        let manifoldPoint = points[i]
        if manifoldPoint.separation > depthLimit {
            continue
        }

        // Clip points were moved onto the hull face, step back along the normal to the triangle.
        let point = b3MulSub(manifoldPoint.point, manifoldPoint.separation, normal)
        let onBoundary = b3ClassifyHullFacePoint(vertices, triangleNormal, point, manifoldPoint.pair, &vertexMask, &edgeMask)

        onFace = onFace || onBoundary == false
    }

    // If the hull overlaps this triangle then determine if a deepest point is close to a vertex.
    if minSeparation < 0.0 {
        for i: Int32 in 0 ..< 3 {
            if (vertexMask & (1 << i)) == 0 {
                continue
            }

            let admit = b3AdmitsVertexNormal(shape, triangleIndex, vertices, i, meshToLocal, normal)
            if admit {
                // This vertex tentatively accepts the normal.
                nearFeature = b3VertexFeature(i)
                return b3_neighborAdmit
            }
        }
    }

    if onFace {
        // A tilted hull face over the triangle interior, the triangle face owns the normal.
        return b3_neighborSnap
    }

    B3_ASSERT(edgeMask != 0 || vertexMask != 0)

    var feature = b3_featureNone
    var edges = FixedArray2<Int32>(repeating: 0)
    var edgeCount = 0

    // Is the contact point close to only one vertex?
    if edgeMask == 0 && vertexMask != 0 && (vertexMask & (vertexMask - 1)) == 0 {
        let vertex: Int32 = vertexMask == 1 ? 0 : (vertexMask == 2 ? 1 : 2)
        feature = b3VertexFeature(vertex)
        edges[0] = vertex
        edges[1] = vertex > 0 ? vertex - 1 : 2
        edgeCount = 2
    } else {
        // Is the contact point close to an edge
        for i: Int32 in 0 ..< 3 {
            let next: Int32 = i < 2 ? i + 1 : 0
            let edgeBit: Int32 = 1 << i
            let vertexBits: Int32 = (1 << i) | (1 << next)

            // Is this edge and its vertices a subset? One mask can be zero and always a subset.
            if b3IsSubset(edgeMask, edgeBit) && b3IsSubset(vertexMask, vertexBits) {
                feature = b3EdgeFeature(i)
                edges[0] = i
                edgeCount = 1
                break
            }
        }
    }

    if feature == b3_featureNone {
        return b3_neighborSnap
    }

    for i in 0 ..< edgeCount {
        let edgeIndex = Int(edges[i])
        let vertex = vertices[edgeIndex]
        let edge = b3Normalize(b3Sub(vertices[edgeIndex < 2 ? edgeIndex + 1 : 0], vertex))
        let inwardTangent = b3Cross(triangleNormal, edge)

        // An edge or vertex normal cone tilts outward from the triangle and an edge cone is perpendicular to the
        // edge, a hull face normal need be neither.
        if b3Dot(normal, inwardTangent) > tolerance {
            return b3_neighborSnap
        }

        if edgeCount == 1 && b3AbsFloat(b3Dot(normal, edge)) > tolerance {
            return b3_neighborSnap
        }
    }

    nearFeature = feature

    // Never skip a hull face, its normal can miss the whole vertex cone so every triangle would
    // skip, the face contact is empty when the hull is off this triangle.
    var ownerEdge: Int32 = 0
    let result = b3TestNeighbors(shape, triangleIndex, vertices, meshToLocal, feature, normal, &ownerEdge)
    return result == b3_neighborSkip || result == b3_neighborDrop ? b3_neighborSnap : result
}

// Special handling if a boundary collision drops all points. Rare.
func b3CollideBoundaryEdge(
    _ manifold: inout b3LocalManifold, _ shapeA: b3Shape, _ triangleIndex: Int32, _ vertices: UnsafePointer<b3Vec3>, _ meshToLocal: b3Matrix3,
    _ hull: UnsafePointer<b3HullData>, _ speculativeDistance: Float
) {
    let linearSlop = B3_LINEAR_SLOP

    var input = b3DistanceInput()
    input.proxyA = b3ShapeProxy(points: vertices, count: 3, radius: 0.0)
    input.proxyB = b3ShapeProxy(points: b3GetHullPoints(hull), count: hull.pointee.vertexCount, radius: 0.0)
    input.transform = b3Transform_identity
    input.useRadii = false
    var simplexCache = b3SimplexCache()
    let output = b3ShapeDistance(input, &simplexCache, nil, 0)

    if output.distance < B3_OVERLAP_SLOP || output.distance > speculativeDistance {
        return
    }

    let tolerance: Float = 0.01 * linearSlop
    var feature = b3_featureNone
    var onBoundary = false
    for i in 0 ..< 3 {
        let a = vertices[i]
        let e = b3Sub(vertices[i < 2 ? i + 1 : 0], a)
        let t = b3ClampFloat(b3Dot(b3Sub(output.pointA, a), e) / b3LengthSquared(e), 0.0, 1.0)
        let closest = b3MulAdd(a, t, e)
        if b3DistanceSquared(closest, output.pointA) >= tolerance * tolerance {
            continue
        }

        var neighborNormal = b3Vec3()
        onBoundary = onBoundary || b3GetNeighborNormal(shapeA, triangleIndex, Int32(i), &neighborNormal) == false

        if b3DistanceSquared(a, output.pointA) < tolerance * tolerance {
            feature = b3VertexFeature(Int32(i))
        } else if b3DistanceSquared(b3Add(a, e), output.pointA) < tolerance * tolerance {
            feature = b3VertexFeature(i < 2 ? Int32(i) + 1 : 0)
        } else if feature == b3_featureNone {
            feature = b3EdgeFeature(Int32(i))
        }
    }

    if onBoundary == false || feature == b3_featureNone {
        return
    }

    var ownerEdge: Int32 = 0
    if b3TestNeighbors(shapeA, triangleIndex, vertices, meshToLocal, feature, output.normal, &ownerEdge) != b3_neighborAdmit {
        return
    }

    let point = manifold.points! + 0
    point.pointee.point = b3Lerp(output.pointA, output.pointB, 0.5)
    point.pointee.separation = output.distance
    point.pointee.pair = b3MakeFeaturePair(b3_featureShapeA, Int32(bitPattern: feature.rawValue), b3_featureShapeA, Int32(bitPattern: feature.rawValue))
    manifold.normal = output.normal
    manifold.pointCount = 1
    manifold.feature = feature
}
