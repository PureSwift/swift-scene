// QD3DIO.h: what a C program's read and write methods read and write with.
//
// The engine reads and writes a file's objects whole, so a C class's methods run while it does: a read method
// while `Q3File_ReadObject` and its kin read the object, and a class's traverse and write methods while the
// objects of a writing loop are written, when the loop ends or the file closes. The methods are given the file being
// read or written, and `Q3Uns32_Read` and its kin read from, or write to, the data of the object at hand. A file
// object made for the call stands in when the engine reads or writes on its own.

import CQuickDraw3D
import SceneQuickDraw3D

/// What the C methods running now are working on, kept as addresses, which a task-local value can hold.
enum CurrentIO {
    /// The file the methods are given.
    @TaskLocal static var fileAddress: UInt?
    /// The data of the object a read method is reading: a `Q3MetafileReader`.
    @TaskLocal static var readerAddress: UInt?
    /// The data of the object a write method is writing: a `Q3MetafileWriter`.
    @TaskLocal static var writerAddress: UInt?
    /// What a traverse method submits.
    @TaskLocal static var submission: Submission?

    static var file: OpaquePointer? { fileAddress.flatMap { OpaquePointer(bitPattern: $0) } }
    static var reader: UnsafeMutableRawPointer? { readerAddress.flatMap { UnsafeMutableRawPointer(bitPattern: $0) } }
    static var writer: UnsafeMutableRawPointer? { writerAddress.flatMap { UnsafeMutableRawPointer(bitPattern: $0) } }
}

/// What a traverse method submits for its object: the data its write method is given, and objects inside it.
final class Submission: @unchecked Sendable {
    var data: UnsafeMutableRawPointer?
    var delete: TQ3XDataDeleteMethod?
    var subObjects: [(objectClass: CObjectClass, data: UnsafeMutableRawPointer, delete: TQ3XDataDeleteMethod?)] = []
}

/// A body's result or its error, carried out of a closure that can't throw.
private func capture<T>(_ body: () throws(Q3Error) -> T) -> Result<T, Q3Error> {
    do {
        return .success(try body())
    } catch {
        return .failure(error)
    }
}

/// Runs `body` with `file` as the file C methods are given.
func withCurrentFile<T>(_ file: OpaquePointer, _ body: () throws(Q3Error) -> T) throws(Q3Error) -> T {
    try CurrentIO.$fileAddress.withValue(UInt(bitPattern: file)) { capture(body) }.get()
}

/// The file C methods are given: the one being read or written, or one made for the call.
func withFileHandle<T>(_ body: (OpaquePointer) -> T) -> T {
    if let file = CurrentIO.file { return body(file) }
    let file = Q3File()
    let fileHandle = handle(file)
    defer { release(fileHandle) }
    return CurrentIO.$fileAddress.withValue(UInt(bitPattern: fileHandle)) { body(fileHandle) }
}

/// Runs a C read method on the object's data.
func withReader<T>(_ reader: inout Q3MetafileReader, _ body: () -> T) -> T {
    withUnsafeMutablePointer(to: &reader) { pointer in
        CurrentIO.$readerAddress.withValue(UInt(bitPattern: pointer)) { CurrentIO.$writerAddress.withValue(nil) { body() } }
    }
}

/// Runs a C write method on the object's data.
func withWriter<T>(_ writer: inout Q3MetafileWriter, _ body: () -> T) -> T {
    withUnsafeMutablePointer(to: &writer) { pointer in
        CurrentIO.$writerAddress.withValue(UInt(bitPattern: pointer)) { CurrentIO.$readerAddress.withValue(nil) { body() } }
    }
}

/// The data a read method is reading from the file: `kQ3ErrorFileModeRestriction` outside one.
private func reading<T>(_ file: TQ3FileObject, _ body: (inout Q3MetafileReader) throws(Q3Error) -> T) throws(Q3Error) -> T {
    guard let reader = CurrentIO.reader, CurrentIO.file == file else { throw .fileModeRestriction }
    return try body(&reader.assumingMemoryBound(to: Q3MetafileReader.self).pointee)
}

/// The data a write method is writing to the file: `kQ3ErrorFileModeRestriction` outside one.
private func writing(_ file: TQ3FileObject, _ body: (inout Q3MetafileWriter) throws(Q3Error) -> Void) throws(Q3Error) {
    guard let writer = CurrentIO.writer, CurrentIO.file == file else { throw .fileModeRestriction }
    try body(&writer.assumingMemoryBound(to: Q3MetafileWriter.self).pointee)
}

