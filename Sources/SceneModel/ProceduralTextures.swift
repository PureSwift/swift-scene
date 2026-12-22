#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import SceneCore
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

// Textures Model I/O makes from parameters: checkerboards, color swatches, noise, normal maps and sky cubes. Each
// makes its texels when they're first read, from the top-left, and reports no alpha. Colors are sRGB, red, green,
// blue and alpha from 0 to 1, and become eight-bit channels by truncation, as Model I/O's do.

/// Writes texels of any channel count and encoding.
struct TexelWriter {
    let channelCount: Int
    let encoding: TextureChannelEncoding
    var bytes: [UInt8] = []

    init(channelCount: Int, encoding: TextureChannelEncoding, capacity: Int) {
        self.channelCount = channelCount
        self.encoding = encoding
        bytes.reserveCapacity(capacity * channelCount * encoding.bytesPerChannel)
    }

    /// One texel from channel values from 0 to 1; missing channels are 0, and alpha 1.
    mutating func append(_ value: SIMD4<Float>) {
        for channel in 0..<channelCount {
            let v = channel < 4 ? value[channel] : 0
            switch encoding {
            case .uInt8: bytes.append(Self.unorm(v, 255))
            case .uInt16: append(UInt64(Self.unormWide(v, 65535)), count: 2)
            case .uInt24: append(UInt64(Self.unormWide(v, 16_777_215)), count: 3)
            case .uInt32: append(UInt64(Self.unormWide(v, 4_294_967_295)), count: 4)
            case .float16, .float16SR: append(UInt64(HalfFloat.bits(from: v)), count: 2)
            case .float32: append(UInt64(v.bitPattern), count: 4)
            }
        }
    }

    private mutating func append(_ value: UInt64, count: Int) {
        for byte in 0..<count { bytes.append(UInt8(truncatingIfNeeded: value >> (8 * byte))) }
    }

    static func unorm(_ value: Float, _ scale: Float) -> UInt8 {
        UInt8(max(0, min(scale, (value * scale).isNaN ? 0 : value * scale)))
    }

    static func unormWide(_ value: Float, _ scale: Double) -> UInt32 {
        UInt32(max(0, min(scale, Double(value) * scale)))
    }
}

// MARK: - Checkerboard

/// A checkerboard of `divisions` squares a side (`MDLCheckerboardTexture`). The square at the top-left is `color2`,
/// and a texel at column `x` of a texture `width` wide is in square `x × divisions / width`.
public final class ModelCheckerboardTexture: ModelTexture {
    public var divisions: Float
    public var color1: SIMD4<Float>
    public var color2: SIMD4<Float>

    public init(divisions: Float, name: String, dimensions: SIMD2<Int32>, channelCount: Int,
                channelEncoding: TextureChannelEncoding, color1: SIMD4<Float>, color2: SIMD4<Float>) {
        self.divisions = divisions
        self.color1 = color1
        self.color2 = color2
        super.init(name: name, dimensions: dimensions, channelCount: channelCount, channelEncoding: channelEncoding)
    }

    public override func makeTexels() -> [UInt8]? {
        let width = Int(dimensions.x), height = Int(dimensions.y)
        var writer = TexelWriter(channelCount: channelCount, encoding: channelEncoding ?? .uInt8, capacity: width * height)
        let squares = max(1, Int(divisions))
        for y in 0..<height {
            for x in 0..<width {
                let square = x * squares / width + y * squares / height
                writer.append(square % 2 == 0 ? color2 : color1)
            }
        }
        return writer.bytes
    }
}

// MARK: - Color swatches

/// A gradient from bottom to top (`MDLColorSwatchTexture`): the top row is the end color, and the row `i` rows up
/// from the bottom is `(i + 1) / height` of the way there.
///
/// A gradient between colors interpolates hue, lightness and saturation; one between color temperatures takes each
/// row's black-body color, from Planck's law and the CIE 1931 observer, scaled so its largest channel is 1. Below
/// 1000 K the color is black. Every texel is opaque.
public final class ModelColorSwatchTexture: ModelTexture {
    private let row: (Float) -> SIMD3<Float>

    public init(colorTemperatureGradientFrom from: Float, toColorTemperature to: Float, name: String?,
                textureDimensions: SIMD2<Int32>) {
        row = { fraction in Blackbody.color(kelvin: from + (to - from) * fraction) }
        super.init(name: name ?? "", dimensions: textureDimensions, channelCount: 4, channelEncoding: .uInt8)
    }

