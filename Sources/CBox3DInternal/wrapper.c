// SPDX-FileCopyrightText: 2026 Erin Catto
// SPDX-License-Identifier: MIT

// Box3D's library is built with NDEBUG: its asserts are off.
#ifndef NDEBUG
#define NDEBUG
#endif

#pragma STDC FP_CONTRACT OFF

#include "wrapper.h"

// math_functions.h
int b3x_MinInt( int a, int b )
{
	return b3MinInt( a, b );
}

int b3x_MaxInt( int a, int b )
{
	return b3MaxInt( a, b );
}

int b3x_ClampInt( int a, int lower, int upper )
{
	return b3ClampInt( a, lower, upper );
}

float b3x_AbsFloat( float a )
{
	return b3AbsFloat( a );
}

float b3x_MinFloat( float a, float b )
{
	return b3MinFloat( a, b );
}

float b3x_MaxFloat( float a, float b )
{
	return b3MaxFloat( a, b );
}

float b3x_ClampFloat( float a, float lower, float upper )
{
	return b3ClampFloat( a, lower, upper );
}

float b3x_LerpFloat( float a, float b, float alpha )
{
	return b3LerpFloat( a, b, alpha );
}

float b3x_Atan2( float y, float x )
{
	return b3Atan2( y, x );
}

float b3x_Sin( float radians )
{
	return b3Sin( radians );
}

float b3x_Cos( float radians )
{
	return b3Cos( radians );
}

float b3x_UnwindAngle( float radians )
{
	return b3UnwindAngle( radians );
}

b3Vec3 b3x_Add( b3Vec3 a, b3Vec3 b )
{
	return b3Add( a, b );
}

b3Vec3 b3x_Sub( b3Vec3 a, b3Vec3 b )
{
	return b3Sub( a, b );
}

b3Vec3 b3x_Mul( b3Vec3 a, b3Vec3 b )
{
	return b3Mul( a, b );
}

b3Vec3 b3x_Neg( b3Vec3 a )
{
	return b3Neg( a );
}

float b3x_Dot( b3Vec3 a, b3Vec3 b )
{
	return b3Dot( a, b );
}

float b3x_Length( b3Vec3 v )
{
	return b3Length( v );
}

float b3x_LengthSquared( b3Vec3 a )
{
	return b3LengthSquared( a );
}

float b3x_Distance( b3Vec3 a, b3Vec3 b )
{
	return b3Distance( a, b );
}

float b3x_DistanceSquared( b3Vec3 a, b3Vec3 b )
{
	return b3DistanceSquared( a, b );
}

b3Vec3 b3x_Normalize( b3Vec3 a )
{
	return b3Normalize( a );
}

b3Vec3 b3x_GetLengthAndNormalize( float* length, b3Vec3 a )
{
	return b3GetLengthAndNormalize( length, a );
}

b3Vec3 b3x_Perp( b3Vec3 a )
{
	return b3Perp( a );
}

bool b3x_IsNormalized( b3Vec3 a )
{
	return b3IsNormalized( a );
}

b3Vec3 b3x_MulAdd( b3Vec3 a, float s, b3Vec3 b )
{
	return b3MulAdd( a, s, b );
}

b3Vec3 b3x_MulSub( b3Vec3 a, float s, b3Vec3 b )
{
	return b3MulSub( a, s, b );
}

b3Vec3 b3x_MulSV( float s, b3Vec3 a )
{
	return b3MulSV( s, a );
}

b3Vec3 b3x_Cross( b3Vec3 a, b3Vec3 b )
{
	return b3Cross( a, b );
}

b3Vec3 b3x_Lerp( b3Vec3 a, b3Vec3 b, float alpha )
{
	return b3Lerp( a, b, alpha );
}

b3Vec3 b3x_Blend2( float s, b3Vec3 a, float t, b3Vec3 b )
{
	return b3Blend2( s, a, t, b );
}

b3Vec3 b3x_Abs( b3Vec3 a )
{
	return b3Abs( a );
}

b3Vec3 b3x_Sign( b3Vec3 a )
{
	return b3Sign( a );
}

