import Testing
import SceneCore
@testable import SceneGraph

@Suite struct NURBSTests {

    @Test func clampedCurveReachesItsEnds() {
        // A quadratic with clamped knots passes through its first and last control points.
        let curve = NURBSCurve(order: 3, controlPoints: [SIMD4(0, 0, 0, 1), SIMD4(1, 2, 0, 1), SIMD4(2, 0, 0, 1)], knots: [0, 0, 0, 1, 1, 1])
        #expect(curve.point(at: 0) == SIMD3(0, 0, 0))
        #expect(curve.point(at: 1) == SIMD3(2, 0, 0))
        // Halfway: the quadratic Bézier's midpoint.
        #expect(curve.point(at: 0.5) == SIMD3(1, 1, 0))
        let mesh = curve.makeMesh(segmentsPerSpan: 4)
        #expect(mesh.vertexCount == 5)
        #expect(mesh.submeshes.first?.primitive == .lineStrip)
    }

    @Test func weightsPullTowardTheirPoint() {
        // A rational quarter circle: the middle point weighted by √2/2, its coordinates multiplied by it.
        let w = Float(2).squareRoot() / 2
        let curve = NURBSCurve(order: 3, controlPoints: [SIMD4(1, 0, 0, 1), SIMD4(w, w, 0, w), SIMD4(0, 1, 0, 1)], knots: [0, 0, 0, 1, 1, 1])
        for u: Float in [0.1, 0.3, 0.5, 0.8] {
            #expect(abs(curve.point(at: u).length - 1) < 1e-5)
        }
    }

    @Test func bilinearPatchIsFlat() {
        let patch = NURBSPatch(
            uOrder: 2, vOrder: 2, rows: 2, columns: 2,
            controlPoints: [SIMD4(0, 0, 0, 1), SIMD4(1, 0, 0, 1), SIMD4(0, 1, 0, 1), SIMD4(1, 1, 0, 1)],
            uKnots: [0, 0, 1, 1], vKnots: [0, 0, 1, 1]
        )
        #expect(patch.point(u: 0.25, v: 0.75) == SIMD3(0.25, 0.75, 0))
        let mesh = patch.makeMesh(segmentsPerSpan: 4)
        #expect(mesh.vertexCount == 25)
        #expect(mesh.triangles(in: mesh.submeshes[0]).count == 32)
        // du × dv is +z.
        #expect(Array(mesh.stream(.normal)![0]) == [0, 0, 1])
    }

    /// The unit square, flat in z, trimmed by the loops.
    private func unitPatch(trimmedBy loops: [[NURBSCurve]]) -> NURBSPatch {
        NURBSPatch(
            uOrder: 2, vOrder: 2, rows: 2, columns: 2,
            controlPoints: [SIMD4(0, 0, 0, 1), SIMD4(1, 0, 0, 1), SIMD4(0, 1, 0, 1), SIMD4(1, 1, 0, 1)],
            uKnots: [0, 0, 1, 1], vKnots: [0, 0, 1, 1], trimLoops: loops
        )
    }

    /// A loop of straight curves through the corners in turn.
    private func polygonLoop(_ corners: [SIMD2<Float>]) -> [NURBSCurve] {
        corners.indices.map { i in
            let a = corners[i], b = corners[(i + 1) % corners.count]
            return NURBSCurve(order: 2, controlPoints: [SIMD4(a.x, a.y, 0, 1), SIMD4(b.x, b.y, 0, 1)], knots: [0, 0, 1, 1])
        }
    }

    private func area(_ mesh: MeshBuffer) -> Float {
        let p = mesh.positions
        return mesh.triangles(in: mesh.submeshes[0]).reduce(0) { sum, t in
            sum + (p[t.y] - p[t.x]).cross(p[t.z] - p[t.x]).length / 2
        }
    }

