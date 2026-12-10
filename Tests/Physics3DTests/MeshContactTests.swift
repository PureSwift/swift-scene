//
//  MeshContactTests.swift
//  Physics3DTests
//
//  Box3D's mesh_contact.c against Physics3D's, bit for bit: the testing
//  entry points b3CollideMeshAndHull and b3CollideMeshAndSphere over seeded
//  random meshes, hulls, spheres, scales, poses, capacities and flags, every
//  manifold field; b3CollideMeshTriangles itself (copied into
//  CBox3DInternal) with meshes and height fields as shape A, capsules too as
//  shape B, persisted caches and fast motion; and its static helpers. Also
//  the layouts of shape.h's b3Shape and the arena, and the arena itself.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

private typealias b3Vec3 = Physics3D.b3Vec3

@Suite struct MeshContactTests {

    // MARK: Layouts

    @Test func shapeLayoutIsBox3Ds() {
        typealias S = Physics3D.b3Shape
        let swiftOffsets: [Int?] = [
            MemoryLayout<S>.offset(of: \.id), MemoryLayout<S>.offset(of: \.bodyId), MemoryLayout<S>.offset(of: \.prevShapeId),
            MemoryLayout<S>.offset(of: \.nextShapeId), MemoryLayout<S>.offset(of: \.sensorIndex), MemoryLayout<S>.offset(of: \.proxyKey),
            MemoryLayout<S>.offset(of: \.type), MemoryLayout<S>.offset(of: \.density), MemoryLayout<S>.offset(of: \.explosionScale),
            MemoryLayout<S>.offset(of: \.aabbMargin), MemoryLayout<S>.offset(of: \.aabb), MemoryLayout<S>.offset(of: \.localCentroid),
            MemoryLayout<S>.offset(of: \.materialCount), MemoryLayout<S>.offset(of: \.material), MemoryLayout<S>.offset(of: \.materials),
            MemoryLayout<S>.offset(of: \.filter), MemoryLayout<S>.offset(of: \.userData), MemoryLayout<S>.offset(of: \.userShape),
            MemoryLayout<S>.offset(of: \.nameId), MemoryLayout<S>.offset(of: \.generation), MemoryLayout<S>.offset(of: \.flags),
            MemoryLayout<S>.stride, MemoryLayout<S>.alignment, MemoryLayout<S>.offset(of: \.shapeUnion), MemoryLayout<S>.offset(of: \.shapeUnion),
            MemoryLayout<Physics3D.b3TriangleCache>.stride, MemoryLayout<Physics3D.b3TriangleCache>.offset(of: \.cache),
            MemoryLayout<Physics3D.b3ContactCache>.stride, MemoryLayout<Physics3D.b3Cluster>.stride, MemoryLayout<Physics3D.b3Cluster>.offset(of: \.points),
            MemoryLayout<Physics3D.b3Cluster>.offset(of: \.pointCount), MemoryLayout<Physics3D.b3Arena>.stride, MemoryLayout<Physics3D.b3Arena>.offset(of: \.shared),
            MemoryLayout<Physics3D.b3ArenaSharedState>.stride, MemoryLayout<Physics3D.b3ArenaSharedState>.offset(of: \.peakDemand),
        ]
        for (field, offset) in swiftOffsets.enumerated() {
            #expect(offset == Int(CBox3DInternal.b3x_ShapeFieldOffset(Int32(field))), "field \(field)")
        }
        #expect(MemoryLayout<Physics3D.b3Shape>.size == MemoryLayout<CBox3DInternal.b3Shape>.size)
        #expect(MemoryLayout<Physics3D.b3Shape>.alignment == MemoryLayout<CBox3DInternal.b3Shape>.alignment)
        #expect(MemoryLayout<Physics3D.b3ShapeUnion>.size == 32 && MemoryLayout<Physics3D.b3ShapeUnion>.alignment == 8)
        #expect(MemoryLayout<Physics3D.b3ContactCache>.size == MemoryLayout<CBox3DInternal.b3ContactCache>.size)
        #expect(MemoryLayout<Physics3D.b3ContactCache>.alignment == MemoryLayout<CBox3DInternal.b3ContactCache>.alignment)
        #expect(MemoryLayout<Physics3D.b3TriangleCache>.size == MemoryLayout<CBox3DInternal.b3TriangleCache>.size)
        #expect(MemoryLayout<Physics3D.b3Cluster>.size == MemoryLayout<CBox3DInternal.b3Cluster>.size)
        #expect(MemoryLayout<Physics3D.b3Arena>.size == MemoryLayout<CBox3DInternal.b3Arena>.size)
        #expect(MemoryLayout<Physics3D.b3ArenaSharedState>.stride == MemoryLayout<CBox3DInternal.b3ArenaSharedState>.stride)
        #expect(MemoryLayout<Physics3D.b3OverflowBlock>.stride == MemoryLayout<CBox3DInternal.b3OverflowBlock>.stride)
    }

