// QD3DGeometry.h: the mesh, built and changed a vertex and a face at a time, and walked through its parts.
//
// A program names a mesh's vertices, faces, contours, edges and components by handles that stay the same while the
// mesh changes around them. The engine names them by index, and an edit renumbers them, so each mesh a program
// edits or walks keeps a table of the handles it has given out: an object for each part, holding the part's index
// and renumbered with the mesh. A handle is its object's address, so the same part is the same handle. A deleted
// part's handle stays valid memory for the mesh's life, and a function given one fails with
// `kQ3ErrorInvalidParameter`, as it does for another mesh's part; deleting it again does nothing.
//
// An edge is named by its two vertices, so it lasts as long as they do and a face runs along them. A component is
// named by the vertex that was its first when the handle was made, so it lasts as long as that vertex does.
//
// An iterator holds the handle it walks and how far it has got. Each step works the parts out again, from a
// snapshot of the mesh's topology the table keeps until the mesh changes.

import CQuickDraw3D
import SceneQuickDraw3D
import Synchronization

// MARK: - Handles

/// The object behind a mesh part's handle.
final class MeshPart {

    enum Kind { case vertex, face, contour, edge, component }

    let kind: Kind
    unowned let table: MeshTable
    /// A vertex's or face's index in the mesh, or a contour's in its face; -1 once the part is deleted.
    var index: Int
    /// A contour's face.
    weak var face: MeshPart?
    /// A face's contours, for those a handle has been made for.
    var contours: [MeshPart?] = []
    /// An edge's two vertices, in the order the mesh's edges ran when the handle was made; a component's vertex.
    var vertices: [MeshPart] = []

    init(_ kind: Kind, table: MeshTable, index: Int) {
        self.kind = kind
        self.table = table
        self.index = index
    }

    var handle: OpaquePointer { OpaquePointer(Unmanaged.passUnretained(self).toOpaque()) }
}

/// An edge's handle, by its vertices' handles either way round.
private struct EdgeKey: Hashable {
    let low, high: ObjectIdentifier

    init(_ a: MeshPart, _ b: MeshPart) {
        let x = ObjectIdentifier(a), y = ObjectIdentifier(b)
        (low, high) = x < y ? (x, y) : (y, x)
    }
}

/// The handles given out for one mesh's parts, renumbered as the C functions edit it.
///
/// A program uses a table as it uses the mesh, from one thread at a time; only finding it is locked.
final class MeshTable: @unchecked Sendable {

    weak var mesh: Q3Mesh?
    private var vertices: [MeshPart?]
    private var faces: [MeshPart?]
    private var edges: [EdgeKey: MeshPart] = [:]
    private var components: [ObjectIdentifier: MeshPart] = [:]
    /// Deleted parts, kept so their handles stay valid memory.
    private var retired: [MeshPart] = []
    private var snapshot: (edit: UInt32, topology: Q3MeshTopology)?

    init(_ mesh: Q3Mesh) {
        self.mesh = mesh
        vertices = Array(repeating: nil, count: mesh.data.vertices.count)
        faces = Array(repeating: nil, count: mesh.data.faces.count)
    }

    var data: Q3MeshData { mesh!.data }

    /// The mesh's topology, worked out again only after it changes.
    var topology: Q3MeshTopology {
        let mesh = mesh!
        if let snapshot, snapshot.edit == mesh.editIndex { return snapshot.topology }
        let topology = mesh.data.topology
        snapshot = (mesh.editIndex, topology)
        return topology
    }

    // MARK: Making handles

    func vertex(_ index: Int) -> MeshPart {
        if let part = vertices[index] { return part }
        let part = MeshPart(.vertex, table: self, index: index)
        vertices[index] = part
        return part
    }

    func face(_ index: Int) -> MeshPart {
        if let part = faces[index] { return part }
        let part = MeshPart(.face, table: self, index: index)
        faces[index] = part
        return part
    }

    func contour(_ index: Int, ofFace f: Int) -> MeshPart {
        let face = face(f)
        synchronizeContours(of: face)
        if let part = face.contours[index] { return part }
        let part = MeshPart(.contour, table: self, index: index)
        part.face = face
        face.contours[index] = part
        return part
    }

    func edge(_ edge: SIMD2<Int>) -> MeshPart {
        let a = vertex(edge.x), b = vertex(edge.y)
        let key = EdgeKey(a, b)
        if let part = edges[key] { return part }
        let part = MeshPart(.edge, table: self, index: 0)
        part.vertices = [a, b]
        edges[key] = part
        return part
    }

    func component(_ index: Int, _ topology: Q3MeshTopology) -> MeshPart {
        let first = vertex(topology.components[index].vertices[0])
        if let part = components[ObjectIdentifier(first)] { return part }
        let part = MeshPart(.component, table: self, index: 0)
        part.vertices = [first]
        components[ObjectIdentifier(first)] = part
        return part
    }

    // MARK: Reading handles

    /// The part behind a handle: `kQ3ErrorInvalidParameter` for another kind of part, or another mesh's.
    func part(_ handle: OpaquePointer, _ kind: MeshPart.Kind) throws(Q3Error) -> MeshPart {
        let part = meshPart(handle)
        guard part.kind == kind, part.table === self, part.index >= 0 else { throw .invalidParameter }
        return part
    }

    func vertexIndex(_ handle: OpaquePointer) throws(Q3Error) -> Int {
        try part(handle, .vertex).index
    }

    func faceIndex(_ handle: OpaquePointer) throws(Q3Error) -> Int {
        try part(handle, .face).index
    }

