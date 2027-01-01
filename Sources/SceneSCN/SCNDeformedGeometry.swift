import SceneCore
import SceneGraph

/// What a node with a skinner or a morpher draws: its geometry's mesh with its vertices moved, and its materials.
final class SCNDeformedGeometry {

    let geometry = Geometry(.mesh(.empty))

    /// What the mesh was last made from, so it's made again only when that changes.
    private var inputs: Inputs?

    private struct Inputs: Equatable {
        var base: ResourceKey
        var targets: [ResourceKey] = []
        var weights: [Float] = []
        var mode = SCNMorpherCalculationMode.normalized
        var unifiesNormals = false
        var skinner: ObjectIdentifier?
        var bones: [Matrix4x4] = []
        var world = Matrix4x4.identity

        static func == (a: Inputs, b: Inputs) -> Bool {
            a.base == b.base && a.targets == b.targets && a.weights == b.weights && a.mode == b.mode
                && a.unifiesNormals == b.unifiesNormals && a.skinner == b.skinner && a.world == b.world && a.bones == b.bones
        }
    }

    /// Deforms a geometry for a node with a transform in the scene, whose space the mesh is in.
    func pose(_ base: SCNGeometry, morpher: SCNMorpher?, skinner: SCNSkinner?, world: Matrix4x4) {
        let source = base.sceneGraphGeometry
        geometry.name = source.name
        geometry.materials = source.materials
        var mesh = source.mesh
        var inputs = Inputs(base: source.key)
        // Those that do nothing now aren't worth a pass over the vertices.
        var targets: [(mesh: MeshBuffer, weight: Float)] = []
        if let morpher {
            for (target, weight) in zip(morpher.targets, morpher.drawnWeights) where weight != 0 {
                let other = target.sceneGraphGeometry
                guard other.mesh.vertexCount == mesh.vertexCount else { continue }
                targets.append((other.mesh, weight))
                inputs.targets.append(other.key)
                inputs.weights.append(weight)
            }
            inputs.mode = morpher.calculationMode
            inputs.unifiesNormals = morpher.unifiesNormals
        }
        let skinner = skinner.flatMap { $0.skins(vertexCount: mesh.vertexCount) ? $0 : nil }
        let inverse = skinner == nil ? nil : world.inverted
        if let skinner, inverse != nil {
            inputs.skinner = ObjectIdentifier(skinner)
            inputs.bones = skinner.boneTransforms()
            inputs.world = world
        }
        guard inputs != self.inputs else { return }
        self.inputs = inputs

        if !targets.isEmpty { Self.blend(&mesh, with: targets, mode: inputs.mode) }
        if inputs.unifiesNormals { Self.averageNormals(&mesh) }
        if let skinner, let inverse {
            Self.skin(&mesh, by: inputs.bones, skinner: skinner, world: world, inverse: inverse)
            if skinner.usesFaceNormals { Self.averageNormals(&mesh) }
        }
        mesh.bounds = BoundingBox(points: mesh.positions)
        geometry.source = .mesh(mesh)
    }

    // MARK: Morphing

    private static func blend(_ mesh: inout MeshBuffer, with targets: [(mesh: MeshBuffer, weight: Float)], mode: SCNMorpherCalculationMode) {
        for index in mesh.streams.indices {
            let semantic = mesh.streams[index].semantic, size = mesh.streams[index].componentCount
            guard semantic == .position || semantic == .normal || semantic == .tangent, size >= 3 else { continue }
            let base = mesh.streams[index].data
            var data = base
            for (target, weight) in targets {
                guard let other = target.stream(semantic), other.componentCount >= 3 else { continue }
                for vertex in 0..<mesh.vertexCount {
                    for axis in 0..<3 {
                        let value = other.data[vertex * other.componentCount + axis]
                        // Normalized, each target takes its weight from the base: it adds how far it is from it.
                        data[vertex * size + axis] += weight * (mode == .normalized ? value - base[vertex * size + axis] : value)
                    }
                }
            }
            if semantic != .position {
                for vertex in 0..<mesh.vertexCount {
                    let value = vector(data, vertex * size)
                    store(value.length > 0 ? value.normalized : vector(base, vertex * size), in: &data, vertex * size)
                }
            }
            mesh.streams[index].data = data
        }
    }

    /// Gives each vertex the normals of the triangles it's in, averaged by their areas. One in none keeps its own.
    private static func averageNormals(_ mesh: inout MeshBuffer) {
        guard let index = mesh.streams.firstIndex(where: { $0.semantic == .normal }), mesh.streams[index].componentCount >= 3 else { return }
        let positions = mesh.positions, size = mesh.streams[index].componentCount
        var sums = [SIMD3<Float>](repeating: .zero, count: mesh.vertexCount)
        for submesh in mesh.submeshes {
            for corners in mesh.triangles(in: submesh) {
                let origin = positions[corners.x]
                let cross = (positions[corners.y] - origin).cross(positions[corners.z] - origin)
                for corner in 0..<3 { sums[corners[corner]] += cross }
            }
        }
        for (vertex, sum) in sums.enumerated() where sum.length > 0 && sum.length.isFinite {
            store(sum.normalized, in: &mesh.streams[index].data, vertex * size)
        }
    }

    // MARK: Skinning

    private static func skin(_ mesh: inout MeshBuffer, by bones: [Matrix4x4], skinner: SCNSkinner, world: Matrix4x4, inverse: Matrix4x4) {
        let size = skinner.boneWeights.componentsPerVector
        let weights = skinner.boneWeights.values, indices = skinner.boneIndices.values
        var blended: [Matrix4x4] = []
        blended.reserveCapacity(mesh.vertexCount)
        for vertex in 0..<mesh.vertexCount {
            var x = SIMD4<Float>.zero, y = x, z = x, w = x
            for slot in vertex * size ..< (vertex + 1) * size {
                let weight = weights[slot], bone = Int(indices[slot])
                guard weight != 0, bones.indices.contains(bone) else { continue }
                let (a, b, c, d) = bones[bone].columns
                x += a * weight
                y += b * weight
                z += c * weight
                w += d * weight
            }
            blended.append(Matrix4x4(x, y, z, w))
        }
        // Takes a direction in the scene to the one the node's transform turns a normal from.
        let turn = world.transpose
        for index in mesh.streams.indices {
            let semantic = mesh.streams[index].semantic, stride = mesh.streams[index].componentCount
            guard semantic == .position || semantic == .normal || semantic == .tangent, stride >= 3 else { continue }
            var data = mesh.streams[index].data
            for vertex in 0..<mesh.vertexCount {
                let value = vector(data, vertex * stride), bone = blended[vertex]
                switch semantic {
                case .position:
                    // Its w is the sum of the weights, so what they lack of 1 is the node's own place.
                    store((inverse * (bone * SIMD4(value, 1))).xyz, in: &data, vertex * stride)
                default:
                    let inScene = bone.transformDirection(value)
                    let moved = semantic == .normal ? (turn * SIMD4(inScene, 0)).xyz : inverse.transformDirection(inScene)
                    if moved.length > 0 { store(moved.normalized, in: &data, vertex * stride) }
                }
            }
            mesh.streams[index].data = data
        }
    }

    private static func vector(_ data: [Float], _ start: Int) -> SIMD3<Float> {
        SIMD3(data[start], data[start + 1], data[start + 2])
    }

    private static func store(_ value: SIMD3<Float>, in data: inout [Float], _ start: Int) {
        data[start] = value.x
        data[start + 1] = value.y
        data[start + 2] = value.z
    }
}
