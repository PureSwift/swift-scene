//
//  HullQueries.swift
//  Physics3D
//
//  Box3D's hull.c, the functions Hull.swift leaves out because they call
//  distance.c: hull overlap, shape cast and mover collision.
//  SPDX-FileCopyrightText: 2026 Erin Catto
//  SPDX-License-Identifier: MIT
//  Dirk Gregorius contributed portions of this code.
//

public func b3OverlapHull(_ shape: UnsafePointer<b3HullData>, _ shapeTransform: b3Transform, _ proxy: b3ShapeProxy) -> Bool {
    let points = b3GetHullPoints(shape)

    var input = b3DistanceInput()
    input.proxyA = b3ShapeProxy(points: points, count: shape.pointee.vertexCount, radius: 0)
    input.proxyB = proxy
    input.transform = b3InvMulTransforms(shapeTransform, b3Transform_identity)
    input.useRadii = true

    var cache = b3SimplexCache()
    let output = b3ShapeDistance(input, &cache, nil, 0)
    return output.distance < B3_OVERLAP_SLOP
}

public func b3ShapeCastHull(_ shape: UnsafePointer<b3HullData>, _ input: b3ShapeCastInput) -> b3CastOutput {
    let points = b3GetHullPoints(shape)

    var pairInput = b3ShapeCastPairInput()
    pairInput.proxyA = b3ShapeProxy(points: points, count: shape.pointee.vertexCount, radius: 0)
    pairInput.proxyB = input.proxy
    pairInput.transform = b3Transform_identity
    pairInput.translationB = input.translation
    pairInput.maxFraction = input.maxFraction
    pairInput.canEncroach = input.canEncroach

    let output = b3ShapeCast(pairInput)
    return output
}

/// Writes at most one plane to `result` and returns the count.
func b3CollideMoverAndHull(_ result: inout b3PlaneResult, _ shape: UnsafePointer<b3HullData>, _ mover: b3Capsule) -> Int32 {
    let points = b3GetHullPoints(shape)

    // The mover's centers, as C points at `&mover->center1`.
    var centers = FixedArray2(repeating: mover.center1)
    centers[1] = mover.center2

    let totalRadius = mover.radius

    var cache = b3SimplexCache()
    let distanceOutput = centers.withUnsafeBufferPointer { centerPoints in
        var distanceInput = b3DistanceInput()
        distanceInput.proxyA = b3ShapeProxy(points: points, count: shape.pointee.vertexCount, radius: 0)
        distanceInput.proxyB = b3ShapeProxy(points: centerPoints.baseAddress, count: 2, radius: mover.radius)
        distanceInput.transform = b3Transform_identity
        distanceInput.useRadii = false

        return b3ShapeDistance(distanceInput, &cache, nil, 0)
    }

    if distanceOutput.distance == 0 {
        // I could handle deep overlap on hulls, but there is no reasonable solution for
        // deep overlap on meshes. So if someone converted a hull to a mesh there would be
        // different behavior. So I think there is not a good reason to handle deep overlap
        // on hulls.
        return 0
    }

    if distanceOutput.distance <= totalRadius {
        let plane = b3Plane(normal: distanceOutput.normal, offset: totalRadius - distanceOutput.distance)
        result = b3PlaneResult(plane: plane, point: distanceOutput.pointA, triangleIndex: 0, childIndex: 0, materialIndex: 0)
        return 1
    }

    return 0
}
