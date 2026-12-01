/// The type and count of a vertex attribute's components: Model I/O's `MDLVertexFormat`, with its raw values.
///
/// The element type is in the bits above 0xFFFF, the component count in the low 12 bits, and `packedBit` marks the
/// 10-10-10-2 formats. A format is a struct rather than an enum because apps can hand Model I/O any raw value.
public struct VertexFormat: RawRepresentable, Hashable, Sendable {

    public var rawValue: UInt

    public init(rawValue: UInt) {
        self.rawValue = rawValue
    }

    /// The type of one component.
    public enum ElementType: UInt, Hashable, Sendable {
        case uChar = 1, char, uCharNormalized, charNormalized
        case uShort, short, uShortNormalized, shortNormalized
        case uInt, int, half, float
    }

    static let packedBit: UInt = 0x1000

    init(_ type: ElementType, _ count: UInt) {
        rawValue = type.rawValue << 16 | count
    }

    public static let invalid = VertexFormat(rawValue: 0)

    public static let uChar = VertexFormat(.uChar, 1), uChar2 = VertexFormat(.uChar, 2)
    public static let uChar3 = VertexFormat(.uChar, 3), uChar4 = VertexFormat(.uChar, 4)
    public static let char = VertexFormat(.char, 1), char2 = VertexFormat(.char, 2)
    public static let char3 = VertexFormat(.char, 3), char4 = VertexFormat(.char, 4)
    public static let uCharNormalized = VertexFormat(.uCharNormalized, 1), uChar2Normalized = VertexFormat(.uCharNormalized, 2)
    public static let uChar3Normalized = VertexFormat(.uCharNormalized, 3), uChar4Normalized = VertexFormat(.uCharNormalized, 4)
    public static let charNormalized = VertexFormat(.charNormalized, 1), char2Normalized = VertexFormat(.charNormalized, 2)
    public static let char3Normalized = VertexFormat(.charNormalized, 3), char4Normalized = VertexFormat(.charNormalized, 4)
    public static let uShort = VertexFormat(.uShort, 1), uShort2 = VertexFormat(.uShort, 2)
    public static let uShort3 = VertexFormat(.uShort, 3), uShort4 = VertexFormat(.uShort, 4)
    public static let short = VertexFormat(.short, 1), short2 = VertexFormat(.short, 2)
    public static let short3 = VertexFormat(.short, 3), short4 = VertexFormat(.short, 4)
    public static let uShortNormalized = VertexFormat(.uShortNormalized, 1), uShort2Normalized = VertexFormat(.uShortNormalized, 2)
    public static let uShort3Normalized = VertexFormat(.uShortNormalized, 3), uShort4Normalized = VertexFormat(.uShortNormalized, 4)
    public static let shortNormalized = VertexFormat(.shortNormalized, 1), short2Normalized = VertexFormat(.shortNormalized, 2)
    public static let short3Normalized = VertexFormat(.shortNormalized, 3), short4Normalized = VertexFormat(.shortNormalized, 4)
    public static let uInt = VertexFormat(.uInt, 1), uInt2 = VertexFormat(.uInt, 2)
    public static let uInt3 = VertexFormat(.uInt, 3), uInt4 = VertexFormat(.uInt, 4)
    public static let int = VertexFormat(.int, 1), int2 = VertexFormat(.int, 2)
    public static let int3 = VertexFormat(.int, 3), int4 = VertexFormat(.int, 4)
    public static let half = VertexFormat(.half, 1), half2 = VertexFormat(.half, 2)
    public static let half3 = VertexFormat(.half, 3), half4 = VertexFormat(.half, 4)
    public static let float = VertexFormat(.float, 1), float2 = VertexFormat(.float, 2)
    public static let float3 = VertexFormat(.float, 3), float4 = VertexFormat(.float, 4)
    /// Three signed 10-bit components and a signed 2-bit one in a 32-bit word, normalized to [-1, 1]. Model I/O
    /// marks it with the 32-bit integer element type.
    public static let int1010102Normalized = VertexFormat(rawValue: ElementType.int.rawValue << 16 | packedBit | 4)
    /// Three unsigned 10-bit components and an unsigned 2-bit one, normalized to [0, 1].
    public static let uInt1010102Normalized = VertexFormat(rawValue: ElementType.uInt.rawValue << 16 | packedBit | 4)

    /// The component type, nil for an invalid format.
    public var elementType: ElementType? {
        rawValue >> 16 > 0xF ? nil : ElementType(rawValue: rawValue >> 16)
    }

    /// Whether it's a 10-10-10-2 format.
    public var isPacked: Bool { rawValue & Self.packedBit != 0 }

    /// Components per value: four for the packed formats.
    public var componentCount: Int { Int(rawValue & 0xFFF) }

    /// Whether integer components map to [0, 1] or [-1, 1].
    public var isNormalized: Bool {
        if isPacked { return true }
        switch elementType {
        case .uCharNormalized, .charNormalized, .uShortNormalized, .shortNormalized: return true
        default: return false
        }
    }

