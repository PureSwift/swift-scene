//
//  AABB.swift
//  Physics3D
//
//  Box3D's aabb.h and aabb.c. SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//

// Get the surface area (perimeter)
@inline(__always)
func b3Perimeter(_ a: b3AABB) -> Float {
    let wx = a.upperBound.x - a.lowerBound.x
    let wy = a.upperBound.y - a.lowerBound.y
    let wz = a.upperBound.z - a.lowerBound.z
    return 2.0 * (wx * wz + wy * wx + wz * wy)
}

/// Enlarge a to contain b
/// @return true if the AABB grew
@inline(__always)
@discardableResult
func b3EnlargeAABB(_ a: inout b3AABB, _ b: b3AABB) -> Bool {
    var changed = false
    if b.lowerBound.x < a.lowerBound.x {
        a.lowerBound.x = b.lowerBound.x
        changed = true
    }

    if b.lowerBound.y < a.lowerBound.y {
        a.lowerBound.y = b.lowerBound.y
        changed = true
    }

    if b.lowerBound.z < a.lowerBound.z {
        a.lowerBound.z = b.lowerBound.z
        changed = true
    }

    if a.upperBound.x < b.upperBound.x {
        a.upperBound.x = b.upperBound.x
        changed = true
    }

    if a.upperBound.y < b.upperBound.y {
        a.upperBound.y = b.upperBound.y
        changed = true
    }

    if a.upperBound.z < b.upperBound.z {
        a.upperBound.z = b.upperBound.z
        changed = true
    }

    return changed
}

@inline(__always)
func b3FarthestPointOnAABB(_ b: b3AABB, _ p: b3Vec3) -> b3Vec3 {
    b3Vec3(
        x: (p.x - b.lowerBound.x) > (b.upperBound.x - p.x) ? b.lowerBound.x : b.upperBound.x,
        y: (p.y - b.lowerBound.y) > (b.upperBound.y - p.y) ? b.lowerBound.y : b.upperBound.y,
        z: (p.z - b.lowerBound.z) > (b.upperBound.z - p.z) ? b.lowerBound.z : b.upperBound.z
    )
}

/// Ray cast an AABB. This is a custom function used by height fields. Similar to Real-time
/// Collision Detection, p179.
func b3RayCastAABB(_ a: b3AABB, _ p1: b3Vec3, _ p2: b3Vec3, _ minFraction: inout Float, _ maxFraction: inout Float) -> Bool {
    // Ray direction and length
    let d = b3Sub(p2, p1)
    let rayLength = b3Length(d)

    // Handle degenerate ray
    if rayLength < FLT_EPSILON {
        // Check if point is inside AABB
        if p1.x >= a.lowerBound.x && p1.x <= a.upperBound.x && p1.y >= a.lowerBound.y && p1.y <= a.upperBound.y
            && p1.z >= a.lowerBound.z && p1.z <= a.upperBound.z
        {
            minFraction = 0.0
            maxFraction = 0.0
            return true
        }

        return false
    }

    let rayDir = b3MulSV(1.0 / rayLength, d)

    // Slab method for ray-AABB intersection
    var tMin: Float = 0.0
    var tMax = rayLength

    // x-axis
    do {
        let rayComponent = rayDir.x
        let rayStart = p1.x
        let boxMin = a.lowerBound.x
        let boxMax = a.upperBound.x

        if b3AbsFloat(rayComponent) < FLT_EPSILON {
            // Ray is parallel to slab, check if ray origin is within slab
            if rayStart < boxMin || rayStart > boxMax {
                return false
            }
        } else {
            // Compute intersection distances
            var t1 = (boxMin - rayStart) / rayComponent
            var t2 = (boxMax - rayStart) / rayComponent

            // Ensure t1 <= t2
            if t1 > t2 {
                let temp = t1
                t1 = t2
                t2 = temp
            }

            // Update intersection interval
            tMin = b3MaxFloat(tMin, t1)
            tMax = b3MinFloat(tMax, t2)

            // Check for no intersection
            if tMin > tMax {
                return false
            }
        }
    }

    // y-axis
    do {
        let rayComponent = rayDir.y
        let rayStart = p1.y
        let boxMin = a.lowerBound.y
        let boxMax = a.upperBound.y

        if b3AbsFloat(rayComponent) < FLT_EPSILON {
            // Ray is parallel to slab, check if ray origin is within slab
            if rayStart < boxMin || rayStart > boxMax {
                return false
            }
        } else {
            // Compute intersection distances
            var t1 = (boxMin - rayStart) / rayComponent
            var t2 = (boxMax - rayStart) / rayComponent

            // Ensure t1 <= t2
            if t1 > t2 {
                let temp = t1
                t1 = t2
                t2 = temp
            }

            // Update intersection interval
            tMin = b3MaxFloat(tMin, t1)
            tMax = b3MinFloat(tMax, t2)

            // Check for no intersection
            if tMin > tMax {
                return false
            }
        }
    }

    // z-axis
    do {
        let rayComponent = rayDir.z
        let rayStart = p1.z
        let boxMin = a.lowerBound.z
        let boxMax = a.upperBound.z

        if b3AbsFloat(rayComponent) < FLT_EPSILON {
            // Ray is parallel to slab, check if ray origin is within slab
            if rayStart < boxMin || rayStart > boxMax {
                return false
            }
        } else {
            // Compute intersection distances
            var t1 = (boxMin - rayStart) / rayComponent
            var t2 = (boxMax - rayStart) / rayComponent

            // Ensure t1 <= t2
            if t1 > t2 {
                let temp = t1
                t1 = t2
                t2 = temp
            }

            // Update intersection interval
            tMin = b3MaxFloat(tMin, t1)
            tMax = b3MinFloat(tMax, t2)

            // Check for no intersection
            if tMin > tMax {
                return false
            }
        }
    }

    // Check if intersection is behind ray start
    if tMax < 0.0 {
        return false
    }

    // Convert distances to fractions
    minFraction = b3ClampFloat(tMin / rayLength, 0.0, 1.0)
    maxFraction = b3ClampFloat(tMax / rayLength, 0.0, 1.0)

    return true
}
