#if canImport(Metal)
public import Metal
#endif
public import Foundation
import SceneCore

// Changes to a model's vertices each time it's drawn, as RealityKit's mesh deformers. Meshes are kept and deformed on the
// CPU here: what Metal commands write is read back before the frame's drawn.

/// Where a deformer's work is done.
public enum MeshDeformerExecutionMode: Codable, Hashable, Sendable {
    case gpu
    case cpu
}

/// Which of a vertex's values a deformer reads or writes.
public struct MeshDeformerVertexOptions: OptionSet, Codable, Hashable, Sendable {
    public typealias OptionStorage = UInt16
    public var rawValue: UInt16
    public init(rawValue: UInt16) { self.rawValue = rawValue }

    public static var positions: MeshDeformerVertexOptions { MeshDeformerVertexOptions(rawValue: 1 << 0) }
    public static var normals: MeshDeformerVertexOptions { MeshDeformerVertexOptions(rawValue: 1 << 1) }
    public static var tangents: MeshDeformerVertexOptions { MeshDeformerVertexOptions(rawValue: 1 << 2) }
    public static var bitangents: MeshDeformerVertexOptions { MeshDeformerVertexOptions(rawValue: 1 << 3) }
    public static var uvs: MeshDeformerVertexOptions { MeshDeformerVertexOptions(rawValue: 1 << 4) }
    public static var uv1s: MeshDeformerVertexOptions { MeshDeformerVertexOptions(rawValue: 1 << 5) }
    public static var uv2s: MeshDeformerVertexOptions { MeshDeformerVertexOptions(rawValue: 1 << 6) }
    public static var uv3s: MeshDeformerVertexOptions { MeshDeformerVertexOptions(rawValue: 1 << 7) }
    public static var uv4s: MeshDeformerVertexOptions { MeshDeformerVertexOptions(rawValue: 1 << 8) }
    public static var uv5s: MeshDeformerVertexOptions { MeshDeformerVertexOptions(rawValue: 1 << 9) }
    public static var uv6s: MeshDeformerVertexOptions { MeshDeformerVertexOptions(rawValue: 1 << 10) }
    public static var uv7s: MeshDeformerVertexOptions { MeshDeformerVertexOptions(rawValue: 1 << 11) }
    public static var tangentFrame: MeshDeformerVertexOptions { [.normals, .tangents, .bitangents] }
    public static var all: MeshDeformerVertexOptions { MeshDeformerVertexOptions(rawValue: 0xfff) }
}

/// When a deformer runs, and on what.
public struct MeshDeformerOptions: Codable, Equatable, Sendable {

    public enum Cadence: Codable, Hashable, Sendable {
        /// When the mesh, the entity's poses or weights, or its deformers have changed.
        case onDemand
        case everyFrame
    }

    public let cadence: Cadence
    public let inputSpec: MeshDeformerVertexOptions
    public let outputSpec: MeshDeformerVertexOptions

    public init() { self.init(cadence: .onDemand, inputSpec: .positions, outputSpec: .positions) }

    public init(cadence: Cadence, inputSpec: MeshDeformerVertexOptions, outputSpec: MeshDeformerVertexOptions) {
        self.cadence = cadence
        self.inputSpec = inputSpec
        self.outputSpec = outputSpec
    }
}

/// The vertices a deformer reads, and where it writes them.
public struct MeshDeformParameter<InputBuffer, OutputBuffer> {

    /// A part's vertices. Values its options don't ask for are nil. What's to be written starts as zeroes.
    public struct VertexBuffers<Buffer> {

        public struct Data {
            public let buffer: Buffer
            public let format: MTLVertexFormat
            public let offset: Int
            public let stride: Int
        }

        public let positions: Data?
        public let normals: Data?
        public let tangents: Data?
        public let bitangents: Data?
        public let uvs: Data?
        public let uv1s: Data?
        public let uv2s: Data?
        public let uv3s: Data?
        public let uv4s: Data?
        public let uv5s: Data?
        public let uv6s: Data?
        public let uv7s: Data?
        public let count: Int

