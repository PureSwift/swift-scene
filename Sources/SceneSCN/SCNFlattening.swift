import SceneCore
import SceneGraph

extension SCNNode {

    /// A copy of the node with one geometry, made of its own and all those below it, and no children.
    ///
    /// As in SceneKit, the geometry has an element for each material and kind of primitive, by the materials' names;
    /// hidden nodes' geometries are in it too; skinned and morphed ones are as they are at rest; and the copy has the
    /// node's own light, camera and settings, but not those of the nodes below. It keeps the node's skinner and morpher
    /// if its geometry is the only one.
    public func flattenedClone() -> SCNNode {
        let copy = SCNNode()
        copy.name = name
        copy.light = light
        copy.camera = camera
        copy.isHidden = isHidden
        copy.sceneGraphNode.opacity = Float(opacity)
        copy.categoryBitMask = categoryBitMask
        copy.renderingOrder = renderingOrder
        copy.castsShadow = castsShadow
        copy.movabilityHint = movabilityHint
        copy.focusBehavior = focusBehavior
        copy.sceneGraphNode.localTransform = localTransform

        var pieces: [(geometry: SCNGeometry, place: Matrix4x4)] = []
        gather(into: &pieces, at: .identity)
        copy.geometry = SCNGeometry(merging: pieces)
        // Its vertices are then the node's, in the same order.
        if let geometry, pieces.count == 1, pieces[0].geometry === geometry {
            copy.morpher = morpher?.duplicate()
            copy.skinner = skinner?.duplicate()
        }
        return copy
    }

    private func gather(into pieces: inout [(geometry: SCNGeometry, place: Matrix4x4)], at place: Matrix4x4) {
        if let geometry { pieces.append((geometry, place)) }
        for child in childNodes {
            child.gather(into: &pieces, at: place * child.simdTransform)
        }
    }
}

extension SCNGeometry {

    /// Geometries put together as one, each at its place.
    convenience init(merging pieces: [(geometry: SCNGeometry, place: Matrix4x4)]) {
        struct Part {
            var material: SCNMaterial
            var primitive: PrimitiveType_
            var indices: [Int]
        }
        var parts: [Part] = []
        var semantics: [(semantic: VertexSemantic, size: Int)] = []
        var vertexCount = 0
        let meshes = pieces.map(\.geometry.sceneGraphGeometry.mesh)
        for mesh in meshes {
            for stream in mesh.streams {
                if let known = semantics.firstIndex(where: { $0.semantic == stream.semantic }) {
                    semantics[known].size = max(semantics[known].size, stream.componentCount)
                } else {
                    semantics.append((stream.semantic, stream.componentCount))
                }
            }
        }
        var data = semantics.map { _ in [Float]() }
        // What geometries without materials draw with.
        let plain = SCNMaterial()
        for (piece, mesh) in zip(pieces, meshes) {
            let materials = piece.geometry.materials.isEmpty ? [plain] : piece.geometry.materials
            for (index, submesh) in mesh.submeshes.enumerated() {
                let material = materials[max(submesh.materialIndex, 0) % materials.count]
                let element = SCNGeometryElement(submesh, of: mesh)
                var primitive = element.meshPrimitive, indices = element.indices
                if submesh.primitive == .triangleStrip {
                    // Strips don't join end to end.
                    indices = mesh.triangles(in: mesh.submeshes[index]).flatMap { [$0.x, $0.y, $0.z] }
                    primitive = .triangles
                }
                indices = indices.map { $0 + vertexCount }
                if let known = parts.firstIndex(where: { $0.material === material && $0.primitive == primitive }) {
                    parts[known].indices += indices
                } else {
                    parts.append(Part(material: material, primitive: primitive, indices: indices))
                }
            }
            for (slot, entry) in semantics.enumerated() {
                data[slot] += Self.values(of: mesh, entry.semantic, size: entry.size, at: piece.place)
            }
            vertexCount += mesh.vertexCount
        }
        // By the materials' names, those without one first, and otherwise as they came.
        let order = parts.indices.sorted { (parts[$0].material.name ?? "", $0) < (parts[$1].material.name ?? "", $1) }
        var indices: [Int] = [], submeshes: [Submesh] = []
        for (place, index) in order.enumerated() {
            let start = indices.count
            indices += parts[index].indices
            submeshes.append(Submesh(primitive: parts[index].primitive, range: start..<indices.count, materialIndex: place))
        }
        let streams = zip(semantics, data).map { VertexStream(semantic: $0.semantic, componentCount: $0.size, data: $1) }
        let mesh = vertexCount == 0 ? .empty
            : MeshBuffer(vertexCount: vertexCount, streams: streams, indices: IndexBuffer(indices), submeshes: submeshes)
        self.init(wrapping: Geometry(.mesh(mesh)), materials: order.map { parts[$0].material })
    }

    /// An attribute of each of a mesh's vertices, moved to a place; for a mesh without it, white or zeros.
    private static func values(of mesh: MeshBuffer, _ semantic: VertexSemantic, size: Int, at place: Matrix4x4) -> [Float] {
        let filler: Float = semantic == .color ? 1 : 0
        guard let stream = mesh.stream(semantic) else { return Array(repeating: filler, count: mesh.vertexCount * size) }
        var values: [Float] = []
        values.reserveCapacity(mesh.vertexCount * size)
        let turn = place.normalMatrix
        for vertex in 0..<mesh.vertexCount {
            var vector = Array(stream[vertex])
            // A missing alpha, or a tangent's missing side, is 1.
            while vector.count < size { vector.append(vector.count == 3 ? 1 : filler) }
            if place != .identity, size >= 3 {
                let value = SIMD3(vector[0], vector[1], vector[2])
                let moved: SIMD3<Float>? = switch semantic {
                case .position: place.transformPoint(value)
                case .normal: turn.transformDirection(value)
                case .tangent, .bitangent: place.transformDirection(value)
                default: nil
                }
                if let moved {
                    let result = semantic == .position || moved.length == 0 ? moved : moved.normalized
                    (vector[0], vector[1], vector[2]) = (result.x, result.y, result.z)
                }
            }
            values += vector
        }
        return values
    }
}