/// Inside a read method: the object's data, for `Q3File_ReadObject` and its kin to read the objects inside it.
func currentReader(for file: TQ3FileObject) -> UnsafeMutablePointer<Q3MetafileReader>? {
    guard let reader = CurrentIO.reader, CurrentIO.file == file else { return nil }
    return reader.assumingMemoryBound(to: Q3MetafileReader.self)
}

/// Writes an object's data through its class's traverse and write methods: the traverse method submits the data
/// the write method is given, and any objects inside it; without one, the write method is given `data`. A class
/// whose traverse method submits no data needs no write method: its object is written empty.
func writeThroughMethods(_ objectClass: CObjectClass, object: OpaquePointer, data: UnsafeMutableRawPointer,
                         to writer: inout Q3MetafileWriter) throws(Q3Error) {
    let write = objectClass.method(kQ3XMethodTypeObjectWrite, as: TQ3XObjectWriteMethod.self)
    let traverse = objectClass.method(kQ3XMethodTypeObjectTraverse, as: TQ3XObjectTraverseMethod.self)
    guard write != nil || traverse != nil else { throw .invalidObjectClass }
    let submission = Submission()
    if let traverse {
        let view = Q3View()
        let viewHandle = handle(view)
        defer { release(viewHandle) }
        let status = CurrentIO.$submission.withValue(submission) { traverse(object, data, viewHandle) }
        guard status == kQ3Success else { throw .writingLoopFailed }
    } else {
        submission.data = data
    }
    defer {
        if let delete = submission.delete, let submitted = submission.data { delete(submitted) }
        for sub in submission.subObjects { sub.delete?(sub.data) }
    }
    if let submitted = submission.data {
        guard let write else { throw .invalidObjectClass }
        let status = withFileHandle { file in withWriter(&writer) { write(submitted, file) } }
        guard status == kQ3Success else { throw .writingLoopFailed }
    }
    for sub in submission.subObjects {
        guard let subWrite = sub.objectClass.method(kQ3XMethodTypeObjectWrite, as: TQ3XObjectWriteMethod.self) else {
            throw .invalidObjectClass
        }
        try writer.subObject(sub.objectClass.type) { (inner: inout Q3MetafileWriter) throws(Q3Error) in
            let status = withFileHandle { file in withWriter(&inner) { subWrite(sub.data, file) } }
            guard status == kQ3Success else { throw .writingLoopFailed }
        }
    }
}

// MARK: - Submitting from a traverse method

/// Gives the write method the data, with a method that frees it once it's written.
@c @implementation
public func Q3XView_SubmitWriteData(_ view: TQ3ViewObject, _ size: TQ3Size, _ data: UnsafeMutableRawPointer?,
                                    _ deleteData: TQ3XDataDeleteMethod?) -> TQ3Status {
    attempt { () throws(Q3Error) in
        guard let submission = CurrentIO.submission else { throw .viewNotStarted }
        submission.data = data
        submission.delete = deleteData
    }
}

/// QuickDraw 3D 1.5's name for `Q3XView_SubmitWriteData`, with the delete method untyped.
@c @implementation
public func Q3View_SubmitWriteData(_ view: TQ3ViewObject, _ size: TQ3Size, _ data: UnsafeMutableRawPointer?,
                                   _ deleteData: UnsafeMutableRawPointer?) -> TQ3Status {
    Q3XView_SubmitWriteData(view, size, data, deleteData.map { unsafeBitCast($0, to: TQ3XDataDeleteMethod.self) })
}

/// Writes an object of the class inside the one being written, with the data its write method is given.
@c @implementation
public func Q3XView_SubmitSubObjectData(_ view: TQ3ViewObject, _ objectClass: TQ3XObjectClass, _ size: TQ3Uns32,
                                        _ data: UnsafeMutableRawPointer, _ deleteData: TQ3XDataDeleteMethod?) -> TQ3Status {
    attempt { () throws(Q3Error) in
        guard let submission = CurrentIO.submission else { throw .viewNotStarted }
        submission.subObjects.append((CObjectClass.from(objectClass), data, deleteData))
    }
}

// MARK: - Inside an object's data

