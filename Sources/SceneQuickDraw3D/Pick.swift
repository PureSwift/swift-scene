// QuickDraw 3D's pick objects, following Apple's "Pick Objects" chapter and Quesa's QuesaPick.h.
// Copyright (c) 1999-2021, Quesa Developers. All rights reserved.
// Licensed under the BSD 3-Clause License; see LICENSE-Quesa.

import SceneCore

extension Q3ObjectType {
    public static let pick = Q3ObjectType("pick")
    public static let windowPointPick = Q3ObjectType("pkwp")
    public static let windowRectPick = Q3ObjectType("pkwr")
    public static let worldRayPick = Q3ObjectType("pkry")
    public static let shapePart = Q3ObjectType("sprt")
    public static let meshPart = Q3ObjectType("spmh")
    public static let meshFacePart = Q3ObjectType("mfac")
    public static let meshEdgePart = Q3ObjectType("medg")
    public static let meshVertexPart = Q3ObjectType("mvtx")
}

/// `TQ3PickParts`: which parts of a mesh a pick may hit, as the pick parts style sets it, and which part a hit is.
public struct Q3PickParts: OptionSet, Hashable, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }

    /// Whole objects only: `kQ3PickPartsObject`.
    public static let object: Q3PickParts = []
    public static let face = Q3PickParts(rawValue: 1 << 0)
    public static let edge = Q3PickParts(rawValue: 1 << 1)
    public static let vertex = Q3PickParts(rawValue: 1 << 2)
}

/// `TQ3ShapePartObject`: a part of a shape a pick hit. Meshes are the only shapes with parts.
open class Q3ShapePart: Q3SharedObject {

    /// `Q3ShapePart_GetShape`: the shape the part belongs to, which the part holds a reference to.
    public let shape: Q3Shape

    init(shape: Q3Shape) {
        self.shape = shape.addReference()
    }

    override open class var typeHierarchy: [Q3ObjectType] { [.shared, .shapePart] }

    /// `Q3ShapePart_GetType`.
    public var shapePartType: Q3ObjectType {
        let types = Self.typeHierarchy
        return types.count > 2 ? types[2] : .invalid
    }

    override open func disposeContents() {
        shape.dispose()
    }
}

/// `TQ3MeshPartObject`: a face, edge or vertex of a mesh.
open class Q3MeshPart: Q3ShapePart {

    /// The mesh the part belongs to.
    public var mesh: Q3Mesh? { shape as? Q3Mesh }

    override open class var typeHierarchy: [Q3ObjectType] { [.shared, .shapePart, .meshPart] }

    /// `Q3MeshPart_GetType`.
    public var meshPartType: Q3ObjectType {
        let types = Self.typeHierarchy
        return types.count > 3 ? types[3] : .invalid
    }

    /// `Q3MeshPart_GetComponent`: the component of the mesh, as it is now, that holds the part.
    public var component: Q3MeshComponent? {
        guard let data = mesh?.data, let index = componentIndex(in: data) else { return nil }
        return data.components[index]
    }

    func componentIndex(in data: Q3MeshData) -> Int? { nil }
}

/// `TQ3MeshFacePartObject`.
public final class Q3MeshFacePart: Q3MeshPart {

    /// `Q3MeshFacePart_GetFace`: the index of the face in the mesh's faces.
    public let face: Int

    init(mesh: Q3Mesh, face: Int) {
        self.face = face
        super.init(shape: mesh)
    }

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .shapePart, .meshPart, .meshFacePart] }

    override func componentIndex(in data: Q3MeshData) -> Int? { data.componentIndex(ofFace: face) }
}

/// `TQ3MeshEdgePartObject`.
public final class Q3MeshEdgePart: Q3MeshPart {

    /// `Q3MeshEdgePart_GetEdge`: the indices of the edge's vertices, in the order a face's contour first runs
    /// through them.
    public let vertices: SIMD2<Int>

    init(mesh: Q3Mesh, vertices: SIMD2<Int>) {
        self.vertices = vertices
        super.init(shape: mesh)
    }

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .shapePart, .meshPart, .meshEdgePart] }

    override func componentIndex(in data: Q3MeshData) -> Int? { data.componentIndex(ofEdge: vertices) }
}

