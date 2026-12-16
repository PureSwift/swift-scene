#if canImport(SceneKit) && canImport(AppKit)
import AppKit
import Foundation
import Metal
import SceneKit
import Testing
import SceneCore
import SceneFormats
import SceneGraph
import SceneSDL
import SceneUSD
import SDL3Swift

/// Whether a window can be opened here: not on a headless build machine. SDL's video starts on the main thread.
@MainActor
private func canOpenWindow() throws -> Bool {
    do {
        try SDL.initialize(subSystems: [.video])
        return true
    } catch {
        // Required CI tests must report initialization failures instead of being skipped.
        if ProcessInfo.processInfo.environment["SCENE_REQUIRE_RENDER_TESTS"] == "1" { throw error }
        return false
    }
}

/// Renders the Cyber Warrior asset through the pure-Swift USDC import and the OpenGL backend, and compares it
/// with Apple's SceneKit rendering of the original USDZ, which SceneKit reads with its own USD importer.
@Suite(.serialized, .enabled("Needs a display") { try await canOpenWindow() })
@MainActor
struct CyberWarriorRenderTests {
    static let width = 600, height = 800
    // Linear RGB, as the OpenGL clear colour; SceneKit's background takes the sRGB encoding.
    static let background = SIMD3<Float>(0.05, 0.06, 0.08)
    // The OpenUSD world bound of /Root/mesh1, framed from the front and slightly above.
    static let target = SIMD3<Float>(0.00306499, -0.00093451, -0.00163200)
    static let eye = target + simd_normalize(SIMD3<Float>(0.35, 0.2, 1)) * 2.4
    static let sunPosition = SIMD3<Float>(2, 3, 4)

    private func assetURL() throws -> URL {
        try #require(Bundle.module.url(forResource: "Cyber_Warrior_Buster_", withExtension: "usdz", subdirectory: "Fixtures"))
    }

    private func pixel(_ image: ImageBuffer, x: Int, y: Int) -> SIMD4<UInt8> {
        let p = y * image.bytesPerRow + x * 4
        return SIMD4(image.pixels[p], image.pixels[p + 1], image.pixels[p + 2], image.pixels[p + 3])
    }

