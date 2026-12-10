//
//  ConvexManifoldWide.swift
//  Physics3D
//
//  Box3D's convex_manifold_wide.inl, built 4 wide as wide4.c builds it
//  (`B3_SIMD_WIDTH 4`): the SIMD separating axis query between two hulls,
//  `b3ComputeSeparatingAxisW4`, and its helpers. SPDX-FileCopyrightText: 2026 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  The 8-wide build (wide8.c, AVX2 on x86-64) isn't ported: Box3D on arm64
//  doesn't build it, and `b3GetSIMDWidth` is always 4 here. The edge loop is
//  the SIMD one (`B3_SIMD_NONE` undefined), whose wide floats give NEON's bits.
//
//  The C function keeps its work arrays on the stack, each `_Alignas` the
//  SIMD width; here they are one temporary allocation of floats and one of
//  indices, unaligned, which a `b3FloatW4` (four floats) doesn't need.
//

@inline(__always)
func b3RoundUpToSIMDWidth(_ count: Int32) -> Int32 {
    (count + B3_SIMD_WIDTH - 1) & ~(B3_SIMD_WIDTH - 1)
}

/// Transform a SoA point/normal stream (already split into X/Y/Z) by out = -(R*v (+t)).
/// The inputs come straight from the hull's stored SoA arrays, so there's no transpose here.
@inline(__always)
func b3NegativeTransformFromSoA(
    _ R: b3Matrix3, _ p: b3Vec3, _ inX: UnsafePointer<Float>, _ inY: UnsafePointer<Float>, _ inZ: UnsafePointer<Float>, _ n: Int32,
    _ outX: UnsafeMutablePointer<Float>, _ outY: UnsafeMutablePointer<Float>, _ outZ: UnsafeMutablePointer<Float>, _ isPoint: Bool
) {
    // row-column
    let r0 = b3Vec3W(X: b3SplatW(R.cx.x), Y: b3SplatW(R.cy.x), Z: b3SplatW(R.cz.x))
    let r1 = b3Vec3W(X: b3SplatW(R.cx.y), Y: b3SplatW(R.cy.y), Z: b3SplatW(R.cz.y))
    let r2 = b3Vec3W(X: b3SplatW(R.cx.z), Y: b3SplatW(R.cy.z), Z: b3SplatW(R.cz.z))

    var t = b3Vec3W(X: b3ZeroW(), Y: b3ZeroW(), Z: b3ZeroW())
    if isPoint {
        t = b3SplatVW(p)
    }

    var i = 0
    while i < Int(n) {
        let v = b3LoadVW(inX + i, inY + i, inZ + i)

        // Rotate one vector per lane
        var out = b3Vec3W(X: b3DotW(r0, v), Y: b3DotW(r1, v), Z: b3DotW(r2, v))

        if isPoint {
            out = b3AddVW(out, t)
        }

        b3StoreVW(outX + i, outY + i, outZ + i, b3NegVW(out))
        i += Int(B3_SIMD_WIDTH)
    }
}

let B3_HULL_BIT_COUNT: Int32 = 7

