//
//  Oracle+MeshContact.swift
//  Physics3DTests
//
//  Box3D's mesh_contact.c, as the oracle for Physics3D's: meshes and height
//  fields built by Box3D (and read by both libraries, their blobs being the
//  same bytes, as MeshTests and HeightFieldTests check), hulls and spheres
//  placed against them, and manifolds compared field by field.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D

/// A mesh blob built by Box3D, freed with the scene.
final class ContactMesh {
    let data: UnsafeMutablePointer<CBox3D.b3MeshData>
    let name: String

    init(_ data: UnsafeMutablePointer<CBox3D.b3MeshData>, _ name: String) {
        self.data = data
        self.name = name
    }

    deinit {
        CBox3D.b3DestroyMesh(data)
    }

    var swiftData: UnsafePointer<Physics3D.b3MeshData> {
        asSwift(UnsafePointer(data))
    }

    func swiftMesh(_ scale: Physics3D.b3Vec3) -> Physics3D.b3Mesh {
        Physics3D.b3Mesh(data: swiftData, scale: scale)
    }

    func cMesh(_ scale: Physics3D.b3Vec3) -> CBox3D.b3Mesh {
        CBox3D.b3Mesh(data: data, scale: reinterpret(scale))
    }

    var triangleCount: Int32 {
        data.pointee.triangleCount
    }
}

/// A height field blob built by Box3D.
final class ContactHeightField {
    let data: UnsafeMutablePointer<CBox3D.b3HeightFieldData>
    let name: String

    init(_ data: UnsafeMutablePointer<CBox3D.b3HeightFieldData>, _ name: String) {
        self.data = data
        self.name = name
    }

    deinit {
        CBox3D.b3DestroyHeightField(data)
    }

    var swiftData: UnsafePointer<Physics3D.b3HeightFieldData> {
        UnsafeRawPointer(data).assumingMemoryBound(to: Physics3D.b3HeightFieldData.self)
    }

    var triangleCount: Int32 {
        Physics3D.b3GetHeightFieldTriangleCount(swiftData)
    }
}

/// A hull blob, built by Box3D or a box built by Physics3D in a buffer of its own.
final class ContactHull {
    let raw: UnsafeMutableRawPointer
    let owned: Bool
    let name: String

    init(c: UnsafeMutablePointer<CBox3D.b3HullData>, _ name: String) {
        raw = UnsafeMutableRawPointer(c)
        owned = false
        self.name = name
    }

    init(box: Physics3D.b3BoxHull, _ name: String) {
        let p = UnsafeMutablePointer<Physics3D.b3BoxHull>.allocate(capacity: 1)
        p.initialize(to: box)
        raw = UnsafeMutableRawPointer(p)
        owned = true
        self.name = name
    }

    deinit {
        if owned {
            raw.assumingMemoryBound(to: Physics3D.b3BoxHull.self).deallocate()
        } else {
            CBox3D.b3DestroyHull(raw.assumingMemoryBound(to: CBox3D.b3HullData.self))
        }
    }

    var swift: UnsafePointer<Physics3D.b3HullData> {
        UnsafePointer(raw.assumingMemoryBound(to: Physics3D.b3HullData.self))
    }

    var c: UnsafePointer<CBox3D.b3HullData> {
        UnsafePointer(raw.assumingMemoryBound(to: CBox3D.b3HullData.self))
    }
}

extension Random {

    // MARK: Meshes

    /// A height field as triangles: random heights and diagonals.
    mutating func terrainInput() -> MeshInput {
        let nx = int(1 ... 12)
        let nz = int(1 ... 12)
        let cell = [0.1, 0.5, 1, 2][int(0 ... 3)] as Float
        let roughness = cell * [0, 0.1, 0.5, 1.5][int(0 ... 3)]
        var vertices: [Physics3D.b3Vec3] = []
        for ix in 0 ... nx {
            for iz in 0 ... nz {
                vertices.append(Physics3D.b3Vec3(x: Float(ix - nx / 2) * cell, y: float(-roughness ... roughness), z: Float(iz - nz / 2) * cell))
            }
        }
        var indices: [Int32] = []
        for ix in 0 ..< nx {
            for iz in 0 ..< nz {
                let i1 = Int32(iz + (nz + 1) * ix)
                let i2 = i1 + 1
                let i3 = i2 + Int32(nz + 1)
                let i4 = i3 - 1
                indices += bool() ? [i1, i2, i3, i3, i4, i1] : [i1, i2, i4, i2, i3, i4]
            }
        }
        return MeshInput(vertices: vertices, indices: indices, materials: nil)
    }

