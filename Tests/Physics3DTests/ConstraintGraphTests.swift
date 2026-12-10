//
//  ConstraintGraphTests.swift
//  Physics3DTests
//
//  constraint_graph.c against Box3D's, on its own: two small worlds that
//  hold only bodies, contacts and joints, built the same from a seed, one
//  colored by Box3D's library and one by Physics3D, through a seeded run
//  of adds and removes. After each the graphs are compared (bit sets,
//  joint sims, convex and scalar contact arrays), and the contacts' and
//  joints' color and local indices with them.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

@Suite struct ConstraintGraphTests {

    /// A world of zeroes, in Physics3D's memory.
    private static func emptyWorld() -> P3World {
        let world = P3World.allocate(capacity: 1)
        UnsafeMutableRawPointer(world).initializeMemory(as: UInt8.self, repeating: 0, count: MemoryLayout<Physics3D.b3World>.stride)
        return world
    }

    private static func freeWorld(_ world: P3World) {
        Physics3D.b3Array_Destroy(&world.pointee.bodies)
        Physics3D.b3Array_Destroy(&world.pointee.contacts)
        Physics3D.b3Array_Destroy(&world.pointee.joints)
        world.deallocate()
    }

    private static func graph(_ world: P3World) -> UnsafeMutablePointer<Physics3D.b3ConstraintGraph> {
        Physics3D.b3Address(of: &world.pointee.constraintGraph)
    }

    private static func diff(_ c: P3World, _ s: P3World) -> String? {
        if let d = diffGraph(graph(c), graph(s)) { return d }
        if let d = diffArray("contacts", c.pointee.contacts, s.pointee.contacts) { return d }
        if let d = diffArray("joints", c.pointee.joints, s.pointee.joints) { return d }
        return nil
    }

