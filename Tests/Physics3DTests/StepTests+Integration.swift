//
//  StepTests+Integration.swift
//  Physics3DTests
//
//  The whole world step against Box3D's: seeded scenes of static,
//  kinematic and dynamic bodies with every shape kind (spheres, capsules,
//  boxes, hulls, transformed hulls, sensors) over a box, wave mesh, height
//  field or baked compound ground, with bullets, sleeping on and off,
//  contact, hit and sensor events, explosions, settings changes and bodies
//  and shapes made and destroyed between steps, stepped with various time
//  steps and sub-step counts through `b3World_Step` and through the pull
//  model (`b3World_BeginStep` and `b3World_ContinueStep`) in each library.
//  After every step every body's transform, velocities and state, every
//  contact's data, every event array, the counters and the worlds'
//  internal records (WorldDiff, and every live contact, body sim, body
//  state and island read in place) are compared bit for bit.
//
//  No joints: they come with phase 5.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

extension WorldSuites {

    @Suite struct StepIntegrationTests {

        init() {
            C.syncWorldGenerations()
        }

        /// A scene stepped `steps` times, changed at random between steps
        /// with probability `changeRate`, compared after each step. Stops at
        /// the first step that differs.
        private func run(
            _ name: String, seed: UInt64, settings: WorldSettings = .defaults, ground: Int? = nil, bodyCount: Int, extent: Float = 6,
            steps: Int, changes: Perturbations = .all, changeRate: Int = 3, timeStep: (inout Random) -> Float = { _ in 1.0 / 60.0 },
            subSteps: (inout Random) -> Int32 = { r in [1, 2, 4, 4, 4, 8][r.int(0 ... 5)] }, mode: (Int) -> StepMode = { _ in .step },
            setUp: (StepScene, inout Random) -> Void = { _, _ in }, check: (StepScene) -> Void = { _ in }
        ) {
            var r = Random(seed: seed)
            let scene = StepScene(&r, settings: settings, bodyCount: bodyCount, extent: extent, ground: ground)
            defer { scene.destroy() }
            setUp(scene, &r)
            guard scene.expectSame("\(name) seed \(seed): built") else {
                return
            }

            for i in 0 ..< steps {
                if changeRate > 0 && r.int(0 ... changeRate - 1) == 0 {
                    scene.perturb(&r, changes)
                }
                let dt = timeStep(&r)
                let n = subSteps(&r)
                scene.step(dt, n, mode: mode(i))
                guard scene.expectSame("\(name) seed \(seed): \(mode(i)), dt \(dt), \(n) sub-steps") else {
                    return
                }
            }
            check(scene)
        }

        // MARK: Scenes

        @Test(arguments: 0 ..< 5)
        func stepsAreBox3Ds(ground: Int) {
            for k in 0 ..< 3 {
                run("ground \(ground)", seed: 0x5EED_0500 &+ UInt64(ground * 16 + k), ground: ground, bodyCount: 30, steps: 120)
            }
        }

        @Test func stepsWithoutChangesAreBox3Ds() {
            for k in 0 ..< 4 {
                run("settling", seed: 0x5EED_0560 &+ UInt64(k), bodyCount: 40, steps: 200, changeRate: 0)
            }
        }

        @Test func pulledStepsAreBox3Ds() {
            for k in 0 ..< 6 {
                run(
                    "pulled", seed: 0x5EED_0580 &+ UInt64(k), bodyCount: 30, steps: 90,
                    mode: { i in StepMode.allCases[(i + k) % StepMode.allCases.count] }
                )
            }
        }

        @Test func pullModelAgainstStepIsBox3Ds() {
            // Physics3D always pulls; Box3D always steps.
            for k in 0 ..< 3 {
                run("pull against step", seed: 0x5EED_05A0 &+ UInt64(k), bodyCount: 30, steps: 90, mode: { _ in .pullAgainstStep })
            }
        }

