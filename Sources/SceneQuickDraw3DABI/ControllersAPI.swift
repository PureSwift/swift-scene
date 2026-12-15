// QD3DController.h: controllers, their saved states, and the trackers they move.
//
// A controller's reference is its address. Controllers are never destroyed, so one stays good for as long as the
// program runs, and the list keeps them.

import CQuickDraw3D
import SceneQuickDraw3D

private func controller(_ reference: TQ3ControllerRef) -> Q3Controller {
    Unmanaged<Q3Controller>.fromOpaque(reference).takeUnretainedValue()
}

private func reference(_ controller: Q3Controller) -> TQ3ControllerRef {
    Unmanaged.passUnretained(controller).toOpaque()
}

private func tracker(_ handle: TQ3TrackerObject) throws(Q3Error) -> Q3Tracker {
    try object(handle, as: Q3Tracker.self)
}

extension Q3Controller.Data {
    /// What a C driver says of its device, with the signature copied.
    init(_ data: TQ3ControllerData) {
        let getMethod = data.channelGetMethod, setMethod = data.channelSetMethod
        self.init(
            signature: data.signature.map { String(cString: $0) } ?? "",
            valueCount: Int(data.valueCount), channelCount: Int(data.channelCount),
            getChannel: getMethod.map { method in
                { controller, channel, capacity in
                    var bytes = [UInt8](repeating: 0, count: max(capacity, 1))
                    var size = TQ3Uns32(capacity)
                    let status = bytes.withUnsafeMutableBytes {
                        method(reference(controller), TQ3Uns32(channel), $0.baseAddress, &size)
                    }
                    return status == kQ3Success ? Array(bytes.prefix(min(Int(size), capacity))) : nil
                }
            },
            setChannel: setMethod.map { method in
                { controller, channel, data in
                    guard let data else { return method(reference(controller), TQ3Uns32(channel), nil, 0) == kQ3Success }
                    return data.withUnsafeBytes {
                        // An empty channel isn't a reset one, so it's given an address all the same.
                        withUnsafeBytes(of: UInt8(0)) { [bytes = $0] empty in
                            method(reference(controller), TQ3Uns32(channel), bytes.baseAddress ?? empty.baseAddress,
                                   TQ3Uns32(bytes.count)) == kQ3Success
                        }
                    }
                }
            })
    }
}

// MARK: - Controllers

@c @implementation
public func Q3Controller_New(_ controllerData: UnsafePointer<TQ3ControllerData>) -> TQ3ControllerRef? {
    Q3ErrorManager.bottleneck()
    return reference(Q3Controller(Q3Controller.Data(controllerData.pointee)))
}

@c @implementation
public func Q3Controller_GetListChanged(_ listChanged: UnsafeMutablePointer<TQ3Boolean>,
                                        _ serialNumber: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let current = Q3Controller.listSerialNumber
        listChanged.pointee = TQ3Boolean(current != serialNumber.pointee)
        serialNumber.pointee = current
    }
}

@c @implementation
public func Q3Controller_Next(_ controller: TQ3ControllerRef?,
                              _ nextController: UnsafeMutablePointer<TQ3ControllerRef?>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        nextController.pointee = Q3Controller.next(after: controller.map(SceneQuickDraw3DABI.controller)).map(reference)
    }
}

@c @implementation
public func Q3Controller_Decommission(_ controller: TQ3ControllerRef) -> TQ3Status {
    attempt { () throws(Q3Error) in SceneQuickDraw3DABI.controller(controller).decommission() }
}

@c @implementation
public func Q3Controller_SetActivation(_ controller: TQ3ControllerRef, _ active: TQ3Boolean) -> TQ3Status {
    attempt { () throws(Q3Error) in SceneQuickDraw3DABI.controller(controller).isActive = active.isTrue }
}

@c @implementation
public func Q3Controller_GetActivation(_ controller: TQ3ControllerRef, _ active: UnsafeMutablePointer<TQ3Boolean>) -> TQ3Status {
    attempt { () throws(Q3Error) in active.pointee = TQ3Boolean(SceneQuickDraw3DABI.controller(controller).isActive) }
}

/// The signature is cut to fit the buffer with its terminator.
@c @implementation
public func Q3Controller_GetSignature(_ controller: TQ3ControllerRef, _ signature: UnsafeMutablePointer<CChar>,
                                      _ numChars: TQ3Uns32) -> TQ3Status {
    attempt { () throws(Q3Error) in
        guard numChars > 0 else { throw .parameterOutOfRange }
        let bytes = Array(SceneQuickDraw3DABI.controller(controller).signature.utf8.prefix(Int(numChars) - 1))
        for (index, byte) in bytes.enumerated() { signature[index] = CChar(bitPattern: byte) }
        signature[bytes.count] = 0
    }
}

