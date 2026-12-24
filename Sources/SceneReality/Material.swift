import Foundation
import SceneCore
#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if canImport(Metal)
import Metal
#endif
#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

/// How a model's surface looks, as RealityKit's `Material`.
public protocol Material {

    /// Its name, where it came from a file that gave it one.
    var name: String? { get }
}

public extension Material {

    typealias Parameters = MaterialParameters

    var name: String? { nil }
}

/// A material swift-scene can draw: it gives the descriptor every backend reads.
protocol DescribedMaterial: Material {
    var descriptor: MaterialDescriptor { get }
}

/// A material that says how its triangles are filled and whether they write depth.
package protocol DrawingSettable: Material {
    var triangleFillMode: MaterialParameterTypes.TriangleFillMode { get set }
    var writesDepth: Bool { get set }
}

extension SimpleMaterial: DrawingSettable {}
extension UnlitMaterial: DrawingSettable {}
extension PhysicallyBasedMaterial: DrawingSettable {}
extension CustomMaterial: DrawingSettable {}
extension ShaderGraphMaterial: DrawingSettable {}

// MARK: - Colours

#if canImport(AppKit) && !targetEnvironment(macCatalyst)
/// A colour, as RealityKit takes one: `NSColor` on a Mac.
public typealias RealityColor = NSColor
#elseif canImport(UIKit)
/// A colour, as RealityKit takes one: `UIColor` on iOS and visionOS.
public typealias RealityColor = UIColor
#else
/// A colour, as RealityKit takes one where there's no `UIColor` or `NSColor`: red, green, blue and alpha, 0 to 1, in
/// sRGB, with the named colours `UIColor` has.
public struct RealityColor: Hashable, Sendable {

    public var red: Float
    public var green: Float
    public var blue: Float
    public var alpha: Float

    public init(red: Float, green: Float, blue: Float, alpha: Float = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public init(white: Float, alpha: Float = 1) {
        self.init(red: white, green: white, blue: white, alpha: alpha)
    }

    public func withAlphaComponent(_ alpha: Float) -> RealityColor {
        RealityColor(red: red, green: green, blue: blue, alpha: alpha)
    }

    public static let black = RealityColor(white: 0)
    public static let darkGray = RealityColor(white: 1.0 / 3)
    public static let gray = RealityColor(white: 0.5)
    public static let lightGray = RealityColor(white: 2.0 / 3)
    public static let white = RealityColor(white: 1)
    public static let clear = RealityColor(white: 0, alpha: 0)
    public static let red = RealityColor(red: 1, green: 0, blue: 0)
    public static let green = RealityColor(red: 0, green: 1, blue: 0)
    public static let blue = RealityColor(red: 0, green: 0, blue: 1)
    public static let cyan = RealityColor(red: 0, green: 1, blue: 1)
    public static let yellow = RealityColor(red: 1, green: 1, blue: 0)
    public static let magenta = RealityColor(red: 1, green: 0, blue: 1)
    public static let orange = RealityColor(red: 1, green: 0.5, blue: 0)
    public static let purple = RealityColor(red: 0.5, green: 0, blue: 0.5)
    public static let brown = RealityColor(red: 0.6, green: 0.4, blue: 0.2)
}
#endif

public extension Material {

    /// The colour type materials and lights take.
    typealias Color = RealityColor
}

extension RealityColor {

    /// Red, green, blue and alpha in sRGB.
    var srgbRGBA: SIMD4<Float> {
        #if canImport(AppKit) && !targetEnvironment(macCatalyst)
        let color = usingColorSpace(.extendedSRGB) ?? self
        let components = SIMD4(Float(color.redComponent), Float(color.greenComponent), Float(color.blueComponent),
                               Float(color.alphaComponent))
        #elseif canImport(UIKit)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        let components = SIMD4(Float(r), Float(g), Float(b), Float(a))
        #else
        let components = SIMD4(red, green, blue, alpha)
        #endif
        // Colour space conversions leave white a hair over 1: six places are all a colour holds.
        return (components * 1e6).rounded(.toNearestOrEven) / 1e6
    }

    /// Red, green, blue and alpha with the colour linear, as swift-scene's materials and lights hold it.
    var linearRGBA: SIMD4<Float> {
        let c = srgbRGBA
        return SIMD4(linear(c.x), linear(c.y), linear(c.z), c.w)
    }
}

/// An sRGB value as linear; 0 and 1 stay exactly as they are.
func linear(_ srgb: Float) -> Float {
    if srgb == 1 { return 1 }
    return srgb <= 0.04045 ? srgb / 12.92 : Float(pow((Double(srgb) + 0.055) / 1.055, 2.4))
}

#if canImport(CoreGraphics)
/// The colour type of RealityKit's parameters that take a `CGColor`.
public typealias RealityCGColor = CGColor
#else
public typealias RealityCGColor = RealityColor
#endif

extension RealityCGColor {

    /// The colour as linear red, green, blue and alpha.
    var linearComponents: SIMD4<Float> {
        #if canImport(CoreGraphics)
        guard let space = CGColorSpace(name: CGColorSpace.extendedLinearSRGB),
              let color = converted(to: space, intent: .defaultIntent, options: nil),
              let parts = color.components, parts.count == 4 else { return SIMD4(1, 1, 1, 1) }
        return SIMD4(Float(parts[0]), Float(parts[1]), Float(parts[2]), Float(parts[3]))
        #else
        return linearRGBA
        #endif
    }
}

// MARK: - Parameters

/// What materials are made of, as RealityKit's `MaterialParameters`.
public enum MaterialParameters {

