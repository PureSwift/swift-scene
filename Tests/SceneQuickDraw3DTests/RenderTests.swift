import Foundation
import Testing
import SceneCore
import SceneSDL
import SDL3Swift
@testable import SceneQuickDraw3D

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

/// A submitting loop drawn on screen: the interactive renderer through SDL's OpenGL backend, read back.
@Suite(.serialized, .enabled("Needs a display") { try await canOpenWindow() })
@MainActor
struct RenderTests {

    /// Draws what `submit` submits in a view of the defaults, 64 pixels square on black, and reads it back.
    private func render(_ submit: (Q3View) throws -> Void) throws -> ImageBuffer {
        let backend = try SDLRenderBackend(title: "QuickDraw 3D", width: 64, height: 64, sampleCount: 0, isResizable: false, isHidden: true)
        let context = Q3BackendDrawContext(backend: backend, width: 64, height: 64,
                                           data: Q3DrawContextData(clearImageColor: Q3ColorARGB(a: 1, r: 0, g: 0, b: 0)))
        var image: ImageBuffer?
        context.finishFrame = { backend, frame in image = try backend.snapshot(frame) }
        let view = Q3View(defaultsFor: context)
        context.dispose()
        try view.startRendering()
        repeat {
            try submit(view)
        } while try view.endRendering() == .retraverse
        return try #require(image)
    }

    private func pixel(_ image: ImageBuffer, x: Int, y: Int) -> SIMD4<Int> {
        let p = y * image.bytesPerRow + x * 4
        return SIMD4(Int(image.pixels[p]), Int(image.pixels[p + 1]), Int(image.pixels[p + 2]), Int(image.pixels[p + 3]))
    }

    private func redBox() -> Q3Box {
        let red = Q3AttributeSet([.diffuseColor(Q3ColorRGB(1, 0, 0))])
        let box = Q3Box(Q3BoxData(origin: Q3Point3D(-1, -1, -1), orientation: Q3Vector3D(0, 2, 0),
                                  majorAxis: Q3Vector3D(0, 0, 2), minorAxis: Q3Vector3D(2, 0, 0)), attributeSet: red)
        red.dispose()
        return box
    }

    @Test func drawsAnUnlitBox() throws {
        let box = redBox()
        let image = try render { view in try view.submit(box) }
        // With no illumination shader, the view's default, colours are as they are.
        let centre = pixel(image, x: 32, y: 32)
        #expect(centre.x > 240 && centre.y < 16 && centre.z < 16, "\(centre)")
        #expect(pixel(image, x: 1, y: 1) == SIMD4(0, 0, 0, 255))
    }

    @Test func lightsABoxByTheDefaultLights() throws {
        let box = redBox()
        let lambert = Q3IlluminationShader(.lambert)
        let image = try render { view in
            try view.submit(lambert)
            try view.submit(box)
        }
        // The directional light shines at 45° to the front face, and the ambient light adds a tenth.
        let centre = pixel(image, x: 32, y: 32)
        #expect(centre.x > 64 && centre.x < 250 && centre.y < 16 && centre.z < 16, "\(centre)")
    }

    @Test func movesGeometryByTransforms() throws {
        let box = redBox()
        let scale = Q3Transform(.scale(Q3Vector3D(0.25, 0.25, 0.25)))
        let image = try render { view in
            try view.push()
            try view.submit(Q3Transform(.translate(Q3Vector3D(1.5, 0, 0))))
            try view.submit(scale)
            try view.submit(box)
            try view.pop()
        }
        // The small box is right of centre, and the centre is clear.
        #expect(pixel(image, x: 32, y: 32) == SIMD4(0, 0, 0, 255))
        let right = (33..<64).contains { pixel(image, x: $0, y: 32).x > 200 }
        #expect(right)
    }
}
