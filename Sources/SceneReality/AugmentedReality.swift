import Foundation
import Observation
import SceneCore
#if canImport(simd)
public import simd
#endif
#if (canImport(CoreVideo) && canImport(Darwin))
import CoreVideo
#endif
#if (canImport(CoreMotion) && canImport(Darwin))
import CoreMotion
#endif
#if (canImport(ImageIO) && canImport(Darwin))
import ImageIO
#endif
#if (canImport(AVFoundation) && canImport(Darwin))
import AVFoundation
#endif
#if canImport(ARKit) && (os(iOS) || os(visionOS))
import ARKit
#endif

// There's no AR here. RealityKit's types for it are all here to write code with, and say the hardware isn't available:
// what asks whether it's supported hears that it isn't, and what would start it throws or lists what's missing.

/// Why AR can't be started.
let noARHardware = RealityKitError.unsupported("The hardware isn't available")

extension Scene {

    /// Has what's anchored to the camera go where the scene's seen from.
    func followCamera() {
        for anchor in anchorList {
            guard let anchoring = anchor.components[AnchoringComponent.self], case .camera = anchoring.target else { continue }
            anchor.transformMatrix = RealityFrameEncoder(scene: self, environment: ARView.Environment(), time: 0).cameraPlacement.matrix
        }
    }
}

// MARK: - Tracking

/// Tracks the device and what's around it, as RealityKit's `SpatialTrackingSession`: here it can track nothing, and
/// running it says so.
public final class SpatialTrackingSession: Sendable {

    public struct Configuration: Sendable, CustomStringConvertible, CustomDebugStringConvertible {

        /// What anchors are to.
        public struct AnchorCapability: Equatable, Hashable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
            public let description: String
            public var debugDescription: String { description }

            public static let camera = AnchorCapability(description: "camera")
            public static let world = AnchorCapability(description: "world")
            public static let plane = AnchorCapability(description: "plane")
            public static let image = AnchorCapability(description: "image")
            public static let object = AnchorCapability(description: "object")
            public static let face = AnchorCapability(description: "face")
            public static let body = AnchorCapability(description: "body")
            public static let hand = AnchorCapability(description: "hand")
            public static let accessory = AnchorCapability(description: "accessory")
        }

        /// What the shape of the surroundings is for.
        public struct SceneUnderstandingCapability: Equatable, Hashable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
            public let description: String
            public var debugDescription: String { description }

            public static let occlusion = SceneUnderstandingCapability(description: "occlusion")
            public static let physics = SceneUnderstandingCapability(description: "physics")
            public static let collision = SceneUnderstandingCapability(description: "collision")
            public static let shadow = SceneUnderstandingCapability(description: "shadow")
        }

        public enum Camera: Hashable, Sendable {
            case back
            case front
        }

        let anchors: Set<AnchorCapability>
        let sceneUnderstanding: Set<SceneUnderstandingCapability>
        let camera: Camera

        public init(tracking anchorCapabilities: Set<AnchorCapability>, sceneUnderstanding: Set<SceneUnderstandingCapability> = [],
                    camera: Camera) {
            anchors = anchorCapabilities
            self.sceneUnderstanding = sceneUnderstanding
            self.camera = camera
        }

        public init(tracking capabilities: Set<AnchorCapability>) {
            self.init(tracking: capabilities, sceneUnderstanding: [], camera: .back)
        }

        public init(tracking anchorCapabilities: Set<AnchorCapability> = [], sceneUnderstanding: Set<SceneUnderstandingCapability> = []) {
            self.init(tracking: anchorCapabilities, sceneUnderstanding: sceneUnderstanding, camera: .back)
        }

        /// As much of it as can be: none.
        public func supportedConfiguration() -> Configuration { Configuration(tracking: [], camera: camera) }

        #if canImport(ARKit) && os(iOS)
        /// Nil, as nothing's supported.
        public func arConfiguration() -> ARConfiguration? { nil }
        #endif

        public var description: String {
            "tracking: \(anchors.map(\.description).sorted()), sceneUnderstanding: \(sceneUnderstanding.map(\.description).sorted())"
        }
        public var debugDescription: String { description }
    }

    /// What was asked for and can't be done.
    public struct UnavailableCapabilities: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
        public internal(set) var anchor: Set<Configuration.AnchorCapability> = []
        public internal(set) var sceneUnderstanding: Set<Configuration.SceneUnderstandingCapability> = []

        /// Nil: it doesn't come to asking for the camera.
        public var missingCameraAuthorization: Bool? { nil }

        #if os(visionOS) && canImport(ARKit)
        /// None: it doesn't come to asking.
        public var missingAuthorizations: Set<ARKitSession.AuthorizationType> { [] }
        #endif

        public init() {}

        public var description: String {
            "anchor: \(anchor.map(\.description).sorted()), sceneUnderstanding: \(sceneUnderstanding.map(\.description).sorted())"
        }
        public var debugDescription: String { description }
    }

    public init() {}

    /// All that was asked for, which is unavailable; nil when that was nothing.
    @discardableResult
    public func run(_ spatialTrackingConfiguration: Configuration) async -> UnavailableCapabilities? {
        unavailable(spatialTrackingConfiguration)
    }

    private func unavailable(_ configuration: Configuration) -> UnavailableCapabilities? {
        guard !configuration.anchors.isEmpty || !configuration.sceneUnderstanding.isEmpty else { return nil }
        var missing = UnavailableCapabilities()
        missing.anchor = configuration.anchors
        missing.sceneUnderstanding = configuration.sceneUnderstanding
        return missing
    }

    #if canImport(ARKit) && os(iOS)
    /// As without a session, which isn't run.
    @discardableResult @MainActor
    public func run(_ configuration: Configuration, session: ARSession, arConfiguration: ARConfiguration) async -> UnavailableCapabilities? {
        unavailable(configuration)
    }
    #endif

    public func stop() async {}
}

