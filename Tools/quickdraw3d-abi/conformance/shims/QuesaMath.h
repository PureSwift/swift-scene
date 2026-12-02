#include "QD3DMath.h"

// What Quesa's math test needs that QuickDraw 3D 1.6 didn't have: the functions Quesa added, which the test looks up
// as a CFM program does, printing "*** Unresolved Symbol ***" for one at kUnresolvedCFragSymbolAddress. Declared
// weak, they are NULL here as they were in 1.6.
#define kUnresolvedCFragSymbolAddress 0
#ifdef __APPLE__
#define Q3_WEAK __attribute__((weak_import))
#else
#define Q3_WEAK __attribute__((weak))
#endif

#ifdef __cplusplus
extern "C" {
#endif

TQ3Matrix3x3 * _Nonnull Q3Matrix3x3_SetRotate(TQ3Matrix3x3 * _Nonnull matrix3x3, float angle) Q3_WEAK;
float Q3Point2D_CrossProductTri(const TQ3Point2D * _Nonnull p1, const TQ3Point2D * _Nonnull p2, const TQ3Point2D * _Nonnull p3) Q3_WEAK;
TQ3Status Q3Point2D_To2DTransformArray(const TQ3Point2D * _Nonnull inPoints2D, const TQ3Matrix3x3 * _Nonnull matrix3x3, TQ3Point2D * _Nonnull outPoints2D, TQ3Uns32 numPoints, TQ3Uns32 inStructSize, TQ3Uns32 outStructSize) Q3_WEAK;
TQ3Vector3D * _Nullable Q3Quaternion_GetAxisAndAngle(const TQ3Quaternion * _Nonnull quaternion, TQ3Vector3D * _Nullable outAxis, float * _Nullable outAngle) Q3_WEAK;
TQ3Status Q3RationalPoint3D_To3DTransformArray(const TQ3RationalPoint3D * _Nonnull inRationalPoints3D, const TQ3Matrix3x3 * _Nonnull matrix3x3, TQ3RationalPoint3D * _Nonnull outRationalPoints3D, TQ3Uns32 numPoints, TQ3Uns32 inStructSize, TQ3Uns32 outStructSize) Q3_WEAK;
TQ3Vector2D * _Nonnull Q3RationalPoint3D_ToVector2D(const TQ3RationalPoint3D * _Nonnull rationalPoint3D, TQ3Vector2D * _Nonnull result) Q3_WEAK;
TQ3RationalPoint3D * _Nonnull Q3RationalPoint3D_Transform(const TQ3RationalPoint3D * _Nonnull rationalPoint3D, const TQ3Matrix3x3 * _Nonnull matri3x3, TQ3RationalPoint3D * _Nonnull result) Q3_WEAK;
TQ3Vector3D * _Nonnull Q3RationalPoint4D_ToVector3D(const TQ3RationalPoint4D * _Nonnull rationalPoint4D, TQ3Vector3D * _Nonnull result) Q3_WEAK;
float Q3Vector2D_LengthSquared(const TQ3Vector2D * _Nonnull vector2D) Q3_WEAK;
TQ3Status Q3Vector2D_To2DTransformArray(const TQ3Vector2D * _Nonnull inVectors2D, const TQ3Matrix3x3 * _Nonnull matrix3x3, TQ3Vector2D * _Nonnull outVectors2D, TQ3Uns32 numVectors, TQ3Uns32 inStructSize, TQ3Uns32 outStructSize) Q3_WEAK;
TQ3RationalPoint3D * _Nonnull Q3Vector2D_ToRationalPoint3D(const TQ3Vector2D * _Nonnull vector2D, TQ3RationalPoint3D * _Nonnull result) Q3_WEAK;
float Q3Vector3D_LengthSquared(const TQ3Vector3D * _Nonnull vector3D) Q3_WEAK;
TQ3Status Q3Vector3D_To3DTransformArray(const TQ3Vector3D * _Nonnull inVectors3D, const TQ3Matrix4x4 * _Nonnull matrix4x4, TQ3Vector3D * _Nonnull outVectors3D, TQ3Uns32 numVectors, TQ3Uns32 inStructSize, TQ3Uns32 outStructSize) Q3_WEAK;
TQ3RationalPoint4D * _Nonnull Q3Vector3D_ToRationalPoint4D(const TQ3Vector3D * _Nonnull vector3D, TQ3RationalPoint4D * _Nonnull result) Q3_WEAK;

#ifdef __cplusplus
}
#endif
