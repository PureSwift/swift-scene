import SceneCore

/// An environment that lights the entities that receive it, as RealityKit's `ImageBasedLightComponent`: its
/// entity is the light, and entities with an `ImageBasedLightReceiverComponent` naming it are lit by it, in place of
/// the view's environment. A blend of two environments mixes their light.
public struct ImageBasedLightComponent: Component, Equatable {

    /// Whether they light by the same environments, the same way.
    public static func == (lhs: Self, rhs: Self) -> Bool {
        guard lhs.intensityExponent == rhs.intensityExponent, lhs.inheritsRotation == rhs.inheritsRotation else { return false }
        return switch (lhs.source, rhs.source) {
        case (.none, .none): true
        case (.single(let a), .single(let b)): a === b
        case (.blend(let a, let b, let blend), .blend(let c, let d, let other)): a === c && b === d && blend == other
        default: false
        }
    }

    public enum Source {
        case none
        case single(EnvironmentResource)
        /// Two environments and how far from the first toward the second, 0 to 1.
        case blend(EnvironmentResource, EnvironmentResource, Float)
    }

    public var source: Source

    /// The light is scaled by 2 to this power.
    public var intensityExponent: Float

    /// Whether the environment turns with its entity; otherwise it stays as the world's axes are.
    public var inheritsRotation: Bool = false

    public init(source: Source, intensityExponent: Float = 0) {
        self.source = source
        self.intensityExponent = intensityExponent
    }

    /// The environment it gives, turned as its entity is when it inherits rotation.
    @MainActor
    func lighting(of entity: Entity) -> EnvironmentLighting? {
        let rotation = inheritsRotation ? entity.orientation(relativeTo: nil) : .identity
        let intensity = Elementary.pow(2, intensityExponent)
        switch source {
        case .none:
            return nil
        case .single(let single):
            return EnvironmentLighting(map: single.map, intensity: intensity, rotation: rotation)
        case .blend(let first, let second, let blend):
            let blend = min(max(blend, 0), 1)
            // At either end, only that map: nothing to mix.
            if blend == 0 { return EnvironmentLighting(map: first.map, intensity: intensity, rotation: rotation) }
            if blend == 1 { return EnvironmentLighting(map: second.map, intensity: intensity, rotation: rotation) }
            return EnvironmentLighting(map: first.map, intensity: intensity, rotation: rotation,
                                       blendedMap: second.map, blend: blend)
        }
    }
}

/// Lights an entity, and those below it that don't name their own, by an image-based light, as RealityKit's
/// `ImageBasedLightReceiverComponent`.
public struct ImageBasedLightReceiverComponent: Component, Equatable {

    /// The entity whose `ImageBasedLightComponent` lights this one.
    public var imageBasedLight: Entity

    public init(imageBasedLight: Entity) {
        self.imageBasedLight = imageBasedLight
    }
}
