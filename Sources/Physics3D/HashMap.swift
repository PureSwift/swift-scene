//
//  HashMap.swift
//  Physics3D
//
//  verstable.h, the hash table Box3D instantiates for its vertex, hull, mesh
//  and material maps. Verstable v2 by Jackson L. Allan, MIT licensed.
//
//  A faithful port of the algorithm, not just of its interface: open
//  addressing with quadratic probing, each bucket's 16-bit metadatum holding
//  a hash fragment, a home-bucket flag and the displacement to the next key
//  of its chain, eviction of keys that don't belong in a home bucket, the
//  0.9 maximum load factor and doubling rehashes. So the bucket count, the
//  bucket each key lands in, the iteration order (`first`/`next`) and the
//  allocation size (`total_alloc_size`) are verstable's, for the maps whose
//  order or size reaches a result.
//
//  C instantiates the table with macros (NAME, KEY_TY, VAL_TY, HASH_FN,
//  CMPR_FN); here a `b3HashMapTraits` type gives the key, value, hash and
//  comparison, and `b3HashMap<Traits>` is the table. The table is a value
//  holding a pointer, as C's struct is: copy it only to move it, and
//  `cleanup` it once. Its block comes from `b3Alloc`/`b3Free`, as Box3D
//  passes those as MALLOC_FN and FREE_FN. Key and value destructors
//  (KEY_DTOR_FN, VAL_DTOR_FN) and contexts (CTX_TY) aren't ported: Box3D
//  uses neither.
//

/// A verstable instantiation: verstable's KEY_TY, VAL_TY, HASH_FN and
/// CMPR_FN.
protocol b3HashMapTraits {
    associatedtype Key
    associatedtype Value

    static func hash(_ key: Key) -> UInt64
    static func compare(_ key1: Key, _ key2: Key) -> Bool
}

/// A key and its value, as verstable's `NAME_bucket`.
struct b3HashMapBucket<Key, Value> {
    var key: Key
    var val: Value
}

/// Verstable's iterator: the bucket it points to, the end of the metadata
/// (`metadata_end`) and the home bucket of its key, or -1 (`SIZE_MAX`) when
/// unknown. An end iterator has `bucket == end`.
struct b3HashMapItr {
    var bucket: Int
    var end: Int
    var homeBucket: Int
}

// Masks for manipulating and extracting data from a bucket's uint16_t metadatum.
let VT_EMPTY: UInt16 = 0x0000
let VT_HASH_FRAG_MASK: UInt16 = 0xF000
let VT_IN_HOME_BUCKET_MASK: UInt16 = 0x0800
let VT_DISPLACEMENT_MASK: UInt16 = 0x07FF

/// Must be a power of two.
let VT_MIN_NONZERO_BUCKET_COUNT = 8

/// Verstable's MAX_LOAD.
let VT_MAX_LOAD: Double = 0.9

/// Extracts a hash fragment from a uint64_t hash code. The highest four
/// bits, so that keys that map to the same bucket have distinct fragments.
@inline(__always)
func vt_hashfrag(_ hash: UInt64) -> UInt16 {
    UInt16(truncatingIfNeeded: hash >> 48) & VT_HASH_FRAG_MASK
}

/// Standard quadratic probing formula.
@inline(__always)
func vt_quadratic(_ displacement: UInt16) -> Int {
    (Int(displacement) * Int(displacement) + Int(displacement)) / 2
}

/// Fast-hash, verstable's default integer hash.
@inline(__always)
func vt_hash_integer(_ key: UInt64) -> UInt64 {
    var key = key
    key ^= key >> 23
    key = key &* 0x2127_599b_f432_5c37
    key ^= key >> 47
    return key
}

@inline(__always)
func vt_cmpr_integer(_ key1: UInt64, _ key2: UInt64) -> Bool {
    key1 == key2
}

@inline(__always)
private func vt_wymum(_ a: inout UInt64, _ b: inout UInt64) {
    let r = a.multipliedFullWidth(by: b)
    a = r.low
    b = r.high
}

@inline(__always)
private func vt_wymix(_ a: UInt64, _ b: UInt64) -> UInt64 {
    var a = a
    var b = b
    vt_wymum(&a, &b)
    return a ^ b
}

