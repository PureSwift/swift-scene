// Ported from Quesa's NURB geometries (E3GeometryNURBPatch.cpp, E3GeometryNURBCurve.cpp).
// Copyright (c) 1999-2021, Quesa Developers. All rights reserved.
// Licensed under the BSD 3-Clause License; see LICENSE-Quesa.

import SceneCore

/// A non-uniform rational B-spline curve: control points with weights in `w`, their x, y and z already multiplied by
/// it, as QuickDraw 3D's are; an order (one more than the degree); and order + count knots.
public struct NURBSCurve: Hashable, Sendable {

    public var order: Int
    public var controlPoints: [SIMD4<Float>]
    public var knots: [Float]

    public init(order: Int, controlPoints: [SIMD4<Float>], knots: [Float]) {
        self.order = order
        self.controlPoints = controlPoints
        self.knots = knots
    }

    public var isValid: Bool {
        order >= 2 && controlPoints.count >= order && knots.count == controlPoints.count + order
    }

    /// The curve's point at `u`, between the knots `order - 1` and `count`.
    public func point(at u: Float) -> SIMD3<Float> {
        var sum = SIMD4<Float>.zero
        for i in controlPoints.indices {
            let b = NURBSBasis.value(u, i, order, knots)
            if b != 0 { sum += controlPoints[i] * b }
        }
        return sum.w != 0 ? sum.xyz / sum.w : sum.xyz
    }

    /// The curve as a line strip, with `segments` lines for each span between distinct knots.
    public func makeMesh(segmentsPerSpan: Int = 8) -> MeshBuffer {
        guard isValid else { return .empty }
        let parameters = NURBSBasis.samples(knots, order: order, count: controlPoints.count, segmentsPerSpan: segmentsPerSpan)
        let points = parameters.map(point(at:))
        return MeshBuffer(
            vertexCount: points.count,
            streams: [VertexStream(semantic: .position, vectors: points)],
            submeshes: [Submesh(primitive: .lineStrip, range: 0 ..< points.count, materialIndex: 0)]
        )
    }
}

/// A non-uniform rational B-spline surface: a grid of weighted control points, `columns` of them a row along u,
/// with an order and knots for each direction, as QuickDraw 3D's NURB patches are, and trim loops that cut it.
public struct NURBSPatch: Hashable, Sendable {

    public var uOrder: Int
    public var vOrder: Int
    public var rows: Int
    public var columns: Int
    /// Row by row: `columns` points along u, `rows` times along v.
    public var controlPoints: [SIMD4<Float>]
    public var uKnots: [Float]
    public var vKnots: [Float]
    /// Closed loops of curves in the patch's (u, v) parameter space (x is u, y is v), each curve starting where the one
    /// before it ends. What lies to the left of a loop, going along it, is drawn: a counter-clockwise loop keeps its
    /// inside and a clockwise one cuts a hole. With no counter-clockwise loop, the patch's whole domain is kept but
    /// for the holes.
    public var trimLoops: [[NURBSCurve]]

    public init(uOrder: Int, vOrder: Int, rows: Int, columns: Int, controlPoints: [SIMD4<Float>], uKnots: [Float], vKnots: [Float],
                trimLoops: [[NURBSCurve]] = []) {
        self.uOrder = uOrder
        self.vOrder = vOrder
        self.rows = rows
        self.columns = columns
        self.controlPoints = controlPoints
        self.uKnots = uKnots
        self.vKnots = vKnots
        self.trimLoops = trimLoops
    }

    public var isValid: Bool {
        uOrder >= 2 && vOrder >= 2 && columns >= uOrder && rows >= vOrder
            && controlPoints.count == rows * columns
            && uKnots.count == columns + uOrder && vKnots.count == rows + vOrder
    }

    /// The surface's point at (u, v): the weighted sum over the basis in both directions, divided by the weights'.
    public func point(u: Float, v: Float) -> SIMD3<Float> {
        let uBasis = (0..<columns).map { NURBSBasis.value(u, $0, uOrder, uKnots) }
        let vBasis = (0..<rows).map { NURBSBasis.value(v, $0, vOrder, vKnots) }
        var sum = SIMD4<Float>.zero
        for j in 0..<rows where vBasis[j] != 0 {
            for i in 0..<columns where uBasis[i] != 0 {
                sum += controlPoints[j * columns + i] * (uBasis[i] * vBasis[j])
            }
        }
        return sum.w != 0 ? sum.xyz / sum.w : sum.xyz
    }

