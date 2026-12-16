// QuickDraw 3D's attributes and attribute sets, following Quesa's E3Set.cpp and Apple's "Attribute Objects".
// Copyright (c) 1999-2021, Quesa Developers. All rights reserved.
// Licensed under the BSD 3-Clause License; see LICENSE-Quesa.

/// `TQ3AttributeType`: QuickDraw 3D's built-in attributes, the interactive renderer's solid geometry ID, and Quesa's
/// emissive colour and metallic.
public enum Q3AttributeType: Int32, Hashable, Sendable, CaseIterable {
    case surfaceUV = 1
    case shadingUV = 2
    case normal = 3
    case ambientCoefficient = 4
    case diffuseColor = 5
    case specularColor = 6
    case specularControl = 7
    case transparencyColor = 8
    case surfaceTangent = 9
    case highlightState = 10
    case surfaceShader = 11
    case emissiveColor = 12
    case metallic = 13
    /// `kQ3AttributeTypeConstructiveSolidGeometryID`: 'csgi'.
    case solidGeometryID = 0x6373_6769

    /// Whether views, groups, geometries and faces pass it down: Apple's "natural" attributes for those levels.
    public var inheritsAboveVertices: Bool {
        switch self {
        case .ambientCoefficient, .diffuseColor, .specularColor, .specularControl, .transparencyColor,
             .highlightState, .surfaceShader, .emissiveColor, .metallic, .solidGeometryID:
            true
        case .surfaceUV, .shadingUV, .normal, .surfaceTangent:
            false
        }
    }
}

/// An attribute's value.
public enum Q3Attribute {
    case surfaceUV(Q3Param2D)
    case shadingUV(Q3Param2D)
    case normal(Q3Vector3D)
    case ambientCoefficient(Float)
    case diffuseColor(Q3ColorRGB)
    case specularColor(Q3ColorRGB)
    case specularControl(Float)
    /// (0, 0, 0) is clear, (1, 1, 1) opaque.
    case transparencyColor(Q3ColorRGB)
    case surfaceTangent(Q3Tangent2D)
    case highlightState(Bool)
    case surfaceShader(Q3SurfaceShader)
    case emissiveColor(Q3ColorRGB)
    case metallic(Float)
    /// Which solid of the interactive renderer's `csgEquation` it's part of.
    case solidGeometryID(Q3SolidGeometryID)

    public var type: Q3AttributeType {
        switch self {
        case .surfaceUV: .surfaceUV
        case .shadingUV: .shadingUV
        case .normal: .normal
        case .ambientCoefficient: .ambientCoefficient
        case .diffuseColor: .diffuseColor
        case .specularColor: .specularColor
        case .specularControl: .specularControl
        case .transparencyColor: .transparencyColor
        case .surfaceTangent: .surfaceTangent
        case .highlightState: .highlightState
        case .surfaceShader: .surfaceShader
        case .emissiveColor: .emissiveColor
        case .metallic: .metallic
        case .solidGeometryID: .solidGeometryID
        }
    }
}

/// `TQ3SetObject`: at most one element of each custom type, registered with the class tree.
open class Q3Set: Q3SharedObject {

    private var elements: [Q3ObjectType: any Q3CustomElement] = [:]

    /// `Q3Set_New`.
    public override init() {}

    override open class var typeHierarchy: [Q3ObjectType] { [.shared, .set] }

    /// `Q3Set_Add`: replaces any element of the same type. The element's type must be registered.
    public func add<E: Q3CustomElement>(_ element: E) throws(Q3Error) {
        guard let type = Q3ObjectHierarchy.elementType(E.self) else { throw .unknownElementType }
        set(element, ofType: type)
    }

    func set(_ element: any Q3CustomElement, ofType type: Q3ObjectType) {
        elements[type] = element
        edited()
    }

    /// `Q3Set_Add`, by type: replaces any element of the type, which must be a registered element type.
    public func add(_ element: any Q3CustomElement, ofType type: Q3ObjectType) throws(Q3Error) {
        guard Q3ObjectHierarchy.isCustomElement(type) else { throw .unknownElementType }
        set(element, ofType: type)
    }

    /// `Q3Set_Get`.
    public func element<E: Q3CustomElement>(_ type: E.Type) -> E? {
        Q3ObjectHierarchy.elementType(E.self).flatMap { elements[$0] as? E }
    }

    /// `Q3Set_Get`, by type.
    public func element(ofType type: Q3ObjectType) -> (any Q3CustomElement)? { elements[type] }

