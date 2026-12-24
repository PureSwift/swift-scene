import JPEG
import SceneCore

/// Lossy JPEG serialization for images that are opaque: JPEGs hold no alpha.
public enum JPEGEncoder {

    /// A baseline JPEG at a quality from 1 through 100. `keepsChroma` stores colour at full resolution, as normal maps
    /// need; otherwise it's at half. An image that's all greys is stored without colour.
    public static func encode(_ image: ImageBuffer, quality: Int, keepsChroma: Bool = false) throws(SceneFormatError) -> [UInt8] {
        let width = image.width, height = image.height, stride = image.format.bytesPerPixel
        guard width > 0, height > 0, width <= 16384, height <= 16384, image.bytesPerRow >= width * stride,
              image.bytesPerRow <= image.pixels.count / height else {
            throw .malformed("Invalid image dimensions or row storage", offset: nil)
        }
        /// Where red, green, blue and alpha are in a pixel.
        let places: (r: Int, g: Int, b: Int, a: Int?)
        switch image.format {
        case .rgba8: places = (0, 1, 2, 3)
        case .bgra8: places = (2, 1, 0, 3)
        case .argb8: places = (1, 2, 3, 0)
        case .rgb8: places = (0, 1, 2, nil)
        case .r8: places = (0, 0, 0, nil)
        case .rgb555, .rgba32Float: throw .unsupported("JPEG export of \(image.format)")
        }
        var isGrey = true
        for y in 0..<height {
            for x in 0..<width {
                let i = y * image.bytesPerRow + x * stride
                if let a = places.a, image.pixels[i + a] != 255 { throw .unsupported("JPEG export of transparent images") }
                if isGrey, image.pixels[i + places.r] != image.pixels[i + places.g] || image.pixels[i + places.r] != image.pixels[i + places.b] {
                    isGrey = false
                }
            }
        }
        var values: [UInt16] = []
        values.reserveCapacity(width * height * (isGrey ? 1 : 3))
        for y in 0..<height {
            for x in 0..<width {
                let i = y * image.bytesPerRow + x * stride
                if isGrey {
                    values.append(UInt16(image.pixels[i + places.r]))
                } else {
                    let color = JPEG.YCbCr(JPEG.RGB(image.pixels[i + places.r], image.pixels[i + places.g], image.pixels[i + places.b]))
                    values.append(UInt16(color.y))
                    values.append(UInt16(color.cb))
                    values.append(UInt16(color.cr))
                }
            }
        }
        do {
            let own = JPEG.Component.Sampling(x: isGrey || keepsChroma ? 1 : 2, y: isGrey || keepsChroma ? 1 : 2)
            let rest = JPEG.Component.Sampling(x: 1, y: 1)
            let layout = try JPEG.Layout<JPEG.Common>(
                format: isGrey ? .y(1, precision: 8) : .ycc(1, 2, 3, precision: 8), process: .baseline, width: width, height: height,
                sampling: isGrey ? [own] : [own, rest, rest], selectors: isGrey ? [0] : [0, 1, 1])
            var bytes: [UInt8] = []
            try JPEG.Data.Rectangular<JPEG.Common>(layout: layout, values: values).compress(stream: &bytes, quality: quality)
            return bytes
        } catch {
            throw .malformed("JPEG encoding failed: \(error)", offset: nil)
        }
    }
}
