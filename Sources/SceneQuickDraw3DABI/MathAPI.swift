// QD3DMath.h: points, vectors, matrices, quaternions and bounds, in the header's order, over SceneQuickDraw3D's math.
// Each writes its result through the caller's pointer, which may be one of its inputs, and returns it. Each starts,
// as Quesa's do, by clearing what the Error Manager last reported.

import CQuickDraw3D
import SceneQuickDraw3D

// MARK: - Setting

@c @implementation
public func Q3Vector2D_Set(_ vector2D: UnsafeMutablePointer<TQ3Vector2D>, _ x: Float, _ y: Float) -> UnsafeMutablePointer<TQ3Vector2D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Vector2D(x: x, y: y), in: vector2D)
}

@c @implementation
public func Q3Vector3D_Set(_ vector3D: UnsafeMutablePointer<TQ3Vector3D>, _ x: Float, _ y: Float, _ z: Float) -> UnsafeMutablePointer<TQ3Vector3D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Vector3D(x: x, y: y, z: z), in: vector3D)
}

@c @implementation
public func Q3Point2D_Set(_ point2D: UnsafeMutablePointer<TQ3Point2D>, _ x: Float, _ y: Float) -> UnsafeMutablePointer<TQ3Point2D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Point2D(x: x, y: y), in: point2D)
}

@c @implementation
public func Q3Param2D_Set(_ param2D: UnsafeMutablePointer<TQ3Param2D>, _ u: Float, _ v: Float) -> UnsafeMutablePointer<TQ3Param2D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Param2D(u: u, v: v), in: param2D)
}

@c @implementation
public func Q3RationalPoint3D_Set(_ rationalPoint3D: UnsafeMutablePointer<TQ3RationalPoint3D>, _ x: Float, _ y: Float, _ w: Float) -> UnsafeMutablePointer<TQ3RationalPoint3D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3RationalPoint3D(x: x, y: y, w: w), in: rationalPoint3D)
}

@c @implementation
public func Q3Point3D_Set(_ point3D: UnsafeMutablePointer<TQ3Point3D>, _ x: Float, _ y: Float, _ z: Float) -> UnsafeMutablePointer<TQ3Point3D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Point3D(x: x, y: y, z: z), in: point3D)
}

@c @implementation
public func Q3RationalPoint4D_Set(_ rationalPoint4D: UnsafeMutablePointer<TQ3RationalPoint4D>, _ x: Float, _ y: Float, _ z: Float, _ w: Float) -> UnsafeMutablePointer<TQ3RationalPoint4D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3RationalPoint4D(x: x, y: y, z: z, w: w), in: rationalPoint4D)
}

@c @implementation
public func Q3PolarPoint_Set(_ polarPoint: UnsafeMutablePointer<TQ3PolarPoint>, _ r: Float, _ theta: Float) -> UnsafeMutablePointer<TQ3PolarPoint> {
    Q3ErrorManager.bottleneck()
    return store(TQ3PolarPoint(r: r, theta: theta), in: polarPoint)
}

@c @implementation
public func Q3SphericalPoint_Set(_ sphericalPoint: UnsafeMutablePointer<TQ3SphericalPoint>, _ rho: Float, _ theta: Float, _ phi: Float) -> UnsafeMutablePointer<TQ3SphericalPoint> {
    Q3ErrorManager.bottleneck()
    return store(TQ3SphericalPoint(rho: rho, theta: theta, phi: phi), in: sphericalPoint)
}

// MARK: - Converting dimension

/// (x, y, 1), as Quesa makes it.
@c @implementation
public func Q3Vector2D_To3D(_ vector2D: UnsafePointer<TQ3Vector2D>, _ result: UnsafeMutablePointer<TQ3Vector3D>) -> UnsafeMutablePointer<TQ3Vector3D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Vector3D(x: vector2D.pointee.x, y: vector2D.pointee.y, z: 1), in: result)
}

/// x and y over z.
@c @implementation
public func Q3Vector3D_To2D(_ vector3D: UnsafePointer<TQ3Vector3D>, _ result: UnsafeMutablePointer<TQ3Vector2D>) -> UnsafeMutablePointer<TQ3Vector2D> {
    Q3ErrorManager.bottleneck()
    let v = vector3D.pointee.q3
    return store(TQ3Vector2D(Q3Math.point(v)), in: result)
}

@c @implementation
public func Q3Point2D_To3D(_ point2D: UnsafePointer<TQ3Point2D>, _ result: UnsafeMutablePointer<TQ3RationalPoint3D>) -> UnsafeMutablePointer<TQ3RationalPoint3D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3RationalPoint3D(x: point2D.pointee.x, y: point2D.pointee.y, w: 1), in: result)
}

@c @implementation
public func Q3RationalPoint3D_To2D(_ rationalPoint3D: UnsafePointer<TQ3RationalPoint3D>, _ result: UnsafeMutablePointer<TQ3Point2D>) -> UnsafeMutablePointer<TQ3Point2D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Point2D(Q3Math.point(rationalPoint3D.pointee.q3)), in: result)
}

@c @implementation
public func Q3Point3D_To4D(_ point3D: UnsafePointer<TQ3Point3D>, _ result: UnsafeMutablePointer<TQ3RationalPoint4D>) -> UnsafeMutablePointer<TQ3RationalPoint4D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3RationalPoint4D(SIMD4(point3D.pointee.q3, 1)), in: result)
}

@c @implementation
public func Q3RationalPoint4D_To3D(_ rationalPoint4D: UnsafePointer<TQ3RationalPoint4D>, _ result: UnsafeMutablePointer<TQ3Point3D>) -> UnsafeMutablePointer<TQ3Point3D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Point3D(Q3Math.point(rationalPoint4D.pointee.q3)), in: result)
}

// MARK: - Polar and spherical points

@c @implementation
public func Q3Point2D_ToPolar(_ point2D: UnsafePointer<TQ3Point2D>, _ result: UnsafeMutablePointer<TQ3PolarPoint>) -> UnsafeMutablePointer<TQ3PolarPoint> {
    Q3ErrorManager.bottleneck()
    return store(TQ3PolarPoint(Q3Math.polar(point2D.pointee.q3)), in: result)
}

@c @implementation
public func Q3PolarPoint_ToPoint2D(_ polarPoint: UnsafePointer<TQ3PolarPoint>, _ result: UnsafeMutablePointer<TQ3Point2D>) -> UnsafeMutablePointer<TQ3Point2D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Point2D(Q3Math.point(polarPoint.pointee.q3)), in: result)
}

@c @implementation
public func Q3Point3D_ToSpherical(_ point3D: UnsafePointer<TQ3Point3D>, _ result: UnsafeMutablePointer<TQ3SphericalPoint>) -> UnsafeMutablePointer<TQ3SphericalPoint> {
    Q3ErrorManager.bottleneck()
    return store(TQ3SphericalPoint(Q3Math.spherical(point3D.pointee.q3)), in: result)
}

@c @implementation
public func Q3SphericalPoint_ToPoint3D(_ sphericalPoint: UnsafePointer<TQ3SphericalPoint>, _ result: UnsafeMutablePointer<TQ3Point3D>) -> UnsafeMutablePointer<TQ3Point3D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Point3D(Q3Math.point(sphericalPoint.pointee.q3)), in: result)
}

// MARK: - Products and lengths

