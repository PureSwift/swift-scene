// QD3DStorage.h: QuickDraw 3D's classic Macintosh storage, over a Memory Manager handle, a file the File Manager has
// open, and a file an FSSpec names, as they can be away from the Mac OS.

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif
import CQuickDraw3D
import SceneQuickDraw3D

// MARK: - MacHandle storage

/// `Handle`, as MacTypes.h and QD3D.h declare it: a pointer to a block's master pointer.
public typealias MacHandle = UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>

/// `kQ3MemoryStorageTypeHandle`: memory storage over a handle's block.
///
/// Away from the Mac OS there's no Memory Manager to resize the caller's handle, so its block is used in place as
/// a fixed buffer of `validSize` bytes, as memory storage uses a caller's buffer. Without a handle, or with an empty
/// one, the storage keeps a buffer of its own that grows as it's written, and hands it out in a handle of its own:
/// a master pointer that follows the buffer, freed with the storage.
final class CHandleStorage: Q3MemoryStorage {

    /// The caller's handle, while its block is the buffer.
    private var callerHandle: MacHandle?

    /// The master pointer handed out for its own buffer.
    private let ownHandle: MacHandle = {
        let made = MacHandle.allocate(capacity: 1)
        made.initialize(to: nil)
        return made
    }()

    init(handle: MacHandle?, validSize: Int) {
        if let handle, let block = handle.pointee {
            super.init(borrowing: UnsafeMutableRawBufferPointer(start: block, count: validSize), validSize: validSize)
            callerHandle = handle
        } else {
            super.init()
        }
    }

    init(copying bytes: [UInt8]) {
        super.init(bytes)
    }

    deinit {
        ownHandle.deallocate()
    }

    override class var typeHierarchy: [Q3ObjectType] { [.shared, .storage, .memoryStorage, .handleStorage] }

    override func duplicate() throws(Q3Error) -> Q3Object { CHandleStorage(copying: bytes) }

    /// `Q3HandleStorage_Set`.
    func set(handle: MacHandle?, validSize: Int) {
        if let handle, let block = handle.pointee {
            set(borrowing: UnsafeMutableRawBufferPointer(start: block, count: validSize), validSize: validSize)
            callerHandle = handle
        } else {
            set([])
            callerHandle = nil
        }
    }

    /// `Q3HandleStorage_Get`: the caller's handle while its block is the buffer, else its own, pointing at the
    /// buffer as it is now.
    var handle: MacHandle {
        let base = buffer.baseAddress?.assumingMemoryBound(to: CChar.self)
        if let callerHandle, callerHandle.pointee == base { return callerHandle }
        ownHandle.pointee = base
        return ownHandle
    }
}

// MARK: - Macintosh storage

/// `kQ3StorageTypeMacintosh`: a file that's already open, which the caller opens and closes.
///
/// Away from the Mac OS a File Manager reference number is taken to be the file's descriptor, as a port that opens
/// its files with `open` passes it.
class CMacintoshStorage: Q3Storage {

    /// The open file, or -1.
    var descriptor: Int32

    init(descriptor: Int32) {
        self.descriptor = descriptor
    }

    override class var typeHierarchy: [Q3ObjectType] { [.shared, .storage, .macintoshStorage] }

    override func duplicate() throws(Q3Error) -> Q3Object { CMacintoshStorage(descriptor: descriptor) }

    /// `Q3MacintoshStorage_Set`.
    func set(descriptor: Int32) throws(Q3Error) {
        self.descriptor = descriptor
        edited()
    }

    func openDescriptor() throws(Q3Error) -> Int32 {
        guard descriptor >= 0 else { throw .fileNotOpen }
        return descriptor
    }

    override var openness: Q3StorageOpenness {
        guard descriptor >= 0 else { return .closed }
        let flags = fcntl(descriptor, F_GETFL)
        guard flags >= 0 else { return .closed }
        switch flags & O_ACCMODE {
        case O_RDONLY: return .read
        case O_WRONLY: return .write
        default: return .readWrite
        }
    }

