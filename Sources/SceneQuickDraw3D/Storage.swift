// QuickDraw 3D's storage objects, following Quesa's E3Storage.cpp and Apple's "Storage Objects".
// Copyright (c) 1999-2021, Quesa Developers. All rights reserved.
// Licensed under the BSD 3-Clause License; see LICENSE-Quesa.

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// `TQ3StorageObject`: a place a file object reads its bytes from and writes them to.
///
/// A file opens its storage when it opens and closes it when it closes; the storage's data is read and written by
/// offset from its start.
open class Q3Storage: Q3SharedObject {

    override open class var typeHierarchy: [Q3ObjectType] { [.shared, .storage] }

    /// `Q3Storage_Open`: prepares the storage for a file to read or write. A storage that needs no preparing,
    /// such as memory, does nothing.
    open func open(forWriting: Bool) throws(Q3Error) {}

    /// `Q3Storage_Close`.
    open func close() throws(Q3Error) {}

    /// `Q3Storage_GetOpenness`: whether it's open for reading or writing, or closed. Memory is always open for
    /// both.
    open var openness: Q3StorageOpenness { .readWrite }

    /// `Q3Storage_GetSize`: the number of bytes it holds.
    open func size() throws(Q3Error) -> Int { 0 }

    /// `Q3Storage_GetData`: up to `count` bytes from `offset`, fewer at the end of the data.
    open func data(at offset: Int, count: Int) throws(Q3Error) -> [UInt8] { [] }

    /// `Q3Storage_SetData`: writes bytes at `offset`, past the end if need be. Returns how many were written.
    @discardableResult
    open func setData(_ bytes: [UInt8], at offset: Int) throws(Q3Error) -> Int { 0 }

    /// All of its data.
    func contents() throws(Q3Error) -> [UInt8] {
        let size = try size()
        guard size > 0 else { return [] }
        return try data(at: 0, count: size)
    }
}

/// `TQ3StorageOpenness`: Quesa's report of how a storage is open.
public enum Q3StorageOpenness: Hashable, Sendable {
    case closed, read, write, readWrite
}

/// `kQ3StorageTypeMemory`: bytes held in memory.
///
/// `Q3MemoryStorage_New` copies the bytes given and grows as it's written past its end. A storage made over a
/// buffer of fixed capacity, as `Q3MemoryStorage_NewBuffer` with a caller's buffer is, writes only as far as that
/// capacity.
public final class Q3MemoryStorage: Q3Storage {

    /// The data, as far as it's valid: `Q3MemoryStorage_GetBuffer`'s valid size.
    public private(set) var bytes: [UInt8]

    /// How far writes may reach, or nil to grow without limit.
    public private(set) var capacity: Int?

    /// `Q3MemoryStorage_New`: a copy of the bytes, growing as it's written.
    public init(_ bytes: [UInt8] = []) {
        self.bytes = bytes
    }

    /// `Q3MemoryStorage_NewBuffer`: the first `validSize` bytes are the data, and writes stop at the buffer's end.
    public init(buffer: [UInt8], validSize: Int) {
        bytes = Array(buffer.prefix(max(validSize, 0)))
        capacity = buffer.count
    }

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .storage, .memoryStorage] }

    override public func duplicate() throws(Q3Error) -> Q3Object {
        let copy = Q3MemoryStorage(bytes)
        copy.capacity = capacity
        return copy
    }

    /// `Q3MemoryStorage_Set`: a copy of the bytes as the data, growing as it's written.
    public func set(_ bytes: [UInt8]) {
        self.bytes = bytes
        capacity = nil
        edited()
    }

    /// `Q3MemoryStorage_SetBuffer`.
    public func set(buffer: [UInt8], validSize: Int) {
        bytes = Array(buffer.prefix(max(validSize, 0)))
        capacity = buffer.count
        edited()
    }

    /// Opening it for writing starts it empty, as a path storage's file is made afresh.
    override public func open(forWriting: Bool) throws(Q3Error) {
        guard forWriting else { return }
        bytes = []
        edited()
    }

    override public func size() throws(Q3Error) -> Int { bytes.count }

    override public func data(at offset: Int, count: Int) throws(Q3Error) -> [UInt8] {
        // As Quesa: reading at or past the end fails.
        guard offset >= 0, offset < bytes.count else { throw .endOfFile }
        return Array(bytes[offset..<min(offset + max(count, 0), bytes.count)])
    }

    override public func setData(_ data: [UInt8], at offset: Int) throws(Q3Error) -> Int {
        guard offset >= 0 else { throw .parameterOutOfRange }
        guard !data.isEmpty else { return 0 }
        // A fixed buffer takes what fits, and fails when nothing does, as Quesa's does.
        let end = min(offset + data.count, capacity ?? .max)
        guard end > offset else { throw .wroteLessThanSize }
        if bytes.count < offset { bytes += [UInt8](repeating: 0, count: offset - bytes.count) }
        bytes.replaceSubrange(offset..<min(bytes.count, end), with: data[0..<end - offset])
        edited()
        return end - offset
    }
}