/// What AR found an entity to be, as RealityKit's `SceneUnderstandingComponent`. AR gives none here.
public struct SceneUnderstandingComponent: Component {

    public enum EntityType: Hashable, Sendable {
        /// A piece of the shape of the surroundings.
        case meshChunk
        case face
    }

    /// Who made the entity.
    public enum Origin: Hashable, Sendable {
        case system
        case user
    }

    public var entityType: EntityType?

    /// Always the app, as nothing else makes them here.
    public var origin: Origin { .user }

    public init(entityType: EntityType?) {
        self.entityType = entityType
    }

    public init() {
        self.init(entityType: nil)
    }
}

/// An entity AR found, as RealityKit's `HasSceneUnderstanding`.
@MainActor
public protocol HasSceneUnderstanding: Entity {}

public extension HasSceneUnderstanding {
    var sceneUnderstanding: SceneUnderstandingComponent {
        components[SceneUnderstandingComponent.self] ?? SceneUnderstandingComponent()
    }
}

/// Whose body an entity follows, as RealityKit's `BodyTrackingComponent`: kept, as none's tracked.
public struct BodyTrackingComponent: Component, Equatable {

    public enum Target: Hashable, Sendable {
        case any
        case body(identifier: UUID)
    }

    public var target: Target
    public var isPaused = false

    public init(_ target: Target) {
        self.target = target
    }

    public init() {
        self.init(.any)
    }
}

/// An entity that follows a body, as RealityKit's `HasBodyTracking`.
@MainActor
public protocol HasBodyTracking: HasTransform {}

public extension HasBodyTracking where Self: Entity {
    var bodyTracking: BodyTrackingComponent {
        get { components[BodyTrackingComponent.self] ?? BodyTrackingComponent() }
        set { components[BodyTrackingComponent.self] = newValue }
    }
}

/// A model that follows a body, as RealityKit's `BodyTrackedEntity`: here it stays in the pose it was made in.
public class BodyTrackedEntity: Entity, HasModel, HasBodyTracking {

    public required init() {
        super.init()
        components.set(BodyTrackingComponent())
    }
}

public extension Entity {

    /// A file's model, for a body there's nothing to track.
    static func loadBodyTracked(contentsOf url: URL, withName resourceName: String? = nil) throws -> BodyTrackedEntity {
        bodyTracked(try loadModel(contentsOf: url, withName: resourceName))
    }

    static func loadBodyTracked(named name: String, in bundle: Bundle? = nil) throws -> BodyTrackedEntity {
        bodyTracked(try loadModel(named: name, in: bundle))
    }

