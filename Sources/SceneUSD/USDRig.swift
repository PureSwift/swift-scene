import SceneCore
import SceneGraph

/// A `SkelRoot`'s skeletons and the meshes they move, for what poses them itself rather than by `USDSceneRuntime`.
package struct USDRig {

    package struct Skeleton {
        /// The `Skeleton` prim's path.
        package let path: String
        package let joints: [String]
        package let parents: [Int?]
        package let inverseBinds: [Matrix4x4]
        /// Each joint's transform at rest, in its parent's space.
        package let rest: [Matrix4x4]
        let source: USDSceneRuntime.Skeleton

        /// Each joint's transform in its parent's space, as its animation has it at a time code.
        package func transforms(at timeCode: Double) -> [Matrix4x4] { USDSceneRuntime.localTransforms(source, at: timeCode) }

        /// How much of each blend shape its animation has at a time code, by name.
        package func weights(at timeCode: Double) -> [String: Float] {
            guard let animation = source.animation,
                  let values = USDSceneRuntime.sample(animation.blendShapeWeights, at: timeCode, slerp: false) else { return [:] }
            return Dictionary(zip(animation.blendShapes, values.map { $0.first ?? 0 }), uniquingKeysWith: { first, _ in first })
        }
    }

    package struct Mesh {
        package let node: Node
        /// Which of the rig's skeletons moves it.
        package let skeleton: Int
        /// The mesh as it's bound, in the skeleton's space, with streams of its joints' indices and weights.
        package let mesh: MeshBuffer
        /// Its blend shapes at full weight, with an offset for each vertex.
        package let shapes: [(name: String, offsets: [SIMD3<Float>])]
    }

    /// The `SkelRoot`'s node.
    package let root: Node
    package internal(set) var skeletons: [Skeleton] = []
    /// Where each skeleton is in the root's space.
    package internal(set) var placements: [Matrix4x4] = []
    package internal(set) var meshes: [Mesh] = []
}

extension USDSceneRuntime {

    /// Its rigs, which it no longer poses. A mesh whose points have samples, or that isn't below a `SkelRoot`, stays its
    /// own to pose.
    package func takeRigs() -> [USDRig] {
        var rigs: [USDRig] = []
        var kept: [Skin] = []
        for skin in skins {
            guard let root = skin.root, root !== skin.node, root.geometry == nil, !points.contains(where: { $0.node === skin.node }),
                  let inverse = root.worldTransform.inverted else {
                kept.append(skin)
                continue
            }
            let index = rigs.firstIndex { $0.root === root } ?? rigs.count
            if index == rigs.count { rigs.append(USDRig(root: root)) }
            let skeleton = skeletons[skin.skeleton]
            let own: Int
            if let known = rigs[index].skeletons.firstIndex(where: { $0.path == skeleton.path }) {
                own = known
            } else {
                own = rigs[index].skeletons.count
                rigs[index].skeletons.append(.init(path: skeleton.path, joints: skeleton.joints, parents: skeleton.parents,
                                                   inverseBinds: skeleton.inverseBinds, rest: skeleton.rest, source: skeleton))
                rigs[index].placements.append(inverse * skeleton.node.worldTransform)
            }
            rigs[index].meshes.append(Self.mesh(skin, skeleton: own))
        }
        skins = kept
        return rigs
    }

    private static func mesh(_ skin: Skin, skeleton: Int) -> USDRig.Mesh {
        var mesh = skin.base
        let bind = skin.geometryBind, isPlaced = bind != .identity, turn = bind.inverted?.transpose ?? bind
        if isPlaced {
            for index in mesh.streams.indices where mesh.streams[index].componentCount >= 3 {
                let size = mesh.streams[index].componentCount, semantic = mesh.streams[index].semantic
                guard semantic == .position || semantic == .normal || semantic == .tangent else { continue }
                for vertex in 0 ..< mesh.vertexCount {
                    let data = mesh.streams[index].data
                    let value = SIMD3(data[vertex * size], data[vertex * size + 1], data[vertex * size + 2])
                    let placed = switch semantic {
                    case .position: bind.transformPoint(value)
                    case .normal: turn.transformDirection(value).normalized
                    default: bind.transformDirection(value).normalized
                    }
                    for axis in 0..<3 { mesh.streams[index].data[vertex * size + axis] = placed[axis] }
                }
            }
        }
        mesh.bounds = BoundingBox(points: mesh.positions)
        let shapes = zip(skin.shapeNames, skin.blendShapes).map { name, entry -> (name: String, offsets: [SIMD3<Float>]) in
            var moved: [Int: SIMD3<Float>] = [:]
            for slot in entry.shape.offsets.indices {
                moved[entry.shape.pointIndices?[slot] ?? slot, default: .zero] += entry.shape.offset(slot, weight: 1)
            }
            return (name, skin.pointIndices.map { point in
                let offset = moved[point] ?? .zero
                return isPlaced ? bind.transformDirection(offset) : offset
            })
        }
        return USDRig.Mesh(node: skin.node, skeleton: skeleton, mesh: mesh, shapes: shapes)
    }
}
