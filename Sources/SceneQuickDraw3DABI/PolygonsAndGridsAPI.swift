// QD3DGeometry.h: general polygons, polyhedra and trigrids.
//
// Their data crosses as GeometryAPI.swift's does: `GetData` allocates the arrays it hands out and adds a reference
// to each attribute set in them; `EmptyData` frees the arrays, gives up the references and zeroes the struct.

import CQuickDraw3D
import SceneQuickDraw3D

private func vertices(_ base: UnsafePointer<TQ3Vertex3D>?, _ count: TQ3Uns32) throws(Q3Error) -> [Q3Vertex3D] {
    var vertices: [Q3Vertex3D] = []
    for vertex in elements(base, count) { vertices.append(try Q3Vertex3D(vertex)) }
    return vertices
}

/// Gives up the references to the vertices' sets and frees the array.
private func freeVertices(_ base: UnsafeMutablePointer<TQ3Vertex3D>, _ count: TQ3Uns32) {
    if unsafeBitCast(base, to: UInt.self) != 0 {
        for vertex in elements(base, count) { dispose(vertex.attributeSet) }
    }
    free(base)
}

// MARK: - General polygon

private func generalPolygon(_ data: TQ3GeneralPolygonData) throws(Q3Error) -> (Q3GeneralPolygonData, Q3AttributeSet?) {
    var contours: [[Q3Vertex3D]] = []
    for contour in elements(data.contours, data.numContours) {
        contours.append(try vertices(contour.vertices, contour.numVertices))
    }
    return (Q3GeneralPolygonData(contours: contours, shapeHint: try enumValue(data.shapeHint.rawValue)),
            try setObject(data.generalPolygonAttributeSet))
}

/// A contour's vertex: `kQ3ErrorParameterOutOfRange` for one the polygon doesn't have.
private func contourVertex(_ data: Q3GeneralPolygonData, _ contourIndex: TQ3Uns32,
                           _ pointIndex: TQ3Uns32) throws(Q3Error) -> (contour: Int, point: Int) {
    let contour = try checked(contourIndex, below: data.contours.count)
    return (contour, try checked(pointIndex, below: data.contours[contour].count))
}

@c @implementation
public func Q3GeneralPolygon_New(_ generalPolygonData: UnsafePointer<TQ3GeneralPolygonData>) -> TQ3GeometryObject? {
    newGeometry { () throws(Q3Error) in try generalPolygon(generalPolygonData.pointee) }
}

@c @implementation
public func Q3GeneralPolygon_Submit(_ generalPolygonData: UnsafePointer<TQ3GeneralPolygonData>,
                                    _ view: TQ3ViewObject) -> TQ3Status {
    submitGeometry(view) { () throws(Q3Error) in try generalPolygon(generalPolygonData.pointee) }
}

@c @implementation
public func Q3GeneralPolygon_SetData(_ generalPolygon: TQ3GeometryObject,
                                     _ generalPolygonData: UnsafePointer<TQ3GeneralPolygonData>) -> TQ3Status {
    setData(generalPolygon) { () throws(Q3Error) in try SceneQuickDraw3DABI.generalPolygon(generalPolygonData.pointee) }
}

@c @implementation
public func Q3GeneralPolygon_GetData(_ polygon: TQ3GeometryObject,
                                     _ generalPolygonData: UnsafeMutablePointer<TQ3GeneralPolygonData>) -> TQ3Status {
    getData(polygon, Q3GeneralPolygonData.self) { data, set in
        let contours = data.contours.map {
            TQ3GeneralPolygonContourData(numVertices: TQ3Uns32($0.count), vertices: allocate($0.map(TQ3Vertex3D.init)))
        }
        generalPolygonData.pointee = TQ3GeneralPolygonData(
            numContours: TQ3Uns32(contours.count), contours: allocateIfAny(contours),
            shapeHint: TQ3GeneralPolygonShapeHint(rawValue: data.shapeHint.rawValue),
            generalPolygonAttributeSet: cSet(set))
    }
}

