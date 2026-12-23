import Foundation
import SceneCore
#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

// MARK: - Models

/// What an entity draws, as RealityKit's `ModelComponent`: a mesh, and a material for each of its parts.
public struct ModelComponent: Component {

    public var mesh: MeshResource

    /// One for each material index the mesh uses; a part past the end draws with the last.
    public var materials: [any Material]

    /// Kept, not used: swift-scene draws a model's bounds as its mesh's.
    public var boundsMargin: Float = 0

    public init(mesh: MeshResource, materials: [any Material]) {
        self.mesh = mesh
        self.materials = materials
    }
}

/// How opaque an entity and those below it draw, as RealityKit's `OpacityComponent`: 0 to 1, multiplied down the
/// hierarchy.
public struct OpacityComponent: Component, Equatable {

    public var opacity: Float

    public init(opacity: Float = 1) {
        self.opacity = opacity
    }
}

// MARK: - Lights

/// The lux, or candela at a metre, that light a matte white surface to white: RealityKit's, as measured.
let realityLightUnit: Float = 2043.7

/// Light from far away in one direction, its entity's -z, as RealityKit's `DirectionalLightComponent`.
public struct DirectionalLightComponent: Component, Equatable {

    public typealias Color = Material.Color

    /// sRGB, as RealityKit's.
    public var color: Material.Color

    /// In lux.
    public var intensity: Float

    /// Kept: there's no real world for it to cast shadows on.
    public var isRealWorldProxy: Bool = false

    /// What it lights: entities in any of its layers.
    public var layers: RenderLayer.Set = [.defaultLayer]

    public init(color: Material.Color = .white, intensity: Float = 2145.7078, isRealWorldProxy: Bool) {
        self.color = color
        self.intensity = intensity
        self.isRealWorldProxy = isRealWorldProxy
    }

    public init(color: Color = .white, intensity: Float = 2145.7078) {
        self.init(color: color, intensity: intensity, isRealWorldProxy: false)
    }

    var descriptor: LightDescriptor {
        LightDescriptor(kind: .directional, color: color.linearRGBA.xyz, intensity: 1000 * intensity / realityLightUnit)
    }
}

/// Light from a point in every direction, as RealityKit's `PointLightComponent`.
public struct PointLightComponent: Component, Equatable {

    public typealias Color = Material.Color

    public var color: Material.Color

    /// In lumens.
    public var intensity: Float

    /// Where the light ends, in metres.
    public var attenuationRadius: Float

    /// The power of distance the light weakens by.
    public var attenuationFalloffExponent: Float = 2

    /// What it lights: entities in any of its layers.
    public var layers: RenderLayer.Set = [.defaultLayer]

    public init(color: Material.Color = .white, intensity: Float = 26963.76, attenuationRadius: Float = 10) {
        self.color = color
        self.intensity = intensity
        self.attenuationRadius = attenuationRadius
    }

    public init(color: Color = .white, intensity: Float = 26963.76, attenuationRadius: Float = 10,
                attenuationFalloffExponent: Float = 2) {
        self.init(color: color, intensity: intensity, attenuationRadius: attenuationRadius)
        self.attenuationFalloffExponent = attenuationFalloffExponent
    }

    public init(cgColor: RealityCGColor, intensity: Float = 26963.76, attenuationRadius: Float = 10) {
        self.init(color: RealityColor.make(linear: cgColor.linearComponents), intensity: intensity, attenuationRadius: attenuationRadius)
    }

    var descriptor: LightDescriptor {
        LightDescriptor(kind: .omni, color: color.linearRGBA.xyz, intensity: 1000 * candela(intensity),
                        attenuationEndDistance: attenuationRadius, attenuationFalloffExponent: attenuationFalloffExponent,
                        falloffModel: .windowed)
    }
}

/// Light from a point in a cone about its entity's -z, as RealityKit's `SpotLightComponent`.
public struct SpotLightComponent: Component, Equatable {

    public typealias Color = Material.Color

    public var color: Material.Color

