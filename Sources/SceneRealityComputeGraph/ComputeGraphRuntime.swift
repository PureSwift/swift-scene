#if canImport(ComputeGraph) && canImport(Metal)
public import ComputeGraph
import Foundation
public import Metal
@_spi(SceneRealityEngine) public import SceneReality
import SceneCore

/// A graph as it runs: there while its entity's in a scene.
@available(macOS 27.0, iOS 27.0, tvOS 27.0, macCatalyst 27.0, visionOS 27.0, *)
public struct ComputeGraphRuntimeComponent: TransientComponent {

    let run: ComputeGraphRun

    public var simulation: ComputeGraphSimulation { run.simulation }

    /// What's written for one of a node's outputs: an output node's vertices, or a system's own memory.
    public func readOutput(_ port: ComputeNodeGraph.Port.Address) -> (any MTLBuffer)? {
        run.index(of: port).flatMap { simulation.buffer(at: $0)?.0 }
    }

    public func readOutputs(_ node: ComputeNodeGraph.NodeID) -> [any MTLBuffer]? {
        let buffers = run.bindings.filter { $0.port.node == node }.compactMap { simulation.buffer(at: $0.index)?.0 }
        return buffers.isEmpty ? nil : buffers
    }
}

/// Runs every graph each update.
@available(macOS 27.0, iOS 27.0, tvOS 27.0, macCatalyst 27.0, visionOS 27.0, *)
struct ComputeGraphSystem: System {

    private nonisolated static let registered: Void = { MainActor.assumeIsolated { registerSystem() } }()

    nonisolated static func registerSystemOnce() {
        if Thread.isMainThread {
            _ = registered
        } else {
            Task { @MainActor in _ = registered }
        }
    }

    init(scene: Scene) {}

    func update(context: SceneUpdateContext) {
        for entity in Array(context.scene.performQuery(EntityQuery(where: .has(ComputeGraphRuntimeComponent.self)))) where !entity.components.has(ComputeGraphComponent.self) {
            entity.components[ComputeGraphRuntimeComponent.self]?.run.end()
            entity.components.remove(ComputeGraphRuntimeComponent.self)
        }
        for entity in Array(context.scene.performQuery(EntityQuery(where: .has(ComputeGraphComponent.self)))) where entity.isEnabledInHierarchy {
            update(entity, in: context.scene, by: Float(context.deltaTime))
        }
    }

    private func update(_ entity: Entity, in scene: Scene, by seconds: Float) {
        guard var component = entity.components[ComputeGraphComponent.self] else { return }
        guard let pipelines = component.pipelines, let graph = component.resource?.graph else {
            entity.components[ComputeGraphRuntimeComponent.self]?.run.end()
            entity.components.remove(ComputeGraphRuntimeComponent.self)
            return
        }
        let run: ComputeGraphRun
        if let known = entity.components[ComputeGraphRuntimeComponent.self]?.run, known.resource === component.resource {
            run = known
        } else {
            entity.components[ComputeGraphRuntimeComponent.self]?.run.end()
            guard let resource = component.resource, let made = ComputeGraphRun(entity, resource, graph, pipelines, seed: component.randomSeed) else { return }
            run = made
            entity.components.set(ComputeGraphRuntimeComponent(run: made))
        }
        run.advance(component, of: entity, in: scene, by: seconds)
        guard !component.orders.isEmpty || component.state == .stepping else { return }
        component.orders = []
        if component.state == .stepping { component.state = .paused }
        entity.components.set(component)
    }
}

/// One entity's simulation, and the children that draw it.
@available(macOS 27.0, iOS 27.0, tvOS 27.0, macCatalyst 27.0, visionOS 27.0, *)
@MainActor
final class ComputeGraphRun {