    /// The union members written through Physics3D's shape read back the same
    /// through Box3D's.
    @Test func shapeUnionIsBox3Ds() {
        var r = Random(seed: 9001)
        for _ in 0 ..< 200 {
            var s = Physics3D.b3Shape()
            s.id = r.int32(-5 ... 5)
            s.type = Physics3D.b3ShapeType(rawValue: UInt32(r.int(0 ... 5)))
            s.flags = UInt8(r.int(0 ... 255))
            s.generation = UInt16(r.int(0 ... 65535))
            s.nameId = UInt32(r.int(0 ... 1000))
            s.filter = Physics3D.b3Filter(categoryBits: r.next(), maskBits: r.next(), groupIndex: r.int32(-3 ... 3))
            s.material.friction = r.float(0 ... 1)
            s.materialCount = r.int32(0 ... 4)
            s.aabb = r.aabb(-3 ... 3)
            let capsule = Physics3D.b3Capsule(center1: r.vec3(-1 ... 1), center2: r.vec3(-1 ... 1), radius: r.float(0 ... 1))
            let mesh = Physics3D.b3Mesh(data: UnsafePointer(bitPattern: UInt(r.int(1 ... 1 << 40)) << 3), scale: r.vec3(-2 ... 2))
            let kind = r.int(0 ... 1)
            if kind == 0 { s.capsule = capsule } else { s.mesh = mesh }
            let c: CBox3DInternal.b3Shape = bitcast(s)
            #expect(c.id == s.id && c.type.rawValue == s.type.rawValue && c.flags == s.flags && c.generation == s.generation && c.nameId == s.nameId)
            #expect(c.filter.categoryBits == s.filter.categoryBits && c.filter.maskBits == s.filter.maskBits && c.filter.groupIndex == s.filter.groupIndex)
            #expect(c.material.friction == s.material.friction && c.materialCount == s.materialCount && bytes(c.aabb) == bytes(s.aabb))
            if kind == 0 {
                #expect(bytes(c.capsule) == bytes(capsule))
            } else {
                #expect(UnsafeRawPointer(c.mesh.data) == UnsafeRawPointer(mesh.data) && bytes(c.mesh.scale) == bytes(mesh.scale))
            }
            let back: Physics3D.b3Shape = bitcast(c)
            #expect(bytes(back) == bytes(s))
        }
    }

    // MARK: Shape inlines

    @Test func shapeInlinesAreBox3Ds() {
        var r = Random(seed: 9002)
        for _ in 0 ..< 2000 {
            let a = Physics3D.b3Filter(categoryBits: r.bool() ? r.next() : UInt64(r.int(0 ... 3)), maskBits: r.bool() ? r.next() : UInt64(r.int(0 ... 3)), groupIndex: r.int32(-2 ... 2))
            let b = Physics3D.b3Filter(categoryBits: r.bool() ? r.next() : UInt64(r.int(0 ... 3)), maskBits: r.bool() ? r.next() : UInt64(r.int(0 ... 3)), groupIndex: r.int32(-2 ... 2))
            #expect(Physics3D.b3ShouldShapesCollide(a, b) == CBox3DInternal.b3x_ShouldShapesCollide(bitcast(a), bitcast(b)))
        }
        for t in 0 ... 6 {
            #expect(Physics3D.b3IsConvex(Physics3D.b3ShapeType(rawValue: UInt32(t))) == CBox3DInternal.b3x_IsConvex(CBox3D.b3ShapeType(rawValue: UInt32(t))))
        }
        for _ in 0 ..< 30 {
            let mesh = r.contactMesh()
            for _ in 0 ..< 40 {
                let scale = r.meshScale()
                var shape = Physics3D.b3Shape()
                shape.type = Physics3D.b3_meshShape
                shape.mesh = mesh.swiftMesh(scale)
                var cShape: CBox3DInternal.b3Shape = bitcast(shape)
                let triangle = r.int32(0 ... Int(mesh.triangleCount) - 1)
                var cm = mesh.cMesh(scale)
                let ours = Physics3D.b3GetMeshTriangle(shape.mesh, triangle)
                let theirs = CBox3DInternal.b3x_GetMeshTriangle(&cm, triangle)
                #expect(bytes(ours) == bytes(theirs), "\(mesh.name)")
                for k: Int32 in 0 ..< 3 {
                    var n1 = b3Vec3(x: 7, y: 7, z: 7)
                    var n2 = CBox3D.b3Vec3(x: 7, y: 7, z: 7)
                    #expect(Physics3D.b3GetNeighborNormal(shape, triangle, k, &n1) == CBox3DInternal.b3x_GetNeighborNormal(&cShape, triangle, k, &n2))
                    #expect(sameWords(n1, n2))
                    #expect(Physics3D.b3IsConvexVertex(shape, triangle, k) == CBox3DInternal.b3x_IsConvexVertex(&cShape, triangle, k))
                }
            }
        }
        for _ in 0 ..< 30 {
            let hf = r.contactHeightField()
            var shape = Physics3D.b3Shape()
            shape.type = Physics3D.b3_heightShape
            shape.heightField = hf.swiftData
            var cShape: CBox3DInternal.b3Shape = bitcast(shape)
            for _ in 0 ..< 40 {
                let triangle = r.int32(0 ... Int(hf.triangleCount) - 1)
                for k: Int32 in 0 ..< 3 {
                    var n1 = b3Vec3(x: 7, y: 7, z: 7)
                    var n2 = CBox3D.b3Vec3(x: 7, y: 7, z: 7)
                    #expect(Physics3D.b3GetNeighborNormal(shape, triangle, k, &n1) == CBox3DInternal.b3x_GetNeighborNormal(&cShape, triangle, k, &n2))
                    #expect(sameWords(n1, n2))
                    #expect(Physics3D.b3IsConvexVertex(shape, triangle, k) == CBox3DInternal.b3x_IsConvexVertex(&cShape, triangle, k))
                }
            }
        }
    }

    // MARK: Arena

