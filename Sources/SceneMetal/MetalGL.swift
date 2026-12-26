#if canImport(Metal)
import Darwin
import Metal
import SceneCore
import SceneGL

/// What of OpenGL 3.3 `OpenGLRenderer` calls, drawn with Metal.
///
/// It keeps OpenGL's state and objects as Metal's: a framebuffer's draws are one render pass until another's bound or
/// what's drawn is read, and a draw's state is a pipeline made at its first use. Rows are stored from the bottom up, as
/// OpenGL's are, so what's drawn is turned over on its way to Metal, whose rows go down.
///
/// OpenGL's functions take no context, so they're called on the thread's current one: see `withCurrent(_:)`.
final class MetalGL {

    typealias Enum = UInt32
    typealias Name = UInt32

    let device: any MTLDevice
    let queue: any MTLCommandQueue

    init(device: any MTLDevice, queue: any MTLCommandQueue) {
        self.device = device
        self.queue = queue
        isUnified = device.hasUnifiedMemory
    }

    /// Whether the processor and the GPU share memory.
    let isUnified: Bool

    // MARK: The current context

    private static let key: pthread_key_t = {
        var key = pthread_key_t()
        pthread_key_create(&key, nil)
        return key
    }()

    static var current: MetalGL {
        guard let pointer = pthread_getspecific(key) else { preconditionFailure("No Metal context is current") }
        return Unmanaged<MetalGL>.fromOpaque(pointer).takeUnretainedValue()
    }

    /// Does something with this the thread's current context, and then gives it back the one it had.
    func withCurrent<Result, Failure: Error>(_ body: () throws(Failure) -> Result) throws(Failure) -> Result {
        let previous = pthread_getspecific(Self.key)
        pthread_setspecific(Self.key, Unmanaged.passUnretained(self).toOpaque())
        defer { pthread_setspecific(Self.key, previous) }
        return try withExtendedLifetime(self) { () throws(Failure) -> Result in try body() }
    }

    // MARK: Objects

    final class Buffer {
        var buffer: (any MTLBuffer)?
    }

    final class Texture {
        /// What it holds, once it's known how many levels it has.
        var texture: (any MTLTexture)?
        var format: Enum = 0
        var width = 0
        var height = 0
        /// Levels given but not yet put in a texture.
        var pending: [Int: (width: Int, height: Int, bytes: [UInt8])] = [:]
        var parameters: [Enum: Int32] = [:]
        var sampler: (any MTLSamplerState)?
        /// A renderbuffer's, for a multisampled one.
        var samples = 1
    }

    struct Framebuffer {
        var color: Texture?
        var depth: Texture?
        var stencil: Texture?
        /// What it's cleared to before it's next drawn into.
        var clearColor: MTLClearColor?
        var clearDepth = false
        var clearStencil = false

        var hasClear: Bool { clearColor != nil || clearDepth || clearStencil }
    }

    struct Attribute: Hashable {
        var isEnabled = false
        var buffer: Name = 0
        var count = 4
        var type: Enum = 0
        var isNormalized = false
        var stride = 0
        var offset = 0
    }

    struct VertexArray {
        var attributes = [Attribute](repeating: Attribute(), count: 16)
        var elements: Name = 0
    }

    final class Shader {
        let stage: MetalShaderSource.Stage
        var source = ""
        var compiled: Compiled?
        var log = ""
        init(stage: MetalShaderSource.Stage) { self.stage = stage }
    }

    /// A stage that's been translated and compiled.
    struct Compiled {
        let shader: MetalShaderSource
        let function: any MTLFunction
        /// Compiled functions it calls, and RealityKit's that those call.
        var linked: [any MTLFunction] = []
    }

    final class Program {
        /// A uniform's place in each stage's buffer; -1 where that stage hasn't it.
        struct Place {
            var type: String
            var count: Int
            var vertex = -1
            var fragment = -1
        }
        var shaders: [Shader] = []
        var vertex: Compiled?
        var fragment: Compiled?
        var log = ""
        var boundAttributes: [String: Int] = [:]
        /// The attribute each of the vertex stage's inputs reads.
        var attributes: [Int] = []
        var locations: [String: Int32] = [:]
        var places: [Place] = []
        /// Each sampler's texture unit, by its location less `firstSampler`.
        var units: [Int] = []
        var samplers: [String] = []
        var vertexUnits: [Int] = []
        var fragmentUnits: [Int] = []
        /// The same for the textures given again as halves.
        var vertexHalves: [Int] = []
        var fragmentHalves: [Int] = []
        var blocks: [String] = []
        var blockBindings: [Int] = []
        var vertexUniforms: [UInt8] = []
        var fragmentUniforms: [UInt8] = []
        let id: Int
        init(id: Int) { self.id = id }
    }
    static let firstSampler = 1 << 16

