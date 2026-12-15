import Foundation
import Testing
import SceneCore
import SceneSDL
import SDL3Swift
@testable import SceneQuickDraw3D

/// A white floor with a half-metre cube floating a metre above it, seen from straight above by a light from above and
/// to the left: the cube's shadow falls on the floor to its right, where the camera sees it.
private enum Stage {

    static func box(_ min: Q3Point3D, _ size: Q3Vector3D, transparency: Float? = nil) -> Q3Box {
        var attributes: [Q3Attribute] = [.diffuseColor(Q3ColorRGB(1, 1, 1))]
        if let transparency { attributes.append(.transparencyColor(Q3ColorRGB(transparency, transparency, transparency))) }
        return Q3Box(Q3BoxData(origin: min, orientation: Q3Vector3D(0, size.y, 0), majorAxis: Q3Vector3D(0, 0, size.z),
                               minorAxis: Q3Vector3D(size.x, 0, 0)), attributeSet: Q3AttributeSet(attributes))
    }

    static var floor: Q3Box { box(Q3Point3D(-3, -0.1, -3), Q3Vector3D(6, 0.1, 6)) }
    static var cube: Q3Box { box(Q3Point3D(-0.25, 0.75, -0.25), Q3Vector3D(0.5, 0.5, 0.5)) }

    static var sun: Q3Light { Q3Light(.directional(direction: Q3Vector3D(0.5, -1, 0), castsShadows: true)) }
    static var spot: Q3Light {
        Q3Light(.spot(location: Q3Point3D(-1.5, 4, 0), direction: Q3Vector3D(0.5, -1, 0), hotAngle: 0.5, outerAngle: 0.6,
                      fallOff: .none, attenuation: .none, castsShadows: true))
    }
    static var point: Q3Light { Q3Light(.point(location: Q3Point3D(-1.5, 4, 0), attenuation: .none, castsShadows: true)) }

    static func view(_ context: Q3DrawContext, light: Q3Light) throws -> Q3View {
        let view = Q3View(defaultsFor: context)
        view.camera = Q3Camera(data: Q3CameraData(placement: Q3CameraPlacement(cameraLocation: Q3Point3D(0, 4, 0),
                                                                               upVector: Q3Vector3D(0, 0, -1)),
                                                  range: Q3CameraRange(hither: 0.1, yon: 20)),
                               projection: .viewAngleAspect(fov: 50 * .pi / 180, aspectRatioXToY: 1))
        let lights = Q3LightGroup()
        try lights.add(light)
        view.lightGroup = lights
        return view
    }
}

@Suite struct ShadowTests {

