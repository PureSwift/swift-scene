//
//  DistanceTests.swift
//  Physics3DTests
//
//  Box3D's distance.c against Physics3D's, bit for bit, over seeded random
//  spheres, capsules, boxes and point clouds, transforms and sweeps: every
//  function, exported or static, with its simplex caches, debug simplexes and
//  iteration counts.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

@Suite struct DistanceTests {

    // MARK: Proxies

    /// The points of a test's proxies, freed with it.
    final class Points {
        private var blocks: [UnsafeMutablePointer<Physics3D.b3Vec3>] = []

        deinit {
            for block in blocks {
                block.deallocate()
            }
        }

        func proxy(_ points: [Physics3D.b3Vec3], radius: Float) -> Physics3D.b3ShapeProxy {
            let block = UnsafeMutablePointer<Physics3D.b3Vec3>.allocate(capacity: points.count)
            block.initialize(from: points, count: points.count)
            blocks.append(block)
            return Physics3D.b3ShapeProxy(points: UnsafePointer(block), count: Int32(points.count), radius: radius)
        }

        /// A sphere, capsule, box, point cloud, flat polygon, segment or
        /// point cloud with repeated points, around a random offset.
        func random(_ r: inout Random, extent: Float = 1) -> Physics3D.b3ShapeProxy {
            let offset = r.vec3(-0.5 * extent ... 0.5 * extent)
            switch r.int(0 ... 6) {
            case 0:
                // Sphere
                return proxy([offset], radius: r.float(0.05 ... 1))
            case 1:
                // Capsule
                let axis = b3MulSV(r.float(0.1 ... extent), r.unitVec3())
                return proxy([b3Sub(offset, axis), b3Add(offset, axis)], radius: r.float(0.05 ... 0.5))
            case 2:
                // Box, possibly rotated and rounded
                let h = r.vec3(0.05 ... extent)
                let q = r.bool() ? b3Quat_identity : r.quat()
                var points: [Physics3D.b3Vec3] = []
                for i in 0 ..< 8 {
                    let corner = Physics3D.b3Vec3(x: i & 1 == 0 ? -h.x : h.x, y: i & 2 == 0 ? -h.y : h.y, z: i & 4 == 0 ? -h.z : h.z)
                    points.append(b3Add(offset, b3RotateVector(q, corner)))
                }
                return proxy(points, radius: r.bool() ? 0 : r.float(0 ... 0.1))
            case 3:
                // Point cloud
                let n = r.int(4 ... 32)
                var points: [Physics3D.b3Vec3] = []
                for _ in 0 ..< n {
                    points.append(b3Add(offset, r.vec3(-extent ... extent)))
                }
                return proxy(points, radius: r.bool() ? 0 : r.float(0 ... 0.2))
            case 4:
                // Flat polygon
                let n = r.int(3 ... 8)
                let q = r.quat()
                var points: [Physics3D.b3Vec3] = []
                for _ in 0 ..< n {
                    let p = Physics3D.b3Vec3(x: r.float(-extent ... extent), y: r.float(-extent ... extent), z: 0)
                    points.append(b3Add(offset, b3RotateVector(q, p)))
                }
                return proxy(points, radius: r.bool() ? 0 : r.float(0 ... 0.2))
            case 5:
                // Bare segment or point
                if r.bool() {
                    return proxy([offset], radius: 0)
                }
                return proxy([offset, b3Add(offset, r.vec3(-extent ... extent))], radius: 0)
            default:
                // Point cloud with repeated and grid points
                let n = r.int(2 ... 12)
                var points: [Physics3D.b3Vec3] = []
                for _ in 0 ..< n {
                    if !points.isEmpty && r.int(0 ... 2) == 0 {
                        points.append(points[r.int(0 ... points.count - 1)])
                    } else {
                        let p = Physics3D.b3Vec3(x: Float(r.int(-2 ... 2)), y: Float(r.int(-2 ... 2)), z: Float(r.int(-2 ... 2)))
                        points.append(b3Add(offset, b3MulSV(0.5 * extent, p)))
                    }
                }
                return proxy(points, radius: r.bool() ? 0 : r.float(0 ... 0.3))
            }
        }
    }

