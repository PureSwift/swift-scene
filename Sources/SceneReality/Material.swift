import Foundation
import SceneCore
#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

/// How a model's surface looks, as RealityKit's `Material`.
public protocol Material {}

/// A material swift-scene can draw: it gives the descriptor every backend reads.
protocol DescribedMaterial: Material {
    var descriptor: MaterialDescriptor { get }
}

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

// MARK: - Parameters

/// Values a material reads, as RealityKit's `MaterialParameters`.
public enum MaterialParameters {

    /// A texture, and how it's sampled.
    public struct Texture {
        public var resource: TextureResource

        public init(_ resource: TextureResource) {
            self.resource = resource
        }
    }
}

/// How a material covers what's behind it, as RealityKit's blending.
public enum MaterialBlending {
    case opaque
    /// Over what's behind, by an opacity.
    case transparent(opacity: Float)
}

/// Which faces a material draws, as RealityKit's `MaterialFaceCulling`.
public enum MaterialFaceCulling: Sendable {
    case none
    case back
    case front
}

extension MaterialDescriptor {

    /// Sets the culling and blending a RealityKit material asks for.
    mutating func apply(faceCulling: MaterialFaceCulling, blending: MaterialBlending, opacityThreshold: Float?) {
        switch faceCulling {
        case .none: isDoubleSided = true
        case .back: cullMode = .back
        case .front: cullMode = .front
        }
        switch blending {
        case .opaque:
            alphaMode = opacityThreshold.map { .mask(cutoff: $0) } ?? .opaque
        case .transparent(let opacity):
            alphaMode = .blend
            transparency = opacity
        }
    }
}

// MARK: - Materials

/// A material with a colour, a roughness and metal or not, as RealityKit's `SimpleMaterial`.
public struct SimpleMaterial: DescribedMaterial {

    public var color: PhysicallyBasedMaterial.BaseColor
    public var roughness: PhysicallyBasedMaterial.Roughness
    public var metallic: PhysicallyBasedMaterial.Metallic
    public var faceCulling: MaterialFaceCulling = .back

    public init() {
        color = PhysicallyBasedMaterial.BaseColor(tint: .white)
        roughness = 0.0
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
        if color.tint.srgbRGBA.w < 1 { pbr.blending = .transparent(opacity: 1) }
        return pbr.descriptor
    }
}

/// A material that isn't lit: a colour or a texture as it is, as RealityKit's `UnlitMaterial`.
public struct UnlitMaterial: DescribedMaterial {

    public var color: PhysicallyBasedMaterial.BaseColor
    public var blending: MaterialBlending = .opaque
    public var opacityThreshold: Float?
    public var faceCulling: MaterialFaceCulling = .back

    public init() {
        color = PhysicallyBasedMaterial.BaseColor(tint: .white)
    }

    public init(color: Material.Color) {
        self.color = PhysicallyBasedMaterial.BaseColor(tint: color)
        if color.srgbRGBA.w < 1 { blending = .transparent(opacity: 1) }
    }

    public init(texture: TextureResource) {
        color = PhysicallyBasedMaterial.BaseColor(tint: .white, texture: MaterialParameters.Texture(texture))
    }

    var descriptor: MaterialDescriptor {
        var descriptor = MaterialDescriptor(lightingModel: .unlit, diffuse: color.property)
        descriptor.apply(faceCulling: faceCulling, blending: blending, opacityThreshold: opacityThreshold)
        return descriptor
    }
}

/// A metallic-roughness material, as RealityKit's `PhysicallyBasedMaterial`, with its clear layer. Specular, sheen and
/// anisotropy are kept, not drawn.
public struct PhysicallyBasedMaterial: DescribedMaterial {

    public struct BaseColor {
        public var tint: Material.Color
        public var texture: MaterialParameters.Texture?

        public init(tint: Material.Color = .white, texture: MaterialParameters.Texture? = nil) {
            self.tint = tint
            self.texture = texture
        }

        /// The texture tinted, or the colour.
        var property: MaterialProperty {
            guard let texture else { return .color(tint.linearRGBA) }
            var property = MaterialProperty.texture(.image(texture.resource.image))
            property.hasTranslucentImage = !texture.resource.isOpaque
            return property
        }
    }

    public struct Metallic: ExpressibleByFloatLiteral {
        public var scale: Float
        public var texture: MaterialParameters.Texture?

        public init(floatLiteral value: Float) {
            scale = value
        }

        public init(scale: Float = 1, texture: MaterialParameters.Texture? = nil) {
            self.scale = scale
            self.texture = texture
        }
    }

