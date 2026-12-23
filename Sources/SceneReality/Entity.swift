import SceneCore

/// An element of a scene, as RealityKit's `Entity`: a name, components, a transform within its parent, and children.
///
/// An entity is an entity in a SceneCore `EntityStore`: its transform (`LocalTransform`), its parent (`Parent`) and its
/// other components are kept there, where systems and renderers read them. An entity made on its own has a store of
/// its own; added to another entity, or as a scene's anchor, it and its descendants move to that one's store.
@MainActor
open class Entity: Identifiable, Hashable, HasHierarchy, HasTransform, HasSynchronization,
                   @MainActor CustomDebugStringConvertible {

    /// The store the entity's components are in.
    public private(set) var store: EntityStore

    /// The entity's identifier in `store`.
    public private(set) var entityID: EntityID

    /// The types of the components it has, in the order they were added; the transform is first.
    var componentTypes: [any Component.Type] = [Transform.self]

    /// What components of other modules draw at an entity.
    @_spi(SceneRealityEngine) public static var componentDrawings: [(Entity) -> ModelComponent?] = []

    #if (canImport(AVFoundation) && canImport(Darwin))
    /// The screen its video's shown on.
    var videoScreen: VideoScreen?
    #endif

    /// The screen its image's shown on.
    var imageScreen: VideoScreen?

    public var name: String = "" {
        didSet { observation?.didChange(\.name) }
    }

    /// A number for the entity, unique while it exists.
    public typealias ID = UInt64

    public nonisolated var id: UInt64 { UInt64(UInt(bitPattern: ObjectIdentifier(self).hashValue)) }

    public private(set) weak var parent: Entity?

    var childList: [Entity] = [] {
        didSet { observation?.didChange(\.children) }
    }

    /// Tells what reads it through `observable` of changes; nil until something does.
    var observation: EntityObservation?

    /// Values it's been given by name, for animations and `parameters`.
    var parameterValues: [String: any BindableData] = [:]

    /// What animations are adding to those values while they play.
    var animatedParameterValues: [String: any BindableData] = [:]

    /// Its mesh as its blend shapes' weights and skeletons' poses leave it.
    var deformed: DeformedMesh?

    /// What to cancel when it's disabled or leaves its scene.
    var activeSubscriptions: [any Cancellable] = []

    /// The animations stored in it, which `availableAnimations` lists.
    var storedAnimations: [AnimationResource] = []

    /// The scene it's in, through its anchor; nil while it isn't in one.
    public internal(set) weak var scene: Scene?

    /// Whether it, and the entities below it, take part in the scene: disabled ones aren't drawn or updated.
    public var isEnabled = true {
        didSet {
            guard oldValue != isEnabled else { return }
            observation?.didChange(\.isEnabled)
            guard let scene, parent?.isEnabledInHierarchy ?? true, isHeld else { return }
            visitEnabled(asThough: true) { $0.tellActivity(isActive: isEnabled, in: scene) }
        }
    }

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

    public convenience init<each T: Component>(components: repeat each T) {
        self.init()
        repeat self.components.set(each components)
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

    /// Called when a component is added, replaced or removed.
    func componentDidChange(_ type: any Component.Type) {
        observation?.didChange(\.components)
    }

    // MARK: State

    /// Whether it and every entity above it are enabled.
    public var isEnabledInHierarchy: Bool {
        isEnabled && (parent?.isEnabledInHierarchy ?? true)
    }

    /// Whether the anchors it's below are to what there is.
    var isHeld: Bool {
        if self is any HasAnchoring, let anchoring = components[AnchoringComponent.self], !anchoring.isAvailable { return false }
        return parent?.isHeld ?? true
    }

    /// Whether it's enabled in its hierarchy, and anchored in a scene.
    public var isActive: Bool {
        scene != nil && isEnabledInHierarchy && isHeld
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
        anchor != nil && scene != nil && isHeld
    }

    // MARK: Hierarchy

    /// Its children, in order.
    public var children: ChildCollection {
        get { ChildCollection(self) }
        set {}
    }

    /// Adds a child last. An entity has one parent: adding it elsewhere moves it. Adding the entity itself or one above
    /// it does nothing.
    /// One that's a child already stays where it is among them.
    public func addChild(_ child: Entity, preservingWorldTransform: Bool = false) {
        guard child.parent !== self else { return }
        insertChild(child, at: childList.count, preservingWorldTransform: preservingWorldTransform)
    }

    func insertChild(_ child: Entity, at index: Int, preservingWorldTransform: Bool = false) {
        guard child !== self, !isDescendant(of: child) else { return }
        var index = index
        if child.parent === self, let current = childList.firstIndex(where: { $0 === child }) {
            // It goes before the child that's there now, which moves up as it's taken out from before it.
            if current < index { index -= 1 }
            if current == index { return }
        }
        let world = preservingWorldTransform ? child.transformMatrix(relativeTo: nil) : nil
        let previous = child.parent
        child.detach()
        if child.store !== store { child.move(to: store) }
        child.parent = self
        store[Parent.self, child.entityID] = Parent(entityID)
        childList.insert(child, at: min(max(index, 0), childList.count))
        if let world { child.setTransformMatrix(world, relativeTo: nil) }
        if let scene {
            child.join(scene)
            scene.post(SceneEvents.DidReparentEntity(child: child, previousParent: previous))
        }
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
            if scene.hasSubscribers(to: ComponentEvents.DidAdd.self) {
                for type in entity.componentTypes {
                    scene.post(ComponentEvents.DidAdd(entity: entity, componentType: type))
                }
            }
        }
        if isActive { visitEnabled { $0.tellActivity(isActive: true, in: scene) } }
    }

    /// Takes it and its descendants out of their scene.
    func leaveScene() {
        guard let scene else { return }
        scene.endAnimations(below: self)
        if let audio = scene.audioIfAny { visit { audio.stop(on: $0) } }
        if isActive { visitEnabled { $0.tellActivity(isActive: false, in: scene) } }
        visit { entity in
            if scene.hasSubscribers(to: ComponentEvents.WillRemove.self) {
                for type in entity.componentTypes {
                    scene.post(ComponentEvents.WillRemove(entity: entity, componentType: type))
                }
            }
            scene.post(SceneEvents.WillRemoveEntity(entity: entity))
            entity.scene = nil
        }
    }

    /// Calls the body for it and every entity below, parents first.
    func visit(_ body: (Entity) -> Void) {
        body(self)
        for child in childList { child.visit(body) }
    }

    /// Calls the body for it and every entity below that's enabled, as are all between.
    func visitEnabled(asThough enabled: Bool = false, _ body: (Entity) -> Void) {
        guard enabled || isEnabled else { return }
        body(self)
        for child in childList { child.visitEnabled(body) }
    }

    /// Tells its scene it has begun to take part, or is about to stop.
    func tellActivity(isActive: Bool, in scene: Scene) {
        if isActive {
            scene.post(SceneEvents.DidActivateEntity(entity: self))
            guard scene.hasSubscribers(to: ComponentEvents.DidActivate.self) else { return }
            for type in componentTypes { scene.post(ComponentEvents.DidActivate(entity: self, componentType: type)) }
        } else {
            let ending = activeSubscriptions
            activeSubscriptions = []
            for subscription in ending { subscription.cancel() }
            scene.post(SceneEvents.WillDeactivateEntity(entity: self))
            guard scene.hasSubscribers(to: ComponentEvents.WillDeactivate.self) else { return }
            for type in componentTypes { scene.post(ComponentEvents.WillDeactivate(entity: self, componentType: type)) }
        }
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
        copy.parameterValues = parameterValues
        for type in componentTypes where !(type is any TransientComponent.Type) {
            if let component = component(type) { copy.setComponent(component) }
        }
        if recursive {
            for child in childList { copy.addChild(child.clone(recursive: true)) }
        }
        copy.didClone(from: self)
        return copy
    }

    /// Called on a copy once it's made, for a subclass to copy what it adds. Does nothing itself.
    open func didClone(from source: Entity) {}

    /// Its name, type and components, and those of the entities below it, a line each.
    public var debugDescription: String {
        var lines: [String] = []
        func describe(_ entity: Entity, indent: String) {
            lines.append("\(indent)▿ '\(entity.name)' : \(Swift.type(of: entity))")
            for type in entity.componentTypes { lines.append("\(indent)  ⟐ \(type)") }
            for child in entity.childList { describe(child, indent: indent + "  ") }
        }
        describe(self, indent: "")
        return lines.joined(separator: "\n")
    }
}

