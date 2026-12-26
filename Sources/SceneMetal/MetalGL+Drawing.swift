#if canImport(Metal)
import Metal

extension MetalGL {

    /// What a pass draws into, and what its encoder was last told, so as to tell it only what's changed.
    struct PassState {
        var framebuffer: Name
        var colorFormat: MTLPixelFormat
        var depthFormat: MTLPixelFormat
        var stencilFormat: MTLPixelFormat
        var samples: Int
        /// Whether its samples are all in the middles of its pixels, for what isn't smoothed.
        var isAliased: Bool
        var pipeline: ObjectIdentifier?
        var depth: ObjectIdentifier?
        var vertexTextures: [ObjectIdentifier?] = Array(repeating: nil, count: 32)
        var fragmentTextures: [ObjectIdentifier?] = Array(repeating: nil, count: 32)
        var vertexSamplers: [ObjectIdentifier?] = Array(repeating: nil, count: 16)
        var fragmentSamplers: [ObjectIdentifier?] = Array(repeating: nil, count: 16)
    }

    struct PipelineKey: Hashable {
        var program: Int
        var attributes: [Attribute]
        var colorFormat: MTLPixelFormat
        var depthFormat: MTLPixelFormat
        var stencilFormat: MTLPixelFormat
        var samples: Int
        var isBlended: Bool
        var blend: [Enum]
        var mask: UInt
    }

    struct DepthKey: Hashable {
        var isTested: Bool
        var isWritten: Bool
        var function: Enum
        var isStenciled: Bool
        var stencilFunction: Enum
        var stencilMask: UInt32
        var operations: [Enum]
    }

    /// Where the values of the streams a mesh lacks are.
    private static let constantBuffer = 29

    func commandBuffer() -> any MTLCommandBuffer {
        if let commands { return commands }
        guard let made = queue.makeCommandBuffer() else { preconditionFailure("Metal can't make a command buffer") }
        commands = made
        return made
    }

    /// Sends what's been drawn to the GPU.
    func finish(waits: Bool = false) {
        endPass()
        // What was cleared and not drawn into since is still to be cleared.
        for (name, framebuffer) in framebuffers.objects where framebuffer.hasClear { clearNow(name) }
        guard let commands else { return }
        self.commands = nil
        pages.finish(with: commands)
        commands.commit()
        if waits { commands.waitUntilCompleted() }
    }

    func endPass() {
        encoder?.endEncoding()
        encoder = nil
        pass = nil
    }

    // MARK: Passes

    private func descriptor(of framebuffer: inout Framebuffer) -> MTLRenderPassDescriptor {
        let descriptor = MTLRenderPassDescriptor()
        if let color = framebuffer.color {
            let attachment = descriptor.colorAttachments[0]
            attachment?.texture = realize(color)
            attachment?.storeAction = .store
            attachment?.loadAction = framebuffer.clearColor == nil ? .load : .clear
            if let clear = framebuffer.clearColor { attachment?.clearColor = clear }
        }
        if let depth = framebuffer.depth {
            descriptor.depthAttachment.texture = realize(depth)
            descriptor.depthAttachment.storeAction = .store
            descriptor.depthAttachment.loadAction = framebuffer.clearDepth ? .clear : .load
            descriptor.depthAttachment.clearDepth = 1
        }
        if let stencil = framebuffer.stencil {
            descriptor.stencilAttachment.texture = realize(stencil)
            descriptor.stencilAttachment.storeAction = .store
            descriptor.stencilAttachment.loadAction = framebuffer.clearStencil ? .clear : .load
            descriptor.stencilAttachment.clearStencil = 0
        }
        framebuffer.clearColor = nil
        framebuffer.clearDepth = false
        framebuffer.clearStencil = false
        return descriptor
    }

    /// Clears a framebuffer that nothing's drawn into.
    private func clearNow(_ name: Name) {
        guard var framebuffer = framebuffers[name], framebuffer.hasClear else { return }
        let descriptor = descriptor(of: &framebuffer)
        framebuffers[name] = framebuffer
        commandBuffer().makeRenderCommandEncoder(descriptor: descriptor)?.endEncoding()
    }

    /// A framebuffer about to be read, with what it's to be cleared to in it.
    func settled(_ name: Name) -> Framebuffer? {
        if framebuffers[name]?.hasClear == true {
            endPass()
            clearNow(name)
        }
        return framebuffers[name]
    }

