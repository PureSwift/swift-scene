import Foundation
import SceneCore

// MARK: - Resources

/// An animation entities can play, as RealityKit's `AnimationResource`: a definition, made with `generate(with:)` or
/// read from a file.
@MainActor
public final class AnimationResource {

    public let name: String?

    public let definition: any AnimationDefinition

    init(name: String?, definition: any AnimationDefinition) {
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
@MainActor
public final class AnimationPlaybackController: Hashable {

    public private(set) weak var entity: Entity?

    /// Seconds into the animation, at its speed.
    public var time: TimeInterval {
        didSet { if isPlaying || isPaused { player?.apply(at: time) } }
    }

    /// How fast it plays: 1 is the animation's own pace.
    public var speed: Float = 1

    /// Kept, not used: animations don't blend yet.
    public var blendFactor: Float = 1

    public private(set) var isPaused = false

    /// Whether it played to its end.
    public private(set) var isComplete = false

    /// Whether it was stopped, or ended by another animation.
    public private(set) var isStopped = false

    /// How long it plays, repeats included.
    public var duration: TimeInterval { definition?.playingLength ?? 0 }

    public var isValid: Bool { entity != nil && player != nil && !isComplete && !isStopped }

    public var isPlaying: Bool { isValid && !isPaused }

    private let definition: (any AnimationDefinition)?
    private let player: (any AnimationPlayer)?
    private var lastPass = 0

    init(entity: Entity?, definition: (any AnimationDefinition)?, player: (any AnimationPlayer)?) {
        self.entity = entity
        self.definition = definition
        self.player = player
        self.time = 0
    }

    public func pause() {
        guard isValid else { return }
        isPaused = true
    }

    public func resume() {
        guard isValid else { return }
        isPaused = false
    }

    /// Stops it where it is.
    public func stop() {
        guard isValid else { return }
        isStopped = true
        entity?.scene?.post(AnimationEvents.PlaybackTerminated(playbackController: self))
    }

    /// Stops it; animations don't blend out yet, so it stops at once.
    public func stop(blendOutDuration: TimeInterval) {
        stop()
    }

    /// Ends it without telling anyone, as its entity leaves the scene.
    func end() {
        isStopped = true
    }

    /// Plays on by a time step.
    func advance(by deltaTime: TimeInterval) {
        guard isPlaying, let definition, let player else { return }
        time += deltaTime * TimeInterval(speed)
        player.apply(at: time)
        if let pass = definition.clipTime(at: time)?.pass, pass > lastPass {
            lastPass = pass
            entity?.scene?.post(AnimationEvents.PlaybackLooped(playbackController: self))
        }
        if time >= definition.playingLength {
            isComplete = true
            entity?.scene?.post(AnimationEvents.PlaybackCompleted(playbackController: self))
        }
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
    /// The animation replaces those playing on it unless `handoffType` is `.compose`. Animations don't blend yet, so
    /// `transitionDuration` and `blendLayerOffset` are kept but not used, and animated values go straight into its
    /// components.
    @discardableResult
    public func playAnimation(_ animation: AnimationResource, transitionDuration: TimeInterval = 0,
                              blendLayerOffset: Int = 0, separateAnimatedValue: Bool = false,
                              startsPaused: Bool = false,
                              handoffType: AnimationHandoffType = .default) -> AnimationPlaybackController {
        guard let scene else {
            return AnimationPlaybackController(entity: self, definition: nil, player: nil)
        }
        if handoffType.kind != .compose {
            for controller in scene.animationControllers where controller.entity === self && controller.isValid {
                controller.stop()
            }
        }
        let player = animation.definition.makePlayer(on: self)
        let controller = AnimationPlaybackController(entity: self, definition: animation.definition, player: player)
        scene.animationControllers.append(controller)
        if startsPaused { controller.pause() }
        player.apply(at: 0)
        scene.post(AnimationEvents.PlaybackStarted(playbackController: controller))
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
            if let animation = entity.storedAnimations.first(where: { $0.name == animationName }) {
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

    /// Plays its animations on by a time step, dropping those that have ended.
    func advanceAnimations(by deltaTime: TimeInterval) {
        for controller in animationControllers { controller.advance(by: deltaTime) }
        animationControllers.removeAll { !$0.isValid && !$0.isPaused }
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

/// Plays a definition on an entity: poses what it animates at a time in its parent's time.
@MainActor
protocol AnimationPlayer {
    func apply(at time: TimeInterval)
}

/// A definition that makes its own player.
protocol PlayableAnimation: AnimationDefinition {
    /// Poses the bound values at a time in the clip, in a pass of it.
    @MainActor func makeSampler(on entity: Entity) -> ((TimeInterval, Int) -> Void)?
}

/// Applies a definition's timing, then its sampler or its children.
struct DefinitionPlayer: AnimationPlayer {
    let definition: any AnimationDefinition
    let sampler: ((TimeInterval, Int) -> Void)?
    let children: [any AnimationPlayer]

    func apply(at time: TimeInterval) {
        guard let (clip, pass, _) = definition.clipTime(at: time) else { return }
        sampler?(clip, pass)
        for child in children { child.apply(at: clip) }
    }
}

extension AnimationDefinition {

    @MainActor
    func makePlayer(on entity: Entity) -> any AnimationPlayer {
        if let group = self as? AnimationGroup {
            return DefinitionPlayer(definition: self, sampler: nil, children: group.group.map { $0.makePlayer(on: entity) })
        }
        if let view = self as? AnimationView {
            return DefinitionPlayer(definition: self, sampler: nil,
                                    children: view.source.map { [$0.makePlayer(on: entity)] } ?? [])
        }
        let sampler = (self as? any PlayableAnimation)?.makeSampler(on: entity)
        return DefinitionPlayer(definition: self, sampler: sampler, children: [])
    }
}

/// The value a target holds and how to write it, for a value type.
@MainActor
private func bind<Value: Interpolable>(_ type: Value.Type, _ bindTarget: BindTarget,
                                       on entity: Entity) -> (Entity, ResolvedBindTarget, Value)? {
    guard let (target, resolved) = bindTarget.resolve(from: entity) else { return nil }
    var kind = resolved
    if kind == .implied {
        kind = Value.self == Transform.self ? .transform : Value.self == Float.self ? .opacity : .unsupported
    }
    guard kind != .unsupported, let base = Value.read(kind, on: target) else { return nil }
    return (target, kind, base)
}

extension FromToByAnimation: PlayableAnimation {

    @MainActor
    func makeSampler(on entity: Entity) -> ((TimeInterval, Int) -> Void)? {
        guard let interpolable = Value.self as? any Interpolable.Type else { return nil }
        return makeSampler(interpolable, on: entity)
    }

    @MainActor
    private func makeSampler<V: Interpolable>(_ type: V.Type, on entity: Entity) -> ((TimeInterval, Int) -> Void)? {
        guard let (target, kind, base) = bind(V.self, bindTarget, on: entity) else { return nil }
        let from = (fromValue as? V) ?? base
        let to = (toValue as? V) ?? (byValue as? V).map { V.add(from, $0) } ?? base
        let change = V.difference(from: from, to: to)
        let length = duration
        let timing = timing
        let additive = isAdditive
        let cumulative = repeatMode == .cumulative
        return { clip, pass in
            let fraction = length > 0 ? Float(clip / length) : 1
            var value = V.mix(from, to, timing.progress(fraction))
            if cumulative { for _ in 0..<max(pass, 0) { value = V.add(value, change) } }
            if additive { value = V.add(base, value) }
            V.write(value, to: kind, on: target)
        }
    }
}

extension SampledAnimation: PlayableAnimation {

    @MainActor
    func makeSampler(on entity: Entity) -> ((TimeInterval, Int) -> Void)? {
        guard let interpolable = Value.self as? any Interpolable.Type else { return nil }
        return makeSampler(interpolable, on: entity)
    }

    @MainActor
    private func makeSampler<V: Interpolable>(_ type: V.Type, on entity: Entity) -> ((TimeInterval, Int) -> Void)? {
        let frames = frames.compactMap { $0 as? V }
        guard !frames.isEmpty, let (target, kind, base) = bind(V.self, bindTarget, on: entity) else { return nil }
        let interval = TimeInterval(frameInterval)
        let linear = tweenMode == .linear
        let additive = isAdditive
        return { clip, _ in
            let position = interval > 0 ? clip / interval : 0
            let index = min(max(Int(position.rounded(.down)), 0), frames.count - 1)
            var value = frames[index]
            if linear, index + 1 < frames.count {
                value = V.mix(frames[index], frames[index + 1], Float(position - TimeInterval(index)))
            }
            if additive { value = V.add(base, value) }
            V.write(value, to: kind, on: target)
        }
    }
}

extension OrbitAnimation: PlayableAnimation {

    @MainActor
    func makeSampler(on entity: Entity) -> ((TimeInterval, Int) -> Void)? {
        guard let (target, kind, base) = bind(Transform.self, bindTarget, on: entity) else { return nil }
        let length = duration
        let additive = isAdditive
        return { clip, _ in
            var value = transform(at: length > 0 ? Float(clip / length) : 1)
            if additive { value = Transform.add(base, value) }
            Transform.write(value, to: kind, on: target)
        }
    }
}
