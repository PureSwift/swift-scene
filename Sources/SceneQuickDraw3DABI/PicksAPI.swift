// QD3DPick.h: picks, their hit lists, and shape parts.

import CQuickDraw3D
import SceneQuickDraw3D

/// The pick details QuickDraw 3D has, up to UV: Quesa's triangle mesh face and barycentric details are refused.
private let pickDetails: TQ3PickDetail = (1 << 10) - 1

extension Q3PickData {
    init(_ data: TQ3PickData) throws(Q3Error) {
        guard data.mask & ~pickDetails == 0 else { throw .parameterOutOfRange }
        self.init(sort: try enumValue(data.sort.rawValue), mask: Q3PickDetail(rawValue: data.mask),
                  numHitsToReturn: Int(data.numHitsToReturn))
    }
}

extension TQ3PickData {
    init(_ data: Q3PickData) {
        self.init(sort: TQ3PickSort(rawValue: data.sort.rawValue), mask: data.mask.rawValue,
                  numHitsToReturn: TQ3Uns32(clamping: data.numHitsToReturn))
    }
}

extension TQ3Ray3D {
    init(_ ray: Q3Ray3D) { self.init(origin: TQ3Point3D(ray.origin), direction: TQ3Vector3D(ray.direction)) }
    var q3: Q3Ray3D { Q3Ray3D(origin: origin.q3, direction: direction.q3) }
}

private func pick(_ handle: TQ3PickObject) throws(Q3Error) -> Q3Pick {
    try object(handle, as: Q3Pick.self)
}

/// A pick's hit, or nil past the end of its list.
private func hit(_ handle: TQ3PickObject, _ index: TQ3Uns32) throws(Q3Error) -> Q3Hit? {
    let hits = try pick(handle).hits
    return Int(index) < hits.count ? hits[Int(index)] : nil
}

// MARK: - Picks

@c @implementation
public func Q3Pick_GetType(_ pick: TQ3PickObject) -> TQ3ObjectType {
    subtype(of: pick, below: .pick)
}

@c @implementation
public func Q3Pick_GetData(_ pick: TQ3PickObject, _ data: UnsafeMutablePointer<TQ3PickData>) -> TQ3Status {
    attempt { () throws(Q3Error) in data.pointee = TQ3PickData(try SceneQuickDraw3DABI.pick(pick).data) }
}

@c @implementation
public func Q3Pick_SetData(_ pick: TQ3PickObject, _ data: UnsafePointer<TQ3PickData>) -> TQ3Status {
    attempt { () throws(Q3Error) in try SceneQuickDraw3DABI.pick(pick).data = try Q3PickData(data.pointee) }
}

/// The tolerances of the picks that have them: window point and world ray picks.
private func tolerances(_ handle: TQ3PickObject) throws(Q3Error) -> (vertex: Float, edge: Float) {
    switch try pick(handle) {
    case let pick as Q3WindowPointPick: (pick.vertexTolerance, pick.edgeTolerance)
    case let pick as Q3WorldRayPick: (pick.vertexTolerance, pick.edgeTolerance)
    default: throw .invalidObjectType
    }
}

private func setTolerance(_ handle: TQ3PickObject, vertex: Float? = nil, edge: Float? = nil) throws(Q3Error) {
    switch try pick(handle) {
    case let pick as Q3WindowPointPick:
        pick.vertexTolerance = vertex ?? pick.vertexTolerance
        pick.edgeTolerance = edge ?? pick.edgeTolerance
    case let pick as Q3WorldRayPick:
        pick.vertexTolerance = vertex ?? pick.vertexTolerance
        pick.edgeTolerance = edge ?? pick.edgeTolerance
    default:
        throw .invalidObjectType
    }
}

@c @implementation
public func Q3Pick_GetVertexTolerance(_ pick: TQ3PickObject, _ vertexTolerance: UnsafeMutablePointer<Float>) -> TQ3Status {
    attempt { () throws(Q3Error) in vertexTolerance.pointee = try tolerances(pick).vertex }
}

