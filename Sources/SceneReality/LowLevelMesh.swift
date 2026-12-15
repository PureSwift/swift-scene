import Foundation
import SceneCore
#if canImport(Metal)
import Metal
#endif

// Meshes and instances' places kept in memory an app writes as it likes, as RealityKit's `LowLevelMesh` and
// `LowLevelInstanceData`. On Apple platforms a Metal command buffer can write them too; the mesh is then read back and
// drawn from once the commands complete.

/// A mesh whose vertices are laid out as an app chooses, as RealityKit's `LowLevelMesh`.
public class LowLevelMesh: @unchecked Sendable {

    public enum VertexSemantic: Hashable, Sendable {
        case unspecified
        case position, normal, tangent, bitangent, color
        case uv0, uv1, uv2, uv3, uv4, uv5, uv6, uv7
    }

    /// Where in a layout each vertex's value of a kind is.
    public struct Attribute: Hashable, Sendable {
        public var semantic: VertexSemantic
        public var format: MTLVertexFormat
        public var layoutIndex: Int
        public var offset: Int

        public init(semantic: VertexSemantic, format: MTLVertexFormat, layoutIndex: Int = 0, offset: Int) {
            self.semantic = semantic
            self.format = format
            self.layoutIndex = layoutIndex
            self.offset = offset
        }
    }

    /// Where in a buffer vertices are, and how far apart.
    public struct Layout: Hashable, Sendable {
        public var bufferIndex: Int
        public var bufferOffset: Int
        public var bufferStride: Int

        /// Whether a value is for each vertex, or one for all.
        public var stepFunction: MTLVertexStepFunction
        public var stepRate: Int

        public init(bufferIndex: Int, bufferOffset: Int = 0, bufferStride: Int) {
            self.init(bufferIndex: bufferIndex, bufferOffset: bufferOffset, bufferStride: bufferStride, stepFunction: .perVertex)
        }

        public init(bufferIndex: Int, bufferOffset: Int = 0, bufferStride: Int, stepFunction: MTLVertexStepFunction = .perVertex,
                    stepRate: Int = 1) {
            self.bufferIndex = bufferIndex
            self.bufferOffset = bufferOffset
            self.bufferStride = bufferStride
            self.stepFunction = stepFunction
            self.stepRate = stepRate
        }
    }

    /// How a mesh's memory is laid out, and how much of it there is.
    public struct Descriptor: Hashable, Sendable {
        public static let maxVertexBufferCount = 4

        public var vertexCapacity: Int
        public var vertexAttributes: [Attribute]
        public var vertexLayouts: [Layout]
        public var indexCapacity: Int
        public var indexType: MTLIndexType

        /// Whether the greatest index ends a strip and starts another.
        public var allowsPrimitiveRestart = false

        /// Kept: a mesh's own instances aren't read here. `MeshInstancesComponent` draws many of one.
        public var instanceCapacity: Int

        public init(vertexCapacity: Int = 0, vertexAttributes: [Attribute] = [Attribute](), vertexLayouts: [Layout] = [Layout](),
                    indexCapacity: Int = 0, indexType: MTLIndexType = .uint32) {
            self.init(vertexCapacity: vertexCapacity, vertexAttributes: vertexAttributes, vertexLayouts: vertexLayouts,
                      indexCapacity: indexCapacity, indexType: indexType, instanceCapacity: 0)
        }

        public init(vertexCapacity: Int = 0, vertexAttributes: [Attribute] = [Attribute](), vertexLayouts: [Layout] = [Layout](),
                    indexCapacity: Int = 0, indexType: MTLIndexType = .uint32, instanceCapacity: Int = 0) {
            self.vertexCapacity = vertexCapacity
            self.vertexAttributes = vertexAttributes
            self.vertexLayouts = vertexLayouts
            self.indexCapacity = indexCapacity
            self.indexType = indexType
            self.instanceCapacity = instanceCapacity
        }

