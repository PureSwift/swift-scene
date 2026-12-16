import Foundation
import Testing
import SceneGraph
import SceneFormats
import SceneCore
import SceneSDL
import SDL3Swift

/// Whether an OpenGL ES 2.0 context can be had here: Mesa's, on Linux. `SCENE_REQUIRE_GLES2_TESTS=1` makes not having
/// one a failure rather than a skip.
@MainActor
private func canOpenES2Context() throws -> Bool {
    do {
        try SDL.initialize(subSystems: [.video])
        _ = try SDLRenderBackend(title: "probe", width: 8, height: 8, profile: .es2, sampleCount: 0,
                                           isResizable: false, isHidden: true)
        return true
    } catch {
        if ProcessInfo.processInfo.environment["SCENE_REQUIRE_GLES2_TESTS"] == "1" { throw error }
        return false
    }
}

/// The renderer on OpenGL ES 2.0, against the same frames on OpenGL 3.3: what ES 2.0 can draw it should draw alike.
@Suite(.serialized, .enabled("Needs an OpenGL ES 2.0 context") { try await canOpenES2Context() })
@MainActor
struct GLES2RendererTests {

    private func makeBackend(_ profile: SDLRenderBackend.Profile, size: Int = 64) throws -> SDLRenderBackend {
        try SDLRenderBackend(title: "test", width: size, height: size, profile: profile, sampleCount: 0,
                             isResizable: false, isHidden: true)
    }

    private let quad = MeshBuffer(
        vertexCount: 4,
        streams: [
            VertexStream(semantic: .position, vectors: [SIMD3<Float>(-1, -1, 0), SIMD3(1, -1, 0), SIMD3(1, 1, 0), SIMD3(-1, 1, 0)]),
            VertexStream(semantic: .textureCoordinate(0), vectors: [SIMD2<Float>(0, 1), SIMD2(1, 1), SIMD2(1, 0), SIMD2(0, 0)]),
            VertexStream(semantic: .normal, vectors: Array(repeating: SIMD3<Float>(0, 0, 1), count: 4)),
        ],
        indices: IndexBuffer([0, 1, 2, 0, 2, 3]),
        submeshes: [Submesh(range: 0..<6, materialIndex: 0)]
    )

    private func pixel(_ image: ImageBuffer, x: Int, y: Int) -> SIMD4<UInt8> {
        let p = y * image.bytesPerRow + x * 4
        return SIMD4(image.pixels[p], image.pixels[p + 1], image.pixels[p + 2], image.pixels[p + 3])
    }

    /// The mean difference per channel between two frames of a size.
    private func meanError(_ a: ImageBuffer, _ b: ImageBuffer) -> Double {
        var error = 0
        for i in 0..<min(a.pixels.count, b.pixels.count) { error += abs(Int(a.pixels[i]) - Int(b.pixels[i])) }
        return Double(error) / Double(max(a.pixels.count, 1))
    }

    /// A frame drawn by each profile, from the same commands.
    private func render(_ make: (RenderTargetDescriptor) throws -> RecordedCommandBuffer) throws -> (core: ImageBuffer, es2: ImageBuffer) {
        let target = RenderTargetDescriptor(width: 64, height: 64, clearColor: SIMD4(0.1, 0.1, 0.1, 1))
        let commands = try make(target)
        let core = try makeBackend(.core)
        let coreImage = try core.snapshot(commands)
        let es2 = try makeBackend(.es2)
        #expect(es2.renderer.dialect == .openGLES20)
        return (coreImage, try es2.snapshot(commands))
    }

    private func frame(_ target: RenderTargetDescriptor, lights: [LightInstance] = [],
                       draw: (inout RecordedCommandBuffer) -> Void) -> RecordedCommandBuffer {
        var commands = RecordedCommandBuffer(target: target)
        commands.setCamera(CameraUniforms(viewMatrix: .identity, projectionMatrix: .identity))
        commands.setLights(lights)
        draw(&commands)
        return commands
    }

