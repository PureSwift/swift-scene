// SPDX-FileCopyrightText: 2025 Erin Catto
// SPDX-License-Identifier: MIT

// The small world of include/contact_internal.h, built as Box3D's b3CreateWorld builds its world
// (the parts contact.c, broad_phase.c, sensor.c and mesh_contact.c read), over Box3D's library
// functions. Built as Box3D builds, with its asserts off and floating-point contraction off.

#ifndef NDEBUG
#define NDEBUG
#endif

#pragma STDC FP_CONTRACT OFF

#include "contact_internal.h"

#include "world_internal.h"

#include <math.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>

// MARK: Box3D's internal functions, exported by the library

void b3InitializeContactRegisters( void );
void b3CreateContact( b3World* world, b3Shape* shapeA, b3Shape* shapeB, int childIndex );
void b3DestroyContact( b3World* world, b3Contact* contact, bool wakeBodies );
bool b3UpdateContact( b3World* world, int workerIndex, b3Contact* contact, b3Shape* shapeA, b3Vec3 localCenterA,
					  b3WorldTransform xfA, b3Shape* shapeB, b3Vec3 localCenterB, b3WorldTransform xfB, bool isFast,
					  b3Arena arena );

void b3CreateBroadPhase( b3BroadPhase* bp, const b3Capacity* capacity );
void b3DestroyBroadPhase( b3BroadPhase* bp );
int b3BroadPhase_CreateProxy( b3BroadPhase* bp, b3BodyType proxyType, b3AABB aabb, uint64_t categoryBits, int shapeIndex,
							  bool forcePairCreation );
void b3BroadPhase_DestroyProxy( b3BroadPhase* bp, int proxyKey );
void b3BroadPhase_MoveProxy( b3BroadPhase* bp, int proxyKey, b3AABB aabb );
int b3BroadPhase_GetShapeIndex( b3BroadPhase* bp, int proxyKey );
bool b3BroadPhase_TestOverlap( const b3BroadPhase* bp, int proxyKeyA, int proxyKeyB );
bool b3BeginPairs( b3World* world );
void b3StageSelfPairs( b3World* world );
void b3EndPairs( b3World* world );

void b3BeginSensors( b3World* world );
void b3EndSensors( b3World* world );
void b3DestroySensor( b3World* world, b3Shape* sensorShape );

void b3ResetTaskBatch( b3StepContext* stepContext );
int b3GetSIMDWidth( void );

// MARK: container.h, the macros used here

#define b3x_Push( a, value )                                                                                                     \
	do                                                                                                                           \
	{                                                                                                                            \
		if ( ( a ).count >= ( a ).capacity )                                                                                     \
		{                                                                                                                        \
			int oldSize = ( a ).capacity * sizeof( *( a ).data );                                                                \
			int newCapacity = ( a ).capacity == 0 ? 8 : 2 * ( a ).capacity;                                                      \
			int newSize = newCapacity * sizeof( *( a ).data );                                                                   \
			( a ).data = b3GrowAlloc( ( a ).data, oldSize, newSize );                                                            \
			( a ).capacity = newCapacity;                                                                                        \
		}                                                                                                                        \
		( a ).data[( a ).count++] = ( value );                                                                                   \
	}                                                                                                                            \
	while ( 0 )

#define b3x_Reserve( a, n )                                                                                                      \
	do                                                                                                                           \
	{                                                                                                                            \
		if ( ( a ).capacity < n )                                                                                                \
		{                                                                                                                        \
			int oldSize = ( a ).capacity * sizeof( *( a ).data );                                                                \
			int newSize = ( n ) * sizeof( *( a ).data );                                                                         \
			( a ).data = b3GrowAlloc( ( a ).data, oldSize, newSize );                                                            \
			( a ).capacity = ( n );                                                                                              \
		}                                                                                                                        \
	}                                                                                                                            \
	while ( 0 )

#define b3x_Destroy( a )                                                                                                         \
	do                                                                                                                           \
	{                                                                                                                            \
		b3Free( ( a ).data, ( a ).capacity * sizeof( *( a ).data ) );                                                            \
		( a ).data = NULL;                                                                                                       \
		( a ).count = 0;                                                                                                         \
		( a ).capacity = 0;                                                                                                      \
	}                                                                                                                            \
	while ( 0 )

