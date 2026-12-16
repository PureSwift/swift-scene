// QD3DSet.h and QD3D.h: custom elements and attributes a C program registers, the sets and shapes that hold them,
// and the attribute set access a renderer uses.
//
// A C element is a block of the size it was registered with, which the set owns. Its class's methods copy the
// program's data in and out; without them the bytes are copied as they are, as QuickDraw 3D does. A copy of a set
// copies its elements with the duplicate method, and an element the set lets go of is given to the delete method.

import CQuickDraw3D
import SceneQuickDraw3D
import Synchronization

// MARK: - Classes

/// A class a C program registered, by its metahandler: `TQ3XObjectClass`.
class CObjectClass: @unchecked Sendable {
    let type: Q3ObjectType
    let name: String
    let metaHandler: TQ3XMetaHandler

    init(type: Q3ObjectType, name: String, metaHandler: @escaping TQ3XMetaHandler) {
        self.type = type
        self.name = name
        self.metaHandler = metaHandler
    }

    /// `Q3XObjectClass_GetMethod`.
    func method(_ methodType: TQ3Uns32) -> TQ3XFunctionPointer? {
        metaHandler(methodType)
    }

    /// A method's address answered as a number, as the version and inherit methods are.
    func value(_ methodType: TQ3Uns32) -> UInt? {
        method(methodType).map { unsafeBitCast($0, to: UInt.self) }
    }

    // The I/O method types are signed in the headers.
    func method(_ methodType: Int32) -> TQ3XFunctionPointer? { method(TQ3Uns32(bitPattern: methodType)) }
    func method<F>(_ methodType: Int32, as function: F.Type) -> F? { method(TQ3Uns32(bitPattern: methodType), as: function) }

    func method<F>(_ methodType: TQ3Uns32, as function: F.Type) -> F? {
        method(methodType).map { unsafeBitCast($0, to: F.self) }
    }

    /// The handle a C program holds for the class, which lives while it's registered.
    var handle: OpaquePointer { OpaquePointer(Unmanaged.passUnretained(self).toOpaque()) }

    static func from(_ handle: OpaquePointer) -> CObjectClass {
        Unmanaged<CObjectClass>.fromOpaque(UnsafeRawPointer(handle)).takeUnretainedValue()
    }
}

/// A custom element or attribute class: the size of its data and the methods that copy it.
final class CElementClass: CObjectClass, @unchecked Sendable {
    let size: Int
    let isAttribute: Bool
    let copyAdd: TQ3XElementCopyAddMethod?
    let copyReplace: TQ3XElementCopyReplaceMethod?
    let copyGet: TQ3XElementCopyGetMethod?
    let copyDuplicate: TQ3XElementCopyDuplicateMethod?
    let delete: TQ3XElementDeleteMethod?
    /// `kQ3XMethodTypeAttributeInherit`, which the metahandler answers with a boolean rather than a function.
    let inherits: Bool
    let copyInherit: TQ3XAttributeCopyInheritMethod?

    init(type: Q3ObjectType, name: String, size: Int, isAttribute: Bool, metaHandler: @escaping TQ3XMetaHandler) {
        self.size = size
        self.isAttribute = isAttribute
        copyAdd = metaHandler(kQ3XMethodTypeElementCopyAdd).map { unsafeBitCast($0, to: TQ3XElementCopyAddMethod.self) }
        copyReplace = metaHandler(kQ3XMethodTypeElementCopyReplace).map { unsafeBitCast($0, to: TQ3XElementCopyReplaceMethod.self) }
        copyGet = metaHandler(kQ3XMethodTypeElementCopyGet).map { unsafeBitCast($0, to: TQ3XElementCopyGetMethod.self) }
        copyDuplicate = metaHandler(kQ3XMethodTypeElementCopyDuplicate).map { unsafeBitCast($0, to: TQ3XElementCopyDuplicateMethod.self) }
        delete = metaHandler(kQ3XMethodTypeElementDelete).map { unsafeBitCast($0, to: TQ3XElementDeleteMethod.self) }
        inherits = isAttribute && metaHandler(kQ3XMethodTypeAttributeInherit)
            .map { unsafeBitCast($0, to: UInt.self) & 0xFF != 0 } ?? false
        copyInherit = metaHandler(kQ3XMethodTypeAttributeCopyInherit).map { unsafeBitCast($0, to: TQ3XAttributeCopyInheritMethod.self) }
        super.init(type: type, name: name, metaHandler: metaHandler)
    }
}

