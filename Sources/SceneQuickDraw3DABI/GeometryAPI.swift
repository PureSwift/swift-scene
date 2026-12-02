// QD3DGeometry.h: the geometry base, and the points, lines, polygons, ellipses and TriMeshes Bugdom draws.
//
// A geometry's data crosses as QuickDraw 3D's structs. `New` and `SetData` read the caller's struct and keep
// nothing of it but references to its attribute sets and shaders. `GetData` allocates the arrays it hands out
// and adds a reference to each attribute set and shader in them; `EmptyData` frees the arrays, gives up the
// references and zeroes the struct, so the caller frees what `GetData` gave it only with `EmptyData`.

import CQuickDraw3D
import SceneQuickDraw3D

// MARK: - Conversions

/// The attribute set a handle names, or none.
private func setObject(_ handle: TQ3AttributeSet?) throws(Q3Error) -> Q3AttributeSet? {
    guard let handle else { return nil }
    return try object(handle, as: Q3AttributeSet.self)
}

extension Q3Vertex3D {
    init(_ vertex: TQ3Vertex3D) throws(Q3Error) {
        self.init(vertex.point.q3, attributeSet: try setObject(vertex.attributeSet))
    }
}

extension TQ3Vertex3D {
    /// The vertex, with a reference to its attribute set.
    init(_ vertex: Q3Vertex3D) {
        self.init(point: TQ3Point3D(vertex.point), attributeSet: vertex.attributeSet.map(reference))
    }
}

/// The `count` elements at `base`, which may be NULL when there are none.
private func elements<T>(_ base: UnsafePointer<T>?, _ count: TQ3Uns32) -> UnsafeBufferPointer<T> {
    UnsafeBufferPointer(start: count > 0 ? base : nil, count: base == nil ? 0 : Int(count))
}

/// An array the caller frees with an `EmptyData` function. It holds at least one element, so it's never NULL.
private func allocate<T>(_ values: [T]) -> UnsafeMutablePointer<T> {
    let array = UnsafeMutablePointer<T>.allocate(capacity: max(values.count, 1))
    for (index, value) in values.enumerated() { (array + index).initialize(to: value) }
    return array
}

/// An array the caller frees with an `EmptyData` function, or NULL for none.
private func allocateIfAny<T>(_ values: [T]) -> UnsafeMutablePointer<T>? {
    values.isEmpty ? nil : allocate(values)
}

/// Frees an array from `allocate` that a struct's never-NULL field points to. An emptied struct holds NULL there,
/// which the field's Swift type can't, so its bits are tested.
private func free<T>(_ array: UnsafeMutablePointer<T>) {
    if unsafeBitCast(array, to: UInt.self) != 0 { array.deallocate() }
}

/// Zeroes a struct `EmptyData` emptied, so emptying it twice does nothing.
private func zero<T>(_ data: UnsafeMutablePointer<T>) {
    UnsafeMutableRawPointer(data).initializeMemory(as: UInt8.self, repeating: 0, count: MemoryLayout<T>.size)
}

/// An index into a TriMesh's arrays: `kQ3ArrayIndexNULL` is -1.
private func index(_ value: TQ3Uns32) -> Int { value == 0xFFFF_FFFF ? -1 : Int(value) }

private func cIndex(_ value: Int) -> TQ3Uns32 { value < 0 ? 0xFFFF_FFFF : TQ3Uns32(truncatingIfNeeded: value) }

// MARK: - Geometries

private func newGeometry<D: Q3GeometryData>(_ make: () throws(Q3Error) -> (D, Q3AttributeSet?)) -> TQ3GeometryObject? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3GeometryObject? in
        let (data, set) = try make()
        return handle(Q3GeometryObject(data, attributeSet: set))
    }
}

/// Immediate mode: a geometry made for the one call.
private func submitGeometry<D: Q3GeometryData>(_ view: TQ3ViewObject,
                                               _ make: () throws(Q3Error) -> (D, Q3AttributeSet?)) -> TQ3Status {
    submit(to: view) { () throws(Q3Error) in
        let (data, set) = try make()
        return Q3GeometryObject(data, attributeSet: set)
    }
}

private func geometry<D: Q3GeometryData>(_ handle: TQ3GeometryObject, _ type: D.Type) throws(Q3Error) -> Q3GeometryObject<D> {
    try object(handle, as: Q3GeometryObject<D>.self)
}

private func getData<D: Q3GeometryData>(_ handle: TQ3GeometryObject, _ type: D.Type,
                                        _ write: (D, Q3AttributeSet?) -> Void) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let geometry = try geometry(handle, type)
        write(geometry.data, geometry.attributeSet)
    }
}

private func setData<D: Q3GeometryData>(_ handle: TQ3GeometryObject,
                                        _ make: () throws(Q3Error) -> (D, Q3AttributeSet?)) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let geometry = try geometry(handle, D.self)
        let (data, set) = try make()
        geometry.data = data
        geometry.attributeSet = set
    }
}