    public struct Roughness: ExpressibleByFloatLiteral {
        public var scale: Float
        public var texture: MaterialParameters.Texture?

        public init(floatLiteral value: Float) {
            scale = value
        }

        public init(scale: Float = 1, texture: MaterialParameters.Texture? = nil) {
            self.scale = scale
            self.texture = texture
        }
    }

    public struct EmissiveColor {
        public var color: Material.Color
        public var texture: MaterialParameters.Texture?

        public init(color: Material.Color = .black, texture: MaterialParameters.Texture? = nil) {
            self.color = color
            self.texture = texture
        }
    }

    public struct Normal {
        public var texture: MaterialParameters.Texture?

        public init(texture: MaterialParameters.Texture? = nil) {
            self.texture = texture
        }
    }

    public struct AmbientOcclusion {
        public var texture: MaterialParameters.Texture?

        public init(texture: MaterialParameters.Texture? = nil) {
            self.texture = texture
        }
    }

    public struct Opacity: ExpressibleByFloatLiteral {
        public var scale: Float
        public var texture: MaterialParameters.Texture?

        public init(floatLiteral value: Float) {
            scale = value
        }

        public init(scale: Float = 1, texture: MaterialParameters.Texture? = nil) {
            self.scale = scale
            self.texture = texture
        }
    }

    public struct Clearcoat: ExpressibleByFloatLiteral {
        public var scale: Float

        public init(floatLiteral value: Float) {
            scale = value
        }

        public init(scale: Float = 1) {
            self.scale = scale
        }
    }

    public var baseColor = BaseColor()
    public var metallic: Metallic = 0.0
    public var roughness: Roughness = 1.0
    public var emissiveColor = EmissiveColor()
    /// How strongly the emissive colour glows.
    public var emissiveIntensity: Float = 1
    public var normal = Normal()
    public var ambientOcclusion = AmbientOcclusion()
    public var blending: MaterialBlending = .opaque
    public var opacityThreshold: Float?
    public var faceCulling: MaterialFaceCulling = .back

    /// A clear layer over the surface, 0 to 1, and how rough it is.
    public var clearcoat: Clearcoat = 0.0
    public var clearcoatRoughness: Clearcoat = 0.0
    // Kept, not drawn.
    public var specular: Clearcoat = 0.0
    public var sheen: EmissiveColor?

    public init() {}

    var descriptor: MaterialDescriptor {
        var descriptor = MaterialDescriptor(lightingModel: .physicallyBased, diffuse: baseColor.property)
        if baseColor.texture != nil { descriptor.diffuseFactor = baseColor.tint.linearRGBA }
        descriptor.metalness = metallic.texture.map { .texture(.image($0.resource.image)) } ?? .scalar(metallic.scale)
        descriptor.metalnessFactor = metallic.texture == nil ? 1 : metallic.scale
        descriptor.roughness = roughness.texture.map { .texture(.image($0.resource.image)) } ?? .scalar(roughness.scale)
        descriptor.roughnessFactor = roughness.texture == nil ? 1 : roughness.scale
        let emissive = emissiveColor.color.linearRGBA.xyz * emissiveIntensity
        if let texture = emissiveColor.texture {
            descriptor.emission = .texture(.image(texture.resource.image))
            descriptor.emissionFactor = emissive
        } else {
            descriptor.emission = .color(SIMD4(emissive, 1))
        }
        if let texture = normal.texture { descriptor.normal = .texture(.image(texture.resource.image)) }
        if let texture = ambientOcclusion.texture {
            descriptor.ambientOcclusion = .texture(.image(texture.resource.image))
        }
        descriptor.clearcoat = min(max(clearcoat.scale, 0), 1)
        descriptor.clearcoatRoughness = min(max(clearcoatRoughness.scale, 0), 1)
        descriptor.apply(faceCulling: faceCulling, blending: blending, opacityThreshold: opacityThreshold)
        return descriptor
    }
}

/// A material that draws nothing and hides what's behind it, as RealityKit's `OcclusionMaterial`: the view's
/// background shows through it. It writes depth, not colour, before anything else is drawn. Without AR there are no
/// shadows to receive, so `receivesDynamicLighting` is kept but not used.
public struct OcclusionMaterial: DescribedMaterial {

    public var receivesDynamicLighting: Bool

    public init(receivesDynamicLighting: Bool = false) {
        self.receivesDynamicLighting = receivesDynamicLighting
    }

    var descriptor: MaterialDescriptor {
        var descriptor = MaterialDescriptor.unlit(color: SIMD4(0, 0, 0, 1))
        descriptor.writesToColorBuffer = false
        return descriptor
    }
}
