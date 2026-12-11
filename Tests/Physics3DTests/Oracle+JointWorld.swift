//
//  Oracle+JointWorld.swift
//  Physics3DTests
//
//  Twin worlds with joints, for the step and draw tests of phase 5: a
//  StepScene (Oracle+Step.swift) whose bodies are joined by seeded joints of
//  every type with every option their definitions have (`createJointD`), as
//  random pairs, chains, ragdoll-like trees and a hub whose many joints
//  overflow the constraint graph's colors. Joints are made, changed and destroyed between
//  steps, and destroyed when their joint events report them over their
//  force or torque thresholds. The comparison adds the joints' internal
//  records (every joint, joint sim and island joint link, read in place),
//  the joint events, every joint's constraint force and torque and its
//  getters to StepScene's.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

/// How a `JointDScene` joins its bodies.
struct JointDLayout {
    /// Joints between random pairs of bodies.
    var random = 0
    /// Chains: each a run of bodies, each joined to the one before.
    var chains = 0
    var chainLength = 6
    /// Trees: each body joined to a random body before it, as a ragdoll's
    /// limbs are to its torso.
    var trees = 0
    var treeSize = 8
    /// Joints from one dynamic body to others: more than the graph has
    /// colors, so some go to the overflow.
    var hubJoints = 0
    /// The joint kinds (`jointKindNames` indices) to choose from.
    var kinds = Array(0 ..< jointKindNames.count)
    /// One time in this many a joint's frame B is off from where its frame A
    /// is, so the joint starts with an error to correct (0: never).
    var offFrames = 8
    /// One time in this many a joint's force and torque thresholds are low,
    /// so it breaks (0: never; the thresholds are FLT_MAX).
    var breakable = 0
}

/// A StepScene with joints.
final class JointDScene {

    struct Joint {
        var kind: Int
        var ids: (CBox3D.b3JointId, Physics3D.b3JointId)
    }

    let scene: StepScene
    var joints: [Joint] = []
    var layout: JointDLayout
    /// Joints destroyed for their joint events.
    var broken = 0
    /// Whether the overflow color has held joints after a step.
    var sawOverflow = false

    init(_ r: inout Random, settings: WorldSettings = .defaults, bodyCount: Int, extent: Float = 6, ground: Int? = nil, layout: JointDLayout) {
        scene = StepScene(&r, settings: settings, bodyCount: bodyCount, extent: extent, ground: ground)
        self.layout = layout

        let n = scene.bodies.count
        for _ in 0 ..< layout.random {
            let a = r.int(0 ... n - 1)
            var b = a
            while b == a {
                b = r.int(0 ... n - 1)
            }
            addJoint(&r, a, b, place: true)
        }
        for _ in 0 ..< layout.chains {
            var previous = r.int(0 ... n - 1)
            for _ in 1 ..< layout.chainLength {
                var next = previous
                while next == previous {
                    next = r.int(0 ... n - 1)
                }
                addJoint(&r, previous, next, place: true)
                previous = next
            }
        }
        for _ in 0 ..< layout.trees {
            var members = [r.int(0 ... n - 1)]
            for _ in 1 ..< layout.treeSize {
                let child = r.int(0 ... n - 1)
                guard members.contains(child) == false else {
                    continue
                }
                addJoint(&r, members[r.int(0 ... members.count - 1)], child, place: true)
                members.append(child)
            }
        }
        if layout.hubJoints > 0 {
            let dynamic = scene.bodies.indices.filter { Physics3D.b3Body_GetType(scene.bodies[$0].ids.0) == Physics3D.b3_dynamicBody }
            if dynamic.count > 1 {
                let hub = dynamic[r.int(0 ... dynamic.count - 1)]
                for _ in 0 ..< layout.hubJoints {
                    var other = hub
                    while other == hub {
                        other = dynamic[r.int(0 ... dynamic.count - 1)]
                    }
                    addJoint(&r, hub, other, place: true)
                }
            }
        }
    }

    func destroy() {
        scene.destroy()
    }

    /// Bodies with joints, which `addJoint` doesn't move.
    private var jointed = Set<Int>()

