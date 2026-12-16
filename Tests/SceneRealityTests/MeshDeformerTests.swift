import Foundation
#if canImport(Metal)
import Metal
#endif
import SceneCore
@testable import SceneReality
import Testing

/// What a test's deformers were given.
private final class Seen: @unchecked Sendable {
    var runs: [(count: Int, stride: Int, coordinates: [Float]?, hasNormals: Bool, output: [Float])] = []
    static let shared = Seen()
}

/// Doubles x on the CPU, and turns coordinates about.
private struct Stretch: MeshDeformer {
    static var mode: MeshDeformerExecutionMode { .cpu }
    static var type: String { "Stretch" }
    var by: Float = 2
    var cadence = MeshDeformerOptions.Cadence.onDemand
    var readsCoordinates = false

    var options: MeshDeformerOptions {
        let spec: MeshDeformerVertexOptions = readsCoordinates ? [.positions, .uvs] : .positions
        return MeshDeformerOptions(cadence: cadence, inputSpec: spec, outputSpec: spec)
    }

    #if canImport(Metal)
    func deform(parameter: MeshDeformParameterGPU, encoder: any MTLComputeCommandEncoder) { Issue.record("it's for the CPU") }
    #endif

    func deform(parameter: MeshDeformParameterCPU) {
        func floats(_ bytes: UnsafeRawBufferPointer) -> [Float] { Array(bytes.bindMemory(to: Float.self)) }
        guard let input = parameter.inputBuffers.positions, let output = parameter.outputBuffers.positions else { return }
        let points = floats(UnsafeRawBufferPointer(input.buffer))
        let target = UnsafeMutableRawBufferPointer(output.buffer).bindMemory(to: Float.self)
        let coordinates = parameter.inputBuffers.uvs.map { floats(UnsafeRawBufferPointer($0.buffer)) }
        Seen.shared.runs.append((parameter.inputBuffers.count, input.stride, coordinates, parameter.inputBuffers.normals != nil, Array(target)))
        for i in points.indices { target[i] = i % 3 == 0 ? points[i] * by : points[i] }
        if let coordinates, let data = parameter.outputBuffers.uvs {
            let turned = UnsafeMutableRawBufferPointer(data.buffer).bindMemory(to: Float.self)
            for i in coordinates.indices { turned[i] = 1 - coordinates[i] }
        }
    }

    func isDeformerEqual(other: any MeshDeformer) -> Bool { (other as? Self) == self }
}

@MainActor
@Suite(.serialized) struct MeshDeformerTests {

