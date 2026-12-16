import Foundation
import SceneCore

// The actions RealityKit comes with.

// MARK: - Values

/// Takes a value from one to another, as RealityKit's `FromToByAction`. Without `from` it starts from what its target
/// holds.
public struct FromToByAction<Value: AnimatableData>: EntityAction, Codable, PerformedAction {
    public typealias EventParameterType = Never

    /// Whose space an action's transforms are in.
    public enum TransformMode: Equatable, Codable, Sendable {
        /// The entity's parent's.
        case parent
        /// The entity's own, as the action starts.
        case local
        /// The scene's.
        case scene
        case relative(to: ActionEntityResolution)

        public static var `default`: TransformMode { .scene }
    }

    public enum DecodingErrors: Error, Hashable, Sendable {
        case unsupportedValueType
    }

    public let from: Value?
    public let to: Value?
    public let by: Value?
    public var timingFunction: AnimationTimingFunction
    public var isAdditive: Bool
    public var isReversible: Bool { true }
    public let animatedValueType: (any AnimatableData.Type)? = Value.self

    let transformMode: TransformMode

    init(_ from: Value?, _ to: Value?, _ by: Value?, _ mode: TransformMode, _ timing: AnimationTimingFunction,
         _ isAdditive: Bool) {
        self.from = from
        self.to = to
        self.by = by
        transformMode = mode
        timingFunction = timing
        self.isAdditive = isAdditive
    }

    public init(from: Value? = nil, to: Value, timing: AnimationTimingFunction = .linear, isAdditive: Bool = false) {
        self.init(from, to, nil, .default, timing, isAdditive)
    }

    public init(from: Value, timing: AnimationTimingFunction = .linear, isAdditive: Bool = false) {
        self.init(from, nil, nil, .default, timing, isAdditive)
    }

    public init(from: Value? = nil, by: Value, timing: AnimationTimingFunction = .linear, isAdditive: Bool = false) {
        self.init(from, nil, by, .default, timing, isAdditive)
    }

    public init(to: Value, by: Value, timing: AnimationTimingFunction = .linear, isAdditive: Bool = false) {
        self.init(nil, to, by, .default, timing, isAdditive)
    }

    private enum CodingKeys: String, CodingKey {
        case from, to, by, timingFunction, transformMode, isAdditive
    }

    public init(from decoder: any Decoder) throws {
        guard let type = Value.self as? any Decodable.Type else { throw DecodingErrors.unsupportedValueType }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func value<V: Decodable>(_ type: V.Type, _ key: CodingKeys) throws -> Value? {
            try container.decodeIfPresent(type, forKey: key) as? Value
        }
        self.init(try value(type, .from), try value(type, .to), try value(type, .by),
                  try container.decodeIfPresent(TransformMode.self, forKey: .transformMode) ?? .default,
                  try container.decode(AnimationTimingFunction.self, forKey: .timingFunction),
                  try container.decode(Bool.self, forKey: .isAdditive))
    }

    public func encode(to encoder: any Encoder) throws {
        guard Value.self is any Encodable.Type else { throw DecodingErrors.unsupportedValueType }
        var container = encoder.container(keyedBy: CodingKeys.self)
        for (value, key) in [(from, CodingKeys.from), (to, .to), (by, .by)] {
            if let value = value as? any Encodable { try container.encode(value, forKey: key) }
        }
        try container.encode(timingFunction, forKey: .timingFunction)
        try container.encode(transformMode, forKey: .transformMode)
        try container.encode(isAdditive, forKey: .isAdditive)
    }

    func perform(_ performance: ActionPerformance) -> ActionRun? {
        guard let target = performance.target else { return nil }
        if let action = self as? FromToByAction<Transform> { return action.move(target.entity, target.kind, performance) }
        guard let type = Value.self as? any Interpolable.Type else { return nil }
        func play<V: Interpolable>(_ type: V.Type) -> ActionRun? {
            guard let base = V.read(target.kind, on: target.entity) ?? (from ?? to ?? by) as? V else { return nil }
            let start = from as? V ?? (to as? V).flatMap { end in (by as? V).map { V.difference(from: $0, to: end) } } ?? base
            let end = to as? V ?? (by as? V).map { V.add(start, $0) } ?? base
            return ActionRun(update: { progress, output in
                let value = V.mix(start, end, timingFunction.progress(progress))
                output.write(isAdditive ? V.add(base, value) : value, to: target.kind, on: target.entity)
            })
        }
        return play(type)
    }
}

