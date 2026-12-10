//
//  NameCache.swift
//  Physics3D
//
//  Box3D's name_cache.h and name_cache.c: names interned by a 32-bit hash,
//  each a copy owned by the cache, found through a verstable map of hash to
//  entry index (HashMap.swift). SPDX-FileCopyrightText: 2026 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  Names are C strings (`UnsafePointer<CChar>`), as Box3D's are. A hash
//  collision is logged with `b3Log`, which does nothing here.
//

let B3_NULL_NAME: UInt32 = 0

struct b3NameEntry {
    // Names are used for debugging and I'm favoring simplicity and
    // minimal storage. Collisions will be logged.
    var hash: UInt32
    var length: Int32
    var name: UnsafeMutablePointer<CChar>?

    @inline(__always)
    init(hash: UInt32 = 0, length: Int32 = 0, name: UnsafeMutablePointer<CChar>? = nil) {
        self.hash = hash
        self.length = length
        self.name = name
    }
}

struct b3NameCache {
    var entries: b3Array<b3NameEntry>
    var map: UnsafeMutableRawPointer?

    @inline(__always)
    init() {
        entries = b3Array()
        map = nil
    }
}

/// name_cache.c's `b3NameMap`: verstable with `uint32_t` keys and `int`
/// values, hashed with `vt_hash_integer`.
enum b3NameMapTraits: b3HashMapTraits {
    typealias Key = UInt32
    typealias Value = Int32

    @inline(__always)
    static func hash(_ key: UInt32) -> UInt64 {
        vt_hash_integer(UInt64(key))
    }

    @inline(__always)
    static func compare(_ key1: UInt32, _ key2: UInt32) -> Bool {
        key1 == key2
    }
}

typealias b3NameMap = b3HashMap<b3NameMapTraits>

let FNV32_OFFSET_BASIS: UInt32 = 0x811c_9dc5
let FNV32_PRIME: UInt32 = 0x0100_0193

// This is designed to hash small strings and while avoiding collisions
// for a 32-bit hash.
// Note: changing this will break recordings
func b3Hash32(_ data: UnsafeRawPointer, _ length: Int) -> UInt32 {
    // Cast to unsigned to avoid sign extension
    let p = data.assumingMemoryBound(to: UInt8.self)

    // FNV-1a
    var h = FNV32_OFFSET_BASIS
    for i in 0 ..< length {
        h ^= UInt32(p[i])
        h = h &* FNV32_PRIME
    }

    // Murmur3 finalizer to help with short strings
    h ^= h >> 16
    h = h &* 0x85eb_ca6b
    h ^= h >> 13
    h = h &* 0xc2b2_ae35
    h ^= h >> 16
    return h
}

/// C's `strlen`.
@inline(__always)
private func b3StrLen(_ s: UnsafePointer<CChar>) -> Int {
    var n = 0
    while s[n] != 0 {
        n += 1
    }
    return n
}

/// C's `strcmp( a, b ) != 0`.
@inline(__always)
private func b3StrDiffer(_ a: UnsafePointer<CChar>, _ b: UnsafePointer<CChar>) -> Bool {
    var i = 0
    while true {
        if a[i] != b[i] {
            return true
        }
        if a[i] == 0 {
            return false
        }
        i += 1
    }
}

@inline(__always)
private func b3NameMapPointer(_ cache: b3NameCache) -> UnsafeMutablePointer<b3NameMap> {
    cache.map!.assumingMemoryBound(to: b3NameMap.self)
}

func b3CreateNameCache() -> b3NameCache {
    var cache = b3NameCache()
    b3Array_Create(&cache.entries)

    let map = b3Alloc(MemoryLayout<b3NameMap>.stride)!.bindMemory(to: b3NameMap.self, capacity: 1)
    map.initialize(to: b3NameMap())
    cache.map = UnsafeMutableRawPointer(map)
    return cache
}

func b3DestroyNameCache(_ cache: inout b3NameCache) {
    let count = cache.entries.count
    for i in 0 ..< count {
        let entry = cache.entries.data! + Int(i)
        b3Free(UnsafeMutableRawPointer(entry.pointee.name), Int(entry.pointee.length + 1))
    }

    b3Array_Destroy(&cache.entries)
    b3NameMapPointer(cache).pointee.cleanup()
    b3Free(cache.map, MemoryLayout<b3NameMap>.stride)
}

func b3AddName(_ cache: inout b3NameCache, _ name: UnsafePointer<CChar>?) -> UInt32 {
    guard let name, name[0] != 0 else {
        return B3_NULL_NAME
    }

    let length = b3StrLen(name)
    var id = b3Hash32(UnsafeRawPointer(name), length)

    id = id == 0 ? 1 : id

    let map = b3NameMapPointer(cache)
    let itr = map.pointee.get(id)
    if b3NameMap.isEnd(itr) == false {
        if b3StrDiffer(UnsafePointer(cache.entries[map.pointee.value(itr)].name!), name) {
            // Different name, same hash
            b3Log("Hash collision on name")
        }
        return id
    }

    let clone = b3Alloc(length + 1)!.bindMemory(to: CChar.self, capacity: length + 1)
    clone.update(from: name, count: length + 1)
    let index = cache.entries.count
    let entry = b3NameEntry(hash: id, length: Int32(length), name: clone)

    b3Array_Push(&cache.entries, entry)

    _ = map.pointee.insert(id, index)
    return id
}

func b3FindName(_ cache: b3NameCache, _ id: UInt32) -> UnsafePointer<CChar>? {
    let map = b3NameMapPointer(cache)
    let itr = map.pointee.get(id)
    if b3NameMap.isEnd(itr) == false {
        let index = map.pointee.value(itr)
        let entry = b3Array_Get(cache.entries, index)
        return UnsafePointer(entry.pointee.name)
    }

    return nil
}

// Load a name from a recording. Name ownership is transferred.
func b3LoadName(_ cache: inout b3NameCache, _ id: UInt32, _ name: UnsafeMutablePointer<CChar>?, _ length: Int32) {
    guard let name else {
        return
    }

    if name[0] == 0 || id == B3_NULL_NAME {
        b3Free(UnsafeMutableRawPointer(name), Int(length + 1))
        return
    }

    let map = b3NameMapPointer(cache)
    let itr = map.pointee.get(id)
    if b3NameMap.isEnd(itr) == false {
        b3Free(UnsafeMutableRawPointer(name), Int(length + 1))
        return
    }

    let index = cache.entries.count
    let entry = b3NameEntry(hash: id, length: length, name: name)

    b3Array_Push(&cache.entries, entry)
    _ = map.pointee.insert(id, index)
}

@inline(__always)
func b3FindNameWithDefault(_ cache: b3NameCache, _ id: UInt32, _ def: UnsafePointer<CChar>?) -> UnsafePointer<CChar>? {
    let name = b3FindName(cache, id)
    return name == nil ? def : name
}
