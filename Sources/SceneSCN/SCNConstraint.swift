import Foundation
import SceneCore
import SceneGraph

/// A rule a node's transform follows, as SceneKit's `SCNConstraint`, over a SceneGraph `Constraint`.
///
/// The scene applies a node's constraints after its actions each update, in the order the node lists them, parents
/// first. One constraint may be on many nodes.
///
/// What swift-scene does differently: `isIncremental` and `SCNLookAtConstraint.isGimbalLockEnabled` are kept but not used.
public class SCNConstraint: NSObject, NSCopying {

    /// The SceneGraph constraint, shared by every node this one is on; nil for those that need one per node.
    let shared: Constraint?

    /// The SceneGraph constraints made per node, whose influence follows this one's.
    private var perNode: [WeakConstraint] = []

    private struct WeakConstraint {
        weak var constraint: Constraint?
    }

    init(shared: Constraint?) {
        self.shared = shared
        super.init()
    }

    public func copy(with zone: NSZone? = nil) -> Any {
        let copy = makeCopy()
        copy.isEnabled = isEnabled
        copy.influenceFactor = influenceFactor
        copy.isIncremental = isIncremental
        return copy
    }

    func makeCopy() -> SCNConstraint {
        SCNConstraint(shared: nil)
    }

    /// Whether it applies; one disabled stays on its nodes.
    public var isEnabled = true {
        didSet { updateInfluence() }
    }

    /// How much of its effect is kept, from 0 (none) to 1 (all).
    public var influenceFactor: CGFloat = 1 {
        didSet { updateInfluence() }
    }

    /// Kept, not used; see the type's notes.
    public var isIncremental = true

    private func updateInfluence() {
        let influence = isEnabled ? Float(min(max(influenceFactor, 0), 1)) : 0
        shared?.influence = influence
        perNode.removeAll { $0.constraint == nil }
        for entry in perNode {
            entry.constraint?.influence = influence
        }
    }

    /// The SceneGraph constraint to put on the node.
    func sceneGraphConstraint(for node: SCNNode) -> Constraint? {
        if let shared { return shared }
        guard let made = makeConstraint(for: node) else { return nil }
        perNode.append(WeakConstraint(constraint: made))
        updateInfluence()
        return made
    }

    /// A SceneGraph constraint for one node, for those without a shared one.
    func makeConstraint(for node: SCNNode) -> Constraint? {
        nil
    }
}

// MARK: - Looking at a node

/// Turns a node to face a target node, as SceneKit's `SCNLookAtConstraint`.
public final class SCNLookAtConstraint: SCNConstraint {

    private let lookAt: LookAtConstraint

    public init(target: SCNNode?) {
        lookAt = LookAtConstraint(target: target?.sceneGraphNode)
        self.target = target
        super.init(shared: lookAt)
    }

    override func makeCopy() -> SCNConstraint {
        let copy = SCNLookAtConstraint(target: target)
        copy.targetOffset = targetOffset
        copy.localFront = localFront
        copy.worldUp = worldUp
        copy.isGimbalLockEnabled = isGimbalLockEnabled
        return copy
    }

    public var target: SCNNode? {
        didSet { lookAt.target = target?.sceneGraphNode }
    }

    /// A point in the target's space to look at, rather than its origin.
    public var targetOffset: SCNVector3 {
        get { SCNVector3(lookAt.targetOffset) }
        set { lookAt.targetOffset = SIMD3(newValue) }
    }

    /// The axis in the node's own space that is made to point at the target: -z unless set.
    public var localFront: SCNVector3 {
        get { SCNVector3(lookAt.localFront) }
        set { lookAt.localFront = SIMD3(newValue) }
    }

    public var worldUp: SCNVector3 {
        get { SCNVector3(lookAt.worldUp) }
        set { lookAt.worldUp = SIMD3(newValue) }
    }

    /// Kept, not used; see `SCNConstraint`'s notes.
    public var isGimbalLockEnabled = false
}

// MARK: - Facing the camera

/// The axes a billboard may turn about, as SceneKit's.
public struct SCNBillboardAxis: OptionSet, Sendable {

    public let rawValue: UInt

    public init(rawValue: UInt) {
        self.rawValue = rawValue
    }

    public static let X = SCNBillboardAxis(rawValue: 1 << 0)
    public static let Y = SCNBillboardAxis(rawValue: 1 << 1)
    public static let Z = SCNBillboardAxis(rawValue: 1 << 2)
    public static let all: SCNBillboardAxis = [.X, .Y, .Z]
}

/// Turns a node's +z toward the scene's camera, as SceneKit's `SCNBillboardConstraint`.
///
/// It faces the scene's first camera, depth first, rather than the one a view draws from. Turning only about y keeps
/// the node upright; other sets of axes turn it freely.
public final class SCNBillboardConstraint: SCNConstraint {

    private let billboard: BillboardConstraint

    public init() {
        billboard = BillboardConstraint()
        super.init(shared: billboard)
    }

    override func makeCopy() -> SCNConstraint {
        let copy = SCNBillboardConstraint()
        copy.freeAxes = freeAxes
        return copy
    }

    public var freeAxes: SCNBillboardAxis {
        get { SCNBillboardAxis(rawValue: UInt(billboard.freeAxes.rawValue)) }
        set { billboard.freeAxes = BillboardConstraint.Axes(rawValue: Int(newValue.rawValue)) }
    }
}

// MARK: - Keeping a distance

