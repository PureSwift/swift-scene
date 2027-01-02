// What a RAVE engine does, whatever draws it.

/// A RAVE draw context: an image, its depths, and the state drawing uses. `RAVEContext` draws without a GPU, and
/// SceneRAVEGL's `OpenGLRAVEContext` with OpenGL ES.
///
/// A frame is `start()`, drawing calls, and `end()`. With two buffers `pixels` is the last frame ended; with one it is
/// what has been drawn.
public protocol RAVEDrawing {
    var width: Int { get }
    var height: Int { get }
    var state: RAVEState { get set }
    /// Whether the pixels are compared by depth at all.
    var hasDepth: Bool { get }
    /// Whether a frame is hidden until it ends.
    var isDoubleBuffered: Bool { get }
    /// The image, 0xAARRGGBB from the top row down.
    var pixels: [UInt32] { get }
    /// The vertices a mesh's triangles are made of.
    var submitted: [RAVEVertex] { get set }

    /// Starts a frame: everything becomes the background, or the image and depths of another context of the same size.
    mutating func start(from initial: Self?)
    /// Ends a frame, showing it.
    mutating func end()

    /// A square of pixels as wide as the state's width.
    mutating func point(_ vertex: RAVEVertex)
    /// A line, both ends drawn, widened across the direction it mostly goes in.
    mutating func line(_ a: RAVEVertex, _ b: RAVEVertex)
    /// A triangle, whichever way round its vertices go.
    mutating func triangle(_ a: RAVEVertex, _ b: RAVEVertex, _ c: RAVEVertex, textured: Bool)
}

extension RAVEDrawing {
    /// Starts a frame with everything the background.
    public mutating func start() { start(from: nil) }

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
}