@c @implementation
public func Q3Pick_GetEdgeTolerance(_ pick: TQ3PickObject, _ edgeTolerance: UnsafeMutablePointer<Float>) -> TQ3Status {
    attempt { () throws(Q3Error) in edgeTolerance.pointee = try tolerances(pick).edge }
}

@c @implementation
public func Q3Pick_SetVertexTolerance(_ pick: TQ3PickObject, _ vertexTolerance: Float) -> TQ3Status {
    attempt { () throws(Q3Error) in try setTolerance(pick, vertex: vertexTolerance) }
}

@c @implementation
public func Q3Pick_SetEdgeTolerance(_ pick: TQ3PickObject, _ edgeTolerance: Float) -> TQ3Status {
    attempt { () throws(Q3Error) in try setTolerance(pick, edge: edgeTolerance) }
}

@c @implementation
public func Q3Pick_GetNumHits(_ pick: TQ3PickObject, _ numHits: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    attempt { () throws(Q3Error) in numHits.pointee = TQ3Uns32(clamping: try SceneQuickDraw3DABI.pick(pick).numHits) }
}

@c @implementation
public func Q3Pick_EmptyHitList(_ pick: TQ3PickObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try SceneQuickDraw3DABI.pick(pick).emptyHitList() }
}

/// Writes no details and fails without posting an error past the end of the list, as Quesa does.
@c @implementation
public func Q3Pick_GetPickDetailValidMask(_ pick: TQ3PickObject, _ index: TQ3Uns32,
                                         _ pickDetailValidMask: UnsafeMutablePointer<TQ3PickDetail>) -> TQ3Status {
    attempt(failing: kQ3Failure) { () throws(Q3Error) -> TQ3Status in
        guard let hit = try hit(pick, index) else {
            pickDetailValidMask.pointee = 0
            return kQ3Failure
        }
        pickDetailValidMask.pointee = hit.validMask.rawValue & pickDetails
        return kQ3Success
    }
}

/// The groups' positions along a hit's path, from its root group down, which the caller frees with
/// `Q3HitPath_EmptyData`.
private func hitPath(_ path: Q3HitPath) -> TQ3HitPath {
    guard let root = path.rootGroup else { return TQ3HitPath(rootGroup: nil, depth: 0, positions: nil) }
    let positions = UnsafeMutablePointer<TQ3GroupPosition?>.allocate(capacity: max(path.depth, 1))
    var group: Q3Group? = root
    for (level, index) in path.positions.enumerated() {
        positions[level] = group.flatMap { index < $0.objectPositions.count ? $0.objectPositions[index].c : nil }
        group = group.flatMap { index < $0.objects.count ? $0.objects[index] as? Q3Group : nil }
    }
    return TQ3HitPath(rootGroup: reference(root), depth: TQ3Uns32(path.depth), positions: positions)
}

/// Writes one detail of a hit, as the type its mask names: a path, an object and a shape part come with what the
/// caller disposes of. A detail the hit lacks, or an index past the end of the list, fails without posting an
/// error, as Quesa does.
@c @implementation
public func Q3Pick_GetPickDetailData(_ pick: TQ3PickObject, _ index: TQ3Uns32, _ pickDetailValue: TQ3PickDetail,
                                     _ detailData: UnsafeMutableRawPointer) -> TQ3Status {
    attempt(failing: kQ3Failure) { () throws(Q3Error) -> TQ3Status in
        let detail = Q3PickDetail(rawValue: pickDetailValue)
        guard let hit = try hit(pick, index), pickDetailValue & pickDetails != 0, hit.validMask.isSuperset(of: detail) else {
            return kQ3Failure
        }
        func write<T>(_ value: T) { detailData.assumingMemoryBound(to: T.self).pointee = value }
        switch detail {
        case .pickID: write(hit.pickID)
        case .path: write(hitPath(hit.path))
        case .object:
            guard let object = hit.object else { return kQ3Failure }
            write(reference(object) as TQ3Object)
        case .localToWorldMatrix: write(TQ3Matrix4x4(hit.localToWorld))
        case .xyz: write(TQ3Point3D(hit.xyz))
        case .distance: write(hit.distance)
        case .normal: write(TQ3Vector3D(hit.normal))
        case .shapePart:
            guard let part = hit.shapePart else { return kQ3Failure }
            write(reference(part) as TQ3Object)
        case .pickPart: write(hit.pickPart.rawValue as TQ3PickParts)
        case .uv: write(TQ3Param2D(hit.uv))
        default: throw .parameterOutOfRange
        }
        return kQ3Success
    }
}

