// SPDX-FileCopyrightText: 2026 Erin Catto
// SPDX-License-Identifier: MIT

// An extern wrapper, b3x_<name>, for each static inline function of Box3D's math_functions.h,
// collision.h, math_internal.h, ctz.h, aabb.h and (arm64) simd.h: wrapper.c compiles them with
// floating-point contraction off, as Box3D builds (-ffp-contract=off), where Swift's import of
// a static inline function would fuse multiply-adds.

#pragma once

#include "aabb.h"
#include "core.h"
#include "ctz.h"
#include "math_internal.h"
#include "simd.h"

// Swift imports Box3D's headers through the CBox3D module, so that module alone
// owns their types and enums; the C wrappers include them as text, with NDEBUG.
#ifdef __swift__
#include "../../CBox3D/shim.h"
#else
#include <box3d/box3d.h>
#endif

// math_functions.h
int b3x_MinInt( int a, int b );
int b3x_MaxInt( int a, int b );
int b3x_ClampInt( int a, int lower, int upper );
float b3x_AbsFloat( float a );
float b3x_MinFloat( float a, float b );
float b3x_MaxFloat( float a, float b );
float b3x_ClampFloat( float a, float lower, float upper );
float b3x_LerpFloat( float a, float b, float alpha );
float b3x_Atan2( float y, float x );
float b3x_Sin( float radians );
float b3x_Cos( float radians );
float b3x_UnwindAngle( float radians );
b3Vec3 b3x_Add( b3Vec3 a, b3Vec3 b );
b3Vec3 b3x_Sub( b3Vec3 a, b3Vec3 b );
b3Vec3 b3x_Mul( b3Vec3 a, b3Vec3 b );
b3Vec3 b3x_Neg( b3Vec3 a );
float b3x_Dot( b3Vec3 a, b3Vec3 b );
float b3x_Length( b3Vec3 v );
float b3x_LengthSquared( b3Vec3 a );
float b3x_Distance( b3Vec3 a, b3Vec3 b );
float b3x_DistanceSquared( b3Vec3 a, b3Vec3 b );
b3Vec3 b3x_Normalize( b3Vec3 a );
b3Vec3 b3x_GetLengthAndNormalize( float* length, b3Vec3 a );
b3Vec3 b3x_Perp( b3Vec3 a );
bool b3x_IsNormalized( b3Vec3 a );
b3Vec3 b3x_MulAdd( b3Vec3 a, float s, b3Vec3 b );
b3Vec3 b3x_MulSub( b3Vec3 a, float s, b3Vec3 b );
b3Vec3 b3x_MulSV( float s, b3Vec3 a );
b3Vec3 b3x_Cross( b3Vec3 a, b3Vec3 b );
b3Vec3 b3x_Lerp( b3Vec3 a, b3Vec3 b, float alpha );
b3Vec3 b3x_Blend2( float s, b3Vec3 a, float t, b3Vec3 b );
b3Vec3 b3x_Abs( b3Vec3 a );
b3Vec3 b3x_Sign( b3Vec3 a );
b3Vec3 b3x_Min( b3Vec3 a, b3Vec3 b );
b3Vec3 b3x_Max( b3Vec3 a, b3Vec3 b );
b3Vec3 b3x_Clamp( b3Vec3 a, b3Vec3 lower, b3Vec3 upper );
b3Vec3 b3x_SafeScale( b3Vec3 a );
bool b3x_IsNormalizedQuat( b3Quat q );
b3Vec3 b3x_RotateVector( b3Quat q, b3Vec3 v );
b3Vec3 b3x_InvRotateVector( b3Quat q, b3Vec3 v );
float b3x_DotQuat( b3Quat a, b3Quat b );
b3Quat b3x_MulQuat( b3Quat q1, b3Quat q2 );
b3Quat b3x_InvMulQuat( b3Quat q1, b3Quat q2 );
b3Quat b3x_Conjugate( b3Quat q );
b3Quat b3x_NegateQuat( b3Quat q );
b3Quat b3x_NormalizeQuat( b3Quat q );
b3Quat b3x_MakeQuatFromAxisAngle( b3Vec3 axis, float radians );
b3Vec3 b3x_GetAxisAngle( float* radians, b3Quat q );
float b3x_GetQuatAngle( b3Quat q );
float b3x_GetTwistAngle( b3Quat q );
float b3x_GetSwingAngle( b3Quat q );
b3Quat b3x_NLerp( b3Quat q1, b3Quat q2, float alpha );
b3Transform b3x_MulTransforms( b3Transform a, b3Transform b );
b3Transform b3x_InvMulTransforms( b3Transform a, b3Transform b );
b3Transform b3x_InvertTransform( b3Transform t );
b3Vec3 b3x_TransformPoint( b3Transform t, b3Vec3 v );
b3Vec3 b3x_InvTransformPoint( b3Transform t, b3Vec3 v );
b3Pos b3x_ToPos( b3Vec3 v );
b3Vec3 b3x_ToVec3( b3Pos p );
float b3x_RoundDownFloat( double x );
float b3x_RoundUpFloat( double x );
b3Vec3 b3x_SubPos( b3Pos a, b3Pos b );
b3Pos b3x_OffsetPos( b3Pos p, b3Vec3 d );
b3Pos b3x_LerpPosition( b3Pos a, b3Pos b, float t );
b3Pos b3x_TransformWorldPoint( b3WorldTransform t, b3Vec3 p );
b3Vec3 b3x_InvTransformWorldPoint( b3WorldTransform t, b3Pos p );
b3WorldTransform b3x_MulWorldTransforms( b3WorldTransform A, b3Transform B );
b3Transform b3x_InvMulWorldTransforms( b3WorldTransform A, b3WorldTransform B );
b3Transform b3x_ToRelativeTransform( b3WorldTransform t, b3Pos base );
b3WorldTransform b3x_MakeWorldTransform( b3Transform t );
b3AABB b3x_OffsetAABB( b3AABB localBox, b3Pos origin );
float b3x_Det( b3Matrix3 m );
b3Vec3 b3x_MulMV( b3Matrix3 m, b3Vec3 a );
b3Matrix3 b3x_NegateMat3( b3Matrix3 a );
b3Matrix3 b3x_AddMM( b3Matrix3 a, b3Matrix3 b );
b3Matrix3 b3x_SubMM( b3Matrix3 a, b3Matrix3 b );
b3Matrix3 b3x_MulSM( float s, b3Matrix3 a );
b3Matrix3 b3x_MulMM( b3Matrix3 a, b3Matrix3 b );
b3Matrix3 b3x_Transpose( b3Matrix3 m );
b3Matrix3 b3x_InvertMatrix( b3Matrix3 m );
b3Vec3 b3x_Solve3( b3Matrix3 m, b3Vec3 a );
b3Matrix3 b3x_InvertT( b3Matrix3 m );
b3Matrix3 b3x_AbsMatrix3( b3Matrix3 m );
b3Matrix3 b3x_MakeMatrixFromQuat( b3Quat q );
b3AABB b3x_MakeAABB( const b3Vec3* points, int count, float radius );
bool b3x_AABB_Contains( b3AABB a, b3AABB b );
float b3x_AABB_Area( b3AABB a );
b3Vec3 b3x_AABB_Center( b3AABB a );
b3Vec3 b3x_AABB_Extents( b3AABB a );
b3AABB b3x_AABB_Union( b3AABB a, b3AABB b );
b3AABB b3x_AABB_Inflate( b3AABB a, float extension );
bool b3x_AABB_Overlaps( b3AABB a, b3AABB b );
b3AABB b3x_AABB_Transform( b3Transform transform, b3AABB a );
b3Vec3 b3x_ClosestPointToAABB( b3Vec3 point, b3AABB a );
float b3x_SpringDamper( float hertz, float dampingRatio, float position, float velocity, float timeStep );
// collision.h
uint64_t b3x_DynamicTree_GetUserData( const b3DynamicTree* tree, int proxyId );
b3AABB b3x_DynamicTree_GetAABB( const b3DynamicTree* tree, int proxyId );
const b3HullVertex* b3x_GetHullVertices( const b3HullData* hull );
const b3Vec3* b3x_GetHullPoints( const b3HullData* hull );
const b3HullHalfEdge* b3x_GetHullEdges( const b3HullData* hull );
const b3Plane* b3x_GetHullPlanes( const b3HullData* hull );
const b3HullFace* b3x_GetHullFaces( const b3HullData* hull );
const float* b3x_GetHullSoaVertices( const b3HullData* hull );
const float* b3x_GetHullSoaNormals( const b3HullData* hull );
const float* b3x_GetHullEdgeCosines( const b3HullData* hull );
const b3MeshNode* b3x_GetMeshNodes( const b3MeshData* mesh );
const b3Vec3* b3x_GetMeshVertices( const b3MeshData* mesh );
const b3MeshTriangle* b3x_GetMeshTriangles( const b3MeshData* mesh );
const uint8_t* b3x_GetMeshMaterialIndices( const b3MeshData* mesh );
const uint8_t* b3x_GetMeshFlags( const b3MeshData* mesh );
const int8_t* b3x_GetMeshEdgeAngles( const b3MeshData* mesh );
const uint8_t* b3x_GetMeshVertexFlags( const b3MeshData* mesh );
const uint16_t* b3x_GetHeightFieldCompressedHeights( const b3HeightFieldData* hf );
const uint8_t* b3x_GetHeightFieldMaterialIndices( const b3HeightFieldData* hf );
const uint8_t* b3x_GetHeightFieldFlags( const b3HeightFieldData* hf );
// math_internal.h
size_t b3x_AlignUp8( size_t x );
int b3x_CeilingInt( int numerator, int denominator );
int b3x_CeilingPow2( int numerator, int denominator, int exponent );
float b3x_Dot2( b3Vec2 v1, b3Vec2 v2 );
float b3x_Length2( b3Vec2 v );
float b3x_LengthSquared2( b3Vec2 v );
b3Vec2 b3x_MinVec2( b3Vec2 v1, b3Vec2 v2 );
b3Vec2 b3x_MaxVec2( b3Vec2 v1, b3Vec2 v2 );
void b3x_Store( float* dst, b3Vec3 src );
b3Vec3 b3x_ClampLength( b3Vec3 v, float maxLength );
b3Vec3 b3x_ArbitraryPerp( b3Vec3 v );
b3Quat b3x_QuatFromExponentialMap( b3Vec3 v );
b3Quat b3x_IntegrateRotation( b3Quat q1, b3Vec3 deltaRotation );
b3Vec3 b3x_DeltaQuatToRotation( b3Quat q, b3Quat target );
float b3x_ScalarTripleProduct( b3Vec3 a, b3Vec3 b, b3Vec3 c );
float b3x_GetByIndex( b3Vec3 v, int index );
int b3x_MajorAxis( b3Vec3 v );
float b3x_MinElement( b3Vec3 v );
float b3x_MaxElement( b3Vec3 v );
int b3x_MaxElementIndex( b3Vec3 v );
b3Vec2 b3x_Add2( b3Vec2 a, b3Vec2 b );
b3Vec2 b3x_Sub2( b3Vec2 a, b3Vec2 b );
b3Vec2 b3x_Neg2( b3Vec2 v );
b3Vec2 b3x_MulSV2( float s, b3Vec2 v );
b3Vec2 b3x_MulAdd2( b3Vec2 a, float s, b3Vec2 b );
b3Vec2 b3x_MulSub2( b3Vec2 a, float s, b3Vec2 b );
float b3x_Cross2( b3Vec2 a, b3Vec2 b );
float b3x_DistanceSquared2( b3Vec2 a, b3Vec2 b );
b3Vec2 b3x_MulMV2( b3Matrix2 m, b3Vec2 a );
b3Matrix2 b3x_MulMM2( b3Matrix2 m1, b3Matrix2 m2 );
float b3x_Det2( b3Matrix2 m );
b3Matrix2 b3x_Invert2( b3Matrix2 m );
b3Vec2 b3x_Solve2( b3Matrix2 m, b3Vec2 b );
b3Vec3 b3x_Blend3( float s, b3Vec3 a, float t, b3Vec3 b, float u, b3Vec3 c );
b3Vec3 b3x_ModifiedCross( b3Vec3 a, b3Vec3 b );
b3Matrix3 b3x_MakeDiagonalMatrix( float a, float b, float c );
b3Plane b3x_NormalizePlane( b3Plane plane );
b3Plane b3x_MakePlaneFromNormalAndPoint( b3Vec3 normal, b3Vec3 point );
b3Plane b3x_MakePlaneFromPoints( b3Vec3 point1, b3Vec3 point2, b3Vec3 point3 );
b3Vec3 b3x_MakeNormalFromPoints( b3Vec3 point1, b3Vec3 point2, b3Vec3 point3 );
b3Plane b3x_TransformPlane( b3Transform transform, b3Plane plane );
float b3x_PlaneSeparation( b3Plane plane, b3Vec3 point );
float b3x_SignedVolume( b3Vec3 v1, b3Vec3 v2, b3Vec3 v3, b3Vec3 p );
bool b3x_IsWithinSegments( const b3SegmentDistanceResult* result );
b3Matrix3 b3x_RotateInertia( b3Quat q, b3Matrix3 centralInertia );
b3Matrix3 b3x_TransformInertia( b3Transform transform, b3Matrix3 centralInertia, float mass );
b3AABB b3x_AABB_AddPoint( b3AABB a, b3Vec3 point );
// ctz.h
uint32_t b3x_CTZ32( uint32_t block );
uint32_t b3x_CLZ32( uint32_t value );
uint32_t b3x_CTZ64( uint64_t block );
int b3x_PopCount64( uint64_t block );
bool b3x_IsPowerOf2( int x );
int b3x_BoundingPowerOf2( int x );
int b3x_RoundUpPowerOf2( int x );
int b3x_LowerPowerOf2Exponent( int x );
// aabb.h
float b3x_Perimeter( b3AABB a );
bool b3x_EnlargeAABB( b3AABB* a, b3AABB b );
b3Vec3 b3x_FarthestPointOnAABB( b3AABB b, b3Vec3 p );

