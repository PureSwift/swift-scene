import Foundation
import Testing
import SceneSCN
import SceneCore
import SceneGraph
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

/// Draws SceneKit scenes through SceneGraph's renderer and the OpenGL backend.
@Suite(.serialized, .enabled("Needs a display") { try await canOpenWindow() })
@MainActor
struct SceneSCNRenderTests {

    private func pixel(_ image: ImageBuffer, x: Int, y: Int) -> SIMD4<UInt8> {
        let p = y * image.bytesPerRow + x * 4
        return SIMD4(image.pixels[p], image.pixels[p + 1], image.pixels[p + 2], image.pixels[p + 3])
    }

    /// A scene seen by an orthographic camera 2 units high, looking down -z from z = 5.
    private func makeScene() -> (SCNScene, SCNNode) {
        let scene = SCNScene()
        let camera = SCNCamera()
        camera.usesOrthographicProjection = true
        camera.orthographicScale = 1
        camera.zNear = 0.1
        camera.zFar = 10
        let cameraNode = SCNNode()
        cameraNode.camera = camera
        cameraNode.simdPosition = SIMD3(0, 0, 5)
        scene.rootNode.addChildNode(cameraNode)
        return (scene, cameraNode)
    }

    private func render(_ scene: SCNScene, pointOfView: SCNNode) throws -> ImageBuffer {
        let backend = try SDLRenderBackend(title: "test", width: 64, height: 64, sampleCount: 0, isResizable: false, isHidden: true)
        let renderer = SceneRenderer(backend: backend, scene: scene.sceneGraphScene)
        renderer.pointOfView = pointOfView.sceneGraphNode
        let target = RenderTargetDescriptor(width: 64, height: 64, clearColor: SIMD4(0, 0, 0, 1))
        var commands = RecordedCommandBuffer(target: target)
        renderer.encode(scene.sceneGraphScene, target: target, into: &commands)
        return try backend.snapshot(commands)
    }

    /// A 2 × 2 plane of one unlit colour.
    private func plane(_ color: SIMD4<Float>) -> SCNNode {
        let plane = SCNPlane(width: 2, height: 2)
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = color
        plane.materials = [material]
        return SCNNode(geometry: plane)
    }

    @Test func sceneKitShaderModifierRunsWithFrameTimeAndMetalTypes() throws {
        let (scene, camera) = makeScene()
        let node = plane(SIMD4(1, 1, 1, 1))
        node.simdPosition = SIMD3(0.5, 0, 0)
        // As SceneKit's water: world space from scn_node, time from scn_frame, Metal's type names.
        node.geometry?.firstMaterial?.shaderModifiers = [.geometry: """
            float4 world = scn_node.modelTransform * _geometry.position;
            float t = scn_frame.time;
            _geometry.position.x += t - world.x * 0.0;
            """]
        scene.rootNode.addChildNode(node)
        scene.sceneGraphScene.update(by: .milliseconds(500))
        let image = try render(scene, pointOfView: camera)
        // Placed at x 0.5 and moved by the half second: the plane covers x 0…2, the right half of the view.
        #expect(pixel(image, x: 8, y: 32) == SIMD4(0, 0, 0, 255))
        #expect(pixel(image, x: 56, y: 32) == SIMD4(255, 255, 255, 255))
    }

    @Test func renderingOrderDrawsLaterOrdersOverEarlier() throws {
        let (scene, camera) = makeScene()
        let red = plane(SIMD4(1, 0, 0, 1)), green = plane(SIMD4(0, 1, 0, 1))
        red.renderingOrder = 1
        // Green is added last but drawn first; at the same depth red is drawn over it.
        scene.rootNode.addChildNode(red)
        scene.rootNode.addChildNode(green)
        #expect(pixel(try render(scene, pointOfView: camera), x: 32, y: 32) == SIMD4(255, 0, 0, 255))
        red.renderingOrder = 0
        #expect(pixel(try render(scene, pointOfView: camera), x: 32, y: 32) == SIMD4(0, 255, 0, 255))
    }

