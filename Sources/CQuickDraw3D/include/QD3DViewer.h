/*! @header QD3DViewer.h
        Declares the 3D Viewer, which shows a 3D metafile's model in a pane of a window, with controls the user looks
        around it with.

        Quesa dropped the Viewer; it's declared from Apple's QuickDraw 3D documentation, with the values of flags the
        documentation leaves out from Quesa's old header. The documentation's 32-bit longs are TQ3Int32 and TQ3Uns32,
        as the rest of the API's are. On a Macintosh the Viewer was a library of its own; here it's part of
        libQuickDraw3D.

        A viewer draws into its port's pixels, so it needs Q3Host_SetPortMethods. Its events, cursors, menus and
        clipboard are the program's Toolbox's, which gives them with Q3Host_SetViewerMethods; see QD3DHost.h.

	@ignore	_Nullable
	@ignore _Nonnull
 */
#ifndef QD3D_VIEWER_HDR
#define QD3D_VIEWER_HDR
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
//      Macintosh types
//-----------------------------------------------------------------------------
// What the Viewer takes beyond QD3D.h's Macintosh types, left to the Mac OS
// headers as those are.
#if !defined(QD3D_HAS_MAC_TYPES) && !defined(macintosh)
    #if !defined(__MACTYPES__)
        typedef unsigned char                   Boolean;

        typedef struct Point {
            int16_t                             v;
            int16_t                             h;
        } Point;

        typedef struct Rect {
            int16_t                             top;
            int16_t                             left;
            int16_t                             bottom;
            int16_t                             right;
        } Rect;
    #endif

    #if !defined(__QUICKDRAW__)
        typedef struct Picture                  * _Nullable * PicHandle;
    #endif
#endif





//=============================================================================
//      Constants
//-----------------------------------------------------------------------------
/*!
 *  @enum
 *      TQ3ViewerFlags
 *  @discussion
 *      A viewer's flags, as Q3ViewerNew and Q3ViewerSetFlags take them.
 *
 *  @constant kQ3ViewerShowBadge            Shows a badge while the controller strip is hidden. Clicking it shows the strip.
 *  @constant kQ3ViewerActive               The viewer is active. An inactive viewer's controls are dimmed.
 *  @constant kQ3ViewerControllerVisible    Shows the controller strip.
 *  @constant kQ3ViewerDrawFrame            Draws a one-pixel frame within the pane.
 *  @constant kQ3ViewerDraggingOff          Turns drag and drop off.
 *  @constant kQ3ViewerButtonCamera         Shows the camera viewpoint control.
 *  @constant kQ3ViewerButtonTruck          Shows the distance button.
 *  @constant kQ3ViewerButtonOrbit          Shows the rotate button.
 *  @constant kQ3ViewerButtonZoom           Shows the zoom button.
 *  @constant kQ3ViewerButtonDolly          Shows the move button.
 *  @constant kQ3ViewerButtonReset          Shows the reset button.
 *  @constant kQ3ViewerOutputTextMode       Writes metafiles as text.
 *  @constant kQ3ViewerDragMode             Responds only to drag and drop, and to the badge.
 *  @constant kQ3ViewerDrawGrowBox          Draws a grow box in the pane's lower-right corner, for the window's size.
 *  @constant kQ3ViewerDrawDragBorder       Draws a border, which the model is dragged by, around the picture.
 *  @constant kQ3ViewerDraggingInOff        Turns dragging into the viewer off.
 *  @constant kQ3ViewerDraggingOutOff       Turns dragging out of the viewer off.
 *  @constant kQ3ViewerButtonOptions        Shows the options button. New in 1.6.
 *  @constant kQ3ViewerPaneGrowBox          Draws a grow box in the controller strip, for the pane's size. New in 1.6.
 *  @constant kQ3ViewerDefault              Stands for the default flags.
 */
