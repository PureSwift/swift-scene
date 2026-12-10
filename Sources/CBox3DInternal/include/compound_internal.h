// SPDX-FileCopyrightText: 2025 Erin Catto
// SPDX-License-Identifier: MIT

// The functions of Box3D's compound.c that its installed headers don't declare (from compound.h),
// copies of compound.c's private instance structs, a copy of shape.h's b3Shape, and b3x_ wrappers of
// the shape.c functions that take a shape, for the tests: libbox3d exports them, none is static. The
// wrappers pass a b3x_Shape, laid out as shape.h's b3Shape, as the library's b3Shape.

#pragma once

#include "math_internal.h"

// Swift imports Box3D's headers through the CBox3D module, so that module alone
// owns their types and enums; the C wrappers include them as text, with NDEBUG.
#ifdef __swift__
#include "../../CBox3D/shim.h"
#else
#include <box3d/box3d.h>
#endif

#include <stdbool.h>
#include <stdint.h>

// compound.h
b3Sweep b3MakeCompoundChildSweep( b3Transform compoundTransform, b3Transform childTransform );
int b3CollideMoverAndCompound( b3PlaneResult* planes, int capacity, const b3CompoundData* shape, const b3Capsule* mover );

// compound.c's private hull and mesh instances.
typedef struct b3x_HullInstance
{
	b3Transform transform;
	uint32_t hullOffset;
	uint16_t materialIndex;
	uint16_t padding;
} b3x_HullInstance;

typedef struct b3x_MeshInstance
{
	b3Transform transform;
	b3Vec3 scale;
	uint32_t meshOffset;
	uint32_t materialOffset;
	uint32_t materialCount;
} b3x_MeshInstance;

// shape.h's b3Shape, field for field.
typedef struct b3x_Shape
{
	int id;
	int bodyId;
	int prevShapeId;
	int nextShapeId;
	int sensorIndex;
	int proxyKey;
	b3ShapeType type;
	float density;
	float explosionScale;
	float aabbMargin;

	b3AABB aabb;
	b3Vec3 localCentroid;

	int materialCount;
	b3SurfaceMaterial material;
	b3SurfaceMaterial* materials;

	b3Filter filter;
	void* userData;
	void* userShape;

	uint32_t nameId;
	uint16_t generation;

	uint8_t flags;

	union
	{
		b3Capsule capsule;
		b3Sphere sphere;
		const b3HullData* hull;
		b3Mesh mesh;
		const b3HeightFieldData* heightField;
		const b3CompoundData* compound;
	};
} b3x_Shape;

// The byte offset of b3x_Shape's union.
int b3x_ShapeUnionOffset( void );

// shape.c
b3AABB b3x_ComputeShapeAABB( const b3x_Shape* shape, b3Transform transform );
b3AABB b3x_ComputeFatShapeAABB( const b3x_Shape* shape, b3Transform transform, float extra );
b3AABB b3x_ComputeSweptShapeAABB( const b3x_Shape* shape, const b3Sweep* sweep, float time );
b3Vec3 b3x_GetShapeCentroid( const b3x_Shape* shape );
float b3x_GetShapeArea( const b3x_Shape* shape );
float b3x_GetShapeProjectedArea( const b3x_Shape* shape, b3Vec3 planeNormal );
b3MassData b3x_ComputeShapeMass( const b3x_Shape* shape );
b3ShapeExtent b3x_ComputeShapeExtent( const b3x_Shape* shape, b3Vec3 localCenter );
float b3x_ComputeShapeMinExtent( const b3x_Shape* shape, b3Vec3 localCenter );
b3CastOutput b3x_RayCastShape( const b3x_Shape* shape, b3Transform transform, const b3RayCastInput* input );
b3CastOutput b3x_ShapeCastShape( const b3x_Shape* shape, b3Transform transform, const b3ShapeCastInput* input );
bool b3x_OverlapShape( const b3x_Shape* shape, b3Transform transform, const b3ShapeProxy* proxy );
int b3x_CollideMover( b3PlaneResult* planes, int planeCapacity, const b3x_Shape* shape, b3Transform transform, const b3Capsule* mover );
b3ShapeProxy b3x_MakeShapeProxy( const b3x_Shape* shape );
b3TOIOutput b3x_ShapeTimeOfImpact( b3x_Shape* shapeA, b3x_Shape* shapeB, b3Sweep* sweepA, b3Sweep* sweepB, float maxFraction );
