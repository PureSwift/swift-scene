// QD3DSet.h: sets, attribute sets and immediate attributes.

import CQuickDraw3D
import SceneQuickDraw3D

// MARK: - Attribute data

extension Q3AttributeType {
    /// QuickDraw 3D 1.6's attribute types: surface UV to surface shader, and the solid geometry ID. The engine's
    /// emissive colour and metallic are Quesa's, which the C API doesn't take or report.
    init?(qd3d type: TQ3AttributeType) {
        guard let value = Q3AttributeType(rawValue: type), value != .emissiveColor, value != .metallic else { return nil }
        self = value
    }
}

/// An attribute read from the C data its type names. A surface shader is read as a handle, and the set that takes
/// it adds its own reference.
func attribute(_ type: TQ3AttributeType, _ data: UnsafeRawPointer) throws(Q3Error) -> Q3Attribute {
    guard let type = Q3AttributeType(qd3d: type) else { throw .attributeInvalidType }
    switch type {
    case .surfaceUV: return .surfaceUV(data.loadUnaligned(as: TQ3Param2D.self).q3)
    case .shadingUV: return .shadingUV(data.loadUnaligned(as: TQ3Param2D.self).q3)
    case .normal: return .normal(data.loadUnaligned(as: TQ3Vector3D.self).q3)
    case .ambientCoefficient: return .ambientCoefficient(data.loadUnaligned(as: Float.self))
    case .diffuseColor: return .diffuseColor(data.loadUnaligned(as: TQ3ColorRGB.self).q3)
    case .specularColor: return .specularColor(data.loadUnaligned(as: TQ3ColorRGB.self).q3)
    case .specularControl: return .specularControl(data.loadUnaligned(as: Float.self))
    case .transparencyColor: return .transparencyColor(data.loadUnaligned(as: TQ3ColorRGB.self).q3)
    case .surfaceTangent: return .surfaceTangent(data.loadUnaligned(as: TQ3Tangent2D.self).q3)
    case .highlightState: return .highlightState(data.loadUnaligned(as: TQ3Switch.self) != kQ3Off)
    case .surfaceShader:
        guard let shader = data.loadUnaligned(as: OpaquePointer?.self) else { throw .nullParameter }
        return .surfaceShader(try object(shader, as: Q3SurfaceShader.self))
    case .emissiveColor: return .emissiveColor(data.loadUnaligned(as: TQ3ColorRGB.self).q3)
    case .metallic: return .metallic(data.loadUnaligned(as: Float.self))
    case .solidGeometryID: return .solidGeometryID(Q3SolidGeometryID(rawValue: data.loadUnaligned(as: TQ3Int32.self)))
    }
}

/// Writes an attribute as the C data its type names. A surface shader is written as a handle holding a new
/// reference, which the caller disposes of.
func store(_ attribute: Q3Attribute, in data: UnsafeMutableRawPointer) {
    switch attribute {
    case .surfaceUV(let v), .shadingUV(let v): data.storeBytes(of: TQ3Param2D(v), as: TQ3Param2D.self)
    case .normal(let v): data.storeBytes(of: TQ3Vector3D(v), as: TQ3Vector3D.self)
    case .ambientCoefficient(let v), .specularControl(let v), .metallic(let v): data.storeBytes(of: v, as: Float.self)
    case .diffuseColor(let c), .specularColor(let c), .transparencyColor(let c), .emissiveColor(let c):
        data.storeBytes(of: TQ3ColorRGB(c), as: TQ3ColorRGB.self)
    case .surfaceTangent(let t): data.storeBytes(of: TQ3Tangent2D(t), as: TQ3Tangent2D.self)
    case .highlightState(let on): data.storeBytes(of: on ? kQ3On : kQ3Off, as: TQ3Switch.self)
    case .surfaceShader(let shader): data.storeBytes(of: reference(shader), as: OpaquePointer.self)
    case .solidGeometryID(let id): data.storeBytes(of: id.rawValue, as: TQ3Int32.self)
    }
}

/// The size of an attribute's C data, as the arrays of a geometry's vertex attributes are laid out.
func attributeSize(_ type: Q3AttributeType) -> Int {
    switch type {
    case .surfaceUV, .shadingUV: MemoryLayout<TQ3Param2D>.stride
    case .normal: MemoryLayout<TQ3Vector3D>.stride
    case .ambientCoefficient, .specularControl, .metallic: MemoryLayout<Float>.stride
    case .diffuseColor, .specularColor, .transparencyColor, .emissiveColor: MemoryLayout<TQ3ColorRGB>.stride
    case .surfaceTangent: MemoryLayout<TQ3Tangent2D>.stride
    case .highlightState: MemoryLayout<TQ3Switch>.stride
    case .surfaceShader: MemoryLayout<OpaquePointer>.stride
    case .solidGeometryID: MemoryLayout<TQ3Int32>.stride
    }
}

/// The types in a set as `GetNextAttributeType` and `GetNextElementType` walk them: QuickDraw 3D's built-in
/// attributes by number, then the custom elements.
private func types(in set: Q3Set) -> [TQ3ElementType] {
    let attributes = (set as? Q3AttributeSet)?.types.map(\.rawValue).filter { Q3AttributeType(qd3d: $0) != nil } ?? []
    return attributes + set.elementTypes.map(\.rawValue)
}

/// The type after `type` in the set, or none: none starts the walk, and a type the set no longer holds ends it.
func nextType(in set: Q3Set, after type: TQ3ElementType) -> TQ3ElementType {
    let types = types(in: set), none = TQ3ElementType(kQ3ElementTypeNone.rawValue)
    if type == none { return types.first ?? none }
    guard let index = types.firstIndex(of: type), index + 1 < types.count else { return none }
    return types[index + 1]
}

