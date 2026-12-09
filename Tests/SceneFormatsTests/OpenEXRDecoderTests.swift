import Testing
import SceneCore
@testable import SceneFormats

/// OpenEXR images: their header, their scanlines uncompressed or RLE, ZIPS or ZIP compressed, and their channels.
@Suite("OpenEXR images")
struct OpenEXRDecoderTests {

    /// Pixel types: 0 unsigned int, 1 half, 2 float.
    struct Channel {
        var name: String
        var type: Int32
    }

    /// A single-part file, its channels in name order, each line's samples from `value`: in scanlines, or in tiles of
    /// that size, one level.
    static func file(width: Int, height: Int, yMin: Int32 = 0, channels: [Channel], compression: UInt8,
                     version: UInt32 = 2, tile: (width: Int, height: Int)? = nil, storedRaw: Bool = false,
                     value: (String, Int, Int) -> Float) -> [UInt8] {
        let channels = channels.sorted { $0.name < $1.name }
        var bytes: [UInt8] = [0x76, 0x2F, 0x31, 0x01] + le(version | (tile == nil ? 0 : 0x200))
        func attribute(_ name: String, _ type: String, _ data: [UInt8]) {
            bytes += Array(name.utf8) + [0] + Array(type.utf8) + [0] + le(UInt32(data.count)) + data
        }
        var list: [UInt8] = []
        for channel in channels {
            list += Array(channel.name.utf8) + [0] + le(UInt32(bitPattern: channel.type)) + [0, 0, 0, 0] + le(1) + le(1)
        }
        attribute("channels", "chlist", list + [0])
        attribute("compression", "compression", [compression])
        let box = le(0) + le(UInt32(bitPattern: yMin)) + le(UInt32(width - 1)) + le(UInt32(bitPattern: yMin + Int32(height) - 1))
        attribute("dataWindow", "box2i", box)
        attribute("displayWindow", "box2i", box)
        attribute("lineOrder", "lineOrder", [0])
        attribute("pixelAspectRatio", "float", le(Float(1).bitPattern))
        attribute("screenWindowCenter", "v2f", le(0) + le(0))
        attribute("screenWindowWidth", "float", le(Float(1).bitPattern))
        if let tile { attribute("tiles", "tiledesc", le(UInt32(tile.width)) + le(UInt32(tile.height)) + [0]) }
        bytes.append(0)

        // Each chunk's place: its first column and line, and how many of each.
        let linesPerChunk = compression == 3 ? 16 : 1
        var places: [(x: Int, y: Int, columns: Int, lines: Int)] = []
        if let tile {
            for y in stride(from: 0, to: height, by: tile.height) {
                for x in stride(from: 0, to: width, by: tile.width) {
                    places.append((x, y, min(tile.width, width - x), min(tile.height, height - y)))
                }
            }
        } else {
            for y in stride(from: 0, to: height, by: linesPerChunk) {
                places.append((0, y, width, min(linesPerChunk, height - y)))
            }
        }
        let chunkCount = places.count
        var chunks: [[UInt8]] = []
        for place in places {
            var raw: [UInt8] = []
            for y in place.y..<(place.y + place.lines) {
                for channel in channels {
                    for x in place.x..<(place.x + place.columns) {
                        let v = value(channel.name, x, y)
                        switch channel.type {
                        case 1: raw += le16(half(v))
                        case 2: raw += le(v.bitPattern)
                        default: raw += le(UInt32(v))
                        }
                    }
                }
            }
            let data: [UInt8]
            if storedRaw || compression == 0 {
                data = raw
            } else if compression == 1 {
                data = runLength(predict(raw))
            } else {
                data = zlibStored(predict(raw))
            }
            if let tile {
                chunks.append(le(UInt32(place.x / tile.width)) + le(UInt32(place.y / tile.height)) + le(0) + le(0)
                              + le(UInt32(data.count)) + data)
            } else {
                chunks.append(le(UInt32(bitPattern: yMin + Int32(place.y))) + le(UInt32(data.count)) + data)
            }
        }
        var at = bytes.count + chunkCount * 8
        for chunk in chunks {
            bytes += le(UInt32(at)) + le(0)
            at += chunk.count
        }
        for chunk in chunks { bytes += chunk }
        return bytes
    }