@inline(__always)
private func vt_wyr8(_ p: UnsafeRawPointer) -> UInt64 {
    UInt64(littleEndian: p.loadUnaligned(as: UInt64.self))
}

@inline(__always)
private func vt_wyr4(_ p: UnsafeRawPointer) -> UInt64 {
    UInt64(UInt32(littleEndian: p.loadUnaligned(as: UInt32.self)))
}

@inline(__always)
private func vt_wyr3(_ p: UnsafeRawPointer, _ k: Int) -> UInt64 {
    let bytes = p.assumingMemoryBound(to: UInt8.self)
    return (UInt64(bytes[0]) << 16) | (UInt64(bytes[k >> 1]) << 8) | UInt64(bytes[k - 1])
}

/// Verstable's Wyhash, with its fixed seed and secret. Box3D hashes
/// materials with it. Verstable reads words in the platform's byte order;
/// this reads them little-endian, which is the same on every platform
/// Box3D's tests run on.
func vt_wyhash(_ key: UnsafeRawPointer, _ len: Int) -> UInt64 {
    var p = key
    var seed: UInt64 = 0xca81_3bf4_c7ab_f0a9
    var a: UInt64
    var b: UInt64
    if len <= 16 {
        if len >= 4 {
            a = (vt_wyr4(p) << 32) | vt_wyr4(p + ((len >> 3) << 2))
            b = (vt_wyr4(p + len - 4) << 32) | vt_wyr4(p + len - 4 - ((len >> 3) << 2))
        } else if len > 0 {
            a = vt_wyr3(p, len)
            b = 0
        } else {
            a = 0
            b = 0
        }
    } else {
        var i = len
        if i >= 48 {
            var see1 = seed
            var see2 = seed
            repeat {
                seed = vt_wymix(vt_wyr8(p) ^ 0x8bb8_4b93_962e_acc9, vt_wyr8(p + 8) ^ seed)
                see1 = vt_wymix(vt_wyr8(p + 16) ^ 0x4b33_a62e_d433_d4a3, vt_wyr8(p + 24) ^ see1)
                see2 = vt_wymix(vt_wyr8(p + 32) ^ 0x4d5a_2da5_1de1_aa47, vt_wyr8(p + 40) ^ see2)
                p += 48
                i -= 48
            } while i >= 48
            seed ^= see1 ^ see2
        }

        while i > 16 {
            seed = vt_wymix(vt_wyr8(p) ^ 0x8bb8_4b93_962e_acc9, vt_wyr8(p + 8) ^ seed)
            i -= 16
            p += 16
        }

        a = vt_wyr8(p + i - 16)
        b = vt_wyr8(p + i - 8)
    }

    a ^= 0x8bb8_4b93_962e_acc9
    b ^= seed
    vt_wymum(&a, &b)
    return vt_wymix(a ^ 0x2d35_8dcc_aa6c_78a5 ^ UInt64(len), b ^ 0x8bb8_4b93_962e_acc9)
}

/// A verstable table: `key_count`, `buckets_mask` (the bucket count minus
/// one, or zero for no buckets), and one block holding the buckets, then the
/// metadata with four excess entries.
struct b3HashMap<Traits: b3HashMapTraits> {
    typealias Key = Traits.Key
    typealias Value = Traits.Value
    typealias Bucket = b3HashMapBucket<Key, Value>

    var keyCount: Int
    var bucketsMask: Int
    var buckets: UnsafeMutablePointer<Bucket>?
    var metadata: UnsafeMutablePointer<UInt16>?

    /// `NAME_init`.
    init() {
        keyCount = 0
        bucketsMask = 0
        buckets = nil
        metadata = nil
    }

    /// A metadatum. With no buckets, C points `metadata` at an empty
    /// placeholder; here that is the nil `metadata`.
    @inline(__always)
    private func meta(_ bucket: Int) -> UInt16 {
        guard let metadata else {
            return VT_EMPTY
        }
        return metadata[bucket]
    }

    @inline(__always)
    private func setMeta(_ bucket: Int, _ value: UInt16) {
        metadata![bucket] = value
    }