@c @implementation
public func Q3Controller_SetChannel(_ controller: TQ3ControllerRef, _ channel: TQ3Uns32, _ data: UnsafeRawPointer?,
                                    _ dataSize: TQ3Uns32) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let bytes = data.map { Array(UnsafeRawBufferPointer(start: $0, count: Int(dataSize))) }
        try SceneQuickDraw3DABI.controller(controller).setChannel(Int(channel), to: bytes)
    }
}

/// `dataSize` is the buffer's size, and receives the data's.
@c @implementation
public func Q3Controller_GetChannel(_ controller: TQ3ControllerRef, _ channel: TQ3Uns32, _ data: UnsafeMutableRawPointer?,
                                    _ dataSize: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let capacity = data == nil ? 0 : Int(dataSize.pointee)
        let bytes = SceneQuickDraw3DABI.controller(controller).channel(Int(channel), capacity: capacity)
        data?.copyMemory(from: bytes, byteCount: bytes.count)
        dataSize.pointee = TQ3Uns32(bytes.count)
    }
}

@c @implementation
public func Q3Controller_GetValueCount(_ controller: TQ3ControllerRef, _ valueCount: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    attempt { () throws(Q3Error) in valueCount.pointee = TQ3Uns32(SceneQuickDraw3DABI.controller(controller).valueCount) }
}

@c @implementation
public func Q3Controller_SetTracker(_ controller: TQ3ControllerRef, _ tracker: TQ3TrackerObject?) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let tracker = try tracker.map { (tracker) throws(Q3Error) in try SceneQuickDraw3DABI.tracker(tracker) }
        SceneQuickDraw3DABI.controller(controller).setTracker(tracker)
    }
}

@c @implementation
public func Q3Controller_HasTracker(_ controller: TQ3ControllerRef, _ hasTracker: UnsafeMutablePointer<TQ3Boolean>) -> TQ3Status {
    attempt { () throws(Q3Error) in hasTracker.pointee = TQ3Boolean(SceneQuickDraw3DABI.controller(controller).hasTracker) }
}

@c @implementation
public func Q3Controller_Track2DCursor(_ controller: TQ3ControllerRef, _ track2DCursor: UnsafeMutablePointer<TQ3Boolean>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        track2DCursor.pointee = TQ3Boolean(SceneQuickDraw3DABI.controller(controller).tracks2DCursor)
    }
}

@c @implementation
public func Q3Controller_Track3DCursor(_ controller: TQ3ControllerRef, _ track3DCursor: UnsafeMutablePointer<TQ3Boolean>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        track3DCursor.pointee = TQ3Boolean(SceneQuickDraw3DABI.controller(controller).tracks3DCursor)
    }
}

@c @implementation
public func Q3Controller_GetButtons(_ controller: TQ3ControllerRef, _ buttons: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    attempt { () throws(Q3Error) in buttons.pointee = SceneQuickDraw3DABI.controller(controller).buttons }
}

@c @implementation
public func Q3Controller_SetButtons(_ controller: TQ3ControllerRef, _ buttons: TQ3Uns32) -> TQ3Status {
    attempt { () throws(Q3Error) in SceneQuickDraw3DABI.controller(controller).buttons = buttons }
}

/// An inactive controller leaves the position as it is.
@c @implementation
public func Q3Controller_GetTrackerPosition(_ controller: TQ3ControllerRef, _ position: UnsafeMutablePointer<TQ3Point3D>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let controller = SceneQuickDraw3DABI.controller(controller)
        if controller.isActive { position.pointee = TQ3Point3D(controller.trackerPosition) }
    }
}

@c @implementation
public func Q3Controller_SetTrackerPosition(_ controller: TQ3ControllerRef, _ position: UnsafePointer<TQ3Point3D>) -> TQ3Status {
    attempt { () throws(Q3Error) in SceneQuickDraw3DABI.controller(controller).trackerPosition = position.pointee.q3 }
}

@c @implementation
public func Q3Controller_MoveTrackerPosition(_ controller: TQ3ControllerRef, _ delta: UnsafePointer<TQ3Vector3D>) -> TQ3Status {
    attempt { () throws(Q3Error) in SceneQuickDraw3DABI.controller(controller).moveTrackerPosition(by: delta.pointee.q3) }
}

