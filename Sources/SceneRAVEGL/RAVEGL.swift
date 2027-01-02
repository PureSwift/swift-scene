// The OpenGL this engine uses, loaded by name through a context's procedure lookup: OpenGL ES 2.0's, all of it in
// OpenGL 3.3 too but for the vertex array object that one needs.

/// Looks up an OpenGL function by name; nil when there is none by that name.
public typealias RAVEGLLoader = (String) -> UnsafeRawPointer?

/// Which GLSL a context's shaders are written in.
public enum RAVEGLDialect: Hashable, Sendable {
    /// OpenGL ES 2.0 or later.
    case openGLES2
    /// OpenGL 3.3 Core.
    case openGL33
}

/// Why an engine couldn't be made.
public enum RAVEGLError: Error, Hashable, Sendable {
    /// There is no library, display or context to draw with.
    case noContext(String)
    case missingFunction(String)
    /// A shader or a program wasn't accepted, with the driver's log.
    case shader(String)
    /// A framebuffer couldn't be drawn into, with OpenGL's answer.
    case framebuffer(UInt32)
}

struct RAVEGLFunctions {
    typealias Enum = UInt32
    typealias Name = UInt32
    typealias Generate = @convention(c) (Int32, UnsafeMutablePointer<Name>?) -> Void
    typealias Delete = @convention(c) (Int32, UnsafePointer<Name>?) -> Void
    typealias Bind = @convention(c) (Enum, Name) -> Void
    typealias OneEnum = @convention(c) (Enum) -> Void
    typealias OneName = @convention(c) (Name) -> Void
    typealias Query = @convention(c) (Name, Enum, UnsafeMutablePointer<Int32>?) -> Void
    typealias Log = @convention(c) (Name, Int32, UnsafeMutablePointer<Int32>?, UnsafeMutablePointer<CChar>?) -> Void
    typealias Locate = @convention(c) (Name, UnsafePointer<CChar>?) -> Int32

    let viewport: @convention(c) (Int32, Int32, Int32, Int32) -> Void
    let clearColor: @convention(c) (Float, Float, Float, Float) -> Void
    let clear: OneEnum, enable: OneEnum, disable: OneEnum, depthFunc: OneEnum, activeTexture: OneEnum
    let depthMask: @convention(c) (UInt8) -> Void
    let colorMask: @convention(c) (UInt8, UInt8, UInt8, UInt8) -> Void
    let blendFuncSeparate: @convention(c) (Enum, Enum, Enum, Enum) -> Void
    let pixelStore: @convention(c) (Enum, Int32) -> Void
    let readPixels: @convention(c) (Int32, Int32, Int32, Int32, Enum, Enum, UnsafeMutableRawPointer?) -> Void
    let genBuffers: Generate, genTextures: Generate, genFramebuffers: Generate, genRenderbuffers: Generate
    let deleteBuffers: Delete, deleteTextures: Delete, deleteFramebuffers: Delete, deleteRenderbuffers: Delete
    let bindBuffer: Bind, bindTexture: Bind, bindFramebuffer: Bind, bindRenderbuffer: Bind
    let bufferData: @convention(c) (Enum, Int, UnsafeRawPointer?, Enum) -> Void
    let enableAttribute: OneName, disableAttribute: OneName
    let attributePointer: @convention(c) (Name, Int32, Enum, UInt8, Int32, UnsafeRawPointer?) -> Void
    let createShader: @convention(c) (Enum) -> Name
    let shaderSource: @convention(c) (Name, Int32, UnsafePointer<UnsafePointer<CChar>?>?, UnsafePointer<Int32>?) -> Void
    let compileShader: OneName, deleteShader: OneName, linkProgram: OneName, useProgram: OneName, deleteProgram: OneName
    let shaderQuery: Query, programQuery: Query, shaderLog: Log, programLog: Log
    let createProgram: @convention(c) () -> Name
    let attachShader: @convention(c) (Name, Name) -> Void
    let bindAttribute: @convention(c) (Name, Name, UnsafePointer<CChar>?) -> Void
    let uniformLocation: Locate
    let uniform1i: @convention(c) (Int32, Int32) -> Void
    let uniform1f: @convention(c) (Int32, Float) -> Void
    let uniform2f: @convention(c) (Int32, Float, Float) -> Void
    let getString: @convention(c) (Enum) -> UnsafePointer<UInt8>?
    let drawArrays: @convention(c) (Enum, Int32, Int32) -> Void
    let texImage: @convention(c) (Enum, Int32, Int32, Int32, Int32, Int32, Enum, Enum, UnsafeRawPointer?) -> Void
    let texParameter: @convention(c) (Enum, Enum, Int32) -> Void
    let framebufferTexture: @convention(c) (Enum, Enum, Enum, Name, Int32) -> Void
    let framebufferRenderbuffer: @convention(c) (Enum, Enum, Enum, Name) -> Void
    let framebufferStatus: @convention(c) (Enum) -> Enum
    let renderbufferStorage: @convention(c) (Enum, Enum, Int32, Int32) -> Void
    /// OpenGL 3.3's alone.
    let genVertexArrays: Generate?, deleteVertexArrays: Delete?, bindVertexArray: OneName?

