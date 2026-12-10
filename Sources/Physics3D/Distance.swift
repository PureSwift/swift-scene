//
//  Distance.swift
//  Physics3D
//
//  Box3D's distance.c: GJK distance, shape cast and time of impact.
//  SPDX-FileCopyrightText: 2026 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  Dirk Gregorius contributed portions of this code.
//
//  A C pointer to a value the function only reads is the value here; a
//  pointer the function writes through is `inout`. The separation function
//  keeps C's pointers to its proxies, as it holds them, not copies.
//

let B3_MAX_SIMPLEX_VERTICES: Int32 = 4
let B3_MAX_GJK_ITERATIONS: Int32 = 32

// MARK: Support

/// The index of the proxy's point furthest along `axis`.
func b3GetProxySupport(_ proxy: b3ShapeProxy, _ axis: b3Vec3) -> Int32 {
    let count = proxy.count
    B3_ASSERT(count > 0)
    B3_ASSERT(proxy.points != nil)
    let points = proxy.points!

    // We move the first vertex into the origin for improved precision.
    // This is necessary since we don't have shape transforms and
    // vertices can potentially be far away from the origin (large).
    let origin = points[0]
    var maxIndex: Int32 = 0
    var maxProjection: Float = 0.0

    var index: Int32 = 1
    while index < count {
        // We subtract the first vertex since we are shifting into the origin.
        let projection = b3Dot(axis, b3Sub(points[Int(index)], origin))
        if projection > maxProjection {
            maxIndex = index
            maxProjection = projection
        }
        index += 1
    }

    return maxIndex
}

/// The index of the point furthest along `axis`.
func b3GetPointSupport(_ points: UnsafePointer<b3Vec3>, _ count: Int32, _ axis: b3Vec3) -> Int32 {
    B3_ASSERT(count > 0)

    // We move the first vertex into the origin for improved precision.
    // This is necessary since we don't have shape transforms and
    // vertices can potentially be far away from the origin (large).
    let origin = points[0]
    var maxIndex: Int32 = 0
    var maxProjection: Float = 0.0

    var index: Int32 = 1
    while index < count {
        // We subtract the first vertex since we are shifting into the origin.
        let projection = b3Dot(axis, b3Sub(points[Int(index)], origin))
        if projection > maxProjection {
            maxIndex = index
            maxProjection = projection
        }
        index += 1
    }

    return maxIndex
}

// MARK: Barycentric coordinates

/// C's `float out[3]`: the last element is the divisor.
func b3BarycentricCoordsEdge(_ out: inout (Float, Float, Float), _ a: b3Vec3, _ b: b3Vec3) {
    let ab = b3Sub(b, a)

    // Last element is divisor
    let divisor = b3Dot(ab, ab)

    out.0 = b3Dot(b, ab)
    out.1 = -b3Dot(a, ab)
    out.2 = divisor
}

/// C's `float out[4]`: the last element is the divisor.
func b3BarycentricCoordsTri(_ out: inout (Float, Float, Float, Float), _ a: b3Vec3, _ b: b3Vec3, _ c: b3Vec3) {
    let ab = b3Sub(b, a)
    let ac = b3Sub(c, a)

    let bXC = b3Cross(b, c)
    let cXA = b3Cross(c, a)
    let aXB = b3Cross(a, b)

    let abXAc = b3Cross(ab, ac)

    // Last element is divisor
    let divisor = b3Dot(abXAc, abXAc)

    out.0 = b3Dot(bXC, abXAc)
    out.1 = b3Dot(cXA, abXAc)
    out.2 = b3Dot(aXB, abXAc)
    out.3 = divisor
}

/// C's `float out[5]`: the last element is the divisor, forced to be positive.
func b3BarycentricCoordsTet(_ out: inout (Float, Float, Float, Float, Float), _ a: b3Vec3, _ b: b3Vec3, _ c: b3Vec3, _ d: b3Vec3) {
    let ab = b3Sub(b, a)
    let ac = b3Sub(c, a)
    let ad = b3Sub(d, a)

    // Last element is divisor (forced to be positive)
    let divisor = b3ScalarTripleProduct(ab, ac, ad)

    let sign: Float = divisor < 0.0 ? -1.0 : 1.0
    out.0 = sign * b3ScalarTripleProduct(b, c, d)
    out.1 = sign * b3ScalarTripleProduct(a, d, c)
    out.2 = sign * b3ScalarTripleProduct(a, b, d)
    out.3 = sign * b3ScalarTripleProduct(a, c, b)
    out.4 = sign * divisor
}

// MARK: Simplex

func b3GetMetric(_ simplex: b3Simplex) -> Float {
    let count = simplex.count
    B3_ASSERT(1 <= count && count <= 4)

    let vertices = simplex.vertices

    switch count {
    case 1:
        return 0.0

    case 2:
        let a = vertices[0].w
        let b = vertices[1].w
        return b3Distance(a, b)

    case 3:
        let a = vertices[0].w
        let b = vertices[1].w
        let c = vertices[2].w
        return b3Length(b3Cross(b3Sub(b, a), b3Sub(c, a))) / 2.0

    case 4:
        let a = vertices[0].w
        let b = vertices[1].w
        let c = vertices[2].w
        let d = vertices[3].w
        return b3ScalarTripleProduct(b3Sub(b, a), b3Sub(c, a), b3Sub(d, a)) / 6.0

    default:
        B3_ASSERT(false) // Should never get here!
    }

    return 0.0
}

func b3WriteCache(_ cache: inout b3SimplexCache, _ simplex: b3Simplex) {
    let count = simplex.count
    cache.metric = b3GetMetric(simplex)
    cache.count = UInt16(truncatingIfNeeded: count)
    var index = 0
    while index < Int(count) {
        cache.indexA[index] = UInt8(truncatingIfNeeded: simplex.vertices[index].indexA)
        cache.indexB[index] = UInt8(truncatingIfNeeded: simplex.vertices[index].indexB)
        index += 1
    }
}

func b3SolveSimplex2(_ simplex: inout b3Simplex) -> Bool {
    B3_ASSERT(simplex.count == 2)

    // Vertex regions
    let a = simplex.vertices[0].w
    let b = simplex.vertices[1].w
    let ab = b3Sub(b, a)

    // Last element is divisor
    let divisor = b3Dot(ab, ab)

    let u = b3Dot(b, ab)
    let v = -b3Dot(a, ab)

    // V( A )
    if v <= 0.0 {
        // Reduce simplex
        simplex.count = 1
        simplex.vertices[0].a = 1.0

        return true
    }

    // V( B )
    if u <= 0.0 {
        // Reduce simplex
        simplex.count = 1
        simplex.vertices[0] = simplex.vertices[1]
        simplex.vertices[0].a = 1.0

        return true
    }

    // Edge region
    if divisor <= 0.0 {
        return false
    }

    // VR( AB )
    let denominator = 1.0 / divisor
    simplex.vertices[0].a = denominator * u
    simplex.vertices[1].a = denominator * v

    return true
}

/// Reduces the simplex to the edge `v1`, `v2` with the edge's barycentric
/// coordinates `w`, as each edge region of the solvers does.
@inline(__always)
private func b3ReduceToEdge(_ simplex: inout b3Simplex, _ v1: b3SimplexVertex, _ v2: b3SimplexVertex, _ w: (Float, Float, Float)) -> Bool {
    // Reduce simplex
    simplex.count = 2
    simplex.vertices[0] = v1
    simplex.vertices[1] = v2

    // Normalize
    let divisor = w.2
    if divisor <= 0.0 {
        return false
    }

    simplex.vertices[0].a = w.0 / divisor
    simplex.vertices[1].a = w.1 / divisor

    return true
}

