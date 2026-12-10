// SPDX-FileCopyrightText: 2025 Erin Catto
// SPDX-License-Identifier: MIT

// Box3D's solver.c for Physics3DTests (see include/solver_internal.h): wrappers of its non-static
// functions, and copies of its static functions and local types, unchanged. Built as Box3D builds,
// with its asserts off and floating-point contraction off.

#ifndef NDEBUG
#define NDEBUG
#endif

#pragma STDC FP_CONTRACT OFF

#include "solver_internal.h"
#include "world_internal.h"
#include "math_internal.h"

#include "box3d/math_functions.h"

#include <stddef.h>

// solver.h
bool b3BeginSolve( b3World* world, b3StepContext* stepContext );
void b3BeginFinalize( b3World* world, b3StepContext* stepContext );
void b3BeginBullets( b3World* world, b3StepContext* stepContext );
void b3EndBullets( b3World* world, b3StepContext* stepContext );

// arena_allocator.h
void b3StackFree( b3Stack* stack, void* mem );

bool b3x_BeginSolve( void* world, void* stepContext )
{
	return b3BeginSolve( world, stepContext );
}

void b3x_BeginFinalize( void* world, void* stepContext )
{
	b3BeginFinalize( world, stepContext );
}

void b3x_BeginBullets( void* world, void* stepContext )
{
	b3BeginBullets( world, stepContext );
}

void b3x_EndBullets( void* world, void* stepContext )
{
	b3EndBullets( world, stepContext );
}

void b3x_StackFree( void* world, void* mem )
{
	b3StackFree( &( (b3World*)world )->stack, mem );
}

// MARK: solver.c's statics


// platform.h's atomic store, single-threaded here.
static inline void b3AtomicStoreInt( b3AtomicInt* a, int value )
{
	__atomic_store_n( &a->value, value, __ATOMIC_SEQ_CST );
}


// Integrate velocities, apply damping, and gyroscopic torque
static void b3IntegrateVelocitiesTask( b3SolverBlock block, b3StepContext* context )
{
	b3TracyCZoneNC( integrate_velocity, "IntVel", b3_colorDeepPink, true );

	B3_VALIDATE( block.startIndex + block.count <= b3GetSolverSet( context->world, b3_awakeSet )->bodyStates.count );

	b3BodyState* states = context->states;
	b3BodySim* sims = context->sims;

	b3Vec3 gravity = context->world->gravity;
	float h = context->h;

	for ( int i = block.startIndex; i < block.startIndex + block.count; ++i )
	{
		b3BodySim* sim = sims + i;
		b3BodyState* state = states + i;

		b3Vec3 v = state->linearVelocity;
		b3Vec3 w = state->angularVelocity;

		float linearDamping = 1.0f / ( 1.0f + h * sim->linearDamping );
		float angularDamping = 1.0f / ( 1.0f + h * sim->angularDamping );

		// Gravity scale will be zero for kinematic bodies
		float gravityScale = sim->invMass > 0.0f ? sim->gravityScale : 0.0f;

		b3Vec3 linearVelocityDelta = b3Blend2( h * sim->invMass, sim->force, h * gravityScale, gravity );
		v = b3MulAdd( linearVelocityDelta, linearDamping, v );

		b3Vec3 angularVelocityDelta = b3MulSV( h, b3MulMV( sim->invInertiaWorld, sim->torque ) );
		w = b3MulAdd( angularVelocityDelta, angularDamping, w );

		if ( sim->flags & b3_enableGyroscopicTorque )
		{
			// Get current rotation.
			b3Quat q0 = sim->transform.q;
			b3Quat q = b3MulQuat( state->deltaRotation, q0 );

			// Compute local angular velocity
			b3Vec3 omega1 = b3InvRotateVector( q, w );
			b3Vec3 omega2 = omega1;

			// Symmetric inertia tensor: 6 unique entries (column-major)
			float i00 = sim->inertia.cx.x;
			float i01 = sim->inertia.cy.x;
			float i02 = sim->inertia.cz.x;
			float i11 = sim->inertia.cy.y;
			float i12 = sim->inertia.cz.y;
			float i22 = sim->inertia.cz.z;

			for ( int gyroIteration = 0; gyroIteration < B3_GYROSCOPIC_ITERATIONS; ++gyroIteration )
			{
				float w1 = omega2.x;
				float w2 = omega2.y;
				float w3 = omega2.z;

				// Iw = I * omega2 (shared between residual and Jacobian)
				float Iw1 = i00 * w1 + i01 * w2 + i02 * w3;
				float Iw2 = i01 * w1 + i11 * w2 + i12 * w3;
				float Iw3 = i02 * w1 + i12 * w2 + i22 * w3;

				// Residual: b = I * (omega2 - omega1) + h * cross(omega2, I * omega2)
				b3Vec3 dw = b3Sub( omega2, omega1 );
				b3Vec3 b = {
					i00 * dw.x + i01 * dw.y + i02 * dw.z + h * ( w2 * Iw3 - w3 * Iw2 ),
					i01 * dw.x + i11 * dw.y + i12 * dw.z + h * ( w3 * Iw1 - w1 * Iw3 ),
					i02 * dw.x + i12 * dw.y + i22 * dw.z + h * ( w1 * Iw2 - w2 * Iw1 ),
				};

				b3Matrix3 J = {
					{ i00 + h * ( w2 * i02 - w3 * i01 ), i01 + h * ( w3 * i00 - w1 * i02 - Iw3 ),
					  i02 + h * ( w1 * i01 - w2 * i00 + Iw2 ) },
					{ i01 + h * ( w2 * i12 - w3 * i11 + Iw3 ), i11 + h * ( w3 * i01 - w1 * i12 ),
					  i12 + h * ( w1 * i11 - w2 * i01 - Iw1 ) },
					{ i02 + h * ( w2 * i22 - w3 * i12 - Iw2 ), i12 + h * ( w3 * i02 - w1 * i22 + Iw1 ),
					  i22 + h * ( w1 * i12 - w2 * i02 ) },
				};

				omega2 = b3Sub( omega2, b3Solve3( J, b ) );
			}

			w = b3RotateVector( q, omega2 );
		}

		state->linearVelocity = v;
		state->angularVelocity = w;
	}

	b3TracyCZoneEnd( integrate_velocity );
}

