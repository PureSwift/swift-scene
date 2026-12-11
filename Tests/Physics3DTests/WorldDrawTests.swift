//
//  WorldDrawTests.swift
//  Physics3DTests
//
//  physics_world.c's `b3World_Draw` against Box3D's, in worlds without
//  joints: seeded scenes (Oracle+Step.swift's StepScene: every shape kind,
//  sensors, static, kinematic and dynamic bodies, a box, mesh, height
//  field or compound ground) with named bodies, custom shape colors, debug
//  points and lines, stepped (so there are contacts, islands, sleeping and
//  disabled bodies) and drawn in both libraries with every draw flag, alone
//  and at random, culled by drawing bounds and mask bits. Every callback
//  call and its arguments, every debug shape made and destroyed, and the
//  worlds after (the draw's bit sets) are compared in order.
//
//  Worlds with joints are drawn in WorldDrawTests+Integration.swift.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

extension WorldSuites {

    @Suite struct WorldDrawTests {

        init() {
            C.syncWorldGenerations()
        }

        /// A seeded scene, drawn after each of `steps` steps with a random
        /// configuration and with each flag alone.
        @discardableResult
        private func run(
            _ name: String, seed: UInt64, ground: Int? = nil, bodyCount: Int, steps: Int, debugShapes: Bool = true, changes: Perturbations = .all
        ) -> [String: Int] {
            var r = Random(seed: seed)
            drawDOurs.reset()
            drawDTheirs.reset()
            let scene = StepScene(&r, bodyCount: bodyCount, ground: ground)
            defer {
                scene.destroy()
                drawDOurs.reset()
                drawDTheirs.reset()
            }
            var seen: [String: Int] {
                drawDOurs.seen.merging(["created": drawDOurs.created.count, "destroyed": drawDOurs.destroyed.count]) { a, _ in a }
            }
            if debugShapes {
                drawDInstallDebugShapes(scene.world, scene.cWorld)
            }
            scene.decorate(&r)

            guard scene.expectSameDrawing(.all, "\(name) seed \(seed): built") else {
                return seen
            }
            for step in 0 ..< steps {
                if r.int(0 ... 2) == 0 {
                    scene.perturb(&r, changes)
                }
                scene.step(1.0 / 60.0, 4)
                scene.addDebugPoints(&r)
                let tag = "\(name) seed \(seed), step \(step)"
                guard scene.expectSameDrawing(.random(&r, extent: scene.extent), tag) else {
                    return seen
                }
                if step % 8 == 0 {
                    for config in Self.eachFlag {
                        guard scene.expectSameDrawing(config, tag) else {
                            return seen
                        }
                    }
                    guard scene.expectSameDrawing(.all, tag) else {
                        return seen
                    }
                }
            }
            return seen
        }

        /// Each flag alone, over all of the scene.
        static var eachFlag: [DrawDConfig] {
            var configs: [DrawDConfig] = []
            func with(_ change: (inout DrawDConfig) -> Void) {
                var c = DrawDConfig()
                c.drawShapes = false
                c.drawJoints = false
                change(&c)
                configs.append(c)
            }
            with { $0.drawShapes = true }
            with { $0.drawJoints = true }
            with { $0.drawBounds = true }
            with { $0.drawMass = true }
            with { $0.drawSleep = true }
            with { $0.drawBodyNames = true }
            with { $0.drawContacts = true }
            with { $0.drawContacts = true; $0.drawAnchorA = true }
            with { $0.drawContacts = true; $0.drawGraphColors = true }
            with { $0.drawContacts = true; $0.drawContactFeatures = true }
            with { $0.drawContacts = true; $0.drawContactNormals = true }
            with { $0.drawContacts = true; $0.drawContactForces = true }
            with { $0.drawContacts = true; $0.drawContactForces = true; $0.drawAnchorA = true }
            with { $0.drawIslands = true }
            return configs
        }

        @Test(arguments: 0 ..< 5)
        func drawingIsBox3Ds(ground: Int) {
            var seen: [String: Int] = [:]
            for k in 0 ..< 3 {
                seen.merge(run("ground \(ground)", seed: 0xD4A3_0500 &+ UInt64(ground * 16 + k), ground: ground, bodyCount: 30, steps: 40)) { $0 + $1 }
            }
            // Every callback the drawing makes in a world without joints was made.
            for kind in ["shape", "segment", "transform", "point", "bounds", "string", "created"] {
                #expect(seen[kind, default: 0] > 0, "no \(kind) calls: \(seen)")
            }
        }

        @Test func drawingWithoutDebugShapesIsBox3Ds() {
            for k in 0 ..< 4 {
                run("no debug shapes", seed: 0xD4A3_0600 &+ UInt64(k), bodyCount: 25, steps: 20, debugShapes: false)
            }
        }

        /// Long enough for bodies to fall asleep: sleeping bodies draw no
        /// contacts or sleep state.
        @Test func drawingSleepingWorldsIsBox3Ds() {
            for k in 0 ..< 3 {
                run("settling", seed: 0xD4A3_0700 &+ UInt64(k), bodyCount: 20, steps: 160, changes: [])
            }
        }

        /// Shapes and bodies destroyed and made between draws: the debug
        /// shapes they had are destroyed, the new ones made on the next draw.
        @Test func debugShapesFollowShapesAsBox3Ds() {
            var destroyed = 0
            for k in 0 ..< 4 {
                destroyed += run("shapes", seed: 0xD4A3_0800 &+ UInt64(k), bodyCount: 20, steps: 30, changes: [.shapes, .destroy, .create, .enable, .type])["destroyed", default: 0]
            }
            #expect(destroyed > 0)
        }
    }
}

/// physics_world.c's file-local `DrawContext`, which C measures in
/// wrapper_draw_d.c.
@Suite struct DrawContextLayoutTests {
    @Test func drawContextIsCs() {
        #expect(MemoryLayout<Physics3D.DrawContext>.size == Int(b3x_DrawContextSize()))
        #expect(MemoryLayout<Physics3D.DrawContext>.alignment == Int(b3x_DrawContextAlignment()))
        #expect(MemoryLayout<Physics3D.DrawContext>.offset(of: \.draw) == Int(b3x_DrawContextDrawOffset()))
    }
}