/// Reduces the simplex to the triangle `v1`, `v2`, `v3` with the triangle's
/// barycentric coordinates `w`, as each face region of the tetrahedron solver does.
@inline(__always)
private func b3ReduceToTriangle(
    _ simplex: inout b3Simplex, _ v1: b3SimplexVertex, _ v2: b3SimplexVertex, _ v3: b3SimplexVertex, _ w: (Float, Float, Float, Float)
) -> Bool {
    // Reduce simplex
    simplex.count = 3
    simplex.vertices[0] = v1
    simplex.vertices[1] = v2
    simplex.vertices[2] = v3

    // Normalize
    let divisor = w.3
    if divisor <= 0.0 {
        return false
    }

    simplex.vertices[0].a = w.0 / divisor
    simplex.vertices[1].a = w.1 / divisor
    simplex.vertices[2].a = w.2 / divisor

    return true
}

/// Reduces the simplex to the vertex `v`.
@inline(__always)
private func b3ReduceToVertex(_ simplex: inout b3Simplex, _ v: b3SimplexVertex) -> Bool {
    // Reduce simplex
    simplex.count = 1
    simplex.vertices[0] = v
    simplex.vertices[0].a = 1.0

    return true
}

func b3SolveSimplex3(_ simplex: inout b3Simplex) -> Bool {
    B3_ASSERT(simplex.count == 3)

    // Get simplex (be aware of aliasing here!)
    let v1 = simplex.vertices[0]
    let v2 = simplex.vertices[1]
    let v3 = simplex.vertices[2]

    // Vertex regions
    var wAB: (Float, Float, Float) = (0, 0, 0)
    var wBC: (Float, Float, Float) = (0, 0, 0)
    var wCA: (Float, Float, Float) = (0, 0, 0)
    b3BarycentricCoordsEdge(&wAB, v1.w, v2.w)
    b3BarycentricCoordsEdge(&wBC, v2.w, v3.w)
    b3BarycentricCoordsEdge(&wCA, v3.w, v1.w)

    // VR( A )
    if wAB.1 <= 0.0 && wCA.0 <= 0.0 {
        return b3ReduceToVertex(&simplex, v1)
    }

    // VR( B )
    if wBC.1 <= 0.0 && wAB.0 <= 0.0 {
        return b3ReduceToVertex(&simplex, v2)
    }

    // VR( C )
    if wCA.1 <= 0.0 && wBC.0 <= 0.0 {
        return b3ReduceToVertex(&simplex, v3)
    }

    // Edge regions
    var wABC: (Float, Float, Float, Float) = (0, 0, 0, 0)
    b3BarycentricCoordsTri(&wABC, v1.w, v2.w, v3.w)

    // VR( AB )
    if wABC.2 <= 0.0 && wAB.0 > 0.0 && wAB.1 > 0.0 {
        return b3ReduceToEdge(&simplex, v1, v2, wAB)
    }

    // VR( BC )
    if wABC.0 <= 0.0 && wBC.0 > 0.0 && wBC.1 > 0.0 {
        return b3ReduceToEdge(&simplex, v2, v3, wBC)
    }

    // VR( CA )
    if wABC.1 <= 0.0 && wCA.0 > 0.0 && wCA.1 > 0.0 {
        return b3ReduceToEdge(&simplex, v3, v1, wCA)
    }

    // Face region
    let divisor = wABC.3
    if divisor <= 0.0 {
        return false
    }

    // VR( ABC )
    simplex.vertices[0].a = wABC.0 / divisor
    simplex.vertices[1].a = wABC.1 / divisor
    simplex.vertices[2].a = wABC.2 / divisor

    return true
}

func b3SolveSimplex4(_ simplex: inout b3Simplex) -> Bool {
    // Get simplex (be aware of aliasing here!)
    B3_ASSERT(simplex.count == 4)
    let vertexA = simplex.vertices[0]
    let vertexB = simplex.vertices[1]
    let vertexC = simplex.vertices[2]
    let vertexD = simplex.vertices[3]

    // Vertex region
    var wAB: (Float, Float, Float) = (0, 0, 0)
    var wAC: (Float, Float, Float) = (0, 0, 0)
    var wAD: (Float, Float, Float) = (0, 0, 0)
    var wBC: (Float, Float, Float) = (0, 0, 0)
    var wCD: (Float, Float, Float) = (0, 0, 0)
    var wDB: (Float, Float, Float) = (0, 0, 0)
    b3BarycentricCoordsEdge(&wAB, vertexA.w, vertexB.w)
    b3BarycentricCoordsEdge(&wAC, vertexA.w, vertexC.w)
    b3BarycentricCoordsEdge(&wAD, vertexA.w, vertexD.w)
    b3BarycentricCoordsEdge(&wBC, vertexB.w, vertexC.w)
    b3BarycentricCoordsEdge(&wCD, vertexC.w, vertexD.w)
    b3BarycentricCoordsEdge(&wDB, vertexD.w, vertexB.w)

    // VR( A )
    if wAB.1 <= 0.0 && wAC.1 <= 0.0 && wAD.1 <= 0.0 {
        return b3ReduceToVertex(&simplex, vertexA)
    }

    // VR( B )
    if wAB.0 <= 0.0 && wDB.0 <= 0.0 && wBC.1 <= 0.0 {
        return b3ReduceToVertex(&simplex, vertexB)
    }

    // VR( C )
    if wAC.0 <= 0.0 && wBC.0 <= 0.0 && wCD.1 <= 0.0 {
        return b3ReduceToVertex(&simplex, vertexC)
    }

    // VR( D )
    if wAD.0 <= 0.0 && wCD.0 <= 0.0 && wDB.1 <= 0.0 {
        return b3ReduceToVertex(&simplex, vertexD)
    }

    // Edge region
    var wACB: (Float, Float, Float, Float) = (0, 0, 0, 0)
    var wABD: (Float, Float, Float, Float) = (0, 0, 0, 0)
    var wADC: (Float, Float, Float, Float) = (0, 0, 0, 0)
    var wBCD: (Float, Float, Float, Float) = (0, 0, 0, 0)
    b3BarycentricCoordsTri(&wACB, vertexA.w, vertexC.w, vertexB.w)
    b3BarycentricCoordsTri(&wABD, vertexA.w, vertexB.w, vertexD.w)
    b3BarycentricCoordsTri(&wADC, vertexA.w, vertexD.w, vertexC.w)
    b3BarycentricCoordsTri(&wBCD, vertexB.w, vertexC.w, vertexD.w)

    // VR( AB )
    if wABD.2 <= 0.0 && wACB.1 <= 0.0 && wAB.0 > 0.0 && wAB.1 > 0.0 {
        return b3ReduceToEdge(&simplex, vertexA, vertexB, wAB)
    }

    // VR( AC )
    if wACB.2 <= 0.0 && wADC.1 <= 0.0 && wAC.0 > 0.0 && wAC.1 > 0.0 {
        return b3ReduceToEdge(&simplex, vertexA, vertexC, wAC)
    }

    // VR( AD )
    if wADC.2 <= 0.0 && wABD.1 <= 0.0 && wAD.0 > 0.0 && wAD.1 > 0.0 {
        return b3ReduceToEdge(&simplex, vertexA, vertexD, wAD)
    }

    // VR( BC )
    if wACB.0 <= 0.0 && wBCD.2 <= 0.0 && wBC.0 > 0.0 && wBC.1 > 0.0 {
        return b3ReduceToEdge(&simplex, vertexB, vertexC, wBC)
    }

    // VR( CD )
    if wADC.0 <= 0.0 && wBCD.0 <= 0.0 && wCD.0 > 0.0 && wCD.1 > 0.0 {
        return b3ReduceToEdge(&simplex, vertexC, vertexD, wCD)
    }

    // VR( DB )
    if wABD.0 <= 0.0 && wBCD.1 <= 0.0 && wDB.0 > 0.0 && wDB.1 > 0.0 {
        return b3ReduceToEdge(&simplex, vertexD, vertexB, wDB)
    }

    // Face regions
    var wABCD: (Float, Float, Float, Float, Float) = (0, 0, 0, 0, 0)
    b3BarycentricCoordsTet(&wABCD, vertexA.w, vertexB.w, vertexC.w, vertexD.w)

    // VR( ACB )
    if wABCD.3 < 0.0 && wACB.0 > 0.0 && wACB.1 > 0.0 && wACB.2 > 0.0 {
        return b3ReduceToTriangle(&simplex, vertexA, vertexC, vertexB, wACB)
    }

    // VR( ABD )
    if wABCD.2 < 0.0 && wABD.0 > 0.0 && wABD.1 > 0.0 && wABD.2 > 0.0 {
        return b3ReduceToTriangle(&simplex, vertexA, vertexB, vertexD, wABD)
    }

    // VR( ADC )
    if wABCD.1 < 0.0 && wADC.0 > 0.0 && wADC.1 > 0.0 && wADC.2 > 0.0 {
        return b3ReduceToTriangle(&simplex, vertexA, vertexD, vertexC, wADC)
    }

    // VR( BCD )
    if wABCD.0 < 0.0 && wBCD.0 > 0.0 && wBCD.1 > 0.0 && wBCD.2 > 0.0 {
        return b3ReduceToTriangle(&simplex, vertexB, vertexC, vertexD, wBCD)
    }

    // *** Inside tetrahedron ***
    let divisor = wABCD.4
    if divisor <= 0.0 {
        return false
    }

    // VR( ABCD )
    simplex.vertices[0].a = wABCD.0 / divisor
    simplex.vertices[1].a = wABCD.1 / divisor
    simplex.vertices[2].a = wABCD.2 / divisor
    simplex.vertices[3].a = wABCD.3 / divisor

    return true
}

