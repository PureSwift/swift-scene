// QD3DGeometry.h: boxes, and the disks, ellipsoids, cones, cylinders and tori.
//
// Their data crosses as GeometryAPI.swift's does: `GetData` adds a reference to each attribute set it hands out,
// and allocates a box's face sets; `EmptyData` gives them up and zeroes the struct. A NULL data pointer is refused,
// as QuickDraw 3D 1.6 makes no default geometry.

import CQuickDraw3D
import SceneQuickDraw3D

/// The data a `New`, `Submit` or `SetData` function reads: `kQ3ErrorNULLParameter` for none.
func pointee<T>(_ data: UnsafePointer<T>?) throws(Q3Error) -> T {
    guard let data else { throw .nullParameter }
    return data.pointee
}

/// The attribute set as the caller's: with a reference it disposes of, or NULL.
func cSet(_ set: Q3AttributeSet?) -> TQ3AttributeSet? { set.map(reference) }

// MARK: - Box

/// A box's six faces' sets, as `TQ3BoxData.faceAttributeSet` holds them.
private let boxFaces = 6

private func box(_ data: TQ3BoxData) throws(Q3Error) -> (Q3BoxData, Q3AttributeSet?) {
    var faces: [Q3AttributeSet?] = []
    for set in elements(data.faceAttributeSet, data.faceAttributeSet == nil ? 0 : TQ3Uns32(boxFaces)) {
        faces.append(try setObject(set))
    }
    return (Q3BoxData(origin: data.origin.q3, orientation: data.orientation.q3, majorAxis: data.majorAxis.q3,
                      minorAxis: data.minorAxis.q3, faceAttributeSets: faces),
            try setObject(data.boxAttributeSet))
}

@c @implementation
public func Q3Box_New(_ boxData: UnsafePointer<TQ3BoxData>?) -> TQ3GeometryObject? {
    newGeometry { () throws(Q3Error) in try box(pointee(boxData)) }
}

@c @implementation
public func Q3Box_Submit(_ boxData: UnsafePointer<TQ3BoxData>, _ view: TQ3ViewObject) -> TQ3Status {
    submitGeometry(view) { () throws(Q3Error) in try box(boxData.pointee) }
}

@c @implementation
public func Q3Box_SetData(_ box: TQ3GeometryObject, _ boxData: UnsafePointer<TQ3BoxData>) -> TQ3Status {
    setData(box) { () throws(Q3Error) in try SceneQuickDraw3DABI.box(boxData.pointee) }
}

/// The face sets come as an array of six, or NULL when the box has none.
@c @implementation
public func Q3Box_GetData(_ box: TQ3GeometryObject, _ boxData: UnsafeMutablePointer<TQ3BoxData>) -> TQ3Status {
    getData(box, Q3BoxData.self) { data, set in
        let faces = data.faceAttributeSets.contains { $0 != nil }
            ? allocate((0..<boxFaces).map { $0 < data.faceAttributeSets.count ? cSet(data.faceAttributeSets[$0]) : nil })
            : nil
        boxData.pointee = TQ3BoxData(origin: TQ3Point3D(data.origin), orientation: TQ3Vector3D(data.orientation),
                                     majorAxis: TQ3Vector3D(data.majorAxis), minorAxis: TQ3Vector3D(data.minorAxis),
                                     faceAttributeSet: faces, boxAttributeSet: cSet(set))
    }
}

@c @implementation
public func Q3Box_EmptyData(_ boxData: UnsafeMutablePointer<TQ3BoxData>) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    if let faces = boxData.pointee.faceAttributeSet {
        for set in elements(faces, TQ3Uns32(boxFaces)) { dispose(set) }
        faces.deallocate()
    }
    dispose(boxData.pointee.boxAttributeSet)
    zero(boxData)
    return kQ3Success
}

@c @implementation
public func Q3Box_SetOrigin(_ box: TQ3GeometryObject, _ origin: UnsafePointer<TQ3Point3D>) -> TQ3Status {
    change(box, Q3BoxData.self) { $0.origin = origin.pointee.q3 }
}

@c @implementation
public func Q3Box_SetOrientation(_ box: TQ3GeometryObject, _ orientation: UnsafePointer<TQ3Vector3D>) -> TQ3Status {
    change(box, Q3BoxData.self) { $0.orientation = orientation.pointee.q3 }
}

@c @implementation
public func Q3Box_SetMajorAxis(_ box: TQ3GeometryObject, _ majorAxis: UnsafePointer<TQ3Vector3D>) -> TQ3Status {
    change(box, Q3BoxData.self) { $0.majorAxis = majorAxis.pointee.q3 }
}

@c @implementation
public func Q3Box_SetMinorAxis(_ box: TQ3GeometryObject, _ minorAxis: UnsafePointer<TQ3Vector3D>) -> TQ3Status {
    change(box, Q3BoxData.self) { $0.minorAxis = minorAxis.pointee.q3 }
}

