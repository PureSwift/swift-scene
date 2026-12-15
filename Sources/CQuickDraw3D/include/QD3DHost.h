/*! @header QD3DHost.h
        How a program's own Macintosh Toolbox shows libQuickDraw3D the pixels of its windows and ports, and gives the
        3D Viewer its events, cursors, menus and clipboard.

        Not part of QuickDraw 3D. On a Macintosh, a Macintosh draw context drew into its window or graphics port
        through the system's QuickDraw. A program rebuilt for another system links a Toolbox of its own, whose
        windows and ports libQuickDraw3D can't see into, so that Toolbox registers these methods once, before any
        frame is drawn, and each Macintosh draw context draws into the pixels they give, as a pixmap draw context
        draws into its pixmap.

        QD3DViewer.h's viewers draw the same way. What else they used of the Toolbox it gives with a second set of
        methods, each of which may be NULL: a viewer without one goes without what it does.

	@ignore	_Nullable
	@ignore _Nonnull
 */
#ifndef QD3D_HOST_HDR
#define QD3D_HOST_HDR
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
//      Types
//-----------------------------------------------------------------------------
/*!
 *  @typedef
 *      TQ3HostPortPixmapMethod
 *  @discussion
 *      Gives the pixels of a Macintosh draw context's window or graphics port, as the draw context has them: the
 *      window, the graphics port, or both. The pixmap's rows run from the port's top left, and the draw context's
 *      pane is in its pixels. It's called as each frame starts and whenever the draw context's size is asked for,
 *      so a window may change size between frames.
 *
 *  @param window           The draw context's window, or NULL.
 *  @param grafPort         The draw context's graphics port, or NULL.
 *  @param pixmap           Receives the port's pixels.
 *  @param refCon           The methods' reference constant.
 *  @result                 kQ3Success, or kQ3Failure when the port has no pixels to draw into.
 */
typedef Q3_CALLBACK_API_C(TQ3Status,            TQ3HostPortPixmapMethod)(
                            CWindowPtr                  window,
                            CGrafPtr                    grafPort,
                            TQ3Pixmap                   * _Nonnull pixmap,
                            void                        * _Nullable refCon);


/*!
 *  @typedef
 *      TQ3HostPortDrawnMethod
 *  @discussion
 *      Tells the Toolbox that a frame has been drawn into a port's pixels, so it can show them.
 *
 *  @param window           The draw context's window, or NULL.
 *  @param grafPort         The draw context's graphics port, or NULL.
 *  @param area             The part of the pixels drawn: the draw context's pane.
 *  @param refCon           The methods' reference constant.
 */
typedef Q3_CALLBACK_API_C(void,                 TQ3HostPortDrawnMethod)(
                            CWindowPtr                  window,
                            CGrafPtr                    grafPort,
                            const TQ3Area               * _Nonnull area,
                            void                        * _Nullable refCon);


/*!
 *  @struct
 *      TQ3HostPortMethods
 *  @discussion
 *      The methods a Toolbox registers with Q3Host_SetPortMethods.
 *
 *  @field pixmap           Gives a port's pixels.
 *  @field drawn            Called after each frame is drawn into a port, or NULL.
 *  @field refCon           Passed to each method.
 */
typedef struct TQ3HostPortMethods {
    TQ3HostPortPixmapMethod _Nonnull                pixmap;
    TQ3HostPortDrawnMethod _Nullable                drawn;
    void                                            * _Nullable refCon;
} TQ3HostPortMethods;


/*!
 *  @enum
 *      TQ3HostEventType
 *  @discussion
 *      What an event is to a viewer.
 *
 *  @constant kQ3HostEventNone          None of the rest.
 *  @constant kQ3HostEventMouseDown     The mouse was pressed.
 *  @constant kQ3HostEventMouseMoved    The mouse moved.
 *  @constant kQ3HostEventMouseUp       The mouse was let go.
 *  @constant kQ3HostEventKeyDown       A key was pressed, or repeated.
 *  @constant kQ3HostEventActivate      The window became active.
 *  @constant kQ3HostEventDeactivate    The window became inactive.
 */