    static func sweep(_ r: inout Random, _ range: ClosedRange<Float>) -> Physics3D.b3Sweep {
        let c1 = r.vec3(range)
        let c2 = r.int(0 ... 4) == 0 ? c1 : b3Add(c1, r.vec3(range))
        let q1 = r.quat()
        let q2: Physics3D.b3Quat
        switch r.int(0 ... 3) {
        case 0: q2 = q1
        case 1: q2 = r.quat()
        default: q2 = b3NormalizeQuat(b3Quat(v: b3Add(q1.v, r.vec3(-0.3 ... 0.3)), s: q1.s + r.float(-0.3 ... 0.3)))
        }
        let localCenter = r.bool() ? b3Vec3_zero : r.vec3(-0.5 ... 0.5)
        return Physics3D.b3Sweep(localCenter: localCenter, c1: c1, c2: c2, q1: q1, q2: q2)
    }

    // MARK: Comparison

    /// Records mismatches, keeping the first few descriptions.
    struct Tally {
        var cases = 0
        var wrong = 0
        var first: [String] = []

        mutating func check(_ ok: Bool, _ message: @autoclosure () -> String) {
            cases += 1
            if !ok {
                wrong += 1
                if first.count < 5 {
                    first.append(message())
                }
            }
        }

        func expectAllMatched(_ name: String, atLeast minimum: Int = 1_000) {
            #expect(wrong == 0, "\(name): \(wrong) of \(cases) differ from C. \(first.joined(separator: " | "))")
            #expect(cases >= minimum, "\(name): only \(cases) cases")
        }
    }

    // MARK: Layouts

    @Test func separationFunctionHasBox3DsLayout() {
        #expect(MemoryLayout<Physics3D.b3SeparationType>.size == MemoryLayout<CBox3DInternal.b3SeparationType>.size)
        #expect(MemoryLayout<Physics3D.b3SeparationFunction>.stride == MemoryLayout<CBox3DInternal.b3SeparationFunction>.stride)
        #expect(MemoryLayout<Physics3D.b3SeparationFunction>.alignment == MemoryLayout<CBox3DInternal.b3SeparationFunction>.alignment)
        #expect(MemoryLayout<Physics3D.b3SeparationFunction>.offset(of: \.sweepA) == MemoryLayout<CBox3DInternal.b3SeparationFunction>.offset(of: \.sweepA))
        #expect(MemoryLayout<Physics3D.b3SeparationFunction>.offset(of: \.sweepB) == MemoryLayout<CBox3DInternal.b3SeparationFunction>.offset(of: \.sweepB))
        #expect(MemoryLayout<Physics3D.b3SeparationFunction>.offset(of: \.witness1) == MemoryLayout<CBox3DInternal.b3SeparationFunction>.offset(of: \.witness1))
        #expect(MemoryLayout<Physics3D.b3SeparationFunction>.offset(of: \.witness2) == MemoryLayout<CBox3DInternal.b3SeparationFunction>.offset(of: \.witness2))
        #expect(MemoryLayout<Physics3D.b3SeparationFunction>.offset(of: \.type) == MemoryLayout<CBox3DInternal.b3SeparationFunction>.offset(of: \.type))
        #expect(Physics3D.b3_separationUnknown.rawValue == CBox3DInternal.b3_separationUnknown.rawValue)
        #expect(Physics3D.b3_separationVertices.rawValue == CBox3DInternal.b3_separationVertices.rawValue)
        #expect(Physics3D.b3_separationEdges.rawValue == CBox3DInternal.b3_separationEdges.rawValue)
        #expect(Physics3D.b3_separationFaceA.rawValue == CBox3DInternal.b3_separationFaceA.rawValue)
        #expect(Physics3D.b3_separationFaceB.rawValue == CBox3DInternal.b3_separationFaceB.rawValue)
    }