/// SIMD support point calculation using a SoA vertex array padded with repeats of the first vertex
/// to a multiple of 8.
///
/// This minimizes (bias - dot), where the caller is expected to provide a bias that makes this always positive.
/// It can be direction dependent. The bias should be just big enough to ensure the value is positive because
/// an excessive bias causes a precision loss in the support calculation.
///
/// The vertex index is embedded in the low B3_HULL_BIT_COUNT mantissa bits of the value. By minimizing a value that
/// is always positive, the minimum carries the smallest index so that padded SoA values will never win. This is the
/// purpose of using the bias instead of maximizing the dot directly.
///
/// The support is then recomputed exactly as dot(normal, vertex), without the embedded index.
@inline(__always)
func b3GetSupportWide(
    _ normal: b3Vec3, _ vx: UnsafePointer<Float>, _ vy: UnsafePointer<Float>, _ vz: UnsafePointer<Float>, _ n: Int32, _ bias: Float,
    _ support: inout Float, _ vertexIndex: inout Int32
) {
    let normalW = b3SplatVW(normal)
    let biasV = b3SplatW(bias)

    // Start the minimum at a large value.
    var minValue = b3SplatW(Float.infinity)

    // Tail lanes hold vertex 0 with index bits >= vertexCount, so they never become the min value.
    var i: Int32 = 0
    while i < n {
        let v = b3LoadVW(vx + Int(i), vy + Int(i), vz + Int(i))
        let d = b3DotW(normalW, v)

        // This is always positive.
        let value = b3SubW(biasV, d)
        let augmentedValue = b3EmbedIndexW(value, i, B3_HULL_BIT_COUNT)
        minValue = b3MinW(minValue, augmentedValue)
        i += B3_SIMD_WIDTH
    }

    // One horizontal min, the winning lane's value and index bits ride through.
    let vi = b3MinIndexW(minValue, B3_HULL_BIT_COUNT)

    // Exact support for the chosen vertex.
    vertexIndex = vi

    // Dot product
    let k = Int(vi)
    support = normal.x * vx[k] + normal.y * vy[k] + normal.z * vz[k]
}

@inline(__always)
func b3GetFaceSeparation(
    _ direction: b3Vec3, _ planeSeparation: Float, _ vx: UnsafePointer<Float>, _ vy: UnsafePointer<Float>, _ vz: UnsafePointer<Float>,
    _ n: Int32, _ center: b3Vec3, _ extents: b3Vec3, _ vertexIndex: inout Int32
) -> Float {
    let bias = b3Dot(direction, center) + 1.0625 * b3Dot(b3Abs(direction), extents)
    var support: Float = 0
    b3GetSupportWide(direction, vx, vy, vz, n, bias, &support, &vertexIndex)
    return planeSeparation - support
}

/// Wide dot(n, d) for all face normals n of the hull, padded to the SIMD width.
@inline(__always)
func b3GetFaceDots(_ hull: UnsafePointer<b3HullData>, _ d: b3Vec3, _ dots: UnsafeMutablePointer<Float>) {
    let faceStride = Int(b3GetHullSoaStride(hull.pointee.faceCount))
    let nx = b3GetHullSoaNormals(hull)!
    let ny = nx + faceStride
    let nz = ny + faceStride

    let dW = b3SplatVW(d)

    let wideFaceCount = Int(b3RoundUpToSIMDWidth(hull.pointee.faceCount))
    var i = 0
    while i < wideFaceCount {
        // dot product per lane
        let m = b3DotW(b3LoadVW(nx + i, ny + i, nz + i), dW)
        b3StoreW(dots + i, m)
        i += Int(B3_SIMD_WIDTH)
    }
}

let B3_PARALLEL_TOL: Float = 1e-4

/// Inscribed sphere edge test. https://box2d.org/posts/2026/09/inscribed-spheres/
/// The implementation here is a mix of the versions from Cairn Overturf and Dirk Gregorius:
/// https://gist.github.com/cairnc/dee7a2866da0709f2d9a77b6493b57b5
/// https://gist.github.com/dgregorius/e6751b5c00937cd21af63cba3c53c861
/// This benchmarks faster than the version from the blog post.
@inline(__always)
func b3TestEdgeCandidateSorted(_ a1: Float, _ a2: Float, _ c: Float, _ bound: Float) -> Int32 {
    // We want to maximize
    //
    //   f(t) = dot(d, nlerp(n1, n2, t))
    //
    // over t in [0, 1], where
    //
    //   a1 = dot(n1, d)
    //   a2 = dot(n2, d)
    //   c  = dot(n1, n2).
    //
    // The maximum can occur either at an endpoint or at an interior
    // critical point where f'(t) = 0.

    // Since the endpoint values are a1 and a2, only the larger endpoint
    // needs to be tested against the bound.
    let hi = b3MaxFloat(a1, a2)
    let lo = b3MinFloat(a1, a2)
    let exterior: Int32 = hi >= bound ? 1 : 0

    // An interior maximum requires u >= 0 (see convex_manifold_wide.inl for the derivation).
    let u = lo - c * hi
    let maxIsInterior: Int32 = u >= 0.0 ? 1 : 0

    // Let s = 1 - c^2 and rearrange f(tmax) >= bound:
    //
    //   u^2 >= (bound^2 - hi^2)*s.
    let s = 1.0 - c * c
    let boundTerm = (bound - hi) * (bound + hi)
    let lhs = u * u
    let rhs = boundTerm * s
    let maxBeatsBound: Int32 = lhs >= rhs ? 1 : 0

    // The interior expression contains 1 - c^2 in its denominator.
    // When this approaches zero the arc is degenerate or ill-conditioned,
    // so conservatively keep the edge as a candidate.
    let nearlyParallel: Int32 = s < B3_PARALLEL_TOL ? 1 : 0

    let interior = maxIsInterior & (maxBeatsBound | nearlyParallel)

    return exterior | interior
}

