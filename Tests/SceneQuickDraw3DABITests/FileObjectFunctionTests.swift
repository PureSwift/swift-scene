import CQuickDraw3D
import Testing
@testable import SceneQuickDraw3D
import SceneQuickDraw3DABI

/// What a 3DMF file can hand a program beside its models, through their C functions: view hints, unknown objects
/// and strings.
@Suite struct FileObjectFunctionTests {

    private func handleOf(_ object: Q3Object) -> OpaquePointer {
        OpaquePointer(Unmanaged.passRetained(object).toOpaque())
    }

    private func object<T>(_ handle: OpaquePointer, as type: T.Type) -> T? {
        Unmanaged<Q3Object>.fromOpaque(UnsafeRawPointer(handle)).takeUnretainedValue() as? T
    }

    // MARK: View hints

    @Test func viewHintsTakeAViewsSettings() throws {
        let view = try #require(Q3View_New())
        defer { _ = Q3Object_Dispose(view) }
        let renderer = try #require(Q3Renderer_NewFromType(kQ3RendererTypeInteractive))
        defer { _ = Q3Object_Dispose(renderer) }
        #expect(Q3View_SetRenderer(view, renderer) == kQ3Success)

        let hints = try #require(Q3ViewHints_New(view))
        defer { _ = Q3Object_Dispose(hints) }
        #expect(Q3Object_GetLeafType(hints) == kQ3SharedTypeViewHints)
        var got: TQ3RendererObject?
        #expect(Q3ViewHints_GetRenderer(hints, &got) == kQ3Success && got == renderer)
        _ = got.map(Q3Object_Dispose)
        // The view has no camera, so the hints have none.
        var camera: TQ3CameraObject?
        #expect(Q3ViewHints_GetCamera(hints, &camera) == kQ3Success && camera == nil)
    }

    @Test func viewHintsHoldWhatTheyAreGiven() throws {
        let view = try #require(Q3View_New())
        defer { _ = Q3Object_Dispose(view) }
        let hints = try #require(Q3ViewHints_New(view))
        defer { _ = Q3Object_Dispose(hints) }

        var data = TQ3OrthographicCameraData(
            cameraData: TQ3CameraData(placement: TQ3CameraPlacement(cameraLocation: TQ3Point3D(x: 0, y: 0, z: 5),
                                                                    pointOfInterest: TQ3Point3D(),
                                                                    upVector: TQ3Vector3D(x: 0, y: 1, z: 0)),
                                      range: TQ3CameraRange(hither: 0.1, yon: 100),
                                      viewPort: TQ3CameraViewPort(origin: TQ3Point2D(x: -1, y: 1), width: 2, height: 2)),
            left: -1, top: 1, right: 1, bottom: -1)
        let camera = try #require(Q3OrthographicCamera_New(&data))
        let lights = try #require(Q3LightGroup_New())
        let set = try #require(Q3AttributeSet_New())
        defer { for object in [camera, lights, set] { _ = Q3Object_Dispose(object) } }
        #expect(Q3ViewHints_SetCamera(hints, camera) == kQ3Success)
        #expect(Q3ViewHints_SetLightGroup(hints, lights) == kQ3Success)
        #expect(Q3ViewHints_SetAttributeSet(hints, set) == kQ3Success)
        #expect(Q3Shared_IsReferenced(camera) == kQ3True && Q3Shared_IsReferenced(set) == kQ3True)
        for (get, expected) in [(Q3ViewHints_GetCamera, camera), (Q3ViewHints_GetLightGroup, lights),
                                (Q3ViewHints_GetAttributeSet, set)] as [((TQ3ViewHintsObject, UnsafeMutablePointer<OpaquePointer?>) -> TQ3Status, OpaquePointer)] {
            var got: OpaquePointer?
            #expect(get(hints, &got) == kQ3Success && got == expected)
            _ = got.map(Q3Object_Dispose)
        }
        try Q3ErrorManager.withOwnState {
            // A group given as lights must be a light group.
            let group = try #require(Q3DisplayGroup_New())
            defer { _ = Q3Object_Dispose(group) }
            #expect(Q3ViewHints_SetLightGroup(hints, group) == kQ3Failure && Q3Error_Get(nil) == kQ3ErrorInvalidObjectType)
        }

        var valid = kQ3True
        #expect(Q3ViewHints_GetDimensionsState(hints, &valid) == kQ3Success && valid == kQ3False)
        #expect(Q3ViewHints_SetDimensionsState(hints, kQ3True) == kQ3Success && Q3ViewHints_SetDimensions(hints, 640, 480) == kQ3Success)
        var width: TQ3Uns32 = 0, height: TQ3Uns32 = 0
        #expect(Q3ViewHints_GetDimensionsState(hints, &valid) == kQ3Success && valid == kQ3True)
        #expect(Q3ViewHints_GetDimensions(hints, &width, &height) == kQ3Success && width == 640 && height == 480)

        var method = kQ3ClearMethodNone
        #expect(Q3ViewHints_SetClearImageMethod(hints, kQ3ClearMethodWithColor) == kQ3Success)
        #expect(Q3ViewHints_GetClearImageMethod(hints, &method) == kQ3Success && method == kQ3ClearMethodWithColor)
        var color = TQ3ColorARGB(a: 1, r: 0.5, g: 0.25, b: 0)
        #expect(Q3ViewHints_SetClearImageColor(hints, &color) == kQ3Success)
        var gotColor = TQ3ColorARGB()
        #expect(Q3ViewHints_GetClearImageColor(hints, &gotColor) == kQ3Success && gotColor.r == 0.5 && gotColor.g == 0.25)
    }

