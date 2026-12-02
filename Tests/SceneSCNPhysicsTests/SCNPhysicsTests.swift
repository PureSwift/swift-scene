#if canImport(CBox3D)
import Foundation
import Testing
@testable import SceneSCNPhysics
import SceneSCN
import SceneCore
import SceneGraph
import ScenePhysics

/// A scene with a static floor at y = 0.
private struct Stage {
    let scene = SCNScene()
    let floor: SCNNode

    init() {
        floor = SCNNode(geometry: SCNBox(width: 20, height: 1, length: 20, chamferRadius: 0))
        floor.name = "floor"
        floor.simdPosition = SIMD3(0, -0.5, 0)
        floor.physicsBody = .static()
        scene.rootNode.addChildNode(floor)
    }

    @discardableResult
    func ball(at position: SIMD3<Float>, radius: CGFloat = 0.5, name: String = "ball",
              type: SCNPhysicsBodyType = .dynamic) -> SCNNode {
        let node = SCNNode(geometry: SCNSphere(radius: radius))
        node.name = name
        node.simdPosition = position
        node.physicsBody = SCNPhysicsBody(type: type, shape: nil)
        scene.rootNode.addChildNode(node)
        return node
    }

    func run(seconds: Double) {
        let frames = Int((seconds * 60).rounded())
        for _ in 0..<frames {
            scene.sceneGraphScene.update(by: .microseconds(16_667))
        }
    }
}

private final class ContactLog: SCNPhysicsContactDelegate {
    var begun: [SCNPhysicsContact] = []
    var ended: [SCNPhysicsContact] = []

    func physicsWorld(_ world: SCNPhysicsWorld, didBegin contact: SCNPhysicsContact) { begun.append(contact) }

    func physicsWorld(_ world: SCNPhysicsWorld, didEnd contact: SCNPhysicsContact) { ended.append(contact) }
}

@Suite("SceneKit physics")
struct SCNPhysicsTests {

    @Test("A scene with a body gets a world without asking for one")
    func automaticWorld() {
        let stage = Stage()
        let ball = stage.ball(at: SIMD3(0, 5, 0))
        stage.run(seconds: 0.5)
        #expect(stage.scene.existingPhysicsWorld != nil)
        #expect(ball.simdPosition.y < 5)
    }

    @Test("A ball falls and rests on the floor")
    func fallsOntoFloor() {
        let stage = Stage()
        let ball = stage.ball(at: SIMD3(0, 3, 0))
        _ = stage.scene.physicsWorld
        stage.run(seconds: 3)
        #expect(abs(ball.simdPosition.y - 0.5) < 0.05)
        #expect(stage.floor.simdPosition == SIMD3(0, -0.5, 0))
    }

    @Test("Gravity and speed are the world's")
    func gravityAndSpeed() {
        let stage = Stage()
        let ball = stage.ball(at: SIMD3(0, 3, 0))
        let world = stage.scene.physicsWorld
        world.gravity = SCNVector3(0, 0, 0)
        stage.run(seconds: 1)
        #expect(abs(ball.simdPosition.y - 3) < 1e-3)
        world.gravity = SCNVector3(0, -9.8, 0)
        world.speed = 0
        stage.run(seconds: 1)
        #expect(abs(ball.simdPosition.y - 3) < 1e-3)
    }

    @Test("A body not affected by gravity floats")
    func noGravity() {
        let stage = Stage()
        let ball = stage.ball(at: SIMD3(0, 3, 0))
        ball.physicsBody?.isAffectedByGravity = false
        _ = stage.scene.physicsWorld
        stage.run(seconds: 1)
        #expect(abs(ball.simdPosition.y - 3) < 1e-3)
    }

    @Test("A body whose collision mask leaves out the floor falls through it")
    func collisionMask() {
        let stage = Stage()
        let ball = stage.ball(at: SIMD3(0, 2, 0))
        ball.physicsBody?.collisionBitMask = Int(SCNPhysicsCollisionCategory.default.rawValue)
        _ = stage.scene.physicsWorld
        stage.run(seconds: 2)
        #expect(ball.simdPosition.y < -1)
    }

    @Test("The delegate hears of contacts the masks ask for")
    func contacts() {
        let stage = Stage()
        let ball = stage.ball(at: SIMD3(0, 1, 0))
        let quiet = stage.ball(at: SIMD3(3, 1, 0), name: "quiet")
        ball.physicsBody?.contactTestBitMask = Int(SCNPhysicsCollisionCategory.static.rawValue)
        // No bounce, so it meets the floor once.
        ball.physicsBody?.restitution = 0
        stage.floor.physicsBody?.restitution = 0
        let log = ContactLog()
        stage.scene.physicsWorld.contactDelegate = log
        stage.run(seconds: 1.5)
        #expect(log.begun.count == 1)
        let contact = try! #require(log.begun.first)
        let nodes = Set([contact.nodeA.name, contact.nodeB.name].compactMap { $0 })
        #expect(nodes == ["ball", "floor"])
        #expect(abs(contact.simdContactPoint.y) < 0.1)
        #expect(abs(abs(contact.simdContactNormal.y) - 1) < 0.01)
        #expect(contact.collisionImpulse > 0)
        #expect(quiet.simdPosition.y < 0.6)

        // Lifted off the floor, the contact ends.
        ball.physicsBody?.velocity = SCNVector3(0, 8, 0)
        stage.run(seconds: 0.3)
        #expect(log.ended.count == 1)
    }

