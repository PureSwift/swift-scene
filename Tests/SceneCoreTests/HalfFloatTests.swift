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

    #if !(os(macOS) && arch(x86_64))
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
