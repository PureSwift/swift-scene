import Foundation

/// A simulation another module runs in every scene, as SceneRealityPhysics runs physics: made for a scene the first
/// time it's asked for, and stepped by the scene's updates after its animations and before its systems. Not
/// RealityKit's: it lets modules over SceneReality add to every scene.
@MainActor
public protocol SceneSimulation: AnyObject {
    init(scene: Scene)
    func update(deltaTime: TimeInterval)

    /// What shows it, when a view's asked to.
    @_spi(SceneRealityEngine) var debugShapes: [DebugShape] { get }
}

public extension SceneSimulation {
    @_spi(SceneRealityEngine) var debugShapes: [DebugShape] { [] }
}

/// A component whose entities a simulation looks after: storing one in an entity starts the simulation in every
/// scene from then on. Not RealityKit's.
public protocol SimulatedComponent: Component {
    @MainActor static var simulation: any SceneSimulation.Type { get }
}

/// The simulations scenes run, in the order they were first needed.
@MainActor
enum SimulationRegistry {
    private(set) static var types: [any SceneSimulation.Type] = []

    static func register(_ type: any SceneSimulation.Type) {
        guard !types.contains(where: { $0 == type }) else { return }
        types.append(type)
    }
}

extension Scene {

    /// The scene's simulation of a type, made the first time.
    @_spi(SceneRealityEngine)
    public func simulation<S: SceneSimulation>(_ type: S.Type) -> S {
        SimulationRegistry.register(type)
        if let made = simulations.first(where: { $0 is S }) as? S { return made }
        let made = S(scene: self)
        simulations.append(made)
        return made
    }

    /// Steps each registered simulation, making those it doesn't have yet.
    func updateSimulations(deltaTime: TimeInterval) {
        for type in SimulationRegistry.types {
            func step<S: SceneSimulation>(_ type: S.Type) { simulation(S.self).update(deltaTime: deltaTime) }
            step(type)
        }
    }
}
