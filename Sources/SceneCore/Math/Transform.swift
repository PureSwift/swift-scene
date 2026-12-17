/// A translation, rotation and scale, applied scale first, then rotation, then translation.
public struct Transform: Hashable, Sendable {

    public var scale: SIMD3<Float>

    public var rotation: Quaternion

    public var translation: SIMD3<Float>

    /// No change.
    public init() {
        self.init(scale: SIMD3(repeating: 1), rotation: .identity, translation: .zero)
    }

    public init(
        scale: SIMD3<Float> = SIMD3(repeating: 1),
        rotation: Quaternion = .identity,
        translation: SIMD3<Float> = .zero
    ) {
        self.scale = scale
        self.rotation = rotation
        self.translation = translation
    }

    public static let identity = Transform()

    /// A matrix as a translation, rotation and scale; the scale is the lengths of the columns, so shear is not kept.
    /// A reflection is kept as a negative scale along all three axes, which with the rotation makes the same matrix.
    ///
    /// As RealityKit does, the rotation of a sheared matrix takes the x axis where the first column points, and the y
    /// axis into the plane of the first two.
    public init(matrix m: Matrix4x4) {
        let (scale, axes) = Self.axes(of: m)
        var x = axes.0, y = axes.1, z = axes.2
        // A column of no length is at right angles to the other two.
        if x == .zero { x = Self.unit(y.cross(z)) }
        y = Self.unit(y - x * x.dot(y))
        if y == .zero { y = Self.unit(z.cross(x)) }
        z = x.cross(y)
        let rotation = z == .zero ? .identity
            : Quaternion(rotationMatrix: Matrix4x4(SIMD4(x, 0), SIMD4(y, 0), SIMD4(z, 0), SIMD4(0, 0, 0, 1)))
        self.init(scale: scale, rotation: rotation, translation: m.translation)
    }

    /// A matrix as a translation, rotation and scale, as `init(matrix:)` but for the rotation of a sheared matrix, which
    /// is drawn from all three columns alike, as SceneKit does.
    public init(averagingAxesOf m: Matrix4x4) {
        let (scale, axes) = Self.axes(of: m)
        var r = Matrix4x4.identity
        if axes.0 != .zero { r.columns.0 = SIMD4(axes.0, 0) }
        if axes.1 != .zero { r.columns.1 = SIMD4(axes.1, 0) }
        if axes.2 != .zero { r.columns.2 = SIMD4(axes.2, 0) }
        self.init(scale: scale, rotation: Quaternion(rotationMatrix: r), translation: m.translation)
    }

    /// The lengths of a matrix's first three columns and which way they point, both negated if it reflects.
    private static func axes(of m: Matrix4x4) -> (SIMD3<Float>, (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)) {
        let x = m.columns.0.xyz, y = m.columns.1.xyz, z = m.columns.2.xyz
        let sign: Float = x.dot(y.cross(z)) < 0 ? -1 : 1
        return (SIMD3(x.length, y.length, z.length) * sign, (unit(x) * sign, unit(y) * sign, unit(z) * sign))
    }

    private static func unit(_ v: SIMD3<Float>) -> SIMD3<Float> {
        let length = v.length
        return length > 0 ? v / length : .zero
    }

    /// The transform as a matrix: T * R * S.
    public var matrix: Matrix4x4 {
        get {
            var m = Matrix4x4(rotation: rotation)
            m.columns.0 *= scale.x
            m.columns.1 *= scale.y
            m.columns.2 *= scale.z
            m.columns.3 = SIMD4(translation, 1)
            return m
        }
        set { self = Transform(matrix: newValue) }
    }
}
