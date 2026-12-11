//
//  JointStepTests+Integration.swift
//  Physics3DTests
//
//  The world step with joints against Box3D's: phase 4's step comparison
//  (StepTests+Integration.swift) over worlds full of joints of every type
//  with every option their definitions have (Oracle+JointWorld.swift's
//  JointDScene): random pairs, chains, ragdoll-like trees, a hub whose
//  joints overflow the constraint graph's colors, joints to static and
//  kinematic bodies, collideConnected on and off, joints that break by
//  force or torque threshold (their joint events destroy them), sleeping
//  with joints, and joints and bodies made, changed and destroyed between
//  steps; stepped with `b3World_Step` and through the pull model. After
//  every step the worlds are compared bit for bit as phase 4 compares them,
//  and every joint, joint sim and island joint link, the joint events, and
//  every joint's `b3Joint_GetConstraintForce`, `b3Joint_GetConstraintTorque`
//  and getters. Some random joint worlds go unstable, in Box3D as in
//  Physics3D (see `JointDScene.maxSpeed` and `step`): a run stops there,
//  and each test expects some of its runs to finish.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

extension WorldSuites {

    @Suite
    struct JointStepIntegrationTests {

        init() {
            C.syncWorldGenerations()
        }

        /// A joint scene stepped `steps` times, changed at random between
        /// steps one time in `changeRate`, compared after each step, with
        /// the joints its joint events report destroyed. Stops at the first
        /// step that differs, and when the scene goes unstable (in both
        /// libraries alike: see `JointDScene.maxSpeed`). Returns the scene's
        /// census and what it saw.
        @discardableResult
        private func run(
            _ name: String, seed: UInt64, settings: WorldSettings = .defaults, ground: Int? = nil, bodyCount: Int, extent: Float = 6,
            layout: JointDLayout, steps: Int, changes: Perturbations = .all, changeRate: Int = 3,
            subSteps: (inout Random) -> Int32 = { r in [1, 2, 4, 4, 4, 8][r.int(0 ... 5)] }, mode: (Int) -> StepMode = { _ in .step }
        ) -> (kinds: Set<String>, toFixed: Int, broken: Int, overflow: Bool, asleep: Bool, unstable: Bool) {
            var r = Random(seed: seed)
            let scene = JointDScene(&r, settings: settings, bodyCount: bodyCount, extent: extent, ground: ground, layout: layout)
            defer { scene.destroy() }
            let census = scene.census
            var asleep = false
            var unstable = false
            func result() -> (Set<String>, Int, Int, Bool, Bool, Bool) {
                (census.kinds, census.toFixed, scene.broken, scene.sawOverflow, asleep, unstable)
            }
            guard scene.expectSame("\(name) seed \(seed): built") else {
                return result()
            }

            for i in 0 ..< steps {
                if scene.isUnstable {
                    unstable = true
                    return result()
                }
                if changeRate > 0 && r.int(0 ... changeRate - 1) == 0 {
                    scene.perturb(&r, changes)
                }
                let n = subSteps(&r)
                guard scene.step(1.0 / 60.0, n, mode: mode(i)) else {
                    unstable = true
                    return result()
                }
                guard scene.expectSame("\(name) seed \(seed): \(mode(i)), \(n) sub-steps") else {
                    return result()
                }
                if Physics3D.b3World_GetAwakeBodyCount(scene.scene.world) < Int32(scene.scene.bodies.count) {
                    asleep = true
                }
                scene.breakJoints(&r)
            }
            return result()
        }

        // MARK: Scenes

        /// Every joint type, between random bodies (static and kinematic
        /// among them) of every ground, with every change between steps.
        @Test(arguments: 0 ..< 5)
        func jointWorldsStepAsBox3Ds(ground: Int) {
            var kinds = Set<String>()
            var toFixed = 0
            var completed = 0
            for k in 0 ..< 3 {
                let seen = run(
                    "ground \(ground)", seed: 0x5EED_5D00 &+ UInt64(ground * 16 + k), ground: ground, bodyCount: 24,
                    layout: JointDLayout(random: 30, breakable: 6), steps: 90
                )
                kinds.formUnion(seen.kinds)
                toFixed += seen.toFixed
                completed += seen.unstable ? 0 : 1
            }
            #expect(kinds.count == jointKindNames.count, "joint kinds made: \(kinds.sorted())")
            #expect(toFixed > 0)
            #expect(completed > 0, "every world went unstable")
        }

        /// Each joint type alone, many of it, so each type's solver runs in
        /// the colors, the overflow and every solver stage.
        @Test(arguments: 0 ..< jointKindNames.count)
        func eachJointTypeStepsAsBox3Ds(kind: Int) {
            var completed = 0
            for k in 0 ..< 4 {
                completed += run(
                    jointKindNames[kind], seed: 0x5EED_5D40 &+ UInt64(kind * 8 + k), bodyCount: 20,
                    layout: JointDLayout(random: 12, chains: 1, hubJoints: 24, kinds: [kind]), steps: 60
                ).unstable ? 0 : 1
            }
            #expect(completed > 0, "every world went unstable")
        }

