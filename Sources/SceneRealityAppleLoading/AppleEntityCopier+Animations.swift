#if os(macOS) || os(iOS) || os(visionOS)
import Foundation
import RealityKit
import SceneCore
import SceneReality

@available(macOS 15, iOS 18, macCatalyst 18, visionOS 2, *)
extension AppleEntityCopier {

    mutating func copyAnimations(_ source: RealityKit.Entity, to entity: SceneReality.Entity) {
        if let library = source.components[RealityKit.AnimationLibraryComponent.self] {
            var plays = false
            #if canImport(ComputeGraph) // An SDK from macOS 27 on.
            if #available(macOS 27, iOS 27, macCatalyst 27, visionOS 27, *) { plays = library.automaticallyPlaysDefaultAnimation }
            #endif
            var animations: [String: SceneReality.AnimationResource] = [:]
            for (key, animation) in library.animations { animations[key] = resource(animation) }
            var copy = SceneReality.AnimationLibraryComponent(animations: animations, automaticallyPlaysDefaultAnimation: plays)
            copy.defaultKey = library.defaultKey
            copy.unkeyedResources = library.unkeyedResources?.compactMap { resource($0) }
            entity.components.set(copy)
        }
        for animation in source.availableAnimations { resource(animation)?.store(in: entity) }
    }

    private mutating func resource(_ source: RealityKit.AnimationResource) -> SceneReality.AnimationResource? {
        guard let copy = definition(source.definition) else { return nil }
        return SceneReality.AnimationResource(name: source.name, definition: copy)
    }

