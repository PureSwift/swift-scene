// QuickDraw 3D's geometries, following Quesa's E3Geometry*.cpp and Apple's "Geometric Objects".
// Copyright (c) 1999-2021, Quesa Developers. All rights reserved.
// Licensed under the BSD 3-Clause License; see LICENSE-Quesa.

import SceneCore
import SceneGraph

public typealias Q3Point = Q3GeometryObject<Q3PointData>
public typealias Q3Line = Q3GeometryObject<Q3LineData>
public typealias Q3PolyLine = Q3GeometryObject<Q3PolyLineData>
public typealias Q3Triangle = Q3GeometryObject<Q3TriangleData>
public typealias Q3Polygon = Q3GeometryObject<Q3PolygonData>
public typealias Q3GeneralPolygon = Q3GeometryObject<Q3GeneralPolygonData>
public typealias Q3Box = Q3GeometryObject<Q3BoxData>
public typealias Q3TriGrid = Q3GeometryObject<Q3TriGridData>
public typealias Q3TriMesh = Q3GeometryObject<Q3TriMeshData>
public typealias Q3Mesh = Q3GeometryObject<Q3MeshData>
public typealias Q3Polyhedron = Q3GeometryObject<Q3PolyhedronData>
public typealias Q3Ellipse = Q3GeometryObject<Q3EllipseData>
public typealias Q3Disk = Q3GeometryObject<Q3DiskData>
public typealias Q3Ellipsoid = Q3GeometryObject<Q3EllipsoidData>
public typealias Q3Cone = Q3GeometryObject<Q3ConeData>
public typealias Q3Cylinder = Q3GeometryObject<Q3CylinderData>
public typealias Q3Torus = Q3GeometryObject<Q3TorusData>
public typealias Q3NURBCurve = Q3GeometryObject<Q3NURBCurveData>
public typealias Q3NURBPatch = Q3GeometryObject<Q3NURBPatchData>
public typealias Q3Marker = Q3GeometryObject<Q3MarkerData>
public typealias Q3PixmapMarker = Q3GeometryObject<Q3PixmapMarkerData>

// MARK: - Points and lines

/// `TQ3PointData`.
public struct Q3PointData: Q3GeometryData {
    public var point: Q3Point3D

    public init(point: Q3Point3D) { self.point = point }

    public static var geometryType: Q3ObjectType { .point }
    public var attributeSets: [Q3AttributeSet?] { [] }
    public func duplicated() -> Self { self }

    public func decompose(_ context: Q3DecompositionContext) -> Q3Decomposition {
        var d = Q3Decomposition(.points)
        d.addPrimitive([d.add(point)])
        return d
    }
}

/// `TQ3LineData`.
public struct Q3LineData: Q3GeometryData {
    public var vertices: [Q3Vertex3D]

    public init(_ a: Q3Vertex3D, _ b: Q3Vertex3D) { vertices = [a, b] }

    public static var geometryType: Q3ObjectType { .line }
    public var attributeSets: [Q3AttributeSet?] { vertices.map(\.attributeSet) }
    public func duplicated() -> Self { Q3LineData(duplicate(vertices[0]), duplicate(vertices[1])) }

    public func decompose(_ context: Q3DecompositionContext) -> Q3Decomposition {
        var d = Q3Decomposition(.lines)
        let indices = vertices.prefix(2).map { d.add($0.point, Q3VertexValues($0.attributeSet)) }
        if indices.count == 2 { d.addPrimitive(indices) }
        return d
    }
}

/// `TQ3PolyLineData`: connected segments, each with an attribute set of its own.
public struct Q3PolyLineData: Q3GeometryData {
    public var vertices: [Q3Vertex3D]
    public var segmentAttributeSets: [Q3AttributeSet?]

    public init(vertices: [Q3Vertex3D], segmentAttributeSets: [Q3AttributeSet?] = []) {
        self.vertices = vertices
        self.segmentAttributeSets = segmentAttributeSets
    }

    public static var geometryType: Q3ObjectType { .polyLine }
    public var attributeSets: [Q3AttributeSet?] { vertices.map(\.attributeSet) + segmentAttributeSets }
    public func duplicated() -> Self { Q3PolyLineData(vertices: vertices.map(duplicate), segmentAttributeSets: duplicate(segmentAttributeSets)) }

    public func decompose(_ context: Q3DecompositionContext) -> Q3Decomposition {
        var d = Q3Decomposition(.lines)
        let indices = vertices.map { d.add($0.point, Q3VertexValues($0.attributeSet)) }
        for i in indices.indices.dropLast() {
            d.addPrimitive([indices[i], indices[i + 1]], face: i < segmentAttributeSets.count ? segmentAttributeSets[i] : nil)
        }
        return d
    }
}

// MARK: - Polygons

/// `TQ3TriangleData`.
public struct Q3TriangleData: Q3GeometryData {
    public var vertices: [Q3Vertex3D]

    public init(_ a: Q3Vertex3D, _ b: Q3Vertex3D, _ c: Q3Vertex3D) { vertices = [a, b, c] }

    public init(_ a: Q3Point3D, _ b: Q3Point3D, _ c: Q3Point3D) { vertices = [Q3Vertex3D(a), Q3Vertex3D(b), Q3Vertex3D(c)] }

    public static var geometryType: Q3ObjectType { .triangle }
    public var attributeSets: [Q3AttributeSet?] { vertices.map(\.attributeSet) }
    public func duplicated() -> Self {
        Q3TriangleData(duplicate(vertices[0]), duplicate(vertices[1]), duplicate(vertices[2]))
    }

