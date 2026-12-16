import Foundation
import Testing
import SceneCore
import SceneFormats
import SceneGraph
import SceneUSD

@Suite struct USDUnlitTextureTests {
    private let image = ImageBuffer(width: 1, height: 2, format: .rgba8, pixels: [255,0,0,0, 0,0,255,128])

    private func scene(mode: MaterialDescriptor.AlphaMode) -> Scene {
        var descriptor = MaterialDescriptor.unlit(color: SIMD4(repeating: 1))
        descriptor.diffuse = .texture(.image(image))
        descriptor.diffuseFactor = SIMD4(0.5,0.25,1,0.5)
        descriptor.diffuse.intensity = 0.5
        descriptor.alphaMode = mode
        let geometry = Geometry(mesh: MeshBuffer(vertexCount: 3, streams: [
            VertexStream(semantic: .position, vectors: [SIMD3<Float>(0,0,0), SIMD3(1,0,0), SIMD3(0,1,0)]),
            VertexStream(semantic: .textureCoordinate(0), vectors: [SIMD2<Float>(0,0), SIMD2(1,0), SIMD2(0,1)])
        ], submeshes: [Submesh(range: 0..<3, materialIndex: 0)]), materials: [Material(descriptor)])
        let scene = Scene { Node(geometry: geometry) }
        scene.rootNode.opacity = 0.5
        return scene
    }

    private func material(_ scene: Scene) throws -> Material {
        var result: Material?
        scene.rootNode.enumerateHierarchy { node, _ in if let material = node.geometry?.materials.first { result = material } }
        return try #require(result)
    }

    @Test(arguments: [MaterialDescriptor.AlphaMode.blend, .opaque, .mask(cutoff: 0.2)])
    func unlitTextureRoundTrip(mode: MaterialDescriptor.AlphaMode) throws {
        let source = scene(mode: mode)
        let encoder = USDSceneEncoder(encoding: .usdz)
        let bytes = try encoder.encodeScene(source)
        let archive = try USDZArchive(bytes)
        #expect(archive.entries.count == 2)
        let stage = try USDStage(archive: archive)
        let shader = try #require(stage.traverse().first { $0.name == "Shader" })
        #expect(shader[property: "inputs:ior"]?.value == .number("1"))
        #expect(shader[property: "inputs:diffuseColor.connect"] == nil)
        #expect(shader[property: "inputs:emissiveColor.connect"] != nil)
        #expect((shader[property: "inputs:opacity.connect"] == nil) == (mode == .opaque))
        let restoredScene = try USDSceneDecoder().decodeScene(bytes)
        let restored = try material(restoredScene).descriptor
        #expect(restored.lightingModel == .unlit)
        #expect(restored.alphaMode == mode)
        #expect(restored.diffuseFactor == SIMD4(0.25,0.125,0.5,mode == .opaque ? 1 : 0.25))
        var expected = image
        if mode == .opaque { expected.pixels[3] = 255; expected.pixels[7] = 255 }
        #expect(restored.diffuse.contents == .texture(.image(expected)))
        #expect(try material(USDSceneDecoder().decodeScene(encoder.encodeScene(restoredScene))).descriptor == restored)
        let gltf = try GLTFDecoder().decodeScene(GLBEncoder().encodeScene(restoredScene))
        #expect(try material(gltf).descriptor.lightingModel == .unlit)
        #expect(try material(gltf).descriptor.diffuseFactor == restored.diffuseFactor)
    }

