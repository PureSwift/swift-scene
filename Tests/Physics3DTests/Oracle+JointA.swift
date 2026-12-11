//
//  Oracle+JointA.swift
//  Physics3DTests
//
//  Seeded worlds full of revolute, prismatic, weld, parallel and motion lock
//  joints, for the tests of RevoluteJoint.swift, PrismaticJoint.swift,
//  WeldJoint.swift, ParallelJoint.swift and MotionLockJoint.swift: the
//  definitions, built in Physics3D's types and passed to Box3D reinterpreted
//  (the layouts are the same), and the bodies they join (dynamic bodies of
//  several shapes, some with fixed rotation or no shapes, kinematic bodies
//  and a static ground).
//

import CBox3D
import CBox3DInternal
@testable import Physics3D

/// The joint types these tests cover, as `jointKindNames` indexes.
let jointAKinds = [2, 5, 7, 8, 11]

/// Physics3D's joint type of a `jointAKinds` kind.
func jointAType(_ kind: Int) -> Physics3D.b3JointType {
    switch kind {
    case 2: Physics3D.b3_motionLockJoint
    case 5: Physics3D.b3_parallelJoint
    case 7: Physics3D.b3_prismaticJoint
    case 8: Physics3D.b3_revoluteJoint
    default: Physics3D.b3_weldJoint
    }
}

/// A seeded joint definition of a `jointAKinds` kind between two bodies,
/// created in Box3D's world and, if given, Physics3D's. Unlike
/// `createSeededJoint` it reaches the edge cases these joints branch on: a
/// rigid weld (zero hertz), a parallel joint without torque, a motion lock
/// whose frame B sits at body B's origin.
func jointACreate(
    _ kind: Int, _ random: inout Random, _ cWorld: CBox3D.b3WorldId, _ sWorld: Physics3D.b3WorldId?,
    _ bodyIdA: Physics3D.b3BodyId, _ bodyIdB: Physics3D.b3BodyId, collideConnected: Bool
) -> (CBox3D.b3JointId, Physics3D.b3JointId?) {
    func base(_ b: Physics3D.b3JointDef) -> Physics3D.b3JointDef {
        var def = random.jointDefBase(b, bodyIdA, bodyIdB, collideConnected: collideConnected)
        if random.int(0 ... 3) == 0 {
            def.localFrameA.p = random.vec3(-0.5 ... 0.5)
            def.localFrameB.p = random.vec3(-0.5 ... 0.5)
        }
        if random.int(0 ... 4) == 0 {
            def.localFrameB.q = def.localFrameA.q
        }
        if random.int(0 ... 3) == 0 {
            // Don't break.
            def.forceThreshold = .greatestFiniteMagnitude
            def.torqueThreshold = .greatestFiniteMagnitude
        }
        return def
    }

    switch kind {
    case 2:
        var def = Physics3D.b3DefaultMotionLockJointDef()
        def.base = base(def.base)
        if random.int(0 ... 2) == 0 {
            def.base.localFrameB.p = Physics3D.b3Vec3_zero
        }
        def.lockLinearX = random.bool()
        def.lockLinearY = random.bool()
        def.lockLinearZ = random.bool()
        def.lockAngularXY = random.bool()
        var c = reinterpretDef(def, as: CBox3D.b3MotionLockJointDef.self)
        return (CBox3D.b3CreateMotionLockJoint(cWorld, &c), sWorld.map { Physics3D.b3CreateMotionLockJoint($0, def) })
    case 5:
        var def = Physics3D.b3DefaultParallelJointDef()
        def.base = base(def.base)
        def.hertz = random.float(0 ... 30)
        def.dampingRatio = random.float(0 ... 5)
        def.maxTorque = random.int(0 ... 4) == 0 ? 0 : random.float(0 ... 500)
        var c = reinterpretDef(def, as: CBox3D.b3ParallelJointDef.self)
        return (CBox3D.b3CreateParallelJoint(cWorld, &c), sWorld.map { Physics3D.b3CreateParallelJoint($0, def) })
    case 7:
        var def = Physics3D.b3DefaultPrismaticJointDef()
        def.base = base(def.base)
        def.enableSpring = random.bool()
        def.hertz = random.float(0 ... 30)
        def.dampingRatio = random.float(0 ... 5)
        def.targetTranslation = random.float(-2 ... 2)
        def.enableLimit = random.bool()
        def.lowerTranslation = random.float(-1 ... 0)
        def.upperTranslation = random.float(0 ... 1)
        def.enableMotor = random.bool()
        def.maxMotorForce = random.float(0 ... 500)
        def.motorSpeed = random.float(-10 ... 10)
        var c = reinterpretDef(def, as: CBox3D.b3PrismaticJointDef.self)
        return (CBox3D.b3CreatePrismaticJoint(cWorld, &c), sWorld.map { Physics3D.b3CreatePrismaticJoint($0, def) })
    case 8:
        var def = Physics3D.b3DefaultRevoluteJointDef()
        def.base = base(def.base)
        def.targetAngle = random.float(-3 ... 3)
        def.enableSpring = random.bool()
        def.hertz = random.float(0 ... 30)
        def.dampingRatio = random.float(0 ... 5)
        def.enableLimit = random.bool()
        def.lowerAngle = random.float(-3 ... 0)
        def.upperAngle = random.float(0 ... 3)
        def.enableMotor = random.bool()
        def.maxMotorTorque = random.float(0 ... 500)
        def.motorSpeed = random.float(-10 ... 10)
        var c = reinterpretDef(def, as: CBox3D.b3RevoluteJointDef.self)
        return (CBox3D.b3CreateRevoluteJoint(cWorld, &c), sWorld.map { Physics3D.b3CreateRevoluteJoint($0, def) })
    default:
        var def = Physics3D.b3DefaultWeldJointDef()
        def.base = base(def.base)
        def.linearHertz = random.bool() ? 0 : random.float(0 ... 30)
        def.angularHertz = random.bool() ? 0 : random.float(0 ... 30)
        def.linearDampingRatio = random.float(0 ... 5)
        def.angularDampingRatio = random.float(0 ... 5)
        var c = reinterpretDef(def, as: CBox3D.b3WeldJointDef.self)
        return (CBox3D.b3CreateWeldJoint(cWorld, &c), sWorld.map { Physics3D.b3CreateWeldJoint($0, def) })
    }
}