    /// Offset of the metadata in the block: the buckets array and padding.
    @inline(__always)
    private static func metadataOffset(_ bucketsMask: Int) -> Int {
        let stride = MemoryLayout<UInt16>.size
        return (((bucketsMask + 1) * MemoryLayout<Bucket>.stride + stride - 1) / stride) * stride
    }

    /// The block's size: buckets, padding, metadata and excess metadata.
    /// Assumes the bucket count is not zero.
    @inline(__always)
    private static func totalAllocSize(_ bucketsMask: Int) -> Int {
        metadataOffset(bucketsMask) + (bucketsMask + 1 + 4) * MemoryLayout<UInt16>.size
    }

    /// `NAME_total_alloc_size`. Assumes the bucket count is not zero.
    func totalAllocSize() -> Int {
        b3HashMap.totalAllocSize(bucketsMask)
    }

    /// `NAME_size`.
    func size() -> Int {
        keyCount
    }

    /// `NAME_bucket_count`.
    func bucketCount() -> Int {
        bucketsMask + (bucketsMask != 0 ? 1 : 0)
    }

    /// `NAME_is_end`.
    @inline(__always)
    static func isEnd(_ itr: b3HashMapItr) -> Bool {
        itr.bucket == itr.end
    }

    /// The key an iterator points to.
    func key(_ itr: b3HashMapItr) -> Key {
        buckets![itr.bucket].key
    }

    /// The value an iterator points to, as C's `itr.data->val`.
    func value(_ itr: b3HashMapItr) -> Value {
        buckets![itr.bucket].val
    }

    /// Writes the value an iterator points to, as C's `itr.data->val = ...`.
    func setValue(_ itr: b3HashMapItr, _ value: Value) {
        buckets![itr.bucket].val = value
    }

    private func findFirstEmpty(_ homeBucket: Int, _ empty: inout Int, _ displacement: inout UInt16) -> Bool {
        displacement = 1
        var linearDisplacement = 1

        while true {
            empty = (homeBucket + linearDisplacement) & bucketsMask
            if meta(empty) == VT_EMPTY {
                return true
            }

            displacement += 1
            if displacement == VT_DISPLACEMENT_MASK {
                return false
            }

            linearDisplacement += Int(displacement)
        }
    }

    private func findInsertLocationInChain(_ homeBucket: Int, _ displacementToEmpty: UInt16) -> Int {
        var candidate = homeBucket
        while true {
            let displacement = meta(candidate) & VT_DISPLACEMENT_MASK

            if displacement > displacementToEmpty {
                return candidate
            }

            candidate = (homeBucket + vt_quadratic(displacement)) & bucketsMask
        }
    }

    private func evict(_ bucket: Int) -> Bool {
        // Find the previous key in chain.
        let homeBucket = Int(truncatingIfNeeded: Traits.hash(buckets![bucket].key)) & bucketsMask
        var prev = homeBucket
        while true {
            let next = (homeBucket + vt_quadratic(meta(prev) & VT_DISPLACEMENT_MASK)) & bucketsMask

            if next == bucket {
                break
            }

            prev = next
        }

        // Disconnect the key from chain.
        setMeta(prev, (meta(prev) & ~VT_DISPLACEMENT_MASK) | (meta(bucket) & VT_DISPLACEMENT_MASK))

        // Find the empty bucket to which to move the key.
        var empty = 0
        var displacement: UInt16 = 0
        if !findFirstEmpty(homeBucket, &empty, &displacement) {
            return false
        }

        // Find the key in the chain after which to link the moved key.
        prev = findInsertLocationInChain(homeBucket, displacement)

        // Move the key (and value) data.
        buckets![empty] = buckets![bucket]

        // Re-link the key to the chain from its new bucket.
        setMeta(empty, (meta(bucket) & VT_HASH_FRAG_MASK) | (meta(prev) & VT_DISPLACEMENT_MASK))
        setMeta(prev, (meta(prev) & ~VT_DISPLACEMENT_MASK) | displacement)

        return true
    }

    @inline(__always)
    private static func endItr() -> b3HashMapItr {
        b3HashMapItr(bucket: 0, end: 0, homeBucket: 0)
    }

