//
//  HullBuilder.swift
//  Physics3D
//
//  The quickhull of Box3D's hull.c: the builder `b3CreateHull` runs over the
//  input points. SPDX-FileCopyrightText: 2026 Erin Catto
//  SPDX-License-Identifier: MIT
//  Dirk Gregorius contributed portions of this code.
//
//  C's builder keeps its vertices, half-edges and faces in one `b3Alloc`
//  block and links them with pointers; so does this. C threads its intrusive
//  lists through a `b3QHListNode` placed first in each vertex and face and
//  casts a node back to its vertex or face. Here a vertex or a face carries
//  its own `prev` and `next`, typed, so no cast is needed; a list head is a
//  sentinel vertex or face, as in C. A face's conflict list head, embedded in
//  C's face, is a sentinel vertex in a parallel array of the same block, one
//  per face slot. Neither changes the order anything is visited in.
//

let B3_AXIS_X: Int32 = 0
let B3_AXIS_Y: Int32 = 1
let B3_AXIS_Z: Int32 = 2

let B3_MARK_VISIBLE: Int32 = 0
let B3_MARK_DELETE: Int32 = 1

/// Final hull is index-encoded with uint8_t, so vertex/edge/face counts are capped at 256.
let B3_HULL_MAX_COUNT: Int32 = Int32(UInt8.max) + 1

/// A vertex or face on one of the builder's intrusive doubly linked lists.
protocol b3QHListNode {
    var prev: UnsafeMutablePointer<Self>! { get set }
    var next: UnsafeMutablePointer<Self>! { get set }
}

struct b3QHVertex: b3QHListNode {
    // Intrusive list link.
    var prev: UnsafeMutablePointer<b3QHVertex>!
    var next: UnsafeMutablePointer<b3QHVertex>!

    var conflictFace: UnsafeMutablePointer<b3QHFace>!
    var position: b3Vec3

    // Index in the finalized hull, stamped during emit. B3_NULL_INDEX until then.
    var finalIndex: Int32
    var reachable: Bool
}

struct b3QHHalfEdge {
    // Edge ring (CCW) around the owning face. Not an external list.
    var prev: UnsafeMutablePointer<b3QHHalfEdge>!
    var next: UnsafeMutablePointer<b3QHHalfEdge>!

    var origin: UnsafeMutablePointer<b3QHVertex>!
    var face: UnsafeMutablePointer<b3QHFace>!
    var twin: UnsafeMutablePointer<b3QHHalfEdge>!

    // Index in the finalized hull, stamped during emit. B3_NULL_INDEX until then.
    var finalIndex: Int32
}

struct b3QHFace: b3QHListNode {
    // Intrusive list link.
    var prev: UnsafeMutablePointer<b3QHFace>!
    var next: UnsafeMutablePointer<b3QHFace>!

    var edge: UnsafeMutablePointer<b3QHHalfEdge>!

    var mark: Int32
    var area: Float
    var plane: b3Plane
    var centroid: b3Vec3
    var maxConflictDistance: Float

    // Sentinel head for this face's conflict list of b3QHVertex.
    var conflictListHead: UnsafeMutablePointer<b3QHVertex>!

    // Cached farthest conflict vertex (above b3HullBuilder::minOutside).
    // NULL when no conflict above threshold; maxConflictDistance is then minOutside.
    var maxConflict: UnsafeMutablePointer<b3QHVertex>!

    // Index in the finalized hull, stamped during emit. B3_NULL_INDEX until then.
    var finalIndex: Int32
    var flipped: Bool
}

/// One frame of the iterative horizon DFS. Replaces a recursive call to b3HullBuilder_BuildHorizon.
struct b3HorizonFrame {
    var face: UnsafeMutablePointer<b3QHFace>!
    var startEdge: UnsafeMutablePointer<b3QHHalfEdge>! // ring termination sentinel
    var edge: UnsafeMutablePointer<b3QHHalfEdge>! // next edge to process
    var started: Bool // false until the first edge of this ring has been processed
}

/// All working memory for one hull build, carved from a single b3Alloc block.
struct b3HullBuilder {
    var tolerance: Float = 0
    var minRadius: Float = 0
    var minOutside: Float = 0

    var interiorPoint = b3Vec3()

    // List sentinels. Only the link is meaningful; other fields are unused.
    var orphanedList: UnsafeMutablePointer<b3QHVertex>
    var vertexList: UnsafeMutablePointer<b3QHVertex>
    var faceList: UnsafeMutablePointer<b3QHFace>

    // Bump-allocated pools with pointer-based free lists for faces and edges.
    var vertexBase: UnsafeMutablePointer<b3QHVertex>
    var vertexCapacity: Int32
    var vertexCount: Int32 = 0

    var edgeBase: UnsafeMutablePointer<b3QHHalfEdge>
    var edgeCapacity: Int32
    var edgeCount: Int32 = 0

    // LIFO free list. Built with edge->next.
    var edgeFreeHead: UnsafeMutablePointer<b3QHHalfEdge>? = nil

    var faceBase: UnsafeMutablePointer<b3QHFace>
    var faceCapacity: Int32
    var faceCount: Int32 = 0

    // The conflict list heads of the face slots, one per slot.
    var conflictHeads: UnsafeMutablePointer<b3QHVertex>

    // LIFO free list. Built with face->next.
    var faceFreeHead: UnsafeMutablePointer<b3QHFace>? = nil

    // Reusable scratch buffers.
    var horizon: UnsafeMutablePointer<UnsafeMutablePointer<b3QHHalfEdge>>
    var horizonCapacity: Int32
    var horizonCount: Int32 = 0

    var cone: UnsafeMutablePointer<UnsafeMutablePointer<b3QHFace>>
    var coneCapacity: Int32
    var coneCount: Int32 = 0

    var mergedFaces: UnsafeMutablePointer<UnsafeMutablePointer<b3QHFace>>
    var mergedFacesCapacity: Int32
    var mergedFacesCount: Int32 = 0

    // DFS stack used by the iterative b3HullBuilder_BuildHorizon. Depth bounded by live faces.
    var horizonStack: UnsafeMutablePointer<b3HorizonFrame>
    var horizonStackCapacity: Int32

    // Final counts of the constructed hull (vertexList / faceList / half-edges around faces).
    var finalVertexCount: Int32 = 0
    var finalHalfEdgeCount: Int32 = 0
    var finalFaceCount: Int32 = 0

    var failed = false
}

@inline(__always)
func b3QHList_Init<T: b3QHListNode>(_ head: UnsafeMutablePointer<T>) {
    head.pointee.prev = head
    head.pointee.next = head
}

@inline(__always)
func B3_LIST_EMPTY<T: b3QHListNode>(_ head: UnsafeMutablePointer<T>) -> Bool {
    head.pointee.next == head
}

@inline(__always)
func b3QHList_Contains<T: b3QHListNode>(_ node: UnsafeMutablePointer<T>) -> Bool {
    node.pointee.prev != nil && node.pointee.next != nil
}

/// Insert node before `where`.
@inline(__always)
func b3QHList_Insert<T: b3QHListNode>(_ node: UnsafeMutablePointer<T>, _ where_: UnsafeMutablePointer<T>) {
    B3_ASSERT(!b3QHList_Contains(node) && b3QHList_Contains(where_))

    node.pointee.prev = where_.pointee.prev
    node.pointee.next = where_

    node.pointee.prev.pointee.next = node
    node.pointee.next.pointee.prev = node
}

