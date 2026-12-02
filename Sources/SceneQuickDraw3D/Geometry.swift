// QuickDraw 3D's geometry base, following Quesa's E3Geometry.cpp.
// Copyright (c) 1999-2021, Quesa Developers. All rights reserved.
// Licensed under the BSD 3-Clause License; see LICENSE-Quesa.

import SceneCore

/// `TQ3Vertex3D`: a point with attributes of its own.
public struct Q3Vertex3D {
    public var point: Q3Point3D
    public var attributeSet: Q3AttributeSet?

    public init(_ point: Q3Point3D, attributeSet: Q3AttributeSet? = nil) {
        self.point = point
        self.attributeSet = attributeSet
    }
}

/// A vertex's own values, from its attribute set or a TriMesh's arrays: what it overrides of its face's.
public struct Q3VertexValues {
    public var normal: Q3Vector3D?
    /// QuickDraw 3D's: v runs up.
    public var uv: Q3Param2D?
    public var diffuseColor: Q3ColorRGB?
    public var transparencyColor: Q3ColorRGB?
    public var specularColor: Q3ColorRGB?
    public var emissiveColor: Q3ColorRGB?

    public init(normal: Q3Vector3D? = nil, uv: Q3Param2D? = nil, diffuseColor: Q3ColorRGB? = nil,
                transparencyColor: Q3ColorRGB? = nil, specularColor: Q3ColorRGB? = nil, emissiveColor: Q3ColorRGB? = nil) {
        self.normal = normal
        self.uv = uv
        self.diffuseColor = diffuseColor
        self.transparencyColor = transparencyColor
        self.specularColor = specularColor
        self.emissiveColor = emissiveColor
    }

    public init(_ set: Q3AttributeSet?) {
        self.init()
        guard let set else { return }
        for attribute in set.attributes { apply(attribute) }
        // Surface UV wins over shading UV.
        uv = set.uv
    }

    public mutating func apply(_ attribute: Q3Attribute) {
        switch attribute {
        case .normal(let v): normal = v
        case .surfaceUV(let v): uv = v
        case .shadingUV(let v): if uv == nil { uv = v }
        case .diffuseColor(let v): diffuseColor = v
        case .transparencyColor(let v): transparencyColor = v
        case .specularColor(let v): specularColor = v
        case .emissiveColor(let v): emissiveColor = v
        default: break
        }
    }

    /// These values with another's filling the gaps.
    public func over(_ other: Q3VertexValues) -> Q3VertexValues {
        Q3VertexValues(normal: normal ?? other.normal, uv: uv ?? other.uv, diffuseColor: diffuseColor ?? other.diffuseColor,
                       transparencyColor: transparencyColor ?? other.transparencyColor,
                       specularColor: specularColor ?? other.specularColor, emissiveColor: emissiveColor ?? other.emissiveColor)
    }
}

/// A geometry as the renderer draws it: triangles, lines or points, each with its vertices' values and the
/// attribute set of the face or part it belongs to.
public struct Q3Decomposition {

    public enum Primitive: Hashable, Sendable {
        case triangles, lines, points

        public var vertexCount: Int {
            switch self {
            case .triangles: 3
            case .lines: 2
            case .points: 1
            }
        }
    }

    public var primitive: Primitive
    public var points: [Q3Point3D] = []
    /// One for each point.
    public var values: [Q3VertexValues] = []
    /// `primitive.vertexCount` a primitive.
    public var indices: [Int] = []
    /// One for each primitive, or none: the set of the face or part it belongs to.
    public var faceSets: [Q3AttributeSet?] = []
    /// One for each primitive, or none: a face's own normal, used when its vertices have none.
    public var faceNormals: [Q3Vector3D?] = []

    public init(_ primitive: Primitive) {
        self.primitive = primitive
    }

    public var primitiveCount: Int { indices.count / primitive.vertexCount }

    public var isEmpty: Bool { indices.isEmpty }

    /// Adds a vertex and returns its index.
    @discardableResult
    public mutating func add(_ point: Q3Point3D, _ values: Q3VertexValues = Q3VertexValues()) -> Int {
        points.append(point)
        self.values.append(values)
        return points.count - 1
    }

    /// Adds a primitive of existing vertices.
    public mutating func addPrimitive(_ vertices: [Int], face: Q3AttributeSet? = nil, normal: Q3Vector3D? = nil) {
        precondition(vertices.count == primitive.vertexCount)
        if face != nil, faceSets.count < primitiveCount { faceSets += Array(repeating: nil, count: primitiveCount - faceSets.count) }
        if normal != nil, faceNormals.count < primitiveCount { faceNormals += Array(repeating: nil, count: primitiveCount - faceNormals.count) }
        indices += vertices
        if face != nil || !faceSets.isEmpty { faceSets.append(face) }
        if normal != nil || !faceNormals.isEmpty { faceNormals.append(normal) }
    }

