//=============================================================================
//      Macintosh types
//-----------------------------------------------------------------------------
// The Mac OS types QuickDraw 3D's Macintosh draw context, storage, errors and
// renderer dialogs take, as the Mac OS headers declare them. They're left to
// those headers when they come first, or when the includer defines
// QD3D_HAS_MAC_TYPES because it declares them itself. Apple's SDKs still ship
// MacTypes.h, whose OSErr, Ptr, Handle and Str63 are these.
#if !defined(QD3D_HAS_MAC_TYPES)
    #if defined(__APPLE__) && !defined(__MACTYPES__)
        #include <MacTypes.h>
    #endif

    #if !defined(__MACTYPES__)
        typedef int16_t                         OSErr;
        typedef char                            * Ptr;
        typedef Ptr                             * Handle;
        typedef unsigned char                   Str63[64];
    #endif

    #if !defined(__QUICKDRAW__)
        typedef struct OpaqueGrafPtr            * _Nullable CGrafPtr;
        typedef struct OpaqueWindowPtr          * _Nullable CWindowPtr;
    #endif

    #if !defined(__GXTYPES__)
        typedef struct gxPrivateViewPortRecord  * _Nullable gxViewPort;
    #endif

    // Tagged apart from Files.h's, whose 64-bit FSSpec is opaque, so a module
    // map can carry both.
    #if !defined(__FILES__)
        typedef struct QD3DFSSpec {
            int16_t                             vRefNum;
            int32_t                             parID;
            Str63                               name;
        } FSSpec;
    #endif

    #if !defined(__EVENTS__)
        typedef struct EventRecord              EventRecord;
    #endif
#endif
