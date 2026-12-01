import SceneFormats

/// Crate integer coding: LZ4, then two-bit delta widths and a common delta.
/// Format reference: OpenUSD v26.11 pxr/usd/sdf/integerCoding.cpp.
package enum USDCIntegerCoding {
    /// `values` coded as `decode32` reads them: each the delta from the one before, the most common delta as code 0,
    /// others as the narrowest of 8, 16 or 32 bits; then compressed.
    package static func encode32(_ values: [UInt32]) -> [UInt8] {
        guard !values.isEmpty else { return USDCCompression.encode([]) }
        var deltas: [Int32] = []
        var previous: UInt32 = 0
        for value in values {
            deltas.append(Int32(bitPattern: value &- previous))
            previous = value
        }
        let common = mostCommon(deltas)
        var codes = [UInt8](repeating: 0, count: (values.count + 3) / 4)
        var rest: [UInt8] = []
        for (index, delta) in deltas.enumerated() {
            let code: UInt8
            if delta == common {
                code = 0
            } else if let narrow = Int8(exactly: delta) {
                code = 1
                rest.append(UInt8(bitPattern: narrow))
            } else if let narrow = Int16(exactly: delta) {
                code = 2
                append(UInt16(bitPattern: narrow), to: &rest)
            } else {
                code = 3
                append(UInt32(bitPattern: delta), to: &rest)
            }
            codes[index / 4] |= code << ((index % 4) * 2)
        }
        var encoded: [UInt8] = []
        append(UInt32(bitPattern: common), to: &encoded)
        return USDCCompression.encode(encoded + codes + rest)
    }

    private static func mostCommon(_ deltas: [Int32]) -> Int32 {
        var counts: [Int32: Int] = [:]
        for delta in deltas { counts[delta, default: 0] += 1 }
        // The smallest of the most common, so the choice doesn't depend on hashing.
        return counts.max { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }!.key
    }

    private static func append<T: FixedWidthInteger>(_ value: T, to bytes: inout [UInt8]) {
        withUnsafeBytes(of: value.littleEndian) { bytes.append(contentsOf: $0) }
    }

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

    /// The 64-bit variant: the same layout with 16-, 32- and 64-bit deltas and a 64-bit common value.
    static func decode64(_ compressed: ArraySlice<UInt8>, count: Int,
                         maximumCount: Int = 16 * 1024 * 1024) throws(SceneFormatError) -> [UInt64] {
        guard count >= 0, count <= maximumCount, count <= (Int.max - 15) / 9 else {
            throw .malformed("USDC integer count exceeds limit", offset: nil)
        }
        let codeBytes = (count + 3) / 4
        let bound = count == 0 ? 0 : 8 + codeBytes + count * 8
        let decoded = try USDCCompression.decode(compressed, maximumSize: bound)
        var reader = USDCBinaryReader(bytes: decoded[...])
        if count == 0 {
            try reader.finish()
            return []
        }
        let common = try reader.uint64()
        let codes = try reader.read(codeBytes)
        var previous: UInt64 = 0
        var result: [UInt64] = []
        result.reserveCapacity(count)
        for index in 0..<count {
            let code = (codes[codes.startIndex + index / 4] >> ((index % 4) * 2)) & 3
            let delta: UInt64
            switch code {
            case 0: delta = common
            case 1: delta = UInt64(bitPattern: Int64(Int16(bitPattern: try reader.uint16())))
            case 2: delta = UInt64(bitPattern: Int64(Int32(bitPattern: try reader.uint32())))
            default: delta = try reader.uint64()
            }
            // Deltas wrap modulo 2^64, as the encoder's signed differences do.
            previous = previous &+ delta
            result.append(previous)
        }
        try reader.finish()
        return result
    }
}
