//
//  WorldDrawTests+Integration.swift
//  Physics3DTests
//
//  `b3World_Draw` of worlds with joints against Box3D's: JointDScenes
//  (Oracle+JointWorld.swift) with joints of every type, stepped, drawn with
//  every draw flag (joints, joint extras with each joint's constraint force
//  and torque, graph colors), at random joint and force scales, with bodies
//  disabled and asleep, culled by drawing bounds and mask bits. Every
//  callback call and its arguments, every debug shape, and the worlds after
//  are compared in order (Oracle+WorldDraw.swift).
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

extension WorldSuites {

    @Suite
    struct WorldDrawIntegrationTests {

        init() {
            C.syncWorldGenerations()
        }

        @discardableResult
        private func run(_ name: String, seed: UInt64, ground: Int? = nil, bodyCount: Int, layout: JointDLayout, steps: Int) -> [String: Int] {
            var r = Random(seed: seed)
            drawDOurs.reset()
            drawDTheirs.reset()
            let scene = JointDScene(&r, bodyCount: bodyCount, ground: ground, layout: layout)
            defer {
                scene.destroy()
                drawDOurs.reset()
                drawDTheirs.reset()
            }
            var seen: [String: Int] {
                drawDOurs.seen
            }
            drawDInstallDebugShapes(scene.scene.world, scene.scene.cWorld)
            scene.scene.decorate(&r)

            // Before any step: no constraint forces yet, and the joints'
            // first draw.
            guard scene.scene.expectSameDrawing(.all, "\(name) seed \(seed): built") else {
                return seen
            }
            for step in 0 ..< steps where scene.isUnstable == false {
                if r.int(0 ... 2) == 0 {
                    scene.perturb(&r, .all)
                }
                guard scene.step(1.0 / 60.0, 4) else {
                    break
                }
                scene.breakJoints(&r)
                scene.scene.addDebugPoints(&r)
                let tag = "\(name) seed \(seed), step \(step)"
                guard scene.scene.expectSameDrawing(.random(&r, extent: scene.scene.extent), tag) else {
                    return seen
                }
                if step % 6 == 0 {
                    var joints = DrawDConfig()
                    joints.drawShapes = false
                    joints.jointScale = r.float(0 ... 4)
                    guard scene.scene.expectSameDrawing(joints, "\(tag), joints") else {
                        return seen
                    }
                    joints.drawJointExtras = true
                    joints.forceScale = r.float(0 ... 0.1)
                    guard scene.scene.expectSameDrawing(joints, "\(tag), joint extras") else {
                        return seen
                    }
                    joints.drawGraphColors = true
                    guard scene.scene.expectSameDrawing(joints, "\(tag), joint graph colors") else {
                        return seen
                    }
                    guard scene.scene.expectSameDrawing(.all, tag) else {
                        return seen
                    }
                }
            }
            return seen
        }

        @Test(arguments: 0 ..< 5)
        func drawingJointWorldsIsBox3Ds(ground: Int) {
            var seen: [String: Int] = [:]
            for k in 0 ..< 3 {
                let s = run(
                    "ground \(ground)", seed: 0xD4A3_5D00 &+ UInt64(ground * 16 + k), ground: ground, bodyCount: 24,
                    layout: JointDLayout(random: 30, chains: 1, trees: 1, breakable: 8), steps: 30
                )
                seen.merge(s) { $0 + $1 }
            }
            for kind in ["shape", "segment", "transform", "point", "bounds", "string"] {
                #expect(seen[kind, default: 0] > 0, "no \(kind) calls: \(seen)")
            }
        }

        /// Each joint type alone, so each type's drawing runs, with the
        /// dispatch's joint extras and graph colors.
        @Test(arguments: 0 ..< jointKindNames.count)
        func drawingEachJointTypeIsBox3Ds(kind: Int) {
            run(jointKindNames[kind], seed: 0xD4A3_5D80 &+ UInt64(kind), bodyCount: 16, layout: JointDLayout(random: 16, hubJoints: 24, kinds: [kind]), steps: 12)
        }
    }
}
