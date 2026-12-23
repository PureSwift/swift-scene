//
//  MeshTests.swift
//  Physics3DTests
//
//  Box3D's mesh.c against Physics3D's: whole mesh blobs compared byte for
//  byte, from seeded random definitions (terrains, closed surfaces,
//  non-manifold fans and triangle soups, with duplicate vertices, degenerate
//  triangles, welding, strides and windings) and from every generator; and
//  the queries on them bit for bit, under uniform, non-uniform and
//  reflecting scales. Also the hash map against verstable.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

private typealias b3Vec3 = Physics3D.b3Vec3

@Suite struct MeshTests {

    // MARK: Inputs

    /// A height field as triangles: random heights, random diagonals.
    fileprivate static func terrain(_ r: inout Random) -> MeshInput {
        let nx = r.int(1 ... 24)
        let nz = r.int(1 ... 24)
        let cell = [0.05, 0.5, 1, 3][r.int(0 ... 3)] as Float
        let roughness = cell * [0, 0.1, 0.5, 2][r.int(0 ... 3)]
        let origin = r.vec3(-20 ... 20)
        var vertices: [b3Vec3] = []
        for ix in 0 ... nx {
            for iz in 0 ... nz {
                vertices.append(b3Vec3(x: origin.x + Float(ix) * cell, y: origin.y + r.float(-roughness ... roughness), z: origin.z + Float(iz) * cell))
            }
        }
        var indices: [Int32] = []
        for ix in 0 ..< nx {
            for iz in 0 ..< nz {
                let i1 = Int32(iz + (nz + 1) * ix)
                let i2 = i1 + 1
                let i3 = i2 + Int32(nz + 1)
                let i4 = i3 - 1
                if r.bool() {
                    indices += [i1, i2, i3, i3, i4, i1]
                } else {
                    indices += [i1, i2, i4, i2, i3, i4]
                }
            }
        }
        return MeshInput(vertices: vertices, indices: indices, materials: nil)
    }

