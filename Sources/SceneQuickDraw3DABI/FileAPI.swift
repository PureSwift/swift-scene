// QD3DIO.h's file objects: opening a storage as a 3DMF file and reading its objects, or writing them.

import CQuickDraw3D
import SceneQuickDraw3D
import Synchronization

private func file(_ handle: TQ3FileObject) throws(Q3Error) -> Q3File {
    try object(handle, as: Q3File.self)
}

@c @implementation
public func Q3File_New() -> TQ3FileObject? {
    Q3ErrorManager.bottleneck()
    return handle(Q3File())
}

/// The file's storage, with a reference for the caller, or nil when it has none.
@c @implementation
public func Q3File_GetStorage(_ theFile: TQ3FileObject, _ storage: UnsafeMutablePointer<TQ3StorageObject?>) -> TQ3Status {
    attempt { () throws(Q3Error) in storage.pointee = try file(theFile).storage.map(reference) }
}

@c @implementation
public func Q3File_SetStorage(_ theFile: TQ3FileObject, _ storage: TQ3StorageObject?) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let storage = try storage.map { (handle) throws(Q3Error) in try object(handle, as: Q3Storage.self) }
        try file(theFile).setStorage(storage)
    }
}

@c @implementation
public func Q3File_OpenRead(_ theFile: TQ3FileObject, _ mode: UnsafeMutablePointer<TQ3FileMode>?) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let opened = try file(theFile).openRead()
        mode?.pointee = opened.rawValue
    }
}

@c @implementation
public func Q3File_OpenWrite(_ theFile: TQ3FileObject, _ mode: TQ3FileMode) -> TQ3Status {
    attempt { () throws(Q3Error) in try file(theFile).openWrite(Q3FileMode(rawValue: mode)) }
}

@c @implementation
public func Q3File_IsOpen(_ theFile: TQ3FileObject, _ isOpen: UnsafeMutablePointer<TQ3Boolean>) -> TQ3Status {
    attempt { () throws(Q3Error) in isOpen.pointee = TQ3Boolean(try file(theFile).isOpen) }
}

@c @implementation
public func Q3File_GetMode(_ theFile: TQ3FileObject, _ mode: UnsafeMutablePointer<TQ3FileMode>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let file = try file(theFile)
        guard file.isOpen else { throw .fileNotOpen }
        mode.pointee = file.mode.rawValue
    }
}

@c @implementation
public func Q3File_GetVersion(_ theFile: TQ3FileObject, _ version: UnsafeMutablePointer<TQ3FileVersion>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        guard let fileVersion = try file(theFile).version else { throw .fileNotOpen }
        version.pointee = fileVersion
    }
}

@c @implementation
public func Q3File_Close(_ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try withCurrentFile(theFile) { () throws(Q3Error) in try file(theFile).close() } }
}

@c @implementation
public func Q3File_Cancel(_ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try file(theFile).cancel() }
}

// MARK: - Reading

/// Inside a C class's read method, this and the functions after it read the objects inside the one being read.
@c @implementation
public func Q3File_GetNextObjectType(_ theFile: TQ3FileObject) -> TQ3ObjectType {
    attempt(failing: kQ3ObjectTypeInvalid) { () throws(Q3Error) -> TQ3ObjectType in
        if let reader = currentReader(for: theFile) { return reader.pointee.nextSubObjectType.rawValue }
        return try withCurrentFile(theFile) { () throws(Q3Error) in try file(theFile).nextObjectType().rawValue }
    }
}

@c @implementation
public func Q3File_IsNextObjectOfType(_ theFile: TQ3FileObject, _ ofType: TQ3ObjectType) -> TQ3Boolean {
    attempt(failing: kQ3False) { () throws(Q3Error) -> TQ3Boolean in
        if let reader = currentReader(for: theFile) {
            let next = reader.pointee.nextSubObjectType
            return TQ3Boolean(next != .invalid && Q3ObjectHierarchy.hierarchy(of: next).contains(Q3ObjectType(ofType)))
        }
        return try withCurrentFile(theFile) { () throws(Q3Error) in
            TQ3Boolean(try file(theFile).isNextObject(ofType: Q3ObjectType(ofType)))
        }
    }
}

/// The next object, with a reference for the caller, or nil at the end of the file. The file's idle method runs
/// first.
@c @implementation
public func Q3File_ReadObject(_ theFile: TQ3FileObject) -> TQ3Object? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3Object? in
        if let reader = currentReader(for: theFile) { return try reader.pointee.readSubObject().map(handle) }
        let target = try file(theFile)
        try runIdleMethod(of: target, theFile)
        return try withCurrentFile(theFile) { () throws(Q3Error) in try target.readObject().map(handle) }
    }
}

