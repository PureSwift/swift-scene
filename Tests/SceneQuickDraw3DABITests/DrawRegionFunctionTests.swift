import CQuickDraw3D
import Synchronization
import Testing
@testable import SceneQuickDraw3D
import SceneQuickDraw3DABI

private let deletedPrivates = Mutex(0)

/// QD3DDrawContext.h's draw regions: where a plug-in renderer draws its pixels.
@Suite(.serialized) struct DrawRegionFunctionTests {

    /// A 4 × 2 big-endian ARGB pixmap's draw context, cleared to blue, and its region between a frame's start and end.
    private func withRegion(_ pixels: inout [UInt8], isDoubleBuffered: Bool, pane: TQ3Area? = nil,
                            _ body: (TQ3DrawContextObject, TQ3XDrawRegion) throws -> Void) throws {
        try pixels.withUnsafeMutableBytes { bytes in
            var data = TQ3PixmapDrawContextData()
            data.drawContextData.clearImageMethod = kQ3ClearMethodWithColor
            data.drawContextData.clearImageColor = TQ3ColorARGB(a: 1, r: 0, g: 0, b: 1)
            data.drawContextData.doubleBufferState = isDoubleBuffered ? kQ3True : kQ3False
            if let pane {
                data.drawContextData.pane = pane
                data.drawContextData.paneState = kQ3True
            }
            data.pixmap = TQ3Pixmap(image: bytes.baseAddress!, width: 4, height: 2, rowBytes: 16, pixelSize: 32,
                                    pixelType: kQ3PixelTypeARGB32, bitOrder: kQ3EndianBig, byteOrder: kQ3EndianBig)
            let context = try #require(Q3PixmapDrawContext_New(&data))
            defer { _ = Q3Object_Dispose(context) }
            let engine = try #require(Unmanaged<AnyObject>.fromOpaque(UnsafeRawPointer(context)).takeUnretainedValue() as? Q3DrawContext)
            try engine.beginRegionFrame()
            var region: TQ3XDrawRegion?
            #expect(Q3XDrawContext_GetDrawRegion(context, &region) == kQ3Success)
            try body(context, try #require(region))
            try engine.endRegionFrame()
        }
    }

    @Test(arguments: [true, false]) func aRegionIsClearedAndDrawnInto(_ isDoubleBuffered: Bool) throws {
        var pixels = [UInt8](repeating: 0xAB, count: 32)
        try withRegion(&pixels, isDoubleBuffered: isDoubleBuffered) { _, region in
            var active = kQ3False, next: TQ3XDrawRegion? = region
            #expect(Q3XDrawRegion_IsActive(region, &active) == kQ3Success && active == kQ3True)
            #expect(Q3XDrawRegion_GetNextRegion(region, &next) == kQ3Success && next == nil)
            var descriptor: UnsafeMutablePointer<TQ3XDrawRegionDescriptor>?, image: UnsafeMutableRawPointer?
            #expect(Q3XDrawRegion_StartAccessToImageBuffer(region, TQ3XDrawRegionServices(kQ3XDrawRegionServicesClearFlag.rawValue),
                                                           &descriptor, &image) == kQ3Success)
            let layout = try #require(descriptor).pointee, buffer = try #require(image)
            #expect(layout.width == 4 && layout.height == 2 && layout.pixelSize == 4)
            // Red, as a 32-bit word in the region's own order.
            let word: UInt32 = 0xFFFF0000
            buffer.storeBytes(of: layout.byteOrder == kQ3EndianBig ? word.bigEndian : word.littleEndian, toByteOffset: 4, as: UInt32.self)
            #expect(Q3XDrawRegion_End(region) == kQ3Success)
        }
        #expect(Array(pixels[0..<4]) == [0xFF, 0, 0, 0xFF])
        #expect(Array(pixels[4..<8]) == [0xFF, 0xFF, 0, 0])
        #expect(Array(pixels[28..<32]) == [0xFF, 0, 0, 0xFF])
    }

    /// What's drawn goes where the region was when it was started, whatever the pane is by the end.
    @Test func thePaneMayChangeBeforeTheEnd() throws {
        var pixels = [UInt8](repeating: 0xAB, count: 32)
        let pane = TQ3Area(min: TQ3Point2D(x: 0, y: 0), max: TQ3Point2D(x: 1, y: 1))
        try withRegion(&pixels, isDoubleBuffered: true, pane: pane) { context, region in
            var descriptor: UnsafeMutablePointer<TQ3XDrawRegionDescriptor>?
            #expect(Q3XDrawRegion_Start(region, TQ3XDrawRegionServices(kQ3XDrawRegionServicesClearFlag.rawValue), &descriptor) == kQ3Success)
            var whole = TQ3Area(min: TQ3Point2D(x: 0, y: 0), max: TQ3Point2D(x: 4, y: 2))
            #expect(Q3DrawContext_SetPane(context, &whole) == kQ3Success)
            #expect(Q3XDrawRegion_End(region) == kQ3Success)
        }
        #expect(Array(pixels[0..<4]) == [0xFF, 0, 0, 0xFF])
        #expect(pixels[4...].allSatisfy { $0 == 0xAB })
    }

    @Test func theDeviceTransformPutsTheFrustumInThePane() throws {
        var pixels = [UInt8](repeating: 0, count: 32)
        let pane = TQ3Area(min: TQ3Point2D(x: 2, y: 0), max: TQ3Point2D(x: 4, y: 2))
        try withRegion(&pixels, isDoubleBuffered: false, pane: pane) { _, region in
            var scale: Float = 0, offset: Float = 0, matrix: UnsafeMutablePointer<TQ3Matrix4x4>?
            #expect(Q3XDrawRegion_GetDeviceScaleX(region, &scale) == kQ3Success && scale == 2)
            #expect(Q3XDrawRegion_GetDeviceScaleY(region, &scale) == kQ3Success && scale == 2)
            #expect(Q3XDrawRegion_GetDeviceOffsetX(region, &offset) == kQ3Success && offset == 2)
            #expect(Q3XDrawRegion_GetDeviceOffsetY(region, &offset) == kQ3Success && offset == 0)
            #expect(Q3XDrawRegion_GetWindowScaleX(region, &scale) == kQ3Success && scale == 2)
            #expect(Q3XDrawRegion_GetDeviceTransform(region, &matrix) == kQ3Success)
            // The frustum's top left corner is the pane's.
            var corner = TQ3Point3D(x: -1, y: 1, z: 0), device = TQ3Point3D()
            _ = Q3Point3D_Transform(&corner, try #require(matrix), &device)
            #expect(device.x == 2 && device.y == 0)
        }
    }

    @Test func aRendererKeepsItsOwnDataThere() throws {
        deletedPrivates.withLock { $0 = 0 }
        var pixels = [UInt8](repeating: 0, count: 32), value = 7
        try withUnsafePointer(to: &value) { value in
            try withRegion(&pixels, isDoubleBuffered: false) { _, region in
                var found: UnsafeMutableRawPointer?
                #expect(Q3XDrawRegion_GetRendererPrivate(region, &found) == kQ3Success && found == nil)
                #expect(Q3XDrawRegion_SetRendererPrivate(region, value) { _ in deletedPrivates.withLock { $0 += 1 } } == kQ3Success)
                #expect(Q3XDrawRegion_GetRendererPrivate(region, &found) == kQ3Success && found == UnsafeMutableRawPointer(mutating: value))
                var state = kQ3XClipMaskNotExposed, flag = kQ3True
                #expect(Q3XDrawRegion_GetClipFlags(region, &state) == kQ3Success && state == kQ3XClipMaskFullyExposed)
                #expect(Q3XDrawRegion_SetUseDefaultRendererFlag(region, kQ3False) == kQ3Success)
                #expect(Q3XDrawRegion_GetUseDefaultRendererFlag(region, &flag) == kQ3Success && flag == kQ3False)
                // QuickDraw's regions and devices exist only on the Mac OS.
                Q3ErrorManager.withOwnState {
                    var clip: RgnHandle?, device: GDHandle?
                    #expect(Q3XDrawRegion_GetClipRegion(region, &clip) == kQ3Failure)
                    #expect(Q3XDrawRegion_GetGDHandle(region, &device) == kQ3Failure)
                }
            }
        }
        // The draw context has gone, and the data with it.
        #expect(deletedPrivates.withLock { $0 } == 1)
    }
}
