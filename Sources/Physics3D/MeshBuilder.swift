//
//  MeshBuilder.swift
//  Physics3D
//
//  Box3D's mesh.c, the building half: validation, vertex welding with its
//  spatial hash, the BVH build (binned SAH, median and half splits), the
//  depth-first triangle sort, edge identification and edge angle
//  quantization, vertex rings, the mesh generators, `b3CreateMesh` and
//  `b3DestroyMesh`. The queries are in Mesh.swift.
//  SPDX-FileCopyrightText: 2026 Erin Catto
//  SPDX-License-Identifier: MIT
//  Dirk Gregorius contributed portions of this code.
//
//  The mesh blob is laid out byte for byte as C lays it out, with the same
//  padding, zeroed, so the hash and whole-blob comparisons see the same
//  bytes. Builder arrays are `b3Array`s from `b3Alloc`, as in C.
//
//  C converts floats to ints with casts that are undefined out of range;
//  `b3TruncateToInt32` gives AArch64's FCVTZS result there (saturation, NaN
//  to zero), the oracle platform's.
//

private let B3_BIN_COUNT: Int32 = 8
private let B3_DESIRED_TRIANGLES_PER_LEAF: Int32 = 4
/// mesh.c's `B3_LEAF_NODE`, renamed: dynamic_tree.c has its own.
private let B3_MESH_LEAF_NODE: UInt32 = 3
private let B3_MAXIMUM_TRIANGLES_PER_LEAF: Int32 = 8
let B3_MESH_STACK_SIZE: Int32 = 256

/// C's `(int)f`: truncation toward zero, with the target's result where C's
/// is undefined (NaN, out of range): x86's CVTTSS2SI gives INT_MIN, AArch64's
/// FCVTZS saturates and gives 0 for NaN.
@inline(__always)
func b3TruncateToInt32(_ f: Float) -> Int32 {
    #if arch(x86_64) || arch(i386)
    if f.isNaN || f >= 2_147_483_648.0 || f < -2_147_483_648.0 {
        return Int32.min
    }
    #else
    if f.isNaN {
        return 0
    }
    if f >= 2_147_483_648.0 {
        return Int32.max
    }
    if f < -2_147_483_648.0 {
        return Int32.min
    }
    #endif
    return Int32(f)
}

/// C's `int indices[3] = { a, b, c }; indices[index]`.
@inline(__always)
func b3Element<T>(_ index: Int, _ a: T, _ b: T, _ c: T) -> T {
    switch index {
    case 0: return a
    case 1: return b
    default: return c
    }
}

@inline(__always)
func b3IsLeaf(_ node: UnsafePointer<b3MeshNode>) -> Bool {
    node.pointee.data.asLeaf.type == B3_MESH_LEAF_NODE
}

/// The left child follows its parent.
@inline(__always)
func b3GetLeftChild(_ node: UnsafePointer<b3MeshNode>) -> UnsafePointer<b3MeshNode> {
    B3_ASSERT(!b3IsLeaf(node))
    return node + 1
}

/// We store the offset of the right child relative to its parent.
@inline(__always)
func b3GetRightChild(_ node: UnsafePointer<b3MeshNode>) -> UnsafePointer<b3MeshNode> {
    B3_ASSERT(!b3IsLeaf(node))
    return node + Int(node.pointee.data.asNode.childOffset)
}

/// The first node is the root.
@inline(__always)
func b3GetRoot(_ mesh: UnsafePointer<b3MeshData>) -> UnsafePointer<b3MeshNode>? {
    b3GetMeshNodes(mesh)
}

@inline(__always)
private func b3GetMeshArrayWrite<T>(_ mesh: UnsafeMutablePointer<b3MeshData>, _ offset: Int32, _ type: T.Type) -> UnsafeMutablePointer<T>? {
    if offset == 0 {
        return nil
    }
    return (UnsafeMutableRawPointer(mesh) + Int(offset)).assumingMemoryBound(to: T.self)
}

@inline(__always)
private func b3GetMeshNodesWrite(_ mesh: UnsafeMutablePointer<b3MeshData>) -> UnsafeMutablePointer<b3MeshNode>? {
    b3GetMeshArrayWrite(mesh, mesh.pointee.nodeOffset, b3MeshNode.self)
}

@inline(__always)
private func b3GetMeshTrianglesWrite(_ mesh: UnsafeMutablePointer<b3MeshData>) -> UnsafeMutablePointer<b3MeshTriangle>? {
    b3GetMeshArrayWrite(mesh, mesh.pointee.triangleOffset, b3MeshTriangle.self)
}

@inline(__always)
private func b3GetMeshVerticesWrite(_ mesh: UnsafeMutablePointer<b3MeshData>) -> UnsafeMutablePointer<b3Vec3>? {
    b3GetMeshArrayWrite(mesh, mesh.pointee.vertexOffset, b3Vec3.self)
}

@inline(__always)
private func b3GetMeshMaterialIndicesWrite(_ mesh: UnsafeMutablePointer<b3MeshData>) -> UnsafeMutablePointer<UInt8>? {
    b3GetMeshArrayWrite(mesh, mesh.pointee.materialOffset, UInt8.self)
}

@inline(__always)
private func b3GetMeshFlagsWrite(_ mesh: UnsafeMutablePointer<b3MeshData>) -> UnsafeMutablePointer<UInt8>? {
    b3GetMeshArrayWrite(mesh, mesh.pointee.flagsOffset, UInt8.self)
}

@inline(__always)
private func b3GetMeshEdgeAnglesWrite(_ mesh: UnsafeMutablePointer<b3MeshData>) -> UnsafeMutablePointer<Int8>? {
    b3GetMeshArrayWrite(mesh, mesh.pointee.edgeAngleOffset, Int8.self)
}

@inline(__always)
private func b3GetMeshVertexFlagsWrite(_ mesh: UnsafeMutablePointer<b3MeshData>) -> UnsafeMutablePointer<UInt8>? {
    b3GetMeshArrayWrite(mesh, mesh.pointee.vertexFlagOffset, UInt8.self)
}

/// Binds the arrays of a mesh blob whose header is written to their types,
/// as the `b3GetMesh*` accessors read them. The vertex ring block is read
/// and written with raw loads and stores.
private func b3BindMeshArrays(_ mesh: UnsafeMutablePointer<b3MeshData>) {
    let raw = UnsafeMutableRawPointer(mesh)
    let m = mesh.pointee
    if m.nodeOffset != 0 {
        (raw + Int(m.nodeOffset)).bindMemory(to: b3MeshNode.self, capacity: Int(m.nodeCount))
    }
    if m.vertexOffset != 0 {
        (raw + Int(m.vertexOffset)).bindMemory(to: b3Vec3.self, capacity: Int(m.vertexCount))
    }
    if m.triangleOffset != 0 {
        (raw + Int(m.triangleOffset)).bindMemory(to: b3MeshTriangle.self, capacity: Int(m.triangleCount))
    }
    if m.materialOffset != 0 {
        (raw + Int(m.materialOffset)).bindMemory(to: UInt8.self, capacity: Int(m.triangleCount))
    }
    if m.flagsOffset != 0 {
        (raw + Int(m.flagsOffset)).bindMemory(to: UInt8.self, capacity: Int(m.triangleCount))
    }
    if m.edgeAngleOffset != 0 {
        (raw + Int(m.edgeAngleOffset)).bindMemory(to: Int8.self, capacity: 3 * Int(m.triangleCount))
    }
    if m.vertexFlagOffset != 0 {
        (raw + Int(m.vertexFlagOffset)).bindMemory(to: UInt8.self, capacity: Int(m.vertexCount))
    }
}

private func b3GetNodeHeight(_ node: UnsafePointer<b3MeshNode>) -> Int32 {
    if b3IsLeaf(node) {
        return 0
    }

    let leftChild = b3GetLeftChild(node)
    let leftHeight = b3GetNodeHeight(leftChild)
    let rightChild = b3GetRightChild(node)
    let rightHeight = b3GetNodeHeight(rightChild)

    return 1 + b3MaxInt(leftHeight, rightHeight)
}

/// Get the height of the mesh BVH.
public func b3GetHeight(_ mesh: UnsafePointer<b3MeshData>) -> Int32 {
    guard let root = b3GetRoot(mesh) else {
        return 0
    }

    return b3GetNodeHeight(root)
}

#if B3_ENABLE_VALIDATION

private func b3IsDegenerate(_ v1: b3Vec3, _ v2: b3Vec3, _ v3: b3Vec3, _ minArea: Float) -> Bool {
    let normal = b3Cross(b3Sub(v2, v1), b3Sub(v3, v1))
    let lengthSq = b3LengthSquared(normal)
    return lengthSq < minArea * minArea
}

private func b3IsNonDegenerate(_ mesh: UnsafePointer<b3MeshData>, _ minArea: Float) -> Bool {
    let triangles = b3GetMeshTriangles(mesh)!
    let vertices = b3GetMeshVertices(mesh)!

    // Check triangles
    for index in 0 ..< Int(mesh.pointee.triangleCount) {
        // Index range
        let triangle = triangles[index]
        if triangle.index1 >= mesh.pointee.vertexCount {
            return false
        }

        if triangle.index2 >= mesh.pointee.vertexCount {
            return false
        }

        if triangle.index3 >= mesh.pointee.vertexCount {
            return false
        }

        // Degenerate topology
        if triangle.index1 == triangle.index2 {
            return false
        }
        if triangle.index1 == triangle.index3 {
            return false
        }
        if triangle.index2 == triangle.index3 {
            return false
        }

        // Degenerate geometry
        let vertex1 = vertices[Int(triangle.index1)]
        let vertex2 = vertices[Int(triangle.index2)]
        let vertex3 = vertices[Int(triangle.index3)]
        if b3IsDegenerate(vertex1, vertex2, vertex3, minArea) {
            return false
        }
    }

    return true
}

@inline(__always)
private func b3GetNodeAABB(_ node: UnsafePointer<b3MeshNode>) -> b3AABB {
    b3AABB(lowerBound: node.pointee.lowerBound, upperBound: node.pointee.upperBound)
}

private func b3IsConsistent(_ mesh: UnsafePointer<b3MeshData>) -> Bool {
    let triangles = b3GetMeshTriangles(mesh)!
    let vertices = b3GetMeshVertices(mesh)!

    // Check nodes
    var stack: [UnsafePointer<b3MeshNode>] = [b3GetRoot(mesh)!]

    while let node = stack.popLast() {
        let nodeBounds = b3GetNodeAABB(node)

        if b3IsLeaf(node) == false {
            let child1 = b3GetLeftChild(node)
            let bounds1 = b3GetNodeAABB(child1)
            let child2 = b3GetRightChild(node)
            let bounds2 = b3GetNodeAABB(child2)

            if b3AABB_Contains(nodeBounds, bounds1) == false {
                return false
            }

            if b3AABB_Contains(nodeBounds, bounds2) == false {
                return false
            }

            stack.append(child2)
            stack.append(child1)
        } else {
            var triangleBounds = B3_BOUNDS3_EMPTY
            for index in 0 ..< node.pointee.data.asLeaf.triangleCount {
                let triangleIndex = Int32(node.pointee.triangleOffset + index)
                B3_ASSERT(0 <= triangleIndex && triangleIndex < mesh.pointee.triangleCount)

                let triangle = triangles[Int(triangleIndex)]

                var vertexBounds = B3_BOUNDS3_EMPTY
                vertexBounds = b3AABB_AddPoint(vertexBounds, vertices[Int(triangle.index1)])
                vertexBounds = b3AABB_AddPoint(vertexBounds, vertices[Int(triangle.index2)])
                vertexBounds = b3AABB_AddPoint(vertexBounds, vertices[Int(triangle.index3)])

                triangleBounds = b3AABB_Union(triangleBounds, vertexBounds)
            }

            if !b3AABB_Contains(nodeBounds, triangleBounds) {
                return false
            }
        }
    }

    return true
}

func b3IsValidMesh(_ meshData: UnsafePointer<b3MeshData>?) -> Bool {
    guard let meshData else {
        return false
    }

    if meshData.pointee.version != B3_MESH_VERSION {
        return false
    }

    if meshData.pointee.byteCount < Int32(MemoryLayout<b3MeshData>.size) {
        return false
    }

    return b3IsConsistent(meshData)
}

#else

/// The header checks only, as in Box3D's default build (`BOX3D_VALIDATE`
/// undefined).
func b3IsValidMesh(_ meshData: UnsafePointer<b3MeshData>?) -> Bool {
    guard let meshData else {
        return false
    }

    if meshData.pointee.version != B3_MESH_VERSION {
        return false
    }

    if meshData.pointee.byteCount < Int32(MemoryLayout<b3MeshData>.size) {
        return false
    }

    return true
}

#endif

@inline(__always)
private func b3GetStridedVertex(_ vertices: UnsafePointer<b3Vec3>, _ index: Int32, _ stride: Int) -> b3Vec3 {
    UnsafeRawPointer(vertices).load(fromByteOffset: Int(index) * stride, as: b3Vec3.self)
}

// MARK: Welding

/// Node for a vertex linked list
private struct b3VertexNode {
    var vertexIndex: Int32
    var nextNodeIndex: Int32
}

/// verstable's instantiation `b3VertexMap`: `uint64_t` keys, `int` values,
/// `vt_hash_integer` and `vt_cmpr_integer`.
private enum b3VertexMapTraits: b3HashMapTraits {
    typealias Key = UInt64
    typealias Value = Int32

    @inline(__always)
    static func hash(_ key: UInt64) -> UInt64 {
        vt_hash_integer(key)
    }

    @inline(__always)
    static func compare(_ key1: UInt64, _ key2: UInt64) -> Bool {
        vt_cmpr_integer(key1, key2)
    }
}

private typealias b3VertexMap = b3HashMap<b3VertexMapTraits>

private struct b3SpatialHash {
    var nodes: b3Array<b3VertexNode>
    var vertices: UnsafePointer<b3Vec3>
    var vertexCount: Int32
    var stride: Int
    var vertexMap: b3VertexMap
    var cellSize: Float
    var tolerance: Float
}

private func b3CreateSpatialHash(_ vertices: UnsafePointer<b3Vec3>, _ vertexCount: Int32, _ stride: Int, _ tolerance: Float) -> b3SpatialHash {
    var h = b3SpatialHash(
        nodes: b3Array(), vertices: vertices, vertexCount: vertexCount, stride: stride, vertexMap: b3VertexMap(),
        cellSize: 2.0 * tolerance, tolerance: tolerance
    )
    b3Array_CreateN(&h.nodes, vertexCount)

    h.vertexMap.reserve(Int(vertexCount))

    B3_ASSERT(h.cellSize > 0.0)
    return h
}

private func b3DestroySpatialHash(_ h: inout b3SpatialHash) {
    h.vertexMap.cleanup()
    b3Array_Destroy(&h.nodes)
}

/// The key of a grid cell in the map.
@inline(__always)
private func b3CellKey(_ x: Int32, _ y: Int32, _ z: Int32) -> UInt64 {
    var key: UInt64 = 0
    key ^= UInt64(bitPattern: Int64(x)) &+ 0x9e37_79b9 &+ (key << 6) &+ (key >> 2)
    key ^= UInt64(bitPattern: Int64(y)) &+ 0x9e37_79b9 &+ (key << 6) &+ (key >> 2)
    key ^= UInt64(bitPattern: Int64(z)) &+ 0x9e37_79b9 &+ (key << 6) &+ (key >> 2)
    return key
}

