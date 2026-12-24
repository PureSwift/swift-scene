#if canImport(Metal)
import Metal

/// OpenGL's functions, by name, as C has them: each asks the thread's current context.
extension MetalGL {

    typealias Names = UnsafeMutablePointer<UInt32>
    typealias ConstNames = UnsafePointer<UInt32>
    typealias Floats = UnsafePointer<Float>
    typealias Characters = UnsafeMutablePointer<CChar>

    static func function(named name: String) -> UnsafeRawPointer? { functions[name] }

    nonisolated(unsafe) private static let functions: [String: UnsafeRawPointer] = {
        var all: [String: UnsafeRawPointer] = [:]
        addState(&all)
        addVertices(&all)
        addPrograms(&all)
        addTextures(&all)
        addFramebuffers(&all)
        return all
    }()

    nonisolated(unsafe) private static let vendor = strdup("Apple"), renderer = strdup("Metal"), version = strdup("3.3 Metal")

    /// Makes objects, whose names it writes.
    private static func generate(_ count: Int32, _ names: Names?, _ make: () -> Name) {
        for index in 0..<Int(count) { names?[index] = make() }
    }

    private static func each(_ count: Int32, _ names: ConstNames?, _ body: (Name) -> Void) {
        for index in 0..<Int(count) where names?[index] ?? 0 != 0 { body(names![index]) }
    }

    // MARK: State

