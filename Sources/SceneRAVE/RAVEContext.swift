// A software drawing engine for RAVE, QuickDraw 3D's accelerator interface: points, lines and triangles, already
// projected, drawn into an image with a depth for each pixel. It uses the standard library alone.

/// A RAVE draw context: an image, its depths, and the state drawing uses.
///
/// A frame is `start()`, drawing calls, and `end()`. With two buffers `pixels` is the last frame ended; with one it
/// is what has been drawn.
public struct RAVEContext: Sendable {
    public let width: Int, height: Int
    public var state = RAVEState()
    /// Whether the pixels are compared by depth at all.
    public let hasDepth: Bool
    /// Whether a frame is hidden until it ends.
    public let isDoubleBuffered: Bool

    private var drawn: [UInt32]
    private var shown: [UInt32]
    private var depths: [Float]
    /// The vertices `draw(_:indices:)` draws from.
    private var submitted: [RAVEVertex] = []

    /// The largest width or height.
    public static let maximumSize = 4096

    /// Nil for a size that is empty or more than `maximumSize`.
    public init?(width: Int, height: Int, hasDepth: Bool = true, isDoubleBuffered: Bool = true) {
        guard (1 ... Self.maximumSize).contains(width), (1 ... Self.maximumSize).contains(height) else { return nil }
        self.width = width
        self.height = height
        self.hasDepth = hasDepth
        self.isDoubleBuffered = isDoubleBuffered
        drawn = Array(repeating: 0, count: width * height)
        shown = isDoubleBuffered ? drawn : []
        depths = hasDepth ? Array(repeating: .infinity, count: width * height) : []
    }

    /// The image, 0xAARRGGBB from the top row down.
    public var pixels: [UInt32] { isDoubleBuffered ? shown : drawn }

    /// Starts a frame: everything becomes the background, or the image and depths of another context of the same size.
    public mutating func start(from initial: RAVEContext? = nil) {
        if let initial, initial.width == width, initial.height == height {
            drawn = initial.drawn
            if hasDepth {
                depths = initial.hasDepth ? initial.depths : Array(repeating: .infinity, count: width * height)
            }
            return
        }
        let (alpha, red, green, blue) = state.background
        let color = Self.pixel(SIMD4(red, green, blue, alpha))
        for index in drawn.indices { drawn[index] = color }
        for index in depths.indices { depths[index] = .infinity }
    }

    /// Ends a frame, showing it.
    public mutating func end() {
        if isDoubleBuffered { shown = drawn }
    }

    // MARK: Drawing

    /// Draws vertices as points, lines or triangles. Vertices left over are ignored.
    public mutating func draw(_ vertices: [RAVEVertex], as mode: RAVEVertexMode, textured: Bool = false) {
        let count = vertices.count
        switch mode {
        case .points:
            for vertex in vertices { point(vertex) }
        case .lines:
            for index in stride(from: 1, to: count, by: 2) { line(vertices[index - 1], vertices[index]) }
        case .polyline:
            for index in stride(from: 1, to: count, by: 1) { line(vertices[index - 1], vertices[index]) }
        case .triangles:
            for index in stride(from: 2, to: count, by: 3) {
                triangle(vertices[index - 2], vertices[index - 1], vertices[index], textured: textured)
            }
        case .strip:
            for index in stride(from: 2, to: count, by: 1) {
                triangle(vertices[index - 2], vertices[index - 1], vertices[index], textured: textured)
            }
        case .fan:
            for index in stride(from: 2, to: count, by: 1) {
                triangle(vertices[0], vertices[index - 1], vertices[index], textured: textured)
            }
        }
    }

    /// Keeps the vertices a mesh's triangles are made of.
    public mutating func submit(_ vertices: [RAVEVertex]) { submitted = vertices }

