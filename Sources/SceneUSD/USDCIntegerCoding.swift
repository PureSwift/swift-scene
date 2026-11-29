import SceneFormats

/// Crate integer coding: LZ4, then two-bit delta widths and a common delta.
/// Format reference: OpenUSD v26.11 pxr/usd/sdf/integerCoding.cpp.
enum USDCIntegerCoding {
    static func decode32(_ compressed: ArraySlice<UInt8>, count: Int,
                         maximumCount: Int = 16 * 1024 * 1024) throws(SceneFormatError) -> [UInt32] {
        guard count >= 0, count <= maximumCount, count <= (Int.max - 7) / 5 else {
            throw .malformed("USDC integer count exceeds limit", offset: nil)
        }
        let codeBytes = (count + 3) / 4
        let bound = count == 0 ? 0 : 4 + codeBytes + count * 4
        let decoded = try USDCCompression.decode(compressed, maximumSize: bound)
        var reader = USDCBinaryReader(bytes: decoded[...])
        if count == 0 {
            try reader.finish()
            return []
        }
        let common = try reader.uint32()
        let codes = try reader.read(codeBytes)
        var previous: UInt32 = 0
        var result: [UInt32] = []
        for index in 0..<count {
            let code = (codes[codes.startIndex + index / 4] >> ((index % 4) * 2)) & 3
            let delta: UInt32
            switch code {
            case 0: delta = common
            case 1: delta = UInt32(bitPattern: Int32(Int8(bitPattern: try reader.uint8())))
            case 2: delta = UInt32(bitPattern: Int32(Int16(bitPattern: try reader.uint16())))
            default: delta = try reader.uint32()
            }
            // Delta coding operates on 32-bit bit patterns, including the -1 sentinel.
            previous = previous &+ delta
            result.append(previous)
        }
        try reader.finish()
        return result
    }
}