    private static func addState(_ all: inout [String: UnsafeRawPointer]) {
        let viewport: @convention(c) (Int32, Int32, Int32, Int32) -> Void = { MetalGL.current.viewport = (Int($0), Int($1), Int($2), Int($3)) }
        all["glViewport"] = unsafeBitCast(viewport, to: UnsafeRawPointer.self)
        let clearColor: @convention(c) (Float, Float, Float, Float) -> Void = {
            MetalGL.current.clearColor = MTLClearColor(red: Double($0), green: Double($1), blue: Double($2), alpha: Double($3))
        }
        all["glClearColor"] = unsafeBitCast(clearColor, to: UnsafeRawPointer.self)
        let clear: @convention(c) (UInt32) -> Void = { MetalGL.current.clear($0) }
        all["glClear"] = unsafeBitCast(clear, to: UnsafeRawPointer.self)
        let enable: @convention(c) (Enum) -> Void = { MetalGL.current.enabled.insert($0) }
        all["glEnable"] = unsafeBitCast(enable, to: UnsafeRawPointer.self)
        let disable: @convention(c) (Enum) -> Void = { MetalGL.current.enabled.remove($0) }
        all["glDisable"] = unsafeBitCast(disable, to: UnsafeRawPointer.self)
        let depthMask: @convention(c) (UInt8) -> Void = { MetalGL.current.depthMask = $0 != 0 }
        all["glDepthMask"] = unsafeBitCast(depthMask, to: UnsafeRawPointer.self)
        let colorMask: @convention(c) (UInt8, UInt8, UInt8, UInt8) -> Void = { red, green, blue, alpha in
            var mask: MTLColorWriteMask = []
            if red != 0 { mask.insert(.red) }
            if green != 0 { mask.insert(.green) }
            if blue != 0 { mask.insert(.blue) }
            if alpha != 0 { mask.insert(.alpha) }
            MetalGL.current.colorMask = mask
        }
        all["glColorMask"] = unsafeBitCast(colorMask, to: UnsafeRawPointer.self)
        let depthFunc: @convention(c) (Enum) -> Void = { MetalGL.current.depthFunction = $0 }
        all["glDepthFunc"] = unsafeBitCast(depthFunc, to: UnsafeRawPointer.self)
        let stencilFunc: @convention(c) (Enum, Int32, UInt32) -> Void = { MetalGL.current.stencilFunction = ($0, $1, $2) }
        all["glStencilFunc"] = unsafeBitCast(stencilFunc, to: UnsafeRawPointer.self)
        let stencilOp: @convention(c) (Enum, Enum, Enum) -> Void = { MetalGL.current.stencilOperation = ($0, $1, $2) }
        all["glStencilOp"] = unsafeBitCast(stencilOp, to: UnsafeRawPointer.self)
        let depthRange: @convention(c) (Double, Double) -> Void = { MetalGL.current.depthRange = (Float($0), Float($1)) }
        all["glDepthRange"] = unsafeBitCast(depthRange, to: UnsafeRawPointer.self)
        let cullFace: @convention(c) (Enum) -> Void = { MetalGL.current.cullFace = $0 }
        all["glCullFace"] = unsafeBitCast(cullFace, to: UnsafeRawPointer.self)
        let frontFace: @convention(c) (Enum) -> Void = { MetalGL.current.frontFace = $0 }
        all["glFrontFace"] = unsafeBitCast(frontFace, to: UnsafeRawPointer.self)
        let blendFunc: @convention(c) (Enum, Enum) -> Void = { MetalGL.current.blendFunction = ($0, $1, $0, $1) }
        all["glBlendFunc"] = unsafeBitCast(blendFunc, to: UnsafeRawPointer.self)
        let blendFuncSeparate: @convention(c) (Enum, Enum, Enum, Enum) -> Void = { MetalGL.current.blendFunction = ($0, $1, $2, $3) }
        all["glBlendFuncSeparate"] = unsafeBitCast(blendFuncSeparate, to: UnsafeRawPointer.self)
        let polygonMode: @convention(c) (Enum, Enum) -> Void = { MetalGL.current.polygonMode = $1 }
        all["glPolygonMode"] = unsafeBitCast(polygonMode, to: UnsafeRawPointer.self)
        let polygonOffset: @convention(c) (Float, Float) -> Void = { MetalGL.current.polygonOffset = ($0, $1) }
        all["glPolygonOffset"] = unsafeBitCast(polygonOffset, to: UnsafeRawPointer.self)
        let getError: @convention(c) () -> Enum = { 0 }
        all["glGetError"] = unsafeBitCast(getError, to: UnsafeRawPointer.self)
        let getString: @convention(c) (Enum) -> UnsafePointer<UInt8>? = { name in
            let text = switch name {
            case GL.vendor: MetalGL.vendor
            case GL.renderer: MetalGL.renderer
            case GL.version: MetalGL.version
            default: nil as UnsafeMutablePointer<CChar>?
            }
            return text.map { UnsafeRawPointer($0).assumingMemoryBound(to: UInt8.self) }
        }
        all["glGetString"] = unsafeBitCast(getString, to: UnsafeRawPointer.self)
        let getIntegerv: @convention(c) (Enum, UnsafeMutablePointer<Int32>?) -> Void = { name, result in
            let context = MetalGL.current
            result?.pointee = switch name {
            case GL.drawFramebufferBinding: Int32(bitPattern: context.drawFramebuffer)
            case GL.samples: Int32(context.framebuffers[context.drawFramebuffer]?.color.map { $0.samples > 1 ? $0.samples : 0 } ?? 0)
            case GL.maxSamples: Int32([8, 4, 2].first { context.device.supportsTextureSampleCount($0) } ?? 1)
            case GL.maxTextureSize: 16384
            default: 0
            }
        }
        all["glGetIntegerv"] = unsafeBitCast(getIntegerv, to: UnsafeRawPointer.self)
    }

    // MARK: Vertices

    private static func change(_ index: Name, _ body: (inout Attribute) -> Void) {
        let context = MetalGL.current
        guard index < 16, var array = context.vertexArrays[context.vertexArray] else { return }
        body(&array.attributes[Int(index)])
        context.vertexArrays[context.vertexArray] = array
    }

