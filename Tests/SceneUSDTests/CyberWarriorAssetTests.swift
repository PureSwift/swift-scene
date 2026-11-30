import Foundation
import Testing
import SceneFormats
import SceneCore
import SceneGraph
import SceneUSD
#if canImport(SceneKit) && canImport(AppKit)
import AppKit
import SceneKit
import Metal
import simd
#endif

@Suite struct CyberWarriorAssetTests {
    private func assetURL() throws -> URL {
        try #require(Bundle.module.url(forResource: "Cyber_Warrior_Buster_", withExtension: "usdz", subdirectory: "Fixtures"))
    }

    @Test func preservesEveryExtractedByteWhenRepackaged() throws {
        let original = try USDZArchive(Array(Data(contentsOf: assetURL())))
        #expect(original.entries.map(\.path) == ["model.6_exhfyx.usdc", "extracted_image_0.png"])
        #expect(original.entries.map { $0.data.count } == [29_093_504, 4_233_301])
        // Reconstruct from extracted payloads, rather than retaining the input ZIP records.
        let extracted = original.entries.map { USDZArchive.Entry(path: $0.path, data: Array($0.data)) }
        let encoded = try USDZArchive(entries: extracted).encoded()
        let restored = try USDZArchive(encoded)
        #expect(restored.entries == original.entries)
        #expect(restored.defaultLayer?.path == original.defaultLayer?.path)
        #expect(restored.entries.allSatisfy { $0.data.startIndex % 64 == 0 })
        #expect(try restored.encoded() == encoded)
    }

    @Test func pureSwiftSceneImportBuildsStageFromCrate() throws {
        let bytes = try Array(Data(contentsOf: assetURL()))
        let stage = try USDStage(archive: USDZArchive(bytes))
        #expect(stage.defaultPrim?.name == "Root")
        let mesh = try #require(stage.prim(at: "/Root/mesh1"))
        #expect(mesh.typeName == "Mesh")
        #expect(mesh[property: "material:binding"]?.value == .array([.path("/Root/Materials/mat0")]))
        let connection = try #require(stage.prim(at: "/Root/Materials/mat0/PbrPreview")?[property: "inputs:diffuseColor.connect"])
        #expect(connection.value == .array([.path("/Root/Materials/mat0/tex_base_color.outputs:rgb")]))
        let scene = try USDSceneDecoder().decodeScene(bytes)
        var meshes: [MeshBuffer] = []
        scene.rootNode.enumerateHierarchy { node, _ in if let mesh = node.geometry?.mesh { meshes.append(mesh) } }
        let imported = try #require(meshes.first)
        #expect(meshes.count == 1)
        #expect(imported.vertexCount == 841_998 * 3)
        #expect(imported.stream(.tangent)?.componentCount == 4)
        #expect(imported.stream(.textureCoordinate(0)) != nil)
    }

