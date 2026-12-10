//
//  BodyTests.swift
//  Physics3DTests
//
//  body.c's internal functions against Box3D's: b3UpdateInverseInertia and
//  b3UpdateIsotropicInertia against copies of C's statics, and the
//  functions libbox3d exports (b3SyncBodyFlags, b3GetBodySim,
//  b3UpdateBodyMassData, b3ShouldBodiesCollide, ...) run on a hand-built
//  world: bodies in each kind of solver set, with shapes, contacts and
//  joints linked as the world links them. Physics3D runs on one copy of the
//  world, Box3D on another, laid out the same, and the two must end the same
//  bits. The public API, which needs the whole world, is in
//  BodyTests+Integration.swift.
//

import CBox3D
import CBox3DInternal
import Testing
@testable import Physics3D

// MARK: A hand-built world

/// A world with bodies, shapes, contacts and joints, and no broad-phase,
/// islands or constraint graph: what body.c's internal functions read.
/// Box3D gets a deep copy (`clone`): its own bodies, sims, states,
/// shapes, contacts and joints, sharing only the hulls.
struct MockBodyWorld {
    let world: UnsafeMutablePointer<Physics3D.b3World>
    let hulls: [UnsafeMutablePointer<Physics3D.b3BoxHull>]

    init(seed: UInt64) {
        var random = Random(seed: seed)
        world = .allocate(capacity: 1)
        world.initialize(to: Physics3D.b3World())
        world.pointee.worldId = 5
        world.pointee.isotropicInertiaTolerance = [0, 0.01, 0.1, 0.3][random.int(0 ... 3)]

        // Two sleeping sets, 3 and 4
        for setIndex: Int32 in 3 ... 4 {
            var set = Physics3D.b3SolverSet()
            set.setIndex = setIndex
            b3Array_Push(&world.pointee.sleepingSets, set)
        }
        for setIndex: Int32 in 0 ..< 3 {
            b3GetFixedSolverSets(world)[Int(setIndex)].setIndex = setIndex
        }

        var hulls: [UnsafeMutablePointer<Physics3D.b3BoxHull>] = []
        let bodyCount = random.int(6 ... 14)
        let types = [Physics3D.b3_staticBody, Physics3D.b3_kinematicBody, Physics3D.b3_dynamicBody]
        let allFlags: UInt32 = 0xFFF

        for i in 0 ..< bodyCount {
            let type = types[random.int(0 ... 2)]
            let setIndex: Int32 = type == Physics3D.b3_staticBody ? Int32(random.int(0 ... 1)) : [1, 2, 2, 3, 4][random.int(0 ... 4)]
            let set = b3GetSolverSet(world, setIndex)

            var sim = Physics3D.b3BodySim()
            sim.transform = Physics3D.b3WorldTransform(p: random.vec3(-10 ... 10), q: random.quat())
            sim.localCenter = random.vec3(-1 ... 1)
            sim.center = Physics3D.b3TransformWorldPoint(sim.transform, sim.localCenter)
            sim.center0 = sim.center
            sim.rotation0 = sim.transform.q
            sim.flags = UInt32(truncatingIfNeeded: random.next()) & allFlags
            sim.minExtent = random.float(0 ... 2)
            sim.maxExtent = random.vec3(0 ... 2)
            sim.force = random.vec3(-5 ... 5)
            sim.torque = random.vec3(-5 ... 5)
            sim.invMass = random.float(0 ... 2)
            sim.inertia = MockBodyWorld.inertia(&random)
            sim.invInertiaLocal = random.mat3(-1 ... 1)
            sim.invInertiaWorld = random.mat3(-1 ... 1)
            sim.linearDamping = random.float(0 ... 1)
            sim.angularDamping = random.float(0 ... 1)
            sim.gravityScale = random.float(-1 ... 2)
            sim.bodyId = Int32(i)
            b3Array_Push(&set.pointee.bodySims, sim)

            if setIndex == Physics3D.b3_awakeSet {
                var state = Physics3D.b3BodyState()
                state.linearVelocity = random.vec3(-4 ... 4)
                state.angularVelocity = random.vec3(-4 ... 4)
                state.deltaRotation = random.quat()
                state.deltaPosition = random.vec3(-1 ... 1)
                state.flags = UInt32(truncatingIfNeeded: random.next()) & allFlags
                b3Array_Push(&set.pointee.bodyStates, state)
            }

            var body = Physics3D.b3Body()
            body.setIndex = setIndex
            body.localIndex = set.pointee.bodySims.count - 1
            body.headContactKey = Physics3D.B3_NULL_INDEX
            body.headShapeId = Physics3D.B3_NULL_INDEX
            body.headChainId = Physics3D.B3_NULL_INDEX
            body.headJointKey = Physics3D.B3_NULL_INDEX
            body.islandId = Physics3D.B3_NULL_INDEX
            body.islandIndex = Physics3D.B3_NULL_INDEX
            body.bodyMoveIndex = Physics3D.B3_NULL_INDEX
            body.id = Int32(i)
            body.type = type
            body.flags = UInt32(truncatingIfNeeded: random.next()) & allFlags
            body.generation = UInt16(random.int(1 ... 500))
            body.mass = random.float(0 ... 3)
            body.sleepThreshold = 0.05
            b3Array_Push(&world.pointee.bodies, body)

            // Shapes, linked at the head as b3CreateShape links them
            for _ in 0 ..< random.int(0 ... 3) {
                var shape = Physics3D.b3Shape()
                shape.id = world.pointee.shapes.count
                shape.bodyId = Int32(i)
                shape.sensorIndex = Physics3D.B3_NULL_INDEX
                shape.proxyKey = Physics3D.B3_NULL_INDEX
                shape.density = random.int(0 ... 3) == 0 ? 0 : random.float(0.1 ... 5)
                shape.materialCount = 1
                shape.filter = Physics3D.b3DefaultFilter()
                switch random.int(0 ... 2) {
                case 0:
                    shape.type = Physics3D.b3_sphereShape
                    shape.sphere = Physics3D.b3Sphere(center: random.vec3(-1 ... 1), radius: random.float(0.1 ... 1))
                case 1:
                    shape.type = Physics3D.b3_capsuleShape
                    shape.capsule = Physics3D.b3Capsule(center1: random.vec3(-1 ... 1), center2: random.vec3(-1 ... 1), radius: random.float(0.1 ... 1))
                default:
                    let hull = UnsafeMutablePointer<Physics3D.b3BoxHull>.allocate(capacity: 1)
                    hull.initialize(to: Physics3D.b3MakeOffsetBoxHull(random.float(0.1 ... 2), random.float(0.1 ... 2), random.float(0.1 ... 2), random.vec3(-1 ... 1)))
                    hulls.append(hull)
                    shape.type = Physics3D.b3_hullShape
                    shape.hull = UnsafeRawPointer(hull).assumingMemoryBound(to: Physics3D.b3HullData.self)
                }
                let b = world.pointee.bodies.data! + i
                shape.prevShapeId = Physics3D.B3_NULL_INDEX
                shape.nextShapeId = b.pointee.headShapeId
                if b.pointee.headShapeId != Physics3D.B3_NULL_INDEX {
                    world.pointee.shapes.data![Int(b.pointee.headShapeId)].prevShapeId = shape.id
                }
                b.pointee.headShapeId = shape.id
                b.pointee.shapeCount += 1
                b3Array_Push(&world.pointee.shapes, shape)
            }
        }

        // Contacts between bodies, linked at the head of each body's list
        for _ in 0 ..< random.int(0 ... 2 * bodyCount) {
            let a = random.int(0 ... bodyCount - 1)
            var b = random.int(0 ... bodyCount - 1)
            if a == b {
                b = (b + 1) % bodyCount
            }
            var contact = Physics3D.b3Contact()
            contact.contactId = world.pointee.contacts.count
            contact.flags = UInt32(truncatingIfNeeded: random.next())
            contact.encodedBodySimA = Int32(random.int(-5 ... 5))
            contact.encodedBodySimB = Int32(random.int(-5 ... 5))
            contact.islandId = Physics3D.B3_NULL_INDEX
            b3Array_Push(&world.pointee.contacts, contact)
            let c = world.pointee.contacts.data! + Int(contact.contactId)
            for (edgeIndex, bodyIndex) in [(0, a), (1, b)] {
                let body = world.pointee.bodies.data! + bodyIndex
                let key = (contact.contactId << 1) | Int32(edgeIndex)
                c.pointee.edges[edgeIndex].bodyId = Int32(bodyIndex)
                c.pointee.edges[edgeIndex].prevKey = Physics3D.B3_NULL_INDEX
                c.pointee.edges[edgeIndex].nextKey = body.pointee.headContactKey
                let head = body.pointee.headContactKey
                if head != Physics3D.B3_NULL_INDEX {
                    world.pointee.contacts.data![Int(head >> 1)].edges[Int(head & 1)].prevKey = key
                }
                body.pointee.headContactKey = key
                body.pointee.contactCount += 1
            }
        }

        // Joints, linked the same way
        for _ in 0 ..< random.int(0 ... bodyCount) {
            let a = random.int(0 ... bodyCount - 1)
            var b = random.int(0 ... bodyCount - 1)
            if a == b {
                b = (b + 1) % bodyCount
            }
            var joint = Physics3D.b3Joint()
            joint.jointId = world.pointee.joints.count
            joint.collideConnected = random.bool()
            joint.islandId = Physics3D.B3_NULL_INDEX
            b3Array_Push(&world.pointee.joints, joint)
            let j = world.pointee.joints.data! + Int(joint.jointId)
            for (edgeIndex, bodyIndex) in [(0, a), (1, b)] {
                let body = world.pointee.bodies.data! + bodyIndex
                let key = (joint.jointId << 1) | Int32(edgeIndex)
                j.pointee.edges[edgeIndex].bodyId = Int32(bodyIndex)
                j.pointee.edges[edgeIndex].prevKey = Physics3D.B3_NULL_INDEX
                j.pointee.edges[edgeIndex].nextKey = body.pointee.headJointKey
                let head = body.pointee.headJointKey
                if head != Physics3D.B3_NULL_INDEX {
                    world.pointee.joints.data![Int(head >> 1)].edges[Int(head & 1)].prevKey = key
                }
                body.pointee.headJointKey = key
                body.pointee.jointCount += 1
            }
        }

        self.hulls = hulls
    }

