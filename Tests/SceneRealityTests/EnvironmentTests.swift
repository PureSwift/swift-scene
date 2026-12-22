import Foundation
import Testing
@testable import SceneReality
import SceneCore
import SceneSDL
import SDL3Swift

/// A linear equirectangular image whose top half is one colour and its bottom half another.
private func skyImage(width: Int = 32, height: Int = 16, sky: SIMD3<Float>, ground: SIMD3<Float>) -> ImageBuffer {
    var bytes = [UInt8](repeating: 0, count: width * height * 16)
    bytes.withUnsafeMutableBytes { raw in
        for y in 0..<height {
            let color = SIMD4(y < height / 2 ? sky : ground, 1)
            for x in 0..<width {
                for channel in 0..<4 {
                    raw.storeBytes(of: color[channel], toByteOffset: (y * width + x) * 16 + channel * 4, as: Float.self)
                }
            }
        }
    }
    return ImageBuffer(width: width, height: height, format: .rgba32Float, pixels: bytes)
}

/// A Radiance file of one colour, in flat pixels.
private func radianceFile(width: Int, height: Int, rgbe: [UInt8]) -> Data {
    var bytes = Array("#?RADIANCE\nFORMAT=32-bit_rle_rgbe\n\n-Y \(height) +X \(width)\n".utf8)
    for _ in 0..<(width * height) { bytes += rgbe }
    return Data(bytes)
}

@Suite("Environments")
@MainActor
struct EnvironmentTests {

    private func view() -> (ARView, HeadlessRenderBackend) {
        let backend = HeadlessRenderBackend()
        return (ARView(frame: CGRect(x: 0, y: 0, width: 64, height: 36), backend: backend), backend)
    }

    @Test("Without an environment, a studio lights the scene, whatever the exponent, and nothing is drawn behind it")
    func studio() throws {
        let (view, backend) = view()
        view.environment.lighting.intensityExponent = 3
        let anchor = AnchorEntity()
        anchor.addChild(ModelEntity(mesh: .generateBox(size: 1)))
        view.scene.addAnchor(anchor)
        view.renderFrame(atTime: 0)
        let frame = try #require(backend.lastFrame)
        #expect(!frame.commands.contains { if case .drawBackground = $0 { true } else { false } })
        let set = frame.commands.compactMap { if case .setEnvironment(let e) = $0 { e } else { nil } }
        #expect(set == [StudioEnvironment.lighting] && set.first?.intensity == 1)
        guard case .setLights(let lights) = frame.commands[1] else {
            Issue.record("The frame has no lights")
            return
        }
        #expect(lights.isEmpty)
    }

    @Test("A skybox is drawn behind the scene and lights it, in place of the studio, scaled by the exponent")
    func skybox() throws {
        let (view, backend) = view()
        let sky = try EnvironmentResource(equirectangular: skyImage(sky: SIMD3(0.2, 0.4, 1), ground: SIMD3(0.4, 0.3, 0.1)))
        view.environment.background = .skybox(sky)
        view.environment.lighting.intensityExponent = 1
        let anchor = AnchorEntity()
        anchor.addChild(ModelEntity(mesh: .generateBox(size: 1)))
        view.scene.addAnchor(anchor)
        view.renderFrame(atTime: 0)
        let frame = try #require(backend.lastFrame)
        guard case .setCamera = frame.commands[0], case .setLights(let lights) = frame.commands[1],
              case .drawBackground(let background) = frame.commands[2],
              case .setEnvironment(let lighting) = frame.commands[3], case .draw = frame.commands[4] else {
            Issue.record("The frame isn't camera, lights, background, environment, draw: \(frame.commands)")
            return
        }
        #expect(lights.isEmpty)
        #expect(background.map == sky.map && background.intensity == 1)
        #expect(lighting?.map == sky.map && lighting?.intensity == 2)
    }

    @Test("The lighting's own resource lights the scene over a colour background")
    func lightingResource() throws {
        let (view, backend) = view()
        let light = try EnvironmentResource(equirectangular: skyImage(sky: SIMD3(1, 1, 1), ground: .zero))
        view.environment.lighting.resource = light
        let anchor = AnchorEntity()
        anchor.addChild(ModelEntity(mesh: .generateBox(size: 1)))
        view.scene.addAnchor(anchor)
        view.renderFrame(atTime: 0)
        let frame = try #require(backend.lastFrame)
        #expect(!frame.commands.contains { if case .drawBackground = $0 { true } else { false } })
        #expect(frame.commands.contains { if case .setEnvironment(let e) = $0 { e?.map == light.map } else { false } })
    }

