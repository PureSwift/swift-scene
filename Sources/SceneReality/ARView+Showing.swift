#if (canImport(AppKit) && !targetEnvironment(macCatalyst)) || (canImport(UIKit) && !os(watchOS))
import Foundation
import QuartzCore
import SceneCore
#if canImport(Metal)
import Metal
#endif
#if canImport(AppKit) && !targetEnvironment(macCatalyst)
public import AppKit
#else
public import UIKit
#endif

/// Draws a view each time its display does, while it's in a window.
@MainActor
final class ViewShowing {

    private weak var view: ARView?
    private var link: CADisplayLink?
    let statistics = StatisticsOverlay()

    init(_ view: ARView) {
        self.view = view
    }

    /// Starts, or stops, as the view comes into a window or leaves it.
    func update() {
        guard let view, view.window != nil else {
            link?.invalidate()
            link = nil
            return
        }
        guard link == nil else { return }
        // The link keeps what it calls, so it's given something that doesn't keep the view.
        let target = LinkTarget { [weak self] time in self?.draw(at: time) }
        #if canImport(AppKit) && !targetEnvironment(macCatalyst)
        link = view.displayLink(target: target, selector: #selector(LinkTarget.tick))
        #else
        link = CADisplayLink(target: target, selector: #selector(LinkTarget.tick))
        #endif
        link?.add(to: .main, forMode: .common)
    }

    private func draw(at time: TimeInterval) {
        guard let view, view.bounds.width > 0, view.bounds.height > 0 else { return }
        let start = CACurrentMediaTime()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard drawInMetal(view, at: time) || drawImage(view, at: time) else { return }
        statistics.update(view, at: time, cost: CACurrentMediaTime() - start)
    }

    /// Reads a frame back and shows it, as OpenGL's are; false where there's none.
    private func drawImage(_ view: ARView, at time: TimeInterval) -> Bool {
        guard let image = view.renderFrame(atTime: time)?.cgImage(isOpaque: !view.isBackgroundClear) else { return false }
        view.frameLayer?.contents = image
        return true
    }

    #if canImport(Metal)
    /// Where a view's frames are shown when Metal draws them: under what else its layer has.
    private(set) var metalLayer: CAMetalLayer?

    /// Draws a frame straight to the display; false where the view doesn't draw with Metal.
    func drawInMetal(_ view: ARView, at time: TimeInterval) -> Bool {
        guard let device = view.metalDevice, let parent = view.frameLayer else { return false }
        let layer = metalLayer ?? CAMetalLayer()
        if metalLayer == nil {
            metalLayer = layer
            layer.device = device
            // What's drawn is sRGB's values already.
            layer.pixelFormat = .bgra8Unorm
            layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
            layer.framebufferOnly = true
        }
        if layer.superlayer !== parent { parent.insertSublayer(layer, at: 0) }
        let target = view.target, size = CGSize(width: target.width, height: target.height)
        if layer.frame != parent.bounds { layer.frame = parent.bounds }
        if layer.contentsScale != view.contentScaleFactor { layer.contentsScale = view.contentScaleFactor }
        if layer.drawableSize != size { layer.drawableSize = size }
        if layer.isOpaque == view.isBackgroundClear { layer.isOpaque = !view.isBackgroundClear }
        do {
            try view.drawFrame(atTime: time) { commands in
                guard let drawable = layer.nextDrawable() else { return nil }
                commands.present(drawable)
                return drawable.texture
            }
        } catch {
            // The next frame is tried afresh.
        }
        return true
    }
    #else
    private func drawInMetal(_ view: ARView, at time: TimeInterval) -> Bool { false }
    #endif

    private final class LinkTarget: NSObject {
        let action: (TimeInterval) -> Void

        init(_ action: @escaping (TimeInterval) -> Void) {
            self.action = action
        }

        @MainActor @objc func tick(_ link: CADisplayLink) {
            action(link.timestamp)
        }
    }
}

extension ImageBuffer {

    /// An 8-bit image, of sRGB's colours.
    var cgImage: CGImage? { cgImage(isOpaque: true) }

    /// What's drawn over an opaque background leaves its own alpha there, which is passed over.
    func cgImage(isOpaque: Bool) -> CGImage? {
        guard format == .rgba8, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let data = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: bytesPerRow, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: (isOpaque ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast).rawValue), provider: data, decode: nil,
                       shouldInterpolate: false, intent: .defaultIntent)
    }
}

