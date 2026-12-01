import SceneCore

/// Vertex buffers, the descriptor saying where each attribute is in them, and submeshes of indices (`MDLMesh`).
open class ModelMesh: ModelObject {

    /// The bounds Model I/O reports for a mesh with no referenced vertices: min 0 and max -1 on every axis.
    public static let emptyBoundingBox = BoundingBox(min: .zero, max: SIMD3(repeating: -1))

    /// The number of vertices. As in Model I/O, setting it changes nothing else: the buffers keep their size.
    public var vertexCount: Int
    /// Where each attribute is. Setting it lays the data out anew, as Model I/O does: attributes with the same name
    /// are converted to their new formats and places, and new ones start at their initialization value.
    public var vertexDescriptor: VertexDescriptor {
        get { storedDescriptor }
        set { relayout(to: newValue) }
    }
    var storedDescriptor: VertexDescriptor
    public var vertexBuffers: [any ModelMeshBuffer]
    public var submeshes: [ModelSubmesh]
    /// Makes the mesh's new buffers.
    public let allocator: any ModelMeshBufferAllocator

    /// The extent of the positions the submeshes reference, computed when asked for, as in Model I/O.
    public var boundingBox: BoundingBox { computeBoundingBox() }

    /// No vertices, buffers, submeshes or descriptor slots, as `MDLMesh()` is.
    public init(allocator: (any ModelMeshBufferAllocator)? = nil) {
        vertexCount = 0
        storedDescriptor = .empty
        vertexBuffers = []
        submeshes = []
        self.allocator = allocator ?? ModelDataAllocator()
        super.init()
    }

    public init(vertexBuffers: [any ModelMeshBuffer], vertexCount: Int, descriptor: VertexDescriptor,
                submeshes: [ModelSubmesh], name: String = "") {
        self.vertexCount = vertexCount
        storedDescriptor = descriptor
        self.vertexBuffers = vertexBuffers
        self.submeshes = submeshes
        allocator = vertexBuffers.first?.allocator ?? ModelDataAllocator()
        super.init(name: name)
    }

    public convenience init(vertexBuffer: any ModelMeshBuffer, vertexCount: Int, descriptor: VertexDescriptor,
                            submeshes: [ModelSubmesh], name: String = "") {
        self.init(vertexBuffers: [vertexBuffer], vertexCount: vertexCount, descriptor: descriptor,
                  submeshes: submeshes, name: name)
    }

    /// The extent of the positions of the vertices any submesh references, whatever the vertex count, as far as the
    /// buffer holds them; `emptyBoundingBox` when there are none.
    public func computeBoundingBox() -> BoundingBox {
        guard let data = vertexAttributeData(named: VertexAttributeName.position) else { return Self.emptyBoundingBox }
        let referenced = submeshes.flatMap(\.indices)
        let count = Int(referenced.max() ?? 0) + 1
        let positions = data.values(count: count)
        var bounds = BoundsAccumulator()
        for index in referenced where Int(index) < positions.count {
            bounds.add(positions[Int(index)].xyz)
        }
        return bounds.box ?? Self.emptyBoundingBox
    }

    open override func geometryBounds(at time: Double) -> BoundingBox? { boundingBox }

    // MARK: Attribute data

    /// Where the attribute named `name` is, in its own buffer (`vertexAttributeDataForAttributeNamed:`).
    public func vertexAttributeData(named name: String) -> VertexAttributeData? {
        guard let attribute = vertexDescriptor.attribute(named: name), attribute.format.isValid,
              vertexBuffers.indices.contains(attribute.bufferIndex) else { return nil }
        let buffer = vertexBuffers[attribute.bufferIndex]
        return VertexAttributeData(buffer: buffer, offset: attribute.offset,
                                   stride: vertexDescriptor.stride(ofBuffer: attribute.bufferIndex),
                                   format: attribute.format, bufferSize: buffer.length)
    }

    /// The attribute's values in `format`, in a new buffer (`vertexAttributeDataForAttributeNamed:asFormat:`).
    ///
    /// This reproduces Model I/O: the stride is one value of `format`, but each vertex gets only as many components
    /// as both formats have, written one after another with no gap. So converting to a format with fewer
    /// components is exact, and to one with more, the values aren't at the stride.
    public func vertexAttributeData(named name: String, as format: VertexFormat) -> VertexAttributeData? {
        guard let source = vertexAttributeData(named: name) else { return nil }
        if format == source.format { return source }
        guard format.isValid, let elementType = format.elementType else { return nil }
        let stride = format.byteCount
        let buffer = allocator.makeBuffer(length: vertexCount * stride, type: .vertex)
        let values = source.values(count: vertexCount)
        buffer.withUnsafeMutableBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            if format.isPacked {
                for (vertex, value) in values.enumerated() { format.write(value, to: base + vertex * stride) }
                return
            }
            let shared = Swift.min(source.format.componentCount, format.componentCount)
            for (vertex, value) in values.enumerated() {
                for component in 0..<shared {
                    VertexFormat.write(elementType, value[component], base, vertex * shared + component)
                }
            }
        }
        return VertexAttributeData(buffer: buffer, offset: 0, stride: stride, format: format, bufferSize: buffer.length)
    }

    /// Every vertex's value of the attribute named `name`, as four floats.
    public func attributeValues(named name: String) -> [SIMD4<Float>]? {
        guard let attribute = vertexDescriptor.attribute(named: name) else { return nil }
        return vertexAttributeData(named: name)?.values(count: vertexCount, fill: attribute.initializationValue)
    }
}

/// One attribute's values in a buffer (`MDLVertexAttributeData`): the value for vertex `i` is at
/// `offset + i * stride`.
public struct VertexAttributeData {
    public let buffer: any ModelMeshBuffer
    /// The start of the first value, in bytes.
    public let offset: Int
    public let stride: Int
    public let format: VertexFormat
    /// The buffer's length, as Model I/O reports it.
    public let bufferSize: Int

    /// The first `count` values, as four floats, as many as the buffer holds.
    public func values(count: Int, fill: SIMD4<Float> = SIMD4(0, 0, 0, 1)) -> [SIMD4<Float>] {
        buffer.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress, format.isValid else { return [] }
            var result: [SIMD4<Float>] = []
            result.reserveCapacity(count)
            for vertex in 0..<count {
                let start = offset + vertex * stride
                guard start >= 0, start + format.byteCount <= bytes.count else { break }
                result.append(format.read(from: base + start, fill: fill))
            }
            return result
        }
    }
}
