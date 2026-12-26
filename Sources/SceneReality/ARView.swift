import Foundation
import SceneCore
#if canImport(SceneSDL)
import SceneSDL
#endif
#if canImport(Metal)
public import Metal
import SceneMetal
#endif
#if canImport(ARKit) && os(iOS)
public import ARKit
#endif
#if canImport(AppKit) && !targetEnvironment(macCatalyst)
public import AppKit

/// What `ARView` is a kind of: AppKit's view on a Mac.
public typealias ARViewBase = NSView
#elseif canImport(UIKit) && !os(watchOS)
public import UIKit

/// What `ARView` is a kind of: UIKit's view.
public typealias ARViewBase = UIView
#else
/// What `ARView` is a kind of: a place and a size, where there's no UI toolkit to have a view of.
@MainActor
open class ARViewBase {

    /// Its place and size in points, which frames are drawn at.
    open var frame: CGRect

    open var bounds: CGRect { CGRect(origin: .zero, size: frame.size) }

    public init(frame: CGRect) {
        self.frame = frame
    }
}
#endif

/// Shows a scene, as RealityKit's `ARView`, without AR. On Apple's platforms it's a view, which draws itself while it's
/// in a window; anywhere, it draws the frames its host asks for, through a render backend.
///
/// Each frame, `renderFrame(atTime:)` runs the scene's systems and `SceneEvents.Update` subscribers with the time since
/// the last frame, then draws the scene from its first active camera entity, or from the origin down -z without one.
/// Use it on the main actor, from the thread SDL's video runs on when its backend is SDL's.
@MainActor
open class ARView: ARViewBase {

    /// Whether the view shows the device's camera and tracks the world: here, never.
    public enum CameraMode: Sendable {
        case ar
        case nonAR
    }

    /// What's drawn behind the scene and lights it, as RealityKit's `ARView.Environment`.
    public struct Environment {

        public typealias Color = Material.Color

        public struct Background {
            enum Kind {
                case color(Material.Color)
                case skybox(EnvironmentResource)
                case cameraFeed
            }

            let kind: Kind

            public static func color(_ color: Material.Color) -> Background { Background(kind: .color(color)) }

            /// The environment's image, drawn behind everything; it also lights the scene when `lighting` has no
            /// resource of its own.
            public static func skybox(_ resource: EnvironmentResource) -> Background { Background(kind: .skybox(resource)) }

            /// There's no camera feed here: the view clears to black.
            public static func cameraFeed(exposureCompensation: Float = 0) -> Background { Background(kind: .cameraFeed) }

            /// The linear colour the view clears to.
            var clearColor: SIMD4<Float> {
                if case .color(let color) = kind { return color.linearRGBA }
                return SIMD4(0, 0, 0, 1)
            }

            /// The skybox's environment, if it's one.
            var skybox: EnvironmentResource? {
                if case .skybox(let resource) = kind { return resource }
                return nil
            }
        }

        /// The light the environment gives, as RealityKit's `ImageBasedLight`: its resource's, or without one, a
        /// skybox background's, scaled by `2^intensityExponent`. With neither, a studio much like RealityKit's
        /// lights it, which the exponent doesn't change, as in RealityKit.
        public struct ImageBasedLight {
            public var resource: EnvironmentResource?
            public var intensityExponent: Float = 0

            /// The environment lighting the scene: the resource's, else the skybox's; nil for neither.
            func lighting(skybox: EnvironmentResource?) -> EnvironmentLighting? {
                guard let resource = resource ?? skybox else { return nil }
                return EnvironmentLighting(map: resource.map, intensity: Elementary.pow(2, intensityExponent))
            }
        }

        /// How sounds carry on in the room around the scene, where no `ReverbComponent` says.
        public enum Reverb: Hashable, Sendable {

            public enum Preset: CaseIterable, Hashable, Sendable {
                case smallRoom
                case mediumRoom
                case largeRoom
                case mediumHall
                case largeHall
                case cathedral
            }

            case noReverb
            case preset(Preset)

            /// The room the device is in, which can't be told here: none.
            public static var automatic: Reverb { .noReverb }

