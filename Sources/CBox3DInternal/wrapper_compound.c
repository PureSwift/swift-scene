// SPDX-FileCopyrightText: 2025 Erin Catto
// SPDX-License-Identifier: MIT

// Box3D's library is built with NDEBUG: its asserts are off.
#ifndef NDEBUG
#define NDEBUG
#endif

#pragma STDC FP_CONTRACT OFF

#include "compound_internal.h"

#include <stddef.h>

_Static_assert( sizeof( b3x_HullInstance ) == sizeof( b3Transform ) + sizeof( uint32_t ) + 2 * sizeof( uint16_t ),
				"review padding" );

// shape.h's declarations, on the library's own b3Shape.
struct b3Shape;
b3AABB b3ComputeShapeAABB( const struct b3Shape* shape, b3Transform transform );
b3AABB b3ComputeFatShapeAABB( const struct b3Shape* shape, b3WorldTransform transform, float extra );
b3AABB b3ComputeSweptShapeAABB( const struct b3Shape* shape, const b3Sweep* sweep, float time );
b3Vec3 b3GetShapeCentroid( const struct b3Shape* shape );
float b3GetShapeArea( const struct b3Shape* shape );
float b3GetShapeProjectedArea( const struct b3Shape* shape, b3Vec3 planeNormal );
b3MassData b3ComputeShapeMass( const struct b3Shape* shape );
b3ShapeExtent b3ComputeShapeExtent( const struct b3Shape* shape, b3Vec3 localCenter );
float b3ComputeShapeMinExtent( const struct b3Shape* shape, b3Vec3 localCenter );
b3CastOutput b3RayCastShape( const struct b3Shape* shape, b3Transform transform, const b3RayCastInput* input );
b3CastOutput b3ShapeCastShape( const struct b3Shape* shape, b3Transform transform, const b3ShapeCastInput* input );
bool b3OverlapShape( const struct b3Shape* shape, b3Transform transform, const b3ShapeProxy* proxy );
int b3CollideMover( b3PlaneResult* planes, int planeCapacity, const struct b3Shape* shape, b3Transform transform,
					const b3Capsule* mover );
b3ShapeProxy b3MakeShapeProxy( const struct b3Shape* shape );
b3TOIOutput b3ShapeTimeOfImpact( struct b3Shape* shapeA, struct b3Shape* shapeB, b3Sweep* sweepA, b3Sweep* sweepB,
								 float maxFraction );

#define B3X_SHAPE( s ) ( (const struct b3Shape*)( s ) )

int b3x_ShapeUnionOffset( void )
{
	return (int)offsetof( b3x_Shape, capsule );
}

b3AABB b3x_ComputeShapeAABB( const b3x_Shape* shape, b3Transform transform )
{
	return b3ComputeShapeAABB( B3X_SHAPE( shape ), transform );
}

b3AABB b3x_ComputeFatShapeAABB( const b3x_Shape* shape, b3Transform transform, float extra )
{
	return b3ComputeFatShapeAABB( B3X_SHAPE( shape ), transform, extra );
}

b3AABB b3x_ComputeSweptShapeAABB( const b3x_Shape* shape, const b3Sweep* sweep, float time )
{
	return b3ComputeSweptShapeAABB( B3X_SHAPE( shape ), sweep, time );
}

b3Vec3 b3x_GetShapeCentroid( const b3x_Shape* shape )
{
	return b3GetShapeCentroid( B3X_SHAPE( shape ) );
}

float b3x_GetShapeArea( const b3x_Shape* shape )
{
	return b3GetShapeArea( B3X_SHAPE( shape ) );
}

float b3x_GetShapeProjectedArea( const b3x_Shape* shape, b3Vec3 planeNormal )
{
	return b3GetShapeProjectedArea( B3X_SHAPE( shape ), planeNormal );
}

b3MassData b3x_ComputeShapeMass( const b3x_Shape* shape )
{
	return b3ComputeShapeMass( B3X_SHAPE( shape ) );
}

b3ShapeExtent b3x_ComputeShapeExtent( const b3x_Shape* shape, b3Vec3 localCenter )
{
	return b3ComputeShapeExtent( B3X_SHAPE( shape ), localCenter );
}

float b3x_ComputeShapeMinExtent( const b3x_Shape* shape, b3Vec3 localCenter )
{
	return b3ComputeShapeMinExtent( B3X_SHAPE( shape ), localCenter );
}

b3CastOutput b3x_RayCastShape( const b3x_Shape* shape, b3Transform transform, const b3RayCastInput* input )
{
	return b3RayCastShape( B3X_SHAPE( shape ), transform, input );
}

b3CastOutput b3x_ShapeCastShape( const b3x_Shape* shape, b3Transform transform, const b3ShapeCastInput* input )
{
	return b3ShapeCastShape( B3X_SHAPE( shape ), transform, input );
}

bool b3x_OverlapShape( const b3x_Shape* shape, b3Transform transform, const b3ShapeProxy* proxy )
{
	return b3OverlapShape( B3X_SHAPE( shape ), transform, proxy );
}

int b3x_CollideMover( b3PlaneResult* planes, int planeCapacity, const b3x_Shape* shape, b3Transform transform, const b3Capsule* mover )
{
	return b3CollideMover( planes, planeCapacity, B3X_SHAPE( shape ), transform, mover );
}

b3ShapeProxy b3x_MakeShapeProxy( const b3x_Shape* shape )
{
	return b3MakeShapeProxy( B3X_SHAPE( shape ) );
}

b3TOIOutput b3x_ShapeTimeOfImpact( b3x_Shape* shapeA, b3x_Shape* shapeB, b3Sweep* sweepA, b3Sweep* sweepB, float maxFraction )
{
	return b3ShapeTimeOfImpact( (struct b3Shape*)shapeA, (struct b3Shape*)shapeB, sweepA, sweepB, maxFraction );
}