    func contourIndex(_ handle: OpaquePointer) throws(Q3Error) -> (face: Int, contour: Int) {
        let part = try part(handle, .contour)
        guard let face = part.face, face.index >= 0 else { throw .invalidParameter }
        synchronizeContours(of: face)
        guard face.contours.indices.contains(part.index), face.contours[part.index] === part else { throw .invalidParameter }
        return (face.index, part.index)
    }

    /// An edge's vertices: `kQ3ErrorInvalidParameter` once no face runs along them.
    func edgeVertices(_ handle: OpaquePointer) throws(Q3Error) -> SIMD2<Int> {
        let part = try part(handle, .edge)
        let edge = SIMD2(part.vertices[0].index, part.vertices[1].index)
        guard edge.x >= 0, edge.y >= 0, !topology.faces(along: edge).isEmpty else { throw .invalidParameter }
        return edge
    }

    func componentIndex(_ handle: OpaquePointer) throws(Q3Error) -> Int {
        let vertex = try part(handle, .component).vertices[0].index
        guard vertex >= 0 else { throw .invalidParameter }
        return topology.vertexComponents[vertex]
    }

    // MARK: Following edits

    func addedVertex() { vertices.append(nil) }

    func addedFace() { faces.append(nil) }

    /// Faces removed, by their indices as they were, in order.
    func removeFaces(_ removed: [Int]) {
        for f in removed.reversed() {
            if let part = faces[f] { retire(part) }
            faces.remove(at: f)
        }
        for (index, part) in faces.enumerated() { part?.index = index }
    }

    func removeVertex(_ index: Int) {
        if let part = vertices[index] { retire(part) }
        vertices.remove(at: index)
        for (index, part) in vertices.enumerated() { part?.index = index }
    }

    /// `Q3Mesh_FaceToContour`: the face's contours move to the end of the container's.
    func moveContours(ofFace face: Int, into container: Int) {
        let from = self.face(face), to = self.face(container)
        synchronizeContours(of: from)
        synchronizeContours(of: to)
        for part in from.contours {
            part?.face = to
            part?.index += to.contours.count
        }
        to.contours += from.contours
        from.contours = []
        removeFaces([face])
    }

    /// `Q3Mesh_ContourToFace`: the contour's handle goes, and the face it makes is the last.
    func separateContour(_ contour: Int, ofFace face: Int) {
        let part = self.face(face)
        synchronizeContours(of: part)
        if let moved = part.contours.remove(at: contour) { retire(moved) }
        for (index, contour) in part.contours.enumerated() { contour?.index = index }
        faces.append(nil)
    }

    /// Lets go of the handles of parts a change elsewhere renumbered, should the mesh's vertices or faces no
    /// longer be the ones the table counts.
    func synchronize() {
        let data = data
        if vertices.count != data.vertices.count {
            for case let part? in vertices { retire(part) }
            vertices = Array(repeating: nil, count: data.vertices.count)
        }
        if faces.count != data.faces.count {
            for case let part? in faces { retire(part) }
            faces = Array(repeating: nil, count: data.faces.count)
        }
    }

    private func synchronizeContours(of face: MeshPart) {
        let count = data.faces[face.index].contours.count
        guard face.contours.count != count else { return }
        for case let part? in face.contours { retire(part) }
        face.contours = Array(repeating: nil, count: count)
    }

    private func retire(_ part: MeshPart) {
        part.index = -1
        retired.append(part)
        switch part.kind {
        case .face:
            for case let contour? in part.contours { retire(contour) }
            part.contours = []
        case .vertex:
            for (key, edge) in edges where edge.vertices.contains(where: { $0 === part }) {
                edges[key] = nil
                retire(edge)
            }
            if let component = components.removeValue(forKey: ObjectIdentifier(part)) { retire(component) }
        case .contour, .edge, .component:
            break
        }
    }
}

/// Every mesh's table, by the mesh's identity, among them those of meshes gone since a table was last made.
private let meshTables = Mutex<[ObjectIdentifier: MeshTable]>([:])

/// The table of a mesh's handles, made the first time a program edits or walks it.
func meshTable(_ mesh: Q3Mesh) -> MeshTable {
    let key = ObjectIdentifier(mesh)
    let found = meshTables.withLock { tables -> MeshTable? in
        guard let table = tables[key], table.mesh === mesh else { return nil }
        return table
    }
    if let found {
        found.synchronize()
        return found
    }
    let table = MeshTable(mesh)
    meshTables.withLock { tables in
        tables = tables.filter { $0.value.mesh != nil }
        tables[key] = table
    }
    return table
}

/// The part behind a handle, without checking its mesh.
private func meshPart(_ handle: OpaquePointer) -> MeshPart {
    Unmanaged<MeshPart>.fromOpaque(UnsafeRawPointer(handle)).takeUnretainedValue()
}

/// The table of the mesh a handle is a part of, for the functions given a part without its mesh:
/// `kQ3ErrorInvalidObject` once the mesh is gone.
private func owner(_ handle: OpaquePointer) throws(Q3Error) -> MeshTable {
    guard let mesh = meshPart(handle).table.mesh else { throw .invalidObject }
    return meshTable(mesh)
}

private func mesh(_ handle: TQ3GeometryObject) throws(Q3Error) -> (Q3Mesh, MeshTable) {
    let mesh = try geometry(handle, Q3MeshData.self)
    return (mesh, meshTable(mesh))
}

/// Stores NULL through a pointer whose header marks what it points to as never NULL, as `Q3Mesh_GetEdgeFaces`
/// does for a boundary edge's missing face.
private func storeNULL(_ pointer: UnsafeMutablePointer<OpaquePointer>) {
    UnsafeMutableRawPointer(pointer).storeBytes(of: nil, as: OpaquePointer?.self)
}

