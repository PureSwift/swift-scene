// QD3D.h's object, shared object and shape functions, and QD3DGroup.h's state operators.

import CQuickDraw3D
import SceneQuickDraw3D

/// The type one level below `type` in the object's class tree, as `Q3Shared_GetType` and its kin answer it:
/// `kQ3ObjectTypeInvalid` when the object's class stops at `type`, and an error when it isn't one.
func subtype(of handle: OpaquePointer, below type: Q3ObjectType) -> TQ3ObjectType {
    attempt(failing: kQ3ObjectTypeInvalid) { () throws(Q3Error) -> TQ3ObjectType in
        let hierarchy = typeHierarchy(of: object(handle))
        guard let index = hierarchy.firstIndex(of: type) else { throw .invalidObjectType }
        return index + 1 < hierarchy.count ? hierarchy[index + 1].rawValue : kQ3ObjectTypeInvalid
    }
}

/// The object's types from the root down, with a state operator's own type at the end.
private func typeHierarchy(of object: Q3Object) -> [Q3ObjectType] {
    // A C class's line is the class tree's.
    if object is any CInstance { return Q3ObjectHierarchy.hierarchy(of: object.leafType) }
    let hierarchy = type(of: object).typeHierarchy
    return hierarchy.last == object.leafType ? hierarchy : hierarchy + [object.leafType]
}

// MARK: - Objects

/// Gives up the caller's reference. A shared object empties itself when its last reference goes; any other object
/// goes with its one handle. Disposing of nothing fails quietly, as QuickDraw 3D does.
@c @implementation
public func Q3Object_Dispose(_ object: TQ3Object?) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    guard let object else { return kQ3Failure }
    (SceneQuickDraw3DABI.object(object) as? Q3SharedObject)?.dispose()
    release(object)
    return kQ3Success
}

@c @implementation
public func Q3Object_Duplicate(_ object: TQ3Object) -> TQ3Object? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3Object? in
        handle(try SceneQuickDraw3DABI.object(object).duplicate())
    }
}

@c @implementation
public func Q3Object_Submit(_ object: TQ3Object, _ view: TQ3ViewObject) -> TQ3Status {
    attempt { () throws(Q3Error) in
        try SceneQuickDraw3DABI.object(view, as: Q3View.self).submit(SceneQuickDraw3DABI.object(object))
    }
}

@c @implementation
public func Q3Object_IsDrawable(_ object: TQ3Object) -> TQ3Boolean {
    Q3ErrorManager.bottleneck()
    return TQ3Boolean(SceneQuickDraw3DABI.object(object).isDrawable)
}

@c @implementation
public func Q3Object_GetType(_ object: TQ3Object) -> TQ3ObjectType {
    Q3ErrorManager.bottleneck()
    return typeHierarchy(of: SceneQuickDraw3DABI.object(object)).first?.rawValue ?? kQ3ObjectTypeInvalid
}

@c @implementation
public func Q3Object_GetLeafType(_ object: TQ3Object) -> TQ3ObjectType {
    Q3ErrorManager.bottleneck()
    return SceneQuickDraw3DABI.object(object).leafType.rawValue
}

@c @implementation
public func Q3Object_IsType(_ object: TQ3Object, _ theType: TQ3ObjectType) -> TQ3Boolean {
    Q3ErrorManager.bottleneck()
    return TQ3Boolean(SceneQuickDraw3DABI.object(object).isType(Q3ObjectType(theType)))
}

// MARK: - Shared objects

@c @implementation
public func Q3Shared_GetType(_ sharedObject: TQ3SharedObject) -> TQ3ObjectType {
    subtype(of: sharedObject, below: .shared)
}

@c @implementation
public func Q3Shared_GetReference(_ sharedObject: TQ3SharedObject) -> TQ3SharedObject? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3SharedObject? in
        reference(try object(sharedObject, as: Q3SharedObject.self))
    }
}

@c @implementation
public func Q3Shared_IsReferenced(_ sharedObject: TQ3SharedObject) -> TQ3Boolean {
    attempt(failing: kQ3False) { () throws(Q3Error) -> TQ3Boolean in
        TQ3Boolean(try object(sharedObject, as: Q3SharedObject.self).isReferenced)
    }
}

@c @implementation
public func Q3Shared_GetEditIndex(_ sharedObject: TQ3SharedObject) -> TQ3Uns32 {
    attempt(failing: 0) { () throws(Q3Error) -> TQ3Uns32 in
        try object(sharedObject, as: Q3SharedObject.self).editIndex
    }
}

@c @implementation
public func Q3Shared_Edited(_ sharedObject: TQ3SharedObject) -> TQ3Status {
    attempt { () throws(Q3Error) in
        try object(sharedObject, as: Q3SharedObject.self).edited()
    }
}

// MARK: - Shapes

@c @implementation
public func Q3Shape_GetType(_ shape: TQ3ShapeObject) -> TQ3ObjectType {
    subtype(of: shape, below: .shape)
}

/// The shape's set, with a reference for the caller, or nil when it has none.
@c @implementation
public func Q3Shape_GetSet(_ shape: TQ3ShapeObject, _ theSet: UnsafeMutablePointer<TQ3SetObject?>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        theSet.pointee = try object(shape, as: Q3Shape.self).set.map(reference)
    }
}

