// QuickDraw 3D's pixmap draw contexts, following Apple's "Draw Context Objects" and Quesa's E3DrawContext.cpp.
// Copyright (c) 1999-2021, Quesa Developers. All rights reserved.
// Licensed under the BSD 3-Clause License; see LICENSE-Quesa.

import SceneCore

/// A pixmap in its owner's memory, written in place: what a pixmap draw context draws into. Rows run from the top,
/// `rowBytes` apart, in `pixelType`'s format, each pixel's bytes in `byteOrder`.
public struct Q3PixmapBuffer {
    /// At least `rowBytes × height` bytes, owned by whoever made the pixmap.
    public var bytes: UnsafeMutableRawBufferPointer
    public var width: Int
    public var height: Int
    public var rowBytes: Int
    public var pixelType: Q3PixelType
    public var byteOrder: Q3Endian

    public init(bytes: UnsafeMutableRawBufferPointer, width: Int, height: Int, rowBytes: Int, pixelType: Q3PixelType,
                byteOrder: Q3Endian = .big) {
        self.bytes = bytes
        self.width = width
        self.height = height
        self.rowBytes = rowBytes
        self.pixelType = pixelType
        self.byteOrder = byteOrder
    }

    /// Writes an RGBA image with its top left at (x, y), clipped to the pixmap, and to the mask's set bits when
    /// there is one, a pixmap pixel to a bit. With `over`, the image is laid over what's there, its colours taken as
    /// already multiplied by their alpha, as a frame drawn over clear black leaves them; without, it replaces it.
    public func write(_ image: ImageBuffer, x: Int, y: Int, over: Bool, mask: Q3Bitmap? = nil) {
        precondition(image.format == .rgba8, "an RGBA image")
        let size = pixelType.bytesPerPixel
        let right = min(width, x + image.width), bottom = min(height, y + image.height)
        guard max(0, x) < right, max(0, y) < bottom else { return }
        let columns = max(0, x)..<right, rows = max(0, y)..<bottom
        for row in rows {
            let line = row * rowBytes
            guard line + columns.upperBound * size <= bytes.count else { return }
            for column in columns {
                let source = (row - y) * image.bytesPerRow + (column - x) * 4
                var rgba = SIMD4<UInt32>(UInt32(image.pixels[source]), UInt32(image.pixels[source + 1]),
                                         UInt32(image.pixels[source + 2]), UInt32(image.pixels[source + 3]))
                if let mask, !mask.contains(x: column, y: row) { continue }
                let at = line + column * size
                if over {
                    guard rgba.w > 0 else { continue }
                    if rgba.w < 255 {
                        let below = pixelType.decode(read(at))
                        rgba = rgba &+ (below &* (255 &- rgba.w) &+ 127) / 255
                        rgba = rgba.replacing(with: 255, where: rgba .> 255)
                    }
                }
                write(pixelType.encode(rgba), at: at)
            }
        }
    }

    func read(_ at: Int) -> UInt32 {
        let size = pixelType.bytesPerPixel
        var value: UInt32 = 0
        for i in 0..<size {
            value = value << 8 | UInt32(bytes[at + (byteOrder == .little ? size - 1 - i : i)])
        }
        return value
    }

    func write(_ value: UInt32, at: Int) {
        let size = pixelType.bytesPerPixel
        for i in 0..<size {
            bytes[at + (byteOrder == .little ? i : size - 1 - i)] = UInt8(truncatingIfNeeded: value >> (8 * i))
        }
    }
}

extension Q3PixmapBuffer: Equatable {

    /// No pixels: a pixmap draw context that has none yet draws nothing.
    public static var empty: Q3PixmapBuffer {
        Q3PixmapBuffer(bytes: UnsafeMutableRawBufferPointer(start: nil, count: 0), width: 0, height: 0, rowBytes: 0,
                       pixelType: .argb32)
    }

    /// The same pixels: the same memory, laid out the same way.
    public static func == (a: Q3PixmapBuffer, b: Q3PixmapBuffer) -> Bool {
        a.bytes.baseAddress == b.bytes.baseAddress && a.bytes.count == b.bytes.count && a.width == b.width
            && a.height == b.height && a.rowBytes == b.rowBytes && a.pixelType == b.pixelType
            && a.byteOrder == b.byteOrder
    }
}

extension Q3PixelType {

    /// A pixel's value from 8-bit RGBA. A type without alpha writes its spare bits clear, but for RGB32's top
    /// byte, which is opaque.
    func encode(_ c: SIMD4<UInt32>) -> UInt32 {
        switch self {
        case .rgb32: 0xFF00_0000 | c.x << 16 | c.y << 8 | c.z
        case .argb32: c.w << 24 | c.x << 16 | c.y << 8 | c.z
        case .rgb24: c.x << 16 | c.y << 8 | c.z
        case .rgb16: (c.x >> 3) << 10 | (c.y >> 3) << 5 | c.z >> 3
        case .argb16: (c.w >= 128 ? 0x8000 : 0) | (c.x >> 3) << 10 | (c.y >> 3) << 5 | c.z >> 3
        case .rgb16_565: (c.x >> 3) << 11 | (c.y >> 2) << 5 | c.z >> 3
        }
    }

