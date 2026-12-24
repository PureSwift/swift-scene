#if canImport(ComputeGraph) && canImport(Metal)
import ComputeGraph
import Foundation
import Metal
import SceneCore
@testable import SceneReality
@testable import SceneRealityComputeGraph
import Testing

@available(macOS 27.0, iOS 27.0, tvOS 27.0, macCatalyst 27.0, visionOS 27.0, *)
private typealias Graph = ComputeNodeGraph

private func canRunGraphs() -> Bool {
    guard #available(macOS 27.0, iOS 27.0, tvOS 27.0, macCatalyst 27.0, visionOS 27.0, *) else { return false }
    return MTLCreateSystemDefaultDevice() != nil
}

/// Compute graphs, run by Apple's ComputeGraph framework and drawn here.
@MainActor
@Suite(.serialized, .enabled(if: canRunGraphs())) struct ComputeGraphTests {

    /// A system that moves and draws what's spawned in it: nodes 1 to 5 are its emitter, its start, itself, its output and what moves it on.
    @available(macOS 27.0, iOS 27.0, tvOS 27.0, macCatalyst 27.0, visionOS 27.0, *)
    private func component(_ topology: String = "quad", space: String = "local", materials: [Int: any SceneReality.Material] = [:],
                           settings: (inout Graph.Node) -> Void = { _ in }) throws -> ComputeGraphComponent {
        func node(_ stage: Graph.Stage) throws -> Graph.Node {
            Graph.Node(definition: try #require(Graph.Library.shared.definition(stage: stage) ?? Graph.NodeDefinition.stage(stage)))
        }
        var graph = Graph(), system = try node(.simulate), output = try node(.output)
        system.setInput("capacity", Int32(64))
        system.setInput("coordinateSpace", space)
        output.setInput("topology", topology)
        settings(&output)
        // A stage runs the nodes in it, one after another.
        system.kind = .sequence(nodes: [5])
        graph.nodes = [1: try node(.emission), 2: try node(.initialize), 3: system, 4: output]
        let integrate = try #require(Graph.Library.shared.definitions.first {
            if case .function(let name, _) = $0.kind { name == "simulate::integrate" } else { false }
        })
        graph.nodes[5] = Graph.Node(definition: integrate)
        for (a, from, b, port) in [(1, 0, 2, 0), (2, 0, 3, 10), (3, 0, 4, 11)] {
            try graph.addEdge(.init(source: .init(node: a, index: from), target: .init(node: b, index: port)))
        }
        var dependencies = ComputeGraphResource.Dependencies()
        dependencies.outputMaterials = materials
        return ComputeGraphComponent(resource: try ComputeGraphResource(graph: graph, pipelines: .init(graph), dependencies: dependencies))
    }

    @available(macOS 27.0, iOS 27.0, tvOS 27.0, macCatalyst 27.0, visionOS 27.0, *)
    private func run(_ component: ComputeGraphComponent, _ body: (Entity, (Int) -> Void) throws -> Void) rethrows {
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 10, height: 10), backend: HeadlessRenderBackend())
        let anchor = AnchorEntity(world: .zero), entity = Entity()
        entity.position = SIMD3(0.3, 0, 0)
        entity.components.set(component)
        anchor.addChild(entity)
        view.scene.addAnchor(anchor)
        var time = 0.0
        try body(entity) { count in
            for _ in 0..<count {
                _ = view.renderFrame(atTime: time)
                time += 1.0 / 60
            }
        }
    }

    /// The corners of the first element drawn, elements that aren't alive being drawn as points.
    private func corners(_ entity: Entity) -> [SIMD3<Float>] {
        guard let mesh = entity.children.first?.components[ModelComponent.self]?.mesh.mesh, !mesh.submeshes.isEmpty else { return [] }
        let positions = mesh.positions, count = positions.count / 64
        return stride(from: 0, to: positions.count, by: count).lazy.map { Array(positions[$0 ..< $0 + count]) }.first { $0[0] != $0[1] } ?? []
    }

    @Test("A component starts as RealityKit's does")
    func defaults() throws {
        guard #available(macOS 27.0, iOS 27.0, tvOS 27.0, macCatalyst 27.0, visionOS 27.0, *) else { return }
        var made = try component()
        #expect(made.state == .playing && made.randomSeed == nil && made.isOutputEnabled(4) && made.isOutputEnabled(9) && made.pipelines != nil)
        #expect(["element_t", "output_t", "free_list_t", "graph_system_state_t", "nope"].map(made.firstBufferIndex) == [2, 4, 3, 1, nil])
        #expect(made.findBufferIndex(port: .init(node: 3, index: 1)) == nil && made.uniformHandle(named: "nope") == nil)
        #expect(!made.setUniformValue(Float(1), named: "nope") && !made.setTexture(nil, port: .init(node: 4, index: 0)))
        made.pause()
        #expect(made.state == .paused)
        made.step()
        #expect(made.state == .stepping)
        made.setOutputEnabled(4, enabled: false)
        #expect(!made.isOutputEnabled(4))
        #expect(ComputeGraphComponent().resource == nil)
    }

    /// Measured in RealityKit's `RealityRenderer` on macOS 27, with a plane behind drawn after what's spawned.
    @Test("An output's own settings order it, fill it and have it write depth, as RealityKit's do")
    func outputSettings() throws {
        guard #available(macOS 27.0, iOS 27.0, tvOS 27.0, macCatalyst 27.0, visionOS 27.0, *) else { return }
        func child(_ change: (inout UnlitMaterial) -> Void = { _ in }, _ settings: (inout Graph.Node) -> Void = { _ in }) throws -> (material: UnlitMaterial, order: Int32?) {
            var material = UnlitMaterial(color: .red)
            change(&material)
            var made = try component(materials: [4: material], settings: settings), found: (UnlitMaterial, Int32?)?
            made.spawn(element: ElementSpawnParameters(position: .zero, size: SIMD2(1, 1), lifetime: 30))
            try run(made) { entity, step in
                step(3)
                let child = try #require(entity.children.first)
                found = (try #require(child.components[ModelComponent.self]?.materials.first as? UnlitMaterial), child.components[ModelSortGroupComponent.self]?.order)
            }
            return try #require(found)
        }
        let plain = try child()
        #expect(plain.material.triangleFillMode == .fill && plain.material.writesDepth && plain.order == nil)
        #expect(try child({ $0.triangleFillMode = .lines }).material.triangleFillMode == .fill, "an output that isn't a wireframe fills")
        #expect(try child({ _ in }) { $0.setInput("wireframe", true) }.material.triangleFillMode == .lines)
        #expect(try !child({ $0.writesDepth = false }).material.writesDepth)
        #expect(try child({ $0.writesDepth = false }) { $0.setInput("writesToDepth", true) }.material.writesDepth)
        #expect(try !child({ _ in }) { $0.setInput("writesToDepth", false) }.material.writesDepth)
        #expect(try child({ _ in }) { $0.setInput("renderOrder", Int32(5)) }.order == 5)
    }

    @Test("What's spawned is drawn by a child, turned to face and moved on", arguments: ["quad", "triangle", "octagon"])
    func spawning(topology: String) throws {
        guard #available(macOS 27.0, iOS 27.0, tvOS 27.0, macCatalyst 27.0, visionOS 27.0, *) else { return }
        var made = try component(topology)
        made.spawn(element: ElementSpawnParameters(position: SIMD3(1, 0, 0), velocity: SIMD3(0, 1, 0), size: SIMD2(0.5, 0.5), color: SIMD4(1, 0, 0, 1), lifetime: 30))
        run(made) { entity, update in
            update(3)
            let child = entity.children.first
            #expect(child?.name == "System 3 Output 4" && child?.components[ComputeGraphOutputComponent.self]?.outputID == 4)
            let first = corners(entity), count = ["quad": 4, "triangle": 3, "octagon": 8][topology]
            #expect(first.count == count)
            guard !first.isEmpty else { return }
            let box = BoundingBox(points: first)
            #expect(abs(box.center.x - 1) < 0.01 && abs(box.extents.x - 0.5) < 0.01)
            update(30)
            #expect(abs(BoundingBox(points: corners(entity)).center.y - box.center.y - 0.5) < 0.05, "half a second on at 1 m/s")
            #expect(entity.components[ComputeGraphComponent.self]?.orders.isEmpty == true, "it's spawned once")
            // Paused, it stays where it is until it's stepped or played.
            @MainActor func height() -> Float { BoundingBox(points: corners(entity)).center.y }
            let paused = height()
            entity.components[ComputeGraphComponent.self]?.pause()
            update(10)
            #expect(height() == paused)
            // Nor does it move as something else is spawned.
            entity.components[ComputeGraphComponent.self]?.spawn(element: ElementSpawnParameters(position: SIMD3(1.2, 9, 0), velocity: .zero, size: SIMD2(0.5, 0.5), color: SIMD4(1, 0, 0, 1), lifetime: 30))
            update(1)
            #expect(entity.components[ComputeGraphComponent.self]?.orders.isEmpty == true && abs(height() - paused) < 1e-5, "\(height()) \(paused)")
            entity.components[ComputeGraphComponent.self]?.play()
            update(10)
            #expect(height() > paused + 0.1)
            // Drawn to be seen from in front.
            let mesh = child!.components[ModelComponent.self]!.mesh.mesh
            let triangle = mesh.triangles(in: mesh.submeshes[0])[0], p = mesh.positions
            let a = p[Int(triangle.x)], b = p[Int(triangle.y)], c = p[Int(triangle.z)]
            #expect((b - a).cross(c - a).z > 0)
            #expect(entity.visualBounds(relativeTo: nil).extents == SIMD3(repeating: 4))

            let runtime = entity.components[ComputeGraphRuntimeComponent.self]
            #expect(runtime?.readOutput(.init(node: 3, index: 1))?.length == 4 && runtime?.readOutputs(4)?.count == 1 && runtime?.readOutputs(9) == nil)
            entity.components.remove(ComputeGraphComponent.self)
            update(1)
            #expect(entity.children.isEmpty && !entity.components.has(ComputeGraphRuntimeComponent.self))
        }
    }

    @Test("A paused graph stays, a step moves it once, and a disabled output isn't drawn")
    func pausing() throws {
        guard #available(macOS 27.0, iOS 27.0, tvOS 27.0, macCatalyst 27.0, visionOS 27.0, *) else { return }
        var made = try component()
        made.spawn(element: ElementSpawnParameters(position: SIMD3(1, 0, 0), velocity: SIMD3(0, 1, 0), size: SIMD2(0.5, 0.5), lifetime: 30))
        run(made) { entity, update in
            @MainActor func height() -> Float { BoundingBox(points: corners(entity)).center.y }
            update(2)
            entity.components[ComputeGraphComponent.self]?.pause()
            let before = height()
            update(5)
            #expect(height() == before)
            entity.components[ComputeGraphComponent.self]?.step()
            update(5)
            #expect(abs(height() - before - 1 / 60) < 0.002 && entity.components[ComputeGraphComponent.self]?.state == .paused)
            entity.components[ComputeGraphComponent.self]?.fastForward(stepCount: 10, stepDeltaTime: 0.1)
            update(1)
            #expect(abs(height() - before - 1) < 0.05)
            entity.components[ComputeGraphComponent.self]?.setOutputEnabled(4, enabled: false)
            update(1)
            #expect(entity.children.first?.isEnabled == false)
        }
    }

    @Test("A system in the world's space leaves what it makes where it was")
    func world() throws {
        guard #available(macOS 27.0, iOS 27.0, tvOS 27.0, macCatalyst 27.0, visionOS 27.0, *) else { return }
        var made = try component(space: "world")
        made.spawn(element: ElementSpawnParameters(position: SIMD3(1, 0, 0), size: SIMD2(0.5, 0.5), lifetime: 30))
        run(made) { entity, update in
            @MainActor func place() -> Float { (entity.children.first?.position(relativeTo: nil).x ?? 0) + BoundingBox(points: corners(entity)).center.x }
            update(3)
            #expect(abs(place() - 1) < 0.01)
            entity.position.x = -2
            update(1)
            #expect(abs(place() - 1) < 0.01)
        }
    }

    @Test("Instances draw a model at each, and a material can be given to an output")
    func instances() throws {
        guard #available(macOS 27.0, iOS 27.0, tvOS 27.0, macCatalyst 27.0, visionOS 27.0, *) else { return }
        var made = try component("instances")
        made.models[4] = ModelComponent(mesh: .generateBox(size: 0.1), materials: [UnlitMaterial(color: .red)])
        made.spawn(elements: [1, 2].map { ElementSpawnParameters(position: SIMD3($0, 0, 0), size: SIMD2(1, 1), lifetime: 30) })
        run(made) { entity, update in
            update(3)
            var places: [Float] = []
            entity.children.first?.components[MeshInstancesComponent.self]?[partIndex: 0]?.data.withTransforms { places = $0.map(\.columns.3.x) }
            #expect(places.sorted() == [1, 2])
        }
        run(try component(materials: [4: UnlitMaterial(color: .green)])) { entity, update in
            update(1)
            #expect((entity.children.first?.components[ModelComponent.self]?.materials.first as? UnlitMaterial)?.color.tint == .green)
        }
    }

    @Test("Shared uniforms are kept by type, and change for who takes them")
    func sharedUniforms() {
        guard #available(macOS 27.0, iOS 27.0, tvOS 27.0, macCatalyst 27.0, visionOS 27.0, *) else { return }
        let shared = ComputeGraphSharedUniforms(), entity = Entity()
        entity.position.x = 3
        #expect(shared.uniform(Float.self) == nil)
        shared.setUniform(Float(2))
        shared.setUniformTransform { (value: Float, entity: Entity) in value * MainActor.assumeIsolated { entity.position.x } }
        #expect(shared.uniform(Float.self) == 2)
        #expect(shared.value("Float", for: entity)?.withUnsafeBytes { $0.loadUnaligned(as: Float.self) } == 6)
        shared.setUniformTransform(type: Float.self) { (bytes: inout MutableRawSpan, _) in bytes.storeBytes(of: 9, toByteOffset: 0, as: Float.self) }
        #expect(shared.value("Float", for: entity)?.withUnsafeBytes { $0.loadUnaligned(as: Float.self) } == 9)
    }
}
#endif