        @Test func timeStepsAndSubStepsAreBox3Ds() {
            for k in 0 ..< 6 {
                run(
                    "time steps", seed: 0x5EED_05C0 &+ UInt64(k), bodyCount: 30, steps: 80,
                    timeStep: { r in [1.0 / 60.0, 1.0 / 30.0, 1.0 / 120.0, 1.0 / 240.0, 0.1, 0, r.float(0.001 ... 0.05)][r.int(0 ... 6)] },
                    subSteps: { r in Int32(r.int(0 ... 12)) }
                )
            }
        }

        @Test func sleepingIsBox3Ds() {
            // Long runs with few changes so islands fall asleep, wake, split and sleep again.
            for k in 0 ..< 4 {
                var settings = WorldSettings.defaults
                settings.enableSleep = k % 2 == 0
                run(
                    "sleeping \(settings.enableSleep)", seed: 0x5EED_05E0 &+ UInt64(k), settings: settings, bodyCount: 35, steps: 300,
                    changes: [.awake, .velocity, .force, .move, .destroy, .settings], changeRate: 25,
                    check: { scene in
                        if settings.enableSleep {
                            let asleep = scene.bodies.filter {
                                Physics3D.b3Body_GetType($0.ids.0) == Physics3D.b3_dynamicBody && Physics3D.b3Body_IsAwake($0.ids.0) == false
                            }
                            #expect(asleep.isEmpty == false, "some bodies sleep")
                        }
                    }
                )
            }
        }

        @Test func bulletsAreBox3Ds() {
            // Fast bodies, bullets among them, against the static ground and each other.
            for k in 0 ..< 5 {
                var settings = WorldSettings.defaults
                settings.enableContinuous = k != 4
                run(
                    "bullets", seed: 0x5EED_0600 &+ UInt64(k), settings: settings, ground: k % 5, bodyCount: 20, steps: 80,
                    changes: [.bullet, .velocity, .move, .create], changeRate: 4,
                    setUp: { scene, r in
                        for i in scene.bodies.indices where Physics3D.b3Body_GetType(scene.bodies[i].ids.0) == Physics3D.b3_dynamicBody {
                            let v = Physics3D.b3Vec3(x: r.float(-60 ... 60), y: r.float(-150 ... -20), z: r.float(-60 ... 60))
                            Physics3D.b3Body_SetLinearVelocity(scene.bodies[i].ids.0, v)
                            CBox3D.b3Body_SetLinearVelocity(scene.bodies[i].ids.1, reinterpret(v))
                            let bullet = r.bool()
                            Physics3D.b3Body_SetBullet(scene.bodies[i].ids.0, bullet)
                            CBox3D.b3Body_SetBullet(scene.bodies[i].ids.1, bullet)
                        }
                    }
                )
            }
        }

        @Test func eventsAreBox3Ds() {
            // Low thresholds and many events: hits, sensors, begin and end touches.
            for k in 0 ..< 4 {
                var settings = WorldSettings.defaults
                settings.hitEventThreshold = 0.01
                settings.restitutionThreshold = 0.1
                run(
                    "events", seed: 0x5EED_0620 &+ UInt64(k), settings: settings, bodyCount: 40, steps: 100,
                    changes: [.velocity, .force, .explode, .move, .shapes], changeRate: 2
                )
            }
        }

        @Test func explosionsAreBox3Ds() {
            for k in 0 ..< 3 {
                run("explosions", seed: 0x5EED_0640 &+ UInt64(k), bodyCount: 40, steps: 80, changes: [.explode], changeRate: 4)
            }
        }

        @Test func settingsChangesAreBox3Ds() {
            for k in 0 ..< 4 {
                run("settings", seed: 0x5EED_0660 &+ UInt64(k), bodyCount: 30, steps: 100, changes: [.settings], changeRate: 2)
            }
        }

