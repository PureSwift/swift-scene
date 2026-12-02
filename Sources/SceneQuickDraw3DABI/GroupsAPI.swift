// QD3DGroup.h: groups, display groups, and the positions of their objects.

import CQuickDraw3D
import SceneQuickDraw3D

/// A C position is the engine's position number as a pointer, never zero, so a null position means none.
extension Q3GroupPosition {
    init(_ position: TQ3GroupPosition) { self.init(rawValue: Int(bitPattern: position)) }
    var c: TQ3GroupPosition { TQ3GroupPosition(bitPattern: rawValue)! }
}

private func group(_ handle: TQ3GroupObject) throws(Q3Error) -> Q3Group {
    try object(handle, as: Q3Group.self)
}

/// The index of the object at a position: `kQ3ErrorInvalidPositionForGroup` when it isn't in the group.
private func index(of position: TQ3GroupPosition, in group: Q3Group) throws(Q3Error) -> Int {
    guard let index = group.index(of: Q3GroupPosition(position)) else { throw .invalidPositionForGroup }
    return index
}

private func shared(_ handle: TQ3Object) throws(Q3Error) -> Q3SharedObject {
    try object(handle, as: Q3SharedObject.self)
}

/// Inserts an object at an index, answering its position.
private func insert(_ handle: TQ3Object, into group: Q3Group, at index: Int) throws(Q3Error) -> TQ3GroupPosition? {
    // The index first: the array is read before its subscript is worked out.
    let inserted = try group.insert(shared(handle), at: index)
    return group.objectPositions[inserted].c
}

/// Sets `position` to the first index found from the group's indices, or to nil when there's none.
private func find(_ position: UnsafeMutablePointer<TQ3GroupPosition?>, in group: TQ3GroupObject,
                  _ search: (Q3Group) throws(Q3Error) -> Int?) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let group = try SceneQuickDraw3DABI.group(group)
        position.pointee = try search(group).map { group.objectPositions[$0].c }
    }
}

/// The index after or before a position, as the next and previous searches start from.
private func neighbour(of position: UnsafeMutablePointer<TQ3GroupPosition?>, in group: Q3Group,
                       step: Int) throws(Q3Error) -> Int {
    guard let current = position.pointee else { throw .invalidPositionForGroup }
    return try index(of: current, in: group) + step
}

private func matches(_ type: TQ3ObjectType) -> (Q3SharedObject) -> Bool {
    { $0.isType(Q3ObjectType(type)) }
}

// MARK: - Making groups

@c @implementation
public func Q3Group_New() -> TQ3GroupObject? {
    Q3ErrorManager.bottleneck()
    return handle(Q3Group())
}

@c @implementation
public func Q3DisplayGroup_New() -> TQ3GroupObject? {
    Q3ErrorManager.bottleneck()
    return handle(Q3DisplayGroup())
}

/// A display group of several representations of one object, of which a view draws the first it can draw.
@c @implementation
public func Q3IOProxyDisplayGroup_New() -> TQ3GroupObject? {
    Q3ErrorManager.bottleneck()
    return handle(Q3IOProxyDisplayGroup())
}

@c @implementation
public func Q3OrderedDisplayGroup_New() -> TQ3GroupObject? {
    Q3ErrorManager.bottleneck()
    return handle(Q3OrderedDisplayGroup())
}

@c @implementation
public func Q3LightGroup_New() -> TQ3GroupObject? {
    Q3ErrorManager.bottleneck()
    return handle(Q3LightGroup())
}

@c @implementation
public func Q3InfoGroup_New() -> TQ3GroupObject? {
    Q3ErrorManager.bottleneck()
    return handle(Q3InfoGroup())
}

@c @implementation
public func Q3Group_GetType(_ group: TQ3GroupObject) -> TQ3ObjectType {
    subtype(of: group, below: .group)
}

// MARK: - Adding and removing

