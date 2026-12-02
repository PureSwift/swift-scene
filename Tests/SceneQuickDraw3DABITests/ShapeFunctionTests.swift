import CQuickDraw3D
import Testing
@testable import SceneQuickDraw3D
import SceneQuickDraw3DABI

/// Attribute sets, styles, transforms, shaders and geometry through their C functions, with the C data a game
/// passes and gets back.
@Suite struct ShapeFunctionTests {

    private let diffuse = kQ3AttributeTypeDiffuseColor.rawValue
    private let surfaceUV = kQ3AttributeTypeSurfaceUV.rawValue
    private let surfaceShader = kQ3AttributeTypeSurfaceShader.rawValue
    private let normal = kQ3AttributeTypeNormal.rawValue

    // MARK: Attribute sets

    @Test func attributeSetsHoldTheirAttributesAsCData() throws {
        let set = try #require(Q3AttributeSet_New())
        defer { _ = Q3Object_Dispose(set) }
        var red = TQ3ColorRGB(r: 1, g: 0, b: 0)
        var uv = TQ3Param2D(u: 0.25, v: 0.75)
        #expect(Q3AttributeSet_Add(set, diffuse, &red) == kQ3Success)
        #expect(Q3AttributeSet_Add(set, surfaceUV, &uv) == kQ3Success)
        #expect(Q3AttributeSet_Contains(set, diffuse) == kQ3True)
        #expect(Q3AttributeSet_Contains(set, normal) == kQ3False)

        var color = TQ3ColorRGB()
        #expect(Q3AttributeSet_Get(set, diffuse, &color) == kQ3Success && color.r == 1 && color.g == 0)

        // The walk goes by type number, and ends with none.
        var type = kQ3AttributeTypeNone.rawValue
        var types: [TQ3AttributeType] = []
        repeat {
            #expect(Q3AttributeSet_GetNextAttributeType(set, &type) == kQ3Success)
            if type != kQ3AttributeTypeNone.rawValue { types.append(type) }
        } while type != kQ3AttributeTypeNone.rawValue
        #expect(types == [surfaceUV, diffuse])

        #expect(Q3AttributeSet_Clear(set, diffuse) == kQ3Success && Q3AttributeSet_Contains(set, diffuse) == kQ3False)
        #expect(Q3AttributeSet_Empty(set) == kQ3Success && Q3AttributeSet_Contains(set, surfaceUV) == kQ3False)
    }

