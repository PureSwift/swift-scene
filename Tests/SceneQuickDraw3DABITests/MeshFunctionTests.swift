import CQuickDraw3D
import Testing
@testable import SceneQuickDraw3D
import SceneQuickDraw3DABI

/// Meshes through their C functions: built and changed a part at a time, through handles that last.
@Suite struct MeshFunctionTests {

    /// A mesh being built through the C functions, disposed of at the end of a test.
    private final class Mesh {
        let handle: TQ3GeometryObject
        var vertices: [TQ3MeshVertex] = []

        init() throws {
            handle = try #require(Q3Mesh_New())
        }

        deinit { _ = Q3Object_Dispose(handle) }

        @discardableResult
        func vertex(_ x: Float, _ y: Float, _ z: Float = 0) throws -> TQ3MeshVertex {
            var data = TQ3Vertex3D(point: TQ3Point3D(x: x, y: y, z: z), attributeSet: nil)
            let vertex = try #require(Q3Mesh_VertexNew(handle, &data))
            vertices.append(vertex)
            return vertex
        }

        func face(_ indices: [Int], _ set: TQ3AttributeSet? = nil) throws -> TQ3MeshFace {
            let chosen = indices.map { vertices[$0] }
            return try #require(chosen.withUnsafeBufferPointer { Q3Mesh_FaceNew(handle, TQ3Uns32($0.count), $0.baseAddress!, set) })
        }

        func count(_ get: (TQ3GeometryObject, UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status) -> TQ3Uns32? {
            var count: TQ3Uns32 = 0
            return get(handle, &count) == kQ3Success ? count : nil
        }

        func index(_ vertex: TQ3MeshVertex) -> TQ3Uns32? {
            var index: TQ3Uns32 = 0
            return Q3Mesh_GetVertexIndex(handle, vertex, &index) == kQ3Success ? index : nil
        }

        var data: Q3MeshData {
            (Unmanaged<Q3Object>.fromOpaque(UnsafeRawPointer(handle)).takeUnretainedValue() as! Q3Mesh).data
        }
    }

    /// The parts an iteration gives, as `Q3ForEach…` walks them.
    private func walk(_ first: (UnsafeMutablePointer<TQ3MeshIterator>) -> OpaquePointer?,
                      _ next: (UnsafeMutablePointer<TQ3MeshIterator>) -> OpaquePointer?) -> [OpaquePointer] {
        var iterator = TQ3MeshIterator()
        var parts: [OpaquePointer] = []
        var part = first(&iterator)
        while let found = part {
            parts.append(found)
            part = next(&iterator)
        }
        return parts
    }

    /// A square of two triangles, 0 1 2 and 0 2 3, and a vertex apart.
    private func square() throws -> (Mesh, [TQ3MeshFace]) {
        let mesh = try Mesh()
        for (x, y) in [(0, 0), (1, 0), (1, 1), (0, 1), (5, 5)] as [(Float, Float)] { try mesh.vertex(x, y) }
        return (mesh, [try mesh.face([0, 1, 2]), try mesh.face([0, 2, 3])])
    }