    // MARK: Support

    @Test func supportIsBox3Ds() {
        var r = Random(seed: 301)
        let points = Points()
        var proxyTally = Tally()
        var pointTally = Tally()
        for index in 0 ..< 20_000 {
            let proxy = points.random(&r, extent: r.float(0.1 ... 50))
            let axis = r.int(0 ... 9) == 0 ? b3Vec3_zero : (r.bool() ? r.unitVec3() : r.vec3(-10 ... 10, special: true))
            let ours = Physics3D.b3GetProxySupport(proxy, axis)
            let theirs = C.b3GetProxySupport(proxy, axis)
            proxyTally.check(ours == theirs, "case \(index): \(ours) vs \(theirs)")
            let ours2 = Physics3D.b3GetPointSupport(proxy.points!, proxy.count, axis)
            let theirs2 = C.b3GetPointSupport(proxy.points!, proxy.count, axis)
            pointTally.check(ours2 == theirs2, "case \(index): \(ours2) vs \(theirs2)")
        }
        proxyTally.expectAllMatched("b3GetProxySupport")
        pointTally.expectAllMatched("b3GetPointSupport")
    }

    // MARK: Simplex

    /// A random point, or one of the few before it, or on a line or plane through them.
    static func simplexPoint(_ r: inout Random, _ previous: [Physics3D.b3Vec3]) -> Physics3D.b3Vec3 {
        switch r.int(0 ... 9) {
        case 0 where !previous.isEmpty:
            return previous[r.int(0 ... previous.count - 1)]
        case 1 where previous.count >= 2:
            return b3Lerp(previous[0], previous[1], r.float(0 ... 1))
        case 2 where previous.count >= 3:
            return b3Blend3(0.3, previous[0], 0.3, previous[1], r.float(0 ... 1), previous[2])
        case 3:
            return Physics3D.b3Vec3(x: Float(r.int(-2 ... 2)), y: Float(r.int(-2 ... 2)), z: Float(r.int(-2 ... 2)))
        default:
            return r.vec3(-3 ... 3)
        }
    }

    static func simplex(_ r: inout Random, count: Int32) -> Physics3D.b3Simplex {
        var simplex = Physics3D.b3Simplex()
        simplex.count = count
        var ws: [Physics3D.b3Vec3] = []
        for i in 0 ..< Int(count) {
            let w = simplexPoint(&r, ws)
            ws.append(w)
            let wA = r.vec3(-3 ... 3)
            simplex.vertices[i] = Physics3D.b3SimplexVertex(
                wA: wA, wB: b3Add(wA, w), w: w, a: r.float(0 ... 1), indexA: r.int32(0 ... 300), indexB: r.int32(0 ... 300)
            )
        }
        return simplex
    }

    @Test func barycentricCoordsAreBox3Ds() {
        var r = Random(seed: 302)
        var tally = Tally()
        for index in 0 ..< 20_000 {
            var ws: [Physics3D.b3Vec3] = []
            for _ in 0 ..< 4 {
                ws.append(Self.simplexPoint(&r, ws))
            }
            var edge: (Float, Float, Float) = (0, 0, 0)
            Physics3D.b3BarycentricCoordsEdge(&edge, ws[0], ws[1])
            tally.check(sameWords(edge, C.b3BarycentricCoordsEdge(ws[0], ws[1])), "edge \(index)")
            var tri: (Float, Float, Float, Float) = (0, 0, 0, 0)
            Physics3D.b3BarycentricCoordsTri(&tri, ws[0], ws[1], ws[2])
            tally.check(sameWords(tri, C.b3BarycentricCoordsTri(ws[0], ws[1], ws[2])), "tri \(index)")
            var tet: (Float, Float, Float, Float, Float) = (0, 0, 0, 0, 0)
            Physics3D.b3BarycentricCoordsTet(&tet, ws[0], ws[1], ws[2], ws[3])
            tally.check(sameWords(tet, C.b3BarycentricCoordsTet(ws[0], ws[1], ws[2], ws[3])), "tet \(index)")
        }
        tally.expectAllMatched("b3BarycentricCoords")
    }