    @Test func viewHintsKeepACopyOfTheirMask() throws {
        let view = try #require(Q3View_New())
        defer { _ = Q3Object_Dispose(view) }
        let hints = try #require(Q3ViewHints_New(view))
        defer { _ = Q3Object_Dispose(hints) }

        // No mask yet: an empty bitmap.
        var mask = TQ3Bitmap(image: nil, width: 9, height: 9, rowBytes: 9, bitOrder: kQ3EndianBig)
        #expect(Q3ViewHints_GetMask(hints, &mask) == kQ3Success && mask.image == nil && mask.width == 0)

        var bits: [UInt8] = [0b1010_0000, 0b0101_0000]
        bits.withUnsafeMutableBufferPointer { buffer in
            var given = TQ3Bitmap(image: buffer.baseAddress, width: 4, height: 2, rowBytes: 1, bitOrder: kQ3EndianBig)
            #expect(Q3ViewHints_SetMask(hints, &given) == kQ3Success)
        }
        bits[0] = 0
        #expect(Q3ViewHints_SetMaskState(hints, kQ3True) == kQ3Success)
        var valid = kQ3False
        #expect(Q3ViewHints_GetMaskState(hints, &valid) == kQ3Success && valid == kQ3True)
        #expect(Q3ViewHints_GetMask(hints, &mask) == kQ3Success && mask.width == 4 && mask.height == 2)
        #expect(mask.image?[0] == 0b1010_0000 && mask.image?[1] == 0b0101_0000)
        #expect(Q3Bitmap_Empty(&mask) == kQ3Success && mask.image == nil)
    }

    // MARK: Unknown objects

    @Test func unknownBinaryObjectsGiveTheirData() throws {
        let unknown = Q3UnknownBinary(objectType: Q3ObjectType("zzzz"), contents: [1, 2, 3], byteOrder: .little)
        let handle = handleOf(unknown)
        defer { _ = Q3Object_Dispose(handle) }
        #expect(Q3Unknown_GetType(handle) == kQ3UnknownTypeBinary)

        var data = TQ3UnknownBinaryData()
        #expect(Q3UnknownBinary_GetData(handle, &data) == kQ3Success)
        #expect(data.objectType == Q3ObjectType("zzzz").rawValue && data.size == 3 && data.byteOrder == kQ3EndianLittle)
        #expect(data.contents?[2] == 3)
        #expect(Q3UnknownBinary_EmptyData(&data) == kQ3Success && data.contents == nil && data.size == 0)

        // A type code's object has no type string; a custom class's has its name.
        var typeString = UnsafeMutablePointer<CChar>.allocate(capacity: 1)
        typeString.deallocate()
        #expect(Q3UnknownBinary_GetTypeString(handle, &typeString) == kQ3Success)
        #expect(withUnsafeBytes(of: &typeString) { $0.load(as: UInt.self) } == 0)
        let custom = handleOf(Q3UnknownBinary(objectType: .invalid, typeString: "Mystery", contents: [], byteOrder: .big))
        defer { _ = Q3Object_Dispose(custom) }
        #expect(Q3UnknownBinary_GetTypeString(custom, &typeString) == kQ3Success && String(cString: typeString) == "Mystery")
        #expect(Q3UnknownBinary_EmptyTypeString(&typeString) == kQ3Success)
        #expect(withUnsafeBytes(of: &typeString) { $0.load(as: UInt.self) } == 0)
        var empty = TQ3UnknownBinaryData()
        #expect(Q3UnknownBinary_GetData(custom, &empty) == kQ3Success && empty.contents == nil)

        // The dirty state is the program's.
        var dirty = kQ3True
        #expect(Q3Unknown_GetDirtyState(handle, &dirty) == kQ3Success && dirty == kQ3False)
        #expect(Q3Unknown_SetDirtyState(handle, kQ3True) == kQ3Success && unknown.isDirty)
    }