    /// The edges only one triangle has: the mesh's outline.
    private func outline(_ mesh: MeshBuffer) -> [(SIMD3<Float>, SIMD3<Float>)] {
        var uses: [SIMD2<Int>: Int] = [:]
        for t in mesh.triangles(in: mesh.submeshes[0]) {
            for (a, b) in [(t.x, t.y), (t.y, t.z), (t.z, t.x)] { uses[SIMD2(min(a, b), max(a, b)), default: 0] += 1 }
        }
        let p = mesh.positions
        return uses.filter { $0.value == 1 }.map { (p[$0.key.x], p[$0.key.y]) }
    }

    @Test func counterClockwiseLoopKeepsItsInside() {
        let square: [SIMD2<Float>] = [SIMD2(0.25, 0.25), SIMD2(0.75, 0.25), SIMD2(0.75, 0.75), SIMD2(0.25, 0.75)]
        let mesh = unitPatch(trimmedBy: [polygonLoop(square)]).makeMesh(segmentsPerSpan: 4)
        #expect(abs(area(mesh) - 0.25) < 1e-4)
        for p in mesh.positions { #expect(p.x > 0.24 && p.x < 0.76 && p.y > 0.24 && p.y < 0.76) }
    }

    @Test func clockwiseLoopCutsAHole() {
        let square: [SIMD2<Float>] = [SIMD2(0.3, 0.3), SIMD2(0.3, 0.7), SIMD2(0.7, 0.7), SIMD2(0.7, 0.3)]
        let mesh = unitPatch(trimmedBy: [polygonLoop(square)]).makeMesh(segmentsPerSpan: 4)
        #expect(abs(area(mesh) - 0.84) < 0.02)
        // No cracks: the outline is the domain's edge and the hole's.
        for (a, b) in outline(mesh) {
            let m = (a + b) / 2
            let onDomain = min(m.x, m.y, 1 - m.x, 1 - m.y) < 1e-5
            let byHole = max(abs(m.x - 0.5), abs(m.y - 0.5)) > 0.2 - 1.0 / 16 && max(abs(m.x - 0.5), abs(m.y - 0.5)) < 0.2 + 1.0 / 16
            #expect(onDomain || byHole, "\(m)")
        }
        // The middle is gone.
        #expect(!mesh.positions.contains { abs($0.x - 0.5) < 0.15 && abs($0.y - 0.5) < 0.15 })
    }

    @Test func rationalLoopCutsACircle() {
        // A circle of radius 0.4 about the middle, as four rational quarter circles, counter-clockwise.
        let w = Float(2).squareRoot() / 2, c = SIMD2<Float>(0.5, 0.5), r: Float = 0.4
        let quarters = (0..<4).map { q -> NURBSCurve in
            let directions: [SIMD2<Float>] = [SIMD2(1, 0), SIMD2(0, 1), SIMD2(-1, 0), SIMD2(0, -1)]
            let a = c + directions[q] * r, b = c + directions[(q + 1) % 4] * r, corner = c + (directions[q] + directions[(q + 1) % 4]) * r
            return NURBSCurve(order: 3, controlPoints: [SIMD4(a.x, a.y, 0, 1), SIMD4(corner.x * w, corner.y * w, 0, w), SIMD4(b.x, b.y, 0, 1)],
                              knots: [0, 0, 0, 1, 1, 1])
        }
        let mesh = unitPatch(trimmedBy: [quarters]).makeMesh(segmentsPerSpan: 4)
        #expect(abs(area(mesh) - .pi * r * r) < 0.02)
        for p in mesh.positions { #expect(((p.x - c.x) * (p.x - c.x) + (p.y - c.y) * (p.y - c.y)).squareRoot() < r + 1.0 / 16) }
    }

    @Test func untrimmedLoopsLeaveThePatch() {
        // A loop with no area.
        let degenerate = [NURBSCurve(order: 2, controlPoints: [SIMD4(0, 0, 0, 1), SIMD4(1, 1, 0, 1)], knots: [0, 0, 1, 1])]
        let mesh = unitPatch(trimmedBy: [degenerate]).makeMesh(segmentsPerSpan: 4)
        #expect(mesh.vertexCount == 25)
    }

    @Test func invalidIsEmpty() {
        #expect(NURBSCurve(order: 3, controlPoints: [SIMD4(0, 0, 0, 1)], knots: [0, 1]).makeMesh().vertexCount == 0)
    }
}
