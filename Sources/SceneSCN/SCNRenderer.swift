import Foundation
import SceneCore
import SceneGraph
#if canImport(SceneSDL)
import SceneSDL
#endif

/// Draws a scene where its owner says, as SceneKit's `SCNRenderer`: into a render backend's target, or into memory.
///
/// Its frame loop is `SCNView`'s too. Each frame it calls the delegate to update, moves the scene on by the time
/// since the last frame, and draws it. As in SceneKit, actions, animation players, constraints, particles and
/// physics run whether or not the renderer is playing: `isPlaying` only moves `sceneTime` on. Use it from one thread, the main one when its backend is SDL's.
open class SCNRenderer: NSObject, SCNSceneRenderer {

    /// Makes the drawer when it's first needed: an SDL backend needs SDL's video started first.
    private var makeDrawer: (() -> SCNFrameDrawer)?

    private var drawer: SCNFrameDrawer?

    /// The renderer delegates are told about: this one, or the view it draws for.
    weak var owner: (any SCNSceneRenderer)?

    /// The last frame's time, which the next measures its step from.
    private var lastUpdateTime: TimeInterval?

    /// The scene time: the time played, which moves on only while `isPlaying`, or where it was last set.
    private var playedTime: TimeInterval = 0

    /// The size of the last frame drawn, which points on screen are on.
    var viewportSize = CGSize(width: 1, height: 1)

    /// Draws with a backend: frames go to its target, and `snapshot` reads them back when it can.
    public init<Backend: RenderBackend>(backend: Backend) {
        drawer = SCNFrameDrawer(backend)
        super.init()
    }

    /// Draws with a backend that can read frames back, for `snapshot`.
    public init<Backend: SnapshotRenderBackend>(backend: Backend) {
        drawer = SCNFrameDrawer(backend)
        super.init()
    }

    /// Draws offscreen with OpenGL through SDL, whose video must be started before the first frame; the arguments
    /// are SceneKit's, and ignored. Where SDL isn't built in, or no context can be made, frames are drawn nowhere and
    /// `snapshot` returns nil.
    public convenience init(device: Any? = nil, options: [AnyHashable: Any]? = nil) {
        self.init(makeDrawer: SCNRenderer.defaultDrawer)
    }

    init(makeDrawer: @escaping () -> SCNFrameDrawer) {
        self.makeDrawer = makeDrawer
        super.init()
    }

    /// An offscreen OpenGL 3.3 context, or OpenGL ES 3.0 where that's all there is.
    static func defaultDrawer() -> SCNFrameDrawer {
        #if canImport(SceneSDL)
        if let backend = try? SDLOffscreenRenderBackend(profile: .core) {
            return SCNFrameDrawer(backend)
        }
        if let backend = try? SDLOffscreenRenderBackend(profile: .es) {
            return SCNFrameDrawer(backend)
        }
        #endif
        return SCNFrameDrawer(HeadlessRenderBackend())
    }

    private var frameDrawer: SCNFrameDrawer {
        if let drawer { return drawer }
        let made = makeDrawer?() ?? SCNFrameDrawer(HeadlessRenderBackend())
        drawer = made
        makeDrawer = nil
        return made
    }

    // MARK: SCNSceneRenderer

    open var scene: SCNScene?

    open var pointOfView: SCNNode?

    /// Moves forward only; setting it moves the scene on by the difference.
    open var sceneTime: TimeInterval {
        get { playedTime }
        set {
            let step = newValue - playedTime
            guard step > 0 else { return }
            playedTime = newValue
            scene?.sceneGraphScene.update(by: .seconds(step))
        }
    }

    open var isPlaying = false

    open var loops = true

    open var autoenablesDefaultLighting = false

    open var isJitteringEnabled = false

    open var showsStatistics = false

    open weak var delegate: (any SCNSceneRendererDelegate)?

    // MARK: Points and hits

    /// The nodes under a point on the last frame drawn.
    open func hitTest(_ point: CGPoint, options: [SCNHitTestOption: Any]? = nil) -> [SCNHitTestResult] {
        hitTest(point, options: options, viewport: viewportSize)
    }

    open func projectPoint(_ point: SCNVector3) -> SCNVector3 {
        SCNVector3(projectPoint(SIMD3(point), viewport: viewportSize))
    }