    /// A closed lumpy sphere: convex and concave edges.
    mutating func lumpInput() -> MeshInput {
        let rings = int(2 ... 8)
        let segments = int(3 ... 12)
        let radius = float(0.3 ... 4)
        let lumps = radius * [0, 0.05, 0.3][int(0 ... 2)]
        var vertices = [Physics3D.b3Vec3(x: 0, y: radius, z: 0), Physics3D.b3Vec3(x: 0, y: -radius, z: 0)]
        for i in 1 ... rings {
            let theta = Physics3D.B3_PI * Float(i) / Float(rings + 1)
            for j in 0 ..< segments {
                let phi = 2 * Physics3D.B3_PI * Float(j) / Float(segments)
                let rr = radius + float(-lumps ... lumps)
                vertices.append(Physics3D.b3Vec3(
                    x: rr * Physics3D.b3Sin(theta) * Physics3D.b3Cos(phi), y: rr * Physics3D.b3Cos(theta), z: rr * Physics3D.b3Sin(theta) * Physics3D.b3Sin(phi)
                ))
            }
        }
        func v(_ ring: Int, _ seg: Int) -> Int32 {
            Int32(2 + (ring - 1) * segments + (seg % segments))
        }
        var indices: [Int32] = []
        for j in 0 ..< segments {
            indices += [0, v(1, j + 1), v(1, j)]
            indices += [1, v(rings, j), v(rings, j + 1)]
        }
        for i in 1 ..< rings {
            for j in 0 ..< segments {
                indices += [v(i, j), v(i, j + 1), v(i + 1, j + 1)]
                indices += [v(i, j), v(i + 1, j + 1), v(i + 1, j)]
            }
        }
        return MeshInput(vertices: vertices, indices: indices, materials: nil)
    }

    /// Steps, ramps and pits: a terrain whose heights are quantized, with
    /// cliffs and flat runs, and loose triangles above it.
    mutating func stepsInput() -> MeshInput {
        var input = terrainInput()
        let step = float(0.1 ... 1)
        for i in input.vertices.indices {
            input.vertices[i].y = (input.vertices[i].y / step).rounded() * step + (int(0 ... 5) == 0 ? step : 0)
        }
        for _ in 0 ..< int(0 ... 3) {
            let base = Int32(input.vertices.count)
            let c = vec3(-3 ... 3)
            input.vertices += [c, Physics3D.b3Add(c, vec3(-1 ... 1)), Physics3D.b3Add(c, vec3(-1 ... 1))]
            input.indices += [base, base + 1, base + 2]
        }
        return input
    }

