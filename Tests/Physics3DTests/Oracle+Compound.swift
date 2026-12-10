//
//  Oracle+Compound.swift
//  Physics3DTests
//
//  Box3D's compound.c and the shape.c functions on a b3Shape, as the oracle
//  for Physics3D's. A `CompoundFixture` builds the same random compound
//  definition twice, once over Physics3D's hulls and meshes and once over
//  Box3D's (whose blobs are the same bytes), and bakes each with its own
//  library; the blobs hold no pointers, so they compare byte for byte, and
//  the queries run on each library's own blob. A shape is Physics3D's
//  `b3Shape`, handed to Box3D as `b3x_Shape`, a copy of shape.h's, with
//  its union pointer swapped for Box3D's blob.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D

/// The bytes of a compound blob.
func blobBytes(_ compound: UnsafePointer<Physics3D.b3CompoundData>) -> [UInt8] {
    Array(UnsafeRawBufferPointer(start: UnsafeRawPointer(compound), count: Int(compound.pointee.byteCount)))
}

func blobBytes(_ compound: UnsafePointer<CBox3D.b3CompoundData>) -> [UInt8] {
    Array(UnsafeRawBufferPointer(start: UnsafeRawPointer(compound), count: Int(compound.pointee.byteCount)))
}

/// The offset of a pointer into a blob from the blob's start, or nil for a nil pointer.
func blobOffset(_ pointer: UnsafeRawPointer?, _ base: UnsafeRawPointer) -> Int? {
    pointer.map { $0 - base }
}

/// A random compound definition, built over both libraries' hulls and meshes, and baked by both.
final class CompoundFixture {
    var swiftHulls: [UnsafeMutablePointer<Physics3D.b3HullData>] = []
    var cHulls: [UnsafeMutablePointer<CBox3D.b3HullData>] = []
    var swiftMeshes: [UnsafeMutablePointer<Physics3D.b3MeshData>] = []
    var cMeshes: [UnsafeMutablePointer<CBox3D.b3MeshData>] = []
    var materialBuffers: [UnsafeMutablePointer<Physics3D.b3SurfaceMaterial>] = []

    var capsules: [Physics3D.b3CompoundCapsuleDef] = []
    /// Hull definitions, with the hull as an index into the pools.
    var hulls: [(hull: Int, transform: Physics3D.b3Transform, material: Physics3D.b3SurfaceMaterial)] = []
    /// Mesh definitions, with the mesh as an index into the pools and the materials as a buffer.
    var meshes: [(mesh: Int, transform: Physics3D.b3Transform, scale: Physics3D.b3Vec3, materials: UnsafeMutablePointer<Physics3D.b3SurfaceMaterial>, count: Int32)] = []
    var spheres: [Physics3D.b3CompoundSphereDef] = []

    var ours: UnsafeMutablePointer<Physics3D.b3CompoundData>?
    var theirs: UnsafeMutablePointer<CBox3D.b3CompoundData>?

    /// Whether the two libraries built the same hull and mesh blobs, which the compound copies.
    var poolsAgree = true

    var childCount: Int32 {
        Int32(capsules.count + hulls.count + meshes.count + spheres.count)
    }

