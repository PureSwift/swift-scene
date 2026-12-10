//
//  Contact+Integration.swift
//  Physics3DTests
//
//  broad_phase.c's pair search (b3BeginPairs, b3StageSelfPairs, b3EndPairs
//  and every task and helper under them), sensor.c (b3BeginSensors,
//  b3EndSensors, b3DestroySensor) and contact.c's b3Contact_GetData against
//  Box3D's, in the small worlds of Oracle+Contact.swift. They also run
//  body.c's b3ShouldBodiesCollide, b3GetBodyTransform and
//  b3GetBodyTransformQuick and physics_world.c's b3GetWorld.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

extension WorldSuites {

    @Suite struct ContactIntegrationTests {

        static let types: [Physics3D.b3ShapeType] = ContactTests.types

        /// Bodies of every type close together, one to three shapes each, with
        /// random filters and flags. Compounds, meshes and height fields go on
        /// static bodies, as Box3D allows.
        static func scene(_ r: inout Random, bodyCount: Int, sensors: Bool) -> ContactScene {
            let scene = ContactScene()
            let categories: [UInt64] = [1, 2, 4, 0xFFFF]
            for _ in 0 ..< bodyCount {
                let big = r.int(0 ... 4) == 0
                let type: Physics3D.b3BodyType = big ? Physics3D.b3_staticBody : [Physics3D.b3_staticBody, Physics3D.b3_kinematicBody, Physics3D.b3_dynamicBody, Physics3D.b3_dynamicBody][r.int(0 ... 3)]
                let disabled = sensors && type != Physics3D.b3_staticBody && r.int(0 ... 9) == 0
                let body = scene.addBody(&r, type, r.worldTransform(r.vec3(-3 ... 3), Physics3D.b3Pos()), disabled: disabled)
                for _ in 0 ..< r.int(1 ... (big ? 1 : 3)) {
                    let shapeType: Physics3D.b3ShapeType
                    if big {
                        shapeType = [Physics3D.b3_compoundShape, Physics3D.b3_meshShape, Physics3D.b3_heightShape][r.int(0 ... 2)]
                    } else {
                        shapeType = [Physics3D.b3_capsuleShape, Physics3D.b3_hullShape, Physics3D.b3_sphereShape][r.int(0 ... 2)]
                    }
                    guard let id = scene.addShape(&r, shapeType, body) else {
                        continue
                    }
                    var filter = Physics3D.b3Filter()
                    filter.categoryBits = categories[r.int(0 ... categories.count - 1)]
                    filter.maskBits = r.int(0 ... 3) == 0 ? categories[r.int(0 ... categories.count - 1)] : UInt64.max
                    filter.groupIndex = r.int(0 ... 5) == 0 ? Int32(r.int(-2 ... 2)) : 0
                    scene.shapes[Int(id)].filter = filter
                }
            }
            return scene
        }

        /// Creates the proxies of the scene's shapes in both worlds, as b3CreateShapeProxy does.
        static func createProxies(_ r: inout Random, _ scene: ContactScene, _ worlds: [any ContactWorld]) {
            for i in 0 ..< scene.shapes.count {
                let body = scene.bodies[Int(scene.shapes[i].bodyId)]
                if body.setIndex == Physics3D.b3_disabledSet {
                    continue
                }
                let force = r.bool()
                for world in worlds {
                    let shape = world.world.pointee.shapes.data! + i
                    shape.pointee.proxyKey = world.createProxy(
                        Int32(body.type.rawValue), shape.pointee.aabb, shape.pointee.filter.categoryBits, Int32(i), force
                    )
                }
            }
        }

