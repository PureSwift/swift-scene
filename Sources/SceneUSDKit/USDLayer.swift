#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif


/// A single USD document that stores scene description in a file or in memory.
///
/// Stub: layers are never loaded or saved; every spec lookup finds nothing.
public struct USDLayer: Sendable {
    /// The layer's registry key: a file path, URL or anonymous identifier.
    public let identifier: String

    init(identifier: String) { self.identifier = identifier }

    /// Creates an anonymous, in-memory layer.
    public init(displayName: String? = nil) throws {
        throw USDKitError.unimplemented("USDLayer.init(displayName:)")
    }

    /// Returns an already-loaded layer, or opens it from its resolved asset path.
    public static func open(_ identifier: String, options: OpenOptions = []) throws -> USDLayer {
        throw USDKitError.unimplemented("USDLayer.open(_:options:)")
    }

    /// Returns an already-loaded layer from the registry, without any disk I/O.
    public static func find(identifier: String) -> USDLayer? { nil }

    // MARK: State

    public var resolvedPath: String? { nil }
    public var isDirty: Bool { false }
    public var isAnonymous: Bool { false }
    public var isMuted: Bool { false }

    /// Sublayer paths, strongest first.
    public var subLayerPaths: [AssetPath] {
        get { [] }
        nonmutating set {}
    }

    /// The prim referenced when this layer is referenced without a target prim path.
    public var defaultPrim: USDToken? {
        get { nil }
        nonmutating set {}
    }

    // MARK: Saving and reloading

    public func save() throws { throw USDKitError.unimplemented("USDLayer.save()") }
    public func reload() throws { throw USDKitError.unimplemented("USDLayer.reload()") }
    public func clear() {}
    public func export(to url: URL) throws { throw USDKitError.unimplemented("USDLayer.export(to:)") }

    // MARK: Accessing scene description by path

    public func prim(at path: Path) -> USDPrim.Spec? { nil }
    public func property(at path: Path) -> USDPrim.Property.Spec? { nil }
    public func attribute(at path: Path) -> USDPrim.Attribute.Spec? { nil }
    public func relationship(at path: Path) -> USDPrim.Relationship.Spec? { nil }
    public func spec(at path: Path) -> Spec? { nil }
    public func specType(at path: Path) -> SpecType? { nil }

    /// Walks the spec tree rooted at `path`, calling `body` for each spec's path.
    public func traverse(at path: Path, _ body: (Path) -> Void) {}

    // MARK: Time samples

    public var allTimeSamples: [TimeCode] { [] }
    public func timeSamples(at path: Path) -> [TimeCode] { [] }
    public func timeSample(at path: Path, time: TimeCode) -> USDValue? { nil }
    public func setTimeSample<T: USDValueProtocol>(at path: Path, time: TimeCode, value: T) {}
    public func eraseTimeSample(at path: Path, time: TimeCode) {}

    // MARK: Options