@c @implementation
public func Q3Box_GetOrigin(_ box: TQ3GeometryObject, _ origin: UnsafeMutablePointer<TQ3Point3D>) -> TQ3Status {
    read(box, Q3BoxData.self) { origin.pointee = TQ3Point3D($0.origin) }
}

@c @implementation
public func Q3Box_GetOrientation(_ box: TQ3GeometryObject, _ orientation: UnsafeMutablePointer<TQ3Vector3D>) -> TQ3Status {
    read(box, Q3BoxData.self) { orientation.pointee = TQ3Vector3D($0.orientation) }
}

@c @implementation
public func Q3Box_GetMajorAxis(_ box: TQ3GeometryObject, _ majorAxis: UnsafeMutablePointer<TQ3Vector3D>) -> TQ3Status {
    read(box, Q3BoxData.self) { majorAxis.pointee = TQ3Vector3D($0.majorAxis) }
}

@c @implementation
public func Q3Box_GetMinorAxis(_ box: TQ3GeometryObject, _ minorAxis: UnsafeMutablePointer<TQ3Vector3D>) -> TQ3Status {
    read(box, Q3BoxData.self) { minorAxis.pointee = TQ3Vector3D($0.minorAxis) }
}

/// Writes a face's set, with a reference the caller disposes of, or NULL: faces 0 to 5 are left, right, front,
/// back, top and bottom.
@c @implementation
public func Q3Box_GetFaceAttributeSet(_ box: TQ3GeometryObject, _ faceIndex: TQ3Uns32,
                                      _ faceAttributeSet: UnsafeMutablePointer<TQ3AttributeSet?>) -> TQ3Status {
    read(box, Q3BoxData.self) { data throws(Q3Error) in
        let face = try checked(faceIndex, below: boxFaces)
        faceAttributeSet.pointee = face < data.faceAttributeSets.count ? cSet(data.faceAttributeSets[face]) : nil
    }
}

@c @implementation
public func Q3Box_SetFaceAttributeSet(_ box: TQ3GeometryObject, _ faceIndex: TQ3Uns32,
                                      _ faceAttributeSet: TQ3AttributeSet) -> TQ3Status {
    change(box, Q3BoxData.self) { data throws(Q3Error) in
        let face = try checked(faceIndex, below: boxFaces)
        let set = try setObject(faceAttributeSet)
        if data.faceAttributeSets.count < boxFaces {
            data.faceAttributeSets += Array(repeating: nil, count: boxFaces - data.faceAttributeSets.count)
        }
        data.faceAttributeSets[face] = set
    }
}

// MARK: - Disk

private func disk(_ data: TQ3DiskData) throws(Q3Error) -> (Q3DiskData, Q3AttributeSet?) {
    var disk = Q3DiskData(origin: data.origin.q3, majorRadius: data.majorRadius.q3, minorRadius: data.minorRadius.q3)
    (disk.uMin, disk.uMax, disk.vMin, disk.vMax) = (data.uMin, data.uMax, data.vMin, data.vMax)
    return (disk, try setObject(data.diskAttributeSet))
}

@c @implementation
public func Q3Disk_New(_ diskData: UnsafePointer<TQ3DiskData>?) -> TQ3GeometryObject? {
    newGeometry { () throws(Q3Error) in try disk(pointee(diskData)) }
}

@c @implementation
public func Q3Disk_Submit(_ diskData: UnsafePointer<TQ3DiskData>, _ view: TQ3ViewObject) -> TQ3Status {
    submitGeometry(view) { () throws(Q3Error) in try disk(diskData.pointee) }
}

@c @implementation
public func Q3Disk_SetData(_ disk: TQ3GeometryObject, _ diskData: UnsafePointer<TQ3DiskData>) -> TQ3Status {
    setData(disk) { () throws(Q3Error) in try SceneQuickDraw3DABI.disk(diskData.pointee) }
}

@c @implementation
public func Q3Disk_GetData(_ disk: TQ3GeometryObject, _ diskData: UnsafeMutablePointer<TQ3DiskData>) -> TQ3Status {
    getData(disk, Q3DiskData.self) { data, set in
        diskData.pointee = TQ3DiskData(origin: TQ3Point3D(data.origin), majorRadius: TQ3Vector3D(data.majorRadius),
                                       minorRadius: TQ3Vector3D(data.minorRadius), uMin: data.uMin, uMax: data.uMax,
                                       vMin: data.vMin, vMax: data.vMax, diskAttributeSet: cSet(set))
    }
}

@c @implementation
public func Q3Disk_EmptyData(_ diskData: UnsafeMutablePointer<TQ3DiskData>) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    dispose(diskData.pointee.diskAttributeSet)
    diskData.pointee.diskAttributeSet = nil
    return kQ3Success
}

@c @implementation
public func Q3Disk_SetOrigin(_ disk: TQ3GeometryObject, _ origin: UnsafePointer<TQ3Point3D>) -> TQ3Status {
    change(disk, Q3DiskData.self) { $0.origin = origin.pointee.q3 }
}

