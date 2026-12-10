// SPDX-FileCopyrightText: 2025 Erin Catto
// SPDX-License-Identifier: MIT

// The contact solver's set-up, for the contact solver tests: the parts of
// physics_world.c's b3PrepareStepContext and solver.c's b3SolverStep that a step runs before the
// contact solver, copied (solver.h's static inline b3MakeSoft and id_pool.h's b3GetIdCapacity with
// them), with malloc in place of the step's stack allocator. Built as Box3D builds, with its asserts
// off and floating-point contraction off. See contact_solver_internal.h.

#ifndef NDEBUG
#define NDEBUG
#endif

#pragma STDC FP_CONTRACT OFF

#include "world_internal.h"

#include "box3d/math_functions.h"

#include <stdlib.h>
#include <string.h>

int b3GetWideContactConstraintByteCount( int simdWidth );
int b3GetWideMeshConstraintByteCount( int simdWidth );
int b3GetWideMeshManifoldByteCount( int simdWidth );

// solver.h
static inline b3Softness b3x_a_MakeSoft( float hertz, float zeta, float h )
{
	if ( hertz == 0.0f )
	{
		return ( b3Softness ){
			.biasRate = 0.0f,
			.massScale = 0.0f,
			.impulseScale = 0.0f,
		};
	}

	float omega = 2.0f * B3_PI * hertz;
	float a1 = 2.0f * zeta + h * omega;
	float a2 = h * omega * a1;
	float a3 = 1.0f / ( 1.0f + a2 );

	return ( b3Softness ){
		.biasRate = omega / a1,
		.massScale = a2 * a3,
		.impulseScale = a3,
	};
}

static inline int b3x_a_MaxInt( int a, int b )
{
	return a > b ? a : b;
}

