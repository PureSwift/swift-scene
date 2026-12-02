import CQuickDraw3D
import Testing
@testable import SceneQuickDraw3D
import SceneQuickDraw3DABI

/// Objects, groups, storage and files through their C functions, as a C program holds them: by handle, with a
/// reference for each handle it was given.
@Suite struct ObjectFunctionTests {

    // MARK: Objects

    @Test func referencesAreCountedThroughHandles() throws {
        let group = try #require(Q3Group_New())
        #expect(Q3Shared_IsReferenced(group) == kQ3False)
        let again = try #require(Q3Shared_GetReference(group))
        #expect(again == group && Q3Shared_IsReferenced(group) == kQ3True)
        #expect(Q3Object_Dispose(again) == kQ3Success && Q3Shared_IsReferenced(group) == kQ3False)

        // A group holds a reference to what it holds, and hands one out with what it returns.
        let push = try #require(Q3Push_New())
        #expect(Q3Group_AddObject(group, push) != nil)
        #expect(Q3Shared_IsReferenced(push) == kQ3True)
        #expect(Q3Object_Dispose(push) == kQ3Success)
        var position: TQ3GroupPosition?
        var held: TQ3Object?
        #expect(Q3Group_GetFirstPosition(group, &position) == kQ3Success)
        #expect(Q3Group_GetPositionObject(group, try #require(position), &held) == kQ3Success && held == push)
        #expect(Q3Shared_IsReferenced(push) == kQ3True)
        #expect(Q3Object_Dispose(try #require(held)) == kQ3Success)
        #expect(Q3Object_Dispose(group) == kQ3Success)
        #expect(Q3Object_Dispose(nil) == kQ3Failure)
    }

    @Test func typesAreAnsweredLevelByLevel() throws {
        let group = try #require(Q3OrderedDisplayGroup_New())
        defer { _ = Q3Object_Dispose(group) }
        #expect(Q3Object_GetType(group) == kQ3ObjectTypeShared)
        #expect(Q3Shared_GetType(group) == kQ3SharedTypeShape)
        #expect(Q3Shape_GetType(group) == kQ3ShapeTypeGroup)
        #expect(Q3Group_GetType(group) == kQ3GroupTypeDisplay)
        #expect(Q3DisplayGroup_GetType(group) == kQ3DisplayGroupTypeOrdered)
        #expect(Q3Object_GetLeafType(group) == kQ3DisplayGroupTypeOrdered)
        #expect(Q3Object_IsType(group, kQ3ShapeTypeGroup) == kQ3True && Q3Object_IsDrawable(group) == kQ3True)

        let push = try #require(Q3Push_New())
        defer { _ = Q3Object_Dispose(push) }
        #expect(Q3Shape_GetType(push) == kQ3ShapeTypeStateOperator)
        #expect(Q3Object_GetLeafType(push) == kQ3StateOperatorTypePush)
        #expect(Q3Object_IsType(push, kQ3StateOperatorTypePop) == kQ3False)

        let plain = try #require(Q3Group_New())
        defer { _ = Q3Object_Dispose(plain) }
        #expect(Q3Group_GetType(plain) == kQ3ObjectTypeInvalid)
    }

    @Test func anObjectOfTheWrongClassIsAnError() throws {
        try Q3ErrorManager.withOwnState {
            let group = try #require(Q3Group_New())
            defer { _ = Q3Object_Dispose(group) }
            var state: TQ3DisplayGroupState = 0
            #expect(Q3DisplayGroup_GetState(group, &state) == kQ3Failure)
            #expect(Q3Error_Get(nil) == kQ3ErrorInvalidObjectType)
            #expect(Q3Storage_GetType(group) == kQ3ObjectTypeInvalid)
        }
    }

    // MARK: Groups