    public init(colorGradientFrom from: SIMD4<Float>, to: SIMD4<Float>, name: String?, textureDimensions: SIMD2<Int32>) {
        let a = HLS(rgb: from.xyz), b = HLS(rgb: to.xyz)
        row = { fraction in
            HLS(hue: a.hue + (b.hue - a.hue) * fraction, lightness: a.lightness + (b.lightness - a.lightness) * fraction,
                saturation: a.saturation + (b.saturation - a.saturation) * fraction).rgb
        }
        super.init(name: name ?? "", dimensions: textureDimensions, channelCount: 4, channelEncoding: .uInt8)
    }

    public override func makeTexels() -> [UInt8]? {
        let width = Int(dimensions.x), height = Int(dimensions.y)
        var writer = TexelWriter(channelCount: 4, encoding: .uInt8, capacity: width * height)
        for y in 0..<height {
            let color = row(1 - Float(y) / Float(height))
            for _ in 0..<width { writer.append(SIMD4(color, 1)) }
        }
        return writer.bytes
    }
}

/// Hue (0 to 1), lightness and saturation.
struct HLS {
    var hue: Float, lightness: Float, saturation: Float

    init(hue: Float, lightness: Float, saturation: Float) {
        self.hue = hue
        self.lightness = lightness
        self.saturation = saturation
    }

    init(rgb: SIMD3<Float>) {
        let high = rgb.max(), low = rgb.min()
        lightness = (high + low) / 2
        guard high > low else {
            hue = 0
            saturation = 0
            return
        }
        let range = high - low
        saturation = lightness <= 0.5 ? range / (high + low) : range / (2 - high - low)
        let r = (high - rgb.x) / range, g = (high - rgb.y) / range, b = (high - rgb.z) / range
        var h: Float
        if rgb.x == high { h = b - g } else if rgb.y == high { h = 2 + r - b } else { h = 4 + g - r }
        h /= 6
        hue = h - h.rounded(.down)
    }

    var rgb: SIMD3<Float> {
        guard saturation != 0 else { return SIMD3(repeating: lightness) }
        let m2 = lightness <= 0.5 ? lightness * (1 + saturation) : lightness + saturation - lightness * saturation
        let m1 = 2 * lightness - m2
        func value(_ h: Float) -> Float {
            let h = h - h.rounded(.down)
            if h < 1 / 6 { return m1 + (m2 - m1) * h * 6 }
            if h < 0.5 { return m2 }
            if h < 2 / 3 { return m1 + (m2 - m1) * (2 / 3 - h) * 6 }
            return m1
        }
        return SIMD3(value(hue + 1 / 3), value(hue), value(hue - 1 / 3))
    }
}

/// Black-body colors: Planck's law weighted by the CIE 1931 2° observer, in the multi-lobe fit of Wyman, Sloan and
/// Shirley (2013), then to linear sRGB, scaled so the largest channel is 1, and encoded.
enum Blackbody {
    static func color(kelvin: Float) -> SIMD3<Float> {
        guard kelvin >= 1000 else { return .zero }
        let t = Double(kelvin)
        var xyz = SIMD3<Double>.zero
        func lobe(_ x: Double, _ mu: Double, _ below: Double, _ above: Double) -> Double {
            let s = (x - mu) / (x < mu ? below : above)
            return exp(-0.5 * s * s)
        }
        for nanometers in stride(from: 360.0, through: 830.0, by: 1) {
            let meters = nanometers * 1e-9
            let radiance = 1 / (pow(meters, 5) * (exp(1.4388e-2 / (meters * t)) - 1))
            let x = 1.056 * lobe(nanometers, 599.8, 37.9, 31.0) + 0.362 * lobe(nanometers, 442.0, 16.0, 26.7)
                - 0.065 * lobe(nanometers, 501.1, 20.4, 26.2)
            let y = 0.821 * lobe(nanometers, 568.8, 46.9, 40.5) + 0.286 * lobe(nanometers, 530.9, 16.3, 31.1)
            let z = 1.217 * lobe(nanometers, 437.0, 11.8, 36.0) + 0.681 * lobe(nanometers, 459.0, 26.0, 13.8)
            xyz += radiance * SIMD3(x, y, z)
        }
        let linear = SIMD3(3.2406 * xyz.x - 1.5372 * xyz.y - 0.4986 * xyz.z,
                           -0.9689 * xyz.x + 1.8758 * xyz.y + 0.0415 * xyz.z,
                           0.0557 * xyz.x - 0.2040 * xyz.y + 1.0570 * xyz.z)
        let clamped = linear.replacing(with: 0, where: linear .< 0)
        let scaled = clamped / max(clamped.max(), .leastNonzeroMagnitude)
        return SIMD3(Float(encode(scaled.x)), Float(encode(scaled.y)), Float(encode(scaled.z)))
    }