    /// Bumps of random sizes, overflows and syncs: the same offsets, indices
    /// and watermarks as Box3D's arena.
    @Test func arenaIsBox3Ds() {
        var r = Random(seed: 9003)
        for _ in 0 ..< 200 {
            let capacity = r.int32(0 ... 4096)
            var ours = Physics3D.b3CreateArena(capacity)
            var theirs = CBox3DInternal.b3CreateArena(capacity)
            for _ in 0 ..< r.int(1 ... 4) {
                var saved: [(Physics3D.b3Arena, CBox3DInternal.b3Arena)] = []
                for _ in 0 ..< r.int(0 ... 40) {
                    if r.int(0 ... 5) == 0 {
                        saved.append((ours, theirs))
                    }
                    if let last = saved.last, r.int(0 ... 7) == 0 {
                        // A by-value copy that goes out of scope: the bump pointer restores.
                        ours = last.0
                        theirs = last.1
                        saved.removeLast()
                    }
                    let size = r.int(0 ... 3) == 0 ? 0 : r.int32(1 ... 1500)
                    let p1 = Physics3D.b3Bump(&ours, size)
                    let p2 = CBox3DInternal.b3Bump(&theirs, size)
                    #expect((p1 == nil) == (p2 == nil))
                    if let p1, let p2 {
                        let inside1 = p1 >= ours.memory! && p1 < ours.memory! + Int(ours.capacity)
                        let inside2 = UnsafeRawPointer(p2) >= UnsafeRawPointer(theirs.memory!) && UnsafeRawPointer(p2) < UnsafeRawPointer(theirs.memory! + Int(theirs.capacity))
                        #expect(inside1 == inside2)
                        if inside1 && inside2 {
                            #expect(p1 - ours.memory! == UnsafeRawPointer(p2) - UnsafeRawPointer(theirs.memory!))
                        }
                    }
                    #expect(ours.index == theirs.index && ours.capacity == theirs.capacity)
                    #expect(ours.shared!.pointee.maxIndex == theirs.shared.pointee.maxIndex)
                    #expect(ours.shared!.pointee.overflowBytes == theirs.shared.pointee.overflowBytes)
                    #expect(ours.shared!.pointee.overflows.count == theirs.shared.pointee.overflows.count)
                }
                Physics3D.b3ArenaSync(&ours)
                CBox3DInternal.b3ArenaSync(&theirs)
                #expect(ours.index == theirs.index && ours.capacity == theirs.capacity)
                #expect(ours.shared!.pointee.peakDemand == theirs.shared.pointee.peakDemand)
                #expect(ours.shared!.pointee.overflows.count == 0 && theirs.shared.pointee.overflows.count == 0)
            }
            Physics3D.b3DestroyArena(&ours)
            CBox3DInternal.b3DestroyArena(&theirs)
            #expect(ours.memory == nil && ours.shared == nil && ours.capacity == 0)
        }
    }

    // MARK: Entry points

    @Test func collideMeshAndHullIsBox3Ds() {
        var r = Random(seed: 9010)
        var stats = ContactStats()
        for meshCase in 0 ..< 400 {
            let mesh = r.contactMesh()
            for hullCase in 0 ..< 4 {
                let hull = r.contactHull()
                let scale = r.meshScale()
                let swiftMesh = mesh.swiftMesh(scale)
                for poseCase in 0 ..< 8 {
                    let pose = r.hullPose(r.meshTriangle(swiftMesh), hull.swift)
                    let capacity = r.int32(0 ... 10)
                    let speculative = r.int(0 ... 3) > 0
                    let ghosts = r.int(0 ... 3) > 0
                    var ours = randomManifolds(&r, 11)
                    var theirs = ours
                    let count1 = ours.withUnsafeMutableBufferPointer {
                        Physics3D.b3CollideMeshAndHull($0.baseAddress!, capacity, swiftMesh, hull.swift, pose, speculative, ghosts)
                    }
                    let count2 = C.b3CollideMeshAndHull(&theirs, capacity, mesh.cMesh(scale), hull.c, pose, speculative, ghosts)
                    let label = "mesh \(meshCase) \(mesh.name) hull \(hullCase) \(hull.name) pose \(poseCase) scale \(scale) capacity \(capacity)"
                    #expect(count1 == count2, "\(label)")
                    for i in 0 ..< 11 {
                        #expect(sameManifold(ours[i], theirs[i]), "\(label) manifold \(i)\nours \(describe(ours[i]))theirs \(describe(theirs[i]))")
                    }
                    stats.add(Array(ours.prefix(Int(count1))))
                }
            }
        }
        #expect(stats.isVaried, "\(stats)")
    }

    @Test func collideMeshAndSphereIsBox3Ds() {
        var r = Random(seed: 9011)
        var stats = ContactStats()
        for meshCase in 0 ..< 400 {
            let mesh = r.contactMesh()
            let scale = r.meshScale()
            let swiftMesh = mesh.swiftMesh(scale)
            for poseCase in 0 ..< 30 {
                let (sphere, pose) = r.spherePose(r.meshTriangle(swiftMesh))
                let capacity = r.int32(0 ... 10)
                let speculative = r.int(0 ... 3) > 0
                let ghosts = r.int(0 ... 3) > 0
                var ours = randomManifolds(&r, 11)
                var theirs = ours
                let count1 = ours.withUnsafeMutableBufferPointer {
                    Physics3D.b3CollideMeshAndSphere($0.baseAddress!, capacity, swiftMesh, sphere, pose, speculative, ghosts)
                }
                let count2 = C.b3CollideMeshAndSphere(&theirs, capacity, mesh.cMesh(scale), sphere, pose, speculative, ghosts)
                let label = "mesh \(meshCase) \(mesh.name) pose \(poseCase) scale \(scale) capacity \(capacity)"
                #expect(count1 == count2, "\(label)")
                for i in 0 ..< 11 {
                    #expect(sameManifold(ours[i], theirs[i]), "\(label) manifold \(i)\nours \(describe(ours[i]))theirs \(describe(theirs[i]))")
                }
                stats.add(Array(ours.prefix(Int(count1))))
            }
        }
        #expect(stats.isVaried, "\(stats)")
    }
}