@c @implementation
public func Q3HitPath_EmptyData(_ hitPath: UnsafeMutablePointer<TQ3HitPath>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        dispose(hitPath.pointee.rootGroup)
        hitPath.pointee.positions?.deallocate()
        hitPath.pointee = TQ3HitPath(rootGroup: nil, depth: 0, positions: nil)
    }
}

/// Everything a hit has, in QuickDraw 3D 1.5's one structure: the details it lacks are zero, and its valid mask
/// says which it has. It comes with a reference to the object, the shape part and the path's root group.
@c @implementation
public func Q3Pick_GetHitData(_ pick: TQ3PickObject, _ index: TQ3Uns32, _ hitData: UnsafeMutablePointer<TQ3HitData>) -> TQ3Status {
    attempt(failing: kQ3Failure) { () throws(Q3Error) -> TQ3Status in
        var data = TQ3HitData()
        guard let hit = try hit(pick, index) else {
            hitData.pointee = data
            return kQ3Failure
        }
        let mask = hit.validMask
        data.validMask = mask.rawValue & pickDetails
        data.part = hit.pickPart.rawValue as TQ3PickParts
        if mask.contains(.pickID) { data.pickID = hit.pickID }
        if mask.contains(.path) { data.path = hitPath(hit.path) }
        if mask.contains(.object) { data.object = hit.object.map(reference) }
        if mask.contains(.localToWorldMatrix) { data.localToWorldMatrix = TQ3Matrix4x4(hit.localToWorld) }
        if mask.contains(.xyz) { data.xyz = TQ3Point3D(hit.xyz) }
        if mask.contains(.distance) { data.distance = hit.distance }
        if mask.contains(.normal) { data.normal = TQ3Vector3D(hit.normal) }
        if mask.contains(.shapePart) { data.shapePart = hit.shapePart.map(reference) }
        hitData.pointee = data
        return kQ3Success
    }
}

@c @implementation
public func Q3Hit_EmptyData(_ hitData: UnsafeMutablePointer<TQ3HitData>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        dispose(hitData.pointee.path.rootGroup)
        hitData.pointee.path.positions?.deallocate()
        dispose(hitData.pointee.object)
        dispose(hitData.pointee.shapePart)
        hitData.pointee = TQ3HitData()
    }
}

// MARK: - Window point picks

private func windowPointPick(_ handle: TQ3PickObject) throws(Q3Error) -> Q3WindowPointPick {
    try object(handle, as: Q3WindowPointPick.self)
}

@c @implementation
public func Q3WindowPointPick_New(_ data: UnsafePointer<TQ3WindowPointPickData>) -> TQ3PickObject? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3PickObject? in
        let data = data.pointee
        return handle(Q3WindowPointPick(point: data.point.q3, vertexTolerance: data.vertexTolerance,
                                        edgeTolerance: data.edgeTolerance, data: try Q3PickData(data.data)))
    }
}

@c @implementation
public func Q3WindowPointPick_GetPoint(_ pick: TQ3PickObject, _ point: UnsafeMutablePointer<TQ3Point2D>) -> TQ3Status {
    attempt { () throws(Q3Error) in point.pointee = TQ3Point2D(try windowPointPick(pick).point) }
}

@c @implementation
public func Q3WindowPointPick_SetPoint(_ pick: TQ3PickObject, _ point: UnsafePointer<TQ3Point2D>) -> TQ3Status {
    attempt { () throws(Q3Error) in try windowPointPick(pick).point = point.pointee.q3 }
}