    /// A seeded joint between the scene's bodies `a` and `b` in both worlds.
    /// With `place`, one of the two that has no joints yet is first moved
    /// next to the other, in both worlds, as a game builds a chain or a
    /// ragdoll: joints between bodies far apart have anchors meters from a
    /// body's center, long invisible levers that make even Box3D's worlds
    /// unstable.
    @discardableResult
    func addJoint(_ r: inout Random, _ a: Int, _ b: Int, place: Bool = false) -> Bool {
        if place {
            if jointed.contains(b) == false {
                moveNext(&r, b, to: a)
            } else if jointed.contains(a) == false {
                moveNext(&r, a, to: b)
            }
        }
        jointed.insert(a)
        jointed.insert(b)
        let kind = layout.kinds[r.int(0 ... layout.kinds.count - 1)]
        let ids = createJointD(kind, &r, scene, a, b, offFrames: layout.offFrames)
        #expect(sameId(ids.0, ids.1, worlds: true), "joint ids")
        if layout.breakable > 0 && r.int(0 ... layout.breakable - 1) == 0 {
            let force = r.float(0 ... 50)
            let torque = r.float(0 ... 50)
            Physics3D.b3Joint_SetForceThreshold(ids.1, force)
            CBox3D.b3Joint_SetForceThreshold(ids.0, force)
            Physics3D.b3Joint_SetTorqueThreshold(ids.1, torque)
            CBox3D.b3Joint_SetTorqueThreshold(ids.0, torque)
        }
        joints.append(Joint(kind: kind, ids: ids))
        return true
    }

    /// The greatest linear or angular speed of the scene's bodies, in
    /// Physics3D's world (Box3D's is the same, as the comparison checks).
    /// Some random joint worlds go unstable, in Box3D as in Physics3D: soft
    /// joints, contacts and limits fighting across mass ratios of a
    /// thousand. Their speeds grow until they overflow, which Physics3D's
    /// debug build asserts on (Box3D's release build doesn't), so the tests
    /// stop stepping a world whose speeds are past any game's.
    var maxSpeed: Float {
        var speed: Float = 0
        for body in scene.bodies where Physics3D.b3Body_IsValid(body.ids.0) {
            speed = max(speed, Physics3D.b3Length(Physics3D.b3Body_GetLinearVelocity(body.ids.0)))
            speed = max(speed, Physics3D.b3Length(Physics3D.b3Body_GetAngularVelocity(body.ids.0)))
        }
        return speed
    }

    /// Whether a step of Box3D's world has left it not finite (see `step`).
    private(set) var unstable = false

    /// Whether the scene has gone unstable: its speeds are past any game's
    /// (see `maxSpeed`), or Box3D's step left it not finite (see `step`).
    var isUnstable: Bool {
        unstable || (maxSpeed < 500) == false
    }

    /// Moves the scene's body `body` to a meter or so from `other`, in both
    /// worlds.
    private func moveNext(_ r: inout Random, _ body: Int, to other: Int) {
        let id = scene.bodies[body].ids
        let p = Physics3D.b3OffsetPos(Physics3D.b3Body_GetPosition(scene.bodies[other].ids.0), Physics3D.b3MulSV(r.float(0.8 ... 1.6), r.unitVec3()))
        let q = Physics3D.b3Body_GetRotation(id.0)
        Physics3D.b3Body_SetTransform(id.0, p, q)
        CBox3D.b3Body_SetTransform(id.1, reinterpret(p), reinterpret(q))
    }

    /// The scene's body nearest `body`, other than it.
    func nearest(_ body: Int) -> Int? {
        let p = Physics3D.b3Body_GetPosition(scene.bodies[body].ids.0)
        var best: (Int, Float)?
        for (i, other) in scene.bodies.enumerated() where i != body && Physics3D.b3Body_IsValid(other.ids.0) {
            let d = Physics3D.b3Length(Physics3D.b3Sub(Physics3D.b3Body_GetPosition(other.ids.0), p))
            if best == nil || d < best!.1 {
                best = (i, d)
            }
        }
        return best?.0
    }

    /// Drops the joints a body's destruction destroyed.
    func pruneJoints() {
        joints.removeAll { joint in
            let ours = Physics3D.b3Joint_IsValid(joint.ids.1)
            let theirs = CBox3D.b3Joint_IsValid(joint.ids.0)
            #expect(ours == theirs, "joint validity")
            return ours == false
        }
    }

