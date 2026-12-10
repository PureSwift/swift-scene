//
//  HeightField.swift
//  Physics3D
//
//  Box3D's height_field.c: height field blobs and their generators, the
//  triangle, material, neighbor and vertex queries, bounds, ray and shape
//  casts, overlap, the triangle query and mover collision.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  A height field is one `b3Alloc` block laid out byte for byte as C lays it
//  out: a `b3HeightFieldData` header and the arrays its byte offsets lead to,
//  with the same padding, zeroed, so the hash sees the same bytes.
//
//  Not ported: `b3DumpHeightData` and `b3LoadHeightField`, which write and
//  read text files with stdio, which Embedded Swift has no counterpart for.
//
//  Convention
//
//  index = row * columnCount + column
//  height = minHeight + heightScale * compressedHeights[index];
//
//  column = index % columnCount;
//  row = index / columnCount;
//
//  x-axis : columns
//  z-axis : rows
//
//  00 --- 01 --- 02 --- 03 X
//  |  0   |  1   |  2   |
//  04 --- 05 --- 06 --- 07
//  |  3   |  4   |  5   |
//  08 --- 09 --- 10 --- 11
//  |  6   |  7   |  8   |
//  12 --- 13 --- 14 --- 15
//  Z
//
//  The quads exist before the column and row ends: row < rowCount - 1 and column < columnCount - 1
//  quadIndex = row * (columnCount - 1) + column
//
//  Triangle index is related to the quad index
//  triangleIndex = 2 * quadIndex + (0/1)
//  quadIndex = triangleIndex / 2
//
//  The triangle diagonal is fixed.
//
//  triangle0 = {00, 04, 01} -> {11, 21, 12}
//  triangle1 = {04, 05, 01} -> {22, 12, 21}
//
//  11      12
//  00 ---- 01
//  |     / |
//  | 0 / 1 | 1
//  | /     |
//  04 ---- 05
//  21     22
//

/// C's `(int)x` for a float: truncation toward zero, with the target's
/// result where C's is undefined (NaN, out of range): x86's cvttss2si gives
/// INT_MIN, arm64's fcvtzs saturates and gives 0 for NaN.
@inline(__always)
private func b3TruncateToInt(_ x: Float) -> Int32 {
    #if arch(x86_64) || arch(i386)
    if x.isNaN || x >= 2_147_483_648.0 || x < -2_147_483_648.0 {
        return Int32.min
    }
    #else
    if x.isNaN {
        return 0
    }
    if x >= 2_147_483_648.0 {
        return Int32.max
    }
    if x < -2_147_483_648.0 {
        return Int32.min
    }
    #endif
    return Int32(x)
}

/// C's `(int)floorf( x )`.
@inline(__always)
private func b3FloorToInt(_ x: Float) -> Int32 {
    b3TruncateToInt(x.rounded(.down))
}

@inline(__always)
private func b3GetGridPoint(_ heights: UnsafePointer<Float>, _ columnCount: Int32, _ scale: b3Vec3, _ row: Int32, _ column: Int32) -> b3Vec3 {
    b3Mul(scale, b3Vec3(x: Float(column), y: heights[Int(row * columnCount + column)], z: Float(row)))
}

private func b3GetGridTriangleNormal(
    _ heights: UnsafePointer<Float>, _ columnCount: Int32, _ scale: b3Vec3, _ row: Int32, _ column: Int32, _ odd: Bool
) -> b3Vec3 {
    let point11 = b3GetGridPoint(heights, columnCount, scale, row, column)
    let point12 = b3GetGridPoint(heights, columnCount, scale, row, column + 1)
    let point21 = b3GetGridPoint(heights, columnCount, scale, row + 1, column)
    let point22 = b3GetGridPoint(heights, columnCount, scale, row + 1, column + 1)

    let v1 = odd ? point22 : point11
    let v2 = odd ? point12 : point21
    let v3 = odd ? point21 : point12
    return b3Normalize(b3Cross(b3Sub(v2, v1), b3Sub(v3, v1)))
}

// Mark vertices as flat or concave.
private func b3MarkGridEdge(
    _ vertexFlags: UnsafeMutablePointer<UInt8>, _ index1: Int32, _ index2: Int32, _ point1: b3Vec3, _ point2: b3Vec3, _ normal1: b3Vec3,
    _ normal2: b3Vec3, _ clockwise: Bool
) {
    let outward = b3Cross(b3Normalize(b3Sub(point2, point1)), normal1)
    let angle = b3Atan2(b3Dot(normal2, outward), b3Dot(normal2, normal1))

    // Quantize to match the mesh rule.
    let quantized = b3QuantizeEdgeAngle(clockwise ? -angle : angle)

    let flat = UInt8(truncatingIfNeeded: b3_flatVertex.rawValue)
    let concave = UInt8(truncatingIfNeeded: b3_concaveVertex.rawValue)

    if quantized != 0 {
        vertexFlags[Int(index1)] = vertexFlags[Int(index1)] & ~flat
        vertexFlags[Int(index2)] = vertexFlags[Int(index2)] & ~flat
    }

    if quantized < 0 {
        vertexFlags[Int(index1)] |= concave
        vertexFlags[Int(index2)] |= concave
    }
}

private func b3MarkGridBoundary(_ vertexFlags: UnsafeMutablePointer<UInt8>, _ index1: Int32, _ index2: Int32) {
    let flat = UInt8(truncatingIfNeeded: b3_flatVertex.rawValue)
    vertexFlags[Int(index1)] = vertexFlags[Int(index1)] & ~flat
    vertexFlags[Int(index2)] = vertexFlags[Int(index2)] & ~flat
}

