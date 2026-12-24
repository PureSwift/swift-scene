import Foundation
import SceneCore

// MARK: - Resources

/// An animation entities can play, as RealityKit's `AnimationResource`: a definition, made with `generate(with:)` or
/// read from a file.
@MainActor
public final class AnimationResource: Resource {

    public let name: String?

    public let definition: any AnimationDefinition

    package init(name: String?, definition: any AnimationDefinition) {
        self.name = name
        self.definition = definition
    }

    /// An animation playing a definition.
    public static func generate(with definition: any AnimationDefinition) throws -> AnimationResource {
        AnimationResource(name: definition.name, definition: definition)
    }

    /// The animations playing together, as long as the longest.
    public static func group(with resources: [AnimationResource]) throws -> AnimationResource {
        AnimationResource(name: "", definition: AnimationGroup(group: resources.map(\.definition)))
    }

    /// The animations playing one after another: each after those before it have played.
    public static func sequence(with resources: [AnimationResource]) throws -> AnimationResource {
        var definitions: [any AnimationDefinition] = []
        var start: TimeInterval = 0
        for (index, resource) in resources.enumerated() {
            definitions.append(index == 0 ? resource.definition : AnimationView(source: resource.definition, delay: start))
            start += resource.definition.playingLength
        }
        return AnimationResource(name: "", definition: AnimationGroup(group: definitions))
    }

    /// The animation played over and over for a time: forever by default.
    public func `repeat`(duration: TimeInterval = .infinity) -> AnimationResource {
        AnimationResource(name: name, definition: AnimationView(source: definition, name: definition.name,
                                                                repeatMode: .repeat, trimDuration: duration))
    }

    /// The animation played a number of times.
    public func `repeat`(count: Int) -> AnimationResource {
        `repeat`(duration: definition.playingLength * TimeInterval(count))
    }

    /// Keeps it in an entity, among the entity's `availableAnimations`.
    public func store(in entity: Entity) {
        entity.storedAnimations.append(self)
    }
}

// MARK: - Playback

/// One playing of an animation on an entity, as RealityKit's `AnimationPlaybackController`. Its entity's scene moves
/// it on as the scene updates.
///
/// Animations playing on the same values blend: each frame, those on lower blend layers go first, then, within a
/// layer, those that started first, and each mixes its value over what's beneath by its weight: its `blendFactor`,
/// times how far it is through the transition it started with or what's left of its blend-out, both eased. Beneath them
/// all is the value from before any of them played.
///
/// As RealityKit was measured to, it first shows at the update after it's played, at its start, and moves on from there
/// by each update's time. Pausing, resuming, stopping and changing its speed tell from the update after the next.
@MainActor
public final class AnimationPlaybackController: Hashable {

    public private(set) weak var entity: Entity?

    /// Seconds into the animation, at its speed. The scene's next update shows a time it's set to.
    public var time: TimeInterval {
        get { soughtTime ?? currentTime }
        set { soughtTime = newValue }
    }

    /// How fast it plays: 1 is the animation's own pace.
    public var speed: Float = 1

    /// How much of its value it mixes over those beneath it, 0 to 1.
    public var blendFactor: Float = 1

    public private(set) var isPaused = false

    /// Whether it has ended, by playing to its end or by being stopped.
    public private(set) var isComplete = false

    /// Whether it was stopped, or ended by another animation.
    public private(set) var isStopped = false

    /// How long it plays, repeats included.
    public var duration: TimeInterval { definition?.playingLength ?? 0 }

    /// Until the scene's next update after it ends.
    public var isValid: Bool { entity != nil && player != nil && !isOver }

    public var isPlaying: Bool { isValid && !isPaused && !isComplete }

    /// Told how the behaviour tree's action it plays is getting on.
    var actionResult: ((ActionResult) -> Void)?

    #if (canImport(CoreMedia) && canImport(Darwin))
    /// A clock it plays by that isn't the scene's.
    var ownClock: ClockSteps?
    #endif

