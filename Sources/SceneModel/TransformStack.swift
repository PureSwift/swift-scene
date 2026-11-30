import SceneCore

/// One operation of a transform stack (`MDLTransformOp`): its animated value and how it makes a matrix.
public final class ModelTransformOp {

    public enum Kind: Hashable, Sendable {
        case translate, scale, matrix, orient
        case rotateX, rotateY, rotateZ
        /// Three rotations, applied in the order the axes are named (`MDLTransformRotateOp` and its orders).
        case rotate(order: String)
    }

    /// The operation's values over time, typed by kind. Rotations are in radians, as in Model I/O.
    public enum Values: Sendable {
        case vector(AnimatedValue<SIMD3<Float>>)
        case scalar(AnimatedValue<Float>)
        case quaternion(AnimatedValue<Quaternion>)
        case matrix(AnimatedValue<Matrix4x4>)

        var times: [Double] {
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
    /// Whether the stack applies the operation's inverse.
    public let isInverse: Bool
    public var values: Values

    public init(name: String, kind: Kind, isInverse: Bool = false, values: Values) {
        self.name = name
        self.kind = kind
        self.isInverse = isInverse
        self.values = values
    }

    /// The operation's matrix at `time`.
    public func matrix(at time: Double) -> Matrix4x4 {
        var result: Matrix4x4
        switch (kind, values) {
        case (.translate, .vector(let v)): result = Matrix4x4(translation: v.value(at: time))
        case (.scale, .vector(let v)): result = Matrix4x4(scale: v.value(at: time))
        case (.rotateX, .scalar(let v)): result = Matrix4x4(rotation: Quaternion(angle: v.value(at: time), axis: SIMD3(1, 0, 0)))
        case (.rotateY, .scalar(let v)): result = Matrix4x4(rotation: Quaternion(angle: v.value(at: time), axis: SIMD3(0, 1, 0)))
        case (.rotateZ, .scalar(let v)): result = Matrix4x4(rotation: Quaternion(angle: v.value(at: time), axis: SIMD3(0, 0, 1)))
        case (.rotate(let order), .vector(let v)):
            let angles = v.value(at: time)
            result = .identity
            for axis in order {
                let index = axis == "X" ? 0 : axis == "Y" ? 1 : 2
                var direction = SIMD3<Float>.zero
                direction[index] = 1
                result = Matrix4x4(rotation: Quaternion(angle: angles[index], axis: direction)) * result
            }
        case (.orient, .quaternion(let v)): result = Matrix4x4(rotation: v.value(at: time).normalized)
        case (.matrix, .matrix(let v)): result = v.value(at: time)
        default: result = .identity
        }
        return isInverse ? result.inverse ?? .identity : result
    }
}

/// A transform as an ordered list of operations, each animated on its own (`MDLTransformStack`). Model I/O makes
/// one for every transformable USD prim. The local transform is the operations' product, the first outermost.
public final class ModelTransformStack: ModelTransformComponent {

    public private(set) var operations: [ModelTransformOp] = []
    public var resetsTransform = false

    public init() {}

    public func add(_ operation: ModelTransformOp) {
        operations.append(operation)
    }

    /// The operation named `name`.
    public func operation(named name: String) -> ModelTransformOp? {
        operations.first { $0.name == name }
    }

    public var count: Int { operations.count }

    /// Every operation's key times, in order.
    public var keyTimes: [Double] {
        Set(operations.flatMap(\.values.times)).sorted()
    }

    public var minimumTime: Double { keyTimes.first ?? 0 }
    public var maximumTime: Double { keyTimes.last ?? 0 }

    public func localTransform(at time: Double) -> Matrix4x4 {
        operations.reduce(.identity) { $0 * $1.matrix(at: time) }
    }

    /// The transform at time 0; setting it replaces the operations with one matrix.
    public var matrix: Matrix4x4 {
        get { localTransform(at: 0) }
        set { setLocalTransform(newValue) }
    }

    public func setLocalTransform(_ transform: Matrix4x4, at time: Double) {
        if let operation = operations.first(where: { $0.kind == .matrix }), case .matrix(var values) = operation.values {
            values.set(transform, at: time)
            operation.values = .matrix(values)
        } else {
            operations = [ModelTransformOp(name: "transform", kind: .matrix, values: .matrix(AnimatedValue(transform, at: time)))]
        }
    }

    public func setLocalTransform(_ transform: Matrix4x4) {
        operations = [ModelTransformOp(name: "transform", kind: .matrix, values: .matrix(AnimatedValue(transform, at: 0)))]
    }
}
