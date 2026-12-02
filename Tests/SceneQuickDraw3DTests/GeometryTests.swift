import Testing
@testable import SceneQuickDraw3D

/// Geometry decomposes into what Quesa's cached representations hold.
@Suite struct GeometryTests {
    let context = Q3DecompositionContext()

    private func normal(_ d: Q3Decomposition, triangle t: Int) -> Q3Vector3D {
        let p = (0..<3).map { d.points[d.indices[t * 3 + $0]] }
        return Q3Math.normalize(Q3Math.cross(p[1] - p[0], p[2] - p[0]))
    }

    @Test func boxFacesPointOutward() {
        let faces = (0..<6).map { Q3AttributeSet([.diffuseColor(Q3ColorRGB(Float($0), 0, 0))]) }
        let box = Q3Box(Q3BoxData(origin: Q3Point3D(-1, -1, -1), orientation: Q3Vector3D(0, 2, 0),
                                  majorAxis: Q3Vector3D(0, 0, 2), minorAxis: Q3Vector3D(2, 0, 0), faceAttributeSets: faces))
        let d = box.decompose(context)
        #expect(d.primitive == .triangles && d.primitiveCount == 12)
        // Left, right, front, back, top, bottom: −x, +x, +z, −z, +y, −y.
        let expected: [Q3Vector3D] = [Q3Vector3D(-1, 0, 0), Q3Vector3D(1, 0, 0), Q3Vector3D(0, 0, 1),
                                      Q3Vector3D(0, 0, -1), Q3Vector3D(0, 1, 0), Q3Vector3D(0, -1, 0)]
        for face in 0..<6 {
            for t in [face * 2, face * 2 + 1] {
                let n = normal(d, triangle: t)
                #expect(Q3Math.dot(n, expected[face]) > 0.999, "face \(face)")
                #expect(d.faceSet(t) === faces[face])
                #expect(Q3Math.dot(d.values[d.indices[t * 3]].normal ?? .zero, expected[face]) > 0.999)
            }
        }
        #expect(d.bounds.min == Q3Point3D(-1, -1, -1) && d.bounds.max == Q3Point3D(1, 1, 1))
    }

    @Test func triMeshKeepsItsArrays() {
        let data = Q3TriMeshData(
            triangles: [SIMD3(0, 1, 2), SIMD3(0, 2, 3)],
            triangleAttributeTypes: [Q3TriMeshAttributeData(attributeType: .diffuseColor,
                                                            values: [.diffuseColor(Q3ColorRGB(1, 0, 0)), .diffuseColor(Q3ColorRGB(0, 1, 0))])],
            points: [Q3Point3D(0, 0, 0), Q3Point3D(1, 0, 0), Q3Point3D(1, 1, 0), Q3Point3D(0, 1, 0)],
            vertexAttributeTypes: [
                Q3TriMeshAttributeData(attributeType: .normal, values: Array(repeating: .normal(Q3Vector3D(0, 0, 1)), count: 4)),
                Q3TriMeshAttributeData(attributeType: .shadingUV, values: [.shadingUV(Q3Param2D(0, 0)), .shadingUV(Q3Param2D(1, 0)),
                                                                          .shadingUV(Q3Param2D(1, 1)), .shadingUV(Q3Param2D(0, 1))]),
                Q3TriMeshAttributeData(attributeType: .diffuseColor, values: Array(repeating: .diffuseColor(Q3ColorRGB(0, 0, 1)), count: 4),
                                       isUsed: [true, false, false, false]),
            ])
        #expect(data.bBox.max == Q3Point3D(1, 1, 0))
        let d = Q3TriMesh(data).decompose(context)
        #expect(d.primitiveCount == 2)
        #expect(d.values[2].uv == Q3Param2D(1, 1))
        #expect(d.values[0].diffuseColor == Q3ColorRGB(0, 0, 1) && d.values[1].diffuseColor == nil)
        #expect(d.faceSet(1)?.diffuseColor == Q3ColorRGB(0, 1, 0))
    }

