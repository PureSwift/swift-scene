import CQuickDraw3D
import Testing
import SceneQuickDraw3DABI

/// Shadows as a C program asks for them: a light that casts them, a renderer told to use Apple's accelerator, and the
/// receive shadows style, drawn into the program's pixmap.
@Suite(.serialized, .enabled("Needs a display") { try await canOpenWindow() })
@MainActor
struct ShadowFunctionTests {

    private let size = 64

    private func box(_ origin: TQ3Point3D, _ extent: TQ3Vector3D) throws -> TQ3GeometryObject {
        var data = TQ3BoxData(origin: origin, orientation: TQ3Vector3D(x: 0, y: extent.y, z: 0),
                              majorAxis: TQ3Vector3D(x: 0, y: 0, z: extent.z), minorAxis: TQ3Vector3D(x: extent.x, y: 0, z: 0),
                              faceAttributeSet: nil, boxAttributeSet: nil)
        return try #require(Q3Box_New(&data))
    }

    /// A cube above a floor, seen from straight above, with a light from above and to the left: how bright the floor is
    /// where the cube's shadow falls, and as far to the other side.
    private func floor(vendor: TQ3RaveVendorID, engine: TQ3RaveEngineID, receives: TQ3Boolean = kQ3True) throws -> (shadow: Int, lit: Int) {
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        try pixels.withUnsafeMutableBytes { bytes in
            var contextData = TQ3PixmapDrawContextData(
                drawContextData: TQ3DrawContextData(clearImageMethod: kQ3ClearMethodWithColor, clearImageColor: TQ3ColorARGB(a: 1, r: 0, g: 0, b: 0),
                                                    pane: TQ3Area(), paneState: kQ3False, mask: TQ3Bitmap(), maskState: kQ3False,
                                                    doubleBufferState: kQ3True),
                pixmap: TQ3Pixmap(image: bytes.baseAddress!, width: TQ3Uns32(size), height: TQ3Uns32(size), rowBytes: TQ3Uns32(size * 4),
                                  pixelSize: 32, pixelType: kQ3PixelTypeARGB32, bitOrder: kQ3EndianBig, byteOrder: kQ3EndianBig))
            let context = try #require(Q3PixmapDrawContext_New(&contextData))
            var cameraData = TQ3ViewAngleAspectCameraData(
                cameraData: TQ3CameraData(placement: TQ3CameraPlacement(cameraLocation: TQ3Point3D(x: 0, y: 4, z: 0), pointOfInterest: TQ3Point3D(),
                                                                        upVector: TQ3Vector3D(x: 0, y: 0, z: -1)),
                                          range: TQ3CameraRange(hither: 0.1, yon: 20),
                                          viewPort: TQ3CameraViewPort(origin: TQ3Point2D(x: -1, y: 1), width: 2, height: 2)),
                fov: 50 * .pi / 180, aspectRatioXToY: 1)
            let camera = try #require(Q3ViewAngleAspectCamera_New(&cameraData))
            var lightData = TQ3DirectionalLightData(
                lightData: TQ3LightData(isOn: kQ3True, brightness: 1, color: TQ3ColorRGB(r: 1, g: 1, b: 1)),
                castsShadows: kQ3False, direction: TQ3Vector3D(x: 0.5, y: -1, z: 0))
            let light = try #require(Q3DirectionalLight_New(&lightData))
            #expect(Q3DirectionalLight_SetCastShadowsState(light, kQ3True) == kQ3Success)
            let lights = try #require(Q3LightGroup_New())
            _ = Q3Group_AddObject(lights, light)
            let renderer = try #require(Q3Renderer_NewFromType(kQ3RendererTypeInteractive))
            #expect(Q3InteractiveRenderer_SetPreferences(renderer, vendor, engine) == kQ3Success)
            let view = try #require(Q3View_New())
            #expect(Q3View_SetDrawContext(view, context) == kQ3Success && Q3View_SetCamera(view, camera) == kQ3Success)
            #expect(Q3View_SetLightGroup(view, lights) == kQ3Success && Q3View_SetRenderer(view, renderer) == kQ3Success)
            let shader = try #require(Q3LambertIllumination_New())
            let ground = try box(TQ3Point3D(x: -3, y: -0.1, z: -3), TQ3Vector3D(x: 6, y: 0.1, z: 6))
            let cube = try box(TQ3Point3D(x: -0.25, y: 0.75, z: -0.25), TQ3Vector3D(x: 0.5, y: 0.5, z: 0.5))
            defer { for object in [context, camera, light, lights, renderer, view, shader, ground, cube] { _ = Q3Object_Dispose(object) } }

            #expect(Q3View_StartRendering(view) == kQ3Success)
            var status: TQ3ViewStatus
            repeat {
                #expect(Q3Shader_Submit(shader, view) == kQ3Success)
                #expect(Q3Object_Submit(cube, view) == kQ3Success)
                #expect(Q3ReceiveShadowsStyle_Submit(receives, view) == kQ3Success)
                #expect(Q3Object_Submit(ground, view) == kQ3Success)
                status = Q3View_EndRendering(view)
            } while status == kQ3ViewStatusRetraverse
            #expect(status == kQ3ViewStatusDone && Q3View_Sync(view) == kQ3Success)
        }
        func red(_ x: Int) -> Int { Int(pixels[(32 * size + x) * 4 + 1]) }
        return (red(42), red(22))
    }

    @Test func applesAcceleratorDrawsShadows() throws {
        let floor = try floor(vendor: kQAVendor_Apple, engine: kQAEngine_AppleHW)
        #expect(floor.shadow < 16 && floor.lit > 150, "\(floor)")
    }

    @Test func nothingElseDoes() throws {
        for floor in [try floor(vendor: kQAVendor_Apple, engine: kQAEngine_AppleSW),
                      try floor(vendor: kQAVendor_BestChoice, engine: kQAEngine_AppleSW),
                      try floor(vendor: kQAVendor_Apple, engine: kQAEngine_AppleHW, receives: kQ3False)] {
            #expect(floor.shadow > 150 && floor.lit > 150, "\(floor)")
        }
    }
}
