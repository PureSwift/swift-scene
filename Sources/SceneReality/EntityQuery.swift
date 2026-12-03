/// A test entities pass or fail, as RealityKit's `QueryPredicate`.
public struct QueryPredicate<Value>: Sendable {

    let test: @MainActor @Sendable (Value) -> Bool

    init(_ test: @escaping @MainActor @Sendable (Value) -> Bool) {
        self.test = test
    }

    public static func && (lhs: QueryPredicate, rhs: QueryPredicate) -> QueryPredicate {
        QueryPredicate { lhs.test($0) && rhs.test($0) }
    }

    public static func || (lhs: QueryPredicate, rhs: QueryPredicate) -> QueryPredicate {
        QueryPredicate { lhs.test($0) || rhs.test($0) }
    }

    public static prefix func ! (predicate: QueryPredicate) -> QueryPredicate {
        QueryPredicate { !predicate.test($0) }
    }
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

    public init(where predicate: QueryPredicate<Entity> = .all) {
        self.predicate = predicate
    }
}

/// The entities a query found, in the scene's order: anchors in order, each entity before those below it.
public struct QueryResult<Item>: Sequence {

    let items: [Item]

    public func makeIterator() -> IndexingIterator<[Item]> {
        items.makeIterator()
    }

    public var underestimatedCount: Int { items.count }
}
