import CQuickDraw3D
import Testing
@testable import SceneQuickDraw3D
import SceneQuickDraw3DABI

/// What an idle method's data points to in these tests: how often it was called, the progress it was last given,
/// and the call it returns `kQ3Failure` from.
private struct IdleRecord {
    var calls: Int32 = 0
    var current: TQ3Uns32 = 0
    var completed: TQ3Uns32 = 0
    var failAt: Int32 = .max
}

private let countingIdleMethod: TQ3ViewIdleMethod = { _, data in
    let record = UnsafeMutableRawPointer(mutating: data).assumingMemoryBound(to: IdleRecord.self)
    record.pointee.calls += 1
    return record.pointee.calls >= record.pointee.failAt ? kQ3Failure : kQ3Success
}

private let progressIdleMethod: TQ3ViewIdleProgressMethod = { _, data, current, completed in
    let record = UnsafeMutableRawPointer(mutating: data).assumingMemoryBound(to: IdleRecord.self)
    record.pointee.calls += 1
    record.pointee.current = current
    record.pointee.completed = completed
    return kQ3Success
}

private let countingEndFrameMethod: TQ3ViewEndFrameMethod = { _, data in
    data.assumingMemoryBound(to: Int32.self).pointee += 1
}

/// A view's idle and end frame methods, cancelling, group culling, its attribute state and writing loops, through
/// their C functions.
@Suite struct ViewMethodFunctionTests {

    @Test func idleMethodsAreCalledAndCanCancel() throws {
        try Q3ErrorManager.withOwnState {
            let view = try #require(Q3View_New())
            defer { _ = Q3Object_Dispose(view) }
            var record = IdleRecord(failAt: 2)
            var box = TQ3BoundingBox()
            try withUnsafeMutablePointer(to: &record) { record in
                #expect(Q3View_SetIdleMethod(view, countingIdleMethod, record) == kQ3Success)
                #expect(Q3View_StartBoundingBox(view, kQ3ComputeBoundsExact) == kQ3Success)
                #expect(Q3View_EndBoundingBox(view, &box) == kQ3ViewStatusDone)
                #expect(record.pointee.calls == 1)
                // The second call returns kQ3Failure: the loop is cancelled.
                #expect(Q3View_StartBoundingBox(view, kQ3ComputeBoundsExact) == kQ3Success)
                #expect(Q3View_EndBoundingBox(view, &box) == kQ3ViewStatusCancelled)
                #expect(record.pointee.calls == 2)

                // A progress method is called in its place: by the view with no progress measured, and by a
                // renderer with its own.
                record.pointee = IdleRecord()
                #expect(Q3View_SetIdleProgressMethod(view, progressIdleMethod, record) == kQ3Success)
                #expect(Q3View_StartBoundingBox(view, kQ3ComputeBoundsExact) == kQ3Success)
                #expect(Q3XView_IdleProgress(view, 2, 5) == kQ3Success)
                #expect(record.pointee.current == 2 && record.pointee.completed == 5)
                #expect(Q3View_EndBoundingBox(view, &box) == kQ3ViewStatusDone)
                #expect(record.pointee.calls == 2 && record.pointee.completed == 0)
                // Outside a loop, nothing is called.
                #expect(Q3XView_IdleProgress(view, 1, 1) == kQ3Failure)
                #expect(record.pointee.calls == 2)

                // Taken away, neither is called.
                #expect(Q3View_SetIdleProgressMethod(view, nil, record) == kQ3Success)
                #expect(Q3View_SetIdleMethod(view, nil, record) == kQ3Success)
                #expect(Q3View_StartBoundingBox(view, kQ3ComputeBoundsExact) == kQ3Success)
                #expect(Q3View_EndBoundingBox(view, &box) == kQ3ViewStatusDone)
                #expect(record.pointee.calls == 2)
            }
            #expect(Q3Error_Get(nil) == kQ3ErrorNone)
        }
    }

    @Test func aRendererReportsTheEndOfItsFrame() throws {
        let view = try #require(Q3View_New())
        defer { _ = Q3Object_Dispose(view) }
        var frames: Int32 = 0
        withUnsafeMutablePointer(to: &frames) { frames in
            #expect(Q3View_SetEndFrameMethod(view, countingEndFrameMethod, frames) == kQ3Success)
            #expect(Q3XView_EndFrame(view) == kQ3Success)
            #expect(frames.pointee == 1)
        }
    }