    /// A rotational inertia with a determinant no less than zero: symmetric
    /// positive definite, near isotropic, diagonal with a zero, or zero.
    static func inertia(_ random: inout Random) -> Physics3D.b3Matrix3 {
        switch random.int(0 ... 4) {
        case 0:
            return Physics3D.b3Mat3_zero
        case 1:
            let k = random.float(0.1 ... 5)
            let e = random.float(0 ... 0.2) * k
            return Physics3D.b3Matrix3(cx: Physics3D.b3Vec3(x: k, y: 0, z: 0), cy: Physics3D.b3Vec3(x: 0, y: k + e, z: 0), cz: Physics3D.b3Vec3(x: 0, y: 0, z: k - e))
        case 2:
            return Physics3D.b3Matrix3(
                cx: Physics3D.b3Vec3(x: random.float(0.1 ... 5), y: 0, z: 0), cy: Physics3D.b3Vec3(x: 0, y: random.float(0.1 ... 5), z: 0), cz: Physics3D.b3Vec3(x: 0, y: 0, z: 0)
            )
        default:
            // M Mᵀ plus a diagonal
            let m = random.mat3(-2 ... 2)
            let d = random.float(0.1 ... 1)
            var a = Physics3D.b3MulMM(m, Physics3D.b3Transpose(m))
            a.cx.x += d
            a.cy.y += d
            a.cz.z += d
            return a
        }
    }