    /// A texture as a material uses it.
    public struct Texture: Equatable {

        /// Whether they read one texture's same channels at the same coordinates, however smoothly, as RealityKit has it.
        public static func == (lhs: Texture, rhs: Texture) -> Bool {
            #if canImport(Metal)
            guard lhs.channels == rhs.channels else { return false }
            #endif
            return lhs.resource === rhs.resource && lhs.uvIndex == rhs.uvIndex
        }

        #if canImport(Metal)
        private var channels: [MTLTextureSwizzle] { [swizzle.red, swizzle.green, swizzle.blue, swizzle.alpha] }
        #endif

        func hash(into hasher: inout Hasher) {
            hasher.combine(ObjectIdentifier(resource))
            hasher.combine(uvIndex)
        }

        public var resource: TextureResource

        /// How it's read between and beyond its texels.
        public var sampler = Sampler()

        /// Which of a mesh's texture coordinates place it.
        public var uvIndex = 0

        #if canImport(Metal)
        /// Which of its channels are read as which.
        public var swizzle = MTLTextureSwizzleChannels(red: .red, green: .green, blue: .blue, alpha: .alpha)
        #endif

        public init(_ resource: TextureResource) {
            self.resource = resource
        }

        public init(_ texture: Texture) {
            self = texture
        }

        #if canImport(Metal)
        public init(_ resource: TextureResource, _ swizzle: MTLTextureSwizzleChannels) {
            self.resource = resource
            self.swizzle = swizzle
        }
        #endif

        public init(_ resource: TextureResource, sampler: Sampler) {
            self.resource = resource
            self.sampler = sampler
        }

        /// Its pixels, its channels read as it says.
        var image: ImageBuffer {
            #if canImport(Metal)
            let plain: [MTLTextureSwizzle] = [.red, .green, .blue, .alpha], read = [swizzle.red, swizzle.green, swizzle.blue, swizzle.alpha]
            if read != plain {
                return resource.image(reading: read.enumerated().map { index, channel in
                    switch channel {
                    case .zero: .none
                    case .one: .all
                    case .red: .channel(0)
                    case .green: .channel(1)
                    case .blue: .channel(2)
                    case .alpha: .channel(3)
                    default: .channel(index)
                    }
                })
            }
            #endif
            return resource.image
        }

        /// The property that draws it, its coordinates placed by a transform, or a mesh's second ones by another.
        func property(placedBy transform: MaterialParameterTypes.TextureCoordinateTransform = .init(),
                      _ secondary: MaterialParameterTypes.TextureCoordinateTransform = .init()) -> MaterialProperty {
            MaterialProperty(.texture(.image(image)), sampler: sampler.sampler, mappingChannel: uvIndex,
                             contentsTransform: uvIndex == 1 ? secondary.matrix : transform.matrix)
        }

        /// How a texture is read, as RealityKit's: repeated, and smooth at any size, unless it's told otherwise.
        public struct Sampler: Hashable, Sendable {

            /// swift-scene's sampler, which every platform has.
            public var sampler: TextureSampler

            public init() {
                sampler = TextureSampler(wrapS: .repeat, wrapT: .repeat, mipFilter: .linear)
            }

            public init(_ sampler: TextureSampler) {
                self.sampler = sampler
            }

            #if canImport(Metal)
            /// What swift-scene's samplers hold of a Metal one: its filters, its wrapping in two directions, and its
            /// anisotropy.
            public init(_ v: MTLSamplerDescriptor) {
                func wrap(_ mode: MTLSamplerAddressMode) -> TextureWrapMode {
                    switch mode {
                    case .repeat: .repeat
                    case .mirrorRepeat, .mirrorClampToEdge: .mirror
                    case .clampToZero, .clampToBorderColor: .clampToBorder
                    default: .clamp
                    }
                }
                let mips: TextureFilterMode = switch v.mipFilter {
                case .linear: .linear
                case .nearest: .nearest
                default: .none
                }
                sampler = TextureSampler(wrapS: wrap(v.sAddressMode), wrapT: wrap(v.tAddressMode),
                                         minificationFilter: v.minFilter == .linear ? .linear : .nearest,
                                         magnificationFilter: v.magFilter == .linear ? .linear : .nearest,
                                         mipFilter: mips, maxAnisotropy: Float(v.maxAnisotropy))
            }

            private var descriptor: MTLSamplerDescriptor {
                func wrap(_ mode: TextureWrapMode) -> MTLSamplerAddressMode {
                    switch mode {
                    case .clamp: .clampToEdge
                    case .repeat: .repeat
                    case .clampToBorder: .clampToZero
                    case .mirror: .mirrorRepeat
                    }
                }
                let made = MTLSamplerDescriptor()
                made.sAddressMode = wrap(sampler.wrapS)
                made.tAddressMode = wrap(sampler.wrapT)
                made.minFilter = sampler.minificationFilter == .linear ? .linear : .nearest
                made.magFilter = sampler.magnificationFilter == .linear ? .linear : .nearest
                made.mipFilter = switch sampler.mipFilter {
                case .linear: .linear
                case .nearest: .nearest
                case .none: .notMipmapped
                }
                made.maxAnisotropy = max(Int(sampler.maxAnisotropy), 1)
                return made
            }

