//
//  IslandTests.swift
//  Physics3DTests
//
//  island.c and solver_set.c against Box3D's, on twin worlds (see
//  Oracle+Islands.swift): a seeded scene stepped by Box3D's library and a
//  copy of it in Physics3D's memory, then the same seeded run of island and
//  solver set operations applied to each, C's functions to the one and
//  Physics3D's to the other, the worlds compared after every operation.
//  The union-find helpers are island.c statics, private here: the splits
//  test them.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

extension WorldSuites {

@Suite struct IslandTests {

    /// Islands of the awake set, by id, in the set's order.
    private static func awakeIslands(_ world: P3World) -> [Int32] {
        let set = Physics3D.b3GetSolverSet(world, Physics3D.b3_awakeSet)
        return (0 ..< Int(set.pointee.islandSims.count)).map { set.pointee.islandSims.data![$0].islandId }
    }

    /// Sleeping sets in use, by index.
    private static func sleepingSets(_ world: P3World) -> [Int32] {
        (0 ..< Int(world.pointee.sleepingSets.count)).compactMap {
            let set = world.pointee.sleepingSets.data! + $0
            return set.pointee.setIndex == Physics3D.B3_NULL_INDEX ? nil : set.pointee.setIndex
        }
    }

    /// Every awake island put to sleep in turn (b3TrySleepIsland, which
    /// leaves islands with pending splits awake), then every sleeping set
    /// woken (b3WakeSolverSet, which destroys the set: b3DestroySolverSet),
    /// then all put to sleep again.
    @Test(arguments: 1 ... 16 as ClosedRange<UInt64>)
    func sleepAndWakeAreBox3Ds(seed: UInt64) {
        var random = Random(seed: seed &* 7919)
        let twin = TwinWorld(makeIslandScene(seed: seed, steps: random.int(1 ... 240)))
        defer { twin.destroy() }
        if let d = twin.diff() {
            Issue.record("seed \(seed), cloned: \(d)")
            return
        }

        for round in 0 ..< 2 {
            for islandId in Self.awakeIslands(twin.c) {
                CBox3DInternal.b3x_TrySleepIsland(UnsafeMutableRawPointer(twin.c), islandId)
                Physics3D.b3TrySleepIsland(twin.s, islandId)
                if let d = twin.diff() {
                    Issue.record("seed \(seed), round \(round), sleep island \(islandId): \(d)")
                    return
                }
            }
            if round == 1 {
                break
            }
            var sets = Self.sleepingSets(twin.c)
            for i in sets.indices.reversed() {
                sets.swapAt(i, random.int(0 ... i))
            }
            for setIndex in sets {
                CBox3DInternal.b3x_WakeSolverSet(UnsafeMutableRawPointer(twin.c), setIndex)
                Physics3D.b3WakeSolverSet(twin.s, setIndex)
                if let d = twin.diff() {
                    Issue.record("seed \(seed), wake set \(setIndex): \(d)")
                    return
                }
            }
        }
    }

