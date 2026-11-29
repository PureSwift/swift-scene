import Foundation
import Testing
import SceneFormats
import SceneCore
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

    @Test func pureSwiftSceneImportRequiresCrateSupport() throws {
        let bytes = try Array(Data(contentsOf: assetURL()))
        // Keep the actual asset's missing import capability visible in test results.
        // Remove this known issue when Crate import is implemented, then add scene/render round trips.
        withKnownIssue("USDC Crate import is not implemented; native renderer parity is unverified") {
            _ = try USDSceneDecoder().decodeScene(bytes)
        }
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
