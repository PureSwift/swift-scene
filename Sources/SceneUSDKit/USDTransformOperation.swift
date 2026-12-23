#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// A single transform applied to a prim, such as a translation, rotation, scale, or matrix: an `xformOp:` attribute,
/// as `UsdGeomXformOp` reads one, perhaps inverted (`!invert!` in `xformOpOrder`).
public struct USDTransformOperation: Hashable, Sendable {
    /// What an operation does.
    public enum Kind: Equatable, Sendable, Hashable, CaseIterable {
        case translate, translateX, translateY, translateZ
        case scale, scaleX, scaleY, scaleZ
        case rotateX, rotateY, rotateZ
        case rotateXYZ, rotateXZY, rotateYXZ, rotateYZX, rotateZXY, rotateZYX
        case orient
        case transform

        /// The name `xformOp:` attributes give it.
        var opName: String { "\(self)" }
    }

    /// The type its value has.
    public enum Precision: Equatable, Sendable, Hashable { case double, float, half }

    public let attribute: USDPrim.Attribute
    public let isInverse: Bool

    public init(attribute: USDPrim.Attribute, inverted: Bool = false) {
        self.attribute = attribute
        isInverse = inverted
    }

    public static func == (lhs: USDTransformOperation, rhs: USDTransformOperation) -> Bool {
        lhs.attribute.path == rhs.attribute.path && lhs.isInverse == rhs.isInverse
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(attribute.path)
        hasher.combine(isInverse)
    }

    /// The attribute's name, `xformOp:<kind>[:suffix]`.
    public var name: USDToken { attribute.name }

    /// The last part of the attribute's name.
    public var baseName: USDToken { USDToken(String(name.string.split(separator: ":").last ?? "")) }

    /// The kind its name gives, or nil for an attribute that isn't an operation.
    public var kind: Kind? {
        let parts = name.string.split(separator: ":")
        guard parts.count >= 2, parts[0] == "xformOp" else { return nil }
        return Kind.allCases.first { $0.opName == parts[1] }
    }

    public var precision: Precision {
        switch attribute.typeName.name {
        case "float", "float3", "quatf", "matrix4f": .float
        case "half", "half3", "quath": .half
        default: .double
        }
    }

    /// Whether its attribute exists and names an operation.
    public var isDefined: Bool { attribute.isValid && kind != nil }

    public var timeSamples: [USDStage.TimeCode] { attribute.timeSamples }
    public var hasTimeSamples: Bool { !timeSamples.isEmpty }

    /// The time samples within an interval.
    public func timeSamples(in range: ClosedRange<USDStage.TimeCode>) -> [USDStage.TimeCode] { timeSamples.filter { range.contains($0) } }

    /// The operation's matrix at a time (inverted for an inverse operation); the identity when it has no value.
    public func transform(at time: USDStage.TimeCode) -> USDValue.Matrix4d {
        let matrix = UsdTransformMath.matrix(kind, attribute.resolvedValue(at: time))
        return UsdTransformMath.make(isInverse ? UsdTransformMath.inverse(matrix) ?? matrix : matrix)
    }
}

extension USDPrim {
    /// The operations `xformOpOrder` names, in order; a `!resetXformStack!` entry isn't one.
    public var transformOperations: [USDTransformOperation] {
        let order: USDArray<USDToken>? = attribute(named: "xformOpOrder").value(at: .default)
        return (order.map(Array.init) ?? []).compactMap { entry in
            guard entry.string != "!resetXformStack!" else { return nil }
            let inverted = entry.string.hasPrefix("!invert!")
            let name = inverted ? String(entry.string.dropFirst(8)) : entry.string
            return USDTransformOperation(attribute: attribute(named: USDToken(name)), inverted: inverted)
        }
    }

    /// Whether `xformOpOrder` resets the transforms of the prim's ancestors.
    public var resetsTransformStack: Bool {
        let order: USDArray<USDToken>? = attribute(named: "xformOpOrder").value(at: .default)
        return order?.contains("!resetXformStack!") ?? false
    }

    /// Adds an operation of double precision, `xformOp:<kind>`, at the end of `xformOpOrder`, as
    /// `UsdGeomXformable::AddXformOp` does; nothing when `xformOpOrder` names it already.
    public func addTransformOperation(type: USDTransformOperation.Kind) { stage.data.changing { _addTransformOperation(type: type) } }