            public func access<R>(_ closure: (MTLSamplerDescriptor) throws -> R) rethrows -> R {
                try closure(descriptor)
            }

            public mutating func modify<R>(_ closure: (MTLSamplerDescriptor) throws -> R) rethrows -> R {
                let changed = descriptor
                defer { self = Sampler(changed) }
                return try closure(changed)
            }
            #endif
        }
    }

    /// A parameter's place in a material, quicker to use than its name.
    public struct Handle: Hashable, Sendable {
        let name: String
    }

    /// A square matrix of two columns.
    public struct Matrix2x2: Hashable, Sendable {
        public var columns: [SIMD2<Float>]

        public init(_ first: SIMD2<Float>, _ second: SIMD2<Float>) { columns = [first, second] }
    }

    /// A square matrix of three columns.
    public struct Matrix3x3: Hashable, Sendable {
        public var columns: [SIMD3<Float>]

        public init(_ first: SIMD3<Float>, _ second: SIMD3<Float>, _ third: SIMD3<Float>) { columns = [first, second, third] }
    }

    /// A value a shader graph's parameter takes.
    public enum Value: Equatable {
        case textureResource(TextureResource)
        case texture(Texture)
        case float(Float)
        case simd2Float(SIMD2<Float>)
        case simd3Float(SIMD3<Float>)
        case simd4Float(SIMD4<Float>)
        /// A colour: red, green, blue and alpha, linear.
        case color(RealityCGColor)
        case float2x2(Matrix2x2)
        case float3x3(Matrix3x3)
        case float4x4(Matrix4x4)
        case bool(Bool)
        case int(Int32)

        #if canImport(CoreGraphics)
        public static func color(_ color: RealityColor) -> Value { .color(color.cgColor) }
        #endif

        /// The colour, for one.
        public var colorValue: RealityColor? {
            guard case .color(let color) = self else { return nil }
            return RealityColor.make(linear: color.linearComponents)
        }
    }
}

/// A colour or a texture, as RealityKit's older materials took, `MaterialColorParameter`.
public enum MaterialColorParameter: Hashable {
    case color(RealityColor)
    case texture(TextureResource)

    public func hash(into hasher: inout Hasher) {
        switch self {
        case .color(let color): hasher.combine(color)
        case .texture(let texture): hasher.combine(ObjectIdentifier(texture))
        }
    }
}

/// A number or a texture, as RealityKit's older materials took, `MaterialScalarParameter`.
public enum MaterialScalarParameter: Hashable, ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral {
    public typealias FloatLiteralType = Float
    public typealias IntegerLiteralType = Int

    case float(Float)
    case texture(TextureResource)

    public func hash(into hasher: inout Hasher) {
        switch self {
        case .float(let value): hasher.combine(value)
        case .texture(let texture): hasher.combine(ObjectIdentifier(texture))
        }
    }

    public init(floatLiteral value: Float) {
        self = .float(value)
    }

    public init(integerLiteral value: Int) {
        self = .float(Float(value))
    }
}

/// The types materials' parameters share, as RealityKit's `MaterialParameterTypes`.
public struct MaterialParameterTypes {

    /// Which faces a material leaves out.
    public enum FaceCulling: Hashable, Sendable {
        case none
        case front
        case back
    }

    /// Where a material's textures are taken from: coordinates scaled, then turned
    /// anticlockwise, then moved.
    public struct TextureCoordinateTransform: Hashable, Sendable {
        public var offset: SIMD2<Float>
        public var scale: SIMD2<Float>
        /// In radians.
        public var rotation: Float

        public init(offset: SIMD2<Float> = .init(), scale: SIMD2<Float> = .init(1, 1), rotation: Float = 0) {
            self.offset = offset
            self.scale = scale
            self.rotation = rotation
        }

        /// Scale, then rotation, then translation.
        var matrix: Matrix4x4 {
            let c = Elementary.cos(rotation), s = Elementary.sin(rotation)
            return Matrix4x4(SIMD4(c * scale.x, s * scale.x, 0, 0), SIMD4(-s * scale.y, c * scale.y, 0, 0),
                             SIMD4(0, 0, 1, 0), SIMD4(offset.x, offset.y, 0, 1))
        }
    }

    /// Whether triangles are filled or only their edges drawn.
    public enum TriangleFillMode: Hashable, Sendable {
        case fill
        case lines
    }

    /// How a translucent surface joins what's behind it.
    public enum BlendMode: Hashable, Sendable {
        case alpha
        case add
    }
}

public typealias MaterialFaceCulling = MaterialParameterTypes.FaceCulling

public typealias MaterialBlending = PhysicallyBasedMaterial.Blending

/// What every material here says of how its triangles are drawn.
struct MaterialDrawing {
    var faceCulling = MaterialParameterTypes.FaceCulling.back
    var triangleFillMode = MaterialParameterTypes.TriangleFillMode.fill
    var readsDepth = true
    var writesDepth = true
    var blendMode: MaterialParameterTypes.BlendMode?

