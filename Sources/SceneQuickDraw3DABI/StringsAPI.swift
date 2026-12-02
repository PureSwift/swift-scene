// QD3DString.h: string objects, which info groups hold.
//
// A C string object keeps a copy of the program's characters, read as UTF-8. `Q3CString_GetString` hands out a
// copy, which the caller frees with `Q3CString_EmptyData`.

import CQuickDraw3D
import SceneQuickDraw3D

private func cStringObject(_ handle: TQ3StringObject) throws(Q3Error) -> Q3CString {
    try object(handle, as: Q3CString.self)
}

/// `kQ3StringTypeCString`.
@c @implementation
public func Q3String_GetType(_ stringObj: TQ3StringObject) -> TQ3ObjectType {
    subtype(of: stringObj, below: .string)
}

@c @implementation
public func Q3CString_New(_ str: UnsafePointer<CChar>) -> TQ3StringObject? {
    attempt(failing: nil) { () throws(Q3Error) -> TQ3StringObject? in handle(Q3CString(String(cString: str))) }
}

/// The string's length in bytes, without the NUL that ends it.
@c @implementation
public func Q3CString_GetLength(_ stringObj: TQ3StringObject, _ length: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    attempt { () throws(Q3Error) in length.pointee = TQ3Uns32(try cStringObject(stringObj).string.utf8.count) }
}

@c @implementation
public func Q3CString_SetString(_ stringObj: TQ3StringObject, _ str: UnsafePointer<CChar>) -> TQ3Status {
    attempt { () throws(Q3Error) in try cStringObject(stringObj).string = String(cString: str) }
}

/// Writes a copy of the string, which the caller frees with `Q3CString_EmptyData`.
@c @implementation
public func Q3CString_GetString(_ stringObj: TQ3StringObject, _ str: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> TQ3Status {
    attempt { () throws(Q3Error) in str.pointee = cString(try cStringObject(stringObj).string) }
}

/// Frees a string `Q3CString_GetString` gave, and sets it to NULL.
@c @implementation
public func Q3CString_EmptyData(_ str: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> TQ3Status {
    attempt { () throws(Q3Error) in emptyCString(UnsafeMutableRawPointer(str)) }
}
