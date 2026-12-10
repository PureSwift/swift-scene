//
//  CompoundTypes.swift
//  Physics3D
//
//  The compound types of Box3D's types.h and the accessors of collision.h,
//  laid out as C lays them out. SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  `b3CompoundData` is a variable-size blob, read through
//  `UnsafePointer<b3CompoundData>` and its byte offsets, as C reads it.
//

/// Definition for a capsule in a compound shape.
public struct b3CompoundCapsuleDef: Sendable {
    /// Local capsule.
    public var capsule: b3Capsule
    /// Material properties.
    public var material: b3SurfaceMaterial

    @inline(__always)
    public init(capsule: b3Capsule = b3Capsule(), material: b3SurfaceMaterial = b3SurfaceMaterial()) {
        self.capsule = capsule
        self.material = material
    }
}

/// Definition for a convex hull in a compound shape.
public struct b3CompoundHullDef {
    /// Shared hull.
    public var hull: UnsafePointer<b3HullData>?
    /// Transform of the shared hull into compound local space.
    public var transform: b3Transform
    /// Material properties.
    public var material: b3SurfaceMaterial

    @inline(__always)
    public init(hull: UnsafePointer<b3HullData>? = nil, transform: b3Transform = b3Transform(), material: b3SurfaceMaterial = b3SurfaceMaterial()) {
        self.hull = hull
        self.transform = transform
        self.material = material
    }
}

/// Definition for a triangle mesh in a compound shape.
public struct b3CompoundMeshDef {
    /// Shared mesh.
    public var meshData: UnsafePointer<b3MeshData>?
    /// Transform of the shared mesh into compound local space.
    public var transform: b3Transform
    /// Local space non-uniform mesh scale. May have negative components.
    public var scale: b3Vec3
    /// Material properties.
    /// This array must line up with the material indices on the triangles.
    public var materials: UnsafePointer<b3SurfaceMaterial>?
    /// Number of materials.
    public var materialCount: Int32

    @inline(__always)
    public init(
        meshData: UnsafePointer<b3MeshData>? = nil, transform: b3Transform = b3Transform(), scale: b3Vec3 = b3Vec3(),
        materials: UnsafePointer<b3SurfaceMaterial>? = nil, materialCount: Int32 = 0
    ) {
        self.meshData = meshData
        self.transform = transform
        self.scale = scale
        self.materials = materials
        self.materialCount = materialCount
    }
}

/// Definition for a sphere in a compound shape.
public struct b3CompoundSphereDef: Sendable {
    /// Local sphere.
    public var sphere: b3Sphere
    /// Material properties.
    public var material: b3SurfaceMaterial

    @inline(__always)
    public init(sphere: b3Sphere = b3Sphere(), material: b3SurfaceMaterial = b3SurfaceMaterial()) {
        self.sphere = sphere
        self.material = material
    }
}

/// Definition for creating a compound shape. All this data is fully cloned
/// into the run-time compound shape.
public struct b3CompoundDef {
    /// Capsule instances.
    public var capsules: UnsafeMutablePointer<b3CompoundCapsuleDef>?
    /// Number of capsules.
    public var capsuleCount: Int32
    /// Hulls instances.
    public var hulls: UnsafeMutablePointer<b3CompoundHullDef>?
    /// Number of hull instances.
    public var hullCount: Int32
    /// Mesh instances.
    public var meshes: UnsafeMutablePointer<b3CompoundMeshDef>?
    /// Number of mesh instances.
    public var meshCount: Int32
    /// Sphere instances.
    public var spheres: UnsafeMutablePointer<b3CompoundSphereDef>?
    /// Number of spheres.
    public var sphereCount: Int32

    @inline(__always)
    public init(
        capsules: UnsafeMutablePointer<b3CompoundCapsuleDef>? = nil, capsuleCount: Int32 = 0,
        hulls: UnsafeMutablePointer<b3CompoundHullDef>? = nil, hullCount: Int32 = 0,
        meshes: UnsafeMutablePointer<b3CompoundMeshDef>? = nil, meshCount: Int32 = 0,
        spheres: UnsafeMutablePointer<b3CompoundSphereDef>? = nil, sphereCount: Int32 = 0
    ) {
        self.capsules = capsules
        self.capsuleCount = capsuleCount
        self.hulls = hulls
        self.hullCount = hullCount
        self.meshes = meshes
        self.meshCount = meshCount
        self.spheres = spheres
        self.sphereCount = sphereCount
    }
}

/// The baked compound version depends on the mesh and hull versions.
public let B3_COMPOUND_VERSION: UInt64 = 0x9E4B_17D3_A25C_68F1 ^ B3_MESH_VERSION ^ B3_HULL_VERSION

/// The data for a baked compound shape. This data structure has data living off the end
/// and must be accessed using offsets. Accessors are provided for user relevant data.
public struct b3CompoundData {
    /// The compound version is always first.
    public var version: UInt64
    /// The total number of bytes for this compound.
    public var byteCount: Int32
    // Bounds of the tree.
    public var bounds: b3AABB
    // Tree height for diagnostics.
    public var treeHeight: Int32
    /// Offset of the tree node array in bytes from the struct address.
    public var nodeOffset: Int32
    // The number of tree nodes.
    public var nodeCount: Int32
    /// Offset of the material array in bytes from the struct address.
    public var materialOffset: Int32
    /// The number of materials.
    public var materialCount: Int32
    /// Offset of the capsule array in bytes from the struct address.
    public var capsuleOffset: Int32
    /// The number of capsules.
    public var capsuleCount: Int32
    /// Offset of the hull instance array in bytes from the struct address.
    public var hullOffset: Int32
    /// The number of hull instances.
    public var hullCount: Int32
    /// The number of unique hulls. Diagnostic.
    public var sharedHullCount: Int32
    /// Offset of the mesh instance array in bytes from the struct address.
    public var meshOffset: Int32
    /// The number of mesh instances.
    public var meshCount: Int32
    /// The number of unique meshes. Diagnostic.
    public var sharedMeshCount: Int32
    /// Offset of the sphere array in bytes from the struct address.
    public var sphereOffset: Int32
    /// The number of spheres.
    public var sphereCount: Int32

