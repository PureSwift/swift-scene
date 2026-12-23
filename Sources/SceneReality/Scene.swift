import Foundation
import SceneCore
#if (canImport(Combine) && canImport(Darwin))
import Combine
#endif
#if (canImport(CoreMedia) && canImport(Darwin))
import CoreMedia
#endif
#if canImport(Metal)
public import Metal
#endif

/// The entities a view shows and simulates, as RealityKit's `Scene`: anchors, the entities below them, the systems
/// that run over them each update, and the events they send.
///
/// Its entities are kept in one SceneCore `EntityStore`: an anchor added to the scene moves there with everything below
/// it.
@MainActor
public final class Scene: EventSource, Identifiable, Hashable {

    /// Whether they're one scene.
    public nonisolated static func == (lhs: Scene, rhs: Scene) -> Bool { lhs === rhs }

    public nonisolated func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }

    public var name: String

    public typealias ID = UInt64

    /// A number for the scene, unique while it exists.
    public nonisolated var id: UInt64 { UInt64(UInt(bitPattern: ObjectIdentifier(self).hashValue)) }

    /// The store its entities' components are in.
    public let store = EntityStore()

    var anchorList: [Entity] = []

    init(name: String = "") {
        self.name = name
    }

    /// The entities it holds directly: anchors, and, in a `RealityView` or a `RealityRenderer`, any there.
    @_spi(SceneRealityEngine)
    public var roots: [Entity] { anchorList }

    /// Adds an entity of any kind, at a place among those it holds, or the end.
    @_spi(SceneRealityEngine)
    public func addRoot(_ entity: Entity, at index: Int? = nil) {
        if let anchor = entity as? any HasAnchoring {
            if !anchorList.contains(where: { $0 === entity }) { addAnchor(anchor) }
        } else if !anchorList.contains(where: { $0 === entity }) {
            entity.removeFromParent()
            if entity.store !== store { entity.move(to: store) }
            anchorList.append(entity)
            entity.join(self)
        }
        if let index, let now = anchorList.firstIndex(where: { $0 === entity }) {
            anchorList.remove(at: now)
            anchorList.insert(entity, at: min(now < index ? index - 1 : index, anchorList.count))
        }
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
        guard entity.isAnchored else {
            post(AnchorStateEvents.DidFailToAnchor(entity: entity, reason: .anchorNotSupported))
            return
        }
        post(SceneEvents.AnchoredStateChanged(anchor: anchor, isAnchored: true))
        post(AnchorStateEvents.DidAnchor(entity: entity, reason: .newAnchor))
    }

    public func removeAnchor(_ anchor: any HasAnchoring) {
        removeAnchorEntity(anchor as Entity)
    }

    /// Adds entities in order before the one at a place.
    @_spi(SceneRealityEngine)
    public func insertRoots(_ entities: [Entity], at index: Int) {
        let next = index < roots.count ? roots[index...].first { !entities.contains($0) } : nil
        for entity in entities {
            addRoot(entity, at: next.flatMap { next in anchorList.firstIndex { $0 === next } } ?? anchorList.count)
        }
    }

    /// Takes out one of the entities it holds directly.
    @_spi(SceneRealityEngine)
    public func removeRoot(_ entity: Entity) { removeAnchorEntity(entity) }

    func removeAnchorEntity(_ entity: Entity) {
        guard let index = anchorList.firstIndex(where: { $0 === entity }) else { return }
        let wasAnchored = entity.isAnchored
        if wasAnchored { post(AnchorStateEvents.WillUnanchor(entity: entity, reason: .anchorDisqualified)) }
        entity.leaveScene()
        anchorList.remove(at: index)
        if wasAnchored, let anchor = entity as? any HasAnchoring {
            post(SceneEvents.AnchoredStateChanged(anchor: anchor, isAnchored: false))
        }
    }

    /// The entity whose axes and scale gravity goes by; nil for the world's.
    @_spi(SceneRealityEngine)
    public weak var physicsOrigin: Entity?

    /// The camera it's seen through, where one's been chosen.
    @_spi(SceneRealityEngine)
    public weak var activeCamera: Entity?

    /// Where it's seen from without a camera entity; nil for the default place.
    @_spi(SceneRealityEngine)
    public var viewPlacement: Transform?

    /// The lens it's seen through without a camera entity; nil for the default one.
    @_spi(SceneRealityEngine)
    public var viewLens: PerspectiveCameraComponent?

    /// Bounds of everything in it that's drawn, in world space.
    @_spi(SceneRealityEngine)
    public var visualBounds: BoundingBox {
        roots.reduce(BoundingBox.empty) { $0.union($1.visualBounds(recursive: true, relativeTo: nil, excludeInactive: true)) }
    }

    /// How long it's run.
    private(set) var runTime: TimeInterval = 0
    #if (canImport(CoreMedia) && canImport(Darwin))
    /// Its time, for what plays by it; nil until something asks.
    var sceneTimebase: CMTimebase?
    #endif

    #if canImport(Metal)
    /// Metal work in step with the scene's; nil where there's no device.
    public var commandQueue: (any MTLCommandQueue)? { MetalFrames.shared?.queue }
    #endif

    /// What a pointer's over.
    var hovering = Hovering()

    /// What shares the scene's entities with others; nil, as it starts, for nothing.
    public var synchronizationService: (any SynchronizationService)?

    // MARK: Finding entities

    /// The first entity with the name, anchors in order, each searched depth first.
    public func findEntity(named name: String) -> Entity? {
        for anchor in anchorList {
            if let found = anchor.findEntity(named: name) { return found }
        }
        return nil
    }

    /// The entity with the identifier.
    public func findEntity(id: Entity.ID) -> Entity? {
        var found: Entity?
        for anchor in anchorList where found == nil {
            anchor.visit { if $0.id == id { found = $0 } }
        }
        return found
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
        let componentType: (any Component.Type)?
        let handler: (any Event) -> Void
    }

    private var subscribers: [Subscriber] = []
    private var nextSubscriberID = 0

    /// Calls the handler for each event of a type, from the source if one's given (the scene, or an entity in it), or
    /// from anywhere in the scene.
    public func subscribe<E: Event>(to event: E.Type, on source: (any EventSource)? = nil,
                                    _ handler: @escaping (E) -> Void) -> EventSubscription {
        subscribe(to: event, on: source, componentType: nil, handler)
    }

    /// Calls the handler for each event of a type, and of a component's type for `ComponentEvents`.
    public func subscribe<E: Event>(to event: E.Type, on source: (any EventSource)? = nil,
                                    componentType: (any Component.Type)?,
                                    _ handler: @escaping (E) -> Void) -> EventSubscription {
        let isCancelled = Cancellation()
        let cancel = listen(to: event, on: source, componentType: componentType, handler)
        isCancelled.actions.append(cancel)
        return EventSubscription({ isCancelled.cancel() }, resubscribe: { scene in
            guard !isCancelled.isDone else { return }
            isCancelled.actions.append(scene.listen(to: event, on: source, componentType: componentType, handler))
        })
    }

    /// What cancelling a subscription does, once.
    private final class Cancellation {
        var isDone = false
        var actions: [() -> Void] = []

        func cancel() {
            isDone = true
            for action in actions { action() }
            actions = []
        }
    }

    private func listen<E: Event>(to event: E.Type, on source: (any EventSource)?, componentType: (any Component.Type)?,
                                  _ handler: @escaping (E) -> Void) -> () -> Void {
        let id = nextSubscriberID
        nextSubscriberID += 1
        let scoped = source.map { $0 !== self } ?? false
        subscribers.append(Subscriber(id: id, type: ObjectIdentifier(E.self), source: scoped ? source : nil,
                                      isScoped: scoped, componentType: componentType, handler: { handler($0 as! E) }))
        if E.self is any ComponentEvent.Type { hearsComponents = true }
        return { [weak self] in self?.subscribers.removeAll { $0.id == id } }
    }

    /// Whether anything has subscribed to components' events, which needn't be made otherwise.
    private(set) var hearsComponents = false

    /// Whether anything would hear an event of a type.
    @_spi(SceneRealityEngine)
    public func hasSubscribers<E: Event>(to event: E.Type) -> Bool {
        subscribers.contains { $0.type == ObjectIdentifier(E.self) }
    }

    /// Tells the subscribers to the event's type, and those subscribed on an entity it's about.
    @_spi(SceneRealityEngine)
    public func post<E: Event>(_ event: E) {
        let type = ObjectIdentifier(E.self)
        let about = event as? any EntityEvent
        let entity = about?.eventEntity
        for subscriber in subscribers where subscriber.type == type {
            if subscriber.isScoped {
                guard let source = subscriber.source, source === entity else { continue }
            }
            if let wanted = subscriber.componentType {
                guard let component = event as? any ComponentEvent, component.componentType == wanted else { continue }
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

    /// Its sounds, once any's been played.
    var audioIfAny: SceneAudio?
    /// The reverberation its view's environment gives it, where no entity does.
    var viewReverb: Reverb?

    /// The animations playing on its entities, in the order they started.
    var animationControllers: [AnimationPlaybackController] = []
    /// Mixes what they animate.
    let animationMixer = AnimationMixer()
    /// How far its animations last moved on.
    var animationDeltaTime: TimeInterval = 0

    /// The entities attached to pins at the last update.
    var attachedEntities: [Entity] = []

    /// The simulations other modules run in it, such as physics.
    var simulations: [any SceneSimulation] = []

    /// Its entities' particle emitters, by entity.
    var particleEmitters: [ObjectIdentifier: ParticleEmitterRuntime] = [:]

    /// Plays its animations on, steps its simulations, runs its systems, places attached entities,
    /// moves its particles on from where their
    /// emitters end up, then tells subscribers of `SceneEvents.Update`.
    func update(deltaTime: TimeInterval) {
        runTime += deltaTime
        #if (canImport(CoreMedia) && canImport(Darwin))
        moveTimebase()
        #endif
        playDefaultAnimations()
        runBehaviors(by: deltaTime)
        advanceAnimationGraphs(by: deltaTime)
        advanceAnimations(by: deltaTime)
        updateSimulations(deltaTime: deltaTime)
        prepareSystems()
        let context = SceneUpdateContext(deltaTime: deltaTime, scene: self)
        for index in systems.indices {
            systems[index].update(context: context)
        }
        followCamera()
        updateAttachments()
        advanceParticles(by: Float(deltaTime))
        advanceHovering(by: deltaTime)
        audioIfAny?.update(self, by: deltaTime)
        post(SceneEvents.Update(scene: self, deltaTime: deltaTime))
    }
}

extension Entity: EventSource {}

// MARK: - Anchor collections

extension Scene {

    /// A scene's anchors, as RealityKit's `Scene.AnchorCollection`: changing it changes the scene.
    @MainActor
    public struct AnchorCollection: @MainActor RandomAccessCollection, @MainActor CustomStringConvertible {

        let scene: Scene

        init(_ scene: Scene) {
            self.scene = scene
        }

        /// Its anchors, without what else a `RealityView` holds.
        private var anchors: [any HasAnchoring] { scene.anchorList.compactMap { $0 as? any HasAnchoring } }

        public var startIndex: Int { 0 }
        public var endIndex: Int { anchors.count }
        public func index(after i: Int) -> Int { i + 1 }
        public func index(before i: Int) -> Int { i - 1 }

        /// Setting one puts the new anchor where the old one was.
        public subscript(position: Int) -> any HasAnchoring {
            get { anchors[position] }
            nonmutating set {
                var all = anchors
                guard (all[position] as Entity) !== (newValue as Entity) else { return }
                all[position] = newValue
                for anchor in anchors[position...] { scene.removeAnchor(anchor) }
                for anchor in all[position...] { scene.addAnchor(anchor) }
            }
        }

        /// Goes through the anchors there are now.
        public func makeIterator() -> IndexingIterator<[any HasAnchoring]> {
            anchors.makeIterator()
        }

        public var description: String { anchors.map { $0 as Entity }.description }

        public func append(_ anchor: any HasAnchoring) {
            scene.addAnchor(anchor)
        }

        public func append<S: Sequence>(contentsOf sequence: S) where S.Element: HasAnchoring {
            for anchor in Array(sequence) { scene.addAnchor(anchor) }
        }

        public func append(contentsOf array: [any HasAnchoring]) {
            for anchor in array { scene.addAnchor(anchor) }
        }

        public func remove(_ anchor: any HasAnchoring) {
            scene.removeAnchor(anchor)
        }

        public func remove(at index: Int) {
            scene.removeAnchor(anchors[index])
        }

        public func removeAll() {
            removeAll(keepCapacity: false)
        }

        public func removeAll(keepCapacity: Bool = false) {
            for anchor in anchors { scene.removeAnchor(anchor) }
        }

        public func replaceAll(_ entities: [any HasAnchoring]) {
            removeAll()
            append(contentsOf: entities)
        }

        public func replaceAll<S: Sequence>(_ entities: S) where S.Element: HasAnchoring {
            let anchors = Array(entities)
            removeAll()
            append(contentsOf: anchors)
        }
    }
}

#if (canImport(Combine) && canImport(Darwin))
extension Scene {

    /// A scene's events as a Combine publisher, as RealityKit's `Scene.Publisher`.
    public struct Publisher<E: Event>: Combine.Publisher {
        public typealias Output = E
        public typealias Failure = Never

        let scene: Scene
        let source: (any EventSource)?
        let componentType: (any Component.Type)?

        public func receive<S: Combine.Subscriber>(subscriber: S) where S.Input == E, S.Failure == Never {
            // RealityKit's events, and so their publishers, belong to the main actor.
            nonisolated(unsafe) let subscription = Subscription(subscriber)
            nonisolated(unsafe) let publisher = self
            MainActor.assumeIsolated {
                subscription.events = publisher.scene.subscribe(to: E.self, on: publisher.source, componentType: publisher.componentType) { event in
                    subscription.send(event)
                }
            }
            subscriber.receive(subscription: subscription)
        }

        /// Passes events on as they're asked for, and drops those that aren't.
        private final class Subscription<S: Combine.Subscriber>: Combine.Subscription where S.Input == E, S.Failure == Never {
            private var subscriber: S?
            private var demand = Subscribers.Demand.none
            var events: EventSubscription?

            init(_ subscriber: S) {
                self.subscriber = subscriber
            }

            func send(_ event: E) {
                guard let subscriber, demand > 0 else { return }
                demand -= 1
                demand += subscriber.receive(event)
            }

            func request(_ demand: Subscribers.Demand) {
                self.demand += demand
            }

            func cancel() {
                events?.cancel()
                events = nil
                subscriber = nil
            }
        }
    }

    public func publisher<E: Event>(for event: E.Type, on source: (any EventSource)? = nil) -> Publisher<E> {
        publisher(for: event, on: source, componentType: nil)
    }

    public func publisher<E: Event>(for event: E.Type, on source: (any EventSource)? = nil,
                                    componentType: (any Component.Type)?) -> Publisher<E> {
        Publisher(scene: self, source: source, componentType: componentType)
    }
}
#endif