/// Create a generic height field.
public func b3CreateHeightField(_ data: b3HeightFieldDef) -> UnsafeMutablePointer<b3HeightFieldData>? {
    let columnCount = data.countX
    let rowCount = data.countZ

    let heightCount = columnCount * rowCount
    B3_ASSERT(heightCount >= 4)

    let cellCount = (columnCount - 1) * (rowCount - 1)
    let triangleCount = 2 * cellCount

    // Single blob: struct followed by the height, material, and flag arrays. Layout
    // mirrors b3HullData/b3MeshData so the recording path can copy it with one memcpy.
    var byteCount = b3AlignUp8(MemoryLayout<b3HeightFieldData>.size)
    let heightsOffset = Int32(byteCount)
    byteCount += b3AlignUp8(Int(heightCount) * MemoryLayout<UInt16>.size)
    let materialOffset = Int32(byteCount)
    byteCount += b3AlignUp8(Int(cellCount) * MemoryLayout<UInt8>.size)
    let flagsOffset = Int32(byteCount)
    byteCount += b3AlignUp8(Int(triangleCount) * MemoryLayout<UInt8>.size)
    let vertexFlagOffset = Int32(byteCount)
    byteCount += b3AlignUp8(Int((heightCount + 7) / 8))

    // Zero the whole blob so alignment padding is defined. The construction-time hash
    // sweeps raw bytes and would otherwise pick up uninitialized padding.
    let raw = b3Alloc(byteCount)!
    raw.initializeMemory(as: UInt8.self, repeating: 0, count: byteCount)
    let hf = raw.bindMemory(to: b3HeightFieldData.self, capacity: 1)

    hf.pointee.version = B3_HEIGHT_FIELD_VERSION
    hf.pointee.byteCount = Int32(byteCount)
    hf.pointee.scale = data.scale
    hf.pointee.columnCount = columnCount
    hf.pointee.rowCount = rowCount
    hf.pointee.heightsOffset = heightsOffset
    hf.pointee.materialOffset = materialOffset
    hf.pointee.flagsOffset = flagsOffset
    hf.pointee.vertexFlagOffset = vertexFlagOffset
    hf.pointee.clockwise = data.clockwiseWinding ? 1 : 0

    let compressedHeights = (raw + Int(heightsOffset)).bindMemory(to: UInt16.self, capacity: Int(heightCount))
    let materialIndices = (raw + Int(materialOffset)).assumingMemoryBound(to: UInt8.self)
    let flags = (raw + Int(flagsOffset)).assumingMemoryBound(to: UInt8.self)

    let inputHeights = data.heights!

    B3_ASSERT(data.globalMinimumHeight <= data.globalMaximumHeight)
    hf.pointee.minHeight = data.globalMinimumHeight
    hf.pointee.maxHeight = data.globalMaximumHeight

    let height = b3MaxFloat(hf.pointee.maxHeight - hf.pointee.minHeight, B3_LINEAR_SLOP)
    hf.pointee.heightScale = height / Float(UInt16.max)

    var lowerHeightBound = hf.pointee.maxHeight
    var upperHeightBound = hf.pointee.minHeight

    let minHeight = hf.pointee.minHeight
    let maxHeight = hf.pointee.maxHeight
    let heightScale = hf.pointee.heightScale

    let invHeightScale = 1.0 / heightScale
    for i in 0 ..< Int(heightCount) {
        let clampedHeight = b3ClampFloat(inputHeights[i], minHeight, maxHeight)
        let scaledHeight = (clampedHeight - minHeight) * invHeightScale
        compressedHeights[i] = UInt16(truncatingIfNeeded: b3TruncateToInt(b3MinFloat(scaledHeight, Float(UInt16.max))))

        lowerHeightBound = b3MinFloat(lowerHeightBound, clampedHeight)
        upperHeightBound = b3MaxFloat(upperHeightBound, clampedHeight)
    }

    // Use decompressed heights for accurate convexity metrics.
    let decompressedHeights = B3_ALLOC(Float.self, heightCount)!
    for i in 0 ..< Int(heightCount) {
        decompressedHeights[i] = minHeight + heightScale * Float(compressedHeights[i])
    }
    let heights = UnsafePointer(decompressedHeights)

    if let inputMaterials = data.materialIndices {
        for i in 0 ..< Int(cellCount) {
            materialIndices[i] = inputMaterials[i]
        }
    } else {
        for i in 0 ..< Int(cellCount) {
            materialIndices[i] = 0
        }
    }

    let scale = hf.pointee.scale

    hf.pointee.aabb.lowerBound = b3Vec3(x: 0.0, y: scale.y * lowerHeightBound, z: 0.0)
    hf.pointee.aabb.upperBound = b3Vec3(
        x: scale.x * Float(columnCount - 1), y: scale.y * upperHeightBound, z: scale.z * Float(rowCount - 1)
    )

    let cos5Deg: Float = 0.9962

    let hole = B3_HEIGHT_FIELD_HOLE

    var triangleIndex: Int32 = 0
    var row: Int32 = 0
    while row < rowCount - 1 {
        var column: Int32 = 0
        while column < columnCount - 1 {
            defer { column += 1 }

            // todo compute convexity flags
            // This requires a couple things
            // - determine all 3 adjacent triangles for each triangle
            // - consider clockwise winding
            // - consider borders where there is no adjacent triangle

            let triangleIndex1 = triangleIndex
            let triangleIndex2 = triangleIndex + 1
            triangleIndex += 2

            let cellIndex = row * (columnCount - 1) + column

            if materialIndices[Int(cellIndex)] == hole {
                continue
            }

            var flags1: UInt32 = 0
            var flags2: UInt32 = 0

            let plane1: b3Plane
            let plane2: b3Plane

            let index11 = row * columnCount + column
            let index12 = index11 + 1
            let index21 = (row + 1) * columnCount + column
            let index22 = index21 + 1

            do {
                let height11 = heights[Int(index11)]
                let height12 = heights[Int(index12)]
                let height21 = heights[Int(index21)]
                let height22 = heights[Int(index22)]

                let x1 = Float(column)
                let x2 = Float(column + 1)
                let z1 = Float(row)
                let z2 = Float(row + 1)

                // triangle 0 : 11, 21, 12
                let vs00 = b3Mul(scale, b3Vec3(x: x1, y: height11, z: z1))
                let vs01 = b3Mul(scale, b3Vec3(x: x1, y: height21, z: z2))
                let vs02 = b3Mul(scale, b3Vec3(x: x2, y: height12, z: z1))
                plane1 = b3MakePlaneFromPoints(vs00, vs01, vs02)

                // triangle 1 : 22, 12, 21
                let vs10 = b3Mul(scale, b3Vec3(x: x2, y: height22, z: z2))
                let vs11 = b3Mul(scale, b3Vec3(x: x2, y: height12, z: z1))
                let vs12 = b3Mul(scale, b3Vec3(x: x1, y: height21, z: z2))
                plane2 = b3MakePlaneFromPoints(vs10, vs11, vs12)

                // Box3D computes the triangle centers here too, unused.

                let separation = b3PlaneSeparation(plane1, vs10)
                let cosAngle = b3Dot(plane1.normal, plane2.normal)
                if separation > 0.0 || cosAngle > cos5Deg {
                    flags1 |= b3_concaveEdge2.rawValue
                    flags2 |= b3_concaveEdge2.rawValue
                }
                if separation < 0.0 || cosAngle > cos5Deg {
                    flags1 |= b3_inverseConcaveEdge2.rawValue
                    flags2 |= b3_inverseConcaveEdge2.rawValue
                }
            }

            // top
            let topCellIndex = (row - 1) * (columnCount - 1) + column
            if row > 0 && materialIndices[Int(topCellIndex)] != hole {
                B3_ASSERT(0 <= topCellIndex && topCellIndex < cellCount)

                let r = row - 1
                let c = column

                let i11 = r * columnCount + c
                let i12 = i11 + 1
                let i21 = (r + 1) * columnCount + c
                let i22 = i21 + 1

                B3_ASSERT(i21 == index11)
                B3_ASSERT(i22 == index12)

                let h12 = heights[Int(i12)]
                let h21 = heights[Int(i21)]
                let h22 = heights[Int(i22)]

                let x1 = Float(c)
                let x2 = Float(c + 1)
                let z1 = Float(r)
                let z2 = Float(r + 1)

                // triangle 1
                let vs0 = b3Mul(scale, b3Vec3(x: x2, y: h22, z: z2))
                let vs1 = b3Mul(scale, b3Vec3(x: x2, y: h12, z: z1))
                let vs2 = b3Mul(scale, b3Vec3(x: x1, y: h21, z: z2))

                let n = b3Normalize(b3Cross(b3Sub(vs1, vs0), b3Sub(vs2, vs0)))

                let separation = b3PlaneSeparation(plane1, vs1)
                let cosAngle = b3Dot(plane1.normal, n)
                if separation > 0.0 || cosAngle > cos5Deg {
                    flags1 |= b3_concaveEdge3.rawValue
                }
                if separation < 0.0 || cosAngle > cos5Deg {
                    flags1 |= b3_inverseConcaveEdge3.rawValue
                }
            }

            let bottomCellIndex = (row + 1) * (columnCount - 1) + column
            if row + 1 < rowCount - 1 && materialIndices[Int(bottomCellIndex)] != hole {
                B3_ASSERT(0 <= bottomCellIndex && bottomCellIndex < cellCount)

                let r = row + 1
                let c = column

                let i11 = r * columnCount + c
                let i12 = i11 + 1
                let i21 = (r + 1) * columnCount + c

                B3_ASSERT(i11 == index21)
                B3_ASSERT(i12 == index22)

                let h11 = heights[Int(i11)]
                let h12 = heights[Int(i12)]
                let h21 = heights[Int(i21)]

                let x1 = Float(c)
                let x2 = Float(c + 1)
                let z1 = Float(r)
                let z2 = Float(r + 1)

                // triangle 0
                let vs0 = b3Mul(scale, b3Vec3(x: x1, y: h11, z: z1))
                let vs1 = b3Mul(scale, b3Vec3(x: x1, y: h21, z: z2))
                let vs2 = b3Mul(scale, b3Vec3(x: x2, y: h12, z: z1))

                let n = b3Normalize(b3Cross(b3Sub(vs1, vs0), b3Sub(vs2, vs0)))

                let separation = b3PlaneSeparation(plane2, vs1)
                let cosAngle = b3Dot(plane2.normal, n)
                if separation > 0.0 || cosAngle > cos5Deg {
                    flags2 |= b3_concaveEdge3.rawValue
                }
                if separation < 0.0 || cosAngle > cos5Deg {
                    flags2 |= b3_inverseConcaveEdge3.rawValue
                }
            }

            let leftCellIndex = row * (columnCount - 1) + column - 1
            if column - 1 >= 0 && materialIndices[Int(leftCellIndex)] != hole {
                B3_ASSERT(0 <= leftCellIndex && leftCellIndex < cellCount)

                let r = row
                let c = column - 1

                let i11 = r * columnCount + c
                let i12 = i11 + 1
                let i21 = (r + 1) * columnCount + c
                let i22 = i21 + 1

                B3_ASSERT(i12 == index11)
                B3_ASSERT(i22 == index21)

                let h12 = heights[Int(i12)]
                let h21 = heights[Int(i21)]
                let h22 = heights[Int(i22)]

                let x1 = Float(c)
                let x2 = Float(c + 1)
                let z1 = Float(r)
                let z2 = Float(r + 1)

                // triangle 1
                let vs0 = b3Mul(scale, b3Vec3(x: x2, y: h22, z: z2))
                let vs1 = b3Mul(scale, b3Vec3(x: x2, y: h12, z: z1))
                let vs2 = b3Mul(scale, b3Vec3(x: x1, y: h21, z: z2))

                let n = b3Normalize(b3Cross(b3Sub(vs1, vs0), b3Sub(vs2, vs0)))

                let separation = b3PlaneSeparation(plane1, vs2)
                let cosAngle = b3Dot(plane1.normal, n)
                if separation > 0.0 || cosAngle > cos5Deg {
                    flags1 |= b3_concaveEdge1.rawValue
                }
                if separation < 0.0 || cosAngle > cos5Deg {
                    flags1 |= b3_inverseConcaveEdge1.rawValue
                }
            }

            let rightCellIndex = row * (columnCount - 1) + column + 1
            if column + 1 < columnCount - 1 && materialIndices[Int(rightCellIndex)] != hole {
                B3_ASSERT(0 <= rightCellIndex && rightCellIndex < cellCount)

                let r = row
                let c = column + 1

                let i11 = r * columnCount + c
                let i12 = i11 + 1
                let i21 = (r + 1) * columnCount + c

                B3_ASSERT(i11 == index12)
                B3_ASSERT(i21 == index22)

                let h11 = heights[Int(i11)]
                let h12 = heights[Int(i12)]
                let h21 = heights[Int(i21)]

                let x1 = Float(c)
                let x2 = Float(c + 1)
                let z1 = Float(r)
                let z2 = Float(r + 1)

                // triangle 0
                let vs0 = b3Mul(scale, b3Vec3(x: x1, y: h11, z: z1))
                let vs1 = b3Mul(scale, b3Vec3(x: x1, y: h21, z: z2))
                let vs2 = b3Mul(scale, b3Vec3(x: x2, y: h12, z: z1))

                let n = b3Normalize(b3Cross(b3Sub(vs1, vs0), b3Sub(vs2, vs0)))

                let separation = b3PlaneSeparation(plane2, vs2)
                let cosAngle = b3Dot(plane2.normal, n)
                if separation > 0.0 || cosAngle > cos5Deg {
                    flags2 |= b3_concaveEdge1.rawValue
                }
                if separation < 0.0 || cosAngle > cos5Deg {
                    flags2 |= b3_inverseConcaveEdge1.rawValue
                }
            }

            B3_ASSERT(flags1 <= UInt32(UInt8.max))
            B3_ASSERT(flags2 <= UInt32(UInt8.max))

            flags[Int(triangleIndex1)] = UInt8(truncatingIfNeeded: flags1)
            flags[Int(triangleIndex2)] = UInt8(truncatingIfNeeded: flags2)
        }
        row += 1
    }

    B3_ASSERT(triangleIndex == triangleCount)

    // b3MeshVertexFlags
    let vertexFlags = B3_ALLOC(UInt8.self, heightCount)!
    vertexFlags.initialize(repeating: UInt8(truncatingIfNeeded: b3_flatVertex.rawValue), count: Int(heightCount))

    let clockwise = hf.pointee.clockwise != 0
    let cellColumnCount = columnCount - 1
    let cellRowCount = rowCount - 1

    row = 0
    while row < rowCount {
        var column: Int32 = 0
        while column < columnCount {
            let index = row * columnCount + column
            let point = b3GetGridPoint(heights, columnCount, scale, row, column)

            if column < cellColumnCount {
                let below = row < cellRowCount && materialIndices[Int(row * cellColumnCount + column)] != hole
                let above = row > 0 && materialIndices[Int((row - 1) * cellColumnCount + column)] != hole
                if below && above {
                    let next = b3GetGridPoint(heights, columnCount, scale, row, column + 1)
                    let normal1 = b3GetGridTriangleNormal(heights, columnCount, scale, row, column, false)
                    let normal2 = b3GetGridTriangleNormal(heights, columnCount, scale, row - 1, column, true)
                    b3MarkGridEdge(vertexFlags, index + 1, index, next, point, normal1, normal2, clockwise)
                } else if below || above {
                    b3MarkGridBoundary(vertexFlags, index, index + 1)
                }
            }

            if row < cellRowCount {
                let right = column < cellColumnCount && materialIndices[Int(row * cellColumnCount + column)] != hole
                let left = column > 0 && materialIndices[Int(row * cellColumnCount + column - 1)] != hole
                if right && left {
                    let next = b3GetGridPoint(heights, columnCount, scale, row + 1, column)
                    let normal1 = b3GetGridTriangleNormal(heights, columnCount, scale, row, column, false)
                    let normal2 = b3GetGridTriangleNormal(heights, columnCount, scale, row, column - 1, true)
                    b3MarkGridEdge(vertexFlags, index, index + columnCount, point, next, normal1, normal2, clockwise)
                } else if right || left {
                    b3MarkGridBoundary(vertexFlags, index, index + columnCount)
                }
            }

            if row < cellRowCount && column < cellColumnCount && materialIndices[Int(row * cellColumnCount + column)] != hole {
                let point21 = b3GetGridPoint(heights, columnCount, scale, row + 1, column)
                let point12 = b3GetGridPoint(heights, columnCount, scale, row, column + 1)
                let normal1 = b3GetGridTriangleNormal(heights, columnCount, scale, row, column, false)
                let normal2 = b3GetGridTriangleNormal(heights, columnCount, scale, row, column, true)
                b3MarkGridEdge(vertexFlags, index + columnCount, index + 1, point21, point12, normal1, normal2, clockwise)
            }

            column += 1
        }
        row += 1
    }

    let vertexBits = (raw + Int(vertexFlagOffset)).assumingMemoryBound(to: UInt8.self)
    for i in 0 ..< Int(heightCount) {
        if vertexFlags[i] == 0 {
            vertexBits[i >> 3] |= UInt8(truncatingIfNeeded: 1 << (i & 7))
        }
    }

    B3_FREE(vertexFlags, UInt8.self, heightCount)
    B3_FREE(decompressedHeights, Float.self, heightCount)

    hf.pointee.hash = 0
    hf.pointee.hash = b3Hash64NonZero(UnsafeRawPointer(raw), hf.pointee.byteCount)

    return hf
}