        public var vertexBufferCount: Int {
            max((vertexLayouts.map(\.bufferIndex).max() ?? 0) + 1, 1)
        }
    }

    /// A run of indices drawn with one material.
    public struct Part: Hashable, Sendable {
        /// Where the run starts in the index buffer, in bytes.
        public var indexOffset: Int
        public var indexCount: Int
        public var topology: MTLPrimitiveType
        public var materialIndex: Int
        public var bounds: BoundingBox

        public init(indexOffset: Int = 0, indexCount: Int = 0, topology: MTLPrimitiveType = .triangle, materialIndex: Int = 0,
                    bounds: BoundingBox) {
            self.indexOffset = indexOffset
            self.indexCount = indexCount
            self.topology = topology
            self.materialIndex = materialIndex
            self.bounds = bounds
        }
    }

    public struct PartsCollection: MutableCollection, RandomAccessCollection, Hashable, Sendable {
        public typealias Element = Part
        public typealias Index = Int

        private var elements: [Part] = []

        init() {}

        public var count: Int { elements.count }
        public var startIndex: Int { 0 }
        public var endIndex: Int { elements.count }
        public func index(after i: Int) -> Int { i + 1 }

        public subscript(position: Index) -> Part {
            get { elements[position] }
            set { elements[position] = newValue }
        }

        public mutating func append(_ newElement: Element) { elements.append(newElement) }
        public mutating func append<S: Sequence>(contentsOf newElements: S) where S.Element == Part { elements += newElements }
        public mutating func removeAll() { elements = [] }
        public mutating func replaceAll<S: Sequence>(_ newElements: S) where S.Element == Part { elements = Array(newElements) }
    }

    public final let descriptor: Descriptor
    private let vertices: [SharedMemory]
    private let indices: SharedMemory
    private var partsRevision: UInt64 = 0

    public var parts = PartsCollection() {
        didSet { partsRevision &+= 1 }
    }

    public var vertexCapacity: Int { descriptor.vertexCapacity }
    public var indexCapacity: Int { descriptor.indexCapacity }

    /// A mesh of zeroes. Attributes must be in layouts the descriptor has, and layouts in its buffers.
    public init(descriptor: Descriptor) throws {
        func invalid(_ reason: String) -> RealityKitError { .invalidMesh("LowLevelMesh: \(reason)") }
        guard descriptor.indexCapacity > 0 else { throw invalid("an index capacity of \(descriptor.indexCapacity)") }
        guard descriptor.vertexCapacity >= 0 else { throw invalid("a vertex capacity of \(descriptor.vertexCapacity)") }
        guard descriptor.vertexBufferCount <= Descriptor.maxVertexBufferCount,
              descriptor.vertexLayouts.allSatisfy({ $0.bufferIndex >= 0 && $0.bufferOffset >= 0 && $0.bufferStride >= 0 }) else {
            throw invalid("layouts past \(Descriptor.maxVertexBufferCount) buffers")
        }
        for attribute in descriptor.vertexAttributes {
            guard descriptor.vertexLayouts.indices.contains(attribute.layoutIndex), attribute.offset >= 0 else {
                throw invalid("\(attribute.semantic) in no layout")
            }
            guard let format = VertexReader(attribute.format) else {
                throw invalid("\(attribute.semantic) in a format that isn't read")
            }
            let layout = descriptor.vertexLayouts[attribute.layoutIndex]
            guard layout.stepFunction == .constant || attribute.offset + format.size <= layout.bufferStride else {
                throw invalid("\(attribute.semantic) past its layout's stride")
            }
        }
        self.descriptor = descriptor
        vertices = (0..<descriptor.vertexBufferCount).map { index in
            SharedMemory(length: descriptor.vertexLayouts.filter { $0.bufferIndex == index }
                .map { $0.bufferOffset + $0.bufferStride * Swift.max(descriptor.vertexCapacity, 1) }.max() ?? 0)
        }
        indices = SharedMemory(length: descriptor.indexCapacity * (descriptor.indexType == .uint16 ? 2 : 4))
    }

