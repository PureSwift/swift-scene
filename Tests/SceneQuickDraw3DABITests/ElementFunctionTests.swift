import CQuickDraw3D
import Synchronization
import Testing
@testable import SceneQuickDraw3D
import SceneQuickDraw3DABI

/// A tag a test program attaches to its sets: two numbers.
private struct Tag {
    var id: Int32
    var count: Int32
}

/// How often each test's delete method ran, by the tag's id.
private let deleted = Mutex<[Int32: Int]>([:])

private let deleteTag: TQ3XElementDeleteMethod = { element in
    let id = element.load(as: Tag.self).id
    deleted.withLock { $0[id, default: 0] += 1 }
    return kQ3Success
}

/// Adds one to the count on the way in, as a program's own copying might change what it keeps.
private let addTag: TQ3XElementCopyAddMethod = { from, to in
    var tag = from.load(as: Tag.self)
    tag.count += 1
    to.storeBytes(of: tag, as: Tag.self)
    return kQ3Success
}

private let plainHandler: TQ3XMetaHandler = { _ in nil }

private let countingHandler: TQ3XMetaHandler = { methodType in
    switch methodType {
    case kQ3XMethodTypeElementDelete: unsafeBitCast(deleteTag, to: TQ3XFunctionPointer.self)
    case kQ3XMethodTypeElementCopyAdd: unsafeBitCast(addTag, to: TQ3XFunctionPointer.self)
    default: nil
    }
}

/// An attribute that passes down: its metahandler answers the inherit method with true.
private let inheritingHandler: TQ3XMetaHandler = { methodType in
    methodType == kQ3XMethodTypeAttributeInherit ? unsafeBitCast(UInt(1), to: TQ3XFunctionPointer.self) : nil
}

/// Custom elements and attributes registered through QD3DSet.h, as a C program registers them.
@Suite struct ElementFunctionTests {

    private func register(_ name: String, _ handler: TQ3XMetaHandler, attribute: Bool = false) throws -> TQ3ElementType {
        var type: TQ3ElementType = 0
        let size = TQ3Uns32(MemoryLayout<Tag>.size)
        let elementClass = attribute ? Q3XAttributeClass_Register(&type, name, size, handler)
                                     : Q3XElementClass_Register(&type, name, size, handler)
        let registered = try #require(elementClass)
        var classType = kQ3ObjectTypeInvalid
        #expect(Q3XObjectClass_GetType(registered, &classType) == kQ3Success && classType == type)
        #expect(type < 0)
        return type
    }

    @Test func elementsAreCopiedInAndOutOfSets() throws {
        let type = try register("Test:Plain", plainHandler)
        var size: TQ3Uns32 = 0
        #expect(Q3XElementType_GetElementSize(type, &size) == kQ3Success && size == 8)
        var name = [CChar](repeating: 0, count: Int(kQ3StringMaximumLength))
        #expect(Q3ObjectHierarchy_GetStringFromType(type, &name) == kQ3Success && String(cString: name) == "Test:Plain")

        let set = try #require(Q3Set_New())
        defer { _ = Q3Object_Dispose(set) }
        var tag = Tag(id: 1, count: 7)
        #expect(Q3Set_Add(set, type, &tag) == kQ3Success)
        #expect(Q3Set_Contains(set, type) == kQ3True)
        var out = Tag(id: 0, count: 0)
        #expect(Q3Set_Get(set, type, &out) == kQ3Success && out.id == 1 && out.count == 7)

        let copy = try #require(Q3Object_Duplicate(set))
        tag.count = 9
        #expect(Q3Set_Add(set, type, &tag) == kQ3Success)
        #expect(Q3Set_Get(copy, type, &out) == kQ3Success && out.count == 7)
        _ = Q3Object_Dispose(copy)

        #expect(Q3Set_Clear(set, type) == kQ3Success && Q3Set_Contains(set, type) == kQ3False)
        Q3ErrorManager.withOwnState {
            #expect(Q3Set_Get(set, type, &out) == kQ3Failure)
            #expect(Q3Set_Add(set, 0x7171_7171, &tag) == kQ3Failure)
        }
    }

    @Test func aNameIsRegisteredOnce() throws {
        _ = try register("Test:Once", plainHandler)
        var type: TQ3ElementType = 0
        Q3ErrorManager.withOwnState {
            #expect(Q3XElementClass_Register(&type, "Test:Once", 4, plainHandler) == nil)
            #expect(Q3Error_Get(nil) == kQ3ErrorInvalidObjectName)
        }
    }