    /// A Box3D mesh: from its generators or from a random definition, with
    /// welding and edge identification on or off.
    mutating func contactMesh() -> ContactMesh {
        while true {
            let kind = int(0 ... 9)
            var data: UnsafeMutablePointer<CBox3D.b3MeshData>?
            var name = ""
            switch kind {
            case 0:
                data = CBox3D.b3CreateGridMesh(int32(1 ... 10), int32(1 ... 10), float(0.2 ... 2), int32(0 ... 3), bool())
                name = "grid"
            case 1:
                data = CBox3D.b3CreateWaveMesh(int32(2 ... 12), int32(2 ... 12), float(0.2 ... 1.5), float(0 ... 1), float(0 ... 2), float(0 ... 2))
                name = "wave"
            case 2:
                data = CBox3D.b3CreateTorusMesh(int32(3 ... 16), int32(3 ... 12), float(1 ... 4), float(0.2 ... 1))
                name = "torus"
            case 3:
                data = CBox3D.b3CreateBoxMesh(reinterpret(vec3(-1 ... 1)), reinterpret(vec3(0.2 ... 3)), bool())
                name = "box"
            case 4:
                data = CBox3D.b3CreateHollowBoxMesh(reinterpret(vec3(-1 ... 1)), reinterpret(vec3(0.5 ... 3)))
                name = "hollow box"
            case 5:
                let bottom = float(1 ... 5)
                data = CBox3D.b3CreatePlatformMesh(reinterpret(vec3(-1 ... 1)), float(0.2 ... 2), bottom * float(0.2 ... 1), bottom)
                name = "platform"
            default:
                var input: MeshInput
                switch kind {
                case 6, 7:
                    input = terrainInput()
                    name = "terrain"
                case 8:
                    input = lumpInput()
                    name = "lump"
                default:
                    input = stepsInput()
                    name = "steps"
                }
                input.weldVertices = bool()
                input.weldTolerance = weldVerticesTolerance()
                input.identifyEdges = int(0 ... 3) > 0
                input.clockWiseWinding = int(0 ... 5) == 0
                data = C.b3CreateMesh(input, 0).0
                name += " weld \(input.weldVertices) edges \(input.identifyEdges) cw \(input.clockWiseWinding)"
            }
            if let data, data.pointee.triangleCount > 0 {
                return ContactMesh(data, name)
            }
            if let data {
                CBox3D.b3DestroyMesh(data)
            }
        }
    }

    private mutating func weldVerticesTolerance() -> Float {
        [0, 0.001, 0.01][int(0 ... 2)]
    }

    /// A mesh scale: one, uniform, non-uniform, or with negative components.
    mutating func meshScale() -> Physics3D.b3Vec3 {
        switch int(0 ... 5) {
        case 0, 1:
            return Physics3D.b3Vec3(x: 1, y: 1, z: 1)
        case 2:
            let s = float(0.3 ... 3)
            return Physics3D.b3Vec3(x: s, y: s, z: s)
        case 3:
            return vec3(0.3 ... 3)
        default:
            var s = vec3(0.3 ... 3)
            if bool() { s.x = -s.x }
            if bool() { s.y = -s.y }
            if bool() { s.z = -s.z }
            return s
        }
    }

    /// A Box3D height field: random heights with holes and materials, grids
    /// and waves.
    mutating func contactHeightField() -> ContactHeightField {
        while true {
            var data: UnsafeMutablePointer<CBox3D.b3HeightFieldData>?
            var name = ""
            switch int(0 ... 3) {
            case 0:
                data = C.b3CreateGrid(int32(2 ... 10), int32(2 ... 10), vec3(0.3 ... 2), bool())
                name = "grid"
            case 1:
                data = CBox3D.b3CreateWave(int32(2 ... 12), int32(2 ... 12), reinterpret(vec3(0.3 ... 2)), float(0 ... 2), float(0 ... 2), bool())
                name = "wave"
            default:
                let countX = int32(2 ... 12)
                let countZ = int32(2 ... 12)
                let roughness = float(0 ... 2)
                let terraced = bool()
                var heights = (0 ..< Int(countX * countZ)).map { _ in float(-roughness ... roughness) }
                if terraced {
                    heights = heights.map { ($0 * 2).rounded() / 2 }
                }
                var materials: [UInt8]? = nil
                if bool() {
                    materials = (0 ..< Int((countX - 1) * (countZ - 1))).map { _ in int(0 ... 5) == 0 ? Physics3D.B3_HEIGHT_FIELD_HOLE : UInt8(int(0 ... 3)) }
                }
                let input = HeightFieldInput(
                    heights: heights, materials: materials, scale: vec3(0.3 ... 2), countX: countX, countZ: countZ, minimum: -roughness - 0.1,
                    maximum: roughness + 0.1, clockwise: bool()
                )
                data = C.b3CreateHeightField(input)
                name = "random cw \(input.clockwise) holes \(materials != nil)"
            }
            if let data {
                return ContactHeightField(data, name)
            }
        }
    }

    // MARK: Hulls

