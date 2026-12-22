/// The light all around a scene, as an equirectangular image: a skybox to draw behind it, and light for it.
///
/// The image's width spans every heading and its height every elevation, +y at the top row. Its middle looks down
/// −z, the way a camera that hasn't turned looks, and its left and right edges meet behind, at +z. 8-bit images are
/// sRGB; floating-point images are linear light, so one read from a high-dynamic-range file can hold a sun far brighter
/// than white. Two maps are the same when their keys are, so a backend keeps one map's filtered light by its key.
public struct EnvironmentMap: Hashable, Sendable {

    public var key: ResourceKey

    public var image: ImageBuffer

    public init(key: ResourceKey = .unique(), image: ImageBuffer) {
        self.key = key
        self.image = image
    }

    public static func == (lhs: EnvironmentMap, rhs: EnvironmentMap) -> Bool { lhs.key == rhs.key }

    public func hash(into hasher: inout Hasher) { hasher.combine(key) }

    /// Where a direction meets the image, from 0 to 1 across and down.
    public static func coordinates(of direction: SIMD3<Float>) -> SIMD2<Float> {
        let d = direction.normalized
        let u = 0.5 + Elementary.atan2(d.x, -d.z) / (2 * .pi)
        let v = Elementary.acos(min(max(d.y, -1), 1)) / .pi
        return SIMD2(u, v)
    }

    /// The direction through a point of the image, from 0 to 1 across and down.
    public static func direction(at coordinates: SIMD2<Float>) -> SIMD3<Float> {
        let phi = (coordinates.x - 0.5) * 2 * .pi
        let theta = coordinates.y * .pi
        let s = Elementary.sin(theta)
        return SIMD3(s * Elementary.sin(phi), Elementary.cos(theta), -s * Elementary.cos(phi))
    }

    /// The image's pixels as linear RGBA, row after row from the top.
    public func linearPixels() -> [SIMD4<Float>] {
        Self.linearPixels(of: image)
    }

    static func linearPixels(of image: ImageBuffer) -> [SIMD4<Float>] {
        let width = image.width, height = image.height
        var result = [SIMD4<Float>](repeating: SIMD4(0, 0, 0, 1), count: width * height)
        let table = (0..<256).map { Self.linearFromSRGB(Float($0) / 255) }
        image.pixels.withUnsafeBytes { bytes in
            for y in 0..<height {
                let row = y * image.bytesPerRow
                for x in 0..<width {
                    let p = row + x * image.format.bytesPerPixel
                    func byte(_ i: Int) -> UInt8 { bytes[p + i] }
                    let pixel: SIMD4<Float>
                    switch image.format {
                    case .rgba32Float:
                        pixel = SIMD4(bytes.loadUnaligned(fromByteOffset: p, as: Float.self),
                                      bytes.loadUnaligned(fromByteOffset: p + 4, as: Float.self),
                                      bytes.loadUnaligned(fromByteOffset: p + 8, as: Float.self),
                                      bytes.loadUnaligned(fromByteOffset: p + 12, as: Float.self))
                    case .rgba8:
                        pixel = SIMD4(table[Int(byte(0))], table[Int(byte(1))], table[Int(byte(2))], Float(byte(3)) / 255)
                    case .bgra8:
                        pixel = SIMD4(table[Int(byte(2))], table[Int(byte(1))], table[Int(byte(0))], Float(byte(3)) / 255)
                    case .argb8:
                        pixel = SIMD4(table[Int(byte(1))], table[Int(byte(2))], table[Int(byte(3))], Float(byte(0)) / 255)
                    case .rgb8:
                        pixel = SIMD4(table[Int(byte(0))], table[Int(byte(1))], table[Int(byte(2))], 1)
                    case .r8:
                        let c = table[Int(byte(0))]
                        pixel = SIMD4(c, c, c, 1)
                    case .rgb555:
                        let value = UInt16(byte(0)) << 8 | UInt16(byte(1))
                        func channel(_ shift: UInt16) -> Float { table[Int((value >> shift) & 0x1F) * 255 / 31] }
                        pixel = SIMD4(channel(10), channel(5), channel(0), 1)
                    }
                    result[y * width + x] = pixel
                }
            }
        }
        return result
    }

    static func linearFromSRGB(_ c: Float) -> Float {
        c <= 0.04045 ? c / 12.92 : Elementary.pow((c + 0.055) / 1.055, 2.4)
    }

    /// The map's light, made ready to light surfaces with: its diffuse light as spherical harmonics, and its light
    /// blurred for each roughness. Reads every pixel once, then works at 256 × 128 and below.
    public func filtered() -> FilteredEnvironment {
        FilteredEnvironment(map: self)
    }
}

/// An environment map's light, made ready to light surfaces with.
public struct FilteredEnvironment: Sendable {

    /// The levels of blur, from a mirror's to the roughest's.
    public static let levelCount = 6

    /// The roughness a level is blurred for: from 0 at level 0 to 1 at the last.
    public static func roughness(ofLevel level: Int) -> Float { Float(level) / Float(levelCount - 1) }

