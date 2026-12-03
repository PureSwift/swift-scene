#if canImport(CBox3D)
import Foundation
import SceneCore
import SceneGraph
import SceneSCN
import ScenePhysics

/// Something that acts on bodies in a world, as SceneKit's `SCNPhysicsBehavior`: here, joints.
///
/// A joint is made in Box3D once it's in a world and its bodies are too, and made again if a body rejoins. Anchors
/// and axes are in each body's node's space; one changed after the joint is made takes effect when it's next made.
public class SCNPhysicsBehavior: NSObject {

    /// The Box3D joint, once made.
    public internal(set) var joint: PhysicsJoint?

    weak var world: SCNPhysicsWorld?

    override init() {
        super.init()
    }

    /// Makes the joint in the world, if its bodies are there and it isn't made yet.
    func connect(in world: SCNPhysicsWorld) {
        self.world = world
        if let joint, joint.isValid { return }
        joint = make(in: world)
    }

    func disconnect() {
        if let joint, let engine = joint.world { engine.remove(joint) }
        joint = nil
        world = nil
    }

    /// The joint in Box3D; nil while a body isn't in the world.
    func make(in world: SCNPhysicsWorld) -> PhysicsJoint? { nil }

    /// A body's Box3D body in the world, if it's there.
    static func engine(_ body: SCNPhysicsBody, in world: SCNPhysicsWorld) -> PhysicsBody? {
        guard let engine = body.engineBody, engine.isValid, engine.world === world.engine else { return nil }
        return engine
    }

    /// A point in a body's node's space, in its Box3D body's: the node's scale, which bodies don't have, applied.
    static func anchor(_ point: SCNVector3, of body: SCNPhysicsBody) -> SIMD3<Float> {
        let scale = body.node.map { Transform(matrix: $0.sceneGraphNode.worldTransform).scale } ?? SIMD3(repeating: 1)
        return SIMD3(point) * scale
    }

    /// A body's anchor and axis, or the world's for a joint to the world: where the body's are in the scene now.
    static func ends(
        _ body: SCNPhysicsBody, _ engine: PhysicsBody, anchor: SCNVector3, axis: SCNVector3, in world: SCNPhysicsWorld
    ) -> (PhysicsBody, SIMD3<Float>, SIMD3<Float>) {
        let place = engine.transform.matrix
        return (world.worldAnchor, place.transformPoint(Self.anchor(anchor, of: body)), place.transformDirection(SIMD3(axis)))
    }
}

/// Two bodies, or a body and the world, turning about a shared axis, as SceneKit's `SCNPhysicsHingeJoint`.
public final class SCNPhysicsHingeJoint: SCNPhysicsBehavior {

    public let bodyA: SCNPhysicsBody
    public let bodyB: SCNPhysicsBody?
    public var axisA: SCNVector3
    public var anchorA: SCNVector3
    public var axisB: SCNVector3
    public var anchorB: SCNVector3

    public init(bodyA: SCNPhysicsBody, axisA: SCNVector3, anchorA: SCNVector3,
                bodyB: SCNPhysicsBody, axisB: SCNVector3, anchorB: SCNVector3) {
        self.bodyA = bodyA
        self.bodyB = bodyB
        self.axisA = axisA
        self.anchorA = anchorA
        self.axisB = axisB
        self.anchorB = anchorB
        super.init()
    }

    /// A body turning about an axis held still in the world.
    public init(body: SCNPhysicsBody, axis: SCNVector3, anchor: SCNVector3) {
        self.bodyA = body
        self.bodyB = nil
        self.axisA = axis
        self.anchorA = anchor
        self.axisB = axis
        self.anchorB = anchor
        super.init()
    }

    override func make(in world: SCNPhysicsWorld) -> PhysicsJoint? {
        guard let a = Self.engine(bodyA, in: world) else { return nil }
        let (b, pointB, directionB): (PhysicsBody, SIMD3<Float>, SIMD3<Float>)
        if let bodyB {
            guard let engineB = Self.engine(bodyB, in: world) else { return nil }
            (b, pointB, directionB) = (engineB, Self.anchor(anchorB, of: bodyB), SIMD3(axisB))
        } else {
            (b, pointB, directionB) = Self.ends(bodyA, a, anchor: anchorA, axis: axisA, in: world)
        }
        return world.engine.addHingeJoint(a, anchor: Self.anchor(anchorA, of: bodyA), axis: SIMD3(axisA),
                                          b, anchor: pointB, axis: directionB)
    }
}

/// Two bodies, or a body and the world, held at a point each and free to turn about it, as SceneKit's
/// `SCNPhysicsBallSocketJoint`.
public final class SCNPhysicsBallSocketJoint: SCNPhysicsBehavior {

    public let bodyA: SCNPhysicsBody
    public let bodyB: SCNPhysicsBody?
    public var anchorA: SCNVector3
    public var anchorB: SCNVector3

