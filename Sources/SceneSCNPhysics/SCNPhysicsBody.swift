#if canImport(CBox3D)
import Foundation
import SceneCore
import SceneGraph
import SceneSCN
import ScenePhysics

/// How a body moves, as SceneKit's.
public enum SCNPhysicsBodyType: Int, Sendable {
    /// Never moves: the ground, walls.
    case `static` = 0
    /// Moves by forces and collisions.
    case dynamic = 1
    /// Moves as its node is moved, pushing what it meets.
    case kinematic = 2

    var engineType: PhysicsBodyType {
        switch self {
        case .static: .static
        case .dynamic: .dynamic
        case .kinematic: .kinematic
        }
    }
}

/// SceneKit's collision categories.
public struct SCNPhysicsCollisionCategory: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }

    /// Dynamic and kinematic bodies' category unless set.
    public static let `default` = SCNPhysicsCollisionCategory(rawValue: 1 << 0)
    /// Static bodies' category unless set.
    public static let `static` = SCNPhysicsCollisionCategory(rawValue: 1 << 1)
    public static let all = SCNPhysicsCollisionCategory(rawValue: .max)
}

/// A node's rigid body, as SceneKit's `SCNPhysicsBody`, simulated by Box3D through ScenePhysics.
///
/// A body joins its scene's `physicsWorld` at the world's next update once its node is in the scene, and leaves when
/// its node does. Until then its settings are kept, and are given to the Box3D body it gets.
///
/// What swift-scene does differently:
/// - Two bodies collide only when each one's category is in the other's `collisionBitMask`; SceneKit lets one bounce
///   off the other alone.
/// - Contacts are reported only between bodies that collide.
/// - `charge`, `momentOfInertia`, `usesDefaultMomentOfInertia`, `centerOfMassOffset`, `velocityFactor`,
///   `angularVelocityFactor` and the resting thresholds are kept but not used.
/// - Forces last one step of the simulation, and `clearAllForces()` can't take back those already applied.
public final class SCNPhysicsBody: NSObject, NSCopying {

    /// The Box3D body, once the body is in a world.
    public private(set) var engineBody: PhysicsBody?

    /// The world it's in.
    weak var world: SCNPhysicsWorld?

    /// The node it's on.
    public internal(set) weak var node: SCNNode?

    /// Where the world last put its node, to tell a move of the node's own from the simulation's.
    var lastPlaced: Transform?

    public init(type: SCNPhysicsBodyType, shape: SCNPhysicsShape?) {
        self.type = type
        self.physicsShape = shape
        self.mass = type == .dynamic ? 1 : 0
        super.init()
        SCNPhysicsWorld.sceneHook
    }

    public class func `static`() -> SCNPhysicsBody { SCNPhysicsBody(type: .static, shape: nil) }

    public class func dynamic() -> SCNPhysicsBody { SCNPhysicsBody(type: .dynamic, shape: nil) }

    public class func kinematic() -> SCNPhysicsBody { SCNPhysicsBody(type: .kinematic, shape: nil) }

    /// A copy of its settings, on no node.
    public func copy(with zone: NSZone? = nil) -> Any {
        let copy = SCNPhysicsBody(type: type, shape: physicsShape)
        copy.mass = mass
        copy.friction = friction
        copy.restitution = restitution
        copy.rollingFriction = rollingFriction
        copy.damping = damping
        copy.angularDamping = angularDamping
        copy.isAffectedByGravity = isAffectedByGravity
        copy.allowsResting = allowsResting
        copy.storedCategoryBitMask = storedCategoryBitMask
        copy.collisionBitMask = collisionBitMask
        copy.contactTestBitMask = contactTestBitMask
        copy.continuousCollisionDetectionThreshold = continuousCollisionDetectionThreshold
        copy.velocity = velocity
        copy.angularVelocity = angularVelocity
        return copy
    }

    // MARK: Kind and shape

    public var type: SCNPhysicsBodyType {
        didSet {
            engineBody?.type = type.engineType
            if type != .dynamic { engineBody?.linearVelocity = .zero }
            applyFilter()
        }
    }

    /// The shape it collides by; with none, its node's geometry, as a convex hull, or triangles for a static body.
    /// A change takes effect when the body next joins a world.
    public var physicsShape: SCNPhysicsShape?

    // MARK: Matter

    /// Its mass, spread over its shapes by their volumes; 0 for static and kinematic bodies.
    public var mass: CGFloat {
        didSet { applyMass() }
    }

    public var friction: CGFloat = 0.5 {
        didSet { engineBody?.shapes.forEach { $0.friction = Float(friction) } }
    }