    public var isValid: Bool { byteCount > 0 }

    /// The bytes one value takes; 0 for an invalid format.
    ///
    /// Model I/O names formats of one to four components, but makes wider ones too, such as a `uShort` of five for
    /// joint indices; they hold up to 16 components here.
    public var byteCount: Int {
        guard let elementType, (1...16).contains(componentCount) else { return 0 }
        if isPacked { return componentCount == 4 && (elementType == .int || elementType == .uInt) ? 4 : 0 }
        return componentCount * elementType.byteCount
    }

    /// The bytes `VertexDescriptor.setPackedOffsets()` and `setPackedStrides()` give a value. It is `byteCount`
    /// except for the normalized 8-bit formats, which Model I/O packs as if they took no space.
    public var packedByteCount: Int {
        switch elementType {
        case .uCharNormalized, .charNormalized: 0
        default: byteCount
        }
    }
}

extension VertexFormat.ElementType {
    /// The bytes one component takes.
    public var byteCount: Int {
        switch self {
        case .uChar, .char, .uCharNormalized, .charNormalized: 1
        case .uShort, .short, .uShortNormalized, .shortNormalized, .half: 2
        case .uInt, .int, .float: 4
        }
    }
}

// MARK: - Reading and writing values

extension VertexFormat {

    /// The value at `pointer` as four floats, with the components the format lacks taken from `fill`.
    ///
    /// Normalized integers map to [0, 1] or [-1, 1], the signed ones clamped so that the most negative value is -1.
    public func read(from pointer: UnsafeRawPointer, fill: SIMD4<Float> = SIMD4(0, 0, 0, 1)) -> SIMD4<Float> {
        var value = fill
        guard isValid, let elementType else { return value }
        if isPacked {
            let word = pointer.loadUnaligned(as: UInt32.self)
            let signed = elementType == .int
            for index in 0..<4 {
                let bits: UInt32 = index < 3 ? 10 : 2
                let raw = (word >> (UInt32(index) * 10)) & ((1 << bits) - 1)
                if signed {
                    let shift = 32 - bits
                    let extended = Int32(bitPattern: raw << shift) >> Int32(shift)
                    value[index] = Swift.max(Float(extended) / Float((1 << (bits - 1)) - 1), -1)
                } else {
                    value[index] = Float(raw) / Float((1 << bits) - 1)
                }
            }
            return value
        }
        for index in 0..<Swift.min(componentCount, 4) {
            value[index] = Self.component(elementType, pointer, index)
        }
        return value
    }

    static func component(_ type: ElementType, _ pointer: UnsafeRawPointer, _ index: Int) -> Float {
        switch type {
        case .uChar: Float(pointer.load(fromByteOffset: index, as: UInt8.self))
        case .char: Float(pointer.load(fromByteOffset: index, as: Int8.self))
        case .uCharNormalized: Float(pointer.load(fromByteOffset: index, as: UInt8.self)) / 255
        case .charNormalized: Swift.max(Float(pointer.load(fromByteOffset: index, as: Int8.self)) / 127, -1)
        case .uShort: Float(pointer.loadUnaligned(fromByteOffset: index * 2, as: UInt16.self))
        case .short: Float(pointer.loadUnaligned(fromByteOffset: index * 2, as: Int16.self))
        case .uShortNormalized: Float(pointer.loadUnaligned(fromByteOffset: index * 2, as: UInt16.self)) / 65535
        case .shortNormalized: Swift.max(Float(pointer.loadUnaligned(fromByteOffset: index * 2, as: Int16.self)) / 32767, -1)
        case .uInt: Float(pointer.loadUnaligned(fromByteOffset: index * 4, as: UInt32.self))
        case .int: Float(pointer.loadUnaligned(fromByteOffset: index * 4, as: Int32.self))
        case .half: HalfFloat.float(fromBits: pointer.loadUnaligned(fromByteOffset: index * 2, as: UInt16.self))
        case .float: pointer.loadUnaligned(fromByteOffset: index * 4, as: Float.self)
        }
    }

    /// Writes the first `componentCount` components of `value` at `pointer`, clamping to what the format holds.
    public func write(_ value: SIMD4<Float>, to pointer: UnsafeMutableRawPointer) {
        guard isValid, let elementType else { return }
        if isPacked {
            let signed = elementType == .int
            var word: UInt32 = 0
            for index in 0..<4 {
                let bits: UInt32 = index < 3 ? 10 : 2
                let mask: UInt32 = (1 << bits) - 1
                let raw: UInt32
                if signed {
                    let scaled = Int32((Self.clamp(value[index], -1, 1) * Float((1 << (bits - 1)) - 1)).rounded())
                    raw = UInt32(bitPattern: scaled) & mask
                } else {
                    raw = UInt32((Self.clamp(value[index], 0, 1) * Float(mask)).rounded())
                }
                word |= raw << (UInt32(index) * 10)
            }
            pointer.storeBytes(of: word, as: UInt32.self)
            return
        }
        for index in 0..<Swift.min(componentCount, 4) {
            Self.write(elementType, value[index], pointer, index)
        }
    }

