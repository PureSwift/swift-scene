#if canImport(Metal)
import Foundation
import Metal
import SceneCore

/// A lock, for what's shared between contexts.
final class NSLockBox: Sendable {
    private let lock = NSLock()
    func withLock<Result>(_ body: () -> Result) -> Result {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
}

/// Buffers that hold uniforms until what reads them is drawn, used again afterwards.
final class Pages: @unchecked Sendable {

    static let size = 1 << 20

    private let lock = NSLockBox()
    private var free: [any MTLBuffer] = []
    /// Those the open command buffer reads, the last being filled.
    private var filling: [any MTLBuffer] = []
    private var used = Pages.size

    /// Puts bytes where a draw can read them.
    func place(_ bytes: [UInt8], _ device: any MTLDevice) -> (buffer: any MTLBuffer, offset: Int)? {
        if bytes.count > Self.size {
            return device.makeBuffer(bytes: bytes, length: bytes.count, options: .storageModeShared).map { ($0, 0) }
        }
        if used + bytes.count > Self.size {
            guard let page = lock.withLock({ free.popLast() }) ?? device.makeBuffer(length: Self.size, options: .storageModeShared) else { return nil }
            filling.append(page)
            used = 0
        }
        let page = filling[filling.count - 1], offset = used
        bytes.withUnsafeBytes { source in
            if let base = source.baseAddress { page.contents().advanced(by: offset).copyMemory(from: base, byteCount: source.count) }
        }
        // As far apart as any Mac's GPU asks.
        used = (used + bytes.count + 255) / 256 * 256
        return (page, offset)
    }

    /// Lets the pages filled be used again once a command buffer's done.
    func finish(with commands: any MTLCommandBuffer) {
        let done = PageList(buffers: filling)
        filling = []
        used = Self.size
        guard !done.buffers.isEmpty else { return }
        commands.addCompletedHandler { [self] _ in
            lock.withLock { free += done.buffers }
        }
    }

    private struct PageList: @unchecked Sendable {
        let buffers: [any MTLBuffer]
    }
}

extension MetalGL {

    struct SamplerKey: Hashable {
        var minification: Int32
        var magnification: Int32
        var wrapS: Int32
        var wrapT: Int32
        var maxLevel: Int32
        var comparison: Int32
    }

    static func pixelFormat(_ format: Enum) -> MTLPixelFormat {
        switch format {
        case GL.r8: .r8Unorm
        case GL.rgba16f: .rgba16Float
        case GL.rgba32f: .rgba32Float
        // Every Apple GPU has these two; not all have 24-bit depth.
        case GL.depthComponent16, GL.depthComponent24: .depth32Float
        case GL.depth24Stencil8: .depth32Float_stencil8
        default: .rgba8Unorm
        }
    }

    static func isDepth(_ format: MTLPixelFormat) -> Bool { format == .depth32Float || format == .depth32Float_stencil8 }

    func makeTexture(format: MTLPixelFormat, width: Int, height: Int, levels: Int, isTarget: Bool, samples: Int = 1) -> any MTLTexture {
        let descriptor = MTLTextureDescriptor()
        descriptor.pixelFormat = format
        descriptor.width = max(width, 1)
        descriptor.height = max(height, 1)
        descriptor.mipmapLevelCount = levels
        descriptor.usage = isTarget ? [.renderTarget, .shaderRead] : .shaderRead
        if samples > 1 {
            descriptor.textureType = .type2DMultisample
            descriptor.sampleCount = samples
        }
        if isTarget {
            descriptor.storageMode = .private
        } else {
            #if os(macOS) || targetEnvironment(macCatalyst)
            descriptor.storageMode = isUnified ? .shared : .managed
            #else
            descriptor.storageMode = .shared
            #endif
        }
        guard let texture = device.makeTexture(descriptor: descriptor) else { preconditionFailure("Metal can't make a texture of \(width) × \(height)") }
        return texture
    }