// MARK: The world

typedef struct b3x_ContactWorld
{
	b3World world;
	b3StepContext stepContext;
	int callbackCount;
} b3x_ContactWorld;

static float b3x_FrictionCallback( float frictionA, uint64_t materialA, float frictionB, uint64_t materialB )
{
	(void)materialA;
	(void)materialB;
	return sqrtf( frictionA * frictionB );
}

static float b3x_RestitutionCallback( float restitutionA, uint64_t materialA, float restitutionB, uint64_t materialB )
{
	(void)materialA;
	(void)materialB;
	return restitutionA > restitutionB ? restitutionA : restitutionB;
}

// The tests' pre-solve callback: keeps or drops the contact by the ids, the point, the normal and
// the call count. Physics3DTests has the same in Swift.
static bool b3x_PreSolve( b3ShapeId shapeIdA, b3ShapeId shapeIdB, b3Pos point, b3Vec3 normal, void* context )
{
	int* count = context;
	*count += 1;
	uint32_t bits;
	memcpy( &bits, &normal.y, sizeof( bits ) );
	uint32_t pointBits;
	memcpy( &pointBits, &point.x, sizeof( pointBits ) );
	uint32_t hash = (uint32_t)( shapeIdA.index1 * 3 + shapeIdB.index1 * 5 + shapeIdA.generation + *count ) ^ bits ^
					( pointBits >> 4 );
	return ( hash % 3 ) != 0;
}

// The tests' custom filter.
static bool b3x_CustomFilter( b3ShapeId shapeIdA, b3ShapeId shapeIdB, void* context )
{
	int* count = context;
	*count += 1;
	return ( ( shapeIdA.index1 + 2 * shapeIdB.index1 + shapeIdA.generation ) % 4 ) != 0;
}

void* b3x_ContactWorld_Create( uint16_t worldId )
{
	b3InitializeContactRegisters();

	b3x_ContactWorld* cw = calloc( 1, sizeof( b3x_ContactWorld ) );
	b3World* world = &cw->world;

	world->simdWidth = b3GetSIMDWidth();
	world->worldId = worldId;
	world->inUse = true;

	world->stack = b3CreateStack( 2048 );

	for ( int i = 0; i < B3_MAX_MANIFOLDS; ++i )
	{
		world->manifoldAllocators[i] = b3CreateBlockAllocator( ( i + 1 ) * (int)sizeof( b3Manifold ), 0 );
	}
	world->manifoldAllocatorMutex = b3CreateMutex();

	b3Capacity capacity = { 0 };
	b3CreateBroadPhase( &world->broadPhase, &capacity );

	world->bodyIdPool = b3CreateIdPool();
	world->solverSetIdPool = b3CreateIdPool();
	for ( int i = 0; i < 3; ++i )
	{
		world->fixedSets[i].setIndex = b3AllocId( &world->solverSetIdPool );
	}

	world->contactIdPool = b3CreateIdPool();
	world->shapeIdPool = b3CreateIdPool();

	world->workerCount = 1;
	b3x_Reserve( world->taskContexts, 1 );
	world->taskContexts.count = 1;
	memset( world->taskContexts.data, 0, sizeof( b3TaskContext ) );
	b3x_Reserve( world->sensorTaskContexts, 1 );
	world->sensorTaskContexts.count = 1;
	memset( world->sensorTaskContexts.data, 0, sizeof( b3SensorTaskContext ) );

	b3TaskContext* taskContext = world->taskContexts.data;
	taskContext->arena = b3CreateArena( 128 * 1024 );
	b3x_Reserve( taskContext->sensorHits, 8 );
	b3x_Reserve( taskContext->pairKeys, 64 );
	taskContext->contactStateBitSet = b3CreateBitSet( 1024 );
	taskContext->hitEventBitSet = b3CreateBitSet( 1024 );
	taskContext->jointStateBitSet = b3CreateBitSet( 1024 );
	taskContext->awakeIslandBitSet = b3CreateBitSet( 256 );
	taskContext->splitIslandId = B3_NULL_INDEX;
	world->sensorTaskContexts.data[0].eventBits = b3CreateBitSet( 128 );

	world->frictionCallback = b3x_FrictionCallback;
	world->restitutionCallback = b3x_RestitutionCallback;

	world->stepContext = &cw->stepContext;
	cw->stepContext.world = world;

	return cw;
}