    @Test func cancellingStopsALoop() throws {
        try Q3ErrorManager.withOwnState {
            let view = try #require(Q3View_New())
            defer { _ = Q3Object_Dispose(view) }
            // Outside a loop it fails, posting nothing.
            #expect(Q3View_Cancel(view) == kQ3Failure)
            #expect(Q3Error_Get(nil) == kQ3ErrorNone)

            var data = TQ3TriangleData(vertices: (vertex(0, 0), vertex(1, 0), vertex(0, 1)), triangleAttributeSet: nil)
            var sphere = TQ3BoundingSphere()
            #expect(Q3View_StartBoundingSphere(view, kQ3ComputeBoundsExact) == kQ3Success)
            #expect(Q3Triangle_Submit(&data, view) == kQ3Success)
            #expect(Q3View_Cancel(view) == kQ3Success)
            #expect(Q3Triangle_Submit(&data, view) == kQ3Failure)
            #expect(Q3Error_Get(nil) == kQ3ErrorBoundsNotStarted)
            #expect(Q3View_EndBoundingSphere(view, &sphere) == kQ3ViewStatusCancelled)
            // The loop is over.
            #expect(Q3View_Cancel(view) == kQ3Failure)
        }
    }

    @Test func aCancelledFrameLeavesThePixmapAlone() throws {
        var pixels = [UInt8](repeating: 0xAB, count: 8 * 8 * 4)
        try pixels.withUnsafeMutableBytes { bytes in
            var data = TQ3PixmapDrawContextData(
                drawContextData: TQ3DrawContextData(clearImageMethod: kQ3ClearMethodWithColor,
                                                    clearImageColor: TQ3ColorARGB(a: 1, r: 0, g: 0, b: 0),
                                                    pane: TQ3Area(), paneState: kQ3False, mask: TQ3Bitmap(),
                                                    maskState: kQ3False, doubleBufferState: kQ3True),
                pixmap: TQ3Pixmap(image: bytes.baseAddress!, width: 8, height: 8, rowBytes: 32, pixelSize: 32,
                                  pixelType: kQ3PixelTypeARGB32, bitOrder: kQ3EndianBig, byteOrder: kQ3EndianBig))
            let view = try #require(Q3View_New())
            defer { _ = Q3Object_Dispose(view) }
            var cameraData = TQ3ViewAngleAspectCameraData(
                cameraData: TQ3CameraData(placement: TQ3CameraPlacement(cameraLocation: TQ3Point3D(x: 0, y: 0, z: 5),
                                                                        pointOfInterest: TQ3Point3D(),
                                                                        upVector: TQ3Vector3D(x: 0, y: 1, z: 0)),
                                          range: TQ3CameraRange(hither: 0.1, yon: 100),
                                          viewPort: TQ3CameraViewPort(origin: TQ3Point2D(x: -1, y: 1), width: 2, height: 2)),
                fov: 1, aspectRatioXToY: 1)
            let context = try #require(Q3PixmapDrawContext_New(&data))
            let camera = try #require(Q3ViewAngleAspectCamera_New(&cameraData))
            #expect(Q3View_SetDrawContext(view, context) == kQ3Success)
            #expect(Q3View_SetCamera(view, camera) == kQ3Success)
            #expect(Q3View_SetRendererByType(view, kQ3RendererTypeInteractive) == kQ3Success)
            _ = Q3Object_Dispose(context)
            _ = Q3Object_Dispose(camera)
            var triangle = TQ3TriangleData(vertices: (vertex(-1, -1), vertex(1, -1), vertex(0, 1)), triangleAttributeSet: nil)
            var frames: Int32 = 0
            try withUnsafeMutablePointer(to: &frames) { frames in
                #expect(Q3View_SetEndFrameMethod(view, countingEndFrameMethod, frames) == kQ3Success)
                #expect(Q3View_StartRendering(view) == kQ3Success)
                #expect(Q3Triangle_Submit(&triangle, view) == kQ3Success)
                #expect(Q3View_Cancel(view) == kQ3Success)
                #expect(Q3View_EndRendering(view) == kQ3ViewStatusCancelled)
                #expect(frames.pointee == 0)
            }
        }
        // Not even cleared.
        #expect(pixels.allSatisfy { $0 == 0xAB })
    }