/// dot(n, otherCenter) - offset for all faces of the hull, padded to the SIMD width.
@inline(__always)
func b3GetFacePlaneSeparations(_ hull: UnsafePointer<b3HullData>, _ otherCenter: b3Vec3, _ separations: UnsafeMutablePointer<Float>) {
    b3GetFaceDots(hull, otherCenter, separations)

    let planes = b3GetHullPlanes(hull)!
    let faceCount = Int(hull.pointee.faceCount)
    for i in 0 ..< faceCount {
        separations[i] -= planes[i].offset
    }
}

/// The number of edge pair tests needed to make the extra culling pass worthwhile.
let B3_EDGE_PROBE_MIN_TESTS: Int32 = 10

/// Re-test edge candidates against the plane separations of a probe point on the other hull
@inline(__always)
func b3FilterEdgeCandidates(
    _ hull: UnsafePointer<b3HullData>, _ planeSeparations: UnsafePointer<Float>, _ bound: Float, _ edgeIndices: UnsafeMutablePointer<Int32>,
    _ count: Int32
) -> Int32 {
    let halfEdges = b3GetHullEdges(hull)!
    let cosines = b3GetHullEdgeCosines(hull)!
    var keptCount: Int32 = 0

    for k in 0 ..< Int(count) {
        let i = Int(edgeIndices[k])
        let i1 = Int(halfEdges[i].face)
        let i2 = Int(halfEdges[i + 1].face)
        let c = cosines[i >> 1]
        edgeIndices[Int(keptCount)] = Int32(i)
        keptCount += b3TestEdgeCandidateSorted(planeSeparations[i1], planeSeparations[i2], c, bound)
    }

    return keptCount
}

// Temporary abbreviations for convenience.
private let NE = Int(B3_MAX_HULL_EDGES + B3_SIMD_WIDTH)
private let NF = Int(B3_MAX_HULL_FACES + B3_SIMD_WIDTH)
private let NV = Int(B3_MAX_HULL_VERTICES + B3_SIMD_WIDTH)

/// SIMD separating axis test based on an implementation developed by Cairn Overturf.
/// See his article: https://cairnc.github.io/posts/improvements-to-the-separating-axis/
func b3ComputeSeparatingAxisW4(_ hullA: UnsafePointer<b3HullData>, _ hullB: UnsafePointer<b3HullData>, _ xfB: b3Transform, _ earlyReturn: Bool) -> b3AxisQuery {
    // The work arrays: 7 face arrays, 3 vertex arrays and 13 edge arrays of floats, and the
    // edge candidates of each hull.
    withUnsafeTemporaryAllocation(of: Float.self, capacity: 7 * NF + 3 * NV + 13 * NE) { floats in
        withUnsafeTemporaryAllocation(of: Int32.self, capacity: NE + Int(B3_MAX_HULL_EDGES)) { indices in
            b3ComputeSeparatingAxisW4(hullA, hullB, xfB, earlyReturn, floats.baseAddress!, indices.baseAddress!)
        }
    }
}

