//
//  StepTests.swift
//  Physics3DTests
//
//  physics_world.c's step machinery that runs without the solver, against
//  Box3D's: `b3PrepareStepContext` over random settings, time steps and
//  sub-step counts; and the whole step with a zero time step, which finds
//  pairs, runs the narrow phase (`b3BeginCollide`, `b3CollideTask` with
//  its contact recycling, `b3EndCollide`'s contact state changes and
//  events) and the sensors, and skips the solve. Seeded scenes of every
//  body type and shape kind (spheres, capsules, boxes, hulls, transformed
//  hulls, sensors, over a box, wave mesh, height field or baked compound
//  ground) are moved, woken, put to sleep, made, destroyed, exploded,
//  disabled, retyped and reshaped between steps, stepped with
//  `b3World_Step` or the pull model in each library, and compared after
//  every step.
//
//  The steps with a positive time step, which need the solver, are in
//  StepTests+Integration.swift.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

extension WorldSuites {

    @Suite struct StepTests {

        init() {
            C.syncWorldGenerations()
        }

        // MARK: Step context

        @Test func prepareStepContextIsBox3Ds() {
            var r = Random(seed: 0x5EED_0401)
            let world = UnsafeMutablePointer<Physics3D.b3World>.allocate(capacity: 1)
            let cWorld = UnsafeMutablePointer<Physics3D.b3World>.allocate(capacity: 1)
            let context = UnsafeMutablePointer<Physics3D.b3StepContext>.allocate(capacity: 1)
            let cContext = UnsafeMutablePointer<Physics3D.b3StepContext>.allocate(capacity: 1)
            defer {
                world.deallocate()
                cWorld.deallocate()
                context.deallocate()
                cContext.deallocate()
            }

            let timeSteps: [Float] = [0, -0, -1.0 / 60.0, 1.0 / 60.0, 1.0 / 30.0, 1.0 / 240.0, 1.0e-7, 0.5, 4, Float.leastNormalMagnitude / 4]
            for i in 0 ..< 4000 {
                world.initialize(to: Physics3D.b3World())
                world.pointee.contactHertz = r.int(0 ... 5) == 0 ? 0 : r.float(0 ... 240)
                world.pointee.contactDampingRatio = r.float(0 ... 20)
                world.pointee.maxLinearSpeed = r.float(0.5 ... 500)
                world.pointee.enableWarmStarting = r.bool()
                cWorld.initialize(to: world.pointee)

                context.initialize(to: Physics3D.b3StepContext())
                context.pointee.dt = r.int(0 ... 1) == 0 ? timeSteps[r.int(0 ... timeSteps.count - 1)] : r.float(-0.1 ... 0.2)
                context.pointee.subStepCount = Int32(r.int(-2 ... 16))
                context.pointee.world = world
                cContext.initialize(to: context.pointee)
                cContext.pointee.world = cWorld

                Physics3D.b3PrepareStepContext(world, context)
                CBox3DInternal.b3x_PrepareStepContext(cWorld, cContext)

                let s = context.pointee
                let c = cContext.pointee
                let comment = "case \(i): dt \(s.dt), \(s.subStepCount) sub-steps"
                #expect(s.subStepCount == c.subStepCount, "\(comment)")
                #expect(s.inv_dt.bitPattern == c.inv_dt.bitPattern, "\(comment)")
                #expect(s.h.bitPattern == c.h.bitPattern, "\(comment)")
                #expect(s.inv_h.bitPattern == c.inv_h.bitPattern, "\(comment)")
                #expect(bytes(s.contactSoftness) == bytes(c.contactSoftness), "\(comment)")
                #expect(bytes(s.staticSoftness) == bytes(c.staticSoftness), "\(comment)")
                #expect(s.maxLinearVelocity.bitPattern == c.maxLinearVelocity.bitPattern, "\(comment)")
                #expect(s.enableWarmStarting == c.enableWarmStarting, "\(comment)")
                #expect(world.pointee.inv_h.bitPattern == cWorld.pointee.inv_h.bitPattern, "\(comment)")
                #expect(world.pointee.inv_dt.bitPattern == cWorld.pointee.inv_dt.bitPattern, "\(comment)")

                world.deinitialize(count: 1)
                cWorld.deinitialize(count: 1)
                context.deinitialize(count: 1)
                cContext.deinitialize(count: 1)
            }
        }

