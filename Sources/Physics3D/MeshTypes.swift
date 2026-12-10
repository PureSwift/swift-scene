//
//  MeshTypes.swift
//  Physics3D
//
//  The triangle mesh types of Box3D's types.h and the mesh accessors of
//  collision.h, laid out as C lays them out, field for field.
//  SPDX-FileCopyrightText: 2026 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  A mesh is one `b3Alloc` block, as a hull is: a `b3MeshData` header and the
//  arrays its byte offsets lead to, read through `UnsafePointer<b3MeshData>`
//  and the `b3GetMesh*` accessors. The BVH node's union of two bit-field
//  structs is one `UInt32`, read and written through `data.asNode` and
//  `data.asLeaf` as C does.
//

/// This is used to create a re-usable collision mesh. No pointers
/// are held to this data in b3MeshData. So all this data can be temporary.
public struct b3MeshDef {
    /// Triangle vertices.
    public var vertices: UnsafePointer<b3Vec3>?

    /// Stride between vertices in bytes. Use 0 for contiguous vertices.
    public var stride: Int

    /// Triangle vertex indices. 3 for each triangle. CCW winding unless CW is indicated below.
    public var indices: UnsafePointer<Int32>?

    /// Triangle material index. 1 per triangle. Indexes into b3ShapeDef::materials.
    /// This allows different run-time material data to be associated with different
    /// instances of this mesh.
    public var materialIndices: UnsafePointer<UInt8>?

    /// Tolerance for vertex welding in length units.
    public var weldTolerance: Float

    /// The vertex count. Must be 3 or more.
    public var vertexCount: Int32

    /// The triangle count. Must be 1 or more.
    public var triangleCount: Int32

    /// Optionally weld nearby vertices.
    public var weldVertices: Bool

    /// Use the median split instead of SAH to speed up mesh creation. Good
    /// for meshes that are structured like a grid.
    public var useMedianSplit: Bool

    /// Compute triangle adjacency information using shared edges
    public var identifyEdges: Bool

    /// Input indices have clockWise winding order.
    public var clockWiseWinding: Bool

    @inline(__always)
    public init(vertices: UnsafePointer<b3Vec3>? = nil, stride: Int = 0, indices: UnsafePointer<Int32>? = nil, materialIndices: UnsafePointer<UInt8>? = nil, weldTolerance: Float = 0, vertexCount: Int32 = 0, triangleCount: Int32 = 0, weldVertices: Bool = false, useMedianSplit: Bool = false, identifyEdges: Bool = false, clockWiseWinding: Bool = false) {
        self.vertices = vertices
        self.stride = stride
        self.indices = indices
        self.materialIndices = materialIndices
        self.weldTolerance = weldTolerance
        self.vertexCount = vertexCount
        self.triangleCount = triangleCount
        self.weldVertices = weldVertices
        self.useMedianSplit = useMedianSplit
        self.identifyEdges = identifyEdges
        self.clockWiseWinding = clockWiseWinding
    }
}

/// 64-bit mesh version. Useful for validating serialized data.
public let B3_MESH_VERSION: UInt64 = 0x24AA_0BF7_4682_501D

/// Triangle mesh edge flags.
public struct b3MeshEdgeFlags: RawRepresentable, Equatable, Sendable {
    public var rawValue: UInt32

    @inline(__always)
    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }
}

public let b3_concaveEdge1 = b3MeshEdgeFlags(rawValue: 0x01)
public let b3_concaveEdge2 = b3MeshEdgeFlags(rawValue: 0x02)
public let b3_concaveEdge3 = b3MeshEdgeFlags(rawValue: 0x04)

public let b3_inverseConcaveEdge1 = b3MeshEdgeFlags(rawValue: 0x10)
public let b3_inverseConcaveEdge2 = b3MeshEdgeFlags(rawValue: 0x20)
public let b3_inverseConcaveEdge3 = b3MeshEdgeFlags(rawValue: 0x40)

public let b3_allConcaveEdges = b3MeshEdgeFlags(rawValue: 0x01 | 0x02 | 0x04)

public let b3_flatEdge1 = b3MeshEdgeFlags(rawValue: 0x01 | 0x10)
public let b3_flatEdge2 = b3MeshEdgeFlags(rawValue: 0x02 | 0x20)
public let b3_flatEdge3 = b3MeshEdgeFlags(rawValue: 0x04 | 0x40)

public let b3_allFlatEdges = b3MeshEdgeFlags(rawValue: 0x11 | 0x22 | 0x44)

/// A mesh triangle.
public struct b3MeshTriangle: Equatable, Sendable {
    /// Index of vertex 1.
    public var index1: Int32
    /// Index of vertex 2.
    public var index2: Int32
    /// Index of vertex 3.
    public var index3: Int32

    @inline(__always)
    public init(index1: Int32 = 0, index2: Int32 = 0, index3: Int32 = 0) {
        self.index1 = index1
        self.index2 = index2
        self.index3 = index3
    }
}

