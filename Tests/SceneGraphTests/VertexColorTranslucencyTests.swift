import Testing
import SceneCore
import SceneGraph

@Suite struct VertexColorTranslucencyTests {

    private func triangle(alphas: [Float]?) -> MeshBuffer {
        var streams = [VertexStream(semantic: .position, vectors: [SIMD3<Float>(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 1, 0)])]
        if let alphas {
            streams.append(VertexStream(semantic: .color, vectors: alphas.map { SIMD4<Float>(1, 1, 1, $0) }))
        }
        return MeshBuffer(vertexCount: 3, streams: streams, submeshes: [Submesh(range: 0..<3, materialIndex: 0)])
    }

    @Test func vertexAlphaBelowOneIsTranslucent() {
        #expect(!Geometry(mesh: triangle(alphas: nil)).hasTranslucentVertexColors)
        #expect(!Geometry(mesh: triangle(alphas: [1, 1, 1])).hasTranslucentVertexColors)
        let geometry = Geometry(mesh: triangle(alphas: [1, 0.5, 1]))
        #expect(geometry.hasTranslucentVertexColors)
        // A new mesh is read again.
        geometry.source = .mesh(triangle(alphas: [1, 1, 1]))
        #expect(!geometry.hasTranslucentVertexColors)
    }
}