    func setImage(_ texture: Texture, level: Int, format: Enum, width: Int, height: Int, type: Enum, source: Enum, data: UnsafeRawPointer?) {
        if level == 0 {
            texture.texture = nil
            texture.pending = [:]
            texture.format = format
            texture.width = width
            texture.height = height
        }
        guard let data else { return }
        let count = width * height
        func copied<Element>(_ count: Int, as: Element.Type) -> [Element] {
            [Element](unsafeUninitializedCapacity: count) { buffer, initialized in
                UnsafeMutableRawBufferPointer(buffer).copyMemory(from: UnsafeRawBufferPointer(start: data, count: count * MemoryLayout<Element>.stride))
                initialized = count
            }
        }
        let bytes: [UInt8]
        switch (Self.pixelFormat(format), source, type) {
        case (.rgba8Unorm, GL.rgb, _):
            // Metal has no textures of three bytes.
            let rgb = copied(count * 3, as: UInt8.self)
            var rgba = [UInt8](repeating: 255, count: count * 4)
            for pixel in 0..<count {
                rgba[pixel * 4] = rgb[pixel * 3]
                rgba[pixel * 4 + 1] = rgb[pixel * 3 + 1]
                rgba[pixel * 4 + 2] = rgb[pixel * 3 + 2]
            }
            bytes = rgba
        case (.rgba16Float, _, GL.float):
            bytes = copied(count * 4, as: Float.self).map { HalfFloat.bits(from: $0) }.withUnsafeBytes { Array($0) }
        case (.rgba32Float, _, _):
            bytes = copied(count * 16, as: UInt8.self)
        case (.r8Unorm, _, _):
            bytes = copied(count, as: UInt8.self)
        default:
            bytes = copied(count * 4, as: UInt8.self)
        }
        texture.pending[level] = (width, height, bytes)
    }

    /// A texture as Metal has it, made of the levels it's been given.
    func realize(_ texture: Texture, hasMipmaps: Bool = false) -> any MTLTexture {
        if let made = texture.texture, texture.pending.isEmpty { return made }
        let format = Self.pixelFormat(texture.format)
        if texture.pending.isEmpty {
            let made = makeTexture(format: format, width: texture.width, height: texture.height, levels: 1, isTarget: true, samples: texture.samples)
            texture.texture = made
            return made
        }
        var levels = 1
        if hasMipmaps {
            levels = max(texture.width, texture.height, 1).bitWidth - max(texture.width, texture.height, 1).leadingZeroBitCount
        } else {
            while texture.pending[levels] != nil { levels += 1 }
        }
        let made = makeTexture(format: format, width: texture.width, height: texture.height, levels: levels, isTarget: false)
        let pixel = format == .r8Unorm ? 1 : format == .rgba16Float ? 8 : format == .rgba32Float ? 16 : 4
        for (level, image) in texture.pending where level < levels && image.width > 0 && image.height > 0 {
            made.replace(region: MTLRegionMake2D(0, 0, min(image.width, max(texture.width >> level, 1)), min(image.height, max(texture.height >> level, 1))),
                         mipmapLevel: level, withBytes: image.bytes, bytesPerRow: image.width * pixel)
        }
        texture.pending = [:]
        texture.texture = made
        return made
    }

    func generateMipmaps(of texture: Texture) {
        let made = realize(texture, hasMipmaps: true)
        guard made.mipmapLevelCount > 1 else { return }
        endPass()
        guard let blit = commandBuffer().makeBlitCommandEncoder() else { return }
        blit.generateMipmaps(for: made)
        blit.endEncoding()
    }

    func sampler(for texture: Texture) -> any MTLSamplerState {
        if let known = texture.sampler { return known }
        func parameter(_ name: Enum, _ initial: Int32) -> Int32 { texture.parameters[name] ?? initial }
        let comparison = parameter(GL.compareMode, 0) == GL.compareToTexture ? parameter(GL.compareFunction, Int32(GL.lessOrEqual)) : 0
        let key = SamplerKey(minification: parameter(GL.minFilter, GL.nearestMipmapLinear), magnification: parameter(GL.magFilter, GL.linear),
                             wrapS: parameter(GL.wrapS, GL.repeating), wrapT: parameter(GL.wrapT, GL.repeating),
                             maxLevel: parameter(GL.maxLevel, 1000), comparison: comparison)
        if let known = samplers[key] {
            texture.sampler = known
            return known
        }
        let descriptor = MTLSamplerDescriptor()
        descriptor.magFilter = key.magnification == GL.nearest ? .nearest : .linear
        descriptor.minFilter = [GL.nearest, GL.nearestMipmapNearest, GL.nearestMipmapLinear].contains(key.minification) ? .nearest : .linear
        descriptor.mipFilter = switch key.minification {
        case GL.nearest, GL.linear: .notMipmapped
        case GL.nearestMipmapNearest, GL.linearMipmapNearest: .nearest
        default: .linear
        }
        func address(_ mode: Int32) -> MTLSamplerAddressMode {
            switch mode {
            case GL.clampToEdge: .clampToEdge
            case GL.mirroredRepeat: .mirrorRepeat
            case GL.clampToBorder: .clampToBorderColor
            default: .repeat
            }
        }
        descriptor.sAddressMode = address(key.wrapS)
        descriptor.tAddressMode = address(key.wrapT)
        descriptor.borderColor = .transparentBlack
        descriptor.lodMaxClamp = Float(key.maxLevel)
        if key.comparison != 0 { descriptor.compareFunction = Self.comparison(UInt32(key.comparison)) }
        guard let made = device.makeSamplerState(descriptor: descriptor) else { preconditionFailure("Metal can't make a sampler") }
        samplers[key] = made
        texture.sampler = made
        return made
    }