        /// Chains and ragdoll-like trees of the joints a ragdoll has,
        /// settling until they sleep: sleeping and waking moves the joints
        /// between the awake set and the sleeping sets.
        @Test func chainsAndTreesSleepAsBox3Ds() {
            var asleep = false
            for k in 0 ..< 4 {
                let seen = run(
                    "ragdolls", seed: 0x5EED_5D80 &+ UInt64(k), bodyCount: 24,
                    layout: JointDLayout(chains: 2, chainLength: 6, trees: 2, treeSize: 9, kinds: [2, 5, 7, 8, 9, 11, 12]), steps: 240,
                    changes: [.awake, .velocity, .force], changeRate: 40
                )
                asleep = asleep || seen.asleep
            }
            #expect(asleep, "no body fell asleep")
        }

        /// A hub body with more joints than the graph has colors: the rest
        /// go to the overflow, solved by joint.c's `_Overflow` functions.
        @Test func overflowJointsStepAsBox3Ds() {
            var overflow = false
            for k in 0 ..< 4 {
                let seen = run(
                    "hub", seed: 0x5EED_5DC0 &+ UInt64(k), bodyCount: 40, layout: JointDLayout(random: 6, hubJoints: 48), steps: 60,
                    changes: [.velocity, .force, .awake, .create], changeRate: 6
                )
                overflow = overflow || seen.overflow
            }
            #expect(overflow, "no joint went to the overflow")
        }

        /// Low force and torque thresholds: joint events every step, and
        /// the joints they report destroyed.
        @Test func breakingJointsAreBox3Ds() {
            var broken = 0
            for k in 0 ..< 4 {
                broken += run(
                    "breaking", seed: 0x5EED_5E00 &+ UInt64(k), bodyCount: 24, layout: JointDLayout(random: 24, chains: 2, breakable: 1), steps: 90
                ).broken
            }
            #expect(broken > 0, "no joint broke")
        }

        /// Joints made, destroyed, retuned and re-framed, and bodies made,
        /// destroyed, disabled and retyped, often.
        @Test func changingJointWorldsAreBox3Ds() {
            var completed = 0
            for k in 0 ..< 6 {
                completed += run(
                    "changing", seed: 0x5EED_5E40 &+ UInt64(k), bodyCount: 20, layout: JointDLayout(random: 16, chains: 1, trees: 1, breakable: 8),
                    steps: 100, changeRate: 1
                ).unstable ? 0 : 1
            }
            #expect(completed > 0, "every world went unstable")
        }

        /// Random world settings: sleep and continuous off, other gravity,
        /// contact tuning.
        @Test func jointWorldsWithRandomSettingsAreBox3Ds() {
            var completed = 0
            for k in 0 ..< 6 {
                var r = Random(seed: 0x5EED_5E80 &+ UInt64(k))
                var settings = WorldSettings.random(&r)
                settings.workerCount = 1
                completed += run(
                    "settings", seed: 0x5EED_5E90 &+ UInt64(k), settings: settings, bodyCount: 20, layout: JointDLayout(random: 20, chains: 1), steps: 60
                ).unstable ? 0 : 1
            }
            #expect(completed > 0, "every world went unstable")
        }

        /// The pull model in both, and Physics3D pulling against Box3D's
        /// `b3World_Step`.
        @Test func pulledJointStepsAreBox3Ds() {
            var completed = 0
            for k in 0 ..< 3 {
                completed += run(
                    "pull", seed: 0x5EED_5EC0 &+ UInt64(k), bodyCount: 20, layout: JointDLayout(random: 20, hubJoints: 30), steps: 50,
                    mode: { i in i % 3 == 2 ? .pullAgainstStep : .pull }
                ).unstable ? 0 : 1
            }
            #expect(completed > 0, "every world went unstable")
        }

        /// The constraint forces and torques after a step of every joint
        /// type, through the public API, also with no step since a change.
        @Test func constraintForcesAreBox3Ds() {
            var r = Random(seed: 0x5EED_5F00)
            let scene = JointDScene(&r, bodyCount: 26, layout: JointDLayout(random: 52))
            defer { scene.destroy() }
            for step in 0 ..< 30 where scene.isUnstable == false {
                guard scene.step(1.0 / 60.0, 4) else {
                    break
                }
                guard scene.expectSame("forces, step \(step)") else {
                    return
                }
                if step % 5 == 0 {
                    scene.perturb(&r, [.velocity, .force])
                    guard scene.expectSame("forces, step \(step), changed") else {
                        return
                    }
                }
            }
            #expect(scene.joints.contains { Physics3D.b3Length(Physics3D.b3Joint_GetConstraintForce($0.ids.1)) > 0 })
            #expect(scene.joints.contains { Physics3D.b3Length(Physics3D.b3Joint_GetConstraintTorque($0.ids.1)) > 0 })
        }
    }
}