    /// 8-bit RGBA from a pixel's value.
    func decode(_ v: UInt32) -> SIMD4<UInt32> {
        func five(_ c: UInt32) -> UInt32 { let c = c & 0x1F; return c << 3 | c >> 2 }
        func six(_ c: UInt32) -> UInt32 { let c = c & 0x3F; return c << 2 | c >> 4 }
        switch self {
        case .rgb32, .rgb24: return SIMD4(v >> 16 & 0xFF, v >> 8 & 0xFF, v & 0xFF, 255)
        case .argb32: return SIMD4(v >> 16 & 0xFF, v >> 8 & 0xFF, v & 0xFF, v >> 24)
        case .rgb16: return SIMD4(five(v >> 10), five(v >> 5), five(v), 255)
        case .argb16: return SIMD4(five(v >> 10), five(v >> 5), five(v), v & 0x8000 != 0 ? 255 : 0)
        case .rgb16_565: return SIMD4(five(v >> 11), six(v >> 5), five(v), 255)
        }
    }
}

/// `Q3PixmapDrawContext_New`: a draw context drawing into a pixmap in memory.
///
/// Each frame is drawn by `rasterize`, a snapshot backend's (`SDLOffscreenRenderBackend.snapshot`), into an image
/// the size of the pane, and written into the pixmap at the pane's top left. Without `rasterize`, frames run and
/// draw nothing. With the clear method `.none`, the frame is drawn over clear black and laid over the pixmap, so
/// what was there stays where nothing is drawn.
open class Q3PixmapDrawContext: Q3DrawContext {

    public var pixmap: Q3PixmapBuffer { didSet { edited() } }

    /// Draws a frame's commands and reads the pixels back, rows from the top.
    public var rasterize: ((RecordedCommandBuffer) throws(Q3Error) -> ImageBuffer)?

    private var frame: RecordedCommandBuffer?
    private var region: Q3DrawRegion?

    /// The pane's pixels, for a renderer that draws its own image. It's the same region for as long as the draw
    /// context lives.
    override public var drawRegion: Q3DrawRegion? {
        if let region { return region }
        let made = Q3DrawRegion(self)
        region = made
        return made
    }

    public init(pixmap: Q3PixmapBuffer, data: Q3DrawContextData = Q3DrawContextData()) {
        self.pixmap = pixmap
        super.init(data: data)
    }

    override open class var typeHierarchy: [Q3ObjectType] { [.shared, .drawContext, .pixmapDrawContext] }

    override open var size: (width: Int, height: Int) { (pixmap.width, pixmap.height) }

    /// The pane in whole pixels: its top left, width and height.
    var paneRect: (x: Int, y: Int, width: Int, height: Int) {
        let pane = pane
        let x = Int(pane.min.x.rounded()), y = Int(pane.min.y.rounded())
        return (x, y, max(0, Int(pane.max.x.rounded()) - x), max(0, Int(pane.max.y.rounded()) - y))
    }

    override open func beginFrame() throws(Q3Error) {
        let rect = paneRect
        let clear = data.clearImageMethod == .withColor ? renderTarget.clearColor : SIMD4<Float>(0, 0, 0, 0)
        frame = RecordedCommandBuffer(target: RenderTargetDescriptor(width: rect.width, height: rect.height,
                                                                     clearColor: clear, colorSpace: .display))
    }

    override open func encode(_ command: RenderCommand) {
        frame?.encode(command)
    }

    override open func setSampleCount(_ count: Int) {
        frame?.target.sampleCount = count
    }

    override open func cancelFrame() {
        frame = nil
    }

    override open func draw(_ image: ImageBuffer, x: Int, y: Int) throws(Q3Error) {
        pixmap.write(image, x: x, y: y, over: false)
    }

    override open func endRegionFrame() throws(Q3Error) {
        region?.end()
    }

    override open func cancelRegionFrame() {
        region?.discard()
    }

    override open func endFrame() throws(Q3Error) {
        guard let frame else { throw .renderingNotStarted }
        self.frame = nil
        guard let rasterize, frame.target.width > 0, frame.target.height > 0 else { return }
        let image = try rasterize(frame)
        let rect = paneRect
        pixmap.write(image, x: rect.x, y: rect.y, over: data.clearImageMethod == .none,
                     mask: data.maskState ? data.mask : nil)
    }
}
