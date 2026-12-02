// QuickDraw 3D's math, following Quesa's E3Math.cpp.
// Copyright (c) 1999-2021, Quesa Developers. All rights reserved.
// Licensed under the BSD 3-Clause License; see LICENSE-Quesa.

import SceneCore

/// The smallest float QuickDraw 3D adds to a length before dividing by it (`kQ3MinFloat`).
public let q3MinFloat: Float = 1.19209290e-07

/// A point or vector in 2D: `TQ3Point2D`, `TQ3Vector2D` and `TQ3Param2D`.
public typealias Q3Point2D = SIMD2<Float>
/// A point or vector in 3D: `TQ3Point3D` and `TQ3Vector3D`.
public typealias Q3Point3D = SIMD3<Float>
public typealias Q3Vector3D = SIMD3<Float>
public typealias Q3Param2D = SIMD2<Float>
/// `TQ3RationalPoint3D` (x, y, w) and `TQ3RationalPoint4D` (x, y, z, w).
public typealias Q3RationalPoint3D = SIMD3<Float>
public typealias Q3RationalPoint4D = SIMD4<Float>
/// `TQ3ColorRGB`: linear red, green and blue, from 0 to 1.
public typealias Q3ColorRGB = SIMD3<Float>

/// `TQ3ColorARGB`.
public struct Q3ColorARGB: Hashable, Sendable {
    public var a: Float, r: Float, g: Float, b: Float

    public init(a: Float, r: Float, g: Float, b: Float) {
        self.a = a
        self.r = r
        self.g = g
        self.b = b
    }

    public var rgb: Q3ColorRGB { Q3ColorRGB(r, g, b) }
}

/// `TQ3Tangent2D`: a surface's u and v tangents.
public struct Q3Tangent2D: Hashable, Sendable {
    public var uTangent: Q3Vector3D, vTangent: Q3Vector3D

    public init(uTangent: Q3Vector3D, vTangent: Q3Vector3D) {
        self.uTangent = uTangent
        self.vTangent = vTangent
    }
}

/// `TQ3Area`: a rectangle in a window, from its top left to its bottom right.
public struct Q3Area: Hashable, Sendable {
    public var min: Q3Point2D, max: Q3Point2D

    public init(min: Q3Point2D, max: Q3Point2D) {
        self.min = min
        self.max = max
    }
}

/// `TQ3Axis`.
public enum Q3Axis: UInt32, Hashable, Sendable {
    case x = 0, y = 1, z = 2
}

/// cos and sin in double precision, rounded to float, as Quesa's `(float) cos(angle)` computes them.
@inline(__always) func q3cos(_ x: Float) -> Float { Float(Elementary.cos(Double(x))) }
@inline(__always) func q3sin(_ x: Float) -> Float { Float(Elementary.sin(Double(x))) }

// MARK: - Vectors

public enum Q3Math {

    /// `Q3Vector3D_Normalize`: divides by the length plus `kQ3MinFloat`, so a zero vector stays zero.
    public static func normalize(_ v: Q3Vector3D) -> Q3Vector3D {
        v * (1 / (length(v) + q3MinFloat))
    }

    public static func length(_ v: Q3Vector3D) -> Float {
        (v.x * v.x + v.y * v.y + v.z * v.z).squareRoot()
    }

    public static func dot(_ a: Q3Vector3D, _ b: Q3Vector3D) -> Float {
        a.x * b.x + a.y * b.y + a.z * b.z
    }

    public static func cross(_ a: Q3Vector3D, _ b: Q3Vector3D) -> Q3Vector3D {
        Q3Vector3D(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
    }

    /// `Q3Point3D_CrossProductTri`: (p2 − p1) × (p3 − p2).
    public static func crossProductTri(_ p1: Q3Point3D, _ p2: Q3Point3D, _ p3: Q3Point3D) -> Q3Vector3D {
        cross(p2 - p1, p3 - p2)
    }
}

// MARK: - Matrices

/// `TQ3Matrix3x3`: `value[row][column]`, for row vectors.
public struct Q3Matrix3x3: Hashable, Sendable {