    /// A hull: a box, a cylinder, a cone, a rock or random points.
    mutating func contactHull() -> ContactHull {
        while true {
            switch int(0 ... 5) {
            case 0, 1:
                let h = vec3(0.05 ... 1.5)
                let xf = int(0 ... 2) == 0 ? transform(-0.5 ... 0.5) : Physics3D.b3Transform_identity
                return ContactHull(box: Physics3D.b3MakeTransformedBoxHull(h.x, h.y, h.z, xf), "box")
            case 2:
                if let c = CBox3D.b3CreateCylinder(float(0.1 ... 2), float(0.1 ... 1.5), float(-0.5 ... 0.5), int32(3 ... 16)) {
                    return ContactHull(c: c, "cylinder")
                }
            case 3:
                if let c = CBox3D.b3CreateCone(float(0.1 ... 2), float(0.1 ... 1.5), float(0 ... 1), int32(3 ... 16)) {
                    return ContactHull(c: c, "cone")
                }
            case 4:
                if let c = CBox3D.b3CreateRock(float(0.1 ... 2)) {
                    return ContactHull(c: c, "rock")
                }
            default:
                let size = float(0.1 ... 1.5)
                let points: [CBox3D.b3Vec3] = (0 ..< int(4 ... 30)).map { _ in reinterpret(vec3(-size ... size)) }
                if let c = points.withUnsafeBufferPointer({ CBox3D.b3CreateHull($0.baseAddress, Int32($0.count), 64) }) {
                    return ContactHull(c: c, "points")
                }
            }
        }
    }

    // MARK: Placement

    /// A gap from deep overlap to far.
    mutating func contactGap(_ size: Float) -> Float {
        switch int(0 ... 9) {
        case 0: return float(-0.5 * size ... 0)
        case 1: return float(-0.1 ... -0.01)
        case 2, 3, 4: return float(-0.02 ... 0.03)
        case 5: return float(0 ... 0.005)
        case 6, 7: return float(0.02 ... 0.3)
        default: return float(-0.2 * size ... 0.2 * size)
        }
    }

    /// A random triangle of the mesh, scaled.
    mutating func meshTriangle(_ mesh: Physics3D.b3Mesh) -> Physics3D.b3Triangle {
        Physics3D.b3GetMeshTriangle(mesh, int32(0 ... Int(mesh.data!.pointee.triangleCount) - 1))
    }

    /// A random triangle of the height field.
    mutating func heightFieldTriangle(_ hf: UnsafePointer<Physics3D.b3HeightFieldData>) -> Physics3D.b3Triangle {
        Physics3D.b3GetHeightFieldTriangle(hf, int32(0 ... Int(Physics3D.b3GetHeightFieldTriangleCount(hf)) - 1))
    }

    /// A point on the triangle, and its normal.
    mutating func surfacePoint(_ t: Physics3D.b3Triangle) -> (Physics3D.b3Vec3, Physics3D.b3Vec3) {
        var a = float(0 ... 1), b = float(0 ... 1)
        if a + b > 1 {
            a = 1 - a
            b = 1 - b
        }
        if int(0 ... 4) == 0 {
            // On an edge or at a vertex
            if bool() { a = 0 } else { b = 0 }
            if int(0 ... 2) == 0 { a = 0; b = 0 }
        }
        let v = t.vertices
        let p = Physics3D.b3Add(v[0], Physics3D.b3Add(Physics3D.b3MulSV(a, Physics3D.b3Sub(v[1], v[0])), Physics3D.b3MulSV(b, Physics3D.b3Sub(v[2], v[0]))))
        var n = Physics3D.b3MakeNormalFromPoints(v[0], v[1], v[2])
        if Physics3D.b3LengthSquared(n) < 0.5 {
            n = unitVec3()
        }
        return (p, n)
    }

    /// A rotation: identity, about the axis, tilted a little, or random.
    mutating func contactRotation() -> Physics3D.b3Quat {
        switch int(0 ... 4) {
        case 0:
            return Physics3D.b3Quat_identity
        case 1:
            return Physics3D.b3MakeQuatFromAxisAngle(Physics3D.b3Vec3(x: 0, y: 1, z: 0), float(-3.2 ... 3.2))
        case 2:
            return Physics3D.b3MakeQuatFromAxisAngle(unitVec3(), float(-0.05 ... 0.05))
        default:
            return quat()
        }
    }