    private static func addVertices(_ all: inout [String: UnsafeRawPointer]) {
        let genVertexArrays: @convention(c) (Int32, Names?) -> Void = { MetalGL.generate($0, $1) { MetalGL.current.vertexArrays.add(VertexArray()) } }
        all["glGenVertexArrays"] = unsafeBitCast(genVertexArrays, to: UnsafeRawPointer.self)
        let bindVertexArray: @convention(c) (Name) -> Void = { MetalGL.current.vertexArray = $0 }
        all["glBindVertexArray"] = unsafeBitCast(bindVertexArray, to: UnsafeRawPointer.self)
        let deleteVertexArrays: @convention(c) (Int32, ConstNames?) -> Void = { MetalGL.each($0, $1) { MetalGL.current.vertexArrays[$0] = nil } }
        all["glDeleteVertexArrays"] = unsafeBitCast(deleteVertexArrays, to: UnsafeRawPointer.self)
        let genBuffers: @convention(c) (Int32, Names?) -> Void = { MetalGL.generate($0, $1) { MetalGL.current.buffers.add(Buffer()) } }
        all["glGenBuffers"] = unsafeBitCast(genBuffers, to: UnsafeRawPointer.self)
        let bindBuffer: @convention(c) (Enum, Name) -> Void = { target, name in
            let context = MetalGL.current
            switch target {
            case GL.elementArrayBuffer: context.vertexArrays[context.vertexArray]?.elements = name
            case GL.uniformBuffer: context.uniformBuffer = name
            default: context.arrayBuffer = name
            }
        }
        all["glBindBuffer"] = unsafeBitCast(bindBuffer, to: UnsafeRawPointer.self)
        let bufferData: @convention(c) (Enum, Int, UnsafeRawPointer?, Enum) -> Void = { target, size, data, _ in
            let context = MetalGL.current
            let name = switch target {
            case GL.elementArrayBuffer: context.vertexArrays[context.vertexArray]?.elements ?? 0
            case GL.uniformBuffer: context.uniformBuffer
            default: context.arrayBuffer
            }
            // A new one each time: what's been drawn may still be reading the last.
            context.buffers[name]?.buffer = size <= 0 ? nil : data.map { context.device.makeBuffer(bytes: $0, length: size, options: .storageModeShared) }
                ?? context.device.makeBuffer(length: size, options: .storageModeShared)
        }
        all["glBufferData"] = unsafeBitCast(bufferData, to: UnsafeRawPointer.self)
        let deleteBuffers: @convention(c) (Int32, ConstNames?) -> Void = { MetalGL.each($0, $1) { MetalGL.current.buffers[$0] = nil } }
        all["glDeleteBuffers"] = unsafeBitCast(deleteBuffers, to: UnsafeRawPointer.self)
        let bindBufferBase: @convention(c) (Enum, Name, Name) -> Void = { _, index, name in
            if index < 16 { MetalGL.current.uniformBindings[Int(index)] = name }
            MetalGL.current.uniformBuffer = name
        }
        all["glBindBufferBase"] = unsafeBitCast(bindBufferBase, to: UnsafeRawPointer.self)
        let enableVertexAttribArray: @convention(c) (Name) -> Void = { MetalGL.change($0) { $0.isEnabled = true } }
        all["glEnableVertexAttribArray"] = unsafeBitCast(enableVertexAttribArray, to: UnsafeRawPointer.self)
        let disableVertexAttribArray: @convention(c) (Name) -> Void = { MetalGL.change($0) { $0.isEnabled = false } }
        all["glDisableVertexAttribArray"] = unsafeBitCast(disableVertexAttribArray, to: UnsafeRawPointer.self)
        let vertexAttribPointer: @convention(c) (Name, Int32, Enum, UInt8, Int32, UnsafeRawPointer?) -> Void = { index, count, type, isNormalized, stride, offset in
            let buffer = MetalGL.current.arrayBuffer
            MetalGL.change(index) {
                $0 = Attribute(isEnabled: $0.isEnabled, buffer: buffer, count: Int(count), type: type, isNormalized: isNormalized != 0,
                               stride: Int(stride), offset: Int(bitPattern: offset))
            }
        }
        all["glVertexAttribPointer"] = unsafeBitCast(vertexAttribPointer, to: UnsafeRawPointer.self)
        let vertexAttrib4f: @convention(c) (Name, Float, Float, Float, Float) -> Void = {
            if $0 < 16 { MetalGL.current.constants[Int($0)] = SIMD4($1, $2, $3, $4) }
        }
        all["glVertexAttrib4f"] = unsafeBitCast(vertexAttrib4f, to: UnsafeRawPointer.self)
        let drawArrays: @convention(c) (Enum, Int32, Int32) -> Void = { MetalGL.current.draw($0, count: Int($2), first: Int($1)) }
        all["glDrawArrays"] = unsafeBitCast(drawArrays, to: UnsafeRawPointer.self)
        let drawElements: @convention(c) (Enum, Int32, Enum, UnsafeRawPointer?) -> Void = {
            MetalGL.current.draw($0, count: Int($1), indexType: $2, indexOffset: Int(bitPattern: $3))
        }
        all["glDrawElements"] = unsafeBitCast(drawElements, to: UnsafeRawPointer.self)
    }

