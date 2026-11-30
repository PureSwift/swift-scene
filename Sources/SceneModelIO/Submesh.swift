/// How a submesh's indices make primitives (`MDLGeometryType`).
public enum GeometryType: Int, Hashable, Sendable {
    case points = 0
    case lines
    case triangles
    case triangleStrips
    case quads
    case variableTopology
}

/// The size of each index (`MDLIndexBitDepth`); the raw value is the bit count.
public enum IndexBitDepth: UInt, Hashable, Sendable {
    case invalid = 0
    case uInt8 = 8
    case uInt16 = 16
    case uInt32 = 32

    public var byteCount: Int { Int(rawValue) / 8 }

    /// Reads `count` indices from `bytes`, as many as it holds.
    func read(_ bytes: UnsafeRawBufferPointer, count: Int) -> [UInt32] {
        let available = byteCount > 0 ? Swift.min(count, bytes.count / byteCount) : 0
        guard available > 0, let base = bytes.baseAddress else { return [] }
        switch self {
        case .uInt8: return (0..<available).map { UInt32(base.load(fromByteOffset: $0, as: UInt8.self)) }
        case .uInt16: return (0..<available).map { UInt32(base.loadUnaligned(fromByteOffset: $0 * 2, as: UInt16.self)) }
        case .uInt32: return (0..<available).map { base.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self) }
        case .invalid: return []
        }
    }

    /// The indices as bytes of this depth, truncating any that don't fit.
    func bytes(_ indices: [UInt32]) -> [UInt8] {
        switch self {
        case .uInt8: indices.map { UInt8(truncatingIfNeeded: $0) }
        case .uInt16: indices.map { UInt16(truncatingIfNeeded: $0) }.withUnsafeBytes { Array($0) }
        case .uInt32: indices.withUnsafeBytes { Array($0) }
        case .invalid: []
        }
    }
}

/// The faces, creases and holes of a submesh with polygons (`MDLSubmeshTopology`).
public final class ModelSubmeshTopology {
    /// One byte per face: its corner count.
    public var faceTopology: (any ModelMeshBuffer)?
    public var faceCount: Int
    public var vertexCreaseIndices: (any ModelMeshBuffer)?
    public var vertexCreases: (any ModelMeshBuffer)?
    public var vertexCreaseCount: Int
    public var edgeCreaseIndices: (any ModelMeshBuffer)?
    public var edgeCreases: (any ModelMeshBuffer)?
    public var edgeCreaseCount: Int
    public var holes: (any ModelMeshBuffer)?
    public var holeCount: Int

    public init() {
        faceCount = 0
        vertexCreaseCount = 0
        edgeCreaseCount = 0
        holeCount = 0
    }

    /// One face per primitive of `submesh`, of the primitive's corner count. A submesh of variable topology keeps
    /// its own faces.
    public convenience init(submesh: ModelSubmesh) {
        self.init()
        let corners: [UInt8]
        let count = submesh.indexCount
        switch submesh.geometryType {
        case .points: corners = Array(repeating: 1, count: count)
        case .lines: corners = Array(repeating: 2, count: count / 2)
        case .triangles: corners = Array(repeating: 3, count: count / 3)
        case .triangleStrips: corners = Array(repeating: 3, count: Swift.max(count - 2, 0))
        case .quads: corners = Array(repeating: 4, count: count / 4)
        case .variableTopology: corners = submesh.topology?.faceCorners ?? []
        }
        faceCount = corners.count
        faceTopology = submesh.indexBuffer.allocator.makeBuffer(bytes: corners, type: .index)
    }

    /// The corner count of each face.
    public var faceCorners: [UInt8] {
        guard let faceTopology else { return [] }
        return Array(faceTopology.bytes.prefix(faceCount))
    }
}

/// A run of a mesh's indices, with its primitive type and material (`MDLSubmesh`).
///
/// A class, as in Model I/O: meshes share submeshes, and an app changes a submesh's material or name in place.
public final class ModelSubmesh {
    public var name: String
    public var indexBuffer: any ModelMeshBuffer
    public var indexCount: Int
    public var indexType: IndexBitDepth
    public var geometryType: GeometryType
    public var material: ModelMaterial?
    public var topology: ModelSubmeshTopology?

    public init(name: String = "", indexBuffer: any ModelMeshBuffer, indexCount: Int, indexType: IndexBitDepth,
                geometryType: GeometryType, material: ModelMaterial? = nil, topology: ModelSubmeshTopology? = nil) {
        self.name = name
        self.indexBuffer = indexBuffer
        self.indexCount = indexCount
        self.indexType = indexType
        self.geometryType = geometryType
        self.material = material
        self.topology = topology
    }

