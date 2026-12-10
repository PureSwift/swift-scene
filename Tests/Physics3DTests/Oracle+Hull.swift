//
//  Oracle+Hull.swift
//  Physics3DTests
//
//  Box3D's hull.c, as the oracle for Physics3D's: hull blobs come back as
//  their bytes, so a test compares them with Physics3D's byte for byte.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D

/// The bytes of a hull blob, header and arrays.
func blobBytes(_ hull: UnsafePointer<Physics3D.b3HullData>) -> [UInt8] {
    Array(UnsafeRawBufferPointer(start: UnsafeRawPointer(hull), count: Int(hull.pointee.byteCount)))
}

func blobBytes(_ hull: UnsafePointer<CBox3D.b3HullData>) -> [UInt8] {
    Array(UnsafeRawBufferPointer(start: UnsafeRawPointer(hull), count: Int(hull.pointee.byteCount)))
}

/// A C hull blob read as Physics3D's.
func asSwift(_ hull: UnsafeMutablePointer<CBox3D.b3HullData>) -> UnsafePointer<Physics3D.b3HullData> {
    UnsafeRawPointer(hull).assumingMemoryBound(to: Physics3D.b3HullData.self)
}

/// A Physics3D hull blob read as C's.
func asC(_ hull: UnsafePointer<Physics3D.b3HullData>) -> UnsafePointer<CBox3D.b3HullData> {
    UnsafeRawPointer(hull).assumingMemoryBound(to: CBox3D.b3HullData.self)
}

extension C {

    // MARK: Hull

    static func b3CreateHull(_ points: [Physics3D.b3Vec3], _ maxVertexCount: Int32) -> UnsafeMutablePointer<CBox3D.b3HullData>? {
        let cPoints: [CBox3D.b3Vec3] = points.map { reinterpret($0) }
        return CBox3D.b3CreateHull(cPoints, Int32(cPoints.count), maxVertexCount)
    }

    static func b3CloneAndTransformHull(
        _ hull: UnsafePointer<Physics3D.b3HullData>, _ transform: Physics3D.b3Transform, _ scale: Physics3D.b3Vec3
    ) -> UnsafeMutablePointer<CBox3D.b3HullData>? {
        CBox3D.b3CloneAndTransformHull(asC(hull), reinterpret(transform), reinterpret(scale))
    }

    static func b3MakeTransformedBoxHull(_ hx: Float, _ hy: Float, _ hz: Float, _ transform: Physics3D.b3Transform) -> [UInt8] {
        bytes(CBox3D.b3MakeTransformedBoxHull(hx, hy, hz, reinterpret(transform)))
    }

    static func b3MakeScaledBoxHull(_ halfWidths: Physics3D.b3Vec3, _ transform: Physics3D.b3Transform, _ postScale: Physics3D.b3Vec3) -> [UInt8] {
        bytes(CBox3D.b3MakeScaledBoxHull(reinterpret(halfWidths), reinterpret(transform), reinterpret(postScale)))
    }

    static func b3ScaleBox(
        _ halfWidths: inout Physics3D.b3Vec3, _ transform: inout Physics3D.b3Transform, _ postScale: Physics3D.b3Vec3, _ minHalfWidth: Float
    ) {
        var h: CBox3D.b3Vec3 = reinterpret(halfWidths)
        var xf: CBox3D.b3Transform = reinterpret(transform)
        CBox3D.b3ScaleBox(&h, &xf, reinterpret(postScale), minHalfWidth)
        halfWidths = reinterpret(h)
        transform = reinterpret(xf)
    }

    static func b3RayCastHull(_ hull: UnsafePointer<Physics3D.b3HullData>, _ input: Physics3D.b3RayCastInput) -> Physics3D.b3CastOutput {
        var cInput: CBox3D.b3RayCastInput = reinterpret(input)
        let o = CBox3D.b3RayCastHull(asC(hull), &cInput)
        // Field by field: Swift's b3CastOutput is smaller than C's, without the tail padding.
        return Physics3D.b3CastOutput(
            normal: reinterpret(o.normal), point: reinterpret(o.point), fraction: o.fraction, iterations: o.iterations,
            triangleIndex: o.triangleIndex, childIndex: o.childIndex, materialIndex: o.materialIndex, hit: o.hit
        )
    }

    // MARK: 2D hull

    /// The hull count, the sorted input points and the hull points.
    static func b3Hull2D(_ points: [Physics3D.b3Point2D], _ flags: Int32) -> (Int32, [Physics3D.b3Point2D], [Physics3D.b3Point2D]) {
        var pts: [CBox3D.b3Point2D] = points.map { reinterpret($0) }
        var hull = [CBox3D.b3Point2D](repeating: CBox3D.b3Point2D(), count: 2 * max(points.count, 1))
        let count = CBox3D.b3Hull2D(&pts, Int32(pts.count), &hull, flags)
        return (count, pts.map { reinterpret($0) }, Array(hull.prefix(Int(count))).map { reinterpret($0) })
    }

    static func b3SimplifyHull2D(_ hull: [Physics3D.b3Point2D], _ target: Int32) -> (Int32, [Physics3D.b3Point2D]) {
        var pts: [CBox3D.b3Point2D] = hull.map { reinterpret($0) }
        let count = CBox3D.b3SimplifyHull2D(&pts, Int32(pts.count), target)
        return (count, Array(pts.prefix(Int(count))).map { reinterpret($0) })
    }
}