    /// A position names its object's place as others come and go, as a game keeping a light's position relies on.
    @Test func positionsOutliveChangesAroundThem() throws {
        let group = try #require(Q3Group_New())
        defer { _ = Q3Object_Dispose(group) }
        let objects = try (0..<3).map { _ in try #require(Q3Push_New()) }
        let positions = try objects.map { try #require(Q3Group_AddObject(group, $0)) }
        for object in objects { _ = Q3Object_Dispose(object) }

        let removed = try #require(Q3Group_RemovePosition(group, positions[1]))
        #expect(removed == objects[1] && Q3Shared_IsReferenced(removed) == kQ3False)
        #expect(Q3Object_Dispose(removed) == kQ3Success)

        var position: TQ3GroupPosition? = positions[0]
        #expect(Q3Group_GetNextPosition(group, &position) == kQ3Success && position == positions[2])
        let pop = try #require(Q3Pop_New())
        let before = try #require(Q3Group_AddObjectBefore(group, positions[2], pop))
        _ = Q3Object_Dispose(pop)
        #expect(Q3Group_GetPreviousPosition(group, &position) == kQ3Success && position == before)

        var held: TQ3Object?
        #expect(Q3Group_GetPositionObject(group, positions[2], &held) == kQ3Success && held == objects[2])
        _ = Q3Object_Dispose(try #require(held))

        position = positions[2]
        #expect(Q3Group_GetNextPosition(group, &position) == kQ3Success && position == nil)
        var count: TQ3Uns32 = 0
        #expect(Q3Group_CountObjects(group, &count) == kQ3Success && count == 3)

        // A removed position is no longer the group's.
        try Q3ErrorManager.withOwnState {
            #expect(Q3Group_RemovePosition(group, positions[1]) == nil)
            #expect(Q3Error_Get(nil) == kQ3ErrorInvalidPositionForGroup)
        }
    }

    @Test func positionsAreFoundByType() throws {
        let group = try #require(Q3Group_New())
        defer { _ = Q3Object_Dispose(group) }
        let objects = try [Q3Push_New(), Q3Pop_New(), Q3Push_New(), Q3Pop_New()].map { try #require($0) }
        let positions = try objects.map { try #require(Q3Group_AddObject(group, $0)) }
        for object in objects { _ = Q3Object_Dispose(object) }

        var position: TQ3GroupPosition?
        #expect(Q3Group_GetFirstPositionOfType(group, kQ3StateOperatorTypePop, &position) == kQ3Success)
        #expect(position == positions[1])
        #expect(Q3Group_GetNextPositionOfType(group, kQ3StateOperatorTypePop, &position) == kQ3Success)
        #expect(position == positions[3])
        #expect(Q3Group_GetNextPositionOfType(group, kQ3StateOperatorTypePop, &position) == kQ3Success && position == nil)
        #expect(Q3Group_GetLastPositionOfType(group, kQ3StateOperatorTypePush, &position) == kQ3Success)
        #expect(position == positions[2])
        #expect(Q3Group_GetPreviousPositionOfType(group, kQ3StateOperatorTypePush, &position) == kQ3Success)
        #expect(position == positions[0])
        #expect(Q3Group_GetPreviousPositionOfType(group, kQ3StateOperatorTypePush, &position) == kQ3Success)
        #expect(position == nil)
        #expect(Q3Group_GetLastObjectPosition(group, objects[1], &position) == kQ3Success && position == positions[1])

        var count: TQ3Uns32 = 0
        #expect(Q3Group_CountObjectsOfType(group, kQ3StateOperatorTypePush, &count) == kQ3Success && count == 2)
        #expect(Q3Group_EmptyObjectsOfType(group, kQ3StateOperatorTypePush) == kQ3Success)
        #expect(Q3Group_GetFirstPosition(group, &position) == kQ3Success && position == positions[1])
        #expect(Q3Group_EmptyObjects(group) == kQ3Success)
        #expect(Q3Group_GetFirstPosition(group, &position) == kQ3Success && position == nil)
    }

    @Test func displayGroupsKeepTheirStateAndBox() throws {
        let group = try #require(Q3DisplayGroup_New())
        defer { _ = Q3Object_Dispose(group) }
        var state: TQ3DisplayGroupState = 0
        #expect(Q3DisplayGroup_GetState(group, &state) == kQ3Success)
        #expect(state == Q3DisplayGroupState.default.rawValue)

        var box = TQ3BoundingBox(min: TQ3Point3D(x: -1, y: -2, z: -3), max: TQ3Point3D(x: 1, y: 2, z: 3), isEmpty: kQ3False)
        var read = TQ3BoundingBox()
        #expect(Q3DisplayGroup_GetBoundingBox(group, &read) == kQ3Failure)
        #expect(Q3DisplayGroup_SetAndUseBoundingBox(group, &box) == kQ3Success)
        #expect(Q3DisplayGroup_GetBoundingBox(group, &read) == kQ3Success && read.max.z == 3)
        #expect(Q3DisplayGroup_RemoveBoundingBox(group) == kQ3Success)
        #expect(Q3DisplayGroup_GetState(group, &state) == kQ3Success)
        #expect(state & kQ3DisplayGroupStateMaskUseBoundingBox.rawValue == 0)
        #expect(Q3DisplayGroup_SetState(group, kQ3DisplayGroupStateMaskIsInline.rawValue) == kQ3Success)
        #expect(Q3DisplayGroup_GetState(group, &state) == kQ3Success && state == kQ3DisplayGroupStateMaskIsInline.rawValue)
    }

    // MARK: Storage

    /// `Q3MemoryStorage_GetBuffer`'s answers. Its header declares the buffer never null, so it's read through memory
    /// the call fills in.
    private func contents(of storage: TQ3StorageObject) -> (address: UnsafeMutablePointer<UInt8>, valid: TQ3Uns32, size: TQ3Uns32)? {
        let address = UnsafeMutablePointer<UnsafeMutablePointer<UInt8>>.allocate(capacity: 1)
        defer { address.deallocate() }
        var valid: TQ3Uns32 = 0, size: TQ3Uns32 = 0
        guard Q3MemoryStorage_GetBuffer(storage, address, &valid, &size) == kQ3Success else { return nil }
        return (address.pointee, valid, size)
    }

    /// `Q3MemoryStorage_NewBuffer` uses the caller's buffer in place, as Bugdom's textures rely on.
    @Test func aBorrowedBufferIsUsedInPlace() throws {
        var bytes: [UInt8] = [1, 2, 3, 4, 0, 0]
        try bytes.withUnsafeMutableBufferPointer { buffer in
            let storage = try #require(Q3MemoryStorage_NewBuffer(buffer.baseAddress, 4, 6))
            defer { _ = Q3Object_Dispose(storage) }
            #expect(Q3Storage_GetType(storage) == kQ3StorageTypeMemory)
            buffer[0] = 9

            var read = [UInt8](repeating: 0, count: 8), count: TQ3Uns32 = 0
            #expect(Q3Storage_GetData(storage, 0, 8, &read, &count) == kQ3Success && count == 4 && read[0] == 9)

            let got = try #require(contents(of: storage))
            #expect(got.address == buffer.baseAddress && got.valid == 4 && got.size == 6)

            // Writes stop at the end of the caller's buffer.
            var more: [UInt8] = [7, 7, 7], written: TQ3Uns32 = 0
            #expect(Q3Storage_SetData(storage, 4, 3, &more, &written) == kQ3Success && written == 2)
            #expect(buffer[5] == 7)
            #expect(Q3MemoryStorage_SetBuffer(storage, buffer.baseAddress, 6, 6) == kQ3Success)
        }
    }

    /// `Q3MemoryStorage_New` copies, and its own buffer may be changed in place through `Q3MemoryStorage_GetBuffer`.
    @Test func aCopiedBufferIsTheStoragesOwn() throws {
        var bytes: [UInt8] = [1, 2, 3]
        let storage = try #require(Q3MemoryStorage_New(&bytes, 3))
        defer { _ = Q3Object_Dispose(storage) }
        bytes[0] = 9

        let got = try #require(contents(of: storage))
        let own = got.address
        #expect(got.valid == 3 && own[0] == 1)
        own[1] = 8
        var read = [UInt8](repeating: 0, count: 3), count: TQ3Uns32 = 0
        #expect(Q3Storage_GetData(storage, 0, 3, &read, &count) == kQ3Success && read == [1, 8, 3])

        // It grows as it's written past its end.
        var more: [UInt8] = [4, 5], written: TQ3Uns32 = 0, size: TQ3Uns32 = 0
        #expect(Q3Storage_SetData(storage, 3, 2, &more, &written) == kQ3Success && written == 2)
        #expect(Q3Storage_GetSize(storage, &size) == kQ3Success && size == 5)
    }

    // MARK: Files

    /// Reading a 3DMF file's objects, as Bugdom reads its models.
    @Test func filesAreReadObjectByObject() throws {
        let group = Q3DisplayGroup()
        try group.add(Q3Box(Q3BoxData()))
        var bytes = try Q3Metafile.write([Q3Box(Q3BoxData()), group])

        let storage = try #require(Q3MemoryStorage_New(&bytes, TQ3Uns32(bytes.count)))
        let file = try #require(Q3File_New())
        defer { _ = Q3Object_Dispose(file) }
        #expect(Q3File_SetStorage(file, storage) == kQ3Success)
        #expect(Q3Object_Dispose(storage) == kQ3Success)

        var mode: TQ3FileMode = 0
        #expect(Q3File_OpenRead(file, &mode) == kQ3Success)
        var read: [TQ3Object] = []
        while Q3File_IsEndOfFile(file) == kQ3False, let object = Q3File_ReadObject(file) {
            read.append(object)
        }
        #expect(read.map(Q3Object_GetLeafType) == [kQ3GeometryTypeBox, kQ3GroupTypeDisplay])
        var count: TQ3Uns32 = 0
        #expect(Q3Group_CountObjects(read[1], &count) == kQ3Success && count == 1)
        #expect(Q3File_Close(file) == kQ3Success)
        for object in read { #expect(Q3Object_Dispose(object) == kQ3Success) }

        var held: TQ3StorageObject?
        #expect(Q3File_GetStorage(file, &held) == kQ3Success && held == storage)
        _ = Q3Object_Dispose(try #require(held))
    }
}
