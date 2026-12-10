//
//  DynamicTreeTests.swift
//  Physics3DTests
//
//  The dynamic tree, built the same in Physics3D and in Box3D's C library
//  from seeded operations, and compared bit for bit after each one: the
//  node, parent and proxy arrays and the tree's fields, its measures, and
//  every query's stats and callbacks, in order.
//

import CBox3D
import CBox3DInternal
import Testing
@testable import Physics3D

/// One tree in Physics3D and the same tree in Box3D's C library, with the
/// proxies alive in both.
private struct TreePair {

    var ours: Physics3D.b3DynamicTree
    var theirs: CBox3D.b3DynamicTree
    var live: [Int32] = []
    var mismatches: [String] = []

    /// Moved proxies whose ancestors' boxes don't hold them yet, after
    /// `b3DynamicTree_MarkProxyMoved` and before a refit or rebuild.
    var stale = false

    init(capacity: Int32) {
        ours = Physics3D.b3DynamicTree_Create(capacity)
        theirs = C.b3DynamicTree_Create(capacity)
    }

    mutating func destroy() {
        Physics3D.b3DynamicTree_Destroy(&ours)
        C.b3DynamicTree_Destroy(&theirs)
        expect(ours.nodes == nil && ours.proxies == nil && ours.nodeCapacity == 0, "destroy leaves a zero tree")
    }

    mutating func fail(_ message: String) {
        if mismatches.count < 20 {
            mismatches.append(message)
        } else if mismatches.count == 20 {
            mismatches.append("...")
        }
    }

    mutating func expect(_ condition: Bool, _ message: @autoclosure () -> String) {
        if condition == false {
            fail(message())
        }
    }

    // MARK: State