    private let definition: (any AnimationDefinition)?
    private let player: (any AnimationPlayer)?
    private var currentTime: TimeInterval = 0
    private var soughtTime: TimeInterval?
    private var lastPass = 0
    /// Whether it has shown.
    private var hasBegun = false
    /// Whether the last update showed its end.
    private var hasReachedEnd = false
    /// Whether it's done with, and its scene drops it.
    private var isOver = false
    /// The pace the next update moves it on at, and whether that's paused: as they were set by the last one.
    private var pace: (speed: Float, isPaused: Bool) = (1, false)
    /// Whether it last moved backwards.
    private var isReversed = false

    /// Its blend layer: its definition's, offset as it was played.
    let layer: Int
    /// When it started among the scene's animations: later ones mix over earlier ones on the same layer.
    let order: Int
    private static var started = 0

    /// How long it blends in over, and how much of itself it has by now.
    private let transitionDuration: TimeInterval
    private var transitionWeight: Float = 1
    /// Whether its time has been past the end of that, from where it shows whole.
    private var hasBlendedIn = false
    private let separatesAnimatedValue: Bool
    /// How long it blends out over, how far through that it is, less as it plays backwards: nil until an update since it
    /// was asked to; and how much of it that leaves, nil until it moves on from there.
    private var blendOut: (duration: TimeInterval, passed: TimeInterval?, weight: Float?)?

    init(entity: Entity?, definition: (any AnimationDefinition)?, player: (any AnimationPlayer)?,
         layer: Int = 0, transitionDuration: TimeInterval = 0, separatesAnimatedValue: Bool = false) {
        self.separatesAnimatedValue = separatesAnimatedValue
        self.entity = entity
        self.definition = definition
        self.player = player
        self.layer = layer
        self.transitionDuration = max(transitionDuration, 0)
        Self.started += 1
        order = Self.started
    }

    /// How much of its value it mixes over those beneath it now. Blending out takes the place of blending in.
    var weight: Float {
        let weight = max(min(blendFactor, 1), 0)
        if let left = blendOut?.weight { return weight * left }
        return weight * transitionWeight
    }

    private static func eased(_ time: TimeInterval, over duration: TimeInterval) -> Float {
        guard duration > 0 else { return 1 }
        let part = Float(max(min(time / duration, 1), 0))
        return part * part * (3 - 2 * part)
    }

    public func pause() {
        guard isValid, !isPaused else { return }
        isPaused = true
        player?.playbackChanged(.paused, self)
    }

    public func resume() {
        guard isValid, isPaused else { return }
        isPaused = false
        player?.playbackChanged(.resumed, self)
    }

    /// Stops it. The scene's next update shows it a last time, and then what it animates stays as it is.
    public func stop() {
        guard isValid, !isStopped else { return }
        isStopped = true
        isComplete = true
    }

    /// Blends it out over a time, as it plays on, then stops it; at once for no time.
    public func stop(blendOutDuration: TimeInterval) {
        guard isValid, !isStopped else { return }
        guard blendOutDuration > 0 else { return stop() }
        blendOut = (blendOutDuration, nil, nil)
    }

    /// Ends it without telling anyone, as its entity leaves the scene.
    func end() {
        guard isValid else { return }
        isStopped = true
        isComplete = true
        isOver = true
        player?.playbackChanged(.terminated, self)
    }

