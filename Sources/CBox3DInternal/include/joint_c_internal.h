// SPDX-FileCopyrightText: 2025 Erin Catto
// SPDX-License-Identifier: MIT

// Box3D's spherical_joint.c, motor_joint.c, mover_joint.c and pogo_joint.c, for the joint tests: their
// functions that joint.h declares (non-static, so the library exports them), and copies of mover_joint.c's
// statics in wrapper_joint_c.c. A joint sim, a step context and a world are passed as void*, read by Swift
// with Physics3D's b3JointSim, b3StepContext and b3World layouts (checked by the layout tests).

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

// spherical_joint.c
b3Vec3 b3GetSphericalJointForce( void* world, void* base );
b3Vec3 b3GetSphericalJointTorque( void* world, void* base );
void b3PrepareSphericalJoint( void* base, void* context );
void b3WarmStartSphericalJoint( void* base, void* context );
void b3SolveSphericalJoint( void* base, void* context, bool useBias );
void b3DrawSphericalJoint( b3DebugDraw* draw, void* base, b3WorldTransform transformA, b3WorldTransform transformB, float scale );

// motor_joint.c
b3Vec3 b3GetMotorJointForce( void* world, void* base );
b3Vec3 b3GetMotorJointTorque( void* world, void* base );
void b3PrepareMotorJoint( void* base, void* context );
void b3WarmStartMotorJoint( void* base, void* context );
void b3SolveMotorJoint( void* base, void* context );

// mover_joint.c
b3Vec3 b3GetMoverJointForce( void* world, void* base );
void b3PrepareMoverJoint( void* base, void* context );
void b3WarmStartMoverJoint( void* base, void* context );
void b3SolveMoverJoint( void* base, void* context );
void b3DrawMoverJoint( b3DebugDraw* draw, void* world, void* base, b3WorldTransform transformA, b3WorldTransform transformB );

// mover_joint.c's statics, copied. A color is a b3HexColor.
uint32_t b3x_JointC_LerpColor( uint32_t a, uint32_t b, float t );
void b3x_JointC_DrawArrow( b3DebugDraw* draw, b3Pos a, b3Pos b, b3Vec3 planeNormal, float size, uint32_t color );

// pogo_joint.c
b3Vec3 b3GetPogoJointForce( void* world, void* base );
void b3PreparePogoJoint( void* base, void* context );
void b3WarmStartPogoJoint( void* base, void* context );
void b3SolvePogoJoint( void* base, void* context, bool useBias );
void b3DrawPogoJoint( b3DebugDraw* draw, void* world, void* base, b3WorldTransform transformA, b3WorldTransform transformB,
					  float scale );
