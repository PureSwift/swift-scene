//
//  MeshContactCollide.swift
//  Physics3D
//
//  Box3D's mesh_contact.c, continued: `b3CollideMeshTriangles`, which
//  collides a convex shape with a mesh's or height field's triangles and
//  clusters the manifolds, `b3ComputeMeshManifolds`, which turns the
//  clusters into a world contact's manifolds, and the testing entry points
//  `b3CollideMeshAndHull` and `b3CollideMeshAndSphere`.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//

// C's `b3TaskContext* context` only feeds the statistics counters
// `satCallCount` and `satCacheHitCount`; the testing entry points pass nil.
func b3CollideMeshTriangles(
    _ clustersOut: inout UnsafeMutablePointer<b3Cluster>?, _ shapeA: b3Shape, _ shapeB: b3Shape, _ transformAtoB: b3Transform,
    _ triangleCaches: UnsafeMutablePointer<b3TriangleCache>?, _ triangleCount: Int32, _ enableSpeculative: Bool, _ handleGhosts: Bool,
    _ isFast: Bool, _ manifoldCapacity: Int32, _ context: UnsafeMutablePointer<b3TaskContext>?, _ arena: inout b3Arena
) -> Int32 {
    clustersOut = nil

    if triangleCount == 0 {
        // C bumps nothing for zero triangles (zero sized bumps return NULL) and
        // finds no survivors.
        return 0
    }

    let triangleCaches = triangleCaches!

    // Collide with triangles and build manifolds
    let acceptedManifolds = b3Bump(&arena, triangleCount, UnsafeMutablePointer<b3LocalManifold>.self)!
    var acceptedManifoldCount: Int32 = 0

    let relativeMatrix = b3MakeMatrixFromQuat(transformAtoB.q)
    let linearSlop = B3_LINEAR_SLOP

    // This should push apart shapes after a time of impact event.
    // In the past I've called this `polygon skin`, but PhysX and Unreal
    // call it `rest offset` which seems appropriate in this case.
    // It leads to a small visual gap but seems to improve the quality of mesh
    // collision, especially for hull versus mesh.
    let restOffset = B3_MESH_REST_OFFSET

    let hullB: UnsafePointer<b3HullData>? = shapeB.type == b3_hullShape ? shapeB.hull : nil
    let hullSpeculativeDistance = enableSpeculative ? B3_SPECULATIVE_DISTANCE : restOffset
    let hullMargin = b3Vec3(x: hullSpeculativeDistance, y: hullSpeculativeDistance, z: hullSpeculativeDistance)

    let survivorIndices = b3Bump(&arena, triangleCount, Int32.self)!
    let survivorVertices = b3Bump(&arena, 3 * triangleCount, b3Vec3.self)!
    var survivorCount: Int32 = 0

    var meshTriangles: UnsafePointer<b3MeshTriangle>? = nil
    var meshVertices: UnsafePointer<b3Vec3>? = nil
    var meshScale = b3Vec3_one
    var meshFlipped = false
    var unitScale = true
    if shapeA.type == b3_meshShape {
        let mesh = shapeA.mesh
        meshTriangles = b3GetMeshTriangles(mesh.data!)
        meshVertices = b3GetMeshVertices(mesh.data!)
        meshScale = mesh.scale
        meshFlipped = meshScale.x * meshScale.y * meshScale.z < 0.0
        unitScale = meshScale.x == 1.0 && meshScale.y == 1.0 && meshScale.z == 1.0
    }

    let cxx = b3SplatW4(relativeMatrix.cx.x)
    let cxy = b3SplatW4(relativeMatrix.cx.y)
    let cxz = b3SplatW4(relativeMatrix.cx.z)
    let cyx = b3SplatW4(relativeMatrix.cy.x)
    let cyy = b3SplatW4(relativeMatrix.cy.y)
    let cyz = b3SplatW4(relativeMatrix.cy.z)
    let czx = b3SplatW4(relativeMatrix.cz.x)
    let czy = b3SplatW4(relativeMatrix.cz.y)
    let czz = b3SplatW4(relativeMatrix.cz.z)
    let px = b3SplatW4(transformAtoB.p.x)
    let py = b3SplatW4(transformAtoB.p.y)
    let pz = b3SplatW4(transformAtoB.p.z)

    let marginW = b3SplatW4(hullMargin.x)
    let hullBounds = hullB != nil ? hullB!.pointee.aabb : b3AABB()
    let hullLowerX = b3SplatW4(hullBounds.lowerBound.x)
    let hullLowerY = b3SplatW4(hullBounds.lowerBound.y)
    let hullLowerZ = b3SplatW4(hullBounds.lowerBound.z)
    let hullUpperX = b3SplatW4(hullBounds.upperBound.x)
    let hullUpperY = b3SplatW4(hullBounds.upperBound.y)
    let hullUpperZ = b3SplatW4(hullBounds.upperBound.z)

    var baseIndex: Int32 = 0
    while baseIndex < triangleCount {
        defer { baseIndex += 4 }
        let laneCount = b3MinInt(4, triangleCount - baseIndex)

        // lanes[k][lane]
        var lanes = FixedArray3(repeating: FixedArray4(repeating: b3Vec3()))
        for lane: Int32 in 0 ..< 4 {
            let index = baseIndex + b3MinInt(lane, laneCount - 1)
            let triangleIndex = triangleCaches[Int(index)].triangleIndex

            if let meshVertices {
                let meshTriangle = meshTriangles![Int(triangleIndex)]
                var v1 = meshVertices[Int(meshTriangle.index1)]
                var v2 = meshVertices[Int(meshFlipped ? meshTriangle.index3 : meshTriangle.index2)]
                var v3 = meshVertices[Int(meshFlipped ? meshTriangle.index2 : meshTriangle.index3)]

                // This bool gets predicted, so worth it.
                if unitScale == false {
                    v1 = b3Mul(meshScale, v1)
                    v2 = b3Mul(meshScale, v2)
                    v3 = b3Mul(meshScale, v3)
                }

                lanes[0][Int(lane)] = v1
                lanes[1][Int(lane)] = v2
                lanes[2][Int(lane)] = v3
            } else {
                B3_ASSERT(shapeA.type == b3_heightShape)
                let triangle = b3GetHeightFieldTriangle(shapeA.heightField!, triangleIndex)
                lanes[0][Int(lane)] = triangle.vertices[0]
                lanes[1][Int(lane)] = triangle.vertices[1]
                lanes[2][Int(lane)] = triangle.vertices[2]
            }
        }

        // Transform triangle into the shape frame
        var vx = FixedArray3(repeating: b3FloatW4())
        var vy = FixedArray3(repeating: b3FloatW4())
        var vz = FixedArray3(repeating: b3FloatW4())
        for k in 0 ..< 3 {
            let l = lanes[k]
            let ax = b3SetW4(l[0].x, l[1].x, l[2].x, l[3].x)
            let ay = b3SetW4(l[0].y, l[1].y, l[2].y, l[3].y)
            let az = b3SetW4(l[0].z, l[1].z, l[2].z, l[3].z)

            vx[k] = b3AddW4(b3AddW4(b3AddW4(b3MulW4(cxx, ax), b3MulW4(cyx, ay)), b3MulW4(czx, az)), px)
            vy[k] = b3AddW4(b3AddW4(b3AddW4(b3MulW4(cxy, ax), b3MulW4(cyy, ay)), b3MulW4(czy, az)), py)
            vz[k] = b3AddW4(b3AddW4(b3AddW4(b3MulW4(cxz, ax), b3MulW4(cyz, ay)), b3MulW4(czz, az)), pz)
        }

        var keepMask: UInt32 = (1 << UInt32(laneCount)) - 1
        if hullB != nil {
            let lowerX = b3SubW4(b3MinW4(vx[0], b3MinW4(vx[1], vx[2])), marginW)
            let lowerY = b3SubW4(b3MinW4(vy[0], b3MinW4(vy[1], vy[2])), marginW)
            let lowerZ = b3SubW4(b3MinW4(vz[0], b3MinW4(vz[1], vz[2])), marginW)
            let upperX = b3AddW4(b3MaxW4(vx[0], b3MaxW4(vx[1], vx[2])), marginW)
            let upperY = b3AddW4(b3MaxW4(vy[0], b3MaxW4(vy[1], vy[2])), marginW)
            let upperZ = b3AddW4(b3MaxW4(vz[0], b3MaxW4(vz[1], vz[2])), marginW)

            var separated = b3OrW4(b3LessThanW4(upperX, hullLowerX), b3GreaterThanW4(lowerX, hullUpperX))
            separated = b3OrW4(separated, b3OrW4(b3LessThanW4(upperY, hullLowerY), b3GreaterThanW4(lowerY, hullUpperY)))
            separated = b3OrW4(separated, b3OrW4(b3LessThanW4(upperZ, hullLowerZ), b3GreaterThanW4(lowerZ, hullUpperZ)))

            var cullMask = keepMask & UInt32(bitPattern: b3MoveMaskW4(separated))
            keepMask &= ~cullMask

            while cullMask != 0 {
                let lane = b3CTZ32(cullMask)
                cullMask &= cullMask - 1
                triangleCaches[Int(baseIndex) + Int(lane)].cache.satCache = b3SATCache()
            }
        }

        if keepMask == 0 {
            continue
        }

        while keepMask != 0 {
            let lane = Int32(b3CTZ32(keepMask))
            keepMask &= keepMask - 1

            let survivor = survivorVertices + 3 * Int(survivorCount)
            survivor[0] = b3Vec3(x: vx[0][lane], y: vy[0][lane], z: vz[0][lane])
            survivor[1] = b3Vec3(x: vx[1][lane], y: vy[1][lane], z: vz[1][lane])
            survivor[2] = b3Vec3(x: vx[2][lane], y: vy[2][lane], z: vz[2][lane])
            survivorIndices[Int(survivorCount)] = baseIndex + lane
            survivorCount += 1
        }
    }

    if survivorCount == 0 {
        return 0
    }

    // Make room for clip points. Additional capacity for a heavy clip.
    let pointBufferCapacity = B3_MAX_POINTS_PER_TRIANGLE * survivorCount + 2 * B3_MAX_CLIP_POINTS

    let pointBuffer = b3Bump(&arena, pointBufferCapacity, b3LocalManifoldPoint.self)!
    var totalPointCount: Int32 = 0

    let manifoldBuffer = b3Bump(&arena, survivorCount, b3LocalManifold.self)!
    var manifoldCount: Int32 = 0

    let survivorManifolds = b3Bump(&arena, survivorCount, Int32.self)!
    survivorManifolds.update(repeating: -1, count: Int(survivorCount))

    var survivorIndex: Int32 = 0
    while survivorIndex < survivorCount && totalPointCount + 3 < pointBufferCapacity {
        defer { survivorIndex += 1 }
        let index = survivorIndices[Int(survivorIndex)]
        let triangleIndex = triangleCaches[Int(index)].triangleIndex
        let vertices = UnsafePointer(survivorVertices + 3 * Int(survivorIndex))

        let cache = triangleCaches + Int(index)
        let pointCapacity = pointBufferCapacity - totalPointCount
        let manifold = manifoldBuffer + Int(manifoldCount)
        manifold.pointee.points = pointBuffer + Int(totalPointCount)
        manifold.pointee.pointCount = 0
        manifold.pointee.feature = b3_featureNone

        switch shapeB.type {
        case b3_capsuleShape:
            b3CollideTriangleAndCapsule(&manifold.pointee, pointCapacity, vertices, shapeB.capsule, &cache.pointee.cache.simplexCache)

        case b3_hullShape:
            // Cached edge contact is dangerous at high speed because the hull can rotate around
            // the edge and tunnel through the triangle.
            if isFast && UInt32(cache.pointee.cache.satCache.type) == b3_edgePairAxis.rawValue {
                cache.pointee.cache.satCache = b3SATCache()
            }

            b3CollideTriangleAndHull(
                &manifold.pointee, pointCapacity, vertices[0], vertices[1], vertices[2], hullB!, &cache.pointee.cache.satCache, enableSpeculative
            )
            if let context {
                context.pointee.satCallCount += 1
                context.pointee.satCacheHitCount += Int32(cache.pointee.cache.satCache.hit)
            }

        case b3_sphereShape:
            b3CollideTriangleAndSphere(&manifold.pointee, pointCapacity, vertices, shapeB.sphere)

        default:
            B3_ASSERT(false)
            return 0
        }

        var nearFeature = manifold.pointee.feature
        var result = b3_neighborAdmit
        var ownerEdge = B3_NULL_INDEX
        var meshFlags: UInt8 = manifold.pointee.feature == b3_featureHullFace ? UInt8(truncatingIfNeeded: b3_meshContactHullFace.rawValue) : 0
        if handleGhosts && manifold.pointee.pointCount > 0 && manifold.pointee.feature != b3_featureTriangleFace {
            if manifold.pointee.feature == b3_featureHullFace {
                result = b3TestHullFaceNeighbors(shapeA, triangleIndex, vertices, relativeMatrix, manifold.pointee, &nearFeature)
            } else {
                result = b3TestNeighbors(
                    shapeA, triangleIndex, vertices, relativeMatrix, manifold.pointee.feature, manifold.pointee.normal, &ownerEdge
                )
            }

            let points = manifold.pointee.points!

            // Check deep overlap before skipping.
            if result == b3_neighborSkip {
                var deep = false
                for i in 0 ..< Int(manifold.pointee.pointCount) {
                    if points[i].separation < -2.0 * linearSlop {
                        deep = true
                        break
                    }
                }

                if deep {
                    meshFlags |= UInt8(truncatingIfNeeded: b3_meshContactDeep.rawValue)

                    // Handle deep overlap.
                    if shapeB.type == b3_sphereShape {
                        // No way to snap a deep sphere normal.
                        var neighborNormal = b3Vec3()
                        if ownerEdge != B3_NULL_INDEX && b3GetNeighborNormal(shapeA, triangleIndex, ownerEdge, &neighborNormal) {
                            neighborNormal = b3MulMV(relativeMatrix, neighborNormal)
                            let neighborSeparation = b3Dot(neighborNormal, b3Sub(shapeB.sphere.center, vertices[Int(ownerEdge)]))
                            if neighborSeparation < 0.0 {
                                // Neighbor would cull, so better keep this one.
                                result = b3_neighborAdmit
                            }
                        }
                    } else {
                        // In deep overlap the owning neighbor may apply backside culling. Experiments show that in this
                        // case the neighbor should snap the normal.
                        result = b3_neighborSnap
                    }
                }
            }

            if result == b3_neighborSnap {
                meshFlags |= UInt8(truncatingIfNeeded: b3_meshContactSnapped.rawValue)
            }

            var rawSeparation = FLT_MAX
            for i in 0 ..< Int(manifold.pointee.pointCount) {
                rawSeparation = b3MinFloat(rawSeparation, points[i].separation)
            }

            if result == b3_neighborSkip || result == b3_neighborSnap || result == b3_neighborDrop {
                // Skip leaves the normal to the neighbor. A sphere off the face cannot snap.
                manifold.pointee.pointCount = 0
            }

            if result == b3_neighborSnap && shapeB.type == b3_capsuleShape {
                // Snap clips the segment to the triangle for a face contact. May clip all points.
                let plane = b3MakePlaneFromPoints(vertices[0], vertices[1], vertices[2])
                b3BuildTriangleAndCapsuleFaceContact(&manifold.pointee, vertices, plane, shapeB.capsule)
            } else if result == b3_neighborSnap && shapeB.type == b3_hullShape {
                b3BuildTriangleAndHullFaceContact(&manifold.pointee, pointCapacity, vertices, hullB!, &cache.pointee.cache.satCache, enableSpeculative)
                if rawSeparation > 0.0 {
                    b3CollideBoundaryEdge(&manifold.pointee, shapeA, triangleIndex, vertices, relativeMatrix, hullB!, hullSpeculativeDistance)
                }
            }
        }

        let manifoldPointCount = manifold.pointee.pointCount

        if manifoldPointCount > 0 {
            B3_ASSERT(manifold.pointee.feature != b3_featureNone)

            var pointFeature = manifold.pointee.feature
            if pointFeature == b3_featureHullFace && nearFeature != b3_featureHullFace && nearFeature != b3_featureNone {
                pointFeature = nearFeature
            } else if pointFeature == b3_featureHullFace && nearFeature == b3_featureNone && result == b3_neighborAdmit {
                pointFeature = b3_featureTriangleFace
            }

            let points = manifold.pointee.points!
            for i in 0 ..< Int(manifoldPointCount) {
                points[i].triangleFeature = UInt8(truncatingIfNeeded: pointFeature.rawValue)
                points[i].meshFlags = meshFlags
            }

            manifold.pointee.triangleIndex = triangleIndex
            manifold.pointee.triangleNormal = b3MakeNormalFromPoints(vertices[0], vertices[1], vertices[2])

            survivorManifolds[Int(survivorIndex)] = manifoldCount
            manifoldCount += 1
            totalPointCount += manifoldPointCount
        }
    }

    if let hullB, handleGhosts {
        // Cull triangles fully below the hull face when it rests on a triangle and has a tilted manifold normal. This
        // helps when a box slides across a chamfered channel.
        let tolerance = B3_NEIGHBOR_TOLERANCE
        let cosSquaredTolerance = 1.0 - tolerance * tolerance
        var resting: UnsafeMutablePointer<b3LocalManifold>? = nil
        var i: Int32 = 0
        while i < manifoldCount && resting == nil {
            let manifold = manifoldBuffer + Int(i)
            let cosAngle = b3Dot(manifold.pointee.normal, manifold.pointee.triangleNormal)
            if manifold.pointee.pointCount > 0 && manifold.pointee.feature == b3_featureHullFace && cosAngle > 0.0
                && cosAngle * cosAngle >= cosSquaredTolerance
            {
                resting = manifold
            }
            i += 1
        }

        if let resting {
            let normal = resting.pointee.triangleNormal
            let hullPoints = b3GetHullPoints(hullB)!
            var hullBottom = FLT_MAX
            for i in 0 ..< Int(hullB.pointee.vertexCount) {
                hullBottom = b3MinFloat(hullBottom, b3Dot(normal, hullPoints[i]))
            }

            var restingSeparation = FLT_MAX
            for i in 0 ..< Int(resting.pointee.pointCount) {
                restingSeparation = b3MinFloat(restingSeparation, resting.pointee.points![i].separation)
            }

            // Padding
            hullBottom = b3MinFloat(hullBottom, hullBottom - restingSeparation + 0.25 * linearSlop)

            for i in 0 ..< Int(survivorCount) {
                if survivorManifolds[i] == B3_NULL_INDEX {
                    continue
                }

                let manifold = manifoldBuffer + Int(survivorManifolds[i])
                let vertices = survivorVertices + 3 * i
                let cosAngle = b3Dot(manifold.pointee.normal, normal)
                let height = b3MaxFloat(b3Dot(normal, vertices[0]), b3MaxFloat(b3Dot(normal, vertices[1]), b3Dot(normal, vertices[2])))
                if (cosAngle <= 0.0 || cosAngle * cosAngle < cosSquaredTolerance) && height < hullBottom {
                    manifold.pointee.pointCount = 0
                }
            }
        }
    }

    for manifoldIndex in 0 ..< Int(manifoldCount) {
        let manifold = manifoldBuffer + manifoldIndex
        if manifold.pointee.pointCount > 0 {
            acceptedManifolds[Int(acceptedManifoldCount)] = manifold
            acceptedManifoldCount += 1
        }
    }

    B3_ASSERT(acceptedManifoldCount <= triangleCount)

    if acceptedManifoldCount == 0 {
        return 0
    }

    let clusters = b3Bump(&arena, acceptedManifoldCount, b3Cluster.self)!
    let clusterMemberships = b3Bump(&arena, acceptedManifoldCount, Int32.self)!

    // Cluster tolerance is tighter than the warm starting manifold matching tolerance. These
    // serve different purposes.
    let clusterThreshold: Float = 0.996
    var clusterCount: Int32 = 0
    var clusterPointCount: Int32 = 0
    for i in 0 ..< Int(acceptedManifoldCount) {
        clusterMemberships[i] = B3_NULL_INDEX

        let manifold = acceptedManifolds[i]
        clusterPointCount += manifold.pointee.pointCount

        // Cluster based on the triangle normal and contact normal.
        // The first cluster found is accepted because the tolerance is tight.
        // todo consider requiring the triangles to be connect by an edge.
        // todo consider looking for the best cluster instead of the first one within tolerance
        // This bool is here to allow quick testing with and without clustering.
        let allowClustering = true
        let manifoldNormal = manifold.pointee.normal
        let triangleNormal = manifold.pointee.triangleNormal
        var clusterIndex = B3_NULL_INDEX
        var j: Int32 = 0
        while j < clusterCount && allowClustering {
            defer { j += 1 }
            let cosManifoldAngle = b3Dot(clusters[Int(j)].manifoldNormal, manifoldNormal)
            let cosTriangleAngle = b3Dot(clusters[Int(j)].triangleNormal, triangleNormal)
            if cosManifoldAngle <= clusterThreshold || cosTriangleAngle <= clusterThreshold {
                continue
            }

            // Found a cluster
            clusterIndex = j
            break
        }

        if clusterIndex != B3_NULL_INDEX {
            clusterMemberships[i] = clusterIndex
            clusters[Int(clusterIndex)].pointCapacity += manifold.pointee.pointCount
        } else {
            clusters[Int(clusterCount)].manifoldNormal = manifoldNormal
            clusters[Int(clusterCount)].triangleNormal = triangleNormal
            clusters[Int(clusterCount)].pointCapacity = manifold.pointee.pointCount
            clusterMemberships[i] = clusterCount
            clusterCount += 1
        }
    }

    if clusterPointCount == 0 {
        return 0
    }

    if clusterCount > manifoldCapacity {
        let clusterSeparations = b3Bump(&arena, clusterCount, Float.self)!
        let clusterRemap = b3Bump(&arena, clusterCount, Int32.self)!
        for i in 0 ..< Int(clusterCount) {
            clusterSeparations[i] = FLT_MAX
            clusterRemap[i] = B3_NULL_INDEX
        }

        // Compute cluster separations.
        for i in 0 ..< Int(acceptedManifoldCount) {
            let manifold = acceptedManifolds[i]
            let clusterIndex = Int(clusterMemberships[i])
            for j in 0 ..< Int(manifold.pointee.pointCount) {
                clusterSeparations[clusterIndex] = b3MinFloat(clusterSeparations[clusterIndex], manifold.pointee.points![j].separation)
            }
        }

        var keptCount: Int32 = 0

        // If there are 8 or more manifolds then find the best per octant region.
        if manifoldCapacity >= 8 {
            var octantClusters = FixedArray8<Int32>(repeating: B3_NULL_INDEX)
            for i in 0 ..< clusterCount {
                let normal = b3InvRotateVector(transformAtoB.q, clusters[Int(i)].manifoldNormal)
                let octant = (normal.x > 0.0 ? 1 : 0) | (normal.y > 0.0 ? 2 : 0) | (normal.z > 0.0 ? 4 : 0)
                let best = octantClusters[octant]
                if best == B3_NULL_INDEX || clusterSeparations[Int(i)] < clusterSeparations[Int(best)] {
                    octantClusters[octant] = i
                }
            }

            for i in 0 ..< 8 {
                if octantClusters[i] != B3_NULL_INDEX {
                    // This cluster wins the octant.
                    clusterRemap[Int(octantClusters[i])] = 0
                    keptCount += 1
                }
            }
        }

        // If the octant culling left some capacity then find the deepest remaining clusters.
        while keptCount < manifoldCapacity {
            var best = B3_NULL_INDEX
            for i in 0 ..< clusterCount {
                if clusterRemap[Int(i)] != B3_NULL_INDEX {
                    continue
                }

                if best == B3_NULL_INDEX || clusterSeparations[Int(i)] < clusterSeparations[Int(best)] {
                    best = i
                }
            }

            B3_ASSERT(best != B3_NULL_INDEX)

            // This cluster wins the separation test.
            clusterRemap[Int(best)] = 0
            keptCount += 1
        }

        // Remap the winning clusters.
        keptCount = 0
        for i in 0 ..< Int(clusterCount) {
            if clusterRemap[i] != B3_NULL_INDEX {
                clusters[Int(keptCount)] = clusters[i]
                clusterRemap[i] = keptCount
                keptCount += 1
            }
        }

        for i in 0 ..< Int(acceptedManifoldCount) {
            clusterMemberships[i] = clusterRemap[Int(clusterMemberships[i])]
        }

        clusterCount = keptCount
    }

    // Setup clusters
    let clusterPoints = b3Bump(&arena, clusterPointCount, b3LocalManifoldPoint.self)!
    var pointOffset: Int32 = 0

    for i in 0 ..< Int(clusterCount) {
        let cluster = clusters + i
        cluster.pointee.points = clusterPoints + Int(pointOffset)
        cluster.pointee.pointCount = 0
        pointOffset += cluster.pointee.pointCapacity
    }

    // Populate clusters
    for i in 0 ..< Int(acceptedManifoldCount) {
        let clusterIndex = clusterMemberships[i]
        if clusterIndex == B3_NULL_INDEX {
            continue
        }

        B3_ASSERT(0 <= clusterIndex && clusterIndex < clusterCount)

        let am = acceptedManifolds[i]
        let cm = clusters + Int(clusterIndex)
        for j in 0 ..< Int(am.pointee.pointCount) {
            B3_ASSERT(cm.pointee.pointCount < cm.pointee.pointCapacity)
            let ap = am.pointee.points! + j
            let cp = cm.pointee.points! + Int(cm.pointee.pointCount)

            cp.pointee.triangleIndex = am.pointee.triangleIndex
            cp.pointee.point = ap.pointee.point
            cp.pointee.separation = ap.pointee.separation
            cp.pointee.pair = ap.pointee.pair
            cp.pointee.triangleFeature = ap.pointee.triangleFeature
            cp.pointee.meshFlags = ap.pointee.meshFlags
            cm.pointee.pointCount += 1
        }
    }

    // Simplify clusters
    for i in 0 ..< Int(clusterCount) {
        let cm = clusters + i
        B3_ASSERT(cm.pointee.pointCount == cm.pointee.pointCapacity)
        let reducedCount = b3ReduceCluster(cm.pointee.points!, cm.pointee.pointCount, cm.pointee.triangleNormal, arena)
        cm.pointee.pointCount = reducedCount
    }

    clustersOut = clusters
    return clusterCount
}

