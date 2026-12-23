import Foundation
public import SceneReality
@_spi(SceneRealityEngine) import SceneReality
public import SceneUSDKit
@_spi(SceneRealityEngine) import SceneUSDKit
#if canImport(SceneRealityPhysics)
@_spi(SceneRealityEngine) import SceneRealityPhysics
#endif

/// Draws a USD stage at an entity, as RealityKit's `USDStageComponent`: its meshes in metres with y up, at a time code,
/// drawn again as the stage is edited. They're in an entity it adds below its own.
///
/// One made without a stage draws only when `render(_:to:at:)` is called. Changes show at the scene's next update, or once
/// `waitForRenderCompletion(on:)` returns.
public struct USDStageComponent: SimulatedComponent {

    /// How drawing a stage went.
    public struct RenderResult: Sendable {
        public enum Status: Hashable, Sendable { case completed, failed }

        public let status: Status
        public let errors: [USDRenderError]

        static let failed = RenderResult(status: .failed, errors: [])
        static let completed = RenderResult(status: .completed, errors: [])
    }

    /// Whether its meshes can be hit, by collision shapes of their own.
    public let allowsHitTesting: Bool
    /// Whether it follows its stage's edits and its time code, rather than waiting to be told.
    public let rendersAutomatically: Bool
    public internal(set) var stage: USDStage?
    /// The time it's drawn at; the default one shows the first sample of each animated value.
    public var timeCode: USDStage.TimeCode = .default
    /// Which call of `render` it's as drawn by.
    var rendering = 0

    @MainActor public static var simulation: any SceneSimulation.Type { StageSimulation.self }

    /// One that draws what `render(_:to:at:)` gives it.
    @MainActor public init(allowsHitTesting: Bool = true) {
        self.allowsHitTesting = allowsHitTesting
        rendersAutomatically = false
    }

    /// One that draws a stage, and draws it again when it's changed.
    @MainActor public init(_ stage: USDStage, timeCode: USDStage.TimeCode = .default, allowsHitTesting: Bool = true) async {
        self.allowsHitTesting = allowsHitTesting
        rendersAutomatically = true
        self.stage = stage
        self.timeCode = timeCode
    }

    /// Draws a stage at an entity whose component doesn't draw by itself; it fails at any other.
    @MainActor
    public static func render(_ stage: USDStage, to entity: Entity, at timeCode: USDStage.TimeCode = .default) async -> RenderResult {
        guard var component = entity.components[USDStageComponent.self], !component.rendersAutomatically else { return .failed }
        component.stage = stage
        component.timeCode = timeCode
        component.rendering += 1
        entity.components.set(component)
        return await waitForRenderCompletion(on: entity)
    }

    /// Draws what's still to be drawn of an entity's stage. It fails without a component; outside a scene there's nothing
    /// to draw yet.
    @MainActor
    public static func waitForRenderCompletion(on entity: Entity) async -> RenderResult {
        guard let component = entity.components[USDStageComponent.self] else { return .failed }
        guard let scene = entity.scene else { return .completed }
        return scene.simulation(StageSimulation.self).draw(component, at: entity)
    }
}

extension USDStageComponent: Equatable {
    /// Whether they draw one stage, at the same time.
    nonisolated public static func == (lhs: Self, rhs: Self) -> Bool {
        let isSameStage = switch (lhs.stage, rhs.stage) {
        case (nil, nil): true
        case (let a?, let b?): a.isSame(as: b)
        default: false
        }
        return isSameStage && lhs.timeCode == rhs.timeCode && lhs.allowsHitTesting == rhs.allowsHitTesting
            && lhs.rendersAutomatically == rhs.rendersAutomatically
    }
}

extension USDStageComponent: Codable {
    enum SerializationError: Error { case serializationDisallowed, deserializationDisallowed }