            /// The reverberation it's played with.
            var reverb: SceneReality.Reverb? {
                switch self {
                case .noReverb: nil
                case .preset(.smallRoom): .preset(.smallRoom)
                case .preset(.mediumRoom): .preset(.mediumRoomTreated)
                case .preset(.largeRoom): .preset(.largeRoom)
                case .preset(.mediumHall): .preset(.concertHall)
                case .preset(.largeHall): .preset(.veryLargeRoom)
                case .preset(.cathedral): .preset(.cathedral)
                }
            }
        }

        /// What the shape of the surroundings is for: kept, as it isn't known here.
        public struct SceneUnderstanding: Sendable {

            public struct Options: OptionSet, Sendable {
                public let rawValue: UInt32
                public init(rawValue: UInt32) { self.rawValue = rawValue }
                public static let occlusion = Options(rawValue: 1 << 0)
                public static let receivesLighting = Options(rawValue: 1 << 1)
                public static let collision = Options(rawValue: 1 << 2)
                public static let physics = Options(rawValue: 1 << 3)
                public static let `default`: Options = []
            }

            public var options = Options.default
        }

        public var sceneUnderstanding = SceneUnderstanding()
        public var background: Background = .color(.black)
        public var lighting = ImageBasedLight()
        public var reverb = Reverb.noReverb

        /// Whether a studio lights what nothing else does, as in a view; what a `RealityRenderer` draws is dark then.
        var hasStudio = true

        /// The environment lighting entities that receive no image-based light of their own.
        var sceneLighting: EnvironmentLighting? { lighting.lighting(skybox: background.skybox) }

        public init() {}

        public init(background: Background, lighting: ImageBasedLight, reverb: Reverb) {
            self.background = background
            self.lighting = lighting
            self.reverb = reverb
        }
    }

