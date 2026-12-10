//
//  Oracle+Bookkeeping.swift
//  Physics3DTests
//
//  Box3D's bookkeeping types (id_pool.h, bitset.h, block_allocator.h,
//  table.h, name_cache.h, arena_allocator.h's stack and parallel_for.h)
//  against Physics3D's, and their observable state compared: a description
//  of the first difference, or nil.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D

extension C {

    /// The bookkeeping types, as `layouts` has them.
    static let bookkeepingLayouts: [(String, Int, Int, Int, Int, Int)] = [
        bookkeepingRow(Physics3D.b3IdPool.self, CBox3DInternal.b3IdPool.self),
        bookkeepingRow(Physics3D.b3BitSet.self, CBox3DInternal.b3BitSet.self),
        bookkeepingRow(Physics3D.b3Block.self, CBox3DInternal.b3Block.self),
        bookkeepingRow(Physics3D.b3BlockAllocator.self, CBox3DInternal.b3BlockAllocator.self),
        bookkeepingRow(Physics3D.b3SetItem.self, CBox3DInternal.b3SetItem.self),
        bookkeepingRow(Physics3D.b3HashSet.self, CBox3DInternal.b3HashSet.self),
        bookkeepingRow(Physics3D.b3NameEntry.self, CBox3DInternal.b3NameEntry.self),
        bookkeepingRow(Physics3D.b3NameCache.self, CBox3DInternal.b3NameCache.self),
        bookkeepingRow(Physics3D.b3NameMap.self, CBox3DInternal.b3NameMap.self),
        bookkeepingRow(Physics3D.b3HashMapBucket<UInt32, Int32>.self, CBox3DInternal.b3NameMap_bucket.self),
        bookkeepingRow(Physics3D.b3StackEntry.self, CBox3DInternal.b3StackEntry.self),
        bookkeepingRow(Physics3D.b3Stack.self, CBox3DInternal.b3Stack.self),
        bookkeepingRow(Physics3D.b3ParallelForShared.self, CBox3DInternal.b3ParallelForShared.self),
        bookkeepingRow(Physics3D.b3ParallelForTask.self, CBox3DInternal.b3ParallelForTask.self),
    ]

