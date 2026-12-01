#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif


/// A single USD document: scene description as specs at paths, each with fields, in a file or in memory.
///
/// A layer is a handle: every copy reads and edits the same layer, and layers are registered by identifier, so
/// opening a file that is already open, or `find(identifier:)`, returns the same one.
public struct USDLayer {
    internal let data: SdfLayerData

    internal init(data: SdfLayerData) { self.data = data }

    /// A new anonymous, in-memory layer.
    public init(displayName: String? = nil) throws {
        data = SdfLayerData.anonymous(displayName: displayName ?? "")
    }

    // MARK: Time

    /// A point in time for layer-level time samples (`SdfTimeCode`).
    public struct TimeCode: Sendable {
        /// Printed by reflection, as `TimeCode(core: 12.5)`.
        internal var core: Double

        public init(_ time: Double) { core = time }
        public static let `default` = TimeCode(0)
        public var value: Double { core }
    }

    /// A time-axis remap, applied to the animation a sublayer, reference or payload brings in (`SdfLayerOffset`).
    public struct TimeOffset {
        /// Printed by reflection, as `TimeOffset(core: SdfLayerOffset(10, 2))`.
        internal var core: _SdfLayerOffset

        public init(offset: Double = 0.0, scale: Double = 1.0) { core = _SdfLayerOffset(offset: offset, scale: scale) }
        public var offset: Double {
            get { core.offset }
            set { core.offset = newValue }
        }
        public var scale: Double {
            get { core.scale }
            set { core.scale = newValue }
        }
        public var isIdentity: Bool { offset == 0 && scale == 1 }
        /// Whether both are finite.
        public var isValid: Bool { offset.isFinite && scale.isFinite }
    }

    // MARK: Assets

    /// An asset path: as authored, and once resolved (`SdfAssetPath`).
    public struct AssetPath {
        /// Printed by reflection, as `AssetPath(core: @textures/color.png@)`.
        internal var core: _SdfAssetPath

        public init() { core = _SdfAssetPath(authored: "", resolved: nil) }
        public init(_ path: String) { core = _SdfAssetPath(authored: path, resolved: nil) }
        public init(_ path: String, resolvedPath: String) { core = _SdfAssetPath(authored: path, resolved: resolvedPath) }
    }

    /// A boolean expression over path patterns for selecting sets of prims (`SdfPathExpression`).
    public struct PathExpression {
        public let text: String

        public init() { text = "" }
        public init(_ expression: String) { text = expression }
        public static var everything: PathExpression { PathExpression("//") }
        public static var everyDescendant: PathExpression { PathExpression(".//") }
        public static var nothing: PathExpression { PathExpression() }
        /// The paths the weaker expression it is composed over matches.
        public static var weakerReference: PathExpression { PathExpression("%_") }
        public var isEmpty: Bool { text.isEmpty }
    }
}


extension USDLayer.TimeCode: Equatable, Comparable, Hashable {
    public static func < (lhs: USDLayer.TimeCode, rhs: USDLayer.TimeCode) -> Bool { lhs.core < rhs.core }
}

extension USDLayer.TimeCode: ExpressibleByFloatLiteral {
    public init(floatLiteral value: Double) { self.init(value) }
}

extension USDLayer.TimeCode: _USDKeptAsItself { public static var _cppTypeName: String { "SdfTimeCode" } }

/// `SdfLayerOffset`, as OpenUSD prints it.
struct _SdfLayerOffset: Hashable, Sendable, CustomDebugStringConvertible {
    var offset: Double
    var scale: Double
    var debugDescription: String { "SdfLayerOffset(\(_CPP.number(offset)), \(_CPP.number(scale)))" }
}

extension USDLayer.TimeOffset: @unchecked Sendable {}
extension USDLayer.TimeOffset: Equatable {}
extension USDLayer.TimeOffset: Hashable {}
extension USDLayer.TimeOffset: _USDKeptAsItself { public static var _cppTypeName: String { "SdfLayerOffset" } }

/// `SdfAssetPath`, as OpenUSD prints it.
struct _SdfAssetPath: Hashable, Sendable, CustomDebugStringConvertible {
    var authored: String
    var resolved: String?
    var debugDescription: String { "@" + authored + "@" }
}

extension USDLayer.AssetPath {
    public var authoredPath: String { core.authored }
    /// The resolved path, or nil when the path hasn't been resolved.
    public var resolvedPath: String? { core.resolved }
}

extension USDLayer.AssetPath: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) { self.init(value) }
}

extension USDLayer.AssetPath: Equatable {}
extension USDLayer.AssetPath: Hashable {}
extension USDLayer.AssetPath: @unchecked Sendable {}
extension USDLayer.AssetPath: _USDKeptAsItself { public static var _cppTypeName: String { "SdfAssetPath" } }

extension USDLayer.PathExpression: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) { self.init(value) }
}

extension USDLayer.PathExpression: CustomStringConvertible {
    public var description: String { text }
}

extension USDLayer.PathExpression: Equatable, Hashable {}
extension USDLayer.PathExpression: @unchecked Sendable {}
extension USDLayer.PathExpression: _USDKeptAsItself { public static var _cppTypeName: String { "SdfPathExpression" } }


/// Numbers as a C++ stream prints them by default: up to six significant digits, in exponent form past them.
enum _CPP {
    static func number(_ value: Double) -> String {
        guard value.isFinite else { return value.isNaN ? "nan" : (value < 0 ? "-inf" : "inf") }
        if value == 0 { return value.sign == .minus ? "-0" : "0" }
        let exponent = Int((abs(value)).log10Floor)
        if exponent < -5 || exponent >= 6 {
            let mantissa = value / pow10(exponent)
            let rounded = trim(fixed(mantissa, decimals: 5))
            // Rounding can carry the mantissa to 10.
            if rounded == "10" || rounded == "-10" { return number(value.sign == .minus ? -pow10(exponent + 1) : pow10(exponent + 1)) }
            return rounded + "e" + (exponent < 0 ? "-" : "+") + (abs(exponent) < 10 ? "0" : "") + String(abs(exponent))
        }
        return trim(fixed(value, decimals: max(0, 5 - exponent)))
    }

    private static func pow10(_ exponent: Int) -> Double {
        var result = 1.0
        for _ in 0..<abs(exponent) { result *= 10 }
        return exponent < 0 ? 1 / result : result
    }

    /// `value` rounded to `decimals` places.
    private static func fixed(_ value: Double, decimals: Int) -> String {
        let scale = pow10(decimals)
        let scaled = (abs(value) * scale).rounded()
        let integer = scaled / scale
        var digits = String(Int64(scaled))
        while digits.count <= decimals { digits = "0" + digits }
        let point = digits.index(digits.endIndex, offsetBy: -decimals)
        let text = decimals == 0 ? digits : digits[..<point] + "." + digits[point...]
        return (value < 0 && integer != 0 || value < 0 && scaled != 0 ? "-" : "") + text
    }

    private static func trim(_ text: String) -> String {
        guard text.contains(".") else { return text }
        var result = Substring(text)
        while result.hasSuffix("0") { result = result.dropLast() }
        if result.hasSuffix(".") { result = result.dropLast() }
        return String(result)
    }
}

private extension Double {
    /// ⌊log₁₀ |self|⌋, for a finite nonzero value.
    var log10Floor: Double {
        var exponent = 0.0
        var magnitude = Swift.abs(self)
        while magnitude >= 10 { magnitude /= 10; exponent += 1 }
        while magnitude < 1 { magnitude *= 10; exponent -= 1 }
        return exponent
    }
}
