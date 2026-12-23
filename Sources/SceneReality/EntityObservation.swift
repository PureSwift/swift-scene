import Observation
import SceneCore

/// What an entity tells observers of, as key paths for an `ObservationRegistrar`.
final class EntityObservation: Observation.Observable, @unchecked Sendable {

    private let registrar = ObservationRegistrar()

    // Only named, never read: an entity holds the values.
    var transform: Void { () }
    var name: Void { () }
    var isEnabled: Void { () }
    var children: Void { () }
    var components: Void { () }

    func access(_ key: KeyPath<EntityObservation, Void>) {
        registrar.access(self, keyPath: key)
    }

    func didChange(_ key: KeyPath<EntityObservation, Void>) {
        registrar.withMutation(of: self, keyPath: key) {}
    }
}

extension Entity {

    /// Its properties, read so that `withObservationTracking`, or SwiftUI, hears of their changes.
    public var observable: Observable {
        get {
            if observation == nil { observation = EntityObservation() }
            return Observable(entity: self)
        }
        set {}
    }

    /// An entity's properties for observers, as RealityKit's `Entity.Observable`.
    @MainActor
    public struct Observable {

        let entity: Entity

        private func read<T>(_ key: KeyPath<EntityObservation, Void>, _ value: KeyPath<Entity, T>) -> T {
            entity.observation?.access(key)
            return entity[keyPath: value]
        }

        public var transform: Transform {
            get { read(\.transform, \.transform) }
            nonmutating set { entity.transform = newValue }
        }

        public var position: SIMD3<Float> {
            get { read(\.transform, \.position) }
            nonmutating set { entity.position = newValue }
        }

        public var orientation: Quaternion {
            get { read(\.transform, \.orientation) }
            nonmutating set { entity.orientation = newValue }
        }

        public var scale: SIMD3<Float> {
            get { read(\.transform, \.scale) }
            nonmutating set { entity.scale = newValue }
        }

        public var name: String {
            get { read(\.name, \.name) }
            nonmutating set { entity.name = newValue }
        }

        public var isEnabled: Bool {
            get { read(\.isEnabled, \.isEnabled) }
            nonmutating set { entity.isEnabled = newValue }
        }

        public var children: ChildCollection {
            get { read(\.children, \.children) }
            nonmutating set {}
        }

        public var components: Components {
            get { Components(entity: entity) }
            nonmutating set {}
        }

        /// An entity's components for observers: reading any hears of changes to all.
        @MainActor
        public struct Components {

            let entity: Entity

            public subscript<T: Component>(type: T.Type) -> T? {
                get {
                    entity.observation?.access(type == Transform.self ? \.transform : \.components)
                    return entity.components[type]
                }
                nonmutating set { entity.components[type] = newValue }
            }
        }
    }
}

/// Entities can be given to what takes anything observable, as RealityKit's can. Only what's read through `observable`
/// is followed.
extension Entity: Observation.Observable {}

extension AnimationPlaybackController: Observation.Observable {}