typedef enum TQ3ViewerFlags QUESA_ENUM_BASE(TQ3Uns32) {
    kQ3ViewerShowBadge                          = 1 << 0,
    kQ3ViewerActive                             = 1 << 1,
    kQ3ViewerControllerVisible                  = 1 << 2,
    kQ3ViewerDrawFrame                          = 1 << 3,
    kQ3ViewerDraggingOff                        = 1 << 4,
    kQ3ViewerButtonCamera                       = 1 << 5,
    kQ3ViewerButtonTruck                        = 1 << 6,
    kQ3ViewerButtonOrbit                        = 1 << 7,
    kQ3ViewerButtonZoom                         = 1 << 8,
    kQ3ViewerButtonDolly                        = 1 << 9,
    kQ3ViewerButtonReset                        = 1 << 10,
    kQ3ViewerOutputTextMode                     = 1 << 11,
    kQ3ViewerDragMode                           = 1 << 12,
    kQ3ViewerDrawGrowBox                        = 1 << 13,
    kQ3ViewerDrawDragBorder                     = 1 << 14,
    kQ3ViewerDraggingInOff                      = 1 << 15,
    kQ3ViewerDraggingOutOff                     = 1 << 16,
    kQ3ViewerButtonOptions                      = 1 << 17,
    kQ3ViewerPaneGrowBox                        = 1 << 18,
    kQ3ViewerDefault                            = 0x80000000
} TQ3ViewerFlags;


/*!
 *  @enum
 *      TQ3ViewerStateFlags
 *  @discussion
 *      What Q3ViewerGetState returns.
 *
 *  @constant kQ3ViewerEmpty                The viewer has no model.
 *  @constant kQ3ViewerHasModel             The viewer has a model.
 *  @constant kQ3ViewerHasUndo              Something can be undone.
 */
typedef enum TQ3ViewerStateFlags QUESA_ENUM_BASE(TQ3Uns32) {
    kQ3ViewerEmpty                              = 0,
    kQ3ViewerHasModel                           = 1 << 0,
    kQ3ViewerHasUndo                            = 1 << 1
} TQ3ViewerStateFlags;


/*!
 *  @enum
 *      TQ3ViewerCameraView
 *  @discussion
 *      The views Q3ViewerSetCameraByView sets.
 *
 *  @constant kQ3ViewerCameraRestore        The camera's original view.
 *  @constant kQ3ViewerCameraFit            All of the model, from where the camera looks from now.
 *  @constant kQ3ViewerCameraFront          The model's front.
 *  @constant kQ3ViewerCameraBack           The model's back.
 *  @constant kQ3ViewerCameraLeft           The model's left side.
 *  @constant kQ3ViewerCameraRight          The model's right side.
 *  @constant kQ3ViewerCameraTop            The model's top.
 *  @constant kQ3ViewerCameraBottom         The model's bottom.
 */
typedef enum TQ3ViewerCameraView QUESA_ENUM_BASE(TQ3Uns32) {
    kQ3ViewerCameraRestore                      = 0,
    kQ3ViewerCameraFit                          = 1,
    kQ3ViewerCameraFront                        = 2,
    kQ3ViewerCameraBack                         = 3,
    kQ3ViewerCameraLeft                         = 4,
    kQ3ViewerCameraRight                        = 5,
    kQ3ViewerCameraTop                          = 6,
    kQ3ViewerCameraBottom                       = 7
} TQ3ViewerCameraView;


// Gestalt's selector for the Viewer, and its answers.
#define gestaltQD3DViewer                       Q3_OBJECT_TYPE('q', '3', 'v', 'c')
#define gestaltQD3DViewerNotPresent             0
#define gestaltQD3DViewerAvailable              1





//=============================================================================
//      Types
//-----------------------------------------------------------------------------
// Rect and Point by names Swift can use: it hides the ones Apple's MacTypes.h
// declares.
typedef Rect                                    TQ3ViewerRect;
typedef Point                                   TQ3ViewerPoint;


// QD3D.h declares TQ3ViewerObject. A viewer isn't a QuickDraw 3D object, though:
// Q3Object_Dispose and the others don't take one.


/*!
 *  @typedef
 *      TQ3ViewerDrawingCallbackMethod
 *  @discussion
 *      Called each time Q3ViewerDraw, Q3ViewerDrawContent or Q3ViewerDrawControlStrip has drawn a viewer, or the
 *      viewer has drawn itself as the user looks around.
 *
 *  @param theViewer        The viewer.
 *  @param data             The data the method was set with.
 *  @result                 noErr, or the error the drawing function returns.
 */
