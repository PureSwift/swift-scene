//
//  Oracle+DynamicTree.swift
//  Physics3DTests
//
//  Box3D's dynamic tree, from its C library: the functions it exports,
//  over Physics3D's types. A C tree is `CBox3D.b3DynamicTree`, its arrays
//  read through its pointers. A callback is a Swift closure, called from a
//  C function through the context pointer.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D

extension C {

    /// The Swift closure a C callback calls, passed as the context.
    private final class Callback<F> {
        let body: F
        init(_ body: F) { self.body = body }
    }

    private static func withContext<F, R>(_ body: F, _ call: (UnsafeMutableRawPointer) -> R) -> R {
        let box = Callback(body)
        return withExtendedLifetime(box) {
            call(Unmanaged.passUnretained(box).toOpaque())
        }
    }

    private static func cAABB(_ aabb: Physics3D.b3AABB) -> CBox3D.b3AABB {
        reinterpret(aabb, as: CBox3D.b3AABB.self)
    }

    private static func stats(_ stats: CBox3D.b3TreeStats) -> Physics3D.b3TreeStats {
        reinterpret(stats, as: Physics3D.b3TreeStats.self)
    }

    // MARK: Thunks

    private typealias QueryBody = (Int32, UInt64) -> Bool
    private typealias ClosestBody = (Float, Int32, UInt64) -> Float
    private typealias RayBody = (Physics3D.b3RayCastInput, Int32, UInt64) -> Float
    private typealias BoxBody = (Physics3D.b3BoxCastInput, Int32, UInt64) -> Float

    private static let queryThunk: @convention(c) (Int32, UInt64, UnsafeMutableRawPointer?) -> Bool = { proxyId, userData, context in
        Unmanaged<Callback<QueryBody>>.fromOpaque(context!).takeUnretainedValue().body(proxyId, userData)
    }

    private static let closestThunk: @convention(c) (Float, Int32, UInt64, UnsafeMutableRawPointer?) -> Float = {
        distanceSqr, proxyId, userData, context in
        Unmanaged<Callback<ClosestBody>>.fromOpaque(context!).takeUnretainedValue().body(distanceSqr, proxyId, userData)
    }

    private static let rayThunk: @convention(c) (UnsafePointer<CBox3D.b3RayCastInput>?, Int32, UInt64, UnsafeMutableRawPointer?) -> Float = {
        input, proxyId, userData, context in
        Unmanaged<Callback<RayBody>>.fromOpaque(context!).takeUnretainedValue()
            .body(reinterpret(input!.pointee, as: Physics3D.b3RayCastInput.self), proxyId, userData)
    }

    private static let boxThunk: @convention(c) (UnsafePointer<CBox3D.b3BoxCastInput>?, Int32, UInt64, UnsafeMutableRawPointer?) -> Float = {
        input, proxyId, userData, context in
        Unmanaged<Callback<BoxBody>>.fromOpaque(context!).takeUnretainedValue()
            .body(reinterpret(input!.pointee, as: Physics3D.b3BoxCastInput.self), proxyId, userData)
    }

    // MARK: Building

    static func b3DynamicTree_Create(_ proxyCapacity: Int32) -> CBox3D.b3DynamicTree {
        CBox3D.b3DynamicTree_Create(proxyCapacity)
    }

    static func b3DynamicTree_Destroy(_ tree: inout CBox3D.b3DynamicTree) {
        CBox3D.b3DynamicTree_Destroy(&tree)
    }

    static func b3DynamicTree_CreateProxy(_ tree: inout CBox3D.b3DynamicTree, _ aabb: Physics3D.b3AABB, _ categoryBits: UInt64, _ userData: UInt64) -> Int32 {
        CBox3D.b3DynamicTree_CreateProxy(&tree, cAABB(aabb), categoryBits, userData)
    }

    static func b3CreateTreeProxyInternal(
        _ tree: inout CBox3D.b3DynamicTree, _ aabb: Physics3D.b3AABB, _ categoryBits: UInt64, _ userData: UInt64, _ markMoved: Bool
    ) -> Int32 {
        CBox3DInternal.b3CreateTreeProxyInternal(&tree, cAABB(aabb), categoryBits, userData, markMoved)
    }

    static func b3DynamicTree_DestroyProxy(_ tree: inout CBox3D.b3DynamicTree, _ proxyId: Int32) {
        CBox3D.b3DynamicTree_DestroyProxy(&tree, proxyId)
    }

    static func b3DynamicTree_MoveProxy(_ tree: inout CBox3D.b3DynamicTree, _ proxyId: Int32, _ aabb: Physics3D.b3AABB) {
        CBox3D.b3DynamicTree_MoveProxy(&tree, proxyId, cAABB(aabb))
    }

    static func b3DynamicTree_MoveProxyInternal(_ tree: inout CBox3D.b3DynamicTree, _ proxyId: Int32, _ aabb: Physics3D.b3AABB, _ markMoved: Bool) {
        CBox3DInternal.b3DynamicTree_MoveProxyInternal(&tree, proxyId, cAABB(aabb), markMoved)
    }

