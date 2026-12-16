#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import SceneCore

/// A light profile in the IES LM-63 format: candela over a grid of vertical and horizontal angles.
public struct IESProfile: Hashable, Sendable {
    /// The keyword lines before the data, such as `[MANUFAC] …`, as written.
    public var keywords: [String]
    public var lampCount: Int
    public var lumensPerLamp: Float
    public var candelaMultiplier: Float
    public var photometricType: Int
    public var unitsType: Int
    /// Width, length and height of the luminous opening.
    public var dimensions: SIMD3<Float>
    public var ballastFactor: Float
    public var inputWatts: Float
    /// In degrees, ascending.
    public var verticalAngles: [Float]
    /// In degrees, ascending.
    public var horizontalAngles: [Float]
    /// For each horizontal angle, a candela for each vertical angle, multipliers applied.
    public var candela: [[Float]]

    /// The profile in `text`, or nil when it isn't one: the keyword lines up to `TILT=`, any tilt data, then the
    /// numbers, separated by white space or commas.
    public init?(_ text: String) {
        var lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)[...]
        keywords = []
        var tilt: Substring?
        while let line = lines.popFirst() {
            let trimmed = Self.trimmed(line)
            if trimmed.uppercased().hasPrefix("TILT=") { tilt = trimmed.dropFirst(5); break }
            if !trimmed.isEmpty { keywords.append(String(trimmed)) }
        }
        guard let tilt else { return nil }
        var numbers = lines.joined(separator: " ").split { $0 == " " || $0 == "," || $0 == "\t" || $0.isNewline }
            .compactMap { Float($0) }[...]
        func next() -> Float? { numbers.popFirst() }
        func take(_ count: Int) -> [Float]? {
            guard count >= 0, numbers.count >= count else { return nil }
            defer { numbers = numbers.dropFirst(count) }
            return Array(numbers.prefix(count))
        }
        if Self.trimmed(tilt).uppercased() == "INCLUDE" {
            // Lamp-to-luminaire geometry, then the tilt angles and their multipliers.
            guard next() != nil, let count = next(), take(Int(count)) != nil, take(Int(count)) != nil else { return nil }
        }
        guard let lamps = next(), let lumens = next(), let multiplier = next(), let verticalCount = next(),
              let horizontalCount = next(), let photometric = next(), let units = next(), let width = next(),
              let length = next(), let height = next(), let ballast = next(), next() != nil, let watts = next(),
              verticalCount >= 1, horizontalCount >= 1,
              let vertical = take(Int(verticalCount)), let horizontal = take(Int(horizontalCount)) else { return nil }
        var candela: [[Float]] = []
        for _ in 0..<Int(horizontalCount) {
            guard let row = take(Int(verticalCount)) else { return nil }
            candela.append(row.map { $0 * multiplier * ballast })
        }
        lampCount = Int(lamps)
        lumensPerLamp = lumens
        candelaMultiplier = multiplier
        photometricType = Int(photometric)
        unitsType = Int(units)
        dimensions = SIMD3(width, length, height)
        ballastFactor = ballast
        inputWatts = watts
        verticalAngles = vertical
        horizontalAngles = horizontal
        self.candela = candela
    }

    /// `text` without its leading and trailing spaces and tabs.
    static func trimmed(_ text: Substring) -> Substring {
        let blank: (Character) -> Bool = { $0 == " " || $0 == "\t" || $0 == "\r" }
        guard let first = text.firstIndex(where: { !blank($0) }), let last = text.lastIndex(where: { !blank($0) }) else { return "" }
        return text[first...last]
    }

    /// The candela at vertical angle `vertical` and horizontal angle `horizontal`, in degrees: linear between the
    /// angles given, the nearest at the ends, and the horizontal angle folded by the profile's symmetry (one angle:
    /// around; ending at 90: by quadrant; at 180: across a plane).
    public func candela(vertical: Float, horizontal: Float) -> Float {
        var h = horizontal.truncatingRemainder(dividingBy: 360)
        if h < 0 { h += 360 }
        if let last = horizontalAngles.last, horizontalAngles.count > 1 {
            if last <= 90 {
                h = h > 270 ? 360 - h : h > 180 ? h - 180 : h > 90 ? 180 - h : h
            } else if last <= 180 {
                h = h > 180 ? 360 - h : h
            }
        }
        let columns = candela.map { Self.interpolate(verticalAngles, $0, vertical) }
        return horizontalAngles.count > 1 ? Self.interpolate(horizontalAngles, columns, h) : columns.first ?? 0
    }

    static func interpolate(_ angles: [Float], _ values: [Float], _ angle: Float) -> Float {
        guard let first = angles.first, let last = angles.last, values.count == angles.count else { return 0 }
        if angle <= first { return values[0] }
        if angle >= last { return values[values.count - 1] }
        var low = 0, high = angles.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if angles[middle] <= angle { low = middle } else { high = middle }
        }
        let span = angles[high] - angles[low]
        let t = span > 0 ? (angle - angles[low]) / span : 0
        return values[low] + (values[high] - values[low]) * t
    }

    /// The greatest candela given.
    public var maximumCandela: Float { candela.flatMap { $0 }.max() ?? 0 }

    /// The light the profile sends out over the whole sphere, in lumens: its candela integrated over solid angle.
    public var totalLumens: Float {
        let rows = 360, columns = 720
        var total: Double = 0
        for i in 0..<rows {
            let theta = (Double(i) + 0.5) * 180 / Double(rows)
            let ring = Elementary.sin(theta * .pi / 180) * (.pi / Double(rows)) * (2 * .pi / Double(columns))
            for j in 0..<columns {
                total += Double(candela(vertical: Float(theta), horizontal: Float((Double(j) + 0.5) * 360 / Double(columns)))) * ring
            }
        }
        return Float(total)
    }
}