@inline(__always)
func b3QHList_Remove<T: b3QHListNode>(_ node: UnsafeMutablePointer<T>) {
    B3_ASSERT(b3QHList_Contains(node))

    node.pointee.prev.pointee.next = node.pointee.next
    node.pointee.next.pointee.prev = node.pointee.prev

    node.pointee.prev = nil
    node.pointee.next = nil
}

@inline(__always)
func b3QHList_PushBack<T: b3QHListNode>(_ head: UnsafeMutablePointer<T>, _ node: UnsafeMutablePointer<T>) {
    b3QHList_Insert(node, head.pointee.prev)
}

func b3HullBuilder_NewVertex(_ b: inout b3HullBuilder, _ position: b3Vec3) -> UnsafeMutablePointer<b3QHVertex> {
    B3_ASSERT(b.vertexCount < b.vertexCapacity)
    let vertex = b.vertexBase + Int(b.vertexCount)
    b.vertexCount += 1

    vertex.pointee = b3QHVertex(prev: nil, next: nil, conflictFace: nil, position: position, finalIndex: B3_NULL_INDEX, reachable: false)

    return vertex
}

func b3HullBuilder_NewEdge(_ b: inout b3HullBuilder) -> UnsafeMutablePointer<b3QHHalfEdge> {
    let edge: UnsafeMutablePointer<b3QHHalfEdge>
    if let head = b.edgeFreeHead {
        edge = head
        b.edgeFreeHead = edge.pointee.next
    } else {
        B3_ASSERT(b.edgeCount < b.edgeCapacity)
        edge = b.edgeBase + Int(b.edgeCount)
        b.edgeCount += 1
        edge.pointee = b3QHHalfEdge(prev: nil, next: nil, origin: nil, face: nil, twin: nil, finalIndex: B3_NULL_INDEX)
    }
    // All other fields (prev/next/origin/face/twin) are written by NewFace immediately after.
    edge.pointee.finalIndex = B3_NULL_INDEX
    return edge
}

func b3HullBuilder_RetireEdge(_ b: inout b3HullBuilder, _ edge: UnsafeMutablePointer<b3QHHalfEdge>) {
    edge.pointee.next = b.edgeFreeHead
    b.edgeFreeHead = edge
}

func b3HullBuilder_NewFace(
    _ b: inout b3HullBuilder, _ v1: UnsafeMutablePointer<b3QHVertex>, _ v2: UnsafeMutablePointer<b3QHVertex>,
    _ v3: UnsafeMutablePointer<b3QHVertex>
) -> UnsafeMutablePointer<b3QHFace> {
    let face: UnsafeMutablePointer<b3QHFace>
    if let head = b.faceFreeHead {
        face = head
        // next was used as free-list pointer; recover next head before we clobber.
        b.faceFreeHead = face.pointee.next
    } else {
        B3_ASSERT(b.faceCount < b.faceCapacity)
        face = b.faceBase + Int(b.faceCount)
        b.faceCount += 1
    }

    let edge1 = b3HullBuilder_NewEdge(&b)
    let edge2 = b3HullBuilder_NewEdge(&b)
    let edge3 = b3HullBuilder_NewEdge(&b)

    let p1 = v1.pointee.position
    let p2 = v2.pointee.position
    let p3 = v3.pointee.position

    var plane = b3Plane()
    plane.normal = b3Cross(b3Sub(p2, p1), b3Sub(p3, p1))
    var length: Float = 0
    plane.normal = b3GetLengthAndNormalize(&length, plane.normal)
    plane.offset = b3Dot(plane.normal, p1)

    let area = 0.5 * length

    // prev: NULL on retired faces (cleared by Remove); NULL here so PushBack's
    // !b3QHList_Contains assert holds for fresh bump slots too.
    // next: was the free-list pointer on reused slots, now stale; PushBack overwrites.
    let conflictListHead = b.conflictHeads + (face - b.faceBase)
    face.pointee = b3QHFace(
        prev: nil,
        next: nil,
        edge: edge1,
        mark: B3_MARK_VISIBLE,
        area: area,
        plane: plane,
        centroid: b3MulSV(1.0 / 3.0, b3Add(v1.pointee.position, b3Add(v2.pointee.position, v3.pointee.position))),
        maxConflictDistance: 0,
        conflictListHead: conflictListHead,
        maxConflict: nil,
        finalIndex: B3_NULL_INDEX,
        flipped: b3PlaneSeparation(plane, b.interiorPoint) > 0
    )
    b3QHList_Init(conflictListHead)

    edge1.pointee.prev = edge3
    edge1.pointee.next = edge2
    edge1.pointee.origin = v1
    edge1.pointee.face = face
    edge1.pointee.twin = nil

    edge2.pointee.prev = edge1
    edge2.pointee.next = edge3
    edge2.pointee.origin = v2
    edge2.pointee.face = face
    edge2.pointee.twin = nil

    edge3.pointee.prev = edge2
    edge3.pointee.next = edge1
    edge3.pointee.origin = v3
    edge3.pointee.face = face
    edge3.pointee.twin = nil

    return face
}

/// Remove face and add to free list.
func b3HullBuilder_RetireFace(_ b: inout b3HullBuilder, _ face: UnsafeMutablePointer<b3QHFace>) {
    // Sometimes a cone face gets merged and never added to the list.
    if b3QHList_Contains(face) {
        b3QHList_Remove(face)
    }

    face.pointee.edge = nil
    // prev is already NULL after Remove (or was never set).
    B3_VALIDATE(face.pointee.prev == nil)
    face.pointee.next = b.faceFreeHead
    b.faceFreeHead = face
}

func b3BuildBounds(_ vertexCount: Int32, _ vertices: UnsafePointer<b3Vec3>) -> b3AABB {
    var bounds = B3_BOUNDS3_EMPTY
    for i in 0 ..< Int(vertexCount) {
        bounds.lowerBound = b3Min(bounds.lowerBound, vertices[i])
        bounds.upperBound = b3Max(bounds.upperBound, vertices[i])
    }
    return bounds
}

func b3FindFarthestPointsAlongCardinalAxes(
    _ index1Out: inout Int32, _ index2Out: inout Int32, _ tolerance: Float, _ vertexCount: Int32,
    _ vertexBase: UnsafePointer<b3Vec3>
) {
    index1Out = B3_NULL_INDEX
    index2Out = B3_NULL_INDEX

    let v0 = vertexBase[0]
    var minPt = (v0, v0, v0)
    var maxPt = (v0, v0, v0)

    var minIndex: (Int32, Int32, Int32) = (0, 0, 0)
    var maxIndex: (Int32, Int32, Int32) = (0, 0, 0)

    var i: Int32 = 1
    while i < vertexCount {
        let v = vertexBase[Int(i)]

        if v.x < minPt.0.x {
            minPt.0 = v
            minIndex.0 = i
        } else if v.x > maxPt.0.x {
            maxPt.0 = v
            maxIndex.0 = i
        }

        if v.y < minPt.1.y {
            minPt.1 = v
            minIndex.1 = i
        } else if v.y > maxPt.1.y {
            maxPt.1 = v
            maxIndex.1 = i
        }

        if v.z < minPt.2.z {
            minPt.2 = v
            minIndex.2 = i
        } else if v.z > maxPt.2.z {
            maxPt.2 = v
            maxIndex.2 = i
        }

        i += 1
    }

    var distance = b3Vec3()
    distance.x = maxPt.0.x - minPt.0.x
    distance.y = maxPt.1.y - minPt.1.y
    distance.z = maxPt.2.z - minPt.2.z

    let maxElement = b3MaxElementIndex(distance)
    let maxDistance: Float
    switch maxElement {
    case B3_AXIS_X:
        maxDistance = distance.x
    case B3_AXIS_Y:
        maxDistance = distance.y
    default:
        maxDistance = distance.z
    }

    if maxDistance > 2.0 * tolerance {
        switch maxElement {
        case B3_AXIS_X:
            index1Out = minIndex.0
            index2Out = maxIndex.0
        case B3_AXIS_Y:
            index1Out = minIndex.1
            index2Out = maxIndex.1
        default:
            index1Out = minIndex.2
            index2Out = maxIndex.2
        }
    }
}

