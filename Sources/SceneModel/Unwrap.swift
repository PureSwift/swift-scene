import SceneCore

extension ModelMesh {

    /// Gives every vertex a texture coordinate in a non-overlapping chart layout (`addUnwrappedTextureCoordinates`).
    ///
    /// As in Model I/O, the vertices are made unique first, and an existing attribute of that name is overwritten in
    /// its format; otherwise a float2 attribute is added in a buffer of its own. The layout is this implementation's
    /// own and doesn't reproduce Model I/O's: triangles are grouped into charts of edge-connected faces facing the
    /// same axis, each chart is projected onto that axis's plane at its true scale, and the charts are packed in rows
    /// into the unit square with a margin between them. Every coordinate is in [0, 1], no two charts overlap, and
    /// every triangle keeps its proportions.
    public func addUnwrappedTextureCoordinates(named name: String) {
        makeVerticesUnique()
        guard let positions = attributeValues(named: VertexAttributeName.position)?.map(\.xyz) else { return }
        let triangles = submeshes.flatMap { submesh -> [[Int]] in
            let indices = (submesh.triangleIndices ?? []).map(Int.init)
            return stride(from: 0, to: indices.count - 2, by: 3).map { Array(indices[$0..<$0 + 3]) }
        }
        var coordinates = Array(repeating: SIMD2<Float>.zero, count: vertexCount)
        let charts = Self.charts(triangles, positions)
        // Each chart's vertices projected, relative to the chart's lower corner, and its size.
        var projected: [(vertices: [(Int, SIMD2<Float>)], size: SIMD2<Float>)] = []
        for chart in charts {
            let axis = chart.axis
            let (u, v) = axis % 3 == 0 ? (2, 1) : axis % 3 == 1 ? (0, 2) : (0, 1)
            let flip: Float = axis >= 3 ? -1 : 1
            var points: [(Int, SIMD2<Float>)] = []
            for vertex in Set(chart.triangles.flatMap { triangles[$0] }).sorted() {
                let p = positions[vertex]
                points.append((vertex, SIMD2(p[u] * (axis % 3 == 0 ? -flip : flip), p[v])))
            }
            let low = points.reduce(SIMD2<Float>(repeating: .infinity)) { pointwiseMin($0, $1.1) }
            let high = points.reduce(SIMD2<Float>(repeating: -.infinity)) { pointwiseMax($0, $1.1) }
            projected.append((points.map { ($0.0, $0.1 - low) }, pointwiseMax(high - low, SIMD2(repeating: 1e-6))))
        }
        // Rows, tallest charts first, in a square side wide enough for them all with margins.
        let order = projected.indices.sorted { projected[$0].size.y > projected[$1].size.y }
        let area = projected.reduce(Float(0)) { $0 + $1.size.x * $1.size.y }
        let widest = projected.map(\.size.x).max() ?? 1
        let margin = max(area.squareRoot(), widest) * 0.02
        var side = max(area.squareRoot() * 1.1, widest + 2 * margin)
        var placements: [Int: SIMD2<Float>] = [:]
        while true {
            placements.removeAll()
            var cursor = SIMD2<Float>(margin, margin)
            var rowHeight: Float = 0
            for chart in order {
                let size = projected[chart].size
                if cursor.x + size.x + margin > side {
                    cursor = SIMD2(margin, cursor.y + rowHeight + margin)
                    rowHeight = 0
                }
                placements[chart] = cursor
                cursor.x += size.x + margin
                rowHeight = max(rowHeight, size.y)
            }
            if cursor.y + rowHeight + margin <= side { break }
            side *= 1.1
        }
        for (chart, layout) in projected.enumerated() {
            let origin = placements[chart]!
            for (vertex, point) in layout.vertices {
                coordinates[vertex] = (origin + point) / side
            }
        }
        let values = coordinates.map { SIMD4($0.x, $0.y, 0, 1) }
        if let attribute = vertexDescriptor.attribute(named: name), attribute.format.isValid {
            write(values, to: attribute)
        } else {
            appendBuffer(for: VertexAttribute(name: name, format: .float2, offset: 0, bufferIndex: vertexBuffers.count),
                         values: values)
        }
    }

    /// Triangles grouped by the axis they face most (0–2 positive x, y, z; 3–5 negative) and by sharing an edge,
    /// matched by position.
    static func charts(_ triangles: [[Int]], _ positions: [SIMD3<Float>]) -> [(axis: Int, triangles: [Int])] {
        let index = PositionIndex(positions)
        let axes = triangles.map { triangle -> Int in
            let n = (positions[triangle[1]] - positions[triangle[0]]).cross(positions[triangle[2]] - positions[triangle[0]])
            let magnitude = SIMD3(abs(n.x), abs(n.y), abs(n.z))
            let axis = magnitude.x >= magnitude.y && magnitude.x >= magnitude.z ? 0 : magnitude.y >= magnitude.z ? 1 : 2
            return n[axis] < 0 ? axis + 3 : axis
        }
        struct Edge: Hashable { let low: Int, high: Int }
        var byEdge: [Edge: [Int]] = [:]
        for (number, triangle) in triangles.enumerated() {
            for corner in 0..<3 {
                let a = index.class(of: triangle[corner]) ?? triangle[corner]
                let b = index.class(of: triangle[(corner + 1) % 3]) ?? triangle[(corner + 1) % 3]
                byEdge[Edge(low: min(a, b), high: max(a, b)), default: []].append(number)
            }
        }
        var chartOf = Array(repeating: -1, count: triangles.count)
        var charts: [(axis: Int, triangles: [Int])] = []
        for start in triangles.indices where chartOf[start] < 0 {
            var members: [Int] = []
            var stack = [start]
            chartOf[start] = charts.count
            while let triangle = stack.popLast() {
                members.append(triangle)
                for corner in 0..<3 {
                    let a = index.class(of: triangles[triangle][corner]) ?? triangles[triangle][corner]
                    let b = index.class(of: triangles[triangle][(corner + 1) % 3]) ?? triangles[triangle][(corner + 1) % 3]
                    for neighbor in byEdge[Edge(low: min(a, b), high: max(a, b))] ?? []
                    where chartOf[neighbor] < 0 && axes[neighbor] == axes[start] {
                        chartOf[neighbor] = charts.count
                        stack.append(neighbor)
                    }
                }
            }
            charts.append((axes[start], members.sorted()))
        }
        return charts
    }
}
