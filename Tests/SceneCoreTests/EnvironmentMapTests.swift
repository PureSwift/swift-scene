import Testing
import SceneCore

/// Environment maps: where directions meet the image, and the light they give once filtered.
@Suite("Environment maps")
struct EnvironmentMapTests {

    /// A linear map whose rows above the horizon are one colour and those below another.
    static func map(width: Int = 32, height: Int = 16, sky: SIMD3<Float>, ground: SIMD3<Float>) -> EnvironmentMap {
        var bytes = [UInt8](repeating: 0, count: width * height * 16)
        bytes.withUnsafeMutableBytes { raw in
            for y in 0..<height {
                let color = y < height / 2 ? sky : ground
                for x in 0..<width {
                    for channel in 0..<3 {
                        raw.storeBytes(of: color[channel], toByteOffset: (y * width + x) * 16 + channel * 4, as: Float.self)
                    }
                    raw.storeBytes(of: Float(1), toByteOffset: (y * width + x) * 16 + 12, as: Float.self)
                }
            }
        }
        return EnvironmentMap(image: ImageBuffer(width: width, height: height, format: .rgba32Float, pixels: bytes))
    }

    @Test("Straight ahead is the image's middle, up its top, and every direction comes back from where it meets it")
    func coordinates() {
        #expect(abs(EnvironmentMap.coordinates(of: SIMD3(0, 0, -1)).x - 0.5) < 1e-5)
        #expect(abs(EnvironmentMap.coordinates(of: SIMD3(0, 0, -1)).y - 0.5) < 1e-5)
        #expect(EnvironmentMap.coordinates(of: SIMD3(0, 1, 0)).y < 1e-5)
        #expect(abs(EnvironmentMap.coordinates(of: SIMD3(1, 0, 0)).x - 0.75) < 1e-5)
        for direction in [SIMD3<Float>(0.3, 0.5, -0.8), SIMD3(-0.9, -0.2, 0.1), SIMD3(0.1, -0.7, 0.7)] {
            let back = EnvironmentMap.direction(at: EnvironmentMap.coordinates(of: direction))
            #expect((back - direction.normalized).length < 1e-4)
        }
    }

    @Test("A map of one colour lights a matte white surface that colour every way it faces, and every level is it")
    func constant() {
        let colour = SIMD3<Float>(0.5, 0.25, 1)
        let filtered = Self.map(sky: colour, ground: colour).filtered()
        for normal in [SIMD3<Float>(0, 1, 0), SIMD3(0, -1, 0), SIMD3(1, 0, 0), SIMD3(0.5, 0.5, -0.7)] {
            #expect((filtered.diffuse(at: normal) - colour).length < 0.02)
        }
        #expect(filtered.levels.count == FilteredEnvironment.levelCount)
        #expect(filtered.levels.first?.width == 256 && filtered.levels.first?.height == 128)
        for level in filtered.levels {
            let pixels = EnvironmentMap(image: level).linearPixels()
            #expect(pixels.allSatisfy { (SIMD3($0.x, $0.y, $0.z) - colour).length < 0.01 })
        }
    }

    @Test("A sky over dark ground lights what faces up, not down, and rougher levels blur the horizon")
    func sky() {
        let filtered = Self.map(sky: SIMD3(1, 1, 1), ground: .zero).filtered()
        #expect(filtered.diffuse(at: SIMD3(0, 1, 0)).x > 0.85)
        #expect(filtered.diffuse(at: SIMD3(0, -1, 0)).x < 0.15)
        #expect(abs(filtered.diffuse(at: SIMD3(1, 0, 0)).x - 0.5) < 0.05)

        // Just above the horizon, straight ahead: sharp at level 0, part way at the roughest.
        func justAbove(_ level: Int) -> Float {
            let image = filtered.levels[level]
            let pixels = EnvironmentMap(image: image).linearPixels()
            return pixels[(image.height / 2 - 1) * image.width + image.width / 2].x
        }
        #expect(justAbove(0) > 0.99)
        #expect(justAbove(FilteredEnvironment.levelCount - 1) < 0.9)
        #expect(justAbove(FilteredEnvironment.levelCount - 1) > 0.4)
    }

