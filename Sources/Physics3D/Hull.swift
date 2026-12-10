//
//  Hull.swift
//  Physics3D
//
//  Box3D's hull.c and hull.h, but for the quickhull builder (HullBuilder.swift)
//  and the 2D hull (Hull2D.swift): hull blobs, the shape makers, box hulls,
//  mass, bounds and ray casts. SPDX-FileCopyrightText: 2026 Erin Catto
//  SPDX-License-Identifier: MIT
//  Dirk Gregorius contributed portions of this code.
//
//  A hull is one `b3Alloc` block laid out byte for byte as C lays it out: a
//  `b3HullData` header and the arrays its byte offsets lead to, with the same
//  padding, zeroed, so the hash and `b3CompareHullData` see the same bytes.
//
//  Elsewhere: `b3OverlapHull`, `b3ShapeCastHull` and `b3CollideMoverAndHull`,
//  which call distance.c, are in HullQueries.swift. The hull map's hash and
//  compare are in Compound.swift, over HashMap.swift's verstable port, with
//  `b3HullMap` and `b3HullMapByteCount`.
//

/// Big enough to handle AVX2.
let B3_HULL_SOA_PADDING: Int32 = 8

@inline(__always)
func b3GetHullSoaStride(_ count: Int32) -> Int32 {
    (count + B3_HULL_SOA_PADDING - 1) & ~(B3_HULL_SOA_PADDING - 1)
}

/// Binds the arrays of a hull blob whose header is written to their types,
/// as the `b3GetHull*` accessors read them.
private func b3BindHullArrays(_ hull: UnsafeMutablePointer<b3HullData>) {
    let raw = UnsafeMutableRawPointer(hull)
    let h = hull.pointee
    let soaVertexCount = Int(b3GetHullSoaStride(h.vertexCount))
    let soaNormalCount = Int(b3GetHullSoaStride(h.faceCount))
    if h.vertexOffset != 0 {
        (raw + Int(h.vertexOffset)).bindMemory(to: b3HullVertex.self, capacity: Int(h.vertexCount))
    }
    if h.pointOffset != 0 {
        (raw + Int(h.pointOffset)).bindMemory(to: b3Vec3.self, capacity: Int(h.vertexCount))
    }
    if h.edgeOffset != 0 {
        (raw + Int(h.edgeOffset)).bindMemory(to: b3HullHalfEdge.self, capacity: Int(h.edgeCount))
    }
    if h.planeOffset != 0 {
        (raw + Int(h.planeOffset)).bindMemory(to: b3Plane.self, capacity: Int(h.faceCount))
    }
    if h.faceOffset != 0 {
        (raw + Int(h.faceOffset)).bindMemory(to: b3HullFace.self, capacity: Int(h.faceCount))
    }
    if h.soaVertexOffset != 0 {
        (raw + Int(h.soaVertexOffset)).bindMemory(to: Float.self, capacity: 3 * soaVertexCount)
    }
    if h.soaNormalOffset != 0 {
        (raw + Int(h.soaNormalOffset)).bindMemory(to: Float.self, capacity: 3 * soaNormalCount)
    }
    if h.edgeCosineOffset != 0 {
        (raw + Int(h.edgeCosineOffset)).bindMemory(to: Float.self, capacity: Int(h.edgeCount / 2))
    }
}

/// A copy of a hull blob of `byteCount` bytes in a new `b3Alloc` block.
private func b3CopyHullBlob(_ hull: UnsafePointer<b3HullData>, _ byteCount: Int32) -> UnsafeMutablePointer<b3HullData> {
    let raw = b3Alloc(Int(byteCount))!
    raw.copyMemory(from: UnsafeRawPointer(hull), byteCount: Int(byteCount))
    let copy = raw.bindMemory(to: b3HullData.self, capacity: 1)
    b3BindHullArrays(copy)
    return copy
}

private func b3GetHullPointsWrite(_ hull: UnsafeMutablePointer<b3HullData>) -> UnsafeMutablePointer<b3Vec3>? {
    if hull.pointee.pointOffset == 0 {
        return nil
    }
    return (UnsafeMutableRawPointer(hull) + Int(hull.pointee.pointOffset)).assumingMemoryBound(to: b3Vec3.self)
}

private func b3GetHullPlanesWrite(_ hull: UnsafeMutablePointer<b3HullData>) -> UnsafeMutablePointer<b3Plane>? {
    if hull.pointee.planeOffset == 0 {
        return nil
    }
    return (UnsafeMutableRawPointer(hull) + Int(hull.pointee.planeOffset)).assumingMemoryBound(to: b3Plane.self)
}

private func b3GetHullVerticesWrite(_ hull: UnsafeMutablePointer<b3HullData>) -> UnsafeMutablePointer<b3HullVertex>? {
    if hull.pointee.vertexOffset == 0 {
        return nil
    }
    return (UnsafeMutableRawPointer(hull) + Int(hull.pointee.vertexOffset)).assumingMemoryBound(to: b3HullVertex.self)
}

private func b3GetHullEdgesWrite(_ hull: UnsafeMutablePointer<b3HullData>) -> UnsafeMutablePointer<b3HullHalfEdge>? {
    if hull.pointee.edgeOffset == 0 {
        return nil
    }
    return (UnsafeMutableRawPointer(hull) + Int(hull.pointee.edgeOffset)).assumingMemoryBound(to: b3HullHalfEdge.self)
}

private func b3GetHullSoaVerticesWrite(_ hull: UnsafeMutablePointer<b3HullData>) -> UnsafeMutablePointer<Float>? {
    if hull.pointee.soaVertexOffset == 0 {
        return nil
    }
    return (UnsafeMutableRawPointer(hull) + Int(hull.pointee.soaVertexOffset)).assumingMemoryBound(to: Float.self)
}

private func b3GetHullSoaNormalsWrite(_ hull: UnsafeMutablePointer<b3HullData>) -> UnsafeMutablePointer<Float>? {
    if hull.pointee.soaNormalOffset == 0 {
        return nil
    }
    return (UnsafeMutableRawPointer(hull) + Int(hull.pointee.soaNormalOffset)).assumingMemoryBound(to: Float.self)
}

private func b3UpdateHullEdgeCosines(_ hull: UnsafeMutablePointer<b3HullData>) {
    let edges = b3GetHullEdges(hull)!
    let planes = b3GetHullPlanes(hull)!
    let cosines = (UnsafeMutableRawPointer(hull) + Int(hull.pointee.edgeCosineOffset)).assumingMemoryBound(to: Float.self)
    let count = Int(hull.pointee.edgeCount / 2)

    for i in 0 ..< count {
        cosines[i] = b3Dot(planes[Int(edges[2 * i].face)].normal, planes[Int(edges[2 * i + 1].face)].normal)
    }
}

