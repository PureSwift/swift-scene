//
//  Sphere.swift
//  Physics3D
//
//  Box3D's sphere.c: sphere mass, bounds, overlap, ray and shape casts, and
//  the character mover's sphere planes. SPDX-FileCopyrightText: 2026 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  Dirk Gregorius contributed portions of this code.
//
//  A C pointer to a value the function only reads is the value here; a
//  pointer the function writes through is `inout`. C points a proxy at the
//  sphere's center; here the proxy points at a copy of it that lives as long
//  as the query that reads it. `b3ComputeSweptSphereAABB` and
//  `b3CollideMoverAndSphere` are declared in Box3D's internal shape.h and are
//  internal here.
//

/// Compute mass properties of a sphere
public func b3ComputeSphereMass(_ shape: b3Sphere, _ density: Float) -> b3MassData {
    let center = shape.center
    let radius = shape.radius

    let volume: Float = 4.0 / 3.0 * B3_PI * radius * radius * radius
    let mass = volume * density
    let ixx: Float = 0.4 * mass * radius * radius

    var out = b3MassData()
    out.mass = mass
    out.center = center

    // Inertia about the center of mass
    out.inertia = b3MakeDiagonalMatrix(ixx, ixx, ixx)
    return out
}

/// Compute the bounding box of a transformed sphere
public func b3ComputeSphereAABB(_ shape: b3Sphere, _ transform: b3Transform) -> b3AABB {
    let center = b3TransformPoint(transform, shape.center)
    let radius = shape.radius
    let extent = b3Vec3(x: radius, y: radius, z: radius)
    return b3AABB(lowerBound: b3Sub(center, extent), upperBound: b3Add(center, extent))
}

func b3ComputeSweptSphereAABB(_ shape: b3Sphere, _ xf1: b3Transform, _ xf2: b3Transform) -> b3AABB {
    let r = b3Vec3(x: shape.radius, y: shape.radius, z: shape.radius)
    let center1 = b3TransformPoint(xf1, shape.center)
    let center2 = b3TransformPoint(xf2, shape.center)
    return b3AABB(lowerBound: b3Sub(b3Min(center1, center2), r), upperBound: b3Add(b3Max(center1, center2), r))
}

/// Overlap shape versus sphere
public func b3OverlapSphere(_ shape: b3Sphere, _ shapeTransform: b3Transform, _ proxy: b3ShapeProxy) -> Bool {
    withUnsafePointer(to: shape.center) { center in
        var input = b3DistanceInput()
        input.proxyA = b3ShapeProxy(points: center, count: 1, radius: shape.radius)
        input.proxyB = proxy
        input.transform = b3InvMulTransforms(shapeTransform, b3Transform_identity)
        input.useRadii = true

        var cache = b3SimplexCache()
        let output = b3ShapeDistance(input, &cache, nil, 0)
        return output.distance < B3_OVERLAP_SLOP
    }
}

/// Ray cast versus sphere in local space. A zero length ray is a point query. Initial overlap
/// reports a hit at the ray origin with zero fraction and zero normal.
///
/// Precision Improvements for Ray / Sphere Intersection - Ray Tracing Gems 2019
/// http://www.codercorner.com/blog/?p=321
public func b3RayCastSphere(_ shape: b3Sphere, _ input: b3RayCastInput) -> b3CastOutput {
    assert(b3IsValidRay(input))
    var output = b3CastOutput()

    let p = shape.center

    // Shift ray so sphere center is the origin
    let s = b3Sub(input.origin, p)

    let r = shape.radius
    let rr = r * r

    var length: Float = 0
    let d = b3GetLengthAndNormalize(&length, input.translation)
    if length == 0.0 {
        // zero length ray

        if b3LengthSquared(s) < rr {
            // initial overlap
            output.point = input.origin
            output.hit = true
        }

        return output
    }

    // Find closest point on ray to origin

    // solve: dot(s + t * d, d) = 0
    let t = -b3Dot(s, d)

    // c is the closest point on the line to the origin
    let c = b3MulAdd(s, t, d)

    let cc = b3Dot(c, c)

    if cc > rr {
        // closest point is outside the sphere
        return output
    }

    // Pythagoras
    let h = (rr - cc).squareRoot()

    let fraction = t - h

    if fraction < 0.0 || input.maxFraction * length < fraction {
        // intersection is point outside the range of the ray segment

        if b3LengthSquared(s) < rr {
            // initial overlap
            output.point = input.origin
            output.hit = true
        }

        return output
    }

    let hitPoint = b3MulAdd(s, fraction, d)

    output.fraction = fraction / length

    if output.fraction > input.maxFraction {
        b3Log("sphere input fraction = %g, output fraction = %g")
        output.fraction = input.maxFraction
    }

    output.normal = b3Normalize(hitPoint)
    output.point = b3MulAdd(p, shape.radius, output.normal)
    output.hit = true

    return output
}

