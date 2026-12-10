//
//  WorldShapeTypes.swift
//  Physics3D
//
//  The static inline functions of Box3D's shape.h that need the world:
//  `b3GetShapeMaterials`, which hands out a pointer into the shape, and
//  `b3ShouldQueryCollide`, which takes the world's `b3QueryFilter`. The
//  filters C passes by `const` pointer are values here, as
//  `b3ShouldShapesCollide` takes them.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  shape.h's types (`b3Shape`, `b3ShapeFlags`) are in ShapeTypes.swift and
//  match C's; `b3ShapeExtent` is in MathInternal.swift; its other inlines
//  are in ShapeInlines.swift and HeightFieldTypes.swift.
//

/// A single material shape keeps its material inline. Multi material meshes and compounds own a heap
/// array. Reach the materials the same way for both: a single material shape presents its inline
/// material as a one element array. Do not cache the pointer, the shapes array can move.
@inline(__always)
func b3GetShapeMaterials(_ shape: UnsafePointer<b3Shape>) -> UnsafeMutablePointer<b3SurfaceMaterial> {
    if let materials = shape.pointee.materials {
        return materials
    }
    return b3Address(of: &UnsafeMutablePointer(mutating: shape).pointee.material)
}

@inline(__always)
func b3ShouldQueryCollide(_ shapeFilter: b3Filter, _ queryFilter: b3QueryFilter) -> Bool {
    (shapeFilter.categoryBits & queryFilter.maskBits) != 0 && (shapeFilter.maskBits & queryFilter.categoryBits) != 0
}