// Decode the four corner vertices of a height field cell into local space.
// Output order matches the index naming used throughout this file:
// corners[0] = (column, row), corners[1] = (column + 1, row),
// corners[2] = (column, row + 1), corners[3] = (column + 1, row + 1).
@inline(__always)
func b3GetHeightFieldCellCorners(_ hf: UnsafePointer<b3HeightFieldData>, _ row: Int32, _ column: Int32, _ corners: inout FixedArray4<b3Vec3>) {
    B3_ASSERT(0 <= row && row < hf.pointee.rowCount - 1 && 0 <= column && column < hf.pointee.columnCount - 1)

    let columnCount = hf.pointee.columnCount
    let index11 = row * columnCount + column
    let index12 = index11 + 1
    let index21 = (row + 1) * columnCount + column
    let index22 = index21 + 1

    let minHeight = hf.pointee.minHeight
    let heightScale = hf.pointee.heightScale
    let heights = b3GetHeightFieldCompressedHeights(hf)!

    let height11 = minHeight + heightScale * Float(heights[Int(index11)])
    let height12 = minHeight + heightScale * Float(heights[Int(index12)])
    let height21 = minHeight + heightScale * Float(heights[Int(index21)])
    let height22 = minHeight + heightScale * Float(heights[Int(index22)])

    let x1 = Float(column)
    let x2 = Float(column + 1)
    let z1 = Float(row)
    let z2 = Float(row + 1)

    let scale = hf.pointee.scale
    corners[0] = b3Mul(scale, b3Vec3(x: x1, y: height11, z: z1))
    corners[1] = b3Mul(scale, b3Vec3(x: x2, y: height12, z: z1))
    corners[2] = b3Mul(scale, b3Vec3(x: x1, y: height21, z: z2))
    corners[3] = b3Mul(scale, b3Vec3(x: x2, y: height22, z: z2))
}

