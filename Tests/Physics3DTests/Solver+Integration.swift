//
//  Solver+Integration.swift
//  Physics3DTests
//
//  solver.c's solver task against Box3D's: the solver's phases with the
//  solver task itself (b3SolverTask: the stages, the overflow constraints,
//  the integrators) on the scene of SolverTests' finalization test, built in
//  both libraries, compared after every step.
//
//  Contacts need the step's collide phase, and joints phase 5, so the
//  constraint graph here is empty: the step tests run the solver with
//  contacts.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

extension WorldSuites {

@Suite struct SolverIntegrationTests {

    init() {
        C.syncWorldGenerations()
    }

    @Test(arguments: 1 ... 8 as ClosedRange<UInt64>)
    func solverTaskIsBox3Ds(seed: UInt64) {
        let scene = WorldSuites.SolverWorldTests.FastScene(seed: seed)
        defer { scene.destroy() }
        var r = Random(seed: seed &* 17)
        let (s, c) = (scene.s, scene.c)

        for step in 0 ..< 40 {
            let timeStep: Float = r.int(0 ... 4) == 0 ? r.float(0.005 ... 0.05) : 1.0 / 60.0
            let subStepCount = Int32(r.int(1 ... 8))
            let ours = solvePhases(s, .swift, timeStep: timeStep, subStepCount: subStepCount, solver: true)
            let theirs = solvePhases(c, .c, timeStep: timeStep, subStepCount: subStepCount, solver: true)
            // Box3D times the phases: Physics3D leaves the profile zero.
            c.pointee.profile = s.pointee.profile
            #expect(ours == theirs)
            if let d = WorldSuites.SolverWorldTests.solveDifference(s, c) {
                Issue.record("seed \(seed), step \(step):\n\(d)")
                return
            }
            for i in 0 ..< Int(c.pointee.sensors.count) {
                Physics3D.b3Array_Clear(&c.pointee.sensors.data![i].hits)
                Physics3D.b3Array_Clear(&s.pointee.sensors.data![i].hits)
            }
        }
    }
}

}