        @Test func stepDriverHasBox3DsLayout() {
            typealias D = Physics3D.b3StepDriver
            #expect(MemoryLayout<D>.stride == Int(CBox3DInternal.b3x_StepDriverSize()))
            #expect(MemoryLayout<D>.alignment == Int(CBox3DInternal.b3x_StepDriverAlignment()))
            #expect(MemoryLayout<D>.offset(of: \.world) == Int(CBox3DInternal.b3x_StepDriverOffset(0)))
            #expect(MemoryLayout<D>.offset(of: \.treeTask) == Int(CBox3DInternal.b3x_StepDriverOffset(1)))
            #expect(MemoryLayout<D>.offset(of: \.enqueueCount) == Int(CBox3DInternal.b3x_StepDriverOffset(2)))
            #expect(MemoryLayout<D>.offset(of: \.useFinish) == Int(CBox3DInternal.b3x_StepDriverOffset(3)))
        }

        @Test func resetTaskBatchStartsAfterTheTreeTask() {
            let context = UnsafeMutablePointer<Physics3D.b3StepContext>.allocate(capacity: 1)
            defer { context.deallocate() }
            context.initialize(to: Physics3D.b3StepContext())
            context.pointee.batchTaskBase = 0
            context.pointee.batchTaskCount = 5
            context.pointee.joinTree = true
            Physics3D.b3ResetTaskBatch(context)
            #expect(context.pointee.batchTaskBase == 1)
            #expect(context.pointee.batchTaskCount == 0)
            #expect(context.pointee.joinTree == false)
        }

        // MARK: Zero time steps

        /// A scene stepped `steps` times with a zero time step, changed
        /// between steps, compared after each.
        private func runZero(seed: UInt64, ground: Int?, bodyCount: Int, steps: Int, mode: (Int) -> StepMode, settings: WorldSettings = .defaults) {
            var r = Random(seed: seed)
            let scene = StepScene(&r, settings: settings, bodyCount: bodyCount, ground: ground)
            defer { scene.destroy() }
            guard scene.expectSame("seed \(seed): built") else {
                return
            }

            let zeroChanges: Perturbations = [.move, .awake, .create, .destroy, .explode, .settings, .enable, .bullet, .type, .shapes, .velocity, .force]
            for i in 0 ..< steps {
                for _ in 0 ..< r.int(0 ... 3) {
                    // Mostly moves, so contacts begin, persist, recycle and end.
                    scene.perturb(&r, r.int(0 ... 2) == 0 ? zeroChanges : .move)
                }
                let subSteps = Int32(r.int(0 ... 8))
                scene.step(r.int(0 ... 9) == 0 ? -0.0 : 0, subSteps, mode: mode(i))
                guard scene.expectSame("seed \(seed), ground \(ground ?? -1): \(mode(i)), \(subSteps) sub-steps") else {
                    return
                }
            }
        }

        @Test(arguments: 0 ..< 5)
        func zeroStepsAreBox3Ds(ground: Int) {
            for k in 0 ..< 4 {
                runZero(seed: 0x5EED_0410 &+ UInt64(ground * 16 + k), ground: ground, bodyCount: 30, steps: 40, mode: { _ in .step })
            }
        }

        @Test func zeroStepsPulledAreBox3Ds() {
            for k in 0 ..< 6 {
                runZero(
                    seed: 0x5EED_0480 &+ UInt64(k), ground: nil, bodyCount: 25, steps: 30,
                    mode: { i in StepMode.allCases[(i + k) % StepMode.allCases.count] }
                )
            }
        }

        @Test func zeroStepsOfCrowdedScenesAreBox3Ds() {
            for k in 0 ..< 3 {
                var settings = WorldSettings.defaults
                settings.enableSleep = k != 0
                runZero(seed: 0x5EED_04C0 &+ UInt64(k), ground: 4, bodyCount: 120, steps: 25, mode: { _ in .step }, settings: settings)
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
            for dt: Float in [0, -0, -1, 0] {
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

        /// The stages before the solver run inline, so with a zero time step,
        /// which skips the solver, `b3World_BeginStep` returns an empty batch:
        /// it completes the step.
        @Test func beginStepCompletesTheStep() {
            var r = Random(seed: 0x5EED_04F0)
            let scene = StepScene(&r, bodyCount: 20, ground: 0)
            defer { scene.destroy() }
            for _ in 0 ..< 5 {
                let batch = Physics3D.b3World_BeginStep(scene.world, 0, 4)
                #expect(batch.count == 0)
                #expect(batch.joinCount == 0)
                let s = Physics3D.b3_worlds + (Int(scene.world.index1) - 1)
                #expect(s.pointee.locked == false)
                #expect(s.pointee.stepContext!.pointee.phase == Physics3D.b3_stepIdle)
                CBox3D.b3World_Step(scene.cWorld, 0, 4)
                scene.stepIndex += 1
                scene.expectSame("pulled")
            }
        }
    }
}
