//
//  Table.swift
//  Physics3D
//
//  Box3D's table.h and table.c: the hash set of shape pair keys, open
//  addressing with linear probing over a power of two capacity, each item
//  keeping its 32-bit hash. `b3CountSetBits`, which table.c also has, is in
//  BitSet.swift. SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  Box3D's probe counter (`b3_probeCount`) is only in its debug build, and
//  isn't ported.
//

// I need a good hash because the keys are built from pairs of increasing integers.
// A simple hash like hash = (integer1 XOR integer2) has many collisions.
// https://lemire.me/blog/2018/08/15/fast-strongly-universal-64-bit-hashing-everywhere/
// https://preshing.com/20130107/this-hash-set-is-faster-than-a-judy-array/
// todo try: https://www.jandrewrogers.com/2019/02/12/fast-perfect-hashing/
// todo try:
// https://probablydance.com/2018/06/16/fibonacci-hashing-the-optimization-that-the-world-forgot-or-a-better-alternative-to-integer-modulo/
@inline(__always)
func b3KeyHash(_ key: UInt64) -> UInt32 {
    var h = key
    h ^= h >> 33
    h = h &* 0xff51_afd7_ed55_8ccd
    h ^= h >> 33
    h = h &* 0xc4ce_b9fe_1a85_ec53
    h ^= h >> 33

    return UInt32(truncatingIfNeeded: h)
}

struct b3SetItem {
    var key: UInt64
    var hash: UInt32

    @inline(__always)
    init(key: UInt64 = 0, hash: UInt32 = 0) {
        self.key = key
        self.hash = hash
    }
}

struct b3HashSet {
    var items: UnsafeMutablePointer<b3SetItem>?
    var capacity: UInt32
    var count: UInt32

    @inline(__always)
    init() {
        items = nil
        capacity = 0
        count = 0
    }
}

let B3_SHAPE_MASK: Int32 = B3_MAX_SHAPES - 1
let B3_CHILD_MASK: Int32 = B3_MAX_CHILD_SHAPES - 1

/// The key of a pair of shapes and a child, the smaller shape id first: the
/// shape ids in the top two `B3_SHAPE_POWER` bit fields and the child in the
/// low `B3_CHILD_POWER` bits.
@inline(__always)
func b3ShapePairKey(_ s1: Int32, _ s2: Int32, _ c: Int32) -> UInt64 {
    if s1 < s2 {
        return (UInt64(UInt32(bitPattern: B3_SHAPE_MASK & s1)) << UInt64(64 - B3_SHAPE_POWER)) |
            (UInt64(UInt32(bitPattern: B3_SHAPE_MASK & s2)) << UInt64(64 - 2 * B3_SHAPE_POWER)) |
            UInt64(UInt32(bitPattern: B3_CHILD_MASK & c))
    }

    return (UInt64(UInt32(bitPattern: B3_SHAPE_MASK & s2)) << UInt64(64 - B3_SHAPE_POWER)) |
        (UInt64(UInt32(bitPattern: B3_SHAPE_MASK & s1)) << UInt64(64 - 2 * B3_SHAPE_POWER)) |
        UInt64(UInt32(bitPattern: B3_CHILD_MASK & c))
}

func b3CreateSet(_ capacity: Int32) -> b3HashSet {
    var set = b3HashSet()

    // Capacity must be a power of 2
    if capacity > 16 {
        set.capacity = UInt32(bitPattern: b3RoundUpPowerOf2(capacity))
    } else {
        set.capacity = 16
    }

    set.count = 0
    set.items = b3Alloc(Int(set.capacity) * MemoryLayout<b3SetItem>.stride)!.bindMemory(to: b3SetItem.self, capacity: Int(set.capacity))
    set.items!.initialize(repeating: b3SetItem(), count: Int(set.capacity))

    return set
}

func b3DestroySet(_ set: inout b3HashSet) {
    b3Free(UnsafeMutableRawPointer(set.items), Int(set.capacity) * MemoryLayout<b3SetItem>.stride)
    set.items = nil
    set.count = 0
    set.capacity = 0
}

func b3ClearSet(_ set: inout b3HashSet) {
    set.count = 0
    set.items!.update(repeating: b3SetItem(), count: Int(set.capacity))
}

private func b3FindSlot(_ set: b3HashSet, _ key: UInt64, _ hash: UInt32) -> Int32 {
    let capacity = set.capacity
    var index = Int32(bitPattern: hash & (capacity - 1))
    let items = set.items!
    while items[Int(index)].hash != 0 && items[Int(index)].key != key {
        index = (index + 1) & Int32(bitPattern: capacity - 1)
    }

    return index
}

