#if canImport(ComputeGraph) && canImport(Metal)
public import ComputeGraph
public import Foundation
public import Metal
public import SceneReality
public import SceneCore

/// Runs a compute graph and draws its outputs, each as a child of the entity's, as RealityKit's `ComputeGraphComponent`.
@available(macOS 27.0, iOS 27.0, tvOS 27.0, macCatalyst 27.0, visionOS 27.0, *)
public struct ComputeGraphComponent: Component {

    public enum SimulationState: Sendable {
        case playing
        case paused
        /// To go on by one update, and then pause.
        case stepping
    }

    /// Where a uniform's kept.
    public struct UniformHandle {
        let location: ComputeNodeGraph.Assembly.Location
    }

    struct BoundBuffer {
        var buffer: (any MTLBuffer)?
        var offset: Int
        var count: Int?
    }

    /// What's to be done once, when the simulation next runs.
    enum Order {
        case spawn([ElementSpawnParameters], ComputeNodeGraph.NodeID?)
        case fastForward(steps: Int, seconds: Float)
        case prewarm
        case uniforms(Data)
        case uniform(Data, ComputeNodeGraph.Assembly.Location)
    }

    public var resource: ComputeGraphResource? {
        didSet { if resource !== oldValue { pipelines = resource?.pipelines } }
    }
    public var pipelines: ComputeNodeGraph.Pipelines?
    public var state = SimulationState.playing
    /// What an output of instances draws at each, before its resource's.
    public var models: [ComputeNodeGraph.NodeID: ModelComponent] = [:]
    /// What an output's drawn with, before its resource's: white for neither.
    public var materials: [ComputeNodeGraph.NodeID: any SceneReality.Material] = [:]
    public var randomSeed: UInt32?
    public var simulationRate = ComputeGraphSimulation.SimulationRate.default

    var textures: [Int: (any MTLTexture)?] = [:]
    var buffers: [Int: BoundBuffer] = [:]
    var disabledOutputs: Set<ComputeNodeGraph.NodeID> = []
    var orders: [Order] = []

    public init() { ComputeGraphSystem.registerSystemOnce() }

    public init(resource: ComputeGraphResource) {
        self.init()
        self.resource = resource
        pipelines = resource.pipelines
    }

    // MARK: Inputs

    /// Sets the texture a node's input reads: false if it doesn't read one.
    @discardableResult
    public mutating func setTexture(_ texture: (any MTLTexture)?, port: ComputeNodeGraph.Port.Address) -> Bool {
        guard case .texture(let index) = pipelines?.assembly.uniforms[port] else { return false }
        setTexture(texture, at: index)
        return true
    }

    public mutating func setTexture(_ texture: (any MTLTexture)?, at index: Int) { textures[index] = .some(texture) }

    public mutating func setBuffer(_ buffer: (any MTLBuffer)?, bufferOffset: Int = 0, elementCount: Int? = nil, at index: Int) {
        buffers[index] = BoundBuffer(buffer: buffer, offset: bufferOffset, count: elementCount)
    }

    public func findBufferIndex(port: ComputeNodeGraph.Port.Address) -> Int? {
        switch pipelines?.assembly.uniforms[port] {
        case .buffer(let index, _), .deviceBuffer(let index, _), .constantBuffer(let index, _): index
        default: nil
        }
    }

    public func firstBufferIndex(type: String) -> Int? {
        pipelines?.assembly.deviceBuffers.firstIndex {
            guard case .structure(let definition) = $0.type else { return false }
            return definition.typeName == type
        }
    }

    public func uniformHandle(named name: String) -> UniformHandle? {
        pipelines?.assembly.namedUniforms[name].map { UniformHandle(location: $0.location) }
    }

    /// Replaces every uniform, as they're laid out together.
    public mutating func replaceUniforms(_ data: Data) { orders.append(.uniforms(data)) }

    public mutating func setUniformData(_ data: RawSpan, for handle: UniformHandle) {
        orders.append(.uniform(data.withUnsafeBytes { Data($0) }, handle.location))
    }