/// Welding works by bucketing nearby vertices into identical keys in a hash table.
/// Bucketing is done manually with an array.
private func b3SpatialHash_FindDuplicate(_ h: inout b3SpatialHash, _ currentIndex: Int32) -> Int32 {
    B3_ASSERT(currentIndex < h.vertexCount)
    let stride = h.stride
    let vertex = b3GetStridedVertex(h.vertices, currentIndex, stride)
    let cellSize = h.cellSize
    let tolerance = h.tolerance

    // Get the grid coordinates for the current vertex
    let baseX = b3TruncateToInt32((vertex.x / cellSize).rounded(.down))
    let baseY = b3TruncateToInt32((vertex.y / cellSize).rounded(.down))
    let baseZ = b3TruncateToInt32((vertex.z / cellSize).rounded(.down))

    // Check the current cell and all 26 neighboring cells (3x3x3 - 1)
    for dx: Int32 in -1 ... 1 {
        for dy: Int32 in -1 ... 1 {
            for dz: Int32 in -1 ... 1 {
                let x = baseX &+ dx
                let y = baseY &+ dy
                let z = baseZ &+ dz

                // Compute hash for this neighboring cell (this is the key in the map)
                let key = b3CellKey(x, y, z)

                let it = h.vertexMap.get(key)
                if b3VertexMap.isEnd(it) == false {
                    // Check all vertices in this key
                    var nodeIndex = h.vertexMap.value(it)

                    while nodeIndex != B3_NULL_INDEX {
                        let node = h.nodes[nodeIndex]

                        let existingIndex = node.vertexIndex
                        B3_ASSERT(existingIndex < currentIndex)
                        B3_ASSERT(existingIndex < h.vertexCount)

                        let other = b3GetStridedVertex(h.vertices, existingIndex, stride)

                        // IsEqual inlined: check if vertices are within tolerance
                        if abs(vertex.x - other.x) <= tolerance && abs(vertex.y - other.y) <= tolerance
                            && abs(vertex.z - other.z) <= tolerance
                        {
                            // Found duplicate
                            return existingIndex
                        }

                        nodeIndex = node.nextNodeIndex
                    }
                }
            }
        }
    }

    // No duplicate found, add to hash table
    let currentKey = b3CellKey(baseX, baseY, baseZ)

    let it = h.vertexMap.get(currentKey)
    if b3VertexMap.isEnd(it) == false {
        let nodeIndex = h.vertexMap.value(it)

        let node = b3VertexNode(vertexIndex: currentIndex, nextNodeIndex: nodeIndex)

        h.vertexMap.setValue(it, h.nodes.count)
        b3Array_Push(&h.nodes, node)
    } else {
        let node = b3VertexNode(vertexIndex: currentIndex, nextNodeIndex: B3_NULL_INDEX)

        h.vertexMap.insert(currentKey, h.nodes.count)
        b3Array_Push(&h.nodes, node)
    }

    // Not welded
    return B3_NULL_INDEX
}

private struct b3WeldData {
    var srcVertices: UnsafePointer<b3Vec3>
    var srcIndices: UnsafePointer<Int32>

    var dstVertices: UnsafeMutablePointer<b3Vec3>
    var dstIndices: UnsafeMutablePointer<Int32>

    var vertexCount: Int32
    var indexCount: Int32
    var stride: Int
}

private func b3WeldVertices(_ data: b3WeldData, _ tolerance: Float) -> Int32 {
    let vertexCount = data.vertexCount
    var uniqueCount: Int32 = 0
    let stride = data.stride

    // Create spatial hash and find duplicates
    var spatialHash = b3CreateSpatialHash(data.srcVertices, vertexCount, stride, tolerance)
    var vertexMapping = b3Array<Int32>()
    b3Array_Resize(&vertexMapping, vertexCount)

    for i in 0 ..< vertexCount {
        let duplicateIndex = b3SpatialHash_FindDuplicate(&spatialHash, i)

        if duplicateIndex == B3_NULL_INDEX {
            // New unique vertex
            vertexMapping[i] = uniqueCount
            data.dstVertices[Int(uniqueCount)] = b3GetStridedVertex(data.srcVertices, i, stride)
            uniqueCount += 1
        } else {
            // Found duplicate, map to existing vertex
            vertexMapping[i] = vertexMapping[duplicateIndex]
        }
    }

    // Update indices to reference the new vertex array
    let indexCount = Int(data.indexCount)
    for i in 0 ..< indexCount {
        let srcIndex = data.srcIndices[i]
        B3_ASSERT(0 <= srcIndex && srcIndex < vertexCount)
        data.dstIndices[i] = vertexMapping[srcIndex]
    }

    b3DestroySpatialHash(&spatialHash)
    b3Array_Destroy(&vertexMapping)

    return uniqueCount
}

// MARK: BVH

@inline(__always)
private func b3StoreLeaf(_ node: UnsafeMutablePointer<b3MeshNode>, _ aabb: b3AABB, _ triangleCount: Int32, _ triangleOffset: Int32) {
    node.pointee.data.asLeaf = b3MeshNodeData.AsLeaf(type: B3_MESH_LEAF_NODE, triangleCount: UInt32(bitPattern: triangleCount))
    node.pointee.triangleOffset = UInt32(bitPattern: triangleOffset)
    node.pointee.lowerBound = aabb.lowerBound
    node.pointee.upperBound = aabb.upperBound
}

/// A triangle's bounds and center for the build. C loads four floats at a
/// time across its contiguous floats: the AABB, then the center.
private struct b3Primitive {
    var aabb: b3AABB
    var center: b3Vec3
    var triangleIndex: Int32
    var binIndex: FixedArray3<Int8>
}

/// `b3LoadW4( &p.aabb.lowerBound.x )`.
@inline(__always)
private func b3PrimitiveLoad0(_ p: UnsafePointer<b3Primitive>) -> b3FloatW4 {
    let a = p.pointee.aabb
    return b3FloatW4(x: a.lowerBound.x, y: a.lowerBound.y, z: a.lowerBound.z, w: a.upperBound.x)
}

/// `b3LoadW4( &p.aabb.lowerBound.x + 2 )`.
@inline(__always)
private func b3PrimitiveLoad2(_ p: UnsafePointer<b3Primitive>) -> b3FloatW4 {
    let a = p.pointee.aabb
    return b3FloatW4(x: a.lowerBound.z, y: a.upperBound.x, z: a.upperBound.y, w: a.upperBound.z)
}

/// `b3LoadW4( &p.aabb.lowerBound.x + 5 )`.
@inline(__always)
private func b3PrimitiveLoad5(_ p: UnsafePointer<b3Primitive>) -> b3FloatW4 {
    let a = p.pointee.aabb
    let c = p.pointee.center
    return b3FloatW4(x: a.upperBound.z, y: c.x, z: c.y, w: c.z)
}

/// The NEON build's `b3BlendW4( b, a, b3LessThanW4( a, b ) )`.
@inline(__always)
private func b3PrimitiveMinW4(_ a: b3FloatW4, _ b: b3FloatW4) -> b3FloatW4 {
    b3BlendW4(b, a, b3LessThanW4(a, b))
}

/// The NEON build's `b3BlendW4( b, a, b3GreaterThanW4( a, b ) )`.
@inline(__always)
private func b3PrimitiveMaxW4(_ a: b3FloatW4, _ b: b3FloatW4) -> b3FloatW4 {
    b3BlendW4(b, a, b3GreaterThanW4(a, b))
}

@inline(__always)
private func b3PrimitiveLanes(_ v: b3FloatW4, _ first: Int32) -> b3Vec3 {
    b3Vec3(x: v[first], y: v[first + 1], z: v[first + 2])
}

private func b3PrimitiveBounds(_ primitives: UnsafePointer<b3Primitive>, _ count: Int32) -> b3AABB {
    var lower = b3SplatW4(FLT_MAX)
    var upper = b3SplatW4(-FLT_MAX)

    for i in 0 ..< Int(count) {
        let p = primitives + i
        lower = b3PrimitiveMinW4(lower, b3PrimitiveLoad0(p))
        upper = b3PrimitiveMaxW4(upper, b3PrimitiveLoad2(p))
    }

    return b3AABB(lowerBound: b3PrimitiveLanes(lower, 0), upperBound: b3PrimitiveLanes(upper, 1))
}

private func b3PrimitiveCenterBounds(_ primitives: UnsafePointer<b3Primitive>, _ count: Int32) -> b3AABB {
    var lower = b3PrimitiveLoad5(primitives)
    var upper = lower

    var i = 1
    while i < Int(count) {
        let center = b3PrimitiveLoad5(primitives + i)
        lower = b3PrimitiveMinW4(lower, center)
        upper = b3PrimitiveMaxW4(upper, center)
        i += 1
    }

    return b3AABB(lowerBound: b3PrimitiveLanes(lower, 1), upperBound: b3PrimitiveLanes(upper, 1))
}

private struct b3Bucket {
    var lower: b3FloatW4
    var upper: b3FloatW4
    var count: Int32
}

private struct b3Split {
    var leftBounds: b3AABB
    var rightBounds: b3AABB
    var axis: Int32
    var index: Int32

    init() {
        leftBounds = b3AABB()
        rightBounds = b3AABB()
        axis = 0
        index = 0
    }
}

@inline(__always)
private func b3SwapPrimitives(_ primitives: UnsafeMutablePointer<b3Primitive>, _ i: Int, _ j: Int) {
    let temp = primitives[i]
    primitives[i] = primitives[j]
    primitives[j] = temp
}

private func b3SplitBinnedSah(_ count: Int32, _ primitives: UnsafeMutablePointer<b3Primitive>) -> b3Split {
    var split = b3Split()
    split.axis = -1
    split.index = -1

    // Compute bounds of primitive centroids and choose split axis
    let bounds = b3PrimitiveCenterBounds(primitives, count)
    let emptyLower = b3SplatW4(FLT_MAX)
    let emptyUpper = b3SplatW4(-FLT_MAX)

    // Compute costs for splitting after each bucket and keep track of best split
    // This is a small O(n^2) loop. This can be further optimized, but it is already
    // very fast and is kept for simplicity right now.
    var bestBucket: Int32 = -1
    var bestCost = FLT_MAX

    let extent = b3AABB_Extents(bounds)
    var binAxis = FixedArray3(repeating: false)
    var factors = FixedArray3<Float>(repeating: 0)

    return withUnsafeTemporaryAllocation(of: b3Bucket.self, capacity: 3 * Int(B3_BIN_COUNT)) { axisBucketsBuffer in
        let axisBuckets = axisBucketsBuffer.baseAddress!
        let binCount = Int(B3_BIN_COUNT)

        for axis in 0 ..< 3 {
            binAxis[axis] = b3GetByIndex(extent, Int32(axis)) >= B3_LINEAR_SLOP
            factors[axis] = binAxis[axis]
                ? Float(B3_BIN_COUNT) * (1.0 - FLT_EPSILON)
                    / (b3GetByIndex(bounds.upperBound, Int32(axis)) - b3GetByIndex(bounds.lowerBound, Int32(axis)))
                : 0.0

            for i in 0 ..< binCount {
                (axisBuckets + axis * binCount + i).initialize(to: b3Bucket(lower: emptyLower, upper: emptyUpper, count: 0))
            }
        }

        for i in 0 ..< Int(count) {
            let center = primitives[i].center
            let indexX = b3TruncateToInt32(factors[0] * (center.x - bounds.lowerBound.x))
            let indexY = b3TruncateToInt32(factors[1] * (center.y - bounds.lowerBound.y))
            let indexZ = b3TruncateToInt32(factors[2] * (center.z - bounds.lowerBound.z))
            B3_ASSERT(0 <= indexX && indexX < B3_BIN_COUNT)
            B3_ASSERT(0 <= indexY && indexY < B3_BIN_COUNT)
            B3_ASSERT(0 <= indexZ && indexZ < B3_BIN_COUNT)

            primitives[i].binIndex[0] = Int8(truncatingIfNeeded: indexX)
            primitives[i].binIndex[1] = Int8(truncatingIfNeeded: indexY)
            primitives[i].binIndex[2] = Int8(truncatingIfNeeded: indexZ)

            let p = UnsafePointer(primitives + i)
            let lower = b3PrimitiveLoad0(p)
            let upper = b3PrimitiveLoad2(p)

            let bucketX = axisBuckets + 0 * binCount + Int(indexX)
            bucketX.pointee.count += 1
            bucketX.pointee.lower = b3PrimitiveMinW4(bucketX.pointee.lower, lower)
            bucketX.pointee.upper = b3PrimitiveMaxW4(bucketX.pointee.upper, upper)

            let bucketY = axisBuckets + 1 * binCount + Int(indexY)
            bucketY.pointee.count += 1
            bucketY.pointee.lower = b3PrimitiveMinW4(bucketY.pointee.lower, lower)
            bucketY.pointee.upper = b3PrimitiveMaxW4(bucketY.pointee.upper, upper)

            let bucketZ = axisBuckets + 2 * binCount + Int(indexZ)
            bucketZ.pointee.count += 1
            bucketZ.pointee.lower = b3PrimitiveMinW4(bucketZ.pointee.lower, lower)
            bucketZ.pointee.upper = b3PrimitiveMaxW4(bucketZ.pointee.upper, upper)
        }

        for axis in 0 ..< 3 {
            if binAxis[axis] == false {
                continue
            }

            let buckets = axisBuckets + axis * binCount

            // Evaluate splits
            for i in 0 ..< binCount - 1 {
                var leftCount: Int32 = 0
                var leftLower = emptyLower
                var leftUpper = emptyUpper
                for k in 0 ... i {
                    leftCount += buckets[k].count
                    leftLower = b3PrimitiveMinW4(leftLower, buckets[k].lower)
                    leftUpper = b3PrimitiveMaxW4(leftUpper, buckets[k].upper)
                }

                var rightCount: Int32 = 0
                var rightLower = emptyLower
                var rightUpper = emptyUpper
                for k in (i + 1) ..< binCount {
                    rightCount += buckets[k].count
                    rightLower = b3PrimitiveMinW4(rightLower, buckets[k].lower)
                    rightUpper = b3PrimitiveMaxW4(rightUpper, buckets[k].upper)
                }

                let leftBounds = b3AABB(lowerBound: b3PrimitiveLanes(leftLower, 0), upperBound: b3PrimitiveLanes(leftUpper, 1))
                let rightBounds = b3AABB(lowerBound: b3PrimitiveLanes(rightLower, 0), upperBound: b3PrimitiveLanes(rightUpper, 1))

                B3_ASSERT(leftCount + rightCount == count)
                if leftCount > 0 && rightCount > 0 {
                    let cost = Float(leftCount) * b3AABB_Area(leftBounds) + Float(rightCount) * b3AABB_Area(rightBounds)

                    if cost < bestCost {
                        bestBucket = Int32(i)
                        bestCost = cost

                        split.axis = Int32(axis)
                        split.index = leftCount
                        split.leftBounds = leftBounds
                        split.rightBounds = rightBounds
                    }
                }
            }
        }

        // Partition
        if bestBucket >= 0 {
            let axis = Int(split.axis)

            var splitIndex = 0
            for i in 0 ..< Int(count) {
                let index = Int32(primitives[i].binIndex[axis])

                if index <= bestBucket {
                    b3SwapPrimitives(primitives, i, splitIndex)
                    splitIndex += 1
                }
            }
            B3_ASSERT(Int32(splitIndex) == split.index)
        }

        return split
    }
}

