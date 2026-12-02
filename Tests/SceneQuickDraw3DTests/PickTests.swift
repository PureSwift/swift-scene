import Testing
import SceneCore
@testable import SceneQuickDraw3D

/// Picking loops through a view of the defaults, 64 pixels square: the camera 5 units up +z, looking at the origin.
@Suite struct PickTests {

    private func makeView() -> Q3View {
        let context = Q3BackendDrawContext(backend: HeadlessRenderBackend(), width: 64, height: 64)
        let view = Q3View(defaultsFor: context)
        context.dispose()
        return view
    }

    private func pick(_ pick: Q3Pick, in view: Q3View? = nil, _ submit: (Q3View) throws -> Void) throws {
        let view = view ?? makeView()
        try view.startPicking(pick)
        repeat {
            try submit(view)
        } while try view.endPicking() == .retraverse
    }

    private func expect(_ a: SIMD3<Float>, _ b: SIMD3<Float>, tolerance: Float = 1e-4, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect((0..<3).allSatisfy { abs(a[$0] - b[$0]) <= tolerance }, "\(a) is not \(b)", sourceLocation: sourceLocation)
    }

    /// A cube two units across about the origin.
    private func box() -> Q3Box {
        Q3Box(Q3BoxData(origin: Q3Point3D(-1, -1, -1), orientation: Q3Vector3D(0, 2, 0),
                        majorAxis: Q3Vector3D(0, 0, 2), minorAxis: Q3Vector3D(2, 0, 0)))
    }

    /// The cube, then another 3 units behind it, in a display group.
    private func twoBoxes() throws -> (group: Q3DisplayGroup, front: Q3Box, back: Q3Box) {
        let group = Q3DisplayGroup(), front = box(), back = box()
        let behind = Q3Transform(.translate(Q3Vector3D(0, 0, -3)))
        try group.add(front)
        try group.add(behind)
        try group.add(back)
        for object: Q3SharedObject in [front, behind, back] { object.dispose() }
        return (group, front, back)
    }

    private let everything: Q3PickDetail = [.pickID, .path, .object, .localToWorldMatrix, .xyz, .distance, .normal, .uv,
                                            .triMeshFace, .barycentric]

    @Test func windowPointPicksNearestFirst() throws {
        let (group, front, back) = try twoBoxes()
        let pick = Q3WindowPointPick(point: Q3Point2D(32, 32), data: Q3PickData(sort: .nearToFar, mask: everything))
        try self.pick(pick) { try $0.submit(group) }
        try #require(pick.numHits == 2)
        let near = pick.hits[0], far = pick.hits[1]
        #expect(near.object === front && far.object === back)
        // The ray from the camera down −z meets the front faces.
        expect(near.xyz, Q3Point3D(0, 0, 1))
        #expect(abs(near.distance - 4) < 1e-4 && abs(far.distance - 7) < 1e-4)
        expect(near.normal, Q3Vector3D(0, 0, 1))
        // The far box is under the translation: its matrix and the world point say so.
        expect(far.xyz, Q3Point3D(0, 0, -2))
        expect(far.localToWorld.transform(.zero), Q3Point3D(0, 0, -3))
        // The path leads through the group to each box's position.
        #expect(near.path.rootGroup === group && near.path.positions == [0])
        #expect(far.path.positions == [2])
        #expect(near.validMask == [.pickID, .path, .object, .localToWorldMatrix, .xyz, .distance, .normal, .uv, .barycentric])

        let reversed = Q3WindowPointPick(point: Q3Point2D(32, 32), data: Q3PickData(sort: .farToNear, mask: .object))
        try self.pick(reversed) { try $0.submit(group) }
        #expect(reversed.hits.map { $0.object === back } == [true, false])

        let one = Q3WindowPointPick(point: Q3Point2D(32, 32), data: Q3PickData(sort: .nearToFar, mask: .object, numHitsToReturn: 1))
        try self.pick(one) { try $0.submit(group) }
        #expect(one.numHits == 1 && one.hits[0].object === front)
        group.dispose()
    }

