// SPDX-FileCopyrightText: 2025 Erin Catto
// SPDX-License-Identifier: MIT

// Box3D's src/body.c for Physics3DTests: copies of its static b3UpdateInverseInertia and
// b3UpdateIsotropicInertia, unchanged, b3x_ wrappers of the internal functions libbox3d exports,
// and accessors of libbox3d's worlds. Built as Box3D builds, with its asserts off and
// floating-point contraction off. See include/body_internal.h.

// Box3D's library is built with NDEBUG: its asserts are off.
#ifndef NDEBUG
#define NDEBUG
#endif

#pragma STDC FP_CONTRACT OFF

#include "body_internal.h"
#include "world_internal.h"

#include "box3d/math_functions.h"

// body.h's declarations of body.c's internal functions, which libbox3d exports.
b3WorldTransform b3GetBodyTransformQuick( b3World* world, b3Body* body );
b3WorldTransform b3GetBodyTransform( b3World* world, int bodyId );
b3BodyId b3MakeBodyId( b3World* world, int bodyId );
b3BodySim* b3GetBodySim( b3World* world, b3Body* body );
b3BodyState* b3GetBodyState( b3World* world, b3Body* body );
void b3RefreshBodyContactIndices( b3World* world, b3Body* body );
void b3SyncBodyFlags( b3World* world, b3Body* body );
bool b3IsBodyAwake( b3World* world, b3Body* body );
bool b3WakeBody( b3World* world, b3Body* body );
bool b3WakeBodyWithLock( b3World* world, b3Body* body );
void b3UpdateBodyMassData( b3World* world, b3Body* body );
bool b3ShouldBodiesCollide( b3World* world, b3Body* bodyA, b3Body* bodyB );

// physics_world.c's worlds.
extern b3World b3_worlds[B3_MAX_WORLDS];

// MARK: body.c's statics

// This computes the deviation of the principal inertia values without computing eigenvalues.
// It computes:
// ((I1 - I2)^2 + (I1 - I3)^2 + (I2 - I3)^2) / (I1^2 + I2^2 + I3^2)
// https://en.wikipedia.org/wiki/Cauchy_stress_tensor#Stress_deviator_tensor
static void b3UpdateIsotropicInertia( b3World* world, b3Body* body, b3BodySim* bodySim )
{
	b3Matrix3 inertia = bodySim->inertia;
	float mean = ( inertia.cx.x + inertia.cy.y + inertia.cz.z ) / 3.0f;
	float dx = inertia.cx.x - mean;
	float dy = inertia.cy.y - mean;
	float dz = inertia.cz.z - mean;
	float offDiagonal = inertia.cy.x * inertia.cy.x + inertia.cz.x * inertia.cz.x + inertia.cz.y * inertia.cz.y;

	// This is the square of the Frobenius matrix norm.
	// https://en.wikipedia.org/wiki/Matrix_norm
	float deviation = dx * dx + dy * dy + dz * dz + 2.0f * offDiagonal;

	float tolerance = world->isotropicInertiaTolerance;

	bool fixedRotation = ( body->flags & b3_fixedRotation ) != 0;
	if ( fixedRotation == false && 2.0f * deviation > 3.0f * tolerance * tolerance * mean * mean )
	{
		body->flags |= b3_enableGyroscopicTorque;
	}
	else
	{
		body->flags &= ~b3_enableGyroscopicTorque;
	}

	b3SyncBodyFlags( world, body );
}

static void b3UpdateInverseInertia( b3BodySim* bodySim )
{
	float det = b3Det( bodySim->inertia );
	B3_ASSERT( det >= 0.0f );

	if ( det > 0.0f && ( bodySim->flags & b3_fixedRotation ) == 0 )
	{
		// This call is faster than b3Invert
		bodySim->invInertiaLocal = b3InvertT( bodySim->inertia );

		b3Matrix3 rotationMatrix = b3MakeMatrixFromQuat( bodySim->transform.q );
		bodySim->invInertiaWorld =
			b3MulMM( b3MulMM( rotationMatrix, bodySim->invInertiaLocal ), b3Transpose( rotationMatrix ) );
	}
	else
	{
		bodySim->invInertiaLocal = b3Mat3_zero;
		bodySim->invInertiaWorld = b3Mat3_zero;
	}
}