// MARK: - Making and editing

@c @implementation
public func Q3Mesh_New() -> TQ3GeometryObject? {
    newGeometry { () throws(Q3Error) in (Q3MeshData(vertices: [], faces: []), nil) }
}

@c @implementation
public func Q3Mesh_VertexNew(_ mesh: TQ3GeometryObject, _ vertex: UnsafePointer<TQ3Vertex3D>) -> TQ3MeshVertex? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3MeshVertex? in
        let (mesh, table) = try SceneQuickDraw3DABI.mesh(mesh)
        let new = try Q3Vertex3D(vertex.pointee)
        let index = mesh.data.addVertex(new)
        table.addedVertex()
        return table.vertex(index).handle
    }
}

/// A face of one contour through the vertices, which `kQ3ErrorParameterOutOfRange` refuses none of.
@c @implementation
public func Q3Mesh_FaceNew(_ mesh: TQ3GeometryObject, _ numVertices: TQ3Uns32, _ vertices: UnsafePointer<TQ3MeshVertex>,
                           _ attributeSet: TQ3AttributeSet?) -> TQ3MeshFace? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3MeshFace? in
        let (mesh, table) = try SceneQuickDraw3DABI.mesh(mesh)
        var contour: [Int] = []
        for vertex in UnsafeBufferPointer(start: vertices, count: Int(numVertices)) {
            contour.append(try table.vertexIndex(vertex))
        }
        guard !contour.isEmpty else { throw .parameterOutOfRange }
        let set = try setObject(attributeSet)
        let index = try mesh.data.addFace(contour, attributeSet: set)
        table.addedFace()
        return table.face(index).handle
    }
}

/// Deletes the vertex and every face it's in.
@c @implementation
public func Q3Mesh_VertexDelete(_ mesh: TQ3GeometryObject, _ vertex: TQ3MeshVertex) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let (mesh, table) = try SceneQuickDraw3DABI.mesh(mesh)
        guard meshPart(vertex).index >= 0 else { return }
        let index = try table.vertexIndex(vertex)
        table.removeFaces(mesh.data.removeVertex(index))
        table.removeVertex(index)
    }
}

/// Deletes the face, leaving its vertices.
@c @implementation
public func Q3Mesh_FaceDelete(_ mesh: TQ3GeometryObject, _ face: TQ3MeshFace) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let (mesh, table) = try SceneQuickDraw3DABI.mesh(mesh)
        guard meshPart(face).index >= 0 else { return }
        let index = try table.faceIndex(face)
        mesh.data.removeFace(index)
        table.removeFaces([index])
    }
}

/// The engine works a mesh's components out when they're asked for, so there are no updates to put off.
@c @implementation
public func Q3Mesh_DelayUpdates(_ mesh: TQ3GeometryObject) -> TQ3Status {
    attempt { () throws(Q3Error) in _ = try geometry(mesh, Q3MeshData.self) }
}

@c @implementation
public func Q3Mesh_ResumeUpdates(_ mesh: TQ3GeometryObject) -> TQ3Status {
    attempt { () throws(Q3Error) in _ = try geometry(mesh, Q3MeshData.self) }
}

/// Makes a face's contours holes in another face, and returns the first of them. The face and its attribute set
/// go; its contours' handles stay, in the container.
@c @implementation
public func Q3Mesh_FaceToContour(_ mesh: TQ3GeometryObject, _ containerFace: TQ3MeshFace, _ face: TQ3MeshFace) -> TQ3MeshContour? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3MeshContour? in
        let (mesh, table) = try SceneQuickDraw3DABI.mesh(mesh)
        let container = try table.faceIndex(containerFace), moving = try table.faceIndex(face)
        guard container != moving else { throw .invalidParameter }
        table.moveContours(ofFace: moving, into: container)
        let (newContainer, first) = mesh.data.moveContours(ofFace: moving, into: container)
        return table.contour(first, ofFace: newContainer).handle
    }
}

/// Takes the contour out of its face to make a face of its own. The contour's handle goes; a face's only contour
/// is the face already.
@c @implementation
public func Q3Mesh_ContourToFace(_ mesh: TQ3GeometryObject, _ contour: TQ3MeshContour) -> TQ3MeshFace? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3MeshFace? in
        let (mesh, table) = try SceneQuickDraw3DABI.mesh(mesh)
        let (face, index) = try table.contourIndex(contour)
        guard mesh.data.faces[face].contours.count > 1 else { return table.face(face).handle }
        table.separateContour(index, ofFace: face)
        return table.face(mesh.data.separateContour(index, ofFace: face)).handle
    }
}

// MARK: - The mesh

@c @implementation
public func Q3Mesh_GetNumComponents(_ mesh: TQ3GeometryObject, _ numComponents: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    attempt { () throws(Q3Error) in numComponents.pointee = TQ3Uns32(try SceneQuickDraw3DABI.mesh(mesh).1.topology.components.count) }
}

@c @implementation
public func Q3Mesh_GetNumEdges(_ mesh: TQ3GeometryObject, _ numEdges: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    attempt { () throws(Q3Error) in numEdges.pointee = TQ3Uns32(try SceneQuickDraw3DABI.mesh(mesh).1.topology.edges.count) }
}

@c @implementation
public func Q3Mesh_GetNumVertices(_ mesh: TQ3GeometryObject, _ numVertices: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    read(mesh, Q3MeshData.self) { numVertices.pointee = TQ3Uns32($0.vertices.count) }
}