/// A light whose distribution comes from an IES profile (`MDLPhotometricLight`).
///
/// As recorded from Model I/O (`Tests/SceneModelTests/Fixtures/oracle/model-probes.json`), a profile's vertical
/// angles run from the light's −z axis and its horizontal angles from its +y axis, toward +x; the light's lumens become the
/// profile's integrated candela, its inner cone angle the greatest vertical angle with any light (−1 for none), and
/// the rest of a physically plausible light's properties keep their defaults.
open class PhotometricLight: PhysicallyPlausibleLight {
    public private(set) var profile: IESProfile?
    /// The light's distribution as a cube map (`lightCubeMap`), once made.
    public private(set) var lightCubeMap: ModelTexture?
    /// `sphericalHarmonicsLevel`, which Model I/O leaves 0.
    public private(set) var sphericalHarmonicsLevel = 0
    /// `sphericalHarmonicsCoefficients`, which Model I/O leaves empty.
    public private(set) var sphericalHarmonicsCoefficients: [Float]?

    public override init(name: String = "") {
        super.init(name: name)
        lightType = .photometric
    }

    /// The light of the IES profile at `url` (`initWithIESProfile:`), or nil when it can't be read.
    public convenience init?(iesProfile url: URL) {
        guard let data = try? Data(contentsOf: url) else { return nil }
        self.init(iesProfile: String(decoding: data, as: UTF8.self))
    }

    /// The light of the IES profile in `text`, or nil when it isn't one.
    public convenience init?(iesProfile text: String) {
        guard let profile = IESProfile(text) else { return nil }
        self.init()
        self.profile = profile
        lumens = profile.totalLumens
        innerConeAngle = -1
        for (index, angle) in profile.verticalAngles.enumerated()
        where profile.candela.contains(where: { index < $0.count && $0[index] > 0 }) {
            innerConeAngle = angle
        }
    }

