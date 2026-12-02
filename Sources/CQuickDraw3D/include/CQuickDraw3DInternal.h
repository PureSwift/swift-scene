// The library's own declarations, which it doesn't export.
#ifndef CQUICKDRAW3D_INTERNAL_H
#define CQUICKDRAW3D_INTERNAL_H

#include "QD3D.h"

#ifdef __cplusplus
extern "C" {
#endif

/// Posts kQ3ErrorUnimplemented for a function the library doesn't implement yet, which every stub calls.
void cquickdraw3d_unimplemented(const char *name);

#ifdef __cplusplus
}
#endif

#endif
