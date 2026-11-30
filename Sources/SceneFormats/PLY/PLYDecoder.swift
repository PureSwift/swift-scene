import SceneCore
import SceneGraph

/// Reads a PLY file into a scene: one node whose geometry has the vertices' positions, and their normals, colors and
/// texture coordinates when the file has them. Faces of more than three corners are fanned into triangles. Texture
/// coordinates are `s`/`t`, `u`/`v` or `texture_u`/`texture_v`, flipped to start at the top; colors are `red`,
/// `green`, `blue` and `alpha`, scaled from 255 when they're integers.
public struct PLYDecoder: SceneAssetDecoder {

    public static let fileExtensions = ["ply"]

    public init() {}

    public func decode(_ data: [UInt8]) async throws(SceneFormatError) -> Scene {
        try decodeScene(data)
    }

    public func decodeScene(_ data: [UInt8]) throws(SceneFormatError) -> Scene {
        try scene(from: PLYDocument(data))
    }

    public func scene(from document: PLYDocument) throws(SceneFormatError) -> Scene {
        guard let vertices = document.element(named: "vertex"), let xs = vertices.scalars("x"),
              let ys = vertices.scalars("y"), let zs = vertices.scalars("z") else {
            throw .malformed("A PLY file without vertex positions", offset: nil)
        }
        let count = vertices.count
        func floats(_ names: [String]) -> [Float]? {
            let columns = names.compactMap { vertices.scalars($0) }
            guard columns.count == names.count else { return nil }
            return (0..<count).flatMap { row in columns.map { Float($0[row]) } }
        }
        var streams = [VertexStream(semantic: .position, componentCount: 3,
                                    data: (0..<count).flatMap { [Float(xs[$0]), Float(ys[$0]), Float(zs[$0])] })]
        if let normals = floats(["nx", "ny", "nz"]) {
            streams.append(VertexStream(semantic: .normal, componentCount: 3, data: normals))
        }
        for names in [["s", "t"], ["u", "v"], ["texture_u", "texture_v"]] {
            guard let coordinates = floats(names) else { continue }
            streams.append(VertexStream(semantic: .textureCoordinate(0), componentCount: 2,
                                        data: stride(from: 0, to: coordinates.count, by: 2).flatMap { [coordinates[$0], 1 - coordinates[$0 + 1]] }))
            break
        }
        if var colors = floats(["red", "green", "blue"]) {
            let isInteger = vertices.properties.first { $0.name == "red" }.map { $0.type != .float && $0.type != .double } ?? false
            if isInteger { colors = colors.map { $0 / 255 } }
            let alphas = vertices.scalars("alpha").map { $0.map { Float($0) / (isInteger ? 255 : 1) } }
            streams.append(VertexStream(semantic: .color, componentCount: 4,
                                        data: (0..<count).flatMap { [colors[$0 * 3], colors[$0 * 3 + 1], colors[$0 * 3 + 2], alphas?[$0] ?? 1] }))
        }
        var indices: [Int] = []
        for face in document.element(named: "face")?.lists("vertex_indices") ?? document.element(named: "face")?.lists("vertex_index") ?? [] {
            let corners = face.map { Int($0) }
            guard corners.count >= 3, corners.allSatisfy({ $0 >= 0 && $0 < count }) else { continue }
            for corner in 1..<(corners.count - 1) { indices += [corners[0], corners[corner], corners[corner + 1]] }
        }
        if !streams.contains(where: { $0.semantic == .normal }) {
            streams.append(VertexStream(semantic: .normal, componentCount: 3, data: Self.vertexNormals(streams[0].data, indices)))
        }
        let mesh = MeshBuffer(vertexCount: count, streams: streams, indices: IndexBuffer(indices),
                              submeshes: [Submesh(range: 0 ..< indices.count, materialIndex: 0, name: nil)])
        let scene = Scene()
        scene.rootNode.addChild(Node(name: nil, geometry: Geometry(mesh: mesh, materials: [Material(MaterialDescriptor(lightingModel: .phong))])))
        return scene
    }

    /// Area-weighted vertex normals, for files without their own.
    static func vertexNormals(_ positions: [Float], _ indices: [Int]) -> [Float] {
        var normals = Array(repeating: SIMD3<Float>.zero, count: positions.count / 3)
        func point(_ i: Int) -> SIMD3<Float> { SIMD3(positions[i * 3], positions[i * 3 + 1], positions[i * 3 + 2]) }
        for t in stride(from: 0, to: indices.count - 2, by: 3) {
            let (a, b, c) = (indices[t], indices[t + 1], indices[t + 2])
            let n = (point(b) - point(a)).cross(point(c) - point(a))
            normals[a] += n
            normals[b] += n
            normals[c] += n
        }
        return normals.flatMap { n in let u = n.normalized; return [u.x, u.y, u.z] }
    }
}

/// Reads an STL file into a scene: one node of flat triangles, each with its facet's normal, or the triangle's own
/// when the facet's is zero.
public struct STLDecoder: SceneAssetDecoder {

    public static let fileExtensions = ["stl"]

    public init() {}

    public func decode(_ data: [UInt8]) async throws(SceneFormatError) -> Scene {
        try decodeScene(data)
    }

    public func decodeScene(_ data: [UInt8]) throws(SceneFormatError) -> Scene {
        scene(from: try STLDocument(data))
    }

    public func scene(from document: STLDocument) -> Scene {
        var positions: [Float] = []
        var normals: [Float] = []
        for facet in document.facets {
            let (a, b, c) = facet.vertices
            var normal = facet.normal
            if normal == .zero { normal = (b - a).cross(c - a).normalized }
            for point in [a, b, c] {
                positions += [point.x, point.y, point.z]
                normals += [normal.x, normal.y, normal.z]
            }
        }
        let count = positions.count / 3
        let mesh = MeshBuffer(vertexCount: count,
                              streams: [VertexStream(semantic: .position, componentCount: 3, data: positions),
                                        VertexStream(semantic: .normal, componentCount: 3, data: normals)],
                              indices: IndexBuffer(Array(0..<count)),
                              submeshes: [Submesh(range: 0 ..< count, materialIndex: 0, name: nil)])
        let scene = Scene()
        scene.rootNode.addChild(Node(name: document.name.isEmpty ? nil : document.name,
                                     geometry: Geometry(mesh: mesh, materials: [Material(MaterialDescriptor(lightingModel: .phong))])))
        return scene
    }
}