/// Changes part of a geometry's data.
private func change<D: Q3GeometryData>(_ handle: TQ3GeometryObject, _ type: D.Type,
                                       _ change: (inout D) throws(Q3Error) -> Void) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let geometry = try geometry(handle, type)
        var data = geometry.data
        try change(&data)
        geometry.data = data
    }
}

/// Reads part of a geometry's data.
private func read<D: Q3GeometryData>(_ handle: TQ3GeometryObject, _ type: D.Type,
                                     _ read: (D) throws(Q3Error) -> Void) -> TQ3Status {
    attempt { () throws(Q3Error) in try read(geometry(handle, type).data) }
}

/// A vertex index the geometry has: `kQ3ErrorParameterOutOfRange` for one it doesn't.
private func checked(_ index: TQ3Uns32, below count: Int) throws(Q3Error) -> Int {
    guard Int(index) < count else { throw .parameterOutOfRange }
    return Int(index)
}

@c @implementation
public func Q3Geometry_GetType(_ geometry: TQ3GeometryObject) -> TQ3ObjectType {
    subtype(of: geometry, below: .geometry)
}

/// Writes the geometry's attribute set, with a reference the caller disposes of, or NULL.
@c @implementation
public func Q3Geometry_GetAttributeSet(_ geometry: TQ3GeometryObject,
                                       _ attributeSet: UnsafeMutablePointer<TQ3AttributeSet?>) -> TQ3Status {
    attempt { () throws(Q3Error) in attributeSet.pointee = try object(geometry, as: Q3Geometry.self).attributeSet.map(reference) }
}

@c @implementation
public func Q3Geometry_SetAttributeSet(_ geometry: TQ3GeometryObject, _ attributeSet: TQ3AttributeSet?) -> TQ3Status {
    attempt { () throws(Q3Error) in
        try object(geometry, as: Q3Geometry.self).attributeSet = try setObject(attributeSet)
    }
}

@c @implementation
public func Q3Geometry_Submit(_ geometry: TQ3GeometryObject, _ view: TQ3ViewObject) -> TQ3Status {
    Q3Object_Submit(geometry, view)
}

/// Writes a vertex's attribute set, with a reference the caller disposes of, or NULL.
private func getVertexAttributeSet(_ vertices: [Q3Vertex3D], _ index: TQ3Uns32,
                                   _ attributeSet: UnsafeMutablePointer<TQ3AttributeSet?>) throws(Q3Error) {
    attributeSet.pointee = vertices[try checked(index, below: vertices.count)].attributeSet.map(reference)
}

private func setVertexAttributeSet(_ vertices: inout [Q3Vertex3D], _ index: TQ3Uns32,
                                   _ attributeSet: TQ3AttributeSet?) throws(Q3Error) {
    vertices[try checked(index, below: vertices.count)].attributeSet = try setObject(attributeSet)
}

// MARK: - Point

private func point(_ data: UnsafePointer<TQ3PointData>?) throws(Q3Error) -> (Q3PointData, Q3AttributeSet?) {
    guard let data = data?.pointee else { return (Q3PointData(point: .zero), nil) }
    return (Q3PointData(point: data.point.q3), try setObject(data.pointAttributeSet))
}

@c @implementation
public func Q3Point_New(_ pointData: UnsafePointer<TQ3PointData>?) -> TQ3GeometryObject? {
    newGeometry { () throws(Q3Error) in try point(pointData) }
}

@c @implementation
public func Q3Point_Submit(_ pointData: UnsafePointer<TQ3PointData>, _ view: TQ3ViewObject) -> TQ3Status {
    submitGeometry(view) { () throws(Q3Error) in try point(pointData) }
}

@c @implementation
public func Q3Point_GetData(_ point: TQ3GeometryObject, _ pointData: UnsafeMutablePointer<TQ3PointData>) -> TQ3Status {
    getData(point, Q3PointData.self) { data, set in
        pointData.pointee = TQ3PointData(point: TQ3Point3D(data.point), pointAttributeSet: set.map(reference))
    }
}

@c @implementation
public func Q3Point_SetData(_ point: TQ3GeometryObject, _ pointData: UnsafePointer<TQ3PointData>) -> TQ3Status {
    setData(point) { () throws(Q3Error) in try SceneQuickDraw3DABI.point(pointData) }
}

@c @implementation
public func Q3Point_EmptyData(_ pointData: UnsafeMutablePointer<TQ3PointData>) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    dispose(pointData.pointee.pointAttributeSet)
    pointData.pointee.pointAttributeSet = nil
    return kQ3Success
}

@c @implementation
public func Q3Point_SetPosition(_ point: TQ3GeometryObject, _ position: UnsafePointer<TQ3Point3D>) -> TQ3Status {
    change(point, Q3PointData.self) { $0.point = position.pointee.q3 }
}

@c @implementation
public func Q3Point_GetPosition(_ point: TQ3GeometryObject, _ position: UnsafeMutablePointer<TQ3Point3D>) -> TQ3Status {
    read(point, Q3PointData.self) { position.pointee = TQ3Point3D($0.point) }
}