    override func size() throws(Q3Error) -> Int {
        var info = stat()
        guard fstat(try openDescriptor(), &info) == 0 else { throw .fileNotOpen }
        return Int(info.st_size)
    }

    override func data(at offset: Int, count: Int) throws(Q3Error) -> [UInt8] {
        let descriptor = try openDescriptor()
        // As memory storage: reading at or past the end fails.
        guard offset >= 0, offset < (try size()) else { throw .endOfFile }
        var bytes = [UInt8](repeating: 0, count: max(count, 0))
        let read = bytes.withUnsafeMutableBytes { pread(descriptor, $0.baseAddress, $0.count, off_t(offset)) }
        guard read >= 0 else { throw .readLessThanSize }
        return Array(bytes.prefix(read))
    }

    override func setData(_ bytes: [UInt8], at offset: Int) throws(Q3Error) -> Int {
        let descriptor = try openDescriptor()
        guard offset >= 0 else { throw .parameterOutOfRange }
        guard !bytes.isEmpty else { return 0 }
        let written = bytes.withUnsafeBytes { pwrite(descriptor, $0.baseAddress, $0.count, off_t(offset)) }
        guard written > 0 else { throw .wroteLessThanSize }
        edited()
        return written
    }
}

/// `kQ3MacintoshStorageTypeFSSpec`: the file an FSSpec names, which it opens when a file object opens it, for
/// reading, or made afresh for writing.
///
/// Away from the Mac OS the volume and directory are left aside, and the name is the file's path: a Mac OS partial
/// path, `:Data:Level1.3dmf`, is taken relative to the working directory, with its colons as slashes; a name without
/// colons is a path as it is.
final class CFSSpecStorage: CMacintoshStorage {

    /// `Q3FSSpecStorage_Get`.
    private(set) var spec: FSSpec

    init(spec: FSSpec) {
        self.spec = spec
        super.init(descriptor: -1)
    }

    deinit {
        if descriptor >= 0 { _ = posixClose(descriptor) }
    }

    override class var typeHierarchy: [Q3ObjectType] { [.shared, .storage, .macintoshStorage, .fsSpecStorage] }

    /// A storage of the same file; an open storage can't be copied.
    override func duplicate() throws(Q3Error) -> Q3Object {
        guard descriptor < 0 else { throw .fileIsOpen }
        return CFSSpecStorage(spec: spec)
    }

    /// `Q3FSSpecStorage_Set`: only while it's closed.
    func set(spec: FSSpec) throws(Q3Error) {
        guard descriptor < 0 else { throw .fileIsOpen }
        self.spec = spec
        edited()
    }

    /// Its file opens and closes with it, so it can't be given another's.
    override func set(descriptor: Int32) throws(Q3Error) {
        throw .invalidObjectType
    }

    /// The file's path, from the name.
    var path: String {
        let name = withUnsafeBytes(of: spec.name) { bytes in Array(bytes.dropFirst().prefix(Int(bytes[0]))) }
        guard name.contains(UInt8(ascii: ":")) else { return String(decoding: name, as: UTF8.self) }
        let parts = name.split(separator: UInt8(ascii: ":"), omittingEmptySubsequences: false)
            .map { String(decoding: $0, as: UTF8.self) }
        return (parts.first == "" ? parts.dropFirst() : parts[...]).joined(separator: "/")
    }

    override func open(forWriting: Bool) throws(Q3Error) {
        guard descriptor < 0 else { throw .fileAlreadyOpen }
        let opened = forWriting ? posixOpen(path, O_RDWR | O_CREAT | O_TRUNC, 0o644)
                                : posixOpen(path, O_RDONLY, 0)
        guard opened >= 0 else { throw .fileNotOpen }
        descriptor = opened
    }

    override func close() throws(Q3Error) {
        guard descriptor >= 0 else { throw .fileNotOpen }
        _ = posixClose(descriptor)
        descriptor = -1
    }

