#if !canImport(Darwin)

/// A single transform applied to a prim, such as a translation, rotation, scale, or matrix.
///
/// Stub: prims have no transform operations, so none are ever created by the framework.
public struct USDTransformOperation: Sendable {
    /// The operation's attribute name, such as `xformOp:translate`.
    public let name: USDToken

    public init(name: USDToken) { self.name = name }

    /// The time samples authored within an interval.
    public func timeSamples(in range: ClosedRange<USDStage.TimeCode>) -> [USDStage.TimeCode] { [] }

    /// The transformation matrix at a time. Stub: the identity.
    public func transform(at time: USDStage.TimeCode) -> USDValue.Matrix4d { USDValue.Matrix4d() }
}

#endif