    static func b3DynamicTree_EnlargeProxy(_ tree: inout CBox3D.b3DynamicTree, _ proxyId: Int32, _ aabb: Physics3D.b3AABB) {
        CBox3D.b3DynamicTree_EnlargeProxy(&tree, proxyId, cAABB(aabb))
    }

    static func b3DynamicTree_SetCategoryBits(_ tree: inout CBox3D.b3DynamicTree, _ proxyId: Int32, _ categoryBits: UInt64) {
        CBox3D.b3DynamicTree_SetCategoryBits(&tree, proxyId, categoryBits)
    }

    static func b3DynamicTree_GetCategoryBits(_ tree: inout CBox3D.b3DynamicTree, _ proxyId: Int32) -> UInt64 {
        CBox3D.b3DynamicTree_GetCategoryBits(&tree, proxyId)
    }

    static func b3DynamicTree_Rebuild(_ tree: inout CBox3D.b3DynamicTree, _ fullBuild: Bool) -> Int32 {
        CBox3D.b3DynamicTree_Rebuild(&tree, fullBuild)
    }

    static func b3DynamicTree_MarkProxyMovedSerial(_ tree: inout CBox3D.b3DynamicTree, _ proxyId: Int32) {
        CBox3DInternal.b3DynamicTree_MarkProxyMovedSerial(&tree, proxyId)
    }

    static func b3DynamicTree_MarkProxyMoved(_ tree: inout CBox3D.b3DynamicTree, _ proxyId: Int32, _ aabb: Physics3D.b3AABB) {
        CBox3DInternal.b3DynamicTree_MarkProxyMoved(&tree, proxyId, cAABB(aabb))
    }

    static func b3DynamicTree_ClearMoved(_ tree: inout CBox3D.b3DynamicTree) {
        CBox3DInternal.b3DynamicTree_ClearMoved(&tree)
    }

    static func b3DynamicTree_Refit(_ tree: inout CBox3D.b3DynamicTree) {
        CBox3DInternal.b3DynamicTree_Refit(&tree)
    }

    static func b3DynamicTree_GatherMovedProxies(_ tree: inout CBox3D.b3DynamicTree) -> [Int32] {
        var ids = [Int32](repeating: -1, count: Int(tree.proxyCapacity) + 1)
        let count = CBox3DInternal.b3DynamicTree_GatherMovedProxies(&tree, &ids)
        return Array(ids[0 ..< Int(count)])
    }

    // MARK: Measures

    static func b3DynamicTree_GetHeight(_ tree: inout CBox3D.b3DynamicTree) -> Int32 {
        CBox3D.b3DynamicTree_GetHeight(&tree)
    }

    static func b3DynamicTree_GetAreaRatio(_ tree: inout CBox3D.b3DynamicTree) -> Float {
        CBox3D.b3DynamicTree_GetAreaRatio(&tree)
    }

    static func b3DynamicTree_GetRootBounds(_ tree: inout CBox3D.b3DynamicTree) -> Physics3D.b3AABB {
        reinterpret(CBox3D.b3DynamicTree_GetRootBounds(&tree), as: Physics3D.b3AABB.self)
    }

    static func b3DynamicTree_GetProxyCount(_ tree: inout CBox3D.b3DynamicTree) -> Int32 {
        CBox3D.b3DynamicTree_GetProxyCount(&tree)
    }

    static func b3DynamicTree_GetByteCount(_ tree: inout CBox3D.b3DynamicTree) -> Int32 {
        CBox3D.b3DynamicTree_GetByteCount(&tree)
    }

    // MARK: Queries

    static func b3DynamicTree_Query(
        _ tree: inout CBox3D.b3DynamicTree, _ aabb: Physics3D.b3AABB, _ maskBits: UInt64, _ requireAllBits: Bool, relaxed: Bool,
        _ callback: @escaping (Int32, UInt64) -> Bool
    ) -> Physics3D.b3TreeStats {
        withContext(callback as QueryBody) { context in
            stats(
                relaxed
                    ? CBox3DInternal.b3DynamicTree_QueryRelaxed(&tree, cAABB(aabb), maskBits, requireAllBits, queryThunk, context)
                    : CBox3D.b3DynamicTree_Query(&tree, cAABB(aabb), maskBits, requireAllBits, queryThunk, context)
            )
        }
    }

    static func b3DynamicTree_QueryClosest(
        _ tree: inout CBox3D.b3DynamicTree, _ point: Physics3D.b3Vec3, _ maskBits: UInt64, _ requireAllBits: Bool,
        _ minDistanceSqr: inout Float, _ callback: @escaping (Float, Int32, UInt64) -> Float
    ) -> Physics3D.b3TreeStats {
        withContext(callback as ClosestBody) { context in
            stats(
                CBox3D.b3DynamicTree_QueryClosest(
                    &tree, reinterpret(point, as: CBox3D.b3Vec3.self), maskBits, requireAllBits, closestThunk, context, &minDistanceSqr
                )
            )
        }
    }