    public var rows: [SIMD3<Float>]

    public init(rows: [SIMD3<Float>]) {
        precondition(rows.count == 3)
        self.rows = rows
    }

    public static let identity = Q3Matrix3x3(rows: [SIMD3(1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 0, 1)])

    public subscript(row: Int, column: Int) -> Float {
        get { rows[row][column] }
        set { rows[row][column] = newValue }
    }

    /// `Q3Matrix3x3_SetTranslate`, for 2D points as (x, y, 1).
    public static func translation(_ v: Q3Point2D) -> Q3Matrix3x3 {
        Q3Matrix3x3(rows: [SIMD3(1, 0, 0), SIMD3(0, 1, 0), SIMD3(v.x, v.y, 1)])
    }

    public static func scale(_ v: Q3Point2D) -> Q3Matrix3x3 {
        Q3Matrix3x3(rows: [SIMD3(v.x, 0, 0), SIMD3(0, v.y, 0), SIMD3(0, 0, 1)])
    }

    /// `Q3Matrix3x3_SetRotateAboutPoint`.
    public static func rotation(about origin: Q3Point2D, angle: Float) -> Q3Matrix3x3 {
        let c = q3cos(angle), s = q3sin(angle)
        return Q3Matrix3x3(rows: [
            SIMD3(c, s, 0), SIMD3(-s, c, 0),
            SIMD3(origin.x - origin.x * c + origin.y * s, origin.y - origin.x * s - origin.y * c, 1),
        ])
    }

    public var transpose: Q3Matrix3x3 {
        Q3Matrix3x3(rows: (0..<3).map { c in SIMD3(rows[0][c], rows[1][c], rows[2][c]) })
    }

    /// `Q3Matrix3x3_Multiply`: `a · b`, applying `a` first.
    public static func * (a: Q3Matrix3x3, b: Q3Matrix3x3) -> Q3Matrix3x3 {
        var result = Q3Matrix3x3.identity
        for i in 0..<3 {
            for j in 0..<3 {
                result[i, j] = a[i, 0] * b[0, j] + a[i, 1] * b[1, j] + a[i, 2] * b[2, j]
            }
        }
        return result
    }

    /// `Q3Matrix3x3_Invert`: Gauss–Jordan elimination with full pivoting, or nil for a singular matrix.
    public var inverse: Q3Matrix3x3? {
        var a = rows.map { [$0.x, $0.y, $0.z] }
        guard gaussJordanInvert(&a) else { return nil }
        return Q3Matrix3x3(rows: a.map { SIMD3($0[0], $0[1], $0[2]) })
    }

    /// `Q3Matrix3x3_Determinant`.
    public var determinant: Float {
        determinantByElimination(rows.map { [$0.x, $0.y, $0.z] })
    }

    /// `Q3Matrix3x3_Adjoint`: the determinant times the inverse.
    public var adjoint: Q3Matrix3x3? {
        guard let inverse else { return nil }
        let d = determinant
        return Q3Matrix3x3(rows: inverse.rows.map { $0 * d })
    }

    /// `Q3Point2D_Transform`: `[x y 1] · M`, divided by w unless it is 0 or 1.
    public func transform(_ p: Q3Point2D) -> Q3Point2D {
        let x = p.x * self[0, 0] + p.y * self[1, 0] + self[2, 0]
        let y = p.x * self[0, 1] + p.y * self[1, 1] + self[2, 1]
        let w = p.x * self[0, 2] + p.y * self[1, 2] + self[2, 2]
        return w == 0 || w == 1 ? Q3Point2D(x, y) : Q3Point2D(x, y) * (1 / w)
    }