func b3GetHeightFieldTriangle(_ heightField: UnsafePointer<b3HeightFieldData>, _ triangleIndex: Int32) -> b3Triangle {
    B3_ASSERT(0 <= triangleIndex)
    B3_ASSERT(triangleIndex < 2 * (heightField.pointee.columnCount - 1) * (heightField.pointee.rowCount - 1))

    var triangle = b3Triangle()
    let columnCount = heightField.pointee.columnCount
    let quadIndex = triangleIndex >> 1
    let row = quadIndex / (columnCount - 1)
    let column = quadIndex - row * (columnCount - 1)

    let index11 = row * columnCount + column
    let index12 = index11 + 1
    let index21 = (row + 1) * columnCount + column
    let index22 = index21 + 1

    let cellIndex = row * (columnCount - 1) + column

    B3_ASSERT(quadIndex == cellIndex)
    B3_ASSERT(b3GetHeightFieldMaterialIndices(heightField)![Int(cellIndex)] != B3_HEIGHT_FIELD_HOLE)

    var corners = FixedArray4(repeating: b3Vec3())
    b3GetHeightFieldCellCorners(heightField, row, column, &corners)

    if (triangleIndex & 1) == 0 {
        triangle.vertices[0] = corners[0]
        triangle.vertices[1] = corners[2]
        triangle.vertices[2] = corners[1]
        triangle.i1 = index11
        triangle.i2 = index21
        triangle.i3 = index12
    } else {
        triangle.vertices[0] = corners[3]
        triangle.vertices[1] = corners[1]
        triangle.vertices[2] = corners[2]
        triangle.i1 = index22
        triangle.i2 = index12
        triangle.i3 = index21
    }

    if heightField.pointee.clockwise != 0 {
        let temp = triangle.vertices[1]
        triangle.vertices[1] = triangle.vertices[2]
        triangle.vertices[2] = temp
        B3_SWAP(&triangle.i2, &triangle.i3)
    }

    return triangle
}

func b3GetHeightFieldMaterial(_ heightField: UnsafePointer<b3HeightFieldData>, _ triangleIndex: Int32) -> Int32 {
    B3_ASSERT(0 <= triangleIndex)
    B3_ASSERT(triangleIndex < 2 * (heightField.pointee.columnCount - 1) * (heightField.pointee.rowCount - 1))

    let cellIndex = triangleIndex >> 1
    return Int32(b3GetHeightFieldMaterialIndices(heightField)![Int(cellIndex)])
}

func b3GetHeightFieldNeighborNormal(
    _ heightField: UnsafePointer<b3HeightFieldData>, _ triangleIndex: Int32, _ edgeIndex: Int32, _ normal: inout b3Vec3
) -> Bool {
    B3_ASSERT(0 <= triangleIndex && triangleIndex < b3GetHeightFieldTriangleCount(heightField))
    B3_ASSERT(0 <= edgeIndex && edgeIndex < 3)

    var edgeIndex = edgeIndex
    if heightField.pointee.clockwise != 0 {
        // Reflected
        edgeIndex = 2 - edgeIndex
    }

    let cellColumnCount = heightField.pointee.columnCount - 1
    let cellRowCount = heightField.pointee.rowCount - 1
    let cellIndex = triangleIndex >> 1
    var row = cellIndex / cellColumnCount
    var column = cellIndex - row * cellColumnCount
    let odd = (triangleIndex & 1) == 1

    // Get the row and column for the neighbor cell.
    if edgeIndex == 0 {
        column += odd ? 1 : -1
    } else if edgeIndex == 2 {
        row += odd ? 1 : -1
    }

    if row < 0 || row >= cellRowCount || column < 0 || column >= cellColumnCount {
        return false
    }

    let neighborCell = row * cellColumnCount + column

    let materialIndices = b3GetHeightFieldMaterialIndices(heightField)!
    if materialIndices[Int(neighborCell)] == B3_HEIGHT_FIELD_HOLE {
        return false
    }

    let neighbor = b3GetHeightFieldTriangle(heightField, 2 * neighborCell + (odd ? 0 : 1))
    let e1 = b3Sub(neighbor.vertices[1], neighbor.vertices[0])
    let e2 = b3Sub(neighbor.vertices[2], neighbor.vertices[0])
    normal = b3Normalize(b3Cross(e1, e2))
    return true
}

func b3IsHeightFieldVertexConvex(_ heightField: UnsafePointer<b3HeightFieldData>, _ triangleIndex: Int32, _ vertexIndex: Int32) -> Bool {
    B3_ASSERT(0 <= triangleIndex && triangleIndex < b3GetHeightFieldTriangleCount(heightField))
    B3_ASSERT(0 <= vertexIndex && vertexIndex < 3)

    if heightField.pointee.vertexFlagOffset == 0 {
        return false
    }

    var vertexIndex = vertexIndex
    if heightField.pointee.clockwise != 0 {
        vertexIndex = (3 - vertexIndex) % 3
    }

    let columnCount = heightField.pointee.columnCount
    let cellIndex = triangleIndex >> 1
    let row = cellIndex / (columnCount - 1)
    let column = cellIndex - row * (columnCount - 1)

    let offset: Int32
    if (triangleIndex & 1) == 0 {
        offset = vertexIndex == 0 ? 0 : (vertexIndex == 1 ? columnCount : 1)
    } else {
        offset = vertexIndex == 0 ? columnCount + 1 : (vertexIndex == 1 ? 1 : columnCount)
    }

    let index = row * columnCount + column + offset
    let vertexBits = UnsafeRawPointer(heightField).advanced(by: Int(heightField.pointee.vertexFlagOffset)).assumingMemoryBound(to: UInt8.self)
    return (Int32(vertexBits[Int(index >> 3)]) & (1 << (index & 7))) != 0
}

/// Writes the triangles around a grid vertex to `triangles`, which must hold 6, and
/// returns their count.
func b3GetHeightFieldVertexTriangles(_ heightField: UnsafePointer<b3HeightFieldData>, _ vertex: Int32, _ triangles: UnsafeMutablePointer<Int32>) -> Int32 {
    let columnCount = heightField.pointee.columnCount
    let cellColumnCount = columnCount - 1
    let cellRowCount = heightField.pointee.rowCount - 1
    let row = vertex / columnCount
    let column = vertex - row * columnCount

    let rowOffsets: (Int32, Int32, Int32, Int32) = (0, 0, -1, -1)
    let columnOffsets: (Int32, Int32, Int32, Int32) = (0, -1, 0, -1)
    let firstParity: (Int32, Int32, Int32, Int32) = (0, 0, 0, 1)
    let lastParity: (Int32, Int32, Int32, Int32) = (0, 1, 1, 1)

    @inline(__always)
    func element(_ t: (Int32, Int32, Int32, Int32), _ i: Int) -> Int32 {
        switch i {
        case 0: return t.0
        case 1: return t.1
        case 2: return t.2
        default: return t.3
        }
    }

    let materialIndices = b3GetHeightFieldMaterialIndices(heightField)!
    var count: Int32 = 0
    for i in 0 ..< 4 {
        let cellRow = row + element(rowOffsets, i)
        let cellColumn = column + element(columnOffsets, i)
        if cellRow < 0 || cellRow >= cellRowCount || cellColumn < 0 || cellColumn >= cellColumnCount {
            continue
        }

        let cellIndex = cellRow * cellColumnCount + cellColumn
        if materialIndices[Int(cellIndex)] == B3_HEIGHT_FIELD_HOLE {
            continue
        }

        var parity = element(firstParity, i)
        while parity <= element(lastParity, i) {
            triangles[Int(count)] = 2 * cellIndex + parity
            count += 1
            parity += 1
        }
    }

    return count
}