    /// In lumens.
    public var intensity: Float

    /// The angle of the whole cone where the light is full, in degrees.
    public var innerAngleInDegrees: Float

    /// The angle of the whole cone where it ends.
    public var outerAngleInDegrees: Float

    public var attenuationRadius: Float

    /// The power of distance the light weakens by.
    public var attenuationFalloffExponent: Float = 2

    /// What it lights: entities in any of its layers.
    public var layers: RenderLayer.Set = [.defaultLayer]

    public init(color: Color = .white, intensity: Float = 6740.94, innerAngleInDegrees: Float = 45,
                outerAngleInDegrees: Float = 60, attenuationRadius: Float = 10, attenuationFalloffExponent: Float = 2) {
        self.init(color: color, intensity: intensity, innerAngleInDegrees: innerAngleInDegrees,
                  outerAngleInDegrees: outerAngleInDegrees, attenuationRadius: attenuationRadius)
        self.attenuationFalloffExponent = attenuationFalloffExponent
    }

    public init(color: Material.Color = .white, intensity: Float = 6740.94, innerAngleInDegrees: Float = 45,
                outerAngleInDegrees: Float = 60, attenuationRadius: Float = 10) {
        self.color = color
        self.intensity = intensity
        self.innerAngleInDegrees = innerAngleInDegrees
        self.outerAngleInDegrees = outerAngleInDegrees
        self.attenuationRadius = attenuationRadius
    }

    var descriptor: LightDescriptor {
        LightDescriptor(kind: .spot, color: color.linearRGBA.xyz, intensity: 4 * 1000 * candela(intensity),
                        attenuationEndDistance: attenuationRadius, attenuationFalloffExponent: attenuationFalloffExponent,
                        spotInnerAngle: innerAngleInDegrees, spotOuterAngle: outerAngleInDegrees, falloffModel: .windowed)
    }
}

/// Lumens spread over a sphere, in candela, over swift-scene's light unit.
private func candela(_ lumens: Float) -> Float {
    lumens / (4 * .pi) / realityLightUnit
}

// MARK: - Cameras

/// A perspective lens looking down its entity's -z, as RealityKit's `PerspectiveCameraComponent`.
public struct PerspectiveCameraComponent: Component, Equatable {

    /// In metres.
    public var near: Float

    public var far: Float

    /// The field of view, up or across as `fieldOfViewOrientation` says.
    public var fieldOfViewInDegrees: Float

    public var fieldOfViewOrientation = CameraFieldOfViewOrientation.vertical

    public init(near: Float = 0.01, far: Float = .infinity, fieldOfViewInDegrees: Float = 60) {
        self.near = near
        self.far = far
        self.fieldOfViewInDegrees = fieldOfViewInDegrees
    }

    public init(near: Float = 0.01, far: Float = .infinity, fieldOfViewInDegrees: Float = 60,
                fieldOfViewOrientation: CameraFieldOfViewOrientation = .vertical) {
        self.init(near: near, far: far, fieldOfViewInDegrees: fieldOfViewInDegrees)
        self.fieldOfViewOrientation = fieldOfViewOrientation
    }

    var descriptor: CameraDescriptor {
        // RealityKit's far plane is infinite by default, and drawn so: nothing is cut off however far away.
        CameraDescriptor(fieldOfView: fieldOfViewInDegrees,
                         projectionDirection: fieldOfViewOrientation == .vertical ? .vertical : .horizontal,
                         zNear: near, zFar: far)
    }
}

/// Parallel projection down its entity's -z, as RealityKit's `OrthographicCameraComponent`.
public struct OrthographicCameraComponent: Component, Equatable, Sendable {

    public var near: Float = 0.01

    /// Infinity is drawn as 1000 m: a parallel projection has to end somewhere.
    public var far: Float = 1000

    /// Half of what it sees, up or across as `scaleDirection` says, in metres.
    public var scale: Float = 1

    public var scaleDirection = CameraFieldOfViewOrientation.vertical

    public init() {}

