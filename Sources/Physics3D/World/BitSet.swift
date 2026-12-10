//
//  BitSet.swift
//  Physics3D
//
//  Box3D's bitset.h and bitset.c, and `b3CountSetBits` of table.c.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  A bit index or count is C's `uint32_t`; the functions take any integer
//  and convert it as C does an `int` argument, so `b3SetBit(&set, contactId)`
//  reads as C's.
//

/// Bit set provides fast operations on large arrays of bits.
struct b3BitSet {
    var bits: UnsafeMutablePointer<UInt64>?
    var blockCapacity: UInt32
    var blockCount: UInt32

    @inline(__always)
    init() {
        bits = nil
        blockCapacity = 0
        blockCount = 0
    }
}

func b3CreateBitSet<I: BinaryInteger>(_ capacity: I) -> b3BitSet {
    let bitCapacity = UInt32(truncatingIfNeeded: capacity)
    var bitSet = b3BitSet()
    let blockBits = UInt32(MemoryLayout<UInt64>.size) * 8

    bitSet.blockCapacity = (bitCapacity &+ blockBits &- 1) / blockBits
    bitSet.blockCount = 0
    bitSet.bits = b3Alloc(Int(bitSet.blockCapacity) * MemoryLayout<UInt64>.size)?.bindMemory(to: UInt64.self, capacity: Int(bitSet.blockCapacity))
    if let bits = bitSet.bits {
        bits.initialize(repeating: 0, count: Int(bitSet.blockCapacity))
    }
    return bitSet
}

func b3DestroyBitSet(_ bitSet: inout b3BitSet) {
    b3Free(UnsafeMutableRawPointer(bitSet.bits), Int(bitSet.blockCapacity) * MemoryLayout<UInt64>.size)
    bitSet.blockCapacity = 0
    bitSet.blockCount = 0
    bitSet.bits = nil
}

func b3SetBitCountAndClear<I: BinaryInteger>(_ bitSet: inout b3BitSet, _ count: I) {
    let bitCount = UInt32(truncatingIfNeeded: count)
    let blockBits = UInt32(MemoryLayout<UInt64>.size) * 8
    let blockCount = (bitCount &+ blockBits &- 1) / blockBits
    if bitSet.blockCapacity < blockCount {
        b3DestroyBitSet(&bitSet)
        let newBitCapacity = bitCount &+ (bitCount >> 1)
        bitSet = b3CreateBitSet(newBitCapacity)
    }

    bitSet.blockCount = blockCount
    if blockCount > 0 {
        bitSet.bits!.update(repeating: 0, count: Int(bitSet.blockCount))
    }
}

func b3GrowBitSet(_ bitSet: inout b3BitSet, _ blockCount: UInt32) {
    B3_ASSERT(blockCount > bitSet.blockCount)
    if blockCount > bitSet.blockCapacity {
        let oldCapacity = bitSet.blockCapacity
        bitSet.blockCapacity = blockCount + blockCount / 2
        let newBits = b3Alloc(Int(bitSet.blockCapacity) * MemoryLayout<UInt64>.size)!.bindMemory(to: UInt64.self, capacity: Int(bitSet.blockCapacity))
        newBits.initialize(repeating: 0, count: Int(bitSet.blockCapacity))
        B3_ASSERT(bitSet.bits != nil)
        if oldCapacity > 0 {
            newBits.update(from: bitSet.bits!, count: Int(oldCapacity))
        }
        b3Free(UnsafeMutableRawPointer(bitSet.bits), Int(oldCapacity) * MemoryLayout<UInt64>.size)
        bitSet.bits = newBits
    }

    bitSet.blockCount = blockCount
}

func b3InPlaceUnion(_ setA: inout b3BitSet, _ setB: b3BitSet) {
    B3_ASSERT(setA.blockCount == setB.blockCount)
    let blockCount = setA.blockCount
    for i in 0 ..< Int(blockCount) {
        setA.bits![i] |= setB.bits![i]
    }
}

// table.c's: "This function is here because ctz.h is included by this file
// but not in bitset.c"
func b3CountSetBits(_ bitSet: b3BitSet) -> Int32 {
    var popCount: Int32 = 0
    let blockCount = bitSet.blockCount
    for i in 0 ..< Int(blockCount) {
        popCount += b3PopCount64(bitSet.bits![i])
    }

    return popCount
}

@inline(__always)
func b3SetBit<I: BinaryInteger>(_ bitSet: inout b3BitSet, _ index: I) {
    let bitIndex = UInt32(truncatingIfNeeded: index)
    let blockIndex = bitIndex / 64
    B3_ASSERT(blockIndex < bitSet.blockCount)
    bitSet.bits![Int(blockIndex)] |= (UInt64(1) << (bitIndex % 64))
}

@inline(__always)
func b3SetBitGrow<I: BinaryInteger>(_ bitSet: inout b3BitSet, _ index: I) {
    let bitIndex = UInt32(truncatingIfNeeded: index)
    let blockIndex = bitIndex / 64
    if blockIndex >= bitSet.blockCount {
        b3GrowBitSet(&bitSet, blockIndex + 1)
    }
    bitSet.bits![Int(blockIndex)] |= (UInt64(1) << (bitIndex % 64))
}

@inline(__always)
func b3ClearBit<I: BinaryInteger>(_ bitSet: inout b3BitSet, _ index: I) {
    let bitIndex = UInt32(truncatingIfNeeded: index)
    let blockIndex = bitIndex / 64
    if blockIndex >= bitSet.blockCount {
        return
    }
    bitSet.bits![Int(blockIndex)] &= ~(UInt64(1) << (bitIndex % 64))
}

@inline(__always)
func b3GetBit<I: BinaryInteger>(_ bitSet: b3BitSet, _ index: I) -> Bool {
    let bitIndex = UInt32(truncatingIfNeeded: index)
    let blockIndex = bitIndex / 64
    if blockIndex >= bitSet.blockCount {
        return false
    }
    return (bitSet.bits![Int(blockIndex)] & (UInt64(1) << (bitIndex % 64))) != 0
}

@inline(__always)
func b3GetBitSetBytes(_ bitSet: b3BitSet) -> Int32 {
    Int32(bitPattern: bitSet.blockCapacity &* UInt32(MemoryLayout<UInt64>.size))
}