void b3x_UpdateInverseInertia( void* bodySim )
{
	b3UpdateInverseInertia( bodySim );
}

void b3x_UpdateIsotropicInertia( void* world, void* body, void* bodySim )
{
	b3UpdateIsotropicInertia( world, body, bodySim );
}

// MARK: body.c's internal functions

b3WorldTransform b3x_GetBodyTransformQuick( void* world, void* body )
{
	return b3GetBodyTransformQuick( world, body );
}

b3WorldTransform b3x_GetBodyTransform( void* world, int bodyId )
{
	return b3GetBodyTransform( world, bodyId );
}

b3BodyId b3x_MakeBodyId( void* world, int bodyId )
{
	return b3MakeBodyId( world, bodyId );
}

void* b3x_GetBodySim( void* world, void* body )
{
	return b3GetBodySim( world, body );
}

void* b3x_GetBodyState( void* world, void* body )
{
	return b3GetBodyState( world, body );
}

void b3x_RefreshBodyContactIndices( void* world, void* body )
{
	b3RefreshBodyContactIndices( world, body );
}

void b3x_SyncBodyFlags( void* world, void* body )
{
	b3SyncBodyFlags( world, body );
}

bool b3x_IsBodyAwake( void* world, void* body )
{
	return b3IsBodyAwake( world, body );
}

bool b3x_WakeBody( void* world, void* body )
{
	return b3WakeBody( world, body );
}

bool b3x_WakeBodyWithLock( void* world, void* body )
{
	return b3WakeBodyWithLock( world, body );
}

void b3x_UpdateBodyMassData( void* world, void* body )
{
	b3UpdateBodyMassData( world, body );
}

bool b3x_ShouldBodiesCollide( void* world, void* bodyA, void* bodyB )
{
	return b3ShouldBodiesCollide( world, bodyA, bodyB );
}

// MARK: libbox3d's worlds

int b3x_WorldByteCount( void )
{
	return (int)sizeof( b3World );
}

static b3SolverSet* b3x_BodySolverSet( b3World* world, int setIndex )
{
	if ( setIndex < b3_firstSleepingSet )
	{
		return world->fixedSets + setIndex;
	}

	return world->sleepingSets.data + ( setIndex - b3_firstSleepingSet );
}

const void* b3x_WorldBody( int worldIndex, int bodyId )
{
	b3World* world = b3_worlds + worldIndex;
	if ( bodyId < 0 || world->bodies.count <= bodyId )
	{
		return NULL;
	}

	return world->bodies.data + bodyId;
}

const void* b3x_WorldBodySim( int worldIndex, int bodyId )
{
	b3World* world = b3_worlds + worldIndex;
	const b3Body* body = b3x_WorldBody( worldIndex, bodyId );
	if ( body == NULL || body->setIndex == B3_NULL_INDEX )
	{
		return NULL;
	}

	b3SolverSet* set = b3x_BodySolverSet( world, body->setIndex );
	return set->bodySims.data + body->localIndex;
}

const void* b3x_WorldBodyState( int worldIndex, int bodyId )
{
	b3World* world = b3_worlds + worldIndex;
	const b3Body* body = b3x_WorldBody( worldIndex, bodyId );
	if ( body == NULL || body->setIndex != b3_awakeSet )
	{
		return NULL;
	}

	b3SolverSet* set = b3x_BodySolverSet( world, b3_awakeSet );
	return set->bodyStates.data + body->localIndex;
}

int b3x_WorldBodyArrayCount( int worldIndex )
{
	return b3_worlds[worldIndex].bodies.count;
}

int b3x_WorldIslandArrayCount( int worldIndex )
{
	return b3_worlds[worldIndex].islands.count;
}

const void* b3x_WorldIsland( int worldIndex, int islandId )
{
	b3World* world = b3_worlds + worldIndex;
	if ( islandId < 0 || world->islands.count <= islandId )
	{
		return NULL;
	}

	return world->islands.data + islandId;
}
