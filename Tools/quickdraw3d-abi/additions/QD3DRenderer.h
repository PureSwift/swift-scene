//=============================================================================
//      Macintosh dialog anchor
//-----------------------------------------------------------------------------
// The Mac OS form of the dialog anchor, as Apple's QuickDraw 3D documentation
// declares it, which Quesa dropped. The documentation doesn't spell out the
// event handler; it takes an event while the dialog is up, as Mac OS's modal
// dialog filters do, and says whether it handled it.

/*!
 *  @typedef
 *      TQ3MacOSDialogEventHandler
 *  @discussion
 *      Handles an event for the client while a renderer's modal dialog is up.
 *
 *  @param event            The event.
 *  @result                 Whether the client handled it.
 */
typedef Q3_CALLBACK_API_C(TQ3Boolean, TQ3MacOSDialogEventHandler)(
                            const EventRecord * _Nonnull event);


/*!
 *  @struct
 *      TQ3DialogAnchor
 *  @discussion
 *      What a renderer's modal configure dialog needs from its client.
 *
 *  @field clientEventHandler   Handles the client's events while the dialog is up.
 */
typedef struct TQ3DialogAnchor {
    TQ3MacOSDialogEventHandler _Nullable        clientEventHandler;
} TQ3DialogAnchor;




//=============================================================================
//      Apple's names
//-----------------------------------------------------------------------------
// Apple's documentation names these two constants, which Quesa renamed: the
// last CSG equation, and RAVE vendor 3.
#define kQ3CSGEquationnAaBorCanD                kQ3CSGEquationnAaBorCanB
#define kQAVendor_Mentor                        kQAVendor_DesignMark




//=============================================================================
//      QuickDraw 3D 1.5's frame control
//-----------------------------------------------------------------------------
// QuickDraw 3D 1.5's calls to flush and finish a renderer's frames, which 1.6
// moved to the view as Q3View_Flush and Q3View_Sync.

/*!
 *  @function   Q3Renderer_Flush
 *  @discussion Starts the renderer drawing what it has queued, as
 *              Q3View_Flush does.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Renderer_Flush (
    TQ3RendererObject _Nonnull    renderer,
    TQ3ViewObject _Nonnull        view
);

/*!
 *  @function   Q3Renderer_Sync
 *  @discussion Waits until the renderer has finished drawing, as Q3View_Sync
 *              does.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3Renderer_Sync (
    TQ3RendererObject _Nonnull    renderer,
    TQ3ViewObject _Nonnull        view
);