typedef Q3_CALLBACK_API_C(OSErr, TQ3ViewerDrawingCallbackMethod)(
                            TQ3ViewerObject             _Nonnull theViewer,
                            const void                  * _Nullable data);


/*!
 *  @typedef
 *      TQ3ViewerWindowResizeCallbackMethod
 *  @discussion
 *      Called when the window's grow box, which kQ3ViewerDrawGrowBox draws, is clicked. It tracks the mouse and
 *      resizes the window. The viewer then grows by as much as the window did, unless the method set its bounds, and
 *      draws itself. Without it, the host's Toolbox resizes the window; see TQ3HostViewerGrowMethod.
 *
 *  @param theViewer        The viewer.
 *  @param data             The data the method was set with.
 *  @result                 noErr, or an error.
 */
typedef Q3_CALLBACK_API_C(OSErr, TQ3ViewerWindowResizeCallbackMethod)(
                            TQ3ViewerObject             _Nonnull theViewer,
                            const void                  * _Nullable data);


/*!
 *  @typedef
 *      TQ3ViewerPaneResizeNotifyCallbackMethod
 *  @discussion
 *      Called when the user has resized the viewer with the pane's grow box, which kQ3ViewerPaneGrowBox draws. It
 *      updates the parts of the window the viewer uncovered, and calls Q3ViewerDraw.
 *
 *  @param theViewer        The viewer, whose new pane Q3ViewerGetBounds gives.
 *  @param data             The data the method was set with.
 *  @result                 noErr, or an error.
 */
typedef Q3_CALLBACK_API_C(OSErr, TQ3ViewerPaneResizeNotifyCallbackMethod)(
                            TQ3ViewerObject             _Nonnull theViewer,
                            const void                  * _Nullable data);





//=============================================================================
//      Function prototypes
//-----------------------------------------------------------------------------
// Functions returning OSErr return noErr, or paramErr (-50) unless they say
// otherwise, with the QuickDraw 3D error behind it posted.

/*!
 *  @functiongroup Creating and destroying viewers
 */

/*!
 *  @function   Q3ViewerNew
 *  @discussion A new viewer in a part of a window, in the port's coordinates, or with a NULL port, one that draws
 *              nothing until Q3ViewerSetPort gives it one. It starts QuickDraw 3D if the program hasn't. With no
 *              flags at all it takes the default ones.
 */
Q3_EXTERN_API_C ( TQ3ViewerObject _Nullable )
Q3ViewerNew (
    CGrafPtr                      port,
    const Rect                    * _Nullable rect,
    TQ3Uns32                      flags
);

/*!
 *  @function   Q3ViewerDispose
 *  @discussion Disposes of a viewer. The last takes the data Q3ViewerWriteData gave with it.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerDispose (
    TQ3ViewerObject _Nullable     theViewer
);


/*!
 *  @functiongroup Attaching data to a viewer
 */

/*!
 *  @function   Q3ViewerUseFile
 *  @discussion Shows the model of a metafile that's open.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerUseFile (
    TQ3ViewerObject _Nullable     theViewer,
    TQ3Int32                      refNum
);

/*!
 *  @function   Q3ViewerUseData
 *  @discussion Shows the model of a metafile in memory, which the viewer doesn't keep.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerUseData (
    TQ3ViewerObject _Nullable     theViewer,
    const void                    * _Nullable data,
    TQ3Int32                      size
);


/*!
 *  @functiongroup Updating viewer data
 */

/*!
 *  @function   Q3ViewerWriteFile
 *  @discussion Writes the model to an open file, with its view hints, and one for the camera if it's been moved.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerWriteFile (
    TQ3ViewerObject _Nullable     theViewer,
    TQ3Int32                      refNum
);

/*!
 *  @function   Q3ViewerWriteData
 *  @discussion Writes the model to memory, and gives its address and size, or 0. The memory is the library's, until
 *              the last viewer is disposed of.
 */