    /// A deep copy for Box3D: the arrays body.c writes are its own.
    func clone() -> UnsafeMutablePointer<Physics3D.b3World> {
        let copy = UnsafeMutablePointer<Physics3D.b3World>.allocate(capacity: 1)
        copy.initialize(to: world.pointee)
        copy.pointee.bodies = MockBodyWorld.clone(world.pointee.bodies)
        copy.pointee.shapes = MockBodyWorld.clone(world.pointee.shapes)
        copy.pointee.contacts = MockBodyWorld.clone(world.pointee.contacts)
        copy.pointee.joints = MockBodyWorld.clone(world.pointee.joints)
        copy.pointee.sleepingSets = MockBodyWorld.clone(world.pointee.sleepingSets)
        for setIndex in 0 ..< b3GetSolverSetCount(copy) {
            let set = b3GetSolverSet(copy, setIndex)
            set.pointee.bodySims = MockBodyWorld.clone(set.pointee.bodySims)
            set.pointee.bodyStates = MockBodyWorld.clone(set.pointee.bodyStates)
        }
        return copy
    }

    static func clone<T>(_ a: Physics3D.b3Array<T>) -> Physics3D.b3Array<T> {
        var c = Physics3D.b3Array<T>()
        c.count = a.count
        c.capacity = a.capacity
        if let data = a.data, a.capacity > 0 {
            let copy = Physics3D.b3Alloc(Int(a.capacity) * MemoryLayout<T>.stride)!.bindMemory(to: T.self, capacity: Int(a.capacity))
            copy.update(from: data, count: Int(a.count))
            c.data = copy
        }
        return c
    }