    @Test("Receivers, and those below them, are lit by their image-based light, turned with it when it inherits rotation")
    func receivers() throws {
        let (view, backend) = view()
        let room = try EnvironmentResource(equirectangular: skyImage(sky: SIMD3(1, 0, 0), ground: .zero))
        let lamp = Entity()
        var component = ImageBasedLightComponent(source: .single(room), intensityExponent: 2)
        component.inheritsRotation = true
        lamp.components.set(component)
        lamp.orientation = Quaternion(angle: .pi / 2, around: SIMD3(0, 1, 0))

        let plain = ModelEntity(mesh: .generateBox(size: 1))
        let lit = ModelEntity(mesh: .generateBox(size: 1))
        lit.components.set(ImageBasedLightReceiverComponent(imageBasedLight: lamp))
        let child = ModelEntity(mesh: .generateSphere(radius: 0.2))
        lit.addChild(child)
        let anchor = AnchorEntity()
        anchor.addChild(lamp)
        anchor.addChild(plain)
        anchor.addChild(lit)
        view.scene.addAnchor(anchor)
        view.renderFrame(atTime: 0)
        let frame = try #require(backend.lastFrame)

        // Each draw with the environment set before it.
        var current: EnvironmentLighting?
        var lighting: [Bool] = []
        for command in frame.commands {
            if case .setEnvironment(let environment) = command { current = environment }
            if case .draw = command { lighting.append(current?.map == room.map) }
        }
        // A box draws a part for each face; the sphere one.
        func parts(_ entity: ModelEntity) -> Int { entity.model?.mesh.mesh.submeshes.count ?? 0 }
        let expected = Array(repeating: false, count: parts(plain)) + Array(repeating: true, count: parts(lit) + parts(child))
        #expect(lighting == expected)
        let set = frame.commands.compactMap { if case .setEnvironment(let e) = $0 { e } else { nil } }.filter { $0.map == room.map }
        #expect(set.first?.intensity == 4)
        let turned = try #require(set.first?.rotation.act(SIMD3(0, 0, -1)))
        #expect((turned - SIMD3(-1, 0, 0)).length < 1e-5)
    }

    @Test("A blend of two image-based lights mixes them by its amount, held to 0 to 1; at either end, only that one")
    func blend() throws {
        let red = try EnvironmentResource(equirectangular: skyImage(sky: SIMD3(1, 0, 0), ground: SIMD3(1, 0, 0)))
        let blue = try EnvironmentResource(equirectangular: skyImage(sky: SIMD3(0, 0, 1), ground: SIMD3(0, 0, 1)))
        let lamp = Entity()
        func lighting(_ amount: Float) -> EnvironmentLighting? {
            ImageBasedLightComponent(source: .blend(red, blue, amount), intensityExponent: 1).lighting(of: lamp)
        }
        let mixed = try #require(lighting(0.25))
        #expect(mixed.map == red.map && mixed.blendedMap == blue.map && mixed.blend == 0.25 && mixed.intensity == 2)
        for (amount, map) in [(Float(0), red.map), (-1, red.map), (1, blue.map), (3, blue.map)] {
            let end = try #require(lighting(amount))
            #expect(end.map == map && end.blendedMap == nil && end.blend == 0)
        }
    }

    @Test("An environment loads from a bundle's .skybox folder, or an image file by name; a missing one throws")
    func loading() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("environments-\(UUID().uuidString)")
        let skybox = folder.appendingPathComponent("Sunset.skybox")
        try FileManager.default.createDirectory(at: skybox, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        // Exponent 130 is ×2⁻⁶: 128 is 2.0, brighter than white.
        try radianceFile(width: 4, height: 2, rgbe: [128, 64, 32, 130]).write(to: skybox.appendingPathComponent("sunset.hdr"))
        try radianceFile(width: 2, height: 1, rgbe: [128, 128, 128, 129]).write(to: folder.appendingPathComponent("Grey.hdr"))
        let bundle = try #require(Bundle(path: folder.path))

        let sunset = try EnvironmentResource.load(named: "Sunset", in: bundle)
        #expect(sunset.name == "Sunset")
        #expect(sunset.map.image.width == 4 && sunset.map.image.format == .rgba32Float)
        #expect(sunset.map.linearPixels()[0] == SIMD4(2, 1, 0.5, 1))
        #expect(try EnvironmentResource.load(named: "Grey", in: bundle).map.image.width == 2)
        #expect(try EnvironmentResource.load(named: "Grey.hdr", in: bundle).map.image.width == 2)
        #expect(throws: RealityKitError.resourceNotFound("Missing")) { try EnvironmentResource.load(named: "Missing", in: bundle) }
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

@Suite("Drawing environments with OpenGL", .serialized, .enabled("Needs a display") { try await canOpenWindow() })
@MainActor
struct EnvironmentRenderTests {

    private func pixel(_ image: ImageBuffer, x: Int, y: Int) -> SIMD3<Int> {
        let p = y * image.bytesPerRow + x * 4
        return SIMD3(Int(image.pixels[p]), Int(image.pixels[p + 1]), Int(image.pixels[p + 2]))
    }

    private let sky = SIMD3<Float>(0.1, 0.3, 1)
    private let ground = SIMD3<Float>(0.6, 0.3, 0.05)

    @Test("A skybox fills the background: sky above the horizon, ground below")
    func background() throws {
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 64, height: 64), backend: try SDLOffscreenRenderBackend(profile: .core))
        view.mapsTones = false
        view.environment.background = .skybox(try EnvironmentResource(equirectangular: skyImage(sky: sky, ground: ground)))
        let image = try #require(view.renderFrame(atTime: 0))
        let top = pixel(image, x: 32, y: 4), bottom = pixel(image, x: 32, y: 60)
        #expect(top.z > top.x + 100)
        #expect(bottom.x > bottom.z + 100)
        // Linear 1 is written as sRGB 255; 0.3 as about 149.
        #expect(abs(top.z - 255) <= 2 && abs(top.y - 149) <= 6)
    }