    init(_ loader: RAVEGLLoader, _ dialect: RAVEGLDialect) throws(RAVEGLError) {
        func load<T>(_ name: String) throws(RAVEGLError) -> T {
            guard let pointer = loader(name) else { throw .missingFunction(name) }
            return unsafeBitCast(pointer, to: T.self)
        }
        viewport = try load("glViewport")
        clearColor = try load("glClearColor")
        clear = try load("glClear")
        enable = try load("glEnable")
        disable = try load("glDisable")
        depthFunc = try load("glDepthFunc")
        activeTexture = try load("glActiveTexture")
        depthMask = try load("glDepthMask")
        colorMask = try load("glColorMask")
        blendFuncSeparate = try load("glBlendFuncSeparate")
        pixelStore = try load("glPixelStorei")
        readPixels = try load("glReadPixels")
        genBuffers = try load("glGenBuffers")
        genTextures = try load("glGenTextures")
        genFramebuffers = try load("glGenFramebuffers")
        genRenderbuffers = try load("glGenRenderbuffers")
        deleteBuffers = try load("glDeleteBuffers")
        deleteTextures = try load("glDeleteTextures")
        deleteFramebuffers = try load("glDeleteFramebuffers")
        deleteRenderbuffers = try load("glDeleteRenderbuffers")
        bindBuffer = try load("glBindBuffer")
        bindTexture = try load("glBindTexture")
        bindFramebuffer = try load("glBindFramebuffer")
        bindRenderbuffer = try load("glBindRenderbuffer")
        bufferData = try load("glBufferData")
        enableAttribute = try load("glEnableVertexAttribArray")
        disableAttribute = try load("glDisableVertexAttribArray")
        attributePointer = try load("glVertexAttribPointer")
        createShader = try load("glCreateShader")
        shaderSource = try load("glShaderSource")
        compileShader = try load("glCompileShader")
        deleteShader = try load("glDeleteShader")
        linkProgram = try load("glLinkProgram")
        useProgram = try load("glUseProgram")
        deleteProgram = try load("glDeleteProgram")
        shaderQuery = try load("glGetShaderiv")
        programQuery = try load("glGetProgramiv")
        shaderLog = try load("glGetShaderInfoLog")
        programLog = try load("glGetProgramInfoLog")
        createProgram = try load("glCreateProgram")
        attachShader = try load("glAttachShader")
        bindAttribute = try load("glBindAttribLocation")
        uniformLocation = try load("glGetUniformLocation")
        uniform1i = try load("glUniform1i")
        uniform1f = try load("glUniform1f")
        uniform2f = try load("glUniform2f")
        getString = try load("glGetString")
        drawArrays = try load("glDrawArrays")
        texImage = try load("glTexImage2D")
        texParameter = try load("glTexParameteri")
        framebufferTexture = try load("glFramebufferTexture2D")
        framebufferRenderbuffer = try load("glFramebufferRenderbuffer")
        framebufferStatus = try load("glCheckFramebufferStatus")
        renderbufferStorage = try load("glRenderbufferStorage")
        if dialect == .openGL33 {
            genVertexArrays = try load("glGenVertexArrays") as Generate
            deleteVertexArrays = try load("glDeleteVertexArrays") as Delete
            bindVertexArray = try load("glBindVertexArray") as OneName
        } else {
            (genVertexArrays, deleteVertexArrays, bindVertexArray) = (nil, nil, nil)
        }
    }
}

/// The constants used, from the OpenGL registry.
enum GL {
    static let renderer: UInt32 = 0x1F01
    static let triangles: UInt32 = 4
    static let colorBit: UInt32 = 0x4000, depthBit: UInt32 = 0x100
    static let depthTest: UInt32 = 0x0B71, blend: UInt32 = 0x0BE2, cullFace: UInt32 = 0x0B44
    static let scissorTest: UInt32 = 0x0C11, stencilTest: UInt32 = 0x0B90, dither: UInt32 = 0x0BD0
    static let never: UInt32 = 0x0200, always: UInt32 = 0x0207
    static let one: UInt32 = 1, sourceAlpha: UInt32 = 0x0302, oneMinusSourceAlpha: UInt32 = 0x0303
    static let unsignedByte: UInt32 = 0x1401, float: UInt32 = 0x1406, rgba: UInt32 = 0x1908
    static let texture2D: UInt32 = 0x0DE1, texture0: UInt32 = 0x84C0
    static let magFilter: UInt32 = 0x2800, minFilter: UInt32 = 0x2801, wrapS: UInt32 = 0x2802, wrapT: UInt32 = 0x2803
    static let nearest: Int32 = 0x2600, clampToEdge: Int32 = 0x812F
    static let unpackAlignment: UInt32 = 0x0CF5, packAlignment: UInt32 = 0x0D05
    static let arrayBuffer: UInt32 = 0x8892, streamDraw: UInt32 = 0x88E0
    static let fragmentShader: UInt32 = 0x8B30, vertexShader: UInt32 = 0x8B31
    static let compileStatus: UInt32 = 0x8B81, linkStatus: UInt32 = 0x8B82
    static let framebuffer: UInt32 = 0x8D40, renderbuffer: UInt32 = 0x8D41, framebufferComplete: UInt32 = 0x8CD5
    static let colorAttachment: UInt32 = 0x8CE0, depthAttachment: UInt32 = 0x8D00
    static let depth16: UInt32 = 0x81A5, depth24: UInt32 = 0x81A6
}