    static func encode(_ v: Double) -> Double { v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055 }
}

// MARK: - Noise

/// Noise (`MDLNoiseTexture`), the same each time for the same parameters.
///
/// Model I/O doesn't describe its noise, and this isn't its noise: it's value noise on a lattice, smoothed between
/// lattice points. Scalar noise's lattice is a texel apart at smoothness 0 and the texture's size apart at 1;
/// vector noise is a unit vector field from three such fields; cellular noise is the distance to the nearest of one
/// feature point per cell, cells `1 / frequency` texels across.
public final class ModelNoiseTexture: ModelTexture {
    public enum Kind: Hashable, Sendable {
        case scalar(smoothness: Float, grayscale: Bool)
        case vector(smoothness: Float)
        case cellular(frequency: Float)
    }

    public let kind: Kind

    public init(scalarNoiseWithSmoothness smoothness: Float, name: String?, textureDimensions: SIMD2<Int32>, channelCount: Int,
                channelEncoding: TextureChannelEncoding, grayscale: Bool) {
        kind = .scalar(smoothness: smoothness, grayscale: grayscale)
        super.init(name: name ?? "", dimensions: textureDimensions, channelCount: channelCount, channelEncoding: channelEncoding)
    }

    public init(vectorNoiseWithSmoothness smoothness: Float, name: String?, textureDimensions: SIMD2<Int32>,
                channelEncoding: TextureChannelEncoding) {
        kind = .vector(smoothness: smoothness)
        super.init(name: name ?? "", dimensions: textureDimensions, channelCount: 4, channelEncoding: channelEncoding)
    }

    public init(cellularNoiseWithFrequency frequency: Float, name: String?, textureDimensions: SIMD2<Int32>,
                channelEncoding: TextureChannelEncoding) {
        kind = .cellular(frequency: frequency)
        super.init(name: name ?? "", dimensions: textureDimensions, channelCount: 1, channelEncoding: channelEncoding)
    }

    public override func makeTexels() -> [UInt8]? {
        let width = Int(dimensions.x), height = Int(dimensions.y)
        var writer = TexelWriter(channelCount: channelCount, encoding: channelEncoding ?? .uInt8, capacity: width * height)
        let size = Float(max(width, height))
        for y in 0..<height {
            for x in 0..<width {
                let point = SIMD2(Float(x), Float(y))
                switch kind {
                case .scalar(let smoothness, let grayscale):
                    let period = Self.period(smoothness, size)
                    if grayscale {
                        writer.append(SIMD4(repeating: Self.value(point / period, seed: 0)))
                    } else {
                        writer.append(SIMD4((0..<4).map { Self.value(point / period, seed: UInt32($0)) }))
                    }
                case .vector(let smoothness):
                    let period = Self.period(smoothness, size)
                    let v = SIMD3((0..<3).map { Self.value(point / period, seed: UInt32(10 + $0)) * 2 - 1 })
                    let length = (v * v).sum().squareRoot()
                    let unit = length > 0 ? v / length : SIMD3(0, 0, 1)
                    writer.append(SIMD4(unit * 0.5 + 0.5, Self.value(point / period, seed: 13)))
                case .cellular(let frequency):
                    writer.append(SIMD4(repeating: Self.cellular(point * max(frequency, 1e-3))))
                }
            }
        }
        return writer.bytes
    }

    /// The lattice spacing: a texel at smoothness 0, the whole texture at 1.
    static func period(_ smoothness: Float, _ size: Float) -> Float {
        max(1, pow(max(size, 1), min(max(smoothness, 0), 1)))
    }

    static func hash(_ x: Int32, _ y: Int32, _ seed: UInt32) -> Float {
        var h = UInt32(bitPattern: x) &* 0x8da6_b343 ^ UInt32(bitPattern: y) &* 0xd816_3841 ^ seed &* 0xcb1a_b31f
        h ^= h >> 13
        h = h &* 0x5bd1_e995
        h ^= h >> 15
        return Float(h & 0xff_ffff) / Float(0xff_ffff)
    }

