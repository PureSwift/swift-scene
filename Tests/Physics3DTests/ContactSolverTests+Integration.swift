//
//  ContactSolverTests+Integration.swift
//  Physics3DTests
//
//  contact_solver.c's wide dispatch against Box3D's: the wide byte counts,
//  and the `_Convex` and `_MeshWide` dispatchers run by C and by Physics3D
//  on the same step state of a seeded scene (see Oracle+ContactSolver.swift),
//  every byte the solver touches compared after each call: the flat prepare
//  and store blocks, and a block per graph color for warm start, push,
//  solve and restitution, as the solver stages run them.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

extension WorldSuites {

@Suite struct ContactSolverIntegrationTests {

    init() {
        C.syncWorldGenerations()
    }

    /// Box3D's arm64 build has no width 8: every width gets the 4-wide counts,
    /// as in Physics3D. On x86-64 Box3D has an 8-wide build, which Physics3D
    /// doesn't port, so only width 4 is Box3D's there.
    @Test func byteCountsAreBox3Ds() {
        #if arch(arm64)
        let widths: [Int32] = [4, 8]
        #else
        let widths: [Int32] = [4]
        #endif
        for width in widths {
            #expect(Physics3D.b3GetWideContactConstraintByteCount(width) == CBox3DInternal.b3GetWideContactConstraintByteCount(width))
            #expect(Physics3D.b3GetWideMeshConstraintByteCount(width) == CBox3DInternal.b3GetWideMeshConstraintByteCount(width))
            #expect(Physics3D.b3GetWideMeshManifoldByteCount(width) == CBox3DInternal.b3GetWideMeshManifoldByteCount(width))
        }
        #expect(Physics3D.b3GetWideContactConstraintByteCount(4) == Physics3D.b3GetWideContactConstraintByteCountW4())
        #expect(Physics3D.b3GetWideMeshConstraintByteCount(4) == Physics3D.b3GetWideMeshConstraintByteCountW4())
        #expect(Physics3D.b3GetWideMeshManifoldByteCount(4) == Physics3D.b3GetWideMeshManifoldByteCountW4())
    }

    private static func block(_ startIndex: Int32, _ count: Int32, _ type: Physics3D.b3SolverBlockType, _ colorIndex: Int) -> (CBox3DInternal.b3SolverBlock, Physics3D.b3SolverBlock) {
        let c = CBox3DInternal.b3SolverBlock(startIndex: startIndex, count: UInt16(count), blockType: UInt8(type.rawValue), colorIndex: UInt8(colorIndex))
        let s = Physics3D.b3SolverBlock(startIndex: startIndex, count: UInt16(count), blockType: UInt8(type.rawValue), colorIndex: UInt8(colorIndex))
        return (c, s)
    }