private func b3SplitHalf(_ count: Int32, _ primitives: UnsafeMutablePointer<b3Primitive>) -> b3Split {
    // Split in the middle
    let splitIndex = count / 2

    let leftBounds = b3PrimitiveBounds(primitives, splitIndex)
    let rightBounds = b3PrimitiveBounds(primitives + Int(splitIndex), count - splitIndex)

    let bounds = b3AABB_Union(leftBounds, rightBounds)
    let axis = b3MajorAxis(b3AABB_Extents(bounds))

    var split = b3Split()
    split.axis = axis
    split.index = splitIndex
    split.leftBounds = leftBounds
    split.rightBounds = rightBounds

    return split
}

/// Hoare partition of the primitives on one axis of their centers.
@inline(__always)
private func b3PartitionMedian(
    _ primitives: UnsafeMutablePointer<b3Primitive>, _ count: Int32, _ axis: Int32, _ pivot: Float
) -> Int32 {
    var i1 = 0
    var i2 = Int(count)

    while i1 < i2 {
        while i1 < i2 && b3GetByIndex(primitives[i1].center, axis) < pivot {
            i1 += 1
        }

        while i1 < i2 && b3GetByIndex(primitives[i2 - 1].center, axis) >= pivot {
            i2 -= 1
        }

        if i1 < i2 {
            // Swap primitives
            b3SwapPrimitives(primitives, i1, i2 - 1)

            i1 += 1
            i2 -= 1
        }
    }
    B3_ASSERT(i1 == i2)
    return Int32(i1)
}

private func b3SplitMedian(_ count: Int32, _ primitives: UnsafeMutablePointer<b3Primitive>) -> b3Split {
    B3_ASSERT(count > 2)

    let centerBounds = b3PrimitiveCenterBounds(primitives, count)
    let lowerBound = centerBounds.lowerBound
    let upperBound = centerBounds.upperBound

    let d = b3Sub(upperBound, lowerBound)
    let c = b3MulSV(0.5, b3Add(lowerBound, upperBound))

    var split = b3Split()
    split.index = -1

    // Partition longest axis using the Hoare partition scheme
    // https://en.wikipedia.org/wiki/Quicksort
    // https://nicholasvadivelu.com/2021/01/11/array-partition/
    var i1: Int32
    if d.x >= d.y && d.x >= d.z {
        split.axis = 0
        i1 = b3PartitionMedian(primitives, count, 0, c.x)
    } else if d.y >= d.z {
        split.axis = 1
        i1 = b3PartitionMedian(primitives, count, 1, c.y)
    } else {
        split.axis = 2
        i1 = b3PartitionMedian(primitives, count, 2, c.z)
    }
    B3_ASSERT(0 <= i1 && i1 < count)

    if i1 == 0 || i1 == count - 1 {
        // failed to split
        i1 = count / 2
    }

    split.index = i1
    split.leftBounds = b3PrimitiveBounds(primitives, i1)
    split.rightBounds = b3PrimitiveBounds(primitives + Int(i1), count - i1)
    return split
}

#if B3_ENABLE_VALIDATION

private func b3ValidateSplit(_ count: Int32, _ primitives: UnsafePointer<b3Primitive>, _ split: b3Split) -> Bool {
    if split.axis < 0 {
        return false
    }

    for i in 0 ..< Int(split.index) {
        if !b3AABB_Contains(split.leftBounds, primitives[i].aabb) {
            return false
        }
    }

    for i in Int(split.index) ..< Int(count) {
        if !b3AABB_Contains(split.rightBounds, primitives[i].aabb) {
            return false
        }
    }

    return true
}

#endif

private func b3BuildRecursive(
    _ nodes: inout b3Array<b3MeshNode>, _ count: Int32, _ primitives: UnsafeMutablePointer<b3Primitive>,
    _ base: UnsafeMutablePointer<b3Primitive>, _ useMedianSplit: Bool, _ height: inout Int32
) -> Int32 {
    if count > B3_DESIRED_TRIANGLES_PER_LEAF {
        // Try to split the input set using the SAH
        var split: b3Split
        if useMedianSplit {
            split = b3SplitMedian(count, primitives)
        } else {
            split = b3SplitBinnedSah(count, primitives)
        }

        if split.axis < 0 {
            if count > B3_MAXIMUM_TRIANGLES_PER_LEAF {
                // Re-split. This is a less optimal split and can create more false positives!
                split = b3SplitHalf(count, primitives)
            } else {
                let bounds = b3PrimitiveBounds(primitives, count)

                // We have only a few triangles left. Create a leaf.
                // C leaves `height` unwritten here.
                let index = b3Array_AddIndex(&nodes)
                b3StoreLeaf(nodes.data! + Int(index), bounds, count, Int32(primitives - base))

                return index
            }
        }
        #if B3_ENABLE_VALIDATION
        B3_ASSERT(b3ValidateSplit(count, primitives, split))
        #endif

        // Allocate node and recurse
        let index = b3Array_AddIndex(&nodes)
        var heightLeft: Int32 = 0
        var heightRight: Int32 = 0
        let leftIndex = b3BuildRecursive(&nodes, split.index, primitives, base, useMedianSplit, &heightLeft)
        let rightIndex = b3BuildRecursive(
            &nodes, count - split.index, primitives + Int(split.index), base, useMedianSplit, &heightRight
        )

        height = b3MaxInt(heightLeft, heightRight) + 1

        _ = leftIndex
        B3_ASSERT(leftIndex - index == 1 && rightIndex - index > 1)

        let aabb = b3AABB_Union(split.leftBounds, split.rightBounds)
        let node = b3Array_Get(nodes, index)
        node.pointee.data.asNode = b3MeshNodeData.AsNode(axis: UInt32(bitPattern: split.axis), childOffset: UInt32(bitPattern: rightIndex - index))
        node.pointee.lowerBound = aabb.lowerBound
        node.pointee.upperBound = aabb.upperBound

        // Zero so mesh->hash is deterministic
        node.pointee.triangleOffset = 0

        return index
    }

    let aabb = b3PrimitiveBounds(primitives, count)

    let index = b3Array_AddIndex(&nodes)
    b3StoreLeaf(nodes.data! + Int(index), aabb, count, Int32(primitives - base))

    height = 1

    return index
}

private func b3SortMeshTriangles(_ mesh: UnsafeMutablePointer<b3MeshData>) -> Bool {
    let triangles = b3GetMeshTrianglesWrite(mesh)!
    let materialIndices = b3GetMeshMaterialIndicesWrite(mesh)!

    // Sort triangles in depth-first-order
    var offset: Int32 = 0
    var tempTriangles = b3Array<b3MeshTriangle>()
    b3Array_CreateN(&tempTriangles, mesh.pointee.triangleCount)

    var tempMaterialIndices = b3Array<UInt8>()
    b3Array_CreateN(&tempMaterialIndices, mesh.pointee.triangleCount)

    let success = withUnsafeTemporaryAllocation(of: UnsafeMutablePointer<b3MeshNode>.self, capacity: Int(B3_MESH_STACK_SIZE)) { stackBuffer in
        let stack = stackBuffer.baseAddress!
        var count = 0
        stack[count] = b3GetMeshNodesWrite(mesh)!
        count += 1

        while count > 0 {
            count -= 1
            let node = stack[count]

            if b3IsLeaf(node) == false {
                if count >= Int(B3_MESH_STACK_SIZE) - 2 {
                    return false
                }

                stack[count] = UnsafeMutablePointer(mutating: b3GetRightChild(node))
                count += 1
                stack[count] = UnsafeMutablePointer(mutating: b3GetLeftChild(node))
                count += 1
            } else {
                let triangleCount = Int32(bitPattern: node.pointee.data.asLeaf.triangleCount)
                let triangleOffset = Int32(bitPattern: node.pointee.triangleOffset)

                for triangle in 0 ..< triangleCount {
                    let index = Int(triangleOffset + triangle)
                    b3Array_Push(&tempTriangles, triangles[index])
                    b3Array_Push(&tempMaterialIndices, materialIndices[index])
                }

                node.pointee.triangleOffset = UInt32(bitPattern: offset)
                offset += triangleCount
            }
        }

        return true
    }

    if success == false {
        // C returns here without freeing the temporary arrays.
        b3Array_Destroy(&tempTriangles)
        b3Array_Destroy(&tempMaterialIndices)
        return false
    }

    B3_ASSERT(offset == tempTriangles.count)
    B3_ASSERT(tempTriangles.count == mesh.pointee.triangleCount)
    B3_ASSERT(tempMaterialIndices.count == mesh.pointee.triangleCount)

    // Copy sorted triangle array back to tree
    triangles.update(from: tempTriangles.data!, count: Int(mesh.pointee.triangleCount))
    materialIndices.update(from: tempMaterialIndices.data!, count: Int(mesh.pointee.triangleCount))

    b3Array_Destroy(&tempTriangles)
    b3Array_Destroy(&tempMaterialIndices)

    return true
}

// MARK: Edges

private struct b3MeshEdge {
    var vertex1: Int32
    var vertex2: Int32
    var triangle1: Int32
    var triangle2: Int32
    var triangleCount: UInt16

    // The index of an edge within the parent triangle: 0, 1, or 2. 0xFF is unset
    var triangleEdgeIndex1: UInt8
    var triangleEdgeIndex2: UInt8
}

private let B3_EDGE_ANGLE_STEPS: Float = 127.0

