import Testing
@testable import SceneQuickDraw3D

/// A mesh's edges and its components: vertices joined by unbroken paths of edges.
@Suite struct MeshComponentTests {

    private func mesh(_ points: [Q3Point3D], _ faces: [[Int]]) -> Q3MeshData {
        Q3MeshData(vertices: points.map { Q3Vertex3D($0) }, faces: faces.map { Q3MeshData.Face(contours: [$0]) })
    }

    /// Two squares apart, one of them split in two along its diagonal, and a vertex on no edge.
    private func twoPiecesAndAPoint() -> Q3MeshData {
        mesh([Q3Point3D(0, 0, 0), Q3Point3D(1, 0, 0), Q3Point3D(1, 1, 0), Q3Point3D(0, 1, 0),
              Q3Point3D(5, 0, 0), Q3Point3D(6, 0, 0), Q3Point3D(6, 1, 2), Q3Point3D(5, 1, 2),
              Q3Point3D(9, 9, 9)],
             [[0, 1, 2, 3], [4, 5, 6], [4, 6, 7]])
    }

    @Test func edgesAreEachListedOnce() {
        let edges = twoPiecesAndAPoint().edges
        #expect(edges == [SIMD2(0, 1), SIMD2(1, 2), SIMD2(2, 3), SIMD2(3, 0),
                          SIMD2(4, 5), SIMD2(5, 6), SIMD2(6, 4), SIMD2(6, 7), SIMD2(7, 4)])
    }

    @Test func componentsAreConnectedVertices() throws {
        let data = twoPiecesAndAPoint()
        let components = data.components
        try #require(components.count == 3)
        #expect(components[0] == Q3MeshComponent(vertices: [0, 1, 2, 3],
                                                  edges: [SIMD2(0, 1), SIMD2(1, 2), SIMD2(2, 3), SIMD2(3, 0)], faces: [0]))
        #expect(components[1].vertices == [4, 5, 6, 7] && components[1].faces == [1, 2])
        #expect(components[1].numVertices == 4 && components[1].numEdges == 5)
        // A vertex on no edge is a component of its own, with no edges or faces.
        #expect(components[2] == Q3MeshComponent(vertices: [8], edges: [], faces: []))

        #expect(data.componentIndex(ofVertex: 6) == 1 && data.componentIndex(ofVertex: 8) == 2)
        #expect(data.componentIndex(ofFace: 2) == 1 && data.componentIndex(ofEdge: SIMD2(3, 0)) == 0)
        #expect(data.componentIndex(ofVertex: 9) == nil && data.componentIndex(ofFace: 3) == nil)

        let box = data.boundingBox(of: components[1])
        #expect(box.min == Q3Point3D(5, 0, 0) && box.max == Q3Point3D(6, 1, 2))
    }

    /// A band of four quads around the z axis, its ends joined straight or with a half twist.
    private func band(twisted: Bool) -> Q3MeshData {
        let around = [SIMD2<Float>(1, 0), SIMD2(0, 1), SIMD2(-1, 0), SIMD2(0, -1)]
        let points = around.map { Q3Point3D($0.x, $0.y, 1) } + around.map { Q3Point3D($0.x, $0.y, -1) }
        // Tops 0 to 3, bottoms 4 to 7.
        var faces = (0..<3).map { [$0, $0 + 1, $0 + 5, $0 + 4] }
        faces.append(twisted ? [3, 4, 0, 7] : [3, 0, 4, 7])
        return mesh(points, faces)
    }

    @Test func aMobiusStripIsNotOrientable() {
        let straight = band(twisted: false), strip = band(twisted: true)
        #expect(straight.isOrientable && straight.isOrientable(straight.components[0]))
        #expect(!strip.isOrientable && !strip.isOrientable(strip.components[0]))
        // A face turned the other way round can be turned back.
        var turned = straight
        turned.faces[1].contours[0].reverse()
        #expect(turned.isOrientable)
        #expect(twoPiecesAndAPoint().isOrientable)
    }
}