    public mutating func setUniformValue<V: BitwiseCopyable>(_ value: V, for handle: UniformHandle) {
        orders.append(.uniform(withUnsafeBytes(of: value) { Data($0) }, handle.location))
    }

    /// False if there's no uniform of that name.
    @discardableResult
    public mutating func setUniformValue<V: BitwiseCopyable>(_ value: V, named name: String) -> Bool {
        guard let handle = uniformHandle(named: name) else { return false }
        setUniformValue(value, for: handle)
        return true
    }

    // MARK: Running

    public mutating func setOutputEnabled(_ outputID: ComputeNodeGraph.NodeID, enabled: Bool) {
        if enabled { disabledOutputs.remove(outputID) } else { disabledOutputs.insert(outputID) }
    }

    public func isOutputEnabled(_ outputID: ComputeNodeGraph.NodeID) -> Bool { !disabledOutputs.contains(outputID) }

    public mutating func play() { state = .playing }
    public mutating func pause() { state = .paused }
    public mutating func step() { state = .stepping }

    /// Goes on at once by as long as the graph's systems say to warm up.
    public mutating func fastForward() { orders.append(.prewarm) }
    public mutating func fastForward(stepCount: Int, stepDeltaTime: Float) { orders.append(.fastForward(steps: stepCount, seconds: stepDeltaTime)) }

    /// Adds elements to one of the graph's systems, or to its first.
    public mutating func spawn(element: ElementSpawnParameters, in system: ComputeNodeGraph.NodeID? = nil) { spawn(elements: [element], in: system) }
    public mutating func spawn(elements: [ElementSpawnParameters], in system: ComputeNodeGraph.NodeID? = nil) { orders.append(.spawn(elements, system)) }
}

/// Marks the child that draws one of a graph's outputs.
@available(macOS 27.0, iOS 27.0, tvOS 27.0, macCatalyst 27.0, visionOS 27.0, *)
public struct ComputeGraphOutputComponent: TransientComponent {
    public let outputID: ComputeNodeGraph.NodeID
}

/// Where a graph's outputs turn to face and sort from, if not from the scene's camera.
@available(macOS 27.0, iOS 27.0, tvOS 27.0, macCatalyst 27.0, visionOS 27.0, *)
public struct ComputeGraphViewpointComponent: TransientComponent {
    public var viewDirection: SIMD3<Float>?
    public var viewPosition: SIMD3<Float>?

    public init() {}
}

/// Values for every graph on an entity and below it whose functions take them, each known by its type.
@available(macOS 27.0, iOS 27.0, tvOS 27.0, macCatalyst 27.0, visionOS 27.0, *)
public class ComputeGraphSharedUniforms: TransientComponent {

    private var values: [String: Data] = [:]
    private var transforms: [String: (inout Data, Entity) -> Void] = [:]

    public init() {}

    private func name<V>(_ type: V.Type) -> String { String(describing: type) }

    public func setUniform<V: BitwiseCopyable>(_ value: borrowing V) {
        let copy = copy value
        values[name(V.self)] = withUnsafeBytes(of: copy) { Data($0) }
    }

    public func uniform<V: BitwiseCopyable>(_ type: V.Type) -> V? {
        values[name(type)]?.withUnsafeBytes { $0.loadUnaligned(as: V.self) }
    }

    /// Changes the value for each entity that takes it.
    public func setUniformTransform<V: BitwiseCopyable>(_ transform: @escaping (V, Entity) -> V) {
        transforms[name(V.self)] = { data, entity in
            let value = transform(data.withUnsafeBytes { $0.loadUnaligned(as: V.self) }, entity)
            data = withUnsafeBytes(of: value) { Data($0) }
        }
    }

    public func setUniformTransform<V: BitwiseCopyable>(type: V.Type, transform: @escaping (inout MutableRawSpan, Entity) -> Void) {
        transforms[name(type)] = { data, entity in
            data.withUnsafeMutableBytes { bytes in
                var span = MutableRawSpan(_unsafeBytes: bytes)
                transform(&span, entity)
            }
        }
    }

    func value(_ name: String, for entity: Entity) -> Data? {
        guard var data = values[name] else { return nil }
        transforms[name]?(&data, entity)
        return data
    }
}
#endif
