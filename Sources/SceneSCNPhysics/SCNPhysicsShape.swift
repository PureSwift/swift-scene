#if canImport(CBox3D)
import Foundation
import SceneCore
import SceneGraph
import SceneSCN
import ScenePhysics

/// A body's collision shape, as SceneKit's `SCNPhysicsShape`: from a geometry, a node's geometries, or other shapes.
///
/// Spheres, boxes and capsules collide as themselves, whatever the shape type; a floor as a box whose top is the
/// floor, and an infinite floor as one a kilometre across. Other geometries become their bounding box, their convex
/// hull, or their triangles, as `SCNPhysicsShape.Option.type` says. Triangles collide only on static bodies, as in
/// Box3D: a dynamic or kinematic body uses their convex hull instead.
public final class SCNPhysicsShape: NSObject, NSCopying {

    /// How a geometry becomes a shape, as SceneKit's.
    public struct ShapeType: RawRepresentable, Hashable, Sendable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }

        public static let boundingBox = ShapeType(rawValue: "boundingBox")
        public static let convexHull = ShapeType(rawValue: "convexHull")
        public static let concavePolyhedron = ShapeType(rawValue: "concavePolyhedron")
    }

    /// An option for making a shape, as SceneKit's.
    public struct Option: RawRepresentable, Hashable, Sendable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }

        /// A `ShapeType`, or its raw value: `convexHull` by default.
        public static let type = Option(rawValue: "SCNPhysicsShapeTypeKey")
        /// An `SCNVector3` or `SIMD3<Float>` the geometry is scaled by.
        public static let scale = Option(rawValue: "SCNPhysicsShapeScaleKey")
        /// Kept for SceneKit's code: a node's geometries always stay apart, one Box3D shape each.
        public static let keepAsCompound = Option(rawValue: "SCNPhysicsShapeKeepAsCompoundKey")
        /// Kept for SceneKit's code: Box3D's hulls have no margin to set.
        public static let collisionMargin = Option(rawValue: "SCNPhysicsShapeCollisionMarginKey")
    }

    /// A part: what it is, before the body's own type decides how triangles collide.
    enum Part {
        case shape(PhysicsShape.Geometry)
        /// Triangles, for a static body; their points, as a hull, for any other.
        case triangles(MeshBuffer, hull: [SIMD3<Float>])
    }

    /// The parts, in the body's space.
    let parts: [Part]

    /// What the shape was made from: an `SCNGeometry`, an `SCNNode`, or an array of shapes.
    public let sourceObject: Any

    public let options: [Option: Any]?

    /// A compound's shapes' transforms, as `SCNMatrix4`s.
    public let transforms: [Any]?

    private init(parts: [Part], sourceObject: Any, options: [Option: Any]?, transforms: [Any]?) {
        self.parts = parts
        self.sourceObject = sourceObject
        self.options = options
        self.transforms = transforms
        super.init()
    }

    public func copy(with zone: NSZone? = nil) -> Any {
        SCNPhysicsShape(parts: parts, sourceObject: sourceObject, options: options, transforms: transforms)
    }

    /// A shape from a geometry.
    public convenience init(geometry: SCNGeometry, options: [Option: Any]? = nil) {
        let parts = Self.parts(of: geometry, type: Self.type(in: options), scale: Self.scale(in: options), placement: .identity)
        self.init(parts: parts, sourceObject: geometry, options: options, transforms: nil)
    }

    /// A shape from a node's geometry and those of the nodes below it, placed as they are relative to the node.
    public convenience init(node: SCNNode, options: [Option: Any]? = nil) {
        let type = Self.type(in: options), scale = Self.scale(in: options)
        var parts: [Part] = []
        let root = node.sceneGraphNode.worldTransform.inverse ?? .identity
        node.enumerateHierarchy { child, _ in
            guard let geometry = child.geometry else { return }
            // The child's place in the node, with the node's own scale left to the shape's option.
            let placed = child === node ? Matrix4x4.identity : root * child.sceneGraphNode.worldTransform
            parts += Self.parts(of: geometry, type: type, scale: scale, placement: placed)
        }
        self.init(parts: parts, sourceObject: node, options: options, transforms: nil)
    }

    /// A shape of other shapes, each placed by its transform, an `SCNMatrix4`.
    public convenience init(shapes: [SCNPhysicsShape], transforms: [Any]?) {
        var parts: [Part] = []
        for (index, shape) in shapes.enumerated() {
            let transform = transforms.flatMap { index < $0.count ? Self.matrix($0[index]) : nil } ?? .identity
            parts += shape.parts.map { Self.transform($0, by: transform) }
        }
        self.init(parts: parts, sourceObject: shapes, options: nil, transforms: transforms)
    }

    // MARK: Making parts

    private static func type(in options: [Option: Any]?) -> ShapeType {
        switch options?[.type] {
        case let type as ShapeType: type
        case let raw as String: ShapeType(rawValue: raw)
        default: .convexHull
        }
    }

    private static func scale(in options: [Option: Any]?) -> SIMD3<Float> {
        switch options?[.scale] {
        case let vector as SCNVector3: SIMD3(vector)
        case let vector as SIMD3<Float>: vector
        case let value as Float: SIMD3(repeating: value)
        case let value as Double: SIMD3(repeating: Float(value))
        default: SIMD3(repeating: 1)
        }
    }

    private static func matrix(_ value: Any) -> Matrix4x4? {
        switch value {
        case let matrix as SCNMatrix4: Matrix4x4(matrix)
        case let matrix as Matrix4x4: matrix
        default: nil
        }
    }

    /// A geometry's parts, scaled then placed.
    private static func parts(of geometry: SCNGeometry, type: ShapeType, scale: SIMD3<Float>, placement: Matrix4x4) -> [Part] {
        let uniform = scale.x == scale.y && scale.y == scale.z
        let primitive: PhysicsShape.Geometry? = switch geometry {
        case let sphere as SCNSphere where uniform:
            .sphere(radius: Float(sphere.radius) * scale.x)
        case let box as SCNBox:
            .box(halfExtents: SIMD3(Float(box.width), Float(box.height), Float(box.length)) / 2 * scale)
        case let capsule as SCNCapsule where uniform:
            // SceneKit's capsule stands along y, its height including both caps.
            {
                let radius = Float(capsule.capRadius) * scale.x
                let half = max(Float(capsule.height) * scale.x / 2 - radius, 0)
                return .capsule(SIMD3(0, -half, 0), SIMD3(0, half, 0), radius: radius)
            }()
        case let floor as SCNFloor:
            {
                // A slab a metre deep below the floor; one with no size reaches a kilometre each way.
                let width = floor.width > 0 ? Float(floor.width) * scale.x : 2000
                let length = floor.length > 0 ? Float(floor.length) * scale.z : 2000
                return .box(halfExtents: SIMD3(width / 2, 0.5, length / 2), center: SIMD3(0, -0.5, 0))
            }()
        default:
            nil
        }
        if let primitive {
            return [transform(.shape(primitive), by: placement)]
        }
        let mesh = geometry.sceneGraphGeometry.mesh
        guard mesh.vertexCount > 0 else { return [] }
        let points = mesh.positions.map { $0 * scale }
        let part: Part
        switch type {
        case .boundingBox:
            let bounds = BoundingBox(points: points)
            part = .shape(.box(halfExtents: bounds.halfExtents, center: bounds.center))
        case .concavePolyhedron:
            var scaled = mesh
            if let index = scaled.streams.firstIndex(where: { $0.semantic == .position }) {
                scaled.streams[index] = VertexStream(semantic: .position, vectors: points)
            }
            part = .triangles(scaled, hull: points)
        default:
            part = .shape(.convexHull(points))
        }
        return [transform(part, by: placement)]
    }

    /// A part moved by a transform; a scale in it scales what can be scaled, and a turn turns boxes and hulls.
    private static func transform(_ part: Part, by matrix: Matrix4x4) -> Part {
        guard matrix != .identity else { return part }
        let placed = Transform(matrix: matrix)
        switch part {
        case .shape(.sphere(let radius, let center)):
            return .shape(.sphere(radius: radius * placed.scale.max(), center: matrix.transformPoint(center)))
        case .shape(.capsule(let a, let b, let radius)):
            return .shape(.capsule(matrix.transformPoint(a), matrix.transformPoint(b), radius: radius * placed.scale.max()))
        case .shape(.box(let halfExtents, let center, let orientation)):
            return .shape(.box(halfExtents: halfExtents * placed.scale, center: matrix.transformPoint(center),
                               orientation: (placed.rotation * orientation).normalized))
        case .shape(.convexHull(let points)):
            return .shape(.convexHull(points.map(matrix.transformPoint)))
        case .shape(.triangleMesh(let mesh)):
            return .shape(.triangleMesh(moved(mesh, by: matrix)))
        case .triangles(let mesh, let hull):
            return .triangles(moved(mesh, by: matrix), hull: hull.map(matrix.transformPoint))
        }
    }

    private static func moved(_ mesh: MeshBuffer, by matrix: Matrix4x4) -> MeshBuffer {
        var moved = mesh
        if let index = moved.streams.firstIndex(where: { $0.semantic == .position }) {
            moved.streams[index] = VertexStream(semantic: .position, vectors: mesh.positions.map(matrix.transformPoint))
        }
        return moved
    }

    /// The Box3D shapes for a body of a type.
    func geometries(for type: SCNPhysicsBodyType) -> [PhysicsShape.Geometry] {
        parts.map { part in
            switch part {
            case .shape(let geometry): geometry
            case .triangles(let mesh, let hull): type == .static ? .triangleMesh(mesh) : .convexHull(hull)
            }
        }
    }
}
#endif
