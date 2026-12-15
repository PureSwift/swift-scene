// QuickDraw 3D 1.6's draw regions, following Apple's "Draw Regions" in "Renderer Objects".

import SceneCore

/// `TQ3XDrawRegion`: the pixels a renderer that draws its own image draws it into.
///
/// QuickDraw 3D had a region for each monitor a window was on. A draw context over a pixmap has one, the part of the
/// pixmap its pane covers. A double-buffered context's region is drawn in memory of its own, in the machine's byte
/// order, and copied into the pixmap by `end()`; a single-buffered one's is the pixmap itself.
///
/// ```swift
/// guard let region = drawContext.drawRegion, region.isActive else { return }
/// let pixels = try region.start(clearing: true)
/// // Draw into `pixels`, the region's top left at `region.deviceOffset`.
/// region.end()
/// ```
public final class Q3DrawRegion {

    /// `TQ3XClipMaskState`: how much of a region shows.
    public enum ClipState: UInt32, Hashable, Sendable {
        case fullyExposed = 0
        case partiallyExposed = 1
        case notExposed = 2
    }

    /// The draw context the region is of, or nil once it's gone.
    public private(set) weak var drawContext: Q3PixmapDrawContext?

    /// `Q3XDrawRegion_SetRendererPrivate`: what a renderer keeps with the region, such as its Z buffer, freed with
    /// it.
    public var rendererData: AnyObject?

    private var backBuffer = UnsafeMutableRawBufferPointer(start: nil, count: 0)
    private var started: (pixels: Q3PixmapBuffer, isBackBuffer: Bool, pane: Pane)?
    private typealias Pane = (x: Int, y: Int, width: Int, height: Int)

    /// Whether `start` has given its pixels, and `end()` hasn't taken them back.
    public var isStarted: Bool { started != nil }

    init(_ drawContext: Q3PixmapDrawContext) {
        self.drawContext = drawContext
    }

    deinit { backBuffer.deallocate() }

    private var pane: Pane { drawContext?.paneRect ?? (0, 0, 0, 0) }

    /// The pane's rows and columns that are in the pixmap.
    private var visible: (columns: Range<Int>, rows: Range<Int>) { visible(of: pane) }

    private func visible(of pane: Pane) -> (columns: Range<Int>, rows: Range<Int>) {
        guard let pixmap = drawContext?.pixmap else { return (0..<0, 0..<0) }
        let left = max(0, pane.x), top = max(0, pane.y)
        return (left..<max(left, min(pixmap.width, pane.x + pane.width)), top..<max(top, min(pixmap.height, pane.y + pane.height)))
    }

    /// `Q3XDrawRegion_IsActive`: whether any of it is in the pixmap, so there's something to draw into.
    public var isActive: Bool { !visible.columns.isEmpty && !visible.rows.isEmpty }

    /// Whether it's drawn in memory of its own: for a double-buffered context, and for a pane that runs over the
    /// pixmap's edges, so a renderer may draw all of it.
    private var usesBackBuffer: Bool {
        let pane = pane, visible = visible
        return drawContext?.data.isDoubleBuffered ?? true || visible.columns.count != pane.width || visible.rows.count != pane.height
    }

    /// `Q3XDrawRegion_GetWindowScaleX` and `Y`: the pane's size in pixels.
    public var windowSize: SIMD2<Int> { SIMD2(pane.width, pane.height) }

    /// `Q3XDrawRegion_GetWindowOffsetX` and `Y`: where the pane starts in the pixmap.
    public var windowOffset: SIMD2<Int> { SIMD2(pane.x, pane.y) }

    /// `Q3XDrawRegion_GetDeviceScaleX` and `Y`: the size of the pane's part that's in the pixmap.
    public var deviceSize: SIMD2<Int> { SIMD2(visible.columns.count, visible.rows.count) }

    /// `Q3XDrawRegion_GetDeviceOffsetX` and `Y`: where the region starts in the pixels `start` gives. Zero when it's
    /// double-buffered.
    public var deviceOffset: SIMD2<Int> { usesBackBuffer ? .zero : windowOffset }

    /// `Q3XDrawRegion_GetDeviceTransform`: from the camera's frustum to the pixels `start` gives, x right and y down,
    /// with z as it is.
    public var deviceTransform: Q3Matrix4x4 {
        let half = SIMD2<Float>(windowSize) / 2, offset = SIMD2<Float>(deviceOffset)
        var m = Q3Matrix4x4.scale(Q3Vector3D(half.x, -half.y, 1))
        m[3, 0] = half.x + offset.x
        m[3, 1] = half.y + offset.y
        return m
    }

    /// `Q3XDrawRegion_GetClipFlags`: partly exposed when the draw context's mask clips it.
    public var clipState: ClipState {
        guard isActive else { return .notExposed }
        guard let drawContext, drawContext.data.maskState, drawContext.data.mask != nil else { return .fullyExposed }
        return .partiallyExposed
    }

    /// `Q3XDrawRegion_GetClipMask`: a set bit for each of the region's pixels that shows, from its own top left, or nil
    /// when all do. Its rows are whole 32-bit words.
    public var clipMask: Q3Bitmap? {
        guard clipState == .partiallyExposed, let mask = drawContext?.data.mask else { return nil }
        let pane = pane
        let rowBytes = (pane.width + 31) / 32 * 4
        var image = [UInt8](repeating: 0, count: rowBytes * pane.height)
        for y in 0..<pane.height {
            for x in 0..<pane.width where mask.contains(x: pane.x + x, y: pane.y + y) {
                image[y * rowBytes + x / 8] |= 0x80 >> UInt8(x % 8)
            }
        }
        return Q3Bitmap(image: image, width: pane.width, height: pane.height, rowBytes: rowBytes)
    }

