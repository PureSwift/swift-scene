//
//  Mesh.swift
//  Physics3D
//
//  Box3D's mesh.c, the query half: neighbor normals, vertex flags and vertex
//  rings for ghost collision handling, overlap, bounds, ray and shape casts,
//  mover planes and triangle queries. The building half is MeshBuilder.swift.
//  SPDX-FileCopyrightText: 2026 Erin Catto
//  SPDX-License-Identifier: MIT
//  Dirk Gregorius contributed portions of this code.
//
//  The BVH traversals keep C's fixed stack of `B3_MESH_STACK_SIZE` nodes,
//  as node indices in a temporary allocation. `b3QueryMesh`'s callback is a
//  closure in place of C's function pointer and `void* context`.
//

/// The traversal stack, `const b3MeshNode* stack[B3_MESH_STACK_SIZE]`.
@inline(__always)
private func b3WithMeshStack<R>(_ body: (UnsafeMutablePointer<UnsafePointer<b3MeshNode>>) -> R) -> R {
    withUnsafeTemporaryAllocation(of: UnsafePointer<b3MeshNode>.self, capacity: Int(B3_MESH_STACK_SIZE)) { buffer in
        body(buffer.baseAddress!)
    }
}

/// Gets the neighbor normal across a triangle edge, in the mesh's scaled
/// space. Returns false for a boundary edge or a mesh without edge angles.
func b3GetMeshNeighborNormal(_ mesh: b3Mesh, _ triangleIndex: Int32, _ edgeIndex: Int32, _ normal: inout b3Vec3) -> Bool {
    let data = mesh.data!
    B3_ASSERT(0 <= triangleIndex && triangleIndex < data.pointee.triangleCount)
    B3_ASSERT(0 <= edgeIndex && edgeIndex < 3)

    guard let edgeAngles = b3GetMeshEdgeAngles(data) else {
        return false
    }

    var edgeIndex = edgeIndex
    let scale = mesh.scale
    if scale.x * scale.y * scale.z < 0.0 {
        // Reflected mesh.
        edgeIndex = 2 - edgeIndex
    }

    let quantized = edgeAngles[Int(3 * triangleIndex + edgeIndex)]
    if quantized == B3_BOUNDARY_EDGE_ANGLE {
        return false
    }

    let triangles = b3GetMeshTriangles(data)!
    let vertices = b3GetMeshVertices(data)!
    let triangle = triangles[Int(triangleIndex)]

    let k = Int(edgeIndex)
    let a = vertices[Int(b3Element(k, triangle.index1, triangle.index2, triangle.index3))]
    let b = vertices[Int(b3Element((k + 1) % 3, triangle.index1, triangle.index2, triangle.index3))]
    let c = vertices[Int(b3Element((k + 2) % 3, triangle.index1, triangle.index2, triangle.index3))]
    let n = b3Normalize(b3Cross(b3Sub(b, a), b3Sub(c, a)))
    let outward = b3Cross(b3Normalize(b3Sub(b, a)), n)

    let cs = b3GetQuantizedCosSin(2 * Int32(quantized))
    let unscaled = b3Add(b3MulSV(cs.cosine, n), b3MulSV(cs.sine, outward))

    let absScale = b3Abs(scale)
    if absScale.y == absScale.x && absScale.z == absScale.x {
        // Shortcut for uniform scale. Common case.
        normal = b3Vec3(
            x: scale.x < 0.0 ? -unscaled.x : unscaled.x,
            y: scale.y < 0.0 ? -unscaled.y : unscaled.y,
            z: scale.z < 0.0 ? -unscaled.z : unscaled.z
        )
        return true
    }

    // Handle non-uniform scale.
    let invScale = b3Vec3(x: 1.0 / scale.x, y: 1.0 / scale.y, z: 1.0 / scale.z)
    normal = b3Normalize(b3Mul(invScale, unscaled))
    return true
}

@inline(__always)
private func b3GetMeshVertexIndex(_ mesh: b3Mesh, _ triangle: b3MeshTriangle, _ vertexIndex: Int32) -> Int32 {
    var vertexIndex = vertexIndex
    let scale = mesh.scale
    if scale.x * scale.y * scale.z < 0.0 {
        // Handle reflection.
        vertexIndex = (3 - vertexIndex) % 3
    }

    return b3Element(Int(vertexIndex), triangle.index1, triangle.index2, triangle.index3)
}