    /// Draws triangles of the submitted vertices, three indices each. One with an index out of range is ignored.
    public mutating func drawMesh(indices: [Int], textured: Bool = false) {
        let vertices = submitted
        for index in stride(from: 2, to: indices.count, by: 3) {
            let (a, b, c) = (indices[index - 2], indices[index - 1], indices[index])
            guard vertices.indices.contains(a), vertices.indices.contains(b), vertices.indices.contains(c) else { continue }
            triangle(vertices[a], vertices[b], vertices[c], textured: textured)
        }
    }

    /// A square of pixels as wide as the state's width.
    public mutating func point(_ vertex: RAVEVertex) {
        guard let x = Self.pixelIndex(vertex.x), let y = Self.pixelIndex(vertex.y) else { return }
        let size = lineWidth, values = vertex.values
        for row in 0 ..< size {
            for column in 0 ..< size { plot(x - size / 2 + column, y - size / 2 + row, values, texture: nil) }
        }
    }

    /// A line, both ends drawn, widened across the direction it mostly goes in.
    public mutating func line(_ a: RAVEVertex, _ b: RAVEVertex) {
        guard a.x.isFinite, a.y.isFinite, b.x.isFinite, b.y.isFinite else { return }
        let dx = b.x - a.x, dy = b.y - a.y
        // Only what is inside the image, with room for the width, is stepped along.
        let margin = Float(lineWidth) + 1
        var first: Float = 0, last: Float = 1
        for (delta, start, limit) in [(dx, a.x, Float(width)), (dy, a.y, Float(height))] {
            if delta == 0 {
                if start < -margin || start > limit + margin { return }
                continue
            }
            let one = (-margin - start) / delta, other = (limit + margin - start) / delta
            first = max(first, min(one, other))
            last = min(last, max(one, other))
        }
        guard first <= last else { return }
        let isWide = dx.magnitude >= dy.magnitude
        let steps = max(1, Int((max(dx.magnitude, dy.magnitude) * (last - first)).rounded(.up)))
        let from = a.values, change = b.values - a.values
        let size = lineWidth
        var previous: (Int, Int)?
        for step in 0 ... steps {
            let t = first + (last - first) * Float(step) / Float(steps)
            guard let x = Self.pixelIndex(a.x + dx * t), let y = Self.pixelIndex(a.y + dy * t) else { continue }
            // A pixel is drawn once, so that one that isn't opaque is mixed once.
            if let previous, previous == (x, y) { continue }
            previous = (x, y)
            let values = from + change * t
            for offset in 0 ..< size {
                plot(isWide ? x : x - size / 2 + offset, isWide ? y - size / 2 + offset : y, values, texture: nil)
            }
        }
    }

    /// A triangle, whichever way round its vertices go. Pixels whose centers are inside are drawn, and a pixel on an
    /// edge two triangles share belongs to one of them.
    public mutating func triangle(_ a: RAVEVertex, _ b: RAVEVertex, _ c: RAVEVertex, textured: Bool = false) {
        guard a.x.isFinite, a.y.isFinite, b.x.isFinite, b.y.isFinite, c.x.isFinite, c.y.isFinite else { return }
        var (b, c) = (b, c)
        var area = Self.edge(a, b, c.x, c.y)
        guard area != 0 else { return }
        if area < 0 {
            swap(&b, &c)
            area = -area
        }
        let left = max(0, min(a.x, b.x, c.x)), right = min(Float(width), max(a.x, b.x, c.x))
        let top = max(0, min(a.y, b.y, c.y)), bottom = min(Float(height), max(a.y, b.y, c.y))
        guard left < right, top < bottom else { return }
        let columns = Int(left) ..< min(width, Int(right) + 1), rows = Int(top) ..< min(height, Int(bottom) + 1)
        let (aValues, bValues, cValues) = (a.values, b.values, c.values)
        let texture = textured ? state.texture : nil
        let (aOwns, bOwns, cOwns) = (Self.ownsEdge(b, c), Self.ownsEdge(c, a), Self.ownsEdge(a, b))
        for row in rows {
            let y = Float(row) + 0.5
            for column in columns {
                let x = Float(column) + 0.5
                let inA = Self.edge(b, c, x, y), inB = Self.edge(c, a, x, y), inC = Self.edge(a, b, x, y)
                guard inA > 0 || (inA == 0 && aOwns), inB > 0 || (inB == 0 && bOwns),
                      inC > 0 || (inC == 0 && cOwns) else { continue }
                plot(column, row, aValues * (inA / area) + bValues * (inB / area) + cValues * (inC / area),
                     texture: texture)
            }
        }
    }