@c @implementation
public func Q3Group_AddObject(_ group: TQ3GroupObject, _ object: TQ3Object) -> TQ3GroupPosition? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3GroupPosition? in
        let group = try SceneQuickDraw3DABI.group(group)
        let added = try group.add(shared(object))
        return group.objectPositions[added].c
    }
}

@c @implementation
public func Q3Group_AddObjectBefore(_ group: TQ3GroupObject, _ position: TQ3GroupPosition,
                                    _ object: TQ3Object) -> TQ3GroupPosition? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3GroupPosition? in
        let group = try SceneQuickDraw3DABI.group(group)
        return try insert(object, into: group, at: index(of: position, in: group))
    }
}

@c @implementation
public func Q3Group_AddObjectAfter(_ group: TQ3GroupObject, _ position: TQ3GroupPosition,
                                   _ object: TQ3Object) -> TQ3GroupPosition? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3GroupPosition? in
        let group = try SceneQuickDraw3DABI.group(group)
        return try insert(object, into: group, at: index(of: position, in: group) + 1)
    }
}

/// The object at a position, with a reference for the caller.
@c @implementation
public func Q3Group_GetPositionObject(_ group: TQ3GroupObject, _ position: TQ3GroupPosition,
                                      _ object: UnsafeMutablePointer<TQ3Object?>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let group = try SceneQuickDraw3DABI.group(group)
        object.pointee = reference(group.objects[try index(of: position, in: group)])
    }
}

@c @implementation
public func Q3Group_SetPositionObject(_ group: TQ3GroupObject, _ position: TQ3GroupPosition,
                                      _ object: TQ3Object) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let group = try SceneQuickDraw3DABI.group(group)
        try group.replace(at: index(of: position, in: group), with: shared(object))
    }
}

/// Takes the object at a position out of the group: the group's reference to it passes to the caller.
@c @implementation
public func Q3Group_RemovePosition(_ group: TQ3GroupObject, _ position: TQ3GroupPosition) -> TQ3Object? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3Object? in
        let group = try SceneQuickDraw3DABI.group(group)
        return handle(try group.remove(at: index(of: position, in: group)))
    }
}

@c @implementation
public func Q3Group_EmptyObjects(_ group: TQ3GroupObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try SceneQuickDraw3DABI.group(group).empty() }
}

@c @implementation
public func Q3Group_EmptyObjectsOfType(_ group: TQ3GroupObject, _ isType: TQ3ObjectType) -> TQ3Status {
    attempt { () throws(Q3Error) in try SceneQuickDraw3DABI.group(group).empty(ofType: Q3ObjectType(isType)) }
}

@c @implementation
public func Q3Group_CountObjects(_ group: TQ3GroupObject, _ nObjects: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    attempt { () throws(Q3Error) in nObjects.pointee = TQ3Uns32(try SceneQuickDraw3DABI.group(group).count()) }
}

@c @implementation
public func Q3Group_CountObjectsOfType(_ group: TQ3GroupObject, _ isType: TQ3ObjectType,
                                       _ nObjects: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        nObjects.pointee = TQ3Uns32(try SceneQuickDraw3DABI.group(group).count(ofType: Q3ObjectType(isType)))
    }
}

// MARK: - Walking positions

@c @implementation
public func Q3Group_GetFirstPosition(_ group: TQ3GroupObject,
                                     _ position: UnsafeMutablePointer<TQ3GroupPosition?>) -> TQ3Status {
    find(position, in: group) { $0.objects.indices.first }
}

@c @implementation
public func Q3Group_GetLastPosition(_ group: TQ3GroupObject,
                                    _ position: UnsafeMutablePointer<TQ3GroupPosition?>) -> TQ3Status {
    find(position, in: group) { $0.objects.indices.last }
}

