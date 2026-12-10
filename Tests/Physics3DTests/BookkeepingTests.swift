//
//  BookkeepingTests.swift
//  Physics3DTests
//
//  The world's bookkeeping structures against Box3D's: seeded random
//  sequences of operations run through both, with the results and the full
//  observable state compared after every step.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

@Suite struct BookkeepingTests {

    // MARK: Layouts

    @Test func layoutsAreBox3DsLayouts() {
        for (name, size, stride, cStride, alignment, cAlignment) in C.bookkeepingLayouts {
            #expect(stride == cStride, "\(name): stride \(stride), C's \(cStride)")
            #expect(size <= cStride, "\(name): size \(size), C's stride \(cStride)")
            #expect(alignment == cAlignment, "\(name): alignment \(alignment), C's \(cAlignment)")
        }
        #expect(MemoryLayout<Physics3D.b3NameMap>.stride == MemoryLayout<CBox3DInternal.b3NameMap>.size)
    }

    @Test func layoutsKeepFieldOffsets() {
        for (name, offset, cOffset) in C.bookkeepingOffsets {
            #expect(offset != nil && offset == cOffset, "\(name): offset \(String(describing: offset)), C's \(String(describing: cOffset))")
        }
    }

    @Test func constantsAreBox3Ds() {
        #expect(Physics3D.B3_BLOCK_EXPONENT == CBox3DInternal.B3_BLOCK_EXPONENT)
        #expect(Physics3D.B3_BLOCK_ALIGNMENT == CBox3DInternal.B3_BLOCK_ALIGNMENT)
        #expect(Physics3D.B3_MAX_STACK_ENTRIES == CBox3DInternal.B3_MAX_STACK_ENTRIES)
        #expect(Physics3D.B3_NULL_NAME == CBox3DInternal.B3_NULL_NAME)
    }

    /// `b3CreateMutex` and `b3CreateSemaphore` allocate as many bytes as
    /// Box3D's.
    @Test func mutexAndSemaphoreSizes() {
        #expect(Physics3D.b3MutexByteCount == Int(CBox3DInternal.b3x_MutexByteCount()))
        #expect(Physics3D.b3SemaphoreByteCount == Int(CBox3DInternal.b3x_SemaphoreByteCount()))

        let mutex = Physics3D.b3CreateMutex()
        Physics3D.b3LockMutex(mutex)
        Physics3D.b3UnlockMutex(mutex)
        Physics3D.b3DestroyMutex(mutex)
        let semaphore = Physics3D.b3CreateSemaphore(0)
        Physics3D.b3SignalSemaphore(semaphore)
        Physics3D.b3WaitSemaphore(semaphore)
        Physics3D.b3DestroySemaphore(semaphore)
    }

    // MARK: Id pool

    @Test(arguments: 0 ..< 8) func idPool(seed: Int) {
        var r = Random(seed: 0x1D00_0000 &+ UInt64(seed))
        var s = Physics3D.b3CreateIdPool()
        var c = CBox3DInternal.b3CreateIdPool()
        defer {
            Physics3D.b3DestroyIdPool(&s)
            CBox3DInternal.b3DestroyIdPool(&c)
        }
        var used: [Int32] = []

        if let d = C.difference(s, c) {
            Issue.record("seed \(seed), created: \(d)")
            return
        }

        // Grow, then shrink, then churn.
        for step in 0 ..< 3000 {
            let allocBias = step < 1000 ? 4 : step < 2000 ? 1 : 2
            if used.isEmpty || r.int(0 ... allocBias) != 0 {
                let id = Physics3D.b3AllocId(&s)
                let cId = CBox3DInternal.b3AllocId(&c)
                if id != cId {
                    Issue.record("seed \(seed), step \(step): b3AllocId \(id), C's \(cId)")
                    return
                }
                used.append(id)
            } else {
                let id = used.remove(at: r.int(0 ... used.count - 1))
                Physics3D.b3FreeId(&s, id)
                CBox3DInternal.b3FreeId(&c, id)
                Physics3D.b3ValidateFreeId(s, id)
                CBox3DInternal.b3ValidateFreeId(&c, id)
            }

            if let d = C.difference(s, c) {
                Issue.record("seed \(seed), step \(step): \(d)")
                return
            }
            if Physics3D.b3GetIdCount(s) != CBox3DInternal.b3x_GetIdCount(&c) || Physics3D.b3GetIdCapacity(s) != CBox3DInternal.b3x_GetIdCapacity(&c)
                || Physics3D.b3GetIdBytes(s) != CBox3DInternal.b3x_GetIdBytes(&c) {
                Issue.record("seed \(seed), step \(step): getters differ")
                return
            }
        }
    }

