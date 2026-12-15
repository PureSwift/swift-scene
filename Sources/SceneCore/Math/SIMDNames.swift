#if !canImport(simd)

// Apple's simd names, where there is no simd module: SceneKit's and RealityKit's APIs and the code written against
// them use them. The vector types are Swift's own SIMD types, as on Apple platforms; quaternions and matrices are
// SceneCore's.

public typealias simd_float2 = SIMD2<Float>
public typealias simd_float3 = SIMD3<Float>
public typealias simd_float4 = SIMD4<Float>
public typealias simd_double2 = SIMD2<Double>
public typealias simd_double3 = SIMD3<Double>
public typealias simd_double4 = SIMD4<Double>
public typealias simd_int2 = SIMD2<Int32>
public typealias simd_int3 = SIMD3<Int32>
public typealias simd_int4 = SIMD4<Int32>

/// A rotation, as `simd_quatf`: `init(angle:axis:)`, `init(from:to:)`, `act(_:)`, `*`, `angle`, `axis`, `real`,
/// `imag`, `vector`, `normalized`, `inverse` and `conjugate` have simd's meanings.
public typealias simd_quatf = Quaternion

/// A 4×4 matrix of columns, as `simd_float4x4`. Unlike simd's, `inverse` is optional: nil for a singular matrix.
public typealias simd_float4x4 = Matrix4x4

/// Three columns of three, as `simd_float3x3`.
public struct simd_float3x3: Equatable, Sendable {
    public var columns: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)

    public init(columns: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)) {
        self.columns = columns
    }

    public static func == (lhs: simd_float3x3, rhs: simd_float3x3) -> Bool { lhs.columns == rhs.columns }
}

/// `simd_float4x4`'s shorter name, which RealityKit's API uses.
public typealias float4x4 = Matrix4x4

public let matrix_identity_float4x4 = Matrix4x4.identity

public extension Quaternion {

    /// The rotation part of a transform.
    init(_ matrix: Matrix4x4) {
        self.init(rotationMatrix: matrix)
    }
}

public func simd_dot<V: SIMD>(_ a: V, _ b: V) -> V.Scalar where V.Scalar: FloatingPoint {
    (a * b).sum()
}

public func simd_length_squared<V: SIMD>(_ v: V) -> V.Scalar where V.Scalar: FloatingPoint {
    (v * v).sum()
}

public func simd_length<V: SIMD>(_ v: V) -> V.Scalar where V.Scalar: FloatingPoint {
    simd_length_squared(v).squareRoot()
}

public func simd_distance<V: SIMD>(_ a: V, _ b: V) -> V.Scalar where V.Scalar: FloatingPoint {
    simd_length(a - b)
}

public func simd_distance_squared<V: SIMD>(_ a: V, _ b: V) -> V.Scalar where V.Scalar: FloatingPoint {
    simd_length_squared(a - b)
}

public func simd_normalize<V: SIMD>(_ v: V) -> V where V.Scalar: FloatingPoint {
    v / simd_length(v)
}

public func simd_cross<S: SIMDScalar & FloatingPoint>(_ a: SIMD3<S>, _ b: SIMD3<S>) -> SIMD3<S> {
    SIMD3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
}

public func simd_mix<V: SIMD>(_ a: V, _ b: V, _ t: V) -> V where V.Scalar: FloatingPoint {
    a + (b - a) * t
}

public func simd_clamp<V: SIMD>(_ v: V, _ low: V, _ high: V) -> V where V.Scalar: Comparable {
    v.clamped(lowerBound: low, upperBound: high)
}

public func simd_abs<V: SIMD>(_ v: V) -> V where V.Scalar: FloatingPoint {
    var result = v
    for i in result.indices { result[i] = abs(v[i]) }
    return result
}

public func simd_min<V: SIMD>(_ a: V, _ b: V) -> V where V.Scalar: Comparable {
    pointwiseMin(a, b)
}

public func simd_max<V: SIMD>(_ a: V, _ b: V) -> V where V.Scalar: Comparable {
    pointwiseMax(a, b)
}

public func simd_mul(_ a: Matrix4x4, _ b: Matrix4x4) -> Matrix4x4 {
    a * b
}

public func simd_mul(_ m: Matrix4x4, _ v: SIMD4<Float>) -> SIMD4<Float> {
    m * v
}

/// The inverse, or the matrix itself when it is singular.
public func simd_inverse(_ m: Matrix4x4) -> Matrix4x4 {
    m.inverse ?? m
}

public func simd_transpose(_ m: Matrix4x4) -> Matrix4x4 {
    m.transpose
}

public func simd_mul(_ a: Quaternion, _ b: Quaternion) -> Quaternion {
    a * b
}

public func simd_act(_ q: Quaternion, _ v: SIMD3<Float>) -> SIMD3<Float> {
    q.act(v)
}

public func simd_normalize(_ q: Quaternion) -> Quaternion {
    q.normalized
}

public func simd_inverse(_ q: Quaternion) -> Quaternion {
    q.inverse
}

public func simd_conjugate(_ q: Quaternion) -> Quaternion {
    q.conjugate
}

public func simd_length(_ q: Quaternion) -> Float {
    q.length
}

public func simd_slerp(_ a: Quaternion, _ b: Quaternion, _ t: Float) -> Quaternion {
    Quaternion.slerp(from: a, to: b, t: t)
}

public func simd_angle(_ q: Quaternion) -> Float {
    q.angle
}

public func simd_axis(_ q: Quaternion) -> SIMD3<Float> {
    q.axis
}
#endif
