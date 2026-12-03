#if canImport(CBox3D)
import Foundation
import SceneCore
import SceneReality

/// A collision shape, as RealityKit's `ShapeResource`: a box, sphere, capsule, convex hull or static mesh, or several,
/// each placed in the shape's space. Capsules stand along y, their height including their caps.
public final class ShapeResource: Hashable, @unchecked Sendable {

    enum Geometry: Hashable, Sendable {
        case box(halfExtents: SIMD3<Float>)
        case sphere(radius: Float)
        case capsule(height: Float, radius: Float)
        case convex([SIMD3<Float>])
        case staticMesh(positions: [SIMD3<Float>], indices: [UInt32])
    }

    struct Part: Hashable, Sendable {
        var geometry: Geometry
        var rotation: Quaternion = .identity
        var translation: SIMD3<Float> = .zero

        /// Points whose hull holds the part, in the shape's space.
        var hullPoints: [SIMD3<Float>] {
            let local: [SIMD3<Float>]
            switch geometry {
            case .box(let h):
                local = (0..<8).map { SIMD3($0 & 1 == 0 ? -h.x : h.x, $0 & 2 == 0 ? -h.y : h.y, $0 & 4 == 0 ? -h.z : h.z) }
            case .sphere(let r):
                return [translation - SIMD3(repeating: r), translation + SIMD3(repeating: r)]
            case .capsule(let height, let r):
                let half = max(height / 2 - r, 0)
                let ends = [SIMD3<Float>(0, half, 0), SIMD3(0, -half, 0)].map { rotation.act($0) + translation }
                return ends.flatMap { [$0 - SIMD3(repeating: r), $0 + SIMD3(repeating: r)] }
            case .convex(let points): local = points
            case .staticMesh(let positions, _): local = positions
            }
            return local.map { rotation.act($0) + translation }
        }

        /// The part's own bounds, before it's placed.
        var localBounds: BoundingBox {
            switch geometry {
            case .box(let h): BoundingBox(min: -h, max: h)
            case .sphere(let r): BoundingBox(min: SIMD3(repeating: -r), max: SIMD3(repeating: r))
            case .capsule(let height, let r): BoundingBox(min: SIMD3(-r, -height / 2, -r), max: SIMD3(r, height / 2, r))
            case .convex(let points): BoundingBox(points: points)
            case .staticMesh(let positions, _): BoundingBox(points: positions)
            }
        }
    }

    let parts: [Part]

    init(parts: [Part]) {
        self.parts = parts
    }

    /// Its bounds in its own space.
    public var bounds: BoundingBox {
        BoundingBox(points: parts.flatMap(\.hullPoints))
    }

    public static func == (lhs: ShapeResource, rhs: ShapeResource) -> Bool { lhs === rhs }

