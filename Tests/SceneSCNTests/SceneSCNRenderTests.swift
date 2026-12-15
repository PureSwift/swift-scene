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

    // MARK: Environments

    /// Red, green, blue, yellow, magenta and cyan faces, each with a white corner at its top left.
    private static let faceColors: [SIMD4<UInt8>] = [
        SIMD4(255, 0, 0, 255), SIMD4(0, 255, 0, 255), SIMD4(0, 0, 255, 255),
        SIMD4(255, 255, 0, 255), SIMD4(255, 0, 255, 255), SIMD4(0, 255, 255, 255),
    ]

    private func face(_ index: Int, size: Int = 16) -> ImageBuffer {
        var pixels: [UInt8] = []
        for y in 0..<size {
            for x in 0..<size {
                let color = x < size / 4 && y < size / 4 ? SIMD4(255, 255, 255, 255) : Self.faceColors[index]
                pixels += [color.x, color.y, color.z, color.w]
            }
        }
        return ImageBuffer(width: size, height: size, format: .rgba8, pixels: pixels)
    }

    /// A scene seen from its middle, nearly a cube's face at a time.
    private func makeSkyScene() -> (SCNScene, SCNNode) {
        let scene = SCNScene()
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 88
        scene.rootNode.addChildNode(camera)
        return (scene, camera)
    }

    private func isNear(_ a: SIMD4<UInt8>, _ b: SIMD4<UInt8>, within tolerance: Int = 6) -> Bool {
        (0..<4).allSatisfy { abs(Int(a[$0]) - Int(b[$0])) <= tolerance }
    }

    @Test func cubeMapsAreSkyboxesAsSceneKitTurnsThem() throws {
        let (scene, camera) = makeSkyScene()
        let faces = (0..<6).map { face($0) }
        let column = ImageBuffer(width: 16, height: 96, format: .rgba8, pixels: faces.flatMap(\.pixels))
        // Looking along +x, −x, +y, −y, +z and −z, as Apple's SceneKit shows them.
        let views: [(SIMD3<Float>, Int)] = [
            (SIMD3(0, -.pi / 2, 0), 0), (SIMD3(0, .pi / 2, 0), 1), (SIMD3(.pi / 2, 0, 0), 2),
            (SIMD3(-.pi / 2, 0, 0), 3), (SIMD3(0, .pi, 0), 5), (SIMD3(0, 0, 0), 4),
        ]
        for contents in [faces, column] as [Any] {
            scene.background.contents = contents
            for (angles, index) in views {
                camera.simdEulerAngles = angles
                let image = try render(scene, pointOfView: camera)
                #expect(isNear(pixel(image, x: 32, y: 32), Self.faceColors[index]), "face \(index)")
                #expect(isNear(pixel(image, x: 4, y: 4), SIMD4(255, 255, 255, 255)), "face \(index)")
                for (x, y) in [(59, 4), (4, 59), (59, 59)] {
                    #expect(isNear(pixel(image, x: x, y: y), Self.faceColors[index]), "face \(index)")
                }
            }
        }
        // Turned a quarter about y, what was to the right is ahead.
        scene.background.contentsTransform = SCNMatrix4MakeRotation(.pi / 2, 0, 1, 0)
        camera.simdEulerAngles = .zero
        #expect(isNear(pixel(try render(scene, pointOfView: camera), x: 32, y: 32), Self.faceColors[0]))
    }

    @Test func latitudeAndLongitudeImagesMeetBehindPlusX() throws {
        let (scene, camera) = makeSkyScene()
        // Eight bands of 45° across: the six colours, then dark red and dark green.
        let bands = Self.faceColors + [SIMD4(128, 0, 0, 255), SIMD4(0, 128, 0, 255)]
        var pixels: [UInt8] = []
        for _ in 0..<32 {
            for x in 0..<64 { pixels += (0..<4).map { bands[x / 8][$0] } }
        }
        scene.background.contents = ImageBuffer(width: 64, height: 32, format: .rgba8, pixels: pixels)
        // The band left and right of the middle looking along +x, −x, +z and −z, as Apple's SceneKit shows them.
        for (angle, left, right) in [(-Float.pi / 2, 7, 0), (.pi / 2, 3, 4), (.pi, 1, 2), (0, 5, 6)] {
            camera.simdEulerAngles = SIMD3(0, angle, 0)
            let image = try render(scene, pointOfView: camera)
            #expect(isNear(pixel(image, x: 16, y: 32), bands[left]), "\(angle)")
            #expect(isNear(pixel(image, x: 48, y: 32), bands[right]), "\(angle)")
        }
    }

    @Test func otherImagesAreStretchedBehindTheScene() throws {
        let (scene, camera) = makeScene()
        // Blue over yellow on the left, red over green on the right, four by three.
        let colors = [Self.faceColors[2], Self.faceColors[0], Self.faceColors[3], Self.faceColors[1]]
        var pixels: [UInt8] = []
        for y in 0..<6 {
            for x in 0..<8 { pixels += (0..<4).map { colors[(y / 3) * 2 + x / 4][$0] } }
        }
        scene.background.contents = ImageBuffer(width: 8, height: 6, format: .rgba8, pixels: pixels)
        let square = plane(SIMD4(1, 1, 1, 1))
        square.simdScale = SIMD3(0.25, 0.25, 1)
        scene.rootNode.addChildNode(square)
        var image = try render(scene, pointOfView: camera)
        for (index, (x, y)) in [(4, 4), (59, 4), (4, 59), (59, 59)].enumerated() {
            #expect(isNear(pixel(image, x: x, y: y), colors[index]))
        }
        // The scene is in front of it.
        #expect(pixel(image, x: 32, y: 32) == SIMD4(255, 255, 255, 255))
        // Half as much light, not half the pixel's value.
        scene.background.intensity = 0.5
        image = try render(scene, pointOfView: camera)
        #expect(isNear(pixel(image, x: 4, y: 4), SIMD4(0, 0, 188, 255)))
    }

    @Test func environmentsLightPhysicallyBasedMaterialsAlone() throws {
        let (scene, camera) = makeScene()
        func sphere(_ model: SCNMaterial.LightingModel, metalness: Double, roughness: Double) -> SCNNode {
            let sphere = SCNSphere(radius: 1)
            let material = SCNMaterial()
            material.lightingModel = model
            material.diffuse.contents = SIMD4<Float>(1, 1, 1, 1)
            material.metalness.contents = metalness
            material.roughness.contents = roughness
            sphere.materials = [material]
            return SCNNode(geometry: sphere)
        }
        scene.lightingEnvironment.contents = (0..<6).map { face($0) }
        let mirror = sphere(.physicallyBased, metalness: 1, roughness: 0)
        scene.rootNode.addChildNode(mirror)
        var image = try render(scene, pointOfView: camera)
        // What's behind the camera, cyan, from the middle; more blue at the top, yellow at the bottom, green to the
        // left and red to the right, as Apple's SceneKit draws it.
        #expect(isNear(pixel(image, x: 32, y: 32), Self.faceColors[5], within: 24))
        let top = pixel(image, x: 32, y: 4), bottom = pixel(image, x: 32, y: 59)
        let left = pixel(image, x: 4, y: 32), right = pixel(image, x: 59, y: 32)
        #expect(top.z > 200 && top.y < 120, "\(top)")
        #expect(bottom.x > 200 && bottom.y > 200 && bottom.z < 140, "\(bottom)")
        #expect(left.y > 200 && left.x < 140, "\(left)")
        #expect(right.x > 200 && right.y < 120, "\(right)")

        // A matte white surface gives off a grey environment's grey, twice as bright at twice the intensity.
        mirror.removeFromParentNode()
        scene.rootNode.addChildNode(sphere(.physicallyBased, metalness: 0, roughness: 1))
        scene.lightingEnvironment.contents = ImageBuffer(width: 4, height: 2, format: .rgba8,
                                                         pixels: (0..<8).flatMap { _ in [128, 128, 128, 255] as [UInt8] })
        image = try render(scene, pointOfView: camera)
        #expect(isNear(pixel(image, x: 32, y: 32), SIMD4(133, 133, 133, 255), within: 10), "\(pixel(image, x: 32, y: 32))")
        scene.lightingEnvironment.intensity = 2
        image = try render(scene, pointOfView: camera)
        #expect(isNear(pixel(image, x: 32, y: 32), SIMD4(183, 183, 183, 255), within: 12), "\(pixel(image, x: 32, y: 32))")

        // In front of it, a Lambert surface takes none of it: white alone, and black once the scene has a light, though
        // too dim to see.
        let lambert = sphere(.lambert, metalness: 0, roughness: 1)
        lambert.simdPosition = SIMD3(0, 0, 2)
        scene.rootNode.addChildNode(lambert)
        image = try render(scene, pointOfView: camera)
        #expect(pixel(image, x: 32, y: 32).x > 250)
        let light = SCNNode()
        light.light = SCNLight()
        light.light?.type = .directional
        light.light?.intensity = 0
        scene.rootNode.addChildNode(light)
        image = try render(scene, pointOfView: camera)
        #expect(pixel(image, x: 32, y: 32).x < 8)
    }
}
