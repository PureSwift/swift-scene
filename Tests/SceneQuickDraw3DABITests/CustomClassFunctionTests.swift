import CQuickDraw3D
import Synchronization
import Testing
@testable import SceneQuickDraw3D
import SceneQuickDraw3DABI

// A C program's element, a weight, and its class, a thing: the methods it registers, as a C program writes them.

private struct Weight {
    var grams: Float
    var grade: UInt16
}

private struct Thing {
    var count: Int32
    var mass: Double
}

/// The types and class the methods need, which they learn once registered.
private let weightType = Mutex<TQ3ElementType>(0)
private let thingClass = Mutex<UInt>(0)
private let deletedThings = Mutex(0)
private let readNames = Mutex<[String]>([])

private func method(_ type: TQ3XMethodType, _ value: Int32) -> Bool { type == TQ3XMethodType(bitPattern: value) }

private let traverseWeight: TQ3XObjectTraverseMethod = { _, data, view in
    Q3XView_SubmitWriteData(view, TQ3Size(MemoryLayout<Weight>.size), data, nil)
}

private let writeWeight: TQ3XObjectWriteMethod = { data, file in
    let weight = data.load(as: Weight.self)
    guard Q3Float32_Write(weight.grams, file) == kQ3Success else { return kQ3Failure }
    return Q3Uns16_Write(weight.grade, file)
}

private let readWeight: TQ3XObjectReadDataMethod = { parent, file in
    var weight = Weight(grams: 0, grade: 0)
    guard Q3Float32_Read(&weight.grams, file) == kQ3Success, Q3Uns16_Read(&weight.grade, file) == kQ3Success,
          Q3File_IsEndOfData(file) == kQ3True else { return kQ3Failure }
    return Q3Set_Add(parent, weightType.withLock { $0 }, &weight)
}

private let weightHandler: TQ3XMetaHandler = { type in
    if method(type, kQ3XMethodTypeObjectTraverse) { return unsafeBitCast(traverseWeight, to: TQ3XFunctionPointer.self) }
    if method(type, kQ3XMethodTypeObjectWrite) { return unsafeBitCast(writeWeight, to: TQ3XFunctionPointer.self) }
    if method(type, kQ3XMethodTypeObjectReadData) { return unsafeBitCast(readWeight, to: TQ3XFunctionPointer.self) }
    return nil
}

private let newThing: TQ3XObjectNewMethod = { _, privateData, parameters in
    if let parameters { privateData!.copyMemory(from: parameters, byteCount: MemoryLayout<Thing>.size) }
    return kQ3Success
}

private let deleteThing: TQ3XObjectDeleteMethod = { _, _ in deletedThings.withLock { $0 += 1 } }

private let traverseThing: TQ3XObjectTraverseMethod = { _, data, view in
    Q3XView_SubmitWriteData(view, TQ3Size(MemoryLayout<Thing>.size), data, nil)
}

private let writeThing: TQ3XObjectWriteMethod = { data, file in
    let thing = data.load(as: Thing.self)
    guard Q3Int32_Write(thing.count, file) == kQ3Success, Q3Float64_Write(thing.mass, file) == kQ3Success else {
        return kQ3Failure
    }
    return Q3String_Write("thing", file)
}

private let readThing: TQ3XObjectReadMethod = { file in
    let objectClass = OpaquePointer(bitPattern: thingClass.withLock { $0 })!
    guard let object = Q3XObjectHierarchy_NewObject(objectClass, nil),
          let data = Q3XObjectClass_GetPrivate(objectClass, object) else { return nil }
    let thing = data.assumingMemoryBound(to: Thing.self)
    var length: TQ3Uns32 = 0
    var name = [CChar](repeating: 0, count: 64)
    guard Q3Int32_Read(&thing.pointee.count, file) == kQ3Success, Q3Float64_Read(&thing.pointee.mass, file) == kQ3Success,
          Q3String_Read(nil, &length, file) == kQ3Success, Q3String_Read(&name, &length, file) == kQ3Success else {
        _ = Q3Object_Dispose(object)
        return nil
    }
    readNames.withLock { $0.append(String(cString: name) + " \(length)") }
    return object
}