    /// The tree's fields and arrays, byte for byte.
    mutating func compare(_ step: String) {
        let o = ours
        let t = theirs
        expect(o.version == t.version, "\(step): version")
        expect(o.nodeEnd == t.nodeEnd, "\(step): nodeEnd \(o.nodeEnd), C's \(t.nodeEnd)")
        expect(o.nodeCapacity == t.nodeCapacity, "\(step): nodeCapacity \(o.nodeCapacity), C's \(t.nodeCapacity)")
        expect(o.pairFreeList == t.pairFreeList, "\(step): pairFreeList \(o.pairFreeList), C's \(t.pairFreeList)")
        expect(o.proxyCount == t.proxyCount, "\(step): proxyCount \(o.proxyCount), C's \(t.proxyCount)")
        expect(o.proxyCapacity == t.proxyCapacity, "\(step): proxyCapacity \(o.proxyCapacity), C's \(t.proxyCapacity)")
        expect(o.proxyFreeList == t.proxyFreeList, "\(step): proxyFreeList \(o.proxyFreeList), C's \(t.proxyFreeList)")
        expect(o.rebuildCapacity == t.rebuildCapacity, "\(step): rebuildCapacity \(o.rebuildCapacity), C's \(t.rebuildCapacity)")
        expect(o.dfsOrdered == t.dfsOrdered, "\(step): dfsOrdered \(o.dfsOrdered), C's \(t.dfsOrdered)")
        expect((o.swapNodes == nil) == (t.swapNodes == nil), "\(step): swapNodes")
        expect((o.leafIndices == nil) == (t.leafIndices == nil), "\(step): leafIndices")
        expect((o.leafCenters == nil) == (t.leafCenters == nil), "\(step): leafCenters")
        expect(o.leafBoxes == nil && t.leafBoxes == nil && o.binIndices == nil && t.binIndices == nil, "\(step): SAH arrays")
        guard mismatches.isEmpty, o.nodeEnd == t.nodeEnd, o.proxyCapacity == t.proxyCapacity else {
            return
        }

        let nodeEnd = Int(o.nodeEnd)
        for i in 0 ..< nodeEnd {
            let a = o.nodes![i]
            let b = reinterpret(t.nodes![i], as: Physics3D.b3TreeNode.self)
            if treeWords(a) != treeWords(b) {
                fail("\(step): node \(i) \(a), C's \(b)")
                return
            }
            if o.parents![i] != t.parents![i] {
                fail("\(step): parent \(i) \(o.parents![i]), C's \(t.parents![i])")
                return
            }
        }

        for i in 0 ..< Int(o.proxyCapacity) {
            let a = o.proxies![i]
            let b = reinterpret(t.proxies![i], as: Physics3D.b3TreeProxy.self)
            if treeWords(a) != treeWords(b) {
                fail("\(step): proxy \(i) \(a), C's \(b)")
                return
            }
        }

        // The measures.
        let cHeight = C.b3DynamicTree_GetHeight(&theirs)
        expect(Physics3D.b3DynamicTree_GetHeight(ours) == cHeight, "\(step): height")
        let ratio = Physics3D.b3DynamicTree_GetAreaRatio(ours)
        let cRatio = C.b3DynamicTree_GetAreaRatio(&theirs)
        expect(ratio.bitPattern == cRatio.bitPattern, "\(step): area ratio \(ratio), C's \(cRatio)")
        let cBounds = C.b3DynamicTree_GetRootBounds(&theirs)
        expect(treeWords(Physics3D.b3DynamicTree_GetRootBounds(ours)) == treeWords(cBounds), "\(step): root bounds")
        let cProxyCount = C.b3DynamicTree_GetProxyCount(&theirs)
        expect(Physics3D.b3DynamicTree_GetProxyCount(ours) == cProxyCount, "\(step): proxy count")
        let byteCount = Physics3D.b3DynamicTree_GetByteCount(ours)
        let cByteCount = C.b3DynamicTree_GetByteCount(&theirs)
        expect(byteCount == cByteCount, "\(step): byte count \(byteCount), C's \(cByteCount)")
        expect(Physics3D.b3HasTreeMoved(ours) == ((t.nodes![0].flagIndex & (1 << 30)) != 0), "\(step): has tree moved")

        // The moved proxies, in order.
        var ids = [Int32](repeating: -1, count: Int(o.proxyCapacity) + 1)
        let count = ids.withUnsafeMutableBufferPointer { Physics3D.b3DynamicTree_GatherMovedProxies(ours, $0.baseAddress!) }
        let gathered = Array(ids[0 ..< Int(count)])
        let cGathered = C.b3DynamicTree_GatherMovedProxies(&theirs)
        expect(gathered == cGathered, "\(step): moved proxies \(gathered), C's \(cGathered)")

        #if DEBUG
        if stale == false {
            Physics3D.b3DynamicTree_ValidateAlways(ours)
            if Physics3D.b3HasTreeMoved(ours) == false {
                Physics3D.b3DynamicTree_ValidateNoMovedAlways(ours)
            }
        }
        #endif
    }

    // MARK: Operations

    mutating func create(_ aabb: Physics3D.b3AABB, _ categoryBits: UInt64, _ userData: UInt64, markMoved: Bool?) {
        let a: Int32
        let b: Int32
        if let markMoved {
            a = Physics3D.b3CreateTreeProxyInternal(&ours, aabb, categoryBits, userData, markMoved)
            b = C.b3CreateTreeProxyInternal(&theirs, aabb, categoryBits, userData, markMoved)
        } else {
            a = Physics3D.b3DynamicTree_CreateProxy(&ours, aabb, categoryBits, userData)
            b = C.b3DynamicTree_CreateProxy(&theirs, aabb, categoryBits, userData)
        }
        expect(a == b, "create: proxy \(a), C's \(b)")
        live.append(b)
    }

    mutating func destroy(at index: Int) {
        let proxyId = live.remove(at: index)
        Physics3D.b3DynamicTree_DestroyProxy(&ours, proxyId)
        C.b3DynamicTree_DestroyProxy(&theirs, proxyId)
    }

    mutating func move(_ proxyId: Int32, _ aabb: Physics3D.b3AABB, markMoved: Bool?) {
        if let markMoved {
            Physics3D.b3DynamicTree_MoveProxyInternal(&ours, proxyId, aabb, markMoved)
            C.b3DynamicTree_MoveProxyInternal(&theirs, proxyId, aabb, markMoved)
        } else {
            Physics3D.b3DynamicTree_MoveProxy(&ours, proxyId, aabb)
            C.b3DynamicTree_MoveProxy(&theirs, proxyId, aabb)
        }
    }