        init(count: Int, _ data: [MeshDeformerVertexOptions: Data]) {
            self.count = count
            positions = data[.positions]
            normals = data[.normals]
            tangents = data[.tangents]
            bitangents = data[.bitangents]
            uvs = data[.uvs]
            uv1s = data[.uv1s]
            uv2s = data[.uv2s]
            uv3s = data[.uv3s]
            uv4s = data[.uv4s]
            uv5s = data[.uv5s]
            uv6s = data[.uv6s]
            uv7s = data[.uv7s]
        }

        /// What's here, in the options' order.
        var all: [Data?] { [positions, normals, tangents, bitangents, uvs, uv1s, uv2s, uv3s, uv4s, uv5s, uv6s, uv7s] }
    }

    public var inputBuffers: VertexBuffers<InputBuffer>
    public var outputBuffers: VertexBuffers<OutputBuffer>
}

public typealias MeshDeformCPUBufferInput = UnsafeBufferPointer<UInt8>
public typealias MeshDeformCPUBufferOutput = UnsafeMutableBufferPointer<UInt8>
public typealias MeshDeformParameterCPU = MeshDeformParameter<MeshDeformCPUBufferInput, MeshDeformCPUBufferOutput>
public typealias MeshDeformParametersCPU = [MeshDeformParameterCPU]
#if canImport(Metal)
public typealias MeshDeformGPUBufferInput = MTLBuffer
public typealias MeshDeformGPUBufferOutput = MTLBuffer
public typealias MeshDeformParameterGPU = MeshDeformParameter<any MTLBuffer, any MTLBuffer>
public typealias MeshDeformParametersGPU = [MeshDeformParameterGPU]
#endif

/// Changes a model's vertices, as RealityKit's `MeshDeformer`.
public protocol MeshDeformer: Codable, Equatable, Sendable {
    static var mode: MeshDeformerExecutionMode { get }
    /// What it's called where it's kept in a file.
    static var type: String { get }
    #if canImport(Metal)
    func deform(parameter: MeshDeformParameterGPU, encoder: any MTLComputeCommandEncoder)
    #endif
    func deform(parameter: MeshDeformParameterCPU)
    func isDeformerEqual(other: any MeshDeformer) -> Bool
    var mode: MeshDeformerExecutionMode { get }
    var options: MeshDeformerOptions { get }
    var type: String { get }
}

extension MeshDeformer {
    public static var mode: MeshDeformerExecutionMode { .gpu }
    public var mode: MeshDeformerExecutionMode { Self.mode }
    public var options: MeshDeformerOptions { MeshDeformerOptions() }
    public var type: String { Self.type }
    public func deform(parameter: MeshDeformParameterCPU) {}
}

/// Some of a mesh's parts.
public struct MeshScope: Codable, Hashable, Sendable, CustomStringConvertible {

    private enum Kind: String, Codable {
        case all
        case model
        case instance
    }

    private var type: Kind
    private var name: String?
    private var part: String?

    private init(_ type: Kind, _ name: String? = nil, _ part: String? = nil) {
        self.type = type
        self.name = name
        self.part = part
    }

    public static var all: MeshScope { MeshScope(.all) }
    /// A model's parts, or one of them, wherever it's drawn.
    public static func model(name: String, part: String? = nil) -> MeshScope { MeshScope(.model, name, part) }
    /// The parts of one of a model's instances, or one of them.
    public static func instance(name: String, part: String? = nil) -> MeshScope { MeshScope(.instance, name, part) }

    public var isAll: Bool { type == .all }
    public var isModel: Bool { type == .model }
    public var isInstance: Bool { type == .instance }

    public var description: String {
        guard let name else { return "all" }
        return "\(type.rawValue): \(name), " + (part.map { (type == .model ? "parts: " : "part: ") + $0 } ?? "all parts")
    }

