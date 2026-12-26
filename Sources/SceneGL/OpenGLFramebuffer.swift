import SceneCore

/// A framebuffer to draw into without a window, such as a view's frame for a UI toolkit to composite.
///
/// Colour and depth are renderbuffers, multisampled when more than one sample is asked for; a multisampled frame is
/// resolved into a single-sampled colour renderbuffer before it is read back. OpenGL ES 2.0 has no multisampled
/// renderbuffers, so there it has one sample, and 16-bit depth. Make and use it while the context it was
/// made in is current, and call `releaseResources()` before letting it go: its GL objects aren't freed otherwise.
public final class OpenGLFramebuffer {

    /// Its size, in pixels.
    public let width: Int
    public let height: Int

    /// Samples per pixel: 1 when it isn't multisampled. At most what the context allows, so possibly fewer than
    /// asked for.
    public let sampleCount: Int

    private let gl: GLFunctions

    /// The framebuffer drawn into, and its renderbuffers.
    private var framebuffer: GLuint = 0
    private var color: GLuint = 0
    private var depth: GLuint = 0

    /// The single-sampled framebuffer a multisampled frame is resolved into; 0 when it isn't multisampled.
    private var resolveFramebuffer: GLuint = 0
    private var resolveColor: GLuint = 0

    init(gl: GLFunctions, width: Int, height: Int, sampleCount requested: Int) throws(GLError) {
        self.gl = gl
        self.width = max(width, 1)
        self.height = max(height, 1)
        var maxSamples: GLint = 1
        if gl.renderbufferStorageMultisample != nil { gl.getIntegerv(GLConstant.maxSamples, &maxSamples) }
        let samples = min(max(requested, 1), Int(max(maxSamples, 1)))
        self.sampleCount = samples
        // 0 samples makes ordinary single-sampled storage.
        let storageSamples = samples > 1 ? GLsizei(samples) : 0
        (framebuffer, color, depth) = try makeFramebuffer(samples: storageSamples, withDepth: true)
        if samples > 1 {
            (resolveFramebuffer, resolveColor, _) = try makeFramebuffer(samples: 0, withDepth: false)
        }
        gl.bindFramebuffer(GLConstant.framebuffer, 0)
    }

    private func makeFramebuffer(samples: GLsizei, withDepth: Bool) throws(GLError) -> (GLuint, GLuint, GLuint) {
        var framebuffer: GLuint = 0
        var color: GLuint = 0
        var depth: GLuint = 0
        func storage(_ samples: GLsizei, _ format: GLenum) {
            if let multisample = gl.renderbufferStorageMultisample {
                multisample(GLConstant.renderbuffer, samples, format, GLsizei(width), GLsizei(height))
            } else {
                // OpenGL ES 2.0's colour and depth formats: RGBA4 is its only four-channel one, but OES_rgb8_rgba8,
                // which every host has, takes RGBA8; depth is 16-bit.
                gl.renderbufferStorage(GLConstant.renderbuffer, format == GLConstant.depthComponent24 ? GLConstant.depthComponent16 : format,
                                       GLsizei(width), GLsizei(height))
            }
        }
        gl.genFramebuffers(1, &framebuffer)
        gl.bindFramebuffer(GLConstant.framebuffer, framebuffer)
        gl.genRenderbuffers(1, &color)
        gl.bindRenderbuffer(GLConstant.renderbuffer, color)
        storage(samples, GLConstant.rgba8)
        gl.framebufferRenderbuffer(GLConstant.framebuffer, GLConstant.colorAttachment0, GLConstant.renderbuffer, color)
        if withDepth {
            gl.genRenderbuffers(1, &depth)
            gl.bindRenderbuffer(GLConstant.renderbuffer, depth)
            // With a stencil, which portals are drawn by, where there's a format of both.
            let hasStencil = gl.renderbufferStorageMultisample != nil
            storage(samples, hasStencil ? GLConstant.depth24Stencil8 : GLConstant.depthComponent24)
            gl.framebufferRenderbuffer(GLConstant.framebuffer, GLConstant.depthAttachment, GLConstant.renderbuffer, depth)
            if hasStencil {
                gl.framebufferRenderbuffer(GLConstant.framebuffer, GLConstant.stencilAttachment, GLConstant.renderbuffer, depth)
            }
        }
        gl.bindRenderbuffer(GLConstant.renderbuffer, 0)
        let status = gl.checkFramebufferStatus(GLConstant.framebuffer)
        guard status == GLConstant.framebufferComplete else {
            gl.bindFramebuffer(GLConstant.framebuffer, 0)
            gl.deleteFramebuffers(1, &framebuffer)
            gl.deleteRenderbuffers(1, &color)
            if depth != 0 { gl.deleteRenderbuffers(1, &depth) }
            // A multisampled one made before the resolve one failed.
            releaseResources()
            throw .incompleteFramebuffer(status)
        }
        return (framebuffer, color, depth)
    }