/// The `b3MeshVertexFlags` of a triangle's vertex, or `b3_flatVertex` for a
/// mesh without them.
func b3GetMeshVertexFlag(_ mesh: b3Mesh, _ triangleIndex: Int32, _ vertexIndex: Int32) -> Int32 {
    let data = mesh.data!
    B3_ASSERT(0 <= triangleIndex && triangleIndex < data.pointee.triangleCount)
    B3_ASSERT(0 <= vertexIndex && vertexIndex < 3)

    guard let vertexFlags = b3GetMeshVertexFlags(data) else {
        return Int32(bitPattern: b3_flatVertex.rawValue)
    }

    let triangle = b3GetMeshTriangles(data)![Int(triangleIndex)]
    let index = b3GetMeshVertexIndex(mesh, triangle, vertexIndex)
    return Int32(vertexFlags[Int(index)])
}

/// Is the candidate manifold normal in vertex Voronoi region?
func b3IsInMeshVertexRing(_ mesh: b3Mesh, _ triangleIndex: Int32, _ vertexIndex: Int32, _ normal: b3Vec3, _ tolerance: Float) -> Bool {
    let data = mesh.data!
    B3_ASSERT(0 <= triangleIndex && triangleIndex < data.pointee.triangleCount)
    B3_ASSERT(0 <= vertexIndex && vertexIndex < 3)

    if data.pointee.vertexRingOffset == 0 {
        return true
    }

    let triangles = b3GetMeshTriangles(data)!
    let triangle = triangles[Int(triangleIndex)]
    let vertex = Int(b3GetMeshVertexIndex(mesh, triangle, vertexIndex))

    // Account for the mesh scale, including reflection. The cliff scale is separate
    // to maintain the 90 degree angle that all cliffs use.
    let scale = mesh.scale
    let edgeScale: b3Vec3
    let cliffScale: b3Vec3
    let absScale = b3Abs(scale)
    let uniform = absScale.y == absScale.x && absScale.z == absScale.x
    if uniform {
        edgeScale = b3Vec3(x: scale.x < 0.0 ? -1.0 : 1.0, y: scale.y < 0.0 ? -1.0 : 1.0, z: scale.z < 0.0 ? -1.0 : 1.0)
        cliffScale = edgeScale
    } else {
        edgeScale = scale
        cliffScale = b3Vec3(x: 1.0 / scale.x, y: 1.0 / scale.y, z: 1.0 / scale.z)
    }

    let raw = UnsafeRawPointer(data)
    let startsOffset = Int(data.pointee.vertexRingOffset)
    let start = Int(raw.load(fromByteOffset: startsOffset + vertex * 4, as: Int32.self))
    let end = Int(raw.load(fromByteOffset: startsOffset + (vertex + 1) * 4, as: Int32.self))
    let byteCount = end - start
    if byteCount == 0 {
        // Flat vertex
        let vertices = b3GetMeshVertices(data)!
        var faceNormal = b3MakeNormalFromPoints(
            vertices[Int(triangle.index1)], vertices[Int(triangle.index2)], vertices[Int(triangle.index3)]
        )
        faceNormal = b3Normalize(b3Mul(cliffScale, faceNormal))
        let cosAngle = b3Dot(normal, faceNormal)
        return cosAngle > 0.0 && cosAngle * cosAngle >= 1.0 - tolerance * tolerance
    }

    let cliffCount = Int(raw.load(fromByteOffset: start, as: UInt16.self))
    let entryCount = (byteCount - b3VertexRingSize) / b3VertexRingEntrySize
    let edgeCount = entryCount - cliffCount

    let edgeNormal = b3Mul(edgeScale, normal)
    let cliffNormal = b3Mul(cliffScale, normal)

    for i in 0 ..< entryCount {
        let isCliff = i >= edgeCount
        let code = raw.load(fromByteOffset: start + b3VertexRingSize + i * b3VertexRingEntrySize, as: UInt16.self)
        let direction = b3DecodeRingDirection(code)
        let lean = b3Dot(isCliff ? cliffNormal : edgeNormal, direction)

        var limit = tolerance
        if uniform == false {
            limit *= b3Length(b3Mul(isCliff ? cliffScale : edgeScale, direction))
        }

        if lean > limit {
            return false
        }
    }

    return true
}