/// The classes C programs registered, by type, kept while they're registered.
let cClasses = Mutex<[Q3ObjectType: CObjectClass]>([:])

func cElementClass(_ type: TQ3ElementType) -> CElementClass? {
    cClasses.withLock { $0[Q3ObjectType(type)] as? CElementClass }
}

// MARK: - Elements

/// An element's block, which goes to the class's delete method when the last set holding it lets it go.
final class CElementData: @unchecked Sendable {
    let elementClass: CElementClass
    let bytes: UnsafeMutableRawPointer

    init(_ elementClass: CElementClass) {
        self.elementClass = elementClass
        bytes = .allocate(byteCount: max(elementClass.size, 1), alignment: 16)
        bytes.initializeMemory(as: UInt8.self, repeating: 0, count: max(elementClass.size, 1))
    }

    /// A new block holding the program's data, through the copy-add method.
    convenience init(_ elementClass: CElementClass, from data: UnsafeRawPointer) throws(Q3Error) {
        self.init(elementClass)
        try copy(from: data, with: elementClass.copyAdd)
    }

    /// Copies `data` in with the method, or byte for byte without one.
    func copy(from data: UnsafeRawPointer, with method: (@convention(c) (UnsafeRawPointer, UnsafeMutableRawPointer) -> TQ3Status)?)
        throws(Q3Error) {
        if let method {
            guard method(data, bytes) == kQ3Success else { throw .invalidParameter }
        } else {
            bytes.copyMemory(from: data, byteCount: elementClass.size)
        }
    }

    /// Copies the block out to the program, through the copy-get method.
    func get(into data: UnsafeMutableRawPointer) throws(Q3Error) {
        if let copyGet = elementClass.copyGet {
            guard copyGet(bytes, data) == kQ3Success else { throw .invalidParameter }
        } else {
            data.copyMemory(from: bytes, byteCount: elementClass.size)
        }
    }

    /// A copy, through the method given, or byte for byte.
    func copied(with method: (@convention(c) (UnsafeRawPointer, UnsafeMutableRawPointer) -> TQ3Status)?) -> CElementData {
        let copy = CElementData(elementClass)
        if let method {
            _ = method(bytes, copy.bytes)
        } else {
            copy.bytes.copyMemory(from: bytes, byteCount: elementClass.size)
        }
        return copy
    }

    /// Whether its class writes it to a file.
    var isWritten: Bool { elementClass.method(kQ3XMethodTypeObjectWrite) != nil }

    /// Writes it through its class's traverse and write methods. The traverse method is given a set standing in
    /// for the one that holds it.
    func write(to writer: inout Q3MetafileWriter) throws(Q3Error) {
        let set = Q3Set()
        let setHandle = handle(set)
        defer { release(setHandle) }
        try writeThroughMethods(elementClass, object: setHandle, data: bytes, to: &writer)
    }

    deinit {
        _ = elementClass.delete?(bytes)
        bytes.deallocate()
    }
}

/// The class a C element's read closure reads, which is known only once it's registered.
private final class ElementClassBox: @unchecked Sendable {
    var elementClass: CElementClass?
}

