import SceneCore

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

// Cube maps and spherical harmonics as Model I/O lays them out, as recorded
// (`Tests/SceneModelTests/Fixtures/oracle/model-probes.json`):
// - a cube map is six square faces stacked top to bottom, +x, −x, +y, −y, +z, −z, each read from its top-left with
//   the usual cube map directions, and then z turned around: the face Model I/O calls +z looks down −z;
// - spherical harmonics of level `l` are `(l + 1)²` real coefficients for each of red, green and blue, one color after
//   another, in the usual order (`Y₀₀`, then `Y₁₋₁ Y₁₀ Y₁₁`, …) with the Condon–Shortley phase, each the integral over
//   the sphere of the color times the harmonic, with each texel weighted by the solid angle it covers as Model I/O
//   approximates it.

enum CubeMap {
    /// The direction through texel `(x, y)` of face `face` of a cube map `side` texels a side, as Model I/O reads it.
    static func direction(face: Int, x: Float, y: Float, side: Int) -> SIMD3<Float> {
        let u = 2 * (x + 0.5) / Float(side) - 1, v = 2 * (y + 0.5) / Float(side) - 1
        let d: SIMD3<Float>
        switch face {
        case 0: d = SIMD3(1, -v, -u)
        case 1: d = SIMD3(-1, -v, u)
        case 2: d = SIMD3(u, 1, v)
        case 3: d = SIMD3(u, -1, -v)
        case 4: d = SIMD3(u, -v, 1)
        default: d = SIMD3(-u, -v, -1)
        }
        let turned = SIMD3(d.x, d.y, -d.z)
        return turned / (turned * turned).sum().squareRoot()
    }

    /// The weight of each texel of a face `side` texels a side, as Model I/O weighs them: the solid angle it
    /// covers, approximated as its area over the cube of its distance, scaled so the six faces' weights total 4π.
    static func weights(side: Int) -> [Float] {
        var weights = [Float](repeating: 0, count: side * side)
        var total: Float = 0
        for y in 0..<side {
            for x in 0..<side {
                let u = 2 * (Float(x) + 0.5) / Float(side) - 1, v = 2 * (Float(y) + 0.5) / Float(side) - 1
                let r2 = 1 + u * u + v * v
                weights[y * side + x] = 1 / (r2 * r2.squareRoot())
                total += weights[y * side + x]
            }
        }
        let scale = 4 * Float.pi / (6 * total)
        return weights.map { $0 * scale }
    }

    /// Each texel's red, green and blue of a cube map, from 0 to 1 for integer encodings, face after face.
    static func colors(of texture: ModelTexture) -> (side: Int, texels: [SIMD3<Float>])? {
        let dimensions = texture.dimensions
        let side = Int(dimensions.x)
        guard side > 0, Int(dimensions.y) >= side * 6, let data = texture.texelDataWithTopLeftOrigin(),
              let encoding = texture.channelEncoding else { return nil }
        let channels = texture.channelCount, size = encoding.bytesPerChannel
        let stride = texture.rowStride > 0 ? texture.rowStride : side * channels * size
        guard channels > 0, data.count >= stride * side * 6 else { return nil }
        func channel(_ offset: Int) -> Float {
            switch encoding {
            case .uInt8: return Float(data[offset]) / 255
            case .uInt16: return Float(UInt16(data[offset]) | UInt16(data[offset + 1]) << 8) / 65535
            case .uInt24, .uInt32:
                var value: UInt32 = 0
                for i in 0..<size { value |= UInt32(data[offset + i]) << (8 * UInt32(i)) }
                return Float(value) / Float((UInt64(1) << (8 * UInt64(size))) - 1)
            case .float16, .float16SR: return HalfFloat.float(fromBits: UInt16(data[offset]) | UInt16(data[offset + 1]) << 8)
            case .float32:
                var bits: UInt32 = 0
                for i in 0..<4 { bits |= UInt32(data[offset + i]) << (8 * UInt32(i)) }
                return Float(bitPattern: bits)
            }
        }
        var texels: [SIMD3<Float>] = []
        texels.reserveCapacity(side * side * 6)
        for row in 0..<side * 6 {
            for x in 0..<side {
                let base = row * stride + x * channels * size
                let r = channel(base)
                let g = channels > 1 ? channel(base + size) : r, b = channels > 2 ? channel(base + 2 * size) : r
                texels.append(SIMD3(r, g, b))
            }
        }
        return (side, texels)
    }

    /// A cube map's RGBA bytes for `color(direction)`, each component truncated to a byte, alpha opaque.
    static func texture(side: Int, name: String = "", _ color: (SIMD3<Float>) -> SIMD3<Float>) -> ModelTexture {
        var data = [UInt8]()
        data.reserveCapacity(side * side * 24)
        for face in 0..<6 {
            for y in 0..<side {
                for x in 0..<side {
                    let c = color(direction(face: face, x: Float(x), y: Float(y), side: side))
                    let bytes = pointwiseMin(pointwiseMax(c, .zero), SIMD3(repeating: 1)) * 255
                    data += [UInt8(bytes.x), UInt8(bytes.y), UInt8(bytes.z), 255]
                }
            }
        }
        let texture = ModelTexture(data: data, topLeftOrigin: true, name: name, dimensions: SIMD2(Int32(side), Int32(side * 6)),
                                   rowStride: side * 4, channelCount: 4, channelEncoding: .uInt8, isCube: true)
        // Model I/O reports its made cube maps opaque.
        texture.hasAlphaValues = false
        return texture
    }