    public func faceSet(_ primitive: Int) -> Q3AttributeSet? {
        primitive < faceSets.count ? faceSets[primitive] : nil
    }

    public func faceNormal(_ primitive: Int) -> Q3Vector3D? {
        primitive < faceNormals.count ? faceNormals[primitive] : nil
    }

    /// Adds a polygon of one or more contours, by the even-odd rule; its front is the side its first contour
    /// winds counter-clockwise about.
    public mutating func addPolygon(_ contours: [[Q3Vertex3D]], face: Q3AttributeSet? = nil) {
        precondition(primitive == .triangles)
        guard let first = contours.first(where: { $0.count >= 3 }) else { return }
        let normal = Triangulation.newellNormal(first.map(\.point))
        guard normal.lengthSquared > 0 else { return }
        let triangles = contours.count == 1 && contours[0].count == 3
            ? [SIMD3(0, 1, 2)]
            : Triangulation.triangulate(contours.map { $0.map(\.point) }, normal: normal)
        let base = points.count
        for vertex in contours.joined() { add(vertex.point, Q3VertexValues(vertex.attributeSet)) }
        for t in triangles { addPrimitive([base + t.x, base + t.y, base + t.z], face: face) }
    }

    /// Adds every primitive of another decomposition, under a face set where its own have none.
    public mutating func append(_ other: Q3Decomposition, face: Q3AttributeSet? = nil) {
        precondition(other.primitive == primitive)
        let base = points.count
        points += other.points
        values += other.values
        for p in 0..<other.primitiveCount {
            let vertices = other.indices[p * primitive.vertexCount ..< (p + 1) * primitive.vertexCount].map { $0 + base }
            addPrimitive(vertices, face: other.faceSet(p) ?? face, normal: other.faceNormal(p))
        }
    }

    /// A SceneGraph tessellator's mesh, its UVs turned back to QuickDraw 3D's, each submesh under a part's set.
    init(mesh: MeshBuffer, parts: [Q3AttributeSet?] = []) {
        self.init(.triangles)
        let positions = mesh.positions
        let normals = mesh.stream(.normal), uvs = mesh.stream(.textureCoordinate(0))
        for i in 0..<mesh.vertexCount {
            var values = Q3VertexValues()
            if let normals { let n = normals[i]; values.normal = Q3Vector3D(n[n.startIndex], n[n.startIndex + 1], n[n.startIndex + 2]) }
            if let uvs { let t = uvs[i]; values.uv = Q3Param2D(t[t.startIndex], 1 - t[t.startIndex + 1]) }
            add(positions[i], values)
        }
        for submesh in mesh.submeshes {
            let face = submesh.materialIndex < parts.count ? parts[submesh.materialIndex] : nil
            switch submesh.primitive {
            case .triangles:
                for t in mesh.triangles(in: submesh) { addPrimitive([t.x, t.y, t.z], face: face) }
            default:
                break
            }
        }
    }

    /// The bounds of the points primitives use.
    public var bounds: Q3BoundingBox { Q3BoundingBox(points: points) }
}

/// What a geometry decomposes under: the styles and matrices that change its triangles.
public struct Q3DecompositionContext {
    public var subdivision = Q3SubdivisionStyle.default
    public var orientation = Q3OrientationStyle.counterClockwise
    /// For world and screen space subdivision.
    public var localToWorld = Q3Matrix4x4.identity
    /// Pixels a unit in local space, about, for screen space subdivision.
    public var pixelsPerUnit: Float = 100

    public init() {}

    /// Segments for a length (world space units, before the local-to-world scale): the subdivision style's count.
    func segments(constant: Float, length: Float, minimum: Int = 3, maximum: Int = 256) -> Int {
        let count: Float
        switch subdivision.method {
        case .constant:
            count = constant
        case .worldSpace:
            count = subdivision.c1 > 0 ? length / subdivision.c1 : 16
        case .screenSpace:
            count = subdivision.c1 > 0 ? length * pixelsPerUnit / subdivision.c1 : 16
        }
        guard count.isFinite else { return minimum }
        return min(max(Int(count.rounded(.up)), minimum), maximum)
    }

    /// The length of a vector in world space.
    func worldLength(_ v: Q3Vector3D) -> Float {
        Q3Math.length(localToWorld.transform(vector: v))
    }
}

/// `TQ3GeometryObject`: a shape that draws, with an attribute set for the whole of it.
open class Q3Geometry: Q3Shape {