    @Test func metricCacheAndWitnessPointsAreBox3Ds() {
        var r = Random(seed: 303)
        var metricTally = Tally()
        var cacheTally = Tally()
        var witnessTally = Tally()
        for index in 0 ..< 20_000 {
            let simplex = Self.simplex(&r, count: r.int32(1 ... 4))

            let metric = Physics3D.b3GetMetric(simplex)
            let cMetric = C.b3GetMetric(simplex)
            metricTally.check(same(metric, cMetric), "case \(index): \(metric) vs \(cMetric)")

            var cache = Physics3D.b3SimplexCache(metric: r.float(-1 ... 1), count: UInt16(r.int(0 ... 4)))
            for i in 0 ..< 4 {
                cache.indexA[i] = UInt8(r.int(0 ... 255))
                cache.indexB[i] = UInt8(r.int(0 ... 255))
            }
            var cCache = cache
            Physics3D.b3WriteCache(&cache, simplex)
            C.b3WriteCache(&cCache, simplex)
            cacheTally.check(bytes(cache) == bytes(cCache), "case \(index)")

            var a = r.vec3(-1 ... 1), b = r.vec3(-1 ... 1)
            var cA = a, cB = b
            Physics3D.b3ComputeWitnessPoints(simplex, &a, &b)
            C.b3ComputeWitnessPoints(simplex, &cA, &cB)
            witnessTally.check(sameWords(a, cA) && sameWords(b, cB), "case \(index)")
        }
        metricTally.expectAllMatched("b3GetMetric")
        cacheTally.expectAllMatched("b3WriteCache")
        witnessTally.expectAllMatched("b3ComputeWitnessPoints")
    }

    @Test func solveSimplexIsBox3Ds() {
        var r = Random(seed: 304)
        var tallies = [Tally(), Tally(), Tally()]
        var reduced = [Int32: Int]()
        for index in 0 ..< 60_000 {
            let count = Int32(2 + index % 3)
            let simplex = Self.simplex(&r, count: count)
            var ours = simplex
            var theirs = simplex
            let solved: Bool
            switch count {
            case 2: solved = Physics3D.b3SolveSimplex2(&ours)
            case 3: solved = Physics3D.b3SolveSimplex3(&ours)
            default: solved = Physics3D.b3SolveSimplex4(&ours)
            }
            let cSolved = C.b3SolveSimplex(&theirs)
            reduced[count * 10 + (solved ? ours.count : 0), default: 0] += 1
            tallies[Int(count) - 2].check(solved == cSolved && sameWords(ours, theirs), "count \(count) case \(index): solved \(solved) vs \(cSolved), count \(ours.count) vs \(theirs.count)")
        }
        tallies[0].expectAllMatched("b3SolveSimplex2")
        tallies[1].expectAllMatched("b3SolveSimplex3")
        tallies[2].expectAllMatched("b3SolveSimplex4")
        // Each solver reaches each reduction: 2 to 1 and 2, 3 to 1, 2 and 3, 4 to 1 through 4.
        for key: Int32 in [21, 22, 31, 32, 33, 41, 42, 43, 44] {
            #expect(reduced[key, default: 0] > 0, "no case of count \(key / 10) reduced to \(key % 10)")
        }
    }

    // MARK: Distance