    /// `Q3RationalPoint3D_Transform`: (x, y, w) · M.
    public func transform(rational p: Q3RationalPoint3D) -> Q3RationalPoint3D {
        Q3RationalPoint3D(
            p.x * self[0, 0] + p.y * self[1, 0] + p.z * self[2, 0],
            p.x * self[0, 1] + p.y * self[1, 1] + p.z * self[2, 1],
            p.x * self[0, 2] + p.y * self[1, 2] + p.z * self[2, 2]
        )
    }
}

/// `TQ3Matrix4x4`: `value[row][column]`, for row vectors: a point transforms as `[x y z 1] · M`.
public struct Q3Matrix4x4: Hashable, Sendable {

    public var r0: SIMD4<Float>, r1: SIMD4<Float>, r2: SIMD4<Float>, r3: SIMD4<Float>

    public init(_ r0: SIMD4<Float>, _ r1: SIMD4<Float>, _ r2: SIMD4<Float>, _ r3: SIMD4<Float>) {
        self.r0 = r0
        self.r1 = r1
        self.r2 = r2
        self.r3 = r3
    }

    /// From sixteen values in row order, as `TQ3Matrix4x4` lays them out.
    public init<C: Collection>(elements: C) where C.Element == Float {
        let e = Array(elements)
        precondition(e.count == 16)
        self.init(SIMD4(e[0], e[1], e[2], e[3]), SIMD4(e[4], e[5], e[6], e[7]),
                  SIMD4(e[8], e[9], e[10], e[11]), SIMD4(e[12], e[13], e[14], e[15]))
    }

    public static let identity = Q3Matrix4x4(SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(0, 0, 0, 1))

    public var elements: [Float] {
        [r0, r1, r2, r3].flatMap { [$0.x, $0.y, $0.z, $0.w] }
    }

    public subscript(row row: Int) -> SIMD4<Float> {
        get {
            switch row {
            case 0: r0
            case 1: r1
            case 2: r2
            default: r3
            }
        }
        set {
            switch row {
            case 0: r0 = newValue
            case 1: r1 = newValue
            case 2: r2 = newValue
            default: r3 = newValue
            }
        }
    }

    public subscript(row: Int, column: Int) -> Float {
        get { self[row: row][column] }
        set { self[row: row][column] = newValue }
    }

    /// The column-vector matrix SceneCore draws with: this matrix's transpose.
    public var engineMatrix: Matrix4x4 { Matrix4x4(quickDraw3D: elements) }

    public init(engine matrix: Matrix4x4) {
        self.init(elements: matrix.quickDraw3DElements)
    }

    // MARK: Construction

    /// `Q3Matrix4x4_SetTranslate`.
    public static func translation(_ v: Q3Vector3D) -> Q3Matrix4x4 {
        Q3Matrix4x4(SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(v.x, v.y, v.z, 1))
    }

    /// `Q3Matrix4x4_SetScale`.
    public static func scale(_ v: Q3Vector3D) -> Q3Matrix4x4 {
        Q3Matrix4x4(SIMD4(v.x, 0, 0, 0), SIMD4(0, v.y, 0, 0), SIMD4(0, 0, v.z, 0), SIMD4(0, 0, 0, 1))
    }