/// Lookup table for 8-bit compressed triangle neighbor angles, as C's bits.
private let s_quantizedCosSin: [b3CosSin] = [
    b3CosSin(cosine: Float(bitPattern: 0x3F800000), sine: Float(bitPattern: 0x00000000)),
    b3CosSin(cosine: Float(bitPattern: 0x3F7FFAFD), sine: Float(bitPattern: 0x3C4AA3D2)),
    b3CosSin(cosine: Float(bitPattern: 0x3F7FEBF3), sine: Float(bitPattern: 0x3CCA9FDB)),
    b3CosSin(cosine: Float(bitPattern: 0x3F7FD2E4), sine: Float(bitPattern: 0x3D17F2EE)),
    b3CosSin(cosine: Float(bitPattern: 0x3F7FAFD0), sine: Float(bitPattern: 0x3D4A8FFC)),
    b3CosSin(cosine: Float(bitPattern: 0x3F7F82B8), sine: Float(bitPattern: 0x3D7D251B)),
    b3CosSin(cosine: Float(bitPattern: 0x3F7F4B9F), sine: Float(bitPattern: 0x3D97D828)),
    b3CosSin(cosine: Float(bitPattern: 0x3F7F0A86), sine: Float(bitPattern: 0x3DB117D0)),
    b3CosSin(cosine: Float(bitPattern: 0x3F7EBF71), sine: Float(bitPattern: 0x3DCA5089)),
    b3CosSin(cosine: Float(bitPattern: 0x3F7E6A61), sine: Float(bitPattern: 0x3DE38155)),
    b3CosSin(cosine: Float(bitPattern: 0x3F7E0B5B), sine: Float(bitPattern: 0x3DFCA939)),
    b3CosSin(cosine: Float(bitPattern: 0x3F7DA262), sine: Float(bitPattern: 0x3E0AE39B)),
    b3CosSin(cosine: Float(bitPattern: 0x3F7D2F7A), sine: Float(bitPattern: 0x3E176D2A)),
    b3CosSin(cosine: Float(bitPattern: 0x3F7CB2A8), sine: Float(bitPattern: 0x3E23F0CB)),
    b3CosSin(cosine: Float(bitPattern: 0x3F7C2BF1), sine: Float(bitPattern: 0x3E306E00)),
    b3CosSin(cosine: Float(bitPattern: 0x3F7B9B59), sine: Float(bitPattern: 0x3E3CE44C)),
    b3CosSin(cosine: Float(bitPattern: 0x3F7B00E6), sine: Float(bitPattern: 0x3E495333)),
    b3CosSin(cosine: Float(bitPattern: 0x3F7A5CA0), sine: Float(bitPattern: 0x3E55BA37)),
    b3CosSin(cosine: Float(bitPattern: 0x3F79AE8B), sine: Float(bitPattern: 0x3E6218DC)),
    b3CosSin(cosine: Float(bitPattern: 0x3F78F6AF), sine: Float(bitPattern: 0x3E6E6EA7)),
    b3CosSin(cosine: Float(bitPattern: 0x3F783513), sine: Float(bitPattern: 0x3E7ABB1B)),
    b3CosSin(cosine: Float(bitPattern: 0x3F7769BF), sine: Float(bitPattern: 0x3E837EDF)),
    b3CosSin(cosine: Float(bitPattern: 0x3F7694BA), sine: Float(bitPattern: 0x3E899B0A)),
    b3CosSin(cosine: Float(bitPattern: 0x3F75B60D), sine: Float(bitPattern: 0x3E8FB1D1)),
    b3CosSin(cosine: Float(bitPattern: 0x3F74CDC1), sine: Float(bitPattern: 0x3E95C2F8)),
    b3CosSin(cosine: Float(bitPattern: 0x3F73DBDF), sine: Float(bitPattern: 0x3E9BCE42)),
    b3CosSin(cosine: Float(bitPattern: 0x3F72E06F), sine: Float(bitPattern: 0x3EA1D371)),
    b3CosSin(cosine: Float(bitPattern: 0x3F71DB7D), sine: Float(bitPattern: 0x3EA7D24A)),
    b3CosSin(cosine: Float(bitPattern: 0x3F70CD12), sine: Float(bitPattern: 0x3EADCA90)),
    b3CosSin(cosine: Float(bitPattern: 0x3F6FB539), sine: Float(bitPattern: 0x3EB3BC08)),
    b3CosSin(cosine: Float(bitPattern: 0x3F6E93FD), sine: Float(bitPattern: 0x3EB9A677)),
    b3CosSin(cosine: Float(bitPattern: 0x3F6D6968), sine: Float(bitPattern: 0x3EBF899F)),
    b3CosSin(cosine: Float(bitPattern: 0x3F6C3588), sine: Float(bitPattern: 0x3EC56548)),
    b3CosSin(cosine: Float(bitPattern: 0x3F6AF867), sine: Float(bitPattern: 0x3ECB3936)),
    b3CosSin(cosine: Float(bitPattern: 0x3F69B213), sine: Float(bitPattern: 0x3ED1052E)),
    b3CosSin(cosine: Float(bitPattern: 0x3F686298), sine: Float(bitPattern: 0x3ED6C8F7)),
    b3CosSin(cosine: Float(bitPattern: 0x3F670A03), sine: Float(bitPattern: 0x3EDC8456)),
    b3CosSin(cosine: Float(bitPattern: 0x3F65A862), sine: Float(bitPattern: 0x3EE23713)),
    b3CosSin(cosine: Float(bitPattern: 0x3F643DC2), sine: Float(bitPattern: 0x3EE7E0F3)),
    b3CosSin(cosine: Float(bitPattern: 0x3F62CA32), sine: Float(bitPattern: 0x3EED81BF)),
    b3CosSin(cosine: Float(bitPattern: 0x3F614DC1), sine: Float(bitPattern: 0x3EF3193E)),
    b3CosSin(cosine: Float(bitPattern: 0x3F5FC87C), sine: Float(bitPattern: 0x3EF8A738)),
    b3CosSin(cosine: Float(bitPattern: 0x3F5E3A74), sine: Float(bitPattern: 0x3EFE2B75)),
    b3CosSin(cosine: Float(bitPattern: 0x3F5CA3B9), sine: Float(bitPattern: 0x3F01D2DF)),
    b3CosSin(cosine: Float(bitPattern: 0x3F5B0459), sine: Float(bitPattern: 0x3F048AED)),
    b3CosSin(cosine: Float(bitPattern: 0x3F595C65), sine: Float(bitPattern: 0x3F073DCB)),
    b3CosSin(cosine: Float(bitPattern: 0x3F57ABEE), sine: Float(bitPattern: 0x3F09EB5D)),
    b3CosSin(cosine: Float(bitPattern: 0x3F55F305), sine: Float(bitPattern: 0x3F0C9389)),
    b3CosSin(cosine: Float(bitPattern: 0x3F5431BB), sine: Float(bitPattern: 0x3F0F3633)),
    b3CosSin(cosine: Float(bitPattern: 0x3F526822), sine: Float(bitPattern: 0x3F11D341)),
    b3CosSin(cosine: Float(bitPattern: 0x3F50964B), sine: Float(bitPattern: 0x3F146A99)),
    b3CosSin(cosine: Float(bitPattern: 0x3F4EBC49), sine: Float(bitPattern: 0x3F16FC22)),
    b3CosSin(cosine: Float(bitPattern: 0x3F4CDA2F), sine: Float(bitPattern: 0x3F1987C0)),
    b3CosSin(cosine: Float(bitPattern: 0x3F4AF00E), sine: Float(bitPattern: 0x3F1C0D5C)),
    b3CosSin(cosine: Float(bitPattern: 0x3F48FDFB), sine: Float(bitPattern: 0x3F1E8CDA)),
    b3CosSin(cosine: Float(bitPattern: 0x3F47040A), sine: Float(bitPattern: 0x3F210624)),
    b3CosSin(cosine: Float(bitPattern: 0x3F45024C), sine: Float(bitPattern: 0x3F23791F)),
    b3CosSin(cosine: Float(bitPattern: 0x3F42F8D8), sine: Float(bitPattern: 0x3F25E5B3)),
    b3CosSin(cosine: Float(bitPattern: 0x3F40E7C1), sine: Float(bitPattern: 0x3F284BC8)),
    b3CosSin(cosine: Float(bitPattern: 0x3F3ECF1C), sine: Float(bitPattern: 0x3F2AAB45)),
    b3CosSin(cosine: Float(bitPattern: 0x3F3CAEFE), sine: Float(bitPattern: 0x3F2D0414)),
    b3CosSin(cosine: Float(bitPattern: 0x3F3A877D), sine: Float(bitPattern: 0x3F2F561C)),
    b3CosSin(cosine: Float(bitPattern: 0x3F3858AD), sine: Float(bitPattern: 0x3F31A146)),
    b3CosSin(cosine: Float(bitPattern: 0x3F3622A5), sine: Float(bitPattern: 0x3F33E57B)),
    b3CosSin(cosine: Float(bitPattern: 0x3F33E57B), sine: Float(bitPattern: 0x3F3622A5)),
    b3CosSin(cosine: Float(bitPattern: 0x3F31A146), sine: Float(bitPattern: 0x3F3858AD)),
    b3CosSin(cosine: Float(bitPattern: 0x3F2F561C), sine: Float(bitPattern: 0x3F3A877D)),
    b3CosSin(cosine: Float(bitPattern: 0x3F2D0414), sine: Float(bitPattern: 0x3F3CAEFE)),
    b3CosSin(cosine: Float(bitPattern: 0x3F2AAB45), sine: Float(bitPattern: 0x3F3ECF1C)),
    b3CosSin(cosine: Float(bitPattern: 0x3F284BC8), sine: Float(bitPattern: 0x3F40E7C1)),
    b3CosSin(cosine: Float(bitPattern: 0x3F25E5B3), sine: Float(bitPattern: 0x3F42F8D8)),
    b3CosSin(cosine: Float(bitPattern: 0x3F23791F), sine: Float(bitPattern: 0x3F45024C)),
    b3CosSin(cosine: Float(bitPattern: 0x3F210624), sine: Float(bitPattern: 0x3F47040A)),
    b3CosSin(cosine: Float(bitPattern: 0x3F1E8CDA), sine: Float(bitPattern: 0x3F48FDFB)),
    b3CosSin(cosine: Float(bitPattern: 0x3F1C0D5C), sine: Float(bitPattern: 0x3F4AF00E)),
    b3CosSin(cosine: Float(bitPattern: 0x3F1987C0), sine: Float(bitPattern: 0x3F4CDA2F)),
    b3CosSin(cosine: Float(bitPattern: 0x3F16FC22), sine: Float(bitPattern: 0x3F4EBC49)),
    b3CosSin(cosine: Float(bitPattern: 0x3F146A99), sine: Float(bitPattern: 0x3F50964B)),
    b3CosSin(cosine: Float(bitPattern: 0x3F11D341), sine: Float(bitPattern: 0x3F526822)),
    b3CosSin(cosine: Float(bitPattern: 0x3F0F3633), sine: Float(bitPattern: 0x3F5431BB)),
    b3CosSin(cosine: Float(bitPattern: 0x3F0C9389), sine: Float(bitPattern: 0x3F55F305)),
    b3CosSin(cosine: Float(bitPattern: 0x3F09EB5D), sine: Float(bitPattern: 0x3F57ABEE)),
    b3CosSin(cosine: Float(bitPattern: 0x3F073DCB), sine: Float(bitPattern: 0x3F595C65)),
    b3CosSin(cosine: Float(bitPattern: 0x3F048AED), sine: Float(bitPattern: 0x3F5B0459)),
    b3CosSin(cosine: Float(bitPattern: 0x3F01D2DF), sine: Float(bitPattern: 0x3F5CA3B9)),
    b3CosSin(cosine: Float(bitPattern: 0x3EFE2B75), sine: Float(bitPattern: 0x3F5E3A74)),
    b3CosSin(cosine: Float(bitPattern: 0x3EF8A738), sine: Float(bitPattern: 0x3F5FC87C)),
    b3CosSin(cosine: Float(bitPattern: 0x3EF3193E), sine: Float(bitPattern: 0x3F614DC1)),
    b3CosSin(cosine: Float(bitPattern: 0x3EED81BF), sine: Float(bitPattern: 0x3F62CA32)),
    b3CosSin(cosine: Float(bitPattern: 0x3EE7E0F3), sine: Float(bitPattern: 0x3F643DC2)),
    b3CosSin(cosine: Float(bitPattern: 0x3EE23713), sine: Float(bitPattern: 0x3F65A862)),
    b3CosSin(cosine: Float(bitPattern: 0x3EDC8456), sine: Float(bitPattern: 0x3F670A03)),
    b3CosSin(cosine: Float(bitPattern: 0x3ED6C8F7), sine: Float(bitPattern: 0x3F686298)),
    b3CosSin(cosine: Float(bitPattern: 0x3ED1052E), sine: Float(bitPattern: 0x3F69B213)),
    b3CosSin(cosine: Float(bitPattern: 0x3ECB3936), sine: Float(bitPattern: 0x3F6AF867)),
    b3CosSin(cosine: Float(bitPattern: 0x3EC56548), sine: Float(bitPattern: 0x3F6C3588)),
    b3CosSin(cosine: Float(bitPattern: 0x3EBF899F), sine: Float(bitPattern: 0x3F6D6968)),
    b3CosSin(cosine: Float(bitPattern: 0x3EB9A677), sine: Float(bitPattern: 0x3F6E93FD)),
    b3CosSin(cosine: Float(bitPattern: 0x3EB3BC08), sine: Float(bitPattern: 0x3F6FB539)),
    b3CosSin(cosine: Float(bitPattern: 0x3EADCA90), sine: Float(bitPattern: 0x3F70CD12)),
    b3CosSin(cosine: Float(bitPattern: 0x3EA7D24A), sine: Float(bitPattern: 0x3F71DB7D)),
    b3CosSin(cosine: Float(bitPattern: 0x3EA1D371), sine: Float(bitPattern: 0x3F72E06F)),
    b3CosSin(cosine: Float(bitPattern: 0x3E9BCE42), sine: Float(bitPattern: 0x3F73DBDF)),
    b3CosSin(cosine: Float(bitPattern: 0x3E95C2F8), sine: Float(bitPattern: 0x3F74CDC1)),
    b3CosSin(cosine: Float(bitPattern: 0x3E8FB1D1), sine: Float(bitPattern: 0x3F75B60D)),
    b3CosSin(cosine: Float(bitPattern: 0x3E899B0A), sine: Float(bitPattern: 0x3F7694BA)),
    b3CosSin(cosine: Float(bitPattern: 0x3E837EDF), sine: Float(bitPattern: 0x3F7769BF)),
    b3CosSin(cosine: Float(bitPattern: 0x3E7ABB1B), sine: Float(bitPattern: 0x3F783513)),
    b3CosSin(cosine: Float(bitPattern: 0x3E6E6EA7), sine: Float(bitPattern: 0x3F78F6AF)),
    b3CosSin(cosine: Float(bitPattern: 0x3E6218DC), sine: Float(bitPattern: 0x3F79AE8B)),
    b3CosSin(cosine: Float(bitPattern: 0x3E55BA37), sine: Float(bitPattern: 0x3F7A5CA0)),
    b3CosSin(cosine: Float(bitPattern: 0x3E495333), sine: Float(bitPattern: 0x3F7B00E6)),
    b3CosSin(cosine: Float(bitPattern: 0x3E3CE44C), sine: Float(bitPattern: 0x3F7B9B59)),
    b3CosSin(cosine: Float(bitPattern: 0x3E306E00), sine: Float(bitPattern: 0x3F7C2BF1)),
    b3CosSin(cosine: Float(bitPattern: 0x3E23F0CB), sine: Float(bitPattern: 0x3F7CB2A8)),
    b3CosSin(cosine: Float(bitPattern: 0x3E176D2A), sine: Float(bitPattern: 0x3F7D2F7A)),
    b3CosSin(cosine: Float(bitPattern: 0x3E0AE39B), sine: Float(bitPattern: 0x3F7DA262)),
    b3CosSin(cosine: Float(bitPattern: 0x3DFCA939), sine: Float(bitPattern: 0x3F7E0B5B)),
    b3CosSin(cosine: Float(bitPattern: 0x3DE38155), sine: Float(bitPattern: 0x3F7E6A61)),
    b3CosSin(cosine: Float(bitPattern: 0x3DCA5089), sine: Float(bitPattern: 0x3F7EBF71)),
    b3CosSin(cosine: Float(bitPattern: 0x3DB117D0), sine: Float(bitPattern: 0x3F7F0A86)),
    b3CosSin(cosine: Float(bitPattern: 0x3D97D828), sine: Float(bitPattern: 0x3F7F4B9F)),
    b3CosSin(cosine: Float(bitPattern: 0x3D7D251B), sine: Float(bitPattern: 0x3F7F82B8)),
    b3CosSin(cosine: Float(bitPattern: 0x3D4A8FFC), sine: Float(bitPattern: 0x3F7FAFD0)),
    b3CosSin(cosine: Float(bitPattern: 0x3D17F2EE), sine: Float(bitPattern: 0x3F7FD2E4)),
    b3CosSin(cosine: Float(bitPattern: 0x3CCA9FDB), sine: Float(bitPattern: 0x3F7FEBF3)),
    b3CosSin(cosine: Float(bitPattern: 0x3C4AA3D2), sine: Float(bitPattern: 0x3F7FFAFD)),
    b3CosSin(cosine: Float(bitPattern: 0x00000000), sine: Float(bitPattern: 0x3F800000)),
    b3CosSin(cosine: Float(bitPattern: 0xBC4AA3D2), sine: Float(bitPattern: 0x3F7FFAFD)),
    b3CosSin(cosine: Float(bitPattern: 0xBCCA9FDB), sine: Float(bitPattern: 0x3F7FEBF3)),
    b3CosSin(cosine: Float(bitPattern: 0xBD17F2EE), sine: Float(bitPattern: 0x3F7FD2E4)),
    b3CosSin(cosine: Float(bitPattern: 0xBD4A8FFC), sine: Float(bitPattern: 0x3F7FAFD0)),
    b3CosSin(cosine: Float(bitPattern: 0xBD7D251B), sine: Float(bitPattern: 0x3F7F82B8)),
    b3CosSin(cosine: Float(bitPattern: 0xBD97D828), sine: Float(bitPattern: 0x3F7F4B9F)),
    b3CosSin(cosine: Float(bitPattern: 0xBDB117D0), sine: Float(bitPattern: 0x3F7F0A86)),
    b3CosSin(cosine: Float(bitPattern: 0xBDCA5089), sine: Float(bitPattern: 0x3F7EBF71)),
    b3CosSin(cosine: Float(bitPattern: 0xBDE38155), sine: Float(bitPattern: 0x3F7E6A61)),
    b3CosSin(cosine: Float(bitPattern: 0xBDFCA939), sine: Float(bitPattern: 0x3F7E0B5B)),
    b3CosSin(cosine: Float(bitPattern: 0xBE0AE39B), sine: Float(bitPattern: 0x3F7DA262)),
    b3CosSin(cosine: Float(bitPattern: 0xBE176D2A), sine: Float(bitPattern: 0x3F7D2F7A)),
    b3CosSin(cosine: Float(bitPattern: 0xBE23F0CB), sine: Float(bitPattern: 0x3F7CB2A8)),
    b3CosSin(cosine: Float(bitPattern: 0xBE306E00), sine: Float(bitPattern: 0x3F7C2BF1)),
    b3CosSin(cosine: Float(bitPattern: 0xBE3CE44C), sine: Float(bitPattern: 0x3F7B9B59)),
    b3CosSin(cosine: Float(bitPattern: 0xBE495333), sine: Float(bitPattern: 0x3F7B00E6)),
    b3CosSin(cosine: Float(bitPattern: 0xBE55BA37), sine: Float(bitPattern: 0x3F7A5CA0)),
    b3CosSin(cosine: Float(bitPattern: 0xBE6218DC), sine: Float(bitPattern: 0x3F79AE8B)),
    b3CosSin(cosine: Float(bitPattern: 0xBE6E6EA7), sine: Float(bitPattern: 0x3F78F6AF)),
    b3CosSin(cosine: Float(bitPattern: 0xBE7ABB1B), sine: Float(bitPattern: 0x3F783513)),
    b3CosSin(cosine: Float(bitPattern: 0xBE837EDF), sine: Float(bitPattern: 0x3F7769BF)),
    b3CosSin(cosine: Float(bitPattern: 0xBE899B0A), sine: Float(bitPattern: 0x3F7694BA)),
    b3CosSin(cosine: Float(bitPattern: 0xBE8FB1D1), sine: Float(bitPattern: 0x3F75B60D)),
    b3CosSin(cosine: Float(bitPattern: 0xBE95C2F8), sine: Float(bitPattern: 0x3F74CDC1)),
    b3CosSin(cosine: Float(bitPattern: 0xBE9BCE42), sine: Float(bitPattern: 0x3F73DBDF)),
    b3CosSin(cosine: Float(bitPattern: 0xBEA1D371), sine: Float(bitPattern: 0x3F72E06F)),
    b3CosSin(cosine: Float(bitPattern: 0xBEA7D24A), sine: Float(bitPattern: 0x3F71DB7D)),
    b3CosSin(cosine: Float(bitPattern: 0xBEADCA90), sine: Float(bitPattern: 0x3F70CD12)),
    b3CosSin(cosine: Float(bitPattern: 0xBEB3BC08), sine: Float(bitPattern: 0x3F6FB539)),
    b3CosSin(cosine: Float(bitPattern: 0xBEB9A677), sine: Float(bitPattern: 0x3F6E93FD)),
    b3CosSin(cosine: Float(bitPattern: 0xBEBF899F), sine: Float(bitPattern: 0x3F6D6968)),
    b3CosSin(cosine: Float(bitPattern: 0xBEC56548), sine: Float(bitPattern: 0x3F6C3588)),
    b3CosSin(cosine: Float(bitPattern: 0xBECB3936), sine: Float(bitPattern: 0x3F6AF867)),
    b3CosSin(cosine: Float(bitPattern: 0xBED1052E), sine: Float(bitPattern: 0x3F69B213)),
    b3CosSin(cosine: Float(bitPattern: 0xBED6C8F7), sine: Float(bitPattern: 0x3F686298)),
    b3CosSin(cosine: Float(bitPattern: 0xBEDC8456), sine: Float(bitPattern: 0x3F670A03)),
    b3CosSin(cosine: Float(bitPattern: 0xBEE23713), sine: Float(bitPattern: 0x3F65A862)),
    b3CosSin(cosine: Float(bitPattern: 0xBEE7E0F3), sine: Float(bitPattern: 0x3F643DC2)),
    b3CosSin(cosine: Float(bitPattern: 0xBEED81BF), sine: Float(bitPattern: 0x3F62CA32)),
    b3CosSin(cosine: Float(bitPattern: 0xBEF3193E), sine: Float(bitPattern: 0x3F614DC1)),
    b3CosSin(cosine: Float(bitPattern: 0xBEF8A738), sine: Float(bitPattern: 0x3F5FC87C)),
    b3CosSin(cosine: Float(bitPattern: 0xBEFE2B75), sine: Float(bitPattern: 0x3F5E3A74)),
    b3CosSin(cosine: Float(bitPattern: 0xBF01D2DF), sine: Float(bitPattern: 0x3F5CA3B9)),
    b3CosSin(cosine: Float(bitPattern: 0xBF048AED), sine: Float(bitPattern: 0x3F5B0459)),
    b3CosSin(cosine: Float(bitPattern: 0xBF073DCB), sine: Float(bitPattern: 0x3F595C65)),
    b3CosSin(cosine: Float(bitPattern: 0xBF09EB5D), sine: Float(bitPattern: 0x3F57ABEE)),
    b3CosSin(cosine: Float(bitPattern: 0xBF0C9389), sine: Float(bitPattern: 0x3F55F305)),
    b3CosSin(cosine: Float(bitPattern: 0xBF0F3633), sine: Float(bitPattern: 0x3F5431BB)),
    b3CosSin(cosine: Float(bitPattern: 0xBF11D341), sine: Float(bitPattern: 0x3F526822)),
    b3CosSin(cosine: Float(bitPattern: 0xBF146A99), sine: Float(bitPattern: 0x3F50964B)),
    b3CosSin(cosine: Float(bitPattern: 0xBF16FC22), sine: Float(bitPattern: 0x3F4EBC49)),
    b3CosSin(cosine: Float(bitPattern: 0xBF1987C0), sine: Float(bitPattern: 0x3F4CDA2F)),
    b3CosSin(cosine: Float(bitPattern: 0xBF1C0D5C), sine: Float(bitPattern: 0x3F4AF00E)),
    b3CosSin(cosine: Float(bitPattern: 0xBF1E8CDA), sine: Float(bitPattern: 0x3F48FDFB)),
    b3CosSin(cosine: Float(bitPattern: 0xBF210624), sine: Float(bitPattern: 0x3F47040A)),
    b3CosSin(cosine: Float(bitPattern: 0xBF23791F), sine: Float(bitPattern: 0x3F45024C)),
    b3CosSin(cosine: Float(bitPattern: 0xBF25E5B3), sine: Float(bitPattern: 0x3F42F8D8)),
    b3CosSin(cosine: Float(bitPattern: 0xBF284BC8), sine: Float(bitPattern: 0x3F40E7C1)),
    b3CosSin(cosine: Float(bitPattern: 0xBF2AAB45), sine: Float(bitPattern: 0x3F3ECF1C)),
    b3CosSin(cosine: Float(bitPattern: 0xBF2D0414), sine: Float(bitPattern: 0x3F3CAEFE)),
    b3CosSin(cosine: Float(bitPattern: 0xBF2F561C), sine: Float(bitPattern: 0x3F3A877D)),
    b3CosSin(cosine: Float(bitPattern: 0xBF31A146), sine: Float(bitPattern: 0x3F3858AD)),
    b3CosSin(cosine: Float(bitPattern: 0xBF33E57B), sine: Float(bitPattern: 0x3F3622A5)),
    b3CosSin(cosine: Float(bitPattern: 0xBF3622A5), sine: Float(bitPattern: 0x3F33E57B)),
    b3CosSin(cosine: Float(bitPattern: 0xBF3858AD), sine: Float(bitPattern: 0x3F31A146)),
    b3CosSin(cosine: Float(bitPattern: 0xBF3A877D), sine: Float(bitPattern: 0x3F2F561C)),
    b3CosSin(cosine: Float(bitPattern: 0xBF3CAEFE), sine: Float(bitPattern: 0x3F2D0414)),
    b3CosSin(cosine: Float(bitPattern: 0xBF3ECF1C), sine: Float(bitPattern: 0x3F2AAB45)),
    b3CosSin(cosine: Float(bitPattern: 0xBF40E7C1), sine: Float(bitPattern: 0x3F284BC8)),
    b3CosSin(cosine: Float(bitPattern: 0xBF42F8D8), sine: Float(bitPattern: 0x3F25E5B3)),
    b3CosSin(cosine: Float(bitPattern: 0xBF45024C), sine: Float(bitPattern: 0x3F23791F)),
    b3CosSin(cosine: Float(bitPattern: 0xBF47040A), sine: Float(bitPattern: 0x3F210624)),
    b3CosSin(cosine: Float(bitPattern: 0xBF48FDFB), sine: Float(bitPattern: 0x3F1E8CDA)),
    b3CosSin(cosine: Float(bitPattern: 0xBF4AF00E), sine: Float(bitPattern: 0x3F1C0D5C)),
    b3CosSin(cosine: Float(bitPattern: 0xBF4CDA2F), sine: Float(bitPattern: 0x3F1987C0)),
    b3CosSin(cosine: Float(bitPattern: 0xBF4EBC49), sine: Float(bitPattern: 0x3F16FC22)),
    b3CosSin(cosine: Float(bitPattern: 0xBF50964B), sine: Float(bitPattern: 0x3F146A99)),
    b3CosSin(cosine: Float(bitPattern: 0xBF526822), sine: Float(bitPattern: 0x3F11D341)),
    b3CosSin(cosine: Float(bitPattern: 0xBF5431BB), sine: Float(bitPattern: 0x3F0F3633)),
    b3CosSin(cosine: Float(bitPattern: 0xBF55F305), sine: Float(bitPattern: 0x3F0C9389)),
    b3CosSin(cosine: Float(bitPattern: 0xBF57ABEE), sine: Float(bitPattern: 0x3F09EB5D)),
    b3CosSin(cosine: Float(bitPattern: 0xBF595C65), sine: Float(bitPattern: 0x3F073DCB)),
    b3CosSin(cosine: Float(bitPattern: 0xBF5B0459), sine: Float(bitPattern: 0x3F048AED)),
    b3CosSin(cosine: Float(bitPattern: 0xBF5CA3B9), sine: Float(bitPattern: 0x3F01D2DF)),
    b3CosSin(cosine: Float(bitPattern: 0xBF5E3A74), sine: Float(bitPattern: 0x3EFE2B75)),
    b3CosSin(cosine: Float(bitPattern: 0xBF5FC87C), sine: Float(bitPattern: 0x3EF8A738)),
    b3CosSin(cosine: Float(bitPattern: 0xBF614DC1), sine: Float(bitPattern: 0x3EF3193E)),
    b3CosSin(cosine: Float(bitPattern: 0xBF62CA32), sine: Float(bitPattern: 0x3EED81BF)),
    b3CosSin(cosine: Float(bitPattern: 0xBF643DC2), sine: Float(bitPattern: 0x3EE7E0F3)),
    b3CosSin(cosine: Float(bitPattern: 0xBF65A862), sine: Float(bitPattern: 0x3EE23713)),
    b3CosSin(cosine: Float(bitPattern: 0xBF670A03), sine: Float(bitPattern: 0x3EDC8456)),
    b3CosSin(cosine: Float(bitPattern: 0xBF686298), sine: Float(bitPattern: 0x3ED6C8F7)),
    b3CosSin(cosine: Float(bitPattern: 0xBF69B213), sine: Float(bitPattern: 0x3ED1052E)),
    b3CosSin(cosine: Float(bitPattern: 0xBF6AF867), sine: Float(bitPattern: 0x3ECB3936)),
    b3CosSin(cosine: Float(bitPattern: 0xBF6C3588), sine: Float(bitPattern: 0x3EC56548)),
    b3CosSin(cosine: Float(bitPattern: 0xBF6D6968), sine: Float(bitPattern: 0x3EBF899F)),
    b3CosSin(cosine: Float(bitPattern: 0xBF6E93FD), sine: Float(bitPattern: 0x3EB9A677)),
    b3CosSin(cosine: Float(bitPattern: 0xBF6FB539), sine: Float(bitPattern: 0x3EB3BC08)),
    b3CosSin(cosine: Float(bitPattern: 0xBF70CD12), sine: Float(bitPattern: 0x3EADCA90)),
    b3CosSin(cosine: Float(bitPattern: 0xBF71DB7D), sine: Float(bitPattern: 0x3EA7D24A)),
    b3CosSin(cosine: Float(bitPattern: 0xBF72E06F), sine: Float(bitPattern: 0x3EA1D371)),
    b3CosSin(cosine: Float(bitPattern: 0xBF73DBDF), sine: Float(bitPattern: 0x3E9BCE42)),
    b3CosSin(cosine: Float(bitPattern: 0xBF74CDC1), sine: Float(bitPattern: 0x3E95C2F8)),
    b3CosSin(cosine: Float(bitPattern: 0xBF75B60D), sine: Float(bitPattern: 0x3E8FB1D1)),
    b3CosSin(cosine: Float(bitPattern: 0xBF7694BA), sine: Float(bitPattern: 0x3E899B0A)),
    b3CosSin(cosine: Float(bitPattern: 0xBF7769BF), sine: Float(bitPattern: 0x3E837EDF)),
    b3CosSin(cosine: Float(bitPattern: 0xBF783513), sine: Float(bitPattern: 0x3E7ABB1B)),
    b3CosSin(cosine: Float(bitPattern: 0xBF78F6AF), sine: Float(bitPattern: 0x3E6E6EA7)),
    b3CosSin(cosine: Float(bitPattern: 0xBF79AE8B), sine: Float(bitPattern: 0x3E6218DC)),
    b3CosSin(cosine: Float(bitPattern: 0xBF7A5CA0), sine: Float(bitPattern: 0x3E55BA37)),
    b3CosSin(cosine: Float(bitPattern: 0xBF7B00E6), sine: Float(bitPattern: 0x3E495333)),
    b3CosSin(cosine: Float(bitPattern: 0xBF7B9B59), sine: Float(bitPattern: 0x3E3CE44C)),
    b3CosSin(cosine: Float(bitPattern: 0xBF7C2BF1), sine: Float(bitPattern: 0x3E306E00)),
    b3CosSin(cosine: Float(bitPattern: 0xBF7CB2A8), sine: Float(bitPattern: 0x3E23F0CB)),
    b3CosSin(cosine: Float(bitPattern: 0xBF7D2F7A), sine: Float(bitPattern: 0x3E176D2A)),
    b3CosSin(cosine: Float(bitPattern: 0xBF7DA262), sine: Float(bitPattern: 0x3E0AE39B)),
    b3CosSin(cosine: Float(bitPattern: 0xBF7E0B5B), sine: Float(bitPattern: 0x3DFCA939)),
    b3CosSin(cosine: Float(bitPattern: 0xBF7E6A61), sine: Float(bitPattern: 0x3DE38155)),
    b3CosSin(cosine: Float(bitPattern: 0xBF7EBF71), sine: Float(bitPattern: 0x3DCA5089)),
    b3CosSin(cosine: Float(bitPattern: 0xBF7F0A86), sine: Float(bitPattern: 0x3DB117D0)),
    b3CosSin(cosine: Float(bitPattern: 0xBF7F4B9F), sine: Float(bitPattern: 0x3D97D828)),
    b3CosSin(cosine: Float(bitPattern: 0xBF7F82B8), sine: Float(bitPattern: 0x3D7D251B)),
    b3CosSin(cosine: Float(bitPattern: 0xBF7FAFD0), sine: Float(bitPattern: 0x3D4A8FFC)),
    b3CosSin(cosine: Float(bitPattern: 0xBF7FD2E4), sine: Float(bitPattern: 0x3D17F2EE)),
    b3CosSin(cosine: Float(bitPattern: 0xBF7FEBF3), sine: Float(bitPattern: 0x3CCA9FDB)),
    b3CosSin(cosine: Float(bitPattern: 0xBF7FFAFD), sine: Float(bitPattern: 0x3C4AA3D2)),
    b3CosSin(cosine: Float(bitPattern: 0xBF800000), sine: Float(bitPattern: 0x00000000)),
]

