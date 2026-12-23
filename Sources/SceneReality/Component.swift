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

/// A component that isn't copied or saved with its entity, as RealityKit's `TransientComponent`.
public protocol TransientComponent: Component {}

/// The component types registered so far.
enum ComponentRegistry {

    nonisolated(unsafe) private static var types: [ObjectIdentifier: any Component.Type] = [:]
    private static let lock = NSLock()

    static func register(_ type: any Component.Type) {
        lock.lock()
        defer { lock.unlock() }
        types[ObjectIdentifier(type)] = type
    }

    /// The type of a name, with its module's or without.
    static func type(named name: String) -> (any Component.Type)? {
        registered.first { String(reflecting: $0) == name || String(describing: $0) == name }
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
        let rotation = Quaternion(angle: yaw, around: SIMD3(0, 1, 0))
            * Quaternion(angle: pitch, around: SIMD3(1, 0, 0))
            * Quaternion(angle: roll, around: SIMD3(0, 0, 1))
        self.init(rotation: rotation)
    }
}

extension BoundingBox: Codable {
    private enum CodingKeys: String, CodingKey { case min, max }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(min: try values.decode(SIMD3<Float>.self, forKey: .min), max: try values.decode(SIMD3<Float>.self, forKey: .max))
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(min, forKey: .min)
        try values.encode(max, forKey: .max)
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
    public struct ComponentSet {

        public let entity: Entity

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
        @_disfavoredOverload
        public subscript(_ type: any Component.Type) -> (any Component)? {
            get { entity.component(type) }
            nonmutating set { self[componentType: type] = newValue }
        }

        public subscript<T: Component>(componentType type: T.Type) -> T? {
            get { entity.component(type) }
            nonmutating set { self[type] = newValue }
        }

        @_disfavoredOverload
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

        /// Adds a component an encoded one makes, as RealityKit's: its type is found by name among those registered,
        /// and must be `Decodable`.
        public func set(qualifiedComponentName: String, representation: some Encodable) throws {
            guard let type = ComponentRegistry.type(named: qualifiedComponentName) else {
                throw RealityKitError.resourceNotFound(qualifiedComponentName)
            }
            guard let decodable = type as? any (Component & Decodable).Type else {
                throw RealityKitError.unreadable("\(qualifiedComponentName) isn't Decodable")
            }
            func decode<T: Component & Decodable>(_ type: T.Type, from data: Data) throws -> any Component {
                try JSONDecoder().decode(type, from: data)
            }
            entity.setComponent(try decode(decodable, from: JSONEncoder().encode(representation)))
        }

        /// The entity's component of a type, changed at once, as every change is here: RealityKit's animate some within
        /// SwiftUI's animations.
        public subscript<T: Component>(withoutAnimation type: T.Type) -> T? {
            get { entity.component(type) }
            nonmutating set { self[type] = newValue }
        }

        public var count: Int { entity.componentTypes.count }

        public var isEmpty: Bool { entity.componentTypes.isEmpty }
    }
}

extension Entity.ComponentSet: @MainActor BidirectionalCollection {

    /// A place in an entity's components, which adding or removing one may put another in.
    public struct Index: Comparable, Hashable, Sendable {
        let offset: Int

        public static func < (lhs: Index, rhs: Index) -> Bool { lhs.offset < rhs.offset }
    }

    /// The places in an entity's components.
    public struct Indices: BidirectionalCollection, Sendable {
        let range: Range<Int>

        public typealias Index = Entity.ComponentSet.Index
        public typealias Element = Entity.ComponentSet.Index

        public var startIndex: Index { Index(offset: range.lowerBound) }
        public var endIndex: Index { Index(offset: range.upperBound) }
        public var indices: Indices { self }
        public func index(after i: Index) -> Index { Index(offset: i.offset + 1) }
        public func index(before i: Index) -> Index { Index(offset: i.offset - 1) }
        public func formIndex(after i: inout Index) { i = index(after: i) }
        public func distance(from start: Index, to end: Index) -> Int { end.offset - start.offset }
        public subscript(position: Index) -> Index { position }
        public subscript(bounds: Range<Index>) -> Indices {
            Indices(range: bounds.lowerBound.offset..<bounds.upperBound.offset)
        }
    }

    public var startIndex: Index { Index(offset: 0) }
    public var endIndex: Index { Index(offset: entity.componentTypes.count) }
    public var indices: Indices { Indices(range: 0..<entity.componentTypes.count) }
    public func index(after index: Index) -> Index { Index(offset: index.offset + 1) }
    public func index(before index: Index) -> Index { Index(offset: index.offset - 1) }
    public func formIndex(after i: inout Index) { i = index(after: i) }
    public func distance(from start: Index, to end: Index) -> Int { end.offset - start.offset }

    public subscript(position: Index) -> any Component {
        entity.component(entity.componentTypes[position.offset])!
    }

    /// Goes through the components there are now.
    public struct Iterator: IteratorProtocol {
        var components: IndexingIterator<[any Component]>

        public mutating func next() -> (any Component)? { components.next() }
    }

    public func makeIterator() -> Iterator {
        Iterator(components: entity.componentTypes.compactMap { entity.component($0) }.makeIterator())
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
        ImplicitChanges.recording?.willChange(T.self, of: self)
        let isNew = !store.hasComponent(T.self, for: entityID)
        if isNew, let simulated = T.self as? any SimulatedComponent.Type {
            SimulationRegistry.register(simulated.simulation)
        }
        store[T.self, entityID] = component
        if isNew { componentTypes.append(T.self) }
        componentDidChange(T.self)
        if let model = component as? ModelComponent { addPoses(for: model.mesh) }
        guard let scene, scene.hearsComponents else { return }
        if isNew {
            scene.post(ComponentEvents.DidAdd(entity: self, componentType: T.self))
            if isActive { scene.post(ComponentEvents.DidActivate(entity: self, componentType: T.self)) }
        } else {
            scene.post(ComponentEvents.DidChange(entity: self, componentType: T.self))
        }
    }

    func hasComponent(_ type: any Component.Type) -> Bool {
        if type == Transform.self { return true }
        func has<T: Component>(_ type: T.Type) -> Bool { store.hasComponent(T.self, for: entityID) }
        return has(type)
    }

    func removeComponent(_ type: any Component.Type) {
        guard type != Transform.self else { return }
        if let scene, scene.hearsComponents, hasComponent(type) {
            if isActive { scene.post(ComponentEvents.WillDeactivate(entity: self, componentType: type)) }
            scene.post(ComponentEvents.WillRemove(entity: self, componentType: type))
        }
        func remove<T: Component>(_ type: T.Type) -> Bool {
            store.removeComponent(T.self, from: entityID) != nil
        }
        guard remove(type) else { return }
        componentTypes.removeAll { $0 == type }
        componentDidChange(type)
    }
}

/// What entities share and files are read into: meshes, textures, animations, sounds, as RealityKit's `Resource`.
public protocol Resource: Sendable {}