b3Vec3 b3x_Min( b3Vec3 a, b3Vec3 b )
{
	return b3Min( a, b );
}

b3Vec3 b3x_Max( b3Vec3 a, b3Vec3 b )
{
	return b3Max( a, b );
}

b3Vec3 b3x_Clamp( b3Vec3 a, b3Vec3 lower, b3Vec3 upper )
{
	return b3Clamp( a, lower, upper );
}

b3Vec3 b3x_SafeScale( b3Vec3 a )
{
	return b3SafeScale( a );
}

bool b3x_IsNormalizedQuat( b3Quat q )
{
	return b3IsNormalizedQuat( q );
}

b3Vec3 b3x_RotateVector( b3Quat q, b3Vec3 v )
{
	return b3RotateVector( q, v );
}

b3Vec3 b3x_InvRotateVector( b3Quat q, b3Vec3 v )
{
	return b3InvRotateVector( q, v );
}

float b3x_DotQuat( b3Quat a, b3Quat b )
{
	return b3DotQuat( a, b );
}

b3Quat b3x_MulQuat( b3Quat q1, b3Quat q2 )
{
	return b3MulQuat( q1, q2 );
}

b3Quat b3x_InvMulQuat( b3Quat q1, b3Quat q2 )
{
	return b3InvMulQuat( q1, q2 );
}

b3Quat b3x_Conjugate( b3Quat q )
{
	return b3Conjugate( q );
}

b3Quat b3x_NegateQuat( b3Quat q )
{
	return b3NegateQuat( q );
}

b3Quat b3x_NormalizeQuat( b3Quat q )
{
	return b3NormalizeQuat( q );
}

b3Quat b3x_MakeQuatFromAxisAngle( b3Vec3 axis, float radians )
{
	return b3MakeQuatFromAxisAngle( axis, radians );
}

b3Vec3 b3x_GetAxisAngle( float* radians, b3Quat q )
{
	return b3GetAxisAngle( radians, q );
}

float b3x_GetQuatAngle( b3Quat q )
{
	return b3GetQuatAngle( q );
}

float b3x_GetTwistAngle( b3Quat q )
{
	return b3GetTwistAngle( q );
}

float b3x_GetSwingAngle( b3Quat q )
{
	return b3GetSwingAngle( q );
}

b3Quat b3x_NLerp( b3Quat q1, b3Quat q2, float alpha )
{
	return b3NLerp( q1, q2, alpha );
}

b3Transform b3x_MulTransforms( b3Transform a, b3Transform b )
{
	return b3MulTransforms( a, b );
}

b3Transform b3x_InvMulTransforms( b3Transform a, b3Transform b )
{
	return b3InvMulTransforms( a, b );
}

b3Transform b3x_InvertTransform( b3Transform t )
{
	return b3InvertTransform( t );
}

b3Vec3 b3x_TransformPoint( b3Transform t, b3Vec3 v )
{
	return b3TransformPoint( t, v );
}

b3Vec3 b3x_InvTransformPoint( b3Transform t, b3Vec3 v )
{
	return b3InvTransformPoint( t, v );
}

b3Pos b3x_ToPos( b3Vec3 v )
{
	return b3ToPos( v );
}

b3Vec3 b3x_ToVec3( b3Pos p )
{
	return b3ToVec3( p );
}

float b3x_RoundDownFloat( double x )
{
	return b3RoundDownFloat( x );
}

float b3x_RoundUpFloat( double x )
{
	return b3RoundUpFloat( x );
}

b3Vec3 b3x_SubPos( b3Pos a, b3Pos b )
{
	return b3SubPos( a, b );
}

b3Pos b3x_OffsetPos( b3Pos p, b3Vec3 d )
{
	return b3OffsetPos( p, d );
}

b3Pos b3x_LerpPosition( b3Pos a, b3Pos b, float t )
{
	return b3LerpPosition( a, b, t );
}

b3Pos b3x_TransformWorldPoint( b3WorldTransform t, b3Vec3 p )
{
	return b3TransformWorldPoint( t, p );
}

b3Vec3 b3x_InvTransformWorldPoint( b3WorldTransform t, b3Pos p )
{
	return b3InvTransformWorldPoint( t, p );
}