/// What a run of cases produced, to check the cases reach the interesting paths.
struct ContactStats: CustomStringConvertible {
    var empty = 0
    var single = 0
    var several = 0
    var points = [0, 0, 0, 0, 0]
    var flags = [Int](repeating: 0, count: 8)
    var features = [Int](repeating: 0, count: 9)

    mutating func add(_ manifolds: [Physics3D.b3Manifold]) {
        switch manifolds.count {
        case 0: empty += 1
        case 1: single += 1
        default: several += 1
        }
        for m in manifolds {
            points[Int(max(0, min(4, m.pointCount)))] += 1
            for i in 0 ..< Int(max(0, min(4, m.pointCount))) {
                flags[Int(m.points[i].meshFlags & 7)] += 1
                features[Int(min(8, m.points[i].triangleFeature))] += 1
            }
        }
    }

    var isVaried: Bool {
        empty > 50 && single > 50 && several > 20 && points[1] > 20 && points[4] > 0
    }

    var description: String {
        "empty \(empty) single \(single) several \(several) points \(points) flags \(flags) features \(features)"
    }
}

// MARK: Mesh triangles

extension MeshContactTests {

    #if arch(arm64)

    /// b3CollideMeshTriangles with meshes and height fields as shape A and
    /// hulls, capsules and spheres as shape B, over frames that keep their
    /// caches, with fast motion, small arenas and every capacity.
    @Test func collideMeshTrianglesIsBox3Ds() {
        var r = Random(seed: 9020)
        var kinds = [0, 0, 0]
        var stats = ContactStats()
        for sceneCase in 0 ..< 500 {
            let a = r.contactShapeA()
            for bodyCase in 0 ..< 3 {
                var shapeB = Physics3D.b3Shape()
                var hull: ContactHull?
                var pose: Physics3D.b3Transform
                var localBounds: Physics3D.b3AABB
                let triangle = a.triangle(a.randomIndex(&r))
                let kind = [0, 0, 1, 2][r.int(0 ... 3)]
                kinds[kind] += 1
                switch kind {
                case 0:
                    let h = r.contactHull()
                    hull = h
                    shapeB.type = Physics3D.b3_hullShape
                    shapeB.hull = h.swift
                    pose = r.hullPose(triangle, h.swift)
                    localBounds = h.swift.pointee.aabb
                case 1:
                    let (capsule, p) = r.capsulePose(triangle)
                    shapeB.type = Physics3D.b3_capsuleShape
                    shapeB.capsule = capsule
                    pose = p
                    let e = Physics3D.b3Vec3(x: capsule.radius, y: capsule.radius, z: capsule.radius)
                    localBounds = Physics3D.b3AABB(
                        lowerBound: Physics3D.b3Sub(Physics3D.b3Min(capsule.center1, capsule.center2), e),
                        upperBound: Physics3D.b3Add(Physics3D.b3Max(capsule.center1, capsule.center2), e)
                    )
                default:
                    let (sphere, p) = r.spherePose(triangle)
                    shapeB.type = Physics3D.b3_sphereShape
                    shapeB.sphere = sphere
                    pose = p
                    let e = Physics3D.b3Vec3(x: sphere.radius, y: sphere.radius, z: sphere.radius)
                    localBounds = Physics3D.b3AABB(lowerBound: Physics3D.b3Sub(sphere.center, e), upperBound: Physics3D.b3Add(sphere.center, e))
                }

                // The triangles near shape B, as the world's cache refresh finds them, or all of them.
                let margin = r.float(0.04 ... 0.8)
                let shapeBounds = Physics3D.b3AABB_Transform(pose, localBounds)
                let m = Physics3D.b3Vec3(x: margin, y: margin, z: margin)
                var indices = a.query(Physics3D.b3AABB(lowerBound: Physics3D.b3Sub(shapeBounds.lowerBound, m), upperBound: Physics3D.b3Add(shapeBounds.upperBound, m)))
                if r.int(0 ... 7) == 0 && a.triangleCount <= 3000 {
                    indices = (0 ..< a.triangleCount).filter { !a.isHole($0) }
                }

                var ours = indices.map { index -> Physics3D.b3TriangleCache in
                    var cache = Physics3D.b3TriangleCache(triangleIndex: index)
                    if r.int(0 ... 4) == 0 {
                        if kind == 0 {
                            cache.cache.satCache = r.startingSATCache()
                        } else if kind == 1 {
                            cache.cache.simplexCache = r.triangleSimplexCache()
                        }
                    }
                    return cache
                }
                var theirs: [CBox3DInternal.b3TriangleCache] = ours.map { bitcast($0) }

                let capacity = r.int32(1 ... 9)
                let speculative = r.int(0 ... 3) > 0
                let ghosts = r.int(0 ... 4) > 0
                let arenaCapacity: Int32 = [0, 256, 4096, 64 * 1024][r.int(0 ... 3)]
                for frame in 0 ..< 3 {
                    let isFast = r.int(0 ... 3) == 0
                    let transformAtoB = Physics3D.b3InvertTransform(pose)
                    let c1 = collideMeshTriangles(a.shape, shapeB, transformAtoB, &ours, speculative, ghosts, isFast, capacity, arenaCapacity)
                    let c2 = C.b3CollideMeshTriangles(a.shape, shapeB, transformAtoB, &theirs, speculative, ghosts, isFast, capacity, arenaCapacity)
                    let label = "scene \(sceneCase) \(a.name) body \(bodyCase) kind \(kind) \(hull?.name ?? "") frame \(frame) triangles \(indices.count) capacity \(capacity)"
                    #expect(c1.count == c2.count, "\(label)")
                    for (i, (x, y)) in zip(c1, c2).enumerated() {
                        #expect(x.isSame(y), "\(label) cluster \(i)\nours \(x)\ntheirs \(y)")
                    }
                    for i in 0 ..< ours.count {
                        #expect(sameTriangleCache(ours[i], theirs[i]), "\(label) cache \(i)")
                    }
                    var manifolds: [Physics3D.b3Manifold] = []
                    for c in c1 {
                        var m = Physics3D.b3Manifold()
                        m.pointCount = c.pointCount
                        for (j, p) in c.points.prefix(4).enumerated() {
                            m.points[j].meshFlags = p.meshFlags
                            m.points[j].triangleFeature = p.triangleFeature
                        }
                        manifolds.append(m)
                    }
                    stats.add(manifolds)

                    // Move a little.
                    pose.p = Physics3D.b3Add(pose.p, r.vec3(-0.03 ... 0.03))
                    pose.q = Physics3D.b3NormalizeQuat(Physics3D.b3IntegrateRotation(pose.q, r.vec3(-0.05 ... 0.05)))
                }
            }
        }
        #expect(kinds.allSatisfy { $0 > 100 }, "\(kinds)")
        #expect(stats.isVaried, "\(stats)")
    }

