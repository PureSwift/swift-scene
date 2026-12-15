import Testing
import SceneCore
@testable import SceneQuickDraw3D

/// A pixmap draw context's frames, drawn by a stand-in for the snapshot backend, written into the pixmap.
@Suite struct PixmapDrawContextTests {

    /// An image of one colour, the size of the frame's target, as a backend that drew nothing but the clear would
    /// give it back.
    private func solid(_ rgba: [UInt8]) -> (RecordedCommandBuffer) throws(Q3Error) -> ImageBuffer {
        { frame in
            ImageBuffer(width: frame.target.width, height: frame.target.height, format: .rgba8,
                        pixels: Array([[UInt8]](repeating: rgba, count: frame.target.width * frame.target.height).joined()))
        }
    }

    private func frame(_ context: Q3PixmapDrawContext) throws {
        try context.beginFrame()
        try context.endFrame()
    }

    @Test(arguments: [
        (Q3PixelType.argb32, Q3Endian.big, [0x80, 0x10, 0x20, 0x30] as [UInt8]),
        (.argb32, .little, [0x30, 0x20, 0x10, 0x80]),
        (.rgb32, .big, [0xFF, 0x10, 0x20, 0x30]),
        (.rgb24, .big, [0x10, 0x20, 0x30]),
        // 5 bits a channel: 0x10 → 2, 0x20 → 4, 0x30 → 6.
        (.rgb16, .big, [0x08, 0x86]),
        (.argb16, .little, [0x86, 0x88]),
        // 0x20 in 6 bits is 8.
        (.rgb16_565, .big, [0x11, 0x06]),
    ])
    func eachPixelTypeIsWrittenInItsByteOrder(_ type: Q3PixelType, _ order: Q3Endian, _ expected: [UInt8]) throws {
        var bytes = [UInt8](repeating: 0, count: type.bytesPerPixel)
        try bytes.withUnsafeMutableBytes { buffer in
            let context = Q3PixmapDrawContext(pixmap: Q3PixmapBuffer(bytes: buffer, width: 1, height: 1,
                                                                    rowBytes: type.bytesPerPixel, pixelType: type,
                                                                    byteOrder: order))
            context.rasterize = solid([0x10, 0x20, 0x30, 0x80])
            try frame(context)
        }
        #expect(bytes == expected)
    }

    @Test func thePaneIsWhereTheFrameGoesClippedToThePixmap() throws {
        var bytes = [UInt8](repeating: 0xAB, count: 4 * 4 * 4)
        var target: RenderTargetDescriptor?
        try bytes.withUnsafeMutableBytes { buffer in
            let context = Q3PixmapDrawContext(
                pixmap: Q3PixmapBuffer(bytes: buffer, width: 4, height: 4, rowBytes: 16, pixelType: .argb32),
                data: Q3DrawContextData(clearImageColor: Q3ColorARGB(a: 1, r: 0, g: 0, b: 1),
                                        pane: Q3Area(min: Q3Point2D(2, 1), max: Q3Point2D(6, 3))))
            let draw = solid([0xFF, 0, 0, 0xFF])
            context.rasterize = { frame throws(Q3Error) in
                target = frame.target
                return try draw(frame)
            }
            try frame(context)
        }
        // A target the pane's size, cleared with the context's colour.
        #expect(target?.width == 4 && target?.height == 2 && target?.clearColor == SIMD4(0, 0, 1, 1))
        // Rows 1 and 2, from column 2 to the pixmap's edge.
        for y in 0..<4 {
            for x in 0..<4 {
                let pixel = Array(bytes[(y * 4 + x) * 4 ..< (y * 4 + x) * 4 + 4])
                let drawn = (1...2).contains(y) && x >= 2
                #expect(pixel == (drawn ? [0xFF, 0xFF, 0, 0] : [0xAB, 0xAB, 0xAB, 0xAB]), "(\(x), \(y))")
            }
        }
    }

