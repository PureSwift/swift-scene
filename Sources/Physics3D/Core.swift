//
//  Core.swift
//  Physics3D
//
//  Box3D's base.h, core.h, algorithm.h and the parts of core.c and timer.c
//  the collision code uses: assertions, hashes, the version and the
//  allocator. SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  Not ported: the user allocator, assert and log hooks (b3SetAllocator,
//  b3SetAssertFcn, b3SetLogFcn), the timers, threads, mutexes and
//  semaphores. `b3Log` is a no-op: Box3D formats its messages with printf,
//  which Embedded Swift has no counterpart for, and they change no result.
//

// MARK: base.h

/// This is used to indicate null for interfaces that work with indices instead of pointers
public let B3_NULL_INDEX: Int32 = -1

/// Box3D's `B3_ASSERT`: checked in debug builds only, as Box3D's release
/// build defines `NDEBUG`.
@inline(__always)
func B3_ASSERT(_ condition: @autoclosure () -> Bool, file: StaticString = #file, line: UInt = #line) {
    assert(condition(), "Box3D assertion failed", file: file, line: line)
}

/// Box3D's `B3_VALIDATE`: off, as in Box3D's default build (`BOX3D_VALIDATE`
/// undefined).
@inline(__always)
func B3_VALIDATE(_ condition: @autoclosure () -> Bool) {}

/// Version numbering scheme.
/// See https://semver.org/
public struct b3Version: Equatable, Sendable {
    /// Significant changes
    public var major: Int32

    /// Incremental changes
    public var minor: Int32

    /// Bug fixes
    public var revision: Int32

    @inline(__always)
    public init(major: Int32 = 0, minor: Int32 = 0, revision: Int32 = 0) {
        self.major = major
        self.minor = minor
        self.revision = revision
    }
}

/// Get the current version of Box3D
public func b3GetVersion() -> b3Version {
    b3Version(major: 0, minor: 2, revision: 0)
}

/// @return true if the library was built with BOX3D_DOUBLE_PRECISION (large world mode)
public func b3IsDoublePrecision() -> Bool {
    false
}

/// @return the value of B3_MAX_MANIFOLD_POINTS the library was compiled with. Useful for
/// an ABI test.
public func b3GetMaxManifoldPoints() -> Int32 {
    B3_MAX_MANIFOLD_POINTS
}

/// Always false: Box3D's AVX2 path isn't ported. The wide code runs four
/// lanes everywhere, with NEON's bits.
public func b3IsAVX2Available() -> Bool {
    false
}

/// Simple djb2 hash function for determinism testing
public let B3_HASH_INIT: UInt32 = 5381

/// djb2 hash, folded 8 bytes per iteration to shorten the dependency chain. The words are
/// read little-endian on every target, so the hash is the same across endianness.
/// Equivalent to byte-wise djb2 only in spirit; values differ from the original recurrence.
public func b3Hash(_ hash: UInt32, _ data: UnsafeRawBufferPointer) -> UInt32 {
    var result = hash
    let count = data.count
    var i = 0

    while i + 8 <= count {
        let word = UInt64(littleEndian: data.loadUnaligned(fromByteOffset: i, as: UInt64.self))
        result = (result << 5) &+ result &+ UInt32(truncatingIfNeeded: word)
        result = (result << 5) &+ result &+ UInt32(truncatingIfNeeded: word >> 32)
        i += 8
    }

    while i < count {
        result = (result << 5) &+ result &+ UInt32(data[i])
        i += 1
    }

    return result
}

/// Simple djb2 hash function for determinism testing
public func b3Hash(_ hash: UInt32, _ data: UnsafePointer<UInt8>, _ count: Int32) -> UInt32 {
    b3Hash(hash, UnsafeRawBufferPointer(start: data, count: Int(count)))
}

// MARK: core.h

/// Box3D's `B3_DEBUG`.
#if DEBUG
let B3_DEBUG = true
#else
let B3_DEBUG = false
#endif

/// Minimum memory alignment used for all allocations
let B3_ALIGNMENT: Int = 32

/// Use to validate definitions. Do not take my cookie.
let B3_SECRET_COOKIE: Int32 = 1_152_023

/// Box3D's `B3_CHECK_DEF`: asserts that a definition came from its
/// `b3Default*Def` function.
@inline(__always)
func B3_CHECK_DEF(_ internalValue: Int32, file: StaticString = #file, line: UInt = #line) {
    B3_ASSERT(internalValue == B3_SECRET_COOKIE, file: file, line: line)
}