/// Compute the bounding box of a transformed height-field
public func b3ComputeHeightFieldAABB(_ shape: UnsafePointer<b3HeightFieldData>, _ transform: b3Transform) -> b3AABB {
    b3AABB_Transform(transform, shape.pointee.aabb)
}

/// Ray cast versus height field in local space. A thin surface with no interior, so there is no overlap case.
public func b3RayCastHeightField(_ heightField: UnsafePointer<b3HeightFieldData>, _ input: b3RayCastInput) -> b3CastOutput {
    withUnsafePointer(to: input.origin) { origin in
        var shapeCastInput = b3ShapeCastInput()
        shapeCastInput.proxy = b3ShapeProxy(points: origin, count: 1, radius: 0.0)
        shapeCastInput.translation = input.translation
        shapeCastInput.maxFraction = input.maxFraction

        return b3ShapeCastHeightField(heightField, shapeCastInput)
    }
}

// todo advance cast to the grid border immediately if it starts outside the row/column range
// todo terminate the cast immediately if it leaves the row/column range
/// Shape cast versus a height field. Initial overlap is treated as a miss.
public func b3ShapeCastHeightField(_ heightField: UnsafePointer<b3HeightFieldData>, _ input: b3ShapeCastInput) -> b3CastOutput {
    let shapeBounds = b3MakeAABB(input.proxy.points!, input.proxy.count, input.proxy.radius)
    let shapeTranslation = input.translation
    let scale = heightField.pointee.scale

    // The shape start is the center of the proxy.
    let shapeStart = b3AABB_Center(shapeBounds)
    let shapeDelta = b3MulSV(input.maxFraction, shapeTranslation)
    let shapeEnd = b3Add(shapeStart, shapeDelta)

    var result = b3CastOutput()

    let shapeExtents = b3AABB_Extents(shapeBounds)
    let margin = b3Vec3(x: B3_MAX_AABB_MARGIN, y: B3_MAX_AABB_MARGIN, z: B3_MAX_AABB_MARGIN)
    let combinedBounds = b3AABB(
        lowerBound: b3Sub(b3Sub(heightField.pointee.aabb.lowerBound, shapeExtents), margin),
        upperBound: b3Add(b3Add(heightField.pointee.aabb.upperBound, shapeExtents), margin)
    )

    var minFraction: Float = 0
    var maxFraction: Float = 0
    let intersects = b3RayCastAABB(combinedBounds, shapeStart, shapeEnd, &minFraction, &maxFraction)
    if intersects == false {
        return result
    }

    // These are for walking the grid, not the triangle cast.
    // The triangle cast uses the unclamped ray and fraction.
    var clampedStart = b3MulAdd(shapeStart, minFraction, shapeDelta)
    let clampedDelta = b3MulSV(maxFraction - minFraction, shapeDelta)
    var clampedEnd = b3Add(clampedStart, clampedDelta)

    // Preserve the un-shifted center sweep. clampedStart/clampedEnd get pushed out to the
    // leading box corner below to drive the grid DDA, but the swept-volume AABB used to
    // cull cells must stay centered on the actual shape path.
    let centerStart = clampedStart
    let centerEnd = clampedEnd

    // The grid traversal starts from the leading shape bounds corner
    let signX: Float
    let signZ: Float
    if shapeTranslation.x >= 0.0 {
        clampedStart.x += shapeExtents.x
        signX = 1.0
    } else {
        clampedStart.x -= shapeExtents.x
        signX = -1.0
    }

    if shapeTranslation.z >= 0.0 {
        clampedStart.z += shapeExtents.z
        signZ = 1.0
    } else {
        clampedStart.z -= shapeExtents.z
        signZ = -1.0
    }

    // Shift the end as well
    clampedEnd = b3Add(clampedStart, clampedDelta)

    // Row and column range for the shape cast
    let columnStart = b3FloorToInt(clampedStart.x / scale.x)
    let columnEnd = b3FloorToInt(clampedEnd.x / scale.x)
    let rowStart = b3FloorToInt(clampedStart.z / scale.z)
    let rowEnd = b3FloorToInt(clampedEnd.z / scale.z)

    let absClampedDelta = b3Abs(clampedDelta)

    // Precompute increments for row and column traversal.
    // The ray can be slightly tilted yet remain within a single row or column
    // once rasterized.
    let deltaAlphaX: Float
    var nextFractionX: Float
    let deltaColumn: Int32

    if columnStart < columnEnd {
        B3_ASSERT(absClampedDelta.x > 0.0)

        // Going forward on x columns
        deltaAlphaX = scale.x / absClampedDelta.x
        nextFractionX = (scale.x * Float(columnStart &+ 1) - clampedStart.x) / absClampedDelta.x
        deltaColumn = 1
    } else if columnEnd < columnStart {
        B3_ASSERT(absClampedDelta.x > 0.0)

        // Going backwards on x columns
        deltaAlphaX = scale.x / absClampedDelta.x
        nextFractionX = (clampedStart.x - scale.x * Float(columnStart)) / absClampedDelta.x
        deltaColumn = -1
    } else {
        // Cast stays in a single column
        deltaAlphaX = 0.0
        nextFractionX = FLT_MAX
        deltaColumn = 0
    }

    let deltaAlphaZ: Float
    var nextFractionZ: Float
    let deltaRow: Int32

    if rowStart < rowEnd {
        B3_ASSERT(absClampedDelta.z > 0.0)

        // Going forward on z rows
        deltaAlphaZ = scale.z / absClampedDelta.z
        nextFractionZ = (scale.z * Float(rowStart &+ 1) - clampedStart.z) / absClampedDelta.z
        deltaRow = 1
    } else if rowEnd < rowStart {
        B3_ASSERT(absClampedDelta.z > 0.0)

        // Going backwards on z rows
        deltaAlphaZ = scale.z / absClampedDelta.z
        nextFractionZ = (clampedStart.z - scale.z * Float(rowStart)) / absClampedDelta.z
        deltaRow = -1
    } else {
        // Cast stays in a single row
        deltaAlphaZ = 0.0
        nextFractionZ = FLT_MAX
        deltaRow = 0
    }

    // Column and row range for 2D projected initial shape bounds
    var boxColumnHead = columnStart
    var boxRowHead = rowStart

    var boxColumnTail = b3FloorToInt((clampedStart.x - 2.0 * signX * shapeExtents.x) / scale.x)
    var boxRowTail = b3FloorToInt((clampedStart.z - 2.0 * signZ * shapeExtents.z) / scale.z)

    var bestFraction = input.maxFraction

    // nextFractionX / nextFractionZ advance in units of the clamped sweep
    // [minFraction, maxFraction], but bestFraction is a fraction of the full input
    // translation. Precompute the affine map from clamped space to input space so
    // the loop termination test compares like with like. Otherwise it can exit
    // early and miss a closer hit in a later cell.
    let gridFractionScale = input.maxFraction * (maxFraction - minFraction)
    let gridFractionOffset = input.maxFraction * minFraction

    let rowCount = heightField.pointee.rowCount
    let columnCount = heightField.pointee.columnCount
    let cellCount = (heightField.pointee.rowCount - 1) * (heightField.pointee.columnCount - 1)

    var pairInput = b3ShapeCastPairInput()
    pairInput.proxyB = input.proxy
    pairInput.transform = b3Transform_identity
    pairInput.translationB = input.translation
    pairInput.canEncroach = input.canEncroach

    var castBounds = b3AABB()
    castBounds.lowerBound = b3Sub(b3Min(centerStart, centerEnd), shapeExtents)
    castBounds.upperBound = b3Add(b3Max(centerStart, centerEnd), shapeExtents)

    // The ray origin is the center of the shape.
    let rayOrigin = b3LoadV(shapeStart)
    let rayTranslation = b3LoadV(shapeTranslation)

    let clockwise = heightField.pointee.clockwise != 0
    let materialIndices = b3GetHeightFieldMaterialIndices(heightField)!
    let isRay = input.proxy.count == 1 && input.proxy.radius == 0.0

    var corners = FixedArray4(repeating: b3Vec3())
    var triangleVertices = FixedArray3(repeating: b3Vec3())

    while true {
        let column1: Int32
        let column2: Int32
        if boxColumnTail < boxColumnHead {
            column1 = boxColumnTail
            column2 = boxColumnHead
        } else {
            column1 = boxColumnHead
            column2 = boxColumnTail
        }

        let row1: Int32
        let row2: Int32
        if boxRowTail < boxRowHead {
            row1 = boxRowTail
            row2 = boxRowHead
        } else {
            row1 = boxRowHead
            row2 = boxRowTail
        }

        var row = row1
        while row <= row2 {
            defer { row += 1 }

            if row < 0 || rowCount - 1 <= row {
                continue
            }

            var column = column1
            while column <= column2 {
                defer { column += 1 }

                if column < 0 || columnCount - 1 <= column {
                    continue
                }

                let cellIndex = row * (columnCount - 1) + column
                B3_ASSERT(cellIndex < cellCount)

                let materialIndex = materialIndices[Int(cellIndex)]
                if materialIndex == B3_HEIGHT_FIELD_HOLE {
                    continue
                }

                b3GetHeightFieldCellCorners(heightField, row, column, &corners)
                let point11 = corners[0]
                var point12 = corners[1]
                var point21 = corners[2]
                let point22 = corners[3]

                if clockwise {
                    B3_SWAP(&point12, &point21)
                }

                // I know the min/max x and z values, but not the min/max heights.
                var bounds = b3AABB()
                bounds.lowerBound = b3Min(b3Min(point11, point12), b3Min(point21, point22))
                bounds.upperBound = b3Max(b3Max(point11, point12), b3Max(point21, point22))

                if b3AABB_Overlaps(castBounds, bounds) == false {
                    continue
                }

                let quadIndex = row * (columnCount - 1) + column
                let triangleIndex1 = 2 * quadIndex
                let triangleIndex2 = triangleIndex1 + 1

                if isRay {
                    // Ray cast
                    do {
                        let vertex1 = b3LoadV(point11)
                        let vertex2 = b3LoadV(point21)
                        let vertex3 = b3LoadV(point12)

                        let alpha = b3IntersectRayTriangle(rayOrigin, rayTranslation, vertex1, vertex2, vertex3)
                        B3_ASSERT(0 <= alpha && alpha <= 1.0)

                        if alpha < bestFraction {
                            let edge1 = b3Sub(point21, point11)
                            let edge2 = b3Sub(point12, point11)
                            let normal = b3Cross(edge1, edge2)

                            result.point = b3MulAdd(shapeStart, alpha, shapeTranslation)
                            result.normal = b3Normalize(normal)
                            result.fraction = alpha
                            result.triangleIndex = triangleIndex1
                            result.materialIndex = Int32(materialIndex)
                            result.hit = true
                            bestFraction = alpha
                        }
                    }

                    do {
                        let vertex1 = b3LoadV(point22)
                        let vertex2 = b3LoadV(point12)
                        let vertex3 = b3LoadV(point21)

                        let alpha = b3IntersectRayTriangle(rayOrigin, rayTranslation, vertex1, vertex2, vertex3)
                        B3_ASSERT(0 <= alpha && alpha <= 1.0)

                        if alpha < bestFraction {
                            let edge1 = b3Sub(point22, point21)
                            let edge2 = b3Sub(point12, point21)
                            let normal = b3Cross(edge1, edge2)

                            result.point = b3MulAdd(shapeStart, alpha, shapeTranslation)
                            result.normal = b3Normalize(normal)
                            result.fraction = alpha
                            result.triangleIndex = triangleIndex2
                            result.materialIndex = Int32(materialIndex)
                            result.hit = true
                            bestFraction = alpha
                        }
                    }
                } else {
                    // Shape cast
                    do {
                        // shapeStart is the center of the proxy.
                        let signedVolume = b3SignedVolume(point11, point21, point12, shapeStart)

                        if signedVolume >= 0.0 {
                            // Shift origin to first vertex
                            let origin = point11
                            triangleVertices[0] = b3Vec3_zero
                            triangleVertices[1] = b3Sub(point21, origin)
                            triangleVertices[2] = b3Sub(point12, origin)
                            pairInput.maxFraction = bestFraction
                            pairInput.transform.p = b3Neg(origin)

                            let pairOutput = triangleVertices.withUnsafeBufferPointer { vertices in
                                pairInput.proxyA = b3ShapeProxy(points: vertices.baseAddress, count: 3, radius: 0.0)
                                return b3ShapeCast(pairInput)
                            }

                            if pairOutput.hit {
                                bestFraction = pairOutput.fraction
                                result = pairOutput
                                result.point = b3Add(result.point, origin)
                                result.triangleIndex = triangleIndex1
                                result.materialIndex = Int32(materialIndex)
                            }
                        }
                    }

                    do {
                        // shapeStart is the center of the proxy.
                        let signedVolume = b3SignedVolume(point21, point22, point12, shapeStart)

                        if signedVolume >= 0.0 {
                            // Shift origin to first vertex
                            let origin = point21
                            triangleVertices[0] = b3Vec3_zero
                            triangleVertices[1] = b3Sub(point22, origin)
                            triangleVertices[2] = b3Sub(point12, origin)
                            pairInput.maxFraction = bestFraction
                            pairInput.transform.p = b3Neg(origin)

                            let pairOutput = triangleVertices.withUnsafeBufferPointer { vertices in
                                pairInput.proxyA = b3ShapeProxy(points: vertices.baseAddress, count: 3, radius: 0.0)
                                return b3ShapeCast(pairInput)
                            }

                            if pairOutput.hit {
                                bestFraction = pairOutput.fraction
                                result = pairOutput
                                result.point = b3Add(result.point, origin)
                                result.triangleIndex = triangleIndex2
                                result.materialIndex = Int32(materialIndex)
                            }
                        }
                    }
                }
            }
        }

        // These fractions always increase to guarantee the loop eventually exits.
        // Map them from clamped-sweep space into input-translation space before
        // comparing against bestFraction.
        let inputFractionX = nextFractionX == FLT_MAX ? FLT_MAX : gridFractionOffset + nextFractionX * gridFractionScale
        let inputFractionZ = nextFractionZ == FLT_MAX ? FLT_MAX : gridFractionOffset + nextFractionZ * gridFractionScale
        if inputFractionX > bestFraction && inputFractionZ > bestFraction {
            break
        }

        // Advance the cast to the next column or row
        if nextFractionX <= nextFractionZ {
            if boxColumnHead == columnEnd {
                // Hit the end already
                break
            }

            // Advance to next column
            boxColumnHead += deltaColumn

            // Build a single column to cast
            boxColumnTail = boxColumnHead

            if shapeExtents.z == 0.0 {
                // Single row
                boxRowTail = boxRowHead
            } else {
                // Rasterize shape row
                let rowIntercept = clampedStart.z + nextFractionX * clampedDelta.z
                boxRowTail = b3FloorToInt((rowIntercept - 2.0 * signZ * shapeExtents.z) / scale.z)
            }

            nextFractionX += deltaAlphaX
        } else {
            if boxRowHead == rowEnd {
                // Hit the end already
                break
            }

            // Advance to next row
            boxRowHead += deltaRow

            // Build a single row to cast
            boxRowTail = boxRowHead

            if shapeExtents.x == 0.0 {
                // Single column
                boxColumnTail = boxColumnHead
            } else {
                // Rasterize shape column
                let columnIntercept = clampedStart.x + nextFractionZ * clampedDelta.x
                boxColumnTail = b3FloorToInt((columnIntercept - 2.0 * signX * shapeExtents.x) / scale.x)
            }

            nextFractionZ += deltaAlphaZ
        }
    }

    return result
}