    /// OpenGL's objects by name.
    struct Table<Object> {
        var objects: [Name: Object] = [:]
        private var last: Name = 0
        mutating func add(_ object: Object) -> Name {
            last += 1
            objects[last] = object
            return last
        }
        subscript(name: Name) -> Object? {
            get { objects[name] }
            set { objects[name] = newValue }
        }
    }

    var buffers = Table<Buffer>()
    var textures = Table<Texture>()
    var renderbuffers = Table<Texture>()
    var framebuffers = Table<Framebuffer>()
    var vertexArrays = Table<VertexArray>()
    var shaders = Table<Shader>()
    var programs = Table<Program>()

    // MARK: State

    var clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
    var viewport = (x: 0, y: 0, width: 0, height: 0)
    var depthRange: (Float, Float) = (0, 1)
    var enabled: Set<Enum> = [GL.multisample]
    var depthMask = true
    var colorMask = MTLColorWriteMask.all
    var depthFunction: Enum = GL.less
    var stencilFunction: (function: Enum, reference: Int32, mask: UInt32) = (GL.always, 0, .max)
    var stencilOperation: (fail: Enum, depthFail: Enum, pass: Enum) = (GL.keep, GL.keep, GL.keep)
    var cullFace: Enum = GL.back
    var frontFace: Enum = GL.ccw
    var blendFunction: (Enum, Enum, Enum, Enum) = (GL.one, GL.zero, GL.one, GL.zero)
    var polygonMode: Enum = GL.fill
    var polygonOffset: (factor: Float, units: Float) = (0, 0)

    var drawFramebuffer: Name = 0
    var readFramebuffer: Name = 0
    var renderbuffer: Name = 0
    var vertexArray: Name = 0
    var arrayBuffer: Name = 0
    var uniformBuffer: Name = 0
    var uniformBindings: [Name] = Array(repeating: 0, count: 16)
    var activeTexture = 0
    var units: [Name] = Array(repeating: 0, count: 32)
    var program: Program?
    var constants = [SIMD4<Float>](repeating: SIMD4(0, 0, 0, 1), count: 16)

    // MARK: Commands

    var commands: (any MTLCommandBuffer)?
    var encoder: (any MTLRenderCommandEncoder)?
    /// What the open pass draws into, and what its encoder has been told.
    var pass: PassState?
    var pages = Pages()