    /// The wide solver through the dispatchers, C's and ours compared after
    /// each call. Returns the first difference.
    private static func runWide(_ rig: SolverRig, _ random: inout Random, subStepCount: Int32, counts: inout (convex: Int, mesh: Int)) -> String? {
        let world = rig.world
        let context = rig.context
        let rawContext = UnsafeMutableRawPointer(context)

        world.pointee.enableWarmStarting = random.int(0 ... 3) != 0
        world.pointee.enableRestitutionPropagation = random.bool()
        context.pointee.enableWarmStarting = world.pointee.enableWarmStarting
        rig.perturbStates(&random, velocity: 3, delta: 0.002)
        rig.flagTimesOfImpact(&random)

        let wideContactCount = context.pointee.wideContactCount
        let meshGroupCount = context.pointee.meshPrepareSpans[Int(context.pointee.activeColorCount)].start
        counts.convex += Int(wideContactCount)
        counts.mesh += Int(meshGroupCount)

        // The graph colors with wide convex and with wide mesh constraints.
        let colors = graphColors(world)
        let convexColors = (0 ..< Int(Physics3D.B3_OVERFLOW_INDEX)).filter { colors[$0].wideConstraintCount > 0 }
        let meshColors = (0 ..< Int(Physics3D.B3_OVERFLOW_INDEX)).filter { colors[$0].wideMeshConstraintCount > 0 }

        func check(_ what: String, _ theirs: () -> Void, _ ours: () -> Void) -> String? {
            if let d = rig.compare(theirs, ours) {
                return "\(what): \(d)"
            }
            return nil
        }

        if wideContactCount > 0 {
            let (c, s) = block(0, wideContactCount, Physics3D.b3_wideContactBlock, 255)
            if let d = check("prepare convex", { CBox3DInternal.b3PrepareContacts_Convex(c, rawContext) }, { Physics3D.b3PrepareContacts_Convex(s, context) }) {
                return d
            }
        }
        if meshGroupCount > 0 {
            let (c, s) = block(0, meshGroupCount, Physics3D.b3_contactBlock, 255)
            if let d = check("prepare mesh", { CBox3DInternal.b3PrepareContacts_MeshWide(c, rawContext) }, { Physics3D.b3PrepareContacts_MeshWide(s, context) }) {
                return d
            }
        }

        typealias Stage = (name: String, convexC: (CBox3DInternal.b3SolverBlock, UnsafeMutableRawPointer) -> Void, convexS: (Physics3D.b3SolverBlock, UnsafeMutablePointer<Physics3D.b3StepContext>) -> Void, meshC: (CBox3DInternal.b3SolverBlock, UnsafeMutableRawPointer) -> Void, meshS: (Physics3D.b3SolverBlock, UnsafeMutablePointer<Physics3D.b3StepContext>) -> Void)

        func runStage(_ stage: Stage) -> String? {
            for colorIndex in convexColors {
                let (c, s) = block(0, colors[colorIndex].wideConstraintCount, Physics3D.b3_graphWideContactBlock, colorIndex)
                if let d = check("\(stage.name) convex color \(colorIndex)", { stage.convexC(c, rawContext) }, { stage.convexS(s, context) }) {
                    return d
                }
            }
            for colorIndex in meshColors {
                let (c, s) = block(0, colors[colorIndex].wideMeshConstraintCount, Physics3D.b3_graphContactBlock, colorIndex)
                if let d = check("\(stage.name) mesh color \(colorIndex)", { stage.meshC(c, rawContext) }, { stage.meshS(s, context) }) {
                    return d
                }
            }
            return nil
        }

        let warmStart: Stage = ("warm start", { CBox3DInternal.b3WarmStartContacts_Convex($0, $1) }, { Physics3D.b3WarmStartContacts_Convex($0, $1) }, { CBox3DInternal.b3WarmStartContacts_MeshWide($0, $1) }, { Physics3D.b3WarmStartContacts_MeshWide($0, $1) })
        let push: Stage = ("push", { CBox3DInternal.b3PushContacts_Convex($0, $1) }, { Physics3D.b3PushContacts_Convex($0, $1) }, { CBox3DInternal.b3PushContacts_MeshWide($0, $1) }, { Physics3D.b3PushContacts_MeshWide($0, $1) })
        let solve: Stage = ("solve", { CBox3DInternal.b3SolveContacts_Convex($0, $1) }, { Physics3D.b3SolveContacts_Convex($0, $1) }, { CBox3DInternal.b3SolveContacts_MeshWide($0, $1) }, { Physics3D.b3SolveContacts_MeshWide($0, $1) })
        let restitution: Stage = ("restitution", { CBox3DInternal.b3ApplyRestitution_Convex($0, $1) }, { Physics3D.b3ApplyRestitution_Convex($0, $1) }, { CBox3DInternal.b3ApplyRestitution_MeshWide($0, $1) }, { Physics3D.b3ApplyRestitution_MeshWide($0, $1) })

        for subStep in 0 ..< Int(subStepCount) {
            rig.perturbStates(&random, velocity: 0.5, delta: 0)
            if let d = runStage(warmStart) ?? runStage(push) {
                return "sub-step \(subStep), \(d)"
            }
            rig.perturbStates(&random, velocity: 0.2, delta: 0.003)
            if let d = runStage(solve) {
                return "sub-step \(subStep), \(d)"
            }
        }
        for _ in 0 ..< random.int(1 ... 2) {
            if let d = runStage(restitution) {
                return d
            }
        }

        if wideContactCount > 0 {
            let (c, s) = block(0, wideContactCount, Physics3D.b3_wideContactBlock, 255)
            if let d = check("store convex", { CBox3DInternal.b3StoreImpulses_Convex(c, rawContext, 0) }, { Physics3D.b3StoreImpulses_Convex(s, context, 0) }) {
                return d
            }
        }
        if meshGroupCount > 0 {
            let (c, s) = block(0, meshGroupCount, Physics3D.b3_contactBlock, 255)
            if let d = check("store mesh", { CBox3DInternal.b3StoreImpulses_MeshWide(c, rawContext, 0) }, { Physics3D.b3StoreImpulses_MeshWide(s, context, 0) }) {
                return d
            }
        }
        return nil
    }

    @Test func wideDispatchIsBox3Ds() {
        var counts = (convex: 0, mesh: 0)
        for seed: UInt64 in 201 ... 212 {
            var random = Random(seed: seed &* 7727)
            let scene = SolverScene(seed: seed, steps: random.int(1 ... 90))
            let subStepCount = Int32(random.int(1 ... 6))
            let rig = SolverRig(scene, timeStep: 1.0 / 60.0, subStepCount: subStepCount, allContactsOverflow: false)
            defer { rig.destroy() }
            for round in 0 ..< 3 {
                if let d = Self.runWide(rig, &random, subStepCount: subStepCount, counts: &counts) {
                    Issue.record("seed \(seed), round \(round): \(d)")
                    return
                }
            }
        }
        #expect(counts.convex > 100)
        #expect(counts.mesh > 10)
    }
}

}