@c @implementation
public func Q3Mesh_GetNumFaces(_ mesh: TQ3GeometryObject, _ numFaces: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    read(mesh, Q3MeshData.self) { numFaces.pointee = TQ3Uns32($0.faces.count) }
}

/// The corners that have attribute sets.
@c @implementation
public func Q3Mesh_GetNumCorners(_ mesh: TQ3GeometryObject, _ numCorners: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    read(mesh, Q3MeshData.self) { numCorners.pointee = TQ3Uns32($0.cornerCount) }
}

@c @implementation
public func Q3Mesh_GetOrientable(_ mesh: TQ3GeometryObject, _ orientable: UnsafeMutablePointer<TQ3Boolean>) -> TQ3Status {
    read(mesh, Q3MeshData.self) { orientable.pointee = TQ3Boolean($0.isOrientable) }
}

// MARK: - Components

/// Reads a component of the mesh.
private func component(_ mesh: TQ3GeometryObject, _ component: TQ3MeshComponent,
                       _ read: (Q3MeshData, Q3MeshComponent) -> Void) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let (mesh, table) = try SceneQuickDraw3DABI.mesh(mesh)
        read(mesh.data, table.topology.components[try table.componentIndex(component)])
    }
}

@c @implementation
public func Q3Mesh_GetComponentNumVertices(_ mesh: TQ3GeometryObject, _ component: TQ3MeshComponent,
                                           _ numVertices: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    SceneQuickDraw3DABI.component(mesh, component) { numVertices.pointee = TQ3Uns32($1.numVertices) }
}

@c @implementation
public func Q3Mesh_GetComponentNumEdges(_ mesh: TQ3GeometryObject, _ component: TQ3MeshComponent,
                                        _ numEdges: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    SceneQuickDraw3DABI.component(mesh, component) { numEdges.pointee = TQ3Uns32($1.numEdges) }
}

@c @implementation
public func Q3Mesh_GetComponentBoundingBox(_ mesh: TQ3GeometryObject, _ component: TQ3MeshComponent,
                                           _ boundingBox: UnsafeMutablePointer<TQ3BoundingBox>) -> TQ3Status {
    SceneQuickDraw3DABI.component(mesh, component) { boundingBox.pointee = TQ3BoundingBox($0.boundingBox(of: $1)) }
}

@c @implementation
public func Q3Mesh_GetComponentOrientable(_ mesh: TQ3GeometryObject, _ component: TQ3MeshComponent,
                                          _ orientable: UnsafeMutablePointer<TQ3Boolean>) -> TQ3Status {
    SceneQuickDraw3DABI.component(mesh, component) { orientable.pointee = TQ3Boolean($0.isOrientable($1)) }
}

// MARK: - Vertices

/// Reads or changes a vertex of the mesh, by its index.
private func vertex(_ mesh: TQ3GeometryObject, _ vertex: TQ3MeshVertex,
                    _ body: (Q3Mesh, MeshTable, Int) throws(Q3Error) -> Void) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let (mesh, table) = try SceneQuickDraw3DABI.mesh(mesh)
        try body(mesh, table, try table.vertexIndex(vertex))
    }
}

@c @implementation
public func Q3Mesh_GetVertexCoordinates(_ mesh: TQ3GeometryObject, _ vertex: TQ3MeshVertex,
                                        _ coordinates: UnsafeMutablePointer<TQ3Point3D>) -> TQ3Status {
    SceneQuickDraw3DABI.vertex(mesh, vertex) { mesh, _, v in coordinates.pointee = TQ3Point3D(mesh.data.vertices[v].point) }
}

/// The vertex's index until the mesh's vertices next change.
@c @implementation
public func Q3Mesh_GetVertexIndex(_ mesh: TQ3GeometryObject, _ vertex: TQ3MeshVertex, _ index: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    SceneQuickDraw3DABI.vertex(mesh, vertex) { _, _, v in index.pointee = TQ3Uns32(v) }
}

@c @implementation
public func Q3Mesh_GetVertexOnBoundary(_ mesh: TQ3GeometryObject, _ vertex: TQ3MeshVertex,
                                       _ onBoundary: UnsafeMutablePointer<TQ3Boolean>) -> TQ3Status {
    SceneQuickDraw3DABI.vertex(mesh, vertex) { _, table, v in onBoundary.pointee = TQ3Boolean(table.topology.isOnBoundary(vertex: v)) }
}

@c @implementation
public func Q3Mesh_GetVertexComponent(_ mesh: TQ3GeometryObject, _ vertex: TQ3MeshVertex,
                                      _ component: UnsafeMutablePointer<TQ3MeshComponent>) -> TQ3Status {
    SceneQuickDraw3DABI.vertex(mesh, vertex) { _, table, v in
        let topology = table.topology
        component.pointee = table.component(topology.vertexComponents[v], topology).handle
    }
}

/// Writes the vertex's attribute set, with a reference the caller disposes of, or NULL.
@c @implementation
public func Q3Mesh_GetVertexAttributeSet(_ mesh: TQ3GeometryObject, _ vertex: TQ3MeshVertex,
                                         _ attributeSet: UnsafeMutablePointer<TQ3AttributeSet?>) -> TQ3Status {
    SceneQuickDraw3DABI.vertex(mesh, vertex) { mesh, _, v in attributeSet.pointee = cSet(mesh.data.vertices[v].attributeSet) }
}

@c @implementation
public func Q3Mesh_SetVertexCoordinates(_ mesh: TQ3GeometryObject, _ vertex: TQ3MeshVertex,
                                        _ coordinates: UnsafePointer<TQ3Point3D>) -> TQ3Status {
    SceneQuickDraw3DABI.vertex(mesh, vertex) { mesh, _, v in mesh.data.vertices[v].point = coordinates.pointee.q3 }
}