    func clear(_ bits: UInt32) {
        guard var framebuffer = framebuffers[drawFramebuffer] else { return }
        if pass?.framebuffer == drawFramebuffer { endPass() }
        if bits & GL.colorBufferBit != 0, framebuffer.color != nil { framebuffer.clearColor = clearColor }
        if bits & GL.depthBufferBit != 0, framebuffer.depth != nil { framebuffer.clearDepth = true }
        if bits & GL.stencilBufferBit != 0, framebuffer.stencil != nil { framebuffer.clearStencil = true }
        framebuffers[drawFramebuffer] = framebuffer
    }

    /// The bound framebuffer's pass, begun if it isn't the one that's open.
    private func beginPass() -> (any MTLRenderCommandEncoder)? {
        guard var framebuffer = framebuffers[drawFramebuffer] else { return nil }
        let samples = framebuffer.color?.samples ?? framebuffer.depth?.samples ?? 1
        let isAliased = samples > 1 && !enabled.contains(GL.multisample) && device.areProgrammableSamplePositionsSupported
        if let encoder, let pass, pass.framebuffer == drawFramebuffer, pass.isAliased == isAliased { return encoder }
        guard framebuffer.color != nil || framebuffer.depth != nil else { return nil }
        endPass()
        // One that was only cleared may be what this one reads.
        for (name, other) in framebuffers.objects where name != drawFramebuffer && other.hasClear { clearNow(name) }
        let descriptor = descriptor(of: &framebuffer)
        framebuffers[drawFramebuffer] = framebuffer
        if isAliased { descriptor.setSamplePositions([MTLSamplePosition](repeating: MTLSamplePosition(x: 0.5, y: 0.5), count: samples)) }
        guard let made = commandBuffer().makeRenderCommandEncoder(descriptor: descriptor) else { return nil }
        encoder = made
        func format(_ texture: Texture?) -> MTLPixelFormat { texture.map { Self.pixelFormat($0.format) } ?? .invalid }
        pass = PassState(framebuffer: drawFramebuffer, colorFormat: format(framebuffer.color), depthFormat: format(framebuffer.depth),
                         stencilFormat: format(framebuffer.stencil), samples: samples, isAliased: isAliased)
        return made
    }

    // MARK: Drawing