    static func b3DynamicTree_RayCast(
        _ tree: inout CBox3D.b3DynamicTree, _ input: Physics3D.b3RayCastInput, _ maskBits: UInt64, _ requireAllBits: Bool, relaxed: Bool,
        _ callback: @escaping (Physics3D.b3RayCastInput, Int32, UInt64) -> Float
    ) -> Physics3D.b3TreeStats {
        var cInput = reinterpret(input, as: CBox3D.b3RayCastInput.self)
        return withContext(callback as RayBody) { context in
            stats(
                relaxed
                    ? CBox3DInternal.b3DynamicTree_RayCastRelaxed(&tree, &cInput, maskBits, requireAllBits, rayThunk, context)
                    : CBox3D.b3DynamicTree_RayCast(&tree, &cInput, maskBits, requireAllBits, rayThunk, context)
            )
        }
    }

    static func b3DynamicTree_BoxCast(
        _ tree: inout CBox3D.b3DynamicTree, _ input: Physics3D.b3BoxCastInput, _ maskBits: UInt64, _ requireAllBits: Bool, relaxed: Bool,
        _ callback: @escaping (Physics3D.b3BoxCastInput, Int32, UInt64) -> Float
    ) -> Physics3D.b3TreeStats {
        var cInput = reinterpret(input, as: CBox3D.b3BoxCastInput.self)
        return withContext(callback as BoxBody) { context in
            stats(
                relaxed
                    ? CBox3DInternal.b3DynamicTree_BoxCastRelaxed(&tree, &cInput, maskBits, requireAllBits, boxThunk, context)
                    : CBox3D.b3DynamicTree_BoxCast(&tree, &cInput, maskBits, requireAllBits, boxThunk, context)
            )
        }
    }

    // MARK: Tree views

    /// A view of the C tree, with its proxies or without.
    private static func view(_ tree: CBox3D.b3DynamicTree, proxies: Bool) -> CBox3DInternal.b3TreeView {
        CBox3DInternal.b3TreeView(nodes: UnsafePointer(tree.nodes), proxies: proxies ? UnsafePointer(tree.proxies) : nil)
    }

    static func b3TreeView_Query(
        _ tree: CBox3D.b3DynamicTree, proxies: Bool, _ aabb: Physics3D.b3AABB, _ maskBits: UInt64, _ requireAllBits: Bool,
        _ callback: @escaping (Int32, UInt64) -> Bool
    ) -> Physics3D.b3TreeStats {
        var v = view(tree, proxies: proxies)
        return withContext(callback as QueryBody) { context in
            stats(CBox3DInternal.b3TreeView_Query(&v, cAABB(aabb), maskBits, requireAllBits, queryThunk, context))
        }
    }

    static func b3TreeView_QueryClosest(
        _ tree: CBox3D.b3DynamicTree, proxies: Bool, _ point: Physics3D.b3Vec3, _ maskBits: UInt64, _ requireAllBits: Bool,
        _ minDistanceSqr: inout Float, _ callback: @escaping (Float, Int32, UInt64) -> Float
    ) -> Physics3D.b3TreeStats {
        var v = view(tree, proxies: proxies)
        return withContext(callback as ClosestBody) { context in
            stats(
                CBox3DInternal.b3TreeView_QueryClosest(
                    &v, reinterpret(point, as: CBox3D.b3Vec3.self), maskBits, requireAllBits, closestThunk, context, &minDistanceSqr
                )
            )
        }
    }

    static func b3TreeView_RayCast(
        _ tree: CBox3D.b3DynamicTree, proxies: Bool, _ input: Physics3D.b3RayCastInput, _ maskBits: UInt64, _ requireAllBits: Bool,
        _ callback: @escaping (Physics3D.b3RayCastInput, Int32, UInt64) -> Float
    ) -> Physics3D.b3TreeStats {
        var v = view(tree, proxies: proxies)
        var cInput = reinterpret(input, as: CBox3D.b3RayCastInput.self)
        return withContext(callback as RayBody) { context in
            stats(CBox3DInternal.b3TreeView_RayCast(&v, &cInput, maskBits, requireAllBits, rayThunk, context))
        }
    }

    static func b3TreeView_BoxCast(
        _ tree: CBox3D.b3DynamicTree, proxies: Bool, _ input: Physics3D.b3BoxCastInput, _ maskBits: UInt64, _ requireAllBits: Bool,
        _ callback: @escaping (Physics3D.b3BoxCastInput, Int32, UInt64) -> Float
    ) -> Physics3D.b3TreeStats {
        var v = view(tree, proxies: proxies)
        var cInput = reinterpret(input, as: CBox3D.b3BoxCastInput.self)
        return withContext(callback as BoxBody) { context in
            stats(CBox3DInternal.b3TreeView_BoxCast(&v, &cInput, maskBits, requireAllBits, boxThunk, context))
        }
    }
}
