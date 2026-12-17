import SceneCore

/// A rule a node's transform is made to follow after each update's actions, in the order the node lists
/// them: looking at a target, keeping a distance from it, facing the camera, limiting how fast the node
/// moves, or whatever a closure makes of the transform. Nodes are taken parents first.
open class Constraint {

    /// How much of the constraint's effect is kept, from 0 (none) to 1 (all).
    public var influence: Float = 1

    public init() {}

    /// The node's transform in the scene after the constraint, given its transform before. Nil leaves it be.
    func constrainedWorld(of node: Node, from before: Matrix4x4, elapsed: Float, scene: Scene) -> Matrix4x4? { nil }

    func apply(to node: Node, elapsed: Float, scene: Scene) {
        let amount = min(max(influence, 0), 1)
        guard amount > 0 else { return }
        let before = node.worldTransform
        guard var after = constrainedWorld(of: node, from: before, elapsed: elapsed, scene: scene) else { return }
        if amount < 1 { after = Self.blend(before, after, amount) }
        node.setWorldTransform(after)
    }

    /// `a` moved `amount` of the way to `b`: positions and scales linearly, rotations by the shorter arc.
    static func blend(_ a: Matrix4x4, _ b: Matrix4x4, _ amount: Float) -> Matrix4x4 {
        let p = Transform(averagingAxesOf: a), q = Transform(averagingAxesOf: b)
        return Transform(scale: p.scale + (q.scale - p.scale) * amount,
                         rotation: .slerp(from: p.rotation, to: q.rotation, t: amount),
                         translation: p.translation + (q.translation - p.translation) * amount).matrix
    }

    /// `world` with its translation replaced.
    static func moved(_ world: Matrix4x4, to position: SIMD3<Float>) -> Matrix4x4 {
        var result = world
        result.columns.3 = SIMD4(position, 1)
        return result
    }
}

/// Turns a node to face a target.
public final class LookAtConstraint: Constraint {

    public var target: Node?

    /// A point in the target's space to look at, rather than its origin.
    public var targetOffset: SIMD3<Float> = .zero

    /// The axis in the node's own space that is made to point at the target.
    public var localFront = SIMD3<Float>(0, 0, -1)

    public var worldUp = SIMD3<Float>(0, 1, 0)

    public init(target: Node?) {
        self.target = target
    }

    override func constrainedWorld(of node: Node, from before: Matrix4x4, elapsed: Float, scene: Scene) -> Matrix4x4? {
        guard let target else { return nil }
        let point = target.worldTransform.transformPoint(targetOffset)
        return Self.facing(before, toward: point, up: worldUp, front: localFront)
    }

    /// The world matrix turned so `front` points at `target`, keeping its place and scale.
    static func facing(_ world: Matrix4x4, toward target: SIMD3<Float>, up: SIMD3<Float>, front: SIMD3<Float>) -> Matrix4x4? {
        let parts = Transform(averagingAxesOf: world)
        let direction = (target - parts.translation).normalized
        guard direction.length > 0.5 else { return nil }
        // The axes of a node facing along -z: z away from the target, x to the right of it.
        let back = -direction
        var right = up.cross(back)
        if right.length < 1e-6 { right = SIMD3<Float>(1, 0, 0).cross(back) }
        right = right.normalized
        let top = back.cross(right)
        var basis = Matrix4x4.identity
        basis[0] = SIMD4(right, 0)
        basis[1] = SIMD4(top, 0)
        basis[2] = SIMD4(back, 0)
        var rotation = Quaternion(rotationMatrix: basis)
        // A front other than -z is turned to it first.
        let own = front.normalized
        if own.length > 0.5 {
            rotation = rotation * Quaternion(turning: own, to: SIMD3(0, 0, -1))
        }
        return Transform(scale: parts.scale, rotation: rotation.normalized, translation: parts.translation).matrix
    }
}

/// Keeps a node within a range of distances from a target.
public final class DistanceConstraint: Constraint {

    public var target: Node?
    public var minimumDistance: Float = 0

    /// Zero for no upper limit.
    public var maximumDistance: Float = 0

    public init(target: Node?) {
        self.target = target
    }

    override func constrainedWorld(of node: Node, from before: Matrix4x4, elapsed: Float, scene: Scene) -> Matrix4x4? {
        guard let target else { return nil }
        let from = target.worldTransform.translation, here = before.translation
        let offset = here - from
        let distance = offset.length
        let upper = maximumDistance > 0 ? maximumDistance : Float.greatestFiniteMagnitude
        let wanted = min(max(distance, minimumDistance), upper)
        guard distance > 1e-9, wanted != distance else { return nil }
        return Self.moved(before, to: from + offset * (wanted / distance))
    }
}

