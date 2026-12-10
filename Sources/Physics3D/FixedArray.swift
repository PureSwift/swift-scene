//
//  FixedArray.swift
//  Physics3D
//

// Box3D's fixed C arrays, such as `b3ManifoldPoint points[B3_MAX_MANIFOLD_POINTS]`,
// as structs over a homogeneous tuple: laid out as the C array, stored
// inline, with no heap and no reference counting. Swift's `InlineArray`
// would do, but needs macOS 26.
//
// Indexes are checked in debug builds only, as C's aren't at all.

/// A fixed array of 2 elements.
public struct FixedArray2<Element> {

    public var storage: (Element, Element)

    @inline(__always)
    public init(repeating value: Element) {
        storage = (value, value)
    }

    public var count: Int { 2 }

    public subscript(index: Int) -> Element {
        @inline(__always) get {
            assert(index >= 0 && index < 2, "index out of range")
            return withUnsafePointer(to: storage) {
                UnsafeRawPointer($0).assumingMemoryBound(to: Element.self)[index]
            }
        }
        @inline(__always) set {
            assert(index >= 0 && index < 2, "index out of range")
            withUnsafeMutablePointer(to: &storage) {
                UnsafeMutableRawPointer($0).assumingMemoryBound(to: Element.self)[index] = newValue
            }
        }
    }

    /// The elements as a buffer, as C reads the array through a pointer.
    @inline(__always)
    public func withUnsafeBufferPointer<R>(_ body: (UnsafeBufferPointer<Element>) throws(Never) -> R) -> R {
        withUnsafePointer(to: storage) {
            body(UnsafeBufferPointer(start: UnsafeRawPointer($0).assumingMemoryBound(to: Element.self), count: 2))
        }
    }

    /// The elements as a mutable buffer.
    @inline(__always)
    public mutating func withUnsafeMutableBufferPointer<R>(_ body: (UnsafeMutableBufferPointer<Element>) throws(Never) -> R) -> R {
        withUnsafeMutablePointer(to: &storage) {
            body(UnsafeMutableBufferPointer(start: UnsafeMutableRawPointer($0).assumingMemoryBound(to: Element.self), count: 2))
        }
    }
}

/// A fixed array of 3 elements: `b3Triangle.vertices`.
public struct FixedArray3<Element> {

    public var storage: (Element, Element, Element)

    @inline(__always)
    public init(repeating value: Element) {
        storage = (value, value, value)
    }

    public var count: Int { 3 }

    public subscript(index: Int) -> Element {
        @inline(__always) get {
            assert(index >= 0 && index < 3, "index out of range")
            return withUnsafePointer(to: storage) {
                UnsafeRawPointer($0).assumingMemoryBound(to: Element.self)[index]
            }
        }
        @inline(__always) set {
            assert(index >= 0 && index < 3, "index out of range")
            withUnsafeMutablePointer(to: &storage) {
                UnsafeMutableRawPointer($0).assumingMemoryBound(to: Element.self)[index] = newValue
            }
        }
    }

    /// The elements as a buffer, as C reads the array through a pointer.
    @inline(__always)
    public func withUnsafeBufferPointer<R>(_ body: (UnsafeBufferPointer<Element>) throws(Never) -> R) -> R {
        withUnsafePointer(to: storage) {
            body(UnsafeBufferPointer(start: UnsafeRawPointer($0).assumingMemoryBound(to: Element.self), count: 3))
        }
    }

    /// The elements as a mutable buffer.
    @inline(__always)
    public mutating func withUnsafeMutableBufferPointer<R>(_ body: (UnsafeMutableBufferPointer<Element>) throws(Never) -> R) -> R {
        withUnsafeMutablePointer(to: &storage) {
            body(UnsafeMutableBufferPointer(start: UnsafeMutableRawPointer($0).assumingMemoryBound(to: Element.self), count: 3))
        }
    }
}

/// A fixed array of 4 elements: `B3_MAX_MANIFOLD_POINTS`, simplex vertices and cache indices.
public struct FixedArray4<Element> {

    public var storage: (Element, Element, Element, Element)

    @inline(__always)
    public init(repeating value: Element) {
        storage = (value, value, value, value)
    }

    public var count: Int { 4 }

    public subscript(index: Int) -> Element {
        @inline(__always) get {
            assert(index >= 0 && index < 4, "index out of range")
            return withUnsafePointer(to: storage) {
                UnsafeRawPointer($0).assumingMemoryBound(to: Element.self)[index]
            }
        }
        @inline(__always) set {
            assert(index >= 0 && index < 4, "index out of range")
            withUnsafeMutablePointer(to: &storage) {
                UnsafeMutableRawPointer($0).assumingMemoryBound(to: Element.self)[index] = newValue
            }
        }
    }

