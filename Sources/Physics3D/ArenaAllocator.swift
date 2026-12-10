//
//  ArenaAllocator.swift
//  Physics3D
//
//  Box3D's arena_allocator.h and arena_allocator.c: the stack allocator
//  (`b3Stack`), whose nested allocations fall back to the heap when it is
//  full, and the bump arena per step allocations come from.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//

let B3_MAX_STACK_ENTRIES: Int32 = 32

struct b3StackEntry {
    var data: UnsafeMutableRawPointer?
    var name: UnsafePointer<CChar>?
    var size: Int32
    var usedMalloc: Bool

    /// C's tail padding, as bytes of their own: Swift would otherwise put the
    /// next element of `b3Stack.entries`, and `entryCount` after the array,
    /// into it.
    private var padding: (UInt8, UInt8, UInt8) = (0, 0, 0)

    @inline(__always)
    init(data: UnsafeMutableRawPointer? = nil, name: UnsafePointer<CChar>? = nil, size: Int32 = 0, usedMalloc: Bool = false) {
        self.data = data
        self.name = name
        self.size = size
        self.usedMalloc = usedMalloc
    }
}

// This is a stack-like arena allocator used for fast per step allocations.
// You must nest allocate/free pairs. The code will B3_ASSERT
// if you try to interleave multiple allocate/free pairs.
// This allocator uses the heap if space is insufficient.
// I could remove the need to free entries individually.
struct b3Stack {
    var memory: UnsafeMutableRawPointer?
    var capacity: Int32
    var index: Int32

    var allocation: Int32
    var maxAllocation: Int32

    var entries: FixedArray32<b3StackEntry>
    var entryCount: Int32

    @inline(__always)
    init() {
        memory = nil
        capacity = 0
        index = 0
        allocation = 0
        maxAllocation = 0
        entries = FixedArray32(repeating: b3StackEntry())
        entryCount = 0
    }
}

func b3CreateStack(_ capacity: Int32) -> b3Stack {
    B3_ASSERT(capacity >= 0)
    var stack = b3Stack()
    stack.capacity = capacity
    stack.memory = b3Alloc(Int(capacity))
    return stack
}

func b3DestroyStack(_ stack: inout b3Stack) {
    b3Free(stack.memory, Int(stack.capacity))
}

/// `name` names the allocation for debugging, as C's string literal does.
func b3StackAlloc(_ stack: inout b3Stack, _ size: Int32, _ name: StaticString) -> UnsafeMutableRawPointer? {
    if stack.entryCount == B3_MAX_STACK_ENTRIES {
        B3_ASSERT(false)
        return nil
    }

    let alignedSize = ((size - 1) | (Int32(B3_ALIGNMENT) - 1)) + 1

    var entry = b3StackEntry()
    entry.size = alignedSize
    entry.name = name.hasPointerRepresentation ? UnsafeRawPointer(name.utf8Start).assumingMemoryBound(to: CChar.self) : nil
    if stack.index + alignedSize > stack.capacity {
        // fall back to the heap (undesirable)
        entry.data = b3Alloc(Int(alignedSize))
        entry.usedMalloc = true

        B3_ASSERT((Int(bitPattern: entry.data) & (B3_ALIGNMENT - 1)) == 0)
    } else {
        // C's `stack->memory + stack->index`: nil for a zero size on an empty stack.
        entry.data = stack.memory.map { $0 + Int(stack.index) }
        entry.usedMalloc = false
        stack.index += alignedSize

        B3_ASSERT((Int(bitPattern: entry.data) & (B3_ALIGNMENT - 1)) == 0)
    }

    stack.allocation += alignedSize
    if stack.allocation > stack.maxAllocation {
        stack.maxAllocation = stack.allocation
    }

    stack.entries[Int(stack.entryCount)] = entry
    stack.entryCount += 1
    return entry.data
}

/// `b3StackAlloc( stack, count * sizeof( T ), name )`, typed.
@inline(__always)
func b3StackAlloc<T>(_ stack: inout b3Stack, _ count: Int32, _ type: T.Type, _ name: StaticString) -> UnsafeMutablePointer<T>? {
    b3StackAlloc(&stack, count * Int32(MemoryLayout<T>.stride), name)?.bindMemory(to: T.self, capacity: Int(count))
}

func b3StackFree(_ stack: inout b3Stack, _ mem: UnsafeMutableRawPointer?) {
    let entryCount = stack.entryCount
    B3_ASSERT(entryCount > 0)
    let entry = stack.entries[Int(entryCount - 1)]
    B3_ASSERT(mem == entry.data)
    if entry.usedMalloc {
        b3Free(mem, Int(entry.size))
    } else {
        stack.index -= entry.size
    }
    stack.allocation -= entry.size
    stack.entryCount -= 1
}

/// `b3StackFree` of a typed allocation.
@inline(__always)
func b3StackFree<T>(_ stack: inout b3Stack, _ mem: UnsafeMutablePointer<T>?) {
    b3StackFree(&stack, UnsafeMutableRawPointer(mem))
}

// Grow the stack based on usage
func b3GrowStack(_ stack: inout b3Stack) {
    // Stack must not be in use
    B3_ASSERT(stack.allocation == 0)

    if stack.maxAllocation > stack.capacity {
        b3Free(stack.memory, Int(stack.capacity))
        stack.capacity = stack.maxAllocation + stack.maxAllocation / 2
        stack.memory = b3Alloc(Int(stack.capacity))
    }
}

func b3GetStackCapacity(_ stack: b3Stack) -> Int32 {
    stack.capacity
}

func b3GetStackAllocation(_ stack: b3Stack) -> Int32 {
    stack.allocation
}

func b3GetMaxStackAllocation(_ stack: b3Stack) -> Int32 {
    stack.maxAllocation
}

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
