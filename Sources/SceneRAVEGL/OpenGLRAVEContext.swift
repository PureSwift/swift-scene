// RAVE drawn with OpenGL ES 2.0 or OpenGL 3.3, into a framebuffer of its own that is read back.

import SceneRAVE

/// A RAVE draw context that OpenGL draws: what `RAVEContext` draws, to within a pixel at edges and a step or two of
/// color. Depths are from 0 to 1, as are inverse distances where they are compared instead; what is outside is as if
/// at the nearer end. Depths of two triangles that lie in one plane can differ by rounding, unless their vertices are
/// the same.
///
/// What a frame draws is kept until the frame ends, and triangles that share a state are drawn together.
public final class OpenGLRAVEContext: RAVEDrawing {
    public let width: Int, height: Int
    public var state = RAVEState()
    public let hasDepth: Bool
    public let isDoubleBuffered: Bool
    public var submitted: [RAVEVertex] = []

    public let device: RAVEGLDevice
    private var framebuffer: UInt32 = 0, color: UInt32 = 0, depth: UInt32 = 0

    /// What the frame is made of, and how much of it has been drawn: nil before the background has.
    private var background: (alpha: Float, red: Float, green: Float, blue: Float) = (0, 0, 0, 0)
    private var batches: [RAVEGLBatch] = []
    private var drawnCount: Int?
    private var shown: [UInt32]

    /// A context of a size up to `RAVEContext.maximumSize`; nil for one that is empty or larger.
    public init?(device: RAVEGLDevice, width: Int, height: Int, hasDepth: Bool = true,
                 isDoubleBuffered: Bool = true) throws(RAVEGLError) {
        let sizes = 1 ... RAVEContext.maximumSize
        guard sizes.contains(width), sizes.contains(height) else { return nil }
        (self.device, self.width, self.height) = (device, width, height)
        (self.hasDepth, self.isDoubleBuffered) = (hasDepth, isDoubleBuffered)
        shown = Array(repeating: 0, count: width * height)
        var status: UInt32 = 0
        let isCurrent = device.withCurrent { status = makeFramebuffer() }
        guard isCurrent else { throw .noContext("it can't be made current") }
        guard status == GL.framebufferComplete else { throw .framebuffer(status) }
    }

    deinit {
        _ = device.withCurrent {
            device.gl.deleteFramebuffers(1, &framebuffer)
            device.gl.deleteTextures(1, &color)
            if depth != 0 { device.gl.deleteRenderbuffers(1, &depth) }
        }
    }

    private func makeFramebuffer() -> UInt32 {
        let gl = device.gl
        let (width, height) = (Int32(width), Int32(height))
        // A texture, as OpenGL ES 2.0 has no renderbuffer of four bytes.
        gl.genTextures(1, &color)
        gl.bindTexture(GL.texture2D, color)
        gl.texParameter(GL.texture2D, GL.minFilter, GL.nearest)
        gl.texParameter(GL.texture2D, GL.magFilter, GL.nearest)
        gl.texParameter(GL.texture2D, GL.wrapS, GL.clampToEdge)
        gl.texParameter(GL.texture2D, GL.wrapT, GL.clampToEdge)
        gl.texImage(GL.texture2D, 0, Int32(GL.rgba), width, height, 0, GL.rgba, GL.unsignedByte, nil)
        gl.bindTexture(GL.texture2D, 0)
        gl.genFramebuffers(1, &framebuffer)
        gl.bindFramebuffer(GL.framebuffer, framebuffer)
        gl.framebufferTexture(GL.framebuffer, GL.colorAttachment, GL.texture2D, color, 0)
        defer { gl.bindFramebuffer(GL.framebuffer, 0) }
        guard hasDepth else { return gl.framebufferStatus(GL.framebuffer) }
        gl.genRenderbuffers(1, &depth)
        // 24 bits where there are, which OpenGL ES 2.0 need not have.
        var status: UInt32 = 0
        for format in [GL.depth24, GL.depth16] {
            gl.bindRenderbuffer(GL.renderbuffer, depth)
            gl.renderbufferStorage(GL.renderbuffer, format, width, height)
            gl.bindRenderbuffer(GL.renderbuffer, 0)
            gl.framebufferRenderbuffer(GL.framebuffer, GL.depthAttachment, GL.renderbuffer, depth)
            status = gl.framebufferStatus(GL.framebuffer)
            if status == GL.framebufferComplete { break }
        }
        return status
    }

