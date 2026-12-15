//=============================================================================
//      Macintosh storage
//-----------------------------------------------------------------------------
// QuickDraw 3D's classic Macintosh storage, which Quesa dropped, as Apple's
// QuickDraw 3D documentation declares it. Its sizes are TQ3Uns32, as the rest
// of the API's are, where the documentation's are 32-bit unsigned longs.

/*!
 *  @function   Q3HandleStorage_New
 *  @discussion A new memory storage over a Memory Manager handle, of which
 *              validSize bytes hold data.
 */
Q3_EXTERN_API_C ( TQ3StorageObject _Nullable )
Q3HandleStorage_New (
    Handle _Nullable              handle,
    TQ3Uns32                      validSize
);

/*!
 *  @function   Q3HandleStorage_Set
 *  @discussion Sets a handle storage's handle and the size of its data.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3HandleStorage_Set (
    TQ3StorageObject _Nonnull     storage,
    Handle _Nullable              handle,
    TQ3Uns32                      validSize
);

/*!
 *  @function   Q3HandleStorage_Get
 *  @discussion A handle storage's handle and the size of its data.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3HandleStorage_Get (
    TQ3StorageObject _Nonnull     storage,
    Handle _Nullable              * _Nonnull handle,
    TQ3Uns32                      * _Nonnull validSize
);

/*!
 *  @function   Q3MacintoshStorage_New
 *  @discussion A new storage over a file the File Manager has open.
 */
Q3_EXTERN_API_C ( TQ3StorageObject _Nullable )
Q3MacintoshStorage_New (
    int16_t                       fsRefNum
);

/*!
 *  @function   Q3MacintoshStorage_Set
 *  @discussion Sets a Macintosh storage's open file.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3MacintoshStorage_Set (
    TQ3StorageObject _Nonnull     storage,
    int16_t                       fsRefNum
);

/*!
 *  @function   Q3MacintoshStorage_Get
 *  @discussion A Macintosh storage's open file.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3MacintoshStorage_Get (
    TQ3StorageObject _Nonnull     storage,
    int16_t                       * _Nonnull fsRefNum
);

/*!
 *  @function   Q3MacintoshStorage_GetType
 *  @discussion A Macintosh storage's subclass: kQ3MacintoshStorageTypeFSSpec,
 *              or kQ3ObjectTypeInvalid.
 */
Q3_EXTERN_API_C ( TQ3ObjectType )
Q3MacintoshStorage_GetType (
    TQ3StorageObject _Nonnull     storage
);

/*!
 *  @function   Q3FSSpecStorage_New
 *  @discussion A new storage over the file a file system specification names,
 *              which it opens and closes itself.
 */
Q3_EXTERN_API_C ( TQ3StorageObject _Nullable )
Q3FSSpecStorage_New (
    const FSSpec                  * _Nonnull fs
);

/*!
 *  @function   Q3FSSpecStorage_Set
 *  @discussion Sets the file an FSSpec storage names.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3FSSpecStorage_Set (
    TQ3StorageObject _Nonnull     storage,
    const FSSpec                  * _Nonnull fs
);

/*!
 *  @function   Q3FSSpecStorage_Get
 *  @discussion The file an FSSpec storage names.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3FSSpecStorage_Get (
    TQ3StorageObject _Nonnull     storage,
    FSSpec                        * _Nonnull fs
);




//=============================================================================
//      Unix storage
//-----------------------------------------------------------------------------
// QuickDraw 3D's storage over a standard I/O stream and over a file a path names,
// which Quesa dropped, as Apple's QuickDraw 3D documentation declares it.
#include <stdio.h>

/*!
 *  @function   Q3UnixStorage_New
 *  @discussion A new storage over a stream the program has open, and closes.
 */
Q3_EXTERN_API_C ( TQ3StorageObject _Nullable )
Q3UnixStorage_New (
    FILE                          * _Nonnull storage
);

/*!
 *  @function   Q3UnixStorage_Set
 *  @discussion Sets a Unix storage's stream.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3UnixStorage_Set (
    TQ3StorageObject _Nonnull     storage,
    FILE                          * _Nonnull stdFile
);

/*!
 *  @function   Q3UnixStorage_Get
 *  @discussion A Unix storage's stream.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3UnixStorage_Get (
    TQ3StorageObject _Nonnull     storage,
    FILE                          * _Nullable * _Nonnull stdFile
);

/*!
 *  @function   Q3UnixStorage_GetType
 *  @discussion A Unix storage's subclass: kQ3UnixStorageTypePath, or
 *              kQ3ObjectTypeInvalid.
 */
Q3_EXTERN_API_C ( TQ3ObjectType )
Q3UnixStorage_GetType (
    TQ3StorageObject _Nonnull     storage
);

/*!
 *  @function   Q3UnixPathStorage_New
 *  @discussion A new storage over the file a path names, which it opens and
 *              closes itself.
 */
Q3_EXTERN_API_C ( TQ3StorageObject _Nullable )
Q3UnixPathStorage_New (
    const char                    * _Nonnull pathName
);

/*!
 *  @function   Q3UnixPathStorage_Set
 *  @discussion Sets the path of a path storage that isn't open.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3UnixPathStorage_Set (
    TQ3StorageObject _Nonnull     storage,
    const char                    * _Nonnull pathName
);

/*!
 *  @function   Q3UnixPathStorage_Get
 *  @discussion A path storage's path, written to a buffer of
 *              kQ3StringMaximumLength bytes.
 */
Q3_EXTERN_API_C ( TQ3Status )
Q3UnixPathStorage_Get (
    TQ3StorageObject _Nonnull     storage,
    char                          * _Nonnull pathName
);