    // MARK: Bit set

    @Test(arguments: 0 ..< 8) func bitSet(seed: Int) {
        var r = Random(seed: 0xB175_0000 &+ UInt64(seed))
        let capacity = UInt32(r.int(1 ... 300))
        var s = Physics3D.b3CreateBitSet(capacity)
        var c = CBox3DInternal.b3CreateBitSet(capacity)
        var s2 = Physics3D.b3CreateBitSet(UInt32(64))
        var c2 = CBox3DInternal.b3CreateBitSet(64)
        defer {
            Physics3D.b3DestroyBitSet(&s)
            CBox3DInternal.b3DestroyBitSet(&c)
            Physics3D.b3DestroyBitSet(&s2)
            CBox3DInternal.b3DestroyBitSet(&c2)
        }
        let initialCount = UInt32(r.int(0 ... 400))
        Physics3D.b3SetBitCountAndClear(&s, initialCount)
        CBox3DInternal.b3SetBitCountAndClear(&c, initialCount)

        for step in 0 ..< 2000 {
            let bitLimit = min(Int(s.blockCount) * 64 + 200, 15000)
            let bit = UInt32(r.int(0 ... bitLimit))
            switch r.int(0 ... 9) {
            case 0, 1, 2:
                if bit / 64 < s.blockCount {
                    Physics3D.b3SetBit(&s, bit)
                    CBox3DInternal.b3x_SetBit(&c, bit)
                }
            case 3, 4:
                Physics3D.b3SetBitGrow(&s, bit)
                CBox3DInternal.b3x_SetBitGrow(&c, bit)
            case 5, 6:
                Physics3D.b3ClearBit(&s, bit)
                CBox3DInternal.b3x_ClearBit(&c, bit)
            case 7:
                // Bounded, as are the counts below, so the set stays small.
                if s.blockCount < 200 {
                    let blockCount = s.blockCount + UInt32(r.int(1 ... 20))
                    Physics3D.b3GrowBitSet(&s, blockCount)
                    CBox3DInternal.b3GrowBitSet(&c, blockCount)
                }
            case 8:
                if r.int(0 ... 9) == 0 {
                    let count = UInt32(r.int(0 ... min(Int(s.blockCapacity) * 64 * 2, 15000)))
                    Physics3D.b3SetBitCountAndClear(&s, count)
                    CBox3DInternal.b3SetBitCountAndClear(&c, count)
                }
            default:
                // A union with a second set of the same block count.
                Physics3D.b3SetBitCountAndClear(&s2, s.blockCount * 64)
                CBox3DInternal.b3SetBitCountAndClear(&c2, c.blockCount * 64)
                for _ in 0 ..< r.int(0 ... 8) where s2.blockCount > 0 {
                    let b = UInt32(r.int(0 ... Int(s2.blockCount) * 64 - 1))
                    Physics3D.b3SetBit(&s2, b)
                    CBox3DInternal.b3x_SetBit(&c2, b)
                }
                Physics3D.b3InPlaceUnion(&s, s2)
                CBox3DInternal.b3InPlaceUnion(&c, &c2)
                if let d = C.difference(s2, c2) {
                    Issue.record("seed \(seed), step \(step), second set: \(d)")
                    return
                }
            }

            if let d = C.difference(s, c) {
                Issue.record("seed \(seed), step \(step): \(d)")
                return
            }
            let probe = UInt32(r.int(0 ... bitLimit))
            if Physics3D.b3GetBit(s, probe) != CBox3DInternal.b3x_GetBit(&c, probe) || Physics3D.b3CountSetBits(s) != CBox3DInternal.b3CountSetBits(&c)
                || Physics3D.b3GetBitSetBytes(s) != CBox3DInternal.b3x_GetBitSetBytes(&c) {
                Issue.record("seed \(seed), step \(step): getters differ")
                return
            }
        }
    }

