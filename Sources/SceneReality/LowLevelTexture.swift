// Textures Metal commands write, as RealityKit's `LowLevelTexture` and `TextureResource.DrawableQueue`. The renderer
// isn't Metal's, so what's written is read back when it's next drawn.
#if canImport(Metal)
import Foundation
import IOSurface
import Metal
import SceneCore

/// The device low-level textures are made on.
enum MetalDevice {
    static let shared = MTLCreateSystemDefaultDevice()

    /// Commands that copy a texture out for drawing.
    static let queue = shared?.makeCommandQueue()

    static func required() throws -> any MTLDevice {
        guard let shared else { throw RealityKitError.unsupported("There's no Metal device") }
        return shared
    }

    /// A texture's first level as images, one for each slice, face or depth; nil for a format that isn't read.
    static func images(of texture: any MTLTexture) -> [ImageBuffer]? {
        guard let reader = PixelReader(texture.pixelFormat), let queue, texture.device === queue.device else { return nil }
        let (w, h) = (texture.width, texture.height)
        let is3D = texture.textureType == .type3D
        let count = is3D ? texture.depth : texture.textureType == .typeCube ? 6 : texture.arrayLength
        let row = (w * reader.bytesPerPixel + 255) / 256 * 256, size = row * h
        guard let buffer = queue.device.makeBuffer(length: size * count, options: .storageModeShared),
              let commands = queue.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder() else { return nil }
        for index in 0..<count {
            blit.copy(from: texture, sourceSlice: is3D ? 0 : index, sourceLevel: 0,
                      sourceOrigin: MTLOrigin(x: 0, y: 0, z: is3D ? index : 0), sourceSize: MTLSize(width: w, height: h, depth: 1),
                      to: buffer, destinationOffset: size * index, destinationBytesPerRow: row, destinationBytesPerImage: size)
        }
        blit.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        return (0..<count).map { index in
            let bytes = UnsafeRawBufferPointer(start: buffer.contents() + size * index, count: size)
            return reader.image(Array(bytes), width: w, height: h, bytesPerRow: row)
        }
    }

    static func storage(of texture: any MTLTexture) -> TextureResource.Storage? {
        guard let images = images(of: texture) else { return nil }
        var storage = TextureResource.Storage(images, type: texture.textureType, options: .init(semantic: nil))
        storage.pixelFormat = texture.pixelFormat
        storage.mipmapLevelCount = texture.mipmapLevelCount
        return storage
    }
}

/// A texture another process or an `IOSurface` shares.
public final class LowLevelDeviceResource: @unchecked Sendable {

    let texture: any MTLTexture

    public init(texture: any MTLTexture) {
        self.texture = texture
    }

    // As RealityKit has it: simulators' Metal shares no textures between processes.
    #if !targetEnvironment(simulator)
    public init(sharedTextureHandle: MTLSharedTextureHandle) throws {
        guard let texture = sharedTextureHandle.device.makeSharedTexture(handle: sharedTextureHandle) else {
            throw RealityKitError.unsupported("A shared texture that can't be opened")
        }
        self.texture = texture
    }
    #endif

    public init(textureDescriptor: MTLTextureDescriptor, iosurface: IOSurfaceRef, plane: Int) throws {
        guard let texture = try MetalDevice.required().makeTexture(descriptor: textureDescriptor, iosurface: iosurface, plane: plane) else {
            throw RealityKitError.unsupported("A surface that isn't as the descriptor says")
        }
        self.texture = texture
    }
}

/// A texture Metal commands write, as RealityKit's `LowLevelTexture`.
public class LowLevelTexture: @unchecked Sendable, TextureSourceFollowing {

    public struct Descriptor: Sendable {
        public var textureType: MTLTextureType
        public var pixelFormat: MTLPixelFormat
        public var width: Int
        public var height: Int
        public var depth: Int
        public var mipmapLevelCount: Int
        public var arrayLength: Int
        public var textureUsage: MTLTextureUsage
        public var swizzle: MTLTextureSwizzleChannels

        public init(textureType: MTLTextureType = .type2D, pixelFormat: MTLPixelFormat = .invalid, width: Int = 0, height: Int = 0,
                    depth: Int = 1, mipmapLevelCount: Int = 1, arrayLength: Int = 1, textureUsage: MTLTextureUsage = .unknown,
                    swizzle: MTLTextureSwizzleChannels = .init(red: .red, green: .green, blue: .blue, alpha: .alpha)) {
            self.textureType = textureType
            self.pixelFormat = pixelFormat
            self.width = width
            self.height = height
            self.depth = depth
            self.mipmapLevelCount = mipmapLevelCount
            self.arrayLength = arrayLength
            self.textureUsage = textureUsage
            self.swizzle = swizzle
        }

