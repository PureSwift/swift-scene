import Foundation
import Testing
import SceneCore
import SceneFormats
import SceneGraph
import SceneUSD

/// The same model exported as GLB and as USDZ (see Fixtures/README.md): both imports must describe the same object.
@Suite struct ArcadeCruiserTests {
    static let cornerCount = 59_520

    private func fixture(_ name: String) throws -> [UInt8] {
        let url = try #require(Bundle.module.url(forResource: "arcade-cruiser", withExtension: name, subdirectory: "Fixtures"))
        return Array(try Data(contentsOf: url))
    }

    private func onlyMesh(_ scene: Scene) throws -> Node {
        var found: [Node] = []
        scene.rootNode.enumerateHierarchy { node, _ in if node.geometry != nil { found.append(node) } }
        #expect(found.count == 1)
        return try #require(found.first)
    }

    /// One value per face-vertex corner, in authored order, expanding any index buffer.
    private func corners(_ mesh: MeshBuffer, _ semantic: VertexSemantic) throws -> [[Float]] {
        let stream = try #require(mesh.stream(semantic))
        let order: [Int] = mesh.indices.map { buffer in (0..<buffer.count).map { buffer[$0] } } ?? Array(0..<mesh.vertexCount)
        return order.map { Array(stream[$0]) }
    }

    @Test func glbAndUSDZDescribeTheSameObject() throws {
        let glbNode = try onlyMesh(try GLTFDecoder().decodeScene(fixture("glb")))
        let usdScene = try USDSceneDecoder().decodeScene(fixture("usdz"))
        let usdNode = try onlyMesh(usdScene)
        // Both Y-up in metres, with identity transforms.
        #expect(usdScene.rootNode.scale == SIMD3(repeating: 1) && usdScene.rootNode.orientation == .identity)
        #expect(glbNode.worldTransform == .identity && usdNode.worldTransform == .identity)

        let glb = try #require(glbNode.geometry), usd = try #require(usdNode.geometry)
        #expect(glb.mesh.submeshes.count == 1 && usd.mesh.submeshes.count == 1)
        // The GLB indexes 16,126 vertices; the USD mesh, 16,130 points: the same 59,520 corners, in the same order.
        let glbPositions = try corners(glb.mesh, .position), usdPositions = try corners(usd.mesh, .position)
        #expect(glbPositions.count == Self.cornerCount && usdPositions.count == Self.cornerCount)
        #expect(glbPositions == usdPositions)
        #expect(try corners(glb.mesh, .normal) == corners(usd.mesh, .normal))
        // glTF UVs are top-origin; USD st is bottom-origin and imported as 1 - v.
        let glbUVs = try corners(glb.mesh, .textureCoordinate(0)), usdUVs = try corners(usd.mesh, .textureCoordinate(0))
        #expect(glbUVs.count == usdUVs.count)
        let uvDifference = zip(glbUVs, usdUVs).map { zip($0, $1).map { abs($0 - $1) }.max() ?? 0 }.max() ?? .infinity
        #expect(uvDifference < 1e-6)
        #expect(glb.mesh.bounds == usd.mesh.bounds)
        #expect(glb.mesh.bounds.min == SIMD3(-0.4753420054912567, -0.2565920054912567, -0.2087399959564209))
        #expect(glb.mesh.bounds.max == SIMD3(0.4748539924621582, 0.2565920054912567, 0.2092290073633194))

        let a = try #require(glb.materials.first).descriptor, b = try #require(usd.materials.first).descriptor
        #expect(glb.materials.count == 1 && usd.materials.count == 1)
        #expect(a.lightingModel == .physicallyBased && b.lightingModel == .physicallyBased)
        #expect(a.isDoubleSided && b.isDoubleSided)
        #expect(a.alphaMode == .opaque || a.alphaMode == .legacy)
        #expect(b.alphaMode == .opaque || b.alphaMode == .legacy)
        #expect(a.diffuseFactor == b.diffuseFactor)
        #expect(a.metalnessFactor == b.metalnessFactor && a.roughnessFactor == b.roughnessFactor)
        // The base colour JPEG and the normal map PNG are byte-identical in both packages.
        #expect(a.diffuse == b.diffuse)
        #expect(a.normal == b.normal)
        // The GLB packs metallic (blue) and roughness (green) into one image; the USDZ has two grayscale images,
        // which the USD import packs the same way.
        #expect(a.metalness == a.roughness && b.metalness == b.roughness)
        guard case .texture(.image(let packedGLB)) = a.metalness.contents,
              case .texture(.image(let packedUSD)) = b.metalness.contents else {
            Issue.record("Metallic-roughness is not a decoded texture in both imports")
            return
        }
        #expect(packedGLB.width == 2048 && packedGLB.height == 2048)
        #expect(packedUSD.width == packedGLB.width && packedUSD.height == packedGLB.height)
        var mismatches = 0
        for y in 0..<packedGLB.height {
            for x in 0..<packedGLB.width {
                let p = y * packedGLB.bytesPerRow + x * 4, q = y * packedUSD.bytesPerRow + x * 4
                if packedGLB.pixels[p + 1] != packedUSD.pixels[q + 1] || packedGLB.pixels[p + 2] != packedUSD.pixels[q + 2] {
                    mismatches += 1
                }
            }
        }
        #expect(mismatches == 0)
        #expect(a.metalness.sampler.wrapS == b.metalness.sampler.wrapS && a.metalness.sampler.wrapT == b.metalness.sampler.wrapT)
        #expect(a.metalness.contentsTransform == b.metalness.contentsTransform)
        // The files differ here: the GLB samples it with mipmaps, the USDZ authors plain linear filtering.
        #expect(a.metalness.sampler.mipFilter == .linear)
        #expect(b.metalness.sampler.mipFilter == .none)
    }

    /// Converting the GLB to USDZ keeps its mipmapped sampling, and the result imports as the GLB did.
    @Test func glbConvertsToUSDZWithItsMaterial() throws {
        let glb = try GLTFDecoder().decodeScene(fixture("glb"))
        let converted = try USDSceneDecoder().decodeScene(USDSceneEncoder(encoding: .usdz).encodeScene(glb))
        let a = try #require(try onlyMesh(glb).geometry?.materials.first).descriptor
        let b = try #require(try onlyMesh(converted).geometry?.materials.first).descriptor
        #expect(b.diffuse.sampler == a.diffuse.sampler && a.diffuse.sampler.mipFilter == .linear)
        #expect(b.normal == a.normal)
        #expect(b.metalness.sampler == a.metalness.sampler)
    }
}