@c @implementation
public func Q3Mesh_SetVertexAttributeSet(_ mesh: TQ3GeometryObject, _ vertex: TQ3MeshVertex, _ attributeSet: TQ3AttributeSet?) -> TQ3Status {
    SceneQuickDraw3DABI.vertex(mesh, vertex) { mesh, _, v throws(Q3Error) in
        mesh.data.vertices[v].attributeSet = try setObject(attributeSet)
    }
}

// MARK: - Faces

/// Reads or changes a face of the mesh, by its index.
private func face(_ mesh: TQ3GeometryObject, _ face: TQ3MeshFace,
                  _ body: (Q3Mesh, MeshTable, Int) throws(Q3Error) -> Void) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let (mesh, table) = try SceneQuickDraw3DABI.mesh(mesh)
        try body(mesh, table, try table.faceIndex(face))
    }
}

/// The vertices of all the face's contours.
@c @implementation
public func Q3Mesh_GetFaceNumVertices(_ mesh: TQ3GeometryObject, _ face: TQ3MeshFace, _ numVertices: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    SceneQuickDraw3DABI.face(mesh, face) { mesh, _, f in numVertices.pointee = TQ3Uns32(mesh.data.vertexCount(ofFace: f)) }
}

/// The plane ax + by + cz + d = 0 that best fits the face's outline.
@c @implementation
public func Q3Mesh_GetFacePlaneEquation(_ mesh: TQ3GeometryObject, _ face: TQ3MeshFace,
                                        _ planeEquation: UnsafeMutablePointer<TQ3PlaneEquation>) -> TQ3Status {
    SceneQuickDraw3DABI.face(mesh, face) { mesh, _, f in
        let (normal, constant) = mesh.data.planeEquation(ofFace: f)
        planeEquation.pointee = TQ3PlaneEquation(normal: TQ3Vector3D(normal), constant: constant)
    }
}

@c @implementation
public func Q3Mesh_GetFaceNumContours(_ mesh: TQ3GeometryObject, _ face: TQ3MeshFace, _ numContours: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    SceneQuickDraw3DABI.face(mesh, face) { mesh, _, f in numContours.pointee = TQ3Uns32(mesh.data.faces[f].contours.count) }
}

/// The face's index until the mesh's faces next change.
@c @implementation
public func Q3Mesh_GetFaceIndex(_ mesh: TQ3GeometryObject, _ face: TQ3MeshFace, _ index: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    SceneQuickDraw3DABI.face(mesh, face) { _, _, f in index.pointee = TQ3Uns32(f) }
}

/// The component of the face's first vertex: `kQ3ErrorInvalidParameter` for a face of no vertices.
@c @implementation
public func Q3Mesh_GetFaceComponent(_ mesh: TQ3GeometryObject, _ face: TQ3MeshFace,
                                    _ component: UnsafeMutablePointer<TQ3MeshComponent>) -> TQ3Status {
    SceneQuickDraw3DABI.face(mesh, face) { mesh, table, f throws(Q3Error) in
        guard let vertex = mesh.data.faces[f].contours.joined().first else { throw .invalidParameter }
        let topology = table.topology
        component.pointee = table.component(topology.vertexComponents[vertex], topology).handle
    }
}

/// Writes the face's attribute set, with a reference the caller disposes of, or NULL.
@c @implementation
public func Q3Mesh_GetFaceAttributeSet(_ mesh: TQ3GeometryObject, _ face: TQ3MeshFace,
                                       _ attributeSet: UnsafeMutablePointer<TQ3AttributeSet?>) -> TQ3Status {
    SceneQuickDraw3DABI.face(mesh, face) { mesh, _, f in attributeSet.pointee = cSet(mesh.data.faces[f].attributeSet) }
}

@c @implementation
public func Q3Mesh_SetFaceAttributeSet(_ mesh: TQ3GeometryObject, _ face: TQ3MeshFace, _ attributeSet: TQ3AttributeSet?) -> TQ3Status {
    SceneQuickDraw3DABI.face(mesh, face) { mesh, _, f throws(Q3Error) in
        mesh.data.faces[f].attributeSet = try setObject(attributeSet)
    }
}

// MARK: - Edges

/// Reads or changes an edge of the mesh, by its vertices' indices.
private func edge(_ mesh: TQ3GeometryObject, _ edge: TQ3MeshEdge,
                  _ body: (Q3Mesh, MeshTable, SIMD2<Int>) throws(Q3Error) -> Void) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let (mesh, table) = try SceneQuickDraw3DABI.mesh(mesh)
        try body(mesh, table, try table.edgeVertices(edge))
    }
}

@c @implementation
public func Q3Mesh_GetEdgeVertices(_ mesh: TQ3GeometryObject, _ edge: TQ3MeshEdge, _ vertex1: UnsafeMutablePointer<TQ3MeshVertex>,
                                   _ vertex2: UnsafeMutablePointer<TQ3MeshVertex>) -> TQ3Status {
    SceneQuickDraw3DABI.edge(mesh, edge) { _, table, e in
        vertex1.pointee = table.vertex(e.x).handle
        vertex2.pointee = table.vertex(e.y).handle
    }
}

/// The first two faces along the edge; a boundary edge's second is NULL.
@c @implementation
public func Q3Mesh_GetEdgeFaces(_ mesh: TQ3GeometryObject, _ edge: TQ3MeshEdge, _ face1: UnsafeMutablePointer<TQ3MeshFace>,
                                _ face2: UnsafeMutablePointer<TQ3MeshFace>) -> TQ3Status {
    SceneQuickDraw3DABI.edge(mesh, edge) { _, table, e in
        let faces = table.topology.faces(along: e)
        face1.pointee = table.face(faces[0]).handle
        if faces.count > 1 { face2.pointee = table.face(faces[1]).handle } else { storeNULL(face2) }
    }
}

