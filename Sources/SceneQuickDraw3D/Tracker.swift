// QuickDraw 3D's trackers, following Apple's "QuickDraw 3D Pointing Device Manager".

import Synchronization

/// `TQ3TrackerObject`: a position, an orientation and buttons that controllers move, for a program to poll or to be
/// told of.
///
/// Motion arrives two ways. A device that knows where it is sets the position or orientation; one that knows only
/// how it moved adds to an accumulator. Reading with a delta gives the accumulated motion apart from the position,
/// for a program that scales it; reading without one adds it in. Either way the accumulator starts again.
///
/// A serial number tells a program that polls whether anything changed since it last read.
public final class Q3Tracker: Q3SharedObject {

    /// `TQ3TrackerNotifyFunc`: told of a change, with the controller that made it. It's never called from inside
    /// itself.
    public typealias Notify = (Q3Tracker, Q3Controller?) -> Void

    /// A change read from a tracker, as `Q3Tracker_GetPosition` and `Q3Tracker_GetOrientation` give it.
    public struct Reading<Value: Sendable, Delta: Sendable>: Sendable {
        public var value: Value
        /// The motion accumulated since the last reading: none when it was added to the value.
        public var delta: Delta?
        public var serialNumber: UInt32
    }

    /// `Q3Tracker_GetEventCoordinates`: the tracker as it was at a time.
    public struct Event: Hashable, Sendable {
        public var timeStamp: UInt32
        public var buttons: UInt32
        public var position: Q3Point3D
        public var orientation: Q3Quaternion
    }

    /// How many events a tracker remembers.
    public static let eventCapacity = 10

    /// `Q3Tracker_SetNotifyThresholds`: how far the tracker moves, and how far it turns in radians, before its
    /// function is told.
    public var positionThreshold: Float = 0
    public var orientationThreshold: Float = 0

    public private(set) var serialNumber: UInt32 = 1

    private let notify: Notify?
    private var isNotifying = false

    private var ownPosition = Q3Point3D(0, 0, 0)
    private var positionDelta = Q3Vector3D(0, 0, 0)
    private var ownOrientation = Q3Quaternion.identity
    private var orientationDelta = Q3Quaternion.identity
    /// Where the tracker was when its function was last told.
    private var notifiedPosition = Q3Point3D(0, 0, 0)
    private var notifiedOrientation = Q3Quaternion.identity
    /// How many controllers hold each button down.
    private var buttonCounts = [Int](repeating: 0, count: 32)
    private var events: [Event] = []