@c @implementation
public func Q3Disk_SetMajorRadius(_ disk: TQ3GeometryObject, _ majorRadius: UnsafePointer<TQ3Vector3D>) -> TQ3Status {
    change(disk, Q3DiskData.self) { $0.majorRadius = majorRadius.pointee.q3 }
}

@c @implementation
public func Q3Disk_SetMinorRadius(_ disk: TQ3GeometryObject, _ minorRadius: UnsafePointer<TQ3Vector3D>) -> TQ3Status {
    change(disk, Q3DiskData.self) { $0.minorRadius = minorRadius.pointee.q3 }
}

@c @implementation
public func Q3Disk_GetOrigin(_ disk: TQ3GeometryObject, _ origin: UnsafeMutablePointer<TQ3Point3D>) -> TQ3Status {
    read(disk, Q3DiskData.self) { origin.pointee = TQ3Point3D($0.origin) }
}

@c @implementation
public func Q3Disk_GetMajorRadius(_ disk: TQ3GeometryObject, _ majorRadius: UnsafeMutablePointer<TQ3Vector3D>) -> TQ3Status {
    read(disk, Q3DiskData.self) { majorRadius.pointee = TQ3Vector3D($0.majorRadius) }
}

@c @implementation
public func Q3Disk_GetMinorRadius(_ disk: TQ3GeometryObject, _ minorRadius: UnsafeMutablePointer<TQ3Vector3D>) -> TQ3Status {
    read(disk, Q3DiskData.self) { minorRadius.pointee = TQ3Vector3D($0.minorRadius) }
}

// MARK: - Ellipsoid

private func ellipsoid(_ data: TQ3EllipsoidData) throws(Q3Error) -> (Q3EllipsoidData, Q3AttributeSet?) {
    var ellipsoid = Q3EllipsoidData(origin: data.origin.q3, orientation: data.orientation.q3,
                                    majorRadius: data.majorRadius.q3, minorRadius: data.minorRadius.q3)
    (ellipsoid.uMin, ellipsoid.uMax, ellipsoid.vMin, ellipsoid.vMax) = (data.uMin, data.uMax, data.vMin, data.vMax)
    ellipsoid.caps = Q3EndCaps(rawValue: data.caps)
    ellipsoid.interiorAttributeSet = try setObject(data.interiorAttributeSet)
    return (ellipsoid, try setObject(data.ellipsoidAttributeSet))
}

@c @implementation
public func Q3Ellipsoid_New(_ ellipsoidData: UnsafePointer<TQ3EllipsoidData>?) -> TQ3GeometryObject? {
    newGeometry { () throws(Q3Error) in try ellipsoid(pointee(ellipsoidData)) }
}

@c @implementation
public func Q3Ellipsoid_Submit(_ ellipsoidData: UnsafePointer<TQ3EllipsoidData>, _ view: TQ3ViewObject) -> TQ3Status {
    submitGeometry(view) { () throws(Q3Error) in try ellipsoid(ellipsoidData.pointee) }
}

@c @implementation
public func Q3Ellipsoid_SetData(_ ellipsoid: TQ3GeometryObject, _ ellipsoidData: UnsafePointer<TQ3EllipsoidData>) -> TQ3Status {
    setData(ellipsoid) { () throws(Q3Error) in try SceneQuickDraw3DABI.ellipsoid(ellipsoidData.pointee) }
}

@c @implementation
public func Q3Ellipsoid_GetData(_ ellipsoid: TQ3GeometryObject,
                                _ ellipsoidData: UnsafeMutablePointer<TQ3EllipsoidData>) -> TQ3Status {
    getData(ellipsoid, Q3EllipsoidData.self) { data, set in
        ellipsoidData.pointee = TQ3EllipsoidData(
            origin: TQ3Point3D(data.origin), orientation: TQ3Vector3D(data.orientation),
            majorRadius: TQ3Vector3D(data.majorRadius), minorRadius: TQ3Vector3D(data.minorRadius),
            uMin: data.uMin, uMax: data.uMax, vMin: data.vMin, vMax: data.vMax, caps: data.caps.rawValue,
            interiorAttributeSet: cSet(data.interiorAttributeSet), ellipsoidAttributeSet: cSet(set))
    }
}

@c @implementation
public func Q3Ellipsoid_EmptyData(_ ellipsoidData: UnsafeMutablePointer<TQ3EllipsoidData>) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    dispose(ellipsoidData.pointee.interiorAttributeSet)
    dispose(ellipsoidData.pointee.ellipsoidAttributeSet)
    ellipsoidData.pointee.interiorAttributeSet = nil
    ellipsoidData.pointee.ellipsoidAttributeSet = nil
    return kQ3Success
}

@c @implementation
public func Q3Ellipsoid_SetOrigin(_ ellipsoid: TQ3GeometryObject, _ origin: UnsafePointer<TQ3Point3D>) -> TQ3Status {
    change(ellipsoid, Q3EllipsoidData.self) { $0.origin = origin.pointee.q3 }
}

