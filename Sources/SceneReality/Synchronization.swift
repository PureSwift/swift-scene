import Foundation

/// Who in a shared session an entity belongs to, as RealityKit's `SynchronizationComponent`. There's no one to share
/// with here unless a scene is given a `SynchronizationService`: entities are the app's own.
public struct SynchronizationComponent: Component, Equatable {

    public enum OwnershipTransferMode: Codable, Hashable, Sendable {
        /// Ownership goes to whoever asks.
        case autoAccept
        /// The owner is asked, with `SynchronizationEvents.OwnershipRequest`.
        case manual
    }

    public enum OwnershipTransferCompletionResult: Hashable, Sendable {
        case granted
        case timedOut
    }

    /// The same for an entity in everyone's session.
    public internal(set) var identifier: UInt64

    public internal(set) var isOwner = true

    public var ownershipTransferMode = OwnershipTransferMode.autoAccept

    /// Whether they're owned the same way, whatever their identifiers, as RealityKit has it.
    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.isOwner == rhs.isOwner && lhs.ownershipTransferMode == rhs.ownershipTransferMode
    }

    public init() {
        identifier = UInt64.random(in: .min ... .max)
    }
}

/// Someone in a shared session, as RealityKit's `SynchronizationPeerID`.
public protocol SynchronizationPeerID {}

/// Shares a scene's entities with others, as RealityKit's `SynchronizationService`. An app can make one of its own.
@MainActor
public protocol SynchronizationService: AnyObject {
    typealias Identifier = UInt64

    /// The entity the others know by an identifier.
    func entity(for identifier: Identifier) -> Entity?

    func giveOwnership(of entity: Entity, toPeer: any SynchronizationPeerID) -> Bool

    /// Nil when it's the app's own.
    func owner(of entity: Entity) -> (any SynchronizationPeerID)?
}

/// Changes of who entities belong to, as RealityKit's `SynchronizationEvents`. Only a `SynchronizationService` has
/// reason to send them, with `Scene.post`.
public enum SynchronizationEvents {

    public struct OwnershipRequest: Event, EntityEvent, @unchecked Sendable {
        public let entity: Entity
        public let requester: any SynchronizationPeerID
        /// Gives it to them.
        public let accept: () -> Void

        public init(entity: Entity, requester: any SynchronizationPeerID, accept: @escaping () -> Void) {
            self.entity = entity
            self.requester = requester
            self.accept = accept
        }

        public var eventEntity: Entity? { entity }
    }

    public struct OwnershipChanged: Event, EntityEvent, @unchecked Sendable {
        public let entity: Entity
        /// Nil for the app itself.
        public let newOwner: (any SynchronizationPeerID)?

        public init(entity: Entity, newOwner: (any SynchronizationPeerID)?) {
            self.entity = entity
            self.newOwner = newOwner
        }

        public var eventEntity: Entity? { entity }
    }
}

/// An entity that can be shared, as RealityKit's `HasSynchronization`. Every entity is one.
@MainActor
public protocol HasSynchronization: Entity {}

public extension HasSynchronization {

    var synchronization: SynchronizationComponent? {
        get { components[SynchronizationComponent.self] }
        set { components[SynchronizationComponent.self] = newValue }
    }

    /// Whether it's the app's own: always, unless its component says otherwise.
    var isOwner: Bool { synchronization?.isOwner ?? true }

    /// Asks for it: granted at once when it's the app's own, and never otherwise, as nobody's there to ask.
    func requestOwnership(timeout: TimeInterval = 15,
                          _ callback: @escaping (SynchronizationComponent.OwnershipTransferCompletionResult) -> Void) {
        callback(isOwner ? .granted : .timedOut)
    }

    /// Makes changes others aren't sent.
    func withUnsynchronized(_ changes: () -> Void) {
        changes()
    }
}
