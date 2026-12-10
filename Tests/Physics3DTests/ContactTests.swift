//
//  ContactTests.swift
//  Physics3DTests
//
//  contact.c's b3CreateContact, b3UpdateContact (and with it every manifold
//  function of the registers, mesh_contact.c's b3ComputeMeshManifolds and
//  b3RefreshCache) and b3DestroyContact against Box3D's, bit for bit: the
//  same seeded scenes in a small world on each side (Oracle+Contact.swift),
//  their contacts created, updated over moving poses and destroyed, every
//  contact, manifold, triangle cache, contact list, pair set, end event and
//  counter compared after each step.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

extension WorldSuites {

    @Suite struct ContactTests {

        /// The pairs a scene tries, by type: every type against every type, the
        /// unsupported ones (mesh against mesh, ...) included.
        static let types: [Physics3D.b3ShapeType] = [
            Physics3D.b3_capsuleShape, Physics3D.b3_compoundShape, Physics3D.b3_heightShape, Physics3D.b3_hullShape,
            Physics3D.b3_meshShape, Physics3D.b3_sphereShape,
        ]

        /// Runs one seeded scene on both sides: shapes on bodies, contacts between
        /// them, updates over moving poses, destroys. Returns the differences and how
        /// many updates touched.
        static func run(seed: UInt64, typeA: Physics3D.b3ShapeType?, typeB: Physics3D.b3ShapeType?, rounds: Int) -> ([String], Int, Int) {
            var r = Random(seed: seed)
            let scene = ContactScene()
            let far = r.int(0 ... 3) == 0
            let offset = far ? Physics3D.b3Pos(x: 1000.25, y: -200.5, z: 512.125) : Physics3D.b3Pos()

            // A big shape (or a small one) first, then small shapes placed in its region.
            let firstType = typeA ?? types[r.int(0 ... types.count - 1)]
            let firstStatic = firstType == Physics3D.b3_compoundShape || r.int(0 ... 2) > 0
            let first = scene.addBody(
                &r, firstStatic ? Physics3D.b3_staticBody : (r.bool() ? Physics3D.b3_dynamicBody : Physics3D.b3_kinematicBody),
                r.worldTransform(r.vec3(-0.5 ... 0.5), offset)
            )
            guard scene.addShape(&r, firstType, first) != nil else {
                return ([], 0, 0)
            }

            let otherCount = r.int(1 ... 4)
            for k in 0 ..< otherCount {
                let type = k == 0 ? (typeB ?? types[r.int(0 ... types.count - 1)]) : types[r.int(0 ... types.count - 1)]
                // Near a shape already placed: in its box for a big one, around its center
                // for a small one. The boxes are world boxes: shift back by the offset.
                let target = scene.shapes[r.int(0 ... scene.shapes.count - 1)].aabb
                let center = Physics3D.b3AABB_Center(target)
                let p: Physics3D.b3Vec3
                if r.int(0 ... 2) > 0 {
                    p = Physics3D.b3Add(center, r.vec3(-0.6 ... 0.6))
                } else {
                    p = r.point(in: target)
                }
                let local = Physics3D.b3Vec3(x: p.x - Float(offset.x), y: p.y - Float(offset.y), z: p.z - Float(offset.z))
                let bodyType = type == Physics3D.b3_compoundShape ? Physics3D.b3_staticBody : (r.int(0 ... 4) == 0 ? Physics3D.b3_kinematicBody : Physics3D.b3_dynamicBody)
                // Sometimes a second shape on an existing dynamic body.
                var bodyId: Int32
                if k > 0 && r.int(0 ... 4) == 0, let existing = scene.bodies.lastIndex(where: { $0.type == Physics3D.b3_dynamicBody }), type != Physics3D.b3_compoundShape {
                    bodyId = Int32(existing)
                } else {
                    let sleeping = bodyType != Physics3D.b3_staticBody && r.int(0 ... 3) == 0
                    bodyId = scene.addBody(&r, bodyType, r.worldTransform(local, offset), sleeping: sleeping)
                }
                scene.addShape(&r, type, bodyId)
            }

            let ours = SwiftContactWorld(UInt16(seed % 128))
            let theirs = CContactWorld(UInt16(seed % 128))
            let preSolve = r.bool()
            ours.setCallbacks(preSolve: preSolve, customFilter: false)
            theirs.setCallbacks(preSolve: preSolve, customFilter: false)
            scene.fill(ours, c: false)
            scene.fill(theirs, c: true)

            var diff = ContactWorldDiff()
            diff.compare("filled", ours.world, theirs.world)

            // Create contacts between shapes on distinct bodies, not both static.
            let shapeCount = scene.shapes.count
            for i in 0 ..< shapeCount {
                for j in 0 ..< shapeCount where i != j {
                    let a = scene.shapes[i]
                    let b = scene.shapes[j]
                    if a.bodyId == b.bodyId {
                        continue
                    }
                    if scene.bodies[Int(a.bodyId)].type == Physics3D.b3_staticBody && scene.bodies[Int(b.bodyId)].type == Physics3D.b3_staticBody {
                        continue
                    }
                    // One contact per pair, in either order: the registers flip.
                    if i > j && r.int(0 ... 2) > 0 {
                        continue
                    }
                    if b.type == Physics3D.b3_compoundShape && a.type == Physics3D.b3_compoundShape {
                        continue
                    }
                    let childCount = max(scene.childCount(i), scene.childCount(j))
                    let children = childCount > 1 ? Array(Set((0 ..< r.int(1 ... 3)).map { _ in Int32(r.int(0 ... Int(childCount) - 1)) })).sorted() : [Int32(0)]
                    for child in children {
                        let key = Physics3D.b3ShapePairKey(Int32(i), Int32(j), child)
                        if ours.containsPair(key) {
                            continue
                        }
                        ours.createContact(Int32(i), Int32(j), child)
                        theirs.createContact(Int32(i), Int32(j), child)
                        diff.compare("create \(i) \(j) child \(child)", ours.world, theirs.world)
                    }
                }
            }

            var updates = 0
            var touches = 0
            for round in 0 ..< rounds {
                for c in 0 ..< Int(ours.world.pointee.contacts.count) {
                    let contact = ours.world.pointee.contacts.data![c]
                    if contact.contactId == Physics3D.B3_NULL_INDEX {
                        continue
                    }
                    let bodyA = Int(scene.shapes[Int(contact.shapeIdA)].bodyId)
                    let bodyB = Int(scene.shapes[Int(contact.shapeIdB)].bodyId)
                    let isFast = r.int(0 ... 3) == 0
                    let touching = ours.updateContact(
                        Int32(c), scene.localCenters[bodyA], scene.transforms[bodyA], scene.localCenters[bodyB], scene.transforms[bodyB], isFast
                    )
                    let cTouching = theirs.updateContact(
                        Int32(c), scene.localCenters[bodyA], scene.transforms[bodyA], scene.localCenters[bodyB], scene.transforms[bodyB], isFast
                    )
                    diff.expect(touching == cTouching, "round \(round) contact \(c): touching \(touching), C's \(cTouching)")
                    diff.expect(
                        ours.callbackCount == theirs.callbackCount,
                        "round \(round) contact \(c): pre-solve calls \(ours.callbackCount), C's \(theirs.callbackCount)"
                    )
                    updates += 1
                    if touching {
                        touches += 1
                    }
                    // The narrow phase's flag, which b3DestroyContact reads for its end event. A
                    // touching awake contact would be in the constraint graph, so only the
                    // contacts of sleeping bodies (in the disabled set) take it.
                    for w in [ours.world, theirs.world] {
                        let p = w.pointee.contacts.data! + c
                        if p.pointee.setIndex != Physics3D.b3_disabledSet {
                            continue
                        }
                        if touching {
                            p.pointee.flags |= Physics3D.b3_contactTouchingFlag
                        } else {
                            p.pointee.flags &= ~Physics3D.b3_contactTouchingFlag
                        }
                    }
                    diff.compare("round \(round) update \(c)", ours.world, theirs.world)
                    if diff.mismatches.isEmpty == false {
                        return (diff.mismatches + ["scene: \(scene.names)"], updates, touches)
                    }
                }

                // Move the non-static bodies: small steps mostly, so caches and old manifolds
                // carry over, and a jump now and then.
                for b in 0 ..< scene.bodies.count where scene.bodies[b].type != Physics3D.b3_staticBody {
                    var xf = scene.transforms[b]
                    if r.int(0 ... 9) == 0 {
                        let d = r.vec3(-1 ... 1)
                        xf.p = Physics3D.b3Pos(x: xf.p.x + d.x, y: xf.p.y + d.y, z: xf.p.z + d.z)
                        xf.q = r.quat()
                    } else {
                        let d = r.vec3(-0.02 ... 0.02)
                        xf.p = Physics3D.b3Pos(x: xf.p.x + d.x, y: xf.p.y + d.y, z: xf.p.z + d.z)
                        let w = r.vec3(-0.02 ... 0.02)
                        xf.q = Physics3D.b3NormalizeQuat(Physics3D.b3IntegrateRotation(xf.q, w))
                    }
                    scene.transforms[b] = xf
                }

                // Destroy a contact now and then, and make it again.
                if r.int(0 ... 3) == 0 {
                    let live = (0 ..< Int(ours.world.pointee.contacts.count)).filter { ours.world.pointee.contacts.data![$0].contactId != Physics3D.B3_NULL_INDEX }
                    if let c = live.randomElement(using: &r) {
                        let contact = ours.world.pointee.contacts.data![c]
                        ours.destroyContact(Int32(c))
                        theirs.destroyContact(Int32(c))
                        diff.compare("round \(round) destroy \(c)", ours.world, theirs.world)
                        if r.bool() {
                            ours.createContact(contact.shapeIdA, contact.shapeIdB, contact.childIndex)
                            theirs.createContact(contact.shapeIdA, contact.shapeIdB, contact.childIndex)
                            diff.compare("round \(round) recreate \(c)", ours.world, theirs.world)
                        }
                    }
                }
            }

            // Destroy everything, in a random order.
            var live = (0 ..< Int(ours.world.pointee.contacts.count)).filter { ours.world.pointee.contacts.data![$0].contactId != Physics3D.B3_NULL_INDEX }
            live.shuffle(using: &r)
            for c in live {
                ours.destroyContact(Int32(c))
                theirs.destroyContact(Int32(c))
                diff.compare("final destroy \(c)", ours.world, theirs.world)
            }
            diff.expect(ours.world.pointee.broadPhase.pairSet.count == 0, "pairs left")

            if diff.mismatches.isEmpty == false {
                return (diff.mismatches + ["scene: \(scene.names)"], updates, touches)
            }
            return ([], updates, touches)
        }

