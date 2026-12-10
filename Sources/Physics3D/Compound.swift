//
//  Compound.swift
//  Physics3D
//
//  Box3D's compound.c and compound.h: baking a compound blob, its
//  accessors, validation, bounds, overlap, ray and shape casts, queries,
//  child sweeps and mover planes. SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  A compound is one `b3Alloc` block laid out byte for byte as C lays it
//  out: a `b3CompoundData` header, the tree nodes, the materials, the
//  capsules, the hull instances and the shared hull blobs, the mesh
//  instances, their material indices and the shared mesh blobs, and the
//  spheres, each array aligned to 8 bytes, with the gaps zeroed. Hulls,
//  meshes and materials are shared through verstable maps keyed by content,
//  as C shares them, so the same definition bakes the same bytes.
//
//  The tree callbacks are closures in place of C's function pointers and
//  `void*` contexts. compound.c's `b3CompoundTimeOfImpact` is compiled out
//  (`#if 0`) in Box3D; the compound time of impact is shape.c's, in
//  `b3ShapeTimeOfImpact` (Shape.swift).
//

// MARK: Private types

/// A hull shared by hull instances, and its offset in the blob.
private struct b3SharedHull {
    var hull: UnsafePointer<b3HullData>?
    var hullOffset: Int32
}

/// A mesh shared by mesh instances, and its offset in the blob.
private struct b3SharedMesh {
    var meshData: UnsafePointer<b3MeshData>?
    var meshOffset: Int32
}

/// A hull instance as the blob holds it: 36 bytes, aligned to 4.
struct b3HullInstance {
    var transform: b3Transform
    var hullOffset: UInt32
    var materialIndex: UInt16
    var padding: UInt16

    @inline(__always)
    init(transform: b3Transform = b3Transform(), hullOffset: UInt32 = 0, materialIndex: UInt16 = 0, padding: UInt16 = 0) {
        self.transform = transform
        self.hullOffset = hullOffset
        self.materialIndex = materialIndex
        self.padding = padding
    }
}

/// A mesh instance as the blob holds it: 52 bytes, aligned to 4.
struct b3MeshInstance {
    var transform: b3Transform
    var scale: b3Vec3
    var meshOffset: UInt32
    var materialOffset: UInt32
    var materialCount: UInt32

    @inline(__always)
    init(transform: b3Transform = b3Transform(), scale: b3Vec3 = b3Vec3(), meshOffset: UInt32 = 0, materialOffset: UInt32 = 0, materialCount: UInt32 = 0) {
        self.transform = transform
        self.scale = scale
        self.meshOffset = meshOffset
        self.materialOffset = materialOffset
        self.materialCount = materialCount
    }
}

// MARK: Blob access

/// The address `offset` bytes from the compound, as C's `(intptr_t)compound + offset`.
@inline(__always)
private func b3CompoundAddress<T>(_ compound: UnsafePointer<b3CompoundData>, _ offset: Int, _ type: T.Type) -> UnsafePointer<T> {
    (UnsafeRawPointer(compound) + offset).assumingMemoryBound(to: T.self)
}

/// The byte offset of `materialIndex` in a capsule, sphere or hull instance:
/// right after the shape (or transform and hull offset).
@inline(__always)
private func b3MaterialIndexAddress<T>(_ base: UnsafePointer<T>, _ offset: Int) -> UnsafePointer<UInt16> {
    (UnsafeRawPointer(base) + offset).assumingMemoryBound(to: UInt16.self)
}

/// compound.h's `b3GetCompoundTreeView`: the blob's nodes, without proxies.
@inline(__always)
func b3GetCompoundTreeView(_ compound: UnsafePointer<b3CompoundData>) -> b3TreeView {
    b3TreeView(nodes: b3CompoundAddress(compound, Int(compound.pointee.nodeOffset), b3TreeNode.self), proxies: nil)
}

// MARK: Accessors

/// Access the compound material array.
public func b3GetCompoundMaterials(_ compound: UnsafePointer<b3CompoundData>) -> UnsafePointer<b3SurfaceMaterial>? {
    if compound.pointee.materialOffset == 0 {
        return nil
    }

    return b3CompoundAddress(compound, Int(compound.pointee.materialOffset), b3SurfaceMaterial.self)
}

/// Access a child capsule by index.
public func b3GetCompoundCapsule(_ compound: UnsafePointer<b3CompoundData>, _ index: Int32) -> b3CompoundCapsule {
    B3_ASSERT(0 <= index && index < compound.pointee.capsuleCount && compound.pointee.capsuleOffset > 0)

    let result = b3CompoundCapsule()
    if compound.pointee.capsuleOffset == 0 {
        return result
    }

    let capsules = b3CompoundAddress(compound, Int(compound.pointee.capsuleOffset), b3CompoundCapsule.self)
    return capsules[Int(index)]
}

/// Access a child hull by index.
public func b3GetCompoundHull(_ compound: UnsafePointer<b3CompoundData>, _ index: Int32) -> b3CompoundHull {
    B3_ASSERT(0 <= index && index < compound.pointee.hullCount && compound.pointee.hullOffset > 0)

    var result = b3CompoundHull()
    if compound.pointee.hullOffset == 0 {
        return result
    }

    let hullInstances = b3CompoundAddress(compound, Int(compound.pointee.hullOffset), b3HullInstance.self)
    let hullOffset = hullInstances[Int(index)].hullOffset
    B3_ASSERT(Int(hullOffset) >= Int(compound.pointee.hullOffset) + Int(compound.pointee.hullCount) * MemoryLayout<b3HullInstance>.stride)
    result.hull = b3CompoundAddress(compound, Int(hullOffset), b3HullData.self)
    result.transform = hullInstances[Int(index)].transform
    result.materialIndex = hullInstances[Int(index)].materialIndex
    return result
}