    /// A closed lumpy sphere, latitude by longitude: convex and concave edges.
    fileprivate static func closed(_ r: inout Random) -> MeshInput {
        let rings = r.int(2 ... 14)
        let segments = r.int(3 ... 20)
        let radius = r.float(0.2 ... 5)
        let lumps = radius * [0, 0.05, 0.3][r.int(0 ... 2)]
        var vertices = [b3Vec3(x: 0, y: radius, z: 0), b3Vec3(x: 0, y: -radius, z: 0)]
        for i in 1 ... rings {
            let theta = Physics3D.B3_PI * Float(i) / Float(rings + 1)
            for j in 0 ..< segments {
                let phi = 2 * Physics3D.B3_PI * Float(j) / Float(segments)
                let rr = radius + r.float(-lumps ... lumps)
                vertices.append(b3Vec3(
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
        if rings > 1 {
            for i in 1 ..< rings {
                for j in 0 ..< segments {
                    indices += [v(i, j), v(i, j + 1), v(i + 1, j + 1)]
                    indices += [v(i, j), v(i + 1, j + 1), v(i + 1, j)]
                }
            }
        }
        return MeshInput(vertices: vertices, indices: indices, materials: nil)
    }

    /// Triangles sharing edges three or more at a time, and loose ones.
    fileprivate static func fans(_ r: inout Random) -> MeshInput {
        var vertices: [b3Vec3] = []
        var indices: [Int32] = []
        for _ in 0 ..< r.int(1 ... 6) {
            let a = r.vec3(-5 ... 5)
            let b = Physics3D.b3Add(a, r.vec3(-1 ... 1))
            let base = Int32(vertices.count)
            vertices += [a, b]
            for k in 0 ..< r.int(1 ... 5) {
                vertices.append(Physics3D.b3Add(a, r.vec3(-1 ... 1)))
                let c = base + 2 + Int32(k)
                indices += r.bool() ? [base, base + 1, c] : [base + 1, base, c]
            }
        }
        return MeshInput(vertices: vertices, indices: indices, materials: nil)
    }

    /// Random triangles over random points, some degenerate: repeated
    /// indices, collinear or tiny.
    fileprivate static func soup(_ r: inout Random) -> MeshInput {
        let scale: Float = [0.01, 1, 10, 100][r.int(0 ... 3)]
        let pointCount = r.int(3 ... 200)
        var vertices = (0 ..< pointCount).map { _ in r.vec3(-scale ... scale) }
        var indices: [Int32] = []
        for _ in 0 ..< r.int(1 ... 300) {
            var t = (0 ..< 3).map { _ in r.int32(0 ... pointCount - 1) }
            switch r.int(0 ... 9) {
            case 0:
                t[1] = t[0]
            case 1:
                // collinear
                let a = vertices[Int(t[0])]
                let b = vertices[Int(t[1])]
                vertices.append(Physics3D.b3MulAdd(a, r.float(-1 ... 2), Physics3D.b3Sub(b, a)))
                t[2] = Int32(vertices.count - 1)
            case 2:
                // tiny
                let a = vertices[Int(t[0])]
                vertices.append(Physics3D.b3Add(a, r.vec3(-1e-5 ... 1e-5)))
                vertices.append(Physics3D.b3Add(a, r.vec3(-1e-5 ... 1e-5)))
                t[1] = Int32(vertices.count - 2)
                t[2] = Int32(vertices.count - 1)
            default:
                break
            }
            indices += t
        }
        return MeshInput(vertices: vertices, indices: indices, materials: nil)
    }

    /// A random input of one of the kinds, with duplicated vertices
    /// (exact or jittered), shuffled triangles and random options.
    fileprivate static func input(_ r: inout Random, kind: Int) -> MeshInput {
        var input: MeshInput
        switch kind % 4 {
        case 0: input = terrain(&r)
        case 1: input = closed(&r)
        case 2: input = fans(&r)
        default: input = soup(&r)
        }

        // Split vertices into copies, exact or jittered, for welding.
        if r.int(0 ... 2) != 0 {
            let jitter: Float = [0, 0, 1e-6, 1e-4, 1e-3][r.int(0 ... 4)]
            for i in 0 ..< input.indices.count where r.int(0 ... 2) == 0 {
                let v = input.vertices[Int(input.indices[i])]
                input.vertices.append(Physics3D.b3Add(v, r.vec3(-jitter ... jitter)))
                input.indices[i] = Int32(input.vertices.count - 1)
            }
        }

        // Shuffle triangles and rotate their windings.
        if r.bool() {
            var triangles = stride(from: 0, to: input.indices.count, by: 3).map { Array(input.indices[$0 ..< $0 + 3]) }
            for i in stride(from: triangles.count - 1, to: 0, by: -1) {
                triangles.swapAt(i, r.int(0 ... i))
            }
            for i in 0 ..< triangles.count where r.int(0 ... 3) == 0 {
                triangles[i] = [triangles[i][1], triangles[i][2], triangles[i][0]]
            }
            input.indices = triangles.flatMap { $0 }
        }

        let triangleCount = input.indices.count / 3
        if r.bool() {
            let materialCount = r.int(1 ... 255)
            input.materials = (0 ..< triangleCount).map { _ in UInt8(r.int(0 ... materialCount - 1)) }
        }
        input.stride = [0, 0, 0, 12, 16, 20, 32][r.int(0 ... 6)]
        input.weldVertices = r.int(0 ... 2) != 0
        input.weldTolerance = [0, 1e-5, 1e-4, 1e-3, 0.01, 0.1, -1][r.int(0 ... 6)]
        input.useMedianSplit = r.bool()
        input.identifyEdges = r.int(0 ... 3) != 0
        input.clockWiseWinding = r.int(0 ... 3) == 0
        return input
    }

    /// Physics3D's mesh of an input and Box3D's: both nil, or the same
    /// bytes, with the same degenerate indices. Returns Physics3D's and
    /// Box3D's meshes and whether they agree; the caller destroys them.
    fileprivate static func compare(_ input: MeshInput, degenerateCapacity: Int32) -> (UnsafeMutablePointer<Physics3D.b3MeshData>?, UnsafeMutablePointer<CBox3D.b3MeshData>?, Bool) {
        var degenerates = [Int32](repeating: -7, count: Int(max(degenerateCapacity, 1)))
        let ours = input.withDef { def in
            degenerates.withUnsafeMutableBufferPointer { d in
                Physics3D.b3CreateMesh(def, degenerateCapacity > 0 ? d.baseAddress : nil, degenerateCapacity)
            }
        }
        let (theirs, cDegenerates) = C.b3CreateMesh(input, degenerateCapacity)
        if let ours, let theirs {
            return (ours, theirs, blobBytes(ours) == blobBytes(theirs) && degenerates == cDegenerates)
        }
        return (ours, theirs, ours == nil && theirs == nil && degenerates == cDegenerates)
    }

    // MARK: Layout

    @Test func meshTypesHaveBox3DsLayouts() {
        func check<S, T>(_ s: S.Type, _ c: T.Type) {
            #expect(MemoryLayout<S>.stride == MemoryLayout<T>.stride, "\(S.self) stride")
            #expect(MemoryLayout<S>.alignment == MemoryLayout<T>.alignment, "\(S.self) alignment")
            #expect(MemoryLayout<S>.size <= MemoryLayout<T>.stride, "\(S.self) size")
        }
        check(Physics3D.b3MeshDef.self, CBox3D.b3MeshDef.self)
        check(Physics3D.b3MeshTriangle.self, CBox3D.b3MeshTriangle.self)
        check(Physics3D.b3MeshNode.self, CBox3D.b3MeshNode.self)
        check(Physics3D.b3MeshData.self, CBox3D.b3MeshData.self)
        check(Physics3D.b3Mesh.self, CBox3D.b3Mesh.self)
        check(Physics3D.b3MeshEdgeFlags.self, CBox3D.b3MeshEdgeFlags.self)
        check(Physics3D.b3MeshVertexFlags.self, CBox3D.b3MeshVertexFlags.self)

        #expect(MemoryLayout<Physics3D.b3MeshNode>.offset(of: \.data) == Int(b3x_MeshNodeDataOffset()))
        #expect(MemoryLayout<Physics3D.b3MeshNode>.offset(of: \.upperBound) == MemoryLayout<CBox3D.b3MeshNode>.offset(of: \.upperBound))
        #expect(MemoryLayout<Physics3D.b3MeshNode>.offset(of: \.triangleOffset) == MemoryLayout<CBox3D.b3MeshNode>.offset(of: \.triangleOffset))
        #expect(MemoryLayout<Physics3D.b3Mesh>.offset(of: \.scale) == MemoryLayout<CBox3D.b3Mesh>.offset(of: \.scale))
        #expect(MemoryLayout<Physics3D.b3MeshData>.offset(of: \.bounds) == MemoryLayout<CBox3D.b3MeshData>.offset(of: \.bounds))
        #expect(MemoryLayout<Physics3D.b3MeshData>.offset(of: \.surfaceArea) == MemoryLayout<CBox3D.b3MeshData>.offset(of: \.surfaceArea))
        #expect(MemoryLayout<Physics3D.b3MeshData>.offset(of: \.vertexRingOffset) == MemoryLayout<CBox3D.b3MeshData>.offset(of: \.vertexRingOffset))
        #expect(MemoryLayout<Physics3D.b3MeshDef>.offset(of: \.stride) == MemoryLayout<CBox3D.b3MeshDef>.offset(of: \.stride))
        #expect(MemoryLayout<Physics3D.b3MeshDef>.offset(of: \.weldTolerance) == MemoryLayout<CBox3D.b3MeshDef>.offset(of: \.weldTolerance))
        #expect(MemoryLayout<Physics3D.b3MeshDef>.offset(of: \.weldVertices) == MemoryLayout<CBox3D.b3MeshDef>.offset(of: \.weldVertices))
        #expect(MemoryLayout<Physics3D.b3MeshDef>.offset(of: \.clockWiseWinding) == MemoryLayout<CBox3D.b3MeshDef>.offset(of: \.clockWiseWinding))

        #expect(Physics3D.B3_MESH_VERSION == UInt64(CBox3D.B3_MESH_VERSION))
        #expect(Int32(Physics3D.B3_BOUNDARY_EDGE_ANGLE) == CBox3D.B3_BOUNDARY_EDGE_ANGLE)
        let flags: [(Physics3D.b3MeshEdgeFlags, CBox3D.b3MeshEdgeFlags)] = [
            (Physics3D.b3_concaveEdge1, CBox3D.b3_concaveEdge1), (Physics3D.b3_concaveEdge2, CBox3D.b3_concaveEdge2),
            (Physics3D.b3_concaveEdge3, CBox3D.b3_concaveEdge3), (Physics3D.b3_inverseConcaveEdge1, CBox3D.b3_inverseConcaveEdge1),
            (Physics3D.b3_inverseConcaveEdge2, CBox3D.b3_inverseConcaveEdge2), (Physics3D.b3_inverseConcaveEdge3, CBox3D.b3_inverseConcaveEdge3),
            (Physics3D.b3_allConcaveEdges, CBox3D.b3_allConcaveEdges), (Physics3D.b3_flatEdge1, CBox3D.b3_flatEdge1),
            (Physics3D.b3_flatEdge2, CBox3D.b3_flatEdge2), (Physics3D.b3_flatEdge3, CBox3D.b3_flatEdge3),
            (Physics3D.b3_allFlatEdges, CBox3D.b3_allFlatEdges),
        ]
        for (s, c) in flags {
            #expect(s.rawValue == c.rawValue)
        }
        #expect(Physics3D.b3_flatVertex.rawValue == CBox3D.b3_flatVertex.rawValue)
        #expect(Physics3D.b3_concaveVertex.rawValue == CBox3D.b3_concaveVertex.rawValue)

        // The node union's bits: axis and type in the low 2 bits.
        var node = CBox3D.b3MeshNode()
        node.data.asNode.axis = 2
        node.data.asNode.childOffset = 0x1234_5678 & 0x3FFF_FFFF
        let ours: Physics3D.b3MeshNode = reinterpret(node)
        #expect(ours.data.asNode.axis == 2 && ours.data.asNode.childOffset == 0x1234_5678 & 0x3FFF_FFFF)
        var leaf = Physics3D.b3MeshNode()
        leaf.data.asLeaf = Physics3D.b3MeshNodeData.AsLeaf(type: 3, triangleCount: 77)
        let theirs: CBox3D.b3MeshNode = reinterpret(leaf)
        #expect(theirs.data.asLeaf.type == 3 && theirs.data.asLeaf.triangleCount == 77)
    }

    // MARK: Creation

    @Test(arguments: 0 ..< 8)
    func meshesAreBox3Ds(kind: Int) {
        var r = Random(seed: 3100 + UInt64(kind))
        var made = 0
        var mismatches: [Int] = []
        for index in 0 ..< 400 {
            let input = Self.input(&r, kind: kind)
            let capacity: Int32 = [0, 1, 4, 1000][r.int(0 ... 3)]
            let (ours, theirs, same) = Self.compare(input, degenerateCapacity: capacity)
            if !same {
                mismatches.append(index)
            }
            if ours != nil {
                made += 1
            }
            Physics3D.b3DestroyMesh(ours)
            if let theirs {
                CBox3D.b3DestroyMesh(theirs)
            }
        }
        #expect(mismatches.isEmpty, "kind \(kind): \(mismatches.count) meshes differ, the first \(mismatches.first ?? -1)")
        #expect(made > 300, "kind \(kind): only \(made) meshes made")
    }

    @Test func badDefinitionsMakeNoMesh() {
        var r = Random(seed: 3200)
        var base = Self.terrain(&r)
        base.identifyEdges = true
        var inputs: [MeshInput] = []
        for stride in [4, 8, 13, 18, 4100, 8192] {
            var input = base
            input.stride = stride
            inputs.append(input)
        }
        var tooFew = base
        tooFew.vertices = Array(base.vertices.prefix(2))
        tooFew.indices = [0, 1, 1]
        inputs.append(tooFew)
        var allDegenerate = base
        allDegenerate.indices = [0, 0, 1, 2, 2, 2]
        inputs.append(allDegenerate)
        var huge = base
        huge.vertices[0] = b3Vec3(x: 1e12, y: 0, z: 0)
        inputs.append(huge)
        for (i, input) in inputs.enumerated() {
            let (ours, theirs, same) = Self.compare(input, degenerateCapacity: 8)
            #expect(same && ours == nil && theirs == nil, "case \(i)")
            Physics3D.b3DestroyMesh(ours)
            if let theirs {
                CBox3D.b3DestroyMesh(theirs)
            }
        }
    }

    /// Box3D's generators and Physics3D's, over several parameter sets.
    fileprivate static func generated(_ r: inout Random) -> [(String, UnsafeMutablePointer<Physics3D.b3MeshData>?, UnsafeMutablePointer<CBox3D.b3MeshData>?)] {
        var meshes: [(String, UnsafeMutablePointer<Physics3D.b3MeshData>?, UnsafeMutablePointer<CBox3D.b3MeshData>?)] = []
        for i in 0 ..< 6 {
            let x = Int32(r.int(1 ... 40))
            let z = Int32(r.int(1 ... 40))
            let w = r.float(0.1 ... 3)
            let m = Int32([0, 1, 3, 255][r.int(0 ... 3)])
            let e = r.bool()
            meshes.append(("grid \(i)", Physics3D.b3CreateGridMesh(x, z, w, m, e), CBox3D.b3CreateGridMesh(x, z, w, m, e)))
        }
        for i in 0 ..< 6 {
            let x = Int32(r.int(1 ... 40))
            let z = Int32(r.int(1 ... 40))
            let w = r.float(0.1 ... 3)
            let a = r.float(0 ... 3)
            let f1 = r.float(0 ... 0.5)
            let f2 = r.float(0 ... 0.5)
            meshes.append(("wave \(i)", Physics3D.b3CreateWaveMesh(x, z, w, a, f1, f2), CBox3D.b3CreateWaveMesh(x, z, w, a, f1, f2)))
        }
        for i in 0 ..< 6 {
            let radial = Int32(r.int(3 ... 40))
            let tubular = Int32(r.int(3 ... 40))
            let radius = r.float(0.5 ... 5)
            let thickness = r.float(0.05 ... 0.45) * radius
            meshes.append(("torus \(i)", Physics3D.b3CreateTorusMesh(radial, tubular, radius, thickness), CBox3D.b3CreateTorusMesh(radial, tubular, radius, thickness)))
        }
        for i in 0 ..< 6 {
            let center = r.vec3(-5 ... 5)
            let extent = r.vec3(0.05 ... 4)
            let e = r.bool()
            meshes.append(("box \(i)", Physics3D.b3CreateBoxMesh(center, extent, e), CBox3D.b3CreateBoxMesh(reinterpret(center), reinterpret(extent), e)))
            meshes.append(("hollow box \(i)", Physics3D.b3CreateHollowBoxMesh(center, extent), CBox3D.b3CreateHollowBoxMesh(reinterpret(center), reinterpret(extent))))
            let h = r.float(0.1 ... 3)
            let top = r.float(0.1 ... 3)
            let bottom = r.float(0.1 ... 3)
            meshes.append(("platform \(i)", Physics3D.b3CreatePlatformMesh(center, h, top, bottom), CBox3D.b3CreatePlatformMesh(reinterpret(center), h, top, bottom)))
        }
        return meshes
    }

    @Test func generatorsAreBox3Ds() {
        var r = Random(seed: 3300)
        for (name, ours, theirs) in Self.generated(&r) {
            if let ours, let theirs {
                #expect(blobBytes(ours) == blobBytes(theirs), "\(name)")
                #expect(Physics3D.b3GetHeight(ours) == CBox3D.b3GetHeight(theirs), "\(name)")
                #expect(Physics3D.b3IsValidMesh(ours) == CBox3DInternal.b3IsValidMesh(theirs), "\(name)")
            } else {
                #expect(ours == nil && theirs == nil, "\(name)")
            }
            Physics3D.b3DestroyMesh(ours)
            if let theirs {
                CBox3D.b3DestroyMesh(theirs)
            }
        }
    }

    // MARK: Helpers

    @Test func quantizeEdgeAngleIsBox3Ds() {
        var r = Random(seed: 3400)
        var values: [Float] = Random.quietSpecials + [3.2, -3.2, 1e9, -1e9, 0.5, -0.5]
        for i in -300 ... 300 {
            // Near the rounding boundaries.
            let boundary = (Float(i) + 0.5) * Physics3D.B3_PI / 127
            values += [boundary, boundary.nextUp, boundary.nextDown]
        }
        for _ in 0 ..< 20_000 {
            values.append(r.float(-4 ... 4))
        }
        for v in values {
            #expect(Physics3D.b3QuantizeEdgeAngle(v) == CBox3DInternal.b3QuantizeEdgeAngle(v), "\(v)")
        }
    }

    @Test func ringDirectionsAndCosSinAreBox3Ds() {
        for code in 0 ... Int(UInt16.max) {
            let ours = Physics3D.b3DecodeRingDirection(UInt16(code))
            let theirs: b3Vec3 = reinterpret(b3x_DecodeRingDirection(UInt16(code)))
            #expect(sameWords(ours, theirs), "code \(code)")
        }
        for code in -254 ... 254 {
            let ours = Physics3D.b3GetQuantizedCosSin(Int32(code))
            let theirs: Physics3D.b3CosSin = reinterpret(b3x_GetQuantizedCosSin(Int32(code)))
            #expect(sameWords(ours, theirs), "code \(code)")
        }
    }

    // MARK: Hash map

    private enum TestMapTraits: b3HashMapTraits {
        typealias Key = UInt64
        typealias Value = Int32
        static func hash(_ key: UInt64) -> UInt64 {
            vt_hash_integer(key)
        }
        static func compare(_ key1: UInt64, _ key2: UInt64) -> Bool {
            key1 == key2
        }
    }

    @Test func hashMapIsVerstable() {
        var r = Random(seed: 3500)
        for run in 0 ..< 300 {
            let count = r.int(0 ... 3000)
            let keyRange = [8, 64, 1000, 1 << 40][r.int(0 ... 3)]
            var kinds: [Int32] = []
            var keys: [UInt64] = []
            var vals: [Int32] = []
            for _ in 0 ..< count {
                var kind = Int32([0, 0, 0, 1, 1, 2, 2, 3, 3][r.int(0 ... 8)])
                if r.int(0 ... 200) == 0 {
                    kind = r.bool() ? 4 : 5
                }
                kinds.append(kind)
                var key = UInt64(r.int(0 ... keyRange))
                if kind == 4 {
                    key = UInt64(r.int(0 ... 4000))
                }
                // Keys that collide in the low bits after hashing are rare; clustered keys aren't.
                keys.append(kind != 4 && r.int(0 ... 3) == 0 ? key << 32 : key)
                vals.append(r.int32(0 ... 1_000_000))
            }

            var map = b3HashMap<TestMapTraits>()
            var results: [Int32] = []
            for i in 0 ..< count {
                switch kinds[i] {
                case 0:
                    let itr = map.insert(keys[i], vals[i])
                    results.append(b3HashMap<TestMapTraits>.isEnd(itr) ? -1 : map.value(itr))
                case 1:
                    let itr = map.getOrInsert(keys[i], vals[i])
                    results.append(b3HashMap<TestMapTraits>.isEnd(itr) ? -1 : map.value(itr))
                case 2:
                    results.append(map.erase(keys[i]) ? 1 : 0)
                case 3:
                    let itr = map.get(keys[i])
                    results.append(b3HashMap<TestMapTraits>.isEnd(itr) ? -1 : map.value(itr))
                case 4:
                    results.append(map.reserve(Int(keys[i])) ? 1 : 0)
                default:
                    results.append(map.shrink() ? 1 : 0)
                }
            }
            var ourKeys: [UInt64] = []
            var ourVals: [Int32] = []
            var itr = map.first()
            while !b3HashMap<TestMapTraits>.isEnd(itr) {
                ourKeys.append(map.key(itr))
                ourVals.append(map.value(itr))
                itr = map.next(itr)
            }
            let ourBuckets = map.bucketCount()
            let ourAlloc = ourBuckets > 0 ? map.totalAllocSize() : 0
            map.cleanup()

            var cResults = [Int32](repeating: 0, count: max(count, 1))
            var cKeys = [UInt64](repeating: 0, count: 4000)
            var cVals = [Int32](repeating: 0, count: 4000)
            var cBuckets = 0
            var cAlloc = 0
            let n = b3x_VertexMapRun(kinds, keys, vals, Int32(count), &cResults, &cKeys, &cVals, 4000, &cBuckets, &cAlloc)
            #expect(results == Array(cResults.prefix(count)), "run \(run)")
            #expect(ourKeys == Array(cKeys.prefix(Int(n))) && ourVals == Array(cVals.prefix(Int(n))), "run \(run)")
            #expect(ourBuckets == cBuckets && ourAlloc == cAlloc, "run \(run): \(ourBuckets) \(cBuckets) \(ourAlloc) \(cAlloc)")
        }
    }

    @Test func arrayGrowsAsBox3Ds() {
        var a = b3Array<Int32>()
        var capacities: [Int32] = []
        for i in 0 ..< 100 {
            Physics3D.b3Array_Push(&a, Int32(i))
            capacities.append(a.capacity)
        }
        #expect(capacities.prefix(10) == [8, 8, 8, 8, 8, 8, 8, 8, 16, 16])
        #expect(a.capacity == 128 && a.count == 100)
        #expect(Physics3D.b3Array_RemoveSwap(&a, 3) == 99 && a[Int32(3)] == 99)
        #expect(Physics3D.b3Array_RemoveSwap(&a, a.count - 1) == Physics3D.B3_NULL_INDEX)
        #expect(Physics3D.b3Array_Pop(&a) == 97)
        var b = b3Array<UInt8>()
        #expect(Physics3D.b3Array_AddIndex(&b) == 0 && b.capacity == 16)
        let source: [UInt8] = Array(repeating: 9, count: 40)
        source.withUnsafeBufferPointer { Physics3D.b3Array_Append(&b, $0.baseAddress, 40) }
        #expect(b.count == 41 && b.capacity == 61)
        Physics3D.b3Array_Destroy(&a)
        Physics3D.b3Array_Destroy(&b)
    }

    #if os(macOS) || os(Linux)
    /// In a process of its own, as the count is the whole process's and other tests allocate meanwhile.
    @Test func arrayCountsItsBytes() async {
        await #expect(processExitsWith: .success) {
            let before = Physics3D.b3GetByteCount()
            var a = b3Array<Int32>(), b = b3Array<UInt8>()
            for i in 0 ..< 100 { Physics3D.b3Array_Push(&a, Int32(i)) }
            _ = Physics3D.b3Array_AddIndex(&b)
            let source: [UInt8] = Array(repeating: 9, count: 40)
            source.withUnsafeBufferPointer { Physics3D.b3Array_Append(&b, $0.baseAddress, 40) }
            #expect(Physics3D.b3GetByteCount() == before + 128 * 4 + 61)
            Physics3D.b3Array_Destroy(&a)
            Physics3D.b3Array_Destroy(&b)
            #expect(Physics3D.b3GetByteCount() == before)
        }
    }
    #endif
}

// MARK: Queries

@Suite struct MeshQueryTests {

    fileprivate static let scales: [b3Vec3] = [
        b3Vec3(x: 1, y: 1, z: 1), b3Vec3(x: 2.5, y: 2.5, z: 2.5), b3Vec3(x: -1, y: 1, z: 1), b3Vec3(x: 2, y: 0.5, z: 1.5),
        b3Vec3(x: -1.5, y: -2, z: 0.7), b3Vec3(x: -1, y: -1, z: -1), b3Vec3(x: 0.3, y: -0.3, z: 0.3), b3Vec3(x: 1, y: 3, z: -0.25),
    ]

    /// Pairs of equal meshes, Physics3D's and Box3D's, of several kinds.
    static func withMeshes(seed: UInt64, _ body: (UnsafePointer<Physics3D.b3MeshData>, UnsafePointer<CBox3D.b3MeshData>, String) -> Void) {
        var r = Random(seed: seed)
        var pairs: [(UnsafeMutablePointer<Physics3D.b3MeshData>?, UnsafeMutablePointer<CBox3D.b3MeshData>?, String)] = []
        for kind in 0 ..< 4 {
            for i in 0 ..< 4 {
                var input = MeshTests.input(&r, kind: kind)
                input.identifyEdges = i != 0
                let (ours, theirs, same) = MeshTests.compare(input, degenerateCapacity: 0)
                #expect(same)
                pairs.append((ours, theirs, "input \(kind).\(i)"))
            }
        }
        pairs += MeshTests.generated(&r).map { ($0.1, $0.2, $0.0) }
        for (ours, theirs, name) in pairs {
            if let ours, let theirs {
                body(ours, theirs, name)
            }
            Physics3D.b3DestroyMesh(ours)
            if let theirs {
                CBox3D.b3DestroyMesh(theirs)
            }
        }
    }

    /// A point near the scaled mesh: on a random triangle, pushed off it.
    fileprivate static func pointNear(_ r: inout Random, _ mesh: UnsafePointer<Physics3D.b3MeshData>, _ scale: b3Vec3, spread: Float) -> b3Vec3 {
        let triangles = Physics3D.b3GetMeshTriangles(mesh)!
        let vertices = Physics3D.b3GetMeshVertices(mesh)!
        let t = triangles[r.int(0 ... Int(mesh.pointee.triangleCount) - 1)]
        let a = r.float(0 ... 1)
        let b = r.float(0 ... 1 - a)
        let p = Physics3D.b3Add(
            Physics3D.b3Add(Physics3D.b3MulSV(1 - a - b, vertices[Int(t.index1)]), Physics3D.b3MulSV(a, vertices[Int(t.index2)])),
            Physics3D.b3MulSV(b, vertices[Int(t.index3)])
        )
        return Physics3D.b3Add(Physics3D.b3Mul(scale, p), r.vec3(-spread ... spread))
    }

    @Test func rayCastMeshIsBox3Ds() {
        var r = Random(seed: 3600)
        var hits = [0, 0]
        Self.withMeshes(seed: 3601) { ours, theirs, name in
            for scale in Self.scales {
                let mesh = Physics3D.b3Mesh(data: ours, scale: scale)
                for i in 0 ..< 60 {
                    let target = Self.pointNear(&r, ours, scale, spread: 0.2)
                    let origin = Physics3D.b3Add(target, r.vec3(-6 ... 6))
                    var translation = Physics3D.b3MulSV(r.float(0.5 ... 2), Physics3D.b3Sub(target, origin))
                    if r.int(0 ... 4) == 0 {
                        translation = r.vec3(-10 ... 10)
                    }
                    let input = Physics3D.b3RayCastInput(origin: origin, translation: translation, maxFraction: r.bool() ? 1 : r.float(0 ... 1))
                    let a = Physics3D.b3RayCastMesh(mesh, input)
                    let b = C.b3RayCastMesh(theirs, scale, input)
                    #expect(sameCast(a, b), "\(name) scale \(scale) case \(i): \(a) \(b)")
                    hits[a.hit ? 1 : 0] += 1
                }
            }
        }
        #expect(hits.allSatisfy { $0 > 1000 }, "\(hits)")
    }

    @Test func shapeCastMeshIsBox3Ds() {
        var r = Random(seed: 3700)
        var hits = [0, 0]
        Self.withMeshes(seed: 3701) { ours, theirs, name in
            for scale in Self.scales {
                let mesh = Physics3D.b3Mesh(data: ours, scale: scale)
                for i in 0 ..< 25 {
                    let target = Self.pointNear(&r, ours, scale, spread: 0.2)
                    let start = Physics3D.b3Add(target, r.vec3(-4 ... 4))
                    let count = [1, 2, 3, 4, 8][r.int(0 ... 4)]
                    let size = r.float(0 ... 0.5)
                    let points = (0 ..< count).map { _ in Physics3D.b3Add(start, r.vec3(-size ... size)) }
                    let radius = r.int(0 ... 2) == 0 ? 0 : r.float(0 ... 0.4)
                    var translation = Physics3D.b3MulSV(r.float(0.5 ... 2), Physics3D.b3Sub(target, start))
                    if r.int(0 ... 4) == 0 {
                        translation = r.vec3(-6 ... 6)
                    }
                    let maxFraction: Float = r.bool() ? 1 : r.float(0 ... 1)
                    let canEncroach = r.bool()
                    let a = points.withUnsafeBufferPointer { p in
                        Physics3D.b3ShapeCastMesh(
                            mesh,
                            Physics3D.b3ShapeCastInput(
                                proxy: Physics3D.b3ShapeProxy(points: p.baseAddress, count: Int32(count), radius: radius),
                                translation: translation, maxFraction: maxFraction, canEncroach: canEncroach
                            )
                        )
                    }
                    let b = C.b3ShapeCastMesh(theirs, scale, points, radius, translation, maxFraction, canEncroach)
                    #expect(sameCast(a, b), "\(name) scale \(scale) case \(i): \(a) \(b)")
                    hits[a.hit ? 1 : 0] += 1
                }
            }
        }
        #expect(hits.allSatisfy { $0 > 500 }, "\(hits)")
    }

    @Test func overlapMeshIsBox3Ds() {
        var r = Random(seed: 3800)
        var results = [0, 0]
        Self.withMeshes(seed: 3801) { ours, theirs, name in
            for scale in Self.scales {
                let mesh = Physics3D.b3Mesh(data: ours, scale: scale)
                for i in 0 ..< 25 {
                    let xf = r.int(0 ... 3) == 0 ? Physics3D.b3Transform_identity : r.transform(-3 ... 3)
                    let center = Self.pointNear(&r, ours, scale, spread: 0.4)
                    let count = [1, 2, 3, 4, 8][r.int(0 ... 4)]
                    let size = r.float(0 ... 0.5)
                    let local = (0 ..< count).map { _ in Physics3D.b3Add(center, r.vec3(-size ... size)) }
                    let points = local.map { Physics3D.b3TransformPoint(xf, $0) }
                    let radius = r.int(0 ... 2) == 0 ? 0 : r.float(0 ... 0.3)
                    let a = points.withUnsafeBufferPointer { p in
                        Physics3D.b3OverlapMesh(mesh, xf, Physics3D.b3ShapeProxy(points: p.baseAddress, count: Int32(count), radius: radius))
                    }
                    let b = C.b3OverlapMesh(theirs, scale, xf, points, radius)
                    #expect(a == b, "\(name) scale \(scale) case \(i)")
                    results[a ? 1 : 0] += 1
                }
            }
        }
        #expect(results.allSatisfy { $0 > 500 }, "\(results)")
    }

    @Test func meshAABBAndHeightAreBox3Ds() {
        var r = Random(seed: 3900)
        Self.withMeshes(seed: 3901) { ours, theirs, name in
            #expect(Physics3D.b3GetHeight(ours) == CBox3D.b3GetHeight(theirs), "\(name)")
            #expect(Physics3D.b3IsValidMesh(ours) == CBox3DInternal.b3IsValidMesh(theirs), "\(name)")
            for scale in Self.scales {
                for _ in 0 ..< 20 {
                    let xf = r.transform(-10 ... 10)
                    let a = Physics3D.b3ComputeMeshAABB(ours, xf, scale)
                    let b: Physics3D.b3AABB = reinterpret(CBox3D.b3ComputeMeshAABB(theirs, reinterpret(xf), reinterpret(scale)))
                    #expect(sameWords(a, b), "\(name)")
                }
            }
        }
    }

    @Test func collideMoverAndMeshIsBox3Ds() {
        var r = Random(seed: 4000)
        var counts = [0, 0]
        Self.withMeshes(seed: 4001) { ours, theirs, name in
            for scale in Self.scales {
                let mesh = Physics3D.b3Mesh(data: ours, scale: scale)
                for i in 0 ..< 25 {
                    let center1 = Self.pointNear(&r, ours, scale, spread: 0.6)
                    let center2 = r.int(0 ... 4) == 0 ? center1 : Physics3D.b3Add(center1, r.vec3(-1 ... 1))
                    let mover = Physics3D.b3Capsule(center1: center1, center2: center2, radius: r.float(0.01 ... 0.8))
                    let capacity = Int32([0, 1, 3, 16, 64][r.int(0 ... 4)])
                    var planes = [Physics3D.b3PlaneResult](repeating: Physics3D.b3PlaneResult(), count: Int(max(capacity, 1)))
                    let count = Physics3D.b3CollideMoverAndMesh(&planes, capacity, mesh, mover)
                    let theirPlanes = C.b3CollideMoverAndMesh(theirs, scale, mover, capacity)
                    let same = Int(count) == theirPlanes.count && zip(planes.prefix(Int(count)), theirPlanes).allSatisfy { sameWords($0, $1) }
                    #expect(same, "\(name) scale \(scale) case \(i): \(count) \(theirPlanes.count)")
                    counts[count > 0 ? 1 : 0] += 1
                }
            }
        }
        #expect(counts.allSatisfy { $0 > 500 }, "\(counts)")
    }

    @Test func queryMeshIsBox3Ds() {
        var r = Random(seed: 4100)
        var total = 0
        Self.withMeshes(seed: 4101) { ours, theirs, name in
            for scale in Self.scales {
                let mesh = Physics3D.b3Mesh(data: ours, scale: scale)
                for i in 0 ..< 10 {
                    let center = Self.pointNear(&r, ours, scale, spread: 1)
                    let half = r.vec3(0 ... 2)
                    let bounds = Physics3D.b3AABB(lowerBound: Physics3D.b3Sub(center, half), upperBound: Physics3D.b3Add(center, half))
                    let stopAfter = r.int(0 ... 3) == 0 ? r.int(1 ... 5) : Int.max
                    var found: [(b3Vec3, b3Vec3, b3Vec3, Int32)] = []
                    Physics3D.b3QueryMesh(mesh, bounds) { a, b, c, index in
                        found.append((a, b, c, index))
                        return found.count < stopAfter
                    }
                    let theirs = C.b3QueryMesh(theirs, scale, bounds, stopAfter: stopAfter)
                    let same = found.count == theirs.count && zip(found, theirs).allSatisfy {
                        sameWords($0.0, $1.0) && sameWords($0.1, $1.1) && sameWords($0.2, $1.2) && $0.3 == $1.3
                    }
                    #expect(same, "\(name) scale \(scale) case \(i): \(found.count) \(theirs.count)")
                    total += found.count
                }
            }
        }
        #expect(total > 10_000, "\(total)")
    }

    @Test func ghostCollisionDataIsBox3Ds() {
        var r = Random(seed: 4200)
        var counts = [0, 0, 0, 0]
        Self.withMeshes(seed: 4201) { ours, theirs, name in
            for scale in Self.scales {
                let mesh = Physics3D.b3Mesh(data: ours, scale: scale)
                let triangleCount = Int(ours.pointee.triangleCount)
                for _ in 0 ..< 60 {
                    let t = r.int32(0 ... triangleCount - 1)
                    let k = r.int32(0 ... 2)
                    var normal = b3Vec3(x: 7, y: 7, z: 7)
                    let a = Physics3D.b3GetMeshNeighborNormal(mesh, t, k, &normal)
                    let (b, cNormal) = C.b3GetMeshNeighborNormal(theirs, scale, t, k)
                    #expect(a == b && sameWords(normal, cNormal), "\(name) neighbor normal \(t) \(k)")
                    counts[a ? 1 : 0] += 1

                    #expect(Physics3D.b3GetMeshVertexFlag(mesh, t, k) == C.b3GetMeshVertexFlag(theirs, scale, t, k), "\(name) vertex flag \(t) \(k)")

                    let n = r.unitVec3()
                    let tolerance = [0, 0.01, 0.1, 0.5][r.int(0 ... 3)] as Float
                    let inRing = Physics3D.b3IsInMeshVertexRing(mesh, t, k, n, tolerance)
                    #expect(inRing == C.b3IsInMeshVertexRing(theirs, scale, t, k, n, tolerance), "\(name) ring \(t) \(k)")
                    counts[inRing ? 3 : 2] += 1
                }
            }
        }
        #expect(counts.allSatisfy { $0 > 1000 }, "\(counts)")
    }
}