        /// broad_phase.c's and sensor.c's local structs have C's layouts.
        @Test func localLayoutsAreBox3Ds() {
            func row<T>(_ t: T.Type) -> (Int, Int, Int) {
                (MemoryLayout<T>.size, MemoryLayout<T>.stride, MemoryLayout<T>.alignment)
            }
            let swift: [String: (Int, Int, Int)] = [
                "b3CandidatePair": row(Physics3D.b3CandidatePair.self), "b3PairContext": row(Physics3D.b3PairContext.self),
                "b3IndexPair": row(Physics3D.b3IndexPair.self), "b3CompoundPairContext": row(Physics3D.b3CompoundPairContext.self),
                "b3SensorQueryContext": row(Physics3D.b3SensorQueryContext.self),
            ]
            let count = CBox3DInternal.b3x_ContactTypeCount()
            #expect(Int(count) == swift.count)
            for i in 0 ..< count {
                let name = String(cString: CBox3DInternal.b3x_ContactTypeName(i))
                let size = Int(CBox3DInternal.b3x_ContactTypeSize(i))
                let alignment = Int(CBox3DInternal.b3x_ContactTypeAlignment(i))
                guard let (s, stride, a) = swift[name] else {
                    Issue.record("\(name) missing")
                    continue
                }
                #expect(s == size && stride == size && a == alignment, "\(name): \(s) \(stride) \(a), C's \(size) \(alignment)")
            }
            let offsets: [String: Int?] = [
                "b3PairContext.pairKeys": MemoryLayout<Physics3D.b3PairContext>.offset(of: \.pairKeys),
                "b3PairContext.batch": MemoryLayout<Physics3D.b3PairContext>.offset(of: \.batch),
                "b3PairContext.batchCount": MemoryLayout<Physics3D.b3PairContext>.offset(of: \.batchCount),
                "b3PairContext.checkCompounds": MemoryLayout<Physics3D.b3PairContext>.offset(of: \.checkCompounds),
                "b3CompoundPairContext.pairSet": MemoryLayout<Physics3D.b3CompoundPairContext>.offset(of: \.pairSet),
                "b3CompoundPairContext.compoundShapeId": MemoryLayout<Physics3D.b3CompoundPairContext>.offset(of: \.compoundShapeId),
                "b3CompoundPairContext.otherShapeId": MemoryLayout<Physics3D.b3CompoundPairContext>.offset(of: \.otherShapeId),
                "b3SensorQueryContext.taskContext": MemoryLayout<Physics3D.b3SensorQueryContext>.offset(of: \.taskContext),
                "b3SensorQueryContext.sensor": MemoryLayout<Physics3D.b3SensorQueryContext>.offset(of: \.sensor),
                "b3SensorQueryContext.sensorShape": MemoryLayout<Physics3D.b3SensorQueryContext>.offset(of: \.sensorShape),
                "b3SensorQueryContext.transform": MemoryLayout<Physics3D.b3SensorQueryContext>.offset(of: \.transform),
            ]
            #expect(Int(CBox3DInternal.b3x_ContactFieldCount()) == offsets.count)
            for i in 0 ..< CBox3DInternal.b3x_ContactFieldCount() {
                let name = String(cString: CBox3DInternal.b3x_ContactFieldName(i))
                let offset = Int(CBox3DInternal.b3x_ContactFieldOffset(i))
                #expect(offsets[name] == .some(offset), "\(name): \(String(describing: offsets[name])), C's \(offset)")
            }
        }