/// Access a child mesh by index.
public func b3GetCompoundMesh(_ compound: UnsafePointer<b3CompoundData>, _ index: Int32) -> b3CompoundMesh {
    B3_ASSERT(0 <= index && index < compound.pointee.meshCount && compound.pointee.meshOffset > 0)

    var result = b3CompoundMesh()
    if compound.pointee.meshOffset == 0 {
        return result
    }

    let meshInstances = b3CompoundAddress(compound, Int(compound.pointee.meshOffset), b3MeshInstance.self)
    let instance = meshInstances[Int(index)]
    let meshOffset = instance.meshOffset
    B3_ASSERT(Int(meshOffset) >= Int(compound.pointee.meshOffset) + Int(compound.pointee.meshCount) * MemoryLayout<b3HullInstance>.stride)
    result.meshData = b3CompoundAddress(compound, Int(meshOffset), b3MeshData.self)
    result.transform = instance.transform
    result.scale = instance.scale
    result.materialIndices = b3CompoundAddress(compound, Int(instance.materialOffset), UInt16.self)
    result.materialCount = Int32(bitPattern: instance.materialCount)
    return result
}

/// Access a child sphere by index.
public func b3GetCompoundSphere(_ compound: UnsafePointer<b3CompoundData>, _ index: Int32) -> b3CompoundSphere {
    B3_ASSERT(0 <= index && index < compound.pointee.sphereCount && compound.pointee.sphereOffset > 0)

    let result = b3CompoundSphere()
    if compound.pointee.sphereOffset == 0 {
        return result
    }

    let spheres = b3CompoundAddress(compound, Int(compound.pointee.sphereOffset), b3CompoundSphere.self)
    return spheres[Int(index)]
}

/// Get a child shape of a compound.
public func b3GetCompoundChild(_ compound: UnsafePointer<b3CompoundData>, _ childIndex: Int32) -> b3ChildShape {
    var childIndex = childIndex

    // Capsule?
    if 0 <= childIndex && childIndex < compound.pointee.capsuleCount {
        B3_ASSERT(compound.pointee.capsuleOffset > 0)
        let capsules = b3CompoundAddress(compound, Int(compound.pointee.capsuleOffset), b3CompoundCapsule.self)
        let capsule = capsules + Int(childIndex)
        var child = b3ChildShape(
            transform: b3Transform_identity,
            materialIndices: b3MaterialIndexAddress(capsule, MemoryLayout<b3Capsule>.size),
            materialCount: 1,
            type: b3_capsuleShape
        )
        child.capsule = capsule.pointee.capsule
        return child
    }
    childIndex -= compound.pointee.capsuleCount

    // Hull?
    if 0 <= childIndex && childIndex < compound.pointee.hullCount {
        B3_ASSERT(compound.pointee.hullOffset > 0)
        let hullInstances = b3CompoundAddress(compound, Int(compound.pointee.hullOffset), b3HullInstance.self)
        let instance = hullInstances + Int(childIndex)
        let hullOffset = instance.pointee.hullOffset
        var child = b3ChildShape(
            transform: instance.pointee.transform,
            materialIndices: b3MaterialIndexAddress(instance, MemoryLayout<b3Transform>.size + MemoryLayout<UInt32>.size),
            materialCount: 1,
            type: b3_hullShape
        )
        child.hull = b3CompoundAddress(compound, Int(hullOffset), b3HullData.self)
        return child
    }
    childIndex -= compound.pointee.hullCount

    // Mesh?
    if 0 <= childIndex && childIndex < compound.pointee.meshCount {
        let compoundMesh = b3GetCompoundMesh(compound, childIndex)

        var child = b3ChildShape(
            transform: compoundMesh.transform,
            materialIndices: compoundMesh.materialIndices,
            materialCount: compoundMesh.materialCount,
            type: b3_meshShape
        )
        child.mesh = b3Mesh(data: compoundMesh.meshData, scale: compoundMesh.scale)
        return child
    }
    childIndex -= compound.pointee.meshCount

    B3_ASSERT(0 <= childIndex && childIndex < compound.pointee.sphereCount)

    // Sphere?
    B3_ASSERT(compound.pointee.sphereOffset > 0)
    let spheres = b3CompoundAddress(compound, Int(compound.pointee.sphereOffset), b3CompoundSphere.self)
    let sphere = spheres + Int(childIndex)
    var child = b3ChildShape(
        transform: b3Transform_identity,
        materialIndices: b3MaterialIndexAddress(sphere, MemoryLayout<b3Sphere>.size),
        materialCount: 1,
        type: b3_sphereShape
    )
    child.sphere = sphere.pointee.sphere
    return child
}

// MARK: Maps

/// Whether `count` bytes at two addresses are equal, as `memcmp(...) == 0`.
@inline(__always)
private func b3BytesEqual(_ a: UnsafeRawPointer, _ b: UnsafeRawPointer, _ count: Int) -> Bool {
    for i in 0 ..< count {
        if a.load(fromByteOffset: i, as: UInt8.self) != b.load(fromByteOffset: i, as: UInt8.self) {
            return false
        }
    }
    return true
}

/// hull.h's `b3HullMap`: hulls keyed by content.
enum b3HullMapTraits: b3HashMapTraits {
    typealias Key = UnsafePointer<b3HullData>
    typealias Value = Int32