func b3ComputeWitnessPoints(_ simplex: b3Simplex, _ vertexA: inout b3Vec3, _ vertexB: inout b3Vec3) {
    let vs = simplex.vertices
    let count = simplex.count
    B3_ASSERT(1 <= count && count <= 4)

    switch count {
    case 1:
        vertexA = vs[0].wA
        vertexB = vs[0].wB

    case 2:
        vertexA = b3Blend2(vs[0].a, vs[0].wA, vs[1].a, vs[1].wA)
        vertexB = b3Blend2(vs[0].a, vs[0].wB, vs[1].a, vs[1].wB)

    case 3:
        vertexA = b3Blend3(vs[0].a, vs[0].wA, vs[1].a, vs[1].wA, vs[2].a, vs[2].wA)
        vertexB = b3Blend3(vs[0].a, vs[0].wB, vs[1].a, vs[1].wB, vs[2].a, vs[2].wB)

    case 4:
        // Force identical points and *zero* distance
        let sum = b3Add(b3Blend2(vs[0].a, vs[0].wA, vs[1].a, vs[1].wA), b3Blend2(vs[2].a, vs[2].wA, vs[3].a, vs[3].wA))
        vertexA = sum
        vertexB = sum

    default:
        B3_ASSERT(false) // Should never get here!
    }
}

// MARK: Distance

