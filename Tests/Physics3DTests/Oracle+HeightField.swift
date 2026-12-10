//
//  Oracle+HeightField.swift
//  Physics3DTests
//
//  Box3D's height_field.c, as the oracle for Physics3D's: height field
//  blobs come back as their bytes, so a test compares them with Physics3D's
//  byte for byte; the queries take and return Physics3D's types. The
//  internal functions come from CBox3DInternal's height_field_internal.h.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D

/// The bytes of a height field blob, header and arrays.
func blobBytes(_ hf: UnsafePointer<Physics3D.b3HeightFieldData>) -> [UInt8] {
    Array(UnsafeRawBufferPointer(start: UnsafeRawPointer(hf), count: Int(hf.pointee.byteCount)))
}

func blobBytes(_ hf: UnsafePointer<CBox3D.b3HeightFieldData>) -> [UInt8] {
    Array(UnsafeRawBufferPointer(start: UnsafeRawPointer(hf), count: Int(hf.pointee.byteCount)))
}

/// A Physics3D height field blob read as C's.
func asC(_ hf: UnsafePointer<Physics3D.b3HeightFieldData>) -> UnsafePointer<CBox3D.b3HeightFieldData> {
    UnsafeRawPointer(hf).assumingMemoryBound(to: CBox3D.b3HeightFieldData.self)
}

/// A height field definition's inputs, held by arrays.
struct HeightFieldInput {
    var heights: [Float]
    var materials: [UInt8]?
    var scale: Physics3D.b3Vec3
    var countX: Int32
    var countZ: Int32
    var minimum: Float
    var maximum: Float
    var clockwise: Bool

    /// Calls `body` with Physics3D's definition, its pointers into copies of the arrays.
    func withDef<R>(_ body: (Physics3D.b3HeightFieldDef) -> R) -> R {
        var heights = heights
        var materials = materials ?? []
        let hasMaterials = self.materials != nil
        return heights.withUnsafeMutableBufferPointer { h in
            materials.withUnsafeMutableBufferPointer { m in
                body(
                    Physics3D.b3HeightFieldDef(
                        heights: h.baseAddress, materialIndices: hasMaterials ? m.baseAddress : nil, scale: scale, countX: countX,
                        countZ: countZ, globalMinimumHeight: minimum, globalMaximumHeight: maximum, clockwiseWinding: clockwise
                    )
                )
            }
        }
    }
}

extension C {

    // MARK: Height field

    static func b3CreateHeightField(_ input: HeightFieldInput) -> UnsafeMutablePointer<CBox3D.b3HeightFieldData>? {
        input.withDef { def in
            var cDef = CBox3D.b3HeightFieldDef()
            cDef.heights = def.heights
            cDef.materialIndices = def.materialIndices
            cDef.scale = bitcast(def.scale)
            cDef.countX = def.countX
            cDef.countZ = def.countZ
            cDef.globalMinimumHeight = def.globalMinimumHeight
            cDef.globalMaximumHeight = def.globalMaximumHeight
            cDef.clockwiseWinding = def.clockwiseWinding
            return CBox3D.b3CreateHeightField(&cDef)
        }
    }

    static func b3CreateGrid(_ rowCount: Int32, _ columnCount: Int32, _ scale: Physics3D.b3Vec3, _ makeHoles: Bool) -> UnsafeMutablePointer<CBox3D.b3HeightFieldData>? {
        CBox3D.b3CreateGrid(rowCount, columnCount, bitcast(scale), makeHoles)
    }

    static func b3CreateWave(
        _ rowCount: Int32, _ columnCount: Int32, _ scale: Physics3D.b3Vec3, _ rowFrequency: Float, _ columnFrequency: Float, _ makeHoles: Bool
    ) -> UnsafeMutablePointer<CBox3D.b3HeightFieldData>? {
        CBox3D.b3CreateWave(rowCount, columnCount, bitcast(scale), rowFrequency, columnFrequency, makeHoles)
    }

    static func b3GetHeightFieldTriangleCount(_ hf: UnsafePointer<CBox3D.b3HeightFieldData>) -> Int32 {
        CBox3DInternal.b3x_GetHeightFieldTriangleCount(hf)
    }

    static func b3GetHeightFieldCellCorners(_ hf: UnsafePointer<CBox3D.b3HeightFieldData>, _ row: Int32, _ column: Int32) -> [Physics3D.b3Vec3] {
        var corners = [CBox3D.b3Vec3](repeating: CBox3D.b3Vec3(), count: 4)
        CBox3DInternal.b3x_GetHeightFieldCellCorners(hf, row, column, &corners)
        return corners.map { bitcast($0) }
    }

    static func b3GetHeightFieldTriangle(_ hf: UnsafePointer<CBox3D.b3HeightFieldData>, _ triangleIndex: Int32) -> Physics3D.b3Triangle {
        bitcast(CBox3DInternal.b3GetHeightFieldTriangle(hf, triangleIndex))
    }

