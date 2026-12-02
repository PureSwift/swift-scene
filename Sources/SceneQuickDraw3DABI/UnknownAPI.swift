// QD3DIO.h's unknown objects: what reading a file makes of an object it has no class for, kept to be written back.
//
// `GetData` and `GetTypeString` allocate the strings and bytes they hand out, which the caller frees with the
// matching `Empty` function.

import CQuickDraw3D
import SceneQuickDraw3D

/// A NUL-terminated copy of the string, which the caller frees with an `Empty` function.
func cString(_ string: String) -> UnsafeMutablePointer<CChar> {
    allocate(Array(string.utf8CString))
}

/// Frees the string `cString` allocated that a pointer points to, and stores NULL in its place, whatever the header
/// says it may hold.
func emptyCString(_ raw: UnsafeMutableRawPointer) {
    raw.load(as: UnsafeMutablePointer<CChar>?.self)?.deallocate()
    raw.storeBytes(of: nil, as: UnsafeMutablePointer<CChar>?.self)
}

private func unknown<T: Q3Unknown>(_ handle: TQ3UnknownObject, as type: T.Type) throws(Q3Error) -> T {
    try object(handle, as: type)
}

/// `kQ3UnknownTypeText` or `kQ3UnknownTypeBinary`.
@c @implementation
public func Q3Unknown_GetType(_ unknownObject: TQ3UnknownObject) -> TQ3ObjectType {
    subtype(of: unknownObject, below: .unknown)
}

/// The application's own flag, false when the object is read.
@c @implementation
public func Q3Unknown_GetDirtyState(_ unknownObject: TQ3UnknownObject, _ isDirty: UnsafeMutablePointer<TQ3Boolean>) -> TQ3Status {
    attempt { () throws(Q3Error) in isDirty.pointee = TQ3Boolean(try unknown(unknownObject, as: Q3Unknown.self).isDirty) }
}

@c @implementation
public func Q3Unknown_SetDirtyState(_ unknownObject: TQ3UnknownObject, _ isDirty: TQ3Boolean) -> TQ3Status {
    attempt { () throws(Q3Error) in try unknown(unknownObject, as: Q3Unknown.self).isDirty = isDirty.isTrue }
}

/// The object's class name and its values, as the text file has them.
@c @implementation
public func Q3UnknownText_GetData(_ unknownObject: TQ3UnknownObject, _ unknownTextData: UnsafeMutablePointer<TQ3UnknownTextData>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let text = try unknown(unknownObject, as: Q3UnknownText.self)
        unknownTextData.pointee = TQ3UnknownTextData(objectName: cString(text.objectName), contents: cString(text.contents))
    }
}

@c @implementation
public func Q3UnknownText_EmptyData(_ unknownTextData: UnsafeMutablePointer<TQ3UnknownTextData>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let raw = UnsafeMutableRawPointer(unknownTextData)
        emptyCString(raw.advanced(by: MemoryLayout<TQ3UnknownTextData>.offset(of: \.objectName)!))
        emptyCString(raw.advanced(by: MemoryLayout<TQ3UnknownTextData>.offset(of: \.contents)!))
    }
}

/// The object's type, byte order and data, as the binary file has them; a custom class's type is its name's, which
/// `Q3UnknownBinary_GetTypeString` gives.
@c @implementation
public func Q3UnknownBinary_GetData(_ unknownObject: TQ3UnknownObject, _ unknownBinaryData: UnsafeMutablePointer<TQ3UnknownBinaryData>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let binary = try unknown(unknownObject, as: Q3UnknownBinary.self)
        let contents = allocateIfAny(binary.contents.map { CChar(bitPattern: $0) })
        unknownBinaryData.pointee = TQ3UnknownBinaryData(objectType: binary.objectType.rawValue, size: TQ3Size(binary.contents.count),
                                                         byteOrder: TQ3Endian(rawValue: binary.byteOrder.rawValue),
                                                         contents: contents)
    }
}

@c @implementation
public func Q3UnknownBinary_EmptyData(_ unknownBinaryData: UnsafeMutablePointer<TQ3UnknownBinaryData>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        unknownBinaryData.pointee.contents?.deallocate()
        zero(unknownBinaryData)
    }
}

/// The custom class's name, which the caller frees with `Q3UnknownBinary_EmptyTypeString`, or NULL for an object
/// of a type code.
@c @implementation
public func Q3UnknownBinary_GetTypeString(_ unknownObject: TQ3UnknownObject, _ typeString: UnsafeMutablePointer<UnsafeMutablePointer<CChar>>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let name = try unknown(unknownObject, as: Q3UnknownBinary.self).typeString
        UnsafeMutableRawPointer(typeString).storeBytes(of: name.map(cString), as: UnsafeMutablePointer<CChar>?.self)
    }
}

@c @implementation
public func Q3UnknownBinary_EmptyTypeString(_ typeString: UnsafeMutablePointer<UnsafeMutablePointer<CChar>>) -> TQ3Status {
    attempt { () throws(Q3Error) in emptyCString(UnsafeMutableRawPointer(typeString)) }
}
