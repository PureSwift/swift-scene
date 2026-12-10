//
//  FixedArray+World.swift
//  Physics3D
//
//  The fixed array sizes the world's types need, as FixedArray.swift's.
//
/// A fixed array of 25 elements: the step context's prepare spans (`B3_GRAPH_COLOR_COUNT + 1`).
public struct FixedArray25<Element> {

    public var storage: (Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element)

    @inline(__always)
    public init(repeating value: Element) {
        storage = (value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value)
    }

    public var count: Int { 25 }

    public subscript(index: Int) -> Element {
        @inline(__always) get {
            assert(index >= 0 && index < 25, "index out of range")
            return withUnsafePointer(to: storage) {
                UnsafeRawPointer($0).assumingMemoryBound(to: Element.self)[index]
            }
        }
        @inline(__always) set {
            assert(index >= 0 && index < 25, "index out of range")
            withUnsafeMutablePointer(to: &storage) {
                UnsafeMutableRawPointer($0).assumingMemoryBound(to: Element.self)[index] = newValue
            }
        }
    }

    /// The elements as a buffer, as C reads the array through a pointer.
    @inline(__always)
    public func withUnsafeBufferPointer<R>(_ body: (UnsafeBufferPointer<Element>) throws(Never) -> R) -> R {
        withUnsafePointer(to: storage) {
            body(UnsafeBufferPointer(start: UnsafeRawPointer($0).assumingMemoryBound(to: Element.self), count: 25))
        }
    }

    /// The elements as a mutable buffer.
    @inline(__always)
    public mutating func withUnsafeMutableBufferPointer<R>(_ body: (UnsafeMutableBufferPointer<Element>) throws(Never) -> R) -> R {
        withUnsafeMutablePointer(to: &storage) {
            body(UnsafeMutableBufferPointer(start: UnsafeMutableRawPointer($0).assumingMemoryBound(to: Element.self), count: 25))
        }
    }
}

/// A fixed array of 34 elements: the step context's tasks (`B3_STEP_TASK_CAPACITY`).
public struct FixedArray34<Element> {

    public var storage: (Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element)

    @inline(__always)
    public init(repeating value: Element) {
        storage = (value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value)
    }

    public var count: Int { 34 }

    public subscript(index: Int) -> Element {
        @inline(__always) get {
            assert(index >= 0 && index < 34, "index out of range")
            return withUnsafePointer(to: storage) {
                UnsafeRawPointer($0).assumingMemoryBound(to: Element.self)[index]
            }
        }
        @inline(__always) set {
            assert(index >= 0 && index < 34, "index out of range")
            withUnsafeMutablePointer(to: &storage) {
                UnsafeMutableRawPointer($0).assumingMemoryBound(to: Element.self)[index] = newValue
            }
        }
    }

    /// The elements as a buffer, as C reads the array through a pointer.
    @inline(__always)
    public func withUnsafeBufferPointer<R>(_ body: (UnsafeBufferPointer<Element>) throws(Never) -> R) -> R {
        withUnsafePointer(to: storage) {
            body(UnsafeBufferPointer(start: UnsafeRawPointer($0).assumingMemoryBound(to: Element.self), count: 34))
        }
    }

    /// The elements as a mutable buffer.
    @inline(__always)
    public mutating func withUnsafeMutableBufferPointer<R>(_ body: (UnsafeMutableBufferPointer<Element>) throws(Never) -> R) -> R {
        withUnsafeMutablePointer(to: &storage) {
            body(UnsafeMutableBufferPointer(start: UnsafeMutableRawPointer($0).assumingMemoryBound(to: Element.self), count: 34))
        }
    }
}

/// A fixed array of 64 elements: the task context's debug points and lines, and padding bytes.
public struct FixedArray64<Element> {

    public var storage: (Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element)

    @inline(__always)
    public init(repeating value: Element) {
        storage = (value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value)
    }

    public var count: Int { 64 }

    public subscript(index: Int) -> Element {
        @inline(__always) get {
            assert(index >= 0 && index < 64, "index out of range")
            return withUnsafePointer(to: storage) {
                UnsafeRawPointer($0).assumingMemoryBound(to: Element.self)[index]
            }
        }
        @inline(__always) set {
            assert(index >= 0 && index < 64, "index out of range")
            withUnsafeMutablePointer(to: &storage) {
                UnsafeMutableRawPointer($0).assumingMemoryBound(to: Element.self)[index] = newValue
            }
        }
    }

    /// The elements as a buffer, as C reads the array through a pointer.
    @inline(__always)
    public func withUnsafeBufferPointer<R>(_ body: (UnsafeBufferPointer<Element>) throws(Never) -> R) -> R {
        withUnsafePointer(to: storage) {
            body(UnsafeBufferPointer(start: UnsafeRawPointer($0).assumingMemoryBound(to: Element.self), count: 64))
        }
    }

    /// The elements as a mutable buffer.
    @inline(__always)
    public mutating func withUnsafeMutableBufferPointer<R>(_ body: (UnsafeMutableBufferPointer<Element>) throws(Never) -> R) -> R {
        withUnsafeMutablePointer(to: &storage) {
            body(UnsafeMutableBufferPointer(start: UnsafeMutableRawPointer($0).assumingMemoryBound(to: Element.self), count: 64))
        }
    }
}

/// A fixed array of 128 elements: the cross-tree pair pass's seeds (`2 * B3_CROSS_SEED_COUNT`).
public struct FixedArray128<Element> {

    public var storage: (Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element, Element)

    @inline(__always)
    public init(repeating value: Element) {
        storage = (value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value, value)
    }

    public var count: Int { 128 }

    public subscript(index: Int) -> Element {
        @inline(__always) get {
            assert(index >= 0 && index < 128, "index out of range")
            return withUnsafePointer(to: storage) {
                UnsafeRawPointer($0).assumingMemoryBound(to: Element.self)[index]
            }
        }
        @inline(__always) set {
            assert(index >= 0 && index < 128, "index out of range")
            withUnsafeMutablePointer(to: &storage) {
                UnsafeMutableRawPointer($0).assumingMemoryBound(to: Element.self)[index] = newValue
            }
        }
    }

    /// The elements as a buffer, as C reads the array through a pointer.
    @inline(__always)
    public func withUnsafeBufferPointer<R>(_ body: (UnsafeBufferPointer<Element>) throws(Never) -> R) -> R {
        withUnsafePointer(to: storage) {
            body(UnsafeBufferPointer(start: UnsafeRawPointer($0).assumingMemoryBound(to: Element.self), count: 128))
        }
    }

    /// The elements as a mutable buffer.
    @inline(__always)
    public mutating func withUnsafeMutableBufferPointer<R>(_ body: (UnsafeMutableBufferPointer<Element>) throws(Never) -> R) -> R {
        withUnsafeMutablePointer(to: &storage) {
            body(UnsafeMutableBufferPointer(start: UnsafeMutableRawPointer($0).assumingMemoryBound(to: Element.self), count: 128))
        }
    }
}
