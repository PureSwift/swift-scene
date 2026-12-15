import CQuickDraw3D
import Foundation
import SDL3Swift
import Testing
import SceneQuickDraw3DABI

/// Whether a window can be opened here: not on a headless build machine. SDL's video starts on the main thread.
@MainActor
func canOpenWindow() throws -> Bool {
    do {
        try SDL.initialize(subSystems: [.video])
        SDL.quit(subSystems: [.video])
        return true
    } catch {
        if ProcessInfo.processInfo.environment["SCENE_REQUIRE_RENDER_TESTS"] == "1" { throw error }
        return false
    }
}

/// A view drawn into a pixmap draw context through the C functions, as a game draws a frame, and the pixels read
/// back out of the program's pixmap.
@Suite(.serialized, .enabled("Needs a display") { try await canOpenWindow() })
@MainActor
struct PixmapDrawingTests {

    private let width = 32, height = 24

    /// A pixmap's pixel types and byte orders, with the bytes each pixel takes.
    @Test(arguments: [
        (kQ3PixelTypeARGB32, kQ3EndianBig, 4), (kQ3PixelTypeRGB32, kQ3EndianLittle, 4), (kQ3PixelTypeRGB24, kQ3EndianBig, 3),
        (kQ3PixelTypeRGB16, kQ3EndianBig, 2), (kQ3PixelTypeARGB16, kQ3EndianLittle, 2), (kQ3PixelTypeRGB16_565, kQ3EndianBig, 2),
    ])
    func aTriangleIsDrawnIntoThePixmap(_ type: TQ3PixelType, _ order: TQ3Endian, _ size: Int) throws {
        var pixels = [UInt8](repeating: 0xAB, count: width * height * size)
        try pixels.withUnsafeMutableBytes { bytes in
            let pixmap = TQ3Pixmap(image: bytes.baseAddress!, width: TQ3Uns32(width), height: TQ3Uns32(height),
                                   rowBytes: TQ3Uns32(width * size), pixelSize: TQ3Uns32(size == 2 ? 16 : size * 8),
                                   pixelType: type, bitOrder: order, byteOrder: order)
            try draw(into: pixmap)
        }
        // Red where the triangle covers the middle, the clear colour in the corner.
        let middle = pixel(pixels, x: width / 2, y: height / 2, type: type, order: order, size: size)
        #expect(middle.r > 240 && middle.g < 16 && middle.b < 16, "\(middle)")
        let corner = pixel(pixels, x: 0, y: 0, type: type, order: order, size: size)
        #expect(corner.r < 16 && corner.g < 16 && corner.b > 240, "\(corner)")
    }

    @Test func onlyThePaneIsDrawnInto() throws {
        var pixels = [UInt8](repeating: 0xAB, count: width * height * 4)
        try pixels.withUnsafeMutableBytes { bytes in
            try draw(into: argb32(bytes), pane: TQ3Area(min: TQ3Point2D(x: 8, y: 6), max: TQ3Point2D(x: 24, y: 18)))
        }
        // Outside the pane, the pixmap is as it was; the pane is cleared, and the triangle drawn in its middle.
        #expect(Array(pixels[0..<4]) == [0xAB, 0xAB, 0xAB, 0xAB])
        let edge = pixel(pixels, x: 9, y: 7)
        #expect(edge.r < 16 && edge.b > 240, "\(edge)")
        let middle = pixel(pixels, x: 16, y: 12)
        #expect(middle.r > 240 && middle.b < 16, "\(middle)")
    }

    @Test func withNoClearWhatWasThereStays() throws {
        // Green throughout, before the frame.
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for p in stride(from: 0, to: pixels.count, by: 4) { pixels[p] = 0xFF; pixels[p + 2] = 0xFF }
        try pixels.withUnsafeMutableBytes { bytes in try draw(into: argb32(bytes), clear: kQ3ClearMethodNone) }
        let corner = pixel(pixels, x: 0, y: 0)
        #expect(corner.g == 255 && corner.r == 0 && corner.b == 0, "\(corner)")
        let middle = pixel(pixels, x: width / 2, y: height / 2)
        #expect(middle.r > 240 && middle.g < 16, "\(middle)")
    }

