import CQuickDraw3D
import Testing
@testable import SceneQuickDraw3D
import SceneQuickDraw3DABI

/// Boxes, quadrics, general polygons, polyhedra, trigrids, NURBs and markers through their C functions, with the
/// C data a game passes and gets back.
@Suite struct GeometryFunctionTests {

    /// `kQ3ArrayIndexNULL`, a constant the header declares and Swift doesn't import.
    private let arrayIndexNULL: TQ3Uns32 = 0xFFFF_FFFF

    // MARK: Box

    @Test func aBoxHoldsItsFaceSets() throws {
        let front = try #require(Q3AttributeSet_New())
        var faces: [TQ3AttributeSet?] = [nil, nil, front, nil, nil, nil]
        let box = try faces.withUnsafeMutableBufferPointer { faces in
            var data = TQ3BoxData(origin: TQ3Point3D(x: 1, y: 2, z: 3), orientation: TQ3Vector3D(x: 0, y: 1, z: 0),
                                  majorAxis: TQ3Vector3D(x: 0, y: 0, z: 1), minorAxis: TQ3Vector3D(x: 1, y: 0, z: 0),
                                  faceAttributeSet: faces.baseAddress, boxAttributeSet: nil)
            return try #require(Q3Box_New(&data))
        }
        defer { _ = Q3Object_Dispose(box) }
        _ = Q3Object_Dispose(front)
        #expect(Q3Geometry_GetType(box) == kQ3GeometryTypeBox)

        var data = TQ3BoxData()
        #expect(Q3Box_GetData(box, &data) == kQ3Success)
        #expect(data.origin.y == 2 && data.faceAttributeSet?[2] == front && data.faceAttributeSet?[0] == nil)
        #expect(Q3Shared_IsReferenced(front) == kQ3True)
        #expect(Q3Box_EmptyData(&data) == kQ3Success && data.faceAttributeSet == nil)
        #expect(Q3Shared_IsReferenced(front) == kQ3False)

        var face: TQ3AttributeSet?
        #expect(Q3Box_GetFaceAttributeSet(box, 2, &face) == kQ3Success && face == front)
        _ = Q3Object_Dispose(try #require(face))
        var origin = TQ3Point3D(x: -1, y: 0, z: 0)
        #expect(Q3Box_SetOrigin(box, &origin) == kQ3Success)
        var read = TQ3Point3D()
        #expect(Q3Box_GetOrigin(box, &read) == kQ3Success && read.x == -1)
        try Q3ErrorManager.withOwnState {
            #expect(Q3Box_GetFaceAttributeSet(box, 6, &face) == kQ3Failure)
            #expect(Q3Error_Get(nil) == kQ3ErrorParameterOutOfRange)
            #expect(Q3Box_New(nil) == nil && Q3Error_Get(nil) == kQ3ErrorNULLParameter)
        }
    }

    /// A box made without face sets has none until one is set.
    @Test func aBoxWithoutFaceSetsGainsOne() throws {
        var data = TQ3BoxData(origin: TQ3Point3D(), orientation: TQ3Vector3D(x: 0, y: 1, z: 0),
                              majorAxis: TQ3Vector3D(x: 0, y: 0, z: 1), minorAxis: TQ3Vector3D(x: 1, y: 0, z: 0),
                              faceAttributeSet: nil, boxAttributeSet: nil)
        let box = try #require(Q3Box_New(&data))
        defer { _ = Q3Object_Dispose(box) }
        #expect(Q3Box_GetData(box, &data) == kQ3Success && data.faceAttributeSet == nil)
        #expect(Q3Box_EmptyData(&data) == kQ3Success)

        let top = try #require(Q3AttributeSet_New())
        defer { _ = Q3Object_Dispose(top) }
        #expect(Q3Box_SetFaceAttributeSet(box, 4, top) == kQ3Success)
        #expect(Q3Box_GetData(box, &data) == kQ3Success && data.faceAttributeSet?[4] == top && data.faceAttributeSet?[5] == nil)
        #expect(Q3Box_EmptyData(&data) == kQ3Success)
    }

    // MARK: Quadrics

    @Test func quadricsKeepTheirCapsAndPartSets() throws {
        let top = try #require(Q3AttributeSet_New())
        defer { _ = Q3Object_Dispose(top) }
        var cylinderData = TQ3CylinderData(
            origin: TQ3Point3D(), orientation: TQ3Vector3D(x: 0, y: 2, z: 0), majorRadius: TQ3Vector3D(x: 1, y: 0, z: 0),
            minorRadius: TQ3Vector3D(x: 0, y: 0, z: 1), uMin: 0, uMax: 1, vMin: 0, vMax: 1,
            caps: kQ3EndCapMaskTop.rawValue | kQ3EndCapMaskBottom.rawValue, interiorAttributeSet: nil,
            topAttributeSet: top, faceAttributeSet: nil, bottomAttributeSet: nil, cylinderAttributeSet: nil)
        let cylinder = try #require(Q3Cylinder_New(&cylinderData))
        defer { _ = Q3Object_Dispose(cylinder) }
        #expect(Q3Geometry_GetType(cylinder) == kQ3GeometryTypeCylinder)

        var caps: TQ3EndCap = 0
        #expect(Q3Cylinder_GetCaps(cylinder, &caps) == kQ3Success && caps == 3)
        #expect(Q3Cylinder_SetCaps(cylinder, kQ3EndCapMaskInterior.rawValue) == kQ3Success)
        #expect(Q3Cylinder_GetCaps(cylinder, &caps) == kQ3Success && caps == 4)
        var set: TQ3AttributeSet?
        #expect(Q3Cylinder_GetTopAttributeSet(cylinder, &set) == kQ3Success && set == top)
        _ = Q3Object_Dispose(try #require(set))
        #expect(Q3Cylinder_SetTopAttributeSet(cylinder, nil) == kQ3Success)
        #expect(Q3Cylinder_GetTopAttributeSet(cylinder, &set) == kQ3Success && set == nil)
        #expect(Q3Cylinder_SetFaceAttributeSet(cylinder, top) == kQ3Success)

        var got = cylinderData
        #expect(Q3Cylinder_GetData(cylinder, &got) == kQ3Success)
        #expect(got.orientation.y == 2 && got.caps == 4 && got.topAttributeSet == nil && got.faceAttributeSet == top)
        #expect(Q3Cylinder_EmptyData(&got) == kQ3Success && got.faceAttributeSet == nil)

        var torusData = TQ3TorusData(
            origin: TQ3Point3D(), orientation: TQ3Vector3D(x: 0, y: 1, z: 0), majorRadius: TQ3Vector3D(x: 2, y: 0, z: 0),
            minorRadius: TQ3Vector3D(x: 0, y: 0, z: 2), ratio: 0.5, uMin: 0, uMax: 1, vMin: 0, vMax: 1, caps: 0,
            interiorAttributeSet: nil, torusAttributeSet: nil)
        let torus = try #require(Q3Torus_New(&torusData))
        defer { _ = Q3Object_Dispose(torus) }
        var ratio: Float = 0
        #expect(Q3Torus_GetRatio(torus, &ratio) == kQ3Success && ratio == 0.5)
        #expect(Q3Torus_SetRatio(torus, 0.25) == kQ3Success)
        #expect(Q3Torus_GetData(torus, &torusData) == kQ3Success && torusData.ratio == 0.25)

        var diskData = TQ3DiskData(origin: TQ3Point3D(x: 0, y: 0, z: 5), majorRadius: TQ3Vector3D(x: 1, y: 0, z: 0),
                                   minorRadius: TQ3Vector3D(x: 0, y: 1, z: 0), uMin: 0, uMax: 0.5, vMin: 0, vMax: 1,
                                   diskAttributeSet: nil)
        let disk = try #require(Q3Disk_New(&diskData))
        defer { _ = Q3Object_Dispose(disk) }
        var radius = TQ3Vector3D(x: 3, y: 0, z: 0)
        #expect(Q3Disk_SetMajorRadius(disk, &radius) == kQ3Success)
        #expect(Q3Disk_GetData(disk, &diskData) == kQ3Success && diskData.majorRadius.x == 3 && diskData.uMax == 0.5)
    }

    // MARK: General polygon

    @Test func aGeneralPolygonHoldsItsContours() throws {
        var outer = (0..<4).map { TQ3Vertex3D(point: TQ3Point3D(x: Float($0 & 1) * 4, y: Float($0 >> 1) * 4, z: 0), attributeSet: nil) }
        var inner = (0..<3).map { TQ3Vertex3D(point: TQ3Point3D(x: 1 + Float($0), y: 1, z: 0), attributeSet: nil) }
        let polygon = try outer.withUnsafeMutableBufferPointer { outer in
            try inner.withUnsafeMutableBufferPointer { inner in
                var contours = [TQ3GeneralPolygonContourData(numVertices: 4, vertices: outer.baseAddress!),
                                TQ3GeneralPolygonContourData(numVertices: 3, vertices: inner.baseAddress!)]
                return try contours.withUnsafeMutableBufferPointer { contours in
                    var data = TQ3GeneralPolygonData(numContours: 2, contours: contours.baseAddress,
                                                     shapeHint: kQ3GeneralPolygonShapeHintComplex,
                                                     generalPolygonAttributeSet: nil)
                    return try #require(Q3GeneralPolygon_New(&data))
                }
            }
        }
        defer { _ = Q3Object_Dispose(polygon) }

        var data = TQ3GeneralPolygonData()
        #expect(Q3GeneralPolygon_GetData(polygon, &data) == kQ3Success)
        #expect(data.numContours == 2 && data.contours?[1].numVertices == 3 && data.contours?[1].vertices[2].point.x == 3)
        #expect(Q3GeneralPolygon_EmptyData(&data) == kQ3Success && data.contours == nil)

        var point = TQ3Point3D(x: 9, y: 9, z: 9)
        #expect(Q3GeneralPolygon_SetVertexPosition(polygon, 1, 0, &point) == kQ3Success)
        var read = TQ3Point3D()
        #expect(Q3GeneralPolygon_GetVertexPosition(polygon, 1, 0, &read) == kQ3Success && read.z == 9)
        #expect(Q3GeneralPolygon_SetShapeHint(polygon, kQ3GeneralPolygonShapeHintConcave) == kQ3Success)
        var hint = kQ3GeneralPolygonShapeHintComplex
        #expect(Q3GeneralPolygon_GetShapeHint(polygon, &hint) == kQ3Success && hint == kQ3GeneralPolygonShapeHintConcave)
        try Q3ErrorManager.withOwnState {
            #expect(Q3GeneralPolygon_GetVertexPosition(polygon, 1, 3, &read) == kQ3Failure)
            #expect(Q3Error_Get(nil) == kQ3ErrorParameterOutOfRange)
            #expect(Q3GeneralPolygon_GetVertexPosition(polygon, 2, 0, &read) == kQ3Failure)
            #expect(Q3GeneralPolygon_SetShapeHint(polygon, TQ3GeneralPolygonShapeHint(rawValue: 7)) == kQ3Failure)
            #expect(Q3Error_Get(nil) == kQ3ErrorParameterOutOfRange)
        }
    }

    // MARK: Polyhedron

    @Test func aPolyhedronHoldsItsEdgesAndTriangles() throws {
        let edgeSet = try #require(Q3AttributeSet_New())
        defer { _ = Q3Object_Dispose(edgeSet) }
        var vertices = [TQ3Point3D(x: 0, y: 0, z: 0), TQ3Point3D(x: 1, y: 0, z: 0), TQ3Point3D(x: 1, y: 1, z: 0),
                        TQ3Point3D(x: 0, y: 1, z: 0)].map { TQ3Vertex3D(point: $0, attributeSet: nil) }
        var triangles = [TQ3PolyhedronTriangleData(vertexIndices: (0, 1, 2), edgeFlag: kQ3PolyhedronEdgeAll.rawValue,
                                                   triangleAttributeSet: nil),
                         TQ3PolyhedronTriangleData(vertexIndices: (0, 2, 3), edgeFlag: kQ3PolyhedronEdge01.rawValue,
                                                   triangleAttributeSet: nil)]
        var edges = [TQ3PolyhedronEdgeData(vertexIndices: (0, 1), triangleIndices: (0, arrayIndexNULL),
                                           edgeAttributeSet: edgeSet)]
        let polyhedron = try vertices.withUnsafeMutableBufferPointer { vertices in
            try triangles.withUnsafeMutableBufferPointer { triangles in
                try edges.withUnsafeMutableBufferPointer { edges in
                    var data = TQ3PolyhedronData(numVertices: 4, vertices: vertices.baseAddress, numEdges: 1,
                                                 edges: edges.baseAddress, numTriangles: 2,
                                                 triangles: triangles.baseAddress!, polyhedronAttributeSet: nil)
                    return try #require(Q3Polyhedron_New(&data))
                }
            }
        }
        defer { _ = Q3Object_Dispose(polyhedron) }

        var edge = TQ3PolyhedronEdgeData()
        #expect(Q3Polyhedron_GetEdgeData(polyhedron, 0, &edge) == kQ3Success)
        #expect(edge.triangleIndices.0 == 0 && edge.triangleIndices.1 == arrayIndexNULL && edge.edgeAttributeSet == edgeSet)
        _ = Q3Object_Dispose(try #require(edge.edgeAttributeSet))

        var triangle = TQ3PolyhedronTriangleData(vertexIndices: (3, 2, 0), edgeFlag: 0, triangleAttributeSet: nil)
        #expect(Q3Polyhedron_SetTriangleData(polyhedron, 1, &triangle) == kQ3Success)
        var read = TQ3PolyhedronTriangleData()
        #expect(Q3Polyhedron_GetTriangleData(polyhedron, 1, &read) == kQ3Success)
        #expect(read.vertexIndices.0 == 3 && read.edgeFlag == 0)

        var data = TQ3PolyhedronData(numVertices: 0, vertices: nil, numEdges: 0, edges: nil, numTriangles: 0,
                                     triangles: UnsafeMutablePointer(bitPattern: 1)!, polyhedronAttributeSet: nil)
        #expect(Q3Polyhedron_GetData(polyhedron, &data) == kQ3Success)
        #expect(data.numVertices == 4 && data.numEdges == 1 && data.numTriangles == 2 && data.triangles[1].vertexIndices.0 == 3)
        #expect(data.edges?[0].edgeAttributeSet == edgeSet)
        #expect(Q3Polyhedron_EmptyData(&data) == kQ3Success && data.numTriangles == 0 && data.edges == nil)
        try Q3ErrorManager.withOwnState {
            #expect(Q3Polyhedron_GetTriangleData(polyhedron, 2, &read) == kQ3Failure)
            #expect(Q3Error_Get(nil) == kQ3ErrorParameterOutOfRange)
        }
    }

    // MARK: TriGrid

    @Test func aTriGridIsReadByRowAndColumn() throws {
        let facet = try #require(Q3AttributeSet_New())
        defer { _ = Q3Object_Dispose(facet) }
        var vertices = (0..<6).map { TQ3Vertex3D(point: TQ3Point3D(x: Float($0 % 3), y: Float($0 / 3), z: 0), attributeSet: nil) }
        let grid = try vertices.withUnsafeMutableBufferPointer { vertices in
            var data = TQ3TriGridData(numRows: 2, numColumns: 3, vertices: vertices.baseAddress!, facetAttributeSet: nil,
                                      triGridAttributeSet: nil)
            return try #require(Q3TriGrid_New(&data))
        }
        defer { _ = Q3Object_Dispose(grid) }

        var point = TQ3Point3D()
        #expect(Q3TriGrid_GetVertexPosition(grid, 1, 2, &point) == kQ3Success && point.x == 2 && point.y == 1)
        #expect(Q3TriGrid_SetFacetAttributeSet(grid, 3, facet) == kQ3Success)
        var set: TQ3AttributeSet?
        #expect(Q3TriGrid_GetFacetAttributeSet(grid, 3, &set) == kQ3Success && set == facet)
        _ = Q3Object_Dispose(try #require(set))

        var data = TQ3TriGridData(numRows: 0, numColumns: 0, vertices: UnsafeMutablePointer(bitPattern: 1)!,
                                  facetAttributeSet: nil, triGridAttributeSet: nil)
        #expect(Q3TriGrid_GetData(grid, &data) == kQ3Success)
        #expect(data.numRows == 2 && data.numColumns == 3 && data.vertices[4].point.x == 1)
        #expect(data.facetAttributeSet?[3] == facet && data.facetAttributeSet?[0] == nil)
        #expect(Q3TriGrid_EmptyData(&data) == kQ3Success && data.facetAttributeSet == nil)
        try Q3ErrorManager.withOwnState {
            #expect(Q3TriGrid_GetVertexPosition(grid, 2, 0, &point) == kQ3Failure)
            #expect(Q3Error_Get(nil) == kQ3ErrorParameterOutOfRange)
            #expect(Q3TriGrid_GetFacetAttributeSet(grid, 4, &set) == kQ3Failure)
        }
    }

    // MARK: NURBs

    @Test func aNURBCurveHoldsItsPointsAndKnots() throws {
        var points = [TQ3RationalPoint4D(x: 0, y: 0, z: 0, w: 1), TQ3RationalPoint4D(x: 1, y: 1, z: 0, w: 1)]
        var knots: [Float] = [0, 0, 1, 1]
        let curve = try points.withUnsafeMutableBufferPointer { points in
            try knots.withUnsafeMutableBufferPointer { knots in
                var data = TQ3NURBCurveData(order: 2, numPoints: 2, controlPoints: points.baseAddress!,
                                            knots: knots.baseAddress!, curveAttributeSet: nil)
                return try #require(Q3NURBCurve_New(&data))
            }
        }
        defer { _ = Q3Object_Dispose(curve) }

        var point = TQ3RationalPoint4D(x: 2, y: 2, z: 2, w: 2)
        #expect(Q3NURBCurve_SetControlPoint(curve, 1, &point) == kQ3Success)
        #expect(Q3NURBCurve_SetKnot(curve, 3, 2) == kQ3Success)
        var knot: Float = 0
        #expect(Q3NURBCurve_GetKnot(curve, 3, &knot) == kQ3Success && knot == 2)

        var data = TQ3NURBCurveData(order: 0, numPoints: 0, controlPoints: UnsafeMutablePointer(bitPattern: 1)!,
                                    knots: UnsafeMutablePointer(bitPattern: 1)!, curveAttributeSet: nil)
        #expect(Q3NURBCurve_GetData(curve, &data) == kQ3Success)
        #expect(data.order == 2 && data.numPoints == 2 && data.controlPoints[1].w == 2 && data.knots[3] == 2)
        #expect(Q3NURBCurve_EmptyData(&data) == kQ3Success && data.numPoints == 0)
        try Q3ErrorManager.withOwnState {
            #expect(Q3NURBCurve_GetKnot(curve, 4, &knot) == kQ3Failure)
            #expect(Q3Error_Get(nil) == kQ3ErrorParameterOutOfRange)
        }
    }

    @Test func aNURBPatchHoldsItsTrimLoops() throws {
        var points = (0..<4).map { TQ3RationalPoint4D(x: Float($0 % 2), y: Float($0 / 2), z: 0, w: 1) }
        var knots: [Float] = [0, 0, 1, 1]
        var trimPoints = [TQ3RationalPoint3D(x: 0.25, y: 0.25, w: 1), TQ3RationalPoint3D(x: 0.75, y: 0.75, w: 1)]
        let patch = try points.withUnsafeMutableBufferPointer { points in
            try knots.withUnsafeMutableBufferPointer { knots in
                try trimPoints.withUnsafeMutableBufferPointer { trimPoints in
                    var trimCurve = TQ3NURBPatchTrimCurveData(order: 2, numPoints: 2, controlPoints: trimPoints.baseAddress!,
                                                              knots: knots.baseAddress!)
                    var loop = TQ3NURBPatchTrimLoopData(numTrimCurves: 1, trimCurves: &trimCurve)
                    var data = TQ3NURBPatchData(uOrder: 2, vOrder: 2, numRows: 2, numColumns: 2,
                                                controlPoints: points.baseAddress!, uKnots: knots.baseAddress!,
                                                vKnots: knots.baseAddress!, numTrimLoops: 1, trimLoops: &loop,
                                                patchAttributeSet: nil)
                    return try #require(Q3NURBPatch_New(&data))
                }
            }
        }
        defer { _ = Q3Object_Dispose(patch) }

        var point = TQ3RationalPoint4D()
        #expect(Q3NURBPatch_GetControlPoint(patch, 1, 0, &point) == kQ3Success && point.x == 0 && point.y == 1)
        #expect(Q3NURBPatch_SetVKnot(patch, 0, -1) == kQ3Success)
        var knot: Float = 0
        #expect(Q3NURBPatch_GetVKnot(patch, 0, &knot) == kQ3Success && knot == -1)
        #expect(Q3NURBPatch_GetUKnot(patch, 0, &knot) == kQ3Success && knot == 0)

        var data = TQ3NURBPatchData(uOrder: 0, vOrder: 0, numRows: 0, numColumns: 0,
                                    controlPoints: UnsafeMutablePointer(bitPattern: 1)!,
                                    uKnots: UnsafeMutablePointer(bitPattern: 1)!, vKnots: UnsafeMutablePointer(bitPattern: 1)!,
                                    numTrimLoops: 0, trimLoops: nil, patchAttributeSet: nil)
        #expect(Q3NURBPatch_GetData(patch, &data) == kQ3Success)
        #expect(data.numRows == 2 && data.vKnots[0] == -1 && data.numTrimLoops == 1)
        let trim = try #require(data.trimLoops?[0].trimCurves[0])
        #expect(trim.numPoints == 2 && trim.controlPoints[1].x == 0.75 && trim.knots[3] == 1)
        #expect(Q3NURBPatch_EmptyData(&data) == kQ3Success && data.trimLoops == nil)
        try Q3ErrorManager.withOwnState {
            #expect(Q3NURBPatch_GetControlPoint(patch, 0, 2, &point) == kQ3Failure)
            #expect(Q3Error_Get(nil) == kQ3ErrorParameterOutOfRange)
        }
    }

    // MARK: Marker

    @Test func aMarkerCopiesItsBitmap() throws {
        var image: [UInt8] = [0b1010_0000, 0b0101_0000]
        let marker = try image.withUnsafeMutableBufferPointer { image in
            var data = TQ3MarkerData(location: TQ3Point3D(x: 1, y: 2, z: 3), xOffset: -4, yOffset: 4,
                                     bitmap: TQ3Bitmap(image: image.baseAddress, width: 4, height: 2, rowBytes: 1,
                                                       bitOrder: kQ3EndianBig),
                                     markerAttributeSet: nil)
            return try #require(Q3Marker_New(&data))
        }
        defer { _ = Q3Object_Dispose(marker) }
        image[0] = 0

        var bitmap = TQ3Bitmap()
        #expect(Q3Marker_GetBitmap(marker, &bitmap) == kQ3Success)
        #expect(bitmap.width == 4 && bitmap.height == 2 && bitmap.image?[0] == 0b1010_0000 && bitmap.image?[1] == 0b0101_0000)
        #expect(Q3Bitmap_Empty(&bitmap) == kQ3Success && bitmap.image == nil)

        var offset: TQ3Int32 = 0
        #expect(Q3Marker_GetXOffset(marker, &offset) == kQ3Success && offset == -4)
        #expect(Q3Marker_SetYOffset(marker, 8) == kQ3Success)
        var location = TQ3Point3D()
        #expect(Q3Marker_GetPosition(marker, &location) == kQ3Success && location.z == 3)

        var data = TQ3MarkerData()
        #expect(Q3Marker_GetData(marker, &data) == kQ3Success && data.yOffset == 8 && data.bitmap.image?[1] == 0b0101_0000)
        #expect(Q3Marker_EmptyData(&data) == kQ3Success && data.bitmap.image == nil)

        #expect(Q3Bitmap_GetImageSize(9, 3) == 6)
        #expect(Q3Bitmap_GetImageSize(8, 3) == 3)
    }

    // MARK: Submitting

    /// Immediate-mode submits of the new geometries are drawn, so a bounding loop measures them.
    @Test func immediateSubmitsAreMeasured() throws {
        let view = Q3View()
        let handle = OpaquePointer(Unmanaged.passRetained(view).toOpaque())
        defer { Unmanaged<Q3View>.fromOpaque(UnsafeRawPointer(handle)).release() }
        try view.startBoundingBox()

        var box = TQ3BoxData(origin: TQ3Point3D(x: 0, y: 0, z: 0), orientation: TQ3Vector3D(x: 0, y: 1, z: 0),
                             majorAxis: TQ3Vector3D(x: 0, y: 0, z: 1), minorAxis: TQ3Vector3D(x: 1, y: 0, z: 0),
                             faceAttributeSet: nil, boxAttributeSet: nil)
        #expect(Q3Box_Submit(&box, handle) == kQ3Success)
        var vertices = (0..<4).map { TQ3Vertex3D(point: TQ3Point3D(x: 5 + Float($0 % 2), y: Float($0 / 2), z: -3), attributeSet: nil) }
        let status = vertices.withUnsafeMutableBufferPointer { vertices in
            var grid = TQ3TriGridData(numRows: 2, numColumns: 2, vertices: vertices.baseAddress!, facetAttributeSet: nil,
                                      triGridAttributeSet: nil)
            return Q3TriGrid_Submit(&grid, handle)
        }
        #expect(status == kQ3Success)

        let bounds = try #require(try view.endBoundingBox())
        #expect(bounds.min.x == 0 && bounds.max.x == 6 && bounds.min.z == -3 && bounds.max.z == 1 && bounds.max.y == 1)
    }
}
