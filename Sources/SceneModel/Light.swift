import SceneCore

/// `MDLLightType`.
public enum LightType: UInt, Hashable, Sendable {
    case unknown = 0, ambient, directional, spot, point, linear, discArea, rectangularArea, superElliptical,
         photometric, probe, environment
}

/// A light (`MDLLight`).
open class ModelLight: ModelObject {
    public var lightType: LightType = .unknown
    /// The name of the color space of its colors.
    public var colorSpace = "kCGColorSpaceSRGB"

    public override init(name: String = "") {
        super.init(name: name)
    }

    /// The light arriving at `point`, as sRGB red, green, blue and alpha. Model I/O's base light gives 0.7 gray
    /// everywhere, and so does this; the plan's light probe work (Phase 6) gives lights their own.
    open func irradiance(at point: SIMD3<Float>) -> SIMD4<Float> {
        SIMD4(0.7, 0.7, 0.7, 1)
    }
}

/// A light described in photometric terms (`MDLPhysicallyPlausibleLight`): by default a 1000-lumen spot of
/// 6500 K light, with Model I/O's cone and attenuation.
open class PhysicallyPlausibleLight: ModelLight {
    /// sRGB red, green, blue and alpha.
    public var color: SIMD4<Float> = PhysicallyPlausibleLight.color(temperature: 6500)
    public var lumens: Float = 1000
    /// In degrees.
    public var innerConeAngle: Float = 22.5
    public var outerConeAngle: Float = 45
    public var attenuationStartDistance: Float = 1
    public var attenuationEndDistance: Float = 200

    public override init(name: String = "") {
        super.init(name: name)
        lightType = .spot
    }

    /// Sets the color to a black body's at `kelvin` (`setColorByTemperature:`).
    public func setColor(temperature kelvin: Float) {
        color = Self.color(temperature: kelvin)
    }

    /// A black body's color at `kelvin`, in sRGB scaled so its largest component is 1.
    ///
    /// Model I/O's method isn't documented. This takes the Planckian locus from Kim et al.'s cubic spline
    /// approximation (2002), converts it to linear sRGB and encodes it; from 2,000 K to 40,000 K it is within 0.015
    /// of Model I/O's components. Below the approximation's 1,667 K floor the temperature is clamped, and there
    /// Model I/O's reds are deeper.
    public static func color(temperature kelvin: Float) -> SIMD4<Float> {
        let t = Double(Swift.max(kelvin, 1667))
        let x: Double = t <= 4000
            ? -0.266_123_9e9 / (t * t * t) - 0.234_358_9e6 / (t * t) + 0.877_695_6e3 / t + 0.179_910
            : -3.025_846_9e9 / (t * t * t) + 2.107_037_9e6 / (t * t) + 0.222_634_7e3 / t + 0.240_390
        let y: Double
        if t <= 2222 {
            y = -1.106_381_4 * x * x * x - 1.348_110_20 * x * x + 2.185_558_32 * x - 0.202_196_83
        } else if t <= 4000 {
            y = -0.954_947_6 * x * x * x - 1.374_185_93 * x * x + 2.091_370_15 * x - 0.167_488_67
        } else {
            y = 3.081_758_0 * x * x * x - 5.873_386_70 * x * x + 3.751_129_97 * x - 0.370_014_83
        }
        let (bigX, bigY, bigZ) = (x / y, 1.0, (1 - x - y) / y)
        var rgb = SIMD3<Double>(3.2406 * bigX - 1.5372 * bigY - 0.4986 * bigZ,
                                -0.9689 * bigX + 1.8758 * bigY + 0.0415 * bigZ,
                                0.0557 * bigX - 0.2040 * bigY + 1.0570 * bigZ)
        rgb = pointwiseMax(rgb, .zero)
        rgb /= Swift.max(rgb.max(), .leastNonzeroMagnitude)
        func encode(_ c: Double) -> Float {
            Float(c <= 0.003_130_8 ? 12.92 * c : 1.055 * Elementary.pow(c, 1 / 2.4) - 0.055)
        }
        return SIMD4(encode(rgb.x), encode(rgb.y), encode(rgb.z), 1)
    }
}

/// A light from an area (`MDLAreaLight`): by default a super-ellipse with every dimension zero.
open class AreaLight: PhysicallyPlausibleLight {
    public var areaRadius: Float = 0
    public var superEllipticPower = SIMD2<Float>(0, 0)
    public var aspect: Float = 0

    public override init(name: String = "") {
        super.init(name: name)
        lightType = .superElliptical
    }
}