    /// `Q3Tracker_New`: active, at the origin, unturned.
    public init(notify: Notify? = nil) {
        self.notify = notify
    }

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .tracker] }

    // MARK: Activation

    private var active = true

    /// `Q3Tracker_SetActivation`: an inactive tracker reads as zero, and nothing moves it.
    public var isActive: Bool {
        get { active }
        set {
            guard newValue != active else { return }
            active = newValue
            serialNumber &+= 1
        }
    }

    // MARK: Reading

    /// Where it is, with what has been accumulated, leaving the accumulator as it is.
    public var position: Q3Point3D { active ? ownPosition + positionDelta : Q3Point3D(0, 0, 0) }

    /// How it's turned, with what has been accumulated, leaving the accumulator as it is.
    public var orientation: Q3Quaternion {
        guard active else { return .identity }
        // Multiplied only when it's turned: normalizing rounds even a unit quaternion.
        return orientationDelta == .identity ? ownOrientation : (ownOrientation * orientationDelta).normalized
    }

    /// `Q3Tracker_GetPosition`: nil when nothing changed since `serialNumber`, or the tracker is inactive.
    public func readPosition(since serialNumber: UInt32? = nil, separatingDelta: Bool = false)
        -> Reading<Q3Point3D, Q3Vector3D>? {
        guard active, serialNumber != self.serialNumber else { return nil }
        defer { positionDelta = Q3Vector3D(0, 0, 0) }
        if separatingDelta {
            return Reading(value: ownPosition, delta: positionDelta, serialNumber: self.serialNumber)
        }
        ownPosition += positionDelta
        return Reading(value: ownPosition, delta: nil, serialNumber: self.serialNumber)
    }

    /// `Q3Tracker_GetOrientation`: nil when nothing changed since `serialNumber`, or the tracker is inactive.
    public func readOrientation(since serialNumber: UInt32? = nil, separatingDelta: Bool = false)
        -> Reading<Q3Quaternion, Q3Quaternion>? {
        guard active, serialNumber != self.serialNumber else { return nil }
        defer { orientationDelta = .identity }
        if separatingDelta {
            return Reading(value: ownOrientation, delta: orientationDelta, serialNumber: self.serialNumber)
        }
        ownOrientation = (ownOrientation * orientationDelta).normalized
        return Reading(value: ownOrientation, delta: nil, serialNumber: self.serialNumber)
    }

    /// `Q3Tracker_GetButtons`: a bit for each button any of its controllers holds down.
    public var buttons: UInt32 {
        guard active else { return 0 }
        return buttonCounts.enumerated().reduce(0) { $1.element > 0 ? $0 | 1 << UInt32($1.offset) : $0 }
    }

    // MARK: Changing

    /// `Q3Tracker_SetPosition`: drops what was accumulated before.
    public func setPosition(_ position: Q3Point3D, from controller: Q3Controller? = nil) {
        guard active else { return }
        ownPosition = position
        positionDelta = Q3Vector3D(0, 0, 0)
        moved(from: controller)
    }

    /// `Q3Tracker_MovePosition`.
    public func movePosition(by delta: Q3Vector3D, from controller: Q3Controller? = nil) {
        guard active else { return }
        positionDelta += delta
        moved(from: controller)
    }

    /// `Q3Tracker_SetOrientation`: drops what was accumulated before.
    public func setOrientation(_ orientation: Q3Quaternion, from controller: Q3Controller? = nil) {
        guard active else { return }
        ownOrientation = orientation
        orientationDelta = .identity
        turned(from: controller)
    }

    /// `Q3Tracker_MoveOrientation`.
    public func moveOrientation(by delta: Q3Quaternion, from controller: Q3Controller? = nil) {
        guard active else { return }
        orientationDelta = (orientationDelta * delta).normalized
        turned(from: controller)
    }

    /// `Q3Tracker_ChangeButtons`: the buttons `mask` has were pressed, or released when `buttons` lacks them. While
    /// it's inactive they're counted, but its function isn't told.
    public func changeButtons(_ buttons: UInt32, mask: UInt32, from controller: Q3Controller? = nil) {
        guard mask != 0 else { return }
        for button in 0..<32 where mask & 1 << UInt32(button) != 0 {
            let change = buttons & 1 << UInt32(button) != 0 ? 1 : -1
            buttonCounts[button] = max(buttonCounts[button] + change, 0)
        }
        serialNumber &+= 1
        if active { tell(controller) }
    }

    private func moved(from controller: Q3Controller?) {
        serialNumber &+= 1
        let change = position - notifiedPosition
        guard (change * change).sum().squareRoot() >= positionThreshold else { return }
        tell(controller)
    }

    private func turned(from controller: Q3Controller?) {
        serialNumber &+= 1
        let a = orientation, b = notifiedOrientation
        let cosine = abs(a.w * b.w + a.x * b.x + a.y * b.y + a.z * b.z)
        guard 2 * q3acos(min(cosine, 1)) >= orientationThreshold else { return }
        tell(controller)
    }

    /// Tells the function, unless it's what made the change.
    private func tell(_ controller: Q3Controller?) {
        notifiedPosition = position
        notifiedOrientation = orientation
        guard let notify, !isNotifying else { return }
        isNotifying = true
        defer { isNotifying = false }
        notify(self, controller)
    }

    // MARK: Events

    /// `Q3Tracker_SetEventCoordinates`: remembers the tracker as it was at a time, forgetting the oldest event when
    /// there are ten. What isn't given is as it is now.
    public func recordEvent(at timeStamp: UInt32, buttons: UInt32, position: Q3Point3D? = nil,
                            orientation: Q3Quaternion? = nil) {
        guard active else { return }
        let event = Event(timeStamp: timeStamp, buttons: buttons, position: position ?? self.position,
                          orientation: orientation ?? self.orientation)
        events.insert(event, at: events.lastIndex { $0.timeStamp <= timeStamp }.map { $0 + 1 } ?? 0)
        if events.count > Self.eventCapacity { events.removeFirst() }
    }

    /// `Q3Tracker_GetEventCoordinates`: the event nearest the time, forgetting those before it; nil when none is
    /// remembered.
    public func event(nearest timeStamp: UInt32) -> Event? {
        func distance(_ event: Event) -> UInt32 {
            event.timeStamp > timeStamp ? event.timeStamp - timeStamp : timeStamp - event.timeStamp
        }
        guard let nearest = events.indices.min(by: { distance(events[$0]) < distance(events[$1]) }) else { return nil }
        events.removeFirst(nearest)
        return events[0]
    }
}

