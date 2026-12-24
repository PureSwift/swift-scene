import Foundation
import SceneCore

// MARK: - Animated values

/// A value an animation can play, as RealityKit's `AnimatableData`: numbers, vectors, rotations and transforms.
public protocol AnimatableData {}

/// How an animatable value mixes, adds and goes on into its component.
protocol Interpolable: AnimatableData {
    static func mix(_ a: Self, _ b: Self, _ t: Float) -> Self
    static func add(_ a: Self, _ b: Self) -> Self
    /// `b` less `a`: what takes `a` to `b`.
    static func difference(from a: Self, to b: Self) -> Self
    /// What the bind target holds on the entity, if it holds a value of this type.
    @MainActor static func read(_ target: ResolvedBindTarget, on entity: Entity) -> Self?
    @MainActor static func write(_ value: Self, to target: ResolvedBindTarget, on entity: Entity)
}

extension Interpolable {
    @MainActor static func read(_ target: ResolvedBindTarget, on entity: Entity) -> Self? {
        readParameter(target, on: entity)
    }
    @MainActor static func write(_ value: Self, to target: ResolvedBindTarget, on entity: Entity) {
        writeParameter(value, to: target, on: entity)
    }

    /// The entity's value for a parameter's target; nil for another target, or a parameter without one.
    @MainActor static func readParameter(_ target: ResolvedBindTarget, on entity: Entity) -> Self? {
        switch target {
        case .parameter(let name), .animatedParameter(let name): entity.parameterValues[name] as? Self
        default: entity.animatedValue(target) as? Self
        }
    }

    @MainActor static func writeParameter(_ value: Self, to target: ResolvedBindTarget, on entity: Entity) {
        if entity.setAnimatedValue(value, target) { return }
        guard let value = value as? any BindableData else { return }
        switch target {
        case .parameter(let name): entity.parameterValues[name] = value
        case .animatedParameter(let name):
            if entity.parameterValues[name] == nil { entity.parameterValues[name] = value }
            entity.animatedParameterValues[name] = value
        default: return
        }
    }
}

extension Float: Interpolable {
    static func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
    static func add(_ a: Float, _ b: Float) -> Float { a + b }
    static func difference(from a: Float, to b: Float) -> Float { b - a }

    @MainActor static func read(_ target: ResolvedBindTarget, on entity: Entity) -> Float? {
        target == .opacity ? (entity.components[OpacityComponent.self]?.opacity ?? 1) : readParameter(target, on: entity)
    }

    @MainActor static func write(_ value: Float, to target: ResolvedBindTarget, on entity: Entity) {
        guard target == .opacity else { return writeParameter(value, to: target, on: entity) }
        entity.components.set(OpacityComponent(opacity: value))
    }
}

extension Double: Interpolable {
    static func mix(_ a: Double, _ b: Double, _ t: Float) -> Double { a + (b - a) * Double(t) }
    static func add(_ a: Double, _ b: Double) -> Double { a + b }
    static func difference(from a: Double, to b: Double) -> Double { b - a }
}

extension SIMD2: AnimatableData where Scalar == Float {}
extension SIMD2: Interpolable where Scalar == Float {
    static func mix(_ a: Self, _ b: Self, _ t: Float) -> Self { a + (b - a) * t }
    static func add(_ a: Self, _ b: Self) -> Self { a + b }
    static func difference(from a: Self, to b: Self) -> Self { b - a }
}

extension SIMD3: AnimatableData where Scalar == Float {}
extension SIMD3: Interpolable where Scalar == Float {
    static func mix(_ a: Self, _ b: Self, _ t: Float) -> Self { a + (b - a) * t }
    static func add(_ a: Self, _ b: Self) -> Self { a + b }
    static func difference(from a: Self, to b: Self) -> Self { b - a }
}

extension SIMD4: AnimatableData where Scalar == Float {}
extension SIMD4: Interpolable where Scalar == Float {
    static func mix(_ a: Self, _ b: Self, _ t: Float) -> Self { a + (b - a) * t }
    static func add(_ a: Self, _ b: Self) -> Self { a + b }
    static func difference(from a: Self, to b: Self) -> Self { b - a }
}

extension Quaternion: Interpolable {
    static func mix(_ a: Quaternion, _ b: Quaternion, _ t: Float) -> Quaternion { .slerp(from: a, to: b, t: t) }
    static func add(_ a: Quaternion, _ b: Quaternion) -> Quaternion { (b * a).normalized }
    static func difference(from a: Quaternion, to b: Quaternion) -> Quaternion { (b * a.inverse).normalized }
}

