//
//  HeightFieldTests.swift
//  Physics3DTests
//
//  Box3D's height_field.c against Physics3D's: whole height field blobs
//  compared byte for byte (random fields of many sizes, scales, shapes,
//  clipped heights, holes and materials, both windings, and the grid and
//  wave generators), and the queries on them bit for bit: triangles,
//  materials, neighbor normals, vertex flags and triangles, bounds, ray
//  casts, shape casts, overlaps, triangle queries and mover planes.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing


@Suite struct HeightFieldTests {

    typealias b3Vec3 = Physics3D.b3Vec3
    typealias b3AABB = Physics3D.b3AABB
    typealias b3HeightFieldData = Physics3D.b3HeightFieldData

    typealias Tally = DistanceTests.Tally

    // MARK: Inputs

    /// A random height field definition of one of several kinds: flat,
    /// noisy, smooth waves, terraces (cliffs and coplanar cells), heights
    /// clipped by the global range, a lattice, or (with `specials`) some
    /// infinite and NaN heights.
    static func input(_ r: inout Random, kind: Int, specials: Bool = false, degenerate: Bool = false) -> HeightFieldInput {
        var countX = Int32(r.int(2 ... 24))
        var countZ = Int32(r.int(2 ... 24))
        if r.int(0 ... 9) == 0 {
            countX = Int32(r.int(30 ... 70))
            countZ = Int32(r.int(2 ... 40))
        }
        if degenerate && r.int(0 ... 9) == 0 {
            // A single row or column of grid points: no cells.
            if r.bool() {
                countZ = 1
                countX = Int32(r.int(4 ... 12))
            } else {
                countX = 1
                countZ = Int32(r.int(4 ... 12))
            }
        }

        let scale: b3Vec3
        switch r.int(0 ... 5) {
        case 0: scale = b3Vec3(x: 1, y: 1, z: 1)
        case 1: scale = b3Vec3(x: r.float(0.05 ... 0.3), y: r.float(0.05 ... 0.3), z: r.float(0.05 ... 0.3))
        case 2: scale = b3Vec3(x: r.float(2 ... 20), y: r.float(0.01 ... 0.2), z: r.float(2 ... 20))
        case 3: scale = b3Vec3(x: r.float(0.5 ... 2), y: r.float(5 ... 50), z: r.float(0.5 ... 2))
        default: scale = r.vec3(0.2 ... 3)
        }

        let count = Int(countX * countZ)
        let amplitude: Float = [0.01, 0.5, 2, 20, 200][r.int(0 ... 4)]
        var heights = [Float](repeating: 0, count: count)
        switch kind % 7 {
        case 0:
            // flat
            let h = r.float(-amplitude ... amplitude)
            heights = [Float](repeating: h, count: count)
        case 1:
            // noise
            heights = (0 ..< count).map { _ in r.float(-amplitude ... amplitude) }
        case 2:
            // smooth waves
            let fx = r.float(0.01 ... 0.5)
            let fz = r.float(0.01 ... 0.5)
            for i in 0 ..< count {
                let x = Float(i % Int(countX))
                let z = Float(i / Int(countX))
                heights[i] = amplitude * Physics3D.b3Sin(fx * x + 0.3) * Physics3D.b3Cos(fz * z)
            }
        case 3:
            // terraces
            let step = amplitude * r.float(0.1 ... 1)
            for i in 0 ..< count {
                heights[i] = step * Float(r.int(-3 ... 3))
                if i > 0 && r.int(0 ... 2) > 0 {
                    heights[i] = heights[i - 1]
                }
            }
        case 4:
            // a lattice
            heights = (0 ..< count).map { _ in Float(r.int(-4 ... 4)) }
        case 5:
            // a ramp with noise
            let sx = r.float(-1 ... 1)
            let sz = r.float(-1 ... 1)
            for i in 0 ..< count {
                heights[i] = sx * Float(i % Int(countX)) + sz * Float(i / Int(countX)) + r.float(-0.01 ... 0.01) * amplitude
            }
        default:
            // noise with outliers beyond any range
            heights = (0 ..< count).map { _ in r.int(0 ... 9) == 0 ? r.float(-1.0e6 ... 1.0e6) : r.float(-amplitude ... amplitude) }
        }
        if specials {
            for i in 0 ..< count where r.int(0 ... 15) == 0 {
                heights[i] = [Float.infinity, -Float.infinity, Float.nan, 1.0e38, -1.0e38][r.int(0 ... 4)]
            }
        }

        var lo = heights.filter { $0.isFinite }.min() ?? 0
        var hi = heights.filter { $0.isFinite }.max() ?? 0
        switch r.int(0 ... 5) {
        case 0:
            // Box3D's generators' range
            lo = -256
            hi = 256
        case 1:
            // clipped, both ends
            let mid = 0.5 * (lo + hi)
            let half = 0.5 * (hi - lo) * r.float(0.2 ... 0.9)
            lo = mid - half
            hi = mid + half
        case 2:
            // a single value
            lo = r.float(-amplitude ... amplitude)
            hi = lo
        default:
            // a little wider than the heights
            let margin = r.float(0 ... 2) * (hi - lo) * 0.1
            lo -= margin
            hi += margin
        }
        if lo > hi {
            swap(&lo, &hi)
        }

        let cellCount = Int((countX - 1) * (countZ - 1))
        var materials: [UInt8]?
        switch r.int(0 ... 4) {
        case 0:
            materials = nil
        case 1:
            materials = [UInt8](repeating: 0, count: cellCount)
        default:
            let holeChance = [0, 1, 4, 10][r.int(0 ... 3)]
            materials = (0 ..< cellCount).map { _ in r.int(0 ... 19) < holeChance ? B3_HEIGHT_FIELD_HOLE : UInt8(r.int(0 ... 200)) }
        }

        return HeightFieldInput(
            heights: heights, materials: materials, scale: scale, countX: countX, countZ: countZ, minimum: lo, maximum: hi, clockwise: r.bool()
        )
    }