    // MARK: Hash set

    @Test func keyHashAndShapePairKey() {
        var r = Random(seed: 0x4A54)
        for i in 0 ..< 20000 {
            let key = r.next()
            #expect(Physics3D.b3KeyHash(key) == CBox3DInternal.b3x_KeyHash(key), "b3KeyHash(\(key))")
            let s1 = i % 4 == 0 ? Int32(truncatingIfNeeded: r.next()) : r.int32(0 ... 100)
            let s2 = i % 4 == 1 ? Int32(truncatingIfNeeded: r.next()) : r.int32(0 ... 100)
            let child = i % 4 == 2 ? Int32(truncatingIfNeeded: r.next()) : r.int32(0 ... 100)
            #expect(Physics3D.b3ShapePairKey(s1, s2, child) == CBox3DInternal.b3x_ShapePairKey(s1, s2, child), "b3ShapePairKey(\(s1), \(s2), \(child))")
        }
    }

    @Test(arguments: 0 ..< 8) func hashSet(seed: Int) {
        var r = Random(seed: 0x7AB1_E000 &+ UInt64(seed))
        let capacity = Int32(r.int(0 ... 100))
        var s = Physics3D.b3CreateSet(capacity)
        var c = CBox3DInternal.b3CreateSet(capacity)
        defer {
            Physics3D.b3DestroySet(&s)
            CBox3DInternal.b3DestroySet(&c)
        }
        if let d = C.difference(s, c) {
            Issue.record("seed \(seed), created: \(d)")
            return
        }

        // Keys as Box3D makes them, from shape pairs and children, and some
        // that collide in the low bits.
        let shapeLimit = r.int(4 ... 200)
        func randomKey(_ r: inout Random) -> UInt64 {
            if r.int(0 ... 9) == 0 {
                let key = r.next()
                return key == 0 ? 1 : key
            }
            let s1 = r.int32(0 ... shapeLimit)
            var s2 = r.int32(0 ... shapeLimit)
            if s1 == s2 {
                s2 += 1
            }
            return Physics3D.b3ShapePairKey(s1, s2, r.int32(0 ... 3))
        }

        var keys: [UInt64] = []
        for step in 0 ..< 4000 {
            let phase = step / 1000
            let op = r.int(0 ... 9)
            if op < (phase == 2 ? 3 : 6) {
                let key = randomKey(&r)
                let a = Physics3D.b3AddKey(&s, key)
                let b = CBox3DInternal.b3AddKey(&c, key)
                if a != b {
                    Issue.record("seed \(seed), step \(step): b3AddKey(\(key)) \(a), C's \(b)")
                    return
                }
                if a == false {
                    keys.append(key)
                }
            } else if op < 9 {
                let key = keys.isEmpty || r.int(0 ... 4) == 0 ? randomKey(&r) : keys[r.int(0 ... keys.count - 1)]
                let a = Physics3D.b3RemoveKey(&s, key)
                let b = CBox3DInternal.b3RemoveKey(&c, key)
                if a != b {
                    Issue.record("seed \(seed), step \(step): b3RemoveKey(\(key)) \(a), C's \(b)")
                    return
                }
                keys.removeAll { $0 == key }
            } else if r.int(0 ... 49) == 0 {
                Physics3D.b3ClearSet(&s)
                CBox3DInternal.b3ClearSet(&c)
                keys.removeAll()
            }

            if let d = C.difference(s, c) {
                Issue.record("seed \(seed), step \(step): \(d)")
                return
            }
            let probe = keys.isEmpty || r.bool() ? randomKey(&r) : keys[r.int(0 ... keys.count - 1)]
            let hash = Physics3D.b3KeyHash(probe)
            if Physics3D.b3ContainsKey(s, probe) != CBox3DInternal.b3ContainsKey(&c, probe)
                || Physics3D.b3ContainsHashedKey(s, probe, hash) != CBox3DInternal.b3ContainsHashedKey(&c, probe, hash)
                || Physics3D.b3GetHashSetBytes(s) != CBox3DInternal.b3GetHashSetBytes(&c) {
                Issue.record("seed \(seed), step \(step): queries of \(probe) differ")
                return
            }
        }
    }

