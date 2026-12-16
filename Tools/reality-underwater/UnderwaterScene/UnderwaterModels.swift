import Foundation
import SceneCore
import SceneReality

/// Where the scene's fish, octopus, rocks and coral come from.
public enum UnderwaterModels: Sendable {
    /// Meshes made in code: no files, and no coral.
    case procedural
    /// `Fish.usdz`, `Octopus.usdz`, `Rock.usdz` and `Coral.usdz` in a folder.
    case files(URL)

    /// The models that come with the demo, made with Meshy: textured, and with coral.
    public static var bundled: UnderwaterModels {
        guard let folder = Bundle.module.url(forResource: "Models", withExtension: nil) else { return .procedural }
        return .files(folder)
    }
}

/// A model read from a file, turned and sized for the scene, with the material it came with.
struct LoadedModel {
    var mesh: MeshResource
    var material: PhysicallyBasedMaterial
}

/// The models read from files, each in the scene's terms.
@MainActor
struct UnderwaterModelFiles {
    /// About 0.28 m long, its nose toward -z, centred on its origin, as the made fish is.
    var fish: LoadedModel
    /// About 1.3 m across, resting on its origin.
    var octopus: LoadedModel
    /// 1 m long, resting on its origin.
    var rock: LoadedModel
    /// 1 m across, resting on its origin.
    var coral: LoadedModel

    init(folder: URL) throws {
        // Meshy's models come 1 m along x, centred, y up; its fish faces -x.
        fish = try Self.load(folder, "Fish", length: 0.28, turn: -.pi / 2, resting: false)
        octopus = try Self.load(folder, "Octopus", length: 1.3, turn: 0, resting: true)
        rock = try Self.load(folder, "Rock", length: 1, turn: 0, resting: true)
        coral = try Self.load(folder, "Coral", length: 1, turn: 0, resting: true)
    }

    /// Reads a file's model, turns it about y, scales its longest side to a length, and centres it, on its base when
    /// it rests on the floor.
    static func load(_ folder: URL, _ name: String, length: Float, turn: Float, resting: Bool) throws -> LoadedModel {
        let model = try Entity.loadModel(contentsOf: folder.appendingPathComponent("\(name).usdz"))
        guard let component = model.components[ModelComponent.self] else {
            throw RealityKitError.invalidMesh("\(name).usdz has no mesh")
        }
        let bounds = component.mesh.bounds
        let extents = bounds.max - bounds.min
        let scale = length / max(extents.x, extents.y, extents.z)
        let centre = (bounds.min + bounds.max) / 2
        let base = resting ? SIMD3(centre.x, bounds.min.y, centre.z) : centre
        let rotation = Quaternion(angle: turn, around: SIMD3(0, 1, 0))
        let matrix = Transform(scale: SIMD3(repeating: scale), rotation: rotation).matrix
            * Transform(translation: -base).matrix
        let mesh = MeshResource(mesh: placed(component.mesh.mesh, by: matrix))
        let material = component.materials.first as? PhysicallyBasedMaterial ?? PhysicallyBasedMaterial()
        return LoadedModel(mesh: mesh, material: material)
    }
}

/// A mesh with its positions moved by a matrix that scales evenly, and its normals and tangents turned.
private func placed(_ mesh: SceneCore.MeshBuffer, by matrix: Matrix4x4) -> SceneCore.MeshBuffer {
    let streams = mesh.streams.map { stream -> VertexStream in
        guard stream.componentCount == 3 else { return stream }
        let vectors = (0..<stream.vertexCount).map { index -> SIMD3<Float> in
            let value = stream[index]
            return SIMD3(value[value.startIndex], value[value.startIndex + 1], value[value.startIndex + 2])
        }
        switch stream.semantic {
        case .position:
            return VertexStream(semantic: .position, vectors: vectors.map(matrix.transformPoint))
        case .normal, .tangent, .bitangent:
            return VertexStream(semantic: stream.semantic, vectors: vectors.map { matrix.transformDirection($0).normalized })
        default:
            return stream
        }
    }
    return SceneCore.MeshBuffer(vertexCount: mesh.vertexCount, streams: streams, indices: mesh.indices,
                                submeshes: mesh.submeshes)
}
