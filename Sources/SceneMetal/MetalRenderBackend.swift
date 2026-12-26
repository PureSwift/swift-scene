#if canImport(Metal)
import Metal
import SceneCore
import SceneGL

/// Draws frames with Metal, as a `RenderBackend`: each into a texture the size of its target, multisampled as the
/// target asks, for a host to read back. It needs no window, and may be used on any one thread at a time.
///
/// It's `OpenGLRenderer` drawing with Metal in place of OpenGL, its shaders, shader modifiers' among them, translated
/// from GLSL as they're first used; so what the two draw is the same, but for how each GPU rounds.
public final class MetalRenderBackend: SnapshotRenderBackend {

    /// What it draws with.
    public let device: any MTLDevice

    public let renderer: OpenGLRenderer

    private let context: MetalGL

    /// What Metal said of each pipeline it couldn't make, whose draws are left out: a `CustomMaterial`'s compiled
    /// function that calls what RealityKit's headers don't declare, or has more samplers of its own than the eight
    /// there's room for.
    public var pipelineErrors: [String] { context.pipelineLog }

    /// The framebuffer the last frame was drawn into; remade when a target's size or samples change.
    private var framebuffer: OpenGLFramebuffer?

    private var requestedSampleCount = 0

    /// A backend on a GPU, or the system's own; it throws where there's none.
    public init(device: (any MTLDevice)? = nil, shading: OpenGLRenderer.Shading = .full) throws(RenderError) {
        guard let device = device ?? MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw .backendFailure("There's no GPU to draw with Metal on")
        }
        self.device = device
        let context = MetalGL(device: device, queue: queue)
        self.context = context
        do {
            renderer = try context.withCurrent { () throws(GLError) -> OpenGLRenderer in
                try OpenGLRenderer(loader: MetalGL.function(named:), dialect: .openGL33, shading: shading)
            }
        } catch {
            throw .backendFailure("\(error)")
        }
    }

    deinit {
        context.withCurrent {
            framebuffer?.releaseResources()
            renderer.releaseResources()
            context.finish()
        }
    }

    /// Does something with the renderer that OpenGL would need a context for, such as compiling shader modifiers.
    public func withRenderer<Result, Failure: Error>(_ body: (OpenGLRenderer) throws(Failure) -> Result) throws(Failure) -> Result {
        try context.withCurrent { () throws(Failure) -> Result in try body(renderer) }
    }

    private func framebuffer(for target: RenderTargetDescriptor) throws(RenderError) -> OpenGLFramebuffer {
        if let framebuffer, framebuffer.width == target.width, framebuffer.height == target.height,
           requestedSampleCount == target.sampleCount {
            return framebuffer
        }
        framebuffer?.releaseResources()
        framebuffer = nil
        do {
            let made = try renderer.makeFramebuffer(width: target.width, height: target.height, sampleCount: target.sampleCount)
            framebuffer = made
            requestedSampleCount = target.sampleCount
            return made
        } catch {
            throw .backendFailure("\(error)")
        }
    }

    // MARK: RenderBackend

    public func beginFrame(target: RenderTargetDescriptor) throws(RenderError) -> RecordedCommandBuffer {
        guard target.width > 0, target.height > 0 else { throw .targetUnavailable }
        return RecordedCommandBuffer(target: target)
    }

    /// Draws the frame; it isn't read back, or waited for.
    public func endFrame(_ commands: consuming RecordedCommandBuffer) throws(RenderError) {
        let commands = commands
        try context.withCurrent { () throws(RenderError) in
            let framebuffer = try framebuffer(for: commands.target)
            framebuffer.bind()
            renderer.draw(commands)
            framebuffer.resolve()
            framebuffer.unbind()
            context.finish()
        }
    }

    /// Draws the frame and reads it back.
    public func snapshot(_ commands: RecordedCommandBuffer) throws(RenderError) -> ImageBuffer {
        guard commands.target.width > 0, commands.target.height > 0 else { throw .targetUnavailable }
        return try context.withCurrent { () throws(RenderError) -> ImageBuffer in
            let framebuffer = try framebuffer(for: commands.target)
            return renderer.drawAndRead(commands, into: framebuffer)
        }
    }
}
#endif
