// QD3DStorage.h: storage objects, and memory storage over a buffer of its own or the caller's.

import CQuickDraw3D
import SceneQuickDraw3D

private func storage(_ handle: TQ3StorageObject) throws(Q3Error) -> Q3Storage {
    try object(handle, as: Q3Storage.self)
}

private func memoryStorage(_ handle: TQ3StorageObject) throws(Q3Error) -> Q3MemoryStorage {
    try object(handle, as: Q3MemoryStorage.self)
}

/// The caller's buffer, `size` bytes long.
private func borrowed(_ buffer: UnsafeMutablePointer<UInt8>, size: TQ3Uns32) -> UnsafeMutableRawBufferPointer {
    UnsafeMutableRawBufferPointer(start: buffer, count: Int(size))
}

/// A copy of `count` bytes, or that many zeros when there's no buffer.
private func copy(_ buffer: UnsafePointer<UInt8>?, count: TQ3Uns32) -> [UInt8] {
    guard let buffer else { return [UInt8](repeating: 0, count: Int(count)) }
    return Array(UnsafeBufferPointer(start: buffer, count: Int(count)))
}

// MARK: - Storage

@c @implementation
public func Q3Storage_GetType(_ storage: TQ3StorageObject) -> TQ3ObjectType {
    subtype(of: storage, below: .storage)
}

@c @implementation
public func Q3Storage_GetSize(_ storage: TQ3StorageObject, _ size: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    attempt { () throws(Q3Error) in size.pointee = TQ3Uns32(try SceneQuickDraw3DABI.storage(storage).size()) }
}

/// Reads up to `dataSize` bytes from `offset`: fewer at the end of the data, and a failure past it.
@c @implementation
public func Q3Storage_GetData(_ storage: TQ3StorageObject, _ offset: TQ3Uns32, _ dataSize: TQ3Uns32,
                              _ data: UnsafeMutablePointer<UInt8>, _ sizeRead: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    sizeRead.pointee = 0
    return attempt { () throws(Q3Error) in
        let bytes = try SceneQuickDraw3DABI.storage(storage).data(at: Int(offset), count: Int(dataSize))
        bytes.withUnsafeBufferPointer { data.update(from: $0.baseAddress!, count: $0.count) }
        sizeRead.pointee = TQ3Uns32(bytes.count)
    }
}

@c @implementation
public func Q3Storage_SetData(_ storage: TQ3StorageObject, _ offset: TQ3Uns32, _ dataSize: TQ3Uns32,
                              _ data: UnsafePointer<UInt8>, _ sizeWritten: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    sizeWritten.pointee = 0
    return attempt { () throws(Q3Error) in
        let written = try SceneQuickDraw3DABI.storage(storage).setData(copy(data, count: dataSize), at: Int(offset))
        sizeWritten.pointee = TQ3Uns32(written)
    }
}

// MARK: - Memory storage

@c @implementation
public func Q3MemoryStorage_GetType(_ storage: TQ3StorageObject) -> TQ3ObjectType {
    subtype(of: storage, below: .memoryStorage)
}

/// A copy of the buffer, growing as it's written; with no buffer, empty.
@c @implementation
public func Q3MemoryStorage_New(_ buffer: UnsafePointer<UInt8>?, _ validSize: TQ3Uns32) -> TQ3StorageObject? {
    Q3ErrorManager.bottleneck()
    return handle(Q3MemoryStorage(buffer == nil ? [] : copy(buffer, count: validSize)))
}

@c @implementation
public func Q3MemoryStorage_Set(_ storage: TQ3StorageObject, _ buffer: UnsafePointer<UInt8>?,
                                _ validSize: TQ3Uns32) -> TQ3Status {
    attempt { () throws(Q3Error) in try memoryStorage(storage).set(copy(buffer, count: validSize)) }
}

/// The caller's buffer, used in place: the caller keeps it until the storage is disposed of or given another.
/// With no buffer, the storage has one of its own, empty and growing.
@c @implementation
public func Q3MemoryStorage_NewBuffer(_ buffer: UnsafeMutablePointer<UInt8>?, _ validSize: TQ3Uns32,
                                      _ bufferSize: TQ3Uns32) -> TQ3StorageObject? {
    Q3ErrorManager.bottleneck()
    guard let buffer else { return handle(Q3MemoryStorage()) }
    return handle(Q3MemoryStorage(borrowing: borrowed(buffer, size: bufferSize), validSize: Int(validSize)))
}

/// Given the buffer the storage already uses, as after changing its bytes, takes the sizes and marks it edited.
@c @implementation
public func Q3MemoryStorage_SetBuffer(_ storage: TQ3StorageObject, _ buffer: UnsafeMutablePointer<UInt8>?,
                                      _ validSize: TQ3Uns32, _ bufferSize: TQ3Uns32) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let storage = try memoryStorage(storage)
        if let buffer {
            storage.set(borrowing: borrowed(buffer, size: bufferSize), validSize: Int(validSize))
        } else {
            storage.set(Array((storage.bytes + [UInt8](repeating: 0, count: Int(validSize))).prefix(Int(validSize))))
        }
    }
}

/// The buffer itself, which the caller may change in place.
@c @implementation
public func Q3MemoryStorage_GetBuffer(_ storage: TQ3StorageObject,
                                      _ buffer: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>>?,
                                      _ validSize: UnsafeMutablePointer<TQ3Uns32>?,
                                      _ bufferSize: UnsafeMutablePointer<TQ3Uns32>?) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let storage = try memoryStorage(storage)
        // Its buffer always has an address: its own is never empty, and a borrowed one is the caller's.
        buffer?.pointee = storage.buffer.baseAddress!.assumingMemoryBound(to: UInt8.self)
        validSize?.pointee = TQ3Uns32(storage.validSize)
        bufferSize?.pointee = TQ3Uns32(storage.buffer.count)
    }
}