    var pipelines: [PipelineKey: any MTLRenderPipelineState] = [:]
    var pipelineErrors: Set<PipelineKey> = []
    /// What Metal said of each pipeline it couldn't make, as when a compiled function calls what isn't there.
    var pipelineLog: [String] = []
    var depthStates: [DepthKey: any MTLDepthStencilState] = [:]
    var samplers: [SamplerKey: any MTLSamplerState] = [:]
    var programCount = 0
    /// What an attachment that isn't given reads as.
    lazy var emptyTexture: any MTLTexture = {
        let texture = makeTexture(format: .rgba8Unorm, width: 1, height: 1, levels: 1, isTarget: false)
        var black: [UInt8] = [0, 0, 0, 255]
        texture.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &black, bytesPerRow: 4)
        return texture
    }()
    lazy var emptyDepth: any MTLTexture = makeTexture(format: .depth32Float, width: 1, height: 1, levels: 1, isTarget: true)

    /// Compiled stages, which every context shares, by what they were written as.
    struct ShaderKey: Hashable {
        var source: String
        var isVertex: Bool
        var device: UInt64
    }
    private static let compiledLock = NSLockBox()
    nonisolated(unsafe) private static var compiled: [ShaderKey: Result<Compiled, GLSLError>] = [:]

    func compile(_ source: String, stage: MetalShaderSource.Stage) -> Result<Compiled, GLSLError> {
        let key = ShaderKey(source: source, isVertex: stage == .vertex, device: device.registryID)
        if let known = Self.compiledLock.withLock({ Self.compiled[key] }) { return known }
        let result: Result<Compiled, GLSLError>
        do {
            let shader = try GLSLTranslator.translate(source, stage: stage)
            let options = MTLCompileOptions()
            // `isnan` and `isinf` are asked about, so they must be there to find.
            if #available(iOS 18, tvOS 18, visionOS 2, *) { options.mathMode = .relaxed } else { options.fastMathEnabled = false }
            options.preserveInvariance = true
            do {
                let library = try device.makeLibrary(source: shader.source, options: options)
                guard let function = library.makeFunction(name: MetalShaderSource.entryPoint) else {
                    throw GLSLError(line: 0, message: "the shader has no main")
                }
                var linked: [any MTLFunction] = []
                if !shader.functions.isEmpty {
                    for id in shader.functions {
                        guard let called = MetalShaderFunctions.function(id) else {
                            throw GLSLError(line: 0, message: "'\(id)' : the compiled function is gone")
                        }
                        linked.append(called)
                    }
                    linked += try Self.realityKitFunctions(device)
                }
                result = .success(Compiled(shader: shader, function: function, linked: linked))
            } catch let error as GLSLError {
                result = .failure(error)
            } catch {
                result = .failure(Self.error(error.localizedDescription, in: shader.source))
            }
        } catch {
            result = .failure(error)
        }
        Self.compiledLock.withLock { Self.compiled[key] = result }
        return result
    }

    nonisolated(unsafe) private static var realityKit: [UInt64: [any MTLFunction]] = [:]

    /// RealityKit's functions for an app's shaders, compiled for a device.
    private static func realityKitFunctions(_ device: any MTLDevice) throws -> [any MTLFunction] {
        if let known = compiledLock.withLock({ realityKit[device.registryID] }) { return known }
        let library = try device.makeLibrary(source: RealityKitShaderFunctions.library, options: nil)
        let functions = library.functionNames.compactMap { library.makeFunction(name: $0) }
        compiledLock.withLock { realityKit[device.registryID] = functions }
        return functions
    }

    /// Metal's errors about a translated shader, at the lines of the GLSL it's from, as OpenGL gives them.
    ///
    /// Metal's messages count the lines of what it's given, whatever `#line` says.
    private static func error(_ log: String, in source: String) -> GLSLError {
        var lines = [0], next = 1
        for line in source.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("#line "), let number = Int(line.dropFirst(6)) {
                lines.append(number)
                next = number
            } else {
                lines.append(next)
                next += 1
            }
        }
        var found: [(line: Int, message: String)] = []
        for text in log.split(separator: "\n") where text.hasPrefix("program_source:") {
            let parts = text.split(separator: ":", maxSplits: 3).map(String.init)
            guard parts.count == 4, let line = Int(parts[1]), let range = parts[3].firstRange(of: "error: ") else { continue }
            found.append((lines.indices.contains(line) ? lines[line] : 0, String(parts[3][range.upperBound...])))
        }
        guard let first = found.first else { return GLSLError(line: 0, message: log) }
        return GLSLError(line: first.line, message: ([first.message] + found.dropFirst().map { "ERROR: 0:\($0.line): \($0.message)" }).joined(separator: "\n"))
    }
}