void b3x_SetUpContactSolver( void* worldPointer, void* contextPointer, float timeStep, int subStepCount )
{
	b3World* world = worldPointer;
	b3StepContext* context = contextPointer;
	memset( context, 0, sizeof( b3StepContext ) );

	context->world = world;
	context->graph = &world->constraintGraph;
	context->dt = timeStep;
	context->subStepCount = subStepCount;

	// b3PrepareStepContext
	context->subStepCount = b3x_a_MaxInt( 1, context->subStepCount );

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

	// Hertz values get reduced for large time steps
	float contactHertz = b3MinFloat( world->contactHertz, 0.125f * context->inv_h );
	context->contactSoftness = b3x_a_MakeSoft( contactHertz, world->contactDampingRatio, context->h );
	context->staticSoftness = b3x_a_MakeSoft( 2.0f * contactHertz, 0.5f * world->contactDampingRatio, context->h );

	context->maxLinearVelocity = world->maxLinearSpeed;
	context->enableWarmStarting = world->enableWarmStarting;

	// b3SolverStep: the constraint buffers
	b3SolverSet* awakeSet = world->fixedSets + b3_awakeSet;
	context->awakeBodyCount = awakeSet->bodySims.count;
	context->sims = awakeSet->bodySims.data;
	context->states = awakeSet->bodyStates.data;

	int simdShift = world->simdWidth == 8 ? 3 : 2;
	b3GraphColor* colors = world->constraintGraph.colors;

	// The colors a step leaves inactive keep the last active step's slices, which point into freed stack
	// memory. Box3D never reads them; clear them so a test can't.
	for ( int i = 0; i < B3_GRAPH_COLOR_COUNT; ++i )
	{
		colors[i].wideConstraints = NULL;
		colors[i].wideConstraintCount = 0;
		colors[i].wideMeshConstraints = NULL;
		colors[i].wideMeshManifoldStarts = NULL;
		colors[i].wideMeshConstraintCount = 0;
	}

	int activeColorIndices[B3_GRAPH_COLOR_COUNT];
	int colorMeshContactCounts[B3_GRAPH_COLOR_COUNT];
	int colorMeshGroupCounts[B3_GRAPH_COLOR_COUNT];

	int wideContactCount = 0;
	int meshContactCount = 0;
	int meshGroupCount = 0;
	int jointCount = 0;
	int c = 0;
	for ( int i = 0; i < B3_GRAPH_COLOR_COUNT - 1; ++i )
	{
		b3GraphColor* color = colors + i;
		int colorConvexContactCount = color->convexContacts.count;
		int colorMeshContactCount = color->contacts.count;
		int colorJointCount = color->jointSims.count;

		if ( colorConvexContactCount + colorMeshContactCount + colorJointCount == 0 )
		{
			continue;
		}

		activeColorIndices[c] = i;

		int colorWideConstraintCount = colorConvexContactCount > 0 ? ( ( colorConvexContactCount - 1 ) >> simdShift ) + 1 : 0;
		wideContactCount += colorWideConstraintCount;

		colorMeshContactCounts[c] = colorMeshContactCount;
		meshContactCount += colorMeshContactCount;

		int colorMeshGroupCount = colorMeshContactCount > 0 ? ( ( colorMeshContactCount - 1 ) >> simdShift ) + 1 : 0;
		colorMeshGroupCounts[c] = colorMeshGroupCount;
		meshGroupCount += colorMeshGroupCount;

		jointCount += colorJointCount;

		c += 1;
	}
	int activeColorCount = c;

	int wideContactByteCount = b3GetWideContactConstraintByteCount( world->simdWidth );
	void* wideConstraints = calloc( 1, wideContactCount * wideContactByteCount + 16 );

	int* meshLaneOrder = calloc( 1, meshContactCount * sizeof( int ) + 16 );
	int* meshManifoldStarts = calloc( 1, ( meshGroupCount + 1 ) * sizeof( int ) );

	int meshSlotCount = 0;
	{
		int maxManifoldCount = 0;
		for ( int i = 0; i < activeColorCount; ++i )
		{
			b3GraphColor* color = colors + activeColorIndices[i];
			const b3ContactSpec* specs = color->contacts.data;
			int colorContactCount = colorMeshContactCounts[i];
			for ( int j = 0; j < colorContactCount; ++j )
			{
				maxManifoldCount = b3x_a_MaxInt( maxManifoldCount, specs[j].manifoldCount );
			}
		}

		int* bucketStarts = calloc( maxManifoldCount + 1, sizeof( int ) );

		int orderBase = 0;
		int groupBase = 0;
		for ( int i = 0; i < activeColorCount; ++i )
		{
			b3GraphColor* color = colors + activeColorIndices[i];
			int colorContactCount = colorMeshContactCounts[i];
			if ( colorContactCount == 0 )
			{
				continue;
			}

			const b3ContactSpec* specs = color->contacts.data;
			int* order = meshLaneOrder + orderBase;

			for ( int k = 0; k <= maxManifoldCount; ++k )
			{
				bucketStarts[k] = 0;
			}

			for ( int j = 0; j < colorContactCount; ++j )
			{
				bucketStarts[specs[j].manifoldCount] += 1;
			}

			int start = 0;
			for ( int k = maxManifoldCount; k >= 0; --k )
			{
				int count = bucketStarts[k];
				bucketStarts[k] = start;
				start += count;
			}

			for ( int j = 0; j < colorContactCount; ++j )
			{
				order[bucketStarts[specs[j].manifoldCount]++] = j;
			}

			int colorMeshGroupCount = colorMeshGroupCounts[i];
			for ( int g = 0; g < colorMeshGroupCount; ++g )
			{
				int slotCount = specs[order[g << simdShift]].manifoldCount;
				meshManifoldStarts[groupBase + g] = meshSlotCount;
				meshSlotCount += slotCount;
			}

			orderBase += colorContactCount;
			groupBase += colorMeshGroupCount;
		}

		meshManifoldStarts[meshGroupCount] = meshSlotCount;

		free( bucketStarts );
	}

	int wideMeshConstraintByteCount = b3GetWideMeshConstraintByteCount( world->simdWidth );
	int wideMeshManifoldByteCount = b3GetWideMeshManifoldByteCount( world->simdWidth );
	void* wideMeshConstraints =
		calloc( 1, meshGroupCount * wideMeshConstraintByteCount + meshSlotCount * wideMeshManifoldByteCount + 16 );

	b3GraphColor* overflow = colors + B3_OVERFLOW_INDEX;
	int overflowCount = overflow->contacts.count;
	int overflowManifoldCount = 0;
	for ( int i = 0; i < overflowCount; ++i )
	{
		overflow->contacts.data[i].manifoldStart = overflowManifoldCount;
		overflowManifoldCount += overflow->contacts.data[i].manifoldCount;
	}

	overflow->contactConstraints = calloc( overflowCount + 1, sizeof( b3ContactConstraint ) );
	overflow->manifoldConstraints = calloc( overflowManifoldCount + 1, sizeof( b3ManifoldConstraint ) );

	b3WidePrepareSpan* widePrepareSpans = context->widePrepareSpans;
	b3MeshPrepareSpan* meshPrepareSpans = context->meshPrepareSpans;
	b3JointPrepareSpan* jointPrepareSpans = context->jointPrepareSpans;

	{
		int wideBase = 0;
		int contactBase = 0;
		int meshGroupBase = 0;
		int jointBase = 0;
		for ( int i = 0; i < activeColorCount; ++i )
		{
			int j = activeColorIndices[i];
			b3GraphColor* color = colors + j;

			int colorConvexContactCount = color->convexContacts.count;
			widePrepareSpans[i].start = wideBase;
			widePrepareSpans[i].count = colorConvexContactCount;
			widePrepareSpans[i].contacts = color->convexContacts.data;

			if ( colorConvexContactCount == 0 )
			{
				color->wideConstraints = NULL;
				color->wideConstraintCount = 0;
			}
			else
			{
				color->wideConstraints = ( (uint8_t*)wideConstraints + wideBase * wideContactByteCount );

				int colorContactCountW = ( ( colorConvexContactCount - 1 ) >> simdShift ) + 1;
				color->wideConstraintCount = colorContactCountW;
				wideBase += colorContactCountW;
			}

			int colorContactCount = color->contacts.count;
			meshPrepareSpans[i].start = meshGroupBase;
			meshPrepareSpans[i].count = colorContactCount;
			meshPrepareSpans[i].contacts = color->contacts.data;
			meshPrepareSpans[i].order = meshLaneOrder + contactBase;

			if ( colorContactCount == 0 )
			{
				color->wideMeshConstraints = NULL;
				color->wideMeshManifoldStarts = NULL;
				color->wideMeshConstraintCount = 0;
			}
			else
			{
				int colorMeshGroupCount = colorMeshGroupCounts[i];
				color->wideMeshConstraints = (uint8_t*)wideMeshConstraints + meshGroupBase * wideMeshConstraintByteCount +
											 meshManifoldStarts[meshGroupBase] * wideMeshManifoldByteCount;
				color->wideMeshManifoldStarts = meshManifoldStarts + meshGroupBase;
				color->wideMeshConstraintCount = colorMeshGroupCount;
				meshGroupBase += colorMeshGroupCount;
				contactBase += colorContactCount;
			}

			jointPrepareSpans[i].start = jointBase;
			jointPrepareSpans[i].count = color->jointSims.count;
			jointPrepareSpans[i].joints = color->jointSims.data;
			jointBase += color->jointSims.count;
		}

		widePrepareSpans[activeColorCount].start = wideContactCount;
		widePrepareSpans[activeColorCount].count = 0;
		widePrepareSpans[activeColorCount].contacts = NULL;

		meshPrepareSpans[activeColorCount].start = meshGroupCount;
		meshPrepareSpans[activeColorCount].count = 0;
		meshPrepareSpans[activeColorCount].contacts = NULL;
		meshPrepareSpans[activeColorCount].order = NULL;

		jointPrepareSpans[activeColorCount].start = jointCount;
		jointPrepareSpans[activeColorCount].count = 0;
		jointPrepareSpans[activeColorCount].joints = NULL;
	}

	context->wideConstraints = wideConstraints;
	context->wideContactCount = wideContactCount;
	context->wideMeshConstraints = wideMeshConstraints;
	context->wideMeshManifoldStarts = meshManifoldStarts;
	context->meshLaneOrder = meshLaneOrder;
	context->activeColorCount = activeColorCount;
	context->workerCount = 1;


	int contactIdCapacity = world->contactIdPool.nextIndex;
	b3TaskContext* taskContext = world->taskContexts.data;
	b3SetBitCountAndClear( &taskContext->hitEventBitSet, contactIdCapacity );
	taskContext->hasHitEvents = false;
}

void b3x_TearDownContactSolver( void* worldPointer, void* contextPointer )
{
	b3World* world = worldPointer;
	b3StepContext* context = contextPointer;
	b3GraphColor* colors = world->constraintGraph.colors;

	free( context->wideConstraints );
	free( context->wideMeshConstraints );
	free( context->wideMeshManifoldStarts );
	free( context->meshLaneOrder );

	for ( int i = 0; i < B3_GRAPH_COLOR_COUNT; ++i )
	{
		colors[i].wideConstraints = NULL;
		colors[i].wideConstraintCount = 0;
		colors[i].wideMeshConstraints = NULL;
		colors[i].wideMeshManifoldStarts = NULL;
		colors[i].wideMeshConstraintCount = 0;
	}

	b3GraphColor* overflow = colors + B3_OVERFLOW_INDEX;
	free( overflow->contactConstraints );
	free( overflow->manifoldConstraints );
	overflow->contactConstraints = NULL;
	overflow->manifoldConstraints = NULL;

	memset( context, 0, sizeof( b3StepContext ) );
}