extension Transform: AnimatableData, Interpolable {
    static func mix(_ a: Transform, _ b: Transform, _ t: Float) -> Transform {
        Transform(scale: a.scale + (b.scale - a.scale) * t,
                  rotation: .slerp(from: a.rotation, to: b.rotation, t: t),
                  translation: a.translation + (b.translation - a.translation) * t)
    }

    static func add(_ a: Transform, _ b: Transform) -> Transform {
        Transform(scale: a.scale * b.scale, rotation: (b.rotation * a.rotation).normalized,
                  translation: a.translation + b.translation)
    }

    static func difference(from a: Transform, to b: Transform) -> Transform {
        Transform(scale: b.scale / a.scale, rotation: (b.rotation * a.rotation.inverse).normalized,
                  translation: b.translation - a.translation)
    }

    @MainActor static func read(_ target: ResolvedBindTarget, on entity: Entity) -> Transform? {
        target == .transform ? entity.transform : readParameter(target, on: entity)
    }

    @MainActor static func write(_ value: Transform, to target: ResolvedBindTarget, on entity: Entity) {
        guard target == .transform else { return writeParameter(value, to: target, on: entity) }
        entity.transform = value
    }
}

// MARK: - Timing

/// How an animation's progress follows its time, as RealityKit's `AnimationTimingFunction`: a cubic Bézier curve from
/// (0, 0) to (1, 1), as Core Animation's timing functions are.
public struct AnimationTimingFunction: Hashable, Sendable {

    let controlPoint1: SIMD2<Float>
    let controlPoint2: SIMD2<Float>
    private let isLinear: Bool

    private init(_ c1: SIMD2<Float>, _ c2: SIMD2<Float>, linear: Bool = false) {
        controlPoint1 = c1
        controlPoint2 = c2
        isLinear = linear
    }

    /// Core Animation's default: a gentle ease in and out.
    public static var `default`: AnimationTimingFunction { AnimationTimingFunction([0.25, 0.1], [0.25, 1]) }
    public static var linear: AnimationTimingFunction { AnimationTimingFunction([0, 0], [1, 1], linear: true) }
    public static var easeIn: AnimationTimingFunction { AnimationTimingFunction([0.42, 0], [1, 1]) }
    public static var easeOut: AnimationTimingFunction { AnimationTimingFunction([0, 0], [0.58, 1]) }
    public static var easeInOut: AnimationTimingFunction { AnimationTimingFunction([0.42, 0], [0.58, 1]) }

    public static func cubicBezier(controlPoint1: SIMD2<Float>, controlPoint2: SIMD2<Float>) -> AnimationTimingFunction {
        AnimationTimingFunction(controlPoint1, controlPoint2)
    }

    /// The progress at a fraction of the time, both from 0 to 1.
    package func progress(_ x: Float) -> Float {
        let x = min(max(x, 0), 1)
        if isLinear || x == 0 || x == 1 { return x }
        func bezier(_ t: Float, _ a: Float, _ b: Float) -> Float {
            let u = 1 - t
            return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t
        }
        func slope(_ t: Float, _ a: Float, _ b: Float) -> Float {
            let u = 1 - t
            return 3 * u * u * a + 6 * u * t * (b - a) + 3 * t * t * (1 - b)
        }
        // Newton's method on x(t) = x, then bisection where it stalls.
        var t = x
        for _ in 0..<8 {
            let error = bezier(t, controlPoint1.x, controlPoint2.x) - x
            if abs(error) < 1e-6 { return bezier(t, controlPoint1.y, controlPoint2.y) }
            let d = slope(t, controlPoint1.x, controlPoint2.x)
            if abs(d) < 1e-6 { break }
            t -= error / d
        }
        var low: Float = 0, high: Float = 1
        t = x
        for _ in 0..<32 {
            let value = bezier(t, controlPoint1.x, controlPoint2.x)
            if abs(value - x) < 1e-6 { break }
            if value < x { low = t } else { high = t }
            t = (low + high) / 2
        }
        return bezier(t, controlPoint1.y, controlPoint2.y)
    }
}

/// What an animation does once it reaches the end of its clip, as RealityKit's `AnimationRepeatMode`.
public enum AnimationRepeatMode: Hashable, Sendable {
    /// Holds at the end.
    case none
    /// Starts the clip again.
    case `repeat`
    /// Starts the clip again, as `repeat` does: RealityKit was measured not to add up the passes.
    case cumulative
    /// Plays back, then forward again.
    case autoReverse
}

/// Whether an animation holds its first value before it starts and its last after it ends, as RealityKit's
/// `AnimationFillMode`.
public struct AnimationFillMode: OptionSet, Hashable, Sendable {
    public let rawValue: Int8
    public init(rawValue: Int8) { self.rawValue = rawValue }

