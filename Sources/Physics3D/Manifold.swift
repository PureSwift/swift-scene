//
//  Manifold.swift
//  Physics3D
//
//  Box3D's manifold.h and manifold.c: the separating axis and clip vertex
//  types and the feature pair, incident face and polygon clipping helpers
//  the convex manifolds are built with. SPDX-FileCopyrightText: 2026 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  Dirk Gregorius contributed portions of this code.
//
//  The other functions manifold.h declares are defined elsewhere and ported
//  with their files: b3ComputeSeparatingAxis* and b3CollideHullsAtWidth in
//  convex_manifold.c, b3BuildTriangleAnd*FaceContact in triangle_manifold.c.
//

let B3_MAX_CLIP_POINTS: Int32 = 64

struct b3SeparatingAxis: Sendable {
    var normal: b3Vec3
    var separation: Float
    var indexA: Int32
    var indexB: Int32
    var type: b3SeparatingFeature

    @inline(__always)
    init(normal: b3Vec3 = b3Vec3(), separation: Float = 0, indexA: Int32 = 0, indexB: Int32 = 0, type: b3SeparatingFeature = b3_invalidAxis) {
        self.normal = normal
        self.separation = separation
        self.indexA = indexA
        self.indexB = indexB
        self.type = type
    }
}

struct b3AxisQuery: Sendable {
    var faceA: b3SeparatingAxis
    var faceB: b3SeparatingAxis
    var edge: b3SeparatingAxis
    var separatedFeature: b3SeparatingFeature

    @inline(__always)
    init(faceA: b3SeparatingAxis = b3SeparatingAxis(), faceB: b3SeparatingAxis = b3SeparatingAxis(), edge: b3SeparatingAxis = b3SeparatingAxis(), separatedFeature: b3SeparatingFeature = b3_invalidAxis) {
        self.faceA = faceA
        self.faceB = faceB
        self.edge = edge
        self.separatedFeature = separatedFeature
    }
}

struct b3ClipVertex: Sendable {
    var position: b3Vec3
    var separation: Float
    var pair: b3FeaturePair

    @inline(__always)
    init(position: b3Vec3 = b3Vec3(), separation: Float = 0, pair: b3FeaturePair = b3FeaturePair()) {
        self.position = position
        self.separation = separation
        self.pair = pair
    }
}

struct b3FeatureOwner: RawRepresentable, Equatable, Sendable {
    var rawValue: UInt32

    @inline(__always)
    init(rawValue: UInt32) {
        self.rawValue = rawValue
    }
}

let b3_featureShapeA = b3FeatureOwner(rawValue: 0)
let b3_featureShapeB = b3FeatureOwner(rawValue: 1)

// For single point contact, such as sphere-sphere, sphere-capsule, sphere-triangle
let b3FeaturePair_single = b3FeaturePair()

@inline(__always)
func b3MakeFeatureId(_ pair: b3FeaturePair) -> UInt32 {
    (UInt32(pair.owner1) << 24) | (UInt32(pair.index1) << 16) | (UInt32(pair.owner2) << 8) | UInt32(pair.index2)
}

@inline(__always)
func b3GetBestAxis(_ query: b3AxisQuery) -> b3SeparatingAxis {
    B3_VALIDATE(query.faceA.type == b3_faceAxisA)
    B3_VALIDATE(query.edge.type == b3_edgePairAxis)
    B3_VALIDATE(query.faceB.type == b3_faceAxisB)

    if query.faceA.separation > query.faceB.separation {
        if query.edge.separation > query.faceA.separation {
            return query.edge
        }

        return query.faceA
    }

    if query.edge.separation > query.faceB.separation {
        return query.edge
    }

    return query.faceB
}

// This was extended to make the wedge shape get the correct incident face.
// Instead of looking directly for the most anti-parallel face, we first find the closest vertex (passed in).
// Then we look for all edges coming out of that vertex and look for the edge that is
// most perpendicular to the reference normal.
// Then from that edge, we select the adjacent face that is most anti-parallel to the reference normal.
func b3FindIncidentFace(_ hull: UnsafePointer<b3HullData>, _ refNormal: b3Vec3, _ vertexIndex: Int32) -> Int32 {
    B3_ASSERT(0 <= vertexIndex && vertexIndex < hull.pointee.vertexCount)

    let vertices = b3GetHullVertices(hull)!
    let edges = b3GetHullEdges(hull)!
    let planes = b3GetHullPlanes(hull)!
    let points = b3GetHullPoints(hull)!

    var minEdgeIndex: Int32 = -1
    var minEdgeProjection = FLT_MAX

    let vertex = vertices[Int(vertexIndex)]

    var edgeIndex = Int32(vertex.edge)
    var edge = edges[Int(edgeIndex)]
    let edgeOrigin = points[Int(edge.origin)]
    B3_ASSERT(Int32(edge.origin) == vertexIndex)

    repeat {
        let twin = edges[Int(edge.twin)]
        let twinOrigin = points[Int(twin.origin)]

        let axis = b3Normalize(b3Sub(twinOrigin, edgeOrigin))
        let edgeProjection = b3AbsFloat(b3Dot(axis, refNormal))
        if edgeProjection < minEdgeProjection {
            minEdgeIndex = edgeIndex
            minEdgeProjection = edgeProjection
        }

        edgeIndex = Int32(twin.next)
        edge = edges[Int(edgeIndex)]
        B3_ASSERT(Int32(edge.origin) == vertexIndex)
    } while edgeIndex != Int32(vertex.edge)
    B3_ASSERT(minEdgeIndex >= 0)

    let minEdge = edges[Int(minEdgeIndex)]
    let minFaceIndex1 = Int32(minEdge.face)
    let minPlane1 = planes[Int(minFaceIndex1)]

    let minTwin = edges[Int(minEdge.twin)]
    let minFaceIndex2 = Int32(minTwin.face)
    let minPlane2 = planes[Int(minFaceIndex2)]

    return b3Dot(minPlane1.normal, refNormal) < b3Dot(minPlane2.normal, refNormal) ? minFaceIndex1 : minFaceIndex2
}