/// An inactive controller leaves the orientation as it is.
@c @implementation
public func Q3Controller_GetTrackerOrientation(_ controller: TQ3ControllerRef,
                                               _ orientation: UnsafeMutablePointer<TQ3Quaternion>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let controller = SceneQuickDraw3DABI.controller(controller)
        if controller.isActive { orientation.pointee = TQ3Quaternion(controller.trackerOrientation) }
    }
}

@c @implementation
public func Q3Controller_SetTrackerOrientation(_ controller: TQ3ControllerRef, _ orientation: UnsafePointer<TQ3Quaternion>) -> TQ3Status {
    attempt { () throws(Q3Error) in SceneQuickDraw3DABI.controller(controller).trackerOrientation = orientation.pointee.q3 }
}

@c @implementation
public func Q3Controller_MoveTrackerOrientation(_ controller: TQ3ControllerRef, _ delta: UnsafePointer<TQ3Quaternion>) -> TQ3Status {
    attempt { () throws(Q3Error) in SceneQuickDraw3DABI.controller(controller).moveTrackerOrientation(by: delta.pointee.q3) }
}

/// Fills in at most the controller's number of values, when they've changed since `serialNumber`, or always when
/// that's NULL. An inactive controller's never have.
@c @implementation
public func Q3Controller_GetValues(_ controller: TQ3ControllerRef, _ valueCount: TQ3Uns32, _ values: UnsafeMutablePointer<Float>?,
                                   _ changed: UnsafeMutablePointer<TQ3Boolean>?,
                                   _ serialNumber: UnsafeMutablePointer<TQ3Uns32>?) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let controller = SceneQuickDraw3DABI.controller(controller)
        let differs = controller.isActive && serialNumber?.pointee != controller.serialNumber
        changed?.pointee = TQ3Boolean(differs)
        guard differs else { return }
        if let values {
            for (index, value) in controller.values.prefix(Int(valueCount)).enumerated() { values[index] = value }
        }
        serialNumber?.pointee = controller.serialNumber
    }
}

@c @implementation
public func Q3Controller_SetValues(_ controller: TQ3ControllerRef, _ values: UnsafePointer<Float>, _ valueCount: TQ3Uns32) -> TQ3Status {
    attempt { () throws(Q3Error) in
        SceneQuickDraw3DABI.controller(controller).setValues(UnsafeBufferPointer(start: values, count: Int(valueCount)))
    }
}

// MARK: - Controller states

@c @implementation
public func Q3ControllerState_New(_ controller: TQ3ControllerRef) -> TQ3ControllerStateObject? {
    Q3ErrorManager.bottleneck()
    return handle(Q3ControllerState(SceneQuickDraw3DABI.controller(controller)))
}

@c @implementation
public func Q3ControllerState_SaveAndReset(_ controllerStateObject: TQ3ControllerStateObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try object(controllerStateObject, as: Q3ControllerState.self).saveAndReset() }
}

@c @implementation
public func Q3ControllerState_Restore(_ controllerStateObject: TQ3ControllerStateObject) -> TQ3Status {
    attempt { () throws(Q3Error) in try object(controllerStateObject, as: Q3ControllerState.self).restore() }
}

// MARK: - Trackers

/// The function is given the tracker without a reference, as Apple's are.
@c @implementation
public func Q3Tracker_New(_ notifyFunc: TQ3TrackerNotifyFunc?) -> TQ3TrackerObject? {
    Q3ErrorManager.bottleneck()
    return handle(Q3Tracker(notify: notifyFunc.map { notify in
        { tracker, controller in
            _ = notify(OpaquePointer(Unmanaged.passUnretained(tracker).toOpaque()), controller.map(reference))
        }
    }))
}

@c @implementation
public func Q3Tracker_SetNotifyThresholds(_ tracker: TQ3TrackerObject, _ positionThresh: Float, _ orientationThresh: Float) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let tracker = try SceneQuickDraw3DABI.tracker(tracker)
        tracker.positionThreshold = positionThresh
        tracker.orientationThreshold = orientationThresh
    }
}

@c @implementation
public func Q3Tracker_GetNotifyThresholds(_ tracker: TQ3TrackerObject, _ positionThresh: UnsafeMutablePointer<Float>,
                                          _ orientationThresh: UnsafeMutablePointer<Float>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let tracker = try SceneQuickDraw3DABI.tracker(tracker)
        positionThresh.pointee = tracker.positionThreshold
        orientationThresh.pointee = tracker.orientationThreshold
    }
}

@c @implementation
public func Q3Tracker_SetActivation(_ tracker: TQ3TrackerObject, _ active: TQ3Boolean) -> TQ3Status {
    attempt { () throws(Q3Error) in try SceneQuickDraw3DABI.tracker(tracker).isActive = active.isTrue }
}

