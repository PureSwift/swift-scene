//=============================================================================
//      Macintosh draw context
//-----------------------------------------------------------------------------
// QuickDraw 3D's classic Macintosh draw context, which Quesa dropped, as
// Apple's QuickDraw 3D documentation declares it.

/*!
 *  @enum
 *      TQ3MacDrawContext2DLibrary
 *  @discussion
 *      The 2D library a Macintosh draw context draws its image with.
 *
 *  @constant kQ3Mac2DLibraryNone           None: the renderer draws to the window itself.
 *  @constant kQ3Mac2DLibraryQuickDraw      QuickDraw, into the window or graphics port.
 *  @constant kQ3Mac2DLibraryQuickDrawGX    QuickDraw GX, into the view port.
 */
typedef enum TQ3MacDrawContext2DLibrary {
    kQ3Mac2DLibraryNone                         = 0,
    kQ3Mac2DLibraryQuickDraw                    = 1,
    kQ3Mac2DLibraryQuickDrawGX                  = 2
} TQ3MacDrawContext2DLibrary;


/*!
 *  @struct
 *      TQ3MacDrawContextData
 *  @discussion
 *      A Macintosh draw context's data.
 *
 *  @field drawContextData  The data every draw context has.
 *  @field window           The window drawn in.
 *  @field library          The 2D library drawn with.
 *  @field viewPort         The QuickDraw GX view port, for kQ3Mac2DLibraryQuickDrawGX.
 *  @field grafPort         The graphics port, for an offscreen graphics world.
 */
typedef struct TQ3MacDrawContextData {
    TQ3DrawContextData                          drawContextData;
    CWindowPtr                                  window;
    TQ3MacDrawContext2DLibrary                  library;
    gxViewPort                                  viewPort;
    CGrafPtr                                    grafPort;
} TQ3MacDrawContextData;


/*!
 *  @function   Q3MacDrawContext_New
 *  @discussion A new Macintosh draw context.
 */
Q3_EXTERN_API_C ( TQ3DrawContextObject _Nullable )
Q3MacDrawContext_New (
    const TQ3MacDrawContextData   * _Nonnull drawContextData
);

/*!
 *  @function   Q3MacDrawContext_SetWindow
 *  @discussion Sets the window a Macintosh draw context draws in.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3MacDrawContext_SetWindow (
    TQ3DrawContextObject _Nonnull drawContext,
    CWindowPtr                    window
);

/*!
 *  @function   Q3MacDrawContext_GetWindow
 *  @discussion The window a Macintosh draw context draws in.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3MacDrawContext_GetWindow (
    TQ3DrawContextObject _Nonnull drawContext,
    CWindowPtr                    * _Nonnull window
);

/*!
 *  @function   Q3MacDrawContext_SetGXViewPort
 *  @discussion Sets a Macintosh draw context's QuickDraw GX view port.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3MacDrawContext_SetGXViewPort (
    TQ3DrawContextObject _Nonnull drawContext,
    gxViewPort                    viewPort
);

/*!
 *  @function   Q3MacDrawContext_GetGXViewPort
 *  @discussion A Macintosh draw context's QuickDraw GX view port.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3MacDrawContext_GetGXViewPort (
    TQ3DrawContextObject _Nonnull drawContext,
    gxViewPort                    * _Nonnull viewPort
);

/*!
 *  @function   Q3MacDrawContext_SetGrafPort
 *  @discussion Sets a Macintosh draw context's graphics port.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3MacDrawContext_SetGrafPort (
    TQ3DrawContextObject _Nonnull drawContext,
    CGrafPtr                      grafPort
);

/*!
 *  @function   Q3MacDrawContext_GetGrafPort
 *  @discussion A Macintosh draw context's graphics port.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3MacDrawContext_GetGrafPort (
    TQ3DrawContextObject _Nonnull drawContext,
    CGrafPtr                      * _Nonnull grafPort
);

/*!
 *  @function   Q3MacDrawContext_Set2DLibrary
 *  @discussion Sets the 2D library a Macintosh draw context draws with.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3MacDrawContext_Set2DLibrary (
    TQ3DrawContextObject _Nonnull drawContext,
    TQ3MacDrawContext2DLibrary    library
);

/*!
 *  @function   Q3MacDrawContext_Get2DLibrary
 *  @discussion The 2D library a Macintosh draw context draws with.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3MacDrawContext_Get2DLibrary (
    TQ3DrawContextObject _Nonnull drawContext,
    TQ3MacDrawContext2DLibrary    * _Nonnull library
);