/// Reads an element through its class's read data method, which adds it to the set it's given: a set made for the
/// call, from which the element is taken.
private func readElement(_ box: ElementClassBox, _ reader: inout Q3MetafileReader) throws(Q3Error) -> any Q3CustomElement {
    guard let elementClass = box.elementClass,
          let readData = elementClass.method(kQ3XMethodTypeObjectReadData, as: TQ3XObjectReadDataMethod.self) else {
        throw .invalidObjectClass
    }
    let set = Q3Set()
    let setHandle = handle(set)
    defer { release(setHandle) }
    let status = withFileHandle { file in withReader(&reader) { readData(setHandle, file) } }
    guard status == kQ3Success, let element = set.element(ofType: elementClass.type) else { throw .invalidMetafilePrimitive }
    return element
}

/// A C program's element in a set.
struct CElement: Q3CustomElement {
    let data: CElementData

    static var elementName: String { "" }
    var isWritten: Bool { data.isWritten }
    func write(to writer: inout Q3MetafileWriter) throws(Q3Error) { try data.write(to: &writer) }
    init(from reader: inout Q3MetafileReader) throws(Q3Error) { throw .invalidMetafilePrimitive }
    init(_ data: CElementData) { self.data = data }
    func duplicate() -> CElement { CElement(data.copied(with: data.elementClass.copyDuplicate)) }
}

/// A C program's attribute in an attribute set, which passes down as its class says.
struct CAttribute: Q3CustomAttribute {
    let data: CElementData

    static var elementName: String { "" }
    var isWritten: Bool { data.isWritten }
    func write(to writer: inout Q3MetafileWriter) throws(Q3Error) { try data.write(to: &writer) }
    init(from reader: inout Q3MetafileReader) throws(Q3Error) { throw .invalidMetafilePrimitive }
    init(_ data: CElementData) { self.data = data }
    func duplicate() -> CAttribute { CAttribute(data.copied(with: data.elementClass.copyDuplicate)) }
    var passesDown: Bool { data.elementClass.inherits }
    func inheritedCopy() -> CAttribute { CAttribute(data.copied(with: data.elementClass.copyInherit)) }
}

/// The block of a C element a set holds.
private func elementData(_ element: (any Q3CustomElement)?) -> CElementData? {
    (element as? CElement)?.data ?? (element as? CAttribute)?.data
}

private func element(_ data: CElementData) -> any Q3CustomElement {
    data.elementClass.isAttribute ? CAttribute(data) : CElement(data)
}

// MARK: - Registering

/// Registers the class with a type of its own, or with `ownType`.
private func registerElementClass(_ name: UnsafePointer<CChar>, _ size: TQ3Uns32, _ metaHandler: @escaping TQ3XMetaHandler,
                                  isAttribute: Bool, ownType: Q3ObjectType? = nil) throws(Q3Error) -> CElementClass {
    let name = String(cString: name)
    let box = ElementClassBox()
    var read: (@Sendable (inout Q3MetafileReader) throws(Q3Error) -> any Q3CustomElement)?
    if metaHandler(TQ3XMethodType(bitPattern: kQ3XMethodTypeObjectReadData)) != nil {
        read = { (reader: inout Q3MetafileReader) throws(Q3Error) -> any Q3CustomElement in try readElement(box, &reader) }
    }
    let type = try Q3ObjectHierarchy.register(elementNamed: name, isAttribute: isAttribute, type: ownType, read: read)
    let elementClass = CElementClass(type: type, name: name, size: Int(size), isAttribute: isAttribute,
                                     metaHandler: metaHandler)
    box.elementClass = elementClass
    cClasses.withLock { $0[type] = elementClass }
    return elementClass
}

/// Registers an element class of data `sizeOfElement` bytes long, below `Element`, and writes the type given it.
@c @implementation
public func Q3XElementClass_Register(_ elementType: UnsafeMutablePointer<TQ3ElementType>, _ name: UnsafePointer<CChar>,
                                     _ sizeOfElement: TQ3Uns32, _ metaHandler: TQ3XMetaHandler) -> TQ3XObjectClass? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3XObjectClass? in
        let elementClass = try registerElementClass(name, sizeOfElement, metaHandler, isAttribute: false)
        elementType.pointee = elementClass.type.rawValue
        return elementClass.handle
    }
}

