// How entities sit in the room around a headset. They're kept: there's no room here to blend with or dock in.

/// How an entity mixes with what's really there, as RealityKit's `EnvironmentBlendingComponent`.
public struct EnvironmentBlendingComponent: Component, Equatable, Sendable {

    public enum EnvironmentType: Hashable, Sendable {
        case surroundings
    }

    public struct BlendingMode: Hashable, Sendable {
        let occluder: EnvironmentType?
        public static var `default`: BlendingMode { BlendingMode(occluder: nil) }
        /// Hidden by what's really in front of it.
        public static func occluded(by environmentType: EnvironmentType) -> BlendingMode { BlendingMode(occluder: environmentType) }
    }

    public var preferredBlendingMode: BlendingMode

    public init() {
        self.init(preferredBlendingMode: .default)
    }

    public init(preferredBlendingMode: BlendingMode) {
        self.preferredBlendingMode = preferredBlendingMode
    }
}

/// Where a video docks in an immersive space, as RealityKit's `DockingRegionComponent`.
public struct DockingRegionComponent: Component, Sendable {

    /// In metres; its height is as a screen of 2.4 to 1 that wide.
    public var width: Float = 1

    public init() {}
}