#if canImport(AppKit) && !targetEnvironment(macCatalyst)
extension ARView {

    func prepareToShow() {
        showing = ViewShowing(self)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
    }

    var frameLayer: CALayer? { layer }

    func image(of image: CGImage) -> NSImage {
        NSImage(cgImage: image, size: bounds.size)
    }

    open override var frame: NSRect {
        get { super.frame }
        set { super.frame = newValue }
    }

    open override func layout() {
        super.layout()
        showing?.update()
    }

    open override func makeBackingLayer() -> CALayer { super.makeBackingLayer() }

    open override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        showing?.update()
    }

    // What isn't taken by a gesture goes on to the next responder, unless a view made from this one takes it.
    open override func mouseDown(with event: NSEvent) { super.mouseDown(with: event) }
    open override func mouseDragged(with event: NSEvent) { super.mouseDragged(with: event) }
    open override func mouseUp(with event: NSEvent) { super.mouseUp(with: event) }
    open override func rightMouseDown(with event: NSEvent) { super.rightMouseDown(with: event) }
    open override func rightMouseDragged(with event: NSEvent) { super.rightMouseDragged(with: event) }
    open override func rightMouseUp(with event: NSEvent) { super.rightMouseUp(with: event) }
    open override func otherMouseDown(with event: NSEvent) { super.otherMouseDown(with: event) }
    open override func otherMouseDragged(with event: NSEvent) { super.otherMouseDragged(with: event) }
    open override func otherMouseUp(with event: NSEvent) { super.otherMouseUp(with: event) }
    open override func scrollWheel(with event: NSEvent) { super.scrollWheel(with: event) }
    open override func keyDown(with event: NSEvent) { super.keyDown(with: event) }
    open override func keyUp(with event: NSEvent) { super.keyUp(with: event) }

    /// True, so the keys pressed while it's the window's view reach it.
    open override var acceptsFirstResponder: Bool { true }

    open override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        viewDidChangeBackingProperties()
        showing?.update()
    }

    open override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    open override func mouseMoved(with event: NSEvent) {
        pointerMoved(to: convert(event.locationInWindow, from: nil))
        super.mouseMoved(with: event)
    }

    open override func mouseExited(with event: NSEvent) {
        pointerMoved(to: nil)
        super.mouseExited(with: event)
    }

    open override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        if let window { contentScaleFactor = window.backingScaleFactor }
    }
}
#else
extension ARView {

    func prepareToShow() {
        showing = ViewShowing(self)
    }

    var frameLayer: CALayer? { layer }

    func image(of image: CGImage) -> UIImage {
        UIImage(cgImage: image, scale: contentScaleFactor, orientation: .up)
    }

    open override class var layerClass: AnyClass { super.layerClass }

    open override func didMoveToSuperview() {
        super.didMoveToSuperview()
        showing?.update()
    }

    open override func layoutSubviews() {
        super.layoutSubviews()
        showing?.update()
    }

    /// Pixels per point: its window's, once it's in one.
    open override var contentScaleFactor: CGFloat {
        get { super.contentScaleFactor }
        set { super.contentScaleFactor = newValue }
    }

    // What isn't taken by a gesture goes on to the next responder, unless a view made from this one takes it.
    open override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { super.touchesBegan(touches, with: event) }
    open override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { super.touchesMoved(touches, with: event) }
    open override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { super.touchesEnded(touches, with: event) }
    open override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { super.touchesCancelled(touches, with: event) }

    open override func didMoveToWindow() {
        super.didMoveToWindow()
        #if !os(visionOS)
        if let window { contentScaleFactor = window.screen.scale }
        #endif
        showing?.update()
    }
}
#endif
#endif