private func b3ComputeSeparatingAxisW4(
    _ hullA: UnsafePointer<b3HullData>, _ hullB: UnsafePointer<b3HullData>, _ xfB: b3Transform, _ earlyReturn: Bool,
    _ floats: UnsafeMutablePointer<Float>, _ indices: UnsafeMutablePointer<Int32>
) -> b3AxisQuery {
    // Carve the work arrays.
    let dotA = floats
    let dotB = dotA + NF
    let planeDotA = dotB + NF
    let planeDotB = planeDotA + NF
    let bFNx = planeDotB + NF
    let bFNy = bFNx + NF
    let bFNz = bFNy + NF
    let bWx = bFNz + NF
    let bWy = bWx + NV
    let bWz = bWy + NV
    let aN0x = bWz + NV
    let aN0y = aN0x + NE
    let aN0z = aN0y + NE
    let aN1x = aN0z + NE
    let aN1y = aN1x + NE
    let aN1z = aN1y + NE
    let aDx = aN1z + NE
    let aDy = aDx + NE
    let aDz = aDy + NE
    let aV0x = aDz + NE
    let aV0y = aV0x + NE
    let aV0z = aV0y + NE
    let aTol = aV0z + NE
    let edgeIndicesA = indices
    let edgeIndicesB = indices + NE

    let R = b3MakeMatrixFromQuat(xfB.q)
    let invR = b3Transpose(R)

    let speculativeDistance = B3_SPECULATIVE_DISTANCE

    var res = b3AxisQuery(
        faceA: b3SeparatingAxis(normal: b3Vec3_zero, separation: -.infinity, indexA: B3_NULL_INDEX, indexB: B3_NULL_INDEX, type: b3_faceAxisA),
        faceB: b3SeparatingAxis(normal: b3Vec3_zero, separation: -.infinity, indexA: B3_NULL_INDEX, indexB: B3_NULL_INDEX, type: b3_faceAxisB),
        edge: b3SeparatingAxis(normal: b3Vec3_zero, separation: -.infinity, indexA: B3_NULL_INDEX, indexB: B3_NULL_INDEX, type: b3_edgePairAxis),
        separatedFeature: b3_invalidAxis
    )

    let faceCountA = Int(hullA.pointee.faceCount)
    let planesA = b3GetHullPlanes(hullA)!

    let vertexStrideB = Int(b3GetHullSoaStride(hullB.pointee.vertexCount))
    let vxB = b3GetHullSoaVertices(hullB)!
    let vyB = vxB + vertexStrideB
    let vzB = vyB + vertexStrideB
    let wideVertexCountB = b3RoundUpToSIMDWidth(hullB.pointee.vertexCount)

    let cB = b3AABB_Center(hullB.pointee.aabb)
    let hB = b3AABB_Extents(hullB.pointee.aabb)

    // The hulls have a precomputed inner radius and centroid.
    // A given axis cannot achieve a separation larger than:
    // dot(axis, centerB - centerA) - innerRadiusA - innerRadiusB
    // So this is the upper bound for the separation of a candidate axis.
    // An axis can be skipped if it has an upper bound that is less than the current
    // best separation. This lets me skip many of the candidates without computing
    // support points.

    let deltaCenter = b3Sub(b3Add(b3MulMV(R, hullB.pointee.center), xfB.p), hullA.pointee.center)
    let centerDistance = b3Length(deltaCenter)
    let radius = hullA.pointee.innerRadius + hullB.pointee.innerRadius

    // Adjust the radius to ensure the best axis isn't skipped.
    let radiusBound = radius - (B3_LINEAR_SLOP + 0.001 * (centerDistance + radius))

    // Compute dot(normalA, centerDelta) for all face normals of hullA.
    b3GetFaceDots(hullA, deltaCenter, dotA)

    // Find the face of hullA that most aligns with centerDelta.
    var seedIndexA = 0
    var maxDotA = dotA[0]
    for i in 1 ..< max(faceCountA, 1) {
        if dotA[i] > maxDotA {
            maxDotA = dotA[i]
            seedIndexA = i
        }
    }

    // Use the seed to get a lower bound on the separation for the faces of hullA.
    var floorA = -Float.infinity
    var seedSeparationA = -Float.infinity
    var seedVertexB: Int32 = 0
    if earlyReturn {
        let plane = planesA[seedIndexA]
        let direction = b3Neg(b3MulMV(invR, plane.normal))
        let planeSeparation = b3Dot(plane.normal, xfB.p) - plane.offset
        seedSeparationA = b3GetFaceSeparation(direction, planeSeparation, vxB, vyB, vzB, wideVertexCountB, cB, hB, &seedVertexB)
        floorA = b3MinFloat(seedSeparationA, speculativeDistance)
    }

    // Test A's face planes against B's vertices.
    for i in 0 ..< faceCountA {
        // The bound offset ensures the seed will be evaluated.
        if dotA[i] - radiusBound < b3MaxFloat(floorA, res.faceA.separation) {
            continue
        }

        let plane = planesA[i]
        var vertexIndex = seedVertexB
        var separation = seedSeparationA

        // Avoid recomputing the seed face separation.
        if earlyReturn == false || i != seedIndexA {
            let direction = b3Neg(b3MulMV(invR, plane.normal))
            let planeSeparation = b3Dot(plane.normal, xfB.p) - plane.offset
            separation = b3GetFaceSeparation(direction, planeSeparation, vxB, vyB, vzB, wideVertexCountB, cB, hB, &vertexIndex)
        }

        if separation > res.faceA.separation {
            res.faceA.normal = plane.normal
            res.faceA.separation = separation
            res.faceA.indexA = Int32(i)
            res.faceA.indexB = vertexIndex
            if separation > speculativeDistance && earlyReturn {
                res.separatedFeature = b3_faceAxisA
                return res
            }
        }
    }

    B3_VALIDATE(res.faceA.indexA != B3_NULL_INDEX)

    let faceCountB = Int(hullB.pointee.faceCount)
    let planesB = b3GetHullPlanes(hullB)!

    let vertexStrideA = Int(b3GetHullSoaStride(hullA.pointee.vertexCount))
    let vxA = b3GetHullSoaVertices(hullA)!
    let vyA = vxA + vertexStrideA
    let vzA = vyA + vertexStrideA
    let wideVertexCountA = b3RoundUpToSIMDWidth(hullA.pointee.vertexCount)

    let cA = b3AABB_Center(hullA.pointee.aabb)
    let hA = b3AABB_Extents(hullA.pointee.aabb)

    // Similarly, find the face of hullB that most aligns with the vector pointing from centerB to centerA.
    b3GetFaceDots(hullB, b3Neg(b3MulMV(invR, deltaCenter)), dotB)

    var seedIndexB = 0
    var maxDotB = dotB[0]
    for i in 1 ..< max(faceCountB, 1) {
        if dotB[i] > maxDotB {
            maxDotB = dotB[i]
            seedIndexB = i
        }
    }

    // Get a lower bound on the separation for the faces of hullB.
    var floorB = -Float.infinity
    var seedSeparationB = -Float.infinity
    var seedVertexA: Int32 = 0
    if earlyReturn {
        let plane = planesB[seedIndexB]
        let direction = b3Neg(b3MulMV(R, plane.normal))
        let planeSeparation = b3Dot(direction, xfB.p) - plane.offset
        seedSeparationB = b3GetFaceSeparation(direction, planeSeparation, vxA, vyA, vzA, wideVertexCountA, cA, hA, &seedVertexA)

        // Include the floor set by hull A faces.
        floorB = b3MaxFloat(seedSeparationB, res.faceA.separation)
        floorB = b3MinFloat(floorB, speculativeDistance)
    }

    // Test B's face planes against A's vertices.
    for i in 0 ..< faceCountB {
        if dotB[i] - radiusBound < b3MaxFloat(floorB, res.faceB.separation) {
            continue
        }

        let plane = planesB[i]
        let direction = b3Neg(b3MulMV(R, plane.normal))
        var vertexIndex = seedVertexA
        var separation = seedSeparationB

        // Avoid recomputing the seed face separation.
        if earlyReturn == false || i != seedIndexB {
            let planeSeparation = b3Dot(direction, xfB.p) - plane.offset
            separation = b3GetFaceSeparation(direction, planeSeparation, vxA, vyA, vzA, wideVertexCountA, cA, hA, &vertexIndex)
        }

        if separation > res.faceB.separation {
            res.faceB.normal = direction
            res.faceB.separation = separation
            res.faceB.indexA = vertexIndex
            res.faceB.indexB = Int32(i)
            if separation > speculativeDistance && earlyReturn {
                res.separatedFeature = b3_faceAxisB
                return res
            }
        }
    }

    // Transform B into A's space once, into SoA arrays. Extra space so tail can be set to zero.

    B3_VALIDATE(earlyReturn == false || centerDistance >= b3MaxFloat(res.faceA.separation, res.faceB.separation) + radiusBound)

    // Gather edges of A that can feasibly create a separating axis that beats the maximum face separation.
    let halfEdgeCountA = Int(hullA.pointee.edgeCount)
    let halfEdgesA = b3GetHullEdges(hullA)!
    var na: Int32 = 0

    let halfEdgeCountB = Int(hullB.pointee.edgeCount)
    let halfEdgesB = b3GetHullEdges(hullB)!
    var nb: Int32 = 0

    let maxFaceSeparation = b3MaxFloat(res.faceA.separation, res.faceB.separation)
    let boundSlack = radius - radiusBound
    let thresholdA = earlyReturn ? maxFaceSeparation + hullB.pointee.innerRadius - boundSlack : -Float.infinity
    let thresholdB = earlyReturn ? maxFaceSeparation + hullA.pointee.innerRadius - boundSlack : -Float.infinity

    let centerBinA = b3Add(b3MulMV(R, hullB.pointee.center), xfB.p)
    let centerAinB = b3MulMV(invR, b3Sub(hullA.pointee.center, xfB.p))

    b3GetFacePlaneSeparations(hullA, centerBinA, planeDotA)
    b3GetFacePlaneSeparations(hullB, centerAinB, planeDotB)

    let cosinesA = b3GetHullEdgeCosines(hullA)!
    let cosinesB = b3GetHullEdgeCosines(hullB)!

    for i in stride(from: 0, to: halfEdgeCountA, by: 2) {
        let i1 = Int(halfEdgesA[i].face)
        let i2 = Int(halfEdgesA[i + 1].face)
        let c = cosinesA[i >> 1]
        edgeIndicesA[Int(na)] = Int32(i)
        na += b3TestEdgeCandidateSorted(planeDotA[i1], planeDotA[i2], c, thresholdA)
    }

    for i in stride(from: 0, to: halfEdgeCountB, by: 2) {
        let i1 = Int(halfEdgesB[i].face)
        let i2 = Int(halfEdgesB[i + 1].face)
        let c = cosinesB[i >> 1]
        edgeIndicesB[Int(nb)] = Int32(i)
        nb += b3TestEdgeCandidateSorted(planeDotB[i1], planeDotB[i2], c, thresholdB)
    }

    // Apply additional culling use the support points for the best face axes.
    // The support vertices of the best faces are points on the other hull, so an edge pair axis cannot
    // have a larger separation than the plane separation of these points over the arc of the edge.
    // This can slow down boxes so skip this if there are not enough edge candidates.
    if earlyReturn && nb * ((na + 3) >> 2) >= B3_EDGE_PROBE_MIN_TESTS {
        let probeBound = maxFaceSeparation - (0.1 * B3_LINEAR_SLOP + 0.001 * b3AbsFloat(centerDistance + radius))

        let vertexB = Int(res.faceA.indexB != B3_NULL_INDEX ? res.faceA.indexB : seedVertexB)
        let probeB = b3Vec3(x: vxB[vertexB], y: vyB[vertexB], z: vzB[vertexB])
        b3GetFacePlaneSeparations(hullA, b3Add(b3MulMV(R, probeB), xfB.p), planeDotA)
        na = b3FilterEdgeCandidates(hullA, planeDotA, probeBound, edgeIndicesA, na)

        let vertexA = Int(res.faceB.indexA != B3_NULL_INDEX ? res.faceB.indexA : seedVertexA)
        let probeA = b3Vec3(x: vxA[vertexA], y: vyA[vertexA], z: vzA[vertexA])
        b3GetFacePlaneSeparations(hullB, b3MulMV(invR, b3Sub(probeA, xfB.p)), planeDotB)
        nb = b3FilterEdgeCandidates(hullB, planeDotB, probeBound, edgeIndicesB, nb)
    }

    if na == 0 || nb == 0 {
        // No edge candidates found.
        return res
    }

    // B face normals in A space, negated, and B vertices in A space, negated.
    let faceStrideB = Int(b3GetHullSoaStride(Int32(faceCountB)))
    let nxB = b3GetHullSoaNormals(hullB)!
    let nyB = nxB + faceStrideB
    let nzB = nyB + faceStrideB

    let wideFaceCountB = b3RoundUpToSIMDWidth(Int32(faceCountB))
    b3NegativeTransformFromSoA(R, xfB.p, nxB, nyB, nzB, wideFaceCountB, bFNx, bFNy, bFNz, false)
    b3NegativeTransformFromSoA(R, xfB.p, vxB, vyB, vzB, wideVertexCountB, bWx, bWy, bWz, true)

    // Per A edge data, already in A's space so just gathered. n0 and n1 are the two face
    // normals, d the edge vector av1-av0, v0 the first vertex. Tol is the
    // parallel edge tolerance, scaled by the edge length.
    let squaredTol = B3_PARALLEL_EDGE_TOL * B3_PARALLEL_EDGE_TOL
    for k in 0 ..< Int(na) {
        let edgeIndex = Int(edgeIndicesA[k])
        let edge = halfEdgesA[edgeIndex]
        let twin = halfEdgesA[edgeIndex + 1]

        let A = planesA[Int(edge.face)].normal
        let B = planesA[Int(twin.face)].normal
        aN0x[k] = A.x
        aN0y[k] = A.y
        aN0z[k] = A.z
        aN1x[k] = B.x
        aN1y[k] = B.y
        aN1z[k] = B.z

        let v0 = Int(edge.origin)
        let v1 = Int(twin.origin)

        aDx[k] = vxA[v1] - vxA[v0]
        aDy[k] = vyA[v1] - vyA[v0]
        aDz[k] = vzA[v1] - vzA[v0]
        aV0x[k] = vxA[v0]
        aV0y[k] = vyA[v0]
        aV0z[k] = vzA[v0]

        aTol[k] = squaredTol * (aDx[k] * aDx[k] + aDy[k] * aDy[k] + aDz[k] * aDz[k])
    }

    // Zero the tail lanes.
    let tail = Int(na)
    let zero = b3ZeroW()
    let zeroV = b3Vec3W(X: zero, Y: zero, Z: zero)
    b3StoreVW(aN0x + tail, aN0y + tail, aN0z + tail, zeroV)
    b3StoreVW(aN1x + tail, aN1y + tail, aN1z + tail, zeroV)
    b3StoreVW(aDx + tail, aDy + tail, aDz + tail, zeroV)
    b3StoreVW(aV0x + tail, aV0y + tail, aV0z + tail, zeroV)

    b3StoreW(aTol + tail, zero)

    let linearSlop = B3_LINEAR_SLOP

    // This tolerance can skip edges shorter than 1cm.
    let EPS = b3SplatW(-linearSlop * linearSlop)
    let INF = b3SplatW(Float.infinity)

    for j in 0 ..< Int(nb) {
        let edgeIndex = Int(edgeIndicesB[j])
        let edge = halfEdgesB[edgeIndex]
        let twin = halfEdgesB[edgeIndex + 1]
        let f0 = Int(edge.face)
        let f1 = Int(twin.face)
        let v0 = Int(edge.origin)
        let v1 = Int(twin.origin)

        let nC = b3Vec3(x: bFNx[f0], y: bFNy[f0], z: bFNz[f0])
        let nD = b3Vec3(x: bFNx[f1], y: bFNy[f1], z: bFNz[f1])
        let pB = b3Vec3(x: bWx[v0], y: bWy[v0], z: bWz[v0])
        let qB = b3Vec3(x: bWx[v1], y: bWy[v1], z: bWz[v1])

        let C = b3SplatVW(nC)
        let D = b3SplatVW(nD)
        let DC = b3SplatVW(b3Sub(qB, pB))
        let bv0 = b3SplatVW(pB)

        var i = 0
        while i < Int(na) {
            defer { i += Int(B3_SIMD_WIDTH) }

            let n0 = b3LoadVW(aN0x + i, aN0y + i, aN0z + i)
            let n1 = b3LoadVW(aN1x + i, aN1y + i, aN1z + i)
            let d = b3LoadVW(aDx + i, aDy + i, aDz + i)
            let av0 = b3LoadVW(aV0x + i, aV0y + i, aV0z + i)

            let tol = b3LoadW(aTol + i)

            // CBA = C.dir, DBA = D.dir, where dir = B_x_A
            let CBA = b3DotW(C, d)
            let DBA = b3DotW(D, d)
            // ADC = n0.DC, BDC = n1.DC, where DC = D_x_C
            let ADC = b3DotW(n0, DC)
            let BDC = b3DotW(n1, DC)

            // Gauss map arc crossing test, CBA*DBA<eps and ADC*BDC<eps and CBA*BDC<eps
            let m1 = b3LessThanW(b3MulW(CBA, DBA), EPS)
            let m2 = b3LessThanW(b3MulW(ADC, BDC), EPS)
            let m3 = b3LessThanW(b3MulW(CBA, BDC), EPS)

            // Reject near parallel edges. The arc lerp is ill conditioned when both of B's normals are nearly
            // perpendicular to edge A, a scale invariant sine threshold relative to the edge length.
            let maxCD = b3MaxW(b3MulW(CBA, CBA), b3MulW(DBA, DBA))
            let notParallel = b3GreaterThanW(maxCD, tol)
            let mask = b3AndW(b3AndW(m1, m2), b3AndW(m3, notParallel))

            // Most A-edges fail the Gauss test, so skip the divide, sqrt and support work when no
            // lane passed.
            if b3AnyTrueW(mask) == false {
                continue
            }

            // t = -CBA / (DBA - CBA)
            let t = b3DivW(b3NegW(CBA), b3SubW(DBA, CBA))

            // normal = lerp(t, C, D) = C + (D-C)*t
            var n = b3MulAddSVW(C, t, b3SubVW(D, C))

            // normalize
            let len2 = b3DotW(n, n)
            let inv = b3DivW(b3SplatW(1.0), b3SqrtW(len2))
            n = b3MulSVW(inv, n)

            // support = dot(normal, av0 + bv0)
            var support = b3DotW(b3AddVW(av0, bv0), n)

            // Lanes that fail the Gauss test can never win.
            support = b3BlendW(INF, support, mask)
            let separation = b3NegW(support)

            // Test all supports against the running best at once. If none beats it, skip the
            // store and scalar reduction.
            let improves = b3GreaterThanW(separation, b3SplatW(res.edge.separation))
            if b3AnyTrueW(improves) == false {
                continue
            }

            // Reduce in lane order so ties keep the first edge and the early out takes the first
            // improving support below zero. Padded tail lanes carry +INF support, so they never
            // update or index edges out of range.
            for lane in 0 ..< B3_SIMD_WIDTH {
                let ei = i + Int(lane)
                let s = separation[lane]
                if s > res.edge.separation {
                    res.edge.normal = b3Vec3(x: n.X[lane], y: n.Y[lane], z: n.Z[lane])
                    res.edge.separation = s

                    // Half edge index
                    res.edge.indexA = edgeIndicesA[ei]
                    res.edge.indexB = edgeIndicesB[j]

                    if s > speculativeDistance && earlyReturn {
                        res.separatedFeature = b3_edgePairAxis
                        return res
                    }
                }
            }
        }
    }

    return res
}