    /// An animation's definition; nil, and named among what isn't copied, for a kind that can't be read.
    private mutating func definition(_ source: any RealityKit.AnimationDefinition) -> (any SceneReality.AnimationDefinition)? {
        var copy: any SceneReality.AnimationDefinition
        switch source {
        case let source as RealityKit.FromToByAnimation<RealityKit.Transform>: copy = tween(source, (source.fromValue, source.toValue, source.byValue), Self.transform)
        case let source as RealityKit.FromToByAnimation<Float>: copy = tween(source, (source.fromValue, source.toValue, source.byValue)) { $0 }
        case let source as RealityKit.FromToByAnimation<Double>: copy = tween(source, (source.fromValue, source.toValue, source.byValue)) { $0 }
        case let source as RealityKit.FromToByAnimation<SIMD2<Float>>: copy = tween(source, (source.fromValue, source.toValue, source.byValue)) { $0 }
        case let source as RealityKit.FromToByAnimation<SIMD3<Float>>: copy = tween(source, (source.fromValue, source.toValue, source.byValue)) { $0 }
        case let source as RealityKit.FromToByAnimation<SIMD4<Float>>: copy = tween(source, (source.fromValue, source.toValue, source.byValue)) { $0 }
        case let source as RealityKit.FromToByAnimation<simd_quatf>: copy = tween(source, (source.fromValue, source.toValue, source.byValue)) { $0 }
        case let source as RealityKit.FromToByAnimation<RealityKit.JointTransforms>:
            copy = SceneReality.FromToByAnimation<SceneReality.JointTransforms>(
                jointNames: source.jointNames, isScaleAnimated: source.isScaleAnimated, isRotationAnimated: source.isRotationAnimated,
                isTranslationAnimated: source.isTranslationAnimated, from: source.fromValue.map(Self.joints),
                to: source.toValue.map(Self.joints), by: source.byValue.map(Self.joints), duration: source.duration,
                timing: timing(source), isAdditive: source.isAdditive)
        case let source as RealityKit.FromToByAnimation<RealityKit.BlendShapeWeights>:
            copy = SceneReality.FromToByAnimation<SceneReality.BlendShapeWeights>(
                weightNames: source.weightNames, from: source.fromValue.map(Self.weights), to: source.toValue.map(Self.weights),
                by: source.byValue.map(Self.weights), duration: source.duration, timing: timing(source), isAdditive: source.isAdditive)
        case let source as RealityKit.SampledAnimation<RealityKit.Transform>: copy = sampled(source, source.frames, Self.transform)
        case let source as RealityKit.SampledAnimation<Float>: copy = sampled(source, source.frames) { $0 }
        case let source as RealityKit.SampledAnimation<Double>: copy = sampled(source, source.frames) { $0 }
        case let source as RealityKit.SampledAnimation<SIMD2<Float>>: copy = sampled(source, source.frames) { $0 }
        case let source as RealityKit.SampledAnimation<SIMD3<Float>>: copy = sampled(source, source.frames) { $0 }
        case let source as RealityKit.SampledAnimation<SIMD4<Float>>: copy = sampled(source, source.frames) { $0 }
        case let source as RealityKit.SampledAnimation<simd_quatf>: copy = sampled(source, source.frames) { $0 }
        case let source as RealityKit.SampledAnimation<RealityKit.JointTransforms>:
            copy = SceneReality.SampledAnimation<SceneReality.JointTransforms>(
                jointNames: source.jointNames, frames: source.frames.map(Self.joints), tweenMode: Self.tweening(source.tweenMode),
                frameInterval: source.frameInterval, isAdditive: source.additive, isScaleAnimated: source.isScaleAnimated,
                isRotationAnimated: source.isRotationAnimated, isTranslationAnimated: source.isTranslationAnimated)
        case let source as RealityKit.SampledAnimation<RealityKit.BlendShapeWeights>:
            copy = SceneReality.SampledAnimation<SceneReality.BlendShapeWeights>(
                weightNames: source.weightNames, frames: source.frames.map(Self.weights), tweenMode: Self.tweening(source.tweenMode),
                frameInterval: source.frameInterval, isAdditive: source.additive)
        case let source as RealityKit.OrbitAnimation:
            copy = SceneReality.OrbitAnimation(
                duration: source.duration, axis: source.axis, startTransform: Self.transform(source.startTransform),
                spinClockwise: source.spinClockwise, orientToPath: source.orientToPath, rotationCount: source.rotationCount,
                isAdditive: source.additive)
        case let source as RealityKit.AnimationGroup:
            var group = SceneReality.AnimationGroup(group: source.group.compactMap { definition($0) })
            group.additive = source.additive
            copy = group
        case let source as RealityKit.AnimationView:
            guard let inner = source.source, let played = definition(inner) else { return nil }
            copy = SceneReality.AnimationView(source: played)
        case let source as RealityKit.BlendTreeAnimation<RealityKit.Transform>: copy = blended(source, SceneReality.Transform.self)
        case let source as RealityKit.BlendTreeAnimation<RealityKit.JointTransforms>: copy = blended(source, SceneReality.JointTransforms.self)
        case let source as RealityKit.BlendTreeAnimation<Float>: copy = blended(source, Float.self)
        default:
            miss("an animation, \(type(of: source))")
            return nil
        }
        copy.name = source.name
        copy.blendLayer = source.blendLayer
        copy.fillMode = .init(rawValue: source.fillMode.rawValue)
        let isWhole = source is RealityKit.AnimationGroup || source is RealityKit.AnimationView
        if let target = target(source.bindTarget, ofWhole: isWhole) { copy.bindTarget = target }
        copy.trimStart = source.trimStart
        copy.trimEnd = source.trimEnd
        copy.trimDuration = source.trimDuration
        copy.offset = source.offset
        copy.delay = source.delay
        copy.speed = source.speed
        copy.repeatMode = switch source.repeatMode {
        case .repeat: .repeat
        case .cumulative: .cumulative
        case .autoReverse: .autoReverse
        default: .none
        }
        return copy
    }

    private mutating func tween<From, To: SceneReality.AnimatableData>(_ source: RealityKit.FromToByAnimation<From>, _ values: (from: From?, to: From?, by: From?), _ value: (From) -> To)
        -> SceneReality.FromToByAnimation<To> {
        .init(from: values.from.map(value), to: values.to.map(value), by: values.by.map(value), duration: source.duration,
              timing: timing(source), isAdditive: source.isAdditive)
    }

