//
//  Platform.swift
//  Physics3D
//
//  Box3D's atomics (core.h, platform.h) and bit operations (ctz.h).
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  The port runs single-threaded, so an atomic is a plain value and its
//  operations are plain loads and stores, in the same order as Box3D's.
//  `b3Prefetch` is a hint and has no counterpart.
//

// MARK: Atomics

struct b3AtomicInt {
    var value: Int32 = 0
}

struct b3AtomicU32 {
    var value: UInt32 = 0
}

struct b3AtomicI64 {
    var value: Int64 = 0
}

@inline(__always)
func b3AtomicStoreInt(_ a: inout b3AtomicInt, _ value: Int32) {
    a.value = value
}

@inline(__always)
func b3AtomicLoadInt(_ a: b3AtomicInt) -> Int32 {
    a.value
}

@inline(__always)
@discardableResult
func b3AtomicFetchAddInt(_ a: inout b3AtomicInt, _ increment: Int32) -> Int32 {
    let old = a.value
    a.value = old &+ increment
    return old
}

@inline(__always)
func b3AtomicCompareExchangeInt(_ a: inout b3AtomicInt, _ expected: Int32, _ desired: Int32) -> Bool {
    if a.value == expected {
        a.value = desired
        return true
    }
    return false
}

@inline(__always)
func b3AtomicStoreU32(_ a: inout b3AtomicU32, _ value: UInt32) {
    a.value = value
}

@inline(__always)
func b3AtomicLoadU32(_ a: b3AtomicU32) -> UInt32 {
    a.value
}

@inline(__always)
func b3AtomicLoadU32Raw(_ a: UInt32) -> UInt32 {
    a
}

@inline(__always)
func b3AtomicStoreU32Raw(_ a: inout UInt32, _ value: UInt32) {
    a = value
}

@inline(__always)
@discardableResult
func b3AtomicFetchOrU32(_ a: inout UInt32, _ mask: UInt32) -> UInt32 {
    let old = a
    a = old | mask
    return old
}

@inline(__always)
@discardableResult
func b3AtomicFetchAddI64(_ a: inout b3AtomicI64, _ increment: Int64) -> Int64 {
    let old = a.value
    a.value = old &+ increment
    return old
}

@inline(__always)
func b3AtomicLoadI64(_ a: b3AtomicI64) -> Int64 {
    a.value
}

// MARK: ctz.h

/// Count trailing zeros. Box3D's builtin is undefined for zero; this gives 32.
@inline(__always)
func b3CTZ32(_ block: UInt32) -> UInt32 {
    UInt32(block.trailingZeroBitCount)
}

/// Count leading zeros. Box3D's builtin is undefined for zero; this gives 32.
@inline(__always)
func b3CLZ32(_ value: UInt32) -> UInt32 {
    UInt32(value.leadingZeroBitCount)
}

/// Count trailing zeros. Box3D's builtin is undefined for zero; this gives 64.
@inline(__always)
func b3CTZ64(_ block: UInt64) -> UInt32 {
    UInt32(block.trailingZeroBitCount)
}

@inline(__always)
func b3PopCount64(_ block: UInt64) -> Int32 {
    Int32(block.nonzeroBitCount)
}

@inline(__always)
func b3IsPowerOf2(_ x: Int32) -> Bool {
    (x & (x &- 1)) == 0
}

@inline(__always)
func b3BoundingPowerOf2(_ x: Int32) -> Int32 {
    if x <= 1 {
        return 1
    }

    return 32 - Int32(b3CLZ32(UInt32(bitPattern: x) - 1))
}

@inline(__always)
func b3RoundUpPowerOf2(_ x: Int32) -> Int32 {
    if x <= 1 {
        return 1
    }

    return 1 << (32 - Int32(b3CLZ32(UInt32(bitPattern: x) - 1)))
}

@inline(__always)
func b3LowerPowerOf2Exponent(_ x: Int32) -> Int32 {
    B3_ASSERT(x > 0)
    let clz = Int32(b3CLZ32(UInt32(bitPattern: x)))

    // Position of most significant bit = floor(log2(M))
    return 31 - clz
}
