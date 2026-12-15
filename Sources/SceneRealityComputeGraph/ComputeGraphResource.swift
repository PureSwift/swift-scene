// RealityKit's compute graphs: Apple's ComputeGraph framework simulates them, and SceneReality draws what they make. There's
// nothing here where there's no such framework.
#if canImport(ComputeGraph) && canImport(Metal)
public import ComputeGraph
public import Foundation
public import Metal
public import SceneReality

/// A graph and its pipelines, with what its nodes draw and read, as RealityKit's `ComputeGraphResource`.
@available(macOS 27.0, iOS 27.0, tvOS 27.0, macCatalyst 27.0, visionOS 27.0, *)
public final class ComputeGraphResource: @unchecked Sendable {

    /// Memory for one of a graph's buffers.
    public struct BufferInfo {
        let buffer: any MTLBuffer
        let bufferOffset: Int
        let elementCount: Int

        public init(buffer: any MTLBuffer, bufferOffset: Int = 0, elementCount: Int) {
            self.buffer = buffer
            self.bufferOffset = bufferOffset
            self.elementCount = elementCount
        }
    }

    /// What a graph's nodes draw with and read.
    public struct Dependencies {
        /// Each output's material.
        public var outputMaterials: [ComputeNodeGraph.NodeID: any SceneReality.Material] = [:]
        /// What an output of instances draws at each.
        public var outputModels: [ComputeNodeGraph.NodeID: ModelComponent] = [:]
        public var textures: [ComputeNodeGraph.Port.Address: TextureResource] = [:]
        public var buffers: [ComputeNodeGraph.Port.Address: BufferInfo] = [:]

        public init() {}
    }

    let graph: ComputeNodeGraph
    let pipelines: ComputeNodeGraph.Pipelines
    let dependencies: Dependencies

    @MainActor
    public init(graph: ComputeNodeGraph, pipelines: ComputeNodeGraph.Pipelines, dependencies: Dependencies) throws {
        self.graph = graph
        self.pipelines = pipelines
        self.dependencies = dependencies
    }

    /// Reads a graph kept as ComputeGraph keeps them, whose functions are in the framework's own library.
    @_disfavoredOverload
    public convenience init(contentsOf url: URL) async throws {
        try await self.init(contentsOf: url, bundle: nil)
    }

    /// Reads a graph, with a bundle's functions as well as the framework's.
    public convenience init(contentsOf url: URL, bundle: Bundle? = nil) async throws {
        let graph = try ComputeNodeGraph(data: Data(contentsOf: url))
        var descriptor = ComputeNodeGraph.PipelinesDescriptor(assembly: try ComputeNodeGraph.Assembly(graph))
        if let bundle, let library = ComputeNodeGraph.Library(bundle: bundle) { descriptor.setLibrary(library) }
        let pipelines = try await ComputeNodeGraph.Pipelines(descriptor: descriptor)
        try await self.init(graph: graph, pipelines: pipelines, dependencies: Dependencies())
    }
}
#endif