    /// Plays on by a time step, then gives its values at its weight to the mixer. A paused animation holds its pose.
    func advance(by deltaTime: TimeInterval, into mixer: AnimationMixer) {
        guard isValid, let definition, let player else { return }
        // Stopped before it ever showed, it never does.
        guard hasBegun || !isStopped else { return finish(player) }
        if hasReachedEnd, soughtTime == nil, !isStopped {
            isComplete = true
            entity?.scene?.post(AnimationEvents.PlaybackCompleted(playbackController: self))
            return finish(player)
        }
        #if (canImport(CoreMedia) && canImport(Darwin))
        // Its own clock, or its entity's, in place of the scene's time.
        if ownClock == nil, let chosen = entity?.chosenAnimationClock { ownClock = ClockSteps(chosen) }
        let deltaTime = ownClock?.step() ?? deltaTime
        #endif
        var moved: TimeInterval = 0
        let hadBegun = hasBegun
        if hasBegun {
            let step = deltaTime * TimeInterval(pace.speed)
            if !pace.isPaused { moved = step }
            if let out = blendOut {
                // It blends out even while it's paused.
                // Backwards, RealityKit's has as much of it as forwards it has lost.
                let passed = out.passed.map { $0 + step } ?? 0, part = Self.eased(abs(passed), over: out.duration)
                blendOut = (out.duration, passed, out.passed == nil ? nil : pace.speed < 0 ? part : 1 - part)
                if let before = out.passed, abs(before) >= out.duration {
                    isStopped = true
                    isComplete = true
                    return finish(player, tells: true)
                }
            }
        } else {
            hasBegun = true
            entity?.scene?.post(AnimationEvents.PlaybackStarted(playbackController: self))
        }
        if transitionDuration > 0 {
            // By the animation's time, and backwards by how far that is from the transition's end, as RealityKit has it.
            let time = abs(currentTime + moved)
            if time > transitionDuration { hasBlendedIn = true }
            transitionWeight = hasBlendedIn ? 1 : Self.eased(hadBegun && pace.speed < 0 ? transitionDuration - time : time, over: transitionDuration)
        }
        let isSeeking = soughtTime != nil
        isReversed = (hadBegun ? pace.speed : speed) < 0
        currentTime = soughtTime ?? currentTime + moved
        soughtTime = nil
        pace = (speed, isPaused)
        player.apply(at: currentTime, into: output(mixer, deltaTime: isSeeking ? 0 : abs(moved), isSeeking: isSeeking))
        if isStopped { return finish(player, tells: true) }
        hasReachedEnd = definition.hasPlayed(at: currentTime, isReversed: isReversed)
        if let pass = definition.clipTime(at: currentTime, isReversed: isReversed)?.pass, pass != lastPass {
            lastPass = pass
            entity?.scene?.post(AnimationEvents.PlaybackLooped(playbackController: self))
        }
    }

    private func finish(_ player: any AnimationPlayer, tells: Bool? = nil) {
        isOver = true
        player.playbackChanged(.terminated, self)
        if tells ?? hasBegun { entity?.scene?.post(AnimationEvents.PlaybackTerminated(playbackController: self)) }
    }

    private func output(_ mixer: AnimationMixer, deltaTime: TimeInterval = 0, isSeeking: Bool = false) -> AnimationOutput {
        AnimationOutput(mixer: mixer, weight: weight, layer: layer, order: order,
                        separatesAnimatedValue: separatesAnimatedValue, controller: self, deltaTime: deltaTime,
                        isSeeking: isSeeking, isLast: isStopped, isReversed: isReversed)
    }

    public nonisolated static func == (lhs: AnimationPlaybackController, rhs: AnimationPlaybackController) -> Bool {
        lhs === rhs
    }

    public nonisolated func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(self))
    }
}

/// What animations tell a scene's subscribers, as RealityKit's `AnimationEvents`.
public enum AnimationEvents {

    public struct PlaybackStarted: Event, EntityEvent {
        public let playbackController: AnimationPlaybackController
        @MainActor public var eventEntity: Entity? { playbackController.entity }
    }

    public struct PlaybackCompleted: Event, EntityEvent {
        public let playbackController: AnimationPlaybackController
        @MainActor public var eventEntity: Entity? { playbackController.entity }
    }

    public struct PlaybackLooped: Event, EntityEvent {
        public let playbackController: AnimationPlaybackController
        @MainActor public var eventEntity: Entity? { playbackController.entity }
    }

    /// An animation is about to move an entity on as its skeleton's root moves.
    public struct RootMotionDidUpdate: Event, EntityEvent {
        public let entity: Entity
        public let deltaTime: TimeInterval