    @Test("A ray meets the bodies on a segment")
    func rayTest() {
        let stage = Stage()
        stage.ball(at: SIMD3(0, 2, 0), type: .static)
        stage.ball(at: SIMD3(0, 5, 0), name: "high", type: .static)
        let world = stage.scene.physicsWorld
        let from = SCNVector3(0, 10, 0), to = SCNVector3(0, -10, 0)

        let first = world.rayTestWithSegment(from: from, to: to)
        #expect(first.map(\.node.name) == ["high"])
        #expect(abs(first[0].simdWorldCoordinates.y - 5.5) < 1e-3)
        #expect(abs(first[0].simdWorldNormal.y - 1) < 1e-3)

        let all = world.rayTestWithSegment(from: from, to: to, options: [.searchMode: SCNPhysicsWorld.TestSearchMode.all])
        #expect(all.map(\.node.name) == ["high", "ball", "floor"])

        let floorOnly = world.rayTestWithSegment(from: from, to: to, options: [
            .searchMode: SCNPhysicsWorld.TestSearchMode.all.rawValue,
            .collisionBitMask: Int(SCNPhysicsCollisionCategory.static.rawValue),
        ])
        #expect(floorOnly.map(\.node.name).count == 3)

        let none = world.rayTestWithSegment(from: SCNVector3(9, 10, 9), to: SCNVector3(9, 1, 9))
        #expect(none.isEmpty)
    }

    @Test("A ray test picks bodies by category")
    func rayCategories() {
        let stage = Stage()
        let ball = stage.ball(at: SIMD3(0, 2, 0), type: .static)
        ball.physicsBody?.categoryBitMask = 4
        let world = stage.scene.physicsWorld
        let hits = world.rayTestWithSegment(from: SCNVector3(0, 10, 0), to: SCNVector3(0, -10, 0), options: [
            .collisionBitMask: SCNPhysicsCollisionCategory.static.rawValue,
        ])
        #expect(hits.map(\.node.name) == ["floor"])
    }

    @Test("A kinematic body moved by its node pushes a dynamic one")
    func kinematicPush() {
        let stage = Stage()
        let pusher = stage.ball(at: SIMD3(-3, 0.5, 0), name: "pusher", type: .kinematic)
        let ball = stage.ball(at: SIMD3(0, 0.5, 0))
        _ = stage.scene.physicsWorld
        stage.run(seconds: 0.2)
        for frame in 1...60 {
            pusher.simdPosition = SIMD3(-3 + Float(frame) * 0.05, 0.5, 0)
            stage.scene.sceneGraphScene.update(by: .microseconds(16_667))
        }
        #expect(ball.simdPosition.x > 0.5)
        #expect(abs(pusher.simdPosition.x) < 1e-3)
    }

    @Test("Setting a dynamic body's node moves the body")
    func teleport() {
        let stage = Stage()
        let ball = stage.ball(at: SIMD3(0, 0.5, 0))
        _ = stage.scene.physicsWorld
        stage.run(seconds: 0.5)
        ball.simdPosition = SIMD3(5, 0.5, 0)
        stage.run(seconds: 0.5)
        #expect(abs(ball.simdPosition.x - 5) < 0.05)
        #expect(abs(ball.simdPosition.y - 0.5) < 0.05)
    }

    @Test("Impulses change velocity by mass")
    func impulse() {
        let stage = Stage()
        let light = stage.ball(at: SIMD3(0, 3, 0))
        let heavy = stage.ball(at: SIMD3(3, 3, 0), name: "heavy")
        light.physicsBody?.isAffectedByGravity = false
        heavy.physicsBody?.isAffectedByGravity = false
        light.physicsBody?.damping = 0
        heavy.physicsBody?.damping = 0
        heavy.physicsBody?.mass = 4
        _ = stage.scene.physicsWorld
        stage.run(seconds: 0.1)
        #expect(abs((heavy.physicsBody?.engineBody?.mass ?? 0) - 4) < 1e-3)
        light.physicsBody?.applyForce(SCNVector3(2, 0, 0), asImpulse: true)
        heavy.physicsBody?.applyForce(SCNVector3(2, 0, 0), asImpulse: true)
        #expect(abs(Float(light.physicsBody!.velocity.x) - 2) < 1e-3)
        #expect(abs(Float(heavy.physicsBody!.velocity.x) - 0.5) < 1e-3)
    }