    // MARK: Memory

    public func withUnsafeBytes(bufferIndex: Int, _ callback: (UnsafeRawBufferPointer) -> Void) {
        callback(vertices[bufferIndex].bytes)
    }

    public func withUnsafeMutableBytes(bufferIndex: Int, _ callback: (UnsafeMutableRawBufferPointer) -> Void) {
        vertices[bufferIndex].write(callback)
    }

    /// Writes a buffer anew: it starts as zeroes.
    public func replaceUnsafeMutableBytes(bufferIndex: Int, _ callback: (UnsafeMutableRawBufferPointer) -> Void) {
        vertices[bufferIndex].write(clearing: true, callback)
    }

    public func withUnsafeIndices(_ callback: (UnsafeRawBufferPointer) -> Void) {
        callback(indices.bytes)
    }

    public func withUnsafeMutableIndices(_ callback: (UnsafeMutableRawBufferPointer) -> Void) {
        indices.write(callback)
    }

    public func replaceUnsafeMutableIndices(_ callback: (UnsafeMutableRawBufferPointer) -> Void) {
        indices.write(clearing: true, callback)
    }

    #if canImport(Metal)
    public func read(bufferIndex index: Int, using commandBuffer: any MTLCommandBuffer) -> any MTLBuffer {
        vertices[index].read(using: commandBuffer)
    }

    public func readIndices(using commandBuffer: any MTLCommandBuffer) -> any MTLBuffer {
        indices.read(using: commandBuffer)
    }

    public func replace(bufferIndex index: Int, using commandBuffer: any MTLCommandBuffer) -> any MTLBuffer {
        vertices[index].replace(using: commandBuffer)
    }

    public func replaceIndices(using commandBuffer: any MTLCommandBuffer) -> any MTLBuffer {
        indices.replace(using: commandBuffer)
    }
    #endif

    // MARK: Drawing

    /// Goes up with each change.
    var revision: UInt64 {
        vertices.reduce(indices.revision &+ partsRevision) { $0 &+ $1.revision }
    }