    /// A cache naming valid points, with its metric right half the time so it survives.
    static func randomCache(
        _ r: inout Random, _ proxyA: Physics3D.b3ShapeProxy, _ proxyB: Physics3D.b3ShapeProxy, _ xf: Physics3D.b3Transform
    ) -> Physics3D.b3SimplexCache {
        var cache = Physics3D.b3SimplexCache()
        cache.count = UInt16(r.int(1 ... 4))
        var simplex = Physics3D.b3Simplex()
        simplex.count = Int32(cache.count)
        let m = b3MakeMatrixFromQuat(xf.q)
        for i in 0 ..< Int(cache.count) {
            let a = r.int(0 ... Int(proxyA.count) - 1)
            let b = r.int(0 ... Int(proxyB.count) - 1)
            cache.indexA[i] = UInt8(a)
            cache.indexB[i] = UInt8(b)
            let wA = proxyA.points![a]
            let wB = b3Add(b3MulMV(m, proxyB.points![b]), xf.p)
            simplex.vertices[i].w = b3Sub(wB, wA)
        }
        cache.metric = r.bool() ? Physics3D.b3GetMetric(simplex) : r.float(0 ... 2)
        return cache
    }

    @Test func shapeDistanceIsBox3Ds() {
        var r = Random(seed: 305)
        let points = Points()
        var tally = Tally()
        var overlaps = 0
        var warm = 0
        let capacity = 40
        let ours = UnsafeMutablePointer<Physics3D.b3Simplex>.allocate(capacity: capacity)
        let theirs = UnsafeMutablePointer<Physics3D.b3Simplex>.allocate(capacity: capacity)
        defer {
            ours.deallocate()
            theirs.deallocate()
        }
        for index in 0 ..< 30_000 {
            let extent = r.int(0 ... 9) == 0 ? r.float(10 ... 100) : 1
            let proxyA = points.random(&r, extent: extent)
            let proxyB = points.random(&r, extent: extent)
            var xf = Physics3D.b3Transform(p: r.vec3(-3 * extent ... 3 * extent), q: r.quat())
            var input = Physics3D.b3DistanceInput(proxyA: proxyA, proxyB: proxyB, transform: xf, useRadii: r.bool())

            var cache = Physics3D.b3SimplexCache()
            if r.int(0 ... 3) == 0 {
                cache = Self.randomCache(&r, proxyA, proxyB, xf)
            }

            // Twice: the second time warm started from the first's cache, the shapes moved a little.
            for pass in 0 ..< 2 {
                let simplexCapacity = Int32(r.int(0 ... 5) == 0 ? r.int(0 ... 3) : capacity)
                let useSimplexes = r.int(0 ... 3) != 0
                ours.initialize(repeating: Physics3D.b3Simplex(), count: capacity)
                theirs.initialize(repeating: Physics3D.b3Simplex(), count: capacity)
                var cCache = cache
                let output = Physics3D.b3ShapeDistance(input, &cache, useSimplexes ? ours : nil, simplexCapacity)
                let cOutput = C.b3ShapeDistance(input, &cCache, useSimplexes ? theirs : nil, simplexCapacity)
                var ok = sameWords(output, cOutput) && bytes(cache) == bytes(cCache)
                for i in 0 ..< capacity where !sameWords(ours[i], theirs[i]) {
                    ok = false
                }
                tally.check(
                    ok,
                    "case \(index) pass \(pass): distance \(output.distance) vs \(cOutput.distance), iterations \(output.iterations) vs \(cOutput.iterations), simplexCount \(output.simplexCount) vs \(cOutput.simplexCount), cache \(cache.count) vs \(cCache.count)"
                )
                if output.distance == 0 {
                    overlaps += 1
                }
                if pass == 1 && cache.count > 0 {
                    warm += 1
                }
                xf.p = b3Add(xf.p, r.vec3(-0.1 ... 0.1))
                xf.q = b3NormalizeQuat(b3Quat(v: b3Add(xf.q.v, r.vec3(-0.05 ... 0.05)), s: xf.q.s))
                input.transform = xf
            }
        }
        tally.expectAllMatched("b3ShapeDistance")
        #expect(overlaps > 1_000 && overlaps < 50_000, "overlaps \(overlaps)")
        #expect(warm > 1_000, "warm starts \(warm)")
    }

