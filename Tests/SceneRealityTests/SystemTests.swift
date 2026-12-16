import Foundation
import Testing
@testable import SceneReality
import SceneCore

// Systems are registered for every scene, so each test's systems only act on a component of its own.

private struct Spin: Component {
    var speed: Float
}

private struct Spinner: System {
    static let query = EntityQuery(where: .has(Spin.self))

    init(scene: Scene) {}

    func update(context: SceneUpdateContext) {
        for entity in context.entities(matching: Self.query, updatingSystemWhen: .rendering) {
            let speed = entity.components[Spin.self]!.speed
            entity.orientation = Quaternion(angle: speed * Float(context.deltaTime), around: SIMD3(0, 1, 0)) * entity.orientation
        }
    }
}

/// Where systems record the order they ran in.
@MainActor
private var orderLog: [String] = []

private struct Ordered: Component {}

private final class First: System {
    static var dependencies: [SystemDependency] { [.before(Second.self)] }
    init(scene: Scene) {}
    func update(context: SceneUpdateContext) {
        if context.scene.performQuery(EntityQuery(where: .has(Ordered.self))).contains(where: { _ in true }) { orderLog.append("first") }
    }
}

private final class Second: System {
    init(scene: Scene) {}
    func update(context: SceneUpdateContext) {
        if context.scene.performQuery(EntityQuery(where: .has(Ordered.self))).contains(where: { _ in true }) { orderLog.append("second") }
    }
}

private final class Third: System {
    static var dependencies: [SystemDependency] { [.after(Second.self)] }
    init(scene: Scene) {}
    func update(context: SceneUpdateContext) {
        if context.scene.performQuery(EntityQuery(where: .has(Ordered.self))).contains(where: { _ in true }) { orderLog.append("third") }
    }
}

/// A fish that steers toward the others it can see and away from those too near, as the flocking fish of Apple's
/// underwater sample do.
private struct Boid: Component {
    var velocity: SIMD3<Float>
}

private struct Flocking: System {
    static let query = EntityQuery(where: .has(Boid.self))

    init(scene: Scene) {}

    func update(context: SceneUpdateContext) {
        let fish = Array(context.entities(matching: Self.query, updatingSystemWhen: .rendering))
        let dt = Float(context.deltaTime)
        let positions = fish.map(\.position)
        for (index, entity) in fish.enumerated() {
            var boid = entity.components[Boid.self]!
            let others = positions.indices.filter { $0 != index }
            let centre = others.map { positions[$0] }.reduce(.zero, +) / Float(max(others.count, 1))
            var away = SIMD3<Float>.zero
            for other in others where (positions[other] - positions[index]).length < 0.5 {
                away += positions[index] - positions[other]
            }
            boid.velocity += ((centre - positions[index]) * 0.5 + away * 2) * dt
            entity.position += boid.velocity * dt
            entity.components[Boid.self] = boid
        }
    }
}

@Suite("Systems, queries and events")
@MainActor
struct SystemTests {

    private func view() -> ARView {
        ARView(frame: CGRect(x: 0, y: 0, width: 16, height: 16), backend: HeadlessRenderBackend())
    }

    @Test("A registered system updates matching active entities each frame")
    func spinner() {
        Spinner.registerSystem()
        let view = view()
        let anchor = AnchorEntity(world: .zero)
        let spinning = Entity(components: [Spin(speed: .pi)])
        let disabled = Entity(components: [Spin(speed: .pi)])
        disabled.isEnabled = false
        anchor.addChild(spinning)
        anchor.addChild(disabled)
        view.scene.addAnchor(anchor)
        view.renderFrame(atTime: 0)
        view.renderFrame(atTime: 0.5)
        #expect(close(spinning.convert(direction: SIMD3(0, 0, -1), to: nil), SIMD3(-1, 0, 0)))
        #expect(disabled.orientation == .identity)
    }

    @Test("Systems run in the order their dependencies give")
    func order() {
        Third.registerSystem()
        Second.registerSystem()
        First.registerSystem()
        let view = view()
        let anchor = AnchorEntity()
        anchor.components.set(Ordered())
        view.scene.addAnchor(anchor)
        orderLog = []
        view.renderFrame(atTime: 0)
        #expect(orderLog == ["first", "second", "third"])
    }