/// Whether a read method has read all of its object's data.
@c @implementation
public func Q3File_IsEndOfData(_ theFile: TQ3FileObject) -> TQ3Boolean {
    attempt(failing: kQ3True) { () throws(Q3Error) -> TQ3Boolean in
        TQ3Boolean(try reading(theFile) { (reader: inout Q3MetafileReader) throws(Q3Error) -> Bool in reader.isAtEnd })
    }
}

/// Whether a read method has read every object inside its object; outside one, whether the file is read to its
/// end.
@c @implementation
public func Q3File_IsEndOfContainer(_ theFile: TQ3FileObject, _ rootObject: TQ3Object?) -> TQ3Boolean {
    attempt(failing: kQ3True) { () throws(Q3Error) -> TQ3Boolean in
        if let reader = currentReader(for: theFile) { return TQ3Boolean(reader.pointee.isAtEndOfSubObjects) }
        return TQ3Boolean(try object(theFile, as: Q3File.self).isEndOfFile)
    }
}

/// A size rounded up to the four bytes binary files align data to.
@c @implementation
public func Q3Size_Pad(_ size: TQ3Size) -> TQ3Size {
    Q3ErrorManager.bottleneck()
    return (size + 3) & ~3
}

/// The engine lays out a text file's lines itself, so a comment, which a binary file has no room for, is left out.
@c @implementation
public func Q3Comment_Write(_ comment: UnsafeMutablePointer<CChar>, _ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try writing(theFile) { _ in } }
}

/// The engine lays out a text file's lines itself.
@c @implementation
public func Q3NewLine_Write(_ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try writing(theFile) { _ in } }
}

/// Reads a string up to `kQ3StringMaximumLength` bytes and its length; NULL data reads only the length, and leaves
/// the string to be read again.
@c @implementation
public func Q3String_Read(_ data: UnsafeMutablePointer<CChar>?, _ length: UnsafeMutablePointer<TQ3Uns32>,
                          _ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in
        try reading(theFile) { (reader: inout Q3MetafileReader) throws(Q3Error) in
            var peek = reader
            let string = Array(try peek.string().utf8.prefix(Int(kQ3StringMaximumLength) - 1))
            length.pointee = TQ3Uns32(string.count)
            guard let data else { return }
            reader = peek
            for (index, byte) in string.enumerated() { data[index] = CChar(bitPattern: byte) }
            data[string.count] = 0
        }
    }
}

@c @implementation
public func Q3String_Write(_ data: UnsafePointer<CChar>, _ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try writing(theFile) { $0.string(String(cString: data)) } }
}

@c @implementation
public func Q3RawData_Read(_ data: UnsafeMutablePointer<UInt8>, _ size: TQ3Uns32, _ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let bytes = try reading(theFile) { (reader: inout Q3MetafileReader) throws(Q3Error) -> [UInt8] in try reader.bytes(Int(size)) }
        for (index, byte) in bytes.enumerated() { data[index] = byte }
    }
}

@c @implementation
public func Q3RawData_Write(_ data: UnsafePointer<UInt8>, _ size: TQ3Uns32, _ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try writing(theFile) { $0.bytes(Array(UnsafeBufferPointer(start: data, count: Int(size)))) } }
}

// MARK: - Numbers

@c @implementation
public func Q3Uns8_Read(_ data: UnsafeMutablePointer<TQ3Uns8>, _ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in data.pointee = try reading(theFile) { (r: inout Q3MetafileReader) throws(Q3Error) in try r.uint8() } }
}

@c @implementation
public func Q3Uns8_Write(_ data: TQ3Uns8, _ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try writing(theFile) { $0.uint8(data) } }
}

@c @implementation
public func Q3Int8_Read(_ data: UnsafeMutablePointer<TQ3Int8>, _ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in data.pointee = try reading(theFile) { (r: inout Q3MetafileReader) throws(Q3Error) in try r.int8() } }
}

@c @implementation
public func Q3Int8_Write(_ data: TQ3Int8, _ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try writing(theFile) { $0.int8(data) } }
}

@c @implementation
public func Q3Uns16_Read(_ data: UnsafeMutablePointer<TQ3Uns16>, _ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in data.pointee = try reading(theFile) { (r: inout Q3MetafileReader) throws(Q3Error) in try r.uint16() } }
}

@c @implementation
public func Q3Uns16_Write(_ data: TQ3Uns16, _ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try writing(theFile) { $0.uint16(data) } }
}

