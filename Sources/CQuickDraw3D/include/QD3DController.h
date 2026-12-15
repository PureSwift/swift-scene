/*! @header QD3DController.h
        Declares the controllers and trackers that bring input devices to QuickDraw 3D programs.

        Quesa dropped these; they're declared from Apple's QuickDraw 3D documentation, whose 32-bit unsigned longs
        are TQ3Uns32, as the rest of the API's are.

	@ignore	_Nullable
	@ignore _Nonnull
 */
#ifndef QD3D_CONTROLLER_HDR
#define QD3D_CONTROLLER_HDR
//=============================================================================
//      Include files
//-----------------------------------------------------------------------------
#include "QD3D.h"





//=============================================================================
//      C++ preamble
//-----------------------------------------------------------------------------
#ifdef __cplusplus
extern "C" {
#endif





//=============================================================================
//      Constants
//-----------------------------------------------------------------------------
// The most data a channel's set method is given.
#define kQ3ControllerSetChannelMaxDataSize      256





//=============================================================================
//      Types
//-----------------------------------------------------------------------------
/*!
 *  @typedef
 *      TQ3ChannelGetMethod
 *  @discussion
 *      Reads a controller's channel, such as a device's sensitivity.
 *
 *  @param controller       The controller.
 *  @param channel          The channel's index.
 *  @param data             Receives its data.
 *  @param dataSize         The size of the buffer, which receives the size of the data.
 */
typedef Q3_CALLBACK_API_C(TQ3Status, TQ3ChannelGetMethod)(
                            TQ3ControllerRef            _Nonnull controller,
                            TQ3Uns32                    channel,
                            void                        * _Nullable data,
                            TQ3Uns32                    * _Nonnull dataSize);


/*!
 *  @typedef
 *      TQ3ChannelSetMethod
 *  @discussion
 *      Sets a controller's channel.
 *
 *  @param controller       The controller.
 *  @param channel          The channel's index.
 *  @param data             Its data, or NULL to reset the channel.
 *  @param dataSize         The size of the data.
 */
typedef Q3_CALLBACK_API_C(TQ3Status, TQ3ChannelSetMethod)(
                            TQ3ControllerRef            _Nonnull controller,
                            TQ3Uns32                    channel,
                            const void                  * _Nullable data,
                            TQ3Uns32                    dataSize);


/*!
 *  @struct
 *      TQ3ControllerData
 *  @discussion
 *      What a device's driver tells of its controller.
 *
 *  @field signature            The device's signature: its maker and name.
 *  @field valueCount           How many values it gives.
 *  @field channelCount         How many channels it has.
 *  @field channelGetMethod     Reads a channel, or NULL.
 *  @field channelSetMethod     Sets a channel, or NULL.
 */
typedef struct TQ3ControllerData {
    char                                        * _Nullable signature;
    TQ3Uns32                                    valueCount;
    TQ3Uns32                                    channelCount;
    TQ3ChannelGetMethod _Nullable               channelGetMethod;
    TQ3ChannelSetMethod _Nullable               channelSetMethod;
} TQ3ControllerData;


/*!
 *  @typedef
 *      TQ3TrackerNotifyFunc
 *  @discussion
 *      Tells a program that a tracker moved, or its buttons changed. It's never called while it's running.
 *
 *  @param tracker          The tracker.
 *  @param controller       The controller that changed it.
 */
typedef Q3_CALLBACK_API_C(TQ3Status, TQ3TrackerNotifyFunc)(
                            TQ3TrackerObject            _Nonnull tracker,
                            TQ3ControllerRef            _Nullable controller);


/*!
 *  @typedef
 *      TQ3CursorTrackerNotifyFunc
 *  @discussion
 *      Tells a program that the cursor tracker's depth or orientation changed.
 */
typedef Q3_CALLBACK_API_C(void, TQ3CursorTrackerNotifyFunc)(void);





//=============================================================================
//      Function prototypes
//-----------------------------------------------------------------------------
/*!
 *  @function   Q3Controller_New
 *  @discussion A new controller, active and driving the system cursor's
 *              tracker.
 */
Q3_EXTERN_API_C ( TQ3ControllerRef _Nullable )
Q3Controller_New (
    const TQ3ControllerData       * _Nonnull controllerData
);

/*!
 *  @function   Q3Controller_GetListChanged
 *  @discussion Whether the list of controllers changed since the serial
 *              number was the list's, which it becomes.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Controller_GetListChanged (
    TQ3Boolean                    * _Nonnull listChanged,
    TQ3Uns32                      * _Nonnull serialNumber
);

/*!
 *  @function   Q3Controller_Next
 *  @discussion The controller after one in the list, or the first after NULL.
 *              The last is followed by NULL.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Controller_Next (
    TQ3ControllerRef _Nullable    controller,
    TQ3ControllerRef _Nullable    * _Nonnull nextController
);

/*!
 *  @function   Q3Controller_Decommission
 *  @discussion Takes a controller out of use when its device goes. References
 *              to it stay good.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Controller_Decommission (
    TQ3ControllerRef _Nonnull     controller
);

/*!
 *  @function   Q3Controller_SetActivation
 *  @discussion Makes a controller active or inactive.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Controller_SetActivation (
    TQ3ControllerRef _Nonnull     controller,
    TQ3Boolean                    active
);

/*!
 *  @function   Q3Controller_GetActivation
 *  @discussion Whether a controller is active.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Controller_GetActivation (
    TQ3ControllerRef _Nonnull     controller,
    TQ3Boolean                    * _Nonnull active
);

/*!
 *  @function   Q3Controller_GetSignature
 *  @discussion Copies a controller's signature, cut to numChars bytes with
 *              its terminator.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Controller_GetSignature (
    TQ3ControllerRef _Nonnull     controller,
    char                          * _Nonnull signature,
    TQ3Uns32                      numChars
);

/*!
 *  @function   Q3Controller_SetChannel
 *  @discussion Sets a controller's channel, or resets it with NULL.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Controller_SetChannel (
    TQ3ControllerRef _Nonnull     controller,
    TQ3Uns32                      channel,
    const void                    * _Nullable data,
    TQ3Uns32                      dataSize
);

/*!
 *  @function   Q3Controller_GetChannel
 *  @discussion Reads a controller's channel.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Controller_GetChannel (
    TQ3ControllerRef _Nonnull     controller,
    TQ3Uns32                      channel,
    void                          * _Nullable data,
    TQ3Uns32                      * _Nonnull dataSize
);

/*!
 *  @function   Q3Controller_GetValueCount
 *  @discussion How many values a controller gives.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Controller_GetValueCount (
    TQ3ControllerRef _Nonnull     controller,
    TQ3Uns32                      * _Nonnull valueCount
);

/*!
 *  @function   Q3Controller_SetTracker
 *  @discussion Sets the tracker a controller moves, or with NULL, the system
 *              cursor's.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Controller_SetTracker (
    TQ3ControllerRef _Nonnull     controller,
    TQ3TrackerObject _Nullable    tracker
);

/*!
 *  @function   Q3Controller_HasTracker
 *  @discussion Whether a controller is active and moves an active tracker.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Controller_HasTracker (
    TQ3ControllerRef _Nonnull     controller,
    TQ3Boolean                    * _Nonnull hasTracker
);

/*!
 *  @function   Q3Controller_Track2DCursor
 *  @discussion Whether a controller moves the system cursor, and only across
 *              the screen.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Controller_Track2DCursor (
    TQ3ControllerRef _Nonnull     controller,
    TQ3Boolean                    * _Nonnull track2DCursor
);

/*!
 *  @function   Q3Controller_Track3DCursor
 *  @discussion Whether a controller moves the system cursor, with its depth
 *              and orientation.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Controller_Track3DCursor (
    TQ3ControllerRef _Nonnull     controller,
    TQ3Boolean                    * _Nonnull track3DCursor
);

/*!
 *  @function   Q3Controller_GetButtons
 *  @discussion A controller's buttons, a bit for each.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Controller_GetButtons (
    TQ3ControllerRef _Nonnull     controller,
    TQ3Uns32                      * _Nonnull buttons
);

/*!
 *  @function   Q3Controller_SetButtons
 *  @discussion Sets a controller's buttons.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Controller_SetButtons (
    TQ3ControllerRef _Nonnull     controller,
    TQ3Uns32                      buttons
);

/*!
 *  @function   Q3Controller_GetTrackerPosition
 *  @discussion The position of a controller's tracker.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Controller_GetTrackerPosition (
    TQ3ControllerRef _Nonnull     controller,
    TQ3Point3D                    * _Nonnull position
);

/*!
 *  @function   Q3Controller_SetTrackerPosition
 *  @discussion Sets the position of a controller's tracker.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Controller_SetTrackerPosition (
    TQ3ControllerRef _Nonnull     controller,
    const TQ3Point3D              * _Nonnull position
);

/*!
 *  @function   Q3Controller_MoveTrackerPosition
 *  @discussion Moves a controller's tracker.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Controller_MoveTrackerPosition (
    TQ3ControllerRef _Nonnull     controller,
    const TQ3Vector3D             * _Nonnull delta
);

/*!
 *  @function   Q3Controller_GetTrackerOrientation
 *  @discussion The orientation of a controller's tracker.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Controller_GetTrackerOrientation (
    TQ3ControllerRef _Nonnull     controller,
    TQ3Quaternion                 * _Nonnull orientation
);

/*!
 *  @function   Q3Controller_SetTrackerOrientation
 *  @discussion Sets the orientation of a controller's tracker.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Controller_SetTrackerOrientation (
    TQ3ControllerRef _Nonnull     controller,
    const TQ3Quaternion           * _Nonnull orientation
);

/*!
 *  @function   Q3Controller_MoveTrackerOrientation
 *  @discussion Turns a controller's tracker.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Controller_MoveTrackerOrientation (
    TQ3ControllerRef _Nonnull     controller,
    const TQ3Quaternion           * _Nonnull delta
);

/*!
 *  @function   Q3Controller_GetValues
 *  @discussion A controller's values, when they changed since the serial
 *              number was theirs, which it becomes. With no serial number
 *              they're always given.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Controller_GetValues (
    TQ3ControllerRef _Nonnull     controller,
    TQ3Uns32                      valueCount,
    float                         * _Nullable values,
    TQ3Boolean                    * _Nullable changed,
    TQ3Uns32                      * _Nullable serialNumber
);

/*!
 *  @function   Q3Controller_SetValues
 *  @discussion Sets a controller's values.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Controller_SetValues (
    TQ3ControllerRef _Nonnull     controller,
    const float                   * _Nonnull values,
    TQ3Uns32                      valueCount
);

/*!
 *  @function   Q3ControllerState_New
 *  @discussion A new object to keep a controller's channels in.
 */
Q3_EXTERN_API_C ( TQ3ControllerStateObject _Nullable )
Q3ControllerState_New (
    TQ3ControllerRef _Nonnull     controller
);

/*!
 *  @function   Q3ControllerState_SaveAndReset
 *  @discussion Keeps the controller's channels, and resets them.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3ControllerState_SaveAndReset (
    TQ3ControllerStateObject _Nonnull controllerStateObject
);

/*!
 *  @function   Q3ControllerState_Restore
 *  @discussion Sets the controller's channels back to those kept.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3ControllerState_Restore (
    TQ3ControllerStateObject _Nonnull controllerStateObject
);

/*!
 *  @function   Q3Tracker_New
 *  @discussion A new tracker, active, at the origin, with a function to tell
 *              of its changes or NULL.
 */
Q3_EXTERN_API_C ( TQ3TrackerObject _Nullable )
Q3Tracker_New (
    TQ3TrackerNotifyFunc _Nullable notifyFunc
);

/*!
 *  @function   Q3Tracker_SetNotifyThresholds
 *  @discussion Sets how far a tracker moves, or turns in radians, before its
 *              function is told.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Tracker_SetNotifyThresholds (
    TQ3TrackerObject _Nonnull     tracker,
    float                         positionThresh,
    float                         orientationThresh
);

/*!
 *  @function   Q3Tracker_GetNotifyThresholds
 *  @discussion How far a tracker moves or turns before its function is told.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Tracker_GetNotifyThresholds (
    TQ3TrackerObject _Nonnull     tracker,
    float                         * _Nonnull positionThresh,
    float                         * _Nonnull orientationThresh
);

/*!
 *  @function   Q3Tracker_SetActivation
 *  @discussion Makes a tracker active or inactive.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Tracker_SetActivation (
    TQ3TrackerObject _Nonnull     tracker,
    TQ3Boolean                    active
);

/*!
 *  @function   Q3Tracker_GetActivation
 *  @discussion Whether a tracker is active.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Tracker_GetActivation (
    TQ3TrackerObject _Nonnull     tracker,
    TQ3Boolean                    * _Nonnull active
);

/*!
 *  @function   Q3Tracker_GetEventCoordinates
 *  @discussion The event recorded nearest a time, dropping those before it.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Tracker_GetEventCoordinates (
    TQ3TrackerObject _Nonnull     tracker,
    TQ3Uns32                      timeStamp,
    TQ3Uns32                      * _Nullable buttons,
    TQ3Point3D                    * _Nullable position,
    TQ3Quaternion                 * _Nullable orientation
);

/*!
 *  @function   Q3Tracker_SetEventCoordinates
 *  @discussion Records the tracker's buttons, position and orientation at a
 *              time, keeping the last ten.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Tracker_SetEventCoordinates (
    TQ3TrackerObject _Nonnull     tracker,
    TQ3Uns32                      timeStamp,
    TQ3Uns32                      buttons,
    const TQ3Point3D              * _Nullable position,
    const TQ3Quaternion           * _Nullable orientation
);

/*!
 *  @function   Q3Tracker_GetButtons
 *  @discussion The buttons down on any of a tracker's controllers.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Tracker_GetButtons (
    TQ3TrackerObject _Nonnull     tracker,
    TQ3Uns32                      * _Nonnull buttons
);

/*!
 *  @function   Q3Tracker_ChangeButtons
 *  @discussion Sets the tracker's buttons that buttonMask has.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Tracker_ChangeButtons (
    TQ3TrackerObject _Nonnull     tracker,
    TQ3ControllerRef _Nonnull     controller,
    TQ3Uns32                      buttons,
    TQ3Uns32                      buttonMask
);

/*!
 *  @function   Q3Tracker_GetPosition
 *  @discussion A tracker's position, and how far it has been moved since,
 *              which is added to it when delta is NULL.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Tracker_GetPosition (
    TQ3TrackerObject _Nonnull     tracker,
    TQ3Point3D                    * _Nullable position,
    TQ3Vector3D                   * _Nullable delta,
    TQ3Boolean                    * _Nullable changed,
    TQ3Uns32                      * _Nullable serialNumber
);

/*!
 *  @function   Q3Tracker_SetPosition
 *  @discussion Sets a tracker's position.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Tracker_SetPosition (
    TQ3TrackerObject _Nonnull     tracker,
    TQ3ControllerRef _Nonnull     controller,
    const TQ3Point3D              * _Nonnull position
);

/*!
 *  @function   Q3Tracker_MovePosition
 *  @discussion Moves a tracker.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Tracker_MovePosition (
    TQ3TrackerObject _Nonnull     tracker,
    TQ3ControllerRef _Nonnull     controller,
    const TQ3Vector3D             * _Nonnull delta
);

/*!
 *  @function   Q3Tracker_GetOrientation
 *  @discussion A tracker's orientation, and how far it has been turned since,
 *              which is added to it when delta is NULL.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Tracker_GetOrientation (
    TQ3TrackerObject _Nonnull     tracker,
    TQ3Quaternion                 * _Nullable orientation,
    TQ3Quaternion                 * _Nullable delta,
    TQ3Boolean                    * _Nullable changed,
    TQ3Uns32                      * _Nullable serialNumber
);

/*!
 *  @function   Q3Tracker_SetOrientation
 *  @discussion Sets a tracker's orientation.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Tracker_SetOrientation (
    TQ3TrackerObject _Nonnull     tracker,
    TQ3ControllerRef _Nonnull     controller,
    const TQ3Quaternion           * _Nonnull orientation
);

/*!
 *  @function   Q3Tracker_MoveOrientation
 *  @discussion Turns a tracker.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Tracker_MoveOrientation (
    TQ3TrackerObject _Nonnull     tracker,
    TQ3ControllerRef _Nonnull     controller,
    const TQ3Quaternion           * _Nonnull delta
);

/*!
 *  @function   Q3CursorTracker_PrepareTracking
 *  @discussion Readies the system cursor's tracker, before a program first
 *              asks for its deltas.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3CursorTracker_PrepareTracking (
    void
);

/*!
 *  @function   Q3CursorTracker_SetTrackDeltas
 *  @discussion Sets whether the cursor's depth and orientation are tracked.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3CursorTracker_SetTrackDeltas (
    TQ3Boolean                    trackDeltas
);

/*!
 *  @function   Q3CursorTracker_GetAndClearDeltas
 *  @discussion How far the cursor has moved in depth and turned since this
 *              was last asked.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3CursorTracker_GetAndClearDeltas (
    float                         * _Nullable depth,
    TQ3Quaternion                 * _Nullable orientation,
    TQ3Boolean                    * _Nullable hasOrientation,
    TQ3Boolean                    * _Nullable changed,
    TQ3Uns32                      * _Nullable serialNumber
);

/*!
 *  @function   Q3CursorTracker_SetNotifyFunc
 *  @discussion Sets the function told of the cursor's changes in depth and
 *              orientation.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3CursorTracker_SetNotifyFunc (
    TQ3CursorTrackerNotifyFunc _Nullable notifyFunc
);

/*!
 *  @function   Q3CursorTracker_GetNotifyFunc
 *  @discussion The function told of the cursor's changes in depth and
 *              orientation.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3CursorTracker_GetNotifyFunc (
    TQ3CursorTrackerNotifyFunc _Nullable * _Nonnull notifyFunc
);





//=============================================================================
//      C++ postamble
//-----------------------------------------------------------------------------
#ifdef __cplusplus
}
#endif

#endif