    public static let none: AnimationFillMode = []
    public static let forwards = AnimationFillMode(rawValue: 1)
    public static let backwards = AnimationFillMode(rawValue: 2)
    public static let both: AnimationFillMode = [.forwards, .backwards]
}

/// What a newly played animation does to those already playing on the entity, as RealityKit's
/// `AnimationHandoffType`. Animations write their values straight into components, so replacing and snapshotting
/// are the same here, and `applyToAllLayers` doesn't change anything.
public struct AnimationHandoffType: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case replace(allLayers: Bool, snapshot: Bool)
        case compose
        case stop
    }

    let kind: Kind

    public static func snapshotAndReplace(applyToAllLayers: Bool = true) -> AnimationHandoffType {
        AnimationHandoffType(kind: .replace(allLayers: applyToAllLayers, snapshot: true))
    }

    public static func replace(applyToAllLayers: Bool = true) -> AnimationHandoffType {
        AnimationHandoffType(kind: .replace(allLayers: applyToAllLayers, snapshot: false))
    }

    /// Plays alongside the others.
    public static var compose: AnimationHandoffType { AnimationHandoffType(kind: .compose) }

    /// Stops the others.
    public static var stop: AnimationHandoffType { AnimationHandoffType(kind: .stop) }

    /// Replaces the others.
    public static var `default`: AnimationHandoffType { AnimationHandoffType(kind: .stop) }
}

// MARK: - Bind targets

/// A path from the entity an animation plays on to the value it animates, as RealityKit's `BindPath`.
public struct BindPath: Equatable, Sendable {
    public enum Part: Equatable, Sendable {
        case scene(String)
        case anchorEntity(String)
        case entity(String)
        case parameter(String)
        case transform
        case jointTransforms
        case opacity
        case blendShapeWeights
        case blendShapeWeightsAtIndex(_ index: Int = 0)
        case blendShapeWeightsWithID(_ id: BlendShapeWeightsData.ID)
        case billboardBlendFactor
        case skeletalPose(_ id: SkeletalPose.ID)
        case rootMotion
        case material(_ index: Int)
        case materialParameter(_ name: String)
        case ikSolver(_ id: IKComponent.Solver.ID?)
        case ikConstraintTarget(_ id: IKComponent.Constraint.ID)
        case ikConstraintLookAtTarget(_ id: IKComponent.Constraint.ID)
    }

    public internal(set) var parts: [Part]

    package init(_ parts: [Part]) { self.parts = parts }
}

/// The path RealityKit gives an animation that names no target, which takes the value its type implies.
public struct InternalBindPath: Equatable, Sendable {
    public var bindPath: String
}

/// What an animation animates, as RealityKit's `BindTarget`. An animation without one takes the value its type
/// implies: a `Transform` animates the transform, a `Float` the opacity.
public enum BindTarget: Equatable, Sendable {
    case `internal`(InternalBindPath)
    case transform
    case jointTransforms
    case parameter(String)
    case path(BindPath)
    case opacity
    case blendShapeWeights
    case blendShapeWeightsAtIndex(_ index: Int = 0)
    case blendShapeWeightsWithID(_ id: BlendShapeWeightsData.ID)
    case billboardBlendFactor
    case skeletalPose(_ id: String)
    case rootMotion

    /// A material of the entity the animation plays on, whose values are its bind targets.
    public static func material(_ index: Int) -> MaterialPath { MaterialPath(parts: [.material(index)]) }

    /// The entity with the name below the one the animation plays on.
    public static func entity(_ name: String) -> EntityPath { EntityPath(parts: [.entity(name)]) }

    /// The scene's anchor with the name.
    public static func anchorEntity(_ name: String) -> EntityPath { EntityPath(parts: [.anchorEntity(name)]) }

    /// The scene with the name.
    public static func scene(_ name: String) -> ScenePath { ScenePath(parts: [.scene(name)]) }

    /// A path to an entity, whose values are its bind targets.
    public struct EntityPath: Equatable, Sendable {
        var parts: [BindPath.Part]