static void b3IntegratePositionsTask( b3SolverBlock block, b3StepContext* context )
{
	b3TracyCZoneNC( integrate_positions, "IntPos", b3_colorDarkSeaGreen, true );

	B3_VALIDATE( block.startIndex + block.count <= b3GetSolverSet( context->world, b3_awakeSet )->bodyStates.count );

	b3BodyState* states = context->states;
	float h = context->h;
	float maxLinearSpeed = context->maxLinearVelocity;
	float maxAngularSpeed = B3_MAX_ROTATION * context->inv_dt;
	float maxLinearSpeedSquared = maxLinearSpeed * maxLinearSpeed;
	float maxAngularSpeedSquared = maxAngularSpeed * maxAngularSpeed;

	for ( int i = block.startIndex; i < block.startIndex + block.count; ++i )
	{
		b3BodyState* state = states + i;

		b3Vec3 v = state->linearVelocity;
		b3Vec3 w = state->angularVelocity;

		// Clamp to max linear speed
		if ( b3Dot( v, v ) > maxLinearSpeedSquared )
		{
			float ratio = maxLinearSpeed / b3Length( v );
			v = b3MulSV( ratio, v );
			state->flags |= b3_isSpeedCapped;
		}

		// Clamp to max angular speed
		if ( b3Dot( w, w ) > maxAngularSpeedSquared && ( state->flags & b3_allowFastRotation ) == 0 )
		{
			float ratio = maxAngularSpeed / b3Length( w );
			w = b3MulSV( ratio, w );
			state->flags |= b3_isSpeedCapped;
		}

		state->linearVelocity = v;
		state->angularVelocity = w;
		state->deltaPosition = b3MulAdd( state->deltaPosition, h, v );
		state->deltaRotation = b3IntegrateRotation( state->deltaRotation, b3MulSV( h, w ) );
	}

	b3TracyCZoneEnd( integrate_positions );
}

#define B2_MAX_CONTINUOUS_SENSOR_HITS 8

typedef struct b3ContinuousContext
{
	b3World* world;
	b3BodySim* fastBodySim;
	b3Shape* fastShape;
	b3Vec3 centroid1, centroid2;
	b3Sweep sweep;
	// World base for re-centering sweeps. Keeps TOI in float precision far from the origin.
	b3Pos base;
	float fraction;
	b3SensorHit sensorHits[B2_MAX_CONTINUOUS_SENSOR_HITS];
	float sensorFractions[B2_MAX_CONTINUOUS_SENSOR_HITS];
	int sensorCount;

	int distanceIterations;
	int pushBackIterations;
	int rootIterations;
} b3ContinuousContext;

typedef struct b3BlockDim
{
	// number of items per block (except last block)
	int size;

	// total number of blocks
	int count;
} b3BlockDim;

static inline b3BlockDim b3ComputeBlockCount( int itemCount, int minSize, int maxBlockCount )
{
	b3BlockDim dim = { 0 };
	if ( itemCount == 0 )
	{
		return dim;
	}

	if ( itemCount <= minSize * maxBlockCount )
	{
		dim.size = minSize;
	}
	else
	{
		dim.size = ( itemCount + maxBlockCount - 1 ) / maxBlockCount;
	}

	dim.count = ( itemCount + dim.size - 1 ) / dim.size;

	B3_ASSERT( dim.count >= 1 );
	B3_ASSERT( dim.size * dim.count >= itemCount );

	return dim;
}