typedef enum TQ3HostEventType QUESA_ENUM_BASE(TQ3Uns32) {
    kQ3HostEventNone                            = 0,
    kQ3HostEventMouseDown                       = 1,
    kQ3HostEventMouseMoved                      = 2,
    kQ3HostEventMouseUp                         = 3,
    kQ3HostEventKeyDown                         = 4,
    kQ3HostEventActivate                        = 5,
    kQ3HostEventDeactivate                      = 6
} TQ3HostEventType;


/*!
 *  @struct
 *      TQ3HostEvent
 *  @discussion
 *      An event, as a TQ3HostViewerEventMethod reads it from the Toolbox's EventRecord.
 *
 *  @field type             What the event is.
 *  @field x                A mouse event's place, in the port's coordinates.
 *  @field y                A mouse event's place, in the port's coordinates.
 *  @field character        A key event's character. The arrows are 28 (left), 29 (right), 30 (up) and 31 (down).
 *  @field optionKey        Whether the Option key was down.
 */
typedef struct TQ3HostEvent {
    TQ3HostEventType                            type;
    TQ3Int32                                    x;
    TQ3Int32                                    y;
    TQ3Uns32                                    character;
    TQ3Boolean                                  optionKey;
} TQ3HostEvent;


/*!
 *  @enum
 *      TQ3HostCursor
 *  @discussion
 *      The cursors a viewer sets.
 *
 *  @constant kQ3HostCursorArrow        Over the controller strip.
 *  @constant kQ3HostCursorHand         Over what the model is dragged by.
 *  @constant kQ3HostCursorTruck        Over the picture, with the distance button down.
 *  @constant kQ3HostCursorOrbit        Over the picture, with the rotate button down.
 *  @constant kQ3HostCursorZoom         Over the picture, with the zoom button down.
 *  @constant kQ3HostCursorDolly        Over the picture, with the move button down.
 */
typedef enum TQ3HostCursor QUESA_ENUM_BASE(TQ3Uns32) {
    kQ3HostCursorArrow                          = 0,
    kQ3HostCursorHand                           = 1,
    kQ3HostCursorTruck                          = 2,
    kQ3HostCursorOrbit                          = 3,
    kQ3HostCursorZoom                           = 4,
    kQ3HostCursorDolly                          = 5
} TQ3HostCursor;


/*!
 *  @struct
 *      TQ3HostMenuItem
 *  @discussion
 *      An item of a viewer's pop-up menu.
 *
 *  @field title            The item's title, in UTF-8, or NULL for a line between items.
 *  @field isChecked        Whether the item has a check mark.
 */
typedef struct TQ3HostMenuItem {
    const char                                  * _Nullable title;
    TQ3Boolean                                  isChecked;
} TQ3HostMenuItem;


/*!
 *  @typedef
 *      TQ3HostViewerEventMethod
 *  @discussion
 *      Reads an event for Q3ViewerEvent and Q3ViewerHandleKeyEvent.
 *
 *  @param grafPort         The viewer's port.
 *  @param event            The program's event.
 *  @param hostEvent        Receives the event.
 *  @param refCon           The methods' reference constant.
 *  @result                 kQ3Success, or kQ3Failure when the event isn't for the port's window.
 */
typedef Q3_CALLBACK_API_C(TQ3Status,            TQ3HostViewerEventMethod)(
                            CGrafPtr                    grafPort,
                            const EventRecord           * _Nonnull event,
                            TQ3HostEvent                * _Nonnull hostEvent,
                            void                        * _Nullable refCon);


/*!
 *  @typedef
 *      TQ3HostViewerLocalMethod
 *  @discussion
 *      Turns a point on the screen into the port's coordinates, as GlobalToLocal does, for Q3ViewerMouseDown and the
 *      functions with it. Without it, their points are taken to be in the port's coordinates already.
 *
 *  @param grafPort         The viewer's port.
 *  @param x                The point, which is changed.
 *  @param y                The point, which is changed.
 *  @param refCon           The methods' reference constant.
 */
typedef Q3_CALLBACK_API_C(void,                 TQ3HostViewerLocalMethod)(
                            CGrafPtr                    grafPort,
                            TQ3Int32                    * _Nonnull x,
                            TQ3Int32                    * _Nonnull y,
                            void                        * _Nullable refCon);