b3WorldTransform b3x_MulWorldTransforms( b3WorldTransform A, b3Transform B )
{
	return b3MulWorldTransforms( A, B );
}

b3Transform b3x_InvMulWorldTransforms( b3WorldTransform A, b3WorldTransform B )
{
	return b3InvMulWorldTransforms( A, B );
}

b3Transform b3x_ToRelativeTransform( b3WorldTransform t, b3Pos base )
{
	return b3ToRelativeTransform( t, base );
}

b3WorldTransform b3x_MakeWorldTransform( b3Transform t )
{
	return b3MakeWorldTransform( t );
}

b3AABB b3x_OffsetAABB( b3AABB localBox, b3Pos origin )
{
	return b3OffsetAABB( localBox, origin );
}

float b3x_Det( b3Matrix3 m )
{
	return b3Det( m );
}

b3Vec3 b3x_MulMV( b3Matrix3 m, b3Vec3 a )
{
	return b3MulMV( m, a );
}

b3Matrix3 b3x_NegateMat3( b3Matrix3 a )
{
	return b3NegateMat3( a );
}

b3Matrix3 b3x_AddMM( b3Matrix3 a, b3Matrix3 b )
{
	return b3AddMM( a, b );
}

b3Matrix3 b3x_SubMM( b3Matrix3 a, b3Matrix3 b )
{
	return b3SubMM( a, b );
}

b3Matrix3 b3x_MulSM( float s, b3Matrix3 a )
{
	return b3MulSM( s, a );
}

b3Matrix3 b3x_MulMM( b3Matrix3 a, b3Matrix3 b )
{
	return b3MulMM( a, b );
}

b3Matrix3 b3x_Transpose( b3Matrix3 m )
{
	return b3Transpose( m );
}

b3Matrix3 b3x_InvertMatrix( b3Matrix3 m )
{
	return b3InvertMatrix( m );
}

b3Vec3 b3x_Solve3( b3Matrix3 m, b3Vec3 a )
{
	return b3Solve3( m, a );
}

b3Matrix3 b3x_InvertT( b3Matrix3 m )
{
	return b3InvertT( m );
}

b3Matrix3 b3x_AbsMatrix3( b3Matrix3 m )
{
	return b3AbsMatrix3( m );
}

b3Matrix3 b3x_MakeMatrixFromQuat( b3Quat q )
{
	return b3MakeMatrixFromQuat( q );
}

b3AABB b3x_MakeAABB( const b3Vec3* points, int count, float radius )
{
	return b3MakeAABB( points, count, radius );
}

bool b3x_AABB_Contains( b3AABB a, b3AABB b )
{
	return b3AABB_Contains( a, b );
}

float b3x_AABB_Area( b3AABB a )
{
	return b3AABB_Area( a );
}

b3Vec3 b3x_AABB_Center( b3AABB a )
{
	return b3AABB_Center( a );
}

b3Vec3 b3x_AABB_Extents( b3AABB a )
{
	return b3AABB_Extents( a );
}

b3AABB b3x_AABB_Union( b3AABB a, b3AABB b )
{
	return b3AABB_Union( a, b );
}

b3AABB b3x_AABB_Inflate( b3AABB a, float extension )
{
	return b3AABB_Inflate( a, extension );
}

bool b3x_AABB_Overlaps( b3AABB a, b3AABB b )
{
	return b3AABB_Overlaps( a, b );
}

b3AABB b3x_AABB_Transform( b3Transform transform, b3AABB a )
{
	return b3AABB_Transform( transform, a );
}

b3Vec3 b3x_ClosestPointToAABB( b3Vec3 point, b3AABB a )
{
	return b3ClosestPointToAABB( point, a );
}

float b3x_SpringDamper( float hertz, float dampingRatio, float position, float velocity, float timeStep )
{
	return b3SpringDamper( hertz, dampingRatio, position, velocity, timeStep );
}

// collision.h
uint64_t b3x_DynamicTree_GetUserData( const b3DynamicTree* tree, int proxyId )
{
	return b3DynamicTree_GetUserData( tree, proxyId );
}

