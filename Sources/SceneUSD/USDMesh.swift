import SceneCore
import SceneFormats

enum USDMesh {
    /// A triangulated, de-indexed mesh, with the point each vertex came from and whether its normals are the faces'.
    struct Built {
        var mesh: MeshBuffer
        /// Each vertex's index in the prim's `points`.
        var pointIndices: [Int]
        /// Whether the normals were made from the faces rather than authored.
        var faceNormals: Bool
    }

    static func make(_ prim: USDPrim) throws(SceneFormatError) -> MeshBuffer {
        try build(prim).mesh
    }

    /// The mesh, with `points` in place of the prim's when given.
    ///
    /// - Joint influences, when the prim has them, become `jointIndices` and `jointWeights` streams as wide as their
    ///   element size.
    /// - `displayColor` and `displayOpacity` become a `color` stream: the prim's own, or else a constant one an
    ///   ancestor in `inherited` authors (nearest first). Primvars nothing reads are left out.
    /// - A subdivision surface (`catmullClark` or `loop`) is its control cage with smooth normals, each point's the
    ///   average of its faces' area-weighted normals; authored normals don't apply to it, as in USD. `bilinear`
    ///   has flat normals.
    /// - With `faceMaterials` (a material index per face), faces are grouped into a submesh per material, in index
    ///   order.
    static func build(_ prim: USDPrim, points override: [SIMD3<Float>]? = nil, inherited: [USDPrim] = [],
                      faceMaterials: [Int]? = nil) throws(SceneFormatError) -> Built {
        let topology = try USDMeshTopology(prim)
        let subdivided = topology.subdivisionScheme != "none"
        guard ["none", "catmullClark", "loop", "bilinear"].contains(topology.subdivisionScheme) else {
            throw .unsupported("USD subdivision scheme \(topology.subdivisionScheme)")
        }
        let smooth = ["catmullClark", "loop"].contains(topology.subdivisionScheme)
        let points = override ?? topology.points, counts = topology.faceVertexCounts, indices = topology.faceVertexIndices
        guard points.count == topology.points.count else { throw USDRead.invalid("USD points samples change the point count") }
        let holeSet = topology.holes
        let leftHanded = topology.isLeftHanded
        let normals = subdivided ? nil : try USDPrimvar(prim, name: "normals", types: ["normal3f[]"], width: 3, fallback: "vertex", topology: topology)
        func display(_ name: String, _ type: String, _ width: Int) throws(SceneFormatError) -> USDPrimvar? {
            if let own = try USDPrimvar(prim, name: name, types: [type], width: width, fallback: "constant", topology: topology) { return own }
            for ancestor in inherited {
                guard let found = try USDPrimvar(ancestor, name: name, types: [type], width: width, fallback: "constant", topology: topology) else {
                    continue
                }
                // Only constant primvars are inherited.
                guard found.interpolation == "constant" else { return nil }
                return found
            }
            return nil
        }
        let displayColor = try display("primvars:displayColor", "color3f[]", 3)
        let displayOpacity = try display("primvars:displayOpacity", "float[]", 1)
        let uv = try USDPrimvar(prim, name: "primvars:st", types: ["texCoord2f[]", "float2[]"], width: 2, fallback: "constant",
                                topology: topology)
        // Optional authored tangent frame (xyz tangent, w handedness), as glTF TANGENT.
        let tangents = try USDPrimvar(prim, name: "primvars:tangents", types: ["float4[]"], width: 4, fallback: "vertex",
                                      topology: topology)
        let binding = try USDSkinBinding(prim, topology: topology)
        let influences = binding.jointIndices.flatMap { indices in binding.jointWeights.map { (indices, $0) } }
        if (binding.jointIndices == nil) != (binding.jointWeights == nil) {
            throw USDRead.invalid("USD joint indices and weights must be authored together")
        }
        var positions: [SIMD3<Float>] = []
        var pointIndices: [Int] = []
        var tangentData: [Float] = []
        var normalData: [Float] = []
        var uvData: [Float] = []
        var jointData: [Float] = []
        var weightData: [Float] = []
        var colorData: [Float] = []
        // A smooth surface's normals: each point's faces' area-weighted normals, summed.
        var pointNormals = [SIMD3<Float>](repeating: .zero, count: smooth ? points.count : 0)
        if smooth {
            var start = 0
            for (face, count) in counts.enumerated() {
                defer { start += count }
                guard !holeSet.contains(face) else { continue }
                let n = Self.areaNormal((0..<count).map { points[indices[start + $0]] }) * (leftHanded ? -1 : 1)
                for k in 0..<count { pointNormals[indices[start + k]] += n }
            }
        }
        var starts: [Int] = []
        var start = 0
        for count in counts { starts.append(start); start += count }
        if let faceMaterials, faceMaterials.count != counts.count { throw USDRead.invalid("USD face material count") }
        let order = faceMaterials.map { materials in counts.indices.sorted { (materials[$0], $0) < (materials[$1], $1) } } ?? Array(counts.indices)
        var submeshes: [Submesh] = []
        for face in order {
            let count = counts[face], offset = starts[face]
            guard !holeSet.contains(face) else { continue }
            let material = faceMaterials?[face] ?? 0
            if submeshes.last?.materialIndex != material {
                submeshes.append(Submesh(range: positions.count..<positions.count, materialIndex: material))
            }
            defer { submeshes[submeshes.count - 1].range = submeshes[submeshes.count - 1].range.lowerBound..<positions.count }
            let polygon = (0..<count).map { points[indices[offset + $0]] }
            // A triangle needs no triangulation, and zero-area triangles are valid authored topology.
            var triangles = count == 3 ? [SIMD3<Int>(0, 1, 2)] : Triangulation.triangulate([polygon])
            // A polygon ear clipping can't take apart (non-planar, self-touching or degenerate) is a fan, as
            // OpenUSD's renderers triangulate every polygon.
            if triangles.count != count - 2 { triangles = (1..<count - 1).map { SIMD3(0, $0, $0 + 1) } }
            let faceNormal = Triangulation.newellNormal(polygon) * (leftHanded ? -1 : 1)
            for triangle in triangles {
                let corners = leftHanded ? [triangle.x, triangle.z, triangle.y] : [triangle.x, triangle.y, triangle.z]
                for corner in corners {
                    let vertex = indices[offset + corner]
                    positions.append(points[vertex])
                    pointIndices.append(vertex)
                    if let normals {
                        normalData += normals.sample(point: vertex, face: face, corner: offset + corner)
                    } else if smooth, pointNormals[vertex].length > 0 {
                        let n = pointNormals[vertex].normalized
                        normalData += [n.x, n.y, n.z]
                    } else { normalData += [faceNormal.x, faceNormal.y, faceNormal.z] }
                    if displayColor != nil || displayOpacity != nil {
                        let rgb = displayColor?.sample(point: vertex, face: face, corner: offset + corner) ?? [1, 1, 1]
                        let alpha = displayOpacity?.sample(point: vertex, face: face, corner: offset + corner)[0] ?? 1
                        colorData += [rgb[0], rgb[1], rgb[2], alpha]
                    }
                    if let tangents {
                        tangentData += tangents.sample(point: vertex, face: face, corner: offset + corner)
                    }
                    if let uv {
                        let value = uv.sample(point: vertex, face: face, corner: offset + corner)
                        // USD st is bottom-origin; SceneFormats' texture streams are top-origin.
                        uvData += [value[0], 1 - value[1]]
                    }
                    if let (joints, weights) = influences {
                        jointData += joints.sample(point: vertex, face: face, corner: offset + corner)
                        weightData += weights.sample(point: vertex, face: face, corner: offset + corner)
                    }
                }
            }
        }
        var streams = [VertexStream(semantic: .position, vectors: positions),
                       VertexStream(semantic: .normal, componentCount: 3, data: normalData)]
        if uv != nil { streams.append(VertexStream(semantic: .textureCoordinate(0), componentCount: 2, data: uvData)) }
        if tangents != nil { streams.append(VertexStream(semantic: .tangent, componentCount: 4, data: tangentData)) }
        if !colorData.isEmpty { streams.append(VertexStream(semantic: .color, componentCount: 4, data: colorData)) }
        if let (joints, _) = influences {
            streams.append(VertexStream(semantic: .jointIndices, componentCount: joints.elementSize, data: jointData))
            streams.append(VertexStream(semantic: .jointWeights, componentCount: joints.elementSize, data: weightData))
        }
        let mesh = MeshBuffer(vertexCount: positions.count, streams: streams,
                              submeshes: submeshes)
        return Built(mesh: mesh, pointIndices: pointIndices, faceNormals: normals == nil)
    }

    /// A polygon's Newell normal, as long as twice its area.
    static func areaNormal(_ points: [SIMD3<Float>]) -> SIMD3<Float> {
        var n = SIMD3<Float>.zero
        for i in points.indices {
            let a = points[i], b = points[(i + 1) % points.count]
            n += SIMD3((a.y - b.y) * (a.z + b.z), (a.z - b.z) * (a.x + b.x), (a.x - b.x) * (a.y + b.y))
        }
        return n
    }
}
