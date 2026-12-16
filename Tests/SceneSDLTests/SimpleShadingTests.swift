import Foundation
import Testing
import SceneCore
@testable import SceneGL
import SceneSDL
import SDL3Swift

/// Whether a window can be opened here: not on a headless build machine.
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

/// `OpenGLRenderer.Shading.simple` against full shading on OpenGL 3.3: on OpenGL 3.3 too, and on OpenGL ES 2.0 where
/// there's a context to be had, which `SCENE_REQUIRE_GLES2_TESTS=1` makes a failure not to be.
@Suite(.serialized, .enabled("Needs a display") { try await canOpenWindow() })
@MainActor
struct SimpleShadingTests {

    private static let size = 96

    /// A ball of small triangles, so light at its vertices is nearly light at its pixels.
    private static let ball: MeshBuffer = {
        let columns = 96, rows = 64
        var points: [SIMD3<Float>] = [], uvs: [SIMD2<Float>] = [], colors: [SIMD4<Float>] = [], indices: [Int] = []
        for row in 0...rows {
            for column in 0...columns {
                let u = Float(column) / Float(columns), v = Float(row) / Float(rows)
                let around = Double(u) * 2 * .pi, down = Double(v) * .pi
                points.append(SIMD3(Float(sin(down) * sin(around)), Float(cos(down)), Float(sin(down) * cos(around))))
                uvs.append(SIMD2(u, v))
                colors.append(SIMD4(1, 0.5 + 0.5 * v, 1, 1))
            }
        }
        let stride = columns + 1
        for row in 0..<rows {
            for column in 0..<columns {
                let a = row * stride + column
                indices += [a, a + stride, a + 1, a + 1, a + stride, a + stride + 1]
            }
        }
        return MeshBuffer(vertexCount: points.count, streams: [
            VertexStream(semantic: .position, vectors: points), VertexStream(semantic: .normal, vectors: points),
            VertexStream(semantic: .textureCoordinate(0), vectors: uvs), VertexStream(semantic: .color, vectors: colors),
        ], indices: IndexBuffer(indices), submeshes: [Submesh(range: 0..<indices.count, materialIndex: 0)])
    }()

    private static let checks = ImageBuffer(width: 4, height: 4, format: .rgba8, pixels: (0..<16).flatMap { i -> [UInt8] in
        (i + i / 4) % 2 == 0 ? [255, 64, 32, 255] : [32, 200, 255, 128]
    })

    /// What draws with full shading, then what simple shading is tried on. They're kept for the suite, as Apple's software
    /// renderer takes many seconds to make a context's first use of a program ready.
    private static var shared: (full: SDLOffscreenRenderBackend, simple: [(String, SDLOffscreenRenderBackend)])?

    private static func backends() throws -> (full: SDLOffscreenRenderBackend, simple: [(String, SDLOffscreenRenderBackend)]) {
        if let shared { return shared }
        var simple = [("OpenGL 3.3", try SDLOffscreenRenderBackend(shading: .simple))]
        do {
            simple.append(("OpenGL ES 2.0", try SDLOffscreenRenderBackend(profile: .es2, shading: .simple)))
        } catch {
            if ProcessInfo.processInfo.environment["SCENE_REQUIRE_GLES2_TESTS"] == "1" { throw error }
        }
        let made = (full: try SDLOffscreenRenderBackend(), simple: simple)
        shared = made
        return made
    }

    /// Checks that balls drawn with simple shading are as full shading draws them, within a mean difference a channel.
    private func compare(_ material: MaterialDescriptor, lights: [LightInstance], within limit: Double, colorSpace: RenderTargetDescriptor.ColorSpace = .display,
                         transform: Matrix4x4 = .identity, _ name: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let target = RenderTargetDescriptor(width: Self.size, height: Self.size, clearColor: SIMD4(0.2, 0.2, 0.2, 1), colorSpace: colorSpace)
        var commands = RecordedCommandBuffer(target: target)
        let camera = CameraDescriptor(fieldOfView: 40, zNear: 1, zFar: 100)
        commands.setCamera(CameraUniforms(viewMatrix: Matrix4x4(translation: SIMD3(0, 0, -4)), projectionMatrix: camera.projectionMatrix(aspectRatio: 1)))
        commands.setLights(lights)
        commands.drawImmediate(Self.ball, materials: [material], transform: transform)
        let backends = try Self.backends(), full = try backends.full.snapshot(commands)
        // Something's drawn, or they'd be alike for nothing.
        #expect(Set(full.pixels).count > 2, "\(name)", sourceLocation: sourceLocation)
        for (kind, backend) in backends.simple {
            let simple = try backend.snapshot(commands)
            #expect(backend.renderer.shaderModifierErrors.isEmpty, sourceLocation: sourceLocation)
            let error = zip(full.pixels, simple.pixels).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
            let mean = Double(error) / Double(full.pixels.count)
            #expect(mean < limit, "\(name), \(kind): \(mean)", sourceLocation: sourceLocation)
        }
    }