/// `TQ3MeshVertexPartObject`.
public final class Q3MeshVertexPart: Q3MeshPart {

    /// `Q3MeshVertexPart_GetVertex`: the index of the vertex in the mesh's vertices.
    public let vertex: Int

    init(mesh: Q3Mesh, vertex: Int) {
        self.vertex = vertex
        super.init(shape: mesh)
    }

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .shapePart, .meshPart, .meshVertexPart] }

    override func componentIndex(in data: Q3MeshData) -> Int? { data.componentIndex(ofVertex: vertex) }
}

/// `TQ3PickSort`: how a hit list is ordered by distance from the pick's origin.
public enum Q3PickSort: UInt32, Hashable, Sendable {
    case none = 0
    case nearToFar = 1
    case farToNear = 2
}

/// `TQ3PickDetailMasks`: what a pick reports about each hit.
public struct Q3PickDetail: OptionSet, Hashable, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }

    /// The pick ID style in effect where the object was submitted.
    public static let pickID = Q3PickDetail(rawValue: 1 << 0)
    /// The groups and positions leading to the object.
    public static let path = Q3PickDetail(rawValue: 1 << 1)
    public static let object = Q3PickDetail(rawValue: 1 << 2)
    public static let localToWorldMatrix = Q3PickDetail(rawValue: 1 << 3)
    /// Where the pick met the object, in world space: for metric picks.
    public static let xyz = Q3PickDetail(rawValue: 1 << 4)
    /// How far that is from the pick's origin, in world space: for metric picks.
    public static let distance = Q3PickDetail(rawValue: 1 << 5)
    /// The surface's normal there, in world space: for metric picks of surfaces.
    public static let normal = Q3PickDetail(rawValue: 1 << 6)
    public static let shapePart = Q3PickDetail(rawValue: 1 << 7)
    public static let pickPart = Q3PickDetail(rawValue: 1 << 8)
    /// The surface's texture coordinates there, QuickDraw 3D's v running up.
    public static let uv = Q3PickDetail(rawValue: 1 << 9)
    /// Quesa's: the index of the TriMesh triangle picked.
    public static let triMeshFace = Q3PickDetail(rawValue: 1 << 10)
    /// Quesa's: where in the triangle, as the weights of its second and third vertices.
    public static let barycentric = Q3PickDetail(rawValue: 1 << 11)
}

/// `TQ3PickData`.
public struct Q3PickData: Hashable, Sendable {
    public var sort: Q3PickSort
    public var mask: Q3PickDetail
    /// At most this many hits are kept, after sorting: 0, `kQ3ReturnAllHits`, keeps them all.
    public var numHitsToReturn: Int

    public init(sort: Q3PickSort = .none, mask: Q3PickDetail = [], numHitsToReturn: Int = 0) {
        self.sort = sort
        self.mask = mask
        self.numHitsToReturn = numHitsToReturn
    }
}

/// `TQ3Ray3D`.
public struct Q3Ray3D: Hashable, Sendable {
    public var origin: Q3Point3D
    /// Of unit length.
    public var direction: Q3Vector3D

    public init(origin: Q3Point3D, direction: Q3Vector3D) {
        self.origin = origin
        self.direction = direction
    }
}

/// `TQ3HitPath`: the groups from the outermost submitted down to the object, as positions in each.
public struct Q3HitPath {
    /// Nil, with no positions, for an object submitted outside any group.
    public var rootGroup: Q3Group?
    public var positions: [Int]

    public var depth: Int { positions.count }
}