    /// A cube map's color in `direction`, between the four nearest texels of the face it meets.
    static func sample(_ cube: (side: Int, texels: [SIMD3<Float>]), _ direction: SIMD3<Float>) -> SIMD3<Float> {
        // Undo the turn of z, then find the face and its coordinates.
        let d = SIMD3(direction.x, direction.y, -direction.z)
        let a = pointwiseMax(d, -d)
        let face: Int, u: Float, v: Float
        if a.x >= a.y && a.x >= a.z {
            face = d.x > 0 ? 0 : 1
            u = (d.x > 0 ? -d.z : d.z) / a.x; v = -d.y / a.x
        } else if a.y >= a.z {
            face = d.y > 0 ? 2 : 3
            u = d.x / a.y; v = (d.y > 0 ? d.z : -d.z) / a.y
        } else {
            face = d.z > 0 ? 4 : 5
            u = (d.z > 0 ? d.x : -d.x) / a.z; v = -d.y / a.z
        }
        let side = cube.side
        let fx = min(max((u + 1) / 2 * Float(side) - 0.5, 0), Float(side - 1))
        let fy = min(max((v + 1) / 2 * Float(side) - 0.5, 0), Float(side - 1))
        let x0 = Int(fx), y0 = Int(fy), x1 = min(x0 + 1, side - 1), y1 = min(y0 + 1, side - 1)
        let tx = fx - Float(x0), ty = fy - Float(y0)
        func texel(_ x: Int, _ y: Int) -> SIMD3<Float> { cube.texels[(face * side + y) * side + x] }
        let top = texel(x0, y0) * (1 - tx) + texel(x1, y0) * tx
        let bottom = texel(x0, y1) * (1 - tx) + texel(x1, y1) * tx
        return top * (1 - ty) + bottom * ty
    }
}

enum SphericalHarmonics {
    /// The real harmonics up to `level` (at most 3) in `direction`, Condon–Shortley phase.
    static func basis(_ direction: SIMD3<Float>, level: Int) -> [Float] {
        let x = direction.x, y = direction.y, z = direction.z
        var values: [Float] = [0.282_094_8]
        if level >= 1 { values += [-0.488_602_5 * y, 0.488_602_5 * z, -0.488_602_5 * x] }
        if level >= 2 {
            values += [1.092_548_4 * x * y, -1.092_548_4 * y * z, 0.315_391_57 * (3 * z * z - 1),
                       -1.092_548_4 * x * z, 0.546_274_2 * (x * x - y * y)]
        }
        if level >= 3 {
            values += [-0.590_043_6 * y * (3 * x * x - y * y), 2.890_611_4 * x * y * z,
                       -0.457_045_8 * y * (5 * z * z - 1), 0.373_176_3 * z * (5 * z * z - 3),
                       -0.457_045_8 * x * (5 * z * z - 1), 1.445_305_7 * z * (x * x - y * y),
                       -0.590_043_6 * x * (x * x - 3 * y * y)]
        }
        return values
    }

    /// The coefficients of a cube map's colors, red's first, then green's and blue's.
    static func project(_ cube: (side: Int, texels: [SIMD3<Float>]), level: Int) -> [Float] {
        let count = (level + 1) * (level + 1)
        var red = [Float](repeating: 0, count: count), green = red, blue = red
        let side = cube.side
        let weights = CubeMap.weights(side: side)
        for face in 0..<6 {
            for y in 0..<side {
                for x in 0..<side {
                    let color = cube.texels[(face * side + y) * side + x] * weights[y * side + x]
                    let harmonics = basis(CubeMap.direction(face: face, x: Float(x), y: Float(y), side: side), level: level)
                    for i in 0..<count {
                        red[i] += color.x * harmonics[i]
                        green[i] += color.y * harmonics[i]
                        blue[i] += color.z * harmonics[i]
                    }
                }
            }
        }
        return red + green + blue
    }
}

/// A light probe (`MDLLightProbe`): the light arriving at a point from every direction, as a reflective cube map, an
/// irradiance cube map and spherical harmonics of the irradiance.
open class LightProbe: ModelLight {
    public var reflectiveTexture: ModelTexture?
    public var irradianceTexture: ModelTexture?
    /// The level of the harmonics (`sphericalHarmonicsLevel`); 0 until they're made.
    public private(set) var sphericalHarmonicsLevel = 0
    /// `(level + 1)²` coefficients for each of red, green and blue, one color after another
    /// (`sphericalHarmonicsCoefficients`); nil until they're made.
    public private(set) var sphericalHarmonicsCoefficients: [Float]?