/// Compute the closest points between two shapes represented as point clouds.
/// b3SimplexCache cache is input/output. On the first call set b3SimplexCache.count to zero.
/// The query runs in frame A, so the witness points and normal are returned in frame A.
/// The underlying GJK algorithm may be debugged by passing in debug simplexes and capacity. You may pass in nil and 0
/// for these.
public func b3ShapeDistance(
    _ input: b3DistanceInput,
    _ cache: inout b3SimplexCache,
    _ simplexes: UnsafeMutablePointer<b3Simplex>?,
    _ simplexCapacity: Int32
) -> b3DistanceOutput {
    // The query runs in frame A using the relative pose of B in A.
    let xf = input.transform

    // Use matrices for faster math
    let m = b3MakeMatrixFromQuat(xf.q)
    let mt = b3Transpose(m)

    let proxyA = input.proxyA
    let proxyB = input.proxyB
    let pointsA = proxyA.points!
    let pointsB = proxyB.points!

    // Compute initial simplex from cache
    B3_ASSERT(Int32(cache.count) <= B3_MAX_SIMPLEX_VERTICES)

    var simplex = b3Simplex()

    simplex.count = Int32(cache.count)
    var i = 0
    while i < Int(cache.count) {
        let index1 = Int32(cache.indexA[i])
        let index2 = Int32(cache.indexB[i])

        B3_ASSERT(0 <= index1 && index1 < proxyA.count)
        B3_ASSERT(0 <= index2 && index2 < proxyB.count)

        let vertex1 = pointsA[Int(index1)]
        let vertex2 = b3Add(b3MulMV(m, pointsB[Int(index2)]), xf.p)

        simplex.vertices[i].indexA = index1
        simplex.vertices[i].indexB = index2
        simplex.vertices[i].wA = vertex1
        simplex.vertices[i].wB = vertex2
        simplex.vertices[i].w = b3Sub(vertex2, vertex1)
        simplex.vertices[i].a = 0.0
        i += 1
    }

    // Compute the new simplex metric, if it is substantially
    // different than the old metric flush the simplex.
    if simplex.count > 0 {
        let metric1 = cache.metric
        let metric2 = b3GetMetric(simplex)

        // todo the tetrahedron metric can be negative
        if 2.0 * metric1 < metric2 || metric2 < 0.5 * metric1 || metric2 < FLT_EPSILON {
            // Flush the simplex
            simplex.count = 0
        }
    }

    // If the cache is invalid or empty
    if simplex.count == 0 {
        let vertex1 = pointsA[0]
        let vertex2 = b3Add(b3MulMV(m, pointsB[0]), xf.p)

        simplex.count = 1
        simplex.vertices[0].indexA = 0
        simplex.vertices[0].indexB = 0
        simplex.vertices[0].wA = vertex1
        simplex.vertices[0].wB = vertex2
        simplex.vertices[0].w = b3Sub(vertex2, vertex1)
        simplex.vertices[0].a = 0.0
    }

    var backup = b3Simplex()

    var simplexIndex: Int32 = 0
    if let simplexes, simplexIndex < simplexCapacity {
        simplexes[Int(simplexIndex)] = simplex
        simplexIndex += 1
    }

    var distanceOutput = b3DistanceOutput()

    // Keep track of squared distance
    var distanceSq = FLT_MAX

    var normal = b3Vec3_zero

    // Run GJK
    var iteration: Int32 = 0
    while iteration < B3_MAX_GJK_ITERATIONS {
        // Solve simplex
        var solved = false
        switch simplex.count {
        case 1:
            simplex.vertices[0].a = 1.0
            solved = true

        case 2:
            solved = b3SolveSimplex2(&simplex)

        case 3:
            solved = b3SolveSimplex3(&simplex)

        case 4:
            solved = b3SolveSimplex4(&simplex)

        default:
            B3_ASSERT(false) // Should never get here!
        }

        if solved == false {
            // No progress - reconstruct last simplex
            B3_ASSERT(backup.count != 0)
            simplex = backup
            break
        }

        if let simplexes, simplexIndex < simplexCapacity {
            simplexes[Int(simplexIndex)] = simplex
            simplexIndex += 1
            distanceOutput.iterations = iteration
            distanceOutput.simplexCount = simplexIndex
        }

        if simplex.count == B3_MAX_SIMPLEX_VERTICES {
            // Overlap
            var localPointA = b3Vec3()
            var localPointB = b3Vec3()
            b3ComputeWitnessPoints(simplex, &localPointA, &localPointB)
            distanceOutput.pointA = localPointA
            distanceOutput.pointB = localPointB
            distanceOutput.normal = b3Vec3_zero
            distanceOutput.distance = 0.0
            distanceOutput.iterations = iteration
            distanceOutput.simplexCount = simplexIndex
            return distanceOutput
        }

        // Assure distance progression
        let oldDistanceSq = distanceSq

        // Compute closest point
        var closestPoint = b3Vec3()

        let vs = simplex.vertices
        switch simplex.count {
        case 1:
            closestPoint = vs[0].w

        case 2:
            closestPoint = b3Blend2(vs[0].a, vs[0].w, vs[1].a, vs[1].w)

        case 3:
            closestPoint = b3Blend3(vs[0].a, vs[0].w, vs[1].a, vs[1].w, vs[2].a, vs[2].w)

        case 4:
            closestPoint = b3Add(b3Blend2(vs[0].a, vs[0].w, vs[1].a, vs[1].w), b3Blend2(vs[2].a, vs[2].w, vs[3].a, vs[3].w))

        default:
            B3_ASSERT(false) // Should never get here!
        }

        distanceSq = b3Dot(closestPoint, closestPoint)

        if distanceSq >= oldDistanceSq {
            // No progress - reconstruct last simplex
            B3_ASSERT(backup.count != 0)
            simplex = backup
            break
        }

        // Build new tentative support point
        var searchDirection = b3Vec3()

        switch simplex.count {
        case 1:
            // v = -A
            searchDirection = b3Neg(vs[0].w)

        case 2:
            // v = (AB x AO) x AB
            let a = vs[0].w
            let b = vs[1].w

            let ab = b3Sub(b, a)

            searchDirection = b3Cross(b3Cross(ab, b3Neg(a)), ab)

        case 3:
            // v = AB x AC or v = AC x AB
            let a = vs[0].w
            let b = vs[1].w
            let c = vs[2].w

            let ab = b3Sub(b, a)
            let ac = b3Sub(c, a)

            let n = b3Cross(ab, ac)

            searchDirection = b3Dot(n, a) < 0.0 ? n : b3Neg(n)

        default:
            B3_ASSERT(false) // Should never get here!
        }

        if b3LengthSquared(searchDirection) < 1000.0 * FLT_MIN {
            // The origin is probably contained by a line segment or triangle.
            // Thus the shapes are overlapped.
            var localPointA = b3Vec3()
            var localPointB = b3Vec3()
            b3ComputeWitnessPoints(simplex, &localPointA, &localPointB)
            distanceOutput.pointA = localPointA
            distanceOutput.pointB = localPointB
            distanceOutput.normal = b3Vec3_zero
            distanceOutput.distance = 0.0
            distanceOutput.iterations = iteration
            distanceOutput.simplexCount = simplexIndex
            B3_VALIDATE(b3Distance(localPointA, localPointB) < FLT_EPSILON)
            return distanceOutput
        }

        normal = b3Neg(searchDirection)

        // Get new support points
        let searchDirection1 = searchDirection
        let indexA = b3GetProxySupport(input.proxyA, b3Neg(searchDirection1))
        let supportA = pointsA[Int(indexA)]
        let searchDirection2 = b3MulMV(mt, searchDirection)
        let indexB = b3GetProxySupport(input.proxyB, searchDirection2)
        let supportB = b3Add(b3MulMV(m, pointsB[Int(indexB)]), xf.p)

        // Save current simplex and add new vertex - this can fail if we detect cycling
        backup = simplex

        // Check for duplicate support points. This is the main termination criteria.
        var duplicate = false
        var j = 0
        while j < Int(simplex.count) {
            if vs[j].indexA == indexA && vs[j].indexB == indexB {
                duplicate = true
                break
            }
            j += 1
        }

        if duplicate {
            break
        }

        let n = Int(simplex.count)
        simplex.vertices[n].indexA = indexA
        simplex.vertices[n].indexB = indexB
        simplex.vertices[n].wA = supportA
        simplex.vertices[n].wB = supportB
        simplex.vertices[n].w = b3Sub(supportB, supportA)
        simplex.count += 1

        iteration += 1
    }

    // Build witness points.
    var localPointA = b3Vec3()
    var localPointB = b3Vec3()
    b3ComputeWitnessPoints(simplex, &localPointA, &localPointB)

    distanceOutput.pointA = localPointA
    distanceOutput.pointB = localPointB
    distanceOutput.iterations = iteration
    distanceOutput.simplexCount = simplexIndex

    normal = b3Normalize(normal)
    if b3IsNormalized(normal) == false {
        // Treat as overlap
        distanceOutput.distance = 0.0
        distanceOutput.normal = b3Vec3_zero
        return distanceOutput
    }

    // Results stay in frame A
    distanceOutput.distance = b3Distance(localPointA, localPointB)
    distanceOutput.normal = normal

    // Apply radii if requested
    if input.useRadii {
        let rA = input.proxyA.radius
        let rB = input.proxyB.radius
        distanceOutput.distance = b3MaxFloat(0.0, distanceOutput.distance - rA - rB)

        // Keep closest points on perimeter even if overlapped, this way the points move smoothly.
        distanceOutput.pointA = b3Add(distanceOutput.pointA, b3MulSV(rA, normal))
        distanceOutput.pointB = b3Sub(distanceOutput.pointB, b3MulSV(rB, normal))
    }

    // Simplex is useful, cache it.
    b3WriteCache(&cache, simplex)

    return distanceOutput
}

// MARK: Shape cast

// Separation function:
// f(t) = (c2 + t * dp2 - c1 - t * dp1 ) * n

// Root finding : f(t) - target = 0
// (c2 + t * dp2 - c1 - t * dp1 ) * n - target = 0
// (c2 - c1) * n + t * (dp2 - dp1) * n - target = 0
// t = [target - (c2 - c1) * n] / [(dp2 - dp1) * n]
// t = (target - d) / [(dp2 - dp1) * n]