func b3FindFarthestPointFromLine(
    _ index1: Int32, _ index2: Int32, _ tolerance: Float, _ vertexCount: Int32, _ vertexBase: UnsafePointer<b3Vec3>
) -> Int32 {
    let a = vertexBase[Int(index1)]
    let b = vertexBase[Int(index2)]

    // |ap x ab|^2 / |ab|^2 is the squared perpendicular distance from p to the line.
    // Compares against (2 * tolerance)^2
    let ab = b3Sub(b, a)
    let abLengthSqr = b3Dot(ab, ab)
    B3_ASSERT(abLengthSqr > 0)

    let invAbLengthSqr = 1.0 / abLengthSqr
    var maxDistanceSqr = 4.0 * tolerance * tolerance
    var maxIndex = B3_NULL_INDEX

    var i: Int32 = 0
    while i < vertexCount {
        defer { i += 1 }
        if i == index1 || i == index2 {
            continue
        }

        let ap = b3Sub(vertexBase[Int(i)], a)
        let cross = b3Cross(ap, ab)
        let distanceSqr = b3Dot(cross, cross) * invAbLengthSqr
        if distanceSqr > maxDistanceSqr {
            maxDistanceSqr = distanceSqr
            maxIndex = i
        }
    }

    return maxIndex
}

func b3FindFarthestPointFromPlane(
    _ index1: Int32, _ index2: Int32, _ index3: Int32, _ tolerance: Float, _ vertexCount: Int32,
    _ vertexBase: UnsafePointer<b3Vec3>
) -> Int32 {
    let a = vertexBase[Int(index1)]
    let b = vertexBase[Int(index2)]
    let c = vertexBase[Int(index3)]

    let plane = b3MakePlaneFromPoints(a, b, c)

    var maxDistance = 2.0 * tolerance
    var maxIndex = B3_NULL_INDEX

    var i: Int32 = 0
    while i < vertexCount {
        defer { i += 1 }
        if i == index1 || i == index2 || i == index3 {
            continue
        }

        let distance = b3AbsFloat(b3PlaneSeparation(plane, vertexBase[Int(i)]))
        if distance > maxDistance {
            maxDistance = distance
            maxIndex = i
        }
    }

    return maxIndex
}

func b3IsEdgeConvex(_ edge: UnsafeMutablePointer<b3QHHalfEdge>, _ tolerance: Float) -> Bool {
    let distance = b3PlaneSeparation(edge.pointee.face.pointee.plane, edge.pointee.twin.pointee.face.pointee.centroid)
    return distance < -tolerance
}

func b3IsEdgeConcave(_ edge: UnsafeMutablePointer<b3QHHalfEdge>, _ tolerance: Float) -> Bool {
    let distance = b3PlaneSeparation(edge.pointee.face.pointee.plane, edge.pointee.twin.pointee.face.pointee.centroid)
    return distance > tolerance
}

func b3VertexCountOfFace(_ face: UnsafeMutablePointer<b3QHFace>) -> Int32 {
    var count: Int32 = 0
    var edge = face.pointee.edge!
    repeat {
        count += 1
        edge = edge.pointee.next
    } while edge != face.pointee.edge

    return count
}

func b3LinkFace(_ face: UnsafeMutablePointer<b3QHFace>, _ index: Int32, _ twin: UnsafeMutablePointer<b3QHHalfEdge>) {
    B3_ASSERT(face != twin.pointee.face)

    var edge = face.pointee.edge!
    var index = index
    while index > 0 {
        index -= 1
        B3_ASSERT(edge.pointee.face == face)
        edge = edge.pointee.next
    }

    B3_ASSERT(edge != twin)
    edge.pointee.twin = twin
    twin.pointee.twin = edge
}

func b3LinkFaces(_ face1: UnsafeMutablePointer<b3QHFace>, _ index1: Int32, _ face2: UnsafeMutablePointer<b3QHFace>, _ index2: Int32) {
    B3_ASSERT(face1 != face2)

    var edge1 = face1.pointee.edge!
    var index1 = index1
    while index1 > 0 {
        index1 -= 1
        edge1 = edge1.pointee.next
    }

    var edge2 = face2.pointee.edge!
    var index2 = index2
    while index2 > 0 {
        index2 -= 1
        edge2 = edge2.pointee.next
    }

    B3_ASSERT(edge1 != edge2)
    edge1.pointee.twin = edge2
    edge2.pointee.twin = edge1
}

func b3NewellPlane(_ face: UnsafeMutablePointer<b3QHFace>) -> Bool {
    var count: Int32 = 0
    var centroid = b3Vec3_zero
    var normal = b3Vec3_zero

    var edge = face.pointee.edge!
    B3_ASSERT(edge.pointee.face == face)

    // Use the first vertex as the origin to reduce round-off
    let origin = edge.pointee.origin.pointee.position

    repeat {
        let twin = edge.pointee.twin!
        B3_ASSERT(twin.pointee.twin == edge)

        let v1 = b3Sub(edge.pointee.origin.pointee.position, origin)
        let v2 = b3Sub(twin.pointee.origin.pointee.position, origin)

        count += 1
        centroid = b3Add(centroid, v1)
        normal.x += (v1.y - v2.y) * (v1.z + v2.z)
        normal.y += (v1.z - v2.z) * (v1.x + v2.x)
        normal.z += (v1.x - v2.x) * (v1.y + v2.y)

        edge = edge.pointee.next
    } while edge != face.pointee.edge

    let length = b3Length(normal)
    if count < 3 || (length > 0) == false {
        return false
    }

    centroid = b3MulSV(1.0 / Float(count), centroid)
    centroid = b3Add(centroid, origin)
    normal = b3MulSV(1.0 / length, normal)

    face.pointee.centroid = centroid
    face.pointee.plane = b3MakePlaneFromNormalAndPoint(normal, centroid)
    face.pointee.area = 0.5 * length
    return true
}

func b3CheckConsistency(_ face: UnsafeMutablePointer<b3QHFace>) -> Bool {
    if face.pointee.mark == B3_MARK_DELETE {
        return false
    }

    if b3VertexCountOfFace(face) < 3 {
        return false
    }

    var edge = face.pointee.edge!

    repeat {
        guard let twin = edge.pointee.twin else {
            return false
        }
        guard let twinFace = twin.pointee.face else {
            return false
        }
        if twinFace == face {
            return false
        }
        if twinFace.pointee.mark == B3_MARK_DELETE {
            return false
        }
        if twin.pointee.twin != edge {
            return false
        }
        if edge.pointee.next.pointee.origin != twin.pointee.origin {
            return false
        }
        if edge.pointee.origin != twin.pointee.next.pointee.origin {
            return false
        }
        if edge.pointee.face != face {
            return false
        }

        edge = edge.pointee.next
    } while edge != face.pointee.edge

    return true
}