static void b3InitBlocks( b3SyncBlock* blocks, b3BlockDim dim, int itemCount, uint8_t blockType, uint8_t colorIndex )
{
	if ( dim.count == 0 )
	{
		return;
	}

	B3_ASSERT( itemCount >= dim.count );

	// Compute the number of elements per block
	int blockSize = dim.size;

	// Simulation too big
	B3_ASSERT( blockSize <= UINT16_MAX );

	for ( int i = 0; i < dim.count; ++i )
	{
		blocks[i].block.startIndex = i * blockSize;
		blocks[i].block.count = (uint16_t)blockSize;
		blocks[i].block.blockType = blockType;
		blocks[i].block.colorIndex = colorIndex;
		b3AtomicStoreInt( &blocks[i].syncIndex, 0 );
	}

	// The last block may not be full
	blocks[dim.count - 1].block.count = (uint16_t)( itemCount - ( dim.count - 1 ) * blockSize );
}

static inline b3SolverStage* b3InitStage( b3SolverStage* stage, b3SolverStageType type, b3SyncBlock* blocks, int blockCount,
										  uint8_t colorIndex )
{
	stage->type = type;
	stage->blocks = blocks;
	stage->blockCount = blockCount;
	stage->colorIndex = colorIndex;
	b3AtomicStoreInt( &stage->completionCount, 0 );
	return stage + 1;
}

static b3SolverStage* b3InitColorStages( b3SolverStage* stage, b3SolverStageType type, int iterations, int activeColorCount,
										 b3SyncBlock** colorBlocks, int* colorBlockCounts, int* activeColorIndices )
{
	for ( int j = 0; j < iterations; ++j )
	{
		for ( int i = 0; i < activeColorCount; ++i )
		{
			stage = b3InitStage( stage, type, colorBlocks[i], colorBlockCounts[i], (uint8_t)activeColorIndices[i] );
		}
	}
	return stage;
}

static inline int GetWorkerStartIndex( int workerIndex, int blockCount, int workerCount )
{
	if ( blockCount <= workerCount )
	{
		return workerIndex < blockCount ? workerIndex : B3_NULL_INDEX;
	}

	int blocksPerWorker = blockCount / workerCount;
	int remainder = blockCount - blocksPerWorker * workerCount;
	return blocksPerWorker * workerIndex + b3MinInt( remainder, workerIndex );
}

// MARK: Wrappers

void b3x_IntegrateVelocitiesTask( const void* block, void* context )
{
	b3IntegrateVelocitiesTask( *(const b3SolverBlock*)block, context );
}

void b3x_IntegratePositionsTask( const void* block, void* context )
{
	b3IntegratePositionsTask( *(const b3SolverBlock*)block, context );
}

void b3x_ComputeBlockCount( int itemCount, int minSize, int maxBlockCount, int* size, int* count )
{
	b3BlockDim dim = b3ComputeBlockCount( itemCount, minSize, maxBlockCount );
	*size = dim.size;
	*count = dim.count;
}

void b3x_InitBlocks( void* blocks, int size, int count, int itemCount, uint8_t blockType, uint8_t colorIndex )
{
	b3BlockDim dim = { size, count };
	b3InitBlocks( blocks, dim, itemCount, blockType, colorIndex );
}

int b3x_InitColorStages( void* stages, int type, int iterations, int activeColorCount, void** colorBlocks, int* colorBlockCounts,
						 int* activeColorIndices )
{
	b3SolverStage* end = b3InitColorStages( stages, (b3SolverStageType)type, iterations, activeColorCount,
											(b3SyncBlock**)colorBlocks, colorBlockCounts, activeColorIndices );
	return (int)( end - (b3SolverStage*)stages );
}

int b3x_GetWorkerStartIndex( int workerIndex, int blockCount, int workerCount )
{
	return GetWorkerStartIndex( workerIndex, blockCount, workerCount );
}

int b3x_SolverTypeSize( int type )
{
	return type == 0 ? (int)sizeof( b3ContinuousContext ) : (int)sizeof( b3BlockDim );
}

int b3x_SolverTypeAlignment( int type )
{
	return type == 0 ? (int)_Alignof( b3ContinuousContext ) : (int)_Alignof( b3BlockDim );
}

int b3x_ContinuousContextFieldOffset( int field )
{
	static const int offsets[] = {
		offsetof( b3ContinuousContext, world ),
		offsetof( b3ContinuousContext, fastBodySim ),
		offsetof( b3ContinuousContext, fastShape ),
		offsetof( b3ContinuousContext, centroid1 ),
		offsetof( b3ContinuousContext, centroid2 ),
		offsetof( b3ContinuousContext, sweep ),
		offsetof( b3ContinuousContext, base ),
		offsetof( b3ContinuousContext, fraction ),
		offsetof( b3ContinuousContext, sensorHits ),
		offsetof( b3ContinuousContext, sensorFractions ),
		offsetof( b3ContinuousContext, sensorCount ),
		offsetof( b3ContinuousContext, distanceIterations ),
		offsetof( b3ContinuousContext, pushBackIterations ),
		offsetof( b3ContinuousContext, rootIterations ),
	};
	int count = (int)( sizeof( offsets ) / sizeof( offsets[0] ) );
	return 0 <= field && field < count ? offsets[field] : -1;
}