    /// The surface as triangles, `segmentsPerSpan` for each span between distinct knots in each direction. The face
    /// is the side du × dv points to.
    public func makeMesh(segmentsPerSpan: Int = 8) -> MeshBuffer {
        guard isValid else { return .empty }
        let us = NURBSBasis.samples(uKnots, order: uOrder, count: columns, segmentsPerSpan: segmentsPerSpan)
        let vs = NURBSBasis.samples(vKnots, order: vOrder, count: rows, segmentsPerSpan: segmentsPerSpan)
        let trims = trimPolygons(segmentsPerSpan: segmentsPerSpan)
        if !trims.isEmpty { return makeTrimmedMesh(us: us, vs: vs, trims: trims) }
        var mesh = MeshAccumulator()
        for v in vs {
            for u in us { addVertex(u: u, v: v, us: us, vs: vs, to: &mesh) }
        }
        let row = us.count
        for j in 0 ..< vs.count - 1 {
            for i in 0 ..< us.count - 1 {
                let a = j * row + i, b = a + 1, c = a + row + 1, d = a + row
                mesh.triangle(a, b, c)
                mesh.triangle(a, c, d)
            }
        }
        return mesh.build(submeshes: [Submesh(range: 0 ..< mesh.indices.count, materialIndex: 0)])
    }

    /// The vertex at (u, v): its point, a normal from differences within the knots, and texture coordinates across
    /// the domain with v running down.
    private func addVertex(u: Float, v: Float, us: [Float], vs: [Float], to mesh: inout MeshAccumulator) {
        let uRange = (us.first ?? 0, us.last ?? 1), vRange = (vs.first ?? 0, vs.last ?? 1)
        let hu = max((uRange.1 - uRange.0) * 1e-3, 1e-6), hv = max((vRange.1 - vRange.0) * 1e-3, 1e-6)
        let p = point(u: u, v: v)
        // One-sided differences at the ends, staying within the knots.
        let u0 = max(u - hu, uRange.0), u1 = min(u + hu, uRange.1)
        let v0 = max(v - hv, vRange.0), v1 = min(v + hv, vRange.1)
        var normal = (point(u: u1, v: v) - point(u: u0, v: v)).cross(point(u: u, v: v1) - point(u: u, v: v0)).normalized
        if normal.lengthSquared == 0 { normal = SIMD3(0, 0, 1) }
        let uv = SIMD2((u - uRange.0) / max(uRange.1 - uRange.0, 1e-20), 1 - (v - vRange.0) / max(vRange.1 - vRange.0, 1e-20))
        mesh.vertex(p, normal, uv)
    }

    // MARK: Trimming

    /// The trim loops as closed polylines in parameter space, sampled finer than the surface.
    func trimPolygons(segmentsPerSpan: Int) -> [[SIMD2<Float>]] {
        trimLoops.compactMap { loop in
            var points: [SIMD2<Float>] = []
            for curve in loop where curve.isValid {
                let parameters = NURBSBasis.samples(curve.knots, order: curve.order, count: curve.controlPoints.count,
                                                    segmentsPerSpan: max(segmentsPerSpan, 8) * 2)
                for t in parameters {
                    let p = curve.point(at: t)
                    let q = SIMD2(p.x, p.y)
                    if let last = points.last, Self.isSame(q, last) { continue }
                    points.append(q)
                }
            }
            if points.count > 1, let first = points.first, let last = points.last, Self.isSame(first, last) {
                points.removeLast()
            }
            return points.count >= 3 && abs(Self.signedArea(points)) > 1e-10 ? points : nil
        }
    }