    private func draw(light: Q3Light = Stage.sun, configure: (Q3Renderer) -> Void = { _ in },
                      _ submit: (Q3View) throws -> Void) throws -> RecordedCommandBuffer {
        let backend = HeadlessRenderBackend()
        let view = try Stage.view(Q3BackendDrawContext(backend: backend, width: 64, height: 64), light: light)
        configure(try #require(view.renderer))
        try view.startRendering()
        repeat { try submit(view) } while try view.endRendering() == .retraverse
        return try #require(backend.lastFrame)
    }

    private func shadowingLights(_ frame: RecordedCommandBuffer) -> Int {
        frame.commands.reduce(0) { count, command in
            guard case .setLights(let lights) = command else { return count }
            return count + lights.count { $0.light.drawsShadows }
        }
    }

    private func unseenCasters(_ frame: RecordedCommandBuffer) -> Int {
        frame.commands.count { if case .drawShadow = $0 { true } else { false } }
    }

    @Test func shadowsAreDrawnOnlyWhenAskedFor() throws {
        let submit: (Q3View) throws -> Void = { try $0.submit(Stage.cube) }
        // A light that casts shadows isn't enough.
        #expect(shadowingLights(try draw(submit)) == 0)
        #expect(shadowingLights(try draw(configure: { ($0 as? Q3InteractiveRenderer)?.drawsShadows = true }, submit)) == 1)
        // Apple's accelerator drew them; its software, the best choice and other vendors are not asking for them.
        for (vendor, engine, count) in [(0, -1, 1), (0, 1, 1), (0, 2, 1), (0, 0, 0), (-1, 0, 0), (-1, -1, 0), (1, 1, 0)] as [(Int32, Int32, Int)] {
            let frame = try draw(configure: { $0.raveVendorID = vendor; $0.raveEngineID = engine }, submit)
            #expect(shadowingLights(frame) == count, "\(vendor), \(engine)")
        }
        // A point light has no shadow map.
        #expect(shadowingLights(try draw(light: Stage.point, configure: { ($0 as? Q3InteractiveRenderer)?.drawsShadows = true }, submit)) == 0)
    }

    @Test func stylesAndTransparencySayWhatCastsAndReceives() throws {
        let frame = try draw { view in
            try view.submit(Stage.floor)
            try view.submit(Q3Style(.receiveShadows(false)))
            try view.submit(Stage.cube)
            try view.submit(Q3Style(.castShadows(false)))
            try view.submit(Q3Style(.receiveShadows(true)))
            try view.submit(Stage.cube)
        }
        let draws = frame.drawCalls
        #expect(draws.map(\.castsShadow) == [true, true, false])
        #expect(draws.map(\.receivesShadow) == [true, false, true])
        // What's seen through casts none.
        let glass = try draw { try $0.submit(Stage.box(.zero, Q3Vector3D(1, 1, 1), transparency: 0.5)) }.drawCalls
        #expect(!glass.isEmpty && glass.allSatisfy { !$0.castsShadow && $0.receivesShadow })
    }

    @Test func markersNeitherCastNorReceive() throws {
        let marker = Q3Marker(Q3MarkerData(location: .zero, xOffset: 0, yOffset: 0,
                                           bitmap: Q3Bitmap(image: [0xFF], width: 8, height: 1, rowBytes: 1)))
        let draws = try draw { try $0.submit(marker) }.drawCalls
        #expect(!draws.isEmpty && draws.allSatisfy { !$0.castsShadow && !$0.receivesShadow })
    }

    @Test func groupsOutOfViewCastShadowsAlone() throws {
        let group = Q3DisplayGroup()
        try group.add(Q3Transform(.translate(Q3Vector3D(-50, 0, 0))))
        try group.add(Stage.cube)
        group.boundingBox = Q3BoundingBox(min: Q3Point3D(-51, 0, -1), max: Q3Point3D(-49, 2, 1))
        // Inline, its transform would move what follows, were it submitted as it is in view.
        group.state.insert([.isInline, .useBoundingBox])
        let submit: (Q3View) throws -> Void = { view in
            try view.submit(group)
            try view.submit(Stage.floor)
        }
        let plain = try draw(submit)
        #expect(plain.drawCalls.count == 1 && unseenCasters(plain) == 0)
        let shadowed = try draw(configure: { ($0 as? Q3InteractiveRenderer)?.drawsShadows = true }, submit)
        #expect(shadowed.drawCalls.count == 1 && unseenCasters(shadowed) == 1)
        #expect(shadowed.drawCalls.first?.worldTransform == .identity)
        for case .drawShadow(let call) in shadowed.commands { #expect(call.worldTransform == Matrix4x4(translation: SIMD3(-50, 0, 0))) }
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

/// Shadows drawn by SDL's OpenGL backend, read back.
@Suite(.serialized, .enabled("Needs a display") { try await canOpenWindow() })
@MainActor
struct ShadowRenderTests {

    /// How bright the floor is where the cube's shadow falls, and as far to the other side, where none does.
    private func floor(light: Q3Light, shadows: Bool, receives: Bool = true, casts: Bool = true) throws -> (shadow: Int, lit: Int) {
        let backend = try SDLRenderBackend(title: "QuickDraw 3D", width: 64, height: 64, sampleCount: 0, isResizable: false, isHidden: true)
        let context = Q3BackendDrawContext(backend: backend, width: 64, height: 64,
                                           data: Q3DrawContextData(clearImageColor: Q3ColorARGB(a: 1, r: 0, g: 0, b: 0)))
        var image: ImageBuffer?
        context.finishFrame = { backend, frame in image = try backend.snapshot(frame) }
        let view = try Stage.view(context, light: light)
        (view.renderer as? Q3InteractiveRenderer)?.drawsShadows = shadows
        try view.startRendering()
        repeat {
            try view.submit(Q3IlluminationShader(.lambert))
            try view.submit(Q3Style(.castShadows(casts)))
            try view.submit(Stage.cube)
            try view.submit(Q3Style(.receiveShadows(receives)))
            try view.submit(Stage.floor)
        } while try view.endRendering() == .retraverse
        let pixels = try #require(image)
        func red(_ x: Int) -> Int { Int(pixels.pixels[32 * pixels.bytesPerRow + x * 4]) }
        return (red(42), red(22))
    }

    @Test func aCubeShadowsTheFloor() throws {
        for light in [Stage.sun, Stage.spot] {
            let shadowed = try floor(light: light, shadows: true)
            #expect(shadowed.shadow < 16 && shadowed.lit > 150, "\(shadowed)")
        }
    }

    @Test func nothingIsShadowedUnasked() throws {
        for (light, shadows, receives, casts) in [(Stage.sun, false, true, true), (Stage.sun, true, false, true),
                                                  (Stage.sun, true, true, false), (Stage.point, true, true, true)] {
            let plain = try floor(light: light, shadows: shadows, receives: receives, casts: casts)
            #expect(plain.shadow > 150 && plain.lit > 150, "\(plain)")
        }
    }
}
