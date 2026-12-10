// SPDX-FileCopyrightText: 2026 Erin Catto
// SPDX-License-Identifier: MIT

// The helpers of include/contact_solver_wide_internal.h: solver.c's b3ExecuteBlock for one block of
// a stage, calling the W4 functions of Box3D's wide4.c, and copies of solver.c's static
// b3IntegrateVelocitiesTask and b3IntegratePositionsTask. Built as Box3D builds, with its asserts
// off and floating-point contraction off.

// Box3D's library is built with NDEBUG: its asserts are off.
#ifndef NDEBUG
#define NDEBUG
#endif

#pragma STDC FP_CONTRACT OFF

#include "contact_solver_wide_internal.h"
#include "world_internal.h"

#include "box3d/math_functions.h"

// wide4.c's exported functions (contact_solver.h).
void b3PrepareContacts_ConvexW4( b3SolverBlock block, b3StepContext* context );
void b3WarmStartContacts_ConvexW4( b3SolverBlock block, b3StepContext* context );
void b3PushContacts_ConvexW4( b3SolverBlock block, b3StepContext* context );
void b3SolveContacts_ConvexW4( b3SolverBlock block, b3StepContext* context );
void b3ApplyRestitution_ConvexW4( b3SolverBlock block, b3StepContext* context );
void b3StoreImpulses_ConvexW4( b3SolverBlock block, b3StepContext* context, int workerIndex );

void b3PrepareContacts_MeshWideW4( b3SolverBlock block, b3StepContext* context );
void b3WarmStartContacts_MeshWideW4( b3SolverBlock block, b3StepContext* context );
void b3PushContacts_MeshWideW4( b3SolverBlock block, b3StepContext* context );
void b3SolveContacts_MeshWideW4( b3SolverBlock block, b3StepContext* context );
void b3ApplyRestitution_MeshWideW4( b3SolverBlock block, b3StepContext* context );
void b3StoreImpulses_MeshWideW4( b3SolverBlock block, b3StepContext* context, int workerIndex );

// contact_solver.c's overflow functions.
void b3PrepareContacts_Overflow( b3StepContext* context );
void b3WarmStartContacts_Overflow( b3StepContext* context );
void b3PushContacts_Overflow( b3StepContext* context );
void b3SolveContacts_Overflow( b3StepContext* context );
void b3ApplyRestitution_Overflow( b3StepContext* context );
void b3StoreImpulses_Overflow( b3StepContext* context );

// MARK: solver.c