    /// Changes both worlds the same way: the scene's changes (`changes`)
    /// and the joints' (made, destroyed, retuned, re-framed, woken).
    func perturb(_ r: inout Random, _ changes: Perturbations) {
        if r.bool() || joints.isEmpty {
            scene.perturb(&r, changes)
            pruneJoints()
            return
        }

        let n = scene.bodies.count
        let index = r.int(0 ... joints.count - 1)
        let (c, s) = joints[index].ids
        switch r.int(0 ... 8) {
        case 0, 1:
            // A joint to the nearest body, mostly; sometimes to any.
            guard n > 1 else { return }
            let a = r.int(0 ... n - 1)
            var b = a
            if r.int(0 ... 3) != 0, let near = nearest(a) {
                b = near
            }
            while b == a {
                b = r.int(0 ... n - 1)
            }
            addJoint(&r, a, b)
        case 2:
            let wake = r.bool()
            Physics3D.b3DestroyJoint(s, wake)
            CBox3D.b3DestroyJoint(c, wake)
            joints.remove(at: index)
        case 3:
            let (hertz, damping) = (r.float(0 ... 120), r.float(0 ... 10))
            Physics3D.b3Joint_SetConstraintTuning(s, hertz, damping)
            CBox3D.b3Joint_SetConstraintTuning(c, hertz, damping)
        case 4:
            let force = r.bool() ? Float.greatestFiniteMagnitude : r.float(0 ... 50)
            let torque = r.bool() ? Float.greatestFiniteMagnitude : r.float(0 ... 50)
            Physics3D.b3Joint_SetForceThreshold(s, force)
            CBox3D.b3Joint_SetForceThreshold(c, force)
            Physics3D.b3Joint_SetTorqueThreshold(s, torque)
            CBox3D.b3Joint_SetTorqueThreshold(c, torque)
        case 5:
            let flag = r.bool()
            Physics3D.b3Joint_SetCollideConnected(s, flag)
            CBox3D.b3Joint_SetCollideConnected(c, flag)
        case 6:
            // A frame moved a little, as a game moves one.
            if r.bool() {
                var frame = Physics3D.b3Joint_GetLocalFrameA(s)
                frame.p = Physics3D.b3Add(frame.p, r.vec3(-0.2 ... 0.2))
                Physics3D.b3Joint_SetLocalFrameA(s, frame)
                CBox3D.b3Joint_SetLocalFrameA(c, reinterpret(frame))
            } else {
                var frame = Physics3D.b3Joint_GetLocalFrameB(s)
                frame.p = Physics3D.b3Add(frame.p, r.vec3(-0.2 ... 0.2))
                if r.bool() {
                    frame.q = r.quat()
                }
                Physics3D.b3Joint_SetLocalFrameB(s, frame)
                CBox3D.b3Joint_SetLocalFrameB(c, reinterpret(frame))
            }
        case 7:
            Physics3D.b3Joint_WakeBodies(s)
            CBox3D.b3Joint_WakeBodies(c)
        default:
            let userData = UnsafeMutableRawPointer(bitPattern: UInt(r.int(1 ... 0xFFFF)))
            Physics3D.b3Joint_SetUserData(s, userData)
            CBox3D.b3Joint_SetUserData(c, userData)
        }
    }

