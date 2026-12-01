/// What USDKit reports for work that is not implemented yet.
public enum USDKitError: Error, Equatable, Sendable {
    /// The named API is declared, but has no implementation.
    case unimplemented(String)
}