@c @implementation
public func Q3Int16_Read(_ data: UnsafeMutablePointer<TQ3Int16>, _ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in data.pointee = try reading(theFile) { (r: inout Q3MetafileReader) throws(Q3Error) in try r.int16() } }
}

@c @implementation
public func Q3Int16_Write(_ data: TQ3Int16, _ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try writing(theFile) { $0.int16(data) } }
}

@c @implementation
public func Q3Uns32_Read(_ data: UnsafeMutablePointer<TQ3Uns32>, _ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in data.pointee = try reading(theFile) { (r: inout Q3MetafileReader) throws(Q3Error) in try r.uint32() } }
}

@c @implementation
public func Q3Uns32_Write(_ data: TQ3Uns32, _ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try writing(theFile) { $0.uint32(data) } }
}

@c @implementation
public func Q3Int32_Read(_ data: UnsafeMutablePointer<TQ3Int32>, _ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in data.pointee = try reading(theFile) { (r: inout Q3MetafileReader) throws(Q3Error) in try r.int32() } }
}

@c @implementation
public func Q3Int32_Write(_ data: TQ3Int32, _ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try writing(theFile) { $0.int32(data) } }
}

/// A 64-bit number as two 32-bit words, the high one first, as 3DMF holds it.
@c @implementation
public func Q3Uns64_Read(_ data: UnsafeMutablePointer<TQ3Uns64>, _ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let value = try reading(theFile) { (r: inout Q3MetafileReader) throws(Q3Error) in try r.uint64() }
        // The fields by name: the header orders them hi, lo on big-endian machines, as Apple's did, so
        // the memberwise initializer's labels change order with the machine.
        var number = TQ3Uns64()
        number.hi = TQ3Uns32(truncatingIfNeeded: value >> 32)
        number.lo = TQ3Uns32(truncatingIfNeeded: value)
        data.pointee = number
    }
}

@c @implementation
public func Q3Uns64_Write(_ data: TQ3Uns64, _ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try writing(theFile) { $0.uint64(UInt64(data.hi) << 32 | UInt64(data.lo)) } }
}

@c @implementation
public func Q3Int64_Read(_ data: UnsafeMutablePointer<TQ3Int64>, _ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let value = try reading(theFile) { (r: inout Q3MetafileReader) throws(Q3Error) in try r.uint64() }
        var number = TQ3Int64()
        number.hi = TQ3Int32(truncatingIfNeeded: value >> 32)
        number.lo = TQ3Uns32(truncatingIfNeeded: value)
        data.pointee = number
    }
}

@c @implementation
public func Q3Int64_Write(_ data: TQ3Int64, _ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try writing(theFile) { $0.uint64(UInt64(UInt32(bitPattern: data.hi)) << 32 | UInt64(data.lo)) } }
}

@c @implementation
public func Q3Float32_Read(_ data: UnsafeMutablePointer<TQ3Float32>, _ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in data.pointee = try reading(theFile) { (r: inout Q3MetafileReader) throws(Q3Error) in try r.float32() } }
}

@c @implementation
public func Q3Float32_Write(_ data: TQ3Float32, _ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try writing(theFile) { $0.float32(data) } }
}

@c @implementation
public func Q3Float64_Read(_ data: UnsafeMutablePointer<TQ3Float64>, _ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in data.pointee = try reading(theFile) { (r: inout Q3MetafileReader) throws(Q3Error) in try r.float64() } }
}

@c @implementation
public func Q3Float64_Write(_ data: TQ3Float64, _ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try writing(theFile) { $0.float64(data) } }
}

// MARK: - Points, vectors and matrices, as runs of floats

private func readFloats(_ count: Int, _ theFile: TQ3FileObject, into data: UnsafeMutableRawPointer) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let values = try reading(theFile) { (r: inout Q3MetafileReader) throws(Q3Error) -> [Float] in
            var values: [Float] = []
            for _ in 0..<count { values.append(try r.float32()) }
            return values
        }
        for (index, value) in values.enumerated() { data.storeBytes(of: value, toByteOffset: index * 4, as: Float.self) }
    }
}

private func writeFloats(_ count: Int, _ theFile: TQ3FileObject, from data: UnsafeRawPointer) -> TQ3Status {
    attempt { () throws(Q3Error) in
        try writing(theFile) { writer in
            for index in 0..<count { writer.float32(data.load(fromByteOffset: index * 4, as: Float.self)) }
        }
    }
}