    /// Kept: swift-scene draws what it can whatever these ask.
    public struct RenderOptions: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let disableMotionBlur = RenderOptions(rawValue: 1 << 0)
        public static let disableDepthOfField = RenderOptions(rawValue: 1 << 1)
        public static let disableHDR = RenderOptions(rawValue: 1 << 2)
        public static let disableGroundingShadows = RenderOptions(rawValue: 1 << 3)
        public static let disableCameraGrain = RenderOptions(rawValue: 1 << 4)
        public static let disableAREnvironmentLighting = RenderOptions(rawValue: 1 << 5)
        public static let disableFaceMesh = RenderOptions(rawValue: 1 << 6)
        public static let disablePersonOcclusion = RenderOptions(rawValue: 1 << 7)
    }

    /// What's drawn over a scene to look into it: the edges of collision shapes, the axes of the world and its anchors,
    /// and, on Apple's platforms, a view in a window's frame rate, time to make a frame and number of entities. The rest
    /// are kept: there's nothing sensed to show.
    public struct DebugOptions: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let none: DebugOptions = []
        public static let showPhysics = DebugOptions(rawValue: 1 << 0)
        public static let showStatistics = DebugOptions(rawValue: 1 << 1)
        public static let showAnchorOrigins = DebugOptions(rawValue: 1 << 2)
        public static let showAnchorGeometry = DebugOptions(rawValue: 1 << 3)
        public static let showWorldOrigin = DebugOptions(rawValue: 1 << 4)
        public static let showFeaturePoints = DebugOptions(rawValue: 1 << 5)
        public static let showSceneUnderstanding = DebugOptions(rawValue: 1 << 6)
    }

    public let scene = Scene()

    /// Always `.nonAR` here, whatever it's set to.
    public var cameraMode: CameraMode = .nonAR

    public var environment = Environment() {
        didSet { scene.viewReverb = environment.reverb.reverb }
    }

    public var renderOptions: RenderOptions = []

    public var debugOptions: DebugOptions = []

    #if !canImport(UIKit) || os(watchOS)
    /// Pixels per point: its window's, once it's in one.
    public var contentScaleFactor: CGFloat = 1
    #endif

    /// What runs around each frame's drawing. RealityKit's `postProcess` encodes Metal work over the finished frame;
    /// `postProcessPass` is its like for every platform, GLSL that the OpenGL backends run where they draw.
    public struct RenderCallbacks {
        #if canImport(Metal)
        /// Called once, with the device `postProcess` works on, before its first frame.
        public var prepareWithDevice: ((any MTLDevice) -> Void)?

        /// Encodes work that makes the target from a finished frame's colour and depth, on the command buffer that drew them.
        /// A frame drawn with OpenGL is copied to Metal and back instead, and its depth drawn apart, which costs far more
        /// than a `postProcessPass`. It runs for frames that are shown in a window or read back, not for those `drawFrame`
        /// leaves in a backend's target.
        public var postProcess: ((PostProcessContext) -> Void)?
        #endif

        /// A pass over each finished frame, reading its colour and depth; nil draws the frame as it is.
        public var postProcessPass: PostProcessEffect?

        public init() {}

        public init(postProcessPass: PostProcessEffect?) {
            self.postProcessPass = postProcessPass
        }
    }

    /// A GLSL pass over a finished frame: see `PostProcessPass` for what its source defines and reads.
    public typealias PostProcessEffect = PostProcessPass

    /// What runs around each frame's drawing; set it again to change a pass's uniforms between frames.
    public var renderCallbacks = RenderCallbacks() {
        didSet {
            #if canImport(Metal)
            if oldValue.prepareWithDevice == nil, renderCallbacks.prepareWithDevice != nil { hasPreparedDevice = false }
            #endif
        }
    }

    #if canImport(Metal)
    private var hasPreparedDevice = false

    /// An effect run over each frame after `renderCallbacks`, as a `RealityView`'s is.
    @_spi(SceneRealityEngine) public var postProcessEffect: (any SceneReality.PostProcessEffect)? {
        didSet { hasPreparedEffect = false }
    }
    private var hasPreparedEffect = false

    /// What work on its frames is done in.
    private var work = MetalFrames.Work()

    /// Whether views, `RealityView`'s among them, and `RealityRenderer`s draw with Metal, rather than with OpenGL through
    /// SDL, where it's built in. Set it before making one: those there are go on as they were. A view can be given a
    /// backend of its own instead.
    public static var drawsWithMetal = true
    #endif

    /// The entity whose axes and scale gravity goes by, as it does the world's without one.
    public var physicsOrigin: Entity? {
        get { scene.physicsOrigin }
        set { scene.physicsOrigin = newValue }
    }

    /// Makes the drawer when it's first needed: an SDL backend needs SDL's video started first.
    private var makeDrawer: (() -> FrameDrawer)?

    private var drawer: FrameDrawer?

    /// The last frame's time, which the next measures its step from.
    private var lastFrameTime: TimeInterval?

    /// Seconds the scene has run.
    private var sceneTime: TimeInterval = 0

    /// A view drawing with Metal on Apple's platforms, and elsewhere offscreen with OpenGL through SDL, whose video must be
    /// started before the first frame. Where SDL isn't built in, or no context can be made, frames are drawn nowhere and
    /// come back nil.
    public convenience init(frame: CGRect = .zero, cameraMode: CameraMode, automaticallyConfigureSession: Bool = true) {
        self.init(frame: frame)
        self.automaticallyConfigureSession = automaticallyConfigureSession
    }

    /// Kept: there's no session to configure.
    public var automaticallyConfigureSession = true

    #if canImport(AppKit) || (canImport(UIKit) && !os(watchOS))
    public required override init(frame frameRect: CGRect) {
        super.init(frame: frameRect)
        makeDrawer = Self.defaultDrawer
        prepareToShow()
    }

    public required init?(coder decoder: NSCoder) {
        super.init(coder: decoder)
        makeDrawer = Self.defaultDrawer
        prepareToShow()
    }

    /// What draws it while it's in a window.
    var showing: ViewShowing?

    #if canImport(ARKit) && os(iOS)
    /// A session that isn't run: AR isn't supported.
    open dynamic lazy var session = ARSession()
    #endif
    #else
    public required override init(frame: CGRect) {
        super.init(frame: frame)
        makeDrawer = Self.defaultDrawer
    }
    #endif

    public convenience init() {
        self.init(frame: .zero)
    }

    /// A view drawing with a backend: frames go to its target.
    public convenience init<Backend: RenderBackend>(frame: CGRect, backend: Backend) {
        self.init(frame: frame)
        drawer = FrameDrawer(backend)
    }

    /// A view drawing with a backend that can read frames back.
    public convenience init<Backend: SnapshotRenderBackend>(frame: CGRect, backend: Backend) {
        self.init(frame: frame)
        drawer = FrameDrawer(backend)
    }

    /// Metal, where there is any, unless it's turned down; else an offscreen OpenGL 3.3 context, or OpenGL ES 3.0 where that's all there is.
    static func defaultDrawer() -> FrameDrawer {
        #if canImport(Metal)
        if drawsWithMetal, let backend = try? MetalRenderBackend() { return FrameDrawer(backend) }
        #endif
        #if canImport(SceneSDL)
        #if canImport(Darwin)
        SDLVideo.start()
        #endif
        if let backend = try? SDLOffscreenRenderBackend(profile: .core) {
            return FrameDrawer(backend)
        }
        if let backend = try? SDLOffscreenRenderBackend(profile: .es) {
            return FrameDrawer(backend)
        }
        #endif
        return FrameDrawer(HeadlessRenderBackend())
    }

    private var frameDrawer: FrameDrawer {
        if let drawer { return drawer }
        let made = makeDrawer?() ?? FrameDrawer(HeadlessRenderBackend())
        drawer = made
        makeDrawer = nil
        return made
    }

    // MARK: Frames

    /// Moves the scene on to a time: its systems run, then its `SceneEvents.Update` subscribers, with the time since
    /// the last frame, 0 for the first.
    public func update(atTime time: TimeInterval) {
        let step = lastFrameTime.map { max(time - $0, 0) } ?? 0
        lastFrameTime = time
        sceneTime += step
        scene.update(deltaTime: step)
    }

    /// Moves the scene on to a time and draws it, the frame's size in pixels; its pixels, when the backend can read
    /// them back.
    @discardableResult
    public func renderFrame(atTime time: TimeInterval) -> ImageBuffer? {
        update(atTime: time)
        return try? draw(read: true)
    }

    /// Moves the scene on to a time and draws it into the backend's own target, such as a window, without reading its
    /// pixels back.
    public func drawFrame(atTime time: TimeInterval) throws(RenderError) {
        update(atTime: time)
        _ = try draw(read: false)
    }

    #if canImport(AppKit) && !targetEnvironment(macCatalyst)
    public typealias Image = NSImage
    #elseif canImport(UIKit) && !os(watchOS)
    public typealias Image = UIImage
    #else
    public typealias Image = ImageBuffer
    #endif

    /// The scene as it is drawn into memory, without moving it on; nil when the backend can't read frames back. Where
    /// there's no UI toolkit to have an image of, it's an `ImageBuffer`, which `snapshot()` gives everywhere.
    public func snapshot(saveToHDR: Bool, completion: @escaping (_ image: Image?) -> Void) {
        #if canImport(AppKit) || (canImport(UIKit) && !os(watchOS))
        completion(snapshot()?.cgImage.map(image(of:)))
        #else
        completion(snapshot())
        #endif
    }

    /// The scene's pixels, without moving it on; nil when the backend can't read frames back.
    public func snapshot() -> ImageBuffer? {
        try? draw(read: true)
    }

    /// How many samples each pixel's edges are smoothed over.
    @_spi(SceneRealityEngine) public var sampleCount = 1

    /// Whether what's behind the view shows where nothing's drawn.
    @_spi(SceneRealityEngine) public var isBackgroundClear = false

    /// The target frames are drawn into: the frame's size in pixels, cleared to the background.
    var target: RenderTargetDescriptor {
        RenderTargetDescriptor(
            width: max(Int((frame.width * contentScaleFactor).rounded()), 1),
            height: max(Int((frame.height * contentScaleFactor).rounded()), 1),
            clearColor: isBackgroundClear ? .zero : environment.background.clearColor,
            sampleCount: sampleCount,
            postProcess: renderCallbacks.postProcessPass
        )
    }

    /// Where its scene's sounds are heard from; nil for its camera.
    public var audioListener: Entity? {
        get { scene.audio.listener }
        set { scene.audio.listener = newValue }
    }

    /// Where the view sees from: its camera entity's world transform, or the default camera's, 2 m back from the origin
    /// along +z, looking down -z.
    public var cameraTransform: Transform {
        encoder.cameraPlacement
    }

    /// Whether points count up from the view's bottom left, as AppKit's do, or down from its top left.
    static var pointsGoUp: Bool {
        #if canImport(AppKit) && !targetEnvironment(macCatalyst)
        true
        #else
        false
        #endif
    }

    /// The camera the view is seen through: nil for a view with no area.
    private var viewCamera: CameraUniforms? {
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        return encoder.cameraUniforms(aspectRatio: Float(bounds.width / bounds.height))
    }

    /// Where a point in the world is in the view, in points from its bottom left on a Mac and its top left elsewhere.
    /// What's behind the camera has a place too, across its middle from where it would be in front. Nil for a point at
    /// the camera's depth, and for a view with no area.
    public func project(_ point: SIMD3<Float>) -> CGPoint? {
        guard let camera = viewCamera else { return nil }
        let clip = camera.projectionMatrix * (camera.viewMatrix * SIMD4<Float>(point.x, point.y, point.z, 1))
        guard clip.w != 0 else { return nil }
        let x = (clip.x / clip.w + 1) / 2, y = (clip.y / clip.w + 1) / 2
        return CGPoint(x: CGFloat(x) * bounds.width, y: CGFloat(Self.pointsGoUp ? y : 1 - y) * bounds.height)
    }

    /// A point's place on the near plane, in the camera's space, for a camera that sees a rectangle.
    public func unproject(_ point: CGPoint, viewport: CGRect) -> SIMD3<Float>? {
        guard viewport.width > 0, viewport.height > 0 else { return nil }
        let camera = encoder.cameraUniforms(aspectRatio: Float(viewport.width / viewport.height))
        let x = Float((point.x - viewport.minX) / viewport.width), y = Float((point.y - viewport.minY) / viewport.height)
        guard let unproject = camera.projectionMatrix.inverted else { return nil }
        let near = unproject * SIMD4<Float>(x * 2 - 1, Self.pointsGoUp ? y * 2 - 1 : 1 - y * 2, -1, 1)
        return near.w == 0 ? nil : SIMD3(near.x, near.y, near.z) / near.w
    }

    /// Where a point in the view falls on a plane, in world space: a plane through the transform's origin that its y
    /// axis is normal to. Nil when the ray through the point doesn't meet it.
    public func unproject(_ point: CGPoint, ontoPlane planeTransform: Matrix4x4) -> SIMD3<Float>? {
        unproject(point, ontoPlane: planeTransform, relativeToCamera: false)
    }

    /// The same, for a plane placed in the world or, if `relativeToCamera`, in the camera's space.
    public func unproject(_ point: CGPoint, ontoPlane planeTransform: Matrix4x4, relativeToCamera: Bool) -> SIMD3<Float>? {
        guard let ray = ray(through: point) else { return nil }
        return Self.place(of: ray, on: relativeToCamera ? cameraTransform.matrix * planeTransform : planeTransform)
    }

    /// Where a ray meets a plane ahead of it.
    @_spi(SceneRealityEngine) public static func place(of ray: (origin: SIMD3<Float>, direction: SIMD3<Float>), on plane: Matrix4x4) -> SIMD3<Float>? {
        let normal = plane.transformDirection(SIMD3(0, 1, 0))
        let facing = normal.dot(ray.direction)
        guard abs(facing) > 1e-7 else { return nil }
        let distance = normal.dot(plane.translation - ray.origin) / facing
        return distance > 0 ? ray.origin + ray.direction * distance : nil
    }

    /// The ray from the camera through a point in the view, in points from its bottom left on a Mac and its top left
    /// elsewhere, in world space: nil for a view with no area.
    public func ray(through screenPoint: CGPoint) -> (origin: SIMD3<Float>, direction: SIMD3<Float>)? {
        guard let uniforms = viewCamera, let unproject = uniforms.projectionMatrix.inverted,
              let cameraToWorld = uniforms.viewMatrix.inverted else { return nil }
        let x = Float(screenPoint.x / bounds.width) * 2 - 1
        let up = Float(screenPoint.y / bounds.height) * 2 - 1
        let y = Self.pointsGoUp ? up : -up
        // The point on the near plane, in the camera's space, where the camera is the origin: so it's the direction,
        // with no far plane, which may be infinite, to unproject.
        let near = unproject * SIMD4<Float>(x, y, -1, 1)
        guard near.w != 0 else { return nil }
        let direction = cameraToWorld.transformDirection(SIMD3(near.x, near.y, near.z) / near.w).normalized
        return (cameraToWorld.transformPoint(.zero), direction)
    }

    /// Whether bright and dark parts are fitted to a display, as they are in RealityKit's views.
    var mapsTones = true

    /// The frame's commands, as the backend is given them.
    var encoder: RealityFrameEncoder {
        var encoder = RealityFrameEncoder(scene: scene, environment: environment, time: Float(sceneTime))
        encoder.mapsTones = mapsTones
        encoder.debugOptions = debugOptions
        return encoder
    }

    private func draw(read: Bool) throws(RenderError) -> ImageBuffer? {
        let drawer = frameDrawer
        let encoder = encoder
        if read, let reader = drawer.read {
            #if canImport(Metal)
            if hasMetalWork {
                if drawer.drawInMetal != nil { return try readProcessed(encoder) }
                return try postProcessed(try reader(encoder, target), encoder, reader)
            }
            #endif
            return try reader(encoder, target)
        }
        try drawer.draw(encoder, target)
        return nil
    }

    #if canImport(Metal)
    /// Whether there's Metal work to do over each frame.
    private var hasMetalWork: Bool { renderCallbacks.postProcess != nil || postProcessEffect != nil }

    /// Whether its frames can go straight to a texture, as they're drawn with Metal; and what with.
    var metalDevice: (any MTLDevice)? { frameDrawer.metalDevice }

    /// Moves the scene on to a time and draws it with Metal into a texture that's asked for once the frame is drawn, and
    /// may be nil for none, with the commands to encode showing it on. Nothing's read back, or waited for.
    func drawFrame(atTime time: TimeInterval, into output: (any MTLCommandBuffer) -> (any MTLTexture)?) throws {
        update(atTime: time)
        try drawInMetal(encoder) { source, isUpsideDown, metal, commands in
            guard let target = output(commands) else { return }
            try metal.draw(source, isUpsideDown: isUpsideDown, .plain, over: target, commands)
        }
    }

    /// Draws a frame with Metal, does the work there is over it, and gives it, its colours as 8-bit sRGB values, to be used.
    private func drawInMetal(_ encoder: RealityFrameEncoder,
                             _ use: (any MTLTexture, _ isUpsideDown: Bool, MetalFrames, any MTLCommandBuffer) throws -> Void) throws {
        let target = target
        guard let draw = frameDrawer.drawInMetal, let device = metalDevice, let metal = MetalFrames.on(device) else {
            throw RealityKitError.unsupported("Frames aren't drawn with Metal")
        }
        try draw(encoder, target, hasMetalWork, { _ in }) { frame in
            guard hasMetalWork else { return try use(frame.colorTexture, true, metal, frame.commandBuffer) }
            prepareWork(on: device)
            var effects: [(borrowing PostProcessEffectContext<any MTLCommandBuffer>) -> Void] = []
            if let process = renderCallbacks.postProcess { effects.append { process(PostProcessContext($0)) } }
            var effect = postProcessEffect
            if effect != nil { effects.append { effect?.postProcess(context: $0) } }
            let projection = encoder.cameraUniforms(aspectRatio: target.aspectRatio).projectionMatrix
            let processed = try metal.process(frame, in: &work, projection: projection, time: sceneTime, effects)
            if effect != nil { keep(effect) }
            guard let plain = processed.makeTextureView(pixelFormat: .rgba8Unorm) else { throw RealityKitError.unsupported("There's no memory for a frame") }
            try use(plain, false, metal, frame.commandBuffer)
        }
    }

    /// A frame drawn with Metal, after the work over it, read back.
    private func readProcessed(_ encoder: RealityFrameEncoder) throws(RenderError) -> ImageBuffer {
        do {
            var read: (() -> ImageBuffer)?
            try drawInMetal(encoder) { source, _, metal, commands in
                guard let buffer = metal.read(source, commands) else { return }
                read = {
                    commands.waitUntilCompleted()
                    return metal.image(of: source, reading: buffer)
                }
            }
            guard let read else { throw RenderError.targetUnavailable }
            return read()
        } catch let error as RenderError {
            throw error
        } catch {
            throw .backendFailure("\(error)")
        }
    }

    /// Tells what works on frames of the device it does that on, before its first.
    private func prepareWork(on device: any MTLDevice) {
        if let prepare = renderCallbacks.prepareWithDevice, !hasPreparedDevice {
            hasPreparedDevice = true
            prepare(device)
        }
        if var effect = postProcessEffect, !hasPreparedEffect {
            effect.prepare(for: device)
            keep(effect)
        }
    }

    /// Keeps an effect as its work left it.
    private func keep(_ effect: (any SceneReality.PostProcessEffect)?) {
        postProcessEffect = effect
        hasPreparedEffect = true
    }

    /// A finished frame, after the Metal work over it.
    private func postProcessed(
        _ frame: ImageBuffer, _ encoder: RealityFrameEncoder,
        _ reader: (RealityFrameEncoder, RenderTargetDescriptor) throws(RenderError) -> ImageBuffer
    ) throws(RenderError) -> ImageBuffer {
        guard let metal = MetalFrames.shared else { return frame }
        var depthTarget = target
        depthTarget.postProcess = MetalFrames.depthPass
        let depth = try reader(encoder, depthTarget)
        let projection = encoder.cameraUniforms(aspectRatio: depthTarget.aspectRatio).projectionMatrix
        prepareWork(on: metal.device)
        var frame = frame
        if let process = renderCallbacks.postProcess {
            frame = metal.process(frame, depth: depth, projection: projection, time: sceneTime) { process(PostProcessContext($0)) } ?? frame
        }
        if var effect = postProcessEffect {
            frame = metal.process(frame, depth: depth, projection: projection, time: sceneTime) { effect.postProcess(context: $0) } ?? frame
            keep(effect)
        }
        return frame
    }
    #endif
}

