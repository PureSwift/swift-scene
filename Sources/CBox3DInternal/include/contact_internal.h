// SPDX-FileCopyrightText: 2025 Erin Catto
// SPDX-License-Identifier: MIT

// A small world for Physics3DTests, built over Box3D's own functions (wrapper_contact.c): enough of
// a b3World of world_internal.h's layout for contact.c, broad_phase.c, sensor.c and mesh_contact.c's
// world functions. The tests fill it with bodies, body sims and shapes made in Swift (the layouts
// are Box3D's) and drive the same calls on Physics3D's side. Everything is void*, as in
// world_internal.h, so Swift never imports a struct whose fields reach a types.h enum.

#pragma once

// Swift imports Box3D's headers through the CBox3D module, so that module alone
// owns their types and enums; the C wrappers include them as text, with NDEBUG.
#ifdef __swift__
#include "../../CBox3D/shim.h"
#else
#include <box3d/box3d.h>
#endif

#include <stdbool.h>
#include <stdint.h>

// A world with one worker, the default friction and restitution mixing, and its contact
// registers initialized.
void* b3x_ContactWorld_Create( uint16_t worldId );
void b3x_ContactWorld_Destroy( void* world );

// The pre-solve callback (mode 1) and custom filter (mode 1) of the tests, or none (mode 0). Each
// counts its calls in the world's counter.
void b3x_ContactWorld_SetCallbacks( void* world, int preSolveMode, int customFilterMode );
int b3x_ContactWorld_CallbackCount( const void* world );

// The world's arrays, as Physics3D's types read them.
void* b3x_ContactWorld_World( void* world );
void b3x_ContactWorld_PushBody( void* world, const void* body );
void b3x_ContactWorld_PushBodySim( void* world, int setIndex, const void* bodySim );
void b3x_ContactWorld_PushShape( void* world, const void* shape );
void b3x_ContactWorld_PushSensor( void* world, int shapeId );

// contact.c
void b3x_ContactWorld_CreateContact( void* world, int shapeIdA, int shapeIdB, int childIndex );
void b3x_ContactWorld_DestroyContact( void* world, int contactId );
bool b3x_ContactWorld_UpdateContact( void* world, int contactId, b3Vec3 localCenterA, b3WorldTransform xfA, b3Vec3 localCenterB,
									 b3WorldTransform xfB, bool isFast );
bool b3x_ContactWorld_ContainsPair( const void* world, uint64_t key );

// broad_phase.c
int b3x_ContactWorld_CreateProxy( void* world, int proxyType, b3AABB aabb, uint64_t categoryBits, int shapeIndex, bool force );
void b3x_ContactWorld_DestroyProxy( void* world, int proxyKey );
void b3x_ContactWorld_MoveProxy( void* world, int proxyKey, b3AABB aabb );
bool b3x_ContactWorld_TestOverlap( const void* world, int proxyKeyA, int proxyKeyB );
int b3x_ContactWorld_GetShapeIndex( void* world, int proxyKey );
// b3BeginPairs, b3StageSelfPairs and b3EndPairs, with their staged tasks run in order and the
// deferred tree rebuild joined at the end. Returns b3BeginPairs's result.
bool b3x_ContactWorld_UpdatePairs( void* world );

// sensor.c
void b3x_ContactWorld_UpdateSensors( void* world );
void b3x_ContactWorld_DestroySensor( void* world, int shapeId );

// The layouts of broad_phase.c's and sensor.c's local structs (b3CandidatePair, b3PairContext,
// b3IndexPair, b3CompoundPairContext, b3SensorQueryContext): names, sizes, alignments, and some
// field offsets as "type.field".
int b3x_ContactTypeCount( void );
const char* b3x_ContactTypeName( int index );
int b3x_ContactTypeSize( int index );
int b3x_ContactTypeAlignment( int index );
int b3x_ContactFieldCount( void );
const char* b3x_ContactFieldName( int index );
int b3x_ContactFieldOffset( int index );
