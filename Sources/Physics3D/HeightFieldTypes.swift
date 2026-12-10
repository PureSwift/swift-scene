//
//  HeightFieldTypes.swift
//  Physics3D
//
//  The height field types of Box3D's types.h, its inline accessors from
//  collision.h and the inline triangle count from shape.h, laid out as C
//  lays them out, field for field. SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  A height field is one variable-size blob, like a hull: a
//  `b3HeightFieldData` header and the arrays its byte offsets lead to, read
//  through `UnsafePointer<b3HeightFieldData>` as C reads it.
//

/// Data used to create a height field. No pointers are held to this data.
public struct b3HeightFieldDef {
    /// Grid point heights
    /// count = countX * countZ
    public var heights: UnsafeMutablePointer<Float>?
    /// Grid cell material
    /// A value of 0xFF is reserved for holes
    /// count = (countX - 1) * (countZ - 1)
    public var materialIndices: UnsafeMutablePointer<UInt8>?
    /// The height field scale. All components must be positive values.
    public var scale: b3Vec3
    /// The number of grid lines along the x-axis.
    public var countX: Int32
    /// The number of grid lines along the z-axis.
    public var countZ: Int32
    /// Global minimum and maximum heights used for quantization. This is important
    /// if you want height fields to be placed next to each other and line up exactly.
    /// In that case, both height fields should use the same minimum and maximum heights.
    /// All height values are clamped to this range.
    /// These values are in unscaled space.
    public var globalMinimumHeight: Float
    /// The maximum.
    public var globalMaximumHeight: Float
    /// Use clock-wise winding. This effectively inverts the height-field along the y-axis.
    public var clockwiseWinding: Bool

    @inline(__always)
    public init(heights: UnsafeMutablePointer<Float>? = nil, materialIndices: UnsafeMutablePointer<UInt8>? = nil, scale: b3Vec3 = b3Vec3(), countX: Int32 = 0, countZ: Int32 = 0, globalMinimumHeight: Float = 0, globalMaximumHeight: Float = 0, clockwiseWinding: Bool = false) {
        self.heights = heights
        self.materialIndices = materialIndices
        self.scale = scale
        self.countX = countX
        self.countZ = countZ
        self.globalMinimumHeight = globalMinimumHeight
        self.globalMaximumHeight = globalMaximumHeight
        self.clockwiseWinding = clockwiseWinding
    }
}

/// This material index is used to designate holes in a height field.
public let B3_HEIGHT_FIELD_HOLE: UInt8 = 0xFF

/// 64-bit height-field version. Useful for validating serialized data.
public let B3_HEIGHT_FIELD_VERSION: UInt64 = 0x5A69_A297_D7AC_E1CD

/// A height field with compressed storage.
/// @note This data structure has data hanging off the end and cannot be directly copied:
/// use it through `UnsafePointer<b3HeightFieldData>`, and its arrays through the
/// `b3GetHeightField*` accessors.
public struct b3HeightFieldData: Sendable {
    /// Version must be first and match B3_HEIGHT_FIELD_VERSION
    public var version: UInt64
    /// Hash of this height field (this field is zero when the hash is computed).
    public var hash: UInt64
    /// The total number of bytes for this height field.
    public var byteCount: Int32
    /// The local axis-aligned bounding box.
    public var aabb: b3AABB
    /// The minimum y value.
    public var minHeight: Float
    /// The maximum y value
    public var maxHeight: Float
    /// The quantization scale.
    public var heightScale: Float
    /// The overall scale.
    public var scale: b3Vec3
    /// The number of grid columns along the local x-axis.
    public var columnCount: Int32
    /// The number of grid rows along the local z-axis.
    public var rowCount: Int32
    /// Offset of the compressed height array in bytes from the struct address.
    /// uint16_t, one per grid point.
    public var heightsOffset: Int32
    /// Offset of the material index array in bytes from the struct address.
    /// uint8_t, one per cell.
    public var materialOffset: Int32
    /// Offset of the flag array in bytes from the struct address.
    /// uint8_t, one per triangle.
    public var flagsOffset: Int32
    /// Offset to the vertex ghost collision flag. Array of bits.
    public var vertexFlagOffset: Int32
    /// Triangle winding.
    public var clockwise: UInt8
    /// Explicit padding.
    public var padding: FixedArray3<UInt8>

    @inline(__always)
    public init(version: UInt64 = 0, hash: UInt64 = 0, byteCount: Int32 = 0, aabb: b3AABB = b3AABB(), minHeight: Float = 0, maxHeight: Float = 0, heightScale: Float = 0, scale: b3Vec3 = b3Vec3(), columnCount: Int32 = 0, rowCount: Int32 = 0, heightsOffset: Int32 = 0, materialOffset: Int32 = 0, flagsOffset: Int32 = 0, vertexFlagOffset: Int32 = 0, clockwise: UInt8 = 0, padding: FixedArray3<UInt8> = FixedArray3(repeating: 0)) {
        self.version = version
        self.hash = hash
        self.byteCount = byteCount
        self.aabb = aabb
        self.minHeight = minHeight
        self.maxHeight = maxHeight
        self.heightScale = heightScale
        self.scale = scale
        self.columnCount = columnCount
        self.rowCount = rowCount
        self.heightsOffset = heightsOffset
        self.materialOffset = materialOffset
        self.flagsOffset = flagsOffset
        self.vertexFlagOffset = vertexFlagOffset
        self.clockwise = clockwise
        self.padding = padding
    }
}

/// Get read only compressed heights. One uint16_t per grid point.
@inline(__always)
public func b3GetHeightFieldCompressedHeights(_ hf: UnsafePointer<b3HeightFieldData>) -> UnsafePointer<UInt16>? {
    if hf.pointee.heightsOffset == 0 {
        return nil
    }

    return UnsafeRawPointer(hf).advanced(by: Int(hf.pointee.heightsOffset)).assumingMemoryBound(to: UInt16.self)
}

/// Get read only material indices. One uint8_t per cell.
@inline(__always)
public func b3GetHeightFieldMaterialIndices(_ hf: UnsafePointer<b3HeightFieldData>) -> UnsafePointer<UInt8>? {
    if hf.pointee.materialOffset == 0 {
        return nil
    }

    return UnsafeRawPointer(hf).advanced(by: Int(hf.pointee.materialOffset)).assumingMemoryBound(to: UInt8.self)
}

/// Get read only triangle flags. One uint8_t per triangle.
@inline(__always)
public func b3GetHeightFieldFlags(_ hf: UnsafePointer<b3HeightFieldData>) -> UnsafePointer<UInt8>? {
    if hf.pointee.flagsOffset == 0 {
        return nil
    }

    return UnsafeRawPointer(hf).advanced(by: Int(hf.pointee.flagsOffset)).assumingMemoryBound(to: UInt8.self)
}

// MARK: shape.h

@inline(__always)
func b3GetHeightFieldTriangleCount(_ heightField: UnsafePointer<b3HeightFieldData>) -> Int32 {
    let cellCount = (heightField.pointee.rowCount - 1) * (heightField.pointee.columnCount - 1)
    return 2 * cellCount
}
