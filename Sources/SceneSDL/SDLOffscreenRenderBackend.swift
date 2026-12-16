import CSDL3
import SceneCore
import SceneGL
import SDL3Swift

/// An OpenGL context with no window of its own to show, as a `RenderBackend`: each frame is drawn into a framebuffer
/// the size of its target, multisampled as the target asks, for a host to read back or composite. A UI toolkit's
/// view draws its 3D content this way.
///
/// The context still needs a window, so a hidden one is opened. SDL's video functions are the main thread's, so a
/// backend is made, used and released there.
///
/// The context isn't left current: making a backend, and `snapshot`, give the thread back the context it had, if any.
/// That keeps a program's own as it was, and lets the main actor move to another thread between frames, as it does on
/// Linux, where a context that's current on one thread can't be made current on another. `endFrame` alone leaves it
/// current, to read or composite `framebuffer` with.
public final class SDLOffscreenRenderBackend: SnapshotRenderBackend {

    /// The hidden window's backend, whose context and renderer are drawn with.
    public let host: SDLRenderBackend

    public var renderer: OpenGLRenderer { host.renderer }

    /// The framebuffer the last frame was drawn into; remade when a target's size or samples change.
    public private(set) var framebuffer: OpenGLFramebuffer?

    private var requestedSampleCount = 0

    /// Opens a hidden window with an OpenGL context. SDL's video subsystem must be initialized.
    public init(profile: SDLRenderBackend.Profile = .core, shading: OpenGLRenderer.Shading = .full) throws(SDLRenderBackendError) {
        let previous = CurrentContext()
        defer { previous.restore() }
        self.host = try SDLRenderBackend(
            title: "offscreen",
            width: 1,
            height: 1,
            profile: profile,
            sampleCount: 0,
            isResizable: false,
            isHidden: true,
            shading: shading
        )
    }

    deinit {
        // The framebuffer's objects go while the context is current, before the host frees its own.
        // Not once SDL's video has stopped: GL and the framebuffer went with it.
        if let framebuffer, SDLRenderBackend.isVideoRunning {
            try? host.makeCurrent()
            framebuffer.releaseResources()
        }
    }

    /// The framebuffer for a target, made or remade as needed; the context must be current.
    private func framebuffer(for target: RenderTargetDescriptor) throws(RenderError) -> OpenGLFramebuffer {
        // Compared with the samples asked for: the context may have allowed fewer.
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

    /// Draws the frame into the framebuffer and resolves it; it isn't read back. The context is left current.
    public func endFrame(_ commands: consuming RecordedCommandBuffer) throws(RenderError) {
        try host.makeCurrent()
        let framebuffer = try framebuffer(for: commands.target)
        framebuffer.bind()
        renderer.draw(commands)
        framebuffer.resolve()
        framebuffer.unbind()
    }

    /// Draws the frame into the framebuffer and reads it back.
    public func snapshot(_ commands: RecordedCommandBuffer) throws(RenderError) -> ImageBuffer {
        guard commands.target.width > 0, commands.target.height > 0 else { throw .targetUnavailable }
        let previous = CurrentContext()
        defer { previous.restore() }
        try host.makeCurrent()
        let framebuffer = try framebuffer(for: commands.target)
        return renderer.drawAndRead(commands, into: framebuffer)
    }
}

/// The OpenGL context a thread has current, if any, to make current again after using another.
private struct CurrentContext {

    private let window = SDL_GL_GetCurrentWindow()

    private let context = SDL_GL_GetCurrentContext()

    func restore() {
        // With neither, the thread is left with none.
        _ = SDL_GL_MakeCurrent(window, context)
    }
}
