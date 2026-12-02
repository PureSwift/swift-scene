import Foundation
import Testing
import SceneFormats
@testable import SceneQuickDraw3D

/// Storage objects and file objects: reading 3DMF object by object, and a view's writing loop.
@Suite struct FileTests {

    // MARK: Storage

    @Test func memoryStorageReadsAndGrows() throws {
        let storage = Q3MemoryStorage([1, 2, 3])
        #expect(storage.isType(.storage) && storage.leafType == .memoryStorage)
        #expect(try storage.size() == 3)
        #expect(try storage.data(at: 1, count: 5) == [2, 3])
        // As Quesa's: reading at the end fails.
        #expect(throws: Q3Error.endOfFile) { try storage.data(at: 3, count: 1) }

        #expect(try storage.setData([9, 9], at: 2) == 2)
        #expect(storage.bytes == [1, 2, 9, 9])
        // Past the end, the gap is zeros.
        try storage.setData([7], at: 6)
        #expect(storage.bytes == [1, 2, 9, 9, 0, 0, 7])

        let copy = try #require(try storage.duplicate() as? Q3MemoryStorage)
        storage.set([5])
        #expect(copy.bytes == [1, 2, 9, 9, 0, 0, 7] && storage.bytes == [5])
    }

    @Test func aFixedBufferTakesWhatFits() throws {
        let storage = Q3MemoryStorage(buffer: [0, 0, 0, 0], validSize: 1)
        #expect(try storage.size() == 1)
        #expect(try storage.setData([1, 2, 3, 4, 5], at: 1) == 3)
        #expect(storage.bytes == [0, 1, 2, 3])
        #expect(throws: Q3Error.wroteLessThanSize) { try storage.setData([1], at: 4) }
    }

    @Test func pathStorageReadsAndWritesAFile() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("Q3PathStorage-\(UUID().uuidString)").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        let storage = Q3PathStorage(path: path)
        #expect(storage.leafType == .pathStorage && storage.openness == .closed)
        #expect(throws: Q3Error.fileNotOpen) { try storage.size() }
        // A file that isn't there can't be opened for reading.
        #expect(throws: Q3Error.fileNotOpen) { try storage.open(forWriting: false) }

        try storage.open(forWriting: true)
        #expect(storage.openness == .readWrite)
        #expect(throws: Q3Error.fileAlreadyOpen) { try storage.open(forWriting: true) }
        #expect(throws: Q3Error.fileIsOpen) { try storage.set(path: path + "-other") }
        #expect(throws: Q3Error.fileIsOpen) { try storage.duplicate() }
        #expect(try storage.setData([1, 2, 3, 4], at: 0) == 4)
        try storage.close()

