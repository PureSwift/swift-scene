#if (canImport(AVFoundation) && canImport(Darwin))
import AVFoundation
import CoreVideo
import VideoToolbox
import SceneCore

/// How a video's shown, as RealityKit's `VideoPlaybackController`. One view's shown: the first of a video with two.
public class VideoPlaybackController: @unchecked Sendable {

    public enum ViewingMode: Hashable, Sendable {
        case mono
        /// An eye each: needs a headset.
        case stereo
    }

    /// Where the frames come from.
    let source: VideoSource

    init(_ source: VideoSource) {
        self.source = source
    }

    public var preferredViewingMode = ViewingMode.mono

    /// Nil before there's a frame.
    public var currentViewingMode: ViewingMode? { source.size == nil ? nil : .mono }

    /// The size of the last frame, in pixels.
    public var currentImageSize: CGSize? { source.size.map { CGSize(width: $0.x, height: $0.y) } }
}

/// The frames of a player, read as they're drawn.
final class VideoSource: @unchecked Sendable {

    let player: AVPlayer?
    let renderer: AnyObject?
    private let lock = NSLock()
    private var output: AVPlayerItemVideoOutput?
    private weak var item: AVPlayerItem?
    private var last: ImageBuffer?

    init(player: AVPlayer) {
        self.player = player
        renderer = nil
    }

    init(renderer: AnyObject) {
        self.renderer = renderer
        player = nil
    }

    /// The sources of players, so that a player's material and component read the same frames.
    private nonisolated(unsafe) static let known = NSMapTable<AnyObject, VideoSource>.weakToWeakObjects()
    private static let knownLock = NSLock()

    static func of(_ object: AnyObject, _ make: () -> VideoSource) -> VideoSource {
        knownLock.lock()
        defer { knownLock.unlock() }
        if let source = known.object(forKey: object) { return source }
        let source = make()
        known.setObject(source, forKey: object)
        return source
    }

    var size: SIMD2<Int>? {
        lock.lock()
        defer { lock.unlock() }
        return last.map { SIMD2($0.width, $0.height) }
    }

    /// The frame that's due, or the last one shown.
    func image() -> ImageBuffer? {
        lock.lock()
        defer { lock.unlock() }
        if let buffer = pixelBuffer(), let image = Self.read(buffer) { last = image }
        return last
    }

    private func pixelBuffer() -> CVPixelBuffer? {
        if let player {
            guard let current = player.currentItem else { return nil }
            if current !== item {
                if let output { item?.remove(output) }
                let made = AVPlayerItemVideoOutput(pixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
                current.add(made)
                output = made
                item = current
            }
            let time = current.currentTime()
            guard let output, output.hasNewPixelBuffer(forItemTime: time) || last == nil else { return nil }
            return output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil)
        }
        // Core Media gives a renderer's frame only while it's paused: the last one stays until then.
        if #available(macOS 15.0, iOS 18.0, tvOS 18.0, visionOS 2.0, *), let renderer = renderer as? AVSampleBufferVideoRenderer {
            return renderer.displayedPixelBuffer()
        }
        return nil
    }

    /// A pixel buffer as an image, through Core Image's transfer for formats other than blue, green, red, alpha.
    static func read(_ buffer: CVPixelBuffer) -> ImageBuffer? {
        var source = buffer
        if CVPixelBufferGetPixelFormatType(buffer) != kCVPixelFormatType_32BGRA {
            var made: CVPixelBuffer?, session: VTPixelTransferSession?
            CVPixelBufferCreate(nil, CVPixelBufferGetWidth(buffer), CVPixelBufferGetHeight(buffer), kCVPixelFormatType_32BGRA, nil, &made)
            VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &session)
            guard let made, let session, VTPixelTransferSessionTransferImage(session, from: buffer, to: made) == noErr else { return nil }
            source = made
        }
        CVPixelBufferLockBaseAddress(source, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(source, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(source) else { return nil }
        let row = CVPixelBufferGetBytesPerRow(source), height = CVPixelBufferGetHeight(source)
        return ImageBuffer(width: CVPixelBufferGetWidth(source), height: height, format: .bgra8, bytesPerRow: row,
                           pixels: Array(UnsafeRawBufferPointer(start: base, count: row * height)))
    }
}

/// A video for a surface, as RealityKit's `VideoMaterial`: unlit, and black before its first frame.
public struct VideoMaterial: DescribedMaterial, DrawingSettable {

