import SceneCore
import SceneGraph

/// A UsdSkel mesh as the stage has it, for what deforms it itself by nodes of its skeleton's joints, rather than by
/// `USDSceneRuntime`.
package struct USDSkin {

    /// The node with the mesh.
    package let node: Node
    /// The mesh at rest, with streams of its joints' indices and weights.
    package let mesh: MeshBuffer
    /// A node for each of the skeleton's joints, below the skeleton's.
    package let joints: [Node]
    package let inverseBinds: [Matrix4x4]
    /// Takes the mesh to the skeleton's space.
    package let geometryBind: Matrix4x4
    /// Whether the mesh has no normals of its own, so that its faces' turn with them.
    package let usesFaceNormals: Bool
    /// Its blend shapes at full weight, with an offset for each vertex, and after them all their in-between shapes.
    package let shapes: [(name: String, offsets: [SIMD3<Float>])]

    let skeleton: Int
    /// Its blend shapes, each with its index among the animation's.
    let blendShapes: [(shape: USDBlendShape, channel: Int?)]
}

extension USDSceneRuntime {

    /// Its skinned meshes, which it no longer deforms: it poses nodes it gives their skeletons' joints instead. A mesh
    /// whose points have samples stays its own to deform.
    package func takeSkins() -> [USDSkin] {
        var taken: [USDSkin] = []
        var kept: [Skin] = []
        for skin in skins {
            guard !points.contains(where: { $0.node === skin.node }) else {
                kept.append(skin)
                continue
            }
            if skeletons[skin.skeleton].jointNodes.isEmpty { makeJointNodes(skin.skeleton) }
            let skeleton = skeletons[skin.skeleton]
            func vertexOffsets(_ shape: USDBlendShape, _ offsets: [SIMD3<Float>]) -> [SIMD3<Float>] {
                var moved: [Int: SIMD3<Float>] = [:]
                for slot in offsets.indices { moved[shape.pointIndices?[slot] ?? slot, default: .zero] += offsets[slot] }
                return skin.pointIndices.map { moved[$0] ?? .zero }
            }
            let named = zip(skin.shapeNames, skin.blendShapes.map(\.shape))
            var shapes = named.map { (name: $0, offsets: vertexOffsets($1, $1.offsets)) }
            for (name, shape) in named {
                shapes += shape.inbetweens.map { (name: "\(name) at \($0.weight)", offsets: vertexOffsets(shape, $0.offsets)) }
            }
            taken.append(USDSkin(node: skin.node, mesh: skin.base, joints: skeleton.jointNodes, inverseBinds: skeleton.inverseBinds,
                                 geometryBind: skin.geometryBind, usesFaceNormals: skin.faceNormals, shapes: shapes,
                                 skeleton: skin.skeleton, blendShapes: skin.blendShapes))
        }
        skins = kept
        return taken
    }

    /// Gives a skeleton's joints nodes, named by the last part of their paths, at rest.
    private func makeJointNodes(_ index: Int) {
        let skeleton = skeletons[index]
        let nodes = zip(skeleton.joints, skeleton.rest).map { joint, rest -> Node in
            let node = Node(name: joint.split(separator: "/").last.map(String.init) ?? joint)
            node.transform = rest
            return node
        }
        for (node, parent) in zip(nodes, skeleton.parents) {
            (parent.map { nodes[$0] } ?? skeleton.node).addChild(node)
        }
        skeletons[index].jointNodes = nodes
    }

    /// How much of each of a mesh's shapes its skeleton's animation has now.
    package func weights(of skin: USDSkin) -> [Float] {
        let values = skeletons[skin.skeleton].animation.flatMap { Self.sample($0.blendShapeWeights, at: timeCode, slerp: false) } ?? []
        let shares = skin.blendShapes.map { shape, channel in
            shape.shares(at: channel.flatMap { values.indices.contains($0) ? values[$0].first : nil } ?? 0)
        }
        return shares.map(\.full) + shares.flatMap(\.inbetweens)
    }
}