func b3GetQuantizedCosSin(_ code: Int32) -> b3CosSin {
    B3_ASSERT(-254 <= code && code <= 254)
    let index = b3MinInt(code < 0 ? -code : code, 254)
    var cs = s_quantizedCosSin[Int(index)]
    if code < 0 {
        cs.sine = -cs.sine
    }

    return cs
}

/// Quantizes an angle between neighboring triangle normals to 8 bits: 127
/// steps over pi, clamped to [-127, 127].
func b3QuantizeEdgeAngle(_ radians: Float) -> Int8 {
    let scaled = radians * (B3_EDGE_ANGLE_STEPS / B3_PI)
    let quantized = scaled >= 0.0 ? b3TruncateToInt32(scaled + 0.5) : 0 &- b3TruncateToInt32(0.5 - scaled)
    return Int8(truncatingIfNeeded: b3ClampInt(quantized, -127, 127))
}

// MARK: Vertex rings

// Ring of mesh-space edge directions in 16-bit octahedral encoding: a
// `b3VertexRing` (the `uint16_t` cliff count, the number of boundary edges
// with 90 degree cliffs) followed by `b3VertexRingEntry`s (an octahedral
// encoded edge direction, `uint16_t`).
let b3VertexRingSize = 2
let b3VertexRingEntrySize = 2

@inline(__always)
private func b3FoldOctahedral(_ x: Float, _ y: Float) -> b3Vec3 {
    b3Vec3(
        x: (1.0 - b3AbsFloat(y)) * (x >= 0.0 ? 1.0 : -1.0),
        y: (1.0 - b3AbsFloat(x)) * (y >= 0.0 ? 1.0 : -1.0),
        z: 0.0
    )
}

func b3DecodeRingDirection(_ code: UInt16) -> b3Vec3 {
    var x = Float(code & 0xFF) * (2.0 / 255.0) - 1.0
    var y = Float(code >> 8) * (2.0 / 255.0) - 1.0
    let z = 1.0 - b3AbsFloat(x) - b3AbsFloat(y)
    if z < 0.0 {
        let folded = b3FoldOctahedral(x, y)
        x = folded.x
        y = folded.y
    }

    return b3Normalize(b3Vec3(x: x, y: y, z: z))
}

private struct b3RingEncoder {
    var x: UnsafeMutablePointer<Float>?
    var y: UnsafeMutablePointer<Float>?
    var z: UnsafeMutablePointer<Float>?
    var entries: UnsafeMutablePointer<UInt16>?
    var count: Int32
    var capacity: Int32
}

@inline(__always)
private func b3PushRingEntry(_ encoder: inout b3RingEncoder, _ direction: b3Vec3) {
    let index = Int(encoder.count)
    B3_ASSERT(index < Int(encoder.capacity))
    encoder.x![index] = direction.x
    encoder.y![index] = direction.y
    encoder.z![index] = direction.z
    encoder.count = Int32(index + 1)
}