    /// The hull's pose in the mesh frame, against the mesh's surface or
    /// anywhere about it.
    mutating func hullPose(_ triangle: Physics3D.b3Triangle, _ hull: UnsafePointer<Physics3D.b3HullData>) -> Physics3D.b3Transform {
        let q = contactRotation()
        if int(0 ... 9) == 0 {
            return Physics3D.b3Transform(p: vec3(-6 ... 6), q: q)
        }
        var (p, n) = surfacePoint(triangle)
        if int(0 ... 3) == 0 {
            // Off the face normal
            n = Physics3D.b3Normalize(Physics3D.b3Add(n, vec3(-0.7 ... 0.7)))
            if Physics3D.b3LengthSquared(n) < 0.5 {
                n = unitVec3()
            }
        }
        let d = Physics3D.b3InvRotateVector(q, Physics3D.b3Neg(n))
        let points = Physics3D.b3GetHullPoints(hull)!
        let s = points[Int(Physics3D.b3FindHullSupportVertex(hull, d))]
        let size = Physics3D.b3Length(Physics3D.b3Sub(hull.pointee.aabb.upperBound, hull.pointee.aabb.lowerBound))
        let target = Physics3D.b3MulAdd(p, contactGap(size), n)
        return Physics3D.b3Transform(p: Physics3D.b3Sub(target, Physics3D.b3RotateVector(q, s)), q: q)
    }

    /// A sphere in its frame and the frame's pose in the mesh frame.
    mutating func spherePose(_ triangle: Physics3D.b3Triangle) -> (Physics3D.b3Sphere, Physics3D.b3Transform) {
        let sphere = Physics3D.b3Sphere(center: int(0 ... 2) == 0 ? Physics3D.b3Vec3_zero : vec3(-1 ... 1), radius: float(0.02 ... 1.5))
        let q = contactRotation()
        if int(0 ... 9) == 0 {
            return (sphere, Physics3D.b3Transform(p: vec3(-6 ... 6), q: q))
        }
        var (p, n) = surfacePoint(triangle)
        if int(0 ... 3) == 0 {
            n = Physics3D.b3Normalize(Physics3D.b3Add(n, vec3(-0.7 ... 0.7)))
            if Physics3D.b3LengthSquared(n) < 0.5 {
                n = unitVec3()
            }
        }
        let center = Physics3D.b3MulAdd(p, sphere.radius + contactGap(2 * sphere.radius), n)
        return (sphere, Physics3D.b3Transform(p: Physics3D.b3Sub(center, Physics3D.b3RotateVector(q, sphere.center)), q: q))
    }
}

/// Manifolds filled with the same random bytes, so that a field one side
/// leaves alone and the other writes shows.
func randomManifolds(_ r: inout Random, _ count: Int) -> [Physics3D.b3Manifold] {
    var manifolds = [Physics3D.b3Manifold](repeating: Physics3D.b3Manifold(), count: count)
    manifolds.withUnsafeMutableBytes { raw in
        for i in stride(from: 0, to: raw.count - 7, by: 8) {
            raw.storeBytes(of: r.next() & 0x3F7F_FFFF_3F7F_FFFF, toByteOffset: i, as: UInt64.self)
        }
    }
    return manifolds
}

/// Whether two manifold points are the same, field for field.
func sameManifoldPoint(_ a: Physics3D.b3ManifoldPoint, _ b: Physics3D.b3ManifoldPoint) -> Bool {
    sameWords(a.anchorA, b.anchorA) && sameWords(a.anchorB, b.anchorB) && same(a.separation, b.separation) && same(a.normalImpulse, b.normalImpulse)
        && same(a.totalNormalImpulse, b.totalNormalImpulse) && same(a.normalVelocity, b.normalVelocity) && same(a.baseSeparation, b.baseSeparation)
        && a.featureId == b.featureId && a.triangleIndex == b.triangleIndex && a.persisted == b.persisted && a.triangleFeature == b.triangleFeature
        && a.meshFlags == b.meshFlags
}