    private static let ambient = LightInstance(light: LightDescriptor(kind: .ambient, intensity: 200), worldTransform: .identity)
    /// From the right, above and in front.
    private static let sun = LightInstance(
        light: LightDescriptor(kind: .directional, color: SIMD3(1, 0.9, 0.7), intensity: 800),
        worldTransform: Matrix4x4(rotation: Quaternion(turning: SIMD3(0, 0, -1), to: SIMD3<Float>(-0.57735, -0.57735, -0.57735))))

    private static func lamp(_ kind: LightDescriptor.Kind, _ model: LightDescriptor.FalloffModel, end: Float = 0) -> LightInstance {
        LightInstance(light: LightDescriptor(kind: kind, intensity: 1500, attenuationStartDistance: 0.5, attenuationEndDistance: end,
                                             spotInnerAngle: 20, spotOuterAngle: 50, falloffModel: model),
                      worldTransform: Matrix4x4(translation: SIMD3(0.3, 0.2, 3)))
    }

    @Test func drawsEachLightingModel() throws {
        let lights = [Self.ambient, Self.sun]
        try compare(.unlit(color: SIMD4(0.9, 0.4, 0.2, 1)), lights: lights, within: 0.5, "unlit")
        try compare(.lambert(diffuse: SIMD4(0.9, 0.4, 0.2, 1)), lights: lights, within: 0.5, "lambert")
        var blinn = MaterialDescriptor(lightingModel: .blinn)
        blinn.diffuse = .color(SIMD4(0.2, 0.3, 0.8, 1))
        blinn.specular = .color(SIMD4(1, 1, 1, 1))
        blinn.shininess = 0.25
        try compare(blinn, lights: lights, within: 0.5, "blinn")
        blinn.emission = .color(SIMD4(0.1, 0.2, 0, 1))
        try compare(blinn, lights: lights, within: 0.5, "emission")
    }

    @Test func drawsEveryKindOfLight() throws {
        var material = MaterialDescriptor(lightingModel: .blinn)
        material.diffuse = .color(SIMD4(0.6, 0.6, 0.6, 1))
        material.specular = .color(SIMD4(0.5, 0.5, 0.5, 1))
        material.shininess = 0.2
        let curves: [LightDescriptor.SpotFalloff] = [.none, .linear, .exponential, .cosine, .smoothCubic]
        var models: [(LightDescriptor.FalloffModel, Float)] = [(.legacy, 0), (.legacy, 6), (.inverseSquare, 0), (.inverseSquare, 6), (.windowed, 6)]
        models += curves.map { (.reciprocal(constant: 0.5, linear: 0.1, quadratic: 0.05, spot: $0), 0) }
        for (model, end) in models {
            try compare(material, lights: [Self.ambient, Self.lamp(.spot, model, end: end)], within: 1, "spot \(model)")
        }
        for (model, end) in models.prefix(6) {
            try compare(material, lights: [Self.ambient, Self.lamp(.omni, model, end: end)], within: 1, "omni \(model)")
        }
    }

    @Test func drawsTexturesTransparencyAndMasks() throws {
        let sampler = TextureSampler(minificationFilter: .nearest, magnificationFilter: .nearest)
        var material = MaterialDescriptor(lightingModel: .lambert)
        material.diffuse = MaterialProperty(.texture(.image(Self.checks)), sampler: sampler,
                                            contentsTransform: Matrix4x4(scale: SIMD3(4, 2, 1)))
        let lights = [Self.ambient, Self.sun]
        material.alphaMode = .opaque
        try compare(material, lights: lights, within: 0.5, "opaque")
        material.alphaMode = .blend
        try compare(material, lights: lights, within: 0.5, "blended")
        material.transparency = 0.5
        try compare(material, lights: lights, within: 0.5, "half opaque")
        material.transparency = 1
        material.alphaMode = .mask(cutoff: 0.75)
        try compare(material, lights: lights, within: 0.5, "masked")
        // Linear colours, written as sRGB.
        material.alphaMode = .opaque
        try compare(material, lights: lights, within: 2, colorSpace: .linear, "linear")
    }