@c @implementation
public func Q3Ellipsoid_SetOrientation(_ ellipsoid: TQ3GeometryObject, _ orientation: UnsafePointer<TQ3Vector3D>) -> TQ3Status {
    change(ellipsoid, Q3EllipsoidData.self) { $0.orientation = orientation.pointee.q3 }
}

@c @implementation
public func Q3Ellipsoid_SetMajorRadius(_ ellipsoid: TQ3GeometryObject, _ majorRadius: UnsafePointer<TQ3Vector3D>) -> TQ3Status {
    change(ellipsoid, Q3EllipsoidData.self) { $0.majorRadius = majorRadius.pointee.q3 }
}

@c @implementation
public func Q3Ellipsoid_SetMinorRadius(_ ellipsoid: TQ3GeometryObject, _ minorRadius: UnsafePointer<TQ3Vector3D>) -> TQ3Status {
    change(ellipsoid, Q3EllipsoidData.self) { $0.minorRadius = minorRadius.pointee.q3 }
}

@c @implementation
public func Q3Ellipsoid_GetOrigin(_ ellipsoid: TQ3GeometryObject, _ origin: UnsafeMutablePointer<TQ3Point3D>) -> TQ3Status {
    read(ellipsoid, Q3EllipsoidData.self) { origin.pointee = TQ3Point3D($0.origin) }
}

@c @implementation
public func Q3Ellipsoid_GetOrientation(_ ellipsoid: TQ3GeometryObject,
                                       _ orientation: UnsafeMutablePointer<TQ3Vector3D>) -> TQ3Status {
    read(ellipsoid, Q3EllipsoidData.self) { orientation.pointee = TQ3Vector3D($0.orientation) }
}

@c @implementation
public func Q3Ellipsoid_GetMajorRadius(_ ellipsoid: TQ3GeometryObject,
                                       _ majorRadius: UnsafeMutablePointer<TQ3Vector3D>) -> TQ3Status {
    read(ellipsoid, Q3EllipsoidData.self) { majorRadius.pointee = TQ3Vector3D($0.majorRadius) }
}

@c @implementation
public func Q3Ellipsoid_GetMinorRadius(_ ellipsoid: TQ3GeometryObject,
                                       _ minorRadius: UnsafeMutablePointer<TQ3Vector3D>) -> TQ3Status {
    read(ellipsoid, Q3EllipsoidData.self) { minorRadius.pointee = TQ3Vector3D($0.minorRadius) }
}

// MARK: - Cone

private func cone(_ data: TQ3ConeData) throws(Q3Error) -> (Q3ConeData, Q3AttributeSet?) {
    var cone = Q3ConeData(origin: data.origin.q3, orientation: data.orientation.q3,
                          majorRadius: data.majorRadius.q3, minorRadius: data.minorRadius.q3)
    (cone.uMin, cone.uMax, cone.vMin, cone.vMax) = (data.uMin, data.uMax, data.vMin, data.vMax)
    cone.caps = Q3EndCaps(rawValue: data.caps)
    cone.interiorAttributeSet = try setObject(data.interiorAttributeSet)
    cone.faceAttributeSet = try setObject(data.faceAttributeSet)
    cone.bottomAttributeSet = try setObject(data.bottomAttributeSet)
    return (cone, try setObject(data.coneAttributeSet))
}

@c @implementation
public func Q3Cone_New(_ coneData: UnsafePointer<TQ3ConeData>?) -> TQ3GeometryObject? {
    newGeometry { () throws(Q3Error) in try cone(pointee(coneData)) }
}

@c @implementation
public func Q3Cone_Submit(_ coneData: UnsafePointer<TQ3ConeData>, _ view: TQ3ViewObject) -> TQ3Status {
    submitGeometry(view) { () throws(Q3Error) in try cone(coneData.pointee) }
}

@c @implementation
public func Q3Cone_SetData(_ cone: TQ3GeometryObject, _ coneData: UnsafePointer<TQ3ConeData>) -> TQ3Status {
    setData(cone) { () throws(Q3Error) in try SceneQuickDraw3DABI.cone(coneData.pointee) }
}

@c @implementation
public func Q3Cone_GetData(_ cone: TQ3GeometryObject, _ coneData: UnsafeMutablePointer<TQ3ConeData>) -> TQ3Status {
    getData(cone, Q3ConeData.self) { data, set in
        coneData.pointee = TQ3ConeData(
            origin: TQ3Point3D(data.origin), orientation: TQ3Vector3D(data.orientation),
            majorRadius: TQ3Vector3D(data.majorRadius), minorRadius: TQ3Vector3D(data.minorRadius),
            uMin: data.uMin, uMax: data.uMax, vMin: data.vMin, vMax: data.vMax, caps: data.caps.rawValue,
            interiorAttributeSet: cSet(data.interiorAttributeSet), faceAttributeSet: cSet(data.faceAttributeSet),
            bottomAttributeSet: cSet(data.bottomAttributeSet), coneAttributeSet: cSet(set))
    }
}

