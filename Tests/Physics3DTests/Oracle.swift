//
//  Oracle.swift
//  Physics3DTests
//
//  Box3D's C library, the oracle the port is checked against: CBox3D for
//  its installed headers, CBox3DInternal for its internal ones and for
//  `b3x_` wrappers of its static inline functions, compiled with
//  floating-point contraction off as Box3D is. A test names Physics3D's
//  functions and types with `Physics3D.` and Box3D's with `CBox3D.` or
//  `CBox3DInternal.`.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D

/// The same bits as another type of the same layout: a Physics3D type and
/// Box3D's C type of the same name. Checked by `LayoutTests`. Strides are
/// compared, not sizes: Swift leaves a struct's tail padding out of its size
/// (`b3BodyDef`, `b3WheelJointDef`) where C counts it.
func reinterpret<A, B>(_ value: A, as _: B.Type = B.self) -> B {
    precondition(MemoryLayout<A>.stride == MemoryLayout<B>.stride, "\(A.self) and \(B.self) differ in stride")
    precondition(MemoryLayout<A>.alignment == MemoryLayout<B>.alignment, "\(A.self) and \(B.self) differ in alignment")
    return withUnsafeTemporaryAllocation(byteCount: MemoryLayout<B>.stride, alignment: MemoryLayout<B>.alignment) { raw in
        raw.initializeMemory(as: UInt8.self, repeating: 0)
        withUnsafeBytes(of: value) { raw.copyMemory(from: $0) }
        return raw.load(as: B.self)
    }
}

#if arch(arm64)

/// A wide float as NEON's `float32x4_t`, which Swift imports as
/// `SIMD4<Float>`: the same lanes, aligned to 16 bytes, not 4.
func toC(_ a: Physics3D.b3FloatW4) -> SIMD4<Float> {
    SIMD4<Float>(a.x, a.y, a.z, a.w)
}

func toC(_ a: Physics3D.b3Vec3W4) -> CBox3DInternal.b3Vec3W4 {
    CBox3DInternal.b3Vec3W4(X: toC(a.X), Y: toC(a.Y), Z: toC(a.Z))
}

func fromC(_ a: SIMD4<Float>) -> Physics3D.b3FloatW4 {
    Physics3D.b3FloatW4(x: a[0], y: a[1], z: a[2], w: a[3])
}

func fromC(_ a: CBox3DInternal.b3Vec3W4) -> Physics3D.b3Vec3W4 {
    Physics3D.b3Vec3W4(X: fromC(a.X), Y: fromC(a.Y), Z: fromC(a.Z))
}

#endif

/// Box3D's C types against Physics3D's.
enum C {

    // MARK: Layouts