@c @implementation
public func Q3Vector2D_Dot(_ v1: UnsafePointer<TQ3Vector2D>, _ v2: UnsafePointer<TQ3Vector2D>) -> Float {
    Q3ErrorManager.bottleneck()
    let a = v1.pointee, b = v2.pointee
    return a.x * b.x + a.y * b.y
}

@c @implementation
public func Q3Vector3D_Dot(_ v1: UnsafePointer<TQ3Vector3D>, _ v2: UnsafePointer<TQ3Vector3D>) -> Float {
    Q3ErrorManager.bottleneck()
    return Q3Math.dot(v1.pointee.q3, v2.pointee.q3)
}

@c @implementation
public func Q3Vector2D_Cross(_ v1: UnsafePointer<TQ3Vector2D>, _ v2: UnsafePointer<TQ3Vector2D>) -> Float {
    Q3ErrorManager.bottleneck()
    return Q3Math.cross(v1.pointee.q3, v2.pointee.q3)
}

@c @implementation
public func Q3Vector3D_Cross(_ v1: UnsafePointer<TQ3Vector3D>, _ v2: UnsafePointer<TQ3Vector3D>, _ result: UnsafeMutablePointer<TQ3Vector3D>) -> UnsafeMutablePointer<TQ3Vector3D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Vector3D(Q3Math.cross(v1.pointee.q3, v2.pointee.q3)), in: result)
}

@c @implementation
public func Q3Point3D_CrossProductTri(_ p1: UnsafePointer<TQ3Point3D>, _ p2: UnsafePointer<TQ3Point3D>, _ p3: UnsafePointer<TQ3Point3D>, _ result: UnsafeMutablePointer<TQ3Vector3D>) -> UnsafeMutablePointer<TQ3Vector3D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Vector3D(Q3Math.crossProductTri(p1.pointee.q3, p2.pointee.q3, p3.pointee.q3)), in: result)
}

@c @implementation
public func Q3Vector2D_Length(_ vector2D: UnsafePointer<TQ3Vector2D>) -> Float {
    Q3ErrorManager.bottleneck()
    let v = vector2D.pointee
    return (v.x * v.x + v.y * v.y).squareRoot()
}

@c @implementation
public func Q3Vector3D_Length(_ vector3D: UnsafePointer<TQ3Vector3D>) -> Float {
    Q3ErrorManager.bottleneck()
    return Q3Math.length(vector3D.pointee.q3)
}

private func distanceSquared<V: SIMD>(_ a: V, _ b: V) -> Float where V.Scalar == Float {
    let d = a - b
    return (d * d).sum()
}

@c @implementation
public func Q3Point2D_Distance(_ p1: UnsafePointer<TQ3Point2D>, _ p2: UnsafePointer<TQ3Point2D>) -> Float {
    Q3ErrorManager.bottleneck()
    return distanceSquared(p1.pointee.q3, p2.pointee.q3).squareRoot()
}

@c @implementation
public func Q3Point2D_DistanceSquared(_ p1: UnsafePointer<TQ3Point2D>, _ p2: UnsafePointer<TQ3Point2D>) -> Float {
    Q3ErrorManager.bottleneck()
    return distanceSquared(p1.pointee.q3, p2.pointee.q3)
}

@c @implementation
public func Q3Param2D_Distance(_ p1: UnsafePointer<TQ3Param2D>, _ p2: UnsafePointer<TQ3Param2D>) -> Float {
    Q3ErrorManager.bottleneck()
    return distanceSquared(p1.pointee.q3, p2.pointee.q3).squareRoot()
}

@c @implementation
public func Q3Param2D_DistanceSquared(_ p1: UnsafePointer<TQ3Param2D>, _ p2: UnsafePointer<TQ3Param2D>) -> Float {
    Q3ErrorManager.bottleneck()
    return distanceSquared(p1.pointee.q3, p2.pointee.q3)
}

/// Between (x, y, w) and (x, y, w), as QuickDraw 3D 1.6 measures it; Quesa divides by w first.
@c @implementation
public func Q3RationalPoint3D_Distance(_ p1: UnsafePointer<TQ3RationalPoint3D>, _ p2: UnsafePointer<TQ3RationalPoint3D>) -> Float {
    Q3ErrorManager.bottleneck()
    return distanceSquared(p1.pointee.q3, p2.pointee.q3).squareRoot()
}

@c @implementation
public func Q3RationalPoint3D_DistanceSquared(_ p1: UnsafePointer<TQ3RationalPoint3D>, _ p2: UnsafePointer<TQ3RationalPoint3D>) -> Float {
    Q3ErrorManager.bottleneck()
    return distanceSquared(p1.pointee.q3, p2.pointee.q3)
}

@c @implementation
public func Q3Point3D_Distance(_ p1: UnsafePointer<TQ3Point3D>, _ p2: UnsafePointer<TQ3Point3D>) -> Float {
    Q3ErrorManager.bottleneck()
    return distanceSquared(p1.pointee.q3, p2.pointee.q3).squareRoot()
}

@c @implementation
public func Q3Point3D_DistanceSquared(_ p1: UnsafePointer<TQ3Point3D>, _ p2: UnsafePointer<TQ3Point3D>) -> Float {
    Q3ErrorManager.bottleneck()
    return distanceSquared(p1.pointee.q3, p2.pointee.q3)
}

/// Between (x, y, z, w) and (x, y, z, w), as QuickDraw 3D 1.6 measures it; Quesa divides by w first.
@c @implementation
public func Q3RationalPoint4D_Distance(_ p1: UnsafePointer<TQ3RationalPoint4D>, _ p2: UnsafePointer<TQ3RationalPoint4D>) -> Float {
    Q3ErrorManager.bottleneck()
    return distanceSquared(p1.pointee.q3, p2.pointee.q3).squareRoot()
}

@c @implementation
public func Q3RationalPoint4D_DistanceSquared(_ p1: UnsafePointer<TQ3RationalPoint4D>, _ p2: UnsafePointer<TQ3RationalPoint4D>) -> Float {
    Q3ErrorManager.bottleneck()
    return distanceSquared(p1.pointee.q3, p2.pointee.q3)
}

// MARK: - Vector arithmetic

@c @implementation
public func Q3Vector2D_Negate(_ vector2D: UnsafePointer<TQ3Vector2D>, _ result: UnsafeMutablePointer<TQ3Vector2D>) -> UnsafeMutablePointer<TQ3Vector2D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Vector2D(-vector2D.pointee.q3), in: result)
}

@c @implementation
public func Q3Vector3D_Negate(_ vector3D: UnsafePointer<TQ3Vector3D>, _ result: UnsafeMutablePointer<TQ3Vector3D>) -> UnsafeMutablePointer<TQ3Vector3D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Vector3D(-vector3D.pointee.q3), in: result)
}

@c @implementation
public func Q3Vector2D_Scale(_ vector2D: UnsafePointer<TQ3Vector2D>, _ scalar: Float, _ result: UnsafeMutablePointer<TQ3Vector2D>) -> UnsafeMutablePointer<TQ3Vector2D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Vector2D(vector2D.pointee.q3 * scalar), in: result)
}

@c @implementation
public func Q3Vector3D_Scale(_ vector3D: UnsafePointer<TQ3Vector3D>, _ scalar: Float, _ result: UnsafeMutablePointer<TQ3Vector3D>) -> UnsafeMutablePointer<TQ3Vector3D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Vector3D(vector3D.pointee.q3 * scalar), in: result)
}