    /// Reference values computed independently with OpenUSD (`pxr.UsdGeom`), described in Fixtures/README.md.
    @Test func importedGeometryAndMaterialMatchOpenUSD() throws {
        let scene = try USDSceneDecoder().decodeScene(Array(Data(contentsOf: assetURL())))
        // Y-up, one meter per unit: no stage correction.
        #expect(scene.rootNode.scale == SIMD3(repeating: 1))
        #expect(scene.rootNode.orientation == .identity)
        var found: [Node] = []
        scene.rootNode.enumerateHierarchy { node, _ in if node.geometry != nil { found.append(node) } }
        let node = try #require(found.first)
        #expect(found.count == 1)
        #expect(node.name == "mesh1")
        #expect(node.worldTransform == .identity)
        let geometry = try #require(node.geometry)
        let mesh = geometry.mesh
        let cornerCount = 2_525_994
        #expect(mesh.vertexCount == cornerCount)
        #expect(mesh.submeshes == [Submesh(range: 0..<cornerCount, materialIndex: 0)])

        // UsdGeom.BBoxCache world bound.
        let bounds = mesh.bounds
        let referenceMin = SIMD3<Float>(-0.5416049957275391, -0.9523820281028748, -0.34688499569892883)
        let referenceMax = SIMD3<Float>(0.5477349758148193, 0.9505130052566528, 0.34362098574638367)
        #expect(bounds.min == referenceMin)
        #expect(bounds.max == referenceMax)

        let positions = try #require(mesh.stream(.position))
        let normals = try #require(mesh.stream(.normal))
        let uvs = try #require(mesh.stream(.textureCoordinate(0)))
        let tangents = try #require(mesh.stream(.tangent))
        #expect([positions, normals, uvs, tangents].map(\.vertexCount) == Array(repeating: cornerCount, count: 4))

        // Every face is a triangle, so imported vertex i is face-vertex corner i, gathered through faceVertexIndices.
        var positionSum = SIMD3<Double>.zero
        var uvSum = SIMD2<Double>.zero
        for corner in 0..<cornerCount {
            let p = positions[corner], t = uvs[corner]
            positionSum += SIMD3(Double(p[p.startIndex]), Double(p[p.startIndex + 1]), Double(p[p.startIndex + 2]))
            uvSum += SIMD2(Double(t[t.startIndex]), Double(t[t.startIndex + 1]))
        }
        #expect(abs(positionSum.x - 29840.213698091247) < 1e-6)
        #expect(abs(positionSum.y - -104195.43162426031) < 1e-6)
        #expect(abs(positionSum.z - -375003.1154638549) < 1e-6)
        // USD st is bottom-origin; the imported stream stores 1 - v, so its sum is corners - Σv (rounded per corner).
        #expect(abs(uvSum.x - 1309052.027626797) < 1e-6)
        #expect(abs(uvSum.y - (Double(cornerCount) - 1318619.8393113613)) < 0.01)

        struct Corner {
            let index: Int
            let position: SIMD3<Float>, normal: SIMD3<Float>, st: SIMD2<Float>, tangent: SIMD4<Float>
        }
        let samples = [
            Corner(index: 0, position: SIMD3(-0.5416049957275391, -0.0029810001142323017, 0.18856200575828552),
                   normal: SIMD3(-0.9997487664222717, -0.01105799712240696, -0.019496995955705643),
                   st: SIMD2(0.41152501106262207, 0.8289089798927307),
                   tangent: SIMD4(0.019024545326828957, -0.8785738945007324, -0.47722727060317993, 1)),
            Corner(index: 2, position: SIMD3(-0.541487991809845, -0.00342700001783669, 0.19101299345493317),
                   normal: SIMD3(-0.9640783667564392, -0.15244005620479584, 0.217520073056221),
                   st: SIMD2(0.4112040102481842, 0.829882025718689),
                   tangent: SIMD4(0.030503347516059875, -0.8770421147346497, -0.47944414615631104, 1)),
            Corner(index: 1_000_003, position: SIMD3(-0.10293199867010117, -0.30142998695373535, -0.15147000551223755),
                   normal: SIMD3(0.8127867579460144, -0.3961978852748871, 0.4270888864994049),
                   st: SIMD2(0.43660101294517517, 0.06569099426269531),
                   tangent: SIMD4(0.45539364218711853, -0.025098640471696854, -0.8899363279342651, 1)),
            Corner(index: 1_262_997, position: SIMD3(-0.0001740000006975606, 0.5821210145950317, -0.24468299746513367),
                   normal: SIMD3(-0.07299095392227173, 0.235265851020813, -0.9691864252090454),
                   st: SIMD2(0.9145960211753845, 0.6280570030212402),
                   tangent: SIMD4(-0.1388285756111145, -0.9647143483161926, -0.2237248718738556, 1)),
            Corner(index: 2_525_993, position: SIMD3(0.5358949899673462, -0.0557590015232563, -0.1778309941291809),
                   normal: SIMD3(0.8995435237884521, -0.29795384407043457, -0.31944483518600464),
                   st: SIMD2(0.8949059844017029, 0.15302002429962158),
                   tangent: SIMD4(-0.24126136302947998, -0.9484955072402954, 0.20530250668525696, 1)),
        ]
        for sample in samples {
            #expect(Array(positions[sample.index]) == [sample.position.x, sample.position.y, sample.position.z])
            #expect(Array(normals[sample.index]) == [sample.normal.x, sample.normal.y, sample.normal.z])
            #expect(Array(uvs[sample.index]) == [sample.st.x, 1 - sample.st.y])
            #expect(Array(tangents[sample.index]) == [sample.tangent.x, sample.tangent.y, sample.tangent.z, sample.tangent.w])
        }

        // UsdPreviewSurface: diffuseColor ← UsdUVTexture(./extracted_image_0.png, linear, repeat), metallic 0, roughness 1.
        #expect(geometry.materials.count == 1)
        let material = try #require(geometry.materials.first).descriptor
        #expect(material.lightingModel == .physicallyBased)
        #expect(material.isDoubleSided)
        guard case .texture(.image(let image)) = material.diffuse.contents else {
            Issue.record("Diffuse is not a decoded texture: \(material.diffuse.contents)")
            return
        }
        #expect(image.width == 2048 && image.height == 2048)
        #expect(material.diffuse.mappingChannel == 0)
        #expect(material.diffuse.sampler.wrapS == .repeat && material.diffuse.sampler.wrapT == .repeat)
        #expect(material.diffuse.sampler.minificationFilter == .linear && material.diffuse.sampler.magnificationFilter == .linear)
        #expect(material.metalness.contents == .scalar(0))
        #expect(material.roughness.contents == .scalar(1))
        #expect(material.emission.color.map { SIMD3($0.x, $0.y, $0.z) } ?? .zero == .zero)
    }

#if canImport(SceneKit) && canImport(AppKit)
    @Test @MainActor func appleRenderingIsUnchangedAfterRepackaging() throws {
        let originalURL = try assetURL()
        let archive = try USDZArchive(Array(Data(contentsOf: originalURL)))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let restoredURL = directory.appendingPathComponent("repackaged.usdz")
        try Data(archive.encoded()).write(to: restoredURL)
        let device = try #require(MTLCreateSystemDefaultDevice())
        func render(_ url: URL) throws -> [UInt8] {
            let scene = try SCNScene(url: url)
            let bounds = scene.rootNode.boundingBox
            let minimum = SIMD3<Float>(bounds.min), maximum = SIMD3<Float>(bounds.max)
            let center = (minimum + maximum) / 2
            let radius = simd_length(maximum - minimum) / 2
            try #require(radius.isFinite && radius > 0)
            let camera = SCNNode()
            camera.camera = SCNCamera()
            camera.camera?.fieldOfView = 50
            camera.camera?.zNear = Double(radius) / 100
            camera.camera?.zFar = Double(radius) * 10
            camera.simdPosition = center + simd_normalize(SIMD3<Float>(1, 0.5, 2)) * radius * 3
            camera.look(at: SCNVector3(center))
            scene.rootNode.addChildNode(camera)
            let renderer = SCNRenderer(device: device, options: nil)
            renderer.scene = scene
            renderer.pointOfView = camera
            renderer.autoenablesDefaultLighting = true
            let snapshot = renderer.snapshot(atTime: 0, with: CGSize(width: 256, height: 256), antialiasingMode: .none)
            let tiff = try #require(snapshot.tiffRepresentation)
            let bitmap = try #require(NSBitmapImageRep(data: tiff))
            let png = try #require(bitmap.representation(using: .png, properties: [:]))
            let image = try TextureImageLoader.decodeImage(Array(png))
            #expect(image.width == 256 && image.height == 256)
            // Reject equal but empty frames, including failures to load or frame geometry.
            let distinct = Set(stride(from: 0, to: image.pixels.count, by: 4).map {
                Array(image.pixels[$0..<$0 + 4])
            })
            #expect(distinct.count > 100)
            return image.pixels
        }
        let reference = try render(originalURL)
        let actual = try render(restoredURL)
        try #require(reference.count == actual.count)
        let error = zip(reference, actual).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
        #expect(Double(error) / Double(reference.count) < 0.1)
    }
#endif
}
