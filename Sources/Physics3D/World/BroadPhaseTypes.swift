//
//  BroadPhaseTypes.swift
//  Physics3D
//
//  The types of Box3D's broad_phase.h, laid out as C lays them out, its
//  proxy key macros and its static inline functions; and broad_phase.c's
//  `b3CrossContext` (with `b3NodePair` and `B3_CROSS_SEED_COUNT`), which
//  `b3BroadPhase` points to. The functions of broad_phase.c come with it.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//

// MARK: Proxy keys

// Store the proxy type in the lower 2 bits of the proxy key. This leaves 30 bits for the id.

/// C's `B3_PROXY_TYPE( KEY )`.
@inline(__always)
func B3_PROXY_TYPE(_ key: Int32) -> b3BodyType {
    b3BodyType(rawValue: UInt32(bitPattern: key & 3))
}

/// C's `B3_PROXY_ID( KEY )`.
@inline(__always)
func B3_PROXY_ID(_ key: Int32) -> Int32 {
    key >> 2
}

/// C's `B3_PROXY_KEY( ID, TYPE )`.
@inline(__always)
func B3_PROXY_KEY(_ id: Int32, _ type: b3BodyType) -> Int32 {
    (id << 2) | Int32(bitPattern: type.rawValue)
}

// MARK: Types

/// The broad-phase is used for computing pairs and performing volume queries and ray casts.
/// This broad-phase does not persist pairs. Instead, this reports potentially new pairs.
/// It is up to the client to consume the new pairs and to track subsequent overlap.
struct b3BroadPhase {
    /// One tree for each body type.
    var trees = FixedArray3(repeating: b3DynamicTree())

    /// The moved siblings gathered from the dynamic body tree.
    var movedSiblings: UnsafeMutablePointer<Int32>? = nil

    var crossContext: UnsafeMutablePointer<b3CrossContext>? = nil

    /// Tracks shape pairs that have a b3Contact
    /// todo pairSet can grow quite large on the first time step and remain large
    var pairSet = b3HashSet()
}

/// broad_phase.c's seed count of the cross-tree pair pass.
let B3_CROSS_SEED_COUNT: Int32 = 64

/// broad_phase.c's pair of tree nodes.
struct b3NodePair {
    var a = b3TreeNode()
    var b = b3TreeNode()
}

/// broad_phase.c's context of the cross-tree pair pass.
struct b3CrossContext {
    var world: UnsafeMutablePointer<b3World>? = nil
    var seeds = FixedArray128(repeating: b3NodePair())
    var staticSeedCount: Int32 = 0
    var crossMoveCount: Int32 = 0
    var dynamicMoveCount: Int32 = 0
    var checkCompounds: Bool = false

    /// C's tail padding, so the size is C's.
    private var tailPadding: (UInt8, UInt8, UInt8) = (0, 0, 0)
}

// MARK: Inline functions

@inline(__always)
func b3BroadPhase_MarkProxyMovedSerial(_ bp: inout b3BroadPhase, _ proxyKey: Int32) {
    let proxyType = B3_PROXY_TYPE(proxyKey)
    let proxyId = B3_PROXY_ID(proxyKey)
    b3DynamicTree_MarkProxyMovedSerial(&bp.trees[Int(proxyType.rawValue)], proxyId)
}

@inline(__always)
func b3BroadPhase_MarkProxyMoved(_ bp: inout b3BroadPhase, _ proxyKey: Int32, _ aabb: b3AABB) {
    let proxyType = B3_PROXY_TYPE(proxyKey)
    let proxyId = B3_PROXY_ID(proxyKey)
    b3DynamicTree_MarkProxyMoved(&bp.trees[Int(proxyType.rawValue)], proxyId, aabb)
}