    func projectionMatrix(aspectRatio: Float) -> Matrix4x4 {
        let half = scaleDirection == .vertical ? scale : scale / max(aspectRatio, 1e-6)
        return CameraDescriptor(usesOrthographicProjection: true, orthographicScale: half, zNear: near,
                                zFar: far.isFinite ? far : 1000).projectionMatrix(aspectRatio: aspectRatio)
    }
}

/// A camera with a projection of the app's own, as RealityKit's `ProjectiveTransformCameraComponent`.
public struct ProjectiveTransformCameraComponent: Component, Equatable, Sendable {

    /// From the camera's space to clip space, as `PerspectiveCameraComponent` makes: its depth from −w to w, as
    /// OpenGL's, where RealityKit's is from w to 0.
    public var transform: Matrix4x4

    public init(projectionMatrix: Matrix4x4) {
        transform = projectionMatrix
    }
}

/// What a camera's field of view or scale measures, as RealityKit's `CameraFieldOfViewOrientation`.
public enum CameraFieldOfViewOrientation: Hashable, Sendable {
    case vertical
    case horizontal
}

// MARK: - Anchoring

/// What an anchor holds its entities to, as RealityKit's `AnchoringComponent`. Without AR, only `.world` places
/// anything: what's anchored to another target isn't anchored or active, as in RealityKit on a Mac.
public struct AnchoringComponent: Component, Equatable {

    public enum Target: Hashable, Sendable {
        /// A place in the scene.
        case world(transform: Matrix4x4)
        /// A horizontal or vertical surface: needs AR.
        case plane(Alignment, classification: Classification, minimumBounds: SIMD2<Float>)
        /// An image of a group in an AR resource group: needs AR.
        case image(group: String, name: String)
        /// An image from anywhere: needs AR.
        case referenceImage(from: ImageAnchoringSource)
        /// A scanned object: needs AR.
        case referenceObject(from: ObjectAnchoringSource)
        /// The viewer's head or camera: needs AR.
        case camera
        /// Needs AR, as the rest that track something do.
        case face
        case body
        case head
        case hand(Chirality, location: HandLocation)
        case accessory(from: AccessoryAnchoringSource, location: AccessoryLocation)
        /// An AR session's anchor.
        case anchor(identifier: UUID)
        case object(group: String, name: String)

        public func hash(into hasher: inout Hasher) {
            switch self {
            case .world(let transform): hasher.combine(transform)
            case .plane(let alignment, let classification, let minimumBounds):
                hasher.combine(alignment)
                hasher.combine(classification)
                hasher.combine(minimumBounds)
            case .image(let group, let name), .object(let group, let name):
                hasher.combine(group)
                hasher.combine(name)
            case .referenceImage(let source): hasher.combine(source)
            case .referenceObject(let source): hasher.combine(source)
            case .camera: hasher.combine(0)
            case .face: hasher.combine(1)
            case .body: hasher.combine(2)
            case .head: hasher.combine(3)
            case .hand(let chirality, let location):
                hasher.combine(chirality)
                hasher.combine(location)
            case .accessory(let source, let location):
                hasher.combine(source)
                hasher.combine(location)
            case .anchor(let identifier): hasher.combine(identifier)
            }
        }

        public struct Alignment: OptionSet, Hashable, Sendable {
            public let rawValue: UInt8
            public init(rawValue: UInt8) { self.rawValue = rawValue }
            public static let horizontal = Alignment(rawValue: 1 << 0)
            public static let vertical = Alignment(rawValue: 1 << 1)
            public static let any: Alignment = [.horizontal, .vertical]
        }

        public struct Classification: OptionSet, Hashable, Sendable {
            public let rawValue: UInt64
            public init(rawValue: UInt64) { self.rawValue = rawValue }
            public static let wall = Classification(rawValue: 1 << 0)
            public static let floor = Classification(rawValue: 1 << 1)
            public static let ceiling = Classification(rawValue: 1 << 2)
            public static let table = Classification(rawValue: 1 << 3)
            public static let seat = Classification(rawValue: 1 << 4)
            public static let any = Classification(rawValue: .max)
        }
    }

