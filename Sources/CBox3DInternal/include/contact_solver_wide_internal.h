// SPDX-FileCopyrightText: 2026 Erin Catto
// SPDX-License-Identifier: MIT

// Box3D's contact_solver_wide.inl as wide4.c builds it, for the tests: wrapper_b.c's helpers that
// run a C world's solver stages one block at a time with the twelve W4 entry points the library
// exports, so a test can run each stage with Box3D's functions and with Physics3D's on the same state.
// A step context is passed as void*, an address that Swift reads with Physics3D's b3StepContext
// layout (checked by the layout tests); a block by its stage and block index in context->stages.

#pragma once

#include <stdbool.h>

// Runs block blockIndex of stage stageIndex as solver.c's b3ExecuteBlock does: the contact stages
// with Box3D's W4 functions, the integrate stages with copies of solver.c's static tasks. Joint
// blocks are skipped: phase 5 ports the joints.
void b3x_B_ExecuteBlock( void* context, int stageIndex, int blockIndex );

// The single-threaded overflow work of b3SolverTask, with Box3D's contact_solver.c functions: 0
// prepare, 1 warm start, 2 push, 3 solve (relax), 4 restitution, 5 store.
void b3x_B_ContactsOverflow( void* context, int which );

// b3IntegrateVelocitiesTask and b3IntegratePositionsTask of solver.c, copied, over a block.
void b3x_B_IntegrateVelocitiesTask( int startIndex, int count, void* context );
void b3x_B_IntegratePositionsTask( int startIndex, int count, void* context );