public extension FromToByAction where Value == Transform {

    /// Whose space its transforms are in.
    var mode: FromToByAction<Transform>.TransformMode? { transformMode }

    init(from: Value? = nil, to: Value, mode: TransformMode = .default, timing: AnimationTimingFunction = .linear,
         isAdditive: Bool = false) {
        self.init(from, to, nil, mode, timing, isAdditive)
    }

    init(from: Value, by: Value? = nil, mode: TransformMode = .default, timing: AnimationTimingFunction = .linear,
         isAdditive: Bool = false) {
        self.init(from, nil, by, mode, timing, isAdditive)
    }

    init(to: Value, by: Value, mode: TransformMode = .default, timing: AnimationTimingFunction = .linear,
         isAdditive: Bool = false) {
        self.init(nil, to, by, mode, timing, isAdditive)
    }

    /// Moves it by a transform of its own space.
    init(by: Value, timing: AnimationTimingFunction = .linear, isAdditive: Bool = false) {
        self.init(nil, nil, by, .local, timing, isAdditive)
    }
}

private extension FromToByAction where Value == Transform {

    @MainActor
    func move(_ entity: Entity, _ kind: ResolvedBindTarget, _ performance: ActionPerformance) -> ActionRun? {
        guard let base = Transform.read(kind, on: entity) else { return nil }
        let other: Entity?
        switch transformMode {
        case .relative(let resolution): other = resolution.resolve(from: performance.entity)
        default: other = nil
        }
        /// What a transform of the action's space is in the entity's parent's.
        func inParent(_ value: Transform) -> Transform {
            switch transformMode {
            case .parent: return value
            case .local: return Transform(matrix: base.matrix * value.matrix)
            case .scene, .relative:
                let space = other?.transformMatrix(relativeTo: nil) ?? .identity
                let parent = entity.parent?.transformMatrix(relativeTo: nil) ?? .identity
                return Transform(matrix: (parent.inverted ?? .identity) * space * value.matrix)
            }
        }
        func following(_ first: Transform, _ then: Transform) -> Transform { Transform(matrix: first.matrix * then.matrix) }
        return ActionRun(update: { progress, output in
            let start: Transform, end: Transform
            if let from {
                start = inParent(from)
                end = to.map(inParent) ?? by.map { inParent(following(from, $0)) } ?? base
            } else if let to {
                end = inParent(to)
                start = by.map { inParent(following(to, Transform(matrix: $0.matrix.inverted ?? .identity))) } ?? base
            } else {
                start = base
                end = by.map { following(base, $0) } ?? base
            }
            let value = Transform.mix(start, end, timingFunction.progress(progress))
            output.write(isAdditive ? following(base, value) : value, to: kind, on: entity)
        })
    }
}

// MARK: - Movement

/// Turns an entity about an axis of its own, as RealityKit's `SpinAction`.
public struct SpinAction: EntityAction, Codable, PerformedAction {
    public typealias EventParameterType = Never

    /// How many times round, which may be a fraction, or negative.
    public var revolutions: Float
    public var localAxis: SIMD3<Float>
    public var timingFunction: AnimationTimingFunction
    public var isAdditive: Bool
    public var animatedValueType: (any AnimatableData.Type)? { Transform.self }

    public init(revolutions: Float, localAxis: SIMD3<Float> = [0, 1, 0],
                timingFunction: AnimationTimingFunction = .default, isAdditive: Bool = false) {
        self.revolutions = revolutions
        self.localAxis = localAxis
        self.timingFunction = timingFunction
        self.isAdditive = isAdditive
    }