    public typealias Alignment = Target.Alignment
    public typealias Classification = Target.Classification

    /// An image to anchor to: one of an AR resource group, or a file and its real size in metres.
    public struct ImageAnchoringSource: Hashable, Sendable {
        enum Source: Hashable, Sendable {
            case group(String, name: String)
            case file(URL, size: SIMD2<Float>)
        }

        let source: Source

        public init(group: String, name: String) {
            source = .group(group, name: name)
        }

        public init(_ url: URL, physicalSize: SIMD2<Float>) {
            source = .file(url, size: physicalSize)
        }
    }

    /// A scanned object to anchor to: one of an AR resource group, or a file.
    public struct ObjectAnchoringSource: Hashable, Sendable {
        enum Source: Hashable, Sendable {
            case group(String, name: String)
            case file(URL)
            case data(Data)
            case resource(String, bundle: String)
        }

        let source: Source

        public init(group: String, name: String) {
            source = .group(group, name: name)
        }

        public init(_ url: URL) {
            source = .file(url)
        }

        public init(name: String, in bundle: Bundle = .main) {
            source = .resource(name, bundle: bundle.bundlePath)
        }

        public init(referenceObject data: Data) {
            source = .data(data)
        }
    }

    /// How often an anchor is brought up to what it's anchored to: kept, as nothing here moves.
    public struct TrackingMode: Hashable, Sendable {
        enum Kind { case once, continuous, predicted }
        let kind: Kind
        public static let once = TrackingMode(kind: .once)
        public static let continuous = TrackingMode(kind: .continuous)
        public static let predicted = TrackingMode(kind: .predicted)
    }

    /// Whether an anchor's bodies have a simulation of their own: kept, as a scene here has one for them all.
    public enum PhysicsSimulation: Hashable, Sendable {
        case isolated
        case none
    }

    public var target: Target

    public var trackingMode: TrackingMode

    public var physicsSimulation: PhysicsSimulation

    public init(_ target: Target) {
        self.init(target, trackingMode: .continuous)
    }

    public init(_ target: Target, trackingMode: TrackingMode) {
        self.init(target, trackingMode: trackingMode, physicsSimulation: .isolated)
    }

    public init(_ target: Target, trackingMode: TrackingMode, physicsSimulation: PhysicsSimulation = .isolated) {
        self.target = target
        self.trackingMode = trackingMode
        self.physicsSimulation = physicsSimulation
    }

    /// Whether there's what it takes to find the target. Without AR that's a place in the world, or the camera.
    var isAvailable: Bool {
        switch target {
        case .world, .camera: true
        default: false
        }
    }

    /// Where it holds its entities: the world transform, or the origin.
    var placement: Matrix4x4 {
        if case .world(let transform) = target { return transform }
        return .identity
    }
}

/// What becomes of anchors, as RealityKit's `AnchorStateEvents`. A scene here sends `DidAnchor` as an anchor joins it,
/// `WillUnanchor` as one leaves, and `DidFailToAnchor`, with `anchorNotSupported`, for one whose target needs AR.
public enum AnchorStateEvents {

    public struct DidAnchor: Event, EntityEvent {
        public enum Reason: Hashable, Sendable {
            case newAnchor
            case reanchor
        }

        public let entity: Entity
        public let reason: Reason
        public var eventEntity: Entity? { entity }
    }

    public struct WillUnanchor: Event, EntityEvent {
        public enum Reason: Hashable, Sendable {
            case anchorDisqualified
            case authorizationFailed
        }

        public let entity: Entity
        public let reason: Reason
        public var eventEntity: Entity? { entity }
    }

    public struct DidFailToAnchor: Event, EntityEvent {
        public enum Reason: Hashable, Sendable {
            case addAnchorFailed
            case anchorNotSupported
            case maximumLimitReached
            case unspecified
        }

        public let entity: Entity
        public let reason: Reason
        public var eventEntity: Entity? { entity }
    }
}
