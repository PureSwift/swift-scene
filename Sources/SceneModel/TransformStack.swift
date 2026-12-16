import SceneCore

/// The order a three-axis rotation applies its axes in (`MDLTransformOpRotationOrder`): `xyz` turns about x first,
/// then y, then z.
public enum TransformRotationOrder: UInt, CaseIterable, Hashable, Sendable {
    case xyz = 1, xzy, yxz, yzx, zxy, zyx

    /// The axes in the order they apply, as USD spells them: `"XYZ"`.
    public var axes: String {
        switch self {
        case .xyz: "XYZ"
        case .xzy: "XZY"
        case .yxz: "YXZ"
        case .yzx: "YZX"
        case .zxy: "ZXY"
        case .zyx: "ZYX"
        }
    }

    public init?(axes: String) {
        guard let order = Self.allCases.first(where: { $0.axes == axes }) else { return nil }
        self = order
    }
}

/// One operation of a transform stack (`MDLTransformOp` and its subclasses): its animated value and how it makes a
/// matrix.
public final class ModelTransformOp {

    public enum Kind: Hashable, Sendable {
        case translate, scale, matrix, orient
        case rotateX, rotateY, rotateZ
        /// Three rotations (`MDLTransformRotateOp`).
        case rotate(order: TransformRotationOrder)
    }

    /// The operation's values over time, typed by kind. Rotations are in degrees, as in Model I/O and USD.
    public enum Values: Sendable {
        case vector(AnimatedValue<SIMD3<Float>>)
        case scalar(AnimatedValue<Float>)
        case quaternion(AnimatedValue<Quaternion>)
        case matrix(AnimatedValue<Matrix4x4>)

        public var times: [Double] {
            switch self {
            case .vector(let values): values.times
            case .scalar(let values): values.times
            case .quaternion(let values): values.times
            case .matrix(let values): values.times
            }
        }
    }

    public let name: String
    public let kind: Kind
    /// Whether the stack applies the operation's inverse (`IsInverseOp`).
    public let isInverse: Bool
    public var values: Values

    /// An operation with values of its kind's type and no keys.
    public convenience init(name: String, kind: Kind, isInverse: Bool = false) {
        let values: Values
        switch kind {
        case .translate, .scale, .rotate: values = .vector(AnimatedValue())
        case .rotateX, .rotateY, .rotateZ: values = .scalar(AnimatedValue())
        case .orient: values = .quaternion(AnimatedValue())
        case .matrix: values = .matrix(AnimatedValue())
        }
        self.init(name: name, kind: kind, isInverse: isInverse, values: values)
    }

    public init(name: String, kind: Kind, isInverse: Bool = false, values: Values) {
        self.name = name
        self.kind = kind
        self.isInverse = isInverse
        self.values = values
    }

    /// Sets the vector key at `time`: a translation, a scale or three rotations' angles.
    public func set(_ value: SIMD3<Float>, at time: Double) {
        guard case .vector(var animated) = values else { return }
        animated.set(value, at: time)
        values = .vector(animated)
    }

    /// Sets the angle key at `time` of a rotation about one axis.
    public func set(_ value: Float, at time: Double) {
        guard case .scalar(var animated) = values else { return }
        animated.set(value, at: time)
        values = .scalar(animated)
    }

    /// Sets the orientation key at `time`.
    public func set(_ value: Quaternion, at time: Double) {
        guard case .quaternion(var animated) = values else { return }
        animated.set(value, at: time)
        values = .quaternion(animated)
    }

    /// Sets the matrix key at `time`.
    public func set(_ value: Matrix4x4, at time: Double) {
        guard case .matrix(var animated) = values else { return }
        animated.set(value, at: time)
        values = .matrix(animated)
    }

    /// The operation's matrix at `time` (`float4x4AtTime:`).
    public func matrix(at time: Double) -> Matrix4x4 {
        var result: Matrix4x4
        switch (kind, values) {
        case (.translate, .vector(let v)): result = Matrix4x4(translation: v.value(at: time))
        case (.scale, .vector(let v)): result = Matrix4x4(scale: v.value(at: time))
        case (.rotateX, .scalar(let v)): result = Self.rotation(axis: 0, degrees: v.value(at: time))
        case (.rotateY, .scalar(let v)): result = Self.rotation(axis: 1, degrees: v.value(at: time))
        case (.rotateZ, .scalar(let v)): result = Self.rotation(axis: 2, degrees: v.value(at: time))
        case (.rotate(let order), .vector(let v)):
            let angles = v.value(at: time)
            result = .identity
            for axis in order.axes {
                let index = axis == "X" ? 0 : axis == "Y" ? 1 : 2
                result = Self.rotation(axis: index, degrees: angles[index]) * result
            }
        case (.orient, .quaternion(let v)): result = Matrix4x4(rotation: v.value(at: time).normalized)
        case (.matrix, .matrix(let v)): result = v.value(at: time)
        default: result = .identity
        }
        return isInverse ? result.inverted ?? .identity : result
    }