    /// Physics3D's height field and Box3D's, of the same input.
    final class Pair {
        let ours: UnsafeMutablePointer<b3HeightFieldData>
        let theirs: UnsafeMutablePointer<CBox3D.b3HeightFieldData>

        init(_ input: HeightFieldInput) {
            ours = input.withDef { Physics3D.b3CreateHeightField($0)! }
            theirs = C.b3CreateHeightField(input)!
        }

        deinit {
            Physics3D.b3DestroyHeightField(ours)
            CBox3D.b3DestroyHeightField(theirs)
        }

        var same: Bool {
            blobBytes(ours) == blobBytes(theirs)
        }

        var triangleCount: Int32 {
            Physics3D.b3GetHeightFieldTriangleCount(ours)
        }

        func isHole(_ triangleIndex: Int32) -> Bool {
            Physics3D.b3GetHeightFieldMaterialIndices(ours)![Int(triangleIndex >> 1)] == B3_HEIGHT_FIELD_HOLE
        }

        /// A point on a random solid triangle, moved off it along its normal by up to `offset`;
        /// a point in the bounds if every cell is a hole.
        func surfacePoint(_ r: inout Random, offset: Float) -> b3Vec3 {
            let count = triangleCount
            for _ in 0 ..< 20 {
                let t = Int32(r.int(0 ... Int(count) - 1))
                if isHole(t) {
                    continue
                }
                let triangle = Physics3D.b3GetHeightFieldTriangle(ours, t)
                var u = r.float(0 ... 1)
                var v = r.float(0 ... 1)
                if u + v > 1 {
                    u = 1 - u
                    v = 1 - v
                }
                let a = triangle.vertices[0]
                let p = b3Add(a, b3Add(b3MulSV(u, b3Sub(triangle.vertices[1], a)), b3MulSV(v, b3Sub(triangle.vertices[2], a))))
                let n = b3Normalize(b3Cross(b3Sub(triangle.vertices[1], a), b3Sub(triangle.vertices[2], a)))
                return b3MulAdd(p, r.float(-offset ... offset), n)
            }
            let aabb = ours.pointee.aabb
            return b3Vec3(
                x: r.float(aabb.lowerBound.x ... aabb.upperBound.x), y: r.float(aabb.lowerBound.y ... aabb.upperBound.y),
                z: r.float(aabb.lowerBound.z ... aabb.upperBound.z)
            )
        }

