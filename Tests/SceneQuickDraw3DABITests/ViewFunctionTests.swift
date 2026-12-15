import CQuickDraw3D
import Testing
@testable import SceneQuickDraw3D
import SceneQuickDraw3DABI

/// Cameras, lights, draw contexts, renderers, views and picks through their C functions, as a game sets up a
/// view, renders, measures and picks.
@Suite struct ViewFunctionTests {

    private let width: TQ3Uns32 = 64, height: TQ3Uns32 = 48

    // MARK: Cameras and lights

    @Test func aViewAngleCameraKeepsItsData() throws {
        var data = cameraData()
        let camera = try #require(Q3ViewAngleAspectCamera_New(&data))
        defer { _ = Q3Object_Dispose(camera) }
        #expect(Q3Camera_GetType(camera) == kQ3CameraTypeViewAngleAspect)

        #expect(Q3ViewAngleAspectCamera_SetAspectRatio(camera, 2) == kQ3Success)
        var read = TQ3ViewAngleAspectCameraData()
        #expect(Q3ViewAngleAspectCamera_GetData(camera, &read) == kQ3Success)
        #expect(read.aspectRatioXToY == 2 && read.fov == data.fov)
        #expect(read.cameraData.placement.cameraLocation.z == 5 && read.cameraData.range.yon == 100)

        // The camera looks down -z from z = 5: the origin is 5 in front of it.
        var worldToView = TQ3Matrix4x4()
        #expect(Q3Camera_GetWorldToView(camera, &worldToView) == kQ3Success)
        #expect(worldToView.value.3.2 == -5)

        // Another kind's functions refuse it.
        var left: Float = 0
        #expect(Q3OrthographicCamera_GetLeft(camera, &left) == kQ3Failure)
    }

    @Test func lightsKeepTheirData() throws {
        var data = TQ3PointLightData(lightData: TQ3LightData(isOn: kQ3True, brightness: 0.5, color: TQ3ColorRGB(r: 1, g: 0.5, b: 0)),
                                     castsShadows: kQ3False, attenuation: kQ3AttenuationTypeInverseDistance,
                                     location: TQ3Point3D(x: 1, y: 2, z: 3))
        let light = try #require(Q3PointLight_New(&data))
        defer { _ = Q3Object_Dispose(light) }
        #expect(Q3Light_GetType(light) == kQ3LightTypePoint)
        #expect(Q3Light_SetBrightness(light, 0.75) == kQ3Success)

        var read = TQ3PointLightData()
        #expect(Q3PointLight_GetData(light, &read) == kQ3Success)
        #expect(read.lightData.brightness == 0.75 && read.lightData.color.g == 0.5)
        #expect(read.attenuation == kQ3AttenuationTypeInverseDistance && read.location.z == 3)
    }

    @Test func quesasSpotFallOffIsRefused() throws {
        try Q3ErrorManager.withOwnState {
            var data = TQ3SpotLightData(lightData: TQ3LightData(isOn: kQ3True, brightness: 1, color: TQ3ColorRGB(r: 1, g: 1, b: 1)),
                                        castsShadows: kQ3False, attenuation: kQ3AttenuationTypeNone,
                                        location: TQ3Point3D(), direction: TQ3Vector3D(x: 0, y: 0, z: -1),
                                        hotAngle: 0.2, outerAngle: 0.4, fallOff: kQ3FallOffTypeSmoothCubic)
            #expect(Q3SpotLight_New(&data) == nil)
            #expect(Q3Error_Get(nil) == kQ3ErrorParameterOutOfRange)
        }
    }

    // MARK: Draw contexts and renderers