    mutating func enlarge(_ proxyId: Int32, _ aabb: Physics3D.b3AABB) {
        Physics3D.b3DynamicTree_EnlargeProxy(&ours, proxyId, aabb)
        C.b3DynamicTree_EnlargeProxy(&theirs, proxyId, aabb)
    }

    mutating func markMoved(_ proxyId: Int32, _ aabb: Physics3D.b3AABB) {
        Physics3D.b3DynamicTree_MarkProxyMoved(&ours, proxyId, aabb)
        C.b3DynamicTree_MarkProxyMoved(&theirs, proxyId, aabb)
        stale = true
    }

    mutating func markMovedSerial(_ proxyId: Int32) {
        Physics3D.b3DynamicTree_MarkProxyMovedSerial(&ours, proxyId)
        C.b3DynamicTree_MarkProxyMovedSerial(&theirs, proxyId)
    }

    mutating func setCategoryBits(_ proxyId: Int32, _ categoryBits: UInt64) {
        Physics3D.b3DynamicTree_SetCategoryBits(&ours, proxyId, categoryBits)
        C.b3DynamicTree_SetCategoryBits(&theirs, proxyId, categoryBits)
        let a = Physics3D.b3DynamicTree_GetCategoryBits(ours, proxyId)
        let b = C.b3DynamicTree_GetCategoryBits(&theirs, proxyId)
        expect(a == b && a == categoryBits, "category bits \(a), C's \(b)")
    }

    mutating func rebuild(fullBuild: Bool) {
        let a = Physics3D.b3DynamicTree_Rebuild(&ours, fullBuild)
        let b = C.b3DynamicTree_Rebuild(&theirs, fullBuild)
        expect(a == b, "rebuild(\(fullBuild)): \(a) leaves, C's \(b)")
        if a > 0 {
            stale = false
        }
    }

    mutating func clearMoved() {
        Physics3D.b3DynamicTree_ClearMoved(&ours)
        C.b3DynamicTree_ClearMoved(&theirs)
    }

    mutating func refit() {
        Physics3D.b3DynamicTree_Refit(&ours)
        C.b3DynamicTree_Refit(&theirs)
        stale = false
    }

    // MARK: Queries