/// Box3D's `B3_CHECK_INPUT` and `B3_CHECK_INPUT_RETURN`, which return from
/// the calling function, so here they return the condition for a `guard`:
///
///     guard B3_CHECK_INPUT(b3IsValidFloat(timeStep)) else { return }
///
/// When the condition is false this asserts, as Box3D does. Box3D also logs
/// "invalid input"; see `b3Log`.
@inline(__always)
func B3_CHECK_INPUT(_ condition: Bool, file: StaticString = #file, line: UInt = #line) -> Bool {
    if condition == false {
        B3_ASSERT(condition, file: file, line: line)
        return false
    }
    return true
}

/// Box3D's `b3Log`: a no-op. Box3D formats with printf and calls the user's
/// log function, or prints; neither changes a result.
@inline(__always)
func b3Log(_ message: StaticString) {}

// MARK: algorithm.h

/// Box3D's `B3_SWAP`.
@inline(__always)
func B3_SWAP<T>(_ x: inout T, _ y: inout T) {
    let temp = x
    x = y
    y = temp
}

// MARK: core.c

nonisolated(unsafe) private var b3_byteCount: Int64 = 0

/// Total bytes allocated by Box3D
public func b3GetByteCount() -> Int64 {
    b3_byteCount
}

/// Box3D's `b3Alloc`: `B3_ALIGNMENT` aligned, as Box3D's own. Not zeroed. A
/// zero size returns nil.
func b3Alloc(_ size: Int) -> UnsafeMutableRawPointer? {
    if size == 0 {
        return nil
    }

    b3_byteCount += Int64(size)

    // Allocation must be a multiple of B3_ALIGNMENT (required by spec).
    // https://en.cppreference.com/w/c/memory/aligned_alloc
    let alignedSize = ((size - 1) | (B3_ALIGNMENT - 1)) + 1

    return UnsafeMutableRawPointer.allocate(byteCount: alignedSize, alignment: B3_ALIGNMENT)
}

/// Box3D's `b3AllocZero`.
func b3AllocZero(_ size: Int) -> UnsafeMutableRawPointer? {
    let mem = b3Alloc(size)
    mem?.initializeMemory(as: UInt8.self, repeating: 0, count: size)
    return mem
}

/// Box3D's `b3Free`: `size` is the size it was allocated with.
func b3Free(_ mem: UnsafeMutableRawPointer?, _ size: Int) {
    guard let mem else {
        return
    }

    mem.deallocate()

    b3_byteCount -= Int64(size)
}

/// Box3D's `b3GrowAlloc`: a new allocation of `newSize` with the first
/// `oldSize` bytes of `oldMem`, which is freed.
func b3GrowAlloc(_ oldMem: UnsafeMutableRawPointer?, _ oldSize: Int32, _ newSize: Int32) -> UnsafeMutableRawPointer? {
    B3_ASSERT(newSize > oldSize)
    let newMem = b3Alloc(Int(newSize))
    if oldSize > 0 {
        newMem!.copyMemory(from: oldMem!, byteCount: Int(oldSize))
        b3Free(oldMem, Int(oldSize))
    }
    return newMem
}

/// Box3D's `b3GrowAllocZeroed`: as `b3GrowAlloc`, with the new bytes zeroed.
func b3GrowAllocZeroed(_ oldMem: UnsafeMutableRawPointer?, _ oldSize: Int32, _ newSize: Int32) -> UnsafeMutableRawPointer? {
    let newMem = b3GrowAlloc(oldMem, oldSize, newSize)
    (newMem! + Int(oldSize)).initializeMemory(as: UInt8.self, repeating: 0, count: Int(newSize - oldSize))
    return newMem
}

/// Box3D's `B3_ALLOC`: `count` elements of `T`, from `b3Alloc`.
@inline(__always)
func B3_ALLOC<T>(_ type: T.Type, _ count: Int32) -> UnsafeMutablePointer<T>? {
    b3Alloc(Int(count) * MemoryLayout<T>.stride)?.bindMemory(to: T.self, capacity: Int(count))
}

/// Box3D's `B3_FREE`.
@inline(__always)
func B3_FREE<T>(_ mem: UnsafeMutablePointer<T>?, _ type: T.Type, _ count: Int32) {
    b3Free(UnsafeMutableRawPointer(mem), Int(count) * MemoryLayout<T>.stride)
}

/// A 64-bit hash that is never zero: rapidhash of the bytes, 1 for none.
/// Box3D hashes hulls, meshes and height fields with it.
func b3Hash64NonZero(_ bytes: UnsafeRawPointer, _ n: Int32) -> UInt64 {
    if n <= 0 {
        return 1
    }

    let h = rapidhash(bytes, Int(n))
    return h == 0 ? 1 : h
}