    /// The elements as a buffer, as C reads the array through a pointer.
    @inline(__always)
    public func withUnsafeBufferPointer<R>(_ body: (UnsafeBufferPointer<Element>) throws(Never) -> R) -> R {
        withUnsafePointer(to: storage) {
            body(UnsafeBufferPointer(start: UnsafeRawPointer($0).assumingMemoryBound(to: Element.self), count: 4))
        }
    }

    /// The elements as a mutable buffer.
    @inline(__always)
    public mutating func withUnsafeMutableBufferPointer<R>(_ body: (UnsafeMutableBufferPointer<Element>) throws(Never) -> R) -> R {
        withUnsafeMutablePointer(to: &storage) {
            body(UnsafeMutableBufferPointer(start: UnsafeMutableRawPointer($0).assumingMemoryBound(to: Element.self), count: 4))
        }
    }
}

/// A fixed array of 6 elements: a box's faces.
public struct FixedArray6<Element> {

    public var storage: (Element, Element, Element, Element, Element, Element)

    @inline(__always)
    public init(repeating value: Element) {
        storage = (value, value, value, value, value, value)
    }

    public var count: Int { 6 }

    public subscript(index: Int) -> Element {
        @inline(__always) get {
            assert(index >= 0 && index < 6, "index out of range")
            return withUnsafePointer(to: storage) {
                UnsafeRawPointer($0).assumingMemoryBound(to: Element.self)[index]
            }
        }
        @inline(__always) set {
            assert(index >= 0 && index < 6, "index out of range")
            withUnsafeMutablePointer(to: &storage) {
                UnsafeMutableRawPointer($0).assumingMemoryBound(to: Element.self)[index] = newValue
            }
        }
    }

    /// The elements as a buffer, as C reads the array through a pointer.
    @inline(__always)
    public func withUnsafeBufferPointer<R>(_ body: (UnsafeBufferPointer<Element>) throws(Never) -> R) -> R {
        withUnsafePointer(to: storage) {
            body(UnsafeBufferPointer(start: UnsafeRawPointer($0).assumingMemoryBound(to: Element.self), count: 6))
        }
    }

    /// The elements as a mutable buffer.
    @inline(__always)
    public mutating func withUnsafeMutableBufferPointer<R>(_ body: (UnsafeMutableBufferPointer<Element>) throws(Never) -> R) -> R {
        withUnsafeMutablePointer(to: &storage) {
            body(UnsafeMutableBufferPointer(start: UnsafeMutableRawPointer($0).assumingMemoryBound(to: Element.self), count: 6))
        }
    }
}

/// A fixed array of 8 elements: a box's vertices.
public struct FixedArray8<Element> {

    public var storage: (Element, Element, Element, Element, Element, Element, Element, Element)

    @inline(__always)
    public init(repeating value: Element) {
        storage = (value, value, value, value, value, value, value, value)
    }

    public var count: Int { 8 }

    public subscript(index: Int) -> Element {
        @inline(__always) get {
            assert(index >= 0 && index < 8, "index out of range")
            return withUnsafePointer(to: storage) {
                UnsafeRawPointer($0).assumingMemoryBound(to: Element.self)[index]
            }
        }
        @inline(__always) set {
            assert(index >= 0 && index < 8, "index out of range")
            withUnsafeMutablePointer(to: &storage) {
                UnsafeMutableRawPointer($0).assumingMemoryBound(to: Element.self)[index] = newValue
            }
        }
    }

    /// The elements as a buffer, as C reads the array through a pointer.
    @inline(__always)
    public func withUnsafeBufferPointer<R>(_ body: (UnsafeBufferPointer<Element>) throws(Never) -> R) -> R {
        withUnsafePointer(to: storage) {
            body(UnsafeBufferPointer(start: UnsafeRawPointer($0).assumingMemoryBound(to: Element.self), count: 8))
        }
    }

    /// The elements as a mutable buffer.
    @inline(__always)
    public mutating func withUnsafeMutableBufferPointer<R>(_ body: (UnsafeMutableBufferPointer<Element>) throws(Never) -> R) -> R {
        withUnsafeMutablePointer(to: &storage) {
            body(UnsafeMutableBufferPointer(start: UnsafeMutableRawPointer($0).assumingMemoryBound(to: Element.self), count: 8))
        }
    }
}

/// A fixed array of 12 elements: a box's full edges.
public struct FixedArray12<Element> {

    public var storage: (Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element)

    @inline(__always)
    public init(repeating value: Element) {
        storage = (value, value, value, value, value, value, value, value, value, value, value, value)
    }

    public var count: Int { 12 }

    public subscript(index: Int) -> Element {
        @inline(__always) get {
            assert(index >= 0 && index < 12, "index out of range")
            return withUnsafePointer(to: storage) {
                UnsafeRawPointer($0).assumingMemoryBound(to: Element.self)[index]
            }
        }
        @inline(__always) set {
            assert(index >= 0 && index < 12, "index out of range")
            withUnsafeMutablePointer(to: &storage) {
                UnsafeMutableRawPointer($0).assumingMemoryBound(to: Element.self)[index] = newValue
            }
        }
    }

