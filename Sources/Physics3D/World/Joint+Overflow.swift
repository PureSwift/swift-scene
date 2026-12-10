//
//  Joint+Overflow.swift
//  Physics3D
//
//  Box3D's joint.c (lines 1986-2035): the solver's loops over the joints of
//  the constraint graph's overflow color, which take part in no graph
//  color's stage and are solved on one thread by the solver task. The step
//  calls them even in a world without joints. Each calls the per-joint
//  function (`b3PrepareJoint`, `b3WarmStartJoint`, `b3SolveJoint`), which
//  comes with phase 5 (see JointPhase5Stubs.swift).
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//

/// C's `context->graph->colors + B3_OVERFLOW_INDEX`.
@inline(__always)
private func b3OverflowColor(_ context: UnsafeMutablePointer<b3StepContext>) -> UnsafeMutablePointer<b3GraphColor> {
    b3ConstraintGraphColors(context.pointee.graph!) + Int(B3_OVERFLOW_INDEX)
}

func b3PrepareJoints_Overflow(_ context: UnsafeMutablePointer<b3StepContext>) {
    let color = b3OverflowColor(context)
    let joints = color.pointee.jointSims.data
    let jointCount = color.pointee.jointSims.count

    for i in 0 ..< jointCount {
        let joint = joints! + Int(i)
        b3PrepareJoint(joint, context)
    }
}

func b3WarmStartJoints_Overflow(_ context: UnsafeMutablePointer<b3StepContext>) {
    let color = b3OverflowColor(context)
    let joints = color.pointee.jointSims.data
    let jointCount = color.pointee.jointSims.count

    for i in 0 ..< jointCount {
        let joint = joints! + Int(i)
        b3WarmStartJoint(joint, context)
    }
}

func b3SolveJoints_Overflow(_ context: UnsafeMutablePointer<b3StepContext>, _ useBias: Bool) {
    let color = b3OverflowColor(context)
    let joints = color.pointee.jointSims.data
    let jointCount = color.pointee.jointSims.count

    for i in 0 ..< jointCount {
        let joint = joints! + Int(i)
        b3SolveJoint(joint, context, useBias)
    }
}