/// Does a shape proxy overlap the mesh?
public func b3OverlapMesh(_ shape: b3Mesh, _ shapeTransform: b3Transform, _ proxy: b3ShapeProxy) -> Bool {
    B3_ASSERT(proxy.count > 0)
    var cache = b3SimplexCache()

    return withUnsafeTemporaryAllocation(of: b3Vec3.self, capacity: Int(B3_MAX_SHAPE_CAST_POINTS)) { bufferPointer in
        let localProxy = b3MakeLocalProxy(proxy, shapeTransform, bufferPointer.baseAddress!)
        let aabb = b3ComputeProxyAABB(localProxy)

        let meshScale = shape.scale

        // Scale may have reflection so min/max may become invalid when unscaled
        let scale = b3LoadV(meshScale)
        let invScale = b3DivV(b3_oneV, scale)
        let temp1 = b3MulV(invScale, b3LoadV(aabb.lowerBound))
        let temp2 = b3MulV(invScale, b3LoadV(aabb.upperBound))
        let invScaledBoundsMin = b3MinV(temp1, temp2)
        let invScaledBoundsMax = b3MaxV(temp1, temp2)
        let invScaledBoundsCenter = b3MulV(b3_halfV, b3AddV(invScaledBoundsMin, invScaledBoundsMax))
        let invScaledBoundsExtent = b3SubV(invScaledBoundsMax, invScaledBoundsCenter)

        var input = b3DistanceInput()
        input.proxyB = localProxy
        input.transform = b3Transform_identity
        input.useRadii = true

        let data = shape.data!
        let triangles = b3GetMeshTriangles(data)!
        let vertices = b3GetMeshVertices(data)!

        return b3WithMeshStack { stack in
            var count = 0
            var node = b3GetRoot(data)!

            while true {
                // Test node overlap in unscaled space
                let nodeMin = b3LoadV(node.pointee.lowerBound)
                let nodeMax = b3LoadV(node.pointee.upperBound)
                if b3TestBoundsOverlap(nodeMin, nodeMax, invScaledBoundsMin, invScaledBoundsMax) {
                    if b3IsLeaf(node) {
                        let triangleCount = Int32(bitPattern: node.pointee.data.asLeaf.triangleCount)
                        let triangleOffset = Int32(bitPattern: node.pointee.triangleOffset)

                        for index in 0 ..< triangleCount {
                            let triangleIndex = triangleOffset + index
                            let triangle = triangles[Int(triangleIndex)]

                            let vertex1 = vertices[Int(triangle.index1)]
                            let vertex2 = vertices[Int(triangle.index2)]
                            let vertex3 = vertices[Int(triangle.index3)]
                            let v1 = b3LoadV(vertex1)
                            let v2 = b3LoadV(vertex2)
                            let v3 = b3LoadV(vertex3)

                            // Bounding box overlap test in unscaled space
                            if b3TestBoundsTriangleOverlap(invScaledBoundsCenter, invScaledBoundsExtent, v1, v2, v3) {
                                // Shape-triangle overlap test in scaled space. Winding order doesn't matter.
                                var triangleVertices = FixedArray3(repeating: b3Mul(meshScale, vertex1))
                                triangleVertices[1] = b3Mul(meshScale, vertex2)
                                triangleVertices[2] = b3Mul(meshScale, vertex3)

                                let output = triangleVertices.withUnsafeBufferPointer { points in
                                    input.proxyA = b3ShapeProxy(points: points.baseAddress, count: 3, radius: 0.0)

                                    // reset the cache
                                    cache.count = 0

                                    // get distance between triangle and query shape
                                    return b3ShapeDistance(input, &cache, nil, 0)
                                }

                                let tolerance: Float = 0.1 * B3_LINEAR_SLOP
                                if output.distance < tolerance {
                                    // overlap detected
                                    return true
                                }
                            }
                        }
                    } else {
                        // Recurse
                        B3_ASSERT(count <= Int(B3_MESH_STACK_SIZE) - 1)
                        stack[count] = b3GetRightChild(node)
                        count += 1
                        node = b3GetLeftChild(node)

                        continue
                    }
                }

                if count == 0 {
                    break
                }
                count -= 1
                node = stack[count]
            }

            return false
        }
    }
}

/// Compute the bounding box of a transformed mesh.
public func b3ComputeMeshAABB(_ shape: UnsafePointer<b3MeshData>, _ transform: b3Transform, _ scale: b3Vec3) -> b3AABB {
    let scaledLower = b3Mul(scale, shape.pointee.bounds.lowerBound)
    let scaledUpper = b3Mul(scale, shape.pointee.bounds.upperBound)
    let bounds = b3AABB(lowerBound: b3Min(scaledLower, scaledUpper), upperBound: b3Max(scaledLower, scaledUpper))
    return b3AABB_Transform(transform, bounds)
}

