// SPDX-FileCopyrightText: 2025 Erin Catto
// SPDX-License-Identifier: MIT

// Box3D's island.c, solver_set.c and constraint_graph.c, and the world lookup of physics_world.c, for the
// tests: extern b3x_<name> wrappers, in wrapper_e.c, of the library's functions. The world types are in
// world_internal.h; these take them as void*, so Swift never imports them (see world_internal.h). A
// pointer is to the world's own storage: Physics3D's types have the same layouts, so the tests read and
// write C's worlds through them.

#pragma once

// Swift imports Box3D's headers through the CBox3D module, so that module alone
// owns their types and enums; the C wrappers include them as text, with NDEBUG.
#ifdef __swift__
#include "../../CBox3D/shim.h"
#else
#include <box3d/box3d.h>
#endif

#include <stdbool.h>

// physics_world.c: the world of an id, its b3_worlds entry.
void* b3x_WorldFromId( b3WorldId worldId );

// constraint_graph.c
void b3x_CreateGraph( void* graph, int bodyCapacity );
void b3x_DestroyGraph( void* graph );
void b3x_AddContactToGraph( void* world, void* contact );
void b3x_RemoveContactFromGraph( void* world, int bodyIdA, int bodyIdB, int colorIndex, int localIndex, bool meshContact );
void* b3x_CreateJointInGraph( void* world, void* joint );
void b3x_AddJointToGraph( void* world, void* jointSim, void* joint );
void b3x_RemoveJointFromGraph( void* world, int bodyIdA, int bodyIdB, int colorIndex, int localIndex );

// island.c
void* b3x_CreateIsland( void* world, int setIndex );
void b3x_DestroyIsland( void* world, int islandId );
void b3x_LinkContact( void* world, void* contact );
void b3x_UnlinkContact( void* world, void* contact );
void b3x_LinkJoint( void* world, void* joint );
void b3x_UnlinkJoint( void* world, void* joint );
void b3x_SplitIsland( void* world, int baseId );
void b3x_SplitIslandTask( void* world );

// solver_set.c
void b3x_DestroySolverSet( void* world, int setIndex );
void b3x_WakeSolverSet( void* world, int setIndex );
void b3x_TrySleepIsland( void* world, int islandId );
void b3x_MergeSolverSets( void* world, int setIndex1, int setIndex2 );
void b3x_TransferBody( void* world, void* targetSet, void* sourceSet, void* body );
void b3x_TransferJoint( void* world, void* targetSet, void* sourceSet, void* joint );