    @MainActor
    private final class Output {
        let node: ComputeNodeGraph.NodeID
        let topology: ComputeNodeGraph.Topology
        let capacity: Int
        /// How many vertices each element has.
        let corners: Int
        let vertices: any MTLBuffer
        let bounds: BoundingBox
        let child = Entity()
        /// Its node's settings: whether only its elements' edges are drawn, and whether they write depth, which without one
        /// is as its material has it.
        var isWireframe = false
        var writesDepth: Bool?
        var mesh: LowLevelMesh?
        var hasColors = false
        var instances: LowLevelInstanceData?

        init(_ node: ComputeNodeGraph.NodeID, _ topology: ComputeNodeGraph.Topology, _ capacity: Int, _ corners: Int, _ vertices: any MTLBuffer, _ bounds: BoundingBox) {
            self.node = node
            self.topology = topology
            self.capacity = capacity
            self.corners = corners
            self.vertices = vertices
            self.bounds = bounds
        }
    }

    let resource: ComputeGraphResource
    nonisolated(unsafe) let simulation: ComputeGraphSimulation
    /// The ports that memory's written for.
    nonisolated let bindings: [(port: ComputeNodeGraph.Port.Address, index: Int)]
    private let queue: any MTLCommandQueue
    private var outputs: [Output] = []
    /// A vertex: its position, normal, tangent, colour and two sets of texture coordinates.
    private static let stride = 64

    private static let queue = MTLCreateSystemDefaultDevice()?.makeCommandQueue()

    nonisolated func index(of port: ComputeNodeGraph.Port.Address) -> Int? { bindings.first { $0.port == port }?.index }

    init?(_ entity: Entity, _ resource: ComputeGraphResource, _ graph: ComputeNodeGraph, _ pipelines: ComputeNodeGraph.Pipelines, seed: UInt32?) {
        guard let queue = Self.queue else { return nil }
        self.queue = queue
        self.resource = resource
        let simulation = ComputeGraphSimulation(pipelines: pipelines, commandQueue: queue)
        self.simulation = simulation
        let bindings = pipelines.assembly.deviceBuffers.enumerated().compactMap { index, binding -> (port: ComputeNodeGraph.Port.Address, index: Int)? in
            guard case .output(let port) = binding.attachment else { return nil }
            return (port, index)
        }
        self.bindings = bindings
        if let seed {
            var next = seed
            simulation.resetRandomSeeds {
                next = next &* 1_664_525 &+ 1_013_904_223
                return next
            }
        }
        // A clone brings the first's children, which draw what it left.
        for child in Array(entity.children) where Self.isOutputName(child.name) { child.removeFromParent() }

        var orders: [Int32] = []
        for (id, node) in graph.nodes.sorted(by: { $0.key < $1.key }) {
            guard case .stage(let stage) = node.definition.kind, stage == .output, let slot = bindings.first(where: { $0.port.node == id && $0.port.index == 0 }),
                  let port = node.definition.inputs.firstIndex(where: { $0.name == "elements" }),
                  let source = Self.system(of: graph, feeding: .init(node: id, index: port)), let system = graph.nodes[source] else { continue }
            let topology = node.inputData(named: "topology").flatMap { ComputeNodeGraph.Topology(rawValue: String(decoding: $0, as: UTF8.self)) } ?? .quad
            let subdivisions = node.input(named: "subdivisions").map { (value: Int32) in Int(value) } ?? 6
            let corners = switch topology {
            case .point, .instances: 1
            case .triangle: 3
            case .quad: 4
            case .octagon: 8
            case .strip: (max(subdivisions, 1) + 1) * 2
            @unknown default: 4
            }
            let capacity = bindings.filter { $0.port.node == source }.compactMap { binding -> Int? in
                guard case .structure(let type) = pipelines.assembly.deviceBuffers[binding.index].type, type.typeName == "element_t", type.layout.stride > 0,
                      let elements = simulation.buffer(at: binding.index)?.0 else { return nil }
                return elements.length / type.layout.stride
            }.first ?? system.input(named: "capacity").map { (value: Int32) in Int(value) } ?? 1024
            guard capacity > 0, let vertices = queue.device.makeBuffer(length: capacity * corners * Self.stride + 64, options: .storageModeShared) else { continue }
            let low: SIMD3<Float> = system.input(named: "boundsMin") ?? SIMD3(repeating: -2), high: SIMD3<Float> = system.input(named: "boundsMax") ?? SIMD3(repeating: 2)
            let output = Output(id, topology, capacity, corners, vertices, BoundingBox(min: low, max: high))
            simulation.setBuffer(vertices, at: slot.index)
            output.isWireframe = node.input(named: "wireframe") ?? false
            output.writesDepth = node.input(named: "writesToDepth")
            output.child.name = "System \(source) Output \(id)"
            orders.append(node.input(named: "renderOrder") ?? 0)
            output.child.components.set(ComputeGraphOutputComponent(outputID: id))
            entity.addChild(output.child)
            outputs.append(output)
        }
        // One with an order puts all of them in a group.
        if orders.contains(where: { $0 != 0 }) {
            let group = ModelSortGroup()
            for (output, order) in zip(outputs, orders) { output.child.components.set(ModelSortGroupComponent(group: group, order: order)) }
        }
        for (port, texture) in resource.dependencies.textures {
            guard case .texture(let index) = pipelines.assembly.uniforms[port] else { continue }
            simulation.setTexture(Self.texture(of: texture, on: queue.device), at: index)
        }
        for (port, info) in resource.dependencies.buffers {
            guard let location = pipelines.assembly.uniforms[port] else { continue }
            simulation.setBuffer(info.buffer, bufferOffset: info.bufferOffset, elementCount: info.elementCount, at: location)
        }
    }