    /// The bookkeeping types' field offsets, as `offsets` has them.
    static let bookkeepingOffsets: [(String, Int?, Int?)] = [
        ("b3IdPool.nextIndex", MemoryLayout<Physics3D.b3IdPool>.offset(of: \.nextIndex), MemoryLayout<CBox3DInternal.b3IdPool>.offset(of: \.nextIndex)),
        ("b3BitSet.blockCapacity", MemoryLayout<Physics3D.b3BitSet>.offset(of: \.blockCapacity), MemoryLayout<CBox3DInternal.b3BitSet>.offset(of: \.blockCapacity)),
        ("b3BitSet.blockCount", MemoryLayout<Physics3D.b3BitSet>.offset(of: \.blockCount), MemoryLayout<CBox3DInternal.b3BitSet>.offset(of: \.blockCount)),
        ("b3BlockAllocator.freeList", MemoryLayout<Physics3D.b3BlockAllocator>.offset(of: \.freeList), MemoryLayout<CBox3DInternal.b3BlockAllocator>.offset(of: \.freeList)),
        ("b3BlockAllocator.elementSize", MemoryLayout<Physics3D.b3BlockAllocator>.offset(of: \.elementSize), MemoryLayout<CBox3DInternal.b3BlockAllocator>.offset(of: \.elementSize)),
        ("b3BlockAllocator.nextIndex", MemoryLayout<Physics3D.b3BlockAllocator>.offset(of: \.nextIndex), MemoryLayout<CBox3DInternal.b3BlockAllocator>.offset(of: \.nextIndex)),
        ("b3BlockAllocator.allocationCount", MemoryLayout<Physics3D.b3BlockAllocator>.offset(of: \.allocationCount), MemoryLayout<CBox3DInternal.b3BlockAllocator>.offset(of: \.allocationCount)),
        ("b3SetItem.hash", MemoryLayout<Physics3D.b3SetItem>.offset(of: \.hash), MemoryLayout<CBox3DInternal.b3SetItem>.offset(of: \.hash)),
        ("b3HashSet.capacity", MemoryLayout<Physics3D.b3HashSet>.offset(of: \.capacity), MemoryLayout<CBox3DInternal.b3HashSet>.offset(of: \.capacity)),
        ("b3HashSet.count", MemoryLayout<Physics3D.b3HashSet>.offset(of: \.count), MemoryLayout<CBox3DInternal.b3HashSet>.offset(of: \.count)),
        ("b3NameEntry.length", MemoryLayout<Physics3D.b3NameEntry>.offset(of: \.length), MemoryLayout<CBox3DInternal.b3NameEntry>.offset(of: \.length)),
        ("b3NameEntry.name", MemoryLayout<Physics3D.b3NameEntry>.offset(of: \.name), MemoryLayout<CBox3DInternal.b3NameEntry>.offset(of: \.name)),
        ("b3NameCache.map", MemoryLayout<Physics3D.b3NameCache>.offset(of: \.map), MemoryLayout<CBox3DInternal.b3NameCache>.offset(of: \.map)),
        ("b3NameMap.buckets_mask", MemoryLayout<Physics3D.b3NameMap>.offset(of: \.bucketsMask), MemoryLayout<CBox3DInternal.b3NameMap>.offset(of: \.buckets_mask)),
        ("b3NameMap.buckets", MemoryLayout<Physics3D.b3NameMap>.offset(of: \.buckets), MemoryLayout<CBox3DInternal.b3NameMap>.offset(of: \.buckets)),
        ("b3NameMap.metadata", MemoryLayout<Physics3D.b3NameMap>.offset(of: \.metadata), MemoryLayout<CBox3DInternal.b3NameMap>.offset(of: \.metadata)),
        ("b3NameMap_bucket.val", MemoryLayout<Physics3D.b3HashMapBucket<UInt32, Int32>>.offset(of: \.val), MemoryLayout<CBox3DInternal.b3NameMap_bucket>.offset(of: \.val)),
        ("b3StackEntry.name", MemoryLayout<Physics3D.b3StackEntry>.offset(of: \.name), MemoryLayout<CBox3DInternal.b3StackEntry>.offset(of: \.name)),
        ("b3StackEntry.size", MemoryLayout<Physics3D.b3StackEntry>.offset(of: \.size), MemoryLayout<CBox3DInternal.b3StackEntry>.offset(of: \.size)),
        ("b3StackEntry.usedMalloc", MemoryLayout<Physics3D.b3StackEntry>.offset(of: \.usedMalloc), MemoryLayout<CBox3DInternal.b3StackEntry>.offset(of: \.usedMalloc)),
        ("b3Stack.capacity", MemoryLayout<Physics3D.b3Stack>.offset(of: \.capacity), MemoryLayout<CBox3DInternal.b3Stack>.offset(of: \.capacity)),
        ("b3Stack.index", MemoryLayout<Physics3D.b3Stack>.offset(of: \.index), MemoryLayout<CBox3DInternal.b3Stack>.offset(of: \.index)),
        ("b3Stack.allocation", MemoryLayout<Physics3D.b3Stack>.offset(of: \.allocation), MemoryLayout<CBox3DInternal.b3Stack>.offset(of: \.allocation)),
        ("b3Stack.maxAllocation", MemoryLayout<Physics3D.b3Stack>.offset(of: \.maxAllocation), MemoryLayout<CBox3DInternal.b3Stack>.offset(of: \.maxAllocation)),
        ("b3Stack.entries", MemoryLayout<Physics3D.b3Stack>.offset(of: \.entries), MemoryLayout<CBox3DInternal.b3Stack>.offset(of: \.entries)),
        ("b3Stack.entryCount", MemoryLayout<Physics3D.b3Stack>.offset(of: \.entryCount), MemoryLayout<CBox3DInternal.b3Stack>.offset(of: \.entryCount)),
        ("b3ParallelForShared.blockCount", MemoryLayout<Physics3D.b3ParallelForShared>.offset(of: \.blockCount), MemoryLayout<CBox3DInternal.b3ParallelForShared>.offset(of: \.blockCount)),
        ("b3ParallelForShared.blockSize", MemoryLayout<Physics3D.b3ParallelForShared>.offset(of: \.blockSize), MemoryLayout<CBox3DInternal.b3ParallelForShared>.offset(of: \.blockSize)),
        ("b3ParallelForShared.itemCount", MemoryLayout<Physics3D.b3ParallelForShared>.offset(of: \.itemCount), MemoryLayout<CBox3DInternal.b3ParallelForShared>.offset(of: \.itemCount)),
        ("b3ParallelForShared.callback", MemoryLayout<Physics3D.b3ParallelForShared>.offset(of: \.callback), MemoryLayout<CBox3DInternal.b3ParallelForShared>.offset(of: \.callback)),
        ("b3ParallelForShared.context", MemoryLayout<Physics3D.b3ParallelForShared>.offset(of: \.context), MemoryLayout<CBox3DInternal.b3ParallelForShared>.offset(of: \.context)),
        ("b3ParallelForTask.workerIndex", MemoryLayout<Physics3D.b3ParallelForTask>.offset(of: \.workerIndex), MemoryLayout<CBox3DInternal.b3ParallelForTask>.offset(of: \.workerIndex)),
    ]