    func perform(_ performance: ActionPerformance) -> ActionRun? {
        guard let target = performance.target, let base = Transform.read(target.kind, on: target.entity),
              localAxis.length > 0 else { return nil }
        return ActionRun(update: { progress, output in
            let angle = 2 * Float.pi * revolutions * timingFunction.progress(progress)
            var value = base
            value.rotation = (base.rotation * Quaternion(angle: angle, around: localAxis.normalized)).normalized
            output.write(value, to: target.kind, on: target.entity) { beneath, value, weight in
                // Only its turn, so that it can go elsewhere as it spins.
                guard var place = beneath as? Transform, let value = value as? Transform else { return value }
                place.rotation = weight >= 1 ? value.rotation : .slerp(from: place.rotation, to: value.rotation, t: weight)
                return place
            }
        })
    }
}

/// Takes an entity round another, as RealityKit's `OrbitEntityAction`.
public struct OrbitEntityAction: EntityAction, Codable, PerformedAction {
    public typealias EventParameterType = Never

    public var pivotEntity: ActionEntityResolution

    /// How many times round, which may be a fraction, or negative.
    public var revolutions: Float

    /// The axis it goes round, in the scene's space. It's made square to the line to the pivot.
    public var orbitalAxis: SIMD3<Float>

    /// Whether the entity turns as it goes.
    public var isOrientedToPath: Bool
    public var isAdditive: Bool
    public var animatedValueType: (any AnimatableData.Type)? { Transform.self }

    public init(pivotEntity: ActionEntityResolution, revolutions: Float, orbitalAxis: SIMD3<Float> = [0, 1, 0],
                isOrientedToPath: Bool = false, isAdditive: Bool = false) {
        self.pivotEntity = pivotEntity
        self.revolutions = revolutions
        self.orbitalAxis = orbitalAxis
        self.isOrientedToPath = isOrientedToPath
        self.isAdditive = isAdditive
    }

    func perform(_ performance: ActionPerformance) -> ActionRun? {
        guard let target = performance.target, target.kind == .transform,
              let pivot = pivotEntity.resolve(from: performance.entity) else { return nil }
        let entity = target.entity
        let base = entity.transform
        let place = Transform(matrix: entity.transformMatrix(relativeTo: nil))
        let arm = place.translation - pivot.position(relativeTo: nil)
        guard arm.length > 1e-6, orbitalAxis.length > 0 else { return nil }
        let along = arm.normalized
        let square = orbitalAxis.normalized - along * orbitalAxis.normalized.dot(along)
        guard square.length > 1e-5 else { return nil }
        let axis = square.normalized
        return ActionRun(update: { [weak pivot, weak entity] progress, output in
            guard let pivot, let entity else { return }
            let turn = Quaternion(angle: 2 * Float.pi * revolutions * progress, around: axis)
            var moved = place
            moved.translation = pivot.position(relativeTo: nil) + turn.act(arm)
            if isOrientedToPath { moved.rotation = (turn * place.rotation).normalized }
            let parent = entity.parent?.transformMatrix(relativeTo: nil) ?? .identity
            var value = Transform(matrix: (parent.inverted ?? .identity) * moved.matrix)
            value.scale = base.scale
            if !isOrientedToPath { value.rotation = base.rotation }
            output.write(value, to: target.kind, on: entity)
        })
    }
}

/// Turns an entity to face the camera for a while, as RealityKit's `BillboardAction`.
public struct BillboardAction: EntityAction, Codable, PerformedAction {
    public typealias EventParameterType = Never

    /// How it turns to the camera, or back.
    public struct Transition: Codable, Equatable, Sendable {
        public var duration: TimeInterval
        public var timingFunction: AnimationTimingFunction

        public init(duration: TimeInterval = 0, timingFunction: AnimationTimingFunction = .default) {
            self.duration = duration
            self.timingFunction = timingFunction
        }
    }

    public var transitionIn: Transition
    public var transitionOut: Transition
    public var animatedValueType: (any AnimatableData.Type)? { Float.self }

    public init(transitionIn: Transition = .init(), transitionOut: Transition = .init()) {
        self.transitionIn = transitionIn
        self.transitionOut = transitionOut
    }