@c @implementation
public func Q3Shape_SetSet(_ shape: TQ3ShapeObject, _ theSet: TQ3SetObject) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let set = try object(theSet, as: Q3Set.self)
        try object(shape, as: Q3Shape.self).set = set
    }
}

// MARK: - State operators

@c @implementation
public func Q3Push_New() -> TQ3StateOperatorObject? {
    Q3ErrorManager.bottleneck()
    return handle(Q3StateOperator(.push))
}

@c @implementation
public func Q3Pop_New() -> TQ3StateOperatorObject? {
    Q3ErrorManager.bottleneck()
    return handle(Q3StateOperator(.pop))
}

@c @implementation
public func Q3Push_Submit(_ view: TQ3ViewObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try object(view, as: Q3View.self).push() }
}

@c @implementation
public func Q3Pop_Submit(_ view: TQ3ViewObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try object(view, as: Q3View.self).pop() }
}

@c @implementation
public func Q3StateOperator_Submit(_ stateOperator: TQ3StateOperatorObject, _ view: TQ3ViewObject) -> TQ3Status {
    Q3Object_Submit(stateOperator, view)
}

// MARK: - The class tree

/// The type of the class of that name, or `kQ3ObjectTypeInvalid` and an error when none has it.
@c @implementation
public func Q3ObjectHierarchy_GetTypeFromString(_ objectClassString: UnsafePointer<CChar>, _ objectClassType: UnsafeMutablePointer<TQ3ObjectType>) -> TQ3Status {
    objectClassType.pointee = kQ3ObjectTypeInvalid
    return attempt { () throws(Q3Error) in
        guard let type = Q3ObjectHierarchy.type(named: String(cString: objectClassString)) else { throw .invalidObjectName }
        objectClassType.pointee = type.rawValue
    }
}

/// Writes the class's name into the caller's `TQ3ObjectClassNameString`, cut to fit its 1024 bytes.
@c @implementation
public func Q3ObjectHierarchy_GetStringFromType(_ objectClassType: TQ3ObjectType, _ objectClassString: UnsafeMutablePointer<CChar>) -> TQ3Status {
    objectClassString.pointee = 0
    return attempt { () throws(Q3Error) in
        guard let name = Q3ObjectHierarchy.name(of: Q3ObjectType(objectClassType)) else { throw .invalidObjectType }
        let bytes = Array(name.utf8.prefix(Int(kQ3StringMaximumLength) - 1))
        for (index, byte) in bytes.enumerated() { objectClassString[index] = CChar(bitPattern: byte) }
        objectClassString[bytes.count] = 0
    }
}

@c @implementation
public func Q3ObjectHierarchy_IsTypeRegistered(_ objectClassType: TQ3ObjectType) -> TQ3Boolean {
    Q3ErrorManager.bottleneck()
    return TQ3Boolean(Q3ObjectHierarchy.isRegistered(Q3ObjectType(objectClassType)))
}

@c @implementation
public func Q3ObjectHierarchy_IsNameRegistered(_ objectClassName: UnsafePointer<CChar>) -> TQ3Boolean {
    Q3ErrorManager.bottleneck()
    return TQ3Boolean(Q3ObjectHierarchy.isRegistered(name: String(cString: objectClassName)))
}

/// The classes derived directly from the type, in an array the caller frees with
/// `Q3ObjectHierarchy_EmptySubClassData`.
@c @implementation
public func Q3ObjectHierarchy_GetSubClassData(_ objectClassType: TQ3ObjectType, _ subClassData: UnsafeMutablePointer<TQ3SubClassData>) -> TQ3Status {
    subClassData.pointee = TQ3SubClassData(numClasses: 0, classTypes: nil)
    return attempt { () throws(Q3Error) in
        let type = Q3ObjectType(objectClassType)
        guard Q3ObjectHierarchy.isRegistered(type) else { throw .invalidObjectType }
        let types = Q3ObjectHierarchy.subclasses(of: type).map(\.rawValue)
        subClassData.pointee = TQ3SubClassData(numClasses: TQ3Uns32(types.count), classTypes: allocateIfAny(types))
    }
}

@c @implementation
public func Q3ObjectHierarchy_EmptySubClassData(_ subClassData: UnsafeMutablePointer<TQ3SubClassData>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        subClassData.pointee.classTypes?.deallocate()
        subClassData.pointee = TQ3SubClassData(numClasses: 0, classTypes: nil)
    }
}

/// Whether a metafile can hold the object.
@c @implementation
public func Q3Object_IsWritable(_ object: TQ3Object, _ theFile: TQ3FileObject) -> TQ3Boolean {
    Q3ErrorManager.bottleneck()
    return TQ3Boolean(Q3Metafile.isWritable(SceneQuickDraw3DABI.object(object)))
}

// MARK: - Edit tracking

@c @implementation
public func Q3Shared_ClearEditTracking(_ sharedObject: TQ3SharedObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try object(sharedObject, as: Q3SharedObject.self).clearEditTracking() }
}

/// Whether the object has changed since its tracking was last cleared.
@c @implementation
public func Q3Shared_GetEditTrackingState(_ sharedObject: TQ3SharedObject) -> TQ3Boolean {
    attempt(failing: kQ3False) { () throws(Q3Error) -> TQ3Boolean in
        TQ3Boolean(try object(sharedObject, as: Q3SharedObject.self).isEditTracked)
    }
}
