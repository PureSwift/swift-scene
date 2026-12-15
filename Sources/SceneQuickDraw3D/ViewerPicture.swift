// Macintosh pictures of what a 3D Viewer shows.

import SceneCore

extension Q3Viewer {

    /// An image as a version 2 Macintosh picture, at 72 dots an inch: what a `PicHandle` or a `'PICT'` scrap holds,
    /// from "Appendix A: Picture Opcodes" in Inside Macintosh: Imaging With QuickDraw. Its pixels are direct, each
    /// row's colours packed apart.
    public static func macintoshPicture(of image: ImageBuffer) -> [UInt8] {
        precondition(image.format == .rgba8, "an RGBA image")
        var picture: [UInt8] = []
        func short(_ value: Int) -> [UInt8] { [UInt8(truncatingIfNeeded: value >> 8), UInt8(truncatingIfNeeded: value)] }
        func long(_ value: Int) -> [UInt8] { short(value >> 16) + short(value) }
        // A picture's coordinates and row bytes are 16 bits, with two bits of the row bytes' spoken for.
        let width = min(image.width, 0x3FFF / 4), height = min(image.height, 0x7FFF)
        let frame = short(0) + short(0) + short(height) + short(width)
        let resolution = long(72 << 16)

        picture += short(0) + frame
        picture += short(0x0011) + short(0x02FF)
        picture += short(0x0C00) + short(-2) + short(0) + resolution + resolution + frame + long(0)
        picture += short(0x001E)
        picture += short(0x0001) + short(10) + frame

        let rowBytes = width * 4
        // DirectBitsRect: a pixel map without its colour table, where its pixels come from and go, and how.
        picture += short(0x009A) + long(0xFF) + short(rowBytes | 0x8000) + frame
        picture += short(0) + short(4) + long(0) + resolution + resolution
        picture += short(16) + short(32) + short(3) + short(8) + long(0) + long(0) + long(0)
        picture += frame + frame + short(0)
        for row in 0..<height {
            var packed: [UInt8] = []
            for channel in 0..<3 {
                let line = (0..<width).map { image.pixels[row * image.bytesPerRow + $0 * 4 + channel] }
                packed += packBits(line)
            }
            picture += rowBytes > 250 ? short(packed.count) : [UInt8(packed.count)]
            picture += packed
        }
        // Opcodes start on even bytes.
        if picture.count % 2 == 1 { picture.append(0) }
        picture += short(0x00FF)
        picture.replaceSubrange(0..<2, with: short(picture.count))
        return picture
    }

    /// The Toolbox's `PackBits`: runs of one byte, and runs of bytes as they are, each up to 128 long.
    static func packBits(_ bytes: [UInt8]) -> [UInt8] {
        var packed: [UInt8] = [], at = 0
        func runLength(_ start: Int) -> Int {
            var end = start + 1
            while end < bytes.count, end - start < 128, bytes[end] == bytes[start] { end += 1 }
            return end - start
        }
        while at < bytes.count {
            let run = runLength(at)
            if run >= 3 {
                packed += [UInt8(257 - run), bytes[at]]
                at += run
                continue
            }
            let start = at
            while at < bytes.count, at - start < 128, runLength(at) < 3 { at += 1 }
            packed.append(UInt8(at - start - 1))
            packed += bytes[start..<at]
        }
        return packed
    }
}