        static func moveBodies(_ r: inout Random, _ scene: ContactScene, _ worlds: [any ContactWorld]) {
            for b in 0 ..< scene.bodies.count where scene.bodies[b].type != Physics3D.b3_staticBody {
                if r.int(0 ... 2) == 0 {
                    continue
                }
                var xf = scene.transforms[b]
                let d = r.int(0 ... 5) == 0 ? r.vec3(-2 ... 2) : r.vec3(-0.2 ... 0.2)
                xf.p = Physics3D.b3Pos(x: xf.p.x + d.x, y: xf.p.y + d.y, z: xf.p.z + d.z)
                xf.q = Physics3D.b3NormalizeQuat(Physics3D.b3IntegrateRotation(xf.q, r.vec3(-0.2 ... 0.2)))
                scene.moveBody(b, xf, worlds)
            }
        }

        // MARK: Pairs

        @Test func pairsAreBox3Ds() {
            for seed in 0 ..< UInt64(200) {
                var r = Random(seed: 5_000 &+ seed)
                let scene = Self.scene(&r, bodyCount: r.int(2 ... 24), sensors: false)
                // Some shapes are sensors: the pair search skips them.
                for i in 0 ..< scene.shapes.count where r.int(0 ... 9) == 0 {
                    scene.shapes[i].sensorIndex = 0
                }
                let ours = SwiftContactWorld(3)
                let theirs = CContactWorld(3)
                let customFilter = r.bool()
                ours.setCallbacks(preSolve: false, customFilter: customFilter)
                theirs.setCallbacks(preSolve: false, customFilter: customFilter)
                scene.fill(ours, c: false)
                scene.fill(theirs, c: true)
                Self.createProxies(&r, scene, [ours, theirs])

                var diff = ContactWorldDiff()
                for round in 0 ..< 8 {
                    let updated = ours.updatePairs()
                    let cUpdated = theirs.updatePairs()
                    diff.expect(updated == cUpdated, "round \(round): pairs updated \(updated), C's \(cUpdated)")
                    diff.compare("seed \(seed) round \(round)", ours.world, theirs.world)
                    diff.expect(ours.callbackCount == theirs.callbackCount, "round \(round): filter calls")
                    for t in 0 ..< 3 {
                        diff.compareTree("round \(round) tree \(t)", ours.world.pointee.broadPhase.trees[t], theirs.world.pointee.broadPhase.trees[t])
                    }
                    let keys = ours.world.pointee.taskContexts.data![0].pairKeys
                    let cKeys = theirs.world.pointee.taskContexts.data![0].pairKeys
                    diff.expect(
                        (0 ..< Int(keys.count)).map { keys.data![$0] } == (0 ..< Int(cKeys.count)).map { cKeys.data![$0] },
                        "round \(round): pair keys in worker order"
                    )
                    if diff.mismatches.isEmpty == false {
                        break
                    }

                    // A contact destroyed now and then: its pair comes back when its proxies move.
                    if r.int(0 ... 3) == 0 {
                        let live = (0 ..< Int(ours.world.pointee.contacts.count)).filter {
                            ours.world.pointee.contacts.data![$0].contactId != Physics3D.B3_NULL_INDEX
                        }
                        if let c = live.randomElement(using: &r) {
                            ours.destroyContact(Int32(c))
                            theirs.destroyContact(Int32(c))
                        }
                    }

                    Self.moveBodies(&r, scene, [ours, theirs])
                }
                #expect(diff.mismatches.isEmpty, "seed \(seed): \(diff.mismatches) scene \(scene.names)")
                if diff.mismatches.isEmpty == false {
                    return
                }
            }
        }

        // MARK: Sensors

