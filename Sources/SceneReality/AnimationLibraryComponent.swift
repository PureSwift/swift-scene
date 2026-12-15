import SceneCore

extension Scene {

    /// Plays the default animations of libraries that play by themselves and haven't.
    func playDefaultAnimations() {
        guard !AnimationLibraryComponent.playsByItself.withLock({ $0.isEmpty }) else { return }
        for entity in performQuery(EntityQuery(where: .has(AnimationLibraryComponent.self))) {
            guard var library = entity.components[AnimationLibraryComponent.self], !library.hasPlayed,
                  library.automaticallyPlaysDefaultAnimation, let animation = library.defaultAnimation else { continue }
            library.hasPlayed = true
            entity.components.set(library)
            entity.playAnimation(animation)
        }
    }
}

/// An entity's animations by name, as RealityKit's `AnimationLibraryComponent`: `playAnimation(named:)` finds them here
/// too.
public struct AnimationLibraryComponent: Component, ExpressibleByDictionaryLiteral {
    public typealias Key = String
    public typealias Value = AnimationResource

    public var animations: AnimationCollection

    /// The name of the default animation.
    public var defaultKey: String?

    /// Whether the default animation plays as the entity comes into a scene.
    public let automaticallyPlaysDefaultAnimation: Bool

    /// Animations without names.
    public internal(set) var unkeyedResources: [AnimationResource]?

    /// Whether the default animation has been played.
    var hasPlayed = false

    public init() {
        self.init(animations: [:], automaticallyPlaysDefaultAnimation: false)
    }

    public init(automaticallyPlaysDefaultAnimation: Bool) {
        self.init(animations: [:], automaticallyPlaysDefaultAnimation: automaticallyPlaysDefaultAnimation)
    }

    public init(animations: [String: AnimationResource]) {
        self.init(animations: animations, automaticallyPlaysDefaultAnimation: false)
    }

    public init(animations: [String: AnimationResource], automaticallyPlaysDefaultAnimation: Bool) {
        self.animations = AnimationCollection(animations.sorted { $0.key < $1.key })
        self.automaticallyPlaysDefaultAnimation = automaticallyPlaysDefaultAnimation
        if automaticallyPlaysDefaultAnimation { AnimationLibraryComponent.playsByItself.withLock { $0.insert("") } }
    }

    /// Holds something once any library plays by itself, until when scenes needn't look for them.
    static let playsByItself = ActionRegistry.LockedNames()

    public init(dictionaryLiteral elements: (String, AnimationResource)...) {
        animations = AnimationCollection(elements)
        automaticallyPlaysDefaultAnimation = false
    }

    /// The one named `defaultKey`.
    public var defaultAnimation: AnimationResource? { defaultKey.flatMap { animations[$0] } }

    /// Removes an animation under every name it has.
    public mutating func removeAll(resource: AnimationResource) {
        for (key, value) in Array(animations) where value === resource { animations[key] = nil }
        unkeyedResources?.removeAll { $0 === resource }
    }

    /// Animations by name, in the order they were added.
    public struct AnimationCollection: Collection, ExpressibleByDictionaryLiteral {
        public typealias Element = (key: String, value: AnimationResource)

        /// A place in the collection.
        public struct Index: Comparable, Hashable, Sendable {
            let position: Int

            public static func < (lhs: Index, rhs: Index) -> Bool { lhs.position < rhs.position }
        }

        public struct Iterator: IteratorProtocol {
            var elements: IndexingIterator<[Element]>

            public mutating func next() -> Element? { elements.next() }
        }

        private var elements: [Element] = []

        init(_ elements: [(String, AnimationResource)]) {
            for (key, value) in elements { self[key] = value }
        }

        init(_ elements: [Element]) {
            self.elements = elements
        }

        public init(dictionaryLiteral elements: (String, AnimationResource)...) {
            self.init(elements)
        }

        public var count: Int { elements.count }
        public var isEmpty: Bool { elements.isEmpty }
        public var startIndex: Index { Index(position: 0) }
        public var endIndex: Index { Index(position: elements.count) }

        public func index(after i: Index) -> Index { Index(position: i.position + 1) }
        public func formIndex(after i: inout Index) { i = index(after: i) }
        public func makeIterator() -> Iterator { Iterator(elements: elements.makeIterator()) }

        public subscript(position: Index) -> Element { elements[position.position] }

        /// The animation with a name; setting nil removes it.
        public subscript(key: String) -> AnimationResource? {
            get { elements.first { $0.key == key }?.value }
            set {
                let index = elements.firstIndex { $0.key == key }
                switch (index, newValue) {
                case (let index?, let value?): elements[index].value = value
                case (let index?, nil): elements.remove(at: index)
                case (nil, let value?): elements.append((key, value))
                case (nil, nil): break
                }
            }
        }
    }
}
