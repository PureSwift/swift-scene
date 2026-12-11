import Physics3D
import SceneCore

/// How a surface slides, bounces and weighs.
public struct PhysicsMaterial: Hashable, Sendable {
    /// Coulomb friction, usually 0 to 1.
    public var friction: Float
    /// Bounciness: 0 for none, 1 for a perfect bounce.
    public var restitution: Float
    /// Mass per cubic unit, for a dynamic body's mass.
    public var density: Float
    public var rollingResistance: Float

    public init(friction: Float = 0.6, restitution: Float = 0, density: Float = 1, rollingResistance: Float = 0) {
        self.friction = friction
        self.restitution = restitution
        self.density = density
        self.rollingResistance = rollingResistance
    }
}

/// One of a body's collision shapes, in the body's space.
public final class PhysicsShape {

    /// What a shape is.
    public enum Geometry: Hashable, Sendable {
        case sphere(radius: Float, center: SIMD3<Float> = .zero)
        /// A cylinder with round ends between two points.
        case capsule(SIMD3<Float>, SIMD3<Float>, radius: Float)
        case box(halfExtents: SIMD3<Float>, center: SIMD3<Float> = .zero, orientation: Quaternion = .identity)
        /// The smallest convex shape around the points.
        case convexHull([SIMD3<Float>])
        /// A mesh's triangles, as they are: for static bodies.
        case triangleMesh(MeshBuffer)
    }

    public let geometry: Geometry

    /// Its body; nil once removed, or once the body is. The body clears it then, so it's never left dangling: a
    /// strong reference would keep the body alive in a cycle, and Embedded Swift has no weak ones.
    public private(set) unowned(unsafe) var body: PhysicsBody?

    private(set) var id: b3ShapeId

    /// Mesh data Box3D references rather than copies, kept while the shape is.
    private let meshData: MeshData?

    init?(body: PhysicsBody, geometry: Geometry, material: PhysicsMaterial) {
        var def = b3DefaultShapeDef()
        def.density = material.density
        def.baseMaterial.friction = material.friction
        def.baseMaterial.restitution = material.restitution
        def.baseMaterial.rollingResistance = material.rollingResistance
        def.enableContactEvents = true
        let bodyId = body.id
        var meshData: MeshData?
        let id: b3ShapeId
        switch geometry {
        case let .sphere(radius, center):
            id = b3CreateSphereShape(bodyId, def, b3Sphere(center: b3Vec3(center), radius: radius))
        case let .capsule(a, b, radius):
            id = b3CreateCapsuleShape(bodyId, def, b3Capsule(center1: b3Vec3(a), center2: b3Vec3(b), radius: radius))
        case let .box(halfExtents, center, orientation):
            // Box3D copies a hull into its world, so one on the stack will do.
            var hull = b3MakeTransformedBoxHull(halfExtents.x, halfExtents.y, halfExtents.z,
                                                b3Transform(p: b3Vec3(center), q: b3Quat(orientation)))
            id = withUnsafePointer(to: &hull.base) { b3CreateHullShape(bodyId, def, $0) }
        case let .convexHull(points):
            let vertices = points.map(b3Vec3.init)
            guard !vertices.isEmpty,
                  let hull = vertices.withUnsafeBufferPointer({ b3CreateHull($0.baseAddress!, Int32($0.count), Int32(min(points.count, 255))) })
            else {
                return nil
            }
            defer { b3DestroyHull(hull) }
            id = b3CreateHullShape(bodyId, def, hull)
        case let .triangleMesh(mesh):
            guard let data = MeshData(mesh) else { return nil }
            meshData = data
            id = b3CreateMeshShape(bodyId, def, data.pointer, b3Vec3(x: 1, y: 1, z: 1))
        }
        guard b3Shape_IsValid(id) else { return nil }
        self.id = id
        self.geometry = geometry
        self.body = body
        self.meshData = meshData
    }

    func destroy() {
        if b3Shape_IsValid(id) { b3DestroyShape(id, true) }
        detach()
    }

    /// Forgets its body, which Box3D has destroyed the shape with, or is about to.
    func detach() {
        id = b3_nullShapeId
        body = nil
    }

    public var friction: Float {
        get { b3Shape_IsValid(id) ? b3Shape_GetFriction(id) : 0 }
        set { if b3Shape_IsValid(id) { b3Shape_SetFriction(id, newValue) } }
    }

    public var restitution: Float {
        get { b3Shape_IsValid(id) ? b3Shape_GetRestitution(id) : 0 }
        set { if b3Shape_IsValid(id) { b3Shape_SetRestitution(id, newValue) } }
    }

    public var density: Float {
        get { b3Shape_IsValid(id) ? b3Shape_GetDensity(id) : 0 }
        set { if b3Shape_IsValid(id) { b3Shape_SetDensity(id, newValue, true) } }
    }

    /// Which shapes it collides with.
    public var collisionFilter: PhysicsCollisionFilter {
        get {
            guard b3Shape_IsValid(id) else { return PhysicsCollisionFilter() }
            let filter = b3Shape_GetFilter(id)
            return PhysicsCollisionFilter(categoryBits: filter.categoryBits, maskBits: filter.maskBits, group: Int(filter.groupIndex))
        }
        set {
            guard b3Shape_IsValid(id) else { return }
            var filter = b3DefaultFilter()
            filter.categoryBits = newValue.categoryBits
            filter.maskBits = newValue.maskBits
            filter.groupIndex = Int32(clamping: newValue.group)
            b3Shape_SetFilter(id, filter, true)
        }
    }
}

/// Which shapes collide: two do when each one's category is in the other's mask, unless they share a group.
public struct PhysicsCollisionFilter: Hashable, Sendable {

    /// The categories the shape is in: usually one bit.
    public var categoryBits: UInt64

    /// The categories of shape it collides with.
    public var maskBits: UInt64

    /// Shapes in the same negative group never collide; in the same positive group, always. 0 is no group.
    public var group: Int

    public init(categoryBits: UInt64 = 1, maskBits: UInt64 = .max, group: Int = 0) {
        self.categoryBits = categoryBits
        self.maskBits = maskBits
        self.group = group
    }
}

/// A triangle mesh in Box3D's form, freed with the last shape that holds it.
final class MeshData {

    let pointer: UnsafeMutablePointer<b3MeshData>

    init?(_ mesh: MeshBuffer) {
        let positions = mesh.positions.map(b3Vec3.init)
        var indices: [Int32] = []
        for submesh in mesh.submeshes {
            for t in mesh.triangles(in: submesh) { indices += [Int32(t.x), Int32(t.y), Int32(t.z)] }
        }
        guard !positions.isEmpty, !indices.isEmpty else { return nil }
        // Box3D copies what it needs out of the definition.
        let triangleCount = indices.count / 3
        let made: UnsafeMutablePointer<b3MeshData>? = positions.withUnsafeBufferPointer { points in
            indices.withUnsafeBufferPointer { triangles in
                var def = b3MeshDef()
                def.vertices = points.baseAddress
                def.vertexCount = Int32(points.count)
                def.indices = triangles.baseAddress
                def.triangleCount = Int32(triangleCount)
                return b3CreateMesh(def, nil, 0)
            }
        }
        guard let made else { return nil }
        pointer = made
    }

    deinit {
        b3DestroyMesh(pointer)
    }
}
