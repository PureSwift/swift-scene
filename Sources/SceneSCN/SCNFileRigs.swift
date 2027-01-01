import Foundation
import SceneCore
import SceneFormats
import SceneGraph
import SceneUSD

/// A read scene's skinned and morphed meshes, taken from what deforms them in SceneGraph to give their `SCNNode`s
/// skinners and morphers.
final class SCNFileRigs {

    private struct Rig {
        let node: Node
        let mesh: MeshBuffer
        let joints: [Node]
        let inverseBinds: [Matrix4x4]
        var bind = Matrix4x4.identity
        var usesFaceNormals = false
        /// Each target's vertices, moved all the way.
        let targets: [(name: String, mesh: MeshBuffer)]
        /// How much of each target the file's animation has now.
        let weights: () -> [Float]
    }

    private var rigs: [Rig] = []

    private var morphers: [(morpher: SCNMorpher, weights: () -> [Float])] = []

    init(_ scene: Scene) {
        for system in scene.systems {
            if let runtime = system as? GLTFSceneRuntime {
                for skin in runtime.takeSkins() {
                    rigs.append(Rig(node: skin.node, mesh: Self.normalizingWeights(skin.mesh), joints: skin.joints,
                                    inverseBinds: skin.inverseBinds,
                                    targets: skin.shapes.map { ($0.name, Self.target(of: skin.mesh, moved: $0.deltas)) },
                                    weights: { [runtime] in runtime.weights(of: skin) }))
                }
            } else if let runtime = system as? USDSceneRuntime {
                for skin in runtime.takeSkins() {
                    rigs.append(Rig(node: skin.node, mesh: skin.mesh, joints: skin.joints, inverseBinds: skin.inverseBinds,
                                    bind: skin.geometryBind, usesFaceNormals: skin.usesFaceNormals,
                                    targets: skin.shapes.map { shape in
                                        (shape.name, Self.target(of: skin.mesh, moved: [.position: shape.offsets.flatMap { [$0.x, $0.y, $0.z] }]))
                                    },
                                    weights: { [runtime] in runtime.weights(of: skin) }))
                }
            }
        }
    }

    /// Gives the meshes' nodes, which are below one, their skinners and morphers.
    func attach(below root: SCNNode) {
        guard !rigs.isEmpty else { return }
        var nodes: [ObjectIdentifier: SCNNode] = [:]
        root.enumerateHierarchy { node, _ in nodes[ObjectIdentifier(node.sceneGraphNode)] = node }
        for rig in rigs {
            guard let node = nodes[ObjectIdentifier(rig.node)], let geometry = node.geometry else { continue }
            // The joints' streams are the skinner's.
            var mesh = rig.mesh
            mesh.streams.removeAll { $0.semantic == .jointIndices || $0.semantic == .jointWeights }
            geometry.sceneGraphGeometry.source = .mesh(mesh)
            if !rig.targets.isEmpty {
                let morpher = SCNMorpher()
                morpher.targets = rig.targets.map { name, mesh in
                    let target = SCNGeometry(wrapping: Geometry(.mesh(mesh)), materials: [])
                    target.name = name
                    return target
                }
                morphers.append((morpher, rig.weights))
                node.morpher = morpher
            }
            let bones = rig.joints.compactMap { nodes[ObjectIdentifier($0)] }
            if !bones.isEmpty, bones.count == rig.joints.count,
               let weights = rig.mesh.stream(.jointWeights).flatMap(SCNGeometrySource.init),
               let indices = rig.mesh.stream(.jointIndices).flatMap(SCNGeometrySource.init) {
                let skinner = SCNSkinner(baseGeometry: geometry, bones: bones,
                                         boneInverseBindTransforms: rig.inverseBinds.map { NSValue(scnMatrix4: SCNMatrix4($0)) },
                                         boneWeights: weights, boneIndices: indices)
                skinner.baseGeometryBindTransform = SCNMatrix4(rig.bind)
                skinner.usesFaceNormals = rig.usesFaceNormals
                node.skinner = skinner
            }
        }
        rigs = []
        drawWeights()
    }

    /// Draws the morphers with the weights the file's animation has now.
    func drawWeights() {
        for (morpher, weights) in morphers {
            morpher.draw(weights: weights())
        }
    }

    /// A morph target: a mesh's vertices, with some of their attributes moved.
    private static func target(of mesh: MeshBuffer, moved: [VertexSemantic: [Float]]) -> MeshBuffer {
        var target = MeshBuffer(vertexCount: mesh.vertexCount, streams: mesh.streams.filter { moved[$0.semantic] != nil },
                                indices: mesh.indices, submeshes: mesh.submeshes, bounds: .empty)
        for index in target.streams.indices {
            guard let deltas = moved[target.streams[index].semantic] else { continue }
            let size = target.streams[index].componentCount
            for vertex in 0..<target.vertexCount {
                for axis in 0..<3 { target.streams[index].data[vertex * size + axis] += deltas[vertex * 3 + axis] }
            }
        }
        target.bounds = BoundingBox(points: target.positions)
        return target
    }

    /// glTF's weights are shares of their sum, where a skinner uses them as they are.
    private static func normalizingWeights(_ mesh: MeshBuffer) -> MeshBuffer {
        var mesh = mesh
        guard let index = mesh.streams.firstIndex(where: { $0.semantic == .jointWeights }) else { return mesh }
        let size = mesh.streams[index].componentCount
        for vertex in 0..<mesh.vertexCount {
            let slots = vertex * size ..< (vertex + 1) * size
            let sum = mesh.streams[index].data[slots].reduce(0, +)
            guard sum > 0 else { continue }
            for slot in slots { mesh.streams[index].data[slot] /= sum }
        }
        return mesh
    }
}
