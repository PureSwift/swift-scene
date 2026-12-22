import SceneCore

/// What lights an `ARView` that's given nothing to be lit by: a studio, dark above and grey below, with a big soft lamp
/// high behind the camera and smaller ones around. Its lamps were placed and their brightness set by fitting them to how
/// RealityKit 27 lights balls on a Mac: a matte one, one of clear metal and one of rough metal, seen from six sides. The
/// room's own shapes, which only a mirror shows, aren't here.
enum StudioEnvironment {

    /// The studio's light, made once.
    static let lighting = EnvironmentLighting(map: EnvironmentMap(image: image(width: 128, height: 64)))

    private struct Lamp {
        /// Toward it, unit length.
        var direction: SIMD3<Float>
        /// How narrow it is: its light falls off by `exp(sharpness * (cosine - 1))`.
        var sharpness: Float
        var brightness: Float

        /// A lamp in a direction in degrees, turned from +z toward +x, then raised.
        init(turned: Float, raised: Float, sharpness: Float, brightness: Float) {
            let turn = turned * .pi / 180, raise = raised * .pi / 180
            direction = SIMD3(Elementary.cos(raise) * Elementary.sin(turn), Elementary.sin(raise),
                              Elementary.cos(raise) * Elementary.cos(turn))
            self.sharpness = sharpness
            self.brightness = brightness
        }
    }

    private static let lamps = [
        Lamp(turned: -24.8, raised: 36.7, sharpness: 25.8, brightness: 14.3),
        Lamp(turned: 32.7, raised: 34.9, sharpness: 98.5, brightness: 5.64),
        Lamp(turned: 161.1, raised: 44.9, sharpness: 25.8, brightness: 2.35),
        Lamp(turned: 89.5, raised: 19, sharpness: 14.1, brightness: 0.87),
        Lamp(turned: -137, raised: 31.6, sharpness: 25.7, brightness: 3.23),
    ]

    /// How bright the room is above and below, between its lamps.
    private static let above: Float = 0.093, below: Float = 0.461

    private static let e: Float = 2.7182818

    /// The linear light from a direction, the same in red, green and blue.
    static func light(from direction: SIMD3<Float>) -> Float {
        // The floor comes in from a little below level.
        let f = min(max((-direction.y - 0.1) / 0.4, 0), 1), floor = f * f * (3 - 2 * f)
        return lamps.reduce(above + (below - above) * floor) { sum, lamp in
            sum + lamp.brightness * Elementary.pow(e, lamp.sharpness * (lamp.direction.dot(direction) - 1))
        }
    }

    private static func image(width: Int, height: Int) -> ImageBuffer {
        var values: [Float] = []
        values.reserveCapacity(width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let place = SIMD2((Float(x) + 0.5) / Float(width), (Float(y) + 0.5) / Float(height))
                let light = light(from: EnvironmentMap.direction(at: place))
                values += [light, light, light, 1]
            }
        }
        return ImageBuffer(width: width, height: height, format: .rgba32Float, pixels: values.withUnsafeBytes { Array($0) })
    }
}
