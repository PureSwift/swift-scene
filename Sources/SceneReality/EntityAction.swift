import Foundation
import SceneCore

/// Something an animation does at a time, as RealityKit's `EntityAction`: code runs as it starts, as it goes on and as
/// it ends, and may animate a value of `animatedValueType`.
public protocol EntityAction {
    /// What each time an action's done can be told.
    associatedtype EventParameterType = Never

    /// Whether it's done backward when its animation plays backward. Otherwise it isn't done then.
    var isReversible: Bool { get }

    /// Whether the values it stores are added to what was there.
    var isAdditive: Bool { get }

    /// The type of value it animates; nil for none.
    var animatedValueType: (any AnimatableData.Type)? { get }
}

public extension EntityAction {

    var isReversible: Bool { true }
    var isAdditive: Bool { false }

    /// Makes the action known, which is needed to read it from a file.
    static func registerAction() {
        guard let type = Self.self as? any (EntityAction & Codable).Type else { return }
        func register<A: EntityAction & Codable>(_ type: A.Type) { ActionRegistry.register(type) { try A(from: $0) } }
        register(type)
    }

    /// Runs code each time something happens to any of these actions.
    @MainActor
    static func subscribe(to eventType: ActionEventType, _ handler: @escaping @MainActor (ActionEvent<Self>) -> Void) {
        ActionRegistry.subscribe(Self.self, to: eventType) { event in
            handler(event)
            return nil
        }
    }

    /// Stops running the code that subscribed to these events.
    @MainActor
    static func unsubscribe(from eventType: ActionEventType) {
        ActionRegistry.unsubscribe(Self.self, from: eventType)
    }

    @MainActor
    static func unsubscribeAll() {
        ActionRegistry.unsubscribe(Self.self, from: .all)
    }
}

public extension EntityAction where Self: Codable, EventParameterType: Codable {

    /// Makes the action known by its type's name, so that a behaviour tree can have it.
    static func registerAction() {
        ActionRegistry.register(Self.self) { try Self(from: $0) }
    }

    /// Runs code each time something happens to any of these actions.
    @MainActor
    static func subscribe(to eventType: ActionEventType, _ handler: @escaping @MainActor (ActionEvent<Self>) -> Void) {
        registerAction()
        ActionRegistry.subscribe(Self.self, to: eventType) { event in
            handler(event)
            return nil
        }
    }
}

/// What can happen to an action, as RealityKit's `ActionEventType`.
public struct ActionEventType: OptionSet, Hashable, Sendable {
    public let rawValue: UInt

    public init(rawValue: UInt) { self.rawValue = rawValue }

    public static var started: ActionEventType { ActionEventType(rawValue: 1 << 0) }
    public static var updated: ActionEventType { ActionEventType(rawValue: 1 << 1) }
    public static var ended: ActionEventType { ActionEventType(rawValue: 1 << 2) }
    /// Its whole time was jumped over.
    public static var skipped: ActionEventType { ActionEventType(rawValue: 1 << 3) }
    public static var paused: ActionEventType { ActionEventType(rawValue: 1 << 4) }
    public static var resumed: ActionEventType { ActionEventType(rawValue: 1 << 5) }
    /// Its animation ended, or was stopped.
    public static var terminated: ActionEventType { ActionEventType(rawValue: 1 << 6) }

    static var all: ActionEventType { ActionEventType(rawValue: 0x7F) }
}

/// Something that happened to an action, as RealityKit's `ActionEvent`.
public struct ActionEvent<ActionType: EntityAction> {
    public let action: ActionType

    /// When the action starts in its animation, and how long it lasts.
    public let startTime: TimeInterval
    public let duration: TimeInterval

    /// What its definition says besides.
    public let parameter: ActionType.EventParameterType?

    /// Whether it's being done backward.
    public let reversed: Bool
    public let playbackController: AnimationPlaybackController

