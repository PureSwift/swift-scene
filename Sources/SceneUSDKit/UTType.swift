#if canImport(UniformTypeIdentifiers)
@_exported import UniformTypeIdentifiers
#else
/// A uniform type identifier, as UniformTypeIdentifiers' `UTType` names file types, for platforms without that
/// framework: enough to name USD's types.
public struct UTType: Hashable, Sendable, CustomStringConvertible {
    public let identifier: String
    /// The type's file name extension.
    public let preferredFilenameExtension: String?

    public init?(_ identifier: String) {
        guard let known = Self.known.first(where: { $0.identifier == identifier }) else { return nil }
        self = known
    }

    public init?(filenameExtension: String) {
        guard let known = Self.known.first(where: { $0.preferredFilenameExtension == filenameExtension.lowercased() }) else { return nil }
        self = known
    }

    private init(identifier: String, extension: String) {
        self.identifier = identifier
        preferredFilenameExtension = `extension`
    }

    public var description: String { identifier }

    /// Universal Scene Description, text or Crate.
    public static let usd = UTType(identifier: "com.pixar.universal-scene-description", extension: "usd")
    /// A Universal Scene Description package.
    public static let usdz = UTType(identifier: "com.pixar.universal-scene-description-mobile", extension: "usdz")

    private static let known: [UTType] = [
        usd, usdz,
        UTType(identifier: "com.pixar.universal-scene-description-ascii", extension: "usda"),
        UTType(identifier: "com.pixar.universal-scene-description-crate", extension: "usdc"),
    ]
}
#endif
