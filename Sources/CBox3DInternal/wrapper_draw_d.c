// SPDX-FileCopyrightText: 2025 Erin Catto
// SPDX-License-Identifier: MIT

// physics_world.c's file-local DrawContext, copied, for its layout: declared in
// include/draw_d_internal.h.

#ifndef NDEBUG
#define NDEBUG
#endif

#pragma STDC FP_CONTRACT OFF

#include "draw_d_internal.h"

#include "world_internal.h"

#include <stddef.h>

// physics_world.c
typedef struct DrawContext
{
	b3World* world;
	b3DebugDraw* draw;
} DrawContext;

int b3x_DrawContextSize( void )
{
	return (int)sizeof( DrawContext );
}

int b3x_DrawContextAlignment( void )
{
	return (int)_Alignof( DrawContext );
}

int b3x_DrawContextDrawOffset( void )
{
	return (int)offsetof( DrawContext, draw );
}