    public typealias FaceCulling = MaterialParameterTypes.FaceCulling
    public typealias TriangleFillMode = MaterialParameterTypes.TriangleFillMode

    public let controller: VideoPlaybackController
    public var faceCulling: FaceCulling = .back
    public var triangleFillMode: TriangleFillMode = .fill
    public var readsDepth = true
    public var writesDepth = true

    public init(avPlayer: AVPlayer) {
        controller = VideoPlaybackController(.of(avPlayer) { VideoSource(player: avPlayer) })
    }

    @available(macOS 15.0, iOS 18.0, tvOS 18.0, visionOS 2.0, *)
    public init(videoRenderer: AVSampleBufferVideoRenderer) {
        controller = VideoPlaybackController(.of(videoRenderer) { VideoSource(renderer: videoRenderer) })
    }

    public var avPlayer: AVPlayer? {
        get { controller.source.player }
        set {
            guard let newValue, newValue !== controller.source.player else { return }
            self = with(VideoMaterial(avPlayer: newValue))
        }
    }

    @available(macOS 15.0, iOS 18.0, tvOS 18.0, visionOS 2.0, *)
    public var videoRenderer: AVSampleBufferVideoRenderer? { controller.source.renderer as? AVSampleBufferVideoRenderer }

    private func with(_ other: VideoMaterial) -> VideoMaterial {
        var made = other
        made.faceCulling = faceCulling
        made.triangleFillMode = triangleFillMode
        made.readsDepth = readsDepth
        made.writesDepth = writesDepth
        return made
    }

    var descriptor: MaterialDescriptor {
        let diffuse: MaterialProperty = controller.source.image().map { .init(.texture(.image($0)), sampler: TextureSampler(wrapS: .clamp, wrapT: .clamp)) }
            ?? .color(SIMD4(0, 0, 0, 1))
        var descriptor = MaterialDescriptor(lightingModel: .unlit, diffuse: diffuse)
        descriptor.alphaMode = .opaque
        descriptor.isToneMapped = false
        MaterialDrawing(faceCulling: faceCulling, triangleFillMode: triangleFillMode, readsDepth: readsDepth, writesDepth: writesDepth)
            .apply(to: &descriptor)
        return descriptor
    }
}

/// Shows a video on a screen of its own at an entity, as RealityKit's `VideoPlayerComponent`: a metre high, or less for
/// a video wider than 16 by 9 is. Without controls or captions.
public struct VideoPlayerComponent: Component {

    let material: VideoMaterial

    public var desiredViewingMode = VideoPlaybackController.ViewingMode.mono

    public init(avPlayer: AVPlayer) {
        material = VideoMaterial(avPlayer: avPlayer)
    }

    @available(macOS 15.0, iOS 18.0, tvOS 18.0, visionOS 2.0, *)
    public init(videoRenderer: AVSampleBufferVideoRenderer) {
        material = VideoMaterial(videoRenderer: videoRenderer)
    }

    public var avPlayer: AVPlayer? { material.avPlayer }

    @available(macOS 15.0, iOS 18.0, tvOS 18.0, visionOS 2.0, *)
    public var videoRenderer: AVSampleBufferVideoRenderer? { material.videoRenderer }

    /// Whether there's a frame to show yet.
    public enum RenderingStatus: Hashable, Sendable {
        case loading
        case ready
    }

    public var currentRenderingStatus: RenderingStatus { screenVideoDimension == .zero ? .loading : .ready }

    /// How a video fills an immersive space.
    public enum ImmersiveViewingMode: Hashable, Sendable {
        case full
        case portal
        case progressive
    }

    /// How a spatial video's shown.
    public enum SpatialVideoMode: Hashable, Sendable {
        case screen
        case spatial
    }

    /// What's done where a video moves too much for comfort.
    public enum VideoComfortMitigation: Hashable, Sendable {
        case pause
        case play
        case reduceImmersion
    }

    // These are for a headset's video: they're kept, and a flat screen's shown.
    public var desiredImmersiveViewingMode = ImmersiveViewingMode.portal
    public var desiredSpatialVideoMode = SpatialVideoMode.screen
    public var isPassthroughTintingEnabled = false
    /// The size a portal's drawn at, in metres.
    public var portalSize = SIMD2<Float>(0, 0)

    /// Nil: it's on a screen.
    public var immersiveViewingMode: ImmersiveViewingMode? { nil }
    public var spatialVideoMode: SpatialVideoMode { .screen }

    public var viewingMode: VideoPlaybackController.ViewingMode? { material.controller.currentViewingMode }

