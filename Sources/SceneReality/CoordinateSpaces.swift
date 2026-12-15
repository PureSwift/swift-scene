import SceneCore
#if canImport(Spatial)
public import Spatial
#endif
#if canImport(Metal)
public import Metal
#endif

/// A space places are given in, as RealityKit's `RealityCoordinateSpace`: the scene's, or an entity's own.
public protocol RealityCoordinateSpace {
    /// The space's axes and origin, in its scene's.
    @MainActor var _transformInScene: Matrix4x4 { get }

    /// The same, in a scene that the camera's space needs to know.
    @MainActor func _transform(in scene: Scene?) -> Matrix4x4
    @MainActor var _scene: Scene? { get }
}

public extension RealityCoordinateSpace {
    @MainActor func _transform(in scene: Scene?) -> Matrix4x4 { _transformInScene }
    @MainActor var _scene: Scene? { nil }

    /// What takes another space's places to this one's.
    @MainActor
    internal func matrix(from other: some RealityCoordinateSpace) -> Matrix4x4 {
        let scene = _scene ?? other._scene
        return (_transform(in: scene).inverse ?? .identity) * other._transform(in: scene)
    }
}

/// The scene's own space.
public struct SceneRealityCoordinateSpace: RealityCoordinateSpace, Hashable, Sendable {
    public init() {}
    public var _transformInScene: Matrix4x4 { .identity }
}

public extension RealityCoordinateSpace where Self == SceneRealityCoordinateSpace {
    static var scene: SceneRealityCoordinateSpace { SceneRealityCoordinateSpace() }
}

extension Entity: RealityCoordinateSpace {
    public var _transformInScene: Matrix4x4 { transformMatrix(relativeTo: nil) }
    public var _scene: Scene? { scene }
}

public extension RealityCoordinateSpace {

    /// A place or a transform of another space's, in this one.
    @MainActor
    func convert(_ point: SIMD3<Float>, from other: some RealityCoordinateSpace) -> SIMD3<Float> {
        matrix(from: other).transformPoint(point)
    }

    @MainActor
    func convert(_ transform: Transform, from other: some RealityCoordinateSpace) -> Transform {
        Transform(matrix: matrix(from: other) * transform.matrix)
    }
}

extension Entity {

    /// A space that isn't an entity's, as RealityKit's `CoordinateSpaceReference`.
    public enum CoordinateSpaceReference: Hashable, Sendable {
        case scene
        /// The room an immersive space is in: there's none here.
        case immersiveSpace
    }

    /// Its matrix in a space; nil without a scene, and in an immersive space.
    public func transformMatrix(relativeTo referenceSpace: CoordinateSpaceReference) -> Matrix4x4? {
        referenceSpace == .scene && scene != nil ? transformMatrix(relativeTo: nil) : nil
    }
}

#if canImport(Spatial)
/// Why a place can't be taken from one space to another.
private let unrelatedSpaces = RealityKitError.unsupported("The spaces aren't in one scene")

@available(macOS 26.0, iOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension ProjectiveTransform3DFloat {
    init(_ m: Matrix4x4) {
        self.init(simd_float4x4(m[0], m[1], m[2], m[3]))
    }
}

/// An entity's space, for Spatial to change places between: within its scene's.
@available(macOS 26.0, iOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension Entity: @MainActor CoordinateSpace3DFloat {

    public typealias AncestorCoordinateSpace = Scene

    public var ancestorSpace: Scene? { scene }

    public func ancestorFromSpaceTransformFloat() throws -> ProjectiveTransform3DFloat {
        guard scene != nil else { throw unrelatedSpaces }
        return ProjectiveTransform3DFloat(transformMatrix(relativeTo: nil))
    }

    /// What takes another entity's places to this one's.
    public func transform(from targetCoordinateSpace: Entity) throws -> ProjectiveTransform3D {
        guard scene === targetCoordinateSpace.scene || isRelated(to: targetCoordinateSpace) else { throw unrelatedSpaces }
        return ProjectiveTransform3D(ProjectiveTransform3DFloat(matrix(from: targetCoordinateSpace)))
    }

    private func isRelated(to other: Entity) -> Bool {
        func root(_ entity: Entity) -> Entity { entity.parent.map(root) ?? entity }
        return root(self) === root(other)
    }
}

/// A scene's space, which is in no other here.
@available(macOS 26.0, iOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension Scene: @MainActor CoordinateSpace3DFloat {

    public var ancestorSpace: (some CoordinateSpace3DFloat)? { Optional<WorldReferenceCoordinateSpace>.none }

    public func ancestorFromSpaceTransformFloat() throws -> ProjectiveTransform3DFloat { throw unrelatedSpaces }

    public func transform(from targetCoordinateSpace: Scene) throws -> ProjectiveTransform3D {
        guard targetCoordinateSpace === self else { throw unrelatedSpaces }
        return .identity
    }
}

public extension BoundingBox {
    init(_ rect3D: Rect3D) {
        self.init(min: SIMD3<Float>(rect3D.min.vector), max: SIMD3<Float>(rect3D.max.vector))
    }
}

public extension Rect3D {
    init(_ bounds: BoundingBox) {
        self.init(origin: Point3D(SIMD3<Double>(bounds.isEmpty ? .zero : bounds.min)), size: Size3D(SIMD3<Double>(bounds.extents)))
    }
}

public extension Transform {
    init(_ transform: AffineTransform3D) {
        let m = transform.matrix4x4
        func column(_ c: SIMD4<Double>) -> SIMD4<Float> { SIMD4<Float>(c) }
        self.init(matrix: Matrix4x4(column(m.columns.0), column(m.columns.1), column(m.columns.2), column(m.columns.3)))
    }
}

public extension AffineTransform3D {
    init(_ transform: Transform) {
        let m = transform.matrix
        func column(_ i: Int) -> SIMD4<Double> { SIMD4<Double>(m[i]) }
        self.init(truncating: simd_double4x4(column(0), column(1), column(2), column(3)))
    }
}
#endif

#if canImport(Metal)
/// A function of a Metal library with the constants it's compiled with, as RealityKit's `MaterialFunction`. Kept: the
/// backends draw GLSL.
public protocol MaterialFunction {
    var library: any MTLLibrary { get set }
    var name: String { get set }
    var constantValues: MTLFunctionConstantValues { get set }
}

public extension MTLCommandBuffer {
    /// Shows a drawable when the commands are done.
    func present(_ drawable: TextureResource.Drawable) {
        addCompletedHandler { _ in drawable.present() }
    }
}
#endif