    func apply(to descriptor: inout MaterialDescriptor) {
        switch faceCulling {
        case .none: descriptor.isDoubleSided = true
        case .back: descriptor.cullMode = .back
        case .front: descriptor.cullMode = .front
        }
        descriptor.isWireframe = triangleFillMode == .lines
        descriptor.readsFromDepthBuffer = readsDepth
        descriptor.writesToDepthBuffer = writesDepth
        if blendMode == .add { descriptor.blendMode = .add }
    }
}

extension MaterialDescriptor {

    /// Sets how it blends with what's behind it.
    mutating func apply(blending: MaterialBlending, opacityThreshold: Float?) {
        switch blending {
        case .opaque:
            alphaMode = opacityThreshold.map { .mask(cutoff: $0) } ?? .opaque
        case .transparent(let opacity):
            alphaMode = .blend
            transparency = opacity.scale
        }
    }
}

// MARK: - Materials

/// A lit material with a colour, roughness and metalness, as RealityKit's `SimpleMaterial`.
public struct SimpleMaterial: DescribedMaterial {

    public typealias BaseColor = PhysicallyBasedMaterial.BaseColor
    public typealias Texture = PhysicallyBasedMaterial.Texture
    public typealias FaceCulling = MaterialParameterTypes.FaceCulling
    public typealias TriangleFillMode = MaterialParameterTypes.TriangleFillMode

    public var color: PhysicallyBasedMaterial.BaseColor
    public var roughness: PhysicallyBasedMaterial.Roughness
    public var metallic: PhysicallyBasedMaterial.Metallic
    public var faceCulling: FaceCulling = .back

    /// Whether triangles are filled or drawn as their edges.
    public var triangleFillMode: TriangleFillMode = .fill

    /// Whether it's hidden by what's in front of it.
    public var readsDepth = true

    /// Whether it hides what's behind it.
    public var writesDepth = true

    /// White and matte, where one made with a colour is polished unless it's told otherwise, as in RealityKit.
    public init() {
        color = PhysicallyBasedMaterial.BaseColor(tint: .white)
        roughness = 1.0
        metallic = 0.0
    }

    public init(color: Material.Color, roughness: PhysicallyBasedMaterial.Roughness = 0.0, isMetallic: Bool) {
        self.color = PhysicallyBasedMaterial.BaseColor(tint: color)
        self.roughness = roughness
        self.metallic = PhysicallyBasedMaterial.Metallic(floatLiteral: isMetallic ? 1 : 0)
    }

    var descriptor: MaterialDescriptor {
        var pbr = PhysicallyBasedMaterial()
        pbr.baseColor = color
        pbr.roughness = roughness
        pbr.metallic = metallic
        pbr.faceCulling = faceCulling
        pbr.triangleFillMode = triangleFillMode
        pbr.readsDepth = readsDepth
        pbr.writesDepth = writesDepth
        if color.tint.srgbRGBA.w < 1 { pbr.blending = .transparent(opacity: 1.0) }
        return pbr.descriptor
    }
}

/// A material lights don't change, as RealityKit's `UnlitMaterial`.
public struct UnlitMaterial: DescribedMaterial {

    public typealias BaseColor = PhysicallyBasedMaterial.BaseColor
    public typealias Blending = PhysicallyBasedMaterial.Blending
    public typealias Texture = PhysicallyBasedMaterial.Texture
    public typealias FaceCulling = MaterialParameterTypes.FaceCulling
    public typealias TextureCoordinateTransform = MaterialParameterTypes.TextureCoordinateTransform
    public typealias TriangleFillMode = MaterialParameterTypes.TriangleFillMode

    /// How a material is drawn, made once for any number of them.
    public final class Program: Hashable, Sendable {

        /// Whether they draw the same.
        public static func == (lhs: Program, rhs: Program) -> Bool { lhs.descriptor == rhs.descriptor }

        public func hash(into hasher: inout Hasher) { hasher.combine(descriptor) }

        public struct Descriptor: Hashable, Sendable {
            /// Whether a view's tone curve applies to it. If not, it's shown as its colour is.
            public var applyPostProcessToneMap = true
            public var blendMode: MaterialParameterTypes.BlendMode?

            public init() {}
        }

        public let descriptor: Descriptor

        public init(descriptor: Descriptor) async {
            self.descriptor = descriptor
        }

        init(_ descriptor: Descriptor) {
            self.descriptor = descriptor
        }
    }

    public var program = Program(Program.Descriptor())
    public var color: PhysicallyBasedMaterial.BaseColor
    public var blending: Blending = .opaque
    public var opacityThreshold: Float?
    public var faceCulling: FaceCulling = .back
    public var triangleFillMode: TriangleFillMode = .fill
    public var readsDepth = true
    public var writesDepth = true

    /// Where its textures are taken from.
    public var textureCoordinateTransform = TextureCoordinateTransform()

    /// Where textures laid out by a mesh's second coordinates are taken from.
    public var secondaryTextureCoordinateTransform = TextureCoordinateTransform()

    public init() {
        color = PhysicallyBasedMaterial.BaseColor(tint: .white)
    }

    public init(applyPostProcessToneMap: Bool) {
        self.init()
        var descriptor = Program.Descriptor()
        descriptor.applyPostProcessToneMap = applyPostProcessToneMap
        program = Program(descriptor)
    }

    public init(program: Program) {
        self.init()
        self.program = program
    }

