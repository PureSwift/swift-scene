// OpenGL 3.3 Core, OpenGL ES 3.0 or OpenGL ES 2.0, loaded by name at run time through a context's procedure lookup
// (`SDL_GL_GetProcAddress`), so nothing links against a platform's GL library or includes its headers.

/// Which OpenGL a context is, and so which GLSL the renderer's shaders are written in.
public enum GLDialect: Hashable, Sendable {
    /// OpenGL 3.3 Core, with GLSL 3.30: desktop Linux, Windows and macOS.
    case openGL33
    /// OpenGL ES 3.0, with GLSL ES 3.00: embedded Linux, Android.
    case openGLES30
    /// OpenGL ES 2.0, with GLSL ES 1.00, under WebGL 1's rules: what every AppRuntime host has. Without vertex array
    /// objects, multisampling or float textures, frames draw without post-processing, environment reflections and
    /// backgrounds, or shader modifiers; an environment still lights surfaces through its spherical harmonics.
    case openGLES20

    /// Whether it's OpenGL ES.
    public var isES: Bool { self != .openGL33 }
}

typealias GLenum = UInt32
typealias GLuint = UInt32
typealias GLint = Int32
typealias GLsizei = Int32
typealias GLfloat = Float
typealias GLboolean = UInt8
typealias GLbitfield = UInt32
typealias GLsizeiptr = Int

/// The constants used, from the OpenGL registry.
enum GLConstant {
    static let false_: GLboolean = 0
    static let true_: GLboolean = 1

    static let depthBufferBit: GLbitfield = 0x0000_0100
    static let colorBufferBit: GLbitfield = 0x0000_4000

    static let points: GLenum = 0x0000
    static let lines: GLenum = 0x0001
    static let lineStrip: GLenum = 0x0003
    static let triangles: GLenum = 0x0004
    static let triangleStrip: GLenum = 0x0005

    static let front: GLenum = 0x0404
    static let back: GLenum = 0x0405
    static let frontAndBack: GLenum = 0x0408
    static let ccw: GLenum = 0x0901

    static let cullFace: GLenum = 0x0B44
    static let depthTest: GLenum = 0x0B71
    static let blend: GLenum = 0x0BE2
    static let less: GLenum = 0x0201
    static let lessOrEqual: GLenum = 0x0203

    static let zero: GLenum = 0
    static let one: GLenum = 1
    static let srcAlpha: GLenum = 0x0302
    static let oneMinusSrcAlpha: GLenum = 0x0303
    static let dstColor: GLenum = 0x0306

    static let unsignedByte: GLenum = 0x1401
    static let unsignedShort: GLenum = 0x1403
    static let unsignedInt: GLenum = 0x1405
    static let float: GLenum = 0x1406

    static let line: GLenum = 0x1B01
    static let fill: GLenum = 0x1B02

    static let red: GLenum = 0x1903
    static let luminance: GLenum = 0x1909
    static let rgb: GLenum = 0x1907
    static let rgba: GLenum = 0x1908
    static let rgba8: GLenum = 0x8058
    static let rgb8: GLenum = 0x8051
    static let r8: GLenum = 0x8229
    static let rgba32f: GLenum = 0x8814
    static let rgba16f: GLenum = 0x881A

    static let texture2D: GLenum = 0x0DE1
    static let texture0: GLenum = 0x84C0
    static let textureMagFilter: GLenum = 0x2800
    static let textureMinFilter: GLenum = 0x2801
    static let textureWrapS: GLenum = 0x2802
    static let textureWrapT: GLenum = 0x2803
    static let textureBaseLevel: GLenum = 0x813C
    static let textureMaxLevel: GLenum = 0x813D
    static let nearest: GLenum = 0x2600
    static let linear: GLenum = 0x2601
    static let nearestMipmapNearest: GLenum = 0x2700
    static let linearMipmapNearest: GLenum = 0x2701
    static let nearestMipmapLinear: GLenum = 0x2702
    static let linearMipmapLinear: GLenum = 0x2703
    static let repeat_: GLenum = 0x2901
    static let clampToEdge: GLenum = 0x812F
    static let clampToBorder: GLenum = 0x812D
    static let mirroredRepeat: GLenum = 0x8370

    static let unpackAlignment: GLenum = 0x0CF5
    static let packAlignment: GLenum = 0x0D05