@c @implementation
public func Q3Cone_EmptyData(_ coneData: UnsafeMutablePointer<TQ3ConeData>) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    dispose(coneData.pointee.interiorAttributeSet)
    dispose(coneData.pointee.faceAttributeSet)
    dispose(coneData.pointee.bottomAttributeSet)
    dispose(coneData.pointee.coneAttributeSet)
    coneData.pointee.interiorAttributeSet = nil
    coneData.pointee.faceAttributeSet = nil
    coneData.pointee.bottomAttributeSet = nil
    coneData.pointee.coneAttributeSet = nil
    return kQ3Success
}

@c @implementation
public func Q3Cone_SetOrigin(_ cone: TQ3GeometryObject, _ origin: UnsafePointer<TQ3Point3D>) -> TQ3Status {
    change(cone, Q3ConeData.self) { $0.origin = origin.pointee.q3 }
}

@c @implementation
public func Q3Cone_SetOrientation(_ cone: TQ3GeometryObject, _ orientation: UnsafePointer<TQ3Vector3D>) -> TQ3Status {
    change(cone, Q3ConeData.self) { $0.orientation = orientation.pointee.q3 }
}

@c @implementation
public func Q3Cone_SetMajorRadius(_ cone: TQ3GeometryObject, _ majorRadius: UnsafePointer<TQ3Vector3D>) -> TQ3Status {
    change(cone, Q3ConeData.self) { $0.majorRadius = majorRadius.pointee.q3 }
}

@c @implementation
public func Q3Cone_SetMinorRadius(_ cone: TQ3GeometryObject, _ minorRadius: UnsafePointer<TQ3Vector3D>) -> TQ3Status {
    change(cone, Q3ConeData.self) { $0.minorRadius = minorRadius.pointee.q3 }
}

@c @implementation
public func Q3Cone_GetOrigin(_ cone: TQ3GeometryObject, _ origin: UnsafeMutablePointer<TQ3Point3D>) -> TQ3Status {
    read(cone, Q3ConeData.self) { origin.pointee = TQ3Point3D($0.origin) }
}

@c @implementation
public func Q3Cone_GetOrientation(_ cone: TQ3GeometryObject, _ orientation: UnsafeMutablePointer<TQ3Vector3D>) -> TQ3Status {
    read(cone, Q3ConeData.self) { orientation.pointee = TQ3Vector3D($0.orientation) }
}

@c @implementation
public func Q3Cone_GetMajorRadius(_ cone: TQ3GeometryObject, _ majorRadius: UnsafeMutablePointer<TQ3Vector3D>) -> TQ3Status {
    read(cone, Q3ConeData.self) { majorRadius.pointee = TQ3Vector3D($0.majorRadius) }
}

@c @implementation
public func Q3Cone_GetMinorRadius(_ cone: TQ3GeometryObject, _ minorRadius: UnsafeMutablePointer<TQ3Vector3D>) -> TQ3Status {
    read(cone, Q3ConeData.self) { minorRadius.pointee = TQ3Vector3D($0.minorRadius) }
}

@c @implementation
public func Q3Cone_SetCaps(_ cone: TQ3GeometryObject, _ caps: TQ3EndCap) -> TQ3Status {
    change(cone, Q3ConeData.self) { $0.caps = Q3EndCaps(rawValue: caps) }
}

@c @implementation
public func Q3Cone_GetCaps(_ cone: TQ3GeometryObject, _ caps: UnsafeMutablePointer<TQ3EndCap>) -> TQ3Status {
    read(cone, Q3ConeData.self) { caps.pointee = $0.caps.rawValue }
}

@c @implementation
public func Q3Cone_SetBottomAttributeSet(_ cone: TQ3GeometryObject, _ bottomAttributeSet: TQ3AttributeSet?) -> TQ3Status {
    change(cone, Q3ConeData.self) { data throws(Q3Error) in data.bottomAttributeSet = try setObject(bottomAttributeSet) }
}

@c @implementation
public func Q3Cone_GetBottomAttributeSet(_ cone: TQ3GeometryObject,
                                        _ bottomAttributeSet: UnsafeMutablePointer<TQ3AttributeSet?>) -> TQ3Status {
    read(cone, Q3ConeData.self) { bottomAttributeSet.pointee = cSet($0.bottomAttributeSet) }
}

@c @implementation
public func Q3Cone_SetFaceAttributeSet(_ cone: TQ3GeometryObject, _ faceAttributeSet: TQ3AttributeSet?) -> TQ3Status {
    change(cone, Q3ConeData.self) { data throws(Q3Error) in data.faceAttributeSet = try setObject(faceAttributeSet) }
}

