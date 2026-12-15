import CQuickDraw3D
import Synchronization
import Testing
@testable import SceneQuickDraw3D
import SceneQuickDraw3DABI

// A C program's renderer: one that writes down what it's told, with the methods it registers as a C program writes
// them. What it answers is set by each test.

private struct Told {
    var calls: [String] = []
    var passes = 1
    var failsGeometry = false
    /// The geometries it has methods for.
    var geometries: [TQ3ObjectType] = []
    var hasStack = false
    var hidesBoxes = false
    var configuration: [UInt8] = [1, 2, 3]
}
private let told = Mutex(Told())
private func tell(_ call: String) { told.withLock { $0.calls.append(call) } }

private struct RendererData { var frames: Int32 = 0 }

private let newRenderer: TQ3XObjectNewMethod = { _, data, _ in
    data!.storeBytes(of: RendererData(), as: RendererData.self)
    tell("new")
    return kQ3Success
}
private let deleteRenderer: TQ3XObjectDeleteMethod = { _, _ in tell("delete") }

private let startFrame: TQ3XRendererStartFrameMethod = { _, data, context in
    data.assumingMemoryBound(to: RendererData.self).pointee.frames += 1
    tell("frame \(data.load(as: RendererData.self).frames)\(context == nil ? " nowhere" : "")")
    return kQ3Success
}
private let startPass: TQ3XRendererStartPassMethod = { _, _, camera, lights in
    tell("pass\(camera == nil ? " unseen" : "")\(lights == nil ? "" : " lit")")
    return kQ3Success
}
private let endPass: TQ3XRendererEndPassMethod = { _, _ in
    told.withLock {
        $0.calls.append("end pass")
        $0.passes -= 1
        return $0.passes > 0 ? kQ3ViewStatusRetraverse : kQ3ViewStatusDone
    }
}
private let endFrame: TQ3XRendererEndFrameMethod = { _, _, _ in
    tell("end frame")
    return kQ3Success
}
private let cancel: TQ3XRendererCancelMethod = { _, _ in tell("cancel") }
private let flush: TQ3XRendererFlushFrameMethod = { _, _, _ in
    tell("flush")
    return kQ3Success
}
private let push: TQ3XRendererPushMethod = { _, _ in
    tell("push")
    return kQ3Success
}
private let pop: TQ3XRendererPopMethod = { _, _ in
    tell("pop")
    return kQ3Success
}
private let isVisible: TQ3XRendererIsBoundingBoxVisibleMethod = { _, _, _ in kQ3False }

private let submitTriangle: TQ3XRendererSubmitGeometryMethod = { _, _, object, data in
    let triangle = data.load(as: TQ3TriangleData.self)
    tell("triangle\(object == nil ? "" : " object") \(triangle.vertices.0.point.x)")
    return told.withLock { $0.failsGeometry } ? kQ3Failure : kQ3Success
}
private let submitLine: TQ3XRendererSubmitGeometryMethod = { _, _, _, data in
    tell("line \(data.load(as: TQ3LineData.self).vertices.1.point.x)")
    return kQ3Success
}
private let submitTriMesh: TQ3XRendererSubmitGeometryMethod = { _, _, _, data in
    tell("trimesh \(data.load(as: TQ3TriMeshData.self).numTriangles)")
    return kQ3Success
}
private let submitBox: TQ3XRendererSubmitGeometryMethod = { _, _, object, data in
    tell("box\(object == nil ? "" : " object") \(data.load(as: TQ3BoxData.self).majorAxis.y)")
    return kQ3Success
}
private let geometryHandler: TQ3XRendererSubmitGeometryMetaHandlerMethod = { type in
    guard told.withLock({ $0.geometries.contains(type) }) else { return nil }
    return switch type {
    case kQ3GeometryTypeTriangle: submitTriangle
    case kQ3GeometryTypeLine: submitLine
    case kQ3GeometryTypeTriMesh: submitTriMesh
    case kQ3GeometryTypeBox: submitBox
    default: nil
    }
}