    /// Writes `components` at `pointer`, up to `componentCount` of them and zeros after, clamping to what the format
    /// holds. Unlike `write(_:to:)`, it fills formats wider than four components.
    public func write(components: [Float], to pointer: UnsafeMutableRawPointer) {
        guard isValid, let elementType else { return }
        if isPacked || componentCount <= 4 {
            write(SIMD4((0..<4).map { $0 < components.count ? components[$0] : 0 }), to: pointer)
            return
        }
        for index in 0..<componentCount {
            Self.write(elementType, index < components.count ? components[index] : 0, pointer, index)
        }
    }

    static func write(_ type: ElementType, _ v: Float, _ pointer: UnsafeMutableRawPointer, _ index: Int) {
        switch type {
        case .uChar: pointer.storeBytes(of: UInt8(clamp(v, 0, 255)), toByteOffset: index, as: UInt8.self)
        case .char: pointer.storeBytes(of: Int8(clamp(v, -128, 127)), toByteOffset: index, as: Int8.self)
        case .uCharNormalized:
            pointer.storeBytes(of: UInt8((clamp(v, 0, 1) * 255).rounded()), toByteOffset: index, as: UInt8.self)
        case .charNormalized:
            pointer.storeBytes(of: Int8((clamp(v, -1, 1) * 127).rounded()), toByteOffset: index, as: Int8.self)
        case .uShort: pointer.storeBytes(of: UInt16(clamp(v, 0, 65535)), toByteOffset: index * 2, as: UInt16.self)
        case .short: pointer.storeBytes(of: Int16(clamp(v, -32768, 32767)), toByteOffset: index * 2, as: Int16.self)
        case .uShortNormalized:
            pointer.storeBytes(of: UInt16((clamp(v, 0, 1) * 65535).rounded()), toByteOffset: index * 2, as: UInt16.self)
        case .shortNormalized:
            pointer.storeBytes(of: Int16((clamp(v, -1, 1) * 32767).rounded()), toByteOffset: index * 2, as: Int16.self)
        case .uInt: pointer.storeBytes(of: UInt32(clamp(v, 0, 4_294_967_040)), toByteOffset: index * 4, as: UInt32.self)
        case .int:
            pointer.storeBytes(of: Int32(clamp(v, -2_147_483_648, 2_147_483_520)), toByteOffset: index * 4, as: Int32.self)
        case .half: pointer.storeBytes(of: HalfFloat.bits(from: v), toByteOffset: index * 2, as: UInt16.self)
        case .float: pointer.storeBytes(of: v, toByteOffset: index * 4, as: Float.self)
        }
    }

    static func clamp(_ v: Float, _ low: Float, _ high: Float) -> Float {
        v.isNaN ? 0 : Swift.min(Swift.max(v, low), high)
    }
}

/// IEEE 754 binary16 conversion, by hand: `Float16` isn't available on every platform the package builds for.
enum HalfFloat {

    static func float(fromBits bits: UInt16) -> Float {
        let sign: UInt32 = UInt32(bits & 0x8000) << 16
        let exponent = Int((bits >> 10) & 0x1F)
        let mantissa = UInt32(bits & 0x3FF)
        if exponent == 0 {
            let magnitude = Float(mantissa) / 1024 / 16384
            return sign != 0 ? -magnitude : magnitude
        }
        if exponent == 31 { return Float(bitPattern: sign | 0x7F80_0000 | mantissa << 13) }
        return Float(bitPattern: sign | UInt32(exponent - 15 + 127) << 23 | mantissa << 13)
    }

    /// Rounds to nearest, ties to even.
    static func bits(from value: Float) -> UInt16 {
        let bits = value.bitPattern
        let sign = UInt16((bits >> 16) & 0x8000)
        if value.isNaN { return sign | 0x7E00 }
        let magnitude = Swift.abs(value)
        if magnitude >= 65520 { return sign | 0x7C00 }
        if magnitude < 6.103_515_6e-05 {
            // Subnormal: multiples of 2^-24.
            return sign | UInt16((magnitude * 16_777_216).rounded(.toNearestOrEven))
        }
        var exponent = Int((bits >> 23) & 0xFF) - 127 + 15
        var mantissa = bits & 0x7F_FFFF
        let remainder = mantissa & 0x1FFF
        mantissa >>= 13
        if remainder > 0x1000 || (remainder == 0x1000 && mantissa & 1 == 1) {
            mantissa += 1
            if mantissa == 0x400 {
                mantissa = 0
                exponent += 1
            }
        }
        return sign | UInt16(exponent) << 10 | UInt16(mantissa)
    }
}