    public func decompose(_ context: Q3DecompositionContext) -> Q3Decomposition {
        var d = Q3Decomposition(.triangles)
        let indices = vertices.prefix(3).map { d.add($0.point, Q3VertexValues($0.attributeSet)) }
        if indices.count == 3 { d.addPrimitive(indices) }
        return d
    }
}

/// `TQ3PolygonData`: a simple, convex polygon.
public struct Q3PolygonData: Q3GeometryData {
    public var vertices: [Q3Vertex3D]

    public init(vertices: [Q3Vertex3D]) { self.vertices = vertices }

    public static var geometryType: Q3ObjectType { .polygon }
    public var attributeSets: [Q3AttributeSet?] { vertices.map(\.attributeSet) }
    public func duplicated() -> Self { Q3PolygonData(vertices: vertices.map(duplicate)) }

    public func decompose(_ context: Q3DecompositionContext) -> Q3Decomposition {
        var d = Q3Decomposition(.triangles)
        if vertices.count >= 3 { d.addPolygon([vertices]) }
        return d
    }
}

/// `TQ3GeneralPolygonShapeHint`.
public enum Q3GeneralPolygonShapeHint: UInt32, Hashable, Sendable {
    case complex = 0, concave = 1, convex = 2
}

/// `TQ3GeneralPolygonData`: contours combined by the even-odd rule.
public struct Q3GeneralPolygonData: Q3GeometryData {
    public var contours: [[Q3Vertex3D]]
    public var shapeHint: Q3GeneralPolygonShapeHint

    public init(contours: [[Q3Vertex3D]], shapeHint: Q3GeneralPolygonShapeHint = .complex) {
        self.contours = contours
        self.shapeHint = shapeHint
    }

    public static var geometryType: Q3ObjectType { .generalPolygon }
    public var attributeSets: [Q3AttributeSet?] { contours.joined().map(\.attributeSet) }
    public func duplicated() -> Self { Q3GeneralPolygonData(contours: contours.map { $0.map(duplicate) }, shapeHint: shapeHint) }

    public func decompose(_ context: Q3DecompositionContext) -> Q3Decomposition {
        var d = Q3Decomposition(.triangles)
        d.addPolygon(contours)
        return d
    }
}

// MARK: - Box and grids

/// `TQ3BoxData`: a corner and three edges.
public struct Q3BoxData: Q3GeometryData {
    public var origin: Q3Point3D
    public var orientation: Q3Vector3D
    public var majorAxis: Q3Vector3D
    public var minorAxis: Q3Vector3D
    /// Left, right, front, back, top and bottom, or none.
    public var faceAttributeSets: [Q3AttributeSet?]

    public init(origin: Q3Point3D = .zero, orientation: Q3Vector3D = Q3Vector3D(0, 1, 0),
                majorAxis: Q3Vector3D = Q3Vector3D(0, 0, 1), minorAxis: Q3Vector3D = Q3Vector3D(1, 0, 0),
                faceAttributeSets: [Q3AttributeSet?] = []) {
        self.origin = origin
        self.orientation = orientation
        self.majorAxis = majorAxis
        self.minorAxis = minorAxis
        self.faceAttributeSets = faceAttributeSets
    }

    public static var geometryType: Q3ObjectType { .box }
    public var attributeSets: [Q3AttributeSet?] { faceAttributeSets }
    public func duplicated() -> Self {
        var copy = self
        copy.faceAttributeSets = duplicate(faceAttributeSets)
        return copy
    }

    /// Six quads as Quesa's `e3geom_box_create_face` makes them: corners origin, +major, +major+minor, +minor; UVs
    /// from the major and minor edges; the normal the side of the orientation given.
    public func decompose(_ context: Q3DecompositionContext) -> Q3Decomposition {
        var d = Q3Decomposition(.triangles)
        func face(_ index: Int, _ o: Q3Point3D, _ facing: Q3Vector3D, _ major: Q3Vector3D, _ minor: Q3Vector3D) {
            var normal = Q3Math.cross(major, minor)
            var triangles = [[0, 1, 2], [0, 2, 3]]
            if Q3Math.dot(normal, facing) < 1e-7 {
                triangles = [[0, 2, 1], [0, 3, 2]]
                normal = -normal
            }
            normal = Q3Math.normalize(normal)
            let corners = [o, o + major, o + major + minor, o + minor]
            let uvs = [Q3Param2D(0, 0), Q3Param2D(1, 0), Q3Param2D(1, 1), Q3Param2D(0, 1)]
            let base = d.points.count
            for i in 0..<4 { d.add(corners[i], Q3VertexValues(normal: normal, uv: uvs[i])) }
            let set = index < faceAttributeSets.count ? faceAttributeSets[index] : nil
            for t in triangles { d.addPrimitive(t.map { base + $0 }, face: set) }
        }
        let o = origin, up = orientation, major = majorAxis, minor = minorAxis
        face(0, o, -minor, major, up)
        face(1, o + major + minor, minor, -major, up)
        face(2, o + major, major, minor, up)
        face(3, o + minor, -major, -minor, up)
        face(4, o + major + up, up, minor, -major)
        face(5, o + major + minor, -up, -minor, -major)
        return d
    }
}