    static func destroy(_ world: UnsafeMutablePointer<Physics3D.b3World>) {
        for setIndex in 0 ..< b3GetSolverSetCount(world) {
            let set = b3GetSolverSet(world, setIndex)
            b3Array_Destroy(&set.pointee.bodySims)
            b3Array_Destroy(&set.pointee.bodyStates)
        }
        b3Array_Destroy(&world.pointee.sleepingSets)
        b3Array_Destroy(&world.pointee.bodies)
        b3Array_Destroy(&world.pointee.shapes)
        b3Array_Destroy(&world.pointee.contacts)
        b3Array_Destroy(&world.pointee.joints)
        world.deinitialize(count: 1)
        world.deallocate()
    }

    func destroy() {
        MockBodyWorld.destroy(world)
        for hull in hulls {
            hull.deallocate()
        }
    }

    /// The bytes of everything body.c may write: bodies, sims, states,
    /// shapes, contacts, joints and the stack's counters.
    static func snapshot(_ world: UnsafeMutablePointer<Physics3D.b3World>) -> [UInt8] {
        func arrayBytes<T>(_ a: Physics3D.b3Array<T>) -> [UInt8] {
            guard let data = a.data else { return [] }
            return Array(UnsafeRawBufferPointer(start: data, count: Int(a.count) * MemoryLayout<T>.stride))
        }
        var result: [UInt8] = []
        result += arrayBytes(world.pointee.bodies)
        result += arrayBytes(world.pointee.shapes)
        result += arrayBytes(world.pointee.contacts)
        result += arrayBytes(world.pointee.joints)
        for setIndex in 0 ..< b3GetSolverSetCount(world) {
            let set = b3GetSolverSet(world, setIndex)
            result += arrayBytes(set.pointee.bodySims)
            result += arrayBytes(set.pointee.bodyStates)
        }
        result += bytes(world.pointee.stack.index) + bytes(world.pointee.stack.allocation)
        result += bytes(world.pointee.stack.maxAllocation) + bytes(world.pointee.stack.entryCount)
        return result
    }

    static func body(_ world: UnsafeMutablePointer<Physics3D.b3World>, _ index: Int32) -> UnsafeMutablePointer<Physics3D.b3Body> {
        world.pointee.bodies.data! + Int(index)
    }
}

/// Runs `ours` on the Physics3D world and `theirs` on Box3D's copy, then
/// expects the same bits in both.
func expectSameMockWorld(
    _ seed: UInt64, _ label: String, _ mock: MockBodyWorld, _ theirs: UnsafeMutablePointer<Physics3D.b3World>,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    let a = MockBodyWorld.snapshot(mock.world)
    let b = MockBodyWorld.snapshot(theirs)
    #expect(a.count == b.count, "seed \(seed) \(label): sizes", sourceLocation: sourceLocation)
    if a != b {
        let first = zip(a, b).enumerated().first { $0.element.0 != $0.element.1 }?.offset ?? -1
        Issue.record("seed \(seed) \(label): differs from Box3D's at byte \(first)", sourceLocation: sourceLocation)
    }
}