/// Ray cast versus a mesh, in the mesh's local frame.
public func b3RayCastMesh(_ mesh: b3Mesh, _ input: b3RayCastInput) -> b3CastOutput {
    let data = mesh.data!
    let meshScale = mesh.scale

    var bestOutput = b3CastOutput()
    bestOutput.fraction = input.maxFraction
    bestOutput.triangleIndex = B3_NULL_INDEX

    var lambda = b3SplatV(input.maxFraction)

    let rayStart = b3LoadV(input.origin)
    let rayDelta = b3LoadV(input.translation)

    let scale = b3LoadV(meshScale)
    let invScale = b3DivV(b3_oneV, scale)
    let ccw = meshScale.x * meshScale.y * meshScale.z > 0.0

    // Use the inverse scaled ray for traversal of the BVH
    let invScaledRayStart = b3MulV(invScale, rayStart)
    let invScaledRayDelta = b3MulV(invScale, rayDelta)
    var invScaledRayEnd = b3AddV(invScaledRayStart, b3MulV(lambda, invScaledRayDelta))
    var invScaledRayMin = b3MinV(invScaledRayStart, invScaledRayEnd)
    var invScaledRayMax = b3MaxV(invScaledRayStart, invScaledRayEnd)

    let triangles = b3GetMeshTriangles(data)!
    let vertices = b3GetMeshVertices(data)!
    let materialIndices = b3GetMeshMaterialIndices(data)!

    b3WithMeshStack { stack in
        var count = 0
        var node = b3GetRoot(data)!

        while true {
            // Test node/ray overlap using SAT
            let nodeMin = b3LoadV(node.pointee.lowerBound)
            let nodeMax = b3LoadV(node.pointee.upperBound)
            if b3TestBoundsOverlap(nodeMin, nodeMax, invScaledRayMin, invScaledRayMax)
                && b3TestBoundsRayOverlap(nodeMin, nodeMax, invScaledRayStart, invScaledRayDelta)
            {
                // SAT: The node and ray overlap - process leaf node or recurse
                if b3IsLeaf(node) {
                    let triangleCount = Int32(bitPattern: node.pointee.data.asLeaf.triangleCount)
                    let triangleOffset = Int32(bitPattern: node.pointee.triangleOffset)

                    for index in 0 ..< triangleCount {
                        let triangleIndex = triangleOffset + index
                        let triangle = triangles[Int(triangleIndex)]

                        // Collide ray with triangle in scaled space
                        let vertex1 = b3Mul(meshScale, vertices[Int(triangle.index1)])
                        let vertex2: b3Vec3
                        let vertex3: b3Vec3

                        // The CPU should predict this branch
                        if ccw {
                            vertex2 = b3Mul(meshScale, vertices[Int(triangle.index2)])
                            vertex3 = b3Mul(meshScale, vertices[Int(triangle.index3)])
                        } else {
                            vertex2 = b3Mul(meshScale, vertices[Int(triangle.index3)])
                            vertex3 = b3Mul(meshScale, vertices[Int(triangle.index2)])
                        }

                        // Collide ray with triangle in scaled space
                        let v1 = b3LoadV(vertex1)
                        let v2 = b3LoadV(vertex2)
                        let v3 = b3LoadV(vertex3)

                        let alpha = b3IntersectRayTriangle(rayStart, rayDelta, v1, v2, v3)
                        B3_ASSERT(0 <= alpha && alpha <= 1.0)

                        if alpha < bestOutput.fraction {
                            let edge1 = b3Sub(vertex2, vertex1)
                            let edge2 = b3Sub(vertex3, vertex1)
                            bestOutput.normal = b3Normalize(b3Cross(edge1, edge2))
                            bestOutput.point = b3Add(input.origin, b3MulSV(alpha, input.translation))
                            bestOutput.fraction = alpha
                            bestOutput.triangleIndex = triangleIndex
                            bestOutput.materialIndex = Int32(materialIndices[Int(triangleIndex)])
                            bestOutput.hit = true

                            // Update ray bounds in unscaled space
                            lambda = b3SplatV(alpha)
                            invScaledRayEnd = b3AddV(invScaledRayStart, b3MulV(lambda, invScaledRayDelta))
                            invScaledRayMin = b3MinV(invScaledRayStart, invScaledRayEnd)
                            invScaledRayMax = b3MaxV(invScaledRayStart, invScaledRayEnd)
                        }
                    }
                } else {
                    // Determine traversal order (front -> back) and recurse
                    let axis = Int32(bitPattern: node.pointee.data.asNode.axis)
                    if b3GetV(invScaledRayDelta, axis) > 0.0 {
                        B3_ASSERT(count <= Int(B3_MESH_STACK_SIZE) - 1)
                        stack[count] = b3GetRightChild(node)
                        count += 1
                        node = b3GetLeftChild(node)
                    } else {
                        B3_ASSERT(count <= Int(B3_MESH_STACK_SIZE) - 1)
                        stack[count] = b3GetLeftChild(node)
                        count += 1
                        node = b3GetRightChild(node)
                    }

                    continue
                }
            }

            if count == 0 {
                break
            }
            count -= 1
            node = stack[count]
        }
    }

    return bestOutput
}

