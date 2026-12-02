//=============================================================================
//      Platform
//-----------------------------------------------------------------------------
// QuickDraw 3D's API on any host: these headers need no platform's own. The
// library builds with Q3_EXPORT_SYMBOLS, which exports its functions.
#ifdef Q3_EXPORT_SYMBOLS
    #if defined(__GNUC__) || defined(__clang__)
        #define Q3_EXTERN_API_C(_type)          __attribute__((visibility("default"))) _type
    #endif
#endif
