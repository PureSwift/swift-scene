import Foundation
#if canImport(Metal)
import Metal
#endif

/// Memory an app writes and, on Apple platforms, the GPU can.
final class SharedMemory: @unchecked Sendable {

    let length: Int
    private let memory: UnsafeMutableRawPointer
    private(set) var revision: UInt64 = 0
    private let lock = NSLock()

    init(length: Int) {
        self.length = length
        // Whole pages, which Metal can use without copying.
        let page = 16384, capacity = max((length + page - 1) / page, 1) * page
        memory = UnsafeMutableRawPointer.allocate(byteCount: capacity, alignment: page)
        memory.initializeMemory(as: UInt8.self, repeating: 0, count: capacity)
        self.capacity = capacity
    }

    private let capacity: Int

    deinit { memory.deallocate() }

    var bytes: UnsafeRawBufferPointer { UnsafeRawBufferPointer(start: memory, count: length) }

    func write(clearing: Bool = false, _ body: (UnsafeMutableRawBufferPointer) -> Void) {
        let buffer = UnsafeMutableRawBufferPointer(start: memory, count: length)
        if clearing { buffer.initializeMemory(as: UInt8.self, repeating: 0) }
        body(buffer)
        didChange()
    }

    func didChange() {
        lock.lock()
        defer { lock.unlock() }
        revision &+= 1
    }

    #if canImport(Metal)
    private var metal: (any MTLBuffer)?

    func buffer(on device: any MTLDevice) -> any MTLBuffer {
        lock.lock()
        defer { lock.unlock() }
        if let metal, metal.device === device { return metal }
        // The buffer keeps this alive, and this doesn't keep the buffer past itself.
        let made = device.makeBuffer(bytesNoCopy: memory, length: capacity, options: .storageModeShared, deallocator: nil)!
        metal = made
        return made
    }

    /// The memory as a buffer for commands to write. What they write is drawn once they complete.
    func replace(using commandBuffer: any MTLCommandBuffer) -> any MTLBuffer {
        commandBuffer.addCompletedHandler { _ in self.didChange() }
        return buffer(on: commandBuffer.device)
    }

    func read(using commandBuffer: any MTLCommandBuffer) -> any MTLBuffer {
        commandBuffer.addCompletedHandler { _ in _ = self }
        return buffer(on: commandBuffer.device)
    }
    #endif
}

/// Memory for anything an app's compute functions and shaders read, as RealityKit's `LowLevelBuffer`.
public final class LowLevelBuffer: @unchecked Sendable {

    public struct Descriptor: Hashable, Sendable {

        /// The most bytes it holds.
        public var capacity: Int

        /// What its size is a multiple of.
        public var sizeMultiple: Int

        public init(capacity: Int, sizeMultiple: Int = 1) {
            self.capacity = capacity
            self.sizeMultiple = sizeMultiple
        }
    }

    public let descriptor: Descriptor

    /// How much of it is used: no more than its capacity, and a multiple of its descriptor's.
    public var bytesUsed: Int {
        didSet { bytesUsed = min(max(bytesUsed, 0), descriptor.capacity) / descriptor.sizeMultiple * descriptor.sizeMultiple }
    }

    private let memory: SharedMemory

    /// How often it's been written.
    var revision: UInt64 { memory.revision }

    public init(descriptor: Descriptor) throws {
        guard descriptor.capacity > 0, descriptor.sizeMultiple > 0, descriptor.capacity % descriptor.sizeMultiple == 0 else {
            throw RealityKitError.unsupported("A buffer of \(descriptor.capacity) bytes in multiples of \(descriptor.sizeMultiple)")
        }
        self.descriptor = descriptor
        bytesUsed = descriptor.capacity
        memory = SharedMemory(length: descriptor.capacity)
    }

    public func withUnsafeBytes(_ callback: (UnsafeRawBufferPointer) -> Void) {
        callback(memory.bytes)
    }

    public func withUnsafeMutableBytes(_ callback: (UnsafeMutableRawBufferPointer) -> Void) {
        memory.write(callback)
    }

    /// Writes it anew: it starts as zeroes.
    public func replaceUnsafeMutableBytes(_ callback: (UnsafeMutableRawBufferPointer) -> Void) {
        memory.write(clearing: true, callback)
    }

    #if canImport(Metal)
    public func read(using commandBuffer: any MTLCommandBuffer) -> any MTLBuffer {
        memory.read(using: commandBuffer)
    }

    public func replace(using commandBuffer: any MTLCommandBuffer) -> any MTLBuffer {
        memory.replace(using: commandBuffer)
    }
    #endif
}