void b3x_ContactWorld_Destroy( void* context )
{
	b3x_ContactWorld* cw = context;
	b3World* world = &cw->world;

	for ( int i = 0; i < world->contacts.count; ++i )
	{
		b3Contact* contact = world->contacts.data + i;
		if ( contact->contactId != B3_NULL_INDEX && contact->setIndex != B3_NULL_INDEX && ( contact->flags & b3_simMeshContact ) )
		{
			b3x_Destroy( contact->meshContact.triangleCache );
		}
	}

	for ( int i = 0; i < world->sensors.count; ++i )
	{
		b3x_Destroy( world->sensors.data[i].hits );
		b3x_Destroy( world->sensors.data[i].overlaps1 );
		b3x_Destroy( world->sensors.data[i].overlaps2 );
	}

	for ( int i = 0; i < 3; ++i )
	{
		b3x_Destroy( world->fixedSets[i].bodySims );
		b3x_Destroy( world->fixedSets[i].contactIndices );
	}

	b3TaskContext* taskContext = world->taskContexts.data;
	b3DestroyArena( &taskContext->arena );
	b3x_Destroy( taskContext->sensorHits );
	b3x_Destroy( taskContext->pairKeys );
	b3DestroyBitSet( &taskContext->contactStateBitSet );
	b3DestroyBitSet( &taskContext->hitEventBitSet );
	b3DestroyBitSet( &taskContext->jointStateBitSet );
	b3DestroyBitSet( &taskContext->awakeIslandBitSet );
	b3DestroyBitSet( &world->sensorTaskContexts.data[0].eventBits );
	b3x_Destroy( world->taskContexts );
	b3x_Destroy( world->sensorTaskContexts );

	b3x_Destroy( world->bodies );
	b3x_Destroy( world->shapes );
	b3x_Destroy( world->contacts );
	b3x_Destroy( world->sensors );
	b3x_Destroy( world->sensorBeginEvents );
	b3x_Destroy( world->sensorEndEvents[0] );
	b3x_Destroy( world->sensorEndEvents[1] );
	b3x_Destroy( world->contactEndEvents[0] );
	b3x_Destroy( world->contactEndEvents[1] );

	b3DestroyIdPool( &world->bodyIdPool );
	b3DestroyIdPool( &world->solverSetIdPool );
	b3DestroyIdPool( &world->contactIdPool );
	b3DestroyIdPool( &world->shapeIdPool );

	b3DestroyBroadPhase( &world->broadPhase );

	for ( int i = 0; i < B3_MAX_MANIFOLDS; ++i )
	{
		b3DestroyBlockAllocator( world->manifoldAllocators + i );
	}
	b3DestroyMutex( world->manifoldAllocatorMutex );

	b3DestroyStack( &world->stack );

	free( cw );
}

void b3x_ContactWorld_SetCallbacks( void* context, int preSolveMode, int customFilterMode )
{
	b3x_ContactWorld* cw = context;
	cw->world.preSolveFcn = preSolveMode == 1 ? b3x_PreSolve : NULL;
	cw->world.preSolveContext = &cw->callbackCount;
	cw->world.customFilterFcn = customFilterMode == 1 ? b3x_CustomFilter : NULL;
	cw->world.customFilterContext = &cw->callbackCount;
}

int b3x_ContactWorld_CallbackCount( const void* context )
{
	const b3x_ContactWorld* cw = context;
	return cw->callbackCount;
}

void* b3x_ContactWorld_World( void* context )
{
	b3x_ContactWorld* cw = context;
	return &cw->world;
}

void b3x_ContactWorld_PushBody( void* context, const void* body )
{
	b3x_ContactWorld* cw = context;
	b3Body value;
	memcpy( &value, body, sizeof( b3Body ) );
	b3x_Push( cw->world.bodies, value );
}

void b3x_ContactWorld_PushBodySim( void* context, int setIndex, const void* bodySim )
{
	b3x_ContactWorld* cw = context;
	b3BodySim value;
	memcpy( &value, bodySim, sizeof( b3BodySim ) );
	b3x_Push( cw->world.fixedSets[setIndex].bodySims, value );
}