        /// How far the root moved, in the entity's space.
        public let rootMotionTransform: Transform
        let answer: Answer

        final class Answer: @unchecked Sendable {
            var suppresses = false
        }

        /// Whether the entity is left where it is, for whoever hears this to move.
        public var suppressesAutomaticApplication: Bool {
            get { answer.suppresses }
            nonmutating set { answer.suppresses = newValue }
        }

        @MainActor public var eventEntity: Entity? { entity }
    }

    /// Every skeleton has its pose for the frame.
    public struct SkeletalPoseUpdateComplete: Event {
        public let deltaTime: Float
    }

    public struct PlaybackTerminated: Event, EntityEvent {
        public let playbackController: AnimationPlaybackController
        @MainActor public var eventEntity: Entity? { playbackController.entity }
    }
}

// MARK: - Entities

extension Entity {

    /// The animations stored in it: those read from its file, and those stored with `AnimationResource.store(in:)`.
    public var availableAnimations: [AnimationResource] { storedAnimations }

    /// Plays an animation on it. It plays only in a scene: outside one the controller isn't valid and nothing moves.
    ///
    /// It plays on its definition's blend layer plus `blendLayerOffset`, and blends in over `transitionDuration`.
    /// The animations already playing on the entity stop: all of them, those on its layer for
    /// `.replace(applyToAllLayers: false)`, or none for `.compose`. It blends in over the values they stop at. Animated
    /// values go into its components, where they stay when the animations end; with
    /// `separateAnimatedValue`, a parameter keeps its base value and gets an animated one; other targets have only one.
    @discardableResult
    public func playAnimation(_ animation: AnimationResource, transitionDuration: TimeInterval = 0,
                              blendLayerOffset: Int = 0, separateAnimatedValue: Bool = false,
                              startsPaused: Bool = false,
                              handoffType: AnimationHandoffType = .default) -> AnimationPlaybackController {
        guard let scene else {
            return AnimationPlaybackController(entity: self, definition: nil, player: nil)
        }
        let layer = Int(animation.definition.blendLayer) + blendLayerOffset
        for controller in scene.animationControllers where controller.entity === self && controller.isValid {
            switch handoffType.kind {
            case .compose: continue
            case .stop: controller.stop()
            case .replace(let allLayers, _):
                if allLayers || controller.layer == layer { controller.stop() }
            }
        }
        let player = animation.definition.makePlayer(on: self)
        let controller = AnimationPlaybackController(entity: self, definition: animation.definition, player: player,
                                                     layer: layer, transitionDuration: transitionDuration,
                                                     separatesAnimatedValue: separateAnimatedValue)
        scene.animationControllers.append(controller)
        if startsPaused { controller.pause() }
        return controller
    }

    @discardableResult
    public func playAnimation(_ animation: AnimationResource, transitionDuration: TimeInterval,
                              startsPaused: Bool) -> AnimationPlaybackController {
        playAnimation(animation, transitionDuration: transitionDuration, blendLayerOffset: 0, startsPaused: startsPaused)
    }

    /// Plays the first available animation with the name, its own or, when `recursive`, one below it.
    @discardableResult
    public func playAnimation(named animationName: String, transitionDuration: TimeInterval = 0,
                              startsPaused: Bool = false, recursive: Bool = true) -> AnimationPlaybackController {
        var found: (Entity, AnimationResource)?
        func search(_ entity: Entity) {
            guard found == nil else { return }
            let library = entity.components[AnimationLibraryComponent.self]
            if let animation = library?.animations[animationName]
                ?? entity.storedAnimations.first(where: { $0.name == animationName }) {
                found = (entity, animation)
                return
            }
            if recursive { entity.childList.forEach(search) }
        }
        search(self)
        guard let (entity, animation) = found else {
            return AnimationPlaybackController(entity: self, definition: nil, player: nil)
        }
        return entity.playAnimation(animation, transitionDuration: transitionDuration, startsPaused: startsPaused)
    }