    @Test func windowPointMissesAndMasks() throws {
        let cube = box()
        let pick = Q3WindowPointPick(point: Q3Point2D(2, 2), data: Q3PickData(mask: everything))
        try self.pick(pick) { try $0.submit(cube) }
        #expect(pick.numHits == 0)

        // Only what's asked for is valid; immediate mode has no path.
        let masked = Q3WindowPointPick(point: Q3Point2D(32, 32), data: Q3PickData(mask: [.distance, .path]))
        try self.pick(masked) { try $0.submit(cube) }
        #expect(masked.hits.first?.validMask == [.distance])
        #expect(masked.hits.first?.object == nil)
    }

    @Test func pickIDsComeFromTheStyle() throws {
        let cube = box()
        let pick = Q3WindowPointPick(point: Q3Point2D(32, 32), data: Q3PickData(mask: .pickID))
        try self.pick(pick) { view in
            try view.submit(Q3Style(.pickID(7)))
            try view.submit(cube)
        }
        #expect(pick.hits.first?.pickID == 7)
    }

    @Test func linesAndPointsWithinTolerance() throws {
        let line = Q3Line(Q3LineData(Q3Vertex3D(Q3Point3D(-1, 0, 0)), Q3Vertex3D(Q3Point3D(1, 0, 0))))
        let point = Q3Point(Q3PointData(point: Q3Point3D(0, 0, 0)))
        func picks(_ geometry: Q3Geometry, at window: Q3Point2D) throws -> Q3Hit? {
            let pick = Q3WindowPointPick(point: window, vertexTolerance: 3, edgeTolerance: 3, data: Q3PickData(mask: [.xyz, .distance, .normal]))
            try self.pick(pick) { try $0.submit(geometry) }
            return pick.hits.first
        }
        // Two pixels off the line: on it, and the point on the line is reported.
        let onLine = try #require(try picks(line, at: Q3Point2D(40, 34)))
        #expect(abs(onLine.xyz.y) < 1e-5 && onLine.xyz.x > 0)
        // Lines and points have no normal.
        #expect(onLine.validMask == [.xyz, .distance])
        #expect(try picks(line, at: Q3Point2D(40, 40)) == nil)
        let onPoint = try #require(try picks(point, at: Q3Point2D(33, 30)))
        expect(onPoint.xyz, .zero)
        #expect(abs(onPoint.distance - 5) < 1e-4)
        #expect(try picks(point, at: Q3Point2D(36, 32)) == nil)
    }

    @Test func windowRectanglesHitWithoutDistance() throws {
        let cube = box()
        func picks(_ rect: Q3Area) throws -> [Q3Hit] {
            let pick = Q3WindowRectPick(rect: rect, data: Q3PickData(sort: .nearToFar, mask: [.object, .xyz, .distance]))
            try self.pick(pick) { try $0.submit(cube) }
            return pick.hits
        }
        let inside = try picks(Q3Area(min: Q3Point2D(30, 30), max: Q3Point2D(34, 34)))
        #expect(inside.count == 1 && inside[0].validMask == .object)
        // Around the whole of it, and across one edge of it.
        #expect(try picks(Q3Area(min: .zero, max: Q3Point2D(64, 64))).count == 1)
        #expect(try picks(Q3Area(min: Q3Point2D(0, 30), max: Q3Point2D(30, 34))).count == 1)
        #expect(try picks(Q3Area(min: Q3Point2D(0, 0), max: Q3Point2D(4, 4))).isEmpty)
    }