    private static func bodyTracked(_ model: ModelEntity) -> BodyTrackedEntity {
        let entity = BodyTrackedEntity()
        entity.name = model.name
        entity.transform = model.transform
        entity.model = model.model
        for child in Array(model.children) { entity.addChild(child) }
        return entity
    }
}

#if canImport(ARKit) && os(iOS)
/// The AR anchor an entity's for, as RealityKit's `ARKitAnchorComponent`.
public struct ARKitAnchorComponent: TransientComponent {
    nonisolated(unsafe) public let arAnchor: ARAnchor
}

public extension AnchoringComponent {

    init(_ anchor: ARAnchor) {
        self.init(.anchor(identifier: anchor.identifier))
    }
}

public extension AnchorEntity {

    /// An anchor that's never found: the session isn't run.
    convenience init(anchor: ARAnchor) {
        self.init(.anchor(identifier: anchor.identifier))
    }

    convenience init(raycastResult: ARRaycastResult) {
        self.init(world: raycastResult.worldTransform)
    }
}

public extension ARView {

    /// Nothing's found without AR.
    func raycast(from point: CGPoint, allowing target: ARRaycastQuery.Target, alignment: ARRaycastQuery.TargetAlignment) -> [ARRaycastResult] { [] }

    func hitTest(_ point: CGPoint, types: ARHitTestResult.ResultType) -> [ARHitTestResult] { [] }

    func makeRaycastQuery(from point: CGPoint, allowing target: ARRaycastQuery.Target,
                          alignment: ARRaycastQuery.TargetAlignment) -> ARRaycastQuery? { nil }

    func trackedRaycast(from point: CGPoint, allowing target: ARRaycastQuery.Target, alignment: ARRaycastQuery.TargetAlignment,
                        updateHandler: @escaping ([ARRaycastResult]) -> Void) -> ARTrackedRaycast? { nil }
}
#endif

// MARK: - Object capture

/// A camera's lens, as RealityKit's `LensDistortionData`.
public struct LensDistortionData: Sendable {
    public let center: SIMD2<Float>
    /// How much further out a point is seen, from the centre to the farthest corner.
    public let radialLookupTable: [Float]

    public init(center: SIMD2<Float>, radialLookupTable: [Float]) {
        self.center = center
        self.radialLookupTable = radialLookupTable
    }
}

#if !(canImport(CoreVideo) && canImport(Darwin))
public typealias CVPixelBuffer = ImageBuffer
#endif
#if !(canImport(CoreMotion) && canImport(Darwin))
public struct CMAcceleration: Sendable {
    public var x, y, z: Double

    public init(x: Double, y: Double, z: Double) {
        (self.x, self.y, self.z) = (x, y, z)
    }
}
#endif
#if !(canImport(ImageIO) && canImport(Darwin))
/// Which way up an image is, by EXIF's numbers.
public enum CGImagePropertyOrientation: UInt32, Sendable {
    case up = 1, upMirrored, down, downMirrored, leftMirrored, right, rightMirrored, left
}
#endif

/// A photograph to make a model from, as RealityKit's `PhotogrammetrySample`.
public struct PhotogrammetrySample: Identifiable, CustomStringConvertible {
    public typealias ID = Int

    public struct Camera {
        public var id: UInt32
        public var transform: Matrix4x4
        /// The camera's 3 by 3 matrix, its columns' last the principal point.
        public var intrinsics: simd_float3x3
        #if (canImport(AVFoundation) && canImport(Darwin))
        public var calibrationData: AVCameraCalibrationData?
        #endif
    }

    public let id: Int
    public let image: CVPixelBuffer
    public var metadata: [String: Any] = [:]
    public var depthDataMap: CVPixelBuffer?
    public var gravity: CMAcceleration?
    public var objectMask: CVPixelBuffer?

    public init(id: Int, image: CVPixelBuffer) {
        self.id = id
        self.image = image
    }

    /// Reads what a capture session saved; there being no such session, it throws.
    public init(contentsOf url: URL) async throws {
        throw noARHardware
    }

    public init(contentsOf url: URL) throws {
        throw noARHardware
    }

    // What only a capture session knows.
    public var depthConfidenceMap: CVPixelBuffer? { nil }
    public var camera: Camera? { nil }
    public var boundingBox: Matrix4x4? { nil }
    public var captureTime: Date? { nil }
    public var orientation: CGImagePropertyOrientation { .up }
    public var scanPassID: Int? { nil }
    public var sessionID: UUID? { nil }