    @Test func rejectsAdditionalEmissionAndUnlitDataMaps() throws {
        let source = scene(mode: .blend)
        let surface = try material(source)
        let original = surface.descriptor
        for slot in 0..<3 {
            var descriptor = original
            if slot == 0 { descriptor.emission = .color(SIMD4(1,0,0,1)) }
            if slot == 1 { descriptor.normal = .texture(.image(image)) }
            if slot == 2 { descriptor.emission = .texture(.image(image)) }
            surface.descriptor = descriptor
            #expect(throws: SceneFormatError.self) { try USDSceneEncoder(encoding: .usdz).encodeScene(source) }
        }
        surface.descriptor = original
        #expect(throws: SceneFormatError.self) { try USDSceneEncoder().encodeScene(source) }
    }
    @Test(arguments: [Float(0), 0.5, -2])
    func textureScaleOffsetPreservesSampling(verticalScale: Float) throws {
        let source = scene(mode: .blend)
        let surface = try material(source)
        var transform = Matrix4x4.identity
        transform[row: 0, column: 0] = 2
        transform[row: 1, column: 1] = verticalScale
        transform[row: 0, column: 3] = 0.25
        transform[row: 1, column: 3] = -0.125
        surface.diffuse.contentsTransform = transform
        let encoder = USDSceneEncoder(encoding: .usdz)
        let bytes = try encoder.encodeScene(source)
        let archive = try USDZArchive(bytes)
        let stage = try USDStage(archive: archive)
        let shader = try #require(stage.traverse().first { $0.name == "DiffuseTextureTransform" })
        #expect(shader[property: "inputs:scale"]?.value == .tuple([.number("2.0"), .number(String(verticalScale))]))
        let usdOffset = 1 - verticalScale + 0.125
        #expect(shader[property: "inputs:translation"]?.value == .tuple([.number("0.25"), .number(String(usdOffset))]))
        for v in [Float(-1), 0, 0.25, 1, 2] {
            let engine = transform.transformPoint(SIMD3(0.5,v,0))
            let usdV = (1-v) * verticalScale + usdOffset
            #expect(abs(usdV - (1-engine.y)) < 0.00001)
        }
        let restored = try USDSceneDecoder().decodeScene(bytes)
        #expect(try material(restored).diffuse.contentsTransform == transform)
        let glb = try GLBEncoder().encodeScene(restored)
        let gltf = try GLTFDecoder().decodeScene(glb)
        #expect(try material(gltf).diffuse.contentsTransform == transform)
        #expect(try material(gltf).diffuse.contents == .texture(.image(image)))
        let fromGLB = try USDSceneDecoder().decodeScene(encoder.encodeScene(gltf))
        #expect(try material(fromGLB).diffuse.contentsTransform == transform)
        #expect(try material(restored).diffuse.contents == .texture(.image(image)))
        let again = try USDSceneDecoder().decodeScene(encoder.encodeScene(restored))
        #expect(try material(again).descriptor == material(restored).descriptor)
        let layer = try #require(archive.defaultLayer)
        for extra in ["float inputs:rotation = 45", "float2 inputs:scale.connect = </Unknown.outputs:result>"] {
            let text = String(decoding: layer.data, as: UTF8.self)
                .replacingOccurrences(of: "uniform token info:id = \"UsdTransform2d\"", with: "uniform token info:id = \"UsdTransform2d\"\n" + extra)
            let invalid = try USDZArchive(entries: [.init(path: layer.path, data: Array(text.utf8))] + archive.entries.dropFirst()).encoded()
            #expect(throws: SceneFormatError.self) { try USDSceneDecoder(strict: true).decodeScene(invalid) }
        }
        surface.descriptor.lightingModel = .physicallyBased
        surface.descriptor.emission = .texture(.image(image))
        _ = try encoder.encodeScene(source)
    }

    @Test(arguments: [0, 1])
    func independentMapTransformsRoundTrip(channel: Int) throws {
        let paths: [WritableKeyPath<MaterialDescriptor, MaterialProperty>] = [
            \.diffuse, \.emission, \.normal, \.ambientOcclusion, \.metalness
        ]
        var descriptor = MaterialDescriptor.physicallyBased()
        descriptor.alphaMode = .blend
        for (index, path) in paths.enumerated() {
            var transform = Matrix4x4.identity
            transform[row: 0, column: 0] = Float(index + 1)
            transform[row: 1, column: 1] = -Float(index) // Include a collapsed coordinate and reflections.
            transform[row: 0, column: 3] = Float(index) / 8
            transform[row: 1, column: 3] = -Float(index + 1) / 8
            descriptor[keyPath: path] = MaterialProperty(.texture(.image(image)), mappingChannel: channel,
                contentsTransform: transform)
        }
        descriptor.normal.intensity = 0.5
        descriptor.ambientOcclusion.intensity = 0.75
        descriptor.roughness = descriptor.metalness
        let source = scene(mode: .blend)
        source.rootNode.opacity = 1
        try material(source).descriptor = descriptor
        let node = try #require(source.rootNode.children.first)
        let geometry = try #require(node.geometry)
        var mesh = geometry.mesh
        mesh.streams.append(VertexStream(semantic: .normal, vectors: Array(repeating: SIMD3<Float>(0,0,1), count: 3)))
        if channel == 1 {
            mesh.streams.append(VertexStream(semantic: .textureCoordinate(1), vectors: [SIMD2<Float>(1,0), SIMD2(0,0), SIMD2(1,1)]))
        }
        node.geometry = Geometry(mesh: mesh, materials: [Material(descriptor)])
        func check(_ scene: Scene) throws {
            let restored = try material(scene).descriptor
            for path in paths + [\.roughness] {
                #expect(restored[keyPath: path].contentsTransform == descriptor[keyPath: path].contentsTransform)
                #expect(restored[keyPath: path].mappingChannel == channel)
                #expect(restored[keyPath: path].contents == descriptor[keyPath: path].contents)
                #expect(restored[keyPath: path].intensity == descriptor[keyPath: path].intensity)
            }
        }
        let gltf = try GLTFDecoder().decodeScene(GLBEncoder().encodeScene(source))
        try check(gltf)
        if channel == 0 {
            let encoder = USDSceneEncoder(encoding: .usdz)
            let bytes = try encoder.encodeScene(gltf)
            let stage = try USDStage(archive: USDZArchive(bytes))
            let transforms = stage.traverse().filter { $0[property: "info:id"]?.value == .string("UsdTransform2d") }
            #expect(transforms.count == 5)
            let usd = try USDSceneDecoder().decodeScene(bytes)
            try check(usd)
            try check(GLTFDecoder().decodeScene(GLBEncoder().encodeScene(usd)))
        } else {
            #expect(throws: SceneFormatError.self) { try USDSceneEncoder(encoding: .usdz).encodeScene(gltf) }
        }
    }

}