func b3HullBuilder_ComputeTolerance(_ b: inout b3HullBuilder, _ pointCount: Int32, _ points: UnsafePointer<b3Vec3>) {
    let bounds = b3BuildBounds(pointCount, points)
    let maxAbs = b3Max(b3Abs(bounds.lowerBound), b3Abs(bounds.upperBound))

    let maxSum = maxAbs.x + maxAbs.y + maxAbs.z
    let maxCoord = b3MaxFloat(maxAbs.x, b3MaxFloat(maxAbs.y, maxAbs.z))
    let maxDistance = b3MinFloat(B3_SQRT3 * maxCoord, maxSum)

    let tolerance = (3.0 * maxDistance * 1.01 + maxCoord) * FLT_EPSILON

    b.tolerance = tolerance
    b.minRadius = 4.0 * b.tolerance
    b.minOutside = 2.0 * b.minRadius
    B3_ASSERT(b.minRadius < b.minOutside + 3.0 * FLT_EPSILON)
}

func b3HullBuilder_BuildInitialHull(_ b: inout b3HullBuilder, _ pointCount: Int32, _ points: UnsafePointer<b3Vec3>) -> Bool {
    var index1: Int32 = 0
    var index2: Int32 = 0
    b3FindFarthestPointsAlongCardinalAxes(&index1, &index2, b.tolerance, pointCount, points)
    if index1 < 0 || index2 < 0 {
        return false
    }

    var index3 = b3FindFarthestPointFromLine(index1, index2, b.tolerance, pointCount, points)
    if index3 < 0 {
        return false
    }

    let index4 = b3FindFarthestPointFromPlane(index1, index2, index3, b.tolerance, pointCount, points)
    if index4 < 0 {
        return false
    }

    let v1 = b3Sub(points[Int(index1)], points[Int(index4)])
    let v2 = b3Sub(points[Int(index2)], points[Int(index4)])
    let v3 = b3Sub(points[Int(index3)], points[Int(index4)])

    if b3ScalarTripleProduct(v1, v2, v3) < 0 {
        let temp = index2
        index2 = index3
        index3 = temp
    }

    b.interiorPoint = b3Vec3_zero
    b.interiorPoint = b3Add(b.interiorPoint, points[Int(index1)])
    b.interiorPoint = b3Add(b.interiorPoint, points[Int(index2)])
    b.interiorPoint = b3Add(b.interiorPoint, points[Int(index3)])
    b.interiorPoint = b3Add(b.interiorPoint, points[Int(index4)])
    b.interiorPoint = b3MulSV(0.25, b.interiorPoint)

    let vertex1 = b3HullBuilder_NewVertex(&b, points[Int(index1)])
    b3QHList_PushBack(b.vertexList, vertex1)
    let vertex2 = b3HullBuilder_NewVertex(&b, points[Int(index2)])
    b3QHList_PushBack(b.vertexList, vertex2)
    let vertex3 = b3HullBuilder_NewVertex(&b, points[Int(index3)])
    b3QHList_PushBack(b.vertexList, vertex3)
    let vertex4 = b3HullBuilder_NewVertex(&b, points[Int(index4)])
    b3QHList_PushBack(b.vertexList, vertex4)

    let face1 = b3HullBuilder_NewFace(&b, vertex1, vertex2, vertex3)
    b3QHList_PushBack(b.faceList, face1)
    let face2 = b3HullBuilder_NewFace(&b, vertex4, vertex2, vertex1)
    b3QHList_PushBack(b.faceList, face2)
    let face3 = b3HullBuilder_NewFace(&b, vertex4, vertex3, vertex2)
    b3QHList_PushBack(b.faceList, face3)
    let face4 = b3HullBuilder_NewFace(&b, vertex4, vertex1, vertex3)
    b3QHList_PushBack(b.faceList, face4)

    b3LinkFaces(face1, 0, face2, 1)
    b3LinkFaces(face1, 1, face3, 1)
    b3LinkFaces(face1, 2, face4, 1)

    b3LinkFaces(face2, 0, face3, 2)
    b3LinkFaces(face3, 0, face4, 2)
    b3LinkFaces(face4, 0, face2, 2)

    if B3_DEBUG {
        B3_ASSERT(b3CheckConsistency(face1))
        B3_ASSERT(b3CheckConsistency(face2))
        B3_ASSERT(b3CheckConsistency(face3))
        B3_ASSERT(b3CheckConsistency(face4))
    }

    var index: Int32 = 0
    while index < pointCount {
        defer { index += 1 }
        if index == index1 || index == index2 || index == index3 || index == index4 {
            continue
        }

        let point = points[Int(index)]

        var maxDistance = b.minOutside
        var maxFace: UnsafeMutablePointer<b3QHFace>? = nil

        var face = b.faceList.pointee.next!
        while face != b.faceList {
            let distance = b3PlaneSeparation(face.pointee.plane, point)
            if distance > maxDistance {
                maxDistance = distance
                maxFace = face
            }
            face = face.pointee.next
        }

        if let maxFace {
            let vertex = b3HullBuilder_NewVertex(&b, point)
            vertex.pointee.conflictFace = maxFace
            b3QHList_PushBack(maxFace.pointee.conflictListHead, vertex)
            if maxDistance > maxFace.pointee.maxConflictDistance {
                maxFace.pointee.maxConflictDistance = maxDistance
                maxFace.pointee.maxConflict = vertex
            }
        }
    }

    return true
}

/// Recompute the farthest-conflict cache after a face's plane changes.
/// Walks the existing conflict list once; cost is bounded by that list, not the global pool.
func b3HullBuilder_RecacheConflicts(_ face: UnsafeMutablePointer<b3QHFace>, _ minOutside: Float) {
    var maxVertex: UnsafeMutablePointer<b3QHVertex>? = nil
    var maxDistance = minOutside

    let head = face.pointee.conflictListHead!
    var vertex = head.pointee.next!
    while vertex != head {
        let distance = b3PlaneSeparation(face.pointee.plane, vertex.pointee.position)
        if distance > maxDistance {
            maxDistance = distance
            maxVertex = vertex
        }
        vertex = vertex.pointee.next
    }

    face.pointee.maxConflict = maxVertex
    face.pointee.maxConflictDistance = maxDistance
}

func b3HullBuilder_NextConflictVertex(_ b: b3HullBuilder) -> UnsafeMutablePointer<b3QHVertex>? {
    var maxVertex: UnsafeMutablePointer<b3QHVertex>? = nil
    var maxDistance = b.minOutside

    var face = b.faceList.pointee.next!
    while face != b.faceList {
        if face.pointee.maxConflict != nil && face.pointee.maxConflictDistance > maxDistance {
            maxDistance = face.pointee.maxConflictDistance
            maxVertex = face.pointee.maxConflict
        }
        face = face.pointee.next
    }

    return maxVertex
}

/// Move every conflict vertex of `face` onto the orphaned list and clear their conflictFace.
func b3HullBuilder_DrainConflictList(_ b: inout b3HullBuilder, _ face: UnsafeMutablePointer<b3QHFace>) {
    let head = face.pointee.conflictListHead!
    var node = head.pointee.next!
    while node != head {
        let orphan = node
        node = node.pointee.next

        orphan.pointee.conflictFace = nil
        b3QHList_Remove(orphan)
        b3QHList_PushBack(b.orphanedList, orphan)
    }
    B3_ASSERT(B3_LIST_EMPTY(head))
}

