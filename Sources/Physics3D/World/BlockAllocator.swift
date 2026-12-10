//
//  BlockAllocator.swift
//  Physics3D
//
//  Box3D's block_allocator.h and block_allocator.c: fixed size elements in
//  blocks of `B3_BLOCK_SIZE`, with a free list threaded through the freed
//  elements. SPDX-FileCopyrightText: 2026 Erin Catto
//  SPDX-License-Identifier: MIT
//

let B3_BLOCK_EXPONENT: Int32 = 8
let B3_BLOCK_SIZE: Int32 = 1 << B3_BLOCK_EXPONENT
let B3_BLOCK_ALIGNMENT: Int32 = 16

struct b3Block {
    var memory: UnsafeMutableRawPointer?

    @inline(__always)
    init(memory: UnsafeMutableRawPointer? = nil) {
        self.memory = memory
    }
}

struct b3BlockAllocator {
    var blocks: b3Array<b3Block>
    var freeList: UnsafeMutableRawPointer?
    var elementSize: Int32
    var nextIndex: Int32
    var allocationCount: Int32

    @inline(__always)
    init() {
        blocks = b3Array()
        freeList = nil
        elementSize = 0
        nextIndex = 0
        allocationCount = 0
    }
}

// Element must be large enough to hold a pointer. The element size is rounded up to B3_BLOCK_ALIGNMENT.
func b3CreateBlockAllocator(_ elementSize: Int32, _ initialCount: Int32) -> b3BlockAllocator {
    B3_ASSERT(elementSize >= Int32(MemoryLayout<UnsafeMutableRawPointer>.size))

    // The free list stores a pointer inside each element, so the stride must keep every element aligned.
    // Blocks come from b3Alloc, so a stride that is a multiple of B3_BLOCK_ALIGNMENT aligns all elements.
    let elementSize = ((elementSize - 1) | (B3_BLOCK_ALIGNMENT - 1)) + 1

    var allocator = b3BlockAllocator()

    b3Array_Create(&allocator.blocks)
    allocator.elementSize = elementSize
    allocator.freeList = nil
    allocator.nextIndex = 0
    allocator.allocationCount = 0

    if initialCount > 0 {
        let count = (initialCount + B3_BLOCK_SIZE - 1) >> B3_BLOCK_EXPONENT
        b3Array_Resize(&allocator.blocks, count)

        for i in 0 ..< allocator.blocks.count {
            allocator.blocks[i].memory = b3Alloc(Int(B3_BLOCK_SIZE * elementSize))
        }
    }

    return allocator
}

func b3DestroyBlockAllocator(_ allocator: inout b3BlockAllocator) {
    for i in 0 ..< allocator.blocks.count {
        b3Free(allocator.blocks[i].memory, Int(B3_BLOCK_SIZE * allocator.elementSize))
    }

    b3Array_Destroy(&allocator.blocks)
}

// Returns one element of elementSize contiguous bytes. Address is stable until freed.
func b3AllocateElement(_ allocator: inout b3BlockAllocator) -> UnsafeMutableRawPointer {
    allocator.allocationCount += 1

    // Pop from free list first
    if let element = allocator.freeList {
        allocator.freeList = element.load(as: UnsafeMutableRawPointer?.self)
        return element
    }

    let index = allocator.nextIndex
    allocator.nextIndex += 1

    let requiredBlockCount = (index >> B3_BLOCK_EXPONENT) + 1

    if requiredBlockCount > allocator.blocks.count {
        let oldCount = allocator.blocks.count
        b3Array_Resize(&allocator.blocks, requiredBlockCount)

        for i in oldCount ..< requiredBlockCount {
            allocator.blocks[i].memory = b3Alloc(Int(B3_BLOCK_SIZE * allocator.elementSize))
        }
    }

    let blockIndex = index >> B3_BLOCK_EXPONENT
    let blockOffset = index & (B3_BLOCK_SIZE - 1)

    return allocator.blocks[blockIndex].memory! + Int(blockOffset * allocator.elementSize)
}

func b3FreeElement(_ allocator: inout b3BlockAllocator, _ element: UnsafeMutableRawPointer) {
    B3_ASSERT(allocator.allocationCount > 0)
    B3_ASSERT((Int(bitPattern: element) & Int(B3_BLOCK_ALIGNMENT - 1)) == 0)

    allocator.allocationCount -= 1

    // Push onto free list
    element.storeBytes(of: allocator.freeList, as: UnsafeMutableRawPointer?.self)
    allocator.freeList = element
}
