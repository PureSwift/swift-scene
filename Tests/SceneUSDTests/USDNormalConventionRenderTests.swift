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
        if ProcessInfo.processInfo.environment["SCENE_REQUIRE_RENDER_TESTS"] == "1" { throw error }
        return false
    }
}

/// Tangent-space normal maps: +Y points toward the image's top in UsdPreviewSurface, glTF and the engine.
/// Two quads lit from above carry normal maps tilted toward +Y and −Y. SceneKit, reading the USDZ with Apple's
/// own importer, lights the +Y quad; the OpenGL backend must agree, through authored tangents, through tangents
/// derived from UVs, and after conversion to GLB.
@Suite(.serialized, .enabled("Needs a display") { try await canOpenWindow() })
@MainActor
struct USDNormalConventionRenderTests {
    static let width = 400, height = 300
    static let eye = SIMD3<Float>(0, 0, 3), sun = SIMD3<Float>(0, 4, 1)

    private func png(green: UInt8) throws -> [UInt8] {
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8,
                                                samplesPerPixel: 3, hasAlpha: false, isPlanar: false,
                                                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        for y in 0..<8 {
            for x in 0..<8 {
                var pixel = [128, Int(green), 200]
                rep.setPixel(&pixel, atX: x, y: y)
            }
        }
        return Array(try #require(rep.representation(using: .png, properties: [:])))
    }

    private func quad(_ name: String, x: Float, tangents: Bool) -> String {
        let tangentLine = tangents
            ? "float4[] primvars:tangents = [(1, 0, 0, 1), (1, 0, 0, 1), (1, 0, 0, 1), (1, 0, 0, 1)] (interpolation = \"vertex\")"
            : ""
        return """
            def Mesh "\(name)" {
                uniform token subdivisionScheme = "none"
                int[] faceVertexCounts = [4]
                int[] faceVertexIndices = [0, 1, 2, 3]
                point3f[] points = [(\(x - 0.5), -0.5, 0), (\(x + 0.5), -0.5, 0), (\(x + 0.5), 0.5, 0), (\(x - 0.5), 0.5, 0)]
                normal3f[] normals = [(0, 0, 1), (0, 0, 1), (0, 0, 1), (0, 0, 1)] (interpolation = "vertex")
                texCoord2f[] primvars:st = [(0, 0), (1, 0), (1, 1), (0, 1)] (interpolation = "vertex")
                \(tangentLine)
                rel material:binding = </World/Looks/\(name)>
            }
        """
    }

    private func material(_ name: String) -> String {
        """
                def Material "\(name)" {
                    token outputs:surface.connect = </World/Looks/\(name)/Surface.outputs:surface>
                    def Shader "Surface" {
                        uniform token info:id = "UsdPreviewSurface"
                        color3f inputs:diffuseColor = (0.8, 0.8, 0.8)
                        float inputs:roughness = 1
                        float inputs:metallic = 0
                        normal3f inputs:normal.connect = </World/Looks/\(name)/Normal.outputs:rgb>
                        token outputs:surface
                    }
                    def Shader "Normal" {
                        uniform token info:id = "UsdUVTexture"
                        asset inputs:file = @\(name.lowercased()).png@
                        token inputs:sourceColorSpace = "raw"
                        float4 inputs:scale = (2, 2, 2, 1)
                        float4 inputs:bias = (-1, -1, -1, 0)
                        token inputs:wrapS = "repeat"
                        token inputs:wrapT = "repeat"
                        float2 inputs:st.connect = </World/Looks/\(name)/Reader.outputs:result>
                        float3 outputs:rgb
                    }
                    def Shader "Reader" {
                        uniform token info:id = "UsdPrimvarReader_float2"
                        string inputs:varname = "st"
                        float2 outputs:result
                    }
                }
        """
    }

    private func archive(tangents: Bool) throws -> [UInt8] {
        let layer = """
        #usda 1.0
        (
            defaultPrim = "World"
            metersPerUnit = 1
            upAxis = "Y"
        )
        def Xform "World" {
        \(quad("Up", x: -0.6, tangents: tangents))
        \(quad("Down", x: 0.6, tangents: tangents))
            def Scope "Looks" {
        \(material("Up"))
        \(material("Down"))
            }
        }
        """
        // Green above 128 tilts the normal toward tangent-space +Y, the top of the image: world +y here.
        return try USDZArchive(entries: [.init(path: "root.usda", data: Array(layer.utf8)),
                                         .init(path: "up.png", data: try png(green: 210)),
                                         .init(path: "down.png", data: try png(green: 46))]).encoded()
    }

    /// Brightness at the centres of the +Y and −Y quads.
    private func centres(_ image: ImageBuffer) -> (up: Int, down: Int) {
        let focal = Float(Self.height) / 2 / tan(Float.pi / 8)
        let offset = Int(0.6 / 3 * focal)
        func luminance(_ x: Int) -> Int {
            let p = (Self.height / 2) * image.bytesPerRow + x * 4
            return (0..<3).map { Int(image.pixels[p + $0]) }.reduce(0, +)
        }
        return (luminance(Self.width / 2 - offset), luminance(Self.width / 2 + offset))
    }

    private func sceneKit(_ bytes: [UInt8]) throws -> ImageBuffer {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("tilt.usdz")
        try Data(bytes).write(to: url)
        let scene = try SCNScene(url: url)
        let sun = SCNNode()
        sun.light = SCNLight()
        sun.light?.type = .directional
        sun.light?.intensity = 1000
        sun.simdPosition = Self.sun
        sun.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(sun)
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 45
        camera.simdPosition = Self.eye
        camera.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(camera)
        scene.background.contents = NSColor.black
        let renderer = SCNRenderer(device: try #require(MTLCreateSystemDefaultDevice()), options: nil)
        renderer.scene = scene
        renderer.pointOfView = camera
        renderer.autoenablesDefaultLighting = false
        let snapshot = renderer.snapshot(atTime: 0, with: CGSize(width: Self.width, height: Self.height), antialiasingMode: .none)
        let bitmap = try #require(snapshot.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        return try TextureImageLoader.decodeImage(Array(try #require(bitmap.representation(using: .png, properties: [:]))))
    }

    private func openGL(_ scene: Scene) throws -> ImageBuffer {
        let sun = Node()
        sun.light = Light(LightDescriptor(kind: .directional, intensity: 1000))
        sun.transform = try #require(Matrix4x4.lookAt(eye: Self.sun, target: .zero, up: SIMD3(0, 1, 0)).inverted)
        scene.rootNode.addChild(sun)
        let backend = try SDLRenderBackend(title: "Normal convention", width: Self.width, height: Self.height,
                                           sampleCount: 0, isResizable: false, isHidden: true)
        let renderer = SceneRenderer(backend: backend, scene: scene)
        let camera = Node()
        camera.camera = Camera()
        camera.camera?.fieldOfView = 45
        camera.camera?.projectionDirection = .vertical
        camera.transform = try #require(Matrix4x4.lookAt(eye: Self.eye, target: .zero, up: SIMD3(0, 1, 0)).inverted)
        renderer.pointOfView = camera
        var commands = try backend.beginFrame(target: RenderTargetDescriptor(width: Self.width, height: Self.height,
                                                                            clearColor: SIMD4(0, 0, 0, 1)))
        renderer.encode(scene, target: commands.target, into: &commands)
        return try backend.snapshot(commands)
    }

    @Test(arguments: [false, true]) func positiveYTiltFacesTheImageTop(authoredTangents: Bool) throws {
        let bytes = try archive(tangents: authoredTangents)
        let reference = centres(try sceneKit(bytes))
        // The reference itself must separate the quads, or the comparison proves nothing.
        #expect(reference.up > reference.down + 300)
        let imported = try USDSceneDecoder().decodeScene(bytes)
        let native = centres(try openGL(imported))
        #expect(native.up > native.down + 300)
        // The same scene through GLB: images pass through unchanged, and glTF shares the convention.
        let converted = try GLTFDecoder().decodeScene(GLBEncoder().encodeScene(USDSceneDecoder().decodeScene(bytes)))
        let gltf = centres(try openGL(converted))
        #expect(gltf.up > gltf.down + 300)
    }
}
#endif