@c @implementation
public func Q3Cone_GetFaceAttributeSet(_ cone: TQ3GeometryObject,
                                      _ faceAttributeSet: UnsafeMutablePointer<TQ3AttributeSet?>) -> TQ3Status {
    read(cone, Q3ConeData.self) { faceAttributeSet.pointee = cSet($0.faceAttributeSet) }
}

// MARK: - Cylinder

private func cylinder(_ data: TQ3CylinderData) throws(Q3Error) -> (Q3CylinderData, Q3AttributeSet?) {
    var cylinder = Q3CylinderData(origin: data.origin.q3, orientation: data.orientation.q3,
                                  majorRadius: data.majorRadius.q3, minorRadius: data.minorRadius.q3)
    (cylinder.uMin, cylinder.uMax, cylinder.vMin, cylinder.vMax) = (data.uMin, data.uMax, data.vMin, data.vMax)
    cylinder.caps = Q3EndCaps(rawValue: data.caps)
    cylinder.interiorAttributeSet = try setObject(data.interiorAttributeSet)
    cylinder.topAttributeSet = try setObject(data.topAttributeSet)
    cylinder.faceAttributeSet = try setObject(data.faceAttributeSet)
    cylinder.bottomAttributeSet = try setObject(data.bottomAttributeSet)
    return (cylinder, try setObject(data.cylinderAttributeSet))
}

@c @implementation
public func Q3Cylinder_New(_ cylinderData: UnsafePointer<TQ3CylinderData>?) -> TQ3GeometryObject? {
    newGeometry { () throws(Q3Error) in try cylinder(pointee(cylinderData)) }
}

@c @implementation
public func Q3Cylinder_Submit(_ cylinderData: UnsafePointer<TQ3CylinderData>, _ view: TQ3ViewObject) -> TQ3Status {
    submitGeometry(view) { () throws(Q3Error) in try cylinder(cylinderData.pointee) }
}

@c @implementation
public func Q3Cylinder_SetData(_ cylinder: TQ3GeometryObject, _ cylinderData: UnsafePointer<TQ3CylinderData>) -> TQ3Status {
    setData(cylinder) { () throws(Q3Error) in try SceneQuickDraw3DABI.cylinder(cylinderData.pointee) }
}

@c @implementation
public func Q3Cylinder_GetData(_ cylinder: TQ3GeometryObject,
                               _ cylinderData: UnsafeMutablePointer<TQ3CylinderData>) -> TQ3Status {
    getData(cylinder, Q3CylinderData.self) { data, set in
        cylinderData.pointee = TQ3CylinderData(
            origin: TQ3Point3D(data.origin), orientation: TQ3Vector3D(data.orientation),
            majorRadius: TQ3Vector3D(data.majorRadius), minorRadius: TQ3Vector3D(data.minorRadius),
            uMin: data.uMin, uMax: data.uMax, vMin: data.vMin, vMax: data.vMax, caps: data.caps.rawValue,
            interiorAttributeSet: cSet(data.interiorAttributeSet), topAttributeSet: cSet(data.topAttributeSet),
            faceAttributeSet: cSet(data.faceAttributeSet), bottomAttributeSet: cSet(data.bottomAttributeSet),
            cylinderAttributeSet: cSet(set))
    }
}

@c @implementation
public func Q3Cylinder_EmptyData(_ cylinderData: UnsafeMutablePointer<TQ3CylinderData>) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    dispose(cylinderData.pointee.interiorAttributeSet)
    dispose(cylinderData.pointee.topAttributeSet)
    dispose(cylinderData.pointee.faceAttributeSet)
    dispose(cylinderData.pointee.bottomAttributeSet)
    dispose(cylinderData.pointee.cylinderAttributeSet)
    cylinderData.pointee.interiorAttributeSet = nil
    cylinderData.pointee.topAttributeSet = nil
    cylinderData.pointee.faceAttributeSet = nil
    cylinderData.pointee.bottomAttributeSet = nil
    cylinderData.pointee.cylinderAttributeSet = nil
    return kQ3Success
}

@c @implementation
public func Q3Cylinder_SetOrigin(_ cylinder: TQ3GeometryObject, _ origin: UnsafePointer<TQ3Point3D>) -> TQ3Status {
    change(cylinder, Q3CylinderData.self) { $0.origin = origin.pointee.q3 }
}

@c @implementation
public func Q3Cylinder_SetOrientation(_ cylinder: TQ3GeometryObject, _ orientation: UnsafePointer<TQ3Vector3D>) -> TQ3Status {
    change(cylinder, Q3CylinderData.self) { $0.orientation = orientation.pointee.q3 }
}

@c @implementation
public func Q3Cylinder_SetMajorRadius(_ cylinder: TQ3GeometryObject, _ majorRadius: UnsafePointer<TQ3Vector3D>) -> TQ3Status {
    change(cylinder, Q3CylinderData.self) { $0.majorRadius = majorRadius.pointee.q3 }
}

@c @implementation
public func Q3Cylinder_SetMinorRadius(_ cylinder: TQ3GeometryObject, _ minorRadius: UnsafePointer<TQ3Vector3D>) -> TQ3Status {
    change(cylinder, Q3CylinderData.self) { $0.minorRadius = minorRadius.pointee.q3 }
}