// MARK: - Line

private func line(_ data: TQ3LineData) throws(Q3Error) -> (Q3LineData, Q3AttributeSet?) {
    (Q3LineData(try Q3Vertex3D(data.vertices.0), try Q3Vertex3D(data.vertices.1)), try setObject(data.lineAttributeSet))
}

@c @implementation
public func Q3Line_New(_ lineData: UnsafePointer<TQ3LineData>) -> TQ3GeometryObject? {
    newGeometry { () throws(Q3Error) in try line(lineData.pointee) }
}

@c @implementation
public func Q3Line_Submit(_ lineData: UnsafePointer<TQ3LineData>, _ view: TQ3ViewObject) -> TQ3Status {
    submitGeometry(view) { () throws(Q3Error) in try line(lineData.pointee) }
}

@c @implementation
public func Q3Line_GetData(_ line: TQ3GeometryObject, _ lineData: UnsafeMutablePointer<TQ3LineData>) -> TQ3Status {
    getData(line, Q3LineData.self) { data, set in
        lineData.pointee = TQ3LineData(vertices: (TQ3Vertex3D(data.vertices[0]), TQ3Vertex3D(data.vertices[1])),
                                       lineAttributeSet: set.map(reference))
    }
}

@c @implementation
public func Q3Line_SetData(_ line: TQ3GeometryObject, _ lineData: UnsafePointer<TQ3LineData>) -> TQ3Status {
    setData(line) { () throws(Q3Error) in try SceneQuickDraw3DABI.line(lineData.pointee) }
}

@c @implementation
public func Q3Line_GetVertexPosition(_ line: TQ3GeometryObject, _ index: TQ3Uns32,
                                     _ position: UnsafeMutablePointer<TQ3Point3D>) -> TQ3Status {
    read(line, Q3LineData.self) { data throws(Q3Error) in
        position.pointee = TQ3Point3D(data.vertices[try checked(index, below: 2)].point)
    }
}

@c @implementation
public func Q3Line_SetVertexPosition(_ line: TQ3GeometryObject, _ index: TQ3Uns32,
                                     _ position: UnsafePointer<TQ3Point3D>) -> TQ3Status {
    change(line, Q3LineData.self) { data throws(Q3Error) in data.vertices[try checked(index, below: 2)].point = position.pointee.q3 }
}

@c @implementation
public func Q3Line_GetVertexAttributeSet(_ line: TQ3GeometryObject, _ index: TQ3Uns32,
                                         _ attributeSet: UnsafeMutablePointer<TQ3AttributeSet?>) -> TQ3Status {
    read(line, Q3LineData.self) { data throws(Q3Error) in try getVertexAttributeSet(data.vertices, index, attributeSet) }
}

@c @implementation
public func Q3Line_SetVertexAttributeSet(_ line: TQ3GeometryObject, _ index: TQ3Uns32,
                                         _ attributeSet: TQ3AttributeSet?) -> TQ3Status {
    change(line, Q3LineData.self) { data throws(Q3Error) in try setVertexAttributeSet(&data.vertices, index, attributeSet) }
}

@c @implementation
public func Q3Line_EmptyData(_ lineData: UnsafeMutablePointer<TQ3LineData>) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    dispose(lineData.pointee.vertices.0.attributeSet)
    dispose(lineData.pointee.vertices.1.attributeSet)
    dispose(lineData.pointee.lineAttributeSet)
    lineData.pointee.vertices.0.attributeSet = nil
    lineData.pointee.vertices.1.attributeSet = nil
    lineData.pointee.lineAttributeSet = nil
    return kQ3Success
}

// MARK: - PolyLine

private func polyLine(_ data: TQ3PolyLineData) throws(Q3Error) -> (Q3PolyLineData, Q3AttributeSet?) {
    var vertices: [Q3Vertex3D] = []
    for vertex in elements(data.vertices, data.numVertices) { vertices.append(try Q3Vertex3D(vertex)) }
    var segments: [Q3AttributeSet?] = []
    for set in elements(data.segmentAttributeSet, data.numVertices > 0 ? data.numVertices - 1 : 0) {
        segments.append(try setObject(set))
    }
    return (Q3PolyLineData(vertices: vertices, segmentAttributeSets: segments), try setObject(data.polyLineAttributeSet))
}

@c @implementation
public func Q3PolyLine_New(_ polylineData: UnsafePointer<TQ3PolyLineData>) -> TQ3GeometryObject? {
    newGeometry { () throws(Q3Error) in try polyLine(polylineData.pointee) }
}

@c @implementation
public func Q3PolyLine_Submit(_ polyLineData: UnsafePointer<TQ3PolyLineData>, _ view: TQ3ViewObject) -> TQ3Status {
    submitGeometry(view) { () throws(Q3Error) in try polyLine(polyLineData.pointee) }
}

