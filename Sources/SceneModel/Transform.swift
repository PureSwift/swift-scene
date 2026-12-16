import SceneCore

/// A component that places an object relative to its parent over time (`MDLTransformComponent`).
public protocol ModelTransformComponent: ModelComponent {
    /// The local transform, as of the last key.
    var matrix: Matrix4x4 { get set }
    /// Whether the object ignores its parent's transform. Model I/O's global transform doesn't honor it.
    var resetsTransform: Bool { get set }
    /// The first and last key times, 0 without keys.
    var minimumTime: Double { get }
    var maximumTime: Double { get }
    var keyTimes: [Double] { get }
    func localTransform(at time: Double) -> Matrix4x4
    func setLocalTransform(_ transform: Matrix4x4, at time: Double)
    /// Replaces every key with one value for all time.
    func setLocalTransform(_ transform: Matrix4x4)
}

extension ModelTransformComponent {
    /// `object`'s transform from its root's space at `time` (`globalTransformWithObject:atTime:`): the product of
    /// the local transforms from the root down. As in Model I/O, `resetsTransform` doesn't stop it.
    public static func globalTransform(of object: ModelObject, at time: Double) -> Matrix4x4 {
        var result = Matrix4x4.identity
        var current: ModelObject? = object
        while let node = current {
            result = node.localTransform(at: time) * result
            current = node.parent
        }
        return result
    }
}

/// Translation, rotation, shear and scale, each keyed over time (`MDLTransform`).
///
/// The matrix is translation × rotation (about z, then y, then x, of the Euler angles in radians) × shear (the
/// upper triangle: xy, xz, yz) × scale. Each channel is an `AnimatedValue` interpolated linearly, Euler angles
/// included. A value set without a time is Model I/O's one key for all time, at `staticTime`: it shows in
/// `keyTimes` but not in `minimumTime` or `maximumTime`, and the first timed key of a channel replaces it.
public final class ModelTransform: ModelTransformComponent {

    /// The time Model I/O keeps a value set without a time at: the largest double.
    public static let staticTime = Double.greatestFiniteMagnitude

    public private(set) var translationValues: AnimatedValue<SIMD3<Float>>
    public private(set) var rotationValues: AnimatedValue<SIMD3<Float>>
    public private(set) var shearValues: AnimatedValue<SIMD3<Float>>
    public private(set) var scaleValues: AnimatedValue<SIMD3<Float>>
    public var resetsTransform: Bool

    public init() {
        translationValues = AnimatedValue(.zero, at: Self.staticTime)
        rotationValues = AnimatedValue(.zero, at: Self.staticTime)
        shearValues = AnimatedValue(.zero, at: Self.staticTime)
        scaleValues = AnimatedValue(SIMD3(repeating: 1), at: Self.staticTime)
        resetsTransform = false
    }

    /// The parts of `matrix`, for all time.
    public convenience init(matrix: Matrix4x4, resetsTransform: Bool = false) {
        self.init()
        setLocalTransform(matrix)
        self.resetsTransform = resetsTransform
    }

    /// A copy of another transform component's matrix (`initWithTransformComponent:`).
    public convenience init(transformComponent: any ModelTransformComponent, resetsTransform: Bool = false) {
        self.init(matrix: transformComponent.matrix, resetsTransform: resetsTransform)
    }

    // MARK: Channels

    /// The first key's value; setting it replaces every key.
    public var translation: SIMD3<Float> {
        get { translationValues.value(at: -.infinity) }
        set { translationValues = AnimatedValue(newValue, at: Self.staticTime) }
    }

    public var rotation: SIMD3<Float> {
        get { rotationValues.value(at: -.infinity) }
        set { rotationValues = AnimatedValue(newValue, at: Self.staticTime) }
    }

    public var shear: SIMD3<Float> {
        get { shearValues.value(at: -.infinity) }
        set { shearValues = AnimatedValue(newValue, at: Self.staticTime) }
    }

    public var scale: SIMD3<Float> {
        get { scaleValues.value(at: -.infinity) }
        set { scaleValues = AnimatedValue(newValue, at: Self.staticTime) }
    }

    public func translation(at time: Double) -> SIMD3<Float> { translationValues.value(at: time) }
    public func rotation(at time: Double) -> SIMD3<Float> { rotationValues.value(at: time) }
    public func shear(at time: Double) -> SIMD3<Float> { shearValues.value(at: time) }
    public func scale(at time: Double) -> SIMD3<Float> { scaleValues.value(at: time) }

    public func setTranslation(_ value: SIMD3<Float>, at time: Double) { Self.key(&translationValues, value, time) }
    public func setRotation(_ value: SIMD3<Float>, at time: Double) { Self.key(&rotationValues, value, time) }
    public func setShear(_ value: SIMD3<Float>, at time: Double) { Self.key(&shearValues, value, time) }
    public func setScale(_ value: SIMD3<Float>, at time: Double) { Self.key(&scaleValues, value, time) }

