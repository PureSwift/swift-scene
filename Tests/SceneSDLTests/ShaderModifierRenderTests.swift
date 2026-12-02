import Foundation
import Testing
import SceneCore
import SceneSDL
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

@Suite(.serialized, .enabled("Needs a display") { try await canOpenWindow() })
@MainActor
struct ShaderModifierRenderTests {

    private func makeBackend() throws -> SDLRenderBackend {
        try SDLRenderBackend(title: "test", width: 64, height: 64, sampleCount: 0, isResizable: false, isHidden: true)
    }

    /// A unit quad facing +z at the origin.
    private let quad = MeshBuffer(
        vertexCount: 4,
        streams: [
            VertexStream(semantic: .position, vectors: [SIMD3<Float>(-1, -1, 0), SIMD3(1, -1, 0), SIMD3(1, 1, 0), SIMD3(-1, 1, 0)]),
            VertexStream(semantic: .textureCoordinate(0), vectors: [SIMD2<Float>(0, 1), SIMD2(1, 1), SIMD2(1, 0), SIMD2(0, 0)]),
        ],
        indices: IndexBuffer([0, 1, 2, 0, 2, 3]),
        submeshes: [Submesh(range: 0..<6, materialIndex: 0)]
    )

    private func pixel(_ image: ImageBuffer, x: Int, y: Int) -> SIMD4<UInt8> {
        let p = y * image.bytesPerRow + x * 4
        return SIMD4(image.pixels[p], image.pixels[p + 1], image.pixels[p + 2], image.pixels[p + 3])
    }

    /// Draws the quad full screen with each material in turn, over black.
    private func render(_ backend: SDLRenderBackend, _ materials: [MaterialDescriptor], lights: [LightInstance] = []) throws -> ImageBuffer {
        var commands = RecordedCommandBuffer(target: RenderTargetDescriptor(width: 64, height: 64, clearColor: SIMD4(0, 0, 0, 1)))
        commands.setCamera(CameraUniforms(viewMatrix: .identity, projectionMatrix: .identity))
        commands.setLights(lights)
        for material in materials {
            commands.drawImmediate(quad, materials: [material], transform: .identity)
        }
        return try backend.snapshot(commands)
    }

    @Test func geometryModifierMovesVertices() throws {
        let backend = try makeBackend()
        var material = MaterialDescriptor.unlit(color: SIMD4(1, 1, 1, 1))
        material.shaderModifiers[.geometry] = "_geometry.position.x += 1.0;"
        let image = try render(backend, [material])
        // Shifted right by half the screen: the left half stays clear.
        #expect(pixel(image, x: 8, y: 32) == SIMD4(0, 0, 0, 255))
        #expect(pixel(image, x: 56, y: 32) == SIMD4(255, 255, 255, 255))
    }

    @Test func surfaceModifierReplacesDiffuse() throws {
        let backend = try makeBackend()
        var material = MaterialDescriptor.unlit(color: SIMD4(1, 1, 1, 1))
        material.shaderModifiers[.surface] = "_surface.diffuse = vec4(1.0, 0.0, 0.0, 1.0);"
        #expect(pixel(try render(backend, [material]), x: 32, y: 32) == SIMD4(255, 0, 0, 255))
    }

    @Test func lightingModelModifierReplacesEachLightsContribution() throws {
        let backend = try makeBackend()
        var material = MaterialDescriptor.lambert(diffuse: SIMD4(1, 1, 1, 1))
        material.ambient = .color(SIMD4(0, 0, 0, 1))
        material.shaderModifiers[.lightingModel] = "_lightingContribution.diffuse += vec3(0.0, 0.5, 0.0);"
        let light = LightInstance(light: LightDescriptor(kind: .directional, intensity: 1000), worldTransform: .identity)
        // Called once per light, whatever its intensity.
        #expect(pixel(try render(backend, [material], lights: [light]), x: 32, y: 32) == SIMD4(0, 186, 0, 255))
        #expect(pixel(try render(backend, [material], lights: [light, light]), x: 32, y: 32) == SIMD4(0, 255, 0, 255))
    }