    private static func isOutputName(_ name: String) -> Bool {
        let words = name.split(separator: " ")
        return words.count == 4 && words[0] == "System" && words[2] == "Output" && Int(words[1]) != nil && Int(words[3]) != nil
    }

    /// The system whose elements reach a port, through any nodes between.
    private static func system(of graph: ComputeNodeGraph, feeding port: ComputeNodeGraph.Port.Address) -> ComputeNodeGraph.NodeID? {
        var target = port
        for _ in 0...graph.nodes.count {
            guard let source = graph.edges.first(where: { $0.target == target })?.source, let node = graph.nodes[source.node] else { return nil }
            if case .stage(let stage) = node.definition.kind, stage == .simulate { return source.node }
            guard let flow = node.definition.inputs.firstIndex(where: { $0.kind == .flow }) else { return nil }
            target = .init(node: source.node, index: flow)
        }
        return nil
    }

    private static func texture(of resource: TextureResource, on device: any MTLDevice) -> (any MTLTexture)? {
        let image = resource.image
        let format: (MTLPixelFormat, Int)? = switch image.format {
        case .rgba8: (.rgba8Unorm, 4)
        case .rgba32Float: (.rgba32Float, 16)
        default: nil
        }
        guard let format, image.width > 0, image.height > 0 else { return nil }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format.0, width: image.width, height: image.height, mipmapped: false)
        descriptor.usage = .shaderRead
        let texture = device.makeTexture(descriptor: descriptor)
        texture?.replace(region: MTLRegionMake2D(0, 0, image.width, image.height), mipmapLevel: 0, withBytes: image.pixels, bytesPerRow: image.bytesPerRow)
        return texture
    }

    func end() {
        outputs.forEach { $0.child.removeFromParent() }
        outputs = []
    }

    // MARK: Each update

    func advance(_ component: ComputeGraphComponent, of entity: Entity, in scene: Scene, by seconds: Float) {
        guard let pipelines = component.pipelines else { return }
        for (index, texture) in component.textures { simulation.setTexture(texture, at: index) }
        for (index, bound) in component.buffers {
            let location = pipelines.assembly.uniforms.values.first {
                if case .buffer(index, _) = $0 { true } else { false }
            }
            if let buffer = bound.buffer, let count = bound.count, let location {
                simulation.setBuffer(buffer, bufferOffset: bound.offset, elementCount: count, at: location)
            } else {
                simulation.setBuffer(bound.buffer, bufferOffset: bound.offset, at: index)
            }
        }
        simulation.simulationRate = component.simulationRate
        for output in outputs { simulation.setOutputEnabled(output.node, enabled: component.isOutputEnabled(output.node)) }
        for (name, binding) in pipelines.assembly.sharedUniforms {
            var place: Entity? = entity
            while let at = place {
                if let data = at.components[ComputeGraphSharedUniforms.self]?.value(name, for: entity) {
                    simulation.setUniformData(data, at: binding.location)
                    break
                }
                place = at.parent
            }
        }

        var spawned: [([ElementSpawnParameters], ComputeNodeGraph.NodeID?)] = []
        for order in component.orders {
            switch order {
            case .spawn(let elements, let system): spawned.append((elements, system))
            case .fastForward(let steps, let seconds): simulation.fastForward(stepCount: steps, stepDeltaTime: seconds)
            case .prewarm: simulation.fastForward()
            case .uniform(let data, let location): simulation.setUniformData(data, at: location)
            case .uniforms(let data):
                simulation.modifyUniforms { bytes in
                    _ = data.copyBytes(to: UnsafeMutableRawBufferPointer(rebasing: bytes.prefix(data.count)))
                }
            }
        }
        // Once, even where it starts paused, so that there's something to draw.
        guard component.state != .paused || !component.orders.isEmpty || outputs.contains(where: { $0.child.components.has(ModelComponent.self) == false }) else {
            draw(component)
            return
        }
        guard let commands = queue.makeCommandBuffer(), let encoder = commands.makeComputeCommandEncoder() else { return }
        for (elements, system) in spawned { simulation.spawn(elements: elements, in: system, using: encoder) }
        let placement = scene.activeCamera.map { Transform(matrix: $0.transformMatrix(relativeTo: nil)) } ?? scene.viewPlacement
        let viewpoint = entity.components[ComputeGraphViewpointComponent.self]
        let world = entity.transformMatrix(relativeTo: nil)
        var parameters = ComputeGraphSimulation.AdvanceParams(deltaTime: component.state == .paused ? 0 : seconds, commandBuffer: commands, computeEncoder: encoder)
        parameters.localToWorld = unsafeBitCast(world, to: type(of: parameters.localToWorld))
        parameters.worldToLocal = unsafeBitCast(world.inverted ?? .identity, to: type(of: parameters.worldToLocal))
        parameters.viewPosition = viewpoint?.viewPosition ?? placement?.translation
        parameters.viewDirection = viewpoint?.viewDirection ?? placement?.rotation.act(SIMD3(0, 0, -1))
        simulation.advance(parameters)
        encoder.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        outputs.forEach(read)
        draw(component)
    }

    /// Whether a material reads its mesh's colours: RealityKit's others don't.
    private static func readsColors(_ material: (any SceneReality.Material)?) -> Bool { material is ShaderGraphMaterial || material is CustomMaterial }

    /// A material as an output's settings change it: its edges are drawn as the output says, whatever the material does.
    private static func material(_ material: any SceneReality.Material, of output: Output) -> any SceneReality.Material {
        guard var changed = material as? any DrawingSettable else { return material }
        changed.triangleFillMode = output.isWireframe ? .lines : .fill
        if let writes = output.writesDepth { changed.writesDepth = writes }
        return changed
    }

    private func draw(_ component: ComputeGraphComponent) {
        for output in outputs {
            output.child.isEnabled = component.isOutputEnabled(output.node)
            let model = component.models[output.node] ?? resource.dependencies.outputModels[output.node]
            // The plain white of one without a material takes no settings, as in RealityKit.
            let material = (component.materials[output.node] ?? resource.dependencies.outputMaterials[output.node]).map { Self.material($0, of: output) }
            if output.topology == .instances {
                guard var model, let instances = output.instances, instances.instanceCount > 0 else {
                    output.child.components.remove(ModelComponent.self)
                    continue
                }
                if let material { model.materials = [material] }
                output.child.components.set(model)
                if let placed = try? MeshInstancesComponent(mesh: model.mesh, instances: instances, bounds: output.bounds) { output.child.components.set(placed) }
                continue
            }
            if output.mesh == nil || output.hasColors != Self.readsColors(material) {
                output.hasColors = Self.readsColors(material)
                output.mesh = makeMesh(output)
                read(output)
                guard let mesh = output.mesh, let resource = try? MeshResource(from: mesh) else { continue }
                output.child.components.set(ModelComponent(mesh: resource, materials: []))
            }
            output.child.components[ModelComponent.self]?.materials = [material ?? UnlitMaterial(color: .white)]
        }
    }

    private func makeMesh(_ output: Output) -> LowLevelMesh? {
        // Each element's triangles, counter-clockwise from in front.
        let triangles: [Int] = switch output.topology {
        case .point: [0]
        case .triangle: [0, 2, 1]
        case .octagon: (1..<7).flatMap { [0, $0 + 1, $0] }
        case .quad: [0, 2, 1, 1, 2, 3]
        default: Swift.stride(from: 0, to: output.corners - 2, by: 2).flatMap { [$0, $0 + 1, $0 + 2, $0 + 2, $0 + 1, $0 + 3] }
        }
        var attributes = [LowLevelMesh.Attribute(semantic: .position, format: .float3, offset: 0), .init(semantic: .normal, format: .half3, offset: 16),
                          .init(semantic: .uv0, format: .float2, offset: 40), .init(semantic: .uv1, format: .float2, offset: 48)]
        if output.hasColors { attributes.append(.init(semantic: .color, format: .half4, offset: 32)) }
        let count = output.capacity * triangles.count
        let descriptor = LowLevelMesh.Descriptor(vertexCapacity: output.capacity * output.corners, vertexAttributes: attributes,
                                                 vertexLayouts: [.init(bufferIndex: 0, bufferStride: Self.stride)], indexCapacity: count, indexType: .uint32)
        guard let mesh = try? LowLevelMesh(descriptor: descriptor) else { return nil }
        mesh.withUnsafeMutableIndices { bytes in
            let indices = bytes.bindMemory(to: UInt32.self)
            for element in 0 ..< output.capacity {
                for (at, corner) in triangles.enumerated() { indices[element * triangles.count + at] = UInt32(element * output.corners + corner) }
            }
        }
        mesh.parts.replaceAll([LowLevelMesh.Part(indexCount: count, topology: output.topology == .point ? .point : .triangle, bounds: output.bounds)])
        return mesh
    }

    /// Takes what was written to what's drawn. Elements that aren't alive are written as nothing, which draws nothing.
    private func read(_ output: Output) {
        let bytes = UnsafeRawBufferPointer(start: output.vertices.contents(), count: output.capacity * output.corners * Self.stride)
        if output.topology == .instances {
            let places = bytes.bindMemory(to: Matrix4x4.self).filter { $0.columns.3.w != 0 }
            if output.instances == nil { output.instances = try? LowLevelInstanceData(instanceCount: 0, instanceCapacity: output.capacity) }
            output.instances?.instanceCount = places.count
            output.instances?.replaceMutableTransforms { transforms in
                for (index, place) in places.enumerated() { transforms[index] = place }
            }
            return
        }
        guard let mesh = output.mesh else { return }
        mesh.withUnsafeMutableBytes(bufferIndex: 0) { $0.copyMemory(from: bytes) }
        guard output.topology == .point else { return }
        // Points have no size to lose, so only those alive, which have a colour, are kept.
        let alive = (0 ..< output.capacity).filter { bytes.loadUnaligned(fromByteOffset: $0 * Self.stride + 32, as: UInt64.self) != 0 }
        mesh.withUnsafeMutableIndices { indices in
            for (at, element) in alive.enumerated() { indices.storeBytes(of: UInt32(element), toByteOffset: at * 4, as: UInt32.self) }
        }
        mesh.parts.replaceAll([LowLevelMesh.Part(indexCount: alive.count, topology: .point, bounds: output.bounds)])
    }
}
#endif
