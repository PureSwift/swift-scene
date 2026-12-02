// QuickDraw 3D's file objects, following Quesa's E3IO.cpp and its 3DMF readers, and Apple's "File Objects".
// Copyright (c) 1999-2021, Quesa Developers. All rights reserved.
// Licensed under the BSD 3-Clause License; see LICENSE-Quesa.

import SceneFormats

/// `TQ3FileMode`: how a 3DMF file is laid out and encoded.
public struct Q3FileMode: OptionSet, Hashable, Sendable {

    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    /// `kQ3FileModeNormal`: objects to draw in order, in binary.
    public static let normal: Q3FileMode = []
    public static let stream = Q3FileMode(rawValue: 1 << 0)
    public static let database = Q3FileMode(rawValue: 1 << 1)
    public static let text = Q3FileMode(rawValue: 1 << 2)
    /// Quesa's: binary in the other byte order than the machine's.
    public static let swap = Q3FileMode(rawValue: 1 << 3)
}

/// `TQ3FileReadGroupState`: whether reading a group reads its contents with it.
public struct Q3FileReadGroupState: OptionSet, Hashable, Sendable {

    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    /// `kQ3FileReadWholeGroup`: a group comes with its contents.
    public static let wholeGroup: Q3FileReadGroupState = []
    /// `kQ3FileReadObjectsInGroup`: a group comes empty, and its contents are read after it, one by one, up to an
    /// end group object.
    public static let objectsInGroup = Q3FileReadGroupState(rawValue: 1 << 0)
    /// `kQ3FileCurrentlyInsideGroup`: reported while reading inside a group.
    public static let currentlyInsideGroup = Q3FileReadGroupState(rawValue: 1 << 1)
}

/// `TQ3FileObject`: a 3DMF file read from or written to a storage object.
///
/// Reading opens the storage and reads its objects one at a time, as `Q3File_ReadObject` does: each as
/// `Q3Metafile.read` makes it, or as an unknown object for one it doesn't make. Writing collects what's submitted
/// in a view's writing loop and writes it to the storage at the loop's end, in binary or text.
///
/// The file is parsed whole when it opens, rather than as it's read. Stream and database files are read, but only
/// normal files are written, as Quesa writes only those.
public final class Q3File: Q3SharedObject {

    private enum Status {
        case closed, reading, writing
    }

    private struct Level {
        var objects: [MetafileObject]
        var index = 0
        var isGroup: Bool
    }

    private enum Entry {
        case object(MetafileObject)
        case endGroup
    }

    /// `Q3File_GetStorage`.
    public private(set) var storage: Q3Storage?
    private var status = Status.closed
    /// `Q3File_GetMode`: as the file opened.
    public private(set) var mode = Q3FileMode.normal
    private var majorVersion: UInt16 = 1, minorVersion: UInt16 = 6
    private var readsWholeGroups = true
    private var levels: [Level] = []
    private var peeked: (object: Q3SharedObject, wholeGroup: Bool)?
    private var encoding = Metafile3D.Encoding.binary(.bigEndian)
    private var written: [Q3SharedObject] = []
    /// Whether the file was last closed by `cancel()`.
    public private(set) var wasCancelled = false

    /// `Q3File_New`: no storage, closed.
    public override init() {}

