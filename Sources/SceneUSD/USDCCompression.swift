import SceneFormats

/// Pure-Swift LZ4 block decoding with the chunk envelope used by TfFastCompression.
/// Format reference: OpenUSD v26.11 pxr/base/tf/fastCompression.cpp.
enum USDCCompression {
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