func b3MakeFeaturePair(_ owner1: b3FeatureOwner, _ index1: Int32, _ owner2: b3FeatureOwner, _ index2: Int32) -> b3FeaturePair {
    B3_ASSERT(0 <= index1 && index1 <= Int32(UInt8.max))
    B3_ASSERT(0 <= index2 && index2 <= Int32(UInt8.max))

    var pair = b3FeaturePair()
    pair.index1 = UInt8(truncatingIfNeeded: index1)
    pair.owner1 = UInt8(truncatingIfNeeded: owner1.rawValue)
    pair.index2 = UInt8(truncatingIfNeeded: index2)
    pair.owner2 = UInt8(truncatingIfNeeded: owner2.rawValue)
    return pair
}

// This logic seems wrong but it is designed so that choosing
// face A or B as the reference face does not change the resulting
// feature pair. This way the contact impulses are persisted even
// if there is reference face flip-flop. This is verified in the
// HullAndHull sample using the b3SATCache with a manual feature
// specified such as b3_manualFaceAxisA.
func b3FlipPair(_ pair: b3FeaturePair) -> b3FeaturePair {
    B3_ASSERT(pair.owner1 == 0 || pair.owner1 == 1)
    B3_ASSERT(pair.owner2 == 0 || pair.owner2 == 1)
    var pair = pair
    B3_SWAP(&pair.owner1, &pair.owner2)
    pair.owner1 = 1 &- pair.owner1
    pair.owner2 = 1 &- pair.owner2
    B3_SWAP(&pair.index1, &pair.index2)
    return pair
}

/// Box3D compiles this only with `B3_ENABLE_VALIDATION`, which is off, as
/// `B3_VALIDATE` is.
func b3ValidatePolygon(_ polygon: UnsafePointer<b3ClipVertex>, _ count: Int32) -> Bool {
    // Empty polygons are valid (we can clip away all points when re-constructing manifolds from cache)
    if count == 0 {
        return true
    }

    // Validate that incoming and outgoing edges match
    var vertex1 = polygon[Int(count) - 1]
    for i in 0 ..< Int(count) {
        let vertex2 = polygon[i]

        if vertex1.pair.owner2 != vertex2.pair.owner1 {
            return false
        }

        if vertex1.pair.index2 != vertex2.pair.index1 {
            return false
        }

        vertex1 = vertex2
    }

    return true
}

/// Clips a polygon of `count` vertices against a plane into `out`, which
/// must have room for `2 * count` vertices, and returns the out count.
func b3ClipPolygon(_ out: UnsafeMutablePointer<b3ClipVertex>, _ polygon: UnsafePointer<b3ClipVertex>, _ count: Int32, _ clipPlane: b3Plane, _ edge: Int32, _ refPlane: b3Plane) -> Int32 {
    B3_ASSERT(count >= 3)

    var vertex1 = polygon[Int(count) - 1]
    var distance1 = b3PlaneSeparation(clipPlane, vertex1.position)
    var outCount = 0

    for index in 0 ..< Int(count) {
        let vertex2 = polygon[index]
        let distance2 = b3PlaneSeparation(clipPlane, vertex2.position)

        // Clip edge against plane (Sutherland-Hodgman clipping)
        if distance1 <= 0 && distance2 <= 0 {
            // Both vertices are behind the plane - keep vertex2
            out[outCount] = vertex2
            outCount += 1
        } else if distance1 <= 0 && distance2 > 0 {
            // Vertex1 is behind of the plane, vertex2 is in front -> intersection point
            let fraction = distance1 / (distance1 - distance2)
            let position = b3MulAdd(vertex1.position, fraction, b3Sub(vertex2.position, vertex1.position))

            // Keep intersection point and adjust outgoing edge
            var vertex = b3ClipVertex()
            vertex.position = position
            vertex.separation = b3PlaneSeparation(refPlane, position)
            vertex.pair = vertex2.pair
            vertex.pair.owner2 = UInt8(truncatingIfNeeded: b3_featureShapeA.rawValue)
            vertex.pair.index2 = UInt8(truncatingIfNeeded: edge)
            out[outCount] = vertex
            outCount += 1
        } else if distance2 <= 0 && distance1 > 0 {
            // Vertex1 is in front, vertex2 is behind of the plane, -> intersection point
            let fraction = distance1 / (distance1 - distance2)
            let position = b3MulAdd(vertex1.position, fraction, b3Sub(vertex2.position, vertex1.position))

            // Keep intersection point and adjust incoming edge
            var vertex = b3ClipVertex()
            vertex.position = position
            vertex.separation = b3PlaneSeparation(refPlane, position)
            vertex.pair = vertex1.pair
            vertex.pair.owner1 = UInt8(truncatingIfNeeded: b3_featureShapeA.rawValue)
            vertex.pair.index1 = UInt8(truncatingIfNeeded: edge)
            out[outCount] = vertex
            outCount += 1

            // And also keep vertex2
            out[outCount] = vertex2
            outCount += 1
        }

        // Keep vertex2 as starting vertex for next edge
        vertex1 = vertex2
        distance1 = distance2
    }

    B3_VALIDATE(b3ValidatePolygon(out, Int32(outCount)))

    return Int32(outCount)
}