@c @implementation
public func Q3GeneralPolygon_EmptyData(_ generalPolygonData: UnsafeMutablePointer<TQ3GeneralPolygonData>) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    let data = generalPolygonData.pointee
    if let contours = data.contours {
        for contour in elements(contours, data.numContours) { freeVertices(contour.vertices, contour.numVertices) }
        contours.deallocate()
    }
    dispose(data.generalPolygonAttributeSet)
    zero(generalPolygonData)
    return kQ3Success
}

@c @implementation
public func Q3GeneralPolygon_GetVertexPosition(_ generalPolygon: TQ3GeometryObject, _ contourIndex: TQ3Uns32,
                                               _ pointIndex: TQ3Uns32,
                                               _ position: UnsafeMutablePointer<TQ3Point3D>) -> TQ3Status {
    read(generalPolygon, Q3GeneralPolygonData.self) { data throws(Q3Error) in
        let (contour, point) = try contourVertex(data, contourIndex, pointIndex)
        position.pointee = TQ3Point3D(data.contours[contour][point].point)
    }
}

@c @implementation
public func Q3GeneralPolygon_SetVertexPosition(_ generalPolygon: TQ3GeometryObject, _ contourIndex: TQ3Uns32,
                                               _ pointIndex: TQ3Uns32,
                                               _ position: UnsafePointer<TQ3Point3D>) -> TQ3Status {
    change(generalPolygon, Q3GeneralPolygonData.self) { data throws(Q3Error) in
        let (contour, point) = try contourVertex(data, contourIndex, pointIndex)
        data.contours[contour][point].point = position.pointee.q3
    }
}

@c @implementation
public func Q3GeneralPolygon_GetVertexAttributeSet(_ generalPolygon: TQ3GeometryObject, _ contourIndex: TQ3Uns32,
                                                   _ pointIndex: TQ3Uns32,
                                                   _ attributeSet: UnsafeMutablePointer<TQ3AttributeSet?>) -> TQ3Status {
    read(generalPolygon, Q3GeneralPolygonData.self) { data throws(Q3Error) in
        let (contour, point) = try contourVertex(data, contourIndex, pointIndex)
        attributeSet.pointee = cSet(data.contours[contour][point].attributeSet)
    }
}

@c @implementation
public func Q3GeneralPolygon_SetVertexAttributeSet(_ generalPolygon: TQ3GeometryObject, _ contourIndex: TQ3Uns32,
                                                   _ pointIndex: TQ3Uns32,
                                                   _ attributeSet: TQ3AttributeSet?) -> TQ3Status {
    change(generalPolygon, Q3GeneralPolygonData.self) { data throws(Q3Error) in
        let (contour, point) = try contourVertex(data, contourIndex, pointIndex)
        data.contours[contour][point].attributeSet = try setObject(attributeSet)
    }
}

@c @implementation
public func Q3GeneralPolygon_SetShapeHint(_ generalPolygon: TQ3GeometryObject,
                                          _ shapeHint: TQ3GeneralPolygonShapeHint) -> TQ3Status {
    change(generalPolygon, Q3GeneralPolygonData.self) { data throws(Q3Error) in
        data.shapeHint = try enumValue(shapeHint.rawValue)
    }
}

@c @implementation
public func Q3GeneralPolygon_GetShapeHint(_ generalPolygon: TQ3GeometryObject,
                                          _ shapeHint: UnsafeMutablePointer<TQ3GeneralPolygonShapeHint>) -> TQ3Status {
    read(generalPolygon, Q3GeneralPolygonData.self) {
        shapeHint.pointee = TQ3GeneralPolygonShapeHint(rawValue: $0.shapeHint.rawValue)
    }
}

// MARK: - Polyhedron

extension Q3PolyhedronData.Edge {
    init(_ edge: TQ3PolyhedronEdgeData) throws(Q3Error) {
        self.init(vertexIndices: SIMD2(index(edge.vertexIndices.0), index(edge.vertexIndices.1)),
                  triangleIndices: SIMD2(index(edge.triangleIndices.0), index(edge.triangleIndices.1)),
                  attributeSet: try setObject(edge.edgeAttributeSet))
    }
}