@c @implementation
public func Q3Point2D_Read(_ point2D: UnsafeMutablePointer<TQ3Point2D>, _ theFile: TQ3FileObject) -> TQ3Status {
    readFloats(2, theFile, into: point2D)
}

@c @implementation
public func Q3Point2D_Write(_ point2D: UnsafePointer<TQ3Point2D>, _ theFile: TQ3FileObject) -> TQ3Status {
    writeFloats(2, theFile, from: point2D)
}

@c @implementation
public func Q3Point3D_Read(_ point3D: UnsafeMutablePointer<TQ3Point3D>, _ theFile: TQ3FileObject) -> TQ3Status {
    readFloats(3, theFile, into: point3D)
}

@c @implementation
public func Q3Point3D_Write(_ point3D: UnsafePointer<TQ3Point3D>, _ theFile: TQ3FileObject) -> TQ3Status {
    writeFloats(3, theFile, from: point3D)
}

@c @implementation
public func Q3RationalPoint3D_Read(_ point3D: UnsafeMutablePointer<TQ3RationalPoint3D>, _ theFile: TQ3FileObject) -> TQ3Status {
    readFloats(3, theFile, into: point3D)
}

@c @implementation
public func Q3RationalPoint3D_Write(_ point3D: UnsafePointer<TQ3RationalPoint3D>, _ theFile: TQ3FileObject) -> TQ3Status {
    writeFloats(3, theFile, from: point3D)
}

@c @implementation
public func Q3RationalPoint4D_Read(_ point4D: UnsafeMutablePointer<TQ3RationalPoint4D>, _ theFile: TQ3FileObject) -> TQ3Status {
    readFloats(4, theFile, into: point4D)
}

@c @implementation
public func Q3RationalPoint4D_Write(_ point4D: UnsafePointer<TQ3RationalPoint4D>, _ theFile: TQ3FileObject) -> TQ3Status {
    writeFloats(4, theFile, from: point4D)
}

@c @implementation
public func Q3Vector2D_Read(_ vector2D: UnsafeMutablePointer<TQ3Vector2D>, _ theFile: TQ3FileObject) -> TQ3Status {
    readFloats(2, theFile, into: vector2D)
}

@c @implementation
public func Q3Vector2D_Write(_ vector2D: UnsafePointer<TQ3Vector2D>, _ theFile: TQ3FileObject) -> TQ3Status {
    writeFloats(2, theFile, from: vector2D)
}

@c @implementation
public func Q3Vector3D_Read(_ vector3D: UnsafeMutablePointer<TQ3Vector3D>, _ theFile: TQ3FileObject) -> TQ3Status {
    readFloats(3, theFile, into: vector3D)
}

@c @implementation
public func Q3Vector3D_Write(_ vector3D: UnsafePointer<TQ3Vector3D>, _ theFile: TQ3FileObject) -> TQ3Status {
    writeFloats(3, theFile, from: vector3D)
}

@c @implementation
public func Q3Matrix4x4_Read(_ matrix4x4: UnsafeMutablePointer<TQ3Matrix4x4>, _ theFile: TQ3FileObject) -> TQ3Status {
    readFloats(16, theFile, into: matrix4x4)
}

@c @implementation
public func Q3Matrix4x4_Write(_ matrix4x4: UnsafePointer<TQ3Matrix4x4>, _ theFile: TQ3FileObject) -> TQ3Status {
    writeFloats(16, theFile, from: matrix4x4)
}

@c @implementation
public func Q3Tangent2D_Read(_ tangent2D: UnsafeMutablePointer<TQ3Tangent2D>, _ theFile: TQ3FileObject) -> TQ3Status {
    readFloats(6, theFile, into: tangent2D)
}

@c @implementation
public func Q3Tangent2D_Write(_ tangent2D: UnsafePointer<TQ3Tangent2D>, _ theFile: TQ3FileObject) -> TQ3Status {
    writeFloats(6, theFile, from: tangent2D)
}

@c @implementation
public func Q3Tangent3D_Read(_ tangent3D: UnsafeMutablePointer<TQ3Tangent3D>, _ theFile: TQ3FileObject) -> TQ3Status {
    readFloats(9, theFile, into: tangent3D)
}

@c @implementation
public func Q3Tangent3D_Write(_ tangent3D: UnsafePointer<TQ3Tangent3D>, _ theFile: TQ3FileObject) -> TQ3Status {
    writeFloats(9, theFile, from: tangent3D)
}
