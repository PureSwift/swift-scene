//
//  Container.swift
//  Physics3D
//
//  Box3D's container.h: `b3Array`, the growable array of plain values its
//  builders use. SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  C declares one struct per element type with a macro; here `b3Array<T>`
//  is generic over a plain (trivial) element. It is a value holding
//  a pointer, as C's struct is: copying one shares the storage, and it must
//  be destroyed with `b3Array_Destroy` exactly once. The storage comes from
//  `b3GrowAlloc`/`b3Free`, with C's growth policies, so `b3GetByteCount`
//  sees the same allocations.
//

/// Box3D's `b3Array(T)`: `data`, `count` and `capacity`. It may be zero
/// initialized with `b3Array()`.
struct b3Array<T> {
    var data: UnsafeMutablePointer<T>?
    var count: Int32
    var capacity: Int32

    @inline(__always)
    init() {
        data = nil
        count = 0
        capacity = 0
    }

    /// The element at `index`, read and written through `data` as C's
    /// `a.data[index]`.
    subscript(index: Int32) -> T {
        @inline(__always) get {
            data![Int(index)]
        }
        @inline(__always) nonmutating set {
            data![Int(index)] = newValue
        }
    }

    subscript(index: Int) -> T {
        @inline(__always) get {
            data![index]
        }
        @inline(__always) nonmutating set {
            data![index] = newValue
        }
    }
}

@inline(__always)
private func b3ArrayGrow<T>(_ data: UnsafeMutablePointer<T>?, _ oldCapacity: Int32, _ newCapacity: Int32) -> UnsafeMutablePointer<T>? {
    let stride = Int32(MemoryLayout<T>.stride)
    return b3GrowAlloc(UnsafeMutableRawPointer(data), oldCapacity * stride, newCapacity * stride)?
        .bindMemory(to: T.self, capacity: Int(newCapacity))
}

/// Alternative to zero initialization.
@inline(__always)
func b3Array_Create<T>(_ a: inout b3Array<T>) {
    a.data = nil
    a.count = 0
    a.capacity = 0
}

/// An empty array with room for `n` elements.
@inline(__always)
func b3Array_CreateN<T>(_ a: inout b3Array<T>, _ n: Int32) {
    a.data = n > 0 ? b3ArrayGrow(nil as UnsafeMutablePointer<T>?, 0, n) : nil
    a.count = 0
    a.capacity = n
}

@inline(__always)
func b3Array_Destroy<T>(_ a: inout b3Array<T>) {
    b3Free(UnsafeMutableRawPointer(a.data), Int(a.capacity) * MemoryLayout<T>.stride)
    a.data = nil
    a.count = 0
    a.capacity = 0
}

@inline(__always)
func b3Array_Reserve<T>(_ a: inout b3Array<T>, _ n: Int32) {
    if a.capacity < n {
        a.data = b3ArrayGrow(a.data, a.capacity, n)
        a.capacity = n
    }
}

/// Reserves `n` elements and sets the count to `n`. New elements are not
/// initialized.
@inline(__always)
func b3Array_Resize<T>(_ a: inout b3Array<T>, _ n: Int32) {
    b3Array_Reserve(&a, n)
    a.count = n
}

/// Push a new element by value.
@inline(__always)
func b3Array_Push<T>(_ a: inout b3Array<T>, _ value: T) {
    if a.count >= a.capacity {
        let newCapacity: Int32 = a.capacity == 0 ? 8 : 2 * a.capacity
        a.data = b3ArrayGrow(a.data, a.capacity, newCapacity)
        a.capacity = newCapacity
    }
    a.data![Int(a.count)] = value
    a.count += 1
}

/// Get a pointer to an element.
@inline(__always)
func b3Array_Get<T>(_ a: b3Array<T>, _ index: Int32) -> UnsafeMutablePointer<T> {
    B3_ASSERT(0 <= index && index < a.count)
    return a.data! + Int(index)
}

/// Box3D's `b3EmplaceHelper`: grows by doubling from 16.
@inline(__always)
private func b3EmplaceHelper<T>(_ a: inout b3Array<T>) -> UnsafeMutablePointer<T> {
    if a.count >= a.capacity {
        let oldCapacity = a.capacity
        let newCapacity: Int32 = oldCapacity == 0 ? 16 : 2 * oldCapacity
        a.data = b3ArrayGrow(a.data, oldCapacity, newCapacity)
        a.capacity = newCapacity
    }
    let element = a.data! + Int(a.count)
    a.count += 1
    return element
}

/// Create a new uninitialized element and return a pointer to it.
@inline(__always)
func b3Array_Emplace<T>(_ a: inout b3Array<T>) -> UnsafeMutablePointer<T> {
    b3EmplaceHelper(&a)
}

/// Remove the last element and return it by value.
@inline(__always)
func b3Array_Pop<T>(_ a: inout b3Array<T>) -> T {
    B3_ASSERT(0 < a.count)
    a.count -= 1
    return a.data![Int(a.count)]
}

/// Add an uninitialized element and return its index.
@inline(__always)
func b3Array_AddIndex<T>(_ a: inout b3Array<T>) -> Int32 {
    _ = b3EmplaceHelper(&a)
    return a.count - 1
}

/// Append a contiguous run of values.
@inline(__always)
func b3Array_Append<T>(_ a: inout b3Array<T>, _ src: UnsafePointer<T>?, _ n: Int32) {
    if a.count + n > a.capacity {
        let req = a.count + n
        let newCapacity: Int32 = req > 2 ? req + (req >> 1) : 8
        a.data = b3ArrayGrow(a.data, a.capacity, newCapacity)
        a.capacity = newCapacity
    }
    if n > 0 {
        (a.data! + Int(a.count)).update(from: src!, count: Int(n))
        a.count += n
    }
}

/// Zero the entire allocated buffer (capacity, not just count).
@inline(__always)
func b3Array_MemZero<T>(_ a: b3Array<T>) {
    if a.capacity > 0 {
        UnsafeMutableRawPointer(a.data!).initializeMemory(as: UInt8.self, repeating: 0, count: Int(a.capacity) * MemoryLayout<T>.stride)
    }
}

/// Remove an element by swapping with the last element. If the index is the
/// last element it returns `B3_NULL_INDEX`, otherwise it returns the index of
/// the last element (which is now out of bounds).
@inline(__always)
func b3Array_RemoveSwap<T>(_ a: inout b3Array<T>, _ index: Int32) -> Int32 {
    B3_ASSERT(0 <= index && index < a.count)

    a.count -= 1
    if index != a.count {
        a.data![Int(index)] = a.data![Int(a.count)]
        return a.count
    }

    return B3_NULL_INDEX
}

@inline(__always)
func b3Array_Clear<T>(_ a: inout b3Array<T>) {
    a.count = 0
}

@inline(__always)
func b3Array_ByteCount<T>(_ a: b3Array<T>) -> Int32 {
    a.capacity * Int32(MemoryLayout<T>.stride)
}