    /// Steps both worlds, noting whether joints went to the overflow color.
    /// Steps both worlds as `StepScene.step` does, but Box3D's first: when
    /// Box3D's step leaves a body's velocity or position not finite, the
    /// world has gone unstable (see `maxSpeed`; a degenerate joint or
    /// contact can do it in one step from rest), Physics3D's world isn't
    /// stepped, as its debug build would assert, and this returns false.
    /// The comparison after such a step would differ; the tests stop.
    @discardableResult
    func step(_ timeStep: Float, _ subStepCount: Int32, mode: StepMode = .step) -> Bool {
        switch mode {
        case .step, .pullAgainstStep:
            CBox3D.b3World_Step(scene.cWorld, timeStep, subStepCount)
        case .pull:
            var batch = CBox3D.b3World_BeginStep(scene.cWorld, timeStep, subStepCount)
            while batch.count > 0 {
                for i in 0 ..< Int(batch.count) {
                    batch.tasks![i].fcn!(batch.tasks![i].context)
                }
                batch = CBox3D.b3World_ContinueStep(scene.cWorld)
            }
        }
        for body in scene.bodies where CBox3D.b3Body_IsValid(body.ids.1) {
            let v = CBox3D.b3Body_GetLinearVelocity(body.ids.1)
            let w = CBox3D.b3Body_GetAngularVelocity(body.ids.1)
            let p = CBox3D.b3Body_GetPosition(body.ids.1)
            for x in [v.x, v.y, v.z, w.x, w.y, w.z, p.x, p.y, p.z] where x.isFinite == false {
                unstable = true
                return false
            }
        }
        switch mode {
        case .step:
            Physics3D.b3World_Step(scene.world, timeStep, subStepCount)
        case .pull, .pullAgainstStep:
            var batch = Physics3D.b3World_BeginStep(scene.world, timeStep, subStepCount)
            while batch.count > 0 {
                for i in 0 ..< Int(batch.count) {
                    batch.tasks![i].fcn!(batch.tasks![i].context)
                }
                batch = Physics3D.b3World_ContinueStep(scene.world)
            }
        }
        scene.stepIndex += 1

        let s = Physics3D.b3_worlds + (Int(scene.world.index1) - 1)
        let overflow = Physics3D.b3ConstraintGraphColors(Physics3D.b3Address(of: &s.pointee.constraintGraph)) + Int(Physics3D.B3_OVERFLOW_INDEX)
        if overflow.pointee.jointSims.count > 0 {
            sawOverflow = true
        }
        return true
    }

    /// Destroys some of the joints the last step's joint events report, in
    /// both worlds. Call after comparing the step.
    func breakJoints(_ r: inout Random) {
        let events = Physics3D.b3World_GetJointEvents(scene.world)
        var doomed: [Physics3D.b3JointId] = []
        for i in 0 ..< Int(events.count) where r.int(0 ... 2) != 0 {
            doomed.append(events.jointEvents![i].jointId)
        }
        for id in doomed where Physics3D.b3Joint_IsValid(id) {
            let wake = r.bool()
            Physics3D.b3DestroyJoint(id, wake)
            CBox3D.b3DestroyJoint(reinterpret(id), wake)
            broken += 1
        }
        pruneJoints()
    }

    // MARK: Comparing

    /// The joints' records of both worlds: the first difference, or nil.
    func jointDifference() -> String? {
        let s = Physics3D.b3_worlds + (Int(scene.world.index1) - 1)
        let c = C.world(scene.cWorld)

        if let d = diffArray("joints", s.pointee.joints, c.pointee.joints) { return d }
        if s.pointee.jointIdPool.nextIndex != c.pointee.jointIdPool.nextIndex {
            return "jointIdPool.nextIndex \(s.pointee.jointIdPool.nextIndex), C's \(c.pointee.jointIdPool.nextIndex)"
        }
        if let d = diffArray("jointIdPool.freeArray", s.pointee.jointIdPool.freeArray, c.pointee.jointIdPool.freeArray) { return d }

        let sColors = Physics3D.b3ConstraintGraphColors(Physics3D.b3Address(of: &s.pointee.constraintGraph))
        let cColors = Physics3D.b3ConstraintGraphColors(Physics3D.b3Address(of: &c.pointee.constraintGraph))
        for i in 0 ..< Int(Physics3D.B3_GRAPH_COLOR_COUNT) {
            if let d = diffArray("colors[\(i)].jointSims", sColors[i].jointSims, cColors[i].jointSims) { return d }
        }
        for i in 0 ..< 3 {
            if let d = diffArray("fixedSets[\(i)].jointSims", s.pointee.fixedSets[i].jointSims, c.pointee.fixedSets[i].jointSims) { return d }
        }
        if s.pointee.sleepingSets.count != c.pointee.sleepingSets.count {
            return "sleepingSets.count \(s.pointee.sleepingSets.count), C's \(c.pointee.sleepingSets.count)"
        }
        for i in 0 ..< Int(s.pointee.sleepingSets.count) {
            if let d = diffArray("sleepingSets[\(i)].jointSims", s.pointee.sleepingSets.data![i].jointSims, c.pointee.sleepingSets.data![i].jointSims) {
                return d
            }
        }
        for i in 0 ..< Int(min(s.pointee.islands.count, c.pointee.islands.count)) {
            let x = s.pointee.islands.data![i]
            let y = c.pointee.islands.data![i]
            guard x.islandId != Physics3D.B3_NULL_INDEX && y.islandId != Physics3D.B3_NULL_INDEX else {
                continue
            }
            if let d = diffArray("islands[\(i)].joints", x.joints, y.joints) { return d }
        }

        let ourEvents = Physics3D.b3World_GetJointEvents(scene.world)
        let theirEvents = CBox3D.b3World_GetJointEvents(scene.cWorld)
        if ourEvents.count != theirEvents.count {
            return "joint event count \(ourEvents.count), C's \(theirEvents.count)"
        }
        for i in 0 ..< Int(ourEvents.count) where bytes(ourEvents.jointEvents![i]) != bytes(theirEvents.jointEvents![i]) {
            return "joint event \(i): \(ourEvents.jointEvents![i]), C's \(theirEvents.jointEvents![i])"
        }

        for (k, joint) in joints.enumerated() {
            let (cId, sId) = joint.ids
            let name = "joint \(k) (\(jointKindNames[joint.kind]), id \(sId.index1 - 1))"
            if bytes(Physics3D.b3Joint_GetConstraintForce(sId)) != bytes(CBox3D.b3Joint_GetConstraintForce(cId)) {
                return "\(name): constraint force \(Physics3D.b3Joint_GetConstraintForce(sId)), C's \(CBox3D.b3Joint_GetConstraintForce(cId))"
            }
            if bytes(Physics3D.b3Joint_GetConstraintTorque(sId)) != bytes(CBox3D.b3Joint_GetConstraintTorque(cId)) {
                return "\(name): constraint torque \(Physics3D.b3Joint_GetConstraintTorque(sId)), C's \(CBox3D.b3Joint_GetConstraintTorque(cId))"
            }
            if let d = diffJointGetters(cId, sId) {
                return "\(name): \(d)"
            }
        }
        return nil
    }