    /// QuickDraw 3D's colours are written as they are, with no gamma: half grey on a quarter grey.
    @Test func coloursAreWrittenAsGiven() throws {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        try pixels.withUnsafeMutableBytes { bytes in
            try draw(into: argb32(bytes), background: TQ3ColorARGB(a: 1, r: 0.25, g: 0.25, b: 0.25),
                     colour: TQ3ColorRGB(r: 0.5, g: 0.5, b: 0.5))
        }
        let middle = pixel(pixels, x: width / 2, y: height / 2), corner = pixel(pixels, x: 0, y: 0)
        #expect(abs(middle.r - 128) <= 1 && middle.g == middle.r && middle.b == middle.r, "\(middle)")
        #expect(abs(corner.r - 64) <= 1, "\(corner)")
    }

    /// The anti-alias style smooths the triangle's edges, red into blue, and only when it's on and for surfaces.
    @Test func theAntiAliasStyleSmoothsEdges() throws {
        func blends(_ style: TQ3AntiAliasStyleData?) throws -> Int {
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            try pixels.withUnsafeMutableBytes { bytes in
                try draw(into: argb32(bytes)) { view in
                    guard var style else { return }
                    #expect(Q3AntiAliasStyle_Submit(&style, view) == kQ3Success)
                }
            }
            return (0..<width * height).count { i in
                let red = pixel(pixels, x: i % width, y: i / width).r
                return red > 8 && red < 247
            }
        }
        let filled = kQ3AntiAliasModeMaskFilled.rawValue, edges = kQ3AntiAliasModeMaskEdges.rawValue
        #expect(try blends(nil) == 0)
        #expect(try blends(TQ3AntiAliasStyleData(state: kQ3Off, mode: filled, quality: 1)) == 0)
        #expect(try blends(TQ3AntiAliasStyleData(state: kQ3On, mode: edges, quality: 1)) == 0)
        #expect(try blends(TQ3AntiAliasStyleData(state: kQ3On, mode: filled, quality: 1)) > 10)
    }

    // MARK: Helpers

    private func argb32(_ bytes: UnsafeMutableRawBufferPointer) -> TQ3Pixmap {
        TQ3Pixmap(image: bytes.baseAddress!, width: TQ3Uns32(width), height: TQ3Uns32(height), rowBytes: TQ3Uns32(width * 4),
                  pixelSize: 32, pixelType: kQ3PixelTypeARGB32, bitOrder: kQ3EndianBig, byteOrder: kQ3EndianBig)
    }

