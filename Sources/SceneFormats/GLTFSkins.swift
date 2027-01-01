import SceneCore
import SceneGraph

/// A glTF node's skinned or morphed mesh as the file has it, for what deforms it itself rather than by
/// `GLTFSceneRuntime`.
package struct GLTFSkin {

    /// The node with the mesh.
    package let node: Node
    /// The mesh at rest, with streams of its joints' indices and weights.
    package let mesh: MeshBuffer
    /// The joints' nodes, each with its inverse bind matrix; none for a mesh that's only morphed.
    package let joints: [Node]
    package let inverseBinds: [Matrix4x4]
    /// Its morph targets: how far each moves every vertex, normal and tangent, three numbers each.
    package let shapes: [(name: String, deltas: [VertexSemantic: [Float]])]

    let owner: Node
    let weights: [Float]
}

extension GLTFSceneRuntime {

    /// Its skinned and morphed meshes, which it no longer deforms: it only poses nodes, joints among them.
    package func takeSkins() -> [GLTFSkin] {
        defer { deformations = [] }
        return deformations.map {
            GLTFSkin(node: $0.node, mesh: $0.base, joints: $0.joints, inverseBinds: $0.inverseBinds,
                     shapes: Array(zip($0.shapeNames, $0.morphs)).map { (name: $0, deltas: $1) }, owner: $0.owner, weights: $0.weights)
        }
    }

    /// How much of each of a mesh's shapes there is now.
    package func weights(of skin: GLTFSkin) -> [Float] {
        morphWeights[ObjectIdentifier(skin.owner)] ?? skin.weights
    }
}
