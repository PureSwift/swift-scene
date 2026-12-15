// QuickDraw 3D's controllers, following Apple's "QuickDraw 3D Pointing Device Manager".

import Synchronization

/// `TQ3ControllerRef`: a physical input device, such as a mouse, a tablet or a knob box, as its driver presents it.
///
/// A driver makes one and feeds it the device's buttons and values, and the motion its tracker follows. A program
/// finds controllers in the list and may give one a tracker of its own; until then it moves the system cursor's.
/// Controllers are never destroyed: one whose device has gone is decommissioned, leaves the list, and does nothing
/// from then on.
///
/// A controller, like QuickDraw 3D's objects, is used from one thread at a time; the list is behind a mutex.
public final class Q3Controller: @unchecked Sendable {

    /// `TQ3ControllerData`: what a driver says of its device.
    public struct Data {
        /// The device's signature, such as its maker and name.
        public var signature: String
        public var valueCount: Int
        public var channelCount: Int
        /// `TQ3ChannelGetMethod`: a channel's data, at most `capacity` bytes of it; nil when it can't be read.
        public var getChannel: ((_ controller: Q3Controller, _ channel: Int, _ capacity: Int) -> [UInt8]?)?
        /// `TQ3ChannelSetMethod`: sets a channel, or with nil resets it. Returns whether it was set.
        public var setChannel: ((_ controller: Q3Controller, _ channel: Int, _ data: [UInt8]?) -> Bool)?

        public init(signature: String, valueCount: Int = 0, channelCount: Int = 0,
                    getChannel: ((_ controller: Q3Controller, _ channel: Int, _ capacity: Int) -> [UInt8]?)? = nil,
                    setChannel: ((_ controller: Q3Controller, _ channel: Int, _ data: [UInt8]?) -> Bool)? = nil) {
            self.signature = signature
            self.valueCount = valueCount
            self.channelCount = channelCount
            self.getChannel = getChannel
            self.setChannel = setChannel
        }
    }

    /// `kQ3ControllerSetChannelMaxDataSize`.
    public static let maximumChannelDataSize = 256

    // MARK: The list

    private struct List: Sendable {
        /// Every controller made, in order, the decommissioned ones too.
        var controllers: [Q3Controller] = []
        var serialNumber: UInt32 = 1
    }

    private static let list = Mutex(List())

    /// The controllers in use, in the order they were made: what `Q3Controller_Next` walks.
    public static var all: [Q3Controller] {
        list.withLock { $0.controllers }.filter { !$0.isDecommissioned }
    }

    /// `Q3Controller_GetListChanged`: changes when a controller is made, decommissioned, or made active or inactive.
    public static var listSerialNumber: UInt32 { list.withLock { $0.serialNumber } }

    /// `Q3Controller_Next`: the controller after `controller`, which may have been decommissioned, or the first.
    public static func next(after controller: Q3Controller?) -> Q3Controller? {
        let controllers = list.withLock { $0.controllers }
        let start = controller.flatMap { controller in controllers.firstIndex { $0 === controller } }.map { $0 + 1 } ?? 0
        return controllers[start...].first { !$0.isDecommissioned }
    }

    private static func listChanged() { list.withLock { $0.serialNumber &+= 1 } }

    // MARK: Making

    private let data: Data
    private var ownTracker: Q3Tracker?
    private var heldButtons: UInt32 = 0
    public private(set) var values: [Float]
    public private(set) var serialNumber: UInt32 = 1
    public private(set) var isDecommissioned = false
    private var active = true

    /// `Q3Controller_New`: active, and moving the system cursor's tracker.
    public init(_ data: Data) {
        self.data = data
        values = [Float](repeating: 0, count: max(data.valueCount, 0))
        Self.list.withLock {
            $0.controllers.append(self)
            $0.serialNumber &+= 1
        }
    }

    public var signature: String { data.signature }
    public var valueCount: Int { values.count }
    public var channelCount: Int { data.channelCount }

    /// `Q3Controller_Decommission`.
    public func decommission() {
        guard !isDecommissioned else { return }
        setActive(false)
        isDecommissioned = true
        setTracker(nil)
        Self.listChanged()
    }

    /// `Q3Controller_SetActivation`: an inactive controller, as when its device is off-line, changes nothing. Its
    /// buttons are let go.
    public var isActive: Bool {
        get { active }
        set { if !isDecommissioned { setActive(newValue) } }
    }

    private func setActive(_ newValue: Bool) {
        guard newValue != active else { return }
        if !newValue { releaseButtons() }
        active = newValue
        Self.listChanged()
    }

    // MARK: Its tracker