    // MARK: Programs

    private static func write(_ log: String, _ size: Int32, _ length: UnsafeMutablePointer<Int32>?, _ text: Characters?) {
        let bytes = Array(log.utf8.prefix(max(Int(size) - 1, 0)))
        guard let text, size > 0 else { return }
        for (index, byte) in bytes.enumerated() { text[index] = CChar(bitPattern: byte) }
        text[bytes.count] = 0
        length?.pointee = Int32(bytes.count)
    }

    private static func addPrograms(_ all: inout [String: UnsafeRawPointer]) {
        let createShader: @convention(c) (Enum) -> Name = { MetalGL.current.shaders.add(Shader(stage: $0 == GL.vertexShader ? .vertex : .fragment)) }
        all["glCreateShader"] = unsafeBitCast(createShader, to: UnsafeRawPointer.self)
        let shaderSource: @convention(c) (Name, Int32, UnsafePointer<UnsafePointer<CChar>?>?, UnsafePointer<Int32>?) -> Void = { name, count, strings, lengths in
            var source = ""
            for index in 0..<Int(count) {
                guard let string = strings?[index] else { continue }
                if let length = lengths?[index], length >= 0 {
                    source += String(decoding: UnsafeRawBufferPointer(start: string, count: Int(length)), as: UTF8.self)
                } else {
                    source += String(cString: string)
                }
            }
            MetalGL.current.shaders[name]?.source = source
        }
        all["glShaderSource"] = unsafeBitCast(shaderSource, to: UnsafeRawPointer.self)
        let compileShader: @convention(c) (Name) -> Void = { name in
            guard let shader = MetalGL.current.shaders[name] else { return }
            switch MetalGL.current.compile(shader.source, stage: shader.stage) {
            case .success(let compiled):
                shader.compiled = compiled
                shader.log = ""
            case .failure(let error):
                shader.compiled = nil
                shader.log = error.description
            }
        }
        all["glCompileShader"] = unsafeBitCast(compileShader, to: UnsafeRawPointer.self)
        let getShaderiv: @convention(c) (Name, Enum, UnsafeMutablePointer<Int32>?) -> Void = { name, what, result in
            guard let shader = MetalGL.current.shaders[name] else { return }
            result?.pointee = what == GL.compileStatus ? (shader.compiled == nil ? 0 : 1) : shader.log.isEmpty ? 0 : Int32(shader.log.utf8.count + 1)
        }
        all["glGetShaderiv"] = unsafeBitCast(getShaderiv, to: UnsafeRawPointer.self)
        let getShaderInfoLog: @convention(c) (Name, Int32, UnsafeMutablePointer<Int32>?, Characters?) -> Void = {
            MetalGL.write(MetalGL.current.shaders[$0]?.log ?? "", $1, $2, $3)
        }
        all["glGetShaderInfoLog"] = unsafeBitCast(getShaderInfoLog, to: UnsafeRawPointer.self)
        let deleteShader: @convention(c) (Name) -> Void = { MetalGL.current.shaders[$0] = nil }
        all["glDeleteShader"] = unsafeBitCast(deleteShader, to: UnsafeRawPointer.self)
        let createProgram: @convention(c) () -> Name = {
            MetalGL.current.programCount += 1
            return MetalGL.current.programs.add(Program(id: MetalGL.current.programCount))
        }
        all["glCreateProgram"] = unsafeBitCast(createProgram, to: UnsafeRawPointer.self)
        let attachShader: @convention(c) (Name, Name) -> Void = { program, shader in
            if let shader = MetalGL.current.shaders[shader] { MetalGL.current.programs[program]?.shaders.append(shader) }
        }
        all["glAttachShader"] = unsafeBitCast(attachShader, to: UnsafeRawPointer.self)
        let bindAttribLocation: @convention(c) (Name, Name, UnsafePointer<CChar>?) -> Void = { program, location, name in
            if let name, location < 16 { MetalGL.current.programs[program]?.boundAttributes[String(cString: name)] = Int(location) }
        }
        all["glBindAttribLocation"] = unsafeBitCast(bindAttribLocation, to: UnsafeRawPointer.self)
        let linkProgram: @convention(c) (Name) -> Void = { if let program = MetalGL.current.programs[$0] { MetalGL.current.link(program) } }
        all["glLinkProgram"] = unsafeBitCast(linkProgram, to: UnsafeRawPointer.self)
        let getProgramiv: @convention(c) (Name, Enum, UnsafeMutablePointer<Int32>?) -> Void = { name, what, result in
            guard let program = MetalGL.current.programs[name] else { return }
            result?.pointee = what == GL.linkStatus ? (program.log.isEmpty ? 1 : 0) : program.log.isEmpty ? 0 : Int32(program.log.utf8.count + 1)
        }
        all["glGetProgramiv"] = unsafeBitCast(getProgramiv, to: UnsafeRawPointer.self)
        let getProgramInfoLog: @convention(c) (Name, Int32, UnsafeMutablePointer<Int32>?, Characters?) -> Void = {
            MetalGL.write(MetalGL.current.programs[$0]?.log ?? "", $1, $2, $3)
        }
        all["glGetProgramInfoLog"] = unsafeBitCast(getProgramInfoLog, to: UnsafeRawPointer.self)
        let useProgram: @convention(c) (Name) -> Void = { MetalGL.current.program = MetalGL.current.programs[$0] }
        all["glUseProgram"] = unsafeBitCast(useProgram, to: UnsafeRawPointer.self)
        let deleteProgram: @convention(c) (Name) -> Void = { name in
            let context = MetalGL.current
            if let id = context.programs[name]?.id { context.pipelines = context.pipelines.filter { $0.key.program != id } }
            context.programs[name] = nil
        }
        all["glDeleteProgram"] = unsafeBitCast(deleteProgram, to: UnsafeRawPointer.self)
        let getUniformLocation: @convention(c) (Name, UnsafePointer<CChar>?) -> Int32 = { program, name in
            name.flatMap { MetalGL.current.programs[program]?.locations[String(cString: $0)] } ?? -1
        }
        all["glGetUniformLocation"] = unsafeBitCast(getUniformLocation, to: UnsafeRawPointer.self)
        let getUniformBlockIndex: @convention(c) (Name, UnsafePointer<CChar>?) -> Name = { program, name in
            name.flatMap { name in MetalGL.current.programs[program]?.blocks.firstIndex(of: String(cString: name)) }.map(UInt32.init) ?? GL.invalidIndex
        }
        all["glGetUniformBlockIndex"] = unsafeBitCast(getUniformBlockIndex, to: UnsafeRawPointer.self)
        let uniformBlockBinding: @convention(c) (Name, Name, Name) -> Void = { program, block, binding in
            guard let program = MetalGL.current.programs[program], program.blockBindings.indices.contains(Int(block)), binding < 16 else { return }
            program.blockBindings[Int(block)] = Int(binding)
        }
        all["glUniformBlockBinding"] = unsafeBitCast(uniformBlockBinding, to: UnsafeRawPointer.self)
        let uniform1i: @convention(c) (Int32, Int32) -> Void = { location, value in
            withUnsafeBytes(of: value) { MetalGL.current.setUniform(location, count: 1, components: 1, $0.baseAddress) }
        }
        all["glUniform1i"] = unsafeBitCast(uniform1i, to: UnsafeRawPointer.self)
        let uniform1f: @convention(c) (Int32, Float) -> Void = { location, value in
            withUnsafeBytes(of: value) { MetalGL.current.setUniform(location, count: 1, components: 1, $0.baseAddress) }
        }
        all["glUniform1f"] = unsafeBitCast(uniform1f, to: UnsafeRawPointer.self)
        let uniform1fv: @convention(c) (Int32, Int32, Floats?) -> Void = { MetalGL.current.setUniform($0, count: Int($1), components: 1, $2) }
        all["glUniform1fv"] = unsafeBitCast(uniform1fv, to: UnsafeRawPointer.self)
        let uniform2fv: @convention(c) (Int32, Int32, Floats?) -> Void = { MetalGL.current.setUniform($0, count: Int($1), components: 2, $2) }
        all["glUniform2fv"] = unsafeBitCast(uniform2fv, to: UnsafeRawPointer.self)
        let uniform3fv: @convention(c) (Int32, Int32, Floats?) -> Void = { MetalGL.current.setUniform($0, count: Int($1), components: 3, $2) }
        all["glUniform3fv"] = unsafeBitCast(uniform3fv, to: UnsafeRawPointer.self)
        let uniform4fv: @convention(c) (Int32, Int32, Floats?) -> Void = { MetalGL.current.setUniform($0, count: Int($1), components: 4, $2) }
        all["glUniform4fv"] = unsafeBitCast(uniform4fv, to: UnsafeRawPointer.self)
        let uniformMatrix4fv: @convention(c) (Int32, Int32, UInt8, Floats?) -> Void = { MetalGL.current.setUniform($0, count: Int($1), components: 16, $3) }
        all["glUniformMatrix4fv"] = unsafeBitCast(uniformMatrix4fv, to: UnsafeRawPointer.self)
    }