    static func comparison(_ function: Enum) -> MTLCompareFunction {
        switch function {
        case GL.never: .never
        case GL.less: .less
        case GL.equal: .equal
        case GL.lessOrEqual: .lessEqual
        case GL.greater: .greater
        case GL.notEqual: .notEqual
        case GL.greaterOrEqual: .greaterEqual
        default: .always
        }
    }

    // MARK: Copying

    /// Copies one framebuffer's colour or depth to another's, making one of a pixel's samples.
    func copy(_ from: Texture?, to: Texture?, width: Int, height: Int) {
        guard let from, let to, from !== to else { return }
        let source = realize(from), target = realize(to)
        // As OpenGL refuses to between two kinds of depth; a frame of light isn't written as one of bytes this way either.
        guard source.pixelFormat == target.pixelFormat else { return }
        endPass()
        let width = min(width, source.width, target.width), height = min(height, source.height, target.height)
        let isWhole = source.width == target.width && source.height == target.height && width == target.width && height == target.height
        var copied = source
        if source.sampleCount > 1, target.sampleCount == 1 {
            let resolved = isWhole ? target : makeTexture(format: source.pixelFormat, width: source.width, height: source.height, levels: 1, isTarget: true)
            let descriptor = MTLRenderPassDescriptor()
            func resolve(_ attachment: MTLRenderPassAttachmentDescriptor) {
                attachment.texture = source
                attachment.resolveTexture = resolved
                attachment.loadAction = .load
                attachment.storeAction = .storeAndMultisampleResolve
            }
            if Self.isDepth(source.pixelFormat) {
                resolve(descriptor.depthAttachment)
                descriptor.depthAttachment.depthResolveFilter = .sample0
                if source.pixelFormat == .depth32Float_stencil8 {
                    descriptor.stencilAttachment.texture = source
                    descriptor.stencilAttachment.loadAction = .load
                    descriptor.stencilAttachment.storeAction = .store
                }
            } else {
                resolve(descriptor.colorAttachments[0])
            }
            commandBuffer().makeRenderCommandEncoder(descriptor: descriptor)?.endEncoding()
            if isWhole { return }
            copied = resolved
        }
        guard let blit = commandBuffer().makeBlitCommandEncoder() else { return }
        blit.copy(from: copied, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: width, height: height, depth: 1),
                  to: target, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin())
        blit.endEncoding()
    }

    /// Reads a framebuffer's pixels, waiting for them to be drawn; rows as they're stored, from the bottom.
    func readPixels(of from: Texture?, x: Int, y: Int, width: Int, height: Int, isFloat: Bool, into pixels: UnsafeMutableRawPointer) {
        guard let from, width > 0, height > 0 else { return }
        let source = realize(from)
        let pixel = source.pixelFormat == .rgba16Float ? 8 : source.pixelFormat == .rgba32Float ? 16 : 4
        let across = min(width, source.width - x), down = min(height, source.height - y)
        guard across > 0, down > 0, source.sampleCount == 1 else { return }
        endPass()
        // As far apart as any GPU asks rows to be.
        let stride = (across * pixel + 255) / 256 * 256
        guard let buffer = device.makeBuffer(length: stride * down, options: .storageModeShared), let blit = commandBuffer().makeBlitCommandEncoder() else { return }
        blit.copy(from: source, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: x, y: y, z: 0),
                  sourceSize: MTLSize(width: across, height: down, depth: 1), to: buffer, destinationOffset: 0,
                  destinationBytesPerRow: stride, destinationBytesPerImage: stride * down)
        blit.endEncoding()
        finish(waits: true)
        let isSame = pixel == (isFloat ? 16 : 4)
        for row in 0..<down {
            let line = buffer.contents().advanced(by: row * stride)
            let target = pixels.advanced(by: row * width * (isFloat ? 16 : 4))
            if isSame {
                target.copyMemory(from: line, byteCount: across * pixel)
                continue
            }
            for component in 0..<(across * 4) {
                let value: Float = switch pixel {
                case 8: HalfFloat.float(fromBits: line.load(fromByteOffset: component * 2, as: UInt16.self))
                case 16: line.load(fromByteOffset: component * 4, as: Float.self)
                default: Float(line.load(fromByteOffset: component, as: UInt8.self)) / 255
                }
                if isFloat {
                    target.storeBytes(of: value, toByteOffset: component * 4, as: Float.self)
                } else {
                    target.storeBytes(of: UInt8(min(max(value, 0), 1) * 255 + 0.5), toByteOffset: component, as: UInt8.self)
                }
            }
        }
    }
}
#endif
