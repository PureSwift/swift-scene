/// Cube maps, as SceneKit and Metal lay them out, made into the equirectangular maps the renderers read.
public extension EnvironmentMap {

    /// A map of six square images of one size, in a left-handed cube's order: right, left, top, bottom, front, back
    /// (+x, −x, +y, −y, +z, −z). Seen from inside, each is upright, the front one ahead along the world's −z and the
    /// top and bottom ones as they come into view looking up and down from it. Nil when they aren't six such images.
    ///
    /// Faces in the world's own directions, as RealityKit's, are read so when `isWorldAligned`: the fifth is behind, at +z,
    /// the sixth ahead, and each is as Metal samples it, mirrored when seen from inside.
    ///
    /// The map is four times as wide as a face, so it keeps the faces' detail, up to 4096 across.
    init?(key: ResourceKey = .unique(), cubeFaces faces: [ImageBuffer], isWorldAligned: Bool = false) {
        guard faces.count == 6, let size = faces.first?.width, size > 0,
              faces.allSatisfy({ $0.width == size && $0.height == size }) else { return nil }
        let pixels = faces.map { Self.linearPixels(of: $0) }
        let width = min(max(size * 4, 256), 4096), height = width / 2
        let isFloat = faces.contains { $0.format == .rgba32Float }

        /// The light of a face at a point of it, from 0 to 1 across and down, between its nearest four pixels.
        func sample(_ face: Int, _ u: Float, _ v: Float) -> SIMD3<Float> {
            let last = Float(size - 1)
            let x = min(max(u * Float(size) - 0.5, 0), last), y = min(max(v * Float(size) - 0.5, 0), last)
            let x0 = Int(x), y0 = Int(y)
            let x1 = min(x0 + 1, size - 1), y1 = min(y0 + 1, size - 1)
            let fx = x - Float(x0), fy = y - Float(y0)
            let face = pixels[face]
            let top = face[y0 * size + x0] * (1 - fx) + face[y0 * size + x1] * fx
            let bottom = face[y1 * size + x0] * (1 - fx) + face[y1 * size + x1] * fx
            let light = top * (1 - fy) + bottom * fy
            return SIMD3(light.x, light.y, light.z)
        }

        func place(_ d: SIMD3<Float>) -> (face: Int, u: Float, v: Float) {
            Self.cubeCoordinates(of: isWorldAligned ? SIMD3(d.x, d.y, -d.z) : d)
        }

        let image: ImageBuffer
        if isFloat {
            var bytes = [UInt8](repeating: 0, count: width * height * 16)
            bytes.withUnsafeMutableBytes { raw in
                Self.eachDirection(width: width, height: height) { pixel, direction in
                    let place = place(direction)
                    let light = sample(place.face, place.u, place.v)
                    raw.storeBytes(of: light.x, toByteOffset: pixel * 16, as: Float.self)
                    raw.storeBytes(of: light.y, toByteOffset: pixel * 16 + 4, as: Float.self)
                    raw.storeBytes(of: light.z, toByteOffset: pixel * 16 + 8, as: Float.self)
                    raw.storeBytes(of: Float(1), toByteOffset: pixel * 16 + 12, as: Float.self)
                }
            }
            image = ImageBuffer(width: width, height: height, format: .rgba32Float, pixels: bytes)
        } else {
            // Steps finer than a byte's even where sRGB is steepest.
            let steps = 8191
            let table = (0...steps).map { step -> UInt8 in
                let c = Float(step) / Float(steps)
                let encoded = c <= 0.0031308 ? c * 12.92 : 1.055 * Elementary.pow(c, 1 / 2.4) - 0.055
                return UInt8(min(max(encoded, 0), 1) * 255 + 0.5)
            }
            func byte(_ light: Float) -> UInt8 { table[Int(min(max(light, 0), 1) * Float(steps) + 0.5)] }
            var bytes = [UInt8](repeating: 255, count: width * height * 4)
            bytes.withUnsafeMutableBufferPointer { raw in
                Self.eachDirection(width: width, height: height) { pixel, direction in
                    let place = place(direction)
                    let light = sample(place.face, place.u, place.v)
                    raw[pixel * 4] = byte(light.x)
                    raw[pixel * 4 + 1] = byte(light.y)
                    raw[pixel * 4 + 2] = byte(light.z)
                }
            }
            image = ImageBuffer(width: width, height: height, format: .rgba8, pixels: bytes)
        }
        self.init(key: key, image: image)
    }

    /// A map of a cube's six faces in one image, side by side or one above the other, in `init(cubeFaces:)`'s order.
    /// Nil when the image isn't six times as long one way as the other.
    init?(key: ResourceKey = .unique(), cubeStrip image: ImageBuffer) {
        let size = min(image.width, image.height)
        guard size > 0, max(image.width, image.height) == size * 6 else { return nil }
        let isRow = image.width > image.height
        let bytesPerRow = size * image.format.bytesPerPixel
        self.init(key: key, cubeFaces: (0..<6).map { face in
            var pixels: [UInt8] = []
            pixels.reserveCapacity(bytesPerRow * size)
            for y in 0..<size {
                let start = (isRow ? y : y + face * size) * image.bytesPerRow + (isRow ? face * bytesPerRow : 0)
                pixels += image.pixels[start..<start + bytesPerRow]
            }
            return ImageBuffer(width: size, height: size, format: image.format, pixels: pixels)
        })
    }

    /// The cube's face a world direction meets, and where on it, from 0 to 1 across and down.
    internal static func cubeCoordinates(of d: SIMD3<Float>) -> (face: Int, u: Float, v: Float) {
        let (x, y, z) = (abs(d.x), abs(d.y), abs(d.z))
        // Across to the right and up, as the face is seen from inside.
        let face: Int, right: Float, up: Float, ahead: Float
        if x >= y, x >= z {
            (face, right, up, ahead) = d.x > 0 ? (0, d.z, d.y, x) : (1, -d.z, d.y, x)
        } else if y >= z {
            (face, right, up, ahead) = d.y > 0 ? (2, d.x, d.z, y) : (3, d.x, -d.z, y)
        } else {
            (face, right, up, ahead) = d.z < 0 ? (4, d.x, d.y, z) : (5, -d.x, d.y, z)
        }
        return (face, (right / ahead + 1) / 2, (1 - up / ahead) / 2)
    }

    /// Calls back with each pixel of an equirectangular image and the direction through its middle.
    private static func eachDirection(width: Int, height: Int, _ body: (Int, SIMD3<Float>) -> Void) {
        let headings = (0..<width).map { x -> SIMD2<Float> in
            let phi = ((Float(x) + 0.5) / Float(width) - 0.5) * 2 * .pi
            return SIMD2(Elementary.sin(phi), -Elementary.cos(phi))
        }
        for y in 0..<height {
            let theta = (Float(y) + 0.5) / Float(height) * .pi
            let (s, c) = (Elementary.sin(theta), Elementary.cos(theta))
            for x in 0..<width {
                body(y * width + x, SIMD3(headings[x].x * s, c, headings[x].y * s))
            }
        }
    }
}