@c @implementation
public func Q3Vector2D_Normalize(_ vector2D: UnsafePointer<TQ3Vector2D>, _ result: UnsafeMutablePointer<TQ3Vector2D>) -> UnsafeMutablePointer<TQ3Vector2D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Vector2D(Q3Math.normalize(vector2D.pointee.q3)), in: result)
}

@c @implementation
public func Q3Vector3D_Normalize(_ vector3D: UnsafePointer<TQ3Vector3D>, _ result: UnsafeMutablePointer<TQ3Vector3D>) -> UnsafeMutablePointer<TQ3Vector3D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Vector3D(Q3Math.normalize(vector3D.pointee.q3)), in: result)
}

@c @implementation
public func Q3Vector2D_Add(_ v1: UnsafePointer<TQ3Vector2D>, _ v2: UnsafePointer<TQ3Vector2D>, _ result: UnsafeMutablePointer<TQ3Vector2D>) -> UnsafeMutablePointer<TQ3Vector2D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Vector2D(v1.pointee.q3 + v2.pointee.q3), in: result)
}

@c @implementation
public func Q3Vector3D_Add(_ v1: UnsafePointer<TQ3Vector3D>, _ v2: UnsafePointer<TQ3Vector3D>, _ result: UnsafeMutablePointer<TQ3Vector3D>) -> UnsafeMutablePointer<TQ3Vector3D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Vector3D(v1.pointee.q3 + v2.pointee.q3), in: result)
}

@c @implementation
public func Q3Vector2D_Subtract(_ v1: UnsafePointer<TQ3Vector2D>, _ v2: UnsafePointer<TQ3Vector2D>, _ result: UnsafeMutablePointer<TQ3Vector2D>) -> UnsafeMutablePointer<TQ3Vector2D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Vector2D(v1.pointee.q3 - v2.pointee.q3), in: result)
}

@c @implementation
public func Q3Vector3D_Subtract(_ v1: UnsafePointer<TQ3Vector3D>, _ v2: UnsafePointer<TQ3Vector3D>, _ result: UnsafeMutablePointer<TQ3Vector3D>) -> UnsafeMutablePointer<TQ3Vector3D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Vector3D(v1.pointee.q3 - v2.pointee.q3), in: result)
}

// MARK: - Point and vector arithmetic

@c @implementation
public func Q3Point2D_Vector2D_Add(_ point2D: UnsafePointer<TQ3Point2D>, _ vector2D: UnsafePointer<TQ3Vector2D>, _ result: UnsafeMutablePointer<TQ3Point2D>) -> UnsafeMutablePointer<TQ3Point2D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Point2D(point2D.pointee.q3 + vector2D.pointee.q3), in: result)
}

@c @implementation
public func Q3Param2D_Vector2D_Add(_ param2D: UnsafePointer<TQ3Param2D>, _ vector2D: UnsafePointer<TQ3Vector2D>, _ result: UnsafeMutablePointer<TQ3Param2D>) -> UnsafeMutablePointer<TQ3Param2D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Param2D(param2D.pointee.q3 + vector2D.pointee.q3), in: result)
}

@c @implementation
public func Q3Point3D_Vector3D_Add(_ point3D: UnsafePointer<TQ3Point3D>, _ vector3D: UnsafePointer<TQ3Vector3D>, _ result: UnsafeMutablePointer<TQ3Point3D>) -> UnsafeMutablePointer<TQ3Point3D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Point3D(point3D.pointee.q3 + vector3D.pointee.q3), in: result)
}

@c @implementation
public func Q3Point2D_Vector2D_Subtract(_ point2D: UnsafePointer<TQ3Point2D>, _ vector2D: UnsafePointer<TQ3Vector2D>, _ result: UnsafeMutablePointer<TQ3Point2D>) -> UnsafeMutablePointer<TQ3Point2D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Point2D(point2D.pointee.q3 - vector2D.pointee.q3), in: result)
}

@c @implementation
public func Q3Param2D_Vector2D_Subtract(_ param2D: UnsafePointer<TQ3Param2D>, _ vector2D: UnsafePointer<TQ3Vector2D>, _ result: UnsafeMutablePointer<TQ3Param2D>) -> UnsafeMutablePointer<TQ3Param2D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Param2D(param2D.pointee.q3 - vector2D.pointee.q3), in: result)
}

@c @implementation
public func Q3Point3D_Vector3D_Subtract(_ point3D: UnsafePointer<TQ3Point3D>, _ vector3D: UnsafePointer<TQ3Vector3D>, _ result: UnsafeMutablePointer<TQ3Point3D>) -> UnsafeMutablePointer<TQ3Point3D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Point3D(point3D.pointee.q3 - vector3D.pointee.q3), in: result)
}

@c @implementation
public func Q3Point2D_Subtract(_ p1: UnsafePointer<TQ3Point2D>, _ p2: UnsafePointer<TQ3Point2D>, _ result: UnsafeMutablePointer<TQ3Vector2D>) -> UnsafeMutablePointer<TQ3Vector2D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Vector2D(p1.pointee.q3 - p2.pointee.q3), in: result)
}

@c @implementation
public func Q3Param2D_Subtract(_ p1: UnsafePointer<TQ3Param2D>, _ p2: UnsafePointer<TQ3Param2D>, _ result: UnsafeMutablePointer<TQ3Vector2D>) -> UnsafeMutablePointer<TQ3Vector2D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Vector2D(p1.pointee.q3 - p2.pointee.q3), in: result)
}

@c @implementation
public func Q3Point3D_Subtract(_ p1: UnsafePointer<TQ3Point3D>, _ p2: UnsafePointer<TQ3Point3D>, _ result: UnsafeMutablePointer<TQ3Vector3D>) -> UnsafeMutablePointer<TQ3Vector3D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Vector3D(p1.pointee.q3 - p2.pointee.q3), in: result)
}

// MARK: - Ratios and affine combinations

@c @implementation
public func Q3Point2D_RRatio(_ p1: UnsafePointer<TQ3Point2D>, _ p2: UnsafePointer<TQ3Point2D>, _ r1: Float, _ r2: Float, _ result: UnsafeMutablePointer<TQ3Point2D>) -> UnsafeMutablePointer<TQ3Point2D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Point2D(Q3Math.rRatio(p1.pointee.q3, p2.pointee.q3, r1, r2)), in: result)
}

@c @implementation
public func Q3Param2D_RRatio(_ p1: UnsafePointer<TQ3Param2D>, _ p2: UnsafePointer<TQ3Param2D>, _ r1: Float, _ r2: Float, _ result: UnsafeMutablePointer<TQ3Param2D>) -> UnsafeMutablePointer<TQ3Param2D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Param2D(Q3Math.rRatio(p1.pointee.q3, p2.pointee.q3, r1, r2)), in: result)
}

@c @implementation
public func Q3Point3D_RRatio(_ p1: UnsafePointer<TQ3Point3D>, _ p2: UnsafePointer<TQ3Point3D>, _ r1: Float, _ r2: Float, _ result: UnsafeMutablePointer<TQ3Point3D>) -> UnsafeMutablePointer<TQ3Point3D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Point3D(Q3Math.rRatio(p1.pointee.q3, p2.pointee.q3, r1, r2)), in: result)
}

