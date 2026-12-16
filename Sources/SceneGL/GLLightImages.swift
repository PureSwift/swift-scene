import SceneCore

/// The images that a surface's lights shine through, side by side in one image, for there's a texture unit for one.
struct GLLightImages {

    /// The most texels across it and down: what every OpenGL ES 3.0 has. Larger images are halved until they fit.
    static let maximumSize = 2048

    /// Each image once, in order.
    let sources: [TextureSource]
    let image: ImageBuffer
    /// Where each is, from its own coordinates: its left and top, then its width and height.
    let tiles: [SIMD4<Float>]

    /// Nil where they're empty.
    init?(_ images: [(source: TextureSource, image: ImageBuffer)], maximumSize: Int = Self.maximumSize) {
        guard !images.isEmpty, images.allSatisfy({ $0.image.width > 0 && $0.image.height > 0 }) else { return nil }
        // Bytes stay bytes; floats among them make all of them floats.
        let isFloat = images.contains { $0.image.format == .rgba32Float }
        let channels = 4
        var parts = images.map { (width: $0.image.width, height: $0.image.height, texels: Self.texels(of: $0.image)) }
        var layout = Self.layout(parts.map { ($0.width, $0.height) }, maximumSize)
        while layout == nil {
            // The largest first, so that small ones keep what they have.
            let largest = parts.indices.max { max(parts[$0].width, parts[$0].height) < max(parts[$1].width, parts[$1].height) }!
            parts[largest] = Self.halved(parts[largest])
            layout = Self.layout(parts.map { ($0.width, $0.height) }, maximumSize)
        }
        guard let (width, height, origins) = layout else { return nil }
        var texels = [Float](repeating: 0, count: width * height * channels)
        for (part, origin) in zip(parts, origins) {
            for y in 0..<part.height {
                let from = y * part.width * channels, to = ((origin.y + y) * width + origin.x) * channels
                texels.replaceSubrange(to ..< to + part.width * channels, with: part.texels[from ..< from + part.width * channels])
            }
        }
        sources = images.map { $0.source }
        image = isFloat
            ? ImageBuffer(width: width, height: height, format: .rgba32Float, pixels: texels.withUnsafeBytes { Array($0) })
            : ImageBuffer(width: width, height: height, format: .rgba8, pixels: texels.map { UInt8(min(max($0, 0), 1) * 255 + 0.5) })
        tiles = zip(parts, origins).map { part, origin in
            SIMD4(Float(origin.x) / Float(width), Float(origin.y) / Float(height), Float(part.width) / Float(width), Float(part.height) / Float(height))
        }
    }

    /// Places for them in rows, from the left; nil if they don't fit.
    private static func layout(_ sizes: [(width: Int, height: Int)], _ maximumSize: Int) -> (Int, Int, [(x: Int, y: Int)])? {
        var origins: [(x: Int, y: Int)] = []
        var x = 0, y = 0, row = 0, width = 0
        for size in sizes {
            guard size.width <= maximumSize else { return nil }
            if x + size.width > maximumSize {
                (x, y, row) = (0, y + row, 0)
            }
            origins.append((x, y))
            x += size.width
            row = max(row, size.height)
            width = max(width, x)
        }
        return y + row <= maximumSize ? (width, y + row, origins) : nil
    }

    /// Four floats a texel.
    private static func texels(of image: ImageBuffer) -> [Float] {
        var result: [Float] = []
        result.reserveCapacity(image.width * image.height * 4)
        image.pixels.withUnsafeBytes { bytes in
            for y in 0..<image.height {
                for x in 0..<image.width {
                    let at = y * image.bytesPerRow + x * image.format.bytesPerPixel
                    func byte(_ i: Int) -> Float { Float(bytes[at + i]) / 255 }
                    switch image.format {
                    case .rgba8: result += [byte(0), byte(1), byte(2), byte(3)]
                    case .bgra8: result += [byte(2), byte(1), byte(0), byte(3)]
                    case .argb8: result += [byte(1), byte(2), byte(3), byte(0)]
                    case .rgb8: result += [byte(0), byte(1), byte(2), 1]
                    // As a texture of one channel's read.
                    case .r8: result += [byte(0), 0, 0, 1]
                    case .rgb555:
                        let value = UInt16(bytes[at]) << 8 | UInt16(bytes[at + 1])
                        func five(_ shift: UInt16) -> Float { Float(value >> shift & 0x1F) / 31 }
                        result += [five(10), five(5), five(0), 1]
                    case .rgba32Float:
                        for i in 0..<4 { result.append(bytes.loadUnaligned(fromByteOffset: at + i * 4, as: Float.self)) }
                    }
                }
            }
        }
        return result
    }

    private static func halved(_ part: (width: Int, height: Int, texels: [Float])) -> (width: Int, height: Int, texels: [Float]) {
        let width = max(part.width / 2, 1), height = max(part.height / 2, 1)
        var texels: [Float] = []
        texels.reserveCapacity(width * height * 4)
        for y in 0..<height {
            let up = min(y * 2, part.height - 1) * part.width, down = min(y * 2 + 1, part.height - 1) * part.width
            for x in 0..<width {
                let left = min(x * 2, part.width - 1), right = min(x * 2 + 1, part.width - 1)
                for channel in 0..<4 {
                    let sum = part.texels[(up + left) * 4 + channel] + part.texels[(up + right) * 4 + channel]
                        + part.texels[(down + left) * 4 + channel] + part.texels[(down + right) * 4 + channel]
                    texels.append(sum / 4)
                }
            }
        }
        return (width, height, texels)
    }
}
