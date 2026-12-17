import Foundation
import SceneCore
@_spi(SceneRealityEngine) import SceneReality

/// A scene's simulations, as RealityKit runs them: one for what's below each entity with a `PhysicsSimulationComponent`,
/// down to the next such entity, in that entity's own space; and one in the world's, for everything else. Bodies,
/// forces and joints of one know nothing of another's, but rays and casts meet what's in any.
@MainActor
final class PhysicsSimulations: SceneSimulation {

    private weak var scene: Scene?
    /// The one for what's below no simulation entity.
    private let world: PhysicsSimulation
    private var nested: [ObjectIdentifier: PhysicsSimulation] = [:]

    required init(scene: Scene) {
        self.scene = scene
        world = PhysicsSimulation(scene: scene, root: nil)
        // `ImpulseAction`, which SceneReality has no physics for.
        Entity.applyImpulse = { entity, impulse in
            (entity as? any HasPhysicsBody)?.applyLinearImpulse(impulse, relativeTo: nil)
        }
        ARView.pick = { view, point in
            view.hitTest(point, query: .nearest).first.map { ($0.entity, $0.position) }
        }
    }

    /// The simulation an entity is in, or would be with a body.
    func simulation(of entity: Entity) -> PhysicsSimulation {
        guard let root = PhysicsSimulationComponent.nearestSimulationEntity(for: entity), let scene else { return world }
        let id = ObjectIdentifier(root)
        if let made = nested[id], made.root === root { return made }
        let made = PhysicsSimulation(scene: scene, root: root)
        nested[id] = made
        return made
    }

    /// The scene's simulations as it is now: made for new simulation entities, and gone with those that left, whose
    /// touches end.
    private func current() -> [PhysicsSimulation] {
        guard let scene else { return [] }
        let roots = scene.performQuery(EntityQuery(where: .has(PhysicsSimulationComponent.self))).filter(\.isActive)
        let simulations = roots.map { simulation(of: $0) }
        let ids = Set(roots.map(ObjectIdentifier.init))
        for (id, simulation) in nested where !ids.contains(id) {
            nested[id] = nil
            simulation.dissolve()
        }
        return [world] + simulations
    }

    func update(deltaTime: TimeInterval) {
        for simulation in current() { simulation.update(deltaTime: deltaTime) }
    }

    /// What a ray or a shape meets in any of them, nearest first, in the world's space.
    func cast(from origin: SIMD3<Float>, translation: SIMD3<Float>, proxy: [SIMD3<Float>]? = nil, radius: Float = 0,
              query: CollisionCastQueryType, mask: CollisionGroup) -> [CollisionCastHit] {
        var hits = current().flatMap {
            $0.cast(from: origin, translation: translation, proxy: proxy, radius: radius, query: query, mask: mask)
        }
        hits.sort { $0.distance < $1.distance }
        return query == .all ? hits : Array(hits.prefix(1))
    }

    /// Puts an entity's body where the entity is, stopped, and those of what's below it when `recursive`.
    func reset(_ entity: Entity, recursive: Bool) {
        simulation(of: entity).reset(entity)
        if recursive {
            for child in entity.children { reset(child, recursive: true) }
        }
    }

    var debugShapes: [DebugShape] { world.debugShapes }
}
