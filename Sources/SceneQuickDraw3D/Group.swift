// QuickDraw 3D's groups, following Quesa's E3Group.cpp and Apple's "Group Objects".
// Copyright (c) 1999-2021, Quesa Developers. All rights reserved.
// Licensed under the BSD 3-Clause License; see LICENSE-Quesa.

/// `TQ3DisplayGroupState`.
public struct Q3DisplayGroupState: OptionSet, Hashable, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }

    public static let isDrawn = Q3DisplayGroupState(rawValue: 1 << 0)
    /// Drawn without a push and pop of its own: its state changes last after it.
    public static let isInline = Q3DisplayGroupState(rawValue: 1 << 1)
    /// Culled by its bounding box, when it has one.
    public static let useBoundingBox = Q3DisplayGroupState(rawValue: 1 << 2)
    public static let useBoundingSphere = Q3DisplayGroupState(rawValue: 1 << 3)
    public static let isPicked = Q3DisplayGroupState(rawValue: 1 << 4)
    public static let isWritten = Q3DisplayGroupState(rawValue: 1 << 5)

    /// Every flag but inline, as a new display group has.
    public static let `default`: Q3DisplayGroupState = [.isDrawn, .useBoundingBox, .useBoundingSphere, .isPicked, .isWritten]
}

/// `TQ3GroupPosition`: an object's place in a group.
///
/// It names the place, not the index: it stays valid as other objects are added and removed around it, until its
/// own object is removed, as QuickDraw 3D's positions do.
public struct Q3GroupPosition: RawRepresentable, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
}

/// `TQ3GroupObject`: shared objects in order, each held with a reference.
///
/// The methods taking an `Int` take an index into `objects`; `objectPositions` names the same places in a way that
/// survives the group changing.
open class Q3Group: Q3Shape {

    public private(set) var objects: [Q3SharedObject] = []

    /// The position of each object in `objects`, in the same order.
    public private(set) var objectPositions: [Q3GroupPosition] = []

    /// The next position to give an object; positions start at 1.
    private var nextPosition = 1

    public override init() {}

    override open class var typeHierarchy: [Q3ObjectType] { [.shared, .shape, .group] }

    /// Whether the group takes the object: a light group takes only lights, an info group only strings.
    open func accepts(_ object: Q3SharedObject) -> Bool { true }

    /// `Q3Group_AddObject`: appends the object, adding a reference to it. Returns its position.
    @discardableResult
    open func add(_ object: Q3SharedObject) throws(Q3Error) -> Int {
        try insert(object, at: objects.count)
    }

    /// `Q3Group_AddObjectBefore` and `_AddObjectAfter`, by index.
    @discardableResult
    open func insert(_ object: Q3SharedObject, at position: Int) throws(Q3Error) -> Int {
        guard accepts(object) else { throw .invalidObjectType }
        guard position >= 0, position <= objects.count else { throw .invalidPositionForGroup }
        objects.insert(object.addReference(), at: position)
        objectPositions.insert(Q3GroupPosition(rawValue: nextPosition), at: position)
        nextPosition += 1
        edited()
        return position
    }

    /// The index of the object at a position, or nil if it has been removed.
    public func index(of position: Q3GroupPosition) -> Int? {
        objectPositions.firstIndex(of: position)
    }

    /// `Q3Group_RemovePosition`: returns the object, whose reference passes to the caller.
    @discardableResult
    public func remove(at position: Int) throws(Q3Error) -> Q3SharedObject {
        guard objects.indices.contains(position) else { throw .invalidPositionForGroup }
        let object = objects.remove(at: position)
        objectPositions.remove(at: position)
        edited()
        return object
    }

    /// `Q3Group_SetPositionObject`.
    public func replace(at position: Int, with object: Q3SharedObject) throws(Q3Error) {
        guard objects.indices.contains(position) else { throw .invalidPositionForGroup }
        guard accepts(object) else { throw .invalidObjectType }
        object.addReference()
        objects[position].dispose()
        objects[position] = object
        edited()
    }