    // MARK: Textures

    private static func addTextures(_ all: inout [String: UnsafeRawPointer]) {
        let genTextures: @convention(c) (Int32, Names?) -> Void = { MetalGL.generate($0, $1) { MetalGL.current.textures.add(Texture()) } }
        all["glGenTextures"] = unsafeBitCast(genTextures, to: UnsafeRawPointer.self)
        let bindTexture: @convention(c) (Enum, Name) -> Void = { MetalGL.current.units[MetalGL.current.activeTexture] = $1 }
        all["glBindTexture"] = unsafeBitCast(bindTexture, to: UnsafeRawPointer.self)
        let deleteTextures: @convention(c) (Int32, ConstNames?) -> Void = { MetalGL.each($0, $1) { MetalGL.current.textures[$0] = nil } }
        all["glDeleteTextures"] = unsafeBitCast(deleteTextures, to: UnsafeRawPointer.self)
        let activeTexture: @convention(c) (Enum) -> Void = { MetalGL.current.activeTexture = min(Int($0 - GL.texture0), 31) }
        all["glActiveTexture"] = unsafeBitCast(activeTexture, to: UnsafeRawPointer.self)
        let texImage2D: @convention(c) (Enum, Int32, Int32, Int32, Int32, Int32, Enum, Enum, UnsafeRawPointer?) -> Void = {
            _, level, format, width, height, _, source, type, data in
            guard let texture = MetalGL.current.textures[MetalGL.current.units[MetalGL.current.activeTexture]] else { return }
            MetalGL.current.setImage(texture, level: Int(level), format: Enum(bitPattern: format), width: Int(width), height: Int(height),
                             type: type, source: source, data: data)
        }
        all["glTexImage2D"] = unsafeBitCast(texImage2D, to: UnsafeRawPointer.self)
        let texParameteri: @convention(c) (Enum, Enum, Int32) -> Void = { _, name, value in
            guard let texture = MetalGL.current.textures[MetalGL.current.units[MetalGL.current.activeTexture]] else { return }
            texture.parameters[name] = value
            texture.sampler = nil
        }
        all["glTexParameteri"] = unsafeBitCast(texParameteri, to: UnsafeRawPointer.self)
        let generateMipmap: @convention(c) (Enum) -> Void = { _ in
            if let texture = MetalGL.current.textures[MetalGL.current.units[MetalGL.current.activeTexture]] { MetalGL.current.generateMipmaps(of: texture) }
        }
        all["glGenerateMipmap"] = unsafeBitCast(generateMipmap, to: UnsafeRawPointer.self)
        // Rows are always read and written without space between them.
        let pixelStorei: @convention(c) (Enum, Int32) -> Void = { _, _ in }
        all["glPixelStorei"] = unsafeBitCast(pixelStorei, to: UnsafeRawPointer.self)
        let readPixels: @convention(c) (Int32, Int32, Int32, Int32, Enum, Enum, UnsafeMutableRawPointer?) -> Void = { x, y, width, height, _, type, pixels in
            let context = MetalGL.current
            guard let pixels, let framebuffer = context.settled(context.readFramebuffer) else { return }
            context.readPixels(of: framebuffer.color, x: Int(x), y: Int(y), width: Int(width), height: Int(height), isFloat: type == GL.float, into: pixels)
        }
        all["glReadPixels"] = unsafeBitCast(readPixels, to: UnsafeRawPointer.self)
    }