    /// The entity the animation's target is on.
    public let targetEntity: Entity?

    /// Where it is, and where it stores the value it animates; nil for an action that animates none, and as it's paused,
    /// resumed or terminated.
    public let animationState: (any AnimationStateProtocol)?
}

// MARK: - States

/// Where an action that animates a value is, as RealityKit's `AnimationStateProtocol`.
public protocol AnimationStateProtocol {
    associatedtype ValueType: AnimatableData

    /// What the target held before the animation.
    var defaultSource: ValueType? { get }
    var defaultTarget: ValueType? { get }

    /// How long since it last went on.
    var deltaTime: TimeInterval { get }

    /// When it is, in its animation.
    var evaluationTime: TimeInterval { get }

    /// How far through itself it is, 0 to 1.
    var normalizedTime: TimeInterval { get }

    /// Gives the animation its value for now; false for one of another type.
    @discardableResult
    func storeAnimatedValue<ValueType>(_ value: ValueType) -> Bool
}

/// Where an action is, as RealityKit's `AnimationState`.
public struct AnimationState<Value: AnimatableData>: AnimationStateProtocol {
    public typealias ValueType = Value

    public let deltaTime: TimeInterval
    public let evaluationTime: TimeInterval
    public let normalizedTime: TimeInterval

    let base: Value?
    let store: (Value) -> Bool
    let stored: () -> Value?

    public var defaultSource: Value? { base }
    public var defaultTarget: Value? { base }

    @discardableResult
    public func storeAnimatedValue<ValueType>(_ value: ValueType) -> Bool {
        (value as? Value).map(store) ?? false
    }
}

public extension AnimationState where Value == JointTransforms {

    var defaultSource: JointTransforms? { base }
    var defaultTarget: JointTransforms? { base }

    /// Some of the source's joints; false when it hasn't as many.
    func defaultSourceJoints(index: Int, count: Int, transforms: inout [Transform]) -> Bool {
        guard let base, index >= 0, count >= 0, index + count <= base.count else { return false }
        transforms = Array(base[index..<index + count])
        return true
    }

    func defaultTargetJoints(index: Int, count: Int, transforms: inout [Transform]) -> Bool {
        defaultSourceJoints(index: index, count: count, transforms: &transforms)
    }

    /// Gives the animation some of its joints for now, the others left as they are.
    @discardableResult
    func storeAnimatedJoints(transforms: [Transform], jointIndex: Int) -> Bool {
        guard var joints = stored() ?? base, jointIndex >= 0, jointIndex + transforms.count <= joints.count else { return false }
        for (index, transform) in transforms.enumerated() { joints[jointIndex + index] = transform }
        return store(joints)
    }
}

// MARK: - Handlers

/// Code that's made for each time an action is done and keeps state as it goes on, as RealityKit's
/// `ActionHandlerProtocol`.
@MainActor
public protocol ActionHandlerProtocol {
    associatedtype ActionType: EntityAction
    typealias EventType = ActionEvent<ActionType>

    mutating func actionStarted(event: EventType)
    mutating func actionUpdated(event: EventType)
    mutating func actionEnded(event: EventType)
    mutating func actionSkipped(event: EventType)
    mutating func actionPaused(event: EventType)
    mutating func actionResumed(event: EventType)
    mutating func actionTerminated(event: EventType)

    /// Has the code make a handler each time one of these actions starts.
    static func register(_ creationHandler: @escaping (EventType) -> (any ActionHandlerProtocol)?)
}

public extension ActionHandlerProtocol {
    mutating func actionStarted(event: EventType) {}
    mutating func actionUpdated(event: EventType) {}
    mutating func actionEnded(event: EventType) {}
    mutating func actionSkipped(event: EventType) {}
    mutating func actionPaused(event: EventType) {}
    mutating func actionResumed(event: EventType) {}
    mutating func actionTerminated(event: EventType) {}