/// Registers an attribute class below `Attribute`: an element that attribute sets pass down when its class says so.
@c @implementation
public func Q3XAttributeClass_Register(_ attributeType: UnsafeMutablePointer<TQ3AttributeType>, _ className: UnsafePointer<CChar>,
                                       _ sizeOfElement: TQ3Uns32, _ metaHandler: TQ3XMetaHandler) -> TQ3XObjectClass? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3XObjectClass? in
        let elementClass = try registerElementClass(className, sizeOfElement, metaHandler, isAttribute: true)
        attributeType.pointee = elementClass.type.rawValue
        return elementClass.handle
    }
}

/// QuickDraw 3D 1.5's registration: the element's type is the program's own.
@c @implementation
public func Q3ElementClass_Register(_ elementType: TQ3ElementType, _ name: UnsafePointer<CChar>, _ sizeOfElement: TQ3Uns32,
                                    _ metaHandler: TQ3MetaHandler) -> TQ3ObjectClass? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3ObjectClass? in
        try registerElementClass(name, sizeOfElement, metaHandler, isAttribute: false,
                                 ownType: Q3ObjectType(elementType)).handle
    }
}

/// QuickDraw 3D 1.5's registration: the attribute's type is the program's own, which can't be a built-in one's.
@c @implementation
public func Q3AttributeClass_Register(_ attributeType: TQ3AttributeType, _ creatorName: UnsafePointer<CChar>,
                                      _ sizeOfElement: TQ3Uns32, _ metaHandler: TQ3MetaHandler) -> TQ3ObjectClass? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3ObjectClass? in
        guard Q3AttributeType(qd3d: attributeType) == nil else { throw .attributeInvalidType }
        return try registerElementClass(creatorName, sizeOfElement, metaHandler, isAttribute: true,
                                        ownType: Q3ObjectType(attributeType)).handle
    }
}

/// The size of a registered element's data, or of a built-in attribute's.
@c @implementation
public func Q3ElementType_GetElementSize(_ elementType: TQ3ElementType, _ sizeOfElement: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    Q3XElementType_GetElementSize(elementType, sizeOfElement)
}

@c @implementation
public func Q3XElementType_GetElementSize(_ elementType: TQ3ElementType, _ sizeOfElement: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        if let type = Q3AttributeType(qd3d: elementType) {
            sizeOfElement.pointee = TQ3Uns32(attributeSize(type))
        } else if let elementClass = cElementClass(elementType) {
            sizeOfElement.pointee = TQ3Uns32(elementClass.size)
        } else {
            throw .invalidObjectType
        }
    }
}

// MARK: - Sets

/// Adds the data as an element of the type, replacing one the set has: a built-in attribute's in an attribute set,
/// else a registered element's.
func addElement(_ set: Q3Set, _ theType: TQ3ElementType, _ data: UnsafeRawPointer) throws(Q3Error) {
    if let attributes = set as? Q3AttributeSet, Q3AttributeType(qd3d: theType) != nil {
        try attributes.add(attribute(theType, data))
        return
    }
    guard let elementClass = cElementClass(theType) else { throw .unknownElementType }
    let type = Q3ObjectType(theType)
    if let existing = elementData(set.element(ofType: type)), let copyReplace = elementClass.copyReplace {
        try existing.copy(from: data, with: copyReplace)
        set.edited()
    } else {
        try set.add(element(CElementData(elementClass, from: data)), ofType: type)
    }
}

/// Copies the element of the type out of the set.
func getElement(_ set: Q3Set, _ theType: TQ3ElementType, _ data: UnsafeMutableRawPointer) throws(Q3Error) {
    if let attributes = set as? Q3AttributeSet, let type = Q3AttributeType(qd3d: theType) {
        guard let value = attributes[type] else { throw .attributeNotContained }
        store(value, in: data)
        return
    }
    guard let element = elementData(set.element(ofType: Q3ObjectType(theType))) else { throw .attributeNotContained }
    try element.get(into: data)
}