    @Test func theClassMethodsCopyAndDelete() throws {
        let type = try register("Test:Counting", countingHandler)
        let set = try #require(Q3Set_New())
        var tag = Tag(id: 2, count: 1)
        #expect(Q3Set_Add(set, type, &tag) == kQ3Success)
        var out = Tag(id: 0, count: 0)
        #expect(Q3Set_Get(set, type, &out) == kQ3Success && out.count == 2)

        // Replacing the element deletes the old one; a duplicate's copy is deleted with its set.
        #expect(Q3Set_Add(set, type, &tag) == kQ3Success)
        #expect(deleted.withLock { $0[2] } == 1)
        let copy = try #require(Q3Object_Duplicate(set))
        _ = Q3Object_Dispose(copy)
        #expect(deleted.withLock { $0[2] } == 2)
        _ = Q3Object_Dispose(set)
        #expect(deleted.withLock { $0[2] } == 3)
    }

    @Test func shapesHoldElementsInTheirSets() throws {
        let type = try register("Test:OnShape", plainHandler)
        var data = TQ3BoxData(origin: TQ3Point3D(), orientation: TQ3Vector3D(x: 1, y: 0, z: 0),
                              majorAxis: TQ3Vector3D(x: 0, y: 1, z: 0), minorAxis: TQ3Vector3D(x: 0, y: 0, z: 1),
                              faceAttributeSet: nil, boxAttributeSet: nil)
        let box = try #require(Q3Box_New(&data))
        defer { _ = Q3Object_Dispose(box) }
        #expect(Q3Shape_ContainsElement(box, type) == kQ3False)
        var walk = TQ3ElementType(kQ3ElementTypeNone.rawValue)
        #expect(Q3Shape_GetNextElementType(box, &walk) == kQ3Success && walk == TQ3ElementType(kQ3ElementTypeNone.rawValue))

        var tag = Tag(id: 3, count: 4)
        #expect(Q3Shape_AddElement(box, type, &tag) == kQ3Success)
        #expect(Q3Shape_ContainsElement(box, type) == kQ3True)
        var out = Tag(id: 0, count: 0)
        #expect(Q3Shape_GetElement(box, type, &out) == kQ3Success && out.count == 4)
        #expect(Q3Shape_GetNextElementType(box, &walk) == kQ3Success && walk == type)
        #expect(Q3Shape_GetNextElementType(box, &walk) == kQ3Success && walk == TQ3ElementType(kQ3ElementTypeNone.rawValue))
        #expect(Q3Shape_ClearElement(box, type) == kQ3Success && Q3Shape_ContainsElement(box, type) == kQ3False)
        #expect(Q3Shape_AddElement(box, type, &tag) == kQ3Success && Q3Shape_EmptyElements(box) == kQ3Success)
        #expect(Q3Shape_ContainsElement(box, type) == kQ3False)
    }

    @Test func attributesPassDownAndAreReadInPlace() throws {
        let inheriting = try register("Test:Inherits", inheritingHandler, attribute: true)
        let staying = try register("Test:Stays", plainHandler, attribute: true)
        let parent = try #require(Q3AttributeSet_New()), child = try #require(Q3AttributeSet_New())
        let result = try #require(Q3AttributeSet_New())
        defer { for set in [parent, child, result] { _ = Q3Object_Dispose(set) } }

        #expect(Q3XAttributeSet_GetMask(parent) == TQ3XAttributeMask(kQ3XAttributeMaskNone))
        var tag = Tag(id: 4, count: 5)
        #expect(Q3AttributeSet_Add(parent, inheriting, &tag) == kQ3Success)
        #expect(Q3AttributeSet_Add(parent, staying, &tag) == kQ3Success)
        var color = TQ3ColorRGB(r: 1, g: 0.5, b: 0)
        #expect(Q3AttributeSet_Add(parent, TQ3AttributeType(kQ3AttributeTypeDiffuseColor.rawValue), &color) == kQ3Success)
        #expect(Q3XAttributeSet_GetMask(parent)
                == TQ3XAttributeMask(kQ3XAttributeMaskDiffuseColor) | TQ3XAttributeMask(kQ3XAttributeMaskCustomAttribute))

        #expect(Q3AttributeSet_Inherit(parent, child, result) == kQ3Success)
        #expect(Q3AttributeSet_Contains(result, inheriting) == kQ3True)
        #expect(Q3AttributeSet_Contains(result, staying) == kQ3False)

        let pointer = try #require(Q3XAttributeSet_GetPointer(parent, inheriting))
        pointer.storeBytes(of: Tag(id: 4, count: 6), as: Tag.self)
        var out = Tag(id: 0, count: 0)
        #expect(Q3AttributeSet_Get(parent, inheriting, &out) == kQ3Success && out.count == 6)
        let diffuse = try #require(Q3XAttributeSet_GetPointer(parent, TQ3AttributeType(kQ3AttributeTypeDiffuseColor.rawValue)))
        #expect(diffuse.load(as: TQ3ColorRGB.self).g == 0.5)
        #expect(Q3XAttributeSet_GetPointer(parent, TQ3AttributeType(kQ3AttributeTypeNormal.rawValue)) == nil)
    }
}