/// Ray cast versus a hollow sphere shell in local space. Unlike the solid sphere a ray starting
/// inside is not an overlap: it passes through and hits the far wall.
///
/// Precision Improvements for Ray / Sphere Intersection - Ray Tracing Gems 2019
/// http://www.codercorner.com/blog/?p=321
public func b3RayCastHollowSphere(_ sphere: b3Sphere, _ input: b3RayCastInput) -> b3CastOutput {
    let p = sphere.center

    var output = b3CastOutput()

    // Shift ray so sphere center is the origin
    let s = b3Sub(input.origin, p)
    let d = b3Normalize(input.translation)

    // Find closest point on ray to origin

    // solve: dot(s + t * d, d) = 0
    let t = -b3Dot(s, d)

    // c is the closest point on the line to the origin
    let c = b3MulAdd(s, t, d)

    let cc = b3Dot(c, c)
    let r = sphere.radius
    let rr = r * r

    if cc > rr {
        // closest point is outside the sphere
        return output
    }

    // Pythagoras
    let h = (rr - cc).squareRoot()

    var fraction = t - h

    if fraction < 0.0 {
        fraction = t + h
    }

    if fraction < 0.0 {
        // behind the ray
        return output
    }

    if fraction > input.maxFraction {
        return output
    }

    let hitPoint = b3MulAdd(s, fraction, d)

    output.fraction = fraction
    output.normal = b3Normalize(hitPoint)
    output.point = b3MulAdd(p, sphere.radius, output.normal)
    output.hit = true

    return output
}

/// Shape cast versus a sphere. Initial overlap is treated as a miss.
public func b3ShapeCastSphere(_ sphere: b3Sphere, _ input: b3ShapeCastInput) -> b3CastOutput {
    withUnsafePointer(to: sphere.center) { center in
        var pairInput = b3ShapeCastPairInput()
        pairInput.proxyA = b3ShapeProxy(points: center, count: 1, radius: sphere.radius)
        pairInput.proxyB = input.proxy
        pairInput.transform = b3Transform_identity
        pairInput.translationB = input.translation
        pairInput.maxFraction = input.maxFraction
        pairInput.canEncroach = input.canEncroach

        let output = b3ShapeCast(pairInput)
        return output
    }
}

func b3CollideMoverAndSphere(_ result: inout b3PlaneResult, _ shape: b3Sphere, _ mover: b3Capsule) -> Int32 {
    let totalRadius = mover.radius + shape.radius
    let closest = b3PointToSegmentDistance(mover.center1, mover.center2, shape.center)

    // The normal points from the sphere toward the mover.
    var distance: Float = 0
    var normal = b3GetLengthAndNormalize(&distance, b3Sub(closest, shape.center))

    if distance > totalRadius {
        return 0
    }

    let linearSlop = B3_LINEAR_SLOP
    if distance < linearSlop {
        // Deep overlap: the mover axis passes through the sphere center, so no
        // direction is preferred. Push perpendicular to the mover axis.
        var length: Float = 0
        let axis = b3GetLengthAndNormalize(&length, b3Sub(mover.center2, mover.center1))
        normal = length > linearSlop ? b3Perp(axis) : b3Vec3_axisY
        distance = 0.0
    }

    let plane = b3Plane(normal: normal, offset: totalRadius - distance)
    result = b3PlaneResult(plane: plane, point: shape.center, triangleIndex: 0, childIndex: 0, materialIndex: 0)
    return 1
}
