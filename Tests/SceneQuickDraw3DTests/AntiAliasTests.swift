import Foundation
import Testing
import SceneCore
import SceneSDL
import SDL3Swift
@testable import SceneQuickDraw3D

/// What's drawn with: a white triangle whose sides cross pixels, a line across them, and a quad under a texture of one
/// black pixel beside a white one.
private enum Stage {

    static func vertex(_ x: Float, _ y: Float, uv: Q3Param2D? = nil) -> Q3Vertex3D {
        Q3Vertex3D(Q3Point3D(x, y, 0), attributeSet: uv.map { Q3AttributeSet([.shadingUV($0)]) })
    }

    static var triangle: Q3Triangle { Q3Triangle(Q3TriangleData(vertex(-1.5, -1.5), vertex(1.5, -1.1), vertex(-0.3, 1.5))) }
    static var line: Q3Line { Q3Line(Q3LineData(vertex(-1.5, -0.4), vertex(1.5, 0.7))) }

    static func submitTexturedQuad(to view: Q3View) throws {
        let pixmap = Q3StoragePixmap(image: [255, 0, 0, 0, 255, 255, 255, 255], width: 2, height: 1, rowBytes: 8, pixelType: .argb32)
        try view.submit(Q3TextureShader(texture: Q3PixmapTexture(pixmap)))
        let corners = [vertex(-1.5, -1.5, uv: Q3Param2D(0, 0)), vertex(1.5, -1.5, uv: Q3Param2D(1, 0)),
                       vertex(1.5, 1.5, uv: Q3Param2D(1, 1)), vertex(-1.5, 1.5, uv: Q3Param2D(0, 1))]
        try view.submit(Q3Triangle(Q3TriangleData(corners[0], corners[1], corners[2])))
        try view.submit(Q3Triangle(Q3TriangleData(corners[0], corners[2], corners[3])))
    }

    static func on(_ mode: UInt32, quality: Float = 1) -> Q3Style { Q3Style(.antiAlias(Q3AntiAliasStyle(isOn: true, mode: mode, quality: quality))) }
    static var off: Q3Style { Q3Style(.antiAlias(Q3AntiAliasStyle(isOn: false, mode: 3))) }
}

@Suite struct AntiAliasTests {

    private func draw(textureFilter: UInt32? = nil, _ submit: (Q3View) throws -> Void) throws -> RecordedCommandBuffer {
        let backend = HeadlessRenderBackend()
        let view = Q3View(defaultsFor: Q3BackendDrawContext(backend: backend, width: 64, height: 64))
        if let textureFilter { view.renderer?.raveTextureFilter = textureFilter }
        try view.startRendering()
        repeat { try submit(view) } while try view.endRendering() == .retraverse
        return try #require(backend.lastFrame)
    }

    @Test func aFrameKeepsItsSamplesUnasked() throws {
        for style in [nil, Stage.off, Stage.on(0)] {
            let frame = try draw { view in
                if let style { try view.submit(style) }
                try view.submit(Stage.triangle)
            }
            // A window's own samples go on smoothing it.
            #expect(frame.target.sampleCount == 1 && frame.drawCalls.allSatisfy(\.isAntialiased))
        }
    }

    @Test func modesSaySurfacesOrLines() throws {
        for (mode, smoothed) in [(1, [false, true, true]), (2, [true, false, false]), (3, [true, true, true])] as [(UInt32, [Bool])] {
            let frame = try draw { view in
                try view.submit(Stage.on(mode))
                try view.submit(Stage.triangle)
                try view.submit(Stage.line)
                // A surface drawn as its edges is lines.
                try view.submit(Q3Style(.fill(.edges)))
                try view.submit(Stage.triangle)
            }
            #expect(frame.target.sampleCount == 8)
            #expect(frame.drawCalls.map(\.isAntialiased) == smoothed, "mode \(mode)")
        }
    }

    @Test func onlyWhatAsksIsSmoothedWhereverItComes() throws {
        let marker = Q3Marker(Q3MarkerData(location: .zero, xOffset: 0, yOffset: 0,
                                           bitmap: Q3Bitmap(image: [0xFF], width: 8, height: 1, rowBytes: 1)))
        let frame = try draw { view in
            try view.submit(marker)
            try view.submit(Stage.triangle)
            try view.push()
            try view.submit(Stage.on(2, quality: 0))
            try view.submit(Stage.triangle)
            try view.submit(Stage.on(2, quality: 0.5))
            try view.submit(Stage.triangle)
            try view.pop()
            try view.submit(Stage.triangle)
        }
        // The frame has the most samples any asks for; a marker, drawn last, is as it is, pixel for pixel.
        #expect(frame.target.sampleCount == 4)
        #expect(frame.drawCalls.map(\.isAntialiased) == [false, true, true, false, false])
    }

