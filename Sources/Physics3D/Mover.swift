//
//  Mover.swift
//  Physics3D
//
//  Box3D's mover.c, the character mover's plane solver.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//

/// Solves the position of a mover that satisfies the given collision planes.
/// @param targetDelta the desired translation from the position used to generate the collision
/// planes
/// @param planes the collision planes
/// @param count the number of collision planes
public func b3SolvePlanes(_ targetDelta: b3Vec3, _ planes: UnsafeMutablePointer<b3CollisionPlane>, _ count: Int32) -> b3PlaneSolverResult {
    let count = Int(count)
    for i in 0 ..< count {
        planes[i].push = 0
    }

    var delta = targetDelta
    let tolerance = B3_LINEAR_SLOP

    var iteration: Int32 = 0
    while iteration < 20 {
        var totalPush: Float = 0
        for planeIndex in 0 ..< count {
            let plane = planes + planeIndex

            // Add slop to prevent jitter
            let separation = b3PlaneSeparation(plane.pointee.plane, delta) + B3_LINEAR_SLOP

            var push = -separation

            // Clamp accumulated push
            let accumulatedPush = plane.pointee.push
            plane.pointee.push = b3ClampFloat(plane.pointee.push + push, 0, plane.pointee.pushLimit)
            push = plane.pointee.push - accumulatedPush
            delta = b3MulAdd(delta, push, plane.pointee.plane.normal)

            // Track maximum push for convergence
            totalPush += b3AbsFloat(push)
        }

        if totalPush < tolerance {
            break
        }
        iteration += 1
    }

    return b3PlaneSolverResult(delta: delta, iterationCount: iteration)
}

/// Clips the velocity against the given collision planes. Planes with zero push or clipVelocity set
/// to false are skipped.
public func b3ClipVector(_ vector: b3Vec3, _ planes: UnsafePointer<b3CollisionPlane>, _ count: Int32) -> b3Vec3 {
    var v = vector

    for planeIndex in 0 ..< Int(count) {
        let plane = planes[planeIndex]
        if plane.push == 0 || plane.clipVelocity == false {
            continue
        }

        v = b3MulSub(v, b3MinFloat(0, b3Dot(v, plane.plane.normal)), plane.plane.normal)
    }

    return v
}