    /// Compares the worlds (StepScene's comparison and the joints').
    /// Returns whether they are the same.
    @discardableResult
    func expectSame(_ comment: String, sourceLocation: SourceLocation = #_sourceLocation) -> Bool {
        guard scene.expectSame(comment, sourceLocation: sourceLocation) else {
            return false
        }
        if let d = jointDifference() {
            Issue.record("\(comment), step \(scene.stepIndex): \(d)", sourceLocation: sourceLocation)
            return false
        }
        return true
    }

    /// The kinds of joint in the scene, by name, and how many joints touch
    /// a static or kinematic body.
    var census: (kinds: Set<String>, toFixed: Int) {
        var kinds = Set<String>()
        var toFixed = 0
        for joint in joints {
            kinds.insert(jointKindNames[joint.kind])
            let a = Physics3D.b3Body_GetType(Physics3D.b3Joint_GetBodyA(joint.ids.1))
            let b = Physics3D.b3Body_GetType(Physics3D.b3Joint_GetBodyB(joint.ids.1))
            if a != Physics3D.b3_dynamicBody || b != Physics3D.b3_dynamicBody {
                toFixed += 1
            }
        }
        return (kinds, toFixed)
    }
}

// MARK: Joint definitions

/// Creates a seeded joint of type `kind` (a `jointKindNames` index) between
/// the scene's bodies `a` and `b` in both worlds, from the same definition
/// (built in Physics3D's type, passed to Box3D reinterpreted). Every option
/// of the type's definition is set at random, at the scale of the bodies:
/// forces and torques are a few times the lighter dynamic body's weight,
/// lengths and limits near the bodies' current pose, and frame B is where
/// frame A is now, so the joint starts satisfied, except one time in
/// `offFrames`. (Phase 3's `createSeededJoint` makes joints from frames
/// anywhere within ±3 and forces up to 500 on bodies of a few grams: in a
/// world that steps, those fight until the bodies' speeds overflow, which
/// Physics3D's debug build asserts on.)
func createJointD(
    _ kind: Int, _ r: inout Random, _ scene: StepScene, _ a: Int, _ b: Int, offFrames: Int
) -> (CBox3D.b3JointId, Physics3D.b3JointId) {
    let bodyIdA = scene.bodies[a].ids.0
    let bodyIdB = scene.bodies[b].ids.0
    let xfA = Physics3D.b3Body_GetTransform(bodyIdA)
    let xfB = Physics3D.b3Body_GetTransform(bodyIdB)

    // The lighter dynamic body's mass sets the scale of forces.
    var mass: Float = 0
    for id in [bodyIdA, bodyIdB] where Physics3D.b3Body_GetType(id) == Physics3D.b3_dynamicBody {
        let m = Physics3D.b3Body_GetMass(id)
        mass = mass == 0 ? m : min(mass, m)
    }
    if mass == 0 {
        mass = 1
    }
    let weight = 10 * mass
    func force() -> Float { r.float(0 ... 4) * weight }
    func torque() -> Float { r.float(0 ... 2) * weight }

    var base = Physics3D.b3DefaultFilterJointDef().base
    base.bodyIdA = bodyIdA
    base.bodyIdB = bodyIdB
    base.localFrameA = r.transform(-0.5 ... 0.5)
    // Frame B where frame A is in the world now.
    let p = Physics3D.b3Add(Physics3D.b3Sub(xfA.p, xfB.p), Physics3D.b3RotateVector(xfA.q, base.localFrameA.p))
    let q = Physics3D.b3MulQuat(xfA.q, base.localFrameA.q)
    base.localFrameB = Physics3D.b3Transform(p: Physics3D.b3InvRotateVector(xfB.q, p), q: Physics3D.b3NormalizeQuat(Physics3D.b3InvMulQuat(xfB.q, q)))
    if jointKindNames[kind] == "distance" {
        // A distance joint whose anchors coincide has no axis: its solver
        // divides by zero, in Box3D too.
        base.localFrameB.p = Physics3D.b3MulAdd(base.localFrameB.p, r.float(0.3 ... 1), r.unitVec3())
    }
    if offFrames > 0 && r.int(0 ... offFrames - 1) == 0 {
        base.localFrameB.p = Physics3D.b3Add(base.localFrameB.p, r.vec3(-0.3 ... 0.3))
        if r.bool() {
            base.localFrameB.q = r.quat()
        }
    }
    base.userData = UnsafeMutableRawPointer(bitPattern: UInt(r.next() % 0xFFFF_FFFF) + 1)
    if r.int(0 ... 1) == 0 {
        base.constraintHertz = r.float(0 ... 120)
        base.constraintDampingRatio = r.float(0 ... 10)
    }
    base.drawScale = r.float(0.1 ... 3)
    base.collideConnected = r.int(0 ... 3) == 0

    // The distance between the anchors now.
    let anchorA = Physics3D.b3Add(xfA.p, Physics3D.b3RotateVector(xfA.q, base.localFrameA.p))
    let anchorB = Physics3D.b3Add(xfB.p, Physics3D.b3RotateVector(xfB.q, base.localFrameB.p))
    let distance = Physics3D.b3Length(Physics3D.b3Sub(anchorB, anchorA))

    switch jointKindNames[kind] {
    case "distance":
        var def = Physics3D.b3DefaultDistanceJointDef()
        def.base = base
        def.length = max(0.05, distance * r.float(0.8 ... 1.2))
        def.enableSpring = r.bool()
        def.lowerSpringForce = -force()
        def.upperSpringForce = force()
        def.hertz = r.float(0 ... 10)
        def.dampingRatio = r.float(0 ... 2)
        def.enableLimit = r.bool()
        def.minLength = def.length * r.float(0.5 ... 1)
        def.maxLength = def.length * r.float(1 ... 1.5)
        def.enableMotor = r.bool()
        def.maxMotorForce = force()
        def.motorSpeed = r.float(-2 ... 2)
        var c = reinterpretDef(def, as: CBox3D.b3DistanceJointDef.self)
        return (CBox3D.b3CreateDistanceJoint(scene.cWorld, &c), Physics3D.b3CreateDistanceJoint(scene.world, def))
    case "filter":
        var def = Physics3D.b3DefaultFilterJointDef()
        def.base = base
        var c = reinterpretDef(def, as: CBox3D.b3FilterJointDef.self)
        return (CBox3D.b3CreateFilterJoint(scene.cWorld, &c), Physics3D.b3CreateFilterJoint(scene.world, def))
    case "motionLock":
        var def = Physics3D.b3DefaultMotionLockJointDef()
        def.base = base
        def.lockLinearX = r.bool()
        def.lockLinearY = r.bool()
        def.lockLinearZ = r.bool()
        def.lockAngularXY = r.bool()
        var c = reinterpretDef(def, as: CBox3D.b3MotionLockJointDef.self)
        return (CBox3D.b3CreateMotionLockJoint(scene.cWorld, &c), Physics3D.b3CreateMotionLockJoint(scene.world, def))
    case "motor":
        var def = Physics3D.b3DefaultMotorJointDef()
        def.base = base
        def.linearVelocity = r.vec3(-2 ... 2)
        def.maxVelocityForce = force()
        def.angularVelocity = r.vec3(-2 ... 2)
        def.maxVelocityTorque = torque()
        def.linearHertz = r.float(0 ... 10)
        def.linearDampingRatio = r.float(0 ... 2)
        def.maxSpringForce = force()
        def.angularHertz = r.float(0 ... 10)
        def.angularDampingRatio = r.float(0 ... 2)
        def.maxSpringTorque = torque()
        var c = reinterpretDef(def, as: CBox3D.b3MotorJointDef.self)
        return (CBox3D.b3CreateMotorJoint(scene.cWorld, &c), Physics3D.b3CreateMotorJoint(scene.world, def))
    case "mover":
        var def = Physics3D.b3DefaultMoverJointDef()
        def.base = base
        def.linearVelocity = r.vec3(-2 ... 2)
        def.maxForce = force()
        var c = reinterpretDef(def, as: CBox3D.b3MoverJointDef.self)
        return (CBox3D.b3CreateMoverJoint(scene.cWorld, &c), Physics3D.b3CreateMoverJoint(scene.world, def))
    case "parallel":
        var def = Physics3D.b3DefaultParallelJointDef()
        def.base = base
        def.hertz = r.float(0 ... 10)
        def.dampingRatio = r.float(0 ... 2)
        def.maxTorque = torque()
        var c = reinterpretDef(def, as: CBox3D.b3ParallelJointDef.self)
        return (CBox3D.b3CreateParallelJoint(scene.cWorld, &c), Physics3D.b3CreateParallelJoint(scene.world, def))
    case "pogo":
        var def = Physics3D.b3DefaultPogoJointDef()
        def.base = base
        def.normal = r.unitVec3()
        def.hertz = r.float(0 ... 10)
        def.dampingRatio = r.float(0 ... 2)
        def.restLength = r.float(0 ... 1)
        def.maxTensionForce = force()
        def.maxCompressionForce = force()
        def.impulse = r.float(-0.1 ... 0.1) * mass
        def.velocity = r.float(-0.5 ... 0.5)
        var c = reinterpretDef(def, as: CBox3D.b3PogoJointDef.self)
        return (CBox3D.b3CreatePogoJoint(scene.cWorld, &c), Physics3D.b3CreatePogoJoint(scene.world, def))
    case "prismatic":
        var def = Physics3D.b3DefaultPrismaticJointDef()
        def.base = base
        def.enableSpring = r.bool()
        def.hertz = r.float(0 ... 10)
        def.dampingRatio = r.float(0 ... 2)
        def.targetTranslation = r.float(-0.5 ... 0.5)
        def.enableLimit = r.bool()
        def.lowerTranslation = r.float(-1 ... 0)
        def.upperTranslation = r.float(0 ... 1)
        def.enableMotor = r.bool()
        def.maxMotorForce = force()
        def.motorSpeed = r.float(-2 ... 2)
        var c = reinterpretDef(def, as: CBox3D.b3PrismaticJointDef.self)
        return (CBox3D.b3CreatePrismaticJoint(scene.cWorld, &c), Physics3D.b3CreatePrismaticJoint(scene.world, def))
    case "revolute":
        var def = Physics3D.b3DefaultRevoluteJointDef()
        def.base = base
        def.targetAngle = r.float(-1 ... 1)
        def.enableSpring = r.bool()
        def.hertz = r.float(0 ... 10)
        def.dampingRatio = r.float(0 ... 2)
        def.enableLimit = r.bool()
        def.lowerAngle = r.float(-1.5 ... 0)
        def.upperAngle = r.float(0 ... 1.5)
        def.enableMotor = r.bool()
        def.maxMotorTorque = torque()
        def.motorSpeed = r.float(-3 ... 3)
        var c = reinterpretDef(def, as: CBox3D.b3RevoluteJointDef.self)
        return (CBox3D.b3CreateRevoluteJoint(scene.cWorld, &c), Physics3D.b3CreateRevoluteJoint(scene.world, def))
    case "spherical":
        var def = Physics3D.b3DefaultSphericalJointDef()
        def.base = base
        def.enableSpring = r.bool()
        def.hertz = r.float(0 ... 10)
        def.dampingRatio = r.float(0 ... 2)
        def.targetRotation = r.quat()
        def.enableConeLimit = r.bool()
        def.coneAngle = r.float(0.1 ... 1.5)
        def.enableTwistLimit = r.bool()
        def.lowerTwistAngle = r.float(-1.5 ... 0)
        def.upperTwistAngle = r.float(0 ... 1.5)
        def.enableMotor = r.bool()
        def.maxMotorTorque = torque()
        def.motorVelocity = r.vec3(-2 ... 2)
        var c = reinterpretDef(def, as: CBox3D.b3SphericalJointDef.self)
        return (CBox3D.b3CreateSphericalJoint(scene.cWorld, &c), Physics3D.b3CreateSphericalJoint(scene.world, def))
    case "tire":
        var def = Physics3D.b3DefaultTireJointDef()
        def.base = base
        def.normal = r.unitVec3()
        def.radius = r.float(0.1 ... 0.6)
        def.halfWidth = r.float(0 ... 0.5) * def.radius
        def.maxSuspensionLength = r.float(0 ... 0.5)
        def.restLength = r.float(0 ... 0.5)
        def.suspensionHertz = r.float(0 ... 10)
        def.suspensionDampingRatio = r.float(0 ... 2)
        def.bumpDampingRatio = r.float(0 ... 2)
        def.maxSuspensionForce = force()
        def.bumpStopHertz = r.float(0 ... 30)
        def.bumpStopDampingRatio = r.float(0 ... 2)
        def.lateralFriction = r.float(0 ... 1.5)
        def.rollingFriction = r.float(0 ... 1.5)
        def.rollingResistance = r.float(0 ... 0.5)
        def.brakeForce = force()
        def.tireForceHeight = r.float(-0.2 ... 0.2)
        def.suspensionImpulse = r.float(-0.1 ... 0.1) * mass
        def.stopImpulse = r.float(-0.1 ... 0.1) * mass
        def.lateralImpulse = r.float(-0.1 ... 0.1) * mass
        def.rollingImpulse = r.float(-0.1 ... 0.1) * mass
        var c = reinterpretDef(def, as: CBox3D.b3TireJointDef.self)
        return (CBox3D.b3CreateTireJoint(scene.cWorld, &c), Physics3D.b3CreateTireJoint(scene.world, def))
    case "weld":
        var def = Physics3D.b3DefaultWeldJointDef()
        def.base = base
        if r.bool() {
            def.linearHertz = r.float(0 ... 10)
            def.linearDampingRatio = r.float(0 ... 2)
        }
        if r.bool() {
            def.angularHertz = r.float(0 ... 10)
            def.angularDampingRatio = r.float(0 ... 2)
        }
        var c = reinterpretDef(def, as: CBox3D.b3WeldJointDef.self)
        return (CBox3D.b3CreateWeldJoint(scene.cWorld, &c), Physics3D.b3CreateWeldJoint(scene.world, def))
    default:
        var def = Physics3D.b3DefaultWheelJointDef()
        def.base = base
        def.enableSuspensionSpring = r.bool()
        def.suspensionHertz = r.float(0 ... 10)
        def.suspensionDampingRatio = r.float(0 ... 2)
        def.enableSuspensionLimit = r.bool()
        def.lowerSuspensionLimit = r.float(-0.5 ... 0)
        def.upperSuspensionLimit = r.float(0 ... 0.5)
        def.enableSpinMotor = r.bool()
        def.maxSpinTorque = torque()
        def.spinSpeed = r.float(-5 ... 5)
        def.enableSteering = r.bool()
        def.steeringHertz = r.float(0 ... 10)
        def.steeringDampingRatio = r.float(0 ... 2)
        def.targetSteeringAngle = r.float(-0.5 ... 0.5)
        def.maxSteeringTorque = torque()
        def.enableSteeringLimit = r.bool()
        def.lowerSteeringLimit = r.float(-0.5 ... 0)
        def.upperSteeringLimit = r.float(0 ... 0.5)
        var c = reinterpretDef(def, as: CBox3D.b3WheelJointDef.self)
        return (CBox3D.b3CreateWheelJoint(scene.cWorld, &c), Physics3D.b3CreateWheelJoint(scene.world, def))
    }
}