#if defined( __aarch64__ )

// simd_neon.h
b3FloatW4 b3x_ZeroW4( void );
b3FloatW4 b3x_SplatW4( float scalar );
b3FloatW4 b3x_SetW4( float a, float b, float c, float d );
b3FloatW4 b3x_LoadW4( const float* data );
void b3x_StoreW4( float* data, b3FloatW4 a );
b3FloatW4 b3x_NegW4( b3FloatW4 a );
b3FloatW4 b3x_AbsW4( b3FloatW4 a );
b3FloatW4 b3x_AddW4( b3FloatW4 a, b3FloatW4 b );
b3FloatW4 b3x_SubW4( b3FloatW4 a, b3FloatW4 b );
b3FloatW4 b3x_MulW4( b3FloatW4 a, b3FloatW4 b );
b3FloatW4 b3x_DivW4( b3FloatW4 a, b3FloatW4 b );
b3FloatW4 b3x_SqrtW4( b3FloatW4 a );
b3FloatW4 b3x_MulAddW4( b3FloatW4 a, b3FloatW4 b, b3FloatW4 c );
b3FloatW4 b3x_MinW4( b3FloatW4 a, b3FloatW4 b );
b3FloatW4 b3x_MaxW4( b3FloatW4 a, b3FloatW4 b );
b3FloatW4 b3x_AndW4( b3FloatW4 a, b3FloatW4 b );
b3FloatW4 b3x_OrW4( b3FloatW4 a, b3FloatW4 b );
b3FloatW4 b3x_AndNotW4( b3FloatW4 a, b3FloatW4 b );
b3FloatW4 b3x_SoftMaskW4( const int* indexA, const int* indexB );
b3FloatW4 b3x_GreaterThanW4( b3FloatW4 a, b3FloatW4 b );
b3FloatW4 b3x_LessThanW4( b3FloatW4 a, b3FloatW4 b );
b3FloatW4 b3x_EqualsW4( b3FloatW4 a, b3FloatW4 b );
bool b3x_AllZeroW4( b3FloatW4 a );
bool b3x_AnyTrueW4( b3FloatW4 mask );
int b3x_MoveMaskW4( b3FloatW4 mask );
b3FloatW4 b3x_BlendW4( b3FloatW4 a, b3FloatW4 b, b3FloatW4 mask );
b3FloatW4 b3x_EmbedIndexW4( b3FloatW4 value, int baseIndex, int bitCount );
int b3x_MinIndexW4( b3FloatW4 a, int bitCount );
b3AABBV b3x_LoadAABBV( const b3AABB* aabb );
bool b3x_OverlapAABBV( b3AABBV a, b3AABBV b );
bool b3x_OverlapNode( b3AABBV av, const b3TreeNode* node );
bool b3x_OverlapV( const b3AABB* a, const b3AABB* b );
b3AABBV b3x_UnionAABBV( b3AABBV a, b3AABBV b );
b3AABBV b3x_UnionPairV( const b3TreeNode* pair );
void b3x_StoreAABBV( b3AABB* aabb, b3AABBV value, bool condition );
void b3x_TransposeW4( b3FloatW4 r0, b3FloatW4 r1, b3FloatW4 r2, b3FloatW4 r3, b3FloatW4* c0, b3FloatW4* c1, b3FloatW4* c2, b3FloatW4* c3 );
// simd.h
b3FloatW4 b3x_Atan2W4( b3FloatW4 y, b3FloatW4 x );
b3V32 b3x_AddV( b3V32 a, b3V32 b );
b3V32 b3x_SubV( b3V32 a, b3V32 b );
b3V32 b3x_MulV( b3V32 a, b3V32 b );
b3V32 b3x_DivV( b3V32 a, b3V32 b );
b3V32 b3x_NegV( b3V32 a );
b3V32 b3x_LoadV( const float* src );
b3V32 b3x_ZeroV( void );
float b3x_GetXV( b3V32 a );
float b3x_GetYV( b3V32 a );
float b3x_GetZV( b3V32 a );
float b3x_GetV( b3V32 a, int index );
b3V32 b3x_SplatV( float x );
b3V32 b3x_AbsV( b3V32 a );
b3V32 b3x_MinV( b3V32 a, b3V32 b );
b3V32 b3x_MaxV( b3V32 a, b3V32 b );
b3V32 b3x_CrossV( b3V32 a, b3V32 b );
b3V32 b3x_ModifiedCrossV( b3V32 a, b3V32 b );
bool b3x_AnyLess3V( b3V32 a, b3V32 b );
bool b3x_AnyLessEq3V( b3V32 a, b3V32 b );
bool b3x_AnyGreater3V( b3V32 a, b3V32 b );
bool b3x_AllLessEq3V( b3V32 a, b3V32 b );
b3Vec3W4 b3x_LoadVW4( const float* x, const float* y, const float* z );
void b3x_StoreVW4( float* x, float* y, float* z, b3Vec3W4 v );
b3Vec3W4 b3x_SplatVW4( b3Vec3 v );
b3Vec3W4 b3x_NegVW4( b3Vec3W4 a );
b3Vec3W4 b3x_MulSVW4( b3FloatW4 s, b3Vec3W4 a );
b3Vec3W4 b3x_MulSubSVW4( b3Vec3W4 a, b3FloatW4 s, b3Vec3W4 b );
b3Vec3W4 b3x_MulAddSVW4( b3Vec3W4 a, b3FloatW4 s, b3Vec3W4 b );
b3Vec3W4 b3x_SubVW4( b3Vec3W4 a, b3Vec3W4 b );
b3Vec3W4 b3x_AddVW4( b3Vec3W4 a, b3Vec3W4 b );
b3FloatW4 b3x_DotW4( b3Vec3W4 a, b3Vec3W4 b );
b3Vec3W4 b3x_CrossW4( b3Vec3W4 a, b3Vec3W4 b );
bool b3x_TestBoundsOverlap( b3V32 nodeMin1, b3V32 nodeMax1, b3V32 nodeMin2, b3V32 nodeMax2 );
bool b3x_TestBoundsRayOverlap( b3V32 nodeMin, b3V32 nodeMax, b3V32 rayStart, b3V32 rayDelta );
b3AABB b3x_UnionV( b3AABB a, b3AABB b );

#endif
