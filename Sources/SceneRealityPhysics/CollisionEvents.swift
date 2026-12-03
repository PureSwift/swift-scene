#if canImport(CBox3D)
import SceneCore
@_spi(SceneRealityEngine) import SceneReality

/// What the simulation tells a scene's subscribers as shapes touch, as RealityKit's `CollisionEvents`. A subscription
/// on either entity hears an event about both.
public enum CollisionEvents {

    /// Two entities began touching.
    public struct Began: Event, EntityEvent {
        public let entityA: Entity
        public let entityB: Entity
        /// Where they touch, in world space.
        public let position: SIMD3<Float>
        /// How hard they met: the impulses that keep them apart, summed.
        public let impulse: Float
        public let impulseDirection: SIMD3<Float>
        public let penetrationDistance: Float

        public var eventEntity: Entity? { entityA }
        public var otherEventEntity: Entity? { entityB }
    }

    /// Two entities are still touching, after a step.
    public struct Updated: Event, EntityEvent {
        public let entityA: Entity
        public let entityB: Entity
        public let position: SIMD3<Float>
        public let impulse: Float
        public let impulseDirection: SIMD3<Float>
        public let penetrationDistance: Float

        public var eventEntity: Entity? { entityA }
        public var otherEventEntity: Entity? { entityB }
    }

    /// Two entities stopped touching.
    public struct Ended: Event, EntityEvent {
        public let entityA: Entity
        public let entityB: Entity

        public var eventEntity: Entity? { entityA }
        public var otherEventEntity: Entity? { entityB }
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
#endif
