#if canImport(Metal)
import Foundation
public import Metal
import SceneCore
import SceneMetal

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

/// Works on finished frames in Metal: those Metal drew where they are, and those OpenGL did taken to its textures and back.
@MainActor
final class MetalFrames {

    /// Nil where there's no Metal device.
    static let shared: MetalFrames? = {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        return MetalFrames(device: device)
    }()

    private static var others: [UInt64: MetalFrames] = [:]

    /// For work on a device, which may not be the system's own.
    static func on(_ device: any MTLDevice) -> MetalFrames? {
        if let shared, shared.device === device { return shared }
        if let made = others[device.registryID] { return made }
        let made = MetalFrames(device: device)
        others[device.registryID] = made
        return made
    }

    let device: any MTLDevice
    let queue: any MTLCommandQueue

    /// What draws frames into textures of each format.
    private var pipelines: [Pass: any MTLRenderPipelineState] = [:]
    private var library: (any MTLLibrary)?
    private var writesDepth: (any MTLDepthStencilState)?

    /// A way to draw a frame over all of a texture.
    struct Pass: Hashable {
        enum Kind: String {
            /// Its values as they are.
            case plain
            /// Its light, over what's there, in Display P3's primaries.
            case displayP3
            /// Its depth, 1 at the near plane and 0 at the far one.
            case depth
        }

        var kind: Kind
        var format: MTLPixelFormat
    }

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

