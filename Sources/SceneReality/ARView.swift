import Foundation
import SceneCore
#if canImport(SceneSDL)
import SceneSDL
#endif
#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

/// Shows a scene, as RealityKit's `ARView`, without AR: it isn't a view of a UI toolkit, but draws frames its host asks
/// for, through a render backend.
///
/// Each frame, `renderFrame(atTime:)` runs the scene's systems and `SceneEvents.Update` subscribers with the time since
/// the last frame, then draws the scene from its first active camera entity, or from the origin down -z without one.
/// Use it on the main actor, from the thread SDL's video runs on when its backend is SDL's.
@MainActor
open class ARView {

    /// Whether the view shows the device's camera and tracks the world: here, never.
    public enum CameraMode: Sendable {
        case ar
        case nonAR
    }

    /// What's drawn behind the scene and lights it, as RealityKit's `ARView.Environment`.
    public struct Environment {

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
        /// skybox background's, scaled by `2^intensityExponent`. With neither, an ambient light and a soft light from
        /// above, scaled the same, stand in for RealityKit's default environment.
        public struct ImageBasedLight {
            public var resource: EnvironmentResource?
            public var intensityExponent: Float = 0

            /// The environment lighting the scene: the resource's, else the skybox's; nil for neither.
            func lighting(skybox: EnvironmentResource?) -> EnvironmentLighting? {
                guard let resource = resource ?? skybox else { return nil }
                return EnvironmentLighting(map: resource.map, intensity: Elementary.pow(2, intensityExponent))
            }

            var standInLights: [LightInstance] {
                let scale = Float(pow(2, Double(intensityExponent)))
                return [
                    LightInstance(light: LightDescriptor(kind: .ambient, intensity: 400 * scale), worldTransform: .identity),
                    LightInstance(
                        light: LightDescriptor(kind: .directional, intensity: 600 * scale),
                        worldTransform: Transform(rotation: Quaternion(from: SIMD3(0, 0, -1), to: SIMD3(-0.3, -1, -0.5).normalized)).matrix
                    ),
                ]
            }
        }

        public var background: Background = .color(.black)
        public var lighting = ImageBasedLight()

        /// The environment lighting entities that receive no image-based light of their own.
        var sceneLighting: EnvironmentLighting? { lighting.lighting(skybox: background.skybox) }

        public init() {}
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
    }