    private func drawn(_ entity: ModelEntity) -> SceneCore.MeshBuffer { entity.drawnMesh(entity.model!.mesh).mesh }
    private func close(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Bool { (a - b).length < 1e-4 }

    private func deform(_ entity: ModelEntity, _ deformers: [any MeshDeformer], _ target: MeshScope = .all) throws {
        entity.components.set(try MeshDeformerComponent(from: [.init(deformers: deformers, targets: [target])]))
    }

    @Test("A deformer's given its part's vertices packed, and what it writes is drawn")
    func custom() throws {
        let entity = ModelEntity(mesh: .generatePlane(width: 1, height: 1), materials: [UnlitMaterial()])
        let rest = drawn(entity).positions
        Seen.shared.runs = []
        try deform(entity, [Stretch()])
        #expect(drawn(entity).positions == rest.map { SIMD3($0.x * 2, $0.y, $0.z) })
        let run = try #require(Seen.shared.runs.first)
        #expect(run.count == rest.count && run.stride == 12 && run.coordinates == nil && !run.hasNormals && run.output == Array(repeating: 0, count: rest.count * 3))
        _ = drawn(entity)
        #expect(Seen.shared.runs.count == 1, "nothing's changed")
        #expect(entity.visualBounds(relativeTo: nil).extents.x == 1, "bounds don't follow deformers")

        // Each takes what the one before it left.
        try deform(entity, [Stretch(), Stretch(by: 3)])
        #expect(drawn(entity).positions == rest.map { SIMD3($0.x * 6, $0.y, $0.z) })
        Seen.shared.runs = []
        try deform(entity, [Stretch(cadence: .everyFrame)])
        _ = drawn(entity)
        _ = drawn(entity)
        #expect(Seen.shared.runs.count == 2)
        entity.components.remove(MeshDeformerComponent.self)
        #expect(drawn(entity).positions == rest)
    }

    @Test("Coordinates are RealityKit's, up from the bottom")
    func coordinates() throws {
        let entity = ModelEntity(mesh: .generatePlane(width: 1, height: 1), materials: [UnlitMaterial()])
        let rest = drawn(entity), own = try #require(rest.stream(.textureCoordinate(0))).data
        Seen.shared.runs = []
        try deform(entity, [Stretch(readsCoordinates: true)])
        let after = try #require(drawn(entity).stream(.textureCoordinate(0))).data
        let given = try #require(Seen.shared.runs.first?.coordinates)
        for (index, point) in rest.positions.enumerated() { #expect(given[index * 2 + 1] == point.y + 0.5) }
        #expect(zip(own, after).allSatisfy { abs(1 - $0 - $1) < 1e-6 })
    }

    @Test("Parts are chosen by their model or instance")
    func targets() throws {
        var contents = MeshResource.Contents()
        func part(_ id: String) -> MeshResource.Part {
            var part = MeshResource.Part(id: id, materialIndex: 0)
            part.positions = .init([SIMD3(1, 0, 0), SIMD3(2, 0, 0), SIMD3(1, 1, 0)])
            part.triangleIndices = .init([0, 1, 2])
            return part
        }
        contents.models = [.init(id: "a", parts: [part("p"), part("q")])]
        contents.instances = [.init(id: "one", model: "a"), .init(id: "two", model: "a", at: Matrix4x4(translation: SIMD3(10, 0, 0)))]
        let entity = ModelEntity(mesh: try .generate(from: contents), materials: [UnlitMaterial()])
        // Drawn a part at a time, an instance after another: each one's first vertex is at 1, or at 11.
        func firsts(_ target: MeshScope) throws -> [Float] {
            try deform(entity, [Stretch()], target)
            return stride(from: 0, to: 12, by: 3).map { drawn(entity).positions[$0].x }
        }
        #expect(try firsts(.all) == [2, 12, 2, 12])
        #expect(try firsts(.model(name: "a", part: "q")) == [1, 11, 2, 12])
        #expect(try firsts(.instance(name: "two")) == [1, 12, 1, 12])
        #expect(try firsts(.model(name: "b")) == [1, 11, 1, 11])
    }

    @Test("Poses and weights reach the mesh by the deformers for them")
    func builtIn() throws {
        let entity = ModelEntity(mesh: try MeshContentsTests.arm(), materials: [UnlitMaterial()])
        entity.jointTransforms[1].rotation = Quaternion(angle: .pi / 2, around: SIMD3(0, 0, 1))
        var weights = BlendShapeWeightsComponent(weightsMapping: .init(meshResource: entity.model!.mesh))
        weights.weightSet["m/p-0"]?.weights[0] = 0.5
        entity.components.set(weights)
        func normal() -> SIMD3<Float> {
            let data = drawn(entity).stream(.normal)!.data
            return SIMD3(data[6], data[7], data[8])
        }
        try deform(entity, [])
        #expect(close(drawn(entity).positions[2], SIMD3(0, 2, 0)))
        try deform(entity, [SkinningDeformer()])
        #expect(close(drawn(entity).positions[2], SIMD3(-1, 1, 0)) && close(normal(), SIMD3(1, 0, 0)))
        try deform(entity, [BlendShapeDeformer(), SkinningDeformer(skinsTangentFrame: true)])
        #expect(close(drawn(entity).positions[2], SIMD3(-1.5, 1, 0)) && close(normal(), SIMD3(0, 1, 0)))
        try deform(entity, [BlendShapeDeformer()])
        #expect(close(drawn(entity).positions[2], SIMD3(0, 2.5, 0)))
    }

    @Test("Normals are worked out again for what's been moved")
    func renormalizing() throws {
        let entity = ModelEntity(mesh: .generateSphere(radius: 0.5), materials: [UnlitMaterial()])
        func normals() throws -> [Float] { try #require(drawn(entity).stream(.normal)).data }
        let rest = try normals()
        try deform(entity, [Stretch()])
        #expect(try normals() == rest)
        try deform(entity, [Stretch(), RenormalizingDeformer(), SubdivisionSurfaceDeformer(), BoundingBoxCalculator()])
        let positions = drawn(entity).positions, turned = try normals()
        let index = try #require(positions.firstIndex { $0.x > 0.5 && $0.y > 0.2 })
        let expected = (positions[index] * SIMD3(0.25, 1, 1)).normalized, normal = SIMD3(turned[index * 3], turned[index * 3 + 1], turned[index * 3 + 2])
        #expect(normal.dot(expected) > 0.98)
    }

    @Test("Stacks are kept as RealityKit keeps them")
    func coding() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let stack = MeshDeformationStack(deformers: [SkinningDeformer(skinsTangentFrame: true), RenormalizingDeformer()], targets: [.all, .model(name: "a", part: "p")])
        let data = try encoder.encode(stack)
        #expect(String(decoding: data, as: UTF8.self) == #"{"deformers":[{"deformer":{"skinsTangentFrame":true},"type":"SkinningDeformer"},{"deformer":{},"type":"RenormalizingDeformer"}],"# +
            #""targets":[{"type":"all"},{"name":"a","part":"p","type":"model"}]}"#)
        #expect(try JSONDecoder().decode(MeshDeformationStack.self, from: data) == stack)
        #expect(stack != MeshDeformationStack(deformers: [SkinningDeformer(), RenormalizingDeformer()], targets: stack.targets))
        let unknown = Data(#"{"deformers":[{"deformer":{},"type":"Nothing"}],"targets":[]}"#.utf8)
        #expect(throws: (any Error).self) { try JSONDecoder().decode(MeshDeformationStack.self, from: unknown) }
        #expect("\(MeshScope.model(name: "a"))" == "model: a, all parts" && "\(MeshScope.instance(name: "i", part: "q"))" == "instance: i, part: q")
        #expect(MeshDeformerVertexOptions.all.rawValue == 4095 && MeshDeformerVertexOptions.tangentFrame.rawValue == 14)
    }

    #if canImport(Metal)
    /// Runs one of RealityKit's own on its buffers, as a deformer that wraps it would.
    private struct Wrapped: MeshDeformer {
        static var type: String { "Wrapped" }
        func deform(parameter: MeshDeformParameterGPU, encoder: any MTLComputeCommandEncoder) {
            BoundingBoxCalculator().deform(parameter: parameter, encoder: encoder)
        }
        func isDeformerEqual(other: any MeshDeformer) -> Bool { other is Wrapped }
    }

    @Test("Metal's commands deform it too", .enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func metal() throws {
        let entity = ModelEntity(mesh: .generatePlane(width: 1, height: 1), materials: [UnlitMaterial()])
        let rest = drawn(entity).positions
        try deform(entity, [Stretch(), Wrapped(), Stretch()])
        #expect(drawn(entity).positions == rest.map { SIMD3($0.x * 4, $0.y, $0.z) })
    }
    #endif
}
