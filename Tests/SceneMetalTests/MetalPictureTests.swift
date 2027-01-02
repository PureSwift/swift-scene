#if canImport(Metal)
import Foundation
import Metal
import Testing
import SceneCore
import SceneGL
import SceneMetal
import SceneSDL
import SDL3Swift

/// Whether a window can be opened here, for OpenGL to draw in.
@MainActor
private func canOpenWindow() throws -> Bool {
    guard MTLCreateSystemDefaultDevice() != nil else { return false }
    do {
        try SDL.initialize(subSystems: [.video])
        return true
    } catch {
        if ProcessInfo.processInfo.environment["SCENE_REQUIRE_RENDER_TESTS"] == "1" { throw error }
        return false
    }
}

/// What Metal draws, against what OpenGL does.
@Suite("Metal's pictures", .serialized, .enabled("Needs a display and a GPU") { try await canOpenWindow() })
@MainActor
struct MetalPictureTests {

    private static let quad = MeshBuffer(
        vertexCount: 4,
        streams: [
            VertexStream(semantic: .position, vectors: [SIMD3<Float>(-1, -1, 0), SIMD3(1, -1, 0), SIMD3(1, 1, 0), SIMD3(-1, 1, 0)]),
            VertexStream(semantic: .normal, vectors: [SIMD3<Float>](repeating: SIMD3(0, 0, 1), count: 4)),
            VertexStream(semantic: .textureCoordinate(0), vectors: [SIMD2<Float>(0, 1), SIMD2(1, 1), SIMD2(1, 0), SIMD2(0, 0)]),
        ],
        indices: IndexBuffer([0, 1, 2, 0, 2, 3]),
        submeshes: [Submesh(range: 0..<6, materialIndex: 0)]
    )

    private static let ball: MeshBuffer = {
        let columns = 48, rows = 32
        var points: [SIMD3<Float>] = [], uvs: [SIMD2<Float>] = [], indices: [Int] = []
        for row in 0...rows {
            for column in 0...columns {
                let u = Float(column) / Float(columns), v = Float(row) / Float(rows)
                let around = Double(u) * 2 * .pi, down = Double(v) * .pi
                points.append(SIMD3(Float(sin(down) * sin(around)), Float(cos(down)), Float(sin(down) * cos(around))))
                uvs.append(SIMD2(u, v))
            }
        }
        for row in 0..<rows {
            for column in 0..<columns {
                let a = row * (columns + 1) + column, b = a + columns + 1
                indices += [a, b, a + 1, a + 1, b, b + 1]
            }
        }
        return MeshBuffer(vertexCount: points.count, streams: [
            VertexStream(semantic: .position, vectors: points), VertexStream(semantic: .normal, vectors: points),
            VertexStream(semantic: .textureCoordinate(0), vectors: uvs),
        ], indices: IndexBuffer(indices), submeshes: [Submesh(range: 0..<indices.count, materialIndex: 0)])
    }()

    /// Kept for the suite, as each takes a while to make its first frame.
    private static var shared: (metal: MetalRenderBackend, opengl: SDLOffscreenRenderBackend)?

    private static func backends() throws -> (metal: MetalRenderBackend, opengl: SDLOffscreenRenderBackend) {
        if let shared { return shared }
        let made = (metal: try MetalRenderBackend(), opengl: try SDLOffscreenRenderBackend())
        shared = made
        return made
    }

    private static let size = 96