        /// A point near the field: within its bounds widened by `margin` on each side.
        func nearPoint(_ r: inout Random, margin: Float) -> b3Vec3 {
            let aabb = ours.pointee.aabb
            return b3Vec3(
                x: r.float(aabb.lowerBound.x - margin ... aabb.upperBound.x + margin),
                y: r.float(aabb.lowerBound.y - margin ... aabb.upperBound.y + margin),
                z: r.float(aabb.lowerBound.z - margin ... aabb.upperBound.z + margin)
            )
        }

        /// The field's size, the length of its bounds' diagonal, its height capped by its width,
        /// so the margins drawn from it stay a few cells wide.
        var size: Float {
            let d = b3Sub(ours.pointee.aabb.upperBound, ours.pointee.aabb.lowerBound)
            return b3Length(b3Vec3(x: d.x, y: Swift.min(d.y, d.x + d.z), z: d.z))
        }
    }

    /// A field for the queries: finite heights, at least one cell.
    static func queryField(_ r: inout Random) -> Pair {
        Pair(input(&r, kind: r.int(0 ... 6)))
    }

    // MARK: Layout

    @Test func heightFieldTypesHaveBox3DsLayouts() {
        #expect(MemoryLayout<b3HeightFieldData>.size == Int(b3x_HeightFieldDataOffset(16)))
        #expect(MemoryLayout<b3HeightFieldData>.stride == MemoryLayout<CBox3D.b3HeightFieldData>.stride)
        #expect(MemoryLayout<b3HeightFieldData>.alignment == Int(b3x_HeightFieldDataOffset(17)))
        let dataOffsets: [Int?] = [
            MemoryLayout<b3HeightFieldData>.offset(of: \.version), MemoryLayout<b3HeightFieldData>.offset(of: \.hash),
            MemoryLayout<b3HeightFieldData>.offset(of: \.byteCount), MemoryLayout<b3HeightFieldData>.offset(of: \.aabb),
            MemoryLayout<b3HeightFieldData>.offset(of: \.minHeight), MemoryLayout<b3HeightFieldData>.offset(of: \.maxHeight),
            MemoryLayout<b3HeightFieldData>.offset(of: \.heightScale), MemoryLayout<b3HeightFieldData>.offset(of: \.scale),
            MemoryLayout<b3HeightFieldData>.offset(of: \.columnCount), MemoryLayout<b3HeightFieldData>.offset(of: \.rowCount),
            MemoryLayout<b3HeightFieldData>.offset(of: \.heightsOffset), MemoryLayout<b3HeightFieldData>.offset(of: \.materialOffset),
            MemoryLayout<b3HeightFieldData>.offset(of: \.flagsOffset), MemoryLayout<b3HeightFieldData>.offset(of: \.vertexFlagOffset),
            MemoryLayout<b3HeightFieldData>.offset(of: \.clockwise), MemoryLayout<b3HeightFieldData>.offset(of: \.padding),
        ]
        for (field, offset) in dataOffsets.enumerated() {
            #expect(offset == Int(b3x_HeightFieldDataOffset(Int32(field))), "b3HeightFieldData field \(field)")
        }

        typealias Def = Physics3D.b3HeightFieldDef
        let defOffsets: [Int?] = [
            MemoryLayout<Def>.offset(of: \.materialIndices), MemoryLayout<Def>.offset(of: \.scale), MemoryLayout<Def>.offset(of: \.countX),
            MemoryLayout<Def>.offset(of: \.globalMinimumHeight), MemoryLayout<Def>.offset(of: \.clockwiseWinding),
        ]
        for (field, offset) in defOffsets.enumerated() {
            #expect(offset == Int(b3x_HeightFieldDataOffset(Int32(18 + field))), "b3HeightFieldDef field \(field)")
        }
        #expect(MemoryLayout<Def>.stride == Int(b3x_HeightFieldDataOffset(23)))
        #expect(MemoryLayout<Def>.alignment == Int(b3x_HeightFieldDataOffset(24)))

        #expect(MemoryLayout<Physics3D.b3MeshVertexFlags>.size == MemoryLayout<CBox3D.b3MeshVertexFlags>.size)
        #expect(MemoryLayout<Physics3D.b3MeshEdgeFlags>.size == MemoryLayout<CBox3D.b3MeshEdgeFlags>.size)
        #expect(Physics3D.b3_allFlatEdges.rawValue == CBox3D.b3_allFlatEdges.rawValue)
        #expect(Physics3D.b3_allConcaveEdges.rawValue == CBox3D.b3_allConcaveEdges.rawValue)
        #expect(Physics3D.b3_inverseConcaveEdge3.rawValue == CBox3D.b3_inverseConcaveEdge3.rawValue)
        #expect(Physics3D.b3_concaveVertex.rawValue == CBox3D.b3_concaveVertex.rawValue)
        #expect(Physics3D.B3_HEIGHT_FIELD_VERSION == CBox3D.B3_HEIGHT_FIELD_VERSION)
        #expect(Int32(Physics3D.B3_HEIGHT_FIELD_HOLE) == CBox3D.B3_HEIGHT_FIELD_HOLE)
        #expect(Physics3D.B3_BOUNDARY_EDGE_ANGLE == CBox3D.B3_BOUNDARY_EDGE_ANGLE)
    }

