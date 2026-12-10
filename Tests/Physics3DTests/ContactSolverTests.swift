//
//  ContactSolverTests.swift
//  Physics3DTests
//
//  contact_solver.c's overflow solver against Box3D's, bit for bit: every
//  function (prepare, warm start, push, solve, restitution, store) run by C
//  and by Physics3D on the same step state of a seeded scene (see
//  Oracle+ContactSolver.swift), with every byte the solver touches compared
//  after each call: the constraints, the body states and sims, the contact
//  manifolds, the hit event bits and the step context.
//
//  The overflow color holds the contacts the graph coloring can't place; the
//  scenes overflow a plate. A second run puts every touching contact of the
//  graph in the overflow color, so the overflow solver also meets mesh
//  (height field) contacts with several manifolds, and many more contacts.
//
//  The wide dispatch and byte counts need ContactSolverWide.swift: see
//  ContactSolverTests+Integration.swift.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

extension WorldSuites {

@Suite struct ContactSolverTests {

    init() {
        C.syncWorldGenerations()
    }

    /// What the overflow runs covered, over all seeds.
    private final class Tally {
        var contacts = 0
        var multiManifoldContacts = 0
        var points = 0
        var hitEvents = 0
        var restitutionRuns = 0
        var calls = 0
    }

    /// One solver step of the overflow functions, C's and ours compared
    /// after each call. Returns the first difference.
    private static func runOverflow(_ rig: SolverRig, _ random: inout Random, subStepCount: Int32, tally: Tally) -> String? {
        let world = rig.world
        let context = rig.context
        let rawContext = UnsafeMutableRawPointer(context)

        // Settings a world may change between steps.
        world.pointee.enableWarmStarting = random.int(0 ... 3) != 0
        world.pointee.enableRestitutionPropagation = random.bool()
        context.pointee.enableWarmStarting = world.pointee.enableWarmStarting

        rig.perturbStates(&random, velocity: 3, delta: 0.002)
        rig.flagTimesOfImpact(&random)

        var calls = 0
        func check(_ what: String, _ theirs: () -> Void, _ ours: () -> Void) -> String? {
            calls += 1
            tally.calls += 1
            if let d = rig.compare(theirs, ours) {
                return "\(what) (call \(calls)): \(d)"
            }
            return nil
        }

        if let d = check("prepare", { CBox3DInternal.b3PrepareContacts_Overflow(rawContext) }, { Physics3D.b3PrepareContacts_Overflow(context) }) {
            return d
        }

        for subStep in 0 ..< Int(subStepCount) {
            rig.perturbStates(&random, velocity: 0.5, delta: 0)
            if let d = check("warm start \(subStep)", { CBox3DInternal.b3WarmStartContacts_Overflow(rawContext) }, { Physics3D.b3WarmStartContacts_Overflow(context) }) {
                return d
            }
            if let d = check("push \(subStep)", { CBox3DInternal.b3PushContacts_Overflow(rawContext) }, { Physics3D.b3PushContacts_Overflow(context) }) {
                return d
            }
            rig.perturbStates(&random, velocity: 0.2, delta: 0.003)
            if let d = check("solve \(subStep)", { CBox3DInternal.b3SolveContacts_Overflow(rawContext) }, { Physics3D.b3SolveContacts_Overflow(context) }) {
                return d
            }
        }

        if context.pointee.anyRestitution.value != 0 {
            tally.restitutionRuns += 1
        }
        for j in 0 ..< random.int(1 ... 3) {
            if let d = check("restitution \(j)", { CBox3DInternal.b3ApplyRestitution_Overflow(rawContext) }, { Physics3D.b3ApplyRestitution_Overflow(context) }) {
                return d
            }
        }

        if let d = check("store", { CBox3DInternal.b3StoreImpulses_Overflow(rawContext) }, { Physics3D.b3StoreImpulses_Overflow(context) }) {
            return d
        }

        let overflow = rig.overflow
        for i in 0 ..< rig.overflowContactCount {
            let contactConstraint = overflow.pointee.contactConstraints! + i
            tally.contacts += 1
            if contactConstraint.pointee.manifoldCount > 1 {
                tally.multiManifoldContacts += 1
            }
            for m in 0 ..< Int(contactConstraint.pointee.manifoldCount) {
                tally.points += Int(contactConstraint.pointee.constraints![m].pointCount)
            }
        }
        let taskContext = world.pointee.taskContexts.data!
        if taskContext.pointee.hasHitEvents {
            tally.hitEvents += 1
        }
        return nil
    }

