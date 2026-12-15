// QD3DStorage.h: QuickDraw 3D's Unix storage, over a standard I/O stream and over a file a path names.

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif
import CQuickDraw3D
import SceneQuickDraw3D

#if canImport(Musl)
/// `FILE *`, whose structure Musl doesn't declare.
public typealias UnixFile = OpaquePointer
#else
/// `FILE *`.
public typealias UnixFile = UnsafeMutablePointer<FILE>
#endif

// MARK: - Storages

/// `kQ3StorageTypeUnix`: a stream that's already open, which the caller opens and closes.
class CUnixStorage: Q3Storage {

    /// The open stream, if there is one.
    fileprivate(set) var stream: UnixFile?

    /// Whether a file object has the storage open.
    fileprivate(set) var isOpen = false

    init(stream: UnixFile?) {
        self.stream = stream
    }

    override class var typeHierarchy: [Q3ObjectType] { [.shared, .storage, .unixStorage] }

    override func duplicate() throws(Q3Error) -> Q3Object { CUnixStorage(stream: stream) }

    /// `Q3UnixStorage_Set`: only while no file has it open.
    func set(stream: UnixFile) throws(Q3Error) {
        guard !isOpen else { throw .storageIsOpen }
        self.stream = stream
        edited()
    }

    func openStream() throws(Q3Error) -> UnixFile {
        guard let stream else { throw .fileNotOpen }
        return stream
    }

    override func open(forWriting: Bool) throws(Q3Error) {
        guard !isOpen else { throw .storageAlreadyOpen }
        isOpen = true
    }

    override func close() throws(Q3Error) {
        guard isOpen else { throw .storageNotOpen }
        isOpen = false
        if let stream { fflush(stream) }
    }

    override var openness: Q3StorageOpenness {
        guard let stream else { return .closed }
        let flags = fcntl(fileno(stream), F_GETFL)
        guard flags >= 0 else { return .closed }
        switch flags & O_ACCMODE {
        case O_RDONLY: return .read
        case O_WRONLY: return .write
        default: return .readWrite
        }
    }

    /// The size the stream's file has, with what's been written to the stream.
    override func size() throws(Q3Error) -> Int {
        let stream = try openStream()
        fflush(stream)
        var info = stat()
        guard fstat(fileno(stream), &info) == 0 else { throw .unixError }
        return Int(info.st_size)
    }

    override func data(at offset: Int, count: Int) throws(Q3Error) -> [UInt8] {
        let stream = try openStream()
        // As memory storage: reading at or past the end fails.
        guard offset >= 0, offset < (try size()) else { throw .endOfFile }
        guard fseek(stream, offset, SEEK_SET) == 0 else { throw .unixError }
        var bytes = [UInt8](repeating: 0, count: max(count, 0))
        let read = bytes.isEmpty ? 0 : fread(&bytes, 1, bytes.count, stream)
        guard read > 0 || bytes.isEmpty else { throw .readLessThanSize }
        return Array(bytes.prefix(read))
    }

    override func setData(_ bytes: [UInt8], at offset: Int) throws(Q3Error) -> Int {
        let stream = try openStream()
        guard offset >= 0 else { throw .parameterOutOfRange }
        guard !bytes.isEmpty else { return 0 }
        guard fseek(stream, offset, SEEK_SET) == 0 else { throw .unixError }
        let written = bytes.withUnsafeBufferPointer { fwrite($0.baseAddress, 1, $0.count, stream) }
        guard written > 0 else { throw .wroteLessThanSize }
        edited()
        return written
    }
}

/// `kQ3UnixStorageTypePath`: the file a path names, which it opens when a file object opens it, for reading, or
/// made afresh for writing.
final class CUnixPathStorage: CUnixStorage {

    /// `Q3UnixPathStorage_Get`.
    private(set) var path: String

    init(path: String) {
        self.path = path
        super.init(stream: nil)
    }

