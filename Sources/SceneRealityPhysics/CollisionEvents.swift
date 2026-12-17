import Foundation
import SceneCore
@_spi(SceneRealityEngine) import SceneReality

/// What the simulation tells a scene's subscribers as shapes touch, as RealityKit's `CollisionEvents`. It tells of each
/// touch twice, with each entity as the first: a subscription on an entity hears the one it's first in.
public enum CollisionEvents {

    /// Two entities began touching.
    public struct Began: Event, EntityEvent {
        public let entityA: Entity
        public let entityB: Entity
        /// Where they touch, in world space.
        public let position: SIMD3<Float>
        /// How hard they met: the impulses that kept them apart through the step, summed.
        public let impulse: Float
        /// Which way it pushed, the same in both tellings: the one that moves away from the one that doesn't, or of two
        /// that move, the one that joined the simulation last.
        public let impulseDirection: SIMD3<Float>
        public let penetrationDistance: Float
        /// Each point they touch at, when either's `CollisionComponent` has `.fullContactInformation`.
        public let contacts: [Contact]

        public var eventEntity: Entity? { entityA }
    }

    /// Two entities are still touching, after a step.
    public struct Updated: Event, EntityEvent {
        public let entityA: Entity
        public let entityB: Entity
        public let position: SIMD3<Float>
        public let impulse: Float
        public let impulseDirection: SIMD3<Float>
        public let penetrationDistance: Float
        /// Each point they touch at, when either's `CollisionComponent` has `.fullContactInformation`.
        public let contacts: [Contact]

        public var eventEntity: Entity? { entityA }
    }

    /// Two entities stopped touching.
    public struct Ended: Event, EntityEvent {
        public let entityA: Entity
        public let entityB: Entity

        public var eventEntity: Entity? { entityA }
    }
}

/// A point two entities touch at, in world space, as RealityKit's `Contact`.
public struct Contact: Equatable, Sendable {
    public let point: SIMD3<Float>
    /// Out of the second entity, toward the first.
    public let normal: SIMD3<Float>
    public let impulse: Float
    public let impulseDirection: SIMD3<Float>
    public let penetrationDistance: Float
}

/// What the simulation tells a scene's subscribers of its steps, as RealityKit's `PhysicsSimulationEvents`. An update
/// may take several.
public enum PhysicsSimulationEvents {

    /// A step is about to run: what's moved or pushed now is in it.
    public struct WillSimulate: Event, EntityEvent {
        /// How long the step is.
        public let deltaTime: TimeInterval
        /// The entity whose `PhysicsSimulationComponent` governs the simulation, or the scene's first anchor.
        public let simulationEntity: Entity

        @MainActor public var simulationRootEntity: Entity? { simulationEntity }

        public var eventEntity: Entity? { simulationEntity }
    }

    /// A step has run, and moved its bodies' entities.
    public struct DidSimulate: Event, EntityEvent {
        public let deltaTime: TimeInterval
        public let simulationEntity: Entity

        @MainActor public var simulationRootEntity: Entity? { simulationEntity }

        public var eventEntity: Entity? { simulationEntity }
    }
}

/// Which of the shapes a cast meets it gives, as RealityKit's `CollisionCastQueryType`.
public enum CollisionCastQueryType: Hashable, Sendable {
    /// The nearest.
    case nearest
    /// Every one, nearest first.
    case all
    /// Any one, the first found.
    case any
}

/// Where a cast met a collision shape, as RealityKit's `CollisionCastHit`.
public struct CollisionCastHit: Equatable {

    /// The triangle of a static mesh a cast met.
    public struct TriangleHit: Equatable, Sendable {
        public var faceIndex: Int
        public var uv: SIMD2<Float>
    }

    public var entity: Entity
    public var position: SIMD3<Float>
    public var normal: SIMD3<Float>
    /// How far along the cast, from its start.
    public var distance: Float
    public var triangleHit: TriangleHit?
    /// Which of the entity's shapes it met.
    public var shapeIndex: Int

    public static func == (lhs: CollisionCastHit, rhs: CollisionCastHit) -> Bool {
        lhs.entity === rhs.entity && lhs.position == rhs.position && lhs.normal == rhs.normal
            && lhs.distance == rhs.distance && lhs.triangleHit == rhs.triangleHit && lhs.shapeIndex == rhs.shapeIndex
    }
}
