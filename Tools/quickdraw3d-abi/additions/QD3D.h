//=============================================================================
//      Macintosh types
//-----------------------------------------------------------------------------
// The Mac OS types QuickDraw 3D's Macintosh draw context, storage, errors and
// renderer dialogs take, as the Mac OS headers declare them. They're left to
// those headers when they come first, or when the includer defines
// QD3D_HAS_MAC_TYPES because it declares them itself. Apple's SDKs still ship
// MacTypes.h, whose OSErr, Ptr, Handle and Str63 are these. On classic Mac OS
// (MPW, CodeWarrior, Retro68, which define macintosh) they're the Toolbox's.
#if !defined(QD3D_HAS_MAC_TYPES) && defined(macintosh)
    #include <Quickdraw.h>
    #include <Files.h>
    #include <Events.h>

    #if !defined(__GXTYPES__)
        typedef struct gxPrivateViewPortRecord  * _Nullable gxViewPort;
    #endif

    #if !defined(__IMAGECOMPRESSION__)
        typedef unsigned long                   CodecQ;
        typedef OSType                          CodecType;
        typedef struct ComponentRecord          * CodecComponent;
    #endif
#elif !defined(QD3D_HAS_MAC_TYPES)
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
        typedef struct OpaqueRgnHandle          * RgnHandle;
        typedef struct GDevice                  * _Nullable * GDHandle;
        typedef struct PixMap                   * _Nullable * PixMapHandle;
    #endif

    #if !defined(__IMAGECOMPRESSION__)
        typedef uint32_t                        CodecQ;
        typedef uint32_t                        CodecType;
        typedef struct ComponentRecord          * CodecComponent;
    #endif

    #if !defined(__GXTYPES__)
        typedef struct gxPrivateViewPortRecord  * _Nullable gxViewPort;
    #endif

    // Tagged apart from Files.h's, whose 64-bit FSSpec is opaque, so a module
    // map can carry both. Laid out as the Mac's, 68K-aligned: parID at 2, the
    // name at 6, 70 bytes.
    #if !defined(__FILES__)
        #pragma pack(push, 2)
        typedef struct QD3DFSSpec {
            int16_t                             vRefNum;
            int32_t                             parID;
            Str63                               name;
        } FSSpec;
        #pragma pack(pop)
    #endif

    #if !defined(__EVENTS__)
        typedef struct EventRecord              EventRecord;
    #endif
#endif

// A QuickTime atom container, which the wire custom element holds: a handle to
// its atoms.
#if !defined(__MOVIES__)
    typedef Handle                              QTAtomContainer;
#endif




//=============================================================================
//      QuickDraw 3D 1.5's names
//-----------------------------------------------------------------------------
// What QuickDraw 3D 1.5 called the class registration types, which 1.6 gave an
// X and kept in its library for programs built with 1.5.
typedef TQ3XObjectClass                         TQ3ObjectClass;
typedef TQ3XMethodType                          TQ3MethodType;
typedef TQ3XFunctionPointer                     TQ3FunctionPointer;
typedef TQ3XMetaHandler                         TQ3MetaHandler;
