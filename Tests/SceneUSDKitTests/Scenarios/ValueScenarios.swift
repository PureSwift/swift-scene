#if canImport(SceneUSDKit)
import SceneUSDKit
#else
import USDKit
#endif

/// `USDValue`, `USDArray`, the value types and `USDPrim.Attribute.ValueType`.
enum ValueScenarios {
    static func run() -> Observations {
        var o = Observations()
        o.group("empty") { o in
            let empty = USDValue()
            o.record("typeName", empty.typeName)
            o.record("isEmpty", empty.isEmpty)
            o.record("isArray", empty.isArray)
            o.record("arrayCount", empty.arrayCount)
            o.record("equalsEmpty", empty == USDValue())
            o.record("holdsInt", empty.isHolding(Int.self))
        }
        observe(&o, "bool", true)
        observe(&o, "int", Int(-7))
        observe(&o, "int32", Int32(-7))
        observe(&o, "int64", Int64(-7))
        observe(&o, "uint", UInt(7))
        observe(&o, "uint32", UInt32(7))
        observe(&o, "uint64", UInt64(7))
        observe(&o, "uint8", UInt8(7))
        #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
        observe(&o, "half", Float16(0.5))
        #endif
        observe(&o, "float", Float(0.25))
        observe(&o, "double", Double(0.125))
        observe(&o, "string", "text")
        observe(&o, "token", USDToken("token"))
        observe(&o, "path", USDLayer.Path("/World/Prim.attribute"))
        observe(&o, "asset", USDLayer.AssetPath("textures/color.png"))
        observe(&o, "timeCode", USDLayer.TimeCode(12.5))
        #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
        observe(&o, "vec2h", USDValue.Vec2h(1, 2))
        observe(&o, "vec3h", USDValue.Vec3h(1, 2, 3))
        observe(&o, "vec4h", USDValue.Vec4h(1, 2, 3, 4))
        #endif
        observe(&o, "vec2f", USDValue.Vec2f(1, 2))
        observe(&o, "vec3f", USDValue.Vec3f(1, 2, 3))
        observe(&o, "vec4f", USDValue.Vec4f(1, 2, 3, 4))
        observe(&o, "vec2d", USDValue.Vec2d(1, 2))
        observe(&o, "vec3d", USDValue.Vec3d(1, 2, 3))
        observe(&o, "vec4d", USDValue.Vec4d(1, 2, 3, 4))
        observe(&o, "vec2i", USDValue.Vec2i(1, 2))
        observe(&o, "vec3i", USDValue.Vec3i(1, 2, 3))
        observe(&o, "vec4i", USDValue.Vec4i(1, 2, 3, 4))
        #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
        observe(&o, "quath", USDValue.Quath(real: 1, imaginary: USDValue.Vec3h(0, 0.5, 0)))
        #endif
        observe(&o, "quatf", USDValue.Quatf(real: 1, imaginary: USDValue.Vec3f(0, 0.5, 0)))
        observe(&o, "quatd", USDValue.Quatd(real: 1, imaginary: USDValue.Vec3d(0, 0.5, 0)))
        observe(&o, "matrix2d", USDValue.Matrix2d(1, 2, 3, 4))
        observe(&o, "matrix3d", USDValue.Matrix3d(1, 2, 3, 4, 5, 6, 7, 8, 9))
        observe(&o, "matrix4d", USDValue.Matrix4d(1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16))
        o.group("cross") { o in
            // Whether a value converts to a type it doesn't hold.
            let float = USDValue(Float(1))
            o.record("floatAsDouble", float.value(as: Double.self))
            o.record("floatHoldsDouble", float.isHolding(Double.self))
            o.record("intHoldsInt64", USDValue(Int(1)).isHolding(Int64.self))
            o.record("int64HoldsInt", USDValue(Int64(1)).isHolding(Int.self))
            o.record("tokenHoldsString", USDValue(USDToken("a")).isHolding(String.self))
            o.record("stringHoldsToken", USDValue("a").isHolding(USDToken.self))
            o.record("floatEqualsDouble", USDValue(Float(1)) == USDValue(Double(1)))
        }
        o.group("assetPath") { o in
            let plain = USDLayer.AssetPath("a/b.png")
            let resolved = USDLayer.AssetPath("a/b.png", resolvedPath: "/root/a/b.png")
            let literal: USDLayer.AssetPath = "c.usda"
            o.record("plain.authored", plain.authoredPath)
            o.record("plain.resolved", plain.resolvedPath)
            o.record("resolved.authored", resolved.authoredPath)
            o.record("resolved.resolved", resolved.resolvedPath)
            o.record("resolved.description", resolved)
            o.record("empty.authored", USDLayer.AssetPath().authoredPath)
            o.record("empty.resolved", USDLayer.AssetPath().resolvedPath)
            o.record("empty.description", USDLayer.AssetPath())
            o.record("literal.description", literal)
            o.record("plainEqualsResolved", plain == resolved)
            o.record("plainEqualsPlain", plain == USDLayer.AssetPath("a/b.png"))
        }
        o.group("timeCode") { o in
            o.record("default", USDLayer.TimeCode.default.value)
            let literal: USDLayer.TimeCode = 2.5
            o.record("literal", literal.value)
            o.record("less", USDLayer.TimeCode(1) < USDLayer.TimeCode(2))
        }
        o.group("timeOffset") { o in
            let identity = USDLayer.TimeOffset()
            let shifted = USDLayer.TimeOffset(offset: 10, scale: 2)
            let zero = USDLayer.TimeOffset(offset: 1, scale: 0)
            o.record("identity.isIdentity", identity.isIdentity)
            o.record("identity.isValid", identity.isValid)
            o.record("identity.description", identity)
            o.record("shifted.isIdentity", shifted.isIdentity)
            o.record("shifted.offset", shifted.offset)
            o.record("shifted.scale", shifted.scale)
            o.record("shifted.description", shifted)
            o.record("zero.isValid", zero.isValid)
            o.record("negative.isValid", USDLayer.TimeOffset(offset: 0, scale: -1).isValid)
            o.record("typeName", USDValue(shifted).typeName)
            o.record("roundTrip", USDValue(shifted).value(as: USDLayer.TimeOffset.self) == shifted)
        }
        o.group("pathExpression") { o in
            for (name, expression) in [("everything", USDLayer.PathExpression.everything),
                                       ("everyDescendant", .everyDescendant), ("nothing", .nothing),
                                       ("weakerReference", .weakerReference), ("empty", USDLayer.PathExpression()),
                                       ("pattern", USDLayer.PathExpression("/World//Mesh*")),
                                       ("literal", "/A + /B")] {
                o.record("\(name).text", expression.text)
                o.record("\(name).isEmpty", expression.isEmpty)
                o.record("\(name).description", expression)
            }
            o.record("typeName", USDValue(USDLayer.PathExpression("/A")).typeName)
        }
        o.group("array") { o in
            var array = USDArray<Int32>()
            o.record("emptyCount", array.count)
            array.append(3)
            array.append(4)
            o.record("count", array.count)
            o.record("elements", Array(array))
            let literal: USDArray<Float> = [1, 2, 3]
            o.record("literal", Array(literal))
            o.record("literalIndices", literal.indices)
        }
        o.group("valueType") { o in
            // By name only: on macOS 27.0.1 Apple's static value types (`.float3` …) fail to register and are invalid.
            let names = ["bool", "uchar", "int", "uint", "int64", "uint64", "half", "float", "double", "timecode",
                         "string", "token", "asset", "pathExpression", "opaque", "group", "matrix2d", "matrix3d",
                         "matrix4d", "frame4d", "quath", "quatf", "quatd", "int2", "int3", "int4", "half2", "half3",
                         "half4", "float2", "float3", "float4", "double2", "double3", "double4", "point3h", "point3f",
                         "point3d", "vector3h", "vector3f", "vector3d", "normal3h", "normal3f", "normal3d", "color3h",
                         "color3f", "color3d", "color4h", "color4f", "color4d", "texCoord2h", "texCoord2f", "texCoord2d",
                         "texCoord3h", "texCoord3f", "texCoord3d", "bogus", "Float", "", "float[][]"]
            for name in names {
                for spelling in [name, name + "[]"] {
                    let type = USDPrim.Attribute.ValueType.type(named: USDToken(spelling))
                    o.group(spelling) { o in
                        o.record("description", type)
                        o.record("array", type.array)
                        o.record("scalar", type.scalar)
                        o.record("role", type.role)
                        o.record("equalsArrayScalar", type == type.array.scalar)
                    }
                }
            }
            let float3 = USDPrim.Attribute.ValueType.type(named: "float3")
            typealias ValueType = USDPrim.Attribute.ValueType
            o.record("statics", [ValueType.bool, .int32, .uint32, .int64, .uint64, .uchar, .half, .float, .double, .timeCode, .string, .token,
                                 .asset, .pathExpression, .group, .opaque, .matrix4d, .frame4d, .quatf, .int3, .half2, .float3, .double4,
                                 .point3f, .vector3d, .normal3h, .color4f, .textureCoordinate2f, .textureCoordinate3d, .invalid])
            o.record("ofValues", [Float.valueType, Int.valueType, Double.valueType, Bool.valueType, String.valueType, USDToken.valueType,
                                  USDValue.Vec3f.valueType, USDArray<USDValue.Vec3f>.valueType])
            o.record("color3fEqualsFloat3", USDPrim.Attribute.ValueType.type(named: "color3f") == float3)
            o.record("float3EqualsFloat3", USDPrim.Attribute.ValueType.type(named: "float3") == float3)
        }
        return o
    }

    static func observe<T: USDValueProtocol & Equatable>(_ o: inout Observations, _ name: String, _ sample: T) {
        o.group(name) { o in
            let value = USDValue(sample)
            o.record("description", sample)
            o.record("typeName", value.typeName)
            o.record("isEmpty", value.isEmpty)
            o.record("isArray", value.isArray)
            o.record("arrayCount", value.arrayCount)
            o.record("holds", value.isHolding(T.self))
            o.record("roundTrip", value.value(as: T.self) == sample)
            o.record("equalsItself", value == USDValue(sample))
        }
    }
}
