import Foundation
import SceneReality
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
}