    static let arrayBuffer: GLenum = 0x8892
    static let elementArrayBuffer: GLenum = 0x8893
    static let staticDraw: GLenum = 0x88E4
    static let streamDraw: GLenum = 0x88E0
    static let uniformBuffer: GLenum = 0x8A11
    static let invalidIndex: GLuint = 0xFFFF_FFFF
    static let maxTextureSize: GLenum = 0x0D33

    static let fragmentShader: GLenum = 0x8B30
    static let vertexShader: GLenum = 0x8B31
    static let compileStatus: GLenum = 0x8B81
    static let linkStatus: GLenum = 0x8B82
    static let infoLogLength: GLenum = 0x8B84

    static let framebuffer: GLenum = 0x8D40
    static let readFramebuffer: GLenum = 0x8CA8
    static let drawFramebuffer: GLenum = 0x8CA9
    static let renderbuffer: GLenum = 0x8D41
    static let colorAttachment0: GLenum = 0x8CE0
    static let depthAttachment: GLenum = 0x8D00
    static let depthComponent24: GLenum = 0x81A6
    static let depth24Stencil8: GLenum = 0x88F0
    static let depthStencil: GLenum = 0x84F9
    static let unsignedInt24_8: GLenum = 0x84FA
    static let stencilAttachment: GLenum = 0x8D20
    static let stencil: GLenum = 0x1802
    static let attachmentObjectType: GLenum = 0x8CD0
    static let attachmentStencilSize: GLenum = 0x8217
    static let stencilBufferBit: GLbitfield = 0x400
    static let stencilTest: GLenum = 0x0B90
    static let keep: GLenum = 0x1E00
    static let increment: GLenum = 0x1E02
    static let decrement: GLenum = 0x1E03
    static let equal: GLenum = 0x0202
    static let always: GLenum = 0x0207
    static let depthComponent16: GLenum = 0x81A5
    static let depthComponent: GLenum = 0x1902
    static let drawFramebufferBinding: GLenum = 0x8CA6
    static let framebufferComplete: GLenum = 0x8CD5
    static let maxSamples: GLenum = 0x8D57
    static let samples: GLenum = 0x80A9

    static let vendor: GLenum = 0x1F00
    static let renderer: GLenum = 0x1F01
    static let version: GLenum = 0x1F02
    static let extensions: GLenum = 0x1F03

    static let none: GLenum = 0
    static let polygonOffsetFill: GLenum = 0x8037
    /// OpenGL's alone: OpenGL ES always uses a multisampled framebuffer's samples.
    static let multisample: GLenum = 0x809D
    static let textureCompareMode: GLenum = 0x884C
    static let textureCompareFunc: GLenum = 0x884D
    static let compareRefToTexture: GLenum = 0x884E
}

/// Looks up a GL function by name; nil when the context has none by that name.
public typealias GLProcedureLoader = (String) -> UnsafeRawPointer?

/// The GL functions used, as C function pointers.
struct GLFunctions {

    let viewport: @convention(c) (GLint, GLint, GLsizei, GLsizei) -> Void
    let clearColor: @convention(c) (GLfloat, GLfloat, GLfloat, GLfloat) -> Void
    let clear: @convention(c) (GLbitfield) -> Void
    let enable: @convention(c) (GLenum) -> Void
    let disable: @convention(c) (GLenum) -> Void
    let depthMask: @convention(c) (GLboolean) -> Void
    let colorMask: @convention(c) (GLboolean, GLboolean, GLboolean, GLboolean) -> Void
    let depthFunc: @convention(c) (GLenum) -> Void
    let stencilFunc: @convention(c) (GLenum, GLint, GLuint) -> Void
    let stencilOp: @convention(c) (GLenum, GLenum, GLenum) -> Void
    /// `glDepthRangef` under OpenGL ES, `glDepthRange` elsewhere.
    let depthRange: (GLfloat, GLfloat) -> Void
    let cullFace: @convention(c) (GLenum) -> Void
    let frontFace: @convention(c) (GLenum) -> Void
    let blendFunc: @convention(c) (GLenum, GLenum) -> Void
    let blendFuncSeparate: @convention(c) (GLenum, GLenum, GLenum, GLenum) -> Void
    /// Desktop GL only.
    let polygonMode: (@convention(c) (GLenum, GLenum) -> Void)?
    let polygonOffset: @convention(c) (GLfloat, GLfloat) -> Void
    /// Not in OpenGL ES 2.0.
    let drawBuffers: (@convention(c) (GLsizei, UnsafePointer<GLenum>?) -> Void)?
    let readBuffer: (@convention(c) (GLenum) -> Void)?
    let getError: @convention(c) () -> GLenum
    let getString: @convention(c) (GLenum) -> UnsafePointer<UInt8>?
    let pixelStorei: @convention(c) (GLenum, GLint) -> Void
    let readPixels: @convention(c) (GLint, GLint, GLsizei, GLsizei, GLenum, GLenum, UnsafeMutableRawPointer?) -> Void