    @Test func aMeshCountsItsParts() throws {
        let (mesh, faces) = try square()
        #expect(Q3Geometry_GetType(mesh.handle) == kQ3GeometryTypeMesh)
        #expect(mesh.count(Q3Mesh_GetNumVertices) == 5 && mesh.count(Q3Mesh_GetNumFaces) == 2)
        #expect(mesh.count(Q3Mesh_GetNumEdges) == 5 && mesh.count(Q3Mesh_GetNumComponents) == 2)
        #expect(mesh.count(Q3Mesh_GetNumCorners) == 0)
        var orientable = kQ3False
        #expect(Q3Mesh_GetOrientable(mesh.handle, &orientable) == kQ3Success && orientable == kQ3True)

        var count: TQ3Uns32 = 0
        #expect(Q3Mesh_GetFaceNumVertices(mesh.handle, faces[1], &count) == kQ3Success && count == 3)
        #expect(Q3Mesh_GetFaceNumContours(mesh.handle, faces[1], &count) == kQ3Success && count == 1)
        #expect(Q3Mesh_GetFaceIndex(mesh.handle, faces[1], &count) == kQ3Success && count == 1)
        var point = TQ3Point3D()
        #expect(Q3Mesh_GetVertexCoordinates(mesh.handle, mesh.vertices[2], &point) == kQ3Success && point.x == 1 && point.y == 1)
        var moved = TQ3Point3D(x: 2, y: 2, z: 0)
        #expect(Q3Mesh_SetVertexCoordinates(mesh.handle, mesh.vertices[2], &moved) == kQ3Success)
        #expect(mesh.data.vertices[2].point == Q3Point3D(2, 2, 0))

        var plane = TQ3PlaneEquation()
        #expect(Q3Mesh_GetFacePlaneEquation(mesh.handle, faces[1], &plane) == kQ3Success)
        #expect(abs(plane.normal.z - 1) < 1e-6 && plane.constant == 0)
        #expect(Q3Mesh_DelayUpdates(mesh.handle) == kQ3Success && Q3Mesh_ResumeUpdates(mesh.handle) == kQ3Success)
    }

    /// Handles name the same parts as the mesh changes around them, and a deleted part's handle is refused.
    @Test func handlesOutlastEdits() throws {
        let (mesh, faces) = try square()
        // Vertex 1 is in only the first face: deleting it deletes that face, and the parts after it move down.
        #expect(Q3Mesh_VertexDelete(mesh.handle, mesh.vertices[1]) == kQ3Success)
        #expect(mesh.count(Q3Mesh_GetNumVertices) == 4 && mesh.count(Q3Mesh_GetNumFaces) == 1)
        #expect(mesh.index(mesh.vertices[3]) == 2 && mesh.index(mesh.vertices[0]) == 0)
        var index: TQ3Uns32 = 9
        #expect(Q3Mesh_GetFaceIndex(mesh.handle, faces[1], &index) == kQ3Success && index == 0)

        try Q3ErrorManager.withOwnState {
            #expect(mesh.index(mesh.vertices[1]) == nil && Q3Error_Get(nil) == kQ3ErrorInvalidParameter)
            #expect(Q3Mesh_GetFaceIndex(mesh.handle, faces[0], &index) == kQ3Failure)
            // Deleting again has nothing to do.
            #expect(Q3Mesh_FaceDelete(mesh.handle, faces[0]) == kQ3Success)
            #expect(Q3Mesh_VertexDelete(mesh.handle, mesh.vertices[1]) == kQ3Success)
            // Another mesh's vertex, or a face given for a vertex, is refused.
            let other = try Mesh()
            let theirs = try other.vertex(0, 0)
            #expect(mesh.index(theirs) == nil && Q3Error_Get(nil) == kQ3ErrorInvalidParameter)
            #expect(mesh.index(faces[1]) == nil)
            // So is a face of no vertices.
            var none: [TQ3MeshVertex] = [mesh.vertices[0]]
            #expect(Q3Mesh_FaceNew(mesh.handle, 0, &none, nil) == nil && Q3Error_Get(nil) == kQ3ErrorParameterOutOfRange)
        }

        // A face's vertices are the same handles after the edit.
        let vertices = walk({ Q3Mesh_FirstFaceVertex(faces[1], $0) }, Q3Mesh_NextFaceVertex)
        #expect(vertices == [mesh.vertices[0], mesh.vertices[2], mesh.vertices[3]])
        #expect(Q3Mesh_FaceDelete(mesh.handle, faces[1]) == kQ3Success && mesh.count(Q3Mesh_GetNumFaces) == 0)
        #expect(mesh.count(Q3Mesh_GetNumVertices) == 4)
    }