/// Between (x, y, z, w) and (x, y, z, w), w too, as QuickDraw 3D 1.6 makes it; Quesa divides by w first.
@c @implementation
public func Q3RationalPoint4D_RRatio(_ p1: UnsafePointer<TQ3RationalPoint4D>, _ p2: UnsafePointer<TQ3RationalPoint4D>, _ r1: Float, _ r2: Float, _ result: UnsafeMutablePointer<TQ3RationalPoint4D>) -> UnsafeMutablePointer<TQ3RationalPoint4D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3RationalPoint4D(Q3Math.rRatio(p1.pointee.q3, p2.pointee.q3, r1, r2)), in: result)
}

private func weights(_ weights: UnsafePointer<Float>, _ count: TQ3Uns32) -> UnsafeBufferPointer<Float> {
    UnsafeBufferPointer(start: weights, count: Int(count))
}

@c @implementation
public func Q3Point2D_AffineComb(_ points2D: UnsafePointer<TQ3Point2D>, _ weights: UnsafePointer<Float>, _ numPoints: TQ3Uns32, _ result: UnsafeMutablePointer<TQ3Point2D>) -> UnsafeMutablePointer<TQ3Point2D> {
    Q3ErrorManager.bottleneck()
    let points = UnsafeBufferPointer(start: points2D, count: Int(numPoints)).lazy.map(\.q3)
    return store(TQ3Point2D(Q3Math.affineCombination(points, weights: SceneQuickDraw3DABI.weights(weights, numPoints))), in: result)
}

@c @implementation
public func Q3Param2D_AffineComb(_ params2D: UnsafePointer<TQ3Param2D>, _ weights: UnsafePointer<Float>, _ numPoints: TQ3Uns32, _ result: UnsafeMutablePointer<TQ3Param2D>) -> UnsafeMutablePointer<TQ3Param2D> {
    Q3ErrorManager.bottleneck()
    let points = UnsafeBufferPointer(start: params2D, count: Int(numPoints)).lazy.map(\.q3)
    return store(TQ3Param2D(Q3Math.affineCombination(points, weights: SceneQuickDraw3DABI.weights(weights, numPoints))), in: result)
}

/// Of (x, y, w), w too, as QuickDraw 3D 1.6 makes it; Quesa divides by w first.
@c @implementation
public func Q3RationalPoint3D_AffineComb(_ rationalPoints3D: UnsafePointer<TQ3RationalPoint3D>, _ weights: UnsafePointer<Float>, _ numPoints: TQ3Uns32, _ result: UnsafeMutablePointer<TQ3RationalPoint3D>) -> UnsafeMutablePointer<TQ3RationalPoint3D> {
    Q3ErrorManager.bottleneck()
    let points = UnsafeBufferPointer(start: rationalPoints3D, count: Int(numPoints)).lazy.map(\.q3)
    return store(TQ3RationalPoint3D(Q3Math.affineCombination(points, weights: SceneQuickDraw3DABI.weights(weights, numPoints))), in: result)
}

@c @implementation
public func Q3Point3D_AffineComb(_ points3D: UnsafePointer<TQ3Point3D>, _ weights: UnsafePointer<Float>, _ numPoints: TQ3Uns32, _ result: UnsafeMutablePointer<TQ3Point3D>) -> UnsafeMutablePointer<TQ3Point3D> {
    Q3ErrorManager.bottleneck()
    let points = UnsafeBufferPointer(start: points3D, count: Int(numPoints)).lazy.map(\.q3)
    return store(TQ3Point3D(Q3Math.affineCombination(points, weights: SceneQuickDraw3DABI.weights(weights, numPoints))), in: result)
}

/// Of (x, y, z, w), w too, as QuickDraw 3D 1.6 makes it; Quesa divides by w first.
@c @implementation
public func Q3RationalPoint4D_AffineComb(_ rationalPoints4D: UnsafePointer<TQ3RationalPoint4D>, _ weights: UnsafePointer<Float>, _ numPoints: TQ3Uns32, _ result: UnsafeMutablePointer<TQ3RationalPoint4D>) -> UnsafeMutablePointer<TQ3RationalPoint4D> {
    Q3ErrorManager.bottleneck()
    let points = UnsafeBufferPointer(start: rationalPoints4D, count: Int(numPoints)).lazy.map(\.q3)
    return store(TQ3RationalPoint4D(Q3Math.affineCombination(points, weights: SceneQuickDraw3DABI.weights(weights, numPoints))), in: result)
}

// MARK: - Transforming

@c @implementation
public func Q3Vector2D_Transform(_ vector2D: UnsafePointer<TQ3Vector2D>, _ matrix3x3: UnsafePointer<TQ3Matrix3x3>, _ result: UnsafeMutablePointer<TQ3Vector2D>) -> UnsafeMutablePointer<TQ3Vector2D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Vector2D(matrix3x3.pointee.q3.transform(vector: vector2D.pointee.q3)), in: result)
}

@c @implementation
public func Q3Vector3D_Transform(_ vector3D: UnsafePointer<TQ3Vector3D>, _ matrix4x4: UnsafePointer<TQ3Matrix4x4>, _ result: UnsafeMutablePointer<TQ3Vector3D>) -> UnsafeMutablePointer<TQ3Vector3D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Vector3D(matrix4x4.pointee.q3.transform(vector: vector3D.pointee.q3)), in: result)
}

@c @implementation
public func Q3Point2D_Transform(_ point2D: UnsafePointer<TQ3Point2D>, _ matrix3x3: UnsafePointer<TQ3Matrix3x3>, _ result: UnsafeMutablePointer<TQ3Point2D>) -> UnsafeMutablePointer<TQ3Point2D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Point2D(matrix3x3.pointee.q3.transform(point2D.pointee.q3)), in: result)
}

@c @implementation
public func Q3Param2D_Transform(_ param2D: UnsafePointer<TQ3Param2D>, _ matrix3x3: UnsafePointer<TQ3Matrix3x3>, _ result: UnsafeMutablePointer<TQ3Param2D>) -> UnsafeMutablePointer<TQ3Param2D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Param2D(matrix3x3.pointee.q3.transform(param2D.pointee.q3)), in: result)
}

@c @implementation
public func Q3Point3D_Transform(_ point3D: UnsafePointer<TQ3Point3D>, _ matrix4x4: UnsafePointer<TQ3Matrix4x4>, _ result: UnsafeMutablePointer<TQ3Point3D>) -> UnsafeMutablePointer<TQ3Point3D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Point3D(matrix4x4.pointee.q3.transform(point3D.pointee.q3)), in: result)
}

@c @implementation
public func Q3RationalPoint4D_Transform(_ rationalPoint4D: UnsafePointer<TQ3RationalPoint4D>, _ matrix4x4: UnsafePointer<TQ3Matrix4x4>, _ result: UnsafeMutablePointer<TQ3RationalPoint4D>) -> UnsafeMutablePointer<TQ3RationalPoint4D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3RationalPoint4D(matrix4x4.pointee.q3.transform(rational: rationalPoint4D.pointee.q3)), in: result)
}

/// Transforms `count` values `inStride` bytes apart into values `outStride` bytes apart.
private func transformArray<In, Out>(_ input: UnsafePointer<In>?, _ output: UnsafeMutablePointer<Out>?, _ count: TQ3Uns32,
                                     _ inStride: TQ3Uns32, _ outStride: TQ3Uns32, _ body: (In) -> Out) -> TQ3Status {
    guard count > 0 else { return kQ3Success }
    guard let input, let output else {
        Q3ErrorManager.post(.nullParameter)
        return kQ3Failure
    }
    for (i, value) in elements(input, count: count, stride: inStride).enumerated() {
        UnsafeMutableRawPointer(output).storeBytes(of: body(value), toByteOffset: i * Int(outStride), as: Out.self)
    }
    return kQ3Success
}