    @Test("Rough reflections keep a lamp's glow far from it, as GGX's long tails do")
    func tails() {
        #expect(FilteredEnvironment.weight(cosine: -0.1, roughness: 1) == 0)
        let peak = FilteredEnvironment.weight(cosine: 1, roughness: 0.6)
        #expect(abs(peak * Elementary.pow(0.6, 8) - 1) < 1e-3)
        // 50° away, a cosine power with the same peak would leave a fiftieth of this.
        let far = FilteredEnvironment.weight(cosine: Elementary.cos(50 * .pi / 180), roughness: 0.6)
        #expect(abs(far / peak - 0.133) < 0.002)
        #expect(FilteredEnvironment.reach(ofRoughness: 0.2) > 0.8 && FilteredEnvironment.reach(ofRoughness: 0.6) == 0)
    }

    @Test("8-bit images are sRGB, read as linear light")
    func sRGB() {
        let image = ImageBuffer(width: 1, height: 1, format: .rgba8, pixels: [128, 255, 0, 255])
        let pixel = EnvironmentMap(image: image).linearPixels()[0]
        #expect(abs(pixel.x - 0.2158) < 0.001 && pixel.y == 1 && pixel.z == 0)
    }

    @Test("Maps are the same by key, whatever their images")
    func identity() {
        let image = ImageBuffer(width: 1, height: 1, format: .rgba8, pixels: [0, 0, 0, 255])
        let key = ResourceKey.unique()
        #expect(EnvironmentMap(key: key, image: image) == EnvironmentMap(key: key, image: image))
        #expect(EnvironmentMap(image: image) != EnvironmentMap(image: image))
    }

    /// Six faces of one colour each: their own number, as light a sixth brighter than the last.
    private static func face(_ index: Int, size: Int = 4, format: ImageBuffer.PixelFormat = .rgba8) -> ImageBuffer {
        let value = Float(index + 1) / 6
        let pixel: [UInt8] = format == .rgba8
            ? [UInt8(value * 255), 0, 0, 255]
            : [value, 0, 0, 1].flatMap { (channel: Float) in withUnsafeBytes(of: channel) { Array($0) } }
        return ImageBuffer(width: size, height: size, format: format,
                           pixels: Array(repeatElement(pixel, count: size * size).joined()))
    }

    @Test("A cube's faces are where a left-handed cube has them: the fifth ahead, the sixth behind",
          arguments: [ImageBuffer.PixelFormat.rgba8, .rgba32Float])
    func cubeFaces(format: ImageBuffer.PixelFormat) throws {
        let faces = (0..<6).map { Self.face($0, format: format) }
        let map = try #require(EnvironmentMap(cubeFaces: faces))
        #expect(map.image.width == 256 && map.image.height == 128 && map.image.format == format)
        let pixels = map.linearPixels()
        let directions: [SIMD3<Float>] = [SIMD3(1, 0, 0), SIMD3(-1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, -1, 0),
                                          SIMD3(0, 0, -1), SIMD3(0, 0, 1)]
        for (index, direction) in directions.enumerated() {
            let place = EnvironmentMap.coordinates(of: direction)
            let x = min(Int(place.x * 256), 255), y = min(Int(place.y * 128), 127)
            let expected = EnvironmentMap(image: faces[index]).linearPixels()[0].x
            #expect(abs(pixels[y * 256 + x].x - expected) < 0.01, "face \(index)")
        }
    }

    @Test("Six faces in a row or a column are the same cube, whatever pads the rows, and nothing else is one")
    func cubeStrips() throws {
        let faces = (0..<6).map { Self.face($0) }
        let map = try #require(EnvironmentMap(cubeFaces: faces))
        let column = ImageBuffer(width: 4, height: 24, format: .rgba8, pixels: faces.flatMap { $0.pixels })
        #expect(EnvironmentMap(cubeStrip: column)?.image == map.image)
        var pixels: [UInt8] = []
        for y in 0..<4 {
            for face in faces { pixels += face.pixels[y * 16..<(y + 1) * 16] }
            pixels += [9, 9, 9, 9]
        }
        let row = ImageBuffer(width: 24, height: 4, format: .rgba8, bytesPerRow: 100, pixels: pixels)
        #expect(EnvironmentMap(cubeStrip: row)?.image == map.image)
        #expect(EnvironmentMap(cubeStrip: faces[0]) == nil)
        #expect(EnvironmentMap(cubeFaces: Array(faces.dropLast())) == nil)
        #expect(EnvironmentMap(cubeFaces: faces.dropLast() + [Self.face(5, size: 8)]) == nil)
    }
}