        public func entity(_ name: String) -> EntityPath { EntityPath(parts: parts + [.entity(name)]) }
        public var transform: BindTarget { .path(BindPath(parts + [.transform])) }
        public var jointTransforms: BindTarget { .path(BindPath(parts + [.jointTransforms])) }
        public var opacity: BindTarget { .path(BindPath(parts + [.opacity])) }
        public func parameter(_ name: String) -> BindTarget { .path(BindPath(parts + [.parameter(name)])) }
        public var `self`: BindTarget { .path(BindPath(parts)) }
        public var rootMotion: BindTarget { .path(BindPath(parts + [.rootMotion])) }
        public var billboardBlendFactor: BindTarget { .path(BindPath(parts + [.billboardBlendFactor])) }
        public func blendShapeWeights() -> BindTarget { .path(BindPath(parts + [.blendShapeWeights])) }
        public func blendShapeWeightsAtIndex(_ index: Int = 0) -> BindTarget {
            .path(BindPath(parts + [.blendShapeWeightsAtIndex(index)]))
        }
        public func blendShapeWeightsWithID(_ id: BlendShapeWeightsData.ID) -> BindTarget {
            .path(BindPath(parts + [.blendShapeWeightsWithID(id)]))
        }
        public func skeletalPose(_ name: SkeletalPose.ID) -> BindTarget {
            .path(BindPath(parts + [.skeletalPose(name)]))
        }
        public func material(_ index: Int) -> MaterialPath { MaterialPath(parts: parts + [.material(index)]) }
        public func ikSolver(_ id: IKComponent.Solver.ID? = nil) -> IkSolverPath {
            IkSolverPath(parts: parts + [.ikSolver(id)])
        }
    }

    /// A path to a material, whose values are its bind targets: each a `Float`, or for a colour a `SIMD4<Float>` or
    /// `SIMD3<Float>`, in linear light.
    public struct MaterialPath: Equatable, Sendable {
        var parts: [BindPath.Part]

        private func parameter(_ name: String) -> BindTarget {
            .path(BindPath(parts + [.materialParameter(name)]))
        }

        public var baseColorTint: BindTarget { parameter("baseColorTint") }
        public var roughnessScale: BindTarget { parameter("roughnessScale") }
        public var metallicScale: BindTarget { parameter("metallicScale") }
        public var specularScale: BindTarget { parameter("specularScale") }
        public var sheenTint: BindTarget { parameter("sheenTint") }
        public var clearcoatScale: BindTarget { parameter("clearcoatScale") }
        public var clearcoatRoughnessScale: BindTarget { parameter("clearcoatRoughnessScale") }
        public var anisotropyLevelScale: BindTarget { parameter("anisotropyLevelScale") }
        public var anisotropyAngleScale: BindTarget { parameter("anisotropyAngleScale") }
        public var emissiveColor: BindTarget { parameter("emissiveColor") }
        public var emissiveIntensity: BindTarget { parameter("emissiveIntensity") }
        public var opacityThreshold: BindTarget { parameter("opacityThreshold") }
        public var customValue: BindTarget { parameter("customValue") }
        public var textureCoordinate: TextureCoordinateTransformPath {
            TextureCoordinateTransformPath(parts: parts, name: "textureCoordinate")
        }
        public var secondaryTextureCoordinate: TextureCoordinateTransformPath {
            TextureCoordinateTransformPath(parts: parts, name: "secondaryTextureCoordinate")
        }
    }

    /// A path to where a material's textures are put.
    public struct TextureCoordinateTransformPath: Equatable, Sendable {
        var parts: [BindPath.Part]
        var name: String

        public var offset: BindTarget { .path(BindPath(parts + [.materialParameter(name + ".offset")])) }
    }

    /// A path to an inverse kinematics solver, whose constraints' targets are its bind targets.
    public struct IkSolverPath: Equatable, Sendable {
        var parts: [BindPath.Part]

        /// Where the joint should be: a `Transform`.
        public func constraintTarget(_ constraintName: String) -> BindTarget {
            .path(BindPath(parts + [.ikConstraintTarget(.init(constraintName))]))
        }

        /// What the joint should look at: a `SIMD3<Float>`.
        public func constraintLookAtTarget(_ constraintName: String) -> BindTarget {
            .path(BindPath(parts + [.ikConstraintLookAtTarget(.init(constraintName))]))
        }
    }

    /// A path to a scene.
    public struct ScenePath: Equatable, Sendable {
        var parts: [BindPath.Part]

        public func anchorEntity(_ name: String) -> EntityPath { EntityPath(parts: parts + [.anchorEntity(name)]) }
        public var `self`: BindTarget { .path(BindPath(parts)) }
    }

    static let implied = BindTarget.internal(InternalBindPath(bindPath: ""))
}

/// Which value of which entity a bind target comes to.
enum ResolvedBindTarget: Hashable {
    case transform
    case opacity
    case parameter(String)
    /// A parameter's animated value, kept apart from its base.
    case animatedParameter(String)
    /// The joints of a pose, the first for nil.
    case joints(pose: String?)
    case blendShapes(BlendShapePlace)
    case billboardBlendFactor
    /// Where a skeleton's root would be had it moved instead of its entity.
    case rootMotion
    case material(Int, String)
    case constraintTarget(solver: IKComponent.Solver.ID?, IKComponent.Constraint.ID)
    case constraintLookAt(solver: IKComponent.Solver.ID?, IKComponent.Constraint.ID)
    case implied
    case unsupported
}

