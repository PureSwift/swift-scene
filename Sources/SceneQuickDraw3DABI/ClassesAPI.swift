// QD3DExtension.h: classes a C program registers in the class tree, and their objects.
//
// A C class derives from a shared object, a shape, a renderer, or another C class. Its objects are engine objects that answer
// the class's type, holding a block of private data for each C class in their line, which the classes' new, delete
// and duplicate methods fill, empty and copy. Methods a class doesn't have come from its parent. Objects are read
// through the class's read method and written through its traverse and write methods, with QD3DIO.h's primitives.

import CQuickDraw3D
import SceneQuickDraw3D
import Synchronization

/// A class a C program registered with `Q3XObjectHierarchy_RegisterClass`.
final class CClass: CObjectClass, @unchecked Sendable {
    let parentClass: CClass?
    /// The engine class its objects are: a shared object, a shape or a renderer.
    let base: Q3ObjectType
    let instanceSize: Int
    /// The class's own private data, `methodsSize` bytes, given to its register and unregister methods.
    let classPrivate: UnsafeMutableRawPointer

    init(type: Q3ObjectType, name: String, metaHandler: @escaping TQ3XMetaHandler, parentClass: CClass?,
         base: Q3ObjectType, instanceSize: Int, methodsSize: Int) {
        self.parentClass = parentClass
        self.base = base
        self.instanceSize = instanceSize
        classPrivate = .allocate(byteCount: max(methodsSize, 1), alignment: 16)
        classPrivate.initializeMemory(as: UInt8.self, repeating: 0, count: max(methodsSize, 1))
        super.init(type: type, name: name, metaHandler: metaHandler)
    }

    /// The class's method, or its parent's.
    override func method(_ methodType: TQ3Uns32) -> TQ3XFunctionPointer? {
        metaHandler(methodType) ?? parentClass?.method(methodType)
    }

    /// The C classes from the first below the engine's down to this one.
    var line: [CClass] { (parentClass?.line ?? []) + [self] }

    deinit { classPrivate.deallocate() }
}

/// An object of a C class: its class, and the private data of each class in its line.
protocol CInstance: Q3SharedObject {
    var cClass: CClass { get }
    var privateData: [Q3ObjectType: UnsafeMutableRawPointer] { get }
}

extension CInstance {
    /// The object's handle without a reference, as its class's methods are given it.
    var unownedHandle: OpaquePointer { OpaquePointer(Unmanaged.passUnretained(self).toOpaque()) }

    /// Each class's block, zeroed, made new by its new method; `parameters` goes to the object's own class.
    func makePrivateData(_ parameters: UnsafeMutableRawPointer?) throws(Q3Error) {
        for c in cClass.line {
            guard let block = privateData[c.type] else { continue }
            if let new = c.metaHandler(kQ3XMethodTypeObjectNew).map({ unsafeBitCast($0, to: TQ3XObjectNewMethod.self) }) {
                guard new(unownedHandle, block, c === cClass ? parameters : nil) == kQ3Success else { throw .outOfMemory }
            }
        }
    }

    /// Gives each class's block to its delete method, the object's own class first.
    func deletePrivateData() {
        for c in cClass.line.reversed() {
            guard let block = privateData[c.type],
                  let delete = c.metaHandler(kQ3XMethodTypeObjectDelete).map({ unsafeBitCast($0, to: TQ3XObjectDeleteMethod.self) })
            else { continue }
            delete(unownedHandle, block)
        }
    }

    /// Copies each class's block into the copy, through its duplicate method or byte for byte.
    func copyPrivateData(to copy: any CInstance) throws(Q3Error) {
        for c in cClass.line {
            guard let from = privateData[c.type], let to = copy.privateData[c.type] else { continue }
            if let duplicate = c.metaHandler(kQ3XMethodTypeObjectDuplicate).map({ unsafeBitCast($0, to: TQ3XObjectDuplicateMethod.self) }) {
                guard duplicate(unownedHandle, from, copy.unownedHandle, to) == kQ3Success else { throw .outOfMemory }
            } else {
                to.copyMemory(from: from, byteCount: c.instanceSize)
            }
        }
    }

