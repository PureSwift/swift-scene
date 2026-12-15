import Foundation
import Testing
@testable import SceneReality
import SceneCore
import SceneSDL
import SDL3Swift

@Suite("Drawing a view")
@MainActor
struct ARViewTests {

    @Test("A frame sets the camera and lights, then draws opaque parts before translucent ones from the back")
    func frame() throws {
        let backend = HeadlessRenderBackend()
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 200, height: 100), backend: backend)
        let anchor = AnchorEntity(world: SIMD3(0, 0, -5))
        let camera = PerspectiveCamera()
        camera.camera.fieldOfViewInDegrees = 45
        camera.position = SIMD3(0, 0, 2)
        let light = DirectionalLight()
        let solid = ModelEntity(mesh: .generateSphere(radius: 1), materials: [SimpleMaterial(color: .red, isMetallic: false)])
        var glass = PhysicallyBasedMaterial()
        glass.blending = .transparent(opacity: 0.5)
        let near = ModelEntity(mesh: .generateSphere(radius: 0.5), materials: [glass])
        near.position = SIMD3(0, 0, 2)
        let far = ModelEntity(mesh: .generateSphere(radius: 0.5), materials: [glass])
        far.position = SIMD3(0, 0, -2)
        let hidden = ModelEntity(mesh: .generateBox(size: 1))
        hidden.isEnabled = false
        let faded = ModelEntity(mesh: .generateSphere(radius: 0.5))
        faded.components.set(OpacityComponent(opacity: 0.25))
        faded.position = SIMD3(0, 0, -1)
        anchor.addChild(near)
        anchor.addChild(solid)
        anchor.addChild(far)
        anchor.addChild(hidden)
        anchor.addChild(faded)
        anchor.addChild(light)
        let cameraAnchor = AnchorEntity()
        cameraAnchor.addChild(camera)
        view.scene.addAnchor(anchor)
        view.scene.addAnchor(cameraAnchor)

        view.renderFrame(atTime: 0)
        let frame = try #require(backend.lastFrame)
        #expect(frame.target.width == 200 && frame.target.height == 100)
        guard case .setCamera(let uniforms) = frame.commands.first else {
            Issue.record("The frame starts without a camera")
            return
        }
        #expect(close(uniforms.position, SIMD3(0, 0, 2)))
        guard case .setLights(let lights) = frame.commands[1] else {
            Issue.record("The frame has no lights")
            return
        }
        // The directional light, then the environment's stand-ins.
        #expect(lights.first?.light.kind == .directional)
        #expect(lights.count == 3)

        let draws = frame.drawCalls
        #expect(draws.count == 4)
        #expect(draws[0].material.lightingModel == .physicallyBased && !draws[0].material.isTranslucent)
        // Back to front: the far glass, the faded box, then the near glass.
        #expect(close(draws[1].worldTransform.translation, SIMD3(0, 0, -7)))
        #expect(close(draws[2].opacity, 0.25))
        #expect(close(draws[3].worldTransform.translation, SIMD3(0, 0, -3)))
        #expect(draws[1].meshKey != nil && draws[1].meshKey != draws[3].meshKey)
    }

    @Test("Without a camera entity the view looks down -z from 2 m back, as RealityKit's does; without lights the environment lights it")
    func defaults() throws {
        let backend = HeadlessRenderBackend()
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 10, height: 10), backend: backend)
        view.environment.background = .color(.white)
        view.environment.lighting.intensityExponent = 1
        let anchor = AnchorEntity()
        anchor.addChild(ModelEntity(mesh: .generateBox(size: 1)))
        view.scene.addAnchor(anchor)
        view.renderFrame(atTime: 0)
        let frame = try #require(backend.lastFrame)
        #expect(frame.target.clearColor == SIMD4(1, 1, 1, 1))
        guard case .setCamera(let uniforms) = frame.commands[0], case .setLights(let lights) = frame.commands[1] else {
            Issue.record("The frame doesn't start with a camera and lights")
            return
        }
        #expect(uniforms.viewMatrix.columns.3 == SIMD4(0, 0, -2, 1))
        #expect(view.cameraTransform.translation == SIMD3(0, 0, 2))
        #expect(lights.map(\.light.kind) == [.ambient, .directional])
        #expect(close(lights[0].light.intensity, 800))
        // A model with no materials draws in plain white.
        #expect(frame.drawCalls.first?.material.diffuse.color == SIMD4(1, 1, 1, 1))
    }

    @Test("drawFrame moves the scene on and draws into the backend's target without reading it back; renderFrame reads it")
    func drawFrame() throws {
        let backend = CountingSnapshotBackend()
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 10, height: 10), backend: backend)
        let anchor = AnchorEntity()
        let box = ModelEntity(mesh: .generateBox(size: 1))
        anchor.addChild(box)
        view.scene.addAnchor(anchor)
        box.move(to: Transform(translation: SIMD3(1, 0, 0)), relativeTo: anchor, duration: 1, timingFunction: .linear)
        try view.drawFrame(atTime: 0)
        try view.drawFrame(atTime: 0.5)
        #expect(backend.shown == 2 && backend.read == 0)
        #expect(close(box.position, SIMD3(0.5, 0, 0)))
        #expect(view.renderFrame(atTime: 1) != nil)
        #expect(backend.shown == 2 && backend.read == 1)
    }

    @Test("Lights take RealityKit's units: their defaults light as SceneKit's do")
    func lightUnits() {
        #expect(close(DirectionalLightComponent().descriptor.intensity, 1050.0, 1))
        // A point light's default, at a metre, lights as the default directional light.
        #expect(close(PointLightComponent().descriptor.intensity, 1050, 2))
        #expect(PointLightComponent().descriptor.attenuationEndDistance == 10)
        // Its angles are the cone's whole ones, and its light is gathered into it.
        #expect(SpotLightComponent().descriptor.spotOuterAngle == 60)
    }
}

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

