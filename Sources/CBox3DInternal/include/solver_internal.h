// SPDX-FileCopyrightText: 2025 Erin Catto
// SPDX-License-Identifier: MIT

// Box3D's solver.c, for the tests: extern b3x_<name> wrappers, in wrapper_c.c, of its non-static
// functions (b3BeginSolve, b3BeginFinalize, b3BeginBullets, b3EndBullets), copies of the static
// functions the tests call one at a time (the velocity and position integrators, the block and
// stage set-up), and the layouts of its .c-local types. The world types are in world_internal.h;
// these take them as void* (see world_e_internal.h).

#pragma once

#include <stdbool.h>
#include <stdint.h>

// solver.h
bool b3x_BeginSolve( void* world, void* stepContext );
void b3x_BeginFinalize( void* world, void* stepContext );
void b3x_BeginBullets( void* world, void* stepContext );
void b3x_EndBullets( void* world, void* stepContext );

// arena_allocator.c's b3StackFree on the world's stack.
void b3x_StackFree( void* world, void* mem );

// solver.c's statics, copied. A block is a b3SolverBlock, the context a b3StepContext.
void b3x_IntegrateVelocitiesTask( const void* block, void* context );
void b3x_IntegratePositionsTask( const void* block, void* context );

// b3ComputeBlockCount: its b3BlockDim as size and count.
void b3x_ComputeBlockCount( int itemCount, int minSize, int maxBlockCount, int* size, int* count );

// b3InitBlocks over an array of b3SyncBlock, with the b3BlockDim size and count.
void b3x_InitBlocks( void* blocks, int size, int count, int itemCount, uint8_t blockType, uint8_t colorIndex );

// b3InitColorStages over an array of b3SolverStage: returns the number of stages it initialized.
int b3x_InitColorStages( void* stages, int type, int iterations, int activeColorCount, void** colorBlocks, int* colorBlockCounts,
						 int* activeColorIndices );

int b3x_GetWorkerStartIndex( int workerIndex, int blockCount, int workerCount );

// Layouts of solver.c's local types: b3ContinuousContext (0) and b3BlockDim (1).
int b3x_SolverTypeSize( int type );
int b3x_SolverTypeAlignment( int type );

// Field offsets of b3ContinuousContext, in declaration order; -1 past the last.
int b3x_ContinuousContextFieldOffset( int field );
