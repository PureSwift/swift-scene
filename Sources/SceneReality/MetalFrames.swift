#if canImport(Metal)
import Foundation
public import Metal
import SceneCore

/// Metal work over a finished frame, as RealityKit's `PostProcessEffect`, for a `RealityView`'s rendering effects.
public protocol PostProcessEffect: Sendable {

    /// Called once, before its first frame.
    nonisolated mutating func prepare(for device: any MTLDevice)

    /// Encodes work that makes the context's target from its frame.
    nonisolated mutating func postProcess(context: borrowing PostProcessEffectContext<any MTLCommandBuffer>)
}

public extension PostProcessEffect {
    func prepare(for device: any MTLDevice) {}
}

/// What an effect works on, as RealityKit's `PostProcessEffectContext`.
public struct PostProcessEffectContext<CommandBuffer>: ~Copyable {
    public var device: any MTLDevice
    public var commandBuffer: CommandBuffer
    /// The finished frame.
    public var sourceColorTexture: any MTLTexture
    /// Its depth: 1 at the near plane, 0 at the far one and where there's nothing.
    public var sourceDepthTexture: any MTLTexture
    /// What to write.
    public var targetColorTexture: any MTLTexture
    /// The projection it was drawn with, to that depth.
    public var projection: Matrix4x4
    public var time: TimeInterval
}

public extension ARView {

    /// What `RenderCallbacks.postProcess` works on, as RealityKit's.
    struct PostProcessContext {
        public var device: any MTLDevice
        public var commandBuffer: any MTLCommandBuffer
        /// The finished frame.
        public var sourceColorTexture: any MTLTexture
        /// Its depth: 1 at the near plane, 0 at the far one and where there's nothing.
        public var sourceDepthTexture: any MTLTexture
        /// What to write.
        public var targetColorTexture: any MTLTexture
        /// The projection it was drawn with, to that depth.
        public var projection: Matrix4x4
        public var time: TimeInterval

        public init(_ device: any MTLDevice, _ commandBuffer: any MTLCommandBuffer, _ sourceColorTexture: any MTLTexture,
                    _ sourceDepthTexture: any MTLTexture, _ targetColorTexture: any MTLTexture, _ projection: Matrix4x4, _ time: TimeInterval) {
            self.device = device
            self.commandBuffer = commandBuffer
            self.sourceColorTexture = sourceColorTexture
            self.sourceDepthTexture = sourceDepthTexture
            self.targetColorTexture = targetColorTexture
            self.projection = projection
            self.time = time
        }

        init(_ context: borrowing PostProcessEffectContext<any MTLCommandBuffer>) {
            self.init(context.device, context.commandBuffer, context.sourceColorTexture, context.sourceDepthTexture,
                      context.targetColorTexture, context.projection, context.time)
        }
    }
}

/// Takes frames, which OpenGL draws, to Metal's textures and back.
@MainActor
final class MetalFrames {

    /// Nil where there's no Metal device.
    static let shared: MetalFrames? = {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        return MetalFrames(device: device)
    }()

    let device: any MTLDevice
    let queue: any MTLCommandQueue

    /// What draws frames into textures of each format.
    var pipelines: [MTLPixelFormat: any MTLRenderPipelineState] = [:]

    private init?(device: any MTLDevice) {
        guard let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.queue = queue
    }

    /// Draws a frame's depth as colour, its first 24 bits in red, green and blue.
    static let depthPass = PostProcessPass(source: """
    vec4 postProcess(vec2 uv) {
        float depth = min(floor(clamp(texture(u_sourceDepth, uv).r, 0.0, 1.0) * 16777215.0 + 0.5), 16777215.0);
        float high = floor(depth / 65536.0);
        float middle = floor((depth - high * 65536.0) / 256.0);
        return vec4(high, middle, depth - high * 65536.0 - middle * 256.0, 255.0) / 255.0;
    }
    """)