    @Test func withNoClearTheFrameIsLaidOverThePixmap() throws {
        // A green pixmap; the frame, over clear black, is transparent, half red, and red.
        var bytes: [UInt8] = [0xFF, 0, 0xFF, 0, 0xFF, 0, 0xFF, 0, 0xFF, 0, 0xFF, 0]
        var target: RenderTargetDescriptor?
        try bytes.withUnsafeMutableBytes { buffer in
            let context = Q3PixmapDrawContext(
                pixmap: Q3PixmapBuffer(bytes: buffer, width: 3, height: 1, rowBytes: 12, pixelType: .argb32),
                data: Q3DrawContextData(clearImageMethod: .none))
            context.rasterize = { frame throws(Q3Error) in
                target = frame.target
                return ImageBuffer(width: 3, height: 1, format: .rgba8, pixels: [0, 0, 0, 0, 0x80, 0, 0, 0x80, 0xFF, 0, 0, 0xFF])
            }
            try frame(context)
        }
        #expect(target?.clearColor == SIMD4(0, 0, 0, 0))
        #expect(bytes == [0xFF, 0, 0xFF, 0, 0xFF, 0x80, 0x7F, 0, 0xFF, 0xFF, 0, 0])
    }

    /// Only the pixels whose mask bits are set are drawn, while the mask state is on, in either bit order.
    @Test(arguments: [(Q3Endian.big, UInt8(0b1010_0000)), (.little, 0b0000_0101)])
    func theMaskClipsTheFrame(_ order: Q3Endian, _ bits: UInt8) throws {
        var bytes = [UInt8](repeating: 0xAB, count: 4 * 2 * 4)
        try bytes.withUnsafeMutableBytes { buffer in
            var data = Q3DrawContextData()
            data.mask = Q3Bitmap(image: [bits, 0xFF], width: 4, height: 2, rowBytes: 1, bitOrder: order)
            let context = Q3PixmapDrawContext(
                pixmap: Q3PixmapBuffer(bytes: buffer, width: 4, height: 2, rowBytes: 16, pixelType: .argb32), data: data)
            context.rasterize = solid([0xFF, 0, 0, 0xFF])
            // Kept but unused while the state is off.
            try frame(context)
            #expect(buffer.allSatisfy { $0 != 0xAB })
            buffer.initializeMemory(as: UInt8.self, repeating: 0xAB)
            context.data.maskState = true
            try frame(context)
        }
        // Columns 0 and 2 of the first row, and all of the second.
        for y in 0..<2 {
            for x in 0..<4 {
                let pixel = Array(bytes[(y * 4 + x) * 4 ..< (y * 4 + x) * 4 + 4])
                let drawn = y == 1 || x % 2 == 0
                #expect(pixel == (drawn ? [0xFF, 0xFF, 0, 0] : [0xAB, 0xAB, 0xAB, 0xAB]), "(\(x), \(y))")
            }
        }
    }

    @Test func withoutARasterizerFramesRunAndDrawNothing() throws {
        var bytes = [UInt8](repeating: 0xAB, count: 4)
        try bytes.withUnsafeMutableBytes { buffer in
            let context = Q3PixmapDrawContext(pixmap: Q3PixmapBuffer(bytes: buffer, width: 1, height: 1, rowBytes: 4,
                                                                    pixelType: .argb32))
            #expect(context.isType(.pixmapDrawContext) && context.pane.max == Q3Point2D(1, 1))
            try frame(context)
            #expect(throws: Q3Error.renderingNotStarted) { try context.endFrame() }
        }
        #expect(bytes == [0xAB, 0xAB, 0xAB, 0xAB])
    }

    /// A window made smaller than what's drawn in it leaves some of that outside, or all of it.
    @Test(arguments: [(-1, 0, 2), (3, 0, 2), (4, 0, 0), (9, 9, 0), (-2, 0, 0), (-9, -9, 0), (0, 4, 0), (2, 3, 2)])
    func whatsOutsideThePixmapIsLeftOut(_ x: Int, _ y: Int, _ written: Int) throws {
        var bytes = [UInt8](repeating: 0, count: 64)
        bytes.withUnsafeMutableBytes { buffer in
            Q3PixmapBuffer(bytes: buffer, width: 4, height: 4, rowBytes: 16, pixelType: .argb32)
                .write(ImageBuffer(width: 2, height: 2, format: .rgba8, pixels: Array(repeating: 255, count: 16)), x: x, y: y, over: false)
        }
        #expect(bytes.count { $0 == 255 } == written * 4)
    }
}