    /// Writes the object through its class's traverse and write methods, given its own class's block.
    func writeData(to writer: inout Q3MetafileWriter) throws(Q3Error) {
        let data = privateData[cClass.type] ?? UnsafeMutableRawPointer(unownedHandle)
        try writeThroughMethods(cClass, object: unownedHandle, data: data, to: &writer)
    }
}

/// Zeroed blocks for the classes in the line that keep private data.
func privateBlocks(_ cClass: CClass) -> [Q3ObjectType: UnsafeMutableRawPointer] {
    var blocks: [Q3ObjectType: UnsafeMutableRawPointer] = [:]
    for c in cClass.line where c.instanceSize > 0 {
        let block = UnsafeMutableRawPointer.allocate(byteCount: c.instanceSize, alignment: 16)
        block.initializeMemory(as: UInt8.self, repeating: 0, count: c.instanceSize)
        blocks[c.type] = block
    }
    return blocks
}

/// An object of a C class derived from a shared object.
final class CSharedInstance: Q3SharedObject, CInstance, Q3MetafileCodable {
    let cClass: CClass
    let privateData: [Q3ObjectType: UnsafeMutableRawPointer]

    init(_ cClass: CClass) {
        self.cClass = cClass
        privateData = privateBlocks(cClass)
    }

    override var leafType: Q3ObjectType { cClass.type }
    override func isType(_ type: Q3ObjectType) -> Bool { super.isType(type) || cClass.line.contains { $0.type == type } }
    override func disposeContents() { deletePrivateData() }
    override func duplicate() throws(Q3Error) -> Q3Object {
        let copy = CSharedInstance(cClass)
        try copyPrivateData(to: copy)
        return copy
    }
    func write(to writer: inout Q3MetafileWriter) throws(Q3Error) { try writeData(to: &writer) }
    static func read(from reader: inout Q3MetafileReader) throws(Q3Error) -> Self { throw .invalidObjectClass }
    deinit { for block in privateData.values { block.deallocate() } }
}

/// An object of a C class derived from a shape.
final class CShapeInstance: Q3Shape, CInstance, Q3MetafileCodable {
    let cClass: CClass
    let privateData: [Q3ObjectType: UnsafeMutableRawPointer]

    init(_ cClass: CClass) {
        self.cClass = cClass
        privateData = privateBlocks(cClass)
    }

    override var leafType: Q3ObjectType { cClass.type }
    override func isType(_ type: Q3ObjectType) -> Bool { super.isType(type) || cClass.line.contains { $0.type == type } }
    override func disposeContents() {
        deletePrivateData()
        super.disposeContents()
    }
    override func duplicate() throws(Q3Error) -> Q3Object {
        let copy = CShapeInstance(cClass)
        try copyPrivateData(to: copy)
        copy.set = set
        return copy
    }
    func write(to writer: inout Q3MetafileWriter) throws(Q3Error) { try writeData(to: &writer) }
    static func read(from reader: inout Q3MetafileReader) throws(Q3Error) -> Self { throw .invalidObjectClass }
    deinit { for block in privateData.values { block.deallocate() } }
}

/// A new object of the class, made by its classes' new methods.
private func newInstance(_ cClass: CClass, _ parameters: UnsafeMutableRawPointer?) throws(Q3Error) -> Q3SharedObject {
    let instance: any CInstance = switch cClass.base {
    case .shape: CShapeInstance(cClass)
    case .renderer: CRendererInstance(cClass)
    default: CSharedInstance(cClass)
    }
    try instance.makePrivateData(parameters)
    return instance
}

/// A new renderer of a C class, or nil when the type isn't one's.
func newPluginRenderer(_ type: Q3ObjectType) throws(Q3Error) -> Q3Renderer? {
    guard let cClass = rendererClass(type) else { return nil }
    return try newInstance(cClass, nil) as? Q3Renderer
}

/// The C class of a plug-in renderer's type.
func rendererClass(_ type: Q3ObjectType) -> CClass? {
    let cClass = cClasses.withLock { $0[type] as? CClass }
    return cClass?.base == .renderer ? cClass : nil
}