@c @implementation
public func Q3Mesh_GetEdgeOnBoundary(_ mesh: TQ3GeometryObject, _ edge: TQ3MeshEdge, _ onBoundary: UnsafeMutablePointer<TQ3Boolean>) -> TQ3Status {
    SceneQuickDraw3DABI.edge(mesh, edge) { _, table, e in onBoundary.pointee = TQ3Boolean(table.topology.isOnBoundary(e)) }
}

@c @implementation
public func Q3Mesh_GetEdgeComponent(_ mesh: TQ3GeometryObject, _ edge: TQ3MeshEdge,
                                    _ component: UnsafeMutablePointer<TQ3MeshComponent>) -> TQ3Status {
    SceneQuickDraw3DABI.edge(mesh, edge) { _, table, e in
        let topology = table.topology
        component.pointee = table.component(topology.vertexComponents[e.x], topology).handle
    }
}

/// Writes the edge's attribute set, with a reference the caller disposes of, or NULL.
@c @implementation
public func Q3Mesh_GetEdgeAttributeSet(_ mesh: TQ3GeometryObject, _ edge: TQ3MeshEdge,
                                       _ attributeSet: UnsafeMutablePointer<TQ3AttributeSet?>) -> TQ3Status {
    SceneQuickDraw3DABI.edge(mesh, edge) { mesh, _, e in attributeSet.pointee = cSet(mesh.data.attributeSet(ofEdge: e)) }
}

@c @implementation
public func Q3Mesh_SetEdgeAttributeSet(_ mesh: TQ3GeometryObject, _ edge: TQ3MeshEdge, _ attributeSet: TQ3AttributeSet?) -> TQ3Status {
    SceneQuickDraw3DABI.edge(mesh, edge) { mesh, _, e throws(Q3Error) in
        mesh.data.setAttributeSet(try setObject(attributeSet), ofEdge: e)
    }
}

// MARK: - Contours and corners

@c @implementation
public func Q3Mesh_GetContourFace(_ mesh: TQ3GeometryObject, _ contour: TQ3MeshContour, _ face: UnsafeMutablePointer<TQ3MeshFace>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let table = try SceneQuickDraw3DABI.mesh(mesh).1
        face.pointee = table.face(try table.contourIndex(contour).face).handle
    }
}

@c @implementation
public func Q3Mesh_GetContourNumVertices(_ mesh: TQ3GeometryObject, _ contour: TQ3MeshContour,
                                         _ numVertices: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let (mesh, table) = try SceneQuickDraw3DABI.mesh(mesh)
        let (f, c) = try table.contourIndex(contour)
        numVertices.pointee = TQ3Uns32(mesh.data.faces[f].contours[c].count)
    }
}

/// Reads or changes the corner of a vertex in a face. A face the vertex isn't in posts
/// `kQ3NoticeMeshInvalidVertexFacePair` and fails.
private func corner(_ mesh: TQ3GeometryObject, _ vertex: TQ3MeshVertex, _ face: TQ3MeshFace,
                    _ body: (Q3Mesh, Int, Int) throws(Q3Error) -> Void) -> TQ3Status {
    attempt(failing: kQ3Failure) { () throws(Q3Error) -> TQ3Status in
        let (mesh, table) = try SceneQuickDraw3DABI.mesh(mesh)
        let v = try table.vertexIndex(vertex), f = try table.faceIndex(face)
        guard mesh.data.faces[f].contours.contains(where: { $0.contains(v) }) else {
            Q3ErrorManager.post(Q3Notice.meshInvalidVertexFacePair)
            return kQ3Failure
        }
        try body(mesh, v, f)
        return kQ3Success
    }
}

/// Writes the corner's attribute set, with a reference the caller disposes of, or NULL.
@c @implementation
public func Q3Mesh_GetCornerAttributeSet(_ mesh: TQ3GeometryObject, _ vertex: TQ3MeshVertex, _ face: TQ3MeshFace,
                                         _ attributeSet: UnsafeMutablePointer<TQ3AttributeSet?>) -> TQ3Status {
    corner(mesh, vertex, face) { mesh, v, f in attributeSet.pointee = cSet(mesh.data.cornerAttributeSet(vertex: v, face: f)) }
}

@c @implementation
public func Q3Mesh_SetCornerAttributeSet(_ mesh: TQ3GeometryObject, _ vertex: TQ3MeshVertex, _ face: TQ3MeshFace,
                                         _ attributeSet: TQ3AttributeSet?) -> TQ3Status {
    corner(mesh, vertex, face) { mesh, v, f throws(Q3Error) in
        mesh.data.setCornerAttributeSet(try setObject(attributeSet), vertex: v, face: f)
    }
}

// MARK: - Iterators

/// The parts an iterator walks, worked out again at each step.
private struct Walk {
    var count: Int
    var part: (Int) -> OpaquePointer
}

/// Starts walking the parts of what a handle names: the iterator keeps the handle and how many parts it has given.
private func first(_ owner: OpaquePointer, _ iterator: UnsafeMutablePointer<TQ3MeshIterator>,
                   _ walk: (OpaquePointer) throws(Q3Error) -> Walk) -> OpaquePointer? {
    attempt(failing: nil) { () throws(Q3Error) -> OpaquePointer? in
        iterator.pointee = TQ3MeshIterator()
        iterator.pointee.var1 = UnsafeMutableRawPointer(owner)
        return try step(iterator, walk)
    }
}

