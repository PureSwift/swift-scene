#if canImport(CBox3D)
import Foundation
import SceneCore
import SceneGraph
import SceneSCN
import ScenePhysics

/// Where two bodies began or stopped touching, as SceneKit's `SCNPhysicsContact`.
public final class SCNPhysicsContact: NSObject {

    public let nodeA: SCNNode
    public let nodeB: SCNNode

    /// The middle of the points where they touch, in the scene's space; zero for a contact that ended.
    public let simdContactPoint: SIMD3<Float>

    /// From A toward B; zero for a contact that ended.
    public let simdContactNormal: SIMD3<Float>

    /// The impulse that pushed them apart over the step.
    public let collisionImpulse: CGFloat

    /// How far they overlap; 0 when they only touch.
    public let penetrationDistance: CGFloat

    /// Always 0: Box3D's shapes aren't in slices.
    public let sliceIndex: Int = 0

    init(nodeA: SCNNode, nodeB: SCNNode, point: SIMD3<Float> = .zero, normal: SIMD3<Float> = .zero,
         impulse: Float = 0, penetration: Float = 0) {
        self.nodeA = nodeA
        self.nodeB = nodeB
        self.simdContactPoint = point
        self.simdContactNormal = normal
        self.collisionImpulse = CGFloat(impulse)
        self.penetrationDistance = CGFloat(penetration)
        super.init()
    }

    public var contactPoint: SCNVector3 { SCNVector3(simdContactPoint) }

    public var contactNormal: SCNVector3 { SCNVector3(simdContactNormal) }
}

/// Hears of contacts, as SceneKit's `SCNPhysicsContactDelegate`: those between bodies where one's category is in the
/// other's `contactTestBitMask`. Every method is optional; `didUpdate` isn't called.
public protocol SCNPhysicsContactDelegate: AnyObject {

    func physicsWorld(_ world: SCNPhysicsWorld, didBegin contact: SCNPhysicsContact)

    func physicsWorld(_ world: SCNPhysicsWorld, didUpdate contact: SCNPhysicsContact)

    func physicsWorld(_ world: SCNPhysicsWorld, didEnd contact: SCNPhysicsContact)
}

public extension SCNPhysicsContactDelegate {

    func physicsWorld(_ world: SCNPhysicsWorld, didBegin contact: SCNPhysicsContact) {}

    func physicsWorld(_ world: SCNPhysicsWorld, didUpdate contact: SCNPhysicsContact) {}

    func physicsWorld(_ world: SCNPhysicsWorld, didEnd contact: SCNPhysicsContact) {}
}

/// A scene's simulation, as SceneKit's `SCNPhysicsWorld`, over a ScenePhysics world.
///
/// It runs with the scene's updates, after actions and constraints. Each update it takes in the bodies of nodes that
/// joined the scene, lets go of those that left, moves static and kinematic bodies to their nodes, and moves a
/// dynamic body to its node where the node was moved by other means than the simulation. It then steps in
/// `timeStep`s, at `speed`, and moves each dynamic body's node to it.
public final class SCNPhysicsWorld: NSObject, SceneSystem {

    /// The ScenePhysics world it simulates in.
    public let engine = PhysicsWorld()

    private weak var scene: SCNScene?

    /// The bodies in the world, by their Box3D bodies.
    private var bodies: [ObjectIdentifier: SCNPhysicsBody] = [:]

    /// The time not yet simulated.
    private var pending: Double = 0

    /// A static body at the origin, for joints that hold a body to the world.
    private(set) lazy var worldAnchor: PhysicsBody = engine.addBody(PhysicsBodyDescriptor(type: .static))

    init(scene: SCNScene) {
        self.scene = scene
        super.init()
    }

    public var gravity: SCNVector3 {
        get { SCNVector3(engine.gravity) }
        set { engine.gravity = SIMD3(newValue) }
    }

    /// How fast time runs in the simulation: 2 is twice as fast; 0 holds it still.
    public var speed: CGFloat = 1

    /// Seconds each step simulates.
    public var timeStep: TimeInterval = 1.0 / 60

