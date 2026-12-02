import SceneCore

// Model I/O's mesh operations: attributes added, removed, replaced and relaid out; vertices made unique; normals,
// tangent bases and flipped texture coordinates. Each follows what Model I/O does, as the reference data records it
// (Tests/SceneModelTests/Fixtures/README.md), including where that isn't what the documentation suggests.

extension ModelMesh {

    // MARK: Attributes

    /// Adds an attribute in a buffer of its own, every value zero (`addAttributeWithName:format:`): Model I/O doesn't
    /// use the attribute's initialization value, so a color's alpha is 0 too. As in Model I/O, the buffer's stride is
    /// the format's packed size, so the normalized 8-bit formats get an empty buffer.
    public func addAttribute(named name: String, format: VertexFormat) {
        let attribute = VertexAttribute(name: name, format: format, offset: 0, bufferIndex: vertexBuffers.count)
        let values = Array(repeating: SIMD4<Float>.zero, count: vertexCount)
        appendBuffer(for: attribute, values: values)
    }

    /// Adds an attribute with a copy of `data`, one value of `format` every `stride` bytes
    /// (`addAttributeWithName:format:type:data:stride:time:`). Model I/O names the attribute after `type`, not
    /// `name`, and so does this.
    public func addAttribute(named name: String, format: VertexFormat, type: String, data: [UInt8], stride: Int,
                             time: Double = 0) {
        var attribute = VertexAttribute(name: type, format: format, offset: 0, bufferIndex: vertexBuffers.count)
        attribute.time = time
        let values: [SIMD4<Float>] = data.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return [] }
            return (0..<vertexCount).map { vertex in
                let start = vertex * stride
                return start + format.byteCount <= bytes.count ? format.read(from: base + start) : attribute.initializationValue
            }
        }
        appendBuffer(for: attribute, values: values)
    }

    func appendBuffer(for attribute: VertexAttribute, values: [SIMD4<Float>]) {
        let stride = attribute.format.packedByteCount
        let buffer = allocator.makeBuffer(length: vertexCount * stride, type: .vertex)
        if stride > 0 {
            buffer.withUnsafeMutableBytes { bytes in
                for (vertex, value) in values.enumerated() where (vertex + 1) * stride <= bytes.count {
                    attribute.format.write(value, to: bytes.baseAddress! + vertex * stride)
                }
            }
        }
        vertexBuffers.append(buffer)
        storedDescriptor.addOrReplaceAttribute(attribute)
        while storedDescriptor.layouts.count <= attribute.bufferIndex { storedDescriptor.layouts.append(VertexBufferLayout()) }
        storedDescriptor.layouts[attribute.bufferIndex].stride = stride
    }

    /// Empties the attribute's slot in the descriptor; its data stays in its buffer (`removeAttributeNamed:`).
    public func removeAttribute(named name: String) {
        storedDescriptor.removeAttribute(named: name)
    }

    /// Copies `data`'s values into the attribute, which takes `data`'s format (`replaceAttributeNamed:withData:`);
    /// adds the attribute if there is none.
    public func replaceAttribute(named name: String, with data: VertexAttributeData) {
        let values = data.values(count: vertexCount)
        guard let attribute = vertexDescriptor.attribute(named: name), attribute.format == data.format else {
            removeAttribute(named: name)
            appendBuffer(for: VertexAttribute(name: name, format: data.format, offset: 0, bufferIndex: vertexBuffers.count),
                         values: values)
            return
        }
        write(values, to: attribute)
    }

    /// Copies `data`'s values into the attribute in its own format (`updateAttributeNamed:withData:`); adds the
    /// attribute in `data`'s format if there is none.
    public func updateAttribute(named name: String, with data: VertexAttributeData) {
        let values = data.values(count: vertexCount)
        guard let attribute = vertexDescriptor.attribute(named: name), attribute.format.isValid else {
            appendBuffer(for: VertexAttribute(name: name, format: data.format, offset: 0, bufferIndex: vertexBuffers.count),
                         values: values)
            return
        }
        write(values, to: attribute)
    }

    /// Writes one value per vertex into `attribute`'s place in its buffer.
    func write(_ values: [SIMD4<Float>], to attribute: VertexAttribute) {
        guard vertexBuffers.indices.contains(attribute.bufferIndex) else { return }
        let stride = vertexDescriptor.stride(ofBuffer: attribute.bufferIndex)
        vertexBuffers[attribute.bufferIndex].withUnsafeMutableBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            for (vertex, value) in values.enumerated() {
                let start = vertex * stride + attribute.offset
                guard start + attribute.format.byteCount <= bytes.count else { break }
                attribute.format.write(value, to: base + start)
            }
        }
    }

    /// Lays the vertex data out as `descriptor` says, in new buffers (`setVertexDescriptor:`). An attribute the old
    /// layout has by name is converted to its new format and place; any other starts at its initialization value.
    func relayout(to descriptor: VertexDescriptor) {
        let old = storedDescriptor
        var buffers: [any ModelMeshBuffer] = []
        for index in 0..<descriptor.bufferCount {
            buffers.append(allocator.makeBuffer(length: vertexCount * descriptor.stride(ofBuffer: index), type: .vertex))
        }
        var sources: [String: [SIMD4<Float>]] = [:]
        for attribute in descriptor.validAttributes {
            guard let source = old.attribute(named: attribute.name), source.format.isValid,
                  vertexBuffers.indices.contains(source.bufferIndex) else { continue }
            sources[attribute.name] = VertexAttributeData(buffer: vertexBuffers[source.bufferIndex], offset: source.offset,
                                                         stride: old.stride(ofBuffer: source.bufferIndex), format: source.format,
                                                         bufferSize: vertexBuffers[source.bufferIndex].length)
                .values(count: vertexCount, fill: attribute.initializationValue)
        }
        vertexBuffers = buffers
        storedDescriptor = descriptor
        for attribute in descriptor.validAttributes {
            write(sources[attribute.name] ?? Array(repeating: attribute.initializationValue, count: vertexCount), to: attribute)
        }
    }

    /// Replaces each texture coordinate's v with 1 - v (`flipTextureCoordinatesInAttributeNamed:`).
    public func flipTextureCoordinates(named name: String) {
        guard let attribute = vertexDescriptor.attribute(named: name), let values = attributeValues(named: name) else { return }
        write(values.map { SIMD4($0.x, 1 - $0.y, $0.z, $0.w) }, to: attribute)
    }

    // MARK: Unique vertices

    /// Gives every index its own vertex, in index order across the submeshes, which are renumbered from 0
    /// (`makeVerticesUniqueAndReturnError:`). The layout, index types and topology are kept.
    public func makeVerticesUnique() {
        let order = submeshes.flatMap(\.indices).map(Int.init)
        var buffers: [any ModelMeshBuffer] = []
        for (index, buffer) in vertexBuffers.enumerated() {
            let stride = vertexDescriptor.stride(ofBuffer: index)
            let source = buffer.bytes
            var bytes = [UInt8](repeating: 0, count: order.count * stride)
            for (vertex, original) in order.enumerated() where (original + 1) * stride <= source.count {
                for byte in 0..<stride { bytes[vertex * stride + byte] = source[original * stride + byte] }
            }
            buffers.append(allocator.makeBuffer(bytes: bytes, type: buffer.type))
        }
        vertexBuffers = buffers
        var next: UInt32 = 0
        for submesh in submeshes {
            let count = submesh.indexCount
            let indices = (0..<UInt32(count)).map { next + $0 }
            next += UInt32(count)
            let depth = submesh.indexType == .uInt8 && next > 256 || submesh.indexType == .uInt16 && next > 65536
                ? IndexBitDepth.uInt32 : submesh.indexType
            submesh.indexBuffer = allocator.makeBuffer(bytes: depth.bytes(indices), type: .index)
            submesh.indexType = depth
        }
        vertexCount = order.count
    }

    /// Turns quads and variable-topology submeshes into triangles, each polygon fanned from its first corner, with
    /// a topology of three-corner faces, as `addNormals` does in Model I/O.
    func triangulatePolygons() {
        for submesh in submeshes where submesh.geometryType == .quads || submesh.geometryType == .variableTopology {
            let triangles = submesh.triangleIndices ?? []
            submesh.indexBuffer = allocator.makeBuffer(bytes: submesh.indexType.bytes(triangles), type: .index)
            submesh.indexCount = triangles.count
            submesh.geometryType = .triangles
            let topology = ModelSubmeshTopology()
            topology.faceCount = triangles.count / 3
            topology.faceTopology = allocator.makeBuffer(bytes: Array(repeating: 3, count: topology.faceCount), type: .index)
            submesh.topology = topology
        }
    }

    // MARK: Faces

    /// Each submesh's polygons, as lists of indices; points and lines have none.
    var faces: [[Int]] {
        submeshes.flatMap { submesh -> [[Int]] in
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
    }

    // MARK: Normals

    /// Computes vertex normals into the attribute named `name`, adding a float3 attribute in a buffer of its own if
    /// there is none (`addNormalsWithAttributeNamed:creaseThreshold:`).
    ///
    /// As in Model I/O, the vertices are made unique first, one per index. Each corner's normal is the mean, not
    /// renormalized, of its own face's normal and the normals of the other faces with a corner at the same position
    /// that are within the crease threshold: their dot product with its face's normal exceeds it. So 1 keeps faces
    /// flat and 0 smooths across anything less than a right angle. A face whose normal is exactly zero gives each
    /// corner the normal its vertex last got, or zero.
    public func addNormals(named name: String, creaseThreshold: Float) {
        guard let positions = attributeValues(named: VertexAttributeName.position)?.map(\.xyz) else { return }
        let faces = faces
        let faceNormals = faces.map { face -> SIMD3<Float>? in
            guard face.count >= 3, face.allSatisfy({ $0 < positions.count }) else { return nil }
            let cross = (positions[face[1]] - positions[face[0]]).cross(positions[face[2]] - positions[face[0]])
            return cross == .zero ? nil : cross.normalized
        }
        let index = PositionIndex(positions)
        var facesAt: [Int: [Int]] = [:] // position class to faces
        for (faceIndex, face) in faces.enumerated() where faceNormals[faceIndex] != nil {
            for vertex in Set(face.compactMap { index.class(of: $0) }) { facesAt[vertex, default: []].append(faceIndex) }
        }
        var last: [Int: SIMD3<Float>] = [:]
        var corners: [SIMD3<Float>] = []
        for (faceIndex, face) in faces.enumerated() {
            for vertex in face {
                let normal: SIMD3<Float>
                if let own = faceNormals[faceIndex], let position = index.class(of: vertex) {
                    var sum = own, count: Float = 1
                    for other in facesAt[position] ?? [] where other != faceIndex {
                        let candidate = faceNormals[other]!
                        if own.dot(candidate) > creaseThreshold {
                            sum += candidate
                            count += 1
                        }
                    }
                    normal = sum / count
                } else {
                    normal = last[vertex] ?? .zero
                }
                last[vertex] = normal
                corners.append(normal)
            }
        }
        makeVerticesUnique()
        triangulatePolygons()
        let values = corners.map { SIMD4($0, 0) }
        if let attribute = vertexDescriptor.attribute(named: name), attribute.format.isValid {
            write(values + Array(repeating: .zero, count: max(vertexCount - values.count, 0)), to: attribute)
        } else {
            appendBuffer(for: VertexAttribute(name: name, format: .float3, offset: 0, bufferIndex: vertexBuffers.count),
                         values: values)
        }
    }

    // MARK: Tangents

    /// Each vertex's tangent and bitangent from the faces around it: as in Model I/O, the last face to touch a vertex
    /// sets it, rather than an average. A face's tangent and bitangent are the directions of increasing u and v; a
    /// zero tangent becomes (1, 0, 0). Vertices no face touches stay zero.
    func faceTangents(textureCoordinate name: String) -> (tangents: [SIMD3<Float>], bitangents: [SIMD3<Float>])? {
        guard let positions = attributeValues(named: VertexAttributeName.position)?.map(\.xyz),
              let coordinates = attributeValues(named: name) else { return nil }
        var tangents = Array(repeating: SIMD3<Float>.zero, count: vertexCount)
        var bitangents = tangents
        for face in faces where face.count >= 3 && face.allSatisfy({ $0 < min(positions.count, coordinates.count) }) {
            let (a, b, c) = (face[0], face[1], face[2])
            let edge1 = positions[b] - positions[a], edge2 = positions[c] - positions[a]
            let (du1, dv1) = (coordinates[b].x - coordinates[a].x, coordinates[b].y - coordinates[a].y)
            let (du2, dv2) = (coordinates[c].x - coordinates[a].x, coordinates[c].y - coordinates[a].y)
            let determinant = du1 * dv2 - du2 * dv1
            guard determinant != 0 else { continue }
            var tangent = ((edge1 * dv2 - edge2 * dv1) / determinant).normalized
            let bitangent = ((edge2 * du1 - edge1 * du2) / determinant).normalized
            if tangent == .zero { tangent = SIMD3(1, 0, 0) }
            for vertex in face {
                tangents[vertex] = tangent
                bitangents[vertex] = bitangent
            }
        }
        return (tangents, bitangents)
    }

    func store(_ values: [SIMD4<Float>], named name: String, format: VertexFormat) {
        if let attribute = vertexDescriptor.attribute(named: name), attribute.format.isValid {
            write(values, to: attribute)
        } else {
            appendBuffer(for: VertexAttribute(name: name, format: format, offset: 0, bufferIndex: vertexBuffers.count),
                         values: values)
        }
    }

    /// Adds float3 tangents and bitangents from the texture coordinates, each in a buffer of its own
    /// (`addTangentBasisForTextureCoordinateAttributeNamed:tangentAttributeNamed:bitangentAttributeNamed:`).
    public func addTangentBasis(textureCoordinateNamed textureCoordinate: String, tangentNamed tangent: String,
                                bitangentNamed bitangent: String) {
        guard let basis = faceTangents(textureCoordinate: textureCoordinate) else { return }
        store(basis.tangents.map { SIMD4($0, 0) }, named: tangent, format: .float3)
        store(basis.bitangents.map { SIMD4($0, 0) }, named: bitangent, format: .float3)
    }

    /// Adds float3 tangents made perpendicular to the normals
    /// (`addTangentBasisForTextureCoordinateAttributeNamed:normalAttributeNamed:tangentAttributeNamed:`).
    public func addTangentBasis(textureCoordinateNamed textureCoordinate: String, normalNamed normal: String,
                                tangentNamed tangent: String) {
        guard let basis = faceTangents(textureCoordinate: textureCoordinate),
              let normals = attributeValues(named: normal)?.map(\.xyz) else { return }
        store(Self.orthogonalized(basis.tangents, normals).map { SIMD4($0, 0) }, named: tangent, format: .float3)
    }

    /// Adds float4 tangents perpendicular to the normals, with the bitangent's handedness in w
    /// (`addOrthTanBasisForTextureCoordinateAttributeNamed:normalAttributeNamed:tangentAttributeNamed:`): 1 when
    /// normal × tangent points along the bitangent, else -1.
    public func addOrthogonalTangentBasis(textureCoordinateNamed textureCoordinate: String, normalNamed normal: String,
                                          tangentNamed tangent: String) {
        guard let basis = faceTangents(textureCoordinate: textureCoordinate),
              let normals = attributeValues(named: normal)?.map(\.xyz) else { return }
        let tangents = Self.orthogonalized(basis.tangents, normals)
        let values = tangents.indices.map { vertex -> SIMD4<Float> in
            let n = vertex < normals.count ? normals[vertex] : .zero
            // A vertex no face touches keeps a zero tangent, w included.
            guard tangents[vertex] != .zero else { return .zero }
            let handedness: Float = n.cross(tangents[vertex]).dot(basis.bitangents[vertex]) > 0 ? 1 : -1
            return SIMD4(tangents[vertex], handedness)
        }
        store(values, named: tangent, format: .float4)
    }

    /// Gram–Schmidt: each tangent less its part along the normal, renormalized.
    static func orthogonalized(_ tangents: [SIMD3<Float>], _ normals: [SIMD3<Float>]) -> [SIMD3<Float>] {
        tangents.indices.map { vertex in
            guard vertex < normals.count, tangents[vertex] != .zero else { return tangents[vertex] }
            let n = normals[vertex]
            return (tangents[vertex] - n * n.dot(tangents[vertex])).normalized
        }
    }
}