    static func register(_ creationHandler: @escaping (EventType) -> (any ActionHandlerProtocol)?) {
        ActionRegistry.makers[ObjectIdentifier(ActionType.self), default: []].append { event in
            guard let event = event as? EventType, let handler = creationHandler(event) else { return nil }
            @MainActor func box<H: ActionHandlerProtocol>(_ handler: H) -> any ActionHandling { HandlerBox(handler) }
            return box(handler)
        }
    }

    /// Tells it what happened; what it comes to, for a behaviour tree's action.
    internal mutating func handle(_ type: ActionEventType, _ event: EventType) -> ActionResult? {
        switch type {
        case .started: actionStarted(event: event)
        case .updated: actionUpdated(event: event)
        case .ended: actionEnded(event: event)
        case .skipped: actionSkipped(event: event)
        case .paused: actionPaused(event: event)
        case .resumed: actionResumed(event: event)
        case .terminated: actionTerminated(event: event)
        default: break
        }
        return nil
    }
}

/// How an action of a behaviour tree is getting on, as RealityKit's `ActionResult`.
public enum ActionResult: Hashable, Sendable {
    case running
    case success
    case failure
}

@MainActor
protocol ActionHandling: AnyObject {
    func handle(_ type: ActionEventType, _ event: Any) -> ActionResult?
}

@MainActor
private final class HandlerBox<H: ActionHandlerProtocol>: ActionHandling {
    var handler: H

    init(_ handler: H) { self.handler = handler }

    func handle(_ type: ActionEventType, _ event: Any) -> ActionResult? {
        guard let event = event as? H.EventType else { return nil }
        if var own = handler as? any BehaviorTreeActionHandler {
            let result = own.handleWithResult(type, event)
            if let changed = own as? H { handler = changed }
            return result
        }
        return handler.handle(type, event)
    }
}

/// Who hears of actions, by the actions' types.
enum ActionRegistry {

    typealias Subscriber = (types: ActionEventType, handler: @MainActor (Any) -> ActionResult?)

    @MainActor static var subscribers: [ObjectIdentifier: [Subscriber]] = [:]
    @MainActor static var makers: [ObjectIdentifier: [@MainActor (Any) -> (any ActionHandling)?]] = [:]
    /// How each known action is read.
    private static let readers = LockedReaders()

    static func register(_ action: any EntityAction.Type, _ read: @escaping (any Decoder) throws -> any EntityAction) {
        readers.withLock { $0[String(describing: action)] = read }
    }

    /// Reads an action; one without a coded value is read as though from nothing.
    static func reader(named name: String) -> (((any Decoder)?) throws -> any EntityAction)? {
        registerOwn()
        guard let read = readers.withLock({ $0[name] }) else { return nil }
        return { decoder in
            if let decoder { return try read(decoder) }
            return try JSONDecoder().decode(Empty.self, from: Data("{}".utf8)).read(read)
        }
    }

    private struct Empty: Decodable {
        let decoder: any Decoder
        init(from decoder: any Decoder) throws { self.decoder = decoder }
        func read(_ read: (any Decoder) throws -> any EntityAction) throws -> any EntityAction { try read(decoder) }
    }

    /// The actions SceneReality comes with are known without being registered.
    private static func registerOwn() {
        guard readers.withLock({ $0["SpinAction"] == nil }) else { return }
        SpinAction.registerAction()
        OrbitEntityAction.registerAction()
        BillboardAction.registerAction()
        EmphasizeAction.registerAction()
        PlayAnimationAction.registerAction()
        SetEntityEnabledAction.registerAction()
        ImpulseAction.registerAction()
        PlayAudioAction.registerAction()
        FromToByAction<Transform>.registerAction()
        FromToByAction<Float>.registerAction()
    }

    @MainActor
    static func subscribe<A: EntityAction>(_ action: A.Type, to types: ActionEventType,
                                           _ handler: @escaping @MainActor (ActionEvent<A>) -> ActionResult?) {
        A.registerAction()
        subscribers[ObjectIdentifier(action), default: []].append((types, { ($0 as? ActionEvent<A>).flatMap(handler) }))
    }

