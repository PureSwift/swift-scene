import Foundation
import SceneCore

/// The entities a view shows and simulates, as RealityKit's `Scene`: anchors, the entities below them, the systems
/// that run over them each update, and the events they send.
///
/// Its entities are kept in one SceneCore `EntityStore`: an anchor added to the scene moves there with everything below
/// it.
@MainActor
public final class Scene: EventSource {

    public var name: String

    /// A number for the scene, unique while it exists.
    public nonisolated var id: UInt64 { UInt64(UInt(bitPattern: ObjectIdentifier(self).hashValue)) }

    /// The store its entities' components are in.
    public let store = EntityStore()

    var anchorList: [Entity] = []

    init(name: String = "") {
        self.name = name
    }

    // MARK: Anchors

    /// Its anchors, in the order they were added.
    public var anchors: AnchorCollection {
        get { AnchorCollection(self) }
        set {}
    }

    /// Adds an anchor and the entities below it. An anchor in another scene leaves that one.
    public func addAnchor(_ anchor: any HasAnchoring) {
        let entity = anchor as Entity
        guard !anchorList.contains(where: { $0 === entity }) else { return }
        entity.removeFromParent()
        if entity.store !== store { entity.move(to: store) }
        anchorList.append(entity)
        entity.join(self)
        post(SceneEvents.AnchoredStateChanged(anchor: anchor, isAnchored: true))
    }

    public func removeAnchor(_ anchor: any HasAnchoring) {
        removeAnchorEntity(anchor as Entity)
    }

    func removeAnchorEntity(_ entity: Entity) {
        guard let index = anchorList.firstIndex(where: { $0 === entity }) else { return }
        entity.leaveScene()
        anchorList.remove(at: index)
        if let anchor = entity as? any HasAnchoring {
            post(SceneEvents.AnchoredStateChanged(anchor: anchor, isAnchored: false))
        }
    }

    // MARK: Finding entities

    /// The first entity with the name, anchors in order, each searched depth first.
    public func findEntity(named name: String) -> Entity? {
        for anchor in anchorList {
            if let found = anchor.findEntity(named: name) { return found }
        }
        return nil
    }

    /// The scene's entities that match the query.
    public func performQuery(_ query: EntityQuery) -> QueryResult<Entity> {
        var found: [Entity] = []
        for anchor in anchorList {
            anchor.visit { if query.predicate.test($0) { found.append($0) } }
        }
        return QueryResult(items: found)
    }

    // MARK: Events

    private struct Subscriber {
        let id: Int
        let type: ObjectIdentifier
        weak var source: (any EventSource)?
        let isScoped: Bool
        let handler: (any Event) -> Void
    }

    private var subscribers: [Subscriber] = []
    private var nextSubscriberID = 0

    /// Calls the handler for each event of a type, from the source if one's given (the scene, or an entity in it), or
    /// from anywhere in the scene.
    public func subscribe<E: Event>(to event: E.Type, on source: (any EventSource)? = nil,
                                    _ handler: @escaping (E) -> Void) -> EventSubscription {
        let id = nextSubscriberID
        nextSubscriberID += 1
        let scoped = source.map { $0 !== self } ?? false
        subscribers.append(Subscriber(id: id, type: ObjectIdentifier(E.self), source: scoped ? source : nil,
                                      isScoped: scoped, handler: { handler($0 as! E) }))
        return EventSubscription { [weak self] in
            self?.subscribers.removeAll { $0.id == id }
        }
    }

    /// Tells the subscribers to the event's type, and those subscribed on an entity it's about.
    @_spi(SceneRealityEngine)
    public func post<E: Event>(_ event: E) {
        let type = ObjectIdentifier(E.self)
        let about = event as? any EntityEvent
        let entity = about?.eventEntity
        let other = about?.otherEventEntity
        for subscriber in subscribers where subscriber.type == type {
            if subscriber.isScoped {
                guard let source = subscriber.source, source === entity || source === other else { continue }
            }
            subscriber.handler(event)
        }
    }

    // MARK: Updating

    /// The systems the scene runs, made from the registered types the first time each is seen.
    private var systems: [any System] = []
    private var systemTypeCount = 0

    private func prepareSystems() {
        let types = SystemRegistry.types
        guard types.count != systemTypeCount else { return }
        systemTypeCount = types.count
        let existing = systems
        systems = SystemRegistry.ordered(types).map { type in
            existing.first { Swift.type(of: $0) == type } ?? type.init(scene: self)
        }
    }

    /// The animations playing on its entities, in the order they started.
    var animationControllers: [AnimationPlaybackController] = []

    /// The simulations other modules run in it, such as physics.
    var simulations: [any SceneSimulation] = []

    /// Its entities' particle emitters, by entity.
    var particleEmitters: [ObjectIdentifier: ParticleEmitterRuntime] = [:]

    /// Plays its animations on, steps its simulations, runs its systems, moves its particles on from where their
    /// emitters end up, then tells subscribers of `SceneEvents.Update`.
    func update(deltaTime: TimeInterval) {
        advanceAnimations(by: deltaTime)
        updateSimulations(deltaTime: deltaTime)
        prepareSystems()
        let context = SceneUpdateContext(deltaTime: deltaTime, scene: self)
        for index in systems.indices {
            systems[index].update(context: context)
        }
        advanceParticles(by: Float(deltaTime))
        post(SceneEvents.Update(scene: self, deltaTime: deltaTime))
    }
}

extension Entity: EventSource {}

// MARK: - Anchor collections

extension Scene {

    /// A scene's anchors, as RealityKit's `Scene.AnchorCollection`: changing it changes the scene.
    @MainActor
    public struct AnchorCollection: @MainActor RandomAccessCollection {

        let scene: Scene

        init(_ scene: Scene) {
            self.scene = scene
        }

        public var startIndex: Int { 0 }
        public var endIndex: Int { scene.anchorList.count }

        public subscript(position: Int) -> any HasAnchoring {
            scene.anchorList[position] as! any HasAnchoring
        }

        public func append(_ anchor: any HasAnchoring) {
            scene.addAnchor(anchor)
        }

        public func remove(_ anchor: any HasAnchoring) {
            scene.removeAnchor(anchor)
        }

        public func remove(at index: Int) {
            scene.removeAnchorEntity(scene.anchorList[index])
        }

        public func removeAll() {
            for anchor in scene.anchorList { scene.removeAnchorEntity(anchor) }
        }
    }
}