    @Test func worldRaysNeedNoCamera() throws {
        let (group, front, _) = try twoBoxes()
        let view = Q3View()
        let ray = Q3WorldRayPick(ray: Q3Ray3D(origin: Q3Point3D(0.5, 0.5, 10), direction: Q3Vector3D(0, 0, -2)),
                                 data: Q3PickData(sort: .nearToFar, mask: [.object, .xyz, .distance, .normal]))
        try pick(ray, in: view) { try $0.submit(group) }
        try #require(ray.numHits == 2)
        #expect(ray.hits[0].object === front)
        expect(ray.hits[0].xyz, Q3Point3D(0.5, 0.5, 1))
        #expect(abs(ray.hits[0].distance - 9) < 1e-4)
        // From behind the boxes, looking away: nothing.
        let away = Q3WorldRayPick(ray: Q3Ray3D(origin: Q3Point3D(0, 0, 10), direction: Q3Vector3D(0, 0, 1)))
        try pick(away, in: view) { try $0.submit(group) }
        #expect(away.numHits == 0)
        // A window pick needs a camera.
        #expect(throws: Q3Error.cameraNotSet) { try view.startPicking(Q3WindowPointPick(point: .zero)) }
        #expect(throws: Q3Error.pickingNotStarted) { try view.endPicking() }
        group.dispose()
    }

    /// MarkerPick's marker, from Apple's sample code: a 30-pixel square frame, 8 pixels thick at the top and bottom,
    /// 6 at the left and 6 at the right, its top-left corner 2 pixels left of and 15 above its place.
    private func markerPickFrame() -> Q3Marker {
        var image: [UInt8] = []
        for _ in 0..<8 { image += [0xFF, 0xFF, 0xFF, 0xFF] }
        for _ in 0..<14 { image += [0xFC, 0x00, 0x00, 0xFF] }
        for _ in 0..<8 { image += [0xFF, 0xFF, 0xFF, 0xFF] }
        return Q3Marker(Q3MarkerData(location: .zero, xOffset: -2, yOffset: -15,
                                     bitmap: Q3Bitmap(image: image, width: 30, height: 30, rowBytes: 4)))
    }

    @Test func markersArePickedOnTheirSetPixels() throws {
        let marker = markerPickFrame()
        func pointHits(_ x: Float, _ y: Float) throws -> Bool {
            let pick = Q3WindowPointPick(point: Q3Point2D(x, y), data: Q3PickData(mask: [.xyz, .distance]))
            try self.pick(pick) { try $0.submit(marker) }
            return pick.numHits == 1
        }
        // The origin falls at (32, 32), so the frame runs from (30, 17) to (60, 47).
        #expect(try pointHits(35.5, 17.5))   // The top bar.
        #expect(try pointHits(31.5, 32.5))   // The left bar.
        #expect(try pointHits(57.5, 32.5))   // The right bar: bits 24 to 29.
        #expect(try !pointHits(45.5, 32.5))  // The hollow middle.
        #expect(try !pointHits(29.5, 32.5))  // Left of it.
        func rectHits(_ min: Q3Point2D, _ max: Q3Point2D) throws -> Bool {
            let pick = Q3WindowRectPick(rect: Q3Area(min: min, max: max))
            try self.pick(pick) { try $0.submit(marker) }
            return pick.numHits == 1
        }
        #expect(try !rectHits(Q3Point2D(40, 28), Q3Point2D(50, 36)))
        #expect(try rectHits(Q3Point2D(30, 28), Q3Point2D(50, 36)))
    }

    @Test func groupsLeftOutOfPickingAreNotPicked() throws {
        let (group, _, _) = try twoBoxes()
        group.state.remove(.isPicked)
        let pick = Q3WindowPointPick(point: Q3Point2D(32, 32), data: Q3PickData(mask: .object))
        try self.pick(pick) { try $0.submit(group) }
        #expect(pick.numHits == 0)
        group.dispose()
    }

    @Test func hitsHoldTheirObjectsUntilEmptied() throws {
        let cube = box()
        let pick = Q3WindowPointPick(point: Q3Point2D(32, 32), data: Q3PickData(mask: .object))
        try self.pick(pick) { try $0.submit(cube) }
        #expect(cube.referenceCount == 2)
        // Picking again adds to the list.
        try self.pick(pick) { try $0.submit(cube) }
        #expect(pick.numHits == 2 && cube.referenceCount == 3)
        pick.emptyHitList()
        #expect(pick.numHits == 0 && cube.referenceCount == 1)
    }