    /// The framebuffer drawn into, by the name OpenGL has for it.
    public var name: UInt32 { framebuffer }

    /// The one with the finished frame, once it's resolved: the same one where it isn't multisampled.
    public var resolvedName: UInt32 { resolveFramebuffer != 0 ? resolveFramebuffer : framebuffer }

    /// Makes it the framebuffer drawn into, until another, or the window's, is bound.
    public func bind() {
        gl.bindFramebuffer(GLConstant.framebuffer, framebuffer)
    }

    /// Makes the window's framebuffer the one drawn into again.
    public func unbind() {
        gl.bindFramebuffer(GLConstant.framebuffer, 0)
    }

    /// Resolves a multisampled frame, and makes the finished frame the one read from.
    public func resolve() {
        if resolveFramebuffer != 0, let blitFramebuffer = gl.blitFramebuffer {
            gl.bindFramebuffer(GLConstant.readFramebuffer, framebuffer)
            gl.bindFramebuffer(GLConstant.drawFramebuffer, resolveFramebuffer)
            blitFramebuffer(
                0, 0, GLint(width), GLint(height),
                0, 0, GLint(width), GLint(height),
                GLConstant.colorBufferBit, GLConstant.nearest
            )
            gl.bindFramebuffer(GLConstant.framebuffer, resolveFramebuffer)
        } else {
            gl.bindFramebuffer(GLConstant.framebuffer, framebuffer)
        }
    }

    /// Frees the GL objects; call while the context is current. It can't be drawn into afterwards.
    public func releaseResources() {
        if framebuffer != 0 { gl.deleteFramebuffers(1, &framebuffer) }
        if color != 0 { gl.deleteRenderbuffers(1, &color) }
        if depth != 0 { gl.deleteRenderbuffers(1, &depth) }
        if resolveFramebuffer != 0 { gl.deleteFramebuffers(1, &resolveFramebuffer) }
        if resolveColor != 0 { gl.deleteRenderbuffers(1, &resolveColor) }
        framebuffer = 0
        color = 0
        depth = 0
        resolveFramebuffer = 0
        resolveColor = 0
    }
}

public extension OpenGLRenderer {

    /// A framebuffer of a size, to draw into without a window; the context must be current.
    public func makeFramebuffer(width: Int, height: Int, sampleCount: Int = 1) throws(GLError) -> OpenGLFramebuffer {
        try OpenGLFramebuffer(gl: gl, width: width, height: height, sampleCount: sampleCount)
    }

    /// Draws a frame's commands into a framebuffer and reads the finished frame back, rows from the top.
    func drawAndRead(_ frame: RecordedCommandBuffer, into framebuffer: OpenGLFramebuffer) -> ImageBuffer {
        framebuffer.bind()
        draw(frame)
        framebuffer.resolve()
        let image = readPixels(width: min(frame.target.width, framebuffer.width), height: min(frame.target.height, framebuffer.height))
        framebuffer.unbind()
        return image
    }
}