    static func le(_ value: UInt32) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) } }
    static func le16(_ value: UInt16) -> [UInt8] { [UInt8(value & 0xFF), UInt8(value >> 8)] }

    /// A normal number's, or zero's, half-precision bits.
    static func half(_ value: Float) -> UInt16 {
        guard value != 0 else { return 0 }
        let bits = value.bitPattern
        let sign = UInt16(bits >> 16 & 0x8000)
        let exponent = Int(bits >> 23 & 0xFF) - 127 + 15
        return sign | UInt16(exponent) << 10 | UInt16(bits >> 13 & 0x3FF)
    }

    /// What OpenEXR does before RLE and ZIP: even places' bytes then odd places', each stored as its difference from
    /// the one before, plus 128.
    static func predict(_ raw: [UInt8]) -> [UInt8] {
        let split = raw.indices.filter { $0 % 2 == 0 }.map { raw[$0] } + raw.indices.filter { $0 % 2 == 1 }.map { raw[$0] }
        return split.indices.map { $0 == 0 ? split[0] : split[$0] &- split[$0 - 1] &+ 128 }
    }

    /// Runs of three or more as a count and a byte; the rest as literals.
    static func runLength(_ data: [UInt8]) -> [UInt8] {
        var out: [UInt8] = []
        var index = 0
        while index < data.count {
            var run = 1
            while index + run < data.count, run < 128, data[index + run] == data[index] { run += 1 }
            if run >= 3 {
                out += [UInt8(run - 1), data[index]]
                index += run
            } else {
                var end = index
                while end < data.count, end - index < 127 {
                    if end + 2 < data.count, data[end] == data[end + 1], data[end] == data[end + 2] { break }
                    end += 1
                }
                end = max(end, index + 1)
                out += [UInt8(bitPattern: Int8(-(end - index)))] + data[index..<end]
                index = end
            }
        }
        return out
    }

    /// A zlib stream of stored deflate blocks.
    static func zlibStored(_ data: [UInt8]) -> [UInt8] {
        var out: [UInt8] = [0x78, 0x01]
        var index = 0
        repeat {
            let count = min(65_535, data.count - index)
            let final: UInt8 = index + count == data.count ? 1 : 0
            out += [final] + le16(UInt16(count)) + le16(~UInt16(count)) + data[index..<(index + count)]
            index += count
        } while index < data.count
        var a: UInt32 = 1, b: UInt32 = 0
        for byte in data {
            a = (a + UInt32(byte)) % 65_521
            b = (b + a) % 65_521
        }
        let adler = b << 16 | a
        return out + [UInt8(adler >> 24), UInt8(adler >> 16 & 0xFF), UInt8(adler >> 8 & 0xFF), UInt8(adler & 0xFF)]
    }

    static func floats(_ image: ImageBuffer) -> [SIMD4<Float>] {
        image.pixels.withUnsafeBytes { raw in
            (0..<(image.width * image.height)).map { index in
                SIMD4((0..<4).map { raw.loadUnaligned(fromByteOffset: index * 16 + $0 * 4, as: Float.self) })
            }
        }
    }

    /// Values every pixel type holds exactly; the first channels' have low bits set, so every byte of a chunk counts.
    static func color(_ name: String, _ x: Int, _ y: Int) -> Float {
        switch name {
        case "R": Float(x + 1)
        case "G": Float(y) / 4
        case "B": Float(x * y) / 64 + 0.5 + 1.0 / 1024
        default: y % 2 == 0 ? 1 + 1.0 / 1024 : 0.5
        }
    }

    static let rgba = ["A", "B", "G", "R"].map { Channel(name: $0, type: 1) }

    static func expect(_ image: ImageBuffer, width: Int, height: Int, alpha: Bool) {
        #expect(image.width == width && image.height == height && image.format == .rgba32Float)
        let pixels = floats(image)
        for y in 0..<height {
            for x in 0..<width {
                let expected = SIMD4(color("R", x, y), color("G", x, y), color("B", x, y), alpha ? color("A", x, y) : 1)
                #expect(pixels[y * width + x] == expected, "pixel \(x), \(y)")
            }
        }
    }

    @Test("Uncompressed half channels read into linear RGBA, rows from the data window's top")
    func uncompressed() throws {
        let bytes = Self.file(width: 3, height: 4, yMin: -7, channels: Self.rgba, compression: 0, value: Self.color)
        #expect(OpenEXRDecoder.isOpenEXR(bytes))
        Self.expect(try OpenEXRDecoder.decode(bytes), width: 3, height: 4, alpha: true)
    }

    @Test("RLE, ZIPS and ZIP chunks unpack, and colour without alpha is opaque", arguments: [1, 2, 3] as [UInt8])
    func compressed(_ compression: UInt8) throws {
        let channels = ["B", "G", "R"].map { Channel(name: $0, type: compression == 3 ? 2 : 1) }
        // ZIP's chunks are 16 lines: 20 lines are a full chunk and a short one.
        let bytes = Self.file(width: 5, height: 20, channels: channels, compression: compression, value: Self.color)
        Self.expect(try OpenEXRDecoder.decode(bytes), width: 5, height: 20, alpha: false)
    }

    @Test("Tiles fill the image, those at the right and bottom edges cut short", arguments: [0, 2, 3] as [UInt8])
    func tiled(_ compression: UInt8) throws {
        let bytes = Self.file(width: 7, height: 5, channels: Self.rgba, compression: compression, tile: (3, 2),
                              value: Self.color)
        Self.expect(try OpenEXRDecoder.decode(bytes), width: 7, height: 5, alpha: true)
    }

    @Test("A chunk that compression didn't shrink is stored as it is")
    func storedRaw() throws {
        let bytes = Self.file(width: 3, height: 20, channels: Self.rgba, compression: 3, storedRaw: true, value: Self.color)
        Self.expect(try OpenEXRDecoder.decode(bytes), width: 3, height: 20, alpha: true)
    }

    @Test("Luminance alone is grey; unsigned integers are their values; other layers are skipped")
    func luminance() throws {
        let channels = [Channel(name: "Y", type: 2), Channel(name: "count", type: 0), Channel(name: "depth.Z", type: 2)]
        let bytes = Self.file(width: 2, height: 2, channels: channels, compression: 0) { name, x, y in
            name == "Y" ? Float(x + 2 * y) / 2 : 7
        }
        let pixels = Self.floats(try OpenEXRDecoder.decode(bytes))
        #expect(pixels == [SIMD4(0, 0, 0, 1), SIMD4(0.5, 0.5, 0.5, 1), SIMD4(1, 1, 1, 1), SIMD4(1.5, 1.5, 1.5, 1)])
    }

    @Test("Halves: normal, negative, subnormal and infinite")
    func halves() {
        #expect(OpenEXRDecoder.half(0x3C00) == 1)
        #expect(OpenEXRDecoder.half(0xC000) == -2)
        #expect(OpenEXRDecoder.half(0x7BFF) == 65_504)
        #expect(OpenEXRDecoder.half(0x0001) == Float(1) / Float(1 << 24))
        #expect(OpenEXRDecoder.half(0x7C00) == .infinity)
        #expect(OpenEXRDecoder.half(0x7E00).isNaN)
    }

    @Test("Multi-part files, PIZ, and files without the signature are refused; the texture loader reads the rest")
    func refusals() throws {
        let parts = Self.file(width: 2, height: 2, channels: Self.rgba, compression: 0, version: 0x1002, value: Self.color)
        #expect(throws: SceneFormatError.unsupported("OpenEXR: multi-part files")) { try OpenEXRDecoder.decode(parts) }
        let piz = Self.file(width: 2, height: 2, channels: Self.rgba, compression: 4, storedRaw: true, value: Self.color)
        #expect(throws: SceneFormatError.unsupported("OpenEXR: PIZ compression")) { try OpenEXRDecoder.decode(piz) }
        #expect(throws: SceneFormatError.invalidHeader("OpenEXR: no signature")) { try OpenEXRDecoder.decode([1, 2, 3, 4]) }
        let bytes = Self.file(width: 3, height: 4, channels: Self.rgba, compression: 2, value: Self.color)
        Self.expect(try #require(TextureImageLoader.decode(bytes)), width: 3, height: 4, alpha: true)
    }
}
