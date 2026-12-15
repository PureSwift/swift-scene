#if canImport(Spatial)
public import Spatial
#endif
import SceneCore

/// Lets people pick an entity up, as RealityKit's `ManipulationComponent`. In a `RealityView` the pointer drags it along
/// the plane that faces the camera; turning two fingers on a trackpad turns it, and pinching them scales it, where its dynamics let it.
/// It needs an `InputTargetComponent` and a collision shape, which `configureEntity` gives it.
public struct ManipulationComponent: Component {

    /// What becomes of an entity that's let go of.
    public struct ReleaseBehavior: Hashable, Sendable {
        let resets: Bool
        /// It goes back to where it was picked up.
        public static var reset: ReleaseBehavior { ReleaseBehavior(resets: true) }
        public static var stay: ReleaseBehavior { ReleaseBehavior(resets: false) }
    }

    /// Whether it sounds as it's picked up and let go of: kept, as there are no such sounds here.
    public struct AudioConfiguration: Hashable, Sendable {
        let plays: Bool
        public static var `default`: AudioConfiguration { AudioConfiguration(plays: true) }
        public static var none: AudioConfiguration { AudioConfiguration(plays: false) }
    }

    public struct Dynamics: Hashable, Sendable {

        public struct TranslationBehavior: Hashable, Sendable {
            @_spi(SceneRealityEngine) public let isAllowed: Bool
            public static var none: TranslationBehavior { TranslationBehavior(isAllowed: false) }
            public static var unconstrained: TranslationBehavior { TranslationBehavior(isAllowed: true) }
        }

        public struct RotationBehavior: Hashable, Sendable {
            @_spi(SceneRealityEngine) public let isAllowed: Bool
            public static var none: RotationBehavior { RotationBehavior(isAllowed: false) }
            public static var unconstrained: RotationBehavior { RotationBehavior(isAllowed: true) }
        }

        public struct ScalingBehavior: Hashable, Sendable {
            @_spi(SceneRealityEngine) public let isAllowed: Bool
            public static var none: ScalingBehavior { ScalingBehavior(isAllowed: false) }
            public static var unconstrained: ScalingBehavior { ScalingBehavior(isAllowed: true) }
        }

        /// How heavy it feels: kept, as an entity stays under the pointer here.
        public struct Inertia: Hashable, Sendable {
            let level: Int
            public static var zero: Inertia { Inertia(level: 0) }
            public static var low: Inertia { Inertia(level: 1) }
            public static var medium: Inertia { Inertia(level: 2) }
            public static var high: Inertia { Inertia(level: 3) }
        }

        public var translationBehavior = TranslationBehavior.unconstrained
        /// Turning with one hand, or the pointer.
        public var primaryRotationBehavior = RotationBehavior.unconstrained
        /// Turning with two hands: kept, as there's one pointer.
        public var secondaryRotationBehavior = RotationBehavior.unconstrained
        public var scalingBehavior = ScalingBehavior.unconstrained
        public var inertia = Inertia.low

        public init() {}
    }

    /// On a part of an entity, picks up another instead.
    public struct HitTarget: Component {
        public weak var redirectedEntity: Entity?

        public init(redirectedEntity: Entity? = nil) {
            self.redirectedEntity = redirectedEntity
        }
    }

    /// What's holding an entity: here, the pointer.
    public struct InputDevice: Hashable, Sendable {

        public enum Chirality: Hashable, Sendable {
            case left
            case right
        }

        public enum Kind: Int, Hashable, Sendable {
            case indirectPinch
            case directPinch
            case pointer

            public struct Set: OptionSet, Hashable, Sendable {
                public var rawValue: Int
                public init(rawValue: Int) { self.rawValue = rawValue }
                public init(_ kind: Kind) { rawValue = 1 << kind.rawValue }

                public static var indirectPinch: Set { Set(.indirectPinch) }
                public static var directPinch: Set { Set(.directPinch) }
                public static var pointer: Set { Set(.pointer) }
                public static var all: Set { [.indirectPinch, .directPinch, .pointer] }
            }
        }

        public let kind: Kind
        /// Which hand: a pointer's in neither.
        public let chirality: Chirality?

        #if canImport(Spatial)
        /// Where the hand is: a pointer's nowhere in the scene.
        @available(macOS 26.0, iOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
        public var pose: Pose3DFloat? { nil }
        #endif

        @_spi(SceneRealityEngine) public static let pointer = InputDevice(kind: .pointer, chirality: nil)
    }

    public var dynamics = Dynamics()
    public var releaseBehavior = ReleaseBehavior.reset
    public var audioConfiguration = AudioConfiguration.default

    public init() {}
}

/// What happens to an entity that's picked up, as RealityKit's `ManipulationEvents`.
public enum ManipulationEvents {

    public typealias InputDeviceSet = Set<ManipulationComponent.InputDevice>

    public struct WillBegin: EntityEvent {
        public let entity: Entity
        public let inputDeviceSet: InputDeviceSet
        let pivot: SIMD3<Float>
        public var eventEntity: Entity? { entity }

        @_spi(SceneRealityEngine) public init(entity: Entity, inputDeviceSet: InputDeviceSet, pivot: SIMD3<Float>) {
            self.entity = entity
            self.inputDeviceSet = inputDeviceSet
            self.pivot = pivot
        }

        #if canImport(Spatial)
        /// Where it's held, in its own space.
        @available(macOS 26.0, iOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
        public var pivotPoint: Point3DFloat { Point3DFloat(x: pivot.x, y: pivot.y, z: pivot.z) }
        #endif
    }

    public struct DidUpdateTransform: EntityEvent {
        public let entity: Entity
        public let inputDeviceSet: InputDeviceSet
        let pivot: SIMD3<Float>
        public var eventEntity: Entity? { entity }

        @_spi(SceneRealityEngine) public init(entity: Entity, inputDeviceSet: InputDeviceSet, pivot: SIMD3<Float>) {
            self.entity = entity
            self.inputDeviceSet = inputDeviceSet
            self.pivot = pivot
        }

        #if canImport(Spatial)
        /// Where it's held, in its own space.
        @available(macOS 26.0, iOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
        public var pivotPoint: Point3DFloat { Point3DFloat(x: pivot.x, y: pivot.y, z: pivot.z) }
        #endif
    }

    /// It's being let go of, before it goes anywhere.
    public struct WillRelease: EntityEvent {
        public let entity: Entity
        public let inputDeviceSet: InputDeviceSet
        public let wasCancelled: Bool
        public var eventEntity: Entity? { entity }

        @_spi(SceneRealityEngine) public init(entity: Entity, inputDeviceSet: InputDeviceSet, wasCancelled: Bool) {
            self.entity = entity
            self.inputDeviceSet = inputDeviceSet
            self.wasCancelled = wasCancelled
        }
    }

    /// It's where it'll stay.
    public struct WillEnd: EntityEvent {
        public let entity: Entity
        public var eventEntity: Entity? { entity }

        @_spi(SceneRealityEngine) public init(entity: Entity) { self.entity = entity }
    }

    /// Another hand has it. Never sent here: there's one pointer.
    public struct DidHandOff: EntityEvent {
        public let entity: Entity
        public let oldInputDeviceSet: InputDeviceSet
        public let newInputDeviceSet: InputDeviceSet
        public var eventEntity: Entity? { entity }
    }
}