    /// A seeded run of contact and joint unlinks and relinks, island splits
    /// (b3SplitIsland and b3SplitIslandTask), sleeps, wakes, sleeping set
    /// merges, and body and joint transfers between sets.
    @Test(arguments: 1 ... 24 as ClosedRange<UInt64>)
    func linkUnlinkAndSplitAreBox3Ds(seed: UInt64) {
        var random = Random(seed: seed &* 104_729)
        let twin = TwinWorld(makeIslandScene(seed: seed &+ 1000, steps: random.int(1 ... 200)))
        defer { twin.destroy() }
        if let d = twin.diff() {
            Issue.record("seed \(seed), cloned: \(d)")
            return
        }
        let c = UnsafeMutableRawPointer(twin.c)

        // Contacts and joints this run unlinked, to link again.
        var unlinkedContacts: [Int32] = []
        var unlinkedJoints: [Int32] = []

        let operationCount = random.int(10 ... 120)
        for step in 0 ..< operationCount {
            var what = ""
            var operation = random.int(0 ... 9)
            // Box3D unlinks a contact as it stops touching and leaves the
            // graph; these stay in it, so the world is whole only once they
            // are linked again. Until then, relink instead of sleeping,
            // waking, merging or transferring.
            if operation >= 6 && !unlinkedContacts.isEmpty {
                operation = 2
            } else if operation >= 6 && !unlinkedJoints.isEmpty {
                operation = 4
            }
            switch operation {
            case 0, 1:
                // Unlink a contact in an island.
                let ids = (0 ..< twin.c.pointee.contacts.count).filter {
                    let contact = twin.c.pointee.contacts.data! + Int($0)
                    return contact.pointee.contactId == $0 && contact.pointee.islandId != Physics3D.B3_NULL_INDEX
                }
                guard let id = ids.isEmpty ? nil : ids[random.int(0 ... ids.count - 1)] else { continue }
                let (cc, sc) = twin.contacts(id)
                what = "unlink contact \(id)"
                CBox3DInternal.b3x_UnlinkContact(c, UnsafeMutableRawPointer(cc))
                Physics3D.b3UnlinkContact(twin.s, sc)
                unlinkedContacts.append(id)
            case 2:
                // Link one again, waking a sleeping side.
                guard !unlinkedContacts.isEmpty else { continue }
                let id = unlinkedContacts.remove(at: random.int(0 ... unlinkedContacts.count - 1))
                let (cc, sc) = twin.contacts(id)
                let (ca, _) = twin.bodies(cc.pointee.edges[0].bodyId)
                let (cb, _) = twin.bodies(cc.pointee.edges[1].bodyId)
                // Box3D links contacts only between bodies that are both enabled.
                if ca.pointee.setIndex == Physics3D.b3_disabledSet || cb.pointee.setIndex == Physics3D.b3_disabledSet {
                    continue
                }
                what = "link contact \(id)"
                CBox3DInternal.b3x_LinkContact(c, UnsafeMutableRawPointer(cc))
                Physics3D.b3LinkContact(twin.s, sc)
            case 3:
                // Unlink a joint (or one that has no island: a no-op).
                let ids = (0 ..< twin.c.pointee.joints.count).filter { (twin.c.pointee.joints.data! + Int($0)).pointee.jointId == $0 }
                guard let id = ids.isEmpty ? nil : ids[random.int(0 ... ids.count - 1)] else { continue }
                let (cj, sj) = twin.joints(id)
                let linked = cj.pointee.islandId != Physics3D.B3_NULL_INDEX
                what = "unlink joint \(id)"
                CBox3DInternal.b3x_UnlinkJoint(c, UnsafeMutableRawPointer(cj))
                Physics3D.b3UnlinkJoint(twin.s, sj)
                if linked {
                    unlinkedJoints.append(id)
                }
            case 4:
                guard !unlinkedJoints.isEmpty else { continue }
                let id = unlinkedJoints.remove(at: random.int(0 ... unlinkedJoints.count - 1))
                let (cj, sj) = twin.joints(id)
                if cj.pointee.setIndex <= Physics3D.b3_disabledSet {
                    continue
                }
                what = "link joint \(id)"
                CBox3DInternal.b3x_LinkJoint(c, UnsafeMutableRawPointer(cj))
                Physics3D.b3LinkJoint(twin.s, sj)
            case 5:
                // Split an awake island with removed constraints, directly or as the step's task does.
                let ids = Self.awakeIslands(twin.c).filter { Physics3D.b3Array_Get(twin.c.pointee.islands, $0).pointee.constraintRemoveCount > 0 }
                guard !ids.isEmpty else { continue }
                let id = ids[random.int(0 ... ids.count - 1)]
                if random.bool() {
                    what = "split island \(id)"
                    CBox3DInternal.b3x_SplitIsland(c, id)
                    Physics3D.b3SplitIsland(twin.s, id)
                } else {
                    what = "split island task \(id)"
                    twin.c.pointee.splitIslandId = id
                    twin.s.pointee.splitIslandId = id
                    CBox3DInternal.b3x_SplitIslandTask(c)
                    Physics3D.b3SplitIslandTask(UnsafeMutableRawPointer(twin.s))
                }
            case 6:
                let ids = Self.awakeIslands(twin.c)
                guard !ids.isEmpty else { continue }
                let id = ids[random.int(0 ... ids.count - 1)]
                what = "sleep island \(id)"
                CBox3DInternal.b3x_TrySleepIsland(c, id)
                Physics3D.b3TrySleepIsland(twin.s, id)
            case 7:
                let sets = Self.sleepingSets(twin.c)
                guard !sets.isEmpty else { continue }
                let setIndex = sets[random.int(0 ... sets.count - 1)]
                what = "wake set \(setIndex)"
                CBox3DInternal.b3x_WakeSolverSet(c, setIndex)
                Physics3D.b3WakeSolverSet(twin.s, setIndex)
            case 8:
                // Merge two sleeping sets, as joint creation does.
                let sets = Self.sleepingSets(twin.c)
                guard sets.count >= 2 else { continue }
                let a = random.int(0 ... sets.count - 1)
                var b = random.int(0 ... sets.count - 2)
                if b >= a {
                    b += 1
                }
                what = "merge sets \(sets[a]), \(sets[b])"
                CBox3DInternal.b3x_MergeSolverSets(c, sets[a], sets[b])
                Physics3D.b3MergeSolverSets(twin.s, sets[a], sets[b])
            default:
                // Move a body without contacts, or a joint, between the
                // awake and disabled sets, as disabling and enabling do.
                if random.bool() {
                    let ids = (0 ..< twin.c.pointee.bodies.count).filter {
                        let body = twin.c.pointee.bodies.data! + Int($0)
                        return body.pointee.id == $0 && body.pointee.headContactKey == Physics3D.B3_NULL_INDEX
                            && (body.pointee.setIndex == Physics3D.b3_awakeSet || body.pointee.setIndex == Physics3D.b3_disabledSet)
                            && body.pointee.islandId == Physics3D.B3_NULL_INDEX && body.pointee.headJointKey == Physics3D.B3_NULL_INDEX
                    }
                    guard !ids.isEmpty else { continue }
                    let id = ids[random.int(0 ... ids.count - 1)]
                    let (cb, sb) = twin.bodies(id)
                    let source = cb.pointee.setIndex
                    let target = source == Physics3D.b3_awakeSet ? Physics3D.b3_disabledSet : Physics3D.b3_awakeSet
                    let (cs, ss) = twin.sets(source)
                    let (ct, st) = twin.sets(target)
                    what = "transfer body \(id) from set \(source) to \(target)"
                    CBox3DInternal.b3x_TransferBody(c, UnsafeMutableRawPointer(ct), UnsafeMutableRawPointer(cs), UnsafeMutableRawPointer(cb))
                    Physics3D.b3TransferBody(twin.s, st, ss, sb)
                } else {
                    let ids = (0 ..< twin.c.pointee.joints.count).filter {
                        let joint = twin.c.pointee.joints.data! + Int($0)
                        return joint.pointee.jointId == $0 && (joint.pointee.setIndex == Physics3D.b3_awakeSet || joint.pointee.setIndex == Physics3D.b3_disabledSet)
                    }
                    guard !ids.isEmpty else { continue }
                    let id = ids[random.int(0 ... ids.count - 1)]
                    let (cj, sj) = twin.joints(id)
                    let source = cj.pointee.setIndex
                    let target = source == Physics3D.b3_awakeSet ? Physics3D.b3_disabledSet : Physics3D.b3_awakeSet
                    let (cs, ss) = twin.sets(source)
                    let (ct, st) = twin.sets(target)
                    what = "transfer joint \(id) from set \(source) to \(target)"
                    CBox3DInternal.b3x_TransferJoint(c, UnsafeMutableRawPointer(ct), UnsafeMutableRawPointer(cs), UnsafeMutableRawPointer(cj))
                    Physics3D.b3TransferJoint(twin.s, st, ss, sj)
                    // Disabling and enabling unlink and link the joint, as here.
                    if let d = twin.diff() {
                        Issue.record("seed \(seed), step \(step), \(what): \(d)")
                        return
                    }
                    if target == Physics3D.b3_disabledSet {
                        what += ", unlink"
                        CBox3DInternal.b3x_UnlinkJoint(c, UnsafeMutableRawPointer(cj))
                        Physics3D.b3UnlinkJoint(twin.s, sj)
                    } else {
                        what += ", link"
                        CBox3DInternal.b3x_LinkJoint(c, UnsafeMutableRawPointer(cj))
                        Physics3D.b3LinkJoint(twin.s, sj)
                    }
                }
            }
            if let d = twin.diff() {
                Issue.record("seed \(seed), step \(step), \(what): \(d)")
                return
            }
        }
    }