    func contains(_ range: MeshPartRange) -> Bool {
        switch type {
        case .all: true
        case .model: range.model == name && (part ?? range.part) == range.part
        case .instance: range.instance == name && (part ?? range.part) == range.part
        }
    }
}

/// Deformers, in turn, for some of a mesh's parts.
public struct MeshDeformationStack: Codable, Equatable, Sendable {

    public var deformers: [any MeshDeformer]
    public var targets: [MeshScope]

    public init() { self.init(deformers: [], targets: []) }

    public init(deformers: [any MeshDeformer], targets: [MeshScope]) {
        self.deformers = deformers
        self.targets = targets
    }

    public static func == (lhs: MeshDeformationStack, rhs: MeshDeformationStack) -> Bool {
        lhs.targets == rhs.targets && lhs.deformers.count == rhs.deformers.count
            && zip(lhs.deformers, rhs.deformers).allSatisfy { $0.isDeformerEqual(other: $1) }
    }

    private enum Keys: CodingKey {
        case deformers
        case targets
    }

    private struct Kept: Codable {
        let deformer: any MeshDeformer

        init(_ deformer: any MeshDeformer) { self.deformer = deformer }

        enum Keys: CodingKey {
            case type
            case deformer
        }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: Keys.self), type = try values.decode(String.self, forKey: .type)
            guard let known = MeshDeformerTypes.named(type) else {
                throw RealityKitError.unreadable("No decode function registered for mesh deformer \(type)")
            }
            func read<D: MeshDeformer>(_ type: D.Type) throws -> any MeshDeformer { try values.decode(type, forKey: .deformer) }
            deformer = try read(known)
        }

        func encode(to encoder: any Encoder) throws {
            var values = encoder.container(keyedBy: Keys.self)
            try values.encode(deformer.type, forKey: .type)
            func write<D: MeshDeformer>(_ deformer: D) throws { try values.encode(deformer, forKey: .deformer) }
            try write(deformer)
        }
    }

    /// Reads RealityKit's own deformers, and those that have been given to an entity.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Keys.self)
        self.init(deformers: try values.decode([Kept].self, forKey: .deformers).map(\.deformer), targets: try values.decode([MeshScope].self, forKey: .targets))
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: Keys.self)
        try values.encode(deformers.map(Kept.init), forKey: .deformers)
        try values.encode(targets, forKey: .targets)
    }
}

/// The types of deformer there are, by name.
private enum MeshDeformerTypes {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var types: [String: any MeshDeformer.Type] = [
        SkinningDeformer.type: SkinningDeformer.self, BlendShapeDeformer.type: BlendShapeDeformer.self,
        RenormalizingDeformer.type: RenormalizingDeformer.self, SubdivisionSurfaceDeformer.type: SubdivisionSurfaceDeformer.self,
        BoundingBoxCalculator.type: BoundingBoxCalculator.self
    ]

    static func named(_ name: String) -> (any MeshDeformer.Type)? { lock.withLock { types[name] } }
    static func add(_ type: any MeshDeformer.Type) { lock.withLock { types[type.type] = type } }
}

/// An entity's deformers, as RealityKit's `MeshDeformerComponent`. With one, its poses and weights reach its mesh only by a
/// `SkinningDeformer` and a `BlendShapeDeformer`. Its bounds stay its mesh's.
public struct MeshDeformerComponent: Component, Sendable {

    /// Each part's deformed by each of these that's for it, in turn.
    public var deformations: [MeshDeformationStack] {
        didSet { Self.register(deformations) }
    }

    public init(from deformations: [MeshDeformationStack]) throws {
        self.deformations = deformations
        Self.register(deformations)
    }

    private static func register(_ deformations: [MeshDeformationStack]) {
        for deformer in deformations.flatMap(\.deformers) { MeshDeformerTypes.add(Swift.type(of: deformer)) }
    }

    var runsEveryFrame: Bool { deformations.contains { $0.deformers.contains { $0.options.cadence == .everyFrame } } }
}

// MARK: - RealityKit's own

/// Moves vertices with the joints they're bound to, as the entity's `SkeletalPosesComponent` has them.
public struct SkinningDeformer: MeshDeformer, Equatable {