    /// Draws a triangle across the middle, red on blue unless told otherwise, as a game draws a frame: rendering,
    /// with the matrices a game reads in the loop, then syncing.
    private func draw(into pixmap: TQ3Pixmap, pane: TQ3Area? = nil,
                      clear: TQ3DrawContextClearImageMethod = kQ3ClearMethodWithColor,
                      background: TQ3ColorARGB = TQ3ColorARGB(a: 1, r: 0, g: 0, b: 1),
                      colour: TQ3ColorRGB = TQ3ColorRGB(r: 1, g: 0, b: 0),
                      style: (TQ3ViewObject) -> Void = { _ in }) throws {
        var contextData = TQ3PixmapDrawContextData(
            drawContextData: TQ3DrawContextData(clearImageMethod: clear,
                                                clearImageColor: background,
                                                pane: pane ?? TQ3Area(), paneState: TQ3Boolean(pane != nil ? 1 : 0),
                                                mask: TQ3Bitmap(), maskState: kQ3False, doubleBufferState: kQ3True),
            pixmap: pixmap)
        let context = try #require(Q3PixmapDrawContext_New(&contextData))
        let size = pane.map { ($0.max.x - $0.min.x, $0.max.y - $0.min.y) } ?? (Float(width), Float(height))
        var cameraData = TQ3ViewAngleAspectCameraData(
            cameraData: TQ3CameraData(placement: TQ3CameraPlacement(cameraLocation: TQ3Point3D(x: 0, y: 0, z: 5),
                                                                    pointOfInterest: TQ3Point3D(),
                                                                    upVector: TQ3Vector3D(x: 0, y: 1, z: 0)),
                                      range: TQ3CameraRange(hither: 0.1, yon: 100),
                                      viewPort: TQ3CameraViewPort(origin: TQ3Point2D(x: -1, y: 1), width: 2, height: 2)),
            fov: 1, aspectRatioXToY: size.0 / size.1)
        let camera = try #require(Q3ViewAngleAspectCamera_New(&cameraData))
        let view = try #require(Q3View_New())
        defer { _ = Q3Object_Dispose(view) }
        #expect(Q3View_SetDrawContext(view, context) == kQ3Success)
        #expect(Q3View_SetCamera(view, camera) == kQ3Success)
        #expect(Q3View_SetRendererByType(view, kQ3RendererTypeInteractive) == kQ3Success)
        _ = Q3Object_Dispose(context)
        _ = Q3Object_Dispose(camera)

        var diffuse = colour
        let attributes = try #require(Q3AttributeSet_New())
        defer { _ = Q3Object_Dispose(attributes) }
        #expect(Q3AttributeSet_Add(attributes, kQ3AttributeTypeDiffuseColor.rawValue, &diffuse) == kQ3Success)
        func vertex(_ x: Float, _ y: Float) -> TQ3Vertex3D { TQ3Vertex3D(point: TQ3Point3D(x: x, y: y, z: 0), attributeSet: nil) }
        var data = TQ3TriangleData(vertices: (vertex(-1, -1), vertex(1, -1), vertex(0, 1)), triangleAttributeSet: attributes)
        let triangle = try #require(Q3Triangle_New(&data))
        defer { _ = Q3Object_Dispose(triangle) }

        #expect(Q3View_StartRendering(view) == kQ3Success)
        var matrix = TQ3Matrix4x4()
        var status: TQ3ViewStatus
        repeat {
            style(view)
            #expect(Q3Object_Submit(triangle, view) == kQ3Success)
            #expect(Q3View_GetWorldToFrustumMatrixState(view, &matrix) == kQ3Success)
            #expect(Q3View_GetFrustumToWindowMatrixState(view, &matrix) == kQ3Success)
            status = Q3View_EndRendering(view)
        } while status == kQ3ViewStatusRetraverse
        #expect(status == kQ3ViewStatusDone)
        #expect(Q3View_Sync(view) == kQ3Success)
    }

    /// A pixel's colour in 8 bits a channel, read as QuickDraw 3D lays out each pixel type.
    private func pixel(_ pixels: [UInt8], x: Int, y: Int, type: TQ3PixelType = kQ3PixelTypeARGB32,
                       order: TQ3Endian = kQ3EndianBig, size: Int = 4) -> (r: Int, g: Int, b: Int) {
        let at = (y * width + x) * size
        var value = 0
        for i in 0..<size { value = value << 8 | Int(pixels[at + (order == kQ3EndianLittle ? size - 1 - i : i)]) }
        switch type {
        case kQ3PixelTypeRGB16, kQ3PixelTypeARGB16:
            return ((value >> 10 & 0x1F) << 3, (value >> 5 & 0x1F) << 3, (value & 0x1F) << 3)
        case kQ3PixelTypeRGB16_565:
            return ((value >> 11 & 0x1F) << 3, (value >> 5 & 0x3F) << 2, (value & 0x1F) << 3)
        default:
            return (value >> 16 & 0xFF, value >> 8 & 0xFF, value & 0xFF)
        }
    }
}