    /// Stops its animations, and those below it when `recursive`.
    public func stopAllAnimations(recursive: Bool = true) {
        guard let scene else { return }
        for controller in scene.animationControllers where controller.isValid {
            guard let entity = controller.entity else { continue }
            if entity === self || (recursive && entity.isDescendant(of: self)) { controller.stop() }
        }
    }

    /// Moves it to a transform relative to an entity over a time, with a timing function.
    @discardableResult
    public func move(to target: Transform, relativeTo referenceEntity: Entity?, duration: TimeInterval,
                     timingFunction: AnimationTimingFunction = .default) -> AnimationPlaybackController {
        let saved = transform
        move(to: target, relativeTo: referenceEntity)
        let local = transform
        transform = saved
        let animation = FromToByAnimation<Transform>(to: local, duration: duration, timing: timingFunction,
                                                     bindTarget: .transform)
        return playAnimation(AnimationResource(name: "", definition: animation))
    }

    @discardableResult
    public func move(to target: Matrix4x4, relativeTo referenceEntity: Entity?, duration: TimeInterval,
                     timingFunction: AnimationTimingFunction = .default) -> AnimationPlaybackController {
        move(to: Transform(matrix: target), relativeTo: referenceEntity, duration: duration,
             timingFunction: timingFunction)
    }
}

extension Scene {

    /// Plays its animations on by a time step and blends their values into their entities, dropping those that have
    /// ended.
    func advanceAnimations(by deltaTime: TimeInterval) {
        for controller in animationControllers { controller.advance(by: deltaTime, into: animationMixer) }
        animationDeltaTime = deltaTime
        animationMixer.resolve()
        animationControllers.removeAll { !$0.isValid }
        if hasSubscribers(to: AnimationEvents.SkeletalPoseUpdateComplete.self) {
            post(AnimationEvents.SkeletalPoseUpdateComplete(deltaTime: Float(deltaTime)))
        }
    }

    /// Ends the animations of an entity and those below it, as they leave the scene.
    func endAnimations(below entity: Entity) {
        for controller in animationControllers {
            guard let animated = controller.entity else { continue }
            if animated === entity || animated.isDescendant(of: entity) { controller.end() }
        }
        animationControllers.removeAll { !$0.isValid }
    }
}

// MARK: - Players

/// Mixes a value over the one beneath it by a weight; both are of the target's type.
typealias ValueMerge = (_ beneath: Any, _ value: Any, _ weight: Float) -> Any

/// Where an animation's values go, and how much of each mixes over what's beneath it.
@MainActor
struct AnimationOutput {
    let mixer: AnimationMixer
    let weight: Float
    let layer: Int
    let order: Int
    /// Whether parameters' animated values are kept apart from their base values.
    var separatesAnimatedValue = false

    /// What's playing it, and how far it moved on since its values were last written.
    var controller: AnimationPlaybackController?
    var deltaTime: TimeInterval = 0
    /// Whether its time was set rather than played to.
    var isSeeking = false
    /// Whether it's stopped, and its values are its last.
    var isLast = false
    /// Whether what plays it goes backwards.
    var isReversed = false
    /// Takes the place of writing a value, for an animation whose values another takes.
    var capture: ((Any, ResolvedBindTarget, Entity, ValueMerge?) -> Void)?

    /// Writes a value; `merge`, where there is one, mixes it over what's beneath instead of the value's own mixing, for
    /// an animation of only part of the value.
    func write<V: Interpolable>(_ value: V, to kind: ResolvedBindTarget, on target: Entity, merge: ValueMerge? = nil) {
        if let capture { return capture(value, kind, target, merge) }
        var kind = kind
        if separatesAnimatedValue, case .parameter(let name) = kind { kind = .animatedParameter(name) }
        mixer.contribute(value, to: kind, on: target, weight: weight, layer: layer, order: order,
                         isLast: isLast, merge: merge)
    }

    /// Whether its pose is the one that shows where poses can't mix, as a deformed mesh can't: from half its weight.
    var isDominant: Bool { weight >= 0.5 }
}