    /// Value noise: lattice values blended with smoothstep.
    static func value(_ point: SIMD2<Float>, seed: UInt32) -> Float {
        let cell = point.rounded(.down)
        let f = point - cell
        let s = f * f * (3 - 2 * f)
        let x = Int32(cell.x), y = Int32(cell.y)
        let top = hash(x, y, seed) + (hash(x + 1, y, seed) - hash(x, y, seed)) * s.x
        let bottom = hash(x, y + 1, seed) + (hash(x + 1, y + 1, seed) - hash(x, y + 1, seed)) * s.x
        return top + (bottom - top) * s.y
    }

    /// Distance to the nearest feature point, one per cell, at most 1.
    static func cellular(_ point: SIMD2<Float>) -> Float {
        let cell = point.rounded(.down)
        var nearest: Float = 2
        for dy in -1...1 {
            for dx in -1...1 {
                let x = Int32(cell.x) + Int32(dx), y = Int32(cell.y) + Int32(dy)
                let feature = SIMD2(Float(x) + hash(x, y, 20), Float(y) + hash(x, y, 21))
                let d = point - feature
                nearest = min(nearest, (d * d).sum().squareRoot())
            }
        }
        return min(nearest, 1)
    }
}

// MARK: - Normal maps

/// Tangent-space normals from a height field (`MDLNormalMapTexture`).
///
/// A texel's height is the mean of the source's color channels, and its normal is
/// `normalize(-contrast × ∂h/∂x, -contrast × ∂h/∂y, 1)`, from central differences halved, taken across the edges to
/// the other side; normals are stored as `(n + 1) / 2` in four eight-bit channels. That's Model I/O's map at
/// smoothness below 0.2. Above, Model I/O's maps change in steps this doesn't follow; here smoothness blurs the
/// heights first, over a radius of `smoothness × 4` texels.
public final class ModelNormalMapTexture: ModelTexture {
    public let source: ModelTexture
    public var smoothness: Float
    public var contrast: Float

    public init(byGeneratingNormalMapWith source: ModelTexture, name: String?, smoothness: Float, contrast: Float) {
        self.source = source
        self.smoothness = smoothness
        self.contrast = contrast
        super.init(name: name ?? "", dimensions: source.dimensions, channelCount: 4, channelEncoding: .uInt8)
    }

    public override func makeTexels() -> [UInt8]? {
        let width = Int(dimensions.x), height = Int(dimensions.y)
        guard width > 0, height > 0, let texels = source.texelDataWithTopLeftOrigin() else { return nil }
        let channels = source.channelCount, bytes = channels * (source.channelEncoding?.bytesPerChannel ?? 1)
        var heights = [Float](repeating: 0, count: width * height)
        for index in heights.indices {
            let at = index * bytes
            guard at + max(channels, 1) <= texels.count else { break }
            if channels >= 3, source.channelEncoding == .uInt8 {
                let r = Float(texels[at]), g = Float(texels[at + 1]), b = Float(texels[at + 2])
                heights[index] = (r + g + b) / 3 / 255
            } else {
                heights[index] = Float(texels[at]) / 255
            }
        }
        if smoothness >= 0.2 { heights = Self.blurred(heights, width, height, radius: Int(smoothness * 4)) }
        func h(_ x: Int, _ y: Int) -> Float { heights[((y + height) % height) * width + (x + width) % width] }
        var writer = TexelWriter(channelCount: 4, encoding: .uInt8, capacity: width * height)
        for y in 0..<height {
            for x in 0..<width {
                let dx = (h(x + 1, y) - h(x - 1, y)) * 0.5, dy = (h(x, y + 1) - h(x, y - 1)) * 0.5
                var n = SIMD3(-contrast * dx, -contrast * dy, 1)
                n /= (n * n).sum().squareRoot()
                writer.append(SIMD4(n * 0.5 + 0.5, 1))
            }
        }
        return writer.bytes
    }

    static func blurred(_ heights: [Float], _ width: Int, _ height: Int, radius: Int) -> [Float] {
        guard radius > 0 else { return heights }
        var result = heights
        let span = Float(2 * radius + 1)
        for y in 0..<height {
            for x in 0..<width {
                var sum: Float = 0
                for d in -radius...radius { sum += heights[y * width + ((x + d) % width + width) % width] }
                result[y * width + x] = sum / span
            }
        }
        var final = result
        for y in 0..<height {
            for x in 0..<width {
                var sum: Float = 0
                for d in -radius...radius { sum += result[(((y + d) % height + height) % height) * width + x] }
                final[y * width + x] = sum / span
            }
        }
        return final
    }
}