func b3FindHullSupportVertex(_ hull: UnsafePointer<b3HullData>, _ direction: b3Vec3) -> Int32 {
    var bestIndex = B3_NULL_INDEX
    var bestDot = -FLT_MAX

    let vertexCount = hull.pointee.vertexCount
    let vx = b3GetHullSoaVertices(hull)!

    let soaVertexCount = Int(b3GetHullSoaStride(vertexCount))
    let vy = vx + soaVertexCount
    let vz = vy + soaVertexCount

    let dx = b3SplatW4(direction.x)
    let dy = b3SplatW4(direction.y)
    let dz = b3SplatW4(direction.z)
    let four = b3SplatW4(4.0)
    var index = b3SetW4(0.0, 1.0, 2.0, 3.0)
    var bestDotW = b3SplatW4(-FLT_MAX)
    var bestIndexW = b3SplatW4(-1.0)

    // Keep this at 4 wide to avoid regressing 4 wide platforms.
    let loopCount = Int((vertexCount + 3) & ~3)
    var i = 0
    while i < loopCount {
        let dot = b3AddW4(b3AddW4(b3MulW4(dx, b3LoadW4(vx + i)), b3MulW4(dy, b3LoadW4(vy + i))), b3MulW4(dz, b3LoadW4(vz + i)))
        let mask = b3GreaterThanW4(dot, bestDotW)
        bestDotW = b3BlendW4(bestDotW, dot, mask)
        bestIndexW = b3BlendW4(bestIndexW, index, mask)
        index = b3AddW4(index, four)
        i += 4
    }

    let dots = (bestDotW.x, bestDotW.y, bestDotW.z, bestDotW.w)
    let indices = (bestIndexW.x, bestIndexW.y, bestIndexW.z, bestIndexW.w)

    for lane in 0 ..< 4 {
        let laneDot: Float
        let laneIndexFloat: Float
        switch lane {
        case 0:
            laneDot = dots.0
            laneIndexFloat = indices.0
        case 1:
            laneDot = dots.1
            laneIndexFloat = indices.1
        case 2:
            laneDot = dots.2
            laneIndexFloat = indices.2
        default:
            laneDot = dots.3
            laneIndexFloat = indices.3
        }
        let laneIndex = Int32(laneIndexFloat)
        if laneIndex >= 0 && (laneDot > bestDot || (laneDot == bestDot && laneIndex < bestIndex)) {
            bestIndex = laneIndex
            bestDot = laneDot
        }
    }

    B3_ASSERT(0 <= bestIndex && bestIndex < vertexCount)
    return bestIndex
}

func b3FindHullSupportFace(_ hull: UnsafePointer<b3HullData>, _ direction: b3Vec3) -> Int32 {
    var bestIndex = B3_NULL_INDEX
    var bestDot = -FLT_MAX

    let faceCount = hull.pointee.faceCount
    let planes = b3GetHullPlanes(hull)!

    var index: Int32 = 0
    while index < faceCount {
        let dot = b3Dot(planes[Int(index)].normal, direction)
        if dot > bestDot {
            bestDot = dot
            bestIndex = index
        }
        index += 1
    }
    B3_ASSERT(bestIndex >= 0)

    return bestIndex
}

#if B3_ENABLE_VALIDATION

func b3IsValidHull(_ hull: UnsafePointer<b3HullData>) -> Bool {
    if hull.pointee.version != B3_HULL_VERSION {
        return false
    }

    let v = hull.pointee.vertexCount
    let e = hull.pointee.edgeCount / 2
    let f = hull.pointee.faceCount

    if v - e + f != 2 {
        return false
    }

    let vertices = b3GetHullVertices(hull)!
    let edges = b3GetHullEdges(hull)!
    for index in 0 ..< Int(hull.pointee.vertexCount) {
        let vertex = vertices[index]
        let edge = edges[Int(vertex.edge)]

        if Int(edge.origin) != index {
            return false
        }
    }

    for index in stride(from: 0, to: Int(hull.pointee.edgeCount), by: 2) {
        let edge = edges[index + 0]
        let twin = edges[index + 1]

        if Int(edge.twin) != index + 1 {
            return false
        }

        if Int(twin.twin) != index + 0 {
            return false
        }
    }

    let faces = b3GetHullFaces(hull)!
    let planes = b3GetHullPlanes(hull)!
    for faceIndex in 0 ..< Int(hull.pointee.faceCount) {
        let face = faces[faceIndex]

        let baseEdgeIndex = Int(face.edge)

        let plane = planes[faceIndex]
        if b3PlaneSeparation(plane, hull.pointee.center) >= 0 {
            return false
        }

        var edgeIndex = baseEdgeIndex
        repeat {
            let edge = edges[edgeIndex]
            let next = edges[Int(edge.next)]
            let twin = edges[Int(edge.twin)]

            if Int(edge.face) != faceIndex {
                return false
            }

            if Int(twin.twin) != edgeIndex {
                return false
            }

            if next.origin != twin.origin {
                return false
            }

            edgeIndex = Int(edge.next)
        } while edgeIndex != baseEdgeIndex
    }

    if hull.pointee.volume <= 0 {
        return false
    }

    if hull.pointee.surfaceArea <= 0 {
        return false
    }

    if hull.pointee.innerRadius <= 0 {
        return false
    }

    return true
}

#else

/// Always true, as in Box3D's default build (`BOX3D_VALIDATE` undefined).
func b3IsValidHull(_ hull: UnsafePointer<b3HullData>) -> Bool {
    true
}

#endif

/// Make a cylinder hull. Sides must be in the range [3, 32].
public func b3CreateCylinder(_ height: Float, _ radius: Float, _ yOffset: Float, _ sides: Int32) -> UnsafeMutablePointer<b3HullData>? {
    B3_ASSERT(height > 0)
    B3_ASSERT(radius > 0)
    B3_ASSERT(3 <= sides && sides <= 32)

    let pointCount = 2 * sides
    let points = B3_ALLOC(b3Vec3.self, pointCount)!

    var alpha: Float = 0
    let deltaAlpha = 2.0 * B3_PI / Float(sides)

    for index in 0 ..< Int(sides) {
        let sinAlpha = b3Sin(alpha)
        let cosAlpha = b3Cos(alpha)

        points[2 * index + 0] = b3Vec3(x: radius * cosAlpha, y: yOffset, z: radius * sinAlpha)
        points[2 * index + 1] = b3Vec3(x: radius * cosAlpha, y: yOffset + height, z: radius * sinAlpha)

        alpha += deltaAlpha
    }

    let hull = b3CreateHull(points, pointCount, pointCount)
    B3_ASSERT(hull!.pointee.vertexCount == pointCount)
    B3_ASSERT(hull!.pointee.edgeCount == 6 * sides)
    B3_ASSERT(hull!.pointee.faceCount == sides + 2)

    B3_FREE(points, b3Vec3.self, pointCount)

    return hull
}