/// Keeps a node within a range of distances from a target node, as SceneKit's `SCNDistanceConstraint`.
public final class SCNDistanceConstraint: SCNConstraint {

    private let distance: DistanceConstraint

    public init(target: SCNNode?) {
        distance = DistanceConstraint(target: target?.sceneGraphNode)
        self.target = target
        super.init(shared: distance)
    }

    override func makeCopy() -> SCNConstraint {
        let copy = SCNDistanceConstraint(target: target)
        copy.minimumDistance = minimumDistance
        copy.maximumDistance = maximumDistance
        return copy
    }

    public var target: SCNNode? {
        didSet { distance.target = target?.sceneGraphNode }
    }

    public var minimumDistance: CGFloat {
        get { CGFloat(distance.minimumDistance) }
        set { distance.minimumDistance = Float(max(newValue, 0)) }
    }

    /// Infinite for no upper limit, as it starts.
    public var maximumDistance: CGFloat {
        get { distance.maximumDistance > 0 ? CGFloat(distance.maximumDistance) : .infinity }
        set { distance.maximumDistance = newValue.isFinite ? Float(max(newValue, 0)) : 0 }
    }
}

// MARK: - Limiting speed

/// Limits how fast a node moves, and how fast that changes, as SceneKit's `SCNAccelerationConstraint`.
public final class SCNAccelerationConstraint: SCNConstraint {

    private let acceleration: AccelerationConstraint

    public init() {
        acceleration = AccelerationConstraint()
        super.init(shared: acceleration)
    }

    override func makeCopy() -> SCNConstraint {
        let copy = SCNAccelerationConstraint()
        copy.maximumLinearAcceleration = maximumLinearAcceleration
        copy.maximumLinearVelocity = maximumLinearVelocity
        copy.decelerationDistance = decelerationDistance
        copy.damping = damping
        return copy
    }

    public var maximumLinearAcceleration: CGFloat {
        get { CGFloat(acceleration.maximumLinearAcceleration) }
        set { acceleration.maximumLinearAcceleration = Float(newValue) }
    }

    public var maximumLinearVelocity: CGFloat {
        get { CGFloat(acceleration.maximumLinearVelocity) }
        set { acceleration.maximumLinearVelocity = Float(newValue) }
    }

    public var decelerationDistance: CGFloat {
        get { CGFloat(acceleration.decelerationDistance) }
        set { acceleration.decelerationDistance = Float(newValue) }
    }

    public var damping: CGFloat {
        get { CGFloat(acceleration.damping) }
        set { acceleration.damping = Float(newValue) }
    }
}

// MARK: - Code

/// Makes a node's transform whatever a block makes of it, as SceneKit's `SCNTransformConstraint`.
public final class SCNTransformConstraint: SCNConstraint {

    enum Block {
        case transform((SCNNode, SCNMatrix4) -> SCNMatrix4)
        case position((SCNNode, SCNVector3) -> SCNVector3)
        case orientation((SCNNode, SCNQuaternion) -> SCNQuaternion)
    }

    let block: Block

    /// Whether the block sees and gives the transform in the scene's space, rather than the node's parent's.
    public let isInWorldSpace: Bool

    init(inWorldSpace world: Bool, block: Block) {
        self.isInWorldSpace = world
        self.block = block
        super.init(shared: nil)
    }

    public convenience init(inWorldSpace world: Bool, with block: @escaping (SCNNode, SCNMatrix4) -> SCNMatrix4) {
        self.init(inWorldSpace: world, block: .transform(block))
    }

    public class func positionConstraint(
        inWorldSpace world: Bool,
        with block: @escaping (SCNNode, SCNVector3) -> SCNVector3
    ) -> SCNTransformConstraint {
        SCNTransformConstraint(inWorldSpace: world, block: .position(block))
    }

    public class func orientationConstraint(
        inWorldSpace world: Bool,
        with block: @escaping (SCNNode, SCNQuaternion) -> SCNQuaternion
    ) -> SCNTransformConstraint {
        SCNTransformConstraint(inWorldSpace: world, block: .orientation(block))
    }

    override func makeCopy() -> SCNConstraint {
        SCNTransformConstraint(inWorldSpace: isInWorldSpace, block: block)
    }

    /// The block's SceneGraph constraint for one node, which hands the block that node.
    override func makeConstraint(for node: SCNNode) -> Constraint? {
        let kind: TransformConstraint.Kind
        switch block {
        case .transform(let block):
            kind = .transform { [weak node] _, matrix in
                guard let node else { return matrix }
                return Matrix4x4(block(node, SCNMatrix4(matrix)))
            }
        case .position(let block):
            kind = .position { [weak node] _, position in
                guard let node else { return position }
                return SIMD3(block(node, SCNVector3(position)))
            }
        case .orientation(let block):
            kind = .orientation { [weak node] _, orientation in
                guard let node else { return orientation }
                return Quaternion(vector: SIMD4(block(node, SCNQuaternion(orientation.vector))))
            }
        }
        return TransformConstraint(inWorldSpace: isInWorldSpace, kind)
    }
}

// MARK: - On nodes

extension SCNNode {

    /// The rules the node's transform follows after each update's actions, in order.
    public var constraints: [SCNConstraint]? {
        get { storedConstraints }
        set {
            storedConstraints = newValue
            sceneGraphNode.constraints = (newValue ?? []).compactMap { $0.sceneGraphConstraint(for: self) }
        }
    }
}