    @MainActor
    static func unsubscribe(_ action: any EntityAction.Type, from types: ActionEventType) {
        let id = ObjectIdentifier(action)
        subscribers[id] = subscribers[id]?.compactMap { subscriber in
            let left = subscriber.types.subtracting(types)
            return left.isEmpty ? nil : (left, subscriber.handler)
        }
    }

    private final class LockedReaders: @unchecked Sendable {
        private let lock = NSLock()
        private var readers: [String: (any Decoder) throws -> any EntityAction] = [:]

        func withLock<R>(_ body: (inout [String: (any Decoder) throws -> any EntityAction]) -> R) -> R {
            lock.lock()
            defer { lock.unlock() }
            return body(&readers)
        }
    }

    /// Names kept from any thread.
    final class LockedNames: @unchecked Sendable {
        private let lock = NSLock()
        private var names: Set<String> = []

        func withLock<R>(_ body: (inout Set<String>) -> R) -> R {
            lock.lock()
            defer { lock.unlock() }
            return body(&names)
        }
    }
}

// MARK: - Animations

/// When an action is done in an animation, as RealityKit's `ActionEventDefinition`.
public struct ActionEventDefinition<ActionType: EntityAction> {
    public typealias EventParameterType = ActionType.EventParameterType

    public var startTime: TimeInterval
    public var duration: TimeInterval
    public var parameter: EventParameterType?

    public init(startTime: TimeInterval, duration: TimeInterval, parameter: EventParameterType? = nil) {
        self.startTime = startTime
        self.duration = duration
        self.parameter = parameter
    }
}

/// Does an action at times, as RealityKit's `ActionAnimation`: its clip is as long as the last of them ends.
public struct ActionAnimation<ActionType: EntityAction>: PlayerMakingAnimation {
    public typealias EventDefinitionType = ActionEventDefinition<ActionType>
    public typealias EventParameterType = ActionType.EventParameterType

    public var action: ActionType?
    public var eventDefinitions: [EventDefinitionType]
    public var name: String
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

    public var duration: TimeInterval { eventDefinitions.map { $0.startTime + $0.duration }.max() ?? 0 }

    public init(for action: ActionType, events: [EventDefinitionType], name: String = "", bindTarget: BindTarget? = nil,
                blendLayer: Int32 = 0, repeatMode: AnimationRepeatMode = .none, fillMode: AnimationFillMode = [],
                trimStart: TimeInterval? = nil, trimEnd: TimeInterval? = nil, trimDuration: TimeInterval? = nil,
                offset: TimeInterval = 0, delay: TimeInterval = 0, speed: Float = 1.0) {
        self.action = action
        eventDefinitions = events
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

    func makeOwnPlayer(on entity: Entity) -> any AnimationPlayer {
        ActionPlayer(self, on: entity)
    }
}

public extension AnimationResource {

