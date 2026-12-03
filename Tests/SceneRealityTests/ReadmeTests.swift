import Foundation
import SceneReality
#if canImport(SceneRealityPhysics)
import SceneRealityPhysics
#endif
import Testing

struct ReadmeSpinComponent: Component { var speed: Float }

struct ReadmeSpinSystem: System {
    static let query = EntityQuery(where: .has(ReadmeSpinComponent.self))
    init(scene: Scene) {}
    func update(context: SceneUpdateContext) {
        for entity in context.entities(matching: Self.query, updatingSystemWhen: .rendering) {
            let speed = entity.components[ReadmeSpinComponent.self]!.speed
            entity.orientation *= Quaternion(angle: speed * Float(context.deltaTime), axis: [0, 1, 0])
        }
    }
}

/// The README's RealityKit example, with `Quaternion` for `simd_quatf`, which is simd's own type on a Mac.
@MainActor
@Suite("README") struct ReadmeTests {
    @Test func spinningBoxExample() {
        ReadmeSpinComponent.registerComponent()
        ReadmeSpinSystem.registerSystem()
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 640, height: 480))
        let box = ModelEntity(mesh: .generateBox(size: 0.2), materials: [SimpleMaterial(color: .blue, isMetallic: false)])
        box.components.set(ReadmeSpinComponent(speed: 1))
        let anchor = AnchorEntity(world: .zero)
        anchor.addChild(box)
        view.scene.addAnchor(anchor)
        _ = view.renderFrame(atTime: 0)
        view.renderFrame(atTime: 0.5)
        let forward = box.orientation.act(SIMD3<Float>(0, 0, -1))
        #expect(abs(forward.x - -sin(0.5)) < 1e-3)
    }

    #if canImport(SceneRealityPhysics)
    @Test func physicsExample() {
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 640, height: 480))
        let floor = ModelEntity(mesh: .generatePlane(width: 10, depth: 10))
        floor.components.set(CollisionComponent(shapes: [.generateBox(width: 10, height: 0.01, depth: 10)], isStatic: true))
        let ball = ModelEntity(mesh: .generateSphere(radius: 0.1), collisionShape: .generateSphere(radius: 0.1), mass: 1)
        ball.position.y = 2
        let ground = AnchorEntity(world: .zero)
        ground.addChild(floor)
        ground.addChild(ball)
        view.scene.addAnchor(ground)
        var landed = false
        let subscription = view.scene.subscribe(to: CollisionEvents.Began.self, on: ball) { _ in landed = true }
        let hits = view.scene.raycast(origin: [0, 5, 0], direction: [0, -1, 0])
        let tapped = view.entity(at: CGPoint(x: 320, y: 240))
        #expect(hits.map(\.entity) == [ball, floor])
        #expect(tapped === floor)
        for frame in 0...90 { view.update(atTime: Double(frame) / 60) }
        #expect(landed)
        _ = subscription
    }
    #endif
}
