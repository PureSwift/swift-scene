//
//  ConstraintGraphTypes.swift
//  Physics3D
//
//  The types and constants of Box3D's constraint_graph.h, laid out as C
//  lays them out. The functions of constraint_graph.c come with it
//  (`b3GetGraphColor` is in Types+Defaults.swift).
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//

/// This holds constraints that cannot fit the graph color limit. This happens when a single dynamic body
/// is touching many other bodies.
let B3_OVERFLOW_INDEX: Int32 = B3_GRAPH_COLOR_COUNT - 1

/// This keeps constraints involving two dynamic bodies at a lower solver priority than constraints
/// involving a dynamic and static bodies. This reduces tunneling due to push through.
let B3_DYNAMIC_COLOR_COUNT: Int32 = B3_GRAPH_COLOR_COUNT - 4

struct b3GraphColor {
    /// This bitset is indexed by bodyId so this is over-sized to encompass static bodies
    /// however I never traverse these bits or use the bit count for anything
    /// This bitset is unused on the overflow color.
    var bodySet = b3BitSet()

    /// cache friendly arrays
    var jointSims = b3Array<b3JointSim>()

    var convexContacts = b3Array<Int32>()
    var contacts = b3Array<b3ContactSpec>()

    /// These are used for convex contacts
    var wideConstraints: UnsafeMutableRawPointer? = nil
    var wideConstraintCount: Int32 = 0

    var wideMeshConstraints: UnsafeMutableRawPointer? = nil
    var wideMeshManifoldStarts: UnsafeMutablePointer<Int32>? = nil
    var wideMeshConstraintCount: Int32 = 0

    /// These are used for mesh and overflow contacts
    var manifoldConstraints: UnsafeMutablePointer<b3ManifoldConstraint>? = nil
    var contactConstraints: UnsafeMutablePointer<b3ContactConstraint>? = nil
}

struct b3ConstraintGraph {
    /// including overflow at the end
    var colors = FixedArray24(repeating: b3GraphColor())
}