    // MARK: Shape cast

    @Test func shapeCastIsBox3Ds() {
        var r = Random(seed: 306)
        let points = Points()
        var tally = Tally()
        var hits = 0
        for index in 0 ..< 30_000 {
            let proxyA = points.random(&r)
            let proxyB = points.random(&r)
            let transform = Physics3D.b3Transform(p: r.vec3(-4 ... 4), q: r.quat())
            var translation = b3MulSV(r.float(0.5 ... 3), b3Neg(transform.p))
            if r.bool() {
                translation = b3Add(translation, r.vec3(-2 ... 2))
            }
            let input = Physics3D.b3ShapeCastPairInput(
                proxyA: proxyA, proxyB: proxyB, transform: transform, translationB: translation,
                maxFraction: r.int(0 ... 2) == 0 ? r.float(0 ... 1) : 1, canEncroach: r.bool()
            )
            let ours = Physics3D.b3ShapeCast(input)
            let theirs = C.b3ShapeCast(input)
            tally.check(
                sameWords(ours, theirs),
                "case \(index): hit \(ours.hit) vs \(theirs.hit), fraction \(ours.fraction) vs \(theirs.fraction), iterations \(ours.iterations) vs \(theirs.iterations)"
            )
            if ours.hit {
                hits += 1
            }
        }
        tally.expectAllMatched("b3ShapeCast")
        #expect(hits > 3_000 && hits < 27_000, "hits \(hits)")
    }

    // MARK: Sweeps

    @Test func sweepTransformIsBox3Ds() {
        var r = Random(seed: 307)
        var tally = Tally()
        var finalTally = Tally()
        for index in 0 ..< 20_000 {
            let sweep = Self.sweep(&r, -10 ... 10)
            let times: [Float] = [0, 1, 0.5, r.float(0 ... 1)]
            let time = times[index % times.count]
            let ours = Physics3D.b3GetSweepTransform(sweep, time)
            let theirs = C.b3GetSweepTransform(sweep, time)
            tally.check(sameWords(ours, theirs), "case \(index) time \(time)")
            finalTally.check(sameWords(Physics3D.b3GetFinalSweepTransform(sweep), C.b3GetFinalSweepTransform(sweep)), "case \(index)")
        }
        tally.expectAllMatched("b3GetSweepTransform")
        finalTally.expectAllMatched("b3GetFinalSweepTransform")
    }

    // MARK: Separation functions

    @Test func uniqueCountAndFastEdgesAreBox3Ds() {
        var tally = Tally()
        for count: Int32 in 1 ... 3 {
            for a: Int32 in 0 ... 2 {
                for b: Int32 in 0 ... 2 {
                    for c: Int32 in 0 ... 2 {
                        var v = FixedArray3<Int32>(repeating: 0)
                        v[0] = a
                        v[1] = b
                        v[2] = c
                        tally.check(Physics3D.b3UniqueCount(count, v) == C.b3UniqueCount(count, v), "count \(count) [\(a), \(b), \(c)]")
                    }
                }
            }
        }
        tally.expectAllMatched("b3UniqueCount", atLeast: 81)

        var r = Random(seed: 308)
        var edges = Tally()
        for index in 0 ..< 20_000 {
            let xfA = r.transform(-5 ... 5)
            let xfB = r.transform(-5 ... 5)
            let edgeA = r.unitVec3()
            let edgeB = r.unitVec3()
            let axis = r.vec3(-1 ... 1)
            edges.check(
                Physics3D.b3CheckFastEdges(xfA, edgeA, xfB, edgeB, axis) == C.b3CheckFastEdges(xfA, edgeA, xfB, edgeB, axis), "case \(index)"
            )
        }
        edges.expectAllMatched("b3CheckFastEdges")
    }