    private func _addTransformOperation(type: USDTransformOperation.Kind) {
        guard isValid else { return }
        let name = "xformOp:" + type.opName
        let orderAttribute = attribute(named: "xformOpOrder")
        let order: [USDToken] = (orderAttribute.value(at: .default) as USDArray<USDToken>?).map(Array.init) ?? []
        guard !order.contains(USDToken(name)) else { return }
        let valueType: String
        switch type {
        case .translate, .scale, .rotateXYZ, .rotateXZY, .rotateYXZ, .rotateYZX, .rotateZXY, .rotateZYX: valueType = "double3"
        case .orient: valueType = "quatd"
        case .transform: valueType = "matrix4d"
        default: valueType = "double"
        }
        makeAttribute(named: USDToken(name), as: .type(named: USDToken(valueType)), custom: false)
        let orderOperation = makeAttribute(named: "xformOpOrder", as: .type(named: "token[]"), custom: false, variability: .uniform)
        _ = orderOperation.setValue(USDArray(order + [USDToken(name)]), at: .default)
    }

    /// Authors an empty `xformOpOrder`, so the prim has no operations.
    public func clearTransformOperations() { stage.data.changing { _clearTransformOperations() } }

    private func _clearTransformOperations() {
        guard isValid else { return }
        let order = makeAttribute(named: "xformOpOrder", as: .type(named: "token[]"), custom: false, variability: .uniform)
        _ = order.setValue(USDArray<USDToken>(), at: .default)
    }

    /// The prim's local transform at a time: its operations' matrices, the last applied first, as
    /// `UsdGeomXformable::GetLocalTransformation` composes them; nil when it authors no `xformOpOrder`.
    public func transform(at time: USDStage.TimeCode = .default) -> USDValue.Matrix4d? {
        guard property(named: "xformOpOrder").isAuthored else { return nil }
        var result = UsdTransformMath.identity
        for operation in transformOperations.reversed() {
            var matrix = UsdTransformMath.matrix(operation.kind, operation.attribute.resolvedValue(at: time))
            if operation.isInverse { matrix = UsdTransformMath.inverse(matrix) ?? matrix }
            result = UsdTransformMath.multiply(result, matrix)
        }
        return UsdTransformMath.make(result)
    }
}

