import SceneCore

extension ModelMesh {

    /// A submesh subdivided by Catmull–Clark `levels` times
    /// (`initMeshBySubdividingMesh:submeshIndex:subdivisionLevels:allocator:` and `newSubdividedMesh`).
    ///
    /// As in Model I/O, the result has positions only, in one buffer, and one unnamed submesh of triangles with
    /// 32-bit indices, and is named `<name>_subd<levels>`. Faces connect through their indices, not their positions,
    /// so a box's faces, which don't share vertices, subdivide separately. Each level's points are the input's
    /// vertices, all of them, then the face points in face order, then the edge points in the order edges are first
    /// met. Boundary edges and vertices follow the smooth boundary rules, corners included. Nil without positions or
    /// with no such submesh.
    public static func subdividing(_ mesh: ModelMesh, submeshIndex: Int, levels: Int,
                                   allocator: (any ModelMeshBufferAllocator)? = nil) -> ModelMesh? {
        guard mesh.submeshes.indices.contains(submeshIndex), levels > 0,
              let positions = mesh.attributeValues(named: VertexAttributeName.position)?.map(\.xyz) else { return nil }
        let submesh = mesh.submeshes[submeshIndex]
        var polygons = ModelMesh.polygons(of: submesh)
        var points = positions
        var edges: [(Int, Int)]?
        for _ in 0..<levels {
            (points, polygons, edges) = catmullClark(points, polygons, edgeOrder: edges)
        }
        var triangles: [UInt32] = []
        for polygon in polygons where polygon.count >= 3 {
            for corner in 1..<(polygon.count - 1) {
                triangles += [polygon[0], polygon[corner], polygon[corner + 1]].map { UInt32($0) }
            }
        }
        let allocator = allocator ?? mesh.allocator
        var bytes = [UInt8](repeating: 0, count: points.count * 12)
        bytes.withUnsafeMutableBytes { buffer in
            for (index, point) in points.enumerated() {
                VertexFormat.float3.write(SIMD4(point, 0), to: buffer.baseAddress! + index * 12)
            }
        }
        var descriptor = VertexDescriptor()
        descriptor.attributes[0] = VertexAttribute(name: VertexAttributeName.position, format: .float3, offset: 0, bufferIndex: 0)
        descriptor.layouts[0] = VertexBufferLayout(stride: 12)
        let result = ModelSubmesh(indices: triangles, indexType: .uInt32, geometryType: .triangles, material: submesh.material,
                                  allocator: allocator)
        return ModelMesh(vertexBuffer: allocator.makeBuffer(bytes: bytes, type: .vertex), vertexCount: points.count,
                         descriptor: descriptor, submeshes: [result], name: "\(mesh.name)_subd\(levels)")
    }

    static func polygons(of submesh: ModelSubmesh) -> [[Int]] {
        let indices = submesh.indices.map(Int.init)
        switch submesh.geometryType {
        case .triangles: return stride(from: 0, to: indices.count - 2, by: 3).map { Array(indices[$0..<$0 + 3]) }
        case .quads: return stride(from: 0, to: indices.count - 3, by: 4).map { Array(indices[$0..<$0 + 4]) }
        case .triangleStrips:
            let triangles = ModelSubmesh.triangles(fromStrips: submesh.indices).map(Int.init)
            return stride(from: 0, to: triangles.count - 2, by: 3).map { Array(triangles[$0..<$0 + 3]) }
        case .variableTopology:
            var start = 0
            return (submesh.topology?.faceCorners ?? []).compactMap { corners in
                let count = Int(corners)
                defer { start += count }
                return start + count <= indices.count ? Array(indices[start..<start + count]) : nil
            }
        case .points, .lines: return []
        }
    }

