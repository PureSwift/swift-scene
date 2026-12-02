import Testing
@testable import SceneQuickDraw3D

/// Editing a mesh a part at a time, as Apple's "Creating and Editing Meshes" describes, and its topology.
@Suite struct MeshEditingTests {

    /// A square of two triangles, 0 1 2 and 0 2 3, and a vertex on no face.
    private func square() throws -> Q3MeshData {
        var data = Q3MeshData(vertices: [], faces: [])
        for point in [Q3Point3D(0, 0, 0), Q3Point3D(1, 0, 0), Q3Point3D(1, 1, 0), Q3Point3D(0, 1, 0), Q3Point3D(5, 5, 5)] {
            _ = data.addVertex(Q3Vertex3D(point))
        }
        #expect(try data.addFace([0, 1, 2]) == 0)
        #expect(try data.addFace([0, 2, 3]) == 1)
        return data
    }

    @Test func facesNeedVerticesTheMeshHas() throws {
        var data = try square()
        #expect(throws: Q3Error.parameterOutOfRange) { try data.addFace([0, 1, 9]) }
        #expect(throws: Q3Error.parameterOutOfRange) { try data.addFace([]) }
        #expect(data.faces.count == 2)
    }

    @Test func deletingAVertexDeletesItsFaces() throws {
        var data = try square()
        let red = Q3AttributeSet([.diffuseColor(Q3ColorRGB(1, 0, 0))])
        data.setCornerAttributeSet(red, vertex: 3, face: 1)
        data.setCornerAttributeSet(red, vertex: 2, face: 0)
        data.setAttributeSet(red, ofEdge: SIMD2(3, 2))
        data.setAttributeSet(red, ofEdge: SIMD2(1, 2))
        #expect(data.cornerCount == 2 && data.attributeSet(ofEdge: SIMD2(2, 3)) === red)

        // Vertex 1 is only in the first face, which goes, and the vertices after it move down one.
        #expect(data.removeVertex(1) == [0])
        #expect(data.vertices.count == 4 && data.faces.map(\.contours) == [[[0, 1, 2]]])
        #expect(data.corners.map(\.vertex) == [2] && data.corners[0].faces == [0])
        #expect(data.cornerAttributeSet(vertex: 2, face: 0) === red)
        // The edge from 1 to 2 went with the face; the one from 3 to 2 is now from 2 to 1.
        #expect(Array(data.edgeAttributeSets.keys) == [SIMD2(1, 2)])

        // Deleting a face leaves its vertices.
        data.removeFace(0)
        #expect(data.vertices.count == 4 && data.faces.isEmpty && data.corners.isEmpty && data.edgeAttributeSets.isEmpty)
    }

    @Test func cornersShareSetsAcrossFaces() throws {
        var data = try square()
        let red = Q3AttributeSet([.diffuseColor(Q3ColorRGB(1, 0, 0))])
        data.setCornerAttributeSet(red, vertex: 0, face: 0)
        data.setCornerAttributeSet(red, vertex: 0, face: 1)
        #expect(data.corners.count == 1 && data.corners[0].faces == [0, 1] && data.cornerCount == 1)
        let blue = Q3AttributeSet([.diffuseColor(Q3ColorRGB(0, 0, 1))])
        data.setCornerAttributeSet(blue, vertex: 0, face: 1)
        #expect(data.corners.count == 2 && data.cornerAttributeSet(vertex: 0, face: 1) === blue)
        #expect(data.cornerAttributeSet(vertex: 0, face: 0) === red)
        data.setCornerAttributeSet(nil, vertex: 0, face: 0)
        #expect(data.corners.count == 1 && data.cornerAttributeSet(vertex: 0, face: 0) == nil)
    }