    #endif

    // MARK: Point reduction

    /// Points to cull: scattered, clustered with duplicates, collinear, on a
    /// grid (ties), with tied or random separations.
    private static func points2D(_ r: inout Random, _ count: Int) -> [Physics3D.b3Point2D] {
        let size: Float = [0.001, 0.01, 0.1, 1, 5][r.int(0 ... 4)]
        let shape = r.int(0 ... 4)
        let direction = r.unitVec3()
        var points: [Physics3D.b3Point2D] = []
        for i in 0 ..< count {
            var p: Physics3D.b3Vec2
            switch shape {
            case 0:
                p = r.vec2(-size ... size)
            case 1:
                p = i > 0 && r.int(0 ... 2) == 0 ? points[r.int(0 ... i - 1)].p : r.vec2(-size ... size)
            case 2:
                let t = r.float(-size ... size)
                p = Physics3D.b3Vec2(x: t * direction.x, y: t * direction.y)
            case 3:
                p = Physics3D.b3Vec2(x: Float(r.int(-3 ... 3)) * size, y: Float(r.int(-3 ... 3)) * size)
            default:
                let angle = r.float(0 ... 6.3)
                p = Physics3D.b3Vec2(x: size * cosf(angle), y: size * sinf(angle))
            }
            let separation: Float = r.bool() ? Float(r.int(-3 ... 3)) * 0.005 : r.float(-0.1 ... 0.05)
            points.append(Physics3D.b3Point2D(p: p, separation: separation, originalIndex: Int32(i)))
        }
        return points
    }

    @Test func cullPointsIsBox3Ds() {
        var r = Random(seed: 9030)
        var counts = [0, 0, 0, 0, 0]
        for i in 0 ..< 6000 {
            let count = [r.int(0 ... 6), r.int(0 ... 20), r.int(0 ... 80), r.int(200 ... 300)][r.int(0 ... 3)]
            var ours = Self.points2D(&r, count)
            var theirs: [CBox3D.b3Point2D] = ours.map { bitcast($0) }
            let sweep = r.bool()
            let n1 = ours.withUnsafeMutableBufferPointer { Physics3D.b3CullPoints($0.baseAddress!, Int32(count), sweep) }
            let n2 = theirs.withUnsafeMutableBufferPointer { CBox3DInternal.b3x_CullPoints($0.baseAddress!, Int32(count), sweep) }
            #expect(n1 == n2, "case \(i)")
            #expect(ours.map { bytes($0) } == theirs.map { bytes($0) }, "case \(i)")
            counts[Int(min(4, max(0, n1)))] += 1
        }
        #expect(counts.allSatisfy { $0 > 100 }, "\(counts)")
    }

    @Test func dropInteriorPointsIsBox3Ds() {
        var r = Random(seed: 9031)
        var dropped = 0
        for i in 0 ..< 3000 {
            let count = r.int(1 ... 400)
            var ours = Self.points2D(&r, count)
            var theirs: [CBox3D.b3Point2D] = ours.map { bitcast($0) }
            let margin = r.bool() ? 0.25 * Physics3D.B3_LINEAR_SLOP : r.float(-0.01 ... 0.05)
            let n1 = ours.withUnsafeMutableBufferPointer { Physics3D.b3DropInteriorPoints($0.baseAddress!, Int32(count), margin) }
            let n2 = theirs.withUnsafeMutableBufferPointer { CBox3DInternal.b3x_DropInteriorPoints($0.baseAddress!, Int32(count), margin) }
            #expect(n1 == n2, "case \(i)")
            #expect(ours.map { bytes($0) } == theirs.map { bytes($0) }, "case \(i)")
            dropped += n1 < count ? 1 : 0
        }
        #expect(dropped > 1000, "\(dropped)")
    }