    private func sampled<From, To: SceneReality.AnimatableData>(_ source: RealityKit.SampledAnimation<From>, _ frames: [From], _ value: (From) -> To)
        -> SceneReality.SampledAnimation<To> {
        .init(frames: frames.map(value), tweenMode: Self.tweening(source.tweenMode), frameInterval: source.frameInterval,
              isAdditive: source.additive)
    }

    private mutating func blended<From, To: SceneReality.AnimatableData>(_ source: RealityKit.BlendTreeAnimation<From>, _: To.Type)
        -> SceneReality.BlendTreeAnimation<To> {
        .init(node(source.root), isAdditive: source.isAdditive)
    }

    private mutating func node(_ source: any RealityKit.BlendTreeNode) -> any SceneReality.BlendTreeNode {
        let weight: SceneReality.BlendWeight = switch source.weight {
        case .value(let value): .value(value)
        case .parameter(let name, let otherwise): .parameter(name, defaultWeight: otherwise)
        case .bindTarget(let bound, let otherwise): target(bound).map { .bindTarget($0, defaultWeight: otherwise) } ?? .value(otherwise)
        @unknown default: .value(1)
        }
        if let leaf = source as? RealityKit.BlendTreeSourceNode, let inner = leaf.source, let played = definition(inner) {
            return SceneReality.BlendTreeSourceNode(source: played, name: source.name, weight: weight)
        }
        let blend = source as? RealityKit.BlendTreeBlendNode
        return SceneReality.BlendTreeBlendNode(sources: blend?.sources.map { node($0) } ?? [], name: source.name, weight: weight,
                                               isAdditive: blend?.isAdditive ?? false)
    }

    private static func joints(_ value: RealityKit.JointTransforms) -> SceneReality.JointTransforms { .init(value.map(transform)) }
    private static func weights(_ value: RealityKit.BlendShapeWeights) -> SceneReality.BlendShapeWeights { .init(Array(value)) }
    private static func tweening(_ value: RealityKit.TweenMode) -> SceneReality.TweenMode { value == .hold ? .hold : .linear }

    // MARK: Targets

    /// What an animation is bound to; nil for what its type implies. One made of others is bound to a child, by name,
    /// in the animations RealityKit makes of a USD file's.
    private mutating func target(_ source: RealityKit.BindTarget, ofWhole isWhole: Bool = false) -> SceneReality.BindTarget? {
        switch source {
        case .internal(let path): 
            let name = Mirror(reflecting: path).children.first?.value as? String ?? ""
            if name == "HierarchicalFade.opacity" { return .opacity }
            if isWhole, !name.isEmpty { return .path(SceneReality.BindPath([.entity(name)])) }
            if !name.isEmpty { miss("what an animation is bound to, \(name)") }
            return nil
        case .transform: return .transform
        case .jointTransforms: return .jointTransforms
        case .parameter(let name): return .parameter(name)
        case .opacity: return .opacity
        case .blendShapeWeights: return .blendShapeWeights
        case .blendShapeWeightsAtIndex(let index): return .blendShapeWeightsAtIndex(index)
        case .blendShapeWeightsWithID(let id): return .blendShapeWeightsWithID(id)
        case .billboardBlendFactor: return .billboardBlendFactor
        case .skeletalPose(let id): return .skeletalPose(id)
        case .path(let path):
            let parts = path.parts.compactMap { Self.part($0) }
            if parts.count < path.parts.count { miss("part of what an animation is bound to") }
            return .path(SceneReality.BindPath(parts))
        default:
            #if canImport(ComputeGraph)
            if #available(macOS 27, iOS 27, macCatalyst 27, visionOS 27, *), source == .rootMotion { return .rootMotion }
            #endif
            miss("what an animation is bound to")
            return nil
        }
    }

    private static func part(_ source: RealityKit.BindPath.Part) -> SceneReality.BindPath.Part? {
        switch source {
        case .scene(let name): .scene(name)
        case .anchorEntity(let name): .anchorEntity(name)
        case .entity(let name): .entity(name)
        case .parameter(let name): .parameter(name)
        case .transform: .transform
        case .jointTransforms: .jointTransforms
        case .opacity: .opacity
        case .blendShapeWeights: .blendShapeWeights
        case .blendShapeWeightsAtIndex(let index): .blendShapeWeightsAtIndex(index)
        case .blendShapeWeightsWithID(let id): .blendShapeWeightsWithID(id)
        case .billboardBlendFactor: .billboardBlendFactor
        case .skeletalPose(let id): .skeletalPose(id)
        case .material(let index): .material(index)
        case .materialParameter(let name): .materialParameter(name)
        default: nil
        }
    }