/// Perform a linear shape cast of shape B moving and shape A fixed. Determines the hit point, normal, and translation
/// fraction. The query runs in frame A, so the hit point and normal are returned in frame A. Initially touching shapes
/// are a miss.
public func b3ShapeCast(_ input: b3ShapeCastPairInput) -> b3CastOutput {
    // Compute tolerance
    let linearSlop = B3_LINEAR_SLOP
    let totalRadius = input.proxyA.radius + input.proxyB.radius
    var target = b3MaxFloat(linearSlop, totalRadius - linearSlop)
    let tolerance = 0.25 * linearSlop

    B3_ASSERT(target > tolerance)

    // Prepare input for distance query
    var cache = b3SimplexCache()

    var alpha: Float = 0.0

    var distanceInput = b3DistanceInput()
    distanceInput.proxyA = input.proxyA
    distanceInput.proxyB = input.proxyB
    distanceInput.useRadii = false

    // The whole cast runs in frame A. Advance the relative pose of B in float each iteration,
    // which keeps the math near the local origin and avoids re-relativizing world poses.
    distanceInput.transform = input.transform

    let delta2 = input.translationB
    var distanceOutput = b3DistanceOutput()
    var output = b3CastOutput()
    output.triangleIndex = B3_NULL_INDEX

    var iteration: Int32 = 0
    let maxIterations: Int32 = 20

    while iteration < maxIterations {
        output.iterations += 1

        distanceOutput = b3ShapeDistance(distanceInput, &cache, nil, 0)

        if distanceOutput.distance < target + tolerance {
            if iteration == 0 {
                if input.canEncroach && distanceOutput.distance > 2.0 * linearSlop {
                    target = distanceOutput.distance - linearSlop
                } else if input.canEncroach && distanceOutput.distance > 0.0 {
                    // This is for box movers and can't normally be reached by capsule
                    // movers or regular shape casts.

                    // Near-target start without overlap: advance by first order while
                    // retaining a rest separation. Sweeps that cannot consume the free
                    // gap (receding, tangential, grazing) miss.
                    let retained = 0.5 * linearSlop
                    let needed = distanceOutput.distance - retained
                    let approach = -b3Dot(delta2, distanceOutput.normal)
                    if approach <= b3MaxFloat(needed, 0.0) {
                        // Moving away, no hit.
                        return output
                    }

                    let fraction = needed > 0.0 ? needed / approach : 0.0
                    if fraction >= input.maxFraction {
                        // Still no hit because the max fraction is small.
                        return output
                    }

                    output.fraction = fraction
                    output.point = b3MulAdd(distanceOutput.pointA, input.proxyA.radius, distanceOutput.normal)
                    output.normal = distanceOutput.normal
                    output.hit = true
                    return output
                } else {
                    // Initial overlap
                    output.hit = true

                    // Compute a common point
                    let c1 = b3MulAdd(distanceOutput.pointA, input.proxyA.radius, distanceOutput.normal)
                    let c2 = b3MulAdd(distanceOutput.pointB, -input.proxyB.radius, distanceOutput.normal)
                    output.point = b3Lerp(c1, c2, 0.5)
                    return output
                }
            } else {
                // Logging for bad input data
                if distanceOutput.distance > 0.0 && b3IsNormalized(distanceOutput.normal) == false {
                    // Box3D logs the proxies' points and radii, the transform, the translation,
                    // the max fraction and canEncroach here.
                    b3Log("b3ShapeCast: bad input data")

                    // Numerical problem. Likely extreme input.
                    return output
                }

                // Hitting this assert implies that the algorithm brought the shapes too close.
                // B3_ASSERT( distanceOutput.distance > 0.0f && b3IsNormalized( distanceOutput.normal ) );

                output.fraction = alpha
                output.point = b3MulAdd(distanceOutput.pointA, input.proxyA.radius, distanceOutput.normal)
                output.normal = distanceOutput.normal
                output.hit = true
                return output
            }
        }

        B3_ASSERT(distanceOutput.distance > 0.0)
        B3_ASSERT(b3IsNormalized(distanceOutput.normal))

        // Check if shapes are approaching each other
        let denominator = b3Dot(delta2, distanceOutput.normal)
        if denominator >= 0.0 {
            // Miss
            return output
        }

        // Advance sweep
        alpha += (target - distanceOutput.distance) / denominator
        if alpha >= input.maxFraction {
            // Success!
            return output
        }

        distanceInput.transform.p = b3MulAdd(input.transform.p, alpha, delta2)

        iteration += 1
    }

    // Failure!
    return output
}

// MARK: Sweep

/// Evaluate the transform sweep at a specific time.
public func b3GetSweepTransform(_ sweep: b3Sweep, _ time: Float) -> b3Transform {
    var transform = b3Transform()
    transform.q = b3NLerp(sweep.q1, sweep.q2, time)
    transform.p = b3Sub(b3Lerp(sweep.c1, sweep.c2, time), b3RotateVector(transform.q, sweep.localCenter))
    return transform
}

@inline(__always)
func b3GetFinalSweepTransform(_ sweep: b3Sweep) -> b3Transform {
    var transform = b3Transform()
    transform.q = sweep.q2
    transform.p = b3Sub(sweep.c2, b3RotateVector(transform.q, sweep.localCenter))
    return transform
}

// MARK: Separation functions

func b3UniqueCount(_ vertexCount: Int32, _ vertices: FixedArray3<Int32>) -> Int32 {
    B3_ASSERT(1 <= vertexCount && vertexCount <= 3)

    switch vertexCount {
    case 1:
        return 1

    case 2:
        return vertices[0] != vertices[1] ? 2 : 1

    case 3:
        if vertices[0] != vertices[1] && vertices[0] != vertices[2] && vertices[1] != vertices[2] {
            // All different
            return 3
        }

        if vertices[0] == vertices[1] && vertices[0] == vertices[2] && vertices[1] == vertices[2] {
            // All equal
            return 1
        }

        return 2

    default:
        B3_ASSERT(false) // Should never get here!
    }

    return 0
}

/// This checks if the cross product of two edges switches direction.
@inline(__always)
func b3CheckFastEdges(_ xfA: b3Transform, _ localEdgeA: b3Vec3, _ xfB: b3Transform, _ localEdgeB: b3Vec3, _ axis0: b3Vec3) -> Bool {
    // By taking the local witness axes we make sure that we
    // get the correct orientations (e.g. if one axis was flipped)!
    let edgeA = b3RotateVector(xfA.q, localEdgeA)
    let edgeB = b3RotateVector(xfB.q, localEdgeB)
    let axis = b3Cross(edgeA, edgeB)
    return b3Dot(axis, axis0) < 0.0
}

struct b3SeparationType: RawRepresentable, Equatable, Sendable {
    var rawValue: UInt32

    @inline(__always)
    init(rawValue: UInt32) {
        self.rawValue = rawValue
    }
}

let b3_separationUnknown = b3SeparationType(rawValue: 0)
let b3_separationVertices = b3SeparationType(rawValue: 1)
let b3_separationEdges = b3SeparationType(rawValue: 2)
let b3_separationFaceA = b3SeparationType(rawValue: 3)
let b3_separationFaceB = b3SeparationType(rawValue: 4)

struct b3SeparationFunction {
    var proxyA: UnsafePointer<b3ShapeProxy>?
    var proxyB: UnsafePointer<b3ShapeProxy>?
    var sweepA: b3Sweep
    var sweepB: b3Sweep

    // These are associated with different bodies depending on the separation function type.
    // It could be two local vectors/points on the same body (for example, both on bodyA).
    var witness1: b3Vec3
    var witness2: b3Vec3

    var type: b3SeparationType

    init(
        proxyA: UnsafePointer<b3ShapeProxy>? = nil, proxyB: UnsafePointer<b3ShapeProxy>? = nil, sweepA: b3Sweep = b3Sweep(), sweepB: b3Sweep = b3Sweep(),
        witness1: b3Vec3 = b3Vec3(), witness2: b3Vec3 = b3Vec3(), type: b3SeparationType = b3_separationUnknown
    ) {
        self.proxyA = proxyA
        self.proxyB = proxyB
        self.sweepA = sweepA
        self.sweepB = sweepB
        self.witness1 = witness1
        self.witness2 = witness2
        self.type = type
    }
}