    deinit {
        dropRead()
        dropWritten()
        storage?.dispose()
    }

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .file] }

    /// `Q3File_SetStorage`: only while the file is closed. The file holds a reference to it.
    public func setStorage(_ storage: Q3Storage?) throws(Q3Error) {
        guard status == .closed else { throw .fileIsOpen }
        guard storage !== self.storage else { return }
        storage?.addReference()
        self.storage?.dispose()
        self.storage = storage
        edited()
    }

    /// `Q3File_IsOpen`.
    public var isOpen: Bool { status != .closed }

    /// `Q3File_GetVersion`: the file's 3DMF version, major in the high 16 bits and minor in the low.
    public var version: UInt32? {
        status == .closed ? nil : UInt32(majorVersion) << 16 | UInt32(minorVersion)
    }

    // MARK: Opening and closing

    /// `Q3File_OpenRead`: opens the storage and reads the file's header. Returns the file's mode.
    @discardableResult
    public func openRead() throws(Q3Error) -> Q3FileMode {
        guard status == .closed else { throw .fileAlreadyOpen }
        guard let storage else { throw .noStorageSetForFile }
        try storage.open(forWriting: false)
        let bytes: [UInt8], metafile: Metafile3D
        do {
            bytes = try storage.contents()
        } catch {
            try? storage.close()
            throw error
        }
        do {
            metafile = try Metafile3D(bytes)
        } catch {
            try? storage.close()
            throw .invalidMetafile
        }
        mode = Q3FileMode(rawValue: metafile.mode.rawValue)
        if metafile.encoding == .text { mode.insert(.text) }
        majorVersion = metafile.majorVersion
        minorVersion = metafile.minorVersion
        levels = [Level(objects: metafile.objects, isGroup: false)]
        status = .reading
        wasCancelled = false
        return mode
    }

    /// `Q3File_OpenWrite`: opens the storage, emptied, to write in the mode: binary in the machine's byte order,
    /// or the other with `swap`, or text. Stream and database modes aren't written.
    public func openWrite(_ mode: Q3FileMode = .normal) throws(Q3Error) {
        guard status == .closed else { throw .fileAlreadyOpen }
        guard let storage else { throw .noStorageSetForFile }
        guard mode.isDisjoint(with: [.stream, .database]) else { throw .fileModeRestriction }
        let native: Metafile3D.ByteOrder = UInt16(1).littleEndian == 1 ? .littleEndian : .bigEndian
        let other: Metafile3D.ByteOrder = native == .littleEndian ? .bigEndian : .littleEndian
        encoding = mode.contains(.text) ? .text : .binary(mode.contains(.swap) ? other : native)
        try storage.open(forWriting: true)
        self.mode = mode
        (majorVersion, minorVersion) = (1, 6)
        status = .writing
        wasCancelled = false
    }

    /// `Q3File_Close`: writes what's waiting to be, and closes the storage.
    public func close() throws(Q3Error) {
        guard status != .closed else { throw .fileNotOpen }
        defer { finishClosing() }
        if status == .writing { try flush() }
    }

    /// `Q3File_Cancel`: closes without writing what's waiting to be.
    public func cancel() throws(Q3Error) {
        guard status != .closed else { throw .fileNotOpen }
        finishClosing()
        wasCancelled = true
    }

    private func finishClosing() {
        try? storage?.close()
        dropRead()
        dropWritten()
        status = .closed
    }

    private func dropRead() {
        peeked?.object.dispose()
        peeked = nil
        levels = []
    }

    private func dropWritten() {
        for object in written { object.dispose() }
        written = []
    }

    // MARK: Reading

    /// `Q3File_SetReadInGroup` and `Q3File_GetReadInGroup`: whether a group is read with its contents. Getting it
    /// also says whether reading is inside a group.
    public var readGroupState: Q3FileReadGroupState {
        get {
            var state: Q3FileReadGroupState = readsWholeGroups ? .wholeGroup : .objectsInGroup
            if levels.count > 1 { state.insert(.currentlyInsideGroup) }
            return state
        }
        set {
            readsWholeGroups = !newValue.contains(.objectsInGroup)
        }
    }

    private var nextEntry: Entry? {
        guard status == .reading, let level = levels.last else { return nil }
        if level.index < level.objects.count { return .object(level.objects[level.index]) }
        return level.isGroup ? .endGroup : nil
    }

    private func advance(past entry: Entry, wholeGroup: Bool) {
        switch entry {
        case .object(let object):
            levels[levels.count - 1].index += 1
            if !wholeGroup, let members = Q3Metafile.groupMembers(object) {
                levels.append(Level(objects: members, isGroup: true))
            }
        case .endGroup:
            levels.removeLast()
        }
    }

    /// The next object, read but not yet handed out.
    private func peek() throws(Q3Error) -> Q3SharedObject? {
        if let peeked, peeked.wholeGroup == readsWholeGroups { return peeked.object }
        peeked?.object.dispose()
        peeked = nil
        guard let entry = nextEntry else { return nil }
        let object: Q3SharedObject
        switch entry {
        case .endGroup:
            object = Q3EndGroup()
        case .object(let file):
            do {
                object = try Q3Metafile.fileObject(file, withContents: readsWholeGroups)
            } catch {
                // Past the object it can't read, as Quesa's reader goes on past one.
                advance(past: entry, wholeGroup: true)
                throw .invalidMetafileObject
            }
        }
        peeked = (object, readsWholeGroups)
        return object
    }

    /// `Q3File_IsEndOfFile`: whether every object has been read, or the file isn't open for reading.
    public var isEndOfFile: Bool { nextEntry == nil }

    /// `Q3File_GetNextObjectType`: the leaf type of the object `readObject` reads next, or `invalid` at the end.
    public func nextObjectType() -> Q3ObjectType {
        (try? peek())?.leafType ?? .invalid
    }

    /// `Q3File_IsNextObjectOfType`: whether the next object is of the type or one below it.
    public func isNextObject(ofType type: Q3ObjectType) -> Bool {
        (try? peek())?.isType(type) ?? false
    }

    /// `Q3File_ReadObject`: the next object, with a reference for the caller, or nil at the end of the file.
    public func readObject() throws(Q3Error) -> Q3SharedObject? {
        guard status == .reading else { throw status == .closed ? .fileNotOpen : .fileModeRestriction }
        guard let entry = nextEntry, let object = try peek() else { return nil }
        peeked = nil
        advance(past: entry, wholeGroup: readsWholeGroups)
        return object
    }

    /// `Q3File_SkipObject`: passes the next object without reading it. Reading objects in groups, a group is
    /// passed by itself, and its contents come next.
    public func skipObject() throws(Q3Error) {
        guard status == .reading else { throw status == .closed ? .fileNotOpen : .fileModeRestriction }
        guard let entry = nextEntry else { throw .endOfFile }
        peeked?.object.dispose()
        peeked = nil
        advance(past: entry, wholeGroup: readsWholeGroups)
    }

    // MARK: Writing

    var isWriting: Bool { status == .writing }

    /// Adds an object submitted in a writing loop; the file holds a reference to it until it closes.
    func write(_ object: Q3SharedObject) {
        written.append(object.addReference())
    }

    /// How many objects have been written since the file opened.
    var writtenCount: Int { written.count }

    /// Takes back the objects written from the index on, as a cancelled writing loop does.
    func discardWritten(from index: Int) {
        guard index < written.count else { return }
        for object in written[index...] { object.dispose() }
        written.removeSubrange(index...)
    }

    /// Writes every object written so far to the storage, from its start.
    func flush() throws(Q3Error) {
        guard status == .writing, let storage else { throw .fileNotOpen }
        let bytes: [UInt8]
        do {
            bytes = try Q3Metafile.write(written, encoding: encoding)
        } catch {
            throw .writingLoopFailed
        }
        guard try storage.setData(bytes, at: 0) == bytes.count else { throw .wroteLessThanSize }
    }
}

