// The state a RAVE draw context keeps between drawing calls, and the vertices and textures it draws with.

/// How a pixel's depth is compared with the one drawn there (kQATag_ZFunction's values).
public enum RAVEDepthFunction: UInt32, Sendable {
    case none = 0, less, equal, lessOrEqual, greater, notEqual, greaterOrEqual, always

    @inline(__always)
    func passes(_ new: Float, _ old: Float) -> Bool {
        switch self {
        case .none, .always: true
        case .less: new < old
        case .equal: new == old
        case .lessOrEqual: new <= old
        case .greater: new > old
        case .notEqual: new != old
        case .greaterOrEqual: new >= old
        }
    }
}

/// How a pixel that isn't opaque is mixed with the one drawn there (kQATag_Blend's values).
public enum RAVEBlend: UInt32, Sendable {
    /// The color is already multiplied by its alpha.
    case premultiplied = 0
    case interpolated = 1
}

/// What a texture does to the color it is drawn on (kQATag_TextureOp's bits).
public struct RAVETextureOperation: OptionSet, Sendable {
    public var rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }

    /// The texture's color is multiplied by the vertices' diffuse color.
    public static let modulate = RAVETextureOperation(rawValue: 1)
    /// The vertices' specular color is added.
    public static let highlight = RAVETextureOperation(rawValue: 2)
    /// The texture's alpha mixes it with the vertices' color.
    public static let decal = RAVETextureOperation(rawValue: 4)
}

/// How a list of vertices makes points, lines and triangles (TQAVertexMode's values).
public enum RAVEVertexMode: UInt32, Sendable {
    case points = 0, lines, polyline, triangles, strip, fan
}

/// A vertex in the context's pixels, with a depth from 0, nearest, to 1. Colors go from 0 to 1.
public struct RAVEVertex: Equatable, Sendable {
    public var x: Float, y: Float, z: Float
    /// One over the vertex's distance, which textures are corrected with.
    public var inverseW: Float
    public var red: Float, green: Float, blue: Float, alpha: Float
    /// Texture coordinates, multiplied by `inverseW`.
    public var uOverW: Float = 0, vOverW: Float = 0
    public var diffuse: (red: Float, green: Float, blue: Float) = (1, 1, 1)
    public var specular: (red: Float, green: Float, blue: Float) = (0, 0, 0)

    public init(x: Float, y: Float, z: Float = 0, inverseW: Float = 1,
                red: Float = 1, green: Float = 1, blue: Float = 1, alpha: Float = 1) {
        self.x = x
        self.y = y
        self.z = z
        self.inverseW = inverseW
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public static func == (a: RAVEVertex, b: RAVEVertex) -> Bool { a.values == b.values }

    /// What is interpolated across a line or a triangle.
    @inline(__always)
    var values: SIMD16<Float> {
        SIMD16(z, inverseW, red, green, blue, alpha, uOverW, vOverW,
               diffuse.red, diffuse.green, diffuse.blue, specular.red, specular.green, specular.blue, x, y)
    }
}

/// A texture's pixels, 0xAARRGGBB from the top row down. Coordinates repeat outside 0 to 1, and go up from the
/// bottom row.
public struct RAVETexture: Sendable {
    public let width: Int, height: Int
    public let pixels: [UInt32]
    /// The same for copies of one texture, and for no other: an engine that keeps textures elsewhere tells them by it.
    public let identity = Identity()

    public final class Identity: Sendable {
        init() {}
    }

    /// Nil when there aren't the pixels the size asks for.
    public init?(width: Int, height: Int, pixels: [UInt32]) {
        guard width > 0, height > 0, pixels.count == width * height else { return nil }
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    @inline(__always)
    func color(u: Float, v: Float) -> SIMD4<Float> {
        guard u.isFinite, v.isFinite else { return SIMD4(repeating: 0) }
        let column = min(width - 1, Int((u - u.rounded(.down)) * Float(width)))
        let row = height - 1 - min(height - 1, Int((v - v.rounded(.down)) * Float(height)))
        return RAVEContext.components(pixels[row * width + column])
    }
}

/// The variables a program sets on a draw context.
public struct RAVEState: Sendable {
    public var depthFunction: RAVEDepthFunction = .less
    /// What a frame starts as: alpha, red, green and blue.
    public var background: (alpha: Float, red: Float, green: Float, blue: Float) = (0, 0, 0, 0)
    /// The width of lines and points, in pixels.
    public var width: Float = 1
    public var blend: RAVEBlend = .premultiplied
    /// Whether depths are compared by `inverseW`, larger being nearer, and not by `z`.
    public var comparesInverseW = false
    public var textureOperation: RAVETextureOperation = []
    public var texture: RAVETexture?

    public init() {}
}