/// Moves the position to the next one, or to nil past the last.
@c @implementation
public func Q3Group_GetNextPosition(_ group: TQ3GroupObject,
                                    _ position: UnsafeMutablePointer<TQ3GroupPosition?>) -> TQ3Status {
    find(position, in: group) { (group) throws(Q3Error) in
        let next = try neighbour(of: position, in: group, step: 1)
        return next < group.objects.count ? next : nil
    }
}

@c @implementation
public func Q3Group_GetPreviousPosition(_ group: TQ3GroupObject,
                                        _ position: UnsafeMutablePointer<TQ3GroupPosition?>) -> TQ3Status {
    find(position, in: group) { (group) throws(Q3Error) in
        let previous = try neighbour(of: position, in: group, step: -1)
        return previous >= 0 ? previous : nil
    }
}

@c @implementation
public func Q3Group_GetFirstPositionOfType(_ group: TQ3GroupObject, _ isType: TQ3ObjectType,
                                           _ position: UnsafeMutablePointer<TQ3GroupPosition?>) -> TQ3Status {
    find(position, in: group) { $0.objects.firstIndex(where: matches(isType)) }
}

@c @implementation
public func Q3Group_GetLastPositionOfType(_ group: TQ3GroupObject, _ isType: TQ3ObjectType,
                                          _ position: UnsafeMutablePointer<TQ3GroupPosition?>) -> TQ3Status {
    find(position, in: group) { $0.objects.lastIndex(where: matches(isType)) }
}

@c @implementation
public func Q3Group_GetNextPositionOfType(_ group: TQ3GroupObject, _ isType: TQ3ObjectType,
                                          _ position: UnsafeMutablePointer<TQ3GroupPosition?>) -> TQ3Status {
    find(position, in: group) { (group) throws(Q3Error) in
        let next = try neighbour(of: position, in: group, step: 1)
        return group.objects[next...].firstIndex(where: matches(isType))
    }
}

@c @implementation
public func Q3Group_GetPreviousPositionOfType(_ group: TQ3GroupObject, _ isType: TQ3ObjectType,
                                              _ position: UnsafeMutablePointer<TQ3GroupPosition?>) -> TQ3Status {
    find(position, in: group) { (group) throws(Q3Error) in
        let previous = try neighbour(of: position, in: group, step: -1)
        guard previous >= 0 else { return nil }
        return group.objects[...previous].lastIndex(where: matches(isType))
    }
}

@c @implementation
public func Q3Group_GetFirstObjectPosition(_ group: TQ3GroupObject, _ object: TQ3Object,
                                           _ position: UnsafeMutablePointer<TQ3GroupPosition?>) -> TQ3Status {
    let wanted = SceneQuickDraw3DABI.object(object)
    return find(position, in: group) { $0.objects.firstIndex { $0 === wanted } }
}

@c @implementation
public func Q3Group_GetLastObjectPosition(_ group: TQ3GroupObject, _ object: TQ3Object,
                                          _ position: UnsafeMutablePointer<TQ3GroupPosition?>) -> TQ3Status {
    let wanted = SceneQuickDraw3DABI.object(object)
    return find(position, in: group) { $0.objects.lastIndex { $0 === wanted } }
}

@c @implementation
public func Q3Group_GetNextObjectPosition(_ group: TQ3GroupObject, _ object: TQ3Object,
                                          _ position: UnsafeMutablePointer<TQ3GroupPosition?>) -> TQ3Status {
    let wanted = SceneQuickDraw3DABI.object(object)
    return find(position, in: group) { (group) throws(Q3Error) in
        let next = try neighbour(of: position, in: group, step: 1)
        return group.objects[next...].firstIndex { $0 === wanted }
    }
}

@c @implementation
public func Q3Group_GetPreviousObjectPosition(_ group: TQ3GroupObject, _ object: TQ3Object,
                                              _ position: UnsafeMutablePointer<TQ3GroupPosition?>) -> TQ3Status {
    let wanted = SceneQuickDraw3DABI.object(object)
    return find(position, in: group) { (group) throws(Q3Error) in
        let previous = try neighbour(of: position, in: group, step: -1)
        guard previous >= 0 else { return nil }
        return group.objects[...previous].lastIndex { $0 === wanted }
    }
}