func b3MakeSeparationFunction(
    _ cache: b3SimplexCache, _ proxyA: UnsafePointer<b3ShapeProxy>, _ sweepA: b3Sweep, _ proxyB: UnsafePointer<b3ShapeProxy>, _ sweepB: b3Sweep,
    _ worldNormal: b3Vec3, _ t1: Float
) -> b3SeparationFunction {
    B3_ASSERT(1 <= cache.count && cache.count <= 3)
    B3_VALIDATE(b3IsNormalized(worldNormal))

    var fcn = b3SeparationFunction()
    fcn.proxyA = proxyA
    fcn.proxyB = proxyB
    fcn.sweepA = sweepA
    fcn.sweepB = sweepB
    fcn.type = b3_separationUnknown

    let pointsA = proxyA.pointee.points!
    let pointsB = proxyB.pointee.points!

    var indexA = FixedArray3<Int32>(repeating: 0)
    indexA[0] = Int32(cache.indexA[0])
    indexA[1] = Int32(cache.indexA[1])
    indexA[2] = Int32(cache.indexA[2])
    var indexB = FixedArray3<Int32>(repeating: 0)
    indexB[0] = Int32(cache.indexB[0])
    indexB[1] = Int32(cache.indexB[1])
    indexB[2] = Int32(cache.indexB[2])

    let uniqueCountA = b3UniqueCount(Int32(cache.count), indexA)
    let uniqueCountB = b3UniqueCount(Int32(cache.count), indexB)

    let xfA1 = b3GetSweepTransform(sweepA, t1)
    let xfB1 = b3GetSweepTransform(sweepB, t1)

    let qA = xfA1.q
    let qB = xfB1.q

    // Minimize round-off
    let deltaP = b3Sub(xfB1.p, xfA1.p)

    switch cache.count {
    case 1:
        // Witness is the world space direction
        fcn.type = b3_separationVertices
        fcn.witness1 = worldNormal

    case 2:
        if uniqueCountA == 2 && uniqueCountB == 2 {
            // Edge/Edge
            let vA1 = pointsA[Int(indexA[0])]
            var localEdgeA = b3Sub(pointsA[Int(indexA[1])], vA1)
            localEdgeA = b3Normalize(localEdgeA)
            let edgeA = b3RotateVector(qA, localEdgeA)

            let vB1 = pointsB[Int(indexB[0])]
            var localEdgeB = b3Sub(pointsB[Int(indexB[1])], vB1)
            localEdgeB = b3Normalize(localEdgeB)
            let edgeB = b3RotateVector(qB, localEdgeB)

            var axis = b3Cross(edgeA, edgeB)
            let lengthSquared = b3LengthSquared(axis)

            // Skip near parallel edges: |e1 x e1| = sin(alpha) * |e1| * |e2|
            let kToleranceSquared: Float = 0.05 * 0.05
            if lengthSquared < kToleranceSquared {
                // The axis is not safe to normalize so we use a world axis instead!
                fcn.type = b3_separationVertices
                fcn.witness1 = worldNormal
            } else {
                let delta = b3Add(b3Sub(b3RotateVector(qB, vB1), b3RotateVector(qA, vA1)), deltaP)
                if b3Dot(delta, axis) < 0.0 {
                    // Make axis point from A to B
                    axis = b3Neg(axis)
                    localEdgeB = b3Neg(localEdgeB)
                }

                // Check for possible sign flip in edge/edge cross product
                let xfA2 = b3GetFinalSweepTransform(sweepA)
                let xfB2 = b3GetFinalSweepTransform(sweepB)
                let fastEdges = b3CheckFastEdges(xfA2, localEdgeA, xfB2, localEdgeB, axis)
                if fastEdges == true {
                    // Not safe to use local edges, fall back to initial world space axis instead
                    fcn.type = b3_separationVertices
                    fcn.witness1 = b3Normalize(axis)
                } else {
                    // Edge cross product is safe. This converges faster than a fixed axis.
                    fcn.type = b3_separationEdges
                    fcn.witness1 = localEdgeA
                    fcn.witness2 = localEdgeB
                }
            }
        } else {
            B3_VALIDATE(b3IsNormalized(worldNormal))

            // Vertex versus edge, use world axis witness
            fcn.type = b3_separationVertices
            fcn.witness1 = worldNormal
        }

    case 3:
        if uniqueCountA == 3 {
            let vA1 = pointsA[Int(indexA[0])]
            let vA2 = pointsA[Int(indexA[1])]
            let vA3 = pointsA[Int(indexA[2])]
            var localAxisA = b3Cross(b3Sub(vA2, vA1), b3Sub(vA3, vA1))
            localAxisA = b3Normalize(localAxisA)
            let axisA = b3RotateVector(qA, localAxisA)

            let localPointA = b3MulSV(1.0 / 3.0, b3Add(b3Add(vA1, vA2), vA3))
            let localPointB = pointsB[Int(indexB[0])]
            let delta = b3Add(b3Sub(b3RotateVector(qB, localPointB), b3RotateVector(qA, localPointA)), deltaP)

            if b3Dot(delta, axisA) < 0.0 {
                // Make axis point from A to B
                localAxisA = b3Neg(localAxisA)
            }

            // Witness is the local plane of faceA
            fcn.type = b3_separationFaceA
            fcn.witness1 = localAxisA
            fcn.witness2 = localPointA
        } else if uniqueCountB == 3 {
            let vB1 = pointsB[Int(indexB[0])]
            let vB2 = pointsB[Int(indexB[1])]
            let vB3 = pointsB[Int(indexB[2])]
            var localAxisB = b3Cross(b3Sub(vB2, vB1), b3Sub(vB3, vB1))
            localAxisB = b3Normalize(localAxisB)
            let axisB = b3RotateVector(qB, localAxisB)

            let localPointA = pointsA[Int(indexA[0])]
            let localPointB = b3MulSV(1.0 / 3.0, b3Add(b3Add(vB1, vB2), vB3))
            let delta = b3Sub(b3Sub(b3RotateVector(qA, localPointA), b3RotateVector(qB, localPointB)), deltaP)

            if b3Dot(delta, axisB) < 0.0 {
                // Make axis point from B to A
                localAxisB = b3Neg(localAxisB)
            }

            // Witness is the local plane of faceB
            fcn.type = b3_separationFaceB
            fcn.witness1 = localAxisB
            fcn.witness2 = localPointB
        } else {
            B3_ASSERT(uniqueCountA == 2 && uniqueCountB == 2)

            if indexA[0] == indexA[1] {
                // Make first two indices are unique
                indexA[1] = indexA[2]
                B3_ASSERT(indexA[0] != indexA[1])
            }

            let vA1 = pointsA[Int(indexA[0])]
            let vA2 = pointsA[Int(indexA[1])]
            let localEdgeA = b3Normalize(b3Sub(vA2, vA1))
            let edgeA = b3RotateVector(qA, localEdgeA)

            if indexB[0] == indexB[1] {
                // Make first two indices are unique
                indexB[1] = indexB[2]
                B3_ASSERT(indexB[0] != indexB[1])
            }

            let vB1 = pointsB[Int(indexB[0])]
            let vB2 = pointsB[Int(indexB[1])]
            var localEdgeB = b3Normalize(b3Sub(vB2, vB1))
            let edgeB = b3RotateVector(qB, localEdgeB)

            var axis = b3Cross(edgeA, edgeB)
            let lengthSquared = b3LengthSquared(axis)

            // Skip near parallel edges: |e1 x e1| = sin(alpha) * |e1| * |e2|
            let kToleranceSquared: Float = 0.005 * 0.005
            if lengthSquared < kToleranceSquared {
                // The axis is not safe to normalize so we use a world axis instead!
                fcn.type = b3_separationVertices
                fcn.witness1 = worldNormal
            } else {
                let delta = b3Add(b3Sub(b3RotateVector(qB, vB1), b3RotateVector(qA, vA1)), deltaP)
                if b3Dot(delta, axis) < 0.0 {
                    // Make axis point from A to B
                    axis = b3Neg(axis)
                    localEdgeB = b3Neg(localEdgeB)
                }

                // Check for possible sign flip in edge/edge cross product
                let xfA2 = b3GetFinalSweepTransform(sweepA)
                let xfB2 = b3GetFinalSweepTransform(sweepB)
                let fastEdges = b3CheckFastEdges(xfA2, localEdgeA, xfB2, localEdgeB, axis)
                if fastEdges {
                    // Not safe to use local edges, fall back to initial world space axis instead
                    fcn.type = b3_separationVertices
                    fcn.witness1 = b3Normalize(axis)
                } else {
                    // Edge cross product is safe. This converges faster than a fixed axis.
                    fcn.type = b3_separationEdges
                    fcn.witness1 = localEdgeA
                    fcn.witness2 = localEdgeB
                }
            }
        }

    default:
        B3_ASSERT(false) // Should never get here!
    }

    return fcn
}

