/// How a surface is lit.
public enum LightingModel: Hashable, Sendable {
    /// Metallic-roughness physically based shading.
    case physicallyBased
    /// Blinn-Phong: SceneKit's default.
    case blinn
    case phong
    /// Diffuse only.
    case lambert
    /// No lighting: the diffuse colour as it is.
    case unlit
}

/// An image in memory.
public struct ImageBuffer: Hashable, Sendable {

    public enum PixelFormat: Hashable, Sendable {
        case rgba8
        case bgra8
        /// QuickDraw 3D's `kQ3PixelTypeARGB32`.
        case argb8
        case rgb8
        /// Five bits a channel, as QuickDraw 3D's `kQ3PixelTypeRGB16`.
        case rgb555
        case r8
        case rgba32Float

        public var bytesPerPixel: Int {
            switch self {
            case .rgba8, .bgra8, .argb8: 4
            case .rgb8: 3
            case .rgb555: 2
            case .r8: 1
            case .rgba32Float: 16
            }
        }
    }

    public var width: Int

    public var height: Int

    public var format: PixelFormat

    public var bytesPerRow: Int

    /// Rows from the top.
    public var pixels: [UInt8]

    public init(width: Int, height: Int, format: PixelFormat, bytesPerRow: Int? = nil, pixels: [UInt8]) {
        let bytesPerRow = bytesPerRow ?? width * format.bytesPerPixel
        precondition(pixels.count >= bytesPerRow * height, "An image's pixels fill its rows")
        self.width = width
        self.height = height
        self.format = format
        self.bytesPerRow = bytesPerRow
        self.pixels = pixels
    }

    /// Whether every pixel is fully opaque: formats without alpha always are. Reads every pixel.
    public var isOpaque: Bool {
        let alphaOffset: Int
        switch format {
        case .rgb8, .rgb555, .r8: return true
        case .rgba8, .bgra8: alphaOffset = 3
        case .argb8: alphaOffset = 0
        case .rgba32Float:
            return pixels.withUnsafeBytes { bytes in
                (0..<height).allSatisfy { y in
                    (0..<width).allSatisfy { x in
                        bytes.loadUnaligned(fromByteOffset: y * bytesPerRow + x * 16 + 12, as: Float.self) >= 1
                    }
                }
            }
        }
        return pixels.withUnsafeBufferPointer { bytes in
            for y in 0..<height {
                var offset = y * bytesPerRow + alphaOffset
                for _ in 0..<width {
                    if bytes[offset] != 255 { return false }
                    offset += 4
                }
            }
            return true
        }
    }

    /// Hashes the size, the format and up to 64 evenly spaced pixel bytes, not every byte: renderers key their
    /// textures by image each frame, and hashing a large texture's every byte then costs milliseconds. Equal images
    /// still hash the same, and `==` still compares every byte, returning early for the same pixel storage.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(width)
        hasher.combine(height)
        hasher.combine(format)
        hasher.combine(bytesPerRow)
        hasher.combine(pixels.count)
        let samples = min(pixels.count, 64)
        guard samples > 0 else { return }
        let step = pixels.count / samples
        for index in 0..<samples { hasher.combine(pixels[index * step]) }
    }
}

/// Where a texture's image comes from.
public enum TextureSource: Hashable, Sendable {
    /// A name a renderer's asset lookup resolves.
    case named(String)
    /// A file path or URL string.
    case path(String)
    case image(ImageBuffer)
}

public enum TextureWrapMode: Hashable, Sendable {
    case clamp
    case `repeat`
    case clampToBorder
    case mirror
}

public enum TextureFilterMode: Hashable, Sendable {
    case none
    case nearest
    case linear
}

/// How a texture is sampled.
public struct TextureSampler: Hashable, Sendable {

    public var wrapS: TextureWrapMode

    public var wrapT: TextureWrapMode

    public var minificationFilter: TextureFilterMode

    public var magnificationFilter: TextureFilterMode

    public var mipFilter: TextureFilterMode

    public var maxAnisotropy: Float