/// `TQ3TriGridData`: rows and columns of vertices from the lower left, two triangles a cell.
public struct Q3TriGridData: Q3GeometryData {
    public var numRows: Int
    public var numColumns: Int
    public var vertices: [Q3Vertex3D]
    /// One for each triangle, `2 · (rows − 1) · (columns − 1)`, or none.
    public var facetAttributeSets: [Q3AttributeSet?]

    public init(numRows: Int, numColumns: Int, vertices: [Q3Vertex3D], facetAttributeSets: [Q3AttributeSet?] = []) {
        self.numRows = numRows
        self.numColumns = numColumns
        self.vertices = vertices
        self.facetAttributeSets = facetAttributeSets
    }

    public static var geometryType: Q3ObjectType { .triGrid }
    public var attributeSets: [Q3AttributeSet?] { vertices.map(\.attributeSet) + facetAttributeSets }
    public func duplicated() -> Self {
        Q3TriGridData(numRows: numRows, numColumns: numColumns, vertices: vertices.map(duplicate),
                      facetAttributeSets: duplicate(facetAttributeSets))
    }

    /// The diagonal alternates column by column, as Quesa cuts the grid.
    public func decompose(_ context: Q3DecompositionContext) -> Q3Decomposition {
        var d = Q3Decomposition(.triangles)
        guard numRows >= 2, numColumns >= 2, vertices.count >= numRows * numColumns else { return d }
        for vertex in vertices.prefix(numRows * numColumns) { d.add(vertex.point, Q3VertexValues(vertex.attributeSet)) }
        var facet = 0
        for row in 0 ..< numRows - 1 {
            for column in 0 ..< numColumns - 1 {
                let v = row * numColumns + column, odd = column & 1 != 0
                for triangle in [[v, v + 1 + (odd ? numColumns : 0), v + numColumns],
                                 [v + (odd ? 0 : numColumns), v + 1, v + numColumns + 1]] {
                    d.addPrimitive(triangle, face: facet < facetAttributeSets.count ? facetAttributeSets[facet] : nil)
                    facet += 1
                }
            }
        }
        return d
    }
}

// MARK: - TriMesh

/// `TQ3TriMeshAttributeData`: one attribute for each triangle, edge or point.
public struct Q3TriMeshAttributeData {
    public var attributeType: Q3AttributeType
    public var values: [Q3Attribute]
    /// `attributeUseArray`: which elements have the attribute; nil for all of them.
    public var isUsed: [Bool]?

    public init(attributeType: Q3AttributeType, values: [Q3Attribute], isUsed: [Bool]? = nil) {
        self.attributeType = attributeType
        self.values = values
        self.isUsed = isUsed
    }

    public func value(at index: Int) -> Q3Attribute? {
        guard index < values.count, isUsed.map({ index < $0.count && $0[index] }) ?? true else { return nil }
        return values[index]
    }
}

/// `TQ3TriMeshEdgeData`.
public struct Q3TriMeshEdge: Hashable, Sendable {
    public var pointIndices: SIMD2<Int>
    /// `kQ3ArrayIndexNULL` (−1) where the edge has no triangle.
    public var triangleIndices: SIMD2<Int>

    public init(pointIndices: SIMD2<Int>, triangleIndices: SIMD2<Int> = SIMD2(-1, -1)) {
        self.pointIndices = pointIndices
        self.triangleIndices = triangleIndices
    }
}

/// `TQ3TriMeshData`: points and triangles, with attributes as arrays rather than attribute sets.
public struct Q3TriMeshData: Q3GeometryData {
    public var triangles: [SIMD3<Int>]
    public var triangleAttributeTypes: [Q3TriMeshAttributeData]
    public var edges: [Q3TriMeshEdge]
    public var edgeAttributeTypes: [Q3TriMeshAttributeData]
    public var points: [Q3Point3D]
    public var vertexAttributeTypes: [Q3TriMeshAttributeData]
    public var bBox: Q3BoundingBox

    public init(triangles: [SIMD3<Int>], triangleAttributeTypes: [Q3TriMeshAttributeData] = [], edges: [Q3TriMeshEdge] = [],
                edgeAttributeTypes: [Q3TriMeshAttributeData] = [], points: [Q3Point3D],
                vertexAttributeTypes: [Q3TriMeshAttributeData] = [], bBox: Q3BoundingBox? = nil) {
        self.triangles = triangles
        self.triangleAttributeTypes = triangleAttributeTypes
        self.edges = edges
        self.edgeAttributeTypes = edgeAttributeTypes
        self.points = points
        self.vertexAttributeTypes = vertexAttributeTypes
        self.bBox = bBox ?? Q3BoundingBox(points: points)
    }

    public static var geometryType: Q3ObjectType { .triMesh }
    public func duplicated() -> Self { self }

    /// The shaders its attribute arrays hold are counted by the attribute values, not the mesh.
    public func decompose(_ context: Q3DecompositionContext) -> Q3Decomposition {
        var d = Q3Decomposition(.triangles)
        for (i, point) in points.enumerated() {
            var values = Q3VertexValues()
            for array in vertexAttributeTypes where array.attributeType != .shadingUV {
                if let value = array.value(at: i) { values.apply(value) }
            }
            if values.uv == nil, let shading = vertexAttributeTypes.first(where: { $0.attributeType == .shadingUV })?.value(at: i) {
                values.apply(shading)
            }
            d.add(point, values)
        }
        let hasFaceAttributes = triangleAttributeTypes.contains { $0.attributeType != .normal }
        for (t, triangle) in triangles.enumerated() {
            guard (0..<3).allSatisfy({ triangle[$0] >= 0 && triangle[$0] < points.count }) else { continue }
            var face: Q3AttributeSet?
            var normal: Q3Vector3D?
            for array in triangleAttributeTypes {
                guard let value = array.value(at: t) else { continue }
                if case .normal(let n) = value {
                    normal = n
                } else if hasFaceAttributes {
                    if face == nil { face = Q3AttributeSet() }
                    face?.add(value)
                }
            }
            d.addPrimitive([triangle.x, triangle.y, triangle.z], face: face, normal: normal)
        }
        return d
    }