private let thingHandler: TQ3XMetaHandler = { type in
    if type == kQ3XMethodTypeObjectNew { return unsafeBitCast(newThing, to: TQ3XFunctionPointer.self) }
    if type == kQ3XMethodTypeObjectDelete { return unsafeBitCast(deleteThing, to: TQ3XFunctionPointer.self) }
    if type == kQ3XMethodTypeObjectClassVersion { return unsafeBitCast(UInt(0x0102), to: TQ3XFunctionPointer.self) }
    if method(type, kQ3XMethodTypeObjectTraverse) { return unsafeBitCast(traverseThing, to: TQ3XFunctionPointer.self) }
    if method(type, kQ3XMethodTypeObjectWrite) { return unsafeBitCast(writeThing, to: TQ3XFunctionPointer.self) }
    if method(type, kQ3XMethodTypeObjectRead) { return unsafeBitCast(readThing, to: TQ3XFunctionPointer.self) }
    return nil
}

/// Classes and elements a C program registers, written through a writing loop with QD3DIO.h's primitives and read
/// back.
@Suite(.serialized) struct CustomClassFunctionTests {

    /// Writes the objects to memory in a writing loop, and reads them back.
    private func roundTrip(_ objects: [TQ3Object]) throws -> [TQ3Object] {
        let storage = try #require(Q3MemoryStorage_New(nil, 0)), file = try #require(Q3File_New())
        let view = try #require(Q3View_New())
        defer { for object in [storage, file, view] { _ = Q3Object_Dispose(object) } }
        #expect(Q3File_SetStorage(file, storage) == kQ3Success)
        #expect(Q3File_OpenWrite(file, TQ3FileMode(kQ3FileModeNormal.rawValue)) == kQ3Success)
        #expect(Q3View_StartWriting(view, file) == kQ3Success)
        for object in objects { #expect(Q3Object_Submit(object, view) == kQ3Success) }
        #expect(Q3View_EndWriting(view) == kQ3ViewStatusDone)
        #expect(Q3File_Close(file) == kQ3Success)

        var mode: TQ3FileMode = 0
        #expect(Q3File_OpenRead(file, &mode) == kQ3Success)
        var read: [TQ3Object] = []
        while Q3File_IsEndOfFile(file) == kQ3False, let object = Q3File_ReadObject(file) { read.append(object) }
        #expect(Q3File_Close(file) == kQ3Success)
        return read
    }

    @Test func elementsAreWrittenAndReadByTheirMethods() throws {
        var type: TQ3ElementType = 0
        _ = try #require(Q3XElementClass_Register(&type, "Test:Weight", TQ3Uns32(MemoryLayout<Weight>.size), weightHandler))
        weightType.withLock { $0 = type }

        var data = TQ3BoxData(origin: TQ3Point3D(), orientation: TQ3Vector3D(x: 1, y: 0, z: 0),
                              majorAxis: TQ3Vector3D(x: 0, y: 1, z: 0), minorAxis: TQ3Vector3D(x: 0, y: 0, z: 1),
                              faceAttributeSet: nil, boxAttributeSet: nil)
        let box = try #require(Q3Box_New(&data))
        defer { _ = Q3Object_Dispose(box) }
        var weight = Weight(grams: 12.5, grade: 3)
        #expect(Q3Shape_AddElement(box, type, &weight) == kQ3Success)

        let read = try roundTrip([box])
        defer { for object in read { _ = Q3Object_Dispose(object) } }
        try #require(read.count == 1)
        var out = Weight(grams: 0, grade: 0)
        #expect(Q3Shape_GetElement(read[0], type, &out) == kQ3Success)
        #expect(out.grams == 12.5 && out.grade == 3)
    }

    @Test func classesMakeWriteAndReadTheirObjects() throws {
        var type = kQ3ObjectTypeInvalid
        let objectClass = try #require(Q3XObjectHierarchy_RegisterClass(kQ3ObjectTypeShared, &type, "Test:Thing",
                                                                        thingHandler, nil, 0, TQ3Uns32(MemoryLayout<Thing>.size)))
        thingClass.withLock { $0 = UInt(bitPattern: objectClass) }
        #expect(type < 0 && Q3XObjectClass_GetLeafType(objectClass) == type)
        var version: TQ3XObjectClassVersion = 0
        #expect(Q3XObjectHierarchy_GetClassVersion(type, &version) == kQ3Success && version == 0x0102)
        #expect(Q3XObjectHierarchy_GetClassVersion(kQ3GeometryTypeBox, &version) == kQ3Success && version == 0)