    /// Whether normals and tangents turn too.
    public var skinsTangentFrame: Bool

    public init(skinsTangentFrame: Bool = false) {
        self.skinsTangentFrame = skinsTangentFrame
    }

    public static var type: String { "SkinningDeformer" }
    public func isDeformerEqual(other: any MeshDeformer) -> Bool { (other as? Self) == self }

    #if canImport(Metal)
    /// Copies the vertices as they are: what it does to them is done where the entity's drawn.
    public func deform(parameter: MeshDeformParameterGPU, encoder: any MTLComputeCommandEncoder) { parameter.copy(using: encoder) }
    #endif
}

/// Moves vertices by the mesh's blend shapes, as much as the entity's `BlendShapeWeightsComponent` says.
public struct BlendShapeDeformer: MeshDeformer, Equatable {
    public init() {}
    public static var type: String { "BlendShapeDeformer" }
    public func isDeformerEqual(other: any MeshDeformer) -> Bool { (other as? Self) == self }

    #if canImport(Metal)
    /// Copies the vertices as they are: what it does to them is done where the entity's drawn.
    public func deform(parameter: MeshDeformParameterGPU, encoder: any MTLComputeCommandEncoder) { parameter.copy(using: encoder) }
    #endif
}

/// Works normals out again from where earlier deformers have left the vertices.
public struct RenormalizingDeformer: MeshDeformer, Equatable {
    public init() {}
    public static var type: String { "RenormalizingDeformer" }
    public func isDeformerEqual(other: any MeshDeformer) -> Bool { (other as? Self) == self }

    #if canImport(Metal)
    /// Copies the vertices as they are: what it does to them is done where the entity's drawn.
    public func deform(parameter: MeshDeformParameterGPU, encoder: any MTLComputeCommandEncoder) { parameter.copy(using: encoder) }
    #endif
}

/// Smooths a subdivision surface. Meshes here are triangles, which this leaves as they are, as RealityKit does.
public struct SubdivisionSurfaceDeformer: MeshDeformer, Equatable {
    public init() {}
    public static var type: String { "SubdivisionSurfaceDeformer" }
    public func isDeformerEqual(other: any MeshDeformer) -> Bool { (other as? Self) == self }

    #if canImport(Metal)
    /// Copies the vertices as they are: what it does to them is done where the entity's drawn.
    public func deform(parameter: MeshDeformParameterGPU, encoder: any MTLComputeCommandEncoder) { parameter.copy(using: encoder) }
    #endif
}

/// Finds how far deformed vertices reach, for culling: nothing's left out of a frame here, so it has nothing to change.
public struct BoundingBoxCalculator: MeshDeformer, Equatable {
    public init() {}
    public static var type: String { "BoundingBoxCalculator" }
    public func isDeformerEqual(other: any MeshDeformer) -> Bool { (other as? Self) == self }

    #if canImport(Metal)
    /// Copies the vertices as they are: what it does to them is done where the entity's drawn.
    public func deform(parameter: MeshDeformParameterGPU, encoder: any MTLComputeCommandEncoder) { parameter.copy(using: encoder) }
    #endif
}

// MARK: - Running them

#if canImport(Metal)
extension MeshDeformParameter where InputBuffer == any MTLBuffer, OutputBuffer == any MTLBuffer {

    func copy(using encoder: any MTLComputeCommandEncoder) {
        guard let pipeline = MeshDeformerCopy.pipeline(on: encoder.device) else { return }
        encoder.setComputePipelineState(pipeline)
        for (source, target) in zip(inputBuffers.all, outputBuffers.all) {
            guard let source, let target, inputBuffers.count > 0 else { continue }
            encoder.setBuffer(source.buffer, offset: source.offset, index: 0)
            encoder.setBuffer(target.buffer, offset: target.offset, index: 1)
            var layout = SIMD3(UInt32(source.stride / 4), UInt32(target.stride / 4), source.format == .float2 ? UInt32(2) : 3)
            encoder.setBytes(&layout, length: 16, index: 2)
            encoder.dispatchThreadgroups(MTLSize(width: inputBuffers.count, height: 1, depth: 1),
                                         threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1))
        }
    }
}