@c @implementation
public func Q3Point3D_To3DTransformArray(_ inPoints3D: UnsafePointer<TQ3Point3D>?, _ matrix4x4: UnsafePointer<TQ3Matrix4x4>, _ outPoints3D: UnsafeMutablePointer<TQ3Point3D>?, _ numPoints: TQ3Uns32, _ inStructSize: TQ3Uns32, _ outStructSize: TQ3Uns32) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    let m = matrix4x4.pointee.q3
    return transformArray(inPoints3D, outPoints3D, numPoints, inStructSize, outStructSize) { TQ3Point3D(m.transform($0.q3)) }
}

@c @implementation
public func Q3Point3D_To4DTransformArray(_ inPoints3D: UnsafePointer<TQ3Point3D>, _ matrix4x4: UnsafePointer<TQ3Matrix4x4>, _ outRationalPoints4D: UnsafeMutablePointer<TQ3RationalPoint4D>, _ numPoints: TQ3Uns32, _ inStructSize: TQ3Uns32, _ outStructSize: TQ3Uns32) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    let m = matrix4x4.pointee.q3
    return transformArray(inPoints3D, outRationalPoints4D, numPoints, inStructSize, outStructSize) {
        TQ3RationalPoint4D(m.transform(rational: SIMD4($0.q3, 1)))
    }
}

@c @implementation
public func Q3RationalPoint4D_To4DTransformArray(_ inRationalPoints4D: UnsafePointer<TQ3RationalPoint4D>, _ matrix4x4: UnsafePointer<TQ3Matrix4x4>, _ outRationalPoints4D: UnsafeMutablePointer<TQ3RationalPoint4D>, _ numPoints: TQ3Uns32, _ inStructSize: TQ3Uns32, _ outStructSize: TQ3Uns32) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    let m = matrix4x4.pointee.q3
    return transformArray(inRationalPoints4D, outRationalPoints4D, numPoints, inStructSize, outStructSize) {
        TQ3RationalPoint4D(m.transform(rational: $0.q3))
    }
}

// MARK: - Making matrices

@c @implementation
public func Q3Matrix3x3_SetIdentity(_ matrix3x3: UnsafeMutablePointer<TQ3Matrix3x3>) -> UnsafeMutablePointer<TQ3Matrix3x3> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Matrix3x3(.identity), in: matrix3x3)
}

@c @implementation
public func Q3Matrix4x4_SetIdentity(_ matrix4x4: UnsafeMutablePointer<TQ3Matrix4x4>) -> UnsafeMutablePointer<TQ3Matrix4x4> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Matrix4x4(.identity), in: matrix4x4)
}

@c @implementation
public func Q3Matrix3x3_SetTranslate(_ matrix3x3: UnsafeMutablePointer<TQ3Matrix3x3>, _ xTrans: Float, _ yTrans: Float) -> UnsafeMutablePointer<TQ3Matrix3x3> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Matrix3x3(.translation(Q3Point2D(xTrans, yTrans))), in: matrix3x3)
}

@c @implementation
public func Q3Matrix4x4_SetTranslate(_ matrix4x4: UnsafeMutablePointer<TQ3Matrix4x4>, _ xTrans: Float, _ yTrans: Float, _ zTrans: Float) -> UnsafeMutablePointer<TQ3Matrix4x4> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Matrix4x4(.translation(Q3Vector3D(xTrans, yTrans, zTrans))), in: matrix4x4)
}

@c @implementation
public func Q3Matrix3x3_SetScale(_ matrix3x3: UnsafeMutablePointer<TQ3Matrix3x3>, _ xScale: Float, _ yScale: Float) -> UnsafeMutablePointer<TQ3Matrix3x3> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Matrix3x3(.scale(Q3Point2D(xScale, yScale))), in: matrix3x3)
}

@c @implementation
public func Q3Matrix4x4_SetScale(_ matrix4x4: UnsafeMutablePointer<TQ3Matrix4x4>, _ xScale: Float, _ yScale: Float, _ zScale: Float) -> UnsafeMutablePointer<TQ3Matrix4x4> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Matrix4x4(.scale(Q3Vector3D(xScale, yScale, zScale))), in: matrix4x4)
}

@c @implementation
public func Q3Matrix4x4_SetRotate_X(_ matrix4x4: UnsafeMutablePointer<TQ3Matrix4x4>, _ angle: Float) -> UnsafeMutablePointer<TQ3Matrix4x4> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Matrix4x4(.rotation(.x, angle: angle)), in: matrix4x4)
}

@c @implementation
public func Q3Matrix4x4_SetRotate_Y(_ matrix4x4: UnsafeMutablePointer<TQ3Matrix4x4>, _ angle: Float) -> UnsafeMutablePointer<TQ3Matrix4x4> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Matrix4x4(.rotation(.y, angle: angle)), in: matrix4x4)
}

@c @implementation
public func Q3Matrix4x4_SetRotate_Z(_ matrix4x4: UnsafeMutablePointer<TQ3Matrix4x4>, _ angle: Float) -> UnsafeMutablePointer<TQ3Matrix4x4> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Matrix4x4(.rotation(.z, angle: angle)), in: matrix4x4)
}

@c @implementation
public func Q3Matrix4x4_SetRotate_XYZ(_ matrix4x4: UnsafeMutablePointer<TQ3Matrix4x4>, _ xAngle: Float, _ yAngle: Float, _ zAngle: Float) -> UnsafeMutablePointer<TQ3Matrix4x4> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Matrix4x4(.rotation(x: xAngle, y: yAngle, z: zAngle)), in: matrix4x4)
}

@c @implementation
public func Q3Matrix3x3_SetRotateAboutPoint(_ matrix3x3: UnsafeMutablePointer<TQ3Matrix3x3>, _ origin: UnsafePointer<TQ3Point2D>, _ angle: Float) -> UnsafeMutablePointer<TQ3Matrix3x3> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Matrix3x3(.rotation(about: origin.pointee.q3, angle: angle)), in: matrix3x3)
}

@c @implementation
public func Q3Matrix4x4_SetRotateAboutPoint(_ matrix4x4: UnsafeMutablePointer<TQ3Matrix4x4>, _ origin: UnsafePointer<TQ3Point3D>, _ xAngle: Float, _ yAngle: Float, _ zAngle: Float) -> UnsafeMutablePointer<TQ3Matrix4x4> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Matrix4x4(.rotation(about: origin.pointee.q3, x: xAngle, y: yAngle, z: zAngle)), in: matrix4x4)
}

@c @implementation
public func Q3Matrix4x4_SetRotateAboutAxis(_ matrix4x4: UnsafeMutablePointer<TQ3Matrix4x4>, _ origin: UnsafePointer<TQ3Point3D>, _ axis: UnsafePointer<TQ3Vector3D>, _ angle: Float) -> UnsafeMutablePointer<TQ3Matrix4x4> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Matrix4x4(.rotation(origin: origin.pointee.q3, axis: axis.pointee.q3, angle: angle)), in: matrix4x4)
}

@c @implementation
public func Q3Matrix4x4_SetRotateVectorToVector(_ matrix4x4: UnsafeMutablePointer<TQ3Matrix4x4>, _ v1: UnsafePointer<TQ3Vector3D>, _ v2: UnsafePointer<TQ3Vector3D>) -> UnsafeMutablePointer<TQ3Matrix4x4> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Matrix4x4(.rotation(from: v1.pointee.q3, to: v2.pointee.q3)), in: matrix4x4)
}