    init(_ r: inout Random) {
        // Materials, few, so definitions share them.
        let materialPool = (0 ..< r.int(1 ... 4)).map { _ in r.material() }
        func material() -> Physics3D.b3SurfaceMaterial {
            materialPool[r.int(0 ... materialPool.count - 1)]
        }

        // Hulls, some built twice from the same points: equal content at distinct addresses.
        for _ in 0 ..< r.int(1 ... 4) {
            let count = r.int(4 ... 40)
            let scale = r.float(0.1 ... 2)
            let center = r.vec3(-1 ... 1)
            let points = (0 ..< count).map { _ in Physics3D.b3Add(center, r.vec3(-scale ... scale)) }
            let maxVertexCount = Int32([8, 16, 32, 64][r.int(0 ... 3)])
            for _ in 0 ..< (r.int(0 ... 2) == 0 ? 2 : 1) {
                guard let ours = points.withUnsafeBufferPointer({ Physics3D.b3CreateHull($0.baseAddress!, Int32(count), maxVertexCount) }),
                    let theirs = C.b3CreateHull(points, maxVertexCount)
                else {
                    continue
                }
                poolsAgree = poolsAgree && blobBytes(ours) == blobBytes(theirs)
                swiftHulls.append(ours)
                cHulls.append(theirs)
            }
        }

        // Meshes, from the generators and from definitions, some built twice.
        for _ in 0 ..< r.int(1 ... 3) {
            let seed = r.next()
            for _ in 0 ..< (r.int(0 ... 2) == 0 ? 2 : 1) {
                var meshRandom = Random(seed: seed)
                let (ours, theirs) = CompoundFixture.mesh(&meshRandom)
                guard let ours, let theirs else {
                    continue
                }
                if ours.pointee.materialCount < 1 {
                    Physics3D.b3DestroyMesh(ours)
                    CBox3D.b3DestroyMesh(theirs)
                    continue
                }
                poolsAgree = poolsAgree && blobBytes(ours) == blobBytes(theirs)
                swiftMeshes.append(ours)
                cMeshes.append(theirs)
            }
        }

        let capsuleCount = r.int(0 ... 6)
        let hullCount = swiftHulls.isEmpty ? 0 : r.int(0 ... 6)
        let meshCount = swiftMeshes.isEmpty ? 0 : r.int(0 ... 3)
        var sphereCount = r.int(0 ... 6)
        if capsuleCount + hullCount + meshCount + sphereCount == 0 {
            sphereCount = 1
        }

        for _ in 0 ..< capsuleCount {
            var capsule = r.capsule()
            let offset = r.vec3(-4 ... 4)
            capsule.center1 = Physics3D.b3Add(capsule.center1, offset)
            capsule.center2 = Physics3D.b3Add(capsule.center2, offset)
            capsules.append(Physics3D.b3CompoundCapsuleDef(capsule: capsule, material: material()))
        }
        for _ in 0 ..< hullCount {
            hulls.append((r.int(0 ... swiftHulls.count - 1), r.transform(-4 ... 4), material()))
        }
        for _ in 0 ..< meshCount {
            let index = r.int(0 ... swiftMeshes.count - 1)
            let count = swiftMeshes[index].pointee.materialCount
            let buffer = UnsafeMutablePointer<Physics3D.b3SurfaceMaterial>.allocate(capacity: Int(count))
            for i in 0 ..< Int(count) {
                buffer[i] = r.int(0 ... 2) == 0 ? r.material() : material()
            }
            materialBuffers.append(buffer)
            var scale = r.vec3(0.3 ... 2.5)
            switch r.int(0 ... 3) {
            case 0: scale = Physics3D.b3Vec3(x: 1, y: 1, z: 1)
            case 1: scale.x = -scale.x
            case 2:
                scale.x = -scale.x
                scale.z = -scale.z
            default: break
            }
            meshes.append((index, r.transform(-4 ... 4), scale, buffer, count))
        }
        for _ in 0 ..< sphereCount {
            var sphere = r.sphere()
            sphere.center = Physics3D.b3Add(sphere.center, r.vec3(-4 ... 4))
            spheres.append(Physics3D.b3CompoundSphereDef(sphere: sphere, material: material()))
        }

        ours = bakeOurs()
        theirs = bakeTheirs()
    }

    deinit {
        if let ours {
            Physics3D.b3DestroyCompound(ours)
        }
        if let theirs {
            CBox3D.b3DestroyCompound(theirs)
        }
        swiftHulls.forEach { Physics3D.b3DestroyHull($0) }
        cHulls.forEach { CBox3D.b3DestroyHull($0) }
        swiftMeshes.forEach { Physics3D.b3DestroyMesh($0) }
        cMeshes.forEach { CBox3D.b3DestroyMesh($0) }
        materialBuffers.forEach { $0.deallocate() }
    }