    /// A floor and a ball over it, under a sun: what each test changes something of.
    private func scene(_ material: MaterialDescriptor, target: RenderTargetDescriptor? = nil, sun: LightDescriptor = LightDescriptor(kind: .directional, intensity: 800),
                       _ change: (inout RecordedCommandBuffer) -> Void = { _ in }) -> RecordedCommandBuffer {
        var commands = RecordedCommandBuffer(target: target ?? RenderTargetDescriptor(width: Self.size, height: Self.size, clearColor: SIMD4(0.1, 0.2, 0.3, 1)))
        let camera = CameraDescriptor(fieldOfView: 45, zNear: 0.5, zFar: 50)
        commands.setCamera(CameraUniforms(viewMatrix: .lookAt(eye: SIMD3(0, 2, 5), target: .zero, up: SIMD3(0, 1, 0)),
                                          projectionMatrix: camera.projectionMatrix(aspectRatio: 1), time: 1.5))
        commands.setLights([
            LightInstance(light: LightDescriptor(kind: .ambient, intensity: 200), worldTransform: .identity),
            LightInstance(light: sun, worldTransform: Matrix4x4(rotation: Quaternion(turning: SIMD3(0, 0, -1), to: SIMD3<Float>(-0.57735, -0.57735, -0.57735)))),
        ])
        change(&commands)
        let floor = Matrix4x4(translation: SIMD3(0, -1, 0)) * Matrix4x4(rotation: Quaternion(turning: SIMD3(0, 0, 1), to: SIMD3(0, 1, 0))) * Matrix4x4(scale: SIMD3(3, 3, 1))
        commands.drawImmediate(Self.quad, materials: [.lambert(diffuse: SIMD4(0.8, 0.8, 0.8, 1))], transform: floor)
        commands.drawImmediate(Self.ball, materials: [material], transform: .identity)
        return commands
    }

    /// How far apart the two pictures are: a channel's mean, and how many of a thousand channels are more than a few
    /// levels off, as at edges, whose samples each GPU places its own way.
    @discardableResult
    private func compare(_ commands: RecordedCommandBuffer, mean limit: Double = 0.3, apart: Double = 5, sourceLocation: SourceLocation = #_sourceLocation) throws -> ImageBuffer {
        let backends = try Self.backends()
        let a = try backends.metal.snapshot(commands), b = try backends.opengl.snapshot(commands)
        for renderer in [backends.metal.renderer, backends.opengl.renderer] {
            #expect(renderer.shaderModifierErrors.isEmpty && renderer.postProcessErrors.isEmpty, sourceLocation: sourceLocation)
        }
        try #require(a.pixels.count == b.pixels.count && a.width == commands.target.width, sourceLocation: sourceLocation)
        // Something's drawn, or they'd be alike for nothing.
        #expect(Set(b.pixels).count > 8, sourceLocation: sourceLocation)
        let differences = zip(a.pixels, b.pixels).map { abs(Int($0) - Int($1)) }
        let mean = Double(differences.reduce(0, +)) / Double(differences.count)
        let far = Double(differences.count { $0 > 8 }) / Double(differences.count) * 1000
        #expect(mean <= limit && far <= apart, "mean \(mean), \(far) in a thousand apart, the most \(differences.max() ?? 0)", sourceLocation: sourceLocation)
        return a
    }

    private static let checks = ImageBuffer(width: 4, height: 4, format: .rgba8, pixels: (0..<16).flatMap { i -> [UInt8] in
        (i + i / 4) % 2 == 0 ? [255, 64, 32, 255] : [32, 200, 255, 96]
    })

    /// Brighter above, with something to reflect.
    private static let sky: EnvironmentMap = {
        var pixels: [UInt8] = []
        for row in 0..<16 {
            for column in 0..<32 { pixels += [UInt8(column * 8), UInt8(255 - row * 12), UInt8(row * 10 + 40), 255] }
        }
        return EnvironmentMap(image: ImageBuffer(width: 32, height: 16, format: .rgba8, pixels: pixels))
    }()

    @Test func drawsMaterials() throws {
        try compare(scene(.lambert(diffuse: SIMD4(0.9, 0.4, 0.2, 1))))
        var blinn = MaterialDescriptor(lightingModel: .blinn)
        blinn.diffuse = .color(SIMD4(0.2, 0.3, 0.8, 1))
        blinn.specular = .color(SIMD4(1, 1, 1, 1))
        blinn.shininess = 0.25
        try compare(scene(blinn))
        var physical = MaterialDescriptor(lightingModel: .physicallyBased)
        physical.diffuse = .color(SIMD4(0.9, 0.6, 0.3, 1))
        physical.metalness = .color(SIMD4(repeating: 1))
        physical.roughness = .color(SIMD4(repeating: 0.3))
        try compare(scene(physical) {
            $0.setEnvironment(EnvironmentLighting(map: Self.sky))
            $0.drawBackground(EnvironmentLighting(map: Self.sky))
        })
    }

