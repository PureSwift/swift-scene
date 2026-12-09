import SceneCore
import Zlib

/// Reads OpenEXR images into linear `rgba32Float` pixels, for high-dynamic-range environment maps.
///
/// Single-part scanline and tiled images are read, uncompressed or in the lossless RLE, ZIPS and ZIP compressions,
/// with half, float or unsigned integer channels; of a tiled image's levels, the first, at full size. `R`, `G`, `B`
/// and `A` are taken, or `Y` as grey when there's no colour; other channels and layers are skipped. Deep and
/// multi-part files, subsampled channels, and the PIZ, PXR24, B44 and DWA compressions are refused. The data window is
/// the image; rows run from its top.
public enum OpenEXRDecoder {

    static let magic: [UInt8] = [0x76, 0x2F, 0x31, 0x01]

    public static func isOpenEXR(_ bytes: [UInt8]) -> Bool {
        bytes.starts(with: magic)
    }

    struct Channel {
        var name: String
        /// 0 unsigned int, 1 half, 2 float.
        var type: Int32
        var size: Int { type == 1 ? 2 : 4 }
    }

    public static func decode(_ bytes: [UInt8]) throws(SceneFormatError) -> ImageBuffer {
        var reader = Reader(bytes: bytes)
        guard isOpenEXR(bytes) else { throw .invalidHeader("OpenEXR: no signature") }
        reader.offset = 4
        let version = try reader.uint32()
        guard version & 0xFF == 2 else { throw .unsupported("OpenEXR: version \(version & 0xFF)") }
        let tiled = version & 0x200 != 0
        if version & 0x800 != 0 { throw .unsupported("OpenEXR: deep data") }
        if version & 0x1000 != 0 { throw .unsupported("OpenEXR: multi-part files") }

        var channels: [Channel] = []
        var compression: UInt8 = 0
        var window: (xMin: Int32, yMin: Int32, xMax: Int32, yMax: Int32)?
        var tileSize: (width: Int, height: Int)?
        while true {
            let name = try reader.string()
            if name.isEmpty { break }
            let type = try reader.string()
            let size = Int(try reader.uint32())
            let end = reader.offset + size
            guard end <= bytes.count else { throw .unexpectedEndOfData(offset: reader.offset) }
            switch (name, type) {
            case ("channels", "chlist"):
                while true {
                    let channel = try reader.string()
                    if channel.isEmpty { break }
                    let pixelType = Int32(bitPattern: try reader.uint32())
                    reader.offset += 4  // pLinear and reserved
                    let xSampling = try reader.uint32(), ySampling = try reader.uint32()
                    guard (0...2).contains(pixelType) else {
                        throw .malformed("OpenEXR: channel \(channel)'s type \(pixelType)", offset: reader.offset)
                    }
                    guard xSampling == 1, ySampling == 1 else {
                        throw .unsupported("OpenEXR: subsampled channel \(channel)")
                    }
                    channels.append(Channel(name: channel, type: pixelType))
                }
            case ("compression", "compression"):
                compression = try reader.byte()
            case ("dataWindow", "box2i"):
                let values = (Int32(bitPattern: try reader.uint32()), Int32(bitPattern: try reader.uint32()),
                              Int32(bitPattern: try reader.uint32()), Int32(bitPattern: try reader.uint32()))
                window = values
            case ("tiles", "tiledesc"):
                tileSize = (Int(try reader.uint32()), Int(try reader.uint32()))
            default:
                break
            }
            reader.offset = end
        }
        guard let window else { throw .malformed("OpenEXR: no data window", offset: reader.offset) }
        guard !channels.isEmpty else { throw .malformed("OpenEXR: no channels", offset: reader.offset) }
        let width = Int(window.xMax) - Int(window.xMin) + 1, height = Int(window.yMax) - Int(window.yMin) + 1
        guard width > 0, height > 0, width <= 1 << 16, height <= 1 << 16 else {
            throw .malformed("OpenEXR: data window \(width) × \(height)", offset: nil)
        }
        let linesPerChunk: Int
        switch compression {
        case 0, 1, 2: linesPerChunk = 1
        case 3: linesPerChunk = 16
        case 4: throw .unsupported("OpenEXR: PIZ compression")
        case 5: throw .unsupported("OpenEXR: PXR24 compression")
        case 6, 7: throw .unsupported("OpenEXR: B44 compression")
        case 8, 9: throw .unsupported("OpenEXR: DWA compression")
        default: throw .malformed("OpenEXR: compression \(compression)", offset: nil)
        }

        // Where each of R, G, B and A comes from: a channel's index, or Y's for the colour without them.
        func index(_ name: String) -> Int? { channels.firstIndex { $0.name == name } }
        let luminance = index("Y")
        let sources: [Int?] = [index("R") ?? luminance, index("G") ?? luminance, index("B") ?? luminance, index("A")]
        let pixelBytes = channels.reduce(0) { $0 + $1.size }
        // For each channel, which of R, G, B and A it gives.
        let targets = channels.indices.map { channel in sources.indices.filter { sources[$0] == channel } }

        var pixels = [Float](repeating: 0, count: width * height * 4)
        if sources[3] == nil { for index in 0..<(width * height) { pixels[index * 4 + 3] = 1 } }

        // A tiled image's first level is its first tiles across and down; a scanline image's chunks are its lines,
        // a few at a time.
        let across: Int, down: Int
        if tiled {
            guard let tileSize, tileSize.width > 0, tileSize.height > 0 else {
                throw .malformed("OpenEXR: a tiled image without its tile size", offset: nil)
            }
            (across, down) = ((width + tileSize.width - 1) / tileSize.width, (height + tileSize.height - 1) / tileSize.height)
        } else {
            (across, down) = (1, (height + linesPerChunk - 1) / linesPerChunk)
        }
        let chunkCount = across * down
        // The offset table, then each chunk: where it is, its size, its data.
        let tableStart = reader.offset
        guard tableStart + chunkCount * 8 <= bytes.count else { throw .unexpectedEndOfData(offset: tableStart) }
        for chunk in 0..<chunkCount {
            reader.offset = tableStart + chunk * 8
            let start = try reader.uint64()
            guard start < UInt64(bytes.count) else { throw .malformed("OpenEXR: chunk \(chunk) past the end", offset: nil) }
            reader.offset = Int(start)
            // The chunk's place and size in the image.
            let x0: Int, y: Int, columns: Int, lines: Int
            if let tileSize, tiled {
                let tileX = Int(try reader.uint32()), tileY = Int(try reader.uint32())
                let levelX = try reader.uint32(), levelY = try reader.uint32()
                guard levelX == 0, levelY == 0, tileX < across, tileY < down else {
                    throw .malformed("OpenEXR: tile \(tileX), \(tileY) of level \(levelX), \(levelY)", offset: reader.offset)
                }
                (x0, y) = (tileX * tileSize.width, tileY * tileSize.height)
                (columns, lines) = (min(tileSize.width, width - x0), min(tileSize.height, height - y))
            } else {
                y = Int(Int32(bitPattern: try reader.uint32())) - Int(window.yMin)
                guard y >= 0, y < height else { throw .malformed("OpenEXR: chunk at line \(y)", offset: reader.offset) }
                (x0, columns, lines) = (0, width, min(linesPerChunk, height - y))
            }
            let size = Int(try reader.uint32())
            guard reader.offset + size <= bytes.count else { throw .unexpectedEndOfData(offset: reader.offset) }
            let expected = pixelBytes * columns * lines
            let packed = Array(bytes[reader.offset..<(reader.offset + size)])
            // A chunk compression didn't shrink is stored as it is.
            let data: [UInt8]
            if size == expected || compression == 0 {
                data = packed
            } else if compression == 1 {
                data = try reorder(unrunLength(packed, count: expected))
            } else {
                data = try reorder(inflate(packed, count: expected))
            }
            guard data.count == expected else {
                throw .malformed("OpenEXR: chunk \(chunk) holds \(data.count) bytes, not \(expected)", offset: nil)
            }
            place(data, into: &pixels, x0: x0, y: y, columns: columns, lines: lines, width: width, channels: channels,
                  targets: targets)
        }

        var out = [UInt8](repeating: 0, count: pixels.count * 4)
        out.withUnsafeMutableBytes { raw in
            pixels.withUnsafeBytes { raw.copyMemory(from: $0) }
        }
        return ImageBuffer(width: width, height: height, format: .rgba32Float, pixels: out)
    }