    // MARK: Frames

    /// The image, 0xAARRGGBB from the top row down. With one buffer this draws what hasn't been, and reads it all.
    public var pixels: [UInt32] {
        if !isDoubleBuffered { render() }
        return shown
    }

    /// Starts a frame. A frame begun from another context's draws again what that one has in its own.
    public func start(from initial: OpenGLRAVEContext?) {
        drawnCount = nil
        if let initial, initial.width == width, initial.height == height {
            background = initial.background
            batches = initial.batches
            if !initial.hasDepth || !hasDepth {
                for index in batches.indices { batches[index].key.depth = nil }
            }
        } else {
            background = state.background
            batches = []
        }
    }

    public func end() {
        if isDoubleBuffered { render() }
    }

    /// Draws what hasn't been and reads the image back. Left as it was where the context can't be made current.
    private func render() {
        if drawnCount == batches.count { return }
        let gl = device.gl
        _ = device.withCurrent {
            gl.bindFramebuffer(GL.framebuffer, framebuffer)
            gl.viewport(0, 0, Int32(width), Int32(height))
            gl.colorMask(1, 1, 1, 1)
            gl.disable(GL.dither)
            if drawnCount == nil {
                gl.disable(GL.scissorTest)
                gl.depthMask(1)
                gl.clearColor(background.red, background.green, background.blue, background.alpha)
                gl.clear(hasDepth ? GL.colorBit | GL.depthBit : GL.colorBit)
            }
            device.draw(batches[(drawnCount ?? 0)...], width: width, height: height)
            drawnCount = batches.count
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            gl.pixelStore(GL.packAlignment, 4)
            bytes.withUnsafeMutableBytes { gl.readPixels(0, 0, Int32(width), Int32(height), GL.rgba, GL.unsignedByte, $0.baseAddress) }
            gl.bindFramebuffer(GL.framebuffer, 0)
            bytes.withUnsafeBytes { bytes in
                for index in shown.indices {
                    // Red, green, blue and alpha, a byte each.
                    shown[index] = UInt32(bigEndian: bytes.loadUnaligned(fromByteOffset: index * 4, as: UInt32.self)).rotatedRight
                }
            }
        }
    }

    // MARK: Drawing

    public func point(_ vertex: RAVEVertex) {
        guard Self.isDrawable(vertex) else { return }
        let size = lineWidth, half = (size / 2).rounded(.down)
        let left = vertex.x.rounded(.down) - half, top = vertex.y.rounded(.down) - half
        quad([(left, top, vertex), (left + size, top, vertex), (left + size, top + size, vertex), (left, top + size, vertex)])
    }

    /// Every pixel from one end's to the other's, as a shape that has the centers of those and no others.
    public func line(_ a: RAVEVertex, _ b: RAVEVertex) {
        guard Self.isDrawable(a), Self.isDrawable(b) else { return }
        let size = lineWidth, over = 0.5 + (size / 2).rounded(.down)
        let dx = b.x - a.x, dy = b.y - a.y
        let isWide = dx.magnitude >= dy.magnitude
        // Along the direction it mostly goes in, and across it.
        let (from, to) = isWide ? (a.x <= b.x ? (a, b) : (b, a)) : (a.y <= b.y ? (a, b) : (b, a))
        let (start, end) = isWide ? (from.x, to.x) : (from.y, to.y)
        let (near, far) = isWide ? (from.y, to.y) : (from.x, to.x)
        let slope = end == start ? 0 : (far - near) / (end - start)
        let first = start.rounded(.down), last = end.rounded(.down) + 1
        let low = near + slope * (first - start) - over, high = near + slope * (last - start) - over
        // The ends' colors and depths are those of their places, which are inside the shape's ends.
        let head = Self.between(from, to, end == start ? 0 : (first - start) / (end - start))
        let tail = Self.between(from, to, end == start ? 0 : (last - start) / (end - start))
        let corners = [(first, low, head), (last, high, tail), (last, high + size, tail), (first, low + size, head)]
        quad(isWide ? corners : corners.map { ($0.1, $0.0, $0.2) })
    }