    /// A white wall filling the view, and a small square a unit in front of it that a directional light, shining
    /// back and to the right, casts onto the middle of the wall.
    private func makeShadowScene(casterX: Float) -> (scene: SCNScene, camera: SCNNode, light: SCNLight, caster: SCNNode) {
        let (scene, camera) = makeScene()
        func square(_ size: CGFloat) -> SCNNode {
            let plane = SCNPlane(width: size, height: size)
            let material = SCNMaterial()
            material.lightingModel = .lambert
            material.diffuse.contents = SIMD4<Float>(1, 1, 1, 1)
            plane.materials = [material]
            return SCNNode(geometry: plane)
        }
        scene.rootNode.addChildNode(square(2))
        let caster = square(0.4)
        caster.simdPosition = SIMD3(casterX, 0, 1)
        scene.rootNode.addChildNode(caster)
        let light = SCNLight()
        light.type = .directional
        light.castsShadow = true
        let lightNode = SCNNode()
        lightNode.light = light
        lightNode.simdPosition = SIMD3(casterX, 0, 1)
        scene.rootNode.addChildNode(lightNode)
        lightNode.look(at: SCNVector3(0, 0, 0))
        return (scene, camera, light, caster)
    }

    @Test func shadowsTakeTheirLightsColorAndTheirNodesSay() throws {
        let (scene, camera, light, caster) = makeShadowScene(casterX: -0.6)
        var image = try render(scene, pointOfView: camera)
        let lit = Int(pixel(image, x: 56, y: 32).x)
        #expect(lit > 150)
        // Black by default: no light at all in the shadow.
        #expect(pixel(image, x: 32, y: 32).x < 8)
        // Half transparent: half the light.
        light.shadowColor = SIMD4<Float>(0, 0, 0, 0.5)
        image = try render(scene, pointOfView: camera)
        let half = Int(pixel(image, x: 32, y: 32).x)
        #expect(half > lit / 3 && half < lit * 9 / 10, "\(half) in the shadow, \(lit) in the light")
        #expect(abs(Int(pixel(image, x: 56, y: 32).x) - lit) <= 2)
        // Nothing casts it.
        light.shadowColor = SIMD4<Float>(0, 0, 0, 1)
        caster.castsShadow = false
        image = try render(scene, pointOfView: camera)
        #expect(abs(Int(pixel(image, x: 32, y: 32).x) - lit) <= 2)
    }

    @Test func castersOutOfViewCastShadowsIntoIt() throws {
        // The view ends at x -1; the square reaches no nearer than -1.3.
        let (scene, camera, _, caster) = makeShadowScene(casterX: -1.5)
        var image = try render(scene, pointOfView: camera)
        let lit = Int(pixel(image, x: 56, y: 32).x)
        #expect(lit > 100)
        #expect(pixel(image, x: 32, y: 32).x < 8)
        caster.castsShadow = false
        image = try render(scene, pointOfView: camera)
        #expect(abs(Int(pixel(image, x: 32, y: 32).x) - lit) <= 2)
    }

    @Test func particlesDrawAsCameraFacingQuads() throws {
        let (scene, camera) = makeScene()
        let system = SCNParticleSystem()
        system.birthRate = 50
        system.particleLifeSpan = 100
        system.particleSize = 1
        system.particleColor = SIMD4<Float>(1, 1, 1, 1)
        let node = SCNNode()
        node.addParticleSystem(system)
        scene.rootNode.addChildNode(node)
        scene.sceneGraphScene.update(by: .milliseconds(100))
        // Added: a white square 1 across, a quarter of the 2-unit view, in the middle.
        var image = try render(scene, pointOfView: camera)
        #expect(pixel(image, x: 32, y: 32) == SIMD4(255, 255, 255, 255))
        #expect(pixel(image, x: 4, y: 32) == SIMD4(0, 0, 0, 255))
        // Blended over black at half opacity.
        system.blendMode = .alpha
        system.propertyControllers = [.opacity: SCNParticlePropertyController(animation: {
            let fade = CABasicAnimation()
            fade.fromValue = 0.5
            fade.toValue = 0.5
            return fade
        }())]
        system.reset()
        scene.sceneGraphScene.update(by: .milliseconds(30))
        image = try render(scene, pointOfView: camera)
        #expect((120...136).contains(pixel(image, x: 32, y: 32).x))
    }