    @inline(__always)
    public init() {
        version = 0
        byteCount = 0
        bounds = b3AABB()
        treeHeight = 0
        nodeOffset = 0
        nodeCount = 0
        materialOffset = 0
        materialCount = 0
        capsuleOffset = 0
        capsuleCount = 0
        hullOffset = 0
        hullCount = 0
        sharedHullCount = 0
        meshOffset = 0
        meshCount = 0
        sharedMeshCount = 0
        sphereOffset = 0
        sphereCount = 0
    }
}

/// A capsule that lives in a compound.
public struct b3CompoundCapsule: Sendable {
    /// Local capsule.
    public var capsule: b3Capsule
    /// Index to a shared material.
    public var materialIndex: UInt16
    /// Padding for determinism.
    public var padding: UInt16

    @inline(__always)
    public init(capsule: b3Capsule = b3Capsule(), materialIndex: UInt16 = 0, padding: UInt16 = 0) {
        self.capsule = capsule
        self.materialIndex = materialIndex
        self.padding = padding
    }
}

/// A hull that lives in a compound.
public struct b3CompoundHull {
    /// Pointer to the unique shared hull.
    public var hull: UnsafePointer<b3HullData>?
    /// The transform of this hull instance.
    public var transform: b3Transform
    /// Index to a shared material.
    public var materialIndex: UInt16
    /// Padding for determinism.
    public var padding: UInt16

    @inline(__always)
    public init(hull: UnsafePointer<b3HullData>? = nil, transform: b3Transform = b3Transform(), materialIndex: UInt16 = 0, padding: UInt16 = 0) {
        self.hull = hull
        self.transform = transform
        self.materialIndex = materialIndex
        self.padding = padding
    }
}

/// A mesh with non-uniform scale that lives in a compound.
public struct b3CompoundMesh {
    /// Pointer to the unique shared mesh.
    public var meshData: UnsafePointer<b3MeshData>?
    /// The transform of this mesh instance.
    public var transform: b3Transform
    /// Non-uniform scale of this mesh instance.
    public var scale: b3Vec3
    /// This is used to access the surface material from b3GetCompoundMaterials.
    /// Requires an extra level of indirection.
    /// materialIndex = materialIndices[triangle->materialIndex]
    public var materialIndices: UnsafePointer<UInt16>?
    /// The number of materials. 1 for convex hapes.
    public var materialCount: Int32

    @inline(__always)
    public init(
        meshData: UnsafePointer<b3MeshData>? = nil, transform: b3Transform = b3Transform(), scale: b3Vec3 = b3Vec3(),
        materialIndices: UnsafePointer<UInt16>? = nil, materialCount: Int32 = 0
    ) {
        self.meshData = meshData
        self.transform = transform
        self.scale = scale
        self.materialIndices = materialIndices
        self.materialCount = materialCount
    }
}

/// A sphere that lives in a compound.
public struct b3CompoundSphere: Sendable {
    /// Local sphere.
    public var sphere: b3Sphere
    /// Index to a shared material.
    public var materialIndex: UInt16
    /// Padding for determinism.
    public var padding: UInt16

    @inline(__always)
    public init(sphere: b3Sphere = b3Sphere(), materialIndex: UInt16 = 0, padding: UInt16 = 0) {
        self.sphere = sphere
        self.materialIndex = materialIndex
        self.padding = padding
    }
}

/// Child shape of a compound
public struct b3ChildShape {
    /// Tagged union: `capsule`, `hull`, `mesh` or `sphere`.
    public var shapeUnion: b3ShapeUnion
    /// Transform of the shape into compound local space.
    public var transform: b3Transform
    /// Material indices. Index 0 is used for convex shapes.
    public var materialIndices: UnsafePointer<UInt16>?
    /// The number of materials. This is one for convex shapes. For
    /// meshes it is determined by the maximum triangle material index.
    public var materialCount: Int32
    /// The shape type (union tag).
    public var type: b3ShapeType

    @inline(__always)
    public init(
        transform: b3Transform = b3Transform(), materialIndices: UnsafePointer<UInt16>? = nil, materialCount: Int32 = 0,
        type: b3ShapeType = b3_capsuleShape
    ) {
        self.shapeUnion = b3ShapeUnion()
        self.transform = transform
        self.materialIndices = materialIndices
        self.materialCount = materialCount
        self.type = type
    }

    /// Capsule.
    public var capsule: b3Capsule {
        get { shapeUnion.capsule }
        set { shapeUnion.capsule = newValue }
    }

    /// Hull.
    public var hull: UnsafePointer<b3HullData>? {
        get { shapeUnion.hull }
        set { shapeUnion.hull = newValue }
    }

    /// Mesh.
    public var mesh: b3Mesh {
        get { shapeUnion.mesh }
        set { shapeUnion.mesh = newValue }
    }

    /// Sphere.
    public var sphere: b3Sphere {
        get { shapeUnion.sphere }
        set { shapeUnion.sphere = newValue }
    }
}

/// Callback for compound overlap queries. A closure captures C's `void* context`.
public typealias b3CompoundQueryFcn = (_ compound: UnsafePointer<b3CompoundData>, _ childIndex: Int32) -> Bool
