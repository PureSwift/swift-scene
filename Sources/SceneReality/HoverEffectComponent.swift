import Foundation
import SceneCore

/// Shows that a pointer is over an entity, as RealityKit's `HoverEffectComponent`. It needs an `InputTargetComponent` and
/// a collision shape, and shows on the entity and all below it, or on all of a group's.
///
/// `ARView` follows the pointer on a Mac; anywhere else, tell it with `ARView.pointerMoved(to:)`. How bright an effect
/// is and how far its spot of light reaches are swift-scene's own, as RealityKit gives no figures.
public struct HoverEffectComponent: Component {

    /// How an effect's light mixes with a surface that can be seen through.
    public enum OpacityFunction: Hashable, Sendable {
        /// As bright whatever the surface's opacity.
        case full
        /// Only as much as the surface hides.
        case mask
        /// The surface's colour turning to the effect's, rather than brightening.
        case blend
    }

    /// Light where the pointer is.
    public struct SpotlightHoverEffectStyle: Equatable, @unchecked Sendable {
        public static let `default` = SpotlightHoverEffectStyle()
        public var color: Material.Color
        public var strength: Float
        public var opacityFunction: OpacityFunction

        public init(color: Material.Color? = nil, strength: Float = 1.0) {
            self.init(color: color, strength: strength, opacityFunction: .full)
        }

        public init(color: Material.Color? = nil, strength: Float = 1.0, opacityFunction: OpacityFunction) {
            self.color = color ?? .white
            self.strength = strength
            self.opacityFunction = opacityFunction
        }
    }

    /// Light all over.
    public struct HighlightHoverEffectStyle: Equatable, @unchecked Sendable {
        public static let `default` = HighlightHoverEffectStyle()
        public var color: Material.Color
        public var strength: Float
        public var opacityFunction: OpacityFunction

        public init(color: Material.Color? = nil, strength: Float = 1.0) {
            self.init(color: color, strength: strength, opacityFunction: .full)
        }

        public init(color: Material.Color? = nil, strength: Float = 1.0, opacityFunction: OpacityFunction) {
            self.color = color ?? .white
            self.strength = strength
            self.opacityFunction = opacityFunction
        }
    }

    /// How long a shader graph's hover state takes to come and go. Kept: shader graphs here have no node that reads it.
    public struct ShaderHoverEffectInputs: Equatable, @unchecked Sendable {
        public static let `default` = ShaderHoverEffectInputs(fadeInDuration: 0.2, fadeOutDuration: 0.1)
        public var fadeInDuration: TimeInterval
        public var fadeOutDuration: TimeInterval

        public init(fadeInDuration: TimeInterval, fadeOutDuration: TimeInterval) {
            self.fadeInDuration = fadeInDuration
            self.fadeOutDuration = fadeOutDuration
        }
    }

    /// Entities that show their effects together.
    public struct GroupID: Hashable, Sendable {
        private let id = UUID()

        public init() {}
    }

    public struct HoverEffect {
        enum Kind {
            case spotlight(SpotlightHoverEffectStyle)
            case highlight(HighlightHoverEffectStyle)
            case shader(ShaderHoverEffectInputs)
        }

        let kind: Kind
        public var groupID: GroupID?

        public static func spotlight(_ style: SpotlightHoverEffectStyle) -> HoverEffect { HoverEffect(kind: .spotlight(style)) }
        public static func highlight(_ style: HighlightHoverEffectStyle) -> HoverEffect { HoverEffect(kind: .highlight(style)) }
        public static func shader(_ inputs: ShaderHoverEffectInputs) -> HoverEffect { HoverEffect(kind: .shader(inputs)) }

        public static func spotlight(_ style: SpotlightHoverEffectStyle, groupID: GroupID) -> HoverEffect {
            HoverEffect(kind: .spotlight(style), groupID: groupID)
        }
        public static func highlight(_ style: HighlightHoverEffectStyle, groupID: GroupID) -> HoverEffect {
            HoverEffect(kind: .highlight(style), groupID: groupID)
        }
        public static func shader(_ inputs: ShaderHoverEffectInputs, groupID: GroupID) -> HoverEffect {
            HoverEffect(kind: .shader(inputs), groupID: groupID)
        }

        var fades: (in: TimeInterval, out: TimeInterval) {
            if case .shader(let inputs) = kind { return (inputs.fadeInDuration, inputs.fadeOutDuration) }
            return (ShaderHoverEffectInputs.default.fadeInDuration, ShaderHoverEffectInputs.default.fadeOutDuration)
        }
    }

    public var hoverEffect: HoverEffect

    /// A spotlight.
    public init() {
        self.init(.spotlight(.default))
    }

    public init(_ hoverEffect: HoverEffect) {
        self.hoverEffect = hoverEffect
    }
}

/// An effect as it's drawn.
struct HoverLight {
    let effect: HoverEffectComponent.HoverEffect
    /// 0 to 1, as it comes and goes.
    let amount: Float
    /// Where the pointer is, in world space.
    let point: SIMD3<Float>
    /// How far a spotlight reaches.
    let reach: Float

