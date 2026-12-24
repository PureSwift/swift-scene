import SceneCore
import Testing

struct HalfFloatTests {
    @Test func everyPatternSurvives() {
        for bits in UInt16.min...UInt16.max {
            let value = HalfFloat.float(fromBits: bits)
            if value.isNaN {
                #expect(bits & 0x7C00 == 0x7C00 && bits & 0x3FF != 0)
            } else {
                #expect(HalfFloat.bits(from: value) == bits)
                #expect(HalfFloat.bits(from: Double(value)) == bits)
            }
        }
    }

    #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
    /// Where `Float16` exists, every pattern reads as it does, and every double rounds as it does.
    @Test func matchesFloat16() {
        for bits in UInt16.min...UInt16.max {
            let expected = Float(Float16(bitPattern: bits))
            let value = HalfFloat.float(fromBits: bits)
            if expected.isNaN {
                #expect(value.isNaN, "\(bits)")
            } else {
                #expect(value.bitPattern == expected.bitPattern, "\(bits)")
            }
            // Halfway to the next pattern, and just either side of halfway, so a tie and both neighbours are tried.
            let next = Double(Float16(bitPattern: bits &+ 1))
            guard expected.isFinite, next.isFinite else { continue }
            let halfway = (Double(expected) + next) / 2
            for probe in [halfway, halfway.nextDown, halfway.nextUp] {
                #expect(HalfFloat.bits(from: probe) == Float16(probe).bitPattern, "\(probe)")
            }
            // Single precision holds the halfway point exactly.
            let single = Float(halfway)
            for probe in [single, single.nextDown, single.nextUp] {
                #expect(HalfFloat.bits(from: probe) == Float16(probe).bitPattern, "\(probe)")
            }
        }
    }

    /// Doubles anywhere in range, and past it, round as `Float16(_:)` rounds them, and so do floats.
    @Test func arbitraryDoublesMatchFloat16() {
        var generator = SplitMix64(seed: 0x5EED)
        for _ in 0..<200_000 {
            // Magnitudes from far below the smallest subnormal to past the largest half.
            let exponent = Int(generator.next() % 64) - 40
            let value = Double(generator.next() >> 11) * 0x1p-53 * Double(sign: .plus, exponent: exponent, significand: 1)
            let signed = generator.next() & 1 == 0 ? value : -value
            #expect(HalfFloat.bits(from: signed) == Float16(signed).bitPattern, "\(signed)")
            #expect(HalfFloat.bits(from: Float(signed)) == Float16(Float(signed)).bitPattern, "\(signed)")
        }
    }

    /// Every number prints as `Float16` prints it, and what isn't one as `nan`: older systems' `Float16` adds its sign
    /// and payload.
    @Test func describesAsFloat16() {
        for bits in UInt16.min...UInt16.max {
            let half = Float16(bitPattern: bits)
            #expect(HalfFloat.description(fromBits: bits) == (half.isNaN ? "nan" : "\(half)"), "\(bits)")
        }
    }
    #endif

    @Test func roundsToNearestEven() {
        #expect(HalfFloat.bits(from: Float(1)) == 0x3C00)
        #expect(HalfFloat.bits(from: Float(65504)) == 0x7BFF)
        #expect(HalfFloat.bits(from: Float(65520)) == 0x7C00)
        #expect(HalfFloat.bits(from: 1 + 0x1p-11 as Double) == 0x3C00)
        #expect(HalfFloat.bits(from: 1 + 0x1.8p-10 as Double) == 0x3C02)
    }

    /// Single precision would round each of these to a tie, and the tie away from the nearest half.
    @Test func doublesRoundOnce() {
        #expect(HalfFloat.bits(from: 1 + 0x1p-11 + 0x1p-40 as Double) == 0x3C01)
        #expect(HalfFloat.bits(from: -1 - 0x1p-11 - 0x1p-40 as Double) == 0xBC01)
        #expect(HalfFloat.bits(from: 1 + 0x1.8p-10 - 0x1p-40 as Double) == 0x3C01)
        #expect(HalfFloat.bits(from: 1e-300) == 0)
        #expect(HalfFloat.bits(from: -1e300) == 0xFC00)
    }
}

/// A small seeded generator, so a failure repeats.
private struct SplitMix64 {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
