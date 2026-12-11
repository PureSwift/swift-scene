// SPDX-FileCopyrightText: 2025 Erin Catto
// SPDX-License-Identifier: MIT

// Box3D's revolute_joint.c, prismatic_joint.c, weld_joint.c, parallel_joint.c and
// motion_lock_joint.c, for the tests: joint.h's declarations of their per-type functions, which
// libbox3d exports. A joint sim (b3JointSim), step context (b3StepContext) and world (b3World)
// are passed as void*: Swift lays them out as joint.h, solver.h and physics_world.h do, and
// importing those structs here would file types.h's enums under CBox3DInternal.

#pragma once

// Swift imports Box3D's headers through the CBox3D module, so that module alone
// owns their types and enums; the C wrappers include them as text, with NDEBUG.
#ifdef __swift__
#include "../../CBox3D/shim.h"
#else
#include <box3d/box3d.h>
#endif

#include <stdbool.h>

// MARK: Force and torque

b3Vec3 b3GetMotionLockJointForce( void* world, void* base );
b3Vec3 b3GetPrismaticJointForce( void* world, void* base );
b3Vec3 b3GetRevoluteJointForce( void* world, void* base );
b3Vec3 b3GetWeldJointForce( void* world, void* base );

b3Vec3 b3GetMotionLockJointTorque( void* world, void* base );
b3Vec3 b3GetParallelJointTorque( void* world, void* base );
b3Vec3 b3GetPrismaticJointTorque( void* world, void* base );
b3Vec3 b3GetRevoluteJointTorque( void* world, void* base );
b3Vec3 b3GetWeldJointTorque( void* world, void* base );

// MARK: Prepare, warm start, solve

void b3PrepareMotionLockJoint( void* base, void* context );
void b3PrepareParallelJoint( void* base, void* context );
void b3PreparePrismaticJoint( void* base, void* context );
void b3PrepareRevoluteJoint( void* base, void* context );
void b3PrepareWeldJoint( void* base, void* context );

void b3WarmStartMotionLockJoint( void* base, void* context );
void b3WarmStartParallelJoint( void* base, void* context );
void b3WarmStartPrismaticJoint( void* base, void* context );
void b3WarmStartRevoluteJoint( void* base, void* context );
void b3WarmStartWeldJoint( void* base, void* context );

void b3SolveMotionLockJoint( void* base, void* context, bool useBias );
void b3SolveParallelJoint( void* base, void* context );
void b3SolvePrismaticJoint( void* base, void* context, bool useBias );
void b3SolveRevoluteJoint( void* base, void* context, bool useBias );
void b3SolveWeldJoint( void* base, void* context, bool useBias );

// MARK: Draw

void b3DrawMotionLockJoint( b3DebugDraw* draw, void* base, b3WorldTransform transformA, b3WorldTransform transformB,
							float scale );
void b3DrawParallelJoint( b3DebugDraw* draw, void* base, b3WorldTransform transformA, b3WorldTransform transformB,
						  float scale );
void b3DrawPrismaticJoint( b3DebugDraw* draw, void* base, b3WorldTransform transformA, b3WorldTransform transformB,
						   float scale );
void b3DrawRevoluteJoint( b3DebugDraw* draw, void* base, b3WorldTransform transformA, b3WorldTransform transformB,
						  float scale );
void b3DrawWeldJoint( b3DebugDraw* draw, void* base, b3WorldTransform transformA, b3WorldTransform transformB,
					  float scale );