    // MARK: Block allocator

    @Test(arguments: 0 ..< 8) func blockAllocator(seed: Int) {
        var r = Random(seed: 0xB10C_0000 &+ UInt64(seed))
        let elementSize = Int32(r.int(8 ... 200))
        let initialCount = Int32(r.int(0 ... 600))
        var s = Physics3D.b3CreateBlockAllocator(elementSize, initialCount)
        var c = CBox3DInternal.b3CreateBlockAllocator(elementSize, initialCount)
        defer {
            Physics3D.b3DestroyBlockAllocator(&s)
            CBox3DInternal.b3DestroyBlockAllocator(&c)
        }
        if let d = C.difference(s, c) {
            Issue.record("seed \(seed), created: \(d)")
            return
        }

        var used: [(UnsafeMutableRawPointer, UnsafeMutableRawPointer)] = []
        for step in 0 ..< 3000 {
            let allocBias = step < 1500 ? 3 : 1
            if used.isEmpty || r.int(0 ... allocBias) != 0 {
                let a = Physics3D.b3AllocateElement(&s)
                let b = CBox3DInternal.b3AllocateElement(&c)!
                let ea = C.element(a, C.blocks(s), s.elementSize)
                let eb = C.element(b, C.blocks(c), c.elementSize)
                if ea == nil || eb == nil || ea! != eb! {
                    Issue.record("seed \(seed), step \(step): element \(String(describing: ea)), C's \(String(describing: eb))")
                    return
                }
                // Write over the element, as its user does.
                a.initializeMemory(as: UInt8.self, repeating: 0xA5, count: Int(elementSize))
                b.initializeMemory(as: UInt8.self, repeating: 0xA5, count: Int(elementSize))
                used.append((a, b))
            } else {
                let (a, b) = used.remove(at: r.int(0 ... used.count - 1))
                Physics3D.b3FreeElement(&s, a)
                CBox3DInternal.b3FreeElement(&c, b)
            }

            if let d = C.difference(s, c) {
                Issue.record("seed \(seed), step \(step): \(d)")
                return
            }
        }
    }

    // MARK: Name cache

    @Test func hash32() {
        var r = Random(seed: 0x4A5_4320)
        for _ in 0 ..< 2000 {
            let bytes = (0 ..< r.int(0 ... 40)).map { _ in UInt8(truncatingIfNeeded: r.next()) }
            bytes.withUnsafeBytes { raw in
                let p = raw.baseAddress ?? UnsafeRawPointer(bitPattern: 16)!
                #expect(Physics3D.b3Hash32(p, raw.count) == CBox3DInternal.b3Hash32(p, raw.count), "b3Hash32(\(bytes))")
            }
        }
    }