    @Test(arguments: 1 ... 60 as ClosedRange<UInt64>)
    func graphColoringIsBox3Ds(seed: UInt64) {
        var random = Random(seed: seed &* 0x9E37_79B9)
        let c = Self.emptyWorld()
        let s = Self.emptyWorld()

        // Bodies: some static, some kinematic, mostly dynamic. Body 0 is a
        // dynamic hub that many constraints touch, to fill the colors and
        // reach the overflow.
        let bodyCount = random.int(2 ... 400)
        for i in 0 ..< bodyCount {
            var body = Physics3D.b3Body()
            let roll = random.int(0 ... 9)
            body.type = i == 0 || roll >= 3 ? Physics3D.b3_dynamicBody : roll == 0 ? Physics3D.b3_kinematicBody : Physics3D.b3_staticBody
            body.setIndex = body.type == Physics3D.b3_staticBody ? Physics3D.b3_staticSet : Physics3D.b3_awakeSet
            body.localIndex = random.int32(0 ... 1000)
            body.id = Int32(i)
            Physics3D.b3Array_Push(&c.pointee.bodies, body)
            Physics3D.b3Array_Push(&s.pointee.bodies, body)
        }

        func pair() -> (Int32, Int32) {
            while true {
                let a = random.int(0 ... 4) == 0 ? 0 : random.int(0 ... bodyCount - 1)
                let b = random.int(0 ... bodyCount - 1)
                if a == b {
                    continue
                }
                let typeA = c.pointee.bodies[a].type
                let typeB = c.pointee.bodies[b].type
                if typeA == Physics3D.b3_dynamicBody || typeB == Physics3D.b3_dynamicBody {
                    return random.bool() ? (Int32(a), Int32(b)) : (Int32(b), Int32(a))
                }
            }
        }

        let contactCount = random.int(0 ... 800)
        for i in 0 ..< contactCount {
            let (a, b) = pair()
            var contact = Physics3D.b3Contact()
            contact.setIndex = Physics3D.b3_awakeSet
            contact.colorIndex = Physics3D.B3_NULL_INDEX
            contact.localIndex = Physics3D.B3_NULL_INDEX
            contact.edges[0].bodyId = a
            contact.edges[1].bodyId = b
            contact.contactId = Int32(i)
            contact.flags = Physics3D.b3_contactTouchingFlag | Physics3D.b3_simTouchingFlag
            if random.int(0 ... 3) == 0 {
                contact.flags |= Physics3D.b3_simMeshContact
            }
            contact.manifoldCount = random.int32(1 ... Int(Physics3D.B3_MAX_MANIFOLDS))
            Physics3D.b3Array_Push(&c.pointee.contacts, contact)
            Physics3D.b3Array_Push(&s.pointee.contacts, contact)
        }

        let jointCount = random.int(0 ... 300)
        for i in 0 ..< jointCount {
            let (a, b) = pair()
            var joint = Physics3D.b3Joint()
            joint.setIndex = Physics3D.b3_awakeSet
            joint.colorIndex = Physics3D.B3_NULL_INDEX
            joint.localIndex = Physics3D.B3_NULL_INDEX
            joint.edges[0].bodyId = a
            joint.edges[1].bodyId = b
            joint.jointId = Int32(i)
            Physics3D.b3Array_Push(&c.pointee.joints, joint)
            Physics3D.b3Array_Push(&s.pointee.joints, joint)
        }

        // A capacity at or below the body count, so the bit sets grow.
        let capacity = random.int32(0 ... bodyCount)
        CBox3DInternal.b3x_CreateGraph(UnsafeMutableRawPointer(Self.graph(c)), capacity)
        Physics3D.b3CreateGraph(&s.pointee.constraintGraph, capacity)
        defer {
            CBox3DInternal.b3x_DestroyGraph(UnsafeMutableRawPointer(Self.graph(c)))
            Physics3D.b3DestroyGraph(&s.pointee.constraintGraph)
            Self.freeWorld(c)
            Self.freeWorld(s)
        }

        if let d = Self.diff(c, s) {
            Issue.record("seed \(seed), created: \(d)")
            return
        }

        let operationCount = random.int(0 ... 3000)
        for step in 0 ..< operationCount {
            let operation = random.int(0 ... 4)
            var what = ""
            if operation <= 1, contactCount > 0 {
                let id = random.int32(0 ... contactCount - 1)
                let cc = Physics3D.b3Array_Get(c.pointee.contacts, id)
                let sc = Physics3D.b3Array_Get(s.pointee.contacts, id)
                if cc.pointee.colorIndex == Physics3D.B3_NULL_INDEX {
                    what = "add contact \(id)"
                    CBox3DInternal.b3x_AddContactToGraph(UnsafeMutableRawPointer(c), UnsafeMutableRawPointer(cc))
                    Physics3D.b3AddContactToGraph(s, sc)
                } else {
                    what = "remove contact \(id)"
                    let mesh = cc.pointee.flags & Physics3D.b3_simMeshContact != 0
                    CBox3DInternal.b3x_RemoveContactFromGraph(
                        UnsafeMutableRawPointer(c), cc.pointee.edges[0].bodyId, cc.pointee.edges[1].bodyId, cc.pointee.colorIndex,
                        cc.pointee.localIndex, mesh)
                    Physics3D.b3RemoveContactFromGraph(
                        s, sc.pointee.edges[0].bodyId, sc.pointee.edges[1].bodyId, sc.pointee.colorIndex, sc.pointee.localIndex, mesh)
                    cc.pointee.colorIndex = Physics3D.B3_NULL_INDEX
                    sc.pointee.colorIndex = Physics3D.B3_NULL_INDEX
                }
            } else if operation >= 2, jointCount > 0 {
                let id = random.int32(0 ... jointCount - 1)
                let cj = Physics3D.b3Array_Get(c.pointee.joints, id)
                let sj = Physics3D.b3Array_Get(s.pointee.joints, id)
                if cj.pointee.colorIndex == Physics3D.B3_NULL_INDEX {
                    what = "create joint \(id)"
                    let cs = CBox3DInternal.b3x_CreateJointInGraph(UnsafeMutableRawPointer(c), UnsafeMutableRawPointer(cj))!
                        .assumingMemoryBound(to: Physics3D.b3JointSim.self)
                    let ss = Physics3D.b3CreateJointInGraph(s, sj)
                    for sim in [cs, ss] {
                        sim.pointee.jointId = id
                        sim.pointee.bodyIdA = cj.pointee.edges[0].bodyId
                        sim.pointee.bodyIdB = cj.pointee.edges[1].bodyId
                        sim.pointee.constraintHertz = Float(id)
                    }
                } else if operation == 4 {
                    // Move the joint's sim out of the graph and back in.
                    what = "re-add joint \(id)"
                    let cs = Physics3D.b3Array_Get((graphColors(c) + Int(cj.pointee.colorIndex)).pointee.jointSims, cj.pointee.localIndex)
                    let ss = Physics3D.b3Array_Get((graphColors(s) + Int(sj.pointee.colorIndex)).pointee.jointSims, sj.pointee.localIndex)
                    let cCopy = UnsafeMutablePointer<Physics3D.b3JointSim>.allocate(capacity: 1)
                    let sCopy = UnsafeMutablePointer<Physics3D.b3JointSim>.allocate(capacity: 1)
                    defer {
                        cCopy.deallocate()
                        sCopy.deallocate()
                    }
                    UnsafeMutableRawPointer(cCopy).copyMemory(from: cs, byteCount: MemoryLayout<Physics3D.b3JointSim>.stride)
                    UnsafeMutableRawPointer(sCopy).copyMemory(from: ss, byteCount: MemoryLayout<Physics3D.b3JointSim>.stride)
                    CBox3DInternal.b3x_RemoveJointFromGraph(
                        UnsafeMutableRawPointer(c), cj.pointee.edges[0].bodyId, cj.pointee.edges[1].bodyId, cj.pointee.colorIndex, cj.pointee.localIndex)
                    Physics3D.b3RemoveJointFromGraph(s, sj.pointee.edges[0].bodyId, sj.pointee.edges[1].bodyId, sj.pointee.colorIndex, sj.pointee.localIndex)
                    CBox3DInternal.b3x_AddJointToGraph(UnsafeMutableRawPointer(c), UnsafeMutableRawPointer(cCopy), UnsafeMutableRawPointer(cj))
                    Physics3D.b3AddJointToGraph(s, sCopy, sj)
                } else {
                    what = "remove joint \(id)"
                    CBox3DInternal.b3x_RemoveJointFromGraph(
                        UnsafeMutableRawPointer(c), cj.pointee.edges[0].bodyId, cj.pointee.edges[1].bodyId, cj.pointee.colorIndex, cj.pointee.localIndex)
                    Physics3D.b3RemoveJointFromGraph(s, sj.pointee.edges[0].bodyId, sj.pointee.edges[1].bodyId, sj.pointee.colorIndex, sj.pointee.localIndex)
                    cj.pointee.colorIndex = Physics3D.B3_NULL_INDEX
                    sj.pointee.colorIndex = Physics3D.B3_NULL_INDEX
                }
            }

            if let d = Self.diff(c, s) {
                Issue.record("seed \(seed), step \(step), \(what): \(d)")
                return
            }
        }
    }