    @Test func drawsTexturesBlendedAndMasked() throws {
        var material = MaterialDescriptor(lightingModel: .lambert)
        material.diffuse = MaterialProperty(.texture(.image(Self.checks)), contentsTransform: Matrix4x4(scale: SIMD3(8, 4, 1)))
        for mode in [.opaque, .blend, .mask(cutoff: 0.5)] as [MaterialDescriptor.AlphaMode] {
            material.alphaMode = mode
            try compare(scene(material))
        }
        material.isWireframe = true
        try compare(scene(material), mean: 3, apart: 60)
    }

    /// The whole of a mask left out leaves what's behind it.
    @Test func masksAllAway() throws {
        var material = MaterialDescriptor.unlit(color: SIMD4(repeating: 1))
        material.diffuse = .texture(.image(ImageBuffer(width: 1, height: 1, format: .rgba8, pixels: [255, 255, 255, 64])))
        material.alphaMode = .mask(cutoff: 0.5)
        var commands = RecordedCommandBuffer(target: RenderTargetDescriptor(width: 8, height: 8, clearColor: SIMD4(1, 0, 0, 1)))
        commands.setCamera(CameraUniforms(viewMatrix: .identity, projectionMatrix: .identity))
        commands.drawImmediate(Self.quad, materials: [material], transform: .identity)
        #expect(Array(try Self.backends().metal.snapshot(commands).pixels.prefix(4)) == [255, 0, 0, 255])
    }

    @Test func drawsShadows() throws {
        var sun = LightDescriptor(kind: .directional, intensity: 800, castsShadow: true)
        sun.shadowMaximumDistance = 12
        let material = MaterialDescriptor.lambert(diffuse: SIMD4(0.9, 0.4, 0.2, 1))
        let shaded = try compare(scene(material, sun: sun), apart: 10)
        #expect(shaded.pixels != (try Self.backends().metal.snapshot(scene(material))).pixels)
    }

    /// What's drawn as wires still casts its whole shadow, and so does what's in the next frame.
    @Test func shadowsArentWires() throws {
        var sun = LightDescriptor(kind: .directional, intensity: 800, castsShadow: true)
        sun.shadowMaximumDistance = 12
        let material = MaterialDescriptor.lambert(diffuse: SIMD4(0.9, 0.4, 0.2, 1)), commands = scene(material, sun: sun)
        var wires = material
        wires.isWireframe = true
        let backends = try Self.backends()
        for snapshot in [backends.metal.snapshot, backends.opengl.snapshot] as [(RecordedCommandBuffer) throws -> ImageBuffer] {
            let plain = scene(material)
            _ = try snapshot(plain)
            let first = try snapshot(commands)
            _ = try snapshot(scene(wires))
            #expect(try snapshot(commands).pixels == first.pixels)
        }
    }

    @Test func drawsManySamples() throws {
        let target = RenderTargetDescriptor(width: Self.size, height: Self.size, clearColor: SIMD4(0.1, 0.2, 0.3, 1), sampleCount: 4)
        try compare(scene(.lambert(diffuse: SIMD4(0.9, 0.4, 0.2, 1)), target: target), apart: 15)
    }

    /// Linear light with what's brightest spread, on a tone curve; and a program's own pass after.
    @Test func finishesFrames() throws {
        var target = RenderTargetDescriptor(width: Self.size, height: Self.size, clearColor: SIMD4(0.02, 0.04, 0.09, 1), colorSpace: .linear)
        target.finish = FrameFinish(bloom: .init(strength: 0.5, threshold: 0.4), toneCurve: ToneCurve())
        var bright = MaterialDescriptor.lambert(diffuse: SIMD4(0.9, 0.4, 0.2, 1))
        bright.emission = .color(SIMD4(2, 1, 0.5, 1))
        try compare(scene(bright, target: target), mean: 0.5, apart: 10)
        target = RenderTargetDescriptor(width: Self.size, height: Self.size, clearColor: SIMD4(0.1, 0.2, 0.3, 1))
        target.postProcess = PostProcessPass(source: """
            vec4 postProcess(vec2 uv) {
                vec4 color = texture(u_sourceColor, vec2(uv.x, 1.0 - uv.y));
                return vec4(color.rg * uv.y, texture(u_sourceDepth, uv).r, 1.0);
            }
            """)
        try compare(scene(bright, target: target))
    }