/// A scene's animated values: what each animation gives each value in an update, mixed in layer and start order over the
/// value from before they played, then written.
@MainActor
final class AnimationMixer {

    private struct Key: Hashable {
        let entity: ObjectIdentifier
        let kind: ResolvedBindTarget
        let type: ObjectIdentifier
    }

    private var entries: [Key: any MixedValue] = [:]
    private var keys: [Key] = []

    func contribute<V: Interpolable>(_ value: V, to kind: ResolvedBindTarget, on target: Entity, weight: Float,
                                     layer: Int, order: Int, isLast: Bool = false, merge: ValueMerge? = nil) {
        let key = Key(entity: ObjectIdentifier(target), kind: kind, type: ObjectIdentifier(V.self))
        let entry: MixedValueOf<V>
        if let known = entries[key] as? MixedValueOf<V>, known.target === target {
            entry = known
        } else {
            if entries[key] == nil { keys.append(key) }
            entry = MixedValueOf<V>(target: target, kind: kind)
            entries[key] = entry
        }
        entry.contributions.append(.init(layer: layer, order: order, weight: weight, value: value, isLast: isLast,
                                         merge: merge))
    }

    /// Mixes each value's contributions and writes it, and forgets the values nothing animates any more.
    func resolve() {
        keys.removeAll { key in
            if entries[key]?.resolve() == true { return false }
            entries[key] = nil
            return true
        }
    }
}

@MainActor
private protocol MixedValue: AnyObject {
    /// Whether anything animated it.
    func resolve() -> Bool
}

@MainActor
private final class MixedValueOf<V: Interpolable>: MixedValue {

    struct Contribution {
        let layer: Int
        let order: Int
        let weight: Float
        let value: V
        let isLast: Bool
        let merge: ValueMerge?
    }

    private(set) weak var target: Entity?
    let kind: ResolvedBindTarget
    var contributions: [Contribution] = []

    /// What's beneath the animations, what they last made of it, and which those were, by their order.
    private var base: V?
    private var mixed: V?
    private var playing: Set<Int> = []

    init(target: Entity, kind: ResolvedBindTarget) {
        self.target = target
        self.kind = kind
    }

    func resolve() -> Bool {
        guard let target, !contributions.isEmpty else { return false }
        defer { contributions.removeAll() }
        var layers = contributions.sorted { ($0.layer, $0.order) < ($1.layer, $1.order) }
        if playing.isEmpty || kind == .rootMotion {
            base = V.read(kind, on: target)
        } else if !layers.contains(where: { playing.contains($0.order) && !$0.isLast }) {
            // All that played have stopped: what they left is what's beneath those that play now.
            let last = layers.filter(\.isLast)
            base = last.isEmpty ? mixed ?? base : mix(last)
            layers.removeAll(where: \.isLast)
        }
        mixed = mix(layers)
        playing = Set(layers.lazy.filter { !$0.isLast }.map(\.order))
        if let mixed { V.write(mixed, to: kind, on: target) }
        return true
    }

    private func mix(_ layers: [Contribution]) -> V? {
        var value = base
        for layer in layers where layer.weight > 0 {
            if let merge = layer.merge, let beneath = value {
                value = merge(beneath, layer.value, layer.weight) as? V ?? value
            } else if layer.weight < 1, let beneath = value {
                value = V.mix(beneath, layer.value, layer.weight)
            } else {
                value = layer.value
            }
        }
        return value
    }
}

/// Plays a definition on an entity: poses what it animates at a time in its parent's time.
@MainActor
protocol AnimationPlayer {
    func apply(at time: TimeInterval, into output: AnimationOutput)

    /// Told when what's playing it pauses, resumes or ends.
    func playbackChanged(_ change: PlaybackChange, _ controller: AnimationPlaybackController)
}

extension AnimationPlayer {
    func playbackChanged(_ change: PlaybackChange, _ controller: AnimationPlaybackController) {}
}