    deinit {
        if let stream { fclose(stream) }
    }

    override class var typeHierarchy: [Q3ObjectType] { [.shared, .storage, .unixStorage, .unixPathStorage] }

    /// A storage of the same path; an open storage can't be copied.
    override func duplicate() throws(Q3Error) -> Q3Object {
        guard !isOpen else { throw .storageIsOpen }
        return CUnixPathStorage(path: path)
    }

    /// `Q3UnixPathStorage_Set`: only while it's closed.
    func set(path: String) throws(Q3Error) {
        guard !isOpen else { throw .storageIsOpen }
        self.path = path
        edited()
    }

    /// Its stream opens and closes with it, so it can't be given another's.
    override func set(stream: UnixFile) throws(Q3Error) {
        throw .invalidObjectType
    }

    override func open(forWriting: Bool) throws(Q3Error) {
        guard !isOpen else { throw .storageAlreadyOpen }
        guard let opened = fopen(path, forWriting ? "wb+" : "rb") else { throw .unixError }
        stream = opened
        isOpen = true
    }

    override func close() throws(Q3Error) {
        guard let stream else { throw .storageNotOpen }
        fclose(stream)
        self.stream = nil
        isOpen = false
    }

    /// Its file's size, whether or not it's open.
    override func size() throws(Q3Error) -> Int {
        guard stream == nil else { return try super.size() }
        var info = stat()
        guard stat(path, &info) == 0 else { throw .unixError }
        return Int(info.st_size)
    }
}

private func unixStorage(_ handle: TQ3StorageObject) throws(Q3Error) -> CUnixStorage {
    try object(handle, as: CUnixStorage.self)
}

private func pathStorage(_ handle: TQ3StorageObject) throws(Q3Error) -> CUnixPathStorage {
    try object(handle, as: CUnixPathStorage.self)
}

// MARK: - Functions

@c @implementation
public func Q3UnixStorage_New(_ storage: UnixFile) -> TQ3StorageObject? {
    Q3ErrorManager.bottleneck()
    return handle(CUnixStorage(stream: storage))
}

@c @implementation
public func Q3UnixStorage_Set(_ storage: TQ3StorageObject, _ stdFile: UnixFile) -> TQ3Status {
    attempt { () throws(Q3Error) in try unixStorage(storage).set(stream: stdFile) }
}

/// A path storage has a stream only while a file has it open.
@c @implementation
public func Q3UnixStorage_Get(_ storage: TQ3StorageObject, _ stdFile: UnsafeMutablePointer<UnixFile?>) -> TQ3Status {
    attempt { () throws(Q3Error) in stdFile.pointee = try unixStorage(storage).openStream() }
}

@c @implementation
public func Q3UnixStorage_GetType(_ storage: TQ3StorageObject) -> TQ3ObjectType {
    subtype(of: storage, below: .unixStorage)
}

@c @implementation
public func Q3UnixPathStorage_New(_ pathName: UnsafePointer<CChar>) -> TQ3StorageObject? {
    Q3ErrorManager.bottleneck()
    return handle(CUnixPathStorage(path: String(cString: pathName)))
}

@c @implementation
public func Q3UnixPathStorage_Set(_ storage: TQ3StorageObject, _ pathName: UnsafePointer<CChar>) -> TQ3Status {
    attempt { () throws(Q3Error) in try pathStorage(storage).set(path: String(cString: pathName)) }
}

/// The caller's buffer is `kQ3StringMaximumLength` bytes long.
@c @implementation
public func Q3UnixPathStorage_Get(_ storage: TQ3StorageObject, _ pathName: UnsafeMutablePointer<CChar>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let path = try pathStorage(storage).path.utf8CString
        guard path.count <= Int(kQ3StringMaximumLength) else { throw .stringExceedsMaximumLength }
        path.withUnsafeBufferPointer { pathName.update(from: $0.baseAddress!, count: $0.count) }
    }
}