/// Mark a face for deletion, drain its conflict list, and populate a fresh DFS frame for it.
/// `entryEdge` is the half-edge in `face` whose twin lies in the just-deleted parent face, or
/// NULL for the seed. The frame skips `entryEdge` on recursive entries (it would be ignored
/// anyway since the parent's mark is now DELETE, but skipping saves one iteration).
func b3HullBuilder_EnterHorizonFace(
    _ b: inout b3HullBuilder, _ face: UnsafeMutablePointer<b3QHFace>, _ entryEdge: UnsafeMutablePointer<b3QHHalfEdge>?,
    _ frameOut: UnsafeMutablePointer<b3HorizonFrame>
) {
    face.pointee.mark = B3_MARK_DELETE
    b3HullBuilder_DrainConflictList(&b, face)

    frameOut.pointee.face = face
    frameOut.pointee.started = false
    if let entryEdge {
        frameOut.pointee.startEdge = entryEdge
        frameOut.pointee.edge = entryEdge.pointee.next
    } else {
        frameOut.pointee.startEdge = face.pointee.edge
        frameOut.pointee.edge = face.pointee.edge
    }
}

func b3HullBuilder_BuildHorizon(_ b: inout b3HullBuilder, _ apex: UnsafeMutablePointer<b3QHVertex>, _ seed: UnsafeMutablePointer<b3QHFace>) {
    let stack = b.horizonStack
    var top: Int32 = 0

    B3_ASSERT(top < b.horizonStackCapacity)
    b3HullBuilder_EnterHorizonFace(&b, seed, nil, stack + Int(top))
    top += 1

    while top > 0 {
        let f = stack + Int(top - 1)

        if f.pointee.started && f.pointee.edge == f.pointee.startEdge {
            top -= 1
            continue
        }
        f.pointee.started = true

        let edge = f.pointee.edge!
        let twin = edge.pointee.twin!
        f.pointee.edge = edge.pointee.next

        if twin.pointee.face.pointee.mark != B3_MARK_VISIBLE {
            continue
        }

        let distance = b3PlaneSeparation(twin.pointee.face.pointee.plane, apex.pointee.position)
        if distance > b.minRadius {
            B3_ASSERT(top < b.horizonStackCapacity)
            b3HullBuilder_EnterHorizonFace(&b, twin.pointee.face, twin, stack + Int(top))
            top += 1
        } else {
            B3_ASSERT(b.horizonCount < b.horizonCapacity)
            b.horizon[Int(b.horizonCount)] = edge
            b.horizonCount += 1
        }
    }
}

func b3HullBuilder_BuildCone(_ b: inout b3HullBuilder, _ apex: UnsafeMutablePointer<b3QHVertex>) {
    for i in 0 ..< Int(b.horizonCount) {
        let edge = b.horizon[i]
        B3_ASSERT(edge.pointee.twin.pointee.twin == edge)

        let face = b3HullBuilder_NewFace(&b, apex, edge.pointee.origin, edge.pointee.twin.pointee.origin)
        B3_ASSERT(b.coneCount < b.coneCapacity)
        b.cone[Int(b.coneCount)] = face
        b.coneCount += 1

        b3LinkFace(face, 1, edge.pointee.twin)
    }

    var face1 = b.cone[Int(b.coneCount - 1)]
    for i in 0 ..< Int(b.coneCount) {
        let face2 = b.cone[i]
        b3LinkFaces(face1, 2, face2, 0)
        face1 = face2
    }
}

/// Retire half-edges in the half-open ring range [begin, end) by pushing each onto edgeFreeHead.
/// The caller has already detached these edges from the live face ring (rewire happens before
/// destroy), so they are unreachable from the live hull.
func b3HullBuilder_DestroyEdges(_ b: inout b3HullBuilder, _ begin: UnsafeMutablePointer<b3QHHalfEdge>, _ end: UnsafeMutablePointer<b3QHHalfEdge>) {
    var edge = begin
    while edge != end {
        let next = edge.pointee.next!
        b3HullBuilder_RetireEdge(&b, edge)
        edge = next
    }
}

func b3HullBuilder_ConnectEdges(_ b: inout b3HullBuilder, _ prev: UnsafeMutablePointer<b3QHHalfEdge>, _ next: UnsafeMutablePointer<b3QHHalfEdge>) {
    B3_ASSERT(prev != next)
    B3_ASSERT(prev.pointee.face == next.pointee.face)

    // If both shared neighbors are the same face, prev and next together would orphan that face.
    if prev.pointee.twin.pointee.face == next.pointee.twin.pointee.face {
        // next is redundant.
        if next.pointee.face.pointee.edge == next {
            next.pointee.face.pointee.edge = prev
        }

        let twin: UnsafeMutablePointer<b3QHHalfEdge>
        if b3VertexCountOfFace(prev.pointee.twin.pointee.face) == 3 {
            // Capture all 3 half-edges of the dead triangle before the rewire overwrites prev->twin.
            let deadEdge0 = prev.pointee.twin! // prev->twin (will be rewired below)
            let deadEdge1 = next.pointee.twin! // next->twin
            let deadEdge2 = next.pointee.twin.pointee.prev! // third edge of the dead triangle

            twin = deadEdge2.pointee.twin
            B3_ASSERT(twin.pointee.face.pointee.mark != B3_MARK_DELETE)

            if twin.pointee.face == prev.pointee.face {
                b.failed = true
                return
            }

            let opposingFace = prev.pointee.twin.pointee.face!
            opposingFace.pointee.mark = B3_MARK_DELETE
            B3_ASSERT(b.mergedFacesCount < b.mergedFacesCapacity)
            b.mergedFaces[Int(b.mergedFacesCount)] = opposingFace
            b.mergedFacesCount += 1

            prev.pointee.next = next.pointee.next
            prev.pointee.next.pointee.prev = prev

            prev.pointee.twin = twin
            twin.pointee.twin = prev

            // Drop the redundant vertex (slot abandoned in the bump allocator).
            b3QHList_Remove(next.pointee.origin)

            // Retire the 3 half-edges of the dead triangle now that the rewire is complete.
            b3HullBuilder_RetireEdge(&b, deadEdge0)
            b3HullBuilder_RetireEdge(&b, deadEdge1)
            b3HullBuilder_RetireEdge(&b, deadEdge2)
        } else {
            twin = next.pointee.twin

            if twin.pointee.face.pointee.edge == prev.pointee.twin {
                twin.pointee.face.pointee.edge = twin
            }

            twin.pointee.next = prev.pointee.twin.pointee.next
            twin.pointee.next.pointee.prev = twin
            // prev->twin slot is retired to the edge free list.
            b3HullBuilder_RetireEdge(&b, prev.pointee.twin)

            prev.pointee.next = next.pointee.next
            prev.pointee.next.pointee.prev = prev

            prev.pointee.twin = twin
            twin.pointee.twin = prev

            // Drop the redundant vertex (slot abandoned in the bump allocator).
            b3QHList_Remove(next.pointee.origin)
        }

        // Twin->face changed shape; recompute its plane and refresh its cached max conflict.
        if b3NewellPlane(twin.pointee.face) == false {
            b.failed = true
            return
        }

        b3HullBuilder_RecacheConflicts(twin.pointee.face, b.minOutside)
    } else {
        prev.pointee.next = next
        next.pointee.prev = prev
    }
}