    /// The video's size in pixels; zero before its first frame.
    public var screenVideoDimension: SIMD2<Float> {
        material.controller.source.size.map { SIMD2(Float($0.x), Float($0.y)) } ?? .zero
    }

    /// The screen's size, in the entity's space; zero before its first frame.
    public var playerScreenSize: SIMD2<Float> {
        let size = screenVideoDimension
        guard size.x > 0, size.y > 0 else { return .zero }
        let width = size.x / size.y, widest: Float = 16 / 9
        return width > widest ? SIMD2(widest, widest / width) : SIMD2(width, 1)
    }

    /// The screen, once there's a frame.
    @MainActor
    func model(of entity: Entity) -> ModelComponent? {
        _ = material.controller.source.image()
        let size = playerScreenSize
        guard size.x > 0 else { return nil }
        let known = entity.videoScreen
        let screen: Entity.VideoScreen
        if let known, known.size == size {
            screen = known
        } else {
            screen = .init(size: size, mesh: .generatePlane(width: size.x, height: size.y))
            entity.videoScreen = screen
            let dimension = screenVideoDimension
            entity.scene?.post(VideoPlayerEvents.VideoSizeDidChange(entity: entity, videoDimension: dimension, screenMeshSize: size))
            if known == nil {
                entity.scene?.post(VideoPlayerEvents.RenderingStatusDidChange(previousStatus: .loading, currentStatus: .ready))
                entity.scene?.post(VideoPlayerEvents.ContentTypeDidChange(entity: entity, contentType: .mono, previousType: .invalid))
                entity.scene?.post(VideoPlayerEvents.ViewingModeDidChange(entity: entity, currentViewingMode: .mono, previousViewingMode: nil))
            }
        }
        return ModelComponent(mesh: screen.mesh, materials: [material])
    }
}

/// What happens to an entity's video, as RealityKit's `VideoPlayerEvents`.
public enum VideoPlayerEvents {

    /// Its frames are another size, as they are at its first.
    public struct VideoSizeDidChange: Event, EntityEvent {
        public let entity: Entity
        public let videoDimension: SIMD2<Float>
        public let screenMeshSize: SIMD2<Float>
        public var eventEntity: Entity? { entity }
    }

    public struct RenderingStatusDidChange: Event, Sendable {
        public let previousStatus: VideoPlayerComponent.RenderingStatus
        public let currentStatus: VideoPlayerComponent.RenderingStatus
    }

    public struct ContentTypeDidChange: Event, EntityEvent {
        public enum ContentType: UInt8, Hashable, Sendable {
            case invalid
            /// What's sent here, whatever the video's: its first view's shown.
            case mono
            case stereo
            case immersive
            case halfEquirectangular
            case equirectangular
            case parametricImmersive
        }
        public let entity: Entity
        public let contentType: ContentType
        public let previousType: ContentType
        public var eventEntity: Entity? { entity }
    }

    public struct ViewingModeDidChange: Event, EntityEvent {
        public let entity: Entity
        public let currentViewingMode: VideoPlaybackController.ViewingMode?
        public let previousViewingMode: VideoPlaybackController.ViewingMode?
        public var eventEntity: Entity? { entity }
    }

    // Not sent here, where videos are on flat screens.

    /// Its immersive mode is another.
    public struct ImmersiveViewingModeDidChange: Event, Sendable {
        public let previousMode: VideoPlayerComponent.ImmersiveViewingMode?
        public let currentMode: VideoPlayerComponent.ImmersiveViewingMode?
    }

    /// It begins to change.
    public struct ImmersiveViewingModeWillTransition: Event, Sendable {
        public let previousMode: VideoPlayerComponent.ImmersiveViewingMode?
        public let currentMode: VideoPlayerComponent.ImmersiveViewingMode?
    }

    /// It has changed.
    public struct ImmersiveViewingModeDidTransition: Event, Sendable {
        public let previousMode: VideoPlayerComponent.ImmersiveViewingMode?
        public let currentMode: VideoPlayerComponent.ImmersiveViewingMode?
    }

    /// Its spatial video is shown another way.
    public struct SpatialVideoModeDidChange: Event, Sendable {
        public let previousMode: VideoPlayerComponent.SpatialVideoMode
        public let currentMode: VideoPlayerComponent.SpatialVideoMode
    }

    /// Something was done for comfort.
    public struct VideoComfortMitigationDidOccur: Event, Sendable {
        public let comfortMitigation: VideoPlayerComponent.VideoComfortMitigation
    }
}
#endif
