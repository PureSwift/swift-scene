import SceneCore

/// An element of a scene, as RealityKit's `Entity`: a name, components, a transform within its parent, and children.
///
/// An entity is an entity in a SceneCore `EntityStore`: its transform (`LocalTransform`), its parent (`Parent`) and its
/// other components are kept there, where systems and renderers read them. An entity made on its own has a store of
/// its own; added to another entity, or as a scene's anchor, it and its descendants move to that one's store.
@MainActor
open class Entity: Identifiable, Hashable, HasHierarchy, HasTransform {

    /// The store the entity's components are in.
    public private(set) var store: EntityStore

    /// The entity's identifier in `store`.
    public private(set) var entityID: EntityID

    /// The types of the components it has, in the order they were added; the transform is first.
    var componentTypes: [any Component.Type] = [Transform.self]

    public var name: String = ""

    /// A number for the entity, unique while it exists.
    public nonisolated var id: UInt64 { UInt64(UInt(bitPattern: ObjectIdentifier(self).hashValue)) }

    public private(set) weak var parent: Entity?

    var childList: [Entity] = []

    /// The animations stored in it, which `availableAnimations` lists.
    var storedAnimations: [AnimationResource] = []

    /// The scene it's in, through its anchor; nil while it isn't in one.
    public internal(set) weak var scene: Scene?

    /// Whether it, and the entities below it, take part in the scene: disabled ones aren't drawn or updated.
    public var isEnabled = true

    public required init() {
        let store = EntityStore()
        self.store = store
        self.entityID = store.createEntity()
        store[LocalTransform.self, entityID] = LocalTransform()
    }

    /// An entity with components, as RealityKit's `init(components:)`.
    public convenience init(components: [any Component]) {
        self.init()
        self.components.set(components)
    }

    isolated deinit {
        store.destroy(entityID)
    }

    public nonisolated static func == (lhs: Entity, rhs: Entity) -> Bool {
        lhs === rhs
    }

