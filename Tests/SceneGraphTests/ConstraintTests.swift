import Testing
import SceneCore
@testable import SceneGraph

@Suite struct ConstraintTests {
    private func close(_ a: SIMD3<Float>, _ b: SIMD3<Float>, tolerance: Float = 1e-4) -> Bool {
        (a - b).length < tolerance
    }

    private func step(_ scene: Scene, frames: Int = 1) {
        for _ in 0..<frames { scene.update(by: .milliseconds(16)) }
    }

    @Test func lookAtPointsLocalFrontAtTarget() {
        let scene = Scene()
        let target = Node(name: "target")
        target.position = SIMD3(3, 0, -4)
        let node = Node(name: "node")
        node.position = SIMD3(0, 0, 0)
        node.scale = SIMD3(2, 2, 2)
        node.constraints = [LookAtConstraint(target: target)]
        scene.rootNode.addChild(target)
        scene.rootNode.addChild(node)
        step(scene)
        let forward = node.worldTransform.transformDirection(SIMD3(0, 0, -1)).normalized
        #expect(close(forward, SIMD3<Float>(3, 0, -4).normalized))
        #expect(close(node.worldPosition, .zero))
        #expect(abs(node.scale.x - 2) < 1e-4)
    }

    @Test func lookAtHonorsLocalFront() {
        let scene = Scene()
        let target = Node()
        target.position = SIMD3(0, 5, 0)
        let node = Node()
        let constraint = LookAtConstraint(target: target)
        constraint.localFront = SIMD3(1, 0, 0)
        node.constraints = [constraint]
        scene.rootNode.addChild(target)
        scene.rootNode.addChild(node)
        step(scene)
        #expect(close(node.worldTransform.transformDirection(SIMD3(1, 0, 0)).normalized, SIMD3(0, 1, 0)))
    }

    @Test func distanceClampsIntoRange() {
        let scene = Scene()
        let target = Node()
        let node = Node()
        node.position = SIMD3(10, 0, 0)
        let constraint = DistanceConstraint(target: target)
        constraint.minimumDistance = 1
        constraint.maximumDistance = 4
        node.constraints = [constraint]
        scene.rootNode.addChild(target)
        scene.rootNode.addChild(node)
        step(scene)
        #expect(close(node.worldPosition, SIMD3(4, 0, 0)))
        node.position = SIMD3(0.25, 0, 0)
        step(scene)
        #expect(close(node.worldPosition, SIMD3(1, 0, 0)))
        node.position = SIMD3(2, 0, 0)
        step(scene)
        #expect(close(node.worldPosition, SIMD3(2, 0, 0)))
    }

    @Test func billboardFacesCameraAndYOnlyStaysUpright() {
        let scene = Scene()
        let camera = Node()
        camera.camera = Camera()
        camera.position = SIMD3(0, 10, 10)
        let node = Node()
        let constraint = BillboardConstraint()
        node.constraints = [constraint]
        scene.rootNode.addChild(camera)
        scene.rootNode.addChild(node)
        step(scene)
        // A billboard's +z faces the camera.
        #expect(close(node.worldTransform.transformDirection(SIMD3(0, 0, 1)).normalized, SIMD3<Float>(0, 10, 10).normalized))
        constraint.freeAxes = .y
        node.transform = .identity
        step(scene)
        #expect(close(node.worldTransform.transformDirection(SIMD3(0, 1, 0)).normalized, SIMD3(0, 1, 0)))
        #expect(close(node.worldTransform.transformDirection(SIMD3(0, 0, 1)).normalized, SIMD3(0, 0, 1)))
    }

    @Test func influenceBlendsAndZeroDisables() {
        let scene = Scene()
        let target = Node()
        let node = Node()
        node.position = SIMD3(10, 0, 0)
        let constraint = DistanceConstraint(target: target)
        constraint.maximumDistance = 4
        node.constraints = [constraint]
        scene.rootNode.addChild(target)
        scene.rootNode.addChild(node)
        constraint.influence = 0
        step(scene)
        #expect(close(node.worldPosition, SIMD3(10, 0, 0)))
        constraint.influence = 0.5
        step(scene)
        #expect(close(node.worldPosition, SIMD3(7, 0, 0)))
    }

    @Test func transformConstraintInParentSpaceAndOrder() {
        let scene = Scene()
        let parent = Node()
        parent.position = SIMD3(0, 100, 0)
        let node = Node()
        node.position = SIMD3(1, 2, 3)
        // Later constraints see the earlier one's result.
        node.constraints = [
            TransformConstraint(inWorldSpace: false, .position { _, p in SIMD3(p.x, 0, p.z) }),
            TransformConstraint(inWorldSpace: false, .position { _, p in p + SIMD3(10, 0, 0) })]
        scene.rootNode.addChild(parent)
        parent.addChild(node)
        step(scene)
        #expect(close(node.position, SIMD3(11, 0, 3)))
        #expect(close(node.worldPosition, SIMD3(11, 100, 3)))
    }

    @Test func accelerationLimitsSpeed() {
        let scene = Scene()
        let node = Node()
        let constraint = AccelerationConstraint()
        constraint.maximumLinearVelocity = 1
        constraint.maximumLinearAcceleration = 1000
        constraint.damping = 0
        node.constraints = [constraint]
        scene.rootNode.addChild(node)
        step(scene)
        node.position = SIMD3(100, 0, 0)
        step(scene)
        // One 16 ms update at most 1 unit/s.
        #expect(node.worldPosition.x > 0 && node.worldPosition.x <= 0.0161)
    }

    @Test func constraintsRunAfterActionsParentsFirst() {
        let scene = Scene()
        let parent = Node()
        let child = Node()
        child.position = SIMD3(0, 0, -2)
        parent.constraints = [TransformConstraint(inWorldSpace: true, .position { _, _ in SIMD3(5, 0, 0) })]
        child.constraints = [TransformConstraint(inWorldSpace: true, .position { node, p in
            // The parent has already been moved when the child's constraint runs.
            SIMD3(node.parent?.worldPosition.x ?? -1, p.y, p.z)
        })]
        scene.rootNode.addChild(parent)
        parent.addChild(child)
        step(scene)
        #expect(abs(child.worldPosition.x - 5) < 1e-4)
    }
}