    /// A query of each kind, its callbacks recorded and answered from the
    /// same seeded sequence on both sides.
    mutating func query(_ random: inout Random) {
        let maskBits = TreePair.bits(&random)
        let requireAllBits = random.bool()
        let callbackSeed = random.next()
        let kind = random.int(0 ... 9)
        // 0: tree, 1: relaxed, 2: view with proxies, 3: view without.
        let flavor = random.int(0 ... 3)
        let view = Physics3D.b3TreeView(nodes: UnsafePointer(ours.nodes), proxies: flavor == 3 ? nil : UnsafePointer(ours.proxies))

        switch kind {
        case 0 ... 2:
            let aabb = TreePair.aabb(&random, scale: 30)
            var oursLog: [UInt64] = []
            var theirsLog: [UInt64] = []
            var r1 = Random(seed: callbackSeed)
            var r2 = Random(seed: callbackSeed)
            let a: Physics3D.b3TreeStats
            let b: Physics3D.b3TreeStats
            let q1: (Int32, UInt64) -> Bool = { proxyId, userData in
                oursLog += [UInt64(UInt32(bitPattern: proxyId)), userData]
                return r1.next() % 20 != 0
            }
            let q2: (Int32, UInt64) -> Bool = { proxyId, userData in
                theirsLog += [UInt64(UInt32(bitPattern: proxyId)), userData]
                return r2.next() % 20 != 0
            }
            switch flavor {
            case 0:
                a = Physics3D.b3DynamicTree_Query(ours, aabb, maskBits, requireAllBits, q1)
                b = C.b3DynamicTree_Query(&theirs, aabb, maskBits, requireAllBits, relaxed: false, q2)
            case 1:
                a = Physics3D.b3DynamicTree_QueryRelaxed(ours, aabb, maskBits, requireAllBits, q1)
                b = C.b3DynamicTree_Query(&theirs, aabb, maskBits, requireAllBits, relaxed: true, q2)
            default:
                a = Physics3D.b3TreeView_Query(view, aabb, maskBits, requireAllBits, q1)
                b = C.b3TreeView_Query(theirs, proxies: flavor == 2, aabb, maskBits, requireAllBits, q2)
            }
            expect(treeWords(a) == treeWords(b), "query \(flavor): stats \(a), C's \(b)")
            expect(oursLog == theirsLog, "query \(flavor): callbacks \(oursLog), C's \(theirsLog)")

        case 3 ... 4:
            let point = random.vec3(-60 ... 60)
            var minA: Float = random.bool() ? Physics3D.FLT_MAX : random.float(0 ... 400)
            var minB = minA
            var oursLog: [UInt64] = []
            var theirsLog: [UInt64] = []
            var r1 = Random(seed: callbackSeed)
            var r2 = Random(seed: callbackSeed)
            let c1: (Float, Int32, UInt64) -> Float = { distanceSqr, proxyId, userData in
                oursLog += [UInt64(distanceSqr.bitPattern), UInt64(UInt32(bitPattern: proxyId)), userData]
                return r1.float(0 ... 600)
            }
            let c2: (Float, Int32, UInt64) -> Float = { distanceSqr, proxyId, userData in
                theirsLog += [UInt64(distanceSqr.bitPattern), UInt64(UInt32(bitPattern: proxyId)), userData]
                return r2.float(0 ... 600)
            }
            let a: Physics3D.b3TreeStats
            let b: Physics3D.b3TreeStats
            if flavor <= 1 {
                a = Physics3D.b3DynamicTree_QueryClosest(ours, point, maskBits, requireAllBits, c1, &minA)
                b = C.b3DynamicTree_QueryClosest(&theirs, point, maskBits, requireAllBits, &minB, c2)
            } else {
                a = Physics3D.b3TreeView_QueryClosest(view, point, maskBits, requireAllBits, c1, &minA)
                b = C.b3TreeView_QueryClosest(theirs, proxies: flavor == 2, point, maskBits, requireAllBits, &minB, c2)
            }
            expect(treeWords(a) == treeWords(b), "closest \(flavor): stats \(a), C's \(b)")
            expect(minA.bitPattern == minB.bitPattern, "closest \(flavor): min \(minA), C's \(minB)")
            expect(oursLog == theirsLog, "closest \(flavor): callbacks \(oursLog), C's \(theirsLog)")

        case 5 ... 7:
            let input = Physics3D.b3RayCastInput(
                origin: random.vec3(-60 ... 60),
                translation: random.int(0 ... 9) == 0 ? Physics3D.b3Vec3(x: 0, y: random.float(-80 ... 80), z: 0) : random.vec3(-80 ... 80),
                maxFraction: random.bool() ? 1 : random.float(0 ... 1.5)
            )
            var oursLog: [UInt64] = []
            var theirsLog: [UInt64] = []
            var r1 = Random(seed: callbackSeed)
            var r2 = Random(seed: callbackSeed)
            let c1: (Physics3D.b3RayCastInput, Int32, UInt64) -> Float = { input, proxyId, userData in
                oursLog += [treeWords(input), [UInt64(UInt32(bitPattern: proxyId)), userData]].flatMap { $0 }
                return TreePair.fraction(&r1, input.maxFraction)
            }
            let c2: (Physics3D.b3RayCastInput, Int32, UInt64) -> Float = { input, proxyId, userData in
                theirsLog += [treeWords(input), [UInt64(UInt32(bitPattern: proxyId)), userData]].flatMap { $0 }
                return TreePair.fraction(&r2, input.maxFraction)
            }
            let a: Physics3D.b3TreeStats
            let b: Physics3D.b3TreeStats
            switch flavor {
            case 0:
                a = Physics3D.b3DynamicTree_RayCast(ours, input, maskBits, requireAllBits, c1)
                b = C.b3DynamicTree_RayCast(&theirs, input, maskBits, requireAllBits, relaxed: false, c2)
            case 1:
                a = Physics3D.b3DynamicTree_RayCastRelaxed(ours, input, maskBits, requireAllBits, c1)
                b = C.b3DynamicTree_RayCast(&theirs, input, maskBits, requireAllBits, relaxed: true, c2)
            default:
                a = Physics3D.b3TreeView_RayCast(view, input, maskBits, requireAllBits, c1)
                b = C.b3TreeView_RayCast(theirs, proxies: flavor == 2, input, maskBits, requireAllBits, c2)
            }
            expect(treeWords(a) == treeWords(b), "ray cast \(flavor): stats \(a), C's \(b)")
            expect(oursLog == theirsLog, "ray cast \(flavor): callbacks differ (\(oursLog.count) words, C's \(theirsLog.count))")

        default:
            let input = Physics3D.b3BoxCastInput(
                box: TreePair.aabb(&random, scale: 4),
                translation: random.vec3(-80 ... 80),
                maxFraction: random.bool() ? 1 : random.float(0 ... 1.5)
            )
            var oursLog: [UInt64] = []
            var theirsLog: [UInt64] = []
            var r1 = Random(seed: callbackSeed)
            var r2 = Random(seed: callbackSeed)
            let c1: (Physics3D.b3BoxCastInput, Int32, UInt64) -> Float = { input, proxyId, userData in
                oursLog += [treeWords(input), [UInt64(UInt32(bitPattern: proxyId)), userData]].flatMap { $0 }
                return TreePair.fraction(&r1, input.maxFraction)
            }
            let c2: (Physics3D.b3BoxCastInput, Int32, UInt64) -> Float = { input, proxyId, userData in
                theirsLog += [treeWords(input), [UInt64(UInt32(bitPattern: proxyId)), userData]].flatMap { $0 }
                return TreePair.fraction(&r2, input.maxFraction)
            }
            let a: Physics3D.b3TreeStats
            let b: Physics3D.b3TreeStats
            switch flavor {
            case 0:
                a = Physics3D.b3DynamicTree_BoxCast(ours, input, maskBits, requireAllBits, c1)
                b = C.b3DynamicTree_BoxCast(&theirs, input, maskBits, requireAllBits, relaxed: false, c2)
            case 1:
                a = Physics3D.b3DynamicTree_BoxCastRelaxed(ours, input, maskBits, requireAllBits, c1)
                b = C.b3DynamicTree_BoxCast(&theirs, input, maskBits, requireAllBits, relaxed: true, c2)
            default:
                a = Physics3D.b3TreeView_BoxCast(view, input, maskBits, requireAllBits, c1)
                b = C.b3TreeView_BoxCast(theirs, proxies: flavor == 2, input, maskBits, requireAllBits, c2)
            }
            expect(treeWords(a) == treeWords(b), "box cast \(flavor): stats \(a), C's \(b)")
            expect(oursLog == theirsLog, "box cast \(flavor): callbacks differ (\(oursLog.count) words, C's \(theirsLog.count))")
        }
    }