/// Overlap shape versus height field
public func b3OverlapHeightField(_ shape: UnsafePointer<b3HeightFieldData>, _ shapeTransform: b3Transform, _ proxy: b3ShapeProxy) -> Bool {
    withUnsafeTemporaryAllocation(of: b3Vec3.self, capacity: Int(B3_MAX_SHAPE_CAST_POINTS)) { buffer in
        let localProxy = b3MakeLocalProxy(proxy, shapeTransform, buffer.baseAddress!)
        let aabb = b3ComputeProxyAABB(localProxy)

        let scale = shape.pointee.scale
        let minRow = b3FloorToInt(aabb.lowerBound.z / scale.z)
        let maxRow = b3FloorToInt(aabb.upperBound.z / scale.z)
        let minCol = b3FloorToInt(aabb.lowerBound.x / scale.x)
        let maxCol = b3FloorToInt(aabb.upperBound.x / scale.x)

        let boundsMin = b3LoadV(aabb.lowerBound)
        let boundsMax = b3LoadV(aabb.upperBound)
        let boundsCenter = b3MulV(b3_halfV, b3AddV(boundsMin, boundsMax))
        let boundsExtent = b3SubV(boundsMax, boundsCenter)

        var input = b3DistanceInput()
        input.proxyB = localProxy
        input.transform = b3Transform_identity
        input.useRadii = true

        var cache = b3SimplexCache()

        let materialIndices = b3GetHeightFieldMaterialIndices(shape)!
        var corners = FixedArray4(repeating: b3Vec3())
        var triangleVertices = FixedArray3(repeating: b3Vec3())

        // Outer loop on rows and inner loop on columns so that triangle indices increase monotonically.
        var row = minRow
        while row <= maxRow {
            defer { row += 1 }

            if row < 0 || shape.pointee.rowCount - 1 <= row {
                continue
            }

            var column = minCol
            while column <= maxCol {
                defer { column += 1 }

                if column < 0 || shape.pointee.columnCount - 1 <= column {
                    continue
                }

                let cellIndex = row * (shape.pointee.columnCount - 1) + column
                B3_ASSERT(cellIndex < (shape.pointee.rowCount - 1) * (shape.pointee.columnCount - 1))
                let material = materialIndices[Int(cellIndex)]
                if material == B3_HEIGHT_FIELD_HOLE {
                    continue
                }

                b3GetHeightFieldCellCorners(shape, row, column, &corners)
                let point11 = corners[0]
                let point12 = corners[1]
                let point21 = corners[2]
                let point22 = corners[3]

                let v11 = b3LoadV(point11)
                let v12 = b3LoadV(point12)
                let v21 = b3LoadV(point21)
                let v22 = b3LoadV(point22)

                if b3TestBoundsTriangleOverlap(boundsCenter, boundsExtent, v11, v21, v12) {
                    triangleVertices[0] = point11
                    triangleVertices[1] = point21
                    triangleVertices[2] = point12

                    // reset the cache
                    cache.count = 0

                    // get distance between triangle and query shape
                    let output = triangleVertices.withUnsafeBufferPointer { vertices in
                        input.proxyA = b3ShapeProxy(points: vertices.baseAddress, count: 3, radius: 0.0)
                        return b3ShapeDistance(input, &cache, nil, 0)
                    }

                    let tolerance = 0.1 * B3_LINEAR_SLOP
                    if output.distance < tolerance {
                        // overlap detected
                        return true
                    }
                }

                if b3TestBoundsTriangleOverlap(boundsCenter, boundsExtent, v21, v22, v12) {
                    triangleVertices[0] = point22
                    triangleVertices[1] = point12
                    triangleVertices[2] = point21

                    // reset the cache
                    cache.count = 0

                    // get distance between triangle and query shape
                    let output = triangleVertices.withUnsafeBufferPointer { vertices in
                        input.proxyA = b3ShapeProxy(points: vertices.baseAddress, count: 3, radius: 0.0)
                        return b3ShapeDistance(input, &cache, nil, 0)
                    }

                    let tolerance = 0.1 * B3_LINEAR_SLOP
                    if output.distance < tolerance {
                        // overlap detected
                        return true
                    }
                }
            }
        }

        return false
    }
}