    /// `Q3Group_EmptyObjects` and `_EmptyObjectsOfType`.
    public func empty(ofType type: Q3ObjectType? = nil) {
        var removed: [Q3SharedObject] = []
        for index in objects.indices.reversed() where type == nil || objects[index].isType(type!) {
            removed.append(objects.remove(at: index))
            objectPositions.remove(at: index)
        }
        for object in removed.reversed() { object.dispose() }
        if !removed.isEmpty { edited() }
    }

    /// `Q3Group_CountObjectsOfType`.
    public func count(ofType type: Q3ObjectType? = nil) -> Int {
        objects.count { type == nil || $0.isType(type!) }
    }

    /// The positions of the objects of a type, for `Q3Group_GetFirstPositionOfType` and its kin.
    public func positions(ofType type: Q3ObjectType) -> [Int] {
        objects.indices.filter { objects[$0].isType(type) }
    }

    override open func disposeContents() {
        super.disposeContents()
        for object in objects { object.dispose() }
        objects = []
        objectPositions = []
    }

    func copyGroup(to copy: Q3Group) throws(Q3Error) {
        try copyShape(to: copy)
        for object in objects {
            guard let duplicate = try object.duplicate() as? Q3SharedObject else { throw .invalidObject }
            try copy.add(duplicate)
            duplicate.dispose()
        }
    }

    override open func duplicate() throws(Q3Error) -> Q3Object {
        let copy = Q3Group()
        try copyGroup(to: copy)
        return copy
    }

    /// A plain group submits its contents in order, with no state of its own.
    override open func submit(to view: Q3View) throws(Q3Error) {
        for (position, object) in objects.enumerated() { try view.submit(object, in: self, at: position) }
    }
}

/// `Q3DisplayGroup_New`: drawable objects only, drawn in order within a push and pop of their own.
open class Q3DisplayGroup: Q3Group {

    public var state = Q3DisplayGroupState.default { didSet { edited() } }

    /// `Q3DisplayGroup_SetAndUseBoundingBox`: culls the group when the box is out of view.
    public var boundingBox: Q3BoundingBox? { didSet { edited() } }

    public override init() {}

    /// `Q3DisplayGroup_CalcAndUseBoundingBox`: measures the group with a bounding loop on the view, and culls it
    /// by that box. Geometry is measured subdivided 20 by 20, as Quesa measures it, since not every geometry
    /// subdivides in screen space. False, and nothing changed, when the loop is cancelled.
    @discardableResult
    public func calculateAndUseBoundingBox(with view: Q3View) throws(Q3Error) -> Bool {
        try view.startBoundingBox()
        var box: Q3BoundingBox?
        do {
            view.state.subdivision = Q3SubdivisionStyle(method: .constant, c1: 20, c2: 20)
            try view.submit(self)
            box = try view.endBoundingBox()
        } catch {
            _ = try? view.endBoundingBox()
            throw error
        }
        guard let box else { return false }
        boundingBox = box
        state.insert(.useBoundingBox)
        return true
    }

    override open class var typeHierarchy: [Q3ObjectType] { [.shared, .shape, .group, .displayGroup] }

    override open var isDrawable: Bool { true }

    /// Geometry, groups, transforms, styles, attribute sets, shaders and state operators.
    override open func accepts(_ object: Q3SharedObject) -> Bool {
        object.isDrawable || object is Q3Transform || object is Q3Style || object is Q3AttributeSet
            || object is Q3Shader || object is Q3StateOperator
    }

    override open func duplicate() throws(Q3Error) -> Q3Object {
        let copy = Q3DisplayGroup()
        try copyDisplayGroup(to: copy)
        return copy
    }

    func copyDisplayGroup(to copy: Q3DisplayGroup) throws(Q3Error) {
        try copyGroup(to: copy)
        copy.state = state
        copy.boundingBox = boundingBox
    }

    override open func submit(to view: Q3View) throws(Q3Error) {
        guard state.contains(.isDrawn) else { return }
        // A group that isn't picked is left out of picking, but still drawn.
        if view.mode == .picking, !state.contains(.isPicked) { return }
        if state.contains(.useBoundingBox), view.allowsGroupCulling, let boundingBox, view.isCulled(boundingBox) {
            // Out of view, it may still cast shadows into it.
            return try view.submitUnseen { () throws(Q3Error) in
                for (position, object) in objects.enumerated() { try view.submit(object, in: self, at: position) }
            }
        }
        let isInline = state.contains(.isInline)
        if !isInline { try view.push() }
        for (position, object) in objects.enumerated() { try view.submit(object, in: self, at: position) }
        if !isInline { try view.pop() }
    }
}