    private static func bookkeepingRow<S, T>(_ s: S.Type, _ c: T.Type) -> (String, Int, Int, Int, Int, Int) {
        ("\(S.self)", MemoryLayout<S>.size, MemoryLayout<S>.stride, MemoryLayout<T>.stride, MemoryLayout<S>.alignment, MemoryLayout<T>.alignment)
    }

    // MARK: State

    /// An id pool's free array (count, capacity and ids) and next index.
    static func difference(_ s: Physics3D.b3IdPool, _ c: CBox3DInternal.b3IdPool) -> String? {
        if s.nextIndex != c.nextIndex {
            return "nextIndex \(s.nextIndex), C's \(c.nextIndex)"
        }
        if s.freeArray.count != c.freeArray.count || s.freeArray.capacity != c.freeArray.capacity {
            return "free array \(s.freeArray.count)/\(s.freeArray.capacity), C's \(c.freeArray.count)/\(c.freeArray.capacity)"
        }
        for i in 0 ..< Int(s.freeArray.count) where s.freeArray[i] != c.freeArray.data[i] {
            return "free id \(i): \(s.freeArray[i]), C's \(c.freeArray.data[i])"
        }
        return nil
    }

    /// A bit set's capacity, count and every word of its capacity.
    static func difference(_ s: Physics3D.b3BitSet, _ c: CBox3DInternal.b3BitSet) -> String? {
        if s.blockCapacity != c.blockCapacity || s.blockCount != c.blockCount {
            return "blocks \(s.blockCount)/\(s.blockCapacity), C's \(c.blockCount)/\(c.blockCapacity)"
        }
        for i in 0 ..< Int(s.blockCapacity) where s.bits![i] != c.bits[i] {
            return "word \(i): \(s.bits![i]), C's \(c.bits[i])"
        }
        return nil
    }

    /// A hash set's capacity, count and every slot.
    static func difference(_ s: Physics3D.b3HashSet, _ c: CBox3DInternal.b3HashSet) -> String? {
        if s.capacity != c.capacity || s.count != c.count {
            return "count \(s.count)/\(s.capacity), C's \(c.count)/\(c.capacity)"
        }
        for i in 0 ..< Int(s.capacity) {
            let a = s.items![i]
            let b = c.items[i]
            if a.key != b.key || a.hash != b.hash {
                return "slot \(i): (\(a.key), \(a.hash)), C's (\(b.key), \(b.hash))"
            }
        }
        return nil
    }

    /// An element of a block allocator as (block, index in block), or nil
    /// if it isn't one of its blocks'.
    static func element(_ p: UnsafeRawPointer?, _ blocks: [UnsafeRawPointer?], _ elementSize: Int32) -> (Int, Int)? {
        guard let p else {
            return nil
        }
        let blockBytes = Int(Physics3D.B3_BLOCK_SIZE * elementSize)
        for (i, block) in blocks.enumerated() {
            if let block, p >= block, p < block + blockBytes {
                let offset = p - block
                return offset % Int(elementSize) == 0 ? (i, offset / Int(elementSize)) : nil
            }
        }
        return nil
    }

    /// The free list as elements, head first.
    static func freeList(_ head: UnsafeMutableRawPointer?, _ blocks: [UnsafeRawPointer?], _ elementSize: Int32) -> [String] {
        var list: [String] = []
        var p = head
        while let q = p, list.count <= 1 << 16 {
            if let (b, i) = element(q, blocks, elementSize) {
                list.append("\(b):\(i)")
            } else {
                list.append("?")
            }
            p = q.load(as: UnsafeMutableRawPointer?.self)
        }
        return list
    }

    static func blocks(_ s: Physics3D.b3BlockAllocator) -> [UnsafeRawPointer?] {
        (0 ..< Int(s.blocks.count)).map { UnsafeRawPointer(s.blocks[$0].memory) }
    }

    static func blocks(_ c: CBox3DInternal.b3BlockAllocator) -> [UnsafeRawPointer?] {
        (0 ..< Int(c.blocks.count)).map { UnsafeRawPointer(c.blocks.data[$0].memory) }
    }

