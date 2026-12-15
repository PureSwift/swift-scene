import CQuickDraw3D
import Synchronization
import Testing
@testable import SceneQuickDraw3D
import SceneQuickDraw3DABI

/// A class with no methods.
private let noMethods: TQ3MetaHandler = { _ in nil }

/// The names QuickDraw 3D 1.5 had for what 1.6 does another way.
@Suite(.serialized) struct Version15FunctionTests {

    @Test func elementsAndAttributesKeepTheProgramsTypes() throws {
        let elementType = TQ3ElementType(0x7465_7374), attributeType = TQ3AttributeType(0x7465_7361)
        let element = try #require(Q3ElementClass_Register(elementType, "Test:Old element", 4, noMethods))
        let attribute = try #require(Q3AttributeClass_Register(attributeType, "Test:Old attribute", 8, noMethods))
        defer {
            _ = Q3ObjectClass_Unregister(element)
            _ = Q3ObjectClass_Unregister(attribute)
        }
        var size: TQ3Uns32 = 0
        #expect(Q3ElementType_GetElementSize(elementType, &size) == kQ3Success && size == 4)
        #expect(Q3XObjectHierarchy_FindClassByType(elementType) == element)

        let set = try #require(Q3AttributeSet_New())
        defer { _ = Q3Object_Dispose(set) }
        var value = 2.5, back = 0.0
        #expect(Q3AttributeSet_Add(set, attributeType, &value) == kQ3Success)
        #expect(Q3AttributeSet_Get(set, attributeType, &back) == kQ3Success && back == 2.5)

        Q3ErrorManager.withOwnState {
            // A built-in attribute's type, and one that's taken.
            #expect(Q3AttributeClass_Register(TQ3AttributeType(kQ3AttributeTypeDiffuseColor.rawValue), "Test:Refused", 4, noMethods) == nil)
            #expect(Q3ElementClass_Register(elementType, "Test:Refused too", 4, noMethods) == nil)
        }
    }

    @Test func builtInClassesAreFoundByType() throws {
        let box = try #require(Q3XObjectHierarchy_FindClassByType(kQ3GeometryTypeBox))
        #expect(Q3XObjectHierarchy_FindClassByType(kQ3GeometryTypeBox) == box)
        #expect(Q3XObjectClass_GetLeafType(box) == kQ3GeometryTypeBox)
        #expect(Q3XObjectHierarchy_FindClassByType(0x3F3F_3F3F) == nil)
    }

    @Test func quaternionsHaveTwoSetsOfNames() {
        var a = TQ3Quaternion(), b = TQ3Quaternion()
        _ = Q3Quaternion_SetRotateXYZ(&a, 0.1, 0.2, 0.3)
        _ = Q3Quaternion_SetRotate_XYZ(&b, 0.1, 0.2, 0.3)
        #expect(a.w == b.w && a.x == b.x && a.y == b.y && a.z == b.z)
        _ = Q3Quaternion_SetRotateX(&a, 1)
        #expect(a.x != 0 && a.y == 0 && a.z == 0)
        _ = Q3Quaternion_SetRotateY(&a, 1)
        #expect(a.x == 0 && a.y != 0 && a.z == 0)
        _ = Q3Quaternion_SetRotateZ(&a, 1)
        #expect(a.x == 0 && a.y == 0 && a.z != 0)
    }