    static func rotation(axis: Int, degrees: Float) -> Matrix4x4 {
        var direction = SIMD3<Float>.zero
        direction[axis] = 1
        return Matrix4x4(rotation: Quaternion(angle: radians(degrees: degrees), around: direction))
    }
}

/// A transform as an ordered list of operations, each animated on its own (`MDLTransformStack`). Model I/O makes
/// one for every transformable USD prim. The local transform is the operations' product, the first outermost.
///
/// Model I/O raises an exception from `setLocalTransform:forTime:`; here it keys the stack's matrix operation, or
/// replaces the operations with one.
public final class ModelTransformStack: ModelTransformComponent {

    public private(set) var operations: [ModelTransformOp] = []
    public var resetsTransform = false

    public init() {}

    public func add(_ operation: ModelTransformOp) {
        operations.append(operation)
    }

    // MARK: Adding operations

    @discardableResult
    public func addTranslateOp(named name: String, inverse: Bool = false) -> ModelTransformOp {
        add(name, .translate, inverse)
    }

    @discardableResult
    public func addRotateXOp(named name: String, inverse: Bool = false) -> ModelTransformOp { add(name, .rotateX, inverse) }

    @discardableResult
    public func addRotateYOp(named name: String, inverse: Bool = false) -> ModelTransformOp { add(name, .rotateY, inverse) }

    @discardableResult
    public func addRotateZOp(named name: String, inverse: Bool = false) -> ModelTransformOp { add(name, .rotateZ, inverse) }

    @discardableResult
    public func addRotateOp(named name: String, order: TransformRotationOrder, inverse: Bool = false) -> ModelTransformOp {
        add(name, .rotate(order: order), inverse)
    }

    @discardableResult
    public func addScaleOp(named name: String, inverse: Bool = false) -> ModelTransformOp { add(name, .scale, inverse) }

    @discardableResult
    public func addMatrixOp(named name: String, inverse: Bool = false) -> ModelTransformOp { add(name, .matrix, inverse) }

    @discardableResult
    public func addOrientOp(named name: String, inverse: Bool = false) -> ModelTransformOp { add(name, .orient, inverse) }

    private func add(_ name: String, _ kind: ModelTransformOp.Kind, _ inverse: Bool) -> ModelTransformOp {
        let operation = ModelTransformOp(name: name, kind: kind, isInverse: inverse)
        add(operation)
        return operation
    }

    /// The operation named `name`.
    public func operation(named name: String) -> ModelTransformOp? {
        operations.first { $0.name == name }
    }

    /// The values of the operation named `name` (`animatedValueWithName:`).
    public func animatedValue(named name: String) -> ModelTransformOp.Values? {
        operation(named: name)?.values
    }

    public var count: Int { operations.count }

    /// Every operation's key times, in order.
    public var keyTimes: [Double] {
        Set(operations.flatMap(\.values.times)).sorted()
    }

    public var minimumTime: Double { keyTimes.first ?? 0 }
    public var maximumTime: Double { keyTimes.last ?? 0 }

    /// The operations' product at `time` (`float4x4AtTime:`).
    public func localTransform(at time: Double) -> Matrix4x4 {
        operations.reduce(.identity) { $0 * $1.matrix(at: time) }
    }

    /// The transform at time 0; setting it replaces the operations with one matrix.
    public var matrix: Matrix4x4 {
        get { localTransform(at: 0) }
        set { setLocalTransform(newValue) }
    }

    public func setLocalTransform(_ transform: Matrix4x4, at time: Double) {
        if let operation = operations.first(where: { $0.kind == .matrix }) {
            operation.set(transform, at: time)
        } else {
            operations = [ModelTransformOp(name: "transform", kind: .matrix, values: .matrix(AnimatedValue(transform, at: time)))]
        }
    }

    /// Replaces the operations with one matrix operation named `transform`, keyed at time 0, as Model I/O does.
    public func setLocalTransform(_ transform: Matrix4x4) {
        operations = [ModelTransformOp(name: "transform", kind: .matrix, values: .matrix(AnimatedValue(transform, at: 0)))]
    }
}