    @inline(__always)
    static func hash(_ key: UnsafePointer<b3HullData>) -> UInt64 {
        b3HashHullData(key)
    }

    @inline(__always)
    static func compare(_ key1: UnsafePointer<b3HullData>, _ key2: UnsafePointer<b3HullData>) -> Bool {
        b3CompareHullData(key1, key2)
    }
}

/// hull.h's `b3HullMap`. The world's hull database uses the value as a reference count, while
/// compound baking uses it as a byte offset.
typealias b3HullMap = b3HashMap<b3HullMapTraits>

/// hull.c's `b3HullMapByteCount`: total map allocation in bytes, excluding the stored hull data.
func b3HullMapByteCount(_ map: UnsafePointer<b3HullMap>) -> Int {
    // The map owns a combined bucket and metadata allocation, valid only when buckets exist
    var byteCount = MemoryLayout<b3HullMap>.stride
    if map.pointee.bucketCount() > 0 {
        byteCount += map.pointee.totalAllocSize()
    }
    return byteCount
}

/// compound.c's `b3HashMesh`.
@inline(__always)
private func b3HashMesh(_ mesh: UnsafePointer<b3MeshData>) -> UInt64 {
    vt_wyhash(UnsafeRawPointer(mesh), Int(mesh.pointee.byteCount))
}

/// compound.c's `b3CompareMeshes`.
private func b3CompareMeshes(_ mesh1: UnsafePointer<b3MeshData>, _ mesh2: UnsafePointer<b3MeshData>) -> Bool {
    if mesh1 == mesh2 {
        return true
    }

    if mesh1.pointee.byteCount != mesh2.pointee.byteCount {
        return false
    }

    return b3BytesEqual(mesh1, mesh2, Int(mesh1.pointee.byteCount))
}

/// compound.c's `b3MeshMap`: meshes keyed by content.
private enum b3MeshMapTraits: b3HashMapTraits {
    typealias Key = UnsafePointer<b3MeshData>
    typealias Value = Int32

    @inline(__always)
    static func hash(_ key: UnsafePointer<b3MeshData>) -> UInt64 {
        b3HashMesh(key)
    }

    @inline(__always)
    static func compare(_ key1: UnsafePointer<b3MeshData>, _ key2: UnsafePointer<b3MeshData>) -> Bool {
        b3CompareMeshes(key1, key2)
    }
}

/// compound.c's `b3HashMaterial`.
@inline(__always)
private func b3HashMaterial(_ material: UnsafePointer<b3SurfaceMaterial>) -> UInt64 {
    B3_ASSERT(material.pointee.padding == 0)

    return vt_wyhash(UnsafeRawPointer(material), MemoryLayout<b3SurfaceMaterial>.stride)
}

/// compound.c's `b3CompareMaterials`.
private func b3CompareMaterials(_ mat1: UnsafePointer<b3SurfaceMaterial>, _ mat2: UnsafePointer<b3SurfaceMaterial>) -> Bool {
    B3_ASSERT(mat1.pointee.padding == 0 && mat2.pointee.padding == 0)

    if mat1 == mat2 {
        return true
    }

    return b3BytesEqual(mat1, mat2, MemoryLayout<b3SurfaceMaterial>.stride)
}

/// compound.c's `b3MaterialMap`: materials keyed by content.
private enum b3MaterialMapTraits: b3HashMapTraits {
    typealias Key = UnsafePointer<b3SurfaceMaterial>
    typealias Value = Int32

    @inline(__always)
    static func hash(_ key: UnsafePointer<b3SurfaceMaterial>) -> UInt64 {
        b3HashMaterial(key)
    }

    @inline(__always)
    static func compare(_ key1: UnsafePointer<b3SurfaceMaterial>, _ key2: UnsafePointer<b3SurfaceMaterial>) -> Bool {
        b3CompareMaterials(key1, key2)
    }
}

/// The address of a definition's `material`, its last field, as C's
/// `&def->material`.
@inline(__always)
private func b3DefMaterial<T>(_ def: UnsafePointer<T>) -> UnsafePointer<b3SurfaceMaterial> {
    (UnsafeRawPointer(def) + (MemoryLayout<T>.size - MemoryLayout<b3SurfaceMaterial>.size)).assumingMemoryBound(to: b3SurfaceMaterial.self)
}

/// `b3AllocZero` of `count` elements.
@inline(__always)
private func b3CompoundAllocZero<T>(_ type: T.Type, _ count: Int32) -> UnsafeMutablePointer<T>? {
    b3AllocZero(Int(count) * MemoryLayout<T>.stride)?.bindMemory(to: T.self, capacity: Int(count))
}

/// `b3Free` of `count` elements.
@inline(__always)
private func b3CompoundFree<T>(_ mem: UnsafeMutablePointer<T>?, _ type: T.Type, _ count: Int32) {
    b3Free(UnsafeMutableRawPointer(mem), Int(count) * MemoryLayout<T>.stride)
}

// MARK: Create and destroy