// MARK: - Sets

@c @implementation
public func Q3Set_New() -> TQ3SetObject? {
    Q3ErrorManager.bottleneck()
    return handle(Q3Set())
}

@c @implementation
public func Q3Set_GetType(_ theSet: TQ3SetObject) -> TQ3ObjectType {
    subtype(of: theSet, below: .set)
}

/// Whether the set has an element of the type: in an attribute set, a built-in attribute's type counts.
@c @implementation
public func Q3Set_Contains(_ theSet: TQ3SetObject, _ theType: TQ3ElementType) -> TQ3Boolean {
    attempt(failing: kQ3False) { () throws(Q3Error) -> TQ3Boolean in
        let set = try object(theSet, as: Q3Set.self)
        if let attributes = set as? Q3AttributeSet, let type = Q3AttributeType(qd3d: theType) {
            return TQ3Boolean(attributes.contains(type))
        }
        return TQ3Boolean(set.contains(elementOfType: Q3ObjectType(theType)))
    }
}

@c @implementation
public func Q3Set_Clear(_ theSet: TQ3SetObject, _ theType: TQ3ElementType) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let set = try object(theSet, as: Q3Set.self)
        if let attributes = set as? Q3AttributeSet, let type = Q3AttributeType(qd3d: theType) {
            attributes.clear(type)
        } else {
            set.clear(elementOfType: Q3ObjectType(theType))
        }
    }
}

@c @implementation
public func Q3Set_Empty(_ target: TQ3SetObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try object(target, as: Q3Set.self).empty() }
}

@c @implementation
public func Q3Set_GetNextElementType(_ theSet: TQ3SetObject, _ theType: UnsafeMutablePointer<TQ3ElementType>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        theType.pointee = nextType(in: try object(theSet, as: Q3Set.self), after: theType.pointee)
    }
}

// MARK: - Attribute sets

@c @implementation
public func Q3AttributeSet_New() -> TQ3AttributeSet? {
    Q3ErrorManager.bottleneck()
    return handle(Q3AttributeSet())
}

@c @implementation
public func Q3AttributeSet_Add(_ attributeSet: TQ3AttributeSet, _ theType: TQ3AttributeType,
                               _ data: UnsafeRawPointer) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let set = try object(attributeSet, as: Q3AttributeSet.self)
        if Q3AttributeType(qd3d: theType) == nil, cElementClass(theType) != nil {
            try addElement(set, theType, data)
        } else {
            try set.add(attribute(theType, data))
        }
    }
}

@c @implementation
public func Q3AttributeSet_Contains(_ attributeSet: TQ3AttributeSet, _ attributeType: TQ3AttributeType) -> TQ3Boolean {
    Q3Set_Contains(attributeSet, attributeType)
}

/// Writes the attribute's data. A surface shader comes with a reference the caller disposes of.
@c @implementation
public func Q3AttributeSet_Get(_ attributeSet: TQ3AttributeSet, _ theType: TQ3AttributeType,
                               _ data: UnsafeMutableRawPointer) -> TQ3Status {
    attempt { () throws(Q3Error) in
        if Q3AttributeType(qd3d: theType) == nil, cElementClass(theType) != nil {
            try getElement(object(attributeSet, as: Q3AttributeSet.self), theType, data)
            return
        }
        guard let type = Q3AttributeType(qd3d: theType) else { throw .attributeInvalidType }
        guard let value = try object(attributeSet, as: Q3AttributeSet.self)[type] else { throw .attributeNotContained }
        store(value, in: data)
    }
}

@c @implementation
public func Q3AttributeSet_Clear(_ attributeSet: TQ3AttributeSet, _ theType: TQ3AttributeType) -> TQ3Status {
    Q3Set_Clear(attributeSet, theType)
}

@c @implementation
public func Q3AttributeSet_Empty(_ target: TQ3AttributeSet) -> TQ3Status {
    Q3Set_Empty(target)
}

@c @implementation
public func Q3AttributeSet_GetNextAttributeType(_ source: TQ3AttributeSet,
                                                _ theType: UnsafeMutablePointer<TQ3AttributeType>) -> TQ3Status {
    Q3Set_GetNextElementType(source, theType)
}

@c @implementation
public func Q3AttributeSet_Submit(_ attributeSet: TQ3AttributeSet, _ view: TQ3ViewObject) -> TQ3Status {
    Q3Object_Submit(attributeSet, view)
}

/// Fills `result` with the child's attributes over the parent's.
@c @implementation
public func Q3AttributeSet_Inherit(_ parent: TQ3AttributeSet, _ child: TQ3AttributeSet,
                                   _ result: TQ3AttributeSet) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let inherited = try object(child, as: Q3AttributeSet.self).inheriting(from: object(parent, as: Q3AttributeSet.self))
        let target = try object(result, as: Q3AttributeSet.self)
        target.empty()
        for attribute in inherited.attributes { target.add(attribute) }
        for type in inherited.elementTypes {
            if let element = inherited.element(ofType: type) { try target.add(element, ofType: type) }
        }
        inherited.dispose()
    }
}

// MARK: - Immediate attributes

/// Sets one of the view's current attributes, as an attribute set holding only it would.
@c @implementation
public func Q3Attribute_Submit(_ attributeType: TQ3AttributeType, _ data: UnsafeRawPointer,
                               _ view: TQ3ViewObject) -> TQ3Status {
    submit(to: view) { () throws(Q3Error) in Q3AttributeSet([try attribute(attributeType, data)]) }
}