    public init(color: Material.Color) {
        self.color = PhysicallyBasedMaterial.BaseColor(tint: color)
        if color.srgbRGBA.w < 1 { blending = .transparent(opacity: 1.0) }
    }

    public init(color: Material.Color, applyPostProcessToneMap: Bool) {
        self.init(applyPostProcessToneMap: applyPostProcessToneMap)
        self.color = PhysicallyBasedMaterial.BaseColor(tint: color)
        if color.srgbRGBA.w < 1 { blending = .transparent(opacity: 1.0) }
    }

    public init(texture: TextureResource) {
        color = PhysicallyBasedMaterial.BaseColor(tint: .white, texture: MaterialParameters.Texture(texture))
    }

    var descriptor: MaterialDescriptor {
        var descriptor = MaterialDescriptor(lightingModel: .unlit, diffuse: color.property(placedBy: textureCoordinateTransform, secondaryTextureCoordinateTransform))
        descriptor.isToneMapped = program.descriptor.applyPostProcessToneMap
        if color.texture != nil { descriptor.diffuseFactor = color.tint.linearRGBA }
        MaterialDrawing(faceCulling: faceCulling, triangleFillMode: triangleFillMode, readsDepth: readsDepth,
                        writesDepth: writesDepth, blendMode: program.descriptor.blendMode).apply(to: &descriptor)
        descriptor.apply(blending: blending, opacityThreshold: opacityThreshold)
        return descriptor
    }
}

/// A metallic-roughness material, as RealityKit's `PhysicallyBasedMaterial`, with its clear layer, sheen, anisotropy,
/// bent normals and light beneath the surface.
public struct PhysicallyBasedMaterial: DescribedMaterial {

    public typealias Texture = MaterialParameters.Texture
    public typealias FaceCulling = MaterialParameterTypes.FaceCulling
    public typealias TextureCoordinateTransform = MaterialParameterTypes.TextureCoordinateTransform
    public typealias TriangleFillMode = MaterialParameterTypes.TriangleFillMode

    /// How a material is drawn, made once for any number of them.
    public final class Program: Hashable, Sendable {

        /// Whether they draw the same.
        public static func == (lhs: Program, rhs: Program) -> Bool { lhs.descriptor == rhs.descriptor }

        public func hash(into hasher: inout Hasher) { hasher.combine(descriptor) }

        public struct Descriptor: Hashable, Sendable {
            public var blendMode: MaterialParameterTypes.BlendMode?

            public init() {}
        }

        public let descriptor: Descriptor

        public init(descriptor: Descriptor) async {
            self.descriptor = descriptor
        }

        init(_ descriptor: Descriptor) {
            self.descriptor = descriptor
        }
    }

    /// Whether, and how much, what's behind it shows through.
    public enum Blending: Hashable {
        case opaque
        case transparent(opacity: Opacity)

        /// Another material's, which is the same here.
        public init(blending value: Blending) {
            self = value
        }
    }

    /// The surface's own colour.
    public struct BaseColor {
        public static let textureSemantic = TextureResource.Semantic.color
        public var tint: Material.Color
        public var texture: Texture?

        public init(tint: Material.Color = .white, texture: Texture? = nil) {
            self.tint = tint
            self.texture = texture
        }

        func property(placedBy transform: TextureCoordinateTransform, _ secondary: TextureCoordinateTransform = .init()) -> MaterialProperty {
            guard let texture else { return .color(tint.linearRGBA) }
            var property = texture.property(placedBy: transform, secondary)
            property.hasTranslucentImage = !texture.resource.isOpaque
            return property
        }

        /// Another material's, which is the same here.
        public init(_ value: BaseColor) {
            self = value
        }
    }

    /// How much the surface is metal, 0 to 1. With a texture, its blue channel times the scale.
    public struct Metallic: ExpressibleByFloatLiteral {
        public typealias FloatLiteralType = Float
        public static let textureSemantic = TextureResource.Semantic.scalar
        public var scale: Float
        public var texture: Texture?

        public init(floatLiteral value: Float) {
            scale = value
        }

        public init(scale: Float = 1, texture: Texture? = nil) {
            self.scale = scale
            self.texture = texture
        }

        /// Another material's, which is the same here.
        public init(_ value: Metallic) {
            self = value
        }
    }

    /// How rough the surface is, 0 to 1. With a texture, its green channel times the scale.
    public struct Roughness: ExpressibleByFloatLiteral {
        public typealias FloatLiteralType = Float
        public static let textureSemantic = TextureResource.Semantic.scalar
        public var scale: Float
        public var texture: Texture?

        public init(floatLiteral value: Float) {
            scale = value
        }

        public init(scale: Float = 1, texture: Texture? = nil) {
            self.scale = scale
            self.texture = texture
        }

        /// Another material's, which is the same here.
        public init(_ value: Roughness) {
            self = value
        }
    }

    /// Light the surface gives of its own.
    public struct EmissiveColor {
        public static let textureSemantic = TextureResource.Semantic.hdrColor
        public var color: Material.Color
        public var texture: Texture?

        public init(color: Material.Color = .black, texture: Texture? = nil) {
            self.color = color
            self.texture = texture
        }

        /// Another material's, which is the same here.
        public init(_ value: EmissiveColor) {
            self = value
        }
    }