func b3HullBuilder_AbsorbFaces(_ b: inout b3HullBuilder, _ face: UnsafeMutablePointer<b3QHFace>) {
    for i in 0 ..< Int(b.mergedFacesCount) {
        B3_ASSERT(b.mergedFaces[i].pointee.mark == B3_MARK_DELETE)
        let head = b.mergedFaces[i].pointee.conflictListHead!

        var node = head.pointee.next!
        while node != head {
            let vertex = node
            node = node.pointee.next

            b3QHList_Remove(vertex)

            let distance = b3PlaneSeparation(face.pointee.plane, vertex.pointee.position)
            if distance > b.minOutside {
                b3QHList_PushBack(face.pointee.conflictListHead, vertex)
                vertex.pointee.conflictFace = face
                if distance > face.pointee.maxConflictDistance {
                    face.pointee.maxConflictDistance = distance
                    face.pointee.maxConflict = vertex
                }
            } else {
                b3QHList_PushBack(b.orphanedList, vertex)
                vertex.pointee.conflictFace = nil
            }
        }

        B3_ASSERT(B3_LIST_EMPTY(head))

        // Conflict list is now drained. Retire this face to the free list.
        b3HullBuilder_RetireFace(&b, b.mergedFaces[i])
    }
}

func b3HullBuilder_ConnectFaces(_ b: inout b3HullBuilder, _ edge: UnsafeMutablePointer<b3QHHalfEdge>) {
    let face = edge.pointee.face!

    let twin = edge.pointee.twin!

    var edgePrev = edge.pointee.prev!
    var edgeNext = edge.pointee.next!
    var twinPrev = twin.pointee.prev!
    var twinNext = twin.pointee.next!

    while edgePrev.pointee.twin.pointee.face == twin.pointee.face {
        B3_ASSERT(edgePrev.pointee.twin == twinNext)
        B3_ASSERT(twinNext.pointee.twin == edgePrev)

        edgePrev = edgePrev.pointee.prev
        twinNext = twinNext.pointee.next

        if edgePrev == edge {
            b.failed = true
            return
        }
    }
    B3_ASSERT(edgePrev.pointee.face != twinNext.pointee.face)

    while edgeNext.pointee.twin.pointee.face == twin.pointee.face {
        B3_ASSERT(edgeNext.pointee.twin == twinPrev)
        B3_ASSERT(twinPrev.pointee.twin == edgeNext)

        edgeNext = edgeNext.pointee.next
        twinPrev = twinPrev.pointee.prev

        if edgeNext == edge {
            b.failed = true
            return
        }
    }
    B3_ASSERT(edgeNext.pointee.face != twinPrev.pointee.face)

    face.pointee.edge = edgePrev

    // Discard opposing face. mergedFaces is single-buffered: ConnectFaces does not nest.
    b.mergedFacesCount = 0
    B3_ASSERT(b.mergedFacesCount < b.mergedFacesCapacity)
    b.mergedFaces[Int(b.mergedFacesCount)] = twin.pointee.face
    b.mergedFacesCount += 1
    twin.pointee.face.pointee.mark = B3_MARK_DELETE
    twin.pointee.face.pointee.edge = nil

    var absorbed = twinNext
    while absorbed != twinPrev.pointee.next {
        absorbed.pointee.face = face
        absorbed = absorbed.pointee.next
    }

    b3HullBuilder_DestroyEdges(&b, edgePrev.pointee.next, edgeNext)
    b3HullBuilder_DestroyEdges(&b, twinPrev.pointee.next, twinNext)

    if twinNext == twinPrev && edgePrev.pointee.twin.pointee.face == twinNext.pointee.twin.pointee.face {
        b.failed = true
        return
    }

    b3HullBuilder_ConnectEdges(&b, edgePrev, twinNext)
    if b.failed {
        return
    }

    b3HullBuilder_ConnectEdges(&b, twinPrev, edgeNext)
    if b.failed || b3NewellPlane(face) == false {
        b.failed = true
        return
    }

    // Existing conflicts now have stale distances under the new plane; AbsorbFaces will then
    // add more incrementally and update the cache as it goes.
    b3HullBuilder_RecacheConflicts(face, b.minOutside)
    if B3_DEBUG {
        B3_ASSERT(b3CheckConsistency(face))
    }

    b3HullBuilder_AbsorbFaces(&b, face)
}

func b3HullBuilder_MergeConcave(_ b: inout b3HullBuilder, _ face: UnsafeMutablePointer<b3QHFace>) -> Bool {
    var edge = face.pointee.edge!

    repeat {
        let twin = edge.pointee.twin!

        if b3IsEdgeConcave(edge, b.minRadius) || b3IsEdgeConcave(twin, b.minRadius) {
            b3HullBuilder_ConnectFaces(&b, edge)
            return b.failed == false
        }

        edge = edge.pointee.next
    } while edge != face.pointee.edge

    return false
}

func b3HullBuilder_MergeCoplanar(_ b: inout b3HullBuilder, _ face: UnsafeMutablePointer<b3QHFace>) -> Bool {
    var edge = face.pointee.edge!

    repeat {
        let twin = edge.pointee.twin!

        if !b3IsEdgeConvex(edge, b.minRadius) || !b3IsEdgeConvex(twin, b.minRadius) {
            b3HullBuilder_ConnectFaces(&b, edge)
            return b.failed == false
        }

        edge = edge.pointee.next
    } while edge != face.pointee.edge

    return false
}

func b3HullBuilder_MergeFaces(_ b: inout b3HullBuilder) {
    for i in 0 ..< Int(b.coneCount) {
        let face = b.cone[i]
        if face.pointee.mark == B3_MARK_VISIBLE && face.pointee.flipped {
            face.pointee.flipped = false

            var bestArea: Float = 0
            var bestEdge: UnsafeMutablePointer<b3QHHalfEdge>? = nil

            var edge = face.pointee.edge!
            repeat {
                let twin = edge.pointee.twin!
                let area = twin.pointee.face.pointee.area
                if area > bestArea {
                    bestArea = area
                    bestEdge = edge
                }

                edge = edge.pointee.next
            } while edge != face.pointee.edge

            B3_ASSERT(bestEdge != nil)
            b3HullBuilder_ConnectFaces(&b, bestEdge!)
            if b.failed {
                return
            }
        }
    }

    for i in 0 ..< Int(b.coneCount) {
        let face = b.cone[i]
        if face.pointee.mark == B3_MARK_VISIBLE {
            while b3HullBuilder_MergeConcave(&b, face) {}

            if b.failed {
                return
            }
        }
    }

    for i in 0 ..< Int(b.coneCount) {
        let face = b.cone[i]
        if face.pointee.mark == B3_MARK_VISIBLE {
            while b3HullBuilder_MergeCoplanar(&b, face) {}

            if b.failed {
                return
            }
        }
    }
}