Q3_EXTERN_API_C ( TQ3Uns32 )
Q3ViewerWriteData (
    TQ3ViewerObject _Nullable     theViewer,
    void                          * _Nullable * _Nullable data
);


/*!
 *  @functiongroup Drawing a viewer
 */

/*!
 *  @function   Q3ViewerDraw
 *  @discussion Draws a viewer: its picture, controller strip, border and the rest.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerDraw (
    TQ3ViewerObject _Nullable     theViewer
);

/*!
 *  @function   Q3ViewerDrawContent
 *  @discussion Draws a viewer's picture.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerDrawContent (
    TQ3ViewerObject _Nullable     theViewer
);

/*!
 *  @function   Q3ViewerDrawControlStrip
 *  @discussion Draws what isn't a viewer's picture: its controller strip, badge, border, frame and grow boxes.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerDrawControlStrip (
    TQ3ViewerObject _Nullable     theViewer
);

/*!
 *  @function   Q3ViewerGetPict
 *  @discussion The picture a viewer shows, in a handle the program disposes of. NULL without a
 *              TQ3HostViewerHandleMethod to make the handle with.
 */
Q3_EXTERN_API_C ( PicHandle _Nullable )
Q3ViewerGetPict (
    TQ3ViewerObject _Nullable     theViewer
);


/*!
 *  @functiongroup A viewer's controls
 */

/*!
 *  @function   Q3ViewerGetButtonRect
 *  @discussion Where a button of the controller strip is, in the port's coordinates.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerGetButtonRect (
    TQ3ViewerObject _Nullable     theViewer,
    TQ3Uns32                      button,
    Rect                          * _Nullable rect
);

/*!
 *  @function   Q3ViewerGetCurrentButton
 *  @discussion The button whose tool a drag in the picture uses: truck, orbit, zoom or dolly.
 */
Q3_EXTERN_API_C ( TQ3Uns32 )
Q3ViewerGetCurrentButton (
    TQ3ViewerObject _Nullable     theViewer
);

/*!
 *  @function   Q3ViewerSetCurrentButton
 *  @discussion Sets the button whose tool a drag in the picture uses.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerSetCurrentButton (
    TQ3ViewerObject _Nullable     theViewer,
    TQ3Uns32                      button
);


/*!
 *  @functiongroup A viewer's model and view
 */

/*!
 *  @function   Q3ViewerUseGroup
 *  @discussion Shows a group as the viewer's model.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerUseGroup (
    TQ3ViewerObject _Nullable     theViewer,
    TQ3GroupObject _Nullable      group
);

/*!
 *  @function   Q3ViewerGetGroup
 *  @discussion A new reference to the viewer's model.
 */
Q3_EXTERN_API_C ( TQ3GroupObject _Nullable )
Q3ViewerGetGroup (
    TQ3ViewerObject _Nullable     theViewer
);

/*!
 *  @function   Q3ViewerSetBackgroundColor
 *  @discussion Sets the colour behind the model.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerSetBackgroundColor (
    TQ3ViewerObject _Nullable     theViewer,
    const TQ3ColorARGB            * _Nullable color
);

/*!
 *  @function   Q3ViewerGetBackgroundColor
 *  @discussion The colour behind the model.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerGetBackgroundColor (
    TQ3ViewerObject _Nullable     theViewer,
    TQ3ColorARGB                  * _Nullable color
);

/*!
 *  @function   Q3ViewerGetView
 *  @discussion The viewer's view. It's the viewer's, with no new reference for the program, which doesn't dispose of
 *              it.
 */
Q3_EXTERN_API_C ( TQ3ViewObject _Nullable )
Q3ViewerGetView (
    TQ3ViewerObject _Nullable     theViewer
);