/// Make a cone hull. Slices must be in the range [4, 32].
public func b3CreateCone(_ height: Float, _ radius1: Float, _ radius2: Float, _ slices: Int32) -> UnsafeMutablePointer<b3HullData>? {
    B3_ASSERT(height > 0)
    B3_ASSERT(radius1 > 0)
    B3_ASSERT(radius2 > 0)
    B3_ASSERT(4 <= slices && slices <= 32)

    let pointCount = 2 * slices
    let points = B3_ALLOC(b3Vec3.self, pointCount)!

    var alpha: Float = 0
    let deltaAlpha = 2.0 * B3_PI / Float(slices)

    for index in 0 ..< Int(slices) {
        let sinAlpha = b3Sin(alpha)
        let cosAlpha = b3Cos(alpha)

        points[2 * index + 0] = b3Vec3(x: radius1 * cosAlpha, y: 0, z: radius1 * sinAlpha)
        points[2 * index + 1] = b3Vec3(x: radius2 * cosAlpha, y: height, z: radius2 * sinAlpha)

        alpha += deltaAlpha
    }

    let hull = b3CreateHull(points, pointCount, pointCount)
    B3_ASSERT(hull!.pointee.vertexCount == pointCount)
    B3_ASSERT(hull!.pointee.edgeCount == 6 * slices)
    B3_ASSERT(hull!.pointee.faceCount == slices + 2)

    B3_FREE(points, b3Vec3.self, pointCount)

    return hull
}

/// Make a rock-like hull from a Fibonacci lattice of ten points.
public func b3CreateRock(_ radius: Float) -> UnsafeMutablePointer<b3HullData>? {
    let pointCount: Int32 = 10

    // Golden ratio
    let phi: Float = (1.0 + Float(5.0).squareRoot()) / 2.0

    // Fibonacci lattice
    var points = FixedArray12(repeating: b3Vec3())

    // Azimuthal angle
    let theta = 2.0 * B3_PI / phi

    var cs = b3CosSin(cosine: 1.0, sine: 0.0)
    let deltaCS = b3ComputeCosSin(theta)

    for i in 0 ..< Int(pointCount) {
        // Z coordinate
        let z: Float = 1.0 - (2.0 * Float(i) + 1.0) / Float(pointCount)
        // Radius in xy-plane
        let radius_XY = (1.0 - z * z).squareRoot()

        points[i] = b3Vec3(x: radius * radius_XY * cs.cosine, y: radius * radius_XY * cs.sine, z: radius * z)

        let cs0 = cs
        cs.cosine = deltaCS.cosine * cs0.cosine - deltaCS.sine * cs0.sine
        cs.sine = deltaCS.sine * cs0.cosine + deltaCS.cosine * cs0.sine
    }

    return points.withUnsafeBufferPointer { b3CreateHull($0.baseAddress!, pointCount, pointCount) }
}

/// PEEL's BasicRandom. This is just for testing.
private func b3NextComplexHullRandom(_ state: inout UInt32) -> UInt32 {
    state = state &* 2_147_001_325 &+ 715_136_305
    return state
}

private func b3ComplexHullRandomFloat(_ state: inout UInt32) -> Float {
    Float(b3NextComplexHullRandom(&state) & 0xffff) / 65535.0 - 0.5
}

private func b3ComplexHullRandomDirection(_ state: inout UInt32) -> b3Vec3 {
    var point = b3Vec3()
    var lengthSquared: Float
    repeat {
        point.x = b3ComplexHullRandomFloat(&state)
        point.y = b3ComplexHullRandomFloat(&state)
        point.z = b3ComplexHullRandomFloat(&state)
        lengthSquared = b3Dot(point, point)
    } while lengthSquared > 0.25

    return b3Normalize(point)
}

/// Make a hull from 32 pseudo-random points on a sphere. This is just for testing.
public func b3CreateComplexHull(_ radius: Float) -> UnsafeMutablePointer<b3HullData>? {
    let pointCount: Int32 = 32

    return withUnsafeTemporaryAllocation(of: b3Vec3.self, capacity: Int(pointCount)) { points in
        var state: UInt32 = 42
        for i in 0 ..< Int(pointCount) {
            points.initializeElement(at: i, to: b3MulSV(radius, b3ComplexHullRandomDirection(&state)))
        }

        return b3CreateHull(points.baseAddress!, pointCount, pointCount)
    }
}

private func b3UpdateHullBounds(_ hull: UnsafeMutablePointer<b3HullData>) {
    let points = b3GetHullPoints(hull)!
    let vertexCount = Int(hull.pointee.vertexCount)

    B3_ASSERT(vertexCount > 0)
    var bounds = b3AABB()
    bounds.lowerBound = points[0]
    bounds.upperBound = points[0]

    for i in 1 ..< max(vertexCount, 1) {
        let p = points[i]
        bounds.lowerBound = b3Min(bounds.lowerBound, p)
        bounds.upperBound = b3Max(bounds.upperBound, p)
    }

    hull.pointee.aabb = bounds
}

/// M. Kallay - "Computing the Moment of Inertia of a Solid Defined by a Triangle Mesh"
private func b3UpdateHullBulkProperties(_ hull: UnsafeMutablePointer<b3HullData>) -> Bool {
    let points = b3GetHullPoints(hull)!
    let faces = b3GetHullFaces(hull)!
    let edges = b3GetHullEdges(hull)!
    let planes = b3GetHullPlanes(hull)!

    var area: Float = 0
    var volume: Float = 0
    var center = b3Vec3_zero

    // Use the first vertex to reduce round-off errors.
    let origin = points[0]

    var xx: Float = 0
    var xy: Float = 0
    var yy: Float = 0
    var xz: Float = 0
    var zz: Float = 0
    var yz: Float = 0

    let faceCount = Int(hull.pointee.faceCount)

    for faceIndex in 0 ..< faceCount {
        let face = faces[faceIndex]
        let edge1 = Int(face.edge)
        var edge2 = Int(edges[edge1].next)
        var edge3 = Int(edges[edge2].next)

        B3_ASSERT(edge1 != edge3)
        B3_ASSERT(Int32(edges[edge1].origin) < hull.pointee.vertexCount)

        let v1 = b3Sub(points[Int(edges[edge1].origin)], origin)

        repeat {
            B3_ASSERT(Int32(edges[edge2].origin) < hull.pointee.vertexCount)
            B3_ASSERT(Int32(edges[edge3].origin) < hull.pointee.vertexCount)

            let v2 = b3Sub(points[Int(edges[edge2].origin)], origin)
            let v3 = b3Sub(points[Int(edges[edge3].origin)], origin)

            area += b3Length(b3Cross(b3Sub(v2, v1), b3Sub(v3, v1)))

            let det = b3ScalarTripleProduct(v1, v2, v3)

            volume += det

            let v4 = b3Add(v1, b3Add(v2, v3))
            center = b3Add(center, b3MulSV(det, v4))

            xx += det * (v1.x * v1.x + v2.x * v2.x + v3.x * v3.x + v4.x * v4.x)
            yy += det * (v1.y * v1.y + v2.y * v2.y + v3.y * v3.y + v4.y * v4.y)
            zz += det * (v1.z * v1.z + v2.z * v2.z + v3.z * v3.z + v4.z * v4.z)
            xy += det * (v1.x * v1.y + v2.x * v2.y + v3.x * v3.y + v4.x * v4.y)
            xz += det * (v1.x * v1.z + v2.x * v2.z + v3.x * v3.z + v4.x * v4.z)
            yz += det * (v1.y * v1.z + v2.y * v2.z + v3.y * v3.z + v4.y * v4.z)

            edge2 = edge3
            edge3 = Int(edges[edge3].next)
        } while edge1 != edge3
    }

    B3_VALIDATE(volume > 0)

    let localCenter = volume > 0 ? b3MulSV(0.25 / volume, center) : b3Vec3_zero
    center = b3Add(localCenter, origin)

    var radius = FLT_MAX
    for faceIndex in 0 ..< faceCount {
        let plane = planes[faceIndex]
        let distance = b3PlaneSeparation(plane, center)
        B3_VALIDATE(distance < 0)

        radius = b3MinFloat(radius, -distance)
    }

    B3_VALIDATE(0 < radius && radius < FLT_MAX)

    let inertia = b3Matrix3(
        cx: b3Vec3(x: yy + zz, y: -xy, z: -xz),
        cy: b3Vec3(x: -xy, y: xx + zz, z: -yz),
        cz: b3Vec3(x: -xz, y: -yz, z: xx + yy)
    )

    let mass = volume / 6.0

    var centralInertia = b3MulSM(1.0 / 120.0, inertia)
    centralInertia = b3SubMM(centralInertia, b3Steiner(mass, localCenter))

    hull.pointee.center = center
    hull.pointee.centralInertia = centralInertia
    hull.pointee.volume = mass
    hull.pointee.surfaceArea = 0.5 * area
    hull.pointee.innerRadius = radius

    if mass <= 0 {
        return false
    }

    if volume <= 0 {
        return false
    }

    if area <= 0 {
        return false
    }

    if radius <= 0 {
        return false
    }

    return true
}