/// Create a compound shape. All input data in the definition is cloned into the resulting compound.
public func b3CreateCompound(_ def: b3CompoundDef) -> UnsafeMutablePointer<b3CompoundData>? {
    let convexCount = def.capsuleCount + def.hullCount + def.sphereCount
    let shapeCount = convexCount + def.meshCount

    if shapeCount >= B3_MAX_CHILD_SHAPES {
        B3_ASSERT(false)
        return nil
    }

    var tree = b3DynamicTree_Create(shapeCount)

    var childIndex: Int32 = 0

    // Instances
    let capsuleCount = def.capsuleCount
    let capsuleInstances = b3CompoundAllocZero(b3CompoundCapsule.self, capsuleCount)
    let hullCount = def.hullCount
    let hullInstances = b3CompoundAllocZero(b3HullInstance.self, hullCount)
    let meshCount = def.meshCount
    let meshInstances = b3CompoundAllocZero(b3MeshInstance.self, meshCount)
    let sphereCount = def.sphereCount
    let sphereInstances = b3CompoundAllocZero(b3CompoundSphere.self, sphereCount)

    // Determine material capacity.
    var materialCapacity = convexCount
    for i in 0 ..< Int(max(def.meshCount, 0)) {
        B3_ASSERT(def.meshes![i].materialCount > 0)
        materialCapacity += def.meshes![i].materialCount
    }

    // Material map for convex material sharing. Mesh materials are not shared for simplicity.
    var materialMap = b3HashMap<b3MaterialMapTraits>()
    _ = materialMap.reserve(Int(materialCapacity))
    let materials = b3CompoundAllocZero(b3SurfaceMaterial.self, materialCapacity)
    var materialCount: Int32 = 0

    let meshMaterialTotal = materialCapacity - convexCount
    let meshMaterialStaging = b3CompoundAllocZero(UInt16.self, meshMaterialTotal)
    var meshMaterialCursor: Int32 = 0

    /// Looks for an existing material and returns its shared index, adding it if new.
    func b3ShareMaterial(_ material: UnsafePointer<b3SurfaceMaterial>) -> Int32 {
        // Look for an existing material.
        let materialItr = materialMap.getOrInsert(material, materialCount)

        // Get the shared material index.
        let materialIndex = materialMap.value(materialItr)

        // Is this a new material?
        if materialIndex == materialCount {
            materials![Int(materialIndex)] = material.pointee
            materialCount += 1
        }

        return materialIndex
    }

    for i in 0 ..< Int(max(def.capsuleCount, 0)) {
        let capsuleDef = UnsafePointer(def.capsules! + i)
        capsuleInstances![i].capsule = capsuleDef.pointee.capsule

        // Look for an existing material and get the shared material index.
        let materialIndex = b3ShareMaterial(b3DefMaterial(capsuleDef))
        capsuleInstances![i].materialIndex = UInt16(truncatingIfNeeded: materialIndex)

        let aabb = b3ComputeCapsuleAABB(capsuleDef.pointee.capsule, b3Transform_identity)
        _ = b3DynamicTree_CreateProxy(&tree, aabb, ~0, UInt64(bitPattern: Int64(childIndex)))
        childIndex += 1
    }

    // Hulls
    let sharedHulls = b3CompoundAllocZero(b3SharedHull.self, hullCount)
    var sharedHullCount: Int32 = 0

    if hullCount > 0 {
        var hullMap = b3HashMap<b3HullMapTraits>()
        _ = hullMap.reserve(Int(hullCount))

        for i in 0 ..< Int(hullCount) {
            let hullDef = UnsafePointer(def.hulls! + i)
            let hull = hullDef.pointee.hull!
            let aabb = b3ComputeHullAABB(hull, hullDef.pointee.transform)
            _ = b3DynamicTree_CreateProxy(&tree, aabb, ~0, UInt64(bitPattern: Int64(childIndex)))
            childIndex += 1

            // Look for an existing material and get the shared material index.
            let materialIndex = b3ShareMaterial(b3DefMaterial(hullDef))
            hullInstances![i].materialIndex = UInt16(truncatingIfNeeded: materialIndex)

            hullInstances![i].transform = hullDef.pointee.transform

            // Look for an existing matching hull
            let itr = hullMap.getOrInsert(hull, sharedHullCount)

            // Get the unique index for this hull
            let sharedHullIndex = hullMap.value(itr)

            // The offset isn't known yet, so store the index of the shared hull
            hullInstances![i].hullOffset = UInt32(bitPattern: sharedHullIndex)

            // Is this a new hull?
            if sharedHullIndex == sharedHullCount {
                // Create a shared hull. The offset is determined below.
                sharedHulls![Int(sharedHullIndex)].hull = hull
                sharedHulls![Int(sharedHullIndex)].hullOffset = B3_NULL_INDEX
                sharedHullCount += 1
            }
        }

        hullMap.cleanup()
    }

    // Meshes
    let sharedMeshes = b3CompoundAllocZero(b3SharedMesh.self, meshCount)
    var sharedMeshCount: Int32 = 0

    if meshCount > 0 {
        var meshMap = b3HashMap<b3MeshMapTraits>()
        _ = meshMap.reserve(Int(meshCount))

        for i in 0 ..< Int(meshCount) {
            let meshDef = UnsafePointer(def.meshes! + i)

            let meshData = meshDef.pointee.meshData!
            let aabb = b3ComputeMeshAABB(meshData, meshDef.pointee.transform, meshDef.pointee.scale)
            _ = b3DynamicTree_CreateProxy(&tree, aabb, ~0, UInt64(bitPattern: Int64(childIndex)))
            childIndex += 1

            // No effort to share mesh materials. It would be easier to do if the number of materials was limited.
            B3_ASSERT(meshData.pointee.materialCount == meshDef.pointee.materialCount)

            let meshMaterialStart = meshMaterialCursor

            for j in 0 ..< Int(max(meshDef.pointee.materialCount, 0)) {
                // Look for an existing material and get the shared material index.
                let materialIndex = b3ShareMaterial(meshDef.pointee.materials! + j)
                meshMaterialStaging![Int(meshMaterialCursor)] = UInt16(truncatingIfNeeded: materialIndex)
                meshMaterialCursor += 1
            }

            // Look for an existing matching mesh.
            let itr = meshMap.getOrInsert(meshData, sharedMeshCount)

            // Get the shared mesh index.
            let sharedMeshIndex = meshMap.value(itr)

            // Create mesh instance.
            meshInstances![i].transform = meshDef.pointee.transform
            meshInstances![i].scale = meshDef.pointee.scale

            meshInstances![i].materialOffset = UInt32(bitPattern: meshMaterialStart)
            meshInstances![i].materialCount = UInt32(bitPattern: meshDef.pointee.materialCount)

            // The offset isn't known yet, so store the index of the shared mesh.
            meshInstances![i].meshOffset = UInt32(bitPattern: sharedMeshIndex)

            // Is this a new mesh?
            if sharedMeshIndex == sharedMeshCount {
                // Create a shared mesh. The offset is determined below.
                sharedMeshes![Int(sharedMeshIndex)].meshData = meshData
                sharedMeshes![Int(sharedMeshIndex)].meshOffset = B3_NULL_INDEX
                sharedMeshCount += 1
            }
        }

        meshMap.cleanup()
    }

    // Spheres
    for i in 0 ..< Int(max(def.sphereCount, 0)) {
        let sphereDef = UnsafePointer(def.spheres! + i)
        sphereInstances![i].sphere = sphereDef.pointee.sphere

        // Look for an existing material and get the shared material index.
        let materialIndex = b3ShareMaterial(b3DefMaterial(sphereDef))
        sphereInstances![i].materialIndex = UInt16(truncatingIfNeeded: materialIndex)

        let aabb = b3ComputeSphereAABB(sphereDef.pointee.sphere, b3Transform_identity)
        _ = b3DynamicTree_CreateProxy(&tree, aabb, ~0, UInt64(bitPattern: Int64(childIndex)))
        childIndex += 1
    }

    B3_ASSERT(materialCount <= materialCapacity)
    B3_ASSERT(materialCount <= Int32(UInt16.max))
    B3_ASSERT(tree.proxyCount > 0)

    b3DynamicTree_Rebuild(&tree, true)

    // Tree nodes. The rebuild is dense, so only the live nodes travel.
    var byteCount = b3AlignUp8(MemoryLayout<b3CompoundData>.stride)
    let nodeOffset = byteCount
    byteCount += b3AlignUp8(Int(tree.nodeEnd) * MemoryLayout<b3TreeNode>.stride)
    let materialOffset = byteCount
    byteCount += b3AlignUp8(Int(materialCount) * MemoryLayout<b3SurfaceMaterial>.stride)
    let capsuleOffset = byteCount
    byteCount += b3AlignUp8(Int(def.capsuleCount) * MemoryLayout<b3CompoundCapsule>.stride)

    // Hull data layout has another level of indirection to allow for tight data packing
    // 1. hull instance array : hull count array of b3HullInstance with individual hull transforms and offsets
    // 2. heterogeneous array of shared hull data : each shared hull can have a different byte count, so direct indexing is not
    // possible
    let hullArrayOffset = byteCount

    // Array of hull instances
    byteCount += b3AlignUp8(Int(hullCount) * MemoryLayout<b3HullInstance>.stride)

    // Packed shared hull blobs
    for i in 0 ..< Int(sharedHullCount) {
        sharedHulls![i].hullOffset = Int32(truncatingIfNeeded: byteCount)
        byteCount += b3AlignUp8(Int(sharedHulls![i].hull!.pointee.byteCount))
    }

    // Mesh data layout has another level of indirection to allow for tight data packing
    // 1. mesh instance array : mesh count array of b3MeshInstance with individual mesh transform, scale, and offset
    // 2. heterogeneous array of shared mesh data : each shared mesh can have a different byte count, so direct indexing is not
    // possible
    let meshArrayOffset = byteCount

    // Array of mesh instances
    byteCount += b3AlignUp8(Int(meshCount) * MemoryLayout<b3MeshInstance>.stride)

    let meshMaterialMapOffset = byteCount
    byteCount += b3AlignUp8(Int(meshMaterialTotal) * MemoryLayout<UInt16>.stride)

    // Packed shared mesh blobs
    for i in 0 ..< Int(sharedMeshCount) {
        sharedMeshes![i].meshOffset = Int32(truncatingIfNeeded: byteCount)
        byteCount += b3AlignUp8(Int(sharedMeshes![i].meshData!.pointee.byteCount))
    }

    let sphereOffset = byteCount
    byteCount += b3AlignUp8(Int(def.sphereCount) * MemoryLayout<b3CompoundSphere>.stride)

    let base = b3Alloc(byteCount)!
    base.initializeMemory(as: UInt8.self, repeating: 0, count: byteCount)
    let compound = base.bindMemory(to: b3CompoundData.self, capacity: 1)

    compound.pointee.version = B3_COMPOUND_VERSION
    compound.pointee.byteCount = Int32(truncatingIfNeeded: byteCount)
    compound.pointee.nodeOffset = Int32(truncatingIfNeeded: nodeOffset)
    compound.pointee.bounds = b3DynamicTree_GetRootBounds(tree)
    compound.pointee.treeHeight = b3DynamicTree_GetHeight(tree)
    compound.pointee.nodeCount = tree.nodeEnd
    compound.pointee.materialOffset = Int32(truncatingIfNeeded: materialOffset)
    compound.pointee.materialCount = materialCount
    compound.pointee.capsuleOffset = Int32(truncatingIfNeeded: capsuleOffset)
    compound.pointee.capsuleCount = capsuleCount
    compound.pointee.hullOffset = Int32(truncatingIfNeeded: hullArrayOffset)
    compound.pointee.hullCount = hullCount
    compound.pointee.meshOffset = Int32(truncatingIfNeeded: meshArrayOffset)
    compound.pointee.meshCount = meshCount
    compound.pointee.sphereOffset = Int32(truncatingIfNeeded: sphereOffset)
    compound.pointee.sphereCount = sphereCount

    // Tree nodes
    if tree.nodeEnd > 0 {
        (base + nodeOffset).copyMemory(from: tree.nodes!, byteCount: Int(tree.nodeEnd) * MemoryLayout<b3TreeNode>.stride)
    }

    // Materials
    B3_ASSERT(materialCount > 0)
    if let materials, materialCount > 0 {
        (base + materialOffset).copyMemory(from: materials, byteCount: Int(materialCount) * MemoryLayout<b3SurfaceMaterial>.stride)
    }

    // Capsules
    if def.capsuleCount > 0 {
        B3_ASSERT(compound.pointee.capsuleOffset > 0)
        (base + capsuleOffset).copyMemory(from: capsuleInstances!, byteCount: Int(capsuleCount) * MemoryLayout<b3CompoundCapsule>.stride)
    }

    // Hulls
    for i in 0 ..< Int(max(hullCount, 0)) {
        // Fix up offsets
        let sharedIndex = Int32(bitPattern: hullInstances![i].hullOffset)
        B3_ASSERT(0 <= sharedIndex && sharedIndex < sharedHullCount)
        hullInstances![i].hullOffset = UInt32(bitPattern: sharedHulls![Int(sharedIndex)].hullOffset)
    }

    if hullCount > 0 {
        (base + hullArrayOffset).copyMemory(from: hullInstances!, byteCount: Int(hullCount) * MemoryLayout<b3HullInstance>.stride)
    }

    for i in 0 ..< Int(sharedHullCount) {
        let offset = Int(sharedHulls![i].hullOffset)
        let hull = sharedHulls![i].hull!
        (base + offset).copyMemory(from: hull, byteCount: Int(hull.pointee.byteCount))
    }

    compound.pointee.sharedHullCount = sharedHullCount

    // Meshes
    for i in 0 ..< Int(max(meshCount, 0)) {
        // Fix up offsets
        let sharedIndex = Int32(bitPattern: meshInstances![i].meshOffset)
        B3_ASSERT(0 <= sharedIndex && sharedIndex < sharedMeshCount)
        meshInstances![i].meshOffset = UInt32(bitPattern: sharedMeshes![Int(sharedIndex)].meshOffset)

        let materialStart = meshInstances![i].materialOffset
        meshInstances![i].materialOffset = UInt32(truncatingIfNeeded: meshMaterialMapOffset) &+ materialStart &* UInt32(MemoryLayout<UInt16>.stride)
    }

    if meshCount > 0 {
        (base + meshArrayOffset).copyMemory(from: meshInstances!, byteCount: Int(meshCount) * MemoryLayout<b3MeshInstance>.stride)
    }

    if meshMaterialTotal > 0 {
        (base + meshMaterialMapOffset).copyMemory(from: meshMaterialStaging!, byteCount: Int(meshMaterialTotal) * MemoryLayout<UInt16>.stride)
    }

    for i in 0 ..< Int(sharedMeshCount) {
        let offset = Int(sharedMeshes![i].meshOffset)
        let meshData = sharedMeshes![i].meshData!
        (base + offset).copyMemory(from: meshData, byteCount: Int(meshData.pointee.byteCount))
    }

    compound.pointee.sharedMeshCount = sharedMeshCount

    // Spheres
    if def.sphereCount > 0 {
        B3_ASSERT(compound.pointee.sphereOffset > 0)
        (base + sphereOffset).copyMemory(from: sphereInstances!, byteCount: Int(sphereCount) * MemoryLayout<b3CompoundSphere>.stride)
    }

    materialMap.cleanup()
    b3CompoundFree(sharedHulls, b3SharedHull.self, hullCount)
    b3CompoundFree(sharedMeshes, b3SharedMesh.self, meshCount)
    b3CompoundFree(capsuleInstances, b3CompoundCapsule.self, capsuleCount)
    b3CompoundFree(hullInstances, b3HullInstance.self, hullCount)
    b3CompoundFree(meshInstances, b3MeshInstance.self, meshCount)
    b3CompoundFree(sphereInstances, b3CompoundSphere.self, sphereCount)
    b3CompoundFree(materials, b3SurfaceMaterial.self, materialCapacity)
    b3CompoundFree(meshMaterialStaging, UInt16.self, meshMaterialTotal)
    b3DynamicTree_Destroy(&tree)

    return compound
}