        try storage.open(forWriting: false)
        #expect(storage.openness == .read)
        #expect(try storage.size() == 4)
        #expect(try storage.data(at: 2, count: 8) == [3, 4])
        #expect(throws: Q3Error.fileModeRestriction) { try storage.setData([0], at: 0) }
        try storage.close()
        #expect(throws: Q3Error.fileNotOpen) { try storage.close() }
    }

    // MARK: Reading

    /// A file object over a memory storage of the objects, written as a metafile.
    private func file(_ objects: [Q3SharedObject], encoding: Metafile3D.Encoding = .binary(.bigEndian)) throws -> Q3File {
        try file(Q3Metafile.write(objects, encoding: encoding))
    }

    private func file(_ bytes: [UInt8]) throws -> Q3File {
        let file = Q3File()
        let storage = Q3MemoryStorage(bytes)
        try file.setStorage(storage)
        storage.dispose()
        return file
    }

    @Test func readsObjectByObject() throws {
        let file = try file([Q3Style(.backfacing(.remove)), Q3Box(Q3BoxData())])
        #expect(file.leafType == .file && !file.isOpen && file.version == nil)
        #expect(throws: Q3Error.fileNotOpen) { try file.readObject() }
        #expect(file.isEndOfFile)

        #expect(try file.openRead() == .normal)
        #expect(file.isOpen && file.version == 0x0001_0006)
        #expect(throws: Q3Error.fileAlreadyOpen) { try file.openRead() }
        #expect(throws: Q3Error.fileIsOpen) { try file.setStorage(nil) }

        #expect(file.nextObjectType() == .backfacingStyle)
        #expect(file.isNextObject(ofType: .style) && !file.isNextObject(ofType: .geometry))
        let style = try #require(try file.readObject() as? Q3Style)
        #expect(style.referenceCount == 1)
        #expect(file.isNextObject(ofType: .geometry) && file.nextObjectType() == .box)
        #expect(!file.isEndOfFile)
        let box = try #require(try file.readObject())
        #expect(box is Q3Box && box.referenceCount == 1)
        #expect(file.isEndOfFile && file.nextObjectType() == .invalid)
        #expect(try file.readObject() == nil)
        #expect(throws: Q3Error.endOfFile) { try file.skipObject() }

        try file.close()
        #expect(!file.isOpen)
        #expect(throws: Q3Error.fileNotOpen) { try file.close() }
    }

    @Test func skipsObjects() throws {
        let file = try file([Q3Style(.backfacing(.remove)), Q3Box(Q3BoxData())], encoding: .text)
        #expect(try file.openRead() == .text)
        _ = file.nextObjectType()
        try file.skipObject()
        #expect(try file.readObject() is Q3Box)
    }

    @Test func needsAStorageAndAMetafile() throws {
        #expect(throws: Q3Error.noStorageSetForFile) { try Q3File().openRead() }
        let file = try file(Array("not a metafile".utf8))
        #expect(throws: Q3Error.invalidMetafile) { try file.openRead() }
        #expect(!file.isOpen)
    }

    private func groupOfTwo() throws -> Q3DisplayGroup {
        let group = Q3DisplayGroup()
        group.state.remove(.isPicked)
        let inner = Q3OrderedDisplayGroup()
        _ = try inner.add(Q3Box(Q3BoxData()))
        _ = try group.add(Q3Box(Q3BoxData()))
        _ = try group.add(inner)
        return group
    }

    @Test func readsWholeGroups() throws {
        let file = try file([groupOfTwo()])
        try file.openRead()
        #expect(file.readGroupState == .wholeGroup)
        let group = try #require(try file.readObject() as? Q3DisplayGroup)
        #expect(group.objects.map(\.leafType) == [.box, .orderedDisplayGroup])
        #expect(file.isEndOfFile)
    }

    @Test func readsObjectsInGroups() throws {
        let file = try file([groupOfTwo(), Q3Box(Q3BoxData())])
        try file.openRead()
        file.readGroupState = .objectsInGroup
        var read: [Q3SharedObject] = []
        var inside: [Bool] = []
        while let object = try file.readObject() {
            read.append(object)
            inside.append(file.readGroupState.contains(.currentlyInsideGroup))
        }
        #expect(read.map(\.leafType) == [.displayGroup, .box, .orderedDisplayGroup, .box, .endGroup, .endGroup, .box])
        #expect(inside == [true, true, true, true, true, false, false])
        // The group comes empty, keeping its state.
        let group = try #require(read.first as? Q3DisplayGroup)
        #expect(group.count() == 0 && !group.state.contains(.isPicked))

        // Skipping a group passes it alone: its contents come next.
        try file.close()
        try file.openRead()
        file.readGroupState = .objectsInGroup
        try file.skipObject()
        #expect(file.nextObjectType() == .box)
    }

    // MARK: Unknown objects

    @Test func keepsUnknownBinaryObjects() throws {
        let code = MetafileObjectType("zzzz")
        let mystery = MetafileObject(type: code, data: .binary(BinaryMetafileData(bytes: [1, 2, 3, 4], byteOrder: .bigEndian)))
        let box = try Q3Metafile.metafile([Q3Box(Q3BoxData())]).objects
        let file = try file(Metafile3D(encoding: .binary(.bigEndian), objects: [mystery] + box).encoded())
        try file.openRead()
        #expect(file.nextObjectType() == .unknownBinary && file.isNextObject(ofType: .unknown))
        let unknown = try #require(try file.readObject() as? Q3UnknownBinary)
        #expect(unknown.objectType == Q3ObjectType("zzzz") && unknown.typeString == nil)
        #expect(unknown.contents == [1, 2, 3, 4] && unknown.byteOrder == .big)
        #expect(try file.readObject() is Q3Box)

        // Written back as it was read, in a file of its byte order.
        let written = try Metafile3D(Q3Metafile.write([unknown], encoding: .binary(.bigEndian)))
        #expect(written.objects.first?.type == code)
        if case .binary(let data) = written.objects.first?.data { #expect(Array(data.bytes) == [1, 2, 3, 4]) } else { Issue.record("Not binary") }
        #expect(try Q3Metafile.metafile([unknown], encoding: .binary(.littleEndian)).objects.isEmpty)
    }

    @Test func keepsUnknownTextObjects() throws {
        let mystery = MetafileObject(type: .custom("Mystery"), data: .text(["1", "\"two\"", "3.5"]))
        let file = try file(Metafile3D(encoding: .text, objects: [mystery]).encoded())
        try file.openRead()
        let unknown = try #require(try file.readObject() as? Q3UnknownText)
        #expect(unknown.objectName == "Mystery" && unknown.contents == "1 \"two\" 3.5")
        #expect(unknown.leafType == .unknownText)

        let written = try Metafile3D(Q3Metafile.write([unknown], encoding: .text))
        #expect(written.objects.first?.type == .custom("Mystery"))
        if case .text(let tokens) = written.objects.first?.data { #expect(tokens == ["1", "\"two\"", "3.5"]) } else { Issue.record("Not text") }
    }

    // MARK: Writing

    @Test(arguments: [Q3FileMode.normal, .swap, .text])
    func writesInAWritingLoop(_ mode: Q3FileMode) throws {
        let storage = Q3MemoryStorage([0xFF, 0xFF, 0xFF])
        let file = Q3File()
        try file.setStorage(storage)
        let view = Q3View()
        #expect(throws: Q3Error.fileNotOpen) { try view.startWriting(file) }
        #expect(throws: Q3Error.beginWriteNotCalled) { try view.endWriting() }

        try file.openWrite(mode)
        #expect(file.mode == mode && file.version == 0x0001_0006)
        let group = try groupOfTwo()
        try view.startWriting(file)
        #expect(view.mode == .writing)
        try view.submit(Q3Style(.fill(.edges)))
        try view.submit(group)
        #expect(try view.endWriting() == .done)
        #expect(view.mode == .idle)
        try file.close()

        let metafile = try Metafile3D(storage.bytes)
        let native: Metafile3D.ByteOrder = UInt16(1).littleEndian == 1 ? .littleEndian : .bigEndian
        switch mode {
        case .text: #expect(metafile.encoding == .text)
        case .swap: #expect(metafile.encoding == .binary(native == .littleEndian ? .bigEndian : .littleEndian))
        default: #expect(metafile.encoding == .binary(native))
        }
        let read = try Q3Metafile.read(metafile)
        #expect(read.map(\.leafType) == [.fillStyle, .displayGroup])
        #expect((read.last as? Q3Group)?.objects.map(\.leafType) == [.box, .orderedDisplayGroup])
        // The file let go of what it wrote.
        #expect(group.referenceCount == 1)
    }

    @Test func writesOnlyNormalFiles() throws {
        let file = Q3File()
        try file.setStorage(Q3MemoryStorage())
        #expect(throws: Q3Error.fileModeRestriction) { try file.openWrite(.database) }
        #expect(throws: Q3Error.fileModeRestriction) { try file.openWrite([.stream, .text]) }
        #expect(!file.isOpen)
    }

    @Test func cancellingWritesNothing() throws {
        let storage = Q3MemoryStorage()
        let file = Q3File()
        try file.setStorage(storage)
        try file.openWrite()
        file.write(Q3Box(Q3BoxData()))
        try file.cancel()
        #expect(storage.bytes.isEmpty && file.wasCancelled && !file.isOpen)
        // Nothing was written to read.
        #expect(throws: Q3Error.invalidMetafile) { try file.openRead() }
    }
}