    /// Inside out, so its far side's back is seen and lit, and mirrored, which turns its triangles round but not its sides.
    @Test func lightsTheSideThatIsSeen() throws {
        var material = MaterialDescriptor.lambert(diffuse: SIMD4(0.9, 0.4, 0.2, 1))
        material.cullMode = .front
        try compare(material, lights: [Self.ambient, Self.sun], within: 0.5, "fronts left out")
        material.isDoubleSided = true
        try compare(material, lights: [Self.ambient, Self.sun], within: 0.5, "both sides")
        try compare(material, lights: [Self.ambient, Self.sun], within: 0.5, transform: Matrix4x4(scale: SIMD3(-1, 1, 1)), "mirrored")
        // The front half cut away by the near plane: the inside of the back half.
        try compare(material, lights: [Self.ambient, Self.sun, Self.lamp(.omni, .reciprocal(constant: 1, linear: 0, quadratic: 0, spot: .none))],
                    within: 1, transform: Matrix4x4(translation: SIMD3(0, 0, 3.4)), "inside")
    }

    @Test func runsAFragmentModifier() throws {
        var material = MaterialDescriptor.lambert(diffuse: SIMD4(0.9, 0.4, 0.2, 1))
        material.shaderModifiers[.fragment] = """
            #pragma arguments
            vec3 haze;
            #pragma body
            float away = length(v_worldPosition - u_cameraPosition);
            _output.color.rgb = mix(_output.color.rgb, haze, clamp((away - 3.0) / 1.0, 0.0, 1.0));
            """
        material.shaderUniforms["haze"] = .vector3(SIMD3(0.2, 0.4, 1))
        try compare(material, lights: [Self.ambient, Self.sun], within: 0.5, "haze")
    }

    /// A modifier that doesn't compile is left out, rather than the surface.
    @Test func drawsWithoutAModifierThatDoesNotCompile() throws {
        let backend = try SDLOffscreenRenderBackend(shading: .simple)
        var material = MaterialDescriptor.unlit(color: SIMD4(0, 1, 0, 1))
        material.shaderModifiers[.fragment] = "_output.color.rgb = noSuchThing;"
        var commands = RecordedCommandBuffer(target: RenderTargetDescriptor(width: 8, height: 8, clearColor: SIMD4(0, 0, 0, 1), colorSpace: .display))
        commands.setCamera(CameraUniforms(viewMatrix: .identity, projectionMatrix: .identity))
        commands.drawImmediate(Self.ball, materials: [material], transform: .identity)
        let image = try backend.snapshot(commands)
        let centre = 4 * image.bytesPerRow + 4 * 4
        #expect(image.pixels[centre + 1] > 120 && image.pixels[centre] == 0)
        #expect(backend.renderer.shaderModifierErrors.count == 1)
    }

    /// The programs hold nothing to branch or loop on, which the hardware they're for can't do.
    @Test func programsAreStraightLines() {
        var key = GLSimpleShaders.Key(isLit: true, hasHighlights: true, isTwoSided: true, hasEmission: true, textureChannel: 0, isLinear: true)
        key.lights = [.ambient, .directional, .omni(.reciprocal), .omni(.legacy), .spot(.reciprocal, .exponential), .spot(.windowed, .none)]
        for source in [GLSimpleShaders.vertex(key), GLSimpleShaders.fragment(key)] {
            for word in ["if (", "for (", "while (", "dFdx", "fwidth"] { #expect(!source.contains(word), "\(word)") }
        }
    }

    /// Eight lights unless they're more than a vertex program has room for.
    @Test func takesTheLightsThereIsRoomFor() {
        #expect(GLSimpleShaders.lightCount(Array(repeating: .directional, count: 12)) == 8)
        let spots = GLSimpleShaders.lightCount(Array(repeating: .spot(.reciprocal, .linear), count: 8))
        #expect(spots >= 3 && spots < 8, "\(spots)")
        #expect(GLSimpleShaders.lightCount([]) == 0)
    }
}