    /// A graph's colors have bit sets of the capacity Box3D gives them,
    /// cleared, and the overflow color has none; destroying frees them.
    @Test func createdGraphIsBox3Ds() {
        for capacity in [Int32(0), 1, 8, 9, 63, 64, 65, 1000] {
            let c = Self.emptyWorld()
            let s = Self.emptyWorld()
            CBox3DInternal.b3x_CreateGraph(UnsafeMutableRawPointer(Self.graph(c)), capacity)
            Physics3D.b3CreateGraph(&s.pointee.constraintGraph, capacity)
            #expect(diffGraph(Self.graph(c), Self.graph(s)) == nil, "capacity \(capacity)")
            #expect(graphColors(s)[Int(Physics3D.B3_OVERFLOW_INDEX)].bodySet.bits == nil)
            CBox3DInternal.b3x_DestroyGraph(UnsafeMutableRawPointer(Self.graph(c)))
            Physics3D.b3DestroyGraph(&s.pointee.constraintGraph)
            for i in 0 ..< Int(Physics3D.B3_GRAPH_COLOR_COUNT) {
                #expect(graphColors(s)[i].bodySet.bits == nil && graphColors(s)[i].jointSims.data == nil)
            }
            Self.freeWorld(c)
            Self.freeWorld(s)
        }
    }
}
