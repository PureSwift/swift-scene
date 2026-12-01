/// A name for a prim, property or other scene-description identifier, compared as a string (`TfToken`).
public struct USDToken: Sendable {
    public let string: String

    public init() { string = "" }
    public init(_ name: String) { string = name }

    public var isEmpty: Bool { string.isEmpty }
}

extension USDToken: Equatable, Hashable {}

extension USDToken: Comparable {
    public static func < (lhs: USDToken, rhs: USDToken) -> Bool { lhs.string < rhs.string }
}

extension USDToken: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) { string = value }
}

extension USDToken: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String { string }
    public var debugDescription: String { "USDToken(\"\(string)\")" }
}

extension USDToken: Codable {
    public init(from decoder: any Decoder) throws { string = try decoder.singleValueContainer().decode(String.self) }
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(string)
    }
}

extension USDToken {
    /// The `:`-separated components of a namespaced name, such as `xformOp:translate`.
    public var namespaceComponents: [USDToken] {
        string.split(separator: ":", omittingEmptySubsequences: false).map { USDToken(String($0)) }
    }

    /// The components joined with `:`.
    public init(namespaceComponents: [USDToken]) { string = namespaceComponents.map(\.string).joined(separator: ":") }

    /// The token without its first namespace component.
    public func strippingLeadingNamespace() -> USDToken {
        guard let colon = string.firstIndex(of: ":") else { return self }
        return USDToken(String(string[string.index(after: colon)...]))
    }

    /// The token without `prefix` and the colon after it, or nil if it does not start with them.
    public func strippingNamespacePrefix(_ prefix: USDToken) -> USDToken? {
        let lead = prefix.string + ":"
        return string.hasPrefix(lead) ? USDToken(String(string.dropFirst(lead.count))) : nil
    }

    /// Whether the text is an identifier: a letter or underscore, then letters, digits and underscores, with
    /// `:`-separated components when `namespaced`.
    public static func isValidIdentifier(_ name: String, namespaced: Bool = false) -> Bool {
        let parts = name.split(separator: ":", omittingEmptySubsequences: false)
        guard !name.isEmpty, namespaced || parts.count == 1 else { return false }
        return parts.allSatisfy { part in
            guard let first = part.first, first == "_" || first.isLetter else { return false }
            return part.allSatisfy { $0 == "_" || $0.isLetter || $0.isNumber }
        }
    }
}
