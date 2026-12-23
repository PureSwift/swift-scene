import SceneCore
import SceneGraph
import SceneFormats
import SceneUSD

/// A USD stage's meshes as entities that can be posed at any time: one for each, side by side below a root, placed as
/// the stage has them in metres with y up. SceneRealityUSD draws `USDStageComponent`s with it.
@_spi(SceneRealityEngine)
@MainActor
public final class StageModels {

    /// The entity the models are below.
    public let root = Entity()
    /// An entity for each mesh, those hidden as well.
    public private(set) var models: [ModelEntity] = []

    private let scene: SceneGraph.Scene
    private var nodes: [Node] = []
    /// Each mesh as it was last drawn, and whether its entity has a mesh resource of its own by now.
    private var revisions: [UInt64] = []
    private var ownsMesh: [Bool] = []
    private var changed: Set<Int> = []

    /// Reads a stage of one USDA document, and its textures by their asset paths.
    public init(usda: [UInt8], asset: @escaping (String) throws -> [UInt8]) throws {
        let decoder = USDSceneDecoder(resourceLoader: { path throws(SceneFormatError) in
            do { return try asset(path) } catch { throw .malformed("Cannot read \(path): \(error)", offset: nil) }
        }, purposes: ["default", "render"])
        scene = try decoder.decodeScene(usda)
        var converter = NodeConverter()
        func visit(_ node: Node) {
            if let geometry = node.geometry {
                let (mesh, materials) = converter.model(for: geometry)
                let entity = ModelEntity()
                entity.components.set(ModelComponent(mesh: mesh, materials: materials))
                nodes.append(node)
                models.append(entity)
                revisions.append(geometry.key.revision)
                ownsMesh.append(false)
                root.addChild(entity)
            }
            for child in node.children { visit(child) }
        }
        visit(scene.rootNode)
        changed = Set(models.indices)
    }

    /// The models whose meshes changed since this was last asked, all of them the first time.
    public func takeChangedModels() -> [ModelEntity] {
        defer { changed = [] }
        return changed.sorted().map { models[$0] }
    }

    /// Poses the models as the stage has them at a time code, or, for nil, at the first of each value's samples.
    public func pose(at timeCode: Double?) throws {
        for case let runtime as USDSceneRuntime in scene.systems { try runtime.apply(at: timeCode ?? -.greatestFiniteMagnitude) }
        for (index, node) in nodes.enumerated() {
            let entity = models[index]
            entity.transform = Transform(matrix: node.worldTransform)
            entity.isEnabled = !sequence(first: node, next: \.parent).contains { $0.isHidden }
            guard let geometry = node.geometry, geometry.key.revision != revisions[index] else { continue }
            revisions[index] = geometry.key.revision
            changed.insert(index)
            // Instances share a mesh until one of them changes.
            if ownsMesh[index] {
                entity.model?.mesh.replace(with: geometry.mesh)
            } else {
                entity.model?.mesh = MeshResource(mesh: geometry.mesh)
                ownsMesh[index] = true
            }
        }
    }
}