func b3ComputeMeshManifolds(
    _ world: UnsafeMutablePointer<b3World>, _ workerIndex: Int32, _ contact: UnsafeMutablePointer<b3Contact>,
    _ shapeA: UnsafePointer<b3Shape>, _ materialMap: UnsafePointer<UInt16>?, _ xfA: b3WorldTransform, _ shapeB: UnsafePointer<b3Shape>,
    _ xfB: b3WorldTransform, _ isFast: Bool, _ arena: b3Arena
) -> Bool {
    var arena = arena

    B3_ASSERT(shapeA.pointee.type == b3_meshShape || shapeA.pointee.type == b3_heightShape)
    let context = b3Array_Get(world.pointee.taskContexts, workerIndex)

    b3RefreshCache(contact, shapeA, xfA, shapeB.pointee.aabb, arena)

    let meshContact = contact.meshContact
    let transformAtoB = b3InvMulWorldTransforms(xfB, xfA)
    let enableSpeculative = (contact.pointee.flags & b3_enableSpeculativePoints) != 0
    let handleGhosts = B3_FORCE_GHOST_COLLISIONS == 0

    var clusters: UnsafeMutablePointer<b3Cluster>? = nil
    let clusterCount = b3CollideMeshTriangles(
        &clusters, shapeA.pointee, shapeB.pointee, transformAtoB, meshContact.pointee.triangleCache.data,
        meshContact.pointee.triangleCache.count, enableSpeculative, handleGhosts, isFast, B3_MAX_MANIFOLDS, context, &arena
    )

    if clusterCount == 0 {
        if contact.pointee.manifoldCount > 0 {
            b3FreeManifolds(world, contact.pointee.manifolds, contact.pointee.manifoldCount)
            contact.pointee.manifolds = nil
            contact.pointee.manifoldCount = 0
        }
        return false
    }

    let restOffset = B3_MESH_REST_OFFSET

    // Make a temporary copy of previous manifolds
    let oldManifoldCount = contact.pointee.manifoldCount
    B3_ASSERT(oldManifoldCount <= B3_MAX_MANIFOLDS)
    var oldManifoldStorage = FixedArray8(repeating: b3Manifold())
    let oldManifolds = UnsafeMutableRawPointer(b3Address(of: &oldManifoldStorage.storage)).assumingMemoryBound(to: b3Manifold.self)
    if oldManifoldCount > 0 {
        oldManifolds.update(from: contact.pointee.manifolds!, count: Int(oldManifoldCount))
    }

    // Resize manifolds if needed
    if oldManifoldCount != clusterCount {
        b3FreeManifolds(world, contact.pointee.manifolds, contact.pointee.manifoldCount)
        contact.pointee.manifolds = b3AllocateManifolds(world, clusterCount)
        contact.pointee.manifoldCount = Int32(UInt16(truncatingIfNeeded: clusterCount))
    } else {
        // Mem zero manifolds
        UnsafeMutableRawPointer(contact.pointee.manifolds!).initializeMemory(
            as: UInt8.self, repeating: 0, count: Int(contact.pointee.manifoldCount) * MemoryLayout<b3Manifold>.stride
        )
    }

    var consumed = FixedArray8(repeating: false)

    let matrixB = b3MakeMatrixFromQuat(xfB.q)
    let offsetA = b3SubPos(xfB.p, xfA.p)

    let normalMatchTolerance: Float = 0.995
    for i in 0 ..< Int(clusterCount) {
        let cm = clusters! + i
        let pointCount = cm.pointee.pointCount
        B3_ASSERT(0 < pointCount && pointCount <= B3_MAX_MANIFOLD_POINTS)

        let manifold = contact.pointee.manifolds! + i
        manifold.pointee.pointCount = pointCount
        manifold.pointee.normal = b3MulMV(matrixB, cm.pointee.manifoldNormal)

        let clusterNormal = b3MulMV(matrixB, cm.pointee.manifoldNormal)
        var bestDot = normalMatchTolerance
        var bestIndex = B3_NULL_INDEX

        for j in 0 ..< Int(oldManifoldCount) {
            if consumed[j] == true {
                continue
            }

            let dot = b3Dot(oldManifolds[j].normal, clusterNormal)
            if dot > bestDot {
                bestIndex = Int32(j)
                bestDot = dot
            }
        }

        var matchedManifold: UnsafeMutablePointer<b3Manifold>? = nil
        if bestIndex != B3_NULL_INDEX {
            let matched = oldManifolds + Int(bestIndex)
            matchedManifold = matched
            manifold.pointee.frictionImpulse = matched.pointee.frictionImpulse
            manifold.pointee.rollingImpulse = matched.pointee.rollingImpulse
            manifold.pointee.twistImpulse = matched.pointee.twistImpulse
            consumed[Int(bestIndex)] = true
        }

        let targets = UnsafeMutableRawPointer(b3Address(of: &manifold.pointee.points.storage)).assumingMemoryBound(to: b3ManifoldPoint.self)
        for j in 0 ..< Int(pointCount) {
            let source = cm.pointee.points! + j
            let target = targets + j

            // Contact points are computed in frame B
            target.pointee.anchorB = b3MulMV(matrixB, source.pointee.point)
            target.pointee.anchorA = b3Add(target.pointee.anchorB, offsetA)
            target.pointee.separation = source.pointee.separation - restOffset
            target.pointee.featureId = b3MakeFeatureId(source.pointee.pair)
            target.pointee.triangleIndex = source.pointee.triangleIndex
            target.pointee.triangleFeature = source.pointee.triangleFeature
            target.pointee.meshFlags = source.pointee.meshFlags

            // Preserve normal impulse if possible
            if let matchedManifold {
                let oldPointCount = matchedManifold.pointee.pointCount
                for k in 0 ..< Int(oldPointCount) {
                    let oldPt = matchedManifold.pointee.points[k]

                    if target.pointee.featureId == oldPt.featureId && target.pointee.triangleIndex == oldPt.triangleIndex {
                        target.pointee.normalImpulse = oldPt.normalImpulse
                        target.pointee.persisted = true

                        // claimed
                        matchedManifold.pointee.points[k].triangleIndex = B3_NULL_INDEX
                        break
                    }
                }
            }
        }
    }

    let materialsA = b3GetShapeMaterials(shapeA)
    let materialB = b3GetShapeMaterials(shapeB)
    var tangentVelocityA = b3Vec3_zero

    // Update friction and restitution if the mesh has per triangle material
    if shapeA.pointee.materialCount > 0 {
        var friction: Float = 0.0
        var restitution: Float = 0.0
        var sampleCount: Float = 0.0

        let materialIndices: UnsafePointer<UInt8>
        if shapeA.pointee.type == b3_meshShape {
            materialIndices = b3GetMeshMaterialIndices(shapeA.pointee.mesh.data!)!
        } else {
            materialIndices = b3GetHeightFieldMaterialIndices(shapeA.pointee.heightField!)!
        }

        for i in 0 ..< Int(clusterCount) {
            let manifold = contact.pointee.manifolds! + i
            let pointCount = manifold.pointee.pointCount
            for j in 0 ..< Int(pointCount) {
                let triangleIndex = manifold.pointee.points[j].triangleIndex
                var materialIndex: Int32
                if shapeA.pointee.type == b3_meshShape {
                    materialIndex = Int32(materialIndices[Int(triangleIndex)])

                    if let materialMap {
                        materialIndex = Int32(materialMap[Int(materialIndex)])
                    }
                } else {
                    materialIndex = Int32(materialIndices[Int(triangleIndex >> 1)])
                }

                materialIndex = b3ClampInt(materialIndex, 0, shapeA.pointee.materialCount - 1)
                let material = materialsA[Int(materialIndex)]
                friction += world.pointee.frictionCallback!(
                    material.friction, material.userMaterialId, materialB.pointee.friction, materialB.pointee.userMaterialId
                )
                restitution += world.pointee.restitutionCallback!(
                    material.restitution, material.userMaterialId, materialB.pointee.restitution, materialB.pointee.userMaterialId
                )

                tangentVelocityA = b3Add(tangentVelocityA, material.tangentVelocity)

                sampleCount += 1.0
            }
        }

        if sampleCount > 0.0 {
            let invCount = 1.0 / sampleCount
            contact.pointee.friction = invCount * friction
            contact.pointee.restitution = invCount * restitution
            tangentVelocityA = b3MulSV(invCount, tangentVelocityA)
        }

        B3_ASSERT(b3IsValidFloat(contact.pointee.friction) && contact.pointee.friction >= 0.0)
        B3_ASSERT(b3IsValidFloat(contact.pointee.restitution) && contact.pointee.restitution >= 0.0)
    } else {
        // Keep these updated in case the values on the shapes are modified
        contact.pointee.friction = world.pointee.frictionCallback!(
            materialsA[0].friction, materialsA[0].userMaterialId, materialB.pointee.friction, materialB.pointee.userMaterialId
        )
        contact.pointee.restitution = world.pointee.restitutionCallback!(
            materialsA[0].restitution, materialsA[0].userMaterialId, materialB.pointee.restitution, materialB.pointee.userMaterialId
        )
        tangentVelocityA = materialsA[0].tangentVelocity
    }

    tangentVelocityA = b3RotateVector(xfA.q, tangentVelocityA)

    var radiusB: Float = 0.0
    if shapeB.pointee.type == b3_sphereShape {
        radiusB = shapeB.pointee.sphere.radius
    } else if shapeB.pointee.type == b3_capsuleShape {
        radiusB = shapeB.pointee.capsule.radius
    } else if shapeB.pointee.type == b3_hullShape {
        radiusB = shapeB.pointee.hull!.pointee.innerRadius
    }

    contact.pointee.rollingResistance = materialB.pointee.rollingResistance * radiusB

    let tangentVelocityB = b3RotateVector(xfB.q, materialB.pointee.tangentVelocity)
    contact.pointee.tangentVelocity = b3Sub(tangentVelocityA, tangentVelocityB)
    return true
}

