import Foundation
import SceneCore
#if canImport(simd)
import simd
#endif

// SceneKit's vector and matrix structs, with Float components as on iOS, and its C functions on them.

public struct SCNVector3: Hashable, Sendable {

    public var x: Float

    public var y: Float

    public var z: Float

    public init() {
        self.init(x: 0, y: 0, z: 0)
    }

    public init(x: Float, y: Float, z: Float) {
        self.x = x
        self.y = y
        self.z = z
    }

    public init(_ x: Float, _ y: Float, _ z: Float) {
        self.init(x: x, y: y, z: z)
    }

    public init(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat) {
        self.init(x: Float(x), y: Float(y), z: Float(z))
    }

    public init(_ x: Double, _ y: Double, _ z: Double) {
        self.init(x: Float(x), y: Float(y), z: Float(z))
    }

    public init(_ x: Int, _ y: Int, _ z: Int) {
        self.init(x: Float(x), y: Float(y), z: Float(z))
    }

    public init(_ v: SIMD3<Float>) {
        self.init(x: v.x, y: v.y, z: v.z)
    }

    public init(_ v: SIMD3<Double>) {
        self.init(x: Float(v.x), y: Float(v.y), z: Float(v.z))
    }
}

public extension SIMD3 where Scalar == Float {

    init(_ v: SCNVector3) {
        self.init(v.x, v.y, v.z)
    }
}

public extension SIMD3 where Scalar == Double {

    init(_ v: SCNVector3) {
        self.init(Double(v.x), Double(v.y), Double(v.z))
    }
}

public let SCNVector3Zero = SCNVector3()

public func SCNVector3Make(_ x: Float, _ y: Float, _ z: Float) -> SCNVector3 {
    SCNVector3(x, y, z)
}

public func SCNVector3EqualToVector3(_ a: SCNVector3, _ b: SCNVector3) -> Bool {
    a == b
}

public struct SCNVector4: Hashable, Sendable {

    public var x: Float

    public var y: Float

    public var z: Float

    public var w: Float

    public init() {
        self.init(x: 0, y: 0, z: 0, w: 0)
    }

    public init(x: Float, y: Float, z: Float, w: Float) {
        self.x = x
        self.y = y
        self.z = z
        self.w = w
    }

    public init(_ x: Float, _ y: Float, _ z: Float, _ w: Float) {
        self.init(x: x, y: y, z: z, w: w)
    }

    public init(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat, _ w: CGFloat) {
        self.init(x: Float(x), y: Float(y), z: Float(z), w: Float(w))
    }

    public init(_ x: Double, _ y: Double, _ z: Double, _ w: Double) {
        self.init(x: Float(x), y: Float(y), z: Float(z), w: Float(w))
    }

    public init(_ x: Int, _ y: Int, _ z: Int, _ w: Int) {
        self.init(x: Float(x), y: Float(y), z: Float(z), w: Float(w))
    }

    public init(_ v: SIMD4<Float>) {
        self.init(x: v.x, y: v.y, z: v.z, w: v.w)
    }

    public init(_ v: SIMD4<Double>) {
        self.init(x: Float(v.x), y: Float(v.y), z: Float(v.z), w: Float(v.w))
    }
}

public extension SIMD4 where Scalar == Float {

    init(_ v: SCNVector4) {
        self.init(v.x, v.y, v.z, v.w)
    }
}

public extension SIMD4 where Scalar == Double {

    init(_ v: SCNVector4) {
        self.init(Double(v.x), Double(v.y), Double(v.z), Double(v.w))
    }
}

public let SCNVector4Zero = SCNVector4()

public func SCNVector4Make(_ x: Float, _ y: Float, _ z: Float, _ w: Float) -> SCNVector4 {
    SCNVector4(x, y, z, w)
}

public func SCNVector4EqualToVector4(_ a: SCNVector4, _ b: SCNVector4) -> Bool {
    a == b
}

/// A rotation as a quaternion's x, y, z (imaginary) and w (real).
public typealias SCNQuaternion = SCNVector4

/// A transform. `mCR` is column C, row R of the column-major matrix, so `m41`, `m42`, `m43` are a translation.
public struct SCNMatrix4: Hashable, Sendable {

    public var m11: Float, m12: Float, m13: Float, m14: Float
    public var m21: Float, m22: Float, m23: Float, m24: Float
    public var m31: Float, m32: Float, m33: Float, m34: Float
    public var m41: Float, m42: Float, m43: Float, m44: Float

    public init(
        m11: Float, m12: Float, m13: Float, m14: Float,
        m21: Float, m22: Float, m23: Float, m24: Float,
        m31: Float, m32: Float, m33: Float, m34: Float,
        m41: Float, m42: Float, m43: Float, m44: Float
    ) {
        (self.m11, self.m12, self.m13, self.m14) = (m11, m12, m13, m14)
        (self.m21, self.m22, self.m23, self.m24) = (m21, m22, m23, m24)
        (self.m31, self.m32, self.m33, self.m34) = (m31, m32, m33, m34)
        (self.m41, self.m42, self.m43, self.m44) = (m41, m42, m43, m44)
    }

    public init() {
        self = SCNMatrix4Identity
    }