    @Test("Queries find entities by their components")
    func queries() {
        let view = view()
        let anchor = AnchorEntity()
        let lit = PointLight()
        lit.name = "lamp"
        let model = ModelEntity(mesh: .generateSphere(radius: 1))
        model.addChild(lit)
        anchor.addChild(model)
        view.scene.addAnchor(anchor)
        let lights = view.scene.performQuery(EntityQuery(where: .has(PointLightComponent.self)))
        #expect(lights.map(\.name) == ["lamp"])
        let either = view.scene.performQuery(EntityQuery(where: .has(PointLightComponent.self) || .has(ModelComponent.self)))
        #expect(either.map { $0 === model || $0 === lit } == [true, true])
        let neither = view.scene.performQuery(EntityQuery(where: !.has(ModelComponent.self) && !.has(PointLightComponent.self)))
        #expect(neither.map { $0 === anchor } == [true])
        #expect(view.scene.findEntity(named: "lamp") === lit)
    }

    @Test("Subscribers hear updates, and entities joining and leaving the scene")
    func events() {
        let view = view()
        var updates: [Double] = []
        var added: [String] = []
        var removed: [String] = []
        let update = view.scene.subscribe(to: SceneEvents.Update.self) { updates.append($0.deltaTime) }
        let add = view.scene.subscribe(to: SceneEvents.DidAddEntity.self) { added.append($0.entity.name) }
        let remove = view.scene.subscribe(to: SceneEvents.WillRemoveEntity.self) { removed.append($0.entity.name) }
        let anchor = AnchorEntity()
        anchor.name = "anchor"
        let child = Entity()
        child.name = "child"
        anchor.addChild(child)
        view.scene.addAnchor(anchor)
        #expect(added == ["anchor", "child"])
        #expect(child.scene === view.scene)
        #expect(child.isActive && child.isAnchored)

        let late = Entity()
        late.name = "late"
        child.addChild(late)
        #expect(added.last == "late")
        child.removeFromParent()
        #expect(removed == ["child", "late"])
        #expect(late.scene == nil)

        view.renderFrame(atTime: 1)
        view.renderFrame(atTime: 1.25)
        #expect(updates == [0, 0.25])
        update.cancel()
        view.renderFrame(atTime: 2)
        #expect(updates.count == 2)

        view.scene.anchors.removeAll()
        #expect(removed.last == "anchor")
        #expect(view.scene.anchors.isEmpty)
        add.cancel()
        remove.cancel()
    }

    @Test("A subscription on an entity hears only that entity's events")
    func scopedEvents() {
        let view = view()
        let anchor = AnchorEntity()
        let watched = Entity()
        var heard = 0
        let subscription = view.scene.subscribe(to: SceneEvents.WillRemoveEntity.self, on: watched) { _ in heard += 1 }
        anchor.addChild(watched)
        anchor.addChild(Entity())
        view.scene.addAnchor(anchor)
        anchor.children.removeAll()
        #expect(heard == 1)
        subscription.cancel()
    }

    @Test("Fish flock together without meeting, in a system like the underwater sample's")
    func flocking() {
        Flocking.registerSystem()
        let view = view()
        let school = AnchorEntity()
        let starts: [SIMD3<Float>] = [SIMD3(-3, 0, 0), SIMD3(3, 0, 0), SIMD3(0, 3, 0), SIMD3(0, -3, 0), SIMD3(0, 0, 3)]
        for start in starts {
            let fish = ModelEntity(mesh: .generateSphere(radius: 0.1), materials: [SimpleMaterial(color: .orange, isMetallic: false)])
            fish.position = start
            fish.components.set(Boid(velocity: .zero))
            school.addChild(fish)
        }
        view.scene.addAnchor(school)
        func spread() -> Float {
            let positions = school.children.map(\.position)
            let centre = positions.reduce(.zero, +) / Float(positions.count)
            return positions.map { ($0 - centre).length }.max()!
        }
        let before = spread()
        for frame in 0...120 {
            view.renderFrame(atTime: Double(frame) / 60)
        }
        #expect(spread() < before)
    }
}