    /// Kept: nothing is drawn for them.
    public struct DebugOptions: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let showPhysics = DebugOptions(rawValue: 1 << 0)
        public static let showStatistics = DebugOptions(rawValue: 1 << 1)
        public static let showAnchorOrigins = DebugOptions(rawValue: 1 << 2)
        public static let showAnchorGeometry = DebugOptions(rawValue: 1 << 3)
        public static let showWorldOrigin = DebugOptions(rawValue: 1 << 4)
    }

    public let scene = Scene()

    /// Its place and size in points, which frames are drawn at.
    public var frame: CGRect

    public var bounds: CGRect { CGRect(origin: .zero, size: frame.size) }

    /// Always `.nonAR` here, whatever it's set to.
    public var cameraMode: CameraMode = .nonAR

    public var environment = Environment()

    public var renderOptions: RenderOptions = []

    public var debugOptions: DebugOptions = []

    /// Pixels per point.
    public var contentScaleFactor: CGFloat = 1

    /// What runs around each frame's drawing. RealityKit's `postProcess` is a closure that encodes Metal work; here it
    /// is a GLSL pass the OpenGL backends run over the finished frame.
    public struct RenderCallbacks {
        /// Kept, never called: there's no Metal device.
        public var prepareWithDevice: ((Any) -> Void)?
        /// A pass over each finished frame, reading its colour and depth; nil draws the frame as it is.
        public var postProcess: PostProcessEffect?

        public init(prepareWithDevice: ((Any) -> Void)? = nil, postProcess: PostProcessEffect? = nil) {
            self.prepareWithDevice = prepareWithDevice
            self.postProcess = postProcess
        }
    }

    /// A GLSL pass over a finished frame: see `PostProcessPass` for what its source defines and reads.
    public typealias PostProcessEffect = PostProcessPass

    /// What runs around each frame's drawing; set it again to change a pass's uniforms between frames.
    public var renderCallbacks = RenderCallbacks()

    /// Makes the drawer when it's first needed: an SDL backend needs SDL's video started first.
    private var makeDrawer: (() -> FrameDrawer)?

    private var drawer: FrameDrawer?

    /// The last frame's time, which the next measures its step from.
    private var lastFrameTime: TimeInterval?

    /// Seconds the scene has run.
    private var sceneTime: TimeInterval = 0

    /// A view drawing offscreen with OpenGL through SDL, whose video must be started before the first frame. Where SDL
    /// isn't built in, or no context can be made, frames are drawn nowhere and come back nil.
    public init(frame: CGRect = .zero, cameraMode: CameraMode = .nonAR, automaticallyConfigureSession: Bool = true) {
        self.frame = frame
        makeDrawer = Self.defaultDrawer
    }

    /// A view drawing with a backend: frames go to its target.
    public init<Backend: RenderBackend>(frame: CGRect, backend: Backend) {
        self.frame = frame
        drawer = FrameDrawer(backend)
    }

    /// A view drawing with a backend that can read frames back.
    public init<Backend: SnapshotRenderBackend>(frame: CGRect, backend: Backend) {
        self.frame = frame
        drawer = FrameDrawer(backend)
    }

    /// An offscreen OpenGL 3.3 context, or OpenGL ES 3.0 where that's all there is.
    static func defaultDrawer() -> FrameDrawer {
        #if canImport(SceneSDL)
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

    /// The scene as it is drawn into memory, without moving it on; nil when the backend can't read frames back. RealityKit
    /// gives an `NSImage` or `UIImage`; here it's an `ImageBuffer`.
    public func snapshot(saveToHDR: Bool, completion: @escaping (ImageBuffer?) -> Void) {
        completion(try? draw(read: true))
    }

    /// The target frames are drawn into: the frame's size in pixels, cleared to the background.
    var target: RenderTargetDescriptor {
        RenderTargetDescriptor(
            width: max(Int((frame.width * contentScaleFactor).rounded()), 1),
            height: max(Int((frame.height * contentScaleFactor).rounded()), 1),
            clearColor: environment.background.clearColor,
            postProcess: renderCallbacks.postProcess
        )
    }

    /// Where the view sees from: its camera entity's world transform, or the default camera's, 2 m back from the origin
    /// along +z, looking down -z.
    public var cameraTransform: Transform {
        encoder.cameraPlacement
    }

    /// The ray from the camera through a point in the view, in points from its top left, in world space: nil for a
    /// view with no area.
    public func ray(through screenPoint: CGPoint) -> (origin: SIMD3<Float>, direction: SIMD3<Float>)? {
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let uniforms = encoder.cameraUniforms(aspectRatio: Float(bounds.width / bounds.height))
        guard let unproject = uniforms.projectionMatrix.inverse,
              let cameraToWorld = uniforms.viewMatrix.inverse else { return nil }
        let x = Float(screenPoint.x / bounds.width) * 2 - 1
        let y = 1 - Float(screenPoint.y / bounds.height) * 2
        // The point on the near plane, in the camera's space, where the camera is the origin: so it's the direction,
        // with no far plane, which may be infinite, to unproject.
        let near = unproject * SIMD4<Float>(x, y, -1, 1)
        guard near.w != 0 else { return nil }
        let direction = cameraToWorld.transformDirection(SIMD3(near.x, near.y, near.z) / near.w).normalized
        return (cameraToWorld.transformPoint(.zero), direction)
    }

    /// The frame's commands, as the backend is given them.
    var encoder: RealityFrameEncoder {
        RealityFrameEncoder(scene: scene, environment: environment, time: Float(sceneTime))
    }

    private func draw(read: Bool) throws(RenderError) -> ImageBuffer? {
        let drawer = frameDrawer
        let encoder = encoder
        if read, let reader = drawer.read {
            return try reader(encoder, target)
        }
        try drawer.draw(encoder, target)
        return nil
    }
}

/// Draws encoded frames with whichever backend a view was given.
@MainActor
final class FrameDrawer {

    let draw: (RealityFrameEncoder, RenderTargetDescriptor) throws(RenderError) -> Void

    let read: ((RealityFrameEncoder, RenderTargetDescriptor) throws(RenderError) -> ImageBuffer)?

    init<Backend: RenderBackend>(_ backend: Backend) {
        draw = { encoder, target throws(RenderError) in
            var commands = try backend.beginFrame(target: target)
            encoder.encode(target: target, into: &commands)
            try backend.endFrame(commands)
        }
        read = nil
    }

    init<Backend: SnapshotRenderBackend>(_ backend: Backend) {
        draw = { encoder, target throws(RenderError) in
            var commands = try backend.beginFrame(target: target)
            encoder.encode(target: target, into: &commands)
            try backend.endFrame(commands)
        }
        read = { encoder, target throws(RenderError) in
            var commands = try backend.beginFrame(target: target)
            encoder.encode(target: target, into: &commands)
            return try backend.snapshot(commands)
        }
    }

    var canRead: Bool { read != nil }
}