    /// Runs Metal work over a frame; nil if there's no memory for it.
    func process(_ frame: ImageBuffer, depth: ImageBuffer, projection: Matrix4x4, time: TimeInterval,
                 _ encode: (borrowing PostProcessEffectContext<any MTLCommandBuffer>) -> Void) -> ImageBuffer? {
        guard frame.width == depth.width, frame.height == depth.height,
              let color = texture(of: frame), let depthTexture = depthTexture(of: depth),
              let target = makeTexture(width: frame.width, height: frame.height), let commands = queue.makeCommandBuffer() else { return nil }
        encode(PostProcessEffectContext(device: device, commandBuffer: commands, sourceColorTexture: color, sourceDepthTexture: depthTexture,
                                        targetColorTexture: target, projection: Self.reversed(projection), time: time))
        let result = read(target, commands)
        commands.commit()
        commands.waitUntilCompleted()
        return result.map { image(in: $0, width: frame.width, height: frame.height) }
    }

    /// A projection to depths from 1 at the near plane to 0 at the far one, of one to OpenGL's -1 to 1.
    static func reversed(_ projection: Matrix4x4) -> Matrix4x4 {
        Matrix4x4(columns: (SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, -0.5, 0), SIMD4(0, 0, 0.5, 1))) * projection
    }

    func makeTexture(width: Int, height: Int, format: MTLPixelFormat = .rgba8Unorm_srgb) -> (any MTLTexture)? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
        descriptor.usage = [.shaderRead, .shaderWrite, .renderTarget, .pixelFormatView]
        descriptor.storageMode = .private
        return device.makeTexture(descriptor: descriptor)
    }

    /// A frame as a texture.
    func texture(of frame: ImageBuffer) -> (any MTLTexture)? {
        guard let texture = makeTexture(width: frame.width, height: frame.height,
                                        format: frame.format == .rgba32Float ? .rgba32Float : .rgba8Unorm_srgb) else { return nil }
        return copy(frame.pixels, rowBytes: frame.bytesPerRow, to: texture) ? texture : nil
    }

    private func depthTexture(of packed: ImageBuffer) -> (any MTLTexture)? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: packed.width, height: packed.height, mipmapped: false)
        descriptor.usage = [.shaderRead, .renderTarget]
        descriptor.storageMode = .private
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        let depths = (0..<packed.width * packed.height).map { i in
            let depth = Int(packed.pixels[i * 4]) << 16 | Int(packed.pixels[i * 4 + 1]) << 8 | Int(packed.pixels[i * 4 + 2])
            return 1 - Float(depth) / 16777215
        }
        return copy(depths, rowBytes: packed.width * 4, to: texture) ? texture : nil
    }

    private func copy<Element>(_ values: [Element], rowBytes: Int, to texture: any MTLTexture) -> Bool {
        guard let buffer = values.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }),
              let commands = queue.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder() else { return false }
        blit.copy(from: buffer, sourceOffset: 0, sourceBytesPerRow: rowBytes, sourceBytesPerImage: rowBytes * texture.height,
                  sourceSize: MTLSize(width: texture.width, height: texture.height, depth: 1), to: texture, destinationSlice: 0,
                  destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
        blit.endEncoding()
        commands.commit()
        return true
    }

    /// Encodes a texture's copy to a buffer.
    func read(_ texture: any MTLTexture, _ commands: any MTLCommandBuffer) -> (any MTLBuffer)? {
        let rowBytes = texture.width * 4
        guard let buffer = device.makeBuffer(length: rowBytes * texture.height, options: .storageModeShared),
              let blit = commands.makeBlitCommandEncoder() else { return nil }
        blit.copy(from: texture, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                  sourceSize: MTLSize(width: texture.width, height: texture.height, depth: 1), to: buffer, destinationOffset: 0,
                  destinationBytesPerRow: rowBytes, destinationBytesPerImage: rowBytes * texture.height)
        blit.endEncoding()
        return buffer
    }

    private func image(in buffer: any MTLBuffer, width: Int, height: Int) -> ImageBuffer {
        ImageBuffer(width: width, height: height, format: .rgba8,
                    pixels: Array(UnsafeRawBufferPointer(start: buffer.contents(), count: width * height * 4)))
    }
}
#endif