    func perform(_ performance: ActionPerformance) -> ActionRun? {
        let entity = performance.target?.entity ?? performance.entity
        let had = entity.components[BillboardComponent.self]
        let duration = performance.duration
        let finish = { [weak entity] in
            guard let entity else { return }
            entity.components[BillboardComponent.self] = had
        }
        return ActionRun(update: { [weak entity] progress, _ in
            guard let entity else { return }
            let time = TimeInterval(progress) * duration
            var factor: Float = 1
            if transitionIn.duration > 0, time < transitionIn.duration {
                factor = transitionIn.timingFunction.progress(Float(time / transitionIn.duration))
            }
            if transitionOut.duration > 0, duration - time < transitionOut.duration {
                factor = min(factor, 1 - transitionOut.timingFunction.progress(Float(1 - (duration - time) / transitionOut.duration)))
            }
            var billboard = had ?? BillboardComponent()
            billboard.blendFactor = max(factor, had?.blendFactor ?? 0)
            entity.components.set(billboard)
        }, changed: { type in
            if type == .ended || type == .terminated { finish() }
        })
    }
}

// MARK: - Other entities

/// Plays an animation of an entity's, as RealityKit's `PlayAnimationAction`.
public struct PlayAnimationAction: EntityAction, Codable, PerformedAction {
    public typealias EventParameterType = Never

    /// Its name among the entity's, or in its library.
    public var animationName: String
    public var targetEntity: ActionEntityResolution
    public var transitionDuration: TimeInterval
    public var blendLayer: Int
    public var separateAnimatedValue: Bool

    /// Whether it pauses, resumes and stops with the animation that plays it.
    public var useParentedControllers: Bool
    public var handoffType: AnimationHandoffType
    public var animatedValueType: (any AnimatableData.Type)? { nil }

    public init(animationName: String, targetEntity: ActionEntityResolution = .sourceEntity,
                transitionDuration: TimeInterval = 0.0, blendLayer: Int = 0, separateAnimatedValue: Bool = true,
                useParentedControllers: Bool = false, handoffType: AnimationHandoffType = .compose) {
        self.animationName = animationName
        self.targetEntity = targetEntity
        self.transitionDuration = transitionDuration
        self.blendLayer = blendLayer
        self.separateAnimatedValue = separateAnimatedValue
        self.useParentedControllers = useParentedControllers
        self.handoffType = handoffType
    }

    func perform(_ performance: ActionPerformance) -> ActionRun? {
        guard let entity = targetEntity.resolve(from: performance.entity) else { return nil }
        guard let animation = entity.animation(named: animationName) else { return nil }
        let controller = entity.playAnimation(animation, transitionDuration: transitionDuration,
                                              blendLayerOffset: blendLayer, separateAnimatedValue: separateAnimatedValue,
                                              startsPaused: false, handoffType: handoffType)
        guard useParentedControllers else { return nil }
        return ActionRun(changed: { type in
            if type == .paused { controller.pause() }
            if type == .resumed { controller.resume() }
            if type == .terminated { controller.stop() }
        })
    }
}

/// Shows or hides an entity, as RealityKit's `SetEntityEnabledAction`.
public struct SetEntityEnabledAction: EntityAction, Codable, PerformedAction {
    public typealias EventParameterType = Never

    public var targetEntity: ActionEntityResolution
    public var isEnabled: Bool
    public var animatedValueType: (any AnimatableData.Type)? { nil }

    public init(targetEntity: ActionEntityResolution = .sourceEntity, isEnabled: Bool) {
        self.targetEntity = targetEntity
        self.isEnabled = isEnabled
    }

    func perform(_ performance: ActionPerformance) -> ActionRun? {
        targetEntity.resolve(from: performance.entity)?.isEnabled = isEnabled
        return nil
    }
}

/// Pushes an entity with a physics body, as RealityKit's `ImpulseAction`.
public struct ImpulseAction: EntityAction, Codable, PerformedAction {
    public typealias EventParameterType = Never

    public var targetEntity: ActionEntityResolution

    /// In newton seconds, in the scene's space.
    public var linearImpulse: SIMD3<Float>
    public var animatedValueType: (any AnimatableData.Type)? { nil }

    public init(targetEntity: ActionEntityResolution = .sourceEntity, linearImpulse: SIMD3<Float> = [0, 1, 0]) {
        self.targetEntity = targetEntity
        self.linearImpulse = linearImpulse
    }