@c @implementation
public func Q3Matrix4x4_SetQuaternion(_ matrix4x4: UnsafeMutablePointer<TQ3Matrix4x4>, _ quaternion: UnsafePointer<TQ3Quaternion>) -> UnsafeMutablePointer<TQ3Matrix4x4> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Matrix4x4(.rotation(quaternion.pointee.q3)), in: matrix4x4)
}

// MARK: - Matrix operations

@c @implementation
public func Q3Matrix3x3_Copy(_ matrix3x3: UnsafePointer<TQ3Matrix3x3>, _ result: UnsafeMutablePointer<TQ3Matrix3x3>) -> UnsafeMutablePointer<TQ3Matrix3x3> {
    Q3ErrorManager.bottleneck()
    return store(matrix3x3.pointee, in: result)
}

@c @implementation
public func Q3Matrix4x4_Copy(_ matrix4x4: UnsafePointer<TQ3Matrix4x4>, _ result: UnsafeMutablePointer<TQ3Matrix4x4>) -> UnsafeMutablePointer<TQ3Matrix4x4> {
    Q3ErrorManager.bottleneck()
    return store(matrix4x4.pointee, in: result)
}

@c @implementation
public func Q3Matrix3x3_Transpose(_ matrix3x3: UnsafePointer<TQ3Matrix3x3>, _ result: UnsafeMutablePointer<TQ3Matrix3x3>) -> UnsafeMutablePointer<TQ3Matrix3x3> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Matrix3x3(matrix3x3.pointee.q3.transpose), in: result)
}

@c @implementation
public func Q3Matrix4x4_Transpose(_ matrix4x4: UnsafePointer<TQ3Matrix4x4>, _ result: UnsafeMutablePointer<TQ3Matrix4x4>) -> UnsafeMutablePointer<TQ3Matrix4x4> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Matrix4x4(matrix4x4.pointee.q3.transpose), in: result)
}

@c @implementation
public func Q3Matrix3x3_Determinant(_ matrix3x3: UnsafePointer<TQ3Matrix3x3>) -> Float {
    Q3ErrorManager.bottleneck()
    return matrix3x3.pointee.q3.determinant
}

@c @implementation
public func Q3Matrix4x4_Determinant(_ matrix4x4: UnsafePointer<TQ3Matrix4x4>) -> Float {
    Q3ErrorManager.bottleneck()
    return matrix4x4.pointee.q3.determinant
}

@c @implementation
public func Q3Matrix3x3_Adjoint(_ matrix3x3: UnsafePointer<TQ3Matrix3x3>, _ result: UnsafeMutablePointer<TQ3Matrix3x3>) -> UnsafeMutablePointer<TQ3Matrix3x3> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Matrix3x3(matrix3x3.pointee.q3.adjugate), in: result)
}

/// A singular matrix posts `kQ3WarningNonInvertibleMatrix`, as QuickDraw 3D 1.6 does where Quesa posts the error,
/// and is copied unchanged.
@c @implementation
public func Q3Matrix3x3_Invert(_ matrix3x3: UnsafePointer<TQ3Matrix3x3>, _ result: UnsafeMutablePointer<TQ3Matrix3x3>) -> UnsafeMutablePointer<TQ3Matrix3x3> {
    Q3ErrorManager.bottleneck()
    let m = matrix3x3.pointee
    guard let inverse = m.q3.inverse else {
        Q3ErrorManager.post(Q3Warning.nonInvertibleMatrix)
        return store(m, in: result)
    }
    return store(TQ3Matrix3x3(inverse), in: result)
}

/// A singular matrix posts `kQ3WarningNonInvertibleMatrix`, as QuickDraw 3D 1.6 does where Quesa posts the error,
/// and is copied unchanged.
@c @implementation
public func Q3Matrix4x4_Invert(_ matrix4x4: UnsafePointer<TQ3Matrix4x4>, _ result: UnsafeMutablePointer<TQ3Matrix4x4>) -> UnsafeMutablePointer<TQ3Matrix4x4> {
    Q3ErrorManager.bottleneck()
    let m = matrix4x4.pointee
    guard let inverse = m.q3.inverse else {
        Q3ErrorManager.post(Q3Warning.nonInvertibleMatrix)
        return store(m, in: result)
    }
    return store(TQ3Matrix4x4(inverse), in: result)
}

@c @implementation
public func Q3Matrix3x3_Multiply(_ m1: UnsafePointer<TQ3Matrix3x3>, _ m2: UnsafePointer<TQ3Matrix3x3>, _ result: UnsafeMutablePointer<TQ3Matrix3x3>) -> UnsafeMutablePointer<TQ3Matrix3x3> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Matrix3x3(m1.pointee.q3 * m2.pointee.q3), in: result)
}

@c @implementation
public func Q3Matrix4x4_Multiply(_ m1: UnsafePointer<TQ3Matrix4x4>, _ m2: UnsafePointer<TQ3Matrix4x4>, _ result: UnsafeMutablePointer<TQ3Matrix4x4>) -> UnsafeMutablePointer<TQ3Matrix4x4> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Matrix4x4(m1.pointee.q3 * m2.pointee.q3), in: result)
}

// MARK: - Quaternions

@c @implementation
public func Q3Quaternion_Set(_ quaternion: UnsafeMutablePointer<TQ3Quaternion>, _ w: Float, _ x: Float, _ y: Float, _ z: Float) -> UnsafeMutablePointer<TQ3Quaternion> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Quaternion(w: w, x: x, y: y, z: z), in: quaternion)
}

@c @implementation
public func Q3Quaternion_SetIdentity(_ quaternion: UnsafeMutablePointer<TQ3Quaternion>) -> UnsafeMutablePointer<TQ3Quaternion> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Quaternion(.identity), in: quaternion)
}

@c @implementation
public func Q3Quaternion_SetRotate_X(_ quaternion: UnsafeMutablePointer<TQ3Quaternion>, _ angle: Float) -> UnsafeMutablePointer<TQ3Quaternion> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Quaternion(Q3Quaternion(axis: Q3Vector3D(1, 0, 0), angle: angle)), in: quaternion)
}

@c @implementation
public func Q3Quaternion_SetRotate_Y(_ quaternion: UnsafeMutablePointer<TQ3Quaternion>, _ angle: Float) -> UnsafeMutablePointer<TQ3Quaternion> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Quaternion(Q3Quaternion(axis: Q3Vector3D(0, 1, 0), angle: angle)), in: quaternion)
}

@c @implementation
public func Q3Quaternion_SetRotate_Z(_ quaternion: UnsafeMutablePointer<TQ3Quaternion>, _ angle: Float) -> UnsafeMutablePointer<TQ3Quaternion> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Quaternion(Q3Quaternion(axis: Q3Vector3D(0, 0, 1), angle: angle)), in: quaternion)
}

@c @implementation
public func Q3Quaternion_SetRotate_XYZ(_ quaternion: UnsafeMutablePointer<TQ3Quaternion>, _ xAngle: Float, _ yAngle: Float, _ zAngle: Float) -> UnsafeMutablePointer<TQ3Quaternion> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Quaternion(Q3Quaternion(x: xAngle, y: yAngle, z: zAngle)), in: quaternion)
}

