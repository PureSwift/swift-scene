import Testing
import SceneCore
import SceneFormats
@testable import SceneQuickDraw3D

/// A view's idle and end frame methods, cancelling its loops, group culling, and the attribute state it reports.
@Suite struct ViewMethodTests {

    private func makeView() -> (Q3View, HeadlessRenderBackend) {
        let backend = HeadlessRenderBackend()
        let context = Q3BackendDrawContext(backend: backend, width: 200, height: 100)
        let view = Q3View(defaultsFor: context)
        context.dispose()
        return (view, backend)
    }

    private let box = Q3Box(Q3BoxData(origin: Q3Point3D(-0.5, -0.5, -0.5), orientation: Q3Vector3D(0, 1, 0),
                                      majorAxis: Q3Vector3D(0, 0, 1), minorAxis: Q3Vector3D(1, 0, 0)))

    @Test func cancellingAFrameDrawsNothing() throws {
        let (view, backend) = makeView()
        #expect(!view.cancel())
        try view.startRendering()
        try view.submit(box)
        #expect(view.cancel())
        // What's submitted after fails, as QuickDraw 3D's rendering does once cancelled.
        #expect(throws: Q3Error.renderingNotStarted) { try view.submit(box) }
        #expect(throws: Q3Error.renderingNotStarted) { try view.push() }
        #expect(try view.endRendering() == .cancelled)
        #expect(view.mode == .idle && backend.lastFrame == nil)
        // The next frame draws.
        try view.startRendering()
        try view.submit(box)
        #expect(try view.endRendering() == .done)
        #expect(backend.lastFrame?.drawCalls.count == 1)
    }

    @Test func idleMethodsAreCalledEachPassAndCanCancel() throws {
        let (view, backend) = makeView()
        var calls = 0
        var proceed = true
        view.idleMethod = {
            calls += 1
            return proceed
        }
        try view.startRendering()
        try view.submit(box)
        #expect(try view.endRendering() == .done)
        #expect(calls == 1)

        proceed = false
        try view.startRendering()
        try view.submit(box)
        #expect(try view.endRendering() == .cancelled)
        #expect(calls == 2 && backend.lastFrame?.drawCalls.count == 1)

        // A progress method is called in the idle method's place, with no progress measured.
        var progress: [(UInt32, UInt32)] = []
        view.idleProgressMethod = { current, completed in
            progress.append((current, completed))
            return true
        }
        try view.startRendering()
        #expect(try view.endRendering() == .done)
        #expect(calls == 2 && progress.count == 1 && progress[0] == (0, 0))
        // A renderer's own progress goes through, inside a loop only.
        try view.startRendering()
        #expect(view.callIdleMethod(current: 3, completed: 4))
        try view.endRendering()
        #expect(progress.count == 3 && progress[1] == (3, 4))
        #expect(!view.callIdleMethod(current: 1, completed: 1))
    }

    @Test func theEndFrameMethodFollowsADrawnFrame() throws {
        let (view, _) = makeView()
        var frames = 0
        view.endFrameMethod = { frames += 1 }
        try view.startRendering()
        try view.endRendering()
        #expect(frames == 1)
        try view.startRendering()
        view.cancel()
        try view.endRendering()
        #expect(frames == 1)
    }

    @Test func cancelledBoundsPicksAndWrites() throws {
        let (view, _) = makeView()
        try view.startBoundingBox()
        try view.submit(box)
        view.cancel()
        #expect(throws: Q3Error.boundsNotStarted) { try view.submit(box) }
        #expect(try view.endBoundingBox() == nil)
        try view.startBoundingSphere()
        view.cancel()
        #expect(try view.endBoundingSphere() == nil)
        #expect(view.mode == .idle)

        let pick = Q3WindowPointPick(point: Q3Point2D(100, 50), data: Q3PickData(sort: .nearToFar, mask: .object))
        try view.startPicking(pick)
        view.cancel()
        #expect(throws: Q3Error.pickingNotStarted) { try view.submit(box) }
        #expect(try view.endPicking() == .cancelled)

        // A cancelled writing loop takes back what it wrote, but not what the file had before.
        let storage = Q3MemoryStorage()
        let file = Q3File()
        try file.setStorage(storage)
        try file.openWrite(.normal)
        try view.startWriting(file)
        try view.submit(Q3Style(.fill(.edges)))
        #expect(try view.endWriting() == .done)
        try view.startWriting(file)
        try view.submit(box)
        view.cancel()
        #expect(throws: Q3Error.writeStateInactive) { try view.submit(box) }
        #expect(try view.endWriting() == .cancelled)
        try file.close()
        #expect(try Q3Metafile.read(Metafile3D(storage.bytes)).map(\.leafType) == [.fillStyle])
        #expect(box.referenceCount == 1)
    }