    // MARK: Creation

    @Test func quantizedEdgeAnglesAreBox3Ds() {
        var r = Random(seed: 1201)
        var tally = Tally()
        for index in 0 ..< 50_000 {
            let radians: Float
            switch r.int(0 ... 5) {
            case 0: radians = [0, -0.0, Physics3D.B3_PI, -Physics3D.B3_PI, 1.0e-30, -1.0e-30][r.int(0 ... 5)]
            case 1:
                // near a rounding boundary
                let step = Physics3D.B3_PI / 127
                radians = (Float(r.int(-127 ... 127)) + 0.5) * step + r.float(-1.0e-6 ... 1.0e-6)
            default: radians = r.float(-3.2 ... 3.2)
            }
            tally.check(Physics3D.b3QuantizeEdgeAngle(radians) == C.b3QuantizeEdgeAngle(radians), "case \(index): \(radians)")
        }
        tally.expectAllMatched("b3QuantizeEdgeAngle")
    }

    @Test(arguments: 0 ..< 7)
    func heightFieldsAreBox3Ds(kind: Int) {
        var r = Random(seed: 1210 + UInt64(kind))
        var tally = Tally()
        var flagged = 0
        var convex = 0
        for index in 0 ..< 400 {
            let input = HeightFieldTests.input(&r, kind: kind, specials: index % 5 == 4, degenerate: true)
            let pair = Pair(input)
            tally.check(pair.same, "case \(index): \(input.countX)x\(input.countZ)")
            let flags = Physics3D.b3GetHeightFieldFlags(pair.ours)!
            for i in 0 ..< Int(pair.triangleCount) where flags[i] != 0 {
                flagged += 1
            }
            let bits = UnsafeRawPointer(pair.ours).advanced(by: Int(pair.ours.pointee.vertexFlagOffset)).assumingMemoryBound(to: UInt8.self)
            for i in 0 ..< Int((input.countX * input.countZ + 7) / 8) {
                convex += bits[i].nonzeroBitCount
            }
        }
        tally.expectAllMatched("b3CreateHeightField kind \(kind)", atLeast: 400)
        #expect(flagged > 100, "kind \(kind): only \(flagged) flagged triangles")
        if kind != 0 {
            #expect(convex > 50, "kind \(kind): only \(convex) convex vertices")
        }
    }