@c @implementation
public func Q3WindowPointPick_GetData(_ pick: TQ3PickObject, _ data: UnsafeMutablePointer<TQ3WindowPointPickData>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let pick = try windowPointPick(pick)
        data.pointee = TQ3WindowPointPickData(data: TQ3PickData(pick.data), point: TQ3Point2D(pick.point),
                                              vertexTolerance: pick.vertexTolerance, edgeTolerance: pick.edgeTolerance)
    }
}

@c @implementation
public func Q3WindowPointPick_SetData(_ pick: TQ3PickObject, _ data: UnsafePointer<TQ3WindowPointPickData>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let pick = try windowPointPick(pick)
        let data = data.pointee
        pick.data = try Q3PickData(data.data)
        pick.point = data.point.q3
        pick.vertexTolerance = data.vertexTolerance
        pick.edgeTolerance = data.edgeTolerance
    }
}

// MARK: - Window rect picks

private func windowRectPick(_ handle: TQ3PickObject) throws(Q3Error) -> Q3WindowRectPick {
    try object(handle, as: Q3WindowRectPick.self)
}

@c @implementation
public func Q3WindowRectPick_New(_ data: UnsafePointer<TQ3WindowRectPickData>) -> TQ3PickObject? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3PickObject? in
        let data = data.pointee
        return handle(Q3WindowRectPick(rect: data.rect.q3, data: try Q3PickData(data.data)))
    }
}

@c @implementation
public func Q3WindowRectPick_GetRect(_ pick: TQ3PickObject, _ rect: UnsafeMutablePointer<TQ3Area>) -> TQ3Status {
    attempt { () throws(Q3Error) in rect.pointee = TQ3Area(try windowRectPick(pick).rect) }
}

@c @implementation
public func Q3WindowRectPick_SetRect(_ pick: TQ3PickObject, _ rect: UnsafePointer<TQ3Area>) -> TQ3Status {
    attempt { () throws(Q3Error) in try windowRectPick(pick).rect = rect.pointee.q3 }
}

@c @implementation
public func Q3WindowRectPick_GetData(_ pick: TQ3PickObject, _ data: UnsafeMutablePointer<TQ3WindowRectPickData>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let pick = try windowRectPick(pick)
        data.pointee = TQ3WindowRectPickData(data: TQ3PickData(pick.data), rect: TQ3Area(pick.rect))
    }
}

@c @implementation
public func Q3WindowRectPick_SetData(_ pick: TQ3PickObject, _ data: UnsafePointer<TQ3WindowRectPickData>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let pick = try windowRectPick(pick)
        let data = data.pointee
        pick.data = try Q3PickData(data.data)
        pick.rect = data.rect.q3
    }
}

// MARK: - World ray picks

private func worldRayPick(_ handle: TQ3PickObject) throws(Q3Error) -> Q3WorldRayPick {
    try object(handle, as: Q3WorldRayPick.self)
}

@c @implementation
public func Q3WorldRayPick_New(_ data: UnsafePointer<TQ3WorldRayPickData>) -> TQ3PickObject? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3PickObject? in
        let data = data.pointee
        return handle(Q3WorldRayPick(ray: data.ray.q3, vertexTolerance: data.vertexTolerance,
                                     edgeTolerance: data.edgeTolerance, data: try Q3PickData(data.data)))
    }
}

@c @implementation
public func Q3WorldRayPick_GetRay(_ pick: TQ3PickObject, _ ray: UnsafeMutablePointer<TQ3Ray3D>) -> TQ3Status {
    attempt { () throws(Q3Error) in ray.pointee = TQ3Ray3D(try worldRayPick(pick).ray) }
}

@c @implementation
public func Q3WorldRayPick_SetRay(_ pick: TQ3PickObject, _ ray: UnsafePointer<TQ3Ray3D>) -> TQ3Status {
    attempt { () throws(Q3Error) in try worldRayPick(pick).ray = ray.pointee.q3 }
}