    @Test func triMeshHitsNameTheirTriangle() throws {
        // Two triangles side by side, facing the camera.
        let mesh = Q3TriMesh(Q3TriMeshData(triangles: [SIMD3(0, 1, 2), SIMD3(1, 3, 2)],
                                           points: [Q3Point3D(-1, -1, 0), Q3Point3D(1, -1, 0), Q3Point3D(-1, 1, 0), Q3Point3D(1, 1, 0)]))
        func face(at window: Q3Point2D) throws -> Int? {
            let pick = Q3WindowPointPick(point: window, data: Q3PickData(mask: [.triMeshFace, .barycentric]))
            try self.pick(pick) { try $0.submit(mesh) }
            return pick.hits.first.flatMap { $0.validMask.contains(.triMeshFace) ? $0.triMeshFace : nil }
        }
        #expect(try face(at: Q3Point2D(28, 36)) == 0)
        #expect(try face(at: Q3Point2D(36, 28)) == 1)
    }

    // MARK: Mesh parts

    /// Two unit squares side by side in z = 0, sharing the edge from vertex 1 to 4:
    ///
    ///     3 — 4 — 5
    ///     |   |   |
    ///     0 — 1 — 2
    private func twoSquares() -> Q3Mesh {
        let points = [Q3Point3D(-1, -1, 0), Q3Point3D(0, -1, 0), Q3Point3D(1, -1, 0),
                      Q3Point3D(-1, 1, 0), Q3Point3D(0, 1, 0), Q3Point3D(1, 1, 0)]
        return Q3Mesh(Q3MeshData(vertices: points.map { Q3Vertex3D($0) },
                                 faces: [Q3MeshData.Face(contours: [[0, 1, 4, 3]]), Q3MeshData.Face(contours: [[1, 2, 5, 4]])]))
    }

    /// Where a world point falls in the window of the default view.
    private func window(_ p: Q3Point3D, _ offset: Q3Point2D = .zero) throws -> Q3Point2D {
        let view = makeView()
        let worldToWindow = try #require(view.camera).worldToFrustum * (try view.frustumToWindowMatrixState())
        return try #require(Q3PickTester.window(p, worldToWindow)).xy + offset
    }

    private func partHit(_ mesh: Q3Geometry, parts: Q3PickParts, at window: Q3Point2D,
                         mask: Q3PickDetail = [.shapePart, .pickPart, .xyz]) throws -> Q3Hit? {
        let pick = Q3WindowPointPick(point: window, data: Q3PickData(sort: .nearToFar, mask: mask))
        try self.pick(pick) { view in
            try view.submit(Q3Style(.pickParts(parts.rawValue)))
            try view.submit(mesh)
        }
        #expect(pick.numHits <= 1)
        return pick.hits.first
    }

    @Test func meshFacesArePickedByThePickPartsStyle() throws {
        let mesh = twoSquares()
        let left = try #require(try partHit(mesh, parts: .face, at: try window(Q3Point3D(-0.5, 0, 0))))
        #expect(left.validMask == [.shapePart, .pickPart, .xyz])
        #expect(left.pickPart == .face)
        let part = try #require(left.shapePart as? Q3MeshFacePart)
        #expect(part.face == 0 && part.shape === mesh && part.mesh === mesh)
        #expect(part.leafType == .meshFacePart && part.shapePartType == .meshPart && part.meshPartType == .meshFacePart)
        // The squares share an edge: one component.
        #expect(part.component?.faces == [0, 1] && part.component?.vertices == Array(0..<6))
        let right = try #require(try partHit(mesh, parts: .face, at: try window(Q3Point3D(0.5, 0, 0))))
        #expect((right.shapePart as? Q3MeshFacePart)?.face == 1)

        // Whole objects without the style, and for anything but a mesh.
        let whole = try #require(try partHit(mesh, parts: .object, at: try window(Q3Point3D(-0.5, 0, 0))))
        #expect(whole.validMask == [.pickPart, .xyz] && whole.pickPart == .object && whole.shapePart == nil)
        let cube = box()
        let boxHit = try #require(try partHit(cube, parts: .face, at: Q3Point2D(32, 32)))
        #expect(boxHit.pickPart == .object && boxHit.shapePart == nil)
    }