/// A seeded world of bodies and joints of these types, in Box3D alone or in
/// both libraries alike.
final class JointAScene {
    let cWorld: CBox3D.b3WorldId
    let sWorld: Physics3D.b3WorldId?
    var bodies: [(CBox3D.b3BodyId, Physics3D.b3BodyId?)] = []
    var joints: [(CBox3D.b3JointId, Physics3D.b3JointId?, Int)] = []

    init(_ r: inout Random, both: Bool, shapes: Bool = true) {
        var worldDef = Physics3D.b3DefaultWorldDef()
        var cWorldDef = CBox3D.b3DefaultWorldDef()
        worldDef.enableSleep = r.int(0 ... 3) != 0
        cWorldDef.enableSleep = worldDef.enableSleep
        if r.int(0 ... 4) == 0 {
            worldDef.gravity = r.vec3(-10 ... 10)
            cWorldDef.gravity = reinterpret(worldDef.gravity)
        }
        cWorld = CBox3D.b3CreateWorld(&cWorldDef)
        sWorld = both ? Physics3D.b3CreateWorld(worldDef) : nil

        // The ground, static.
        do {
            var def = Physics3D.b3DefaultBodyDef()
            def.position = Physics3D.b3Vec3(x: 0, y: -1, z: 0)
            addBody(def, shape: shapes ? 3 : nil, size: 20, &r)
        }

        for _ in 0 ..< r.int(4 ... 24) {
            var def = Physics3D.b3DefaultBodyDef()
            let roll = r.int(0 ... 11)
            def.type = roll == 0 ? Physics3D.b3_kinematicBody : roll == 1 ? Physics3D.b3_staticBody : Physics3D.b3_dynamicBody
            def.position = r.vec3(-4 ... 4)
            def.position.y = r.float(0.5 ... 6)
            def.rotation = r.quat()
            def.linearVelocity = r.vec3(-2 ... 2)
            def.angularVelocity = r.vec3(-3 ... 3)
            def.fixedRotation = r.int(0 ... 7) == 0
            def.isAwake = r.int(0 ... 7) != 0
            def.gravityScale = r.int(0 ... 3) == 0 ? 0 : 1
            let shape: Int? = shapes && r.int(0 ... 9) != 0 ? r.int(0 ... 2) : nil
            addBody(def, shape: shape, size: r.float(0.1 ... 0.6), &r)
        }

        for _ in 0 ..< r.int(2 ... 30) {
            let a = r.int(0 ... bodies.count - 1)
            var b = a
            while b == a {
                b = r.int(0 ... bodies.count - 1)
            }
            let kind = jointAKinds[r.int(0 ... jointAKinds.count - 1)]
            let ids = jointACreate(kind, &r, cWorld, sWorld, sid(bodies[a]), sid(bodies[b]), collideConnected: r.bool())
            joints.append((ids.0, ids.1, kind))
        }
    }