    @Test func drawsCameraEffects() throws {
        func frame(_ change: (inout CameraEffects) -> Void) -> RecordedCommandBuffer {
            var effects = CameraEffects()
            change(&effects)
            var target = RenderTargetDescriptor(width: Self.size, height: Self.size, clearColor: SIMD4(0.1, 0.2, 0.3, 1))
            target.finish = FrameFinish(camera: effects)
            return scene(.lambert(diffuse: SIMD4(0.9, 0.4, 0.2, 1)), target: target)
        }
        // Nothing to do leaves the picture as it was.
        let plain = try compare(scene(.lambert(diffuse: SIMD4(0.9, 0.4, 0.2, 1))))
        let untouched = try compare(frame { _ in })
        let off = zip(plain.pixels, untouched.pixels).map { abs(Int($0) - Int($1)) }
        #expect(Double(off.reduce(0, +)) / Double(off.count) < 0.3)
        try compare(frame { $0.contrast = 0.5; $0.saturation = 0.5; $0.whiteBalanceTemperature = 0.5; $0.vignettingPower = 1 })
        try compare(frame { $0.colorFringeStrength = 3; $0.grainIntensity = 1; $0.grainScale = 1.5 })
        // A cube of colours whose red and blue are the other way round.
        var colors: [UInt8] = []
        for green in 0..<8 {
            for column in 0..<64 {
                let red = column % 8, blue = column / 8
                colors += [UInt8(blue * 36), UInt8(green * 36), UInt8(red * 36), 255]
            }
        }
        let cube = ImageBuffer(width: 64, height: 8, format: .rgba8, pixels: colors)
        try compare(frame { $0.colorGrading = cube })
        try compare(frame {
            $0.wantsHDR = true
            $0.wantsExposureAdaptation = false
            $0.exposureOffset = 1
            $0.whitePoint = 2
            $0.bloomIntensity = 0.5
            $0.bloomThreshold = 0.3
            $0.bloomIterationCount = 2
        })
        // Frame after frame, the exposure goes the same way.
        let adapting = frame {
            $0.wantsHDR = true
            $0.exposureAdaptationDarkeningSpeedFactor = 20
            $0.exposureAdaptationBrighteningSpeedFactor = 20
        }
        let first = try compare(adapting)
        for _ in 0..<20 { try compare(adapting) }
        #expect(try compare(adapting).pixels != first.pixels)
    }

    @Test func runsShaderModifiers() throws {
        var material = MaterialDescriptor.lambert(diffuse: SIMD4(0.9, 0.4, 0.2, 1))
        material.shaderModifiers[.geometry] = "_geometry.position.xyz *= 1.0 + 0.2 * sin(_geometry.position.y * 6.0);"
        material.shaderModifiers[.surface] = "_surface.diffuse.g = mod(_surface.diffuseTexcoord.x * 5.0, 1.0);"
        try compare(scene(material), apart: 10)
    }

    /// A target of another size, and one after the other.
    @Test func changesSize() throws {
        for (width, height) in [(33, 70), (128, 20), (33, 70)] {
            try compare(scene(.lambert(diffuse: SIMD4(0.9, 0.4, 0.2, 1)),
                              target: RenderTargetDescriptor(width: width, height: height, clearColor: SIMD4(0.1, 0.2, 0.3, 1))), apart: 15)
        }
    }

    @Test func refusesNoSize() throws {
        let metal = try Self.backends().metal
        #expect(throws: RenderError.targetUnavailable) { try metal.snapshot(RecordedCommandBuffer(target: RenderTargetDescriptor(width: 0, height: 4))) }
    }

    /// Everything's let go of with the backend, and another begins as the first did.
    @Test func startsAgain() throws {
        let commands = scene(.lambert(diffuse: SIMD4(0.9, 0.4, 0.2, 1)))
        let first = try MetalRenderBackend().snapshot(commands), second = try MetalRenderBackend().snapshot(commands)
        #expect(first.pixels == second.pixels)
    }
}
#endif
