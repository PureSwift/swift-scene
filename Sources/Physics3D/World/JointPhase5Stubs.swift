//
//  JointPhase5Stubs.swift
//  Physics3D
//
//  Phase 5's part of joint.c that phases 3 and 4 call, until phase 5 ports
//  the per-type joint files they dispatch into. Each traps.
//
//  - `b3GetJointSimTorque` (joint.c lines 1296-1339), which phase 3's
//    `b3GetJointReaction` calls.
//  - `b3PrepareJoint`, `b3WarmStartJoint` and `b3SolveJoint` (joint.c lines
//    1800-1984), which the solver's joint tasks and Joint+Overflow.swift
//    call for each joint. A world without joints never reaches them.
//
//  Delete this file when phase 5 ports them.
//

func b3GetJointSimTorque(_ world: UnsafeMutablePointer<b3World>, _ base: UnsafeMutablePointer<b3JointSim>) -> b3Vec3 {
    fatalError("phase 5: b3GetJointSimTorque dispatches into the per-type joints")
}

func b3PrepareJoint(_ joint: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>) {
    fatalError("phase 5: b3PrepareJoint dispatches into the per-type joints")
}

func b3WarmStartJoint(_ joint: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>) {
    fatalError("phase 5: b3WarmStartJoint dispatches into the per-type joints")
}

func b3SolveJoint(_ joint: UnsafeMutablePointer<b3JointSim>, _ context: UnsafeMutablePointer<b3StepContext>, _ useBias: Bool) {
    fatalError("phase 5: b3SolveJoint dispatches into the per-type joints")
}