/// Indicates an isolated edge (treated as a cliff).
public let B3_BOUNDARY_EDGE_ANGLE: Int8 = -128

/// Mesh vertex flags. Used for ghost collision handling.
public struct b3MeshVertexFlags: RawRepresentable, Equatable, Sendable {
    public var rawValue: UInt32

    @inline(__always)
    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }
}

/// All edges are flat.
public let b3_flatVertex = b3MeshVertexFlags(rawValue: 0x01)
/// Any edge is concave.
public let b3_concaveVertex = b3MeshVertexFlags(rawValue: 0x02)

/// The anonymous union of a mesh BVH node: C's two structs of bit fields
/// over one `uint32_t`, the low 2 bits first.
public struct b3MeshNodeData: Equatable, Sendable {
    /// Internal node: the split axis and the offset of the second child.
    public struct AsNode: Equatable, Sendable {
        /// Split axis. 0, 1, or 2.
        public var axis: UInt32
        /// Offset of the second child node.
        public var childOffset: UInt32
    }

    /// Leaf node: the type and triangle count.
    public struct AsLeaf: Equatable, Sendable {
        /// Aligned with axis above and has value of 3 if this is a leaf.
        public var type: UInt32
        /// The number of triangles for this leaf node.
        public var triangleCount: UInt32
    }

    /// The 32 bits.
    public var bits: UInt32

    @inline(__always)
    public init(bits: UInt32 = 0) {
        self.bits = bits
    }

    /// Internal node
    public var asNode: AsNode {
        @inline(__always) get {
            AsNode(axis: bits & 0x3, childOffset: bits >> 2)
        }
        @inline(__always) set {
            bits = (newValue.axis & 0x3) | (newValue.childOffset << 2)
        }
    }

    /// Leaf node
    public var asLeaf: AsLeaf {
        @inline(__always) get {
            AsLeaf(type: bits & 0x3, triangleCount: bits >> 2)
        }
        @inline(__always) set {
            bits = (newValue.type & 0x3) | (newValue.triangleCount << 2)
        }
    }
}

/// A mesh BVH node.
public struct b3MeshNode: Equatable, Sendable {
    /// The lower bound of the node AABB. Strategic placement for SIMD.
    public var lowerBound: b3Vec3

    /// Anonymous union.
    public var data: b3MeshNodeData

    /// The upper bound of the node AABB.  Strategic placement for SIMD.
    public var upperBound: b3Vec3

    /// The index of the leaf triangles.
    public var triangleOffset: UInt32

    @inline(__always)
    public init(lowerBound: b3Vec3 = b3Vec3(), data: b3MeshNodeData = b3MeshNodeData(), upperBound: b3Vec3 = b3Vec3(), triangleOffset: UInt32 = 0) {
        self.lowerBound = lowerBound
        self.data = data
        self.upperBound = upperBound
        self.triangleOffset = triangleOffset
    }
}

/// This is a sorted triangle collision bounding volume hierarchy. Offsets are a byte
/// count offset from the struct address.
/// @note This struct has data hanging off the end and cannot be directly copied:
/// use it through `UnsafePointer<b3MeshData>`, and its arrays through the `b3GetMesh*` accessors.
public struct b3MeshData: Sendable {
    /// Version must be first.
    public var version: UInt64

    /// Hash of this mesh (this field is zero when the hash is computed)
    public var hash: UInt64

    /// The total number of bytes for this mesh.
    public var byteCount: Int32

    /// Local axis-aligned box.
    public var bounds: b3AABB

    /// Combined surface area of all triangles. Single-sided.
    public var surfaceArea: Float

    /// The height of the bounding volume hierarchy.
    public var treeHeight: Int32

    /// The number of degenerate triangles. Diagnostic.
    public var degenerateCount: Int32

    /// Offset of the node array.
    public var nodeOffset: Int32

    /// The number of BVH nodes.
    public var nodeCount: Int32

    /// Offset of the vertex array.
    public var vertexOffset: Int32

    /// The number of vertices.
    public var vertexCount: Int32

    /// Offset of the triangle array.
    public var triangleOffset: Int32

    /// The number of triangles.
    public var triangleCount: Int32

    /// Offset of the material array.
    public var materialOffset: Int32

    /// The number of materials.
    public var materialCount: Int32

    /// Offset of the triangle flag array.
    public var flagsOffset: Int32

    /// Offset to the edge neighbor angles.
    public var edgeAngleOffset: Int32

    /// Offset of the vertex flag array.
    public var vertexFlagOffset: Int32

    /// Offset the vertex neighbor angle ring.
    public var vertexRingOffset: Int32