/// Compute the convex hull of a point cloud. Returns nil on failure: fewer than four
/// points, a flat or thin cloud, or a hull over the vertex, face or edge limits.
/// `maxVertexCount` is clamped to [4, B3_MAX_HULL_VERTICES]. Free the hull with
/// `b3DestroyHull`.
public func b3CreateHull(_ points: UnsafePointer<b3Vec3>, _ pointCount: Int32, _ maxVertexCount: Int32) -> UnsafeMutablePointer<b3HullData>? {
    if pointCount < 4 {
        return nil
    }

    let origin = points[0]
    let clampedMaxCount = b3ClampInt(maxVertexCount, 4, B3_MAX_HULL_VERTICES)

    // Single allocation for all working memory.
    let sizes = b3ComputeHullWorkSizes(pointCount, clampedMaxCount)
    let work = b3Alloc(sizes.totalBytes)!

    var builder = b3HullBuilder(work, sizes)

    let shiftedPoints = (work + sizes.offsetShiftedPoints).bindMemory(to: b3Vec3.self, capacity: Int(pointCount))

    let ok = b3HullBuilder_Construct(&builder, points, pointCount, clampedMaxCount, origin, shiftedPoints)
    if ok == false {
        b3Free(work, sizes.totalBytes)
        return nil
    }

    if builder.finalVertexCount > B3_MAX_HULL_VERTICES {
        b3Log("hull final vertex count exceeds limit")
        b3Free(work, sizes.totalBytes)
        return nil
    }

    if builder.finalFaceCount > B3_MAX_HULL_FACES {
        b3Log("hull final face count exceeds limit")
        b3Free(work, sizes.totalBytes)
        return nil
    }

    let maxHalfEdgeCount = 2 * B3_MAX_HULL_EDGES
    if builder.finalHalfEdgeCount > maxHalfEdgeCount {
        b3Log("hull final half edge count exceeds limit")
        b3Free(work, sizes.totalBytes)
        return nil
    }

    let maxCount = Int(B3_HULL_MAX_COUNT)
    let temp = UnsafeMutablePointer<UnsafeMutableRawPointer>.allocate(capacity: 3 * maxCount)
    defer { temp.deallocate() }

    // Walk lists into temp arrays bounded by B3_HULL_MAX_COUNT, stamping finalIndex on each node so
    // the resolution pass below is O(E + F) instead of O(E^2 + F^2).
    let tempVertices = UnsafeMutableRawPointer(temp).bindMemory(to: UnsafeMutablePointer<b3QHVertex>.self, capacity: maxCount)
    var vertexCount: Int32 = 0
    var node = builder.vertexList.pointee.next!
    while node != builder.vertexList {
        B3_ASSERT(vertexCount < B3_HULL_MAX_COUNT)

        let vertex = node
        vertex.pointee.finalIndex = vertexCount
        tempVertices[Int(vertexCount)] = vertex
        vertexCount += 1
        node = node.pointee.next
    }

    // Collect edges in twin-paired order (i, i+1) by stamping each pair as we discover it.
    let tempFaces = UnsafeMutableRawPointer(temp + maxCount).bindMemory(to: UnsafeMutablePointer<b3QHFace>.self, capacity: maxCount)
    let tempEdges = UnsafeMutableRawPointer(temp + 2 * maxCount).bindMemory(to: UnsafeMutablePointer<b3QHHalfEdge>.self, capacity: maxCount)
    var faceCount: Int32 = 0
    var edgeCount: Int32 = 0

    var faceNode = builder.faceList.pointee.next!
    while faceNode != builder.faceList {
        B3_ASSERT(faceCount < B3_HULL_MAX_COUNT)

        let face = faceNode
        face.pointee.finalIndex = faceCount
        tempFaces[Int(faceCount)] = face
        faceCount += 1

        var edge = face.pointee.edge!
        repeat {
            if edge.pointee.finalIndex < 0 {
                B3_ASSERT(edgeCount + 1 < B3_HULL_MAX_COUNT)

                edge.pointee.finalIndex = edgeCount
                tempEdges[Int(edgeCount)] = edge
                edgeCount += 1
                edge.pointee.twin.pointee.finalIndex = edgeCount
                tempEdges[Int(edgeCount)] = edge.pointee.twin
                edgeCount += 1
            }
            edge = edge.pointee.next
        } while edge != face.pointee.edge

        faceNode = faceNode.pointee.next
    }

    let soaVertexCount = Int(b3GetHullSoaStride(vertexCount))
    let soaNormalCount = Int(b3GetHullSoaStride(faceCount))

    // Allocate the hull. Arrays hang off the end.
    var byteCount = b3AlignUp8(MemoryLayout<b3HullData>.size)
    let vertexOffset = Int32(byteCount)
    byteCount += b3AlignUp8(Int(vertexCount) * MemoryLayout<b3HullVertex>.size)
    let pointOffset = Int32(byteCount)
    byteCount += b3AlignUp8(Int(vertexCount) * MemoryLayout<b3Vec3>.size)
    let edgeOffset = Int32(byteCount)
    byteCount += b3AlignUp8(Int(edgeCount) * MemoryLayout<b3HullHalfEdge>.size)
    let planeOffset = Int32(byteCount)
    byteCount += b3AlignUp8(Int(faceCount) * MemoryLayout<b3Plane>.size)
    let faceOffset = Int32(byteCount)
    byteCount += b3AlignUp8(Int(faceCount) * MemoryLayout<b3HullFace>.size)
    let soaVertexOffset = Int32(byteCount)
    byteCount += b3AlignUp8(3 * soaVertexCount * MemoryLayout<Float>.size)
    let soaNormalOffset = Int32(byteCount)
    byteCount += b3AlignUp8(3 * soaNormalCount * MemoryLayout<Float>.size)
    let edgeCosineOffset = Int32(byteCount)
    byteCount += b3AlignUp8(Int(edgeCount / 2) * MemoryLayout<Float>.size)

    let raw = b3Alloc(byteCount)!
    raw.initializeMemory(as: UInt8.self, repeating: 0, count: byteCount)
    let hull = raw.bindMemory(to: b3HullData.self, capacity: 1)

    hull.pointee.version = B3_HULL_VERSION
    hull.pointee.vertexOffset = vertexOffset
    hull.pointee.pointOffset = pointOffset
    hull.pointee.edgeOffset = edgeOffset
    hull.pointee.planeOffset = planeOffset
    hull.pointee.faceOffset = faceOffset
    hull.pointee.soaVertexOffset = soaVertexOffset
    hull.pointee.soaNormalOffset = soaNormalOffset
    hull.pointee.edgeCosineOffset = edgeCosineOffset

    hull.pointee.vertexCount = vertexCount
    hull.pointee.edgeCount = edgeCount
    hull.pointee.faceCount = faceCount

    hull.pointee.byteCount = Int32(byteCount)

    b3BindHullArrays(hull)

    let vertices = b3GetHullVerticesWrite(hull)!
    let edges = b3GetHullEdgesWrite(hull)!
    let faces = (raw + Int(faceOffset)).assumingMemoryBound(to: b3HullFace.self)
    let finalPoints = b3GetHullPointsWrite(hull)!
    let planes = b3GetHullPlanesWrite(hull)!
    let soaVertices = b3GetHullSoaVerticesWrite(hull)!
    let soaNormals = b3GetHullSoaNormalsWrite(hull)!

    let vx = soaVertices
    let vy = vx + soaVertexCount
    let vz = vy + soaVertexCount

    for index in 0 ..< Int(vertexCount) {
        vertices[index].edge = 0
        let p = tempVertices[index].pointee.position
        finalPoints[index] = p

        vx[index] = p.x
        vy[index] = p.y
        vz[index] = p.z
    }

    for index in Int(vertexCount) ..< soaVertexCount {
        vx[index] = vx[0]
        vy[index] = vy[0]
        vz[index] = vz[0]
    }

    for index in 0 ..< Int(edgeCount) {
        let edge = tempEdges[index]
        B3_ASSERT(0 <= edge.pointee.next.pointee.finalIndex && edge.pointee.next.pointee.finalIndex <= Int32(UInt8.max))
        B3_ASSERT(0 <= edge.pointee.twin.pointee.finalIndex && edge.pointee.twin.pointee.finalIndex <= Int32(UInt8.max))
        B3_ASSERT(0 <= edge.pointee.face.pointee.finalIndex && edge.pointee.face.pointee.finalIndex <= Int32(UInt8.max))
        B3_ASSERT(0 <= edge.pointee.origin.pointee.finalIndex && edge.pointee.origin.pointee.finalIndex <= Int32(UInt8.max))

        edges[index].next = UInt8(truncatingIfNeeded: edge.pointee.next.pointee.finalIndex)
        edges[index].twin = UInt8(truncatingIfNeeded: edge.pointee.twin.pointee.finalIndex)
        edges[index].face = UInt8(truncatingIfNeeded: edge.pointee.face.pointee.finalIndex)
        edges[index].origin = UInt8(truncatingIfNeeded: edge.pointee.origin.pointee.finalIndex)

        vertices[Int(edge.pointee.origin.pointee.finalIndex)].edge = UInt8(truncatingIfNeeded: index)
    }

    let nx = soaNormals
    let ny = nx + soaNormalCount
    let nz = ny + soaNormalCount

    for index in 0 ..< Int(faceCount) {
        let face = tempFaces[index]
        B3_ASSERT(0 <= face.pointee.edge.pointee.finalIndex && face.pointee.edge.pointee.finalIndex <= Int32(UInt8.max))

        faces[index].edge = UInt8(truncatingIfNeeded: face.pointee.edge.pointee.finalIndex)
        planes[index] = face.pointee.plane

        let n = face.pointee.plane.normal
        nx[index] = n.x
        ny[index] = n.y
        nz[index] = n.z
    }

    for index in Int(faceCount) ..< soaNormalCount {
        nx[index] = 0
        ny[index] = 0
        nz[index] = 0
    }

    // All builder pointers are dead from here on.
    b3Free(work, sizes.totalBytes)

    b3UpdateHullEdgeCosines(hull)

    b3UpdateHullBounds(hull)
    let success = b3UpdateHullBulkProperties(hull)
    if success == false {
        b3DestroyHull(hull)
        return nil
    }

    if b3IsValidHull(hull) == false {
        b3DestroyHull(hull)
        return nil
    }

    hull.pointee.hash = 0
    hull.pointee.hash = b3Hash64NonZero(raw, hull.pointee.byteCount)

    return hull
}