    /// One Catmull–Clark step: every polygon becomes one quad per corner.
    ///
    /// Edges are numbered in `edgeOrder` when given, else in the order the polygons first meet them. The step returns
    /// its own edges in the order Model I/O numbers them at the next level: each face's edges from its edge points to
    /// its face point, face by face, then each old edge's two halves.
    static func catmullClark(_ points: [SIMD3<Float>], _ polygons: [[Int]],
                             edgeOrder: [(Int, Int)]?) -> ([SIMD3<Float>], [[Int]], [(Int, Int)]) {
        let vertexCount = points.count
        let facePoints = polygons.map { polygon in polygon.reduce(SIMD3<Float>.zero) { $0 + points[$1] } / Float(polygon.count) }

        struct Edge: Hashable { let low: Int, high: Int }
        var edgeIndex: [Edge: Int] = [:]
        var edgeEnds: [(Int, Int)] = []
        var edgeFaces: [[Int]] = []
        var vertexFaces = Array(repeating: [Int](), count: vertexCount)
        var vertexEdges = Array(repeating: [Int](), count: vertexCount)
        func edge(_ a: Int, _ b: Int) -> Int { edgeIndex[Edge(low: min(a, b), high: max(a, b))]! }
        for (a, b) in edgeOrder ?? [] {
            let key = Edge(low: min(a, b), high: max(a, b))
            guard edgeIndex[key] == nil else { continue }
            edgeIndex[key] = edgeEnds.count
            edgeEnds.append((a, b))
            edgeFaces.append([])
            vertexEdges[a].append(edgeEnds.count - 1)
            vertexEdges[b].append(edgeEnds.count - 1)
        }
        for (face, polygon) in polygons.enumerated() {
            for (corner, a) in polygon.enumerated() {
                vertexFaces[a].append(face)
                let b = polygon[(corner + 1) % polygon.count]
                let key = Edge(low: min(a, b), high: max(a, b))
                if let existing = edgeIndex[key] {
                    edgeFaces[existing].append(face)
                } else {
                    edgeIndex[key] = edgeEnds.count
                    edgeEnds.append((a, b))
                    edgeFaces.append([face])
                    vertexEdges[a].append(edgeEnds.count - 1)
                    vertexEdges[b].append(edgeEnds.count - 1)
                }
            }
        }
        let edgePoints = edgeEnds.indices.map { index -> SIMD3<Float> in
            let (a, b) = edgeEnds[index]
            let faces = edgeFaces[index]
            if faces.count == 2 {
                return (points[a] + points[b] + facePoints[faces[0]] + facePoints[faces[1]]) / 4
            }
            return (points[a] + points[b]) / 2
        }
        let vertexPoints = (0..<vertexCount).map { vertex -> SIMD3<Float> in
            let point = points[vertex]
            let faces = vertexFaces[vertex], edges = vertexEdges[vertex]
            guard !faces.isEmpty else { return point }
            let boundary = edges.filter { edgeFaces[$0].count != 2 }
            if !boundary.isEmpty {
                guard boundary.count == 2 else { return point }
                let others = boundary.map { edgeEnds[$0].0 == vertex ? points[edgeEnds[$0].1] : points[edgeEnds[$0].0] }
                return point * 0.75 + (others[0] + others[1]) * 0.125
            }
            let n = Float(edges.count)
            let faceAverage = faces.reduce(SIMD3<Float>.zero) { $0 + facePoints[$1] } / Float(faces.count)
            let midpointAverage = edges.reduce(SIMD3<Float>.zero) { $0 + (points[edgeEnds[$1].0] + points[edgeEnds[$1].1]) / 2 } / n
            return (faceAverage + 2 * midpointAverage + (n - 3) * point) / n
        }
        let faceBase = vertexCount, edgeBase = vertexCount + polygons.count
        var quads: [[Int]] = []
        quads.reserveCapacity(polygons.reduce(0) { $0 + $1.count })
        for (face, polygon) in polygons.enumerated() {
            let count = polygon.count
            for corner in 0..<count {
                let next = edge(polygon[corner], polygon[(corner + 1) % count]) + edgeBase
                let previous = edge(polygon[(corner + count - 1) % count], polygon[corner]) + edgeBase
                let quad = [polygon[corner], next, faceBase + face, previous]
                // Model I/O starts each quad of a quad at a different corner; a triangle's start at their own.
                let start = count == 4 ? (4 - corner) % 4 : 0
                quads.append((0..<4).map { quad[(start + $0) % 4] })
            }
        }
        var nextEdges: [(Int, Int)] = []
        for (face, polygon) in polygons.enumerated() {
            for corner in polygon.indices {
                nextEdges.append((edge(polygon[corner], polygon[(corner + 1) % polygon.count]) + edgeBase, faceBase + face))
            }
        }
        for (index, (a, b)) in edgeEnds.enumerated() {
            nextEdges += [(a, index + edgeBase), (index + edgeBase, b)]
        }
        return (vertexPoints + facePoints + edgePoints, quads, nextEdges)
    }
}