    @Test(arguments: 0 ..< 8) func nameCache(seed: Int) {
        var r = Random(seed: 0x4A3E_0000 &+ UInt64(seed))
        var s = Physics3D.b3CreateNameCache()
        var c = CBox3DInternal.b3CreateNameCache()
        defer {
            Physics3D.b3DestroyNameCache(&s)
            CBox3DInternal.b3DestroyNameCache(&c)
        }
        if let d = C.difference(s, c) {
            Issue.record("seed \(seed), created: \(d)")
            return
        }

        let letters = Array("abcdefgh_0123 ".utf8)
        let nameLimit = r.int(1 ... 6)
        var ids: [UInt32] = []
        for step in 0 ..< 1500 {
            let name = String(decoding: (0 ..< r.int(0 ... nameLimit)).map { _ in letters[r.int(0 ... letters.count - 1)] }, as: UTF8.self)
            switch r.int(0 ... 9) {
            case 0:
                // A null name.
                let a = Physics3D.b3AddName(&s, nil)
                let b = CBox3DInternal.b3AddName(&c, nil)
                if a != b {
                    Issue.record("seed \(seed), step \(step): b3AddName(NULL) \(a), C's \(b)")
                    return
                }
            case 1:
                // A loaded name, whose copy the cache takes.
                let id = r.bool() || ids.isEmpty ? UInt32(truncatingIfNeeded: r.next() % 4) : ids[r.int(0 ... ids.count - 1)]
                let length = name.utf8.count
                let a = Physics3D.b3Alloc(length + 1)!.bindMemory(to: CChar.self, capacity: length + 1)
                let b = CBox3DInternal.b3Alloc(length + 1)!.bindMemory(to: CChar.self, capacity: length + 1)
                name.withCString {
                    a.update(from: $0, count: length + 1)
                    b.update(from: $0, count: length + 1)
                }
                Physics3D.b3LoadName(&s, id, a, Int32(length))
                CBox3DInternal.b3LoadName(&c, id, b, Int32(length))
            default:
                let (a, b) = name.withCString { (Physics3D.b3AddName(&s, $0), CBox3DInternal.b3AddName(&c, $0)) }
                if a != b {
                    Issue.record("seed \(seed), step \(step): b3AddName(\"\(name)\") \(a), C's \(b)")
                    return
                }
                ids.append(a)
            }

            if let d = C.difference(s, c) {
                Issue.record("seed \(seed), step \(step): \(d)")
                return
            }
            let probe = ids.isEmpty || r.bool() ? UInt32(truncatingIfNeeded: r.next() % 8) : ids[r.int(0 ... ids.count - 1)]
            let a = C.string(Physics3D.b3FindName(s, probe))
            let b = C.string(CBox3DInternal.b3FindName(&c, probe))
            let da = "default".withCString { C.string(Physics3D.b3FindNameWithDefault(s, probe, $0)) }
            let db = "default".withCString { C.string(CBox3DInternal.b3x_FindNameWithDefault(&c, probe, $0)) }
            if a != b || da != db {
                Issue.record("seed \(seed), step \(step): b3FindName(\(probe)) \(a ?? "nil"), C's \(b ?? "nil")")
                return
            }
        }
    }

    // MARK: Stack