    /// Stages aren't saved with their entities, as in RealityKit: this throws.
    public init(from decoder: any Decoder) throws { throw SerializationError.deserializationDisallowed }

    public func encode(to encoder: any Encoder) throws { throw SerializationError.serializationDisallowed }
}

/// Marks the entity a stage's meshes are below, so that a copy of it, made with its parent's, is known for one.
struct StageRootComponent: Component {}

/// Keeps what a scene's stage components draw as they, and their stages, now are.
@MainActor
final class StageSimulation: SceneSimulation {

    /// A stage as an entity draws it.
    private struct Drawing {
        weak var entity: Entity?
        var component: USDStageComponent
        var models: StageModels?
        var result: USDStageComponent.RenderResult
        /// Those of its stage, when it follows them.
        let edits: StageEdits?
    }

    private unowned let scene: SceneReality.Scene
    private var drawings: [ObjectIdentifier: Drawing] = [:]

    init(scene: SceneReality.Scene) { self.scene = scene }

    func update(deltaTime: TimeInterval) {
        for (key, drawing) in drawings {
            if let entity = drawing.entity, entity.scene === scene, entity.components.has(USDStageComponent.self) { continue }
            drawing.models?.root.removeFromParent()
            drawings[key] = nil
        }
        for entity in scene.performQuery(EntityQuery(where: .has(USDStageComponent.self))) {
            if let component = entity.components[USDStageComponent.self] { draw(component, at: entity) }
        }
    }

    /// Draws a component's stage, if it isn't as it is now already.
    @discardableResult
    func draw(_ component: USDStageComponent, at entity: Entity) -> USDStageComponent.RenderResult {
        let key = ObjectIdentifier(entity)
        guard let stage = component.stage else {
            drawings.removeValue(forKey: key)?.models?.root.removeFromParent()
            return .completed
        }
        if var drawing = drawings[key], drawing.entity === entity, let before = drawing.component.stage, before.isSame(as: stage),
           drawing.component.allowsHitTesting == component.allowsHitTesting, drawing.component.rendering == component.rendering,
           drawing.edits?.take() != true {
            guard component.rendersAutomatically, drawing.component.timeCode != component.timeCode else { return drawing.result }
            drawing.component = component
            drawing.result = Self.result { try drawing.models?.pose(at: component.timeCode.value); Self.setShapes(drawing.models, component) }
            drawings[key] = drawing
            return drawing.result
        }
        drawings[key]?.models?.root.removeFromParent()
        for child in Array(entity.children) where child.components.has(StageRootComponent.self) { child.removeFromParent() }
        // Edits are listened for before it's read, so that none's missed.
        let edits = component.rendersAutomatically ? StageEdits(of: stage) : nil
        var models: StageModels?
        let result = Self.result {
            let source = USDStageSource(stage)
            let made = try StageModels(usda: source.usda, asset: source.read)
            try made.pose(at: component.timeCode.value)
            Self.setShapes(made, component)
            models = made
        }
        if let models {
            models.root.components.set(StageRootComponent())
            entity.addChild(models.root)
        }
        drawings[key] = Drawing(entity: entity, component: component, models: models, result: result, edits: edits)
        return result
    }

    private static func result(_ body: () throws -> Void) -> USDStageComponent.RenderResult {
        do { try body() } catch { return .init(status: .failed, errors: [USDRenderError("\(error)")]) }
        return .completed
    }

    /// Gives the models their meshes' shapes, for hit testing.
    private static func setShapes(_ models: StageModels?, _ component: USDStageComponent) {
        #if canImport(SceneRealityPhysics)
        guard component.allowsHitTesting, let models else { return }
        for entity in models.takeChangedModels() {
            // A mesh without triangles can't be hit.
            guard let mesh = entity.model?.mesh, let shape = try? ShapeResource.staticMesh(of: mesh) else { continue }
            entity.components.set(CollisionComponent(shapes: [shape], isStatic: true))
        }
        #endif
    }
}
