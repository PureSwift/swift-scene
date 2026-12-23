public import Foundation

/// Something of a stage that couldn't be drawn, as RealityKit's `USDRenderError`.
public struct USDRenderError: LocalizedError, Sendable {
    public let errorDescription: String?

    init(_ description: String) { errorDescription = description }
}