// MARK: Tests

extension WorldSuites {

@Suite struct BodyTests {

    @Test func worldIsBox3DsSize() {
        #expect(MemoryLayout<Physics3D.b3World>.size <= Int(b3x_WorldByteCount()))
        #expect(MemoryLayout<Physics3D.b3World>.stride == Int(b3x_WorldByteCount()))
    }

    @Test func updateInverseInertiaIsBox3Ds() {
        var random = Random(seed: 91)
        for i in 0 ..< 4000 {
            var sim = Physics3D.b3BodySim()
            sim.transform = Physics3D.b3WorldTransform(p: random.vec3(-10 ... 10), q: random.quat())
            sim.flags = random.int(0 ... 3) == 0 ? Physics3D.b3_fixedRotation : UInt32(truncatingIfNeeded: random.next()) & 0xFFE
            sim.inertia = MockBodyWorld.inertia(&random)
            sim.invInertiaLocal = random.mat3(-1 ... 1)
            sim.invInertiaWorld = random.mat3(-1 ... 1)
            var theirs = sim

            Physics3D.b3UpdateInverseInertia(&sim)
            withUnsafeMutablePointer(to: &theirs) { b3x_UpdateInverseInertia($0) }
            #expect(sameWords(sim, theirs), "case \(i)")
        }
    }

    @Test func updateIsotropicInertiaIsBox3Ds() {
        for seed: UInt64 in 1 ... 60 {
            let mock = MockBodyWorld(seed: seed)
            let theirs = mock.clone()
            var random = Random(seed: seed &* 7)
            for i in 0 ..< mock.world.pointee.bodies.count {
                let ours = MockBodyWorld.body(mock.world, i)
                let simOurs = b3GetBodySim(mock.world, ours)
                let inertia = MockBodyWorld.inertia(&random)
                simOurs.pointee.inertia = inertia
                let body = MockBodyWorld.body(theirs, i)
                let simTheirs = b3x_GetBodySim(theirs, body)!.assumingMemoryBound(to: Physics3D.b3BodySim.self)
                simTheirs.pointee.inertia = inertia

                Physics3D.b3UpdateIsotropicInertia(mock.world, ours, simOurs)
                b3x_UpdateIsotropicInertia(theirs, body, simTheirs)
            }
            expectSameMockWorld(seed, "isotropic inertia", mock, theirs)
            MockBodyWorld.destroy(theirs)
            mock.destroy()
        }
    }

    @Test func syncBodyFlagsIsBox3Ds() {
        for seed: UInt64 in 1 ... 60 {
            let mock = MockBodyWorld(seed: seed)
            let theirs = mock.clone()
            var random = Random(seed: seed &* 11)
            for i in 0 ..< mock.world.pointee.bodies.count {
                let flags = UInt32(truncatingIfNeeded: random.next()) & 0xFFF
                MockBodyWorld.body(mock.world, i).pointee.flags = flags
                MockBodyWorld.body(theirs, i).pointee.flags = flags
                Physics3D.b3SyncBodyFlags(mock.world, MockBodyWorld.body(mock.world, i))
                b3x_SyncBodyFlags(theirs, MockBodyWorld.body(theirs, i))
            }
            expectSameMockWorld(seed, "sync flags", mock, theirs)
            MockBodyWorld.destroy(theirs)
            mock.destroy()
        }
    }