@c @implementation
public func Q3WorldRayPick_GetData(_ pick: TQ3PickObject, _ data: UnsafeMutablePointer<TQ3WorldRayPickData>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let pick = try worldRayPick(pick)
        data.pointee = TQ3WorldRayPickData(data: TQ3PickData(pick.data), ray: TQ3Ray3D(pick.ray),
                                           vertexTolerance: pick.vertexTolerance, edgeTolerance: pick.edgeTolerance)
    }
}

@c @implementation
public func Q3WorldRayPick_SetData(_ pick: TQ3PickObject, _ data: UnsafePointer<TQ3WorldRayPickData>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let pick = try worldRayPick(pick)
        let data = data.pointee
        pick.data = try Q3PickData(data.data)
        pick.ray = data.ray.q3
        pick.vertexTolerance = data.vertexTolerance
        pick.edgeTolerance = data.edgeTolerance
    }
}

// MARK: - Shape parts

@c @implementation
public func Q3ShapePart_GetType(_ shapePartObject: TQ3ShapePartObject) -> TQ3ObjectType {
    subtype(of: shapePartObject, below: .shapePart)
}

@c @implementation
public func Q3MeshPart_GetType(_ meshPartObject: TQ3MeshPartObject) -> TQ3ObjectType {
    subtype(of: meshPartObject, below: .meshPart)
}

/// The mesh a picked part belongs to, with its handles: `kQ3ErrorInvalidObject` once the mesh is gone.
private func meshTable<Part: Q3MeshPart>(of handle: TQ3MeshPartObject, as type: Part.Type) throws(Q3Error) -> (Part, Q3MeshData, MeshTable) {
    let part = try object(handle, as: type)
    guard let mesh = part.mesh else { throw .invalidObject }
    return (part, mesh.data, meshTable(mesh))
}

/// The component of the mesh, as it is now, that holds the part.
@c @implementation
public func Q3MeshPart_GetComponent(_ meshPartObject: TQ3MeshPartObject, _ component: UnsafeMutablePointer<TQ3MeshComponent>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let (part, _, table) = try meshTable(of: meshPartObject, as: Q3MeshPart.self)
        guard let first = part.component?.vertices.first else { throw .invalidParameter }
        let topology = table.topology
        component.pointee = table.component(topology.vertexComponents[first], topology).handle
    }
}

@c @implementation
public func Q3MeshFacePart_GetFace(_ meshFacePartObject: TQ3MeshFacePartObject, _ face: UnsafeMutablePointer<TQ3MeshFace>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let (part, data, table) = try meshTable(of: meshFacePartObject, as: Q3MeshFacePart.self)
        face.pointee = table.face(try checked(TQ3Uns32(truncatingIfNeeded: part.face), below: data.faces.count)).handle
    }
}

@c @implementation
public func Q3MeshEdgePart_GetEdge(_ meshEdgePartObject: TQ3MeshEdgePartObject, _ edge: UnsafeMutablePointer<TQ3MeshEdge>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let (part, data, table) = try meshTable(of: meshEdgePartObject, as: Q3MeshEdgePart.self)
        guard data.vertices.indices.contains(part.vertices.x), data.vertices.indices.contains(part.vertices.y) else {
            throw .parameterOutOfRange
        }
        edge.pointee = table.edge(part.vertices).handle
    }
}

@c @implementation
public func Q3MeshVertexPart_GetVertex(_ meshVertexPartObject: TQ3MeshVertexPartObject, _ vertex: UnsafeMutablePointer<TQ3MeshVertex>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let (part, data, table) = try meshTable(of: meshVertexPartObject, as: Q3MeshVertexPart.self)
        vertex.pointee = table.vertex(try checked(TQ3Uns32(truncatingIfNeeded: part.vertex), below: data.vertices.count)).handle
    }
}

/// Writes the part's shape with a reference the caller disposes of.
@c @implementation
public func Q3ShapePart_GetShape(_ shapePartObject: TQ3ShapePartObject, _ shapeObject: UnsafeMutablePointer<TQ3ShapeObject>) -> TQ3Status {
    attempt { () throws(Q3Error) in shapeObject.pointee = reference(try object(shapePartObject, as: Q3ShapePart.self).shape) }
}
