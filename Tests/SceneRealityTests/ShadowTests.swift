import Foundation
import Testing
@testable import SceneReality
import SceneCore
import SceneSDL
import SDL3Swift

/// Surroundings that give no light.
let darkness = EnvironmentResource(name: "darkness", image: ImageBuffer(
    width: 2, height: 1, format: .rgba8, pixels: [0, 0, 0, 255, 0, 0, 0, 255]))

/// A white floor, a cube floating a metre above it, a camera looking straight down from four metres, and nothing
/// lighting it but the light given: the light's from above and to the left, so the cube's shadow falls to its right,
/// where the camera sees it.
@MainActor
private func stage(_ view: ARView, light: Entity) -> ARView {
    view.environment.background = .color(.black)
    view.environment.lighting.resource = darkness
    let anchor = AnchorEntity()
    let floor = ModelEntity(mesh: .generatePlane(width: 6, depth: 6),
                            materials: [SimpleMaterial(color: .white, roughness: 1.0, isMetallic: false)])
    floor.name = "floor"
    anchor.addChild(floor)
    let cube = ModelEntity(mesh: .generateBox(size: 0.5),
                           materials: [SimpleMaterial(color: .white, roughness: 1.0, isMetallic: false)])
    cube.name = "cube"
    cube.position = [0, 1, 0]
    anchor.addChild(cube)
    let camera = PerspectiveCamera()
    camera.look(at: .zero, from: [0, 4, 0], upVector: [0, 0, -1], relativeTo: nil)
    anchor.addChild(camera)
    anchor.addChild(light)
    view.scene.addAnchor(anchor)
    return view
}

/// A light shining down and to the right, a half metre across for each metre down.
@MainActor
private func sun(shadow: Bool) -> DirectionalLight {
    let light = DirectionalLight()
    light.look(at: [0.5, -1, 0], from: .zero, relativeTo: nil)
    if shadow { light.shadow = DirectionalLightComponent.Shadow() }
    return light
}

@Suite("Shadows")
@MainActor
struct ShadowTests {

    @Test("A light's shadow settings reach its light, and what casts shadows reaches the draws")
    func encoding() throws {
        let backend = HeadlessRenderBackend()
        let light = sun(shadow: false)
        light.shadow = DirectionalLightComponent.Shadow(maximumDistance: 7, depthBias: 2)
        let view = stage(ARView(frame: CGRect(x: 0, y: 0, width: 64, height: 64), backend: backend), light: light)
        let spot = SpotLight()
        spot.shadow = SpotLightComponent.Shadow(depthBias: 3)
        view.scene.anchors.first?.addChild(spot)
        let plain = SpotLight()
        view.scene.anchors.first?.addChild(plain)
        let cube = try #require(view.scene.findEntity(named: "cube"))
        cube.components.set(DynamicLightShadowComponent(castsShadow: false))
        let child = ModelEntity(mesh: .generateBox(size: 0.1))
        cube.addChild(child)
        _ = view.renderFrame(atTime: 0)
        let frame = try #require(backend.lastFrame)
        let lights: [LightInstance] = frame.commands.compactMap { command -> [LightInstance]? in
            if case .setLights(let lights) = command { return lights }
            return nil
        }.first ?? []
        let directional = try #require(lights.first { $0.light.kind == .directional })
        #expect(directional.light.castsShadow)
        #expect(directional.light.shadowMaximumDistance == 7 && directional.light.shadowDepthBias == 2)
        let spots = lights.filter { $0.light.kind == .spot }
        #expect(spots.map(\.light.castsShadow) == [true, false])
        #expect(spots.first?.light.shadowDepthBias == 3)
        // The floor casts shadows; the cube and the box below it don't.
        #expect(frame.drawCalls.map(\.castsShadow) == [true, false, false])
    }
}

@Suite("Drawing shadows with OpenGL", .serialized, .enabled("Needs a display") { try await canOpenWindow() })
@MainActor
struct ShadowRenderTests {

    private func offscreen() throws -> ARView {
        ARView(frame: CGRect(x: 0, y: 0, width: 64, height: 64), backend: try SDLOffscreenRenderBackend(profile: .core))
    }

    private func brightness(_ image: ImageBuffer, x: Int, y: Int) -> Int {
        let p = y * image.bytesPerRow + x * 4
        return Int(image.pixels[p]) + Int(image.pixels[p + 1]) + Int(image.pixels[p + 2])
    }

    /// The floor half a metre right of the cube, in its shadow, and a metre left of it, and a metre and a half
    /// right, out of it: the camera sees 2.31 m either side of the middle across its 32 pixels.
    private func samples(_ image: ImageBuffer) -> (shaded: Int, left: Int, right: Int) {
        (brightness(image, x: 39, y: 32), brightness(image, x: 18, y: 32), brightness(image, x: 53, y: 32))
    }

    @Test("A directional light's shadow darkens the floor beside the cube, and nowhere else")
    func directional() throws {
        let view = stage(try offscreen(), light: sun(shadow: true))
        let image = try #require(view.renderFrame(atTime: 0))
        let (shaded, left, right) = samples(image)
        #expect(left > 150, "the lit floor is bright: \(left)")
        #expect(shaded < left / 3, "\(shaded) in the shadow, \(left) in the light")
        // No shadow on the lit floor itself.
        #expect(abs(left - right) <= 50, "\(left) and \(right) on the lit floor")
    }

    @Test("Without its shadow, or with the cube casting none, the floor beside the cube is lit")
    func unshadowed() throws {
        let view = stage(try offscreen(), light: sun(shadow: false))
        let plain = try #require(view.renderFrame(atTime: 0))
        let (shaded, left, _) = samples(plain)
        #expect(abs(shaded - left) <= 50, "\(shaded) beside the cube, \(left) further off")

        let shadowing = stage(try offscreen(), light: sun(shadow: true))
        try #require(shadowing.scene.findEntity(named: "cube")).components.set(DynamicLightShadowComponent(castsShadow: false))
        let image = try #require(shadowing.renderFrame(atTime: 0))
        let uncast = samples(image)
        #expect(abs(uncast.shaded - uncast.left) <= 50, "\(uncast.shaded) beside the cube, \(uncast.left) further off")
    }

    @Test("A spot light's shadow darkens the floor beside the cube")
    func spot() throws {
        let light = SpotLight()
        light.light.outerAngleInDegrees = 120
        light.light.innerAngleInDegrees = 110
        light.light.attenuationRadius = 20
        light.light.intensity = 200_000
        // Three metres up and a metre and a half to the left of the cube, so its shadow falls half a metre right.
        light.look(at: [0, 0, 0], from: [-1.5, 3, 0], relativeTo: nil)
        light.shadow = SpotLightComponent.Shadow()
        let view = stage(try offscreen(), light: light)
        let image = try #require(view.renderFrame(atTime: 0))
        let shaded = brightness(image, x: 39, y: 32), lit = brightness(image, x: 32, y: 50)
        #expect(lit > 60, "the lit floor is bright: \(lit)")
        #expect(shaded < lit / 3, "\(shaded) in the shadow, \(lit) in the light")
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
