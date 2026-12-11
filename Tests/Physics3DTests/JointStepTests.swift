//
//  JointStepTests.swift
//  Physics3DTests
//
//  joint.c's dispatch in worlds whose joints are all filter joints, which
//  the dispatch handles itself (no per-type file): stepped and drawn in
//  both libraries, compared as JointStepTests+Integration.swift and
//  WorldDrawTests+Integration.swift compare worlds of every joint type.
//  Prepare sets each joint's constraint softness, the constraint force
//  and torque are zero, and a filter joint draws a segment.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

extension WorldSuites {

    @Suite struct FilterJointStepTests {

        init() {
            C.syncWorldGenerations()
        }

        private static let filterKind = jointKindNames.firstIndex(of: "filter")!

        @Test(arguments: 0 ..< 5)
        func filterJointWorldsStepAsBox3Ds(ground: Int) {
            for k in 0 ..< 2 {
                var r = Random(seed: 0x5EED_F100 &+ UInt64(ground * 16 + k))
                let scene = JointDScene(
                    &r, bodyCount: 24, ground: ground,
                    layout: JointDLayout(random: 20, chains: 1, trees: 1, hubJoints: 30, kinds: [Self.filterKind], breakable: 4)
                )
                defer { scene.destroy() }
                guard scene.expectSame("filter seed \(k): built") else {
                    return
                }
                for step in 0 ..< 60 where scene.isUnstable == false {
                    if r.int(0 ... 2) == 0 {
                        scene.perturb(&r, .all)
                    }
                    guard scene.step(1.0 / 60.0, 4, mode: step % 5 == 4 ? .pull : .step) else {
                        break
                    }
                    guard scene.expectSame("filter ground \(ground) seed \(k), step \(step)") else {
                        return
                    }
                    scene.breakJoints(&r)
                }
                // The joints' softness is the dispatch's: compare one by hand too.
                for joint in scene.joints {
                    #expect(bytes(Physics3D.b3Joint_GetConstraintForce(joint.ids.1)) == bytes(Physics3D.b3Vec3_zero))
                    #expect(bytes(Physics3D.b3Joint_GetConstraintTorque(joint.ids.1)) == bytes(Physics3D.b3Vec3_zero))
                }
            }
        }

        @Test func drawingFilterJointWorldsIsBox3Ds() {
            var segments = 0
            for k in 0 ..< 4 {
                var r = Random(seed: 0x5EED_F200 &+ UInt64(k))
                drawDOurs.reset()
                drawDTheirs.reset()
                let scene = JointDScene(&r, bodyCount: 20, layout: JointDLayout(random: 24, hubJoints: 30, kinds: [Self.filterKind]))
                defer {
                    scene.destroy()
                    drawDOurs.reset()
                    drawDTheirs.reset()
                }
                drawDInstallDebugShapes(scene.scene.world, scene.scene.cWorld)
                guard scene.scene.expectSameDrawing(.all, "filter draw seed \(k): built") else {
                    return
                }
                for step in 0 ..< 20 {
                    if r.int(0 ... 2) == 0 {
                        scene.perturb(&r, .all)
                    }
                    guard scene.step(1.0 / 60.0, 4) else {
                        break
                    }
                    var joints = DrawDConfig()
                    joints.drawShapes = false
                    joints.drawJointExtras = r.bool()
                    joints.drawGraphColors = r.bool()
                    joints.jointScale = r.float(0 ... 2)
                    guard scene.scene.expectSameDrawing(joints, "filter draw seed \(k), step \(step)"),
                        scene.scene.expectSameDrawing(.random(&r, extent: scene.scene.extent), "filter draw seed \(k), step \(step)"),
                        scene.scene.expectSameDrawing(.all, "filter draw seed \(k), step \(step)")
                    else {
                        return
                    }
                    segments += drawDOurs.seen["segment", default: 0]
                }
            }
            #expect(segments > 0)
        }
    }
}
