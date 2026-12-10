//
//  JointPhase5Stubs.swift
//  Physics3D
//
//  Phase 5's part of joint.c that phase 3's `b3GetJointReaction` calls:
//  `b3GetJointSimTorque` (joint.c lines 1296-1339) dispatches into the
//  per-type joint files, which come with phase 5. Until then it traps.
//  Delete this file when phase 5 ports it.
//

func b3GetJointSimTorque(_ world: UnsafeMutablePointer<b3World>, _ base: UnsafeMutablePointer<b3JointSim>) -> b3Vec3 {
    fatalError("phase 5: b3GetJointSimTorque dispatches into the per-type joints")
}
