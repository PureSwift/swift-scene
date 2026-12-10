//
//  ShapeProxy.swift
//  Physics3D
//
//  From Box3D's shape.c: the two proxy helpers the mesh, height field and
//  compound queries share. shape.c's other pure functions are in Shape.swift;
//  the ones that need the world come with it.
//

/// Moves a proxy's points into the frame of `transform`, writing them to
/// `buffer`, which must hold `B3_MAX_SHAPE_CAST_POINTS` points. The returned
/// proxy points into `buffer`.
func b3MakeLocalProxy(_ proxy: b3ShapeProxy, _ transform: b3Transform, _ buffer: UnsafeMutablePointer<b3Vec3>) -> b3ShapeProxy {
    let invTransform = b3InvertTransform(transform)
    let R = b3MakeMatrixFromQuat(invTransform.q)

    let count = b3MinInt(proxy.count, B3_MAX_SHAPE_CAST_POINTS)
    for i in 0..<Int(count) {
        buffer[i] = b3Add(b3MulMV(R, proxy.points![i]), invTransform.p)
    }

    return b3ShapeProxy(points: UnsafePointer(buffer), count: count, radius: proxy.radius)
}

/// The bounds of a proxy's points, grown by its radius.
func b3ComputeProxyAABB(_ proxy: b3ShapeProxy) -> b3AABB {
    let points = proxy.points!
    var aabb = b3AABB(lowerBound: points[0], upperBound: points[0])

    for i in 1..<Int(max(proxy.count, 1)) {
        aabb.lowerBound = b3Min(aabb.lowerBound, points[i])
        aabb.upperBound = b3Max(aabb.upperBound, points[i])
    }

    let r = b3Vec3(x: proxy.radius, y: proxy.radius, z: proxy.radius)
    aabb.lowerBound = b3Sub(aabb.lowerBound, r)
    aabb.upperBound = b3Add(aabb.upperBound, r)
    return aabb
}