    @Test func aPixmapDrawContextKeepsItsPaneApartFromItsState() throws {
        var pixels = [UInt8](repeating: 0, count: Int(width * height * 4))
        try pixels.withUnsafeMutableBytes { bytes in
            let context = try #require(pixmapContext(over: bytes.baseAddress!))
            defer { _ = Q3Object_Dispose(context) }
            #expect(Q3DrawContext_GetType(context) == kQ3DrawContextTypePixmap)

            // Set, the pane is kept but the whole pixmap is drawn until its state is on.
            var pane = TQ3Area(min: TQ3Point2D(x: 8, y: 8), max: TQ3Point2D(x: 40, y: 24))
            #expect(Q3DrawContext_SetPane(context, &pane) == kQ3Success)
            var read = TQ3Area()
            #expect(Q3DrawContext_GetPane(context, &read) == kQ3Success && read.max.x == 64 && read.max.y == 48)
            #expect(Q3DrawContext_SetPaneState(context, kQ3True) == kQ3Success)
            #expect(Q3DrawContext_GetPane(context, &read) == kQ3Success && read.min.x == 8 && read.max.y == 24)

            var color = TQ3ColorARGB(a: 1, r: 0, g: 0.5, b: 1)
            #expect(Q3DrawContext_SetClearImageColor(context, &color) == kQ3Success)
            var data = TQ3DrawContextData()
            #expect(Q3DrawContext_GetData(context, &data) == kQ3Success)
            #expect(data.clearImageColor.g == 0.5 && data.paneState == kQ3True && data.maskState == kQ3False)

            var other: UInt8 = 0
            var pixmap = TQ3Pixmap(image: &other, width: 0, height: 0, rowBytes: 0, pixelSize: 0, pixelType: kQ3PixelTypeRGB32,
                                   bitOrder: kQ3EndianLittle, byteOrder: kQ3EndianLittle)
            #expect(Q3PixmapDrawContext_GetPixmap(context, &pixmap) == kQ3Success)
            #expect(pixmap.width == width && pixmap.image == bytes.baseAddress)

            // A pixel type QuickDraw 3D doesn't have is refused, and the pixmap kept.
            try Q3ErrorManager.withOwnState {
                var unknown = pixmap
                unknown.pixelType = TQ3PixelType(rawValue: 9)
                #expect(Q3PixmapDrawContext_SetPixmap(context, &unknown) == kQ3Failure)
                #expect(Q3Error_Get(nil) == kQ3ErrorParameterOutOfRange)
                #expect(Q3PixmapDrawContext_GetPixmap(context, &pixmap) == kQ3Success && pixmap.pixelType == kQ3PixelTypeARGB32)
            }
        }
    }

    @Test func aDrawContextKeepsItsMask() throws {
        var pixels = [UInt8](repeating: 0, count: Int(width * height * 4))
        try pixels.withUnsafeMutableBytes { bytes in
            let context = try #require(pixmapContext(over: bytes.baseAddress!))
            defer { _ = Q3Object_Dispose(context) }
            // No mask yet: an empty bitmap, and the state off.
            var mask = TQ3Bitmap(image: nil, width: 9, height: 9, rowBytes: 9, bitOrder: kQ3EndianBig)
            var state = kQ3True
            #expect(Q3DrawContext_GetMask(context, &mask) == kQ3Success && mask.image == nil && mask.width == 0)
            #expect(Q3DrawContext_GetMaskState(context, &state) == kQ3Success && state == kQ3False)

            var image: [UInt8] = [0b1010_0000, 0b0101_0000]
            try image.withUnsafeMutableBufferPointer { image in
                var given = TQ3Bitmap(image: image.baseAddress, width: 4, height: 2, rowBytes: 1, bitOrder: kQ3EndianBig)
                #expect(Q3DrawContext_SetMask(context, &given) == kQ3Success)
                #expect(Q3DrawContext_SetMaskState(context, kQ3True) == kQ3Success)
                // A copy was kept.
                image[0] = 0
            }
            #expect(Q3DrawContext_GetMaskState(context, &state) == kQ3Success && state == kQ3True)
            #expect(Q3DrawContext_GetMask(context, &mask) == kQ3Success && mask.width == 4 && mask.height == 2)
            #expect(mask.image?[0] == 0b1010_0000 && mask.image?[1] == 0b0101_0000)
            #expect(Q3Bitmap_Empty(&mask) == kQ3Success && mask.image == nil)

            // The data carries it, its image the context's own, and sets it back.
            var data = TQ3DrawContextData()
            #expect(Q3DrawContext_GetData(context, &data) == kQ3Success)
            #expect(data.maskState == kQ3True && data.mask.width == 4 && data.mask.image?[1] == 0b0101_0000)
            data.mask.image?[1] = 0b1111_0000
            #expect(Q3DrawContext_SetData(context, &data) == kQ3Success)
            #expect(Q3DrawContext_GetMask(context, &mask) == kQ3Success && mask.image?[1] == 0b1111_0000)
            #expect(Q3Bitmap_Empty(&mask) == kQ3Success)
        }
    }