    @Test func litParticlesTakeTheLightOnTheSideTheEyeSees() throws {
        let (scene, camera) = makeScene()
        let system = SCNParticleSystem()
        system.birthRate = 50
        system.particleLifeSpan = 100
        system.particleSize = 1
        system.particleColor = SIMD4<Float>(1, 1, 1, 1)
        system.blendMode = .replace
        let node = SCNNode()
        node.addParticleSystem(system)
        scene.rootNode.addChildNode(node)
        // A red light shining down -z, from the eye's side.
        let light = SCNLight()
        light.type = .directional
        light.color = SIMD4<Float>(1, 0, 0, 1)
        let lightNode = SCNNode()
        lightNode.light = light
        scene.rootNode.addChildNode(lightNode)
        scene.sceneGraphScene.update(by: .milliseconds(100))

        // Unlit, the particles show their own white.
        var image = try render(scene, pointOfView: camera)
        #expect(pixel(image, x: 32, y: 32) == SIMD4(255, 255, 255, 255))
        // Lit from the front, red.
        system.isLightingEnabled = true
        image = try render(scene, pointOfView: camera)
        let front = pixel(image, x: 32, y: 32)
        #expect(front.x > 100 && front.y < 20 && front.z < 20)
        // Lit from behind, the side seen is dark.
        lightNode.simdEulerAngles = SIMD3(0, .pi, 0)
        image = try render(scene, pointOfView: camera)
        #expect(pixel(image, x: 32, y: 32).x < front.x / 4)
    }

    @Test func viewsDrawOffscreenAtTheirPixelSizeWithMultisampling() throws {
        let (scene, camera) = makeScene()
        // A triangle's slanted edge, to show multisampling's in-between colours.
        let triangle = SCNGeometry(
            sources: [SCNGeometrySource(vertices: [SCNVector3(-1, -1, 0), SCNVector3(1, -1, 0), SCNVector3(1, 1, 0)])],
            elements: [SCNGeometryElement(indices: [UInt16(0), 1, 2], primitiveType: .triangles)]
        )
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = SIMD4<Float>(1, 1, 1, 1)
        triangle.materials = [material]
        scene.rootNode.addChildNode(SCNNode(geometry: triangle))
        let view = SCNView(frame: CGRect(x: 0, y: 0, width: 24, height: 24))
        view.contentScaleFactor = 2
        view.scene = scene
        view.pointOfView = camera
        view.backgroundColor = SIMD4<Float>(0, 0, 0, 1)
        let sharp = try #require(view.renderFrame())
        #expect(sharp.width == 48 && sharp.height == 48)
        // Rows from the top: white below the diagonal on the right, black above it on the left.
        #expect(pixel(sharp, x: 44, y: 44) == SIMD4(255, 255, 255, 255))
        #expect(pixel(sharp, x: 4, y: 4) == SIMD4(0, 0, 0, 255))
        let edgeColors = { (image: ImageBuffer) in
            Set((0..<image.width).map { self.pixel(image, x: $0, y: image.height - 1 - $0).x })
        }
        #expect(edgeColors(sharp).isSubset(of: [0, 255]))
        view.antialiasingMode = .multisampling4X
        let smooth = try #require(view.renderFrame())
        #expect(edgeColors(smooth).contains { $0 > 0 && $0 < 255 })
        // A new size makes a new framebuffer.
        view.frame.size = CGSize(width: 10, height: 20)
        let resized = try #require(view.renderFrame())
        #expect(resized.width == 20 && resized.height == 40)
    }

    @Test func renderersSnapshotTheSceneAtAnySize() throws {
        let (scene, camera) = makeScene()
        scene.rootNode.addChildNode(plane(SIMD4(0, 1, 0, 1)))
        scene.background.contents = SIMD4<Float>(0, 0, 1, 1)
        let renderer = SCNRenderer(device: nil, options: nil)
        renderer.scene = scene
        renderer.pointOfView = camera
        let image = try #require(renderer.snapshot(atTime: 0, with: CGSize(width: 40, height: 20), antialiasingMode: .none))
        #expect(image.width == 40 && image.height == 20)
        // The plane fills the middle; the scene's background is either side, as the view is wider than tall.
        #expect(pixel(image, x: 20, y: 10) == SIMD4(0, 255, 0, 255))
        #expect(pixel(image, x: 1, y: 10) == SIMD4(0, 0, 255, 255))
    }
}
