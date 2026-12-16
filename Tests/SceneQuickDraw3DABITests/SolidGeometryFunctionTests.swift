import CQuickDraw3D
import Testing
import SceneQuickDraw3DABI

private let idType = TQ3AttributeType(kQ3AttributeTypeConstructiveSolidGeometryID)

/// The solid geometry ID as a C program puts it in sets and gets it back.
@Suite struct SolidGeometryIDFunctionTests {

    @Test func anAttributeSetHoldsIt() throws {
        let set = try #require(Q3AttributeSet_New())
        defer { _ = Q3Object_Dispose(set) }
        var id = kQ3SolidGeometryObjC, gray: Float = 0.5
        #expect(Q3AttributeSet_Contains(set, idType) == kQ3False)
        #expect(Q3AttributeSet_Add(set, idType, &id) == kQ3Success)
        #expect(Q3AttributeSet_Add(set, TQ3AttributeType(kQ3AttributeTypeAmbientCoefficient.rawValue), &gray) == kQ3Success)
        id = kQ3SolidGeometryObjNone
        #expect(Q3AttributeSet_Get(set, idType, &id) == kQ3Success && id == kQ3SolidGeometryObjC)
        var size: TQ3Uns32 = 0
        #expect(Q3XElementType_GetElementSize(idType, &size) == kQ3Success && size == 4)
        // After the attributes with numbers, and masked as a custom one, as in Quesa.
        var type = TQ3AttributeType(kQ3AttributeTypeNone.rawValue), types: [TQ3AttributeType] = []
        repeat {
            #expect(Q3AttributeSet_GetNextAttributeType(set, &type) == kQ3Success)
            types.append(type)
        } while type != TQ3AttributeType(kQ3AttributeTypeNone.rawValue)
        #expect(types == [TQ3AttributeType(kQ3AttributeTypeAmbientCoefficient.rawValue), idType, TQ3AttributeType(kQ3AttributeTypeNone.rawValue)])
        #expect(Q3XAttributeSet_GetMask(set) == TQ3XAttributeMask(kQ3XAttributeMaskAmbientCoefficient | kQ3XAttributeMaskCustomAttribute))
        let pointer = try #require(Q3XAttributeSet_GetPointer(set, idType))
        #expect(pointer.load(as: TQ3Int32.self) == kQ3SolidGeometryObjC.rawValue)
        #expect(Q3AttributeSet_Clear(set, idType) == kQ3Success && Q3AttributeSet_Contains(set, idType) == kQ3False)
    }

    @Test func theClassHasItsNameInQuesa() {
        #expect(Q3ObjectHierarchy_IsTypeRegistered(TQ3ObjectType(idType)) == kQ3True)
        var type: TQ3ObjectType = 0
        "InteractiveCSGId".withCString { name in
            #expect(Q3ObjectHierarchy_GetTypeFromString(UnsafeMutablePointer(mutating: name), &type) == kQ3Success)
        }
        #expect(type == TQ3ObjectType(idType))
    }
}

/// Solids drawn into the program's pixmap by an equation.
@Suite(.serialized, .enabled("Needs a display") { try await canOpenWindow() })
@MainActor
struct SolidGeometryDrawingTests {

    private let size = 64

    private func box(_ origin: TQ3Point3D, _ extent: TQ3Vector3D) throws -> TQ3GeometryObject {
        var data = TQ3BoxData(origin: origin, orientation: TQ3Vector3D(x: 0, y: extent.y, z: 0),
                              majorAxis: TQ3Vector3D(x: 0, y: 0, z: extent.z), minorAxis: TQ3Vector3D(x: extent.x, y: 0, z: 0),
                              faceAttributeSet: nil, boxAttributeSet: nil)
        return try #require(Q3Box_New(&data))
    }

    /// A wide white box and a narrower one through it, seen end on: how bright the middle is, where both are, and to its
    /// side, where only the first is.
    private func draw(_ equation: TQ3CSGEquation?) throws -> (middle: Int, side: Int) {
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
                cameraData: TQ3CameraData(placement: TQ3CameraPlacement(cameraLocation: TQ3Point3D(x: 0, y: 0, z: 5), pointOfInterest: TQ3Point3D(),
                                                                        upVector: TQ3Vector3D(x: 0, y: 1, z: 0)),
                                          range: TQ3CameraRange(hither: 0.1, yon: 20),
                                          viewPort: TQ3CameraViewPort(origin: TQ3Point2D(x: -1, y: 1), width: 2, height: 2)),
                fov: 50 * .pi / 180, aspectRatioXToY: 1)
            let camera = try #require(Q3ViewAngleAspectCamera_New(&cameraData))
            let renderer = try #require(Q3Renderer_NewFromType(kQ3RendererTypeInteractive))
            if let equation { #expect(Q3InteractiveRenderer_SetCSGEquation(renderer, equation) == kQ3Success) }
            let view = try #require(Q3View_New())
            #expect(Q3View_SetDrawContext(view, context) == kQ3Success && Q3View_SetCamera(view, camera) == kQ3Success)
            #expect(Q3View_SetRenderer(view, renderer) == kQ3Success)
            let a = try box(TQ3Point3D(x: -1, y: -1, z: -1), TQ3Vector3D(x: 2, y: 2, z: 2))
            let b = try box(TQ3Point3D(x: -0.4, y: -0.4, z: -2), TQ3Vector3D(x: 0.8, y: 0.8, z: 4))
            // One by its own set, the other by the view's attributes.
            let set = try #require(Q3AttributeSet_New())
            var first = kQ3SolidGeometryObjA, second = kQ3SolidGeometryObjB
            #expect(Q3AttributeSet_Add(set, idType, &first) == kQ3Success && Q3Geometry_SetAttributeSet(a, set) == kQ3Success)
            defer { for object in [context, camera, renderer, view, a, b, set] { _ = Q3Object_Dispose(object) } }

            #expect(Q3View_StartRendering(view) == kQ3Success)
            var status: TQ3ViewStatus
            repeat {
                #expect(Q3Attribute_Submit(idType, &second, view) == kQ3Success)
                var state: UnsafePointer<TQ3Int32>?
                #expect(Q3View_GetAttributeState(view, idType, &state) == kQ3Success && state?.pointee == kQ3SolidGeometryObjB.rawValue)
                #expect(Q3Object_Submit(a, view) == kQ3Success && Q3Object_Submit(b, view) == kQ3Success)
                status = Q3View_EndRendering(view)
            } while status == kQ3ViewStatusRetraverse
            #expect(status == kQ3ViewStatusDone && Q3View_Sync(view) == kQ3Success)
        }
        func red(_ x: Int) -> Int { Int(pixels[(32 * size + x) * 4 + 1]) }
        return (red(32), red(19))
    }

    @Test func theEquationSaysWhatIsDrawn() throws {
        for (equation, middle, side) in [(nil, 255, 255), (kQ3CSGEquationAandB, 255, 0), (kQ3CSGEquationAandnotB, 0, 255),
                                         (kQ3CSGEquationnotAandB, 255, 0)] as [(TQ3CSGEquation?, Int, Int)] {
            let drawn = try draw(equation)
            #expect(drawn.middle == middle && drawn.side == side, "\(String(describing: equation)): \(drawn)")
        }
    }
}