extension TQ3PolyhedronEdgeData {
    /// The edge, with a reference to its attribute set.
    init(_ edge: Q3PolyhedronData.Edge) {
        self.init(vertexIndices: (cIndex(edge.vertexIndices.x), cIndex(edge.vertexIndices.y)),
                  triangleIndices: (cIndex(edge.triangleIndices.x), cIndex(edge.triangleIndices.y)),
                  edgeAttributeSet: cSet(edge.attributeSet))
    }
}

extension Q3PolyhedronData.Triangle {
    init(_ triangle: TQ3PolyhedronTriangleData) throws(Q3Error) {
        self.init(vertexIndices: SIMD3(index(triangle.vertexIndices.0), index(triangle.vertexIndices.1),
                                       index(triangle.vertexIndices.2)),
                  edgeFlag: triangle.edgeFlag, attributeSet: try setObject(triangle.triangleAttributeSet))
    }
}

extension TQ3PolyhedronTriangleData {
    /// The triangle, with a reference to its attribute set.
    init(_ triangle: Q3PolyhedronData.Triangle) {
        self.init(vertexIndices: (cIndex(triangle.vertexIndices.x), cIndex(triangle.vertexIndices.y),
                                  cIndex(triangle.vertexIndices.z)),
                  edgeFlag: triangle.edgeFlag, triangleAttributeSet: cSet(triangle.attributeSet))
    }
}

private func polyhedron(_ data: TQ3PolyhedronData) throws(Q3Error) -> (Q3PolyhedronData, Q3AttributeSet?) {
    var edges: [Q3PolyhedronData.Edge] = []
    for edge in elements(data.edges, data.numEdges) { edges.append(try Q3PolyhedronData.Edge(edge)) }
    var triangles: [Q3PolyhedronData.Triangle] = []
    for triangle in elements(data.triangles, data.numTriangles) { triangles.append(try Q3PolyhedronData.Triangle(triangle)) }
    return (Q3PolyhedronData(vertices: try vertices(data.vertices, data.numVertices), edges: edges, triangles: triangles),
            try setObject(data.polyhedronAttributeSet))
}

@c @implementation
public func Q3Polyhedron_New(_ polyhedronData: UnsafePointer<TQ3PolyhedronData>) -> TQ3GeometryObject? {
    newGeometry { () throws(Q3Error) in try polyhedron(polyhedronData.pointee) }
}

@c @implementation
public func Q3Polyhedron_Submit(_ polyhedronData: UnsafePointer<TQ3PolyhedronData>, _ view: TQ3ViewObject) -> TQ3Status {
    submitGeometry(view) { () throws(Q3Error) in try polyhedron(polyhedronData.pointee) }
}

@c @implementation
public func Q3Polyhedron_SetData(_ polyhedron: TQ3GeometryObject,
                                 _ polyhedronData: UnsafePointer<TQ3PolyhedronData>) -> TQ3Status {
    setData(polyhedron) { () throws(Q3Error) in try SceneQuickDraw3DABI.polyhedron(polyhedronData.pointee) }
}

@c @implementation
public func Q3Polyhedron_GetData(_ polyhedron: TQ3GeometryObject,
                                 _ polyhedronData: UnsafeMutablePointer<TQ3PolyhedronData>) -> TQ3Status {
    getData(polyhedron, Q3PolyhedronData.self) { data, set in
        polyhedronData.pointee = TQ3PolyhedronData(
            numVertices: TQ3Uns32(data.vertices.count), vertices: allocateIfAny(data.vertices.map(TQ3Vertex3D.init)),
            numEdges: TQ3Uns32(data.edges.count), edges: allocateIfAny(data.edges.map(TQ3PolyhedronEdgeData.init)),
            numTriangles: TQ3Uns32(data.triangles.count),
            triangles: allocate(data.triangles.map(TQ3PolyhedronTriangleData.init)),
            polyhedronAttributeSet: cSet(set))
    }
}

