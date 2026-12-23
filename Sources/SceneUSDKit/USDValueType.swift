extension USDPrim.Attribute {
    /// The type of value an attribute holds, as an `SdfValueTypeName`: a USD type name such as `float3` or
    /// `color3f[]`, with its role. An unknown name is the invalid type, whose name is empty.
    public struct ValueType {
        /// The type's name; empty when invalid.
        internal let name: String

        internal init(name: String) {
            let scalar = name.hasSuffix("[]") ? String(name.dropLast(2)) : name
            // Group and opaque have no array type.
            if let known = Self.known[scalar], !name.hasSuffix("[]") || known.hasArray { self.name = name } else { self.name = "" }
        }

        /// The array type with this type's elements; invalid for types without one.
        public var array: ValueType { ValueType(name: name.isEmpty || isArray ? name : name + "[]") }
        /// The element type of an array type, or this type.
        public var scalar: ValueType { ValueType(name: isArray ? String(name.dropLast(2)) : name) }
        /// The role the type gives its values, such as `Color` or `Point`; empty for none.
        public var role: USDToken { USDToken(Self.known[scalar.name]?.role ?? "") }

        /// The type with a USD type name, such as `color3f` or `float[]`, or `invalid`.
        public static func type(named name: USDToken) -> ValueType { ValueType(name: name.string) }

        internal var isArray: Bool { name.hasSuffix("[]") }

        /// Every scalar type by name: its role and whether it has an array type.
        private static let known: [String: (role: String, hasArray: Bool)] = [
            "bool": ("", true),
            "uchar": ("", true),
            "int": ("", true),
            "uint": ("", true),
            "int64": ("", true),
            "uint64": ("", true),
            "half": ("", true),
            "float": ("", true),
            "double": ("", true),
            "timecode": ("", true),
            "string": ("", true),
            "token": ("", true),
            "asset": ("", true),
            "pathExpression": ("", true),
            "opaque": ("", false),
            "group": ("Group", false),
            "matrix2d": ("", true),
            "matrix3d": ("", true),
            "matrix4d": ("", true),
            "frame4d": ("Frame", true),
            "quath": ("", true),
            "quatf": ("", true),
            "quatd": ("", true),
            "int2": ("", true),
            "int3": ("", true),
            "int4": ("", true),
            "half2": ("", true),
            "half3": ("", true),
            "half4": ("", true),
            "float2": ("", true),
            "float3": ("", true),
            "float4": ("", true),
            "double2": ("", true),
            "double3": ("", true),
            "double4": ("", true),
            "point3h": ("Point", true),
            "point3f": ("Point", true),
            "point3d": ("Point", true),
            "vector3h": ("Vector", true),
            "vector3f": ("Vector", true),
            "vector3d": ("Vector", true),
            "normal3h": ("Normal", true),
            "normal3f": ("Normal", true),
            "normal3d": ("Normal", true),
            "color3h": ("Color", true),
            "color3f": ("Color", true),
            "color3d": ("Color", true),
            "color4h": ("Color", true),
            "color4f": ("Color", true),
            "color4d": ("Color", true),
            "texCoord2h": ("TextureCoordinate", true),
            "texCoord2f": ("TextureCoordinate", true),
            "texCoord2d": ("TextureCoordinate", true),
            "texCoord3h": ("TextureCoordinate", true),
            "texCoord3f": ("TextureCoordinate", true),
            "texCoord3d": ("TextureCoordinate", true)
        ]

        public static var invalid: ValueType { ValueType(name: "") }
        public static var bool: ValueType { ValueType(name: "bool") }
        public static var int32: ValueType { ValueType(name: "int") }
        public static var uint32: ValueType { ValueType(name: "uint") }
        public static var int64: ValueType { ValueType(name: "int64") }
        public static var uint64: ValueType { ValueType(name: "uint64") }
        public static var uchar: ValueType { ValueType(name: "uchar") }
        public static var half: ValueType { ValueType(name: "half") }
        public static var float: ValueType { ValueType(name: "float") }
        public static var double: ValueType { ValueType(name: "double") }
        public static var timeCode: ValueType { ValueType(name: "timecode") }
        public static var string: ValueType { ValueType(name: "string") }
        public static var token: ValueType { ValueType(name: "token") }
        public static var asset: ValueType { ValueType(name: "asset") }
        public static var pathExpression: ValueType { ValueType(name: "pathExpression") }
        public static var group: ValueType { ValueType(name: "group") }
        public static var opaque: ValueType { ValueType(name: "opaque") }
        public static var matrix2d: ValueType { ValueType(name: "matrix2d") }
        public static var matrix3d: ValueType { ValueType(name: "matrix3d") }
        public static var matrix4d: ValueType { ValueType(name: "matrix4d") }
        public static var frame4d: ValueType { ValueType(name: "frame4d") }
        public static var quath: ValueType { ValueType(name: "quath") }
        public static var quatf: ValueType { ValueType(name: "quatf") }
        public static var quatd: ValueType { ValueType(name: "quatd") }
        public static var int2: ValueType { ValueType(name: "int2") }
        public static var int3: ValueType { ValueType(name: "int3") }
        public static var int4: ValueType { ValueType(name: "int4") }
        public static var half2: ValueType { ValueType(name: "half2") }
        public static var half3: ValueType { ValueType(name: "half3") }
        public static var half4: ValueType { ValueType(name: "half4") }
        public static var float2: ValueType { ValueType(name: "float2") }
        public static var float3: ValueType { ValueType(name: "float3") }
        public static var float4: ValueType { ValueType(name: "float4") }
        public static var double2: ValueType { ValueType(name: "double2") }
        public static var double3: ValueType { ValueType(name: "double3") }
        public static var double4: ValueType { ValueType(name: "double4") }
        public static var point3h: ValueType { ValueType(name: "point3h") }
        public static var point3f: ValueType { ValueType(name: "point3f") }
        public static var point3d: ValueType { ValueType(name: "point3d") }
        public static var vector3h: ValueType { ValueType(name: "vector3h") }
        public static var vector3f: ValueType { ValueType(name: "vector3f") }
        public static var vector3d: ValueType { ValueType(name: "vector3d") }
        public static var normal3h: ValueType { ValueType(name: "normal3h") }
        public static var normal3f: ValueType { ValueType(name: "normal3f") }
        public static var normal3d: ValueType { ValueType(name: "normal3d") }
        public static var color3h: ValueType { ValueType(name: "color3h") }
        public static var color3f: ValueType { ValueType(name: "color3f") }
        public static var color3d: ValueType { ValueType(name: "color3d") }
        public static var color4h: ValueType { ValueType(name: "color4h") }
        public static var color4f: ValueType { ValueType(name: "color4f") }
        public static var color4d: ValueType { ValueType(name: "color4d") }
        public static var textureCoordinate2h: ValueType { ValueType(name: "texCoord2h") }
        public static var textureCoordinate2f: ValueType { ValueType(name: "texCoord2f") }
        public static var textureCoordinate2d: ValueType { ValueType(name: "texCoord2d") }
        public static var textureCoordinate3h: ValueType { ValueType(name: "texCoord3h") }
        public static var textureCoordinate3f: ValueType { ValueType(name: "texCoord3f") }
        public static var textureCoordinate3d: ValueType { ValueType(name: "texCoord3d") }
    }
}

