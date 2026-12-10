// SPDX-FileCopyrightText: 2025 Erin Catto
// SPDX-License-Identifier: MIT

// Box3D's src/physics_world.c internals, for the tests: its world array and its non-static
// functions that box3d.h doesn't declare, wrapped in wrapper_physics_world.c. A world is passed as
// void*, an address in the world array, which Swift reads with Physics3D's b3World layout (checked
// by the layout tests); a hull as void*, a b3HullData blob.

#pragma once

// Swift imports Box3D's headers through the CBox3D module, so that module alone
// owns their types and enums; the C wrappers include them as text, with NDEBUG.
#ifdef __swift__
#include "../../CBox3D/shim.h"
#else
#include <box3d/box3d.h>
#endif

#include <stdbool.h>

// The address of b3_worlds[index].
void* b3x_World( int index );

// b3GetWorldFromId, b3GetWorld and b3GetUnlockedWorld: addresses in the world array.
void* b3x_GetWorldFromId( b3WorldId id );
void* b3x_GetWorld( int index );
void* b3x_GetUnlockedWorld( int index );

// The hull database.
const void* b3x_AddHullToDatabase( void* world, const void* src );
const void* b3x_AddOwnedHullToDatabase( void* world, void* owned );
void b3x_RemoveHullFromDatabase( void* world, const void* data );

// b3World_RebuildStaticTree, which physics_world.h declares.
void b3x_World_RebuildStaticTree( b3WorldId worldId );

// Validation, a no-op in Box3D's default build.
void b3x_ValidateWorld( void* world );