    /// What Quesa's `Q3TriMesh_New` and `Q3TriMesh_SetData` check: a triangle or edge naming a point the mesh
    /// hasn't fails, and an edge naming a triangle it hasn't loses that triangle, posting
    /// `Q3Warning.triMeshTriangleIndexOutOfBounds` once.
    public func validated() throws(Q3Error) -> Q3TriMeshData {
        let points = 0..<self.points.count
        for triangle in triangles where !(0..<3).allSatisfy({ points.contains(triangle[$0]) }) {
            throw .triMeshPointIndexOutOfRange
        }
        var copy = self
        var warned = false
        for e in copy.edges.indices {
            guard points.contains(edges[e].pointIndices.x), points.contains(edges[e].pointIndices.y) else {
                throw .triMeshPointIndexOutOfRange
            }
            for side in 0..<2 {
                let t = edges[e].triangleIndices[side]
                guard t != -1, !triangles.indices.contains(t) else { continue }
                if !warned {
                    Q3ErrorManager.post(.triMeshTriangleIndexOutOfBounds)
                    warned = true
                }
                copy.edges[e].triangleIndices[side] = -1
            }
        }
        return copy
    }
}

// MARK: - Mesh and polyhedron

/// A Mesh: QuickDraw 3D's editable polygonal mesh, as its vertices, faces of one or more contours, and corners.
public struct Q3MeshData: Q3GeometryData {

    public struct Face {
        /// Vertex indices; the first contour is the outline, the rest holes.
        public var contours: [[Int]]
        public var attributeSet: Q3AttributeSet?

        public init(contours: [[Int]], attributeSet: Q3AttributeSet? = nil) {
            self.contours = contours
            self.attributeSet = attributeSet
        }
    }

    /// A vertex's attributes on particular faces, over its own.
    public struct Corner {
        public var vertex: Int
        public var faces: [Int]
        public var attributeSet: Q3AttributeSet?

        public init(vertex: Int, faces: [Int], attributeSet: Q3AttributeSet?) {
            self.vertex = vertex
            self.faces = faces
            self.attributeSet = attributeSet
        }
    }

    public var vertices: [Q3Vertex3D]
    public var faces: [Face]
    public var corners: [Corner]
    /// The attribute sets of edges that have one, by the indices of the edge's vertices, the lower first.
    public var edgeAttributeSets: [SIMD2<Int>: Q3AttributeSet]

    public init(vertices: [Q3Vertex3D], faces: [Face], corners: [Corner] = [],
                edgeAttributeSets: [SIMD2<Int>: Q3AttributeSet] = [:]) {
        self.vertices = vertices
        self.faces = faces
        self.corners = corners
        self.edgeAttributeSets = edgeAttributeSets
    }

    public static var geometryType: Q3ObjectType { .mesh }
    public var attributeSets: [Q3AttributeSet?] {
        vertices.map(\.attributeSet) + faces.map(\.attributeSet) + corners.map(\.attributeSet)
            + edgeAttributeSets.values.map { $0 }
    }
    public func duplicated() -> Self {
        Q3MeshData(vertices: vertices.map(duplicate),
                   faces: faces.map { Face(contours: $0.contours, attributeSet: duplicate($0.attributeSet)) },
                   corners: corners.map { Corner(vertex: $0.vertex, faces: $0.faces, attributeSet: duplicate($0.attributeSet)) },
                   edgeAttributeSets: edgeAttributeSets.mapValues { $0.duplicateSet() })
    }

    public func decompose(_ context: Q3DecompositionContext) -> Q3Decomposition {
        var d = Q3Decomposition(.triangles)
        var cornerSets: [Int: [Int: Q3AttributeSet]] = [:]
        for corner in corners {
            guard let set = corner.attributeSet else { continue }
            for face in corner.faces { cornerSets[face, default: [:]][corner.vertex] = set }
        }
        for (f, face) in faces.enumerated() {
            let contours = face.contours.map { contour in
                contour.filter { $0 >= 0 && $0 < vertices.count }.map { index -> Q3Vertex3D in
                    var vertex = vertices[index]
                    if let corner = cornerSets[f]?[index] { vertex.attributeSet = corner.inheriting(from: vertex.attributeSet) }
                    return vertex
                }
            }
            d.addPolygon(contours, face: face.attributeSet)
        }
        return d
    }
}

/// `TQ3PolyhedronData`.
public struct Q3PolyhedronData: Q3GeometryData {

    /// `TQ3PolyhedronTriangleData`.
    public struct Triangle {
        public var vertexIndices: SIMD3<Int>
        /// `TQ3PolyhedronEdge`: which edges draw, a mask of 01, 12 and 20.
        public var edgeFlag: UInt32
        public var attributeSet: Q3AttributeSet?

        public init(vertexIndices: SIMD3<Int>, edgeFlag: UInt32 = 7, attributeSet: Q3AttributeSet? = nil) {
            self.vertexIndices = vertexIndices
            self.edgeFlag = edgeFlag
            self.attributeSet = attributeSet
        }
    }