    @Test func aDisplayGroupsStateIsQuickDrawsBits() throws {
        let view = try #require(Q3View_New())
        defer { _ = Q3Object_Dispose(view) }
        let group = try #require(Q3DisplayGroup_New())
        defer { _ = Q3Object_Dispose(group) }
        var state: TQ3DisplayGroupState = 0
        #expect(Q3DisplayGroup_GetState(group, &state) == kQ3Success)
        #expect(state == kQ3DisplayGroupStateMaskIsDrawn.rawValue | kQ3DisplayGroupStateMaskUseBoundingBox.rawValue
            | kQ3DisplayGroupStateMaskUseBoundingSphere.rawValue | kQ3DisplayGroupStateMaskIsPicked.rawValue
            | kQ3DisplayGroupStateMaskIsWritten.rawValue)

        var data = TQ3TriangleData(vertices: (vertex(0, 0), vertex(1, 0), vertex(0, 1)), triangleAttributeSet: nil)
        let triangle = try #require(Q3Triangle_New(&data))
        defer { _ = Q3Object_Dispose(triangle) }
        #expect(Q3Group_AddObject(group, triangle) != nil)
        // Drawn, it's measured; inline but not drawn, it isn't.
        #expect(Q3DisplayGroup_SetState(group, kQ3DisplayGroupStateMaskIsDrawn.rawValue) == kQ3Success)
        #expect(bounds(of: group, in: view).isEmpty == kQ3False)
        #expect(Q3DisplayGroup_SetState(group, kQ3DisplayGroupStateMaskIsInline.rawValue) == kQ3Success)
        #expect(bounds(of: group, in: view).isEmpty == kQ3True)
    }

    @Test func aDisplayGroupCalculatesItsBoundingBox() throws {
        try Q3ErrorManager.withOwnState {
            let view = try #require(Q3View_New())
            defer { _ = Q3Object_Dispose(view) }
            let group = try #require(Q3DisplayGroup_New())
            defer { _ = Q3Object_Dispose(group) }
            var data = TQ3TriangleData(vertices: (vertex(0, 0), vertex(2, 0), vertex(0, 3)), triangleAttributeSet: nil)
            let triangle = try #require(Q3Triangle_New(&data))
            defer { _ = Q3Object_Dispose(triangle) }
            #expect(Q3Group_AddObject(group, triangle) != nil)
            #expect(Q3DisplayGroup_SetState(group, kQ3DisplayGroupStateMaskIsDrawn.rawValue) == kQ3Success)

            #expect(Q3DisplayGroup_CalcAndUseBoundingBox(group, kQ3ComputeBoundsApproximate, view) == kQ3Success)
            var box = TQ3BoundingBox()
            #expect(Q3DisplayGroup_GetBoundingBox(group, &box) == kQ3Success)
            #expect(box.min.x == 0 && box.min.y == 0 && box.max.x == 2 && box.max.y == 3 && box.isEmpty == kQ3False)
            var state: TQ3DisplayGroupState = 0
            #expect(Q3DisplayGroup_GetState(group, &state) == kQ3Success)
            #expect(state == kQ3DisplayGroupStateMaskIsDrawn.rawValue | kQ3DisplayGroupStateMaskUseBoundingBox.rawValue)
            #expect(Q3View_AllowAllGroupCulling(view, kQ3False) == kQ3Success)
            #expect(Q3Error_Get(nil) == kQ3ErrorNone)

            #expect(Q3DisplayGroup_CalcAndUseBoundingBox(group, TQ3ComputeBounds(rawValue: 7), view) == kQ3Failure)
            #expect(Q3Error_Get(nil) == kQ3ErrorParameterOutOfRange)
        }
    }

    @Test func theAttributeStateIsWhatWasSubmitted() throws {
        let view = try #require(Q3View_New())
        defer { _ = Q3Object_Dispose(view) }
        var set: TQ3AttributeSet?
        var data: UnsafeRawPointer? = UnsafeRawPointer(bitPattern: 1)
        // Outside a loop, there's none.
        #expect(Q3View_GetAttributeSetState(view, &set) == kQ3Success && set == nil)
        #expect(Q3View_GetAttributeState(view, kQ3AttributeTypeDiffuseColor.rawValue, &data) == kQ3Success && data == nil)

        let submitted = try #require(Q3AttributeSet_New())
        defer { _ = Q3Object_Dispose(submitted) }
        var red = TQ3ColorRGB(r: 1, g: 0, b: 0)
        #expect(Q3AttributeSet_Add(submitted, kQ3AttributeTypeDiffuseColor.rawValue, &red) == kQ3Success)
        var box = TQ3BoundingBox()
        #expect(Q3View_StartBoundingBox(view, kQ3ComputeBoundsExact) == kQ3Success)
        #expect(Q3AttributeSet_Submit(submitted, view) == kQ3Success)

        #expect(Q3View_GetAttributeSetState(view, &set) == kQ3Success)
        let state = try #require(set)
        var color = TQ3ColorRGB()
        #expect(Q3AttributeSet_Get(state, kQ3AttributeTypeDiffuseColor.rawValue, &color) == kQ3Success && color.r == 1 && color.g == 0)
        var control: Float = 0
        #expect(Q3AttributeSet_Get(state, kQ3AttributeTypeSpecularControl.rawValue, &control) == kQ3Success && control == 4)
        // The caller's alone.
        #expect(Q3Shared_IsReferenced(state) == kQ3False)
        _ = Q3Object_Dispose(state)

        // A pointer to the value.
        #expect(Q3View_GetAttributeState(view, kQ3AttributeTypeDiffuseColor.rawValue, &data) == kQ3Success)
        let diffuse = try #require(data).loadUnaligned(as: TQ3ColorRGB.self)
        #expect(diffuse.r == 1 && diffuse.g == 0 && diffuse.b == 0)
        #expect(Q3View_GetAttributeState(view, kQ3AttributeTypeAmbientCoefficient.rawValue, &data) == kQ3Success)
        #expect(try #require(data).loadUnaligned(as: Float.self) == 1)
        // None of a type the view hasn't, or of a type 1.6 doesn't have.
        #expect(Q3View_GetAttributeState(view, kQ3AttributeTypeNormal.rawValue, &data) == kQ3Success && data == nil)
        #expect(Q3View_GetAttributeState(view, 12, &data) == kQ3Success && data == nil)
        #expect(Q3View_EndBoundingBox(view, &box) == kQ3ViewStatusDone)
    }

    @Test func aWritingLoopWritesToAFile() throws {
        try Q3ErrorManager.withOwnState {
            let view = try #require(Q3View_New())
            defer { _ = Q3Object_Dispose(view) }
            let storage = try #require(Q3MemoryStorage_New(nil, 0))
            defer { _ = Q3Object_Dispose(storage) }
            let file = try #require(Q3File_New())
            defer { _ = Q3Object_Dispose(file) }
            #expect(Q3File_SetStorage(file, storage) == kQ3Success)
            #expect(Q3View_StartWriting(view, file) == kQ3Failure)
            #expect(Q3Error_Get(nil) == kQ3ErrorFileNotOpen)
            #expect(Q3View_EndWriting(view) == kQ3ViewStatusError)

            #expect(Q3File_OpenWrite(file, kQ3FileModeNormal.rawValue) == kQ3Success)
            #expect(Q3View_StartWriting(view, file) == kQ3Success)
            #expect(Q3FillStyle_Submit(kQ3FillStyleEdges, view) == kQ3Success)
            #expect(Q3View_EndWriting(view) == kQ3ViewStatusDone)
            // A cancelled loop writes nothing.
            #expect(Q3View_StartWriting(view, file) == kQ3Success)
            #expect(Q3BackfacingStyle_Submit(kQ3BackfacingStyleRemove, view) == kQ3Success)
            #expect(Q3View_Cancel(view) == kQ3Success)
            #expect(Q3View_EndWriting(view) == kQ3ViewStatusCancelled)
            #expect(Q3File_Close(file) == kQ3Success)

            #expect(Q3File_OpenRead(file, nil) == kQ3Success)
            #expect(Q3File_GetNextObjectType(file) == kQ3StyleTypeFill)
            let style = try #require(Q3File_ReadObject(file))
            _ = Q3Object_Dispose(style)
            #expect(Q3File_IsEndOfFile(file) == kQ3True)
            #expect(Q3File_Close(file) == kQ3Success)
        }
    }

    // MARK: Helpers

    private func vertex(_ x: Float, _ y: Float) -> TQ3Vertex3D {
        TQ3Vertex3D(point: TQ3Point3D(x: x, y: y, z: 0), attributeSet: nil)
    }

    private func bounds(of object: TQ3Object, in view: TQ3ViewObject) -> TQ3BoundingBox {
        var box = TQ3BoundingBox()
        _ = Q3View_StartBoundingBox(view, kQ3ComputeBoundsExact)
        _ = Q3Object_Submit(object, view)
        _ = Q3View_EndBoundingBox(view, &box)
        return box
    }
}