    /// The mesh the backends draw, read from memory.
    func makeMesh() -> SceneCore.MeshBuffer {
        let count = descriptor.vertexCapacity
        var streams: [VertexStream] = []
        func read(_ semantic: VertexSemantic) -> [SIMD4<Float>]? {
            guard let attribute = descriptor.vertexAttributes.first(where: { $0.semantic == semantic }),
                  let reader = VertexReader(attribute.format) else { return nil }
            let layout = descriptor.vertexLayouts[attribute.layoutIndex], bytes = vertices[layout.bufferIndex].bytes
            let start = layout.bufferOffset + attribute.offset
            return (0..<count).map { reader.read(bytes, at: start + (layout.stepFunction == .constant ? 0 : $0 * layout.bufferStride)) }
        }
        streams.append(VertexStream(semantic: .position, vectors: read(.position)?.map(\.xyz) ?? Array(repeating: .zero, count: count)))
        let normals = read(.normal)?.map(\.xyz)
        if let normals { streams.append(VertexStream(semantic: .normal, vectors: normals)) }
        if let normals, let tangents = read(.tangent) {
            let across = read(.bitangent)
            streams.append(VertexStream(semantic: .tangent, vectors: tangents.enumerated().map { i, tangent in
                let side = across.map { normals[i].cross(tangent.xyz).dot($0[i].xyz) < 0 ? Float(-1) : 1 } ?? 1
                return SIMD4(tangent.xyz, side)
            }))
        }
        if let colors = read(.color) { streams.append(VertexStream(semantic: .color, vectors: colors)) }
        for (set, semantic) in [VertexSemantic.uv0, .uv1, .uv2, .uv3, .uv4, .uv5, .uv6, .uv7].enumerated() {
            guard let values = read(semantic) else { continue }
            streams.append(VertexStream(semantic: .textureCoordinate(set), vectors: values.map { SIMD2($0.x, 1 - $0.y) }))
        }

        let wide = descriptor.indexType != .uint16, size = wide ? 4 : 2
        var all: [Int] = []
        var submeshes: [Submesh] = []
        for part in parts where part.indexCount > 0 {
            let bytes = indices.bytes
            let values: [Int] = (0..<part.indexCount).compactMap { i in
                let offset = part.indexOffset + i * size
                guard offset >= 0, offset + size <= bytes.count else { return nil }
                return wide ? Int(bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
                    : Int(bytes.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
            }
            let start = all.count
            let primitive: PrimitiveType = switch part.topology {
            case .point: .points
            case .line: .lines
            case .lineStrip: .lineStrip
            case .triangleStrip: .triangles
            default: .triangles
            }
            if part.topology == .triangleStrip {
                for strip in values.split(separator: descriptor.allowsPrimitiveRestart ? (wide ? Int(UInt32.max) : Int(UInt16.max)) : -1) {
                    let strip = Array(strip)
                    for i in 0..<Swift.max(strip.count - 2, 0) {
                        all += i % 2 == 0 ? [strip[i], strip[i + 1], strip[i + 2]] : [strip[i], strip[i + 2], strip[i + 1]]
                    }
                }
            } else {
                all += values
            }
            submeshes.append(Submesh(primitive: primitive, range: start..<all.count, materialIndex: part.materialIndex))
        }
        // An index past the vertices draws the first, and nothing past the memory is read.
        let bounds = parts.map(\.bounds).reduce(BoundingBox.empty) { $0.union($1) }
        return SceneCore.MeshBuffer(vertexCount: count, streams: streams, indices: IndexBuffer(all.map { $0 < count ? $0 : 0 }),
                                    submeshes: submeshes, bounds: bounds)
    }
}

/// Reads vertices' values in a format as four numbers.
struct VertexReader {

    enum Scalar { case uint8, int8, uint16, int16, half, float }

    let scalar: Scalar
    let count: Int
    let isNormalized: Bool

    var size: Int {
        switch scalar {
        case .uint8, .int8: count
        case .uint16, .int16, .half: count * 2
        case .float: count * 4
        }
    }

    init?(_ format: MTLVertexFormat) {
        let (scalar, count, normalized): (Scalar, Int, Bool)
        switch format {
        case .uchar2: (scalar, count, normalized) = (.uint8, 2, false)
        case .uchar3: (scalar, count, normalized) = (.uint8, 3, false)
        case .uchar4: (scalar, count, normalized) = (.uint8, 4, false)
        case .char2: (scalar, count, normalized) = (.int8, 2, false)
        case .char3: (scalar, count, normalized) = (.int8, 3, false)
        case .char4: (scalar, count, normalized) = (.int8, 4, false)
        case .uchar2Normalized: (scalar, count, normalized) = (.uint8, 2, true)
        case .uchar3Normalized: (scalar, count, normalized) = (.uint8, 3, true)
        case .uchar4Normalized: (scalar, count, normalized) = (.uint8, 4, true)
        case .char2Normalized: (scalar, count, normalized) = (.int8, 2, true)
        case .char3Normalized: (scalar, count, normalized) = (.int8, 3, true)
        case .char4Normalized: (scalar, count, normalized) = (.int8, 4, true)
        case .ushort2: (scalar, count, normalized) = (.uint16, 2, false)
        case .ushort3: (scalar, count, normalized) = (.uint16, 3, false)
        case .ushort4: (scalar, count, normalized) = (.uint16, 4, false)
        case .short2: (scalar, count, normalized) = (.int16, 2, false)
        case .short3: (scalar, count, normalized) = (.int16, 3, false)
        case .short4: (scalar, count, normalized) = (.int16, 4, false)
        case .ushort2Normalized: (scalar, count, normalized) = (.uint16, 2, true)
        case .ushort3Normalized: (scalar, count, normalized) = (.uint16, 3, true)
        case .ushort4Normalized: (scalar, count, normalized) = (.uint16, 4, true)
        case .short2Normalized: (scalar, count, normalized) = (.int16, 2, true)
        case .short3Normalized: (scalar, count, normalized) = (.int16, 3, true)
        case .short4Normalized: (scalar, count, normalized) = (.int16, 4, true)
        case .half2: (scalar, count, normalized) = (.half, 2, false)
        case .half3: (scalar, count, normalized) = (.half, 3, false)
        case .half4: (scalar, count, normalized) = (.half, 4, false)
        case .float: (scalar, count, normalized) = (.float, 1, false)
        case .float2: (scalar, count, normalized) = (.float, 2, false)
        case .float3: (scalar, count, normalized) = (.float, 3, false)
        case .float4: (scalar, count, normalized) = (.float, 4, false)
        default: return nil
        }
        self.scalar = scalar
        self.count = count
        isNormalized = normalized
    }

    /// The value at an offset, 0, 0, 0, 1 where it has no more.
    func read(_ bytes: UnsafeRawBufferPointer, at offset: Int) -> SIMD4<Float> {
        var value = SIMD4<Float>(0, 0, 0, 1)
        guard offset + size <= bytes.count else { return value }
        for i in 0..<count {
            value[i] = switch scalar {
            case .uint8: Float(bytes[offset + i]) / (isNormalized ? 255 : 1)
            case .int8: isNormalized ? max(Float(Int8(bitPattern: bytes[offset + i])) / 127, -1) : Float(Int8(bitPattern: bytes[offset + i]))
            case .uint16: Float(bytes.loadUnaligned(fromByteOffset: offset + i * 2, as: UInt16.self)) / (isNormalized ? 65535 : 1)
            case .int16:
                isNormalized ? max(Float(bytes.loadUnaligned(fromByteOffset: offset + i * 2, as: Int16.self)) / 32767, -1)
                    : Float(bytes.loadUnaligned(fromByteOffset: offset + i * 2, as: Int16.self))
            case .half: Self.half(bytes.loadUnaligned(fromByteOffset: offset + i * 2, as: UInt16.self))
            case .float: bytes.loadUnaligned(fromByteOffset: offset + i * 4, as: Float.self)
            }
        }
        return value
    }

    /// A half-precision number: `Float16` isn't on every Mac.
    static func half(_ bits: UInt16) -> Float {
        let sign = UInt32(bits & 0x8000) << 16, exponent = UInt32(bits >> 10) & 0x1F, fraction = UInt32(bits & 0x3FF)
        switch exponent {
        case 0: return Float(sign: sign == 0 ? .plus : .minus, exponent: -24, significand: Float(fraction))
        case 31: return Float(bitPattern: sign | 0x7F80_0000 | fraction << 13)
        default: return Float(bitPattern: sign | (exponent + 112) << 23 | fraction << 13)
        }
    }
}

// MARK: - Instances

/// Places to draw a mesh at, as RealityKit's `LowLevelInstanceData`.
public final class LowLevelInstanceData: @unchecked Sendable {

    public let instanceCapacity: Int

    /// How many of them are used, up to the capacity.
    public var instanceCount: Int {
        didSet { instanceCount = min(max(instanceCount, 0), instanceCapacity) }
    }

    private let buffer: SharedMemory

    public convenience init(instanceCount: Int) throws {
        try self.init(instanceCount: instanceCount, instanceCapacity: instanceCount)
    }

    /// Places of nothing but zeroes, to be written.
    public init(instanceCount: Int, instanceCapacity: Int) throws {
        guard instanceCount >= 0, instanceCapacity >= instanceCount else {
            throw RealityKitError.invalidMesh("\(instanceCount) instances where \(instanceCapacity) fit")
        }
        self.instanceCapacity = instanceCapacity
        self.instanceCount = instanceCount
        buffer = SharedMemory(length: instanceCapacity * MemoryLayout<Matrix4x4>.stride)
    }

    public func withTransforms(_ callback: (UnsafeBufferPointer<Matrix4x4>) -> Void) {
        callback(UnsafeBufferPointer(rebasing: buffer.bytes.bindMemory(to: Matrix4x4.self)[..<instanceCount]))
    }

    public func withMutableTransforms(_ callback: (UnsafeMutableBufferPointer<Matrix4x4>) -> Void) {
        buffer.write { callback(UnsafeMutableBufferPointer(rebasing: $0.bindMemory(to: Matrix4x4.self)[..<instanceCount])) }
    }

    /// Writes them anew: they start as zeroes.
    public func replaceMutableTransforms(_ callback: (UnsafeMutableBufferPointer<Matrix4x4>) -> Void) {
        buffer.write(clearing: true) { callback(UnsafeMutableBufferPointer(rebasing: $0.bindMemory(to: Matrix4x4.self)[..<instanceCount])) }
    }

    #if canImport(Metal)
    public func read(using commandBuffer: any MTLCommandBuffer) -> any MTLBuffer {
        buffer.read(using: commandBuffer)
    }

    public func replace(using commandBuffer: any MTLCommandBuffer) -> any MTLBuffer {
        buffer.replace(using: commandBuffer)
    }
    #endif

    var transforms: [Matrix4x4] {
        var all: [Matrix4x4] = []
        withTransforms { all = Array($0) }
        return all
    }
}

/// Draws an entity's mesh many times over, as RealityKit's `MeshInstancesComponent`: each part that has instances at each
/// of them, in the entity's space, and those that don't once.
public struct MeshInstancesComponent: Component {

    public struct Part {
        public var data: LowLevelInstanceData

        /// What every instance of it fits in; worked out from them when nil.
        public var bounds: BoundingBox?

        public init(data: LowLevelInstanceData, bounds: BoundingBox? = nil) {
            self.data = data
            self.bounds = bounds
        }
    }

    private var parts: [Int: Part] = [:]

    public init() {}

    /// Every part of a mesh, or of one of its models, at the same places.
    public init(mesh: MeshResource, modelID: String? = nil, instances: LowLevelInstanceData, bounds: BoundingBox? = nil) throws {
        var first = 0, count = mesh.mesh.submeshes.count
        if let modelID {
            let models = mesh.contents.models
            guard let model = models.firstIndex(where: { $0.id == modelID }) else {
                throw RealityKitError.resourceNotFound(modelID)
            }
            first = models.prefix(model).reduce(0) { $0 + $1.parts.count }
            count = models[model].parts.count
        }
        for index in first..<first + count { parts[index] = Part(data: instances, bounds: bounds) }
    }

    /// The instances of a part: for a mesh of one model, the one `meshPartIndex` gives.
    public subscript(partIndex partIndex: Int) -> Part? {
        get { parts[partIndex] }
        set { parts[partIndex] = newValue }
    }

    /// What a mesh's bounds come to, with its parts' instances.
    func bounds(of mesh: BoundingBox) -> BoundingBox {
        guard !parts.isEmpty else { return mesh }
        return parts.values.reduce(BoundingBox.empty) { total, part in
            if let bounds = part.bounds { return total.union(bounds) }
            return part.data.transforms.reduce(total) { $0.union(mesh.transformed(by: $1)) }
        }
    }
}

// MARK: - Mesh resources of them

public extension MeshResource {

    /// A mesh resource that draws what a low-level mesh holds, as it changes.
    convenience init(from lowLevelMesh: LowLevelMesh) throws {
        self.init(mesh: lowLevelMesh.makeMesh())
        follow(lowLevelMesh)
    }

    /// Draws a low-level mesh from now on.
    func replace(with lowLevelMesh: LowLevelMesh) throws {
        replace(with: lowLevelMesh.makeMesh())
        follow(lowLevelMesh)
    }
}
