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
public struct OpacityComponent: Component {

    public var opacity: Float

    public init(opacity: Float = 1) {
        self.opacity = opacity
    }
}

// MARK: - Lights

/// The ratio of a light's physical intensity to swift-scene's: RealityKit's default directional light (2145.7 lux), and
/// its default point light at a metre (26963.76 lumens, 2145.7 candela), light as a SceneKit light of 1000 does.
let realityLightUnit: Float = 2145.7078

/// Light from far away in one direction, its entity's -z, as RealityKit's `DirectionalLightComponent`.
public struct DirectionalLightComponent: Component {

    /// sRGB, as RealityKit's.
    public var color: Material.Color

    /// In lux.
    public var intensity: Float

    /// Kept, not drawn: swift-scene's lights don't cast shadows yet.
    public var isRealWorldProxy: Bool = false

    public init(color: Material.Color = .white, intensity: Float = 2145.7078, isRealWorldProxy: Bool = false) {
        self.color = color
        self.intensity = intensity
        self.isRealWorldProxy = isRealWorldProxy
    }

    var descriptor: LightDescriptor {
        LightDescriptor(kind: .directional, color: color.linearRGBA.xyz, intensity: 1000 * intensity / realityLightUnit)
    }
}

/// Light from a point in every direction, as RealityKit's `PointLightComponent`.
public struct PointLightComponent: Component {

    public var color: Material.Color

    /// In lumens.
    public var intensity: Float

    /// Where the light ends, in metres.
    public var attenuationRadius: Float

    public init(color: Material.Color = .white, intensity: Float = 26963.76, attenuationRadius: Float = 10) {
        self.color = color
        self.intensity = intensity
        self.attenuationRadius = attenuationRadius
    }

    var descriptor: LightDescriptor {
        LightDescriptor(kind: .omni, color: color.linearRGBA.xyz, intensity: 1000 * candela(intensity),
                        attenuationEndDistance: attenuationRadius, falloffModel: .inverseSquare)
    }
}

/// Light from a point in a cone about its entity's -z, as RealityKit's `SpotLightComponent`.
public struct SpotLightComponent: Component {

    public var color: Material.Color

    /// In lumens.
    public var intensity: Float

    /// The cone's angle about its axis where the light is full, in degrees.
    public var innerAngleInDegrees: Float

    /// Its angle where the light ends.
    public var outerAngleInDegrees: Float

    public var attenuationRadius: Float

    public init(color: Material.Color = .white, intensity: Float = 6740.94, innerAngleInDegrees: Float = 45,
                outerAngleInDegrees: Float = 60, attenuationRadius: Float = 10) {
        self.color = color
        self.intensity = intensity
        self.innerAngleInDegrees = innerAngleInDegrees
        self.outerAngleInDegrees = outerAngleInDegrees
        self.attenuationRadius = attenuationRadius
    }

    var descriptor: LightDescriptor {
        LightDescriptor(kind: .spot, color: color.linearRGBA.xyz, intensity: 1000 * candela(intensity),
                        attenuationEndDistance: attenuationRadius, spotInnerAngle: 2 * innerAngleInDegrees,
                        spotOuterAngle: 2 * outerAngleInDegrees, falloffModel: .inverseSquare)
    }
}

/// Lumens spread over a sphere, in candela, over swift-scene's light unit.
private func candela(_ lumens: Float) -> Float {
    lumens / (4 * .pi) / realityLightUnit
}

// MARK: - Cameras

/// A perspective lens looking down its entity's -z, as RealityKit's `PerspectiveCameraComponent`.
public struct PerspectiveCameraComponent: Component {

    /// In metres.
    public var near: Float

    public var far: Float

    /// The vertical field of view.
    public var fieldOfViewInDegrees: Float

    public init(near: Float = 0.01, far: Float = .infinity, fieldOfViewInDegrees: Float = 60) {
        self.near = near
        self.far = far
        self.fieldOfViewInDegrees = fieldOfViewInDegrees
    }

    var descriptor: CameraDescriptor {
        // RealityKit's far plane is infinite by default; the backends' projection needs one, so it's drawn far away.
        CameraDescriptor(fieldOfView: fieldOfViewInDegrees, zNear: near, zFar: far.isFinite ? far : 10_000)
    }
}

// MARK: - Anchoring

/// What an anchor holds its entities to, as RealityKit's `AnchoringComponent`. Without AR, only `.world` places
/// anything: other targets are kept and hold their entities at the origin.
public struct AnchoringComponent: Component {

    public enum Target: Hashable, Sendable {
        /// A place in the scene.
        case world(transform: Matrix4x4)
        /// A horizontal or vertical surface: kept, held at the origin.
        case plane(Alignment, classification: Classification, minimumBounds: SIMD2<Float>)
        /// An image of a group in an AR resource group: kept, held at the origin.
        case image(group: String, name: String)
        /// The viewer's head or camera: kept, held at the origin.
        case camera
        /// Kept, held at the origin.
        case face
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

    public var target: Target

    public init(_ target: Target) {
        self.target = target
    }

    /// Where it holds its entities: the world transform, or the origin.
    var placement: Matrix4x4 {
        if case .world(let transform) = target { return transform }
        return .identity
    }
}