/// Destroy a compound shape.
public func b3DestroyCompound(_ compound: UnsafeMutablePointer<b3CompoundData>) {
    b3Free(compound, Int(compound.pointee.byteCount))
}

/// Cast serialized bytes into a compound and validate. Returns nil if invalid.
public func b3ValidateCompound(_ bytes: UnsafePointer<UInt8>?, _ byteCount: Int32) -> UnsafePointer<b3CompoundData>? {
    guard let bytes, byteCount >= Int32(MemoryLayout<b3CompoundData>.stride) else {
        return nil
    }

    let compound = UnsafeRawPointer(bytes).assumingMemoryBound(to: b3CompoundData.self)
    if compound.pointee.version != B3_COMPOUND_VERSION {
        return nil
    }

    if compound.pointee.byteCount != byteCount {
        return nil
    }

    if compound.pointee.nodeOffset < Int32(MemoryLayout<b3CompoundData>.stride) || (compound.pointee.nodeOffset & 7) != 0 {
        return nil
    }

    if compound.pointee.nodeCount < 2 {
        return nil
    }

    let nodeEnd = Int64(compound.pointee.nodeOffset) + Int64(compound.pointee.nodeCount) * Int64(MemoryLayout<b3TreeNode>.stride)
    if nodeEnd > Int64(byteCount) {
        return nil
    }

    return compound
}