/// One entry of a hit list: what `Q3Pick_GetPickDetailData` reports for it. Only what `validMask` names is set.
public struct Q3Hit {
    /// `Q3Pick_GetPickDetailValidMask`: what was asked for and could be worked out.
    public var validMask: Q3PickDetail
    public var pickID: UInt32 = 0
    public var path = Q3HitPath(rootGroup: nil, positions: [])
    public var object: Q3Geometry?
    public var localToWorld = Q3Matrix4x4.identity
    public var xyz = Q3Point3D.zero
    public var distance: Float = 0
    public var normal = Q3Vector3D.zero
    /// The mesh face, edge or vertex hit, when the pick parts style asks for parts.
    public var shapePart: Q3ShapePart?
    /// What kind of part was hit: `.object` for a whole object.
    public var pickPart = Q3PickParts.object
    public var uv = Q3Param2D.zero
    public var triMeshFace = 0
    public var barycentric = Q3Param2D.zero
    /// What the list is sorted by: the distance along the pick ray, which for a point or an edge is to the point
    /// on the ray nearest it.
    var sortDistance: Float = 0
}

/// `TQ3PickObject`: what to pick with, and the hits a picking loop finds.
///
/// ```swift
/// let pick = Q3WindowPointPick(point: Q3Point2D(x, y), data: Q3PickData(sort: .nearToFar, mask: [.object, .xyz]))
/// try view.startPicking(pick)
/// repeat {
///     try view.submit(model)
/// } while try view.endPicking() == .retraverse
/// for hit in pick.hits { … }
/// ```
open class Q3Pick: Q3Object {

    /// `Q3Pick_GetData` and `Q3Pick_SetData`.
    public var data: Q3PickData

    /// The hit list: sorted and cut to `numHitsToReturn` when a picking loop ends.
    public private(set) var hits: [Q3Hit] = []

    init(data: Q3PickData) {
        self.data = data
    }

    override open class var typeHierarchy: [Q3ObjectType] { [.pick] }

    deinit {
        emptyHitList()
    }

    /// `Q3Pick_GetNumHits`.
    public var numHits: Int { hits.count }

    /// `Q3Pick_EmptyHitList`: lets go of the hits' objects and groups. Picking again adds to the list until this
    /// empties it.
    public func emptyHitList() {
        for hit in hits {
            release(hit)
        }
        hits = []
    }

    /// Whether hits have an origin to be measured from: a window point's or a ray's.
    var isMetric: Bool { false }

    func add(_ hit: Q3Hit) {
        hit.object?.addReference()
        hit.path.rootGroup?.addReference()
        hit.shapePart?.addReference()
        hits.append(hit)
    }

    private func release(_ hit: Q3Hit) {
        hit.object?.dispose()
        hit.path.rootGroup?.dispose()
        hit.shapePart?.dispose()
    }

    /// Sorts the list and keeps as many hits as asked for, when a picking loop ends.
    func finishHitList() {
        if isMetric {
            switch data.sort {
            case .none: break
            case .nearToFar: hits.sort { $0.sortDistance < $1.sortDistance }
            case .farToNear: hits.sort { $0.sortDistance > $1.sortDistance }
            }
        }
        if data.numHitsToReturn > 0, hits.count > data.numHitsToReturn {
            for hit in hits[data.numHitsToReturn...] { release(hit) }
            hits.removeSubrange(data.numHitsToReturn...)
        }
    }
}

/// `Q3WindowPointPick_New`: what lies under a point of the window, nearest first if asked.
public final class Q3WindowPointPick: Q3Pick {

    /// In window coordinates, y down.
    public var point: Q3Point2D
    /// How near in pixels a point must project to be hit.
    public var vertexTolerance: Float
    /// How near in pixels a line must project to be hit.
    public var edgeTolerance: Float

    public init(point: Q3Point2D, vertexTolerance: Float = 3, edgeTolerance: Float = 3, data: Q3PickData = Q3PickData()) {
        self.point = point
        self.vertexTolerance = vertexTolerance
        self.edgeTolerance = edgeTolerance
        super.init(data: data)
    }

    override public class var typeHierarchy: [Q3ObjectType] { [.pick, .windowPointPick] }

    override var isMetric: Bool { true }
}

/// `Q3WindowRectPick_New`: what lies in or across a rectangle of the window. Hits have no distance or point.
public final class Q3WindowRectPick: Q3Pick {

    /// In window coordinates, y down.
    public var rect: Q3Area