    @Test func unknownTextObjectsGiveTheirData() throws {
        let handle = handleOf(Q3UnknownText(objectName: "Mystery", contents: "1 \"two\" 3.5"))
        defer { _ = Q3Object_Dispose(handle) }
        #expect(Q3Unknown_GetType(handle) == kQ3UnknownTypeText)
        var data = TQ3UnknownTextData(objectName: nil, contents: UnsafeMutablePointer<CChar>.allocate(capacity: 1))
        data.contents.deallocate()
        #expect(Q3UnknownText_GetData(handle, &data) == kQ3Success)
        #expect(data.objectName.map { String(cString: $0) } == "Mystery" && String(cString: data.contents) == "1 \"two\" 3.5")
        #expect(Q3UnknownText_EmptyData(&data) == kQ3Success && data.objectName == nil)
        // Emptying again does nothing.
        #expect(Q3UnknownText_EmptyData(&data) == kQ3Success)
        try Q3ErrorManager.withOwnState {
            var binary = TQ3UnknownBinaryData()
            #expect(Q3UnknownBinary_GetData(handle, &binary) == kQ3Failure)
            #expect(Q3Error_Get(nil) == kQ3ErrorInvalidObjectType)
        }
    }

    // MARK: Strings

    @Test func cStringsHoldACopy() throws {
        let string = try #require(Q3CString_New("Bugdom"))
        defer { _ = Q3Object_Dispose(string) }
        #expect(Q3String_GetType(string) == kQ3StringTypeCString && Q3Object_GetLeafType(string) == kQ3StringTypeCString)
        #expect(Q3Object_IsType(string, kQ3SharedTypeString) == kQ3True)
        var length: TQ3Uns32 = 0
        #expect(Q3CString_GetLength(string, &length) == kQ3Success && length == 6)

        var text: UnsafeMutablePointer<CChar>?
        #expect(Q3CString_GetString(string, &text) == kQ3Success && text.map { String(cString: $0) } == "Bugdom")
        text?[0] = 0x58
        #expect(Q3CString_EmptyData(&text) == kQ3Success && text == nil)
        #expect(Q3CString_EmptyData(&text) == kQ3Success)

        #expect(Q3CString_SetString(string, "Nanosaur") == kQ3Success)
        #expect(Q3CString_GetLength(string, &length) == kQ3Success && length == 8)
        #expect(object(string, as: Q3CString.self)?.string == "Nanosaur")
    }

    @Test func infoGroupsHoldStrings() throws {
        let group = try #require(Q3InfoGroup_New())
        let string = try #require(Q3CString_New("Made in 1997"))
        defer { for object in [group, string] { _ = Q3Object_Dispose(object) } }
        #expect(Q3Group_AddObject(group, string) != nil)
        var count: TQ3Uns32 = 0
        #expect(Q3Group_CountObjects(group, &count) == kQ3Success && count == 1)
        #expect(object(group, as: Q3InfoGroup.self)?.strings == ["Made in 1997"])
        try Q3ErrorManager.withOwnState {
            let set = try #require(Q3AttributeSet_New())
            defer { _ = Q3Object_Dispose(set) }
            #expect(Q3Group_AddObject(group, set) == nil && Q3Error_Get(nil) != kQ3ErrorNone)
        }
    }
}
