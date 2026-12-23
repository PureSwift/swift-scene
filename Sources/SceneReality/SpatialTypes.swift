import Foundation
import SceneCore
#if canImport(MultipeerConnectivity)
import MultipeerConnectivity
#endif
#if canImport(Spatial)
public import Spatial
#endif

/// How a pointer moves a `RealityView`'s camera, as RealityKit's `CameraControls`.
public struct CameraControls: Hashable, Sendable {

    @_spi(SceneRealityEngine)
    public enum Mode: Hashable, Sendable {
        case none
        case tilt
        case pan
        case orbit
        case dolly
    }

    @_spi(SceneRealityEngine) public let mode: Mode

    /// It doesn't.
    public static var none: CameraControls { CameraControls(mode: .none) }
    /// Dragging turns it where it is.
    public static var tilt: CameraControls { CameraControls(mode: .tilt) }
    /// Dragging moves it up, down and to the sides.
    public static var pan: CameraControls { CameraControls(mode: .pan) }
    /// Dragging moves it around what it looks at.
    public static var orbit: CameraControls { CameraControls(mode: .orbit) }
    /// Dragging moves it toward what it looks at, and back.
    public static var dolly: CameraControls { CameraControls(mode: .dolly) }
}

#if canImport(Spatial)
extension Transform {

    /// The scale, rotation and translation of Spatial's transform.
    public init(projectiveTransform: ProjectiveTransform3D) {
        let m = projectiveTransform.matrix.columns
        self.init(matrix: simd_float4x4(columns: (SIMD4(m.0), SIMD4(m.1), SIMD4(m.2), SIMD4(m.3))))
    }
}

@available(macOS 26.0, iOS 26.0, tvOS 26.0, visionOS 26.0, *)
extension Transform: ProjectiveTransformable3DFloat {

    /// The scale, rotation and translation of Spatial's transform.
    public init(projectiveTransform: ProjectiveTransform3DFloat) {
        self.init(matrix: projectiveTransform.matrix)
    }

    /// It, then another transform.
    public func applying(_ transform: ProjectiveTransform3DFloat) -> Transform {
        Transform(matrix: transform.matrix * matrix)
    }
}
#endif

/// A box that's turned, as RealityKit's `OrientedBoundingBox`: bounds in a space of their own, and that space's turn.
public struct OrientedBoundingBox: Hashable, Sendable {
    public var orientation: Quaternion
    public var boundingBox: BoundingBox

    public init(orientation: Quaternion = .identity, boundingBox: BoundingBox = BoundingBox.empty) {
        self.orientation = orientation
        self.boundingBox = boundingBox
    }
}

/// The space of what a scene's seen through, as RealityKit's `CameraRealityCoordinateSpace`: looking along its -z.
public struct CameraRealityCoordinateSpace: RealityCoordinateSpace, Hashable, Sendable {
    public init() {}

    /// The default camera's, where no scene's given to have another.
    public var _transformInScene: Matrix4x4 { RealityFrameEncoder.defaultCameraPlacement.matrix }

    public func _transform(in scene: Scene?) -> Matrix4x4 {
        guard let scene else { return _transformInScene }
        return RealityFrameEncoder(scene: scene, environment: ARView.Environment(), time: 0).cameraPlacement.matrix
    }
}

public extension RealityCoordinateSpace where Self == CameraRealityCoordinateSpace {
    static var camera: CameraRealityCoordinateSpace { CameraRealityCoordinateSpace() }
}

/// Whether apps can share a scene, as RealityKit's `NetworkCompatibilityToken`: those of one version of swift-scene can.
public final class NetworkCompatibilityToken: Codable, Sendable {

    public enum Compatibility: Hashable, Sendable {
        case compatible
        case sessionProtocolVersionMismatch
    }

    /// This app's.
    public static let local = NetworkCompatibilityToken(version: 1)

    let version: Int

    init(version: Int) {
        self.version = version
    }

    public func compatibilityWith(_ otherToken: NetworkCompatibilityToken) -> Compatibility {
        version == otherToken.version ? .compatible : .sessionProtocolVersionMismatch
    }
}

#if canImport(MultipeerConnectivity)
/// Shares a scene between devices, as RealityKit's `MultipeerConnectivityService`. It isn't supported here, so making
/// one throws; an app can give a scene a `SynchronizationService` of its own.
public class MultipeerConnectivityService: SynchronizationService {

    public let session: MCSession

    public init(session: MCSession) throws {
        self.session = session
        throw RealityKitError.unsupported("Scenes aren't shared over MultipeerConnectivity here")
    }

    public func entity(for identifier: Identifier) -> Entity? { nil }
    public func giveOwnership(of entity: Entity, toPeer peer: any SynchronizationPeerID) -> Bool { false }
    public func owner(of entity: Entity) -> (any SynchronizationPeerID)? { nil }
    public func setHandshake(count: UInt32, timeoutMs: UInt32) {}
    public func startSync() {}
    public func stopSync() {}
}
#endif

public extension PointLightComponent {
    /// Has a light fall on the surroundings, as RealityKit's: kept, as there's only the scene to light.
    struct SurroundingsLight: Component, Equatable {
        public init() {}
    }
}

public extension SpotLightComponent {
    /// Has a light fall on the surroundings, as RealityKit's: kept, as there's only the scene to light.
    struct SurroundingsLight: Component, Equatable {
        public init() {}
    }
}