        /// Every pair of shape types, many seeds each.
        @Test(arguments: types)
        func contactsAreBox3Ds(typeA: Physics3D.b3ShapeType) {
            var updates = 0
            var touches = 0
            for typeB in Self.types {
                for seed in 0 ..< UInt64(60) {
                    let s = seed &* 7919 &+ UInt64(typeA.rawValue) &* 104_729 &+ UInt64(typeB.rawValue) &* 15_485_863
                    let (mismatches, u, t) = Self.run(seed: s, typeA: typeA, typeB: typeB, rounds: 6)
                    updates += u
                    touches += t
                    #expect(mismatches.isEmpty, "seed \(s) \(typeA.rawValue) \(typeB.rawValue): \(mismatches)")
                    if mismatches.isEmpty == false {
                        return
                    }
                }
            }
            #expect(updates > 0)
            #expect(touches > 0, "no update touched")
        }

        /// Random scenes: several shapes of any type.
        @Test func randomScenesAreBox3Ds() {
            var updates = 0
            var touches = 0
            for seed in 0 ..< UInt64(500) {
                let (mismatches, u, t) = Self.run(seed: 1_000_003 &+ seed, typeA: nil, typeB: nil, rounds: 8)
                updates += u
                touches += t
                #expect(mismatches.isEmpty, "seed \(1_000_003 &+ seed): \(mismatches)")
                if mismatches.isEmpty == false {
                    return
                }
            }
            #expect(touches > updates / 20, "few updates touched: \(touches) of \(updates)")
        }
    }
}

extension Random: RandomNumberGenerator {}