// Integrate velocities, apply damping, and gyroscopic torque
static void b3IntegrateVelocitiesTask( b3SolverBlock block, b3StepContext* context )
{
	b3BodyState* states = context->states;
	b3BodySim* sims = context->sims;

	b3Vec3 gravity = context->world->gravity;
	float h = context->h;

	for ( int i = block.startIndex; i < block.startIndex + block.count; ++i )
	{
		b3BodySim* sim = sims + i;
		b3BodyState* state = states + i;

		b3Vec3 v = state->linearVelocity;
		b3Vec3 w = state->angularVelocity;

		float linearDamping = 1.0f / ( 1.0f + h * sim->linearDamping );
		float angularDamping = 1.0f / ( 1.0f + h * sim->angularDamping );

		// Gravity scale will be zero for kinematic bodies
		float gravityScale = sim->invMass > 0.0f ? sim->gravityScale : 0.0f;

		b3Vec3 linearVelocityDelta = b3Blend2( h * sim->invMass, sim->force, h * gravityScale, gravity );
		v = b3MulAdd( linearVelocityDelta, linearDamping, v );

		b3Vec3 angularVelocityDelta = b3MulSV( h, b3MulMV( sim->invInertiaWorld, sim->torque ) );
		w = b3MulAdd( angularVelocityDelta, angularDamping, w );

		if ( sim->flags & b3_enableGyroscopicTorque )
		{
			// Get current rotation.
			b3Quat q0 = sim->transform.q;
			b3Quat q = b3MulQuat( state->deltaRotation, q0 );

			// Compute local angular velocity
			b3Vec3 omega1 = b3InvRotateVector( q, w );
			b3Vec3 omega2 = omega1;

			// Symmetric inertia tensor: 6 unique entries (column-major)
			float i00 = sim->inertia.cx.x;
			float i01 = sim->inertia.cy.x;
			float i02 = sim->inertia.cz.x;
			float i11 = sim->inertia.cy.y;
			float i12 = sim->inertia.cz.y;
			float i22 = sim->inertia.cz.z;

			for ( int gyroIteration = 0; gyroIteration < B3_GYROSCOPIC_ITERATIONS; ++gyroIteration )
			{
				float w1 = omega2.x;
				float w2 = omega2.y;
				float w3 = omega2.z;

				// Iw = I * omega2 (shared between residual and Jacobian)
				float Iw1 = i00 * w1 + i01 * w2 + i02 * w3;
				float Iw2 = i01 * w1 + i11 * w2 + i12 * w3;
				float Iw3 = i02 * w1 + i12 * w2 + i22 * w3;

				// Residual: b = I * (omega2 - omega1) + h * cross(omega2, I * omega2)
				b3Vec3 dw = b3Sub( omega2, omega1 );
				b3Vec3 b = {
					i00 * dw.x + i01 * dw.y + i02 * dw.z + h * ( w2 * Iw3 - w3 * Iw2 ),
					i01 * dw.x + i11 * dw.y + i12 * dw.z + h * ( w3 * Iw1 - w1 * Iw3 ),
					i02 * dw.x + i12 * dw.y + i22 * dw.z + h * ( w1 * Iw2 - w2 * Iw1 ),
				};

				b3Matrix3 J = {
					{ i00 + h * ( w2 * i02 - w3 * i01 ), i01 + h * ( w3 * i00 - w1 * i02 - Iw3 ),
					  i02 + h * ( w1 * i01 - w2 * i00 + Iw2 ) },
					{ i01 + h * ( w2 * i12 - w3 * i11 + Iw3 ), i11 + h * ( w3 * i01 - w1 * i12 ),
					  i12 + h * ( w1 * i11 - w2 * i01 - Iw1 ) },
					{ i02 + h * ( w2 * i22 - w3 * i12 - Iw2 ), i12 + h * ( w3 * i02 - w1 * i22 + Iw1 ),
					  i22 + h * ( w1 * i12 - w2 * i02 ) },
				};

				omega2 = b3Sub( omega2, b3Solve3( J, b ) );
			}

			w = b3RotateVector( q, omega2 );
		}

		state->linearVelocity = v;
		state->angularVelocity = w;
	}
}

static void b3IntegratePositionsTask( b3SolverBlock block, b3StepContext* context )
{
	b3BodyState* states = context->states;
	float h = context->h;
	float maxLinearSpeed = context->maxLinearVelocity;
	float maxAngularSpeed = B3_MAX_ROTATION * context->inv_dt;
	float maxLinearSpeedSquared = maxLinearSpeed * maxLinearSpeed;
	float maxAngularSpeedSquared = maxAngularSpeed * maxAngularSpeed;

	for ( int i = block.startIndex; i < block.startIndex + block.count; ++i )
	{
		b3BodyState* state = states + i;

		b3Vec3 v = state->linearVelocity;
		b3Vec3 w = state->angularVelocity;

		// Clamp to max linear speed
		if ( b3Dot( v, v ) > maxLinearSpeedSquared )
		{
			float ratio = maxLinearSpeed / b3Length( v );
			v = b3MulSV( ratio, v );
			state->flags |= b3_isSpeedCapped;
		}

		// Clamp to max angular speed
		if ( b3Dot( w, w ) > maxAngularSpeedSquared && ( state->flags & b3_allowFastRotation ) == 0 )
		{
			float ratio = maxAngularSpeed / b3Length( w );
			w = b3MulSV( ratio, w );
			state->flags |= b3_isSpeedCapped;
		}

		state->linearVelocity = v;
		state->angularVelocity = w;
		state->deltaPosition = b3MulAdd( state->deltaPosition, h, v );
		state->deltaRotation = b3IntegrateRotation( state->deltaRotation, b3MulSV( h, w ) );
	}
}