    private static func localPoints(_ r: inout Random, _ count: Int) -> [Physics3D.b3LocalManifoldPoint] {
        let size: Float = [0.001, 0.05, 1][r.int(0 ... 2)]
        let normal = r.unitVec3()
        let (u, v) = r.tangents(normal)
        let flat = r.bool()
        let ring = r.int(0 ... 3) == 0
        let separated = r.int(0 ... 3) == 0
        return (0 ..< count).map { i in
            var p = Physics3D.b3Add(Physics3D.b3MulSV(r.float(-size ... size), u), Physics3D.b3MulSV(r.float(-size ... size), v))
            if ring {
                let angle = r.float(0 ... 6.3)
                p = Physics3D.b3Add(Physics3D.b3MulSV(size * cosf(angle), u), Physics3D.b3MulSV(size * sinf(angle), v))
            }
            if !flat {
                p = Physics3D.b3MulAdd(p, r.float(-0.01 ... 0.01), normal)
            }
            let separation: Float = separated ? r.float(-0.002 ... 0.1) : (r.bool() ? Float(r.int(-3 ... 3)) * 0.005 : r.float(-0.1 ... 0.05))
            return Physics3D.b3LocalManifoldPoint(
                point: p, separation: separation, pair: Physics3D.b3FeaturePair(owner1: UInt8(r.int(0 ... 1)), index1: UInt8(r.int(0 ... 9)), owner2: 1, index2: UInt8(i & 0xFF)),
                triangleIndex: r.int32(0 ... 50), triangleFeature: UInt8(r.int(0 ... 8)), meshFlags: UInt8(r.int(0 ... 7))
            )
        }
    }

    @Test func reduceClusterIsBox3Ds() {
        var r = Random(seed: 9032)
        var counts = [0, 0, 0, 0, 0]
        for i in 0 ..< 5000 {
            let count = [r.int(0 ... 6), r.int(0 ... 30), r.int(50 ... 120), r.int(250 ... 400)][r.int(0 ... 3)]
            var ours = Self.localPoints(&r, count)
            var theirs: [CBox3D.b3LocalManifoldPoint] = ours.map { bitcast($0) }
            let normal = r.int(0 ... 3) == 0 ? r.unitVec3() : Physics3D.b3Normalize(Physics3D.b3Cross(Physics3D.b3Sub(ours.first?.point ?? r.vec3(-1 ... 1), r.vec3(-1 ... 1)), r.unitVec3()))
            let arenaCapacity: Int32 = [0, 512, 64 * 1024][r.int(0 ... 2)]
            var arena = Physics3D.b3CreateArena(arenaCapacity)
            let n1 = ours.withUnsafeMutableBufferPointer { Physics3D.b3ReduceCluster($0.baseAddress!, Int32(count), normal, arena) }
            Physics3D.b3DestroyArena(&arena)
            let n2 = theirs.withUnsafeMutableBufferPointer { CBox3DInternal.b3x_ReduceCluster($0.baseAddress!, Int32(count), bitcast(normal), arenaCapacity) }
            #expect(n1 == n2, "case \(i)")
            for (a, b) in zip(ours, theirs) {
                #expect(sameLocalPoint(a, bitcast(b)), "case \(i)")
            }
            counts[Int(min(4, max(0, n1)))] += 1
        }
        #expect(counts.allSatisfy { $0 > 100 }, "\(counts)")
    }

    @Test func keepDeepestPointIsBox3Ds() {
        var r = Random(seed: 9033)
        var replaced = 0
        for i in 0 ..< 10000 {
            let count = r.int(1 ... 12)
            let points = Self.localPoints(&r, count)
            let keptCount = r.int(1 ... min(4, count))
            var ours = (0 ..< keptCount).map { _ in Physics3D.b3Point2D(p: r.vec2(-1 ... 1), separation: r.float(-1 ... 1), originalIndex: r.int32(0 ... count - 1)) }
            var theirs: [CBox3D.b3Point2D] = ours.map { bitcast($0) }
            let before = ours.map { $0.originalIndex }
            let origin = points[0].point
            let normal = r.unitVec3()
            let (u, v) = r.tangents(normal)
            ours.withUnsafeMutableBufferPointer { k in
                points.withUnsafeBufferPointer { Physics3D.b3KeepDeepestPoint(k.baseAddress!, Int32(keptCount), $0.baseAddress!, Int32(count), origin, u, v) }
            }
            let cPoints: [CBox3D.b3LocalManifoldPoint] = points.map { bitcast($0) }
            theirs.withUnsafeMutableBufferPointer { k in
                cPoints.withUnsafeBufferPointer {
                    CBox3DInternal.b3x_KeepDeepestPoint(k.baseAddress!, Int32(keptCount), $0.baseAddress!, Int32(count), bitcast(origin), bitcast(u), bitcast(v))
                }
            }
            #expect(ours.map { bytes($0) } == theirs.map { bytes($0) }, "case \(i)")
            replaced += ours.map { $0.originalIndex } != before ? 1 : 0
        }
        #expect(replaced > 300, "\(replaced)")
    }

    // MARK: Neighbors

    /// A shape A triangle in a local frame: its index, its vertices and the
    /// mesh-to-local rotation.
    private static func localTriangle(_ r: inout Random, _ a: ContactShapeA) -> (Int32, [Physics3D.b3Vec3], Physics3D.b3Matrix3) {
        let index = a.randomIndex(&r)
        let t = a.triangle(index)
        let xf = r.int(0 ... 3) == 0 ? Physics3D.b3Transform_identity : r.transform(-3 ... 3)
        let m = Physics3D.b3MakeMatrixFromQuat(xf.q)
        let vertices = (0 ..< 3).map { Physics3D.b3Add(Physics3D.b3MulMV(m, t.vertices[$0]), xf.p) }
        return (index, vertices, m)
    }

