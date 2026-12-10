//
//  IdPool.swift
//  Physics3D
//
//  Box3D's id_pool.h and id_pool.c. SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  Box3D has no `b3ValidateUsedId` (Box2D's id pool does); only
//  `b3ValidateFreeId`, whose check runs when `B3_ENABLE_VALIDATION` is on.
//

struct b3IdPool {
    var freeArray: b3Array<Int32>
    var nextIndex: Int32

    @inline(__always)
    init() {
        freeArray = b3Array()
        nextIndex = 0
    }
}

func b3CreateIdPool() -> b3IdPool {
    var pool = b3IdPool()
    b3Array_Reserve(&pool.freeArray, 32)
    return pool
}

func b3DestroyIdPool(_ pool: inout b3IdPool) {
    b3Array_Destroy(&pool.freeArray)
    pool = b3IdPool()
}

func b3AllocId(_ pool: inout b3IdPool) -> Int32 {
    let count = pool.freeArray.count
    if count > 0 {
        let id = b3Array_Pop(&pool.freeArray)
        return id
    }

    let id = pool.nextIndex
    pool.nextIndex += 1
    return id
}

func b3FreeId(_ pool: inout b3IdPool, _ id: Int32) {
    B3_ASSERT(pool.nextIndex > 0)
    B3_ASSERT(0 <= id && id < pool.nextIndex)

    // todo does not work with assertion above
    // should probably be `id == pool->nextIndex - 1`
    if id == pool.nextIndex {
        pool.nextIndex -= 1
        return
    }

    b3Array_Push(&pool.freeArray, id)
}

func b3ValidateFreeId(_ pool: b3IdPool, _ id: Int32) {
    if B3_ENABLE_VALIDATION {
        let freeCount = pool.freeArray.count
        for i in 0 ..< freeCount {
            if pool.freeArray[i] == id {
                return
            }
        }

        B3_ASSERT(false)
    }
}

@inline(__always)
func b3GetIdCount(_ pool: b3IdPool) -> Int32 {
    pool.nextIndex - pool.freeArray.count
}

@inline(__always)
func b3GetIdCapacity(_ pool: b3IdPool) -> Int32 {
    pool.nextIndex
}

@inline(__always)
func b3GetIdBytes(_ pool: b3IdPool) -> Int32 {
    b3Array_ByteCount(pool.freeArray)
}