    @Test func displayGroupStateHasQuickDrawsBits() {
        // kQ3DisplayGroupStateMaskIsDrawn and kQ3DisplayGroupStateMaskIsInline.
        #expect(Q3DisplayGroupState.isDrawn.rawValue == 1 && Q3DisplayGroupState.isInline.rawValue == 2)
        #expect(Q3DisplayGroupState.default.rawValue == 0b111101)
    }

    @Test func groupCullingCanBeTurnedOff() throws {
        let (view, backend) = makeView()
        let group = Q3DisplayGroup()
        try group.add(box)
        group.boundingBox = Q3BoundingBox(min: Q3Point3D(100, 100, 100), max: Q3Point3D(101, 101, 101))
        #expect(view.allowsGroupCulling)
        try view.startRendering()
        try view.submit(group)
        try view.endRendering()
        #expect(backend.lastFrame?.drawCalls.isEmpty == true)
        view.allowsGroupCulling = false
        try view.startRendering()
        try view.submit(group)
        try view.endRendering()
        #expect(backend.lastFrame?.drawCalls.count == 1)
    }

    @Test func aDisplayGroupMeasuresItsBoundingBox() throws {
        let (view, backend) = makeView()
        let group = Q3DisplayGroup()
        try group.add(Q3Transform(.translate(Q3Vector3D(10, 0, 0))))
        try group.add(Q3Box(Q3BoxData()))
        group.state.remove(.useBoundingBox)
        #expect(try group.calculateAndUseBoundingBox(with: view))
        #expect(group.boundingBox == Q3BoundingBox(min: Q3Point3D(10, 0, 0), max: Q3Point3D(11, 1, 1)))
        #expect(group.state.contains(.useBoundingBox) && view.mode == .idle)
        // Out of the default camera's view, it's culled.
        try view.startRendering()
        try view.submit(group)
        try view.endRendering()
        #expect(backend.lastFrame?.drawCalls.isEmpty == true)
        // Not while the view is in a loop, and a cancelled loop changes nothing.
        try view.startRendering()
        #expect(throws: Q3Error.renderingIsActive) { try group.calculateAndUseBoundingBox(with: view) }
        try view.endRendering()
        group.boundingBox = nil
        view.idleMethod = { false }
        #expect(try !group.calculateAndUseBoundingBox(with: view))
        #expect(group.boundingBox == nil)
    }

    @Test func attributeSetStateIsTheViewsAttributes() throws {
        let (view, _) = makeView()
        #expect(view.attributeSetState() == nil)
        let shader = Q3TextureShader(texture: Q3PixmapTexture(Q3StoragePixmap(image: [0, 0, 0, 0], width: 1, height: 1, rowBytes: 4, pixelType: .argb32)))
        try view.startRendering()
        try view.submit(Q3AttributeSet([.diffuseColor(Q3ColorRGB(1, 0, 0)), .surfaceShader(shader)]))
        let set = try #require(view.attributeSetState())
        #expect(set.diffuseColor == Q3ColorRGB(1, 0, 0))
        if case .specularControl(let control) = set[.specularControl] { #expect(control == 4) } else { Issue.record("No specular control") }
        if case .surfaceShader(let held) = set[.surfaceShader] { #expect(held === shader) } else { Issue.record("No shader") }
        // Below the geometry, attributes don't pass down to the view.
        #expect(set[.normal] == nil)
        // The set is the caller's.
        #expect(set.referenceCount == 1)
        set.dispose()
        try view.push()
        try view.submit(Q3AttributeSet([.diffuseColor(Q3ColorRGB(0, 1, 0))]))
        #expect(view.attributeSetState()?.diffuseColor == Q3ColorRGB(0, 1, 0))
        try view.pop()
        #expect(view.attributeSetState()?.diffuseColor == Q3ColorRGB(1, 0, 0))
        try view.endRendering()
        shader.dispose()
    }
}