void b3x_ContactWorld_PushShape( void* context, const void* shape )
{
	b3x_ContactWorld* cw = context;
	b3Shape value;
	memcpy( &value, shape, sizeof( b3Shape ) );
	b3x_Push( cw->world.shapes, value );
	if ( value.type == b3_compoundShape )
	{
		cw->world.compoundShapeCount += 1;
	}
}

void b3x_ContactWorld_PushSensor( void* context, int shapeId )
{
	b3x_ContactWorld* cw = context;
	b3Sensor sensor = { 0 };
	sensor.shapeId = shapeId;
	b3x_Push( cw->world.sensors, sensor );
}

// MARK: contact.c

void b3x_ContactWorld_CreateContact( void* context, int shapeIdA, int shapeIdB, int childIndex )
{
	b3x_ContactWorld* cw = context;
	b3World* world = &cw->world;
	b3CreateContact( world, world->shapes.data + shapeIdA, world->shapes.data + shapeIdB, childIndex );
}

void b3x_ContactWorld_DestroyContact( void* context, int contactId )
{
	b3x_ContactWorld* cw = context;
	b3World* world = &cw->world;
	b3DestroyContact( world, world->contacts.data + contactId, false );
}

bool b3x_ContactWorld_UpdateContact( void* context, int contactId, b3Vec3 localCenterA, b3WorldTransform xfA, b3Vec3 localCenterB,
									 b3WorldTransform xfB, bool isFast )
{
	b3x_ContactWorld* cw = context;
	b3World* world = &cw->world;
	b3Contact* contact = world->contacts.data + contactId;
	b3Shape* shapeA = world->shapes.data + contact->shapeIdA;
	b3Shape* shapeB = world->shapes.data + contact->shapeIdB;
	return b3UpdateContact( world, 0, contact, shapeA, localCenterA, xfA, shapeB, localCenterB, xfB, isFast,
							world->taskContexts.data[0].arena );
}

bool b3x_ContactWorld_ContainsPair( const void* context, uint64_t key )
{
	const b3x_ContactWorld* cw = context;
	return b3ContainsKey( &cw->world.broadPhase.pairSet, key );
}

// MARK: broad_phase.c

int b3x_ContactWorld_CreateProxy( void* context, int proxyType, b3AABB aabb, uint64_t categoryBits, int shapeIndex, bool force )
{
	b3x_ContactWorld* cw = context;
	return b3BroadPhase_CreateProxy( &cw->world.broadPhase, (b3BodyType)proxyType, aabb, categoryBits, shapeIndex, force );
}

void b3x_ContactWorld_DestroyProxy( void* context, int proxyKey )
{
	b3x_ContactWorld* cw = context;
	b3BroadPhase_DestroyProxy( &cw->world.broadPhase, proxyKey );
}

void b3x_ContactWorld_MoveProxy( void* context, int proxyKey, b3AABB aabb )
{
	b3x_ContactWorld* cw = context;
	b3BroadPhase_MoveProxy( &cw->world.broadPhase, proxyKey, aabb );
}

bool b3x_ContactWorld_TestOverlap( const void* context, int proxyKeyA, int proxyKeyB )
{
	const b3x_ContactWorld* cw = context;
	return b3BroadPhase_TestOverlap( &cw->world.broadPhase, proxyKeyA, proxyKeyB );
}

int b3x_ContactWorld_GetShapeIndex( void* context, int proxyKey )
{
	b3x_ContactWorld* cw = context;
	return b3BroadPhase_GetShapeIndex( &cw->world.broadPhase, proxyKey );
}

// Runs the batch's staged tasks in order, as one worker would.
static void b3x_RunBatch( b3StepContext* stepContext )
{
	for ( int i = 0; i < stepContext->batchTaskCount; ++i )
	{
		b3Task* task = stepContext->tasks + stepContext->batchTaskBase + i;
		task->fcn( task->context );
	}
}

bool b3x_ContactWorld_UpdatePairs( void* context )
{
	b3x_ContactWorld* cw = context;
	b3World* world = &cw->world;
	b3StepContext* stepContext = world->stepContext;
	stepContext->treeStaged = false;
	stepContext->taskCount = 0;

	b3ResetTaskBatch( stepContext );
	bool updated = b3BeginPairs( world );
	b3x_RunBatch( stepContext );

	if ( updated )
	{
		b3ResetTaskBatch( stepContext );
		b3StageSelfPairs( world );
		b3x_RunBatch( stepContext );

		b3ResetTaskBatch( stepContext );
		b3EndPairs( world );
	}

	if ( stepContext->treeStaged )
	{
		stepContext->tasks[0].fcn( stepContext->tasks[0].context );
		stepContext->treeStaged = false;
	}

	return updated;
}

