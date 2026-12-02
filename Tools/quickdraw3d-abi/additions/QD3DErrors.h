//=============================================================================
//      Macintosh errors
//-----------------------------------------------------------------------------
// QuickDraw 3D's classic Macintosh errors, which Quesa dropped, as Apple's
// QuickDraw 3D documentation declares them.

/*!
 *  @function   Q3MacintoshError_Get
 *  @discussion The latest Mac OS error posted, and the first since the last
 *              call in firstMacErr if it isn't NULL; both are cleared.
 */
Q3_EXTERN_API_C ( OSErr )
Q3MacintoshError_Get (
    OSErr                         * _Nullable firstMacErr
);

/*!
 *  @function   Q3XMacintoshError_Post
 *  @discussion Posts a Mac OS error, as kQ3ErrorMacintoshError.
 */
Q3_EXTERN_API_C ( void )
Q3XMacintoshError_Post (
    OSErr                         macOSErr
);
