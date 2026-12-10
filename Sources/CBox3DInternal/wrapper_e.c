// SPDX-FileCopyrightText: 2025 Erin Catto
// SPDX-License-Identifier: MIT

// Wrappers of Box3D's island.c, solver_set.c and constraint_graph.c functions, and physics_world.c's
// world lookup, taking the world's types as void* (see include/world_e_internal.h). libbox3d exports
// the functions; their prototypes are Box3D's, from island.h, solver_set.h, constraint_graph.h and
// physics_world.h.

#ifndef NDEBUG
#define NDEBUG
#endif

#include "world_internal.h"
#include "world_e_internal.h"

// physics_world.h
b3World* b3GetWorldFromId( b3WorldId id );

// constraint_graph.h
void b3CreateGraph( b3ConstraintGraph* graph, int bodyCapacity );
void b3DestroyGraph( b3ConstraintGraph* graph );
void b3AddContactToGraph( b3World* world, b3Contact* contact );
void b3RemoveContactFromGraph( b3World* world, int bodyIdA, int bodyIdB, int colorIndex, int localIndex, bool meshContact );
b3JointSim* b3CreateJointInGraph( b3World* world, b3Joint* joint );
void b3AddJointToGraph( b3World* world, b3JointSim* jointSim, b3Joint* joint );
void b3RemoveJointFromGraph( b3World* world, int bodyIdA, int bodyIdB, int colorIndex, int localIndex );

// island.h
b3Island* b3CreateIsland( b3World* world, int setIndex );
void b3DestroyIsland( b3World* world, int islandId );
void b3LinkContact( b3World* world, b3Contact* contact );
void b3UnlinkContact( b3World* world, b3Contact* contact );
void b3LinkJoint( b3World* world, b3Joint* joint );
void b3UnlinkJoint( b3World* world, b3Joint* joint );
void b3SplitIsland( b3World* world, int baseId );
void b3SplitIslandTask( void* context );

// solver_set.h
void b3DestroySolverSet( b3World* world, int setIndex );
void b3WakeSolverSet( b3World* world, int setIndex );
void b3TrySleepIsland( b3World* world, int islandId );
void b3MergeSolverSets( b3World* world, int setIndex1, int setIndex2 );
void b3TransferBody( b3World* world, b3SolverSet* targetSet, b3SolverSet* sourceSet, b3Body* body );
void b3TransferJoint( b3World* world, b3SolverSet* targetSet, b3SolverSet* sourceSet, b3Joint* joint );

void* b3x_WorldFromId( b3WorldId worldId )
{
	return b3GetWorldFromId( worldId );
}

void b3x_CreateGraph( void* graph, int bodyCapacity )
{
	b3CreateGraph( graph, bodyCapacity );
}

void b3x_DestroyGraph( void* graph )
{
	b3DestroyGraph( graph );
}

void b3x_AddContactToGraph( void* world, void* contact )
{
	b3AddContactToGraph( world, contact );
}

void b3x_RemoveContactFromGraph( void* world, int bodyIdA, int bodyIdB, int colorIndex, int localIndex, bool meshContact )
{
	b3RemoveContactFromGraph( world, bodyIdA, bodyIdB, colorIndex, localIndex, meshContact );
}

void* b3x_CreateJointInGraph( void* world, void* joint )
{
	return b3CreateJointInGraph( world, joint );
}

void b3x_AddJointToGraph( void* world, void* jointSim, void* joint )
{
	b3AddJointToGraph( world, jointSim, joint );
}

void b3x_RemoveJointFromGraph( void* world, int bodyIdA, int bodyIdB, int colorIndex, int localIndex )
{
	b3RemoveJointFromGraph( world, bodyIdA, bodyIdB, colorIndex, localIndex );
}

void* b3x_CreateIsland( void* world, int setIndex )
{
	return b3CreateIsland( world, setIndex );
}

void b3x_DestroyIsland( void* world, int islandId )
{
	b3DestroyIsland( world, islandId );
}

void b3x_LinkContact( void* world, void* contact )
{
	b3LinkContact( world, contact );
}

void b3x_UnlinkContact( void* world, void* contact )
{
	b3UnlinkContact( world, contact );
}

void b3x_LinkJoint( void* world, void* joint )
{
	b3LinkJoint( world, joint );
}

void b3x_UnlinkJoint( void* world, void* joint )
{
	b3UnlinkJoint( world, joint );
}

void b3x_SplitIsland( void* world, int baseId )
{
	b3SplitIsland( world, baseId );
}

void b3x_SplitIslandTask( void* world )
{
	b3SplitIslandTask( world );
}

void b3x_DestroySolverSet( void* world, int setIndex )
{
	b3DestroySolverSet( world, setIndex );
}

void b3x_WakeSolverSet( void* world, int setIndex )
{
	b3WakeSolverSet( world, setIndex );
}

void b3x_TrySleepIsland( void* world, int islandId )
{
	b3TrySleepIsland( world, islandId );
}

void b3x_MergeSolverSets( void* world, int setIndex1, int setIndex2 )
{
	b3MergeSolverSets( world, setIndex1, setIndex2 );
}

void b3x_TransferBody( void* world, void* targetSet, void* sourceSet, void* body )
{
	b3TransferBody( world, targetSet, sourceSet, body );
}

void b3x_TransferJoint( void* world, void* targetSet, void* sourceSet, void* joint )
{
	b3TransferJoint( world, targetSet, sourceSet, joint );
}
