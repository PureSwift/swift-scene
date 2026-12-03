import Foundation
import SceneCore

/// Data an entity carries, as RealityKit's `Component`: a value an entity has at most one of per type, which systems
/// read and change.
public protocol Component {}

public extension Component {

    /// Makes the type known, as RealityKit asks before a component is used. Here any type can be used without it; the
    /// names are kept for files and debugging.
    static func registerComponent() {
        ComponentRegistry.register(Self.self)
    }
}

/// The component types registered so far.
enum ComponentRegistry {

    nonisolated(unsafe) private static var types: [ObjectIdentifier: any Component.Type] = [:]
    private static let lock = NSLock()

    static func register(_ type: any Component.Type) {
        lock.lock()
        defer { lock.unlock() }
        types[ObjectIdentifier(type)] = type
    }

    static var registered: [any Component.Type] {
        lock.lock()
        defer { lock.unlock() }
        return Array(types.values)
    }
}

// SceneCore's transform is RealityKit's `Transform`: scale, then rotation, then translation.
extension Transform: Component {}

public extension Transform {

    /// A rotation by Euler angles in radians, pitch about x, yaw about y and roll about z, as RealityKit's.
    init(pitch: Float, yaw: Float, roll: Float) {
        let rotation = Quaternion(angle: yaw, axis: SIMD3(0, 1, 0))
            * Quaternion(angle: pitch, axis: SIMD3(1, 0, 0))
            * Quaternion(angle: roll, axis: SIMD3(0, 0, 1))
        self.init(rotation: rotation)
    }
}

public extension BoundingBox {

    /// The radius of the sphere about the centre that holds the box; 0 for an empty box.
    var boundingRadius: Float {
        isEmpty ? 0 : halfExtents.length
    }
}

// MARK: - Component sets

extension Entity {

    /// An entity's components, as RealityKit's `Entity.ComponentSet`: one of each type, its transform among them.
    @MainActor
    public struct ComponentSet: @MainActor Sequence {

        let entity: Entity

        init(_ entity: Entity) {
            self.entity = entity
        }

        /// The entity's component of a type; setting nil removes it.
        public subscript<T: Component>(_ type: T.Type) -> T? {
            get { entity.component(type) }
            nonmutating set {
                if let newValue { entity.setComponent(newValue) } else { entity.removeComponent(type) }
            }
        }

        /// The entity's component of a type given at run time.
        public subscript(componentType type: any Component.Type) -> (any Component)? {
            get { entity.component(type) }
            nonmutating set {
                if let newValue { entity.setComponent(newValue) } else { entity.removeComponent(type) }
            }
        }

        /// Adds a component, or replaces the one of its type.
        public func set<T: Component>(_ component: T) {
            entity.setComponent(component)
        }

        /// Adds components, each replacing the one of its type.
        public func set(_ components: [any Component]) {
            for component in components { entity.setComponent(component) }
        }

        public func has(_ type: any Component.Type) -> Bool {
            entity.hasComponent(type)
        }

        public func remove(_ type: any Component.Type) {
            entity.removeComponent(type)
        }

        /// Removes every component but the transform.
        public func removeAll() {
            for type in entity.componentTypes where type != Transform.self {
                entity.removeComponent(type)
            }
        }

        public var count: Int { entity.componentTypes.count }

        public func makeIterator() -> IndexingIterator<[any Component]> {
            entity.componentTypes.compactMap { entity.component($0) }.makeIterator()
        }
    }
}

// MARK: - Storage

extension Entity {

    /// The component of a type, read from the store; the transform is the store's `LocalTransform`.
    func component<T: Component>(_ type: T.Type) -> T? {
        if type == Transform.self { return transform as? T }
        return store[T.self, entityID]
    }

    func component(_ type: any Component.Type) -> (any Component)? {
        func read<T: Component>(_ type: T.Type) -> (any Component)? {
            let typed: T? = component(type)
            return typed
        }
        return read(type)
    }

    func setComponent<T: Component>(_ component: T) {
        storeComponent(component)
    }

    func setComponent(_ component: any Component) {
        func write<T: Component>(_ component: T) { storeComponent(component) }
        write(component)
    }

    /// Adds or replaces the component of its static type.
    private func storeComponent<T: Component>(_ component: T) {
        if let transform = component as? Transform {
            self.transform = transform
            return
        }
        let isNew = !store.hasComponent(T.self, for: entityID)
        if isNew, let simulated = T.self as? any SimulatedComponent.Type {
            SimulationRegistry.register(simulated.simulation)
        }
        store[T.self, entityID] = component
        if isNew { componentTypes.append(T.self) }
        componentDidChange(T.self)
    }

    func hasComponent(_ type: any Component.Type) -> Bool {
        if type == Transform.self { return true }
        func has<T: Component>(_ type: T.Type) -> Bool { store.hasComponent(T.self, for: entityID) }
        return has(type)
    }

    func removeComponent(_ type: any Component.Type) {
        guard type != Transform.self else { return }
        func remove<T: Component>(_ type: T.Type) -> Bool {
            store.removeComponent(T.self, from: entityID) != nil
        }
        guard remove(type) else { return }
        componentTypes.removeAll { $0 == type }
        componentDidChange(type)
    }
}