    public var description: String { "PhotogrammetrySample \(id)" }
}

/// Makes a model of an object from photographs of it, as RealityKit's `PhotogrammetrySession`. It isn't supported here,
/// as on a Mac without the hardware: `isSupported` is false, and making one throws.
public class PhotogrammetrySession: Identifiable {
    public typealias ID = UUID

    public struct Limits: Sendable {
        public var maximumInputImageDimension: Int { 0 }
        public var maximumNumberOfInputImages: Int { 0 }
    }

    public static let limits = Limits()

    public enum Error: Swift.Error, LocalizedError {
        case invalidImages(URL)
        case invalidOutput(URL)
        case insufficientStorage(requiredBytes: Int64)

        public var localizedDescription: String {
            switch self {
            case .invalidImages(let url): "The images at \(url.path) can't be read"
            case .invalidOutput(let url): "Nothing can be written at \(url.path)"
            case .insufficientStorage(let bytes): "\(bytes) bytes of storage are needed"
            }
        }

        public var errorDescription: String? { localizedDescription }
    }

    public struct Configuration: Equatable, Sendable {

        public enum SampleOrdering: Hashable, Sendable {
            case unordered
            case sequential
        }

        public enum FeatureSensitivity: Hashable, Sendable {
            case normal
            case high
        }

        public enum MeshPrimitive: Hashable, Sendable {
            case triangle
            case quad
        }

        public struct CustomDetailSpecification: Equatable, Sendable {

            public enum TextureDimension: UInt, Hashable, Sendable {
                case oneK = 1024
                case twoK = 2048
                case fourK = 4096
                case eightK = 8192
                case sixteenK = 16384
            }

            public struct TextureMapOutputs: OptionSet, Equatable, Sendable {
                public let rawValue: UInt
                public init(rawValue: UInt) { self.rawValue = rawValue }
                public static let diffuseColor = TextureMapOutputs(rawValue: 1 << 0)
                public static let normal = TextureMapOutputs(rawValue: 1 << 1)
                public static let roughness = TextureMapOutputs(rawValue: 1 << 2)
                public static let displacement = TextureMapOutputs(rawValue: 1 << 3)
                public static let ambientOcclusion = TextureMapOutputs(rawValue: 1 << 4)
                public static let all: TextureMapOutputs = [.diffuseColor, .normal, .roughness, .displacement, .ambientOcclusion]
            }

            public enum TextureFormat: Equatable, Sendable {
                case png
                case jpeg(compressionQuality: Float = 0.8)
            }

            public var maximumPolygonCount: UInt = 100_000
            public var maximumTextureDimension = TextureDimension.fourK
            public var outputTextureMaps = TextureMapOutputs.all
            public var textureFormat = TextureFormat.png

            public init() {}
        }

        public var isObjectMaskingEnabled = true
        public var customDetailSpecification = CustomDetailSpecification()
        public var meshPrimitive = MeshPrimitive.triangle
        public var sampleOrdering = SampleOrdering.unordered
        public var featureSensitivity = FeatureSensitivity.normal
        public var checkpointDirectory: URL?
        public var ignoreBoundingBox = false

        public init() {}

        public init(checkpointDirectory: URL) {
            self.checkpointDirectory = checkpointDirectory
        }
    }

    public enum Request: Hashable, Sendable {
        case modelFile(url: URL, detail: Detail = .reduced, geometry: Geometry? = nil)
        case modelEntity(detail: Detail = .reduced, geometry: Geometry? = nil)
        case bounds
        case pointCloud
        case poses

        public enum Detail: Int, Hashable, Sendable {
            case preview
            case reduced
            case medium
            case full
            case raw
            case custom
        }

        /// What of the object to keep, and how to place it.
        public struct Geometry: Hashable, Sendable {
            public var orientedBounds: OrientedBoundingBox
            public var transform: Transform

            /// The bounds without their turn.
            public var bounds: BoundingBox {
                get { orientedBounds.boundingBox }
                set { orientedBounds.boundingBox = newValue }
            }

            public init(orientedBounds: OrientedBoundingBox, transform: Transform = Transform.identity) {
                self.orientedBounds = orientedBounds
                self.transform = transform
            }