func b3FindMinSeparation(_ fcn: b3SeparationFunction, _ indexA: inout Int32, _ indexB: inout Int32, _ t: Float) -> Float {
    let xfA = b3GetSweepTransform(fcn.sweepA, t)
    let xfB = b3GetSweepTransform(fcn.sweepB, t)

    let proxyA = fcn.proxyA!.pointee
    let proxyB = fcn.proxyB!.pointee

    switch fcn.type {
    case b3_separationVertices:
        let axis = fcn.witness1

        let localAxisA = b3InvRotateVector(xfA.q, axis)
        let localAxisB = b3InvRotateVector(xfB.q, b3Neg(axis))

        indexA = b3GetPointSupport(proxyA.points!, proxyA.count, localAxisA)
        indexB = b3GetPointSupport(proxyB.points!, proxyB.count, localAxisB)

        let deltaP = b3Sub(xfB.p, xfA.p)
        let localPointA = proxyA.points![Int(indexA)]
        let localPointB = proxyB.points![Int(indexB)]
        let delta = b3Add(b3Sub(b3RotateVector(xfB.q, localPointB), b3RotateVector(xfA.q, localPointA)), deltaP)
        return b3Dot(delta, axis)

    case b3_separationEdges:
        let edgeA = b3RotateVector(xfA.q, fcn.witness1)
        let edgeB = b3RotateVector(xfB.q, fcn.witness2)
        var axis = b3Cross(edgeA, edgeB)
        B3_ASSERT(axis.x != 0.0 || axis.y != 0.0 || axis.z != 0.0)
        axis = b3Normalize(axis)

        let axisA = b3InvRotateVector(xfA.q, axis)
        indexA = b3GetPointSupport(proxyA.points!, proxyA.count, axisA)

        let axisB = b3InvRotateVector(xfB.q, axis)
        indexB = b3GetPointSupport(proxyB.points!, proxyB.count, b3Neg(axisB))

        let deltaP = b3Sub(xfB.p, xfA.p)
        let localPointA = proxyA.points![Int(indexA)]
        let localPointB = proxyB.points![Int(indexB)]
        let delta = b3Add(b3Sub(b3RotateVector(xfB.q, localPointB), b3RotateVector(xfA.q, localPointA)), deltaP)

        return b3Dot(delta, axis)

    case b3_separationFaceA:
        let normal = b3RotateVector(xfA.q, fcn.witness1)
        indexA = -1
        let pointA = b3TransformPoint(xfA, fcn.witness2)

        let axisB = b3InvRotateVector(xfB.q, normal)
        indexB = b3GetPointSupport(proxyB.points!, proxyB.count, b3Neg(axisB))
        let pointB = b3TransformPoint(xfB, proxyB.points![Int(indexB)])

        return b3Dot(b3Sub(pointB, pointA), normal)

    case b3_separationFaceB:
        let normal = b3RotateVector(xfB.q, fcn.witness1)

        let axisA = b3InvRotateVector(xfA.q, normal)
        indexA = b3GetPointSupport(proxyA.points!, proxyA.count, b3Neg(axisA))
        let pointA = b3TransformPoint(xfA, proxyA.points![Int(indexA)])

        indexB = -1
        let pointB = b3TransformPoint(xfB, fcn.witness2)

        return b3Dot(b3Sub(pointA, pointB), normal)

    default:
        B3_ASSERT(false) // Should never get here!
    }

    return 0.0
}

func b3EvaluateSeparation(_ fcn: b3SeparationFunction, _ index1: Int32, _ index2: Int32, _ beta: Float) -> Float {
    let transform1 = b3GetSweepTransform(fcn.sweepA, beta)
    let transform2 = b3GetSweepTransform(fcn.sweepB, beta)

    switch fcn.type {
    case b3_separationVertices:
        let axis = fcn.witness1

        let point1 = b3TransformPoint(transform1, fcn.proxyA!.pointee.points![Int(index1)])
        let point2 = b3TransformPoint(transform2, fcn.proxyB!.pointee.points![Int(index2)])

        return b3Dot(b3Sub(point2, point1), axis)

    case b3_separationEdges:
        let edge1 = b3RotateVector(transform1.q, fcn.witness1)
        let edge2 = b3RotateVector(transform2.q, fcn.witness2)
        var axis = b3Cross(edge1, edge2)
        axis = b3Normalize(axis)

        let point1 = b3TransformPoint(transform1, fcn.proxyA!.pointee.points![Int(index1)])
        let point2 = b3TransformPoint(transform2, fcn.proxyB!.pointee.points![Int(index2)])

        return b3Dot(b3Sub(point2, point1), axis)

    case b3_separationFaceA:
        let axis = b3RotateVector(transform1.q, fcn.witness1)

        let point1 = b3TransformPoint(transform1, fcn.witness2)
        let point2 = b3TransformPoint(transform2, fcn.proxyB!.pointee.points![Int(index2)])

        return b3Dot(b3Sub(point2, point1), axis)

    case b3_separationFaceB:
        let axis = b3RotateVector(transform2.q, fcn.witness1)

        let point1 = b3TransformPoint(transform1, fcn.proxyA!.pointee.points![Int(index1)])
        let point2 = b3TransformPoint(transform2, fcn.witness2)

        return b3Dot(b3Sub(point1, point2), axis)

    default:
        B3_ASSERT(false) // Should never get here!
    }

    return 0.0
}

func b3ForceFixedAxis(_ fcn: inout b3SeparationFunction, _ beta: Float) {
    B3_ASSERT(fcn.type == b3_separationEdges)

    let transform1 = b3GetSweepTransform(fcn.sweepA, beta)
    let transform2 = b3GetSweepTransform(fcn.sweepB, beta)

    let edge1 = b3RotateVector(transform1.q, fcn.witness1)
    let edge2 = b3RotateVector(transform2.q, fcn.witness2)
    var axis = b3Cross(edge1, edge2)
    axis = b3Normalize(axis)

    fcn.type = b3_separationVertices
    fcn.witness1 = axis
    fcn.witness2 = b3Vec3_zero
}

// MARK: Time of impact

/// Compute the upper bound on time before two shapes penetrate. Time is represented as
/// a fraction between [0,tMax]. This uses a swept separating axis and may miss some intermediate,
/// non-tunneling collisions. If you change the time interval, you should call this function
/// again.
public func b3TimeOfImpact(_ input: b3TOIInput) -> b3TOIOutput {
    // The separation function points at these, as C's points at its locals.
    withUnsafePointer(to: input.proxyA) { proxyA in
        withUnsafePointer(to: input.proxyB) { proxyB in
            b3TimeOfImpact(input, proxyA, proxyB)
        }
    }
}