    /// Which way the surface faces, in its tangents' space.
    public struct Normal {
        public static let textureSemantic = TextureResource.Semantic.normal
        public var texture: Texture?

        public init(texture: Texture? = nil) {
            self.texture = texture
        }

        /// Another material's, which is the same here.
        public init(_ value: Normal) {
            self = value
        }
    }

    /// How much of the light around reaches the surface.
    public struct AmbientOcclusion {
        public static let textureSemantic = TextureResource.Semantic.scalar
        public var texture: Texture?

        public init(texture: Texture? = nil) {
            self.texture = texture
        }

        /// Another material's, which is the same here.
        public init(_ value: AmbientOcclusion) {
            self = value
        }
    }

    /// How much of what's behind it the surface hides, 0 to 1. With a texture, its red channel times the scale.
    public struct Opacity: Hashable, ExpressibleByFloatLiteral {
        public typealias FloatLiteralType = Float
        public static let textureSemantic = TextureResource.Semantic.scalar
        public var scale: Float
        public var texture: Texture?

        public func hash(into hasher: inout Hasher) {
            hasher.combine(scale)
            texture?.hash(into: &hasher)
        }

        public init(floatLiteral value: Float) {
            scale = value
        }

        public init(scale: Float = 1, texture: Texture? = nil) {
            self.scale = scale
            self.texture = texture
        }

        /// Another material's, which is the same here.
        public init(_ value: Opacity) {
            self = value
        }
    }

    /// A clear layer over the surface, as lacquer, 0 to 1.
    public struct Clearcoat: ExpressibleByFloatLiteral {
        public typealias FloatLiteralType = Float
        public static let textureSemantic = TextureResource.Semantic.scalar
        public var scale: Float
        public var texture: Texture?

        public init(floatLiteral value: Float) {
            scale = value
        }

        public init(scale: Float = 1, texture: Texture? = nil) {
            self.scale = scale
            self.texture = texture
        }

        /// Another material's, which is the same here.
        public init(_ value: Clearcoat) {
            self = value
        }
    }

    /// How rough the clear layer is, 0 to 1.
    public struct ClearcoatRoughness: ExpressibleByFloatLiteral {
        public typealias FloatLiteralType = Float
        public static let textureSemantic = TextureResource.Semantic.scalar
        public var scale: Float
        public var texture: Texture?

        public init(floatLiteral value: Float) {
            scale = value
        }

        public init(scale: Float = 1, texture: Texture? = nil) {
            self.scale = scale
            self.texture = texture
        }

        /// Another material's, which is the same here.
        public init(_ value: ClearcoatRoughness) {
            self = value
        }
    }

    /// Which way the clear layer faces.
    public struct ClearcoatNormal {
        public static let textureSemantic = TextureResource.Semantic.normal
        public var texture: Texture?

        public init(texture: Texture? = nil) {
            self.texture = texture
        }

        /// Another material's, which is the same here.
        public init(_ value: ClearcoatNormal) {
            self = value
        }
    }

    /// How strongly a surface that isn't metal reflects, 0 to 1.
    public struct Specular: ExpressibleByFloatLiteral {
        public typealias FloatLiteralType = Float
        public static let textureSemantic = TextureResource.Semantic.scalar
        public var scale: Float
        public var texture: Texture?

        public init(floatLiteral value: Float) {
            scale = value
        }

        public init(scale: Float = 1, texture: Texture? = nil) {
            self.scale = scale
            self.texture = texture
        }

        /// Another material's, which is the same here.
        public init(_ value: Specular) {
            self = value
        }
    }

    /// The colour of the soft shine of cloth, seen across it.
    public struct SheenColor {
        public static let textureSemantic = TextureResource.Semantic.color
        public var tint: Material.Color
        public var texture: Texture?

        public init(tint: Material.Color = .white, texture: Texture? = nil) {
            self.tint = tint
            self.texture = texture
        }
    }

    /// How much highlights stretch one way, as on brushed metal, 0 to 1.
    public struct AnisotropyLevel: ExpressibleByFloatLiteral {
        public typealias FloatLiteralType = Float
        public static let textureSemantic = TextureResource.Semantic.scalar
        public var scale: Float
        public var texture: Texture?

        public init(floatLiteral value: Float) {
            scale = value
        }

        public init(scale: Float = 1, texture: Texture? = nil) {
            self.scale = scale
            self.texture = texture
        }
    }

    /// Which way they stretch, 0 to 1 for a whole turn.
    public struct AnisotropyAngle: ExpressibleByFloatLiteral {
        public typealias FloatLiteralType = Float
        public static let textureSemantic = TextureResource.Semantic.scalar
        public var scale: Float
        public var texture: Texture?

        public init(floatLiteral value: Float) {
            scale = value
        }

        public init(scale: Float = 1, texture: Texture? = nil) {
            self.scale = scale
            self.texture = texture
        }
    }

    /// Which way most of the light around reaches the surface from.
    public struct BentNormal {
        public static let textureSemantic = TextureResource.Semantic.normal
        public static let textureKey = "textureBentNormal"
        public var texture: Texture?

        public init(texture: Texture? = nil) {
            self.texture = texture
        }
    }