    @Test("A mirror-smooth metal ball reflects the sky on its top and the ground on its bottom; a matte one is lit from above")
    func reflections() throws {
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 64, height: 64), backend: try SDLOffscreenRenderBackend(profile: .core))
        view.environment.background = .color(.black)
        view.environment.lighting.resource = try EnvironmentResource(equirectangular: skyImage(sky: sky, ground: ground))
        var mirror = PhysicallyBasedMaterial()
        mirror.baseColor = .init(tint: .white)
        mirror.metallic = 1.0
        mirror.roughness = 0.0
        let ball = ModelEntity(mesh: .generateSphere(radius: 0.5), materials: [mirror])
        let anchor = AnchorEntity()
        anchor.addChild(ball)
        view.scene.addAnchor(anchor)
        let image = try #require(view.renderFrame(atTime: 0))
        let top = pixel(image, x: 32, y: 22), bottom = pixel(image, x: 32, y: 42)
        #expect(top.z > top.x + 60)
        #expect(bottom.x > bottom.z + 60)
        #expect(pixel(image, x: 2, y: 2) == SIMD3(0, 0, 0))

        var matte = PhysicallyBasedMaterial()
        matte.baseColor = .init(tint: .white)
        matte.metallic = 0.0
        matte.roughness = 1.0
        ball.model?.materials = [matte]
        let matteImage = try #require(view.renderFrame(atTime: 1))
        let lit = pixel(matteImage, x: 32, y: 21), shaded = pixel(matteImage, x: 32, y: 43)
        #expect(lit.z > shaded.z)
    }

    @Test("A mirror ball lit by a blend of a red and a blue image-based light reflects their mix")
    func blendedReflection() throws {
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 64, height: 64), backend: try SDLOffscreenRenderBackend(profile: .core))
        view.environment.background = .color(.black)
        let red = try EnvironmentResource(equirectangular: skyImage(sky: SIMD3(1, 0, 0), ground: SIMD3(1, 0, 0)))
        let blue = try EnvironmentResource(equirectangular: skyImage(sky: SIMD3(0, 0, 1), ground: SIMD3(0, 0, 1)))
        // A dark environment for the view, so the studio adds none of its own.
        view.environment.lighting.resource = try EnvironmentResource(equirectangular: skyImage(sky: .zero, ground: .zero))
        let lamp = Entity()
        var mirror = PhysicallyBasedMaterial()
        mirror.baseColor = .init(tint: .white)
        mirror.metallic = 1.0
        mirror.roughness = 0.0
        let ball = ModelEntity(mesh: .generateSphere(radius: 0.5), materials: [mirror])
        ball.components.set(ImageBasedLightReceiverComponent(imageBasedLight: lamp))
        let anchor = AnchorEntity()
        anchor.addChild(lamp)
        anchor.addChild(ball)
        view.scene.addAnchor(anchor)
        func middle(_ amount: Float, at time: TimeInterval) throws -> SIMD3<Int> {
            lamp.components.set(ImageBasedLightComponent(source: .blend(red, blue, amount)))
            return pixel(try #require(view.renderFrame(atTime: time)), x: 32, y: 32)
        }
        let first = try middle(0, at: 0), half = try middle(0.5, at: 1), second = try middle(1, at: 2)
        #expect(first.x > 200 && first.z < 30)
        #expect(second.z > 200 && second.x < 30)
        // Half of each, written as sRGB: both well between.
        #expect(half.x > 120 && half.x < 230 && half.z > 120 && half.z < 230)
        #expect(abs(half.x - half.z) < 20)
    }
}
