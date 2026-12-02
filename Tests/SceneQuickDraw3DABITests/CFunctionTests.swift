import CQuickDraw3D
import Synchronization
import Testing
@testable import SceneQuickDraw3D
import SceneQuickDraw3DABI

/// QuickDraw 3D's C functions, called through their headers as a C program calls them. Quesa's math test, run by
/// Tools/quickdraw3d-abi/conformance/math-test.sh, checks the math against QuickDraw 3D 1.6 itself; these check
/// what it doesn't, and a few of 1.6's answers where they differ from Quesa's.
@Suite struct CFunctionTests {

    private func expect(_ a: Float, _ b: Float, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(abs(a - b) <= max(1e-5, abs(b) * 1e-5), "\(a) is not \(b)", sourceLocation: sourceLocation)
    }

    // MARK: System

    /// On the main thread, as the last `Q3Exit` stops what draws pixmaps, whose SDL video is the main thread's.
    @Test @MainActor func initializingIsCountedAndTheVersionIs16() {
        #expect(Q3Initialize() == kQ3Success && Q3Initialize() == kQ3Success)
        #expect(Q3IsInitialized() == kQ3True)
        #expect(Q3Exit() == kQ3Success && Q3IsInitialized() == kQ3True)
        #expect(Q3Exit() == kQ3Success && Q3IsInitialized() == kQ3False)
        #expect(Q3Exit() == kQ3Failure)

        var major: TQ3Uns32 = 0, minor: TQ3Uns32 = 0, release: TQ3Uns32 = 0
        #expect(Q3GetVersion(&major, &minor) == kQ3Success && major == 1 && minor == 6)
        #expect(Q3GetReleaseVersion(&release) == kQ3Success && release == 0x0160_8000)
    }

    // MARK: Errors

    @Test func errorsAreReportedUntilTheNextCall() {
        Q3ErrorManager.withOwnState {
            var matrix = TQ3Matrix3x3(value: ((1, 2, 3), (4, 5, 6), (0, 0, 0))), inverse = TQ3Matrix3x3()
            _ = Q3Matrix3x3_Invert(&matrix, &inverse)
            // A singular matrix is a warning, as QuickDraw 3D 1.6 posts it, and is copied.
            var first = kQ3WarningNone
            #expect(Q3Warning_Get(&first) == kQ3WarningNonInvertibleMatrix && first == kQ3WarningNonInvertibleMatrix)
            #expect(Q3Error_Get(nil) == kQ3ErrorNone)
            #expect(inverse.value.1.2 == 6)
            // Getting again doesn't clear it; any other call does.
            #expect(Q3Warning_Get(nil) == kQ3WarningNonInvertibleMatrix)
            var v = TQ3Vector3D(x: 3, y: 4, z: 0)
            #expect(Q3Vector3D_Length(&v) == 5)
            #expect(Q3Warning_Get(nil) == kQ3WarningNone)
        }
    }

    @Test func unimplementedFunctionsPostAndReturnZero() {
        Q3ErrorManager.withOwnState {
            // Quesa's own, which QuickDraw 3D 1.6 never had.
            var pane = TQ3Area()
            #expect(Q3GenericDrawContext_New(&pane) == nil)
            var first = kQ3ErrorNone
            #expect(Q3Error_Get(&first) == kQ3ErrorUnimplemented && first == kQ3ErrorUnimplemented)
            let storage = Q3MemoryStorage_New(nil, 0)!
            #expect(Q3Storage_Close(storage) == kQ3Failure && Q3Error_Get(nil) == kQ3ErrorUnimplemented)
            _ = Q3Object_Dispose(storage)
        }
    }