/// The next part, or NULL after the last.
private func next(_ iterator: UnsafeMutablePointer<TQ3MeshIterator>,
                  _ walk: (OpaquePointer) throws(Q3Error) -> Walk) -> OpaquePointer? {
    attempt(failing: nil) { () throws(Q3Error) -> OpaquePointer? in try step(iterator, walk) }
}

private func step(_ iterator: UnsafeMutablePointer<TQ3MeshIterator>,
                  _ walk: (OpaquePointer) throws(Q3Error) -> Walk) throws(Q3Error) -> OpaquePointer? {
    guard let owner = iterator.pointee.var1 else { return nil }
    let given = Int(bitPattern: iterator.pointee.var2)
    let parts = try walk(OpaquePointer(owner))
    guard given < parts.count else { return nil }
    iterator.pointee.var2 = UnsafeMutableRawPointer(bitPattern: given + 1)
    return parts.part(given)
}

private func walk(_ table: MeshTable, vertices: [Int]) -> Walk {
    Walk(count: vertices.count) { table.vertex(vertices[$0]).handle }
}

private func walk(_ table: MeshTable, faces: [Int]) -> Walk {
    Walk(count: faces.count) { table.face(faces[$0]).handle }
}

private func walk(_ table: MeshTable, edges: [SIMD2<Int>]) -> Walk {
    Walk(count: edges.count) { table.edge(edges[$0]).handle }
}

/// The faces other than `face` that run along any of the edges, each once, in the order of the edges.
private func faces(along edges: [SIMD2<Int>], besides face: Int, _ topology: Q3MeshTopology) -> [Int] {
    var seen: Set<Int> = [face]
    return edges.flatMap { topology.faces(along: $0) }.filter { seen.insert($0).inserted }
}

private func meshComponents(_ mesh: OpaquePointer) throws(Q3Error) -> Walk {
    let table = try SceneQuickDraw3DABI.mesh(mesh).1
    let topology = table.topology
    return Walk(count: topology.components.count) { table.component($0, topology).handle }
}

private func meshVertices(_ mesh: OpaquePointer) throws(Q3Error) -> Walk {
    let (mesh, table) = try SceneQuickDraw3DABI.mesh(mesh)
    return Walk(count: mesh.data.vertices.count) { table.vertex($0).handle }
}

private func meshFaces(_ mesh: OpaquePointer) throws(Q3Error) -> Walk {
    let (mesh, table) = try SceneQuickDraw3DABI.mesh(mesh)
    return Walk(count: mesh.data.faces.count) { table.face($0).handle }
}

private func meshEdges(_ mesh: OpaquePointer) throws(Q3Error) -> Walk {
    let table = try SceneQuickDraw3DABI.mesh(mesh).1
    return walk(table, edges: table.topology.edges)
}

private func componentVertices(_ component: OpaquePointer) throws(Q3Error) -> Walk {
    let table = try owner(component)
    return walk(table, vertices: table.topology.components[try table.componentIndex(component)].vertices)
}

private func componentEdges(_ component: OpaquePointer) throws(Q3Error) -> Walk {
    let table = try owner(component)
    return walk(table, edges: table.topology.components[try table.componentIndex(component)].edges)
}

private func vertexEdges(_ vertex: OpaquePointer) throws(Q3Error) -> Walk {
    let table = try owner(vertex)
    return walk(table, edges: table.topology.vertexEdges[try table.vertexIndex(vertex)])
}

private func vertexVertices(_ vertex: OpaquePointer) throws(Q3Error) -> Walk {
    let table = try owner(vertex)
    return walk(table, vertices: table.topology.neighbors(of: try table.vertexIndex(vertex)))
}

private func vertexFaces(_ vertex: OpaquePointer) throws(Q3Error) -> Walk {
    let table = try owner(vertex)
    return walk(table, faces: table.topology.vertexFaces[try table.vertexIndex(vertex)])
}

private func faceEdges(_ face: OpaquePointer) throws(Q3Error) -> Walk {
    let table = try owner(face)
    return walk(table, edges: table.data.edges(ofFace: try table.faceIndex(face)))
}

/// Every contour's vertices, a vertex a contour visits twice given twice.
private func faceVertices(_ face: OpaquePointer) throws(Q3Error) -> Walk {
    let table = try owner(face)
    return walk(table, vertices: Array(table.data.faces[try table.faceIndex(face)].contours.joined()))
}

/// The faces that share an edge with the face.
private func faceFaces(_ face: OpaquePointer) throws(Q3Error) -> Walk {
    let table = try owner(face)
    let f = try table.faceIndex(face)
    return walk(table, faces: faces(along: table.data.edges(ofFace: f), besides: f, table.topology))
}

private func faceContours(_ face: OpaquePointer) throws(Q3Error) -> Walk {
    let table = try owner(face)
    let f = try table.faceIndex(face)
    return Walk(count: table.data.faces[f].contours.count) { table.contour($0, ofFace: f).handle }
}

private func contourEdges(_ contour: OpaquePointer) throws(Q3Error) -> Walk {
    let table = try owner(contour)
    let (f, c) = try table.contourIndex(contour)
    return walk(table, edges: table.data.edges(ofContour: c, face: f))
}

private func contourVertices(_ contour: OpaquePointer) throws(Q3Error) -> Walk {
    let table = try owner(contour)
    let (f, c) = try table.contourIndex(contour)
    return walk(table, vertices: table.data.faces[f].contours[c])
}