    /// `TQ3PolyhedronEdgeData`.
    public struct Edge {
        public var vertexIndices: SIMD2<Int>
        public var triangleIndices: SIMD2<Int>
        public var attributeSet: Q3AttributeSet?

        public init(vertexIndices: SIMD2<Int>, triangleIndices: SIMD2<Int>, attributeSet: Q3AttributeSet? = nil) {
            self.vertexIndices = vertexIndices
            self.triangleIndices = triangleIndices
            self.attributeSet = attributeSet
        }
    }

    public var vertices: [Q3Vertex3D]
    public var edges: [Edge]
    public var triangles: [Triangle]

    public init(vertices: [Q3Vertex3D], edges: [Edge] = [], triangles: [Triangle]) {
        self.vertices = vertices
        self.edges = edges
        self.triangles = triangles
    }

    public static var geometryType: Q3ObjectType { .polyhedron }
    public var attributeSets: [Q3AttributeSet?] {
        vertices.map(\.attributeSet) + edges.map(\.attributeSet) + triangles.map(\.attributeSet)
    }
    public func duplicated() -> Self {
        Q3PolyhedronData(
            vertices: vertices.map(duplicate),
            edges: edges.map { Edge(vertexIndices: $0.vertexIndices, triangleIndices: $0.triangleIndices, attributeSet: duplicate($0.attributeSet)) },
            triangles: triangles.map { Triangle(vertexIndices: $0.vertexIndices, edgeFlag: $0.edgeFlag, attributeSet: duplicate($0.attributeSet)) })
    }

    public func decompose(_ context: Q3DecompositionContext) -> Q3Decomposition {
        var d = Q3Decomposition(.triangles)
        for vertex in vertices { d.add(vertex.point, Q3VertexValues(vertex.attributeSet)) }
        for triangle in triangles where (0..<3).allSatisfy({ triangle.vertexIndices[$0] >= 0 && triangle.vertexIndices[$0] < vertices.count }) {
            d.addPrimitive([triangle.vertexIndices.x, triangle.vertexIndices.y, triangle.vertexIndices.z], face: triangle.attributeSet)
        }
        return d
    }
}

// MARK: - Conics and quadrics

/// `TQ3EllipseData`: an outline from u = `uMin` to `uMax`, from the major radius toward the minor.
public struct Q3EllipseData: Q3GeometryData {
    public var origin: Q3Point3D
    public var majorRadius: Q3Vector3D
    public var minorRadius: Q3Vector3D
    public var uMin: Float
    public var uMax: Float

    public init(origin: Q3Point3D = .zero, majorRadius: Q3Vector3D = Q3Vector3D(1, 0, 0),
                minorRadius: Q3Vector3D = Q3Vector3D(0, 1, 0), uMin: Float = 0, uMax: Float = 1) {
        self.origin = origin
        self.majorRadius = majorRadius
        self.minorRadius = minorRadius
        self.uMin = uMin
        self.uMax = uMax
    }

    public static var geometryType: Q3ObjectType { .ellipse }
    public func duplicated() -> Self { self }

    public func decompose(_ context: Q3DecompositionContext) -> Q3Decomposition {
        var d = Q3Decomposition(.lines)
        var u1 = uMax
        if u1 < uMin { u1 += 1 }
        let radius = max(context.worldLength(majorRadius), context.worldLength(minorRadius))
        let segments = max(context.segments(constant: context.subdivision.c1, length: 2 * .pi * radius) , 3)
        let count = max(Int((Float(segments) * (u1 - uMin)).rounded(.up)), 2)
        let indices = (0...count).map { i -> Int in
            let angle = 2 * Float.pi * (uMin + (u1 - uMin) * Float(i) / Float(count))
            return d.add(origin + majorRadius * q3cos(angle) + minorRadius * q3sin(angle))
        }
        for i in 0..<count { d.addPrimitive([indices[i], indices[i + 1]]) }
        return d
    }
}

/// The quadrics' shared fields, as SceneGraph's tessellator takes them.
protocol Q3QuadricData: Q3GeometryData {
    var surface: QuadricSurface { get }
    /// Face, top cap, bottom cap and interior cap sets, in `QuadricSurface.Part` order.
    var partSets: [Q3AttributeSet?] { get }
}

extension Q3QuadricData {

    public func decompose(_ context: Q3DecompositionContext) -> Q3Decomposition {
        let surface = surface
        let radius = max(context.worldLength(surface.majorRadius), context.worldLength(surface.minorRadius))
        let axis = max(radius, context.worldLength(surface.orientation))
        let u = context.segments(constant: context.subdivision.c1, length: 2 * .pi * radius)
        let v = context.segments(constant: context.subdivision.c2, length: .pi * axis)
        return Q3Decomposition(mesh: surface.makeMesh(uSegments: u, vSegments: v), parts: partSets)
    }

    public var attributeSets: [Q3AttributeSet?] { partSets }
}

/// `TQ3EndCap`.
public struct Q3EndCaps: OptionSet, Hashable, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
    public static let top = Q3EndCaps(rawValue: 1)
    public static let bottom = Q3EndCaps(rawValue: 2)
    public static let interior = Q3EndCaps(rawValue: 4)
}

/// `TQ3DiskData`.
public struct Q3DiskData: Q3QuadricData {
    public var origin: Q3Point3D
    public var majorRadius: Q3Vector3D
    public var minorRadius: Q3Vector3D
    public var uMin: Float = 0, uMax: Float = 1, vMin: Float = 0, vMax: Float = 1