// MARK: Queries

/// Compute the bounding box of a transformed compound.
public func b3ComputeCompoundAABB(_ shape: UnsafePointer<b3CompoundData>, _ transform: b3Transform) -> b3AABB {
    b3AABB_Transform(transform, shape.pointee.bounds)
}

/// Does a shape proxy overlap the compound? This is dealing with multiple
/// transforms: the compound shape transform and the compound child shape
/// transforms.
public func b3OverlapCompound(_ shape: UnsafePointer<b3CompoundData>, _ shapeTransform: b3Transform, _ proxy: b3ShapeProxy) -> Bool {
    B3_ASSERT(0 < proxy.count && proxy.count <= B3_MAX_SHAPE_CAST_POINTS)

    // Use local proxy.
    return withUnsafeTemporaryAllocation(of: b3Vec3.self, capacity: Int(B3_MAX_SHAPE_CAST_POINTS)) { buffer in
        // proxy in the compound frame
        let localProxy = b3MakeLocalProxy(proxy, shapeTransform, buffer.baseAddress!)
        var result = false

        let aabb = b3ComputeProxyAABB(localProxy)

        // This query must be in the compound frame.
        let view = b3GetCompoundTreeView(shape)
        _ = b3TreeView_Query(view, aabb, ~0, false) { _, userData in
            let childIndex = Int32(truncatingIfNeeded: userData)
            let child = b3GetCompoundChild(shape, childIndex)

            var overlap = false
            switch child.type {
            case b3_capsuleShape:
                overlap = b3OverlapCapsule(child.capsule, child.transform, localProxy)

            case b3_hullShape:
                overlap = b3OverlapHull(child.hull!, child.transform, localProxy)

            case b3_meshShape:
                overlap = b3OverlapMesh(child.mesh, child.transform, localProxy)

            case b3_sphereShape:
                overlap = b3OverlapSphere(child.sphere, child.transform, localProxy)

            default:
                B3_ASSERT(false)
            }

            if overlap {
                // Done
                result = true
                return false
            }

            // Continue the query if there is no overlap
            return true
        }

        return result
    }
}

