/// A test entities pass or fail, as RealityKit's `QueryPredicate`.
public struct QueryPredicate<Value>: Sendable {

    let test: @MainActor @Sendable (Value) -> Bool

    init(_ test: @escaping @MainActor @Sendable (Value) -> Bool) {
        self.test = test
    }
}

public func && <Value>(left: QueryPredicate<Value>, right: QueryPredicate<Value>) -> QueryPredicate<Value> {
    QueryPredicate { left.test($0) && right.test($0) }
}

public func || <Value>(left: QueryPredicate<Value>, right: QueryPredicate<Value>) -> QueryPredicate<Value> {
    QueryPredicate { left.test($0) || right.test($0) }
}

public prefix func ! <Value>(operand: QueryPredicate<Value>) -> QueryPredicate<Value> {
    QueryPredicate { !operand.test($0) }
}

public extension QueryPredicate where Value == Entity {

    /// Entities with a component of the type.
    static func has<T: Component>(_ componentType: T.Type) -> QueryPredicate<Entity> {
        QueryPredicate { $0.hasComponent(componentType) }
    }

    /// Every entity.
    static var all: QueryPredicate<Entity> {
        QueryPredicate { _ in true }
    }
}

/// Which entities to find in a scene, as RealityKit's `EntityQuery`.
public struct EntityQuery: Sendable {

    let predicate: QueryPredicate<Entity>

    /// Whether it's for an entity.
    @_spi(SceneRealityEngine) @MainActor
    public func selects(_ entity: Entity) -> Bool { predicate.test(entity) }

    /// Every entity.
    public init() {
        predicate = .all
    }

    public init(where predicate: QueryPredicate<Entity>) {
        self.predicate = predicate
    }
}

/// The entities a query found, in the scene's order: anchors in order, each entity before those below it.
public struct QueryResult<Item>: Sequence {

    let items: [Item]

    public struct Iterator: IteratorProtocol {
        var items: IndexingIterator<[Item]>

        public mutating func next() -> Item? { items.next() }
    }

    public func makeIterator() -> Iterator {
        Iterator(items: items.makeIterator())
    }

    public var underestimatedCount: Int { items.count }
}