private func b3EncodeRingEntries(_ encoder: inout b3RingEncoder) {
    let count = Int(encoder.count)
    if encoder.capacity == 0 {
        return
    }
    let xs = encoder.x!
    let ys = encoder.y!
    let zs = encoder.z!

    let paddedCount = (count + 3) & ~3
    B3_ASSERT(paddedCount <= Int(encoder.capacity))
    for i in count ..< paddedCount {
        xs[i] = 0.0
        ys[i] = 0.0
        zs[i] = 1.0
    }

    var i = 0
    while i < count {
        let x = b3LoadW4(xs + i)
        let y = b3LoadW4(ys + i)
        let z = b3LoadW4(zs + i)
        let zero = b3ZeroW4()
        let one = b3SplatW4(1.0)
        let minusOne = b3SplatW4(-1.0)
        let sum = b3AddW4(b3AddW4(b3AbsW4(x), b3AbsW4(y)), b3AbsW4(z))
        var ox = b3DivW4(x, sum)
        var oy = b3DivW4(y, sum)
        let fx = b3MulW4(b3SubW4(one, b3AbsW4(oy)), b3BlendW4(one, minusOne, b3LessThanW4(ox, zero)))
        let fy = b3MulW4(b3SubW4(one, b3AbsW4(ox)), b3BlendW4(one, minusOne, b3LessThanW4(oy, zero)))
        let below = b3LessThanW4(z, zero)
        ox = b3BlendW4(ox, fx, below)
        oy = b3BlendW4(oy, fy, below)
        let scale = b3SplatW4(127.5)
        let half = b3SplatW4(0.5)
        b3StoreW4(xs + i, b3AddW4(b3MulW4(scale, b3AddW4(ox, one)), half))
        b3StoreW4(ys + i, b3AddW4(b3MulW4(scale, b3AddW4(oy, one)), half))
        i += 4
    }

    for i in 0 ..< count {
        let u = b3ClampInt(b3TruncateToInt32(xs[i]), 0, 255)
        let v = b3ClampInt(b3TruncateToInt32(ys[i]), 0, 255)
        encoder.entries![i] = UInt16(truncatingIfNeeded: u | (v << 8))
    }
}

private func b3IdentifyEdges(_ mesh: UnsafeMutablePointer<b3MeshData>, _ normals: UnsafeMutablePointer<b3Vec3>) {
    let triangles = b3GetMeshTrianglesWrite(mesh)!
    let vertices = b3GetMeshVertices(mesh)!
    let flags = b3GetMeshFlagsWrite(mesh)!
    let edgeAngles = b3GetMeshEdgeAnglesWrite(mesh)!

    let triangleCount = Int(mesh.pointee.triangleCount)
    let edgeCount = 3 * triangleCount

    for i in 0 ..< edgeCount {
        edgeAngles[i] = B3_BOUNDARY_EDGE_ANGLE
    }

    let edges = B3_ALLOC(b3MeshEdge.self, Int32(edgeCount))!

    for i in 0 ..< triangleCount {
        let triangle = triangles[i]
        let i1 = triangle.index1
        let i2 = triangle.index2
        let i3 = triangle.index3

        edges[3 * i + 0] = b3MeshEdge(
            vertex1: b3MinInt(i1, i2), vertex2: b3MaxInt(i1, i2), triangle1: Int32(i), triangle2: B3_NULL_INDEX,
            triangleCount: 1, triangleEdgeIndex1: 0, triangleEdgeIndex2: 0xFF
        )

        edges[3 * i + 1] = b3MeshEdge(
            vertex1: b3MinInt(i2, i3), vertex2: b3MaxInt(i2, i3), triangle1: Int32(i), triangle2: B3_NULL_INDEX,
            triangleCount: 1, triangleEdgeIndex1: 1, triangleEdgeIndex2: 0xFF
        )

        edges[3 * i + 2] = b3MeshEdge(
            vertex1: b3MinInt(i3, i1), vertex2: b3MaxInt(i3, i1), triangle1: Int32(i), triangle2: B3_NULL_INDEX,
            triangleCount: 1, triangleEdgeIndex1: 2, triangleEdgeIndex2: 0xFF
        )

        let v1 = vertices[Int(i1)]
        let v2 = vertices[Int(i2)]
        let v3 = vertices[Int(i3)]

        let e1 = b3Sub(v2, v1)
        let e2 = b3Sub(v3, v1)
        let n = b3Cross(e1, e2)

        normals[i] = b3Normalize(n)
    }

    // Counting sort for edges. Faster than a hashtable.
    let vertexCount = Int(mesh.pointee.vertexCount)
    let edgeStarts = B3_ALLOC(Int32.self, Int32(vertexCount + 1))!
    let sortedEdges = B3_ALLOC(Int32.self, Int32(edgeCount))!
    let stamps = B3_ALLOC(Int32.self, Int32(vertexCount))!
    let firstEdges = B3_ALLOC(Int32.self, Int32(vertexCount))!

    for i in 0 ... vertexCount {
        edgeStarts[i] = 0
    }

    for i in 0 ..< vertexCount {
        stamps[i] = B3_NULL_INDEX
    }

    for i in 0 ..< edgeCount {
        B3_ASSERT(0 <= edges[i].vertex1 && Int(edges[i].vertex2) < vertexCount)
        edgeStarts[Int(edges[i].vertex1) + 1] += 1
    }

    for i in 0 ..< vertexCount {
        edgeStarts[i + 1] += edgeStarts[i]
    }

    for i in 0 ..< edgeCount {
        let vertex1 = Int(edges[i].vertex1)
        sortedEdges[Int(edgeStarts[vertex1])] = Int32(i)
        edgeStarts[vertex1] += 1
    }

    // Find unique edges and assign adjacency
    var begin = 0
    for vertex1 in 0 ..< vertexCount {
        let end = Int(edgeStarts[vertex1])
        for j in begin ..< end {
            let i = Int(sortedEdges[j])
            let edge = edges + i
            let vertex2 = Int(edge.pointee.vertex2)

            // Establish twin.
            if stamps[vertex2] != Int32(vertex1) {
                stamps[vertex2] = Int32(vertex1)
                firstEdges[vertex2] = Int32(i)
                continue
            }

            let otherIndex = Int(firstEdges[vertex2])
            B3_ASSERT(otherIndex < i)

            let base = edges + otherIndex
            if base.pointee.triangleCount == 1 {
                base.pointee.triangle2 = edge.pointee.triangle1
                base.pointee.triangleEdgeIndex2 = edge.pointee.triangleEdgeIndex1
            }

            base.pointee.triangleCount &+= 1
        }

        begin = end
    }

    B3_FREE(firstEdges, Int32.self, Int32(vertexCount))
    B3_FREE(stamps, Int32.self, Int32(vertexCount))
    B3_FREE(sortedEdges, Int32.self, Int32(edgeCount))
    B3_FREE(edgeStarts, Int32.self, Int32(vertexCount + 1))

    let angleCapacity = (edgeCount / 2 + 3) & ~3
    let angleYs = B3_ALLOC(Float.self, Int32(angleCapacity))!
    let angleXs = B3_ALLOC(Float.self, Int32(angleCapacity))!
    let angleLengthSqs = B3_ALLOC(Float.self, Int32(angleCapacity))!
    let angleSlots = B3_ALLOC(Int32.self, Int32(2 * angleCapacity))!
    var angleCount = 0

    for i in 0 ..< edgeCount {
        let edge = edges[i]
        if edge.triangleCount != 2 {
            continue
        }

        B3_ASSERT(edge.triangleEdgeIndex1 < 3)
        B3_ASSERT(edge.triangleEdgeIndex2 < 3)

        let triangle1 = triangles[Int(edge.triangle1)]
        let triangle2 = triangles[Int(edge.triangle2)]
        let flag1 = flags + Int(edge.triangle1)
        let flag2 = flags + Int(edge.triangle2)

        let j1 = triangle2.index1
        let j2 = triangle2.index2
        let j3 = triangle2.index3

        var opposite = B3_NULL_INDEX

        switch edge.triangleEdgeIndex2 {
        case 0:
            opposite = j3

        case 1:
            opposite = j1

        case 2:
            opposite = j2

        default:
            B3_ASSERT(false)
        }

        let i1 = triangle1.index1
        let i2 = triangle1.index2
        let i3 = triangle1.index3

        let v1 = vertices[Int(i1)]
        let v2 = vertices[Int(i2)]
        let v3 = vertices[Int(i3)]
        let p = vertices[Int(opposite)]
        let n1 = normals[Int(edge.triangle1)]
        let n2 = normals[Int(edge.triangle2)]

        // Quantize the angles between neighboring normals.
        let k1 = Int(edge.triangleEdgeIndex1)
        let k2 = Int(edge.triangleEdgeIndex2)
        if b3Element(k1, i1, i2, i3) == b3Element((k2 + 1) % 3, j1, j2, j3) {
            let a = vertices[Int(b3Element(k1, i1, i2, i3))]
            let b = vertices[Int(b3Element((k1 + 1) % 3, i1, i2, i3))]
            let edgeVector = b3Sub(b, a)
            let outward = b3Cross(edgeVector, n1)
            B3_ASSERT(angleCount < angleCapacity)
            angleYs[angleCount] = b3Dot(n2, outward)
            angleXs[angleCount] = b3Dot(n2, n1)
            angleLengthSqs[angleCount] = b3Dot(edgeVector, edgeVector)
            angleSlots[2 * angleCount + 0] = 3 * edge.triangle1 + Int32(k1)
            angleSlots[2 * angleCount + 1] = 3 * edge.triangle2 + Int32(k2)
            angleCount += 1
        }

        let cos5Deg: Float = 0.9962
        let signedVolume = b3SignedVolume(v1, v2, v3, p)
        let cosAngle = b3Dot(n1, n2)
        if signedVolume > 0.0 || cosAngle > cos5Deg {
            let e1 = b3_concaveEdge1.rawValue, e2 = b3_concaveEdge2.rawValue, e3 = b3_concaveEdge3.rawValue
            flag1.pointee |= UInt8(truncatingIfNeeded: b3Element(Int(edge.triangleEdgeIndex1), e1, e2, e3))
            flag2.pointee |= UInt8(truncatingIfNeeded: b3Element(Int(edge.triangleEdgeIndex2), e1, e2, e3))
        }

        if signedVolume < 0.0 || cosAngle > cos5Deg {
            let e1 = b3_inverseConcaveEdge1.rawValue, e2 = b3_inverseConcaveEdge2.rawValue, e3 = b3_inverseConcaveEdge3.rawValue
            flag1.pointee |= UInt8(truncatingIfNeeded: b3Element(Int(edge.triangleEdgeIndex1), e1, e2, e3))
            flag2.pointee |= UInt8(truncatingIfNeeded: b3Element(Int(edge.triangleEdgeIndex2), e1, e2, e3))
        }
    }

    let paddedAngleCount = (angleCount + 3) & ~3
    B3_ASSERT(paddedAngleCount <= angleCapacity)
    for i in angleCount ..< paddedAngleCount {
        angleYs[i] = 0.0
        angleXs[i] = 0.0
        angleLengthSqs[i] = 0.0
    }

    var i = 0
    while i < angleCount {
        let x = b3MulW4(b3LoadW4(angleXs + i), b3SqrtW4(b3LoadW4(angleLengthSqs + i)))
        let angle = b3Atan2W4(b3LoadW4(angleYs + i), x)
        b3StoreW4(angleYs + i, angle)
        i += 4
    }

    for i in 0 ..< angleCount {
        let quantized = b3QuantizeEdgeAngle(angleYs[i])
        edgeAngles[Int(angleSlots[2 * i + 0])] = quantized
        edgeAngles[Int(angleSlots[2 * i + 1])] = quantized
    }

    B3_FREE(angleSlots, Int32.self, Int32(2 * angleCapacity))
    B3_FREE(angleLengthSqs, Float.self, Int32(angleCapacity))
    B3_FREE(angleXs, Float.self, Int32(angleCapacity))
    B3_FREE(angleYs, Float.self, Int32(angleCapacity))

    let vertexFlags = b3GetMeshVertexFlagsWrite(mesh)!

    let flatVertex = UInt8(truncatingIfNeeded: b3_flatVertex.rawValue)
    let concaveVertex = UInt8(truncatingIfNeeded: b3_concaveVertex.rawValue)
    for i in 0 ..< Int(mesh.pointee.vertexCount) {
        vertexFlags[i] = flatVertex
    }

    // Vertex flags for ghost collision handling.
    for i in 0 ..< triangleCount {
        let t = triangles[i]
        for k in 0 ..< 3 {
            let angle = edgeAngles[3 * i + k]
            let a = Int(b3Element(k, t.index1, t.index2, t.index3))
            let b = Int(b3Element(k < 2 ? k + 1 : 0, t.index1, t.index2, t.index3))

            // Edge not flat?
            if angle != 0 {
                vertexFlags[a] = vertexFlags[a] & ~flatVertex
                vertexFlags[b] = vertexFlags[b] & ~flatVertex
            }

            // Edge concave?
            if angle < 0 && angle != B3_BOUNDARY_EDGE_ANGLE {
                vertexFlags[a] |= concaveVertex
                vertexFlags[b] |= concaveVertex
            }
        }
    }

    B3_FREE(edges, b3MeshEdge.self, Int32(edgeCount))
}

/// Push the ring entry directions of a vertex to the encoder. Returns the cliff count.
private func b3BuildVertexRing(
    _ mesh: UnsafePointer<b3MeshData>, _ normals: UnsafePointer<b3Vec3>, _ fan: UnsafePointer<Int32>, _ fanCount: Int32,
    _ vertex: Int32, _ stamps: UnsafeMutablePointer<Int32>, _ encoder: inout b3RingEncoder
) -> Int32 {
    let triangles = b3GetMeshTriangles(mesh)!
    let vertices = b3GetMeshVertices(mesh)!
    let edgeAngles = b3GetMeshEdgeAngles(mesh)!

    for i in 0 ..< Int(fanCount) {
        let triangle = triangles[Int(fan[i])]
        let k = triangle.index1 == vertex ? 0 : (triangle.index2 == vertex ? 1 : 2)

        // The other vertex indices on this triangle that are not the input vertex index.
        let other1 = b3Element(k < 2 ? k + 1 : 0, triangle.index1, triangle.index2, triangle.index3)
        let other2 = b3Element(k > 0 ? k - 1 : 2, triangle.index1, triangle.index2, triangle.index3)

        for j in 0 ..< 2 {
            let other = j == 0 ? other1 : other2
            if stamps[Int(other)] == vertex {
                continue
            }

            stamps[Int(other)] = vertex

            // This encodes every edge. The intersection of all planes perpendicular to the edge axis builds
            // the Voronoi region. That process can identify edges that don't contribute to the Voronoi region.
            // That culling could save storage but is skipped for simplicity.
            b3PushRingEntry(&encoder, b3Sub(vertices[Int(other)], vertices[Int(vertex)]))
        }
    }

    var cliffCount: Int32 = 0
    for i in 0 ..< Int(fanCount) {
        let triangleIndex = Int(fan[i])
        let triangle = triangles[triangleIndex]
        let k = triangle.index1 == vertex ? 0 : (triangle.index2 == vertex ? 1 : 2)

        for j in 0 ..< 2 {
            let edgeIndex = j == 0 ? k : (k > 0 ? k - 1 : 2)
            if edgeAngles[3 * triangleIndex + edgeIndex] != B3_BOUNDARY_EDGE_ANGLE {
                continue
            }

            // The cliff is a 90 degree drop.
            b3PushRingEntry(&encoder, b3Neg(normals[triangleIndex]))
            cliffCount += 1
        }
    }

    return cliffCount
}

