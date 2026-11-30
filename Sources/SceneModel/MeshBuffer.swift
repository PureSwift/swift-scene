/// What a mesh buffer holds (`MDLMeshBufferType`).
public enum MeshBufferType: UInt, Hashable, Sendable {
    case vertex = 1
    case index = 2
    case custom = 3
}

/// Storage for vertex or index data (`MDLMeshBuffer`).
///
/// Meshes read and write buffers in place, through their bytes, and never copy one to hand it out: Perry and
/// MetalKit give the engine buffers whose storage the GPU reads.
public protocol ModelMeshBuffer: AnyObject {
    var length: Int { get }
    var type: MeshBufferType { get }
    /// The allocator that made it, which makes buffers like it.
    var allocator: any ModelMeshBufferAllocator { get }
    /// The zone it was allocated from, if any.
    var zone: (any ModelMeshBufferZone)? { get }
    func withUnsafeBytes<Result, Failure: Error>(
        _ body: (UnsafeRawBufferPointer) throws(Failure) -> Result
    ) throws(Failure) -> Result
    func withUnsafeMutableBytes<Result, Failure: Error>(
        _ body: (UnsafeMutableRawBufferPointer) throws(Failure) -> Result
    ) throws(Failure) -> Result
}

extension ModelMeshBuffer {

    /// A copy of the bytes.
    public var bytes: [UInt8] {
        withUnsafeBytes { Array($0) }
    }

    /// Copies `data` in at `offset`, as much as fits (`fillData:offset:`).
    public func fill(_ data: UnsafeRawBufferPointer, offset: Int) {
        withUnsafeMutableBytes { target in
            guard offset >= 0, offset < target.count, let base = data.baseAddress, let destination = target.baseAddress else {
                return
            }
            let count = Swift.min(data.count, target.count - offset)
            (destination + offset).copyMemory(from: base, byteCount: count)
        }
    }

    public func fill(_ data: [UInt8], offset: Int) {
        data.withUnsafeBytes { fill($0, offset: offset) }
    }
}

/// A region buffers are allocated from (`MDLMeshBufferZone`).
public protocol ModelMeshBufferZone: AnyObject {
    var capacity: Int { get }
    var allocator: any ModelMeshBufferAllocator { get }
}

/// Makes mesh buffers (`MDLMeshBufferAllocator`). Meshes make every new buffer through their allocator, so an app's
/// allocator decides where vertex data lives.
public protocol ModelMeshBufferAllocator: AnyObject {
    func makeZone(capacity: Int) -> any ModelMeshBufferZone
    func makeZone(sizes: [Int], types: [MeshBufferType]) -> any ModelMeshBufferZone
    func makeBuffer(length: Int, type: MeshBufferType) -> any ModelMeshBuffer
    func makeBuffer(bytes: UnsafeRawBufferPointer, type: MeshBufferType) -> any ModelMeshBuffer
    /// A buffer from `zone`, nil if the zone can't hold it.
    func makeBuffer(zone: (any ModelMeshBufferZone)?, length: Int, type: MeshBufferType) -> (any ModelMeshBuffer)?
    func makeBuffer(zone: (any ModelMeshBufferZone)?, bytes: UnsafeRawBufferPointer, type: MeshBufferType) -> (any ModelMeshBuffer)?
}

extension ModelMeshBufferAllocator {
    public func makeBuffer(bytes: [UInt8], type: MeshBufferType) -> any ModelMeshBuffer {
        bytes.withUnsafeBytes { makeBuffer(bytes: $0, type: type) }
    }
}

/// A buffer of bytes in memory (`MDLMeshBufferData`).
public final class ModelDataBuffer: ModelMeshBuffer {

    public let type: MeshBufferType
    public let allocator: any ModelMeshBufferAllocator
    public let zone: (any ModelMeshBufferZone)?
    private var storage: [UInt8]

    /// `length` zero bytes.
    public init(type: MeshBufferType, length: Int, allocator: (any ModelMeshBufferAllocator)? = nil,
                zone: (any ModelMeshBufferZone)? = nil) {
        self.type = type
        storage = Array(repeating: 0, count: Swift.max(length, 0))
        self.allocator = allocator ?? ModelDataAllocator()
        self.zone = zone
    }

    /// A copy of `bytes`.
    public init(type: MeshBufferType, bytes: [UInt8], allocator: (any ModelMeshBufferAllocator)? = nil,
                zone: (any ModelMeshBufferZone)? = nil) {
        self.type = type
        storage = bytes
        self.allocator = allocator ?? ModelDataAllocator()
        self.zone = zone
    }

    public var length: Int { storage.count }

    public func withUnsafeBytes<Result, Failure: Error>(
        _ body: (UnsafeRawBufferPointer) throws(Failure) -> Result
    ) throws(Failure) -> Result {
        // The standard library's closure isn't typed-throws, so the error is carried out by hand.
        var failure: Failure?
        let result: Result? = storage.withUnsafeBytes { bytes in
            do throws(Failure) { return try body(bytes) } catch { failure = error; return nil }
        }
        if let failure { throw failure }
        return result!
    }

    public func withUnsafeMutableBytes<Result, Failure: Error>(
        _ body: (UnsafeMutableRawBufferPointer) throws(Failure) -> Result
    ) throws(Failure) -> Result {
        var failure: Failure?
        let result: Result? = storage.withUnsafeMutableBytes { bytes in
            do throws(Failure) { return try body(bytes) } catch { failure = error; return nil }
        }
        if let failure { throw failure }
        return result!
    }
}

/// A zone: only its capacity is kept, as Model I/O's default zone does.
public final class ModelBufferZone: ModelMeshBufferZone {
    public let capacity: Int
    public let allocator: any ModelMeshBufferAllocator

    public init(capacity: Int, allocator: any ModelMeshBufferAllocator) {
        self.capacity = capacity
        self.allocator = allocator
    }
}

/// Makes `ModelDataBuffer`s (`MDLMeshBufferDataAllocator`, and Model I/O's default allocator).
public final class ModelDataAllocator: ModelMeshBufferAllocator {

    public init() {}

    public func makeZone(capacity: Int) -> any ModelMeshBufferZone {
        ModelBufferZone(capacity: capacity, allocator: self)
    }

    public func makeZone(sizes: [Int], types: [MeshBufferType]) -> any ModelMeshBufferZone {
        ModelBufferZone(capacity: sizes.reduce(0, +), allocator: self)
    }

    public func makeBuffer(length: Int, type: MeshBufferType) -> any ModelMeshBuffer {
        ModelDataBuffer(type: type, length: length, allocator: self)
    }

    public func makeBuffer(bytes: UnsafeRawBufferPointer, type: MeshBufferType) -> any ModelMeshBuffer {
        ModelDataBuffer(type: type, bytes: Array(bytes), allocator: self)
    }

    public func makeBuffer(zone: (any ModelMeshBufferZone)?, length: Int, type: MeshBufferType) -> (any ModelMeshBuffer)? {
        ModelDataBuffer(type: type, length: length, allocator: self, zone: zone)
    }

    public func makeBuffer(zone: (any ModelMeshBufferZone)?, bytes: UnsafeRawBufferPointer,
                           type: MeshBufferType) -> (any ModelMeshBuffer)? {
        ModelDataBuffer(type: type, bytes: Array(bytes), allocator: self, zone: zone)
    }
}