    public init(
        wrapS: TextureWrapMode = .clamp,
        wrapT: TextureWrapMode = .clamp,
        minificationFilter: TextureFilterMode = .linear,
        magnificationFilter: TextureFilterMode = .linear,
        mipFilter: TextureFilterMode = .none,
        maxAnisotropy: Float = 1
    ) {
        self.wrapS = wrapS
        self.wrapT = wrapT
        self.minificationFilter = minificationFilter
        self.magnificationFilter = magnificationFilter
        self.mipFilter = mipFilter
        self.maxAnisotropy = maxAnisotropy
    }
}

/// What a material property holds.
public enum MaterialContents: Hashable, Sendable {
    case none
    /// Linear RGBA.
    case color(SIMD4<Float>)
    case scalar(Float)
    case texture(TextureSource)
}

/// One of a material's inputs: its contents and how a texture is laid on.
public struct MaterialProperty: Hashable, Sendable {

    public var contents: MaterialContents

    public var intensity: Float

    public var sampler: TextureSampler

    /// Which texture coordinate channel a texture is laid out by.
    public var mappingChannel: Int

    /// The channel of a texture that's laid over the world, by its draw's `projection`, rather than by the mesh's own
    /// coordinates.
    public static let projectedChannel = 2

    /// How a texture is laid over the texture coordinates.
    public var contentsTransform: Matrix4x4

    /// Whether the contents are an image with pixels that aren't fully opaque. SceneKit blends a material whose
    /// diffuse image has them, so `legacy` translucency reads it; whoever sets an image sets it, as scanning the
    /// image at each draw would cost too much.
    public var hasTranslucentImage = false

    public init(
        _ contents: MaterialContents = .none,
        intensity: Float = 1,
        sampler: TextureSampler = TextureSampler(),
        mappingChannel: Int = 0,
        contentsTransform: Matrix4x4 = .identity
    ) {
        self.contents = contents
        self.intensity = intensity
        self.sampler = sampler
        self.mappingChannel = mappingChannel
        self.contentsTransform = contentsTransform
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(contents)
        hasher.combine(intensity)
        hasher.combine(sampler)
        hasher.combine(mappingChannel)
        hasher.combine(contentsTransform)
        hasher.combine(hasTranslucentImage)
    }

    public static func color(_ rgba: SIMD4<Float>) -> MaterialProperty { MaterialProperty(.color(rgba)) }

    public static func scalar(_ value: Float) -> MaterialProperty { MaterialProperty(.scalar(value)) }

    public static func texture(_ source: TextureSource) -> MaterialProperty { MaterialProperty(.texture(source)) }

    /// The colour, when the contents are one; a scalar as grey.
    public var color: SIMD4<Float>? {
        switch contents {
        case .color(let color): color
        case .scalar(let value): SIMD4(value, value, value, 1)
        case .none, .texture: nil
        }
    }
}

public enum CullMode: Hashable, Sendable {
    case back
    case front
}

public enum BlendMode: Hashable, Sendable {
    /// Over what is behind, by alpha.
    case alpha
    case add
    case multiply
    /// No blending.
    case replace
}

/// What more a physically based surface has, shaded as RealityKit shades it: matte light by the energy-preserving
/// Oren-Nayar model, and highlights by GGX. Textures multiply the colours and values with them, by their red channel for
/// a value.
public struct SurfaceLayers: Hashable, Sendable {

    /// How strongly what isn't metal reflects: 0.5 is 4% head on.
    public var specular: Float = 0.5
    public var specularTexture = MaterialProperty()

    /// The soft shine of cloth, seen across it.
    public var sheen: SIMD3<Float> = .zero
    public var sheenTexture = MaterialProperty()

    /// How much highlights stretch along the surface's tangent, and how far that's turned, in whole turns.
    public var anisotropy: Float = 0
    public var anisotropyAngle: Float = 0
    public var anisotropyTexture = MaterialProperty()
    public var anisotropyAngleTexture = MaterialProperty()

