import Foundation
import Testing
@testable import SceneReality
import SceneCore
import SceneSDL
#if canImport(Metal)
import Metal
#endif

@Suite("Meshes' contents, poses, instances and memory")
@MainActor
struct MeshContentsTests {

    static func triangle(_ id: String, material: Int = 0) -> MeshResource.Part {
        var part = MeshResource.Part(id: id, materialIndex: material)
        part.positions = .init([SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 1, 0)])
        part.triangleIndices = .init([0, 1, 2])
        return part
    }

    @Test("A shape's contents are a model of a part for each material, and make the same mesh again")
    func shapes() throws {
        let box = MeshResource.generateBox(width: 1, height: 1, depth: 1, splitFaces: true)
        let contents = box.contents
        #expect(contents.models.map(\.id) == ["MeshModel"] && contents.instances.map(\.id) == ["MeshModel-0"])
        let parts = try #require(contents.models["MeshModel"]).parts
        #expect(parts.map(\.materialIndex).sorted() == Array(0..<6) && parts.allSatisfy { $0.positions.count == 4 })
        #expect(MeshResource.generateBox(size: 1).contents.models[0].parts.count == 1)
        let again = try MeshResource.generate(from: contents)
        #expect(again.mesh.vertexCount == 24 && again.bounds == box.bounds && again.expectedMaterialCount == 6)
        let first = box.mesh, second = again.mesh
        for (a, b) in zip(first.submeshes, second.submeshes) {
            let corners = zip(first.triangles(in: a), second.triangles(in: b))
            #expect(corners.allSatisfy { x, y in (0..<3).allSatisfy { first.positions[x[$0]] == second.positions[y[$0]] } })
        }
        let uv = (try #require(first.stream(.textureCoordinate(0))).data, try #require(second.stream(.textureCoordinate(0))).data)
        #expect(uv.0.sorted() == uv.1.sorted())
    }

    @Test("Shapes have the vertices, triangles and tangents RealityKit's were measured to have")
    func measuredShapes() throws {
        func part(_ mesh: MeshResource) throws -> MeshResource.Part { try #require(mesh.contents.models.first?.parts.first) }
        let sizes: [(MeshResource, vertices: Int, triangles: Int)] = [
            (.generatePlane(width: 1, depth: 1), 4, 2), (.generatePlane(width: 1, height: 1, cornerRadius: 0.1), 72, 74),
            (.generateBox(size: 1), 24, 12), (.generateBox(size: 1, cornerRadius: 0.1), 6936, 13068),
            (.generateBox(size: 1, cornerRadius: -1), 24, 12), (.generateSphere(radius: 1), 4223, 8064),
            (.generateCylinder(height: 1, radius: 1), 260, 256), (.generateCone(height: 1, radius: 1), 194, 128),
        ]
        for (mesh, vertices, triangles) in sizes {
            let part = try part(mesh)
            #expect(part.positions.count == vertices && part.triangleIndices?.count == triangles * 3)
            let positions = part.positions.elements, normals = try #require(part.normals?.elements)
            let tangents = try #require(part.tangents?.elements), bitangents = try #require(part.bitangents?.elements)
            let indices = try #require(part.triangleIndices?.elements).map(Int.init)
            for i in positions.indices {
                #expect(close(normals[i].cross(tangents[i]), bitangents[i]) && abs(normals[i].length - 1) < 1e-4)
            }
            for start in stride(from: 0, to: indices.count, by: 3) {
                let a = indices[start], b = indices[start + 1], c = indices[start + 2]
                let facing = (positions[b] - positions[a]).cross(positions[c] - positions[a])
                #expect(facing.dot(normals[a] + normals[b] + normals[c]) > 0)
            }
        }
        let plane = try part(.generatePlane(width: 2, depth: 4))
        #expect(plane.positions.elements == [SIMD3(-1, 0, 2), SIMD3(1, 0, 2), SIMD3(-1, 0, -2), SIMD3(1, 0, -2)])
        #expect(plane.triangleIndices?.elements == [0, 1, 3, 0, 3, 2])
        #expect(plane.textureCoordinates?.elements == [SIMD2(0, 0), SIMD2(1, 0), SIMD2(0, 1), SIMD2(1, 1)])
        // A split box's materials go to its front, top, back, bottom, right and left.
        for radius in [0, 0.1] as [Float] {
            let faces = try #require(MeshResource.generateBox(width: 1, height: 1, depth: 1, cornerRadius: radius, splitFaces: true)
                .contents.models.first).parts
            let facing = faces.map { part in (part.normals?.elements ?? []).reduce(SIMD3<Float>.zero, +).normalized }
            let expected: [SIMD3<Float>] = [SIMD3(0, 0, 1), SIMD3(0, 1, 0), SIMD3(0, 0, -1), SIMD3(0, -1, 0), SIMD3(1, 0, 0), SIMD3(-1, 0, 0)]
            #expect(zip(facing, expected).allSatisfy { close($0, $1) } && faces.map(\.materialIndex) == Array(0..<6))
        }
    }

    @Test("Models are drawn at their instances, or once without any, and their ids keep to one each")
    func instances() throws {
        var contents = MeshResource.Contents()
        contents.models = [.init(id: "m", parts: [Self.triangle("p"), Self.triangle("q", material: 2)])]
        #expect(try MeshResource.generate(from: contents).contents.instances.map(\.id) == ["m_instance"])
        contents.instances = [.init(id: "a", model: "m"), .init(id: "b", model: "m", at: Matrix4x4(translation: SIMD3(5, 0, 0)))]
        let mesh = try MeshResource.generate(from: contents)
        #expect(mesh.bounds.max == SIMD3(6, 1, 0) && mesh.expectedMaterialCount == 3)
        #expect(mesh.mesh.submeshes.map(\.range.count) == [6, 6])
        #expect(mesh.meshPartIndex(modelID: "m", partID: "q") == 1 && mesh.meshPartIndex(modelID: "m", partID: "z") == nil)
        #expect(!contents.models.insert(.init(id: "m", parts: [])) && contents.models.count == 1)
        #expect(contents.models.update(.init(id: "n", parts: []))?.id == "n" && contents.models.remove(id: "n")?.id == "n")
        contents.instances.insert(.init(id: "c", model: "nothing"))
        #expect(throws: RealityKitError.self) { try MeshResource.generate(from: contents) }
    }

    @Test("Values for faces and for their corners go to vertices of their own")
    func rates() throws {
        var descriptor = MeshDescriptor(name: "quads")
        descriptor.positions = .init([SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(1, 1, 0), SIMD3(0, 1, 0), SIMD3(2, 0, 0), SIMD3(2, 1, 0)])
        descriptor.primitives = .polygons([4, 4], [0, 1, 2, 3, 1, 4, 5, 2])
        descriptor.normals = MeshBuffers.Normals([SIMD3(0, 0, 1), SIMD3(1, 0, 0)]).usingRate(.face)
        descriptor.textureCoordinates = MeshBuffers.TextureCoordinates((0..<8).map { SIMD2(Float($0), 0) }).usingRate(.faceVarying)
        let part = try #require(MeshResource.generate(from: [descriptor]).contents.models["quads"]?.parts["quads"])
        #expect(part.positions.count == 12)
        #expect(part.normals?.elements == Array(repeating: SIMD3(0, 0, 1), count: 6) + Array(repeating: SIMD3(1, 0, 0), count: 6))
        #expect(part.textureCoordinates?.elements.map(\.x) == [0, 1, 2, 0, 2, 3, 4, 5, 6, 4, 6, 7])
        descriptor.normals = nil
        descriptor.textureCoordinates = nil
        #expect(try MeshResource.generate(from: [descriptor]).mesh.vertexCount == 6)
        descriptor.normals = MeshBuffers.Normals([SIMD3(0, 0, 1)]).usingRate(.face)
        #expect(throws: RealityKitError.self) { try MeshResource.generate(from: [descriptor]) }
    }

    @Test("Buffers are found by what they hold")
    func buffers() {
        var part = Self.triangle("p")
        part[MeshBuffers.uv2] = .init(Array(repeating: SIMD4(1, 2, 3, 4), count: 3))
        part.setBlendShapeOffsets(named: "b", buffer: part.positions)
        part.setBlendShapeOffsets(named: "a", buffer: part.positions)
        part[MeshBuffers.custom("heat", type: Float.self)] = .init([1, 2, 3])
        #expect(part.textureCoordinates2 == nil && part.uv2?.count == 3 && part.buffers[.textureCoordinates2]?.elementType == .simd4Float)
        #expect(part.blendShapeNames == ["b", "a"] && part.blendShapeOffsets(named: "a") == part.positions)
        #expect(part.buffers[MeshBuffers.custom("heat", type: Float.self).id]?.get(Float.self)?.elements == [1, 2, 3])
        part.setBlendShapeOffsets(named: "b", buffer: nil)
        #expect(part.blendShapeNames == ["a"])
        #expect(MeshBuffers.custom("x", type: Float.self).id.description == "\"x\"")
        #expect(MeshBuffer(elements: ["a", "b"], indices: [1, 1, 0]).elements == ["b", "b", "a"])
    }

    /// An arm of two joints, the second a metre up, its vertices at the bottom, middle and top.
    static func arm(at place: Matrix4x4? = nil) throws -> MeshResource {
        var part = MeshResource.Part(id: "p", materialIndex: 0)
        part.positions = .init([SIMD3(0, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 2, 0)])
        part.normals = .init(Array(repeating: SIMD3(1, 0, 0), count: 3))
        part.triangleIndices = .init([0, 1, 2])
        part.skeletonID = "s"
        part.jointInfluences = .init(influences: .init([
            .init(jointIndex: 0, weight: 1), .init(),
            .init(jointIndex: 0, weight: 0.5), .init(jointIndex: 1, weight: 0.5),
            .init(jointIndex: 1, weight: 1), .init(),
        ]), influencesPerVertex: 2)
        part.setBlendShapeOffsets(named: "grow", buffer: .init([.zero, .zero, SIMD3(0, 1, 0)]))
        var contents = MeshResource.Contents()
        contents.models = [.init(id: "m", parts: [part])]
        contents.instances = [.init(id: "i", model: "m", at: place)]
        contents.skeletons = [try #require(.init(id: "s", jointNames: ["a", "b"],
                                                 inverseBindPoseMatrices: [.identity, Matrix4x4(translation: SIMD3(0, -1, 0))],
                                                 parentIndices: [nil, 0]))]
        return try .generate(from: contents)
    }

    @Test("Joints turn and shapes move the vertices they're weighed for")
    func skinning() throws {
        let entity = ModelEntity(mesh: try Self.arm(), materials: [UnlitMaterial()])
        #expect(entity.jointNames == ["a", "b"] && entity.jointTransforms.map(\.translation) == [.zero, SIMD3(0, 1, 0)])
        func drawn() -> SceneCore.MeshBuffer { entity.drawnMesh(entity.model!.mesh).mesh }
        func points(_ expected: SIMD3<Float>...) -> Bool { zip(drawn().positions, expected).allSatisfy { close($0, $1) } }
        #expect(points(.zero, SIMD3(0, 1, 0), SIMD3(0, 2, 0)))
        let before = entity.drawnMesh(entity.model!.mesh).key
        #expect(entity.drawnMesh(entity.model!.mesh).key == before, "nothing changed, nothing's deformed again")
        // The upper joint turned a quarter to -x: the top goes there, and the middle, where it turns, stays.
        entity.jointTransforms[1].rotation = Quaternion(angle: .pi / 2, around: SIMD3(0, 0, 1))
        #expect(points(.zero, SIMD3(0, 1, 0), SIMD3(-1, 1, 0)))
        #expect(entity.drawnMesh(entity.model!.mesh).key.revision == before.revision + 1)
        let normals = try #require(drawn().stream(.normal)).data
        #expect(close(SIMD3(normals[6], normals[7], normals[8]), SIMD3(0, 1, 0)))
        var weights = BlendShapeWeightsComponent(weightsMapping: .init(meshResource: entity.model!.mesh))
        #expect(weights.weightSet.map(\.id) == ["m/p-0"] && weights.weightSet.default?.weightNames == ["grow"])
        weights.weightSet["m/p-0"]?.weights[0] = 0.5
        entity.components.set(weights)
        // Shapes move the vertices before the joints do.
        #expect(points(.zero, SIMD3(0, 1, 0), SIMD3(-1.5, 1, 0)))
        #expect(entity.visualBounds(relativeTo: nil).max.y == 2, "bounds don't follow poses")
        let other = entity.clone(recursive: true)
        other.jointTransforms[1].rotation = .identity
        #expect(points(.zero, SIMD3(0, 1, 0), SIMD3(-1.5, 1, 0)), "a clone's pose is its own")
    }

    @Test("A placed instance is posed in its own space")
    func placedSkinning() throws {
        let place = Matrix4x4(translation: SIMD3(10, 0, 0)) * Matrix4x4(scale: SIMD3(repeating: 2))
        let entity = ModelEntity(mesh: try Self.arm(at: place), materials: [UnlitMaterial()])
        entity.jointTransforms[1].rotation = Quaternion(angle: .pi / 2, around: SIMD3(0, 0, 1))
        #expect(close(entity.drawnMesh(entity.model!.mesh).mesh.positions[2], SIMD3(8, 2, 0)))
    }

    @Test("Pose sets keep the poses they were made with")
    func poseSets() throws {
        var empty = SkeletalPoseSet()
        #expect(empty.set(SkeletalPose(id: "x", joints: [])) == nil && empty.isEmpty)
        var set = SkeletalPosesComponent(poses: [.init(id: "a", joints: [("j", .identity)]), .init(id: "b", joints: [])]).poses
        set["a"]?["j"] = Transform(translation: SIMD3(1, 0, 0))
        set["a"]?["nothing"] = .identity
        #expect(set["a"]?["j"]?.translation.x == 1 && set["a"]?.jointNames == ["j"] && set.default?.id == "a" && set.contains("b"))
        #expect(MeshResource.Skeleton(id: "s", jointNames: ["a", "b"], inverseBindPoseMatrices: [.identity]) == nil)
    }

    static func lowLevel(capacity: Int = 4) throws -> LowLevelMesh {
        let mesh = try LowLevelMesh(descriptor: .init(
            vertexCapacity: capacity,
            vertexAttributes: [.init(semantic: .position, format: .float3, offset: 0),
                               .init(semantic: .uv0, format: .ushort2Normalized, offset: 12),
                               .init(semantic: .color, format: .uchar4Normalized, layoutIndex: 1, offset: 0)],
            vertexLayouts: [.init(bufferIndex: 0, bufferStride: 16), .init(bufferIndex: 1, bufferOffset: 4, bufferStride: 4)],
            indexCapacity: 6, indexType: .uint16))
        mesh.withUnsafeMutableBytes(bufferIndex: 0) { bytes in
            for (i, p) in [SIMD2<Float>(0, 0), SIMD2(1, 0), SIMD2(0, 1), SIMD2(1, 1)].enumerated() {
                bytes.storeBytes(of: p.x, toByteOffset: i * 16, as: Float.self)
                bytes.storeBytes(of: p.y, toByteOffset: i * 16 + 4, as: Float.self)
                bytes.storeBytes(of: 65535, toByteOffset: i * 16 + 12, as: UInt16.self)
            }
        }
        mesh.withUnsafeMutableBytes(bufferIndex: 1) { $0[4 + 4] = 255 }
        mesh.withUnsafeMutableIndices { bytes in
            for i in 0..<4 { bytes.storeBytes(of: UInt16(i), toByteOffset: 4 + i * 2, as: UInt16.self) }
        }
        mesh.parts.append(.init(indexOffset: 4, indexCount: 4, topology: .triangleStrip, materialIndex: 1,
                                bounds: BoundingBox(min: .zero, max: SIMD3(1, 1, 0))))
        return mesh
    }

    @Test("A low-level mesh is read as it's laid out, and drawn as it changes")
    func memory() throws {
        let low = try Self.lowLevel(), resource = try MeshResource(from: low)
        #expect(resource.lowLevelMesh === low && resource.expectedMaterialCount == 2 && resource.bounds.max == SIMD3(1, 1, 0))
        let mesh = resource.mesh
        #expect(mesh.positions == [SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 1, 0), SIMD3(1, 1, 0)])
        #expect(mesh.triangles(in: mesh.submeshes[0]) == [SIMD3(0, 1, 2), SIMD3(1, 3, 2)])
        #expect(mesh.stream(.textureCoordinate(0))?.data.prefix(2) == [1, 1])
        #expect(mesh.stream(.color)?.data.prefix(8) == [0, 0, 0, 0, 1, 0, 0, 0])
        let key = resource.key
        #expect(resource.key == key)
        low.withUnsafeMutableBytes(bufferIndex: 0) { $0.storeBytes(of: 7, toByteOffset: 0, as: Float.self) }
        #expect(resource.key != key && resource.mesh.positions[0].x == 7)
        low.parts.replaceAll([])
        #expect(resource.mesh.submeshes.isEmpty)
        #expect(throws: RealityKitError.self) { try LowLevelMesh(descriptor: .init(vertexCapacity: 3)) }
        #expect(throws: RealityKitError.self) {
            try LowLevelMesh(descriptor: .init(vertexCapacity: 3, vertexAttributes: [.init(semantic: .position, format: .float3, offset: 8)],
                                               vertexLayouts: [.init(bufferIndex: 0, bufferStride: 12)], indexCapacity: 3))
        }
    }

    @Test("Vertex formats read as Metal reads them")
    func formats() throws {
        let reader = try #require(VertexReader(.half3))
        for (bits, value) in [(0x3C00, 1), (0xC000, -2), (0x0001, 0x1p-24), (0x7BFF, 65504), (0x0400, 0x1p-14)] as [(UInt16, Float)] {
            var halves: [UInt16] = [0, bits, 0]
            halves.withUnsafeMutableBytes { #expect(reader.read(UnsafeRawBufferPointer($0), at: 0) == SIMD4(0, value, 0, 1)) }
        }
        let bytes: [Int8] = [-128, 127, 0]
        bytes.withUnsafeBytes { #expect(VertexReader(.char3Normalized)?.read($0, at: 0) == SIMD4(-1, 1, 0, 1)) }
        #expect(VertexReader(.invalid) == nil)
    }

    #if canImport(Metal)
    @Test("What a command buffer writes is drawn once it's done", .enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func metal() throws {
        let queue = try #require(MTLCreateSystemDefaultDevice()?.makeCommandQueue())
        let low = try Self.lowLevel(), resource = try MeshResource(from: low), key = resource.key
        let commands = try #require(queue.makeCommandBuffer()), blit = try #require(commands.makeBlitCommandEncoder())
        blit.fill(buffer: low.replace(bufferIndex: 0, using: commands), range: 0..<64, value: 0)
        blit.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        #expect(resource.key != key && resource.mesh.positions == Array(repeating: .zero, count: 4))
    }
    #endif

    @Test("A part is drawn at each of its instances, which its entity's bounds take in")
    func meshInstances() throws {
        let data = try LowLevelInstanceData(instanceCount: 2, instanceCapacity: 4)
        data.instanceCount = 3
        data.withMutableTransforms { all in for i in all.indices { all[i] = Matrix4x4(translation: SIMD3(Float(i) * 2, 0, 0)) } }
        let mesh = MeshResource.generateSphere(radius: 0.5), entity = ModelEntity(mesh: mesh, materials: [UnlitMaterial()])
        entity.position.y = 1
        entity.components.set(try MeshInstancesComponent(mesh: mesh, instances: data))
        #expect(close(entity.visualBounds(relativeTo: nil).max, SIMD3(4.5, 1.5, 0.5)))
        let backend = HeadlessRenderBackend(), view = ARView(frame: CGRect(x: 0, y: 0, width: 10, height: 10), backend: backend)
        let anchor = AnchorEntity()
        anchor.addChild(entity)
        view.scene.addAnchor(anchor)
        view.renderFrame(atTime: 0)
        let calls = try #require(backend.lastFrame).drawCalls
        #expect(calls.map(\.worldTransform.translation) == [SIMD3(0, 1, 0), SIMD3(2, 1, 0), SIMD3(4, 1, 0)])
        #expect(throws: RealityKitError.self) { try MeshInstancesComponent(mesh: mesh, modelID: "nothing", instances: data) }
        #expect(throws: RealityKitError.self) { try LowLevelInstanceData(instanceCount: 5, instanceCapacity: 4) }
    }
}

@Suite("Boxes with continuous corners")
struct RoundedBoxTests {

    // Where RealityKit's corners start, measured for the same boxes.
    @Test("Corners seen from the front take the major radius, and front and back edges the minor",
          arguments: [(SIMD3(4, 6, 2), 0.8, 0.1, 1.2229, 0.15287), (SIMD3(4, 2, 6), 0.8, 0.1, 1, 0.15287),
                      (SIMD3(2, 2, 2), 0.4, 0.1, 0.61147, 0.15287)] as [(SIMD3<Float>, Float, Float, Float, Float)])
    func insets(size: SIMD3<Float>, major: Float, minor: Float, front: Float, edge: Float) throws {
        let mesh = MeshResource.generateBox(size: size, majorCornerRadius: major, minorCornerRadius: minor), half = size / 2
        #expect(close(mesh.bounds.max, half) && close(mesh.bounds.min, half * -1))
        let points = mesh.mesh.positions
        func inset(onFace a: Int, along b: Int) -> Float {
            half[b] - points.filter { abs($0[a] - half[a]) < 1e-5 }.map { $0[b] }.max()!
        }
        #expect(close(inset(onFace: 0, along: 1), front, 1e-3) && close(inset(onFace: 1, along: 0), front, 1e-3))
        #expect(close(inset(onFace: 2, along: 0), edge, 1e-3) && close(inset(onFace: 0, along: 2), edge, 1e-3))
        let triangles = mesh.mesh.triangles(in: mesh.mesh.submeshes[0])
        let normals = try #require(mesh.mesh.stream(.normal))
        var volume: Float = 0
        for t in triangles {
            let (a, b, c) = (points[t.x], points[t.y], points[t.z]), n = (b - a).cross(c - a)
            volume += a.dot(n) / 6
            guard n.length > 1e-6 else { continue }
            let given = SIMD3(normals.data[t.x * 3], normals.data[t.x * 3 + 1], normals.data[t.x * 3 + 2])
            #expect(n.normalized.dot(given) > 0.8, "each vertex faces as its triangles do")
        }
        let whole = size.x * size.y * size.z
        #expect(volume < whole && volume > whole * 0.85, "it's closed and faces out")
    }

    @Test("Without radii it's a box")
    func sharp() {
        let mesh = MeshResource.generateBox(size: SIMD3(1, 2, 3), majorCornerRadius: 0, minorCornerRadius: 0)
        #expect(mesh.bounds.max == SIMD3(0.5, 1, 1.5) && Set(mesh.mesh.positions).count == 10)
    }
}