/*!
 *  @typedef
 *      TQ3HostViewerMouseMethod
 *  @discussion
 *      Waits for the mouse to move or be let go, as GetMouse and StillDown are called in turn, so that Q3ViewerEvent
 *      follows a drag to its end. Without it, Q3ViewerEvent follows the drag through the events it's given next.
 *
 *  @param grafPort         The viewer's port.
 *  @param x                Receives the mouse's place, in the port's coordinates.
 *  @param y                Receives the mouse's place, in the port's coordinates.
 *  @param refCon           The methods' reference constant.
 *  @result                 Whether the mouse is still down.
 */
typedef Q3_CALLBACK_API_C(TQ3Boolean,           TQ3HostViewerMouseMethod)(
                            CGrafPtr                    grafPort,
                            TQ3Int32                    * _Nonnull x,
                            TQ3Int32                    * _Nonnull y,
                            void                        * _Nullable refCon);


/*!
 *  @typedef
 *      TQ3HostViewerCursorMethod
 *  @discussion
 *      Sets the cursor.
 *
 *  @param grafPort         The viewer's port.
 *  @param cursor           The cursor.
 *  @param refCon           The methods' reference constant.
 */
typedef Q3_CALLBACK_API_C(void,                 TQ3HostViewerCursorMethod)(
                            CGrafPtr                    grafPort,
                            TQ3HostCursor               cursor,
                            void                        * _Nullable refCon);


/*!
 *  @typedef
 *      TQ3HostViewerMenuMethod
 *  @discussion
 *      Pops up the camera or the options button's menu, and waits for a choice. Without it, those buttons do nothing.
 *
 *  @param grafPort         The viewer's port.
 *  @param button           The button, in the port's coordinates.
 *  @param numItems         How many items the menu has.
 *  @param items            The menu's items.
 *  @param refCon           The methods' reference constant.
 *  @result                 The number of the item chosen, the first being 1, or 0 for none.
 */
typedef Q3_CALLBACK_API_C(TQ3Uns32,             TQ3HostViewerMenuMethod)(
                            CGrafPtr                    grafPort,
                            const TQ3Area               * _Nonnull button,
                            TQ3Uns32                    numItems,
                            const TQ3HostMenuItem       * _Nonnull items,
                            void                        * _Nullable refCon);


/*!
 *  @typedef
 *      TQ3HostViewerPutScrapMethod
 *  @discussion
 *      Puts a model on the clipboard, in place of what's there.
 *
 *  @param metafile         The model, as a '3DMF' scrap has it.
 *  @param metafileSize     Its size.
 *  @param picture          The viewer's picture, as a 'PICT' scrap has it, or NULL.
 *  @param pictureSize      Its size.
 *  @param refCon           The methods' reference constant.
 *  @result                 Success or failure of the operation.
 */
typedef Q3_CALLBACK_API_C(TQ3Status,            TQ3HostViewerPutScrapMethod)(
                            const void                  * _Nonnull metafile,
                            TQ3Uns32                    metafileSize,
                            const void                  * _Nullable picture,
                            TQ3Uns32                    pictureSize,
                            void                        * _Nullable refCon);


/*!
 *  @typedef
 *      TQ3HostViewerGetScrapMethod
 *  @discussion
 *      Gives the clipboard's '3DMF' scrap. It's called for its size, then again for its data.
 *
 *  @param metafile         Receives the data, or NULL to get only its size.
 *  @param metafileSize     Receives the size.
 *  @param refCon           The methods' reference constant.
 *  @result                 kQ3Success, or kQ3Failure when the clipboard has none.
 */
typedef Q3_CALLBACK_API_C(TQ3Status,            TQ3HostViewerGetScrapMethod)(
                            void                        * _Nullable metafile,
                            TQ3Uns32                    * _Nonnull metafileSize,
                            void                        * _Nullable refCon);


/*!
 *  @typedef
 *      TQ3HostViewerHandleMethod
 *  @discussion
 *      Makes a handle of the Toolbox's Memory Manager with data copied into it, which the program disposes of.
 *
 *  @param data             The data.
 *  @param size             Its size.
 *  @param refCon           The methods' reference constant.
 *  @result                 The handle, or NULL.
 */
typedef Q3_CALLBACK_API_C(Handle _Nullable,     TQ3HostViewerHandleMethod)(
                            const void                  * _Nonnull data,
                            TQ3Uns32                    size,
                            void                        * _Nullable refCon);