    /// A chunk's samples into the image: each line holds each channel's values in turn, in the channels' order.
    private static func place(_ data: [UInt8], into pixels: inout [Float], x0: Int, y: Int, columns: Int, lines: Int,
                              width: Int, channels: [Channel], targets: [[Int]]) {
        data.withUnsafeBufferPointer { source in
            pixels.withUnsafeMutableBufferPointer { image in
                var at = 0
                for line in 0..<lines {
                    let base = ((y + line) * width + x0) * 4
                    for (index, channel) in channels.enumerated() {
                        let size = channel.size
                        for target in targets[index] {
                            var read = at, write = base + target
                            for _ in 0..<columns {
                                image[write] = sample(source, at: read, type: channel.type)
                                read += size
                                write += 4
                            }
                        }
                        at += size * columns
                    }
                }
            }
        }
    }

    /// Every half's value, by its bits.
    private static let halves: [Float] = (0...UInt16.max).map(half)

    private static func sample(_ data: UnsafeBufferPointer<UInt8>, at index: Int, type: Int32) -> Float {
        switch type {
        case 1:
            return halves[Int(UInt16(data[index]) | UInt16(data[index + 1]) << 8)]
        case 2:
            let bits = UInt32(data[index]) | UInt32(data[index + 1]) << 8 | UInt32(data[index + 2]) << 16
                | UInt32(data[index + 3]) << 24
            return Float(bitPattern: bits)
        default:
            let value = UInt32(data[index]) | UInt32(data[index + 1]) << 8 | UInt32(data[index + 2]) << 16
                | UInt32(data[index + 3]) << 24
            return Float(value)
        }
    }

