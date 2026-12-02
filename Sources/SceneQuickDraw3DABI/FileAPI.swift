// QD3DIO.h's file objects: opening a storage as a 3DMF file and reading its objects, or writing them.

import CQuickDraw3D
import SceneQuickDraw3D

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
    attempt { () throws(Q3Error) in try file(theFile).close() }
}

@c @implementation
public func Q3File_Cancel(_ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try file(theFile).cancel() }
}

// MARK: - Reading

@c @implementation
public func Q3File_GetNextObjectType(_ theFile: TQ3FileObject) -> TQ3ObjectType {
    attempt(failing: kQ3ObjectTypeInvalid) { () throws(Q3Error) -> TQ3ObjectType in
        try file(theFile).nextObjectType().rawValue
    }
}

@c @implementation
public func Q3File_IsNextObjectOfType(_ theFile: TQ3FileObject, _ ofType: TQ3ObjectType) -> TQ3Boolean {
    attempt(failing: kQ3False) { () throws(Q3Error) -> TQ3Boolean in
        TQ3Boolean(try file(theFile).isNextObject(ofType: Q3ObjectType(ofType)))
    }
}

/// The next object, with a reference for the caller, or nil at the end of the file.
@c @implementation
public func Q3File_ReadObject(_ theFile: TQ3FileObject) -> TQ3Object? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3Object? in
        try file(theFile).readObject().map(handle)
    }
}

@c @implementation
public func Q3File_SkipObject(_ theFile: TQ3FileObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try file(theFile).skipObject() }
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
        TQ3ViewStatus(rawValue: try object(view, as: Q3View.self).endWriting().rawValue)
    }
}
