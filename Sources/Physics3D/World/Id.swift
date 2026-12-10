//
//  Id.swift
//  Physics3D
//
//  Box3D's id.h (all of it). SPDX-FileCopyrightText: 2026 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  These ids serve as handles to internal Box3D objects. These should be
//  considered opaque data and passed by value. All ids are considered null
//  if initialized to zero: `b3BodyId()` is null.
//
//  The macros `B3_IS_NULL`, `B3_IS_NON_NULL` and `B3_ID_EQUALS` are generic
//  functions over the ids' fields, as the macros apply to any id.
//

/// World id references a world instance. This should be treated as an opaque handle.
public struct b3WorldId: Equatable, Sendable {
    public var index1: UInt16
    public var generation: UInt16

    @inline(__always)
    public init(index1: UInt16 = 0, generation: UInt16 = 0) {
        self.index1 = index1
        self.generation = generation
    }
}

/// Body id references a body instance. This should be treated as an opaque handle.
public struct b3BodyId: Equatable, Sendable {
    public var index1: Int32
    public var world0: UInt16
    public var generation: UInt16

    @inline(__always)
    public init(index1: Int32 = 0, world0: UInt16 = 0, generation: UInt16 = 0) {
        self.index1 = index1
        self.world0 = world0
        self.generation = generation
    }
}

/// Shape id references a shape instance. This should be treated as an opaque handle.
public struct b3ShapeId: Equatable, Sendable {
    public var index1: Int32
    public var world0: UInt16
    public var generation: UInt16

    @inline(__always)
    public init(index1: Int32 = 0, world0: UInt16 = 0, generation: UInt16 = 0) {
        self.index1 = index1
        self.world0 = world0
        self.generation = generation
    }
}

/// Joint id references a joint instance. This should be treated as an opaque handle.
public struct b3JointId: Equatable, Sendable {
    public var index1: Int32
    public var world0: UInt16
    public var generation: UInt16

    @inline(__always)
    public init(index1: Int32 = 0, world0: UInt16 = 0, generation: UInt16 = 0) {
        self.index1 = index1
        self.world0 = world0
        self.generation = generation
    }
}

/// Contact id references a contact instance. This should be treated as an opaque handle.
public struct b3ContactId: Equatable, Sendable {
    public var index1: Int32
    public var world0: UInt16
    public var padding: Int16
    public var generation: UInt32

    @inline(__always)
    public init(index1: Int32 = 0, world0: UInt16 = 0, padding: Int16 = 0, generation: UInt32 = 0) {
        self.index1 = index1
        self.world0 = world0
        self.padding = padding
        self.generation = generation
    }
}

/// Use these to make your identifiers null.
/// You may also use zero initialization to get null.
public let b3_nullWorldId = b3WorldId()
public let b3_nullBodyId = b3BodyId()
public let b3_nullShapeId = b3ShapeId()
public let b3_nullJointId = b3JointId()
public let b3_nullContactId = b3ContactId()

// MARK: B3_IS_NULL, B3_IS_NON_NULL and B3_ID_EQUALS

/// An id with the fields of Box3D's body, shape, joint and contact ids, so
/// the macros apply to any of them.
public protocol b3IdIndex {
    var index1: Int32 { get }
}

/// An id with a world and a generation: every id but `b3WorldId`.
public protocol b3WorldObjectId: b3IdIndex {
    associatedtype Generation: Equatable
    var world0: UInt16 { get }
    var generation: Generation { get }
}

extension b3BodyId: b3WorldObjectId {}
extension b3ShapeId: b3WorldObjectId {}
extension b3JointId: b3WorldObjectId {}
extension b3ContactId: b3WorldObjectId {}

/// `B3_IS_NULL`: Macro to determine if any id is null.
@inline(__always)
public func B3_IS_NULL<Id: b3IdIndex>(_ id: Id) -> Bool {
    id.index1 == 0
}

/// `B3_IS_NULL` for a world id.
@inline(__always)
public func B3_IS_NULL(_ id: b3WorldId) -> Bool {
    id.index1 == 0
}