    /// `Q3XDrawRegion_StartAccessToImageBuffer`: the pixels to draw into, until `end()`. Clearing fills the region with
    /// the draw context's colour, unless its clear method is `.none`; otherwise it holds the image as it is.
    @discardableResult
    public func start(clearing: Bool) throws(Q3Error) -> Q3PixmapBuffer {
        guard let drawContext, isActive else { throw .badDrawContext }
        if let started { return started.pixels }
        let pixmap = drawContext.pixmap, pane = pane, offset = deviceOffset
        let isBackBuffer = usesBackBuffer
        var pixels = pixmap
        if isBackBuffer {
            // Rows of whole 16-byte blocks.
            let rowBytes = (pane.width * pixmap.pixelType.bytesPerPixel + 15) & ~15
            if backBuffer.count != rowBytes * pane.height {
                backBuffer.deallocate()
                backBuffer = .allocate(byteCount: rowBytes * pane.height, alignment: 16)
                _ = backBuffer.initializeMemory(as: UInt8.self, repeating: 0)
            }
            pixels = Q3PixmapBuffer(bytes: backBuffer, width: pane.width, height: pane.height, rowBytes: rowBytes,
                                    pixelType: pixmap.pixelType, byteOrder: .native)
        }
        if clearing, drawContext.data.clearImageMethod == .withColor {
            // A single-buffered region's mask keeps the clear off the pixels it hides.
            pixels.fill(drawContext.data.clearImageColor, x: offset.x, y: offset.y, width: pane.width, height: pane.height,
                        mask: isBackBuffer ? nil : clipMask)
        } else if isBackBuffer {
            let visible = visible
            pixels.copy(pixmap, x: visible.columns.lowerBound, y: visible.rows.lowerBound, width: visible.columns.count,
                        height: visible.rows.count, toX: visible.columns.lowerBound - pane.x,
                        y: visible.rows.lowerBound - pane.y)
        }
        started = (pixels, isBackBuffer, pane)
        return pixels
    }

    /// `Q3XDrawRegion_End`: what was drawn is in the pixmap, where the draw context's mask shows it.
    public func end() {
        guard let started else { return }
        self.started = nil
        guard started.isBackBuffer, let drawContext, drawContext.pixmap.pixelType == started.pixels.pixelType else { return }
        // Where it was started, though the pane or pixmap may have changed since.
        let pane = started.pane, visible = visible(of: started.pane)
        guard !visible.rows.isEmpty else { return }
        drawContext.pixmap.copy(started.pixels, x: visible.columns.lowerBound - pane.x, y: visible.rows.lowerBound - pane.y,
                                width: visible.columns.count, height: visible.rows.count, toX: visible.columns.lowerBound,
                                y: visible.rows.lowerBound, mask: drawContext.data.maskState ? drawContext.data.mask : nil)
    }

    /// Ends drawing without putting a double-buffered image in the pixmap, as a cancelled frame does.
    func discard() {
        started = nil
    }
}

extension Q3Endian {
    /// The machine's byte order.
    public static var native: Q3Endian { UInt16(1).bigEndian == 1 ? .big : .little }
}

extension Q3PixmapBuffer {

    /// Fills a rectangle that's inside the pixmap with a colour, where `mask`, from the rectangle's top left, is set.
    func fill(_ color: Q3ColorARGB, x: Int, y: Int, width: Int, height: Int, mask: Q3Bitmap? = nil) {
        func byte(_ c: Float) -> UInt32 { UInt32((min(max(c, 0), 1) * 255).rounded()) }
        let value = pixelType.encode(SIMD4(byte(color.r), byte(color.g), byte(color.b), byte(color.a)))
        for row in 0..<height {
            for column in 0..<width where mask?.contains(x: column, y: row) ?? true {
                write(value, at: offset(x + column, y + row))
            }
        }
    }

    /// Copies a rectangle that's inside both pixmaps from one of the same pixel type, where `mask`, from this one's
    /// top left, is set.
    func copy(_ source: Q3PixmapBuffer, x: Int, y: Int, width: Int, height: Int, toX: Int, y toY: Int, mask: Q3Bitmap? = nil) {
        guard width > 0 else { return }
        for row in 0..<height {
            let from = source.offset(x, y + row), to = offset(toX, toY + row)
            if mask == nil, source.byteOrder == byteOrder {
                let count = width * pixelType.bytesPerPixel
                UnsafeMutableRawBufferPointer(rebasing: bytes[to..<to + count])
                    .copyMemory(from: UnsafeRawBufferPointer(rebasing: source.bytes[from..<from + count]))
                continue
            }
            let size = pixelType.bytesPerPixel
            for column in 0..<width where mask?.contains(x: toX + column, y: toY + row) ?? true {
                write(source.read(from + column * size), at: to + column * size)
            }
        }
    }

    private func offset(_ x: Int, _ y: Int) -> Int { y * rowBytes + x * pixelType.bytesPerPixel }
}