/// Query a height field for triangles overlapping a bounding box in local space. May have false positives. Useful for
/// debug draw.
/// @param heightField the height field to query
/// @param bounds the bounding box in local space
/// @param fcn a user function to collect triangles; its result is ignored, as Box3D ignores it
public func b3QueryHeightField(_ heightField: UnsafePointer<b3HeightFieldData>, _ bounds: b3AABB, _ fcn: b3MeshQueryFcn) {
    let scale = heightField.pointee.scale

    let minRow = b3FloorToInt(bounds.lowerBound.z / scale.z)
    let maxRow = b3FloorToInt(bounds.upperBound.z / scale.z)
    let minCol = b3FloorToInt(bounds.lowerBound.x / scale.x)
    let maxCol = b3FloorToInt(bounds.upperBound.x / scale.x)

    let materialIndices = b3GetHeightFieldMaterialIndices(heightField)!
    var corners = FixedArray4(repeating: b3Vec3())

    // Outer loop on rows and inner loop on columns so that triangle indices
    // increase monotonically.
    var row = minRow
    while row <= maxRow {
        defer { row += 1 }

        if row < 0 || heightField.pointee.rowCount - 1 <= row {
            continue
        }

        var column = minCol
        while column <= maxCol {
            defer { column += 1 }

            if column < 0 || heightField.pointee.columnCount - 1 <= column {
                continue
            }

            let cellIndex = row * (heightField.pointee.columnCount - 1) + column
            B3_ASSERT(cellIndex < (heightField.pointee.rowCount - 1) * (heightField.pointee.columnCount - 1))
            let material = materialIndices[Int(cellIndex)]
            if material == B3_HEIGHT_FIELD_HOLE {
                continue
            }

            b3GetHeightFieldCellCorners(heightField, row, column, &corners)
            let point11 = corners[0]
            let point12 = corners[1]
            let point21 = corners[2]
            let point22 = corners[3]

            // I know the min/max x and z values, but not the min/max heights.
            // This could be done with no branching in SIMD.
            var cellBound = b3AABB()
            cellBound.lowerBound = b3Min(b3Min(point11, point12), b3Min(point21, point22))
            cellBound.upperBound = b3Max(b3Max(point11, point12), b3Max(point21, point22))

            if b3AABB_Overlaps(bounds, cellBound) {
                let quadIndex = row * (heightField.pointee.columnCount - 1) + column
                let triangleIndex = 2 * quadIndex

                if heightField.pointee.clockwise != 0 {
                    _ = fcn(point11, point12, point21, triangleIndex)
                    _ = fcn(point22, point21, point12, triangleIndex + 1)
                } else {
                    _ = fcn(point11, point21, point12, triangleIndex)
                    _ = fcn(point22, point12, point21, triangleIndex + 1)
                }
            }
        }
    }
}