    /// Whether two parameter points are one.
    static func isSame(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Bool {
        let d = a - b
        return d.x * d.x + d.y * d.y < 1e-14
    }

    /// Twice the polyline's signed area: positive when it winds counter-clockwise.
    static func signedArea(_ loop: [SIMD2<Float>]) -> Float {
        var area: Float = 0
        for i in loop.indices {
            let a = loop[i], b = loop[(i + 1) % loop.count]
            area += a.x * b.y - b.x * a.y
        }
        return area
    }

    /// How many times the loop winds counter-clockwise about the point.
    static func winding(_ p: SIMD2<Float>, _ loop: [SIMD2<Float>]) -> Int {
        var winding = 0
        for i in loop.indices {
            let a = loop[i], b = loop[(i + 1) % loop.count]
            let side = (b.x - a.x) * (p.y - a.y) - (p.x - a.x) * (b.y - a.y)
            if a.y <= p.y {
                if b.y > p.y, side > 0 { winding += 1 }
            } else if b.y <= p.y, side < 0 {
                winding -= 1
            }
        }
        return winding
    }

    /// Whether a segment meets a rectangle, by Liang and Barsky's clipping.
    static func segment(_ a: SIMD2<Float>, _ b: SIMD2<Float>, meets low: SIMD2<Float>, _ high: SIMD2<Float>) -> Bool {
        var t0: Float = 0, t1: Float = 1
        let d = b - a
        for (p, q) in [(-d.x, a.x - low.x), (d.x, high.x - a.x), (-d.y, a.y - low.y), (d.y, high.y - a.y)] {
            if p == 0 {
                if q < 0 { return false }
            } else {
                let r = q / p
                if p < 0 { t0 = max(t0, r) } else { t1 = min(t1, r) }
                if t0 > t1 { return false }
            }
        }
        return true
    }

    /// The patch cut by its trim loops. Cells of the parameter grid that no loop crosses are kept or dropped whole;
    /// those a loop crosses are cut into a finer grid whose triangles are kept when their centres are. A whole cell
    /// beside a cut one fans from its centre through the cut one's finer points, so the surface has no cracks.
    private func makeTrimmedMesh(us: [Float], vs: [Float], trims: [[SIMD2<Float>]]) -> MeshBuffer {
        let nu = us.count - 1, nv = vs.count - 1
        guard nu > 0, nv > 0 else { return .empty }
        let implicitOuter = !trims.contains { Self.signedArea($0) > 0 }
        func kept(_ p: SIMD2<Float>) -> Bool {
            var winding = implicitOuter ? 1 : 0
            for loop in trims { winding += Self.winding(p, loop) }
            return winding > 0
        }
        // The cells between two parameters along one direction.
        func cells(_ values: [Float], _ low: Float, _ high: Float) -> ClosedRange<Int> {
            let first = min(values.lastIndex { $0 <= low } ?? 0, values.count - 2)
            let last = min((values.firstIndex { $0 >= high } ?? values.count - 1) - 1, values.count - 2)
            return first ... max(first, last)
        }
        // Which cells a loop crosses.
        var crossed = [Bool](repeating: false, count: nu * nv)
        for loop in trims {
            for k in loop.indices {
                let a = loop[k], b = loop[(k + 1) % loop.count]
                for j in cells(vs, min(a.y, b.y), max(a.y, b.y)) {
                    for i in cells(us, min(a.x, b.x), max(a.x, b.x)) where !crossed[j * nu + i] {
                        if Self.segment(a, b, meets: SIMD2(us[i], vs[j]), SIMD2(us[i + 1], vs[j + 1])) { crossed[j * nu + i] = true }
                    }
                }
            }
        }
        func isCrossed(_ i: Int, _ j: Int) -> Bool { i >= 0 && j >= 0 && i < nu && j < nv && crossed[j * nu + i] }

        // Points on a lattice `n` times finer than the grid, made as they're first used.
        let n = 8
        var mesh = MeshAccumulator()
        var made: [SIMD2<Int>: Int] = [:]
        func parameter(_ k: Int, _ values: [Float]) -> Float {
            let cell = min(k / n, values.count - 2), step = k - cell * n
            return values[cell] + (values[cell + 1] - values[cell]) * Float(step) / Float(n)
        }
        func uv(_ k: SIMD2<Int>) -> SIMD2<Float> { SIMD2(parameter(k.x, us), parameter(k.y, vs)) }
        func vertex(_ k: SIMD2<Int>) -> Int {
            if let index = made[k] { return index }
            let p = uv(k)
            addVertex(u: p.x, v: p.y, us: us, vs: vs, to: &mesh)
            made[k] = mesh.count - 1
            return mesh.count - 1
        }

        for j in 0..<nv {
            for i in 0..<nu {
                let origin = SIMD2(i * n, j * n)
                if crossed[j * nu + i] {
                    for b in 0..<n {
                        for a in 0..<n {
                            let p = origin &+ SIMD2(a, b)
                            let corners = [p, p &+ SIMD2(1, 0), p &+ SIMD2(1, 1), p &+ SIMD2(0, 1)]
                            for triangle in [[0, 1, 2], [0, 2, 3]] {
                                let keys = triangle.map { corners[$0] }
                                let centre = (uv(keys[0]) + uv(keys[1]) + uv(keys[2])) / 3
                                if kept(centre) { mesh.triangle(vertex(keys[0]), vertex(keys[1]), vertex(keys[2])) }
                            }
                        }
                    }
                    continue
                }
                let centre = origin &+ SIMD2(n / 2, n / 2)
                guard kept(uv(centre)) else { continue }
                let corners = [origin, origin &+ SIMD2(n, 0), origin &+ SIMD2(n, n), origin &+ SIMD2(0, n)]
                // Below, right, above and left: the edges in the order the corners go round.
                let neighbours = [isCrossed(i, j - 1), isCrossed(i + 1, j), isCrossed(i, j + 1), isCrossed(i - 1, j)]
                guard neighbours.contains(true) else {
                    let v = corners.map(vertex)
                    mesh.triangle(v[0], v[1], v[2])
                    mesh.triangle(v[0], v[2], v[3])
                    continue
                }
                // Round the cell's edges, through the finer points of the edges it shares with cut cells.
                let steps = [SIMD2(1, 0), SIMD2(0, 1), SIMD2(-1, 0), SIMD2(0, -1)]
                var ring: [SIMD2<Int>] = []
                for edge in 0..<4 {
                    if neighbours[edge] {
                        for s in 0..<n { ring.append(corners[edge] &+ steps[edge] &* s) }
                    } else {
                        ring.append(corners[edge])
                    }
                }
                let hub = vertex(centre)
                for k in ring.indices { mesh.triangle(hub, vertex(ring[k]), vertex(ring[(k + 1) % ring.count])) }
            }
        }
        return mesh.build(submeshes: [Submesh(range: 0 ..< mesh.indices.count, materialIndex: 0)])
    }
}

/// B-spline basis functions, by Cox and de Boor's recursion.
enum NURBSBasis {