    // MARK: Inputs

    /// A cast callback's answer: continue, clip, skip (-1) or terminate.
    static func fraction(_ random: inout Random, _ maxFraction: Float) -> Float {
        switch random.int(0 ... 19) {
        case 0: return 0
        case 1 ... 2: return -1
        case 3 ... 8: return maxFraction * random.float(0 ... 1)
        default: return maxFraction
        }
    }

    /// Category and mask bits from a few patterns.
    static func bits(_ random: inout Random) -> UInt64 {
        let patterns: [UInt64] = [1, 2, 3, 4, 5, 6, 0xF0, UInt64.max, 0]
        return random.int(0 ... 3) == 0 ? random.next() : patterns[random.int(0 ... patterns.count - 1)]
    }

    /// Boxes from a small set of centers and sizes as often as not, so
    /// equal costs and equal centers come up, and flat and point boxes.
    static func aabb(_ random: inout Random, scale: Float) -> Physics3D.b3AABB {
        let center: Physics3D.b3Vec3
        if random.bool() {
            center = Physics3D.b3Vec3(x: Float(random.int(-4 ... 4)) * 5, y: Float(random.int(-4 ... 4)) * 5, z: Float(random.int(-1 ... 1)) * 5)
        } else {
            center = random.vec3(-50 ... 50)
        }

        var extents: Physics3D.b3Vec3
        switch random.int(0 ... 9) {
        case 0: extents = Physics3D.b3Vec3(x: 0, y: 0, z: 0)
        case 1: extents = Physics3D.b3Vec3(x: random.float(0 ... scale), y: 0, z: random.float(0 ... scale))
        case 2 ... 4: extents = Physics3D.b3Vec3(x: 1, y: 1, z: 1)
        default: extents = random.vec3(0.01 ... scale)
        }
        extents = Physics3D.b3Vec3(x: abs(extents.x), y: abs(extents.y), z: abs(extents.z))
        return Physics3D.b3AABB(lowerBound: Physics3D.b3Sub(center, extents), upperBound: Physics3D.b3Add(center, extents))
    }