    /// Separation functions from GJK caches, as b3TimeOfImpact makes them,
    /// and from random caches, evaluated over the sweep.
    @Test func separationFunctionsAreBox3Ds() {
        var r = Random(seed: 309)
        let points = Points()
        var makeTally = Tally()
        var findTally = Tally()
        var evaluateTally = Tally()
        var forceTally = Tally()
        var types = [UInt32: Int]()
        let proxyA = UnsafeMutablePointer<Physics3D.b3ShapeProxy>.allocate(capacity: 1)
        let proxyB = UnsafeMutablePointer<Physics3D.b3ShapeProxy>.allocate(capacity: 1)
        defer {
            proxyA.deallocate()
            proxyB.deallocate()
        }
        for index in 0 ..< 30_000 {
            proxyA.initialize(to: points.random(&r))
            proxyB.initialize(to: points.random(&r))
            let sweepA = Self.sweep(&r, -2 ... 2)
            let sweepB = Self.sweep(&r, -2 ... 2)
            let t1 = r.bool() ? 0 : r.float(0 ... 1)

            let xfA = Physics3D.b3GetSweepTransform(sweepA, t1)
            let xfB = Physics3D.b3GetSweepTransform(sweepB, t1)
            var cache = Physics3D.b3SimplexCache()
            var worldNormal: Physics3D.b3Vec3
            if r.int(0 ... 3) == 0 {
                // A random cache, kept to the ones C's asserts allow.
                cache = Self.randomCache(&r, proxyA.pointee, proxyB.pointee, b3InvMulTransforms(xfA, xfB))
                cache.count = UInt16(r.int(1 ... 3))
                var a = FixedArray3<Int32>(repeating: 0)
                var b = FixedArray3<Int32>(repeating: 0)
                for i in 0 ..< 3 {
                    a[i] = Int32(cache.indexA[i])
                    b[i] = Int32(cache.indexB[i])
                }
                let uniqueA = Physics3D.b3UniqueCount(Int32(cache.count), a)
                let uniqueB = Physics3D.b3UniqueCount(Int32(cache.count), b)
                if cache.count == 3 && !(uniqueA == 3 || uniqueB == 3 || (uniqueA == 2 && uniqueB == 2)) {
                    continue
                }
                worldNormal = r.unitVec3()
            } else {
                let input = Physics3D.b3DistanceInput(proxyA: proxyA.pointee, proxyB: proxyB.pointee, transform: b3InvMulTransforms(xfA, xfB), useRadii: false)
                let output = Physics3D.b3ShapeDistance(input, &cache, nil, 0)
                if output.distance <= 0 || cache.count < 1 || cache.count > 3 {
                    continue
                }
                worldNormal = b3RotateVector(xfA.q, output.normal)
            }

            let fcn = Physics3D.b3MakeSeparationFunction(cache, proxyA, sweepA, proxyB, sweepB, worldNormal, t1)
            let cFcn = C.b3MakeSeparationFunction(cache, proxyA, sweepA, proxyB, sweepB, worldNormal, t1)
            makeTally.check(sameWords(fcn, cFcn), "case \(index): type \(fcn.type.rawValue) vs \(cFcn.type.rawValue)")
            types[fcn.type.rawValue, default: 0] += 1

            for _ in 0 ..< 3 {
                let t = r.int(0 ... 3) == 0 ? 1 : r.float(t1 ... 1)
                var indexA: Int32 = 7, indexB: Int32 = 7
                var cIndexA: Int32 = 7, cIndexB: Int32 = 7
                let s = Physics3D.b3FindMinSeparation(fcn, &indexA, &indexB, t)
                let cS = C.b3FindMinSeparation(fcn, &cIndexA, &cIndexB, t)
                findTally.check(same(s, cS) && indexA == cIndexA && indexB == cIndexB, "case \(index) t \(t): \(s) vs \(cS)")

                let index1 = indexA >= 0 ? indexA : r.int32(0 ... Int(proxyA.pointee.count) - 1)
                let index2 = indexB >= 0 ? indexB : r.int32(0 ... Int(proxyB.pointee.count) - 1)
                let beta = r.float(0 ... 1)
                let e = Physics3D.b3EvaluateSeparation(fcn, index1, index2, beta)
                let cE = C.b3EvaluateSeparation(fcn, index1, index2, beta)
                evaluateTally.check(same(e, cE), "case \(index) beta \(beta): \(e) vs \(cE)")
            }

            if fcn.type == Physics3D.b3_separationEdges {
                let beta = r.float(0 ... 1)
                var ours = fcn
                var theirs = fcn
                Physics3D.b3ForceFixedAxis(&ours, beta)
                C.b3ForceFixedAxis(&theirs, beta)
                forceTally.check(sameWords(ours, theirs), "case \(index) beta \(beta)")
            }
        }
        makeTally.expectAllMatched("b3MakeSeparationFunction")
        findTally.expectAllMatched("b3FindMinSeparation")
        evaluateTally.expectAllMatched("b3EvaluateSeparation")
        forceTally.expectAllMatched("b3ForceFixedAxis", atLeast: 100)
        for type in [Physics3D.b3_separationVertices, Physics3D.b3_separationEdges, Physics3D.b3_separationFaceA, Physics3D.b3_separationFaceB] {
            #expect(types[type.rawValue, default: 0] > 50, "separation type \(type.rawValue): \(types[type.rawValue, default: 0]) cases")
        }
    }

