import SceneCore
import SceneFormats

enum USDMesh {
    static func make(_ prim: USDPrim) throws(SceneFormatError) -> MeshBuffer {
        let topology = try USDMeshTopology(prim)
        guard topology.subdivisionScheme == "none" else { throw .unsupported("USD subdivision surfaces") }
        let points = topology.points, counts = topology.faceVertexCounts, indices = topology.faceVertexIndices
        let holeSet = topology.holes
        let leftHanded = topology.isLeftHanded
        let normals = try USDPrimvar(prim, name: "normals", types: ["normal3f[]"], width: 3, fallback: "vertex", topology: topology)
        let uv = try USDPrimvar(prim, name: "primvars:st", types: ["texCoord2f[]", "float2[]"], width: 2, fallback: "constant",
                                topology: topology)
        // Optional authored tangent frame (xyz tangent, w handedness), as glTF TANGENT.
        let tangents = try USDPrimvar(prim, name: "primvars:tangents", types: ["float4[]"], width: 4, fallback: "vertex",
                                      topology: topology)
        var positions: [SIMD3<Float>] = []
        var tangentData: [Float] = []
        var normalData: [Float] = []
        var uvData: [Float] = []
        var offset = 0
        for (face, count) in counts.enumerated() {
            defer { offset += count }
            guard !holeSet.contains(face) else { continue }
            let polygon = (0..<count).map { points[indices[offset + $0]] }
            // A triangle needs no triangulation, and zero-area triangles are valid authored topology.
            let triangles = count == 3 ? [SIMD3<Int>(0, 1, 2)] : Triangulation.triangulate([polygon])
            guard triangles.count == count - 2 else { throw USDRead.invalid("Degenerate USD polygon") }
            let faceNormal = Triangulation.newellNormal(polygon) * (leftHanded ? -1 : 1)
            for triangle in triangles {
                let corners = leftHanded ? [triangle.x, triangle.z, triangle.y] : [triangle.x, triangle.y, triangle.z]
                for corner in corners {
                    let vertex = indices[offset + corner]
                    positions.append(points[vertex])
                    if let normals {
                        normalData += normals.sample(point: vertex, face: face, corner: offset + corner)
                    } else { normalData += [faceNormal.x, faceNormal.y, faceNormal.z] }
                    if let tangents {
                        tangentData += tangents.sample(point: vertex, face: face, corner: offset + corner)
                    }
                    if let uv {
                        let value = uv.sample(point: vertex, face: face, corner: offset + corner)
                        // USD st is bottom-origin; SceneFormats' texture streams are top-origin.
                        uvData += [value[0], 1 - value[1]]
                    }
                }
            }
        }
        var streams = [VertexStream(semantic: .position, vectors: positions),
                       VertexStream(semantic: .normal, componentCount: 3, data: normalData)]
        if uv != nil { streams.append(VertexStream(semantic: .textureCoordinate(0), componentCount: 2, data: uvData)) }
        if tangents != nil { streams.append(VertexStream(semantic: .tangent, componentCount: 4, data: tangentData)) }
        return MeshBuffer(vertexCount: positions.count, streams: streams,
                          submeshes: positions.isEmpty ? [] : [Submesh(range: 0..<positions.count, materialIndex: 0)])
    }
}