/// Clone a hull. Free the clone with `b3DestroyHull`.
public func b3CloneHull(_ hull: UnsafePointer<b3HullData>?) -> UnsafeMutablePointer<b3HullData>? {
    guard let hull, b3IsValidHull(hull) else {
        return nil
    }

    return b3CopyHullBlob(hull, hull.pointee.byteCount)
}

func b3HashHullData(_ hull: UnsafePointer<b3HullData>) -> UInt64 {
    hull.pointee.hash
}

func b3CompareHullData(_ hull1: UnsafePointer<b3HullData>, _ hull2: UnsafePointer<b3HullData>) -> Bool {
    if hull1 == hull2 {
        return true
    }

    if hull1.pointee.byteCount != hull2.pointee.byteCount {
        return false
    }

    let a = UnsafeRawPointer(hull1)
    let b = UnsafeRawPointer(hull2)
    for i in 0 ..< Int(hull1.pointee.byteCount) {
        if a.load(fromByteOffset: i, as: UInt8.self) != b.load(fromByteOffset: i, as: UInt8.self) {
            return false
        }
    }
    return true
}

/// Clone a hull, transformed and scaled. A reflecting scale reverses the face windings.
/// Free the clone with `b3DestroyHull`.
public func b3CloneAndTransformHull(
    _ original: UnsafePointer<b3HullData>?, _ transform: b3Transform, _ scale: b3Vec3
) -> UnsafeMutablePointer<b3HullData>? {
    guard let original, b3IsValidHull(original) else {
        return nil
    }

    let hull = b3CopyHullBlob(original, original.pointee.byteCount)

    let safeScale = b3SafeScale(scale)

    let edges = b3GetHullEdgesWrite(hull)!
    let faces = b3GetHullFaces(hull)!
    let faceCount = Int(hull.pointee.faceCount)
    let vertexCount = Int(hull.pointee.vertexCount)

    if safeScale.x * safeScale.y * safeScale.z < 0 {
        // Reflected: reverse edge winding for each face.
        for i in 0 ..< faceCount {
            let face = faces[i]

            let startEdgeIndex = Int(face.edge)
            var currentEdgeIndex = startEdgeIndex
            var prevEdgeIndex = Int(B3_NULL_INDEX)

            repeat {
                let edge = edges + currentEdgeIndex

                if Int(edge.pointee.next) == startEdgeIndex {
                    prevEdgeIndex = currentEdgeIndex
                    break
                }

                currentEdgeIndex = Int(edge.pointee.next)
            } while currentEdgeIndex != startEdgeIndex

            B3_ASSERT(prevEdgeIndex != Int(B3_NULL_INDEX))

            currentEdgeIndex = startEdgeIndex

            repeat {
                let edge = edges + currentEdgeIndex
                let nextIndex = edge.pointee.next
                edge.pointee.next = UInt8(truncatingIfNeeded: prevEdgeIndex)

                if currentEdgeIndex < Int(edge.pointee.twin) {
                    let twin = edges + Int(edge.pointee.twin)
                    B3_SWAP(&edge.pointee.origin, &twin.pointee.origin)
                }

                prevEdgeIndex = currentEdgeIndex
                currentEdgeIndex = Int(nextIndex)
            } while currentEdgeIndex != startEdgeIndex
        }

        let vertices = b3GetHullVerticesWrite(hull)!

        for i in 0 ..< vertexCount {
            let vertex = vertices + i
            let edge = edges[Int(vertex.pointee.edge)]
            vertex.pointee.edge = edge.twin
        }
    }

    let matrix = b3MakeMatrixFromQuat(transform.q)
    let points = b3GetHullPointsWrite(hull)!

    let soaVertexCount = Int(b3GetHullSoaStride(Int32(vertexCount)))
    let vx = b3GetHullSoaVerticesWrite(hull)!
    let vy = vx + soaVertexCount
    let vz = vy + soaVertexCount

    for i in 0 ..< vertexCount {
        let p = b3Add(b3MulMV(matrix, b3Mul(safeScale, points[i])), transform.p)
        points[i] = p
        vx[i] = p.x
        vy[i] = p.y
        vz[i] = p.z
    }

    for i in vertexCount ..< soaVertexCount {
        vx[i] = vx[0]
        vy[i] = vy[0]
        vz[i] = vz[0]
    }

    let planes = b3GetHullPlanesWrite(hull)!
    let soaNormalCount = Int(b3GetHullSoaStride(Int32(faceCount)))
    let nx = b3GetHullSoaNormalsWrite(hull)!
    let ny = nx + soaNormalCount
    let nz = ny + soaNormalCount

    for i in 0 ..< faceCount {
        var count: Int32 = 0
        var centroid = b3Vec3_zero
        var normal = b3Vec3_zero

        let face = faces[i]
        let startEdgeIndex = face.edge
        var currentEdgeIndex = startEdgeIndex

        let startEdge = edges[Int(currentEdgeIndex)]
        B3_ASSERT(Int(startEdge.face) == i)
        B3_ASSERT(Int(startEdge.origin) < vertexCount)

        let origin = points[Int(startEdge.origin)]

        repeat {
            let edge = edges[Int(currentEdgeIndex)]
            let twin = edges[Int(edge.twin)]
            B3_ASSERT(twin.twin == currentEdgeIndex)

            let v1 = b3Sub(points[Int(edge.origin)], origin)
            let v2 = b3Sub(points[Int(twin.origin)], origin)

            count += 1
            centroid = b3Add(centroid, v1)
            normal.x += (v1.y - v2.y) * (v1.z + v2.z)
            normal.y += (v1.z - v2.z) * (v1.x + v2.x)
            normal.z += (v1.x - v2.x) * (v1.y + v2.y)

            currentEdgeIndex = edge.next
        } while currentEdgeIndex != startEdgeIndex

        B3_ASSERT(count > 0)
        centroid = b3MulSV(1.0 / Float(count), centroid)
        centroid = b3Add(centroid, origin)

        let area = b3Length(normal)
        B3_ASSERT(area > 0)
        normal = b3MulSV(1.0 / area, normal)

        planes[i] = b3MakePlaneFromNormalAndPoint(normal, centroid)

        nx[i] = normal.x
        ny[i] = normal.y
        nz[i] = normal.z
    }

    for i in faceCount ..< soaNormalCount {
        nx[i] = 0
        ny[i] = 0
        nz[i] = 0
    }

    b3UpdateHullEdgeCosines(hull)

    b3UpdateHullBounds(hull)
    let success = b3UpdateHullBulkProperties(hull)
    if success == false {
        b3Free(hull, Int(original.pointee.byteCount))
        return nil
    }

    // Must ensure the hash is 0 so it doesn't contribute to itself.
    hull.pointee.hash = 0
    hull.pointee.hash = b3Hash64NonZero(UnsafeRawPointer(hull), hull.pointee.byteCount)

    B3_VALIDATE(b3IsValidHull(hull))

    return hull
}