    /// How much of the light an angle away from the mirror direction, given by its cosine, a roughness reflects: GGX's
    /// spread of facets, seen from straight on, by the light's own angle to the surface. Its long tails keep a bright
    /// lamp's glow on rough surfaces well away from its reflection.
    package static func weight(cosine: Float, roughness: Float) -> Float {
        guard cosine > 0 else { return 0 }
        let alpha = roughness * roughness
        let d = 0.5 * (1 + cosine) * (alpha * alpha - 1) + 1
        return cosine / (d * d)
    }

    /// The cosine of the angle that all but a fiftieth of what a roughness reflects is within: 0 for the hemisphere.
    package static func reach(ofRoughness roughness: Float) -> Float {
        // GGX's facets leave a² / (tan² + a²) of the light beyond twice an angle.
        let tangent = 7 * roughness * roughness
        return max((1 - tangent * tangent) / (1 + tangent * tangent), 0)
    }

    /// Nine spherical-harmonic coefficients, bands 0 to 2, of the light a matte white surface gives off, so
    /// `diffuse(at:)` is their sum weighted by the basis at a normal. A surface lit by a map of one colour everywhere
    /// gives off that colour.
    public var harmonics: [SIMD3<Float>]

    /// Linear RGBA images, 256 × 128 then each level half as wide and tall, of the light a surface of each
    /// level's roughness reflects toward the mirror direction through each pixel.
    public var levels: [ImageBuffer]

    /// The light a matte white surface facing `normal` gives off.
    public func diffuse(at normal: SIMD3<Float>) -> SIMD3<Float> {
        let basis = Self.basis(normal.normalized)
        var sum = SIMD3<Float>(repeating: 0)
        for i in 0..<9 { sum += harmonics[i] * basis[i] }
        return sum
    }

    /// The real spherical-harmonic basis, bands 0 to 2, at a unit direction.
    public static func basis(_ d: SIMD3<Float>) -> [Float] {
        [
            0.282095,
            0.488603 * d.y, 0.488603 * d.z, 0.488603 * d.x,
            1.092548 * d.x * d.y, 1.092548 * d.y * d.z, 0.315392 * (3 * d.z * d.z - 1),
            1.092548 * d.x * d.z, 0.546274 * (d.x * d.x - d.y * d.y),
        ]
    }

    init(map: EnvironmentMap) {
        let source = map.linearPixels()
        let baseWidth = 256, baseHeight = 128
        // Each level's source, box-filtered down from the image.
        var sizes: [(Int, Int)] = []
        for level in 0..<Self.levelCount { sizes.append((max(baseWidth >> level, 1), max(baseHeight >> level, 1))) }
        let base = Self.downsample(source, width: map.image.width, height: map.image.height, to: baseWidth, baseHeight)
        var downsampled = [base]
        for level in 1..<Self.levelCount {
            downsampled.append(Self.halve(downsampled[level - 1], width: sizes[level - 1].0, height: sizes[level - 1].1))
        }

        // Diffuse light from the 32 × 16 level: each texel's light, weighted by the solid angle it covers, projected
        // onto the basis, then each band convolved with a cosine lobe and divided by π.
        let (shWidth, shHeight) = sizes[3]
        let sample = Self.texels(width: shWidth, height: shHeight)
        var coefficients = [SIMD3<Float>](repeating: .zero, count: 9)
        for (index, texel) in sample.enumerated() {
            let light = downsampled[3][index]
            let basis = Self.basis(texel.direction)
            for i in 0..<9 { coefficients[i] += SIMD3(light.x, light.y, light.z) * (basis[i] * texel.solidAngle) }
        }
        let band: [Float] = [1, 2.0 / 3, 2.0 / 3, 2.0 / 3, 0.25, 0.25, 0.25, 0.25, 0.25]
        harmonics = (0..<9).map { coefficients[$0] * band[$0] }

        // Level 0 is the image itself, downsampled; each rougher level gathers the level of half its size, or 32 × 16, by how
        // its roughness reflects, over the hemisphere around each of its pixels' directions.
        var levels = [Self.image(base, width: baseWidth, height: baseHeight)]
        for level in 1..<Self.levelCount {
            let (width, height) = sizes[level]
            let sourceLevel = min(level + 1, 3)
            let (sourceWidth, sourceHeight) = sizes[sourceLevel]
            let gathered = Self.texels(width: sourceWidth, height: sourceHeight)
            let light = downsampled[sourceLevel]
            let roughness = Self.roughness(ofLevel: level)
            let cutoff = Self.reach(ofRoughness: roughness)
            var pixels = [SIMD4<Float>](repeating: SIMD4(0, 0, 0, 1), count: width * height)
            for y in 0..<height {
                // Only the rows within reach of this one, and how many texels to either side in each are.
                let elevation = (Float(y) + 0.5) / Float(height) * .pi
                var rows: [(row: Int, span: Float)] = []
                for row in 0..<sourceHeight {
                    let other = (Float(row) + 0.5) / Float(sourceHeight) * .pi
                    let cosine = (cutoff - Elementary.cos(elevation) * Elementary.cos(other)) / (Elementary.sin(elevation) * Elementary.sin(other))
                    guard cosine < 1 else { continue }
                    rows.append((row: row, span: Elementary.acos(max(cosine, -1)) / (2 * .pi) * Float(sourceWidth)))
                }
                for x in 0..<width {
                    let direction = EnvironmentMap.direction(at: SIMD2((Float(x) + 0.5) / Float(width), (Float(y) + 0.5) / Float(height)))
                    var sum = SIMD3<Float>(repeating: 0)
                    var weight: Float = 0
                    let column = (Float(x) + 0.5) / Float(width) * Float(sourceWidth) - 0.5
                    for (row, span) in rows {
                        let first = Int((column - span).rounded(.up))
                        let last = min(Int((column + span).rounded(.down)), first + sourceWidth - 1)
                        guard first <= last else { continue }
                        for place in first...last {
                            // Around the back, where the image's edges meet.
                            let index = row * sourceWidth + (place + sourceWidth) % sourceWidth
                            let texel = gathered[index]
                            let c = direction.dot(texel.direction)
                            guard c > cutoff else { continue }
                            let w = Self.weight(cosine: c, roughness: roughness) * texel.solidAngle
                            sum += SIMD3(light[index].x, light[index].y, light[index].z) * w
                            weight += w
                        }
                    }
                    if weight > 0 { pixels[y * width + x] = SIMD4(sum / weight, 1) }
                }
            }
            levels.append(Self.image(pixels, width: width, height: height))
        }
        self.levels = levels
    }

