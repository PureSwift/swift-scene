import Testing
import SceneCore
import SceneFormats
@testable import SceneQuickDraw3D

/// View hints: made from nothing or from a view, copied, and carried by 3DMF as Quesa carries them.
@Suite struct ViewHintsTests {

    @Test func startWithTheInteractiveRenderer() {
        let hints = Q3ViewHints()
        #expect(hints.leafType == .viewHints && hints.isType(.shared))
        #expect(hints.renderer is Q3InteractiveRenderer && hints.renderer?.referenceCount == 1)
        #expect(hints.camera == nil && hints.lightGroup == nil && hints.attributeSet == nil)
        #expect(!hints.isDimensionsValid && !hints.isMaskValid)
        #expect(hints.clearImageMethod == .none && hints.clearImageColor == Q3ColorARGB(a: 1, r: 1, g: 1, b: 1))
    }

    @Test func takeAViewsSettings() {
        let context = Q3BackendDrawContext(backend: HeadlessRenderBackend(), width: 20, height: 10,
                                           data: Q3DrawContextData(clearImageColor: Q3ColorARGB(a: 1, r: 0, g: 0, b: 1)))
        let view = Q3View(defaultsFor: context)
        context.dispose()
        let hints = Q3ViewHints(view: view)
        #expect(hints.renderer === view.renderer && hints.camera === view.camera)
        #expect(hints.lightGroup === view.lightGroup && hints.attributeSet === view.defaultAttributeSet)
        // Each is held by the view and the hints.
        #expect(view.camera?.referenceCount == 2 && view.lightGroup?.referenceCount == 2)
        #expect(hints.clearImageMethod == .withColor && hints.clearImageColor.b == 1 && hints.clearImageColor.r == 0)

        let copy = try? #require(hints.duplicate() as? Q3ViewHints)
        #expect(copy?.camera !== hints.camera && copy?.camera?.referenceCount == 1)
        #expect(copy?.lightGroup?.lights.count == 2 && copy?.renderer is Q3InteractiveRenderer)
        #expect(copy?.clearImageColor == hints.clearImageColor)

        hints.camera = nil
        #expect(view.camera?.referenceCount == 1)
    }

    private func hints() -> Q3ViewHints {
        let hints = Q3ViewHints()
        let camera = Q3Camera.viewDefault(aspectRatio: 2)
        hints.camera = camera
        camera.dispose()
        let lights = Q3LightGroup()
        for light in Q3Light.viewDefaults() {
            _ = try? lights.add(light)
            light.dispose()
        }
        hints.lightGroup = lights
        lights.dispose()
        let set = Q3AttributeSet([.diffuseColor(Q3ColorRGB(0, 1, 0))])
        hints.attributeSet = set
        set.dispose()
        hints.clearImageMethod = .withColor
        hints.clearImageColor = Q3ColorARGB(a: 1, r: 0.25, g: 0.5, b: 0.75)
        hints.isDimensionsValid = true
        hints.width = 640
        hints.height = 480
        hints.isMaskValid = true
        hints.mask = Q3Bitmap(image: [0xFF], width: 8, height: 1, rowBytes: 1)
        return hints
    }

    @Test(arguments: MetafileTests.encodings)
    func travelThrough3DMF(_ encoding: Metafile3D.Encoding) throws {
        let written = hints()
        let read = try Q3Metafile.read(Q3Metafile.write([written], encoding: encoding))
        let hints = try #require(read.first as? Q3ViewHints)
        #expect(hints.camera?.data == written.camera?.data)
        #expect(hints.lightGroup?.lights.map(\.leafType) == [.ambientLight, .directionalLight])
        #expect(hints.attributeSet?.diffuseColor == Q3ColorRGB(0, 1, 0))
        #expect(hints.clearImageMethod == .withColor && hints.clearImageColor == written.clearImageColor)
        #expect(hints.isDimensionsValid && hints.width == 640 && hints.height == 480)
        // Neither the renderer nor the mask is carried, as in Quesa.
        #expect(hints.renderer is Q3InteractiveRenderer && !hints.isMaskValid && hints.mask == nil)
        #expect(hints.camera?.referenceCount == 1 && hints.lightGroup?.referenceCount == 1)
    }

    @Test func leaveOutWhatIsntGiven() throws {
        let read = try Q3Metafile.read(Q3Metafile.write([Q3ViewHints()]))
        let hints = try #require(read.first as? Q3ViewHints)
        #expect(hints.camera == nil && hints.lightGroup == nil && hints.attributeSet == nil)
        #expect(hints.clearImageMethod == .none && !hints.isDimensionsValid)
    }

    @Test func readALightGroup() throws {
        let lights = Q3LightGroup()
        _ = try lights.add(Q3Light(.ambient, data: Q3LightData(brightness: 0.5)))
        let group = try #require(try Q3Metafile.metafile([lights]).objects.first)
        let file = Metafile3D(encoding: .binary(.bigEndian),
                              objects: [MetafileObject(type: .viewHints, data: .binary(BinaryMetafileData(bytes: [], byteOrder: .bigEndian)), children: [group])])
        let hints = try #require(try Q3Metafile.read(file).first as? Q3ViewHints)
        #expect(hints.lightGroup?.lights.map(\.data.brightness) == [0.5])
    }

    @Test func areReadByFiles() throws {
        let file = Q3File()
        let storage = Q3MemoryStorage(try Q3Metafile.write([hints(), Q3Box(Q3BoxData())]))
        try file.setStorage(storage)
        try file.openRead()
        #expect(file.nextObjectType() == .viewHints)
        #expect(try file.readObject() is Q3ViewHints)
        #expect(try file.readObject() is Q3Box)
    }
}