/*!
 *  @function   Q3ViewerRestoreView
 *  @discussion Puts the camera back as the model's view hints have it, or where it sees all of the model's front, and draws
 *              the picture.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerRestoreView (
    TQ3ViewerObject _Nullable     theViewer
);

/*!
 *  @function   Q3ViewerGetCameraCount
 *  @discussion How many view angle cameras the model's view hints have.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerGetCameraCount (
    TQ3ViewerObject _Nullable     theViewer,
    TQ3Uns32                      * _Nullable cnt
);

/*!
 *  @function   Q3ViewerSetCameraByNumber
 *  @discussion Looks from one of the model's view hints' cameras, the first being 1, and draws the picture.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerSetCameraByNumber (
    TQ3ViewerObject _Nullable     theViewer,
    TQ3Uns32                      cameraNo
);

/*!
 *  @function   Q3ViewerSetCameraByView
 *  @discussion Looks at the model from one of its sides, or so all of it fits, and draws the picture.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerSetCameraByView (
    TQ3ViewerObject _Nullable     theViewer,
    TQ3ViewerCameraView           viewType
);


/*!
 *  @functiongroup A viewer's state
 */

/*!
 *  @function   Q3ViewerGetVersion
 *  @discussion The Viewer's version, 1.6.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerGetVersion (
    TQ3Uns32                      * _Nullable majorRevision,
    TQ3Uns32                      * _Nullable minorRevision
);

/*!
 *  @function   Q3ViewerGetReleaseVersion
 *  @discussion The Viewer's version as a 'vers' resource has it, 0x01608000.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerGetReleaseVersion (
    TQ3Uns32                      * _Nullable releaseRevision
);

/*!
 *  @function   Q3ViewerSetFlags
 *  @discussion Sets a viewer's flags, which show when it's next drawn.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerSetFlags (
    TQ3ViewerObject _Nullable     theViewer,
    TQ3Uns32                      flags
);

/*!
 *  @function   Q3ViewerGetFlags
 *  @discussion A viewer's flags, with the default ones in kQ3ViewerDefault's place.
 */
Q3_EXTERN_API_C ( TQ3Uns32 )
Q3ViewerGetFlags (
    TQ3ViewerObject _Nullable     theViewer
);

/*!
 *  @function   Q3ViewerSetBounds
 *  @discussion Moves a viewer's pane, which shows when it's next drawn.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerSetBounds (
    TQ3ViewerObject _Nullable     theViewer,
    const Rect                    * _Nullable bounds
);

/*!
 *  @function   Q3ViewerGetBounds
 *  @discussion A viewer's pane.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerGetBounds (
    TQ3ViewerObject _Nullable     theViewer,
    Rect                          * _Nullable bounds
);

/*!
 *  @function   Q3ViewerSetDimension
 *  @discussion Sets the size in the model's view hints, making one when it has none.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerSetDimension (
    TQ3ViewerObject _Nullable     theViewer,
    TQ3Uns32                      width,
    TQ3Uns32                      height
);

/*!
 *  @function   Q3ViewerGetDimension
 *  @discussion The size in the model's view hints, or the pane's when they have none.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerGetDimension (
    TQ3ViewerObject _Nullable     theViewer,
    TQ3Uns32                      * _Nullable width,
    TQ3Uns32                      * _Nullable height
);

/*!
 *  @function   Q3ViewerGetMinimumDimension
 *  @discussion The size of the smallest pane that holds the controller strip.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerGetMinimumDimension (
    TQ3ViewerObject _Nullable     theViewer,
    TQ3Uns32                      * _Nullable width,
    TQ3Uns32                      * _Nullable height
);

/*!
 *  @function   Q3ViewerSetPort
 *  @discussion Sets the port a viewer draws into.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerSetPort (
    TQ3ViewerObject _Nullable     theViewer,
    CGrafPtr                      port
);

/*!
 *  @function   Q3ViewerGetPort
 *  @discussion The port a viewer draws into.
 */
Q3_EXTERN_API_C ( CGrafPtr )
Q3ViewerGetPort (
    TQ3ViewerObject _Nullable     theViewer
);

/*!
 *  @function   Q3ViewerGetState
 *  @discussion Whether a viewer has a model, and anything to undo.
 */
Q3_EXTERN_API_C ( TQ3Uns32 )
Q3ViewerGetState (
    TQ3ViewerObject _Nullable     theViewer
);


/*!
 *  @functiongroup Handling viewer events
 */