    @Test(arguments: ["comparison", "textured", "normal-mapped", "multi-material"])
    func archivedScenesMatchOpenGL33(_ name: String) throws {
        let sceneURL = try #require(Bundle.module.url(forResource: name, withExtension: "scn", subdirectory: "Fixtures"))
        let scene = try SceneAssetFile(url: sceneURL).load()
        func render(_ profile: SDLRenderBackend.Profile) throws -> ImageBuffer {
            let backend = try SDLRenderBackend(title: name, width: 320, height: 180, profile: profile, sampleCount: 0,
                                               isResizable: false, isHidden: true)
            let renderer = SceneRenderer(backend: backend, scene: scene)
            let camera = Node()
            camera.camera = Camera()
            camera.camera?.fieldOfView = 60
            camera.camera?.projectionDirection = .vertical
            camera.camera?.zNear = 0.01
            camera.camera?.zFar = 1000
            camera.transform = try #require(Matrix4x4.lookAt(
                eye: SIMD3(5.3448873, 4.2767897, 8.891592), target: SIMD3(0.5, 0.75, 0.5), up: SIMD3(0, 1, 0)
            ).inverted)
            renderer.pointOfView = camera
            var commands = try backend.beginFrame(target: RenderTargetDescriptor(
                width: 320, height: 180, clearColor: SIMD4(0.05, 0.06, 0.08, 1)))
            renderer.encode(scene, target: commands.target, into: &commands)
            return try backend.snapshot(commands)
        }
        let core = try render(.core), es2 = try render(.es2)
        // Medium precision and per-draw attributes change edges and rounding, not what's drawn.
        #expect(meanError(core, es2) < 2, "\(name)")
    }

    @Test func drawsUnlitLitAndTexturedQuadsAsOpenGL33() throws {
        let texture = ImageBuffer(width: 2, height: 2, format: .rgba8, pixels: [
            255, 0, 0, 255, 0, 255, 0, 255,
            0, 0, 255, 255, 255, 255, 255, 255,
        ])
        var textured = MaterialDescriptor.unlit(color: SIMD4(repeating: 1))
        textured.diffuse = MaterialProperty(.texture(.image(texture)), sampler: TextureSampler(minificationFilter: .nearest, magnificationFilter: .nearest))
        let light = LightInstance(light: LightDescriptor(kind: .directional, intensity: 1000), worldTransform: .identity)
        for material in [MaterialDescriptor.unlit(color: SIMD4(0, 1, 0, 1)), .lambert(diffuse: SIMD4(1, 0.5, 0.25, 1)),
                         .physicallyBased(baseColor: SIMD4(0.8, 0.2, 0.2, 1), metalness: 0, roughness: 0.5), textured] {
            let half = Matrix4x4(scale: SIMD3(repeating: 0.5))
            let (core, es2) = try render { frame($0, lights: [light]) { $0.drawImmediate(quad, materials: [material], transform: half) } }
            #expect(meanError(core, es2) < 1.5, "\(material.lightingModel)")
            #expect(pixel(es2, x: 32, y: 32) != pixel(es2, x: 0, y: 0))
        }
    }

    @Test func thirtyTwoBitIndicesDraw() throws {
        // The quad's corners past 65 535, so its indices need 32 bits.
        let padding = 70_000
        var positions = [SIMD3<Float>](repeating: SIMD3(9, 9, 9), count: padding)
        positions += [SIMD3(-1, -1, 0), SIMD3(1, -1, 0), SIMD3(1, 1, 0), SIMD3(-1, 1, 0)]
        let mesh = MeshBuffer(
            vertexCount: positions.count,
            streams: [VertexStream(semantic: .position, vectors: positions)],
            indices: .uint32([0, 1, 2, 0, 2, 3].map { UInt32(padding + $0) }),
            submeshes: [Submesh(range: 0..<6, materialIndex: 0)]
        )
        let (core, es2) = try render { frame($0) { $0.drawImmediate(mesh, materials: [.unlit(color: SIMD4(0, 1, 0, 1))], transform: .identity) } }
        #expect(pixel(es2, x: 32, y: 32) == SIMD4(0, 255, 0, 255))
        #expect(meanError(core, es2) < 0.5)
    }

    @Test func thirtyTwoBitIndicesThatFitDraw() throws {
        var mesh = quad
        mesh.indices = .uint32([0, 1, 2, 0, 2, 3])
        let (_, es2) = try render { frame($0) { $0.drawImmediate(mesh, materials: [.unlit(color: SIMD4(0, 0, 1, 1))], transform: .identity) } }
        #expect(pixel(es2, x: 32, y: 32) == SIMD4(0, 0, 255, 255))
    }

    @Test func oddSizedOneChannelAndFloatTexturesDraw() throws {
        // 3 × 1, repeating with mipmaps asked for: ES 2.0 without OES_texture_npot clamps it and skips the mipmaps,
        // which a magnified, nearest-filtered draw doesn't show.
        let sampler = TextureSampler(wrapS: .repeat, wrapT: .repeat, minificationFilter: .nearest, magnificationFilter: .nearest, mipFilter: .linear)
        let odd = ImageBuffer(width: 3, height: 1, format: .rgb8, pixels: [255, 0, 0, 0, 255, 0, 0, 0, 255])
        let gray = ImageBuffer(width: 1, height: 1, format: .r8, pixels: [128])
        var floats = [UInt8](repeating: 0, count: 16)
        floats.withUnsafeMutableBytes { raw in
            for (i, value) in [Float(0), 0.5, 1, 1].enumerated() { raw.storeBytes(of: value, toByteOffset: i * 4, as: Float.self) }
        }
        let float = ImageBuffer(width: 1, height: 1, format: .rgba32Float, pixels: floats)
        for image in [odd, gray, float] {
            var material = MaterialDescriptor.unlit(color: SIMD4(repeating: 1))
            material.diffuse = MaterialProperty(.texture(.image(image)), sampler: sampler)
            let (core, es2) = try render { frame($0) { $0.drawImmediate(quad, materials: [material], transform: .identity) } }
            if image.format == .r8 {
                // Luminance, ES 2.0's one channel, reads as grey where red reads as red: one-channel maps use red.
                #expect(abs(Int(pixel(core, x: 32, y: 32).x) - Int(pixel(es2, x: 32, y: 32).x)) <= 1)
            } else {
                #expect(meanError(core, es2) < 1, "\(image.format)")
            }
        }
    }

    @Test func anEnvironmentLightsWithItsHarmonicsAndDrawsNoBackground() throws {
        var bytes = [UInt8](repeating: 0, count: 8 * 4 * 16)
        bytes.withUnsafeMutableBytes { raw in
            for pixel in 0..<32 {
                for channel in 0..<4 { raw.storeBytes(of: Float(1), toByteOffset: pixel * 16 + channel * 4, as: Float.self) }
            }
        }
        let environment = EnvironmentLighting(map: EnvironmentMap(image: ImageBuffer(width: 8, height: 4, format: .rgba32Float, pixels: bytes)))
        let lambert = MaterialDescriptor.lambert(diffuse: SIMD4(repeating: 1))
        let (core, es2) = try render {
            frame($0) {
                $0.setEnvironment(environment)
                $0.drawBackground(environment)
                $0.drawImmediate(quad, materials: [lambert], transform: Matrix4x4(scale: SIMD3(repeating: 0.5)))
            }
        }
        // Lit alike where the quad is; the background, around it, is OpenGL 3.3's only.
        let middle = pixel(es2, x: 32, y: 32)
        #expect(middle.x > 100)
        #expect(abs(Int(middle.x) - Int(pixel(core, x: 32, y: 32).x)) <= 3)
        #expect(pixel(es2, x: 2, y: 2) == pixel(try render { frame($0) { _ in } }.es2, x: 2, y: 2))
    }

    @Test func shaderModifiersAndPostProcessingAreLeftOut() throws {
        var modified = MaterialDescriptor.unlit(color: SIMD4(0, 1, 0, 1))
        modified.shaderModifiers = [.fragment: "_output.color = vec4(1.0, 0.0, 0.0, 1.0);"]
        let pass = PostProcessPass(source: "vec4 postProcess(vec4 color, vec2 uv) { return vec4(1.0) - color; }")
        let es2 = try makeBackend(.es2)
        try es2.renderer.prepareShaderModifiers(modified.shaderModifiers)
        var target = RenderTargetDescriptor(width: 64, height: 64, clearColor: SIMD4(0, 0, 0, 1))
        target.postProcess = pass
        let image = try es2.snapshot(frame(target) { $0.drawImmediate(quad, materials: [modified], transform: .identity) })
        #expect(pixel(image, x: 32, y: 32) == SIMD4(0, 255, 0, 255))
        #expect(es2.renderer.shaderModifierErrors.isEmpty)
        #expect(es2.renderer.postProcessErrors.isEmpty)
    }

    @Test func aDoubleSidedSurfaceIsLitFromBehind() throws {
        var material = MaterialDescriptor.lambert(diffuse: SIMD4(repeating: 1))
        material.isDoubleSided = true
        let light = LightInstance(light: LightDescriptor(kind: .directional, intensity: 1000), worldTransform: .identity)
        let turned = Matrix4x4(rotation: Quaternion(angle: .pi, around: SIMD3(0, 1, 0)))
        let (core, es2) = try render { frame($0, lights: [light]) { $0.drawImmediate(quad, materials: [material], transform: turned) } }
        #expect(pixel(es2, x: 32, y: 32).x > 200)
        #expect(meanError(core, es2) < 1)
    }

    @Test func drawsIntoAFramebuffer() throws {
        let es2 = try makeBackend(.es2)
        let framebuffer = try es2.renderer.makeFramebuffer(width: 32, height: 32, sampleCount: 4)
        defer { framebuffer.releaseResources() }
        #expect(framebuffer.sampleCount == 1)
        let target = RenderTargetDescriptor(width: 32, height: 32, clearColor: SIMD4(0, 0, 0, 1))
        let image = es2.renderer.drawAndRead(frame(target) { $0.drawImmediate(quad, materials: [.unlit(color: SIMD4(1, 0, 0, 1))], transform: .identity) },
                                             into: framebuffer)
        #expect(pixel(image, x: 16, y: 16) == SIMD4(255, 0, 0, 255))
    }
}