/// Destroy a hull made by `b3CreateHull` or one of the shape makers.
public func b3DestroyHull(_ hull: UnsafeMutablePointer<b3HullData>?) {
    guard let hull else {
        return
    }

    b3Free(hull, Int(hull.pointee.byteCount))
}

/// Compute mass properties of a hull
public func b3ComputeHullMass(_ shape: UnsafePointer<b3HullData>, _ density: Float) -> b3MassData {
    var out = b3MassData()
    out.mass = density * shape.pointee.volume
    out.center = shape.pointee.center

    // Inertia about the center of mass
    out.inertia = b3MulSM(density, shape.pointee.centralInertia)
    return out
}

/// Compute the bounding box of a transformed hull
public func b3ComputeHullAABB(_ shape: UnsafePointer<b3HullData>, _ transform: b3Transform) -> b3AABB {
    b3AABB_Transform(transform, shape.pointee.aabb)
}

func b3ComputeSweptHullAABB(_ shape: UnsafePointer<b3HullData>, _ xf1: b3Transform, _ xf2: b3Transform) -> b3AABB {
    let aabb1 = b3AABB_Transform(xf1, shape.pointee.aabb)
    let aabb2 = b3AABB_Transform(xf2, shape.pointee.aabb)
    return b3AABB_Union(aabb1, aabb2)
}