    @Test func macintoshErrorsAreKeptWithTheErrorThatCarriesThem() {
        Q3ErrorManager.withOwnState {
            Q3XMacintoshError_Post(-43)
            Q3XMacintoshError_Post(-36)
            var first: OSErr = 0
            #expect(Q3MacintoshError_Get(&first) == -36 && first == -43)
            #expect(Q3Error_Get(nil) == kQ3ErrorMacintoshError)
            #expect(Q3Error_IsFatalError(kQ3ErrorMacintoshError) == kQ3False)
            #expect(Q3Error_IsFatalError(kQ3ErrorInternalError) == kQ3True)
        }
    }

    /// What the C handlers were told: the codes and the reference.
    private static let told = Mutex<[[Int32]]>([])

    @Test func handlersAreToldWithTheirReference() {
        Q3ErrorManager.withOwnState {
            Self.told.withLock { $0 = [] }
            #expect(Q3Error_Register({ first, latest, reference in
                CFunctionTests.told.withLock { $0.append([first.rawValue, latest.rawValue, reference]) }
            }, 42) == kQ3Success)
            #expect(Q3Warning_Register({ first, latest, reference in
                CFunctionTests.told.withLock { $0.append([first.rawValue, latest.rawValue, reference]) }
            }, 7) == kQ3Success)
            Q3XError_Post(kQ3ErrorInvalidParameter)
            Q3XError_Post(kQ3ErrorInvalidData)
            Q3XWarning_Post(kQ3WarningInvalidPaneDimensions)
            #expect(Q3Error_Register(nil, 0) == kQ3Success)
            Q3XError_Post(kQ3ErrorInvalidData)
            #expect(Self.told.withLock { $0 } == [
                [kQ3ErrorInvalidParameter.rawValue, kQ3ErrorInvalidParameter.rawValue, 42],
                [kQ3ErrorInvalidParameter.rawValue, kQ3ErrorInvalidData.rawValue, 42],
                [kQ3WarningInvalidPaneDimensions.rawValue, kQ3WarningInvalidPaneDimensions.rawValue, 7],
            ])
        }
    }

    // MARK: Colors

    @Test func colorsAreAddedScaledAndClamped() {
        var a = TQ3ColorRGB(), b = TQ3ColorRGB(), result = TQ3ColorRGB()
        withUnsafeMutablePointer(to: &a) { #expect(Q3ColorRGB_Set($0, 0.5, 0.25, 1) == $0) }
        _ = Q3ColorRGB_Set(&b, 0.75, 0.5, 0.25)
        _ = Q3ColorRGB_Add(&a, &b, &result)
        #expect(result.r == 1.25 && result.g == 0.75 && result.b == 1.25)
        _ = Q3ColorRGB_Subtract(&a, &b, &result)
        #expect(result.r == -0.25 && result.g == -0.25 && result.b == 0.75)
        var difference = result
        _ = Q3ColorRGB_Clamp(&difference, &result)
        #expect(result.r == 0 && result.b == 0.75)
        _ = Q3ColorRGB_Scale(&a, 2, &result)
        #expect(result.r == 1 && result.g == 0.5 && result.b == 2)
        _ = Q3ColorRGB_Lerp(&a, &b, 0.5, &result)
        #expect(result.r == 0.625 && result.g == 0.375 && result.b == 0.625)
        _ = Q3ColorRGB_Accumulate(&a, &b)
        #expect(b.r == 1.25 && b.b == 1.25)

        var white = TQ3ColorRGB(r: 1, g: 1, b: 1), luminance: Float = 0
        _ = Q3ColorRGB_Luminance(&white, &luminance)
        #expect(luminance == 1)
        var argb = TQ3ColorARGB()
        _ = Q3ColorARGB_Set(&argb, 0.5, 1, 0, 0.25)
        #expect(argb.a == 0.5 && argb.r == 1 && argb.b == 0.25)
    }

    // MARK: Class tree

    @Test func classesAreFoundByNameAndType() {
        var type = kQ3ObjectTypeInvalid
        #expect(Q3ObjectHierarchy_GetTypeFromString("Box", &type) == kQ3Success && type == kQ3GeometryTypeBox)
        Q3ErrorManager.withOwnState {
            #expect(Q3ObjectHierarchy_GetTypeFromString("No Such Class", &type) == kQ3Failure)
            #expect(type == kQ3ObjectTypeInvalid && Q3Error_Get(nil) == kQ3ErrorInvalidObjectName)
        }
        var name = [CChar](repeating: 1, count: Int(kQ3StringMaximumLength))
        #expect(Q3ObjectHierarchy_GetStringFromType(kQ3GeometryTypeBox, &name) == kQ3Success)
        #expect(String(cString: name) == "Box")
        #expect(Q3ObjectHierarchy_IsTypeRegistered(kQ3ShapeTypeGeometry) == kQ3True)
        #expect(Q3ObjectHierarchy_IsTypeRegistered(0x7A7A_7A7A) == kQ3False)
        #expect(Q3ObjectHierarchy_IsNameRegistered("Mesh") == kQ3True && Q3ObjectHierarchy_IsNameRegistered("Nope") == kQ3False)

        var data = TQ3SubClassData()
        #expect(Q3ObjectHierarchy_GetSubClassData(kQ3SharedTypeString, &data) == kQ3Success)
        #expect(data.numClasses == 1 && data.classTypes?[0] == kQ3StringTypeCString)
        #expect(Q3ObjectHierarchy_EmptySubClassData(&data) == kQ3Success)
        #expect(data.numClasses == 0 && data.classTypes == nil)
        #expect(Q3ObjectHierarchy_GetSubClassData(kQ3StringTypeCString, &data) == kQ3Success && data.numClasses == 0)
    }

    @Test func objectsAreWritableWhenAMetafileCanHoldThem() throws {
        let file = try #require(Q3File_New()), string = try #require(Q3CString_New("Hi")), view = try #require(Q3View_New())
        defer { _ = Q3Object_Dispose(file); _ = Q3Object_Dispose(string); _ = Q3Object_Dispose(view) }
        #expect(Q3Object_IsWritable(string, file) == kQ3True)
        #expect(Q3Object_IsWritable(view, file) == kQ3False)
    }

    // MARK: Math

    @Test func matricesAreRowMajorForRowVectors() {
        var m = TQ3Matrix4x4()
        _ = Q3Matrix4x4_SetTranslate(&m, 1, 2, 3)
        #expect(m.value.3.0 == 1 && m.value.3.1 == 2 && m.value.3.2 == 3 && m.value.0.3 == 0)

        // QuickDraw 3D 1.6's rotation, from its own run of Quesa's math test.
        _ = Q3Matrix4x4_SetRotate_XYZ(&m, .pi / 6, .pi / 5, .pi / 4)
        expect(m.value.0.0, 0.572061)
        expect(m.value.0.2, -0.587785)
        expect(m.value.2.1, 0.00639007)

        var p = TQ3Point3D(x: 1, y: 0, z: 0), result = TQ3Point3D()
        _ = Q3Matrix4x4_SetTranslate(&m, 1, 2, 3)
        _ = Q3Point3D_Transform(&p, &m, &result)
        #expect(result.x == 2 && result.y == 2 && result.z == 3)
    }

    @Test func resultsMayBeAnInput() {
        let v1 = UnsafeMutablePointer<TQ3Vector3D>.allocate(capacity: 1)
        defer { v1.deallocate() }
        v1.initialize(to: TQ3Vector3D(x: 1, y: 2, z: 3))
        var v2 = TQ3Vector3D(x: 4, y: 5, z: 6)
        #expect(Q3Vector3D_Cross(v1, &v2, v1) == v1)
        #expect(v1.pointee.x == -3 && v1.pointee.y == 6 && v1.pointee.z == -3)
    }

    /// 1.6 treats a rational point's coordinates all alike, w too, where Quesa divides by w first.
    @Test func rationalPointsAreTakenAsTheyAreAs16Does() {
        var p1 = TQ3RationalPoint3D(x: 5, y: 10, w: 5), p2 = TQ3RationalPoint3D(x: 40, y: 60, w: 10)
        expect(Q3RationalPoint3D_Distance(&p1, &p2), 61.2372)

        var q1 = TQ3RationalPoint4D(x: 5, y: 10, z: 15, w: 5), q2 = TQ3RationalPoint4D(x: 110, y: 220, z: 330, w: 10)
        var ratio = TQ3RationalPoint4D()
        _ = Q3RationalPoint4D_RRatio(&q1, &q2, 3, 7, &ratio)
        #expect(ratio.x == 78.5 && ratio.y == 157 && ratio.z == 235.5 && ratio.w == 8.5)

        var points = [TQ3RationalPoint3D(x: 1, y: 2, w: 1), TQ3RationalPoint3D(x: 20, y: 40, w: 2),
                      TQ3RationalPoint3D(x: 300, y: 600, w: 3), TQ3RationalPoint3D(x: 4000, y: 8000, w: 4)]
        var weights: [Float] = [1, 2, 3, 4], combination = TQ3RationalPoint3D()
        _ = Q3RationalPoint3D_AffineComb(&points, &weights, 4, &combination)
        expect(combination.x, 1694.1)
        expect(combination.w, 3)
    }

    /// Arrays a struct size apart, as the points of vertices with attributes are.
    struct Vertex {
        var point: TQ3Point3D
        var tag: Int64
    }

    @Test func arraysAreReadAndWrittenWithTheirStructSize() {
        var vertices = [Vertex(point: TQ3Point3D(x: 1, y: 0, z: 0), tag: 1),
                        Vertex(point: TQ3Point3D(x: 0, y: -2, z: 4), tag: 2)]
        var m = TQ3Matrix4x4()
        _ = Q3Matrix4x4_SetTranslate(&m, 10, 20, 30)
        let size = TQ3Uns32(MemoryLayout<Vertex>.stride)
        let status = vertices.withUnsafeMutableBytes { bytes in
            let points = bytes.baseAddress!.assumingMemoryBound(to: TQ3Point3D.self)
            return Q3Point3D_To3DTransformArray(points, &m, points, 2, size, size)
        }
        #expect(status == kQ3Success)
        #expect(vertices[1].point.y == 18 && vertices[1].point.z == 34 && vertices[1].tag == 2)

        var box = TQ3BoundingBox()
        vertices.withUnsafeBytes { bytes in
            _ = Q3BoundingBox_SetFromPoints3D(&box, bytes.baseAddress!.assumingMemoryBound(to: TQ3Point3D.self), 2, size)
        }
        #expect(box.min.x == 10 && box.max.x == 11 && box.min.y == 18 && box.isEmpty == kQ3False)
    }

    /// 1.6 fits a sphere to rational points as to the points they stand for; Quesa grows it point by point.
    @Test func sphereOfRationalPointsIsFitted() {
        var points = [TQ3RationalPoint4D(x: 1, y: 0, z: 0, w: 1), TQ3RationalPoint4D(x: 0, y: 2, z: 0, w: 2),
                      TQ3RationalPoint4D(x: 0, y: 0, z: 3, w: 3), TQ3RationalPoint4D(x: -4, y: 0, z: 0, w: 4),
                      TQ3RationalPoint4D(x: 0, y: -5, z: 0, w: 5), TQ3RationalPoint4D(x: 0, y: 0, z: -6, w: 6)]
        var sphere = TQ3BoundingSphere()
        _ = Q3BoundingSphere_SetFromRationalPoints4D(&sphere, &points, 6, TQ3Uns32(MemoryLayout<TQ3RationalPoint4D>.stride))
        expect(sphere.radius, 1)
        expect(sphere.origin.x, 0)
        #expect(sphere.isEmpty == kQ3False)
    }
}