func b3HullBuilder_ResolveVertices(_ b: inout b3HullBuilder) {
    var node = b.orphanedList.pointee.next!
    while node != b.orphanedList {
        let vertex = node
        node = node.pointee.next
        b3QHList_Remove(vertex)

        var maxDistance = b.minOutside
        var maxFace: UnsafeMutablePointer<b3QHFace>? = nil

        for i in 0 ..< Int(b.coneCount) {
            if b.cone[i].pointee.mark == B3_MARK_VISIBLE {
                let distance = b3PlaneSeparation(b.cone[i].pointee.plane, vertex.pointee.position)
                if distance > maxDistance {
                    maxDistance = distance
                    maxFace = b.cone[i]
                }
            }
        }

        if let maxFace {
            B3_ASSERT(maxFace.pointee.mark == B3_MARK_VISIBLE)
            b3QHList_PushBack(maxFace.pointee.conflictListHead, vertex)
            vertex.pointee.conflictFace = maxFace
            if maxDistance > maxFace.pointee.maxConflictDistance {
                maxFace.pointee.maxConflictDistance = maxDistance
                maxFace.pointee.maxConflict = vertex
            }
        }
        // Otherwise: vertex is interior to the hull. Its slot in the bump pool is abandoned.
    }

    B3_ASSERT(B3_LIST_EMPTY(b.orphanedList))
}

func b3HullBuilder_ResolveFaces(_ b: inout b3HullBuilder) {
    // Splice deleted faces out of the face list. Faces already retired by AbsorbFaces are no
    // longer on faceList, so guard with b3QHList_Contains before removing.
    var node = b.faceList.pointee.next!
    while node != b.faceList {
        let face = node
        node = node.pointee.next

        if face.pointee.mark == B3_MARK_DELETE && b3QHList_Contains(face) {
            B3_ASSERT(B3_LIST_EMPTY(face.pointee.conflictListHead))

            // Each half-edge is owned by exactly one face, so ring walks over the
            // dead region retire every interior edge exactly once. Merge deleted
            // faces are already off the face list.
            let start = face.pointee.edge!
            var edge = start
            repeat {
                let next = edge.pointee.next!
                b3HullBuilder_RetireEdge(&b, edge)
                edge = next
            } while edge != start

            b3HullBuilder_RetireFace(&b, face)
        }
    }

    for i in 0 ..< Int(b.coneCount) {
        let face = b.cone[i]
        if face.pointee.mark == B3_MARK_DELETE {
            continue
        }
        b3QHList_PushBack(b.faceList, face)
    }
}

func b3HullBuilder_AddVertexToHull(_ b: inout b3HullBuilder, _ vertex: UnsafeMutablePointer<b3QHVertex>) {
    let face = vertex.pointee.conflictFace!
    vertex.pointee.conflictFace = nil
    b3QHList_Remove(vertex)
    b3QHList_PushBack(b.vertexList, vertex)

    b.horizonCount = 0
    b3HullBuilder_BuildHorizon(&b, vertex, face)
    B3_ASSERT(b.horizonCount >= 3)

    b.coneCount = 0
    b3HullBuilder_BuildCone(&b, vertex)
    B3_ASSERT(b.coneCount >= 3)

    b3HullBuilder_MergeFaces(&b)
    if b.failed {
        return
    }

    b3HullBuilder_ResolveVertices(&b)
    b3HullBuilder_ResolveFaces(&b)
}

func b3HullBuilder_CleanHull(_ b: inout b3HullBuilder, _ origin: b3Vec3) {
    var faceCount: Int32 = 0
    var halfEdgeCount: Int32 = 0

    var face = b.faceList.pointee.next!
    while face != b.faceList {
        var edge = face.pointee.edge!

        repeat {
            edge.pointee.origin.pointee.reachable = true
            edge = edge.pointee.next
            halfEdgeCount += 1
        } while edge != face.pointee.edge

        face.pointee.plane.offset += b3Dot(face.pointee.plane.normal, origin)
        face.pointee.centroid = b3Add(face.pointee.centroid, origin)
        faceCount += 1

        face = face.pointee.next
    }

    var vertexCount: Int32 = 0
    var node = b.vertexList.pointee.next!
    while node != b.vertexList {
        let vertex = node
        node = node.pointee.next

        if !vertex.pointee.reachable {
            b3QHList_Remove(vertex)
        } else {
            vertex.pointee.position = b3Add(vertex.pointee.position, origin)
            vertexCount += 1
        }
    }

    b.interiorPoint = b3Add(b.interiorPoint, origin)

    b.finalVertexCount = vertexCount
    b.finalHalfEdgeCount = halfEdgeCount
    b.finalFaceCount = faceCount
}

func b3HullBuilder_IsConsistent(_ b: b3HullBuilder) -> Bool {
    let v = b.finalVertexCount
    let e = b.finalHalfEdgeCount / 2
    let f = b.finalFaceCount

    if v - e + f != 2 || f < 4 {
        return false
    }

    var face = b.faceList.pointee.next!
    while face != b.faceList {
        defer { face = face.pointee.next }

        if face.pointee.edge.pointee.face != face {
            return false
        }

        if !b3CheckConsistency(face) {
            return false
        }

        if b3PlaneSeparation(face.pointee.plane, b.interiorPoint) > 0 {
            return false
        }

        if face.pointee.mark != B3_MARK_VISIBLE {
            return false
        }

        var edge = face.pointee.edge!

        repeat {
            if edge.pointee.next.pointee.origin != edge.pointee.twin.pointee.origin {
                return false
            }
            if edge.pointee.prev.pointee.next != edge {
                return false
            }
            if edge.pointee.next.pointee.prev != edge {
                return false
            }
            if edge.pointee.twin.pointee.twin != edge {
                return false
            }
            if edge.pointee.face != face {
                return false
            }
            if b3DistanceSquared(edge.pointee.origin.pointee.position, edge.pointee.twin.pointee.origin.pointee.position) < 1000.0 * FLT_MIN {
                return false
            }

            edge = edge.pointee.next
        } while edge != face.pointee.edge
    }

    return true
}

/// Determine if this hull is too thin to be usable as a collision shape.
func b3HullBuilder_IsThin(_ b: b3HullBuilder) -> Bool {
    let first = b.vertexList.pointee.next!
    var lower = first.pointee.position
    var upper = first.pointee.position
    var vertex = b.vertexList.pointee.next!
    while vertex != b.vertexList {
        lower = b3Min(lower, vertex.pointee.position)
        upper = b3Max(upper, vertex.pointee.position)
        vertex = vertex.pointee.next
    }

    let extent = b3Sub(upper, lower)
    let maxExtent = b3MaxFloat(extent.x, b3MaxFloat(extent.y, extent.z))
    let minWidth = b3MaxFloat(0.001 * maxExtent, B3_LINEAR_SLOP)

    var face = b.faceList.pointee.next!
    while face != b.faceList {
        var width: Float = 0
        var vertex = b.vertexList.pointee.next!
        while vertex != b.vertexList {
            width = b3MaxFloat(width, -b3PlaneSeparation(face.pointee.plane, vertex.pointee.position))
            if width >= minWidth {
                break
            }
            vertex = vertex.pointee.next
        }

        if width < minWidth {
            return true
        }

        face = face.pointee.next
    }

    return false
}

/// Returns false if hull creation failed.
func b3HullBuilder_Construct(
    _ b: inout b3HullBuilder, _ points: UnsafePointer<b3Vec3>, _ pointCount: Int32, _ maxVertexCount: Int32,
    _ origin: b3Vec3, _ shiftedPoints: UnsafeMutablePointer<b3Vec3>
) -> Bool {
    if pointCount < 4 {
        return false
    }

    for i in 0 ..< Int(pointCount) {
        shiftedPoints[i] = b3Sub(points[i], origin)
    }

    b3HullBuilder_ComputeTolerance(&b, pointCount, shiftedPoints)
    let haveInitialHull = b3HullBuilder_BuildInitialHull(&b, pointCount, shiftedPoints)
    if haveInitialHull == false {
        return false
    }

    var budget = b3ClampInt(maxVertexCount - 4, 0, B3_HULL_MAX_COUNT - 4)

    var vertex = b3HullBuilder_NextConflictVertex(b)
    while let next = vertex, budget > 0 {
        b3HullBuilder_AddVertexToHull(&b, next)
        if b.failed {
            return false
        }

        vertex = b3HullBuilder_NextConflictVertex(b)
        budget -= 1
    }

    if b3HullBuilder_IsThin(b) {
        return false
    }

    b3HullBuilder_CleanHull(&b, origin)
    return b3HullBuilder_IsConsistent(b)
}

