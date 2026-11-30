/// Model I/O's attribute names (`MDLVertexAttributePosition` and so on).
public enum VertexAttributeName {
    public static let anisotropy = "anisotropy"
    public static let binormal = "binormal"
    public static let bitangent = "bitangent"
    public static let color = "color"
    public static let edgeCrease = "edgeCrease"
    public static let jointIndices = "jointIndices"
    public static let jointWeights = "jointWeights"
    public static let normal = "normal"
    public static let occlusionValue = "occlusionValue"
    public static let position = "position"
    public static let shadingBasisU = "shadingBasisU"
    public static let shadingBasisV = "shadingBasisV"
    public static let subdivisionStencil = "subdivisionStencil"
    public static let tangent = "tangent"
    public static let textureCoordinate = "textureCoordinate"
    public static let aoCoordinate = "aoCoord"
    public static let lightmapCoordinate = "lightmapCoord"
    public static let unknown = "unknown"
}

/// One attribute of a vertex: its name, format and where it is (`MDLVertexAttribute`).
public struct VertexAttribute: Hashable, Sendable {
    public var name: String
    public var format: VertexFormat
    /// Bytes from the start of a vertex in its buffer.
    public var offset: Int
    public var bufferIndex: Int
    /// The time the attribute's values are for.
    public var time: Double
    /// The value of components the format lacks, and of vertices added to the mesh.
    public var initializationValue: SIMD4<Float>

    /// An unused slot: no name and an invalid format.
    public init() {
        self.init(name: "", format: .invalid, offset: 0, bufferIndex: 0)
    }

    public init(name: String, format: VertexFormat, offset: Int, bufferIndex: Int) {
        self.name = name
        self.format = format
        self.offset = offset
        self.bufferIndex = bufferIndex
        time = 0
        initializationValue = SIMD4(0, 0, 0, 1)
    }
}

/// The stride of one vertex buffer (`MDLVertexBufferLayout`).
public struct VertexBufferLayout: Hashable, Sendable {
    public var stride: Int

    public init(stride: Int = 0) {
        self.stride = stride
    }
}

/// Where each of a mesh's vertex attributes is (`MDLVertexDescriptor`).
///
/// As in Model I/O, a new descriptor has `slotCount` unused attributes and layouts: setting `attributes[i]` fills a
/// slot, and removing an attribute empties its slot rather than shortening the list.
public struct VertexDescriptor: Hashable, Sendable {

    /// The attribute and layout slots a new descriptor has.
    public static let slotCount = 31

    public var attributes: [VertexAttribute]
    public var layouts: [VertexBufferLayout]

    /// `slotCount` unused attributes and layouts.
    public init() {
        attributes = Array(repeating: VertexAttribute(), count: Self.slotCount)
        layouts = Array(repeating: VertexBufferLayout(), count: Self.slotCount)
    }

    public init(attributes: [VertexAttribute], layouts: [VertexBufferLayout]) {
        self.attributes = attributes
        self.layouts = layouts
    }

    /// No slots at all, as an empty `MDLMesh` has.
    public static let empty = VertexDescriptor(attributes: [], layouts: [])

    /// Position, normal and texture coordinate interleaved in buffer 0, stride 32: what Model I/O's generators and
    /// OBJ loader produce.
    public static let positionNormalTextureCoordinate: VertexDescriptor = {
        var descriptor = VertexDescriptor()
        descriptor.attributes[0] = VertexAttribute(name: VertexAttributeName.position, format: .float3, offset: 0, bufferIndex: 0)
        descriptor.attributes[1] = VertexAttribute(name: VertexAttributeName.normal, format: .float3, offset: 12, bufferIndex: 0)
        descriptor.attributes[2] = VertexAttribute(name: VertexAttributeName.textureCoordinate, format: .float2, offset: 24,
                                                   bufferIndex: 0)
        descriptor.layouts[0] = VertexBufferLayout(stride: 32)
        return descriptor
    }()

    /// The first attribute with `name`, whatever its time.
    public func attribute(named name: String) -> VertexAttribute? {
        attributes.first { $0.name == name }
    }

    /// The attributes with a valid format.
    public var validAttributes: [VertexAttribute] {
        attributes.filter(\.format.isValid)
    }

    /// Replaces the attribute with the same name and time, or else fills the first unused slot, or else appends.
    public mutating func addOrReplaceAttribute(_ attribute: VertexAttribute) {
        if let index = attributes.firstIndex(where: { $0.name == attribute.name && $0.time == attribute.time })
            ?? attributes.firstIndex(where: { !$0.format.isValid }) {
            attributes[index] = attribute
        } else {
            attributes.append(attribute)
        }
    }

    /// Empties every slot holding an attribute named `name`.
    public mutating func removeAttribute(named name: String) {
        for index in attributes.indices where attributes[index].name == name {
            attributes[index] = VertexAttribute()
        }
    }

    /// Back to `slotCount` unused attributes and layouts.
    public mutating func reset() {
        self = VertexDescriptor()
    }

    /// Places each buffer's attributes one after another, in the order of the list.
    ///
    /// As in Model I/O, every slot gets an offset, unused ones included, and the normalized 8-bit formats take no
    /// space (see `VertexFormat.packedByteCount`).
    public mutating func setPackedOffsets() {
        var next: [Int: Int] = [:]
        for index in attributes.indices {
            let buffer = attributes[index].bufferIndex
            let offset = next[buffer, default: 0]
            attributes[index].offset = offset
            next[buffer] = offset + attributes[index].format.packedByteCount
        }
    }

    /// Sets each buffer's stride to the total size of its attributes, as Model I/O does, whatever their offsets.
    public mutating func setPackedStrides() {
        var sizes: [Int: Int] = [:]
        for attribute in attributes where attribute.format.isValid {
            sizes[attribute.bufferIndex, default: 0] += attribute.format.packedByteCount
        }
        for (buffer, size) in sizes where layouts.indices.contains(buffer) {
            layouts[buffer].stride = size
        }
    }

    /// The stride of `buffer`, 0 for a buffer without a layout.
    public func stride(ofBuffer buffer: Int) -> Int {
        layouts.indices.contains(buffer) ? layouts[buffer].stride : 0
    }

    /// The number of buffers the valid attributes use: one more than the highest index.
    public var bufferCount: Int {
        (validAttributes.map(\.bufferIndex).max() ?? -1) + 1
    }
}
