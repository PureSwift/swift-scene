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

/// Events a scene sends, as RealityKit's `SceneEvents`.
public enum SceneEvents {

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

    init(_ cancel: @escaping @MainActor @Sendable () -> Void) {
        cancelAction = cancel
    }

    public func cancel() {
        let action = cancelAction
        MainActor.assumeIsolated { action() }
    }
}