    /// A surface shader in a set holds a reference, and `Get` hands out another, as Bugdom's fences rely on.
    @Test func aSurfaceShaderAttributeIsReferenced() throws {
        let set = try #require(Q3AttributeSet_New())
        defer { _ = Q3Object_Dispose(set) }
        let storage = try memoryStorage([0, 0, 0, 255])
        var description = try mipmap(over: storage, width: 1, height: 1)
        let texture = try #require(Q3MipmapTexture_New(&description))
        _ = Q3Object_Dispose(storage)
        let shader = try #require(Q3TextureShader_New(texture))
        _ = Q3Object_Dispose(texture)
        var added: TQ3ShaderObject? = shader
        #expect(Q3AttributeSet_Add(set, surfaceShader, &added) == kQ3Success)
        #expect(Q3Shared_IsReferenced(shader) == kQ3True)
        _ = Q3Object_Dispose(shader)

        var got: TQ3ShaderObject?
        #expect(Q3AttributeSet_Get(set, surfaceShader, &got) == kQ3Success && got == shader)
        #expect(Q3Shared_IsReferenced(shader) == kQ3True)
        _ = Q3Object_Dispose(try #require(got))

        var held: TQ3TextureObject?
        #expect(Q3TextureShader_GetTexture(shader, &held) == kQ3Success && held == texture)
        #expect(Q3Texture_GetType(try #require(held)) == kQ3TextureTypeMipmap)
        _ = Q3Object_Dispose(try #require(held))
    }

    @Test func anUnknownAttributeTypeIsAnError() throws {
        try Q3ErrorManager.withOwnState {
            let set = try #require(Q3AttributeSet_New())
            defer { _ = Q3Object_Dispose(set) }
            var value: Float = 1
            #expect(Q3AttributeSet_Add(set, 99, &value) == kQ3Failure)
            #expect(Q3Error_Get(nil) == kQ3ErrorAttributeInvalidType)
            #expect(Q3AttributeSet_Get(set, normal, &value) == kQ3Failure)
            #expect(Q3Error_Get(nil) == kQ3ErrorAttributeNotContained)
        }
    }

    /// The C API is QuickDraw 3D 1.6's: the values and functions Quesa added, which its headers still name, are refused.
    @Test func quesasAdditionsAreRefused() throws {
        try Q3ErrorManager.withOwnState {
            let set = try #require(Q3AttributeSet_New())
            defer { _ = Q3Object_Dispose(set) }
            var glow = TQ3ColorRGB(r: 1, g: 1, b: 1)
            #expect(Q3AttributeSet_Add(set, kQ3AttributeTypeEmissiveColor.rawValue, &glow) == kQ3Failure)
            #expect(Q3Error_Get(nil) == kQ3ErrorAttributeInvalidType)

            #expect(Q3BackfacingStyle_New(kQ3BackfacingStyleRemoveFront) == nil)
            #expect(Q3Error_Get(nil) == kQ3ErrorParameterOutOfRange)
            // Quesa's full-screen mask, which the headers leave out.
            var antiAlias = TQ3AntiAliasStyleData(state: kQ3On, mode: 4, quality: 1)
            #expect(Q3AntiAliasStyle_New(&antiAlias) == nil)
            #expect(Q3Error_Get(nil) == kQ3ErrorParameterOutOfRange)

            let shader = try #require(Q3PhongIllumination_New())
            defer { _ = Q3Object_Dispose(shader) }
            #expect(Q3Shader_SetUBoundary(shader, kQ3ShaderUVBoundaryMirrorRepeat) == kQ3Failure)
            #expect(Q3Error_Get(nil) == kQ3ErrorParameterOutOfRange)

            #expect(Q3Point_New(nil) == nil && Q3Error_Get(nil) == kQ3ErrorNULLParameter)
            #expect(Q3NondirectionalIllumination_New() == nil && Q3Error_Get(nil) == kQ3ErrorUnimplemented)
        }
    }

    // MARK: Styles and transforms

    @Test func stylesAreReadAndChangedByType() throws {
        let style = try #require(Q3BackfacingStyle_New(kQ3BackfacingStyleRemove))
        defer { _ = Q3Object_Dispose(style) }
        #expect(Q3Shape_GetType(style) == kQ3ShapeTypeStyle)
        #expect(Q3Style_GetType(style) == kQ3StyleTypeBackfacing)
        var backfacing = kQ3BackfacingStyleBoth
        #expect(Q3BackfacingStyle_Get(style, &backfacing) == kQ3Success && backfacing == kQ3BackfacingStyleRemove)
        #expect(Q3BackfacingStyle_Set(style, kQ3BackfacingStyleFlip) == kQ3Success)
        #expect(Q3BackfacingStyle_Get(style, &backfacing) == kQ3Success && backfacing == kQ3BackfacingStyleFlip)

        var fog = TQ3FogStyleData(state: kQ3On, mode: kQ3FogModeExponential, fogStart: 2, fogEnd: 9, density: 0.25,
                                  color: TQ3ColorARGB(a: 1, r: 0.5, g: 0.5, b: 1))
        let fogStyle = try #require(Q3FogStyle_New(&fog))
        defer { _ = Q3Object_Dispose(fogStyle) }
        var read = TQ3FogStyleData()
        #expect(Q3FogStyle_GetData(fogStyle, &read) == kQ3Success)
        #expect(read.state == kQ3On && read.mode == kQ3FogModeExponential && read.fogEnd == 9 && read.color.b == 1)

        try Q3ErrorManager.withOwnState {
            var fill = kQ3FillStyleFilled
            #expect(Q3FillStyle_Get(style, &fill) == kQ3Failure)
            #expect(Q3Error_Get(nil) == kQ3ErrorInvalidObjectType)
        }
    }

    @Test func transformsGiveTheirMatrices() throws {
        var offset = TQ3Vector3D(x: 1, y: 2, z: 3)
        let translate = try #require(Q3TranslateTransform_New(&offset))
        defer { _ = Q3Object_Dispose(translate) }
        #expect(Q3Transform_GetType(translate) == kQ3TransformTypeTranslate)
        var matrix = TQ3Matrix4x4()
        let result = Q3Transform_GetMatrix(translate, &matrix)
        #expect(result.pointee.value.3.0 == 1 && matrix.value.3.1 == 2 && matrix.value.3.2 == 3)

        var rotation = TQ3RotateAboutPointTransformData(axis: kQ3AxisZ, radians: 1, about: TQ3Point3D(x: 1, y: 0, z: 0))
        let rotate = try #require(Q3RotateAboutPointTransform_New(&rotation))
        defer { _ = Q3Object_Dispose(rotate) }
        #expect(Q3RotateAboutPointTransform_SetAngle(rotate, 2) == kQ3Success)
        var data = TQ3RotateAboutPointTransformData()
        #expect(Q3RotateAboutPointTransform_GetData(rotate, &data) == kQ3Success)
        #expect(data.radians == 2 && data.axis == kQ3AxisZ && data.about.x == 1)
    }

    // MARK: Textures

    /// A mipmap texture reads its storage, so changing the storage's buffer changes the texture, as Bugdom's terrain
    /// does: it gets the texture's storage, writes its pixels and disposes of it.
    @Test func aMipmapTextureReadsItsStorage() throws {
        var pixels: [UInt8] = [0x00, 0x00, 0x00, 0x00, 0x7F, 0xFF, 0x7F, 0xFF]
        try pixels.withUnsafeMutableBufferPointer { buffer in
            let storage = try #require(Q3MemoryStorage_NewBuffer(buffer.baseAddress, 8, 8))
            var description = try mipmap(over: storage, width: 2, height: 1, pixelType: kQ3PixelTypeRGB16, rowBytes: 4)
            let handle = try #require(Q3MipmapTexture_New(&description))
            _ = Q3Object_Dispose(storage)
            defer { _ = Q3Object_Dispose(handle) }

            var width: TQ3Uns32 = 0
            #expect(Q3Texture_GetWidth(handle, &width) == kQ3Success && width == 2)
            let texture = try #require(Unmanaged<Q3Object>.fromOpaque(UnsafeRawPointer(handle)).takeUnretainedValue()
                as? Q3MipmapTexture)
            let edit = texture.imageEditIndex

            var got = TQ3Mipmap(image: storage, useMipmapping: kQ3False, pixelType: kQ3PixelTypeRGB32,
                                bitOrder: kQ3EndianBig, byteOrder: kQ3EndianBig, reserved: 0, mipmaps: description.mipmaps)
            #expect(Q3MipmapTexture_GetMipmap(handle, &got) == kQ3Success)
            #expect(got.image == storage && got.pixelType == kQ3PixelTypeRGB16 && got.mipmaps.0.rowBytes == 4)
            let address = UnsafeMutablePointer<UnsafeMutablePointer<UInt8>>.allocate(capacity: 1)
            defer { address.deallocate() }
            var valid: TQ3Uns32 = 0, size: TQ3Uns32 = 0
            #expect(Q3MemoryStorage_GetBuffer(got.image, address, &valid, &size) == kQ3Success)
            address.pointee[0] = 0x7C
            #expect(Q3MemoryStorage_SetBuffer(got.image, address.pointee, valid, size) == kQ3Success)
            _ = Q3Object_Dispose(got.image)

            #expect(buffer[0] == 0x7C && texture.image[0] == 0x7C)
            #expect(texture.imageEditIndex != edit)
        }
    }

    // MARK: Geometry

    @Test func triMeshDataRoundTrips() throws {
        let meshSet = try #require(Q3AttributeSet_New())
        var points = [TQ3Point3D(x: 0, y: 0, z: 0), TQ3Point3D(x: 1, y: 0, z: 0), TQ3Point3D(x: 1, y: 1, z: 0),
                      TQ3Point3D(x: 0, y: 1, z: 0)]
        var triangles = [TQ3TriMeshTriangleData(pointIndices: (0, 1, 2)), TQ3TriMeshTriangleData(pointIndices: (0, 2, 3))]
        var uvs = [TQ3Param2D(u: 0, v: 0), TQ3Param2D(u: 1, v: 0), TQ3Param2D(u: 1, v: 1), TQ3Param2D(u: 0, v: 1)]
        var normals = [TQ3Vector3D(x: 0, y: 0, z: 1), TQ3Vector3D(x: 0, y: 0, z: -1)]
        var used: [CChar] = [1, 0]
        let mesh = try points.withUnsafeMutableBufferPointer { points in
            try triangles.withUnsafeMutableBufferPointer { triangles in
                try uvs.withUnsafeMutableBytes { uvs in
                    try normals.withUnsafeMutableBytes { normals in
                        try used.withUnsafeMutableBufferPointer { used in
                            var arrays = [TQ3TriMeshAttributeData(attributeType: surfaceUV, data: uvs.baseAddress,
                                                                  attributeUseArray: nil),
                                          TQ3TriMeshAttributeData(attributeType: normal, data: normals.baseAddress,
                                                                  attributeUseArray: used.baseAddress)]
                            return try arrays.withUnsafeMutableBufferPointer { arrays in
                                var data = TQ3TriMeshData(
                                    triMeshAttributeSet: meshSet, numTriangles: 2, triangles: triangles.baseAddress!,
                                    numTriangleAttributeTypes: 1, triangleAttributeTypes: arrays.baseAddress! + 1,
                                    numEdges: 0, edges: nil, numEdgeAttributeTypes: 0, edgeAttributeTypes: nil,
                                    numPoints: 4, points: points.baseAddress,
                                    numVertexAttributeTypes: 1, vertexAttributeTypes: arrays.baseAddress,
                                    bBox: TQ3BoundingBox(min: TQ3Point3D(), max: TQ3Point3D(), isEmpty: kQ3True))
                                return try #require(Q3TriMesh_New(&data))
                            }
                        }
                    }
                }
            }
        }
        defer { _ = Q3Object_Dispose(mesh) }
        _ = Q3Object_Dispose(meshSet)
        #expect(Q3Geometry_GetType(mesh) == kQ3GeometryTypeTriMesh)

        var data = try #require(getTriMeshData(mesh))
        #expect(data.numPoints == 4 && data.numTriangles == 2 && data.triangles[1].pointIndices.2 == 3)
        #expect(data.triMeshAttributeSet == meshSet && data.bBox.isEmpty == kQ3False && data.bBox.max.y == 1)
        let vertexArray = try #require(data.vertexAttributeTypes).pointee
        #expect(vertexArray.attributeType == surfaceUV && vertexArray.attributeUseArray == nil)
        #expect(try #require(vertexArray.data).load(fromByteOffset: 2 * 8, as: TQ3Param2D.self).u == 1)
        let faceArray = try #require(data.triangleAttributeTypes).pointee
        #expect(faceArray.attributeUseArray?[0] == 1 && faceArray.attributeUseArray?[1] == 0)

        // Change a point in the copy and set it back, as Bugdom bends its meshes.
        try #require(data.points)[2].z = 5
        #expect(Q3TriMesh_SetData(mesh, &data) == kQ3Success)
        #expect(Q3TriMesh_EmptyData(&data) == kQ3Success)
        #expect(data.numPoints == 0 && data.points == nil && data.triMeshAttributeSet == nil)

        var changed = try #require(getTriMeshData(mesh))
        #expect(changed.points?[2].z == 5)
        #expect(Q3TriMesh_EmptyData(&changed) == kQ3Success)
    }

    @Test func polygonDataCarriesVertexAttributeSets() throws {
        let corner = try #require(Q3AttributeSet_New())
        var vertices = [TQ3Vertex3D(point: TQ3Point3D(x: 0, y: 0, z: 0), attributeSet: corner),
                        TQ3Vertex3D(point: TQ3Point3D(x: 1, y: 0, z: 0), attributeSet: nil),
                        TQ3Vertex3D(point: TQ3Point3D(x: 0, y: 1, z: 0), attributeSet: nil)]
        let polygon = try vertices.withUnsafeMutableBufferPointer { vertices in
            var data = TQ3PolygonData(numVertices: 3, vertices: vertices.baseAddress!, polygonAttributeSet: nil)
            return try #require(Q3Polygon_New(&data))
        }
        defer { _ = Q3Object_Dispose(polygon) }
        _ = Q3Object_Dispose(corner)
        #expect(Q3Shared_IsReferenced(corner) == kQ3False)

        var data = TQ3PolygonData(numVertices: 0, vertices: UnsafeMutablePointer(bitPattern: 1)!, polygonAttributeSet: nil)
        #expect(Q3Polygon_GetData(polygon, &data) == kQ3Success)
        #expect(data.numVertices == 3 && data.vertices[0].attributeSet == corner && data.vertices[1].attributeSet == nil)
        #expect(Q3Shared_IsReferenced(corner) == kQ3True)
        #expect(Q3Polygon_EmptyData(&data) == kQ3Success && data.numVertices == 0)
        #expect(Q3Shared_IsReferenced(corner) == kQ3False)

        var point = TQ3Point3D(x: 2, y: 2, z: 2)
        #expect(Q3Polygon_SetVertexPosition(polygon, 1, &point) == kQ3Success)
        var read = TQ3Point3D()
        #expect(Q3Polygon_GetVertexPosition(polygon, 1, &read) == kQ3Success && read.x == 2)
        try Q3ErrorManager.withOwnState {
            #expect(Q3Polygon_GetVertexPosition(polygon, 3, &read) == kQ3Failure)
            #expect(Q3Error_Get(nil) == kQ3ErrorParameterOutOfRange)
        }
    }

    /// Immediate-mode submits draw what they're given, under the state submitted before them.
    @Test func immediateSubmitsAreMeasured() throws {
        let view = Q3View()
        let handle = OpaquePointer(Unmanaged.passRetained(view).toOpaque())
        defer { Unmanaged<Q3View>.fromOpaque(UnsafeRawPointer(handle)).release() }
        try view.startBoundingBox()

        var offset = TQ3Vector3D(x: 10, y: 0, z: 0)
        #expect(Q3TranslateTransform_Submit(&offset, handle) == kQ3Success)
        var white = TQ3ColorRGB(r: 1, g: 1, b: 1)
        #expect(Q3Attribute_Submit(kQ3AttributeTypeTransparencyColor.rawValue, &white, handle) == kQ3Success)
        var triangle = TQ3TriangleData(vertices: (TQ3Vertex3D(point: TQ3Point3D(x: 0, y: 0, z: 0), attributeSet: nil),
                                                  TQ3Vertex3D(point: TQ3Point3D(x: 1, y: 0, z: 0), attributeSet: nil),
                                                  TQ3Vertex3D(point: TQ3Point3D(x: 0, y: 1, z: 0), attributeSet: nil)),
                                       triangleAttributeSet: nil)
        #expect(Q3Triangle_Submit(&triangle, handle) == kQ3Success)
        #expect(Q3ResetTransform_Submit(handle) == kQ3Success)
        var line = TQ3LineData(vertices: (TQ3Vertex3D(point: TQ3Point3D(x: 0, y: 0, z: -2), attributeSet: nil),
                                          TQ3Vertex3D(point: TQ3Point3D(x: 0, y: 0, z: 0), attributeSet: nil)),
                               lineAttributeSet: nil)
        #expect(Q3Line_Submit(&line, handle) == kQ3Success)

        let bounds = try #require(try view.endBoundingBox())
        #expect(bounds.min.x == 0 && bounds.max.x == 11 && bounds.min.z == -2)
    }

    // MARK: Helpers

    private func memoryStorage(_ bytes: [UInt8]) throws -> TQ3StorageObject {
        try bytes.withUnsafeBufferPointer { try #require(Q3MemoryStorage_New($0.baseAddress, TQ3Uns32($0.count))) }
    }

    /// A `TQ3Mipmap` of one image, without mipmapping.
    private func mipmap(over storage: TQ3StorageObject, width: TQ3Uns32, height: TQ3Uns32,
                        pixelType: TQ3PixelType = kQ3PixelTypeARGB32, rowBytes: TQ3Uns32? = nil) throws -> TQ3Mipmap {
        var data = TQ3Mipmap(image: storage, useMipmapping: kQ3False, pixelType: pixelType, bitOrder: kQ3EndianBig,
                             byteOrder: kQ3EndianBig, reserved: 0, mipmaps: emptyMipmaps())
        data.mipmaps.0 = TQ3MipmapImage(width: width, height: height, rowBytes: rowBytes ?? width * 4, offset: 0)
        return data
    }

    private func emptyMipmaps() -> (TQ3MipmapImage, TQ3MipmapImage, TQ3MipmapImage, TQ3MipmapImage, TQ3MipmapImage,
                                    TQ3MipmapImage, TQ3MipmapImage, TQ3MipmapImage, TQ3MipmapImage, TQ3MipmapImage,
                                    TQ3MipmapImage, TQ3MipmapImage, TQ3MipmapImage, TQ3MipmapImage, TQ3MipmapImage,
                                    TQ3MipmapImage, TQ3MipmapImage, TQ3MipmapImage, TQ3MipmapImage, TQ3MipmapImage,
                                    TQ3MipmapImage, TQ3MipmapImage, TQ3MipmapImage, TQ3MipmapImage, TQ3MipmapImage,
                                    TQ3MipmapImage, TQ3MipmapImage, TQ3MipmapImage, TQ3MipmapImage, TQ3MipmapImage,
                                    TQ3MipmapImage, TQ3MipmapImage) {
        let e = TQ3MipmapImage()
        return (e, e, e, e, e, e, e, e, e, e, e, e, e, e, e, e, e, e, e, e, e, e, e, e, e, e, e, e, e, e, e, e)
    }

    /// `Q3TriMesh_GetData` into a struct whose never-NULL field starts as a placeholder, as C's would be garbage.
    private func getTriMeshData(_ mesh: TQ3GeometryObject) -> TQ3TriMeshData? {
        var data = TQ3TriMeshData(
            triMeshAttributeSet: nil, numTriangles: 0, triangles: UnsafeMutablePointer(bitPattern: 1)!,
            numTriangleAttributeTypes: 0, triangleAttributeTypes: nil, numEdges: 0, edges: nil, numEdgeAttributeTypes: 0,
            edgeAttributeTypes: nil, numPoints: 0, points: nil, numVertexAttributeTypes: 0, vertexAttributeTypes: nil,
            bBox: TQ3BoundingBox())
        return Q3TriMesh_GetData(mesh, &data) == kQ3Success ? data : nil
    }
}