    public init(origin: Q3Point3D = .zero, majorRadius: Q3Vector3D = Q3Vector3D(1, 0, 0), minorRadius: Q3Vector3D = Q3Vector3D(0, 1, 0)) {
        self.origin = origin
        self.majorRadius = majorRadius
        self.minorRadius = minorRadius
    }

    public static var geometryType: Q3ObjectType { .disk }
    public func duplicated() -> Self { self }
    var partSets: [Q3AttributeSet?] { [] }

    var surface: QuadricSurface {
        var s = QuadricSurface(.disk, origin: origin, orientation: Q3Math.cross(majorRadius, minorRadius), majorRadius: majorRadius)
        s.minorRadius = minorRadius
        s.uMin = uMin; s.uMax = uMax; s.vMin = vMin; s.vMax = vMax
        return s
    }
}

/// `TQ3EllipsoidData`.
public struct Q3EllipsoidData: Q3QuadricData {
    public var origin: Q3Point3D
    public var orientation: Q3Vector3D
    public var majorRadius: Q3Vector3D
    public var minorRadius: Q3Vector3D
    public var uMin: Float = 0, uMax: Float = 1, vMin: Float = 0, vMax: Float = 1
    public var caps: Q3EndCaps = []
    public var interiorAttributeSet: Q3AttributeSet?

    public init(origin: Q3Point3D = .zero, orientation: Q3Vector3D = Q3Vector3D(1, 0, 0),
                majorRadius: Q3Vector3D = Q3Vector3D(0, 1, 0), minorRadius: Q3Vector3D = Q3Vector3D(0, 0, 1)) {
        self.origin = origin
        self.orientation = orientation
        self.majorRadius = majorRadius
        self.minorRadius = minorRadius
    }

    public static var geometryType: Q3ObjectType { .ellipsoid }
    public func duplicated() -> Self {
        var copy = self
        copy.interiorAttributeSet = duplicate(interiorAttributeSet)
        return copy
    }
    var partSets: [Q3AttributeSet?] { [nil, nil, nil, interiorAttributeSet] }

    var surface: QuadricSurface {
        quadric(.ellipsoid, origin, orientation, majorRadius, minorRadius, (uMin, uMax, vMin, vMax), caps)
    }
}

/// `TQ3ConeData`.
public struct Q3ConeData: Q3QuadricData {
    public var origin: Q3Point3D
    public var orientation: Q3Vector3D
    public var majorRadius: Q3Vector3D
    public var minorRadius: Q3Vector3D
    public var uMin: Float = 0, uMax: Float = 1, vMin: Float = 0, vMax: Float = 1
    public var caps: Q3EndCaps = []
    public var interiorAttributeSet: Q3AttributeSet?
    public var faceAttributeSet: Q3AttributeSet?
    public var bottomAttributeSet: Q3AttributeSet?

    public init(origin: Q3Point3D = .zero, orientation: Q3Vector3D = Q3Vector3D(1, 0, 0),
                majorRadius: Q3Vector3D = Q3Vector3D(0, 1, 0), minorRadius: Q3Vector3D = Q3Vector3D(0, 0, 1)) {
        self.origin = origin
        self.orientation = orientation
        self.majorRadius = majorRadius
        self.minorRadius = minorRadius
    }

    public static var geometryType: Q3ObjectType { .cone }
    public func duplicated() -> Self {
        var copy = self
        copy.interiorAttributeSet = duplicate(interiorAttributeSet)
        copy.faceAttributeSet = duplicate(faceAttributeSet)
        copy.bottomAttributeSet = duplicate(bottomAttributeSet)
        return copy
    }
    var partSets: [Q3AttributeSet?] { [faceAttributeSet, nil, bottomAttributeSet, interiorAttributeSet] }

    var surface: QuadricSurface {
        quadric(.cone, origin, orientation, majorRadius, minorRadius, (uMin, uMax, vMin, vMax), caps)
    }
}

/// `TQ3CylinderData`.
public struct Q3CylinderData: Q3QuadricData {
    public var origin: Q3Point3D
    public var orientation: Q3Vector3D
    public var majorRadius: Q3Vector3D
    public var minorRadius: Q3Vector3D
    public var uMin: Float = 0, uMax: Float = 1, vMin: Float = 0, vMax: Float = 1
    public var caps: Q3EndCaps = []
    public var interiorAttributeSet: Q3AttributeSet?
    public var topAttributeSet: Q3AttributeSet?
    public var faceAttributeSet: Q3AttributeSet?
    public var bottomAttributeSet: Q3AttributeSet?

    public init(origin: Q3Point3D = .zero, orientation: Q3Vector3D = Q3Vector3D(1, 0, 0),
                majorRadius: Q3Vector3D = Q3Vector3D(0, 1, 0), minorRadius: Q3Vector3D = Q3Vector3D(0, 0, 1)) {
        self.origin = origin
        self.orientation = orientation
        self.majorRadius = majorRadius
        self.minorRadius = minorRadius
    }

    public static var geometryType: Q3ObjectType { .cylinder }
    public func duplicated() -> Self {
        var copy = self
        copy.interiorAttributeSet = duplicate(interiorAttributeSet)
        copy.topAttributeSet = duplicate(topAttributeSet)
        copy.faceAttributeSet = duplicate(faceAttributeSet)
        copy.bottomAttributeSet = duplicate(bottomAttributeSet)
        return copy
    }
    var partSets: [Q3AttributeSet?] { [faceAttributeSet, topAttributeSet, bottomAttributeSet, interiorAttributeSet] }