/*!
 *  @typedef
 *      TQ3HostViewerDragMethod
 *  @discussion
 *      Drags a model out of a viewer, to the end of the drag. What's dragged into a viewer, the program gives it with
 *      Q3ViewerUseData.
 *
 *  @param grafPort         The viewer's port.
 *  @param event            The event that starts the drag, or NULL from Q3ViewerMouseDown.
 *  @param metafile         The model, as a '3DMF' drag flavor has it.
 *  @param metafileSize     Its size.
 *  @param refCon           The methods' reference constant.
 */
typedef Q3_CALLBACK_API_C(void,                 TQ3HostViewerDragMethod)(
                            CGrafPtr                    grafPort,
                            const EventRecord           * _Nullable event,
                            const void                  * _Nonnull metafile,
                            TQ3Uns32                    metafileSize,
                            void                        * _Nullable refCon);


/*!
 *  @typedef
 *      TQ3HostViewerGrowMethod
 *  @discussion
 *      Resizes the viewer's window from its grow box, as GrowWindow and SizeWindow do, to the end of the drag. The
 *      viewer grows with the window. Without it, or the program's own method from Q3ViewerSetWindowResizeCallback, a
 *      click in the grow box is left to the program.
 *
 *  @param grafPort         The viewer's port.
 *  @param refCon           The methods' reference constant.
 */
typedef Q3_CALLBACK_API_C(void,                 TQ3HostViewerGrowMethod)(
                            CGrafPtr                    grafPort,
                            void                        * _Nullable refCon);


/*!
 *  @struct
 *      TQ3HostViewerMethods
 *  @discussion
 *      The methods a Toolbox registers with Q3Host_SetViewerMethods. Any but the reference constant may be NULL for
 *      one it doesn't have.
 *
 *  @field event            Reads an event.
 *  @field globalToLocal    Turns a point on the screen into the port's coordinates.
 *  @field mouse            Follows the mouse while it's down.
 *  @field cursor           Sets the cursor.
 *  @field menu             Pops up a menu.
 *  @field putScrap         Puts a model on the clipboard.
 *  @field getScrap         Gives the clipboard's model.
 *  @field handle           Makes a handle.
 *  @field drag             Drags a model.
 *  @field grow             Resizes the window.
 *  @field refCon           Passed to each method.
 */
typedef struct TQ3HostViewerMethods {
    TQ3HostViewerEventMethod _Nullable              event;
    TQ3HostViewerLocalMethod _Nullable              globalToLocal;
    TQ3HostViewerMouseMethod _Nullable              mouse;
    TQ3HostViewerCursorMethod _Nullable             cursor;
    TQ3HostViewerMenuMethod _Nullable               menu;
    TQ3HostViewerPutScrapMethod _Nullable           putScrap;
    TQ3HostViewerGetScrapMethod _Nullable           getScrap;
    TQ3HostViewerHandleMethod _Nullable             handle;
    TQ3HostViewerDragMethod _Nullable               drag;
    TQ3HostViewerGrowMethod _Nullable               grow;
    void                                            * _Nullable refCon;
} TQ3HostViewerMethods;





//=============================================================================
//      Function prototypes
//-----------------------------------------------------------------------------
/*!
 *  @function
 *      Q3Host_SetPortMethods
 *  @discussion
 *      Registers the methods Macintosh draw contexts find their ports' pixels with, in place of any registered
 *      before, or with NULL, removes them. Until methods are registered, a view drawing into a Macintosh draw
 *      context fails to start rendering, posting kQ3ErrorBadDrawContext.
 *
 *  @param methods          The methods, which are copied, or NULL.
 *  @result                 Success or failure of the operation.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Host_SetPortMethods (
    const TQ3HostPortMethods      * _Nullable methods
);


/*!
 *  @function
 *      Q3Host_SetViewerMethods
 *  @discussion
 *      Registers the methods viewers use the Toolbox with, in place of any registered before, or with NULL, removes
 *      them.
 *
 *  @param methods          The methods, which are copied, or NULL.
 *  @result                 Success or failure of the operation.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Host_SetViewerMethods (
    const TQ3HostViewerMethods    * _Nullable methods
);





//=============================================================================
//      C++ postamble
//-----------------------------------------------------------------------------
#ifdef __cplusplus
}
#endif

#endif

