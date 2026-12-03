import Foundation
import SceneCore
import SceneGraph

/// A view of a scene, as SceneKit's `SCNView`, for a UI toolkit to show.
///
/// There is no UIKit or AppKit here, so it isn't a view class of its own. It holds the view's size and SceneKit's
/// settings, and its host asks it for frames. Each frame, `renderFrame(atTime:)` runs the frame loop: the delegate's
/// update, the scene moving on (and its scene time while `isPlaying`), and drawing. It then returns the pixels for the host to show, as a
/// SwiftUI host does through Cacao's `ExternalSurfaceView`. The host calls it once per display refresh while
/// `needsFrame` is true, in place of a display link. Gestures are the host's too.
///
/// Use it on the main thread: its default backend is SDL's.
open class SCNView: NSObject, SCNSceneRenderer {

    /// The renderer that runs the frame loop and draws.
    public let renderer: SCNRenderer

    /// The view's frame, in points.
    open var frame: CGRect

    /// Pixels per point: the display's scale.
    open var contentScaleFactor: CGFloat = 1

    /// The colour behind the scene where its own background has none, as an `SCNColorContents` value or an sRGB
    /// `SIMD4<Float>`.
    open var backgroundColor: Any?

    open var antialiasingMode: SCNAntialiasingMode = .none

    /// Whether the host should draw a frame each refresh even while the scene isn't playing.
    open var rendersContinuously = false

    /// Kept for the host, which sets its own pace.
    open var preferredFramesPerSecond = 60

    /// Kept, but the camera doesn't move by itself: the host's gestures move it.
    open var allowsCameraControl = false

    private var needsDisplay = true

    /// A view drawn offscreen with OpenGL through SDL, whose video must be started before the first frame.
    public init(frame: CGRect = .zero, options: [String: Any]? = nil) {
        self.frame = frame
        self.renderer = SCNRenderer(device: nil, options: nil)
        super.init()
        renderer.owner = self
    }

    /// A view drawn with a renderer of the host's, such as one on a backend of its own.
    public init(frame: CGRect, renderer: SCNRenderer) {
        self.frame = frame
        self.renderer = renderer
        super.init()
        renderer.owner = self
    }

    /// The view's bounds: its frame's size, at the origin.
    open var bounds: CGRect {
        get { CGRect(origin: .zero, size: frame.size) }
        set { frame.size = newValue.size }
    }

    /// The size frames are drawn at, in pixels.
    open var drawableSize: CGSize {
        CGSize(width: (frame.width * contentScaleFactor).rounded(), height: (frame.height * contentScaleFactor).rounded())
    }

    // MARK: SCNSceneRenderer

    open var scene: SCNScene? {
        get { renderer.scene }
        set { renderer.scene = newValue; setNeedsDisplay() }
    }

    open var pointOfView: SCNNode? {
        get { renderer.pointOfView }
        set { renderer.pointOfView = newValue; setNeedsDisplay() }
    }

    open var sceneTime: TimeInterval {
        get { renderer.sceneTime }
        set { renderer.sceneTime = newValue; setNeedsDisplay() }
    }

    open var isPlaying: Bool {
        get { renderer.isPlaying }
        set { renderer.isPlaying = newValue }
    }

    open var loops: Bool {
        get { renderer.loops }
        set { renderer.loops = newValue }
    }

    open var autoenablesDefaultLighting: Bool {
        get { renderer.autoenablesDefaultLighting }
        set { renderer.autoenablesDefaultLighting = newValue; setNeedsDisplay() }
    }

    open var isJitteringEnabled: Bool {
        get { renderer.isJitteringEnabled }
        set { renderer.isJitteringEnabled = newValue }
    }

    open var showsStatistics: Bool {
        get { renderer.showsStatistics }
        set { renderer.showsStatistics = newValue }
    }

    open var delegate: (any SCNSceneRendererDelegate)? {
        get { renderer.delegate }
        set { renderer.delegate = newValue }
    }

    // MARK: Points and hits

    /// The nodes under a point in the view, in points from its top left.
    open func hitTest(_ point: CGPoint, options: [SCNHitTestOption: Any]? = nil) -> [SCNHitTestResult] {
        renderer.hitTest(point, options: options, viewport: bounds.size)
    }

    /// A point in the scene in the view: x and y in points from its top left, z its depth.
    open func projectPoint(_ point: SCNVector3) -> SCNVector3 {
        SCNVector3(renderer.projectPoint(SIMD3(point), viewport: bounds.size))
    }

    open func unprojectPoint(_ point: SCNVector3) -> SCNVector3 {
        SCNVector3(renderer.unprojectPoint(SIMD3(point), viewport: bounds.size))
    }

    open func isNode(_ node: SCNNode, insideFrustumOf pointOfView: SCNNode) -> Bool {
        renderer.isNode(node, insideFrustumOf: pointOfView, viewport: bounds.size)
    }

    open func nodesInsideFrustum(of pointOfView: SCNNode) -> [SCNNode] {
        renderer.nodesInsideFrustum(of: pointOfView, viewport: bounds.size)
    }

    // MARK: Frames

    /// Asks for one more frame, after a change the host can't see.
    open func setNeedsDisplay() {
        needsDisplay = true
    }

    /// Whether the host should draw a frame now: the scene is playing, the view draws continuously, or something
    /// changed.
    open var needsFrame: Bool {
        isPlaying || rendersContinuously || needsDisplay
    }

    /// Runs one turn of the frame loop at a time, by default now, and returns the frame's pixels, rows from the top:
    /// nil when there's no scene, the view has no size, or the backend can't draw.
    open func renderFrame(atTime time: TimeInterval = SCNRenderer.systemTime) -> ImageBuffer? {
        renderer.update(atTime: time)
        needsDisplay = false
        let size = drawableSize
        guard size.width > 0, size.height > 0 else { return nil }
        let background = backgroundColor.flatMap { linearColor($0) }
        let target = renderer.target(size, sampleCount: antialiasingMode.sampleCount, background: background)
        do {
            return try renderer.draw(atTime: time, target: target, read: true)
        } catch {
            return nil
        }
    }

    /// The scene drawn now at the view's size, without moving it on.
    open func snapshot() -> ImageBuffer? {
        let size = drawableSize
        guard size.width > 0, size.height > 0 else { return nil }
        let background = backgroundColor.flatMap { linearColor($0) }
        let target = renderer.target(size, sampleCount: antialiasingMode.sampleCount, background: background)
        return try? renderer.draw(atTime: SCNRenderer.systemTime, target: target, read: true)
    }
}