    /// A submesh of `indices`, in a new buffer from `allocator`.
    public convenience init(name: String = "", indices: [UInt32], indexType: IndexBitDepth = .uInt32,
                            geometryType: GeometryType, material: ModelMaterial? = nil,
                            allocator: any ModelMeshBufferAllocator = ModelDataAllocator()) {
        let buffer = allocator.makeBuffer(bytes: indexType.bytes(indices), type: .index)
        self.init(name: name, indexBuffer: buffer, indexCount: indices.count, indexType: indexType,
                  geometryType: geometryType, material: material)
    }

    /// `source`'s indices in `indexType` and as `geometryType` (`initWithMDLSubmesh:indexType:geometryType:`).
    ///
    /// Quads and triangle strips become triangles, quads fanned from their first corner. Model I/O converts nothing
    /// else: for any other change of geometry type the submesh has no indices. The name, material and topology are
    /// `source`'s.
    public convenience init(converting source: ModelSubmesh, indexType: IndexBitDepth, geometryType: GeometryType) {
        var indices = source.indices
        if geometryType != source.geometryType {
            switch (source.geometryType, geometryType) {
            case (.quads, .triangles): indices = Self.triangles(fromQuads: indices)
            case (.triangleStrips, .triangles): indices = Self.triangles(fromStrips: indices)
            default: indices = []
            }
        }
        let depth = indexType == .invalid ? .uInt32 : indexType
        let buffer = source.indexBuffer.allocator.makeBuffer(bytes: depth.bytes(indices), type: .index)
        self.init(name: source.name, indexBuffer: buffer, indexCount: indices.count, indexType: depth,
                  geometryType: geometryType, material: source.material, topology: source.topology)
    }

    /// The indices, as 32-bit values.
    public var indices: [UInt32] {
        indexBuffer.withUnsafeBytes { indexType.read($0, count: indexCount) }
    }

    /// The index buffer in another index type (`indexBufferAsIndexType:`): this one for the same type, else a new
    /// buffer from the same allocator.
    ///
    /// Model I/O sizes the new buffer at the index count times the bit depth, as if bits were bytes, and fills only
    /// the start of it; this does the same, so lengths match.
    public func indexBuffer(as type: IndexBitDepth) -> any ModelMeshBuffer {
        guard type != indexType, type != .invalid else { return indexBuffer }
        let buffer = indexBuffer.allocator.makeBuffer(length: indexCount * Int(type.rawValue), type: .index)
        buffer.fill(type.bytes(indices), offset: 0)
        return buffer
    }

    /// The indices as a triangle list, for bounds, normals and tangents; nil for points and lines.
    public var triangleIndices: [UInt32]? {
        switch geometryType {
        case .triangles: indices
        case .quads: Self.triangles(fromQuads: indices)
        case .triangleStrips: Self.triangles(fromStrips: indices)
        case .variableTopology: Self.triangles(fromFaces: indices, corners: topology?.faceCorners ?? [])
        case .points, .lines: nil
        }
    }

    static func triangles(fromQuads indices: [UInt32]) -> [UInt32] {
        var result: [UInt32] = []
        result.reserveCapacity(indices.count / 4 * 6)
        var index = 0
        while index + 3 < indices.count {
            let (a, b, c, d) = (indices[index], indices[index + 1], indices[index + 2], indices[index + 3])
            result += [a, b, c, a, c, d]
            index += 4
        }
        return result
    }

    /// Strips restart at the largest 32-bit index; degenerate triangles are dropped and odd ones flipped.
    static func triangles(fromStrips indices: [UInt32], restart: UInt32 = .max) -> [UInt32] {
        var result: [UInt32] = []
        var strip: [UInt32] = []
        func flush() {
            if strip.count >= 3 {
                for i in 0..<(strip.count - 2) {
                    let (a, b, c) = (strip[i], strip[i + 1], strip[i + 2])
                    if a == b || b == c || a == c { continue }
                    result += i % 2 == 0 ? [a, b, c] : [b, a, c]
                }
            }
            strip = []
        }
        for index in indices {
            if index == restart { flush() } else { strip.append(index) }
        }
        flush()
        return result
    }

    /// Faces of any corner count, fanned from their first corner.
    static func triangles(fromFaces indices: [UInt32], corners: [UInt8]) -> [UInt32] {
        var result: [UInt32] = []
        var start = 0
        for count in corners.map(Int.init) {
            guard start + count <= indices.count else { break }
            if count >= 3 {
                for corner in 1..<(count - 1) {
                    result += [indices[start], indices[start + corner], indices[start + corner + 1]]
                }
            }
            start += count
        }
        return result
    }
}