        static func compareSensors(_ step: String, _ diff: inout ContactWorldDiff, _ ours: UnsafeMutablePointer<Physics3D.b3World>, _ theirs: UnsafeMutablePointer<Physics3D.b3World>) {
            let a = ours.pointee
            let b = theirs.pointee
            diff.expect(a.sensors.count == b.sensors.count, "\(step): sensor count")
            for i in 0 ..< Int(min(a.sensors.count, b.sensors.count)) {
                let x = a.sensors.data![i]
                let y = b.sensors.data![i]
                diff.expect(x.shapeId == y.shapeId, "\(step): sensor \(i) shape")
                for (name, p, q) in [("overlaps1", x.overlaps1, y.overlaps1), ("overlaps2", x.overlaps2, y.overlaps2), ("hits", x.hits, y.hits)] {
                    let ps = (0 ..< Int(p.count)).map { (p.data![$0].shapeId, p.data![$0].generation) }
                    let qs = (0 ..< Int(q.count)).map { (q.data![$0].shapeId, q.data![$0].generation) }
                    diff.expect(ps.elementsEqual(qs, by: ==), "\(step): sensor \(i) \(name) \(ps), C's \(qs)")
                }
            }
            let begin = (0 ..< Int(a.sensorBeginEvents.count)).map { bytes(a.sensorBeginEvents.data![$0]) }
            let cBegin = (0 ..< Int(b.sensorBeginEvents.count)).map { bytes(b.sensorBeginEvents.data![$0]) }
            diff.expect(begin == cBegin, "\(step): begin events \(begin.count), C's \(cBegin.count)")
            for k in 0 ..< 2 {
                let end = (0 ..< Int(a.sensorEndEvents[k].count)).map { bytes(a.sensorEndEvents[k].data![$0]) }
                let cEnd = (0 ..< Int(b.sensorEndEvents[k].count)).map { bytes(b.sensorEndEvents[k].data![$0]) }
                diff.expect(end == cEnd, "\(step): end events \(k) \(end.count), C's \(cEnd.count)")
            }
            let bits = a.sensorTaskContexts.data![0].eventBits
            let cBits = b.sensorTaskContexts.data![0].eventBits
            diff.expect(bits.blockCount == cBits.blockCount, "\(step): event bit blocks")
            if bits.blockCount == cBits.blockCount {
                for k in 0 ..< Int(bits.blockCount) where bits.bits![k] != cBits.bits![k] {
                    diff.expect(false, "\(step): event bits block \(k)")
                }
            }
        }

        @Test func sensorsAreBox3Ds() {
            for seed in 0 ..< UInt64(200) {
                var r = Random(seed: 9_000 &+ seed)
                let scene = Self.scene(&r, bodyCount: r.int(2 ... 20), sensors: true)
                // Sensors: some shapes of any type; visitors: convex shapes with sensor events.
                var sensorShapes: [Int32] = []
                for i in 0 ..< scene.shapes.count {
                    let enable = r.int(0 ... 3) > 0
                    if enable {
                        scene.shapes[i].flags |= UInt8(Physics3D.b3_enableSensorEvents.rawValue)
                    } else {
                        scene.shapes[i].flags &= ~UInt8(Physics3D.b3_enableSensorEvents.rawValue)
                    }
                    if r.int(0 ... 3) == 0 {
                        scene.shapes[i].sensorIndex = Int32(sensorShapes.count)
                        sensorShapes.append(Int32(i))
                    }
                }
                let ours = SwiftContactWorld(4)
                let theirs = CContactWorld(4)
                let customFilter = r.bool()
                ours.setCallbacks(preSolve: false, customFilter: customFilter)
                theirs.setCallbacks(preSolve: false, customFilter: customFilter)
                scene.fill(ours, c: false)
                scene.fill(theirs, c: true)
                for shapeId in sensorShapes {
                    ours.pushSensor(shapeId)
                    theirs.pushSensor(shapeId)
                }
                Self.createProxies(&r, scene, [ours, theirs])

                var diff = ContactWorldDiff()
                for round in 0 ..< 10 {
                    // The step swaps the end event buffers.
                    for w in [ours.world, theirs.world] {
                        w.pointee.endEventArrayIndex = 1 - w.pointee.endEventArrayIndex
                        Physics3D.b3Array_Clear(&w.pointee.sensorEndEvents[Int(w.pointee.endEventArrayIndex)])
                        Physics3D.b3Array_Clear(&w.pointee.sensorBeginEvents)
                    }
                    ours.updateSensors()
                    theirs.updateSensors()
                    Self.compareSensors("seed \(seed) round \(round)", &diff, ours.world, theirs.world)
                    diff.expect(ours.callbackCount == theirs.callbackCount, "round \(round): filter calls")
                    if diff.mismatches.isEmpty == false {
                        break
                    }
                    Self.moveBodies(&r, scene, [ours, theirs])
                }

                // Destroy the sensors, last first and at random.
                var remaining = sensorShapes
                while diff.mismatches.isEmpty, remaining.isEmpty == false {
                    let index = r.int(0 ... remaining.count - 1)
                    let shapeId = remaining.remove(at: index)
                    let sensorIndex = ours.world.pointee.shapes.data![Int(shapeId)].sensorIndex
                    diff.expect(sensorIndex == theirs.world.pointee.shapes.data![Int(shapeId)].sensorIndex, "sensor index of \(shapeId)")
                    ours.destroySensor(shapeId)
                    theirs.destroySensor(shapeId)
                    for w in [ours.world, theirs.world] {
                        w.pointee.shapes.data![Int(shapeId)].sensorIndex = Physics3D.B3_NULL_INDEX
                    }
                    Self.compareSensors("seed \(seed) destroy \(shapeId)", &diff, ours.world, theirs.world)
                }

                #expect(diff.mismatches.isEmpty, "seed \(seed): \(diff.mismatches) scene \(scene.names)")
                if diff.mismatches.isEmpty == false {
                    return
                }
            }
        }