    @Test func aRendererHasNoRAVEDrawContexts() throws {
        let renderer = try #require(Q3Renderer_NewFromType(kQ3RendererTypeInteractive))
        defer { _ = Q3Object_Dispose(renderer) }
        let contexts = UnsafeMutablePointer<OpaquePointer>.allocate(capacity: 1)
        let engines = UnsafeMutablePointer<OpaquePointer>.allocate(capacity: 1)
        defer { contexts.deallocate(); engines.deallocate() }
        var count: TQ3Uns32 = 9
        let status = Q3InteractiveRenderer_GetRAVEDrawContexts(renderer, contexts, engines, &count, { _ in })
        #expect(status == kQ3Success && count == 0)
    }

    @Test func renderersAreMadeByQuickDraw3DsTypes() throws {
        try Q3ErrorManager.withOwnState {
            let renderer = try #require(Q3Renderer_NewFromType(kQ3RendererTypeInteractive))
            defer { _ = Q3Object_Dispose(renderer) }
            #expect(Q3Renderer_GetType(renderer) == kQ3RendererTypeInteractive)
            #expect(Q3Renderer_IsInteractive(renderer) == kQ3True)
            #expect(Q3Renderer_HasModalConfigure(renderer) == kQ3False)

            // The settings a game makes are kept, though nothing draws with RAVE. Textures start with the best filter.
            var filter = kQATextureFilter_Fast
            #expect(Q3InteractiveRenderer_GetRAVETextureFilter(renderer, &filter) == kQ3Success && filter == kQATextureFilter_Best)
            #expect(Q3InteractiveRenderer_SetRAVEContextHints(renderer, 3) == kQ3Success)
            #expect(Q3InteractiveRenderer_SetRAVETextureFilter(renderer, kQATextureFilter_Mid) == kQ3Success)
            #expect(Q3InteractiveRenderer_SetDoubleBufferBypass(renderer, kQ3True) == kQ3Success)
            var hints: TQ3Uns32 = 0
            var bypass = kQ3False
            #expect(Q3InteractiveRenderer_GetRAVEContextHints(renderer, &hints) == kQ3Success && hints == 3)
            #expect(Q3InteractiveRenderer_GetRAVETextureFilter(renderer, &filter) == kQ3Success && filter == kQATextureFilter_Mid)
            #expect(Q3InteractiveRenderer_GetDoubleBufferBypass(renderer, &bypass) == kQ3Success && bypass == kQ3True)
            var count: TQ3Uns32 = 9
            #expect(Q3InteractiveRenderer_CountRAVEDrawContexts(renderer, &count) == kQ3Success && count == 0)

            // Configuration data comes back as it was set.
            var size: TQ3Uns32 = 9
            #expect(Q3Renderer_GetConfigurationData(renderer, nil, 0, &size) == kQ3Success && size == 0)
            var saved: [UInt8] = [1, 2, 3]
            #expect(Q3Renderer_SetConfigurationData(renderer, &saved, 3) == kQ3Success)
            #expect(Q3Renderer_GetConfigurationData(renderer, nil, 0, &size) == kQ3Success && size == 3)
            var small = [UInt8](repeating: 0, count: 2), back = [UInt8](repeating: 0, count: 4)
            #expect(Q3Renderer_GetConfigurationData(renderer, &small, 2, &size) == kQ3Failure)
            #expect(Q3Error_Get(nil) == kQ3ErrorParameterOutOfRange)
            #expect(Q3Renderer_GetConfigurationData(renderer, &back, 4, &size) == kQ3Success && size == 3)
            #expect(back == [1, 2, 3, 0])

            let generic = try #require(Q3Renderer_NewFromType(kQ3RendererTypeGeneric))
            defer { _ = Q3Object_Dispose(generic) }
            #expect(Q3Renderer_IsInteractive(generic) == kQ3False)

            // Quesa's renderer types are refused.
            #expect(Q3Renderer_NewFromType(kQ3RendererTypeOpenGL) == nil)
            #expect(Q3Error_Get(nil) == kQ3ErrorInvalidObjectType)
        }
    }

    // MARK: Views