    /// Its file's size, whether or not it's open.
    override func size() throws(Q3Error) -> Int {
        guard descriptor < 0 else { return try super.size() }
        var info = stat()
        guard stat(path, &info) == 0 else { throw .fileNotOpen }
        return Int(info.st_size)
    }
}

private func posixOpen(_ path: String, _ flags: Int32, _ mode: mode_t) -> Int32 {
    open(path, flags, mode)
}

private func posixClose(_ descriptor: Int32) -> Int32 {
    close(descriptor)
}

private func storage<T: Q3Object>(_ handle: TQ3StorageObject, as type: T.Type) throws(Q3Error) -> T {
    try object(handle, as: type)
}

// MARK: - Functions

@c @implementation
public func Q3HandleStorage_New(_ handle: MacHandle?, _ validSize: TQ3Uns32) -> TQ3StorageObject? {
    Q3ErrorManager.bottleneck()
    return SceneQuickDraw3DABI.handle(CHandleStorage(handle: handle, validSize: Int(validSize)))
}

@c @implementation
public func Q3HandleStorage_Set(_ storage: TQ3StorageObject, _ handle: MacHandle?, _ validSize: TQ3Uns32) -> TQ3Status {
    attempt { () throws(Q3Error) in
        try SceneQuickDraw3DABI.storage(storage, as: CHandleStorage.self).set(handle: handle, validSize: Int(validSize))
    }
}

@c @implementation
public func Q3HandleStorage_Get(_ storage: TQ3StorageObject, _ handle: UnsafeMutablePointer<MacHandle?>,
                                _ validSize: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let storage = try SceneQuickDraw3DABI.storage(storage, as: CHandleStorage.self)
        handle.pointee = storage.handle
        validSize.pointee = TQ3Uns32(storage.validSize)
    }
}

@c @implementation
public func Q3MacintoshStorage_New(_ fsRefNum: Int16) -> TQ3StorageObject? {
    Q3ErrorManager.bottleneck()
    return handle(CMacintoshStorage(descriptor: Int32(fsRefNum)))
}

@c @implementation
public func Q3MacintoshStorage_Set(_ storage: TQ3StorageObject, _ fsRefNum: Int16) -> TQ3Status {
    attempt { () throws(Q3Error) in
        try SceneQuickDraw3DABI.storage(storage, as: CMacintoshStorage.self).set(descriptor: Int32(fsRefNum))
    }
}

/// An FSSpec storage's file while it's open.
@c @implementation
public func Q3MacintoshStorage_Get(_ storage: TQ3StorageObject, _ fsRefNum: UnsafeMutablePointer<Int16>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let descriptor = try SceneQuickDraw3DABI.storage(storage, as: CMacintoshStorage.self).descriptor
        guard let refNum = Int16(exactly: descriptor) else { throw .fileNotOpen }
        fsRefNum.pointee = refNum
    }
}

@c @implementation
public func Q3MacintoshStorage_GetType(_ storage: TQ3StorageObject) -> TQ3ObjectType {
    subtype(of: storage, below: .macintoshStorage)
}

@c @implementation
public func Q3FSSpecStorage_New(_ fs: UnsafePointer<FSSpec>) -> TQ3StorageObject? {
    Q3ErrorManager.bottleneck()
    return handle(CFSSpecStorage(spec: fs.pointee))
}

@c @implementation
public func Q3FSSpecStorage_Set(_ storage: TQ3StorageObject, _ fs: UnsafePointer<FSSpec>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        try SceneQuickDraw3DABI.storage(storage, as: CFSSpecStorage.self).set(spec: fs.pointee)
    }
}

@c @implementation
public func Q3FSSpecStorage_Get(_ storage: TQ3StorageObject, _ fs: UnsafeMutablePointer<FSSpec>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        fs.pointee = try SceneQuickDraw3DABI.storage(storage, as: CFSSpecStorage.self).spec
    }
}