@c @implementation
public func Q3Polyhedron_EmptyData(_ polyhedronData: UnsafeMutablePointer<TQ3PolyhedronData>) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    let data = polyhedronData.pointee
    if let vertices = data.vertices {
        for vertex in elements(vertices, data.numVertices) { dispose(vertex.attributeSet) }
        vertices.deallocate()
    }
    if let edges = data.edges {
        for edge in elements(edges, data.numEdges) { dispose(edge.edgeAttributeSet) }
        edges.deallocate()
    }
    if unsafeBitCast(data.triangles, to: UInt.self) != 0 {
        for triangle in elements(data.triangles, data.numTriangles) { dispose(triangle.triangleAttributeSet) }
    }
    free(data.triangles)
    dispose(data.polyhedronAttributeSet)
    zero(polyhedronData)
    return kQ3Success
}

@c @implementation
public func Q3Polyhedron_GetVertexPosition(_ polyhedron: TQ3GeometryObject, _ index: TQ3Uns32,
                                           _ point: UnsafeMutablePointer<TQ3Point3D>) -> TQ3Status {
    read(polyhedron, Q3PolyhedronData.self) { data throws(Q3Error) in
        point.pointee = TQ3Point3D(data.vertices[try checked(index, below: data.vertices.count)].point)
    }
}

@c @implementation
public func Q3Polyhedron_SetVertexPosition(_ polyhedron: TQ3GeometryObject, _ index: TQ3Uns32,
                                           _ point: UnsafePointer<TQ3Point3D>) -> TQ3Status {
    change(polyhedron, Q3PolyhedronData.self) { data throws(Q3Error) in
        data.vertices[try checked(index, below: data.vertices.count)].point = point.pointee.q3
    }
}

@c @implementation
public func Q3Polyhedron_GetVertexAttributeSet(_ polyhedron: TQ3GeometryObject, _ index: TQ3Uns32,
                                               _ attributeSet: UnsafeMutablePointer<TQ3AttributeSet?>) -> TQ3Status {
    read(polyhedron, Q3PolyhedronData.self) { data throws(Q3Error) in
        try getVertexAttributeSet(data.vertices, index, attributeSet)
    }
}

@c @implementation
public func Q3Polyhedron_SetVertexAttributeSet(_ polyhedron: TQ3GeometryObject, _ index: TQ3Uns32,
                                               _ attributeSet: TQ3AttributeSet?) -> TQ3Status {
    change(polyhedron, Q3PolyhedronData.self) { data throws(Q3Error) in
        try setVertexAttributeSet(&data.vertices, index, attributeSet)
    }
}

/// Writes the edge, with a reference to its attribute set that the caller disposes of.
@c @implementation
public func Q3Polyhedron_GetEdgeData(_ polyhedron: TQ3GeometryObject, _ edgeIndex: TQ3Uns32,
                                     _ edgeData: UnsafeMutablePointer<TQ3PolyhedronEdgeData>) -> TQ3Status {
    read(polyhedron, Q3PolyhedronData.self) { data throws(Q3Error) in
        edgeData.pointee = TQ3PolyhedronEdgeData(data.edges[try checked(edgeIndex, below: data.edges.count)])
    }
}

@c @implementation
public func Q3Polyhedron_SetEdgeData(_ polyhedron: TQ3GeometryObject, _ edgeIndex: TQ3Uns32,
                                     _ edgeData: UnsafePointer<TQ3PolyhedronEdgeData>) -> TQ3Status {
    change(polyhedron, Q3PolyhedronData.self) { data throws(Q3Error) in
        let edge = try checked(edgeIndex, below: data.edges.count)
        data.edges[edge] = try Q3PolyhedronData.Edge(edgeData.pointee)
    }
}