    /// Physics3D's id of a body, the C id reinterpreted when there is no Physics3D world.
    private func sid(_ body: (CBox3D.b3BodyId, Physics3D.b3BodyId?)) -> Physics3D.b3BodyId {
        body.1 ?? reinterpret(body.0)
    }

    private func addBody(_ def: Physics3D.b3BodyDef, shape: Int?, size: Float, _ r: inout Random) {
        var cdef = reinterpretDef(def, as: CBox3D.b3BodyDef.self)
        let c = CBox3D.b3CreateBody(cWorld, &cdef)
        let s = sWorld.map { Physics3D.b3CreateBody($0, def) }
        bodies.append((c, s))
        guard let shape else {
            return
        }

        var shapeDef = Physics3D.b3DefaultShapeDef()
        shapeDef.density = r.float(0.5 ... 3)
        var cShapeDef = reinterpretDef(shapeDef, as: CBox3D.b3ShapeDef.self)
        let offset = r.vec3(-0.2 ... 0.2)
        switch shape {
        case 0:
            let sphere = Physics3D.b3Sphere(center: offset, radius: size)
            var cSphere = reinterpret(sphere, as: CBox3D.b3Sphere.self)
            _ = CBox3D.b3CreateSphereShape(c, &cShapeDef, &cSphere)
            if let s {
                _ = Physics3D.b3CreateSphereShape(s, shapeDef, sphere)
            }
        case 1:
            let axis = r.vec3(-0.4 ... 0.4)
            let capsule = Physics3D.b3Capsule(center1: Physics3D.b3Sub(offset, axis), center2: Physics3D.b3Add(offset, axis), radius: size * 0.5)
            var cCapsule = reinterpret(capsule, as: CBox3D.b3Capsule.self)
            _ = CBox3D.b3CreateCapsuleShape(c, &cShapeDef, &cCapsule)
            if let s {
                _ = Physics3D.b3CreateCapsuleShape(s, shapeDef, capsule)
            }
        default:
            let hx = size, hy = shape == 3 ? 1 : r.float(0.1 ... 0.6), hz = shape == 3 ? size : r.float(0.1 ... 0.6)
            var cBox = CBox3D.b3MakeBoxHull(hx, hy, hz)
            _ = CBox3D.b3CreateHullShape(c, &cShapeDef, &cBox.base)
            if let s {
                var box = Physics3D.b3MakeBoxHull(hx, hy, hz)
                _ = Physics3D.b3CreateHullShape(s, shapeDef, &box.base)
            }
        }
    }

    func destroy() {
        CBox3D.b3DestroyWorld(cWorld)
        if let sWorld {
            Physics3D.b3DestroyWorld(sWorld)
        }
    }
}