// MARK: sensor.c

void b3x_ContactWorld_UpdateSensors( void* context )
{
	b3x_ContactWorld* cw = context;
	b3World* world = &cw->world;
	b3StepContext* stepContext = world->stepContext;
	stepContext->taskCount = 0;

	b3ResetTaskBatch( stepContext );
	b3BeginSensors( world );
	b3x_RunBatch( stepContext );
	b3EndSensors( world );
}

void b3x_ContactWorld_DestroySensor( void* context, int shapeId )
{
	b3x_ContactWorld* cw = context;
	b3DestroySensor( &cw->world, cw->world.shapes.data + shapeId );
}

// MARK: Layouts of broad_phase.c's and sensor.c's local structs, copied

#define B3_CANDIDATE_BATCH 32

typedef struct b3CandidatePair
{
	int shapeIdA;
	int shapeIdB;
} b3CandidatePair;

typedef struct b3PairContext
{
	b3World* world;
	b3DynamicArray_uint64_t* pairKeys;
	b3CandidatePair batch[B3_CANDIDATE_BATCH];
	int batchCount;
	bool checkCompounds;
} b3PairContext;

typedef struct b3IndexPair
{
	int a, b;
} b3IndexPair;

typedef struct b3CompoundPairContext
{
	b3PairContext* pairContext;
	b3HashSet* pairSet;
	int compoundShapeId;
	int otherShapeId;
} b3CompoundPairContext;

typedef struct b3SensorQueryContext
{
	b3World* world;
	b3SensorTaskContext* taskContext;
	b3Sensor* sensor;
	b3Shape* sensorShape;
	b3Transform transform;
} b3SensorQueryContext;

#define B3X_TYPE( T ) { #T, (int)sizeof( T ), (int)_Alignof( T ) }

static const struct
{
	const char* name;
	int size;
	int alignment;
} b3x_contactTypes[] = {
	B3X_TYPE( b3CandidatePair ), B3X_TYPE( b3PairContext ), B3X_TYPE( b3IndexPair ), B3X_TYPE( b3CompoundPairContext ),
	B3X_TYPE( b3SensorQueryContext ),
};

#define B3X_FIELD( T, F ) { #T "." #F, (int)offsetof( T, F ) }

static const struct
{
	const char* name;
	int offset;
} b3x_contactFields[] = {
	B3X_FIELD( b3PairContext, pairKeys ),		   B3X_FIELD( b3PairContext, batch ),
	B3X_FIELD( b3PairContext, batchCount ),		   B3X_FIELD( b3PairContext, checkCompounds ),
	B3X_FIELD( b3CompoundPairContext, pairSet ),   B3X_FIELD( b3CompoundPairContext, compoundShapeId ),
	B3X_FIELD( b3CompoundPairContext, otherShapeId ), B3X_FIELD( b3SensorQueryContext, taskContext ),
	B3X_FIELD( b3SensorQueryContext, sensor ),	   B3X_FIELD( b3SensorQueryContext, sensorShape ),
	B3X_FIELD( b3SensorQueryContext, transform ),
};

int b3x_ContactTypeCount( void )
{
	return (int)( sizeof( b3x_contactTypes ) / sizeof( b3x_contactTypes[0] ) );
}

const char* b3x_ContactTypeName( int index )
{
	return b3x_contactTypes[index].name;
}

int b3x_ContactTypeSize( int index )
{
	return b3x_contactTypes[index].size;
}

int b3x_ContactTypeAlignment( int index )
{
	return b3x_contactTypes[index].alignment;
}

int b3x_ContactFieldCount( void )
{
	return (int)( sizeof( b3x_contactFields ) / sizeof( b3x_contactFields[0] ) );
}

const char* b3x_ContactFieldName( int index )
{
	return b3x_contactFields[index].name;
}

int b3x_ContactFieldOffset( int index )
{
	return b3x_contactFields[index].offset;
}