    @Test func generalPolygonWithAHole() {
        let outer = [Q3Point3D(0, 0, 0), Q3Point3D(4, 0, 0), Q3Point3D(4, 4, 0), Q3Point3D(0, 4, 0)].map { Q3Vertex3D($0) }
        let hole = [Q3Point3D(1, 1, 0), Q3Point3D(1, 3, 0), Q3Point3D(3, 3, 0), Q3Point3D(3, 1, 0)].map { Q3Vertex3D($0) }
        let d = Q3GeneralPolygon(Q3GeneralPolygonData(contours: [outer, hole])).decompose(context)
        // The area of the triangles is the square's less the hole's.
        var area: Float = 0
        for t in 0..<d.primitiveCount {
            let p = (0..<3).map { d.points[d.indices[t * 3 + $0]] }
            area += Q3Math.cross(p[1] - p[0], p[2] - p[0]).z / 2
        }
        #expect(abs(area - 12) < 1e-4)
    }

    @Test func triGridCutsAsQuesa() {
        let vertices = (0..<3).flatMap { r in (0..<3).map { c in Q3Vertex3D(Q3Point3D(Float(c), Float(r), 0)) } }
        let d = Q3TriGrid(Q3TriGridData(numRows: 3, numColumns: 3, vertices: vertices)).decompose(context)
        #expect(d.primitiveCount == 8)
        #expect(Array(d.indices.prefix(6)) == [0, 1, 3, 3, 1, 4])
        #expect(Array(d.indices[6..<12]) == [1, 5, 4, 1, 2, 5])
    }

    @Test func meshFacesAndCorners() {
        let vertices = [Q3Point3D(0, 0, 0), Q3Point3D(1, 0, 0), Q3Point3D(1, 1, 0), Q3Point3D(0, 1, 0)].map { Q3Vertex3D($0) }
        let corner = Q3AttributeSet([.diffuseColor(Q3ColorRGB(1, 0, 0))])
        let data = Q3MeshData(vertices: vertices, faces: [.init(contours: [[0, 1, 2, 3]])],
                              corners: [.init(vertex: 2, faces: [0], attributeSet: corner)])
        let d = Q3Mesh(data).decompose(context)
        #expect(d.primitiveCount == 2)
        #expect(d.values[2].diffuseColor == Q3ColorRGB(1, 0, 0) && d.values[0].diffuseColor == nil)
    }

    @Test func quadricsAndCurves() {
        var constant = context
        constant.subdivision = Q3SubdivisionStyle(method: .constant, c1: 12, c2: 6)
        let ellipsoid = Q3Ellipsoid(Q3EllipsoidData()).decompose(constant)
        // Twelve slices of six stacks, the stacks at the poles one triangle a slice.
        #expect(ellipsoid.primitiveCount == 12 * 4 * 2 + 12 * 2)
        for point in ellipsoid.points { #expect(abs(Q3Math.length(point) - 1) < 1e-5) }
        var cylinder = Q3CylinderData()
        cylinder.caps = [.top, .bottom]
        let top = Q3AttributeSet([.diffuseColor(Q3ColorRGB(0, 1, 0))])
        cylinder.topAttributeSet = top
        let cylinderParts = Q3Cylinder(cylinder).decompose(constant)
        #expect(cylinderParts.faceSets.contains { $0 === top })
        let ellipse = Q3Ellipse(Q3EllipseData()).decompose(constant)
        #expect(ellipse.primitive == .lines && ellipse.primitiveCount == 12)
        let line = Q3PolyLine(Q3PolyLineData(vertices: [Q3Vertex3D(.zero), Q3Vertex3D(Q3Point3D(1, 0, 0)), Q3Vertex3D(Q3Point3D(1, 1, 0))]))
            .decompose(context)
        #expect(line.primitiveCount == 2)
        let curve = Q3NURBCurve(Q3NURBCurveData(order: 2, controlPoints: [SIMD4(0, 0, 0, 1), SIMD4(1, 0, 0, 1)], knots: [0, 0, 1, 1]))
            .decompose(constant)
        #expect(curve.primitive == .lines && curve.primitiveCount >= 1)
        #expect(curve.points.last == Q3Point3D(1, 0, 0))
    }

    @Test func decompositionsAreCachedUntilEdited() {
        let triangle = Q3Triangle(Q3TriangleData(Q3Point3D(0, 0, 0), Q3Point3D(1, 0, 0), Q3Point3D(0, 1, 0)))
        #expect(triangle.decompose(context).points[1] == Q3Point3D(1, 0, 0))
        triangle.data.vertices[1].point = Q3Point3D(2, 0, 0)
        #expect(triangle.decompose(context).points[1] == Q3Point3D(2, 0, 0))
    }
}