@c @implementation
public func Q3PolyLine_SetData(_ polyLine: TQ3GeometryObject, _ polyLineData: UnsafePointer<TQ3PolyLineData>) -> TQ3Status {
    setData(polyLine) { () throws(Q3Error) in try SceneQuickDraw3DABI.polyLine(polyLineData.pointee) }
}

@c @implementation
public func Q3PolyLine_GetData(_ polyLine: TQ3GeometryObject, _ polyLineData: UnsafeMutablePointer<TQ3PolyLineData>) -> TQ3Status {
    getData(polyLine, Q3PolyLineData.self) { data, set in
        let segments = data.segmentAttributeSets.contains { $0 != nil }
            ? allocate((0..<max(data.vertices.count - 1, 0)).map {
                $0 < data.segmentAttributeSets.count ? data.segmentAttributeSets[$0].map(reference) : nil
            })
            : nil
        polyLineData.pointee = TQ3PolyLineData(numVertices: TQ3Uns32(data.vertices.count),
                                               vertices: allocate(data.vertices.map(TQ3Vertex3D.init)),
                                               segmentAttributeSet: segments, polyLineAttributeSet: set.map(reference))
    }
}

@c @implementation
public func Q3PolyLine_EmptyData(_ polyLineData: UnsafeMutablePointer<TQ3PolyLineData>) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    let data = polyLineData.pointee
    let vertices = elements(data.vertices, data.numVertices)
    for vertex in vertices { dispose(vertex.attributeSet) }
    free(data.vertices)
    if let segments = data.segmentAttributeSet {
        for set in elements(segments, data.numVertices > 0 ? data.numVertices - 1 : 0) { dispose(set) }
        segments.deallocate()
    }
    dispose(data.polyLineAttributeSet)
    zero(polyLineData)
    return kQ3Success
}

@c @implementation
public func Q3PolyLine_GetVertexPosition(_ polyLine: TQ3GeometryObject, _ index: TQ3Uns32,
                                         _ position: UnsafeMutablePointer<TQ3Point3D>) -> TQ3Status {
    read(polyLine, Q3PolyLineData.self) { data throws(Q3Error) in
        position.pointee = TQ3Point3D(data.vertices[try checked(index, below: data.vertices.count)].point)
    }
}

@c @implementation
public func Q3PolyLine_SetVertexPosition(_ polyLine: TQ3GeometryObject, _ index: TQ3Uns32,
                                         _ position: UnsafePointer<TQ3Point3D>) -> TQ3Status {
    change(polyLine, Q3PolyLineData.self) { data throws(Q3Error) in
        data.vertices[try checked(index, below: data.vertices.count)].point = position.pointee.q3
    }
}

@c @implementation
public func Q3PolyLine_GetVertexAttributeSet(_ polyLine: TQ3GeometryObject, _ index: TQ3Uns32,
                                             _ attributeSet: UnsafeMutablePointer<TQ3AttributeSet?>) -> TQ3Status {
    read(polyLine, Q3PolyLineData.self) { data throws(Q3Error) in try getVertexAttributeSet(data.vertices, index, attributeSet) }
}

@c @implementation
public func Q3PolyLine_SetVertexAttributeSet(_ polyLine: TQ3GeometryObject, _ index: TQ3Uns32,
                                             _ attributeSet: TQ3AttributeSet?) -> TQ3Status {
    change(polyLine, Q3PolyLineData.self) { data throws(Q3Error) in try setVertexAttributeSet(&data.vertices, index, attributeSet) }
}

@c @implementation
public func Q3PolyLine_GetSegmentAttributeSet(_ polyLine: TQ3GeometryObject, _ index: TQ3Uns32,
                                              _ attributeSet: UnsafeMutablePointer<TQ3AttributeSet?>) -> TQ3Status {
    read(polyLine, Q3PolyLineData.self) { data throws(Q3Error) in
        let segment = try checked(index, below: max(data.vertices.count - 1, 0))
        attributeSet.pointee = segment < data.segmentAttributeSets.count ? data.segmentAttributeSets[segment].map(reference) : nil
    }
}

@c @implementation
public func Q3PolyLine_SetSegmentAttributeSet(_ polyLine: TQ3GeometryObject, _ index: TQ3Uns32,
                                              _ attributeSet: TQ3AttributeSet?) -> TQ3Status {
    change(polyLine, Q3PolyLineData.self) { data throws(Q3Error) in
        let segments = max(data.vertices.count - 1, 0)
        let segment = try checked(index, below: segments)
        if data.segmentAttributeSets.count < segments {
            data.segmentAttributeSets += Array(repeating: nil, count: segments - data.segmentAttributeSets.count)
        }
        data.segmentAttributeSets[segment] = try setObject(attributeSet)
    }
}

// MARK: - Triangle

private func triangle(_ data: TQ3TriangleData) throws(Q3Error) -> (Q3TriangleData, Q3AttributeSet?) {
    (Q3TriangleData(try Q3Vertex3D(data.vertices.0), try Q3Vertex3D(data.vertices.1), try Q3Vertex3D(data.vertices.2)),
     try setObject(data.triangleAttributeSet))
}