    /// `Q3Pick_GetHitData`: all a hit has at once, freed by `Q3Hit_EmptyData`.
    @Test func aHitsDataComesInOneStructure() throws {
        let view = try #require(Q3View_New()), box = try #require(unitBox())
        var camera = TQ3OrthographicCameraData()
        camera.cameraData.placement = TQ3CameraPlacement(cameraLocation: TQ3Point3D(x: 0.5, y: 0.5, z: 5),
                                                         pointOfInterest: TQ3Point3D(x: 0.5, y: 0.5, z: 0), upVector: TQ3Vector3D(x: 0, y: 1, z: 0))
        camera.cameraData.range = TQ3CameraRange(hither: 1, yon: 20)
        camera.cameraData.viewPort = TQ3CameraViewPort(origin: TQ3Point2D(x: -1, y: 1), width: 2, height: 2)
        (camera.left, camera.top, camera.right, camera.bottom) = (-2, 2, 2, -2)
        let cameraObject = try #require(Q3OrthographicCamera_New(&camera))
        var ray = TQ3WorldRayPickData()
        ray.data = TQ3PickData(sort: kQ3PickSortNearToFar, mask: 0x1FF, numHitsToReturn: 1)
        ray.ray = TQ3Ray3D(origin: TQ3Point3D(x: 0.5, y: 0.5, z: 5), direction: TQ3Vector3D(x: 0, y: 0, z: -1))
        let pick = try #require(Q3WorldRayPick_New(&ray))
        defer { for object in [view, box, cameraObject, pick] { _ = Q3Object_Dispose(object) } }
        #expect(Q3View_SetCamera(view, cameraObject) == kQ3Success)
        #expect(Q3View_StartPicking(view, pick) == kQ3Success)
        #expect(Q3Object_Submit(box, view) == kQ3Success)
        #expect(Q3View_EndPicking(view) == kQ3ViewStatusDone)
        var count: TQ3Uns32 = 0
        #expect(Q3Pick_GetNumHits(pick, &count) == kQ3Success && count == 1)

        var hit = TQ3HitData()
        #expect(Q3Pick_GetHitData(pick, 0, &hit) == kQ3Success)
        #expect(hit.object == box && hit.validMask & TQ3PickDetail(kQ3PickDetailMaskXYZ.rawValue) != 0)
        #expect(abs(hit.xyz.z - 1) < 1e-4 && abs(hit.distance - 4) < 1e-4)
        #expect(hit.localToWorldMatrix.value.0.0 == 1)
        #expect(Q3Hit_EmptyData(&hit) == kQ3Success && hit.object == nil)
        #expect(Q3Pick_GetHitData(pick, 1, &hit) == kQ3Failure)
    }

    /// An object whose traverse method submits no data is written empty, with no write method to call.
    @Test func objectsWithNoDataAreWrittenEmpty() throws {
        var type = kQ3ObjectTypeInvalid
        let handler: TQ3XMetaHandler = { method in
            guard method == TQ3XMethodType(bitPattern: kQ3XMethodTypeObjectTraverse) else { return nil }
            let traverse: TQ3XObjectTraverseMethod = { _, _, _ in kQ3Success }
            return unsafeBitCast(traverse, to: TQ3XFunctionPointer.self)
        }
        let objectClass = try #require(Q3XObjectHierarchy_RegisterClass(kQ3ObjectTypeShared, &type, "Test:Marker", handler, nil, 0, 0))
        let object = try #require(Q3XObjectHierarchy_NewObject(objectClass, nil))
        let storage = try #require(Q3MemoryStorage_New(nil, 0)), file = try #require(Q3File_New()), view = try #require(Q3View_New())
        #expect(Q3File_SetStorage(file, storage) == kQ3Success)
        #expect(Q3File_OpenWrite(file, TQ3FileMode(kQ3FileModeText.rawValue)) == kQ3Success)
        #expect(Q3View_StartWriting(view, file) == kQ3Success && Q3Object_Submit(object, view) == kQ3Success)
        #expect(Q3View_EndWriting(view) == kQ3ViewStatusDone && Q3File_Close(file) == kQ3Success)
        var size: TQ3Uns32 = 0, read: TQ3Uns32 = 0
        _ = Q3Storage_GetSize(storage, &size)
        var bytes = [UInt8](repeating: 0, count: Int(size))
        _ = Q3Storage_GetData(storage, 0, size, &bytes, &read)
        #expect(String(decoding: bytes, as: UTF8.self).contains("Test:Marker"))
        for object in [object, storage, file, view] { _ = Q3Object_Dispose(object) }
        #expect(Q3XObjectHierarchy_UnregisterClass(objectClass) == kQ3Success)
    }
}