    /// `Q3Matrix4x4_SetRotate_X`, `_Y` and `_Z`.
    public static func rotation(_ axis: Q3Axis, angle: Float) -> Q3Matrix4x4 {
        let c = q3cos(angle), s = q3sin(angle)
        switch axis {
        case .x: return Q3Matrix4x4(SIMD4(1, 0, 0, 0), SIMD4(0, c, s, 0), SIMD4(0, -s, c, 0), SIMD4(0, 0, 0, 1))
        case .y: return Q3Matrix4x4(SIMD4(c, 0, -s, 0), SIMD4(0, 1, 0, 0), SIMD4(s, 0, c, 0), SIMD4(0, 0, 0, 1))
        case .z: return Q3Matrix4x4(SIMD4(c, s, 0, 0), SIMD4(-s, c, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(0, 0, 0, 1))
        }
    }

    /// `Q3Matrix4x4_SetRotate_XYZ`: x, then y, then z.
    public static func rotation(x: Float, y: Float, z: Float) -> Q3Matrix4x4 {
        rotation(about: .zero, x: x, y: y, z: z)
    }

    /// `Q3Matrix4x4_SetRotateAboutPoint`.
    public static func rotation(about d: Q3Point3D, x: Float, y: Float, z: Float) -> Q3Matrix4x4 {
        let cosX = q3cos(x), sinX = q3sin(x)
        let cosY = q3cos(y), sinY = q3sin(y)
        let cosZ = q3cos(z), sinZ = q3sin(z)
        let sinXsinY = sinX * sinY, cosXsinY = cosX * sinY
        var m = Q3Matrix4x4.identity
        m.r0 = SIMD4(cosY * cosZ, cosY * sinZ, -sinY, 0)
        m.r1 = SIMD4(sinXsinY * cosZ - cosX * sinZ, sinXsinY * sinZ + cosX * cosZ, sinX * cosY, 0)
        m.r2 = SIMD4(cosXsinY * cosZ + sinX * sinZ, cosXsinY * sinZ - sinX * cosZ, cosX * cosY, 0)
        m.setRotationOrigin(d)
        return m
    }

    /// `Q3Matrix4x4_SetRotateAboutAxis`. The axis is used as given: QuickDraw 3D expects it normalized.
    public static func rotation(origin d: Q3Point3D, axis: Q3Vector3D, angle: Float) -> Q3Matrix4x4 {
        let c = q3cos(angle), s = q3sin(angle), t = 1 - c
        let tx = t * axis.x, ty = t * axis.y, tz = t * axis.z
        let sx = s * axis.x, sy = s * axis.y, sz = s * axis.z
        var m = Q3Matrix4x4.identity
        m.r0 = SIMD4(tx * axis.x + c, tx * axis.y + sz, tx * axis.z - sy, 0)
        m.r1 = SIMD4(ty * axis.x - sz, ty * axis.y + c, ty * axis.z + sx, 0)
        m.r2 = SIMD4(tz * axis.x + sy, tz * axis.y - sx, tz * axis.z + c, 0)
        m.setRotationOrigin(d)
        return m
    }

    /// The translation that keeps `d` in place under the upper 3×3.
    mutating func setRotationOrigin(_ d: Q3Point3D) {
        r3 = SIMD4(
            d.x - d.x * r0.x - d.y * r1.x - d.z * r2.x,
            d.y - d.x * r0.y - d.y * r1.y - d.z * r2.y,
            d.z - d.x * r0.z - d.y * r1.z - d.z * r2.z,
            1
        )
    }

    /// `Q3Matrix4x4_SetQuaternion`.
    public static func rotation(_ q: Q3Quaternion) -> Q3Matrix4x4 {
        let x2 = q.x + q.x, y2 = q.y + q.y, z2 = q.z + q.z
        let xx = q.x * x2, xy = q.x * y2, xz = q.x * z2
        let yy = q.y * y2, yz = q.y * z2, zz = q.z * z2
        let wx = q.w * x2, wy = q.w * y2, wz = q.w * z2
        return Q3Matrix4x4(
            SIMD4(1 - (yy + zz), xy + wz, xz - wy, 0),
            SIMD4(xy - wz, 1 - (xx + zz), yz + wx, 0),
            SIMD4(xz + wy, yz - wx, 1 - (xx + yy), 0),
            SIMD4(0, 0, 0, 1)
        )
    }

    // MARK: Operations

    /// `Q3Matrix4x4_Multiply`: `a · b`, applying `a` first.
    public static func * (a: Q3Matrix4x4, b: Q3Matrix4x4) -> Q3Matrix4x4 {
        func row(_ r: SIMD4<Float>) -> SIMD4<Float> {
            r.x * b.r0 + r.y * b.r1 + r.z * b.r2 + r.w * b.r3
        }
        return Q3Matrix4x4(row(a.r0), row(a.r1), row(a.r2), row(a.r3))
    }

    public var transpose: Q3Matrix4x4 {
        Q3Matrix4x4(SIMD4(r0.x, r1.x, r2.x, r3.x), SIMD4(r0.y, r1.y, r2.y, r3.y),
                    SIMD4(r0.z, r1.z, r2.z, r3.z), SIMD4(r0.w, r1.w, r2.w, r3.w))
    }

    private var isAffine: Bool { r3.w == 1 && r0.w == 0 && r1.w == 0 && r2.w == 0 }

    private var upperLeft: Q3Matrix3x3 { Q3Matrix3x3(rows: [r0, r1, r2].map { SIMD3($0.x, $0.y, $0.z) }) }

    /// `Q3Matrix4x4_Invert`, or nil for a singular matrix. An affine matrix keeps its last column exactly.
    public var inverse: Q3Matrix4x4? {
        if isAffine {
            guard let a = upperLeft.inverse else { return nil }
            let v = a.transform(rational: Q3RationalPoint3D(r3.x, r3.y, r3.z))
            return Q3Matrix4x4(SIMD4(a.rows[0], 0), SIMD4(a.rows[1], 0), SIMD4(a.rows[2], 0), SIMD4(-v, 1))
        }
        var a = [r0, r1, r2, r3].map { [$0.x, $0.y, $0.z, $0.w] }
        guard gaussJordanInvert(&a) else { return nil }
        return Q3Matrix4x4(elements: a.flatMap { $0 })
    }

    /// `Q3Matrix4x4_Determinant`.
    public var determinant: Float {
        if isAffine { return upperLeft.determinant }
        return determinantByElimination([r0, r1, r2, r3].map { [$0.x, $0.y, $0.z, $0.w] })
    }

    /// `Q3Point3D_Transform`: `[x y z 1] · M`, divided by w unless it is 0 or 1.
    public func transform(_ p: Q3Point3D) -> Q3Point3D {
        let r = p.x * r0 + p.y * r1 + p.z * r2 + r3
        let w = r.w
        if w == 0 || w == 1 { return Q3Point3D(r.x, r.y, r.z) }
        return Q3Point3D(r.x, r.y, r.z) * (1 / w)
    }

    /// `Q3Vector3D_Transform`: the upper 3×3 only.
    public func transform(vector v: Q3Vector3D) -> Q3Vector3D {
        let r = v.x * r0 + v.y * r1 + v.z * r2
        return Q3Vector3D(r.x, r.y, r.z)
    }

    /// `Q3RationalPoint4D_Transform`.
    public func transform(rational p: Q3RationalPoint4D) -> Q3RationalPoint4D {
        p.x * r0 + p.y * r1 + p.z * r2 + p.w * r3
    }
}

/// Gauss–Jordan inversion with full pivoting, as Quesa's `e3matrix4x4_invert` and `e3matrix3x3_invert` do it.
func gaussJordanInvert(_ a: inout [[Float]]) -> Bool {
    let n = a.count
    var pivoted = [Bool](repeating: false, count: n)
    var indexRow = [Int](repeating: 0, count: n), indexColumn = [Int](repeating: 0, count: n)
    for k in 0..<n {
        var big: Float = -1, row = 0, column = 0
        for i in 0..<n where !pivoted[i] {
            for j in 0..<n where !pivoted[j] {
                let element = abs(a[i][j])
                if element > big {
                    big = element
                    row = i
                    column = j
                }
            }
        }
        guard big > 0 else { return false }
        pivoted[column] = true
        indexRow[k] = row
        indexColumn[k] = column
        if row != column { a.swapAt(row, column) }
        let element = a[column][column]
        a[column][column] = 1
        for j in 0..<n { a[column][j] /= element }
        for i in 0..<n where i != column {
            let factor = a[i][column]
            a[i][column] = 0
            for j in 0..<n { a[i][j] -= a[column][j] * factor }
        }
    }
    for k in stride(from: n - 1, through: 0, by: -1) where indexRow[k] != indexColumn[k] {
        for i in 0..<n { a[i].swapAt(indexRow[k], indexColumn[k]) }
    }
    return true
}

/// The determinant by elimination with full pivoting, as Quesa's `e3matrix4x4_determinant` computes it.
func determinantByElimination(_ input: [[Float]]) -> Float {
    var a = input
    let n = a.count
    var sign: Float = 1, determinant: Float = 1
    for k in 0..<n {
        var big: Float = -1, pivotRow = k, pivotColumn = k
        for i in k..<n {
            for j in k..<n where abs(a[i][j]) > big {
                big = abs(a[i][j])
                pivotRow = i
                pivotColumn = j
            }
        }
        guard big > 0 else { return 0 }
        if pivotRow != k {
            a.swapAt(pivotRow, k)
            sign = -sign
        }
        if pivotColumn != k {
            for i in 0..<n { a[i].swapAt(pivotColumn, k) }
            sign = -sign
        }
        let pivot = a[k][k]
        determinant *= pivot
        for i in (k + 1)..<max(n, k + 1) {
            let factor = a[i][k] / pivot
            for j in (k + 1)..<n { a[i][j] -= factor * a[k][j] }
        }
    }
    return sign * determinant
}

// MARK: - Quaternions

/// `TQ3Quaternion`.
public struct Q3Quaternion: Hashable, Sendable {
    public var w: Float, x: Float, y: Float, z: Float