    /// How much light goes beneath the surface, 0 to 1.
    public struct SubsurfaceWeight: ExpressibleByFloatLiteral {
        public typealias FloatLiteralType = Float
        public static let textureSemantic = TextureResource.Semantic.scalar
        public static let scaleKey = "subsurfaceWeight"
        public static let textureKey = "textureSubsurfaceWeight"
        public var scale: Float
        public var texture: Texture?

        public init(floatLiteral value: Float) {
            scale = value
        }

        public init(scale: Float = 1, texture: Texture? = nil) {
            self.scale = scale
            self.texture = texture
        }
    }

    /// The colour light comes out from beneath the surface.
    public struct SubsurfaceColor {
        public static let textureSemantic = TextureResource.Semantic.color
        public static let colorKey = "subsurfaceColor"
        public static let textureKey = "textureSubsurfaceColor"
        public var color: RealityCGColor
        public var texture: Texture?

        public init(color: RealityCGColor = .init(red: 1, green: 1, blue: 1, alpha: 1), texture: Texture? = nil) {
            self.color = color
            self.texture = texture
        }
    }

    /// How far light goes beneath the surface.
    public struct SubsurfaceRadius: ExpressibleByFloatLiteral {
        public typealias FloatLiteralType = Float
        public static let textureSemantic = TextureResource.Semantic.scalar
        public static let scaleKey = "subsurfaceRadius"
        public static let textureKey = "textureSubsurfaceRadius"
        public var scale: Float
        public var texture: Texture?

        public init(floatLiteral value: Float) {
            scale = value
        }

        public init(scale: Float = 1, texture: Texture? = nil) {
            self.scale = scale
            self.texture = texture
        }
    }

    /// How far each of red, green and blue goes.
    public struct SubsurfaceRadiusScale {
        public static let textureSemantic = TextureResource.Semantic.color
        public static let colorKey = "subsurfaceRadiusScale"
        public static let textureKey = "textureSubsurfaceRadiusScale"
        public var color: RealityCGColor
        public var texture: Texture?

        public init(color: RealityCGColor = .init(red: 1, green: 1, blue: 1, alpha: 1), texture: Texture? = nil) {
            self.color = color
            self.texture = texture
        }
    }

    /// How far forward light scatters beneath the surface, -1 to 1.
    public struct SubsurfaceScatterAnisotropy: ExpressibleByFloatLiteral {
        public typealias FloatLiteralType = Float
        public static let textureSemantic = TextureResource.Semantic.scalar
        public static let scaleKey = "subsurfaceScatterAnisotropy"
        public static let textureKey = "textureSubsurfaceScatterAnisotropy"
        public var scale: Float
        public var texture: Texture?

        public init(floatLiteral value: Float) {
            scale = value
        }

        public init(texture: Texture? = nil) {
            scale = 0
            self.texture = texture
        }
    }

    public var program = Program(Program.Descriptor())

    public var baseColor = BaseColor()
    public var metallic: Metallic = 0.0
    public var roughness: Roughness = 1.0
    public var emissiveColor = EmissiveColor()
    public var emissiveIntensity: Float = 1
    public var normal = Normal()
    public var ambientOcclusion = AmbientOcclusion()
    public var blending: Blending = .opaque
    public var opacityThreshold: Float?
    public var faceCulling: FaceCulling = .back

    /// Whether triangles are filled or drawn as their edges.
    public var triangleFillMode: TriangleFillMode = .fill

    /// Whether it's hidden by what's in front of it.
    public var readsDepth = true

    /// Whether it hides what's behind it.
    public var writesDepth = true

    /// Where its textures are taken from.
    public var textureCoordinateTransform = TextureCoordinateTransform()

    public var clearcoat: Clearcoat = 0.0
    public var clearcoatRoughness: ClearcoatRoughness = 0.01

    /// Where textures laid out by a mesh's second coordinates are taken from.
    public var secondaryTextureCoordinateTransform = TextureCoordinateTransform()
    public var clearcoatNormal = ClearcoatNormal()
    public var specular: Specular = 0.5
    public var sheen: SheenColor?
    public var anisotropyLevel: AnisotropyLevel = 0.0
    public var anisotropyAngle: AnisotropyAngle = 0.0

    // Kept, not drawn.
    public var bentNormal = BentNormal()
    public var enableSpecularOcclusion = false
    public var subsurfaceWeight: SubsurfaceWeight = 0.0
    public var subsurfaceColor = SubsurfaceColor(color: .init(red: 0.8, green: 0.8, blue: 0.8, alpha: 1))
    public var subsurfaceRadius: SubsurfaceRadius = 1.0
    /// How far each color goes, beside the others. Until it's set, it's white, but red goes twice as far as green and four
    /// times as far as blue, as RealityKit draws it.
    public var subsurfaceRadiusScale: SubsurfaceRadiusScale {
        get { ownSubsurfaceRadiusScale ?? SubsurfaceRadiusScale() }
        set { ownSubsurfaceRadiusScale = newValue }
    }
    private var ownSubsurfaceRadiusScale: SubsurfaceRadiusScale?
    public var subsurfaceScatterAnisotropy: SubsurfaceScatterAnisotropy = 0.0

    public init() {}

    public init(program: Program) {
        self.program = program
    }