private enum MeshDeformerCopy {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var pipelines: [ObjectIdentifier: any MTLComputePipelineState] = [:]

    static func pipeline(on device: any MTLDevice) -> (any MTLComputePipelineState)? {
        lock.withLock {
            if let known = pipelines[ObjectIdentifier(device)] { return known }
            let source = """
            #include <metal_stdlib>
            using namespace metal;
            kernel void copyVertices(device const float *from [[buffer(0)]], device float *to [[buffer(1)]], constant uint3 &layout [[buffer(2)]],
                                     uint index [[thread_position_in_grid]]) {
                for (uint i = 0; i < layout.z; i++) to[index * layout.y + i] = from[index * layout.x + i];
            }
            """
            guard let library = try? device.makeLibrary(source: source, options: nil), let function = library.makeFunction(name: "copyVertices"),
                  let made = try? device.makeComputePipelineState(function: function) else { return nil }
            pipelines[ObjectIdentifier(device)] = made
            return made
        }
    }
}
#endif

/// A part's vertices as deformers have them: packed, in its own space, with RealityKit's texture coordinates.
private struct DeformedVertices {
    private(set) var values: [MeshDeformerVertexOptions: [Float]] = [:]
    let range: MeshPartRange

    static let attributes: [(option: MeshDeformerVertexOptions, size: Int)] = (0..<12).map { (MeshDeformerVertexOptions(rawValue: 1 << $0), $0 < 4 ? 3 : 2) }

    init(_ mesh: SceneCore.MeshBuffer, _ range: MeshPartRange) {
        self.range = range
        let back = range.transform.inverted ?? .identity, isPlaced = range.transform != .identity
        func vectors(_ stream: VertexStream?, _ convert: (SIMD4<Float>) -> [Float]) -> [Float]? {
            guard let stream else { return nil }
            let size = stream.componentCount
            return range.vertices.flatMap { vertex in
                var value = SIMD4<Float>(0, 0, 0, 1)
                for i in 0 ..< min(size, 4) { value[i] = stream.data[vertex * size + i] }
                return convert(value)
            }
        }
        func list(_ v: SIMD3<Float>) -> [Float] { [v.x, v.y, v.z] }
        // Normals go back as they came: by the inverse of the matrix that turned them.
        let normalBack = range.transform.transpose
        values[.positions] = vectors(mesh.streams.first { $0.semantic == .position }) { list(isPlaced ? back.transformPoint($0.xyz) : $0.xyz) }
        let normals = mesh.stream(.normal), tangents = mesh.stream(.tangent)
        values[.normals] = vectors(normals) { list(isPlaced ? normalBack.transformDirection($0.xyz).normalizedOrZero : $0.xyz) }
        values[.tangents] = vectors(tangents) { list(isPlaced ? back.transformDirection($0.xyz).normalizedOrZero : $0.xyz) }
        if let own = values[.normals], let along = values[.tangents], let tangents {
            values[.bitangents] = range.vertices.indices.flatMap { vertex -> [Float] in
                let i = (vertex - range.vertices.lowerBound) * 3
                let side = tangents.data[vertex * tangents.componentCount + 3]
                return list(SIMD3(own[i], own[i + 1], own[i + 2]).cross(SIMD3(along[i], along[i + 1], along[i + 2])) * side)
            }
        }
        for set in 0..<8 {
            values[MeshDeformerVertexOptions(rawValue: 16 << set)] = vectors(mesh.stream(.textureCoordinate(set))) { [$0.x, 1 - $0.y] }
        }
    }

