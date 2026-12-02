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
}