extension USDPrim.Attribute.ValueType: @unchecked Sendable {}
extension USDPrim.Attribute.ValueType: Equatable, Hashable {}

extension USDPrim.Attribute.ValueType: CustomStringConvertible {
    public var description: String { name }
}

extension USDPrim.Attribute.ValueType {
    /// The shape of a type's values.
    public enum TupleDimensions: Equatable, Sendable, Hashable {
        case scalar
        case vector(Int)
        case matrix(rows: Int, columns: Int)

        public var componentCount: Int {
            switch self {
            case .scalar: 1
            case .vector(let count): count
            case .matrix(let rows, let columns): rows * columns
            }
        }
    }
}

extension USDPrim.Attribute {
    /// A type an attribute's value can be read or written as.
    public protocol Value: Sendable {
        /// The attribute type values of this type have.
        static var valueType: USDPrim.Attribute.ValueType { get }
        /// The value as its OpenUSD type keeps it.
        static func _attributeStore(_ value: Self) -> USDValue._Stored
        /// The value back from its kept form, or nil when it holds another type.
        static func _attributeLoad(_ stored: USDValue._Stored) -> Self?
    }
}

extension Bool: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .bool } }
extension Int: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .int64 } }
extension Int32: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .int32 } }
extension Int64: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .int64 } }
extension UInt: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .uint64 } }
extension UInt32: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .uint32 } }
extension UInt64: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .uint64 } }
extension UInt8: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .uchar } }
#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
extension Float16: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .half } }
#endif
extension Float: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .float } }
extension Double: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .double } }
extension String: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .string } }
extension USDToken: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .token } }
extension USDLayer.AssetPath: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .asset } }
extension USDLayer.PathExpression: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .pathExpression } }
extension USDLayer.TimeCode: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .timeCode } }
extension USDValue.Matrix2d: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .matrix2d } }
extension USDValue.Matrix3d: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .matrix3d } }
extension USDValue.Matrix4d: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .matrix4d } }
#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
extension USDValue.Quath: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .quath } }
#endif
extension USDValue.Quatf: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .quatf } }
extension USDValue.Quatd: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .quatd } }
extension USDValue.Vec2d: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .double2 } }
extension USDValue.Vec2f: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .float2 } }
#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
extension USDValue.Vec2h: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .half2 } }
#endif
extension USDValue.Vec2i: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .int2 } }
extension USDValue.Vec3d: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .double3 } }
extension USDValue.Vec3f: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .float3 } }
#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
extension USDValue.Vec3h: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .half3 } }
#endif
extension USDValue.Vec3i: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .int3 } }
extension USDValue.Vec4d: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .double4 } }
extension USDValue.Vec4f: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .float4 } }
#if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
extension USDValue.Vec4h: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .half4 } }
#endif
extension USDValue.Vec4i: USDPrim.Attribute.Value { public static var valueType: USDPrim.Attribute.ValueType { .int4 } }

extension USDPrim.Attribute.Value where Self: USDValueProtocol {
    public static func _attributeStore(_ value: Self) -> USDValue._Stored { _store(value) }
    public static func _attributeLoad(_ stored: USDValue._Stored) -> Self? { _load(stored) }
}

/// An array is kept as a `VtArray` of its elements' kept forms.
extension USDArray: USDPrim.Attribute.Value where Element: USDPrim.Attribute.Value {
    public static var valueType: USDPrim.Attribute.ValueType { Element.valueType.array }

    public static func _attributeStore(_ value: USDArray<Element>) -> USDValue._Stored {
        let elements = value.elements.map { Element._store($0) }
        return USDValue._Stored(typeName: "VtArray<" + Element._cppTypeName + ">", value: elements, count: elements.count)
    }

    public static func _attributeLoad(_ stored: USDValue._Stored) -> USDArray<Element>? {
        guard stored.count != nil, let elements = stored.value.base as? [USDValue._Stored] else { return nil }
        var result = USDArray<Element>()
        for element in elements {
            guard let value = Element._load(element) else { return nil }
            result.append(value)
        }
        return result
    }

}
