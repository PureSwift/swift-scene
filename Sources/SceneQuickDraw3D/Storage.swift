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

    /// Quesa's `Q3Storage_Open`: prepares the storage for a file to read or write. A storage that needs no preparing,
    /// such as memory, does nothing.
    open func open(forWriting: Bool) throws(Q3Error) {}

    /// Quesa's `Q3Storage_Close`.
    open func close() throws(Q3Error) {}

    /// Quesa's `Q3Storage_GetOpenness`: whether it's open for reading or writing, or closed. Memory is always open for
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
/// Its bytes live in one buffer, which stays where it is until the storage is given another, so a caller may read
/// and write it in place as `Q3MemoryStorage_GetBuffer` lets a C program do. The buffer is the storage's own, or a
/// caller's that it borrows without copying, as `Q3MemoryStorage_NewBuffer` does. Its own buffer grows as it's
/// written past its end, unless made with a fixed capacity; a borrowed one never grows. A subclass may keep the
/// buffer somewhere of its own, as QuickDraw 3D's handle storage keeps it in a handle.
open class Q3MemoryStorage: Q3Storage {

    /// The whole buffer: the first `validSize` bytes are the data.
    public private(set) var buffer: UnsafeMutableRawBufferPointer

    /// How many bytes from the start of the buffer are data: `Q3MemoryStorage_GetBuffer`'s valid size.
    public private(set) var validSize: Int

    /// Whether the buffer is the storage's own, to grow and to free.
    public private(set) var ownsBuffer: Bool

    private var grows: Bool

    /// `Q3MemoryStorage_New`: a copy of the bytes, growing as it's written.
    public init(_ bytes: [UInt8] = []) {
        buffer = Self.allocate(bytes, count: bytes.count)
        validSize = bytes.count
        ownsBuffer = true
        grows = true
    }

    /// A copy of the buffer, whose first `validSize` bytes are the data, with writes stopping at its end.
    public init(buffer bytes: [UInt8], validSize: Int) {
        buffer = Self.allocate(bytes, count: bytes.count)
        self.validSize = min(max(validSize, 0), bytes.count)
        ownsBuffer = true
        grows = false
    }

    /// `Q3MemoryStorage_NewBuffer`: the caller's buffer, used in place and never freed or grown. The caller keeps it
    /// alive for as long as the storage uses it.
    public init(borrowing buffer: UnsafeMutableRawBufferPointer, validSize: Int) {
        self.buffer = buffer
        self.validSize = min(max(validSize, 0), buffer.count)
        ownsBuffer = false
        grows = false
    }

    deinit {
        if ownsBuffer { buffer.deallocate() }
    }

    override open class var typeHierarchy: [Q3ObjectType] { [.shared, .storage, .memoryStorage] }

    /// The data, as far as it's valid.
    public var bytes: [UInt8] { Array(buffer.prefix(validSize)) }

    /// How far writes may reach, or nil to grow without limit.
    public var capacity: Int? { grows ? nil : buffer.count }

    override open func duplicate() throws(Q3Error) -> Q3Object {
        let copy = Q3MemoryStorage(Array(buffer))
        copy.validSize = validSize
        copy.grows = grows
        return copy
    }

    /// `Q3MemoryStorage_Set`: a copy of the bytes as the data, in a buffer of its own that grows as it's written.
    public func set(_ bytes: [UInt8]) {
        replaceBuffer(with: Self.allocate(bytes, count: bytes.count), owned: true)
        validSize = bytes.count
        grows = true
        edited()
    }

    /// A copy of the buffer, as `init(buffer:validSize:)` makes.
    public func set(buffer bytes: [UInt8], validSize: Int) {
        replaceBuffer(with: Self.allocate(bytes, count: bytes.count), owned: true)
        self.validSize = min(max(validSize, 0), bytes.count)
        grows = false
        edited()
    }

    /// `Q3MemoryStorage_SetBuffer`: the caller's buffer, used in place. Given the buffer it already uses, it only
    /// takes the new sizes and marks the storage edited, as a caller does after changing the bytes.
    public func set(borrowing newBuffer: UnsafeMutableRawBufferPointer, validSize: Int) {
        if newBuffer.baseAddress != buffer.baseAddress {
            replaceBuffer(with: newBuffer, owned: false)
            grows = false
        } else if !ownsBuffer {
            buffer = newBuffer
        }
        self.validSize = min(max(validSize, 0), buffer.count)
        edited()
    }

    private func replaceBuffer(with newBuffer: UnsafeMutableRawBufferPointer, owned: Bool) {
        if ownsBuffer { buffer.deallocate() }
        buffer = newBuffer
        ownsBuffer = owned
    }

    /// A buffer of its own, `count` bytes long, starting with the bytes and zeroed after them.
    private static func allocate(_ bytes: [UInt8], count: Int) -> UnsafeMutableRawBufferPointer {
        let made = UnsafeMutableRawBufferPointer.allocate(byteCount: max(count, 1), alignment: 16)
        made.initializeMemory(as: UInt8.self, repeating: 0)
        bytes.withUnsafeBytes { made.copyMemory(from: $0) }
        return UnsafeMutableRawBufferPointer(rebasing: made[0..<count])
    }

    /// Makes room for `count` bytes, as its own buffer grows: to twice its size at least.
    private func reserve(_ count: Int) {
        guard grows, ownsBuffer, count > buffer.count else { return }
        replaceBuffer(with: Self.allocate(Array(buffer), count: max(count, buffer.count * 2)), owned: true)
    }

    /// Opening it for writing starts it empty, as a path storage's file is made afresh.
    override public func open(forWriting: Bool) throws(Q3Error) {
        guard forWriting else { return }
        validSize = 0
        edited()
    }

    override public func size() throws(Q3Error) -> Int { validSize }

    override public func data(at offset: Int, count: Int) throws(Q3Error) -> [UInt8] {
        // As Quesa: reading at or past the end fails.
        guard offset >= 0, offset < validSize else { throw .endOfFile }
        return Array(buffer[offset..<min(offset + max(count, 0), validSize)])
    }

    override open func setData(_ data: [UInt8], at offset: Int) throws(Q3Error) -> Int {
        guard offset >= 0 else { throw .parameterOutOfRange }
        guard !data.isEmpty else { return 0 }
        reserve(offset + data.count)
        // A fixed buffer takes what fits, and fails when nothing does, as Quesa's does.
        let end = min(offset + data.count, buffer.count)
        guard end > offset else { throw .wroteLessThanSize }
        if validSize < offset {
            UnsafeMutableRawBufferPointer(rebasing: buffer[validSize..<offset]).initializeMemory(as: UInt8.self, repeating: 0)
        }
        data[0..<end - offset].withUnsafeBytes {
            UnsafeMutableRawBufferPointer(rebasing: buffer[offset..<end]).copyMemory(from: $0)
        }
        validSize = max(validSize, end)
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