    private static func overflowRuns(seeds: ClosedRange<UInt64>, allContactsOverflow: Bool) -> Tally {
        let tally = Tally()
        for seed in seeds {
            var random = Random(seed: seed &* 6151 &+ (allContactsOverflow ? 1 : 0))
            let scene = SolverScene(seed: seed, steps: random.int(1 ... 90))
            let subStepCount = Int32(random.int(1 ... 6))
            let timeStep: Float = random.bool() ? 1.0 / 60.0 : random.float(0.005 ... 0.05)
            let rig = SolverRig(scene, timeStep: timeStep, subStepCount: subStepCount, allContactsOverflow: allContactsOverflow)
            defer { rig.destroy() }

            // Several steps' worth of solves on the same scene, so warm
            // starting reads impulses the previous solve stored.
            for round in 0 ..< 3 {
                if let d = runOverflow(rig, &random, subStepCount: subStepCount, tally: tally) {
                    Issue.record("seed \(seed), round \(round): \(d)")
                    return tally
                }
            }
        }
        return tally
    }

    /// The overflow solver on the contacts the scenes' plates overflow.
    @Test func overflowIsBox3Ds() {
        let tally = Self.overflowRuns(seeds: 1 ... 24, allContactsOverflow: false)
        #expect(tally.contacts > 200)
        #expect(tally.points > tally.contacts)
        #expect(tally.calls > 24 * 3 * 4)
    }

    /// The overflow solver on every touching contact: convex, mesh and
    /// height field contacts, single and several manifolds.
    @Test func overflowOfEveryContactIsBox3Ds() {
        let tally = Self.overflowRuns(seeds: 101 ... 124, allContactsOverflow: true)
        #expect(tally.contacts > 1000)
        #expect(tally.multiManifoldContacts > 0)
        #expect(tally.hitEvents > 0)
        #expect(tally.restitutionRuns > 0)
    }

    /// An overflow color with no contacts: nothing changes.
    @Test func emptyOverflowDoesNothing() {
        var worldDef = CBox3D.b3DefaultWorldDef()
        let worldId = CBox3D.b3CreateWorld(&worldDef)
        var bodyDef = CBox3D.b3DefaultBodyDef()
        bodyDef.type = CBox3D.b3_dynamicBody
        let body = CBox3D.b3CreateBody(worldId, &bodyDef)
        var def = CBox3D.b3DefaultShapeDef()
        var sphere = CBox3D.b3Sphere(center: CBox3D.b3Vec3(x: 0, y: 0, z: 0), radius: 0.5)
        _ = CBox3D.b3CreateSphereShape(body, &def, &sphere)
        CBox3D.b3World_Step(worldId, 1.0 / 60.0, 4)

        let world = C.world(worldId)
        let context = UnsafeMutablePointer<Physics3D.b3StepContext>.allocate(capacity: 1)
        context.initialize(to: Physics3D.b3StepContext())
        CBox3DInternal.b3x_SetUpContactSolver(UnsafeMutableRawPointer(world), UnsafeMutableRawPointer(context), 1.0 / 60.0, 4)
        let state = Physics3D.b3GetSolverSet(world, Physics3D.b3_awakeSet).pointee.bodyStates.data!
        let before = Array(UnsafeRawBufferPointer(start: state, count: MemoryLayout<Physics3D.b3BodyState>.stride))
        Physics3D.b3PrepareContacts_Overflow(context)
        Physics3D.b3WarmStartContacts_Overflow(context)
        Physics3D.b3PushContacts_Overflow(context)
        Physics3D.b3SolveContacts_Overflow(context)
        Physics3D.b3ApplyRestitution_Overflow(context)
        Physics3D.b3StoreImpulses_Overflow(context)
        let after = Array(UnsafeRawBufferPointer(start: state, count: MemoryLayout<Physics3D.b3BodyState>.stride))
        #expect(before == after)
        #expect(context.pointee.anyRestitution.value == 0)
        #expect(world.pointee.taskContexts.data!.pointee.hasHitEvents == false)
        CBox3DInternal.b3x_TearDownContactSolver(UnsafeMutableRawPointer(world), UnsafeMutableRawPointer(context))
        context.deallocate()
        CBox3D.b3DestroyWorld(worldId)
    }
}

}
