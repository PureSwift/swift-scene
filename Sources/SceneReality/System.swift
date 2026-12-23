import Foundation

/// Code that runs over a scene's entities each update, as RealityKit's `System`. Register the type with
/// `registerSystem()`; every scene then makes one with `init(scene:)` and calls `update(context:)` each update, in
/// an order its `dependencies` decide.
@MainActor
public protocol System {

    init(scene: Scene)

    mutating func update(context: SceneUpdateContext)

    /// Systems this one runs before or after.
    static var dependencies: [SystemDependency] { get }
}

public extension System {

    static var dependencies: [SystemDependency] { [] }

    /// Makes every scene run the system, from its next update. Registering a type again does nothing.
    static func registerSystem() {
        SystemRegistry.register(Self.self)
    }
}

/// Where a system runs relative to another, as RealityKit's `SystemDependency`.
public enum SystemDependency: Equatable, @unchecked Sendable {
    public static func == (lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case (.before(let a), .before(let b)), (.after(let a), .after(let b)): a == b
        default: false
        }
    }

    case before(any System.Type)
    case after(any System.Type)
}

/// When a system wants an entity's updates, as RealityKit's `SystemUpdateCondition`. Every condition here means each
/// update.
public struct SystemUpdateCondition: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let rendering = SystemUpdateCondition(rawValue: 1 << 0)
}

/// What a system sees for one update, as RealityKit's `SceneUpdateContext`.
@MainActor
public struct SceneUpdateContext {

    /// Seconds since the last update.
    public var deltaTime: TimeInterval

    public var scene: Scene

    /// The scene's active entities that match the query.
    public func entities(matching query: EntityQuery,
                         updatingSystemWhen condition: SystemUpdateCondition) -> QueryResult<Entity> {
        QueryResult(items: scene.performQuery(query).filter(\.isActive))
    }
}

/// The system types registered, in the order they were.
@MainActor
enum SystemRegistry {

    private(set) static var types: [any System.Type] = []

    static func register(_ type: any System.Type) {
        guard !types.contains(where: { $0 == type }) else { return }
        types.append(type)
    }

    /// The types in the order they run: each after those it depends on, otherwise in registration order. A cycle runs
    /// in registration order.
    static func ordered(_ types: [any System.Type]) -> [any System.Type] {
        let count = types.count
        func index(of type: any System.Type) -> Int? {
            types.firstIndex { $0 == type }
        }
        // An edge a → b: a runs before b.
        var after = Array(repeating: Set<Int>(), count: count)
        var incoming = Array(repeating: 0, count: count)
        func edge(_ a: Int, _ b: Int) {
            guard a != b, !after[a].contains(b) else { return }
            after[a].insert(b)
            incoming[b] += 1
        }
        for (i, type) in types.enumerated() {
            for dependency in type.dependencies {
                switch dependency {
                case .before(let other): if let j = index(of: other) { edge(i, j) }
                case .after(let other): if let j = index(of: other) { edge(j, i) }
                }
            }
        }
        var order: [Int] = []
        var done = Array(repeating: false, count: count)
        while order.count < count {
            guard let next = (0..<count).first(where: { !done[$0] && incoming[$0] == 0 })
                    ?? (0..<count).first(where: { !done[$0] }) else { break }
            done[next] = true
            order.append(next)
            for b in after[next] { incoming[b] -= 1 }
        }
        return order.map { types[$0] }
    }
}