    /// Physics3D's types and Box3D's, as (name, Swift size, Swift stride,
    /// C stride, Swift alignment, C alignment). The wide types aren't here:
    /// `b3FloatW4` is four floats aligned to 4, NEON's is aligned to 16.
    static let layouts: [(String, Int, Int, Int, Int, Int)] = [
        row(Physics3D.b3Vec2.self, CBox3D.b3Vec2.self),
        row(Physics3D.b3Vec3.self, CBox3D.b3Vec3.self),
        row(Physics3D.b3CosSin.self, CBox3D.b3CosSin.self),
        row(Physics3D.b3Quat.self, CBox3D.b3Quat.self),
        row(Physics3D.b3Transform.self, CBox3D.b3Transform.self),
        row(Physics3D.b3Matrix3.self, CBox3D.b3Matrix3.self),
        row(Physics3D.b3AABB.self, CBox3D.b3AABB.self),
        row(Physics3D.b3Plane.self, CBox3D.b3Plane.self),
        row(Physics3D.b3SegmentDistanceResult.self, CBox3D.b3SegmentDistanceResult.self),
        row(Physics3D.b3Version.self, CBox3D.b3Version.self),
        row(Physics3D.b3RayCastInput.self, CBox3D.b3RayCastInput.self),
        row(Physics3D.b3ShapeProxy.self, CBox3D.b3ShapeProxy.self),
        row(Physics3D.b3ShapeCastInput.self, CBox3D.b3ShapeCastInput.self),
        row(Physics3D.b3BoxCastInput.self, CBox3D.b3BoxCastInput.self),
        row(Physics3D.b3CastOutput.self, CBox3D.b3CastOutput.self),
        row(Physics3D.b3WorldCastOutput.self, CBox3D.b3WorldCastOutput.self),
        row(Physics3D.b3SimplexCache.self, CBox3D.b3SimplexCache.self),
        row(Physics3D.b3ShapeCastPairInput.self, CBox3D.b3ShapeCastPairInput.self),
        row(Physics3D.b3DistanceInput.self, CBox3D.b3DistanceInput.self),
        row(Physics3D.b3DistanceOutput.self, CBox3D.b3DistanceOutput.self),
        row(Physics3D.b3SimplexVertex.self, CBox3D.b3SimplexVertex.self),
        row(Physics3D.b3Simplex.self, CBox3D.b3Simplex.self),
        row(Physics3D.b3Sweep.self, CBox3D.b3Sweep.self),
        row(Physics3D.b3TOIInput.self, CBox3D.b3TOIInput.self),
        row(Physics3D.b3TOIState.self, CBox3D.b3TOIState.self),
        row(Physics3D.b3TOIOutput.self, CBox3D.b3TOIOutput.self),
        row(Physics3D.b3TreeNode.self, CBox3D.b3TreeNode.self),
        row(Physics3D.b3TreeProxy.self, CBox3D.b3TreeProxy.self),
        row(Physics3D.b3DynamicTree.self, CBox3D.b3DynamicTree.self),
        row(Physics3D.b3TreeStats.self, CBox3D.b3TreeStats.self),
        row(Physics3D.b3PlaneResult.self, CBox3D.b3PlaneResult.self),
        row(Physics3D.b3CollisionPlane.self, CBox3D.b3CollisionPlane.self),
        row(Physics3D.b3PlaneSolverResult.self, CBox3D.b3PlaneSolverResult.self),
        row(Physics3D.b3MassData.self, CBox3D.b3MassData.self),
        row(Physics3D.b3Sphere.self, CBox3D.b3Sphere.self),
        row(Physics3D.b3Capsule.self, CBox3D.b3Capsule.self),
        row(Physics3D.b3HullVertex.self, CBox3D.b3HullVertex.self),
        row(Physics3D.b3HullHalfEdge.self, CBox3D.b3HullHalfEdge.self),
        row(Physics3D.b3HullFace.self, CBox3D.b3HullFace.self),
        row(Physics3D.b3HullData.self, CBox3D.b3HullData.self),
        row(Physics3D.b3BoxHull.self, CBox3D.b3BoxHull.self),
        row(Physics3D.b3ManifoldPoint.self, CBox3D.b3ManifoldPoint.self),
        row(Physics3D.b3Manifold.self, CBox3D.b3Manifold.self),
        row(Physics3D.b3SeparatingFeature.self, CBox3D.b3SeparatingFeature.self),
        row(Physics3D.b3TriangleFeature.self, CBox3D.b3TriangleFeature.self),
        row(Physics3D.b3MeshContactFlags.self, CBox3D.b3MeshContactFlags.self),
        row(Physics3D.b3SATCache.self, CBox3D.b3SATCache.self),
        row(Physics3D.b3FeaturePair.self, CBox3D.b3FeaturePair.self),
        row(Physics3D.b3LocalManifoldPoint.self, CBox3D.b3LocalManifoldPoint.self),
        row(Physics3D.b3LocalManifold.self, CBox3D.b3LocalManifold.self),
        row(Physics3D.b3Point2D.self, CBox3D.b3Point2D.self),
        row(Physics3D.b3Hull2DFlags.self, CBox3D.b3Hull2DFlags.self),
        row(Physics3D.b3Matrix2.self, CBox3DInternal.b3Matrix2.self),
        row(Physics3D.b3Triangle.self, CBox3DInternal.b3Triangle.self),
        row(Physics3D.b3TrianglePoint.self, CBox3DInternal.b3TrianglePoint.self),
        row(Physics3D.b3ShapeExtent.self, CBox3DInternal.b3ShapeExtent.self),
    ] + archLayouts

    /// `b3V32`, which Box3D's simd.h declares only on arm64: SSE2 has its own.
    #if arch(arm64)
    static let archLayouts = [row(Physics3D.b3V32.self, CBox3DInternal.b3V32.self)]
    #else
    static let archLayouts: [(String, Int, Int, Int, Int, Int)] = []
    #endif

