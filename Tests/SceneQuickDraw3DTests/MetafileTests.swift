import Testing
import SceneFormats
@testable import SceneQuickDraw3D

/// 3DMF through `Q3Metafile`: what's written reads back as the same objects, in each encoding.
@Suite struct MetafileTests {

    static let encodings: [Metafile3D.Encoding] = [.binary(.bigEndian), .binary(.littleEndian), .text]

    private func roundTrip(_ objects: [Q3SharedObject], _ encoding: Metafile3D.Encoding) throws -> [Q3SharedObject] {
        let bytes = try Q3Metafile.write(objects, encoding: encoding)
        return try Q3Metafile.read(bytes)
    }

    @Test(arguments: encodings) func groupsOfGeometry(_ encoding: Metafile3D.Encoding) throws {
        let group = Q3OrderedDisplayGroup()
        group.name = "Scene"
        group.state.remove(.isPicked)
        let red = Q3AttributeSet([.diffuseColor(Q3ColorRGB(1, 0, 0)), .specularControl(12), .transparencyColor(Q3ColorRGB(0.5, 0.5, 0.5))])
        let box = Q3Box(Q3BoxData(faceAttributeSets: [red, nil, nil, nil, nil, red]), attributeSet: red)
        let transform = Q3Transform(.rotateAboutAxis(origin: Q3Point3D(1, 2, 3), orientation: Q3Vector3D(0, 1, 0), radians: 0.5))
        let style = Q3Style(.backfacing(.remove))
        for object: Q3SharedObject in [box, transform, style, Q3IlluminationShader(.phong)] { _ = try group.add(object) }

        let read = try roundTrip([group], encoding)
        let copy = try #require(read.first as? Q3OrderedDisplayGroup)
        #expect(copy.name == "Scene")
        #expect(copy.state == group.state)
        #expect(copy.objects.map(\.leafType) == group.objects.map(\.leafType))
        let readBox = try #require(copy.objects.compactMap { $0 as? Q3Box }.first)
        #expect(readBox.attributeSet?.diffuseColor == Q3ColorRGB(1, 0, 0))
        if case .specularControl(let c) = readBox.attributeSet?[.specularControl] { #expect(c == 12) } else { Issue.record("No specular control") }
        #expect(readBox.data.faceAttributeSets.count == 6)
        #expect(readBox.data.faceAttributeSets[5]?.diffuseColor == Q3ColorRGB(1, 0, 0) && readBox.data.faceAttributeSets[1] == nil)
        let readTransform = try #require(copy.objects.compactMap { $0 as? Q3Transform }.first)
        #expect(readTransform.matrix == transform.matrix)
        // The group holds the one reference to what it read.
        #expect(readBox.referenceCount == 1 && readBox.attributeSet?.referenceCount == 1)
    }

    @Test(arguments: encodings) func meshesAndPolygons(_ encoding: Metafile3D.Encoding) throws {
        let blue = Q3AttributeSet([.diffuseColor(Q3ColorRGB(0, 0, 1))])
        let triMesh = Q3TriMesh(Q3TriMeshData(
            triangles: [SIMD3(0, 1, 2), SIMD3(0, 2, 3)],
            triangleAttributeTypes: [Q3TriMeshAttributeData(attributeType: .diffuseColor,
                                                            values: [.diffuseColor(Q3ColorRGB(1, 0, 0)), .diffuseColor(Q3ColorRGB(0, 1, 0))])],
            edges: [Q3TriMeshEdge(pointIndices: SIMD2(0, 2), triangleIndices: SIMD2(0, 1))],
            points: [Q3Point3D(0, 0, 0), Q3Point3D(1, 0, 0), Q3Point3D(1, 1, 0), Q3Point3D(0, 1, 0)],
            vertexAttributeTypes: [Q3TriMeshAttributeData(attributeType: .shadingUV,
                                                          values: [.shadingUV(Q3Param2D(0, 0)), .shadingUV(Q3Param2D(1, 0)),
                                                                   .shadingUV(Q3Param2D(1, 1)), .shadingUV(Q3Param2D(0, 1))])]))
        let outer = [Q3Point3D(0, 0, 0), Q3Point3D(4, 0, 0), Q3Point3D(4, 4, 0), Q3Point3D(0, 4, 0)].map { Q3Vertex3D($0) }
        let hole = [Q3Point3D(1, 1, 0), Q3Point3D(1, 3, 0), Q3Point3D(3, 3, 0), Q3Point3D(3, 1, 0)].map { Q3Vertex3D($0, attributeSet: blue) }
        let general = Q3GeneralPolygon(Q3GeneralPolygonData(contours: [outer, hole], shapeHint: .concave))
        let mesh = Q3Mesh(Q3MeshData(vertices: outer + hole, faces: [.init(contours: [[0, 1, 2, 3], [4, 5, 6, 7]], attributeSet: blue)],
                                     corners: [.init(vertex: 2, faces: [0], attributeSet: blue)],
                                     edgeAttributeSets: [SIMD2(0, 1): blue, SIMD2(2, 3): blue]))
        let polyhedron = Q3Polyhedron(Q3PolyhedronData(
            vertices: [Q3Point3D(0, 0, 0), Q3Point3D(1, 0, 0), Q3Point3D(0, 1, 0)].map { Q3Vertex3D($0) },
            edges: [.init(vertexIndices: SIMD2(0, 1), triangleIndices: SIMD2(0, -1))],
            triangles: [.init(vertexIndices: SIMD3(0, 1, 2), edgeFlag: 5, attributeSet: blue)]))

        let read = try roundTrip([triMesh, general, mesh, polyhedron], encoding)
        try #require(read.count == 4)
        let t = try #require(read[0] as? Q3TriMesh)
        #expect(t.data.triangles == triMesh.data.triangles && t.data.points == triMesh.data.points)
        #expect(t.data.edges == triMesh.data.edges)
        #expect(t.data.bBox.max == Q3Point3D(1, 1, 0))
        if case .diffuseColor(let c) = t.data.triangleAttributeTypes.first?.values.last { #expect(c == Q3ColorRGB(0, 1, 0)) } else { Issue.record("No face colour") }
        #expect(t.decompose(Q3DecompositionContext()).values[2].uv == Q3Param2D(1, 1))
        let g = try #require(read[1] as? Q3GeneralPolygon)
        #expect(g.data.contours.map(\.count) == [4, 4] && g.data.shapeHint == .concave)
        #expect(g.data.contours[1][0].attributeSet?.diffuseColor == Q3ColorRGB(0, 0, 1) && g.data.contours[0][0].attributeSet == nil)
        let m = try #require(read[2] as? Q3Mesh)
        #expect(m.data.faces.first?.contours == [[0, 1, 2, 3], [4, 5, 6, 7]])
        #expect(m.data.faces.first?.attributeSet?.diffuseColor == Q3ColorRGB(0, 0, 1))
        #expect(m.data.corners.first?.vertex == 2 && m.data.corners.first?.faces == [0])
        #expect(Set(m.data.edgeAttributeSets.keys) == [SIMD2(0, 1), SIMD2(2, 3)])
        #expect(m.data.edgeAttributeSets[SIMD2(2, 3)]?.diffuseColor == Q3ColorRGB(0, 0, 1))
        let p = try #require(read[3] as? Q3Polyhedron)
        #expect(p.data.triangles.first?.edgeFlag == 5 && p.data.triangles.first?.attributeSet != nil)
        #expect(p.data.edges.first?.triangleIndices == SIMD2(0, -1))
    }

    @Test(arguments: encodings) func quadricsCurvesAndMarkers(_ encoding: Metafile3D.Encoding) throws {
        var cylinderData = Q3CylinderData(orientation: Q3Vector3D(0, 2, 0))
        cylinderData.caps = [.top, .bottom]
        cylinderData.uMax = 0.75
        cylinderData.topAttributeSet = Q3AttributeSet([.diffuseColor(Q3ColorRGB(0, 1, 0))])
        let cylinder = Q3Cylinder(cylinderData)
        cylinderData.topAttributeSet?.dispose()
        let torus = Q3Torus(Q3TorusData(ratio: 0.5))
        let curve = Q3NURBCurve(Q3NURBCurveData(order: 2, controlPoints: [SIMD4(0, 0, 0, 1), SIMD4(1, 0, 0, 1)], knots: [0, 0, 1, 1]))
        let ellipse = Q3Ellipse(Q3EllipseData(uMax: 0.5))
        let pixmap = Q3StoragePixmap(image: [0xFF, 0x00, 0x00, 0xFF, 0x00, 0xFF, 0x00, 0x00], width: 2, height: 1, rowBytes: 8, pixelType: .argb32)
        let marker = Q3PixmapMarker(Q3PixmapMarkerData(position: Q3Point3D(1, 2, 3), xOffset: -1, yOffset: 2, pixmap: pixmap))

        let read = try roundTrip([cylinder, torus, curve, ellipse, marker], encoding)
        try #require(read.count == 5)
        let c = try #require(read[0] as? Q3Cylinder)
        #expect(c.data.orientation == Q3Vector3D(0, 2, 0) && c.data.caps == [.top, .bottom] && c.data.uMax == 0.75)
        #expect(c.data.topAttributeSet?.diffuseColor == Q3ColorRGB(0, 1, 0) && c.data.bottomAttributeSet == nil)
        #expect((read[1] as? Q3Torus)?.data.ratio == 0.5)
        #expect((read[2] as? Q3NURBCurve)?.data.knots == [0, 0, 1, 1])
        #expect((read[3] as? Q3Ellipse)?.data.uMax == 0.5)
        let m = try #require(read[4] as? Q3PixmapMarker)
        #expect(m.data.position == Q3Point3D(1, 2, 3) && m.data.xOffset == -1 && m.data.pixmap == pixmap)
    }

    @Test(arguments: encodings) func viewObjects(_ encoding: Metafile3D.Encoding) throws {
        let lights = Q3LightGroup()
        let spot = Q3Light(.spot(location: Q3Point3D(0, 5, 0), direction: Q3Vector3D(0, -1, 0), hotAngle: 0.2, outerAngle: 0.4,
                                 fallOff: .cosine, attenuation: .inverseDistance, castsShadows: false),
                           data: Q3LightData(isOn: true, brightness: 0.8, color: Q3ColorRGB(1, 0.5, 0)))
        _ = try lights.add(spot)
        _ = try lights.add(Q3Light(.ambient, data: Q3LightData(brightness: 0.1)))
        let camera = Q3Camera(data: Q3CameraData(placement: Q3CameraPlacement(cameraLocation: Q3Point3D(0, 0, 8)),
                                                 range: Q3CameraRange(hither: 0.5, yon: 50)),
                              projection: .viewAngleAspect(fov: 0.9, aspectRatioXToY: 1.5))
        let texture = Q3TextureShader(texture: Q3PixmapTexture(Q3StoragePixmap(image: [1, 2, 3, 4, 5, 6, 7, 8], width: 2, height: 2,
                                                                                rowBytes: 4, pixelType: .rgb16)))
        texture.uBoundary = .clamp
        texture.uvTransform = Q3Matrix3x3.scale(Q3Point2D(2, 2))
        let set = Q3AttributeSet([.surfaceShader(texture), .highlightState(true)])
        let styles: [Q3SharedObject] = [
            Q3Style(.subdivision(Q3SubdivisionStyle(method: .constant, c1: 8, c2: 4))), Q3Style(.fill(.edges)),
            Q3Style(.orientation(.clockwise)), Q3Style(.highlight(Q3AttributeSet([.diffuseColor(Q3ColorRGB(1, 1, 0))]))),
            Q3Style(.fog(Q3FogStyle(isOn: true, mode: .exponential, density: 0.25))),
            Q3Transform(.quaternion(Q3Quaternion(w: 1, x: 0, y: 0, z: 0))), Q3Transform(.reset),
        ]

        let read = try roundTrip([lights, camera, set] + styles, encoding)
        try #require(read.count == 3 + styles.count)
        let readLights = try #require(read[0] as? Q3LightGroup)
        #expect(readLights.lights.map(\.kind) == [spot.kind, .ambient])
        #expect(readLights.lights.first?.data == spot.data)
        let readCamera = try #require(read[1] as? Q3Camera)
        #expect(readCamera.data == camera.data && readCamera.projection == camera.projection)
        let readSet = try #require(read[2] as? Q3AttributeSet)
        if case .highlightState(let on) = readSet[.highlightState] { #expect(on) } else { Issue.record("No highlight state") }
        guard case .surfaceShader(let shader) = readSet[.surfaceShader] else { Issue.record("No shader"); return }
        let readTexture = try #require(shader as? Q3TextureShader)
        #expect(readTexture.uBoundary == Q3ShaderUVBoundary.clamp && readTexture.vBoundary == Q3ShaderUVBoundary.wrap)
        #expect(readTexture.uvTransform == texture.uvTransform)
        #expect((readTexture.texture as? Q3PixmapTexture)?.pixmap == (texture.texture as? Q3PixmapTexture)?.pixmap)
        for (original, copy) in zip(styles, read.dropFirst(3)) { #expect(original.leafType == copy.leafType) }
        if case .highlight(let highlight) = (read[6] as? Q3Style)?.value {
            #expect(highlight?.diffuseColor == Q3ColorRGB(1, 1, 0))
        } else {
            Issue.record("No highlight set")
        }
        if case .fog(let fog) = (read[7] as? Q3Style)?.value {
            #expect(fog.isOn && fog.mode == .exponential && fog.density == 0.25)
        } else {
            Issue.record("No fog")
        }
    }

    /// A text file as another writer would make it, with names and a nested container.
    @Test(arguments: encodings) func trimmedPatches(_ encoding: Metafile3D.Encoding) throws {
        let loop = [
            Q3NURBPatchTrimCurve(order: 2, controlPoints: [Q3RationalPoint3D(0.25, 0.25, 1), Q3RationalPoint3D(0.75, 0.25, 1)], knots: [0, 0, 1, 1]),
            Q3NURBPatchTrimCurve(order: 3, controlPoints: [Q3RationalPoint3D(0.75, 0.25, 1), Q3RationalPoint3D(0.5, 0.5, 0.5),
                                                           Q3RationalPoint3D(0.25, 0.25, 1)], knots: [0, 0, 0, 1, 1, 1]),
        ]
        let data = Q3NURBPatchData(uOrder: 2, vOrder: 2, numRows: 2, numColumns: 2,
                                   controlPoints: [SIMD4(0, 0, 0, 1), SIMD4(1, 0, 0, 1), SIMD4(0, 1, 0, 1), SIMD4(1, 1, 0, 1)],
                                   uKnots: [0, 0, 1, 1], vKnots: [0, 0, 1, 1], trimLoops: [loop, loop])
        let read = try roundTrip([Q3NURBPatch(data)], encoding)
        let patch = try #require(read.first as? Q3NURBPatch)
        #expect(patch.data.trimLoops == data.trimLoops && patch.data.controlPoints == data.controlPoints)
    }

    @Test func readsTextAsWritten() throws {
        let text = """
        3DMetafile ( 1 6 Normal 0 )
        BeginGroup ( DisplayGroup ( ) )
            BackfacingStyle ( Flipped )
            Container (
                Triangle ( 0 0 0 1 0 0 0 1 0 )
                AttributeSet ( )
                Container (
                    VertexAttributeSetList ( 3 Exclude 2 0 2 )
                    Container ( AttributeSet ( ) DiffuseColor ( 1 0 0 ) )
                )
            )
        EndGroup ( )
        """
        let read = try Q3Metafile.read(Array(text.utf8))
        let group = try #require(read.first as? Q3DisplayGroup)
        #expect(group.objects.count == 2)
        let triangle = try #require(group.objects.last as? Q3Triangle)
        #expect(triangle.data.vertices[1].attributeSet?.diffuseColor == Q3ColorRGB(1, 0, 0))
        #expect(triangle.data.vertices[0].attributeSet == nil && triangle.attributeSet != nil)
    }
}