/// Writes the triangle, with a reference to its attribute set that the caller disposes of.
@c @implementation
public func Q3Polyhedron_GetTriangleData(_ polyhedron: TQ3GeometryObject, _ triangleIndex: TQ3Uns32,
                                         _ triangleData: UnsafeMutablePointer<TQ3PolyhedronTriangleData>) -> TQ3Status {
    read(polyhedron, Q3PolyhedronData.self) { data throws(Q3Error) in
        triangleData.pointee = TQ3PolyhedronTriangleData(
            data.triangles[try checked(triangleIndex, below: data.triangles.count)])
    }
}

@c @implementation
public func Q3Polyhedron_SetTriangleData(_ polyhedron: TQ3GeometryObject, _ triangleIndex: TQ3Uns32,
                                         _ triangleData: UnsafePointer<TQ3PolyhedronTriangleData>) -> TQ3Status {
    change(polyhedron, Q3PolyhedronData.self) { data throws(Q3Error) in
        let triangle = try checked(triangleIndex, below: data.triangles.count)
        data.triangles[triangle] = try Q3PolyhedronData.Triangle(triangleData.pointee)
    }
}

// MARK: - TriGrid

/// A trigrid's triangles: two a cell.
private func facets(rows: Int, columns: Int) -> Int { 2 * max(rows - 1, 0) * max(columns - 1, 0) }

private func triGrid(_ data: TQ3TriGridData) throws(Q3Error) -> (Q3TriGridData, Q3AttributeSet?) {
    let rows = Int(data.numRows), columns = Int(data.numColumns)
    var facetSets: [Q3AttributeSet?] = []
    if let sets = data.facetAttributeSet {
        for set in elements(sets, TQ3Uns32(facets(rows: rows, columns: columns))) { facetSets.append(try setObject(set)) }
    }
    return (Q3TriGridData(numRows: rows, numColumns: columns,
                          vertices: try vertices(data.vertices, TQ3Uns32(rows * columns)),
                          facetAttributeSets: facetSets),
            try setObject(data.triGridAttributeSet))
}

/// The vertex at a row and column: `kQ3ErrorParameterOutOfRange` for one the grid doesn't have.
private func gridVertex(_ data: Q3TriGridData, _ rowIndex: TQ3Uns32, _ columnIndex: TQ3Uns32) throws(Q3Error) -> Int {
    let vertex = try checked(rowIndex, below: data.numRows) * data.numColumns + checked(columnIndex, below: data.numColumns)
    guard vertex < data.vertices.count else { throw .parameterOutOfRange }
    return vertex
}

@c @implementation
public func Q3TriGrid_New(_ triGridData: UnsafePointer<TQ3TriGridData>) -> TQ3GeometryObject? {
    newGeometry { () throws(Q3Error) in try triGrid(triGridData.pointee) }
}

@c @implementation
public func Q3TriGrid_Submit(_ triGridData: UnsafePointer<TQ3TriGridData>, _ view: TQ3ViewObject) -> TQ3Status {
    submitGeometry(view) { () throws(Q3Error) in try triGrid(triGridData.pointee) }
}

@c @implementation
public func Q3TriGrid_SetData(_ triGrid: TQ3GeometryObject, _ triGridData: UnsafePointer<TQ3TriGridData>) -> TQ3Status {
    setData(triGrid) { () throws(Q3Error) in try SceneQuickDraw3DABI.triGrid(triGridData.pointee) }
}

/// The facet sets come as an array of one a triangle, or NULL when the grid has none.
@c @implementation
public func Q3TriGrid_GetData(_ triGrid: TQ3GeometryObject, _ triGridData: UnsafeMutablePointer<TQ3TriGridData>) -> TQ3Status {
    getData(triGrid, Q3TriGridData.self) { data, set in
        let count = facets(rows: data.numRows, columns: data.numColumns)
        let facetSets = data.facetAttributeSets.contains { $0 != nil }
            ? allocate((0..<count).map { $0 < data.facetAttributeSets.count ? cSet(data.facetAttributeSets[$0]) : nil })
            : nil
        triGridData.pointee = TQ3TriGridData(numRows: TQ3Uns32(data.numRows), numColumns: TQ3Uns32(data.numColumns),
                                             vertices: allocate(data.vertices.map(TQ3Vertex3D.init)),
                                             facetAttributeSet: facetSets, triGridAttributeSet: cSet(set))
    }
}