    @Test func gridsAndWavesAreBox3Ds() {
        var r = Random(seed: 1220)
        var tally = Tally()
        for index in 0 ..< 300 {
            let rows = Int32(r.int(2 ... 40))
            let columns = Int32(r.int(2 ... 40))
            let scale = r.vec3(0.1 ... 4)
            let holes = r.bool()
            let ours = Physics3D.b3CreateGrid(rows, columns, scale, holes)!
            let theirs = C.b3CreateGrid(rows, columns, scale, holes)!
            tally.check(blobBytes(ours) == blobBytes(theirs), "grid \(index): \(rows)x\(columns)")
            Physics3D.b3DestroyHeightField(ours)
            CBox3D.b3DestroyHeightField(theirs)

            let rowFrequency = r.float(0 ... 0.5)
            let columnFrequency = r.float(0 ... 0.5)
            let wave = Physics3D.b3CreateWave(rows, columns, scale, rowFrequency, columnFrequency, holes)!
            let cWave = C.b3CreateWave(rows, columns, scale, rowFrequency, columnFrequency, holes)!
            tally.check(blobBytes(wave) == blobBytes(cWave), "wave \(index): \(rows)x\(columns) \(rowFrequency) \(columnFrequency)")
            Physics3D.b3DestroyHeightField(wave)
            CBox3D.b3DestroyHeightField(cWave)
        }
        tally.expectAllMatched("b3CreateGrid and b3CreateWave", atLeast: 600)
    }

    // MARK: Triangles

    @Test func trianglesAreBox3Ds() {
        var r = Random(seed: 1230)
        var triangles = Tally()
        var materials = Tally()
        var corners = Tally()
        var neighbors = Tally()
        var vertexConvex = Tally()
        var vertexTriangles = Tally()
        var counts = Tally()
        var neighborHits = 0
        for index in 0 ..< 300 {
            let pair = HeightFieldTests.queryField(&r)
            let ours = UnsafePointer(pair.ours)
            let theirs = UnsafePointer(pair.theirs)
            counts.check(pair.triangleCount == C.b3GetHeightFieldTriangleCount(theirs), "field \(index)")

            let columnCount = pair.ours.pointee.columnCount
            let rowCount = pair.ours.pointee.rowCount
            for row in 0 ..< rowCount - 1 {
                for column in 0 ..< columnCount - 1 {
                    var ourCorners = FixedArray4(repeating: b3Vec3())
                    Physics3D.b3GetHeightFieldCellCorners(ours, row, column, &ourCorners)
                    let theirCorners = C.b3GetHeightFieldCellCorners(theirs, row, column)
                    corners.check(
                        (0 ..< 4).allSatisfy { sameWords(ourCorners[$0], theirCorners[$0]) }, "field \(index) cell \(row),\(column)"
                    )
                }
            }

            for t in 0 ..< pair.triangleCount {
                materials.check(Physics3D.b3GetHeightFieldMaterial(ours, t) == C.b3GetHeightFieldMaterial(theirs, t), "field \(index) triangle \(t)")
                if !pair.isHole(t) {
                    triangles.check(
                        sameWords(Physics3D.b3GetHeightFieldTriangle(ours, t), C.b3GetHeightFieldTriangle(theirs, t)), "field \(index) triangle \(t)"
                    )
                }
                for k: Int32 in 0 ..< 3 {
                    var ourNormal = b3Vec3(x: 3, y: 4, z: 5)
                    var theirNormal = ourNormal
                    let ourHit = Physics3D.b3GetHeightFieldNeighborNormal(ours, t, k, &ourNormal)
                    let theirHit = C.b3GetHeightFieldNeighborNormal(theirs, t, k, &theirNormal)
                    neighbors.check(ourHit == theirHit && sameWords(ourNormal, theirNormal), "field \(index) triangle \(t) edge \(k)")
                    if ourHit {
                        neighborHits += 1
                    }
                    vertexConvex.check(
                        Physics3D.b3IsHeightFieldVertexConvex(ours, t, k) == C.b3IsHeightFieldVertexConvex(theirs, t, k),
                        "field \(index) triangle \(t) vertex \(k)"
                    )
                }
            }

            for v in 0 ..< columnCount * rowCount {
                var ourTriangles = [Int32](repeating: -7, count: 6)
                let count = Physics3D.b3GetHeightFieldVertexTriangles(ours, v, &ourTriangles)
                vertexTriangles.check(Array(ourTriangles.prefix(Int(count))) == C.b3GetHeightFieldVertexTriangles(theirs, v), "field \(index) vertex \(v)")
            }
        }
        counts.expectAllMatched("b3GetHeightFieldTriangleCount", atLeast: 300)
        corners.expectAllMatched("b3GetHeightFieldCellCorners")
        triangles.expectAllMatched("b3GetHeightFieldTriangle")
        materials.expectAllMatched("b3GetHeightFieldMaterial")
        neighbors.expectAllMatched("b3GetHeightFieldNeighborNormal")
        vertexConvex.expectAllMatched("b3IsHeightFieldVertexConvex")
        vertexTriangles.expectAllMatched("b3GetHeightFieldVertexTriangles")
        #expect(neighborHits > 10_000, "neighbor hits \(neighborHits)")
    }