    /// A normal to test: random, about the triangle's normal, or about an
    /// edge's or a vertex's outward direction.
    private static func candidateNormal(_ r: inout Random, _ v: [Physics3D.b3Vec3]) -> Physics3D.b3Vec3 {
        let n = Physics3D.b3MakeNormalFromPoints(v[0], v[1], v[2])
        let center = Physics3D.b3MulSV(1.0 / 3.0, Physics3D.b3Add(v[0], Physics3D.b3Add(v[1], v[2])))
        var d: Physics3D.b3Vec3
        switch r.int(0 ... 4) {
        case 0:
            return r.unitVec3()
        case 1:
            d = n
        case 2:
            let k = r.int(0 ... 2)
            let mid = Physics3D.b3Lerp(v[k], v[(k + 1) % 3], 0.5)
            d = Physics3D.b3Add(Physics3D.b3Normalize(Physics3D.b3Sub(mid, center)), Physics3D.b3MulSV(r.float(-1 ... 2), n))
        default:
            d = Physics3D.b3Add(Physics3D.b3Normalize(Physics3D.b3Sub(v[r.int(0 ... 2)], center)), Physics3D.b3MulSV(r.float(-1 ... 2), n))
        }
        d = Physics3D.b3Add(d, r.vec3(-0.05 ... 0.05))
        return Physics3D.b3LengthSquared(d) > 1e-4 ? Physics3D.b3Normalize(d) : r.unitVec3()
    }

    @Test func neighborTestsAreBox3Ds() {
        var r = Random(seed: 9040)
        var results = [0, 0, 0, 0]
        for _ in 0 ..< 150 {
            let a = r.contactShapeA()
            var cShape = a.cShape
            for _ in 0 ..< 60 {
                let (index, vertices, m) = Self.localTriangle(&r, a)
                let cVertices: [CBox3D.b3Vec3] = vertices.map { bitcast($0) }
                let cm: CBox3D.b3Matrix3 = bitcast(m)
                let normal = Self.candidateNormal(&r, vertices)
                let k = r.int32(0 ... 2)
                let label = "\(a.name) triangle \(index) k \(k)"
                vertices.withUnsafeBufferPointer { v in
                    cVertices.withUnsafeBufferPointer { cv in
                        var t1 = Physics3D.b3Vec3(x: 7, y: 7, z: 7)
                        var t2 = CBox3D.b3Vec3(x: 7, y: 7, z: 7)
                        #expect(Physics3D.b3GetNeighborTangent(a.shape, index, v.baseAddress!, m, k, &t1) == CBox3DInternal.b3x_GetNeighborTangent(&cShape, index, cv.baseAddress!, cm, k, &t2), "\(label)")
                        #expect(sameWords(t1, t2), "\(label)")
                        #expect(Physics3D.b3IsInVertexRegion(v.baseAddress!, k, normal) == CBox3DInternal.b3x_IsInVertexRegion(cv.baseAddress!, k, bitcast(normal)), "\(label)")
                        #expect(Physics3D.b3IsInVertexCone(a.shape, index, k, m, normal) == CBox3DInternal.b3x_IsInVertexCone(&cShape, index, k, cm, bitcast(normal)), "\(label)")
                        #expect(Physics3D.b3AdmitsVertexNormal(a.shape, index, v.baseAddress!, k, m, normal) == CBox3DInternal.b3x_AdmitsVertexNormal(&cShape, index, cv.baseAddress!, k, cm, bitcast(normal)), "\(label)")
                        let feature = Physics3D.b3TriangleFeature(rawValue: UInt32(r.int(0 ... 8)))
                        var owner1: Int32 = 99
                        var owner2: Int32 = 99
                        let result1 = Physics3D.b3TestNeighbors(a.shape, index, v.baseAddress!, m, feature, normal, &owner1)
                        let result2 = CBox3DInternal.b3x_TestNeighbors(&cShape, index, cv.baseAddress!, cm, CBox3D.b3TriangleFeature(rawValue: feature.rawValue), bitcast(normal), &owner2)
                        #expect(result1.rawValue == result2.rawValue && owner1 == owner2, "\(label) feature \(feature.rawValue)")
                        results[Int(result1.rawValue)] += 1
                    }
                }
            }
        }
        #expect(results.allSatisfy { $0 > 100 }, "\(results)")
    }

    /// A hull face manifold over the triangle: points about it, a normal
    /// about the triangle's or tilted, and feature pairs with owners and
    /// edges as the triangle and hull clipping gives them.
    private static func hullFaceManifold(_ r: inout Random, _ v: [Physics3D.b3Vec3], _ buffer: UnsafeMutablePointer<Physics3D.b3LocalManifoldPoint>) -> Physics3D.b3LocalManifold {
        let n = Physics3D.b3MakeNormalFromPoints(v[0], v[1], v[2])
        var normal = Self.candidateNormal(&r, v)
        if r.int(0 ... 3) == 0 {
            normal = n
        }
        let count = r.int(1 ... 8)
        let deep = r.bool()
        for i in 0 ..< count {
            var p = r.pointNear(v)
            if r.int(0 ... 4) == 0 {
                p = Physics3D.b3Add(p, r.vec3(-0.004 ... 0.004))
            }
            let separation: Float = deep ? r.float(-0.1 ... 0.01) : r.float(-0.005 ... 0.05)
            let owner1 = UInt8(r.int(0 ... 1)), owner2 = UInt8(r.int(0 ... 1))
            let index1 = UInt8(owner1 == 0 ? r.int(0 ... 2) : r.int(0 ... 9))
            var index2 = UInt8(owner2 == 0 ? r.int(0 ... 2) : r.int(0 ... 9))
            if owner1 == owner2 && index1 == index2 {
                index2 = owner2 == 0 ? (index1 + 1) % 3 : index1 + 1
            }
            buffer[i] = Physics3D.b3LocalManifoldPoint(
                point: Physics3D.b3MulAdd(p, separation, normal), separation: separation,
                pair: Physics3D.b3FeaturePair(owner1: owner1, index1: index1, owner2: owner2, index2: index2)
            )
        }
        return Physics3D.b3LocalManifold(normal: normal, triangleNormal: n, points: buffer, pointCount: Int32(count), triangleIndex: 0, feature: Physics3D.b3_featureHullFace)
    }