    /// Runs a deformer over them: what it writes takes their place.
    mutating func run(_ deformer: any MeshDeformer) {
        let options = deformer.options, count = range.vertices.count
        let inputs = Self.attributes.filter { options.inputSpec.contains($0.option) && values[$0.option] != nil }
        let outputs = Self.attributes.filter { options.outputSpec.contains($0.option) && values[$0.option] != nil }
        guard count > 0, !outputs.isEmpty else { return }
        func format(_ size: Int) -> MTLVertexFormat { size == 3 ? .float3 : .float2 }
        if deformer.mode == .cpu {
            typealias P = MeshDeformParameterCPU
            var held: [UnsafeMutableBufferPointer<UInt8>] = []
            defer { held.forEach { $0.deallocate() } }
            func buffer(_ size: Int, _ floats: [Float]?) -> UnsafeMutableBufferPointer<UInt8> {
                let raw = UnsafeMutableRawBufferPointer.allocate(byteCount: count * size * 4, alignment: 16)
                raw.initializeMemory(as: UInt8.self, repeating: 0)
                floats?.withUnsafeBytes { raw.copyMemory(from: $0) }
                let bytes = raw.assumingMemoryBound(to: UInt8.self)
                held.append(bytes)
                return bytes
            }
            let reads = inputs.map { ($0.option, P.VertexBuffers<MeshDeformCPUBufferInput>.Data(
                buffer: UnsafeBufferPointer(buffer($0.size, values[$0.option])), format: format($0.size), offset: 0, stride: $0.size * 4)) }
            let writes = outputs.map { ($0.option, P.VertexBuffers<MeshDeformCPUBufferOutput>.Data(
                buffer: buffer($0.size, nil), format: format($0.size), offset: 0, stride: $0.size * 4)) }
            deformer.deform(parameter: P(inputBuffers: .init(count: count, Dictionary(uniqueKeysWithValues: reads)),
                                         outputBuffers: .init(count: count, Dictionary(uniqueKeysWithValues: writes))))
            for (option, data) in writes { values[option] = Array(UnsafeRawBufferPointer(data.buffer).bindMemory(to: Float.self)) }
            return
        }
        #if canImport(Metal)
        typealias P = MeshDeformParameterGPU
        guard let device = MetalDevice.shared, let commands = MetalDevice.queue?.makeCommandBuffer(), let encoder = commands.makeComputeCommandEncoder() else { return }
        func buffer(_ size: Int, _ floats: [Float]?) -> (any MTLBuffer)? {
            floats.map { device.makeBuffer(bytes: $0, length: count * size * 4, options: .storageModeShared) }
                ?? device.makeBuffer(length: count * size * 4, options: .storageModeShared)
        }
        var reads: [MeshDeformerVertexOptions: P.VertexBuffers<any MTLBuffer>.Data] = [:], writes = reads
        for (option, size) in inputs { reads[option] = buffer(size, values[option]).map { .init(buffer: $0, format: format(size), offset: 0, stride: size * 4) } }
        for (option, size) in outputs { writes[option] = buffer(size, nil).map { .init(buffer: $0, format: format(size), offset: 0, stride: size * 4) } }
        deformer.deform(parameter: P(inputBuffers: .init(count: count, reads), outputBuffers: .init(count: count, writes)), encoder: encoder)
        encoder.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        guard commands.status == .completed else { return }
        for (option, data) in writes {
            let floats = data.buffer.contents().assumingMemoryBound(to: Float.self)
            values[option] = Array(UnsafeBufferPointer(start: floats, count: count * data.stride / 4))
        }
        #endif
    }

