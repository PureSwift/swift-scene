import Foundation
import Testing
import SceneCore
import SceneSDL
import SDL3Swift
@testable import SceneQuickDraw3D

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

/// What QuickDraw 3D draws with simple shading, as old hardware with only OpenGL ES 2.0 does, against full shading: on
/// OpenGL 3.3, and on OpenGL ES 2.0 where there's a context to be had.
@Suite(.serialized, .enabled("Needs a display") { try await canOpenWindow() })
@MainActor
struct SimpleShadingTests {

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

    /// Draws what `submit` submits in a view of the defaults, 96 pixels square on grey.
    private func render(_ backend: SDLOffscreenRenderBackend, _ submit: (Q3View) throws -> Void) throws -> ImageBuffer {
        let context = Q3BackendDrawContext(backend: backend, width: 96, height: 96,
                                           data: Q3DrawContextData(clearImageColor: Q3ColorARGB(a: 1, r: 0.3, g: 0.3, b: 0.3)))
        var image: ImageBuffer?
        context.finishFrame = { backend, frame in image = try backend.snapshot(frame) }
        let view = Q3View(defaultsFor: context)
        context.dispose()
        try view.startRendering()
        repeat { try submit(view) } while try view.endRendering() == .retraverse
        #expect(backend.renderer.shaderModifierErrors.isEmpty)
        return try #require(image)
    }

    private func compare(_ name: String, within limit: Double = 1, _ submit: (Q3View) throws -> Void) throws {
        let backends = try Self.backends(), full = try render(backends.full, submit)
        #expect(Set(stride(from: 0, to: full.pixels.count, by: 4).map { full.pixels[$0] }).count > 1, "\(name)")
        for (kind, backend) in backends.simple {
            let simple = try render(backend, submit)
            let error = zip(full.pixels, simple.pixels).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
            let mean = Double(error) / Double(full.pixels.count)
            #expect(mean < limit, "\(name), \(kind): \(mean)")
        }
    }

    private func box(_ attributes: [Q3Attribute]) -> Q3Box {
        Q3Box(Q3BoxData(origin: Q3Point3D(-1, -1, -1), orientation: Q3Vector3D(0, 2, 0),
                        majorAxis: Q3Vector3D(0, 0, 2), minorAxis: Q3Vector3D(2, 0, 0)), attributeSet: Q3AttributeSet(attributes))
    }

    private func submitTurned(_ geometry: Q3Geometry, to view: Q3View) throws {
        try view.submit(Q3Transform(.rotate(axis: .y, radians: 0.6)))
        try view.submit(Q3Transform(.rotate(axis: .x, radians: 0.4)))
        try view.submit(geometry)
    }

    private let texture: Q3TextureShader = {
        let pixels: [UInt8] = (0..<16).flatMap { i -> [UInt8] in (i + i / 4) % 2 == 0 ? [0xFF, 255, 64, 32] : [0xFF, 32, 200, 255] }
        return Q3TextureShader(texture: Q3PixmapTexture(Q3StoragePixmap(image: pixels, width: 4, height: 4, rowBytes: 16, pixelType: .rgb32)))
    }()

    @Test(arguments: [Q3IlluminationShader.Model.null, .lambert, .phong])
    func drawsEachIllumination(_ kind: Q3IlluminationShader.Model) throws {
        let red = box([.diffuseColor(Q3ColorRGB(1, 0.3, 0.2)), .specularColor(Q3ColorRGB(0.5, 0.5, 0.5))])
        // A highlight is worked out at the corners of a box's faces alone.
        try compare("\(kind)", within: kind == .phong ? 6 : 1) { view in
            try view.submit(Q3IlluminationShader(kind))
            try submitTurned(red, to: view)
        }
    }

    @Test func drawsTexturesAndTransparency() throws {
        let textured = box([.surfaceShader(texture)])
        try compare("textured") { view in
            try view.submit(Q3IlluminationShader(.lambert))
            try submitTurned(textured, to: view)
        }
        let glass = box([.diffuseColor(Q3ColorRGB(0.2, 0.4, 1)), .transparencyColor(Q3ColorRGB(0.4, 0.4, 0.4))])
        try compare("transparent") { view in
            try view.submit(Q3IlluminationShader(.lambert))
            try submitTurned(glass, to: view)
        }
    }

    @Test(arguments: [Q3FogStyle.Mode.linear, .exponential, .exponentialSquared])
    func drawsFog(_ mode: Q3FogStyle.Mode) throws {
        let textured = box([.surfaceShader(texture)])
        let fog = Q3Style(.fog(Q3FogStyle(isOn: true, mode: mode, fogStart: 1, fogEnd: 8, density: 0.2, color: Q3ColorARGB(a: 1, r: 0.3, g: 0.5, b: 1))))
        try compare("\(mode)") { view in
            try view.submit(fog)
            try view.submit(Q3IlluminationShader(.lambert))
            try submitTurned(textured, to: view)
        }
    }
}
