/// Any value USD can hold, as a `VtValue` does: empty, or one value of a USD type.
///
/// `typeName` is the C++ type OpenUSD keeps the value as (`float`, `GfVec3f`, `TfToken`), as Apple's USDKit reports
/// it. `Int` and `Int64` are both kept as `long long`, and `UInt` and `UInt64` as `unsigned long long`, so a value of
/// one reads as the other; nothing else converts.
public struct USDValue: Equatable {
    /// The value as its OpenUSD type keeps it.
    public struct _Stored: Hashable, @unchecked Sendable {
        /// The C++ type name.
        var typeName: String
        var value: AnyHashable
        /// The element count of an array value.
        var count: Int?
    }

    internal var stored: _Stored?

    /// An empty value.
    public init() {}

    public init<T: USDValueProtocol>(_ value: T) { stored = T._store(value) }

    internal init(stored: _Stored?) { self.stored = stored }

    /// The value as a `T`, or nil if it holds another type.
    public func value<T: USDValueProtocol>(as type: T.Type = T.self) -> T? { stored.flatMap(T._load) }

    /// The value as a `T`, which it must hold.
    public func unsafeValue<T: USDValueProtocol>(assumingType type: T.Type = T.self) -> T {
        guard let value = value(as: T.self) else { preconditionFailure("USDValue holds \(typeName), not \(T.self)") }
        return value
    }

    public func isHolding<T: USDValueProtocol>(_ type: T.Type) -> Bool { value(as: T.self) != nil }

    /// The C++ type OpenUSD keeps the value as; `void` when empty.
    public var typeName: String { stored?.typeName ?? "void" }

    public var isArray: Bool { stored?.count != nil }

    /// The element count of an array; nil for any other value.
    public var arrayCount: Int? { stored?.count }

    public var isEmpty: Bool { stored == nil }

    public static func == (lhs: USDValue, rhs: USDValue) -> Bool { lhs.stored == rhs.stored }
}

/// A type a `USDValue` can hold.
public protocol USDValueProtocol {
    /// The C++ type OpenUSD keeps values of this type as.
    static var _cppTypeName: String { get }
    /// The value as its OpenUSD type keeps it.
    static func _store(_ value: Self) -> USDValue._Stored
    /// The value back from its kept form, or nil when it holds another type.
    static func _load(_ stored: USDValue._Stored) -> Self?
}

/// A type kept as itself, under one C++ type name.
public protocol _USDKeptAsItself: USDValueProtocol, Hashable {}

extension _USDKeptAsItself {
    public static func _store(_ value: Self) -> USDValue._Stored { USDValue._Stored(typeName: _cppTypeName, value: value) }
    public static func _load(_ stored: USDValue._Stored) -> Self? {
        guard stored.typeName == _cppTypeName, stored.count == nil else { return nil }
        return stored.value.base as? Self
    }
}

extension Bool: _USDKeptAsItself { public static var _cppTypeName: String { "bool" } }
extension Int32: _USDKeptAsItself { public static var _cppTypeName: String { "int" } }
extension UInt32: _USDKeptAsItself { public static var _cppTypeName: String { "unsigned int" } }
extension Int64: _USDKeptAsItself { public static var _cppTypeName: String { "long long" } }
extension UInt64: _USDKeptAsItself { public static var _cppTypeName: String { "unsigned long long" } }
extension Int8: _USDKeptAsItself { public static var _cppTypeName: String { "char" } }
extension UInt8: _USDKeptAsItself { public static var _cppTypeName: String { "unsigned char" } }
extension Float16: _USDKeptAsItself { public static var _cppTypeName: String { "pxr_half::half" } }
extension Float: _USDKeptAsItself { public static var _cppTypeName: String { "float" } }
extension Double: _USDKeptAsItself { public static var _cppTypeName: String { "double" } }
extension String: _USDKeptAsItself { public static var _cppTypeName: String { "string" } }
extension USDToken: _USDKeptAsItself { public static var _cppTypeName: String { "TfToken" } }