/// The class a C class's read closure reads, which is known only once it's registered.
private final class ClassBox: @unchecked Sendable {
    var cClass: CClass?
}

/// Reads an object through its class's read method, which makes it and returns it with a reference.
private func readInstance(_ box: ClassBox, _ reader: inout Q3MetafileReader) throws(Q3Error) -> Q3SharedObject {
    guard let cClass = box.cClass,
          let read = cClass.method(kQ3XMethodTypeObjectRead, as: TQ3XObjectReadMethod.self) else { throw .invalidObjectClass }
    guard let made = withFileHandle({ file in withReader(&reader) { read(file) } }) else { throw .invalidMetafilePrimitive }
    defer { release(made) }
    guard let object = object(made) as? Q3SharedObject else { throw .invalidObjectClass }
    return object
}

// MARK: - Registering

/// The engine class below which a class derived from `parent` is made: a C class's own, or a shared object, shape or
/// renderer.
private func baseClass(of parent: Q3ObjectType, _ parentClass: CClass?) throws(Q3Error) -> Q3ObjectType {
    if let parentClass { return parentClass.base }
    guard parent == .shared || parent == .shape || parent == .renderer else { throw .invalidObjectClass }
    return parent
}

/// Runs the class's register method; a failure takes the class out again.
private func runRegisterMethod(_ cClass: CClass) throws(Q3Error) {
    guard let register = cClass.metaHandler(kQ3XMethodTypeObjectClassRegister) else { return }
    let registerMethod = unsafeBitCast(register, to: TQ3XObjectClassRegisterMethod.self)
    guard registerMethod(cClass.handle, cClass.classPrivate) != kQ3Success else { return }
    cClasses.withLock { $0[cClass.type] = nil }
    try? Q3ObjectHierarchy.unregister(cClass.type)
    throw .invalidObjectClass
}

private func registerClass(parent: Q3ObjectType, name: String, metaHandler: @escaping TQ3XMetaHandler,
                           methodsSize: Int, instanceSize: Int) throws(Q3Error) -> CClass {
    let parentClass: CClass? = cClasses.withLock { classes -> CClass? in classes[parent] as? CClass }
    let base = try baseClass(of: parent, parentClass)
    let box = ClassBox()
    let readType = TQ3XMethodType(bitPattern: kQ3XMethodTypeObjectRead)
    let reads = metaHandler(readType) != nil || parentClass?.method(readType) != nil
    var read: (@Sendable (inout Q3MetafileReader) throws(Q3Error) -> Q3SharedObject)?
    if reads {
        read = { (reader: inout Q3MetafileReader) throws(Q3Error) -> Q3SharedObject in try readInstance(box, &reader) }
    }
    let type = try Q3ObjectHierarchy.register(className: name, parent: parent, read: read)
    let cClass = CClass(type: type, name: name, metaHandler: metaHandler, parentClass: parentClass, base: base,
                        instanceSize: instanceSize, methodsSize: methodsSize)
    box.cClass = cClass
    cClasses.withLock { $0[type] = cClass }
    try runRegisterMethod(cClass)
    return cClass
}

/// Registers a class below `parentType`: a shared object, a shape, a renderer, or a C class. Writes the type it's given, and
/// runs its register method.
@c @implementation
public func Q3XObjectHierarchy_RegisterClass(_ parentType: TQ3ObjectType, _ objectType: UnsafeMutablePointer<TQ3ObjectType>,
                                             _ objectName: UnsafePointer<CChar>, _ metaHandler: TQ3XMetaHandler,
                                             _ virtualMetaHandler: TQ3XMetaHandler?, _ methodsSize: TQ3Uns32,
                                             _ instanceSize: TQ3Uns32) -> TQ3XObjectClass? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3XObjectClass? in
        let cClass = try registerClass(parent: Q3ObjectType(parentType), name: String(cString: objectName),
                                       metaHandler: metaHandler, methodsSize: Int(methodsSize),
                                       instanceSize: Int(instanceSize))
        objectType.pointee = cClass.type.rawValue
        return cClass.handle
    }
}

