//
//  DrawFormatTests.swift
//  Physics3DTests
//
//  PhysicsWorld+Draw.swift's `snprintf` against libc's, for every format
//  the debug drawing uses (`%g`, `%.1f`, `%.2f`, `%.3f`, `%d`, `%#X`, and
//  text) over seeded floats of every magnitude, the specials, ties and
//  outputs longer than the buffer.
//

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
@testable import Physics3D
import Testing

@Suite struct DrawFormatTests {

    /// libc's `snprintf(buffer, size, format, value)`.
    private func libc(_ size: Int, _ format: String, _ arguments: [any CVarArg]) -> String {
        var buffer = [CChar](repeating: 0, count: size)
        _ = buffer.withUnsafeMutableBufferPointer { b in
            withVaList(arguments) { vsnprintf(b.baseAddress!, size, format, $0) }
        }
        return String(cString: buffer)
    }

    /// Physics3D's.
    private func ours(_ size: Int, _ body: (inout b3DrawFormatBuffer) -> Void) -> (String, Int) {
        var result = ("", 0)
        b3DrawFormat(size) { buffer in
            body(&buffer)
            result = (String(cString: buffer.string), buffer.length)
        }
        return result
    }

    /// A float of any magnitude, or one of the cases rounding finds hard.
    private func value(_ r: inout Random) -> Float {
        switch r.int(0 ... 7) {
        case 0:
            return Float(bitPattern: UInt32(truncatingIfNeeded: r.next()) & 0x7F7F_FFFF | (r.bool() ? 0x8000_0000 : 0))
        case 1:
            return Float(bitPattern: UInt32(truncatingIfNeeded: r.next()) & 0x007F_FFFF)
        case 2:
            // Halves and other ties at the printed places.
            return Float(r.int(-100_000 ... 100_000)) / [2, 4, 8, 16, 20, 200, 2000][r.int(0 ... 6)]
        case 3:
            let hard: [Float] = [.nan, -.nan, .infinity, -.infinity, 0, -0.0, 0.5, 1.5, 2.5, 0.05, 0.005, 0.0005, 9.9995, 99.995, 999_999.5, 1e-5, 0.0001, 123_456_789]
            return hard[r.int(0 ... hard.count - 1)]
        case 4:
            return r.float(-1 ... 1) * 1e-4
        case 5:
            return r.float(-1e7 ... 1e7)
        default:
            return r.float(-1000 ... 1000)
        }
    }

    private func expectSame(_ a: (String, Int), _ b: String, _ what: @autoclosure () -> String) {
        #expect(a.0 == b, "\(what())")
    }

    @Test func generalIsLibcs() {
        var r = Random(seed: 0xF0_0001)
        for _ in 0 ..< 20000 {
            let v = value(&r)
            expectSame(ours(64) { $0.appendGeneral(v) }, libc(64, "%g", [Double(v)]), "%g of \(v) (\(v.bitPattern))")
        }
    }

    @Test(arguments: [1, 2, 3])
    func fixedIsLibcs(precision: Int) {
        var r = Random(seed: 0xF0_0002 &+ UInt64(precision))
        for _ in 0 ..< 20000 {
            let v = value(&r)
            expectSame(ours(64) { $0.appendFixed(v, precision) }, libc(64, "%.\(precision)f", [Double(v)]), "%.\(precision)f of \(v) (\(v.bitPattern))")
        }
    }

    @Test func integersAreLibcs() {
        var r = Random(seed: 0xF0_0003)
        for k in 0 ..< 5000 {
            let i = k < 4 ? [Int32.min, Int32.max, 0, -1][k] : Int32(truncatingIfNeeded: r.next())
            expectSame(ours(32) { $0.appendInt(i) }, libc(32, "%d", [i]), "%d of \(i)")
            let u = k < 4 ? [UInt32.max, 0, 1, 0x10][k] : UInt32(truncatingIfNeeded: r.next() >> UInt64(r.int(0 ... 40)))
            expectSame(ours(32) { $0.appendAlternateHex(u) }, libc(32, "%#X", [u]), "%#X of \(u)")
        }
    }

    /// The drawing's whole formats, cut at their buffers as `snprintf` cuts.
    @Test func drawFormatsAreLibcs() {
        var r = Random(seed: 0xF0_0004)
        for _ in 0 ..< 5000 {
            let (a, b) = (value(&r), value(&r))
            let label = Int32(truncatingIfNeeded: r.next())
            let size = r.int(0 ... 2) == 0 ? r.int(1 ... 40) : 32

            let general = ours(64) {
                $0.append("f = ")
                $0.appendGeneral(a)
                $0.append(", t = ")
                $0.appendGeneral(b)
            }
            expectSame(general, libc(64, "f = %g, t = %g", [Double(a), Double(b)]), "joint extras \(a), \(b)")

            let point = ours(size) {
                $0.append("   ")
                $0.appendInt(label)
                $0.append(", ")
                $0.appendFixed(a, 2)
            }
            expectSame(point, libc(size, "   %d, %.2f", [label, Double(a)]), "point \(label), \(a) in \(size)")
            #expect(point.1 == libc(1000, "   %d, %.2f", [label, Double(a)]).count || a.isNaN, "length of point \(label), \(a)")

            let sleep = ours(size) {
                $0.append("  ")
                $0.appendFixed(a, 3)
            }
            expectSame(sleep, libc(size, "  %.3f", [Double(a)]), "sleep \(a) in \(size)")

            let feature = ours(size) {
                $0.append("   ")
                $0.appendAlternateHex(UInt32(bitPattern: label))
            }
            expectSame(feature, libc(size, "   %#X", [UInt32(bitPattern: label)]), "feature \(label) in \(size)")
        }
    }
}