/// Ray cast versus hull shape in local space.
public func b3RayCastHull(_ shape: UnsafePointer<b3HullData>, _ input: b3RayCastInput) -> b3CastOutput {
    B3_ASSERT(b3IsValidRay(input))
    var output = b3CastOutput()

    var lower: Float = 0
    var upper = input.maxFraction
    var bestFace = B3_NULL_INDEX

    let planes = b3GetHullPlanes(shape)!

    var faceIndex: Int32 = 0
    while faceIndex < shape.pointee.faceCount {
        defer { faceIndex += 1 }
        let plane = planes[Int(faceIndex)]

        let distance = plane.offset - b3Dot(plane.normal, input.origin)
        let denominator = b3Dot(plane.normal, input.translation)

        if denominator == 0 {
            if distance < 0 {
                return output
            }
        } else {
            let fraction = distance / denominator

            if denominator < 0 {
                if fraction > lower {
                    bestFace = faceIndex
                    lower = fraction
                }
            } else {
                if fraction < upper {
                    upper = fraction
                }
            }

            if upper < lower {
                return output
            }
        }
    }

    if bestFace >= 0 {
        output.point = b3Add(input.origin, b3MulSV(lower, input.translation))
        output.normal = planes[Int(bestFace)].normal
        output.fraction = lower
        output.hit = true
    } else {
        output.point = input.origin
        output.hit = true
    }

    return output
}

func b3ComputeHullExtent(_ hull: UnsafePointer<b3HullData>, _ origin: b3Vec3) -> b3ShapeExtent {
    let points = b3GetHullPoints(hull)!

    var extent = b3ShapeExtent()
    extent.minExtent = hull.pointee.innerRadius
    extent.maxExtent = b3Vec3_zero
    for index in 0 ..< Int(hull.pointee.vertexCount) {
        let point = points[index]
        extent.maxExtent = b3Max(extent.maxExtent, b3Abs(b3Sub(point, origin)))
    }

    return extent
}

func b3ComputeHullProjectedArea(_ hull: UnsafePointer<b3HullData>, _ direction: b3Vec3) -> Float {
    var area: Float = 0

    let faceCount = Int(hull.pointee.faceCount)
    let hullFaces = b3GetHullFaces(hull)!
    let hullEdges = b3GetHullEdges(hull)!
    let hullPoints = b3GetHullPoints(hull)!

    for i in 0 ..< faceCount {
        let face = hullFaces[i]

        let baseEdge = Int(face.edge)
        var edge = hullEdges[baseEdge]
        let p1 = hullPoints[Int(edge.origin)]

        var edgeIndex = Int(edge.next)
        edge = hullEdges[edgeIndex]
        var p2 = hullPoints[Int(edge.origin)]

        edgeIndex = Int(edge.next)

        repeat {
            edge = hullEdges[edgeIndex]
            let p3 = hullPoints[Int(edge.origin)]

            let e1 = b3Sub(p2, p1)
            let e2 = b3Sub(p3, p1)
            let n = b3Cross(e1, e2)
            let a = b3Dot(n, direction)
            area += b3MaxFloat(a, 0)

            p2 = p3
            edgeIndex = Int(edge.next)
        } while edgeIndex != baseEdge
    }

    return 0.5 * area
}

// MARK: Box hulls

/// Constant template box (vertex/edge/face/topology). b3MakeTransformedBoxHull copies and
/// fills in the runtime-dependent fields (boxPoints, boxPlanes, aabb, mass properties, hash).
private let s_boxHull: b3BoxHull = {
    var box = b3BoxHull()
    box.base.version = B3_HULL_VERSION
    box.base.byteCount = 696 // sizeof( b3BoxHull )
    box.base.hash = 0
    box.base.vertexCount = 8
    box.base.edgeCount = 24
    box.base.faceCount = 6
    // C's offsetof( b3BoxHull, ... ), checked by the tests.
    box.base.vertexOffset = 152
    box.base.pointOffset = 160
    box.base.edgeOffset = 256
    box.base.planeOffset = 352
    box.base.faceOffset = 448
    box.base.soaVertexOffset = 456
    box.base.soaNormalOffset = 552
    box.base.edgeCosineOffset = 648

    let vertexEdges: [UInt8] = [8, 1, 0, 9, 13, 3, 5, 11]
    for i in 0 ..< 8 {
        box.boxVertices[i] = b3HullVertex(edge: vertexEdges[i])
    }

    // { next, twin, origin, face }
    let edges: [(UInt8, UInt8, UInt8, UInt8)] = [
        (2, 1, 2, 0), (17, 0, 1, 5), (4, 3, 1, 0), (20, 2, 5, 3),
        (6, 5, 5, 0), (23, 4, 6, 4), (0, 7, 6, 0), (18, 6, 2, 2),
        (10, 9, 0, 1), (21, 8, 3, 5), (12, 11, 3, 1), (16, 10, 7, 2),
        (14, 13, 7, 1), (19, 12, 4, 4), (8, 15, 4, 1), (22, 14, 0, 3),
        (7, 17, 3, 2), (9, 16, 2, 5), (11, 19, 6, 2), (5, 18, 7, 4),
        (15, 21, 1, 3), (1, 20, 0, 5), (3, 23, 4, 3), (13, 22, 5, 4),
    ]
    for i in 0 ..< 24 {
        let e = edges[i]
        box.boxEdges[i] = b3HullHalfEdge(next: e.0, twin: e.1, origin: e.2, face: e.3)
    }

    let faceEdges: [UInt8] = [0, 8, 16, 20, 19, 21]
    for i in 0 ..< 6 {
        box.boxFaces[i] = b3HullFace(edge: faceEdges[i])
    }
    return box
}()