/// Build a neighbor angle ring for each vertex. Used to mitigate ghost collisions with minimal tolerances
/// and fudge factors.
private func b3AppendVertexRings(_ mesh: UnsafeMutablePointer<b3MeshData>, _ normals: UnsafePointer<b3Vec3>) -> UnsafeMutablePointer<b3MeshData> {
    let triangles = b3GetMeshTriangles(mesh)!
    let vertexFlags = b3GetMeshVertexFlags(mesh)!

    let vertexCount = Int(mesh.pointee.vertexCount)
    let triangleCount = Int(mesh.pointee.triangleCount)

    // Triangle fan counts per vertex via counting sort and prefix sum.
    let fanStarts = B3_ALLOC(Int32.self, Int32(vertexCount + 1))!

    // Sub-arrays of triangle fans for each vertex.
    let fans = B3_ALLOC(Int32.self, Int32(3 * triangleCount))!

    // Cursors for walking fan sub-arrays.
    let cursors = B3_ALLOC(Int32.self, Int32(vertexCount))!

    // Edge stamps to avoid visiting the same edge twice when
    // iterating triangles.
    let stamps = B3_ALLOC(Int32.self, Int32(vertexCount))!

    // Byte offsets for each sub-array of ring entries per vertex.
    let ringStarts = B3_ALLOC(Int32.self, Int32(vertexCount + 1))!

    // Counting sort
    fanStarts.initialize(repeating: 0, count: vertexCount + 1)
    for i in 0 ..< triangleCount {
        fanStarts[Int(triangles[i].index1) + 1] += 1
        fanStarts[Int(triangles[i].index2) + 1] += 1
        fanStarts[Int(triangles[i].index3) + 1] += 1
    }

    for i in 0 ..< vertexCount {
        fanStarts[i + 1] += fanStarts[i]
    }

    cursors.update(from: fanStarts, count: vertexCount)
    for i in 0 ..< triangleCount {
        let t = triangles[i]
        fans[Int(cursors[Int(t.index1)])] = Int32(i)
        cursors[Int(t.index1)] += 1
        fans[Int(cursors[Int(t.index2)])] = Int32(i)
        cursors[Int(t.index2)] += 1
        fans[Int(cursors[Int(t.index3)])] = Int32(i)
        cursors[Int(t.index3)] += 1
    }

    for i in 0 ..< vertexCount {
        stamps[i] = B3_NULL_INDEX
    }

    // Hey dude, I got an offset to the array of offsets.
    let startsOffset = Int(mesh.pointee.byteCount)

    // After the array of offsets, the ring sub-arrays begin.
    let ringOffset = startsOffset + b3AlignUp8((vertexCount + 1) * MemoryLayout<Int32>.size)

    // Upper bound on entries: two edges per fan triangle and two cliffs per boundary edge.
    let edgeAngles = b3GetMeshEdgeAngles(mesh)!
    let flatVertex = UInt8(truncatingIfNeeded: b3_flatVertex.rawValue)
    var entryBound: Int32 = 0
    for i in 0 ..< vertexCount {
        if (vertexFlags[i] & flatVertex) == 0 {
            entryBound += 2 * (fanStarts[i + 1] - fanStarts[i])
        }
    }

    for i in 0 ..< 3 * triangleCount {
        if edgeAngles[i] == B3_BOUNDARY_EDGE_ANGLE {
            entryBound += 2
        }
    }

    var encoder = b3RingEncoder(x: nil, y: nil, z: nil, entries: nil, count: 0, capacity: 0)
    encoder.capacity = (entryBound + 3) & ~3
    encoder.x = B3_ALLOC(Float.self, encoder.capacity)
    encoder.y = B3_ALLOC(Float.self, encoder.capacity)
    encoder.z = B3_ALLOC(Float.self, encoder.capacity)
    encoder.entries = B3_ALLOC(UInt16.self, encoder.capacity)

    let entryStarts = B3_ALLOC(Int32.self, Int32(vertexCount + 1))!
    let cliffCounts = B3_ALLOC(Int32.self, Int32(vertexCount))!

    // The vertex ring offset for the current vertex.
    var offset = ringOffset

    for i in 0 ..< vertexCount {
        ringStarts[i] = Int32(truncatingIfNeeded: offset)
        entryStarts[i] = encoder.count
        cliffCounts[i] = 0
        if (vertexFlags[i] & flatVertex) != 0 {
            // Flat vertices don't store ring data.
            continue
        }

        let fan = fans + Int(fanStarts[i])
        let fanCount = fanStarts[i + 1] - fanStarts[i]
        cliffCounts[i] = b3BuildVertexRing(mesh, normals, fan, fanCount, Int32(i), stamps, &encoder)
        let entryCount = Int(encoder.count - entryStarts[i])
        offset += b3VertexRingSize + entryCount * b3VertexRingEntrySize
    }

    ringStarts[vertexCount] = Int32(truncatingIfNeeded: offset)
    entryStarts[vertexCount] = encoder.count

    b3EncodeRingEntries(&encoder)

    // We now have the required space, grow the blob.
    let byteCount = ringOffset + b3AlignUp8(offset - ringOffset)
    let raw = b3Alloc(byteCount)!
    raw.initializeMemory(as: UInt8.self, repeating: 0, count: byteCount)
    raw.copyMemory(from: UnsafeRawPointer(mesh), byteCount: Int(mesh.pointee.byteCount))
    b3Free(UnsafeMutableRawPointer(mesh), Int(mesh.pointee.byteCount))
    let result = raw.bindMemory(to: b3MeshData.self, capacity: 1)

    result.pointee.byteCount = Int32(truncatingIfNeeded: byteCount)
    result.pointee.vertexRingOffset = Int32(truncatingIfNeeded: startsOffset)
    b3BindMeshArrays(result)

    // Copy the ring sub-array offsets per vertex. The vertexCount + 1 entry is the end offset.
    for i in 0 ... vertexCount {
        raw.storeBytes(of: ringStarts[i], toByteOffset: startsOffset + i * MemoryLayout<Int32>.size, as: Int32.self)
    }

    for i in 0 ..< vertexCount {
        if ringStarts[i + 1] == ringStarts[i] {
            continue
        }

        let ringByteOffset = Int(ringStarts[i])
        B3_ASSERT(cliffCounts[i] <= Int32(UInt16.max))
        raw.storeBytes(of: UInt16(truncatingIfNeeded: cliffCounts[i]), toByteOffset: ringByteOffset, as: UInt16.self)

        let entryCount = Int(entryStarts[i + 1] - entryStarts[i])
        let entries = encoder.entries! + Int(entryStarts[i])
        for e in 0 ..< entryCount {
            raw.storeBytes(
                of: entries[e], toByteOffset: ringByteOffset + b3VertexRingSize + e * b3VertexRingEntrySize, as: UInt16.self
            )
        }
    }

    B3_FREE(cliffCounts, Int32.self, Int32(vertexCount))
    B3_FREE(entryStarts, Int32.self, Int32(vertexCount + 1))
    B3_FREE(encoder.entries, UInt16.self, encoder.capacity)
    B3_FREE(encoder.z, Float.self, encoder.capacity)
    B3_FREE(encoder.y, Float.self, encoder.capacity)
    B3_FREE(encoder.x, Float.self, encoder.capacity)
    B3_FREE(ringStarts, Int32.self, Int32(vertexCount + 1))
    B3_FREE(stamps, Int32.self, Int32(vertexCount))
    B3_FREE(cursors, Int32.self, Int32(vertexCount))
    B3_FREE(fans, Int32.self, Int32(3 * triangleCount))
    B3_FREE(fanStarts, Int32.self, Int32(vertexCount + 1))

    return result
}

// MARK: Generators

/// Create a grid mesh along the x and z axes.
/// - Parameters:
///   - xCount: the number of rows in the x direction
///   - zCount: the number of rows in the z direction
///   - cellWidth: the width of each cell
///   - materialCount: the number of materials to generate
///   - identifyEdges: compute adjacency information
public func b3CreateGridMesh(_ xCount: Int32, _ zCount: Int32, _ cellWidth: Float, _ materialCount: Int32, _ identifyEdges: Bool) -> UnsafeMutablePointer<b3MeshData>? {
    B3_ASSERT(0 <= materialCount && materialCount <= Int32(UInt8.max))

    // Create vertices
    let vertexCount = (xCount + 1) * (zCount + 1)

    var vertices = b3Array<b3Vec3>()
    b3Array_Resize(&vertices, vertexCount)
    var index: Int32 = 0

    let xWidth = cellWidth * Float(xCount)
    let zWidth = cellWidth * Float(zCount)

    var x: Float = -0.5 * xWidth
    for _ in 0 ... xCount {
        var z: Float = -0.5 * zWidth
        for _ in 0 ... zCount {
            vertices[index] = b3Vec3(x: x, y: 0.0, z: z)
            z += cellWidth
            index += 1
        }
        x += cellWidth
    }
    B3_ASSERT(index == vertexCount)

    // Triangles
    let triangleCount = 2 * xCount * zCount

    var indices = b3Array<Int32>()
    b3Array_Resize(&indices, 3 * triangleCount)

    var materialIndices = b3Array<UInt8>()
    b3Array_Resize(&materialIndices, triangleCount)

    var materialIndex: Int32 = 0
    index = 0
    for ix in 0 ..< xCount {
        for iz in 0 ..< zCount {
            let index1 = iz + (zCount + 1) * ix
            let index2 = index1 + 1
            let index3 = index2 + (zCount + 1)
            let index4 = index3 - 1

            B3_ASSERT(index1 < vertexCount)
            B3_ASSERT(index2 < vertexCount)
            B3_ASSERT(index3 < vertexCount)
            B3_ASSERT(index4 < vertexCount)

            indices[index + 0] = index1
            indices[index + 1] = index2
            indices[index + 2] = index3

            indices[index + 3] = index3
            indices[index + 4] = index4
            indices[index + 5] = index1

            if materialCount > 0 {
                materialIndices[2 * materialIndex + 0] = UInt8(truncatingIfNeeded: materialIndex % materialCount)
                materialIndices[2 * materialIndex + 1] = UInt8(truncatingIfNeeded: materialIndex % materialCount)
            }

            materialIndex += 1
            index += 6
        }
    }
    B3_ASSERT(index == 3 * triangleCount)

    var def = b3MeshDef()
    def.vertexCount = vertices.count
    def.vertices = UnsafePointer(vertices.data)
    def.triangleCount = indices.count / 3
    def.indices = UnsafePointer(indices.data)
    def.materialIndices = materialCount > 0 ? UnsafePointer(materialIndices.data) : nil
    def.useMedianSplit = true
    def.identifyEdges = identifyEdges

    let meshData = b3CreateMesh(def, nil, 0)

    b3Array_Destroy(&indices)
    b3Array_Destroy(&vertices)
    b3Array_Destroy(&materialIndices)

    return meshData
}

/// Create a wave mesh along the x and z axes.
public func b3CreateWaveMesh(_ xCount: Int32, _ zCount: Int32, _ cellWidth: Float, _ amplitude: Float, _ rowFrequency: Float, _ columnFrequency: Float) -> UnsafeMutablePointer<b3MeshData>? {
    // Create vertices
    let vertexCount = (xCount + 1) * (zCount + 1)

    var vertices = b3Array<b3Vec3>()
    b3Array_Resize(&vertices, vertexCount)
    var index: Int32 = 0

    let xWidth = cellWidth * Float(xCount)
    let zWidth = cellWidth * Float(zCount)

    let omegaZ = 2.0 * B3_PI * rowFrequency * cellWidth
    let omegaX = 2.0 * B3_PI * columnFrequency * cellWidth

    var x: Float = -0.5 * xWidth
    var cs = b3CosSin()
    for ix in 0 ... xCount {
        cs = b3ComputeCosSin(omegaX * Float(ix))
        let rowHeight = cs.sine

        var z: Float = -0.5 * zWidth
        for iz in 0 ... zCount {
            cs = b3ComputeCosSin(omegaZ * Float(iz))
            let columnHeight = cs.sine

            let y = amplitude * rowHeight * columnHeight
            vertices[index] = b3Vec3(x: x, y: y, z: z)
            z += cellWidth
            index += 1
        }
        x += cellWidth
    }
    B3_ASSERT(index == vertexCount)

    // Triangles
    let triangleCount = 2 * xCount * zCount

    var indices = b3Array<Int32>()
    b3Array_Resize(&indices, 3 * triangleCount)

    index = 0
    for ix in 0 ..< xCount {
        for iz in 0 ..< zCount {
            let index1 = iz + (zCount + 1) * ix
            let index2 = index1 + 1
            let index3 = index2 + (zCount + 1)
            let index4 = index3 - 1

            B3_ASSERT(index1 < vertexCount)
            B3_ASSERT(index2 < vertexCount)
            B3_ASSERT(index3 < vertexCount)
            B3_ASSERT(index4 < vertexCount)

            indices[index + 0] = index1
            indices[index + 1] = index2
            indices[index + 2] = index3

            indices[index + 3] = index3
            indices[index + 4] = index4
            indices[index + 5] = index1

            index += 6
        }
    }
    B3_ASSERT(index == 3 * triangleCount)

    var def = b3MeshDef()
    def.vertexCount = vertices.count
    def.vertices = UnsafePointer(vertices.data)
    def.triangleCount = indices.count / 3
    def.indices = UnsafePointer(indices.data)
    def.useMedianSplit = true
    def.identifyEdges = true

    let meshData = b3CreateMesh(def, nil, 0)

    b3Array_Destroy(&indices)
    b3Array_Destroy(&vertices)

    return meshData
}

/// Create a torus mesh.
public func b3CreateTorusMesh(_ radialResolution: Int32, _ tubularResolution: Int32, _ radius: Float, _ thickness: Float) -> UnsafeMutablePointer<b3MeshData>? {
    // Create vertices
    var vertices = b3Array<b3Vec3>()

    for radialIndex in 0 ..< radialResolution {
        for tubularIndex in 0 ..< tubularResolution {
            let u = Float(tubularIndex) / Float(tubularResolution) * B3_TWO_PI
            let v = Float(radialIndex) / Float(radialResolution) * B3_TWO_PI

            let x = (radius + thickness * b3Cos(v)) * b3Cos(u)
            let y = (radius + thickness * b3Cos(v)) * b3Sin(u)
            let z = thickness * b3Sin(v)

            let vertex = b3Vec3(x: x, y: y, z: z)
            b3Array_Push(&vertices, vertex)
        }
    }

    // Triangles
    var indices = b3Array<Int32>()
    for radialIndex1 in 0 ..< radialResolution {
        let radialIndex2 = (radialIndex1 + 1) % radialResolution
        for tubularIndex1 in 0 ..< tubularResolution {
            let tubularIndex2 = (tubularIndex1 + 1) % tubularResolution
            let index1 = radialIndex1 * tubularResolution + tubularIndex1
            let index2 = radialIndex1 * tubularResolution + tubularIndex2
            let index3 = radialIndex2 * tubularResolution + tubularIndex2
            let index4 = radialIndex2 * tubularResolution + tubularIndex1

            b3Array_Push(&indices, index1)
            b3Array_Push(&indices, index2)
            b3Array_Push(&indices, index3)

            b3Array_Push(&indices, index3)
            b3Array_Push(&indices, index4)
            b3Array_Push(&indices, index1)
        }
    }

    var def = b3MeshDef()
    def.vertexCount = vertices.count
    def.vertices = UnsafePointer(vertices.data)
    def.triangleCount = indices.count / 3
    def.indices = UnsafePointer(indices.data)
    def.useMedianSplit = false
    def.identifyEdges = true

    let meshData = b3CreateMesh(def, nil, 0)

    b3Array_Destroy(&vertices)
    b3Array_Destroy(&indices)
    return meshData
}