b3AABB b3x_DynamicTree_GetAABB( const b3DynamicTree* tree, int proxyId )
{
	return b3DynamicTree_GetAABB( tree, proxyId );
}

const b3HullVertex* b3x_GetHullVertices( const b3HullData* hull )
{
	return b3GetHullVertices( hull );
}

const b3Vec3* b3x_GetHullPoints( const b3HullData* hull )
{
	return b3GetHullPoints( hull );
}

const b3HullHalfEdge* b3x_GetHullEdges( const b3HullData* hull )
{
	return b3GetHullEdges( hull );
}

const b3Plane* b3x_GetHullPlanes( const b3HullData* hull )
{
	return b3GetHullPlanes( hull );
}

const b3HullFace* b3x_GetHullFaces( const b3HullData* hull )
{
	return b3GetHullFaces( hull );
}

const float* b3x_GetHullSoaVertices( const b3HullData* hull )
{
	return b3GetHullSoaVertices( hull );
}

const float* b3x_GetHullSoaNormals( const b3HullData* hull )
{
	return b3GetHullSoaNormals( hull );
}

const float* b3x_GetHullEdgeCosines( const b3HullData* hull )
{
	return b3GetHullEdgeCosines( hull );
}

const b3MeshNode* b3x_GetMeshNodes( const b3MeshData* mesh )
{
	return b3GetMeshNodes( mesh );
}

const b3Vec3* b3x_GetMeshVertices( const b3MeshData* mesh )
{
	return b3GetMeshVertices( mesh );
}

const b3MeshTriangle* b3x_GetMeshTriangles( const b3MeshData* mesh )
{
	return b3GetMeshTriangles( mesh );
}

const uint8_t* b3x_GetMeshMaterialIndices( const b3MeshData* mesh )
{
	return b3GetMeshMaterialIndices( mesh );
}

const uint8_t* b3x_GetMeshFlags( const b3MeshData* mesh )
{
	return b3GetMeshFlags( mesh );
}

const int8_t* b3x_GetMeshEdgeAngles( const b3MeshData* mesh )
{
	return b3GetMeshEdgeAngles( mesh );
}

const uint8_t* b3x_GetMeshVertexFlags( const b3MeshData* mesh )
{
	return b3GetMeshVertexFlags( mesh );
}

const uint16_t* b3x_GetHeightFieldCompressedHeights( const b3HeightFieldData* hf )
{
	return b3GetHeightFieldCompressedHeights( hf );
}

const uint8_t* b3x_GetHeightFieldMaterialIndices( const b3HeightFieldData* hf )
{
	return b3GetHeightFieldMaterialIndices( hf );
}

const uint8_t* b3x_GetHeightFieldFlags( const b3HeightFieldData* hf )
{
	return b3GetHeightFieldFlags( hf );
}

// math_internal.h
size_t b3x_AlignUp8( size_t x )
{
	return b3AlignUp8( x );
}

int b3x_CeilingInt( int numerator, int denominator )
{
	return b3CeilingInt( numerator, denominator );
}

int b3x_CeilingPow2( int numerator, int denominator, int exponent )
{
	return b3CeilingPow2( numerator, denominator, exponent );
}

float b3x_Dot2( b3Vec2 v1, b3Vec2 v2 )
{
	return b3Dot2( v1, v2 );
}

float b3x_Length2( b3Vec2 v )
{
	return b3Length2( v );
}

float b3x_LengthSquared2( b3Vec2 v )
{
	return b3LengthSquared2( v );
}

b3Vec2 b3x_MinVec2( b3Vec2 v1, b3Vec2 v2 )
{
	return b3MinVec2( v1, v2 );
}

b3Vec2 b3x_MaxVec2( b3Vec2 v1, b3Vec2 v2 )
{
	return b3MaxVec2( v1, v2 );
}

void b3x_Store( float* dst, b3Vec3 src )
{
	b3Store( dst, src );
}

b3Vec3 b3x_ClampLength( b3Vec3 v, float maxLength )
{
	return b3ClampLength( v, maxLength );
}

b3Vec3 b3x_ArbitraryPerp( b3Vec3 v )
{
	return b3ArbitraryPerp( v );
}