/// Make a box hull, transformed. Half-widths are clamped to 0.2 * B3_LINEAR_SLOP.
public func b3MakeTransformedBoxHull(_ hx: Float, _ hy: Float, _ hz: Float, _ transform: b3Transform) -> b3BoxHull {
    B3_ASSERT(b3IsValidTransform(transform))

    var boxHull = s_boxHull

    let minH = 0.2 * B3_LINEAR_SLOP
    let h = b3Max(b3Vec3(x: minH, y: minH, z: minH), b3Vec3(x: hx, y: hy, z: hz))

    boxHull.base.aabb = b3AABB_Transform(transform, b3AABB(lowerBound: b3Neg(h), upperBound: h))
    boxHull.base.surfaceArea = 8.0 * (h.x * h.y + h.x * h.z + h.y * h.z)
    boxHull.base.volume = 8.0 * h.x * h.y * h.z
    boxHull.base.innerRadius = b3MinFloat(h.x, b3MinFloat(h.y, h.z))
    boxHull.base.center = transform.p

    let boxInertia = b3BoxInertia(boxHull.base.volume, b3Neg(h), h)
    boxHull.base.centralInertia = b3RotateInertia(transform.q, boxInertia)

    let lower = b3Neg(h)
    let upper = h

    boxHull.boxPlanes[0] = b3TransformPlane(transform, b3MakePlaneFromNormalAndPoint(b3Neg(b3Vec3_axisX), lower))
    boxHull.boxPlanes[1] = b3TransformPlane(transform, b3MakePlaneFromNormalAndPoint(b3Vec3_axisX, upper))
    boxHull.boxPlanes[2] = b3TransformPlane(transform, b3MakePlaneFromNormalAndPoint(b3Neg(b3Vec3_axisY), lower))
    boxHull.boxPlanes[3] = b3TransformPlane(transform, b3MakePlaneFromNormalAndPoint(b3Vec3_axisY, upper))
    boxHull.boxPlanes[4] = b3TransformPlane(transform, b3MakePlaneFromNormalAndPoint(b3Neg(b3Vec3_axisZ), lower))
    boxHull.boxPlanes[5] = b3TransformPlane(transform, b3MakePlaneFromNormalAndPoint(b3Vec3_axisZ, upper))

    boxHull.boxPoints[0] = b3TransformPoint(transform, b3Vec3(x: h.x, y: h.y, z: h.z))
    boxHull.boxPoints[1] = b3TransformPoint(transform, b3Vec3(x: -h.x, y: h.y, z: h.z))
    boxHull.boxPoints[2] = b3TransformPoint(transform, b3Vec3(x: -h.x, y: -h.y, z: h.z))
    boxHull.boxPoints[3] = b3TransformPoint(transform, b3Vec3(x: h.x, y: -h.y, z: h.z))
    boxHull.boxPoints[4] = b3TransformPoint(transform, b3Vec3(x: h.x, y: h.y, z: -h.z))
    boxHull.boxPoints[5] = b3TransformPoint(transform, b3Vec3(x: -h.x, y: h.y, z: -h.z))
    boxHull.boxPoints[6] = b3TransformPoint(transform, b3Vec3(x: -h.x, y: -h.y, z: -h.z))
    boxHull.boxPoints[7] = b3TransformPoint(transform, b3Vec3(x: h.x, y: -h.y, z: -h.z))

    // SOA
    for i in 0 ..< 8 {
        boxHull.vx[i] = boxHull.boxPoints[i].x
        boxHull.vy[i] = boxHull.boxPoints[i].y
        boxHull.vz[i] = boxHull.boxPoints[i].z
    }

    for i in 0 ..< 6 {
        boxHull.nx[i] = boxHull.boxPlanes[i].normal.x
        boxHull.ny[i] = boxHull.boxPlanes[i].normal.y
        boxHull.nz[i] = boxHull.boxPlanes[i].normal.z
    }
    boxHull.nx[6] = 0
    boxHull.nx[7] = 0
    boxHull.ny[6] = 0
    boxHull.ny[7] = 0
    boxHull.nz[6] = 0
    boxHull.nz[7] = 0

    // Must ensure the hash is 0 so it doesn't contribute to itself.
    boxHull.base.hash = 0
    let byteCount = boxHull.base.byteCount
    boxHull.base.hash = withUnsafeBytes(of: &boxHull) { b3Hash64NonZero($0.baseAddress!, byteCount) }

    return boxHull
}

/// Make a cube hull with a uniform half-width.
public func b3MakeCubeHull(_ halfWidth: Float) -> b3BoxHull {
    b3MakeBoxHull(halfWidth, halfWidth, halfWidth)
}

/// Make a box hull offset from the origin.
public func b3MakeOffsetBoxHull(_ hx: Float, _ hy: Float, _ hz: Float, _ offset: b3Vec3) -> b3BoxHull {
    let transform = b3Transform(p: offset, q: b3Quat_identity)
    return b3MakeTransformedBoxHull(hx, hy, hz, transform)
}

/// Make a box hull centered on the origin.
public func b3MakeBoxHull(_ hx: Float, _ hy: Float, _ hz: Float) -> b3BoxHull {
    b3MakeTransformedBoxHull(hx, hy, hz, b3Transform_identity)
}

/// Scale a box's half-widths and transform by a post-scale, which may reflect. The
/// half-widths are kept at least `minHalfWidth`.
public func b3ScaleBox(_ halfWidths: inout b3Vec3, _ transform: inout b3Transform, _ postScale: b3Vec3, _ minHalfWidth: Float) {
    B3_ASSERT(b3IsValidFloat(minHalfWidth) && minHalfWidth > 0)

    var q = transform.q

    if postScale.x < 0 || postScale.y < 0 || postScale.z < 0 {
        // todo this might be unnecessary if rotation is identity
        // todo compare with polar decomposition (much more expensive)
        var m = b3MakeMatrixFromQuat(q)
        m.cx.x *= postScale.x
        m.cy.x *= postScale.x
        m.cz.x *= postScale.x
        m.cx.y *= postScale.y
        m.cy.y *= postScale.y
        m.cz.y *= postScale.y
        m.cx.z *= postScale.z
        m.cy.z *= postScale.z
        m.cz.z *= postScale.z
        m.cx = b3Normalize(m.cx)
        m.cy = b3Normalize(m.cy)
        m.cz = b3Normalize(m.cz)
        m.cx = postScale.x < 0 ? b3Neg(m.cx) : m.cx
        m.cy = postScale.y < 0 ? b3Neg(m.cy) : m.cy
        m.cz = postScale.z < 0 ? b3Neg(m.cz) : m.cz
        q = b3MakeQuatFromMatrix(m)
    }

    let absScale = b3Abs(postScale)

    let h = halfWidths
    let p1 = b3Mul(absScale, b3RotateVector(q, b3Neg(h)))
    let p2 = b3Mul(absScale, b3RotateVector(q, h))

    let localP1 = b3InvRotateVector(q, p1)
    let localP2 = b3InvRotateVector(q, p2)

    let lower = b3Min(localP1, localP2)
    let upper = b3Max(localP1, localP2)

    let scaledHalfWidth = b3MulSV(0.5, b3Sub(upper, lower))

    let mLimit = b3Vec3(x: minHalfWidth, y: minHalfWidth, z: minHalfWidth)
    halfWidths = b3Max(scaledHalfWidth, mLimit)
    transform.p = b3Mul(postScale, transform.p)
    transform.q = q
}

/// Make a box hull from half-widths, a transform and a post-scale.
// todo use new hull scaling technique
public func b3MakeScaledBoxHull(_ halfWidths: b3Vec3, _ transform: b3Transform, _ postScale: b3Vec3) -> b3BoxHull {
    B3_ASSERT(b3IsValidTransform(transform))

    var h = halfWidths
    var xf = transform
    b3ScaleBox(&h, &xf, postScale, 4.0 * B3_LINEAR_SLOP)
    return b3MakeTransformedBoxHull(h.x, h.y, h.z, xf)
}