@c @implementation
public func Q3TriGrid_EmptyData(_ triGridData: UnsafeMutablePointer<TQ3TriGridData>) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    let data = triGridData.pointee
    freeVertices(data.vertices, data.numRows * data.numColumns)
    if let sets = data.facetAttributeSet {
        for set in elements(sets, TQ3Uns32(facets(rows: Int(data.numRows), columns: Int(data.numColumns)))) { dispose(set) }
        sets.deallocate()
    }
    dispose(data.triGridAttributeSet)
    zero(triGridData)
    return kQ3Success
}

@c @implementation
public func Q3TriGrid_GetVertexPosition(_ triGrid: TQ3GeometryObject, _ rowIndex: TQ3Uns32, _ columnIndex: TQ3Uns32,
                                        _ position: UnsafeMutablePointer<TQ3Point3D>) -> TQ3Status {
    read(triGrid, Q3TriGridData.self) { data throws(Q3Error) in
        position.pointee = TQ3Point3D(data.vertices[try gridVertex(data, rowIndex, columnIndex)].point)
    }
}

@c @implementation
public func Q3TriGrid_SetVertexPosition(_ triGrid: TQ3GeometryObject, _ rowIndex: TQ3Uns32, _ columnIndex: TQ3Uns32,
                                        _ position: UnsafePointer<TQ3Point3D>) -> TQ3Status {
    change(triGrid, Q3TriGridData.self) { data throws(Q3Error) in
        data.vertices[try gridVertex(data, rowIndex, columnIndex)].point = position.pointee.q3
    }
}

@c @implementation
public func Q3TriGrid_GetVertexAttributeSet(_ triGrid: TQ3GeometryObject, _ rowIndex: TQ3Uns32, _ columnIndex: TQ3Uns32,
                                            _ attributeSet: UnsafeMutablePointer<TQ3AttributeSet?>) -> TQ3Status {
    read(triGrid, Q3TriGridData.self) { data throws(Q3Error) in
        attributeSet.pointee = cSet(data.vertices[try gridVertex(data, rowIndex, columnIndex)].attributeSet)
    }
}

@c @implementation
public func Q3TriGrid_SetVertexAttributeSet(_ triGrid: TQ3GeometryObject, _ rowIndex: TQ3Uns32, _ columnIndex: TQ3Uns32,
                                            _ attributeSet: TQ3AttributeSet?) -> TQ3Status {
    change(triGrid, Q3TriGridData.self) { data throws(Q3Error) in
        data.vertices[try gridVertex(data, rowIndex, columnIndex)].attributeSet = try setObject(attributeSet)
    }
}

@c @implementation
public func Q3TriGrid_GetFacetAttributeSet(_ triGrid: TQ3GeometryObject, _ faceIndex: TQ3Uns32,
                                           _ facetAttributeSet: UnsafeMutablePointer<TQ3AttributeSet?>) -> TQ3Status {
    read(triGrid, Q3TriGridData.self) { data throws(Q3Error) in
        let facet = try checked(faceIndex, below: facets(rows: data.numRows, columns: data.numColumns))
        facetAttributeSet.pointee = facet < data.facetAttributeSets.count ? cSet(data.facetAttributeSets[facet]) : nil
    }
}

@c @implementation
public func Q3TriGrid_SetFacetAttributeSet(_ triGrid: TQ3GeometryObject, _ faceIndex: TQ3Uns32,
                                           _ facetAttributeSet: TQ3AttributeSet?) -> TQ3Status {
    change(triGrid, Q3TriGridData.self) { data throws(Q3Error) in
        let count = facets(rows: data.numRows, columns: data.numColumns)
        let facet = try checked(faceIndex, below: count)
        let set = try setObject(facetAttributeSet)
        if data.facetAttributeSets.count < count {
            data.facetAttributeSets += Array(repeating: nil, count: count - data.facetAttributeSets.count)
        }
        data.facetAttributeSets[facet] = set
    }
}