    /// Drawing, which needs a display, is `PixmapDrawingTests`'.
    @Test func aViewMeasuresAndPicks() throws {
        var pixels = [UInt8](repeating: 0, count: Int(width * height * 4))
        try pixels.withUnsafeMutableBytes { bytes in
            let view = try #require(try makeView(over: bytes.baseAddress!))
            defer { _ = Q3Object_Dispose(view) }

            // A triangle across the origin, in a display group, as a game's model is.
            var data = TQ3TriangleData(vertices: (vertex(-1, -1), vertex(1, -1), vertex(0, 1)), triangleAttributeSet: nil)
            let triangle = try #require(Q3Triangle_New(&data))
            defer { _ = Q3Object_Dispose(triangle) }
            let group = try #require(Q3DisplayGroup_New())
            defer { _ = Q3Object_Dispose(group) }
            #expect(Q3Group_AddObject(group, triangle) != nil)

            // Measuring, with the matrices a game reads in a loop.
            var sphere = TQ3BoundingSphere()
            var matrix = TQ3Matrix4x4()
            #expect(Q3View_StartBoundingSphere(view, kQ3ComputeBoundsApproximate) == kQ3Success)
            #expect(Q3View_GetWorldToFrustumMatrixState(view, &matrix) == kQ3Success)
            #expect(Q3View_GetFrustumToWindowMatrixState(view, &matrix) == kQ3Success)
            #expect(Q3Object_Submit(group, view) == kQ3Success)
            #expect(Q3View_EndBoundingSphere(view, &sphere) == kQ3ViewStatusDone)
            #expect(sphere.isEmpty == kQ3False && sphere.origin.x == 0 && sphere.radius > 1)

            // Picking the middle of the window, which the triangle covers.
            var pickData = TQ3WindowPointPickData(
                data: TQ3PickData(sort: kQ3PickSortNearToFar,
                                  mask: kQ3PickDetailMaskPickID.rawValue | kQ3PickDetailMaskPath.rawValue
                                      | kQ3PickDetailMaskObject.rawValue | kQ3PickDetailMaskDistance.rawValue,
                                  numHitsToReturn: 0),
                point: TQ3Point2D(x: Float(width) / 2, y: Float(height) / 2), vertexTolerance: 2, edgeTolerance: 2)
            let pick = try #require(Q3WindowPointPick_New(&pickData))
            defer { _ = Q3Object_Dispose(pick) }
            #expect(Q3View_StartPicking(view, pick) == kQ3Success)
            #expect(Q3PickIDStyle_Submit(7, view) == kQ3Success)
            #expect(Q3Object_Submit(group, view) == kQ3Success)
            #expect(Q3View_EndPicking(view) == kQ3ViewStatusDone)

            var hits: TQ3Uns32 = 0
            #expect(Q3Pick_GetNumHits(pick, &hits) == kQ3Success && hits == 1)
            var id: TQ3Uns32 = 0
            #expect(Q3Pick_GetPickDetailData(pick, 0, kQ3PickDetailMaskPickID.rawValue, &id) == kQ3Success && id == 7)
            var distance: Float = 0
            #expect(Q3Pick_GetPickDetailData(pick, 0, kQ3PickDetailMaskDistance.rawValue, &distance) == kQ3Success)
            #expect(abs(distance - 5) < 0.001)

            var picked: TQ3Object?
            #expect(Q3Pick_GetPickDetailData(pick, 0, kQ3PickDetailMaskObject.rawValue, &picked) == kQ3Success)
            #expect(picked == triangle)
            _ = picked.map(Q3Object_Dispose)

            // The path names the group and the triangle's position in it.
            var path = TQ3HitPath()
            var first: TQ3GroupPosition?
            #expect(Q3Pick_GetPickDetailData(pick, 0, kQ3PickDetailMaskPath.rawValue, &path) == kQ3Success)
            #expect(Q3Group_GetFirstPosition(group, &first) == kQ3Success)
            #expect(path.rootGroup == group && path.depth == 1 && path.positions?[0] == first)
            #expect(Q3HitPath_EmptyData(&path) == kQ3Success && path.rootGroup == nil)

            // A detail it wasn't asked for, or a hit past the end, fails.
            var normal = TQ3Vector3D()
            #expect(Q3Pick_GetPickDetailData(pick, 0, kQ3PickDetailMaskNormal.rawValue, &normal) == kQ3Failure)
            #expect(Q3Pick_GetPickDetailData(pick, 1, kQ3PickDetailMaskPickID.rawValue, &id) == kQ3Failure)
            #expect(Q3Pick_EmptyHitList(pick) == kQ3Success && Q3Pick_GetNumHits(pick, &hits) == kQ3Success && hits == 0)
        }
    }

    @Test func viewStateIsReadOnlyWhileSubmitting() throws {
        try Q3ErrorManager.withOwnState {
            let view = try #require(Q3View_New())
            defer { _ = Q3Object_Dispose(view) }
            var backfacing = kQ3BackfacingStyleBoth
            #expect(Q3View_GetBackfacingStyleState(view, &backfacing) == kQ3Failure)
            #expect(Q3Error_Get(nil) == kQ3ErrorNone)

            #expect(Q3View_StartBoundingBox(view, kQ3ComputeBoundsExact) == kQ3Success)
            #expect(Q3BackfacingStyle_Submit(kQ3BackfacingStyleRemove, view) == kQ3Success)
            #expect(Q3View_GetBackfacingStyleState(view, &backfacing) == kQ3Success && backfacing == kQ3BackfacingStyleRemove)
            var box = TQ3BoundingBox()
            #expect(Q3View_EndBoundingBox(view, &box) == kQ3ViewStatusDone && box.isEmpty == kQ3True)
        }
    }