struct b3HullWorkSizes {
    // Input point count
    var N: Int32 = 0
    // Output point limit
    var M: Int32 = 0
    var vertexCapacity: Int32 = 0
    var edgeCapacity: Int32 = 0
    var faceCapacity: Int32 = 0
    var horizonCapacity: Int32 = 0
    var coneCapacity: Int32 = 0
    var mergedFacesCapacity: Int32 = 0
    var horizonStackCapacity: Int32 = 0
    var totalBytes: Int = 0

    var offsetVertex: Int = 0
    var offsetEdge: Int = 0
    var offsetFace: Int = 0
    var offsetConflictHeads: Int = 0
    var offsetSentinels: Int = 0
    var offsetHorizon: Int = 0
    var offsetCone: Int = 0
    var offsetMergedFaces: Int = 0
    var offsetHorizonStack: Int = 0
    var offsetShiftedPoints: Int = 0
}

/// As C's, with two more regions: the faces' conflict list heads and the
/// builder's three list sentinels.
func b3ComputeHullWorkSizes(_ pointCount: Int32, _ clampedMaxCount: Int32) -> b3HullWorkSizes {
    var s = b3HullWorkSizes()
    s.N = pointCount
    s.M = clampedMaxCount

    // Vertices: 4 initial hull vertices + at most one per remaining input point. No free list.
    s.vertexCapacity = pointCount + 4

    // Edges and faces use free-list recycling; capacity is proportional to live hull size.
    // edgeCapacity: peak is ~twice live edges plus cone edges. Minimum 48.
    s.edgeCapacity = b3MaxInt(48, 24 * s.M - 48)

    // faceCapacity: peak intermediate state live faces (<=2*M-4) plus full cone (<=3*M-6). Minimum 16.
    s.faceCapacity = b3MaxInt(16, 5 * s.M - 10)

    // Horizon/cone bounded by current half-edge count. Merged faces by face count.
    s.horizonCapacity = b3MaxInt(6, 3 * s.M - 6)
    s.coneCapacity = s.horizonCapacity
    s.mergedFacesCapacity = b3MaxInt(4, 2 * s.M - 4)

    // Horizon DFS depth is bounded by the number of live faces (Euler: <=2*M-4).
    s.horizonStackCapacity = b3MaxInt(4, 2 * s.M - 4)

    var offset = 0

    s.offsetVertex = offset
    offset = b3AlignUp8(offset + Int(s.vertexCapacity) * MemoryLayout<b3QHVertex>.stride)

    s.offsetEdge = offset
    offset = b3AlignUp8(offset + Int(s.edgeCapacity) * MemoryLayout<b3QHHalfEdge>.stride)

    s.offsetFace = offset
    offset = b3AlignUp8(offset + Int(s.faceCapacity) * MemoryLayout<b3QHFace>.stride)

    s.offsetConflictHeads = offset
    offset = b3AlignUp8(offset + Int(s.faceCapacity) * MemoryLayout<b3QHVertex>.stride)

    // orphanedList, vertexList, faceList
    s.offsetSentinels = offset
    offset = b3AlignUp8(offset + 2 * MemoryLayout<b3QHVertex>.stride + MemoryLayout<b3QHFace>.stride)

    s.offsetHorizon = offset
    offset = b3AlignUp8(offset + Int(s.horizonCapacity) * MemoryLayout<UnsafeMutablePointer<b3QHHalfEdge>>.stride)

    s.offsetCone = offset
    offset = b3AlignUp8(offset + Int(s.coneCapacity) * MemoryLayout<UnsafeMutablePointer<b3QHFace>>.stride)

    s.offsetMergedFaces = offset
    offset = b3AlignUp8(offset + Int(s.mergedFacesCapacity) * MemoryLayout<UnsafeMutablePointer<b3QHFace>>.stride)

    s.offsetHorizonStack = offset
    offset = b3AlignUp8(offset + Int(s.horizonStackCapacity) * MemoryLayout<b3HorizonFrame>.stride)

    s.offsetShiftedPoints = offset
    offset += Int(pointCount) * MemoryLayout<b3Vec3>.stride

    s.totalBytes = offset
    return s
}

extension b3HullBuilder {

    /// Box3D's `b3HullBuilder_Init`.
    init(_ mem: UnsafeMutableRawPointer, _ s: b3HullWorkSizes) {
        let sentinels = mem + s.offsetSentinels
        orphanedList = sentinels.bindMemory(to: b3QHVertex.self, capacity: 2)
        vertexList = orphanedList + 1
        faceList = (sentinels + 2 * MemoryLayout<b3QHVertex>.stride).bindMemory(to: b3QHFace.self, capacity: 1)
        orphanedList.pointee = b3QHVertex(prev: nil, next: nil, conflictFace: nil, position: b3Vec3(), finalIndex: B3_NULL_INDEX, reachable: false)
        vertexList.pointee = orphanedList.pointee
        faceList.pointee = b3QHFace(
            prev: nil, next: nil, edge: nil, mark: 0, area: 0, plane: b3Plane(), centroid: b3Vec3(), maxConflictDistance: 0,
            conflictListHead: nil, maxConflict: nil, finalIndex: B3_NULL_INDEX, flipped: false
        )
        b3QHList_Init(orphanedList)
        b3QHList_Init(vertexList)
        b3QHList_Init(faceList)

        vertexBase = (mem + s.offsetVertex).bindMemory(to: b3QHVertex.self, capacity: Int(s.vertexCapacity))
        vertexCapacity = s.vertexCapacity

        edgeBase = (mem + s.offsetEdge).bindMemory(to: b3QHHalfEdge.self, capacity: Int(s.edgeCapacity))
        edgeCapacity = s.edgeCapacity

        faceBase = (mem + s.offsetFace).bindMemory(to: b3QHFace.self, capacity: Int(s.faceCapacity))
        faceCapacity = s.faceCapacity

        conflictHeads = (mem + s.offsetConflictHeads).bindMemory(to: b3QHVertex.self, capacity: Int(s.faceCapacity))

        horizon = (mem + s.offsetHorizon).bindMemory(to: UnsafeMutablePointer<b3QHHalfEdge>.self, capacity: Int(s.horizonCapacity))
        horizonCapacity = s.horizonCapacity

        cone = (mem + s.offsetCone).bindMemory(to: UnsafeMutablePointer<b3QHFace>.self, capacity: Int(s.coneCapacity))
        coneCapacity = s.coneCapacity

        mergedFaces = (mem + s.offsetMergedFaces).bindMemory(to: UnsafeMutablePointer<b3QHFace>.self, capacity: Int(s.mergedFacesCapacity))
        mergedFacesCapacity = s.mergedFacesCapacity

        horizonStack = (mem + s.offsetHorizonStack).bindMemory(to: b3HorizonFrame.self, capacity: Int(s.horizonStackCapacity))
        horizonStackCapacity = s.horizonStackCapacity
    }
}