// MARK: - Sky cubes

/// A sky as a cube (`MDLSkyCubeTexture`): six square faces stacked from top to bottom in the order +X, -X, +Y, -Y,
/// +Z, -Z, made as the texture is, with one mip level.
///
/// Model I/O uses the Hosek–Wilkie model, which needs its published coefficient tables. Until those are added this
/// is Preetham, Shirley and Smits' analytic daylight model (1999): sky luminance and chromaticity from turbidity and
/// the sun's position, with the ground below the horizon the horizon's color times `groundAlbedo`, exposed so the
/// zenith-to-horizon range fits, and encoded with `gamma`. The adjustable properties are Model I/O's, with its
/// defaults.
public final class ModelSkyCubeTexture: ModelTexture {
    public var turbidity: Float
    public var sunElevation: Float
    public var sunAzimuth: Float = 0
    public var upperAtmosphereScattering: Float
    public var groundAlbedo: Float
    public var horizonElevation: Float = 0
    public var groundColor: SIMD4<Float>?
    public var gamma: Float = 0.298437
    public var exposure: Float = 0
    public var brightness: Float = 0
    public var contrast: Float = 0
    public var saturation: Float = 0
    public var highDynamicRangeCompression: SIMD2<Float>

    public init(name: String?, channelEncoding: TextureChannelEncoding, textureDimensions: SIMD2<Int32>, turbidity: Float,
                sunElevation: Float, upperAtmosphereScattering: Float, groundAlbedo: Float) {
        self.turbidity = turbidity
        self.sunElevation = sunElevation
        self.upperAtmosphereScattering = upperAtmosphereScattering
        self.groundAlbedo = groundAlbedo
        highDynamicRangeCompression = SIMD2(1 + 3 * turbidity, 7.499349)
        let side = textureDimensions.x
        super.init(name: name ?? "", dimensions: SIMD2(side, side * 6), channelCount: 4, channelEncoding: channelEncoding,
                   isCube: true)
        _ = texelDataWithTopLeftOrigin()
    }

    /// Makes the texels again after the properties change (`updateTexture`).
    public func updateTexture() {
        if let texels = makeTexels() {
            setTexels(texels, dimensions: dimensions, channelCount: 4, channelEncoding: channelEncoding, hasAlphaValues: false)
        }
    }

    /// A face's direction at a texel: `u` across, `v` down, each from -1 to 1.
    static func direction(face: Int, u: Float, v: Float) -> SIMD3<Float> {
        switch face {
        case 0: return SIMD3(1, -v, -u)
        case 1: return SIMD3(-1, -v, u)
        case 2: return SIMD3(u, 1, v)
        case 3: return SIMD3(u, -1, -v)
        case 4: return SIMD3(u, -v, 1)
        default: return SIMD3(-u, -v, -1)
        }
    }

    public override func makeTexels() -> [UInt8]? {
        let side = Int(dimensions.x)
        guard side > 0 else { return nil }
        let t = max(1.7, 2 + 8 * turbidity)
        let elevation = min(max(sunElevation, 0), 1) * .pi / 2
        let thetaSun = .pi / 2 - elevation
        let sun = SIMD3(sin(thetaSun) * sin(sunAzimuth), cos(thetaSun), sin(thetaSun) * cos(sunAzimuth))
        let model = Preetham(turbidity: t, thetaSun: thetaSun)
        func radiance(_ direction: SIMD3<Float>) -> SIMD3<Float> {
            let d = direction / (direction * direction).sum().squareRoot()
            let horizon = sin(horizonElevation)
            if d.y < horizon {
                let ground = model.rgb(theta: .pi / 2 - 0.001, gamma: acos(min(1, max(-1, (SIMD3(d.x, 0, d.z) * sun).sum()))))
                return (groundColor.map { $0.xyz } ?? ground) * groundAlbedo
            }
            let theta = acos(min(1, max(0, d.y)))
            let gamma = acos(min(1, max(-1, (d * sun).sum())))
            return model.rgb(theta: min(theta, .pi / 2 - 0.001), gamma: gamma) * (1 + upperAtmosphereScattering * (1 - d.y))
        }
        var values: [SIMD3<Float>] = []
        values.reserveCapacity(side * side * 6)
        for face in 0..<6 {
            for y in 0..<side {
                for x in 0..<side {
                    let u = (Float(x) + 0.5) / Float(side) * 2 - 1, v = (Float(y) + 0.5) / Float(side) * 2 - 1
                    values.append(radiance(Self.direction(face: face, u: u, v: v)))
                }
            }
        }
        let peak = values.reduce(Float(0)) { max($0, $1.max()) }
        let scale = peak > 0 ? pow(2, exposure) / peak : 1
        var writer = TexelWriter(channelCount: 4, encoding: channelEncoding ?? .uInt8, capacity: values.count)
        for value in values {
            var c = value * scale
            c = c.replacing(with: 0, where: c .< 0)
            let encoded = SIMD3(pow(c.x, gamma * 2), pow(c.y, gamma * 2), pow(c.z, gamma * 2))
            let gray = (encoded * SIMD3(0.299, 0.587, 0.114)).sum()
            let saturated = gray + (encoded - gray) * (1 + saturation)
            let adjusted = (saturated - 0.5) * (1 + contrast) + 0.5 + brightness
            writer.append(SIMD4(adjusted.clamped(lowerBound: .zero, upperBound: .one), 1))
        }
        return writer.bytes
    }
}