        @Test func creatingAndDestroyingAreBox3Ds() {
            for k in 0 ..< 4 {
                run(
                    "create and destroy", seed: 0x5EED_0680 &+ UInt64(k), bodyCount: 25, steps: 100,
                    changes: [.create, .destroy, .shapes, .type, .enable], changeRate: 2
                )
            }
        }

        @Test func randomWorldSettingsAreBox3Ds() {
            for k in 0 ..< 6 {
                var r = Random(seed: 0x5EED_06A0 &+ UInt64(k))
                var settings = WorldSettings.random(&r)
                settings.workerCount = 1
                run("random settings", seed: 0x5EED_06B0 &+ UInt64(k), settings: settings, bodyCount: 30, steps: 80)
            }
        }

        @Test func crowdedPilesAreBox3Ds() {
            // Many bodies in a small region: deep contact graphs, many colors, the overflow
            // constraints, large islands.
            for k in 0 ..< 2 {
                run("pile", seed: 0x5EED_06C0 &+ UInt64(k), ground: 0, bodyCount: 150, extent: 3, steps: 60, changeRate: 6)
            }
        }

        @Test func graphOverflowIsBox3Ds() {
            // A dynamic plate under many small spheres: one body with more contacts than
            // the graph has colors, so the overflow color takes the rest.
            var r = Random(seed: 0x5EED_06E0)
            let scene = StepScene(&r, bodyCount: 0, extent: 4, ground: 0)
            defer { scene.destroy() }

            var plateDef = Physics3D.b3DefaultBodyDef()
            plateDef.type = Physics3D.b3_dynamicBody
            plateDef.position = Physics3D.b3Vec3(x: 0, y: 0.5, z: 0)
            let plate = Physics3D.b3CreateBody(scene.world, plateDef)
            var cPlateDef: CBox3D.b3BodyDef = reinterpret(plateDef)
            let cPlate = CBox3D.b3CreateBody(scene.cWorld, &cPlateDef)
            scene.bodies.append(StepScene.Body(ids: (plate, cPlate)))
            var box = Physics3D.b3MakeBoxHull(4, 0.25, 4)
            var cBox = CBox3D.b3MakeBoxHull(4, 0.25, 4)
            var shapeDef = Physics3D.b3DefaultShapeDef()
            shapeDef.enableHitEvents = true
            var cShapeDef: CBox3D.b3ShapeDef = reinterpret(shapeDef)
            _ = withUnsafePointer(to: &box) {
                Physics3D.b3CreateHullShape(plate, shapeDef, UnsafeRawPointer($0).assumingMemoryBound(to: Physics3D.b3HullData.self))
            }
            _ = withUnsafePointer(to: &cBox) {
                CBox3D.b3CreateHullShape(cPlate, &cShapeDef, UnsafeRawPointer($0).assumingMemoryBound(to: CBox3D.b3HullData.self))
            }

            for i in 0 ..< 49 {
                var def = Physics3D.b3DefaultBodyDef()
                def.type = Physics3D.b3_dynamicBody
                def.position = Physics3D.b3Vec3(x: Float(i % 7) - 3, y: 1.0 + r.float(0 ... 0.1), z: Float(i / 7) - 3)
                let body = Physics3D.b3CreateBody(scene.world, def)
                var cDef: CBox3D.b3BodyDef = reinterpret(def)
                let cBody = CBox3D.b3CreateBody(scene.cWorld, &cDef)
                scene.bodies.append(StepScene.Body(ids: (body, cBody)))
                let sphere = Physics3D.b3Sphere(center: Physics3D.b3Vec3(x: 0, y: 0, z: 0), radius: 0.4)
                _ = Physics3D.b3CreateSphereShape(body, shapeDef, sphere)
                var cSphere: CBox3D.b3Sphere = reinterpret(sphere)
                _ = CBox3D.b3CreateSphereShape(cBody, &cShapeDef, &cSphere)
            }

            for i in 0 ..< 120 {
                if i % 30 == 29 {
                    scene.perturb(&r, .explode)
                }
                scene.step(1.0 / 60.0, 4, mode: i % 3 == 0 ? .pull : .step)
                guard scene.expectSame("graph overflow") else {
                    return
                }
            }
            let overflow = Physics3D.b3_worlds[Int(scene.world.index1) - 1].constraintGraph.colors[Int(Physics3D.B3_OVERFLOW_INDEX)]
            #expect(overflow.contacts.count + overflow.convexContacts.count > 0, "the overflow color is used")
        }