/// Shape cast versus a mesh. Initial overlap is treated as a miss.
public func b3ShapeCastMesh(_ mesh: b3Mesh, _ input: b3ShapeCastInput) -> b3CastOutput {
    let data = mesh.data!
    let meshScale = mesh.scale

    var bestOutput = b3CastOutput()
    bestOutput.fraction = input.maxFraction
    bestOutput.triangleIndex = B3_NULL_INDEX

    var lambda = b3SplatV(input.maxFraction)

    let shapeBounds = b3MakeAABB(input.proxy.points!, input.proxy.count, input.proxy.radius)
    let center = b3AABB_Center(shapeBounds)
    let extents = b3AABB_Extents(shapeBounds)
    let shapeExtent = b3LoadV(extents)

    let rayStart = b3LoadV(center)
    let rayDelta = b3LoadV(input.translation)
    var rayEnd = b3AddV(rayStart, b3MulV(lambda, rayDelta))
    var rayMin = b3MinV(rayStart, rayEnd)
    var rayMax = b3MaxV(rayStart, rayEnd)

    let scale = b3LoadV(meshScale)
    let invScale = b3DivV(b3_oneV, scale)
    let absInvScale = b3AbsV(invScale)
    let ccw = meshScale.x * meshScale.y * meshScale.z > 0.0

    // Use the inverse scaled shape cast for traversal of the BVH
    let invScaledRayStart = b3MulV(invScale, rayStart)
    let invScaledRayDelta = b3MulV(invScale, rayDelta)
    var invScaledRayEnd = b3AddV(invScaledRayStart, b3MulV(lambda, invScaledRayDelta))
    var invScaledRayMin = b3MinV(invScaledRayStart, invScaledRayEnd)
    var invScaledRayMax = b3MaxV(invScaledRayStart, invScaledRayEnd)
    let invScaledShapeExtent = b3MulV(absInvScale, shapeExtent)

    let triangles = b3GetMeshTriangles(data)!
    let vertices = b3GetMeshVertices(data)!
    let materialIndices = b3GetMeshMaterialIndices(data)!

    b3WithMeshStack { stack in
        var count = 0
        var node = b3GetRoot(data)!

        while true {
            // Test node/ray overlap using SAT in unscaled space
            let nodeMin = b3SubV(b3LoadV(node.pointee.lowerBound), invScaledShapeExtent)
            let nodeMax = b3AddV(b3LoadV(node.pointee.upperBound), invScaledShapeExtent)

            if b3TestBoundsOverlap(nodeMin, nodeMax, invScaledRayMin, invScaledRayMax)
                && b3TestBoundsRayOverlap(nodeMin, nodeMax, invScaledRayStart, invScaledRayDelta)
            {
                // SAT: The node and ray overlap - process leaf node or recurse
                if b3IsLeaf(node) {
                    let triangleCount = Int32(bitPattern: node.pointee.data.asLeaf.triangleCount)
                    let triangleOffset = Int32(bitPattern: node.pointee.triangleOffset)

                    for index in 0 ..< triangleCount {
                        let triangleIndex = triangleOffset + index
                        let triangle = triangles[Int(triangleIndex)]

                        // Collide shape with triangle in scaled space
                        let vertex1 = b3Mul(meshScale, vertices[Int(triangle.index1)])
                        let vertex2: b3Vec3
                        let vertex3: b3Vec3

                        // The CPU should predict this branch
                        if ccw {
                            vertex2 = b3Mul(meshScale, vertices[Int(triangle.index2)])
                            vertex3 = b3Mul(meshScale, vertices[Int(triangle.index3)])
                        } else {
                            vertex2 = b3Mul(meshScale, vertices[Int(triangle.index3)])
                            vertex3 = b3Mul(meshScale, vertices[Int(triangle.index2)])
                        }

                        let v1 = b3LoadV(vertex1)
                        let v2 = b3LoadV(vertex2)
                        let v3 = b3LoadV(vertex3)

                        let triangleMin = b3SubV(b3MinV(v1, b3MinV(v2, v3)), shapeExtent)
                        let triangleMax = b3AddV(b3MaxV(v1, b3MaxV(v2, v3)), shapeExtent)

                        // Test extended triangle vs ray bounds overlap in scaled space. Skip edge tests.
                        let overlap = b3TestBoundsOverlap(triangleMin, triangleMax, rayMin, rayMax)
                        if overlap == false {
                            continue
                        }

                        // This test is in scaled space. vertices and center are scaled.
                        let signedVolume = b3SignedVolume(vertex1, vertex2, vertex3, center)
                        if signedVolume < 0.0 {
                            // Backside
                            continue
                        }

                        // Collide shape with triangle in scaled space.
                        let origin = vertex1
                        var triangleVertices = FixedArray3(repeating: b3Vec3_zero)
                        triangleVertices[1] = b3Sub(vertex2, origin)
                        triangleVertices[2] = b3Sub(vertex3, origin)
                        let shiftedOrigin = b3Transform(p: b3Neg(origin), q: b3Quat_identity)

                        var pairOutput = triangleVertices.withUnsafeBufferPointer { points in
                            var pairInput = b3ShapeCastPairInput()
                            pairInput.proxyA = b3ShapeProxy(points: points.baseAddress, count: 3, radius: 0.0)
                            pairInput.proxyB = input.proxy
                            pairInput.transform = shiftedOrigin
                            pairInput.maxFraction = bestOutput.fraction
                            pairInput.translationB = input.translation
                            pairInput.canEncroach = input.canEncroach

                            return b3ShapeCast(pairInput)
                        }

                        if pairOutput.hit {
                            pairOutput.point = b3Add(pairOutput.point, origin)

                            bestOutput = pairOutput
                            bestOutput.triangleIndex = triangleIndex
                            bestOutput.materialIndex = Int32(materialIndices[Int(triangleIndex)])

                            // Update ray bounds in scaled space
                            lambda = b3SplatV(pairOutput.fraction)
                            rayEnd = b3AddV(rayStart, b3MulV(lambda, rayDelta))
                            rayMin = b3MinV(rayStart, rayEnd)
                            rayMax = b3MaxV(rayStart, rayEnd)

                            // Ray bounds in unscaled space
                            invScaledRayEnd = b3AddV(invScaledRayStart, b3MulV(lambda, invScaledRayDelta))
                            invScaledRayMin = b3MinV(invScaledRayStart, invScaledRayEnd)
                            invScaledRayMax = b3MaxV(invScaledRayStart, invScaledRayEnd)
                        }
                    }
                } else {
                    // Determine traversal order (front -> back) and recurse
                    let axis = Int32(bitPattern: node.pointee.data.asNode.axis)
                    if b3GetV(invScaledRayDelta, axis) > 0.0 {
                        B3_ASSERT(count <= Int(B3_MESH_STACK_SIZE) - 1)
                        stack[count] = b3GetRightChild(node)
                        count += 1
                        node = b3GetLeftChild(node)
                    } else {
                        B3_ASSERT(count <= Int(B3_MESH_STACK_SIZE) - 1)
                        stack[count] = b3GetLeftChild(node)
                        count += 1
                        node = b3GetRightChild(node)
                    }

                    continue
                }
            }

            if count == 0 {
                break
            }
            count -= 1
            node = stack[count]
        }
    }

    return bestOutput
}

