// A source-compatible stand-in for Apple's USDKit framework, for platforms that don't ship it.
//
// The API mirrors the documentation of USDKit in the macOS SDK: USDLayer, USDStage and USDPrim, with USDToken,
// USDValue, USDTransformOperation and the types they use. Everything here is a stub. Values that are pure
// vocabulary (tokens, paths, vectors, time codes) work; anything that would read, compose, author or write USD
// throws `USDKitError.unimplemented`, or, where the API cannot throw, returns an invalid or empty handle, as
// USDKit itself does for a missing object. `SceneUSD` holds the pure-Swift reader and composer a later
// implementation would sit on.
//
// On Apple platforms this module is empty: `import USDKit` there is Apple's framework.
#if !canImport(Darwin)

/// What the stubs report for work that is not implemented yet.
public enum USDKitError: Error, Equatable, Sendable {
    /// The named API is declared, but has no implementation.
    case unimplemented(String)
}

#endif
