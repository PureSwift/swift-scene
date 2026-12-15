import Foundation
import SceneCore

/// Navigation meshes for the scene's entities to find paths over, as RealityKit's `NavigationMeshComponent`.
public struct NavigationMeshComponent: Component {
    public var navigationMeshes: [NavigationMeshResource]

    public init(navigationMeshes: [NavigationMeshResource]) {
        self.navigationMeshes = navigationMeshes
    }
}

/// Lets an entity find paths, as RealityKit's `NavigationComponent`.
public struct NavigationComponent: Component {

    /// What its paths may cross, and at what cost.
    public struct Filter {
        /// How many times its length crossing an area costs: 1 for one that isn't here.
        public var areaCosts: [NavigationMeshResource.Area: Float] = [:]
        /// What it can't cross.
        public var ignoreFlags: NavigationMeshResource.FlagGroup = []
        /// What it can: anything for none.
        public var includeFlags: NavigationMeshResource.FlagGroup = []

        public init() {}
    }

    public var layer: NavigationMeshResource.Layer?
    public var filter: Filter?

    public init(layer: NavigationMeshResource.Layer? = nil, filter: Filter? = nil) {
        self.layer = layer
        self.filter = filter
    }
}

/// Finds an entity's paths over the first navigation mesh in its scene, as RealityKit's `NavigationController`. It finds
/// them; moving along them is the app's to do.
public struct NavigationController: @unchecked Sendable {

    public enum PathfindStatus: Hashable, Sendable {
        case none
        case inProgress
        case failed
        case succeeded
    }

    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var status = PathfindStatus.none
        var path: [NavigationMeshResource.PathNode] = []
        /// Counts requests, so that one that's been replaced or stopped leaves nothing.
        var request = 0
    }

    private let entity: Entity
    private let state = State()

    /// Throws for an entity without a `NavigationComponent`.
    public init(entity: Entity) throws {
        guard MainActor.assumeIsolated({ entity.components.has(NavigationComponent.self) }) else {
            throw RealityKitError.unsupported("Entity does not have a NavigationComponent.")
        }
        self.entity = entity
    }

    public var pathfindStatus: PathfindStatus { state.lock.withLock { state.status } }

    /// The last path found.
    public var currentPath: [NavigationMeshResource.PathNode] { state.lock.withLock { state.path } }

    @MainActor
    private func search(from start: SIMD3<Float>?, to end: SIMD3<Float>) -> Search? {
        guard let scene = entity.scene, let component = entity.components[NavigationComponent.self] else { return nil }
        let meshes = scene.performQuery(EntityQuery(where: .has(NavigationMeshComponent.self))).filter(\.isActive)
            .flatMap { $0.components[NavigationMeshComponent.self]?.navigationMeshes ?? [] }
        guard let mesh = meshes.first(where: { component.layer == nil || $0.layer == component.layer }) ?? meshes.first else { return nil }
        let from = start ?? entity.position(relativeTo: nil)
        return Search { mesh.path(from: from, to: end, filter: component.filter) }
    }

    private func begin() -> Int {
        state.lock.withLock {
            state.request += 1
            state.status = .inProgress
            state.path = []
            return state.request
        }
    }

    private func finish(_ request: Int, _ path: [NavigationMeshResource.PathNode]?) {
        state.lock.withLock {
            guard state.request == request else { return }
            state.status = path == nil ? .failed : .succeeded
            state.path = path ?? []
        }
    }

    /// Starts finding a path from where the entity is, in the scene's space: `pathfindStatus` tells when it's found, and
    /// `currentPath` has it.
    public func requestPath(to targetPosition: SIMD3<Float>) { request(from: nil, to: targetPosition) }

    public func requestPath(from startPosition: SIMD3<Float>, to targetPosition: SIMD3<Float>) { request(from: startPosition, to: targetPosition) }

    private func request(from start: SIMD3<Float>?, to end: SIMD3<Float>) {
        let request = begin()
        Task { finish(request, await found(from: start, to: end)) }
    }

    /// A search, with all it needs read on the main actor, to be made off it.
    private struct Search: @unchecked Sendable {
        let find: () -> [NavigationMeshResource.PathNode]?
    }

    @concurrent
    private func found(from start: SIMD3<Float>?, to end: SIMD3<Float>) async -> [NavigationMeshResource.PathNode]? {
        await MainActor.run { search(from: start, to: end) }?.find()
    }

    /// The path, through the edge of every polygon crossed: to as near as can be where the end can't be reached, and nil
    /// where either end's too far from the mesh.
    public func computePath(to targetPosition: SIMD3<Float>) async -> [NavigationMeshResource.PathNode]? { await compute(from: nil, to: targetPosition) }

    public func computePath(from startPosition: SIMD3<Float>, to targetPosition: SIMD3<Float>) async -> [NavigationMeshResource.PathNode]? {
        await compute(from: startPosition, to: targetPosition)
    }

    private func compute(from start: SIMD3<Float>?, to end: SIMD3<Float>) async -> [NavigationMeshResource.PathNode]? {
        let request = begin(), path = await found(from: start, to: end)
        finish(request, path)
        return path
    }

    /// Forgets the path, or stops finding it.
    public func stopPathfind() {
        state.lock.withLock {
            state.request += 1
            state.status = .none
            state.path = []
        }
    }
}