@c @implementation
public func Q3Triangle_New(_ triangleData: UnsafePointer<TQ3TriangleData>) -> TQ3GeometryObject? {
    newGeometry { () throws(Q3Error) in try triangle(triangleData.pointee) }
}

@c @implementation
public func Q3Triangle_Submit(_ triangleData: UnsafePointer<TQ3TriangleData>, _ view: TQ3ViewObject) -> TQ3Status {
    submitGeometry(view) { () throws(Q3Error) in try triangle(triangleData.pointee) }
}

@c @implementation
public func Q3Triangle_SetData(_ triangle: TQ3GeometryObject, _ triangleData: UnsafePointer<TQ3TriangleData>) -> TQ3Status {
    setData(triangle) { () throws(Q3Error) in try SceneQuickDraw3DABI.triangle(triangleData.pointee) }
}

@c @implementation
public func Q3Triangle_GetData(_ triangle: TQ3GeometryObject, _ triangleData: UnsafeMutablePointer<TQ3TriangleData>) -> TQ3Status {
    getData(triangle, Q3TriangleData.self) { data, set in
        let v = data.vertices.map(TQ3Vertex3D.init)
        triangleData.pointee = TQ3TriangleData(vertices: (v[0], v[1], v[2]), triangleAttributeSet: set.map(reference))
    }
}

@c @implementation
public func Q3Triangle_EmptyData(_ triangleData: UnsafeMutablePointer<TQ3TriangleData>) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    dispose(triangleData.pointee.vertices.0.attributeSet)
    dispose(triangleData.pointee.vertices.1.attributeSet)
    dispose(triangleData.pointee.vertices.2.attributeSet)
    dispose(triangleData.pointee.triangleAttributeSet)
    triangleData.pointee.vertices.0.attributeSet = nil
    triangleData.pointee.vertices.1.attributeSet = nil
    triangleData.pointee.vertices.2.attributeSet = nil
    triangleData.pointee.triangleAttributeSet = nil
    return kQ3Success
}

@c @implementation
public func Q3Triangle_GetVertexPosition(_ triangle: TQ3GeometryObject, _ index: TQ3Uns32,
                                         _ point: UnsafeMutablePointer<TQ3Point3D>) -> TQ3Status {
    read(triangle, Q3TriangleData.self) { data throws(Q3Error) in
        point.pointee = TQ3Point3D(data.vertices[try checked(index, below: 3)].point)
    }
}

@c @implementation
public func Q3Triangle_SetVertexPosition(_ triangle: TQ3GeometryObject, _ index: TQ3Uns32,
                                         _ point: UnsafePointer<TQ3Point3D>) -> TQ3Status {
    change(triangle, Q3TriangleData.self) { data throws(Q3Error) in data.vertices[try checked(index, below: 3)].point = point.pointee.q3 }
}

@c @implementation
public func Q3Triangle_GetVertexAttributeSet(_ triangle: TQ3GeometryObject, _ index: TQ3Uns32,
                                             _ attributeSet: UnsafeMutablePointer<TQ3AttributeSet?>) -> TQ3Status {
    read(triangle, Q3TriangleData.self) { data throws(Q3Error) in try getVertexAttributeSet(data.vertices, index, attributeSet) }
}

@c @implementation
public func Q3Triangle_SetVertexAttributeSet(_ triangle: TQ3GeometryObject, _ index: TQ3Uns32,
                                             _ attributeSet: TQ3AttributeSet?) -> TQ3Status {
    change(triangle, Q3TriangleData.self) { data throws(Q3Error) in try setVertexAttributeSet(&data.vertices, index, attributeSet) }
}

// MARK: - Polygon

private func polygon(_ data: TQ3PolygonData) throws(Q3Error) -> (Q3PolygonData, Q3AttributeSet?) {
    var vertices: [Q3Vertex3D] = []
    for vertex in elements(data.vertices, data.numVertices) { vertices.append(try Q3Vertex3D(vertex)) }
    return (Q3PolygonData(vertices: vertices), try setObject(data.polygonAttributeSet))
}

@c @implementation
public func Q3Polygon_New(_ polygonData: UnsafePointer<TQ3PolygonData>) -> TQ3GeometryObject? {
    newGeometry { () throws(Q3Error) in try polygon(polygonData.pointee) }
}

@c @implementation
public func Q3Polygon_Submit(_ polygonData: UnsafePointer<TQ3PolygonData>, _ view: TQ3ViewObject) -> TQ3Status {
    submitGeometry(view) { () throws(Q3Error) in try polygon(polygonData.pointee) }
}

@c @implementation
public func Q3Polygon_SetData(_ polygon: TQ3GeometryObject, _ polygonData: UnsafePointer<TQ3PolygonData>) -> TQ3Status {
    setData(polygon) { () throws(Q3Error) in try SceneQuickDraw3DABI.polygon(polygonData.pointee) }
}

