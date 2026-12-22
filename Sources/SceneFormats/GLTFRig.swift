import SceneCore
import SceneGraph

/// A glTF node's skinned or morphed mesh, for what poses it itself rather than by `GLTFSceneRuntime`.
package struct GLTFRig {

    package struct Shape {
        package let name: String
        /// How far it moves each vertex, and turns its normal and tangent where the file says so.
        package let offsets: [SIMD3<Float>]
        package let normals: [SIMD3<Float>]?
        package let tangents: [SIMD3<Float>]?
    }

    package struct Mesh {
        package let node: Node
        /// The mesh as it's bound, in the skeleton's space, with streams of its joints' indices and weights.
        package let mesh: MeshBuffer
        package let shapes: [Shape]
    }

    /// The node with the mesh.
    package let root: Node
    /// The skin's name, or one made up, that no other rig has.
    package let name: String
    /// Joints' names, each its own, a parent's before its children's. None for a mesh that's only morphed.
    package let joints: [String]
    package let parents: [Int?]
    package let inverseBinds: [Matrix4x4]
    /// Each joint's transform as the file's nodes have it, in its parent's space.
    package let rest: [Matrix4x4]
    /// Where the skeleton is in the root's space.
    package let placement: Matrix4x4
    package let meshes: [Mesh]

    let jointNodes: [Node]
    /// The node whose space the skeleton is in; nil for the scene's.
    let base: Node?
    let shapeNames: [String]
    let defaultWeights: [Float]
    let runtime: GLTFSceneRuntime

    /// Each joint's transform in its parent's space, as the nodes are now.
    package func transforms() -> [Matrix4x4] {
        guard !jointNodes.isEmpty else { return [] }
        // A mesh that moves apart from its skeleton takes the difference out of its joints that hang from nothing.
        let place = Self.matrix(of: base, in: root)
        var moved = Matrix4x4.identity
        if let place, place != placement, let back = placement.inverted { moved = back * place }
        return Self.locals(jointNodes, parents: parents, base: base).enumerated().map { index, matrix in
            parents[index] == nil && moved != .identity ? moved * matrix : matrix
        }
    }

    /// How much of each blend shape there is now, by name.
    package func weights() -> [String: Float] {
        let weights = runtime.morphWeights[ObjectIdentifier(root)] ?? defaultWeights
        return Dictionary(zip(shapeNames, weights), uniquingKeysWith: { first, _ in first })
    }

    // MARK: Matrices

    /// A node's matrix in another's space, by way of the nearest node above both, so what they share isn't in it. Nil in
    /// a space that's flat.
    static func matrix(of node: Node?, in other: Node?) -> Matrix4x4? {
        var above: [ObjectIdentifier: Matrix4x4] = [:]
        var place = Matrix4x4.identity, current = other
        while let step = current {
            above[ObjectIdentifier(step)] = place
            place = step.localTransform.matrix * place
            current = step.parent
        }
        let whole = place
        place = .identity
        current = node
        while let step = current {
            if let shared = above[ObjectIdentifier(step)] {
                return shared == .identity ? place : shared.inverted.map { $0 * place }
            }
            place = step.localTransform.matrix * place
            current = step.parent
        }
        return whole.inverted.map { $0 * place }
    }

    static func locals(_ joints: [Node], parents: [Int?], base: Node?) -> [Matrix4x4] {
        zip(joints, parents).map { joint, parent in
            matrix(of: joint, in: parent.map { joints[$0] } ?? base) ?? .identity
        }
    }
}

extension GLTFSceneRuntime {

    /// Its rigs, which it no longer deforms, only poses the joints of. Meshes of points and lines stay its own.
    package func takeRigs() -> [GLTFRig] {
        // They rest as the file's nodes are, not as its first animation has them.
        let posed = initialTransforms.map { ($0.0, $0.0.localTransform) }
        for (node, transform) in initialTransforms { node.localTransform = transform }
        defer { for (node, transform) in posed { node.localTransform = transform } }

        var owners: [(owner: Node, deformations: [Deformation])] = []
        var kept: [Deformation] = []
        for deformation in deformations {
            guard deformation.base.submeshes.allSatisfy({ $0.primitive == .triangles || $0.primitive == .triangleStrip }) else {
                kept.append(deformation)
                continue
            }
            if let index = owners.firstIndex(where: { $0.owner === deformation.owner }) {
                owners[index].deformations.append(deformation)
            } else {
                owners.append((deformation.owner, [deformation]))
            }
        }
        deformations = kept
        var names: Set<String> = []
        return owners.map { owner, deformations in
            rig(owner, deformations, name: Self.unique(deformations[0].skinName ?? "Skeleton", among: &names))
        }
    }

    private static func unique(_ name: String, among names: inout Set<String>) -> String {
        var own = name, number = 1
        while !names.insert(own).inserted {
            own = "\(name)[\(number)]"
            number += 1
        }
        return own
    }