b3Quat b3x_QuatFromExponentialMap( b3Vec3 v )
{
	return b3QuatFromExponentialMap( v );
}

b3Quat b3x_IntegrateRotation( b3Quat q1, b3Vec3 deltaRotation )
{
	return b3IntegrateRotation( q1, deltaRotation );
}

b3Vec3 b3x_DeltaQuatToRotation( b3Quat q, b3Quat target )
{
	return b3DeltaQuatToRotation( q, target );
}

float b3x_ScalarTripleProduct( b3Vec3 a, b3Vec3 b, b3Vec3 c )
{
	return b3ScalarTripleProduct( a, b, c );
}

float b3x_GetByIndex( b3Vec3 v, int index )
{
	return b3GetByIndex( v, index );
}

int b3x_MajorAxis( b3Vec3 v )
{
	return b3MajorAxis( v );
}

float b3x_MinElement( b3Vec3 v )
{
	return b3MinElement( v );
}

float b3x_MaxElement( b3Vec3 v )
{
	return b3MaxElement( v );
}

int b3x_MaxElementIndex( b3Vec3 v )
{
	return b3MaxElementIndex( v );
}

b3Vec2 b3x_Add2( b3Vec2 a, b3Vec2 b )
{
	return b3Add2( a, b );
}

b3Vec2 b3x_Sub2( b3Vec2 a, b3Vec2 b )
{
	return b3Sub2( a, b );
}

b3Vec2 b3x_Neg2( b3Vec2 v )
{
	return b3Neg2( v );
}

b3Vec2 b3x_MulSV2( float s, b3Vec2 v )
{
	return b3MulSV2( s, v );
}

b3Vec2 b3x_MulAdd2( b3Vec2 a, float s, b3Vec2 b )
{
	return b3MulAdd2( a, s, b );
}

b3Vec2 b3x_MulSub2( b3Vec2 a, float s, b3Vec2 b )
{
	return b3MulSub2( a, s, b );
}

float b3x_Cross2( b3Vec2 a, b3Vec2 b )
{
	return b3Cross2( a, b );
}

float b3x_DistanceSquared2( b3Vec2 a, b3Vec2 b )
{
	return b3DistanceSquared2( a, b );
}

b3Vec2 b3x_MulMV2( b3Matrix2 m, b3Vec2 a )
{
	return b3MulMV2( m, a );
}

b3Matrix2 b3x_MulMM2( b3Matrix2 m1, b3Matrix2 m2 )
{
	return b3MulMM2( m1, m2 );
}

float b3x_Det2( b3Matrix2 m )
{
	return b3Det2( m );
}

b3Matrix2 b3x_Invert2( b3Matrix2 m )
{
	return b3Invert2( m );
}

b3Vec2 b3x_Solve2( b3Matrix2 m, b3Vec2 b )
{
	return b3Solve2( m, b );
}

b3Vec3 b3x_Blend3( float s, b3Vec3 a, float t, b3Vec3 b, float u, b3Vec3 c )
{
	return b3Blend3( s, a, t, b, u, c );
}

b3Vec3 b3x_ModifiedCross( b3Vec3 a, b3Vec3 b )
{
	return b3ModifiedCross( a, b );
}

b3Matrix3 b3x_MakeDiagonalMatrix( float a, float b, float c )
{
	return b3MakeDiagonalMatrix( a, b, c );
}

b3Plane b3x_NormalizePlane( b3Plane plane )
{
	return b3NormalizePlane( plane );
}

b3Plane b3x_MakePlaneFromNormalAndPoint( b3Vec3 normal, b3Vec3 point )
{
	return b3MakePlaneFromNormalAndPoint( normal, point );
}

b3Plane b3x_MakePlaneFromPoints( b3Vec3 point1, b3Vec3 point2, b3Vec3 point3 )
{
	return b3MakePlaneFromPoints( point1, point2, point3 );
}

b3Vec3 b3x_MakeNormalFromPoints( b3Vec3 point1, b3Vec3 point2, b3Vec3 point3 )
{
	return b3MakeNormalFromPoints( point1, point2, point3 );
}