    func perform(_ performance: ActionPerformance) -> ActionRun? {
        guard let entity = targetEntity.resolve(from: performance.entity) else { return nil }
        Entity.applyImpulse?(entity, linearImpulse)
        return nil
    }
}

extension Entity {

    /// Pushes an entity's physics body, where there's physics: SceneRealityPhysics gives it.
    @_spi(SceneRealityEngine) public static var applyImpulse: ((Entity, SIMD3<Float>) -> Void)?

    /// The animation with a name in its library, or among those stored in it.
    func animation(named name: String) -> AnimationResource? {
        components[AnimationLibraryComponent.self]?.animations[name] ?? storedAnimations.first { $0.name == name }
    }
}

// MARK: - Emphasis

/// Draws the eye to an entity with a movement, as RealityKit's `EmphasizeAction`. Movements are as large as the entity
/// is tall. They're drawn to look as RealityKit's do, not copied from them.
public struct EmphasizeAction: EntityAction, Codable, PerformedAction {
    public typealias EventParameterType = Never

    public enum EmphasisMotionType: String, Codable, Hashable, Sendable {
        /// Squashes down and springs back, three times.
        case blink
        case bounce
        /// Leaps and turns head over heels.
        case flip
        case float
        case jiggle
        /// Swells and drops back.
        case pop
        case pulse
        case spin
    }

    public enum EmphasisAnimationStyle: String, Codable, Hashable, Sendable {
        case basic
        case playful
        case wild
    }

    public var motionType: EmphasisMotionType
    public var style: EmphasisAnimationStyle
    public var isAdditive: Bool
    public var animatedValueType: (any AnimatableData.Type)? { Transform.self }

    public init(motionType: EmphasisMotionType, style: EmphasisAnimationStyle = .basic, isAdditive: Bool = false) {
        self.motionType = motionType
        self.style = style
        self.isAdditive = isAdditive
    }

    func perform(_ performance: ActionPerformance) -> ActionRun? {
        guard let target = performance.target, let base = Transform.read(target.kind, on: target.entity) else { return nil }
        let height = target.entity.visualBounds(relativeTo: target.entity).extents.y
        return ActionRun(update: { progress, output in
            var motion = motion(at: progress)
            motion.translation *= height
            output.write(Transform(matrix: base.matrix * motion.matrix), to: target.kind, on: target.entity)
        })
    }