    public func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }

    // MARK: Making shapes

    public static func generateBox(size: SIMD3<Float>) -> ShapeResource {
        ShapeResource(parts: [Part(geometry: .box(halfExtents: size / 2))])
    }

    public static func generateBox(width: Float, height: Float, depth: Float) -> ShapeResource {
        generateBox(size: SIMD3(width, height, depth))
    }

    public static func generateSphere(radius: Float) -> ShapeResource {
        ShapeResource(parts: [Part(geometry: .sphere(radius: radius))])
    }

    /// A capsule standing along y, `height` tall from cap to cap.
    public static func generateCapsule(height: Float, radius: Float) -> ShapeResource {
        ShapeResource(parts: [Part(geometry: .capsule(height: max(height, 2 * radius), radius: radius))])
    }

    /// The convex hull of points.
    public static func generateConvex(from points: [SIMD3<Float>]) -> ShapeResource {
        convex(points)
    }

    /// The convex hull of a mesh's positions.
    public static func generateConvex(from mesh: MeshResource) -> ShapeResource {
        convex(mesh.mesh.positions)
    }

    public static func generateConvex(from points: [SIMD3<Float>]) async throws -> ShapeResource {
        convex(points)
    }

    public static func generateConvex(from mesh: MeshResource) async throws -> ShapeResource {
        convex(mesh.mesh.positions)
    }

    private static func convex(_ points: [SIMD3<Float>]) -> ShapeResource {
        ShapeResource(parts: [Part(geometry: .convex(points))])
    }

    /// A mesh's triangles as they are, for entities that don't move.
    public static func generateStaticMesh(positions: [SIMD3<Float>], faceIndices: [UInt16]) async throws -> ShapeResource {
        guard !positions.isEmpty, faceIndices.count >= 3, faceIndices.allSatisfy({ Int($0) < positions.count }) else {
            throw ShapeResourceError.staticMeshGenerationFailed
        }
        let indices = faceIndices.prefix(faceIndices.count / 3 * 3).map(UInt32.init)
        return ShapeResource(parts: [Part(geometry: .staticMesh(positions: positions, indices: Array(indices)))])
    }

    @MainActor
    public static func generateStaticMesh(from mesh: MeshResource) async throws -> ShapeResource {
        let buffer = mesh.mesh
        var indices: [UInt32] = []
        for submesh in buffer.submeshes {
            for triangle in buffer.triangles(in: submesh) {
                indices += [UInt32(triangle.x), UInt32(triangle.y), UInt32(triangle.z)]
            }
        }
        guard !indices.isEmpty else { throw ShapeResourceError.staticMeshGenerationFailed }
        return ShapeResource(parts: [Part(geometry: .staticMesh(positions: buffer.positions, indices: indices))])
    }

    /// The shapes as one.
    public static func __makeShapeResource(_ shapes: [ShapeResource]) -> ShapeResource {
        ShapeResource(parts: shapes.flatMap(\.parts))
    }

    // MARK: Placing shapes

    /// The shape turned, then moved.
    public func offsetBy(rotation: Quaternion = .identity, translation: SIMD3<Float> = .zero) -> ShapeResource {
        ShapeResource(parts: parts.map { part in
            var placed = part
            placed.rotation = (rotation * part.rotation).normalized
            placed.translation = rotation.act(part.translation) + translation
            return placed
        })
    }

    public func offsetBy(rotation: Quaternion) -> ShapeResource {
        offsetBy(rotation: rotation, translation: .zero)
    }

    public func offsetBy(translation: SIMD3<Float>) -> ShapeResource {
        offsetBy(rotation: .identity, translation: translation)
    }

    /// The shape at a scale: what an entity's scale makes of it.
    func scaled(by scale: SIMD3<Float>) -> ShapeResource {
        guard scale != SIMD3(repeating: 1) else { return self }
        let uniform = max(abs(scale.x), abs(scale.y), abs(scale.z))
        return ShapeResource(parts: parts.map { part in
            var scaled = part
            scaled.translation = part.translation * scale
            // Turned parts take the scale along the shape's axes, as near as a box, sphere or capsule can.
            let axes = part.rotation.inverse.act(scale)
            let along = SIMD3(abs(axes.x), abs(axes.y), abs(axes.z))
            switch part.geometry {
            case .box(let h): scaled.geometry = .box(halfExtents: h * along)
            case .sphere(let r): scaled.geometry = .sphere(radius: r * uniform)
            case .capsule(let height, let r):
                scaled.geometry = .capsule(height: height * along.y, radius: r * max(along.x, along.z))
            case .convex(let points): scaled.geometry = .convex(points.map { $0 * along })
            case .staticMesh(let positions, let indices):
                scaled.geometry = .staticMesh(positions: positions.map { $0 * along }, indices: indices)
            }
            return scaled
        })
    }
}

/// Why a shape couldn't be made, as RealityKit's `ShapeResourceError`.
public enum ShapeResourceError: LocalizedError {
    case staticMeshGenerationFailed
    case convexPolyhedronGenerationFailed

    public var errorDescription: String? {
        switch self {
        case .staticMeshGenerationFailed: "The static mesh couldn't be made."
        case .convexPolyhedronGenerationFailed: "The convex polyhedron couldn't be made."
        }
    }
}

/// How a body's surfaces slide and bounce, as RealityKit's `PhysicsMaterialResource`.
public final class PhysicsMaterialResource: @unchecked Sendable {

    let staticFriction: Float
    let dynamicFriction: Float
    let restitution: Float

    init(staticFriction: Float, dynamicFriction: Float, restitution: Float) {
        self.staticFriction = staticFriction
        self.dynamicFriction = dynamicFriction
        self.restitution = restitution
    }