    /// Fields whose offsets could differ: after an array, a bool, a byte, a
    /// 16-bit integer or a pointer.
    static let offsets: [(String, Int?, Int?)] = [
        ("b3ShapeProxy.radius", MemoryLayout<Physics3D.b3ShapeProxy>.offset(of: \.radius), MemoryLayout<CBox3D.b3ShapeProxy>.offset(of: \.radius)),
        ("b3ShapeCastInput.translation", MemoryLayout<Physics3D.b3ShapeCastInput>.offset(of: \.translation), MemoryLayout<CBox3D.b3ShapeCastInput>.offset(of: \.translation)),
        ("b3ShapeCastInput.canEncroach", MemoryLayout<Physics3D.b3ShapeCastInput>.offset(of: \.canEncroach), MemoryLayout<CBox3D.b3ShapeCastInput>.offset(of: \.canEncroach)),
        ("b3CastOutput.hit", MemoryLayout<Physics3D.b3CastOutput>.offset(of: \.hit), MemoryLayout<CBox3D.b3CastOutput>.offset(of: \.hit)),
        ("b3SimplexCache.count", MemoryLayout<Physics3D.b3SimplexCache>.offset(of: \.count), MemoryLayout<CBox3D.b3SimplexCache>.offset(of: \.count)),
        ("b3SimplexCache.indexA", MemoryLayout<Physics3D.b3SimplexCache>.offset(of: \.indexA), MemoryLayout<CBox3D.b3SimplexCache>.offset(of: \.indexA)),
        ("b3SimplexCache.indexB", MemoryLayout<Physics3D.b3SimplexCache>.offset(of: \.indexB), MemoryLayout<CBox3D.b3SimplexCache>.offset(of: \.indexB)),
        ("b3ShapeCastPairInput.transform", MemoryLayout<Physics3D.b3ShapeCastPairInput>.offset(of: \.transform), MemoryLayout<CBox3D.b3ShapeCastPairInput>.offset(of: \.transform)),
        ("b3ShapeCastPairInput.canEncroach", MemoryLayout<Physics3D.b3ShapeCastPairInput>.offset(of: \.canEncroach), MemoryLayout<CBox3D.b3ShapeCastPairInput>.offset(of: \.canEncroach)),
        ("b3DistanceInput.transform", MemoryLayout<Physics3D.b3DistanceInput>.offset(of: \.transform), MemoryLayout<CBox3D.b3DistanceInput>.offset(of: \.transform)),
        ("b3DistanceInput.useRadii", MemoryLayout<Physics3D.b3DistanceInput>.offset(of: \.useRadii), MemoryLayout<CBox3D.b3DistanceInput>.offset(of: \.useRadii)),
        ("b3TOIInput.sweepA", MemoryLayout<Physics3D.b3TOIInput>.offset(of: \.sweepA), MemoryLayout<CBox3D.b3TOIInput>.offset(of: \.sweepA)),
        ("b3TOIInput.maxFraction", MemoryLayout<Physics3D.b3TOIInput>.offset(of: \.maxFraction), MemoryLayout<CBox3D.b3TOIInput>.offset(of: \.maxFraction)),
        ("b3TOIOutput.point", MemoryLayout<Physics3D.b3TOIOutput>.offset(of: \.point), MemoryLayout<CBox3D.b3TOIOutput>.offset(of: \.point)),
        ("b3TOIOutput.usedFallback", MemoryLayout<Physics3D.b3TOIOutput>.offset(of: \.usedFallback), MemoryLayout<CBox3D.b3TOIOutput>.offset(of: \.usedFallback)),
        ("b3TreeNode.flagIndex", MemoryLayout<Physics3D.b3TreeNode>.offset(of: \.flagIndex), MemoryLayout<CBox3D.b3TreeNode>.offset(of: \.flagIndex)),
        ("b3TreeProxy.node", MemoryLayout<Physics3D.b3TreeProxy>.offset(of: \.node), MemoryLayout<CBox3D.b3TreeProxy>.offset(of: \.node)),
        ("b3DynamicTree.nodes", MemoryLayout<Physics3D.b3DynamicTree>.offset(of: \.nodes), MemoryLayout<CBox3D.b3DynamicTree>.offset(of: \.nodes)),
        ("b3DynamicTree.nodeEnd", MemoryLayout<Physics3D.b3DynamicTree>.offset(of: \.nodeEnd), MemoryLayout<CBox3D.b3DynamicTree>.offset(of: \.nodeEnd)),
        ("b3DynamicTree.swapNodes", MemoryLayout<Physics3D.b3DynamicTree>.offset(of: \.swapNodes), MemoryLayout<CBox3D.b3DynamicTree>.offset(of: \.swapNodes)),
        ("b3DynamicTree.rebuildCapacity", MemoryLayout<Physics3D.b3DynamicTree>.offset(of: \.rebuildCapacity), MemoryLayout<CBox3D.b3DynamicTree>.offset(of: \.rebuildCapacity)),
        ("b3DynamicTree.dfsOrdered", MemoryLayout<Physics3D.b3DynamicTree>.offset(of: \.dfsOrdered), MemoryLayout<CBox3D.b3DynamicTree>.offset(of: \.dfsOrdered)),
        ("b3CollisionPlane.clipVelocity", MemoryLayout<Physics3D.b3CollisionPlane>.offset(of: \.clipVelocity), MemoryLayout<CBox3D.b3CollisionPlane>.offset(of: \.clipVelocity)),
        ("b3PlaneSolverResult.iterationCount", MemoryLayout<Physics3D.b3PlaneSolverResult>.offset(of: \.iterationCount), MemoryLayout<CBox3D.b3PlaneSolverResult>.offset(of: \.iterationCount)),
        ("b3HullData.aabb", MemoryLayout<Physics3D.b3HullData>.offset(of: \.aabb), MemoryLayout<CBox3D.b3HullData>.offset(of: \.aabb)),
        ("b3HullData.center", MemoryLayout<Physics3D.b3HullData>.offset(of: \.center), MemoryLayout<CBox3D.b3HullData>.offset(of: \.center)),
        ("b3HullData.centralInertia", MemoryLayout<Physics3D.b3HullData>.offset(of: \.centralInertia), MemoryLayout<CBox3D.b3HullData>.offset(of: \.centralInertia)),
        ("b3HullData.vertexCount", MemoryLayout<Physics3D.b3HullData>.offset(of: \.vertexCount), MemoryLayout<CBox3D.b3HullData>.offset(of: \.vertexCount)),
        ("b3HullData.byteCount", MemoryLayout<Physics3D.b3HullData>.offset(of: \.byteCount), MemoryLayout<CBox3D.b3HullData>.offset(of: \.byteCount)),
        ("b3HullData.padding", MemoryLayout<Physics3D.b3HullData>.offset(of: \.padding), MemoryLayout<CBox3D.b3HullData>.offset(of: \.padding)),
        ("b3BoxHull.boxVertices", MemoryLayout<Physics3D.b3BoxHull>.offset(of: \.boxVertices), MemoryLayout<CBox3D.b3BoxHull>.offset(of: \.boxVertices)),
        ("b3BoxHull.boxPoints", MemoryLayout<Physics3D.b3BoxHull>.offset(of: \.boxPoints), MemoryLayout<CBox3D.b3BoxHull>.offset(of: \.boxPoints)),
        ("b3BoxHull.boxEdges", MemoryLayout<Physics3D.b3BoxHull>.offset(of: \.boxEdges), MemoryLayout<CBox3D.b3BoxHull>.offset(of: \.boxEdges)),
        ("b3BoxHull.boxPlanes", MemoryLayout<Physics3D.b3BoxHull>.offset(of: \.boxPlanes), MemoryLayout<CBox3D.b3BoxHull>.offset(of: \.boxPlanes)),
        ("b3BoxHull.boxFaces", MemoryLayout<Physics3D.b3BoxHull>.offset(of: \.boxFaces), MemoryLayout<CBox3D.b3BoxHull>.offset(of: \.boxFaces)),
        ("b3BoxHull.padding", MemoryLayout<Physics3D.b3BoxHull>.offset(of: \.padding), MemoryLayout<CBox3D.b3BoxHull>.offset(of: \.padding)),
        ("b3BoxHull.vx", MemoryLayout<Physics3D.b3BoxHull>.offset(of: \.vx), MemoryLayout<CBox3D.b3BoxHull>.offset(of: \.vx)),
        ("b3BoxHull.nz", MemoryLayout<Physics3D.b3BoxHull>.offset(of: \.nz), MemoryLayout<CBox3D.b3BoxHull>.offset(of: \.nz)),
        ("b3BoxHull.edgeCosines", MemoryLayout<Physics3D.b3BoxHull>.offset(of: \.edgeCosines), MemoryLayout<CBox3D.b3BoxHull>.offset(of: \.edgeCosines)),
        ("b3ManifoldPoint.featureId", MemoryLayout<Physics3D.b3ManifoldPoint>.offset(of: \.featureId), MemoryLayout<CBox3D.b3ManifoldPoint>.offset(of: \.featureId)),
        ("b3ManifoldPoint.triangleIndex", MemoryLayout<Physics3D.b3ManifoldPoint>.offset(of: \.triangleIndex), MemoryLayout<CBox3D.b3ManifoldPoint>.offset(of: \.triangleIndex)),
        ("b3ManifoldPoint.persisted", MemoryLayout<Physics3D.b3ManifoldPoint>.offset(of: \.persisted), MemoryLayout<CBox3D.b3ManifoldPoint>.offset(of: \.persisted)),
        ("b3ManifoldPoint.triangleFeature", MemoryLayout<Physics3D.b3ManifoldPoint>.offset(of: \.triangleFeature), MemoryLayout<CBox3D.b3ManifoldPoint>.offset(of: \.triangleFeature)),
        ("b3ManifoldPoint.meshFlags", MemoryLayout<Physics3D.b3ManifoldPoint>.offset(of: \.meshFlags), MemoryLayout<CBox3D.b3ManifoldPoint>.offset(of: \.meshFlags)),
        ("b3Manifold.normal", MemoryLayout<Physics3D.b3Manifold>.offset(of: \.normal), MemoryLayout<CBox3D.b3Manifold>.offset(of: \.normal)),
        ("b3Manifold.twistImpulse", MemoryLayout<Physics3D.b3Manifold>.offset(of: \.twistImpulse), MemoryLayout<CBox3D.b3Manifold>.offset(of: \.twistImpulse)),
        ("b3Manifold.pointCount", MemoryLayout<Physics3D.b3Manifold>.offset(of: \.pointCount), MemoryLayout<CBox3D.b3Manifold>.offset(of: \.pointCount)),
        ("b3SATCache.type", MemoryLayout<Physics3D.b3SATCache>.offset(of: \.type), MemoryLayout<CBox3D.b3SATCache>.offset(of: \.type)),
        ("b3SATCache.hit", MemoryLayout<Physics3D.b3SATCache>.offset(of: \.hit), MemoryLayout<CBox3D.b3SATCache>.offset(of: \.hit)),
        ("b3LocalManifoldPoint.pair", MemoryLayout<Physics3D.b3LocalManifoldPoint>.offset(of: \.pair), MemoryLayout<CBox3D.b3LocalManifoldPoint>.offset(of: \.pair)),
        ("b3LocalManifoldPoint.triangleIndex", MemoryLayout<Physics3D.b3LocalManifoldPoint>.offset(of: \.triangleIndex), MemoryLayout<CBox3D.b3LocalManifoldPoint>.offset(of: \.triangleIndex)),
        ("b3LocalManifoldPoint.meshFlags", MemoryLayout<Physics3D.b3LocalManifoldPoint>.offset(of: \.meshFlags), MemoryLayout<CBox3D.b3LocalManifoldPoint>.offset(of: \.meshFlags)),
        ("b3LocalManifold.points", MemoryLayout<Physics3D.b3LocalManifold>.offset(of: \.points), MemoryLayout<CBox3D.b3LocalManifold>.offset(of: \.points)),
        ("b3LocalManifold.pointCount", MemoryLayout<Physics3D.b3LocalManifold>.offset(of: \.pointCount), MemoryLayout<CBox3D.b3LocalManifold>.offset(of: \.pointCount)),
        ("b3LocalManifold.feature", MemoryLayout<Physics3D.b3LocalManifold>.offset(of: \.feature), MemoryLayout<CBox3D.b3LocalManifold>.offset(of: \.feature)),
        ("b3Point2D.originalIndex", MemoryLayout<Physics3D.b3Point2D>.offset(of: \.originalIndex), MemoryLayout<CBox3D.b3Point2D>.offset(of: \.originalIndex)),
        ("b3Simplex.count", MemoryLayout<Physics3D.b3Simplex>.offset(of: \.count), MemoryLayout<CBox3D.b3Simplex>.offset(of: \.count)),
        ("b3Triangle.i1", MemoryLayout<Physics3D.b3Triangle>.offset(of: \.i1), MemoryLayout<CBox3DInternal.b3Triangle>.offset(of: \.i1)),
        ("b3TrianglePoint.feature", MemoryLayout<Physics3D.b3TrianglePoint>.offset(of: \.feature), MemoryLayout<CBox3DInternal.b3TrianglePoint>.offset(of: \.feature)),
    ]

    private static func row<S, T>(_ s: S.Type, _ c: T.Type) -> (String, Int, Int, Int, Int, Int) {
        ("\(S.self)", MemoryLayout<S>.size, MemoryLayout<S>.stride, MemoryLayout<T>.stride, MemoryLayout<S>.alignment, MemoryLayout<T>.alignment)
    }
}