        public init(_ mtlDescriptor: MTLTextureDescriptor) {
            self.init(textureType: mtlDescriptor.textureType, pixelFormat: mtlDescriptor.pixelFormat, width: mtlDescriptor.width,
                      height: mtlDescriptor.height, depth: mtlDescriptor.depth, mipmapLevelCount: mtlDescriptor.mipmapLevelCount,
                      arrayLength: mtlDescriptor.arrayLength, textureUsage: mtlDescriptor.usage, swizzle: mtlDescriptor.swizzle)
        }
    }

    public final let descriptor: Descriptor
    private let lock = NSLock()
    private var texture: any MTLTexture
    private var revision = 0
    private var readRevision = 0

    /// A texture of whatever was in its memory, to be written. It must be of a format that can be read back.
    public init(descriptor: Descriptor) throws {
        guard PixelReader(descriptor.pixelFormat) != nil, descriptor.width > 0, descriptor.height > 0 else {
            throw RealityKitError.unsupported("A low-level texture \(descriptor.width) by \(descriptor.height) of Metal's pixel format \(descriptor.pixelFormat.rawValue)")
        }
        let metal = MTLTextureDescriptor()
        metal.textureType = descriptor.textureType
        metal.pixelFormat = descriptor.pixelFormat
        metal.width = descriptor.width
        metal.height = descriptor.height
        metal.depth = descriptor.depth
        metal.mipmapLevelCount = descriptor.mipmapLevelCount
        metal.arrayLength = descriptor.arrayLength
        metal.usage = descriptor.textureUsage
        metal.swizzle = descriptor.swizzle
        metal.storageMode = .private
        guard let texture = try MetalDevice.required().makeTexture(descriptor: metal) else {
            throw RealityKitError.unsupported("A low-level texture Metal can't make")
        }
        self.descriptor = descriptor
        self.texture = texture
    }

    /// A texture shared from elsewhere. It's read once the commands that write it, when they're given, complete.
    public convenience init(deviceResource: LowLevelDeviceResource, using commandBuffer: (any MTLCommandBuffer)? = nil) throws {
        try self.init(deviceResource.texture)
        didChange(after: commandBuffer)
    }

    private init(_ texture: any MTLTexture) throws {
        guard PixelReader(texture.pixelFormat) != nil else {
            throw RealityKitError.unsupported("A low-level texture of Metal's pixel format \(texture.pixelFormat.rawValue)")
        }
        descriptor = Descriptor(textureType: texture.textureType, pixelFormat: texture.pixelFormat, width: texture.width,
                                height: texture.height, depth: texture.depth, mipmapLevelCount: texture.mipmapLevelCount,
                                arrayLength: texture.arrayLength, textureUsage: texture.usage, swizzle: texture.swizzle)
        self.texture = texture
    }

    public func read() -> any MTLTexture {
        lock.lock()
        defer { lock.unlock() }
        return texture
    }

    /// The texture, for commands to write. What they write is drawn once they complete.
    public func replace(using commandBuffer: any MTLCommandBuffer) -> any MTLTexture {
        didChange(after: commandBuffer)
        return read()
    }

    public func replace(deviceResource: LowLevelDeviceResource, using commandBuffer: (any MTLCommandBuffer)? = nil) {
        lock.lock()
        texture = deviceResource.texture
        lock.unlock()
        didChange(after: commandBuffer)
    }

    private func didChange(after commands: (any MTLCommandBuffer)?) {
        let mark: @Sendable () -> Void = { [weak self] in
            guard let self else { return }
            self.lock.lock()
            self.revision += 1
            self.lock.unlock()
        }
        if let commands { commands.addCompletedHandler { _ in mark() } } else { mark() }
    }

    func changedStorage() -> TextureResource.Storage? {
        lock.lock()
        let isChanged = revision != readRevision, texture = texture
        readRevision = revision
        lock.unlock()
        return isChanged ? MetalDevice.storage(of: texture) : nil
    }
}

public extension TextureResource {

    /// A texture of what a low-level texture holds, as it changes.
    convenience init(from texture: LowLevelTexture) throws {
        guard let storage = MetalDevice.storage(of: texture.read()) else {
            throw RealityKitError.unsupported("Metal's pixel format \(texture.descriptor.pixelFormat.rawValue)")
        }
        self.init(storage, semantic: nil)
        follow(texture)
    }

    /// Draws a low-level texture from now on.
    func replace(with texture: LowLevelTexture) {
        guard let storage = MetalDevice.storage(of: texture.read()) else { return }
        store(storage, following: texture)
    }

    /// Draws a queue's drawables from now on, from the next that's presented.
    func replace(withDrawables drawableQueue: DrawableQueue) {
        follow(drawableQueue)
    }

    /// The queue it draws from.
    var drawableQueue: DrawableQueue? { following as? DrawableQueue }