    static func key(_ channel: inout AnimatedValue<SIMD3<Float>>, _ value: SIMD3<Float>, _ time: Double) {
        if channel.times == [staticTime], time != staticTime { channel.clear() }
        channel.set(value, at: time)
    }

    /// Identity for all time.
    public func setIdentity() {
        translation = .zero
        rotation = .zero
        shear = .zero
        scale = SIMD3(repeating: 1)
    }

    // MARK: Times

    public var keyTimes: [Double] {
        Set(translationValues.times + rotationValues.times + shearValues.times + scaleValues.times).sorted()
    }

    public var minimumTime: Double { keyTimes.first { $0 != Self.staticTime } ?? 0 }
    public var maximumTime: Double { keyTimes.last { $0 != Self.staticTime } ?? 0 }

    // MARK: Matrices

    public var matrix: Matrix4x4 {
        get { localTransform(at: Self.staticTime) }
        set { setLocalTransform(newValue) }
    }

    public func localTransform(at time: Double) -> Matrix4x4 {
        Self.compose(translation: translation(at: time), rotation: rotation(at: time), shear: shear(at: time),
                     scale: scale(at: time))
    }

    public func rotationMatrix(at time: Double) -> Matrix4x4 {
        Self.rotationMatrix(rotation(at: time))
    }

    public func setLocalTransform(_ transform: Matrix4x4, at time: Double) {
        let parts = Self.decompose(transform)
        setTranslation(parts.translation, at: time)
        setRotation(parts.rotation, at: time)
        setShear(parts.shear, at: time)
        setScale(parts.scale, at: time)
    }

    public func setLocalTransform(_ transform: Matrix4x4) {
        let parts = Self.decompose(transform)
        translation = parts.translation
        rotation = parts.rotation
        shear = parts.shear
        scale = parts.scale
    }

    /// Rotation about z, then y, then x: Rz × Ry × Rx.
    public static func rotationMatrix(_ angles: SIMD3<Float>) -> Matrix4x4 {
        let (cx, sx) = (Elementary.cos(angles.x), Elementary.sin(angles.x))
        let (cy, sy) = (Elementary.cos(angles.y), Elementary.sin(angles.y))
        let (cz, sz) = (Elementary.cos(angles.z), Elementary.sin(angles.z))
        return Matrix4x4(SIMD4(cy * cz, cy * sz, -sy, 0),
                         SIMD4(sx * sy * cz - cx * sz, sx * sy * sz + cx * cz, sx * cy, 0),
                         SIMD4(cx * sy * cz + sx * sz, cx * sy * sz - sx * cz, cx * cy, 0),
                         SIMD4(0, 0, 0, 1))
    }

    public static func compose(translation: SIMD3<Float>, rotation: SIMD3<Float>, shear: SIMD3<Float>,
                               scale: SIMD3<Float>) -> Matrix4x4 {
        var shearMatrix = Matrix4x4.identity
        shearMatrix[row: 0, column: 1] = shear.x
        shearMatrix[row: 0, column: 2] = shear.y
        shearMatrix[row: 1, column: 2] = shear.z
        return Matrix4x4(translation: translation) * rotationMatrix(rotation) * shearMatrix * Matrix4x4(scale: scale)
    }

    /// Splits a matrix into the parts `compose` makes it from, as Model I/O does: Gram–Schmidt on the columns,
    /// and when the result is a reflection, all three scales negative.
    public static func decompose(_ m: Matrix4x4) -> (translation: SIMD3<Float>, rotation: SIMD3<Float>,
                                                     shear: SIMD3<Float>, scale: SIMD3<Float>) {
        let c0 = m[0].xyz, c1 = m[1].xyz, c2 = m[2].xyz
        let sx = c0.length
        let q0 = sx > 0 ? c0 / sx : SIMD3(1, 0, 0)
        let a = q0.dot(c1)
        let c1p = c1 - a * q0
        let sy = c1p.length
        let q1 = sy > 0 ? c1p / sy : q0.cross(SIMD3(0, 0, 1)).normalized
        let b = q0.dot(c2), c = q1.dot(c2)
        let c2p = c2 - b * q0 - c * q1
        let sz = c2p.length
        var q = (q0, q1, sz > 0 ? c2p / sz : q0.cross(q1))
        var scale = SIMD3(sx, sy, sz)
        let shear = SIMD3(sy != 0 ? a / sy : 0, sz != 0 ? b / sz : 0, sz != 0 ? c / sz : 0)
        if q.0.cross(q.1).dot(q.2) < 0 {
            q = (-q.0, -q.1, -q.2)
            scale = -scale
        }
        // Rz Ry Rx: the first column is (cos y cos z, cos y sin z, -sin y).
        let ry = Elementary.asin(Swift.max(-1, Swift.min(1, -q.0.z)))
        let rx = Elementary.atan2(q.1.z, q.2.z)
        let rz = Elementary.atan2(q.0.y, q.0.x)
        return (m[3].xyz, SIMD3(rx, ry, rz), shear, scale)
    }
}