    @Test func meshVerticesWinOverEdgesAndEdgesOverFaces() throws {
        let mesh = twoSquares()
        let all: Q3PickParts = [.face, .edge, .vertex]
        let vertex = try #require(try partHit(mesh, parts: all, at: try window(Q3Point3D(0, 1, 0), Q3Point2D(1, 1))))
        #expect(vertex.pickPart == .vertex && (vertex.shapePart as? Q3MeshVertexPart)?.vertex == 4)
        expect(vertex.xyz, Q3Point3D(0, 1, 0))

        let shared = try #require(try partHit(mesh, parts: all, at: try window(Q3Point3D(0, 0.2, 0), Q3Point2D(1, 0))))
        let edge = try #require(shared.shapePart as? Q3MeshEdgePart)
        #expect(shared.pickPart == .edge && edge.vertices == SIMD2(1, 4))
        expect(shared.xyz, Q3Point3D(0, 0.2, 0), tolerance: 0.05)

        let inside = try #require(try partHit(mesh, parts: all, at: try window(Q3Point3D(0.5, -0.5, 0))))
        #expect(inside.pickPart == .face && (inside.shapePart as? Q3MeshFacePart)?.face == 1)

        // Just outside the mesh, within the edge tolerance of its left edge, which the left square's contour runs
        // from 3 down to 0.
        let outside = try #require(try partHit(mesh, parts: all, at: try window(Q3Point3D(-1, 0, 0), Q3Point2D(-2, 0))))
        #expect((outside.shapePart as? Q3MeshEdgePart)?.vertices == SIMD2(3, 0))
    }

    @Test func meshPartsLeftOutOfTheStyleAreNotPicked() throws {
        let mesh = twoSquares()
        // Inside a face, away from its edges and vertices.
        #expect(try partHit(mesh, parts: [.edge, .vertex], at: try window(Q3Point3D(-0.5, 0, 0))) == nil)
        // On a vertex, with only edges and faces: the vertex's edges are as near as it, and an edge wins.
        let corner = try #require(try partHit(mesh, parts: [.face, .edge], at: try window(Q3Point3D(0, 1, 0))))
        #expect(corner.pickPart == .edge)
    }

    @Test func meshPartsInARectangle() throws {
        let mesh = twoSquares()
        func parts(_ parts: Q3PickParts, in rect: Q3Area) throws -> [Q3MeshPart] {
            let pick = Q3WindowRectPick(rect: rect, data: Q3PickData(mask: [.shapePart, .pickPart]))
            try self.pick(pick) { view in
                try view.submit(Q3Style(.pickParts(parts.rawValue)))
                try view.submit(mesh)
            }
            return pick.hits.compactMap { $0.shapePart as? Q3MeshPart }
        }
        // A column down the middle, around vertices 1 and 4.
        let top = try window(Q3Point3D(0, 1, 0)), bottom = try window(Q3Point3D(0, -1, 0))
        let column = Q3Area(min: Q3Point2D(top.x - 1, top.y - 1), max: Q3Point2D(bottom.x + 1, bottom.y + 1))
        let vertices = try parts(.vertex, in: column).compactMap { ($0 as? Q3MeshVertexPart)?.vertex }
        #expect(vertices == [1, 4])
        // Halfway up the column, only the edge between them, and both faces beside it.
        let middle = try window(.zero)
        let band = Q3Area(min: Q3Point2D(middle.x - 1, middle.y - 2), max: Q3Point2D(middle.x + 1, middle.y + 2))
        let edges = try parts([.edge, .vertex], in: band)
        #expect(edges.count == 1 && (edges.first as? Q3MeshEdgePart)?.vertices == SIMD2(1, 4))
        let faces = try parts(.face, in: band).compactMap { ($0 as? Q3MeshFacePart)?.face }
        #expect(faces == [0, 1])
    }