@c @implementation
public func Q3Cylinder_GetOrigin(_ cylinder: TQ3GeometryObject, _ origin: UnsafeMutablePointer<TQ3Point3D>) -> TQ3Status {
    read(cylinder, Q3CylinderData.self) { origin.pointee = TQ3Point3D($0.origin) }
}

@c @implementation
public func Q3Cylinder_GetOrientation(_ cylinder: TQ3GeometryObject,
                                      _ orientation: UnsafeMutablePointer<TQ3Vector3D>) -> TQ3Status {
    read(cylinder, Q3CylinderData.self) { orientation.pointee = TQ3Vector3D($0.orientation) }
}

@c @implementation
public func Q3Cylinder_GetMajorRadius(_ cylinder: TQ3GeometryObject,
                                      _ majorRadius: UnsafeMutablePointer<TQ3Vector3D>) -> TQ3Status {
    read(cylinder, Q3CylinderData.self) { majorRadius.pointee = TQ3Vector3D($0.majorRadius) }
}

@c @implementation
public func Q3Cylinder_GetMinorRadius(_ cylinder: TQ3GeometryObject,
                                      _ minorRadius: UnsafeMutablePointer<TQ3Vector3D>) -> TQ3Status {
    read(cylinder, Q3CylinderData.self) { minorRadius.pointee = TQ3Vector3D($0.minorRadius) }
}

@c @implementation
public func Q3Cylinder_SetCaps(_ cylinder: TQ3GeometryObject, _ caps: TQ3EndCap) -> TQ3Status {
    change(cylinder, Q3CylinderData.self) { $0.caps = Q3EndCaps(rawValue: caps) }
}

@c @implementation
public func Q3Cylinder_GetCaps(_ cylinder: TQ3GeometryObject, _ caps: UnsafeMutablePointer<TQ3EndCap>) -> TQ3Status {
    read(cylinder, Q3CylinderData.self) { caps.pointee = $0.caps.rawValue }
}

@c @implementation
public func Q3Cylinder_SetTopAttributeSet(_ cylinder: TQ3GeometryObject, _ topAttributeSet: TQ3AttributeSet?) -> TQ3Status {
    change(cylinder, Q3CylinderData.self) { data throws(Q3Error) in data.topAttributeSet = try setObject(topAttributeSet) }
}

@c @implementation
public func Q3Cylinder_GetTopAttributeSet(_ cylinder: TQ3GeometryObject,
                                         _ topAttributeSet: UnsafeMutablePointer<TQ3AttributeSet?>) -> TQ3Status {
    read(cylinder, Q3CylinderData.self) { topAttributeSet.pointee = cSet($0.topAttributeSet) }
}

@c @implementation
public func Q3Cylinder_SetBottomAttributeSet(_ cylinder: TQ3GeometryObject,
                                            _ bottomAttributeSet: TQ3AttributeSet?) -> TQ3Status {
    change(cylinder, Q3CylinderData.self) { data throws(Q3Error) in
        data.bottomAttributeSet = try setObject(bottomAttributeSet)
    }
}

@c @implementation
public func Q3Cylinder_GetBottomAttributeSet(_ cylinder: TQ3GeometryObject,
                                            _ bottomAttributeSet: UnsafeMutablePointer<TQ3AttributeSet?>) -> TQ3Status {
    read(cylinder, Q3CylinderData.self) { bottomAttributeSet.pointee = cSet($0.bottomAttributeSet) }
}

@c @implementation
public func Q3Cylinder_SetFaceAttributeSet(_ cylinder: TQ3GeometryObject, _ faceAttributeSet: TQ3AttributeSet?) -> TQ3Status {
    change(cylinder, Q3CylinderData.self) { data throws(Q3Error) in data.faceAttributeSet = try setObject(faceAttributeSet) }
}

@c @implementation
public func Q3Cylinder_GetFaceAttributeSet(_ cylinder: TQ3GeometryObject,
                                          _ faceAttributeSet: UnsafeMutablePointer<TQ3AttributeSet?>) -> TQ3Status {
    read(cylinder, Q3CylinderData.self) { faceAttributeSet.pointee = cSet($0.faceAttributeSet) }
}

// MARK: - Torus

private func torus(_ data: TQ3TorusData) throws(Q3Error) -> (Q3TorusData, Q3AttributeSet?) {
    var torus = Q3TorusData(origin: data.origin.q3, orientation: data.orientation.q3,
                            majorRadius: data.majorRadius.q3, minorRadius: data.minorRadius.q3, ratio: data.ratio)
    (torus.uMin, torus.uMax, torus.vMin, torus.vMax) = (data.uMin, data.uMax, data.vMin, data.vMax)
    torus.caps = Q3EndCaps(rawValue: data.caps)
    torus.interiorAttributeSet = try setObject(data.interiorAttributeSet)
    return (torus, try setObject(data.torusAttributeSet))
}