/// Turns a node to face the scene's first camera.
public final class BillboardConstraint: Constraint {

    public struct Axes: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let x = Axes(rawValue: 1)
        public static let y = Axes(rawValue: 2)
        public static let z = Axes(rawValue: 4)
        public static let all: Axes = [.x, .y, .z]
    }

    /// The axes the node may turn about. Only `y` keeps the node upright.
    public var freeAxes: Axes = .all

    public override init() {}

    override func constrainedWorld(of node: Node, from before: Matrix4x4, elapsed: Float, scene: Scene) -> Matrix4x4? {
        guard var face = scene.firstCameraNode?.worldPosition else { return nil }
        // Only turning about y: look at the camera at the node's own height.
        if freeAxes == .y { face.y = before.translation.y }
        return LookAtConstraint.facing(before, toward: face, up: SIMD3(0, 1, 0), front: SIMD3(0, 0, 1))
    }
}

/// Limits how fast, and how fast the speed changes, a node's position moves.
public final class AccelerationConstraint: Constraint {

    public var maximumLinearAcceleration: Float = 1000
    public var maximumLinearVelocity: Float = 1000
    public var decelerationDistance: Float = 0.1
    public var damping: Float = 0.1

    private var previous: SIMD3<Float>?
    private var velocity: SIMD3<Float> = .zero

    public override init() {}

    override func constrainedWorld(of node: Node, from before: Matrix4x4, elapsed: Float, scene: Scene) -> Matrix4x4? {
        let here = before.translation, dt = max(elapsed, 1e-4)
        guard let previous else {
            self.previous = here
            return nil
        }
        // The velocity the update's own move asks for, limited in how fast it changes and in size.
        var wanted = (here - previous) / dt
        var change = wanted - velocity
        let most = maximumLinearAcceleration * dt
        if change.length > most { change = change.normalized * most }
        wanted = velocity + change
        if wanted.length > maximumLinearVelocity { wanted = wanted.normalized * maximumLinearVelocity }
        wanted *= max(1 - damping * dt, 0)
        velocity = wanted
        let moved = previous + wanted * dt
        self.previous = moved
        return Self.moved(before, to: moved)
    }
}

/// Makes a node's transform whatever a closure makes of it.
public final class TransformConstraint: Constraint {

    public enum Kind {
        case position((Node, SIMD3<Float>) -> SIMD3<Float>)
        case orientation((Node, Quaternion) -> Quaternion)
        case transform((Node, Matrix4x4) -> Matrix4x4)
    }

    public let kind: Kind

    /// Whether the closure sees and returns the transform in the scene, rather than in the node's parent.
    public let inWorldSpace: Bool

    public init(inWorldSpace: Bool, _ kind: Kind) {
        self.inWorldSpace = inWorldSpace
        self.kind = kind
    }

    override func constrainedWorld(of node: Node, from before: Matrix4x4, elapsed: Float, scene: Scene) -> Matrix4x4? {
        let current = inWorldSpace ? before : node.transform
        let parts = Transform(averagingAxesOf: current)
        let result: Matrix4x4
        switch kind {
        case .position(let body):
            result = Self.moved(current, to: body(node, parts.translation))
        case .orientation(let body):
            result = Transform(scale: parts.scale, rotation: body(node, parts.rotation).normalized,
                               translation: parts.translation).matrix
        case .transform(let body):
            result = body(node, current)
        }
        // A result in the parent's space is made one in the scene's through the parent.
        return inWorldSpace ? result : (node.parent?.worldTransform ?? .identity) * result
    }
}

extension Node {

    /// The constraints applied to the node after each update's actions, in order.
    public var constraints: [Constraint] {
        get { constraintList }
        set { constraintList = newValue }
    }

    /// Gives the node a transform in the scene, clearing its pivot.
    func setWorldTransform(_ matrix: Matrix4x4) {
        let parentWorld = parent?.worldTransform ?? .identity
        transform = (parentWorld.inverted ?? .identity) * matrix
    }

    /// Applies the constraints of the node and of those below it, parents first.
    func applyConstraints(elapsed: Float, scene: Scene) {
        for constraint in constraintList {
            constraint.apply(to: self, elapsed: elapsed, scene: scene)
        }
        for child in children {
            child.applyConstraints(elapsed: elapsed, scene: scene)
        }
    }
}