b3Plane b3x_TransformPlane( b3Transform transform, b3Plane plane )
{
	return b3TransformPlane( transform, plane );
}

float b3x_PlaneSeparation( b3Plane plane, b3Vec3 point )
{
	return b3PlaneSeparation( plane, point );
}

float b3x_SignedVolume( b3Vec3 v1, b3Vec3 v2, b3Vec3 v3, b3Vec3 p )
{
	return b3SignedVolume( v1, v2, v3, p );
}

bool b3x_IsWithinSegments( const b3SegmentDistanceResult* result )
{
	return b3IsWithinSegments( result );
}

b3Matrix3 b3x_RotateInertia( b3Quat q, b3Matrix3 centralInertia )
{
	return b3RotateInertia( q, centralInertia );
}

b3Matrix3 b3x_TransformInertia( b3Transform transform, b3Matrix3 centralInertia, float mass )
{
	return b3TransformInertia( transform, centralInertia, mass );
}

b3AABB b3x_AABB_AddPoint( b3AABB a, b3Vec3 point )
{
	return b3AABB_AddPoint( a, point );
}

// ctz.h
uint32_t b3x_CTZ32( uint32_t block )
{
	return b3CTZ32( block );
}

uint32_t b3x_CLZ32( uint32_t value )
{
	return b3CLZ32( value );
}

uint32_t b3x_CTZ64( uint64_t block )
{
	return b3CTZ64( block );
}

int b3x_PopCount64( uint64_t block )
{
	return b3PopCount64( block );
}

bool b3x_IsPowerOf2( int x )
{
	return b3IsPowerOf2( x );
}

int b3x_BoundingPowerOf2( int x )
{
	return b3BoundingPowerOf2( x );
}

int b3x_RoundUpPowerOf2( int x )
{
	return b3RoundUpPowerOf2( x );
}

int b3x_LowerPowerOf2Exponent( int x )
{
	return b3LowerPowerOf2Exponent( x );
}

// aabb.h
float b3x_Perimeter( b3AABB a )
{
	return b3Perimeter( a );
}

bool b3x_EnlargeAABB( b3AABB* a, b3AABB b )
{
	return b3EnlargeAABB( a, b );
}

b3Vec3 b3x_FarthestPointOnAABB( b3AABB b, b3Vec3 p )
{
	return b3FarthestPointOnAABB( b, p );
}

#if defined( __aarch64__ )

// simd_neon.h
b3FloatW4 b3x_ZeroW4( void )
{
	return b3ZeroW4();
}

b3FloatW4 b3x_SplatW4( float scalar )
{
	return b3SplatW4( scalar );
}

b3FloatW4 b3x_SetW4( float a, float b, float c, float d )
{
	return b3SetW4( a, b, c, d );
}

b3FloatW4 b3x_LoadW4( const float* data )
{
	return b3LoadW4( data );
}

void b3x_StoreW4( float* data, b3FloatW4 a )
{
	b3StoreW4( data, a );
}

b3FloatW4 b3x_NegW4( b3FloatW4 a )
{
	return b3NegW4( a );
}

b3FloatW4 b3x_AbsW4( b3FloatW4 a )
{
	return b3AbsW4( a );
}

b3FloatW4 b3x_AddW4( b3FloatW4 a, b3FloatW4 b )
{
	return b3AddW4( a, b );
}

b3FloatW4 b3x_SubW4( b3FloatW4 a, b3FloatW4 b )
{
	return b3SubW4( a, b );
}

b3FloatW4 b3x_MulW4( b3FloatW4 a, b3FloatW4 b )
{
	return b3MulW4( a, b );
}

b3FloatW4 b3x_DivW4( b3FloatW4 a, b3FloatW4 b )
{
	return b3DivW4( a, b );
}

b3FloatW4 b3x_SqrtW4( b3FloatW4 a )
{
	return b3SqrtW4( a );
}

b3FloatW4 b3x_MulAddW4( b3FloatW4 a, b3FloatW4 b, b3FloatW4 c )
{
	return b3MulAddW4( a, b, c );
}