    @Test func meshPartsOnAWorldRayAndTheirReferences() throws {
        let mesh = twoSquares()
        let ray = Q3WorldRayPick(ray: Q3Ray3D(origin: Q3Point3D(0.005, 1, 5), direction: Q3Vector3D(0, 0, -1)),
                                 vertexTolerance: 0.01, edgeTolerance: 0.001,
                                 data: Q3PickData(mask: [.object, .shapePart, .pickPart, .xyz, .distance]))
        try pick(ray, in: Q3View()) { view in
            try view.submit(Q3Style(.pickParts(Q3PickParts.vertex.rawValue)))
            try view.submit(mesh)
        }
        let hit = try #require(ray.hits.first)
        #expect((hit.shapePart as? Q3MeshVertexPart)?.vertex == 4)
        expect(hit.xyz, Q3Point3D(0, 1, 0))
        #expect(abs(hit.distance - Float(25.000025).squareRoot()) < 1e-4)
        // The hit holds the mesh and its part, and the part holds the mesh.
        #expect(mesh.referenceCount == 3 && hit.shapePart?.referenceCount == 1)
        ray.emptyHitList()
        #expect(mesh.referenceCount == 1)
    }

    // MARK: Behind the camera

    @Test func primitivesReachingBehindTheCameraArePickedWhereShown() throws {
        // The camera is at z = 5: each reaches from in front of it to behind it.
        let line = Q3Line(Q3LineData(Q3Vertex3D(Q3Point3D(0, -0.5, 0)), Q3Vertex3D(Q3Point3D(0, -0.5, 10))))
        let floor = Q3Triangle(Q3TriangleData(Q3Vertex3D(Q3Point3D(-1, -0.5, 0)), Q3Vertex3D(Q3Point3D(1, -0.5, 0)),
                                              Q3Vertex3D(Q3Point3D(0, -0.5, 10))))
        let behind = Q3Line(Q3LineData(Q3Vertex3D(Q3Point3D(0, -0.5, 6)), Q3Vertex3D(Q3Point3D(0, -0.5, 10))))
        func rectHits(_ geometry: Q3Geometry, around p: Q3Point3D) throws -> Bool {
            let w = try window(p)
            let pick = Q3WindowRectPick(rect: Q3Area(min: w - Q3Point2D(2, 2), max: w + Q3Point2D(2, 2)), data: Q3PickData(mask: .object))
            try self.pick(pick) { try $0.submit(geometry) }
            return pick.numHits == 1
        }
        #expect(try rectHits(line, around: Q3Point3D(0, -0.5, 0)))
        #expect(try rectHits(line, around: Q3Point3D(0, -0.5, 3)))
        #expect(try rectHits(floor, around: Q3Point3D(0.2, -0.5, 1)))
        // Not where the line would project from behind the camera, nor anything wholly behind it.
        #expect(try !rectHits(line, around: Q3Point3D(0, 0.5, 0)))
        let all = Q3WindowRectPick(rect: Q3Area(min: .zero, max: Q3Point2D(64, 64)), data: Q3PickData(mask: .object))
        try pick(all) { try $0.submit(behind) }
        #expect(all.numHits == 0)

        // A window point on the line where it shows.
        let point = Q3WindowPointPick(point: try window(Q3Point3D(0, -0.5, 3)), data: Q3PickData(mask: [.xyz, .distance]))
        try pick(point) { try $0.submit(line) }
        let hit = try #require(point.hits.first)
        expect(hit.xyz, Q3Point3D(0, -0.5, 3), tolerance: 0.01)
        #expect(abs(hit.distance - Float(4.25).squareRoot()) < 0.01)
    }
}