    /// Not in OpenGL ES 2.0.
    let genVertexArrays: (@convention(c) (GLsizei, UnsafeMutablePointer<GLuint>?) -> Void)?
    let bindVertexArray: (@convention(c) (GLuint) -> Void)?
    let deleteVertexArrays: (@convention(c) (GLsizei, UnsafePointer<GLuint>?) -> Void)?
    let genBuffers: @convention(c) (GLsizei, UnsafeMutablePointer<GLuint>?) -> Void
    let bindBuffer: @convention(c) (GLenum, GLuint) -> Void
    let bufferData: @convention(c) (GLenum, GLsizeiptr, UnsafeRawPointer?, GLenum) -> Void
    let deleteBuffers: @convention(c) (GLsizei, UnsafePointer<GLuint>?) -> Void
    let enableVertexAttribArray: @convention(c) (GLuint) -> Void
    let disableVertexAttribArray: @convention(c) (GLuint) -> Void
    let vertexAttribPointer: @convention(c) (GLuint, GLint, GLenum, GLboolean, GLsizei, UnsafeRawPointer?) -> Void
    let vertexAttrib4f: @convention(c) (GLuint, GLfloat, GLfloat, GLfloat, GLfloat) -> Void

    let createShader: @convention(c) (GLenum) -> GLuint
    let shaderSource: @convention(c) (GLuint, GLsizei, UnsafePointer<UnsafePointer<CChar>?>?, UnsafePointer<GLint>?) -> Void
    let compileShader: @convention(c) (GLuint) -> Void
    let getShaderiv: @convention(c) (GLuint, GLenum, UnsafeMutablePointer<GLint>?) -> Void
    let getShaderInfoLog: @convention(c) (GLuint, GLsizei, UnsafeMutablePointer<GLsizei>?, UnsafeMutablePointer<CChar>?) -> Void
    let deleteShader: @convention(c) (GLuint) -> Void
    let createProgram: @convention(c) () -> GLuint
    let attachShader: @convention(c) (GLuint, GLuint) -> Void
    let bindAttribLocation: @convention(c) (GLuint, GLuint, UnsafePointer<CChar>?) -> Void
    let linkProgram: @convention(c) (GLuint) -> Void
    let getProgramiv: @convention(c) (GLuint, GLenum, UnsafeMutablePointer<GLint>?) -> Void
    let getProgramInfoLog: @convention(c) (GLuint, GLsizei, UnsafeMutablePointer<GLsizei>?, UnsafeMutablePointer<CChar>?) -> Void
    let useProgram: @convention(c) (GLuint) -> Void
    let deleteProgram: @convention(c) (GLuint) -> Void
    let getUniformLocation: @convention(c) (GLuint, UnsafePointer<CChar>?) -> GLint
    /// Not in OpenGL ES 2.0.
    let getUniformBlockIndex: (@convention(c) (GLuint, UnsafePointer<CChar>?) -> GLuint)?
    let uniformBlockBinding: (@convention(c) (GLuint, GLuint, GLuint) -> Void)?
    let bindBufferBase: (@convention(c) (GLenum, GLuint, GLuint) -> Void)?
    let uniform1i: @convention(c) (GLint, GLint) -> Void
    let uniform1f: @convention(c) (GLint, GLfloat) -> Void
    let uniform1fv: @convention(c) (GLint, GLsizei, UnsafePointer<GLfloat>?) -> Void
    let uniform2fv: @convention(c) (GLint, GLsizei, UnsafePointer<GLfloat>?) -> Void
    let uniform3fv: @convention(c) (GLint, GLsizei, UnsafePointer<GLfloat>?) -> Void
    let uniform4fv: @convention(c) (GLint, GLsizei, UnsafePointer<GLfloat>?) -> Void
    let uniformMatrix4fv: @convention(c) (GLint, GLsizei, GLboolean, UnsafePointer<GLfloat>?) -> Void