    /// Where the movement has the entity a part of the way through, from where it stands.
    func motion(at time: Float) -> Transform {
        let t = min(max(time, 0), 1)
        let strength: Float = style == .basic ? 1 : style == .playful ? 1.5 : 2
        /// A hump between two times: 0 at each, 1 midway.
        func hump(_ a: Float, _ b: Float) -> Float {
            guard t > a, t < b else { return 0 }
            return sin(.pi * (t - a) / (b - a))
        }
        /// 0 up to one time and 1 from another, easing between.
        func ease(_ a: Float, _ b: Float) -> Float {
            let x = min(max((t - a) / (b - a), 0), 1)
            return x * x * (3 - 2 * x)
        }
        /// Swings dying away from a time to another.
        func ring(_ a: Float, _ b: Float, _ swings: Float) -> Float {
            guard t > a, t < b else { return 0 }
            let x = (t - a) / (b - a)
            return sin(2 * .pi * swings * x) * (1 - x) * (1 - x)
        }
        /// A leap under gravity between two times.
        func leap(_ a: Float, _ b: Float) -> Float {
            guard t > a, t < b else { return 0 }
            let x = (t - a) / (b - a)
            return 4 * x * (1 - x)
        }
        func turn(_ angle: Float, _ axis: SIMD3<Float>) -> Quaternion { Quaternion(angle: angle, around: axis) }

        var motion = Transform.identity
        switch motionType {
        case .blink:
            for (start, depth) in [(Float(0), Float(0.6)), (0.34, 0.6), (0.7, 0.55)] {
                let squash = min(hump(start, start + 0.15) * depth * (style == .basic ? 1 : 1.45), 0.9)
                let spring = hump(start + 0.15, start + 0.28) * 0.07
                motion.scale.y += spring - squash
                motion.scale.x += squash * 0.17 - spring * 0.5
                motion.scale.z -= squash * 0.33
            }
            motion.translation.y = motion.scale.y - 1
            if style != .basic { motion.rotation = turn(0.3 * ring(0, 1, 3), [0, 1, 0]) }
        case .bounce:
            let height: Float = style == .basic ? 2 : style == .playful ? 3.6 : 4.7
            motion.translation.y = height * max(leap(0, 0.34), leap(0.34, 0.7)) - 0.08 * hump(0.7, 0.78)
            let squash = hump(0.31, 0.38) + hump(0.68, 0.78)
            let stretch = hump(0, 0.14) + hump(0.2, 0.31) + hump(0.38, 0.5) + hump(0.56, 0.68) + hump(0.78, 0.92)
            motion.scale = [1 + 0.04 * squash - 0.04 * stretch, 1 - 0.1 * squash + 0.045 * stretch,
                            1 + 0.04 * squash - 0.04 * stretch]
            if style == .playful { motion.rotation = turn(0.2 * ring(0, 0.8, 2), [0, 0, 1]) }
            if style == .wild { motion.rotation = turn(-2 * .pi * ease(0.05, 0.65), [0, 1, 0]) }
        case .flip:
            let height: Float = style == .basic ? 2.35 : style == .playful ? 3.8 : 4.8
            motion.translation.y = height * leap(0, 0.63) + 0.09 * hump(0.63, 0.8) + 0.04 * hump(0.82, 1)
            let round = turn(2 * .pi * min(t / 0.62, 1), [1, 0, 0])
            switch style {
            case .basic: motion.rotation = round
            case .playful: motion.rotation = (round * turn(2 * .pi * ease(0.1, 0.6), [0, 0, 1])).normalized
            case .wild: motion.rotation = (turn(-2 * .pi * ease(0.1, 0.6), [0, 1, 0]) * round).normalized
            }
        case .float:
            let up = ease(0, 0.26) * (1 - ease(0.86, 0.96))
            let height: Float = style == .basic ? 1.75 : style == .playful ? 3.6 : 6.5
            motion.translation.y = up * (height + 0.25 * strength * cos(2 * .pi * (t - 0.25) / 0.65))
            let drift = up * hump(0.25, 0.87)
            motion.translation.x = 0.04 * strength * drift
            motion.translation.z = -0.11 * strength * drift
            let sway = up * strength
            motion.rotation = (turn(-0.13 * sway * cos(2 * .pi * (t - 0.17) / 0.96), [1, 0, 0])
                * turn(-0.14 * sway * sin(2 * .pi * (t - 0.32) / 1.2), [0, 1, 0])).normalized
            if style == .playful {
                motion.rotation = (motion.rotation * turn(2 * .pi * ease(0.25, 0.85), [0, 1, 0])).normalized
            }
            if style == .wild {
                motion.rotation = (motion.rotation * turn(2 * .pi * ease(0.25, 0.85), [1, 0, 0])).normalized
                motion.translation.x += 2.4 * up * sin(2 * .pi * ease(0.2, 0.9))
            }
        case .jiggle:
            let shake = ring(0, 0.5, 4) + ring(0.53, 1, 4)
            motion.rotation = turn(0.5 * shake, style == .wild ? SIMD3(0.5, 0.3, 0.8).normalized : [1, 0, 0])
            if style != .basic { motion.translation.y = 0.65 * strength * (leap(0, 0.3) + leap(0.53, 0.8)) }
            if style == .wild {
                motion.translation.z = 0.9 * shake
                motion.scale = SIMD3(repeating: 1 + 0.18 * ring(0, 1, 3))
            }
        case .pop:
            let grown = ease(0, 0.75) * (1 - ease(0.755, 0.8))
            switch style {
            case .basic:
                motion.scale = SIMD3(repeating: 1 + grown)
                motion.translation.y = grown
            case .playful:
                motion.scale = SIMD3(repeating: 1 - 0.47 * hump(0, 1))
                motion.translation = [1.9 * hump(0, 1) * sin(4 * .pi * t), 6.9 * hump(0, 1), 0.55 * hump(0, 1) * sin(2 * .pi * t)]
                motion.rotation = turn(2 * .pi * ease(0.1, 0.9), [0, 0, 1])
            case .wild:
                motion.scale = SIMD3(repeating: 1 - 0.8 * hump(0.1, 0.6) + 0.19 * hump(0.6, 0.9))
                motion.translation = [2.8 * ring(0, 1, 2), 1.8 * hump(0.1, 0.8), 0]
                motion.rotation = turn(0.3 * ring(0, 1, 2), [0, 1, 0])
            }
        case .pulse:
            let beats = 0.12 * hump(0, 0.13) - 0.07 * hump(0.13, 0.17) + 0.26 * hump(0.17, 0.28)
                - 0.24 * hump(0.28, 0.34) + 0.04 * hump(0.34, 0.45)
                + 0.13 * hump(0.56, 0.68) - 0.13 * hump(0.68, 0.72) + 0.27 * hump(0.72, 0.82)
                - 0.15 * hump(0.82, 0.89) + 0.04 * hump(0.89, 1)
            motion.scale = SIMD3(repeating: 1 + beats)
            if style != .basic { motion.translation.y = 0.77 * (leap(0.1, 0.4) + leap(0.62, 0.9)) }
            if style == .wild { motion.rotation = turn(0.3 * ring(0.1, 1, 2), SIMD3(0, 1, 1).normalized) }
        case .spin:
            // It winds up slowly, then whips round.
            let eased = t < 0.45 ? 0.13 * pow(t / 0.45, 2.2) : 0.13 + 0.87 * ease(0.4, 0.95) * (t - 0.45) / 0.55
            let rounds: Float = style == .wild ? 2 : 1
            motion.rotation = turn(2 * .pi * rounds * (t >= 1 ? 1 : eased), [0, 1, 0])
            if style == .wild {
                motion.translation.y = 0.86 * leap(0.4, 0.95)
                motion.scale = SIMD3(repeating: 1 + 0.25 * hump(0.45, 0.8) - 0.13 * hump(0.8, 1))
            }
        }
        return motion
    }
}