    /// A mesh from a generator or from a random definition, by both libraries.
    private static func mesh(_ r: inout Random) -> (UnsafeMutablePointer<Physics3D.b3MeshData>?, UnsafeMutablePointer<CBox3D.b3MeshData>?) {
        switch r.int(0 ... 5) {
        case 0:
            let x = Int32(r.int(1 ... 12))
            let z = Int32(r.int(1 ... 12))
            let w = r.float(0.2 ... 1.5)
            let m = Int32([1, 3, 7][r.int(0 ... 2)])
            let e = r.bool()
            return (Physics3D.b3CreateGridMesh(x, z, w, m, e), CBox3D.b3CreateGridMesh(x, z, w, m, e))
        case 1:
            let x = Int32(r.int(1 ... 12))
            let z = Int32(r.int(1 ... 12))
            let w = r.float(0.2 ... 1.5)
            let a = r.float(0 ... 1)
            let f1 = r.float(0 ... 0.5)
            let f2 = r.float(0 ... 0.5)
            return (Physics3D.b3CreateWaveMesh(x, z, w, a, f1, f2), CBox3D.b3CreateWaveMesh(x, z, w, a, f1, f2))
        case 2:
            let radial = Int32(r.int(3 ... 16))
            let tubular = Int32(r.int(3 ... 16))
            let radius = r.float(0.5 ... 3)
            let thickness = r.float(0.05 ... 0.45) * radius
            return (Physics3D.b3CreateTorusMesh(radial, tubular, radius, thickness), CBox3D.b3CreateTorusMesh(radial, tubular, radius, thickness))
        case 3:
            let center = r.vec3(-2 ... 2)
            let extent = r.vec3(0.1 ... 2)
            let e = r.bool()
            return (Physics3D.b3CreateBoxMesh(center, extent, e), CBox3D.b3CreateBoxMesh(reinterpret(center), reinterpret(extent), e))
        case 4:
            let center = r.vec3(-2 ... 2)
            let h = r.float(0.1 ... 2)
            let top = r.float(0.1 ... 2)
            let bottom = r.float(0.1 ... 2)
            return (Physics3D.b3CreatePlatformMesh(center, h, top, bottom), CBox3D.b3CreatePlatformMesh(reinterpret(center), h, top, bottom))
        default:
            // A random soup with materials.
            let pointCount = r.int(3 ... 40)
            let vertices = (0 ..< pointCount).map { _ in r.vec3(-2 ... 2) }
            var indices: [Int32] = []
            for _ in 0 ..< r.int(1 ... 40) {
                indices += (0 ..< 3).map { _ in r.int32(0 ... pointCount - 1) }
            }
            let materialCount = r.int(1 ... 5)
            let materials = r.bool() ? (0 ..< indices.count / 3).map { _ in UInt8(r.int(0 ... materialCount - 1)) } : nil
            var input = MeshInput(vertices: vertices, indices: indices, materials: materials)
            input.weldVertices = r.bool()
            input.identifyEdges = r.bool()
            let ours = input.withDef { Physics3D.b3CreateMesh($0, nil, 0) }
            let theirs = C.b3CreateMesh(input, 0).0
            return (ours, theirs)
        }
    }

    private func bakeOurs() -> UnsafeMutablePointer<Physics3D.b3CompoundData>? {
        let capsuleDefs = UnsafeMutablePointer<Physics3D.b3CompoundCapsuleDef>.allocate(capacity: max(capsules.count, 1))
        let hullDefs = UnsafeMutablePointer<Physics3D.b3CompoundHullDef>.allocate(capacity: max(hulls.count, 1))
        let meshDefs = UnsafeMutablePointer<Physics3D.b3CompoundMeshDef>.allocate(capacity: max(meshes.count, 1))
        let sphereDefs = UnsafeMutablePointer<Physics3D.b3CompoundSphereDef>.allocate(capacity: max(spheres.count, 1))
        defer {
            capsuleDefs.deallocate()
            hullDefs.deallocate()
            meshDefs.deallocate()
            sphereDefs.deallocate()
        }
        for (i, c) in capsules.enumerated() {
            capsuleDefs[i] = c
        }
        for (i, h) in hulls.enumerated() {
            hullDefs[i] = Physics3D.b3CompoundHullDef(hull: UnsafePointer(swiftHulls[h.hull]), transform: h.transform, material: h.material)
        }
        for (i, m) in meshes.enumerated() {
            meshDefs[i] = Physics3D.b3CompoundMeshDef(
                meshData: UnsafePointer(swiftMeshes[m.mesh]), transform: m.transform, scale: m.scale, materials: UnsafePointer(m.materials), materialCount: m.count
            )
        }
        for (i, s) in spheres.enumerated() {
            sphereDefs[i] = s
        }
        let def = Physics3D.b3CompoundDef(
            capsules: capsuleDefs, capsuleCount: Int32(capsules.count), hulls: hullDefs, hullCount: Int32(hulls.count),
            meshes: meshDefs, meshCount: Int32(meshes.count), spheres: sphereDefs, sphereCount: Int32(spheres.count)
        )
        return Physics3D.b3CreateCompound(def)
    }