    /// A box holding `aabb` and more of it on at least one side.
    static func grown(_ random: inout Random, _ aabb: Physics3D.b3AABB) -> Physics3D.b3AABB {
        var result = aabb
        let side = random.int(0 ... 5)
        let amount = random.float(0.1 ... 8)
        switch side {
        case 0: result.lowerBound.x -= amount
        case 1: result.lowerBound.y -= amount
        case 2: result.lowerBound.z -= amount
        case 3: result.upperBound.x += amount
        case 4: result.upperBound.y += amount
        default: result.upperBound.z += amount
        }
        if random.bool() {
            result.upperBound = Physics3D.b3Add(result.upperBound, random.vec3(0 ... 2))
        }
        if random.bool() {
            result.lowerBound = Physics3D.b3Sub(result.lowerBound, random.vec3(0 ... 2))
        }
        return result
    }

    /// A seeded run of operations, compared after each.
    static func run(seed: UInt64, capacity: Int32, steps: Int, maxProxies: Int) -> [String] {
        var random = Random(seed: seed)
        var pair = TreePair(capacity: capacity)
        pair.compare("create")

        for step in 0 ..< steps {
            let op = random.int(0 ... 99)
            let name: String
            switch op {
            case 0 ... 29:
                if pair.live.count >= maxProxies {
                    pair.destroy(at: random.int(0 ... pair.live.count - 1))
                    name = "destroy"
                } else {
                    let markMoved: Bool? = random.int(0 ... 2) == 0 ? random.bool() : nil
                    pair.create(aabb(&random, scale: 6), bits(&random), random.next(), markMoved: markMoved)
                    name = "create"
                }
            case 30 ... 39:
                guard pair.live.isEmpty == false else { continue }
                pair.destroy(at: random.int(0 ... pair.live.count - 1))
                name = "destroy"
            case 40 ... 54:
                guard pair.live.isEmpty == false else { continue }
                let proxyId = pair.live[random.int(0 ... pair.live.count - 1)]
                let markMoved: Bool? = random.int(0 ... 2) == 0 ? random.bool() : nil
                let box = random.int(0 ... 3) == 0
                    ? grown(&random, Physics3D.b3DynamicTree_GetAABB(pair.ours, proxyId))
                    : aabb(&random, scale: 6)
                pair.move(proxyId, box, markMoved: markMoved)
                name = "move"
            case 55 ... 69:
                guard pair.live.isEmpty == false else { continue }
                let proxyId = pair.live[random.int(0 ... pair.live.count - 1)]
                let box = grown(&random, Physics3D.b3DynamicTree_GetAABB(pair.ours, proxyId))
                if random.int(0 ... 2) == 0 {
                    pair.markMoved(proxyId, box)
                    name = "mark moved"
                } else {
                    pair.enlarge(proxyId, box)
                    name = "enlarge"
                }
            case 70 ... 72:
                guard pair.live.isEmpty == false else { continue }
                pair.markMovedSerial(pair.live[random.int(0 ... pair.live.count - 1)])
                name = "mark moved serial"
            case 73 ... 76:
                guard pair.live.isEmpty == false else { continue }
                pair.setCategoryBits(pair.live[random.int(0 ... pair.live.count - 1)], bits(&random))
                name = "category bits"
            case 77 ... 84:
                pair.rebuild(fullBuild: false)
                name = "rebuild"
            case 85 ... 87:
                pair.rebuild(fullBuild: true)
                name = "full rebuild"
            case 88 ... 90:
                // Clearing the flags over stale boxes would leave them stale for good.
                if pair.stale {
                    pair.refit()
                }
                pair.clearMoved()
                name = "clear moved"
            default:
                pair.refit()
                name = "refit"
            }

            pair.compare("seed \(seed) step \(step) \(name)")
            for _ in 0 ..< 2 where pair.mismatches.isEmpty {
                pair.query(&random)
            }
            if pair.mismatches.isEmpty == false {
                pair.fail("seed \(seed) failed at step \(step) (\(name))")
                break
            }
        }

        // Down to nothing.
        while pair.mismatches.isEmpty && pair.live.isEmpty == false {
            pair.destroy(at: random.int(0 ... pair.live.count - 1))
            pair.compare("seed \(seed) teardown")
        }
        if pair.mismatches.isEmpty {
            pair.query(&random)
            pair.rebuild(fullBuild: true)
            pair.compare("seed \(seed) empty")
        }

        pair.destroy()
        return pair.mismatches
    }
}