    public init(rect: Q3Area, data: Q3PickData = Q3PickData()) {
        self.rect = rect
        super.init(data: data)
    }

    override public class var typeHierarchy: [Q3ObjectType] { [.pick, .windowRectPick] }
}

/// `Q3WorldRayPick_New`: what a ray in world space meets, nearest first if asked.
public final class Q3WorldRayPick: Q3Pick {

    public var ray: Q3Ray3D
    /// How near in world units a point must be to the ray to be hit.
    public var vertexTolerance: Float
    /// How near in world units a line must come to the ray to be hit.
    public var edgeTolerance: Float

    public init(ray: Q3Ray3D, vertexTolerance: Float = 0.01, edgeTolerance: Float = 0.01, data: Q3PickData = Q3PickData()) {
        self.ray = ray
        self.vertexTolerance = vertexTolerance
        self.edgeTolerance = edgeTolerance
        super.init(data: data)
    }

    override public class var typeHierarchy: [Q3ObjectType] { [.pick, .worldRayPick] }

    override var isMetric: Bool { true }
}

// MARK: - Hit testing

/// Tests one submitted geometry against a pick, with the view's state where it was submitted.
struct Q3PickTester {

    let pick: Q3Pick
    let localToWorld: Q3Matrix4x4
    /// World to window, y down, for window picks.
    let worldToWindow: Q3Matrix4x4?
    /// The ray picks measure along, in world space.
    let ray: Q3Ray3D?

    /// What a metric hit is: where, how far along the ray, and what the surface there is like.
    struct Contact {
        var xyz: Q3Point3D
        var sortDistance: Float
        var normal: Q3Vector3D?
        var uv: Q3Param2D?
        var triangle: Int?
        var barycentric: Q3Param2D?
    }

    /// The hit on the geometry: the nearest contact for a metric pick, or whether it's hit at all for a rectangle.
    func test(_ geometry: Q3Geometry, decomposition d: Q3Decomposition) -> (hit: Bool, contact: Contact?) {
        if let marker = Self.marker(geometry) {
            return testMarker(location: marker.location, offset: marker.offset, isActive: marker.isActive,
                              size: marker.size)
        }
        return test(d)
    }

    /// The hit on a decomposition's primitives.
    func test(_ d: Q3Decomposition) -> (hit: Bool, contact: Contact?) {
        let world = d.points.map { localToWorld.transform($0) }
        let n = d.primitive.vertexCount
        var nearest: Contact?
        for p in 0..<d.primitiveCount {
            let corners = Array(d.indices[p * n ..< (p + 1) * n])
            let points = corners.map { world[$0] }
            if let rect = (pick as? Q3WindowRectPick)?.rect {
                if overlaps(points, rect) { return (true, nil) }
                continue
            }
            let contact: Contact? = switch d.primitive {
            case .triangles: triangleContact(points, corners: corners, primitive: p, decomposition: d)
            case .lines: lineContact(points[0], points[1])
            case .points: pointContact(points[0])
            }
            if let contact, contact.sortDistance < nearest?.sortDistance ?? .infinity { nearest = contact }
        }
        return (nearest != nil, nearest)
    }

    // MARK: Metric picks

    private func triangleContact(_ p: [Q3Point3D], corners: [Int], primitive: Int, decomposition d: Q3Decomposition) -> Contact? {
        guard let ray else { return nil }
        // Möller and Trumbore's intersection, from either side.
        let e1 = p[1] - p[0], e2 = p[2] - p[0]
        let h = Q3Math.cross(ray.direction, e2)
        let a = Q3Math.dot(e1, h)
        guard abs(a) > 1e-12 else { return nil }
        let s = ray.origin - p[0]
        let u = Q3Math.dot(s, h) / a
        guard u >= 0, u <= 1 else { return nil }
        let q = Q3Math.cross(s, e1)
        let v = Q3Math.dot(ray.direction, q) / a
        guard v >= 0, u + v <= 1 else { return nil }
        let t = Q3Math.dot(e2, q) / a
        guard t >= 0 else { return nil }
        let weights = SIMD3(1 - u - v, u, v)
        var normal = Q3Math.normalize(Q3Math.cross(e1, e2))
        let values = corners.map { d.values[$0] }
        if let local = d.faceNormal(primitive) {
            normal = Q3Math.normalize(worldNormal(local))
        }
        if values.allSatisfy({ $0.normal != nil }) {
            let local = values.enumerated().reduce(Q3Vector3D.zero) { $0 + $1.element.normal! * weights[$1.offset] }
            normal = Q3Math.normalize(worldNormal(local))
        }
        var uv: Q3Param2D?
        if values.allSatisfy({ $0.uv != nil }) {
            uv = values.enumerated().reduce(Q3Param2D.zero) { $0 + $1.element.uv! * weights[$1.offset] }
        }
        return Contact(xyz: ray.origin + ray.direction * t, sortDistance: t, normal: normal, uv: uv,
                       triangle: primitive, barycentric: Q3Param2D(u, v))
    }