/// `kQ3SharedTypeEndGroup`: what reading objects in groups reads at the end of a group's contents.
public final class Q3EndGroup: Q3SharedObject {

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .endGroup] }

    override public func duplicate() throws(Q3Error) -> Q3Object { Q3EndGroup() }
}

/// `kQ3ShapeTypeUnknown`: an object a file holds that isn't read as one of QuickDraw 3D's. It draws nothing, and
/// is written back as it was read.
public class Q3Unknown: Q3Shape {

    /// `Q3Unknown_GetDirtyState` and `Q3Unknown_SetDirtyState`: a flag for the application to keep.
    public var isDirty = false

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .shape, .unknown] }
}

/// `kQ3UnknownTypeBinary`: an unknown object of a binary file, its data as the file has it.
public final class Q3UnknownBinary: Q3Unknown {

    /// The object's type code; `invalid` for a custom class's, which is named by `typeString`.
    public let objectType: Q3ObjectType
    /// `Q3UnknownBinary_GetTypeString`: the custom class's name, or nil for a type code.
    public let typeString: String?
    /// `Q3UnknownBinary_GetData`'s contents.
    public let contents: [UInt8]
    public let byteOrder: Q3Endian

    public init(objectType: Q3ObjectType, typeString: String? = nil, contents: [UInt8], byteOrder: Q3Endian) {
        self.objectType = objectType
        self.typeString = typeString
        self.contents = contents
        self.byteOrder = byteOrder
    }

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .shape, .unknown, .unknownBinary] }

    override public func duplicate() throws(Q3Error) -> Q3Object {
        let copy = Q3UnknownBinary(objectType: objectType, typeString: typeString, contents: contents, byteOrder: byteOrder)
        copy.isDirty = isDirty
        try copyShape(to: copy)
        return copy
    }
}

/// `kQ3UnknownTypeText`: an unknown object of a text file: its class name and its values, separated by spaces.
public final class Q3UnknownText: Q3Unknown {

    /// `TQ3UnknownTextData.objectName`.
    public let objectName: String
    /// `TQ3UnknownTextData.contents`.
    public let contents: String

    public init(objectName: String, contents: String) {
        self.objectName = objectName
        self.contents = contents
    }

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .shape, .unknown, .unknownText] }

    override public func duplicate() throws(Q3Error) -> Q3Object {
        let copy = Q3UnknownText(objectName: objectName, contents: contents)
        copy.isDirty = isDirty
        try copyShape(to: copy)
        return copy
    }
}