        var thing = Thing(count: 7, mass: 2.25)
        let object = try #require(Q3XObjectHierarchy_NewObject(objectClass, &thing))
        #expect(Q3Object_GetLeafType(object) == type && Q3Object_IsType(object, kQ3ObjectTypeShared) == kQ3True)
        #expect(Q3Shared_GetType(object) == type)
        #expect(Q3XObject_GetClass(object) == objectClass)
        let privateData = try #require(Q3XObjectClass_GetPrivate(objectClass, object))
        #expect(privateData.load(as: Thing.self).count == 7)

        let copy = try #require(Q3Object_Duplicate(object))
        #expect(Q3XObjectClass_GetPrivate(objectClass, copy)?.load(as: Thing.self).mass == 2.25)
        deletedThings.withLock { $0 = 0 }
        _ = Q3Object_Dispose(copy)
        #expect(deletedThings.withLock { $0 } == 1)

        readNames.withLock { $0 = [] }
        let read = try roundTrip([object])
        _ = Q3Object_Dispose(object)
        try #require(read.count == 1)
        #expect(Q3Object_GetLeafType(read[0]) == type)
        let readThing = try #require(Q3XObjectClass_GetPrivate(objectClass, read[0])).load(as: Thing.self)
        #expect(readThing.count == 7 && readThing.mass == 2.25)
        #expect(readNames.withLock { $0 } == ["thing 5"])
        _ = Q3Object_Dispose(read[0])

        Q3ErrorManager.withOwnState {
            var data: TQ3Uns32 = 0
            // Outside a read method there's no object's data to read.
            #expect(Q3Uns32_Read(&data, objectClass) == kQ3Failure)
            #expect(Q3Size_Pad(5) == 8 && Q3Size_Pad(8) == 8)
        }
    }

    @Test func classesAreTakenOutAgain() throws {
        var type = kQ3ObjectTypeInvalid
        let parent = try #require(Q3XObjectHierarchy_RegisterClass(kQ3SharedTypeShape, &type, "Test:Parent",
                                                                   { _ in nil }, nil, 0, 0))
        var childType = kQ3ObjectTypeInvalid
        let child = try #require(Q3XObjectHierarchy_RegisterClass(type, &childType, "Test:Child", { _ in nil }, nil, 0, 4))
        let object = try #require(Q3XObjectHierarchy_NewObject(child, nil))
        #expect(Q3Object_IsType(object, type) == kQ3True && Q3Shape_GetType(object) == type)
        _ = Q3Object_Dispose(object)
        Q3ErrorManager.withOwnState {
            #expect(Q3XObjectHierarchy_UnregisterClass(parent) == kQ3Failure)
            var other = kQ3ObjectTypeInvalid
            #expect(Q3XObjectHierarchy_RegisterClass(kQ3GeometryTypeBox, &other, "Test:Refused", { _ in nil }, nil, 0, 0) == nil)
        }
        #expect(Q3XObjectHierarchy_UnregisterClass(child) == kQ3Success)
        #expect(Q3XObjectHierarchy_UnregisterClass(parent) == kQ3Success)
        #expect(Q3ObjectHierarchy_IsTypeRegistered(type) == kQ3False)
    }
}