// Mesh collision testing interface.
func b3CollideMeshAndShape(
    _ manifolds: UnsafeMutablePointer<b3Manifold>, _ capacity: Int32, _ mesh: b3Mesh, _ shapeB: b3Shape, _ localBounds: b3AABB,
    _ transformBtoA: b3Transform, _ enableSpeculative: Bool, _ handleGhosts: Bool
) -> Int32 {
    if capacity <= 0 {
        return 0
    }

    var meshShape = b3Shape()
    meshShape.type = b3_meshShape
    meshShape.mesh = mesh

    var arena = b3CreateArena(64 * 1024)

    let margin = B3_SPECULATIVE_DISTANCE
    let `extension` = b3Vec3(x: margin, y: margin, z: margin)
    let shapeBounds = b3AABB_Transform(transformBtoA, localBounds)
    let queryBounds = b3AABB(lowerBound: b3Sub(shapeBounds.lowerBound, `extension`), upperBound: b3Add(shapeBounds.upperBound, `extension`))

    var queryContext = b3TriangleQueryContext(
        indices: b3Bump(&arena, B3_INITIAL_TRIANGLE_CAPACITY, Int32.self), capacity: B3_INITIAL_TRIANGLE_CAPACITY, count: 0
    )

    b3QueryMesh(mesh, queryBounds) { _, _, _, triangleIndex in
        b3CollectTriangleIndicesCallback(triangleIndex, &arena, &queryContext)
    }

    let triangleCount = queryContext.count
    let triangleCaches = b3Bump(&arena, triangleCount, b3TriangleCache.self)
    for i in 0 ..< Int(triangleCount) {
        triangleCaches![i] = b3TriangleCache(triangleIndex: queryContext.indices![i])
    }

    let transformAtoB = b3InvertTransform(transformBtoA)

    var clusters: UnsafeMutablePointer<b3Cluster>? = nil
    let manifoldCapacity = b3MinInt(capacity, B3_MAX_MANIFOLDS)
    let clusterCount = b3CollideMeshTriangles(
        &clusters, meshShape, shapeB, transformAtoB, triangleCaches, triangleCount, enableSpeculative, handleGhosts, false,
        manifoldCapacity, nil, &arena
    )

    let count = b3MinInt(clusterCount, capacity)
    let matrixB = b3MakeMatrixFromQuat(transformBtoA.q)
    let restOffset = B3_MESH_REST_OFFSET

    for i in 0 ..< Int(count) {
        let cluster = clusters! + i
        let manifold = manifolds + i
        manifold.pointee = b3Manifold()
        manifold.pointee.normal = b3MulMV(matrixB, cluster.pointee.manifoldNormal)
        manifold.pointee.pointCount = cluster.pointee.pointCount

        for j in 0 ..< Int(cluster.pointee.pointCount) {
            let source = cluster.pointee.points![j]
            var target = b3ManifoldPoint()
            target.anchorB = b3MulMV(matrixB, source.point)
            target.anchorA = b3Add(target.anchorB, transformBtoA.p)
            target.separation = source.separation - restOffset
            target.featureId = b3MakeFeatureId(source.pair)
            target.triangleIndex = source.triangleIndex
            target.triangleFeature = source.triangleFeature
            target.meshFlags = source.meshFlags
            manifold.pointee.points[j] = target
        }
    }

    b3DestroyArena(&arena)
    return count
}