    public init(w: Float, x: Float, y: Float, z: Float) {
        self.w = w
        self.x = x
        self.y = y
        self.z = z
    }

    public static let identity = Q3Quaternion(w: 1, x: 0, y: 0, z: 0)

    /// `Q3Quaternion_SetRotateAboutAxis`; the axis is used as given.
    public init(axis: Q3Vector3D, angle: Float) {
        let c = q3cos(0.5 * angle), s = q3sin(0.5 * angle)
        self.init(w: c, x: axis.x * s, y: axis.y * s, z: axis.z * s)
    }

    /// `Q3Quaternion_SetRotate_XYZ`.
    public init(x xAngle: Float, y yAngle: Float, z zAngle: Float) {
        let cx = q3cos(0.5 * xAngle), sx = q3sin(0.5 * xAngle)
        let cy = q3cos(0.5 * yAngle), sy = q3sin(0.5 * yAngle)
        let cz = q3cos(0.5 * zAngle), sz = q3sin(0.5 * zAngle)
        let cycz = cy * cz, sysz = sy * sz
        self.init(w: cx * cycz + sx * sysz, x: sx * cycz - cx * sysz,
                  y: cx * sy * cz + sx * cy * sz, z: cx * cy * sz - sx * sy * cz)
    }

    /// `Q3Quaternion_SetMatrix`.
    public init(matrix m: Q3Matrix4x4) {
        let trace = m[0, 0] + m[1, 1] + m[2, 2]
        if trace > 0 {
            var s = (trace + 1).squareRoot()
            let w = s / 2
            s = 0.5 / s
            self.init(w: w, x: (m[1, 2] - m[2, 1]) * s, y: (m[2, 0] - m[0, 2]) * s, z: (m[0, 1] - m[1, 0]) * s)
        } else {
            let next = [1, 2, 0]
            var i = 0
            if m[1, 1] > m[0, 0] { i = 1 }
            if m[2, 2] > m[i, i] { i = 2 }
            let j = next[i], k = next[j]
            var s = ((m[i, i] - (m[j, j] + m[k, k])) + 1).squareRoot()
            var q = [Float](repeating: 0, count: 4)
            q[i] = s * 0.5
            if s != 0 { s = 0.5 / s }
            q[3] = (m[j, k] - m[k, j]) * s
            q[j] = (m[i, j] + m[j, i]) * s
            q[k] = (m[i, k] + m[k, i]) * s
            self.init(w: q[3], x: q[0], y: q[1], z: q[2])
        }
    }