/// Which of an entity's sets of blend shape weights.
enum BlendShapePlace: Hashable {
    case index(Int)
    case id(String)
}

extension BindTarget {

    /// The entity and value the target names, from the entity the animation plays on.
    @MainActor
    func resolve(from entity: Entity) -> (entity: Entity, target: ResolvedBindTarget)? {
        switch self {
        case .internal: return (entity, .implied)
        case .transform: return (entity, .transform)
        case .opacity: return (entity, .opacity)
        case .parameter(let name): return (entity, .parameter(name))
        case .jointTransforms: return (entity, .joints(pose: nil))
        case .skeletalPose(let id): return (entity, .joints(pose: id))
        case .blendShapeWeights: return (entity, .blendShapes(.index(0)))
        case .blendShapeWeightsAtIndex(let index): return (entity, .blendShapes(.index(index)))
        case .blendShapeWeightsWithID(let id): return (entity, .blendShapes(.id(id)))
        case .billboardBlendFactor: return (entity, .billboardBlendFactor)
        case .rootMotion: return (entity, .rootMotion)
        case .path(let path):
            var current = entity
            var target = ResolvedBindTarget.implied
            var material = 0
            var solver: IKComponent.Solver.ID?
            for part in path.parts {
                switch part {
                case .scene(let name):
                    guard let scene = entity.scene, name.isEmpty || scene.name == name else { return nil }
                case .anchorEntity(let name):
                    guard let anchor = entity.scene?.anchorList.first(where: { $0.name == name }) else { return nil }
                    current = anchor
                case .entity(let name):
                    guard let found = current.findEntity(named: name) else { return nil }
                    current = found
                case .transform: target = .transform
                case .opacity: target = .opacity
                case .parameter(let name): target = .parameter(name)
                case .jointTransforms: target = .joints(pose: nil)
                case .skeletalPose(let id): target = .joints(pose: id)
                case .blendShapeWeights: target = .blendShapes(.index(0))
                case .blendShapeWeightsAtIndex(let index): target = .blendShapes(.index(index))
                case .blendShapeWeightsWithID(let id): target = .blendShapes(.id(id))
                case .billboardBlendFactor: target = .billboardBlendFactor
                case .rootMotion: target = .rootMotion
                case .material(let index):
                    material = index
                    target = .unsupported
                case .materialParameter(let name): target = .material(material, name)
                case .ikSolver(let id):
                    solver = id
                    target = .unsupported
                case .ikConstraintTarget(let id): target = .constraintTarget(solver: solver, id)
                case .ikConstraintLookAtTarget(let id): target = .constraintLookAt(solver: solver, id)
                }
            }
            return (current, target)
        }
    }
}

// MARK: - Definitions

/// What an animation plays and how it times, as RealityKit's `AnimationDefinition`.
///
/// Time runs through each definition so: it waits its `delay`, plays at its `speed` from its `offset`, and plays its
/// clip, from `trimStart` to `trimEnd`, for `trimDuration` (once, when that's nil), repeating as `repeatMode` says.
public protocol AnimationDefinition {
    var name: String { get set }
    var blendLayer: Int32 { get set }
    var fillMode: AnimationFillMode { get set }
    var bindTarget: BindTarget { get set }
    var trimStart: TimeInterval? { get set }
    var trimEnd: TimeInterval? { get set }
    var trimDuration: TimeInterval? { get set }
    var offset: TimeInterval { get set }
    var delay: TimeInterval { get set }
    var speed: Float { get set }
    var repeatMode: AnimationRepeatMode { get set }
    var duration: TimeInterval { get }
}

extension AnimationDefinition {

    /// The clip trimmed: from `start`, to `end`, or played for `duration`.
    public func trimmed(start: TimeInterval? = nil, end: TimeInterval? = nil, duration: TimeInterval? = nil) -> Self {
        var copy = self
        if let start { copy.trimStart = start }
        if let end { copy.trimEnd = end }
        if let duration { copy.trimDuration = duration }
        return copy
    }

    /// The clip repeated a number of times, which may be a fraction.
    public func repeated(count: TimeInterval) -> Self {
        var copy = self
        copy.repeatMode = repeatMode == .none ? .repeat : repeatMode
        copy.trimDuration = clipLength * count
        return copy
    }

    public func repeated(count: Int) -> Self { repeated(count: TimeInterval(count)) }

