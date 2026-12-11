// SPDX-FileCopyrightText: 2026 Erin Catto
// SPDX-License-Identifier: MIT

// Copies of src/physics_world.c's static step functions for Physics3DTests, declared in
// include/step_internal.h, each with an extern b3x_<name> wrapper. The types are
// include/world_internal.h's. Built as Box3D builds, with its asserts off and floating-point
// contraction off.

#ifndef NDEBUG
#define NDEBUG
#endif

#pragma STDC FP_CONTRACT OFF

#include "step_internal.h"

#include "world_internal.h"

#include "box3d/math_functions.h"

#include <stddef.h>

// physics_world.c, unchanged but for b3MakeSoft, solver.h's static inline, through its wrapper.
static void b3PrepareStepContext( b3World* world, b3StepContext* context )
{
	float timeStep = context->dt;
	context->subStepCount = b3MaxInt( 1, context->subStepCount );

	if ( timeStep > 0.0f )
	{
		context->inv_dt = 1.0f / timeStep;
		context->h = timeStep / context->subStepCount;
		context->inv_h = context->subStepCount * context->inv_dt;
	}
	else
	{
		context->inv_dt = 0.0f;
		context->h = 0.0f;
		context->inv_h = 0.0f;
	}

	world->inv_h = context->inv_h;
	world->inv_dt = context->inv_dt;

	// Hertz values get reduced for large time steps
	float contactHertz = b3MinFloat( world->contactHertz, 0.125f * context->inv_h );
	context->contactSoftness = b3x_MakeSoft( contactHertz, world->contactDampingRatio, context->h );
	context->staticSoftness = b3x_MakeSoft( 2.0f * contactHertz, 0.5f * world->contactDampingRatio, context->h );

	context->maxLinearVelocity = world->maxLinearSpeed;
	context->enableWarmStarting = world->enableWarmStarting;
}

void b3x_PrepareStepContext( void* world, void* context )
{
	b3PrepareStepContext( world, context );
}

// MARK: Layout of physics_world.c's local struct, copied

typedef struct b3StepDriver
{
	b3World* world;
	void* treeTask;
	int enqueueCount;
	bool useFinish;
} b3StepDriver;

int b3x_StepDriverSize( void )
{
	return (int)sizeof( b3StepDriver );
}

int b3x_StepDriverAlignment( void )
{
	return (int)_Alignof( b3StepDriver );
}

int b3x_StepDriverOffset( int field )
{
	switch ( field )
	{
		case 0:
			return (int)offsetof( b3StepDriver, world );
		case 1:
			return (int)offsetof( b3StepDriver, treeTask );
		case 2:
			return (int)offsetof( b3StepDriver, enqueueCount );
		default:
			return (int)offsetof( b3StepDriver, useFinish );
	}
}
