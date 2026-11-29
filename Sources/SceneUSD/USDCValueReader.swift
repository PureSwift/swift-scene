import SceneFormats

/// Decodes scalar Crate values. Array, list-op and dictionary values remain unsupported.
/// Format reference: OpenUSD v26.11 crateDataTypes.h and crateValueInliners.h.
public struct USDCValueReader: Sendable {
    private let bytes: [UInt8]
    private let file: USDCFile
    private let dataEnd: Int

    public init(_ bytes: [UInt8]) throws(SceneFormatError) {
        self.bytes = bytes
        file = try USDCFile(bytes)
        dataEnd = file.sections.map(\.range.lowerBound).min() ?? 88
    }

    public func decode(_ representation: UInt64) throws(SceneFormatError) -> USDValue {
        guard representation & 0xb000_0000_0000_0000 == 0 else {
            throw .unsupported("USDC array, compressed or array-edit value")
        }
        guard representation & 0x0f00_0000_0000_0000 == 0 else {
            throw .malformed("Reserved USDC value bits", offset: nil)
        }
        let type = Int((representation >> 48) & 255)
        let inline = representation & 0x4000_0000_0000_0000 != 0
        let payload = representation & 0x0000_ffff_ffff_ffff
        guard !inline || payload <= UInt32.max else { throw .malformed("USDC inline payload overflow", offset: nil) }
        let bits = UInt32(truncatingIfNeeded: payload)
        func number(_ value: Double) throws(SceneFormatError) -> USDValue {
            guard value.isFinite else { throw .unsupported("Nonfinite USDC numeric value") }
            return .number(String(value))
        }
        func table(_ values: [String]) throws(SceneFormatError) -> String {
            guard inline, Int(bits) < values.count else { throw .malformed("Invalid USDC string/token index", offset: nil) }
            return values[Int(bits)]
        }
        if type == 10 { return .string(try table(file.strings)) }
        if type == 11 { return .string(try table(file.tokens)) }
        if type == 12 { return .asset(try table(file.tokens)) }
        if type == 51 {
            guard inline, bits == 0 else { throw .malformed("Invalid USDC value block", offset: nil) }
            return .blocked
        }
        if [1,2,3,4,7,8,42,43,44].contains(type), !inline {
            throw .malformed("USDC scalar must be inline", offset: nil)
        }
        var reader: USDCBinaryReader
        if inline {
            reader = USDCBinaryReader(bytes: [UInt8]()[...])
        } else {
            guard let offset = Int(exactly: payload), offset >= 88, offset < dataEnd else {
                throw .malformed("USDC value offset outside data region", offset: nil)
            }
            reader = USDCBinaryReader(bytes: bytes[offset..<dataEnd])
        }
        switch type {
        case 1:
            guard bits <= 1 else { throw .malformed("Invalid USDC boolean", offset: nil) }
            return .boolean(bits == 1)
        case 2:
            guard bits <= 255 else { throw .malformed("Invalid USDC byte", offset: nil) }
            return .number(String(bits))
        case 3: return .number(String(Int32(bitPattern: bits)))
        case 4: return .number(String(bits))
        case 5: return .number(String(inline ? Int64(Int32(bitPattern: bits)) : Int64(bitPattern: try reader.uint64())))
        case 6: return .number(String(inline ? UInt64(bits) : try reader.uint64()))
        case 7:
            guard bits <= UInt16.max else { throw .malformed("Invalid USDC half", offset: nil) }
            return try number(Double(Float16(bitPattern: UInt16(bits))))
        case 8: return try number(Double(Float(bitPattern: bits)))
        case 9: return try number(inline ? Double(Float(bitPattern: bits)) : Double(bitPattern: reader.uint64()))
        case 13...15:
            let dimension = type - 11
            var rows: [USDValue] = []
            for row in 0..<dimension {
                var values: [USDValue] = []
                for column in 0..<dimension {
                    if inline {
                        let diagonal = Int8(bitPattern: UInt8(truncatingIfNeeded: bits >> (row * 8)))
                        values.append(.number(String(row == column ? Int(diagonal) : 0)))
                    } else {
                        values.append(try number(Double(bitPattern: reader.uint64())))
                    }
                }
                rows.append(.tuple(values))
            }
            return .tuple(rows)
        case 16...18:
            guard !inline else { throw .malformed("USDC quaternion cannot be inline", offset: nil) }
            var components: [USDValue] = []
            for _ in 0..<4 {
                switch type {
                case 16: components.append(try number(Double(bitPattern: reader.uint64())))
                case 17: components.append(try number(Double(Float(bitPattern: reader.uint32()))))
                default: components.append(try number(Double(Float16(bitPattern: reader.uint16()))))
                }
            }
            // Crate stores the imaginary vector first; USD syntax puts the real part first.
            return .tuple([components[3], components[0], components[1], components[2]])
        case 19...30:
            let dimensions = (type - 19) / 4 + 2
            let scalar = (type - 19) % 4
            var components: [USDValue] = []
            for index in 0..<dimensions {
                if inline {
                    components.append(.number(String(Int8(bitPattern: UInt8(truncatingIfNeeded: bits >> (index * 8))))))
                } else {
                    switch scalar {
                    case 0: components.append(try number(Double(bitPattern: reader.uint64())))
                    case 1: components.append(try number(Double(Float(bitPattern: reader.uint32()))))
                    case 2: components.append(try number(Double(Float16(bitPattern: reader.uint16()))))
                    default: components.append(.number(String(Int32(bitPattern: try reader.uint32()))))
                    }
                }
            }
            return .tuple(components)
        case 42:
            guard bits < 3 else { throw .malformed("Invalid USDC specifier", offset: nil) }
            return .string(["def", "over", "class"][Int(bits)])
        case 43:
            guard bits < 2 else { throw .malformed("Invalid USDC permission", offset: nil) }
            return .string(bits == 0 ? "public" : "private")
        case 44:
            guard bits < 3 else { throw .malformed("Invalid USDC variability", offset: nil) }
            return .string(bits == 0 ? "varying" : "uniform")
        default: throw .unsupported("USDC scalar type \(type)")
        }
    }
}