/// Apple's other name for `Q3Quaternion_SetRotate_X`.
@c @implementation
public func Q3Quaternion_SetRotateX(_ quaternion: UnsafeMutablePointer<TQ3Quaternion>, _ angle: Float) -> UnsafeMutablePointer<TQ3Quaternion> {
    Q3Quaternion_SetRotate_X(quaternion, angle)
}

/// Apple's other name for `Q3Quaternion_SetRotate_Y`.
@c @implementation
public func Q3Quaternion_SetRotateY(_ quaternion: UnsafeMutablePointer<TQ3Quaternion>, _ angle: Float) -> UnsafeMutablePointer<TQ3Quaternion> {
    Q3Quaternion_SetRotate_Y(quaternion, angle)
}

/// Apple's other name for `Q3Quaternion_SetRotate_Z`.
@c @implementation
public func Q3Quaternion_SetRotateZ(_ quaternion: UnsafeMutablePointer<TQ3Quaternion>, _ angle: Float) -> UnsafeMutablePointer<TQ3Quaternion> {
    Q3Quaternion_SetRotate_Z(quaternion, angle)
}

/// Apple's other name for `Q3Quaternion_SetRotate_XYZ`.
@c @implementation
public func Q3Quaternion_SetRotateXYZ(_ quaternion: UnsafeMutablePointer<TQ3Quaternion>, _ xAngle: Float, _ yAngle: Float, _ zAngle: Float) -> UnsafeMutablePointer<TQ3Quaternion> {
    Q3Quaternion_SetRotate_XYZ(quaternion, xAngle, yAngle, zAngle)
}

@c @implementation
public func Q3Quaternion_SetRotateAboutAxis(_ quaternion: UnsafeMutablePointer<TQ3Quaternion>, _ axis: UnsafePointer<TQ3Vector3D>, _ angle: Float) -> UnsafeMutablePointer<TQ3Quaternion> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Quaternion(Q3Quaternion(axis: axis.pointee.q3, angle: angle)), in: quaternion)
}

@c @implementation
public func Q3Quaternion_SetRotateVectorToVector(_ quaternion: UnsafeMutablePointer<TQ3Quaternion>, _ v1: UnsafePointer<TQ3Vector3D>, _ v2: UnsafePointer<TQ3Vector3D>) -> UnsafeMutablePointer<TQ3Quaternion> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Quaternion(Q3Quaternion(from: v1.pointee.q3, to: v2.pointee.q3)), in: quaternion)
}

@c @implementation
public func Q3Quaternion_SetMatrix(_ quaternion: UnsafeMutablePointer<TQ3Quaternion>, _ matrix4x4: UnsafePointer<TQ3Matrix4x4>) -> UnsafeMutablePointer<TQ3Quaternion> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Quaternion(Q3Quaternion(matrix: matrix4x4.pointee.q3)), in: quaternion)
}

@c @implementation
public func Q3Quaternion_Copy(_ quaternion: UnsafePointer<TQ3Quaternion>, _ result: UnsafeMutablePointer<TQ3Quaternion>) -> UnsafeMutablePointer<TQ3Quaternion> {
    Q3ErrorManager.bottleneck()
    return store(quaternion.pointee, in: result)
}

@c @implementation
public func Q3Quaternion_IsIdentity(_ quaternion: UnsafePointer<TQ3Quaternion>) -> TQ3Boolean {
    Q3ErrorManager.bottleneck()
    return TQ3Boolean(quaternion.pointee.q3.isIdentity)
}

@c @implementation
public func Q3Quaternion_Dot(_ q1: UnsafePointer<TQ3Quaternion>, _ q2: UnsafePointer<TQ3Quaternion>) -> Float {
    Q3ErrorManager.bottleneck()
    return q1.pointee.q3.dot(q2.pointee.q3)
}

@c @implementation
public func Q3Quaternion_Normalize(_ quaternion: UnsafePointer<TQ3Quaternion>, _ result: UnsafeMutablePointer<TQ3Quaternion>) -> UnsafeMutablePointer<TQ3Quaternion> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Quaternion(quaternion.pointee.q3.normalized), in: result)
}

@c @implementation
public func Q3Quaternion_Invert(_ quaternion: UnsafePointer<TQ3Quaternion>, _ result: UnsafeMutablePointer<TQ3Quaternion>) -> UnsafeMutablePointer<TQ3Quaternion> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Quaternion(quaternion.pointee.q3.inverse), in: result)
}

@c @implementation
public func Q3Quaternion_Multiply(_ q1: UnsafePointer<TQ3Quaternion>, _ q2: UnsafePointer<TQ3Quaternion>, _ result: UnsafeMutablePointer<TQ3Quaternion>) -> UnsafeMutablePointer<TQ3Quaternion> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Quaternion(q1.pointee.q3 * q2.pointee.q3), in: result)
}

@c @implementation
public func Q3Quaternion_MatchReflection(_ q1: UnsafePointer<TQ3Quaternion>, _ q2: UnsafePointer<TQ3Quaternion>, _ result: UnsafeMutablePointer<TQ3Quaternion>) -> UnsafeMutablePointer<TQ3Quaternion> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Quaternion(q1.pointee.q3.matchingReflection(of: q2.pointee.q3)), in: result)
}

@c @implementation
public func Q3Quaternion_InterpolateFast(_ q1: UnsafePointer<TQ3Quaternion>, _ q2: UnsafePointer<TQ3Quaternion>, _ t: Float, _ result: UnsafeMutablePointer<TQ3Quaternion>) -> UnsafeMutablePointer<TQ3Quaternion> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Quaternion(q1.pointee.q3.interpolatedFast(to: q2.pointee.q3, t)), in: result)
}

@c @implementation
public func Q3Quaternion_InterpolateLinear(_ q1: UnsafePointer<TQ3Quaternion>, _ q2: UnsafePointer<TQ3Quaternion>, _ t: Float, _ result: UnsafeMutablePointer<TQ3Quaternion>) -> UnsafeMutablePointer<TQ3Quaternion> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Quaternion(q1.pointee.q3.interpolatedLinear(to: q2.pointee.q3, t)), in: result)
}

@c @implementation
public func Q3Vector3D_TransformQuaternion(_ vector3D: UnsafePointer<TQ3Vector3D>, _ quaternion: UnsafePointer<TQ3Quaternion>, _ result: UnsafeMutablePointer<TQ3Vector3D>) -> UnsafeMutablePointer<TQ3Vector3D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Vector3D(quaternion.pointee.q3.transform(vector3D.pointee.q3)), in: result)
}

@c @implementation
public func Q3Point3D_TransformQuaternion(_ point3D: UnsafePointer<TQ3Point3D>, _ quaternion: UnsafePointer<TQ3Quaternion>, _ result: UnsafeMutablePointer<TQ3Point3D>) -> UnsafeMutablePointer<TQ3Point3D> {
    Q3ErrorManager.bottleneck()
    return store(TQ3Point3D(quaternion.pointee.q3.transform(point3D.pointee.q3)), in: result)
}

// MARK: - Bounding boxes

@c @implementation
public func Q3BoundingBox_Set(_ bBox: UnsafeMutablePointer<TQ3BoundingBox>, _ min: UnsafePointer<TQ3Point3D>, _ max: UnsafePointer<TQ3Point3D>, _ isEmpty: TQ3Boolean) -> UnsafeMutablePointer<TQ3BoundingBox> {
    Q3ErrorManager.bottleneck()
    return store(TQ3BoundingBox(min: min.pointee, max: max.pointee, isEmpty: isEmpty), in: bBox)
}

