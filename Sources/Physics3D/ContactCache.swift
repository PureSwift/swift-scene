//
//  ContactCache.swift
//  Physics3D
//
//  The contact caches of Box3D's contact.h, which mesh collision keeps per
//  triangle. SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  The rest of contact.h (`b3Contact`, its flags and edges, `b3MeshContact`)
//  belongs to the world and comes with it.
//

/// contact.h's `b3ContactCache`, a C union of a SAT cache and a simplex
/// cache: 16 bytes aligned to 4, read and written through typed properties.
/// Writing one member leaves the rest of the bytes as they were, as in C.
struct b3ContactCache {
    var storage: (UInt32, UInt32, UInt32, UInt32)

    @inline(__always)
    init() {
        storage = (0, 0, 0, 0)
    }

    @inline(__always)
    func load<T>(_ type: T.Type) -> T {
        withUnsafeBytes(of: storage) { $0.load(as: T.self) }
    }

    @inline(__always)
    mutating func store<T>(_ value: T) {
        withUnsafeMutableBytes(of: &storage) { $0.storeBytes(of: value, as: T.self) }
    }

    var satCache: b3SATCache {
        @inline(__always) get { load(b3SATCache.self) }
        @inline(__always) set { store(newValue) }
    }

    var simplexCache: b3SimplexCache {
        @inline(__always) get { load(b3SimplexCache.self) }
        @inline(__always) set { store(newValue) }
    }
}

struct b3TriangleCache {
    var triangleIndex: Int32
    var cache: b3ContactCache

    @inline(__always)
    init(triangleIndex: Int32 = 0, cache: b3ContactCache = b3ContactCache()) {
        self.triangleIndex = triangleIndex
        self.cache = cache
    }
}