// Time of Impact using root finding
private func b3TimeOfImpact(_ input: b3TOIInput, _ proxyAPointer: UnsafePointer<b3ShapeProxy>, _ proxyBPointer: UnsafePointer<b3ShapeProxy>) -> b3TOIOutput {
    var output = b3TOIOutput()

    // Set these to invalid values so they can be validated on exit
    output.state = b3_toiStateUnknown
    output.fraction = -1.0

    var sweepA = input.sweepA
    var sweepB = input.sweepB

    // Shift to origin
    let origin = sweepA.c1
    sweepA.c1 = b3Vec3_zero
    sweepA.c2 = b3Sub(sweepA.c2, origin)
    sweepB.c1 = b3Sub(sweepB.c1, origin)
    sweepB.c2 = b3Sub(sweepB.c2, origin)

    let proxyA = proxyAPointer.pointee
    let proxyB = proxyBPointer.pointee

    let maxPushBackIterations = proxyA.count + proxyB.count
    let tMax = input.maxFraction

    // Setup target distance and tolerance
    let linearSlop = B3_LINEAR_SLOP
    let totalRadius = proxyA.radius + proxyB.radius

    // Bring it to just touch then the contact will be made rigid in the solver.
    let target = b3MaxFloat(linearSlop, totalRadius)
    let tolerance = 0.25 * linearSlop
    B3_ASSERT(target > tolerance)

    var t1: Float = 0.0
    let maxIterations: Int32 = 25
    var distanceIterations: Int32 = 0

    // Prepare input for distance query.
    var cache = b3SimplexCache()
    var distanceInput = b3DistanceInput()
    distanceInput.proxyA = proxyA
    distanceInput.proxyB = proxyB
    distanceInput.useRadii = false

    // The outer loop progressively attempts to compute new separating axes.
    // This loop terminates when an axis is repeated (no progress is made).
    while true {
        // Get the distance between shapes. We can also use the results to get a separating axis.
        let xfA = b3GetSweepTransform(sweepA, t1)
        let xfB = b3GetSweepTransform(sweepB, t1)
        distanceInput.transform = b3InvMulTransforms(xfA, xfB)
        let distanceOutput = b3ShapeDistance(distanceInput, &cache, nil, 0)
        output.distance = distanceOutput.distance

        // The distance query runs in frame A, project the witness data back to the shifted world
        let worldNormal = b3RotateVector(xfA.q, distanceOutput.normal)
        let worldPointA = b3TransformPoint(xfA, distanceOutput.pointA)
        let worldPointB = b3TransformPoint(xfA, distanceOutput.pointB)

        output.distanceIterations += 1
        distanceIterations += 1

        // If the shapes are overlapped, we give up on continuous collision.
        if distanceOutput.distance <= 0.0 {
            output.state = b3_toiStateOverlapped
            output.fraction = 0.0

            // Averaged hit point
            let pA = b3MulAdd(worldPointA, proxyA.radius, worldNormal)
            let pB = b3MulAdd(worldPointB, -proxyB.radius, worldNormal)
            output.point = b3Lerp(pA, pB, 0.5)
            output.point = b3Add(output.point, origin)
            output.normal = worldNormal

            break
        }

        if distanceOutput.distance <= target + tolerance {
            // Success!
            output.state = b3_toiStateHit

            // Averaged hit point
            let pA = b3MulAdd(worldPointA, proxyA.radius, worldNormal)
            let pB = b3MulAdd(worldPointB, -proxyB.radius, worldNormal)
            output.point = b3Lerp(pA, pB, 0.5)
            output.point = b3Add(output.point, origin)
            output.normal = worldNormal
            output.fraction = t1
            break
        }

        if distanceIterations == maxIterations {
            // Progress too slow. This can happen when a capsule rotates around a
            // triangle vertex.
            output.state = b3_toiStateFailed
            output.fraction = t1

            // Averaged hit point
            let pA = b3MulAdd(worldPointA, input.proxyA.radius, worldNormal)
            let pB = b3MulAdd(worldPointB, -input.proxyB.radius, worldNormal)
            output.point = b3Lerp(pA, pB, 0.5)
            output.point = b3Add(output.point, origin)
            output.normal = worldNormal
            break
        }

        // Initialize the separating axis.
        var function = b3MakeSeparationFunction(cache, proxyAPointer, sweepA, proxyBPointer, sweepB, worldNormal, t1)

        // Compute the TOI on the separating axis. We do this by successively resolving the deepest point.
        var done = false
        var t2 = tMax
        var pushBackIterations: Int32 = 0
        while true {
            var indexA: Int32 = 0
            var indexB: Int32 = 0
            var s2 = b3FindMinSeparation(function, &indexA, &indexB, t2)

            // Is the final configuration separated?
            if s2 - target > tolerance {
                // Success!
                output.state = b3_toiStateSeparated
                output.fraction = input.maxFraction
                done = true
                break
            }

            // Has the separation reached tolerance?
            if s2 >= target - tolerance {
                // Advance the sweeps
                t1 = t2
                break
            }

            // Compute the initial separation of the witness points
            var s1 = b3EvaluateSeparation(function, indexA, indexB, t1)

            // Check for overlap. This might happen if the root finder runs out of iterations.
            if s1 < target - tolerance {
                // Failed!
                B3_VALIDATE(false)
                output.state = b3_toiStateFailed
                output.fraction = t1
                done = true
                break
            }

            // Has the separation reached tolerance?
            if s1 <= target + tolerance {
                // Success! t1 should hold the TOI (could be 0.0)
                output.state = b3_toiStateHit
                output.fraction = t1
                done = true
                break
            }

            // Compute 1D root of: f(x) - target = 0
            var rootIterationCount: Int32 = 0
            let maxRootIterations: Int32 = 50
            var a1 = t1
            var a2 = t2
            while true {
                // Use a mix of false position and bisection.
                let t: Float
                if rootIterationCount & 1 != 0 {
                    // False position to improve convergence.
                    t = a1 + (target - s1) * (a2 - a1) / (s2 - s1)
                } else {
                    // Bisection to guarantee progress.
                    t = 0.5 * (a1 + a2)
                }

                output.rootIterations += 1
                rootIterationCount += 1

                let s = b3EvaluateSeparation(function, indexA, indexB, t)

                // Has the separation reached tolerance?
                if b3AbsFloat(s - target) <= tolerance {
                    // t2 holds a tentative value for t1
                    t2 = t
                    break
                }

                // Ensure we continue to bracket the root.
                if s > target {
                    a1 = t
                    s1 = s
                } else {
                    a2 = t
                    s2 = s
                }

                if rootIterationCount == maxRootIterations {
                    B3_VALIDATE(false)
                    break
                }
            }

            // Restart the inner loop if we have a failing edge case.
            if rootIterationCount == maxRootIterations - 1 && function.type == b3_separationEdges {
                B3_VALIDATE(false)

                rootIterationCount = 0
                t2 = input.maxFraction
                b3ForceFixedAxis(&function, t1)
                B3_ASSERT(function.type != b3_separationEdges)
            }

            output.pushBackIterations += 1
            pushBackIterations += 1

            if pushBackIterations == maxPushBackIterations {
                break
            }
        }

        if done {
            // Averaged hit point
            let pA = b3MulAdd(worldPointA, input.proxyA.radius, worldNormal)
            let pB = b3MulAdd(worldPointB, -input.proxyB.radius, worldNormal)
            output.point = b3Lerp(pA, pB, 0.5)
            output.point = b3Add(output.point, origin)
            output.normal = worldNormal
            break
        }
    }

    // It is expected that the state and fraction are set before reaching this
    B3_ASSERT(output.state != b3_toiStateUnknown)
    B3_ASSERT(output.fraction >= 0.0)

    return output
}