    let drawArrays: @convention(c) (GLenum, GLint, GLsizei) -> Void
    let drawElements: @convention(c) (GLenum, GLsizei, GLenum, UnsafeRawPointer?) -> Void

    let genTextures: @convention(c) (GLsizei, UnsafeMutablePointer<GLuint>?) -> Void
    let bindTexture: @convention(c) (GLenum, GLuint) -> Void
    let deleteTextures: @convention(c) (GLsizei, UnsafePointer<GLuint>?) -> Void
    let activeTexture: @convention(c) (GLenum) -> Void
    let texImage2D: @convention(c) (GLenum, GLint, GLint, GLsizei, GLsizei, GLint, GLenum, GLenum, UnsafeRawPointer?) -> Void
    let texParameteri: @convention(c) (GLenum, GLenum, GLint) -> Void
    let generateMipmap: @convention(c) (GLenum) -> Void

    let getIntegerv: @convention(c) (GLenum, UnsafeMutablePointer<GLint>?) -> Void
    let genFramebuffers: @convention(c) (GLsizei, UnsafeMutablePointer<GLuint>?) -> Void
    let bindFramebuffer: @convention(c) (GLenum, GLuint) -> Void
    let deleteFramebuffers: @convention(c) (GLsizei, UnsafePointer<GLuint>?) -> Void
    let checkFramebufferStatus: @convention(c) (GLenum) -> GLenum
    let framebufferRenderbuffer: @convention(c) (GLenum, GLenum, GLenum, GLuint) -> Void
    let getFramebufferAttachmentParameteriv: @convention(c) (GLenum, GLenum, GLenum, UnsafeMutablePointer<GLint>?) -> Void
    let framebufferTexture2D: @convention(c) (GLenum, GLenum, GLenum, GLuint, GLint) -> Void
    /// Not in OpenGL ES 2.0.
    let blitFramebuffer: (@convention(c) (GLint, GLint, GLint, GLint, GLint, GLint, GLint, GLint, GLbitfield, GLenum) -> Void)?
    let genRenderbuffers: @convention(c) (GLsizei, UnsafeMutablePointer<GLuint>?) -> Void
    let bindRenderbuffer: @convention(c) (GLenum, GLuint) -> Void
    let deleteRenderbuffers: @convention(c) (GLsizei, UnsafePointer<GLuint>?) -> Void
    let renderbufferStorage: @convention(c) (GLenum, GLenum, GLsizei, GLsizei) -> Void
    /// Not in OpenGL ES 2.0.
    let renderbufferStorageMultisample: (@convention(c) (GLenum, GLsizei, GLenum, GLsizei, GLsizei) -> Void)?