    // MARK: Time of impact

    @Test func timeOfImpactIsBox3Ds() {
        var r = Random(seed: 310)
        let points = Points()
        var tally = Tally()
        var states = [UInt32: Int]()
        for index in 0 ..< 30_000 {
            let proxyA = points.random(&r)
            let proxyB = points.random(&r)
            var sweepA = Self.sweep(&r, -2 ... 2)
            var sweepB = Self.sweep(&r, -2 ... 2)
            if r.bool() {
                // Head on: B sweeps through A's start.
                sweepB.c2 = b3Add(sweepA.c1, r.vec3(-0.5 ... 0.5))
                sweepB.c1 = b3Add(sweepB.c2, b3MulSV(r.float(2 ... 6), r.unitVec3()))
                sweepA.c2 = sweepA.c1
            }
            if r.int(0 ... 9) == 0 {
                // Far from the origin
                let shift = r.vec3(-1000 ... 1000)
                sweepA.c1 = b3Add(sweepA.c1, shift)
                sweepA.c2 = b3Add(sweepA.c2, shift)
                sweepB.c1 = b3Add(sweepB.c1, shift)
                sweepB.c2 = b3Add(sweepB.c2, shift)
            }
            let input = Physics3D.b3TOIInput(
                proxyA: proxyA, proxyB: proxyB, sweepA: sweepA, sweepB: sweepB, maxFraction: r.int(0 ... 3) == 0 ? r.float(0.1 ... 1) : 1
            )
            let ours = Physics3D.b3TimeOfImpact(input)
            let theirs = C.b3TimeOfImpact(input)
            tally.check(
                sameWords(ours, theirs),
                "case \(index): state \(ours.state.rawValue) vs \(theirs.state.rawValue), fraction \(ours.fraction) vs \(theirs.fraction), iterations \(ours.distanceIterations)/\(ours.pushBackIterations)/\(ours.rootIterations) vs \(theirs.distanceIterations)/\(theirs.pushBackIterations)/\(theirs.rootIterations)"
            )
            states[ours.state.rawValue, default: 0] += 1
        }
        tally.expectAllMatched("b3TimeOfImpact")
        for state in [Physics3D.b3_toiStateOverlapped, Physics3D.b3_toiStateHit, Physics3D.b3_toiStateSeparated] {
            #expect(states[state.rawValue, default: 0] > 500, "TOI state \(state.rawValue): \(states[state.rawValue, default: 0]) cases")
        }
    }
}