b3FloatW4 b3x_MinW4( b3FloatW4 a, b3FloatW4 b )
{
	return b3MinW4( a, b );
}

b3FloatW4 b3x_MaxW4( b3FloatW4 a, b3FloatW4 b )
{
	return b3MaxW4( a, b );
}

b3FloatW4 b3x_AndW4( b3FloatW4 a, b3FloatW4 b )
{
	return b3AndW4( a, b );
}

b3FloatW4 b3x_OrW4( b3FloatW4 a, b3FloatW4 b )
{
	return b3OrW4( a, b );
}

b3FloatW4 b3x_AndNotW4( b3FloatW4 a, b3FloatW4 b )
{
	return b3AndNotW4( a, b );
}

b3FloatW4 b3x_SoftMaskW4( const int* indexA, const int* indexB )
{
	return b3SoftMaskW4( indexA, indexB );
}

b3FloatW4 b3x_GreaterThanW4( b3FloatW4 a, b3FloatW4 b )
{
	return b3GreaterThanW4( a, b );
}

b3FloatW4 b3x_LessThanW4( b3FloatW4 a, b3FloatW4 b )
{
	return b3LessThanW4( a, b );
}

b3FloatW4 b3x_EqualsW4( b3FloatW4 a, b3FloatW4 b )
{
	return b3EqualsW4( a, b );
}

bool b3x_AllZeroW4( b3FloatW4 a )
{
	return b3AllZeroW4( a );
}

bool b3x_AnyTrueW4( b3FloatW4 mask )
{
	return b3AnyTrueW4( mask );
}

int b3x_MoveMaskW4( b3FloatW4 mask )
{
	return b3MoveMaskW4( mask );
}

b3FloatW4 b3x_BlendW4( b3FloatW4 a, b3FloatW4 b, b3FloatW4 mask )
{
	return b3BlendW4( a, b, mask );
}

b3FloatW4 b3x_EmbedIndexW4( b3FloatW4 value, int baseIndex, int bitCount )
{
	return b3EmbedIndexW4( value, baseIndex, bitCount );
}

int b3x_MinIndexW4( b3FloatW4 a, int bitCount )
{
	return b3MinIndexW4( a, bitCount );
}

b3AABBV b3x_LoadAABBV( const b3AABB* aabb )
{
	return b3LoadAABBV( aabb );
}

bool b3x_OverlapAABBV( b3AABBV a, b3AABBV b )
{
	return b3OverlapAABBV( a, b );
}

bool b3x_OverlapNode( b3AABBV av, const b3TreeNode* node )
{
	return b3OverlapNode( av, node );
}

bool b3x_OverlapV( const b3AABB* a, const b3AABB* b )
{
	return b3OverlapV( a, b );
}

b3AABBV b3x_UnionAABBV( b3AABBV a, b3AABBV b )
{
	return b3UnionAABBV( a, b );
}

b3AABBV b3x_UnionPairV( const b3TreeNode* pair )
{
	return b3UnionPairV( pair );
}

void b3x_StoreAABBV( b3AABB* aabb, b3AABBV value, bool condition )
{
	b3StoreAABBV( aabb, value, condition );
}

void b3x_TransposeW4( b3FloatW4 r0, b3FloatW4 r1, b3FloatW4 r2, b3FloatW4 r3, b3FloatW4* c0, b3FloatW4* c1, b3FloatW4* c2, b3FloatW4* c3 )
{
	b3TransposeW4( r0, r1, r2, r3, c0, c1, c2, c3 );
}

// simd.h
b3FloatW4 b3x_Atan2W4( b3FloatW4 y, b3FloatW4 x )
{
	return b3Atan2W4( y, x );
}

b3V32 b3x_AddV( b3V32 a, b3V32 b )
{
	return b3AddV( a, b );
}

b3V32 b3x_SubV( b3V32 a, b3V32 b )
{
	return b3SubV( a, b );
}

b3V32 b3x_MulV( b3V32 a, b3V32 b )
{
	return b3MulV( a, b );
}

b3V32 b3x_DivV( b3V32 a, b3V32 b )
{
	return b3DivV( a, b );
}

b3V32 b3x_NegV( b3V32 a )
{
	return b3NegV( a );
}

