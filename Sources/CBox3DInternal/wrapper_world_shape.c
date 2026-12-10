// SPDX-FileCopyrightText: 2025 Erin Catto
// SPDX-License-Identifier: MIT

// shape.c's static helpers that need no world, copied here unchanged as b3x_ wrappers over
// b3x_Shape (the library's b3Shape), and accessors of a C world's internals through b3_worlds,
// for Physics3DTests. Built as Box3D builds, with its asserts off and floating-point contraction off.

// Box3D's library is built with NDEBUG: its asserts are off.
#ifndef NDEBUG
#define NDEBUG
#endif

#pragma STDC FP_CONTRACT OFF

#include "world_shape_internal.h"
#include "world_internal.h"

#include "box3d/constants.h"
#include "box3d/math_functions.h"

#include <math.h>

#ifndef B3_VALIDATE
#define B3_VALIDATE( A ) ( (void)0 )
#endif

// shape.h's and body.h's declarations, on the library's own types.
struct b3Shape;
b3AABB b3ComputeFatShapeAABB( const struct b3Shape* shape, b3WorldTransform transform, float extra );
uint64_t b3GetShapeUserMaterialId( const struct b3Shape* shape, int childIndex, int triangleIndex );
b3BodySim* b3GetBodySim( b3World* world, b3Body* body );

extern b3World b3_worlds[];

// MARK: shape.c, copied

static float b3ComputeShapeMargin( b3x_Shape* shape )
{
	float margin = 0.0f;

	switch ( shape->type )
	{
		case b3_sphereShape:
		{
			margin = shape->sphere.radius;
		}
		break;

		case b3_capsuleShape:
		{
			margin = 0.5f * b3Distance( shape->capsule.center2, shape->capsule.center1 ) + shape->capsule.radius;
		}
		break;

		case b3_hullShape:
		{
			const b3HullData* hull = shape->hull;
			const b3Vec3* points = b3GetHullPoints( hull );
			float maxExtentSqr = 0.0f;
			int count = hull->vertexCount;
			for ( int i = 0; i < count; ++i )
			{
				float distSqr = b3DistanceSquared( points[i], hull->center );
				maxExtentSqr = b3MaxFloat( maxExtentSqr, distSqr );
			}
			margin = sqrtf( maxExtentSqr );
		}
		break;

		case b3_meshShape:
		case b3_heightShape:
		case b3_compoundShape:
		{
			// Static-only shapes: broadphase uses speculative distance for static
			// proxies, so the per-shape margin is never consumed in practice.
			// Return the cap so any incidental use is generous.
			return B3_MAX_AABB_MARGIN;
		}

		default:
			B3_VALIDATE( false );
			return B3_MAX_AABB_MARGIN;
	}

	return b3MinFloat( B3_MAX_AABB_MARGIN, B3_AABB_MARGIN_FRACTION * margin );
}

static void b3UpdateShapeAABBs( b3x_Shape* shape, b3AABB* fatAABB, b3WorldTransform transform, b3BodyType proxyType )
{
	// Compute a bounding box with a speculative margin
	const float speculativeDistance = B3_SPECULATIVE_DISTANCE;
	const float aabbMargin = shape->aabbMargin;

	b3AABB aabb = b3ComputeFatShapeAABB( (const struct b3Shape*)shape, transform, speculativeDistance );
	shape->aabb = aabb;

	// Smaller margin for static bodies. Cannot be zero due to TOI tolerance.
	float margin = proxyType == b3_staticBody ? speculativeDistance : aabbMargin;
	*fatAABB = b3AABB_Inflate( aabb, margin );
}

static bool b3IsValidMaterial( const b3SurfaceMaterial* material )
{
	return b3IsValidFloat( material->friction ) && material->friction >= 0.0f && b3IsValidFloat( material->restitution ) &&
		   material->restitution >= 0.0f && b3IsValidFloat( material->rollingResistance ) &&
		   material->rollingResistance >= 0.0f && b3IsValidVec3( material->tangentVelocity );
}