    // MARK: Framebuffers

    private static func attach(_ texture: Texture?, _ target: Enum, _ attachment: Enum) {
        let context = MetalGL.current
        let name = target == GL.readFramebuffer ? context.readFramebuffer : context.drawFramebuffer
        guard var framebuffer = context.framebuffers[name] else { return }
        if context.pass?.framebuffer == name { context.endPass() }
        switch attachment {
        case GL.colorAttachment0: framebuffer.color = texture
        case GL.depthAttachment: framebuffer.depth = texture
        case GL.stencilAttachment: framebuffer.stencil = texture
        default: return
        }
        context.framebuffers[name] = framebuffer
    }

    private static func addFramebuffers(_ all: inout [String: UnsafeRawPointer]) {
        let genFramebuffers: @convention(c) (Int32, Names?) -> Void = { MetalGL.generate($0, $1) { MetalGL.current.framebuffers.add(Framebuffer()) } }
        all["glGenFramebuffers"] = unsafeBitCast(genFramebuffers, to: UnsafeRawPointer.self)
        let bindFramebuffer: @convention(c) (Enum, Name) -> Void = { target, name in
            let context = MetalGL.current
            if target != GL.readFramebuffer { context.drawFramebuffer = name }
            if target != GL.drawFramebuffer { context.readFramebuffer = name }
        }
        all["glBindFramebuffer"] = unsafeBitCast(bindFramebuffer, to: UnsafeRawPointer.self)
        let deleteFramebuffers: @convention(c) (Int32, ConstNames?) -> Void = {
            MetalGL.each($0, $1) { name in
                let context = MetalGL.current
                if context.pass?.framebuffer == name { context.endPass() }
                context.framebuffers[name] = nil
                if context.drawFramebuffer == name { context.drawFramebuffer = 0 }
                if context.readFramebuffer == name { context.readFramebuffer = 0 }
            }
        }
        all["glDeleteFramebuffers"] = unsafeBitCast(deleteFramebuffers, to: UnsafeRawPointer.self)
        let checkFramebufferStatus: @convention(c) (Enum) -> Enum = { _ in
            guard let framebuffer = MetalGL.current.framebuffers[MetalGL.current.drawFramebuffer], framebuffer.color != nil || framebuffer.depth != nil else {
                return GL.framebufferMissingAttachment
            }
            return GL.framebufferComplete
        }
        all["glCheckFramebufferStatus"] = unsafeBitCast(checkFramebufferStatus, to: UnsafeRawPointer.self)
        let framebufferRenderbuffer: @convention(c) (Enum, Enum, Enum, Name) -> Void = { MetalGL.attach(MetalGL.current.renderbuffers[$3], $0, $1) }
        all["glFramebufferRenderbuffer"] = unsafeBitCast(framebufferRenderbuffer, to: UnsafeRawPointer.self)
        let framebufferTexture2D: @convention(c) (Enum, Enum, Enum, Name, Int32) -> Void = { target, attachment, _, name, _ in
            MetalGL.attach(MetalGL.current.textures[name], target, attachment)
        }
        all["glFramebufferTexture2D"] = unsafeBitCast(framebufferTexture2D, to: UnsafeRawPointer.self)
        let getAttachment: @convention(c) (Enum, Enum, Enum, UnsafeMutablePointer<Int32>?) -> Void = { _, attachment, what, result in
            let framebuffer = MetalGL.current.framebuffers[MetalGL.current.drawFramebuffer]
            let texture = switch attachment {
            case GL.stencil, GL.stencilAttachment: framebuffer?.stencil
            case GL.depthAttachment: framebuffer?.depth
            default: framebuffer?.color
            }
            result?.pointee = what == GL.attachmentObjectType ? (texture == nil ? 0 : Int32(GL.renderbuffer))
                : texture?.format == GL.depth24Stencil8 ? 8 : 0
        }
        all["glGetFramebufferAttachmentParameteriv"] = unsafeBitCast(getAttachment, to: UnsafeRawPointer.self)
        let blitFramebuffer: @convention(c) (Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, UInt32, Enum) -> Void = {
            _, _, width, height, _, _, _, _, bits, _ in
            let context = MetalGL.current
            guard let from = context.settled(context.readFramebuffer), let to = context.settled(context.drawFramebuffer) else { return }
            if bits & GL.colorBufferBit != 0 { context.copy(from.color, to: to.color, width: Int(width), height: Int(height)) }
            if bits & GL.depthBufferBit != 0 { context.copy(from.depth, to: to.depth, width: Int(width), height: Int(height)) }
        }
        all["glBlitFramebuffer"] = unsafeBitCast(blitFramebuffer, to: UnsafeRawPointer.self)
        let genRenderbuffers: @convention(c) (Int32, Names?) -> Void = { MetalGL.generate($0, $1) { MetalGL.current.renderbuffers.add(Texture()) } }
        all["glGenRenderbuffers"] = unsafeBitCast(genRenderbuffers, to: UnsafeRawPointer.self)
        let bindRenderbuffer: @convention(c) (Enum, Name) -> Void = { MetalGL.current.renderbuffer = $1 }
        all["glBindRenderbuffer"] = unsafeBitCast(bindRenderbuffer, to: UnsafeRawPointer.self)
        let deleteRenderbuffers: @convention(c) (Int32, ConstNames?) -> Void = { MetalGL.each($0, $1) { MetalGL.current.renderbuffers[$0] = nil } }
        all["glDeleteRenderbuffers"] = unsafeBitCast(deleteRenderbuffers, to: UnsafeRawPointer.self)
        let storage: @convention(c) (Enum, Int32, Enum, Int32, Int32) -> Void = { _, samples, format, width, height in
            let context = MetalGL.current
            guard let buffer = context.renderbuffers[context.renderbuffer] else { return }
            buffer.texture = nil
            buffer.format = format
            buffer.width = Int(width)
            buffer.height = Int(height)
            // The next number of samples there is.
            buffer.samples = samples <= 1 ? 1 : [2, 4, 8].first { $0 >= Int(samples) && context.device.supportsTextureSampleCount($0) }
                ?? ([8, 4, 2].first { context.device.supportsTextureSampleCount($0) } ?? 1)
        }
        all["glRenderbufferStorageMultisample"] = unsafeBitCast(storage, to: UnsafeRawPointer.self)
        let plainStorage: @convention(c) (Enum, Enum, Int32, Int32) -> Void = { _, format, width, height in
            guard let buffer = MetalGL.current.renderbuffers[MetalGL.current.renderbuffer] else { return }
            buffer.texture = nil
            buffer.format = format
            buffer.width = Int(width)
            buffer.height = Int(height)
            buffer.samples = 1
        }
        all["glRenderbufferStorage"] = unsafeBitCast(plainStorage, to: UnsafeRawPointer.self)
        // There's one colour attachment, and what has none draws none.
        let drawBuffers: @convention(c) (Int32, ConstNames?) -> Void = { _, _ in }
        all["glDrawBuffers"] = unsafeBitCast(drawBuffers, to: UnsafeRawPointer.self)
        let readBuffer: @convention(c) (Enum) -> Void = { _ in }
        all["glReadBuffer"] = unsafeBitCast(readBuffer, to: UnsafeRawPointer.self)
    }
}
#endif