enum PlaybackChange {
    case paused, resumed, terminated
}

/// A definition whose player isn't a sampler.
protocol PlayerMakingAnimation: AnimationDefinition {
    @MainActor func makeOwnPlayer(on entity: Entity) -> any AnimationPlayer
}

/// Poses the bound values at a time in the clip, in a pass of it, into an output.
typealias AnimationSampler = (TimeInterval, Int, AnimationOutput) -> Void

/// A definition that makes its own player.
protocol PlayableAnimation: AnimationDefinition {
    @MainActor func makeSampler(on entity: Entity) -> AnimationSampler?
}

/// Applies a definition's timing, then its sampler or its children.
struct DefinitionPlayer: AnimationPlayer {
    let definition: any AnimationDefinition
    let sampler: AnimationSampler?
    let children: [any AnimationPlayer]

    func apply(at time: TimeInterval, into output: AnimationOutput) {
        guard let place = definition.clipTime(at: time, isReversed: output.isReversed) else { return }
        // What it's made of goes by its clip's time.
        var output = output
        output.isReversed = false
        sampler?(place.shown, place.pass, output)
        for child in children { child.apply(at: place.shown, into: output) }
    }

    func playbackChanged(_ change: PlaybackChange, _ controller: AnimationPlaybackController) {
        for child in children { child.playbackChanged(change, controller) }
    }
}

extension AnimationDefinition {

    @MainActor
    func makePlayer(on entity: Entity) -> any AnimationPlayer {
        var entity = entity
        if self is AnimationGroup || self is AnimationView, case .path = bindTarget {
            // Bound to an entity alone, what it's made of plays on that one, as in the animations RealityKit makes of
            // a file's.
            guard let bound = bindTarget.resolve(from: entity) else { return DefinitionPlayer(definition: self, sampler: nil, children: []) }
            if bound.target == .implied { entity = bound.entity }
        }
        if let group = self as? AnimationGroup {
            return DefinitionPlayer(definition: self, sampler: nil, children: group.group.map { $0.makePlayer(on: entity) })
        }
        if let view = self as? AnimationView {
            return DefinitionPlayer(definition: self, sampler: nil,
                                    children: view.source.map { [$0.makePlayer(on: entity)] } ?? [])
        }
        if let own = self as? any PlayerMakingAnimation { return own.makeOwnPlayer(on: entity) }
        let sampler = (self as? any PlayableAnimation)?.makeSampler(on: entity)
        return DefinitionPlayer(definition: self, sampler: sampler, children: [])
    }
}

/// The value a target holds and how to write it, for a value type. A parameter nobody has set has the other value.
@MainActor
func bind<Value: Interpolable>(_ type: Value.Type, _ bindTarget: BindTarget,
                                       on entity: Entity,
                                       otherwise: Value? = nil) -> (Entity, ResolvedBindTarget, Value)? {
    guard let (target, resolved) = bindTarget.resolve(from: entity) else { return nil }
    var kind = resolved
    if kind == .implied {
        if Value.self == Transform.self { kind = .transform }
        else if Value.self == Float.self { kind = .opacity }
        else if Value.self == JointTransforms.self { kind = .joints(pose: nil) }
        else if Value.self == BlendShapeWeights.self { kind = .blendShapes(.index(0)) }
        else { kind = .unsupported }
    }
    guard kind != .unsupported, let base = Value.read(kind, on: target) ?? otherwise else { return nil }
    return (target, kind, base)
}

extension FromToByAnimation: PlayableAnimation {

    @MainActor
    func makeSampler(on entity: Entity) -> AnimationSampler? {
        guard let interpolable = Value.self as? any Interpolable.Type else { return nil }
        return makeSampler(interpolable, on: entity)
    }

