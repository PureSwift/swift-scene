//
//  MathFunctionsTests.swift
//  Physics3DTests
//
//  Box3D's math against Physics3D's: the generated tests in
//  MathFunctionsTests+Generated.swift call every function over random
//  inputs; these check what those don't reach.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import Testing

#if canImport(Darwin)
import Darwin
#endif

@Suite struct MathFunctionsTests {

    @Test func versionIsBox3Ds() {
        let theirs = CBox3D.b3GetVersion()
        let ours = Physics3D.b3GetVersion()
        #expect(ours.major == theirs.major && ours.minor == theirs.minor && ours.revision == theirs.revision)
        #expect(Physics3D.b3IsDoublePrecision() == CBox3D.b3IsDoublePrecision())
        #expect(Physics3D.b3GetMaxManifoldPoints() == CBox3D.b3GetMaxManifoldPoints())
        #expect(Physics3D.B3_MAX_MANIFOLD_POINTS == CBox3D.b3GetMaxManifoldPoints())
    }

    @Test func lengthUnitsAreBox3Ds() {
        #expect(Physics3D.b3GetLengthUnitsPerMeter() == CBox3D.b3GetLengthUnitsPerMeter())
        #expect(Physics3D.B3_HUGE == 100_000 * Physics3D.b3GetLengthUnitsPerMeter())
    }

    /// remainderf, ported from musl so Physics3D needs no libm, against the
    /// platform's.
    @Test func remainderIsLibms() {
        var r = Random(seed: 11)
        var wrong = 0
        let specials: [Float] = [0, -0.0, .nan, .infinity, -.infinity, 1.0e-40, Float.greatestFiniteMagnitude, Float.leastNonzeroMagnitude]
        for _ in 0 ..< 100_000 {
            let x = r.next() % 4 == 0 ? Float(bitPattern: UInt32(truncatingIfNeeded: r.next())) : r.float(-1000 ... 1000, special: true)
            let y = r.next() % 4 == 0 ? Float(bitPattern: UInt32(truncatingIfNeeded: r.next())) : 2 * Physics3D.B3_PI
            if !same(Physics3D.remainderf(x, y), systemRemainderf(x, y)) {
                wrong += 1
            }
        }
        for x in specials {
            for y in specials {
                #expect(same(Physics3D.remainderf(x, y), systemRemainderf(x, y)), "remainderf(\(x), \(y))")
            }
        }
        #expect(wrong == 0)
    }

    @Test func cosineAndSineAtSpecialAnglesAreBox3Ds() {
        for angle in [Float(0), -0.0, Physics3D.B3_PI, -Physics3D.B3_PI, 0.5 * Physics3D.B3_PI, 1.0e6, -1.0e7, .infinity, .nan] {
            let ours = Physics3D.b3ComputeCosSin(angle)
            let theirs = CBox3D.b3ComputeCosSin(angle)
            #expect(same(ours.cosine, theirs.cosine) && same(ours.sine, theirs.sine), "b3ComputeCosSin(\(angle))")
        }
    }

    @Test func boundingBoxFromPointsIsBox3Ds() {
        var r = Random(seed: 12)
        for _ in 0 ..< 2_000 {
            let points = (0 ..< r.int(1 ... 16)).map { _ in r.vec3(-8 ... 8) }
            let radius = r.float(0 ... 2)
            let ours = points.withUnsafeBufferPointer { Physics3D.b3MakeAABB($0.baseAddress!, Int32($0.count), radius) }
            let cPoints: [CBox3D.b3Vec3] = points.map { reinterpret($0) }
            let theirs = cPoints.withUnsafeBufferPointer { CBox3DInternal.b3x_MakeAABB($0.baseAddress!, Int32($0.count), radius) }
            #expect(bytes(ours) == bytes(theirs))
        }
    }