/// Ray cast versus a compound in its local space.
public func b3RayCastCompound(_ shape: UnsafePointer<b3CompoundData>, _ input: b3RayCastInput) -> b3CastOutput {
    var result = b3CastOutput()

    let view = b3GetCompoundTreeView(shape)
    _ = b3TreeView_RayCast(view, input, ~0, false) { input, _, userData in
        let childIndex = Int32(truncatingIfNeeded: userData)

        let child = b3GetCompoundChild(shape, childIndex)

        // Get the input in child local space.
        var localInput = input
        localInput.origin = b3InvTransformPoint(child.transform, input.origin)
        localInput.translation = b3InvRotateVector(child.transform.q, input.translation)

        var output = b3CastOutput()

        switch child.type {
        case b3_capsuleShape:
            output = b3RayCastCapsule(child.capsule, localInput)
            output.materialIndex = Int32(child.materialIndices![0])

        case b3_hullShape:
            output = b3RayCastHull(child.hull!, localInput)
            output.materialIndex = Int32(child.materialIndices![0])

        case b3_meshShape:
            output = b3RayCastMesh(child.mesh, localInput)
            B3_ASSERT(0 <= output.materialIndex && output.materialIndex < child.materialCount)
            output.materialIndex = Int32(child.materialIndices![Int(output.materialIndex)])

        case b3_sphereShape:
            output = b3RayCastSphere(child.sphere, localInput)
            output.materialIndex = Int32(child.materialIndices![0])

        default:
            B3_ASSERT(false)
        }

        if output.hit {
            output.point = b3TransformPoint(child.transform, output.point)
            output.normal = b3RotateVector(child.transform.q, output.normal)
            output.childIndex = childIndex
            result = output
            return output.fraction
        }

        return input.maxFraction
    }
    return result
}