    @Test func iteratorsWalkTheMesh() throws {
        let (mesh, faces) = try square()
        let vertices = walk({ Q3Mesh_FirstMeshVertex(mesh.handle, $0) }, Q3Mesh_NextMeshVertex)
        #expect(vertices == mesh.vertices)
        #expect(walk({ Q3Mesh_FirstMeshFace(mesh.handle, $0) }, Q3Mesh_NextMeshFace) == faces)
        let edges = walk({ Q3Mesh_FirstMeshEdge(mesh.handle, $0) }, Q3Mesh_NextMeshEdge)
        #expect(edges.count == 5)

        // The diagonal, the third edge, runs between both faces; the rest are on the boundary.
        var a: TQ3MeshVertex = mesh.vertices[4], b: TQ3MeshVertex = mesh.vertices[4]
        #expect(Q3Mesh_GetEdgeVertices(mesh.handle, edges[2], &a, &b) == kQ3Success && a == mesh.vertices[2] && b == mesh.vertices[0])
        var face1: TQ3MeshFace = faces[0], face2: TQ3MeshFace = faces[0]
        #expect(Q3Mesh_GetEdgeFaces(mesh.handle, edges[2], &face1, &face2) == kQ3Success && face1 == faces[0] && face2 == faces[1])
        #expect(Q3Mesh_GetEdgeFaces(mesh.handle, edges[0], &face1, &face2) == kQ3Success)
        #expect(face1 == faces[0] && withUnsafeBytes(of: &face2) { $0.load(as: UInt.self) } == 0)
        var boundary = kQ3False
        #expect(Q3Mesh_GetEdgeOnBoundary(mesh.handle, edges[2], &boundary) == kQ3Success && boundary == kQ3False)
        #expect(Q3Mesh_GetVertexOnBoundary(mesh.handle, mesh.vertices[0], &boundary) == kQ3Success && boundary == kQ3True)

        // The same edge is the same handle, however it's reached.
        let around = walk({ Q3Mesh_FirstVertexEdge(mesh.vertices[0], $0) }, Q3Mesh_NextVertexEdge)
        #expect(around.count == 3 && around.contains(edges[2]))
        #expect(walk({ Q3Mesh_FirstFaceEdge(faces[1], $0) }, Q3Mesh_NextFaceEdge).first == edges[2])
        #expect(walk({ Q3Mesh_FirstVertexVertex(mesh.vertices[0], $0) }, Q3Mesh_NextVertexVertex)
                == [mesh.vertices[1], mesh.vertices[2], mesh.vertices[3]])
        #expect(walk({ Q3Mesh_FirstVertexFace(mesh.vertices[2], $0) }, Q3Mesh_NextVertexFace) == faces)
        #expect(walk({ Q3Mesh_FirstFaceFace(faces[0], $0) }, Q3Mesh_NextFaceFace) == [faces[1]])
        #expect(walk({ Q3Mesh_FirstVertexFace(mesh.vertices[4], $0) }, Q3Mesh_NextVertexFace).isEmpty)

        // Components: the square, and the vertex apart.
        let components = walk({ Q3Mesh_FirstMeshComponent(mesh.handle, $0) }, Q3Mesh_NextMeshComponent)
        #expect(components.count == 2)
        #expect(walk({ Q3Mesh_FirstComponentVertex(components[1], $0) }, Q3Mesh_NextComponentVertex) == [mesh.vertices[4]])
        #expect(walk({ Q3Mesh_FirstComponentEdge(components[0], $0) }, Q3Mesh_NextComponentEdge) == edges)
        var component: TQ3MeshComponent = components[1]
        #expect(Q3Mesh_GetFaceComponent(mesh.handle, faces[1], &component) == kQ3Success && component == components[0])
        #expect(Q3Mesh_GetEdgeComponent(mesh.handle, edges[4], &component) == kQ3Success && component == components[0])
        #expect(Q3Mesh_GetVertexComponent(mesh.handle, mesh.vertices[4], &component) == kQ3Success && component == components[1])
        var count: TQ3Uns32 = 0
        #expect(Q3Mesh_GetComponentNumVertices(mesh.handle, components[0], &count) == kQ3Success && count == 4)
        #expect(Q3Mesh_GetComponentNumEdges(mesh.handle, components[0], &count) == kQ3Success && count == 5)
        var box = TQ3BoundingBox()
        #expect(Q3Mesh_GetComponentBoundingBox(mesh.handle, components[0], &box) == kQ3Success && box.max.x == 1 && box.isEmpty == kQ3False)
        var orientable = kQ3False
        #expect(Q3Mesh_GetComponentOrientable(mesh.handle, components[0], &orientable) == kQ3Success && orientable == kQ3True)
    }

