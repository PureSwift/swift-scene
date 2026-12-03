// Custom elements and classes, following Apple's "Custom Elements and Attributes" and Quesa's custom element and
// class registration (E3Set.cpp, E3ClassTree.cpp) and its 3DMF primitive reading and writing (E3IOData.cpp).
// Copyright (c) 1999-2021, Quesa Developers. All rights reserved.
// Licensed under the BSD 3-Clause License; see LICENSE-Quesa.

import SceneFormats

/// A custom element: data of an application's own, attached to a set or a shape, as `Q3XElementClass_Register`
/// registers one. Register its type with `Q3ObjectHierarchy.register(element:)` before adding one to a set.
///
/// A set holds one element of each type. 3DMF carries it by its name, as a child of its set or shape, with the
/// data it writes.
public protocol Q3CustomElement: Sendable {

    /// The class name 3DMF carries it by, unique in the class tree, such as `"MyCompany:Tag"`.
    static var elementName: String { get }

    /// Writes its data: `kQ3XMethodTypeObjectWrite`.
    func write(to writer: inout Q3MetafileWriter) throws(Q3Error)

    /// Reads its data: `kQ3XMethodTypeObjectRead`.
    init(from reader: inout Q3MetafileReader) throws(Q3Error)

    /// Whether a metafile holds it: true unless an element says otherwise, as one with no way to write itself does.
    var isWritten: Bool { get }

    /// The copy a duplicated set holds: `kQ3XMethodTypeElementCopyDuplicate`. Itself unless an element says
    /// otherwise.
    func duplicate() -> Self
}

public extension Q3CustomElement {
    var isWritten: Bool { true }
    func duplicate() -> Self { self }
}

/// A custom attribute: a custom element that attribute sets pass down, as `Q3XAttributeClass_Register` registers
/// one. Register it with `Q3ObjectHierarchy.register(element:)`, which puts it below `Attribute`.
///
/// Inheriting a set, and submitting one to a view, passes on a copy of each attribute that inherits, as Quesa's
/// `Q3AttributeSet_Inherit` does; an attribute that doesn't inherit stays with its own set.
public protocol Q3CustomAttribute: Q3CustomElement {

    /// `kQ3XMethodTypeAttributeInherit`: whether it passes down. True unless a type says otherwise.
    static var inherits: Bool { get }

    /// `kQ3XMethodTypeAttributeCopyInherit`: the copy that passes down. Itself unless a type says otherwise.
    func inheritedCopy() -> Self

    /// Whether this attribute passes down: its type's `inherits`, unless it says otherwise.
    var passesDown: Bool { get }
}

public extension Q3CustomAttribute {
    static var inherits: Bool { true }
    func inheritedCopy() -> Self { self }
    var passesDown: Bool { Self.inherits }
}

/// A custom class read from and written to 3DMF by the name it's registered with.
///
/// Reading makes the object from its data; a shape's name and custom elements are read after it, and written
/// with it.
public protocol Q3MetafileCodable: Q3SharedObject {

    /// Writes its data: `kQ3XMethodTypeObjectWrite`.
    func write(to writer: inout Q3MetafileWriter) throws(Q3Error)

    /// Reads its data: `kQ3XMethodTypeObjectRead`.
    static func read(from reader: inout Q3MetafileReader) throws(Q3Error) -> Self
}

/// An object's data as a 3DMF file has it, read in order: `Q3Uns32_Read` and its kin.
public struct Q3MetafileReader {

    var base: MetafileDataReader

    /// The objects inside this one, read in order with `readSubObject()`.
    var subObjects: [MetafileObject] = []
    var subObjectIndex = 0

    init(base: MetafileDataReader, subObjects: [MetafileObject] = []) {
        self.base = base
        self.subObjects = subObjects
    }

    /// Whether all of the object's data has been read.
    public var isAtEnd: Bool { base.isAtEnd }

    private mutating func read<T>(_ body: (inout MetafileDataReader) throws(SceneFormatError) -> T) throws(Q3Error) -> T {
        do {
            return try body(&base)
        } catch {
            throw .invalidMetafilePrimitive
        }
    }

