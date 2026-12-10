//
//  JointTests+Integration.swift
//  Physics3DTests
//
//  joint.c's generic part, island.c and solver_set.c against Box3D's
//  through the public API: the same seeded world built in each library
//  (bodies of every type, awake, asleep and disabled, without shapes, so
//  no contacts), then the same run of joint creations of every type,
//  destructions, setters (b3Joint_SetCollideConnected among them) and body
//  wakes. After each the worlds' bodies, joints, islands, solver sets and
//  constraint graphs are compared (Oracle+Islands.swift's diffWorlds), and
//  every joint's getters.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

extension WorldSuites {

@Suite struct JointIntegrationTests {

    @Test(arguments: 1 ... 24 as ClosedRange<UInt64>)
    func jointsThroughTheWorldAPIAreBox3Ds(seed: UInt64) {
        var random = Random(seed: seed &* 2_147_483_647)

        let sWorldDef = Physics3D.b3DefaultWorldDef()
        var cWorldDef = CBox3D.b3DefaultWorldDef()
        let cWorld = CBox3D.b3CreateWorld(&cWorldDef)
        let sWorld = Physics3D.b3CreateWorld(sWorldDef)
        defer {
            CBox3D.b3DestroyWorld(cWorld)
            Physics3D.b3DestroyWorld(sWorld)
        }
        let c = CBox3DInternal.b3x_WorldFromId(cWorld)!.assumingMemoryBound(to: Physics3D.b3World.self)
        let s = Physics3D.b3GetWorldFromId(sWorld)

        // Bodies: static, kinematic and dynamic; some asleep, some disabled.
        var bodies: [(CBox3D.b3BodyId, Physics3D.b3BodyId)] = []
        for _ in 0 ..< random.int(2 ... 40) {
            var def = Physics3D.b3DefaultBodyDef()
            let roll = random.int(0 ... 9)
            def.type = roll == 0 ? Physics3D.b3_staticBody : roll == 1 ? Physics3D.b3_kinematicBody : Physics3D.b3_dynamicBody
            def.position = random.vec3(-20 ... 20)
            def.rotation = random.quat()
            def.isAwake = random.int(0 ... 3) != 0
            def.isEnabled = random.int(0 ... 7) != 0
            def.enableSleep = random.int(0 ... 7) != 0
            var cdef = reinterpretDef(def, as: CBox3D.b3BodyDef.self)
            bodies.append((CBox3D.b3CreateBody(cWorld, &cdef), Physics3D.b3CreateBody(sWorld, def)))
        }
        if let d = diffWorlds(c, s) {
            Issue.record("seed \(seed), bodies: \(d)")
            return
        }

        var joints: [(CBox3D.b3JointId, Physics3D.b3JointId)] = []
        for step in 0 ..< random.int(20 ... 160) {
            var what = ""
            let operation = random.int(0 ... 9)
            if operation < 5 || joints.isEmpty {
                let a = random.int(0 ... bodies.count - 1)
                var b = a
                while b == a {
                    b = random.int(0 ... bodies.count - 1)
                }
                let kind = random.int(0 ... jointKindNames.count - 1)
                what = "create \(jointKindNames[kind]) joint between \(a) and \(b)"
                let ids = createSeededJoint(kind, &random, cWorld, sWorld, bodies[a].1, bodies[b].1, collideConnected: random.bool())
                joints.append(ids)
            } else {
                let index = random.int(0 ... joints.count - 1)
                let (cj, sj) = joints[index]
                switch operation {
                case 5:
                    let wake = random.bool()
                    what = "destroy joint \(sj.index1 - 1), wake \(wake)"
                    CBox3D.b3DestroyJoint(cj, wake)
                    Physics3D.b3DestroyJoint(sj, wake)
                    joints.remove(at: index)
                case 6:
                    let frame = random.transform(-3 ... 3)
                    what = "set local frames of \(sj.index1 - 1)"
                    if random.bool() {
                        CBox3D.b3Joint_SetLocalFrameA(cj, reinterpret(frame))
                        Physics3D.b3Joint_SetLocalFrameA(sj, frame)
                    } else {
                        CBox3D.b3Joint_SetLocalFrameB(cj, reinterpret(frame))
                        Physics3D.b3Joint_SetLocalFrameB(sj, frame)
                    }
                case 7:
                    let hertz = random.float(0 ... 100)
                    let damping = random.float(0 ... 10)
                    let force = random.float(0 ... 1000)
                    let torque = random.float(0 ... 1000)
                    let userData = UnsafeMutableRawPointer(bitPattern: UInt(random.next() % 0xFFFF))
                    what = "set tuning, thresholds and user data of \(sj.index1 - 1)"
                    CBox3D.b3Joint_SetConstraintTuning(cj, hertz, damping)
                    Physics3D.b3Joint_SetConstraintTuning(sj, hertz, damping)
                    CBox3D.b3Joint_SetForceThreshold(cj, force)
                    Physics3D.b3Joint_SetForceThreshold(sj, force)
                    CBox3D.b3Joint_SetTorqueThreshold(cj, torque)
                    Physics3D.b3Joint_SetTorqueThreshold(sj, torque)
                    CBox3D.b3Joint_SetUserData(cj, userData)
                    Physics3D.b3Joint_SetUserData(sj, userData)
                case 8:
                    let collide = random.bool()
                    what = "set collide connected of \(sj.index1 - 1) to \(collide)"
                    CBox3D.b3Joint_SetCollideConnected(cj, collide)
                    Physics3D.b3Joint_SetCollideConnected(sj, collide)
                default:
                    what = "wake bodies of \(sj.index1 - 1)"
                    CBox3D.b3Joint_WakeBodies(cj)
                    Physics3D.b3Joint_WakeBodies(sj)
                }
            }

            if let d = diffWorlds(c, s) {
                Issue.record("seed \(seed), step \(step), \(what): \(d)")
                return
            }
            for (cj, sj) in joints {
                if let d = diffJointGetters(cj, sj, sameWorlds: false) {
                    Issue.record("seed \(seed), step \(step), \(what): joint \(sj.index1 - 1) \(d)")
                    return
                }
            }
        }
    }
}

}