@c @implementation
public func Q3Torus_New(_ torusData: UnsafePointer<TQ3TorusData>?) -> TQ3GeometryObject? {
    newGeometry { () throws(Q3Error) in try torus(pointee(torusData)) }
}

@c @implementation
public func Q3Torus_Submit(_ torusData: UnsafePointer<TQ3TorusData>, _ view: TQ3ViewObject) -> TQ3Status {
    submitGeometry(view) { () throws(Q3Error) in try torus(torusData.pointee) }
}

@c @implementation
public func Q3Torus_SetData(_ torus: TQ3GeometryObject, _ torusData: UnsafePointer<TQ3TorusData>) -> TQ3Status {
    setData(torus) { () throws(Q3Error) in try SceneQuickDraw3DABI.torus(torusData.pointee) }
}

@c @implementation
public func Q3Torus_GetData(_ torus: TQ3GeometryObject, _ torusData: UnsafeMutablePointer<TQ3TorusData>) -> TQ3Status {
    getData(torus, Q3TorusData.self) { data, set in
        torusData.pointee = TQ3TorusData(
            origin: TQ3Point3D(data.origin), orientation: TQ3Vector3D(data.orientation),
            majorRadius: TQ3Vector3D(data.majorRadius), minorRadius: TQ3Vector3D(data.minorRadius), ratio: data.ratio,
            uMin: data.uMin, uMax: data.uMax, vMin: data.vMin, vMax: data.vMax, caps: data.caps.rawValue,
            interiorAttributeSet: cSet(data.interiorAttributeSet), torusAttributeSet: cSet(set))
    }
}

@c @implementation
public func Q3Torus_EmptyData(_ torusData: UnsafeMutablePointer<TQ3TorusData>) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    dispose(torusData.pointee.interiorAttributeSet)
    dispose(torusData.pointee.torusAttributeSet)
    torusData.pointee.interiorAttributeSet = nil
    torusData.pointee.torusAttributeSet = nil
    return kQ3Success
}

@c @implementation
public func Q3Torus_SetOrigin(_ torus: TQ3GeometryObject, _ origin: UnsafePointer<TQ3Point3D>) -> TQ3Status {
    change(torus, Q3TorusData.self) { $0.origin = origin.pointee.q3 }
}

@c @implementation
public func Q3Torus_SetOrientation(_ torus: TQ3GeometryObject, _ orientation: UnsafePointer<TQ3Vector3D>) -> TQ3Status {
    change(torus, Q3TorusData.self) { $0.orientation = orientation.pointee.q3 }
}

@c @implementation
public func Q3Torus_SetMajorRadius(_ torus: TQ3GeometryObject, _ majorRadius: UnsafePointer<TQ3Vector3D>) -> TQ3Status {
    change(torus, Q3TorusData.self) { $0.majorRadius = majorRadius.pointee.q3 }
}

@c @implementation
public func Q3Torus_SetMinorRadius(_ torus: TQ3GeometryObject, _ minorRadius: UnsafePointer<TQ3Vector3D>) -> TQ3Status {
    change(torus, Q3TorusData.self) { $0.minorRadius = minorRadius.pointee.q3 }
}

@c @implementation
public func Q3Torus_SetRatio(_ torus: TQ3GeometryObject, _ ratio: Float) -> TQ3Status {
    change(torus, Q3TorusData.self) { $0.ratio = ratio }
}

@c @implementation
public func Q3Torus_GetOrigin(_ torus: TQ3GeometryObject, _ origin: UnsafeMutablePointer<TQ3Point3D>) -> TQ3Status {
    read(torus, Q3TorusData.self) { origin.pointee = TQ3Point3D($0.origin) }
}

@c @implementation
public func Q3Torus_GetOrientation(_ torus: TQ3GeometryObject, _ orientation: UnsafeMutablePointer<TQ3Vector3D>) -> TQ3Status {
    read(torus, Q3TorusData.self) { orientation.pointee = TQ3Vector3D($0.orientation) }
}

@c @implementation
public func Q3Torus_GetMajorRadius(_ torus: TQ3GeometryObject, _ majorRadius: UnsafeMutablePointer<TQ3Vector3D>) -> TQ3Status {
    read(torus, Q3TorusData.self) { majorRadius.pointee = TQ3Vector3D($0.majorRadius) }
}

@c @implementation
public func Q3Torus_GetMinorRadius(_ torus: TQ3GeometryObject, _ minorRadius: UnsafeMutablePointer<TQ3Vector3D>) -> TQ3Status {
    read(torus, Q3TorusData.self) { minorRadius.pointee = TQ3Vector3D($0.minorRadius) }
}

@c @implementation
public func Q3Torus_GetRatio(_ torus: TQ3GeometryObject, _ ratio: UnsafeMutablePointer<Float>) -> TQ3Status {
    read(torus, Q3TorusData.self) { ratio.pointee = $0.ratio }
}