static bool b3IsValidSphere( const b3Sphere* sphere )
{
	return b3IsValidVec3( sphere->center ) && b3IsValidFloat( sphere->radius ) && sphere->radius >= 0.0f;
}

static bool b3IsValidCapsule( const b3Capsule* capsule )
{
	return b3IsValidVec3( capsule->center1 ) && b3IsValidVec3( capsule->center2 ) && b3IsValidFloat( capsule->radius ) &&
		   capsule->radius >= 0.0f;
}

// MARK: Wrappers

float b3x_ComputeShapeMargin( b3x_Shape* shape )
{
	return b3ComputeShapeMargin( shape );
}

void b3x_UpdateShapeAABBs( b3x_Shape* shape, b3AABB* fatAABB, b3WorldTransform transform, int proxyType )
{
	b3UpdateShapeAABBs( shape, fatAABB, transform, (b3BodyType)proxyType );
}

bool b3x_IsValidMaterial( const b3SurfaceMaterial* material )
{
	return b3IsValidMaterial( material );
}

bool b3x_IsValidSphere( const b3Sphere* sphere )
{
	return b3IsValidSphere( sphere );
}

bool b3x_IsValidCapsule( const b3Capsule* capsule )
{
	return b3IsValidCapsule( capsule );
}

uint64_t b3x_GetShapeUserMaterialId( const b3x_Shape* shape, int childIndex, int triangleIndex )
{
	return b3GetShapeUserMaterialId( (const struct b3Shape*)shape, childIndex, triangleIndex );
}

// MARK: World internals

_Static_assert( sizeof( b3x_Shape ) == sizeof( b3Shape ), "b3x_Shape is b3Shape" );

const b3x_Shape* b3x_WorldShapes( int worldIndex, int* count )
{
	b3World* world = b3_worlds + worldIndex;
	*count = world->shapes.count;
	return (const b3x_Shape*)world->shapes.data;
}

const b3AABB* b3x_WorldFatAABBs( int worldIndex, int* count )
{
	b3World* world = b3_worlds + worldIndex;
	*count = world->fatAABBs.count;
	return world->fatAABBs.data;
}

int b3x_WorldCompoundShapeCount( int worldIndex )
{
	return b3_worlds[worldIndex].compoundShapeCount;
}

int b3x_WorldSensorCount( int worldIndex )
{
	return b3_worlds[worldIndex].sensors.count;
}

int b3x_WorldSensorShapeId( int worldIndex, int sensorIndex )
{
	return b3_worlds[worldIndex].sensors.data[sensorIndex].shapeId;
}

int b3x_WorldSensorEndEventCount( int worldIndex, int arrayIndex )
{
	return b3_worlds[worldIndex].sensorEndEvents[arrayIndex].count;
}

int b3x_WorldEndEventArrayIndex( int worldIndex )
{
	return b3_worlds[worldIndex].endEventArrayIndex;
}

int b3x_WorldShapeFreeCount( int worldIndex )
{
	return b3_worlds[worldIndex].shapeIdPool.freeArray.count;
}

int b3x_WorldBodyHeadShapeId( int worldIndex, int bodyIndex )
{
	return b3_worlds[worldIndex].bodies.data[bodyIndex].headShapeId;
}

int b3x_WorldBodyShapeCount( int worldIndex, int bodyIndex )
{
	return b3_worlds[worldIndex].bodies.data[bodyIndex].shapeCount;
}

uint32_t b3x_WorldBodyFlags( int worldIndex, int bodyIndex )
{
	return b3_worlds[worldIndex].bodies.data[bodyIndex].flags;
}

int b3x_WorldBodySetIndex( int worldIndex, int bodyIndex )
{
	return b3_worlds[worldIndex].bodies.data[bodyIndex].setIndex;
}

void b3x_WorldBodyForce( int worldIndex, int bodyIndex, b3Vec3* force, b3Vec3* torque )
{
	b3World* world = b3_worlds + worldIndex;
	b3BodySim* sim = b3GetBodySim( world, world->bodies.data + bodyIndex );
	*force = sim->force;
	*torque = sim->torque;
}