    /// An animation that does an action once over a duration.
    static func makeActionAnimation<T: EntityAction>(
        for action: T, duration: TimeInterval = 1.0, name: String = "", bindTarget: BindTarget? = nil,
        blendLayer: Int32 = 0, repeatMode: AnimationRepeatMode = .none, fillMode: AnimationFillMode = [],
        trimStart: TimeInterval? = nil, trimEnd: TimeInterval? = nil, trimDuration: TimeInterval? = nil,
        offset: TimeInterval = 0, delay: TimeInterval = 0, speed: Float = 1.0
    ) throws -> AnimationResource {
        try generate(with: ActionAnimation(
            for: action, events: [ActionEventDefinition(startTime: 0, duration: duration)], name: name,
            bindTarget: bindTarget, blendLayer: blendLayer, repeatMode: repeatMode, fillMode: fillMode,
            trimStart: trimStart, trimEnd: trimEnd, trimDuration: trimDuration, offset: offset, delay: delay,
            speed: speed))
    }
}

/// An action that does something of its own, besides telling those who hear of it.
protocol PerformedAction: EntityAction {
    /// What it does once begun. The target is nil where its animation's target can't hold what it animates.
    @MainActor func perform(_ performance: ActionPerformance) -> ActionRun?
}

/// What an action is done with.
@MainActor
struct ActionPerformance {
    /// The entity the animation plays on, and what it animates.
    let entity: Entity
    let target: (entity: Entity, kind: ResolvedBindTarget)?
    let controller: AnimationPlaybackController
    let duration: TimeInterval
}

/// An action being done.
@MainActor
struct ActionRun {
    /// Given how far through it is, 0 to 1.
    var update: ((Float, AnimationOutput) -> Void)?
    /// Told as it ends, pauses, resumes or is terminated.
    var changed: ((ActionEventType) -> Void)?
}

extension ActionEntityResolution {

    /// The entity it comes to from the one an animation plays on.
    @MainActor
    func resolve(from entity: Entity) -> Entity? {
        switch self {
        case .entityPath(let path):
            return path.parts.isEmpty ? entity : entity[path]
        case .entityNamed(let name):
            if let below = entity.findEntity(named: name) { return below }
            var top = entity
            while let parent = top.parent { top = parent }
            if let found = top.findEntity(named: name) { return found }
            return entity.scene?.findEntity(named: name)
        }
    }
}

/// Which entity an action is about, as RealityKit's `ActionEntityResolution`.
public enum ActionEntityResolution: Codable, Equatable, Sendable {
    case entityPath(BindTarget.EntityPath)
    case entityNamed(String)

    /// The one the animation plays on.
    public static var sourceEntity: ActionEntityResolution { .entityPath(BindTarget.EntityPath(parts: [])) }

    private enum CodingKeys: String, CodingKey {
        case named, path
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let name = try container.decodeIfPresent(String.self, forKey: .named) {
            self = .entityNamed(name)
            return
        }
        // Each entity on the way down; an anchor is marked so.
        let names = try container.decode([String].self, forKey: .path)
        self = .entityPath(BindTarget.EntityPath(parts: names.map { name in
            let rest = String(name.dropFirst(2))
            return name.hasPrefix("a:") ? .anchorEntity(rest) : name.hasPrefix("s:") ? .scene(rest) : .entity(rest)
        }))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .entityNamed(let name): try container.encode(name, forKey: .named)
        case .entityPath(let path):
            try container.encode(path.parts.compactMap { part in
                switch part {
                case .scene(let name): "s:" + name
                case .anchorEntity(let name): "a:" + name
                case .entity(let name): "e:" + name
                default: nil
                }
            }, forKey: .path)
        }
    }
}

/// Plays an action's times: starts, goes on with and ends each as the animation's time passes through it.
@MainActor
final class ActionPlayer<A: EntityAction>: AnimationPlayer {

    /// One time the action is done.
    private final class Doing {
        let handlers: [any ActionHandling]
        let run: ActionRun?
        let reversed: Bool

        init(_ handlers: [any ActionHandling], _ run: ActionRun?, reversed: Bool) {
            self.handlers = handlers
            self.run = run
            self.reversed = reversed
        }
    }

    private let definition: ActionAnimation<A>
    private weak var entity: Entity?
    private let target: (entity: Entity, kind: ResolvedBindTarget)?
    private let base: Any?
    private var doing: [Int: Doing] = [:]
    /// The clip's time and pass when it last went on; nil before it has.
    private var last: (time: TimeInterval, pass: Int, isBackward: Bool)?
    private var isDone = false