    /// Copies it, and its mipmaps where it has them, to a texture of the same size, in any format `PixelReader` reads.
    func copy(to texture: any MTLTexture) async throws {
        guard let commands = try write(to: texture) else { return }
        await withCheckedContinuation { done in
            commands.addCompletedHandler { _ in done.resume() }
            commands.commit()
        }
    }

    /// Copies it, and then calls the handler with what went wrong, if anything did.
    func copyAsync(to texture: any MTLTexture, completionHandler: @escaping @MainActor ((any Error)?) -> Void) {
        // Metal's textures may be used from any thread.
        nonisolated(unsafe) let texture = texture
        Task { @MainActor in
            do {
                try await copy(to: texture)
                completionHandler(nil)
            } catch {
                completionHandler(error)
            }
        }
    }

    /// Copies it, before it returns.
    func copy(to texture: any MTLTexture) throws {
        guard let commands = try write(to: texture) else { return }
        commands.commit()
        commands.waitUntilCompleted()
    }

    /// Writes its images, and gives what's to be run to make the mipmaps after them, if there are any.
    private func write(to texture: any MTLTexture) throws -> (any MTLCommandBuffer)? {
        let images = images, is3D = texture.textureType == .type3D
        let count = is3D ? texture.depth : texture.textureType == .typeCube ? 6 : texture.arrayLength
        guard texture.width == width, texture.height == height, count == images.count, texture.storageMode != .private else {
            throw RealityKitError.unsupported("Copying \(images.count) images \(width) by \(height) to \(count) \(texture.width) by \(texture.height)")
        }
        guard let writer = PixelWriter(texture.pixelFormat) else {
            throw RealityKitError.unsupported("Metal's pixel format \(texture.pixelFormat.rawValue)")
        }
        for (index, image) in images.enumerated() {
            let bytes = writer.bytes(of: image), row = width * writer.bytesPerPixel
            bytes.withUnsafeBytes {
                texture.replace(region: MTLRegionMake3D(0, 0, is3D ? index : 0, width, height, 1), mipmapLevel: 0, slice: is3D ? 0 : index,
                                withBytes: $0.baseAddress!, bytesPerRow: row, bytesPerImage: row * height)
            }
        }
        guard texture.mipmapLevelCount > 1, let commands = texture.device.makeCommandQueue()?.makeCommandBuffer(),
              let blit = commands.makeBlitCommandEncoder() else { return nil }
        blit.generateMipmaps(for: texture)
        blit.endEncoding()
        return commands
    }

    /// Textures drawn to in turn and shown as they're presented, as RealityKit's: for what's drawn anew each frame.
    class DrawableQueue: @unchecked Sendable, TextureSourceFollowing {

        public struct Descriptor: Hashable, Sendable {
            public var pixelFormat: MTLPixelFormat
            public var width: Int
            public var height: Int
            public var usage: MTLTextureUsage
            public var mipmapsMode: MipmapsMode

            /// How long `nextDrawable()` waits for one.
            public var timeout: Duration

            public init(pixelFormat: MTLPixelFormat, width: Int, height: Int, usage: MTLTextureUsage, mipmapsMode: MipmapsMode) {
                self.init(pixelFormat: pixelFormat, width: width, height: height, usage: usage, mipmapsMode: mipmapsMode, timeout: .seconds(1))
            }

            public init(pixelFormat: MTLPixelFormat, width: Int, height: Int, usage: MTLTextureUsage, mipmapsMode: MipmapsMode,
                        timeout: Duration) {
                self.pixelFormat = pixelFormat
                self.width = width
                self.height = height
                self.usage = usage
                self.mipmapsMode = mipmapsMode
                self.timeout = timeout
            }

            public static func == (lhs: Descriptor, rhs: Descriptor) -> Bool {
                (lhs.pixelFormat, lhs.width, lhs.height, lhs.usage.rawValue, lhs.mipmapsMode, lhs.timeout)
                    == (rhs.pixelFormat, rhs.width, rhs.height, rhs.usage.rawValue, rhs.mipmapsMode, rhs.timeout)
            }

            public func hash(into hasher: inout Hasher) {
                hasher.combine(pixelFormat)
                hasher.combine(width)
                hasher.combine(height)
            }
        }

        private let descriptor: Descriptor
        private let condition = NSCondition()
        private var free: [any MTLTexture] = []
        private var presented: (any MTLTexture)?

        /// Whether `nextDrawable()` gives up once the timeout's past, or waits for as long as it takes.
        public var allowsNextDrawableTimeout = true

        public var pixelFormat: MTLPixelFormat { descriptor.pixelFormat }
        public var width: Int { descriptor.width }
        public var height: Int { descriptor.height }
        public var usage: MTLTextureUsage { descriptor.usage }
        public var mipmapsMode: MipmapsMode { descriptor.mipmapsMode }