    /// The basis function i of order k at u. Each span is half-open but the last, so the curve reaches its end.
    static func value(_ u: Float, _ i: Int, _ k: Int, _ knots: [Float]) -> Float {
        if k == 1 {
            let lastSpan = knots.lastIndex { $0 < knots[knots.count - 1] } ?? 0
            if knots[i] <= u, u < knots[i + 1] { return 1 }
            // At the very end, the last non-empty span holds it.
            return u == knots[knots.count - 1] && i == lastSpan ? 1 : 0
        }
        var result: Float = 0
        let left = knots[i + k - 1] - knots[i]
        if left > 1e-12 {
            let fraction = (u - knots[i]) / left
            if fraction > 0 { result += fraction * value(u, i, k - 1, knots) }
        }
        let right = knots[i + k] - knots[i + 1]
        if right > 1e-12 {
            let fraction = (knots[i + k] - u) / right
            if fraction > 0 { result += fraction * value(u, i + 1, k - 1, knots) }
        }
        return result
    }

    /// Parameters across the curve's domain, from knot `order - 1` to knot `count`: each non-empty span cut into
    /// `segmentsPerSpan`.
    static func samples(_ knots: [Float], order: Int, count: Int, segmentsPerSpan: Int) -> [Float] {
        let segments = max(segmentsPerSpan, 1)
        var result: [Float] = []
        for span in (order - 1) ..< count {
            let a = knots[span], b = knots[span + 1]
            guard b > a else { continue }
            for s in 0..<segments { result.append(a + (b - a) * Float(s) / Float(segments)) }
        }
        result.append(knots[count])
        return result
    }
}