b3V32 b3x_LoadV( const float* src )
{
	return b3LoadV( src );
}

b3V32 b3x_ZeroV( void )
{
	return b3ZeroV();
}

float b3x_GetXV( b3V32 a )
{
	return b3GetXV( a );
}

float b3x_GetYV( b3V32 a )
{
	return b3GetYV( a );
}

float b3x_GetZV( b3V32 a )
{
	return b3GetZV( a );
}

float b3x_GetV( b3V32 a, int index )
{
	return b3GetV( a, index );
}

b3V32 b3x_SplatV( float x )
{
	return b3SplatV( x );
}

b3V32 b3x_AbsV( b3V32 a )
{
	return b3AbsV( a );
}

b3V32 b3x_MinV( b3V32 a, b3V32 b )
{
	return b3MinV( a, b );
}

b3V32 b3x_MaxV( b3V32 a, b3V32 b )
{
	return b3MaxV( a, b );
}

b3V32 b3x_CrossV( b3V32 a, b3V32 b )
{
	return b3CrossV( a, b );
}

b3V32 b3x_ModifiedCrossV( b3V32 a, b3V32 b )
{
	return b3ModifiedCrossV( a, b );
}

bool b3x_AnyLess3V( b3V32 a, b3V32 b )
{
	return b3AnyLess3V( a, b );
}

bool b3x_AnyLessEq3V( b3V32 a, b3V32 b )
{
	return b3AnyLessEq3V( a, b );
}

bool b3x_AnyGreater3V( b3V32 a, b3V32 b )
{
	return b3AnyGreater3V( a, b );
}

bool b3x_AllLessEq3V( b3V32 a, b3V32 b )
{
	return b3AllLessEq3V( a, b );
}

b3Vec3W4 b3x_LoadVW4( const float* x, const float* y, const float* z )
{
	return b3LoadVW4( x, y, z );
}

void b3x_StoreVW4( float* x, float* y, float* z, b3Vec3W4 v )
{
	b3StoreVW4( x, y, z, v );
}

b3Vec3W4 b3x_SplatVW4( b3Vec3 v )
{
	return b3SplatVW4( v );
}

b3Vec3W4 b3x_NegVW4( b3Vec3W4 a )
{
	return b3NegVW4( a );
}

b3Vec3W4 b3x_MulSVW4( b3FloatW4 s, b3Vec3W4 a )
{
	return b3MulSVW4( s, a );
}

b3Vec3W4 b3x_MulSubSVW4( b3Vec3W4 a, b3FloatW4 s, b3Vec3W4 b )
{
	return b3MulSubSVW4( a, s, b );
}

b3Vec3W4 b3x_MulAddSVW4( b3Vec3W4 a, b3FloatW4 s, b3Vec3W4 b )
{
	return b3MulAddSVW4( a, s, b );
}

b3Vec3W4 b3x_SubVW4( b3Vec3W4 a, b3Vec3W4 b )
{
	return b3SubVW4( a, b );
}

b3Vec3W4 b3x_AddVW4( b3Vec3W4 a, b3Vec3W4 b )
{
	return b3AddVW4( a, b );
}

b3FloatW4 b3x_DotW4( b3Vec3W4 a, b3Vec3W4 b )
{
	return b3DotW4( a, b );
}

b3Vec3W4 b3x_CrossW4( b3Vec3W4 a, b3Vec3W4 b )
{
	return b3CrossW4( a, b );
}

bool b3x_TestBoundsOverlap( b3V32 nodeMin1, b3V32 nodeMax1, b3V32 nodeMin2, b3V32 nodeMax2 )
{
	return b3TestBoundsOverlap( nodeMin1, nodeMax1, nodeMin2, nodeMax2 );
}

bool b3x_TestBoundsRayOverlap( b3V32 nodeMin, b3V32 nodeMax, b3V32 rayStart, b3V32 rayDelta )
{
	return b3TestBoundsRayOverlap( nodeMin, nodeMax, rayStart, rayDelta );
}

b3AABB b3x_UnionV( b3AABB a, b3AABB b )
{
	return b3UnionV( a, b );
}

#endif