    @inline(__always)
    public init(version: UInt64 = 0, hash: UInt64 = 0, byteCount: Int32 = 0, bounds: b3AABB = b3AABB(), surfaceArea: Float = 0, treeHeight: Int32 = 0, degenerateCount: Int32 = 0, nodeOffset: Int32 = 0, nodeCount: Int32 = 0, vertexOffset: Int32 = 0, vertexCount: Int32 = 0, triangleOffset: Int32 = 0, triangleCount: Int32 = 0, materialOffset: Int32 = 0, materialCount: Int32 = 0, flagsOffset: Int32 = 0, edgeAngleOffset: Int32 = 0, vertexFlagOffset: Int32 = 0, vertexRingOffset: Int32 = 0) {
        self.version = version
        self.hash = hash
        self.byteCount = byteCount
        self.bounds = bounds
        self.surfaceArea = surfaceArea
        self.treeHeight = treeHeight
        self.degenerateCount = degenerateCount
        self.nodeOffset = nodeOffset
        self.nodeCount = nodeCount
        self.vertexOffset = vertexOffset
        self.vertexCount = vertexCount
        self.triangleOffset = triangleOffset
        self.triangleCount = triangleCount
        self.materialOffset = materialOffset
        self.materialCount = materialCount
        self.flagsOffset = flagsOffset
        self.edgeAngleOffset = edgeAngleOffset
        self.vertexFlagOffset = vertexFlagOffset
        self.vertexRingOffset = vertexRingOffset
    }
}

/// This allows mesh data to be re-used with different scales.
public struct b3Mesh {
    /// Immutable pointer to the mesh data.
    public var data: UnsafePointer<b3MeshData>?

    /// This scale may be non-uniform and have negative components. However,
    /// no component may be very small in magnitude.
    public var scale: b3Vec3

    @inline(__always)
    public init(data: UnsafePointer<b3MeshData>? = nil, scale: b3Vec3 = b3Vec3()) {
        self.data = data
        self.scale = scale
    }
}

/// Query callback. Box3D's takes a `void* context`; a Swift closure
/// captures what it needs.
public typealias b3MeshQueryFcn = (_ a: b3Vec3, _ b: b3Vec3, _ c: b3Vec3, _ triangleIndex: Int32) -> Bool

// MARK: collision.h

/// Get read only mesh BVH nodes.
@inline(__always)
public func b3GetMeshNodes(_ mesh: UnsafePointer<b3MeshData>) -> UnsafePointer<b3MeshNode>? {
    if mesh.pointee.nodeOffset == 0 {
        return nil
    }

    return UnsafeRawPointer(mesh).advanced(by: Int(mesh.pointee.nodeOffset)).assumingMemoryBound(to: b3MeshNode.self)
}

/// Get read only mesh vertices.
@inline(__always)
public func b3GetMeshVertices(_ mesh: UnsafePointer<b3MeshData>) -> UnsafePointer<b3Vec3>? {
    if mesh.pointee.vertexOffset == 0 {
        return nil
    }

    return UnsafeRawPointer(mesh).advanced(by: Int(mesh.pointee.vertexOffset)).assumingMemoryBound(to: b3Vec3.self)
}

/// Get read only mesh triangles.
@inline(__always)
public func b3GetMeshTriangles(_ mesh: UnsafePointer<b3MeshData>) -> UnsafePointer<b3MeshTriangle>? {
    if mesh.pointee.triangleOffset == 0 {
        return nil
    }

    return UnsafeRawPointer(mesh).advanced(by: Int(mesh.pointee.triangleOffset)).assumingMemoryBound(to: b3MeshTriangle.self)
}

/// Get read only mesh materials. The count is equal to the triangle count.
@inline(__always)
public func b3GetMeshMaterialIndices(_ mesh: UnsafePointer<b3MeshData>) -> UnsafePointer<UInt8>? {
    if mesh.pointee.materialOffset == 0 {
        return nil
    }

    return UnsafeRawPointer(mesh).advanced(by: Int(mesh.pointee.materialOffset)).assumingMemoryBound(to: UInt8.self)
}

/// Get read only mesh flags. The count is equal to the triangle count.
@inline(__always)
public func b3GetMeshFlags(_ mesh: UnsafePointer<b3MeshData>) -> UnsafePointer<UInt8>? {
    if mesh.pointee.flagsOffset == 0 {
        return nil
    }

    return UnsafeRawPointer(mesh).advanced(by: Int(mesh.pointee.flagsOffset)).assumingMemoryBound(to: UInt8.self)
}

/// Get read only quantized angles between neighboring triangle normals.
@inline(__always)
public func b3GetMeshEdgeAngles(_ mesh: UnsafePointer<b3MeshData>) -> UnsafePointer<Int8>? {
    if mesh.pointee.edgeAngleOffset == 0 {
        return nil
    }

    return UnsafeRawPointer(mesh).advanced(by: Int(mesh.pointee.edgeAngleOffset)).assumingMemoryBound(to: Int8.self)
}

/// Get read only vertex flags.
@inline(__always)
public func b3GetMeshVertexFlags(_ mesh: UnsafePointer<b3MeshData>) -> UnsafePointer<UInt8>? {
    if mesh.pointee.vertexFlagOffset == 0 {
        return nil
    }

    return UnsafeRawPointer(mesh).advanced(by: Int(mesh.pointee.vertexFlagOffset)).assumingMemoryBound(to: UInt8.self)
}