    var descriptor: MaterialDescriptor {
        func drawn(_ texture: Texture) -> MaterialProperty {
            texture.property(placedBy: textureCoordinateTransform, secondaryTextureCoordinateTransform)
        }
        var descriptor = MaterialDescriptor(lightingModel: .physicallyBased,
                                            diffuse: baseColor.property(placedBy: textureCoordinateTransform, secondaryTextureCoordinateTransform))
        var layers = SurfaceLayers()
        layers.specular = specular.scale
        layers.anisotropy = min(max(anisotropyLevel.scale, -1), 1)
        layers.anisotropyAngle = anisotropyAngle.scale
        if let texture = anisotropyLevel.texture { layers.anisotropyTexture = drawn(texture) }
        if let texture = anisotropyAngle.texture { layers.anisotropyAngleTexture = drawn(texture) }
        if let texture = bentNormal.texture { layers.bentNormalTexture = drawn(texture) }
        layers.occludesReflections = enableSpecularOcclusion
        layers.subsurface = min(max(subsurfaceWeight.scale, 0), 1)
        if layers.subsurface > 0 {
            layers.subsurfaceColor = subsurfaceColor.color.linearComponents.xyz
            layers.subsurfaceRadius = max(subsurfaceRadius.scale, 0)
            layers.subsurfaceRadiusScale = ownSubsurfaceRadiusScale?.color.linearComponents.xyz
                ?? SIMD3(1.1125, 0.4790, 0.2157) // 1, 0.5 and 0.25 of Display P3's primaries
            layers.subsurfaceAnisotropy = min(max(subsurfaceScatterAnisotropy.scale, -1), 1)
            if let texture = subsurfaceWeight.texture { layers.subsurfaceTexture = drawn(texture) }
            if let texture = subsurfaceColor.texture { layers.subsurfaceColorTexture = drawn(texture) }
            if let texture = subsurfaceRadius.texture { layers.subsurfaceRadiusTexture = drawn(texture) }
            if let texture = subsurfaceRadiusScale.texture { layers.subsurfaceRadiusScaleTexture = drawn(texture) }
            if let texture = subsurfaceScatterAnisotropy.texture { layers.subsurfaceAnisotropyTexture = drawn(texture) }
        }
        if let sheen { layers.sheen = sheen.tint.linearRGBA.xyz }
        if let texture = specular.texture { layers.specularTexture = drawn(texture) }
        if let texture = sheen?.texture { layers.sheenTexture = drawn(texture) }
        if let texture = clearcoat.texture { layers.clearcoatTexture = drawn(texture) }
        if let texture = clearcoatRoughness.texture { layers.clearcoatRoughnessTexture = drawn(texture) }
        if let texture = clearcoatNormal.texture { layers.clearcoatNormalTexture = drawn(texture) }
        if case .transparent(let opacity) = blending, let texture = opacity.texture { layers.opacityTexture = drawn(texture) }
        descriptor.layers = layers
        if baseColor.texture != nil { descriptor.diffuseFactor = baseColor.tint.linearRGBA }
        descriptor.metalness = metallic.texture.map(drawn) ?? .scalar(metallic.scale)
        descriptor.metalnessFactor = metallic.texture == nil ? 1 : metallic.scale
        descriptor.roughness = roughness.texture.map(drawn) ?? .scalar(roughness.scale)
        descriptor.roughnessFactor = roughness.texture == nil ? 1 : roughness.scale
        let emissive = emissiveColor.color.linearRGBA.xyz * emissiveIntensity
        if let texture = emissiveColor.texture {
            descriptor.emission = drawn(texture)
            descriptor.emissionFactor = emissive
        } else {
            descriptor.emission = .color(SIMD4(emissive, 1))
        }
        if let texture = normal.texture { descriptor.normal = drawn(texture) }
        if let texture = ambientOcclusion.texture { descriptor.ambientOcclusion = drawn(texture) }
        descriptor.clearcoat = min(max(clearcoat.scale, 0), 1)
        descriptor.clearcoatRoughness = min(max(clearcoatRoughness.scale, 0), 1)
        MaterialDrawing(faceCulling: faceCulling, triangleFillMode: triangleFillMode, readsDepth: readsDepth,
                        writesDepth: writesDepth, blendMode: program.descriptor.blendMode).apply(to: &descriptor)
        descriptor.apply(blending: blending, opacityThreshold: opacityThreshold)
        return descriptor
    }
}

/// A material that draws nothing and hides what's behind it, as RealityKit's `OcclusionMaterial`: the view's
/// background shows through it. It writes depth, not colour, before anything else is drawn. Without AR there are no
/// shadows to receive, so `receivesDynamicLighting` is kept but not used.
public struct OcclusionMaterial: DescribedMaterial, @unchecked Sendable {

    public var receivesDynamicLighting: Bool

    public init() {
        self.init(receivesDynamicLighting: false)
    }

    public init(receivesDynamicLighting: Bool) {
        self.receivesDynamicLighting = receivesDynamicLighting
    }

    public typealias FaceCulling = MaterialParameterTypes.FaceCulling

    public var faceCulling: FaceCulling = .back

    /// Whether what's in front of it keeps it from hiding what's behind.
    public var readsDepth = true

    var descriptor: MaterialDescriptor {
        var descriptor = MaterialDescriptor.unlit(color: SIMD4(0, 0, 0, 1))
        MaterialDrawing(faceCulling: faceCulling, readsDepth: readsDepth).apply(to: &descriptor)
        descriptor.writesToColorBuffer = false
        return descriptor
    }
}