    /// A local normal in world space, by the inverse transpose of the local-to-world matrix.
    private func worldNormal(_ n: Q3Vector3D) -> Q3Vector3D {
        guard let inverse = localToWorld.inverse else { return localToWorld.transform(vector: n) }
        // Row vectors: the normal goes through the inverse's transpose, which is the inverse applied as a column.
        return Q3Vector3D(
            inverse[0, 0] * n.x + inverse[0, 1] * n.y + inverse[0, 2] * n.z,
            inverse[1, 0] * n.x + inverse[1, 1] * n.y + inverse[1, 2] * n.z,
            inverse[2, 0] * n.x + inverse[2, 1] * n.y + inverse[2, 2] * n.z
        )
    }

    private func lineContact(_ a: Q3Point3D, _ b: Q3Point3D) -> Contact? {
        guard let ray else { return nil }
        let onLine: Q3Point3D
        if let pick = pick as? Q3WindowPointPick, let worldToWindow {
            // Within the edge tolerance on the screen, the nearest point of the projection of the line's part the
            // window shows.
            let shown = clippedToHither([a, b])
            guard shown.count == 2, let wa = Self.window(shown[0], worldToWindow),
                  let wb = Self.window(shown[1], worldToWindow) else { return nil }
            let (a, b) = (shown[0], shown[1])
            let d = wb.xy - wa.xy
            let length2 = d.x * d.x + d.y * d.y
            var s = length2 > 0 ? ((pick.point.x - wa.x) * d.x + (pick.point.y - wa.y) * d.y) / length2 : 0
            s = min(max(s, 0), 1)
            let near = wa.xy + d * s
            let gap = pick.point - near
            guard (gap.x * gap.x + gap.y * gap.y).squareRoot() <= pick.edgeTolerance else { return nil }
            // The fraction across the screen as a fraction along the line in the world, by the depths' reciprocals.
            let t = s * wa.w / ((1 - s) * wb.w + s * wa.w)
            onLine = a + (b - a) * (t.isFinite ? t : s)
        } else if let pick = pick as? Q3WorldRayPick {
            // The line's point nearest the ray, within the edge tolerance of it.
            let u = b - a, w = a - ray.origin
            let uu = Q3Math.dot(u, u), ud = Q3Math.dot(u, ray.direction)
            let denominator = uu - ud * ud
            var s = denominator > 1e-12 ? (ud * Q3Math.dot(w, ray.direction) - Q3Math.dot(w, u)) / denominator : 0
            s = min(max(s, 0), 1)
            onLine = a + u * s
            let along = Q3Math.dot(onLine - ray.origin, ray.direction)
            guard along >= 0, Q3Math.length(onLine - (ray.origin + ray.direction * along)) <= pick.edgeTolerance else { return nil }
        } else {
            return nil
        }
        let along = Q3Math.dot(onLine - ray.origin, ray.direction)
        guard along >= 0 else { return nil }
        return Contact(xyz: onLine, sortDistance: along)
    }