    @inline(__always)
    private func itr(_ bucket: Int, _ homeBucket: Int) -> b3HashMapItr {
        // The iteration stopper is the first of the four excess metadata.
        b3HashMapItr(bucket: bucket, end: bucketsMask + 1, homeBucket: homeBucket)
    }

    @inline(__always)
    private func overLoad() -> Bool {
        Double(keyCount + 1) > Double(bucketCount()) * VT_MAX_LOAD
    }

    /// `NAME_insert_raw`: inserts a key, optionally replacing an existing one.
    private mutating func insertRaw(_ key: Key, _ val: Value, _ unique: Bool, _ replace: Bool) -> b3HashMapItr {
        let hash = Traits.hash(key)
        let hashfrag = vt_hashfrag(hash)
        let homeBucket = Int(truncatingIfNeeded: hash) & bucketsMask

        // Case 1: The home bucket is empty or contains a key that doesn't belong there.
        if (meta(homeBucket) & VT_IN_HOME_BUCKET_MASK) == 0 {
            if overLoad() || (meta(homeBucket) != VT_EMPTY && !evict(homeBucket)) {
                return b3HashMap.endItr()
            }

            buckets![homeBucket] = Bucket(key: key, val: val)
            setMeta(homeBucket, hashfrag | VT_IN_HOME_BUCKET_MASK | VT_DISPLACEMENT_MASK)

            keyCount += 1

            return itr(homeBucket, homeBucket)
        }

        // Case 2: The home bucket contains the beginning of a chain.

        // Optionally, check the existing chain.
        if !unique {
            var bucket = homeBucket
            while true {
                if (meta(bucket) & VT_HASH_FRAG_MASK) == hashfrag && Traits.compare(buckets![bucket].key, key) {
                    if replace {
                        buckets![bucket] = Bucket(key: key, val: val)
                    }

                    return itr(bucket, homeBucket)
                }

                let displacement = meta(bucket) & VT_DISPLACEMENT_MASK
                if displacement == VT_DISPLACEMENT_MASK {
                    break
                }

                bucket = (homeBucket + vt_quadratic(displacement)) & bucketsMask
            }
        }

        var empty = 0
        var displacement: UInt16 = 0
        if overLoad() || !findFirstEmpty(homeBucket, &empty, &displacement) {
            return b3HashMap.endItr()
        }

        // Insert the new key (and value) in the empty bucket and link it to the chain.

        let prev = findInsertLocationInChain(homeBucket, displacement)

        buckets![empty] = Bucket(key: key, val: val)
        setMeta(empty, hashfrag | (meta(prev) & VT_DISPLACEMENT_MASK))
        setMeta(prev, (meta(prev) & ~VT_DISPLACEMENT_MASK) | displacement)

        keyCount += 1

        return itr(empty, homeBucket)
    }

    /// `NAME_rehash`: resizes the bucket array, doubling the target count
    /// until every key fits within the displacement limit.
    private mutating func rehash(_ bucketCount: Int) -> Bool {
        var bucketCount = bucketCount
        while true {
            var newTable = b3HashMap()
            newTable.bucketsMask = bucketCount - 1

            let byteCount = b3HashMap.totalAllocSize(newTable.bucketsMask)
            guard let allocation = b3Alloc(byteCount) else {
                return false
            }

            newTable.buckets = allocation.bindMemory(to: Bucket.self, capacity: bucketCount)
            let metadataRaw = allocation + b3HashMap.metadataOffset(newTable.bucketsMask)
            let newMetadata = metadataRaw.bindMemory(to: UInt16.self, capacity: bucketCount + 4)
            newMetadata.initialize(repeating: 0, count: bucketCount + 4)
            newTable.metadata = newMetadata

            // Iteration stopper at the end of the actual metadata array.
            newMetadata[bucketCount] = 0x01

            for bucket in 0 ..< self.bucketCount() {
                if meta(bucket) != VT_EMPTY {
                    let b = buckets![bucket]
                    let itr = newTable.insertRaw(b.key, b.val, true, false)

                    if b3HashMap.isEnd(itr) {
                        break
                    }
                }
            }

            // If a key could not be reinserted due to the displacement limit, double the bucket count and retry.
            if newTable.keyCount < keyCount {
                b3Free(allocation, byteCount)

                bucketCount *= 2
                continue
            }

            if bucketsMask != 0 {
                b3Free(UnsafeMutableRawPointer(buckets), totalAllocSize())
            }

            self = newTable
            return true
        }
    }