void b3x_B_IntegrateVelocitiesTask( int startIndex, int count, void* context )
{
	b3SolverBlock block = { .startIndex = startIndex, .count = (uint16_t)count };
	b3IntegrateVelocitiesTask( block, context );
}

void b3x_B_IntegratePositionsTask( int startIndex, int count, void* context )
{
	b3SolverBlock block = { .startIndex = startIndex, .count = (uint16_t)count };
	b3IntegratePositionsTask( block, context );
}

// b3ExecuteBlock's dispatch, for one block of a stage, with one worker.
void b3x_B_ExecuteBlock( void* stepContext, int stageIndex, int blockIndex )
{
	b3StepContext* context = stepContext;
	b3SolverStage* stage = context->stages + stageIndex;
	b3SolverBlock block = stage->blocks[blockIndex].block;
	b3SolverStageType stageType = stage->type;
	b3SolverBlockType blockType = (b3SolverBlockType)block.blockType;
	int workerIndex = 0;

	switch ( stageType )
	{
		case b3_stagePrepareJoints:
			break;

		case b3_stagePrepareWideContacts:
			b3PrepareContacts_ConvexW4( block, context );
			break;

		case b3_stagePrepareContacts:
			b3PrepareContacts_MeshWideW4( block, context );
			break;

		case b3_stageIntegrateVelocities:
			b3IntegrateVelocitiesTask( block, context );
			break;

		case b3_stageWarmStart:
			if ( blockType == b3_graphWideContactBlock )
			{
				b3WarmStartContacts_ConvexW4( block, context );
			}
			else if ( blockType == b3_graphContactBlock )
			{
				b3WarmStartContacts_MeshWideW4( block, context );
			}
			break;

		case b3_stageSolve:
			if ( blockType == b3_graphWideContactBlock )
			{
				b3PushContacts_ConvexW4( block, context );
			}
			else if ( blockType == b3_graphContactBlock )
			{
				b3PushContacts_MeshWideW4( block, context );
			}
			break;

		case b3_stageIntegratePositions:
			b3IntegratePositionsTask( block, context );
			break;

		case b3_stageRelax:
			if ( blockType == b3_graphWideContactBlock )
			{
				b3SolveContacts_ConvexW4( block, context );
			}
			else if ( blockType == b3_graphContactBlock )
			{
				b3SolveContacts_MeshWideW4( block, context );
			}
			break;

		case b3_stageRestitution:
			if ( blockType == b3_graphWideContactBlock )
			{
				b3ApplyRestitution_ConvexW4( block, context );
			}
			else if ( blockType == b3_graphContactBlock )
			{
				b3ApplyRestitution_MeshWideW4( block, context );
			}
			break;

		case b3_stageStoreWideImpulses:
			b3StoreImpulses_ConvexW4( block, context, workerIndex );
			break;

		case b3_stageStoreImpulses:
			b3StoreImpulses_MeshWideW4( block, context, workerIndex );
			break;
	}
}

void b3x_B_ContactsOverflow( void* stepContext, int which )
{
	b3StepContext* context = stepContext;
	switch ( which )
	{
		case 0:
			b3PrepareContacts_Overflow( context );
			break;
		case 1:
			b3WarmStartContacts_Overflow( context );
			break;
		case 2:
			b3PushContacts_Overflow( context );
			break;
		case 3:
			b3SolveContacts_Overflow( context );
			break;
		case 4:
			b3ApplyRestitution_Overflow( context );
			break;
		default:
			b3StoreImpulses_Overflow( context );
			break;
	}
}
