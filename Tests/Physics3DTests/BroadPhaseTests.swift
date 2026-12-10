//
//  BroadPhaseTests.swift
//  Physics3DTests
//
//  broad_phase.c's proxies against Box3D's, bit for bit: b3CreateBroadPhase,
//  b3BroadPhase_CreateProxy, b3BroadPhase_MoveProxy, b3BroadPhase_DestroyProxy,
//  b3BroadPhase_TestOverlap, b3BroadPhase_GetShapeIndex and
//  b3DestroyBroadPhase over seeded random proxies of the three body types,
//  the three trees compared node by node after every step. The pair search
//  (b3BeginPairs, b3StageSelfPairs, b3EndPairs) calls body.c's and
//  physics_world.c's functions: it is in Contact+Integration.swift.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

extension WorldSuites {

    @Suite struct BroadPhaseTests {

        static func trees(_ world: UnsafeMutablePointer<Physics3D.b3World>) -> [Physics3D.b3DynamicTree] {
            (0 ..< 3).map { world.pointee.broadPhase.trees[$0] }
        }

        @Test func createdBroadPhaseIsBox3Ds() {
            let ours = SwiftContactWorld(1)
            let theirs = CContactWorld(1)
            var diff = ContactWorldDiff()
            for (i, (a, b)) in zip(Self.trees(ours.world), Self.trees(theirs.world)).enumerated() {
                diff.compareTree("tree \(i)", a, b)
            }
            let a = ours.world.pointee.broadPhase
            let b = theirs.world.pointee.broadPhase
            diff.expect(a.pairSet.capacity == b.pairSet.capacity && a.pairSet.count == b.pairSet.count, "pair set")
            diff.expect(a.movedSiblings == nil && a.crossContext == nil, "scratch pointers")
            #expect(diff.mismatches.isEmpty, "\(diff.mismatches)")
        }

        @Test func proxiesAreBox3Ds() {
            for seed in 0 ..< UInt64(60) {
                var r = Random(seed: 77 &+ seed)
                let ours = SwiftContactWorld(2)
                let theirs = CContactWorld(2)
                var diff = ContactWorldDiff()
                var keys: [Int32] = []
                var shapeIndices: [Int32: Int32] = [:]

                func randomBox() -> Physics3D.b3AABB {
                    let c = r.vec3(-20 ... 20)
                    let h = r.vec3(0.05 ... 3)
                    return Physics3D.b3AABB(lowerBound: Physics3D.b3Sub(c, h), upperBound: Physics3D.b3Add(c, h))
                }

                let steps = r.int(20 ... 300)
                for step in 0 ..< steps {
                    let op = keys.isEmpty ? 0 : r.int(0 ... 9)
                    if op < 5 {
                        let type = Int32(r.int(0 ... 2))
                        let box = randomBox()
                        let category = r.bool() ? UInt64.max : r.next()
                        let shapeIndex = Int32(r.int(0 ... 100_000))
                        let force = r.bool()
                        let key = ours.createProxy(type, box, category, shapeIndex, force)
                        let cKey = theirs.createProxy(type, box, category, shapeIndex, force)
                        diff.expect(key == cKey, "step \(step): key \(key), C's \(cKey)")
                        keys.append(key)
                        shapeIndices[key] = shapeIndex
                    } else if op < 8 {
                        let key = keys[r.int(0 ... keys.count - 1)]
                        let box = randomBox()
                        ours.moveProxy(key, box)
                        theirs.moveProxy(key, box)
                    } else {
                        let index = r.int(0 ... keys.count - 1)
                        let key = keys.remove(at: index)
                        ours.destroyProxy(key)
                        theirs.destroyProxy(key)
                        shapeIndices[key] = nil
                    }

                    for (i, (a, b)) in zip(Self.trees(ours.world), Self.trees(theirs.world)).enumerated() {
                        diff.compareTree("seed \(seed) step \(step) tree \(i)", a, b)
                    }

                    if let a = keys.randomElement(using: &r), let b = keys.randomElement(using: &r) {
                        let overlap = ours.testOverlap(a, b)
                        let cOverlap = theirs.testOverlap(a, b)
                        diff.expect(overlap == cOverlap, "step \(step): overlap \(a) \(b) \(overlap), C's \(cOverlap)")
                        let index = ours.shapeIndex(a)
                        diff.expect(index == theirs.shapeIndex(a) && index == shapeIndices[a], "step \(step): shape index of \(a)")
                    }
                    if diff.mismatches.isEmpty == false {
                        break
                    }
                }

                Physics3D.b3ValidateBroadPhase(ours.world.pointee.broadPhase)
                #expect(diff.mismatches.isEmpty, "seed \(seed): \(diff.mismatches)")
                if diff.mismatches.isEmpty == false {
                    return
                }
            }
        }
    }
}
