#if !canImport(Darwin)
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

    /// A point in time for layer-level time samples.
    public struct TimeCode: Hashable, Comparable, Sendable, ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral {
        public var value: Double
        public init(_ value: Double) { self.value = value }
        public init(floatLiteral value: Double) { self.value = value }
        public init(integerLiteral value: Int) { self.value = Double(value) }
        public static let `default` = TimeCode(0)
        public static func < (lhs: TimeCode, rhs: TimeCode) -> Bool { lhs.value < rhs.value }
    }

    /// A time-axis remap, applied to the animation a reference or payload brings in.
    public struct TimeOffset: Hashable, Sendable {
        public var offset: Double
        public var scale: Double
        public init(offset: Double = 0, scale: Double = 1) {
            self.offset = offset
            self.scale = scale
        }
        public static let identity = TimeOffset()
    }

    // MARK: Assets

    /// An asset path: as authored, and after resolution.
    public struct AssetPath: Hashable, Sendable, ExpressibleByStringLiteral, USDValueProtocol {
        public var authoredPath: String
        public var resolvedPath: String
        public init(_ authoredPath: String, resolvedPath: String = "") {
            self.authoredPath = authoredPath
            self.resolvedPath = resolvedPath
        }
        public init(stringLiteral value: String) { self.init(value) }
    }

    // MARK: Paths

    /// A path within a USD scene hierarchy: prims separated by `/`, properties after `.`.
    public struct Path: Hashable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible, USDValueProtocol {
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

    /// A boolean expression over path patterns for selecting sets of prims.
    /// Stub: only the documented constants are declared.
    public struct PathExpression: Hashable, Sendable {
        private let pattern: String
        public static let everything = PathExpression(pattern: "//")
        public static let everyDescendant = PathExpression(pattern: "/...")
        public static let nothing = PathExpression(pattern: "")
    }
}

#endif
