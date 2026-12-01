import SceneFormats

/// Pure-Swift LZ4 block coding with the chunk envelope used by TfFastCompression.
/// Format reference: OpenUSD v26.11 pxr/base/tf/fastCompression.cpp.
package enum USDCCompression {
    /// `bytes` as TfFastCompression writes them: a zero chunk count, then one LZ4 block.
    package static func encode(_ bytes: [UInt8]) -> [UInt8] {
        var output: [UInt8] = [0]
        output.reserveCapacity(bytes.count + bytes.count / 255 + 16)
        func length(_ value: Int) {
            var rest = value - 15
            while rest >= 255 { output.append(255); rest -= 255 }
            output.append(UInt8(rest))
        }
        func sequence(literals: ArraySlice<UInt8>, match: (distance: Int, length: Int)?) {
            let matchCode = match.map { min($0.length - 4, 15) } ?? 0
            output.append(UInt8(min(literals.count, 15) << 4 | matchCode))
            if literals.count >= 15 { length(literals.count) }
            output.append(contentsOf: literals)
            if let match {
                output.append(UInt8(match.distance & 255))
                output.append(UInt8(match.distance >> 8))
                if match.length - 4 >= 15 { length(match.length - 4) }
            }
        }
        // Greedy matching on 4-byte hashes. LZ4 ends a block with at least 5 literals, and no match starts in its
        // last 12 bytes.
        let count = bytes.count
        var table = [Int](repeating: -1, count: 1 << 12)
        func word(_ index: Int) -> UInt32 {
            UInt32(bytes[index]) | UInt32(bytes[index + 1]) << 8 | UInt32(bytes[index + 2]) << 16 | UInt32(bytes[index + 3]) << 24
        }
        var anchor = 0, index = 0
        while index + 12 <= count {
            let value = word(index)
            let slot = Int((value &* 2_654_435_761) >> 20)
            let candidate = table[slot]
            table[slot] = index
            guard candidate >= 0, index - candidate <= 65_535, word(candidate) == value else {
                index += 1
                continue
            }
            var length = 4
            while index + length < count - 5, bytes[candidate + length] == bytes[index + length] { length += 1 }
            sequence(literals: bytes[anchor..<index], match: (index - candidate, length))
            index += length
            anchor = index
        }
        sequence(literals: bytes[anchor...], match: nil)
        return output
    }

    static func decode(_ bytes: ArraySlice<UInt8>, size: Int) throws(SceneFormatError) -> [UInt8] {
        let output = try decode(bytes, maximumSize: size)
        guard output.count == size else { throw .malformed("USDC decompressed size mismatch", offset: nil) }
        return output
    }

    static func decode(_ bytes: ArraySlice<UInt8>, maximumSize size: Int) throws(SceneFormatError) -> [UInt8] {
        var reader = USDCBinaryReader(bytes: bytes)
        guard size >= 0 else { throw .malformed("Negative USDC output size", offset: nil) }
        let chunks = Int(try reader.uint8())
        guard chunks <= 127 else { throw .malformed("Invalid USDC compression chunk count", offset: nil) }
        var output: [UInt8] = []
        if chunks == 0 {
            try block(try reader.read(reader.remaining), limit: size, into: &output)
        } else {
            for _ in 0..<chunks {
                let length = Int(try reader.uint32())
                try block(try reader.read(length), limit: size, into: &output)
            }
        }
        try reader.finish()
        return output
    }

    private static func block(_ bytes: ArraySlice<UInt8>, limit: Int, into output: inout [UInt8]) throws(SceneFormatError) {
        var reader = USDCBinaryReader(bytes: bytes)
        let blockStart = output.count
        func extendedLength(_ initial: Int, reader: inout USDCBinaryReader) throws(SceneFormatError) -> Int {
            var length = initial
            if initial == 15 {
                while true {
                    let extra = Int(try reader.uint8())
                    guard length <= limit, extra <= limit - length else {
                        throw .malformed("USDC LZ4 length exceeds output limit", offset: reader.offset)
                    }
                    length += extra
                    if extra != 255 { break }
                }
            }
            return length
        }
        while reader.remaining > 0 {
            let token = try reader.uint8()
            let literals = try extendedLength(Int(token >> 4), reader: &reader)
            guard literals <= limit - output.count else { throw .malformed("USDC LZ4 literal overflow", offset: reader.offset) }
            output.append(contentsOf: try reader.read(literals))
            if reader.remaining == 0 { return }
            let distance = Int(try reader.uint16())
            guard distance > 0, distance <= output.count - blockStart else {
                throw .malformed("USDC LZ4 invalid back-reference", offset: reader.offset - 2)
            }
            let length = try extendedLength(Int(token & 15), reader: &reader)
            guard limit - output.count >= 4, length <= limit - output.count - 4 else {
                throw .malformed("USDC LZ4 match overflow", offset: reader.offset)
            }
            // Copy one byte at a time: LZ4 matches can overlap their own output.
            for _ in 0..<length + 4 { output.append(output[output.count - distance]) }
        }
    }
}
