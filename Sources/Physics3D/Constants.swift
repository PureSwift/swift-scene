//
//  Constants.swift
//  Physics3D
//
//  Box3D's constants.h and the length units of core.c.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//

/// Box3D bases all length units on meters, but you may need different units
/// for your game. Set with `b3SetLengthUnitsPerMeter`, once, at startup.
nonisolated(unsafe) public private(set) var b3_lengthUnitsPerMeter: Float = 1

/// Box3D bases all length units on meters, but you may need different units for your game.
/// You can set this value to use different units. This should be done at application startup
/// and only modified once. Default value is 1.
/// @warning This must be modified before any calls to Box3D
public func b3SetLengthUnitsPerMeter(_ lengthUnits: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(lengthUnits) && lengthUnits > 0.0) else { return }
    b3_lengthUnitsPerMeter = lengthUnits
}

/// Get the current length units per meter.
public func b3GetLengthUnitsPerMeter() -> Float {
    b3_lengthUnitsPerMeter
}

/// Used to detect bad values. In float mode positions greater than about 16km have precision
/// problems, so 100km is a safe limit.
public var B3_HUGE: Float {
    1.0e5 * b3GetLengthUnitsPerMeter()
}

/// Maximum parallel workers. Used for some fixed size arrays.
public let B3_MAX_WORKERS: Int32 = 32

/// Maximum number of tasks queued per world step.
public let B3_MAX_TASKS: Int32 = 256

/// Maximum number of colors in the constraint graph. Constraints that cannot
/// find a color are added to the overflow set which are solved single-threaded.
public let B3_GRAPH_COLOR_COUNT: Int32 = 24

/// A small length used as a collision and constraint tolerance. Usually it is
/// chosen to be numerically significant, but visually insignificant. In meters.
/// @warning modifying this can have a significant impact on stability
public var B3_LINEAR_SLOP: Float {
    0.005 * b3GetLengthUnitsPerMeter()
}

/// The minimum length of a capsules. Very short capsules should be created as spheres
/// to avoid numerical problems.
public var B3_MIN_CAPSULE_LENGTH: Float {
    B3_LINEAR_SLOP
}

/// Minimum contact point friction weight, lower bound for speculative points. Made small
/// enough to be washed away by weights that hit 1.
public let B3_MIN_FRICTION_WEIGHT: Float = 1e-10

/// The distance between shapes where they are considered overlapped. This is needed
/// because GJK may return small positive values for overlapped shapes in degenerate
/// configurations.
public var B3_OVERLAP_SLOP: Float {
    0.1 * B3_LINEAR_SLOP
}

/// Maximum number of simultaneous worlds that can be allocated
public let B3_MAX_WORLDS: Int32 = 128

/// The maximum rotation of a body per time step. This limit is very large and is used
/// to prevent numerical problems. You shouldn't need to adjust this.
/// @warning increasing this to 0.5f * B3_PI or greater will break continuous collision.
public let B3_MAX_ROTATION: Float = 0.25 * B3_PI

/// @warning modifying this can have a significant impact on performance and stability
public var B3_SPECULATIVE_DISTANCE: Float {
    4.0 * B3_LINEAR_SLOP
}

/// The rest offset is used for mesh contact to reduce ghost collisions and assist with CCD.
/// The rest offset adjusts the contact point separation value, making the solver push the shapes
/// apart by this distance.
/// Must be at least B3_LINEAR_SLOP and less than B3_SPECULATIVE_DISTANCE.
public var B3_MESH_REST_OFFSET: Float {
    1.0 * B3_LINEAR_SLOP
}

/// The default contact recycling distance.
public var B3_CONTACT_RECYCLE_DISTANCE: Float {
    10.0 * B3_LINEAR_SLOP
}

/// The default contact recycling world angle threshold. For performance this value
/// is cos(angle/2)^2. This value corresponds to 10 degrees.
public let B3_CONTACT_RECYCLE_ANGULAR_DISTANCE: Float = 0.99240388

/// This is used to fatten AABBs in the dynamic tree. This allows proxies
/// to move by a small amount without triggering a tree adjustment. This is in meters.
/// @warning modifying this can have a significant impact on performance
public var B3_MAX_AABB_MARGIN: Float {
    0.05 * b3GetLengthUnitsPerMeter()
}

/// Per-shape AABB margin is a fraction of the shape extent (capped by B3_MAX_AABB_MARGIN).
/// Small shapes get small margins; large shapes are clamped to the cap.
public let B3_AABB_MARGIN_FRACTION: Float = 0.125

/// The time that a body must be still before it will go to sleep. In seconds.
public let B3_TIME_TO_SLEEP: Float = 0.5

/// The maximum number of restitution iterations. Needed to avoid a solver overflow.
public let B3_MAX_RESTITUTION_ITERATIONS: Int32 = 63

/// The maximum number of contact manifolds between shape pairs. Excess manifolds are dropped using heuristics until
/// this number is reached.
public let B3_MAX_MANIFOLDS: Int32 = 8

/// The maximum number of contact points between two touching shapes. `b3Manifold` holds a
/// `FixedArray4`, so this is fixed at Box3D's default.
public let B3_MAX_MANIFOLD_POINTS: Int32 = 4

/// The number of iterations for gyroscopic torques.
public let B3_GYROSCOPIC_ITERATIONS: Int32 = 1

/// The maximum number of convex hull vertices. This is fixed for performance reasons.
public let B3_MAX_HULL_VERTICES: Int32 = 128

/// The maximum number of convex hull faces.
public let B3_MAX_HULL_FACES: Int32 = 128

/// The maximum number of convex hull edges. Full edges, not half-edges.
public let B3_MAX_HULL_EDGES: Int32 = 128

/// Relative tolerance used to determine if two edges are parallel.
public let B3_PARALLEL_EDGE_TOL: Float = 0.005

/// The maximum number points to use for shape cast proxies (swept point cloud).
public let B3_MAX_SHAPE_CAST_POINTS: Int32 = B3_MAX_HULL_VERTICES

/// These generous limits allow for easy hashing. See b3ShapePairKey.
public let B3_SHAPE_POWER: Int32 = 22
public let B3_CHILD_POWER: Int32 = 64 - 2 * B3_SHAPE_POWER
public let B3_MAX_SHAPES: Int32 = 1 << B3_SHAPE_POWER
public let B3_MAX_CHILD_SHAPES: Int32 = 1 << B3_CHILD_POWER