    /// The elements as a buffer, as C reads the array through a pointer.
    @inline(__always)
    public func withUnsafeBufferPointer<R>(_ body: (UnsafeBufferPointer<Element>) throws(Never) -> R) -> R {
        withUnsafePointer(to: storage) {
            body(UnsafeBufferPointer(start: UnsafeRawPointer($0).assumingMemoryBound(to: Element.self), count: 12))
        }
    }

    /// The elements as a mutable buffer.
    @inline(__always)
    public mutating func withUnsafeMutableBufferPointer<R>(_ body: (UnsafeMutableBufferPointer<Element>) throws(Never) -> R) -> R {
        withUnsafeMutablePointer(to: &storage) {
            body(UnsafeMutableBufferPointer(start: UnsafeMutableRawPointer($0).assumingMemoryBound(to: Element.self), count: 12))
        }
    }
}

/// A fixed array of 24 elements: a box's half-edges.
public struct FixedArray24<Element> {

    public var storage: (Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element)

    @inline(__always)
    public init(repeating value: Element) {
        storage = (value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value)
    }

    public var count: Int { 24 }

    public subscript(index: Int) -> Element {
        @inline(__always) get {
            assert(index >= 0 && index < 24, "index out of range")
            return withUnsafePointer(to: storage) {
                UnsafeRawPointer($0).assumingMemoryBound(to: Element.self)[index]
            }
        }
        @inline(__always) set {
            assert(index >= 0 && index < 24, "index out of range")
            withUnsafeMutablePointer(to: &storage) {
                UnsafeMutableRawPointer($0).assumingMemoryBound(to: Element.self)[index] = newValue
            }
        }
    }

    /// The elements as a buffer, as C reads the array through a pointer.
    @inline(__always)
    public func withUnsafeBufferPointer<R>(_ body: (UnsafeBufferPointer<Element>) throws(Never) -> R) -> R {
        withUnsafePointer(to: storage) {
            body(UnsafeBufferPointer(start: UnsafeRawPointer($0).assumingMemoryBound(to: Element.self), count: 24))
        }
    }

    /// The elements as a mutable buffer.
    @inline(__always)
    public mutating func withUnsafeMutableBufferPointer<R>(_ body: (UnsafeMutableBufferPointer<Element>) throws(Never) -> R) -> R {
        withUnsafeMutablePointer(to: &storage) {
            body(UnsafeMutableBufferPointer(start: UnsafeMutableRawPointer($0).assumingMemoryBound(to: Element.self), count: 24))
        }
    }
}

/// A fixed array of 32 elements: `b3Stack.entries` (B3_MAX_STACK_ENTRIES).
public struct FixedArray32<Element> {

    public var storage: (Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element)

    @inline(__always)
    public init(repeating value: Element) {
        storage = (value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value)
    }

    public var count: Int { 32 }

    public subscript(index: Int) -> Element {
        @inline(__always) get {
            assert(index >= 0 && index < 32, "index out of range")
            return withUnsafePointer(to: storage) {
                UnsafeRawPointer($0).assumingMemoryBound(to: Element.self)[index]
            }
        }
        @inline(__always) set {
            assert(index >= 0 && index < 32, "index out of range")
            withUnsafeMutablePointer(to: &storage) {
                UnsafeMutableRawPointer($0).assumingMemoryBound(to: Element.self)[index] = newValue
            }
        }
    }

    /// The elements as a buffer, as C reads the array through a pointer.
    @inline(__always)
    public func withUnsafeBufferPointer<R>(_ body: (UnsafeBufferPointer<Element>) throws(Never) -> R) -> R {
        withUnsafePointer(to: storage) {
            body(UnsafeBufferPointer(start: UnsafeRawPointer($0).assumingMemoryBound(to: Element.self), count: 32))
        }
    }

    /// The elements as a mutable buffer.
    @inline(__always)
    public mutating func withUnsafeMutableBufferPointer<R>(_ body: (UnsafeMutableBufferPointer<Element>) throws(Never) -> R) -> R {
        withUnsafeMutablePointer(to: &storage) {
            body(UnsafeMutableBufferPointer(start: UnsafeMutableRawPointer($0).assumingMemoryBound(to: Element.self), count: 32))
        }
    }
}

extension FixedArray2: Sendable where Element: Sendable {}
extension FixedArray3: Sendable where Element: Sendable {}
extension FixedArray4: Sendable where Element: Sendable {}
extension FixedArray6: Sendable where Element: Sendable {}
extension FixedArray8: Sendable where Element: Sendable {}
extension FixedArray12: Sendable where Element: Sendable {}
extension FixedArray24: Sendable where Element: Sendable {}
extension FixedArray32: Sendable where Element: Sendable {}