    @Test func fragmentModifierSeesLinearOutput() throws {
        let backend = try makeBackend()
        var material = MaterialDescriptor.unlit(color: SIMD4(0.5, 0.5, 0.5, 1))
        material.shaderModifiers[.fragment] = "_output.color.rgb = vec3(1.0) - _output.color.rgb;"
        // 1 - 0.5 in linear light, encoded as sRGB afterwards.
        #expect(pixel(try render(backend, [material]), x: 32, y: 32) == SIMD4(186, 186, 186, 255))
    }

    @Test func argumentsAreSetFromShaderUniforms() throws {
        let backend = try makeBackend()
        var material = MaterialDescriptor.unlit(color: SIMD4(1, 1, 1, 1))
        material.shaderModifiers[.fragment] = """
        #pragma arguments
        vec4 tint;
        float strength;
        #pragma body
        _output.color = tint * strength;
        """
        material.shaderUniforms = ["tint": .vector4(SIMD4(1, 1, 0, 1)), "strength": .float(1)]
        var other = material
        other.shaderUniforms["tint"] = .vector4(SIMD4(0, 1, 1, 1))
        #expect(pixel(try render(backend, [material]), x: 32, y: 32) == SIMD4(255, 255, 0, 255))
        // Two materials sharing one program each get their own values.
        #expect(pixel(try render(backend, [material, other]), x: 32, y: 32) == SIMD4(0, 255, 255, 255))
    }

    @Test func invalidSnippetIsSkippedAndReported() throws {
        let backend = try makeBackend()
        var material = MaterialDescriptor.unlit(color: SIMD4(1, 1, 1, 1))
        material.shaderModifiers[.fragment] = "_output.color = notDeclared;"
        #expect(pixel(try render(backend, [material]), x: 32, y: 32) == SIMD4(0, 0, 0, 255))
        #expect(backend.renderer.shaderModifierErrors[material.shaderModifiers] != nil)
        #expect(throws: GLError.self) { try backend.renderer.prepareShaderModifiers(material.shaderModifiers) }
        // A valid draw in the same frame is unaffected.
        let image = try render(backend, [material, .unlit(color: SIMD4(0, 1, 0, 1))])
        #expect(pixel(image, x: 32, y: 32) == SIMD4(0, 255, 0, 255))
    }

    @Test func standardAndModifiedProgramsShareTheFramesCamera() throws {
        let backend = try makeBackend()
        var modified = MaterialDescriptor.unlit(color: SIMD4(1, 1, 1, 1))
        modified.shaderModifiers[.geometry] = "_geometry.position.x += 1.0;"
        modified.shaderModifiers[.fragment] = "_output.color = vec4(0.0, 0.0, 1.0, 1.0);"
        var commands = RecordedCommandBuffer(target: RenderTargetDescriptor(width: 64, height: 64, clearColor: SIMD4(0, 0, 0, 1)))
        commands.setCamera(CameraUniforms(
            viewMatrix: .lookAt(eye: SIMD3(0, 0, 4), target: .zero, up: SIMD3(0, 1, 0)),
            projectionMatrix: .perspective(verticalFieldOfView: .pi / 3, aspectRatio: 1, near: 0.1, far: 10)
        ))
        commands.drawImmediate(quad, materials: [modified], transform: .identity)
        commands.drawImmediate(quad, materials: [.unlit(color: SIMD4(0, 1, 0, 1))], transform: .identity)
        let image = try backend.snapshot(commands)
        // The standard quad covers the middle, the modified one reaches further right, neither the far left.
        #expect(pixel(image, x: 32, y: 32) == SIMD4(0, 255, 0, 255))
        #expect(pixel(image, x: 54, y: 32) == SIMD4(0, 0, 255, 255))
        #expect(pixel(image, x: 4, y: 32) == SIMD4(0, 0, 0, 255))
    }
}