    @Test func storeIsBox3Ds() {
        var r = Random(seed: 13)
        for _ in 0 ..< 100 {
            let v = r.vec3(-8 ... 8, special: true)
            var ours = [Float](repeating: 0, count: 3)
            var theirs = [Float](repeating: 0, count: 3)
            Physics3D.b3Store(&ours, v)
            CBox3DInternal.b3x_Store(&theirs, reinterpret(v))
            #expect(ours.map(\.bitPattern) == theirs.map(\.bitPattern))
        }
    }

    @Test func hashIsBox3Ds() {
        var r = Random(seed: 14)
        for count in 0 ..< 300 {
            let data = (0 ..< count).map { _ in UInt8(truncatingIfNeeded: r.next()) }
            let seed = r.bool() ? Physics3D.B3_HASH_INIT : UInt32(truncatingIfNeeded: r.next())
            let ours = data.withUnsafeBytes { Physics3D.b3Hash(seed, $0) }
            let theirs = CBox3D.b3Hash(seed, data, Int32(count))
            #expect(ours == theirs, "b3Hash of \(count) bytes")
        }
    }

    @Test func hash64IsBox3Ds() {
        var r = Random(seed: 15)
        // rapidhash reads 16, 48 and 112 bytes at a time: cross each.
        for count in Array(0 ... 300) + [511, 512, 1000, 4096] {
            let data = (0 ..< count + 8).map { _ in UInt8(truncatingIfNeeded: r.next()) }
            for offset in [0, 3] {
                let ours = data.withUnsafeBytes { Physics3D.b3Hash64NonZero($0.baseAddress! + offset, Int32(count)) }
                let theirs = data.withUnsafeBufferPointer { CBox3DInternal.b3Hash64NonZero($0.baseAddress! + offset, Int32(count)) }
                #expect(ours == theirs, "b3Hash64NonZero of \(count) bytes")
                #expect(ours != 0)
            }
        }
    }

    @Test func rayValidityIsBox3Ds() {
        var r = Random(seed: 16)
        for _ in 0 ..< 2_000 {
            let input = Physics3D.b3RayCastInput(origin: r.vec3(-8 ... 8, special: true), translation: r.vec3(-8 ... 8, special: true), maxFraction: r.float(-1 ... 2, special: true))
            var c: CBox3D.b3RayCastInput = reinterpret(input)
            #expect(Physics3D.b3IsValidRay(input) == CBox3D.b3IsValidRay(&c))
        }
    }

    @Test func countingBitsIsBox3Ds() {
        for x in [UInt32(1), 2, 3, 0x8000_0000, 0xFFFF_FFFF, 0x10_0000] {
            #expect(Physics3D.b3CTZ32(x) == CBox3DInternal.b3x_CTZ32(x))
            #expect(Physics3D.b3CLZ32(x) == CBox3DInternal.b3x_CLZ32(x))
            #expect(Physics3D.b3CTZ64(UInt64(x) << 32) == CBox3DInternal.b3x_CTZ64(UInt64(x) << 32))
        }
        #expect(Physics3D.b3PopCount64(0) == CBox3DInternal.b3x_PopCount64(0))
        #expect(Physics3D.b3PopCount64(.max) == CBox3DInternal.b3x_PopCount64(.max))
    }

    /// The byte count is global, and other suites allocate while this runs, so it isn't checked here.
    @Test func allocatorAlignsAndZeroes() {
        let p = Physics3D.b3Alloc(100)
        #expect(p != nil && Int(bitPattern: p) % 32 == 0)
        let q = Physics3D.b3GrowAllocZeroed(p, 100, 300)
        #expect(Int(bitPattern: q) % 32 == 0)
        #expect(UnsafeRawBufferPointer(start: q! + 100, count: 200).allSatisfy { $0 == 0 })
        Physics3D.b3Free(q, 300)
    }
}

/// The C library's remainderf, which Physics3D's port of musl's must match.
private func systemRemainderf(_ x: Float, _ y: Float) -> Float {
    #if canImport(Darwin)
    Darwin.remainderf(x, y)
    #else
    Glibc.remainderf(x, y)
    #endif
}