    public init(bodyA: SCNPhysicsBody, anchorA: SCNVector3, bodyB: SCNPhysicsBody, anchorB: SCNVector3) {
        self.bodyA = bodyA
        self.bodyB = bodyB
        self.anchorA = anchorA
        self.anchorB = anchorB
        super.init()
    }

    /// A body held at a point still in the world.
    public init(body: SCNPhysicsBody, anchor: SCNVector3) {
        self.bodyA = body
        self.bodyB = nil
        self.anchorA = anchor
        self.anchorB = anchor
        super.init()
    }

    override func make(in world: SCNPhysicsWorld) -> PhysicsJoint? {
        guard let a = Self.engine(bodyA, in: world) else { return nil }
        let (b, pointB): (PhysicsBody, SIMD3<Float>)
        if let bodyB {
            guard let engineB = Self.engine(bodyB, in: world) else { return nil }
            (b, pointB) = (engineB, Self.anchor(anchorB, of: bodyB))
        } else {
            let ends = Self.ends(bodyA, a, anchor: anchorA, axis: SCNVector3(0, 1, 0), in: world)
            (b, pointB) = (ends.0, ends.1)
        }
        return world.engine.addBallSocketJoint(a, anchor: Self.anchor(anchorA, of: bodyA), b, anchor: pointB)
    }
}

/// Two bodies, or a body and the world, sliding along a shared axis, as SceneKit's `SCNPhysicsSliderJoint`.
///
/// Limits apply where the minimum is below the maximum, and a motor where its force is above 0. Box3D's slider holds
/// the bodies' orientations together, so the angular limits and motor are kept but not used.
public final class SCNPhysicsSliderJoint: SCNPhysicsBehavior {

    public let bodyA: SCNPhysicsBody
    public let bodyB: SCNPhysicsBody?
    public var axisA: SCNVector3
    public var anchorA: SCNVector3
    public var axisB: SCNVector3
    public var anchorB: SCNVector3

    public var minimumLinearLimit: CGFloat = 0 { didSet { updateLimits() } }
    public var maximumLinearLimit: CGFloat = 0 { didSet { updateLimits() } }
    public var motorTargetLinearVelocity: CGFloat = 0 { didSet { updateMotor() } }
    public var motorMaximumForce: CGFloat = 0 { didSet { updateMotor() } }

    // Kept, not used; see the type's notes.
    public var minimumAngularLimit: CGFloat = 0
    public var maximumAngularLimit: CGFloat = 0
    public var motorTargetAngularVelocity: CGFloat = 0
    public var motorMaximumTorque: CGFloat = 0

    public init(bodyA: SCNPhysicsBody, axisA: SCNVector3, anchorA: SCNVector3,
                bodyB: SCNPhysicsBody, axisB: SCNVector3, anchorB: SCNVector3) {
        self.bodyA = bodyA
        self.bodyB = bodyB
        self.axisA = axisA
        self.anchorA = anchorA
        self.axisB = axisB
        self.anchorB = anchorB
        super.init()
    }

    /// A body sliding along an axis held still in the world.
    public init(body: SCNPhysicsBody, axis: SCNVector3, anchor: SCNVector3) {
        self.bodyA = body
        self.bodyB = nil
        self.axisA = axis
        self.anchorA = anchor
        self.axisB = axis
        self.anchorB = anchor
        super.init()
    }

    private var limits: ClosedRange<Float>? {
        minimumLinearLimit < maximumLinearLimit ? Float(minimumLinearLimit)...Float(maximumLinearLimit) : nil
    }

    private var motor: JointMotor? {
        motorMaximumForce > 0 ? JointMotor(speed: Float(motorTargetLinearVelocity), maximumForce: Float(motorMaximumForce)) : nil
    }

    private func updateLimits() {
        (joint as? SliderJoint)?.limits = limits
    }

    private func updateMotor() {
        (joint as? SliderJoint)?.motor = motor
    }

    override func make(in world: SCNPhysicsWorld) -> PhysicsJoint? {
        guard let a = Self.engine(bodyA, in: world) else { return nil }
        let (b, pointB, directionB): (PhysicsBody, SIMD3<Float>, SIMD3<Float>)
        if let bodyB {
            guard let engineB = Self.engine(bodyB, in: world) else { return nil }
            (b, pointB, directionB) = (engineB, Self.anchor(anchorB, of: bodyB), SIMD3(axisB))
        } else {
            (b, pointB, directionB) = Self.ends(bodyA, a, anchor: anchorA, axis: axisA, in: world)
        }
        return world.engine.addSliderJoint(a, anchor: Self.anchor(anchorA, of: bodyA), axis: SIMD3(axisA),
                                           b, anchor: pointB, axis: directionB, limits: limits, motor: motor)
    }
}
#endif