    @inline(__always)
    private mutating func growBucketCount() -> Int {
        bucketsMask != 0 ? bucketCount() * 2 : VT_MIN_NONZERO_BUCKET_COUNT
    }

    /// `NAME_insert`: inserts a key, replacing the existing key if it
    /// already exists. Returns an end iterator on allocation failure.
    @discardableResult
    mutating func insert(_ key: Key, _ val: Value) -> b3HashMapItr {
        while true {
            let itr = insertRaw(key, val, false, true)

            if !b3HashMap.isEnd(itr) || !rehash(growBucketCount()) {
                return itr
            }
        }
    }

    /// `NAME_get_or_insert`: as `insert`, but an existing key keeps its value
    /// and the iterator points to it.
    mutating func getOrInsert(_ key: Key, _ val: Value) -> b3HashMapItr {
        while true {
            let itr = insertRaw(key, val, false, false)

            if !b3HashMap.isEnd(itr) || !rehash(growBucketCount()) {
                return itr
            }
        }
    }

    /// `NAME_get`: an iterator pointing to the key, or an end iterator.
    func get(_ key: Key) -> b3HashMapItr {
        let hash = Traits.hash(key)
        let homeBucket = Int(truncatingIfNeeded: hash) & bucketsMask

        // If the home bucket is empty or contains a key that does not belong there, then our key does not exist.
        if (meta(homeBucket) & VT_IN_HOME_BUCKET_MASK) == 0 {
            return b3HashMap.endItr()
        }

        // Traverse the chain of keys belonging to the home bucket.
        let hashfrag = vt_hashfrag(hash)
        var bucket = homeBucket
        while true {
            if (meta(bucket) & VT_HASH_FRAG_MASK) == hashfrag && Traits.compare(buckets![bucket].key, key) {
                return itr(bucket, homeBucket)
            }

            let displacement = meta(bucket) & VT_DISPLACEMENT_MASK
            if displacement == VT_DISPLACEMENT_MASK {
                return b3HashMap.endItr()
            }

            bucket = (homeBucket + vt_quadratic(displacement)) & bucketsMask
        }
    }

    /// `NAME_erase_itr_raw`. Returns true if, when iterating, `next` should
    /// now be called on the iterator to find the next key.
    @discardableResult
    mutating func eraseItrRaw(_ itr: b3HashMapItr) -> Bool {
        var itr = itr
        keyCount -= 1
        let itrBucket = itr.bucket

        // Case 1: The key is the only one in its chain, so just remove it.
        if (meta(itrBucket) & VT_IN_HOME_BUCKET_MASK) != 0 && (meta(itrBucket) & VT_DISPLACEMENT_MASK) == VT_DISPLACEMENT_MASK {
            setMeta(itrBucket, VT_EMPTY)
            return true
        }

        // Case 2 and 3 require that we know the key's home bucket, which the iterator may not have recorded.
        if itr.homeBucket == -1 {
            if (meta(itrBucket) & VT_IN_HOME_BUCKET_MASK) != 0 {
                itr.homeBucket = itrBucket
            } else {
                itr.homeBucket = Int(truncatingIfNeeded: Traits.hash(buckets![itrBucket].key)) & bucketsMask
            }
        }

        // Case 2: The key is the last in a multi-key chain.
        if (meta(itrBucket) & VT_DISPLACEMENT_MASK) == VT_DISPLACEMENT_MASK {
            var bucket = itr.homeBucket
            while true {
                let displacement = meta(bucket) & VT_DISPLACEMENT_MASK
                let next = (itr.homeBucket + vt_quadratic(displacement)) & bucketsMask
                if next == itrBucket {
                    setMeta(bucket, meta(bucket) | VT_DISPLACEMENT_MASK)
                    setMeta(itrBucket, VT_EMPTY)
                    return true
                }

                bucket = next
            }
        }

        // Case 3: The chain has multiple keys, and the key is not the last one.
        var bucket = itrBucket
        while true {
            let prev = bucket
            bucket = (itr.homeBucket + vt_quadratic(meta(bucket) & VT_DISPLACEMENT_MASK)) & bucketsMask

            if (meta(bucket) & VT_DISPLACEMENT_MASK) == VT_DISPLACEMENT_MASK {
                buckets![itrBucket] = buckets![bucket]

                setMeta(itrBucket, (meta(itrBucket) & ~VT_HASH_FRAG_MASK) | (meta(bucket) & VT_HASH_FRAG_MASK))

                setMeta(prev, meta(prev) | VT_DISPLACEMENT_MASK)
                setMeta(bucket, VT_EMPTY)

                // Whether the iterator should be advanced depends on whether the key moved to the iterator bucket
                // came from before or after that bucket.
                if bucket > itrBucket {
                    return false
                }

                return true
            }
        }
    }