    func draw(_ mode: Enum, count: Int, first: Int = 0, indexType: Enum? = nil, indexOffset: Int = 0) {
        guard count > 0, let program, let vertex = program.vertex, let fragment = program.fragment else { return }
        // Before the pass is begun, as what's drawn elsewhere has to have ended, and mipmaps to be made.
        let vertexTextures = program.vertexUnits.map { bound(program.units[$0]) }
        let fragmentTextures = program.fragmentUnits.map { bound(program.units[$0]) }
        let vertexHalves = program.vertexHalves.map { bound(program.units[$0]).0 }
        let fragmentHalves = program.fragmentHalves.map { bound(program.units[$0]).0 }
        guard let encoder = beginPass(), var pass else { return }
        let array = vertexArrays[vertexArray]
        guard let pipeline = pipeline(for: program, vertex, fragment, array, pass) else { return }
        if pass.pipeline != ObjectIdentifier(pipeline) {
            encoder.setRenderPipelineState(pipeline)
            pass.pipeline = ObjectIdentifier(pipeline)
        }
        let depth = depthState(hasDepth: pass.depthFormat != .invalid, hasStencil: pass.stencilFormat != .invalid)
        if pass.depth != ObjectIdentifier(depth) {
            encoder.setDepthStencilState(depth)
            pass.depth = ObjectIdentifier(depth)
        }
        encoder.setStencilReferenceValue(UInt32(bitPattern: stencilFunction.reference))
        encoder.setViewport(MTLViewport(originX: Double(viewport.x), originY: Double(viewport.y), width: Double(viewport.width),
                                        height: Double(viewport.height), znear: Double(depthRange.0), zfar: Double(depthRange.1)))
        // Turned over, what goes round one way goes round the other.
        encoder.setFrontFacing(frontFace == GL.ccw ? .clockwise : .counterClockwise)
        encoder.setCullMode(!enabled.contains(GL.cullFace) ? .none : cullFace == GL.front ? .front : .back)
        encoder.setTriangleFillMode(polygonMode == GL.line ? .lines : .fill)
        if enabled.contains(GL.polygonOffsetFill) {
            encoder.setDepthBias(polygonOffset.units, slopeScale: polygonOffset.factor, clamp: 0)
        } else {
            encoder.setDepthBias(0, slopeScale: 0, clamp: 0)
        }

        // The vertices.
        if !program.attributes.isEmpty {
            for location in Set(program.attributes) {
                guard let attribute = array?.attributes[location], attribute.isEnabled else { continue }
                encoder.setVertexBuffer(buffers[attribute.buffer]?.buffer, offset: attribute.offset, index: location)
            }
            constants.withUnsafeBytes { encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: Self.constantBuffer) }
        }
        /// The frame's numbers; and for a stage whose textures share sampler places, which each reads through, with those
        /// places' samplers: one for each way of sampling among them, while there's room.
        func frame(_ textures: [(any MTLTexture, any MTLSamplerState)], shares: Bool) -> (bytes: [UInt8], samplers: [any MTLSamplerState]) {
            var numbers: [Float] = [1, Float(viewport.height), 0, 0], places: [Int32] = [], samplers: [any MTLSamplerState] = []
            if shares {
                for (_, sampler) in textures.prefix(MetalShaderSource.sharedSamplerPlaces) {
                    if let known = samplers.firstIndex(where: { $0 === sampler }) {
                        places.append(Int32(known))
                    } else if samplers.count < MetalShaderSource.sharedSamplers {
                        places.append(Int32(samplers.count))
                        samplers.append(sampler)
                    } else {
                        places.append(0)
                    }
                }
                places += [Int32](repeating: 0, count: MetalShaderSource.sharedSamplerPlaces - places.count)
                if let first = samplers.first { samplers += Array(repeating: first, count: MetalShaderSource.sharedSamplers - samplers.count) }
            }
            return (numbers.withUnsafeMutableBytes { Array($0) } + places.withUnsafeBytes { Array($0) }, samplers)
        }
        let vertexFrame = frame(vertexTextures, shares: vertex.shader.sharesSamplers)
        let fragmentFrame = frame(fragmentTextures, shares: fragment.shader.sharesSamplers)
        vertexFrame.bytes.withUnsafeBytes { encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: MetalShaderSource.frameBuffer) }
        fragmentFrame.bytes.withUnsafeBytes { encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: MetalShaderSource.frameBuffer) }

        // The uniforms.
        func set(_ bytes: [UInt8], _ index: Int, isVertex: Bool) {
            guard !bytes.isEmpty, let (buffer, offset) = pages.place(bytes, device) else { return }
            if isVertex { encoder.setVertexBuffer(buffer, offset: offset, index: index) } else { encoder.setFragmentBuffer(buffer, offset: offset, index: index) }
        }
        set(program.vertexUniforms, MetalShaderSource.uniformBuffer, isVertex: true)
        set(program.fragmentUniforms, MetalShaderSource.uniformBuffer, isVertex: false)
        func setBlocks(_ names: [String], isVertex: Bool) {
            for (place, name) in names.enumerated() {
                guard let block = program.blocks.firstIndex(of: name), let buffer = buffers[uniformBindings[program.blockBindings[block]]]?.buffer else { continue }
                let index = MetalShaderSource.firstBlockBuffer + place
                if isVertex { encoder.setVertexBuffer(buffer, offset: 0, index: index) } else { encoder.setFragmentBuffer(buffer, offset: 0, index: index) }
            }
        }
        setBlocks(vertex.shader.blocks, isVertex: true)
        setBlocks(fragment.shader.blocks, isVertex: false)

        // The textures.
        for (index, (texture, sampler)) in vertexTextures.enumerated() {
            if pass.vertexTextures[index] != ObjectIdentifier(texture) {
                encoder.setVertexTexture(texture, index: index)
                pass.vertexTextures[index] = ObjectIdentifier(texture)
            }
            if !vertex.shader.sharesSamplers, pass.vertexSamplers[index] != ObjectIdentifier(sampler) {
                encoder.setVertexSamplerState(sampler, index: index)
                pass.vertexSamplers[index] = ObjectIdentifier(sampler)
            }
        }
        for (index, (texture, sampler)) in fragmentTextures.enumerated() {
            if pass.fragmentTextures[index] != ObjectIdentifier(texture) {
                encoder.setFragmentTexture(texture, index: index)
                pass.fragmentTextures[index] = ObjectIdentifier(texture)
            }
            if !fragment.shader.sharesSamplers, pass.fragmentSamplers[index] != ObjectIdentifier(sampler) {
                encoder.setFragmentSamplerState(sampler, index: index)
                pass.fragmentSamplers[index] = ObjectIdentifier(sampler)
            }
        }
        for (index, sampler) in vertexFrame.samplers.enumerated() where pass.vertexSamplers[index] != ObjectIdentifier(sampler) {
            encoder.setVertexSamplerState(sampler, index: index)
            pass.vertexSamplers[index] = ObjectIdentifier(sampler)
        }
        for (index, sampler) in fragmentFrame.samplers.enumerated() where pass.fragmentSamplers[index] != ObjectIdentifier(sampler) {
            encoder.setFragmentSamplerState(sampler, index: index)
            pass.fragmentSamplers[index] = ObjectIdentifier(sampler)
        }
        for (index, texture) in vertexHalves.enumerated() where pass.vertexTextures[vertexTextures.count + index] != ObjectIdentifier(texture) {
            encoder.setVertexTexture(texture, index: vertexTextures.count + index)
            pass.vertexTextures[vertexTextures.count + index] = ObjectIdentifier(texture)
        }
        for (index, texture) in fragmentHalves.enumerated() where pass.fragmentTextures[fragmentTextures.count + index] != ObjectIdentifier(texture) {
            encoder.setFragmentTexture(texture, index: fragmentTextures.count + index)
            pass.fragmentTextures[fragmentTextures.count + index] = ObjectIdentifier(texture)
        }
        self.pass = pass

        let primitive: MTLPrimitiveType = switch mode {
        case GL.points: .point
        case GL.lines: .line
        case GL.lineStrip: .lineStrip
        case GL.triangleStrip: .triangleStrip
        default: .triangle
        }
        if let indexType {
            guard let elements = array.flatMap({ buffers[$0.elements]?.buffer }) else { return }
            encoder.drawIndexedPrimitives(type: primitive, indexCount: count, indexType: indexType == GL.unsignedShort ? .uint16 : .uint32,
                                          indexBuffer: elements, indexBufferOffset: indexOffset)
        } else {
            encoder.drawPrimitives(type: primitive, vertexStart: first, vertexCount: count)
        }
    }

    /// The texture a unit has, and how it's sampled.
    private func bound(_ unit: Int) -> (any MTLTexture, any MTLSamplerState) {
        guard units.indices.contains(unit), let texture = textures[units[unit]] else { return (emptyTexture, sampler(for: Self.none)) }
        return (realize(texture), sampler(for: texture))
    }

    nonisolated(unsafe) private static let none = Texture()

    private func pipeline(for program: Program, _ vertex: Compiled, _ fragment: Compiled, _ array: VertexArray?, _ pass: PassState) -> (any MTLRenderPipelineState)? {
        // What the streams are and how they lie, but not which buffers they're in or where.
        let attributes = program.attributes.map { location -> Attribute in
            guard var attribute = array?.attributes[location], attribute.isEnabled else { return Attribute() }
            attribute.buffer = 0
            attribute.offset = 0
            return attribute
        }
        let isBlended = enabled.contains(GL.blend)
        let blend = blendFunction
        let key = PipelineKey(program: program.id, attributes: attributes, colorFormat: pass.colorFormat, depthFormat: pass.depthFormat,
                              stencilFormat: pass.stencilFormat, samples: pass.samples, isBlended: isBlended,
                              blend: isBlended ? [blend.0, blend.1, blend.2, blend.3] : [], mask: colorMask.rawValue)
        if let known = pipelines[key] { return known }
        guard !pipelineErrors.contains(key) else { return nil }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertex.function
        descriptor.fragmentFunction = fragment.function
        if !vertex.linked.isEmpty {
            let linked = MTLLinkedFunctions()
            linked.privateFunctions = vertex.linked
            descriptor.vertexLinkedFunctions = linked
        }
        if !fragment.linked.isEmpty {
            let linked = MTLLinkedFunctions()
            linked.privateFunctions = fragment.linked
            descriptor.fragmentLinkedFunctions = linked
        }
        descriptor.rasterSampleCount = pass.samples
        descriptor.depthAttachmentPixelFormat = pass.depthFormat
        descriptor.stencilAttachmentPixelFormat = pass.stencilFormat
        if pass.colorFormat != .invalid, let color = descriptor.colorAttachments[0] {
            color.pixelFormat = pass.colorFormat
            color.writeMask = colorMask
            color.isBlendingEnabled = isBlended
            color.sourceRGBBlendFactor = Self.factor(blend.0)
            color.destinationRGBBlendFactor = Self.factor(blend.1)
            color.sourceAlphaBlendFactor = Self.factor(blend.2)
            color.destinationAlphaBlendFactor = Self.factor(blend.3)
        }
        if !attributes.isEmpty {
            let layout = MTLVertexDescriptor()
            for (index, attribute) in attributes.enumerated() {
                let location = program.attributes[index]
                guard attribute.isEnabled else {
                    layout.attributes[index].format = .float4
                    layout.attributes[index].bufferIndex = Self.constantBuffer
                    layout.attributes[index].offset = location * 16
                    layout.layouts[Self.constantBuffer].stride = 256
                    layout.layouts[Self.constantBuffer].stepFunction = .constant
                    layout.layouts[Self.constantBuffer].stepRate = 0
                    continue
                }
                layout.attributes[index].format = Self.vertexFormat(attribute)
                layout.attributes[index].bufferIndex = location
                layout.attributes[index].offset = 0
                layout.layouts[location].stride = attribute.stride > 0 ? attribute.stride : attribute.count * (attribute.type == GL.unsignedByte ? 1 : 4)
                layout.layouts[location].stepFunction = .perVertex
            }
            descriptor.vertexDescriptor = layout
        }
        do {
            let made = try device.makeRenderPipelineState(descriptor: descriptor)
            pipelines[key] = made
            return made
        } catch {
            pipelineErrors.insert(key)
            pipelineLog.append(error.localizedDescription)
            program.log = error.localizedDescription
            return nil
        }
    }

    private static func vertexFormat(_ attribute: Attribute) -> MTLVertexFormat {
        if attribute.type == GL.unsignedByte { return attribute.isNormalized ? .uchar4Normalized : .uchar4 }
        return switch attribute.count {
        case 1: .float
        case 2: .float2
        case 3: .float3
        default: .float4
        }
    }

    private static func factor(_ factor: Enum) -> MTLBlendFactor {
        switch factor {
        case GL.zero: .zero
        case GL.sourceColor: .sourceColor
        case GL.oneMinusSourceColor: .oneMinusSourceColor
        case GL.sourceAlpha: .sourceAlpha
        case GL.oneMinusSourceAlpha: .oneMinusSourceAlpha
        case GL.destinationAlpha: .destinationAlpha
        case GL.oneMinusDestinationAlpha: .oneMinusDestinationAlpha
        case GL.destinationColor: .destinationColor
        case GL.oneMinusDestinationColor: .oneMinusDestinationColor
        default: .one
        }
    }

    private func depthState(hasDepth: Bool, hasStencil: Bool) -> any MTLDepthStencilState {
        // Without a test, OpenGL writes no depth either.
        let isTested = hasDepth && enabled.contains(GL.depthTest), isStenciled = hasStencil && enabled.contains(GL.stencilTest)
        let key = DepthKey(isTested: isTested, isWritten: isTested && depthMask, function: isTested ? depthFunction : GL.always,
                           isStenciled: isStenciled, stencilFunction: isStenciled ? stencilFunction.function : GL.always,
                           stencilMask: isStenciled ? stencilFunction.mask : 0,
                           operations: isStenciled ? [stencilOperation.fail, stencilOperation.depthFail, stencilOperation.pass] : [])
        if let known = depthStates[key] { return known }
        let descriptor = MTLDepthStencilDescriptor()
        descriptor.depthCompareFunction = Self.comparison(key.function)
        descriptor.isDepthWriteEnabled = key.isWritten
        if isStenciled {
            func operation(_ operation: Enum) -> MTLStencilOperation {
                switch operation {
                case GL.zero: .zero
                case GL.replace: .replace
                case GL.increment: .incrementClamp
                case GL.decrement: .decrementClamp
                case GL.invert: .invert
                default: .keep
                }
            }
            let stencil = MTLStencilDescriptor()
            stencil.stencilCompareFunction = Self.comparison(key.stencilFunction)
            stencil.readMask = key.stencilMask
            stencil.stencilFailureOperation = operation(stencilOperation.fail)
            stencil.depthFailureOperation = operation(stencilOperation.depthFail)
            stencil.depthStencilPassOperation = operation(stencilOperation.pass)
            descriptor.frontFaceStencil = stencil
            descriptor.backFaceStencil = stencil
        }
        guard let made = device.makeDepthStencilState(descriptor: descriptor) else { preconditionFailure("Metal can't make a depth state") }
        depthStates[key] = made
        return made
    }

    // MARK: Programs

    func link(_ program: Program) {
        program.vertex = program.shaders.first { $0.stage == .vertex }?.compiled
        program.fragment = program.shaders.first { $0.stage == .fragment }?.compiled
        program.log = ""
        guard let vertex = program.vertex, let fragment = program.fragment else {
            program.log = "ERROR: a program needs both stages, compiled"
            return
        }
        // Inputs go where they were asked to, and the rest where there's room.
        var taken = Set(program.boundAttributes.values)
        program.attributes = vertex.shader.attributes.map { name in
            if let location = program.boundAttributes[name] { return location }
            let free = (0..<16).first { !taken.contains($0) } ?? 0
            taken.insert(free)
            return free
        }
        program.vertexUniforms = [UInt8](repeating: 0, count: vertex.shader.uniformSize)
        program.fragmentUniforms = [UInt8](repeating: 0, count: fragment.shader.uniformSize)
        program.places = []
        program.locations = [:]
        for (shader, isVertex) in [(vertex.shader, true), (fragment.shader, false)] {
            for uniform in shader.uniforms {
                if let known = program.locations[uniform.name] {
                    for element in 0..<min(uniform.count, program.places[Int(known)].count) {
                        let offset = uniform.offset + element * Self.stride(uniform.type)
                        if isVertex { program.places[Int(known) + element].vertex = offset } else { program.places[Int(known) + element].fragment = offset }
                    }
                    continue
                }
                let first = Int32(program.places.count)
                program.locations[uniform.name] = first
                // Each of an array's elements has a place, the first the whole's.
                for element in 0..<uniform.count {
                    let offset = uniform.offset + element * Self.stride(uniform.type)
                    if uniform.count > 1 { program.locations[uniform.name + "[\(element)]"] = first + Int32(element) }
                    program.places.append(.init(type: uniform.type, count: uniform.count - element, vertex: isVertex ? offset : -1,
                                                fragment: isVertex ? -1 : offset))
                }
            }
        }
        program.samplers = []
        func place(_ name: String) -> Int {
            if let known = program.samplers.firstIndex(of: name) { return known }
            program.samplers.append(name)
            program.locations[name] = Int32(Self.firstSampler + program.samplers.count - 1)
            return program.samplers.count - 1
        }
        program.vertexUnits = vertex.shader.samplers.map(place)
        program.fragmentUnits = fragment.shader.samplers.map(place)
        program.vertexHalves = vertex.shader.halves.map(place)
        program.fragmentHalves = fragment.shader.halves.map(place)
        program.units = Array(repeating: 0, count: program.samplers.count)
        program.blocks = vertex.shader.blocks + fragment.shader.blocks.filter { !vertex.shader.blocks.contains($0) }
        program.blockBindings = Array(repeating: 0, count: program.blocks.count)
    }

    private static func stride(_ type: String) -> Int {
        switch type {
        case "float", "int", "uint", "bool": 4
        case "vec2", "ivec2", "uvec2": 8
        case "mat2", "mat2x2": 16
        case "mat3", "mat3x3", "mat3x4": 48
        case "mat4", "mat4x4", "mat4x3": 64
        default: 16
        }
    }

    /// Sets a uniform, or as many of an array's elements as are given, from tightly packed values.
    func setUniform(_ location: Int32, count: Int, components: Int, _ values: UnsafeRawPointer?) {
        guard location >= 0, let program, let values else { return }
        if Int(location) >= Self.firstSampler {
            let sampler = Int(location) - Self.firstSampler
            if program.units.indices.contains(sampler) { program.units[sampler] = Int(values.load(as: Int32.self)) }
            return
        }
        guard program.places.indices.contains(Int(location)) else { return }
        let place = program.places[Int(location)], stride = Self.stride(place.type)
        for element in 0..<min(count, place.count) {
            let source = UnsafeRawBufferPointer(start: values + element * components * 4, count: min(components * 4, stride))
            if place.vertex >= 0 { program.vertexUniforms.replaceSubrange((place.vertex + element * stride)..<(place.vertex + element * stride + source.count), with: source) }
            if place.fragment >= 0 { program.fragmentUniforms.replaceSubrange((place.fragment + element * stride)..<(place.fragment + element * stride + source.count), with: source) }
        }
    }
}
#endif
