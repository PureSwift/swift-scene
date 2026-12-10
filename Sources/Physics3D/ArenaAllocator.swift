//
//  ArenaAllocator.swift
//  Physics3D
//
//  Box3D's arena_allocator.h and arena_allocator.c: the bump arena per step
//  allocations come from. SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  Not ported yet: the stack allocator (`b3Stack`, `b3StackAlloc` and the
//  rest), which nothing ported so far uses.
//

// Heap-allocated fallback block tracked when an arena bump overflows.
struct b3OverflowBlock {
    var data: UnsafeMutableRawPointer?
    var size: Int32

    @inline(__always)
    init(data: UnsafeMutableRawPointer? = nil, size: Int32 = 0) {
        self.data = data
        self.size = size
    }
}

// Shared, heap-allocated state co-owned by every copy of a b3Arena.
// b3Arena is passed by value so its bump pointer auto-restores on
// function return, but overflow tracking and watermarks must persist
// across copies -- hence this pointer-shared block.
struct b3ArenaSharedState {
    var overflows: b3Array<b3OverflowBlock>
    var maxIndex: Int32 // high water mark of the bump pointer this step
    var overflowBytes: Int32 // total bytes in overflow blocks this step
    var peakDemand: Int32 // all-time peak of (maxIndex + overflowBytes), survives sync

    @inline(__always)
    init() {
        overflows = b3Array()
        maxIndex = 0
        overflowBytes = 0
        peakDemand = 0
    }
}

struct b3Arena {
    var memory: UnsafeMutableRawPointer?
    var capacity: Int32
    var index: Int32
    var shared: UnsafeMutablePointer<b3ArenaSharedState>?

    @inline(__always)
    init(memory: UnsafeMutableRawPointer? = nil, capacity: Int32 = 0, index: Int32 = 0, shared: UnsafeMutablePointer<b3ArenaSharedState>? = nil) {
        self.memory = memory
        self.capacity = capacity
        self.index = index
        self.shared = shared
    }
}

// 16-byte alignment for SSE2 + typical struct alignment.
let B3_ARENA_ALIGNMENT: Int32 = 16

@inline(__always)
func b3Bump(_ arena: inout b3Arena, _ size: Int32) -> UnsafeMutableRawPointer? {
    if size == 0 {
        return nil
    }

    let aligned = (arena.index + (B3_ARENA_ALIGNMENT - 1)) & ~(B3_ARENA_ALIGNMENT - 1)

    if aligned + size > arena.capacity {
        return b3ArenaOverflowAlloc(&arena, size)
    }

    arena.index = aligned + size
    if arena.index > arena.shared!.pointee.maxIndex {
        arena.shared!.pointee.maxIndex = arena.index
    }
    return arena.memory! + Int(aligned)
}

/// `b3Bump( arena, count * sizeof( T ) )`, typed. Nil when `count` is zero,
/// as C's.
@inline(__always)
func b3Bump<T>(_ arena: inout b3Arena, _ count: Int32, _ type: T.Type) -> UnsafeMutablePointer<T>? {
    b3Bump(&arena, count * Int32(MemoryLayout<T>.stride))?.bindMemory(to: T.self, capacity: Int(count))
}

func b3CreateArena(_ capacity: Int32) -> b3Arena {
    let c = capacity > 8 ? capacity : 8
    let shared = b3Alloc(MemoryLayout<b3ArenaSharedState>.stride)!.bindMemory(to: b3ArenaSharedState.self, capacity: 1)
    shared.initialize(to: b3ArenaSharedState())

    return b3Arena(memory: b3Alloc(Int(c)), capacity: c, index: 0, shared: shared)
}

func b3DestroyArena(_ arena: inout b3Arena) {
    if let shared = arena.shared {
        for i in 0 ..< shared.pointee.overflows.count {
            b3Free(shared.pointee.overflows[i].data, Int(shared.pointee.overflows[i].size))
        }
        b3Array_Destroy(&shared.pointee.overflows)
        b3Free(UnsafeMutableRawPointer(shared), MemoryLayout<b3ArenaSharedState>.stride)
    }
    b3Free(arena.memory, Int(arena.capacity))
    arena = b3Arena()
}

// Heap-allocate an overflow block, register it in the shared state, return it.
func b3ArenaOverflowAlloc(_ arena: inout b3Arena, _ size: Int32) -> UnsafeMutableRawPointer? {
    let shared = arena.shared!
    let data = b3Alloc(Int(size))
    let block = b3OverflowBlock(data: data, size: size)
    b3Array_Push(&shared.pointee.overflows, block)
    shared.pointee.overflowBytes += size
    return data
}

// Call between simulation steps. Frees this step's overflow blocks and grows
// the backing capacity if last step's demand (maxIndex + overflowBytes) exceeded it.
func b3ArenaSync(_ arena: inout b3Arena) {
    let shared = arena.shared!

    for i in 0 ..< shared.pointee.overflows.count {
        b3Free(shared.pointee.overflows[i].data, Int(shared.pointee.overflows[i].size))
    }
    b3Array_Clear(&shared.pointee.overflows)

    let demand = shared.pointee.maxIndex + shared.pointee.overflowBytes
    if demand > shared.pointee.peakDemand {
        shared.pointee.peakDemand = demand
    }
    if demand > arena.capacity {
        b3Free(arena.memory, Int(arena.capacity))
        let newCapacity = demand + demand / 2
        arena.memory = b3Alloc(Int(newCapacity))
        arena.capacity = newCapacity
    }

    arena.index = 0
    shared.pointee.maxIndex = 0
    shared.pointee.overflowBytes = 0
}