    public func triangle(_ a: RAVEVertex, _ b: RAVEVertex, _ c: RAVEVertex, textured: Bool = false) {
        guard a.x.isFinite, a.y.isFinite, b.x.isFinite, b.y.isFinite, c.x.isFinite, c.y.isFinite else { return }
        let texture = textured ? state.texture : nil
        add(texture) { vertices, comparesInverseW in
            for vertex in [a, b, c] { Self.append(vertex, vertex.x, vertex.y, texture != nil, comparesInverseW, to: &vertices) }
        }
    }

    private func quad(_ corners: [(x: Float, y: Float, vertex: RAVEVertex)]) {
        add(nil) { vertices, comparesInverseW in
            for index in [0, 1, 2, 0, 2, 3] {
                let corner = corners[index]
                Self.append(corner.vertex, corner.x, corner.y, false, comparesInverseW, to: &vertices)
            }
        }
    }

    /// The color and depth part of the way from one vertex to another, or past either.
    private static func between(_ a: RAVEVertex, _ b: RAVEVertex, _ t: Float) -> RAVEVertex {
        func mix(_ a: Float, _ b: Float) -> Float { a + (b - a) * t }
        return RAVEVertex(x: a.x, y: a.y, z: mix(a.z, b.z), inverseW: mix(a.inverseW, b.inverseW), red: mix(a.red, b.red),
                          green: mix(a.green, b.green), blue: mix(a.blue, b.blue), alpha: mix(a.alpha, b.alpha))
    }

    private var lineWidth: Float { state.width.isFinite ? max(1, min(64, state.width.rounded())) : 1 }

    private static func isDrawable(_ vertex: RAVEVertex) -> Bool { vertex.x.magnitude < 1_000_000 && vertex.y.magnitude < 1_000_000 }

    /// Adds triangles to the last batch where its state is the state now, or to a new one.
    private func add(_ texture: RAVETexture?, _ body: (inout [Float], Bool) -> Void) {
        let key = RAVEGLBatch.Key(depth: hasDepth ? state.depthFunction : nil, blend: state.blend,
                                  operation: texture == nil ? [] : state.textureOperation, texture: texture)
        // A batch that has been drawn stays as it was.
        if batches.isEmpty || batches.count == drawnCount || !batches[batches.count - 1].key.isSame(as: key) {
            batches.append(RAVEGLBatch(key: key))
        }
        body(&batches[batches.count - 1].vertices, state.comparesInverseW)
    }

    private static func append(_ vertex: RAVEVertex, _ x: Float, _ y: Float, _ isTextured: Bool, _ comparesInverseW: Bool,
                               to vertices: inout [Float]) {
        // Nearer is less, whichever is compared.
        let depth = comparesInverseW ? 1 - vertex.inverseW : vertex.z
        vertices.append(contentsOf: [x, y, depth.isFinite ? depth : 0, vertex.red, vertex.green, vertex.blue, vertex.alpha])
        guard isTextured else { return }
        vertices.append(contentsOf: [vertex.uOverW, vertex.vOverW, vertex.inverseW,
                                     vertex.diffuse.red, vertex.diffuse.green, vertex.diffuse.blue,
                                     vertex.specular.red, vertex.specular.green, vertex.specular.blue])
    }
}

private extension UInt32 {
    /// 0xRRGGBBAA as 0xAARRGGBB.
    var rotatedRight: UInt32 { self >> 8 | self << 24 }
}