    public init(_ matrix: Matrix4x4) {
        let (c0, c1, c2, c3) = matrix.columns
        self.init(
            m11: c0.x, m12: c0.y, m13: c0.z, m14: c0.w,
            m21: c1.x, m22: c1.y, m23: c1.z, m24: c1.w,
            m31: c2.x, m32: c2.y, m33: c2.z, m34: c2.w,
            m41: c3.x, m42: c3.y, m43: c3.z, m44: c3.w
        )
    }

    #if canImport(simd)
    public init(_ matrix: simd_float4x4) {
        self.init(Matrix4x4(matrix))
    }
    #endif
}

public extension Matrix4x4 {

    init(_ m: SCNMatrix4) {
        self.init(
            SIMD4(m.m11, m.m12, m.m13, m.m14),
            SIMD4(m.m21, m.m22, m.m23, m.m24),
            SIMD4(m.m31, m.m32, m.m33, m.m34),
            SIMD4(m.m41, m.m42, m.m43, m.m44)
        )
    }
}

#if canImport(simd)
public extension simd_float4x4 {

    init(_ m: SCNMatrix4) {
        self.init(Matrix4x4(m))
    }
}
#endif

public let SCNMatrix4Identity = SCNMatrix4(
    m11: 1, m12: 0, m13: 0, m14: 0,
    m21: 0, m22: 1, m23: 0, m24: 0,
    m31: 0, m32: 0, m33: 1, m34: 0,
    m41: 0, m42: 0, m43: 0, m44: 1
)

public func SCNMatrix4MakeTranslation(_ tx: Float, _ ty: Float, _ tz: Float) -> SCNMatrix4 {
    SCNMatrix4(Matrix4x4(translation: SIMD3(tx, ty, tz)))
}

public func SCNMatrix4MakeScale(_ sx: Float, _ sy: Float, _ sz: Float) -> SCNMatrix4 {
    SCNMatrix4(Matrix4x4(scale: SIMD3(sx, sy, sz)))
}

/// A rotation by `angle` radians about the axis `x`, `y`, `z`.
public func SCNMatrix4MakeRotation(_ angle: Float, _ x: Float, _ y: Float, _ z: Float) -> SCNMatrix4 {
    SCNMatrix4(Matrix4x4(rotation: Quaternion(angle: angle, axis: SIMD3(x, y, z).normalized)))
}

/// `a`, then `b`: SceneKit's row-vector order, so `b × a` as column matrices.
public func SCNMatrix4Mult(_ a: SCNMatrix4, _ b: SCNMatrix4) -> SCNMatrix4 {
    SCNMatrix4(Matrix4x4(b) * Matrix4x4(a))
}

/// `m`, then a translation.
public func SCNMatrix4Translate(_ m: SCNMatrix4, _ tx: Float, _ ty: Float, _ tz: Float) -> SCNMatrix4 {
    var result = m
    result.m41 += tx
    result.m42 += ty
    result.m43 += tz
    return result
}

/// A scale, then `m`, as `CATransform3DScale`.
public func SCNMatrix4Scale(_ m: SCNMatrix4, _ sx: Float, _ sy: Float, _ sz: Float) -> SCNMatrix4 {
    SCNMatrix4Mult(SCNMatrix4MakeScale(sx, sy, sz), m)
}

/// A rotation, then `m`, as `CATransform3DRotate`.
public func SCNMatrix4Rotate(_ m: SCNMatrix4, _ angle: Float, _ x: Float, _ y: Float, _ z: Float) -> SCNMatrix4 {
    SCNMatrix4Mult(SCNMatrix4MakeRotation(angle, x, y, z), m)
}

/// The inverse; a singular matrix comes back unchanged.
public func SCNMatrix4Invert(_ m: SCNMatrix4) -> SCNMatrix4 {
    Matrix4x4(m).inverse.map(SCNMatrix4.init) ?? m
}

public func SCNMatrix4IsIdentity(_ m: SCNMatrix4) -> Bool {
    m == SCNMatrix4Identity
}

public func SCNMatrix4EqualToMatrix4(_ a: SCNMatrix4, _ b: SCNMatrix4) -> Bool {
    a == b
}

public func SCNMatrix4ToMat4(_ m: SCNMatrix4) -> simd_float4x4 {
    simdMatrix(Matrix4x4(m))
}

public func SCNMatrix4FromMat4(_ m: simd_float4x4) -> SCNMatrix4 {
    SCNMatrix4(coreMatrix(m))
}

// MARK: - Between simd and SceneCore

/// SceneCore's quaternion for a simd one; the same type where there is no simd module.
func coreQuaternion(_ q: simd_quatf) -> Quaternion {
    #if canImport(simd)
    Quaternion(q)
    #else
    q
    #endif
}

func simdQuaternion(_ q: Quaternion) -> simd_quatf {
    #if canImport(simd)
    simd_quatf(q)
    #else
    q
    #endif
}

func coreMatrix(_ m: simd_float4x4) -> Matrix4x4 {
    #if canImport(simd)
    Matrix4x4(m)
    #else
    m
    #endif
}

func simdMatrix(_ m: Matrix4x4) -> simd_float4x4 {
    #if canImport(simd)
    simd_float4x4(m)
    #else
    m
    #endif
}
