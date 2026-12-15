import CQuickDraw3D
import Synchronization
import Testing
import SceneQuickDraw3D
import SceneQuickDraw3DABI

/// What the callbacks below saw.
private let channelData = Mutex<[TQ3Uns32: [UInt8]]>([:])
private let notified = Mutex(0)
private let cursorNotified = Mutex(0)

/// QD3DController.h: a device driver's controller, and the trackers it moves. The list of controllers and the cursor
/// tracker are the whole process's, so these run one at a time.
@Suite(.serialized) struct ControllerFunctionTests {

    private func makeController(signature: String = "Test:Dial", values: TQ3Uns32 = 3) throws -> TQ3ControllerRef {
        try signature.withCString { name in
            var data = TQ3ControllerData(
                signature: UnsafeMutablePointer(mutating: name), valueCount: values, channelCount: 2,
                channelGetMethod: { _, channel, data, size in
                    let bytes = channelData.withLock { $0[channel] ?? [] }
                    if let data, size.pointee >= bytes.count { bytes.withUnsafeBytes { data.copyMemory(from: $0.baseAddress!, byteCount: $0.count) } }
                    size.pointee = TQ3Uns32(bytes.count)
                    return kQ3Success
                },
                channelSetMethod: { _, channel, data, size in
                    let bytes = data.map { Array(UnsafeRawBufferPointer(start: $0, count: Int(size))) }
                    channelData.withLock { $0[channel] = bytes ?? [0xFF] }
                    return kQ3Success
                })
            return try #require(Q3Controller_New(&data))
        }
    }

    @Test func controllersAreListedUntilDecommissioned() throws {
        var changed = kQ3False, serial: TQ3Uns32 = 0
        #expect(Q3Controller_GetListChanged(&changed, &serial) == kQ3Success)
        #expect(Q3Controller_GetListChanged(&changed, &serial) == kQ3Success && changed == kQ3False)
        let controller = try makeController()
        #expect(Q3Controller_GetListChanged(&changed, &serial) == kQ3Success && changed == kQ3True)

        var listed: [TQ3ControllerRef] = [], next: TQ3ControllerRef?
        #expect(Q3Controller_Next(nil, &next) == kQ3Success)
        while let found = next {
            listed.append(found)
            #expect(Q3Controller_Next(found, &next) == kQ3Success)
        }
        #expect(listed.contains(controller))

        var signature = [CChar](repeating: 1, count: 32)
        #expect(Q3Controller_GetSignature(controller, &signature, 32) == kQ3Success)
        #expect(String(cString: signature) == "Test:Dial")
        #expect(Q3Controller_GetSignature(controller, &signature, 5) == kQ3Success)
        #expect(String(cString: signature) == "Test")

        #expect(Q3Controller_Decommission(controller) == kQ3Success)
        #expect(Q3Controller_GetListChanged(&changed, &serial) == kQ3Success && changed == kQ3True)
    }

    @Test func valuesAreReadOnlyWhenTheyChange() throws {
        let controller = try makeController()
        defer { _ = Q3Controller_Decommission(controller) }
        var count: TQ3Uns32 = 0
        #expect(Q3Controller_GetValueCount(controller, &count) == kQ3Success && count == 3)
        #expect(Q3Controller_SetValues(controller, [1, 2, 3], 3) == kQ3Success)
        var values: [Float] = [0, 0, 0], changed = kQ3False, serial: TQ3Uns32 = 0
        #expect(Q3Controller_GetValues(controller, 3, &values, &changed, &serial) == kQ3Success)
        #expect(changed == kQ3True && values == [1, 2, 3])
        values = [9, 9, 9]
        #expect(Q3Controller_GetValues(controller, 3, &values, &changed, &serial) == kQ3Success)
        #expect(changed == kQ3False && values == [9, 9, 9])
    }

    @Test func channelsGoThroughTheDriversMethods() throws {
        let controller = try makeController()
        defer { _ = Q3Controller_Decommission(controller) }
        #expect(Q3Controller_SetChannel(controller, 1, [5, 6, 7] as [UInt8], 3) == kQ3Success)
        var bytes = [UInt8](repeating: 0, count: 8), size: TQ3Uns32 = 8
        #expect(Q3Controller_GetChannel(controller, 1, &bytes, &size) == kQ3Success)
        #expect(size == 3 && bytes[..<3] == [5, 6, 7])

        // A state object keeps the channels, resets them, and puts them back.
        let state = try #require(Q3ControllerState_New(controller))
        defer { _ = Q3Object_Dispose(state) }
        #expect(Q3ControllerState_SaveAndReset(state) == kQ3Success)
        #expect(channelData.withLock { $0[1] } == [0xFF])
        #expect(Q3ControllerState_Restore(state) == kQ3Success)
        #expect(channelData.withLock { $0[1] } == [5, 6, 7])
    }