    /// `Q3Quaternion_Multiply`: QuickDraw 3D's order, the rotation of `a` and then `b`.
    public static func * (a: Q3Quaternion, b: Q3Quaternion) -> Q3Quaternion {
        Q3Quaternion(
            w: a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z,
            x: a.w * b.x + a.x * b.w - a.y * b.z + a.z * b.y,
            y: a.w * b.y + a.y * b.w - a.z * b.x + a.x * b.z,
            z: a.w * b.z + a.z * b.w - a.x * b.y + a.y * b.x
        )
    }

    public func dot(_ other: Q3Quaternion) -> Float {
        w * other.w + x * other.x + y * other.y + z * other.z
    }

    /// `Q3Quaternion_Normalize`: divides by the length plus `kQ3MinFloat`.
    public var normalized: Q3Quaternion {
        let s = 1 / (dot(self).squareRoot() + q3MinFloat)
        return Q3Quaternion(w: w * s, x: x * s, y: y * s, z: z * s)
    }

    /// `Q3Quaternion_Invert`: the conjugate, which is the inverse of a quaternion of unit length. A debug build posts
    /// `Q3Warning.quaternionNotNormalized` for one that isn't, as Quesa's does.
    public var inverse: Q3Quaternion {
        #if DEBUG
        if abs(dot(self) - 1) > 10 * Float.ulpOfOne { Q3ErrorManager.post(.quaternionNotNormalized) }
        #endif
        return Q3Quaternion(w: w, x: -x, y: -y, z: -z)
    }