    /// Which way most of the light from all around comes from, in the surface's tangent space, where something near
    /// keeps the rest away.
    public var bentNormalTexture = MaterialProperty()

    /// Whether the bent normal also keeps reflections of what's hidden away.
    public var occludesReflections = false

    /// How much of the light that gets in under the surface comes out beside where it went in: wax, skin, marble.
    public var subsurface: Float = 0
    public var subsurfaceTexture = MaterialProperty()

    /// How far it goes by color: a channel of 0 comes out where it went in.
    public var subsurfaceColor = SIMD3<Float>(repeating: 1)
    public var subsurfaceColorTexture = MaterialProperty()
    public var subsurfaceRadius: Float = 1
    public var subsurfaceRadiusTexture = MaterialProperty()
    public var subsurfaceRadiusScale = SIMD3<Float>(repeating: 1)
    public var subsurfaceRadiusScaleTexture = MaterialProperty()

    /// Whether it goes on the way it came, above 0, or turns back, below.
    public var subsurfaceAnisotropy: Float = 0
    public var subsurfaceAnisotropyTexture = MaterialProperty()

    /// How much of what's behind the surface it hides.
    public var opacityTexture = MaterialProperty()

    public var clearcoatTexture = MaterialProperty()
    public var clearcoatRoughnessTexture = MaterialProperty()
    public var clearcoatNormalTexture = MaterialProperty()

    public init() {}
}

/// A material, as a value every renderer reads the same way.
public struct MaterialDescriptor: Hashable, Sendable {

    public var name: String?

    /// Coverage behavior. Legacy retains the original material transparency behavior.
    public enum AlphaMode: Hashable, Sendable {
        case legacy
        case opaque
        case mask(cutoff: Float)
        case blend
    }

    public var alphaMode: AlphaMode = .legacy
    /// GLSL snippets that change how the OpenGL backend draws the material, by where they run, as SceneKit's shader
    /// modifiers. See `ShaderModifierEntryPoint` for what each sees. Exporters reject materials that have them.
    public var shaderModifiers: [ShaderModifierEntryPoint: String] = [:]
    /// Values for the uniforms the shader modifiers declare under `#pragma arguments`, by name.
    public var shaderUniforms: [String: ShaderUniformValue] = [:]
    /// A texture for shader modifiers to read, as `u_customTexture`, with its `u_customTransform`; it draws nothing
    /// itself.
    public var custom = MaterialProperty()
    /// Multipliers retained separately when the material property contains a texture.
    public var diffuseFactor = SIMD4<Float>(repeating: 1)
    public var emissionFactor = SIMD3<Float>(repeating: 1)
    public var metalnessFactor: Float = 1
    public var roughnessFactor: Float = 1

    public var lightingModel: LightingModel

    /// The diffuse colour, or a physically based material's base colour.
    public var diffuse: MaterialProperty

    public var ambient: MaterialProperty

    public var specular: MaterialProperty

    public var emission: MaterialProperty

    public var normal: MaterialProperty

    public var metalness: MaterialProperty

    public var roughness: MaterialProperty

    public var ambientOcclusion: MaterialProperty

    /// A texture's alpha, or a colour's, as how transparent the surface is.
    public var transparent: MaterialProperty

    /// How sharp a Blinn or Phong highlight is.
    public var shininess: Float

    /// 1 for opaque, 0 for clear.
    public var transparency: Float

    public var isDoubleSided: Bool

    public var cullMode: CullMode

    public var blendMode: BlendMode

    public var writesToDepthBuffer: Bool

    public var readsFromDepthBuffer: Bool

    /// Whether it writes colour: a material that only writes depth hides what's drawn behind it after it, and shows
    /// what was drawn before.
    public var writesToColorBuffer = true

    /// Whether only its triangles' edges are drawn.
    public var isWireframe = false

    /// A clear layer over a physically based surface, 0 to 1: a second, sharper reflection, as car paint's lacquer.
    public var clearcoat: Float = 0

    /// How rough the clear layer is, 0 to 1.
    public var clearcoatRoughness: Float = 0