    /// The tracker it moves: its own, or the system cursor's.
    public var tracker: Q3Tracker { ownTracker ?? Q3CursorTracker.shared.tracker }

    /// `Q3Controller_SetTracker`: the tracker to move, or the system cursor's with nil. The buttons held on the
    /// tracker it leaves are let go there, and held on the new one.
    public func setTracker(_ newTracker: Q3Tracker?) {
        guard newTracker !== ownTracker else { return }
        let held = heldButtons
        releaseButtons()
        newTracker?.addReference()
        ownTracker?.dispose()
        ownTracker = newTracker
        if active { buttons = held }
    }

    /// `Q3Controller_HasTracker`: whether it and its tracker are active, so that it's worth a driver's while.
    public var hasTracker: Bool { active && tracker.isActive }

    /// `Q3Controller_Track2DCursor`: whether it moves the system cursor, and only across the screen.
    public var tracks2DCursor: Bool { active && ownTracker == nil && !Q3CursorTracker.shared.tracksDeltas }

    /// `Q3Controller_Track3DCursor`: whether it moves the system cursor, in depth and turning too.
    public var tracks3DCursor: Bool { active && ownTracker == nil && Q3CursorTracker.shared.tracksDeltas }

    /// `Q3Controller_GetTrackerPosition`, `Q3Controller_SetTrackerPosition`.
    public var trackerPosition: Q3Point3D {
        get { tracker.position }
        set { if active { tracker.setPosition(newValue, from: self) } }
    }

    /// `Q3Controller_MoveTrackerPosition`.
    public func moveTrackerPosition(by delta: Q3Vector3D) {
        if active { tracker.movePosition(by: delta, from: self) }
    }

    /// `Q3Controller_GetTrackerOrientation`, `Q3Controller_SetTrackerOrientation`.
    public var trackerOrientation: Q3Quaternion {
        get { tracker.orientation }
        set { if active { tracker.setOrientation(newValue, from: self) } }
    }

    /// `Q3Controller_MoveTrackerOrientation`.
    public func moveTrackerOrientation(by delta: Q3Quaternion) {
        if active { tracker.moveOrientation(by: delta, from: self) }
    }

    // MARK: Buttons and values

    /// `Q3Controller_SetButtons`: a bit for each button held, which its tracker counts with its other controllers'.
    public var buttons: UInt32 {
        get { heldButtons }
        set {
            guard active, newValue != heldButtons else { return }
            let changed = heldButtons ^ newValue
            heldButtons = newValue
            tracker.changeButtons(newValue, mask: changed, from: self)
        }
    }

    private func releaseButtons() { buttons = 0 }

    /// `Q3Controller_SetValues`: as many of its values as are given.
    public func setValues(_ newValues: some Sequence<Float>) {
        guard active else { return }
        var changed = false
        for (index, value) in zip(values.indices, newValues) where values[index] != value {
            values[index] = value
            changed = true
        }
        if changed { serialNumber &+= 1 }
    }

    // MARK: Channels

    /// `Q3Controller_GetChannel`: the channel's data, empty for one that can't be read.
    public func channel(_ channel: Int, capacity: Int = Q3Controller.maximumChannelDataSize) -> [UInt8] {
        guard !isDecommissioned, channel >= 0, channel < channelCount, let getChannel = data.getChannel else { return [] }
        return getChannel(self, channel, capacity).map { Array($0.prefix(capacity)) } ?? []
    }

    /// `Q3Controller_SetChannel`: sets the channel, or resets it with nil.
    public func setChannel(_ channel: Int, to data: [UInt8]?) throws(Q3Error) {
        guard !isDecommissioned else { return }
        guard channel >= 0, channel < channelCount, data?.count ?? 0 <= Self.maximumChannelDataSize else {
            throw .parameterOutOfRange
        }
        guard let setChannel = self.data.setChannel, setChannel(self, channel, data) else { throw .controller }
    }
}

/// `TQ3ControllerStateObject`: a controller's channels, kept while a program sets its own and put back after.
public final class Q3ControllerState: Q3SharedObject {

    public let controller: Q3Controller
    private var channels: [[UInt8]] = []

    public init(_ controller: Q3Controller) {
        self.controller = controller
    }

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .controllerState] }

    /// `Q3ControllerState_SaveAndReset`.
    public func saveAndReset() throws(Q3Error) {
        channels = (0..<controller.channelCount).map { controller.channel($0) }
        for channel in channels.indices { try controller.setChannel(channel, to: nil) }
    }

    /// `Q3ControllerState_Restore`: does nothing before channels are saved.
    public func restore() throws(Q3Error) {
        for (channel, data) in channels.enumerated() { try controller.setChannel(channel, to: data) }
    }
}