    private func pointContact(_ p: Q3Point3D) -> Contact? {
        guard let ray else { return nil }
        let along = Q3Math.dot(p - ray.origin, ray.direction)
        guard along >= 0 else { return nil }
        if let pick = pick as? Q3WindowPointPick, let worldToWindow {
            guard !clippedToHither([p]).isEmpty, let w = Self.window(p, worldToWindow) else { return nil }
            let gap = pick.point - w.xy
            guard (gap.x * gap.x + gap.y * gap.y).squareRoot() <= pick.vertexTolerance else { return nil }
        } else if let pick = pick as? Q3WorldRayPick {
            guard Q3Math.length(p - (ray.origin + ray.direction * along)) <= pick.vertexTolerance else { return nil }
        }
        return Contact(xyz: p, sortDistance: along)
    }

    // MARK: Mesh parts

    /// A face, edge or vertex of a mesh, by index.
    enum MeshPart: Equatable {
        case face(Int)
        /// Two vertices, in the order a contour first runs through them.
        case edge(Int, Int)
        case vertex(Int)

        var kind: Q3PickParts {
            switch self {
            case .face: .face
            case .edge: .edge
            case .vertex: .vertex
            }
        }
    }

    /// The parts of a mesh a pick hits, of the kinds asked for: the one nearest for a window point or a ray,
    /// each one in or across a rectangle.
    ///
    /// Where parts are about as near, a vertex wins over an edge and an edge over a face, as Apple's picking chapter
    /// gives the order; so does a vertex or edge of the nearest part, which lies on it.
    func testMesh(_ mesh: Q3MeshData, parts: Q3PickParts, context: Q3DecompositionContext) -> [(part: MeshPart, contact: Contact?)] {
        let world = mesh.vertices.map { localToWorld.transform($0.point) }
        var candidates: [(part: MeshPart, contact: Contact?)] = []
        let rect = (pick as? Q3WindowRectPick)?.rect

        if parts.contains(.vertex) {
            for (v, p) in world.enumerated() {
                if let rect {
                    if overlaps([p], rect) { candidates.append((.vertex(v), nil)) }
                } else if let contact = pointContact(p) {
                    candidates.append((.vertex(v), contact))
                }
            }
        }
        if parts.contains(.edge) {
            for edge in mesh.edges {
                let (a, b) = (edge.x, edge.y)
                if let rect {
                    if overlaps([world[a], world[b]], rect) { candidates.append((.edge(a, b), nil)) }
                } else if let contact = lineContact(world[a], world[b]) {
                    candidates.append((.edge(a, b), contact))
                }
            }
        }
        if parts.contains(.face) {
            for f in mesh.faces.indices {
                let result = test(Self.decomposition(of: mesh, face: f, context: context))
                if result.hit { candidates.append((.face(f), result.contact)) }
            }
        }
        if rect != nil || !pick.isMetric { return candidates }

        let hits = candidates.compactMap { c in c.contact.map { (part: c.part, contact: $0) } }
        guard let nearest = hits.min(by: { $0.contact.sortDistance < $1.contact.sortDistance }) else { return [] }
        let slack = max(abs(nearest.contact.sortDistance) * 0.01, 1e-5)
        let priority: [Q3PickParts] = [.vertex, .edge, .face]
        let ranked = hits.sorted {
            let p0 = priority.firstIndex(of: $0.part.kind)!, p1 = priority.firstIndex(of: $1.part.kind)!
            return p0 != p1 ? p0 < p1 : $0.contact.sortDistance < $1.contact.sortDistance
        }
        let winner = ranked.first {
            $0.contact.sortDistance <= nearest.contact.sortDistance + slack || Self.part($0.part, lies: nearest.part, in: mesh)
        } ?? nearest
        return [(winner.part, winner.contact)]
    }

    /// One face of a mesh, triangulated as the mesh triangulates it, with its corners.
    static func decomposition(of mesh: Q3MeshData, face f: Int, context: Q3DecompositionContext) -> Q3Decomposition {
        let corners = mesh.corners.filter { $0.faces.contains(f) }.map {
            Q3MeshData.Corner(vertex: $0.vertex, faces: [0], attributeSet: $0.attributeSet)
        }
        return Q3MeshData(vertices: mesh.vertices, faces: [mesh.faces[f]], corners: corners).decompose(context)
    }