    /// `Q3Uns8_Read`.
    public mutating func uint8() throws(Q3Error) -> UInt8 { try read { r throws(SceneFormatError) in try r.uint8() } }
    /// `Q3Uns16_Read`.
    public mutating func uint16() throws(Q3Error) -> UInt16 { try read { r throws(SceneFormatError) in try r.uint16() } }
    /// `Q3Int8_Read`.
    public mutating func int8() throws(Q3Error) -> Int8 { Int8(bitPattern: try uint8()) }
    /// `Q3Int16_Read`.
    public mutating func int16() throws(Q3Error) -> Int16 { Int16(bitPattern: try uint16()) }
    /// `Q3Uns64_Read`.
    public mutating func uint64() throws(Q3Error) -> UInt64 { try read { r throws(SceneFormatError) in try r.uint64() } }
    /// `Q3Int64_Read`.
    public mutating func int64() throws(Q3Error) -> Int64 { Int64(bitPattern: try uint64()) }
    /// `Q3Float64_Read`.
    public mutating func float64() throws(Q3Error) -> Double { try read { r throws(SceneFormatError) in try r.float64() } }
    /// `Q3Uns32_Read`.
    public mutating func uint32() throws(Q3Error) -> UInt32 { try read { r throws(SceneFormatError) in try r.uint32() } }
    /// `Q3Int32_Read`.
    public mutating func int32() throws(Q3Error) -> Int32 { try read { r throws(SceneFormatError) in try r.int32() } }
    /// `Q3Float32_Read`.
    public mutating func float32() throws(Q3Error) -> Float { try read { r throws(SceneFormatError) in try r.float32() } }
    /// `Q3String_Read`.
    public mutating func string() throws(Q3Error) -> String { try read { r throws(SceneFormatError) in try r.string() } }
    /// `Q3RawData_Read`.
    public mutating func bytes(_ count: Int) throws(Q3Error) -> [UInt8] {
        try read { r throws(SceneFormatError) in try r.rawBytes(count) }
    }
}

/// An object's data as it's written to a 3DMF file, in order: `Q3Uns32_Write` and its kin. Binary files encode
/// the values in their byte order; text files write them as numbers and quoted strings.
public struct Q3MetafileWriter {

    var payload = Payload()

    /// The objects written inside this one, in order.
    var subObjects: [(type: MetafileObjectType, writer: Q3MetafileWriter)] = []

    public init() {}

    /// `Q3XView_SubmitSubObjectData`: an object of the type inside this one, with the data `write` writes. A custom
    /// class is carried by its name.
    public mutating func subObject(_ type: Q3ObjectType, _ write: (inout Q3MetafileWriter) throws(Q3Error) -> Void)
        throws(Q3Error) {
        var writer = Q3MetafileWriter()
        try write(&writer)
        let custom = Q3ObjectHierarchy.classInfo(of: type).flatMap { $0.isCustom ? $0.name : nil }
        subObjects.append((custom.map { .custom($0) } ?? MetafileObjectType(type), writer))
    }

    /// The object of the type holding what was written.
    func object(_ type: MetafileObjectType, _ encoding: Metafile3D.Encoding) -> MetafileObject {
        MetafileObject(type: type, data: payload.data(encoding),
                       children: subObjects.map { $0.writer.object($0.type, encoding) })
    }

    /// `Q3Uns8_Write`.
    public mutating func uint8(_ value: UInt8) { payload.values.append(.uint8(value)) }
    /// `Q3Uns16_Write`.
    public mutating func uint16(_ value: UInt16) { payload.values.append(.uint16(value)) }
    /// `Q3Uns32_Write`.
    public mutating func uint32(_ value: UInt32) { payload.uint32(value) }
    /// `Q3Int8_Write`.
    public mutating func int8(_ value: Int8) { uint8(UInt8(bitPattern: value)) }
    /// `Q3Int16_Write`.
    public mutating func int16(_ value: Int16) { uint16(UInt16(bitPattern: value)) }
    /// `Q3Uns64_Write`.
    public mutating func uint64(_ value: UInt64) { payload.values.append(.uint64(value)) }
    /// `Q3Int64_Write`.
    public mutating func int64(_ value: Int64) { uint64(UInt64(bitPattern: value)) }
    /// `Q3Float64_Write`.
    public mutating func float64(_ value: Double) { payload.values.append(.float64(value)) }
    /// `Q3Int32_Write`.
    public mutating func int32(_ value: Int32) { payload.int32(value) }
    /// `Q3Float32_Write`.
    public mutating func float32(_ value: Float) { payload.float(value) }
    /// `Q3String_Write`.
    public mutating func string(_ value: String) { payload.string(value) }
    /// `Q3RawData_Write`.
    public mutating func bytes(_ value: [UInt8]) { payload.raw(value) }
}