    public func repeatingForever() -> Self {
        var copy = self
        copy.repeatMode = repeatMode == .none ? .repeat : repeatMode
        copy.trimDuration = .infinity
        return copy
    }

    /// The length of one pass of the trimmed clip, in the definition's own time.
    var clipLength: TimeInterval {
        max((trimEnd ?? naturalLength) - (trimStart ?? 0), 0)
    }

    /// How long it plays in its parent's time: its delay, then its passes at its speed.
    var playingLength: TimeInterval {
        let passes = trimDuration ?? clipLength
        guard speed != 0 else { return passes == 0 ? delay : .infinity }
        return delay + passes / TimeInterval(abs(speed))
    }

    /// The length of the clip before trimming.
    var naturalLength: TimeInterval {
        (self as? any ComposedAnimation)?.childrenLength ?? duration
    }

    /// Where in its clip it is at a time in its parent's time, which pass that is, and whether it has ended. Nil before
    /// it starts, unless it fills backwards. Played backwards, by its own speed or by what plays it, each pass goes from
    /// its end to its start, as RealityKit was measured to do.
    ///
    /// `shown` is what it shows: the time in the clip, but where it ends with a whole pass of a repeat, as that's where
    /// the next would start.
    func clipTime(at parentTime: TimeInterval, isReversed: Bool = false)
        -> (time: TimeInterval, shown: TimeInterval, pass: Int, ended: Bool)? {
        let start = trimStart ?? 0
        var local = (isReversed ? abs(parentTime) : parentTime) - delay
        if local < 0 {
            guard fillMode.contains(.backwards) else { return nil }
            local = 0
        }
        local *= TimeInterval(abs(speed))
        let total = trimDuration ?? clipLength
        var ended = false
        if local >= total {
            local = total
            ended = true
        }
        let length = clipLength
        guard length > 0 else { return (start, start, 0, ended) }
        let isBackward = isReversed != (speed < 0)
        func place(_ phase: TimeInterval) -> TimeInterval { start + (isBackward ? length - phase : phase) }
        if repeatMode == .none {
            let time = start + min(max(isBackward ? max(min(total, length) - local, offset) : local + offset, 0), length)
            return (time, time, 0, ended)
        }
        let position = local + offset
        var pass = Int((position / length).rounded(.down))
        var phase = position - TimeInterval(pass) * length
        // The end of the last pass is the end of the clip, not the start of another.
        let isWhole = ended && phase == 0 && pass > 0
        if isWhole { pass -= 1; phase = length }
        guard repeatMode == .autoReverse else { return (place(phase), place(isWhole ? 0 : phase), pass, ended) }
        let time = place(pass % 2 == 0 ? phase : length - phase)
        return (time, time, pass, ended)
    }

    /// Whether it has played to its end at a time, which goes down from 0 when it's reversed.
    func hasPlayed(at parentTime: TimeInterval, isReversed: Bool) -> Bool {
        (isReversed ? -parentTime : parentTime) >= playingLength
    }
}

/// A definition made of other definitions, whose clip is as long as theirs.
protocol ComposedAnimation: AnimationDefinition {
    var childrenLength: TimeInterval { get }
}

/// Plays a value from one to another, as RealityKit's `FromToByAnimation`. Without `from` it starts from the value
/// the target holds; without `to`, it ends at `from` plus `by`, or at the target's value.
public struct FromToByAnimation<Value: AnimatableData>: AnimationDefinition {
    public var name: String
    public var blendLayer: Int32
    public var bindTarget: BindTarget
    public var fillMode: AnimationFillMode
    public var isAdditive: Bool
    public var timing: AnimationTimingFunction
    public var trimStart: TimeInterval?
    public var trimEnd: TimeInterval?
    public var trimDuration: TimeInterval?
    public var offset: TimeInterval
    public var delay: TimeInterval
    public var speed: Float
    public var repeatMode: AnimationRepeatMode
    public var duration: TimeInterval
    public var fromValue: Value?
    public var toValue: Value?
    public var byValue: Value?
    var mask = AnimationMask()

    public init(name: String = "", from: Value? = nil, to: Value? = nil, by: Value? = nil, duration: TimeInterval = 1.0,
                timing: AnimationTimingFunction = .linear, isAdditive: Bool = false, bindTarget: BindTarget? = nil,
                blendLayer: Int32 = 0, repeatMode: AnimationRepeatMode = .none, fillMode: AnimationFillMode = [],
                trimStart: TimeInterval? = nil, trimEnd: TimeInterval? = nil, trimDuration: TimeInterval? = nil,
                offset: TimeInterval = 0, delay: TimeInterval = 0, speed: Float = 1.0) {
        self.name = name
        self.fromValue = from
        self.toValue = to
        self.byValue = by
        self.duration = duration
        self.timing = timing
        self.isAdditive = isAdditive
        self.bindTarget = bindTarget ?? .implied
        self.blendLayer = blendLayer
        self.repeatMode = repeatMode
        self.fillMode = fillMode
        self.trimStart = trimStart
        self.trimEnd = trimEnd
        self.trimDuration = trimDuration
        self.offset = offset
        self.delay = delay
        self.speed = speed
    }
}

