// Conversions between USDKit's matrices and Apple's simd and Spatial types, where those modules exist. As in USDKit,
// a `GfMatrix` row becomes a simd column: the elements keep their order in memory.

#if canImport(simd)
import simd

extension USDValue.Matrix3d {
    public init(_ matrix: simd_double3x3) {
        let (a, b, c) = matrix.columns
        self.init(a.x, a.y, a.z, b.x, b.y, b.z, c.x, c.y, c.z)
    }

    public var matrix: simd_double3x3 {
        simd_double3x3(columns: (SIMD3(_storage[0], _storage[1], _storage[2]),
                                 SIMD3(_storage[3], _storage[4], _storage[5]),
                                 SIMD3(_storage[6], _storage[7], _storage[8])))
    }
}

extension USDValue.Matrix3f {
    public init(_ matrix: simd_float3x3) {
        let (a, b, c) = matrix.columns
        self.init(a.x, a.y, a.z, b.x, b.y, b.z, c.x, c.y, c.z)
    }

    public var matrix: simd_float3x3 {
        simd_float3x3(columns: (SIMD3(_storage[0], _storage[1], _storage[2]),
                                SIMD3(_storage[3], _storage[4], _storage[5]),
                                SIMD3(_storage[6], _storage[7], _storage[8])))
    }
}
#endif

#if canImport(Spatial)
import Spatial

extension USDValue.Matrix4d {
    public init(_ projectiveTransform: ProjectiveTransform3D) {
        self.init(elements: projectiveTransform.matrix)
    }

    @available(macOS 26.0, iOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
    public init(_ projectiveTransform: ProjectiveTransform3DFloat) {
        let matrix = projectiveTransform.matrix
        self.init(elements: simd_double4x4(columns: (SIMD4(matrix.columns.0), SIMD4(matrix.columns.1),
                                                     SIMD4(matrix.columns.2), SIMD4(matrix.columns.3))))
    }

    private init(elements matrix: simd_double4x4) {
        let (a, b, c, d) = matrix.columns
        self.init(a.x, a.y, a.z, a.w, b.x, b.y, b.z, b.w, c.x, c.y, c.z, c.w, d.x, d.y, d.z, d.w)
    }

    public var projectiveTransform: ProjectiveTransform3D {
        ProjectiveTransform3D(simd_double4x4(columns: (SIMD4(_storage[0], _storage[1], _storage[2], _storage[3]),
                                                       SIMD4(_storage[4], _storage[5], _storage[6], _storage[7]),
                                                       SIMD4(_storage[8], _storage[9], _storage[10], _storage[11]),
                                                       SIMD4(_storage[12], _storage[13], _storage[14], _storage[15]))))
    }
}

extension USDValue.Matrix4f {
    @available(macOS 26.0, iOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
    public init(_ projectiveTransform: ProjectiveTransform3DFloat) {
        let (a, b, c, d) = projectiveTransform.matrix.columns
        self.init(a.x, a.y, a.z, a.w, b.x, b.y, b.z, b.w, c.x, c.y, c.z, c.w, d.x, d.y, d.z, d.w)
    }

    @available(macOS 26.0, iOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
    public var projectiveTransform: ProjectiveTransform3DFloat {
        ProjectiveTransform3DFloat(simd_float4x4(columns: (SIMD4(_storage[0], _storage[1], _storage[2], _storage[3]),
                                                           SIMD4(_storage[4], _storage[5], _storage[6], _storage[7]),
                                                           SIMD4(_storage[8], _storage[9], _storage[10], _storage[11]),
                                                           SIMD4(_storage[12], _storage[13], _storage[14], _storage[15]))))
    }
}
#endif