    private func bakeTheirs() -> UnsafeMutablePointer<CBox3D.b3CompoundData>? {
        let capsuleDefs = UnsafeMutablePointer<CBox3D.b3CompoundCapsuleDef>.allocate(capacity: max(capsules.count, 1))
        let hullDefs = UnsafeMutablePointer<CBox3D.b3CompoundHullDef>.allocate(capacity: max(hulls.count, 1))
        let meshDefs = UnsafeMutablePointer<CBox3D.b3CompoundMeshDef>.allocate(capacity: max(meshes.count, 1))
        let sphereDefs = UnsafeMutablePointer<CBox3D.b3CompoundSphereDef>.allocate(capacity: max(spheres.count, 1))
        defer {
            capsuleDefs.deallocate()
            hullDefs.deallocate()
            meshDefs.deallocate()
            sphereDefs.deallocate()
        }
        for (i, c) in capsules.enumerated() {
            capsuleDefs[i] = bitcast(c)
        }
        for (i, h) in hulls.enumerated() {
            var def = CBox3D.b3CompoundHullDef()
            def.hull = UnsafePointer(cHulls[h.hull])
            def.transform = bitcast(h.transform)
            def.material = bitcast(h.material)
            hullDefs[i] = def
        }
        for (i, m) in meshes.enumerated() {
            var def = CBox3D.b3CompoundMeshDef()
            def.meshData = UnsafePointer(cMeshes[m.mesh])
            def.transform = bitcast(m.transform)
            def.scale = bitcast(m.scale)
            def.materials = UnsafeRawPointer(m.materials).assumingMemoryBound(to: CBox3D.b3SurfaceMaterial.self)
            def.materialCount = m.count
            meshDefs[i] = def
        }
        for (i, s) in spheres.enumerated() {
            sphereDefs[i] = bitcast(s)
        }
        var def = CBox3D.b3CompoundDef(
            capsules: capsuleDefs, capsuleCount: Int32(capsules.count), hulls: hullDefs, hullCount: Int32(hulls.count),
            meshes: meshDefs, meshCount: Int32(meshes.count), spheres: sphereDefs, sphereCount: Int32(spheres.count)
        )
        return CBox3D.b3CreateCompound(&def)
    }
}

extension Random {

    /// A surface material, its padding zero.
    mutating func material() -> Physics3D.b3SurfaceMaterial {
        Physics3D.b3SurfaceMaterial(
            friction: float(0 ... 1), restitution: float(0 ... 1), rollingResistance: float(0 ... 1), tangentVelocity: vec3(-1 ... 1),
            userMaterialId: next(), customColor: UInt32(truncatingIfNeeded: next()), padding: 0
        )
    }
}

/// Collects a compound query's children for Box3D's callback.
final class CompoundQueryCollector {
    var children: [Int32] = []
    var stopAfter: Int
    init(stopAfter: Int) {
        self.stopAfter = stopAfter
    }
}

/// A shape as Box3D's `b3x_Shape`: the same bytes, with the union's pointer
/// (hull, mesh data, height field or compound) swapped for `pointer`.
func cShape(_ shape: Physics3D.b3Shape, _ pointer: UnsafeRawPointer?) -> CBox3DInternal.b3x_Shape {
    var c: CBox3DInternal.b3x_Shape = bitcast(shape)
    if let pointer {
        withUnsafeMutableBytes(of: &c) { raw in
            raw.storeBytes(of: pointer, toByteOffset: Int(CBox3DInternal.b3x_ShapeUnionOffset()), as: UnsafeRawPointer.self)
        }
    }
    return c
}

extension C {

    // MARK: Compound

