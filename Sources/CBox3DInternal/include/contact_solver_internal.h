// SPDX-FileCopyrightText: 2025 Erin Catto
// SPDX-License-Identifier: MIT

// Box3D's src/contact_solver.c, for the contact solver tests: its functions, which are non-static
// (contact_solver.h declares them), and the set-up a step runs before them, in wrapper_a.c. A step
// context and a world are passed as void*, read by Swift with Physics3D's b3StepContext and b3World
// layouts (checked by the layout tests). A solver block is world_internal.h's b3SolverBlock, by value.

#pragma once

#include "world_internal.h"

// contact_solver.c
void b3PrepareContacts_Overflow( void* context );
void b3WarmStartContacts_Overflow( void* context );
void b3PushContacts_Overflow( void* context );
void b3SolveContacts_Overflow( void* context );
void b3ApplyRestitution_Overflow( void* context );
void b3StoreImpulses_Overflow( void* context );

void b3PrepareContacts_Convex( b3SolverBlock block, void* context );
void b3WarmStartContacts_Convex( b3SolverBlock block, void* context );
void b3PushContacts_Convex( b3SolverBlock block, void* context );
void b3SolveContacts_Convex( b3SolverBlock block, void* context );
void b3ApplyRestitution_Convex( b3SolverBlock block, void* context );
void b3StoreImpulses_Convex( b3SolverBlock block, void* context, int workerIndex );

void b3PrepareContacts_MeshWide( b3SolverBlock block, void* context );
void b3WarmStartContacts_MeshWide( b3SolverBlock block, void* context );
void b3PushContacts_MeshWide( b3SolverBlock block, void* context );
void b3SolveContacts_MeshWide( b3SolverBlock block, void* context );
void b3ApplyRestitution_MeshWide( b3SolverBlock block, void* context );
void b3StoreImpulses_MeshWide( b3SolverBlock block, void* context, int workerIndex );

int b3GetWideContactConstraintByteCount( int simdWidth );
int b3GetWideMeshConstraintByteCount( int simdWidth );
int b3GetWideMeshManifoldByteCount( int simdWidth );

// The step context of a world about to solve: b3PrepareStepContext's time step and softness, and
// b3SolverStep's constraint buffers (wide, mesh and overflow, malloc'd), prepare spans, and cleared
// hit event bits, as a step sets them up before the contact solver runs. Free with
// b3x_TearDownContactSolver.
void b3x_SetUpContactSolver( void* world, void* context, float timeStep, int subStepCount );

void b3x_TearDownContactSolver( void* world, void* context );