    /// A half-precision float's value.
    static func half(_ bits: UInt16) -> Float {
        let sign: UInt32 = UInt32(bits & 0x8000) << 16
        let exponent = Int(bits >> 10 & 0x1F), mantissa = UInt32(bits & 0x3FF)
        switch exponent {
        case 0:
            // Zero, or subnormal: the mantissa over 2^24.
            let value = Float(mantissa) / Float(1 << 24)
            return sign == 0 ? value : -value
        case 31:
            return Float(bitPattern: sign | 0x7F80_0000 | mantissa << 13)
        default:
            return Float(bitPattern: sign | UInt32(exponent - 15 + 127) << 23 | mantissa << 13)
        }
    }

    /// RLE: a negative count, then that many bytes as they are; otherwise one byte, repeated the count and once more.
    static func unrunLength(_ packed: [UInt8], count: Int) throws(SceneFormatError) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(count)
        var index = 0
        while index < packed.count, out.count < count {
            let run = Int(Int8(bitPattern: packed[index]))
            index += 1
            if run < 0 {
                guard index - run <= packed.count else { throw .malformed("OpenEXR: RLE ends early", offset: nil) }
                out += packed[index..<(index - run)]
                index -= run
            } else {
                guard index < packed.count else { throw .malformed("OpenEXR: RLE ends early", offset: nil) }
                out += repeatElement(packed[index], count: run + 1)
                index += 1
            }
        }
        return out
    }

    static func inflate(_ packed: [UInt8], count: Int) throws(SceneFormatError) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: count)
        let decompressor = Decompressor()
        var produced = 0
        do {
            try packed.withUnsafeBufferPointer { (input) throws(DeflateError) in
                decompressor.setInput(input)
                try out.withUnsafeMutableBufferPointer { (output) throws(DeflateError) in
                    while produced < count, !decompressor.isFinished {
                        let made = try decompressor.inflate(into: output.baseAddress! + produced, count: count - produced)
                        if made == 0 { break }
                        produced += made
                    }
                }
            }
        } catch {
            throw .malformed("OpenEXR: zlib: \(error)", offset: nil)
        }
        return Array(out[0..<produced])
    }

    /// Undoes what RLE and ZIP do before packing: each byte was stored as its difference from the one before, plus
    /// 128, and the bytes at even places were moved to the first half, those at odd places to the second.
    static func reorder(_ data: [UInt8]) -> [UInt8] {
        guard !data.isEmpty else { return data }
        let count = data.count, half = (count + 1) / 2
        return [UInt8](unsafeUninitializedCapacity: count) { out, initialized in
            data.withUnsafeBufferPointer { sums in
                // The running sum, its first half to the even places and its second to the odd.
                // Starting at 128, so the first byte, added less 128, is itself.
                var total: UInt8 = 128
                var read = sums.baseAddress!, write = out.baseAddress!
                for _ in 0..<half {
                    total = total &+ read.pointee &- 128
                    write.pointee = total
                    read += 1
                    write += 2
                }
                write = out.baseAddress! + 1
                for _ in half..<count {
                    total = total &+ read.pointee &- 128
                    write.pointee = total
                    read += 1
                    write += 2
                }
            }
            initialized = count
        }
    }

    private struct Reader {
        let bytes: [UInt8]
        var offset = 0

        mutating func byte() throws(SceneFormatError) -> UInt8 {
            guard offset < bytes.count else { throw .unexpectedEndOfData(offset: offset) }
            defer { offset += 1 }
            return bytes[offset]
        }

        mutating func uint32() throws(SceneFormatError) -> UInt32 {
            guard offset + 4 <= bytes.count else { throw .unexpectedEndOfData(offset: offset) }
            defer { offset += 4 }
            return UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8 | UInt32(bytes[offset + 2]) << 16
                | UInt32(bytes[offset + 3]) << 24
        }

        mutating func uint64() throws(SceneFormatError) -> UInt64 {
            UInt64(try uint32()) | UInt64(try uint32()) << 32
        }

        /// Text up to a zero byte, which is skipped.
        mutating func string() throws(SceneFormatError) -> String {
            let start = offset
            while offset < bytes.count, bytes[offset] != 0 { offset += 1 }
            guard offset < bytes.count else { throw .unexpectedEndOfData(offset: start) }
            defer { offset += 1 }
            return String(decoding: bytes[start..<offset], as: UTF8.self)
        }
    }
}
