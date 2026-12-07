import SceneCore

/// Reads Radiance `.hdr` images (RGBE) into linear `rgba32Float` pixels, for high-dynamic-range environment maps.
///
/// The header's lines end at a blank line; a `FORMAT` other than `32-bit_rle_rgbe` is refused. The resolution line
/// must be `-Y height +X width`, rows from the top, as nearly every file is. Scanlines are flat, in the old run-length
/// encoding, or in the adaptive one, whose rows start 2, 2 and two bytes of width and hold each channel in turn.
public enum RadianceDecoder {

    public static func isRadiance(_ bytes: [UInt8]) -> Bool {
        bytes.starts(with: Array("#?RADIANCE".utf8)) || bytes.starts(with: Array("#?RGBE".utf8))
    }

    public static func decode(_ bytes: [UInt8]) throws(SceneFormatError) -> ImageBuffer {
        var offset = 0
        func line() -> String? {
            guard offset < bytes.count else { return nil }
            let start = offset
            while offset < bytes.count, bytes[offset] != 0x0A { offset += 1 }
            let text = String(decoding: bytes[start..<offset], as: UTF8.self)
            offset += 1
            return text
        }
        guard let first = line(), first.hasPrefix("#?") else { throw .malformed("Radiance: no signature", offset: 0) }
        while let header = line(), !header.isEmpty {
            if header.hasPrefix("FORMAT="), header != "FORMAT=32-bit_rle_rgbe" {
                throw .unsupported("Radiance: \(header)")
            }
        }
        guard let resolution = line() else { throw .malformed("Radiance: no resolution", offset: offset) }
        let parts = resolution.split(separator: " ")
        guard parts.count == 4, parts[0] == "-Y", parts[2] == "+X", let height = Int(parts[1]), let width = Int(parts[3]),
              width > 0, height > 0 else {
            throw .unsupported("Radiance: resolution \(resolution)")
        }

        var rgbe = [UInt8](repeating: 0, count: width * height * 4)
        func byte() throws(SceneFormatError) -> UInt8 {
            guard offset < bytes.count else { throw .malformed("Radiance: the pixels end early", offset: offset) }
            defer { offset += 1 }
            return bytes[offset]
        }
        for y in 0..<height {
            let row = y * width * 4
            // The adaptive run-length encoding, for rows 8 to 32767 wide.
            if width >= 8, width < 32768, offset + 4 <= bytes.count, bytes[offset] == 2, bytes[offset + 1] == 2,
               bytes[offset + 2] & 0x80 == 0 {
                let encodedWidth = Int(bytes[offset + 2]) << 8 | Int(bytes[offset + 3])
                guard encodedWidth == width else { throw .malformed("Radiance: a row's width", offset: offset) }
                offset += 4
                for channel in 0..<4 {
                    var x = 0
                    while x < width {
                        var count = Int(try byte())
                        if count > 128 {
                            count -= 128
                            guard x + count <= width else { throw .malformed("Radiance: a run past a row's end", offset: offset) }
                            let value = try byte()
                            for _ in 0..<count {
                                rgbe[row + x * 4 + channel] = value
                                x += 1
                            }
                        } else {
                            guard count > 0, x + count <= width else { throw .malformed("Radiance: a run past a row's end", offset: offset) }
                            for _ in 0..<count {
                                rgbe[row + x * 4 + channel] = try byte()
                                x += 1
                            }
                        }
                    }
                }
                continue
            }
            // Flat pixels, where 1, 1, 1, n repeats the previous pixel n times, shifted by 8 more each time in a row.
            var x = 0
            var shift = 0
            while x < width {
                let pixel = [try byte(), try byte(), try byte(), try byte()]
                if pixel[0] == 1, pixel[1] == 1, pixel[2] == 1 {
                    guard x > 0 else { throw .malformed("Radiance: a repeat at a row's start", offset: offset) }
                    let count = Int(pixel[3]) << shift
                    guard x + count <= width else { throw .malformed("Radiance: a run past a row's end", offset: offset) }
                    let previous = Array(rgbe[row + (x - 1) * 4 ..< row + x * 4])
                    for _ in 0..<count {
                        rgbe.replaceSubrange(row + x * 4 ..< row + x * 4 + 4, with: previous)
                        x += 1
                    }
                    shift += 8
                } else {
                    rgbe.replaceSubrange(row + x * 4 ..< row + x * 4 + 4, with: pixel)
                    x += 1
                    shift = 0
                }
            }
        }

        var pixels = [UInt8](repeating: 0, count: width * height * 16)
        pixels.withUnsafeMutableBytes { raw in
            for index in 0..<(width * height) {
                let e = rgbe[index * 4 + 3]
                // Each channel is its mantissa, over 256, times 2 to the exponent less 128.
                let scale: Float = e == 0 ? 0 : Float(sign: .plus, exponent: Int(e) - 136, significand: 1)
                let color = SIMD4(Float(rgbe[index * 4]) * scale, Float(rgbe[index * 4 + 1]) * scale,
                                  Float(rgbe[index * 4 + 2]) * scale, 1)
                for channel in 0..<4 { raw.storeBytes(of: color[channel], toByteOffset: index * 16 + channel * 4, as: Float.self) }
            }
        }
        return ImageBuffer(width: width, height: height, format: .rgba32Float, pixels: pixels)
    }
}