/// OpenGL's constants, from its registry, by what they're here for.
enum GL {
    static let depthBufferBit: UInt32 = 0x100, stencilBufferBit: UInt32 = 0x400, colorBufferBit: UInt32 = 0x4000
    static let points: UInt32 = 0, lines: UInt32 = 1, lineStrip: UInt32 = 3, triangles: UInt32 = 4, triangleStrip: UInt32 = 5
    static let never: UInt32 = 0x200, less: UInt32 = 0x201, equal: UInt32 = 0x202, lessOrEqual: UInt32 = 0x203
    static let greater: UInt32 = 0x204, notEqual: UInt32 = 0x205, greaterOrEqual: UInt32 = 0x206, always: UInt32 = 0x207
    static let zero: UInt32 = 0, one: UInt32 = 1, sourceColor: UInt32 = 0x300, oneMinusSourceColor: UInt32 = 0x301
    static let sourceAlpha: UInt32 = 0x302, oneMinusSourceAlpha: UInt32 = 0x303, destinationAlpha: UInt32 = 0x304
    static let oneMinusDestinationAlpha: UInt32 = 0x305, destinationColor: UInt32 = 0x306, oneMinusDestinationColor: UInt32 = 0x307
    static let front: UInt32 = 0x404, back: UInt32 = 0x405, frontAndBack: UInt32 = 0x408, clockwise: UInt32 = 0x900, ccw: UInt32 = 0x901
    static let cullFace: UInt32 = 0xB44, depthTest: UInt32 = 0xB71, stencilTest: UInt32 = 0xB90, blend: UInt32 = 0xBE2
    static let polygonOffsetFill: UInt32 = 0x8037, multisample: UInt32 = 0x809D
    static let maxTextureSize: UInt32 = 0xD33, samples: UInt32 = 0x80A9, maxSamples: UInt32 = 0x8D57
    static let texture2D: UInt32 = 0xDE1, texture0: UInt32 = 0x84C0
    static let unsignedByte: UInt32 = 0x1401, unsignedShort: UInt32 = 0x1403, unsignedInt: UInt32 = 0x1405, float: UInt32 = 0x1406
    static let stencil: UInt32 = 0x1802, red: UInt32 = 0x1903, rgb: UInt32 = 0x1907, rgba: UInt32 = 0x1908
    static let line: UInt32 = 0x1B01, fill: UInt32 = 0x1B02
    static let keep: UInt32 = 0x1E00, replace: UInt32 = 0x1E01, increment: UInt32 = 0x1E02, decrement: UInt32 = 0x1E03, invert: UInt32 = 0x150A
    static let vendor: UInt32 = 0x1F00, renderer: UInt32 = 0x1F01, version: UInt32 = 0x1F02
    static let nearest: Int32 = 0x2600, linear: Int32 = 0x2601, nearestMipmapNearest: Int32 = 0x2700, linearMipmapNearest: Int32 = 0x2701
    static let nearestMipmapLinear: Int32 = 0x2702, linearMipmapLinear: Int32 = 0x2703
    static let magFilter: UInt32 = 0x2800, minFilter: UInt32 = 0x2801, wrapS: UInt32 = 0x2802, wrapT: UInt32 = 0x2803
    static let repeating: Int32 = 0x2901, clampToEdge: Int32 = 0x812F, clampToBorder: Int32 = 0x812D, mirroredRepeat: Int32 = 0x8370
    static let maxLevel: UInt32 = 0x813D, compareMode: UInt32 = 0x884C, compareFunction: UInt32 = 0x884D, compareToTexture: Int32 = 0x884E
    static let rgb8: UInt32 = 0x8051, rgba8: UInt32 = 0x8058, r8: UInt32 = 0x8229, rgba32f: UInt32 = 0x8814, rgba16f: UInt32 = 0x881A
    static let depthComponent16: UInt32 = 0x81A5, depthComponent24: UInt32 = 0x81A6, depth24Stencil8: UInt32 = 0x88F0
    static let arrayBuffer: UInt32 = 0x8892, elementArrayBuffer: UInt32 = 0x8893, uniformBuffer: UInt32 = 0x8A11
    static let vertexShader: UInt32 = 0x8B31, compileStatus: UInt32 = 0x8B81, linkStatus: UInt32 = 0x8B82, infoLogLength: UInt32 = 0x8B84
    static let readFramebuffer: UInt32 = 0x8CA8, drawFramebuffer: UInt32 = 0x8CA9, framebuffer: UInt32 = 0x8D40, renderbuffer: UInt32 = 0x8D41
    static let drawFramebufferBinding: UInt32 = 0x8CA6, attachmentObjectType: UInt32 = 0x8CD0, attachmentStencilSize: UInt32 = 0x8217
    static let framebufferComplete: UInt32 = 0x8CD5, framebufferMissingAttachment: UInt32 = 0x8CD7
    static let colorAttachment0: UInt32 = 0x8CE0, depthAttachment: UInt32 = 0x8D00, stencilAttachment: UInt32 = 0x8D20
    static let invalidIndex: UInt32 = .max
}
#endif