    @Test func facesBecomeContoursAndBack() throws {
        var data = Q3MeshData(vertices: [], faces: [])
        for point in [Q3Point3D(0, 0, 0), Q3Point3D(4, 0, 0), Q3Point3D(4, 4, 0), Q3Point3D(0, 4, 0),
                      Q3Point3D(1, 1, 0), Q3Point3D(1, 3, 0), Q3Point3D(3, 3, 0), Q3Point3D(3, 1, 0)] {
            _ = data.addVertex(Q3Vertex3D(point))
        }
        let hole = try data.addFace([4, 5, 6, 7], attributeSet: Q3AttributeSet())
        let outline = try data.addFace([0, 1, 2, 3])
        let red = Q3AttributeSet([.diffuseColor(Q3ColorRGB(1, 0, 0))])
        data.setCornerAttributeSet(red, vertex: 4, face: hole)

        // The hole's face goes, with its set and corners; the outline is renumbered to come first.
        #expect(data.moveContours(ofFace: hole, into: outline) == (0, 1))
        #expect(data.faces.count == 1 && data.faces[0].contours == [[0, 1, 2, 3], [4, 5, 6, 7]])
        #expect(data.corners.isEmpty && data.vertexCount(ofFace: 0) == 8)

        // A contour taken out is a face of its own, without a set; corners only it has go with it.
        data.setCornerAttributeSet(red, vertex: 5, face: 0)
        #expect(data.separateContour(1, ofFace: 0) == 1)
        #expect(data.faces.map(\.contours) == [[[0, 1, 2, 3]], [[4, 5, 6, 7]]] && data.faces[1].attributeSet == nil)
        #expect(data.cornerAttributeSet(vertex: 5, face: 1) === red)
        // A face's only contour is the face.
        #expect(data.separateContour(0, ofFace: 0) == 0 && data.faces.count == 2)
    }

    @Test func aFacesPlaneFacesWhereItTurnsCounterclockwise() throws {
        var data = try square()
        data.vertices[0].point.z = 2
        let (normal, constant) = data.planeEquation(ofFace: 0)
        let points = [0, 1, 2].map { data.vertices[$0].point }
        // Not every vertex lies in the plane Newell's method fits, but the plane passes through their middle.
        let middle = (points[0] + points[1] + points[2]) / 3
        #expect(abs(Q3Math.dot(normal, middle) + constant) < 1e-5)
        #expect(abs(Q3Math.length(normal) - 1) < 1e-5 && normal.z > 0)
        // Flat on z = 0, with the face running counterclockwise seen from above.
        let flat = try square().planeEquation(ofFace: 1)
        #expect(abs(flat.normal.z - 1) < 1e-6 && flat.normal.x == 0 && flat.normal.y == 0 && flat.constant == 0)
        // A face of one point spans no plane.
        var point = try square()
        _ = try point.addFace([4])
        #expect(point.planeEquation(ofFace: 2).normal == .zero)
    }

    @Test func topologyFindsWhatMeetsWhat() throws {
        let topology = try square().topology
        #expect(topology.edges == [SIMD2(0, 1), SIMD2(1, 2), SIMD2(2, 0), SIMD2(2, 3), SIMD2(3, 0)])
        #expect(topology.faces(along: SIMD2(0, 2)) == [0, 1] && topology.faces(along: SIMD2(3, 2)) == [1])
        #expect(!topology.isOnBoundary(SIMD2(2, 0)) && topology.isOnBoundary(SIMD2(0, 1)))
        #expect(topology.isOnBoundary(vertex: 0) && !topology.isOnBoundary(vertex: 4))
        #expect(topology.vertexFaces[0] == [0, 1] && topology.vertexFaces[1] == [0] && topology.vertexFaces[4] == [])
        #expect(topology.neighbors(of: 0) == [1, 2, 3] && topology.neighbors(of: 4) == [])
        #expect(topology.components.count == 2 && topology.vertexComponents == [0, 0, 0, 0, 1])
        #expect(try square().edges(ofFace: 1) == [SIMD2(0, 2), SIMD2(2, 3), SIMD2(3, 0)])
    }

    /// A mesh holds a reference to its edges' sets, and its copy copies them.
    @Test func meshesHoldTheirEdgeSets() throws {
        var data = try square()
        let red = Q3AttributeSet([.diffuseColor(Q3ColorRGB(1, 0, 0))])
        data.setAttributeSet(red, ofEdge: SIMD2(0, 1))
        let mesh = Q3Mesh(data)
        #expect(red.referenceCount == 2)
        let copy = try #require(try mesh.duplicate() as? Q3Mesh)
        let copied = try #require(copy.data.attributeSet(ofEdge: SIMD2(1, 0)))
        #expect(copied !== red && copied.diffuseColor == Q3ColorRGB(1, 0, 0) && copied.referenceCount == 1)
        mesh.data.removeFace(0)
        #expect(red.referenceCount == 1)
        mesh.dispose()
        copy.dispose()
    }
}
