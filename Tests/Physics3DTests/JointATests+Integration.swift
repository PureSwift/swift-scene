//
//  JointATests+Integration.swift
//  Physics3DTests
//
//  The revolute, prismatic, weld, parallel and motion lock joints in stepped
//  worlds, against Box3D's: the same seeded world built through both
//  libraries' APIs (Oracle+JointA.swift) and stepped by each, with a random
//  setter of these types or a body move between steps. After every step each
//  joint's getters (motor force and torque, angle, translation and speed
//  among them), its sim's bytes and every body's state are compared. The
//  step reaches the per-type functions through joint.c's dispatch
//  (JointDispatch.swift).
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

extension WorldSuites {

    @Suite struct JointAIntegrationTests {

        init() {
            C.syncWorldGenerations()
        }

        @Test(arguments: 0 ..< UInt64(24))
        func steppedJointsAreBox3Ds(seed: UInt64) {
            var r = Random(seed: 55_000 &+ seed)
            let scene = JointAScene(&r, both: true, shapes: r.int(0 ... 4) != 0)
            defer { scene.destroy() }
            let cWorld = C.world(scene.cWorld)
            let sWorld = Physics3D.b3GetWorldFromId(scene.sWorld!)

            for step in 0 ..< r.int(20 ... 80) {
                var what = "step"
                if r.int(0 ... 2) == 0 {
                    what = jointARandomCall(scene, &r)
                }
                if r.int(0 ... 19) == 0 {
                    let enabled = r.int(0 ... 2) != 0
                    CBox3D.b3World_EnableWarmStarting(scene.cWorld, enabled)
                    Physics3D.b3World_EnableWarmStarting(scene.sWorld!, enabled)
                }
                let timeStep: Float = r.int(0 ... 4) == 0 ? 1.0 / 30.0 : 1.0 / 60.0
                let subStepCount = Int32(r.int(1 ... 6))
                CBox3D.b3World_Step(scene.cWorld, timeStep, subStepCount)
                Physics3D.b3World_Step(scene.sWorld!, timeStep, subStepCount)

                if let d = jointACompareAll(scene) ?? jointACompareStepped(scene, cWorld, sWorld) {
                    Issue.record("seed \(seed), step \(step) after \(what): \(d)")
                    return
                }
            }
        }
    }
}

/// Every joint's sim bytes and every body's state: the first difference.
private func jointACompareStepped(_ scene: JointAScene, _ cWorld: P3World, _ sWorld: P3World) -> String? {
    for (_, sj, _) in scene.joints {
        let id = sj!.index1 - 1
        let cSim = Physics3D.b3GetJointSim(cWorld, Physics3D.b3Array_Get(cWorld.pointee.joints, id))
        let sSim = Physics3D.b3GetJointSim(sWorld, Physics3D.b3Array_Get(sWorld.pointee.joints, id))
        if !sameWords(cSim.pointee, sSim.pointee) {
            let offset = zip(bytes(cSim.pointee), bytes(sSim.pointee)).enumerated().first { $0.element.0 != $0.element.1 }?.offset
            return "joint \(id) sim differs at byte \(offset.map(String.init) ?? "?")"
        }
    }
    for (cb, sb) in scene.bodies {
        let c = (CBox3D.b3Body_GetPosition(cb), CBox3D.b3Body_GetRotation(cb), CBox3D.b3Body_GetLinearVelocity(cb), CBox3D.b3Body_GetAngularVelocity(cb))
        let s = (Physics3D.b3Body_GetPosition(sb!), Physics3D.b3Body_GetRotation(sb!), Physics3D.b3Body_GetLinearVelocity(sb!), Physics3D.b3Body_GetAngularVelocity(sb!))
        if !sameWords(c, s) {
            return "body \(sb!.index1 - 1) state \(c) vs \(s)"
        }
        if CBox3D.b3Body_IsAwake(cb) != Physics3D.b3Body_IsAwake(sb!) {
            return "body \(sb!.index1 - 1) awake"
        }
    }
    return nil
}