    /// A material with the light on it. One with a fragment shader of its own is drawn without.
    func lit(_ material: MaterialDescriptor) -> MaterialDescriptor {
        let color: Material.Color, strength: Float, function: HoverEffectComponent.OpacityFunction, isSpot: Bool
        switch effect.kind {
        case .shader: return material
        case .highlight(let style): (color, strength, function, isSpot) = (style.color, style.strength * 0.25, style.opacityFunction, false)
        case .spotlight(let style): (color, strength, function, isSpot) = (style.color, style.strength * 0.5, style.opacityFunction, true)
        }
        guard material.shaderModifiers[.fragment] == nil else { return material }
        var material = material
        let mix = switch function {
        case .full: "_output.color.rgb += hover_color * glow;"
        case .mask: "_output.color.rgb += hover_color * glow * _output.color.a;"
        case .blend: "_output.color.rgb = mix(_output.color.rgb, hover_color, min(glow, 1.0));"
        }
        material.shaderModifiers[.fragment] = """
        #pragma arguments
        vec3 hover_color;
        vec3 hover_point;
        float hover_strength;
        float hover_reach;
        #pragma body
        float glow = hover_strength;
        if (hover_reach > 0.0) glow *= 1.0 - smoothstep(0.0, 1.0, length(v_worldPosition - hover_point) / hover_reach);
        \(mix)
        """
        material.shaderUniforms["hover_color"] = .vector3(color.linearRGBA.xyz)
        material.shaderUniforms["hover_point"] = .vector3(point)
        material.shaderUniforms["hover_strength"] = .float(strength * amount)
        material.shaderUniforms["hover_reach"] = .float(isSpot ? reach : 0)
        return material
    }
}

/// What a pointer is over in a scene, and how far effects have come.
struct Hovering {
    weak var entity: Entity?
    var point = SIMD3<Float>.zero
    var reach: Float = 0
    /// By entity with a `HoverEffectComponent`.
    var amounts: [Entity: Float] = [:]

    /// The entity with the effect a pointer over an entity shows: itself, or the nearest above it.
    @MainActor
    static func owner(_ entity: Entity?) -> Entity? {
        guard let entity, entity.takesInput(.indirect) else { return nil }
        var next: Entity? = entity
        while let entity = next, !entity.hasComponent(HoverEffectComponent.self) { next = entity.parent }
        return next
    }
}

extension Entity {

    /// Whether input of a kind reaches it, by the nearest `InputTargetComponent` at or above it. None does without one.
    @_spi(SceneRealityEngine)
    public func takesInput(_ type: InputTargetComponent.InputType) -> Bool {
        if let input = components[InputTargetComponent.self] { return input.isEnabled && !input.allowedInputTypes.isDisjoint(with: type) }
        return parent?.takesInput(type) ?? false
    }
}

extension Scene {

    /// Brings effects up on what the pointer's over, and down on what it's left.
    func advanceHovering(by deltaTime: TimeInterval) {
        guard hovering.entity != nil || !hovering.amounts.isEmpty else { return }
        var shown: Set<Entity> = []
        if let owner = Hovering.owner(hovering.entity), owner.isActive {
            shown.insert(owner)
            if let group = owner.components[HoverEffectComponent.self]?.hoverEffect.groupID {
                for entity in performQuery(EntityQuery(where: .has(HoverEffectComponent.self)))
                where entity.components[HoverEffectComponent.self]?.hoverEffect.groupID == group { shown.insert(entity) }
            }
        }
        for entity in shown.union(hovering.amounts.keys) {
            guard let fades = entity.components[HoverEffectComponent.self]?.hoverEffect.fades else {
                hovering.amounts[entity] = nil
                continue
            }
            let isShown = shown.contains(entity), duration = isShown ? fades.in : fades.out
            let step = duration > 0 ? Float(deltaTime / duration) : 1
            let amount = min(max((hovering.amounts[entity] ?? 0) + (isShown ? step : -step), 0), 1)
            hovering.amounts[entity] = amount > 0 || isShown ? amount : nil
        }
    }

    /// An entity's own effect, as it's drawn now.
    func hoverLight(of entity: Entity) -> HoverLight? {
        guard let amount = hovering.amounts[entity], amount > 0, let effect = entity.components[HoverEffectComponent.self]?.hoverEffect else { return nil }
        return HoverLight(effect: effect, amount: amount, point: hovering.point, reach: hovering.reach)
    }
}

extension ARView {

    /// Finds the nearest entity with a collision shape under a point, and where; what simulates physics sets it.
    @_spi(SceneRealityEngine) public static var pick: ((ARView, CGPoint) -> (entity: Entity, point: SIMD3<Float>)?)?

    /// Tells the view where the pointer is, in its points, or nil for out of it, for entities with a
    /// `HoverEffectComponent` to show. On a Mac the view sees for itself.
    public func pointerMoved(to point: CGPoint?) {
        guard let point, let hit = Self.pick?(self, point) else {
            scene.hovering.entity = nil
            return
        }
        scene.hovering.entity = hit.entity
        scene.hovering.point = hit.point
        // A tenth of the distance it's seen from looks as big from anywhere.
        scene.hovering.reach = max((hit.point - cameraTransform.translation).length * 0.1, 1e-4)
    }
}
