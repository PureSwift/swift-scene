//
//  Oracle+Mesh.swift
//  Physics3DTests
//
//  Box3D's mesh.c, as the oracle for Physics3D's: mesh blobs come back as
//  their bytes, so a test compares them with Physics3D's byte for byte, and
//  the queries run on each library's own blob.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D

/// The bytes of a mesh blob, header and arrays.
func blobBytes(_ mesh: UnsafePointer<Physics3D.b3MeshData>) -> [UInt8] {
    Array(UnsafeRawBufferPointer(start: UnsafeRawPointer(mesh), count: Int(mesh.pointee.byteCount)))
}

func blobBytes(_ mesh: UnsafePointer<CBox3D.b3MeshData>) -> [UInt8] {
    Array(UnsafeRawBufferPointer(start: UnsafeRawPointer(mesh), count: Int(mesh.pointee.byteCount)))
}

/// A mesh definition's data, owned by the test: vertices (with `stride`
/// bytes between them; 0 for packed), indices and optional materials.
struct MeshInput {
    var vertices: [Physics3D.b3Vec3]
    var indices: [Int32]
    var materials: [UInt8]?
    var stride: Int = 0
    var weldTolerance: Float = 0
    var weldVertices = false
    var useMedianSplit = false
    var identifyEdges = false
    var clockWiseWinding = false

    var triangleCount: Int32 {
        Int32(indices.count / 3)
    }

    /// The vertices laid out with the stride, as bytes; padding is NaN
    /// garbage so a wrong read shows.
    func vertexBytes() -> [Float] {
        let step = stride == 0 ? 3 : stride / 4
        var floats = [Float](repeating: Float(bitPattern: 0x7FC0_DEAD), count: vertices.count * max(step, 3) + 3)
        for (i, v) in vertices.enumerated() {
            floats[i * step + 0] = v.x
            floats[i * step + 1] = v.y
            floats[i * step + 2] = v.z
        }
        return floats
    }

    /// Calls `body` with Physics3D's definition.
    func withDef<R>(_ body: (Physics3D.b3MeshDef) -> R) -> R {
        let floats = vertexBytes()
        let materials = self.materials ?? []
        return floats.withUnsafeBytes { v in
            indices.withUnsafeBufferPointer { i in
                materials.withUnsafeBufferPointer { m in
                    var def = Physics3D.b3MeshDef()
                    def.vertices = v.baseAddress!.assumingMemoryBound(to: Physics3D.b3Vec3.self)
                    def.stride = stride
                    def.indices = i.baseAddress
                    def.materialIndices = self.materials == nil ? nil : m.baseAddress
                    def.weldTolerance = weldTolerance
                    def.vertexCount = Int32(vertices.count)
                    def.triangleCount = triangleCount
                    def.weldVertices = weldVertices
                    def.useMedianSplit = useMedianSplit
                    def.identifyEdges = identifyEdges
                    def.clockWiseWinding = clockWiseWinding
                    return body(def)
                }
            }
        }
    }

    /// Calls `body` with Box3D's definition.
    func withCDef<R>(_ body: (CBox3D.b3MeshDef) -> R) -> R {
        var floats = vertexBytes()
        var indices = self.indices
        var materials = self.materials ?? []
        return floats.withUnsafeMutableBytes { v in
            indices.withUnsafeMutableBufferPointer { i in
                materials.withUnsafeMutableBufferPointer { m in
                    var def = CBox3D.b3MeshDef()
                    def.vertices = v.baseAddress!.assumingMemoryBound(to: CBox3D.b3Vec3.self)
                    def.stride = stride
                    def.indices = i.baseAddress
                    def.materialIndices = self.materials == nil ? nil : m.baseAddress
                    def.weldTolerance = weldTolerance
                    def.vertexCount = Int32(vertices.count)
                    def.triangleCount = triangleCount
                    def.weldVertices = weldVertices
                    def.useMedianSplit = useMedianSplit
                    def.identifyEdges = identifyEdges
                    def.clockWiseWinding = clockWiseWinding
                    return body(def)
                }
            }
        }
    }
}

/// A C mesh blob read as Physics3D's.
func asSwift(_ mesh: UnsafePointer<CBox3D.b3MeshData>) -> UnsafePointer<Physics3D.b3MeshData> {
    UnsafeRawPointer(mesh).assumingMemoryBound(to: Physics3D.b3MeshData.self)
}

/// A Physics3D mesh blob read as C's.
func asC(_ mesh: UnsafePointer<Physics3D.b3MeshData>) -> UnsafePointer<CBox3D.b3MeshData> {
    UnsafeRawPointer(mesh).assumingMemoryBound(to: CBox3D.b3MeshData.self)
}

/// A mesh instance as C's, on a C blob.
func cMesh(_ data: UnsafePointer<CBox3D.b3MeshData>, _ scale: Physics3D.b3Vec3) -> CBox3D.b3Mesh {
    CBox3D.b3Mesh(data: data, scale: reinterpret(scale))
}

/// Collects a query's triangles for `b3QueryMesh`'s C callback.
final class MeshQueryCollector {
    var triangles: [(Physics3D.b3Vec3, Physics3D.b3Vec3, Physics3D.b3Vec3, Int32)] = []
    var stopAfter: Int
    init(stopAfter: Int) {
        self.stopAfter = stopAfter
    }
}

extension C {

    // MARK: Mesh