        public init(_ descriptor: Descriptor) throws {
            guard PixelReader(descriptor.pixelFormat) != nil, descriptor.width > 0, descriptor.height > 0 else {
                throw RealityKitError.unsupported("Drawables of Metal's pixel format \(descriptor.pixelFormat.rawValue)")
            }
            self.descriptor = descriptor
            let metal = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: descriptor.pixelFormat, width: descriptor.width,
                                                                 height: descriptor.height, mipmapped: descriptor.mipmapsMode != .none)
            metal.usage = descriptor.usage
            metal.storageMode = .private
            let device = try MetalDevice.required()
            for _ in 0..<3 {
                guard let texture = device.makeTexture(descriptor: metal) else {
                    throw RealityKitError.unsupported("Drawables Metal can't make")
                }
                free.append(texture)
            }
        }

        /// A texture to draw to, waiting for one that's no longer in use.
        public func nextDrawable() throws -> Drawable {
            condition.lock()
            defer { condition.unlock() }
            let parts = descriptor.timeout.components
            let end = Date(timeIntervalSinceNow: Double(parts.seconds) + Double(parts.attoseconds) * 1e-18)
            while free.isEmpty {
                if allowsNextDrawableTimeout {
                    guard condition.wait(until: end) else { throw RealityKitError.unsupported("No drawable was free in time") }
                } else {
                    condition.wait()
                }
            }
            return Drawable(queue: self, texture: free.removeFirst())
        }

        fileprivate func present(_ texture: any MTLTexture) {
            condition.lock()
            defer { condition.unlock() }
            // One presented and never drawn is free again.
            if let presented { recycle(presented) }
            presented = texture
        }

        fileprivate func release(_ texture: any MTLTexture) {
            condition.lock()
            defer { condition.unlock() }
            recycle(texture)
        }

        private func recycle(_ texture: any MTLTexture) {
            free.append(texture)
            condition.signal()
        }

        func changedStorage() -> Storage? {
            condition.lock()
            let texture = presented
            presented = nil
            condition.unlock()
            guard let texture else { return nil }
            defer { release(texture) }
            return MetalDevice.storage(of: texture)
        }
    }

    /// One of a queue's textures, to draw to and present. Present it once its commands are committed and done.
    class Drawable: @unchecked Sendable {

        public let drawableQueue: DrawableQueue
        public let texture: any MTLTexture
        private var isPresented = false

        fileprivate init(queue: DrawableQueue, texture: any MTLTexture) {
            drawableQueue = queue
            self.texture = texture
        }

        deinit {
            if !isPresented { drawableQueue.release(texture) }
        }

        /// Shows it from the next frame.
        public func present() {
            guard !isPresented else { return }
            isPresented = true
            drawableQueue.present(texture)
        }

        /// Shows it from the next frame, as `present()` does: every frame here follows a scene's update.
        public func presentOnSceneUpdate() {
            present()
        }
    }
}

/// Writes an image in one of Metal's formats.
struct PixelWriter {

    private let format: MTLPixelFormat
    let bytesPerPixel: Int

    init?(_ format: MTLPixelFormat) {
        switch format {
        case .r8Unorm, .rg8Unorm, .rgba8Unorm, .rgba8Unorm_srgb, .bgra8Unorm, .bgra8Unorm_srgb, .r32Float, .rg32Float, .rgba32Float:
            bytesPerPixel = PixelReader(format)!.bytesPerPixel
        default: return nil
        }
        self.format = format
    }

    func bytes(of image: ImageBuffer) -> [UInt8] {
        let isFloat = [.r32Float, .rg32Float, .rgba32Float].contains(format), isBGRA = [.bgra8Unorm, .bgra8Unorm_srgb].contains(format)
        let channels = bytesPerPixel / (isFloat ? 4 : 1)
        // Bytes go as they are to bytes; linear floats go to bytes as sRGB, and bytes to floats as linear light.
        let light = isFloat || image.format != .rgba8 ? EnvironmentMap(image: image).linearPixels() : []
        if isFloat { return light.flatMap { pixel in (0..<channels).flatMap { withUnsafeBytes(of: pixel[$0]) { Array($0) } } } }
        let source = image.format == .rgba8 ? image : ImageBuffer(linear: light, width: image.width, height: image.height, isFloat: false)
        var bytes: [UInt8] = []
        bytes.reserveCapacity(image.width * image.height * channels)
        for y in 0..<source.height {
            for x in 0..<source.width {
                let start = y * source.bytesPerRow + x * 4
                for c in 0..<channels { bytes.append(source.pixels[start + (isBGRA && c < 3 ? 2 - c : c)]) }
            }
        }
        return bytes
    }
}
#endif
