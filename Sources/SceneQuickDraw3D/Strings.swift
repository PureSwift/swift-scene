// QuickDraw 3D's string objects, as Apple's "String Objects" chapter describes them: shared objects holding text,
// of which a C string is the one kind. An info group holds them, and a 3DMF file has them as CString objects.

/// `kQ3SharedTypeString`: a string object.
public class Q3String: Q3SharedObject {

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .string] }
}

/// `kQ3StringTypeCString`: a string of characters, which C has without the NUL that ends them.
public final class Q3CString: Q3String {

    /// `Q3CString_GetString` and `Q3CString_SetString`.
    public var string: String { didSet { edited() } }

    /// `Q3CString_New`.
    public init(_ string: String) {
        self.string = string
    }

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .string, .cString] }

    override public func duplicate() throws(Q3Error) -> Q3Object { Q3CString(string) }
}