private typealias Update = @convention(c) (TQ3ViewObject, UnsafeMutableRawPointer, UnsafeRawPointer?) -> TQ3Status
private let updateColour: Update = { _, _, data in
    tell("colour \(data.map { "\($0.load(as: TQ3ColorRGB.self).r)" } ?? "none")")
    return kQ3Success
}
private let updateFill: Update = { _, _, data in
    tell("fill \(data!.load(as: TQ3FillStyle.self).rawValue)")
    return kQ3Success
}
private let updateMatrix: Update = { _, _, data in
    tell("matrix \(data!.load(as: TQ3Matrix4x4.self).value.3.0)")
    return kQ3Success
}
private typealias Part = @convention(c) (TQ3ObjectType) -> TQ3XFunctionPointer?
private let attributeHandler: Part = { type in
    type == kQ3AttributeTypeDiffuseColor.rawValue ? unsafeBitCast(updateColour, to: TQ3XFunctionPointer.self) : nil
}
private let styleHandler: Part = { type in
    type == kQ3StyleTypeFill ? unsafeBitCast(updateFill, to: TQ3XFunctionPointer.self) : nil
}
private let matrixHandler: Part = { type in
    type == TQ3ObjectType(bitPattern: kQ3XMethodTypeRendererUpdateMatrixLocalToWorld.rawValue)
        ? unsafeBitCast(updateMatrix, to: TQ3XFunctionPointer.self) : nil
}

private let nickName: TQ3XRendererGetNickNameStringMethod = { buffer, size, length in
    let name = Array("Scribe".utf8)
    length.pointee = TQ3Uns32(name.count)
    if let buffer, Int(size) > name.count { buffer.update(from: name, count: name.count) }
    return kQ3Success
}
private let getConfiguration: TQ3XRendererGetConfigurationDataMethod = { _, buffer, size, length, _ in
    let bytes = told.withLock { $0.configuration }
    length.pointee = TQ3Uns32(bytes.count)
    guard let buffer else { return kQ3Success }
    guard Int(size) >= bytes.count else { return kQ3Failure }
    buffer.update(from: bytes, count: bytes.count)
    return kQ3Success
}
private let setConfiguration: TQ3XRendererSetConfigurationDataMethod = { _, buffer, size, _ in
    told.withLock { $0.configuration = Array(UnsafeBufferPointer(start: buffer, count: Int(size))) }
    return kQ3Success
}

private func pointer<F>(_ function: F) -> TQ3XFunctionPointer { unsafeBitCast(function, to: TQ3XFunctionPointer.self) }

private let rendererHandler: TQ3XMetaHandler = { type in
    if type == kQ3XMethodTypeObjectNew { return pointer(newRenderer) }
    if type == kQ3XMethodTypeObjectDelete { return pointer(deleteRenderer) }
    let (hasStack, hidesBoxes) = told.withLock { ($0.hasStack, $0.hidesBoxes) }
    return switch TQ3XMethodTypeRenderer(rawValue: .init(truncatingIfNeeded: type)) {
    case kQ3XMethodTypeRendererStartFrame: pointer(startFrame)
    case kQ3XMethodTypeRendererStartPass: pointer(startPass)
    case kQ3XMethodTypeRendererEndPass: pointer(endPass)
    case kQ3XMethodTypeRendererEndFrame: pointer(endFrame)
    case kQ3XMethodTypeRendererCancel: pointer(cancel)
    case kQ3XMethodTypeRendererFlushFrame: pointer(flush)
    case kQ3XMethodTypeRendererPush: hasStack ? pointer(push) : nil
    case kQ3XMethodTypeRendererPop: hasStack ? pointer(pop) : nil
    case kQ3XMethodTypeRendererIsBoundingBoxVisible: hidesBoxes ? pointer(isVisible) : nil
    case kQ3XMethodTypeRendererSubmitGeometryMetaHandler: pointer(geometryHandler)
    case kQ3XMethodTypeRendererUpdateAttributeMetaHandler: pointer(attributeHandler)
    case kQ3XMethodTypeRendererUpdateStyleMetaHandler: pointer(styleHandler)
    case kQ3XMethodTypeRendererUpdateMatrixMetaHandler: pointer(matrixHandler)
    case kQ3XMethodTypeRendererGetNickNameString: pointer(nickName)
    case kQ3XMethodTypeRendererGetConfigurationData: pointer(getConfiguration)
    case kQ3XMethodTypeRendererSetConfigurationData: pointer(setConfiguration)
    default: nil
    }
}