    public static let `default` = PhysicsMaterialResource(staticFriction: 0.8, dynamicFriction: 0.8, restitution: 0.8)

    public static func generate(friction: Float = 0.8, restitution: Float = 0.8) -> PhysicsMaterialResource {
        PhysicsMaterialResource(staticFriction: friction, dynamicFriction: friction, restitution: restitution)
    }

    /// A material with separate frictions; Box3D has one, so bodies slide with the dynamic friction.
    public static func generate(staticFriction: Float, dynamicFriction: Float, restitution: Float) -> PhysicsMaterialResource {
        PhysicsMaterialResource(staticFriction: staticFriction, dynamicFriction: dynamicFriction, restitution: restitution)
    }

    public var __staticFriction: Float { staticFriction }
    public var __dynamicFriction: Float { dynamicFriction }
    public var __restitution: Float { restitution }
}

/// A body's mass, its rotational inertia about its principal axes, and its centre of mass, as RealityKit's
/// `PhysicsMassProperties`.
public struct PhysicsMassProperties: Equatable, Sendable {

    public static let `default` = PhysicsMassProperties()

    public var mass: Float
    public var inertia: SIMD3<Float>
    public var centerOfMass: (position: SIMD3<Float>, orientation: Quaternion)

    public init() {
        self.init(mass: 1)
    }

    public init(mass: Float, inertia: SIMD3<Float> = SIMD3<Float>(0.1, 0.1, 0.1),
                centerOfMass: (position: SIMD3<Float>, orientation: Quaternion) = (.zero, .identity)) {
        self.mass = mass
        self.inertia = inertia
        self.centerOfMass = centerOfMass
    }

    /// A shape's mass at a density. As RealityKit does, spheres weigh as spheres and other shapes as their bounding
    /// boxes.
    public init(shape: ShapeResource, density: Float) {
        self.init(shape: shape, mass: Self.volume(of: shape) * density)
    }

    /// A shape's inertia and centre at a mass.
    public init(shape: ShapeResource, mass: Float) {
        let volumes = shape.parts.map(Self.volume(of:))
        let total = volumes.reduce(0, +)
        var center = SIMD3<Float>.zero
        for (part, volume) in zip(shape.parts, volumes) where total > 0 {
            center += (part.translation + part.rotation.act(part.localBounds.center)) * (volume / total)
        }
        var inertia = SIMD3<Float>.zero
        for (part, volume) in zip(shape.parts, volumes) {
            let share = total > 0 ? mass * volume / total : mass / Float(shape.parts.count)
            let own: SIMD3<Float>
            if case .sphere(let r) = part.geometry {
                own = SIMD3(repeating: 0.4 * share * r * r)
            } else {
                let size = part.localBounds.extents
                own = SIMD3(size.y * size.y + size.z * size.z, size.x * size.x + size.z * size.z,
                            size.x * size.x + size.y * size.y) * (share / 12)
            }
            // About the shape's axes, and moved to the centre, keeping to the diagonal.
            let turned = SIMD3(part.rotation.act(SIMD3(own.x, 0, 0)).length,
                               part.rotation.act(SIMD3(0, own.y, 0)).length,
                               part.rotation.act(SIMD3(0, 0, own.z)).length)
            let offset = part.translation + part.rotation.act(part.localBounds.center) - center
            inertia += turned + share * SIMD3(offset.y * offset.y + offset.z * offset.z,
                                              offset.x * offset.x + offset.z * offset.z,
                                              offset.x * offset.x + offset.y * offset.y)
        }
        self.init(mass: mass, inertia: inertia, centerOfMass: (center, .identity))
    }

    static func volume(of shape: ShapeResource) -> Float {
        shape.parts.map(volume(of:)).reduce(0, +)
    }

    static func volume(of part: ShapeResource.Part) -> Float {
        if case .sphere(let r) = part.geometry { return 4 / 3 * .pi * r * r * r }
        let size = part.localBounds.extents
        return size.x * size.y * size.z
    }

    public static func == (lhs: PhysicsMassProperties, rhs: PhysicsMassProperties) -> Bool {
        lhs.mass == rhs.mass && lhs.inertia == rhs.inertia && lhs.centerOfMass.position == rhs.centerOfMass.position
            && lhs.centerOfMass.orientation == rhs.centerOfMass.orientation
    }
}
#endif