@c @implementation
public func Q3Tracker_GetActivation(_ tracker: TQ3TrackerObject, _ active: UnsafeMutablePointer<TQ3Boolean>) -> TQ3Status {
    attempt { () throws(Q3Error) in active.pointee = TQ3Boolean(try SceneQuickDraw3DABI.tracker(tracker).isActive) }
}

/// Fails without posting an error when no event is remembered.
@c @implementation
public func Q3Tracker_GetEventCoordinates(_ tracker: TQ3TrackerObject, _ timeStamp: TQ3Uns32,
                                          _ buttons: UnsafeMutablePointer<TQ3Uns32>?,
                                          _ position: UnsafeMutablePointer<TQ3Point3D>?,
                                          _ orientation: UnsafeMutablePointer<TQ3Quaternion>?) -> TQ3Status {
    attempt(failing: kQ3Failure) { () throws(Q3Error) -> TQ3Status in
        guard let event = try SceneQuickDraw3DABI.tracker(tracker).event(nearest: timeStamp) else { return kQ3Failure }
        buttons?.pointee = event.buttons
        position?.pointee = TQ3Point3D(event.position)
        orientation?.pointee = TQ3Quaternion(event.orientation)
        return kQ3Success
    }
}

@c @implementation
public func Q3Tracker_SetEventCoordinates(_ tracker: TQ3TrackerObject, _ timeStamp: TQ3Uns32, _ buttons: TQ3Uns32,
                                          _ position: UnsafePointer<TQ3Point3D>?,
                                          _ orientation: UnsafePointer<TQ3Quaternion>?) -> TQ3Status {
    attempt { () throws(Q3Error) in
        try SceneQuickDraw3DABI.tracker(tracker).recordEvent(at: timeStamp, buttons: buttons, position: position?.pointee.q3,
                                                             orientation: orientation?.pointee.q3)
    }
}

@c @implementation
public func Q3Tracker_GetButtons(_ tracker: TQ3TrackerObject, _ buttons: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    attempt { () throws(Q3Error) in buttons.pointee = try SceneQuickDraw3DABI.tracker(tracker).buttons }
}

@c @implementation
public func Q3Tracker_ChangeButtons(_ tracker: TQ3TrackerObject, _ controller: TQ3ControllerRef, _ buttons: TQ3Uns32,
                                    _ buttonMask: TQ3Uns32) -> TQ3Status {
    attempt { () throws(Q3Error) in
        try SceneQuickDraw3DABI.tracker(tracker).changeButtons(buttons, mask: buttonMask,
                                                               from: SceneQuickDraw3DABI.controller(controller))
    }
}

/// An inactive tracker reads as the origin, unchanged. When nothing changed since `serialNumber`, what's there is
/// left as it is.
@c @implementation
public func Q3Tracker_GetPosition(_ tracker: TQ3TrackerObject, _ position: UnsafeMutablePointer<TQ3Point3D>?,
                                  _ delta: UnsafeMutablePointer<TQ3Vector3D>?, _ changed: UnsafeMutablePointer<TQ3Boolean>?,
                                  _ serialNumber: UnsafeMutablePointer<TQ3Uns32>?) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let tracker = try SceneQuickDraw3DABI.tracker(tracker)
        let reading = tracker.readPosition(since: serialNumber?.pointee, separatingDelta: delta != nil)
        changed?.pointee = TQ3Boolean(reading != nil)
        if let reading {
            position?.pointee = TQ3Point3D(reading.value)
            delta?.pointee = TQ3Vector3D(reading.delta ?? Q3Vector3D(0, 0, 0))
            serialNumber?.pointee = reading.serialNumber
        } else if !tracker.isActive {
            position?.pointee = TQ3Point3D(x: 0, y: 0, z: 0)
            delta?.pointee = TQ3Vector3D(x: 0, y: 0, z: 0)
        }
    }
}

@c @implementation
public func Q3Tracker_SetPosition(_ tracker: TQ3TrackerObject, _ controller: TQ3ControllerRef,
                                  _ position: UnsafePointer<TQ3Point3D>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        try SceneQuickDraw3DABI.tracker(tracker).setPosition(position.pointee.q3, from: SceneQuickDraw3DABI.controller(controller))
    }
}

@c @implementation
public func Q3Tracker_MovePosition(_ tracker: TQ3TrackerObject, _ controller: TQ3ControllerRef,
                                   _ delta: UnsafePointer<TQ3Vector3D>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        try SceneQuickDraw3DABI.tracker(tracker).movePosition(by: delta.pointee.q3, from: SceneQuickDraw3DABI.controller(controller))
    }
}