@c @implementation
public func Q3File_SkipObject(_ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in
        if let reader = currentReader(for: theFile) { return try reader.pointee.skipSubObject() }
        try file(theFile).skipObject()
    }
}

// MARK: - Idle methods and external references

/// What a program keeps with a file: its idle method, and the objects it marked as external references, which the
/// file holds references to.
private final class FileExtras: @unchecked Sendable {
    weak var file: Q3File?
    var idle: (method: TQ3FileIdleMethod, data: UnsafeRawPointer?)?
    var externalReferences: [Q3SharedObject] = []

    init(_ file: Q3File) { self.file = file }

    deinit { for object in externalReferences { object.dispose() } }
}

private let fileExtras = Mutex<[ObjectIdentifier: FileExtras]>([:])

private func extras(of file: Q3File) -> FileExtras {
    fileExtras.withLock { all in
        all = all.filter { $0.value.file != nil }
        if let existing = all[ObjectIdentifier(file)], existing.file === file { return existing }
        let made = FileExtras(file)
        all[ObjectIdentifier(file)] = made
        return made
    }
}

/// Runs the file's idle method, as reading does; a failure cancels the read.
private func runIdleMethod(of file: Q3File, _ handle: TQ3FileObject) throws(Q3Error) {
    guard let idle = extras(of: file).idle else { return }
    let data = idle.data ?? UnsafeRawPointer(handle)
    guard idle.method(handle, data) == kQ3Success else { throw .noRecovery }
}

/// Sets the method run as the file is read, given `idleData`.
@c @implementation
public func Q3File_SetIdleMethod(_ theFile: TQ3FileObject, _ idle: TQ3FileIdleMethod, _ idleData: UnsafeRawPointer?) -> TQ3Status {
    attempt { () throws(Q3Error) in extras(of: try file(theFile)).idle = (idle, idleData) }
}

/// Marks an object as one the file refers to rather than holds. The engine writes it into the file all the same;
/// the file keeps it for `Q3File_GetExternalReferences`.
@c @implementation
public func Q3File_MarkAsExternalReference(_ theFile: TQ3FileObject, _ sharedObject: TQ3SharedObject) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let marked = try object(sharedObject, as: Q3SharedObject.self)
        let fileExtras = extras(of: try file(theFile))
        guard !fileExtras.externalReferences.contains(where: { $0 === marked }) else { return }
        fileExtras.externalReferences.append(marked.addReference())
    }
}

/// A group of the objects marked as external references, or NULL when there are none.
@c @implementation
public func Q3File_GetExternalReferences(_ theFile: TQ3FileObject) -> TQ3GroupObject? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3GroupObject? in
        let references = extras(of: try file(theFile)).externalReferences
        guard !references.isEmpty else { return nil }
        let group = Q3Group()
        for object in references { _ = try group.add(object) }
        return handle(group)
    }
}

@c @implementation
public func Q3File_IsEndOfFile(_ theFile: TQ3FileObject) -> TQ3Boolean {
    attempt(failing: kQ3True) { () throws(Q3Error) -> TQ3Boolean in TQ3Boolean(try file(theFile).isEndOfFile) }
}

@c @implementation
public func Q3File_SetReadInGroup(_ theFile: TQ3FileObject, _ readGroupState: TQ3FileReadGroupState) -> TQ3Status {
    attempt { () throws(Q3Error) in
        try file(theFile).readGroupState = Q3FileReadGroupState(rawValue: readGroupState)
    }
}

@c @implementation
public func Q3File_GetReadInGroup(_ theFile: TQ3FileObject,
                                  _ readGroupState: UnsafeMutablePointer<TQ3FileReadGroupState>) -> TQ3Status {
    attempt { () throws(Q3Error) in readGroupState.pointee = try file(theFile).readGroupState.rawValue }
}

// MARK: - Writing loops

@c @implementation
public func Q3View_StartWriting(_ view: TQ3ViewObject, _ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try object(view, as: Q3View.self).startWriting(try file(theFile)) }
}

@c @implementation
public func Q3View_EndWriting(_ view: TQ3ViewObject) -> TQ3ViewStatus {
    attempt(failing: kQ3ViewStatusError) { () throws(Q3Error) -> TQ3ViewStatus in
        // The C classes' write methods run as the objects are written, given a file made for the call.
        TQ3ViewStatus(rawValue: try object(view, as: Q3View.self).endWriting().rawValue)
    }
}