/// 4×4 matrices as Gf keeps them: row-major, for row vectors (a point is transformed as `p × M`).
enum UsdTransformMath {
    static let identity: [Double] = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]

    static func make(_ m: [Double]) -> USDValue.Matrix4d {
        USDValue.Matrix4d(m[0], m[1], m[2], m[3], m[4], m[5], m[6], m[7], m[8], m[9], m[10], m[11], m[12], m[13], m[14], m[15])
    }

    static func multiply(_ a: [Double], _ b: [Double]) -> [Double] {
        var result = [Double](repeating: 0, count: 16)
        for row in 0..<4 {
            for column in 0..<4 {
                var sum = 0.0
                for k in 0..<4 { sum += a[row * 4 + k] * b[k * 4 + column] }
                result[row * 4 + column] = sum
            }
        }
        return result
    }

    /// The components of a vector, quaternion (real first), matrix or number value, as doubles.
    static func components(_ value: USDValue?) -> [Double] {
        guard let base = value?.stored?.value.base else { return [] }
        switch base {
        case let v as Double: return [v]
        case let v as Float: return [Double(v)]
        #if (os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64)
        case let v as _USDHalves where v.isScalar || v.typeName == "GfVec3h" || v.typeName == "GfQuath": return v.values
        #else
        case let v as Float16: return [Double(v)]
        #endif
        case let v as USDValue.Vec3d: return [v.x, v.y, v.z]
        case let v as USDValue.Vec3f: return [Double(v.x), Double(v.y), Double(v.z)]
        #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
        case let v as USDValue.Vec3h: return [Double(v.x), Double(v.y), Double(v.z)]
        #endif
        case let q as USDValue.Quatd: return (0..<4).map { q._storage[$0] }
        case let q as USDValue.Quatf: return (0..<4).map { Double(q._storage[$0]) }
        #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
        case let q as USDValue.Quath: return (0..<4).map { Double(q._storage[$0]) }
        #endif
        case let m as USDValue.Matrix4d: return (0..<16).map { m._storage[$0] }
        default: return []
        }
    }

    /// The rotation by `degrees` about one axis (0, 1 or 2).
    static func rotation(axis: Int, degrees: Double) -> [Double] {
        let radians = degrees * .pi / 180, c = cos(radians), s = sin(radians)
        switch axis {
        case 0: return [1, 0, 0, 0, 0, c, s, 0, 0, -s, c, 0, 0, 0, 0, 1]
        case 1: return [c, 0, -s, 0, 0, 1, 0, 0, s, 0, c, 0, 0, 0, 0, 1]
        default: return [c, s, 0, 0, -s, c, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]
        }
    }

    /// An operation's matrix from its value.
    static func matrix(_ kind: USDTransformOperation.Kind?, _ value: USDValue?) -> [Double] {
        let v = components(value)
        guard let kind, !v.isEmpty else { return identity }
        func translation(_ x: Double, _ y: Double, _ z: Double) -> [Double] { [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, x, y, z, 1] }
        func scale(_ x: Double, _ y: Double, _ z: Double) -> [Double] { [x, 0, 0, 0, 0, y, 0, 0, 0, 0, z, 0, 0, 0, 0, 1] }
        func rotations(_ order: [Int]) -> [Double] {
            guard v.count == 3 else { return identity }
            return order.reduce(identity) { multiply($0, rotation(axis: $1, degrees: v[$1])) }
        }
        switch kind {
        case .translate: return v.count == 3 ? translation(v[0], v[1], v[2]) : identity
        case .translateX: return translation(v[0], 0, 0)
        case .translateY: return translation(0, v[0], 0)
        case .translateZ: return translation(0, 0, v[0])
        case .scale: return v.count == 3 ? scale(v[0], v[1], v[2]) : identity
        case .scaleX: return scale(v[0], 1, 1)
        case .scaleY: return scale(1, v[0], 1)
        case .scaleZ: return scale(1, 1, v[0])
        case .rotateX: return rotation(axis: 0, degrees: v[0])
        case .rotateY: return rotation(axis: 1, degrees: v[0])
        case .rotateZ: return rotation(axis: 2, degrees: v[0])
        case .rotateXYZ: return rotations([0, 1, 2])
        case .rotateXZY: return rotations([0, 2, 1])
        case .rotateYXZ: return rotations([1, 0, 2])
        case .rotateYZX: return rotations([1, 2, 0])
        case .rotateZXY: return rotations([2, 0, 1])
        case .rotateZYX: return rotations([2, 1, 0])
        case .orient:
            // As `UsdGeomXformOp` makes it: through `GfRotation`, whose axis and angle come from the quaternion's
            // imaginary part and (unnormalized) real part, and whose matrix comes from the normalized quaternion of
            // that axis and angle.
            guard v.count == 4 else { return identity }
            var axis = (v[1], v[2], v[3])
            let length = (axis.0 * axis.0 + axis.1 * axis.1 + axis.2 * axis.2).squareRoot()
            guard length > 1e-10 else { return identity }
            axis = (axis.0 / length, axis.1 / length, axis.2 / length)
            let squared = axis.0 * axis.0 + axis.1 * axis.1 + axis.2 * axis.2
            if abs(squared - 1) > 1e-10 {
                let norm = squared.squareRoot()
                axis = (axis.0 / norm, axis.1 / norm, axis.2 / norm)
            }
            let degrees = 2.0 * (acos(min(max(v[0], -1), 1)) * (180.0 / .pi))
            let half = degrees * (.pi / 180.0) / 2.0
            var (r, i, j, k) = (cos(half), axis.0 * sin(half), axis.1 * sin(half), axis.2 * sin(half))
            let norm = (r * r + i * i + j * j + k * k).squareRoot()
            if norm > 0 { (r, i, j, k) = (r / norm, i / norm, j / norm, k / norm) }
            return [1 - 2 * (j * j + k * k), 2 * (i * j + k * r), 2 * (k * i - j * r), 0,
                    2 * (i * j - k * r), 1 - 2 * (k * k + i * i), 2 * (j * k + i * r), 0,
                    2 * (k * i + j * r), 2 * (j * k - i * r), 1 - 2 * (j * j + i * i), 0,
                    0, 0, 0, 1]
        case .transform: return v.count == 16 ? v : identity
        }
    }

    /// The inverse, by Gauss-Jordan elimination with partial pivoting; nil when singular.
    static func inverse(_ m: [Double]) -> [Double]? {
        var a = m, result = identity
        for column in 0..<4 {
            var pivot = column
            for row in column..<4 where abs(a[row * 4 + column]) > abs(a[pivot * 4 + column]) { pivot = row }
            guard abs(a[pivot * 4 + column]) > 1e-300 else { return nil }
            if pivot != column {
                for k in 0..<4 {
                    a.swapAt(pivot * 4 + k, column * 4 + k)
                    result.swapAt(pivot * 4 + k, column * 4 + k)
                }
            }
            let scale = a[column * 4 + column]
            for k in 0..<4 { a[column * 4 + k] /= scale; result[column * 4 + k] /= scale }
            for row in 0..<4 where row != column {
                let factor = a[row * 4 + column]
                guard factor != 0 else { continue }
                for k in 0..<4 {
                    a[row * 4 + k] -= factor * a[column * 4 + k]
                    result[row * 4 + k] -= factor * result[column * 4 + k]
                }
            }
        }
        return result
    }
}