    /// Whether a vertex lies on an edge or a face, or an edge on a face.
    static func part(_ part: MeshPart, lies other: MeshPart, in mesh: Q3MeshData) -> Bool {
        switch (part, other) {
        case let (.vertex(v), .edge(a, b)):
            return v == a || v == b
        case let (.vertex(v), .face(f)):
            return mesh.faces[f].contours.contains { $0.contains(v) }
        case let (.edge(a, b), .face(f)):
            return mesh.faces[f].contours.contains { contour in
                contour.indices.contains { i in
                    let c = contour[i], d = contour[(i + 1) % contour.count]
                    return (c == a && d == b) || (c == b && d == a)
                }
            }
        default:
            return false
        }
    }

    // MARK: Rectangles

    static func contains(_ rect: Q3Area, _ p: Q3Point2D) -> Bool {
        p.x >= rect.min.x && p.x <= rect.max.x && p.y >= rect.min.y && p.y <= rect.max.y
    }

    /// Whether the projection of a point, segment or triangle meets the rectangle: crosses it or lies within it.
    /// Only the part beyond the hither plane counts, as only that is drawn.
    private func overlaps(_ points: [Q3Point3D], _ rect: Q3Area) -> Bool {
        guard let worldToWindow else { return false }
        var window: [Q3Point2D] = []
        for p in clippedToHither(points) {
            guard let w = Self.window(p, worldToWindow) else { return false }
            window.append(w.xy)
        }
        if window.contains(where: { Self.contains(rect, $0) }) { return true }
        guard window.count > 1 else { return false }
        for i in window.indices where window.count > 2 || i == 0 {
            if Self.segment(window[i], window[(i + 1) % window.count], meets: rect) { return true }
        }
        // A polygon around the whole rectangle.
        if window.count > 2 { return Self.convex(window, contains: rect.min) }
        return false
    }

    /// How far a world point lies on the camera's side of the hither plane, in clip space: above zero there, zero on
    /// the plane and below zero beyond it, where the frustum's z runs from 0 at hither to −1 at yon.
    private func hitherSide(_ p: Q3Point3D, _ worldToWindow: Q3Matrix4x4) -> Float {
        worldToWindow.transform(rational: Q3RationalPoint4D(p.x, p.y, p.z, 1)).z
    }

    /// The part of a point, a segment or a convex polygon beyond the hither plane, in world space: the part a window
    /// shows. Clip space's z is linear in the world point, so the cut falls where it crosses zero.
    func clippedToHither(_ points: [Q3Point3D]) -> [Q3Point3D] {
        guard let worldToWindow else { return points }
        let side = points.map { hitherSide($0, worldToWindow) }
        if side.allSatisfy({ $0 <= 0 }) { return points }
        func cut(_ i: Int, _ j: Int) -> Q3Point3D {
            points[i] + (points[j] - points[i]) * (side[i] / (side[i] - side[j]))
        }
        switch points.count {
        case 0, 1:
            return []
        case 2:
            if side[0] > 0 && side[1] > 0 { return [] }
            return side[0] > 0 ? [cut(0, 1), points[1]] : [points[0], cut(0, 1)]
        default:
            var kept: [Q3Point3D] = []
            for i in points.indices {
                let j = (i + 1) % points.count
                if side[i] <= 0 { kept.append(points[i]) }
                if (side[i] <= 0) != (side[j] <= 0) { kept.append(cut(i, j)) }
            }
            return kept
        }
    }

    static func segment(_ a: Q3Point2D, _ b: Q3Point2D, meets rect: Q3Area) -> Bool {
        var t0: Float = 0, t1: Float = 1
        let d = b - a
        for (p, q) in [(-d.x, a.x - rect.min.x), (d.x, rect.max.x - a.x), (-d.y, a.y - rect.min.y), (d.y, rect.max.y - a.y)] {
            if p == 0 {
                if q < 0 { return false }
            } else {
                let r = q / p
                if p < 0 { t0 = max(t0, r) } else { t1 = min(t1, r) }
                if t0 > t1 { return false }
            }
        }
        return true
    }