    public weak var contactDelegate: (any SCNPhysicsContactDelegate)?

    // MARK: Behaviors

    public private(set) var allBehaviors: [SCNPhysicsBehavior] = []

    /// Adds a joint, made in Box3D once both its bodies are in the world.
    public func addBehavior(_ behavior: SCNPhysicsBehavior) {
        guard !allBehaviors.contains(where: { $0 === behavior }) else { return }
        allBehaviors.append(behavior)
        behavior.connect(in: self)
    }

    public func removeBehavior(_ behavior: SCNPhysicsBehavior) {
        allBehaviors.removeAll { $0 === behavior }
        behavior.disconnect()
    }

    public func removeAllBehaviors() {
        allBehaviors.forEach { $0.disconnect() }
        allBehaviors.removeAll()
    }

    /// Kept for SceneKit's code: masks set on bodies take effect at once.
    public func updateCollisionPairs() {}

    // MARK: Ray tests

    /// An option for a ray test, as SceneKit's.
    public struct TestOption: RawRepresentable, Hashable, Sendable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }

        /// The categories a body must be in to be hit: all by default.
        public static let collisionBitMask = TestOption(rawValue: "collisionBitMask")
        /// A `TestSearchMode`, or its raw value: `any` by default.
        public static let searchMode = TestOption(rawValue: "results")
        /// Kept for SceneKit's code: Box3D's rays meet faces from either side.
        public static let backfaceCulling = TestOption(rawValue: "backfaceCulling")
    }

    /// Which hits a ray test gives back, as SceneKit's.
    public enum TestSearchMode: String, Sendable {
        /// One hit, the first found: the nearest, with Box3D.
        case any
        case closest
        case all
    }

    /// The bodies a segment between two points in the scene meets, nearest first.
    public func rayTestWithSegment(from origin: SCNVector3, to dest: SCNVector3,
                                   options: [TestOption: Any]? = nil) -> [SCNHitTestResult] {
        prepare()
        let mode: TestSearchMode = switch options?[.searchMode] {
        case let mode as TestSearchMode: mode
        case let raw as String: TestSearchMode(rawValue: raw) ?? .any
        default: .any
        }
        let categories: UInt64 = switch options?[.collisionBitMask] {
        case let mask as Int: UInt64(bitPattern: Int64(mask))
        case let mask as UInt: UInt64(mask)
        default: .max
        }
        let start = SIMD3<Float>(origin), end = SIMD3<Float>(dest)
        let hits = engine.castRay(from: start, along: end - start, categories: categories, all: mode == .all)
        return hits.compactMap { hit in
            guard let body = bodies[ObjectIdentifier(hit.body)], let node = body.node else { return nil }
            let model = node.sceneGraphNode.worldTransform
            let inverse = model.inverse ?? .identity
            return SCNHitTestResult(
                node: node, geometryIndex: 0, faceIndex: 0,
                localCoordinates: inverse.transformPoint(hit.point),
                localNormal: inverse.transformDirection(hit.normal).normalized,
                modelTransform: model, distance: hit.fraction, coordinates: { _ in nil }
            )
        }
    }

    // MARK: Simulating

    /// Brings the bodies in line with the scene's nodes.
    func prepare() {
        guard let scene else { return }
        var present = Set<ObjectIdentifier>()
        scene.rootNode.enumerateHierarchy { node, _ in
            guard let body = node.physicsBody else { return }
            if body.world !== self || body.engineBody?.isValid != true {
                body.join(self, on: node)
                if let engine = body.engineBody { bodies[ObjectIdentifier(engine)] = body }
            }
            if let engine = body.engineBody { present.insert(ObjectIdentifier(engine)) }
        }
        for (key, body) in bodies where !present.contains(key) {
            body.leaveWorld()
        }
        for behavior in allBehaviors {
            behavior.connect(in: self)
        }
    }

    /// Forgets a body that left.
    func forget(_ body: SCNPhysicsBody) {
        bodies = bodies.filter { $0.value !== body }
    }

    public func update(_ scene: Scene, by delta: Duration) {
        prepare()
        guard speed > 0, timeStep > 0 else { return }
        let (seconds, attoseconds) = delta.components
        pending += (Double(seconds) + Double(attoseconds) * 1e-18) * Double(speed)
        // At most a few steps a frame, so a long pause doesn't stall the next frame.
        var steps = 0
        while pending >= timeStep, steps < 8 {
            pending -= timeStep
            steps += 1
            step(Float(timeStep))
        }
        if steps == 8 { pending = 0 }
    }

    private func step(_ seconds: Float) {
        for body in bodies.values {
            guard let engine = body.engineBody, let node = body.node else { continue }
            let place = SCNPhysicsBody.place(of: node)
            switch body.type {
            case .static:
                if !Self.same(place, body.lastPlaced) { engine.transform = place }
            case .kinematic:
                engine.move(to: place, over: seconds)
            case .dynamic:
                // The node was moved other than by the simulation: the body goes with it.
                if !Self.same(place, body.lastPlaced) { engine.transform = place }
            }
        }
        engine.step(seconds: seconds)
        if let store = scene?.rootNode.sceneGraphNode.store {
            engine.writeTransforms(to: store)
        }
        for body in bodies.values {
            guard let node = body.node else { continue }
            body.lastPlaced = SCNPhysicsBody.place(of: node)
        }
        reportContacts()
    }

    private static func same(_ a: Transform, _ b: Transform?) -> Bool {
        guard let b else { return false }
        return (a.translation - b.translation).length < 1e-5 && abs(abs(a.rotation.vector.dot(b.rotation.vector)) - 1) < 1e-6
    }

    private func reportContacts() {
        guard let delegate = contactDelegate else { return }
        func pair(_ a: PhysicsBody, _ b: PhysicsBody) -> (SCNPhysicsBody, SCNNode, SCNPhysicsBody, SCNNode)? {
            guard let bodyA = bodies[ObjectIdentifier(a)], let nodeA = bodyA.node,
                  let bodyB = bodies[ObjectIdentifier(b)], let nodeB = bodyB.node else { return nil }
            let tested = bodyA.categoryBitMask & bodyB.contactTestBitMask != 0
                || bodyB.categoryBitMask & bodyA.contactTestBitMask != 0
            return tested ? (bodyA, nodeA, bodyB, nodeB) : nil
        }
        for contact in engine.contactsBegunWithDetails {
            guard let (_, nodeA, _, nodeB) = pair(contact.bodyA, contact.bodyB) else { continue }
            delegate.physicsWorld(self, didBegin: SCNPhysicsContact(
                nodeA: nodeA, nodeB: nodeB, point: contact.point, normal: contact.normal,
                impulse: contact.impulse, penetration: contact.penetration
            ))
        }
        for (a, b) in engine.contactsEnded {
            guard let (_, nodeA, _, nodeB) = pair(a, b) else { continue }
            delegate.physicsWorld(self, didEnd: SCNPhysicsContact(nodeA: nodeA, nodeB: nodeB))
        }
    }
}

// MARK: - Scenes

extension SCNScene {

    /// The scene's simulation, stepped as the scene updates. It's made the first time it's asked for, or at the
    /// scene's first update with a body in it, which it then simulates from the next.
    public var physicsWorld: SCNPhysicsWorld {
        existingPhysicsWorld ?? {
            let world = SCNPhysicsWorld(scene: self)
            sceneGraphScene.systems.append(world)
            return world
        }()
    }

    var existingPhysicsWorld: SCNPhysicsWorld? {
        sceneGraphScene.systems.lazy.compactMap { $0 as? SCNPhysicsWorld }.first
    }
}

extension SCNPhysicsWorld {

    /// Gives every scene with a body a world, once the first body is made.
    static let sceneHook: Void = SCNScene.setUpdateHook("SceneSCNPhysics.physicsWorld") { scene in
        guard scene.existingPhysicsWorld == nil else { return }
        var hasBody = false
        scene.rootNode.enumerateHierarchy { node, stop in
            if node.physicsBody != nil {
                hasBody = true
                stop.pointee = true
            }
        }
        if hasBody { _ = scene.physicsWorld }
    }
}
#endif
