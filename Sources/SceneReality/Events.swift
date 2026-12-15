#if canImport(Combine)
@_exported import protocol Combine.Cancellable
@_exported import class Combine.AnyCancellable
#endif

/// Something that happens in a scene, as RealityKit's `Event`.
public protocol Event {}

/// What events come from: a scene, or an entity in one, as RealityKit's `EventSource`.
@MainActor
public protocol EventSource: AnyObject {}

/// An event about an entity, which a subscription on that entity hears, and on a second one, as a collision is.
/// Not RealityKit's: it lets modules over SceneReality, such as SceneRealityPhysics, send events about entities.
public protocol EntityEvent: Event {
    @MainActor var eventEntity: Entity? { get }
    @MainActor var otherEventEntity: Entity? { get }
}

extension EntityEvent {
    @MainActor public var otherEventEntity: Entity? { nil }
}

/// What happens to entities' components in a scene, as RealityKit's `ComponentEvents`.
public enum ComponentEvents {

    /// An entity in the scene was given a component, or an entity with one joined it.
    public struct DidAdd: ComponentEvent {
        public let entity: Entity
        public let componentType: any Component.Type
    }

    /// A component's entity began to take part in the scene: it joined it enabled, or was enabled there.
    public struct DidActivate: ComponentEvent {
        public let entity: Entity
        public let componentType: any Component.Type
    }

    /// A component was set again.
    public struct DidChange: ComponentEvent {
        public let entity: Entity
        public let componentType: any Component.Type
    }

    /// A component's entity is about to stop taking part.
    public struct WillDeactivate: ComponentEvent {
        public let entity: Entity
        public let componentType: any Component.Type
    }

    /// A component is about to go, or its entity to leave the scene.
    public struct WillRemove: ComponentEvent {
        public let entity: Entity
        public let componentType: any Component.Type
    }
}

/// An event about one of an entity's components, which a subscription can ask for by type.
protocol ComponentEvent: EntityEvent {
    var entity: Entity { get }
    var componentType: any Component.Type { get }
}

extension ComponentEvent {
    @MainActor public var eventEntity: Entity? { entity }
}

/// Events a scene sends, as RealityKit's `SceneEvents`.
public enum SceneEvents {

    /// How well the device's place is known has changed. Never sent here: it isn't tracked.
    public struct TrackingStateUpdate: Event, Sendable {
        public enum State: Hashable, Sendable {
            case tracked
            /// Which way it faces is known, but not where it is.
            case orientationTracked
            case untracked
        }

        public let previous: State
        public let current: State
    }

    /// Sent once per update, after the scene's systems have run.
    public struct Update: Event {
        public let scene: Scene
        /// Seconds since the last update.
        public let deltaTime: Double
    }

    /// Sent for each entity that joins the scene, the entity first, then those below it.
    public struct DidAddEntity: EntityEvent {
        public let entity: Entity
        public var eventEntity: Entity? { entity }
    }

    /// Sent for each entity about to leave the scene.
    public struct WillRemoveEntity: EntityEvent {
        public let entity: Entity
        public var eventEntity: Entity? { entity }
    }

    /// Sent for each entity that begins to take part in the scene: it joins enabled, or is enabled there.
    public struct DidActivateEntity: EntityEvent {
        public let entity: Entity
        public var eventEntity: Entity? { entity }
    }

    /// Sent for each entity about to stop taking part: about to leave, or just disabled.
    public struct WillDeactivateEntity: EntityEvent {
        public let entity: Entity
        public var eventEntity: Entity? { entity }
    }

    /// Sent when an entity in the scene gets a parent.
    public struct DidReparentEntity: EntityEvent {
        public let child: Entity
        public let previousParent: Entity?
        public var eventEntity: Entity? { child }
    }

    /// Sent when an anchor joins or leaves the scene, which here anchors it or lets it go.
    public struct AnchoredStateChanged: EntityEvent {
        public let anchor: any HasAnchoring
        public let isAnchored: Bool
        public var eventEntity: Entity? { anchor as Entity }
    }
}

#if !canImport(Combine)
/// Something that can be stopped, as Combine's `Cancellable`.
public protocol Cancellable {
    func cancel()
}

/// A cancellable that cancels when it's released, as Combine's `AnyCancellable`.
public final class AnyCancellable: Cancellable, Hashable {

    private var cancelAction: (() -> Void)?

    public init(_ cancel: @escaping () -> Void) {
        cancelAction = cancel
    }

    public init<C: Cancellable>(_ cancellable: C) {
        cancelAction = cancellable.cancel
    }

    deinit {
        cancelAction?()
    }

    public func cancel() {
        let action = cancelAction
        cancelAction = nil
        action?()
    }

    public func store(in set: inout Set<AnyCancellable>) {
        set.insert(self)
    }

    public func store<C: RangeReplaceableCollection>(in collection: inout C) where C.Element == AnyCancellable {
        collection.append(self)
    }

    public static func == (lhs: AnyCancellable, rhs: AnyCancellable) -> Bool {
        lhs === rhs
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(self))
    }
}
#endif

/// A subscription to a scene's events, as RealityKit's: it lasts until it's cancelled, wherever it's kept.
public struct EventSubscription: Cancellable {

    private let cancelAction: @MainActor @Sendable () -> Void

    /// Subscribes again, to another scene.
    private let resubscribe: @MainActor (Scene) -> Void

    init(_ cancel: @escaping @MainActor @Sendable () -> Void, resubscribe: @escaping @MainActor (Scene) -> Void = { _ in }) {
        cancelAction = cancel
        self.resubscribe = resubscribe
    }

    /// Hears the same events from another scene as well. Cancelling it stops both.
    @MainActor
    public func subscribe(to scene: Scene) {
        resubscribe(scene)
    }

    public func cancel() {
        let action = cancelAction
        MainActor.assumeIsolated { action() }
    }
}

extension Cancellable {

    /// Keeps it until the entity is disabled or leaves its scene, and cancels it then, as RealityKit's: at once when
    /// the entity isn't active.
    @MainActor
    public func storeWhileEntityActive(_ entity: Entity) {
        guard entity.isActive else { return cancel() }
        entity.activeSubscriptions.append(self)
    }
}