@c @implementation
public func Q3BoundingBox_SetFromPoints3D(_ bBox: UnsafeMutablePointer<TQ3BoundingBox>, _ points3D: UnsafePointer<TQ3Point3D>?, _ numPoints: TQ3Uns32, _ structSize: TQ3Uns32) -> UnsafeMutablePointer<TQ3BoundingBox> {
    Q3ErrorManager.bottleneck()
    let points = elements(points3D, count: numPoints, stride: structSize).map(\.q3)
    return store(TQ3BoundingBox(Q3BoundingBox(points: points)), in: bBox)
}

@c @implementation
public func Q3BoundingBox_SetFromRationalPoints4D(_ bBox: UnsafeMutablePointer<TQ3BoundingBox>, _ rationalPoints4D: UnsafePointer<TQ3RationalPoint4D>, _ numPoints: TQ3Uns32, _ structSize: TQ3Uns32) -> UnsafeMutablePointer<TQ3BoundingBox> {
    Q3ErrorManager.bottleneck()
    let points = elements(rationalPoints4D, count: numPoints, stride: structSize).map { Q3Math.point($0.q3) }
    return store(TQ3BoundingBox(Q3BoundingBox(points: points)), in: bBox)
}

@c @implementation
public func Q3BoundingBox_Copy(_ bBox: UnsafePointer<TQ3BoundingBox>, _ result: UnsafeMutablePointer<TQ3BoundingBox>) -> UnsafeMutablePointer<TQ3BoundingBox> {
    Q3ErrorManager.bottleneck()
    return store(bBox.pointee, in: result)
}

@c @implementation
public func Q3BoundingBox_Union(_ b1: UnsafePointer<TQ3BoundingBox>, _ b2: UnsafePointer<TQ3BoundingBox>, _ result: UnsafeMutablePointer<TQ3BoundingBox>) -> UnsafeMutablePointer<TQ3BoundingBox> {
    Q3ErrorManager.bottleneck()
    var box = b1.pointee.q3
    box.formUnion(b2.pointee.q3)
    return store(TQ3BoundingBox(box.isEmpty ? .empty : box), in: result)
}

@c @implementation
public func Q3BoundingBox_UnionPoint3D(_ bBox: UnsafePointer<TQ3BoundingBox>, _ point3D: UnsafePointer<TQ3Point3D>, _ result: UnsafeMutablePointer<TQ3BoundingBox>) -> UnsafeMutablePointer<TQ3BoundingBox> {
    Q3ErrorManager.bottleneck()
    var box = bBox.pointee.q3
    box.formUnion(point3D.pointee.q3)
    return store(TQ3BoundingBox(box), in: result)
}

@c @implementation
public func Q3BoundingBox_UnionRationalPoint4D(_ bBox: UnsafePointer<TQ3BoundingBox>, _ rationalPoint4D: UnsafePointer<TQ3RationalPoint4D>, _ result: UnsafeMutablePointer<TQ3BoundingBox>) -> UnsafeMutablePointer<TQ3BoundingBox> {
    Q3ErrorManager.bottleneck()
    var box = bBox.pointee.q3
    box.formUnion(Q3Math.point(rationalPoint4D.pointee.q3))
    return store(TQ3BoundingBox(box), in: result)
}

// MARK: - Bounding spheres

@c @implementation
public func Q3BoundingSphere_Set(_ bSphere: UnsafeMutablePointer<TQ3BoundingSphere>, _ origin: UnsafePointer<TQ3Point3D>, _ radius: Float, _ isEmpty: TQ3Boolean) -> UnsafeMutablePointer<TQ3BoundingSphere> {
    Q3ErrorManager.bottleneck()
    return store(TQ3BoundingSphere(origin: origin.pointee, radius: radius, isEmpty: isEmpty), in: bSphere)
}

@c @implementation
public func Q3BoundingSphere_SetFromPoints3D(_ bSphere: UnsafeMutablePointer<TQ3BoundingSphere>, _ points3D: UnsafePointer<TQ3Point3D>, _ numPoints: TQ3Uns32, _ structSize: TQ3Uns32) -> UnsafeMutablePointer<TQ3BoundingSphere> {
    Q3ErrorManager.bottleneck()
    let points = elements(points3D, count: numPoints, stride: structSize).map(\.q3)
    return store(TQ3BoundingSphere(Q3BoundingSphere(points: points)), in: bSphere)
}

/// Of the points x, y and z over w, found as `Q3BoundingSphere_SetFromPoints3D` finds it, as QuickDraw 3D 1.6 does;
/// Quesa grows it point by point.
@c @implementation
public func Q3BoundingSphere_SetFromRationalPoints4D(_ bSphere: UnsafeMutablePointer<TQ3BoundingSphere>, _ rationalPoints4D: UnsafePointer<TQ3RationalPoint4D>, _ numPoints: TQ3Uns32, _ structSize: TQ3Uns32) -> UnsafeMutablePointer<TQ3BoundingSphere> {
    Q3ErrorManager.bottleneck()
    let points = elements(rationalPoints4D, count: numPoints, stride: structSize).map { Q3Math.point($0.q3) }
    return store(TQ3BoundingSphere(Q3BoundingSphere(points: points)), in: bSphere)
}

@c @implementation
public func Q3BoundingSphere_Copy(_ bSphere: UnsafePointer<TQ3BoundingSphere>, _ result: UnsafeMutablePointer<TQ3BoundingSphere>) -> UnsafeMutablePointer<TQ3BoundingSphere> {
    Q3ErrorManager.bottleneck()
    return store(bSphere.pointee, in: result)
}

@c @implementation
public func Q3BoundingSphere_Union(_ s1: UnsafePointer<TQ3BoundingSphere>, _ s2: UnsafePointer<TQ3BoundingSphere>, _ result: UnsafeMutablePointer<TQ3BoundingSphere>) -> UnsafeMutablePointer<TQ3BoundingSphere> {
    Q3ErrorManager.bottleneck()
    var sphere = s1.pointee.q3
    sphere.formUnion(s2.pointee.q3)
    return store(TQ3BoundingSphere(sphere.isEmpty ? .empty : sphere), in: result)
}

@c @implementation
public func Q3BoundingSphere_UnionPoint3D(_ bSphere: UnsafePointer<TQ3BoundingSphere>, _ point3D: UnsafePointer<TQ3Point3D>, _ result: UnsafeMutablePointer<TQ3BoundingSphere>) -> UnsafeMutablePointer<TQ3BoundingSphere> {
    Q3ErrorManager.bottleneck()
    var sphere = bSphere.pointee.q3
    sphere.formUnion(point3D.pointee.q3)
    return store(TQ3BoundingSphere(sphere), in: result)
}

@c @implementation
public func Q3BoundingSphere_UnionRationalPoint4D(_ bSphere: UnsafePointer<TQ3BoundingSphere>, _ rationalPoint4D: UnsafePointer<TQ3RationalPoint4D>, _ result: UnsafeMutablePointer<TQ3BoundingSphere>) -> UnsafeMutablePointer<TQ3BoundingSphere> {
    Q3ErrorManager.bottleneck()
    var sphere = bSphere.pointee.q3
    sphere.formUnion(Q3Math.point(rationalPoint4D.pointee.q3))
    return store(TQ3BoundingSphere(sphere), in: result)
}