    @Test func theTextureFilterReachesTheSampler() throws {
        func sampler(_ filter: UInt32?) throws -> TextureSampler {
            try #require(try draw(textureFilter: filter) { try Stage.submitTexturedQuad(to: $0) }.drawCalls.first).material.diffuse.sampler
        }
        let fast = try sampler(0), mid = try sampler(1), best = try sampler(2)
        #expect(fast.minificationFilter == .nearest && fast.magnificationFilter == .nearest && fast.mipFilter == .none)
        #expect(mid.minificationFilter == .linear && mid.magnificationFilter == .linear && mid.mipFilter == .nearest)
        #expect(best.minificationFilter == .linear && best.magnificationFilter == .linear && best.mipFilter == .linear)
        // Where it starts.
        #expect(try sampler(nil) == best)
    }

    @Test func aNewFilterRedrawsWhatIsCached() throws {
        let backend = HeadlessRenderBackend()
        let view = Q3View(defaultsFor: Q3BackendDrawContext(backend: backend, width: 64, height: 64))
        let pixmap = Q3StoragePixmap(image: [255, 0, 0, 0], width: 1, height: 1, rowBytes: 4, pixelType: .argb32)
        let shader = Q3TextureShader(texture: Q3PixmapTexture(pixmap))
        let uv = Q3Param2D(0, 0)
        let triangle = Q3Triangle(Q3TriangleData(Stage.vertex(0, 0, uv: uv), Stage.vertex(1, 0, uv: uv), Stage.vertex(0, 1, uv: uv)))
        for (filter, expected) in [(2, .linear), (0, .nearest)] as [(UInt32, TextureFilterMode)] {
            view.renderer?.raveTextureFilter = filter
            try view.startRendering()
            try view.submit(shader)
            try view.submit(triangle)
            try view.endRendering()
            #expect(backend.lastFrame?.drawCalls.first?.material.diffuse.sampler.magnificationFilter == expected)
        }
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

/// Smoothing and filtering drawn offscreen by SDL's OpenGL backend, read back.
@Suite(.serialized, .enabled("Needs a display") { try await canOpenWindow() })
@MainActor
struct AntiAliasRenderTests {

    /// How many pixels are neither black nor white, of white drawn on black.
    private func greys(textureFilter: UInt32 = 2, _ submit: (Q3View) throws -> Void) throws -> Int {
        let context = Q3BackendDrawContext(backend: try SDLOffscreenRenderBackend(), width: 64, height: 64,
                                           data: Q3DrawContextData(clearImageColor: Q3ColorARGB(a: 1, r: 0, g: 0, b: 0)))
        var image: ImageBuffer?
        context.finishFrame = { backend, frame in image = try backend.snapshot(frame) }
        let view = Q3View(defaultsFor: context)
        view.renderer?.raveTextureFilter = textureFilter
        try view.startRendering()
        repeat { try submit(view) } while try view.endRendering() == .retraverse
        let pixels = try #require(image)
        let reds = (0..<64 * 64).map { pixels.pixels[$0 / 64 * pixels.bytesPerRow + $0 % 64 * 4] }
        #expect(reds.contains { $0 > 0 }, "Nothing drawn")
        return reds.count { $0 > 8 && $0 < 247 }
    }

    @Test func aSurfacesEdgesAreSmoothed() throws {
        #expect(try greys { try $0.submit(Stage.triangle) } == 0)
        #expect(try greys { try $0.submit(Stage.off); try $0.submit(Stage.triangle) } == 0)
        #expect(try greys { try $0.submit(Stage.on(2)); try $0.submit(Stage.triangle) } > 30)
    }

    @Test func aLineIsSmoothed() throws {
        #expect(try greys { try $0.submit(Stage.line) } == 0)
        #expect(try greys { try $0.submit(Stage.on(1)); try $0.submit(Stage.line) } > 30)
    }

    /// In a frame with samples for one, the other is drawn without them, where the context can.
    @Test func whatDoesNotAskIsNot() throws {
        let canDrawAliased = try SDLOffscreenRenderBackend().renderer.canDrawAliased
        let nothingVisible = Q3Line(Q3LineData(Stage.vertex(50, 0), Stage.vertex(51, 0)))
        let count = try greys { try $0.submit(Stage.on(1)); try $0.submit(nothingVisible); try $0.submit(Stage.triangle) }
        #expect(canDrawAliased ? count == 0 : count > 30)
    }

    @Test func theFastFilterTakesTheNearestPixel() throws {
        #expect(try greys(textureFilter: 0) { try Stage.submitTexturedQuad(to: $0) } == 0)
        for filter in [1, 2] as [UInt32] {
            #expect(try greys(textureFilter: filter) { try Stage.submitTexturedQuad(to: $0) } > 500)
        }
    }
}