/// Writes at most `capacity` planes to `planes` and returns the count.
func b3CollideMoverAndMesh(_ planes: UnsafeMutablePointer<b3PlaneResult>, _ capacity: Int32, _ shape: b3Mesh, _ mover: b3Capsule) -> Int32 {
    if capacity == 0 {
        return 0
    }

    // The mover's centers, as C points at `&mover->center1`.
    var centers = FixedArray2(repeating: mover.center1)
    centers[1] = mover.center2

    var cache = b3SimplexCache()
    let radius = mover.radius
    let center = b3Lerp(mover.center1, mover.center2, 0.5)
    let center1 = b3LoadV(mover.center1)
    let center2 = b3LoadV(mover.center2)
    let r = b3SplatV(radius)
    let boundsMin = b3SubV(b3MinV(center1, center2), r)
    let boundsMax = b3AddV(b3MaxV(center1, center2), r)

    // Scale may have reflection so min/max may become invalid when unscaled
    let meshScale = shape.scale
    let ccw = meshScale.x * meshScale.y * meshScale.z > 0.0
    let scale = b3LoadV(meshScale)
    let invScale = b3DivV(b3_oneV, scale)
    let temp1 = b3MulV(invScale, boundsMin)
    let temp2 = b3MulV(invScale, boundsMax)
    let invScaledBoundsMin = b3MinV(temp1, temp2)
    let invScaledBoundsMax = b3MaxV(temp1, temp2)
    let invScaledBoundsCenter = b3MulV(b3_halfV, b3AddV(invScaledBoundsMin, invScaledBoundsMax))
    let invScaledBoundsExtent = b3SubV(invScaledBoundsMax, invScaledBoundsCenter)

    let data = shape.data!
    let triangles = b3GetMeshTriangles(data)!
    let vertices = b3GetMeshVertices(data)!
    let materialIndices = b3GetMeshMaterialIndices(data)!

    return centers.withUnsafeBufferPointer { centerPoints in
        var distanceInput = b3DistanceInput()
        distanceInput.proxyB = b3ShapeProxy(points: centerPoints.baseAddress, count: 2, radius: 0.0)
        distanceInput.transform = b3Transform_identity
        distanceInput.useRadii = false

        return b3WithMeshStack { stack in
            var count = 0
            var node = b3GetRoot(data)!

            var planeCount: Int32 = 0
            while planeCount < capacity {
                // Test node overlap in unscaled space
                let nodeMin = b3LoadV(node.pointee.lowerBound)
                let nodeMax = b3LoadV(node.pointee.upperBound)
                if b3TestBoundsOverlap(nodeMin, nodeMax, invScaledBoundsMin, invScaledBoundsMax) {
                    if b3IsLeaf(node) {
                        let triangleCount = Int32(bitPattern: node.pointee.data.asLeaf.triangleCount)
                        let triangleOffset = Int32(bitPattern: node.pointee.triangleOffset)

                        for index in 0 ..< triangleCount {
                            let triangleIndex = triangleOffset + index
                            let triangle = triangles[Int(triangleIndex)]

                            let vertex1 = vertices[Int(triangle.index1)]
                            var vertex2 = vertices[Int(triangle.index2)]
                            var vertex3 = vertices[Int(triangle.index3)]

                            if ccw == false {
                                B3_SWAP(&vertex2, &vertex3)
                            }

                            let v1 = b3LoadV(vertex1)
                            let v2 = b3LoadV(vertex2)
                            let v3 = b3LoadV(vertex3)

                            // Test triangle bounds overlap in unscaled space
                            if b3TestBoundsTriangleOverlap(invScaledBoundsCenter, invScaledBoundsExtent, v1, v2, v3) {
                                // Compute shape distance in scaled space.
                                var triangleVertices = FixedArray3(repeating: b3Mul(meshScale, vertex1))
                                triangleVertices[1] = b3Mul(meshScale, vertex2)
                                triangleVertices[2] = b3Mul(meshScale, vertex3)

                                // Vertices and center are in scaled space.
                                let signedVolume = b3SignedVolume(triangleVertices[0], triangleVertices[1], triangleVertices[2], center)
                                if signedVolume < 0.0 {
                                    // Backside
                                    continue
                                }

                                let distanceOutput = triangleVertices.withUnsafeBufferPointer { points in
                                    distanceInput.proxyA = b3ShapeProxy(points: points.baseAddress, count: 3, radius: 0.0)

                                    // reset the cache
                                    cache.count = 0

                                    // get distance between triangle and query shape
                                    return b3ShapeDistance(distanceInput, &cache, nil, 0)
                                }

                                if distanceOutput.distance == 0.0 {
                                    // deep overlap
                                } else if distanceOutput.distance <= mover.radius {
                                    let plane = b3Plane(normal: distanceOutput.normal, offset: mover.radius - distanceOutput.distance)
                                    planes[Int(planeCount)] = b3PlaneResult(
                                        plane: plane, point: distanceOutput.pointA, triangleIndex: triangleIndex, childIndex: 0,
                                        materialIndex: Int32(materialIndices[Int(triangleIndex)])
                                    )
                                    planeCount += 1

                                    if planeCount == capacity {
                                        return planeCount
                                    }
                                }
                            }
                        }
                    } else {
                        // Recurse
                        B3_ASSERT(count <= Int(B3_MESH_STACK_SIZE) - 1)
                        stack[count] = b3GetRightChild(node)
                        count += 1
                        node = b3GetLeftChild(node)

                        continue
                    }
                }

                if count == 0 {
                    break
                }
                count -= 1
                node = stack[count]
            }

            return planeCount
        }
    }
}