        @Test func kinematicBodiesAreBox3Ds() {
            // Kinematic bodies moved by target transforms and velocities through dynamic ones.
            var r = Random(seed: 0x5EED_0700)
            let scene = StepScene(&r, bodyCount: 30, ground: 1)
            defer { scene.destroy() }
            for i in 0 ..< 100 {
                for body in scene.bodies where Physics3D.b3Body_GetType(body.ids.0) == Physics3D.b3_kinematicBody && r.int(0 ... 3) == 0 {
                    let target = Physics3D.b3WorldTransform(
                        p: Physics3D.b3Vec3(x: r.float(-6 ... 6), y: r.float(0 ... 6), z: r.float(-6 ... 6)), q: r.quat()
                    )
                    let wake = r.bool()
                    Physics3D.b3Body_SetTargetTransform(body.ids.0, target, 1.0 / 60.0, wake)
                    CBox3D.b3Body_SetTargetTransform(body.ids.1, reinterpret(target), 1.0 / 60.0, wake)
                }
                scene.step(1.0 / 60.0, 4)
                guard scene.expectSame("kinematic step \(i)") else {
                    return
                }
            }
        }

        @Test func farFromTheOriginIsBox3Ds() {
            // A scene far from the origin, where b3Pos keeps precision: relative sweeps, recycling.
            var r = Random(seed: 0x5EED_0720)
            let scene = StepScene(&r, bodyCount: 25, ground: 0)
            defer { scene.destroy() }
            let offset = Physics3D.b3Vec3(x: 3000, y: -200, z: 1500)
            for body in scene.bodies {
                let p = Physics3D.b3Add(Physics3D.b3Body_GetPosition(body.ids.0), offset)
                let q = Physics3D.b3Body_GetRotation(body.ids.0)
                Physics3D.b3Body_SetTransform(body.ids.0, p, q)
                CBox3D.b3Body_SetTransform(body.ids.1, reinterpret(p), reinterpret(q))
            }
            for _ in 0 ..< 100 {
                scene.step(1.0 / 60.0, 4)
                guard scene.expectSame("far") else {
                    return
                }
            }
        }

        @Test func emptyWorldStepsAreBox3Ds() {
            let ours = Physics3D.b3CreateWorld(WorldSettings.defaults.def)
            var cDef = WorldSettings.defaults.cDef
            let theirs = CBox3D.b3CreateWorld(&cDef)
            defer {
                Physics3D.b3DestroyWorld(ours)
                CBox3D.b3DestroyWorld(theirs)
            }
            for dt: Float in [1.0 / 60.0, 0, 1.0 / 30.0, -1, 1.0 / 60.0] {
                Physics3D.b3World_Step(ours, dt, 4)
                CBox3D.b3World_Step(theirs, dt, 4)
                let s = Physics3D.b3_worlds + (Int(ours.index1) - 1)
                let c = C.world(theirs)
                #expect(s.pointee.locked == false)
                #expect(s.pointee.stepContext!.pointee.phase == Physics3D.b3_stepIdle)
                #expect(s.pointee.endEventArrayIndex == c.pointee.endEventArrayIndex)
                #expect(s.pointee.inv_h.bitPattern == c.pointee.inv_h.bitPattern)
                #expect(s.pointee.inv_dt.bitPattern == c.pointee.inv_dt.bitPattern)
                #expect(bytes(s.pointee.maxCapacity) == bytes(c.pointee.maxCapacity))
                #expect(s.pointee.stack.capacity == c.pointee.stack.capacity)
            }
        }
    }
}