/// `kQ3StorageTypePath`: Quesa's storage of a file named by its path, read and written through the C library.
///
/// It opens the file when a file object opens it: for reading, or created afresh for writing, as Quesa opens it
/// with `"rb"` and `"wb+"`.
public final class Q3PathStorage: Q3Storage {

    /// `Q3PathStorage_Get`.
    public private(set) var path: String

    private var file: UnsafeMutablePointer<FILE>?
    private var isWritable = false

    /// `Q3PathStorage_New`.
    public init(path: String) {
        self.path = path
    }

    deinit {
        if let file { fclose(file) }
    }

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .storage, .pathStorage] }

    /// A storage of the same path; an open storage can't be copied.
    override public func duplicate() throws(Q3Error) -> Q3Object {
        guard file == nil else { throw .fileIsOpen }
        return Q3PathStorage(path: path)
    }

    /// `Q3PathStorage_Set`: only while it's closed.
    public func set(path: String) throws(Q3Error) {
        guard file == nil else { throw .fileIsOpen }
        self.path = path
        edited()
    }

    override public func open(forWriting: Bool) throws(Q3Error) {
        guard file == nil else { throw .fileAlreadyOpen }
        guard let opened = fopen(path, forWriting ? "wb+" : "rb") else { throw .fileNotOpen }
        file = opened
        isWritable = forWriting
    }

    override public func close() throws(Q3Error) {
        guard let file else { throw .fileNotOpen }
        fclose(file)
        self.file = nil
    }

    override public var openness: Q3StorageOpenness {
        file == nil ? .closed : isWritable ? .readWrite : .read
    }

    private func openFile() throws(Q3Error) -> UnsafeMutablePointer<FILE> {
        guard let file else { throw .fileNotOpen }
        return file
    }

    override public func size() throws(Q3Error) -> Int {
        let file = try openFile()
        let position = ftell(file)
        guard fseek(file, 0, SEEK_END) == 0 else { throw .endOfFile }
        let size = ftell(file)
        fseek(file, position, SEEK_SET)
        return max(size, 0)
    }

    override public func data(at offset: Int, count: Int) throws(Q3Error) -> [UInt8] {
        let file = try openFile()
        guard offset >= 0, fseek(file, offset, SEEK_SET) == 0 else { throw .endOfFile }
        var bytes = [UInt8](repeating: 0, count: max(count, 0))
        let read = bytes.isEmpty ? 0 : fread(&bytes, 1, bytes.count, file)
        return Array(bytes.prefix(read))
    }

    override public func setData(_ data: [UInt8], at offset: Int) throws(Q3Error) -> Int {
        let file = try openFile()
        guard isWritable else { throw .fileModeRestriction }
        guard offset >= 0, fseek(file, offset, SEEK_SET) == 0 else { throw .wroteLessThanSize }
        guard !data.isEmpty else { return 0 }
        let written = data.withUnsafeBufferPointer { fwrite($0.baseAddress, 1, $0.count, file) }
        fflush(file)
        return written
    }
}
