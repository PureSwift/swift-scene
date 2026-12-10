// SPDX-FileCopyrightText: 2025 Erin Catto
// SPDX-License-Identifier: MIT

// Wrappers of src/physics_world.c's world array and internal functions for Physics3DTests, declared
// in include/physics_world_internal.h. The types are include/world_internal.h's.

#ifndef NDEBUG
#define NDEBUG
#endif

#pragma STDC FP_CONTRACT OFF

#include "physics_world_internal.h"

#include "world_internal.h"

// physics_world.c
extern b3World b3_worlds[];

b3World* b3GetWorldFromId( b3WorldId id );
b3World* b3GetWorld( int index );
b3World* b3GetUnlockedWorld( int index );
const b3HullData* b3AddHullToDatabase( b3World* world, const b3HullData* src );
const b3HullData* b3AddOwnedHullToDatabase( b3World* world, b3HullData* owned );
void b3RemoveHullFromDatabase( b3World* world, const b3HullData* data );
void b3World_RebuildStaticTree( b3WorldId worldId );
void b3ValidateConnectivity( b3World* world );
void b3ValidateSolverSets( b3World* world );
void b3ValidateContacts( b3World* world );

void* b3x_World( int index )
{
	return b3_worlds + index;
}

void* b3x_GetWorldFromId( b3WorldId id )
{
	return b3GetWorldFromId( id );
}

void* b3x_GetWorld( int index )
{
	return b3GetWorld( index );
}

void* b3x_GetUnlockedWorld( int index )
{
	return b3GetUnlockedWorld( index );
}

const void* b3x_AddHullToDatabase( void* world, const void* src )
{
	return b3AddHullToDatabase( world, src );
}

const void* b3x_AddOwnedHullToDatabase( void* world, void* owned )
{
	return b3AddOwnedHullToDatabase( world, owned );
}

void b3x_RemoveHullFromDatabase( void* world, const void* data )
{
	b3RemoveHullFromDatabase( world, data );
}

void b3x_World_RebuildStaticTree( b3WorldId worldId )
{
	b3World_RebuildStaticTree( worldId );
}

void b3x_ValidateWorld( void* world )
{
	b3ValidateConnectivity( world );
	b3ValidateSolverSets( world );
	b3ValidateContacts( world );
}