    @Test("A hinge holds a body to the world")
    func hinge() {
        let stage = Stage()
        let bar = SCNNode(geometry: SCNBox(width: 2, height: 0.2, length: 0.2, chamferRadius: 0))
        bar.simdPosition = SIMD3(1, 5, 0)
        bar.physicsBody = .dynamic()
        stage.scene.rootNode.addChildNode(bar)
        let world = stage.scene.physicsWorld
        let joint = SCNPhysicsHingeJoint(body: bar.physicsBody!, axis: SCNVector3(0, 0, 1), anchor: SCNVector3(-1, 0, 0))
        world.addBehavior(joint)
        stage.run(seconds: 1)
        #expect(joint.joint != nil)
        // It swings down about (0, 5, 0) without falling.
        let end = bar.simdConvertPosition(SIMD3(-1, 0, 0), to: nil)
        #expect((end - SIMD3(0, 5, 0)).length < 0.05)
        #expect(bar.simdPosition.y < 5)
        #expect(abs(bar.simdPosition.z) < 1e-3)

        // Let go, its end leaves the hinge.
        world.removeBehavior(joint)
        #expect(joint.joint == nil)
        stage.run(seconds: 0.5)
        #expect((bar.simdConvertPosition(SIMD3(-1, 0, 0), to: nil) - SIMD3(0, 5, 0)).length > 0.3)
    }

    @Test("A ball socket ties two bodies together")
    func ballSocket() {
        let stage = Stage()
        let a = stage.ball(at: SIMD3(0, 4, 0), name: "a", type: .static)
        let b = stage.ball(at: SIMD3(0, 3, 0), name: "b")
        let world = stage.scene.physicsWorld
        world.addBehavior(SCNPhysicsBallSocketJoint(
            bodyA: a.physicsBody!, anchorA: SCNVector3(0, -0.5, 0),
            bodyB: b.physicsBody!, anchorB: SCNVector3(0, 0.5, 0)
        ))
        stage.run(seconds: 1)
        #expect(abs(b.simdPosition.y - 3) < 0.05)
    }

    @Test("A body leaves the world with its node")
    func leaves() {
        let stage = Stage()
        let ball = stage.ball(at: SIMD3(0, 3, 0))
        let world = stage.scene.physicsWorld
        stage.run(seconds: 0.1)
        let engine = try! #require(ball.physicsBody?.engineBody)
        #expect(engine.isValid)
        ball.removeFromParentNode()
        stage.run(seconds: 0.1)
        #expect(!engine.isValid)
        #expect(world.rayTestWithSegment(from: SCNVector3(0, 10, 0), to: SCNVector3(0, 1, 0)).isEmpty)

        stage.scene.rootNode.addChildNode(ball)
        stage.run(seconds: 0.1)
        #expect(ball.physicsBody?.engineBody?.isValid == true)
    }

    @Test("A body moves to the node it's set on")
    func moveBody() {
        let first = SCNNode(), second = SCNNode()
        let body = SCNPhysicsBody.dynamic()
        first.physicsBody = body
        second.physicsBody = body
        #expect(first.physicsBody == nil)
        #expect(second.physicsBody === body)
        #expect(body.node === second)
    }

    @Test("Category masks default by type")
    func categoryDefaults() {
        #expect(SCNPhysicsBody.dynamic().categoryBitMask == 1)
        #expect(SCNPhysicsBody.kinematic().categoryBitMask == 1)
        #expect(SCNPhysicsBody.static().categoryBitMask == 2)
        #expect(SCNPhysicsBody.dynamic().collisionBitMask == -1)
        #expect(SCNPhysicsBody.dynamic().contactTestBitMask == 0)
    }

    @Test("Shapes come from geometry and nodes")
    func shapes() {
        let box = SCNPhysicsShape(geometry: SCNBox(width: 1, height: 2, length: 3, chamferRadius: 0))
        #expect(box.parts.count == 1)
        let parent = SCNNode(geometry: SCNSphere(radius: 1))
        let child = SCNNode(geometry: SCNBox(width: 1, height: 1, length: 1, chamferRadius: 0))
        child.simdPosition = SIMD3(2, 0, 0)
        parent.addChildNode(child)
        let compound = SCNPhysicsShape(node: parent)
        #expect(compound.parts.count == 2)
        let pyramid = SCNPhysicsShape(geometry: SCNPyramid(width: 1, height: 1, length: 1),
                                      options: [.type: SCNPhysicsShape.ShapeType.concavePolyhedron])
        #expect(pyramid.geometries(for: .static).count == 1)
        #expect(pyramid.geometries(for: .dynamic).count == 1)
    }
}
#endif