/// The bytes of a value, as 64-bit words, zero padded.
private func treeWords<T>(_ value: T) -> [UInt64] {
    withUnsafeBytes(of: value) { raw in
        var words = [UInt64](repeating: 0, count: (raw.count + 7) / 8)
        words.withUnsafeMutableBytes { $0.copyMemory(from: raw) }
        return words
    }
}

@Suite struct DynamicTreeTests {

    @Test func layoutsAreBox3DsLayouts() {
        #expect(MemoryLayout<Physics3D.b3TreeView>.size == MemoryLayout<CBox3DInternal.b3TreeView>.size)
        #expect(MemoryLayout<Physics3D.b3TreeView>.alignment == MemoryLayout<CBox3DInternal.b3TreeView>.alignment)
        #expect(MemoryLayout<Physics3D.b3TreeView>.offset(of: \.proxies) == MemoryLayout<CBox3DInternal.b3TreeView>.offset(of: \.proxies))
    }

    @Test func emptyTree() {
        var pair = TreePair(capacity: 0)
        pair.compare("empty")
        var random = Random(seed: 7)
        for _ in 0 ..< 40 {
            pair.query(&random)
        }
        pair.rebuild(fullBuild: false)
        pair.rebuild(fullBuild: true)
        pair.refit()
        pair.clearMoved()
        pair.compare("empty after rebuild")
        pair.destroy()
        #expect(pair.mismatches.isEmpty, "\(pair.mismatches)")
    }

    @Test func oneProxy() {
        var pair = TreePair(capacity: 1)
        var random = Random(seed: 11)
        pair.create(TreePair.aabb(&random, scale: 3), 1, 42, markMoved: true)
        pair.compare("one")
        for _ in 0 ..< 40 {
            pair.query(&random)
        }
        pair.rebuild(fullBuild: false)
        pair.compare("one, rebuilt")
        pair.markMoved(pair.live[0], TreePair.grown(&random, Physics3D.b3DynamicTree_GetAABB(pair.ours, pair.live[0])))
        pair.compare("one, moved")
        pair.rebuild(fullBuild: true)
        pair.compare("one, full rebuild")
        pair.destroy(at: 0)
        pair.compare("none")
        pair.destroy()
        #expect(pair.mismatches.isEmpty, "\(pair.mismatches)")
    }