    /// A block allocator's blocks (count and capacity), sizes and counters,
    /// and its free list, element for element.
    static func difference(_ s: Physics3D.b3BlockAllocator, _ c: CBox3DInternal.b3BlockAllocator) -> String? {
        if s.blocks.count != c.blocks.count || s.blocks.capacity != c.blocks.capacity {
            return "blocks \(s.blocks.count)/\(s.blocks.capacity), C's \(c.blocks.count)/\(c.blocks.capacity)"
        }
        if s.elementSize != c.elementSize || s.nextIndex != c.nextIndex || s.allocationCount != c.allocationCount {
            return "(elementSize, nextIndex, allocationCount) (\(s.elementSize), \(s.nextIndex), \(s.allocationCount)), C's (\(c.elementSize), \(c.nextIndex), \(c.allocationCount))"
        }
        let a = freeList(s.freeList, blocks(s), s.elementSize)
        let b = freeList(c.freeList, blocks(c), c.elementSize)
        if a != b {
            return "free list \(a), C's \(b)"
        }
        return nil
    }

    static func string(_ p: UnsafePointer<CChar>?) -> String? {
        p.map { String(cString: $0) }
    }

    /// A name cache's entries (count, capacity, hashes, lengths and names)
    /// and its map: key count, bucket mask, and each bucket's metadatum and,
    /// where occupied, key and value.
    static func difference(_ s: Physics3D.b3NameCache, _ c: CBox3DInternal.b3NameCache) -> String? {
        if s.entries.count != c.entries.count || s.entries.capacity != c.entries.capacity {
            return "entries \(s.entries.count)/\(s.entries.capacity), C's \(c.entries.count)/\(c.entries.capacity)"
        }
        for i in 0 ..< Int(s.entries.count) {
            let a = s.entries[i]
            let b = c.entries.data[i]
            if a.hash != b.hash || a.length != b.length || string(a.name) != string(b.name) {
                return "entry \(i): (\(a.hash), \(a.length), \(string(a.name) ?? "nil")), C's (\(b.hash), \(b.length), \(string(b.name) ?? "nil"))"
            }
        }
        let map = s.map!.assumingMemoryBound(to: Physics3D.b3NameMap.self).pointee
        let cMap = c.map!.assumingMemoryBound(to: CBox3DInternal.b3NameMap.self).pointee
        if map.keyCount != cMap.key_count || map.bucketsMask != cMap.buckets_mask {
            return "map \(map.keyCount) keys, mask \(map.bucketsMask), C's \(cMap.key_count), \(cMap.buckets_mask)"
        }
        if map.bucketsMask == 0 {
            return nil
        }
        for i in 0 ..< map.bucketsMask + 1 + 4 {
            let m = map.metadata![i]
            let cm = cMap.metadata[i]
            if m != cm {
                return "metadatum \(i): \(m), C's \(cm)"
            }
            if i <= map.bucketsMask && m != 0 {
                let a = map.buckets![i]
                let b = cMap.buckets[i]
                if a.key != b.key || a.val != b.val {
                    return "bucket \(i): (\(a.key), \(a.val)), C's (\(b.key), \(b.val))"
                }
            }
        }
        return nil
    }

    /// A stack's capacity, index and allocations, and each entry's size,
    /// heap flag, offset into the stack and name.
    static func difference(_ s: Physics3D.b3Stack, _ c: CBox3DInternal.b3Stack) -> String? {
        if s.capacity != c.capacity || s.index != c.index || s.allocation != c.allocation || s.maxAllocation != c.maxAllocation || s.entryCount != c.entryCount {
            return "(capacity, index, allocation, maxAllocation, entryCount) (\(s.capacity), \(s.index), \(s.allocation), \(s.maxAllocation), \(s.entryCount)), C's (\(c.capacity), \(c.index), \(c.allocation), \(c.maxAllocation), \(c.entryCount))"
        }
        var cEntries = c.entries
        return withUnsafeBytes(of: &cEntries) { raw -> String? in
            let ce = raw.bindMemory(to: CBox3DInternal.b3StackEntry.self)
            for i in 0 ..< Int(s.entryCount) {
                let a = s.entries[i]
                let b = ce[i]
                if a.size != b.size || a.usedMalloc != b.usedMalloc || string(a.name) != string(b.name) {
                    return "entry \(i): (\(a.size), \(a.usedMalloc)), C's (\(b.size), \(b.usedMalloc))"
                }
                if a.usedMalloc == false {
                    let offset = UnsafeRawPointer(a.data!) - UnsafeRawPointer(s.memory!)
                    let cOffset = UnsafeRawPointer(b.data!) - UnsafeRawPointer(c.memory!)
                    if offset != cOffset {
                        return "entry \(i) offset \(offset), C's \(cOffset)"
                    }
                }
            }
            return nil
        }
    }
}