/*!
 *  @function   Q3ViewerEvent
 *  @discussion Handles an event, if it's a click in the viewer or a key it uses, and returns whether it did. It needs
 *              a TQ3HostViewerEventMethod to read the event with. A program calls this, or the four functions below,
 *              but not both.
 */
Q3_EXTERN_API_C ( Boolean )
Q3ViewerEvent (
    TQ3ViewerObject _Nullable     theViewer,
    EventRecord                   * _Nullable evt
);

/*!
 *  @function   Q3ViewerMouseDown
 *  @discussion Tells a viewer of a click at a point on the screen, and returns whether it's the viewer's. It needs a
 *              TQ3HostViewerLocalMethod to find the point in the port; without one, the point is in the port's
 *              coordinates.
 */
Q3_EXTERN_API_C ( Boolean )
Q3ViewerMouseDown (
    TQ3ViewerObject _Nullable     theViewer,
    TQ3Int32                      x,
    TQ3Int32                      y
);

/*!
 *  @function   Q3ViewerContinueTracking
 *  @discussion Tells a viewer where the mouse is while it's still down, and returns whether the viewer is following it.
 */
Q3_EXTERN_API_C ( Boolean )
Q3ViewerContinueTracking (
    TQ3ViewerObject _Nullable     theViewer,
    TQ3Int32                      x,
    TQ3Int32                      y
);

/*!
 *  @function   Q3ViewerMouseUp
 *  @discussion Tells a viewer where the mouse was let go, and returns whether the viewer was following it.
 */
Q3_EXTERN_API_C ( Boolean )
Q3ViewerMouseUp (
    TQ3ViewerObject _Nullable     theViewer,
    TQ3Int32                      x,
    TQ3Int32                      y
);

/*!
 *  @function   Q3ViewerHandleKeyEvent
 *  @discussion Handles a key event, if it's an arrow key, and returns whether it did. It needs a
 *              TQ3HostViewerEventMethod to read the event with.
 */
Q3_EXTERN_API_C ( Boolean )
Q3ViewerHandleKeyEvent (
    TQ3ViewerObject _Nullable     theViewer,
    EventRecord                   * _Nullable evt
);


/*!
 *  @functiongroup Managing cursors
 */

/*!
 *  @function   Q3ViewerAdjustCursor
 *  @discussion Sets the cursor for a point in the port's coordinates, and returns whether the cursor is the viewer's
 *              there. It needs a TQ3HostViewerCursorMethod to set it with.
 */
Q3_EXTERN_API_C ( Boolean )
Q3ViewerAdjustCursor (
    TQ3ViewerObject _Nullable     theViewer,
    const Point                   * _Nullable pt
);

/*!
 *  @function   Q3ViewerCursorChanged
 *  @discussion Tells a viewer the program has changed the cursor, so it sets its own again.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerCursorChanged (
    TQ3ViewerObject _Nullable     theViewer
);


/*!
 *  @functiongroup Handling edit commands
 */

/*!
 *  @function   Q3ViewerCut
 *  @discussion Copies the model to the clipboard, clears it, and draws the viewer.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerCut (
    TQ3ViewerObject _Nullable     theViewer
);

/*!
 *  @function   Q3ViewerCopy
 *  @discussion Copies the model to the clipboard: the Toolbox's, or without its TQ3HostViewerPutScrapMethod, one the
 *              program's viewers share.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerCopy (
    TQ3ViewerObject _Nullable     theViewer
);

/*!
 *  @function   Q3ViewerPaste
 *  @discussion Shows the clipboard's model, and draws the viewer, or returns noTypeErr (-102) when it has none.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerPaste (
    TQ3ViewerObject _Nullable     theViewer
);

/*!
 *  @function   Q3ViewerClear
 *  @discussion Takes the model away, and draws the viewer.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerClear (
    TQ3ViewerObject _Nullable     theViewer
);

/*!
 *  @function   Q3ViewerUndo
 *  @discussion Takes back the last thing done, a move of the camera or an edit, and draws the viewer.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerUndo (
    TQ3ViewerObject _Nullable     theViewer
);

/*!
 *  @function   Q3ViewerGetUndoString
 *  @discussion What Q3ViewerUndo takes back, without the word "Undo", and whether there's anything.
 *
 *  @param str              Receives the string, with a zero after it when there's room.
 *  @param cnt              The buffer's size, which receives the length copied.
 */