    /// `Q3Set_Contains`.
    public func contains(elementOfType type: Q3ObjectType) -> Bool { elements[type] != nil }

    /// `Q3Set_Clear`.
    public func clear(elementOfType type: Q3ObjectType) {
        guard elements.removeValue(forKey: type) != nil else { return }
        edited()
    }

    /// `Q3Set_Clear`, by the element's type.
    public func clear<E: Q3CustomElement>(_ type: E.Type) {
        if let type = Q3ObjectHierarchy.elementType(E.self) { clear(elementOfType: type) }
    }

    /// `Q3Set_GetNextElementType`'s order: by type number.
    public var elementTypes: [Q3ObjectType] { elements.keys.sorted { $0.rawValue < $1.rawValue } }

    /// `Q3Set_Empty`.
    open func empty() {
        guard !elements.isEmpty else { return }
        elements = [:]
        edited()
    }

    /// The elements, by type number.
    var customElements: [(type: Q3ObjectType, element: any Q3CustomElement)] {
        elementTypes.compactMap { type in elements[type].map { (type, $0) } }
    }

    /// The copies of its custom attributes that pass down.
    var inheritedAttributes: [(type: Q3ObjectType, attribute: any Q3CustomAttribute)] {
        customElements.compactMap { type, element in
            guard let attribute = element as? any Q3CustomAttribute, attribute.passesDown else { return nil }
            return (type, attribute.inheritedCopy())
        }
    }

    func copyElements(to set: Q3Set) {
        set.elements = elements.mapValues { $0.duplicate() }
    }

    override open func duplicate() throws(Q3Error) -> Q3Object {
        let copy = Q3Set()
        copyElements(to: copy)
        return copy
    }
}

/// `TQ3AttributeSet`: at most one attribute of each type, and custom elements as any set has.
///
/// A surface shader attribute holds a reference to its shader, as QuickDraw 3D's does.
public final class Q3AttributeSet: Q3Set {

    private var values: [Q3AttributeType: Q3Attribute] = [:]

    public override init() {}

    public convenience init(_ attributes: [Q3Attribute]) {
        self.init()
        for attribute in attributes { add(attribute) }
    }

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .set, .attributeSet] }

    /// `Q3AttributeSet_Add`: replaces any attribute of the same type.
    public func add(_ attribute: Q3Attribute) {
        if case .surfaceShader(let shader) = attribute { shader.addReference() }
        releaseShader(of: attribute.type)
        values[attribute.type] = attribute
        edited()
    }

    /// `Q3AttributeSet_Get`.
    public subscript(type: Q3AttributeType) -> Q3Attribute? { values[type] }

    /// `Q3AttributeSet_Contains`.
    public func contains(_ type: Q3AttributeType) -> Bool { values[type] != nil }

    /// `Q3AttributeSet_Clear`.
    public func clear(_ type: Q3AttributeType) {
        guard values[type] != nil else { return }
        releaseShader(of: type)
        values[type] = nil
        edited()
    }

    /// `Q3AttributeSet_Empty`: its attributes and elements.
    override public func empty() {
        for type in Array(values.keys) { clear(type) }
        super.empty()
    }

    /// `Q3AttributeSet_GetNextAttributeType`'s order: by type number.
    public var types: [Q3AttributeType] { values.keys.sorted { $0.rawValue < $1.rawValue } }

    public var attributes: [Q3Attribute] { types.compactMap { values[$0] } }

    /// Whether it has no attributes and no elements.
    public var isEmpty: Bool { values.isEmpty && elementTypes.isEmpty }

    /// `Q3AttributeSet_Inherit`: this set's attributes, with the parent's filling the types it lacks. Custom
    /// attributes that inherit pass from either set as their inherited copies, this set's winning; those that don't
    /// inherit stay behind, as in Quesa. This set's custom elements that aren't attributes are kept.
    public func inheriting(from parent: Q3AttributeSet?) -> Q3AttributeSet {
        let result = Q3AttributeSet()
        for attribute in parent?.attributes ?? [] { result.add(attribute) }
        for attribute in attributes { result.add(attribute) }
        for (type, element) in customElements where !(element is any Q3CustomAttribute) { result.set(element, ofType: type) }
        for set in [parent, self] {
            for (type, attribute) in set?.inheritedAttributes ?? [] { result.set(attribute, ofType: type) }
        }
        return result
    }

    override public func duplicate() throws(Q3Error) -> Q3Object { duplicateSet() }

    func duplicateSet() -> Q3AttributeSet {
        let copy = Q3AttributeSet(attributes)
        copyElements(to: copy)
        return copy
    }

    override public func disposeContents() {
        for type in Array(values.keys) { releaseShader(of: type) }
        values = [:]
    }

    private func releaseShader(of type: Q3AttributeType) {
        if case .surfaceShader(let shader) = values[type] { shader.dispose() }
    }

    /// `Q3AttributeSet_Submit`: sets the view's current attributes.
    override public func submit(to view: Q3View) throws(Q3Error) {
        try view.submitAttributes(self)
    }

    // MARK: Typed access

    public var diffuseColor: Q3ColorRGB? {
        if case .diffuseColor(let value) = values[.diffuseColor] { value } else { nil }
    }

    public var transparencyColor: Q3ColorRGB? {
        if case .transparencyColor(let value) = values[.transparencyColor] { value } else { nil }
    }

    public var normal: Q3Vector3D? {
        if case .normal(let value) = values[.normal] { value } else { nil }
    }

    /// The texture coordinates, surface UV before shading UV, as Quesa's renderer prefers them.
    public var uv: Q3Param2D? {
        if case .surfaceUV(let value) = values[.surfaceUV] { return value }
        if case .shadingUV(let value) = values[.shadingUV] { return value }
        return nil
    }
}

