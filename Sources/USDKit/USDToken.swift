#if !canImport(Darwin)

/// An interned, efficiently compared string that names prims, properties, and other scene-description identifiers.
public struct USDToken: Hashable, Sendable, Comparable, ExpressibleByStringLiteral, CustomStringConvertible {
    public let string: String

    public init(_ string: String) { self.string = string }
    public init(stringLiteral value: String) { string = value }

    public var description: String { string }
    public var isEmpty: Bool { string.isEmpty }

    public static func < (lhs: USDToken, rhs: USDToken) -> Bool { lhs.string < rhs.string }

    /// The `:`-separated components of a namespaced name, such as `xformOp:translate`.
    public var namespaceComponents: [String] {
        string.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
    }

    /// The token without its first namespace component.
    public func strippingLeadingNamespace() -> USDToken {
        guard let colon = string.firstIndex(of: ":") else { return self }
        return USDToken(String(string[string.index(after: colon)...]))
    }

    /// The token without `prefix` and the colon after it, or the token itself if it does not start with them.
    public func strippingNamespacePrefix(_ prefix: USDToken) -> USDToken {
        let lead = prefix.string + ":"
        return string.hasPrefix(lead) ? USDToken(String(string.dropFirst(lead.count))) : self
    }

    /// Whether the text is an identifier: a letter or underscore, then letters, digits and underscores, with
    /// `:`-separated components when `namespaced`.
    public static func isValidIdentifier(_ text: String, namespaced: Bool) -> Bool {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard !text.isEmpty, namespaced || parts.count == 1 else { return false }
        return parts.allSatisfy { part in
            guard let first = part.first, first == "_" || first.isLetter else { return false }
            return part.allSatisfy { $0 == "_" || $0.isLetter || $0.isNumber }
        }
    }
}

#endif