/// Renderer classes a C program registers, driven by a view's rendering loop.
@Suite(.serialized) struct PluginRendererTests {

    /// Registers the renderer, and gives a view that draws with it into a small pixmap.
    private func withView(_ settings: Told, _ body: (TQ3ViewObject, TQ3ObjectType) throws -> Void) throws {
        told.withLock { $0 = settings }
        var type = kQ3ObjectTypeInvalid
        let rendererClass = try #require(Q3XObjectHierarchy_RegisterClass(kQ3SharedTypeRenderer, &type, "Test:Scribe", rendererHandler,
                                                                          nil, 0, TQ3Uns32(MemoryLayout<RendererData>.size)))
        var pixels = [UInt8](repeating: 0, count: 16 * 16 * 4)
        try pixels.withUnsafeMutableBytes { bytes in
            let view = try #require(Q3View_New())
            #expect(Q3View_SetRendererByType(view, type) == kQ3Success)
            var context = TQ3PixmapDrawContextData()
            context.drawContextData.clearImageMethod = kQ3ClearMethodWithColor
            context.pixmap = TQ3Pixmap(image: bytes.baseAddress!, width: 16, height: 16, rowBytes: 64, pixelSize: 32,
                                       pixelType: kQ3PixelTypeARGB32, bitOrder: kQ3EndianBig, byteOrder: kQ3EndianBig)
            let drawContext = try #require(Q3PixmapDrawContext_New(&context))
            #expect(Q3View_SetDrawContext(view, drawContext) == kQ3Success)
            var camera = TQ3ViewAngleAspectCameraData()
            camera.cameraData.placement.cameraLocation = TQ3Point3D(x: 0, y: 0, z: 5)
            camera.cameraData.placement.upVector = TQ3Vector3D(x: 0, y: 1, z: 0)
            camera.cameraData.range = TQ3CameraRange(hither: 1, yon: 10)
            camera.cameraData.viewPort = TQ3CameraViewPort(origin: TQ3Point2D(x: -1, y: 1), width: 2, height: 2)
            camera.fov = 1
            camera.aspectRatioXToY = 1
            let cameraObject = try #require(Q3ViewAngleAspectCamera_New(&camera))
            #expect(Q3View_SetCamera(view, cameraObject) == kQ3Success)
            _ = Q3Object_Dispose(cameraObject)
            _ = Q3Object_Dispose(drawContext)
            told.withLock { $0.calls = [] }
            try body(view, type)
            _ = Q3Object_Dispose(view)
        }
        #expect(Q3XObjectHierarchy_UnregisterClass(rendererClass) == kQ3Success)
    }

    private var calls: [String] { told.withLock { $0.calls } }

    private func box(_ height: Float = 1) -> TQ3BoxData {
        TQ3BoxData(origin: TQ3Point3D(), orientation: TQ3Vector3D(x: 1, y: 0, z: 0), majorAxis: TQ3Vector3D(x: 0, y: height, z: 0),
                   minorAxis: TQ3Vector3D(x: 0, y: 0, z: 1), faceAttributeSet: nil, boxAttributeSet: nil)
    }

    @Test func aFrameIsDrawnInPassesAndOnlyChangesAreTold() throws {
        try withView(Told(passes: 2, geometries: [kQ3GeometryTypeBox])) { view, _ in
            #expect(Q3View_StartRendering(view) == kQ3Success)
            var status = kQ3ViewStatusError
            repeat {
                var data = box(), red = TQ3ColorRGB(r: 0.25, g: 0, b: 0)
                #expect(Q3Box_Submit(&data, view) == kQ3Success)
                #expect(Q3Attribute_Submit(TQ3AttributeType(kQ3AttributeTypeDiffuseColor.rawValue), &red, view) == kQ3Success)
                #expect(Q3Box_Submit(&data, view) == kQ3Success)
                status = Q3View_EndRendering(view)
            } while status == kQ3ViewStatusRetraverse
            #expect(status == kQ3ViewStatusDone)
            let pass = ["matrix 0.0", "fill 0", "colour 1.0", "pass", "box 1.0", "colour 0.25", "box 1.0", "end pass"]
            #expect(calls == ["frame 1"] + pass + pass + ["end frame"])
        }
        #expect(calls.last == "delete")
    }

    @Test func retainedGeometryComesWithItsObject() throws {
        try withView(Told(geometries: [kQ3GeometryTypeBox])) { view, _ in
            var data = box(2)
            let object = try #require(Q3Box_New(&data))
            defer { _ = Q3Object_Dispose(object) }
            #expect(Q3View_StartRendering(view) == kQ3Success)
            #expect(Q3Object_Submit(object, view) == kQ3Success)
            #expect(Q3View_Flush(view) == kQ3Success)
            #expect(Q3View_EndRendering(view) == kQ3ViewStatusDone)
            #expect(calls.contains("box object 2.0") && calls.contains("flush"))
        }
    }

    /// What has no method of its own comes as a TriMesh, or else as its triangles and lines.
    @Test func geometryIsDecomposed() throws {
        try withView(Told(geometries: [kQ3GeometryTypeTriMesh, kQ3GeometryTypeTriangle])) { view, _ in
            var data = box()
            #expect(Q3View_StartRendering(view) == kQ3Success && Q3Box_Submit(&data, view) == kQ3Success)
            #expect(Q3View_EndRendering(view) == kQ3ViewStatusDone)
            #expect(calls.filter { $0.hasPrefix("trimesh") } == ["trimesh 12"])
        }
        try withView(Told(geometries: [kQ3GeometryTypeTriangle, kQ3GeometryTypeLine])) { view, _ in
            var data = box()
            var points = (0..<3).map { TQ3Vertex3D(point: TQ3Point3D(x: Float($0), y: 0, z: 0), attributeSet: nil) }
            points.withUnsafeMutableBufferPointer { points in
                var line = TQ3PolyLineData(numVertices: 3, vertices: points.baseAddress!, segmentAttributeSet: nil, polyLineAttributeSet: nil)
                #expect(Q3View_StartRendering(view) == kQ3Success && Q3Box_Submit(&data, view) == kQ3Success)
                #expect(Q3PolyLine_Submit(&line, view) == kQ3Success)
            }
            #expect(Q3View_EndRendering(view) == kQ3ViewStatusDone)
            #expect(calls.filter { $0.hasPrefix("triangle") }.count == 12)
            #expect(calls.filter { $0.hasPrefix("line") } == ["line 1.0", "line 2.0"])
        }
    }

    /// A renderer with push and pop methods puts its state back itself; one without is told the state again.
    @Test(arguments: [true, false]) func pushedStateIsPutBack(_ hasStack: Bool) throws {
        try withView(Told(geometries: [kQ3GeometryTypeBox], hasStack: hasStack)) { view, _ in
            var data = box(), red = TQ3ColorRGB(r: 0.25, g: 0, b: 0), move = TQ3Vector3D(x: 3, y: 0, z: 0)
            #expect(Q3View_StartRendering(view) == kQ3Success)
            let start = calls.count
            #expect(Q3Push_Submit(view) == kQ3Success)
            #expect(Q3Attribute_Submit(TQ3AttributeType(kQ3AttributeTypeDiffuseColor.rawValue), &red, view) == kQ3Success)
            #expect(Q3TranslateTransform_Submit(&move, view) == kQ3Success && Q3Box_Submit(&data, view) == kQ3Success)
            #expect(Q3Pop_Submit(view) == kQ3Success && Q3Box_Submit(&data, view) == kQ3Success)
            let inside = ["matrix 3.0", "colour 0.25", "box 1.0"]
            #expect(Array(calls[start...]) == (hasStack ? ["push"] + inside + ["pop", "box 1.0"]
                                                        : inside + ["matrix 0.0", "colour 1.0", "box 1.0"]))
            #expect(Q3View_EndRendering(view) == kQ3ViewStatusDone)
        }
    }

    /// Curves are cut for the pane's size in pixels, in a window too, whose own size isn't known away from the Mac OS.
    @Test func curvesAreCutForTheWindowsPane() throws {
        func triangles(paneHeight: Float) throws -> Int {
            var count = 0
            try withView(Told(geometries: [kQ3GeometryTypeTriangle])) { view, _ in
                var context = TQ3MacDrawContextData()
                context.drawContextData.pane = TQ3Area(min: TQ3Point2D(x: 0, y: 0), max: TQ3Point2D(x: paneHeight, y: paneHeight))
                context.drawContextData.paneState = kQ3True
                context.window = CWindowPtr(bitPattern: 16)
                let drawContext = try #require(Q3MacDrawContext_New(&context))
                defer { _ = Q3Object_Dispose(drawContext) }
                #expect(Q3View_SetDrawContext(view, drawContext) == kQ3Success)
                var data = TQ3EllipsoidData()
                data.orientation.x = 1
                data.majorRadius.y = 1
                data.minorRadius.z = 1
                (data.uMax, data.vMax) = (1, 1)
                #expect(Q3View_StartRendering(view) == kQ3Success && Q3Ellipsoid_Submit(&data, view) == kQ3Success)
                #expect(Q3View_EndRendering(view) == kQ3ViewStatusDone)
                count = calls.filter { $0.hasPrefix("triangle") }.count
            }
            return count
        }
        let small = try triangles(paneHeight: 100), large = try triangles(paneHeight: 400)
        #expect(small > 20 && large > small * 4)
    }

    @Test func aCancelledFrameIsDropped() throws {
        try withView(Told(geometries: [kQ3GeometryTypeBox])) { view, _ in
            #expect(Q3View_StartRendering(view) == kQ3Success)
            #expect(Q3View_Cancel(view) == kQ3Success)
            #expect(Q3View_EndRendering(view) == kQ3ViewStatusCancelled)
            #expect(calls.last == "cancel" && !calls.contains("end frame"))
        }
    }

    @Test func aFailedMethodFailsTheSubmit() throws {
        try withView(Told(failsGeometry: true, geometries: [kQ3GeometryTypeTriangle])) { view, _ in
            Q3ErrorManager.withOwnState {
                var data = box()
                #expect(Q3View_StartRendering(view) == kQ3Success)
                #expect(Q3Box_Submit(&data, view) == kQ3Failure)
                #expect(Q3Error_Get(nil) != kQ3ErrorNone)
                _ = Q3View_Cancel(view)
                #expect(Q3View_EndRendering(view) == kQ3ViewStatusCancelled)
            }
        }
    }

    @Test func itSaysWhichBoxesShow() throws {
        try withView(Told(geometries: [kQ3GeometryTypeBox], hidesBoxes: true)) { view, _ in
            var bounds = TQ3BoundingBox(min: TQ3Point3D(x: -1, y: -1, z: -1), max: TQ3Point3D(x: 1, y: 1, z: 1), isEmpty: kQ3False)
            #expect(Q3View_StartRendering(view) == kQ3Success)
            #expect(Q3View_IsBoundingBoxVisible(view, &bounds) == kQ3False)
            #expect(Q3View_EndRendering(view) == kQ3ViewStatusDone)
        }
    }

    @Test func itsNameAndConfigurationAreItsOwn() throws {
        try withView(Told()) { view, type in
            var name = [CChar](repeating: 1, count: Int(kQ3StringMaximumLength))
            #expect(Q3RendererClass_GetNickNameString(type, &name) == kQ3Success && String(cString: name) == "Scribe")
            let renderer = try #require(Q3Renderer_NewFromType(type))
            defer { _ = Q3Object_Dispose(renderer) }
            #expect(Q3Renderer_GetType(renderer) == type)
            var bytes: [UInt8] = [8, 9], size: TQ3Uns32 = 0
            #expect(Q3Renderer_SetConfigurationData(renderer, &bytes, 2) == kQ3Success)
            #expect(Q3Renderer_GetConfigurationData(renderer, nil, 0, &size) == kQ3Success && size == 2)
            var back: [UInt8] = [0, 0]
            #expect(Q3Renderer_GetConfigurationData(renderer, &back, 2, &size) == kQ3Success && back == [8, 9])
        }
    }
}