/// Preetham, Shirley and Smits, "A Practical Analytic Model for Daylight" (1999): the Perez distribution of
/// luminance and chromaticity, with the paper's coefficients and zenith values.
struct Preetham {
    let coefficients: [[Float]]
    let zenith: SIMD3<Float>
    let thetaSun: Float

    init(turbidity t: Float, thetaSun: Float) {
        self.thetaSun = thetaSun
        coefficients = [
            [0.1787 * t - 1.4630, -0.3554 * t + 0.4275, -0.0227 * t + 5.3251, 0.1206 * t - 2.5771, -0.0670 * t + 0.3703],
            [-0.0193 * t - 0.2592, -0.0665 * t + 0.0008, -0.0004 * t + 0.2125, -0.0641 * t - 0.8989, -0.0033 * t + 0.0452],
            [-0.0167 * t - 0.2608, -0.0950 * t + 0.0092, -0.0079 * t + 0.2102, -0.0441 * t - 1.6537, -0.0109 * t + 0.0529],
        ]
        let chi = (4 / 9 - t / 120) * (.pi - 2 * thetaSun)
        let luminance = (4.0453 * t - 4.9710) * tan(chi) - 0.2155 * t + 2.4192
        let s = thetaSun, s2 = s * s, s3 = s2 * s
        let t2 = t * t
        let x = t2 * (0.00166 * s3 - 0.00375 * s2 + 0.00209 * s) + t * (-0.02903 * s3 + 0.06377 * s2 - 0.03202 * s + 0.00394)
            + (0.11693 * s3 - 0.21196 * s2 + 0.06052 * s + 0.25886)
        let y = t2 * (0.00275 * s3 - 0.00610 * s2 + 0.00317 * s) + t * (-0.04214 * s3 + 0.08970 * s2 - 0.04153 * s + 0.00516)
            + (0.15346 * s3 - 0.26756 * s2 + 0.06670 * s + 0.26688)
        zenith = SIMD3(max(luminance, 0.01), x, y)
    }

    func perez(_ c: [Float], theta: Float, gamma: Float) -> Float {
        (1 + c[0] * exp(c[1] / max(cos(theta), 0.01))) * (1 + c[2] * exp(c[3] * gamma) + c[4] * cos(gamma) * cos(gamma))
    }

    /// Linear sRGB radiance toward a direction `theta` from the zenith and `gamma` from the sun.
    func rgb(theta: Float, gamma: Float) -> SIMD3<Float> {
        func value(_ index: Int) -> Float {
            zenith[index] * perez(coefficients[index], theta: theta, gamma: gamma)
                / perez(coefficients[index], theta: 0, gamma: thetaSun)
        }
        let luminance = value(0), x = value(1), y = value(2)
        let big = SIMD3(x / max(y, 1e-4) * luminance, luminance, (1 - x - y) / max(y, 1e-4) * luminance)
        let rgb = SIMD3(3.2406 * big.x - 1.5372 * big.y - 0.4986 * big.z,
                        -0.9689 * big.x + 1.8758 * big.y + 0.0415 * big.z,
                        0.0557 * big.x - 0.2040 * big.y + 1.0570 * big.z)
        return rgb.replacing(with: 0, where: rgb .< 0)
    }
}