    /// `Q3Geometry_GetAttributeSet`: the set the whole geometry draws with, over the view's.
    public var attributeSet: Q3AttributeSet? {
        didSet {
            if oldValue !== attributeSet {
                attributeSet?.addReference()
                oldValue?.dispose()
                edited()
            }
        }
    }

    public override init() {}

    override open class var typeHierarchy: [Q3ObjectType] { [.shared, .shape, .geometry] }

    override open var isDrawable: Bool { true }

    /// Triangles, lines or points, under the styles in the context.
    open func decompose(_ context: Q3DecompositionContext) -> Q3Decomposition { Q3Decomposition(.triangles) }

    /// `Q3Geometry_GetBoundingBox`-like: the bounds of the decomposed geometry.
    open func bounds(_ context: Q3DecompositionContext = Q3DecompositionContext()) -> Q3BoundingBox {
        decompose(context).bounds
    }

    override open func disposeContents() {
        super.disposeContents()
        attributeSet?.dispose()
    }

    override open func submit(to view: Q3View) throws(Q3Error) {
        try view.submitGeometry(self)
    }

    func copyGeometry(to copy: Q3Geometry) throws(Q3Error) {
        try copyShape(to: copy)
        let set = attributeSet?.duplicateSet()
        copy.attributeSet = set
        set?.dispose()
    }
}

/// A geometry's data: its `TQ3…Data` struct, without the whole geometry's attribute set, which `Q3Geometry` keeps.
public protocol Q3GeometryData {

    /// The geometry's leaf type.
    static var geometryType: Q3ObjectType { get }

    /// The attribute sets the data holds.
    var attributeSets: [Q3AttributeSet?] { get }

    /// The shared objects the data holds, which the geometry holds a reference to: its attribute sets, and a pixmap
    /// marker's storage.
    var heldObjects: [Q3SharedObject] { get }

    /// A copy with copies of its attribute sets, holding a reference to nothing the original holds.
    func duplicated() -> Self

    func decompose(_ context: Q3DecompositionContext) -> Q3Decomposition
}

extension Q3GeometryData {
    public var attributeSets: [Q3AttributeSet?] { [] }
    public var heldObjects: [Q3SharedObject] { attributeSets.compactMap { $0 } }
}

/// A geometry of one of QuickDraw 3D's types, holding its data.
public final class Q3GeometryObject<Data: Q3GeometryData>: Q3Geometry {

    /// `Q3…_GetData` and `Q3…_SetData`.
    public var data: Data {
        didSet {
            for object in data.heldObjects { object.addReference() }
            for object in oldValue.heldObjects { object.dispose() }
            decompositionCache = nil
            edited()
        }
    }

    private var decompositionCache: (key: CacheKey, value: Q3Decomposition)?

    private struct CacheKey: Equatable {
        var subdivision: Q3SubdivisionStyle
        var orientation: Q3OrientationStyle
        var scale: Float
    }

    /// `Q3…_New`: the geometry holds a reference to every attribute set in its data.
    public init(_ data: Data, attributeSet: Q3AttributeSet? = nil) {
        self.data = data
        super.init()
        for object in data.heldObjects { object.addReference() }
        self.attributeSet = attributeSet
    }

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .shape, .geometry, Data.geometryType] }

    override public func decompose(_ context: Q3DecompositionContext) -> Q3Decomposition {
        // Retained geometry keeps its decomposition until it or the styles it depends on change, as Quesa's cache.
        let scale = context.subdivision.method == .constant ? 1 : abs(context.localToWorld.determinant)
        let key = CacheKey(subdivision: context.subdivision, orientation: context.orientation,
                           scale: context.subdivision.method == .screenSpace ? scale * context.pixelsPerUnit : scale)
        if let decompositionCache, decompositionCache.key == key { return decompositionCache.value }
        let value = data.decompose(context)
        decompositionCache = (key, value)
        return value
    }

    override public func duplicate() throws(Q3Error) -> Q3Object {
        let copied = data.duplicated()
        let copy = Q3GeometryObject(copied)
        for object in copied.heldObjects { object.dispose() }
        try copyGeometry(to: copy)
        return copy
    }

    override public func disposeContents() {
        super.disposeContents()
        for object in data.heldObjects { object.dispose() }
    }
}

/// Copies attribute sets for a duplicate: each new copy starts with one reference, which the duplicate's
/// geometry takes over.
func duplicate(_ set: Q3AttributeSet?) -> Q3AttributeSet? { set?.duplicateSet() }

func duplicate(_ sets: [Q3AttributeSet?]) -> [Q3AttributeSet?] { sets.map(duplicate) }

func duplicate(_ vertex: Q3Vertex3D) -> Q3Vertex3D { Q3Vertex3D(vertex.point, attributeSet: duplicate(vertex.attributeSet)) }