    static func convex(_ polygon: [Q3Point2D], contains p: Q3Point2D) -> Bool {
        func side(_ a: Q3Point2D, _ b: Q3Point2D) -> Float { (b.x - a.x) * (p.y - a.y) - (p.x - a.x) * (b.y - a.y) }
        let s = polygon.indices.map { side(polygon[$0], polygon[($0 + 1) % polygon.count]) }
        return s.allSatisfy { $0 >= 0 } || s.allSatisfy { $0 <= 0 }
    }

    // MARK: Markers

    struct Marker {
        var location: Q3Point3D
        var offset: SIMD2<Int>
        var size: SIMD2<Int>
        var isActive: (Int, Int) -> Bool
    }

    static func marker(_ geometry: Q3Geometry) -> Marker? {
        switch geometry {
        case let marker as Q3Marker:
            let bitmap = marker.data.bitmap
            return Marker(location: marker.data.location, offset: SIMD2(marker.data.xOffset, marker.data.yOffset),
                          size: SIMD2(bitmap.width, bitmap.height)) { x, y in
                let index = y * bitmap.rowBytes + x / 8
                guard index < bitmap.image.count else { return false }
                return bitmap.image[index] & (1 << (bitmap.bitOrder == .big ? 7 - x % 8 : x % 8)) != 0
            }
        case let marker as Q3PixmapMarker:
            let image = marker.data.pixmap.imageBuffer
            return Marker(location: marker.data.position, offset: SIMD2(marker.data.xOffset, marker.data.yOffset),
                          size: SIMD2(image.width, image.height)) { x, y in
                image.pixels[y * image.bytesPerRow + x * 4 + 3] > 0
            }
        default:
            return nil
        }
    }

    /// A marker is hit on its image's set pixels, which lie where the renderer draws them; a world ray picks it
    /// as a point.
    private func testMarker(location: Q3Point3D, offset: SIMD2<Int>, isActive: (Int, Int) -> Bool,
                            size: SIMD2<Int>) -> (hit: Bool, contact: Contact?) {
        let world = localToWorld.transform(location)
        if pick is Q3WorldRayPick {
            let contact = pointContact(world)
            return (contact != nil, contact)
        }
        guard let worldToWindow, let w = Self.window(world, worldToWindow) else { return (false, nil) }
        let left = w.x.rounded() + Float(offset.x), top = w.y.rounded() + Float(offset.y)
        if let pick = pick as? Q3WindowPointPick {
            let x = Int((pick.point.x - left).rounded(.down)), y = Int((pick.point.y - top).rounded(.down))
            guard x >= 0, y >= 0, x < size.x, y < size.y, isActive(x, y), let ray else { return (false, nil) }
            return (true, Contact(xyz: world, sortDistance: Q3Math.dot(world - ray.origin, ray.direction)))
        }
        if let rect = (pick as? Q3WindowRectPick)?.rect {
            // The pixels whose centres the rectangle covers.
            let x0 = max(Int((rect.min.x - left - 0.5).rounded(.up)), 0), x1 = min(Int((rect.max.x - left - 0.5).rounded(.down)), size.x - 1)
            let y0 = max(Int((rect.min.y - top - 0.5).rounded(.up)), 0), y1 = min(Int((rect.max.y - top - 0.5).rounded(.down)), size.y - 1)
            guard x0 <= x1, y0 <= y1 else { return (false, nil) }
            for y in y0...y1 {
                for x in x0...x1 where isActive(x, y) { return (true, nil) }
            }
        }
        return (false, nil)
    }

    /// A world point in window coordinates, with its clip w; nil behind the camera.
    static func window(_ p: Q3Point3D, _ worldToWindow: Q3Matrix4x4) -> (x: Float, y: Float, w: Float, xy: Q3Point2D)? {
        let c = worldToWindow.transform(rational: Q3RationalPoint4D(p.x, p.y, p.z, 1))
        guard c.w > 1e-12 else { return nil }
        return (c.x / c.w, c.y / c.w, c.w, Q3Point2D(c.x / c.w, c.y / c.w))
    }
}