    @Test func hullFaceNeighborsAreBox3Ds() {
        var r = Random(seed: 9041)
        var results = [0, 0, 0, 0]
        var features = [Int](repeating: 0, count: 9)
        let buffer = UnsafeMutablePointer<Physics3D.b3LocalManifoldPoint>.allocate(capacity: 8)
        defer { buffer.deallocate() }
        for _ in 0 ..< 150 {
            let a = r.contactShapeA()
            var cShape = a.cShape
            for _ in 0 ..< 60 {
                let (index, vertices, m) = Self.localTriangle(&r, a)
                let cVertices: [CBox3D.b3Vec3] = vertices.map { bitcast($0) }
                let cm: CBox3D.b3Matrix3 = bitcast(m)
                let manifold = Self.hullFaceManifold(&r, vertices, buffer)
                var cManifold: CBox3D.b3LocalManifold = bitcast(manifold)
                cManifold.points = UnsafeMutableRawPointer(buffer).assumingMemoryBound(to: CBox3D.b3LocalManifoldPoint.self)
                vertices.withUnsafeBufferPointer { v in
                    cVertices.withUnsafeBufferPointer { cv in
                        // Classify each point on its own too.
                        for i in 0 ..< Int(manifold.pointCount) {
                            let point = buffer[i]
                            var vm1 = r.int32(0 ... 7), em1 = r.int32(0 ... 7)
                            var vm2 = vm1, em2 = em1
                            let b1 = Physics3D.b3ClassifyHullFacePoint(v.baseAddress!, manifold.triangleNormal, point.point, point.pair, &vm1, &em1)
                            let b2 = CBox3DInternal.b3x_ClassifyHullFacePoint(cv.baseAddress!, bitcast(manifold.triangleNormal), bitcast(point.point), bitcast(point.pair), &vm2, &em2)
                            #expect(b1 == b2 && vm1 == vm2 && em1 == em2, "\(a.name) triangle \(index) point \(i)")
                        }
                        var near1 = Physics3D.b3_featureVertex3
                        var near2 = CBox3D.b3TriangleFeature(rawValue: 8)
                        let result1 = Physics3D.b3TestHullFaceNeighbors(a.shape, index, v.baseAddress!, m, manifold, &near1)
                        let result2 = CBox3DInternal.b3x_TestHullFaceNeighbors(&cShape, index, cv.baseAddress!, cm, &cManifold, &near2)
                        #expect(result1.rawValue == result2.rawValue && near1.rawValue == near2.rawValue, "\(a.name) triangle \(index)")
                        results[Int(result1.rawValue)] += 1
                        features[Int(near1.rawValue)] += 1
                    }
                }
            }
        }
        #expect(results[0] > 100 && results[2] > 100, "\(results)")
        #expect(features.filter { $0 > 20 }.count >= 6, "\(features)")
    }

    @Test func collideBoundaryEdgeIsBox3Ds() {
        var r = Random(seed: 9042)
        var hits = 0
        for _ in 0 ..< 150 {
            let a = r.contactShapeA()
            var cShape = a.cShape
            for _ in 0 ..< 20 {
                let hull = r.contactHull()
                let index = a.randomIndex(&r)
                let triangle = a.triangle(index)
                let pose = r.hullPose(triangle, hull.swift)
                // The triangle in the hull's frame
                let inverse = Physics3D.b3InvertTransform(pose)
                let vertices = (0 ..< 3).map { Physics3D.b3TransformPoint(inverse, triangle.vertices[$0]) }
                let cVertices: [CBox3D.b3Vec3] = vertices.map { bitcast($0) }
                let m = Physics3D.b3MakeMatrixFromQuat(inverse.q)
                let distance = r.bool() ? Physics3D.B3_SPECULATIVE_DISTANCE : r.float(0 ... 0.2)
                let pair = TriangleManifoldPair(&r)
                vertices.withUnsafeBufferPointer { v in
                    cVertices.withUnsafeBufferPointer { cv in
                        Physics3D.b3CollideBoundaryEdge(&pair.ours, a.shape, index, v.baseAddress!, m, hull.swift, distance)
                        CBox3DInternal.b3x_CollideBoundaryEdge(&pair.theirs, &cShape, index, cv.baseAddress!, bitcast(m), hull.c, distance)
                    }
                }
                #expect(pair.isSame, "\(a.name) triangle \(index) \(hull.name)\n\(pair.description)")
                hits += pair.ours.pointCount == 1 && pair.ours.feature.rawValue >= 3 ? 1 : 0
            }
        }
        #expect(hits > 20, "\(hits)")
    }
}
