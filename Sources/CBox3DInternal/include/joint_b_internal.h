// SPDX-FileCopyrightText: 2025 Erin Catto
// SPDX-License-Identifier: MIT

// Box3D's per-type joint functions of wheel_joint.c, tire_joint.c and distance_joint.c that joint.h
// declares, for the tests: the library's own definitions, declared here with a joint sim, a step
// context and a world passed as void*, addresses that Swift reads with Physics3D's b3JointSim,
// b3StepContext and b3World layouts (checked by the layout tests).

#pragma once

// Swift imports Box3D's headers through the CBox3D module, so that module alone
// owns their types and enums.
#ifdef __swift__
#include "../../CBox3D/shim.h"
#else
#include <box3d/box3d.h>
#endif

#include <stdbool.h>

// wheel_joint.c
b3Vec3 b3GetWheelJointForce( void* world, void* base );
b3Vec3 b3GetWheelJointTorque( void* world, void* base );
void b3PrepareWheelJoint( void* base, void* context );
void b3WarmStartWheelJoint( void* base, void* context );
void b3SolveWheelJoint( void* base, void* context, bool useBias );
void b3DrawWheelJoint( b3DebugDraw* draw, void* base, b3WorldTransform transformA, b3WorldTransform transformB, float scale );

// tire_joint.c
b3Vec3 b3GetTireJointForce( void* world, void* base );
void b3PrepareTireJoint( void* base, void* context );
void b3WarmStartTireJoint( void* base, void* context );
void b3SolveTireJoint( void* base, void* context, bool useBias );
void b3DrawTireJoint( b3DebugDraw* draw, void* world, void* base, b3WorldTransform transformA, b3WorldTransform transformB,
					  float scale );

// distance_joint.c
b3Vec3 b3GetDistanceJointForce( void* world, void* base );
void b3PrepareDistanceJoint( void* base, void* context );
void b3WarmStartDistanceJoint( void* base, void* context );
void b3SolveDistanceJoint( void* base, void* context, bool useBias );
void b3DrawDistanceJoint( b3DebugDraw* draw, void* base, b3WorldTransform transformA, b3WorldTransform transformB );