/// A mesh of 8 vertices and 12 triangles, offset by `center`.
private func b3CreateEightVertexMesh(
    _ vertices: [b3Vec3], _ center: b3Vec3, _ indices: [Int32], _ useMedianSplit: Bool, _ identifyEdges: Bool
) -> UnsafeMutablePointer<b3MeshData>? {
    var vertices = vertices
    for i in 0 ..< 8 {
        vertices[i] = b3Add(vertices[i], center)
    }

    return vertices.withUnsafeBufferPointer { v in
        indices.withUnsafeBufferPointer { i in
            var def = b3MeshDef()
            def.vertexCount = 8
            def.vertices = v.baseAddress
            def.triangleCount = 12
            def.indices = i.baseAddress
            def.useMedianSplit = useMedianSplit
            def.identifyEdges = identifyEdges

            return b3CreateMesh(def, nil, 0)
        }
    }
}

/// Create a box mesh.
public func b3CreateBoxMesh(_ center: b3Vec3, _ extent: b3Vec3, _ identifyEdges: Bool) -> UnsafeMutablePointer<b3MeshData>? {
    let x = extent.x
    let y = extent.y
    let z = extent.z
    let vertices: [b3Vec3] = [
        b3Vec3(x: x, y: y, z: z), b3Vec3(x: -x, y: y, z: z), b3Vec3(x: -x, y: -y, z: z), b3Vec3(x: x, y: -y, z: z),
        b3Vec3(x: x, y: y, z: -z), b3Vec3(x: -x, y: y, z: -z), b3Vec3(x: -x, y: -y, z: -z), b3Vec3(x: x, y: -y, z: -z),
    ]

    let indices: [Int32] = [
        0, 1, 3, 1, 2, 3, // front
        0, 4, 1, 1, 4, 5, // top
        0, 3, 7, 4, 0, 7, // right
        4, 7, 5, 6, 5, 7, // back
        1, 5, 2, 6, 2, 5, // left
        3, 2, 7, 6, 7, 2, // bottom
    ]

    return b3CreateEightVertexMesh(vertices, center, indices, false, identifyEdges)
}

/// Create a hollow box mesh.
public func b3CreateHollowBoxMesh(_ center: b3Vec3, _ extent: b3Vec3) -> UnsafeMutablePointer<b3MeshData>? {
    let x = extent.x
    let y = extent.y
    let z = extent.z
    let vertices: [b3Vec3] = [
        b3Vec3(x: x, y: y, z: z), b3Vec3(x: -x, y: y, z: z), b3Vec3(x: -x, y: -y, z: z), b3Vec3(x: x, y: -y, z: z),
        b3Vec3(x: x, y: y, z: -z), b3Vec3(x: -x, y: y, z: -z), b3Vec3(x: -x, y: -y, z: -z), b3Vec3(x: x, y: -y, z: -z),
    ]

    let indices: [Int32] = [
        3, 1, 0, 3, 2, 1, // front
        1, 4, 0, 5, 4, 1, // top
        7, 3, 0, 7, 0, 4, // right
        5, 7, 4, 7, 5, 6, // back
        2, 5, 1, 5, 2, 6, // left
        7, 2, 3, 2, 7, 6, // bottom
    ]

    return b3CreateEightVertexMesh(vertices, center, indices, false, true)
}

/// Create a platform mesh. A truncated pyramid.
public func b3CreatePlatformMesh(_ center: b3Vec3, _ height: Float, _ topWidth: Float, _ bottomWidth: Float) -> UnsafeMutablePointer<b3MeshData>? {
    let hb: Float = 0.5 * bottomWidth
    let ht: Float = 0.5 * topWidth
    let hy: Float = 0.5 * height
    let vertices: [b3Vec3] = [
        b3Vec3(x: ht, y: hy, z: ht), b3Vec3(x: -ht, y: hy, z: ht), b3Vec3(x: -hb, y: -hy, z: hb), b3Vec3(x: hb, y: -hy, z: hb),
        b3Vec3(x: ht, y: hy, z: -ht), b3Vec3(x: -ht, y: hy, z: -ht), b3Vec3(x: -hb, y: -hy, z: -hb), b3Vec3(x: hb, y: -hy, z: -hb),
    ]

    let indices: [Int32] = [
        0, 1, 3, 1, 2, 3, // front
        0, 4, 1, 1, 4, 5, // top
        0, 3, 7, 4, 0, 7, // right
        4, 7, 5, 6, 5, 7, // back
        1, 5, 2, 6, 2, 5, // left
        3, 2, 7, 6, 7, 2, // bottom
    ]

    return b3CreateEightVertexMesh(vertices, center, indices, true, true)
}

// MARK: Creation

private func b3CopyVerticesWithStride(_ dst: UnsafeMutablePointer<b3Vec3>, _ src: UnsafePointer<b3Vec3>, _ count: Int32, _ stride: Int) {
    if stride == MemoryLayout<b3Vec3>.size {
        dst.update(from: src, count: Int(count))
        return
    }

    for i in 0 ..< Int(count) {
        dst[i] = UnsafeRawPointer(src).load(fromByteOffset: i * stride, as: b3Vec3.self)
    }
}

/// Stride larger than this likely indicates stride is uninitialized memory.
private let B3_MAX_STRIDE = 4096

/// Create a generic mesh. Writes the indices of degenerate triangles to
/// `degenerateTriangleIndices`, up to `degenerateCapacity` of them.
// todo this should fail if the mesh has a height greater than B3_MESH_STACK_SIZE
public func b3CreateMesh(_ def: b3MeshDef, _ degenerateTriangleIndices: UnsafeMutablePointer<Int32>?, _ degenerateCapacity: Int32) -> UnsafeMutablePointer<b3MeshData>? {
    if def.stride != 0 && (def.stride < MemoryLayout<b3Vec3>.size || B3_MAX_STRIDE < def.stride) {
        return nil
    }

    if (def.stride & 3) != 0 {
        return nil
    }

    guard def.vertexCount >= 3, let defVertices = def.vertices, def.triangleCount > 0, let defIndices = def.indices else {
        return nil
    }

    var triangleCount = def.triangleCount
    if triangleCount == 0 {
        return nil
    }

    var vertexCount = def.vertexCount
    let stride = def.stride == 0 ? MemoryLayout<b3Vec3>.size : def.stride

    var meshBounds = B3_BOUNDS3_EMPTY

    // Clone indices and vertices to support welding
    var indices = b3Array<Int32>()
    b3Array_CreateN(&indices, 3 * triangleCount)

    var vertices = b3Array<b3Vec3>()
    b3Array_CreateN(&vertices, vertexCount)

    if def.weldVertices && def.weldTolerance > 0.0 {
        b3Array_Resize(&vertices, vertexCount)
        b3Array_Resize(&indices, 3 * triangleCount)

        let data = b3WeldData(
            srcVertices: defVertices, srcIndices: defIndices, dstVertices: vertices.data!, dstIndices: indices.data!,
            vertexCount: vertexCount, indexCount: 3 * triangleCount, stride: stride
        )

        vertices.count = b3WeldVertices(data, def.weldTolerance)
        vertexCount = vertices.count
        B3_ASSERT(vertexCount <= def.vertexCount)
    } else {
        vertices.count = vertexCount
        b3CopyVerticesWithStride(vertices.data!, defVertices, vertexCount, stride)
        b3Array_Append(&indices, defIndices, 3 * triangleCount)
    }

    var primitives = b3Array<b3Primitive>()
    b3Array_CreateN(&primitives, triangleCount)
    var degenerateCount: Int32 = 0
    let minArea: Float = 0.01 * B3_LINEAR_SLOP * B3_LINEAR_SLOP
    var surfaceArea: Float = 0.0
    var materialCount: Int32 = 1
    let clockWise = def.clockWiseWinding

    for index in 0 ..< triangleCount {
        let index1 = indices[3 * index + 0]
        let index2 = indices[3 * index + 1]
        let index3 = indices[3 * index + 2]

        B3_ASSERT(0 <= index1 && index1 < vertexCount)
        B3_ASSERT(0 <= index2 && index2 < vertexCount)
        B3_ASSERT(0 <= index3 && index3 < vertexCount)

        let vertex1 = vertices[index1]
        let vertex2 = vertices[index2]
        let vertex3 = vertices[index3]

        let normal = b3Cross(b3Sub(vertex2, vertex1), b3Sub(vertex3, vertex1))
        let area: Float = 0.5 * b3Length(normal)

        if area < minArea {
            if index1 != index2 && index1 != index3 && index2 != index3 {
                if let degenerateTriangleIndices, degenerateCount < degenerateCapacity {
                    degenerateTriangleIndices[Int(degenerateCount)] = index
                }

                degenerateCount += 1
            }

            continue
        }

        surfaceArea += area

        let box = b3AABB(
            lowerBound: b3Min(vertex1, b3Min(vertex2, vertex3)),
            upperBound: b3Max(vertex1, b3Max(vertex2, vertex3))
        )

        let center = b3AABB_Center(box)

        let primitive = b3Primitive(aabb: box, center: center, triangleIndex: index, binIndex: FixedArray3(repeating: 0))
        b3Array_Push(&primitives, primitive)

        if let materialIndices = def.materialIndices {
            materialCount = b3MaxInt(materialCount, Int32(materialIndices[Int(index)]) + 1)
        }

        meshBounds = b3AABB_Union(meshBounds, box)
    }

    // Update triangle count due to degenerates being skipped
    triangleCount = primitives.count

    if b3IsSaneAABB(meshBounds) == false {
        b3Array_Destroy(&primitives)
        b3Array_Destroy(&indices)
        b3Array_Destroy(&vertices)
        return nil
    }

    // Build the tree (this reorders the builder triangles)
    var tempNodes = b3Array<b3MeshNode>()
    b3Array_CreateN(&tempNodes, 2 * triangleCount - 1)

    var treeHeight: Int32 = 0
    _ = b3BuildRecursive(&tempNodes, triangleCount, primitives.data!, primitives.data!, def.useMedianSplit, &treeHeight)

    // Allocate the mesh
    var byteCount = b3AlignUp8(MemoryLayout<b3MeshData>.size)
    let nodeOffset = Int32(byteCount)
    byteCount += b3AlignUp8(Int(tempNodes.count) * MemoryLayout<b3MeshNode>.size)
    let vertexOffset = Int32(byteCount)
    byteCount += b3AlignUp8(Int(vertexCount) * MemoryLayout<b3Vec3>.size)
    let triangleOffset = Int32(byteCount)
    byteCount += b3AlignUp8(Int(triangleCount) * MemoryLayout<b3MeshTriangle>.size)
    let materialIndicesOffset = Int32(byteCount)
    byteCount += b3AlignUp8(Int(triangleCount) * MemoryLayout<UInt8>.size)
    let flagsOffset = Int32(byteCount)
    byteCount += b3AlignUp8(Int(triangleCount) * MemoryLayout<UInt8>.size)
    var edgeAngleOffset: Int32 = 0
    var vertexFlagOffset: Int32 = 0
    if def.identifyEdges {
        edgeAngleOffset = Int32(byteCount)
        byteCount += b3AlignUp8(3 * Int(triangleCount) * MemoryLayout<Int8>.size)
        vertexFlagOffset = Int32(byteCount)
        byteCount += b3AlignUp8(Int(vertexCount) * MemoryLayout<UInt8>.size)
    }

    let raw = b3Alloc(byteCount)!

    // zero initialize for determinism
    raw.initializeMemory(as: UInt8.self, repeating: 0, count: byteCount)
    var mesh = raw.bindMemory(to: b3MeshData.self, capacity: 1)

    mesh.pointee.version = B3_MESH_VERSION
    mesh.pointee.byteCount = Int32(byteCount)
    mesh.pointee.bounds = meshBounds
    mesh.pointee.surfaceArea = surfaceArea
    mesh.pointee.nodeCount = tempNodes.count
    mesh.pointee.treeHeight = treeHeight
    mesh.pointee.vertexCount = vertexCount
    mesh.pointee.triangleCount = triangleCount
    mesh.pointee.degenerateCount = degenerateCount
    mesh.pointee.nodeOffset = nodeOffset
    mesh.pointee.vertexOffset = vertexOffset
    mesh.pointee.triangleOffset = triangleOffset
    mesh.pointee.materialOffset = materialIndicesOffset
    mesh.pointee.materialCount = materialCount
    mesh.pointee.flagsOffset = flagsOffset
    mesh.pointee.edgeAngleOffset = edgeAngleOffset
    mesh.pointee.vertexFlagOffset = vertexFlagOffset

    b3BindMeshArrays(mesh)

    let nodes = b3GetMeshNodesWrite(mesh)!
    let triangles = b3GetMeshTrianglesWrite(mesh)!
    let meshVertices = b3GetMeshVerticesWrite(mesh)!
    let materialIndices = b3GetMeshMaterialIndicesWrite(mesh)!
    let flags = b3GetMeshFlagsWrite(mesh)!

    nodes.update(from: tempNodes.data!, count: Int(tempNodes.count))
    meshVertices.update(from: vertices.data!, count: Int(vertexCount))

    for index in 0 ..< Int(triangleCount) {
        let primitive = primitives[index]

        let i1 = 3 * primitive.triangleIndex + 0
        var i2 = 3 * primitive.triangleIndex + 1
        var i3 = 3 * primitive.triangleIndex + 2
        if clockWise {
            B3_SWAP(&i2, &i3)
        }

        triangles[index].index1 = indices[i1]
        triangles[index].index2 = indices[i2]
        triangles[index].index3 = indices[i3]
        flags[index] = 0

        // Copy material indices if they exist. Otherwise the material indices are all zeroes.
        if let defMaterialIndices = def.materialIndices {
            let materialIndex = defMaterialIndices[Int(primitive.triangleIndex)]
            materialIndices[index] = materialIndex
        }
    }

    // Sort triangle in DFS order. Casts and volume queries will return sorted arrays.
    // This also sorts material indices, but not the materials.
    // This can fail if the BVH height is too large.
    let success = b3SortMeshTriangles(mesh)
    if success == false {
        b3Array_Destroy(&tempNodes)
        b3Array_Destroy(&primitives)
        b3Array_Destroy(&indices)
        b3Array_Destroy(&vertices)
        b3Free(raw, byteCount)
        return nil
    }

    if def.identifyEdges {
        let meshTriangleCount = mesh.pointee.triangleCount
        let normals = B3_ALLOC(b3Vec3.self, meshTriangleCount)!

        b3IdentifyEdges(mesh, normals)

        mesh = b3AppendVertexRings(mesh, normals)

        B3_FREE(normals, b3Vec3.self, meshTriangleCount)
    }

    #if B3_ENABLE_VALIDATION
    B3_ASSERT(b3IsNonDegenerate(mesh, minArea))
    B3_ASSERT(b3IsConsistent(mesh))
    #endif

    b3Array_Destroy(&tempNodes)
    b3Array_Destroy(&primitives)
    b3Array_Destroy(&indices)
    b3Array_Destroy(&vertices)

    mesh.pointee.hash = 0
    mesh.pointee.hash = b3Hash64NonZero(UnsafeRawPointer(mesh), mesh.pointee.byteCount)

    return mesh
}

/// Destroy a mesh.
public func b3DestroyMesh(_ mesh: UnsafeMutablePointer<b3MeshData>?) {
    guard let mesh else {
        return
    }

    b3Free(UnsafeMutableRawPointer(mesh), Int(mesh.pointee.byteCount))
}