    /// What more a physically based surface has, for RealityKit's shading; nil for plain metallic-roughness.
    public var layers: SurfaceLayers? {
        get { storedLayers.first }
        set { storedLayers = newValue.map { [$0] } ?? [] }
    }
    /// One or none, kept apart: they're big, and materials are passed about by value on threads with small stacks.
    private var storedLayers: [SurfaceLayers] = []

    /// Whether a frame's tone curve applies to it. One it doesn't is shown as its colour is, to 1.
    public var isToneMapped = true

    /// Whether it's blended over what's behind as display colours, not light: as RealityKit's splats are.
    public var isBlendedAsShown = false

    public init(
        name: String? = nil,
        lightingModel: LightingModel = .blinn,
        diffuse: MaterialProperty = .color(SIMD4(1, 1, 1, 1)),
        ambient: MaterialProperty = .color(SIMD4(0, 0, 0, 1)),
        specular: MaterialProperty = .color(SIMD4(0, 0, 0, 1)),
        emission: MaterialProperty = .color(SIMD4(0, 0, 0, 1)),
        normal: MaterialProperty = MaterialProperty(),
        metalness: MaterialProperty = .scalar(0),
        roughness: MaterialProperty = .scalar(0.5),
        ambientOcclusion: MaterialProperty = MaterialProperty(),
        transparent: MaterialProperty = MaterialProperty(),
        shininess: Float = 1,
        transparency: Float = 1,
        isDoubleSided: Bool = false,
        cullMode: CullMode = .back,
        blendMode: BlendMode = .alpha,
        writesToDepthBuffer: Bool = true,
        readsFromDepthBuffer: Bool = true
    ) {
        self.name = name
        self.lightingModel = lightingModel
        self.diffuse = diffuse
        self.ambient = ambient
        self.specular = specular
        self.emission = emission
        self.normal = normal
        self.metalness = metalness
        self.roughness = roughness
        self.ambientOcclusion = ambientOcclusion
        self.transparent = transparent
        self.shininess = shininess
        self.transparency = transparency
        self.isDoubleSided = isDoubleSided
        self.cullMode = cullMode
        self.blendMode = blendMode
        self.writesToDepthBuffer = writesToDepthBuffer
        self.readsFromDepthBuffer = readsFromDepthBuffer
    }

    public static let `default` = MaterialDescriptor()

    /// A physically based material.
    public static func physicallyBased(
        baseColor: SIMD4<Float> = SIMD4(1, 1, 1, 1),
        metalness: Float = 0,
        roughness: Float = 0.5
    ) -> MaterialDescriptor {
        MaterialDescriptor(lightingModel: .physicallyBased, diffuse: .color(baseColor), metalness: .scalar(metalness), roughness: .scalar(roughness))
    }

    /// A Phong material: QuickDraw 3D's and most older formats'.
    public static func phong(diffuse: SIMD4<Float>, specular: SIMD4<Float> = SIMD4(0, 0, 0, 1), shininess: Float = 1) -> MaterialDescriptor {
        MaterialDescriptor(lightingModel: .phong, diffuse: .color(diffuse), specular: .color(specular), shininess: shininess)
    }

    public static func lambert(diffuse: SIMD4<Float>) -> MaterialDescriptor {
        MaterialDescriptor(lightingModel: .lambert, diffuse: .color(diffuse))
    }

    public static func unlit(color: SIMD4<Float>) -> MaterialDescriptor {
        MaterialDescriptor(lightingModel: .unlit, diffuse: .color(color))
    }

    /// Whether drawing it needs blending.
    public var isTranslucent: Bool {
        switch alphaMode {
        case .opaque, .mask: false
        case .blend: true
        case .legacy: transparency < 1 || (diffuse.color.map { $0.w < 1 } ?? false) || diffuse.hasTranslucentImage
            || transparent.contents != .none
            || shaderModifiers.values.contains { ShaderModifierSource(parsing: $0).isTransparent }
        }
    }
}
