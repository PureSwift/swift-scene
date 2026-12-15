import SceneCore

/// An action behaviour trees do, as RealityKit's `BehaviorTreeAction`: it says how it's getting on.
public protocol BehaviorTreeAction: EntityAction {}

public extension BehaviorTreeAction {

    @MainActor
    static func subscribe(to eventType: ActionEventType, _ handler: @escaping @MainActor (ActionEvent<Self>) -> Void) {
        ActionRegistry.subscribe(Self.self, to: eventType) { event in
            handler(event)
            return nil
        }
    }

    /// Runs code that says how the action is getting on.
    @MainActor @_disfavoredOverload
    static func subscribe(to eventType: ActionEventType,
                          _ handler: @escaping @MainActor (ActionEvent<Self>) -> ActionResult) {
        ActionRegistry.subscribe(Self.self, to: eventType, handler)
    }
}

public extension ActionEvent where ActionType: BehaviorTreeAction {

    /// The entity whose behaviour it is.
    @MainActor var entity: Entity? { playbackController.entity }
}

/// Code made for each time a behaviour tree does an action, as RealityKit's `BehaviorTreeActionHandler`. What its
/// functions give back says how the action is getting on; nil leaves that as it was.
public protocol BehaviorTreeActionHandler: ActionHandlerProtocol where ActionType: BehaviorTreeAction {
    mutating func actionStartedWithResult(event: EventType) -> ActionResult?
    mutating func actionUpdatedWithResult(event: EventType) -> ActionResult?
    mutating func actionEndedWithResult(event: EventType) -> ActionResult?
    mutating func actionSkippedWithResult(event: EventType) -> ActionResult?
    mutating func actionPausedWithResult(event: EventType) -> ActionResult?
    mutating func actionResumedWithResult(event: EventType) -> ActionResult?
    mutating func actionTerminatedWithResult(event: EventType) -> ActionResult?
}

public extension BehaviorTreeActionHandler {
    mutating func actionStarted(event: EventType) { _ = actionStartedWithResult(event: event) }
    mutating func actionUpdated(event: EventType) { _ = actionUpdatedWithResult(event: event) }
    mutating func actionEnded(event: EventType) { _ = actionEndedWithResult(event: event) }
    mutating func actionSkipped(event: EventType) { _ = actionSkippedWithResult(event: event) }
    mutating func actionPaused(event: EventType) { _ = actionPausedWithResult(event: event) }
    mutating func actionResumed(event: EventType) { _ = actionResumedWithResult(event: event) }
    mutating func actionTerminated(event: EventType) { _ = actionTerminatedWithResult(event: event) }

    mutating func actionStartedWithResult(event: EventType) -> ActionResult? { nil }
    mutating func actionUpdatedWithResult(event: EventType) -> ActionResult? { nil }
    mutating func actionEndedWithResult(event: EventType) -> ActionResult? { nil }
    mutating func actionSkippedWithResult(event: EventType) -> ActionResult? { nil }
    mutating func actionPausedWithResult(event: EventType) -> ActionResult? { nil }
    mutating func actionResumedWithResult(event: EventType) -> ActionResult? { nil }
    mutating func actionTerminatedWithResult(event: EventType) -> ActionResult? { nil }
}

extension BehaviorTreeActionHandler {

    mutating func handleWithResult(_ type: ActionEventType, _ event: Any) -> ActionResult? {
        guard let event = event as? EventType else { return nil }
        return switch type {
        case .started: actionStartedWithResult(event: event)
        case .updated: actionUpdatedWithResult(event: event)
        case .ended: actionEndedWithResult(event: event)
        case .skipped: actionSkippedWithResult(event: event)
        case .paused: actionPausedWithResult(event: event)
        case .resumed: actionResumedWithResult(event: event)
        case .terminated: actionTerminatedWithResult(event: event)
        default: nil
        }
    }
}