    open func unprojectPoint(_ point: SCNVector3) -> SCNVector3 {
        SCNVector3(unprojectPoint(SIMD3(point), viewport: viewportSize))
    }

    open func isNode(_ node: SCNNode, insideFrustumOf pointOfView: SCNNode) -> Bool {
        isNode(node, insideFrustumOf: pointOfView, viewport: viewportSize)
    }

    open func nodesInsideFrustum(of pointOfView: SCNNode) -> [SCNNode] {
        nodesInsideFrustum(of: pointOfView, viewport: viewportSize)
    }

    // MARK: Frames

    /// Moves the scene on to a time: the delegate updates, then the scene moves by the time since the last update,
    /// and the scene time with it when playing. The first update only sets where time starts.
    open func update(atTime time: TimeInterval) {
        let renderer = owner ?? self
        delegate?.renderer(renderer, updateAtTime: time)
        let step = lastUpdateTime.map { max(time - $0, 0) } ?? 0
        lastUpdateTime = time
        if step > 0, let scene {
            scene.sceneGraphScene.update(by: .seconds(step))
            if isPlaying { playedTime += step }
        }
        delegate?.renderer(renderer, didApplyAnimationsAtTime: time)
        delegate?.renderer(renderer, didSimulatePhysicsAtTime: time)
        delegate?.renderer(renderer, didApplyConstraintsAtTime: time)
    }

    /// Updates to a time and draws the scene into the backend's target, the size of the viewport in pixels.
    open func render(atTime time: TimeInterval, viewport: CGRect) {
        update(atTime: time)
        viewportSize = viewport.size
        _ = try? draw(atTime: time, target: target(viewport.size, sampleCount: 1, background: nil), read: false)
    }

    /// The scene drawn at a time into memory, without moving it on or calling the delegate's update: nil when the
    /// backend can't read frames back.
    open func snapshot(atTime time: TimeInterval, with size: CGSize, antialiasingMode: SCNAntialiasingMode) -> ImageBuffer? {
        viewportSize = size
        let target = target(size, sampleCount: antialiasingMode.sampleCount, background: nil)
        return try? draw(atTime: time, target: target, read: true)
    }

    /// A target of a size in pixels, cleared to the scene's background colour, else the given one, else black.
    func target(_ size: CGSize, sampleCount: Int, background: SIMD4<Float>?) -> RenderTargetDescriptor {
        let clear = scene.flatMap { linearColor($0.background.contents) } ?? background ?? SIMD4(0, 0, 0, 1)
        return RenderTargetDescriptor(
            width: max(Int(size.width.rounded()), 1),
            height: max(Int(size.height.rounded()), 1),
            clearColor: clear,
            sampleCount: sampleCount
        )
    }

    /// Draws the scene, telling the delegate before and after; with `read`, into memory, returning its pixels when
    /// the backend can read them back.
    func draw(atTime time: TimeInterval, target: RenderTargetDescriptor, read: Bool) throws(RenderError) -> ImageBuffer? {
        guard let scene else { return nil }
        let renderer = owner ?? self
        delegate?.renderer(renderer, willRenderScene: scene, atTime: time)
        defer { delegate?.renderer(renderer, didRenderScene: scene, atTime: time) }
        // Bones may have moved since the scene's last update.
        scene.rootNode.poseGeometries()
        let drawer = frameDrawer
        let pointOfView = pointOfView?.sceneGraphNode
        // A backend that can't read back still draws the frame.
        if read, drawer.canRead {
            return try drawer.read(scene.sceneGraphScene, pointOfView: pointOfView, autoenablesDefaultLighting: autoenablesDefaultLighting, target: target)
        }
        try drawer.draw(scene.sceneGraphScene, pointOfView: pointOfView, autoenablesDefaultLighting: autoenablesDefaultLighting, target: target)
        return nil
    }

    /// Seconds a clock has run, as SceneKit's `CACurrentMediaTime()`.
    public static var systemTime: TimeInterval { ProcessInfo.processInfo.systemUptime }

    static func seconds(_ duration: Duration) -> TimeInterval {
        let (seconds, attoseconds) = duration.components
        return Double(seconds) + Double(attoseconds) * 1e-18
    }
}