    /// The lookups: Physics3D's run on Box3D's copy must find the sims and
    /// states Box3D finds there.
    @Test func lookupsAreBox3Ds() {
        for seed: UInt64 in 1 ... 60 {
            let mock = MockBodyWorld(seed: seed)
            let theirs = mock.clone()
            for i in 0 ..< theirs.pointee.bodies.count {
                let body = MockBodyWorld.body(theirs, i)
                #expect(UnsafeMutableRawPointer(Physics3D.b3GetBodySim(theirs, body)) == b3x_GetBodySim(theirs, body), "seed \(seed) body \(i)")
                #expect(Physics3D.b3GetBodyState(theirs, body).map { UnsafeMutableRawPointer($0) } == b3x_GetBodyState(theirs, body), "seed \(seed) body \(i)")
                #expect(bytes(Physics3D.b3MakeBodyId(theirs, i)) == bytes(b3x_MakeBodyId(theirs, i)), "seed \(seed) body \(i)")
                #expect(bytes(Physics3D.b3GetBodyTransform(theirs, i)) == bytes(b3x_GetBodyTransform(theirs, i)), "seed \(seed) body \(i)")
                #expect(bytes(Physics3D.b3GetBodyTransformQuick(theirs, body)) == bytes(b3x_GetBodyTransformQuick(theirs, body)), "seed \(seed) body \(i)")
                #expect(Physics3D.b3IsBodyAwake(theirs, body) == b3x_IsBodyAwake(theirs, body), "seed \(seed) body \(i)")
                // Only a sleeping body wakes, through b3WakeSolverSet, which needs the whole world.
                if body.pointee.setIndex < Physics3D.b3_firstSleepingSet {
                    #expect(Physics3D.b3WakeBody(theirs, body) == false)
                    #expect(b3x_WakeBody(theirs, body) == false)
                    #expect(Physics3D.b3WakeBodyWithLock(theirs, body) == false)
                    #expect(b3x_WakeBodyWithLock(theirs, body) == false)
                }
            }
            #expect(theirs.pointee.locked == false)
            MockBodyWorld.destroy(theirs)
            mock.destroy()
        }
    }

    @Test func refreshBodyContactIndicesIsBox3Ds() {
        for seed: UInt64 in 1 ... 60 {
            let mock = MockBodyWorld(seed: seed)
            let theirs = mock.clone()
            for i in 0 ..< mock.world.pointee.bodies.count {
                Physics3D.b3RefreshBodyContactIndices(mock.world, MockBodyWorld.body(mock.world, i))
                b3x_RefreshBodyContactIndices(theirs, MockBodyWorld.body(theirs, i))
                expectSameMockWorld(seed, "contact indices \(i)", mock, theirs)
            }
            MockBodyWorld.destroy(theirs)
            mock.destroy()
        }
    }

    @Test func shouldBodiesCollideIsBox3Ds() {
        for seed: UInt64 in 1 ... 60 {
            let mock = MockBodyWorld(seed: seed)
            let theirs = mock.clone()
            let count = mock.world.pointee.bodies.count
            for i in 0 ..< count {
                for j in 0 ..< count where i != j {
                    let ours = Physics3D.b3ShouldBodiesCollide(mock.world, MockBodyWorld.body(mock.world, i), MockBodyWorld.body(mock.world, j))
                    let box3d = b3x_ShouldBodiesCollide(theirs, MockBodyWorld.body(theirs, i), MockBodyWorld.body(theirs, j))
                    #expect(ours == box3d, "seed \(seed) bodies \(i) \(j)")
                }
            }
            MockBodyWorld.destroy(theirs)
            mock.destroy()
        }
    }

    /// Mass from sphere, capsule and box hull shapes, some without density,
    /// on static, kinematic and dynamic bodies in each kind of set, then the
    /// center, the velocity, the extents, the contacts' flags and the
    /// gyroscopic flag.
    @Test func updateBodyMassDataIsBox3Ds() {
        for seed: UInt64 in 1 ... 120 {
            let mock = MockBodyWorld(seed: seed)
            let theirs = mock.clone()
            for i in 0 ..< mock.world.pointee.bodies.count {
                Physics3D.b3UpdateBodyMassData(mock.world, MockBodyWorld.body(mock.world, i))
                b3x_UpdateBodyMassData(theirs, MockBodyWorld.body(theirs, i))
                expectSameMockWorld(seed, "mass data \(i)", mock, theirs)
            }
            MockBodyWorld.destroy(theirs)
            mock.destroy()
        }
    }
}
}