/// How a sampled animation moves between frames, as RealityKit's `TweenMode`.
public enum TweenMode: Hashable, Sendable {
    case hold
    case linear
}

/// Plays a value through frames at an interval, as RealityKit's `SampledAnimation`. The last frame holds for its own
/// interval, so the clip is the frame count times the interval.
public struct SampledAnimation<Value: AnimatableData>: AnimationDefinition {
    public var frames: [Value]
    public var name: String
    public var tweenMode: TweenMode
    public var frameInterval: Float
    public var isAdditive: Bool
    public var bindTarget: BindTarget
    public var blendLayer: Int32
    public var repeatMode: AnimationRepeatMode
    public var fillMode: AnimationFillMode
    public var trimStart: TimeInterval?
    public var trimEnd: TimeInterval?
    public var trimDuration: TimeInterval?
    public var offset: TimeInterval
    public var delay: TimeInterval
    public var speed: Float

    var mask = AnimationMask()

    private var givenStart: TimeInterval?
    private var givenEnd: TimeInterval?

    /// When its frames start: the first is held until then.
    public var start: TimeInterval {
        get { givenStart ?? 0 }
        set { givenStart = newValue }
    }

    /// When it ends, at its last frame, however far through the others it is: once they've all been shown, unless it's set.
    public var end: TimeInterval {
        get { givenEnd ?? TimeInterval(frames.count) * TimeInterval(frameInterval) }
        set { givenEnd = newValue }
    }

    /// Its end, by another name.
    public var duration: TimeInterval {
        get { end }
        set { end = newValue }
    }

    /// Which frame it's at, and how far on to the next, at a time in it.
    func framePosition(at time: TimeInterval) -> (index: Int, part: Float) {
        let last = max(frames.count - 1, 0), interval = TimeInterval(frameInterval)
        if time >= end { return (last, 0) }
        let position = interval > 0 ? max(time - start, 0) / interval : 0
        let index = Int(min(position, TimeInterval(last)))
        return (index, index < last ? Float(position - TimeInterval(index)) : 0)
    }

    public init(frames: [Value], name: String = "", tweenMode: TweenMode = .linear, frameInterval: Float = 1.0 / 30.0,
                isAdditive: Bool = false, bindTarget: BindTarget? = nil, blendLayer: Int32 = 0,
                repeatMode: AnimationRepeatMode = .none, fillMode: AnimationFillMode = [],
                trimStart: TimeInterval? = nil, trimEnd: TimeInterval? = nil, trimDuration: TimeInterval? = nil,
                offset: TimeInterval = 0, delay: TimeInterval = 0, speed: Float = 1.0) {
        self.frames = frames
        self.name = name
        self.tweenMode = tweenMode
        self.frameInterval = frameInterval
        self.isAdditive = isAdditive
        self.bindTarget = bindTarget ?? .implied
        self.blendLayer = blendLayer
        self.repeatMode = repeatMode
        self.fillMode = fillMode
        self.trimStart = trimStart
        self.trimEnd = trimEnd
        self.trimDuration = trimDuration
        self.offset = offset
        self.delay = delay
        self.speed = speed
    }
}

/// Circles the entity around an axis, as RealityKit's `OrbitAnimation`: it starts at `startTransform` and turns, with
/// its position, about the axis through the parent's origin.
public struct OrbitAnimation: AnimationDefinition {
    public var name: String
    public var duration: TimeInterval
    public var axis: SIMD3<Float>
    public var startTransform: Transform
    public var spinClockwise: Bool
    public var orientToPath: Bool
    public var rotationCount: Float
    public var bindTarget: BindTarget
    public var blendLayer: Int32
    public var repeatMode: AnimationRepeatMode
    public var fillMode: AnimationFillMode
    public var isAdditive: Bool
    public var trimStart: TimeInterval?
    public var trimEnd: TimeInterval?
    public var trimDuration: TimeInterval?
    public var offset: TimeInterval
    public var delay: TimeInterval
    public var speed: Float