/// `Q3IOProxyDisplayGroup_New`: several representations of one object, of which a view draws only the first
/// it can draw, as Apple's "I/O Proxy Display Groups" describes.
public final class Q3IOProxyDisplayGroup: Q3DisplayGroup {

    public override init() {}

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .shape, .group, .displayGroup, .ioProxyDisplayGroup] }

    override public func duplicate() throws(Q3Error) -> Q3Object {
        let copy = Q3IOProxyDisplayGroup()
        try copyDisplayGroup(to: copy)
        return copy
    }

    override public func submit(to view: Q3View) throws(Q3Error) {
        guard state.contains(.isDrawn) else { return }
        if view.mode == .picking, !state.contains(.isPicked) { return }
        guard let position = objects.firstIndex(where: \.isDrawable) else { return }
        let isInline = state.contains(.isInline)
        if !isInline { try view.push() }
        try view.submit(objects[position], in: self, at: position)
        if !isInline { try view.pop() }
    }
}

/// `Q3OrderedDisplayGroup_New`: kept in QuickDraw 3D's order — transforms, styles, attribute sets, shaders,
/// geometry, groups, then anything else — and in insertion order within each.
public final class Q3OrderedDisplayGroup: Q3DisplayGroup {

    public override init() {}

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .shape, .group, .displayGroup, .orderedDisplayGroup] }

    static func rank(_ object: Q3SharedObject) -> Int {
        switch object {
        case is Q3Transform: 0
        case is Q3Style: 1
        case is Q3AttributeSet: 2
        case is Q3Shader: 3
        case is Q3Geometry: 4
        case is Q3Group: 5
        default: 6
        }
    }

    @discardableResult
    override public func add(_ object: Q3SharedObject) throws(Q3Error) -> Int {
        let rank = Self.rank(object)
        let position = objects.firstIndex { Self.rank($0) > rank } ?? objects.count
        return try super.insert(object, at: position)
    }

    /// Inserting by position still keeps the order: the object goes where its type belongs.
    @discardableResult
    override public func insert(_ object: Q3SharedObject, at position: Int) throws(Q3Error) -> Int {
        try add(object)
    }

    override public func duplicate() throws(Q3Error) -> Q3Object {
        let copy = Q3OrderedDisplayGroup()
        try copyDisplayGroup(to: copy)
        return copy
    }
}

/// `Q3LightGroup_New`: the lights a view shines.
public final class Q3LightGroup: Q3Group {

    public override init() {}

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .shape, .group, .lightGroup] }

    override public func accepts(_ object: Q3SharedObject) -> Bool { object is Q3Light }

    public var lights: [Q3Light] { objects.compactMap { $0 as? Q3Light } }

    override public func duplicate() throws(Q3Error) -> Q3Object {
        let copy = Q3LightGroup()
        try copyGroup(to: copy)
        return copy
    }

    /// Lights shine from the view's light group, not from being submitted.
    override public func submit(to view: Q3View) throws(Q3Error) {}
}

/// `Q3InfoGroup_New`: strings describing a model, never drawn.
public final class Q3InfoGroup: Q3Group {

    /// The strings of the group's string objects, in order.
    public var strings: [String] { objects.compactMap { ($0 as? Q3CString)?.string } }

    public override init() {}

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .shape, .group, .infoGroup] }

    /// An info group holds strings only.
    override public func accepts(_ object: Q3SharedObject) -> Bool { object is Q3String }

    /// Adds a C string object of the string.
    public func add(_ string: String) {
        let object = Q3CString(string)
        _ = try? add(object)
        object.dispose()
    }

    override public func duplicate() throws(Q3Error) -> Q3Object {
        let copy = Q3InfoGroup()
        try copyGroup(to: copy)
        return copy
    }

    override public func submit(to view: Q3View) throws(Q3Error) {}
}