    public var restitution: CGFloat = 0.5 {
        didSet { engineBody?.shapes.forEach { $0.restitution = Float(restitution) } }
    }

    /// Resistance to rolling, from 0; set when the body joins a world.
    public var rollingFriction: CGFloat = 0

    public var damping: CGFloat = 0.1 {
        didSet { engineBody?.linearDamping = Float(damping) }
    }

    public var angularDamping: CGFloat = 0.1 {
        didSet { engineBody?.angularDamping = Float(angularDamping) }
    }

    // Kept, not used; see the type's notes.
    public var charge: CGFloat = 0
    public var momentOfInertia = SCNVector3(1, 1, 1)
    public var usesDefaultMomentOfInertia = true
    public var centerOfMassOffset = SCNVector3(0, 0, 0)
    public var velocityFactor = SCNVector3(1, 1, 1)
    public var angularVelocityFactor = SCNVector3(1, 1, 1)
    public var linearRestingThreshold: CGFloat = 0.1
    public var angularRestingThreshold: CGFloat = 0.1

    // MARK: Motion

    private var storedVelocity = SIMD3<Float>.zero
    private var storedAngularVelocity = SIMD3<Float>.zero

    /// Units a second, in the scene's space.
    public var velocity: SCNVector3 {
        get { SCNVector3(engineBody?.linearVelocity ?? storedVelocity) }
        set {
            storedVelocity = SIMD3(newValue)
            engineBody?.linearVelocity = storedVelocity
        }
    }

    /// An axis (x, y, z) and the radians a second it turns about it (w).
    public var angularVelocity: SCNVector4 {
        get {
            let spin = engineBody?.angularVelocity ?? storedAngularVelocity
            let rate = spin.length
            let axis = rate > 0 ? spin / rate : SIMD3<Float>(0, 1, 0)
            return SCNVector4(SIMD4(axis, rate))
        }
        set {
            let value = SIMD4<Float>(newValue)
            let axis = SIMD3(value.x, value.y, value.z)
            storedAngularVelocity = axis.length > 0 ? axis.normalized * value.w : .zero
            engineBody?.angularVelocity = storedAngularVelocity
        }
    }

    public var isAffectedByGravity = true {
        didSet { engineBody?.gravityScale = isAffectedByGravity ? 1 : 0 }
    }

    /// Whether it may rest, and stop being simulated, once still.
    public var allowsResting = true {
        didSet { engineBody?.isSleepEnabled = allowsResting }
    }

    /// Whether it's resting.
    public var isResting: Bool {
        engineBody.map { !$0.isAwake } ?? false
    }

    /// Puts it to rest, or wakes it.
    public func setResting(_ resting: Bool) {
        engineBody?.isAwake = !resting
    }

    /// Above 0, the body is checked continuously against other moving bodies, as fast small things need.
    public var continuousCollisionDetectionThreshold: CGFloat = 0 {
        didSet { engineBody?.isBullet = continuousCollisionDetectionThreshold > 0 }
    }

    // MARK: Categories

    private var storedCategoryBitMask: Int?

    /// The categories it's in: `default` for dynamic and kinematic bodies, `static` for static ones, unless set.
    public var categoryBitMask: Int {
        get { storedCategoryBitMask ?? Int(bitPattern: type == .static ? SCNPhysicsCollisionCategory.static.rawValue : SCNPhysicsCollisionCategory.default.rawValue) }
        set {
            storedCategoryBitMask = newValue
            applyFilter()
        }
    }

    /// The categories it collides with: all unless set.
    public var collisionBitMask: Int = -1 {
        didSet { applyFilter() }
    }

    /// The categories whose contacts with it the world's contact delegate hears of: none unless set.
    public var contactTestBitMask: Int = 0

    // MARK: Forces

    /// A force through the centre of mass for the next step, in the scene's space; or a change of momentum at once.
    public func applyForce(_ direction: SCNVector3, asImpulse impulse: Bool) {
        guard let body = engineBody else { return }
        if impulse { body.applyImpulse(SIMD3(direction)) } else { body.applyForce(SIMD3(direction)) }
    }

    /// A force at a point in the node's space, turning the body as well as pushing it.
    public func applyForce(_ direction: SCNVector3, at position: SCNVector3, asImpulse impulse: Bool) {
        guard let body = engineBody, let node else { return }
        let point = node.sceneGraphNode.worldTransform.transformPoint(SIMD3(position))
        if impulse { body.applyImpulse(SIMD3(direction), at: point) } else { body.applyForce(SIMD3(direction), at: point) }
    }

