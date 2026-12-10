//
//  RapidHash.swift
//  Physics3D
//
//  rapidhash, as Box3D's rapidhash.h builds it (RAPIDHASH_COMPACT and
//  RAPIDHASH_FAST, little-endian reads), for `b3Hash64NonZero`.
//  rapidhash: Copyright (C) 2025 Nicolas De Carli. Based on wyhash by Wang
//  Yi. SPDX-License-Identifier: MIT
//

private let rapid_secret: (UInt64, UInt64, UInt64, UInt64, UInt64, UInt64, UInt64, UInt64) = (
    0x2d35_8dcc_aa6c_78a5,
    0x8bb8_4b93_962e_acc9,
    0x4b33_a62e_d433_d4a3,
    0x4d5a_2da5_1de1_aa47,
    0xa076_1d64_78bd_642f,
    0xe703_7ed1_a0b4_28db,
    0x90ed_1765_281c_388c,
    0xaaaa_aaaa_aaaa_aaaa
)

/// 64x64 to 128 multiply: A gets the low half, B the high half.
@inline(__always)
private func rapid_mum(_ A: inout UInt64, _ B: inout UInt64) {
    let r = A.multipliedFullWidth(by: B)
    A = r.low
    B = r.high
}

@inline(__always)
private func rapid_mix(_ A: UInt64, _ B: UInt64) -> UInt64 {
    var a = A
    var b = B
    rapid_mum(&a, &b)
    return a ^ b
}

@inline(__always)
private func rapid_read64(_ p: UnsafeRawPointer) -> UInt64 {
    UInt64(littleEndian: p.loadUnaligned(as: UInt64.self))
}

@inline(__always)
private func rapid_read32(_ p: UnsafeRawPointer) -> UInt64 {
    UInt64(UInt32(littleEndian: p.loadUnaligned(as: UInt32.self)))
}

/// rapidhash of `len` bytes with seed 0.
func rapidhash(_ key: UnsafeRawPointer, _ len: Int) -> UInt64 {
    let secret = rapid_secret
    var p = key
    var seed: UInt64 = 0
    seed ^= rapid_mix(seed ^ secret.2, secret.1)
    var a: UInt64 = 0
    var b: UInt64 = 0
    var i = len
    if len <= 16 {
        if len >= 4 {
            seed ^= UInt64(len)
            if len >= 8 {
                let plast = p + (len - 8)
                a = rapid_read64(p)
                b = rapid_read64(plast)
            } else {
                let plast = p + (len - 4)
                a = rapid_read32(p)
                b = rapid_read32(plast)
            }
        } else if len > 0 {
            let bytes = p.assumingMemoryBound(to: UInt8.self)
            a = (UInt64(bytes[0]) << 45) | UInt64(bytes[len - 1])
            b = UInt64(bytes[len >> 1])
        } else {
            a = 0
            b = 0
        }
    } else {
        if len > 112 {
            var see1 = seed, see2 = seed
            var see3 = seed, see4 = seed
            var see5 = seed, see6 = seed
            repeat {
                seed = rapid_mix(rapid_read64(p) ^ secret.0, rapid_read64(p + 8) ^ seed)
                see1 = rapid_mix(rapid_read64(p + 16) ^ secret.1, rapid_read64(p + 24) ^ see1)
                see2 = rapid_mix(rapid_read64(p + 32) ^ secret.2, rapid_read64(p + 40) ^ see2)
                see3 = rapid_mix(rapid_read64(p + 48) ^ secret.3, rapid_read64(p + 56) ^ see3)
                see4 = rapid_mix(rapid_read64(p + 64) ^ secret.4, rapid_read64(p + 72) ^ see4)
                see5 = rapid_mix(rapid_read64(p + 80) ^ secret.5, rapid_read64(p + 88) ^ see5)
                see6 = rapid_mix(rapid_read64(p + 96) ^ secret.6, rapid_read64(p + 104) ^ see6)
                p += 112
                i -= 112
            } while i > 112
            seed ^= see1
            see2 ^= see3
            see4 ^= see5
            seed ^= see6
            see2 ^= see4
            seed ^= see2
        }
        if i > 16 {
            seed = rapid_mix(rapid_read64(p) ^ secret.2, rapid_read64(p + 8) ^ seed)
            if i > 32 {
                seed = rapid_mix(rapid_read64(p + 16) ^ secret.2, rapid_read64(p + 24) ^ seed)
                if i > 48 {
                    seed = rapid_mix(rapid_read64(p + 32) ^ secret.1, rapid_read64(p + 40) ^ seed)
                    if i > 64 {
                        seed = rapid_mix(rapid_read64(p + 48) ^ secret.1, rapid_read64(p + 56) ^ seed)
                        if i > 80 {
                            seed = rapid_mix(rapid_read64(p + 64) ^ secret.2, rapid_read64(p + 72) ^ seed)
                            if i > 96 {
                                seed = rapid_mix(rapid_read64(p + 80) ^ secret.1, rapid_read64(p + 88) ^ seed)
                            }
                        }
                    }
                }
            }
        }
        a = rapid_read64(p + (i - 16)) ^ UInt64(i)
        b = rapid_read64(p + (i - 8))
    }
    a ^= secret.1
    b ^= seed
    rapid_mum(&a, &b)
    return rapid_mix(a ^ secret.7, b ^ secret.1 ^ UInt64(i))
}