@c @implementation
public func Q3Polygon_GetData(_ polygon: TQ3GeometryObject, _ polygonData: UnsafeMutablePointer<TQ3PolygonData>) -> TQ3Status {
    getData(polygon, Q3PolygonData.self) { data, set in
        polygonData.pointee = TQ3PolygonData(numVertices: TQ3Uns32(data.vertices.count),
                                             vertices: allocate(data.vertices.map(TQ3Vertex3D.init)),
                                             polygonAttributeSet: set.map(reference))
    }
}

@c @implementation
public func Q3Polygon_EmptyData(_ polygonData: UnsafeMutablePointer<TQ3PolygonData>) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    let data = polygonData.pointee
    let vertices = elements(data.vertices, data.numVertices)
    for vertex in vertices { dispose(vertex.attributeSet) }
    free(data.vertices)
    dispose(data.polygonAttributeSet)
    zero(polygonData)
    return kQ3Success
}

@c @implementation
public func Q3Polygon_GetVertexPosition(_ polygon: TQ3GeometryObject, _ index: TQ3Uns32,
                                        _ point: UnsafeMutablePointer<TQ3Point3D>) -> TQ3Status {
    read(polygon, Q3PolygonData.self) { data throws(Q3Error) in
        point.pointee = TQ3Point3D(data.vertices[try checked(index, below: data.vertices.count)].point)
    }
}

@c @implementation
public func Q3Polygon_SetVertexPosition(_ polygon: TQ3GeometryObject, _ index: TQ3Uns32,
                                        _ point: UnsafePointer<TQ3Point3D>) -> TQ3Status {
    change(polygon, Q3PolygonData.self) { data throws(Q3Error) in
        data.vertices[try checked(index, below: data.vertices.count)].point = point.pointee.q3
    }
}

@c @implementation
public func Q3Polygon_GetVertexAttributeSet(_ polygon: TQ3GeometryObject, _ index: TQ3Uns32,
                                            _ attributeSet: UnsafeMutablePointer<TQ3AttributeSet?>) -> TQ3Status {
    read(polygon, Q3PolygonData.self) { data throws(Q3Error) in try getVertexAttributeSet(data.vertices, index, attributeSet) }
}

@c @implementation
public func Q3Polygon_SetVertexAttributeSet(_ polygon: TQ3GeometryObject, _ index: TQ3Uns32,
                                            _ attributeSet: TQ3AttributeSet?) -> TQ3Status {
    change(polygon, Q3PolygonData.self) { data throws(Q3Error) in try setVertexAttributeSet(&data.vertices, index, attributeSet) }
}

// MARK: - Ellipse

private func ellipse(_ data: UnsafePointer<TQ3EllipseData>?) throws(Q3Error) -> (Q3EllipseData, Q3AttributeSet?) {
    guard let data = data?.pointee else { return (Q3EllipseData(), nil) }
    return (Q3EllipseData(origin: data.origin.q3, majorRadius: data.majorRadius.q3, minorRadius: data.minorRadius.q3,
                          uMin: data.uMin, uMax: data.uMax), try setObject(data.ellipseAttributeSet))
}

@c @implementation
public func Q3Ellipse_New(_ ellipseData: UnsafePointer<TQ3EllipseData>?) -> TQ3GeometryObject? {
    newGeometry { () throws(Q3Error) in try ellipse(ellipseData) }
}

@c @implementation
public func Q3Ellipse_Submit(_ ellipseData: UnsafePointer<TQ3EllipseData>, _ view: TQ3ViewObject) -> TQ3Status {
    submitGeometry(view) { () throws(Q3Error) in try ellipse(ellipseData) }
}

@c @implementation
public func Q3Ellipse_SetData(_ ellipse: TQ3GeometryObject, _ ellipseData: UnsafePointer<TQ3EllipseData>) -> TQ3Status {
    setData(ellipse) { () throws(Q3Error) in try SceneQuickDraw3DABI.ellipse(ellipseData) }
}

@c @implementation
public func Q3Ellipse_GetData(_ ellipse: TQ3GeometryObject, _ ellipseData: UnsafeMutablePointer<TQ3EllipseData>) -> TQ3Status {
    getData(ellipse, Q3EllipseData.self) { data, set in
        ellipseData.pointee = TQ3EllipseData(origin: TQ3Point3D(data.origin), majorRadius: TQ3Vector3D(data.majorRadius),
                                             minorRadius: TQ3Vector3D(data.minorRadius), uMin: data.uMin, uMax: data.uMax,
                                             ellipseAttributeSet: set.map(reference))
    }
}

@c @implementation
public func Q3Ellipse_SetOrigin(_ ellipse: TQ3GeometryObject, _ origin: UnsafePointer<TQ3Point3D>) -> TQ3Status {
    change(ellipse, Q3EllipseData.self) { $0.origin = origin.pointee.q3 }
}

@c @implementation
public func Q3Ellipse_SetMajorRadius(_ ellipse: TQ3GeometryObject, _ majorRadius: UnsafePointer<TQ3Vector3D>) -> TQ3Status {
    change(ellipse, Q3EllipseData.self) { $0.majorRadius = majorRadius.pointee.q3 }
}