    /// A torque about an axis (x, y, z) of a size (w).
    public func applyTorque(_ torque: SCNVector4, asImpulse impulse: Bool) {
        guard let body = engineBody else { return }
        let value = SIMD4<Float>(torque)
        let axis = SIMD3(value.x, value.y, value.z)
        guard axis.length > 0 else { return }
        let vector = axis.normalized * value.w
        if impulse { body.applyAngularImpulse(vector) } else { body.applyTorque(vector) }
    }

    /// Kept for SceneKit's code; see the type's notes.
    public func clearAllForces() {}

    /// Moves the body to where its node is now, stopping it.
    public func resetTransform() {
        guard let body = engineBody, let node else { return }
        let placed = Self.place(of: node)
        body.transform = placed
        body.linearVelocity = .zero
        body.angularVelocity = .zero
        lastPlaced = placed
    }

    // MARK: Joining a world

    /// Where a node is in the scene, as a body is: unscaled.
    static func place(of node: SCNNode) -> Transform {
        let world = Transform(matrix: node.sceneGraphNode.worldTransform)
        return Transform(rotation: world.rotation, translation: world.translation)
    }

    /// Makes the Box3D body for the node in a world.
    func join(_ world: SCNPhysicsWorld, on node: SCNNode) {
        leaveWorld()
        let shape = physicsShape ?? node.geometry.map {
            let scale = Transform(matrix: node.sceneGraphNode.worldTransform).scale
            return SCNPhysicsShape(geometry: $0, options: [
                .type: type == .static ? SCNPhysicsShape.ShapeType.concavePolyhedron : .convexHull,
                .scale: scale,
            ])
        }
        let geometries = shape?.geometries(for: type) ?? []
        let material = PhysicsMaterial(friction: Float(friction), restitution: Float(restitution),
                                       density: 1, rollingResistance: Float(rollingFriction))
        let graphNode = node.sceneGraphNode
        // A node with neither shape nor geometry gets a body without shapes, which nothing touches.
        let body = graphNode.makePhysicsBody(in: world.engine, type: type.engineType,
                                             shape: geometries.first, material: material)
        for geometry in geometries.dropFirst() {
            body.addShape(geometry, material: material)
        }
        engineBody = body
        self.world = world
        self.node = node
        body.linearDamping = Float(damping)
        body.angularDamping = Float(angularDamping)
        body.gravityScale = isAffectedByGravity ? 1 : 0
        body.isSleepEnabled = allowsResting
        body.isBullet = continuousCollisionDetectionThreshold > 0
        if type == .dynamic {
            body.linearVelocity = storedVelocity
            body.angularVelocity = storedAngularVelocity
        }
        applyMass()
        applyFilter()
        lastPlaced = body.transform
    }

    /// Takes the Box3D body out of its world, keeping what it was doing for when it joins another.
    func leaveWorld() {
        guard let body = engineBody else { return }
        storedVelocity = body.linearVelocity
        storedAngularVelocity = body.angularVelocity
        node?.sceneGraphNode.removePhysicsBody()
        world?.forget(self)
        engineBody = nil
        world = nil
        lastPlaced = nil
    }

    private func applyMass() {
        guard let body = engineBody, type == .dynamic, mass > 0 else { return }
        let current = body.mass
        guard current > 0 else { return }
        let factor = Float(mass) / current
        for shape in body.shapes {
            shape.density *= factor
        }
    }

    private func applyFilter() {
        guard let body = engineBody else { return }
        let filter = PhysicsCollisionFilter(
            categoryBits: UInt64(bitPattern: Int64(categoryBitMask)),
            maskBits: UInt64(bitPattern: Int64(collisionBitMask))
        )
        for shape in body.shapes {
            shape.collisionFilter = filter
        }
    }
}

// MARK: - Nodes

extension SCNNode {

    private static let physicsBodyKey = "SceneSCNPhysics.physicsBody"

    /// The node's rigid body; see `SCNPhysicsBody` on when it joins the scene's world. A body on another node moves
    /// to this one.
    public var physicsBody: SCNPhysicsBody? {
        get { attachments[Self.physicsBodyKey] as? SCNPhysicsBody }
        set {
            let old = physicsBody
            guard old !== newValue else { return }
            old?.leaveWorld()
            old?.node = nil
            if let newValue, let previous = newValue.node, previous !== self {
                previous.physicsBody = nil
            }
            newValue?.leaveWorld()
            newValue?.node = self
            attachments[Self.physicsBodyKey] = newValue
        }
    }
}
#endif