    static func b3RayCastCompound(_ compound: UnsafePointer<CBox3D.b3CompoundData>, _ input: Physics3D.b3RayCastInput) -> Physics3D.b3CastOutput {
        fromC(withCPointer(input, CBox3D.b3RayCastInput.self) { CBox3D.b3RayCastCompound(compound, $0) })
    }

    static func b3ShapeCastCompound(
        _ compound: UnsafePointer<CBox3D.b3CompoundData>, _ points: [Physics3D.b3Vec3], _ radius: Float, _ translation: Physics3D.b3Vec3,
        _ maxFraction: Float, _ canEncroach: Bool
    ) -> Physics3D.b3CastOutput {
        let cPoints: [CBox3D.b3Vec3] = points.map { reinterpret($0) }
        return cPoints.withUnsafeBufferPointer { p in
            var input = CBox3D.b3ShapeCastInput(
                proxy: CBox3D.b3ShapeProxy(points: p.baseAddress, count: Int32(p.count), radius: radius),
                translation: reinterpret(translation), maxFraction: maxFraction, canEncroach: canEncroach
            )
            return fromC(CBox3D.b3ShapeCastCompound(compound, &input))
        }
    }

    static func b3OverlapCompound(
        _ compound: UnsafePointer<CBox3D.b3CompoundData>, _ transform: Physics3D.b3Transform, _ points: [Physics3D.b3Vec3], _ radius: Float
    ) -> Bool {
        let cPoints: [CBox3D.b3Vec3] = points.map { reinterpret($0) }
        return cPoints.withUnsafeBufferPointer { p in
            var proxy = CBox3D.b3ShapeProxy(points: p.baseAddress, count: Int32(p.count), radius: radius)
            return CBox3D.b3OverlapCompound(compound, reinterpret(transform), &proxy)
        }
    }

    static func b3QueryCompound(_ compound: UnsafePointer<CBox3D.b3CompoundData>, _ aabb: Physics3D.b3AABB, stopAfter: Int) -> [Int32] {
        let collector = CompoundQueryCollector(stopAfter: stopAfter)
        withExtendedLifetime(collector) {
            CBox3D.b3QueryCompound(compound, reinterpret(aabb), { _, childIndex, context in
                let collector = Unmanaged<CompoundQueryCollector>.fromOpaque(context!).takeUnretainedValue()
                collector.children.append(childIndex)
                return collector.children.count < collector.stopAfter
            }, Unmanaged.passUnretained(collector).toOpaque())
        }
        return collector.children
    }

    static func b3CollideMoverAndCompound(
        _ compound: UnsafePointer<CBox3D.b3CompoundData>, _ mover: Physics3D.b3Capsule, _ capacity: Int32
    ) -> [Physics3D.b3PlaneResult] {
        var capsule: CBox3D.b3Capsule = reinterpret(mover)
        var planes = [CBox3D.b3PlaneResult](repeating: CBox3D.b3PlaneResult(), count: Int(max(capacity, 1)) + 64)
        let count = CBox3DInternal.b3CollideMoverAndCompound(&planes, capacity, compound, &capsule)
        return planes.prefix(Int(count)).map { bitcast($0) }
    }

    static func b3MakeCompoundChildSweep(_ compoundTransform: Physics3D.b3Transform, _ childTransform: Physics3D.b3Transform) -> Physics3D.b3Sweep {
        bitcast(CBox3DInternal.b3MakeCompoundChildSweep(bitcast(compoundTransform), bitcast(childTransform)))
    }

    // MARK: Shape

    static func b3ShapeTimeOfImpact(
        _ shapeA: CBox3DInternal.b3x_Shape, _ shapeB: CBox3DInternal.b3x_Shape, _ sweepA: Physics3D.b3Sweep, _ sweepB: Physics3D.b3Sweep,
        _ maxFraction: Float
    ) -> Physics3D.b3TOIOutput {
        var a = shapeA
        var b = shapeB
        var sa: CBox3D.b3Sweep = bitcast(sweepA)
        var sb: CBox3D.b3Sweep = bitcast(sweepB)
        return bitcast(CBox3DInternal.b3x_ShapeTimeOfImpact(&a, &b, &sa, &sb, maxFraction))
    }
}