    @MainActor
    private func makeSampler<V: Interpolable>(_ type: V.Type, on entity: Entity) -> AnimationSampler? {
        guard let (target, kind, bound) = bind(V.self, bindTarget, on: entity,
                                               otherwise: (fromValue ?? toValue ?? byValue) as? V) else { return nil }
        let places = mask.places(in: target, kind)
        let base = mask.picked(from: bound, places)
        let from = (fromValue as? V) ?? base
        let to = (toValue as? V) ?? (byValue as? V).map { V.add(from, $0) } ?? base
        let length = duration
        let timing = timing
        let additive = isAdditive
        let merge = mask.merge(places)
        return { clip, _, output in
            let fraction = length > 0 ? Float(clip / length) : 1
            var value = V.mix(from, to, timing.progress(fraction))
            if additive { value = V.add(base, value) }
            output.write(value, to: kind, on: target, merge: merge)
        }
    }
}

extension SampledAnimation: PlayableAnimation {

    @MainActor
    func makeSampler(on entity: Entity) -> AnimationSampler? {
        guard let interpolable = Value.self as? any Interpolable.Type else { return nil }
        return makeSampler(interpolable, on: entity)
    }

    @MainActor
    private func makeSampler<V: Interpolable>(_ type: V.Type, on entity: Entity) -> AnimationSampler? {
        let frames = frames.compactMap { $0 as? V }
        guard let first = frames.first,
              let (target, kind, bound) = bind(V.self, bindTarget, on: entity, otherwise: first) else { return nil }
        let places = mask.places(in: target, kind)
        let base = mask.picked(from: bound, places)
        let merge = mask.merge(places)
        if kind == .rootMotion, let moves = frames as? [Transform] {
            return rootMotionSampler(moves, on: target)
        }
        let linear = tweenMode == .linear
        let additive = isAdditive
        return { clip, _, output in
            let (index, part) = framePosition(at: clip)
            var value = frames[index]
            if linear, part > 0 { value = V.mix(frames[index], frames[index + 1], part) }
            if additive { value = V.add(base, value) }
            output.write(value, to: kind, on: target, merge: merge)
        }
    }
}

extension SampledAnimation {

    /// Moves the entity on by how far its root has gone since the last frame, whatever's played between.
    @MainActor
    private func rootMotionSampler(_ moves: [Transform], on target: Entity) -> AnimationSampler {
        func move(at clip: TimeInterval) -> Transform {
            let (index, part) = framePosition(at: clip)
            return part > 0 ? Transform.mix(moves[index], moves[index + 1], part) : moves[index]
        }
        func step(from start: Transform, to end: Transform) -> Matrix4x4 { (start.matrix.inverted ?? .identity) * end.matrix }
        let first = trimStart ?? 0, last = trimEnd ?? duration
        let loops = repeatMode == .repeat || repeatMode == .cumulative
        var before: (clip: TimeInterval, pass: Int)?
        return { clip, pass, output in
            defer { before = (clip, pass) }
            guard var before, !output.isSeeking else { return }
            // Ending with a whole pass, it shows the clip's start, but moves as far as its end.
            if loops, pass == before.pass, clip == first, before.clip > clip { before.pass -= 1 }
            var moved = step(from: move(at: before.clip), to: move(at: clip))
            if loops, pass > before.pass {
                // Out the end of one pass, through any whole ones between, and into this one.
                moved = step(from: move(at: before.clip), to: move(at: last))
                for _ in 1..<max(pass - before.pass, 1) { moved = moved * step(from: move(at: first), to: move(at: last)) }
                moved = moved * step(from: move(at: first), to: move(at: clip))
            }
            output.write(Transform(matrix: moved), to: .rootMotion, on: target)
        }
    }
}

extension OrbitAnimation: PlayableAnimation {

    @MainActor
    func makeSampler(on entity: Entity) -> AnimationSampler? {
        guard let (target, kind, base) = bind(Transform.self, bindTarget, on: entity) else { return nil }
        let length = duration
        let additive = isAdditive
        return { clip, _, output in
            var value = transform(at: length > 0 ? Float(clip / length) : 1)
            if additive { value = Transform.add(base, value) }
            output.write(value, to: kind, on: target)
        }
    }
}