    static func b3GetHeightFieldMaterial(_ hf: UnsafePointer<CBox3D.b3HeightFieldData>, _ triangleIndex: Int32) -> Int32 {
        CBox3DInternal.b3GetHeightFieldMaterial(hf, triangleIndex)
    }

    static func b3GetHeightFieldNeighborNormal(
        _ hf: UnsafePointer<CBox3D.b3HeightFieldData>, _ triangleIndex: Int32, _ edgeIndex: Int32, _ normal: inout Physics3D.b3Vec3
    ) -> Bool {
        var cNormal: CBox3D.b3Vec3 = bitcast(normal)
        let result = CBox3DInternal.b3GetHeightFieldNeighborNormal(hf, triangleIndex, edgeIndex, &cNormal)
        normal = bitcast(cNormal)
        return result
    }

    static func b3IsHeightFieldVertexConvex(_ hf: UnsafePointer<CBox3D.b3HeightFieldData>, _ triangleIndex: Int32, _ vertexIndex: Int32) -> Bool {
        CBox3DInternal.b3IsHeightFieldVertexConvex(hf, triangleIndex, vertexIndex)
    }

    static func b3GetHeightFieldVertexTriangles(_ hf: UnsafePointer<CBox3D.b3HeightFieldData>, _ vertex: Int32) -> [Int32] {
        var triangles = [Int32](repeating: -7, count: 6)
        let count = CBox3DInternal.b3GetHeightFieldVertexTriangles(hf, vertex, &triangles)
        return Array(triangles.prefix(Int(count)))
    }

    static func b3QuantizeEdgeAngle(_ radians: Float) -> Int8 {
        CBox3DInternal.b3QuantizeEdgeAngle(radians)
    }

    static func b3ComputeHeightFieldAABB(_ hf: UnsafePointer<CBox3D.b3HeightFieldData>, _ transform: Physics3D.b3Transform) -> Physics3D.b3AABB {
        bitcast(CBox3D.b3ComputeHeightFieldAABB(hf, bitcast(transform)))
    }

    static func b3RayCastHeightField(_ hf: UnsafePointer<CBox3D.b3HeightFieldData>, _ input: Physics3D.b3RayCastInput) -> Physics3D.b3CastOutput {
        bitcast(withCPointer(input, CBox3D.b3RayCastInput.self) { CBox3D.b3RayCastHeightField(hf, $0) })
    }

    static func b3ShapeCastHeightField(_ hf: UnsafePointer<CBox3D.b3HeightFieldData>, _ input: Physics3D.b3ShapeCastInput) -> Physics3D.b3CastOutput {
        bitcast(withCPointer(input, CBox3D.b3ShapeCastInput.self) { CBox3D.b3ShapeCastHeightField(hf, $0) })
    }

    static func b3OverlapHeightField(
        _ hf: UnsafePointer<CBox3D.b3HeightFieldData>, _ shapeTransform: Physics3D.b3Transform, _ proxy: Physics3D.b3ShapeProxy
    ) -> Bool {
        withCPointer(proxy, CBox3D.b3ShapeProxy.self) { CBox3D.b3OverlapHeightField(hf, bitcast(shapeTransform), $0) }
    }

    /// A triangle a query reports: its three vertices and index.
    typealias QueriedTriangle = (Physics3D.b3Vec3, Physics3D.b3Vec3, Physics3D.b3Vec3, Int32)

    private final class QueryLog {
        var triangles: [QueriedTriangle] = []
    }

    private static let queryThunk: @convention(c) (CBox3D.b3Vec3, CBox3D.b3Vec3, CBox3D.b3Vec3, Int32, UnsafeMutableRawPointer?) -> Bool = {
        a, b, c, triangleIndex, context in
        let log = Unmanaged<QueryLog>.fromOpaque(context!).takeUnretainedValue()
        log.triangles.append((bitcast(a), bitcast(b), bitcast(c), triangleIndex))
        return true
    }

    /// The triangles Box3D's query reports, in its order.
    static func b3QueryHeightField(_ hf: UnsafePointer<CBox3D.b3HeightFieldData>, _ bounds: Physics3D.b3AABB) -> [QueriedTriangle] {
        let log = QueryLog()
        withExtendedLifetime(log) {
            CBox3D.b3QueryHeightField(hf, bitcast(bounds), queryThunk, Unmanaged.passUnretained(log).toOpaque())
        }
        return log.triangles
    }

    /// The count and the planes, `capacity` of them, the rest as they were.
    static func b3CollideMoverAndHeightField(
        _ planes: inout [Physics3D.b3PlaneResult], _ hf: UnsafePointer<CBox3D.b3HeightFieldData>, _ mover: Physics3D.b3Capsule
    ) -> Int32 {
        var cPlanes: [CBox3D.b3PlaneResult] = planes.map { bitcast($0) }
        let count = withCPointer(mover, CBox3D.b3Capsule.self) {
            CBox3DInternal.b3CollideMoverAndHeightField(&cPlanes, Int32(cPlanes.count), hf, $0)
        }
        planes = cPlanes.map { bitcast($0) }
        return count
    }
}
