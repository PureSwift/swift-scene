import SceneCore

/// A fixed number of 4×4 matrices (`MDLMatrix4x4Array`), kept in double precision.
///
/// It starts with `elementCount` zero matrices. Setting an array of any other length is ignored, as in Model I/O,
/// and setting one records the precision it was set in. Matrices are column-major, 16 numbers each.
public struct Matrix4x4Array: Sendable, Equatable {

    public let elementCount: Int
    public private(set) var precision: DataPrecision = .undefined
    /// The matrices' elements, column-major, 16 per matrix.
    public private(set) var elements: [Double]

    public init(elementCount: Int) {
        self.elementCount = Swift.max(elementCount, 0)
        elements = Array(repeating: 0, count: self.elementCount * 16)
    }

    /// The matrices in single precision.
    public var float4x4Array: [Matrix4x4] {
        get {
            (0..<elementCount).map { index in
                Matrix4x4(columnMajor: elements[index * 16..<(index + 1) * 16].map(Float.init))
            }
        }
        set {
            guard newValue.count == elementCount else { return }
            elements = newValue.flatMap { $0.columnMajorElements.map(Double.init) }
            precision = .float
        }
    }

    /// The matrices in double precision, 16 column-major numbers each.
    public var double4x4Array: [[Double]] {
        get { (0..<elementCount).map { Array(elements[$0 * 16..<($0 + 1) * 16]) } }
        set {
            guard newValue.count == elementCount, newValue.allSatisfy({ $0.count == 16 }) else { return }
            elements = newValue.flatMap { $0 }
            precision = .double
        }
    }

    /// Zero matrices again, with no precision.
    public mutating func clear() {
        elements = Array(repeating: 0, count: elementCount * 16)
        precision = .undefined
    }
}

/// A skeleton's joints and their transforms (`MDLSkeleton`). A joint's path is its ancestors' names and its own,
/// joined by slashes, as UsdSkel writes them.
public final class ModelSkeleton: ModelObject {

    public let jointPaths: [String]
    /// Each joint's world transform when a skin was bound to it.
    public var jointBindTransforms: Matrix4x4Array
    /// Each joint's local transform when no animation applies.
    public var jointRestTransforms: Matrix4x4Array

    public init(name: String, jointPaths: [String]) {
        self.jointPaths = jointPaths
        jointBindTransforms = Matrix4x4Array(elementCount: jointPaths.count)
        jointRestTransforms = Matrix4x4Array(elementCount: jointPaths.count)
        super.init(name: name)
    }
}

/// Joint animation of any kind (`MDLJointAnimation`).
public protocol ModelJointAnimation: AnyObject {}

/// Each joint's translation, rotation and scale over time (`MDLPackedJointAnimation`). The arrays hold one value
/// per joint and interpolate component by component, rotations included, as Model I/O's do.
public final class ModelPackedJointAnimation: ModelObject, ModelJointAnimation {

    public let jointPaths: [String]
    public var translations: AnimatedArray<SIMD3<Float>>
    public var rotations: AnimatedArray<Quaternion>
    public var scales: AnimatedArray<SIMD3<Float>>

    public init(name: String, jointPaths: [String]) {
        self.jointPaths = jointPaths
        translations = AnimatedArray(elementCount: jointPaths.count)
        rotations = AnimatedArray(elementCount: jointPaths.count)
        scales = AnimatedArray(elementCount: jointPaths.count)
        super.init(name: name)
    }
}

/// Binds an object to a skeleton and the animation that moves it (`MDLAnimationBindComponent`).
///
/// Model I/O gives a skinned mesh one naming its skeleton and the mesh's transform when it was bound, and a
/// skeleton one naming its animation. A new one has a zero matrix, as in Model I/O; Model I/O keeps the matrix in
/// double precision, and this keeps it in single.
public final class ModelAnimationBindComponent: ModelComponent {

    public var skeleton: ModelSkeleton?
    public var jointAnimation: (any ModelJointAnimation)?
    /// The joints the object uses, when not all of the skeleton's. Setting a skeleton doesn't set them.
    public var jointPaths: [String]?
    /// The object's transform when it was bound to the skeleton.
    public var geometryBindTransform = Matrix4x4(diagonal: .zero)

    public init() {}
}

extension ModelObject {
    /// The animation bind component.
    public var animationBind: ModelAnimationBindComponent? {
        get { component(for: ModelAnimationBindComponent.self) }
        set { setComponent(newValue, for: ModelAnimationBindComponent.self) }
    }
}