    // MARK: Pixels

    private var lineWidth: Int { state.width.isFinite ? max(1, min(64, Int(state.width.rounded()))) : 1 }

    /// Tests, shades and mixes one pixel. `values` are in the order `RAVEVertex.values` gives them.
    @inline(__always)
    private mutating func plot(_ x: Int, _ y: Int, _ values: SIMD16<Float>, texture: RAVETexture?) {
        guard x >= 0, x < width, y >= 0, y < height else { return }
        let index = y * width + x
        // Nearer is always less.
        let depth = state.comparesInverseW ? -values[1] : values[0]
        if hasDepth, !state.depthFunction.passes(depth, depths[index]) { return }
        var color = SIMD4(values[2], values[3], values[4], values[5])
        if let texture {
            let w = values[1] == 0 ? 1 : 1 / values[1]
            var sample = texture.color(u: values[6] * w, v: values[7] * w)
            let operation = state.textureOperation
            if operation.contains(.decal) {
                let alpha = sample.w
                sample = sample * alpha + color * (1 - alpha)
                sample.w = color.w
            } else {
                sample.w *= color.w
            }
            if operation.contains(.modulate) { sample *= SIMD4(values[8], values[9], values[10], 1) }
            if operation.contains(.highlight) { sample += SIMD4(values[11], values[12], values[13], 0) }
            color = sample
        }
        color = color.clamped(lowerBound: SIMD4(repeating: 0), upperBound: SIMD4(repeating: 1))
        // Nothing to see, and nothing to hide what is drawn behind it later.
        if color.w == 0, state.blend == .interpolated || color == SIMD4(repeating: 0) { return }
        if color.w < 1 {
            let behind = Self.components(drawn[index]), alpha = color.w
            let front = state.blend == .interpolated ? SIMD4(color.x * alpha, color.y * alpha, color.z * alpha, alpha) : color
            color = (front + behind * (1 - alpha)).clamped(lowerBound: SIMD4(repeating: 0), upperBound: SIMD4(repeating: 1))
        }
        drawn[index] = Self.pixel(color)
        if hasDepth { depths[index] = depth }
    }

    /// Twice the area of the triangle a line makes with a point: positive on its inner side.
    @inline(__always)
    private static func edge(_ a: RAVEVertex, _ b: RAVEVertex, _ x: Float, _ y: Float) -> Float {
        (b.x - a.x) * (y - a.y) - (b.y - a.y) * (x - a.x)
    }

    /// Whether a triangle draws the pixels exactly on an edge of its own: the triangle on the other side, for which
    /// the edge goes the other way, doesn't.
    private static func ownsEdge(_ a: RAVEVertex, _ b: RAVEVertex) -> Bool {
        b.y < a.y || (b.y == a.y && b.x > a.x)
    }

    /// The pixel a coordinate is in; nil for one no image could have.
    private static func pixelIndex(_ value: Float) -> Int? {
        value.magnitude < 1_000_000 ? Int(value.rounded(.down)) : nil
    }

    /// Red, green, blue and alpha from 0 to 1.
    @inline(__always)
    static func components(_ pixel: UInt32) -> SIMD4<Float> {
        SIMD4(Float(pixel >> 16 & 0xFF), Float(pixel >> 8 & 0xFF), Float(pixel & 0xFF), Float(pixel >> 24)) / 255
    }

    @inline(__always)
    static func pixel(_ color: SIMD4<Float>) -> UInt32 {
        @inline(__always) func byte(_ value: Float) -> UInt32 { UInt32(max(0, min(255, value * 255 + 0.5))) }
        return byte(color.w) << 24 | byte(color.x) << 16 | byte(color.y) << 8 | byte(color.z)
    }
}