    init(_ definition: ActionAnimation<A>, on entity: Entity) {
        self.definition = definition
        self.entity = entity
        // An action without a target says which entity it's on, but animates nothing.
        if definition.bindTarget == .implied {
            target = nil
            base = nil
        } else if let resolved = definition.bindTarget.resolve(from: entity) {
            target = (resolved.entity, resolved.target)
            func read<V: Interpolable>(_ type: V.Type) -> Any? { V.read(resolved.target, on: resolved.entity) }
            base = (definition.action?.animatedValueType as? any Interpolable.Type).flatMap { read($0) }
        } else {
            target = nil
            base = nil
        }
    }

    func apply(at time: TimeInterval, into output: AnimationOutput) {
        guard let action = definition.action, let controller = output.controller, !isDone else { return }
        guard let (clip, _, pass, ended) = definition.clipTime(at: time, isReversed: output.isReversed) else { return }
        let before = last
        var isBackward = before?.isBackward ?? ((controller.speed * definition.speed) < 0)
        if let before, clip != before.time, pass == before.pass { isBackward = clip < before.time }
        if definition.repeatMode == .autoReverse { isBackward = pass % 2 == 1 }
        defer { last = (clip, pass, isBackward) }

        if let before, before.pass != pass {
            // The pass it left plays out to its end, and the new one from its start.
            let wasBackward = before.isBackward
            move(action, from: before.time, to: wasBackward ? -.infinity : .infinity, wasBackward, output, controller)
            move(action, from: isBackward ? .infinity : -.infinity, to: clip, isBackward, output, controller)
        } else {
            move(action, from: before?.time ?? (isBackward ? .infinity : -.infinity), to: clip, isBackward, output, controller)
        }
        if ended, definition.hasPlayed(at: time, isReversed: output.isReversed) { finish(action, output, controller) }
    }

    /// Goes from one time of the clip to another, doing what's between.
    private func move(_ action: A, from start: TimeInterval, to end: TimeInterval, _ isBackward: Bool,
                      _ output: AnimationOutput, _ controller: AnimationPlaybackController) {
        let order = isBackward ? Array(definition.eventDefinitions.indices.reversed()) : Array(definition.eventDefinitions.indices)
        for index in order {
            let event = definition.eventDefinitions[index]
            let opens = event.startTime, closes = event.startTime + event.duration
            let isInside = end >= opens && (end < closes || event.duration == 0 && end == opens)
            let wasBefore = isBackward ? start > closes || start == .infinity : start < opens || start == -.infinity
            let isPast = isBackward ? end <= opens : end >= closes
            if doing[index] == nil {
                guard wasBefore, isBackward ? end < closes : end >= opens else { continue }
                if isBackward && !action.isReversible { continue }
                if isPast, output.isSeeking, !isInside {
                    tell(.skipped, action, event, nil, isBackward, controller, nil)
                    continue
                }
                begin(action, index, isBackward, at: min(max(end, opens), closes), output, controller)
            }
            guard let running = doing[index] else { continue }
            let at = min(max(end, opens), closes)
            let progress = event.duration > 0 ? (at - opens) / event.duration : 1
            running.run?.update?(Float(progress), output)
            if isPast {
                let state = state(action, at: at, progress, output)
                tell(.ended, action, event, running, isBackward, controller, state)
                running.run?.changed?(.ended)
                doing[index] = nil
            } else if isInside {
                tell(.updated, action, event, running, isBackward, controller, state(action, at: at, progress, output))
            } else {
                // It went back out the way it came in.
                tell(.ended, action, event, running, isBackward, controller, state(action, at: at, progress, output))
                running.run?.changed?(.ended)
                doing[index] = nil
            }
        }
    }