// MARK: - Display groups

private func displayGroup(_ handle: TQ3GroupObject) throws(Q3Error) -> Q3DisplayGroup {
    try object(handle, as: Q3DisplayGroup.self)
}

@c @implementation
public func Q3DisplayGroup_GetType(_ group: TQ3GroupObject) -> TQ3ObjectType {
    subtype(of: group, below: .displayGroup)
}

@c @implementation
public func Q3DisplayGroup_GetState(_ group: TQ3GroupObject, _ state: UnsafeMutablePointer<TQ3DisplayGroupState>) -> TQ3Status {
    attempt { () throws(Q3Error) in state.pointee = try displayGroup(group).state.rawValue }
}

@c @implementation
public func Q3DisplayGroup_SetState(_ group: TQ3GroupObject, _ state: TQ3DisplayGroupState) -> TQ3Status {
    attempt { () throws(Q3Error) in try displayGroup(group).state = Q3DisplayGroupState(rawValue: state) }
}

@c @implementation
public func Q3DisplayGroup_Submit(_ group: TQ3GroupObject, _ view: TQ3ViewObject) -> TQ3Status {
    Q3Object_Submit(group, view)
}

@c @implementation
public func Q3DisplayGroup_SetAndUseBoundingBox(_ group: TQ3GroupObject, _ bBox: UnsafePointer<TQ3BoundingBox>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let group = try displayGroup(group)
        group.boundingBox = bBox.pointee.q3
        group.state.insert(.useBoundingBox)
    }
}

/// Measures the group with a bounding loop on the view, which mustn't be in a loop of its own. Exact and
/// approximate bounds are computed alike. A cancelled loop fails, posting nothing, and leaves the group as it was.
@c @implementation
public func Q3DisplayGroup_CalcAndUseBoundingBox(_ group: TQ3GroupObject, _ computeBounds: TQ3ComputeBounds,
                                                 _ view: TQ3ViewObject) -> TQ3Status {
    attempt(failing: kQ3Failure) { () throws(Q3Error) -> TQ3Status in
        guard computeBounds == kQ3ComputeBoundsExact || computeBounds == kQ3ComputeBoundsApproximate else {
            throw .parameterOutOfRange
        }
        let group = try displayGroup(group)
        return try group.calculateAndUseBoundingBox(with: try object(view, as: Q3View.self)) ? kQ3Success : kQ3Failure
    }
}

/// Fails, posting nothing, when the group has no box, as QuickDraw 3D does.
@c @implementation
public func Q3DisplayGroup_GetBoundingBox(_ group: TQ3GroupObject, _ bBox: UnsafeMutablePointer<TQ3BoundingBox>) -> TQ3Status {
    attempt(failing: kQ3Failure) { () throws(Q3Error) -> TQ3Status in
        guard let box = try displayGroup(group).boundingBox else { return kQ3Failure }
        bBox.pointee = TQ3BoundingBox(box)
        return kQ3Success
    }
}

@c @implementation
public func Q3DisplayGroup_RemoveBoundingBox(_ group: TQ3GroupObject) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let group = try displayGroup(group)
        group.boundingBox = nil
        group.state.remove(.useBoundingBox)
    }
}

/// The private data a group class keeps with a position. QuickDraw 3D's own groups keep none, and no C program's
/// group class can be registered, so a position in the group answers NULL.
@c @implementation
public func Q3XGroup_GetPositionPrivate(_ group: TQ3GroupObject, _ position: TQ3GroupPosition) -> UnsafeMutableRawPointer? {
    attempt(failing: nil) { () throws(Q3Error) -> UnsafeMutableRawPointer? in
        _ = try index(of: position, in: SceneQuickDraw3DABI.group(group))
        return nil
    }
}