/// Shape cast versus a compound in its local space.
public func b3ShapeCastCompound(_ shape: UnsafePointer<b3CompoundData>, _ input: b3ShapeCastInput) -> b3CastOutput {
    var result = b3CastOutput()

    if input.proxy.count == 0 {
        return result
    }

    // origin of the shape cast, the box cast callback only carries the advancing fraction
    let shapeInput = input

    // The compound tree is in the compound local frame, so the proxy box needs no origin offset
    let box = b3MakeAABB(input.proxy.points!, input.proxy.count, input.proxy.radius)
    let treeInput = b3BoxCastInput(box: box, translation: input.translation, maxFraction: input.maxFraction)
    let view = b3GetCompoundTreeView(shape)

    withUnsafeTemporaryAllocation(of: b3Vec3.self, capacity: Int(B3_MAX_SHAPE_CAST_POINTS)) { buffer in
        let localPoints = buffer.baseAddress!

        _ = b3TreeView_BoxCast(view, treeInput, ~0, false) { input, _, userData in
            let childIndex = Int32(truncatingIfNeeded: userData)

            let child = b3GetCompoundChild(shape, childIndex)

            // Get the input in the child local space.
            var localInput = b3ShapeCastInput()
            localInput.proxy = b3MakeLocalProxy(shapeInput.proxy, child.transform, localPoints)
            localInput.translation = b3InvRotateVector(child.transform.q, shapeInput.translation)
            localInput.maxFraction = input.maxFraction
            localInput.canEncroach = shapeInput.canEncroach

            var output = b3CastOutput()

            switch child.type {
            case b3_capsuleShape:
                output = b3ShapeCastCapsule(child.capsule, localInput)
                output.materialIndex = Int32(child.materialIndices![0])

            case b3_hullShape:
                output = b3ShapeCastHull(child.hull!, localInput)
                output.materialIndex = Int32(child.materialIndices![0])

            case b3_meshShape:
                output = b3ShapeCastMesh(child.mesh, localInput)
                B3_ASSERT(0 <= output.materialIndex && output.materialIndex < child.materialCount)
                output.materialIndex = Int32(child.materialIndices![Int(output.materialIndex)])

            case b3_sphereShape:
                output = b3ShapeCastSphere(child.sphere, localInput)
                output.materialIndex = Int32(child.materialIndices![0])

            default:
                B3_ASSERT(false)
            }

            if output.hit {
                output.point = b3TransformPoint(child.transform, output.point)
                output.normal = b3RotateVector(child.transform.q, output.normal)
                output.childIndex = childIndex
                result = output
                return output.fraction
            }

            return input.maxFraction
        }
    }
    return result
}

/// Query a compound shape for children that overlap an AABB.
public func b3QueryCompound(_ compound: UnsafePointer<b3CompoundData>, _ aabb: b3AABB, _ fcn: b3CompoundQueryFcn) {
    let view = b3GetCompoundTreeView(compound)
    _ = b3TreeView_Query(view, aabb, B3_DEFAULT_MASK_BITS, false) { _, userData in
        fcn(compound, Int32(truncatingIfNeeded: userData))
    }
}

/// Transforms a sweep for a compound child shape: xf = xfP * xfC.
func b3MakeCompoundChildSweep(_ compoundTransform: b3Transform, _ childTransform: b3Transform) -> b3Sweep {
    let xf = b3MulTransforms(compoundTransform, childTransform)
    return b3Sweep(localCenter: b3Vec3_zero, c1: xf.p, c2: xf.p, q1: xf.q, q2: xf.q)
}

/// Writes the mover's planes against the compound's children to `planes`,
/// up to `capacity`, and returns the count.
func b3CollideMoverAndCompound(
    _ planes: UnsafeMutablePointer<b3PlaneResult>, _ capacity: Int32, _ shape: UnsafePointer<b3CompoundData>, _ mover: b3Capsule
) -> Int32 {
    let planeCapacity = capacity
    var totalCount: Int32 = 0

    var aabb = b3AABB()
    aabb.lowerBound = b3Min(mover.center1, mover.center2)
    aabb.upperBound = b3Max(mover.center1, mover.center2)
    let r = b3Vec3(x: mover.radius, y: mover.radius, z: mover.radius)
    aabb.lowerBound = b3Sub(aabb.lowerBound, r)
    aabb.upperBound = b3Add(aabb.upperBound, r)

    let view = b3GetCompoundTreeView(shape)
    _ = b3TreeView_Query(view, aabb, ~0, false) { _, userData in
        let childIndex = Int32(truncatingIfNeeded: userData)
        let child = b3GetCompoundChild(shape, childIndex)

        // Transform mover to child space
        var localMover = b3Capsule()
        localMover.center1 = b3InvTransformPoint(child.transform, mover.center1)
        localMover.center2 = b3InvTransformPoint(child.transform, mover.center2)
        localMover.radius = mover.radius

        let capacity = planeCapacity - totalCount
        B3_ASSERT(capacity > 0)

        let childPlanes = planes + Int(totalCount)
        var planeCount: Int32 = 0

        switch child.type {
        case b3_capsuleShape:
            planeCount = b3CollideMoverAndCapsule(&childPlanes.pointee, child.capsule, localMover)

        case b3_hullShape:
            planeCount = b3CollideMoverAndHull(&childPlanes.pointee, child.hull!, localMover)

        case b3_meshShape:
            planeCount = b3CollideMoverAndMesh(childPlanes, capacity, child.mesh, localMover)

        case b3_sphereShape:
            planeCount = b3CollideMoverAndSphere(&childPlanes.pointee, child.sphere, localMover)

        default:
            B3_ASSERT(false)
        }

        // Transform results back to shape space
        for i in 0 ..< Int(planeCount) {
            childPlanes[i].plane.normal = b3RotateVector(child.transform.q, childPlanes[i].plane.normal)
            childPlanes[i].point = b3TransformPoint(child.transform, childPlanes[i].point)

            childPlanes[i].childIndex = childIndex
            B3_ASSERT(0 <= childPlanes[i].materialIndex && childPlanes[i].materialIndex < child.materialCount)
            childPlanes[i].materialIndex = Int32(child.materialIndices![Int(childPlanes[i].materialIndex)])
        }

        totalCount += planeCount

        // Continue query while there is room for more planes
        return totalCount < planeCapacity
    }

    return totalCount
}