    /// Small trees from small capacities, so the arrays grow.
    @Test(arguments: 0 ..< 8)
    func smallTrees(batch: Int) {
        for i in 0 ..< 50 {
            let seed = UInt64(batch * 50 + i + 1)
            let mismatches = TreePair.run(seed: seed, capacity: Int32(seed % 5), steps: 150, maxProxies: 40)
            #expect(mismatches.isEmpty, "\(mismatches)")
            if mismatches.isEmpty == false {
                return
            }
        }
    }

    /// Larger trees, deeper rebuilds and traversals.
    @Test(arguments: 0 ..< 4)
    func largeTrees(batch: Int) {
        for i in 0 ..< 2 {
            let seed = UInt64(10_000 + batch * 2 + i)
            let mismatches = TreePair.run(seed: seed, capacity: 16, steps: 1_500, maxProxies: 600)
            #expect(mismatches.isEmpty, "\(mismatches)")
        }
    }

    /// Many proxies made at once, then a full rebuild, partial rebuilds
    /// after moves, and queries.
    @Test(arguments: [3 as UInt64, 4, 5])
    func bulkBuild(seed: UInt64) {
        var random = Random(seed: seed)
        var pair = TreePair(capacity: 16)
        for _ in 0 ..< 2_000 {
            pair.create(TreePair.aabb(&random, scale: 3), TreePair.bits(&random), random.next(), markMoved: random.bool())
        }
        pair.compare("bulk")
        pair.rebuild(fullBuild: true)
        pair.compare("bulk, full rebuild")
        for round in 0 ..< 5 {
            for _ in 0 ..< 100 {
                let proxyId = pair.live[random.int(0 ... pair.live.count - 1)]
                pair.markMoved(proxyId, TreePair.grown(&random, Physics3D.b3DynamicTree_GetAABB(pair.ours, proxyId)))
            }
            pair.compare("bulk round \(round), marked")
            pair.refit()
            pair.compare("bulk round \(round), refit")
            pair.rebuild(fullBuild: false)
            pair.compare("bulk round \(round), rebuilt")
            for _ in 0 ..< 50 {
                pair.query(&random)
            }
        }
        pair.destroy()
        #expect(pair.mismatches.isEmpty, "\(pair.mismatches)")
    }

    /// The header's inline helpers.
    @Test func nodeHelpers() {
        let empty = Physics3D.b3MakeEmptyNode()
        #expect(Physics3D.b3IsEmptyNode(empty) && Physics3D.b3IsLeaf(empty) && Physics3D.b3IsNodeMoved(empty) == false)
        #expect(empty.aabb.lowerBound.x == .infinity && empty.aabb.upperBound.z == -.infinity)

        var tree = Physics3D.b3DynamicTree_Create(4)
        #expect(Physics3D.b3NeedsRebuild(tree) == false && Physics3D.b3HasTreeMoved(tree) == false)
        #expect(Physics3D.b3GetRootPair(tree.nodes!) == 0)
        let a = Physics3D.b3CreateTreeProxyInternal(&tree, Physics3D.b3AABB(lowerBound: Physics3D.b3Vec3(x: 0, y: 0, z: 0), upperBound: Physics3D.b3Vec3(x: 1, y: 1, z: 1)), 1, 5, true)
        #expect(Physics3D.b3HasTreeMoved(tree) && Physics3D.b3NeedsRebuild(tree))
        #expect(Physics3D.b3GetProxyId(tree.nodes![0]) == a && Physics3D.b3DynamicTree_GetUserData(tree, a) == 5)
        _ = Physics3D.b3DynamicTree_CreateProxy(&tree, Physics3D.b3AABB(lowerBound: Physics3D.b3Vec3(x: 2, y: 0, z: 0), upperBound: Physics3D.b3Vec3(x: 3, y: 1, z: 1)), 1, 6)
        #expect(Physics3D.b3GetRootPair(tree.nodes!) == 2 && Physics3D.b3GetLeftChild(tree.nodes![0]) == 2)
        #expect(Physics3D.b3DynamicTree_GetHeight(tree) == 1)
        Physics3D.b3DynamicTree_Validate(tree)
        Physics3D.b3DynamicTree_Destroy(&tree)
    }
}