Q3_EXTERN_API_C ( Boolean )
Q3ViewerGetUndoString (
    TQ3ViewerObject _Nullable     theViewer,
    char                          * _Nullable str,
    TQ3Uns32                      * _Nullable cnt
);


/*!
 *  @functiongroup Callbacks
 */

/*!
 *  @function   Q3ViewerSetDrawingCallbackMethod
 *  @discussion Sets the method called once a viewer is drawn, or with NULL, removes it.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerSetDrawingCallbackMethod (
    TQ3ViewerObject _Nullable     theViewer,
    TQ3ViewerDrawingCallbackMethod _Nullable callbackMethod,
    const void                    * _Nullable data
);

/*!
 *  @function   Q3ViewerSetWindowResizeCallback
 *  @discussion Sets the method the window's grow box calls, or with NULL, removes it. New in 1.6.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerSetWindowResizeCallback (
    TQ3ViewerObject _Nullable     theViewer,
    TQ3ViewerWindowResizeCallbackMethod _Nullable callbackMethod,
    const void                    * _Nullable data
);

/*!
 *  @function   Q3ViewerSetPaneResizeNotifyCallback
 *  @discussion Sets the method called once the pane's grow box resizes a viewer, or with NULL, removes it. New in 1.6.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerSetPaneResizeNotifyCallback (
    TQ3ViewerObject _Nullable     theViewer,
    TQ3ViewerPaneResizeNotifyCallbackMethod _Nullable callbackMethod,
    const void                    * _Nullable data
);


/*!
 *  @functiongroup Rendering options
 *      New in 1.6: what the options button's menu sets.
 */

/*!
 *  @function   Q3ViewerSetRendererType
 *  @discussion Sets the type of renderer a viewer draws with, and draws it.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerSetRendererType (
    TQ3ViewerObject _Nullable     theViewer,
    TQ3ObjectType                 rendererType
);

/*!
 *  @function   Q3ViewerGetRendererType
 *  @discussion The type of renderer a viewer draws with.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerGetRendererType (
    TQ3ViewerObject _Nullable     theViewer,
    TQ3ObjectType                 * _Nullable rendererType
);

/*!
 *  @function   Q3ViewerChangeBrightness
 *  @discussion Scales each light's original brightness, 1 putting it back, and draws the viewer.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerChangeBrightness (
    TQ3ViewerObject _Nullable     theViewer,
    float                         brightness
);

/*!
 *  @function   Q3ViewerSetRemoveBackfaces
 *  @discussion Sets whether the backs of faces are left out, and draws the viewer. They're shown to start with.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerSetRemoveBackfaces (
    TQ3ViewerObject _Nullable     theViewer,
    TQ3Boolean                    remove
);

/*!
 *  @function   Q3ViewerGetRemoveBackfaces
 *  @discussion Whether the backs of faces are left out.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerGetRemoveBackfaces (
    TQ3ViewerObject _Nullable     theViewer,
    TQ3Boolean                    * _Nullable remove
);

/*!
 *  @function   Q3ViewerSetPhongShading
 *  @discussion Sets whether the model is lit with highlights, by the Phong shader, or without, by the Lambert shader,
 *              and draws the viewer. It's Phong to start with.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerSetPhongShading (
    TQ3ViewerObject _Nullable     theViewer,
    TQ3Boolean                    phong
);

/*!
 *  @function   Q3ViewerGetPhongShading
 *  @discussion Whether the model is lit by the Phong shader.
 */
Q3_EXTERN_API_C ( OSErr )
Q3ViewerGetPhongShading (
    TQ3ViewerObject _Nullable     theViewer,
    TQ3Boolean                    * _Nullable phong
);





//=============================================================================
//      C++ postamble
//-----------------------------------------------------------------------------
#ifdef __cplusplus
}
#endif

#endif
