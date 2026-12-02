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
}