@c @implementation
public func Q3Ellipse_SetMinorRadius(_ ellipse: TQ3GeometryObject, _ minorRadius: UnsafePointer<TQ3Vector3D>) -> TQ3Status {
    change(ellipse, Q3EllipseData.self) { $0.minorRadius = minorRadius.pointee.q3 }
}

@c @implementation
public func Q3Ellipse_GetOrigin(_ ellipse: TQ3GeometryObject, _ origin: UnsafeMutablePointer<TQ3Point3D>) -> TQ3Status {
    read(ellipse, Q3EllipseData.self) { origin.pointee = TQ3Point3D($0.origin) }
}

@c @implementation
public func Q3Ellipse_GetMajorRadius(_ ellipse: TQ3GeometryObject, _ majorRadius: UnsafeMutablePointer<TQ3Vector3D>) -> TQ3Status {
    read(ellipse, Q3EllipseData.self) { majorRadius.pointee = TQ3Vector3D($0.majorRadius) }
}

@c @implementation
public func Q3Ellipse_GetMinorRadius(_ ellipse: TQ3GeometryObject, _ minorRadius: UnsafeMutablePointer<TQ3Vector3D>) -> TQ3Status {
    read(ellipse, Q3EllipseData.self) { minorRadius.pointee = TQ3Vector3D($0.minorRadius) }
}

@c @implementation
public func Q3Ellipse_EmptyData(_ ellipseData: UnsafeMutablePointer<TQ3EllipseData>) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    dispose(ellipseData.pointee.ellipseAttributeSet)
    ellipseData.pointee.ellipseAttributeSet = nil
    return kQ3Success
}

// MARK: - TriMesh

/// A TriMesh's attribute arrays, `elements` values each. An unused value may be left unset: a NULL surface shader
/// where the use array says the element has none takes another element's shader, as the engine has no NULL one.
private func attributeArrays(_ arrays: UnsafePointer<TQ3TriMeshAttributeData>?, _ count: TQ3Uns32,
                             elements elementCount: TQ3Uns32) throws(Q3Error) -> [Q3TriMeshAttributeData] {
    var result: [Q3TriMeshAttributeData] = []
    for array in elements(arrays, count) {
        guard let type = Q3AttributeType(rawValue: array.attributeType) else { throw .attributeInvalidType }
        guard let data = array.data else { throw .nullParameter }
        let n = Int(elementCount), size = attributeSize(type)
        let isUsed = array.attributeUseArray.map { use in (0..<n).map { use[$0] != 0 } }
        var values: [Q3Attribute?] = []
        for i in 0..<n {
            do throws(Q3Error) {
                values.append(try attribute(array.attributeType, UnsafeRawPointer(data + i * size)))
            } catch {
                guard isUsed?[i] == false else { throw error }
                values.append(nil)
            }
        }
        guard let filler = values.lazy.compactMap({ $0 }).first else { continue }
        result.append(Q3TriMeshAttributeData(attributeType: type, values: values.map { $0 ?? filler }, isUsed: isUsed))
    }
    return result
}

/// The arrays as C data, with a reference to each surface shader in them, or NULL for none.
private func cAttributeArrays(_ arrays: [Q3TriMeshAttributeData], elements: Int) -> UnsafeMutablePointer<TQ3TriMeshAttributeData>? {
    allocateIfAny(arrays.map { array in
        let size = attributeSize(array.attributeType), bytes = max(size * elements, 1)
        let data = UnsafeMutableRawPointer.allocate(byteCount: bytes, alignment: MemoryLayout<OpaquePointer>.alignment)
        data.initializeMemory(as: UInt8.self, repeating: 0, count: bytes)
        for i in 0..<min(elements, array.values.count) { store(array.values[i], in: data + i * size) }
        let use = array.isUsed.map { isUsed in
            allocate((0..<elements).map { CChar(($0 < isUsed.count && isUsed[$0]) ? 1 : 0) })
        }
        return TQ3TriMeshAttributeData(attributeType: array.attributeType.rawValue, data: data, attributeUseArray: use)
    })
}

/// Frees arrays `GetData` made, giving up the references to their surface shaders.
private func freeAttributeArrays(_ arrays: UnsafeMutablePointer<TQ3TriMeshAttributeData>?, _ count: TQ3Uns32,
                                 elements elementCount: TQ3Uns32) {
    guard let arrays else { return }
    for array in elements(arrays, count) {
        if array.attributeType == Q3AttributeType.surfaceShader.rawValue, let data = array.data {
            for i in 0..<Int(elementCount) {
                dispose(data.load(fromByteOffset: i * MemoryLayout<OpaquePointer>.stride, as: OpaquePointer?.self))
            }
        }
        array.data?.deallocate()
        array.attributeUseArray?.deallocate()
    }
    arrays.deallocate()
}

