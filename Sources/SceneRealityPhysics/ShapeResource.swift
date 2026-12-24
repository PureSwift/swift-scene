import Foundation
import SceneCore
import SceneReality
#if canImport(ARKit) && (os(iOS) || os(visionOS))
public import ARKit
#endif

/// A collision shape, as RealityKit's `ShapeResource`: a box, sphere, capsule, convex hull or static mesh, or several,
/// each placed in the shape's space. Capsules stand along y, their height including their caps.
public final class ShapeResource: Resource, Hashable, @unchecked Sendable {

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

    /// The kind of its first part, for tests.
    package var kind: String {
        switch parts.first?.geometry {
        case .box: "box"
        case .sphere: "sphere"
        case .capsule: "capsule"
        case .convex: "convex"
        case .staticMesh: "staticMesh"
        case nil: "none"
        }
    }

    /// The points of its parts, for tests.
    package var corners: [SIMD3<Float>] { parts.flatMap(\.hullPoints) }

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

    /// Triangles read from elsewhere, however many corners they have.
    package static func staticMesh(positions: [SIMD3<Float>], indices: [UInt32]) -> ShapeResource {
        ShapeResource(parts: [Part(geometry: .staticMesh(positions: positions, indices: indices))])
    }

    @MainActor
    public static func generateStaticMesh(from mesh: MeshResource) async throws -> ShapeResource { try staticMesh(of: mesh) }

    /// `generateStaticMesh(from:)`, at once.
    @_spi(SceneRealityEngine) @MainActor
    public static func staticMesh(of mesh: MeshResource) throws -> ShapeResource {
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
        return ShapeResource(parts: parts.map { $0.scaled(by: scale) })
    }
}

extension ShapeResource.Part {

    /// The part at a scale along the shape's axes. Hulls, meshes and boxes scale exactly, a box becoming a hull when
    /// it's turned from the scale's axes. A sphere scaled unevenly becomes a hull of points on its surface, and a
    /// capsule a hull too, unless it's scaled alike across its axis: then its caps keep their round.
    func scaled(by scale: SIMD3<Float>) -> Self {
        var scaled = self
        scaled.translation = translation * scale
        // A point in the part's space, scaled in the shape's space and brought back.
        let inverse = rotation.inverse
        func map(_ point: SIMD3<Float>) -> SIMD3<Float> { inverse.act(rotation.act(point) * scale) }
        let along = alignedScale(scale)
        let size = Self.magnitude(scale)
        switch geometry {
        case .box(let h):
            if let along {
                scaled.geometry = .box(halfExtents: h * along)
            } else {
                let corners = (0..<8).map {
                    SIMD3($0 & 1 == 0 ? -h.x : h.x, $0 & 2 == 0 ? -h.y : h.y, $0 & 4 == 0 ? -h.z : h.z)
                }
                scaled.geometry = .convex(corners.map(map))
            }
        case .sphere(let r):
            if size.x == size.y, size.y == size.z {
                scaled.geometry = .sphere(radius: r * size.x)
            } else {
                scaled.geometry = .convex(Self.roundPoints(radius: r, half: 0).map(map))
            }
        case .capsule(let height, let r):
            let half = max(height / 2 - r, 0)
            if let along, along.x == along.z {
                let radius = r * along.x
                scaled.geometry = .capsule(height: 2 * (half * along.y + radius), radius: radius)
            } else {
                scaled.geometry = .convex(Self.roundPoints(radius: r, half: half).map(map))
            }
        case .convex(let points):
            scaled.geometry = .convex(points.map(map))
        case .staticMesh(let positions, var indices):
            // A mirroring scale turns the triangles inside out: wind them back.
            if scale.x * scale.y * scale.z < 0 {
                for i in stride(from: 0, to: indices.count - 2, by: 3) { indices.swapAt(i + 1, i + 2) }
            }
            scaled.geometry = .staticMesh(positions: positions.map(map), indices: indices)
        }
        return scaled
    }

    /// The scale along the part's own axes, if it's turned only by quarter turns from the shape's.
    private func alignedScale(_ scale: SIMD3<Float>) -> SIMD3<Float>? {
        let inverse = rotation.inverse
        var along = SIMD3<Float>.zero
        for axis in 0..<3 {
            var unit = SIMD3<Float>.zero
            unit[axis] = 1
            let magnitude = Self.magnitude(inverse.act(unit))
            guard let index = (0..<3).first(where: { magnitude[$0] > 0.9999 }) else { return nil }
            along[index] = Swift.abs(scale[axis])
        }
        return along
    }

    private static func magnitude(_ v: SIMD3<Float>) -> SIMD3<Float> {
        SIMD3(Swift.abs(v.x), Swift.abs(v.y), Swift.abs(v.z))
    }

    /// Points on a sphere, or on a capsule standing along y whose caps' centres are `half` from its middle: rings of
    /// 8 about y, and the poles. Box3D's hulls have at most 128 edges, so a hull of these has at most 120.
    static func roundPoints(radius: Float, half: Float) -> [SIMD3<Float>] {
        let segments = 8
        // Polar angles from the top: a sphere's five rings, or each cap's two, its equator included.
        let rings: [(angle: Float, offset: Float)] = half > 0
            ? [1, 2].map { (Float($0) * .pi / 4, half) } + [2, 3].map { (Float($0) * .pi / 4, -half) }
            : (1...5).map { (Float($0) * .pi / 6, 0) }
        var points = [SIMD3<Float>(0, radius + half, 0), SIMD3(0, -radius - half, 0)]
        for ring in rings {
            let y = cos(ring.angle) * radius + ring.offset
            let across = sin(ring.angle) * radius
            for segment in 0..<segments {
                let turn = Float(segment) * 2 * .pi / Float(segments)
                points.append(SIMD3(cos(turn) * across, y, sin(turn) * across))
            }
        }
        return points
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
public final class PhysicsMaterialResource: Resource, @unchecked Sendable {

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

    /// A material that holds bodies still with one friction, and slows them as they slide with another.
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

#if canImport(ARKit) && (os(iOS) || os(visionOS))
public extension ShapeResource {

    #if os(iOS)
    /// Throws that there's no hardware for it: no surroundings are scanned here.
    nonisolated static func generateStaticMesh(from meshAnchor: ARMeshAnchor) async throws -> ShapeResource {
        throw RealityKitError.unsupported("The hardware isn't available")
    }
    #else
    /// Throws that there's no hardware for it: no surroundings are scanned here.
    nonisolated static func generateStaticMesh(from meshAnchor: MeshAnchor) async throws -> ShapeResource {
        throw RealityKitError.unsupported("The hardware isn't available")
    }
    #endif
}
#endif
