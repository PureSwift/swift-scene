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




//=============================================================================
//      Draw regions
//-----------------------------------------------------------------------------
// The parts of a draw context's window a plug-in renderer draws into, which Quesa
// dropped, as Apple's "QuickDraw 3D Renderers" documentation declares them. Away
// from the Mac OS a draw context has one region: its whole pane.

/*!
 *  @typedef
 *      TQ3XDrawRegion
 *  @discussion
 *      A rectangle of pixels a renderer draws a draw context's image into.
 */
typedef struct TQ3XDrawRegionPrivate            *TQ3XDrawRegion;


/*!
 *  @enum
 *      TQ3XDrawRegionServicesMasks
 *  @discussion
 *      What starting a draw region does for the renderer.
 *
 *  @constant kQ3XDrawRegionServicesNoneFlag                  Nothing.
 *  @constant kQ3XDrawRegionServicesClearFlag                 Clears the region to the draw context's colour.
 *  @constant kQ3XDrawRegionServicesDontLockDDSurfaceFlag     Leaves a DirectDraw surface unlocked.
 */
typedef enum TQ3XDrawRegionServicesMasks {
    kQ3XDrawRegionServicesNoneFlag              = 0,
    kQ3XDrawRegionServicesClearFlag             = 1 << 0,
    kQ3XDrawRegionServicesDontLockDDSurfaceFlag = 1 << 1
} TQ3XDrawRegionServicesMasks;

typedef TQ3Uns32                                TQ3XDrawRegionServices;


/*!
 *  @enum
 *      TQ3XDevicePixelType
 *  @discussion
 *      How a draw region's pixels are laid out.
 */
typedef enum TQ3XDevicePixelType {
    kQ3XDevicePixelTypeInvalid                  = 0,
    kQ3XDevicePixelTypeRGB32                    = 1,
    kQ3XDevicePixelTypeARGB32                   = 2,
    kQ3XDevicePixelTypeRGB24                    = 3,
    kQ3XDevicePixelTypeRGB16                    = 4,
    kQ3XDevicePixelTypeARGB16                   = 5,
    kQ3XDevicePixelTypeRGB16_565                = 6,
    kQ3XDevicePixelTypeIndexed8                 = 7,
    kQ3XDevicePixelTypeIndexed4                 = 8,
    kQ3XDevicePixelTypeIndexed2                 = 9,
    kQ3XDevicePixelTypeIndexed1                 = 10
} TQ3XDevicePixelType;


/*!
 *  @enum
 *      TQ3XClipMaskState
 *  @discussion
 *      How much of a draw region shows.
 */
typedef enum TQ3XClipMaskState {
    kQ3XClipMaskFullyExposed                    = 0,
    kQ3XClipMaskPartiallyExposed                = 1,
    kQ3XClipMaskNotExposed                      = 2
} TQ3XClipMaskState;


/*!
 *  @struct
 *      TQ3XColorDescriptor
 *  @discussion
 *      Where each colour component is in a pixel: its lowest bit, and its bits before they're shifted there.
 */
typedef struct TQ3XColorDescriptor {
    TQ3Uns32                                    redShift;
    TQ3Uns32                                    redMask;
    TQ3Uns32                                    greenShift;
    TQ3Uns32                                    greenMask;
    TQ3Uns32                                    blueShift;
    TQ3Uns32                                    blueMask;
    TQ3Uns32                                    alphaShift;
    TQ3Uns32                                    alphaMask;
} TQ3XColorDescriptor;


/*!
 *  @struct
 *      TQ3XDrawRegionDescriptor
 *  @discussion
 *      The pixels of a draw region.
 *
 *  @field width            Its width in pixels.
 *  @field height           Its height in pixels.
 *  @field rowBytes         The bytes from one row to the next.
 *  @field pixelSize        The bytes in a pixel.
 *  @field pixelType        How a pixel is laid out.
 *  @field colorDescriptor  Where its colour components are.
 *  @field bitOrder         The order of bits in a byte.
 *  @field byteOrder        The order of bytes in a pixel.
 *  @field clipMask         A bitmap with a 1 for each pixel that shows, or NULL when all do.
 */
