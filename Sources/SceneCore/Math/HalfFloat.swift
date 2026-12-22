/// IEEE 754 binary16 conversion, by hand: `Float16` isn't available on every platform the package builds for.
public enum HalfFloat {

    public static func float(fromBits bits: UInt16) -> Float {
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
    public static func bits(from value: Double) -> UInt16 {
        var single = Float(value)
        if single.isFinite, Double(single) != value {
            // Cut short with an odd last bit, a value that isn't exact in single precision rounds once, not twice.
            if Swift.abs(Double(single)) > Swift.abs(value) { single = Float(bitPattern: single.bitPattern - 1) }
            single = Float(bitPattern: single.bitPattern | 1)
        }
        return bits(from: single)
    }

    /// Rounds to nearest, ties to even.
    public static func bits(from value: Float) -> UInt16 {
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
