// SPDX-FileCopyrightText: 2026 Erin Catto
// SPDX-License-Identifier: MIT

// Box3D's src/physics_world.c step machinery, for the tests: copies of its static functions,
// wrapped in wrapper_d.c. A world and a step context are passed as void*, which Swift lays out with
// Physics3D's b3World and b3StepContext (checked by the layout tests).

#pragma once

#ifdef __swift__
#include "../../CBox3D/shim.h"
#else
#include <box3d/box3d.h>
#endif

// physics_world.c's b3PrepareStepContext, over a world and a step context of world_internal.h's layout.
void b3x_PrepareStepContext( void* world, void* context );

// The layout of physics_world.c's b3StepDriver: size, alignment and the offsets of world, treeTask,
// enqueueCount and useFinish (fields 0 to 3).
int b3x_StepDriverSize( void );
int b3x_StepDriverAlignment( void );
int b3x_StepDriverOffset( int field );
