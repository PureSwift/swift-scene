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

    /// The shortest decimal that reads back as the same half, the closest to it of those and the even one of a tie,
    /// spelled as Swift spells a `Float16`: `0.1`, `6e-08`, `4112.0`.
    public static func description(fromBits bits: UInt16) -> String {
        let value = float(fromBits: bits)
        // Swift spells an integer, as every half from 1024 up is, with all its digits.
        guard value.isFinite, value.rounded(.towardZero) != value else { return value.description }
        // Exact: a half has 11 significant bits, and the largest power of ten used here 28 more.
        let magnitude = Double(Swift.abs(value))
        func power(_ n: Int) -> Double { (0..<n).reduce(1) { value, _ in value * 10 } }
        // The power of ten of the leading digit.
        var leading = 0
        while magnitude >= power(leading + 1) { leading += 1 }
        while leading <= 0, magnitude * power(-leading) < 1 { leading -= 1 }
        for digits in 1...5 {
            // The value's digits up to this one, the next digit up, and which of the two it's closer to.
            let shift = digits - 1 - leading
            let lower: Double, remainder: Double, unit: Double
            if shift >= 0 {
                let scaled = magnitude * power(shift)
                lower = scaled.rounded(.down)
                (remainder, unit) = (scaled - lower, 1)
            } else {
                let whole = UInt32(magnitude), divisor = UInt32(power(-shift))
                lower = Double(whole / divisor)
                (remainder, unit) = (Double(whole % divisor), Double(divisor))
            }
            let upperFirst = remainder * 2 > unit || (remainder * 2 == unit && lower.truncatingRemainder(dividingBy: 2) == 1)
            for candidate in upperFirst ? [lower + 1, lower] : [lower, lower + 1] {
                let decimal = shift >= 0 ? candidate / power(shift) : candidate * power(-shift)
                // A short decimal's nearest single-precision number prints as that decimal.
                if Self.bits(from: decimal) == bits & 0x7FFF { return Float(value < 0 ? -decimal : decimal).description }
            }
        }
        return value.description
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