    /// `NAME_erase_itr`: erases and returns an iterator to the next key.
    mutating func eraseItr(_ itr: b3HashMapItr) -> b3HashMapItr {
        if eraseItrRaw(itr) {
            return next(itr)
        }

        return itr
    }

    /// `NAME_erase`: erases the key, if it exists. Returns true if a key was
    /// erased.
    @discardableResult
    mutating func erase(_ key: Key) -> Bool {
        let itr = get(key)
        if b3HashMap.isEnd(itr) {
            return false
        }

        eraseItrRaw(itr)
        return true
    }

    /// `NAME_fast_forward`: the first occupied bucket at or after the
    /// iterator's. Verstable scans four metadata at a time; the first
    /// nonzero one is the same scanned one at a time. The stopper after the
    /// last bucket ends the scan.
    private func fastForward(_ itr: inout b3HashMapItr) {
        while meta(itr.bucket) == 0 {
            itr.bucket += 1
        }
        itr.homeBucket = -1
    }

    /// `NAME_next`.
    func next(_ itr: b3HashMapItr) -> b3HashMapItr {
        var itr = itr
        itr.bucket += 1
        fastForward(&itr)
        return itr
    }

    /// `NAME_first`.
    func first() -> b3HashMapItr {
        if keyCount == 0 {
            return b3HashMap.endItr()
        }

        var itr = b3HashMapItr(bucket: 0, end: bucketsMask + 1, homeBucket: -1)
        fastForward(&itr)
        return itr
    }

    /// The minimum bucket count for a number of keys, governed by the
    /// maximum load factor.
    private static func minBucketCountForSize(_ size: Int) -> Int {
        if size == 0 {
            return 0
        }

        // Round up to a power of two.
        var bucketCount = VT_MIN_NONZERO_BUCKET_COUNT
        while Double(size) > Double(bucketCount) * VT_MAX_LOAD {
            bucketCount *= 2
        }

        return bucketCount
    }

    /// `NAME_reserve`.
    @discardableResult
    mutating func reserve(_ size: Int) -> Bool {
        let bucketCount = b3HashMap.minBucketCountForSize(size)

        if bucketCount <= self.bucketCount() {
            return true
        }

        return rehash(bucketCount)
    }

    /// `NAME_shrink`.
    @discardableResult
    mutating func shrink() -> Bool {
        let bucketCount = b3HashMap.minBucketCountForSize(keyCount)

        if bucketCount == self.bucketCount() {
            return true
        }

        if bucketCount == 0 {
            b3Free(UnsafeMutableRawPointer(buckets), totalAllocSize())

            bucketsMask = 0
            buckets = nil
            metadata = nil
            return true
        }

        return rehash(bucketCount)
    }

    /// `NAME_clear`.
    mutating func clear() {
        if keyCount == 0 {
            return
        }

        for i in 0 ..< bucketCount() {
            setMeta(i, VT_EMPTY)
        }

        keyCount = 0
    }

    /// `NAME_cleanup`: frees the block and leaves an empty table.
    mutating func cleanup() {
        if bucketsMask == 0 {
            return
        }

        b3Free(UnsafeMutableRawPointer(buckets), totalAllocSize())

        self = b3HashMap()
    }
}