/// Query a mesh for triangles overlapping a bounding box in local space. May have false positives. Useful for debug
/// draw.
/// - Parameters:
///   - mesh: the mesh to query, includes scale
///   - bounds: the bounding box in local space
///   - fcn: a user function to collect triangles; returning false stops the query
public func b3QueryMesh(_ mesh: b3Mesh, _ bounds: b3AABB, _ fcn: b3MeshQueryFcn) {
    let meshScale = mesh.scale
    let ccw = meshScale.x * meshScale.y * meshScale.z > 0.0

    // Scale may have reflection so min/max may become invalid when unscaled
    let scale = b3LoadV(meshScale)
    let invScale = b3DivV(b3_oneV, scale)
    let temp1 = b3MulV(invScale, b3LoadV(bounds.lowerBound))
    let temp2 = b3MulV(invScale, b3LoadV(bounds.upperBound))
    let invScaledBoundsMin = b3MinV(temp1, temp2)
    let invScaledBoundsMax = b3MaxV(temp1, temp2)
    let invScaledBoundsCenter = b3MulV(b3_halfV, b3AddV(invScaledBoundsMin, invScaledBoundsMax))
    let invScaledBoundsExtent = b3SubV(invScaledBoundsMax, invScaledBoundsCenter)

    let data = mesh.data!

    var node = b3GetRoot(data)!
    let triangles = b3GetMeshTriangles(data)!
    let vertices = b3GetMeshVertices(data)!

    // Test node overlap in unscaled space
    if b3TestBoundsOverlap(b3LoadV(node.pointee.lowerBound), b3LoadV(node.pointee.upperBound), invScaledBoundsMin, invScaledBoundsMax) == false {
        return
    }

    b3WithMeshStack { stack in
        var count = 0

        while true {
            if b3IsLeaf(node) {
                let triangleCount = Int32(bitPattern: node.pointee.data.asLeaf.triangleCount)
                let triangleOffset = Int32(bitPattern: node.pointee.triangleOffset)

                for index in 0 ..< triangleCount {
                    let triangleIndex = triangleOffset + index
                    let triangle = triangles[Int(triangleIndex)]

                    let vertex1 = vertices[Int(triangle.index1)]
                    let vertex2 = vertices[Int(triangle.index2)]
                    let vertex3 = vertices[Int(triangle.index3)]
                    let v1 = b3LoadV(vertex1)
                    let v2 = b3LoadV(vertex2)
                    let v3 = b3LoadV(vertex3)

                    // Perform triangle overlap test in unscaled space.
                    // todo it is possible that some margins are getting scaled
                    if b3TestBoundsTriangleOverlap(invScaledBoundsCenter, invScaledBoundsExtent, v1, v2, v3) {
                        let a = b3Mul(meshScale, vertex1)
                        let b: b3Vec3
                        let c: b3Vec3
                        if ccw {
                            b = b3Mul(meshScale, vertex2)
                            c = b3Mul(meshScale, vertex3)
                        } else {
                            b = b3Mul(meshScale, vertex3)
                            c = b3Mul(meshScale, vertex2)
                        }

                        let result = fcn(a, b, c, triangleIndex)
                        if result == false {
                            return
                        }
                    }
                }
            } else {
                let leftChild = b3GetLeftChild(node)
                let rightChild = b3GetRightChild(node)

                let overlapLeft = b3TestBoundsOverlap(
                    b3LoadV(leftChild.pointee.lowerBound), b3LoadV(leftChild.pointee.upperBound), invScaledBoundsMin, invScaledBoundsMax
                )
                let overlapRight = b3TestBoundsOverlap(
                    b3LoadV(rightChild.pointee.lowerBound), b3LoadV(rightChild.pointee.upperBound), invScaledBoundsMin, invScaledBoundsMax
                )

                if overlapLeft {
                    if overlapRight {
                        B3_ASSERT(count <= Int(B3_MESH_STACK_SIZE) - 1)
                        stack[count] = rightChild
                        count += 1
                    }

                    node = leftChild
                    continue
                }

                if overlapRight {
                    node = rightChild
                    continue
                }
            }

            if count == 0 {
                break
            }
            count -= 1
            node = stack[count]
        }
    }
}