// MARK: - The system cursor

/// `Q3CursorTracker_…`: the tracker of the system cursor, which controllers move unless they're given another.
///
/// QuickDraw 3D moved the Macintosh's cursor with it across the screen. Here its position is kept, and moving a
/// cursor by it is the program's to do. What a mouse hasn't, its depth and orientation, a program reads with
/// `takeDeltas(since:)`.
public final class Q3CursorTracker: @unchecked Sendable {

    /// `Q3CursorTracker_GetAndClearDeltas`.
    public struct Deltas: Sendable {
        public var depth: Float
        public var orientation: Q3Quaternion
        /// Whether a controller has ever turned it.
        public var hasOrientation: Bool
        public var serialNumber: UInt32
    }

    public static let shared = Q3CursorTracker()

    public let tracker: Q3Tracker

    /// `Q3CursorTracker_SetTrackDeltas`: whether the depth and orientation controllers give are used.
    public var tracksDeltas = false

    /// `Q3CursorTracker_SetNotifyFunc`: told of changes in depth and orientation, while they're tracked.
    public var notify: (@Sendable () -> Void)?

    /// The depth and orientation when they were last read.
    private var readDepth: Float = 0
    private var readOrientation = Q3Quaternion.identity
    private var toldDepth: Float = 0
    private var toldOrientation = Q3Quaternion.identity
    private var hasOrientation = false

    private init() {
        // The tracker's function outlives no one: both live as long as the process.
        final class Owner { unowned(unsafe) var cursor: Q3CursorTracker? }
        let owner = Owner()
        tracker = Q3Tracker { _, _ in owner.cursor?.changed() }
        owner.cursor = self
    }

    private func changed() {
        let depth = tracker.position.z, orientation = tracker.orientation
        guard depth != toldDepth || orientation != toldOrientation else { return }
        hasOrientation = hasOrientation || orientation != toldOrientation
        toldDepth = depth
        toldOrientation = orientation
        if tracksDeltas { notify?() }
    }

    /// `Q3CursorTracker_PrepareTracking`: from here on, deltas count from where the cursor is.
    public func prepare() {
        readDepth = tracker.position.z
        readOrientation = tracker.orientation
    }

    /// How far the cursor has moved in depth and turned since this was last asked; nil when nothing changed since
    /// `serialNumber`. While deltas aren't tracked there are none.
    public func takeDeltas(since serialNumber: UInt32? = nil) -> Deltas? {
        guard serialNumber != tracker.serialNumber else { return nil }
        defer { prepare() }
        guard tracksDeltas else {
            return Deltas(depth: 0, orientation: .identity, hasOrientation: false, serialNumber: tracker.serialNumber)
        }
        let turn = (readOrientation.inverse * tracker.orientation).normalized
        return Deltas(depth: tracker.position.z - readDepth, orientation: turn, hasOrientation: hasOrientation,
                      serialNumber: tracker.serialNumber)
    }
}