    /// `Q3Vector3D_TransformQuaternion`.
    public func transform(_ v: Q3Vector3D) -> Q3Vector3D {
        Q3Matrix4x4.rotation(self).transform(vector: v)
    }
}

// MARK: - Bounds

/// `TQ3BoundingBox`.
public struct Q3BoundingBox: Hashable, Sendable {
    public var min: Q3Point3D, max: Q3Point3D
    public var isEmpty: Bool

    public init(min: Q3Point3D, max: Q3Point3D, isEmpty: Bool = false) {
        self.min = min
        self.max = max
        self.isEmpty = isEmpty
    }

    public static let empty = Q3BoundingBox(min: .zero, max: .zero, isEmpty: true)

    /// `Q3BoundingBox_SetFromPoints3D`.
    public init<S: Sequence>(points: S) where S.Element == Q3Point3D {
        self = .empty
        for point in points { formUnion(point) }
    }

    /// `Q3BoundingBox_UnionPoint3D`.
    public mutating func formUnion(_ p: Q3Point3D) {
        if isEmpty {
            self = Q3BoundingBox(min: p, max: p)
        } else {
            min = pointwiseMin(min, p)
            max = pointwiseMax(max, p)
        }
    }

    /// `Q3BoundingBox_Union`.
    public mutating func formUnion(_ other: Q3BoundingBox) {
        guard !other.isEmpty else { return }
        formUnion(other.min)
        formUnion(other.max)
    }

    /// The box around this one's eight corners under a matrix.
    public func transformed(by m: Q3Matrix4x4) -> Q3BoundingBox {
        guard !isEmpty else { return self }
        var result = Q3BoundingBox.empty
        for i in 0..<8 {
            result.formUnion(m.transform(Q3Point3D(i & 1 == 0 ? min.x : max.x, i & 2 == 0 ? min.y : max.y, i & 4 == 0 ? min.z : max.z)))
        }
        return result
    }
}

/// `TQ3BoundingSphere`.
public struct Q3BoundingSphere: Hashable, Sendable {
    public var origin: Q3Point3D, radius: Float
    public var isEmpty: Bool

    public init(origin: Q3Point3D, radius: Float, isEmpty: Bool = false) {
        self.origin = origin
        self.radius = radius
        self.isEmpty = isEmpty
    }

    public static let empty = Q3BoundingSphere(origin: .zero, radius: 0, isEmpty: true)

    /// The sphere around a box, as Quesa's bounding-sphere loop derives it.
    public init(box: Q3BoundingBox) {
        guard !box.isEmpty else {
            self = .empty
            return
        }
        self.init(origin: (box.min + box.max) * 0.5, radius: Q3Math.length(box.max - box.min) * 0.5)
    }
}