@Suite("Drawing a view with OpenGL", .serialized, .enabled("Needs a display") { try await canOpenWindow() })
@MainActor
struct ARViewRenderTests {

    private func pixel(_ image: ImageBuffer, x: Int, y: Int) -> SIMD4<UInt8> {
        let p = y * image.bytesPerRow + x * 4
        return SIMD4(image.pixels[p], image.pixels[p + 1], image.pixels[p + 2], image.pixels[p + 3])
    }

    @Test("An unlit box in front of the camera fills the middle; the background shows around it")
    func snapshot() throws {
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 64, height: 64),
                          backend: try SDLOffscreenRenderBackend(profile: .core))
        view.environment.background = .color(.blue)
        let anchor = AnchorEntity(world: SIMD3(0, 0, -3))
        anchor.addChild(ModelEntity(mesh: .generateBox(size: 1), materials: [UnlitMaterial(color: .red)]))
        view.scene.addAnchor(anchor)
        let image = try #require(view.renderFrame(atTime: 0))
        #expect(image.width == 64 && image.height == 64)
        let middle = pixel(image, x: 32, y: 32)
        #expect(middle.x > 200 && middle.y < 40 && middle.z < 40)
        let corner = pixel(image, x: 1, y: 1)
        #expect(corner.z > 200 && corner.x < 40)

        var shot: ARView.Image?
        view.snapshot(saveToHDR: false) { shot = $0 }
        #expect(shot != nil)
        let snapshot = view.snapshot()
        #expect(snapshot.map { pixel($0, x: 32, y: 32) } == middle)
    }

    @Test("With the default, infinite, far plane, a box 20 km away is drawn")
    func farAway() throws {
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 64, height: 64),
                          backend: try SDLOffscreenRenderBackend(profile: .core))
        view.environment.background = .color(.blue)
        let anchor = AnchorEntity(world: SIMD3(0, 0, -20_000))
        anchor.addChild(ModelEntity(mesh: .generateBox(size: 4_000), materials: [UnlitMaterial(color: .red)]))
        view.scene.addAnchor(anchor)
        let middle = pixel(try #require(view.renderFrame(atTime: 0)), x: 32, y: 32)
        #expect(middle.x > 200 && middle.z < 40)
    }

    private func boxView() throws -> ARView {
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 64, height: 64),
                          backend: try SDLOffscreenRenderBackend(profile: .core))
        view.environment.background = .color(.blue)
        let anchor = AnchorEntity(world: SIMD3(0, 0, -3))
        anchor.addChild(ModelEntity(mesh: .generateBox(size: 1), materials: [UnlitMaterial(color: .red)]))
        view.scene.addAnchor(anchor)
        return view
    }

    @Test("A post-process pass changes the finished frame, with its own uniforms")
    func postProcessInverts() throws {
        let view = try boxView()
        view.renderCallbacks.postProcessPass = ARView.PostProcessEffect(source: """
        #pragma arguments
        float amount;
        #pragma body
        vec4 postProcess(vec2 uv) {
            vec4 color = texture(u_sourceColor, uv);
            return vec4(mix(color.rgb, 1.0 - color.rgb, amount), 1.0);
        }
        """, uniforms: ["amount": .float(1)])
        let image = try #require(view.renderFrame(atTime: 0))
        let middle = pixel(image, x: 32, y: 32), corner = pixel(image, x: 1, y: 1)
        // Red, whose tones are mapped, becomes cyan; blue, a plain background, becomes yellow.
        #expect(middle.x < 60 && middle.y > 200 && middle.z > 200)
        #expect(corner.x > 200 && corner.y > 200 && corner.z < 40)
    }

    @Test("A post-process pass reads depth: the box is nearer than the cleared background")
    func postProcessReadsDepth() throws {
        let view = try boxView()
        view.renderCallbacks.postProcessPass = ARView.PostProcessEffect(source: """
        vec4 postProcess(vec2 uv) {
            float depth = texture(u_sourceDepth, uv).r;
            vec4 view = u_inverseProjection * vec4(uv * 2.0 - 1.0, depth * 2.0 - 1.0, 1.0);
            float distance = -view.z / view.w;
            return depth < 1.0 ? vec4(distance / 10.0, 0.0, 0.0, 1.0) : vec4(0.0, 1.0, 0.0, 1.0);
        }
        """)
        let image = try #require(view.renderFrame(atTime: 0))
        let middle = pixel(image, x: 32, y: 32), corner = pixel(image, x: 1, y: 1)
        // The default camera is 2 m back, so the box's front face is 4.5 m away.
        #expect(abs(Int(middle.x) - 115) < 4 && middle.y == 0)
        #expect(corner.y == 255 && corner.x == 0)
    }
}

/// A backend that counts the frames it shows and the frames read back from it.
private final class CountingSnapshotBackend: SnapshotRenderBackend {
    var shown = 0
    var read = 0

    func beginFrame(target: RenderTargetDescriptor) throws(RenderError) -> RecordedCommandBuffer {
        RecordedCommandBuffer(target: target)
    }

    func endFrame(_ commands: consuming RecordedCommandBuffer) throws(RenderError) {
        shown += 1
    }

    func snapshot(_ commands: RecordedCommandBuffer) throws(RenderError) -> ImageBuffer {
        read += 1
        return ImageBuffer(width: 1, height: 1, format: .rgba8, pixels: [0, 0, 0, 255])
    }
}
