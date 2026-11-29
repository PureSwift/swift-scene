#if !canImport(Darwin)

// The value types USDKit can store on an attribute.
extension Bool: USDPrim.Attribute.Value {}
extension UInt8: USDPrim.Attribute.Value {}
extension Int32: USDPrim.Attribute.Value {}
extension UInt32: USDPrim.Attribute.Value {}
extension Int64: USDPrim.Attribute.Value {}
extension UInt64: USDPrim.Attribute.Value {}
extension Float: USDPrim.Attribute.Value {}
extension Double: USDPrim.Attribute.Value {}
extension String: USDPrim.Attribute.Value {}
extension USDToken: USDPrim.Attribute.Value {}
extension USDLayer.AssetPath: USDPrim.Attribute.Value {}
extension Array: USDPrim.Attribute.Value where Element: USDPrim.Attribute.Value {}
extension USDValue.Vec2d: USDPrim.Attribute.Value {}
extension USDValue.Vec3d: USDPrim.Attribute.Value {}
extension USDValue.Vec4d: USDPrim.Attribute.Value {}
extension USDValue.Vec2f: USDPrim.Attribute.Value {}
extension USDValue.Vec3f: USDPrim.Attribute.Value {}
extension USDValue.Vec4f: USDPrim.Attribute.Value {}
extension USDValue.Vec2i: USDPrim.Attribute.Value {}
extension USDValue.Vec3i: USDPrim.Attribute.Value {}
extension USDValue.Vec4i: USDPrim.Attribute.Value {}
extension USDValue.Matrix2d: USDPrim.Attribute.Value {}
extension USDValue.Matrix3d: USDPrim.Attribute.Value {}
extension USDValue.Matrix4d: USDPrim.Attribute.Value {}

#endif