/// Draws encoded frames with whichever backend a view was given.
@MainActor
final class FrameDrawer {

    let draw: (RealityFrameEncoder, RenderTargetDescriptor) throws(RenderError) -> Void

    let read: ((RealityFrameEncoder, RenderTargetDescriptor) throws(RenderError) -> ImageBuffer)?

    #if canImport(Metal)
    /// Draws a frame with Metal and leaves it on the GPU, for more to be done with it there; nil for other backends. It's
    /// told whether the frame's depth is wanted, what to encode before it, and what after.
    let drawInMetal: ((RealityFrameEncoder, RenderTargetDescriptor, _ needsDepth: Bool, _ prepare: (any MTLCommandBuffer) -> Void,
                       _ body: (MetalRenderBackend.Frame) throws -> Void) throws -> Void)?

    /// What it draws with, where it's Metal.
    let metalDevice: (any MTLDevice)?

    private static func drawing(with backend: MetalRenderBackend) -> (
        RealityFrameEncoder, RenderTargetDescriptor, Bool, (any MTLCommandBuffer) -> Void, (MetalRenderBackend.Frame) throws -> Void
    ) throws -> Void {
        { encoder, target, needsDepth, prepare, body in
            var target = target
            target.finish = encoder.finish(keepingLight: target.finish?.keepsLight == true)
            var commands = try backend.beginFrame(target: target)
            encoder.encode(target: target, into: &commands)
            try backend.draw(commands, needsDepth: needsDepth, prepare: prepare, then: body)
        }
    }
    #endif