    @Test func aViewHandsOutReferences() throws {
        let view = try #require(Q3View_New())
        defer { _ = Q3Object_Dispose(view) }
        var renderer: TQ3RendererObject?
        #expect(Q3View_GetRenderer(view, &renderer) == kQ3Success && renderer == nil)
        #expect(Q3View_SetRendererByType(view, kQ3RendererTypeWireFrame) == kQ3Success)
        #expect(Q3View_GetRenderer(view, &renderer) == kQ3Success)
        let set = try #require(renderer)
        #expect(Q3Renderer_GetType(set) == kQ3RendererTypeWireFrame)
        // The view's and the caller's.
        #expect(Q3Shared_IsReferenced(set) == kQ3True)
        _ = Q3Object_Dispose(set)
        #expect(Q3View_SetRenderer(view, nil) == kQ3Success)
        #expect(Q3View_GetRenderer(view, &renderer) == kQ3Success && renderer == nil)
    }

    // MARK: Helpers

    private func cameraData() -> TQ3ViewAngleAspectCameraData {
        TQ3ViewAngleAspectCameraData(
            cameraData: TQ3CameraData(placement: TQ3CameraPlacement(cameraLocation: TQ3Point3D(x: 0, y: 0, z: 5),
                                                                    pointOfInterest: TQ3Point3D(),
                                                                    upVector: TQ3Vector3D(x: 0, y: 1, z: 0)),
                                      range: TQ3CameraRange(hither: 0.1, yon: 100),
                                      viewPort: TQ3CameraViewPort(origin: TQ3Point2D(x: -1, y: 1), width: 2, height: 2)),
            fov: 1, aspectRatioXToY: Float(width) / Float(height))
    }

    private func pixmapContext(over image: UnsafeMutableRawPointer) -> TQ3DrawContextObject? {
        var data = TQ3PixmapDrawContextData(
            drawContextData: TQ3DrawContextData(clearImageMethod: kQ3ClearMethodWithColor,
                                                clearImageColor: TQ3ColorARGB(a: 1, r: 0, g: 0, b: 0),
                                                pane: TQ3Area(), paneState: kQ3False, mask: TQ3Bitmap(),
                                                maskState: kQ3False, doubleBufferState: kQ3True),
            pixmap: TQ3Pixmap(image: image, width: width, height: height, rowBytes: width * 4, pixelSize: 32,
                              pixelType: kQ3PixelTypeARGB32, bitOrder: kQ3EndianBig, byteOrder: kQ3EndianBig))
        return Q3PixmapDrawContext_New(&data)
    }

    /// A view as a game sets one up: a pixmap draw context, a view angle camera, an ambient light and the
    /// interactive renderer.
    private func makeView(over image: UnsafeMutableRawPointer) throws -> TQ3ViewObject? {
        let view = try #require(Q3View_New())
        let context = try #require(pixmapContext(over: image))
        var data = cameraData()
        let camera = try #require(Q3ViewAngleAspectCamera_New(&data))
        var ambient = TQ3LightData(isOn: kQ3True, brightness: 1, color: TQ3ColorRGB(r: 1, g: 1, b: 1))
        let light = try #require(Q3AmbientLight_New(&ambient))
        let lights = try #require(Q3LightGroup_New())
        let renderer = try #require(Q3Renderer_NewFromType(kQ3RendererTypeInteractive))
        #expect(Q3Group_AddObject(lights, light) != nil)
        #expect(Q3View_SetDrawContext(view, context) == kQ3Success)
        #expect(Q3View_SetCamera(view, camera) == kQ3Success)
        #expect(Q3View_SetLightGroup(view, lights) == kQ3Success)
        #expect(Q3View_SetRenderer(view, renderer) == kQ3Success)
        for object in [context, camera, light, lights, renderer] { _ = Q3Object_Dispose(object) }
        return view
    }

    private func vertex(_ x: Float, _ y: Float) -> TQ3Vertex3D {
        TQ3Vertex3D(point: TQ3Point3D(x: x, y: y, z: 0), attributeSet: nil)
    }
}