/// `Int` is kept as `Int64` (`long long`), so each reads as the other.
extension Int: USDValueProtocol {
    public static var _cppTypeName: String { Int64._cppTypeName }
    public static func _store(_ value: Int) -> USDValue._Stored { Int64._store(Int64(value)) }
    public static func _load(_ stored: USDValue._Stored) -> Int? { Int64._load(stored).flatMap { Int(exactly: $0) } }
}

/// `UInt` is kept as `UInt64` (`unsigned long long`), so each reads as the other.
extension UInt: USDValueProtocol {
    public static var _cppTypeName: String { UInt64._cppTypeName }
    public static func _store(_ value: UInt) -> USDValue._Stored { UInt64._store(UInt64(value)) }
    public static func _load(_ stored: USDValue._Stored) -> UInt? { UInt64._load(stored).flatMap { UInt(exactly: $0) } }
}

extension USDValue.Vec2d: _USDKeptAsItself { public static var _cppTypeName: String { "GfVec2d" } }
extension USDValue.Vec2f: _USDKeptAsItself { public static var _cppTypeName: String { "GfVec2f" } }
extension USDValue.Vec2h: _USDKeptAsItself { public static var _cppTypeName: String { "GfVec2h" } }
extension USDValue.Vec2i: _USDKeptAsItself { public static var _cppTypeName: String { "GfVec2i" } }
extension USDValue.Vec3d: _USDKeptAsItself { public static var _cppTypeName: String { "GfVec3d" } }
extension USDValue.Vec3f: _USDKeptAsItself { public static var _cppTypeName: String { "GfVec3f" } }
extension USDValue.Vec3h: _USDKeptAsItself { public static var _cppTypeName: String { "GfVec3h" } }
extension USDValue.Vec3i: _USDKeptAsItself { public static var _cppTypeName: String { "GfVec3i" } }
extension USDValue.Vec4d: _USDKeptAsItself { public static var _cppTypeName: String { "GfVec4d" } }
extension USDValue.Vec4f: _USDKeptAsItself { public static var _cppTypeName: String { "GfVec4f" } }
extension USDValue.Vec4h: _USDKeptAsItself { public static var _cppTypeName: String { "GfVec4h" } }
extension USDValue.Vec4i: _USDKeptAsItself { public static var _cppTypeName: String { "GfVec4i" } }
extension USDValue.Quatd: _USDKeptAsItself { public static var _cppTypeName: String { "GfQuatd" } }
extension USDValue.Quatf: _USDKeptAsItself { public static var _cppTypeName: String { "GfQuatf" } }
extension USDValue.Quath: _USDKeptAsItself { public static var _cppTypeName: String { "GfQuath" } }
extension USDValue.Matrix2d: _USDKeptAsItself { public static var _cppTypeName: String { "GfMatrix2d" } }
extension USDValue.Matrix2f: _USDKeptAsItself { public static var _cppTypeName: String { "GfMatrix2f" } }
extension USDValue.Matrix3d: _USDKeptAsItself { public static var _cppTypeName: String { "GfMatrix3d" } }
extension USDValue.Matrix3f: _USDKeptAsItself { public static var _cppTypeName: String { "GfMatrix3f" } }
extension USDValue.Matrix4d: _USDKeptAsItself { public static var _cppTypeName: String { "GfMatrix4d" } }
extension USDValue.Matrix4f: _USDKeptAsItself { public static var _cppTypeName: String { "GfMatrix4f" } }

/// An array of USD values, as `VtArray` holds them.
public struct USDArray<Element: USDValueProtocol> {
    internal var elements: [Element]

    public init() { elements = [] }

    public init(_ s: some Sequence<Element>) { elements = Array(s) }

    public mutating func append(_ newElement: Element) { elements.append(newElement) }
}

extension USDArray: Sendable where Element: Sendable {}

extension USDArray: RandomAccessCollection {
    public var startIndex: Int { 0 }
    public var endIndex: Int { elements.count }
    public subscript(index: Int) -> Element { elements[index] }
    public func index(after i: Int) -> Int { i + 1 }
    public func index(before i: Int) -> Int { i - 1 }
}

extension USDArray: ExpressibleByArrayLiteral {
    public init(arrayLiteral: Element...) { elements = arrayLiteral }
}
