//
//  SolverSetTypes.swift
//  Physics3D
//
//  The types of Box3D's solver_set.h, laid out as C lays them out. The
//  functions of solver_set.c come with it.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//

/// This holds solver set data. The following sets are used:
/// - static set for all static bodies and joints between static bodies
/// - active set for all active bodies with body states (no
/// contacts or joints)
/// - disabled set for disabled bodies and their joints
/// - all further sets are sleeping island sets along with their contacts and joints
/// The purpose of solver sets is to achieve high memory locality.
/// https://www.youtube.com/watch?v=nZNd5FjSquk
struct b3SolverSet {
    /// Body array. Empty for unused set.
    var bodySims = b3Array<b3BodySim>()

    /// Body state only exists for active set
    var bodyStates = b3Array<b3BodyState>()

    /// This holds sleeping/disabled joints. Empty for static/active set.
    var jointSims = b3Array<b3JointSim>()

    /// This holds all contacts for sleeping sets.
    /// This holds non-touching contacts for the awake set.
    /// This should be empty for the static and disabled sets.
    var contactIndices = b3Array<Int32>()

    /// The awake set has an array of islands. Sleeping sets normally have a single islands. However, joints
    /// created between sleeping sets causes the sets to merge, leaving them with multiple islands. These sleeping
    /// islands will be naturally merged with the set is woken.
    /// The static and disabled sets have no islands.
    /// Islands live in the solver sets to limit the number of islands that need to be considered for sleeping.
    var islandSims = b3Array<b3IslandSim>()

    /// Aligns with b3World::solverSetIdPool. Used to create a stable id for body/contact/joint/islands.
    var setIndex: Int32 = 0

    /// C's tail padding, so the size is C's.
    private var tailPadding: UInt32 = 0
}