    var surface: QuadricSurface {
        quadric(.cylinder, origin, orientation, majorRadius, minorRadius, (uMin, uMax, vMin, vMax), caps)
    }
}

/// `TQ3TorusData`: the tube's cross-section is as high as the orientation is long and `ratio` times that wide.
public struct Q3TorusData: Q3QuadricData {
    public var origin: Q3Point3D
    public var orientation: Q3Vector3D
    public var majorRadius: Q3Vector3D
    public var minorRadius: Q3Vector3D
    public var ratio: Float
    public var uMin: Float = 0, uMax: Float = 1, vMin: Float = 0, vMax: Float = 1
    public var caps: Q3EndCaps = []
    public var interiorAttributeSet: Q3AttributeSet?

    public init(origin: Q3Point3D = .zero, orientation: Q3Vector3D = Q3Vector3D(1, 0, 0),
                majorRadius: Q3Vector3D = Q3Vector3D(0, 1, 0), minorRadius: Q3Vector3D = Q3Vector3D(0, 0, 1), ratio: Float = 1) {
        self.origin = origin
        self.orientation = orientation
        self.majorRadius = majorRadius
        self.minorRadius = minorRadius
        self.ratio = ratio
    }

    public static var geometryType: Q3ObjectType { .torus }
    public func duplicated() -> Self {
        var copy = self
        copy.interiorAttributeSet = duplicate(interiorAttributeSet)
        return copy
    }
    var partSets: [Q3AttributeSet?] { [nil, nil, nil, interiorAttributeSet] }

    var surface: QuadricSurface {
        quadric(.torus(ratio: ratio), origin, orientation, majorRadius, minorRadius, (uMin, uMax, vMin, vMax), caps)
    }
}

private func quadric(_ kind: QuadricSurface.Kind, _ origin: Q3Point3D, _ orientation: Q3Vector3D, _ major: Q3Vector3D,
                     _ minor: Q3Vector3D, _ ranges: (Float, Float, Float, Float), _ caps: Q3EndCaps) -> QuadricSurface {
    var s = QuadricSurface(kind, origin: origin, orientation: orientation, majorRadius: major)
    s.minorRadius = minor
    (s.uMin, s.uMax, s.vMin, s.vMax) = ranges
    s.caps = QuadricSurface.Caps(rawValue: caps.rawValue)
    return s
}

// MARK: - NURBS

/// `TQ3NURBCurveData`.
public struct Q3NURBCurveData: Q3GeometryData {
    public var order: Int
    public var controlPoints: [Q3RationalPoint4D]
    public var knots: [Float]

    public init(order: Int, controlPoints: [Q3RationalPoint4D], knots: [Float]) {
        self.order = order
        self.controlPoints = controlPoints
        self.knots = knots
    }

    public static var geometryType: Q3ObjectType { .nurbCurve }
    public func duplicated() -> Self { self }

    public func decompose(_ context: Q3DecompositionContext) -> Q3Decomposition {
        var d = Q3Decomposition(.lines)
        let curve = NURBSCurve(order: order, controlPoints: controlPoints, knots: knots)
        guard curve.isValid else { return d }
        let mesh = curve.makeMesh(segmentsPerSpan: nurbsSegments(context))
        let indices = mesh.positions.map { d.add($0) }
        for i in indices.indices.dropLast() { d.addPrimitive([indices[i], indices[i + 1]]) }
        return d
    }
}

/// `TQ3NURBPatchTrimCurveData`: a curve in the patch's (u, v) parameter space, its points' u and v multiplied by their
/// weights. A trim loop's curves run end to end, and what lies to their left is drawn.
public struct Q3NURBPatchTrimCurve: Hashable, Sendable {
    public var order: Int
    public var controlPoints: [Q3RationalPoint3D]
    public var knots: [Float]

    public init(order: Int, controlPoints: [Q3RationalPoint3D], knots: [Float]) {
        self.order = order
        self.controlPoints = controlPoints
        self.knots = knots
    }
}

/// `TQ3NURBPatchData`.
public struct Q3NURBPatchData: Q3GeometryData {
    public var uOrder: Int
    public var vOrder: Int
    public var numRows: Int
    public var numColumns: Int
    public var controlPoints: [Q3RationalPoint4D]
    public var uKnots: [Float]
    public var vKnots: [Float]
    public var trimLoops: [[Q3NURBPatchTrimCurve]]

    public init(uOrder: Int, vOrder: Int, numRows: Int, numColumns: Int, controlPoints: [Q3RationalPoint4D],
                uKnots: [Float], vKnots: [Float], trimLoops: [[Q3NURBPatchTrimCurve]] = []) {
        self.uOrder = uOrder
        self.vOrder = vOrder
        self.numRows = numRows
        self.numColumns = numColumns
        self.controlPoints = controlPoints
        self.uKnots = uKnots
        self.vKnots = vKnots
        self.trimLoops = trimLoops
    }

    public static var geometryType: Q3ObjectType { .nurbPatch }
    public func duplicated() -> Self { self }

    public func decompose(_ context: Q3DecompositionContext) -> Q3Decomposition {
        let patch = NURBSPatch(uOrder: uOrder, vOrder: vOrder, rows: numRows, columns: numColumns,
                               controlPoints: controlPoints, uKnots: uKnots, vKnots: vKnots,
                               trimLoops: trimLoops.map { loop in
                                   loop.map { NURBSCurve(order: $0.order, controlPoints: $0.controlPoints.map { SIMD4($0.x, $0.y, 0, $0.z) },
                                                         knots: $0.knots) }
                               })
        guard patch.isValid else { return Q3Decomposition(.triangles) }
        return Q3Decomposition(mesh: patch.makeMesh(segmentsPerSpan: nurbsSegments(context)))
    }
}