    @Test func facesBecomeHolesAndBack() throws {
        let mesh = try Mesh()
        for (x, y) in [(0, 0), (4, 0), (4, 4), (0, 4), (1, 1), (1, 3), (3, 3), (3, 1)] as [(Float, Float)] { try mesh.vertex(x, y) }
        let set = try #require(Q3AttributeSet_New())
        defer { _ = Q3Object_Dispose(set) }
        let outline = try mesh.face([0, 1, 2, 3]), hole = try mesh.face([4, 5, 6, 7], set)

        let contour = try #require(Q3Mesh_FaceToContour(mesh.handle, outline, hole))
        #expect(mesh.count(Q3Mesh_GetNumFaces) == 1 && Q3Shared_IsReferenced(set) == kQ3False)
        var face: TQ3MeshFace = hole
        #expect(Q3Mesh_GetContourFace(mesh.handle, contour, &face) == kQ3Success && face == outline)
        var count: TQ3Uns32 = 0
        #expect(Q3Mesh_GetContourNumVertices(mesh.handle, contour, &count) == kQ3Success && count == 4)
        #expect(Q3Mesh_GetFaceNumVertices(mesh.handle, outline, &count) == kQ3Success && count == 8)
        let contours = walk({ Q3Mesh_FirstFaceContour(outline, $0) }, Q3Mesh_NextFaceContour)
        #expect(contours.count == 2 && contours[1] == contour)
        #expect(walk({ Q3Mesh_FirstContourVertex(contour, $0) }, Q3Mesh_NextContourVertex) == Array(mesh.vertices[4...]))
        #expect(walk({ Q3Mesh_FirstContourEdge(contour, $0) }, Q3Mesh_NextContourEdge).count == 4)
        #expect(walk({ Q3Mesh_FirstContourFace(contour, $0) }, Q3Mesh_NextContourFace).isEmpty)
        #expect(walk({ Q3Mesh_FirstFaceVertex(outline, $0) }, Q3Mesh_NextFaceVertex) == mesh.vertices)

        let separated = try #require(Q3Mesh_ContourToFace(mesh.handle, contour))
        #expect(separated != outline && mesh.count(Q3Mesh_GetNumFaces) == 2)
        #expect(Q3Mesh_GetFaceNumContours(mesh.handle, outline, &count) == kQ3Success && count == 1)
        #expect(walk({ Q3Mesh_FirstFaceVertex(separated, $0) }, Q3Mesh_NextFaceVertex) == Array(mesh.vertices[4...]))
        try Q3ErrorManager.withOwnState {
            #expect(Q3Mesh_GetContourNumVertices(mesh.handle, contour, &count) == kQ3Failure)
        }
        // A face's only contour is the face itself.
        let only = try #require(walk({ Q3Mesh_FirstFaceContour(outline, $0) }, Q3Mesh_NextFaceContour).first)
        #expect(Q3Mesh_ContourToFace(mesh.handle, only) == outline && mesh.count(Q3Mesh_GetNumFaces) == 2)
    }