/// Whether two manifolds are the same, field for field, every point slot.
func sameManifold(_ a: Physics3D.b3Manifold, _ b: Physics3D.b3Manifold) -> Bool {
    for i in 0 ..< 4 where !sameManifoldPoint(a.points[i], b.points[i]) {
        return false
    }
    return sameWords(a.normal, b.normal) && same(a.twistImpulse, b.twistImpulse) && sameWords(a.frictionImpulse, b.frictionImpulse)
        && sameWords(a.rollingImpulse, b.rollingImpulse) && a.pointCount == b.pointCount
}

func describe(_ m: Physics3D.b3Manifold) -> String {
    var text = "n \(m.normal) count \(m.pointCount)\n"
    for i in 0 ..< Int(max(0, min(4, m.pointCount))) {
        let p = m.points[i]
        text += "  \(p.anchorA) sep \(p.separation) id \(p.featureId) tri \(p.triangleIndex) f \(p.triangleFeature) flags \(p.meshFlags)\n"
    }
    return text
}

extension C {

    // MARK: Mesh contact

    static func b3CollideMeshAndHull(
        _ manifolds: inout [Physics3D.b3Manifold], _ capacity: Int32, _ mesh: CBox3D.b3Mesh, _ hull: UnsafePointer<CBox3D.b3HullData>,
        _ transformBtoA: Physics3D.b3Transform, _ enableSpeculative: Bool, _ handleGhosts: Bool
    ) -> Int32 {
        var mesh = mesh
        return manifolds.withUnsafeMutableBufferPointer { m in
            m.baseAddress!.withMemoryRebound(to: CBox3D.b3Manifold.self, capacity: m.count) {
                CBox3D.b3CollideMeshAndHull($0, capacity, &mesh, hull, reinterpret(transformBtoA), enableSpeculative, handleGhosts)
            }
        }
    }

    static func b3CollideMeshAndSphere(
        _ manifolds: inout [Physics3D.b3Manifold], _ capacity: Int32, _ mesh: CBox3D.b3Mesh, _ sphere: Physics3D.b3Sphere,
        _ transformBtoA: Physics3D.b3Transform, _ enableSpeculative: Bool, _ handleGhosts: Bool
    ) -> Int32 {
        var mesh = mesh
        var cSphere: CBox3D.b3Sphere = reinterpret(sphere)
        return manifolds.withUnsafeMutableBufferPointer { m in
            m.baseAddress!.withMemoryRebound(to: CBox3D.b3Manifold.self, capacity: m.count) {
                CBox3D.b3CollideMeshAndSphere($0, capacity, &mesh, &cSphere, reinterpret(transformBtoA), enableSpeculative, handleGhosts)
            }
        }
    }
}

// MARK: Mesh triangles

/// Shape A of a mesh contact: a mesh (with a scale) or a height field, as
/// Physics3D's shape and Box3D's, and the owner of its blob.
struct ContactShapeA {
    var shape: Physics3D.b3Shape
    var owner: AnyObject
    var name: String

    var cShape: CBox3DInternal.b3Shape {
        bitcast(shape)
    }

    var triangleCount: Int32 {
        shape.type == Physics3D.b3_meshShape ? shape.mesh.data!.pointee.triangleCount : Physics3D.b3GetHeightFieldTriangleCount(shape.heightField!)
    }

    /// Whether the triangle is in a height field hole, which has no triangle.
    func isHole(_ index: Int32) -> Bool {
        guard shape.type == Physics3D.b3_heightShape, let materials = Physics3D.b3GetHeightFieldMaterialIndices(shape.heightField!) else {
            return false
        }
        return materials[Int(index >> 1)] == Physics3D.B3_HEIGHT_FIELD_HOLE
    }

    /// A random triangle index, not in a hole.
    func randomIndex(_ r: inout Random) -> Int32 {
        while true {
            let index = r.int32(0 ... Int(triangleCount) - 1)
            if !isHole(index) {
                return index
            }
        }
    }