private func b3AddKeyHaveCapacity(_ set: inout b3HashSet, _ key: UInt64, _ hash: UInt32) {
    let index = Int(b3FindSlot(set, key, hash))
    let items = set.items!
    B3_ASSERT(items[index].hash == 0)

    items[index].key = key
    items[index].hash = hash
    set.count += 1
}

private func b3GrowTable(_ set: inout b3HashSet) {
    let oldCount = set.count

    let oldCapacity = set.capacity
    let oldItems = set.items!

    set.count = 0
    // Capacity must be a power of 2
    set.capacity = 2 * oldCapacity
    set.items = b3Alloc(Int(set.capacity) * MemoryLayout<b3SetItem>.stride)!.bindMemory(to: b3SetItem.self, capacity: Int(set.capacity))
    set.items!.initialize(repeating: b3SetItem(), count: Int(set.capacity))

    // Transfer items into new array
    for i in 0 ..< Int(oldCapacity) {
        let item = oldItems + i
        if item.pointee.hash == 0 {
            // this item was empty
            continue
        }

        b3AddKeyHaveCapacity(&set, item.pointee.key, item.pointee.hash)
    }

    B3_ASSERT(set.count == oldCount)

    b3Free(UnsafeMutableRawPointer(oldItems), Int(oldCapacity) * MemoryLayout<b3SetItem>.stride)
}

func b3ContainsKey(_ set: b3HashSet, _ key: UInt64) -> Bool {
    // key of zero is a sentinel
    B3_ASSERT(key != 0)
    let hash = b3KeyHash(key)
    let index = Int(b3FindSlot(set, key, hash))
    return set.items![index].key == key
}

// The caller already has the hash, which lets a batch prefetch the slots before probing them.
func b3ContainsHashedKey(_ set: b3HashSet, _ key: UInt64, _ hash: UInt32) -> Bool {
    B3_ASSERT(key != 0)
    B3_ASSERT(hash == b3KeyHash(key))
    let index = Int(b3FindSlot(set, key, hash))
    return set.items![index].key == key
}

func b3GetHashSetBytes(_ set: b3HashSet) -> Int32 {
    Int32(bitPattern: set.capacity) * Int32(MemoryLayout<b3SetItem>.stride)
}

/// Returns true if key was already in set
@discardableResult
func b3AddKey(_ set: inout b3HashSet, _ key: UInt64) -> Bool {
    // key of zero is a sentinel
    B3_ASSERT(key != 0)

    let hash = b3KeyHash(key)
    B3_ASSERT(hash != 0)

    let index = Int(b3FindSlot(set, key, hash))
    if set.items![index].hash != 0 {
        // Already in set
        B3_ASSERT(set.items![index].hash == hash && set.items![index].key == key)
        return true
    }

    if 2 * set.count >= set.capacity {
        b3GrowTable(&set)
    }

    b3AddKeyHaveCapacity(&set, key, hash)
    return false
}

/// Returns true if the key was found
/// See https://en.wikipedia.org/wiki/Open_addressing
@discardableResult
func b3RemoveKey(_ set: inout b3HashSet, _ key: UInt64) -> Bool {
    let hash = b3KeyHash(key)
    var i = b3FindSlot(set, key, hash)
    let items = set.items!
    if items[Int(i)].hash == 0 {
        // Not in set
        return false
    }

    // Mark item i as unoccupied
    items[Int(i)].key = 0
    items[Int(i)].hash = 0

    B3_ASSERT(set.count > 0)
    set.count -= 1

    // Attempt to fill item i
    var j = i
    let capacity = set.capacity
    while true {
        j = (j + 1) & Int32(bitPattern: capacity - 1)
        if items[Int(j)].hash == 0 {
            break
        }

        // k is the first item for the hash of j
        let k = Int32(bitPattern: items[Int(j)].hash & (capacity - 1))

        // determine if k lies cyclically in (i,j]
        // i <= j: | i..k..j |
        // i > j: |.k..j  i....| or |....j     i..k.|
        if i <= j {
            if i < k && k <= j {
                continue
            }
        } else {
            if i < k || k <= j {
                continue
            }
        }

        // Move j into i
        items[Int(i)] = items[Int(j)]

        // Mark item j as unoccupied
        items[Int(j)].key = 0
        items[Int(j)].hash = 0

        i = j
    }

    return true
}