@c @implementation
public func Q3Set_Add(_ theSet: TQ3SetObject, _ theType: TQ3ElementType, _ data: UnsafeRawPointer) -> TQ3Status {
    attempt { () throws(Q3Error) in try addElement(object(theSet, as: Q3Set.self), theType, data) }
}

@c @implementation
public func Q3Set_Get(_ theSet: TQ3SetObject, _ theType: TQ3ElementType, _ data: UnsafeMutableRawPointer) -> TQ3Status {
    attempt { () throws(Q3Error) in try getElement(object(theSet, as: Q3Set.self), theType, data) }
}

// MARK: - Shapes

private func shape(_ handle: TQ3ShapeObject) throws(Q3Error) -> Q3Shape {
    try object(handle, as: Q3Shape.self)
}

/// Adds an element to the shape's set, making it a set if it has none.
@c @implementation
public func Q3Shape_AddElement(_ shape: TQ3ShapeObject, _ theType: TQ3ElementType, _ data: UnsafeRawPointer) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let target = try SceneQuickDraw3DABI.shape(shape)
        if target.set == nil {
            let set = Q3Set()
            target.set = set
            set.dispose()
        }
        try addElement(target.set!, theType, data)
        target.edited()
    }
}

@c @implementation
public func Q3Shape_GetElement(_ shape: TQ3ShapeObject, _ theType: TQ3ElementType, _ data: UnsafeMutableRawPointer) -> TQ3Status {
    attempt { () throws(Q3Error) in
        guard let set = try SceneQuickDraw3DABI.shape(shape).set else { throw .attributeNotContained }
        try getElement(set, theType, data)
    }
}

@c @implementation
public func Q3Shape_ContainsElement(_ shape: TQ3ShapeObject, _ theType: TQ3ElementType) -> TQ3Boolean {
    attempt(failing: kQ3False) { () throws(Q3Error) -> TQ3Boolean in
        guard let set = try SceneQuickDraw3DABI.shape(shape).set else { return kQ3False }
        if let attributes = set as? Q3AttributeSet, let type = Q3AttributeType(qd3d: theType) {
            return TQ3Boolean(attributes.contains(type))
        }
        return TQ3Boolean(set.contains(elementOfType: Q3ObjectType(theType)))
    }
}

/// Walks the shape's element types as `Q3Set_GetNextElementType` walks a set's.
@c @implementation
public func Q3Shape_GetNextElementType(_ shape: TQ3ShapeObject, _ theType: UnsafeMutablePointer<TQ3ElementType>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        guard let set = try SceneQuickDraw3DABI.shape(shape).set else {
            theType.pointee = TQ3ElementType(kQ3ElementTypeNone.rawValue)
            return
        }
        theType.pointee = nextType(in: set, after: theType.pointee)
    }
}

@c @implementation
public func Q3Shape_EmptyElements(_ shape: TQ3ShapeObject) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let target = try SceneQuickDraw3DABI.shape(shape)
        target.set?.empty()
        target.edited()
    }
}

@c @implementation
public func Q3Shape_ClearElement(_ shape: TQ3ShapeObject, _ theType: TQ3ElementType) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let target = try SceneQuickDraw3DABI.shape(shape)
        guard let set = target.set else { return }
        if let attributes = set as? Q3AttributeSet, let type = Q3AttributeType(qd3d: theType) {
            attributes.clear(type)
        } else {
            set.clear(elementOfType: Q3ObjectType(theType))
        }
        target.edited()
    }
}

// MARK: - Attribute sets for renderers