    /// SceneKit's rendering of the original archive. A silhouette replaces every material with unlit white on black.
    private func sceneKitReference(silhouette: Bool, lambert: Bool = false) throws -> ImageBuffer {
        let scene = try SCNScene(url: assetURL())
        let sun = SCNNode()
        sun.light = SCNLight()
        sun.light?.type = .directional
        sun.light?.intensity = 800
        sun.simdPosition = Self.sunPosition
        sun.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(sun)
        let fill = SCNNode()
        fill.light = SCNLight()
        fill.light?.type = .ambient
        fill.light?.intensity = 200
        scene.rootNode.addChildNode(fill)
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 60
        camera.camera?.projectionDirection = .vertical
        camera.camera?.zNear = 0.01
        camera.camera?.zFar = 100
        camera.simdPosition = Self.eye
        camera.look(at: SCNVector3(Self.target))
        scene.rootNode.addChildNode(camera)
        if silhouette {
            scene.rootNode.enumerateHierarchy { node, _ in
                guard let geometry = node.geometry else { return }
                let white = SCNMaterial()
                white.lightingModel = .constant
                white.diffuse.contents = NSColor.white
                white.isDoubleSided = true
                geometry.materials = [white]
            }
            scene.background.contents = NSColor.black
        } else {
            if lambert {
                scene.rootNode.enumerateHierarchy { node, _ in
                    node.geometry?.materials.forEach { $0.lightingModel = .lambert }
                }
            }
            let b = Self.background
            scene.background.contents = NSColor(srgbRed: CGFloat(pow(b.x, 1 / 2.2)), green: CGFloat(pow(b.y, 1 / 2.2)),
                                                blue: CGFloat(pow(b.z, 1 / 2.2)), alpha: 1)
        }
        let renderer = SCNRenderer(device: try #require(MTLCreateSystemDefaultDevice()), options: nil)
        renderer.scene = scene
        renderer.pointOfView = camera
        renderer.autoenablesDefaultLighting = false
        let snapshot = renderer.snapshot(atTime: 0, with: CGSize(width: Self.width, height: Self.height),
                                         antialiasingMode: .multisampling4X)
        let bitmap = try #require(snapshot.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        return try TextureImageLoader.decodeImage(Array(png))
    }

    private func nativeScene() throws -> Scene {
        let scene = try USDSceneDecoder().decodeScene(Array(Data(contentsOf: assetURL())))
        let sun = Node()
        sun.light = Light(LightDescriptor(kind: .directional, intensity: 800))
        sun.transform = try #require(Matrix4x4.lookAt(eye: Self.sunPosition, target: .zero, up: SIMD3(0, 1, 0)).inverted)
        scene.rootNode.addChild(sun)
        let fill = Node()
        fill.light = Light(LightDescriptor(kind: .ambient, intensity: 200))
        scene.rootNode.addChild(fill)
        return scene
    }

    /// Covered pixels of a white-on-black silhouette.
    private func mask(_ image: ImageBuffer) -> [Bool] {
        var covered: [Bool] = []
        covered.reserveCapacity(image.width * image.height)
        for y in 0..<image.height {
            for x in 0..<image.width { covered.append(pixel(image, x: x, y: y).x >= 128) }
        }
        return covered
    }

    /// Mean absolute RGB error (0–255) over pixels both silhouettes cover.
    private func colorError(_ reference: ImageBuffer, _ actual: ImageBuffer, within covered: [Bool]) -> Double {
        var error = 0, count = 0
        for y in 0..<actual.height {
            for x in 0..<actual.width where covered[y * actual.width + x] {
                let a = pixel(reference, x: x, y: y), b = pixel(actual, x: x, y: y)
                for channel in 0..<3 { error += abs(Int(a[channel]) - Int(b[channel])) }
                count += 3
            }
        }
        return Double(error) / Double(max(count, 1))
    }

    @Test func nativeImportRendersLikeSceneKit() throws {
        let scene = try nativeScene()
        let backend = try SDLRenderBackend(title: "Cyber Warrior", width: Self.width, height: Self.height,
                                           sampleCount: 4, isResizable: false, isHidden: true)
        let renderer = SceneRenderer(backend: backend, scene: scene)
        let camera = Node()
        camera.camera = Camera()
        camera.camera?.fieldOfView = 60
        camera.camera?.projectionDirection = .vertical
        camera.camera?.zNear = 0.01
        camera.camera?.zFar = 100
        camera.transform = try #require(Matrix4x4.lookAt(eye: Self.eye, target: Self.target, up: SIMD3(0, 1, 0)).inverted)
        renderer.pointOfView = camera
        var meshNode: Node?
        scene.rootNode.enumerateHierarchy { node, _ in if node.geometry != nil { meshNode = node } }
        let material = try #require(meshNode?.geometry?.materials.first)
        let imported = material.descriptor
        func render(_ descriptor: MaterialDescriptor, clear: SIMD3<Float> = Self.background) throws -> ImageBuffer {
            material.descriptor = descriptor
            var commands = try backend.beginFrame(target: RenderTargetDescriptor(
                width: Self.width, height: Self.height, clearColor: SIMD4(clear, 1)))
            renderer.encode(scene, target: commands.target, into: &commands)
            let image = try backend.snapshot(commands)
            try #require(image.width == Self.width && image.height == Self.height)
            return image
        }

        // Geometry: silhouette intersection-over-union, which raster-edge differences barely move.
        var white = MaterialDescriptor.unlit(color: SIMD4(repeating: 1))
        white.isDoubleSided = true
        let expected = mask(try sceneKitReference(silhouette: true)), drawn = mask(try render(white, clear: .zero))
        let intersection = zip(expected, drawn).filter { $0 && $1 }.count
        let union = zip(expected, drawn).filter { $0 || $1 }.count
        let overlap = Double(intersection) / Double(max(union, 1))
        let both = zip(expected, drawn).map { $0 && $1 }
        #expect(intersection > 50_000)
        #expect(overlap > 0.98)

        // Texture, UVs, normals and colour space: both renderers shade the imported texture with Lambert, as the
        // SCN comparison fixtures do, where both mean the same thing.
        var lambert = imported
        lambert.lightingModel = .lambert
        let lambertReference = try sceneKitReference(silhouette: false, lambert: true)
        let lambertError = colorError(lambertReference, try render(lambert), within: both)
        #expect(lambertError < 6)
        // The texture must matter: without it, the same comparison has to fail.
        var untextured = lambert
        untextured.diffuse = .color(SIMD4(repeating: 1))
        #expect(colorError(lambertReference, try render(untextured), within: both) > 6)
        // So must reading USD's bottom-origin st without flipping v: (u, v) → (u, 1 - v).
        var flipped = lambert
        flipped.diffuse.contentsTransform = Matrix4x4(SIMD4(1, 0, 0, 0), SIMD4(0, -1, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(0, 1, 0, 1))
        #expect(colorError(lambertReference, try render(flipped), within: both) > 6)

        // Preview Surface as imported. The OpenGL backend approximates physically based shading and renders dark
        // values brighter than SceneKit (measured 12.7, mostly red on the blue armour), so this bounds regressions
        // rather than claiming parity.
        let previewError = colorError(try sceneKitReference(silhouette: false), try render(imported), within: both)
        #expect(previewError < 15)
    }
}
#endif
