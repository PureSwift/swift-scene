import Foundation
import SceneCore
import SceneGraph

/// Moves a geometry's vertices with bones, as SceneKit's `SCNSkinner`.
///
/// Each vertex goes where its bones' transforms in the scene take it: the sum, by its weights, of each bone's transform ×
/// its inverse bind transform × the base geometry's bind transform. As in SceneKit, the node with the skinner doesn't
/// move the mesh, and bones needn't be in the scene or shown. Weights are used as they are: where they add up to less
/// than 1, the rest leaves a vertex at the node's place. (Apple's takes the weight as 1 for a mesh with no more than one
/// a vertex.)
public final class SCNSkinner: NSObject {

    /// The geometry skinned: that of the node last given the skinner. Nodes draw their own geometry, so setting this
    /// changes none, as in SceneKit.
    public var baseGeometry: SCNGeometry?

    /// Takes the base geometry's vertices to the space the bones were bound in.
    public var baseGeometryBindTransform = SCNMatrix4Identity

    /// One for each bone. With none, the geometry isn't skinned.
    public let boneInverseBindTransforms: [NSValue]?

    public private(set) var bones: [SCNNode]

    /// How much each of a vertex's bones moves it.
    public let boneWeights: SCNGeometrySource

    /// Each of a vertex's bones, as an index in `bones`.
    public let boneIndices: SCNGeometrySource

    private weak var storedSkeleton: SCNNode?

    /// The nearest node above all the bones, or the one of them that is. Setting another has the skinner follow the nodes
    /// in its tree named as the bones are.
    public var skeleton: SCNNode? {
        get { storedSkeleton }
        set {
            storedSkeleton = newValue
            guard let newValue else { return }
            bones = bones.map { bone in
                guard let name = bone.name else { return bone }
                if newValue.name == name { return newValue }
                return newValue.childNode(withName: name, recursively: true) ?? bone
            }
        }
    }

    private let inverseBinds: [Matrix4x4]?

    /// Whether the skinned mesh's normals are its faces' rather than the base geometry's, turned: for a file's mesh that
    /// has none of its own.
    var usesFaceNormals = false

    public init(baseGeometry: SCNGeometry?, bones: [SCNNode], boneInverseBindTransforms: [NSValue]?,
                boneWeights: SCNGeometrySource, boneIndices: SCNGeometrySource) {
        self.baseGeometry = baseGeometry
        self.bones = bones
        self.boneInverseBindTransforms = boneInverseBindTransforms
        self.boneWeights = boneWeights
        self.boneIndices = boneIndices
        inverseBinds = boneInverseBindTransforms?.map { Matrix4x4($0.scnMatrix4Value) }
        storedSkeleton = Self.sharedAncestor(of: bones)
        super.init()
    }

    /// A skinner for a copy of its node, which follows the same bones.
    func duplicate() -> SCNSkinner {
        let copy = SCNSkinner(baseGeometry: baseGeometry, bones: bones, boneInverseBindTransforms: boneInverseBindTransforms,
                              boneWeights: boneWeights, boneIndices: boneIndices)
        copy.baseGeometryBindTransform = baseGeometryBindTransform
        copy.storedSkeleton = storedSkeleton
        copy.usesFaceNormals = usesFaceNormals
        return copy
    }

    private static func sharedAncestor(of bones: [SCNNode]) -> SCNNode? {
        func path(_ node: SCNNode) -> [SCNNode] {
            var path: [SCNNode] = [], current: SCNNode? = node
            while let node = current {
                path.append(node)
                current = node.parent
            }
            return path.reversed()
        }
        guard var shared = bones.first.map(path) else { return nil }
        for bone in bones.dropFirst() {
            shared = zip(shared, path(bone)).prefix { $0 === $1 }.map(\.0)
        }
        return shared.last
    }

    /// Whether it can skin a mesh of as many vertices.
    func skins(vertexCount: Int) -> Bool {
        inverseBinds != nil && !bones.isEmpty && boneWeights.vectorCount == vertexCount
            && boneIndices.vectorCount == vertexCount && boneIndices.componentsPerVector == boneWeights.componentsPerVector
    }

    /// What each bone does to the base geometry's vertices, where the bones are drawn now, in the scene's space.
    func boneTransforms() -> [Matrix4x4] {
        let bind = Matrix4x4(baseGeometryBindTransform)
        return bones.enumerated().map { index, bone in
            let inverse = inverseBinds.flatMap { $0.indices.contains(index) ? $0[index] : nil } ?? .identity
            return bone.sceneGraphNode.worldTransform * inverse * bind
        }
    }

    /// The bone that moves a point of a triangle the most.
    func bone(moving corners: SIMD3<Int>, weights: SIMD3<Float>) -> SCNNode? {
        let size = boneWeights.componentsPerVector
        guard inverseBinds != nil, skins(vertexCount: boneWeights.vectorCount), corners.max() < boneWeights.vectorCount else { return nil }
        var totals: [Int: Float] = [:]
        for corner in 0..<3 {
            for slot in corners[corner] * size ..< (corners[corner] + 1) * size {
                totals[Int(boneIndices.values[slot]), default: 0] += boneWeights.values[slot] * weights[corner]
            }
        }
        // The first of those that move it as much, so the answer is always the same.
        let most = totals.filter { $0.value > 0 && bones.indices.contains($0.key) }
            .max { ($0.value, $1.key) < ($1.value, $0.key) }
        return most.map { bones[$0.key] }
    }
}