/// The faces besides its own that share an edge with the contour.
private func contourFaces(_ contour: OpaquePointer) throws(Q3Error) -> Walk {
    let table = try owner(contour)
    let (f, c) = try table.contourIndex(contour)
    return walk(table, faces: faces(along: table.data.edges(ofContour: c, face: f), besides: f, table.topology))
}

@c @implementation
public func Q3Mesh_FirstMeshComponent(_ mesh: TQ3GeometryObject, _ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshComponent? {
    first(mesh, iterator, meshComponents)
}

@c @implementation
public func Q3Mesh_NextMeshComponent(_ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshComponent? {
    next(iterator, meshComponents)
}

@c @implementation
public func Q3Mesh_FirstComponentVertex(_ component: TQ3MeshComponent, _ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshVertex? {
    first(component, iterator, componentVertices)
}

@c @implementation
public func Q3Mesh_NextComponentVertex(_ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshVertex? {
    next(iterator, componentVertices)
}

@c @implementation
public func Q3Mesh_FirstComponentEdge(_ component: TQ3MeshComponent, _ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshEdge? {
    first(component, iterator, componentEdges)
}

@c @implementation
public func Q3Mesh_NextComponentEdge(_ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshEdge? {
    next(iterator, componentEdges)
}

@c @implementation
public func Q3Mesh_FirstMeshVertex(_ mesh: TQ3GeometryObject, _ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshVertex? {
    first(mesh, iterator, meshVertices)
}

@c @implementation
public func Q3Mesh_NextMeshVertex(_ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshVertex? {
    next(iterator, meshVertices)
}

@c @implementation
public func Q3Mesh_FirstMeshFace(_ mesh: TQ3GeometryObject, _ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshFace? {
    first(mesh, iterator, meshFaces)
}

@c @implementation
public func Q3Mesh_NextMeshFace(_ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshFace? {
    next(iterator, meshFaces)
}

@c @implementation
public func Q3Mesh_FirstMeshEdge(_ mesh: TQ3GeometryObject, _ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshEdge? {
    first(mesh, iterator, meshEdges)
}

@c @implementation
public func Q3Mesh_NextMeshEdge(_ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshEdge? {
    next(iterator, meshEdges)
}

/// The edges at the vertex, in the order of the mesh's edges.
@c @implementation
public func Q3Mesh_FirstVertexEdge(_ vertex: TQ3MeshVertex, _ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshEdge? {
    first(vertex, iterator, vertexEdges)
}

@c @implementation
public func Q3Mesh_NextVertexEdge(_ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshEdge? {
    next(iterator, vertexEdges)
}

/// The vertices at the other ends of the vertex's edges.
@c @implementation
public func Q3Mesh_FirstVertexVertex(_ vertex: TQ3MeshVertex, _ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshVertex? {
    first(vertex, iterator, vertexVertices)
}

@c @implementation
public func Q3Mesh_NextVertexVertex(_ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshVertex? {
    next(iterator, vertexVertices)
}

/// The faces the vertex is in, in the mesh's order.
@c @implementation
public func Q3Mesh_FirstVertexFace(_ vertex: TQ3MeshVertex, _ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshFace? {
    first(vertex, iterator, vertexFaces)
}

@c @implementation
public func Q3Mesh_NextVertexFace(_ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshFace? {
    next(iterator, vertexFaces)
}

/// The edges of all the face's contours, in the order they run.
@c @implementation
public func Q3Mesh_FirstFaceEdge(_ face: TQ3MeshFace, _ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshEdge? {
    first(face, iterator, faceEdges)
}

@c @implementation
public func Q3Mesh_NextFaceEdge(_ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshEdge? {
    next(iterator, faceEdges)
}

/// The vertices of all the face's contours, in the order they run.
@c @implementation
public func Q3Mesh_FirstFaceVertex(_ face: TQ3MeshFace, _ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshVertex? {
    first(face, iterator, faceVertices)
}

@c @implementation
public func Q3Mesh_NextFaceVertex(_ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshVertex? {
    next(iterator, faceVertices)
}

/// The faces that share an edge with the face.
@c @implementation
public func Q3Mesh_FirstFaceFace(_ face: TQ3MeshFace, _ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshFace? {
    first(face, iterator, faceFaces)
}

@c @implementation
public func Q3Mesh_NextFaceFace(_ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshFace? {
    next(iterator, faceFaces)
}

/// The face's outline, then its holes.
@c @implementation
public func Q3Mesh_FirstFaceContour(_ face: TQ3MeshFace, _ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshContour? {
    first(face, iterator, faceContours)
}

@c @implementation
public func Q3Mesh_NextFaceContour(_ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshContour? {
    next(iterator, faceContours)
}

@c @implementation
public func Q3Mesh_FirstContourEdge(_ contour: TQ3MeshContour, _ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshEdge? {
    first(contour, iterator, contourEdges)
}

@c @implementation
public func Q3Mesh_NextContourEdge(_ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshEdge? {
    next(iterator, contourEdges)
}

@c @implementation
public func Q3Mesh_FirstContourVertex(_ contour: TQ3MeshContour, _ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshVertex? {
    first(contour, iterator, contourVertices)
}

@c @implementation
public func Q3Mesh_NextContourVertex(_ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshVertex? {
    next(iterator, contourVertices)
}

/// The faces besides its own that share an edge with the contour.
@c @implementation
public func Q3Mesh_FirstContourFace(_ contour: TQ3MeshContour, _ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshFace? {
    first(contour, iterator, contourFaces)
}

@c @implementation
public func Q3Mesh_NextContourFace(_ iterator: UnsafeMutablePointer<TQ3MeshIterator>) -> TQ3MeshFace? {
    next(iterator, contourFaces)
}