            public init(bounds: BoundingBox = BoundingBox.empty, transform: Transform = Transform.identity) {
                self.init(orientedBounds: OrientedBoundingBox(orientation: .identity, boundingBox: bounds), transform: transform)
            }
        }

        public init(modelFile: URL) {
            self = .modelFile(url: modelFile)
        }
    }

    public enum Result: Sendable {
        case modelFile(URL)
        case modelEntity(ModelEntity)
        case bounds(BoundingBox)
        case pointCloud(PointCloud)
        case poses(Poses)
    }

    /// Where a photograph was taken from.
    public struct Pose: Sendable {
        public let translation: SIMD3<Float>
        public let rotation: Quaternion
        public var transform: Transform { Transform(scale: .one, rotation: rotation, translation: translation) }
        public var intrinsics: simd_float3x3? { nil }
        public var lensDistortionData: LensDistortionData? { nil }
    }

    public struct Poses: Sendable {
        public let posesBySample: [Int: Pose]
        public let urlsBySample: [Int: URL]
    }

    public struct PointCloud: Sendable {
        public struct Point: Sendable {
            public let position: SIMD3<Float>
            public let color: SIMD4<UInt8>
        }

        public let points: [Point]
    }

    public enum Output: Sendable {
        case inputComplete
        case requestError(Request, any Swift.Error)
        case requestComplete(Request, Result)
        case requestProgress(Request, fractionComplete: Double)
        case requestProgressInfo(Request, ProgressInfo)
        case processingComplete
        case processingCancelled
        case invalidSample(id: Int, reason: String)
        case skippedSample(id: Int)
        case automaticDownsampling
        case stitchingIncomplete

        public struct ProgressInfo: Sendable {
            public let estimatedRemainingTime: TimeInterval?
            public let processingStage: ProcessingStage?
        }

        public enum ProcessingStage: Hashable, Sendable {
            case preProcessing
            case imageAlignment
            case pointCloudGeneration
            case meshGeneration
            case textureMapping
            case optimization
        }

        public var localizedDescription: String { "\(self)" }
    }

    /// What a session tells as it works: nothing here.
    public struct Outputs: AsyncSequence {
        public typealias Element = Output
        public typealias AsyncIterator = Iterator

        public struct Iterator: AsyncIteratorProtocol {
            public mutating func next() async throws -> Output? { nil }
        }

        public func makeAsyncIterator() -> Iterator { Iterator() }
    }

    /// Whether the hardware's available: it isn't.
    public static var isSupported: Bool { false }

    public let id = UUID()
    public let configuration: Configuration

    private init(unavailable configuration: Configuration) throws {
        self.configuration = configuration
        throw noARHardware
    }

    public convenience init(input: URL, configuration: Configuration = Configuration()) throws {
        try self.init(unavailable: configuration)
    }

    public convenience init<S: Sequence>(input: S, configuration: Configuration = Configuration()) throws
    where S.Element == PhotogrammetrySample {
        try self.init(unavailable: configuration)
    }

    public func process(requests: [Request]) throws { throw noARHardware }
    public func cancel() {}
    public var activeRequests: [Request] { [] }
    public var isProcessing: Bool { false }
    public var outputs: Outputs { Outputs() }
}

/// Takes the photographs a model's made from, as RealityKit's `ObjectCaptureSession`. It isn't supported here:
/// `isSupported` is false, and one that's started fails.
@MainActor
public class ObjectCaptureSession: Identifiable, Observation.Observable {
    public typealias ID = ObjectIdentifier

    public enum Error: Swift.Error, LocalizedError {
        case cancelled
        case directoryNotEmpty(URL)
        case insufficientStorage(requiredBytes: Int64)
        case sensorFailed
        case trackingFailed

        public var localizedDescription: String {
            switch self {
            case .cancelled: "The capture was cancelled"
            case .directoryNotEmpty(let url): "There are files in \(url.path)"
            case .insufficientStorage(let bytes): "\(bytes) bytes of storage are needed"
            case .sensorFailed: "The hardware isn't available"
            case .trackingFailed: "The device can't be tracked"
            }
        }

        public var errorDescription: String? { localizedDescription }
    }

    public enum CaptureState: Equatable, Sendable {
        case initializing
        case ready
        case detecting
        case capturing
        case finishing
        case completed
        case failed(any Swift.Error)