// MARK: - Children

/// Entities in order, as RealityKit's `EntityCollection`.
@MainActor
public protocol EntityCollection: Collection where Element == Entity, Index == Int {
    mutating func append(_ entity: Entity)
    mutating func append<S: Sequence>(contentsOf sequence: S) where S.Element: Entity
    mutating func insert(_ entity: Entity, beforeIndex index: Int)
    mutating func insert<S: Sequence>(contentsOf sequence: S, beforeIndex index: Int) where S.Element: Entity
    mutating func remove(_ entity: Entity)
    mutating func remove(at index: Int)
    mutating func removeAll()
    mutating func removeAll(where shouldBeRemoved: (Entity) throws -> Bool) rethrows
    mutating func replaceAll<S: Sequence>(_ entities: S) where S.Element: Entity
}

public extension EntityCollection {

    mutating func append(_ entity: Entity) { append(contentsOf: [entity]) }

    mutating func insert(_ entity: Entity, beforeIndex index: Int) { insert(contentsOf: [entity], beforeIndex: index) }

    mutating func removeAll(where shouldBeRemoved: (Entity) throws -> Bool) rethrows {
        for entity in try filter(shouldBeRemoved) { remove(entity) }
    }
}

extension Entity {

    /// An entity's children, as RealityKit's `Entity.ChildCollection`: changing it changes the hierarchy.
    @MainActor
    public struct ChildCollection: @MainActor RandomAccessCollection, @MainActor EntityCollection,
                                   @MainActor CustomStringConvertible {

        let owner: Entity

        init(_ owner: Entity) {
            self.owner = owner
        }

        public var startIndex: Int { 0 }
        public var endIndex: Int { owner.childList.count }
        public func index(after i: Int) -> Int { i + 1 }
        public func index(before i: Int) -> Int { i - 1 }

        /// Setting one puts the new child where the old one was.
        public subscript(position: Int) -> Entity {
            get { owner.childList[position] }
            nonmutating set {
                guard newValue !== owner.childList[position] else { return }
                owner.removeChild(owner.childList[position])
                owner.insertChild(newValue, at: Swift.min(position, owner.childList.count))
            }
        }

        /// Goes through a collection's elements in order.
        public struct IndexingIterator<Elements: Collection>: IteratorProtocol, Sequence {
            let elements: Elements
            var index: Elements.Index

            init(_ elements: Elements) {
                self.elements = elements
                index = elements.startIndex
            }

            public mutating func next() -> Elements.Element? {
                guard index != elements.endIndex else { return nil }
                defer { elements.formIndex(after: &index) }
                return elements[index]
            }
        }

        /// Goes through the children there are now, whatever's done to the hierarchy meanwhile.
        public func makeIterator() -> IndexingIterator<[Entity]> { IndexingIterator(owner.childList) }

        public var description: String { owner.childList.description }

        public func append(_ child: Entity) {
            append(child, preservingWorldTransform: false)
        }

        public func append(_ child: Entity, preservingWorldTransform: Bool = false) {
            owner.addChild(child, preservingWorldTransform: preservingWorldTransform)
        }

        public func append<S: Sequence>(contentsOf children: S) where S.Element: Entity {
            for child in Array(children) { owner.addChild(child) }
        }

        public func append(contentsOf children: ChildCollection, preservingWorldTransforms: Bool = false) {
            for child in children { owner.addChild(child, preservingWorldTransform: preservingWorldTransforms) }
        }

        public func append<S: Sequence>(contentsOf children: S, preservingWorldTransforms: Bool) where S.Element: Entity {
            for child in Array(children) { owner.addChild(child, preservingWorldTransform: preservingWorldTransforms) }
        }

        public func insert(_ child: Entity, beforeIndex index: Int) {
            owner.insertChild(child, at: index)
        }

        public func insert(_ child: Entity, beforeIndex index: Int, preservingWorldTransform: Bool) {
            owner.insertChild(child, at: index, preservingWorldTransform: preservingWorldTransform)
        }

        public func insert<S: Sequence>(contentsOf sequence: S, beforeIndex index: Int) where S.Element: Entity {
            for (offset, child) in Array(sequence).enumerated() { owner.insertChild(child, at: index + offset) }
        }

        public func insert<S: Sequence>(contentsOf sequence: S, beforeIndex index: Int,
                                        preservingWorldTransforms: Bool) where S.Element: Entity {
            for (offset, child) in Array(sequence).enumerated() {
                owner.insertChild(child, at: index + offset, preservingWorldTransform: preservingWorldTransforms)
            }
        }

        public func remove(_ child: Entity) {
            remove(child, preservingWorldTransform: false)
        }

        public func remove(_ child: Entity, preservingWorldTransform: Bool = false) {
            owner.removeChild(child, preservingWorldTransform: preservingWorldTransform)
        }

        public func remove(at index: Int) {
            remove(at: index, preservingWorldTransform: false)
        }

        public func remove(at index: Int, preservingWorldTransform: Bool = false) {
            owner.removeChild(owner.childList[index], preservingWorldTransform: preservingWorldTransform)
        }

        public func removeAll() {
            removeAll(preservingWorldTransforms: false)
        }

        public func removeAll(keepCapacity: Bool = false, preservingWorldTransforms: Bool = false) {
            removeAll(preservingWorldTransforms: preservingWorldTransforms)
        }

        public func removeAll(preservingWorldTransforms: Bool = false) {
            for child in owner.childList { owner.removeChild(child, preservingWorldTransform: preservingWorldTransforms) }
        }

        public func removeAll(where shouldBeRemoved: (Entity) throws -> Bool) rethrows {
            for child in owner.childList where try shouldBeRemoved(child) { owner.removeChild(child) }
        }

        public func removeAll(where shouldBeRemoved: (Entity) throws -> Bool, preservingWorldTransforms: Bool) rethrows {
            for child in owner.childList where try shouldBeRemoved(child) {
                owner.removeChild(child, preservingWorldTransform: preservingWorldTransforms)
            }
        }

        /// Puts these children in place of the ones there.
        public func replaceAll<S: Sequence>(_ children: S) where S.Element: Entity {
            replaceAll(children, preservingWorldTransforms: false)
        }

        public func replaceAll<S: Sequence>(_ children: S, preservingWorldTransforms: Bool = false) where S.Element: Entity {
            let children = Array(children)
            removeAll(preservingWorldTransforms: preservingWorldTransforms)
            for child in children { owner.addChild(child, preservingWorldTransform: preservingWorldTransforms) }
        }
    }
}

// MARK: - Roles

/// An entity in a hierarchy, as RealityKit's `HasHierarchy`. Every entity is one, and only entities are: its members
/// are `Entity`'s.
@MainActor
public protocol HasHierarchy: Entity {}

/// An entity with a transform, as RealityKit's `HasTransform`. Every entity is one, and only entities are: its members
/// are `Entity`'s.
@MainActor
public protocol HasTransform: HasHierarchy {}
