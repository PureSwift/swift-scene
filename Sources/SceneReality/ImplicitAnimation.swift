import SceneCore

/// Components that SwiftUI's animations animate when they're changed within one, as RealityKit's
/// `_ImplicitlyAnimatableBuiltinComponent`.
public protocol _ImplicitlyAnimatableBuiltinComponent: Component {}

/// A component part of the way between two.
protocol BlendedComponent: _ImplicitlyAnimatableBuiltinComponent {
    static func blend(_ a: Self, _ b: Self, _ t: Float) -> Self
}

extension BlendedComponent {
    /// Blends what changes smoothly, with the rest as it'll be.
    static func blending(_ a: Self, _ b: Self, _ t: Float, _ values: [(inout Self, Self, Self, Float) -> Void]) -> Self {
        var result = b
        for value in values { value(&result, a, b, t) }
        return result
    }

    static func value<Value: Interpolable>(_ path: WritableKeyPath<Self, Value>) -> (inout Self, Self, Self, Float) -> Void {
        { $0[keyPath: path] = Value.mix($1[keyPath: path], $2[keyPath: path], $3) }
    }

    static func color(_ path: WritableKeyPath<Self, Material.Color>) -> (inout Self, Self, Self, Float) -> Void {
        { result, a, b, t in
            let from = a[keyPath: path].linearRGBA, to = b[keyPath: path].linearRGBA
            result[keyPath: path] = from == to ? b[keyPath: path] : .make(linear: from + (to - from) * t)
        }
    }
}

extension Transform: BlendedComponent {
    static func blend(_ a: Transform, _ b: Transform, _ t: Float) -> Transform { .mix(a, b, t) }
}
extension OpacityComponent: BlendedComponent {
    /// Springs go past either end, where there's no more opacity to have.
    static func blend(_ a: Self, _ b: Self, _ t: Float) -> Self { blending(a, b, min(max(t, 0), 1), [value(\.opacity)]) }
}
extension BillboardComponent: BlendedComponent {
    static func blend(_ a: Self, _ b: Self, _ t: Float) -> Self { blending(a, b, t, [value(\.blendFactor)]) }
}
extension DirectionalLightComponent: BlendedComponent {
    static func blend(_ a: Self, _ b: Self, _ t: Float) -> Self { blending(a, b, t, [value(\.intensity), color(\.color)]) }
}
extension PointLightComponent: BlendedComponent {
    static func blend(_ a: Self, _ b: Self, _ t: Float) -> Self {
        blending(a, b, t, [value(\.intensity), value(\.attenuationRadius), value(\.attenuationFalloffExponent), color(\.color)])
    }
}
extension SpotLightComponent: BlendedComponent {
    static func blend(_ a: Self, _ b: Self, _ t: Float) -> Self {
        blending(a, b, t, [value(\.intensity), value(\.innerAngleInDegrees), value(\.outerAngleInDegrees), value(\.attenuationRadius), color(\.color)])
    }
}
extension ToneMappingComponent: BlendedComponent {
    static func blend(_ a: Self, _ b: Self, _ t: Float) -> Self { blending(a, b, t, [value(\.exposure)]) }
}
extension BloomOptionsComponent: BlendedComponent {
    static func blend(_ a: Self, _ b: Self, _ t: Float) -> Self {
        blending(a, b, t, [value(\.strength), value(\.threshold), value(\.blurRadius)])
    }
}
extension SpatialAudioComponent: BlendedComponent {
    static func blend(_ a: Self, _ b: Self, _ t: Float) -> Self {
        blending(a, b, t, [value(\.gain), value(\.directLevel), value(\.reverbLevel)])
    }
}
extension AmbientAudioComponent: BlendedComponent {
    static func blend(_ a: Self, _ b: Self, _ t: Float) -> Self { blending(a, b, t, [value(\.gain)]) }
}
extension ChannelAudioComponent: BlendedComponent {
    static func blend(_ a: Self, _ b: Self, _ t: Float) -> Self { blending(a, b, t, [value(\.gain)]) }
}
// These change at once, having no one way to be part of the way between two.
extension ModelComponent: _ImplicitlyAnimatableBuiltinComponent {}
extension ParticleEmitterComponent: _ImplicitlyAnimatableBuiltinComponent {}
extension SpotLightComponent.ProjectiveTexture: _ImplicitlyAnimatableBuiltinComponent {}
extension PhysicallyBasedDecalComponent: _ImplicitlyAnimatableBuiltinComponent {}

public extension Entity.ComponentSet {
    subscript<T: Component>(componentType: T.Type, backDeploy: Void = ()) -> T? {
        get { entity.component(componentType) }
        nonmutating set { if let newValue { entity.setComponent(newValue) } else { entity.removeComponent(componentType) } }
    }
}

/// What a closure changed of entities' components, to be shown changing.
@_spi(SceneRealityEngine)
@MainActor
public final class ImplicitChanges {

    private struct Key: Hashable {
        let entity: ObjectIdentifier
        let type: ObjectIdentifier
    }

    private var changes: [Key: (Float) -> Void] = [:]

    /// What's changing now; nil outside a closure whose changes are wanted.
    static var recording: ImplicitChanges?

    /// The latest to change each component: an earlier one's finished with it.
    private static var owners: [Key: ImplicitChanges] = [:]

    /// Runs a closure, and puts back what it changed to show it changing.
    public init(_ body: () -> Void) {
        let outer = Self.recording
        Self.recording = self
        body()
        Self.recording = outer
        for key in changes.keys { Self.owners[key] = self }
        show(0)
    }

    public var isEmpty: Bool { changes.isEmpty }

    /// Notes a component's value before it's changed, the first time.
    func willChange<T: Component>(_ type: T.Type, of entity: Entity) {
        let key = Key(entity: ObjectIdentifier(entity), type: ObjectIdentifier(type))
        guard changes[key] == nil, let blended = type as? any BlendedComponent.Type else { return }
        func note<B: BlendedComponent>(_ type: B.Type) {
            guard let before = entity.component(type) as? B else { return }
            var after: B?
            changes[key] = { [weak entity] t in
                guard let entity else { return }
                if after == nil { after = entity.component(type) as? B }
                guard let after else { return }
                entity.setComponent(t == 1 ? after : B.blend(before, after, t))
            }
        }
        note(blended)
    }

    /// Shows the changes so far along: 0 for before them, 1 for after; springs go past.
    public func show(_ progress: Float) {
        for (key, change) in changes where Self.owners[key] === self { change(progress) }
    }

    /// Leaves everything as the closure did.
    public func finish() {
        show(1)
        for key in changes.keys where Self.owners[key] === self { Self.owners[key] = nil }
        changes = [:]
    }
}