/// Bits for the built-in attributes the set holds, and `kQ3XAttributeMaskCustomAttribute` when it holds one of a
/// program's own. The solid geometry ID has no bit of its own, and counts as a custom one, as in Quesa.
@c @implementation
public func Q3XAttributeSet_GetMask(_ attributeSet: TQ3AttributeSet) -> TQ3XAttributeMask {
    attempt(failing: TQ3XAttributeMask(kQ3XAttributeMaskNone)) { () throws(Q3Error) -> TQ3XAttributeMask in
        let set = try object(attributeSet, as: Q3AttributeSet.self)
        var mask: TQ3Uns32 = 0
        for type in set.types where type != .solidGeometryID && Q3AttributeType(qd3d: type.rawValue) != nil {
            mask |= 1 << TQ3Uns32(type.rawValue - 1)
        }
        if set.contains(.solidGeometryID) || set.elementTypes.contains(where: { cElementClass($0.rawValue)?.isAttribute ?? false }) {
            mask |= TQ3Uns32(kQ3XAttributeMaskCustomAttribute)
        }
        return mask
    }
}

/// Each attribute set's copies of its built-in attributes, as `Q3XAttributeSet_GetPointer` hands them out, kept
/// until the set goes or changes.
private final class AttributeCopies: @unchecked Sendable {
    weak var set: Q3AttributeSet?
    var editIndex: UInt32
    var blocks: [TQ3AttributeType: UnsafeMutableRawPointer] = [:]

    init(_ set: Q3AttributeSet) {
        self.set = set
        editIndex = set.editIndex
    }

    deinit { for block in blocks.values { block.deallocate() } }
}

private let attributeCopies = Mutex<[ObjectIdentifier: AttributeCopies]>([:])

/// A pointer to the attribute's data in the set, or NULL when it hasn't one. A program's own attribute is the
/// set's block itself. A built-in attribute is a copy to read, which lasts until the set changes or goes.
@c @implementation
public func Q3XAttributeSet_GetPointer(_ attributeSet: TQ3AttributeSet, _ attributeType: TQ3AttributeType) -> UnsafeMutableRawPointer? {
    attempt(failing: nil) { () throws(Q3Error) -> UnsafeMutableRawPointer? in
        let set = try object(attributeSet, as: Q3AttributeSet.self)
        guard let type = Q3AttributeType(qd3d: attributeType) else {
            return elementData(set.element(ofType: Q3ObjectType(attributeType)))?.bytes
        }
        guard let value = set[type] else { return nil }
        // The address leaves the lock as a number: the block is the set's, not the lock's.
        let address = attributeCopies.withLock { copies -> UInt in
            copies = copies.filter { $0.value.set != nil }
            let key = ObjectIdentifier(set)
            var entry = copies[key] ?? AttributeCopies(set)
            if entry.editIndex != set.editIndex {
                entry = AttributeCopies(set)
            }
            copies[key] = entry
            if let block = entry.blocks[attributeType] { return UInt(bitPattern: block) }
            let block = UnsafeMutableRawPointer.allocate(byteCount: attributeSize(type), alignment: 16)
            if case .surfaceShader(let shader) = value {
                // The set's own shader, without the reference `store` would add.
                block.storeBytes(of: OpaquePointer(Unmanaged.passUnretained(shader).toOpaque()), as: OpaquePointer.self)
            } else {
                store(value, in: block)
            }
            entry.blocks[attributeType] = block
            return UInt(bitPattern: block)
        }
        return UnsafeMutableRawPointer(bitPattern: address)
    }
}

// MARK: - Classes

@c @implementation
public func Q3XObjectClass_GetType(_ objectClass: TQ3XObjectClass, _ theType: UnsafeMutablePointer<TQ3ObjectType>) -> TQ3Status {
    attempt { () throws(Q3Error) in theType.pointee = CObjectClass.from(objectClass).type.rawValue }
}

/// What the class's metahandler gives for the method type.
@c @implementation
public func Q3XObjectClass_GetMethod(_ objectClass: TQ3XObjectClass, _ methodType: TQ3XMethodType) -> TQ3XFunctionPointer? {
    Q3ErrorManager.bottleneck()
    return CObjectClass.from(objectClass).method(methodType)
}