        // MARK: Contact data

        /// b3Contact_GetData finds the world by its id and reads the contact as C does.
        @Test func contactDataIsBox3Ds() {
            for seed in 0 ..< UInt64(50) {
                var r = Random(seed: 13_000 &+ seed)
                let worldId = UInt16(r.int(0 ... Int(Physics3D.B3_MAX_WORLDS) - 1))
                let scene = ContactScene()
                let a = scene.addBody(&r, Physics3D.b3_staticBody, r.worldTransform(Physics3D.b3Vec3(), Physics3D.b3Pos()))
                scene.addShape(&r, [Physics3D.b3_hullShape, Physics3D.b3_meshShape, Physics3D.b3_heightShape][r.int(0 ... 2)], a)
                let b = scene.addBody(&r, Physics3D.b3_dynamicBody, r.worldTransform(r.vec3(-0.5 ... 0.5), Physics3D.b3Pos()))
                scene.addShape(&r, [Physics3D.b3_capsuleShape, Physics3D.b3_hullShape, Physics3D.b3_sphereShape][r.int(0 ... 2)], b)

                let ours = SwiftContactWorld(worldId, inSlot: true)
                scene.fill(ours, c: false)
                ours.createContact(0, 1, 0)
                guard ours.world.pointee.contacts.count == 1 else {
                    continue
                }
                _ = ours.updateContact(0, scene.localCenters[0], scene.transforms[0], scene.localCenters[1], scene.transforms[1], false)

                let contact = ours.world.pointee.contacts.data![0]
                let id = Physics3D.b3ContactId(index1: 1, world0: worldId, padding: 0, generation: contact.generation)
                let data = Physics3D.b3Contact_GetData(id)
                let shapeA = scene.shapes[Int(contact.shapeIdA)]
                let shapeB = scene.shapes[Int(contact.shapeIdB)]
                #expect(sameWords(data.contactId, id))
                #expect(data.shapeIdA.index1 == shapeA.id + 1 && data.shapeIdA.world0 == worldId && data.shapeIdA.generation == shapeA.generation)
                #expect(data.shapeIdB.index1 == shapeB.id + 1 && data.shapeIdB.world0 == worldId && data.shapeIdB.generation == shapeB.generation)
                #expect(data.manifoldCount == contact.manifoldCount)
                #expect((data.manifolds == nil) == (contact.manifoldCount == 0))
                if contact.manifoldCount > 0 {
                    #expect(data.manifolds == UnsafePointer(contact.manifolds))
                }
                ours.destroyContact(0)
            }
        }
    }
}