/// `B3_IS_NON_NULL`: Macro to determine if any id is non-null.
@inline(__always)
public func B3_IS_NON_NULL<Id: b3IdIndex>(_ id: Id) -> Bool {
    id.index1 != 0
}

/// `B3_IS_NON_NULL` for a world id.
@inline(__always)
public func B3_IS_NON_NULL(_ id: b3WorldId) -> Bool {
    id.index1 != 0
}

/// `B3_ID_EQUALS`: Compare two ids for equality. Doesn't work for b3WorldId. Don't mix types.
@inline(__always)
public func B3_ID_EQUALS<Id: b3WorldObjectId>(_ id1: Id, _ id2: Id) -> Bool {
    id1.index1 == id2.index1 && id1.world0 == id2.world0 && id1.generation == id2.generation
}

// MARK: Storage

/// Store a world id into a uint32_t.
@inline(__always)
public func b3StoreWorldId(_ id: b3WorldId) -> UInt32 {
    (UInt32(id.index1) << 16) | UInt32(id.generation)
}

/// Load a uint32_t into a world id.
@inline(__always)
public func b3LoadWorldId(_ x: UInt32) -> b3WorldId {
    b3WorldId(index1: UInt16(truncatingIfNeeded: x >> 16), generation: UInt16(truncatingIfNeeded: x))
}

/// Store a body id into a uint64_t.
@inline(__always)
public func b3StoreBodyId(_ id: b3BodyId) -> UInt64 {
    // C's `(uint64_t)id.index1` sign-extends, so a negative index fills the high bits.
    (UInt64(bitPattern: Int64(id.index1)) << 32) | (UInt64(id.world0) << 16) | UInt64(id.generation)
}

/// Load a uint64_t into a body id.
@inline(__always)
public func b3LoadBodyId(_ x: UInt64) -> b3BodyId {
    b3BodyId(index1: Int32(truncatingIfNeeded: x >> 32), world0: UInt16(truncatingIfNeeded: x >> 16), generation: UInt16(truncatingIfNeeded: x))
}

/// Store a shape id into a uint64_t.
@inline(__always)
public func b3StoreShapeId(_ id: b3ShapeId) -> UInt64 {
    (UInt64(bitPattern: Int64(id.index1)) << 32) | (UInt64(id.world0) << 16) | UInt64(id.generation)
}

/// Load a uint64_t into a shape id.
@inline(__always)
public func b3LoadShapeId(_ x: UInt64) -> b3ShapeId {
    b3ShapeId(index1: Int32(truncatingIfNeeded: x >> 32), world0: UInt16(truncatingIfNeeded: x >> 16), generation: UInt16(truncatingIfNeeded: x))
}

/// Store a joint id into a uint64_t.
@inline(__always)
public func b3StoreJointId(_ id: b3JointId) -> UInt64 {
    (UInt64(bitPattern: Int64(id.index1)) << 32) | (UInt64(id.world0) << 16) | UInt64(id.generation)
}

/// Load a uint64_t into a joint id.
@inline(__always)
public func b3LoadJointId(_ x: UInt64) -> b3JointId {
    b3JointId(index1: Int32(truncatingIfNeeded: x >> 32), world0: UInt16(truncatingIfNeeded: x >> 16), generation: UInt16(truncatingIfNeeded: x))
}

/// Store a contact id into three uint32 values: C's `uint32_t values[3]`.
@inline(__always)
public func b3StoreContactId(_ id: b3ContactId, _ values: inout FixedArray3<UInt32>) {
    values[0] = UInt32(bitPattern: id.index1)
    values[1] = UInt32(id.world0)
    values[2] = id.generation
}

/// Load a contact id from three uint32 values.
@inline(__always)
public func b3LoadContactId(_ values: FixedArray3<UInt32>) -> b3ContactId {
    b3ContactId(index1: Int32(bitPattern: values[0]), world0: UInt16(truncatingIfNeeded: values[1]), padding: 0, generation: values[2])
}