/// The TriMesh a `TQ3TriMeshData` describes. An empty bounding box is measured from the points, as Quesa does.
private func triMesh(_ data: TQ3TriMeshData) throws(Q3Error) -> (Q3TriMeshData, Q3AttributeSet?) {
    let triangles = elements(data.triangles, data.numTriangles).map {
        SIMD3(index($0.pointIndices.0), index($0.pointIndices.1), index($0.pointIndices.2))
    }
    let edges = elements(data.edges, data.numEdges).map {
        Q3TriMeshEdge(pointIndices: SIMD2(index($0.pointIndices.0), index($0.pointIndices.1)),
                      triangleIndices: SIMD2(index($0.triangleIndices.0), index($0.triangleIndices.1)))
    }
    let points = elements(data.points, data.numPoints).map(\.q3)
    let mesh = Q3TriMeshData(
        triangles: triangles,
        triangleAttributeTypes: try attributeArrays(data.triangleAttributeTypes, data.numTriangleAttributeTypes,
                                                    elements: data.numTriangles),
        edges: edges,
        edgeAttributeTypes: try attributeArrays(data.edgeAttributeTypes, data.numEdgeAttributeTypes, elements: data.numEdges),
        points: points,
        vertexAttributeTypes: try attributeArrays(data.vertexAttributeTypes, data.numVertexAttributeTypes,
                                                  elements: data.numPoints),
        bBox: data.bBox.isEmpty.isTrue ? nil : data.bBox.q3)
    return (mesh, try setObject(data.triMeshAttributeSet))
}

@c @implementation
public func Q3TriMesh_New(_ triMeshData: UnsafePointer<TQ3TriMeshData>) -> TQ3GeometryObject? {
    newGeometry { () throws(Q3Error) in try triMesh(triMeshData.pointee) }
}

@c @implementation
public func Q3TriMesh_Submit(_ triMeshData: UnsafePointer<TQ3TriMeshData>, _ view: TQ3ViewObject) -> TQ3Status {
    submitGeometry(view) { () throws(Q3Error) in try triMesh(triMeshData.pointee) }
}

@c @implementation
public func Q3TriMesh_SetData(_ triMesh: TQ3GeometryObject, _ triMeshData: UnsafePointer<TQ3TriMeshData>) -> TQ3Status {
    setData(triMesh) { () throws(Q3Error) in try SceneQuickDraw3DABI.triMesh(triMeshData.pointee) }
}

/// A copy of the TriMesh's data, which the caller changes as it likes and frees with `Q3TriMesh_EmptyData`.
@c @implementation
public func Q3TriMesh_GetData(_ triMesh: TQ3GeometryObject, _ triMeshData: UnsafeMutablePointer<TQ3TriMeshData>) -> TQ3Status {
    getData(triMesh, Q3TriMeshData.self) { data, set in
        let triangles = data.triangles.map {
            TQ3TriMeshTriangleData(pointIndices: (cIndex($0.x), cIndex($0.y), cIndex($0.z)))
        }
        let edges = data.edges.map {
            TQ3TriMeshEdgeData(pointIndices: (cIndex($0.pointIndices.x), cIndex($0.pointIndices.y)),
                               triangleIndices: (cIndex($0.triangleIndices.x), cIndex($0.triangleIndices.y)))
        }
        triMeshData.pointee = TQ3TriMeshData(
            triMeshAttributeSet: set.map(reference),
            numTriangles: TQ3Uns32(triangles.count), triangles: allocate(triangles),
            numTriangleAttributeTypes: TQ3Uns32(data.triangleAttributeTypes.count),
            triangleAttributeTypes: cAttributeArrays(data.triangleAttributeTypes, elements: triangles.count),
            numEdges: TQ3Uns32(edges.count), edges: allocateIfAny(edges),
            numEdgeAttributeTypes: TQ3Uns32(data.edgeAttributeTypes.count),
            edgeAttributeTypes: cAttributeArrays(data.edgeAttributeTypes, elements: edges.count),
            numPoints: TQ3Uns32(data.points.count), points: allocateIfAny(data.points.map(TQ3Point3D.init)),
            numVertexAttributeTypes: TQ3Uns32(data.vertexAttributeTypes.count),
            vertexAttributeTypes: cAttributeArrays(data.vertexAttributeTypes, elements: data.points.count),
            bBox: TQ3BoundingBox(data.bBox))
    }
}

@c @implementation
public func Q3TriMesh_EmptyData(_ triMeshData: UnsafeMutablePointer<TQ3TriMeshData>) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    let data = triMeshData.pointee
    dispose(data.triMeshAttributeSet)
    free(data.triangles)
    freeAttributeArrays(data.triangleAttributeTypes, data.numTriangleAttributeTypes, elements: data.numTriangles)
    data.edges?.deallocate()
    freeAttributeArrays(data.edgeAttributeTypes, data.numEdgeAttributeTypes, elements: data.numEdges)
    data.points?.deallocate()
    freeAttributeArrays(data.vertexAttributeTypes, data.numVertexAttributeTypes, elements: data.numPoints)
    zero(triMeshData)
    return kQ3Success
}
