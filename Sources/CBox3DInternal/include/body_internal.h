// SPDX-FileCopyrightText: 2025 Erin Catto
// SPDX-License-Identifier: MIT

// Box3D's src/body.c, for the tests: b3x_ wrappers of the internal functions libbox3d exports
// (b3GetBodySim, b3SyncBodyFlags, b3UpdateBodyMassData, ...), copies of its static
// b3UpdateInverseInertia and b3UpdateIsotropicInertia, and accessors of the bodies in libbox3d's
// b3_worlds. All in wrapper_body.c. Worlds, bodies, sims, states and contacts are passed as
// void*: Swift lays them out as world_internal.h does, and importing those structs here would
// file types.h's enums under CBox3DInternal.

#pragma once

// Swift imports Box3D's headers through the CBox3D module, so that module alone
// owns their types and enums; the C wrappers include them as text, with NDEBUG.
#ifdef __swift__
#include "../../CBox3D/shim.h"
#else
#include <box3d/box3d.h>
#endif

#include <stdbool.h>

// MARK: Statics of body.c, copied

void b3x_UpdateInverseInertia( void* bodySim );
void b3x_UpdateIsotropicInertia( void* world, void* body, void* bodySim );

// MARK: Internal functions of body.c, in libbox3d

b3WorldTransform b3x_GetBodyTransformQuick( void* world, void* body );
b3WorldTransform b3x_GetBodyTransform( void* world, int bodyId );
b3BodyId b3x_MakeBodyId( void* world, int bodyId );
void* b3x_GetBodySim( void* world, void* body );
void* b3x_GetBodyState( void* world, void* body );
void b3x_RefreshBodyContactIndices( void* world, void* body );
void b3x_SyncBodyFlags( void* world, void* body );
bool b3x_IsBodyAwake( void* world, void* body );
bool b3x_WakeBody( void* world, void* body );
bool b3x_WakeBodyWithLock( void* world, void* body );
void b3x_UpdateBodyMassData( void* world, void* body );
bool b3x_ShouldBodiesCollide( void* world, void* bodyA, void* bodyB );

// MARK: libbox3d's worlds

// The size of libbox3d's b3World, to check that Physics3D's matches.
int b3x_WorldByteCount( void );

// Body bodyId of world worldIndex in libbox3d's b3_worlds, NULL past the end of its bodies.
const void* b3x_WorldBody( int worldIndex, int bodyId );

// That body's sim and its state (NULL unless the body is awake), NULL for a freed body.
const void* b3x_WorldBodySim( int worldIndex, int bodyId );
const void* b3x_WorldBodyState( int worldIndex, int bodyId );

// The world's body count (its bodies array's) and its islands' count.
int b3x_WorldBodyArrayCount( int worldIndex );
int b3x_WorldIslandArrayCount( int worldIndex );
const void* b3x_WorldIsland( int worldIndex, int islandId );