    private func rig(_ owner: Node, _ deformations: [Deformation], name: String) -> GLTFRig {
        let first = deformations[0], count = first.joints.count
        let places = Dictionary(uniqueKeysWithValues: first.joints.enumerated().map { (ObjectIdentifier($1), $0) })
        let above = first.joints.map { joint -> Int? in
            var current = joint.parent
            while let node = current {
                if let place = places[ObjectIdentifier(node)] { return place }
                current = node.parent
            }
            return nil
        }
        // In the file's order, but for a joint listed before the one it hangs from.
        var order: [Int] = [], placed = [Int?](repeating: nil, count: count)
        while order.count < count {
            for joint in 0..<count where placed[joint] == nil && above[joint].map({ placed[$0] != nil }) ?? true {
                placed[joint] = order.count
                order.append(joint)
            }
        }
        let joints = order.map { first.joints[$0] }
        let parents = order.map { above[$0].flatMap { placed[$0] } }
        let base = joints.first?.parent
        let rest = GLTFRig.locals(joints, parents: parents, base: base)
        var binds = order.map { first.inverseBinds[$0] }
        // A mesh may be bound in a space of its own. It's put where its first joint has it at rest, so that it's as big
        // as it looks and the right way up before it's posed.
        var bind = Matrix4x4.identity
        if count > 0 {
            let own = rest[0] * binds[0]
            if !own.isNear(.identity), let back = own.inverted, back.columnMajorElements.allSatisfy(\.isFinite) {
                bind = own
                binds = binds.map { $0 * back }
            }
        }
        var names: Set<String> = []
        let shapeNames = first.shapeNames.map { Self.unique($0, among: &names) }
        return GLTFRig(root: owner, name: name, joints: {
            var names: Set<String> = []
            return joints.enumerated().map { Self.unique($1.name ?? "Joint \($0 + 1)", among: &names) }
        }(), parents: parents, inverseBinds: binds, rest: rest,
                       placement: (count > 0 ? GLTFRig.matrix(of: base, in: owner) : nil) ?? .identity,
                       meshes: deformations.map { Self.mesh($0, bind: bind, joints: placed.map { $0 ?? 0 }, shapeNames: shapeNames) },
                       jointNodes: joints, base: base, shapeNames: shapeNames, defaultWeights: first.weights, runtime: self)
    }

    private static func mesh(_ deformation: Deformation, bind: Matrix4x4, joints: [Int], shapeNames: [String]) -> GLTFRig.Mesh {
        var mesh = deformation.base
        let count = mesh.vertexCount, isPlaced = bind != .identity, turn = bind.normalMatrix
        /// How much longer the binding makes each vertex's normal or tangent, which its shapes' go by.
        var lengths: [VertexSemantic: [Float]] = [:]
        if isPlaced {
            for index in mesh.streams.indices {
                let semantic = mesh.streams[index].semantic, size = mesh.streams[index].componentCount
                guard [.position, .normal, .tangent].contains(semantic), size >= 3 else { continue }
                var data = mesh.streams[index].data
                for vertex in 0..<count {
                    let value = SIMD3(data[vertex * size], data[vertex * size + 1], data[vertex * size + 2])
                    var moved = semantic == .position ? bind.transformPoint(value)
                        : (semantic == .normal ? turn : bind).transformDirection(value)
                    if semantic != .position {
                        let length = moved.length > 0 ? moved.length : 1
                        lengths[semantic, default: []].append(length)
                        moved /= length
                    }
                    for axis in 0..<3 { data[vertex * size + axis] = moved[axis] }
                }
                mesh.streams[index].data = data
            }
            mesh.bounds = BoundingBox(points: mesh.positions)
        }
        if let index = mesh.streams.firstIndex(where: { $0.semantic == .jointIndices }), !joints.isEmpty {
            mesh.streams[index].data = mesh.streams[index].data.map { Float(joints[Int($0)]) }
        }
        func deltas(_ target: [VertexSemantic: [Float]], _ semantic: VertexSemantic) -> [SIMD3<Float>]? {
            target[semantic].map { data in
                (0..<count).map { vertex in
                    let value = SIMD3(data[vertex * 3], data[vertex * 3 + 1], data[vertex * 3 + 2])
                    guard isPlaced else { return value }
                    return (semantic == .normal ? turn : bind).transformDirection(value) / (lengths[semantic]?[vertex] ?? 1)
                }
            }
        }
        let shapes = zip(shapeNames, deformation.morphs).map { name, target in
            GLTFRig.Shape(name: name, offsets: deltas(target, .position) ?? Array(repeating: .zero, count: count),
                          normals: deltas(target, .normal), tangents: deltas(target, .tangent))
        }
        return GLTFRig.Mesh(node: deformation.node, mesh: mesh, shapes: shapes)
    }
}

private extension Matrix4x4 {

    func isNear(_ other: Matrix4x4) -> Bool {
        zip(columnMajorElements, other.columnMajorElements).allSatisfy { abs($0 - $1) < 1e-5 }
    }
}