/// An inactive tracker reads as unturned and unchanged. When nothing changed since `serialNumber`, what's there is
/// left as it is.
@c @implementation
public func Q3Tracker_GetOrientation(_ tracker: TQ3TrackerObject, _ orientation: UnsafeMutablePointer<TQ3Quaternion>?,
                                     _ delta: UnsafeMutablePointer<TQ3Quaternion>?, _ changed: UnsafeMutablePointer<TQ3Boolean>?,
                                     _ serialNumber: UnsafeMutablePointer<TQ3Uns32>?) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let tracker = try SceneQuickDraw3DABI.tracker(tracker)
        let reading = tracker.readOrientation(since: serialNumber?.pointee, separatingDelta: delta != nil)
        changed?.pointee = TQ3Boolean(reading != nil)
        if let reading {
            orientation?.pointee = TQ3Quaternion(reading.value)
            delta?.pointee = TQ3Quaternion(reading.delta ?? .identity)
            serialNumber?.pointee = reading.serialNumber
        } else if !tracker.isActive {
            orientation?.pointee = TQ3Quaternion(.identity)
            delta?.pointee = TQ3Quaternion(.identity)
        }
    }
}

@c @implementation
public func Q3Tracker_SetOrientation(_ tracker: TQ3TrackerObject, _ controller: TQ3ControllerRef,
                                     _ orientation: UnsafePointer<TQ3Quaternion>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        try SceneQuickDraw3DABI.tracker(tracker).setOrientation(orientation.pointee.q3,
                                                                from: SceneQuickDraw3DABI.controller(controller))
    }
}

@c @implementation
public func Q3Tracker_MoveOrientation(_ tracker: TQ3TrackerObject, _ controller: TQ3ControllerRef,
                                      _ delta: UnsafePointer<TQ3Quaternion>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        try SceneQuickDraw3DABI.tracker(tracker).moveOrientation(by: delta.pointee.q3,
                                                                 from: SceneQuickDraw3DABI.controller(controller))
    }
}

// MARK: - The cursor's tracker

/// The C function told of the cursor's changes, as the engine's closure holds it.
private struct CursorNotify: @unchecked Sendable {
    let function: TQ3CursorTrackerNotifyFunc
}

private nonisolated(unsafe) var cursorNotify: CursorNotify?

@c @implementation
public func Q3CursorTracker_PrepareTracking() -> TQ3Status {
    attempt { () throws(Q3Error) in Q3CursorTracker.shared.prepare() }
}

@c @implementation
public func Q3CursorTracker_SetTrackDeltas(_ trackDeltas: TQ3Boolean) -> TQ3Status {
    attempt { () throws(Q3Error) in Q3CursorTracker.shared.tracksDeltas = trackDeltas.isTrue }
}

@c @implementation
public func Q3CursorTracker_GetAndClearDeltas(_ depth: UnsafeMutablePointer<Float>?, _ orientation: UnsafeMutablePointer<TQ3Quaternion>?,
                                              _ hasOrientation: UnsafeMutablePointer<TQ3Boolean>?,
                                              _ changed: UnsafeMutablePointer<TQ3Boolean>?,
                                              _ serialNumber: UnsafeMutablePointer<TQ3Uns32>?) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let deltas = Q3CursorTracker.shared.takeDeltas(since: serialNumber?.pointee)
        changed?.pointee = TQ3Boolean(deltas != nil)
        guard let deltas else { return }
        depth?.pointee = deltas.depth
        orientation?.pointee = TQ3Quaternion(deltas.orientation)
        hasOrientation?.pointee = TQ3Boolean(deltas.hasOrientation)
        serialNumber?.pointee = deltas.serialNumber
    }
}

@c @implementation
public func Q3CursorTracker_SetNotifyFunc(_ notifyFunc: TQ3CursorTrackerNotifyFunc?) -> TQ3Status {
    attempt { () throws(Q3Error) in
        cursorNotify = notifyFunc.map { CursorNotify(function: $0) }
        if let notify = cursorNotify {
            Q3CursorTracker.shared.notify = { notify.function() }
        } else {
            Q3CursorTracker.shared.notify = nil
        }
    }
}

@c @implementation
public func Q3CursorTracker_GetNotifyFunc(_ notifyFunc: UnsafeMutablePointer<TQ3CursorTrackerNotifyFunc?>) -> TQ3Status {
    attempt { () throws(Q3Error) in notifyFunc.pointee = cursorNotify?.function }
}