typedef struct TQ3XDrawRegionDescriptor {
    TQ3Uns32                                    width;
    TQ3Uns32                                    height;
    TQ3Uns32                                    rowBytes;
    TQ3Uns32                                    pixelSize;
    TQ3XDevicePixelType                         pixelType;
    TQ3XColorDescriptor                         colorDescriptor;
    TQ3Endian                                   bitOrder;
    TQ3Endian                                   byteOrder;
    TQ3Bitmap                                   * _Nullable clipMask;
} TQ3XDrawRegionDescriptor;


/*!
 *  @typedef
 *      TQ3XDrawRegionRendererPrivateDeleteMethod
 *  @discussion
 *      Frees the data a renderer keeps with a draw region.
 *
 *  @param rendererPrivate  The renderer's data.
 */
typedef Q3_CALLBACK_API_C(void, TQ3XDrawRegionRendererPrivateDeleteMethod)(
                            void * _Nullable rendererPrivate);


/*!
 *  @function   Q3XDrawContext_GetDrawRegion
 *  @discussion A draw context's first draw region.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3XDrawContext_GetDrawRegion (
    TQ3DrawContextObject _Nonnull drawContext,
    TQ3XDrawRegion _Nullable      * _Nonnull drawRegion
);

/*!
 *  @function   Q3XDrawRegion_GetNextRegion
 *  @discussion The draw region after this one, or NULL.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3XDrawRegion_GetNextRegion (
    TQ3XDrawRegion _Nonnull       drawRegion,
    TQ3XDrawRegion _Nullable      * _Nonnull nextDrawRegion
);

/*!
 *  @function   Q3XDrawRegion_IsActive
 *  @discussion Whether any of the region shows, so a renderer draws to it.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3XDrawRegion_IsActive (
    TQ3XDrawRegion _Nonnull       drawRegion,
    TQ3Boolean                    * _Nonnull isActive
);

/*!
 *  @function   Q3XDrawRegion_Start
 *  @discussion Starts drawing to a region through another library, such as a
 *              window's.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3XDrawRegion_Start (
    TQ3XDrawRegion _Nonnull       drawRegion,
    TQ3XDrawRegionServices        services,
    TQ3XDrawRegionDescriptor      * _Nullable * _Nonnull descriptor
);

/*!
 *  @function   Q3XDrawRegion_StartAccessToImageBuffer
 *  @discussion Starts drawing to a region's pixels, whose first is at image.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3XDrawRegion_StartAccessToImageBuffer (
    TQ3XDrawRegion _Nonnull       drawRegion,
    TQ3XDrawRegionServices        services,
    TQ3XDrawRegionDescriptor      * _Nullable * _Nonnull descriptor,
    void                          * _Nullable * _Nonnull image
);

/*!
 *  @function   Q3XDrawRegion_End
 *  @discussion Ends drawing to a region.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3XDrawRegion_End (
    TQ3XDrawRegion _Nonnull       drawRegion
);

/*!
 *  @function   Q3XDrawRegion_GetDeviceScaleX
 *  @discussion The width, in pixels, of the device's part the region covers.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3XDrawRegion_GetDeviceScaleX (
    TQ3XDrawRegion _Nonnull       drawRegion,
    float                         * _Nonnull deviceScaleX
);

/*!
 *  @function   Q3XDrawRegion_GetDeviceScaleY
 *  @discussion The height, in pixels, of the device's part the region covers.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3XDrawRegion_GetDeviceScaleY (
    TQ3XDrawRegion _Nonnull       drawRegion,
    float                         * _Nonnull deviceScaleY
);

/*!
 *  @function   Q3XDrawRegion_GetDeviceOffsetX
 *  @discussion Where the region starts across its pixels.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3XDrawRegion_GetDeviceOffsetX (
    TQ3XDrawRegion _Nonnull       drawRegion,
    float                         * _Nonnull deviceOffsetX
);

/*!
 *  @function   Q3XDrawRegion_GetDeviceOffsetY
 *  @discussion Where the region starts down its pixels.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3XDrawRegion_GetDeviceOffsetY (
    TQ3XDrawRegion _Nonnull       drawRegion,
    float                         * _Nonnull deviceOffsetY
);

/*!
 *  @function   Q3XDrawRegion_GetWindowScaleX
 *  @discussion The width, in pixels, of the whole image.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3XDrawRegion_GetWindowScaleX (
    TQ3XDrawRegion _Nonnull       drawRegion,
    float                         * _Nonnull windowScaleX
);

/*!
 *  @function   Q3XDrawRegion_GetWindowScaleY
 *  @discussion The height, in pixels, of the whole image.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3XDrawRegion_GetWindowScaleY (
    TQ3XDrawRegion _Nonnull       drawRegion,
    float                         * _Nonnull windowScaleY
);

/*!
 *  @function   Q3XDrawRegion_GetWindowOffsetX
 *  @discussion Where the region starts across the window.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3XDrawRegion_GetWindowOffsetX (
    TQ3XDrawRegion _Nonnull       drawRegion,
    float                         * _Nonnull windowOffsetX
);

/*!
 *  @function   Q3XDrawRegion_GetWindowOffsetY
 *  @discussion Where the region starts down the window.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3XDrawRegion_GetWindowOffsetY (
    TQ3XDrawRegion _Nonnull       drawRegion,
    float                         * _Nonnull windowOffsetY
);

/*!
 *  @function   Q3XDrawRegion_GetDeviceTransform
 *  @discussion The matrix from the view's frustum to the region's pixels,
 *              which the region keeps.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3XDrawRegion_GetDeviceTransform (
    TQ3XDrawRegion _Nonnull       drawRegion,
    TQ3Matrix4x4                  * _Nullable * _Nonnull deviceTransform
);

/*!
 *  @function   Q3XDrawRegion_GetClipFlags
 *  @discussion How much of the region shows.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3XDrawRegion_GetClipFlags (
    TQ3XDrawRegion _Nonnull       drawRegion,
    TQ3XClipMaskState             * _Nonnull clipMaskState
);

/*!
 *  @function   Q3XDrawRegion_GetClipMask
 *  @discussion The bitmap of the pixels that show, which the region keeps, or
 *              NULL when all do.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3XDrawRegion_GetClipMask (
    TQ3XDrawRegion _Nonnull       drawRegion,
    TQ3Bitmap                     * _Nullable * _Nonnull clipMask
);

/*!
 *  @function   Q3XDrawRegion_GetClipRegion
 *  @discussion The QuickDraw region that shows. Away from the Mac OS it
 *              fails.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3XDrawRegion_GetClipRegion (
    TQ3XDrawRegion _Nonnull       drawRegion,
    RgnHandle _Nullable           * _Nonnull clipRegion
);

/*!
 *  @function   Q3XDrawRegion_GetGDHandle
 *  @discussion The graphics device the region is on. Away from the Mac OS it
 *              fails.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3XDrawRegion_GetGDHandle (
    TQ3XDrawRegion _Nonnull       drawRegion,
    GDHandle _Nullable            * _Nonnull gdHandle
);

/*!
 *  @function   Q3XDrawRegion_SetRendererPrivate
 *  @discussion Keeps a renderer's data with the region, freed by the method
 *              with the region or when it's replaced.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3XDrawRegion_SetRendererPrivate (
    TQ3XDrawRegion _Nonnull       drawRegion,
    const void                    * _Nullable rendererPrivate,
    TQ3XDrawRegionRendererPrivateDeleteMethod _Nullable deleteMethod
);

/*!
 *  @function   Q3XDrawRegion_GetRendererPrivate
 *  @discussion The data the renderer keeps with the region, or NULL.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3XDrawRegion_GetRendererPrivate (
    TQ3XDrawRegion _Nonnull       drawRegion,
    void                          * _Nullable * _Nonnull rendererPrivate
);

/*!
 *  @function   Q3XDrawRegion_SetUseDefaultRendererFlag
 *  @discussion Sets the region's flag to draw with the default renderer.
 *              Apple exports this and doesn't document it; its type is
 *              assumed.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3XDrawRegion_SetUseDefaultRendererFlag (
    TQ3XDrawRegion _Nonnull       drawRegion,
    TQ3Boolean                    flag
);

/*!
 *  @function   Q3XDrawRegion_GetUseDefaultRendererFlag
 *  @discussion The region's flag to draw with the default renderer.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3XDrawRegion_GetUseDefaultRendererFlag (
    TQ3XDrawRegion _Nonnull       drawRegion,
    TQ3Boolean                    * _Nonnull flag
);