/// Writes at most `capacity` planes to `planes` and returns the count.
func b3CollideMoverAndHeightField(
    _ planes: UnsafeMutablePointer<b3PlaneResult>, _ capacity: Int32, _ shape: UnsafePointer<b3HeightFieldData>, _ mover: b3Capsule
) -> Int32 {
    // The mover's centers, as C points at `&mover->center1`.
    var centers = FixedArray2(repeating: mover.center1)
    centers[1] = mover.center2

    return centers.withUnsafeBufferPointer { centerPoints -> Int32 in
        var distanceInput = b3DistanceInput()
        distanceInput.proxyB = b3ShapeProxy(points: centerPoints.baseAddress, count: 2, radius: 0.0)
        distanceInput.transform = b3Transform_identity
        distanceInput.useRadii = false

        var cache = b3SimplexCache()

        let radius = mover.radius
        let center = b3Lerp(mover.center1, mover.center2, 0.5)
        let center1 = b3LoadV(mover.center1)
        let center2 = b3LoadV(mover.center2)
        let r = b3SplatV(radius)
        let boundsMin = b3SubV(b3MinV(center1, center2), r)
        let boundsMax = b3AddV(b3MaxV(center1, center2), r)
        let boundsCenter = b3MulV(b3_halfV, b3AddV(boundsMin, boundsMax))
        let boundsExtent = b3SubV(boundsMax, boundsCenter)

        let localMinX = b3GetXV(boundsMin)
        let localMinZ = b3GetZV(boundsMin)
        let localMaxX = b3GetXV(boundsMax)
        let localMaxZ = b3GetZV(boundsMax)

        let scale = shape.pointee.scale
        let minRow = b3FloorToInt(localMinZ / scale.z)
        let maxRow = b3FloorToInt(localMaxZ / scale.z)
        let minCol = b3FloorToInt(localMinX / scale.x)
        let maxCol = b3FloorToInt(localMaxX / scale.x)

        let clockWise = shape.pointee.clockwise != 0

        let materialIndices = b3GetHeightFieldMaterialIndices(shape)!
        var corners = FixedArray4(repeating: b3Vec3())
        var triangleVertices = FixedArray3(repeating: b3Vec3())

        var planeCount: Int32 = 0

        // Outer loop on rows and inner loop on columns so that triangle indices
        // increase monotonically.
        var row = minRow
        while row <= maxRow {
            defer { row += 1 }

            if row < 0 || shape.pointee.rowCount - 1 <= row {
                continue
            }

            var column = minCol
            while column <= maxCol {
                defer { column += 1 }

                if column < 0 || shape.pointee.columnCount - 1 <= column {
                    continue
                }

                let cellIndex = row * (shape.pointee.columnCount - 1) + column
                B3_ASSERT(cellIndex < (shape.pointee.rowCount - 1) * (shape.pointee.columnCount - 1))
                let material = materialIndices[Int(cellIndex)]
                if material == B3_HEIGHT_FIELD_HOLE {
                    continue
                }

                b3GetHeightFieldCellCorners(shape, row, column, &corners)
                let point11 = corners[0]
                var point12 = corners[1]
                var point21 = corners[2]
                let point22 = corners[3]

                if clockWise {
                    B3_SWAP(&point12, &point21)
                }

                let v11 = b3LoadV(point11)
                let v12 = b3LoadV(point12)
                let v21 = b3LoadV(point21)
                let v22 = b3LoadV(point22)

                let overlap1 = b3TestBoundsTriangleOverlap(boundsCenter, boundsExtent, v11, v21, v12)
                if overlap1 {
                    let signedVolume = b3SignedVolume(point11, point21, point12, center)

                    // Front side?
                    if signedVolume >= 0.0 {
                        triangleVertices[0] = point11
                        triangleVertices[1] = point21
                        triangleVertices[2] = point12

                        // reset the cache
                        cache.count = 0

                        // get distance between triangle and mover
                        let distanceOutput = triangleVertices.withUnsafeBufferPointer { vertices in
                            distanceInput.proxyA = b3ShapeProxy(points: vertices.baseAddress, count: 3, radius: 0.0)
                            return b3ShapeDistance(distanceInput, &cache, nil, 0)
                        }

                        if distanceOutput.distance == 0.0 {
                            // deep overlap
                        } else if distanceOutput.distance <= mover.radius {
                            let triangleIndex = 2 * cellIndex
                            let plane = b3Plane(normal: distanceOutput.normal, offset: mover.radius - distanceOutput.distance)
                            planes[Int(planeCount)] = b3PlaneResult(
                                plane: plane, point: distanceOutput.pointA, triangleIndex: triangleIndex, childIndex: 0, materialIndex: Int32(material)
                            )
                            planeCount += 1

                            if planeCount == capacity {
                                return planeCount
                            }
                        }
                    }
                }

                let overlap2 = b3TestBoundsTriangleOverlap(boundsCenter, boundsExtent, v21, v22, v12)
                if overlap2 {
                    let signedVolume = b3SignedVolume(point22, point12, point21, center)

                    // Front side?
                    if signedVolume >= 0.0 {
                        triangleVertices[0] = point22
                        triangleVertices[1] = point12
                        triangleVertices[2] = point21

                        // reset the cache
                        cache.count = 0

                        // get distance between triangle and mover
                        let distanceOutput = triangleVertices.withUnsafeBufferPointer { vertices in
                            distanceInput.proxyA = b3ShapeProxy(points: vertices.baseAddress, count: 3, radius: 0.0)
                            return b3ShapeDistance(distanceInput, &cache, nil, 0)
                        }

                        if distanceOutput.distance == 0.0 {
                            // deep overlap
                        } else if distanceOutput.distance <= mover.radius {
                            let triangleIndex = 2 * cellIndex + 1
                            let plane = b3Plane(normal: distanceOutput.normal, offset: mover.radius - distanceOutput.distance)
                            planes[Int(planeCount)] = b3PlaneResult(
                                plane: plane, point: distanceOutput.pointA, triangleIndex: triangleIndex, childIndex: 0, materialIndex: Int32(material)
                            )
                            planeCount += 1

                            if planeCount == capacity {
                                return planeCount
                            }
                        }
                    }
                }
            }
        }

        return planeCount
    }
}

/// Create a grid as a height field.
public func b3CreateGrid(_ rowCount: Int32, _ columnCount: Int32, _ scale: b3Vec3, _ makeHoles: Bool) -> UnsafeMutablePointer<b3HeightFieldData>? {
    let heightCount = rowCount * columnCount
    let heights = B3_ALLOC(Float.self, heightCount)!

    for i in 0 ..< Int(rowCount) {
        for j in 0 ..< Int(columnCount) {
            let k = i * Int(columnCount) + j
            heights[k] = 0.0
        }
    }

    let cellCount = (rowCount - 1) * (columnCount - 1)
    let materialIndices = B3_ALLOC(UInt8.self, cellCount)

    for i in 0 ..< Int(rowCount - 1) {
        for j in 0 ..< Int(columnCount - 1) {
            let k = i * Int(columnCount - 1) + j

            if makeHoles && k > 0 && k % 16 == 0 {
                materialIndices![k] = B3_HEIGHT_FIELD_HOLE
            } else {
                materialIndices![k] = 0
            }
        }
    }

    var data = b3HeightFieldDef()
    data.heights = heights
    data.materialIndices = materialIndices
    data.scale = scale
    data.countX = columnCount
    data.countZ = rowCount
    data.globalMinimumHeight = -256.0
    data.globalMaximumHeight = 256.0
    data.clockwiseWinding = false

    let heightField = b3CreateHeightField(data)

    B3_FREE(heights, Float.self, heightCount)
    B3_FREE(materialIndices, UInt8.self, cellCount)

    return heightField
}

/// Create a wave grid as a height field.
public func b3CreateWave(
    _ rowCount: Int32, _ columnCount: Int32, _ scale: b3Vec3, _ rowFrequency: Float, _ columnFrequency: Float, _ makeHoles: Bool
) -> UnsafeMutablePointer<b3HeightFieldData>? {
    let heightCount = rowCount * columnCount
    let heights = B3_ALLOC(Float.self, heightCount)!

    let omegaZ = 2.0 * B3_PI * rowFrequency
    let omegaX = 2.0 * B3_PI * columnFrequency

    var cs = b3CosSin()

    for i in 0 ..< Int(rowCount) {
        cs = b3ComputeCosSin(omegaZ * Float(i))
        let rowHeight = cs.sine

        for j in 0 ..< Int(columnCount) {
            let k = i * Int(columnCount) + j
            cs = b3ComputeCosSin(omegaX * Float(j))
            let columnHeight = cs.sine
            heights[k] = rowHeight * columnHeight
        }
    }

    let cellCount = (rowCount - 1) * (columnCount - 1)
    let materialIndices = B3_ALLOC(UInt8.self, cellCount)

    for i in 0 ..< Int(rowCount - 1) {
        for j in 0 ..< Int(columnCount - 1) {
            let k = i * Int(columnCount - 1) + j

            if makeHoles && k > 0 && k % 16 == 0 {
                materialIndices![k] = B3_HEIGHT_FIELD_HOLE
            } else {
                materialIndices![k] = 0
            }
        }
    }

    var data = b3HeightFieldDef()
    data.heights = heights
    data.materialIndices = materialIndices
    data.scale = scale
    data.countX = columnCount
    data.countZ = rowCount
    data.globalMinimumHeight = -256.0
    data.globalMaximumHeight = 256.0
    data.clockwiseWinding = false

    let heightField = b3CreateHeightField(data)

    B3_FREE(heights, Float.self, heightCount)
    B3_FREE(materialIndices, UInt8.self, cellCount)

    return heightField
}

/// Destroy a height field.
public func b3DestroyHeightField(_ heightField: UnsafeMutablePointer<b3HeightFieldData>?) {
    guard let heightField else {
        return
    }

    b3Free(heightField, Int(heightField.pointee.byteCount))
}