    /// Puts them back in the mesh's streams.
    func write(_ streams: inout [VertexStream]) {
        let isPlaced = range.transform != .identity, turned = range.transform.normalMatrix
        func at(_ list: [Float], _ i: Int) -> SIMD3<Float> { SIMD3(list[i * 3], list[i * 3 + 1], list[i * 3 + 2]) }
        for index in streams.indices {
            let size = streams[index].componentCount, semantic = streams[index].semantic
            var data = streams[index].data
            func put(_ value: [Float], _ vertex: Int) {
                for i in 0 ..< min(size, value.count) { data[(range.vertices.lowerBound + vertex) * size + i] = value[i] }
            }
            for vertex in 0 ..< range.vertices.count {
                switch semantic {
                case .position:
                    guard let list = values[.positions] else { continue }
                    let point = at(list, vertex), placed = isPlaced ? range.transform.transformPoint(point) : point
                    put([placed.x, placed.y, placed.z], vertex)
                case .normal:
                    guard let list = values[.normals] else { continue }
                    let normal = at(list, vertex), placed = isPlaced ? turned.transformDirection(normal).normalizedOrZero : normal
                    put([placed.x, placed.y, placed.z], vertex)
                case .tangent:
                    guard let list = values[.tangents], let normals = values[.normals], let across = values[.bitangents] else { continue }
                    let along = at(list, vertex), placed = isPlaced ? range.transform.transformDirection(along).normalizedOrZero : along
                    put([placed.x, placed.y, placed.z, at(normals, vertex).cross(along).dot(at(across, vertex)) < 0 ? -1 : 1], vertex)
                case .textureCoordinate(let set):
                    guard let list = values[MeshDeformerVertexOptions(rawValue: 16 << set)] else { continue }
                    put([list[vertex * 2], 1 - list[vertex * 2 + 1]], vertex)
                default:
                    continue
                }
            }
            streams[index] = VertexStream(semantic: semantic, componentCount: size, data: data)
        }
    }
}

extension MeshDeformerComponent {

    /// A mesh as its deformers leave it.
    func deform(_ resource: MeshResource, weights: BlendShapeWeightsSet?, poses: SkeletalPoseSet?) -> SceneCore.MeshBuffer {
        let rest = resource.mesh, deformation = resource.deformation
        var mesh = rest
        for stack in deformations {
            let ranges = resource.partRanges.filter { range in stack.targets.contains { $0.contains(range) } }
            guard !ranges.isEmpty else { continue }
            let bases = Set(ranges.map(\.vertices.lowerBound))
            for deformer in stack.deformers {
                switch deformer {
                case let skinning as SkinningDeformer:
                    if let poses, let deformation {
                        mesh = deformation.deform(mesh, weights: nil, poses: poses, only: bases, turningNormals: skinning.skinsTangentFrame)
                    }
                case is BlendShapeDeformer:
                    if let weights, let deformation { mesh = deformation.deform(mesh, weights: weights, poses: nil, only: bases) }
                case is RenormalizingDeformer:
                    renormalize(&mesh, ranges)
                case is SubdivisionSurfaceDeformer, is BoundingBoxCalculator:
                    break
                default:
                    var streams = mesh.streams
                    for range in ranges {
                        var vertices = DeformedVertices(mesh, range)
                        vertices.run(deformer)
                        vertices.write(&streams)
                    }
                    mesh = mesh.replacing(streams)
                }
            }
        }
        return mesh
    }

    private func renormalize(_ mesh: inout SceneCore.MeshBuffer, _ ranges: [MeshPartRange]) {
        let positions = mesh.positions
        let triangles = mesh.submeshes.flatMap { mesh.triangles(in: $0) }.map { SIMD3(Int($0.x), Int($0.y), Int($0.z)) }
        let normals = MeshDescriptor.smoothNormals(positions, triangles)
        guard let index = mesh.streams.firstIndex(where: { $0.semantic == .normal }) else { return }
        var streams = mesh.streams, data = streams[index].data
        for range in ranges {
            for vertex in range.vertices {
                for i in 0..<3 { data[vertex * streams[index].componentCount + i] = normals[vertex][i] }
            }
        }
        streams[index] = VertexStream(semantic: .normal, componentCount: streams[index].componentCount, data: data)
        mesh = mesh.replacing(streams)
    }
}

private extension SceneCore.MeshBuffer {
    func replacing(_ streams: [VertexStream]) -> SceneCore.MeshBuffer {
        SceneCore.MeshBuffer(vertexCount: vertexCount, streams: streams, indices: indices, submeshes: submeshes, bounds: bounds)
    }
}