    public nonisolated func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(self))
    }

    // MARK: Components

    public var components: ComponentSet {
        get { ComponentSet(self) }
        set {}
    }

    /// Called when a component other than the transform is added, replaced or removed.
    func componentDidChange(_ type: any Component.Type) {}

    // MARK: State

    /// Whether it and every entity above it are enabled.
    public var isEnabledInHierarchy: Bool {
        isEnabled && (parent?.isEnabledInHierarchy ?? true)
    }

    /// Whether it's enabled in its hierarchy and in a scene.
    public var isActive: Bool {
        scene != nil && isEnabledInHierarchy
    }

    /// The nearest anchor at or above it.
    public var anchor: (any HasAnchoring)? {
        var current: Entity? = self
        while let entity = current {
            if let anchor = entity as? any HasAnchoring { return anchor }
            current = entity.parent
        }
        return nil
    }

    /// Whether it's below an anchor that holds it in place: here, an anchor in a scene.
    public var isAnchored: Bool {
        anchor != nil && scene != nil
    }

    // MARK: Hierarchy

    /// Its children, in order.
    public var children: ChildCollection {
        get { ChildCollection(self) }
        set {}
    }

    /// Adds a child last. An entity has one parent: adding it elsewhere moves it. Adding the entity itself or one above
    /// it does nothing.
    public func addChild(_ child: Entity, preservingWorldTransform: Bool = false) {
        insertChild(child, at: childList.count, preservingWorldTransform: preservingWorldTransform)
    }

    func insertChild(_ child: Entity, at index: Int, preservingWorldTransform: Bool = false) {
        guard child !== self, !isDescendant(of: child) else { return }
        let world = preservingWorldTransform ? child.transformMatrix(relativeTo: nil) : nil
        child.detach()
        if child.store !== store { child.move(to: store) }
        child.parent = self
        store[Parent.self, child.entityID] = Parent(entityID)
        childList.insert(child, at: min(max(index, 0), childList.count))
        if let world { child.setTransformMatrix(world, relativeTo: nil) }
        if let scene { child.join(scene) }
    }

    public func removeChild(_ child: Entity, preservingWorldTransform: Bool = false) {
        guard child.parent === self else { return }
        child.removeFromParent(preservingWorldTransform: preservingWorldTransform)
    }

    /// Takes it out of its parent, or its scene if it's an anchor there.
    public func removeFromParent(preservingWorldTransform: Bool = false) {
        let world = preservingWorldTransform ? transformMatrix(relativeTo: nil) : nil
        if let scene, parent == nil {
            scene.removeAnchorEntity(self)
        } else {
            detach()
        }
        if let world { setTransformMatrix(world, relativeTo: nil) }
    }

    /// Moves it under another parent, or out of its own for nil.
    public func setParent(_ parent: Entity?, preservingWorldTransform: Bool = false) {
        if let parent {
            parent.addChild(self, preservingWorldTransform: preservingWorldTransform)
        } else {
            removeFromParent(preservingWorldTransform: preservingWorldTransform)
        }
    }

    /// Takes it from its parent, leaving the scene with it.
    func detach() {
        guard let parent else { return }
        if scene != nil { leaveScene() }
        parent.childList.removeAll { $0 === self }
        store.removeComponent(Parent.self, from: entityID)
        self.parent = nil
    }

    /// Whether `ancestor` is this entity or above it.
    func isDescendant(of ancestor: Entity) -> Bool {
        var current: Entity? = self
        while let entity = current {
            if entity === ancestor { return true }
            current = entity.parent
        }
        return false
    }

    /// Moves it and its descendants to another store.
    func move(to newStore: EntityStore) {
        entityID = store.transfer(entityID, to: newStore)
        store = newStore
        for child in childList {
            child.move(to: newStore)
            newStore[Parent.self, child.entityID] = Parent(entityID)
        }
    }

    /// Puts it and its descendants in a scene.
    func join(_ scene: Scene) {
        visit { entity in
            entity.scene = scene
            scene.post(SceneEvents.DidAddEntity(entity: entity))
        }
    }

    /// Takes it and its descendants out of their scene.
    func leaveScene() {
        guard let scene else { return }
        scene.endAnimations(below: self)
        visit { entity in
            scene.post(SceneEvents.WillRemoveEntity(entity: entity))
            entity.scene = nil
        }
    }

    /// Calls the body for it and every entity below, parents first.
    func visit(_ body: (Entity) -> Void) {
        body(self)
        for child in childList { child.visit(body) }
    }

    /// The first entity with the name, it or below it, depth first.
    public func findEntity(named name: String) -> Entity? {
        if self.name == name { return self }
        for child in childList {
            if let found = child.findEntity(named: name) { return found }
        }
        return nil
    }

    // MARK: Copying

    /// A copy with the same name, state and components, and copies of its descendants if `recursive`. Components that
    /// are classes, as resources are, are shared.
    open func clone(recursive: Bool) -> Self {
        let copy = Self.init()
        copy.name = name
        copy.isEnabled = isEnabled
        copy.storedAnimations = storedAnimations
        for type in componentTypes {
            if let component = component(type) { copy.setComponent(component) }
        }
        if recursive {
            for child in childList { copy.addChild(child.clone(recursive: true)) }
        }
        return copy
    }
}

// MARK: - Children

extension Entity {

    /// An entity's children, as RealityKit's `Entity.ChildCollection`: changing it changes the hierarchy.
    @MainActor
    public struct ChildCollection: @MainActor RandomAccessCollection {

        let owner: Entity

        init(_ owner: Entity) {
            self.owner = owner
        }

        public var startIndex: Int { 0 }
        public var endIndex: Int { owner.childList.count }

        public subscript(position: Int) -> Entity { owner.childList[position] }

        public func append(_ child: Entity) {
            owner.addChild(child)
        }

        public func append<S: Sequence>(contentsOf children: S) where S.Element: Entity {
            for child in children { owner.addChild(child) }
        }

        public func insert(_ child: Entity, beforeIndex index: Int) {
            owner.insertChild(child, at: index)
        }

        public func remove(_ child: Entity) {
            owner.removeChild(child)
        }

        public func remove(at index: Int) {
            owner.removeChild(owner.childList[index])
        }

        public func removeAll() {
            for child in owner.childList { owner.removeChild(child) }
        }

        /// Puts these children in place of the ones there.
        public func replaceAll<S: Sequence>(_ children: S) where S.Element: Entity {
            removeAll()
            append(contentsOf: children)
        }
    }
}

// MARK: - Roles

/// An entity in a hierarchy, as RealityKit's `HasHierarchy`. Every entity is one.
@MainActor
public protocol HasHierarchy: AnyObject {}

/// An entity with a transform, as RealityKit's `HasTransform`. Every entity is one.
@MainActor
public protocol HasTransform: HasHierarchy {}
