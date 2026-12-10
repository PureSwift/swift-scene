//
//  ShapeInlines.swift
//  Physics3D
//
//  The static inline functions of Box3D's shape.h that collision needs.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  Not ported yet: `b3GetShapeMaterials`, which hands out a pointer into the
//  shape and is for the world's contacts, and `b3ShouldQueryCollide`, which
//  needs the world's `b3QueryFilter`. `b3GetHeightFieldTriangleCount` is in
//  HeightFieldTypes.swift.
//

// Making this inline made the tree benchmarks faster.
@inline(__always)
func b3GetMeshTriangle(_ mesh: b3Mesh, _ triangleIndex: Int32) -> b3Triangle {
    B3_ASSERT(0 <= triangleIndex && triangleIndex < mesh.data!.pointee.triangleCount)

    let triangles = b3GetMeshTriangles(mesh.data!)!
    let vertices = b3GetMeshVertices(mesh.data!)!

    var result = b3Triangle()
    let triangle = triangles[Int(triangleIndex)]

    let scale = mesh.scale

    result.vertices[0] = b3Mul(scale, vertices[Int(triangle.index1)])
    result.i1 = triangle.index1

    if scale.x * scale.y * scale.z < 0.0 {
        result.vertices[1] = b3Mul(scale, vertices[Int(triangle.index3)])
        result.vertices[2] = b3Mul(scale, vertices[Int(triangle.index2)])

        result.i2 = triangle.index3
        result.i3 = triangle.index2
    } else {
        result.vertices[1] = b3Mul(scale, vertices[Int(triangle.index2)])
        result.vertices[2] = b3Mul(scale, vertices[Int(triangle.index3)])

        result.i2 = triangle.index2
        result.i3 = triangle.index3
    }

    return result
}

// Returns false if edge is isolated.
@inline(__always)
func b3GetNeighborNormal(_ shape: b3Shape, _ triangleIndex: Int32, _ edgeIndex: Int32, _ normal: inout b3Vec3) -> Bool {
    if shape.type == b3_meshShape {
        return b3GetMeshNeighborNormal(shape.mesh, triangleIndex, edgeIndex, &normal)
    }

    B3_ASSERT(shape.type == b3_heightShape)
    return b3GetHeightFieldNeighborNormal(shape.heightField!, triangleIndex, edgeIndex, &normal)
}

@inline(__always)
func b3IsConvexVertex(_ shape: b3Shape, _ triangleIndex: Int32, _ vertexIndex: Int32) -> Bool {
    if shape.type == b3_meshShape {
        let flags = b3GetMeshVertexFlag(shape.mesh, triangleIndex, vertexIndex)
        return (flags & Int32(bitPattern: b3_flatVertex.rawValue | b3_concaveVertex.rawValue)) == 0
    }

    B3_ASSERT(shape.type == b3_heightShape)
    return b3IsHeightFieldVertexConvex(shape.heightField!, triangleIndex, vertexIndex)
}

@inline(__always)
func b3ShouldShapesCollide(_ filterA: b3Filter, _ filterB: b3Filter) -> Bool {
    if filterA.groupIndex == filterB.groupIndex && filterA.groupIndex != 0 {
        return filterA.groupIndex > 0
    }

    return (filterA.maskBits & filterB.categoryBits) != 0 && (filterA.categoryBits & filterB.maskBits) != 0
}

@inline(__always)
func b3IsConvex(_ type: b3ShapeType) -> Bool {
    type == b3_sphereShape || type == b3_capsuleShape || type == b3_hullShape
}