    // MARK: Queries

    @Test func aabbIsBox3Ds() {
        var r = Random(seed: 1240)
        var tally = Tally()
        for index in 0 ..< 200 {
            let pair = HeightFieldTests.queryField(&r)
            for _ in 0 ..< 10 {
                let transform = r.shapeTransform()
                tally.check(
                    sameWords(Physics3D.b3ComputeHeightFieldAABB(pair.ours, transform), C.b3ComputeHeightFieldAABB(pair.theirs, transform)),
                    "case \(index)"
                )
            }
        }
        tally.expectAllMatched("b3ComputeHeightFieldAABB")
    }

    @Test func rayCastIsBox3Ds() {
        var r = Random(seed: 1250)
        var tally = Tally()
        var hits = 0
        for index in 0 ..< 600 {
            let pair = HeightFieldTests.queryField(&r)
            let size = pair.size
            for _ in 0 ..< 40 {
                let target = pair.surfacePoint(&r, offset: 0.1 * size)
                var origin: b3Vec3
                var translation: b3Vec3
                switch r.int(0 ... 7) {
                case 0:
                    // straight down
                    origin = b3Vec3(x: target.x, y: pair.ours.pointee.aabb.upperBound.y + r.float(0 ... size), z: target.z)
                    translation = b3Vec3(x: 0, y: -r.float(0.5 ... 2) * (origin.y - target.y + 1), z: 0)
                case 1:
                    // horizontal
                    origin = b3Vec3(x: target.x - r.float(-size ... size), y: target.y, z: target.z - r.float(-size ... size))
                    translation = b3MulSV(r.float(0.5 ... 3), b3Sub(target, origin))
                case 2:
                    // zero length
                    origin = target
                    translation = b3Vec3_zero
                case 3:
                    // from outside the grid
                    origin = pair.nearPoint(&r, margin: size)
                    translation = r.vec3(-size ... size)
                default:
                    // aimed at the surface
                    origin = pair.nearPoint(&r, margin: 0.5 * size)
                    translation = b3MulSV(r.float(0.5 ... 2), b3Sub(target, origin))
                }
                let input = Physics3D.b3RayCastInput(origin: origin, translation: translation, maxFraction: r.maxFraction())
                let ours = Physics3D.b3RayCastHeightField(pair.ours, input)
                let theirs = C.b3RayCastHeightField(pair.theirs, input)
                tally.check(sameWords(ours, theirs), "field \(index): hit \(ours.hit) vs \(theirs.hit), fraction \(ours.fraction) vs \(theirs.fraction)")
                if ours.hit {
                    hits += 1
                }
            }
        }
        tally.expectAllMatched("b3RayCastHeightField")
        #expect(hits > 3_000, "hits \(hits)")
    }