/// Segments a knot span: a constant style's count, else Quesa's look of eight.
private func nurbsSegments(_ context: Q3DecompositionContext) -> Int {
    if context.subdivision.method == .constant { return min(max(Int(context.subdivision.c1), 1), 64) }
    return 8
}

// MARK: - Markers

/// `TQ3Bitmap`: one bit a pixel.
public struct Q3Bitmap: Hashable, Sendable {
    public var image: [UInt8]
    public var width: Int
    public var height: Int
    public var rowBytes: Int
    public var bitOrder: Q3Endian

    public init(image: [UInt8], width: Int, height: Int, rowBytes: Int, bitOrder: Q3Endian = .big) {
        self.image = image
        self.width = width
        self.height = height
        self.rowBytes = rowBytes
        self.bitOrder = bitOrder
    }

    /// Whether the pixel's bit is set: a row's first pixel is its first byte's high bit in big-endian bit order,
    /// and its low bit in little-endian. Pixels outside the bitmap are clear.
    public func contains(x: Int, y: Int) -> Bool {
        guard x >= 0, y >= 0, x < width, y < height else { return false }
        let at = y * rowBytes + x / 8
        guard at < image.count else { return false }
        let bit = bitOrder == .big ? 7 - x % 8 : x % 8
        return image[at] >> bit & 1 == 1
    }
}

/// `TQ3MarkerData`: a bitmap drawn facing the viewer at a point, offset in pixels.
public struct Q3MarkerData: Q3GeometryData {
    public var location: Q3Point3D
    public var xOffset: Int
    public var yOffset: Int
    public var bitmap: Q3Bitmap

    public init(location: Q3Point3D, xOffset: Int = 0, yOffset: Int = 0, bitmap: Q3Bitmap) {
        self.location = location
        self.xOffset = xOffset
        self.yOffset = yOffset
        self.bitmap = bitmap
    }

    public static var geometryType: Q3ObjectType { .marker }
    public func duplicated() -> Self { self }

    /// Its place, as a point. The interactive renderer draws its image instead, screen-aligned.
    public func decompose(_ context: Q3DecompositionContext) -> Q3Decomposition {
        Q3PointData(point: location).decompose(context)
    }
}

/// `TQ3PixmapMarkerData`. Its image is bytes of its own, or a storage object's, as QuickDraw 3D's `TQ3StoragePixmap`
/// holds it: a storage's bytes are read whenever the image is, so a program that changes the storage changes the
/// marker.
public struct Q3PixmapMarkerData: Q3GeometryData {
    public var position: Q3Point3D
    public var xOffset: Int
    public var yOffset: Int

    /// The storage the image is read from, if it has one. The marker holds a reference to it.
    public private(set) var storage: Q3Storage?

    private var ownPixmap: Q3StoragePixmap

    /// The pixmap, its image the storage's bytes when it has one. Setting it drops the storage.
    public var pixmap: Q3StoragePixmap {
        get { storage.map(ownPixmap.reading) ?? ownPixmap }
        set {
            storage = nil
            ownPixmap = newValue
        }
    }

    public init(position: Q3Point3D, xOffset: Int = 0, yOffset: Int = 0, pixmap: Q3StoragePixmap) {
        self.position = position
        self.xOffset = xOffset
        self.yOffset = yOffset
        ownPixmap = pixmap
    }

    /// A marker whose image is read from a storage; `pixmap`'s own image is unused.
    public init(position: Q3Point3D, xOffset: Int = 0, yOffset: Int = 0, pixmap: Q3StoragePixmap, storage: Q3Storage) {
        self.init(position: position, xOffset: xOffset, yOffset: yOffset, pixmap: pixmap)
        setPixmap(pixmap, storage: storage)
    }

    /// The image read from a storage from now on, laid out as `pixmap` says; its own image is unused.
    public mutating func setPixmap(_ pixmap: Q3StoragePixmap, storage newStorage: Q3Storage) {
        ownPixmap = pixmap
        ownPixmap.image = []
        storage = newStorage
    }

    public static var geometryType: Q3ObjectType { .pixmapMarker }
    public var heldObjects: [Q3SharedObject] { storage.map { [$0] } ?? [] }

    /// A copy holds a copy of the image, not the storage.
    public func duplicated() -> Self {
        Q3PixmapMarkerData(position: position, xOffset: xOffset, yOffset: yOffset, pixmap: pixmap)
    }

    /// Its place, as a point. The interactive renderer draws its image instead, screen-aligned.
    public func decompose(_ context: Q3DecompositionContext) -> Q3Decomposition {
        Q3PointData(point: position).decompose(context)
    }
}

extension Q3GeometryObject where Data == Q3PixmapMarkerData {

    /// The storage holding the image, for `Q3PixmapMarker_GetPixmap`: its storage, or a memory storage made from
    /// its bytes, which it reads from afterwards, so changes made to it show.
    public func imageStorage() -> Q3Storage {
        if let storage = data.storage { return storage }
        let pixmap = data.pixmap
        let made = Q3MemoryStorage(pixmap.image)
        data.setPixmap(pixmap, storage: made)
        made.dispose()
        return made
    }
}