    func triangle(_ index: Int32) -> Physics3D.b3Triangle {
        shape.type == Physics3D.b3_meshShape ? Physics3D.b3GetMeshTriangle(shape.mesh, index) : Physics3D.b3GetHeightFieldTriangle(shape.heightField!, index)
    }

    /// The triangles overlapping a box in the shape's frame, as the queries find them.
    func query(_ bounds: Physics3D.b3AABB) -> [Int32] {
        var indices: [Int32] = []
        if shape.type == Physics3D.b3_meshShape {
            Physics3D.b3QueryMesh(shape.mesh, bounds) { _, _, _, index in
                indices.append(index)
                return true
            }
        } else {
            Physics3D.b3QueryHeightField(shape.heightField!, bounds) { _, _, _, index in
                indices.append(index)
                return true
            }
        }
        return indices
    }
}

extension Random {

    mutating func contactShapeA() -> ContactShapeA {
        var shape = Physics3D.b3Shape()
        if int(0 ... 2) > 0 {
            let mesh = contactMesh()
            shape.type = Physics3D.b3_meshShape
            shape.mesh = mesh.swiftMesh(meshScale())
            return ContactShapeA(shape: shape, owner: mesh, name: "mesh \(mesh.name) scale \(shape.mesh.scale)")
        }
        var hf = contactHeightField()
        while hasNoTriangle(hf) {
            hf = contactHeightField()
        }
        shape.type = Physics3D.b3_heightShape
        shape.heightField = hf.swiftData
        return ContactShapeA(shape: shape, owner: hf, name: "height field \(hf.name)")
    }

    private func hasNoTriangle(_ hf: ContactHeightField) -> Bool {
        guard let materials = Physics3D.b3GetHeightFieldMaterialIndices(hf.swiftData) else {
            return false
        }
        return (0 ..< Int(hf.triangleCount / 2)).allSatisfy { materials[$0] == Physics3D.B3_HEIGHT_FIELD_HOLE }
    }

    /// A capsule in its frame and the frame's pose in shape A's frame.
    mutating func capsulePose(_ triangle: Physics3D.b3Triangle) -> (Physics3D.b3Capsule, Physics3D.b3Transform) {
        let (sphere, pose) = spherePose(triangle)
        let length: Float = [0, float(0 ... 0.01), float(0.1 ... 2), float(0.1 ... 2)][int(0 ... 3)]
        var direction = unitVec3()
        if int(0 ... 2) == 0 {
            // Lying along the surface
            let (_, n) = surfacePoint(triangle)
            let local = Physics3D.b3InvRotateVector(pose.q, n)
            direction = Physics3D.b3Sub(direction, Physics3D.b3MulSV(Physics3D.b3Dot(direction, local), local))
            direction = Physics3D.b3LengthSquared(direction) > 0.01 ? Physics3D.b3Normalize(direction) : unitVec3()
        }
        let c1 = Physics3D.b3MulSub(sphere.center, 0.5 * length, direction)
        let c2 = Physics3D.b3MulAdd(sphere.center, 0.5 * length, direction)
        return (Physics3D.b3Capsule(center1: c1, center2: c2, radius: sphere.radius), pose)
    }
}

/// A cluster and its points, copied out of an arena.
struct ClusterCopy {
    var manifoldNormal: Physics3D.b3Vec3
    var triangleNormal: Physics3D.b3Vec3
    var pointCapacity: Int32
    var pointCount: Int32
    var points: [Physics3D.b3LocalManifoldPoint]

    init(_ c: Physics3D.b3Cluster) {
        manifoldNormal = c.manifoldNormal
        triangleNormal = c.triangleNormal
        pointCapacity = c.pointCapacity
        pointCount = c.pointCount
        points = (0 ..< Int(max(0, c.pointCount))).map { c.points![$0] }
    }

    init(_ c: CBox3DInternal.b3Cluster) {
        manifoldNormal = bitcast(c.manifoldNormal)
        triangleNormal = bitcast(c.triangleNormal)
        pointCapacity = c.pointCapacity
        pointCount = c.pointCount
        points = (0 ..< Int(max(0, c.pointCount))).map { bitcast(c.points![$0]) }
    }