    @Test func shapeCastIsBox3Ds() {
        var r = Random(seed: 1260)
        let points = DistanceTests.Points()
        var tally = Tally()
        var hits = 0
        for index in 0 ..< 400 {
            let pair = HeightFieldTests.queryField(&r)
            let size = pair.size
            for _ in 0 ..< 25 {
                let target = pair.surfacePoint(&r, offset: 0.05 * size)
                let extent = Physics3D.b3MaxFloat([0.05, 0.3, 1, 3][r.int(0 ... 3)] * Physics3D.b3MaxFloat(pair.ours.pointee.scale.x, pair.ours.pointee.scale.z), 0.11)
                var proxy = points.random(&r, extent: extent)
                let start: b3Vec3
                switch r.int(0 ... 3) {
                case 0:
                    start = b3Add(target, b3Vec3(x: 0, y: r.float(0 ... 0.5) * size + extent, z: 0))
                case 1:
                    start = pair.nearPoint(&r, margin: size)
                default:
                    start = pair.nearPoint(&r, margin: 0.3 * size)
                }
                let moved = (0 ..< Int(proxy.count)).map { b3Add(proxy.points![$0], start) }
                proxy = points.proxy(moved, radius: proxy.radius)
                var translation = b3MulSV(r.float(0.5 ... 2), b3Sub(target, start))
                if r.int(0 ... 3) == 0 {
                    translation = b3Add(translation, r.vec3(-0.3 * size ... 0.3 * size))
                }
                let input = Physics3D.b3ShapeCastInput(proxy: proxy, translation: translation, maxFraction: r.maxFraction(), canEncroach: r.bool())
                let ours = Physics3D.b3ShapeCastHeightField(pair.ours, input)
                let theirs = C.b3ShapeCastHeightField(pair.theirs, input)
                tally.check(sameWords(ours, theirs), "field \(index): hit \(ours.hit) vs \(theirs.hit), fraction \(ours.fraction) vs \(theirs.fraction)")
                if ours.hit {
                    hits += 1
                }
            }
        }
        tally.expectAllMatched("b3ShapeCastHeightField")
        #expect(hits > 2_000, "hits \(hits)")
    }

    @Test func overlapIsBox3Ds() {
        var r = Random(seed: 1270)
        let points = DistanceTests.Points()
        var tally = Tally()
        var overlaps = 0
        for index in 0 ..< 400 {
            let pair = HeightFieldTests.queryField(&r)
            let size = pair.size
            for _ in 0 ..< 25 {
                let center = r.int(0 ... 4) == 0 ? pair.nearPoint(&r, margin: 0.3 * size) : pair.surfacePoint(&r, offset: 0.05 * size)
                let extent = Physics3D.b3MaxFloat([0.05, 0.3, 1, 3][r.int(0 ... 3)] * Physics3D.b3MaxFloat(pair.ours.pointee.scale.x, pair.ours.pointee.scale.z), 0.11)
                let local = points.random(&r, extent: extent)
                let transform = r.shapeTransform()
                // The proxy in world space: its local points about `center`, out of the field's frame.
                let world = (0 ..< Int(local.count)).map { b3TransformPoint(transform, b3Add(local.points![$0], center)) }
                let proxy = points.proxy(world, radius: local.radius)
                let ours = Physics3D.b3OverlapHeightField(pair.ours, transform, proxy)
                let theirs = C.b3OverlapHeightField(pair.theirs, transform, proxy)
                tally.check(ours == theirs, "field \(index): \(ours) vs \(theirs)")
                if ours {
                    overlaps += 1
                }
            }
        }
        tally.expectAllMatched("b3OverlapHeightField")
        #expect(overlaps > 1_000 && overlaps < 9_000, "overlaps \(overlaps)")
    }

