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
    private func render(renderer: Q3Renderer? = nil, clear: Q3ColorARGB = Q3ColorARGB(a: 1, r: 0, g: 0, b: 0),
                        _ submit: (Q3View) throws -> Void) throws -> ImageBuffer {
        let backend = try SDLRenderBackend(title: "QuickDraw 3D", width: 64, height: 64, sampleCount: 0, isResizable: false, isHidden: true)
        let context = Q3BackendDrawContext(backend: backend, width: 64, height: 64,
                                           data: Q3DrawContextData(clearImageColor: clear))
        var image: ImageBuffer?
        context.finishFrame = { backend, frame in image = try backend.snapshot(frame) }
        let view = Q3View(defaultsFor: context)
        context.dispose()
        if let renderer { view.renderer = renderer }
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

    /// QuickDraw 3D draws its colours as they are, with no gamma: half grey is 128, the clear colour's quarter 64.
    @Test func drawsColoursAsGiven() throws {
        let grey = Q3AttributeSet([.diffuseColor(Q3ColorRGB(0.5, 0.5, 0.5))])
        let box = Q3Box(Q3BoxData(origin: Q3Point3D(-1, -1, -1), orientation: Q3Vector3D(0, 2, 0),
                                  majorAxis: Q3Vector3D(0, 0, 2), minorAxis: Q3Vector3D(2, 0, 0)), attributeSet: grey)
        grey.dispose()
        let image = try render(clear: Q3ColorARGB(a: 1, r: 0.25, g: 0.25, b: 0.25)) { view in try view.submit(box) }
        let centre = pixel(image, x: 32, y: 32), corner = pixel(image, x: 1, y: 1)
        #expect(abs(centre.x - 128) <= 1 && centre.x == centre.y && centre.y == centre.z, "\(centre)")
        #expect(abs(corner.x - 64) <= 1, "\(corner)")
    }

    @Test func drawsABoxAsAWireFrame() throws {
        let box = redBox()
        let image = try render(renderer: Q3WireFrameRenderer()) { view in
            try view.submit(Q3IlluminationShader(.phong))
            try view.submit(box)
        }
        // Lines only: the front face is the background but for its edges and the diagonal splitting it, which cross the middle row in red.
        #expect(pixel(image, x: 32, y: 28) == SIMD4(0, 0, 0, 255))
        #expect(pixel(image, x: 28, y: 32) == SIMD4(0, 0, 0, 255))
        let row = (0..<64).map { pixel(image, x: $0, y: 32) }
        #expect(row.contains { $0.x > 240 && $0.y < 16 && $0.z < 16 }, "\(row)")
        #expect(row.allSatisfy { $0.y < 16 && $0.z < 16 })
    }

    @Test func lightsABoxByTheDefaultLights() throws {
        let box = redBox()
        let lambert = Q3IlluminationShader(.lambert)
        let image = try render { view in
            try view.submit(lambert)
            try view.submit(box)
        }
        // The directional light shines at 45° to the front face, and the ambient light adds a tenth: 0.807 of red,
        // with no gamma.
        let centre = pixel(image, x: 32, y: 32)
        #expect(abs(centre.x - 206) <= 3 && centre.y < 16 && centre.z < 16, "\(centre)")
    }

    @Test func drawsMarkersOnTopPixelForPixel() throws {
        let box = redBox()
        // Eight pixels by two: the left half of the first row set, the right half of the second.
        let green = Q3AttributeSet([.diffuseColor(Q3ColorRGB(0, 1, 0))])
        let bitmap = Q3Bitmap(image: [0xF0, 0x0F], width: 8, height: 2, rowBytes: 1)
        let marker = Q3Marker(Q3MarkerData(location: Q3Point3D(0, 0, 0), xOffset: -4, yOffset: -4, bitmap: bitmap), attributeSet: green)
        green.dispose()
        // ARGB: opaque blue, then opaque yellow.
        let pixmap = Q3StoragePixmap(image: [0xFF, 0x00, 0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0x00], width: 2, height: 1, rowBytes: 8, pixelType: .argb32)
        let pixmapMarker = Q3PixmapMarker(Q3PixmapMarkerData(position: Q3Point3D(0, 0, 0), xOffset: 2, yOffset: 4, pixmap: pixmap))
        let image = try render { view in
            try view.submit(box)
            try view.submit(marker)
            try view.submit(pixmapMarker)
        }
        // The bitmap's top-left is 4 pixels up and left of the centre, over the box; its clear bits show the box.
        for x in 28..<32 {
            #expect(pixel(image, x: x, y: 28) == SIMD4(0, 255, 0, 255), "\(x)")
            #expect(pixel(image, x: x, y: 29).x > 240, "\(x)")
        }
        for x in 32..<36 {
            #expect(pixel(image, x: x, y: 28).x > 240, "\(x)")
            #expect(pixel(image, x: x, y: 29) == SIMD4(0, 255, 0, 255), "\(x)")
        }
        #expect(pixel(image, x: 27, y: 28).x > 240)
        // The pixmap's pixels, blue then yellow, below and right of the centre.
        #expect(pixel(image, x: 34, y: 36) == SIMD4(0, 0, 255, 255))
        #expect(pixel(image, x: 35, y: 36) == SIMD4(255, 255, 0, 255))
        #expect(pixel(image, x: 36, y: 36).x > 240 && pixel(image, x: 36, y: 36).y < 16)
    }

    @Test func leavesOutMarkersBehindTheCamera() throws {
        let bitmap = Q3Bitmap(image: [0xFF], width: 8, height: 1, rowBytes: 1)
        let marker = Q3Marker(Q3MarkerData(location: Q3Point3D(0, 0, 100), bitmap: bitmap))
        let image = try render { view in try view.submit(marker) }
        #expect(!(0..<64).contains { x in (0..<64).contains { y in pixel(image, x: x, y: y) != SIMD4(0, 0, 0, 255) } })
    }

    /// The red box's centre pixel in blue fog.
    private func fogged(_ mode: Q3FogStyle.Mode, start: Float = 0, end: Float = 1, density: Float = 0.5) throws -> SIMD4<Int> {
        let box = redBox()
        let fog = Q3Style(.fog(Q3FogStyle(isOn: true, mode: mode, fogStart: start, fogEnd: end, density: density,
                                          color: Q3ColorARGB(a: 1, r: 0, g: 0, b: 1))))
        let image = try render { view in
            try view.submit(fog)
            try view.submit(box)
        }
        return pixel(image, x: 32, y: 32)
    }

    @Test func fadesIntoFogByDistance() throws {
        // The box is farther than the fog's end: all fog.
        let thick = try fogged(.linear, start: 0, end: 1)
        #expect(thick.x < 16 && thick.z > 240, "\(thick)")
        // It's nearer than the fog's start: none.
        let thin = try fogged(.linear, start: 100, end: 200)
        #expect(thin.x > 240 && thin.z < 16, "\(thin)")
        // Exponential fog falls off with density.
        let light = try fogged(.exponential, density: 0.01), heavy = try fogged(.exponential, density: 0.5)
        #expect(light.x > heavy.x && light.z < heavy.z, "\(light) \(heavy)")
        let squared = try fogged(.exponentialSquared, density: 0.01)
        #expect(squared.x > light.x, "\(squared) \(light)")
        // Alpha fog draws none.
        let alpha = try fogged(.alpha, start: 0, end: 1)
        #expect(alpha.x > 240 && alpha.z < 16, "\(alpha)")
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