    /// The profile's candela in `direction` from the light, in its own space, over its greatest.
    func relativeIntensity(_ direction: SIMD3<Float>) -> Float {
        guard let profile else { return 1 }
        let length = (direction * direction).sum().squareRoot()
        guard length > 0 else { return profile.candela(vertical: 0, horizontal: 0) / profile.maximumCandela }
        let d = direction / length
        let vertical = Elementary.acos(min(max(-d.z, -1), 1)) * 180 / .pi
        var horizontal = Elementary.atan2(d.x, d.y) * 180 / .pi
        if horizontal < 0 { horizontal += 360 }
        return profile.candela(vertical: vertical, horizontal: horizontal) / profile.maximumCandela
    }

    /// The light arriving at `point`: the color scaled by the profile's candela toward it over its greatest, with no
    /// falloff with distance, as Model I/O gives it. A profile with no light gives NaN, as Model I/O's does.
    open override func irradiance(at point: SIMD3<Float>) -> SIMD4<Float> {
        let world = ModelTransform.globalTransform(of: self, at: 0)
        let local = (world.inverted ?? .identity).transformDirection(point - world.transformPoint(.zero))
        let scale = relativeIntensity(local)
        return SIMD4(color.x * scale, color.y * scale, color.z * scale, color.w)
    }

    /// Makes `lightCubeMap`, `size` texels a side (`generateCubemapFromLight:`): in each direction the color scaled
    /// by the profile's relative candela, as RGBA bytes.
    public func generateCubemap(fromLight size: Int) {
        guard size > 0 else { return }
        let color = self.color
        lightCubeMap = CubeMap.texture(side: size) { SIMD3(color.x, color.y, color.z) * relativeIntensity($0) }
    }

    /// `generateSphericalHarmonicsFromLight:`, which in Model I/O leaves the level 0 and the coefficients empty, as
    /// this does.
    public func generateSphericalHarmonics(fromLight level: Int) {}

    /// The profile as one channel of bytes, the candela over the greatest (`generateTexture:`).
    ///
    /// For a profile the same all around, as Model I/O makes it: a row of `size` texels from the light's axis out to
    /// the inner cone angle. Otherwise `size` texels a side looking down the axis, out to the inner cone angle `size / 2`
    /// texels from the middle; Model I/O's texture has that size, and much that shape, but its mapping of angles to
    /// texels is its own.
    public func generateTexture(_ size: Int) -> ModelTexture {
        let side = max(size, 1)
        func byte(_ value: Float) -> UInt8 { value.isNaN ? 0 : UInt8(min(max(value, 0), 1) * 255) }
        let reach = max(innerConeAngle, 0)
        var data = [UInt8]()
        let rows: Int
        if let profile, profile.horizontalAngles.count == 1 {
            rows = 1
            let maximum = profile.maximumCandela
            for x in 0..<side {
                let angle = side > 1 ? Float(x) / Float(side - 1) * reach : 0
                data.append(byte(profile.candela(vertical: angle, horizontal: 0) / maximum))
            }
        } else {
            rows = side
            let middle = Float(side / 2)
            for y in 0..<side {
                for x in 0..<side {
                    let dx = Float(x) - middle, dy = Float(y) - middle
                    let angle = (dx * dx + dy * dy).squareRoot() / max(middle, 1) * reach * .pi / 180
                    let spread = (dx * dx + dy * dy).squareRoot()
                    let direction = spread > 0 ? SIMD3(Elementary.sin(angle) * dx / spread, Elementary.sin(angle) * dy / spread, -Elementary.cos(angle))
                                               : SIMD3<Float>(0, 0, -1)
                    data.append(byte(relativeIntensity(direction)))
                }
            }
        }
        return ModelTexture(data: data, topLeftOrigin: true, name: "", dimensions: SIMD2(Int32(side), Int32(rows)),
                            rowStride: side, channelCount: 1, channelEncoding: .uInt8, isCube: false)
    }
}