    /// Box3D's mesh of the input, and the degenerate triangle indices it
    /// wrote (up to `degenerateCapacity`).
    static func b3CreateMesh(_ input: MeshInput, _ degenerateCapacity: Int32) -> (UnsafeMutablePointer<CBox3D.b3MeshData>?, [Int32]) {
        var degenerates = [Int32](repeating: -7, count: Int(max(degenerateCapacity, 1)))
        let mesh = input.withCDef { def in
            var def = def
            return degenerates.withUnsafeMutableBufferPointer { d in
                CBox3D.b3CreateMesh(&def, degenerateCapacity > 0 ? d.baseAddress : nil, degenerateCapacity)
            }
        }
        return (mesh, degenerates)
    }

    static func b3RayCastMesh(_ data: UnsafePointer<CBox3D.b3MeshData>, _ scale: Physics3D.b3Vec3, _ input: Physics3D.b3RayCastInput) -> Physics3D.b3CastOutput {
        var mesh = cMesh(data, scale)
        var cInput: CBox3D.b3RayCastInput = reinterpret(input)
        return fromC(CBox3D.b3RayCastMesh(&mesh, &cInput))
    }

    static func b3ShapeCastMesh(
        _ data: UnsafePointer<CBox3D.b3MeshData>, _ scale: Physics3D.b3Vec3, _ points: [Physics3D.b3Vec3], _ radius: Float,
        _ translation: Physics3D.b3Vec3, _ maxFraction: Float, _ canEncroach: Bool
    ) -> Physics3D.b3CastOutput {
        var mesh = cMesh(data, scale)
        let cPoints: [CBox3D.b3Vec3] = points.map { reinterpret($0) }
        return cPoints.withUnsafeBufferPointer { p in
            var input = CBox3D.b3ShapeCastInput(
                proxy: CBox3D.b3ShapeProxy(points: p.baseAddress, count: Int32(p.count), radius: radius),
                translation: reinterpret(translation), maxFraction: maxFraction, canEncroach: canEncroach
            )
            return fromC(CBox3D.b3ShapeCastMesh(&mesh, &input))
        }
    }

    static func b3OverlapMesh(
        _ data: UnsafePointer<CBox3D.b3MeshData>, _ scale: Physics3D.b3Vec3, _ transform: Physics3D.b3Transform,
        _ points: [Physics3D.b3Vec3], _ radius: Float
    ) -> Bool {
        var mesh = cMesh(data, scale)
        let cPoints: [CBox3D.b3Vec3] = points.map { reinterpret($0) }
        return cPoints.withUnsafeBufferPointer { p in
            var proxy = CBox3D.b3ShapeProxy(points: p.baseAddress, count: Int32(p.count), radius: radius)
            return CBox3D.b3OverlapMesh(&mesh, reinterpret(transform), &proxy)
        }
    }

    static func b3CollideMoverAndMesh(
        _ data: UnsafePointer<CBox3D.b3MeshData>, _ scale: Physics3D.b3Vec3, _ mover: Physics3D.b3Capsule, _ capacity: Int32
    ) -> [Physics3D.b3PlaneResult] {
        var mesh = cMesh(data, scale)
        var capsule: CBox3D.b3Capsule = reinterpret(mover)
        var planes = [CBox3D.b3PlaneResult](repeating: CBox3D.b3PlaneResult(), count: Int(max(capacity, 1)))
        let count = CBox3DInternal.b3CollideMoverAndMesh(&planes, capacity, &mesh, &capsule)
        return planes.prefix(Int(count)).map { reinterpret($0) }
    }

    static func b3QueryMesh(
        _ data: UnsafePointer<CBox3D.b3MeshData>, _ scale: Physics3D.b3Vec3, _ bounds: Physics3D.b3AABB, stopAfter: Int
    ) -> [(Physics3D.b3Vec3, Physics3D.b3Vec3, Physics3D.b3Vec3, Int32)] {
        var mesh = cMesh(data, scale)
        let collector = MeshQueryCollector(stopAfter: stopAfter)
        let context = Unmanaged.passRetained(collector).toOpaque()
        CBox3D.b3QueryMesh(&mesh, reinterpret(bounds), { a, b, c, index, context in
            let collector = Unmanaged<MeshQueryCollector>.fromOpaque(context!).takeUnretainedValue()
            collector.triangles.append((reinterpret(a), reinterpret(b), reinterpret(c), index))
            return collector.triangles.count < collector.stopAfter
        }, context)
        Unmanaged<MeshQueryCollector>.fromOpaque(context).release()
        return collector.triangles
    }

    static func b3GetMeshNeighborNormal(
        _ data: UnsafePointer<CBox3D.b3MeshData>, _ scale: Physics3D.b3Vec3, _ triangleIndex: Int32, _ edgeIndex: Int32
    ) -> (Bool, Physics3D.b3Vec3) {
        var mesh = cMesh(data, scale)
        var normal = CBox3D.b3Vec3(x: 7, y: 7, z: 7)
        let result = CBox3DInternal.b3GetMeshNeighborNormal(&mesh, triangleIndex, edgeIndex, &normal)
        return (result, reinterpret(normal))
    }

    static func b3GetMeshVertexFlag(_ data: UnsafePointer<CBox3D.b3MeshData>, _ scale: Physics3D.b3Vec3, _ triangleIndex: Int32, _ vertexIndex: Int32) -> Int32 {
        var mesh = cMesh(data, scale)
        return CBox3DInternal.b3GetMeshVertexFlag(&mesh, triangleIndex, vertexIndex)
    }

    static func b3IsInMeshVertexRing(
        _ data: UnsafePointer<CBox3D.b3MeshData>, _ scale: Physics3D.b3Vec3, _ triangleIndex: Int32, _ vertexIndex: Int32,
        _ normal: Physics3D.b3Vec3, _ tolerance: Float
    ) -> Bool {
        var mesh = cMesh(data, scale)
        return CBox3DInternal.b3IsInMeshVertexRing(&mesh, triangleIndex, vertexIndex, reinterpret(normal), tolerance)
    }
}