    // MARK: Timing

    /// An animation's timing curve, which RealityKit always gives back as linear, though it plays as it was made:
    /// measured from how it plays, where a transform or opacity shows it.
    private mutating func timing<Value>(_ source: RealityKit.FromToByAnimation<Value>) -> SceneReality.AnimationTimingFunction {
        if source.timing == .linear {
            guard let curve = prober.progress(of: source) else {
                // Nothing moves, so nothing's lost, or it moves what can't be seen from here.
                if !(Value.self is RealityKit.Transform.Type || Value.self is Float.Type) { miss("an animation's timing curve") }
                return .linear
            }
            if let fitted = Self.fitted(curve) { return fitted }
            miss("an animation's timing curve")
            return .linear
        }
        for (theirs, ours) in Self.presets where source.timing == theirs { return ours }
        return Self.mirrored(source.timing) ?? .linear
    }

    private static let presets: [(RealityKit.AnimationTimingFunction, SceneReality.AnimationTimingFunction)] = [
        (.linear, .linear), (.easeIn, .easeIn), (.easeOut, .easeOut), (.easeInOut, .easeInOut), (.default, .default),
    ]

    /// The curve that goes through progress at even steps: one of the named ones, or a Bézier curve; nil if none does.
    static func fitted(_ progress: [Float]) -> SceneReality.AnimationTimingFunction? {
        let last = Float(progress.count - 1)
        /// The largest difference from progress, which is off by a millionth or so as measured.
        func errors(_ curve: SceneReality.AnimationTimingFunction) -> [Float] {
            progress.indices.map { curve.progress(Float($0) / last) - progress[$0] }
        }
        func worst(_ errors: [Float]) -> Float { errors.map(abs).max() ?? 0 }
        for (_, preset) in presets where worst(errors(preset)) < 2e-4 { return preset }
        func curve(_ p: SIMD4<Float>) -> SceneReality.AnimationTimingFunction {
            .cubicBezier(controlPoint1: [min(max(p.x, 0), 1), p.y], controlPoint2: [min(max(p.z, 0), 1), p.w])
        }
        // Levenberg and Marquardt's method, from a few places as some hold it in a dip of its own.
        for start in [SIMD4<Float>(0.3, 0.3, 0.7, 0.7), [0.1, 0.9, 0.3, 1], [0.8, 0, 0.9, 0.2], [0.5, 0, 0.5, 1]] {
            var point = start, damping: Float = 1e-3
            var error = errors(curve(point)), sum = error.reduce(0) { $0 + $1 * $1 }
            for _ in 0..<200 {
                let step: Float = 1e-3
                let slopes = (0..<4).map { axis -> [Float] in
                    var ahead = point, behind = point
                    ahead[axis] += step
                    behind[axis] -= step
                    return zip(errors(curve(ahead)), errors(curve(behind))).map { ($0 - $1) / (2 * step) }
                }
                var matrix = simd_float4x4(), right = SIMD4<Float>()
                for row in 0..<4 {
                    for column in 0..<4 { matrix[column][row] = zip(slopes[row], slopes[column]).reduce(0) { $0 + $1.0 * $1.1 } }
                    matrix[row][row] += damping
                    right[row] = -zip(slopes[row], error).reduce(0) { $0 + $1.0 * $1.1 }
                }
                let next = point + matrix.inverse * right
                let nextError = errors(curve(next)), nextSum = nextError.reduce(0) { $0 + $1 * $1 }
                if nextSum < sum {
                    (point, error, sum, damping) = (next, nextError, nextSum, max(damping / 5, 1e-7))
                } else {
                    damping *= 5
                    if damping > 1e6 { break }
                }
            }
            if worst(error) < 1e-3 { return curve(point) }
        }
        return nil
    }
}
#endif