    private func makeDepthTexture(width: Int, height: Int) -> (any MTLTexture)? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: width, height: height, mipmapped: false)
        descriptor.usage = [.shaderRead, .renderTarget]
        descriptor.storageMode = .private
        return device.makeTexture(descriptor: descriptor)
    }

    private func depthTexture(of packed: ImageBuffer) -> (any MTLTexture)? {
        guard let texture = makeDepthTexture(width: packed.width, height: packed.height) else { return nil }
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

    // MARK: Frames that Metal drew

    /// The textures work on a view's frames is done in, kept from one to the next. Each view has its own.
    struct Work {
        fileprivate var textures: [String: any MTLTexture] = [:]

        fileprivate mutating func texture(_ name: String, _ width: Int, _ height: Int, _ make: () -> (any MTLTexture)?) -> (any MTLTexture)? {
            if let kept = textures[name], kept.width == width, kept.height == height { return kept }
            let made = make()
            textures[name] = made
            return made
        }
    }

    /// Runs Metal work over a frame where it was drawn, one piece after another, and gives what the last made, rows from the top.
    func process(_ frame: MetalRenderBackend.Frame, in work: inout Work, projection: Matrix4x4, time: TimeInterval,
                 _ effects: [(borrowing PostProcessEffectContext<any MTLCommandBuffer>) -> Void]) throws -> any MTLTexture {
        let width = frame.colorTexture.width, height = frame.colorTexture.height, commands = frame.commandBuffer
        guard let drawn = frame.depthTexture, var color = work.texture("color", width, height, { makeTexture(width: width, height: height) }),
              let plain = color.makeTextureView(pixelFormat: .rgba8Unorm),
              let depth = work.texture("depth", width, height, { makeDepthTexture(width: width, height: height) }) else {
            throw RealityKitError.unsupported("There's no memory for a frame")
        }
        try draw(frame.colorTexture, isUpsideDown: true, .plain, over: plain, commands)
        try draw(drawn, isUpsideDown: true, .depth, over: depth, commands)
        for (index, encode) in effects.enumerated() {
            guard let target = work.texture("target\(index)", width, height, { makeTexture(width: width, height: height) }) else {
                throw RealityKitError.unsupported("There's no memory for a frame")
            }
            encode(PostProcessEffectContext(device: device, commandBuffer: commands, sourceColorTexture: color, sourceDepthTexture: depth,
                                            targetColorTexture: target, projection: Self.reversed(projection), time: time))
            color = target
        }
        return color
    }

    /// Reads a frame back, once its commands are done.
    func image(of texture: any MTLTexture, reading buffer: any MTLBuffer) -> ImageBuffer {
        image(in: buffer, width: texture.width, height: texture.height)
    }

    /// Draws a texture over a part of another, or all of it: a frame's rows are from the bottom up as it's drawn.
    func draw(_ source: any MTLTexture, isUpsideDown: Bool, _ kind: Pass.Kind, over target: any MTLTexture, in viewport: MTLViewport? = nil,
              _ commands: any MTLCommandBuffer) throws {
        let descriptor = MTLRenderPassDescriptor()
        if kind == .depth {
            descriptor.depthAttachment.texture = target
            descriptor.depthAttachment.loadAction = .dontCare
            descriptor.depthAttachment.storeAction = .store
        } else {
            descriptor.colorAttachments[0].texture = target
            descriptor.colorAttachments[0].loadAction = kind == .plain ? .dontCare : .load
            descriptor.colorAttachments[0].storeAction = .store
        }
        let pipeline = try pipeline(for: Pass(kind: kind, format: target.pixelFormat))
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: descriptor) else {
            throw RealityKitError.unsupported("Metal has no room for more work")
        }
        encoder.setRenderPipelineState(pipeline)
        if kind == .depth, let writesDepth { encoder.setDepthStencilState(writesDepth) }
        if let viewport { encoder.setViewport(viewport) }
        var flip: Float = isUpsideDown ? 1 : 0
        encoder.setVertexBytes(&flip, length: 4, index: 0)
        encoder.setFragmentTexture(source, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    private func pipeline(for pass: Pass) throws -> any MTLRenderPipelineState {
        if let made = pipelines[pass] { return made }
        let library = try self.library ?? device.makeLibrary(source: """
        #include <metal_stdlib>
        using namespace metal;
        struct Corner { float4 position [[position]]; float2 uv; };
        vertex Corner corner(uint id [[vertex_id]], constant float &flip [[buffer(0)]]) {
            float2 uv = float2((id << 1) & 2, id & 2);
            return { float4(uv.x * 2 - 1, 1 - uv.y * 2, 0, 1), float2(uv.x, mix(uv.y, 1 - uv.y, flip)) };
        }
        constexpr sampler nearest_texel(filter::nearest);
        fragment float4 plain(Corner in [[stage_in]], texture2d<float> frame [[texture(0)]]) {
            return frame.sample(nearest_texel, in.uv);
        }
        // A frame's colour is covered by its alpha once already, where it's clear behind.
        fragment float4 displayP3(Corner in [[stage_in]], texture2d<float> frame [[texture(0)]]) {
            float4 color = frame.sample(nearest_texel, in.uv);
            // sRGB's primaries in Display P3's.
            return float4(float3x3(float3(0.8224620, 0.0331942, 0.0170826), float3(0.1775380, 0.9668058, 0.0723974),
                                   float3(0.0, 0.0, 0.9105199)) * color.rgb, color.a);
        }
        struct Depth { float value [[depth(any)]]; };
        fragment Depth depth(Corner in [[stage_in]], depth2d<float> frame [[texture(0)]]) {
            return { 1 - frame.sample(nearest_texel, in.uv) };
        }
        """, options: nil)
        self.library = library
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "corner")
        descriptor.fragmentFunction = library.makeFunction(name: pass.kind.rawValue)
        if pass.kind == .depth {
            descriptor.depthAttachmentPixelFormat = pass.format
            let state = MTLDepthStencilDescriptor()
            state.depthCompareFunction = .always
            state.isDepthWriteEnabled = true
            writesDepth = device.makeDepthStencilState(descriptor: state)
        } else {
            let color = descriptor.colorAttachments[0]!
            color.pixelFormat = pass.format
            color.isBlendingEnabled = pass.kind == .displayP3
            color.sourceRGBBlendFactor = .one
            color.sourceAlphaBlendFactor = .one
            color.destinationRGBBlendFactor = .oneMinusSourceAlpha
            color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        }
        let made = try device.makeRenderPipelineState(descriptor: descriptor)
        pipelines[pass] = made
        return made
    }
}
#endif