/// Groups vertex indices whose positions are equal within a small tolerance, as Model I/O matches positions when it
/// smooths normals: its generators' seams differ in the last bits.
struct PositionIndex {
    private var classes: [Int] = []

    init(_ positions: [SIMD3<Float>]) {
        let extent = positions.reduce(Float(1)) { max($0, abs($1.x), abs($1.y), abs($1.z)) }
        let tolerance = extent * 1e-5
        var cells: [SIMD3<Int32>: [Int]] = [:]
        classes = Array(repeating: -1, count: positions.count)
        for (vertex, position) in positions.enumerated() {
            let cell = SIMD3<Int32>((position / tolerance).rounded(.down))
            var found: Int?
            search: for dx: Int32 in -1...1 {
                for dy: Int32 in -1...1 {
                    for dz: Int32 in -1...1 {
                        for other in cells[cell &+ SIMD3(dx, dy, dz)] ?? [] {
                            let d = positions[other] - position
                            guard max(abs(d.x), abs(d.y), abs(d.z)) <= tolerance else { continue }
                            found = classes[other]
                            break search
                        }
                    }
                }
            }
            classes[vertex] = found ?? vertex
            cells[cell, default: []].append(vertex)
        }
    }

    /// The first vertex at the same position; nil for an index out of range.
    func `class`(of vertex: Int) -> Int? {
        classes.indices.contains(vertex) ? classes[vertex] : nil
    }
}