/// The resolved values a renderer shades with: every attribute's current value.
public struct Q3AttributeState {
    public var ambientCoefficient: Float = 1
    /// White, as QuickDraw 3D 1.6 changed it to; 1.5 used 50% grey.
    public var diffuseColor = Q3ColorRGB(1, 1, 1)
    public var specularColor = Q3ColorRGB(0.5, 0.5, 0.5)
    public var specularControl: Float = 4
    public var transparencyColor = Q3ColorRGB(1, 1, 1)
    public var emissiveColor = Q3ColorRGB(0, 0, 0)
    public var metallic: Float = 0
    public var highlightState = false
    public var surfaceShader: Q3SurfaceShader?
    public var surfaceUV: Q3Param2D?
    public var shadingUV: Q3Param2D?
    public var normal: Q3Vector3D?
    public var surfaceTangent: Q3Tangent2D?
    public var solidGeometryID: Q3SolidGeometryID?
    /// Custom attributes that inherit, by type.
    public private(set) var customAttributes: [Q3ObjectType: any Q3CustomAttribute] = [:]

    public init() {}

    /// Puts the set's attributes over these. Below the geometry, only `natural` types pass down. Custom
    /// attributes that inherit pass as their inherited copies.
    public mutating func apply(_ set: Q3AttributeSet?, naturalOnly: Bool = false) {
        guard let set else { return }
        for attribute in set.attributes where !naturalOnly || attribute.type.inheritsAboveVertices {
            apply(attribute)
        }
        for (type, attribute) in set.inheritedAttributes { customAttributes[type] = attribute }
    }

    /// `Q3View_GetAttributeState` for a custom attribute.
    public func custom<A: Q3CustomAttribute>(_ type: A.Type) -> A? {
        Q3ObjectHierarchy.elementType(A.self).flatMap { customAttributes[$0] as? A }
    }

    public mutating func apply(_ attribute: Q3Attribute) {
        switch attribute {
        case .surfaceUV(let v): surfaceUV = v
        case .shadingUV(let v): shadingUV = v
        case .normal(let v): normal = v
        case .ambientCoefficient(let v): ambientCoefficient = v
        case .diffuseColor(let v): diffuseColor = v
        case .specularColor(let v): specularColor = v
        case .specularControl(let v): specularControl = v
        case .transparencyColor(let v): transparencyColor = v
        case .surfaceTangent(let v): surfaceTangent = v
        case .highlightState(let v): highlightState = v
        case .surfaceShader(let v): surfaceShader = v
        case .emissiveColor(let v): emissiveColor = v
        case .metallic(let v): metallic = v
        case .solidGeometryID(let v): solidGeometryID = v
        }
    }

    /// The view's default attribute set, as `Q3View_New` makes it.
    public static func viewDefaults() -> Q3AttributeSet {
        let state = Q3AttributeState()
        return Q3AttributeSet([
            .ambientCoefficient(state.ambientCoefficient), .diffuseColor(state.diffuseColor),
            .specularColor(state.specularColor), .specularControl(state.specularControl),
            .transparencyColor(state.transparencyColor), .highlightState(false), .metallic(0),
        ])
    }
}
