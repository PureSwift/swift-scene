// An OpenGL ES 2.0 context with no window, from EGL, which is loaded when it's asked for.

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Android)
import Android
#elseif canImport(Darwin)
import Darwin
#endif

#if canImport(Glibc) || canImport(Musl) || canImport(Android) || canImport(Darwin)
extension RAVEGLDevice {
    /// A device with an OpenGL ES 2.0 context of its own. It needs no window, and leaves the thread with the context
    /// it had. `library` is EGL's, by the name the system's has where it's nil.
    public static func makeWithEGL(library: String? = nil) throws(RAVEGLError) -> RAVEGLDevice {
        let egl = try RAVEEGL(library: library)
        return try RAVEGLDevice(loader: egl.procedure, withCurrent: { egl.run($0) })
    }
}

/// The context and what it is made current with. It goes with the device that draws with it.
private final class RAVEEGL {
    private typealias Handle = UnsafeMutableRawPointer?
    private typealias MakeCurrent = @convention(c) (Handle, Handle, Handle, Handle) -> UInt32
    private typealias GetCurrent = @convention(c) () -> Handle
    private typealias GetCurrentSurface = @convention(c) (Int32) -> Handle
    private typealias GetProcedure = @convention(c) (UnsafePointer<CChar>) -> UnsafeMutableRawPointer?
    private typealias Destroy = @convention(c) (Handle, Handle) -> UInt32

    private let display: Handle, context: Handle
    private var surface: Handle
    private let makeCurrent: MakeCurrent
    private let currentContext: GetCurrent, currentDisplay: GetCurrent
    private let currentSurface: GetCurrentSurface
    private let getProcedure: GetProcedure
    private let destroyContext: Destroy, destroySurface: Destroy
    private let client: UnsafeMutableRawPointer?

    init(library: String?) throws(RAVEGLError) {
        #if canImport(Darwin)
        let names = [library ?? "libEGL.dylib"], clients = ["libGLESv2.dylib"]
        #else
        let names = library.map { [$0] } ?? ["libEGL.so.1", "libEGL.so"], clients = ["libGLESv2.so.2", "libGLESv2.so"]
        #endif
        guard let egl = names.lazy.compactMap({ dlopen($0, RTLD_NOW | RTLD_LOCAL) }).first else {
            throw .noContext("no EGL library")
        }
        // OpenGL ES's own functions: an EGL before 1.5 need not find them.
        client = clients.lazy.compactMap { dlopen($0, RTLD_NOW | RTLD_LOCAL) }.first
        func load<T>(_ name: String) throws(RAVEGLError) -> T {
            guard let pointer = dlsym(egl, name) else { throw .missingFunction(name) }
            return unsafeBitCast(pointer, to: T.self)
        }
        makeCurrent = try load("eglMakeCurrent")
        currentContext = try load("eglGetCurrentContext")
        currentDisplay = try load("eglGetCurrentDisplay")
        currentSurface = try load("eglGetCurrentSurface")
        getProcedure = try load("eglGetProcAddress")
        destroyContext = try load("eglDestroyContext")
        destroySurface = try load("eglDestroySurface")
        let getDisplay: @convention(c) (Handle) -> Handle = try load("eglGetDisplay")
        let initialize: @convention(c) (Handle, UnsafeMutablePointer<Int32>?, UnsafeMutablePointer<Int32>?) -> UInt32 = try load("eglInitialize")
        let bindAPI: @convention(c) (UInt32) -> UInt32 = try load("eglBindAPI")
        let choose: @convention(c) (Handle, UnsafePointer<Int32>?, UnsafeMutablePointer<Handle>?, Int32, UnsafeMutablePointer<Int32>?) -> UInt32
            = try load("eglChooseConfig")
        let createSurface: @convention(c) (Handle, Handle, UnsafePointer<Int32>?) -> Handle = try load("eglCreatePbufferSurface")
        let createContext: @convention(c) (Handle, Handle, Handle, UnsafePointer<Int32>?) -> Handle = try load("eglCreateContext")

        // The system's display, or Mesa's that has no window system, for a program with neither.
        var found: Handle = getDisplay(nil)
        if found == nil || initialize(found, nil, nil) == 0 {
            found = nil
            if let pointer = getProcedure("eglGetPlatformDisplayEXT") {
                let platformDisplay = unsafeBitCast(pointer, to: (@convention(c) (UInt32, Handle, UnsafePointer<Int32>?) -> Handle).self)
                // EGL_PLATFORM_SURFACELESS_MESA.
                found = platformDisplay(0x31DD, nil, nil)
                if found != nil, initialize(found, nil, nil) == 0 { found = nil }
            }
        }
        guard let display = found else { throw .noContext("no EGL display") }
        // EGL_OPENGL_ES_API. What the thread had is put back, for a library that makes OpenGL contexts there.
        let queryAPI: @convention(c) () -> UInt32 = try load("eglQueryAPI")
        let oldAPI = queryAPI()
        defer { _ = bindAPI(oldAPI) }
        guard bindAPI(0x30A0) != 0 else { throw .noContext("EGL has no OpenGL ES") }
        // EGL_SURFACE_TYPE a pbuffer's, EGL_RENDERABLE_TYPE OpenGL ES 2's: frames are drawn into framebuffer objects,
        // so the surface's own format doesn't matter.
        let wanted: [Int32] = [0x3033, 1, 0x3040, 4, 0x3038]
        var config: Handle = nil
        var count: Int32 = 0
        guard choose(display, wanted, &config, 1, &count) != 0, count > 0 else { throw .noContext("no EGL configuration") }
        // EGL_CONTEXT_CLIENT_VERSION 2; EGL_WIDTH and EGL_HEIGHT 1.
        guard let context = createContext(display, config, nil, [0x3098, 2, 0x3038]) else {
            throw .noContext("no OpenGL ES 2.0 context")
        }
        surface = createSurface(display, config, [0x3057, 1, 0x3056, 1, 0x3038])
        (self.display, self.context) = (display, context)
    }

    deinit {
        // The display stays as it is: others of the process may use it.
        if surface != nil { _ = destroySurface(display, surface) }
        _ = destroyContext(display, context)
    }

    func procedure(_ name: String) -> UnsafeRawPointer? {
        if let client, let pointer = dlsym(client, name) { return UnsafeRawPointer(pointer) }
        return getProcedure(name).map { UnsafeRawPointer($0) }
    }

    func run(_ body: () -> Void) -> Bool {
        // EGL_DRAW and EGL_READ.
        let (oldDisplay, oldContext) = (currentDisplay(), currentContext())
        let (oldDraw, oldRead) = (currentSurface(0x3059), currentSurface(0x305A))
        if oldContext == context {
            body()
            return true
        }
        guard makeCurrent(display, surface, surface, context) != 0 else { return false }
        body()
        if oldContext == nil || makeCurrent(oldDisplay, oldDraw, oldRead, oldContext) == 0 {
            _ = makeCurrent(display, nil, nil, nil)
        }
        return true
    }
}
#endif