    public init(name: String = "", duration: TimeInterval = 1.0, axis: SIMD3<Float> = [0, 1, 0],
                startTransform: Transform = Transform(), spinClockwise: Bool = true, orientToPath: Bool = false,
                rotationCount: Float = 1.0, bindTarget: BindTarget? = nil, blendLayer: Int32 = 0,
                repeatMode: AnimationRepeatMode = .none, fillMode: AnimationFillMode = [], isAdditive: Bool = false,
                trimStart: TimeInterval? = nil, trimEnd: TimeInterval? = nil, trimDuration: TimeInterval? = nil,
                offset: TimeInterval = 0, delay: TimeInterval = 0, speed: Float = 1.0) {
        self.name = name
        self.duration = duration
        self.axis = axis
        self.startTransform = startTransform
        self.spinClockwise = spinClockwise
        self.orientToPath = orientToPath
        self.rotationCount = rotationCount
        self.bindTarget = bindTarget ?? .implied
        self.blendLayer = blendLayer
        self.repeatMode = repeatMode
        self.fillMode = fillMode
        self.isAdditive = isAdditive
        self.trimStart = trimStart
        self.trimEnd = trimEnd
        self.trimDuration = trimDuration
        self.offset = offset
        self.delay = delay
        self.speed = speed
    }

    /// The transform a fraction of the way round.
    func transform(at fraction: Float) -> Transform {
        let angle = 2 * Float.pi * rotationCount * fraction * (spinClockwise ? -1 : 1)
        let turn = Quaternion(angle: angle, around: axis.normalized)
        var transform = startTransform
        transform.translation = turn.act(startTransform.translation)
        if orientToPath { transform.rotation = (turn * startTransform.rotation).normalized }
        return transform
    }
}

/// Plays definitions together, as RealityKit's `AnimationGroup`: its clip lasts as long as the longest of them.
public struct AnimationGroup: ComposedAnimation {
    public var group: [any AnimationDefinition]
    public var name: String
    public var blendLayer: Int32
    public var bindTarget: BindTarget
    public var fillMode: AnimationFillMode
    public var additive: Bool
    public var trimStart: TimeInterval?
    public var trimEnd: TimeInterval?
    public var trimDuration: TimeInterval?
    public var offset: TimeInterval
    public var delay: TimeInterval
    public var speed: Float
    public var repeatMode: AnimationRepeatMode

    public var duration: TimeInterval { childrenLength }

    var childrenLength: TimeInterval { group.map(\.playingLength).max() ?? 0 }

    public init(group: [any AnimationDefinition], name: String = "", repeatMode: AnimationRepeatMode = .none,
                fillMode: AnimationFillMode = [], trimStart: TimeInterval? = nil, trimEnd: TimeInterval? = nil,
                trimDuration: TimeInterval? = nil, offset: TimeInterval = 0, delay: TimeInterval = 0,
                speed: Float = 1.0) {
        self.group = group
        self.name = name
        self.blendLayer = 0
        self.bindTarget = .implied
        self.fillMode = fillMode
        self.additive = false
        self.trimStart = trimStart
        self.trimEnd = trimEnd
        self.trimDuration = trimDuration
        self.offset = offset
        self.delay = delay
        self.speed = speed
        self.repeatMode = repeatMode
    }
}

/// Plays another definition with timing of its own, as RealityKit's `AnimationView`: its clip is the other's whole
/// playing, delay and repeats included.
public struct AnimationView: ComposedAnimation {
    public var source: (any AnimationDefinition)?
    public var name: String
    public var blendLayer: Int32
    public var fillMode: AnimationFillMode
    public var bindTarget: BindTarget
    public var trimStart: TimeInterval?
    public var trimEnd: TimeInterval?
    public var trimDuration: TimeInterval?
    public var offset: TimeInterval
    public var delay: TimeInterval
    public var speed: Float
    public var repeatMode: AnimationRepeatMode

    /// How long it plays.
    public var duration: TimeInterval { playingLength }

    var childrenLength: TimeInterval { source?.playingLength ?? 0 }

    public init(source: any AnimationDefinition, name: String = "", bindTarget: BindTarget? = nil, blendLayer: Int32 = 0,
                repeatMode: AnimationRepeatMode = .none, fillMode: AnimationFillMode = [],
                trimStart: TimeInterval? = nil, trimEnd: TimeInterval? = nil, trimDuration: TimeInterval? = nil,
                offset: TimeInterval = 0, delay: TimeInterval = 0, speed: Float = 1.0) {
        self.source = source
        self.name = name
        self.bindTarget = bindTarget ?? .implied
        self.blendLayer = blendLayer
        self.repeatMode = repeatMode
        self.fillMode = fillMode
        self.trimStart = trimStart
        self.trimEnd = trimEnd
        self.trimDuration = trimDuration
        self.offset = offset
        self.delay = delay
        self.speed = speed
    }
}