    /// A probe of these cube maps (`initWithReflectiveTexture:irradianceTexture:`). Model I/O leaves its light type
    /// unknown, and so does this.
    public init(reflectiveTexture: ModelTexture?, irradianceTexture: ModelTexture?, name: String = "") {
        self.reflectiveTexture = reflectiveTexture
        self.irradianceTexture = irradianceTexture
        super.init(name: name)
    }

    /// Projects the irradiance cube map onto spherical harmonics up to `level`, at most 3
    /// (`generateSphericalHarmonicsFromIrradiance:`). Without an irradiance cube map the coefficients are NaN, as
    /// Model I/O leaves them.
    public func generateSphericalHarmonics(fromIrradiance level: Int) {
        let level = min(max(level, 0), 3)
        sphericalHarmonicsLevel = level
        if let texture = irradianceTexture, let cube = CubeMap.colors(of: texture) {
            sphericalHarmonicsCoefficients = SphericalHarmonics.project(cube, level: level)
        } else {
            sphericalHarmonicsCoefficients = [Float](repeating: .nan, count: 3 * (level + 1) * (level + 1))
        }
    }

    /// Sets harmonics given elsewhere, as a data source gives them.
    func setSphericalHarmonics(level: Int, coefficients: [Float]?) {
        sphericalHarmonicsLevel = level
        sphericalHarmonicsCoefficients = coefficients
    }

    /// A probe at `location` (`lightProbeWithTextureSize:forLocation:lightsToConsider:objectsToConsider:
    /// reflectiveCubemap:irradianceCubemap:`): `reflectiveCubemap` as its reflective texture, an irradiance cube map
    /// 32 texels a side made from it, and spherical harmonics of level 3 of that.
    ///
    /// Model I/O renders the irradiance on the GPU, lights and objects aside, into something close to the reflective
    /// cube map lightly blurred and brightened; this samples the reflective cube map in each direction, and its
    /// harmonics follow. Without a reflective cube map Model I/O crashes; this returns nil.
    public static func lightProbe(textureSize: Int, location: ModelTransform, lightsToConsider lights: [ModelLight],
                                  objectsToConsider objects: [ModelObject], reflectiveCubemap: ModelTexture?,
                                  irradianceCubemap: ModelTexture?) -> LightProbe? {
        guard let reflective = reflectiveCubemap, let cube = CubeMap.colors(of: reflective) else { return nil }
        let irradiance = CubeMap.texture(side: 32) { CubeMap.sample(cube, $0) }
        let probe = LightProbe(reflectiveTexture: reflective, irradianceTexture: irradiance)
        probe.transform = location
        probe.generateSphericalHarmonics(fromIrradiance: 3)
        return probe
    }
}

/// Spherical harmonics of the light at points in a region, for placing probes (`MDLLightProbeIrradianceDataSource`).
public protocol LightProbeIrradianceDataSource: AnyObject {
    /// The region to place probes in.
    var boundingBox: BoundingBox { get set }
    /// The level of the harmonics the source gives.
    var sphericalHarmonicsLevel: Int { get }
    /// The coefficients at `position`, red's first, then green's and blue's.
    func sphericalHarmonicsCoefficients(at position: SIMD3<Float>) -> [Float]
}

extension LightProbeIrradianceDataSource {
    public var sphericalHarmonicsLevel: Int { 2 }
}

/// How probes are placed (`MDLProbePlacement`).
public enum ProbePlacement: Int, Hashable, Sendable {
    case uniformGrid = 0, irradianceDistribution
}

extension ModelAsset {
    /// Probes across the data source's region, `density` to a unit of length
    /// (`placeLightProbesWithDensity:heuristic:usingIrradianceDataSource:`): from the region's least corner, every
    /// `1 / density` along each axis while within it, z changing fastest. As Model I/O leaves them, the probes have
    /// no harmonics or cube maps. Model I/O refuses a density of 0 or less by raising an exception; this places none.
    ///
    /// Model I/O moves probes toward where the source's harmonics change under `irradianceDistribution`; this places
    /// them on the grid under either heuristic.
    public static func placeLightProbes(density: Float, heuristic: ProbePlacement,
                                        dataSource: any LightProbeIrradianceDataSource) -> [LightProbe] {
        guard density > 0 else { return [] }
        let bounds = dataSource.boundingBox
        guard !bounds.isEmpty else { return [] }
        let step = 1 / density
        func stops(_ low: Float, _ high: Float) -> [Float] {
            var result: [Float] = [], value = low
            while value <= high, result.count < 1 << 16 {
                result.append(value)
                value += step
            }
            return result
        }
        var probes: [LightProbe] = []
        for x in stops(bounds.min.x, bounds.max.x) {
            for y in stops(bounds.min.y, bounds.max.y) {
                for z in stops(bounds.min.z, bounds.max.z) {
                    let probe = LightProbe(reflectiveTexture: nil, irradianceTexture: nil)
                    probe.transform = ModelTransform(matrix: Matrix4x4(SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0),
                                                                       SIMD4(x, y, z, 1)))
                    probes.append(probe)
                }
            }
        }
        return probes
    }
}