    init(loader: GLProcedureLoader, dialect: GLDialect) throws(GLError) {
        func load<T>(_ name: String) throws(GLError) -> T {
            guard let pointer = loader(name) else { throw .missingFunction(name) }
            return unsafeBitCast(pointer, to: T.self)
        }
        // A function OpenGL ES 2.0 lacks: required elsewhere, and not looked up there, since a context's lookup may
        // answer for a name it doesn't implement.
        func loadAfterES2<T>(_ name: String) throws(GLError) -> T? {
            dialect == .openGLES20 ? nil : try load(name) as T
        }
        viewport = try load("glViewport")
        clearColor = try load("glClearColor")
        clear = try load("glClear")
        enable = try load("glEnable")
        disable = try load("glDisable")
        depthMask = try load("glDepthMask")
        colorMask = try load("glColorMask")
        depthFunc = try load("glDepthFunc")
        stencilFunc = try load("glStencilFunc")
        stencilOp = try load("glStencilOp")
        if dialect.isES {
            let range: @convention(c) (GLfloat, GLfloat) -> Void = try load("glDepthRangef")
            depthRange = { range($0, $1) }
        } else {
            let range: @convention(c) (Double, Double) -> Void = try load("glDepthRange")
            depthRange = { range(Double($0), Double($1)) }
        }
        cullFace = try load("glCullFace")
        frontFace = try load("glFrontFace")
        blendFunc = try load("glBlendFunc")
        blendFuncSeparate = try load("glBlendFuncSeparate")
        // OpenGL ES has none, though a lookup may still answer with another library's.
        polygonMode = dialect.isES ? nil : loader("glPolygonMode").map { unsafeBitCast($0, to: (@convention(c) (GLenum, GLenum) -> Void).self) }
        polygonOffset = try load("glPolygonOffset")
        drawBuffers = try loadAfterES2("glDrawBuffers")
        readBuffer = try loadAfterES2("glReadBuffer")
        getError = try load("glGetError")
        getString = try load("glGetString")
        pixelStorei = try load("glPixelStorei")
        readPixels = try load("glReadPixels")
        genVertexArrays = try loadAfterES2("glGenVertexArrays")
        bindVertexArray = try loadAfterES2("glBindVertexArray")
        deleteVertexArrays = try loadAfterES2("glDeleteVertexArrays")
        genBuffers = try load("glGenBuffers")
        bindBuffer = try load("glBindBuffer")
        bufferData = try load("glBufferData")
        deleteBuffers = try load("glDeleteBuffers")
        enableVertexAttribArray = try load("glEnableVertexAttribArray")
        disableVertexAttribArray = try load("glDisableVertexAttribArray")
        vertexAttribPointer = try load("glVertexAttribPointer")
        vertexAttrib4f = try load("glVertexAttrib4f")
        createShader = try load("glCreateShader")
        shaderSource = try load("glShaderSource")
        compileShader = try load("glCompileShader")
        getShaderiv = try load("glGetShaderiv")
        getShaderInfoLog = try load("glGetShaderInfoLog")
        deleteShader = try load("glDeleteShader")
        createProgram = try load("glCreateProgram")
        attachShader = try load("glAttachShader")
        bindAttribLocation = try load("glBindAttribLocation")
        linkProgram = try load("glLinkProgram")
        getProgramiv = try load("glGetProgramiv")
        getProgramInfoLog = try load("glGetProgramInfoLog")
        useProgram = try load("glUseProgram")
        deleteProgram = try load("glDeleteProgram")
        getUniformLocation = try load("glGetUniformLocation")
        getUniformBlockIndex = try loadAfterES2("glGetUniformBlockIndex")
        uniformBlockBinding = try loadAfterES2("glUniformBlockBinding")
        bindBufferBase = try loadAfterES2("glBindBufferBase")
        uniform1i = try load("glUniform1i")
        uniform1f = try load("glUniform1f")
        uniform1fv = try load("glUniform1fv")
        uniform2fv = try load("glUniform2fv")
        uniform3fv = try load("glUniform3fv")
        uniform4fv = try load("glUniform4fv")
        uniformMatrix4fv = try load("glUniformMatrix4fv")
        drawArrays = try load("glDrawArrays")
        drawElements = try load("glDrawElements")
        genTextures = try load("glGenTextures")
        bindTexture = try load("glBindTexture")
        deleteTextures = try load("glDeleteTextures")
        activeTexture = try load("glActiveTexture")
        texImage2D = try load("glTexImage2D")
        texParameteri = try load("glTexParameteri")
        generateMipmap = try load("glGenerateMipmap")
        getIntegerv = try load("glGetIntegerv")
        genFramebuffers = try load("glGenFramebuffers")
        bindFramebuffer = try load("glBindFramebuffer")
        deleteFramebuffers = try load("glDeleteFramebuffers")
        checkFramebufferStatus = try load("glCheckFramebufferStatus")
        framebufferRenderbuffer = try load("glFramebufferRenderbuffer")
        getFramebufferAttachmentParameteriv = try load("glGetFramebufferAttachmentParameteriv")
        framebufferTexture2D = try load("glFramebufferTexture2D")
        blitFramebuffer = try loadAfterES2("glBlitFramebuffer")
        genRenderbuffers = try load("glGenRenderbuffers")
        bindRenderbuffer = try load("glBindRenderbuffer")
        deleteRenderbuffers = try load("glDeleteRenderbuffers")
        renderbufferStorage = try load("glRenderbufferStorage")
        renderbufferStorageMultisample = try loadAfterES2("glRenderbufferStorageMultisample")
    }

    func string(_ name: GLenum) -> String? {
        getString(name).map { String(cString: $0) }
    }
}

/// Why OpenGL couldn't be set up or draw.
public enum GLError: Error, Hashable, Sendable {
    /// The context has no function by the name.
    case missingFunction(String)
    /// A shader didn't compile, with the compiler's log.
    case shaderCompilation(String)
    /// The program didn't link, with the linker's log.
    case programLink(String)
    /// A framebuffer couldn't be drawn into, with `glCheckFramebufferStatus`'s answer.
    case incompleteFramebuffer(UInt32)
}
