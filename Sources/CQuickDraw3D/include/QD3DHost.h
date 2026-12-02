/*! @header QD3DHost.h
        How a program's own Macintosh Toolbox shows libQuickDraw3D the pixels of its windows and ports.

        Not part of QuickDraw 3D. On a Macintosh, a Macintosh draw context drew into its window or graphics port
        through the system's QuickDraw. A program rebuilt for another system links a Toolbox of its own, whose
        windows and ports libQuickDraw3D can't see into, so that Toolbox registers these methods once, before any
        frame is drawn, and each Macintosh draw context draws into the pixels they give, as a pixmap draw context
        draws into its pixmap.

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





//=============================================================================
//      C++ postamble
//-----------------------------------------------------------------------------
#ifdef __cplusplus
}
#endif

#endif