    @Test func queryIsBox3Ds() {
        var r = Random(seed: 1280)
        var tally = Tally()
        var reported = 0
        for index in 0 ..< 400 {
            let pair = HeightFieldTests.queryField(&r)
            let size = pair.size
            for _ in 0 ..< 10 {
                let bounds: b3AABB
                switch r.int(0 ... 5) {
                case 0:
                    // everything, and more
                    let margin = b3Vec3(x: size, y: size, z: size)
                    bounds = b3AABB(lowerBound: b3Sub(pair.ours.pointee.aabb.lowerBound, margin), upperBound: b3Add(pair.ours.pointee.aabb.upperBound, margin))
                case 1:
                    // a thin slab
                    let p = pair.surfacePoint(&r, offset: 0)
                    let h = r.float(0 ... 0.01)
                    bounds = b3AABB(
                        lowerBound: b3Vec3(x: p.x - size, y: p.y - h, z: p.z - size), upperBound: b3Vec3(x: p.x + size, y: p.y + h, z: p.z + size)
                    )
                default:
                    let a = pair.nearPoint(&r, margin: 0.3 * size)
                    let b = b3Add(a, r.vec3(-0.5 * size ... 0.5 * size))
                    bounds = b3AABB(lowerBound: b3Min(a, b), upperBound: b3Max(a, b))
                }
                var ours: [C.QueriedTriangle] = []
                Physics3D.b3QueryHeightField(pair.ours, bounds) { a, b, c, triangleIndex in
                    ours.append((a, b, c, triangleIndex))
                    return r.bool()
                }
                let theirs = C.b3QueryHeightField(pair.theirs, bounds)
                let same = ours.count == theirs.count && zip(ours, theirs).allSatisfy { x, y in
                    sameWords(x.0, y.0) && sameWords(x.1, y.1) && sameWords(x.2, y.2) && x.3 == y.3
                }
                tally.check(same, "field \(index): \(ours.count) vs \(theirs.count) triangles")
                reported += ours.count
            }
        }
        tally.expectAllMatched("b3QueryHeightField", atLeast: 4_000)
        #expect(reported > 10_000, "reported \(reported)")
    }

    @Test func collideMoverIsBox3Ds() {
        var r = Random(seed: 1290)
        var tally = Tally()
        var touching = 0
        var full = 0
        for index in 0 ..< 400 {
            let pair = HeightFieldTests.queryField(&r)
            let size = pair.size
            for _ in 0 ..< 25 {
                let target = pair.surfacePoint(&r, offset: 0.05 * size)
                let mover = r.mover(near: target, reach: 1)
                let capacity = r.int(1 ... 12)
                let garbage = Physics3D.b3PlaneResult(
                    plane: Physics3D.b3Plane(normal: r.vec3(-1 ... 1), offset: 7), point: r.vec3(-1 ... 1), triangleIndex: 3, childIndex: 4, materialIndex: 5
                )
                var ours = [Physics3D.b3PlaneResult](repeating: garbage, count: capacity)
                var theirs = ours
                let ourCount = ours.withUnsafeMutableBufferPointer {
                    Physics3D.b3CollideMoverAndHeightField($0.baseAddress!, Int32(capacity), pair.ours, mover)
                }
                let theirCount = C.b3CollideMoverAndHeightField(&theirs, pair.theirs, mover)
                tally.check(
                    ourCount == theirCount && zip(ours, theirs).allSatisfy { sameWords($0, $1) }, "field \(index): \(ourCount) vs \(theirCount)"
                )
                if ourCount > 0 {
                    touching += 1
                }
                if ourCount == Int32(capacity) {
                    full += 1
                }
            }
        }
        tally.expectAllMatched("b3CollideMoverAndHeightField")
        #expect(touching > 1_000, "touching \(touching)")
        #expect(full > 100, "full \(full)")
    }
}