    @Test(arguments: 0 ..< 8) func stack(seed: Int) {
        var r = Random(seed: 0x57AC_0000 &+ UInt64(seed))
        let capacity = Int32(r.int(0 ... 4096))
        var s = Physics3D.b3CreateStack(capacity)
        var c = CBox3DInternal.b3CreateStack(capacity)
        defer {
            Physics3D.b3DestroyStack(&s)
            CBox3DInternal.b3DestroyStack(&c)
        }
        if let d = C.difference(s, c) {
            Issue.record("seed \(seed), created: \(d)")
            return
        }

        // The name C's stack keeps: a string that outlives the calls, as C's literals do.
        let cName = UnsafeMutablePointer<CChar>.allocate(capacity: 5)
        _ = "test".withCString { cName.update(from: $0, count: 5) }
        defer { cName.deallocate() }

        var live: [(UnsafeMutableRawPointer?, UnsafeMutableRawPointer?)] = []
        for step in 0 ..< 3000 {
            if live.count < Int(Physics3D.B3_MAX_STACK_ENTRIES) && (live.isEmpty || r.int(0 ... 2) != 0) {
                let size = Int32(r.int(1 ... 700))
                let a = Physics3D.b3StackAlloc(&s, size, "test")
                let b = CBox3DInternal.b3StackAlloc(&c, size, cName)
                a?.initializeMemory(as: UInt8.self, repeating: 0x5A, count: Int(size))
                b?.initializeMemory(as: UInt8.self, repeating: 0x5A, count: Int(size))
                live.append((a, b))
            } else {
                let (a, b) = live.removeLast()
                Physics3D.b3StackFree(&s, a)
                CBox3DInternal.b3StackFree(&c, b)
                if live.isEmpty && r.bool() {
                    Physics3D.b3GrowStack(&s)
                    CBox3DInternal.b3GrowStack(&c)
                }
            }

            if let d = C.difference(s, c) {
                Issue.record("seed \(seed), step \(step): \(d)")
                return
            }
            if Physics3D.b3GetStackCapacity(s) != CBox3DInternal.b3GetStackCapacity(&c) || Physics3D.b3GetStackAllocation(s) != CBox3DInternal.b3GetStackAllocation(&c)
                || Physics3D.b3GetMaxStackAllocation(s) != CBox3DInternal.b3GetMaxStackAllocation(&c) {
                Issue.record("seed \(seed), step \(step): getters differ")
                return
            }
        }
        while let (a, b) = live.popLast() {
            Physics3D.b3StackFree(&s, a)
            CBox3DInternal.b3StackFree(&c, b)
        }
    }

    // MARK: Parallel for

    @Test func parallelFor() {
        var r = Random(seed: 0x9A7A_11E1)
        let shared = UnsafeMutablePointer<Physics3D.b3ParallelForShared>.allocate(capacity: 1)
        shared.initialize(to: Physics3D.b3ParallelForShared())
        let tasks = UnsafeMutablePointer<Physics3D.b3ParallelForTask>.allocate(capacity: Int(Physics3D.B3_MAX_WORKERS))
        tasks.initialize(repeating: Physics3D.b3ParallelForTask(), count: Int(Physics3D.B3_MAX_WORKERS))
        defer {
            shared.deinitialize(count: 1)
            shared.deallocate()
            tasks.deallocate()
        }

        final class Record {
            var calls: [(Int32, Int32, Int32)] = []
        }

        for i in 0 ..< 2000 {
            let workerCount = i % 3 == 0 ? 1 : r.int32(1 ... Int(Physics3D.B3_MAX_WORKERS))
            let itemCount = r.int32(i % 7 == 0 ? -2 ... 5 : 0 ... 40000)
            let minRange = r.int32(1 ... 300)

            let record = Record()
            withExtendedLifetime(record) {
                Physics3D.b3RunParallelFor(shared, tasks, workerCount, { start, end, worker, context in
                    let record = Unmanaged<Record>.fromOpaque(context!).takeUnretainedValue()
                    record.calls.append((start, end, worker))
                }, itemCount, minRange, Unmanaged.passUnretained(record).toOpaque())
            }

            let capacity = 1 << 16
            var starts = [Int32](repeating: 0, count: capacity)
            var ends = [Int32](repeating: 0, count: capacity)
            var workers = [Int32](repeating: 0, count: capacity)
            let count = Int(CBox3DInternal.b3x_RunParallelFor(workerCount, itemCount, minRange, &starts, &ends, &workers, Int32(capacity)))
            let cCalls = (0 ..< min(count, capacity)).map { (starts[$0], ends[$0], workers[$0]) }

            let same = record.calls.count == count && zip(record.calls, cCalls).allSatisfy { $0 == $1 }
            #expect(same, "workers \(workerCount), items \(itemCount), minRange \(minRange): \(record.calls.count) calls, C's \(count)")
            if !same {
                return
            }
            // The calls cover the range in order.
            var next: Int32 = 0
            for (start, end, worker) in record.calls {
                #expect(start == next && end > start && worker == 0)
                next = end
            }
            #expect(next == max(itemCount, 0))
        }
    }
}