    @Test func aTrackerIsMovedAndTold() throws {
        notified.withLock { $0 = 0 }
        let notify: TQ3TrackerNotifyFunc = { _, _ in
            notified.withLock { $0 += 1 }
            return kQ3Success
        }
        let tracker = try #require(Q3Tracker_New(notify))
        let controller = try makeController()
        defer {
            _ = Q3Controller_Decommission(controller)
            _ = Q3Object_Dispose(tracker)
        }
        #expect(Q3Controller_SetTracker(controller, tracker) == kQ3Success)
        var flag = kQ3False
        #expect(Q3Controller_HasTracker(controller, &flag) == kQ3Success && flag == kQ3True)
        #expect(Q3Controller_Track2DCursor(controller, &flag) == kQ3Success && flag == kQ3False)

        var start = TQ3Point3D(x: 1, y: 2, z: 3), step = TQ3Vector3D(x: 0.5, y: 0, z: 0)
        #expect(Q3Controller_SetTrackerPosition(controller, &start) == kQ3Success)
        #expect(Q3Controller_MoveTrackerPosition(controller, &step) == kQ3Success)
        #expect(notified.withLock { $0 } == 2)

        // With somewhere for the delta, it's given apart from the position, then starts over.
        var position = TQ3Point3D(), delta = TQ3Vector3D(), changed = kQ3False, serial: TQ3Uns32 = 0
        #expect(Q3Tracker_GetPosition(tracker, &position, &delta, &changed, &serial) == kQ3Success)
        #expect(changed == kQ3True && position.x == 1 && position.z == 3 && delta.x == 0.5)
        #expect(Q3Tracker_GetPosition(tracker, &position, &delta, &changed, &serial) == kQ3Success && changed == kQ3False)

        // A small move isn't worth telling.
        #expect(Q3Tracker_SetNotifyThresholds(tracker, 2, 0) == kQ3Success)
        #expect(Q3Tracker_MovePosition(tracker, controller, &step) == kQ3Success)
        #expect(notified.withLock { $0 } == 2)

        // Buttons are the controllers' together, and let go with the controller.
        var buttons: TQ3Uns32 = 0
        #expect(Q3Controller_SetButtons(controller, 0b101) == kQ3Success)
        #expect(Q3Tracker_GetButtons(tracker, &buttons) == kQ3Success && buttons == 0b101)
        #expect(Q3Controller_SetActivation(controller, kQ3False) == kQ3Success)
        #expect(Q3Tracker_GetButtons(tracker, &buttons) == kQ3Success && buttons == 0)
    }

    @Test func eventsAreFoundByTheirTime() throws {
        let tracker = try #require(Q3Tracker_New(nil))
        defer { _ = Q3Object_Dispose(tracker) }
        for time in 1...3 {
            var position = TQ3Point3D(x: Float(time), y: 0, z: 0)
            #expect(Q3Tracker_SetEventCoordinates(tracker, TQ3Uns32(time * 100), TQ3Uns32(time), &position, nil) == kQ3Success)
        }
        var buttons: TQ3Uns32 = 0, position = TQ3Point3D()
        #expect(Q3Tracker_GetEventCoordinates(tracker, 190, &buttons, &position, nil) == kQ3Success)
        #expect(buttons == 2 && position.x == 2)
    }

    @Test func theCursorTrackerAccumulatesDeltas() throws {
        cursorNotified.withLock { $0 = 0 }
        #expect(Q3CursorTracker_SetTrackDeltas(kQ3True) == kQ3Success)
        #expect(Q3CursorTracker_SetNotifyFunc { cursorNotified.withLock { $0 += 1 } } == kQ3Success)
        defer {
            _ = Q3CursorTracker_SetNotifyFunc(nil)
            _ = Q3CursorTracker_SetTrackDeltas(kQ3False)
        }
        var function: TQ3CursorTrackerNotifyFunc?
        #expect(Q3CursorTracker_GetNotifyFunc(&function) == kQ3Success && function != nil)
        let controller = try makeController()
        defer { _ = Q3Controller_Decommission(controller) }
        #expect(Q3CursorTracker_PrepareTracking() == kQ3Success)
        var flag = kQ3False
        #expect(Q3Controller_Track3DCursor(controller, &flag) == kQ3Success && flag == kQ3True)
        _ = Q3CursorTracker_GetAndClearDeltas(nil, nil, nil, nil, nil)

        var step = TQ3Vector3D(x: 0, y: 0, z: 0.25)
        #expect(Q3Controller_MoveTrackerPosition(controller, &step) == kQ3Success)
        #expect(cursorNotified.withLock { $0 } > 0)
        var depth: Float = 0, hasOrientation = kQ3True, changed = kQ3False, serial: TQ3Uns32 = 0
        #expect(Q3CursorTracker_GetAndClearDeltas(&depth, nil, &hasOrientation, &changed, &serial) == kQ3Success)
        #expect(changed == kQ3True && depth == 0.25 && hasOrientation == kQ3False)
        #expect(Q3CursorTracker_GetAndClearDeltas(&depth, nil, &hasOrientation, &changed, &serial) == kQ3Success)
        #expect(changed == kQ3False)
    }
}