    func isSame(_ o: ClusterCopy) -> Bool {
        guard sameWords(manifoldNormal, o.manifoldNormal), sameWords(triangleNormal, o.triangleNormal), pointCapacity == o.pointCapacity,
              pointCount == o.pointCount
        else {
            return false
        }
        for (a, b) in zip(points, o.points) where !sameLocalPoint(a, b) {
            return false
        }
        return true
    }
}

/// Whether two local manifold points are the same, field for field.
func sameLocalPoint(_ a: Physics3D.b3LocalManifoldPoint, _ b: Physics3D.b3LocalManifoldPoint) -> Bool {
    sameWords(a.point, b.point) && same(a.separation, b.separation) && bytes(a.pair) == bytes(b.pair) && a.triangleIndex == b.triangleIndex
        && a.triangleFeature == b.triangleFeature && a.meshFlags == b.meshFlags
}

/// Whether two triangle caches are the same: the index and the union's
/// meaningful bytes (the simplex cache's tail padding is never written).
func sameTriangleCache(_ a: Physics3D.b3TriangleCache, _ b: CBox3DInternal.b3TriangleCache) -> Bool {
    a.triangleIndex == b.triangleIndex && Array(bytes(a.cache).prefix(14)) == Array(bytes(b.cache).prefix(14))
}

#if arch(arm64)

extension C {

    /// Box3D's b3CollideMeshTriangles (copied into CBox3DInternal) with a
    /// task context of NULL, on an arena of its own.
    static func b3CollideMeshTriangles(
        _ shapeA: Physics3D.b3Shape, _ shapeB: Physics3D.b3Shape, _ transformAtoB: Physics3D.b3Transform,
        _ caches: inout [CBox3DInternal.b3TriangleCache], _ enableSpeculative: Bool, _ handleGhosts: Bool, _ isFast: Bool,
        _ manifoldCapacity: Int32, _ arenaCapacity: Int32
    ) -> [ClusterCopy] {
        var a: CBox3DInternal.b3Shape = bitcast(shapeA)
        var b: CBox3DInternal.b3Shape = bitcast(shapeB)
        var arena = CBox3DInternal.b3CreateArena(arenaCapacity)
        var clusters: UnsafeMutablePointer<CBox3DInternal.b3Cluster>? = UnsafeMutablePointer(bitPattern: 0x10)
        let count = caches.withUnsafeMutableBufferPointer {
            CBox3DInternal.b3x_CollideMeshTriangles(
                &clusters, &a, &b, bitcast(transformAtoB), $0.baseAddress, Int32($0.count), enableSpeculative, handleGhosts, isFast,
                manifoldCapacity, &arena
            )
        }
        precondition(count == 0 || clusters != nil)
        let copies = (0 ..< Int(count)).map { ClusterCopy(clusters![$0]) }
        CBox3DInternal.b3DestroyArena(&arena)
        return copies
    }
}

#endif

/// Physics3D's b3CollideMeshTriangles, on an arena of its own.
func collideMeshTriangles(
    _ shapeA: Physics3D.b3Shape, _ shapeB: Physics3D.b3Shape, _ transformAtoB: Physics3D.b3Transform, _ caches: inout [Physics3D.b3TriangleCache],
    _ enableSpeculative: Bool, _ handleGhosts: Bool, _ isFast: Bool, _ manifoldCapacity: Int32, _ arenaCapacity: Int32
) -> [ClusterCopy] {
    var arena = Physics3D.b3CreateArena(arenaCapacity)
    var clusters: UnsafeMutablePointer<Physics3D.b3Cluster>? = UnsafeMutablePointer(bitPattern: 0x10)
    let count = caches.withUnsafeMutableBufferPointer {
        Physics3D.b3CollideMeshTriangles(
            &clusters, shapeA, shapeB, transformAtoB, $0.baseAddress, Int32($0.count), enableSpeculative, handleGhosts, isFast, manifoldCapacity, nil, &arena
        )
    }
    precondition(count == 0 || clusters != nil)
    let copies = (0 ..< Int(count)).map { ClusterCopy(clusters![$0]) }
    Physics3D.b3DestroyArena(&arena)
    return copies
}