    /// The direction through each texel's centre, and the solid angle it covers.
    private static func texels(width: Int, height: Int) -> [(direction: SIMD3<Float>, solidAngle: Float)] {
        // Labeled as returned: converting an array of tuples to other labels is a dynamic cast, which Embedded Swift lacks.
        var result: [(direction: SIMD3<Float>, solidAngle: Float)] = []
        result.reserveCapacity(width * height)
        let size = (2 * Float.pi / Float(width)) * (Float.pi / Float(height))
        for y in 0..<height {
            let v = (Float(y) + 0.5) / Float(height)
            let solidAngle = size * Elementary.sin(v * .pi)
            for x in 0..<width {
                result.append((direction: EnvironmentMap.direction(at: SIMD2((Float(x) + 0.5) / Float(width), v)), solidAngle: solidAngle))
            }
        }
        return result
    }

    /// An image averaged into a smaller one: each source pixel adds to the pixel it falls in.
    private static func downsample(_ pixels: [SIMD4<Float>], width: Int, height: Int, to newWidth: Int, _ newHeight: Int) -> [SIMD4<Float>] {
        var sums = [SIMD4<Float>](repeating: .zero, count: newWidth * newHeight)
        var counts = [Float](repeating: 0, count: newWidth * newHeight)
        guard width > 0, height > 0 else { return [SIMD4<Float>](repeating: SIMD4(0, 0, 0, 1), count: newWidth * newHeight) }
        for y in 0..<height {
            let ty = y * newHeight / height
            for x in 0..<width {
                let index = ty * newWidth + x * newWidth / width
                sums[index] += pixels[y * width + x]
                counts[index] += 1
            }
        }
        // A smaller image than the target leaves gaps: they take the nearest source pixel.
        return (0..<(newWidth * newHeight)).map { index in
            if counts[index] > 0 { return sums[index] / counts[index] }
            let x = (index % newWidth) * width / newWidth, y = (index / newWidth) * height / newHeight
            return pixels[y * width + x]
        }
    }

    private static func halve(_ pixels: [SIMD4<Float>], width: Int, height: Int) -> [SIMD4<Float>] {
        downsample(pixels, width: width, height: height, to: max(width / 2, 1), max(height / 2, 1))
    }

    private static func image(_ pixels: [SIMD4<Float>], width: Int, height: Int) -> ImageBuffer {
        var bytes = [UInt8](repeating: 0, count: width * height * 16)
        bytes.withUnsafeMutableBytes { raw in
            for (index, pixel) in pixels.enumerated() {
                for channel in 0..<4 { raw.storeBytes(of: pixel[channel], toByteOffset: index * 16 + channel * 4, as: Float.self) }
            }
        }
        return ImageBuffer(width: width, height: height, format: .rgba32Float, pixels: bytes)
    }
}

/// An environment lighting what's drawn after it, or drawn behind them.
public struct EnvironmentLighting: Hashable, Sendable {

    public var map: EnvironmentMap

    /// What its light is multiplied by.
    public var intensity: Float

    /// How the map is turned in the world: its −z, the image's middle, looks along `rotation.act([0, 0, -1])`.
    public var rotation: Quaternion

    /// A second map the light is mixed toward, turned as the first is.
    public var blendedMap: EnvironmentMap?

    /// How far the light is mixed from `map` toward `blendedMap`, 0 to 1.
    public var blend: Float

    public init(map: EnvironmentMap, intensity: Float = 1, rotation: Quaternion = .identity,
                blendedMap: EnvironmentMap? = nil, blend: Float = 0) {
        self.map = map
        self.intensity = intensity
        self.rotation = rotation
        self.blendedMap = blendedMap
        self.blend = blend
    }
}