/// Collide a mesh and hull for testing.
public func b3CollideMeshAndHull(
    _ manifolds: UnsafeMutablePointer<b3Manifold>, _ capacity: Int32, _ mesh: b3Mesh, _ hull: UnsafePointer<b3HullData>,
    _ transformBtoA: b3Transform, _ enableSpeculative: Bool, _ handleGhosts: Bool
) -> Int32 {
    var hullShape = b3Shape()
    hullShape.type = b3_hullShape
    hullShape.hull = hull

    return b3CollideMeshAndShape(manifolds, capacity, mesh, hullShape, hull.pointee.aabb, transformBtoA, enableSpeculative, handleGhosts)
}

/// Collide a mesh and sphere for testing.
public func b3CollideMeshAndSphere(
    _ manifolds: UnsafeMutablePointer<b3Manifold>, _ capacity: Int32, _ mesh: b3Mesh, _ sphere: b3Sphere, _ transformBtoA: b3Transform,
    _ enableSpeculative: Bool, _ handleGhosts: Bool
) -> Int32 {
    var sphereShape = b3Shape()
    sphereShape.type = b3_sphereShape
    sphereShape.sphere = sphere

    let extent = b3Vec3(x: sphere.radius, y: sphere.radius, z: sphere.radius)
    let bounds = b3AABB(lowerBound: b3Sub(sphere.center, extent), upperBound: b3Add(sphere.center, extent))
    return b3CollideMeshAndShape(manifolds, capacity, mesh, sphereShape, bounds, transformBtoA, enableSpeculative, handleGhosts)
}