    private func begin(_ action: A, _ index: Int, _ isBackward: Bool, at time: TimeInterval, _ output: AnimationOutput,
                       _ controller: AnimationPlaybackController) {
        guard let entity else { return }
        let event = definition.eventDefinitions[index]
        let state = state(action, at: time, event.duration > 0 ? (time - event.startTime) / event.duration : 0, output)
        let told = self.event(action, event, isBackward, controller, state)
        let handlers = ActionRegistry.makers[ObjectIdentifier(A.self)]?.compactMap { $0(told) } ?? []
        let run = (action as? any PerformedAction)?.perform(
            ActionPerformance(entity: entity, target: target, controller: controller, duration: event.duration))
        let started = Doing(handlers, run, reversed: isBackward)
        doing[index] = started
        tell(.started, action, event, started, isBackward, controller, state)
    }

    private func finish(_ action: A, _ output: AnimationOutput, _ controller: AnimationPlaybackController) {
        for (index, running) in doing {
            let event = definition.eventDefinitions[index]
            tell(.ended, action, event, running, running.reversed, controller, nil)
            running.run?.changed?(.ended)
        }
        doing = [:]
    }

    func playbackChanged(_ change: PlaybackChange, _ controller: AnimationPlaybackController) {
        guard let action = definition.action, !isDone else { return }
        switch change {
        case .paused, .resumed:
            let type: ActionEventType = change == .paused ? .paused : .resumed
            for (index, running) in doing {
                tell(type, action, definition.eventDefinitions[index], running, running.reversed, controller, nil)
                running.run?.changed?(type)
            }
        case .terminated:
            isDone = true
            for running in doing.values { running.run?.changed?(.terminated) }
            let whole = ActionEventDefinition<A>(startTime: 0, duration: 0)
            let handlers = doing.values.flatMap(\.handlers)
            tell(.terminated, action, whole, Doing(handlers, nil, reversed: false), false, controller, nil)
            doing = [:]
        }
    }

    private func event(_ action: A, _ event: ActionEventDefinition<A>, _ isBackward: Bool,
                       _ controller: AnimationPlaybackController,
                       _ state: (any AnimationStateProtocol)?) -> ActionEvent<A> {
        ActionEvent(action: action, startTime: event.startTime, duration: event.duration, parameter: event.parameter,
                    reversed: isBackward, playbackController: controller, targetEntity: target?.entity ?? entity,
                    animationState: state)
    }

    private func tell(_ type: ActionEventType, _ action: A, _ event: ActionEventDefinition<A>, _ running: Doing?,
                      _ isBackward: Bool, _ controller: AnimationPlaybackController,
                      _ state: (any AnimationStateProtocol)?) {
        let told = self.event(action, event, isBackward, controller, state)
        var results: [ActionResult] = []
        for subscriber in ActionRegistry.subscribers[ObjectIdentifier(A.self)] ?? [] where subscriber.types.contains(type) {
            if let result = subscriber.handler(told) { results.append(result) }
        }
        for handler in running?.handlers ?? [] {
            if let result = handler.handle(type, told) { results.append(result) }
        }
        if let result = results.last { controller.actionResult?(result) }
    }

    /// Where the action is, for one that animates a value its target can hold.
    private func state(_ action: A, at time: TimeInterval, _ progress: TimeInterval,
                       _ output: AnimationOutput) -> (any AnimationStateProtocol)? {
        guard let type = action.animatedValueType else { return nil }
        func make<V: AnimatableData>(_ type: V.Type) -> any AnimationStateProtocol {
            let stored = Stored<V>()
            return AnimationState<V>(
                deltaTime: output.deltaTime, evaluationTime: time, normalizedTime: progress, base: base as? V,
                store: { [target, base] value in
                    guard let target else { return false }
                    stored.value = value
                    func write<I: Interpolable>(_ value: I) {
                        nonisolated(unsafe) let whole = action.isAdditive ? (base as? I).map { I.add($0, value) } ?? value : value
                        MainActor.assumeIsolated { output.write(whole, to: target.kind, on: target.entity) }
                    }
                    guard let value = value as? any Interpolable else { return false }
                    write(value)
                    return true
                }, stored: { stored.value })
        }
        return make(type)
    }

    private final class Stored<V> {
        var value: V?
    }
}