    /// Options for opening a layer.
    public struct OpenOptions: OptionSet, ExpressibleByArrayLiteral, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        /// Creates a new layer instead of opening one, overwriting any file at the identifier.
        public static let createNew = OpenOptions(rawValue: 1)
    }

    /// A permission level: who may see or author a spec.
    public enum Permission: Sendable { case `public`, restricted, `private` }

    /// The kind of spec stored at a path in a layer.
    /// Unverified: the cases are the obvious ones, not read from Apple's documentation.
    public enum SpecType: Sendable { case pseudoRoot, prim, attribute, relationship, variantSet, variant }

    /// A handle to a single spec stored in a layer.
    public struct Spec: Sendable {
        public let layer: USDLayer
        public let path: Path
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

    // MARK: Paths

    /// A path within a USD scene hierarchy: prims separated by `/`, properties after `.`.
    public struct Path: Hashable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
        public let text: String

        public enum Kind: Sendable { case empty, absoluteRoot, prim, property, primVariantSelection, target }

        /// A path from text, trapping if it is invalid, as a string literal does.
        public init(stringLiteral value: String) {
            guard Path(validating: value) != nil else { preconditionFailure("Invalid USD path: \(value)") }
            text = value
        }

        /// A path from text, or nil if it is not a valid path.
        public init?(validating string: String) {
            guard string.isEmpty || Path.isValid(string) else { return nil }
            text = string
        }

        private init(unchecked text: String) { self.text = text }

        public static let absoluteRoot = Path(unchecked: "/")
        public static let empty = Path(unchecked: "")

        public var description: String { text }
        public var isAbsolute: Bool { text.hasPrefix("/") }
        public var isRootPrim: Bool { kind == .prim && text.hasPrefix("/") && text.dropFirst().firstIndex(of: "/") == nil }
        public var isPrimProperty: Bool { kind == .property }
        public var isNamespacedProperty: Bool { kind == .property && propertyName?.contains(":") == true }

        public var kind: Kind {
            if text.isEmpty { return .empty }
            if text == "/" { return .absoluteRoot }
            if text.hasSuffix("]") { return .target }
            if text.hasSuffix("}") { return .primVariantSelection }
            return propertyName == nil ? .prim : .property
        }

        private var propertyName: Substring? {
            let slash = text.lastIndex(of: "/") ?? text.startIndex
            guard let dot = text[slash...].firstIndex(of: ".") else { return nil }
            return text[text.index(after: dot)...]
        }

        /// The path with its last element removed, or nil for the root and the empty path.
        public var parent: Path? {
            switch kind {
            case .empty, .absoluteRoot: return nil
            case .property: return Path(unchecked: String(text[..<text.lastIndex(of: ".")!]))
            case .target: return Path(unchecked: String(text[..<text.lastIndex(of: "[")!]))
            case .primVariantSelection: return Path(unchecked: String(text[..<text.lastIndex(of: "{")!]))
            case .prim:
                let slash = text.lastIndex(of: "/")!
                return slash == text.startIndex ? .absoluteRoot : Path(unchecked: String(text[..<slash]))
            }
        }

        /// The path and its ancestors, nearest first, ending at the root.
        public var ancestors: [Path] {
            var result: [Path] = []
            var current = parent
            while let path = current { result.append(path); current = path.parent }
            return result
        }

        /// The prim that owns the object at this path.
        public var primPath: Path {
            var current = self
            while current.kind == .property || current.kind == .target, let parent = current.parent { current = parent }
            return current
        }

        public func appending(child name: USDToken) -> Path {
            Path(unchecked: text == "/" ? "/" + name.string : text + "/" + name.string)
        }

        public func appending(property name: USDToken) -> Path { Path(unchecked: text + "." + name.string) }

        public func appending(variantSet: USDToken, variant: USDToken) -> Path {
            Path(unchecked: text + "{" + variantSet.string + "=" + variant.string + "}")
        }

        /// Whether `prefix` is this path or one of its ancestors.
        public func hasPrefix(_ prefix: Path) -> Bool {
            guard !prefix.text.isEmpty, !text.isEmpty else { return false }
            if text == prefix.text || prefix.text == "/" { return true }
            return ["/", ".", "{", "["].contains { text.hasPrefix(prefix.text + $0) }
        }

        /// The longest path that both paths start with.
        public func commonPrefix(with other: Path) -> Path {
            guard isAbsolute, other.isAbsolute else { return .empty }
            var shared: [Substring] = []
            for (a, b) in zip(text.split(separator: "/"), other.text.split(separator: "/")) {
                guard a == b else { break }
                shared.append(a)
            }
            return Path(unchecked: shared.isEmpty ? "/" : "/" + shared.joined(separator: "/"))
        }

        /// The path without any variant selections.
        public func strippingAllVariantSelections() -> Path {
            var result = ""
            var depth = 0
            for character in text {
                if character == "{" { depth += 1 } else if character == "}" { depth -= 1 } else if depth == 0 { result.append(character) }
            }
            return Path(unchecked: result)
        }

        private static func isValid(_ text: String) -> Bool {
            guard !text.contains(where: { $0.isWhitespace }) else { return false }
            return text.hasPrefix("/") && !text.hasSuffix("/") || text == "/"
        }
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

extension USDLayer.Path: _USDKeptAsItself { public static var _cppTypeName: String { "SdfPath" } }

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