    @Test func attributeSetsOfEveryPart() throws {
        let (mesh, faces) = try square()
        let set = try #require(Q3AttributeSet_New())
        defer { _ = Q3Object_Dispose(set) }
        let diagonal = walk({ Q3Mesh_FirstMeshEdge(mesh.handle, $0) }, Q3Mesh_NextMeshEdge)[2]

        #expect(Q3Mesh_SetVertexAttributeSet(mesh.handle, mesh.vertices[0], set) == kQ3Success)
        #expect(Q3Mesh_SetFaceAttributeSet(mesh.handle, faces[0], set) == kQ3Success)
        #expect(Q3Mesh_SetEdgeAttributeSet(mesh.handle, diagonal, set) == kQ3Success)
        #expect(Q3Mesh_SetCornerAttributeSet(mesh.handle, mesh.vertices[0], faces[1], set) == kQ3Success)
        #expect(mesh.count(Q3Mesh_GetNumCorners) == 1)
        let held = Unmanaged<Q3Object>.fromOpaque(UnsafeRawPointer(set)).takeUnretainedValue() as! Q3AttributeSet
        #expect(held.referenceCount == 5)

        for get in [{ Q3Mesh_GetVertexAttributeSet(mesh.handle, mesh.vertices[0], $0) },
                    { Q3Mesh_GetFaceAttributeSet(mesh.handle, faces[0], $0) },
                    { Q3Mesh_GetEdgeAttributeSet(mesh.handle, diagonal, $0) },
                    { Q3Mesh_GetCornerAttributeSet(mesh.handle, mesh.vertices[0], faces[1], $0) }]
            as [(UnsafeMutablePointer<TQ3AttributeSet?>) -> TQ3Status] {
            var got: TQ3AttributeSet?
            #expect(get(&got) == kQ3Success && got == set)
            if let got { _ = Q3Object_Dispose(got) }
        }
        var none: TQ3AttributeSet? = set
        #expect(Q3Mesh_GetFaceAttributeSet(mesh.handle, faces[1], &none) == kQ3Success && none == nil)

        // Vertex 1 isn't in the second face.
        try Q3ErrorManager.withOwnState {
            #expect(Q3Mesh_GetCornerAttributeSet(mesh.handle, mesh.vertices[1], faces[1], &none) == kQ3Failure)
            #expect(Q3Notice_Get(nil) == kQ3NoticeMeshInvalidVertexFacePair)
        }

        // Deleting the face the corner is in lets the corner's set go; the diagonal stays, along the other face.
        #expect(Q3Mesh_FaceDelete(mesh.handle, faces[1]) == kQ3Success)
        #expect(held.referenceCount == 4 && mesh.count(Q3Mesh_GetNumCorners) == 0)
        // Deleting that face too lets go of its set and the diagonal's.
        #expect(Q3Mesh_FaceDelete(mesh.handle, faces[0]) == kQ3Success && held.referenceCount == 2)
        #expect(Q3Mesh_SetVertexAttributeSet(mesh.handle, mesh.vertices[0], nil) == kQ3Success && held.referenceCount == 1)
    }

    /// Picking a mesh's part gives the handle a program walking the mesh has.
    @Test func pickedPartsAreTheMeshsParts() throws {
        let (mesh, faces) = try square()
        let object = Unmanaged<Q3Object>.fromOpaque(UnsafeRawPointer(mesh.handle)).takeUnretainedValue() as! Q3Mesh
        let facePart = handleOf(Q3MeshFacePart(mesh: object, face: 1))
        let vertexPart = handleOf(Q3MeshVertexPart(mesh: object, vertex: 4))
        let edgePart = handleOf(Q3MeshEdgePart(mesh: object, vertices: SIMD2(0, 2)))
        defer { for part in [facePart, vertexPart, edgePart] { _ = Q3Object_Dispose(part) } }

        var face: TQ3MeshFace = faces[0]
        #expect(Q3MeshFacePart_GetFace(facePart, &face) == kQ3Success && face == faces[1])
        var vertex: TQ3MeshVertex = mesh.vertices[0]
        #expect(Q3MeshVertexPart_GetVertex(vertexPart, &vertex) == kQ3Success && vertex == mesh.vertices[4])
        var edge: TQ3MeshEdge = vertex
        #expect(Q3MeshEdgePart_GetEdge(edgePart, &edge) == kQ3Success)
        #expect(edge == walk({ Q3Mesh_FirstMeshEdge(mesh.handle, $0) }, Q3Mesh_NextMeshEdge)[2])
        var component: TQ3MeshComponent = vertex
        #expect(Q3MeshPart_GetComponent(vertexPart, &component) == kQ3Success)
        #expect(component == walk({ Q3Mesh_FirstMeshComponent(mesh.handle, $0) }, Q3Mesh_NextMeshComponent)[1])
    }

    private func handleOf(_ object: Q3Object) -> OpaquePointer {
        OpaquePointer(Unmanaged.passRetained(object).toOpaque())
    }
}