        /// Failures are the same when they say the same.
        public static func == (a: CaptureState, b: CaptureState) -> Bool {
            switch (a, b) {
            case (.initializing, .initializing), (.ready, .ready), (.detecting, .detecting), (.capturing, .capturing),
                 (.finishing, .finishing), (.completed, .completed): true
            case (.failed(let a), .failed(let b)): String(describing: a) == String(describing: b)
            default: false
            }
        }
    }

    public enum Feedback: Hashable, Sendable {
        case objectTooClose
        case objectTooFar
        case movingTooFast
        case environmentLowLight
        case environmentTooDark
        case outOfFieldOfView
        case objectNotFlippable
        case objectNotDetected
        case overCapturing
    }

    public enum Tracking: Hashable, Sendable {
        public enum Reason: Hashable, Sendable {
            case initializing
            case excessiveMotion
            case insufficientFeatures
            case relocalizing
        }

        case notAvailable
        case limited(reason: Reason)
        case normal
    }

    public struct Configuration: Sendable {
        public var checkpointDirectory: URL?
        public var isOverCaptureEnabled = false

        public init() {}
    }

    /// What something becomes: what it is, and for a state what it's failed to be.
    public struct Updates<Element: Sendable>: AsyncSequence, Sendable {
        public typealias AsyncIterator = Iterator
        let stream: AsyncStream<Element>

        public struct Iterator: AsyncIteratorProtocol {
            var iterator: AsyncStream<Element>.Iterator
            public mutating func next() async -> Element? { await iterator.next() }
        }

        public func makeAsyncIterator() -> Iterator { Iterator(iterator: stream.makeAsyncIterator()) }

        /// One that says one thing and ends.
        init(_ element: Element) {
            stream = AsyncStream {
                $0.yield(element)
                $0.finish()
            }
        }

        init(_ stream: AsyncStream<Element>) {
            self.stream = stream
        }
    }

    /// Whether the hardware's available: it isn't.
    public static var isSupported: Bool { false }

    public init() {}

    public private(set) var state = CaptureState.initializing {
        didSet {
            for listener in listeners { listener.yield(state) }
            if case .failed = state {
                for listener in listeners { listener.finish() }
                listeners = []
            }
        }
    }

    private var listeners: [AsyncStream<CaptureState>.Continuation] = []

    public var stateUpdates: Updates<CaptureState> {
        let (stream, continuation) = AsyncStream<CaptureState>.makeStream()
        continuation.yield(state)
        if case .failed = state { continuation.finish() } else { listeners.append(continuation) }
        return Updates(stream)
    }

    public private(set) var configuration = Configuration()
    public var isAutoCaptureEnabled = true
    public var shouldPlayHaptics = true
    public var cameraTracking: Tracking { .notAvailable }
    public var cameraTrackingUpdates: Updates<Tracking> { Updates(cameraTracking) }
    public var feedback: Set<Feedback> { [] }
    public var feedbackUpdates: Updates<Set<Feedback>> { Updates(feedback) }
    public var canRequestImageCapture: Bool { false }
    public var canRequestImageCaptureUpdates: Updates<Bool> { Updates(canRequestImageCapture) }
    public var isPaused: Bool { false }
    public var isPausedUpdates: Updates<Bool> { Updates(isPaused) }
    public var maximumNumberOfInputImages: Int { 0 }
    public var numberOfShotsTaken: Int { 0 }
    public var numberOfShotsTakenUpdates: Updates<Int> { Updates(numberOfShotsTaken) }
    public var userCompletedScanPass: Bool { false }
    public var userCompletedScanPassUpdates: Updates<Bool> { Updates(userCompletedScanPass) }

    /// Fails, for want of the hardware.
    public func start(imagesDirectory: URL, configuration: Configuration = Configuration()) {
        self.configuration = configuration
        state = .failed(Error.sensorFailed)
    }

    public func startDetecting() -> Bool { false }
    @discardableResult public func resetDetection() -> Bool { false }
    public func startCapturing() {}
    public func requestImageCapture() {}
    public func beginNewScanPass() {}
    public func beginNewScanPassAfterFlip() {}
    public func pause() {}
    public func resume() {}
    public func finish() {}

    public func cancel() {
        state = .failed(Error.cancelled)
    }
}