/// Takes a C class out of the tree, running its unregister method; a class another derives from stays.
@c @implementation
public func Q3XObjectHierarchy_UnregisterClass(_ objectClass: TQ3XObjectClass) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let registered = CObjectClass.from(objectClass)
        try Q3ObjectHierarchy.unregister(registered.type)
        if let cClass = registered as? CClass,
           let unregister = cClass.metaHandler(kQ3XMethodTypeObjectClassUnregister)
            .map({ unsafeBitCast($0, to: TQ3XObjectClassUnregisterMethod.self) }) {
            unregister(cClass.handle, cClass.classPrivate)
        }
        cClasses.withLock { $0[registered.type] = nil }
    }
}

/// QuickDraw 3D 1.5's name for `Q3XObjectHierarchy_UnregisterClass`.
@c @implementation
public func Q3ObjectClass_Unregister(_ objectClass: TQ3ObjectClass) -> TQ3Status {
    Q3XObjectHierarchy_UnregisterClass(objectClass)
}

/// The classes that aren't a C program's, as C programs are handed them: they have no methods to give.
private let engineClasses = Mutex<[Q3ObjectType: CObjectClass]>([:])

/// The class of the type, or NULL for a type no class has. One of QuickDraw 3D's own classes gives no methods.
@c @implementation
public func Q3XObjectHierarchy_FindClassByType(_ type: TQ3ObjectType) -> TQ3XObjectClass? {
    Q3ErrorManager.bottleneck()
    let type = Q3ObjectType(type)
    if let registered = cClasses.withLock({ $0[type] }) { return registered.handle }
    guard let info = Q3ObjectHierarchy.classInfo(of: type) else { return nil }
    let found: CObjectClass = engineClasses.withLock { classes in
        if let made = classes[type] { return made }
        let made = CObjectClass(type: type, name: info.name, metaHandler: { _ in nil })
        classes[type] = made
        return made
    }
    return found.handle
}

/// A new object of the class, with `parameters` given to its new method.
@c @implementation
public func Q3XObjectHierarchy_NewObject(_ objectClass: TQ3XObjectClass, _ parameters: UnsafeMutableRawPointer!) -> TQ3Object? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3Object? in
        guard let cClass = CObjectClass.from(objectClass) as? CClass else { throw .invalidObjectClass }
        return handle(try newInstance(cClass, parameters))
    }
}

/// The version a class's metahandler answers, or 0 for one that answers none, as QuickDraw 3D's own classes do.
@c @implementation
public func Q3XObjectHierarchy_GetClassVersion(_ objectClassType: TQ3ObjectType,
                                               _ version: UnsafeMutablePointer<TQ3XObjectClassVersion>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let type = Q3ObjectType(objectClassType)
        guard Q3ObjectHierarchy.isRegistered(type) else { throw .invalidObjectType }
        let registered = cClasses.withLock { $0[type] }
        version.pointee = TQ3XObjectClassVersion(truncatingIfNeeded: registered?.value(kQ3XMethodTypeObjectClassVersion) ?? 0)
    }
}

// MARK: - Classes and their objects

@c @implementation
public func Q3XObjectClass_GetLeafType(_ objectClass: TQ3XObjectClass) -> TQ3ObjectType {
    Q3ErrorManager.bottleneck()
    return CObjectClass.from(objectClass).type.rawValue
}

/// The private data the class keeps in the object, which must be of the class or one derived from it.
@c @implementation
public func Q3XObjectClass_GetPrivate(_ objectClass: TQ3XObjectClass, _ targetObject: TQ3Object) -> UnsafeMutableRawPointer? {
    attempt(failing: nil) { () throws(Q3Error) -> UnsafeMutableRawPointer? in
        let type = CObjectClass.from(objectClass).type
        guard let instance = object(targetObject) as? any CInstance, instance.isType(type) else { throw .invalidObjectClass }
        return instance.privateData[type]
    }
}

/// The C class of an object made by one, or NULL for one of QuickDraw 3D's own classes.
@c @implementation
public func Q3XObject_GetClass(_ object: TQ3Object) -> TQ3XObjectClass? {
    Q3ErrorManager.bottleneck()
    return (SceneQuickDraw3DABI.object(object) as? any CInstance)?.cClass.handle
}