// MARK: - Coding

extension AnimationTimingFunction: Codable {
    private enum CodingKeys: String, CodingKey {
        case linear, controlPoints
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let points = try container.decodeIfPresent([Float].self, forKey: .controlPoints), points.count == 4 {
            self = .cubicBezier(controlPoint1: [points[0], points[1]], controlPoint2: [points[2], points[3]])
        } else {
            self = .linear
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if self == .linear {
            try container.encode(true, forKey: .linear)
        } else {
            try container.encode([controlPoint1.x, controlPoint1.y, controlPoint2.x, controlPoint2.y], forKey: .controlPoints)
        }
    }
}

extension AnimationHandoffType: Codable {
    private enum CodingKeys: String, CodingKey {
        case kind, allLayers
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let allLayers = try container.decodeIfPresent(Bool.self, forKey: .allLayers) ?? true
        switch try container.decode(String.self, forKey: .kind) {
        case "replace": self = .replace(applyToAllLayers: allLayers)
        case "snapshotAndReplace": self = .snapshotAndReplace(applyToAllLayers: allLayers)
        case "compose": self = .compose
        default: self = .stop
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch kind {
        case .replace(let allLayers, let snapshot):
            try container.encode(snapshot ? "snapshotAndReplace" : "replace", forKey: .kind)
            try container.encode(allLayers, forKey: .allLayers)
        case .compose: try container.encode("compose", forKey: .kind)
        case .stop: try container.encode("stop", forKey: .kind)
        }
    }
}

extension Transform: Codable {
    private enum CodingKeys: String, CodingKey {
        case scale, rotation, translation
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(scale: try container.decode(SIMD3<Float>.self, forKey: .scale),
                  rotation: Quaternion(vector: try container.decode(SIMD4<Float>.self, forKey: .rotation)),
                  translation: try container.decode(SIMD3<Float>.self, forKey: .translation))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(scale, forKey: .scale)
        try container.encode(rotation.vector, forKey: .rotation)
        try container.encode(translation, forKey: .translation)
    }
}