    /// Islands created and destroyed in a seeded order: ids, the awake set's
    /// island sims and their local indices.
    @Test(arguments: 1 ... 8 as ClosedRange<UInt64>)
    func createAndDestroyIslandAreBox3Ds(seed: UInt64) {
        var random = Random(seed: seed &* 31)
        let twin = TwinWorld(makeIslandScene(seed: seed, steps: 0))
        defer { twin.destroy() }
        var created: [Int32] = []
        for step in 0 ..< random.int(1 ... 200) {
            var what = ""
            if created.isEmpty || random.int(0 ... 2) != 0 {
                let ci = CBox3DInternal.b3x_CreateIsland(UnsafeMutableRawPointer(twin.c), Physics3D.b3_awakeSet)!
                    .assumingMemoryBound(to: Physics3D.b3Island.self)
                let si = Physics3D.b3CreateIsland(twin.s, Physics3D.b3_awakeSet)
                #expect(ci.pointee.islandId == si.pointee.islandId)
                created.append(si.pointee.islandId)
                what = "create \(si.pointee.islandId)"
            } else {
                let id = created.remove(at: random.int(0 ... created.count - 1))
                CBox3DInternal.b3x_DestroyIsland(UnsafeMutableRawPointer(twin.c), id)
                Physics3D.b3DestroyIsland(twin.s, id)
                what = "destroy \(id)"
            }
            if let d = twin.diff() {
                Issue.record("seed \(seed), step \(step), \(what): \(d)")
                return
            }
        }
        for id in created {
            CBox3DInternal.b3x_DestroyIsland(UnsafeMutableRawPointer(twin.c), id)
            Physics3D.b3DestroyIsland(twin.s, id)
        }
        #expect(twin.diff() == nil)
    }
}

}