    init<Backend: RenderBackend>(_ backend: Backend) {
        #if canImport(Metal)
        (drawInMetal, metalDevice) = (nil, nil)
        #endif
        draw = { encoder, target throws(RenderError) in
            var target = target
            target.finish = encoder.finish(keepingLight: target.finish?.keepsLight == true)
            var commands = try backend.beginFrame(target: target)
            encoder.encode(target: target, into: &commands)
            try backend.endFrame(commands)
        }
        read = nil
    }

    init<Backend: SnapshotRenderBackend>(_ backend: Backend) {
        #if canImport(Metal)
        let metal = backend as? MetalRenderBackend
        (drawInMetal, metalDevice) = (metal.map(Self.drawing(with:)), metal?.device)
        #endif
        draw = { encoder, target throws(RenderError) in
            var target = target
            target.finish = encoder.finish(keepingLight: target.finish?.keepsLight == true)
            var commands = try backend.beginFrame(target: target)
            encoder.encode(target: target, into: &commands)
            try backend.endFrame(commands)
        }
        read = { encoder, target throws(RenderError) in
            var target = target
            target.finish = encoder.finish(keepingLight: target.finish?.keepsLight == true)
            var commands = try backend.beginFrame(target: target)
            encoder.encode(target: target, into: &commands)
            return try backend.snapshot(commands)
        }
    }

    var canRead: Bool { read != nil }

    /// A frame, or an error where it can't be read back.
    func image(_ encoder: RealityFrameEncoder, _ target: RenderTargetDescriptor) throws -> ImageBuffer {
        guard let read else { throw RealityKitError.unsupported("Frames can't be read back") }
        return try read(encoder, target)
    }
}

#if canImport(ARKit) && os(iOS)
extension ARView: @preconcurrency ARSessionProviding {}
#endif
